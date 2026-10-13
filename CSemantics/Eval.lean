import CSemantics.LitType

-- extract the stored integer (works for the single Value constructor)
def toInt : Value → Int
  | .int _ v => v

-- zero test used for logical ops and short-circuit
def isZero : Value → Bool
  | .int _ v => v == 0

-- C11 6.3.1.1 integer promotions: ranks below int → promote to signed int
private def promote : Value → Value
  | .int ty v => match ty.rank with
    | .char_ | .plainChar_ | .short_ | .bool_ => mkVal ⟨true, .int_⟩ v
    | _ => .int ty v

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
  match a, b with
  | .int ta _, .int tb _ =>
    let ty := usualArithType x86_64 ta tb
    (mkVal ty a.toIntVal, mkVal ty b.toIntVal)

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

-- C11 6.5.7p3: each operand promoted separately (not conv's common type);
-- the result has the promoted left operand's type; overflow is checked
-- against that type's width, not a common type's
private def evalShift (shl : Bool) (lv rv : Value) : Except Trap Value := do
  match promote lv with
  | .int lty a =>
    let b := toInt (promote rv)
    let w := lty.width x86_64
    if b < 0 || b ≥ (w : Int) then throw .shiftOverflow
    if shl then return mkVal lty (a * (2 : Int) ^ b.toNat)
    else return mkVal lty (a / (2 : Int) ^ b.toNat)

private def evalUnop (op : String) (v : Value) : Except Trap Value :=
  let v := promote v
  match op with
  | "-" => match v with
             | .int ty a => return mkVal ty (-a)
  | "!" => return mkVal ⟨true, .int_⟩ (if isZero v then 1 else 0)
  | "~" => match v with
             | .int ty a =>
               let m := ty.modulus x86_64
               let ua := (a % m).toNat
               return mkVal ty (Int.ofNat (m.toNat - 1 - ua))
  | _   => throw (.notCore op)

-- extract IntType from a CType; none for array, enum, or ptr (not directly scalar)
private def ctypeToIntType : CType → Option IntType
  | .scalar it _ => some it
  | .array _     => none
  | .enum _ _    => none
  | .ptr _ _     => none

-- pure evaluator for core-form expressions (no call/assign/incdec/ternary/comma)
def evalExpr (env : Env) : CExpr → Except Trap Value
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
      let iv ← evalExpr env idx
      let i := toInt iv
      if i < 0 then throw (.indexOOB name i arr.size)
      match arr[i.toNat]? with
      | none   => throw (.indexOOB name i arr.size)
      | some v => return v
  | .index _ _ => throw (.notCore "index-nonvar-base")
  | .unop op e => do
      let v ← evalExpr env e
      evalUnop op v
  | .binop "&&" l r => do
      let lv ← evalExpr env l
      if isZero lv then return mkVal ⟨true, .int_⟩ 0
      let rv ← evalExpr env r
      return mkVal ⟨true, .int_⟩ (if isZero rv then 0 else 1)
  | .binop "||" l r => do
      let lv ← evalExpr env l
      if !isZero lv then return mkVal ⟨true, .int_⟩ 1
      let rv ← evalExpr env r
      return mkVal ⟨true, .int_⟩ (if isZero rv then 0 else 1)
  | .binop "<<" l r => do
      let lv ← evalExpr env l
      let rv ← evalExpr env r
      evalShift true lv rv
  | .binop ">>" l r => do
      let lv ← evalExpr env l
      let rv ← evalExpr env r
      evalShift false lv rv
  | .binop op l r => do
      let lv ← evalExpr env l
      let rv ← evalExpr env r
      let (lc, rc) := conv lv rv
      applyBinop op lc rc
  | .cast ty e =>
      match ty with
      | .ptr _ _ => throw (.notCore "cast-ptr")
      | _ =>
        match ctypeToIntType ty with
        | .none    => throw (.notCore "cast-array")
        | .some it => do let v ← evalExpr env e; return convert x86_64 it v
  | .call _ _      => throw (.notCore "call")
  | .assign _ _ _  => throw (.notCore "assign")
  | .incdec _ _ _  => throw (.notCore "incdec")
  | .ternary _ _ _ => throw (.notCore "ternary")
  | .comma _ _     => throw (.notCore "comma")
  -- unreachable after resolveEnumsProg; present for exhaustiveness
  | .enumConst _   => throw (.notCore "enumConst")
  -- pointers are not executable yet; checkCoreForm rejects these first
  | .addrOf _      => throw (.notCore "addrof")
  | .deref _       => throw (.notCore "deref")
termination_by e => sizeOf e
