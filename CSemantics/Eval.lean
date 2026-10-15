import CSemantics.LitType
import CSemantics.Memory

-- extract the stored integer; a pointer gives its address; an
-- indeterminate value is checked before it gets here
def toInt : Value → Int
  | .int _ v => v
  | .ptr _ p => p.addr
  | .indet _ => 0

-- zero test used for logical ops and short-circuit; a pointer is zero when null
def isZero : Value → Bool
  | .int _ v => v == 0
  | .ptr _ p => p.addr == 0
  | .indet _ => false

-- C11 6.3.1.1 integer promotions: ranks below int → promote to signed int
private def promote : Value → Value
  | .int ty v => match ty.rank with
    | .char_ | .plainChar_ | .short_ | .bool_ => mkVal ⟨true, .int_⟩ v
    | _ => .int ty v
  | .indet (.scalar ty _) => .indet (.scalar (promoteType ty) false)
  | v => v

-- the integer type of an integer value, determinate or not
private def intTy : Value → Option IntType
  | .int ty _             => some ty
  | .indet (.scalar ty _) => some ty
  | _                     => none

-- C-style truncated division (toward zero); Lean's Int./ is floor division
private def ctdiv (a b : Int) : Int :=
  let q := a.natAbs / b.natAbs
  if (a ≥ 0) == (b ≥ 0) then Int.ofNat q else -Int.ofNat q

private def ctmod (a b : Int) : Int := a - b * ctdiv a b

-- C11 6.3.1.8 usual arithmetic conversions (after promotion, rank ≥ int).
-- usualArithType (Runtime.lean) picks the common result type; shared with
-- Types.lean's convType so the static and dynamic results cannot drift.
private def conv (a b : Value) : Value × Value :=
  let a := promote a; let b := promote b
  match intTy a, intTy b with
  | some ta, some tb =>
    let ty := usualArithType x86_64 ta tb
    let to : Value → Value
      | .indet _ => .indet (.scalar ty false)
      | v        => mkVal ty v.toIntVal
    (to a, to b)
  | _, _ => (a, b)

-- unified arithmetic for all integer types; a b are already same type ty
private def applyBinopSame (op : String) (ty : IntType) (a b : Int) : Except Trap Value := do
  let m := ty.modulus x86_64
  match op with
  | "+"  => return mkVal ty (a + b)
  | "-"  => return mkVal ty (a - b)
  | "*"  => return mkVal ty (a * b)
  | "/"  => if b == 0 then throw .divByZero
             if ty.signed && a == ty.minVal x86_64 && b == -1 then throw .divOverflow
             return mkVal ty (ctdiv a b)
  | "%"  => if b == 0 then throw .modByZero
             if ty.signed && a == ty.minVal x86_64 && b == -1 then throw .divOverflow
             return mkVal ty (ctmod a b)
  | "<"  => return mkVal ⟨true, .int_⟩ (if a < b then 1 else 0)
  | "<=" => return mkVal ⟨true, .int_⟩ (if a ≤ b then 1 else 0)
  | ">"  => return mkVal ⟨true, .int_⟩ (if a > b then 1 else 0)
  | ">=" => return mkVal ⟨true, .int_⟩ (if a ≥ b then 1 else 0)
  | "==" => return mkVal ⟨true, .int_⟩ (if a == b then 1 else 0)
  | "!=" => return mkVal ⟨true, .int_⟩ (if a != b then 1 else 0)
  | "&"  => let ua := (a % m).toNat
             let ub := (b % m).toNat
             return mkVal ty (Int.ofNat (ua &&& ub))
  | "|"  => let ua := (a % m).toNat
             let ub := (b % m).toNat
             return mkVal ty (Int.ofNat (ua ||| ub))
  | "^"  => let ua := (a % m).toNat
             let ub := (b % m).toNat
             return mkVal ty (Int.ofNat (ua ^^^ ub))
  | _    => throw (.notCore op)

private def applyBinop (op : String) : Value → Value → Except Trap Value
  | .int ta a, .int tb b =>
    if ta == tb then applyBinopSame op ta a b
    else throw (.notCore "type-mismatch")
  -- D5: an indeterminate divisor traps; any other indeterminate operand
  -- makes the result indeterminate
  | a, b =>
    match intTy a, intTy b with
    | some ty, some _ =>
      if op == "/" || op == "%" then
        match b with
        | .indet _ => throw .indetUse
        | .int _ 0 => throw (if op == "/" then .divByZero else .modByZero)
        | _        => return .indet (.scalar ty false)
      else if ["<", "<=", ">", ">=", "==", "!="].contains op then
        return .indet (.scalar ⟨true, .int_⟩ false)
      else return .indet (.scalar ty false)
    | _, _ => throw (.notCore "ptr-op")

-- C11 6.5.7p3: each operand promoted separately (not conv's common type);
-- the result has the promoted left operand's type; overflow is checked
-- against that type's width, not a common type's
private def evalShift (shl : Bool) (lv rv : Value) : Except Trap Value := do
  let lv := promote lv
  let rv := promote rv
  match intTy lv with
  | none     => throw (.notCore "ptr-op")
  | some lty =>
    -- D5: an indeterminate count, or value, gives an indeterminate result;
    -- a known count is still checked
    if let .indet _ := rv then return .indet (.scalar lty false)
    let b := toInt rv
    let w := lty.width x86_64
    if b < 0 || b ≥ (w : Int) then throw .shiftOverflow
    match lv with
    | .int _ a =>
      if shl then return mkVal lty (a * (2 : Int) ^ b.toNat)
      else return mkVal lty (a / (2 : Int) ^ b.toNat)
    | _ => return .indet (.scalar lty false)

private def evalUnop (op : String) (v : Value) : Except Trap Value :=
  let v := promote v
  match op with
  | "-" => match v with
             | .int ty a => return mkVal ty (-a)
             | .indet ty => return .indet ty
             | .ptr _ _  => throw (.notCore "ptr-op")
  | "!" => match v with
             | .indet _ => return .indet (.scalar ⟨true, .int_⟩ false)
             | v        => return mkVal ⟨true, .int_⟩ (if isZero v then 1 else 0)
  | "~" => match v with
             | .int ty a =>
               let m := ty.modulus x86_64
               let ua := (a % m).toNat
               return mkVal ty (Int.ofNat (m.toNat - 1 - ua))
             | .indet ty => return .indet ty
             | .ptr _ _  => throw (.notCore "ptr-op")
  | _   => throw (.notCore op)

-- extract IntType from a CType; none for array, enum, or ptr (not directly scalar)
private def ctypeToIntType : CType → Option IntType
  | .scalar it _ => some it
  | .array _     => none
  | .enum _ _    => none
  | .ptr _ _     => none

-- the chunk a load or store of an object of type ty moves; enum and array
-- never reach it (enums are resolved first, arrays are not objects yet)
def chunkOfType : CType → Chunk
  | .scalar it _ => .int it
  | .ptr _ _     => .ptr
  | .enum _ _    => .int ⟨true, .int_⟩
  | .array it    => .int it

def memTrap : MemError → Trap
  | .null        => .nullDeref
  | .dead        => .deadDeref
  | .outOfBounds => .oobDeref
  | .readOnly    => .constWrite
  | .invalidBool => .invalidBool

-- the address of block b, with b as provenance
def objPtr (mem : Mem) (b : BlockId) : Ptr :=
  ⟨(mem.blocks[b]?.map (·.base)).getD 0, some b⟩

-- a load at type ty; never-written bytes give an indeterminate value (D5)
def loadVal (mem : Mem) (ty : CType) (p : Ptr) : Except Trap Value := do
  match ← (load mem (chunkOfType ty) p).mapError memTrap, ty with
  | .int it v, _      => return .int it v
  | .ptr q, .ptr pt _ => return .ptr pt q
  | .ptr _, _         => throw (.notCore "ptr-load")
  | .indet _, _       => return .indet ty

-- pure evaluator for core-form expressions (no call/assign/incdec/ternary/comma)
def evalExpr (mem : Mem) (env : Env) : CExpr → Except Trap Value
  | .intlit v r s => match literalType x86_64 r s v with
      | .some ty => return mkVal ty v
      | .none    => throw (.unrepresentableLiteral v r s)
  | .var n =>
      match env.scalars.get? n with
      | .none            => throw (.unboundVar n)
      | .some .none      => throw (.uninitRead n)
      | .some (.some v)  => return v
  | .index (.var name) idx => do
      let arr ← match env.arrays.get? name with
        | .none   => throw (.unboundVar name)
        | .some a => pure a
      let iv ← evalExpr mem env idx
      -- D5: an index computes an address
      if let .indet _ := iv then throw .indetUse
      let i := toInt iv
      if i < 0 then throw (.indexOOB name i arr.size)
      match arr[i.toNat]? with
      | none   => throw (.indexOOB name i arr.size)
      | some v => return v
  | .index _ _ => throw (.notCore "index-nonvar-base")
  | .unop op e => do
      let v ← evalExpr mem env e
      evalUnop op v
  -- D5: the left operand decides what is evaluated next; the right one
  -- only gives the value
  | .binop "&&" l r => do
      let lv ← evalExpr mem env l
      if let .indet _ := lv then throw .indetUse
      if isZero lv then return mkVal ⟨true, .int_⟩ 0
      let rv ← evalExpr mem env r
      if let .indet _ := rv then return .indet (.scalar ⟨true, .int_⟩ false)
      return mkVal ⟨true, .int_⟩ (if isZero rv then 0 else 1)
  | .binop "||" l r => do
      let lv ← evalExpr mem env l
      if let .indet _ := lv then throw .indetUse
      if !isZero lv then return mkVal ⟨true, .int_⟩ 1
      let rv ← evalExpr mem env r
      if let .indet _ := rv then return .indet (.scalar ⟨true, .int_⟩ false)
      return mkVal ⟨true, .int_⟩ (if isZero rv then 0 else 1)
  | .binop "<<" l r => do
      let lv ← evalExpr mem env l
      let rv ← evalExpr mem env r
      evalShift true lv rv
  | .binop ">>" l r => do
      let lv ← evalExpr mem env l
      let rv ← evalExpr mem env r
      evalShift false lv rv
  | .binop op l r => do
      let lv ← evalExpr mem env l
      let rv ← evalExpr mem env r
      match lv, rv with
      -- C11 6.5.9p6: pointers compare by address
      | .ptr _ p, .ptr _ q =>
          if op == "==" then return mkVal ⟨true, .int_⟩ (if p.addr == q.addr then 1 else 0)
          else if op == "!=" then return mkVal ⟨true, .int_⟩ (if p.addr == q.addr then 0 else 1)
          else throw (.notCore "ptr-op")
      | .indet (.ptr _ _), _ | _, .indet (.ptr _ _) => return .indet (.scalar ⟨true, .int_⟩ false)
      | _, _ =>
          let (lc, rc) := conv lv rv
          applyBinop op lc rc
  | .cast ty e =>
      match ty with
      -- a qualifier-only cast keeps address and provenance; 0 becomes null
      | .ptr pt _ => do
          let v ← evalExpr mem env e
          match v with
          | .ptr _ p => return .ptr pt p
          | .int _ 0 => return .ptr pt ⟨0, none⟩
          | .int _ _ => throw (.notCore "cast-ptr")
          | .indet _ => return .indet ty
      | _ =>
        match ctypeToIntType ty with
        | .none    => throw (.notCore "cast-array")
        | .some it => do
            let v ← evalExpr mem env e
            if let .indet _ := v then return .indet ty
            return convert x86_64 it v
  | .call _ _      => throw (.notCore "call")
  | .assign _ _ _  => throw (.notCore "assign")
  | .incdec _ _ _  => throw (.notCore "incdec")
  | .ternary _ _ _ => throw (.notCore "ternary")
  | .comma _ _     => throw (.notCore "comma")
  -- unreachable after resolveEnumsProg; present for exhaustiveness
  | .enumConst _   => throw (.notCore "enumConst")
  -- the elaborator reads and writes a memory object x only as *&x
  | .addrOf (.var n) =>
      match env.objs[n]? with
      | .some (ty, b) => return .ptr ty (objPtr mem b)
      | .none         => throw (.notCore "addrof")
  | .addrOf _      => throw (.notCore "addrof")
  | .deref e => do
      let v ← evalExpr mem env e
      match v with
      | .ptr ty p => loadVal mem ty p
      | .int _ _  => throw (.notCore "deref")
      -- D5: the address of a load
      | .indet _  => throw .indetUse
termination_by e => sizeOf e

-- a value D5 requires determinate: a condition, an index, a call argument,
-- a returned value
def evalDet (mem : Mem) (env : Env) (e : CExpr) : Except Trap Value := do
  match ← evalExpr mem env e with
  | .indet _ => throw .indetUse
  | v        => return v
