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

-- rank as a natural number for ordering comparisons
private def rankOrd : Rank → Nat
  | .bool_      => 0
  | .char_      => 1
  | .plainChar_ => 1
  | .short_     => 2
  | .int_       => 3
  | .long_      => 4
  | .longLong_  => 5

-- C11 6.3.1.8 usual arithmetic conversions (after promotion, rank ≥ int)
private def conv (a b : Value) : Value × Value :=
  let a := promote a; let b := promote b
  match a, b with
  | .int ta _, .int tb _ =>
    if ta == tb then (a, b)
    else if ta.signed == tb.signed then
      -- same signedness: lower rank converts to higher rank
      if rankOrd ta.rank ≤ rankOrd tb.rank then (mkVal tb a.toIntVal, b)
      else (a, mkVal ta b.toIntVal)
    else
      -- different signedness: ts=signed operand, tu=unsigned operand
      let (ts, tu) := if ta.signed then (ta, tb) else (tb, ta)
      if rankOrd tu.rank ≥ rankOrd ts.rank then
        -- unsigned rank ≥ signed rank: signed converts to unsigned type
        (mkVal tu a.toIntVal, mkVal tu b.toIntVal)
      else if ts.maxVal x86_64 ≥ tu.maxVal x86_64 then
        -- signed type can represent all values of unsigned type: unsigned converts to signed
        (mkVal ts a.toIntVal, mkVal ts b.toIntVal)
      else
        -- neither: both convert to unsigned version of signed type
        let tus : IntType := ⟨false, ts.rank⟩
        (mkVal tus a.toIntVal, mkVal tus b.toIntVal)

-- unified arithmetic for all integer types; a b are already same type ty
private def applyBinopSame (op : String) (ty : IntType) (a b : Int) : Except Trap Value := do
  let m := ty.modulus x86_64
  let w := ty.width x86_64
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
  | "<<" => if b < 0 || b ≥ (w : Int) then throw .shiftOverflow
             return mkVal ty (a * (2 : Int) ^ b.toNat)
  | ">>" => if b < 0 || b ≥ (w : Int) then throw .shiftOverflow
             return mkVal ty (a / (2 : Int) ^ b.toNat)
  | _    => throw (.notCore op)

private def applyBinop (op : String) : Value → Value → Except Trap Value
  | .int ta a, .int tb b =>
    if ta == tb then applyBinopSame op ta a b
    else throw (.notCore "type-mismatch")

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

-- extract IntType from a CType; none for array or enum (not directly scalar)
private def ctypeToIntType : CType → Option IntType
  | .scalar it _ => some it
  | .array _     => none
  | .enum _      => none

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
  | .binop op l r => do
      let lv ← evalExpr env l
      let rv ← evalExpr env r
      let (lc, rc) := conv lv rv
      applyBinop op lc rc
  | .cast ty e =>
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
termination_by e => sizeOf e
