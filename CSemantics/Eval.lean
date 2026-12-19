import CSemantics.LitType
import CSemantics.Memory

-- extract the stored integer; a pointer gives its address; an
-- indeterminate value is checked before it gets here
def toInt : Value → Int
  | .int _ v => v
  | .ptr _ p => p.addr
  | .indet _ _ => 0
  | .agg _ _ => 0
  | .flt _ _ => 0

-- zero test used for logical ops and short-circuit; a pointer is zero when
-- null; a floating value when it is either zero, its bits but the sign 0
-- (6.3.1.2)
def isZero : Value → Bool
  | .int _ v => v == 0
  | .ptr _ p => p.addr == 0
  | .indet _ _ => false
  | .agg _ _ => false
  | .flt dbl b => b % 2 ^ (if dbl then 63 else 31) == 0

-- C11 6.3.1.1 integer promotions: ranks below int → promote to signed int
def promote : Value → Value
  | .int ty v => match ty.rank with
    | .char_ | .plainChar_ | .short_ | .bool_ => mkVal ⟨true, .int_⟩ v
    | _ => .int ty v
  | .indet (.scalar ty _) o => .indet (.scalar (promoteType ty) false) o
  | v => v

-- the integer type of an integer value, determinate or not
def intTy : Value → Option IntType
  | .int ty _             => some ty
  | .indet (.scalar ty _) _ => some ty
  | _                     => none

-- the storage the first indeterminate value of vs was read from
def indetOf (vs : List Value) : Indet :=
  (vs.findSome? fun | .indet _ o => some o | _ => none).getD .auto

-- C-style truncated division (toward zero); Lean's Int./ is floor division
private def ctdiv (a b : Int) : Int :=
  let q := a.natAbs / b.natAbs
  if (a ≥ 0) == (b ≥ 0) then Int.ofNat q else -Int.ofNat q

private def ctmod (a b : Int) : Int := a - b * ctdiv a b

-- the floating type of a floating value, determinate or not
def fltTy : Value → Option Bool
  | .flt d _                => some d
  | .indet (.float d _) _   => some d
  | _                       => none

-- C11 6.3.1.8 usual arithmetic conversions (after promotion, rank ≥ int).
-- usualArithType (Runtime.lean) picks the common result type; shared with
-- Types.lean's convType so the static and dynamic results cannot drift; a
-- floating operand's by usualFltType, shared with Types.lean's arithType
def conv (a b : Value) : Value × Value :=
  let a := promote a; let b := promote b
  match intTy a, intTy b with
  | some ta, some tb =>
    let ty := usualArithType x86_64 ta tb
    let to : Value → Value
      | .indet _ o => .indet (.scalar ty false) o
      | v        => mkVal ty v.toIntVal
    (to a, to b)
  | _, _ =>
    match usualFltType (fltTy a) (fltTy b) with
    | some d =>
      let to : Value → Value
        | .flt s x   => .flt d (fltToFlt s d x)
        | .int _ n   => .flt d (intToFlt d n)
        | .indet _ o => .indet (.float d false) o
        | v          => v
      (to a, to b)
    | none => (a, b)

-- unified arithmetic for all integer types; a b are already same type ty
-- C11 6.5p5: in detection mode a signed result outside its type traps
-- instead of wrapping (the deviation table's wrap is defined mode)
def checked (det : Bool) (ty : IntType) (v : Int) : Except Trap Value :=
  if det && ty.signed && (v < ty.minVal x86_64 || v > ty.maxVal x86_64) then
    throw .signedOverflow
  else return mkVal ty v

def applyBinopSame (det : Bool) (op : String) (ty : IntType) (a b : Int) :
    Except Trap Value := do
  let m := ty.modulus x86_64
  match op with
  | "+"  => checked det ty (a + b)
  | "-"  => checked det ty (a - b)
  | "*"  => checked det ty (a * b)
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

-- C11 6.5.5, 6.5.6, F.3 on a b of one floating type: + - * / rounded to
-- nearest even through Float32 or Float, then SSE's NaN rules on the bits,
-- since Lean canonicalizes NaNs: a NaN operand, the left one first,
-- propagates quieted, and an invalid operation on none gives the default
-- NaN, negative and quiet; never a trap (F.9). 6.5.8p6, 6.5.9p3: a
-- comparison is false with a NaN but for !=, and -0 equals +0. folding a
-- static's initializer, the default NaN is positive, as gcc and clang
-- fold it at translation time
def applyFlt (fold : Bool) (op : String) (dbl : Bool) (a b : Nat) : Except Trap Value := do
  let q := 2 ^ (if dbl then 51 else 22)
  let quiet (x : Nat) := if x / q % 2 == 1 then x else x + q
  -- a float widens exactly, so it compares as a double
  let (x, y) := (Float.ofBits (.ofNat (fltToFlt dbl true a)), Float.ofBits (.ofNat (fltToFlt dbl true b)))
  let cmp (r : Bool) : Except Trap Value := return mkVal ⟨true, .int_⟩ (if r then 1 else 0)
  match op with
  | "<"  => cmp (decide (x < y))
  | "<=" => cmp (decide (x ≤ y))
  | ">"  => cmp (decide (x > y))
  | ">=" => cmp (decide (x ≥ y))
  | "==" => cmp (x == y)
  | "!=" => cmp (x != y)
  | "+" | "-" | "*" | "/" =>
    if fltNaN dbl a then return .flt dbl (quiet a)
    if fltNaN dbl b then return .flt dbl (quiet b)
    let r := if dbl then
        let (x, y) := (Float.ofBits (.ofNat a), Float.ofBits (.ofNat b))
        (match op with | "+" => x + y | "-" => x - y | "*" => x * y | _ => x / y).toBits.toNat
      else
        let (x, y) := (Float32.ofBits (.ofNat a), Float32.ofBits (.ofNat b))
        (match op with | "+" => x + y | "-" => x - y | "*" => x * y | _ => x / y).toBits.toNat
    let n := if dbl then 0x7ff8000000000000 else 0x7fc00000
    return .flt dbl (if fltNaN dbl r then (if fold then n else n + 2 ^ (if dbl then 63 else 31)) else r)
  | _ => throw (.notCore op)

def applyBinop (det fold : Bool) (op : String) : Value → Value → Except Trap Value
  | .int ta a, .int tb b =>
    if ta == tb then applyBinopSame det op ta a b
    else throw (.notCore "type-mismatch")
  | .flt da a, .flt db b =>
    if da == db then applyFlt fold op da a b
    else throw (.notCore "type-mismatch")
  -- D5: an indeterminate divisor traps; any other indeterminate operand
  -- makes the result indeterminate
  | a, b =>
    let o := indetOf [a, b]
    match intTy a, intTy b with
    | some ty, some _ =>
      if op == "/" || op == "%" then
        match b with
        | .indet _ o => throw o.trap
        | .int _ 0 => throw (if op == "/" then .divByZero else .modByZero)
        | _        => return .indet (.scalar ty false) o
      else if ["<", "<=", ">", ">=", "==", "!="].contains op then
        return .indet (.scalar ⟨true, .int_⟩ false) o
      else return .indet (.scalar ty false) o
    | _, _ =>
      -- a floating divisor never traps (F.9), so it is not checked
      match fltTy a with
      | some d =>
        if ["<", "<=", ">", ">=", "==", "!="].contains op then
          return .indet (.scalar ⟨true, .int_⟩ false) o
        else return .indet (.float d false) o
      | none => throw (.notCore "ptr-op")

-- C11 6.5.7p3: each operand promoted separately (not conv's common type);
-- the result has the promoted left operand's type; overflow is checked
-- against that type's width, not a common type's
private def evalShift (det shl : Bool) (lv rv : Value) : Except Trap Value := do
  let lv := promote lv
  let rv := promote rv
  match intTy lv with
  | none     => throw (.notCore "ptr-op")
  | some lty =>
    -- D5: an indeterminate count, or value, gives an indeterminate result;
    -- a known count is still checked
    if let .indet _ o := rv then return .indet (.scalar lty false) o
    let b := toInt rv
    let w := lty.width x86_64
    if b < 0 || b ≥ (w : Int) then throw .shiftOverflow
    match lv with
    | .int _ a =>
      -- C11 6.5.7p4, in detection mode: a negative left operand, or a
      -- result outside the signed type, traps
      if shl then
        let v := a * (2 : Int) ^ b.toNat
        if det && lty.signed && (a < 0 || v > lty.maxVal x86_64) then throw .badLeftShift
        return mkVal lty v
      else return mkVal lty (a / (2 : Int) ^ b.toNat)
    | _ => return .indet (.scalar lty false) (indetOf [lv])

-- C11 7.12.3's classifications, math.h's macros, as the builtins they
-- expand to; each a unary operator on a floating operand, not promoted
def fltClass (op : String) : Bool :=
  ["__builtin_isnan", "__builtin_isinf_sign", "__builtin_isfinite", "__builtin_signbit"].contains op

-- a classification from the bits: below inf, the infinity's, the
-- magnitude is finite, above it a NaN's; an infinity's 1 or -1 by its sign
private def evalClass (op : String) (dbl : Bool) (b : Nat) : Int :=
  let s := 2 ^ (if dbl then 63 else 31)
  let inf := if dbl then 0x7ff0000000000000 else 0x7f800000
  match op with
  | "__builtin_isnan"      => if fltNaN dbl b then 1 else 0
  | "__builtin_isinf_sign" => if b % s == inf then (if b ≥ s then -1 else 1) else 0
  | "__builtin_isfinite"   => if b % s < inf then 1 else 0
  | _                      => if b ≥ s then 1 else 0

private def evalUnop (det : Bool) (op : String) (v : Value) : Except Trap Value :=
  let v := promote v
  match op with
  -- a floating value's sign bit flipped, a NaN's payload kept unquieted
  | "-" => match v with
             | .int ty a => checked det ty (-a)
             | .flt d b  => let s := 2 ^ (if d then 63 else 31)
                            return .flt d (if b ≥ s then b - s else b + s)
             | .indet ty o => return .indet ty o
             | _         => throw (.notCore "ptr-op")
  -- 6.5.3.3p2: the promoted operand
  | "+" => return v
  | "!" => match v with
             | .indet _ o => return .indet (.scalar ⟨true, .int_⟩ false) o
             | v        => return mkVal ⟨true, .int_⟩ (if isZero v then 1 else 0)
  | "~" => match v with
             | .int ty a =>
               let m := ty.modulus x86_64
               let ua := (a % m).toNat
               return mkVal ty (Int.ofNat (m.toNat - 1 - ua))
             | .indet ty o => return .indet ty o
             | _         => throw (.notCore "ptr-op")
  | _   => if !fltClass op then throw (.notCore op) else
           match v with
             | .flt d b   => return mkVal ⟨true, .int_⟩ (evalClass op d b)
             | .indet _ o => return .indet (.scalar ⟨true, .int_⟩ false) o
             | _          => throw (.notCore "ptr-op")

-- extract IntType from a CType; none for array, enum, ptr, or struct (not
-- directly scalar)
private def ctypeToIntType : CType → Option IntType
  | .scalar it _ => some it
  | _            => none

-- the chunk a load or store of an object of type ty moves; an enum is
-- resolved first, and an array is never loaded whole, so its chunk is its
-- element's; a struct moves as bytes (loadVal, storeVal), never as a chunk;
-- void is never loaded or stored (the type checker rejects it), and sizes
-- as one byte, so its size and alignment are positive; a function type is
-- never loaded or stored either, and its one byte is what gives a
-- function's block a byte; a floating object moves as the unsigned integer
-- of its size, its bits (loadVal, storeVal)
def chunkOfType : CType → Chunk
  | .scalar it _     => .int it
  | .float false _   => .int ⟨false, .int_⟩
  | .float true _    => .int ⟨false, .long_⟩
  | .ptr _ _         => .ptr
  | .enum _ _        => .int ⟨true, .int_⟩
  | .array e _       => chunkOfType e
  | .struct _ _ _ _  => .int ⟨false, .char_⟩
  | .void _          => .int ⟨false, .char_⟩
  | .fn _ _          => .int ⟨false, .char_⟩

-- size and alignment in bytes (ABI 3.1.2): a scalar's alignment is its
-- size, an array has its element's alignment and len times its size, and a
-- struct or union carries its own
def typeSize : CType → Nat
  | .array e len        => len * typeSize e
  | .struct _ size _ _  => size
  | ty                  => (chunkOfType ty).size

def typeAlign : CType → Nat
  | .array e _          => typeAlign e
  | .struct _ _ align _ => align
  | ty                  => (chunkOfType ty).size

-- a flexible array member's type (CStructDef.flex)
def isFlex : CType → Bool
  | .array _ 0 => true
  | _          => false

-- where a variable's block goes: the ABI (3.1.2) gives an array variable of
-- 16 bytes or more at least 16-byte alignment, as gcc and clang place one;
-- _Alignof keeps typeAlign (gcc gives _Alignof(int[8]) 4), and a member's
-- offset inside a struct keeps it too. simp unfolds it: the concrete-run
-- proofs reach it through allocObjs
@[simp] def objAlign : CType → Nat
  | .array e len => if len * typeSize e ≥ 16 then max 16 (typeAlign e) else typeAlign e
  | ty           => typeAlign ty

-- the subobject types at d bytes into ty: ty itself where d is 0, a struct's
-- or union's members covering d (so every member of a union at 0 is one),
-- and an array's element at d reduced modulo its size, a flexible array
-- member's at every d from its offset on. fuel bounds the
-- descent through the layout table at one level per tag, since a member's
-- own struct is defined before it (constMember, Types.lean), while an array
-- descends structurally
private def subTypesAt (layouts : Std.HashMap String (List (CType × Nat)))
    (fuel d : Nat) (ty : CType) : List CType :=
  (if d == 0 then [ty] else []) ++
  match ty with
  | .array e len =>
      let s := typeSize e
      if 0 < s && d < len * s then subTypesAt layouts fuel (d % s) e else []
  | .struct tag _ _ _ =>
      if fuel = 0 then [] else
      (layouts.getD tag []).flatMap fun (mt, mo) =>
        match mt with
        | .array e 0 =>
            let s := typeSize e
            if mo ≤ d && 0 < s then
              (if d == mo then [mt] else []) ++ subTypesAt layouts (fuel - 1) ((d - mo) % s) e
            else []
        | _ => if mo ≤ d && d - mo < typeSize mt then subTypesAt layouts (fuel - 1) (d - mo) mt else []
  | _ => []
termination_by (fuel, sizeOf ty)

-- a block's effective types at off (C11 6.5p6): what the newest recorded
-- type covering off gives there, since a store replaces the effective type
-- of the bytes it writes and leaves the others alone (setEffTy)
def effTypesAt (mem : Mem) (b : BlockId) (off : Nat) : List CType :=
  match (mem.effTys.getD b []).find? (fun (o, t) => o ≤ off && off < o + typeSize t) with
  | some (o, t) => subTypesAt mem.layouts mem.layouts.size (off - o) t
  | none        => []

-- a scalar's rank for aliasing; an enum is its compatible integer type
-- (6.7.2.2p4), which the elaborator resolves to before a run
private def aliasRank : CType → Option Rank
  | .scalar it _ => some it.rank
  | .enum _ _    => some .int_
  | _            => none

-- C11 6.5p7's own list, not 6.2.7 compatibility (`compatible`, Types.lean):
-- two scalars of one rank, so a type and its signed or unsigned counterpart
-- both match and every isConst is ignored; a signed or unsigned char lvalue
-- over a plain char object too, though plain char is the counterpart of
-- neither (6.2.5p15), so p7 allows it in neither direction: a missed report
-- kept, since gcc lets every character type alias everything, and the
-- reverse refused (docs §5.14, deviation table); two pointers whose pointees are
-- equal (6.7.6.1 gives no counterpart inside, so an int * read through
-- void ** is refused); two arrays of one length and element; two structs or
-- unions of one tag; two floating types only of one size, each its own
-- effective type and no integer's
def aliasBase : CType → CType → Bool
  | .array e1 n1, .array e2 n2         => n1 == n2 && aliasBase e1 e2
  | .ptr p1 _, .ptr p2 _               => p1 == p2
  | .struct t1 _ _ _, .struct t2 _ _ _ => t1 == t2
  | .float d1 _, .float d2 _           => d1 == d2
  | a, b => match aliasRank a, aliasRank b with
            | some r1, some r2 => r1 == r2 || (r1 == .char_ && r2 == .plainChar_)
            | _, _             => false

-- 6.5p7's last bullet: an aggregate or union type holding one of ets among
-- its members, at any depth, a bit-field none (Mem.layouts); fuel as
-- subTypesAt's
private def aliasMember (layouts : Std.HashMap String (List (CType × Nat)))
    (ets : List CType) (fuel : Nat) (ty : CType) : Bool :=
  match ty with
  | .array e _ => ets.any (aliasBase e) || aliasMember layouts ets fuel e
  | .struct tag _ _ _ =>
      if fuel = 0 then false else
      (layouts.getD tag []).any fun (mt, _) =>
        ets.any (aliasBase mt) || aliasMember layouts ets (fuel - 1) mt
  | _ => false
termination_by (fuel, sizeOf ty)

-- the scalar leaves of ty, each at its offset; a struct past the fuel or
-- with a bit-field (Mem.bitTags) stays whole, so no leaf check allows it
private def leavesOf (mem : Mem) (fuel : Nat) (ty : CType) : List (CType × Nat) :=
  match ty with
  | .array e len =>
      let ls := leavesOf mem fuel e
      (List.range len).flatMap fun i => ls.map fun (t, o) => (t, i * typeSize e + o)
  | .struct tag _ _ _ =>
      if fuel = 0 then [(ty, 0)] else
      if mem.bitTags.contains tag then [(ty, 0)] else
      (mem.layouts.getD tag []).flatMap fun (mt, mo) =>
        (leavesOf mem (fuel - 1) mt).map fun (t, o) => (t, mo + o)
  | _ => [(ty, 0)]
termination_by (fuel, sizeOf ty)

-- the element type of the innermost array of ty holding the bytes d to
-- d + n, and d's offset in that array; arrays only, not members
private def elemOver (ty : CType) (d n : Nat) : Option (CType × Nat) :=
  match ty with
  | .array e len =>
      let s := typeSize e
      if 0 < s && d + n ≤ len * s then (elemOver e (d % s) n).orElse fun _ => some (e, d) else none
  | _ => none

-- 6.5p7's aggregate bullet over an array object of scalars, which counts
-- as its consecutive elements: every scalar leaf of lv a character type,
-- or one the element type allows, at an element's start. the object
-- itself is the array, so an array member of another struct type is
-- not one (docs §5.14)
def overArray (mem : Mem) (lv : CType) (b : BlockId) (off : Nat) : Bool :=
  let n := typeSize lv
  match (mem.effTys.getD b []).find? (fun (o, t) => o < off + n && off < o + typeSize t) with
  | some (o, t) =>
      o ≤ off && off + n ≤ o + typeSize t &&
      match elemOver t (off - o) n with
      | some (.array _ _, _) | some (.struct _ _ _ _, _) | some (.void _, _) | none => false
      | some (e, d) =>
          (leavesOf mem mem.layouts.size lv).all fun (lt, lo) =>
            match lt with
            | .scalar ⟨_, .char_⟩ _ | .scalar ⟨_, .plainChar_⟩ _ => true
            | _ => (d + lo) % typeSize e == 0 && aliasBase lt e
  | none => false

-- C11 6.5p7: the lvalue types an access to b at off may use — any where no
-- effective type covers the bytes the access reads or writes, any character
-- type whatever the object holds, a type an effective type at off allows, or
-- an aggregate or union holding one among its members. only a type whose own
-- extent covers the whole access counts, since p7 is about the object
-- accessed: a struct read through a wider struct sharing its first member
-- is refused, while an int object read through struct wrap {int i;} is not;
-- an array of scalars counts as its elements, by leaf (overArray).
-- whole: the aggregate bullet only over a type no member holds, the
-- recorded type or its elements (subTypesAt at fuel 0), for designOk
def aliasOk (mem : Mem) (lv : CType) (b : BlockId) (off : Nat) (whole := false) : Bool :=
  let n := typeSize lv
  let rs := mem.effTys.getD b []
  if !rs.any (fun (o, t) => o < off + n && off < o + typeSize t) then true
  else match lv with
    | .scalar ⟨_, .char_⟩ _ | .scalar ⟨_, .plainChar_⟩ _ => true
    | _ =>
      let fit := List.filter (fun t => n ≤ typeSize t)
      let ets := fit (effTypesAt mem b off)
      let ms := if !whole then ets else
        match rs.find? (fun (o, t) => o ≤ off && off < o + typeSize t) with
        | some (o, t) => fit (subTypesAt mem.layouts 0 (off - o) t)
        | none        => []
      ets.any (aliasBase lv) || aliasMember mem.layouts ms mem.layouts.size lv ||
        overArray mem lv b off

-- the scalars of ty at off, walked through arrays and structs, each with its
-- offset; a union is one item the walk does not enter, as is a struct the
-- fuel does not reach. fuel as subTypesAt's
def leavesAt (mem : Mem) (fuel off : Nat) (ty : CType) : List (Nat × CType) :=
  match ty with
  | .array e len => (List.range len).flatMap fun i => leavesAt mem fuel (off + i * typeSize e) e
  | .struct tag _ _ _ =>
      if fuel = 0 then [(off, ty)] else
      if mem.unions.contains tag then [(off, ty)] else
      (mem.layouts.getD tag []).flatMap fun (mt, mo) => leavesAt mem (fuel - 1) (off + mo) mt
  | _ => [(off, ty)]
termination_by (fuel, sizeOf ty)

-- a scalar a store records over allocated storage: not a character type,
-- whose store leaves its bytes untyped, nor a union (6.5p6)
def typesBytes : CType → Bool
  | .scalar ⟨_, .char_⟩ _ | .scalar ⟨_, .plainChar_⟩ _ | .struct _ _ _ _ => false
  | _ => true

-- C11 6.5p6-7 on allocated storage, whose bytes each have no type or the
-- one the scalar stored over them gave (heapTys): a read of lv at off
-- checks each scalar of lv (leavesAt) a store would type, and each byte it
-- covers must be untyped or belong to a scalar that starts where it does,
-- has its size, and has a type it may read (aliasBase). a union, padding
-- and a character type are not checked
def heapReadOk (mem : Mem) (lv : CType) (b : BlockId) (off : Nat) : Bool :=
  (leavesAt mem mem.layouts.size off lv).all fun (o, t) =>
    !typesBytes t || (List.range (typeSize t)).all fun d =>
      match mem.heapTys[(b, o + d)]? with
      | none         => true
      | some (s, rt) => s == o && typeSize rt == typeSize t && aliasBase t rt

def memTrap : MemError → Trap
  | .null        => .nullDeref
  | .dead        => .deadDeref
  | .outOfBounds => .oobDeref
  | .readOnly    => .constWrite
  | .literal     => .literalWrite
  | .invalidBool => .invalidBool

-- the address of block b, with b as provenance
def objPtr (mem : Mem) (b : BlockId) : Ptr :=
  ⟨(mem.blocks[b]?.map (·.base)).getD 0, some b⟩

-- the element k of an array of len elements of type e at p (C11 6.5.2.1):
-- k must lie below len, or at it for an address alone (6.5.3.2p3, D8), so
-- a[1][7] in int a[4][5] traps though it stays inside the block
def elemPtr (name : String) (p : Ptr) (e : CType) (len : Nat) (iv : Value) (past : Bool) :
    Except Trap Ptr := do
  -- D5: an index computes an address
  if let .indet _ o := iv then throw o.trap
  let k := toInt iv
  if k < 0 || k > len || (k == len && !past) then throw (.indexOOB name k len)
  return ⟨p.addr + k.toNat * typeSize e, p.prov⟩

-- *p for a pointer p to an array, or a member of the struct or union p
-- points to, needs the whole object in p's live block (C11 6.5.3.2p4,
-- 6.5.6p8, D8)
def arrayAt (mem : Mem) (ty : CType) (p : Ptr) : Except Trap Unit := do
  let _ ← (loadBytes mem p (typeSize ty)).mapError memTrap

-- p + k elements of type ty (C11 6.5.6p8, D8): the result stays within p's
-- block or one past its end; a null or dangling p traps
def ptrAdd (mem : Mem) (ty : CType) (p : Ptr) (k : Int) : Except Trap Value := do
  let some b := p.prov | throw .ptrArithOOB
  let some blk := mem.blocks[b]? | throw .ptrArithOOB
  if !blk.live then throw .deadPtrUse
  let a : Int := p.addr + k * typeSize ty
  if a < blk.base || a > blk.base + blk.size then throw .ptrArithOOB
  return .ptr ty ⟨a.toNat, p.prov⟩

-- D8: a pointer into a freed block may be copied, nothing else (C11 6.2.4p2)
def notDead (mem : Mem) : Value → Except Trap Unit
  | .ptr _ ⟨_, some b⟩ => if mem.blocks[b]?.any (!·.live) then throw .deadPtrUse else pure ()
  | _                  => pure ()

-- C11 6.5p6-7: an object's stored value accessed through an lvalue type its
-- effective type does not allow is undefined; detection mode traps, defined
-- mode reads or writes the bytes, as gcc and clang do at -O0. a pointer with
-- no provenance, one into a dead block, or one whose access does not lie
-- whole in its block (inRange, as load and store take it) is left to the
-- access's own trap, which names the lifetime or the range (6.2.4p2).
-- allocated storage is checked only by a load (heapReadOk): a store gives
-- it its type (6.5p6), and it has no declared aggregate for a member's
-- struct to be checked against. load: a read not through a union member.
-- memb: a member access's member, its offset and type, for designOk; over
-- an array of scalars only that member's leaves count (overArray)
def effTypeOk (det : Bool) (mem : Mem) (ty : CType) (p : Ptr)
    (memb : Option (Nat × CType) := none) (load := false) : Except Trap Unit := do
  if !det then return ()
  let some b := p.prov | return ()
  let some blk := mem.blocks[b]? | return ()
  if !blk.live then return ()
  if !inRange blk p.addr (typeSize ty) then return ()
  let off := p.addr - blk.base
  if mem.heaps.contains b then
    if load && !heapReadOk mem ty b off then throw .aliasViolation
    return ()
  if let some (mo, mt) := memb then
    if overArray mem mt b (off + mo) then return ()
  if !aliasOk mem ty b off memb.isSome then throw .aliasViolation

-- a pointer operand's type, determinate or not
def ptrTy? : Value → Option CType
  | .ptr ty _          => some (.ptr ty false)
  | .indet (.ptr ty c) _ => some (.ptr ty c)
  | _                  => none

-- the storage the n never-written bytes at p are in: an allocated block's
-- are malloc's (7.22.3.4) but for a byte in a range realloc added (7.22.3.5)
def indetAt (mem : Mem) (p : Ptr) (n : Nat) : Indet :=
  match p.prov, p.prov.bind (mem.blocks[·]?) with
  | some b, some blk =>
      if !mem.heaps.contains b then .auto else
      let off := p.addr - blk.base
      let rs := mem.grown.getD b []
      let added (d : Nat) := blk.bytes[off + d]? == some .undef &&
        rs.any fun (s, e) => s ≤ off + d && off + d < e
      if (List.range n).any added then .realloc else .malloc
  | _, _ => .auto

-- a load at type ty; never-written bytes give an indeterminate value (D5);
-- a struct or union is its bytes, as they are (6.2.6.1p6); a pointer not
-- stored whole gets its provenance by synthesis (TS 6010); in detection mode
-- the lvalue type must be one 6.5p7 allows for the object; a read through a
-- union member (6.5.2.3p3) of allocated storage is not checked
def loadVal (det : Bool) (mem : Mem) (ty : CType) (p : Ptr) (viaU := false) :
    Except Trap Value := do
  effTypeOk det mem ty p (load := !viaU)
  if let .struct _ size _ _ := ty then
    return .agg ty (← (loadBytes mem p size).mapError memTrap)
  match ← (load mem (chunkOfType ty) p).mapError memTrap, ty with
  | .int _ v, .float dbl _ => return .flt dbl v.toNat
  | .int it v, _      => return .int it v
  | .ptr q, .ptr pt _ =>
      match (loadBytes mem p (chunkOfType ty).size).toOption.bind wholePtr? with
      | some _ => return .ptr pt q
      | none   => return .ptr pt ⟨q.addr, synth mem q.addr⟩
  | .ptr _, _         => throw (.notCore "ptr-load")
  | .indet _, _       => return .indet ty (indetAt mem p (chunkOfType ty).size)

-- two objects of unseq share a bit: one variable, or overlapping bits
def overlaps : String ⊕ (Nat × Nat) → String ⊕ (Nat × Nat) → Bool
  | .inl x, .inl y => x == y
  | .inr (a, s), .inr (b, t) => a < b + t && b < a + s
  | _, _ => false

mutual

-- an array lvalue (C11 6.3.2.1p3): the address of its first element, its
-- element type and length, and the variable it is reached from
def evalArr (mem : Mem) (env : Env) : CExpr → Except Trap (Ptr × CType × Nat × String)
  | .var n =>
      match env.objs[n]? with
      | some (.array e len, b) => return (objPtr mem b, e, len, n)
      | _                      => throw (.notCore "index-base")
  | .index b i => do
      let (p, e, len, n) ← evalArr mem env b
      let q ← elemPtr n p e len (← evalExpr mem env i) false
      match e with
      | .array e2 len2 => return (q, e2, len2, n)
      | _              => throw (.notCore "index-base")
  | .deref pe => do
      let n := match pe with | .var n | .binop _ (.var n) _ => n | _ => ""
      match ← evalExpr mem env pe with
      | .ptr (.array e len) p => do arrayAt mem (.array e len) p; return (p, e, len, n)
      | .indet _ o            => throw o.trap
      | _                     => throw (.notCore "index-base")
  | _ => throw (.notCore "index-base")
termination_by e => sizeOf e

-- a value's bytes, as a store writes them
def valCells : Value → List Memval
  | .int ty n  => encode (.int ty n)
  | .ptr _ q   => encode (.ptr q)
  | .indet ty _ => encode (.indet (chunkOfType ty))
  | .agg _ bs  => bs
  | .flt dbl b => encode (.int ⟨false, if dbl then .long_ else .int_⟩ b)

-- cells with bs written from off, in place
def setCells (cs : Array Memval) (off : Nat) (bs : List Memval) : Array Memval :=
  (bs.foldl (fun (cs, i) b => (cs.setIfInBounds i b, i + 1)) (cs, off)).1

-- a bit-field's bits from its item's value v of declared type ty: 0 or 1
-- for _Bool (6.3.1.2), otherwise v modulo 2^w; indeterminate, 0
def fieldBits (ty : CType) (w : Nat) : Value → Nat
  | .int _ n => match ty with
    | .scalar ⟨_, .bool_⟩ _ => if n == 0 then 0 else 1
    | _ => (n % (2 ^ w : Int)).toNat
  | _ => 0

-- a w-bit field of declared type ty in an expression (C11 6.3.1.1p2, as
-- clang applies it to every integer type): int below int's width; at it,
-- int for a signed type, unsigned int otherwise; wider, ty itself, where gcc
-- computes at the field's own width
def bitType (ty : CType) (w : Nat) : CType :=
  match ty with
  | .scalar it _ =>
      if w < x86_64.intWidth then .scalar ⟨true, .int_⟩ false
      else if w == x86_64.intWidth then .scalar ⟨it.signed, .int_⟩ false
      else .scalar it false
  | _ => .scalar ⟨true, .int_⟩ false

-- cells with the w bits from bit b of byte off on set to v, little-endian,
-- the other bits of those bytes kept; a fragment's byte is its address
-- byte, a byte never written 0
def setBits (cs : Array Memval) (off b w v : Nat) : Array Memval :=
  let n := (b + w + 7) / 8
  let old := (List.range n).foldr (fun i acc =>
    let c := match cs.getD (off + i) .undef with
      | .byte x => x.val | .frag p j => (addrByte p j).val | .undef => 0
    c + 256 * acc) 0
  setCells cs off (natBytes n (old % 2 ^ b + v * 2 ^ b + old / 2 ^ (b + w) * 2 ^ (b + w)))

-- pure evaluator for core-form expressions (no call/assign/incdec/ternary/comma)
def evalExpr (mem : Mem) (env : Env) : CExpr → Except Trap Value
  | .intlit v r s => match literalType x86_64 r s v with
      | .some ty => return mkVal ty v
      | .none    => throw (.unrepresentableLiteral v r s)
  | .fltlit d b => return .flt d b
  | .var n =>
      match env.scalars.get? n with
      | .none            =>
          -- an array is its first element's address (C11 6.3.2.1p3)
          match env.objs[n]? with
          | some (.array e _, b) => return .ptr e (objPtr mem b)
          | _                    => throw (.unboundVar n)
      | .some .none      => throw (.uninitRead n)
      | .some (.some v)  => return v
  | .index b i => do
      let (p, e, len, n) ← evalArr mem env b
      let q ← elemPtr n p e len (← evalExpr mem env i) false
      match e with
      | .array e2 _ => return .ptr e2 q
      | _           => do
          if env.detect then designOk mem env b
          loadVal env.detect mem e q (env.detect && viaUnion mem env b)
  | .unop op e => do
      let v ← evalExpr mem env e
      -- !p compares p with 0 (6.5.3.3p5)
      if op == "!" then notDead mem v
      evalUnop env.detect op v
  -- D5: the left operand decides what is evaluated next; the right one
  -- only gives the value
  | .binop "&&" l r => do
      let lv ← evalExpr mem env l
      if let .indet _ o := lv then throw o.trap
      notDead mem lv
      if isZero lv then return mkVal ⟨true, .int_⟩ 0
      let rv ← evalExpr mem env r
      if let .indet _ o := rv then return .indet (.scalar ⟨true, .int_⟩ false) o
      notDead mem rv
      return mkVal ⟨true, .int_⟩ (if isZero rv then 0 else 1)
  | .binop "||" l r => do
      let lv ← evalExpr mem env l
      if let .indet _ o := lv then throw o.trap
      notDead mem lv
      if !isZero lv then return mkVal ⟨true, .int_⟩ 1
      let rv ← evalExpr mem env r
      if let .indet _ o := rv then return .indet (.scalar ⟨true, .int_⟩ false) o
      notDead mem rv
      return mkVal ⟨true, .int_⟩ (if isZero rv then 0 else 1)
  | .binop "<<" l r => do
      let lv ← evalExpr mem env l
      let rv ← evalExpr mem env r
      evalShift env.detect true lv rv
  | .binop ">>" l r => do
      let lv ← evalExpr mem env l
      let rv ← evalExpr mem env r
      evalShift env.detect false lv rv
  | .binop op l r => do
      let lv ← evalExpr mem env l
      let rv ← evalExpr mem env r
      match lv, rv with
      -- == and != compare addresses (C11 6.5.9p6); <, <=, >, >= and -
      -- need both in one object (6.5.8p5, 6.5.6p9, D8), and - counts
      -- elements, a long (ptrdiff_t)
      | .ptr ty p, .ptr _ q => do
          notDead mem lv; notDead mem rv
          if op == "==" then return mkVal ⟨true, .int_⟩ (if p.addr == q.addr then 1 else 0)
          if op == "!=" then return mkVal ⟨true, .int_⟩ (if p.addr == q.addr then 0 else 1)
          if !["-", "<", "<=", ">", ">="].contains op then throw (.notCore "ptr-op")
          if p.prov.isNone || p.prov != q.prov then throw .crossObjectPtrOp
          if op == "-" then return mkVal x86_64.ptrdiff ((p.addr - q.addr : Int) / typeSize ty)
          applyBinopSame false op ⟨true, .long_⟩ p.addr q.addr
      | .ptr ty p, .int _ k =>
          if op == "+" then ptrAdd mem ty p k
          else if op == "-" then ptrAdd mem ty p (-k)
          else throw (.notCore "ptr-op")
      | .int _ k, .ptr ty p =>
          if op == "+" then ptrAdd mem ty p k else throw (.notCore "ptr-op")
      | _, _ => do
          -- D8 first: a dangling operand traps beside an indeterminate one
          notDead mem lv; notDead mem rv
          -- D5: with an indeterminate operand, + and - on a pointer give an
          -- indeterminate pointer, a comparison an indeterminate int, and
          -- p - q an indeterminate ptrdiff
          match ptrTy? lv, ptrTy? rv with
          | some _, some _ =>
              return .indet (.scalar (if op == "-" then x86_64.ptrdiff else ⟨true, .int_⟩) false)
                (indetOf [lv, rv])
          | some ty, none | none, some ty =>
              return .indet (if op == "+" || op == "-" then ty else .scalar ⟨true, .int_⟩ false)
                (indetOf [lv, rv])
          | none, none =>
              let (lc, rc) := conv lv rv
              applyBinop env.detect env.fold op lc rc
  | .cast ty e =>
      match ty with
      -- a pointer cast keeps address and provenance; an integer gives the
      -- address it reduces to and the live exposed block holding it (TS
      -- 6010 4.3.1), 0 the null pointer (6.3.2.3p3); in detection mode an
      -- address pt is not aligned for traps, either way (6.3.2.3p7 for a
      -- pointer source, p5 for an integer source)
      | .ptr pt _ => do
          let v ← evalExpr mem env e
          match v with
          | .indet _ o => return .indet ty o
          | _ => do
              let p ← match v with
                | .ptr _ p => pure p
                | .int _ 0 => pure (Ptr.mk 0 none)
                | .int _ _ =>
                    let a := (convert x86_64 x86_64.uintptr v).toIntVal.toNat
                    pure (Ptr.mk a (synth mem a))
                | _        => throw (.notCore "cast-ptr")
              -- an incomplete struct has alignment 0
              if env.detect && typeAlign pt != 0 && p.addr % typeAlign pt != 0 then throw .misaligned
              return .ptr pt p
      -- an integer or floating value to a floating type (6.3.1.4p2, 6.3.1.5)
      | .float d _ => do
          match ← evalExpr mem env e with
          | .indet _ o => return .indet ty o
          | .flt s b   => return .flt d (fltToFlt s d b)
          | .int _ n   => return .flt d (intToFlt d n)
          | _          => throw (.notCore "cast-float")
      | _ =>
        match ctypeToIntType ty with
        | .none    => throw (.notCore "cast-array")
        | .some it => do
            let v ← evalExpr mem env e
            if let .indet _ o := v then return .indet ty o
            -- a pointer to _Bool compares it with 0 (6.3.1.2)
            notDead mem v
            -- 6.3.2.3p6: an address a type narrower than 64 bits cannot
            -- hold is undefined; defined mode truncates, as gcc and clang
            -- do. addresses start above 2^32, so no such type holds an
            -- object's address (docs/semantics.md §5.13)
            if let .ptr _ p := v then
              if env.detect && it.rank != .bool_ && it.width x86_64 < 64 &&
                  (p.addr : Int) > it.maxVal x86_64 then
                throw .addrTruncated
            -- 6.3.1.4p1: out of range in detection mode, an infinity or NaN
            -- too, traps; defined mode gives gcc's value
            if let .flt d b := v then
              if env.detect && !fltFits it d b then throw .floatRange
              return fltToInt it d b
            return convert x86_64 it v
  | .call _ _      => throw (.notCore "call")
  | .callPtr _ _   => throw (.notCore "callptr")
  | .callNp _ _    => throw (.notCore "callnp")
  | .assign _ _ _  => throw (.notCore "assign")
  | .incdec _ _ _  => throw (.notCore "incdec")
  | .ternary _ _ _ => throw (.notCore "ternary")
  | .comma _ _     => throw (.notCore "comma")
  -- unreachable after resolveEnumsProg; present for exhaustiveness
  | .enumConst _   => throw (.notCore "enumConst")
  | .sizeofExpr _  => throw (.notCore "sizeof")
  | .member _ _ _  => throw (.notCore "member")
  | .initList _    => throw (.notCore "initializer")
  | .compound _ _  => throw (.notCore "compound literal")
  -- an object's value from its initializer: zero (C11 6.7.9p10, p21) but
  -- for the items, each at its offset, the later over the earlier (p19),
  -- a bit-field's in its bits only
  | .agg ty items => do
      let cells ← items.attach.foldlM (fun cs ⟨(_, off, bits, lty, e), _⟩ => do
        let v ← evalExpr mem env e
        return match bits with
          | some (b, w) => setBits cs off b w (fieldBits lty w v)
          | none => setCells cs off (valCells v)) (Array.replicate (typeSize ty) (.byte 0))
      return .agg ty cells.toList
  -- a member's address (C11 6.5.2.3p3, p4): the whole struct or union p
  -- points to lies in p's live block (D8), and the member sits off bytes in.
  -- forming it accesses nothing, so 6.5p7 is checked at the access through
  -- it (designOk), not here: &pb->y alone is no violation (docs §5.14)
  | .field p _ off ty => do
      match ← evalExpr mem env p with
      | .ptr sty q => do
          arrayAt mem sty q
          -- a flexible array member's first element (6.7.2.1p18)
          return .ptr (match ty with | .array t 0 => t | _ => ty) ⟨q.addr + off, q.prov⟩
      | .indet _ o => throw o.trap
      | _        => throw (.notCore "field")
  -- a bit-field's value (6.7.2.1p10): p's struct and the chain p goes
  -- through checked as designOk checks a member access, the struct its own
  -- member, since the field is no member of its unit's type; then
  -- the bits of the bytes the field lies in, sign-extended for a signed
  -- type, at bitType; a byte never written gives an indeterminate value
  | .bitfield p _ off shift width ty => do
      match ← evalExpr mem env p with
      | .ptr sty q => do
          arrayAt mem sty q
          effTypeOk env.detect mem sty q (some (0, sty))
          if env.detect then designOk mem env p
          let bt := bitType ty width
          let fq : Ptr := ⟨q.addr + off, q.prov⟩
          let n := (shift + width + 7) / 8
          let cells ← (loadBytes mem fq n).mapError memTrap
          match memvalsToNat cells, bt with
          | some u, .scalar it _ =>
              let v : Int := (u / 2 ^ shift % 2 ^ width : Nat)
              let signed := match ty with | .scalar t _ => t.signed | _ => false
              return mkVal it (if signed && v ≥ 2 ^ (width - 1) then v - 2 ^ width else v)
          | none, _ => return .indet bt (indetAt mem fq n)
          | _, _ => throw (.notCore "bitfield")
      | .indet _ o => throw o.trap
      | _        => throw (.notCore "bitfield")
  | .addrOf (.index b i) => do
      let (p, e, len, n) ← evalArr mem env b
      return .ptr e (← elemPtr n p e len (← evalExpr mem env i) true)
  -- the elaborator reads and writes a memory object x only as *&x
  | .addrOf (.var n) =>
      match env.objs[n]? with
      | .some (ty, b) => return .ptr ty (objPtr mem b)
      | .none         => throw (.notCore "addrof")
  | .addrOf _      => throw (.notCore "addrof")
  | .deref e => do
      let v ← evalExpr mem env e
      match v with
      -- an array is its first element's address (C11 6.3.2.1p3)
      | .ptr (.array e2 len) p => do arrayAt mem (.array e2 len) p; return .ptr e2 p
      | .ptr ty p => do
          if env.detect then designOk mem env e
          loadVal env.detect mem ty p (env.detect && viaUnion mem env e)
      -- D5: the address of a load
      | .indet _ o => throw o.trap
      | _         => throw (.notCore "deref")
  | .quiet e =>
      match evalExpr mem env e with
      | .ok v    => return v
      | .error _ => return mkVal ⟨true, .int_⟩ 0
  -- C11 6.5p2: one side writes an object the other side reads or writes
  | .unseq a b =>
      let la := a.attach.filterMap fun ⟨x, _⟩ => accLoc mem env x
      let lb := b.attach.filterMap fun ⟨x, _⟩ => accLoc mem env x
      if la.any fun (w, l) => lb.any fun (w', l') => (w || w') && overlaps l l' then
        throw .unsequenced
      else return mkVal ⟨true, .int_⟩ 0
termination_by e => sizeOf e
decreasing_by all_goals first
  | decreasing_tactic
  | (have := List.sizeOf_lt_of_mem ‹_ ∈ _›; simp_wf; omega)
  | (have := List.sizeOf_lt_of_mem ‹_ ∈ _›; simp only [Prod.mk.sizeOf_spec] at *; simp_wf; omega)

-- C11 6.5.2.3p3, p4: an access through p->m designates a member of an
-- object of p's own type, so 6.5p7 must allow that type for the object p
-- points to, not only m's type at m's offset. e is the address the access
-- goes through, walked as addrBase walks one (Elab.lean): a member, an
-- element, an array's decay, and + or - (6.5.2.1p2), not a cast. the
-- aggregate bullet counts only an object no member holds (whole), so
-- struct wrap {int x;} over struct pt's x is refused, over an int not.
-- over an array of scalars, the member's own leaves (effTypeOk's memb).
-- allocated storage is left alone (effTypeOk): access paths on it are not
-- checked (docs §5.15, deviation table). each caller has evaluated e in detection mode first, so the walk
-- evaluates with detection off: the same values, and linear, not
-- exponential, in a -> chain's depth
def designOk (mem : Mem) (env : Env) : CExpr → Except Trap Unit
  | .field p _ mo mt => do
      if let .ok (.ptr sty q) := evalExpr mem { env with detect := false } p then
        effTypeOk env.detect mem sty q (some (mo, mt))
      designOk mem env p
  | .index b _ | .addrOf (.index b _) => designOk mem env b
  | .deref x =>
      match evalExpr mem { env with detect := false } x with
      | .ok (.ptr (.array _ _) _) => designOk mem env x
      | _                         => pure ()
  | .binop op a b =>
      if op != "+" && op != "-" then pure () else
      match evalExpr mem { env with detect := false } a, evalExpr mem { env with detect := false } b with
      | .ok (.ptr _ _), .ok (.ptr _ _) => pure ()
      | .ok (.ptr _ _), _              => designOk mem env a
      | _, .ok (.ptr _ _)              => designOk mem env b
      | _, _                           => pure ()
  | _ => pure ()
termination_by e => sizeOf e

-- an access through the address e names a member of a union (6.5.2.3p3,
-- Mem.unions): e walked as designOk walks it
def viaUnion (mem : Mem) (env : Env) : CExpr → Bool
  | .field p _ _ _ =>
      (match evalExpr mem { env with detect := false } p with
       | .ok (.ptr (.struct tag _ _ _) _) => mem.unions.contains tag
       | _                                => false) || viaUnion mem env p
  | .index b _ | .addrOf (.index b _) => viaUnion mem env b
  | .deref x =>
      match evalExpr mem { env with detect := false } x with
      | .ok (.ptr (.array _ _) _) => viaUnion mem env x
      | _                         => false
  | .binop op a b =>
      if op != "+" && op != "-" then false else
      match evalExpr mem { env with detect := false } a, evalExpr mem { env with detect := false } b with
      | .ok (.ptr _ _), .ok (.ptr _ _) => false
      | .ok (.ptr _ _), _              => viaUnion mem env a
      | _, .ok (.ptr _ _)              => viaUnion mem env b
      | _, _                           => false
  | _ => false
termination_by e => sizeOf e

-- the object an access of unseq touches, when its guard is nonzero: a
-- variable's name, or its first bit and its size in bits, so two
-- bit-fields of one byte are two objects (6.5p2); none when it
-- did not run, or its object can't be found (the program traps there
-- itself, so the check leaves that trap to it)
def accLoc (mem : Mem) (env : Env) : CExpr × Bool × CExpr → Option (Bool × (String ⊕ (Nat × Nat)))
  | (g, w, lv) =>
      match evalExpr mem env g with
      | .ok (.indet _ _) => none
      | .ok gv =>
          if isZero gv then none else
          match lv with
          | .var x => if env.scalars.contains x then some (w, .inl x) else none
          | .index b i =>
              match evalArr mem env b, evalExpr mem env i with
              | .ok (p, e, len, n), .ok iv =>
                  match elemPtr n p e len iv false with
                  | .ok q => some (w, .inr (8 * q.addr, 8 * typeSize e))
                  | .error _ => none
              | _, _ => none
          | .deref pe =>
              match evalExpr mem env pe with
              -- in its live block, or not an object at all (null, one past
              -- the end: the program traps there itself)
              | .ok (.ptr ty p) =>
                  match arrayAt mem ty p with
                  | .ok _    => some (w, .inr (8 * p.addr, 8 * typeSize ty))
                  | .error _ => none
              | _ => none
          | .bitfield pe _ off shift width _ =>
              match evalExpr mem env pe with
              | .ok (.ptr ty p) =>
                  match arrayAt mem ty p with
                  | .ok _    => some (w, .inr (8 * (p.addr + off) + shift, width))
                  | .error _ => none
              | _ => none
          | _ => none
      | _ => none
termination_by x => sizeOf x

end

-- the blocks e exposes as it is evaluated: those of the pointers whose
-- bytes it reads at an integer type (TS 6010); an operand && or || skips
-- exposes nothing
def exposes (mem : Mem) (env : Env) : CExpr → List BlockId
  | .index b i =>
      let own := match evalArr mem env b, evalExpr mem env i with
        | .ok (p, e, len, n), .ok iv =>
            match elemPtr n p e len iv false with
            | .ok q => fragsAt mem e q
            | .error _ => []
        | _, _ => []
      own ++ exposes mem env b ++ exposes mem env i
  | .deref pe =>
      let own := match evalExpr mem env pe with
        | .ok (.ptr ty p) => fragsAt mem ty p
        | _ => []
      own ++ exposes mem env pe
  -- the bytes the field lies in, as the read loads them
  | .bitfield pe _ off shift width _ =>
      let own := match evalExpr mem env pe with
        | .ok (.ptr _ q) =>
            match loadBytes mem ⟨q.addr + off, q.prov⟩ ((shift + width + 7) / 8) with
            | .ok cells => cells.filterMap fun | .frag r _ => r.prov | _ => none
            | .error _ => []
        | _ => []
      own ++ exposes mem env pe
  | .binop op l r =>
      let skip := (op == "&&" || op == "||") &&
        match evalExpr mem env l with
        | .ok lv => (op == "&&") == isZero lv
        | .error _ => true
      exposes mem env l ++ (if skip then [] else exposes mem env r)
  -- an address reads nothing of its own
  | .addrOf (.index b i) => exposes mem env b ++ exposes mem env i
  -- a pointer cast to an integer type exposes its block (TS 6010 4.2.5);
  -- to _Bool it is only compared with null (6.3.1.2)
  | .cast ty e =>
      let own := match ctypeToIntType ty, evalExpr mem env e with
        | some it, .ok (.ptr _ p) => if it.rank == .bool_ then [] else p.prov.toList
        | _, _ => []
      own ++ exposes mem env e
  | .unop _ e | .quiet e | .field e _ _ _ => exposes mem env e
  | .agg _ items => items.attach.flatMap fun ⟨(_, _, _, _, e), _⟩ => exposes mem env e
  | .callPtr fe args => exposes mem env fe ++ args.attach.flatMap fun ⟨a, _⟩ => exposes mem env a
  -- a check evaluates each guard, and the address of each access whose
  -- guard is nonzero (accLoc), so an access reached through an integer
  -- needs the exposure as any other does; an address reads nothing of its
  -- own, so the lvalue's own load exposes nothing here. the lvalue's match
  -- names its equation, which the termination proof needs
  | .unseq a b =>
      let ran (g : CExpr) : Bool :=
        match evalExpr mem env g with
        | .ok (.indet _ _) => false
        | .ok gv         => !isZero gv
        | .error _       => false
      a.attach.flatMap (fun ⟨(g, _, lv), _⟩ =>
        exposes mem env g ++ (if !ran g then [] else
          match _h : lv with
          | .index b i => exposes mem env b ++ exposes mem env i
          | .deref pe  => exposes mem env pe
          | _          => [])) ++
      b.attach.flatMap (fun ⟨(g, _, lv), _⟩ =>
        exposes mem env g ++ (if !ran g then [] else
          match _h : lv with
          | .index b i => exposes mem env b ++ exposes mem env i
          | .deref pe  => exposes mem env pe
          | _          => []))
  | _ => []
termination_by e => sizeOf e
decreasing_by all_goals first
  | decreasing_tactic
  | (have := List.sizeOf_lt_of_mem ‹_ ∈ _›; simp only [Prod.mk.sizeOf_spec] at *; simp_wf; omega)
  | (have := List.sizeOf_lt_of_mem ‹_ ∈ _›; subst_vars
     simp only [Prod.mk.sizeOf_spec, CExpr.index.sizeOf_spec, CExpr.deref.sizeOf_spec] at *
     simp_wf; omega)
where
  -- the blocks of the pointer bytes a load at an integer or floating type
  -- ty reads at p
  fragsAt (mem : Mem) (ty : CType) (p : Ptr) : List BlockId :=
    match ty, loadBytes mem p (typeSize ty) with
    | .scalar _ _, .ok cells | .enum _ _, .ok cells | .float _ _, .ok cells =>
        cells.filterMap fun | .frag q _ => q.prov | _ => none
    | _, _ => []

-- the blocks es expose, evaluated in mem
def exposedBy (mem : Mem) (env : Env) (es : List CExpr) : List BlockId :=
  es.flatMap (exposes mem env)

-- a value D5 requires determinate: a condition, an index, a call argument,
-- a returned value
def evalDet (mem : Mem) (env : Env) (e : CExpr) : Except Trap Value := do
  match ← evalExpr mem env e with
  | .indet _ o => throw o.trap
  | v        => return v

-- a condition, compared with 0 (C11 6.8.4.1p2, 6.8.5p4), so not a dangling
-- pointer (D8)
def evalCond (mem : Mem) (env : Env) (e : CExpr) : Except Trap Value := do
  let v ← evalDet mem env e
  notDead mem v
  return v
