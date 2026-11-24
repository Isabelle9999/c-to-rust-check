import CSemantics.Runtime

-- C11 7.21.6: printf's and scanf's formats, read from a string literal's
-- bytes; each check here is static

-- a length modifier (7.21.6.1p7, 7.21.6.2p11)
inductive Len where
  | hh | h | l | ll | z | t | j
  deriving Repr, BEq

def Len.str : Len → String
  | .hh => "hh" | .h => "h" | .l => "l" | .ll => "ll" | .z => "z" | .t => "t" | .j => "j"

-- a field width or precision (7.21.6.1p5): none, a number, or *
inductive Num where
  | none | lit (n : Nat) | star
  deriving Repr, BEq

-- a printf conversion specification (7.21.6.1p4)
structure Spec where
  minus : Bool := false
  plus  : Bool := false
  space : Bool := false
  hash  : Bool := false
  zero  : Bool := false
  width : Num := .none
  prec  : Num := .none
  len   : Option Len := none
  conv  : Char
  deriving Repr, BEq

-- printf's format: ordinary bytes and specifications (7.21.6.1p3)
inductive Piece where
  | lit  (b : UInt8)
  | spec (s : Spec)
  deriving Repr, BEq

-- scanf's directives (7.21.6.2p3): white space, an ordinary byte, %%, or a
-- conversion; for [ its members and whether ^ negates them
inductive Dir where
  | ws
  | lit  (b : UInt8)
  | pct
  | conv (width : Option Nat) (len : Option Len) (c : Char) (set : List UInt8) (neg : Bool)
  deriving Repr, BEq

private def byte (c : Char) : UInt8 := c.toNat.toUInt8

private def len? : List Char → Option Len × Nat
  | 'h' :: 'h' :: _ => (some .hh, 2)
  | 'h' :: _        => (some .h, 1)
  | 'l' :: 'l' :: _ => (some .ll, 2)
  | 'l' :: _        => (some .l, 1)
  | 'z' :: _        => (some .z, 1)
  | 't' :: _        => (some .t, 1)
  | 'j' :: _        => (some .j, 1)
  | _               => (none, 0)

private def value (ds : List Char) : Nat :=
  ds.foldl (fun n d => 10 * n + (d.toNat - '0'.toNat)) 0

-- a width or precision, and the bytes it takes
private def num : List Char → Num × Nat
  | '*' :: _ => (.star, 1)
  | r =>
    let ds := r.takeWhile Char.isDigit
    if ds.isEmpty then (.none, 0) else (.lit (value ds), ds.length)

-- the C locale's isspace (7.4.1.10)
def isWs (c : Char) : Bool := " \t\n\x0b\x0c\r".contains c

private def floating (c : Char) : Bool := "fFeEgGaAL".contains c

private def intMax : Nat := 2 ^ (x86_64.intWidth - 1) - 1

-- the specification after a %, and the bytes it takes
private def spec (r : List Char) : Except String (Spec × Nat) :=
  let fl := r.takeWhile ("-+ #0".contains ·)
  let r1 := r.drop fl.length
  let (width, w) := num r1
  let r2 := r1.drop w
  -- 7.21.6.1p4: a . alone is a precision of 0
  let (prec, p) := match r2 with
    | '.' :: r' => match num r' with
      | (.none, _) => (Num.lit 0, 1)
      | (n, k)     => (n, k + 1)
    | _ => (.none, 0)
  let r3 := r2.drop p
  let (len, l) := len? r3
  let k := fl.length + w + p + l + 1
  let txt := "%" ++ String.ofList (r.take k)
  match r3.drop l with
  | [] => .error s!"{txt}: the format ends inside a conversion specification"
  | c :: _ =>
    let s : Spec := { minus := fl.contains '-', plus := fl.contains '+', space := fl.contains ' ',
                      hash := fl.contains '#', zero := fl.contains '0', width, prec, len, conv := c }
    let big := fun (n : Num) => match n with | .lit v => decide (v > intMax) | _ => false
    let bad := fun (m : String) => Except.error s!"{txt}: {m}"
    if floating c then bad "a floating conversion"
    else if c == 'n' then bad "the n conversion"
    else if !"diuoxXcsp%".contains c then bad s!"no conversion {c}"
    else if len == some .l && "cs".contains c then bad "wide characters"
    else if len.isSome && "csp%".contains c then bad s!"a length modifier with {c}"
    else if s.hash && "diucsp".contains c then bad s!"the # flag with {c}"
    else if s.zero && "csp".contains c then bad s!"the 0 flag with {c}"
    else if s.plus && "uoxXcsp".contains c then bad s!"the + flag with {c}"
    else if s.space && "uoxXcsp".contains c then bad s!"the space flag with {c}"
    else if prec != .none && "cp".contains c then bad s!"a precision with {c}"
    else if c == '%' && k > 1 then bad "anything between % and %"
    else if big width || big prec then bad "a width or precision past INT_MAX"
    else .ok (s, k)

def parsePrintf (bs : List UInt8) : Except String (List Piece) :=
  -- the format ends at its first null
  go ((bs.takeWhile (· != 0)).map (Char.ofNat ·.toNat))
where
  go : List Char → Except String (List Piece)
  | [] => .ok []
  | '%' :: r => match spec r with
    | .error m => .error m
    | .ok (s, k) => (go (r.drop k)).map (.spec s :: ·)
  | c :: r => (go r).map (.lit (byte c) :: ·)
  termination_by cs => cs.length
  decreasing_by all_goals simp only [List.length_drop, List.length_cons]; omega

-- glibc's reading of a scanset's members: a - between two, the first not
-- above the second, is the range between them, otherwise itself
private def members : List Char → List Char
  | a :: '-' :: b :: r =>
    if a ≤ b then (List.range (b.toNat - a.toNat)).map (Char.ofNat <| a.toNat + ·) ++ members (b :: r)
    else a :: members ('-' :: b :: r)
  | a :: r => a :: members r
  | [] => []
  termination_by cs => cs.length

-- the directive after a %, and the bytes it takes
private def dir (r : List Char) : Except String (Dir × Nat) :=
  let ds := r.takeWhile Char.isDigit
  let width := if ds.isEmpty then none else some (value ds)
  let r1 := r.drop ds.length
  let (len, l) := len? r1
  let k := ds.length + l + 1
  let txt := "%" ++ String.ofList (r.take k)
  let bad := fun (m : String) => Except.error s!"{txt}: {m}"
  match r1.drop l with
  | [] => .error s!"{txt}: the format ends inside a conversion specification"
  | c :: r2 =>
    if c == '*' then bad "assignment suppression"
    else if floating c then bad "a floating conversion"
    else if c == 'n' then bad "the n conversion"
    else if !"diuoxXcs[%".contains c then bad s!"no conversion {c}"
    else if width == some 0 then bad "a width of 0"
    else if len == some .l && "cs[".contains c then bad "wide characters"
    else if len.isSome && "cs[%".contains c then bad s!"a length modifier with {c}"
    else if c == '%' && k > 1 then bad "anything between % and %"
    else if c == '%' then .ok (.pct, k)
    else if c != '[' then .ok (.conv width len c [] false, k)
    else
      -- 7.21.6.2p12: ] first, after any ^, is a member
      let (neg, s0) := match r2 with | '^' :: s => (true, s) | s => (false, s)
      let (first, s1) := match s0 with | ']' :: s => ([']'], s) | s => ([], s)
      let body := s1.takeWhile (· != ']')
      if body.length == s1.length then bad "an unterminated ["
      else
        let n := (if neg then 1 else 0) + first.length + body.length + 1
        .ok (.conv width len c ((members (first ++ body)).map byte) neg, k + n)

def parseScanf (bs : List UInt8) : Except String (List Dir) :=
  go ((bs.takeWhile (· != 0)).map (Char.ofNat ·.toNat))
where
  go : List Char → Except String (List Dir)
  | [] => .ok []
  | '%' :: r => match dir r with
    | .error m => .error m
    | .ok (d, k) => (go (r.drop k)).map (d :: ·)
  | c :: r =>
    if isWs c then (go (r.drop (r.takeWhile isWs).length)).map (.ws :: ·)
    else (go r).map (.lit (byte c) :: ·)
  termination_by cs => cs.length
  decreasing_by all_goals simp only [List.length_drop, List.length_cons]; omega

-- what a conversion takes (7.21.6.1p8, 7.21.6.2p12): an argument of an
-- integer type, a string, a pointer, a pointer to an integer object, or a
-- character array
inductive Want where
  | int (it : IntType) | str | ptr | intPtr (it : IntType) | chars
  deriving Repr, BEq

-- printf's promoted argument by its length: z, t and j size_t's,
-- ptrdiff_t's and intmax_t's (long, stdint.h)
private def argRank : Option Len → Rank
  | some .l | some .j => .long_
  | some .z => x86_64.size.rank
  | some .t => x86_64.ptrdiff.rank
  | some .ll => .longLong_
  | _ => .int_

-- scanf's object by its length
private def objRank : Option Len → Rank
  | some .hh => .char_
  | some .h => .short_
  | l => argRank l

def Spec.wants (s : Spec) : List Want :=
  let int : Want := .int ⟨true, .int_⟩
  (if s.width == .star then [int] else []) ++ (if s.prec == .star then [int] else []) ++
  match s.conv with
  | 'd' | 'i' => [.int ⟨true, argRank s.len⟩]
  | 'u' | 'o' | 'x' | 'X' => [.int ⟨false, argRank s.len⟩]
  | 'c' => [int]
  | 's' => [.str]
  | 'p' => [.ptr]
  | _ => []

def Dir.wants : Dir → List Want
  | .conv _ len c _ _ => match c with
    | 'd' | 'i' => [.intPtr ⟨true, objRank len⟩]
    | 'u' | 'o' | 'x' | 'X' => [.intPtr ⟨false, objRank len⟩]
    | 'c' | 's' | '[' => [.chars]
    | _ => []
  | _ => []

-- a conversion in messages
def Spec.name (s : Spec) : String :=
  "%" ++ (if s.width == .star then "*" else "") ++ (if s.prec == .star then ".*" else "") ++
  (s.len.map Len.str).getD "" ++ s.conv.toString

def Dir.name : Dir → String
  | .conv w len c _ _ => "%" ++ ((w.map toString).getD "") ++ (len.map Len.str).getD "" ++ c.toString
  | _ => "%"
