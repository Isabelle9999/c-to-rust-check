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
  | .enum n _   => enums.any (·.name == n)
  | .ptr p _    => enumsDefined enums p
  | .array e _  => enumsDefined enums e
  | .scalar _ _ => true

-- CType: string (non-const scalar), {"ptr": CType, "const"?: bool},
-- {"array": CType, "len": expr}, {"enum": string, "const"?: bool}, or
-- {"type": string, "const"?: bool}; an array's length is an integer constant
-- expression over the program's enumerators, above 0 (C11 6.7.6.2p1)
mutual
private partial def parseCType? (enums : List CEnumDef) (j : Json) : Except String CType := do
  match j with
  | .str s   =>
    let it ← parseIntTypeStr? s
    return .scalar it false
  | .obj _   =>
    match j.getObjVal? "ptr" with
    | .ok ptrJ =>
      let pointee ← parseCType? enums ptrJ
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
    match j.getObjVal? "array" with
    | .ok arrJ =>
      let elem ← parseCType? enums arrJ
      match constValue enums (← j.getObjVal? "len" >>= fromJsonCExpr? enums) with
      | some n =>
        if n ≤ 0 then .error s!"array length {n} is not above 0"
        -- gcc's and clang's limit: a size fits a ptrdiff_t (6.5.6p9)
        else if n.toNat * typeSize elem ≥ 2 ^ 63 then .error "array type is too large"
        else return .array elem n.toNat
      | none   => .error "array length is not an integer constant expression"
    | .error _ =>
      let tyStr   ← j.getObjValAs? String "type"
      let it      ← parseIntTypeStr? tyStr
      let isConst := match j.getObjValAs? Bool "const" with
        | .ok b    => b
        | .error _ => false
      return .scalar it isConst
  | _ => .error "CType: expected string or object"


-- deserializers below are intentionally partial: they recurse on Json sub-fields
-- extracted via getObjVal?, which is not provably decreasing; correctness is
-- established by the round-trip tests, not proofs, so partial is the right choice

-- CExpr: dispatched on "kind"; self-recursive
private partial def fromJsonCExpr? (enums : List CEnumDef) (j : Json) : Except String CExpr := do
  let kind ← j.getObjValAs? String "kind"
  match kind with
  | "intlit"  =>
    let value  ← j.getObjValAs? Int "value"
    let radix  ← j.getObjVal? "radix" >>= parseLitRadix?
    let suffix ← j.getObjValAs? String "suffix"
    return .intlit value radix suffix
  | "var"     => return .var    (← j.getObjValAs? String "name")
  | "binop"   =>
    return .binop (← j.getObjValAs? String "op")
                  (← j.getObjVal? "l" >>= fromJsonCExpr? enums)
                  (← j.getObjVal? "r" >>= fromJsonCExpr? enums)
  | "unop"    =>
    return .unop (← j.getObjValAs? String "op")
                 (← j.getObjVal? "e" >>= fromJsonCExpr? enums)
  | "incdec"  =>
    return .incdec (← j.getObjValAs? String "op")
                   (← j.getObjValAs? String "pos")
                   (← j.getObjVal? "target" >>= fromJsonCExpr? enums)
  | "ternary" =>
    return .ternary (← j.getObjVal? "cond" >>= fromJsonCExpr? enums)
                    (← j.getObjVal? "t"    >>= fromJsonCExpr? enums)
                    (← j.getObjVal? "f"    >>= fromJsonCExpr? enums)
  | "comma"   =>
    return .comma (← j.getObjVal? "first"  >>= fromJsonCExpr? enums)
                  (← j.getObjVal? "second" >>= fromJsonCExpr? enums)
  | "index"   =>
    return .index (← j.getObjVal? "base" >>= fromJsonCExpr? enums)
                  (← j.getObjVal? "idx"  >>= fromJsonCExpr? enums)
  | "call"    =>
    let name    ← j.getObjValAs? String "name"
    let argsArr ← j.getObjVal? "args" >>= Json.getArr?
    let args    ← argsArr.toList.mapM (fromJsonCExpr? enums)
    return .call name args
  -- assign in expression position (e.g. inside comma in min3)
  | "assign"  =>
    return .assign (← j.getObjValAs? String "op")
                   (← j.getObjVal? "lhs" >>= fromJsonCExpr? enums)
                   (← j.getObjVal? "rhs" >>= fromJsonCExpr? enums)
  | "cast"      =>
    return .cast (← j.getObjVal? "type" >>= parseCType? enums)
                 (← j.getObjVal? "e" >>= fromJsonCExpr? enums)
  | "enumconst" =>
    return .enumConst (← j.getObjValAs? String "name")
  | "addrof" =>
    return .addrOf (← j.getObjVal? "e" >>= fromJsonCExpr? enums)
  | "deref" =>
    return .deref (← j.getObjVal? "e" >>= fromJsonCExpr? enums)
  -- sizeof and _Alignof of a type are its size and alignment, an unsigned
  -- long, x86-64's size_t, once read (C11 6.5.3.4p2, p3, p5)
  | "sizeof" =>
    match j.getObjVal? "type" with
    | .ok tj   => return .intlit (typeSize (← typeArg? enums tj)) .dec "ul"
    | .error _ => return .sizeofExpr (← j.getObjVal? "e" >>= fromJsonCExpr? enums)
  | "alignof" =>
    return .intlit (typeAlign (← j.getObjVal? "type" >>= typeArg? enums)) .dec "ul"
  | k => .error s!"CExpr: unknown kind \"{k}\""

-- sizeof's or _Alignof's type: a complete one (C11 6.5.3.4p1)
private partial def typeArg? (enums : List CEnumDef) (j : Json) : Except String CType := do
  let ty ← parseCType? enums j
  if enumsDefined enums ty then return ty
  else .error "sizeof or _Alignof of an enumeration not defined before it"
end

instance : Lean.FromJson CType where fromJson? := parseCType? []
instance : Lean.FromJson CExpr where fromJson? := fromJsonCExpr? []

-- CaseLabel: expression array → explicit; string "default" → dflt
private def parseCaseLabel? (enums : List CEnumDef) (j : Json) : Except String CaseLabel :=
  match j with
  | .str "default" => .ok .dflt
  | .arr a         => (a.toList.mapM (fromJsonCExpr? enums)).map .explicit
  | _              => .error "CaseLabel: expected expression array or \"default\""

instance : Lean.FromJson CaseLabel where fromJson? := parseCaseLabel? []

-- CStmt / CCase: mutually recursive
mutual
  -- parse the inner statement node (without loc wrapping)
  private partial def fromJsonCStmtRaw? (enums : List CEnumDef) (j : Json) : Except String CStmt := do
    let kind ← j.getObjValAs? String "kind"
    match kind with
    | "decl"     =>
      return .decl (← j.getObjValAs? String "name")
                   (← j.getObjVal? "type" >>= parseCType? enums)
                   (← optF j "init" (fromJsonCExpr? enums))
    -- statement assign; "kind":"assign" in statement position
    | "assign"   =>
      return .assign (← j.getObjValAs? String "op")
                     (← j.getObjVal? "lhs" >>= fromJsonCExpr? enums)
                     (← j.getObjVal? "rhs" >>= fromJsonCExpr? enums)
    | "if"       =>
      return .ite (← j.getObjVal? "cond" >>= fromJsonCExpr? enums)
                  (← j.getObjVal? "then" >>= fromJsonCStmts? enums)
                  (← optF j "else" (fromJsonCStmts? enums))
    | "while"    =>
      return .whl (← j.getObjVal? "cond" >>= fromJsonCExpr? enums)
                  (← j.getObjVal? "body" >>= fromJsonCStmts? enums)
    | "dowhile"  =>
      return .dowhile (← j.getObjVal? "cond" >>= fromJsonCExpr? enums)
                      (← j.getObjVal? "body" >>= fromJsonCStmts? enums)
    | "for"      =>
      return .for_ (← optF j "init" (fromJsonCStmt? enums))
                   (← optF j "cond" (fromJsonCExpr? enums))
                   (← optF j "step" (fromJsonCStmt? enums))
                   (← j.getObjVal? "body" >>= fromJsonCStmts? enums)
    | "switch"   =>
      let scrut    ← j.getObjVal? "scrut" >>= fromJsonCExpr? enums
      let casesArr ← j.getObjVal? "cases" >>= Json.getArr?
      let cases    ← casesArr.toList.mapM (fromJsonCCase? enums)
      return .switch scrut cases
    | "break"    => return .brk
    | "return"   => return .ret (← optF j "value" (fromJsonCExpr? enums))
    | "exprstmt" => return .exprstmt (← j.getObjVal? "expr" >>= fromJsonCExpr? enums)
    | "block"    => return .block (← j.getObjVal? "body" >>= fromJsonCStmts? enums)
    | k          => .error s!"CStmt: unknown kind \"{k}\""

  -- parse statement; if a "loc" field is present, wrap the result in codeLoc
  private partial def fromJsonCStmt? (enums : List CEnumDef) (j : Json) : Except String CStmt := do
    let stmt ← fromJsonCStmtRaw? enums j
    let loc  ← parseLocOpt? j
    match loc with
    | .none   => return stmt
    | .some l => return .codeLoc l stmt

  private partial def fromJsonCStmts? (enums : List CEnumDef) (j : Json) : Except String (List CStmt) := do
    let arr ← j.getArr?
    arr.toList.mapM (fromJsonCStmt? enums)

  private partial def fromJsonCCase? (enums : List CEnumDef) (j : Json) : Except String CCase := do
    let label ← j.getObjVal? "vals" >>= parseCaseLabel? enums
    let body  ← j.getObjVal? "body" >>= fromJsonCStmts? enums
    return .mk label body
end

instance : Lean.FromJson CStmt where fromJson? := fromJsonCStmt? []
instance : Lean.FromJson CCase where fromJson? := fromJsonCCase? []

-- a parameter declared as an array is a pointer to its element (C11
-- 6.7.6.3p7), once its length, if given, passes the array length check; a
-- const in its brackets is the pointer's own
private def parseParam? (enums : List CEnumDef) (j : Json) : Except String Param := do
  let name ← j.getObjValAs? String "name"
  let tj ← j.getObjVal? "type"
  match tj.getObjVal? "array" with
  | .ok ej =>
    if (tj.getObjVal? "len").toOption.isSome then discard <| parseCType? enums tj
    let c := (tj.getObjValAs? Bool "const").toOption.getD false
    return { name, ty := .ptr (← parseCType? enums ej) c }
  | .error _ => return { name, ty := ← parseCType? enums tj }

private def parseCFunc? (enums : List CEnumDef) (j : Json) : Except String CFunc := do
  let name   ← j.getObjValAs? String "name"
  let ret    ← j.getObjVal? "ret" >>= parseCType? enums
  let params ← (← j.getObjVal? "params" >>= Json.getArr?).toList.mapM (parseParam? enums)
  let body   ← j.getObjVal? "body" >>= fromJsonCStmts? enums
  let loc    ← parseLocOpt? j
  return { name, ret, params, body, loc }

instance : Lean.FromJson Param where fromJson? := parseParam? []
instance : Lean.FromJson CFunc where fromJson? := parseCFunc? []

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
          match constValue enums (← fromJsonCExpr? enums vj) with
          | some v => pure v
          | none   => .error s!"enum {name}: {n}'s value is not an integer constant expression"
      return ms ++ [(n, v)]) []
    return done ++ [({ name, members } : CEnumDef)]) []

-- asserts: [{"cond": expr, "loc"?: loc}], each _Static_assert (C11 6.7.10)
private def parseAssert? (enums : List CEnumDef) (j : Json) : Except String (CExpr × Option Loc) := do
  return (← j.getObjVal? "cond" >>= fromJsonCExpr? enums, ← parseLocOpt? j)

-- CProgram: schema_version must be exactly 7; checked before any other
-- field; the enumerators come first, for the array lengths and assertions
instance : Lean.FromJson CProgram where
  fromJson? j := do
    let sv ← match j.getObjVal? "schema_version" with
      | .error _ => .error "schema_version: missing, expected 7"
      | .ok v    => v.getInt?
    if sv ≠ 7 then .error s!"schema_version: expected 7, got {sv}"
    else do
    let file      ← j.getObjValAs? String       "file"
    let enums     ← match j.getObjVal? "enums" with
      | .ok es   => parseCEnumDefs? es
      | .error _ => pure []
    let functions ← (← j.getObjVal? "functions" >>= Json.getArr?).toList.mapM (parseCFunc? enums)
    let asserts   ← match j.getObjVal? "asserts" with
      | .ok as   => (← as.getArr?).toList.mapM (parseAssert? enums)
      | .error _ => pure []
    return { file, functions, enums, asserts }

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
  | .array e len     => Json.mkObj [("array", toJsonCType e), ("len", Json.mkObj
      [("kind", .str "intlit"), ("radix", (10 : Nat)), ("suffix", .str ""), ("value", len)])]
  | .enum   n false  => Json.mkObj [("enum", .str n)]
  | .enum   n true   => Json.mkObj [("const", .bool true), ("enum", .str n)]
  | .ptr    p false  => Json.mkObj [("ptr", toJsonCType p)]
  | .ptr    p true   => Json.mkObj [("const", .bool true), ("ptr", toJsonCType p)]

instance : Lean.ToJson CType where toJson := toJsonCType

private def toJsonLitRadix : LitRadix → Json
  | .dec   => Lean.toJson (10 : Int)
  | .oct   => Lean.toJson (8  : Int)
  | .hex   => Lean.toJson (16 : Int)
  | .char_ => .str "char"

private def toJsonCExpr : CExpr → Json
  | .intlit v r s    =>
    Json.mkObj [("kind", .str "intlit"), ("radix", toJsonLitRadix r),
                ("suffix", .str s), ("value", Lean.toJson v)]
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

private def toJsonCFunc (f : CFunc) : Json :=
  Json.mkObj [("body",   .arr (f.body.map   toJsonCStmt).toArray),
              ("kind",   .str "func"),
              ("name",   .str f.name),
              ("params", .arr (f.params.map toJsonParam).toArray),
              ("ret",    Lean.toJson f.ret)]

instance : Lean.ToJson CFunc where toJson := toJsonCFunc

instance : Lean.ToJson CProgram where
  toJson p :=
    let base := [("file",           .str p.file),
                 ("functions",      .arr (p.functions.map toJsonCFunc).toArray),
                 ("schema_version", .num 7)]
    let withEnums := if p.enums.isEmpty then base
      else base ++ [("enums", .arr (p.enums.map toJsonCEnumDef).toArray)]
    let withAsserts := if p.asserts.isEmpty then withEnums
      else withEnums ++ [("asserts", .arr (p.asserts.map (fun (e, _) =>
        Json.mkObj [("cond", toJsonCExpr e)])).toArray)]
    Json.mkObj withAsserts
