import Lean.Data.Json
import CSemantics.Types

open Lean (Json)

-- optional field: none if absent, some v if present, error if parse fails
private def optF {α : Type} (j : Json) (k : String)
    (f : Json → Except String α) : Except String (Option α) :=
  match j.getObjVal? k with
  | .ok v    => (f v).map .some
  | .error _ => .ok .none

-- parse optional "loc" field; returns none when absent
private def parseLocOpt? (j : Json) : Except String (Option Loc) :=
  match j.getObjVal? "loc" with
  | .error _ => .ok .none
  | .ok locJ => do
    let line ← locJ.getObjValAs? Nat "line"
    let file ← optF locJ "file" Lean.fromJson?
    let col  ← optF locJ "col"  Lean.fromJson?
    return some { file, line, col }

-- map the 12 canonical type-name strings to IntType
private def parseIntTypeStr? (s : String) : Except String IntType :=
  match s with
  | "bool"   => .ok ⟨false, .bool_⟩
  | "char"   => .ok mkCharType
  | "schar"  => .ok ⟨true,  .char_⟩
  | "uchar"  => .ok ⟨false, .char_⟩
  | "short"  => .ok ⟨true,  .short_⟩
  | "ushort" => .ok ⟨false, .short_⟩
  | "int"    => .ok ⟨true,  .int_⟩
  | "uint"   => .ok ⟨false, .int_⟩
  | "long"   => .ok ⟨true,  .long_⟩
  | "ulong"  => .ok ⟨false, .long_⟩
  | "llong"  => .ok ⟨true,  .longLong_⟩
  | "ullong" => .ok ⟨false, .longLong_⟩
  | s        => .error s!"CType: unknown type name \"{s}\""

-- LitRadix: numeric 10/8/16 or string "char"
private def parseLitRadix? (j : Json) : Except String LitRadix :=
  match j.getInt? with
  | .ok 10 => .ok .dec
  | .ok 8  => .ok .oct
  | .ok 16 => .ok .hex
  | .ok n  => .error s!"LitRadix: unknown radix {n}"
  | .error _ =>
    match j with
    | .str "char" => .ok .char_
    | _ => .error "LitRadix: expected 10, 8, 16, or \"char\""

-- every enumeration ty names is complete here (C11 6.7.2.3p3)
private def enumsDefined (enums : List CEnumDef) : CType → Bool
  | .enum n _       => enums.any (·.name == n)
  | .ptr p _        => enumsDefined enums p
  | .array e _      => enumsDefined enums e
  | .scalar _ _     => true
  | .struct _ _ _ _ => true
  | .void _         => true
  | .float _ _      => true
  | .fn r ps        => enumsDefined enums r && ps.attach.all (fun ⟨p, _⟩ => enumsDefined enums p)

-- a string literal before it has an object: a name no C identifier has
private def litMark (bs : List Nat) : String := "\"" ++ ",".intercalate (bs.map toString)

-- a mark's bytes
private def litBytes (v : String) : List Nat :=
  if v == "\"" then [] else ((v.drop 1).toString.splitOn ",").filterMap (·.toNat?)

-- offsetof's bytes (C11 7.19p3) along its designator's steps, as
-- Elab.lean's member offsets read layoutOf: a member of a struct or union
-- ss defines, not a bit-field (undefined, p3); an index i of an array of
-- n, at i element sizes, i < n, or i = n as the last step (&t.a[n] an
-- address constant, 6.6p9)
private def offsetIn (ss : List CStructDef) : CType → List (Nat ⊕ String) → Except String Nat
  | _, [] => .ok 0
  | .struct t _ _ _, .inr f :: rest => do
    let some d := ss.find? (·.name == t) | .error s!"offsetof of incomplete type struct {t}"
    let ms := (layoutOf d).1
    let some i := ms.findIdx? (·.1 == f) | .error s!"offsetof: struct {t} has no member {f}"
    if (d.widths.lookup i).isSome then .error s!"offsetof of bit-field {f}"
    let some (_, mt, off) := ms[i]? | .error s!"offsetof: struct {t} has no member {f}"
    return off + (← offsetIn ss mt rest)
  | .array e n, .inl i :: rest =>
    if i > n || (i == n && !rest.isEmpty) then .error s!"offsetof: index {i} past an array of {n}"
    else return i * typeSize e + (← offsetIn ss e rest)
  | _, _ => .error "offsetof: a step its type does not have"

-- the expressions an expression holds
private def kids : CExpr → List CExpr
  | .binop _ l r | .comma l r | .index l r | .assign _ l r => [l, r]
  | .unop _ e | .incdec _ _ e | .cast _ e | .addrOf e | .deref e | .sizeofExpr e
  | .member e _ _ | .quiet e | .field e _ _ _ | .bitfield e _ _ _ _ _ => [e]
  | .ternary c t f => [c, t, f]
  | .call _ as | .callNp _ as => as
  | .callPtr e as => e :: as
  | .initList its | .compound _ its => its.map (·.2)
  | _ => []

-- the variable an lvalue is part of
private partial def rootVar : CExpr → Option String
  | .var v => some v
  | .index b _ | .member b _ _ | .deref b | .addrOf b | .cast _ b | .quiet b => rootVar b
  | _ => none

-- a sizeof of v itself, still of unknown size in its own list (6.5.3.4p1)
private partial def openSizeof (ctx : TyCtx) (consts : List String) (enums : List CEnumDef)
    (v : String) (e : CExpr) : Bool :=
  (match e with
   | .sizeofExpr x => rootVar x == some v &&
       (match typeOf ctx consts enums x with | .ok (.array _ 0) => true | _ => false)
   | _ => false) || (kids e).any (openSizeof ctx consts enums v)

-- an open array's length is its initializer list's (C11 6.7.9p22); a list
-- in error leaves it open, for the type checker to report
private def openLen (ctx : TyCtx) (consts : List String) (enums : List CEnumDef) (v : String)
    (ty : CType) (init : Option CExpr) : Except String CType :=
  let w := initWalk ctx consts enums
  match ty, initItems w ty init with
  | .array e 0, some items =>
    if openSizeof ctx consts enums v (.initList items) then
      .error s!"{v}: sizeof of an array of unknown size in its own initializer"
    else match resolveInit w true ty items with
    | .ok (_, n) =>
      if n * typeSize e ≥ 2 ^ 63 then .error "array type is too large" else .ok (.array e n)
    | .error _ => .ok ty
  | _, _ => .ok ty

-- a compound literal of an array of unknown size has its list's length
-- (C11 6.5.2.5p4, 6.7.9p22); a list in error leaves it open, for the type
-- checker to report
private def openCompound (ctx : TyCtx) (consts : List String) (enums : List CEnumDef) :
    CExpr → Except String CExpr
  | .compound (.array e 0) its =>
    match resolveInit (initWalk ctx consts enums) true (.array e 0) its with
    | .ok (_, n) =>
      if n * typeSize e ≥ 2 ^ 63 then .error "array type is too large" else .ok (.compound (.array e n) its)
    | .error _ => .ok (.compound (.array e 0) its)
  | x => .ok x

-- sizeof e folded as a static initializer's, among vs, the objects e
-- depends on, an open array by its list and an open compound literal by
-- its, once e's type is complete (6.6p6); its literals typed by their bytes
private def foldAmong (enums : List CEnumDef) (ss : List CStructDef)
    (vs : List (String × CType × Option CExpr)) (e : CExpr) : Except String CExpr := do
  let mark (x : CExpr) : StateM (List String) CExpr := do
    if let .var v := x then if v.startsWith "\"" then modify (v :: ·)
    pure x
  let marks := ((e :: vs.filterMap (·.2.2)).mapM (mapE mark) |>.run []).2.eraseDups
  let lv := marks.map fun m => (m, CType.array (.scalar mkCharType false) ((litBytes m).length + 1))
  let consts := enums.flatMap (·.members.map (·.1))
  let ctx : TyCtx := { vars := vs.map (fun (n, t, _) => (n, t)) ++ lv, funcs := [], structs := ss,
                       lits := Std.HashMap.ofList (marks.map fun m => (m, litBytes m)) }
  let vars ← vs.mapM fun (n, t, i) => return (n, ← openLen ctx consts enums n t i)
  let ctx := { ctx with vars := vars ++ lv }
  let e ← mapE (openCompound ctx consts enums) e
  match typeOf ctx consts enums (.sizeofExpr e) with
  | .ok _    => return foldSizeof ctx consts enums (.sizeofExpr e)
  | .error _ => return .sizeofExpr e

-- CType: string (non-const scalar), {"ptr": CType, "const"?: bool},
-- {"array": CType, "len": expr}, {"enum": string, "const"?: bool}, or
-- {"struct": string, "const"?: bool}, or {"fn": CType, "params": [CType]},
-- or {"type": string, "const"?: bool}, "void", "float" and "double" among
-- the strings;
-- an array's length is an integer constant expression over the program's
-- enumerators and its sizeof e's (a sizeof's "vars"), above 0 (C11
-- 6.7.6.2p1); a struct or union is laid out by
-- ss's definition of that tag (size 0 while it is still being read)
mutual
private partial def parseCType? (enums : List CEnumDef) (ss : List CStructDef)
    (sc : Option (List (String × CType × Option CExpr))) (j : Json) : Except String CType := do
  match j with
  | .str "void" => return .void false
  | .str "float" => return .float false false
  | .str "double" => return .float true false
  | .str s   =>
    let it ← parseIntTypeStr? s
    return .scalar it false
  | .obj _   =>
    match j.getObjVal? "ptr" with
    | .ok ptrJ =>
      let pointee ← parseCType? enums ss sc ptrJ
      let isConst := match j.getObjValAs? Bool "const" with
        | .ok b    => b
        | .error _ => false
      return .ptr pointee isConst
    | .error _ =>
    match j.getObjVal? "enum" with
    | .ok enumJ =>
      let n ← enumJ.getStr?
      let isConst := match j.getObjValAs? Bool "const" with
        | .ok b    => b
        | .error _ => false
      return .enum n isConst
    | .error _ =>
    match j.getObjVal? "struct" with
    | .ok tagJ =>
      let tag ← tagJ.getStr?
      let isConst := (j.getObjValAs? Bool "const").toOption.getD false
      -- one the program never defines is incomplete (6.2.5p22, 6.7.2.3p8)
      match ss.find? (·.name == tag) with
      | some d => let (_, size, align) := layoutOf d; return .struct tag size align isConst
      | none => return .struct tag 0 0 isConst
    | .error _ =>
    match j.getObjVal? "array" with
    | .ok arrJ =>
      let elem ← parseCType? enums ss sc arrJ
      -- C11 6.7.6.2p1: an element's type is complete
      if isVoid elem then .error "array of void"
      if noObject elem then .error "array of incomplete type"
      match constValue enums (← j.getObjVal? "len" >>= fromJsonCExpr? enums ss sc) with
      | some n =>
        if n ≤ 0 then .error s!"array length {n} is not above 0"
        -- gcc's and clang's limit: a size fits a ptrdiff_t (6.5.6p9)
        else if n.toNat * typeSize elem ≥ 2 ^ 63 then .error "array type is too large"
        else return .array elem n.toNat
      | none   => .error "array length is not an integer constant expression"
    | .error _ =>
    match j.getObjVal? "fn" with
    | .ok retJ =>
      -- C11 6.7.3p9: a function type takes no qualifier
      if (j.getObjVal? "const").toOption.isSome then .error "a function type is const"
      let ret ← parseCType? enums ss sc retJ
      -- 6.7.6.3p15: each parameter at the unqualified version of its type,
      -- so two spellings of one function type are one CType
      let ps ← (← j.getObjVal? "params" >>= Json.getArr?).toList.mapM
        (fun p => stripTopConst <$> parseParamType? enums ss sc p)
      return .fn ret ps
    | .error _ =>
      let tyStr   ← j.getObjValAs? String "type"
      let isConst := match j.getObjValAs? Bool "const" with
        | .ok b    => b
        | .error _ => false
      if tyStr == "void" then return .void isConst
      if tyStr == "float" then return .float false isConst
      if tyStr == "double" then return .float true isConst
      let it      ← parseIntTypeStr? tyStr
      return .scalar it isConst
  | _ => .error "CType: expected string or object"

-- a parameter's own type: an array is the pointer it is adjusted to (C11
-- 6.7.6.3p7), once its length, if given, passes the array length check; a
-- const in its brackets is the pointer's own
private partial def parseParamType? (enums : List CEnumDef) (ss : List CStructDef)
    (sc : Option (List (String × CType × Option CExpr))) (tj : Json) :
    Except String CType := do
  match tj.getObjVal? "array" with
  | .ok ej =>
    if (tj.getObjVal? "len").toOption.isSome then discard <| parseCType? enums ss sc tj
    let c := (tj.getObjValAs? Bool "const").toOption.getD false
    return .ptr (← parseCType? enums ss sc ej) c
  | .error _ => parseCType? enums ss sc tj

-- deserializers below are intentionally partial: they recurse on Json sub-fields
-- extracted via getObjVal?, which is not provably decreasing; correctness is
-- established by the round-trip tests, not proofs, so partial is the right choice

-- CExpr: dispatched on "kind"; self-recursive
private partial def fromJsonCExpr? (enums : List CEnumDef) (ss : List CStructDef)
    (sc : Option (List (String × CType × Option CExpr))) (j : Json) : Except String CExpr := do
  let kind ← j.getObjValAs? String "kind"
  match kind with
  | "intlit"  =>
    let value  ← j.getObjValAs? Int "value"
    let radix  ← j.getObjVal? "radix" >>= parseLitRadix?
    let suffix ← j.getObjValAs? String "suffix"
    return .intlit value radix suffix
  | "fltlit"  =>
    let dbl ← match ← j.getObjValAs? String "type" with
      | "double" => pure true
      | "float"  => pure false
      | t        => .error s!"fltlit: type {t}"
    let bits ← j.getObjValAs? Nat "bits"
    if bits < 2 ^ (if dbl then 64 else 32) then return .fltlit dbl bits
    else .error s!"fltlit: bits {bits} out of range"
  | "var"     => return .var    (← j.getObjValAs? String "name")
  | "binop"   =>
    return .binop (← j.getObjValAs? String "op")
                  (← j.getObjVal? "l" >>= fromJsonCExpr? enums ss sc)
                  (← j.getObjVal? "r" >>= fromJsonCExpr? enums ss sc)
  | "unop"    =>
    return .unop (← j.getObjValAs? String "op")
                 (← j.getObjVal? "e" >>= fromJsonCExpr? enums ss sc)
  | "incdec"  =>
    return .incdec (← j.getObjValAs? String "op")
                   (← j.getObjValAs? String "pos")
                   (← j.getObjVal? "target" >>= fromJsonCExpr? enums ss sc)
  | "ternary" =>
    return .ternary (← j.getObjVal? "cond" >>= fromJsonCExpr? enums ss sc)
                    (← j.getObjVal? "t"    >>= fromJsonCExpr? enums ss sc)
                    (← j.getObjVal? "f"    >>= fromJsonCExpr? enums ss sc)
  | "comma"   =>
    return .comma (← j.getObjVal? "first"  >>= fromJsonCExpr? enums ss sc)
                  (← j.getObjVal? "second" >>= fromJsonCExpr? enums ss sc)
  | "index"   =>
    return .index (← j.getObjVal? "base" >>= fromJsonCExpr? enums ss sc)
                  (← j.getObjVal? "idx"  >>= fromJsonCExpr? enums ss sc)
  | "call"    =>
    let name    ← j.getObjValAs? String "name"
    let argsArr ← j.getObjVal? "args" >>= Json.getArr?
    let args    ← argsArr.toList.mapM (fromJsonCExpr? enums ss sc)
    -- through a declaration without a prototype (C11 6.5.2.2p6)
    if (j.getObjValAs? Bool "noproto").toOption == some true then return .callNp name args
    return .call name args
  | "callptr" =>
    let argsArr ← j.getObjVal? "args" >>= Json.getArr?
    return .callPtr (← j.getObjVal? "fn" >>= fromJsonCExpr? enums ss sc)
      (← argsArr.toList.mapM (fromJsonCExpr? enums ss sc))
  -- assign in expression position (e.g. inside comma in min3)
  | "assign"  =>
    return .assign (← j.getObjValAs? String "op")
                   (← j.getObjVal? "lhs" >>= fromJsonCExpr? enums ss sc)
                   (← j.getObjVal? "rhs" >>= fromJsonCExpr? enums ss sc)
  | "cast"      =>
    return .cast (← j.getObjVal? "type" >>= parseCType? enums ss sc)
                 (← j.getObjVal? "e" >>= fromJsonCExpr? enums ss sc)
  | "enumconst" =>
    return .enumConst (← j.getObjValAs? String "name")
  | "addrof" =>
    return .addrOf (← j.getObjVal? "e" >>= fromJsonCExpr? enums ss sc)
  | "deref" =>
    return .deref (← j.getObjVal? "e" >>= fromJsonCExpr? enums ss sc)
  -- sizeof and _Alignof of a type are its size and alignment, an unsigned
  -- long, x86-64's size_t, once read (C11 6.5.3.4p2, p3, p5); the "ul"
  -- suffix spells x86_64.size, which literalType gives it
  -- {"e": E, "vars"?: {name: {"type": T, "init"?: E}}}: in an integer
  -- constant expression, every object or function e depends on, each
  -- once, as declared there, an open one with its list; a sizeof in their
  -- types and lists, or in e, has no vars and is read among them (sc);
  -- folded by foldAmong
  | "sizeof" =>
    match j.getObjVal? "type" with
    | .ok tj   => return .intlit (typeSize (← typeArg? enums ss sc tj)) .dec "ul"
    | .error _ =>
    match j.getObjVal? "vars", sc with
    | .error _, none    => return .sizeofExpr (← j.getObjVal? "e" >>= fromJsonCExpr? enums ss sc)
    | .error _, some vs => foldAmong enums ss vs (← j.getObjVal? "e" >>= fromJsonCExpr? enums ss sc)
    | .ok vj, _ =>
    let raw := (← vj.getObj?).toList
    let one (vs : List (String × CType × Option CExpr)) (n : String) (o : Json) :
        Except String (String × CType × Option CExpr) := do
      let tj ← o.getObjVal? "type"
      let ty ← if (tj.getObjValAs? Bool "open").toOption == some true then
          do pure (CType.array (← tj.getObjVal? "array" >>= parseCType? enums ss (some vs)) 0)
        else parseCType? enums ss (some vs) tj
      let init ← match o.getObjVal? "init" with
        | .ok ij   => some <$> fromJsonCExpr? enums ss (some vs) ij
        | .error _ => pure none
      return (n, ty, init)
    -- each read among the ones read before, a round per level of nesting;
    -- one never read gives its error
    let done := (List.range raw.length).foldl (fun vs _ =>
      raw.filterMap fun (n, o) => vs.find? (·.1 == n) <|> (one vs n o).toOption) []
    let vs ← raw.mapM fun (n, o) => match done.find? (·.1 == n) with
      | some v => pure v
      | none   => one done n o
    foldAmong enums ss vs (← j.getObjVal? "e" >>= fromJsonCExpr? enums ss (some vs))
  | "member" =>
    return .member (← j.getObjVal? "e" >>= fromJsonCExpr? enums ss sc)
                   (← j.getObjValAs? String "field")
                   ((j.getObjValAs? Bool "arrow").toOption.getD false)
  | "alignof" =>
    return .intlit (typeAlign (← j.getObjVal? "type" >>= typeArg? enums ss sc)) .dec "ul"
  -- {"type": T, "path": [{"field": f} | {"index": E}]}: offsetof(T, d)
  -- (7.19p3), d's steps as an initializer's designators; an integer
  -- constant of type size_t once read, as sizeof's
  | "offsetof" =>
    let ty ← j.getObjVal? "type" >>= parseCType? enums ss sc
    let path ← (← j.getObjVal? "path" >>= Json.getArr?).toList.mapM fun d =>
      match d.getObjValAs? String "field" with
      | .ok f => pure (Sum.inr f)
      | .error _ => do
        match constValue enums (← d.getObjVal? "index" >>= fromJsonCExpr? enums ss sc) with
        | some i => if i < 0 then .error "offsetof: index is negative" else pure (Sum.inl i.toNat)
        | none => .error "offsetof: index is not an integer constant expression"
    return .intlit (← offsetIn ss ty path) .dec "ul"
  -- {"items": [{"desig"?: [{"index": E} | {"field": f}], "init": E}]}; an
  -- index is an integer constant expression (C11 6.7.9p6), read as its value
  | "initlist" =>
    let items ← (← j.getObjVal? "items" >>= Json.getArr?).toList.mapM fun it => do
      let ds ← match it.getObjVal? "desig" with
        | .ok dj => (← dj.getArr?).toList.mapM fun d =>
          match d.getObjValAs? String "field" with
          | .ok f => pure (Sum.inr f)
          | .error _ => do
            match constValue enums (← d.getObjVal? "index" >>= fromJsonCExpr? enums ss sc) with
            | some i => if i < 0 then .error "array index in initializer is negative"
                        else pure (Sum.inl i.toNat)
            | none => .error "array index in initializer is not an integer constant expression"
        | .error _ => pure []
      return (ds, ← it.getObjVal? "init" >>= fromJsonCExpr? enums ss sc)
    return .initList items
  -- {"type": T, "items": [...]}: (T){ items } (C11 6.5.2.5), T as a declared
  -- object's, so an array may be of unknown size ({"array": T, "open": true})
  | "compound" =>
    let tj ← j.getObjVal? "type"
    let ty ← if (tj.getObjValAs? Bool "open").toOption == some true then
        do pure (CType.array (← tj.getObjVal? "array" >>= parseCType? enums ss sc) 0)
      else parseCType? enums ss sc tj
    match ← fromJsonCExpr? enums ss sc (Json.mkObj [("items", ← j.getObjVal? "items"), ("kind", "initlist")]) with
    | .initList its => return .compound ty its
    | _ => .error "compound: no list"
  -- {"bytes": [b]}: a string literal's bytes, without the null (C11 6.4.5);
  -- read as a mark the importer replaces with its object (litObjs)
  | "strlit" =>
    let bs ← (← j.getObjVal? "bytes" >>= Json.getArr?).toList.mapM (·.getNat?)
    if bs.any (· > 255) then .error "strlit: a byte past 255" else return .var (litMark bs)
  | k => .error s!"CExpr: unknown kind \"{k}\""

-- sizeof's or _Alignof's type: a complete one (C11 6.5.3.4p1)
private partial def typeArg? (enums : List CEnumDef) (ss : List CStructDef)
    (sc : Option (List (String × CType × Option CExpr))) (j : Json) : Except String CType := do
  let ty ← parseCType? enums ss sc j
  if isVoid ty then .error "sizeof or _Alignof of void"
  -- a struct not defined, or still being read (6.2.5p22)
  if let .struct t 0 _ _ := ty then .error s!"sizeof or _Alignof of incomplete type struct {t}"
  if enumsDefined enums ty then return ty
  else .error "sizeof or _Alignof of an enumeration not defined before it"
end

instance : Lean.FromJson CType where fromJson? := parseCType? [] [] none
instance : Lean.FromJson CExpr where fromJson? := fromJsonCExpr? [] [] none

-- CaseLabel: expression array → explicit; string "default" → dflt
private def parseCaseLabel? (enums : List CEnumDef) (ss : List CStructDef) (j : Json) : Except String CaseLabel :=
  match j with
  | .str "default" => .ok .dflt
  | .arr a         => (a.toList.mapM (fromJsonCExpr? enums ss none)).map .explicit
  | _              => .error "CaseLabel: expected expression array or \"default\""

instance : Lean.FromJson CaseLabel where fromJson? := parseCaseLabel? [] []

-- a declared object's type: {"array": CType, "open": true} is an array
-- of unknown size, length 0 until its initializer list gives one
private def parseObjType? (enums : List CEnumDef) (ss : List CStructDef) (j : Json) : Except String CType := do
  if (j.getObjValAs? Bool "open").toOption == some true then
    return .array (← j.getObjVal? "array" >>= parseCType? enums ss none) 0
  else parseCType? enums ss none j

-- CStmt / CCase: mutually recursive
mutual
  -- parse the inner statement node (without loc wrapping)
  private partial def fromJsonCStmtRaw? (enums : List CEnumDef) (ss : List CStructDef) (j : Json) : Except String CStmt := do
    let kind ← j.getObjValAs? String "kind"
    match kind with
    | "decl"     =>
      return .decl (← j.getObjValAs? String "name")
                   (← j.getObjVal? "type" >>= parseObjType? enums ss)
                   (← optF j "init" (fromJsonCExpr? enums ss none))
    -- statement assign; "kind":"assign" in statement position
    | "assign"   =>
      return .assign (← j.getObjValAs? String "op")
                     (← j.getObjVal? "lhs" >>= fromJsonCExpr? enums ss none)
                     (← j.getObjVal? "rhs" >>= fromJsonCExpr? enums ss none)
    | "if"       =>
      return .ite (← j.getObjVal? "cond" >>= fromJsonCExpr? enums ss none)
                  (← j.getObjVal? "then" >>= fromJsonCStmts? enums ss)
                  (← optF j "else" (fromJsonCStmts? enums ss))
    | "while"    =>
      return .whl (← j.getObjVal? "cond" >>= fromJsonCExpr? enums ss none)
                  (← j.getObjVal? "body" >>= fromJsonCStmts? enums ss)
    | "dowhile"  =>
      return .dowhile (← j.getObjVal? "cond" >>= fromJsonCExpr? enums ss none)
                      (← j.getObjVal? "body" >>= fromJsonCStmts? enums ss)
    | "for"      =>
      return .for_ (← optF j "init" (fromJsonCStmt? enums ss))
                   (← optF j "cond" (fromJsonCExpr? enums ss none))
                   (← optF j "step" (fromJsonCStmt? enums ss))
                   (← j.getObjVal? "body" >>= fromJsonCStmts? enums ss)
    | "switch"   =>
      let scrut    ← j.getObjVal? "scrut" >>= fromJsonCExpr? enums ss none
      let casesArr ← j.getObjVal? "cases" >>= Json.getArr?
      let cases    ← casesArr.toList.mapM (fromJsonCCase? enums ss)
      return .switch scrut cases
    | "break"    => return .brk
    | "label"    => return .label (← j.getObjValAs? String "name")
    | "goto"     =>
      return .goto (← j.getObjValAs? String "label") ((← optF j "id" Lean.fromJson?).getD 0)
    | "continue" => return .contin
    | "return"  => return .ret (← optF j "value" (fromJsonCExpr? enums ss none))
    | "exprstmt" => return .exprstmt (← j.getObjVal? "expr" >>= fromJsonCExpr? enums ss none)
    | "block"    => return .block (← j.getObjVal? "body" >>= fromJsonCStmts? enums ss)
    | k          => .error s!"CStmt: unknown kind \"{k}\""

  -- parse statement; if a "loc" field is present, wrap the result in codeLoc
  private partial def fromJsonCStmt? (enums : List CEnumDef) (ss : List CStructDef) (j : Json) : Except String CStmt := do
    let stmt ← fromJsonCStmtRaw? enums ss j
    let loc  ← parseLocOpt? j
    match loc with
    | .none   => return stmt
    | .some l => return .codeLoc l stmt

  private partial def fromJsonCStmts? (enums : List CEnumDef) (ss : List CStructDef) (j : Json) : Except String (List CStmt) := do
    let arr ← j.getArr?
    arr.toList.mapM (fromJsonCStmt? enums ss)

  private partial def fromJsonCCase? (enums : List CEnumDef) (ss : List CStructDef) (j : Json) : Except String CCase := do
    let label ← j.getObjVal? "vals" >>= parseCaseLabel? enums ss
    let body  ← j.getObjVal? "body" >>= fromJsonCStmts? enums ss
    return .mk label body
end

instance : Lean.FromJson CStmt where fromJson? := fromJsonCStmt? [] []
instance : Lean.FromJson CCase where fromJson? := fromJsonCCase? [] []

private def parseParam? (enums : List CEnumDef) (ss : List CStructDef) (j : Json) : Except String Param := do
  let name ← j.getObjValAs? String "name"
  let tj ← j.getObjVal? "type"
  return { name, ty := ← parseParamType? enums ss none tj }

-- functions: [{"name", "ret", "params", "body", "loc"?, "redecls"?,
-- "np_rets"?, "lib"?}], the redecls the types of its other declarations,
-- np_rets the results of those without a prototype, lib the library's own
private def parseCFunc? (enums : List CEnumDef) (ss : List CStructDef) (j : Json) : Except String CFunc := do
  let name   ← j.getObjValAs? String "name"
  let ret    ← j.getObjVal? "ret" >>= parseCType? enums ss none
  let params ← (← j.getObjVal? "params" >>= Json.getArr?).toList.mapM (parseParam? enums ss)
  let body   ← j.getObjVal? "body" >>= fromJsonCStmts? enums ss
  let loc    ← parseLocOpt? j
  let redecls ← match j.getObjVal? "redecls" with
    | .ok rs   => (← rs.getArr?).toList.mapM (parseCType? enums ss none)
    | .error _ => pure []
  let npRets ← match j.getObjVal? "np_rets" with
    | .ok rs   => (← rs.getArr?).toList.mapM (parseCType? enums ss none)
    | .error _ => pure []
  let lib ← match j.getObjVal? "lib" with
    | .ok b    => b.getBool?
    | .error _ => pure false
  return { name, ret, params, body, loc, redecls, npRets, lib }

instance : Lean.FromJson Param where fromJson? := parseParam? [] []
instance : Lean.FromJson CFunc where fromJson? := parseCFunc? [] []

-- enums: [{"name": string, "members": [{"name": string, "value"?: expr}]}];
-- a value is an integer constant expression (C11 6.7.2.2p2) over the
-- enumeration constants before it, evaluated by constValue; a member
-- without one is the previous member's value plus one, the first 0
-- (6.7.2.2p3)
private def parseCEnumDefs? (j : Json) : Except String (List CEnumDef) := do
  (← j.getArr?).toList.foldlM (fun done e => do
    let name ← e.getObjValAs? String "name"
    let members ← (← e.getObjVal? "members" >>= Json.getArr?).toList.foldlM (fun ms m => do
      let n ← m.getObjValAs? String "name"
      let v ← match m.getObjVal? "value" with
        | .error _ => pure ((ms.getLast?.map (·.2 + 1)).getD 0)
        | .ok vj   => do
          -- its constants so far, its type still incomplete (6.7.2.2p4)
          let enums := done ++ [{ name := "", members := ms }]
          match constValue enums (← fromJsonCExpr? enums [] none vj) with
          | some v => pure v
          | none   => .error s!"enum {name}: {n}'s value is not an integer constant expression"
      return ms ++ [(n, v)]) []
    return done ++ [({ name, members } : CEnumDef)]) []

-- every struct or union in ty with its complete type from ss, so a member
-- read while its type was still incomplete (a pointer to it) gets its size
private def completeType (ss : List CStructDef) : CType → CType
  | .struct n _ _ c =>
      match ss.find? (·.name == n) with
      | some d => let (_, size, align) := layoutOf d; .struct n size align c
      | none   => .struct n 0 0 c
  | .ptr p c   => .ptr (completeType ss p) c
  | .array e n => .array (completeType ss e) n
  | .fn r ps   => .fn (completeType ss r) (ps.attach.map (fun ⟨p, _⟩ => completeType ss p))
  | ty         => ty

-- a member's type is complete unless it is reached through a pointer
-- (C11 6.7.2.1p3); void never is (6.2.5p19), and no object has a function
-- type (6.2.5p20)
private def complete : CType → Bool
  | .struct _ s _ _ => s > 0
  | .array e _      => complete e
  | .void _         => false
  | .fn _ _         => false
  | _               => true

-- a bit-field's declared type's width: an integer type's, an enum's
-- compatible type's (6.7.2.2p4); none for another type (6.7.2.1p5)
private def fieldWidth (enums : List CEnumDef) : CType → Option Nat
  | .scalar it _ => some (it.width x86_64)
  | .enum n _    => (enums.find? (·.name == n)).map fun e => (enumIntType e.members).width x86_64
  | _            => none

-- structs: [{"name": string, "union"?: true, "pack"?: 1, 2, 4, 8 or 16,
-- "fields": [{"name": string, "type": CType, "bits"?: expr, "flex"?: true}]}] in
-- definition order; every tag is known
-- from the start, with size 0 until its definition is read, so a member may
-- point to a struct defined later or to its own; a member's own type must be
-- complete, and the union or struct has a named member (6.7.2.1p8); a
-- bit-field's width is an integer constant expression, at most its type's,
-- and 0 only unnamed (p4, p5); an unnamed member is a bit-field; a flex
-- member's type is its element's, the member .array T 0
private def parseCStructDefs? (enums : List CEnumDef) (j : Json) :
    Except String (List CStructDef) := do
  let defs := (← j.getArr?).toList
  -- each member read with the definitions before it
  let ds ← defs.foldlM (fun ss d => do
    let name ← d.getObjValAs? String "name"
    let isUnion := (d.getObjValAs? Bool "union").toOption.getD false
    let ms ← (← d.getObjVal? "fields" >>= Json.getArr?).toList.mapM (fun f => do
      let ty ← f.getObjVal? "type" >>= parseCType? enums ss none
      if !complete ty then .error s!"{name}: member of incomplete type"
      let n ← f.getObjValAs? String "name"
      -- a flexible array member, its element's type given (6.7.2.1p18)
      if (f.getObjValAs? Bool "flex").toOption == some true then
        if n == "" || (f.getObjVal? "bits").toOption.isSome then
          .error s!"{name}: flexible array member that is unnamed or a bit-field"
        return ((n, CType.array ty 0), none, true)
      match f.getObjVal? "bits" with
      | .error _ =>
        if n == "" then .error s!"{name}: unnamed member that is no bit-field"
        return ((n, ty), none, false)
      | .ok bj =>
        let some tw := fieldWidth enums ty | .error s!"{name}: bit-field {n} of a type not an integer type"
        let some w := constValue enums (← fromJsonCExpr? enums ss none bj)
          | .error s!"{name}: bit-field {n}'s width is not an integer constant expression"
        if w < 0 then .error s!"{name}: bit-field {n}'s width {w} is negative"
        if w > tw then .error s!"{name}: bit-field {n}'s width {w} exceeds its type's {tw}"
        if w == 0 && n != "" then .error s!"{name}: bit-field {n} has a width of 0"
        return ((n, ty), some w.toNat, false))
    if ms.all (·.1.1 == "") then .error s!"{name}: no named members"
    -- p3, p18: the last member of a struct with another named member
    let flex := ms.any (·.2.2)
    if flex && (isUnion || ms.dropLast.any (·.2.2) || (ms.filter (·.1.1 != "")).length < 2) then
      .error s!"{name}: a flexible array member is not the last of a struct with another named member"
    let fields := ms.map (·.1)
    let widths := ms.zipIdx.filterMap fun ((_, w, _), i) => w.map (i, ·)
    let pack ← match d.getObjVal? "pack" with
      | .error _ => pure none
      | .ok pj => do
        let p ← pj.getNat?
        if ![1, 2, 4, 8, 16].contains p then .error s!"{name}: pack {p} is not 1, 2, 4, 8 or 16"
        pure (some p)
    return ss ++ [({ name, isUnion, fields, widths, pack, flex } : CStructDef)]) []
  return ds.map (fun d => { d with fields := d.fields.map (fun (n, t) => (n, completeType ds t)) })

-- asserts: [{"cond": expr, "loc"?: loc}], each _Static_assert (C11 6.7.10)
private def parseAssert? (enums : List CEnumDef) (ss : List CStructDef) (j : Json) : Except String (CExpr × Option Loc) := do
  return (← j.getObjVal? "cond" >>= fromJsonCExpr? enums ss none, ← parseLocOpt? j)

-- statics: [{"name", "type", "init"?, "loc"?, "func"?, "redecls"?,
-- "stream"?, "lib"?}], each object with static storage, a block-scope one
-- with its function; its type complete; lib the library's own
private def parseStatic? (enums : List CEnumDef) (ss : List CStructDef) (j : Json) :
    Except String (CStatic × Option String) := do
  let name ← j.getObjValAs? String "name"
  let ty ← j.getObjVal? "type" >>= parseObjType? enums ss
  if !complete ty then .error s!"{name}: incomplete type"
  let init ← match j.getObjVal? "init" with
    | .ok e    => some <$> fromJsonCExpr? enums ss none e
    | .error _ => pure none
  -- the library's stream of that name, a FILE * with no initializer
  let stream ← match j.getObjVal? "stream" with
    | .ok k    => do
      let k ← k.getNat?
      if ["stdin", "stdout", "stderr"].idxOf? name != some k then
        .error s!"{name}: stream {k} is not its stream"
      if ty != .ptr (.struct "__file" 0 0 false) false then
        .error s!"{name}: a stream that is not a FILE *"
      if init.isSome then .error s!"{name}: a stream with an initializer"
      pure (some k)
    | .error _ => pure none
  let redecls ← match j.getObjVal? "redecls" with
    | .ok rs   => (← rs.getArr?).toList.mapM (parseObjType? enums ss)
    | .error _ => pure []
  let lit ← match j.getObjVal? "literal" with
    | .ok bs   => some <$> (← bs.getArr?).toList.mapM (·.getNat?)
    | .error _ => pure none
  let lib ← match j.getObjVal? "lib" with
    | .ok b    => b.getBool?
    | .error _ => pure false
  return ({ name, ty, init, loc := ← parseLocOpt? j, redecls, lit, stream, lib },
          (j.getObjValAs? String "func").toOption)

-- every name the program declares, its enumerators too
private def progNames (enums : List CEnumDef) (functions : List CFunc)
    (statics : List (CStatic × Option String)) : Std.HashSet String :=
  Std.HashSet.ofList <| enums.flatMap (·.members.map (·.1)) ++ functions.map (·.name) ++
    statics.map (·.1.name) ++
    functions.flatMap fun f => f.params.map (·.name) ++ (f.body.flatMap declaredTypes).map (·.1)

-- the string literals each an object (C11 6.4.5p6): an array of char,
-- read-only, under a name no other name in the program has; identical
-- literals share one (p7 leaves it unspecified)
private def litObjs (enums : List CEnumDef) (functions : List CFunc)
    (statics : List (CStatic × Option String)) (asserts : List (CExpr × Option Loc)) :
    List CFunc × List (CStatic × Option String) × List (CExpr × Option Loc) :=
  let taken := progNames enums functions statics
  -- each literal's object by its bytes, the objects in order, the next number
  let f (e : CExpr) : StateM (Std.HashMap (List Nat) String × Array (List Nat × String) × Nat) CExpr := do
    match e with
    | .var v =>
      if !v.startsWith "\"" then return e
      let bs := litBytes v
      let (byBytes, objs, k) ← get
      match byBytes.get? bs with
      | some n => return .var n
      | none =>
        let k := Id.run do
          let mut k := k
          while taken.contains s!"__lit{k}" do k := k + 1
          return k
        let n := s!"__lit{k}"
        set (byBytes.insert bs n, objs.push (bs, n), k + 1)
        return .var n
    | _ => return e
  let ((functions, statics, asserts), (_, objs, _)) := (do
    let fs ← functions.mapM fun (fn : CFunc) => do pure { fn with body := ← fn.body.mapM (mapS f) }
    let ss ← statics.mapM fun ((s : CStatic), (fn : Option String)) => do pure ({ s with init := ← s.init.mapM (mapE f) }, fn)
    let as ← asserts.mapM fun ((e : CExpr), (l : Option Loc)) => do pure (← mapE f e, l)
    pure (fs, ss, as)).run ({}, #[], 0)
  let lits := objs.toList.map fun (bs, n) =>
    ({ name := n, ty := .array (.scalar mkCharType false) (bs.length + 1),
       init := some (.initList ((bs ++ [0]).map fun (b : Nat) => ([], .intlit (b : Int) .dec ""))), lit := some bs },
     (none : Option String))
  (functions, lits ++ statics, asserts)

-- a compound literal outside a function an object with static storage
-- (C11 6.5.2.5p5): a static of its type, set by its list, under a name no
-- other name in the program has; one in a block-scope static's initializer
-- is automatic, so not constant, and stays for the validator to reject
private def clObjs (enums : List CEnumDef) (functions : List CFunc)
    (statics : List (CStatic × Option String)) : List (CStatic × Option String) :=
  let taken := progNames enums functions statics
  -- the objects, innermost first, and the next number
  let f (loc : Option Loc) (e : CExpr) : StateM (Array CStatic × Nat) CExpr := do
    match e with
    | .compound ty its =>
      let (objs, k) ← get
      let k := Id.run do
        let mut k := k
        while taken.contains s!"__cl{k}" do k := k + 1
        return k
      let n := s!"__cl{k}"
      set (objs.push { name := n, ty, init := some (.initList its), loc }, k + 1)
      return .var n
    | _ => return e
  let (ss, (objs, _)) := (statics.mapM fun ((s : CStatic), (fn : Option String)) => do
    if fn.isSome then pure (s, fn) else pure ({ s with init := ← s.init.mapM (mapE (f s.loc)) }, fn)).run (#[], 0)
  objs.toList.map (·, none) ++ ss

private partial def openLens (ctx : TyCtx) (consts : List String) (enums : List CEnumDef) :
    CStmt → Except String CStmt
  | .decl n ty i     => return .decl n (← openLen ctx consts enums n ty i) i
  | .ite c t e       => return .ite c (← t.mapM go) (← e.mapM (·.mapM go))
  | .whl c b         => return .whl c (← b.mapM go)
  | .dowhile c b     => return .dowhile c (← b.mapM go)
  | .for_ i c st b   => return .for_ (← i.mapM go) c st (← b.mapM go)
  | .switch e cs     => return .switch e (← cs.mapM fun (.mk l b) => return .mk l (← b.mapM go))
  | .block b         => return .block (← b.mapM go)
  | .codeLoc l s     => return .codeLoc l (← go s)
  | s                => return s
where go := openLens ctx consts enums

-- the library functions a program declared: each name one of 7.22.3's
-- four, 7.21.6's, 7.21.7's or 7.22.1.3's, each once (6.7p3's repeated declarations are merged by the
-- front end)
private def parseLibs? (j : Json) : Except String (List String) := do
  let names ← (← j.getArr?).toList.mapM Json.getStr?
  names.forM fun n =>
    if (libSig? n).isNone then .error s!"libs: unknown library function {n}"
    else if (names.filter (· == n)).length > 1 then .error s!"libs: {n} declared twice"
    else .ok ()
  return names

-- CProgram: schema_version must be exactly 29; checked before any other
-- field; the enumerators come first, for the array lengths and assertions,
-- then the structs and unions
instance : Lean.FromJson CProgram where
  fromJson? j := do
    let sv ← match j.getObjVal? "schema_version" with
      | .error _ => .error "schema_version: missing, expected 29"
      | .ok v    => v.getInt?
    if sv ≠ 29 then .error s!"schema_version: expected 29, got {sv}"
    else do
    let file      ← j.getObjValAs? String       "file"
    let enums     ← match j.getObjVal? "enums" with
      | .ok es   => parseCEnumDefs? es
      | .error _ => pure []
    let structs ← match j.getObjVal? "structs" with
      | .ok sj   => parseCStructDefs? enums sj
      | .error _ => pure []
    let ss := structs
    let functions ← (← j.getObjVal? "functions" >>= Json.getArr?).toList.mapM (parseCFunc? enums ss)
    let asserts   ← match j.getObjVal? "asserts" with
      | .ok as   => (← as.getArr?).toList.mapM (parseAssert? enums ss)
      | .error _ => pure []
    let statics   ← match j.getObjVal? "statics" with
      | .ok sj   => (← sj.getArr?).toList.mapM (parseStatic? enums ss)
      | .error _ => pure []
    let libs      ← match j.getObjVal? "libs" with
      | .ok lj   => parseLibs? lj
      | .error _ => pure []
    let names     ← match j.getObjVal? "names" with
      | .ok nj   => (← nj.getObj?).toList.mapM fun (k, v) => return (k, ← v.getStr?)
      | .error _ => pure []
    let consts := enums.flatMap (·.members.map (·.1))
    let (functions, statics, asserts) := litObjs enums functions statics asserts
    let statics := clObjs enums functions statics
    let lits := ({ file := "", functions := [], statics := statics.map (·.1) } : CProgram).lits
    -- open arrays' lengths, before any sizeof reads them; names are unique
    -- per function, so a function's objects and the statics type its lists
    let raw := statics.map (fun (s, _) => (s.name, s.ty))
    let funcs := functions.map (fun f => (f.name, f))
    let functions ← functions.mapM fun f => do
      let vs := raw ++ f.params.map (fun p => (p.name, p.ty)) ++ f.body.flatMap declaredTypes
      let ctx : TyCtx := { vars := vs, funcs, structs, lits, libs }
      return { f with body := ← f.body.mapM fun s => do
        openLens ctx consts enums (← mapS (openCompound ctx consts enums) s) }
    let statics ← statics.mapM fun (s, fn) => do
      let locals := match fn.bind (fun n => functions.find? (·.name == n)) with
        | some f => f.params.map (fun p => (p.name, p.ty)) ++ f.body.flatMap declaredTypes
        | none   => []
      let ctx : TyCtx := { vars := raw ++ locals, funcs, structs, lits, libs }
      let init ← s.init.mapM (mapE (openCompound ctx consts enums))
      return ({ s with ty := ← openLen ctx consts enums s.name s.ty init, init }, fn)
    -- a sizeof in a static's initializer is its value, as a type's is: the
    -- statics and, for a block-scope one, its function's objects typed
    let vars := statics.map (fun (s, _) => (s.name, s.ty))
    let statics := statics.map fun (s, fn) =>
      let locals := match fn.bind (fun n => functions.find? (·.name == n)) with
        | some f => f.params.map (fun p => (p.name, p.ty)) ++ f.body.flatMap declaredTypes
        | none   => []
      let ctx : TyCtx := { vars := vars ++ locals, funcs := functions.map (fun f => (f.name, f)),
                           structs, lits, libs }
      { s with init := s.init.map (foldSizeof ctx consts enums) }
    return { file, functions, enums, structs, asserts, statics, libs, names }

-- ToJson: supports the stability check (fromJson? ∘ toJson ∘ fromJson? = fromJson?)

-- map IntType back to the canonical 12 type-name strings
private def intTypeToStr : IntType → String
  | ⟨_, .bool_⟩         => "bool"
  | ⟨_, .plainChar_⟩    => "char"
  | ⟨true,  .char_⟩     => "schar"
  | ⟨false, .char_⟩     => "uchar"
  | ⟨true,  .short_⟩    => "short"
  | ⟨false, .short_⟩    => "ushort"
  | ⟨true,  .int_⟩      => "int"
  | ⟨false, .int_⟩      => "uint"
  | ⟨true,  .long_⟩     => "long"
  | ⟨false, .long_⟩     => "ulong"
  | ⟨true,  .longLong_⟩ => "llong"
  | ⟨false, .longLong_⟩ => "ullong"

private def toJsonCType : CType → Json
  | .scalar it false => .str (intTypeToStr it)
  | .scalar it true  => Json.mkObj [("const", .bool true), ("type", .str (intTypeToStr it))]
  | .array e 0       => Json.mkObj [("array", toJsonCType e), ("open", .bool true)]
  | .array e len     => Json.mkObj [("array", toJsonCType e), ("len", Json.mkObj
      [("kind", .str "intlit"), ("radix", (10 : Nat)), ("suffix", .str ""), ("value", len)])]
  | .enum   n false  => Json.mkObj [("enum", .str n)]
  | .enum   n true   => Json.mkObj [("const", .bool true), ("enum", .str n)]
  | .ptr    p false  => Json.mkObj [("ptr", toJsonCType p)]
  | .ptr    p true   => Json.mkObj [("const", .bool true), ("ptr", toJsonCType p)]
  | .struct n _ _ false => Json.mkObj [("struct", .str n)]
  | .struct n _ _ true  => Json.mkObj [("const", .bool true), ("struct", .str n)]
  | .void false      => .str "void"
  | .void true       => Json.mkObj [("const", .bool true), ("type", .str "void")]
  | .float b false   => .str (if b then "double" else "float")
  | .float b true    => Json.mkObj [("const", .bool true), ("type", .str (if b then "double" else "float"))]
  | .fn r ps         => Json.mkObj [("fn", toJsonCType r),
      ("params", .arr (ps.attach.map (fun ⟨p, _⟩ => toJsonCType p)).toArray)]

instance : Lean.ToJson CType where toJson := toJsonCType

private def toJsonLitRadix : LitRadix → Json
  | .dec   => Lean.toJson (10 : Int)
  | .oct   => Lean.toJson (8  : Int)
  | .hex   => Lean.toJson (16 : Int)
  | .char_ => .str "char"

-- an initializer item: its designators, each an index or a member, and init
private def toJsonItem (ds : List (Sum Nat String)) (init : Json) : Json :=
  Json.mkObj ((if ds.isEmpty then [] else [("desig", .arr (ds.map fun d => match d with
    | .inl i => Json.mkObj [("index", Json.mkObj [("kind", .str "intlit"), ("radix", toJsonLitRadix .dec),
                  ("suffix", .str ""), ("value", Lean.toJson (i : Int))])]
    | .inr f => Json.mkObj [("field", .str f)]).toArray)]) ++ [("init", init)])

private def toJsonCExpr : CExpr → Json
  | .intlit v r s    =>
    Json.mkObj [("kind", .str "intlit"), ("radix", toJsonLitRadix r),
                ("suffix", .str s), ("value", Lean.toJson v)]
  | .fltlit d b      =>
    Json.mkObj [("bits", Lean.toJson b), ("kind", .str "fltlit"),
                ("type", .str (if d then "double" else "float"))]
  | .var n           => Json.mkObj [("kind", .str "var"), ("name", .str n)]
  | .binop op l r    =>
    Json.mkObj [("kind", .str "binop"), ("l", toJsonCExpr l), ("op", .str op), ("r", toJsonCExpr r)]
  | .unop op e       =>
    Json.mkObj [("e", toJsonCExpr e), ("kind", .str "unop"), ("op", .str op)]
  | .incdec op pos t =>
    Json.mkObj [("kind", .str "incdec"), ("op", .str op), ("pos", .str pos), ("target", toJsonCExpr t)]
  | .ternary c t f   =>
    Json.mkObj [("cond", toJsonCExpr c), ("f", toJsonCExpr f), ("kind", .str "ternary"), ("t", toJsonCExpr t)]
  | .comma a b       =>
    Json.mkObj [("first", toJsonCExpr a), ("kind", .str "comma"), ("second", toJsonCExpr b)]
  | .index b i       =>
    Json.mkObj [("base", toJsonCExpr b), ("idx", toJsonCExpr i), ("kind", .str "index")]
  | .call n args     =>
    Json.mkObj [("args", .arr (args.map toJsonCExpr).toArray), ("kind", .str "call"), ("name", .str n)]
  | .callPtr fe args =>
    Json.mkObj [("args", .arr (args.map toJsonCExpr).toArray), ("fn", toJsonCExpr fe), ("kind", .str "callptr")]
  | .callNp n args   =>
    Json.mkObj [("args", .arr (args.map toJsonCExpr).toArray), ("kind", .str "call"), ("name", .str n),
                ("noproto", .bool true)]
  | .assign op l r   =>
    Json.mkObj [("kind", .str "assign"), ("lhs", toJsonCExpr l), ("op", .str op), ("rhs", toJsonCExpr r)]
  | .cast ty e       =>
    Json.mkObj [("e", toJsonCExpr e), ("kind", .str "cast"), ("type", Lean.toJson ty)]
  | .enumConst n     =>
    Json.mkObj [("kind", .str "enumconst"), ("name", .str n)]
  | .addrOf e        =>
    Json.mkObj [("e", toJsonCExpr e), ("kind", .str "addrof")]
  | .deref e         =>
    Json.mkObj [("e", toJsonCExpr e), ("kind", .str "deref")]
  | .sizeofExpr e    =>
    Json.mkObj [("e", toJsonCExpr e), ("kind", .str "sizeof")]
  | .member e f a    =>
    Json.mkObj ([("e", toJsonCExpr e), ("field", .str f), ("kind", .str "member")] ++
      if a then [("arrow", .bool true)] else [])
  -- core only, never in a document: written as the member access it is
  | .field p f _ _ | .bitfield p f _ _ _ _ =>
    Json.mkObj [("arrow", .bool true), ("e", toJsonCExpr p), ("field", .str f), ("kind", .str "member")]
  -- core only, never in a document: written as the 0 it is when no
  -- object is shared
  | .quiet e         => toJsonCExpr e
  | .unseq _ _       =>
    Json.mkObj [("kind", .str "intlit"), ("radix", toJsonLitRadix .dec),
                ("suffix", .str ""), ("value", Lean.toJson (0 : Int))]
  | .initList items  => Json.mkObj [("items", .arr (items.attach.map fun ⟨(ds, e), _⟩ =>
      toJsonItem ds (toJsonCExpr e)).toArray), ("kind", .str "initlist")]
  | .compound ty items => Json.mkObj [("items", .arr (items.attach.map fun ⟨(ds, e), _⟩ =>
      toJsonItem ds (toJsonCExpr e)).toArray), ("kind", .str "compound"), ("type", Lean.toJson ty)]
  -- core only, never in a document: written as the designated list it is
  | .agg _ items     => Json.mkObj [("items", .arr (items.attach.map fun ⟨(ds, _, _, _, e), _⟩ =>
      toJsonItem ds (toJsonCExpr e)).toArray), ("kind", .str "initlist")]
termination_by e => sizeOf e
decreasing_by all_goals first
  | decreasing_tactic
  | (have := List.sizeOf_lt_of_mem ‹_ ∈ _›; simp only [Prod.mk.sizeOf_spec] at *; simp_wf; omega)

instance : Lean.ToJson CExpr where toJson := toJsonCExpr

mutual
  private def toJsonCStmt : CStmt → Json
    | .decl n ty init | .obj n ty init =>
      Json.mkObj ([("kind", .str "decl"), ("name", .str n), ("type", Lean.toJson ty)] ++
        match init with | .none => [] | .some e => [("init", toJsonCExpr e)])
    | .assign op l r =>
      Json.mkObj [("kind", .str "assign"), ("lhs", toJsonCExpr l), ("op", .str op), ("rhs", toJsonCExpr r)]
    | .ite cond thn els =>
      Json.mkObj ([("cond", toJsonCExpr cond), ("kind", .str "if"), ("then", toJsonCStmts thn)] ++
        match els with | .none => [] | .some e => [("else", toJsonCStmts e)])
    | .whl cond body =>
      Json.mkObj [("body", toJsonCStmts body), ("cond", toJsonCExpr cond), ("kind", .str "while")]
    | .dowhile cond body =>
      Json.mkObj [("body", toJsonCStmts body), ("cond", toJsonCExpr cond), ("kind", .str "dowhile")]
    | .for_ ini con stp body =>
      Json.mkObj
        ([("body", toJsonCStmts body), ("kind", .str "for")] ++
         (match con with | .none => [] | .some c => [("cond", toJsonCExpr c)]) ++
         (match ini with | .none => [] | .some s => [("init", toJsonCStmt s)]) ++
         (match stp with | .none => [] | .some s => [("step", toJsonCStmt s)]))
    | .switch scrut cases =>
      Json.mkObj [("cases", .arr (cases.map toJsonCCase).toArray),
                  ("kind", .str "switch"), ("scrut", toJsonCExpr scrut)]
    | .brk => Json.mkObj [("kind", .str "break")]
    | .label n => Json.mkObj [("kind", .str "label"), ("name", .str n)]
    | .goto l i => Json.mkObj [("id", .num i), ("kind", .str "goto"), ("label", .str l)]
    | .contin => Json.mkObj [("kind", .str "continue")]
    -- core only, never in a document
    | .badCall f b args =>
      Json.mkObj [("args", .arr (args.map toJsonCExpr).toArray), ("count", .bool b),
                  ("kind", .str "badcall"), ("name", .str f)]
    | .ret v =>
      Json.mkObj ([("kind", .str "return")] ++
        match v with | .none => [] | .some e => [("value", toJsonCExpr e)])
    | .exprstmt e =>
      Json.mkObj [("expr", toJsonCExpr e), ("kind", .str "exprstmt")]
    | .block body =>
      Json.mkObj [("body", toJsonCStmts body), ("kind", .str "block")]
    | .codeLoc _ s => toJsonCStmt s
  termination_by s => sizeOf s

  private def toJsonCStmts : List CStmt → Json
    | ss => .arr (ss.map toJsonCStmt).toArray
  termination_by ss => sizeOf ss

  private def toJsonCCase : CCase → Json
    | .mk label body =>
      let vals : Json := match label with
        | .explicit vs => .arr (vs.map toJsonCExpr).toArray
        | .dflt        => .str "default"
      Json.mkObj [("body", toJsonCStmts body), ("vals", vals)]
  termination_by c => sizeOf c
end

instance : Lean.ToJson CStmt where toJson := toJsonCStmt
instance : Lean.ToJson CCase where toJson := toJsonCCase

private def toJsonParam (p : Param) : Json :=
  Json.mkObj [("name", .str p.name), ("type", Lean.toJson p.ty)]

instance : Lean.ToJson Param where toJson := toJsonParam

private def toJsonCEnumDef (e : CEnumDef) : Json :=
  let membersJson : Json := .arr (e.members.map (fun (n, v) =>
    Json.mkObj [("name", .str n), ("value", toJsonCExpr (.intlit v .dec ""))])).toArray
  Json.mkObj [("members", membersJson), ("name", .str e.name)]

instance : Lean.ToJson CEnumDef where toJson := toJsonCEnumDef

private def toJsonCStructDef (d : CStructDef) : Json :=
  Json.mkObj ([("fields", .arr (d.fields.zipIdx.map (fun ((n, t), i) =>
      match t, d.flex && i + 1 == d.fields.length with
      | .array e _, true => Json.mkObj [("flex", .bool true), ("name", .str n), ("type", toJsonCType e)]
      | _, _ =>
      Json.mkObj ((d.widths.lookup i).toList.map (fun (w : Nat) => ("bits", toJsonCExpr (.intlit w .dec ""))) ++
        [("name", .str n), ("type", toJsonCType t)]))).toArray), ("name", .str d.name)] ++
    d.pack.toList.map (fun p => ("pack", .num p)) ++
    if d.isUnion then [("union", .bool true)] else [])

private def toJsonCFunc (f : CFunc) : Json :=
  Json.mkObj ([("body",   .arr (f.body.map   toJsonCStmt).toArray),
               ("kind",   .str "func"),
               ("name",   .str f.name),
               ("params", .arr (f.params.map toJsonParam).toArray),
               ("ret",    Lean.toJson f.ret)] ++
    (if f.npRets.isEmpty then [] else [("np_rets", .arr (f.npRets.map toJsonCType).toArray)]) ++
    (if f.redecls.isEmpty then [] else [("redecls", .arr (f.redecls.map toJsonCType).toArray)]) ++
    if f.lib then [("lib", .bool true)] else [])

instance : Lean.ToJson CFunc where toJson := toJsonCFunc

instance : Lean.ToJson CProgram where
  toJson p :=
    let base := [("file",           .str p.file),
                 ("functions",      .arr (p.functions.map toJsonCFunc).toArray),
                 ("schema_version", .num 29)]
    let withEnums := if p.enums.isEmpty then base
      else base ++ [("enums", .arr (p.enums.map toJsonCEnumDef).toArray)]
    let withEnums := if p.structs.isEmpty then withEnums
      else withEnums ++ [("structs", .arr (p.structs.map toJsonCStructDef).toArray)]
    let withAsserts := if p.asserts.isEmpty then withEnums
      else withEnums ++ [("asserts", .arr (p.asserts.map (fun (e, _) =>
        Json.mkObj [("cond", toJsonCExpr e)])).toArray)]
    let withStatics := if p.statics.isEmpty then withAsserts
      else withAsserts ++ [("statics", .arr (p.statics.map (fun s =>
        Json.mkObj ([("name", .str s.name), ("type", toJsonCType s.ty)] ++
          s.init.toList.map (fun e => ("init", toJsonCExpr e)) ++
          (if s.redecls.isEmpty then [] else [("redecls", .arr (s.redecls.map toJsonCType).toArray)]) ++
          s.lit.toList.map (fun bs => ("literal", .arr (bs.map (fun b => .num b)).toArray)) ++
          s.stream.toList.map (fun k => ("stream", Lean.toJson k)) ++
          (if s.lib then [("lib", .bool true)] else [])))).toArray)]
    let withLibs := if p.libs.isEmpty then withStatics
      else withStatics ++ [("libs", .arr (p.libs.map (Json.str ·)).toArray)]
    let withNames := if p.names.isEmpty then withLibs
      else withLibs ++ [("names", Json.mkObj (p.names.map fun (k, v) => (k, .str v)))]
    Json.mkObj withNames
