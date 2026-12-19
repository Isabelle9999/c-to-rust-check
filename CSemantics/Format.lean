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

-- the type printf reads an integer argument as (7.21.6.1p7, p8, 7.16.1.1):
-- int for hh, h, c and *, which take promoted values; else d's and i's
-- signed type, the others' unsigned one, by the length
def Spec.argType (s : Spec) : IntType :=
  match s.len, s.conv with
  | some .hh, _ | some .h, _ | _, 'c' => ⟨true, .int_⟩
  | l, c => ⟨"di".contains c, argRank l⟩

-- the type an integer conversion prints: hh and h narrow (7.21.6.1p7)
private def Spec.convType (s : Spec) : IntType := ⟨"di".contains s.conv, objRank s.len⟩

-- a conversion's argument as printf has read it (Want's int, str, ptr):
-- the value, the string's bytes, or the address
inductive PArg where
  | int (v : Int) | str (bs : List UInt8) | ptr (a : Nat)
  deriving Repr, BEq

-- the bytes glibc writes for a conversion other than %, with its field
-- width w, left adjusted or not, and precision (7.21.6.1p4-p8)
def Spec.fmt (s : Spec) (w : Nat) (left : Bool) (prec : Option Nat) (a : PArg) : List UInt8 :=
  let pad (cs : List Char) : List UInt8 :=
    let sp := List.replicate (w - cs.length) ' '
    (if left then cs ++ sp else sp ++ cs).map byte
  let hex (n : Nat) := Nat.toDigits 16 n
  match a with
  | .str bs =>
      let bs := match prec with | some p => bs.take p | none => bs
      pad (bs.map (Char.ofNat ·.toNat))
  | .ptr n => pad (if n == 0 then "(nil)".toList else '0' :: 'x' :: hex n)
  | .int v =>
    if s.conv == 'c' then pad [Char.ofNat (v % 256).toNat]
    else
      let v := (mkVal s.convType v).toIntVal
      let n := v.natAbs
      let base := match s.conv with | 'o' => 8 | 'x' | 'X' => 16 | _ => 10
      -- p8: precision 0 and value 0, no digits
      let ds := if prec == some 0 && n == 0 then [] else Nat.toDigits base n
      let ds := List.replicate (prec.getD 1 - ds.length) '0' ++ ds
      -- p6: # makes o's first digit 0, gives x and X a nonzero value's 0x
      let ds := if s.hash && s.conv == 'o' && ds.head? != some '0' then '0' :: ds else ds
      let ds := if s.conv == 'X' then ds.map Char.toUpper else ds
      let sign := if v < 0 then "-" else if s.plus then "+" else if s.space then " " else ""
      let pre := sign.toList ++ (if s.hash && n != 0 && s.conv == 'x' then ['0', 'x']
        else if s.hash && n != 0 && s.conv == 'X' then ['0', 'X'] else [])
      -- p6: 0 pads after the sign and prefix, not with - or a precision
      let z := if s.zero && !left && prec.isNone then w - pre.length - ds.length else 0
      pad (pre ++ List.replicate z '0' ++ ds)

-- a store a scan makes (7.21.6.2p10, p12): an integer conversion's value
-- before narrowing, the conversion's type, and whether 64 bits and that
-- type hold it; or the bytes c, s and [ store
inductive Asg where
  | int (v : Int) (t : IntType) (ok : Bool)
  | chars (bs : List UInt8)
  deriving Repr, BEq

private def sp (b : UInt8) : Bool := isWs (Char.ofNat b.toNat)

-- a digit's value in base k
private def digit (k : Nat) (b : UInt8) : Option Nat :=
  let c := (Char.ofNat b.toNat).toLower
  let d := if c.isDigit then some (c.toNat - '0'.toNat)
    else if 'a' ≤ c && c ≤ 'z' then some (c.toNat - 'a'.toNat + 10) else none
  d.filter (· < k)

-- the integer item at r for conversion c, at most w bytes (p9, p12): the
-- longest prefix of a matching sequence, a sign, 0x or 0X for x and X, i's
-- base by its prefix, then digits; the bytes it takes, and its value as
-- strtol (d, i) or strtoul (the others) gives it over 64 bits, saturated,
-- if it is a matching sequence. the value is ok when 64 bits and t hold it
private def intItem (c : Char) (t : IntType) (w : Nat) (r : List UInt8) : Nat × Option Asg :=
  let sg := if w > 0 && (r.head? == some (byte '-') || r.head? == some (byte '+')) then 1 else 0
  let neg := sg == 1 && r.head? == some (byte '-')
  let r1 := r.drop sg
  let w1 := w - sg
  let k0 := match c with | 'o' => 8 | 'x' | 'X' => 16 | 'i' => 0 | _ => 10
  let zero := r1.head? == some (byte '0')
  let hex := (k0 == 16 || k0 == 0) && w1 ≥ 2 && zero &&
    (r1[1]? == some (byte 'x') || r1[1]? == some (byte 'X'))
  let pre := if hex then 2 else 0
  let k := if hex then 16 else if k0 == 0 then (if zero then 8 else 10) else k0
  let ds := ((r1.drop pre).take (w1 - pre)).takeWhile (digit k · |>.isSome)
  let n := sg + pre + ds.length
  if ds.isEmpty then (n, none)
  else
    let m := ds.foldl (fun m d => k * m + (digit k d).getD 0) 0
    let lo := IntType.minVal x86_64 ⟨true, .long_⟩
    let hi := IntType.maxVal x86_64 ⟨true, .long_⟩
    let um := IntType.maxVal x86_64 ⟨false, .long_⟩
    let (v, over) : Int × Bool :=
      if t.signed then
        let v : Int := if neg then -m else m
        (max lo (min hi v), v < lo || v > hi)
      else if m > um then (um, true)
      else (if neg then (um + 1 - m) % (um + 1) else m, false)
    (n, some (.int v t (!over &&t.minVal x86_64 ≤ v && v ≤ t.maxVal x86_64)))

-- a byte a floating item can hold
def fltChar (c : Char) : Bool := c.isAlphanum || "+-.()_".contains c

-- an optional sign: whether a minus, and the bytes it takes
private def sign : List Char → Bool × Nat
  | '-' :: _ => (true, 1)
  | '+' :: _ => (false, 1)
  | _        => (false, 0)

-- digits in base k with an optional point: the digits, how many follow the
-- point, and the bytes they take
private def mant (k : Nat) (r : List Char) : List Char × Nat × Nat :=
  let dig := fun c => (digit k (byte c)).isSome
  let ds := r.takeWhile dig
  match r.drop ds.length with
  | '.' :: r' =>
    let fs := r'.takeWhile dig
    (ds ++ fs, fs.length, ds.length + fs.length + 1)
  | _ => (ds, 0, ds.length)

-- an exponent after c, e or p, and the bytes it takes; none without digits
private def expo (c : Char) : List Char → Int × Nat
  | x :: r =>
    let (neg, s) := sign r
    let ds := (r.drop s).takeWhile Char.isDigit
    if x != c || ds.isEmpty then (0, 0)
    else (if neg then -(value ds : Int) else value ds, 1 + s + ds.length)
  | [] => (0, 0)

-- C11 7.22.1.3p3-p5: the longest prefix of bs strtod (strtof when not dbl)
-- converts, white space before it skipped by the caller: its length, its
-- value's bits, rounded once, and whether out of range (fltRound). a sign,
-- then a decimal or hexadecimal constant, inf or infinity, nan or
-- nan(chars), case ignored. a nan is quiet, its payload chars as strtoull
-- in base 0 reads them when it reads all, else 0, as glibc's; a minus sets
-- any value's sign bit
def fltItem (dbl : Bool) (bs : List UInt8) : Option (Nat × Nat × Bool) :=
  let cs := bs.map fun b => (Char.ofNat b.toNat).toLower
  let (neg, s) := sign cs
  let r := cs.drop s
  let out (n : Nat) (v : Nat × Bool) : Option (Nat × Nat × Bool) :=
    some (s + n, (if neg then 2 ^ (if dbl then 63 else 31) else 0) + v.1, v.2)
  if "inf".toList.isPrefixOf r then
    out (if "infinity".toList.isPrefixOf r then 8 else 3) (fltInf dbl, false)
  else if "nan".toList.isPrefixOf r then
    let ds := (r.drop 4).takeWhile fun c => c.isAlphanum || c == '_'
    let par := r[3]? == some '(' && r[4 + ds.length]? == some ')'
    let q := 2 ^ (if dbl then 51 else 22)
    let pay := match intItem 'i' ⟨false, .long_⟩ ds.length (ds.map byte) with
      | (n, some (.int v _ _)) => if par && n == ds.length then v.toNat else 0
      | _ => 0
    out (if par then ds.length + 5 else 3) (fltInf dbl + q + pay % q, false)
  else
    -- 0x with no hex digit after it is the 0 alone
    let hex := "0x".toList.isPrefixOf r && !(mant 16 (r.drop 2)).1.isEmpty
    let (k, pre) := if hex then (16, 2) else (10, 0)
    let (ds, f, n) := mant k (r.drop pre)
    if ds.isEmpty then none else
    let m := ds.foldl (fun m c => k * m + (digit k (byte c)).getD 0) 0
    let (e, en) := expo (if hex then 'p' else 'e') (r.drop (pre + n))
    out (pre + n + en) (if hex then fltScale dbl m 2 (e - 4 * f) else fltScale dbl m 10 (e - f))

-- C11 7.21.6.2p5-p16: the directives ds over the input bytes inp: the
-- bytes consumed, the stores in order and the result. white space skips
-- any white space (p5); an ordinary byte must be the next (p6); every
-- conversion but c and [ skips white space first (p8). c takes exactly its
-- width, default 1, s non-white-space bytes and [ its set's, each to its
-- width, then a null (p12). the item's bytes are consumed and the next
-- byte left, one byte of push-back (p9). a byte that does not match is a
-- matching failure, the end an input failure, and an input failure before
-- the first conversion gives EOF (p16), else the number of assignments;
-- c's bytes before the end are stored, as glibc stores them
def scan (ds : List Dir) (inp : List UInt8) : Nat × List Asg × Int :=
  let (r, as, n) := go ds inp 0 []
  (inp.length - r.length, as, n)
where
  eof (k : Nat) : Int := if k == 0 then -1 else k
  go : List Dir → List UInt8 → Nat → List Asg → List UInt8 × List Asg × Int
    | [], r, k, as => (r, as, k)
    | .ws :: ds, r, k, as => go ds (r.dropWhile sp) k as
    | .lit b :: ds, r, k, as => match r with
      | [] => (r, as, eof k)
      | c :: r' => if c == b then go ds r' k as else (r, as, k)
    | .pct :: ds, r, k, as => match r.dropWhile sp with
      | [] => ([], as, eof k)
      | c :: r' => if c == byte '%' then go ds r' k as else (c :: r', as, k)
    | .conv w len c set neg :: ds, r, k, as =>
      let r := if c == 'c' || c == '[' then r else r.dropWhile sp
      if r.isEmpty then (r, as, eof k)
      else if c == 'c' then
        let bs := r.take (w.getD 1)
        if bs.length < w.getD 1 then ([], as ++ [.chars bs], eof k)
        else go ds (r.drop bs.length) (k + 1) (as ++ [.chars bs])
      else if c == 's' || c == '[' then
        let ok := fun b => if c == 's' then !sp b else set.contains b != neg
        let bs := (r.takeWhile ok).take (w.getD r.length)
        if bs.isEmpty then (r, as, k)
        else go ds (r.drop bs.length) (k + 1) (as ++ [.chars (bs ++ [0])])
      else
        match intItem c ⟨"di".contains c, objRank len⟩ (w.getD r.length) r with
        | (n, some a) => go ds (r.drop n) (k + 1) (as ++ [a])
        | (n, none) => (r.drop n, as, k)
