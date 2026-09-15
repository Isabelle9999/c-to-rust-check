import CSemantics.Runtime

-- extract signed integer for index arithmetic or truthiness checks
def toInt : Value → Int
  | .int32  v => v.toInt
  | .int64  v => v.toInt
  | .uint32 v => v.toNat
  | .int8   v => v.toInt

-- zero test used for logical ops and short-circuit
def isZero : Value → Bool
  | .int32  v => v == 0
  | .int64  v => v == 0
  | .uint32 v => v == 0
  | .int8   v => v == 0

-- integer promotion: int8 → int32; all others unchanged
private def promote : Value → Value
  | .int8 i => .int32 i.toInt32
  | v       => v

-- widen to int64: sign-extend int32/int8, zero-extend uint32
private def asInt64 : Value → Value
  | .int32  v => .int64 (Int64.ofInt v.toInt)
  | .uint32 v => .int64 (Int64.ofNat v.toNat)
  | .int64  v => .int64 v
  | .int8   v => .int64 (Int64.ofInt v.toInt)

-- widen/reinterpret to uint32: bitcast from int32, id from uint32
private def asUInt32 : Value → Value
  | .int32  v => .uint32 v.toUInt32
  | .uint32 v => .uint32 v
  | .int8   v => .uint32 v.toInt32.toUInt32
  | .int64  v => .uint32 v.toUInt64.toUInt32

-- C11 6.3.1.8 usual arithmetic conversions
-- int8 promotes first; then int64 > uint32 > int32
private def conv (a b : Value) : Value × Value :=
  let a := promote a
  let b := promote b
  match a, b with
  | .int64 _,  _        => (a, asInt64 b)
  | _,         .int64 _ => (asInt64 a, b)
  | .uint32 _, _        => (a, asUInt32 b)
  | _,         .uint32 _ => (asUInt32 a, b)
  | _,         _         => (a, b)

private def i32Min : Int32 := Int32.ofInt (-2147483648)
private def i64Min : Int64 := Int64.ofInt (-9223372036854775808)

private def applyI32 (op : String) (a b : Int32) : Except Trap Value := do
  match op with
  | "+"  => return .int32 (a + b)
  | "-"  => return .int32 (a - b)
  | "*"  => return .int32 (a * b)
  | "/"  => if b == 0 then throw .divByZero
             if a == i32Min && b == -1 then throw .divOverflow
             return .int32 (a / b)
  | "%"  => if b == 0 then throw .modByZero
             if a == i32Min && b == -1 then throw .divOverflow
             return .int32 (a % b)
  | "<"  => return .int32 (if a < b then 1 else 0)
  | "<=" => return .int32 (if a <= b then 1 else 0)
  | ">"  => return .int32 (if a > b then 1 else 0)
  | ">=" => return .int32 (if a >= b then 1 else 0)
  | "==" => return .int32 (if a == b then 1 else 0)
  | "!=" => return .int32 (if a != b then 1 else 0)
  | "&"  => return .int32 (a &&& b)
  | "|"  => return .int32 (a ||| b)
  | "^"  => return .int32 (a ^^^ b)
  | "<<" => let n := b.toInt
             if n < 0 || n ≥ 32 then throw .shiftOverflow
             return .int32 (a <<< b)
  | ">>" => let n := b.toInt
             if n < 0 || n ≥ 32 then throw .shiftOverflow
             return .int32 (a >>> b)
  | _    => throw (.notCore op)

private def applyI64 (op : String) (a b : Int64) : Except Trap Value := do
  match op with
  | "+"  => return .int64 (a + b)
  | "-"  => return .int64 (a - b)
  | "*"  => return .int64 (a * b)
  | "/"  => if b == 0 then throw .divByZero
             if a == i64Min && b == -1 then throw .divOverflow
             return .int64 (a / b)
  | "%"  => if b == 0 then throw .modByZero
             if a == i64Min && b == -1 then throw .divOverflow
             return .int64 (a % b)
  | "<"  => return .int32 (if a < b then 1 else 0)
  | "<=" => return .int32 (if a <= b then 1 else 0)
  | ">"  => return .int32 (if a > b then 1 else 0)
  | ">=" => return .int32 (if a >= b then 1 else 0)
  | "==" => return .int32 (if a == b then 1 else 0)
  | "!=" => return .int32 (if a != b then 1 else 0)
  | "&"  => return .int64 (a &&& b)
  | "|"  => return .int64 (a ||| b)
  | "^"  => return .int64 (a ^^^ b)
  | "<<" => let n := b.toInt
             if n < 0 || n ≥ 64 then throw .shiftOverflow
             return .int64 (a <<< b)
  | ">>" => let n := b.toInt
             if n < 0 || n ≥ 64 then throw .shiftOverflow
             return .int64 (a >>> b)
  | _    => throw (.notCore op)

private def applyU32 (op : String) (a b : UInt32) : Except Trap Value := do
  match op with
  | "+"  => return .uint32 (a + b)
  | "-"  => return .uint32 (a - b)
  | "*"  => return .uint32 (a * b)
  | "/"  => if b == 0 then throw .divByZero
             return .uint32 (a / b)
  | "%"  => if b == 0 then throw .modByZero
             return .uint32 (a % b)
  | "<"  => return .int32 (if a < b then 1 else 0)
  | "<=" => return .int32 (if a <= b then 1 else 0)
  | ">"  => return .int32 (if a > b then 1 else 0)
  | ">=" => return .int32 (if a >= b then 1 else 0)
  | "==" => return .int32 (if a == b then 1 else 0)
  | "!=" => return .int32 (if a != b then 1 else 0)
  | "&"  => return .uint32 (a &&& b)
  | "|"  => return .uint32 (a ||| b)
  | "^"  => return .uint32 (a ^^^ b)
  | "<<" => if b.toNat ≥ 32 then throw .shiftOverflow
             return .uint32 (a <<< b)
  | ">>" => if b.toNat ≥ 32 then throw .shiftOverflow
             return .uint32 (a >>> b)
  | _    => throw (.notCore op)

private def applyBinop (op : String) : Value → Value → Except Trap Value
  | .int32  a, .int32  b => applyI32 op a b
  | .int64  a, .int64  b => applyI64 op a b
  | .uint32 a, .uint32 b => applyU32 op a b
  | _,         _         => throw (.notCore "type-mismatch")

private def evalUnop (op : String) (v : Value) : Except Trap Value :=
  let v := promote v
  match op with
  | "-" => match v with
             | .int32  a => return .int32 (-a)
             | .int64  a => return .int64 (-a)
             | .uint32 a => return .uint32 (-a)
             | .int8   _ => throw (.notCore "unreachable: promote-returned-int8")  -- promote never returns int8
  | "!" => return .int32 (if isZero v then 1 else 0)
  | "~" => match v with
             | .int32  a => return .int32 (~~~a)
             | .int64  a => return .int64 (~~~a)
             | .uint32 a => return .uint32 (~~~a)
             | .int8   _ => throw (.notCore "unreachable: promote-returned-int8")  -- promote never returns int8
  | _   => throw (.notCore op)

-- pure evaluator for core-form expressions (no call/assign/incdec/ternary/comma)
def evalExpr (env : Env) : CExpr → Except Trap Value
  | .intlit i => return .int32 (Int32.ofInt i)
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
      if isZero lv then return .int32 0
      let rv ← evalExpr env r
      return .int32 (if isZero rv then 0 else 1)
  | .binop "||" l r => do
      let lv ← evalExpr env l
      if !isZero lv then return .int32 1
      let rv ← evalExpr env r
      return .int32 (if isZero rv then 0 else 1)
  | .binop op l r => do
      let lv ← evalExpr env l
      let rv ← evalExpr env r
      let (lc, rc) := conv lv rv
      applyBinop op lc rc
  | .call _ _      => throw (.notCore "call")
  | .assign _ _ _  => throw (.notCore "assign")
  | .incdec _ _ _  => throw (.notCore "incdec")
  | .ternary _ _ _ => throw (.notCore "ternary")
  | .comma _ _     => throw (.notCore "comma")
termination_by e => sizeOf e
