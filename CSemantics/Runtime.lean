import Std.Data.HashMap
import CSemantics.Ast

-- target ABI: per-rank widths and properties
structure Target where
  charWidth     : Nat   -- bits
  shortWidth    : Nat
  intWidth      : Nat
  longWidth     : Nat
  longLongWidth : Nat
  charSigned    : Bool  -- whether plain char is signed
  arithRShift   : Bool  -- signed >> is arithmetic (fills sign bit)
  -- the address types: sizeof's own (size_t), a pointer difference's
  -- (ptrdiff_t), and the integers a pointer round-trips through
  -- (uintptr_t, intptr_t); a program names them with typedef (6.7p3)
  size          : IntType
  uintptr       : IntType
  ptrdiff       : IntType
  intptr        : IntType

-- x86-64 System V LP64
def x86_64 : Target where
  charWidth     := 8
  shortWidth    := 16
  intWidth      := 32
  longWidth     := 64
  longLongWidth := 64
  charSigned    := true
  arithRShift   := true
  size          := ⟨false, .long_⟩
  uintptr       := ⟨false, .long_⟩
  ptrdiff       := ⟨true,  .long_⟩
  intptr        := ⟨true,  .long_⟩

-- plain char: signedness from target; never construct unsigned plainChar_ on x86_64
def mkCharType : IntType := ⟨x86_64.charSigned, .plainChar_⟩

-- width in bits per rank
def rankWidth (t : Target) : Rank → Nat
  | .bool_      => 1
  | .char_      => t.charWidth
  | .plainChar_ => t.charWidth
  | .short_     => t.shortWidth
  | .int_       => t.intWidth
  | .long_      => t.longWidth
  | .longLong_  => t.longLongWidth

def IntType.width (t : Target) (it : IntType) : Nat := rankWidth t it.rank

-- 2^width
def IntType.modulus (t : Target) (it : IntType) : Int := 2 ^ it.width t

-- representable range
def IntType.minVal (t : Target) (it : IntType) : Int :=
  if it.signed then -(it.modulus t / 2) else 0

def IntType.maxVal (t : Target) (it : IntType) : Int :=
  if it.signed then it.modulus t / 2 - 1 else it.modulus t - 1

-- rank order for already-promoted types (int ≤ long ≤ long long); the
-- sub-int ranks never occur here since promotion eliminates them first.
private def rankOrd : Rank → Nat
  | .bool_      => 0
  | .char_      => 1
  | .plainChar_ => 1
  | .short_     => 2
  | .int_       => 3
  | .long_      => 4
  | .longLong_  => 5

-- C11 6.3.1.1 integer promotion: sub-int ranks → signed int. Shared by
-- Eval.lean's promote (dynamic) and Types.lean (static).
def promoteType (it : IntType) : IntType :=
  match it.rank with
  | .bool_ | .char_ | .plainChar_ | .short_ => ⟨true, .int_⟩
  | _                                         => it

-- C11 6.3.1.8 usual arithmetic conversions: the common result type of two
-- already-promoted operand types. Shared by Eval.lean's conv (dynamic) and
-- Types.lean's convType (static) so the two cannot drift. The "signed type
-- can represent all values of the unsigned type" test compares WIDTHS
-- (IntType.maxVal), not rank: on this target long and long long share a
-- width (64 bits), so rank alone does not decide representability.
def usualArithType (t : Target) (a b : IntType) : IntType :=
  if a == b then a
  else if a.signed == b.signed then
    -- same signedness: lower rank converts to higher rank
    if rankOrd a.rank ≤ rankOrd b.rank then b else a
  else
    -- different signedness: ts = signed operand, tu = unsigned operand
    let (ts, tu) := if a.signed then (a, b) else (b, a)
    if rankOrd tu.rank ≥ rankOrd ts.rank then
      -- unsigned rank ≥ signed rank: signed converts to unsigned type
      tu
    else if ts.maxVal t ≥ tu.maxVal t then
      -- signed type can represent all values of unsigned type
      ts
    else
      -- neither: both convert to the unsigned version of the signed type
      ⟨false, ts.rank⟩

-- C11 6.3.1.8 with a floating operand: each operand's floating type (some
-- dbl) or none for an integer one; the common type is double when either
-- is, else float, and none when neither is floating. Shared by Eval.lean's
-- conv and Types.lean's arithType, as usualArithType is
def usualFltType : Option Bool → Option Bool → Option Bool
  | some a, some b => some (a || b)
  | some a, none | none, some a => some a
  | none, none => none

-- block identifier: index into Mem.blocks
abbrev BlockId := Nat

-- pointer value: address and provenance (D2); pointee type comes from the access
structure Ptr where
  addr : Nat
  prov : Option BlockId
  deriving Repr, BEq, DecidableEq

-- memory byte cell (D1): never written, a plain byte, or the i-th byte
-- of a stored pointer. Fin 256 (not UInt8): omega works on Fin's Nat val
-- directly, UInt8 wraps BitVec 8 which omega does not reason about.
inductive Memval where
  | undef
  | byte (b : Fin 256)
  | frag (p : Ptr) (i : Fin 8)
  deriving Repr, BEq, DecidableEq

-- the storage never-written bytes were read from, which names the J.2
-- entry of their use: an object's (6.2.4), malloc's block (7.22.3.4), or
-- the bytes realloc added (7.22.3.5)
inductive Indet where
  | auto | malloc | realloc
  deriving Repr, BEq

-- int: v is always in [minVal x86_64 ty, maxVal x86_64 ty]; use mkVal to construct
-- ptr: the pointee type its loads and stores use
-- indet: an indeterminate value of type ty (D5), read from never-written
-- bytes of storage o; it is copied and computed with until a use traps
-- agg: a struct or union value of type ty, its object's bytes, padding and
-- never-written bytes included (6.2.6.1p6: never a trap representation)
-- flt: bits is always below 2^32 for float (dbl false), 2^64 for double;
-- the value's bit pattern, a NaN's payload included
inductive Value where
  | int (ty : IntType) (v : Int)
  | ptr (pointee : CType) (p : Ptr)
  | indet (ty : CType) (o : Indet)
  | agg (ty : CType) (cells : List Memval)
  | flt (dbl : Bool) (bits : Nat)
  deriving Repr, BEq

instance : Inhabited Value := ⟨.int ⟨true, .int_⟩ 0⟩

-- extract the stored integer; a pointer gives its address, so converting
-- one to _Bool compares it with null (6.3.1.2); an indeterminate value or a
-- floating one has none, and every caller handles it first
def Value.toIntVal : Value → Int
  | .int _ v => v
  | .ptr _ p => p.addr
  | .indet _ _ => 0
  | .agg _ _ => 0
  | .flt _ _ => 0

-- wrap v into ty's range using x86_64 widths.
-- Int.% is Euclidean: r ∈ [0, m).  Nested if lets proofs split on ty.signed first,
-- then on the Prop `r ≥ m/2`, without any Bool.&& / decide round-trip.
def mkValFor (t : Target) (ty : IntType) (v : Int) : Value :=
  let m := ty.modulus t
  let r := v % m    -- in [0, m) since Int.% is Euclidean and modulus > 0
  .int ty (if ty.signed then (if r ≥ m / 2 then r - m else r) else r)

def mkVal (ty : IntType) (v : Int) : Value := mkValFor x86_64 ty v

-- C11 6.3.1.3 conversion; out-of-range signed wraps (documented deviation from ISO C).
-- _Bool destination (6.3.1.2): compares the source with zero instead of wrapping
-- the bit pattern, so convert always ends by passing a {0,1}-or-unchanged source
-- through mkValFor; this keeps convert_x86_inRange a direct mkVal_inRange instance.
private def convertSrc (dst : IntType) (v : Value) : Int :=
  match dst.rank with
  | .bool_ => if v.toIntVal == 0 then 0 else 1
  | _      => v.toIntVal

def convert (t : Target) (dst : IntType) (v : Value) : Value :=
  mkValFor t dst (convertSrc dst v)

-- a floating value's integer part, toward zero, exactly from its bits
-- (binary64 when dbl, else binary32); none for an infinity or a NaN
def fltTrunc (dbl : Bool) (b : Nat) : Option Int :=
  let (mw, ew, bias) : Nat × Nat × Int := if dbl then (52, 11, 1023) else (23, 8, 127)
  let m := b % 2 ^ mw
  let ex := b / 2 ^ mw % 2 ^ ew
  if ex == 2 ^ ew - 1 then none else
  -- a subnormal: the least normal exponent, no hidden bit
  let sig := if ex == 0 then m else m + 2 ^ mw
  let e : Int := (if ex == 0 then 1 else ex) - bias - mw
  let mag : Nat := if e ≥ 0 then sig * 2 ^ e.toNat else sig / 2 ^ (-e).toNat
  some (if b / 2 ^ (mw + ew) % 2 == 1 then -(mag : Int) else mag)

-- C11 6.3.1.4p1: dst holds the value's integer part; _Bool holds every
-- value, compared with 0 (6.3.1.2)
def fltFits (dst : IntType) (dbl : Bool) (b : Nat) : Bool :=
  dst.rank == .bool_ ||
    match fltTrunc dbl b with
    | some t => dst.minVal x86_64 ≤ t && t ≤ dst.maxVal x86_64
    | none   => false

-- a floating value to integer type dst: its integer part when dst holds it,
-- else plain gcc -O0's value: cvttss2si or cvttsd2si, whose result out of
-- its 32 or 64 bits is their least value, at 32 bits for int and narrower,
-- at 64 for unsigned int and wider, reduced to dst; an unsigned long from
-- 2^63 up converted less 2^63, then 2^63 added; to _Bool 0 for either
-- zero, else 1, a NaN included (6.3.1.2)
def fltToInt (dst : IntType) (dbl : Bool) (b : Nat) : Value :=
  let t := fltTrunc dbl b
  let cvt (w : Nat) : Option Int → Int
    | some x => if -2 ^ (w - 1) ≤ x && x < 2 ^ (w - 1) then x else -2 ^ (w - 1)
    | none   => -2 ^ (w - 1)
  match dst.rank, dst.signed with
  | .bool_, _ => mkVal dst (if b % 2 ^ (if dbl then 63 else 31) == 0 then 0 else 1)
  | .long_, false | .longLong_, false =>
    -- +inf is above 2^63 too, a NaN not
    let big : Bool := match t with
      | some x => decide (x ≥ 2 ^ 63)
      | none   => b == (if dbl then 0x7ff0000000000000 else 0x7f800000)
    if big then mkVal dst (cvt 64 (t.map (· - 2 ^ 63)) + 2 ^ 63) else mkVal dst (cvt 64 t)
  | .int_, false | .long_, true | .longLong_, true => mkVal dst (cvt 64 t)
  | _, _ => mkVal dst (cvt 32 t)

-- C11 6.3.1.4p2: an integer to a floating type, rounded once to nearest
-- even, straight to it, never a float through double
def intToFlt (dbl : Bool) (v : Int) : Nat :=
  if dbl then
    (if v < 0 then (Int64.ofInt v).toFloat else (UInt64.ofNat v.toNat).toFloat).toBits.toNat
  else
    (if v < 0 then (Int64.ofInt v).toFloat32 else (UInt64.ofNat v.toNat).toFloat32).toBits.toNat

-- an infinity's bits, its sign 0
def fltInf (dbl : Bool) : Nat := if dbl then 0x7ff0000000000000 else 0x7f800000

-- n / d, d > 0, rounded once to nearest, ties to even (F.3): its bits, an
-- infinity past the greatest finite value; and whether it is out of range,
-- an overflow, or inexact and tiny after rounding: rounded to p bits with
-- no least exponent, still below the least normal, as x86-64 detects it
def fltRound (dbl : Bool) (n d : Nat) : Nat × Bool :=
  if n == 0 then (0, false) else
  let (p, lo) : Nat × Int := if dbl then (53, -1074) else (24, -149)
  let frac (q : Int) : Nat × Nat := (n * 2 ^ (-q).toNat, d * 2 ^ q.toNat)
  -- the least q from lo up with n / (d * 2^q) below 2^p
  let q := max lo ((n.log2 : Int) - d.log2 - p)
  let q := if (frac q).1 < (frac q).2 * 2 ^ p then q else q + 1
  let (a, b) := frac q
  let m := a / b
  let r := a % b
  let m := if 2 * r > b || (2 * r == b && m % 2 == 1) then m + 1 else m
  -- a carry to 2^p is the next exponent's least
  let bits := (q - lo).toNat * 2 ^ (p - 1) + m
  if bits ≥ fltInf dbl then (fltInf dbl, true)
  -- from a quarter of lo's unit below the least normal up, rounding to p
  -- bits gives it
  else (bits, r != 0 && n * 2 ^ (2 - lo).toNat < (2 ^ (p + 1) - 1) * d)

-- m * b^x, b 10 or 2, as fltRound gives it; an exponent far out of range
-- decides alone, so no power past it is built
def fltScale (dbl : Bool) (m b : Nat) (x : Int) : Nat × Bool :=
  if m == 0 then (0, false)
  else if x > 1100 then (fltInf dbl, true)
  else if -x > m.log2 + 1200 then (0, true)
  else fltRound dbl (m * b ^ x.toNat) (b ^ (-x).toNat)

-- C11 6.3.1.5, Annex F: float to double exact, double to float rounded to
-- nearest even, an infinity out of range; a NaN on its bits, as cvtss2sd
-- and cvtsd2ss give it, since Lean canonicalizes NaNs: quieted, its sign
-- kept, its payload shifted left 29 bits to double, its top 22 kept to float
def fltToFlt (src dst : Bool) (b : Nat) : Nat :=
  if src == dst then b
  else if src then
    if b / 2 ^ 52 % 2 ^ 11 == 2047 && b % 2 ^ 52 != 0 then
      b / 2 ^ 63 * 2 ^ 31 + 0x7fc00000 + b % 2 ^ 51 / 2 ^ 29
    else (Float.ofBits (UInt64.ofNat b)).toFloat32.toBits.toNat
  else
    if b / 2 ^ 23 % 2 ^ 8 == 255 && b % 2 ^ 23 != 0 then
      b / 2 ^ 31 * 2 ^ 63 + 0x7ff8000000000000 + b % 2 ^ 22 * 2 ^ 29
    else (Float32.ofBits (UInt32.ofNat b)).toFloat.toBits.toNat

-- a NaN's bits: the exponent all ones, the fraction not 0
def fltNaN (dbl : Bool) (b : Nat) : Bool :=
  let mw := if dbl then 52 else 23
  b / 2 ^ mw % 2 ^ (if dbl then 11 else 8) == (if dbl then 2047 else 255) && b % 2 ^ mw != 0

-- 7.12's exact functions, from the operands' bits to the result's, all of
-- one type, on integers alone: each value exact, or rounded once by fltRound,
-- a float's never through double. a NaN operand comes back quieted, its sign
-- and payload kept (F.10p11), but from fabs and fabsf

-- the sign bit, alone
def fltTop (dbl : Bool) : Nat := 2 ^ (if dbl then 63 else 31)

def fltNeg (dbl : Bool) (b : Nat) : Bool := b / fltTop dbl == 1

-- |x| of a finite x as m * 2^e: a subnormal has the least normal's
-- exponent and no hidden bit
def fltMag (dbl : Bool) (b : Nat) : Nat × Int :=
  let (mw, ew, bias) : Nat × Nat × Int := if dbl then (52, 11, 1023) else (23, 8, 127)
  let m := b % 2 ^ mw
  let ex : Nat := b / 2 ^ mw % 2 ^ ew
  if ex == 0 then (m, 1 - bias - mw) else (m + 2 ^ mw, ex - bias - mw)

def fltQuiet (dbl : Bool) (b : Nat) : Nat :=
  let q := 2 ^ (if dbl then 51 else 22)
  if b / q % 2 == 1 then b else b + q

-- the NaN of an invalid operation on none, as x86-64 gives it
def fltBad (dbl : Bool) : Nat := if dbl then 0xfff8000000000000 else 0xffc00000

-- mag's bits with a sign
def fltSign (dbl neg : Bool) (mag : Nat) : Nat := if neg then mag + fltTop dbl else mag

-- 7.12.7.2, F.10.4.2: the sign bit cleared, a NaN's too, unquieted
def mathAbs (dbl : Bool) (b : Nat) : Nat := b % fltTop dbl

-- 7.12.9, F.10.6: x to an integer, its sign kept on a zero; up neg r d says
-- whether the magnitude's fraction r / d, not 0, goes up to the next integer
def mathInt (up : Bool → Nat → Nat → Bool) (dbl : Bool) (b : Nat) : Nat :=
  if fltNaN dbl b then fltQuiet dbl b else
  let (m, e) := fltMag dbl b
  -- an integer already, or an infinity
  if e ≥ 0 then b else
  let neg := fltNeg dbl b
  let d := 2 ^ (-e).toNat
  let r := m % d
  fltSign dbl neg (fltRound dbl (m / d + if r != 0 && up neg r d then 1 else 0) 1).1

def mathFloor : Bool → Nat → Nat := mathInt fun neg _ _ => neg
def mathCeil : Bool → Nat → Nat := mathInt fun neg _ _ => !neg
def mathTrunc : Bool → Nat → Nat := mathInt fun _ _ _ => false
-- halves away from zero (7.12.9.6p2)
def mathRound : Bool → Nat → Nat := mathInt fun _ r d => 2 * r ≥ d

-- 7.12.7.5, F.10.4.5: the root of m * 2^e, e made even and m at least 110
-- bits, so its integer root has 55, enough for both types; one bit more, set
-- when that is inexact, leaves fltRound the only rounding
def mathSqrt (dbl : Bool) (b : Nat) : Nat :=
  if fltNaN dbl b then fltQuiet dbl b
  else if mathAbs dbl b == 0 || b == fltInf dbl then b
  else if fltNeg dbl b then fltBad dbl else
  let (m, e) := fltMag dbl b
  let k := 110 - m.log2
  let k := if (e - k) % 2 == 0 then k else k + 1
  let n := m * 2 ^ k
  let s := n.sqrt
  (fltScale dbl (2 * s + if s * s == n then 0 else 1) 2 ((e - k) / 2 - 1)).1

-- 7.12.10.1, F.10.7.1: x - n * y, n the quotient toward zero, so the
-- significands' remainder at the lesser exponent, exact, with x's sign. of
-- two NaNs x's
def mathMod (dbl : Bool) (x y : Nat) : Nat :=
  if fltNaN dbl x then fltQuiet dbl x
  else if fltNaN dbl y then fltQuiet dbl y
  else if mathAbs dbl x == fltInf dbl || mathAbs dbl y == 0 then fltBad dbl
  else if mathAbs dbl y == fltInf dbl then x else
  let ((mx, ex), (my, ey)) := (fltMag dbl x, fltMag dbl y)
  let e := min ex ey
  fltSign dbl (fltNeg dbl x)
    (fltScale dbl (mx * 2 ^ (ex - e).toNat % (my * 2 ^ (ey - e).toNat)) 2 e).1

-- 7.12.13.1, F.10.10.1: x * y + z, one integer at the lesser exponent,
-- rounded once. of several NaNs y's, then x's, then z's, as x86-64 gives
def mathFma (dbl : Bool) (x y z : Nat) : Nat :=
  let inf := fltInf dbl
  let neg := fltNeg dbl x != fltNeg dbl y
  if fltNaN dbl y then fltQuiet dbl y
  else if fltNaN dbl x then fltQuiet dbl x
  else if fltNaN dbl z then fltQuiet dbl z
  else if mathAbs dbl x == inf || mathAbs dbl y == inf then
    if mathAbs dbl x == 0 || mathAbs dbl y == 0 || (mathAbs dbl z == inf && fltNeg dbl z != neg)
    then fltBad dbl
    else fltSign dbl neg inf
  else if mathAbs dbl z == inf then z else
  let ((mx, ex), (my, ey), (mz, ez)) := (fltMag dbl x, fltMag dbl y, fltMag dbl z)
  let e := min (ex + ey) ez
  let sg (neg : Bool) (m : Nat) : Int := if neg then -m else m
  let s := sg neg (mx * my * 2 ^ (ex + ey - e).toNat) +
    sg (fltNeg dbl z) (mz * 2 ^ (ez - e).toNat)
  -- an exact zero sum is -0 only of two negative terms
  if s == 0 then fltSign dbl (neg && fltNeg dbl z) 0
  else fltSign dbl (s < 0) (fltScale dbl s.natAbs 2 e).1

-- Reduce the five concrete powers to numerals so omega can handle modular arithmetic.
-- rfl suffices because Lean's kernel evaluates these definitionally.
@[simp] private theorem two_pow_1  : (2 : Int) ^ (1  : Nat) = 2                    := rfl
@[simp] private theorem two_pow_8  : (2 : Int) ^ (8  : Nat) = 256                  := rfl
@[simp] private theorem two_pow_16 : (2 : Int) ^ (16 : Nat) = 65536                := rfl
@[simp] private theorem two_pow_32 : (2 : Int) ^ (32 : Nat) = 4294967296           := rfl
@[simp] private theorem two_pow_64 : (2 : Int) ^ (64 : Nat) = 18446744073709551616 := rfl

-- `if (false : Bool) then a else b` and `if (true : Bool) then a else b` are definitionally
-- equal to `b` and `a` respectively (kernel ι-reduces the DecidableEq Bool instance).
-- simp only [..] does not automatically apply these via whnf alone, so we register them.
@[simp] private theorem if_false_bool {α : Sort u} (a b : α) :
    (if (false : Bool) then a else b) = b := rfl
@[simp] private theorem if_true_bool {α : Sort u} (a b : α) :
    (if (true : Bool) then a else b) = a := rfl

-- in-range invariant for mkVal on x86_64.
-- mkValFor uses nested if: cases signed reduces the outer Bool ite; cases rank + two_pow_*
-- yield concrete modulii; split on the Prop ite `r ≥ m/2`, then omega closes both branches.
theorem mkVal_inRange (ty : IntType) (v : Int) :
    ty.minVal x86_64 ≤ (mkVal ty v).toIntVal ∧ (mkVal ty v).toIntVal ≤ ty.maxVal x86_64 := by
  rcases ty with ⟨signed, rank⟩
  cases signed
  · -- unsigned: if_false_bool needed; Bool→Prop coercion makes if(false:Bool) into
    -- (false=true:Prop) which ite_false doesn't match without this helper.
    cases rank <;>
      simp only [mkVal, mkValFor, Value.toIntVal, IntType.minVal, IntType.maxVal, IntType.modulus,
                 IntType.width, rankWidth, x86_64, if_false_bool,
                 two_pow_1, two_pow_8, two_pow_16, two_pow_32, two_pow_64] <;>
      omega
  · -- signed: eq_self_iff_true reduces (true:Bool)=true → True; ite_true then reduces
    -- the outer ite; omega handles the remaining Prop ite on r ≥ m/2.
    cases rank <;>
      simp only [mkVal, mkValFor, Value.toIntVal, IntType.minVal, IntType.maxVal, IntType.modulus,
                 IntType.width, rankWidth, x86_64, ite_true,
                 two_pow_1, two_pow_8, two_pow_16, two_pow_32, two_pow_64] <;>
      omega

/-- info: 'mkVal_inRange' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in #print axioms mkVal_inRange

-- idempotence: wrapping an already-in-range value is identity.
-- hlo/hhi give omega the range of (mkVal ty v).toIntVal; split on `r ≥ m/2` in the outer
-- mkVal, and omega uses those bounds to prove both branches equal the original value.
theorem mkVal_idem (ty : IntType) (v : Int) :
    mkVal ty (mkVal ty v).toIntVal = mkVal ty v := by
  have ⟨hlo, hhi⟩ := mkVal_inRange ty v
  rcases ty with ⟨signed, rank⟩
  cases signed
  · cases rank <;>
      simp only [mkVal, mkValFor, Value.toIntVal, IntType.minVal, IntType.maxVal, IntType.modulus,
                 IntType.width, rankWidth, x86_64, if_false_bool,
                 Value.int.injEq, true_and,
                 two_pow_1, two_pow_8, two_pow_16, two_pow_32, two_pow_64] at * <;>
      omega
  · cases rank <;>
      simp only [mkVal, mkValFor, Value.toIntVal, IntType.minVal, IntType.maxVal, IntType.modulus,
                 IntType.width, rankWidth, x86_64, ite_true,
                 Value.int.injEq, true_and,
                 two_pow_1, two_pow_8, two_pow_16, two_pow_32, two_pow_64] at * <;>
      omega

/-- info: 'mkVal_idem' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in #print axioms mkVal_idem

-- for unsigned types, the stored value equals v reduced modulo the type's modulus.
theorem mkVal_unsigned_mod (ty : IntType) (hS : ty.signed = false) (v : Int) :
    (mkVal ty v).toIntVal = v % ty.modulus x86_64 := by
  rcases ty with ⟨signed, rank⟩
  cases signed
  · cases rank <;>
      simp only [mkVal, mkValFor, Value.toIntVal, IntType.modulus, IntType.width, rankWidth, x86_64,
                 if_false_bool, two_pow_1, two_pow_8, two_pow_16, two_pow_32, two_pow_64] <;>
      omega
  · simp at hS

/-- info: 'mkVal_unsigned_mod' depends on axioms: [propext] -/
#guard_msgs in #print axioms mkVal_unsigned_mod

-- convert_inRange: in-range guarantee for convert on x86_64
theorem convert_x86_inRange (dst : IntType) (v : Value) :
    dst.minVal x86_64 ≤ (convert x86_64 dst v).toIntVal ∧
    (convert x86_64 dst v).toIntVal ≤ dst.maxVal x86_64 :=
  mkVal_inRange dst (convertSrc dst v)

/-- info: 'convert_x86_inRange' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in #print axioms convert_x86_inRange

-- mkVal_id_of_inRange: mkVal is the identity when v is already in the type's range.
-- x86_64 only: proof reduces 2^w to concrete values via two_pow_* so omega can handle
-- the modular identity.  A general-Target version would need Int.emod_eq_of_lt for
-- abstract 2^w, which is not in the current import set.
theorem mkVal_id_of_inRange (ty : IntType) (v : Int)
    (hlo : ty.minVal x86_64 ≤ v) (hhi : v ≤ ty.maxVal x86_64) :
    mkVal ty v = .int ty v := by
  rcases ty with ⟨signed, rank⟩
  cases signed
  · cases rank <;>
      simp only [mkVal, mkValFor, IntType.minVal, IntType.maxVal, IntType.modulus,
                 IntType.width, rankWidth, x86_64, if_false_bool,
                 Value.int.injEq, true_and,
                 two_pow_1, two_pow_8, two_pow_16, two_pow_32, two_pow_64] at * <;>
      omega
  · cases rank <;>
      simp only [mkVal, mkValFor, IntType.minVal, IntType.maxVal, IntType.modulus,
                 IntType.width, rankWidth, x86_64, ite_true,
                 Value.int.injEq, true_and,
                 two_pow_1, two_pow_8, two_pow_16, two_pow_32, two_pow_64] at * <;>
      omega

/-- info: 'mkVal_id_of_inRange' depends on axioms: [propext, Quot.sound] -/
#guard_msgs in #print axioms mkVal_id_of_inRange

-- convertSrc_stable_inRange: once a value's toIntVal already lies in dst's range,
-- convertSrc's bool-rank zero-compare picks out the same wrapped value as the
-- identity branch does on every other rank (the 1-bit type only ever stores
-- "zero" or "nonzero", and mkValFor's own wraparound reconstructs whichever of
-- the two dst already represents).  This is what lets convert_idem and
-- convert_id_of_inRange go through unchanged despite the bool_ special case.
private theorem convertSrc_stable_inRange (dst : IntType) (x : Value)
    (hlo : dst.minVal x86_64 ≤ x.toIntVal) (hhi : x.toIntVal ≤ dst.maxVal x86_64) :
    mkVal dst (convertSrc dst x) = mkVal dst x.toIntVal := by
  rcases dst with ⟨signed, rank⟩
  cases rank with
  | bool_ =>
      cases signed <;>
        (simp only [IntType.minVal, IntType.maxVal, IntType.modulus, IntType.width, rankWidth,
                    if_false_bool, two_pow_1] at hlo hhi
         simp only [convertSrc]
         rcases (by omega : x.toIntVal = 0 ∨ x.toIntVal = 1 ∨ x.toIntVal = -1) with h | h | h <;>
           (rw [h]; rfl))
  | char_ | plainChar_ | short_ | int_ | long_ | longLong_ =>
      simp only [convertSrc]

-- convert_idem: convert on x86_64 is idempotent.
-- convert x86_64 dst v = mkVal dst (convertSrc dst v); convertSrc_stable_inRange collapses
-- the re-converted source back to the plain toIntVal, then mkVal_idem finishes as before.
theorem convert_idem (dst : IntType) (v : Value) :
    convert x86_64 dst (convert x86_64 dst v) = convert x86_64 dst v := by
  show mkVal dst (convertSrc dst (mkVal dst (convertSrc dst v))) = mkVal dst (convertSrc dst v)
  rw [convertSrc_stable_inRange dst (mkVal dst (convertSrc dst v))
        (mkVal_inRange dst (convertSrc dst v)).1 (mkVal_inRange dst (convertSrc dst v)).2]
  exact mkVal_idem dst (convertSrc dst v)

/-- info: 'convert_idem' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in #print axioms convert_idem

-- convert_id_of_inRange: convert is the identity when the value is already in the
-- destination type's range.  x86_64 only for the same reason as mkVal_id_of_inRange.
theorem convert_id_of_inRange (dst : IntType) (v : Value)
    (hlo : dst.minVal x86_64 ≤ v.toIntVal) (hhi : v.toIntVal ≤ dst.maxVal x86_64) :
    convert x86_64 dst v = .int dst v.toIntVal := by
  show mkVal dst (convertSrc dst v) = .int dst v.toIntVal
  rw [convertSrc_stable_inRange dst v hlo hhi]
  exact mkVal_id_of_inRange dst v.toIntVal hlo hhi

/-- info: 'convert_id_of_inRange' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in #print axioms convert_id_of_inRange

-- convert_bool: C11 6.3.1.2 — converting to the canonical (unsigned) _Bool type
-- compares the source with zero, rather than reducing its bit pattern modulo 2
-- (so e.g. 2, 256, and 4294967296 all convert to 1, not 0).
theorem convert_bool (dst : IntType) (v : Value)
    (hb : dst.rank = .bool_) (hs : dst.signed = false) :
    (convert x86_64 dst v).toIntVal = if v.toIntVal = 0 then 0 else 1 := by
  rcases dst with ⟨signed, rank⟩
  subst hb; subst hs
  simp [convert, convertSrc, mkValFor, Value.toIntVal.eq_1, IntType.modulus, IntType.width,
        rankWidth, two_pow_1]
  split <;> simp_all

/-- info: 'convert_bool' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in #print axioms convert_bool

-- scalars: none = declared but not yet assigned (reading traps)
-- objs: memory objects (arrays and address-taken variables) and their blocks
-- detect: the run traps on signed overflow instead of wrapping (detection
-- mode, ADR 0017); a call's environment inherits it
-- fold: a static's initializer, folded before the run (initStatics)
structure Env where
  scalars : Std.HashMap String (Option Value)
  objs    : Std.HashMap String (CType × BlockId) := ∅
  detect  : Bool := false
  fold    : Bool := false
  deriving Repr, BEq

-- structured trap reasons; never strings
inductive Trap where
  | divByZero | modByZero | shiftOverflow
  | divOverflow                               -- INT_MIN / -1 for signed types
  | indexOOB        (name : String) (idx : Int) (len : Nat)
  | unboundVar      (name : String)
  | uninitRead      (name : String)           -- declared but never assigned
  | notCore         (constructor : String)    -- surface-only in evalExpr
  | unknownFunction (name : String)           -- call to undeclared function
  | unknownLabel    (name : String)           -- goto whose label or own position is not found
  | noReturnValue          (fn : String)             -- dest=some but callee returned void
  | unrepresentableLiteral (v : Int) (radix : LitRadix) (suffix : String)
  | nullDeref | deadDeref | oobDeref | constWrite
  | literalWrite                              -- a write to a string literal (6.4.5p7)
  | invalidBool                               -- a _Bool object's byte is not 0 or 1
  | indetUse                                  -- an indeterminate value used (D5)
  | ptrArithOOB                               -- arithmetic leaves the block (D8)
  | deadPtrUse                                -- a dangling pointer used, not copied (D8)
  | crossObjectPtrOp                          -- <, <=, >, >= or - across objects (D8)
  | signedOverflow                            -- detection mode: + - * or << leaves the signed type
  | badLeftShift                              -- detection mode: a negative value left-shifted, or a result outside the signed type
  | unsequenced                               -- two evaluations with no order between them, one writing an object the other accesses
  | misaligned                                -- detection mode: a pointer cast to a type its address is not aligned for
  | addrTruncated                             -- detection mode: an address cast to an integer type too narrow for it
  | aliasViolation                            -- detection mode: an access through an lvalue type the object's effective type does not allow (6.5p7)
  | doubleFree                                -- free of a block already deallocated (7.22.3.3)
  | invalidFree                               -- free of a pointer no allocation returned (7.22.3.3)
  | mallocIndet                               -- indetUse of bytes malloc gave (7.22.3.4)
  | reallocIndet                              -- indetUse of bytes realloc added (7.22.3.5)
  | badFnCall                                 -- a call through a pointer to no function, or to one of an incompatible type (6.3.2.3p8)
  | argCount (fn : String)                    -- a call through a declaration without a prototype, its argument count not fn's (6.5.2.2p6)
  | argType  (fn : String)                    -- the same, a promoted argument's type not its parameter's (6.5.2.2p6)
  | badStream                                 -- a stream argument not one of the three, null included (7.1.4p1)
  | fmtArg                                    -- detection mode: an argument for a conversion's signed or unsigned counterpart whose value is not representable in both (7.21.6.1p9, 7.16.1.1p2)
  | scanRange                                 -- a formatted input conversion's result that its object cannot represent, or an object of the conversion's other signedness (7.21.6.2p10, p12)
  | nullArg                                  -- detection mode: a null pointer where a library function's parameter needs a valid one (7.1.4p1)
  | arrayArg                                  -- detection mode: an access past the array a library function's pointer argument points into (7.1.4p1)
  | overlap                                   -- a copy between overlapping objects, other than memmove's (7.24.2.1p2, 7.24.2.3p2, 7.24.2.4p2, 7.24.3.1p2, 7.24.3.2p2)
  | ctypeArg                                  -- detection mode: a character handling function's argument neither EOF nor representable as unsigned char (7.4p1)
  | convRange                                 -- detection mode: a conversion function's result that its type cannot represent (7.22.1p1)
  | floatRange                                -- detection mode: a floating value converted to an integer type that cannot represent its integer part, or an infinity or NaN (6.3.1.4p1)
  | aborted                                   -- a call of abort (7.22.4.1): defined behavior, no undefined one
  deriving Repr, BEq

-- the trap a use of an indeterminate value read from o is
def Indet.trap : Indet → Trap
  | .auto => .indetUse
  | .malloc => .mallocIndet
  | .realloc => .reallocIndet

-- the C11 Annex J.2 entries a trap is, counting J.2's bullets in order
-- (ADR 0018); empty for aborted, which is defined behavior (7.22.4.1), and
-- for traps no validated program reaches at run time
def Trap.j2 : Trap → List Nat
  | .divByZero | .modByZero => [45]
  | .shiftOverflow => [51]
  | .divOverflow | .signedOverflow => [36]
  | .indexOOB _ _ _ => [49]
  | .uninitRead _ | .indetUse => [11]
  | .nullDeref => [43]
  | .deadDeref => [9]
  | .oobDeref => [47]
  | .constWrite => [64]
  | .literalWrite => [33]
  | .invalidBool => [12]
  | .ptrArithOOB => [46]
  | .deadPtrUse => [10]
  | .crossObjectPtrOp => [48, 53]
  | .noReturnValue _ => [88]
  | .badLeftShift => [52]
  | .unsequenced => [35]
  | .floatRange => [17]
  | .addrTruncated => [24]
  | .misaligned => [25]
  | .badFnCall => [26]
  | .aliasViolation => [37]
  | .argCount _ => [38]
  | .argType _ => [39]
  | .overlap => [100]
  | .badStream | .nullArg => [108]
  | .arrayArg => [109]
  | .ctypeArg => [113]
  | .convRange => [119]
  | .fmtArg => [153]
  | .scanRange => [165]
  | .doubleFree | .invalidFree => [179]
  | .mallocIndet => [180]
  | .reallocIndet => [181]
  | .aborted => []
  | .unboundVar _ | .notCore _ | .unknownFunction _ | .unknownLabel _
  | .unrepresentableLiteral _ _ _ => []

-- the clauses J.2 cites for its entry n
def j2Clause : Nat → String
  | 9 | 10 => "6.2.4" | 11 => "6.2.4, 6.7.9, 6.8" | 12 => "6.2.6.1" | 17 => "6.3.1.4" | 24 | 25 | 26 => "6.3.2.3"
  | 35 | 36 | 37 => "6.5" | 38 | 39 => "6.5.2.2" | 43 => "6.5.3.2" | 45 => "6.5.5" | 46 | 47 | 48 | 49 => "6.5.6"
  | 33 => "6.4.5" | 51 | 52 => "6.5.7" | 53 => "6.5.8" | 64 => "6.7.3" | 88 => "6.9.1"
  | 100 => "7" | 108 | 109 => "7.1.4" | 113 => "7.4"
  | 119 => "7.8.2.1, 7.8.2.2, 7.8.2.3, 7.8.2.4, 7.22.6.1, 7.22.6.2, 7.22.1" | 153 => "7.21.6.1, 7.21.6.2, 7.29.2.1, 7.29.2.2" | 165 => "7.21.6.2, 7.29.2.2"
  | 179 => "7.22.3.3, 7.22.3.5" | 180 => "7.22.3.4" | 181 => "7.22.3.5"
  | _ => ""

-- continuation frames
-- loop carries the location where the while was entered (for loop-retest trap reporting)
inductive Kont where
  | stop
  | seq  (rest : List CStmt) (k : Kont)
  | loop (cond : CExpr) (body : List CStmt) (k : Kont) (loc : Option Loc)
  -- blocks a statement list allocated; freed when it ends, by any exit
  | scope (ids : List BlockId) (k : Kont)
  deriving Repr, BEq

-- terminal result; outOfMemory: the allocator ran out of addresses (D2),
-- a resource limit like fuel, not a trap; exit: a call to exit (7.22.4.4),
-- its status as given
inductive Outcome where
  | done    (v : Option Value)
  | trapped (t : Trap)
  | outOfMemory
  | exit    (status : Int)
  deriving Repr, BEq

-- suspended caller frame
structure Frame where
  cont      : Kont
  env       : Env
  dest      : Option String
  callee    : String                  -- name of the function called
  callerLoc : Option Loc := none      -- curLoc saved at call entry
  deriving Repr, BEq

structure Block where
  base     : Nat
  size     : Nat
  live     : Bool
  readOnly : Bool
  bytes    : Array Memval
  -- a string literal's: a write is its own undefined behavior (6.4.5p7)
  literal  : Bool := false
  deriving Repr, BEq

structure Mem where
  blocks  : Array Block
  next    : Nat
  -- the blocks a pointer to was read at a non-pointer type (TS 6010)
  exposed : List BlockId := []
  -- a block's effective types, each at its offset (C11 6.5p6); absent or
  -- empty is none yet, which allocated storage takes from a store
  effTys  : Std.HashMap BlockId (List (Nat × CType)) := ∅
  -- the blocks an allocation returned (C11 7.22.3), each with the location
  -- of the call that made it; a freed one stays, which tells a second free
  -- from a free of a declared object
  heaps   : Std.HashMap BlockId (Option Loc) := ∅
  -- the bytes the live allocated blocks hold, kept up to date by heapAlloc
  -- and heapFree, since heaps itself keeps the freed ones
  heapLive : Nat := 0
  -- each struct or union tag's members with their offsets, for the
  -- subobject types an effective type covers
  layouts : Std.HashMap String (List (CType × Nat)) := ∅
  -- the struct or union tags with a named bit-field, which overArray keeps
  -- whole, since a bit-field is no member of its unit's type (6.7.2.1p10)
  bitTags : Std.HashSet String := ∅
  -- the effective type of each byte of allocated storage (C11 6.5p6): the
  -- start and type of the scalar stored over it; absent is untyped. kept in
  -- detection mode only, and a freed block's dropped (heapFree)
  heapTys : Std.HashMap (BlockId × Nat) (Nat × CType) := ∅
  -- the union tags (CStructDef.isUnion)
  unions  : Std.HashSet String := ∅
  -- the byte ranges [s, e) of a block realloc made that no byte of the old
  -- block was copied to, a later realloc keeping the ones it copies
  grown   : Std.HashMap BlockId (List (Nat × Nat)) := ∅
  deriving Repr, BEq

-- above 2^32, as on x86-64
def Mem.empty : Mem := { blocks := #[], next := 2 ^ 32 + 4096 }

-- the three standard streams (C11 7.21.3p7): stdin's unread bytes, given
-- at the start and consumed by every read, and the bytes written to stdout
-- and stderr, newest first, observable behavior (5.1.2.3p6)
structure IOState where
  stdin  : List UInt8 := []
  outRev : List UInt8 := []
  errRev : List UInt8 := []
  deriving Repr, BEq

-- the bytes written, in order
def IOState.out (io : IOState) : List UInt8 := io.outRev.reverse
def IOState.err (io : IOState) : List UInt8 := io.errRev.reverse

-- machine configuration
structure Config where
  cont    : Kont
  env     : Env
  calls   : List Frame
  funcs   : Std.HashMap String CFunc := ∅
  -- the function each function's block holds (a function's address)
  fns     : Std.HashMap BlockId String := ∅
  curLoc  : Option Loc := none        -- location of the most recent codeLoc step
  mem     : Mem := Mem.empty
  -- objects with static storage, every function's from its call
  statics : Std.HashMap String (CType × BlockId) := ∅
  -- the function the run started in
  entry   : String := ""
  io      : IOState := {}
  -- each standard stream's block, by its number (CStatic.stream)
  files   : Std.HashMap BlockId Nat := ∅
  deriving Repr, BEq

-- construction sanity: empty call stack, one scalar binding, one statement
private def exConfig : Config := {
  cont  := .seq [.ret (.some (.var "x"))] .stop
  env   := { scalars := Std.HashMap.ofList [("x", .some (mkVal ⟨true, .int_⟩ 42))] }
  calls := []
}

#guard exConfig.calls.isEmpty &&
       exConfig.env.scalars.get? "x" == .some (.some (mkVal ⟨true, .int_⟩ 42))
