import Lean.Data.Json
import CSemantics.Ast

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

-- deserializers below are intentionally partial: they recurse on Json sub-fields
-- extracted via getObjVal?, which is not provably decreasing; correctness is
-- established by the round-trip tests, not proofs, so partial is the right choice

-- CType: string scalar or {"array": scalar}
private partial def parseCType? (j : Json) : Except String CType := do
  match j with
  | .str "int"  => return .int
  | .str "long" => return .long
  | .str "uint" => return .uint
  | .str "char" => return .char
  | .str s      => .error s!"CType: unknown \"{s}\""
  | .obj _      => return .array (← parseCType? (← j.getObjVal? "array"))
  | _           => .error "CType: expected string or {\"array\":...} object"

instance : Lean.FromJson CType where fromJson? := parseCType?

-- CExpr: dispatched on "kind"; self-recursive
private partial def fromJsonCExpr? (j : Json) : Except String CExpr := do
  let kind ← j.getObjValAs? String "kind"
  match kind with
  | "intlit"  => return .intlit (← j.getObjValAs? Int "value")
  | "var"     => return .var    (← j.getObjValAs? String "name")
  | "binop"   =>
    return .binop (← j.getObjValAs? String "op")
                  (← j.getObjVal? "l" >>= fromJsonCExpr?)
                  (← j.getObjVal? "r" >>= fromJsonCExpr?)
  | "unop"    =>
    return .unop (← j.getObjValAs? String "op")
                 (← j.getObjVal? "e" >>= fromJsonCExpr?)
  | "incdec"  =>
    return .incdec (← j.getObjValAs? String "op")
                   (← j.getObjValAs? String "pos")
                   (← j.getObjVal? "target" >>= fromJsonCExpr?)
  | "ternary" =>
    return .ternary (← j.getObjVal? "cond" >>= fromJsonCExpr?)
                    (← j.getObjVal? "t"    >>= fromJsonCExpr?)
                    (← j.getObjVal? "f"    >>= fromJsonCExpr?)
  | "comma"   =>
    return .comma (← j.getObjVal? "first"  >>= fromJsonCExpr?)
                  (← j.getObjVal? "second" >>= fromJsonCExpr?)
  | "index"   =>
    return .index (← j.getObjVal? "base" >>= fromJsonCExpr?)
                  (← j.getObjVal? "idx"  >>= fromJsonCExpr?)
  | "call"    =>
    let name    ← j.getObjValAs? String "name"
    let argsArr ← j.getObjVal? "args" >>= Json.getArr?
    let args    ← argsArr.toList.mapM fromJsonCExpr?
    return .call name args
  -- assign in expression position (e.g. inside comma); see min3.json
  | "assign"  =>
    return .assign (← j.getObjValAs? String "op")
                   (← j.getObjVal? "lhs" >>= fromJsonCExpr?)
                   (← j.getObjVal? "rhs" >>= fromJsonCExpr?)
  | k => .error s!"CExpr: unknown kind \"{k}\""

instance : Lean.FromJson CExpr where fromJson? := fromJsonCExpr?

-- CaseLabel: int array → explicit; string "default" → dflt
private def parseCaseLabel? (j : Json) : Except String CaseLabel :=
  match j with
  | .str "default" => .ok .dflt
  | .arr a         => (a.toList.mapM Json.getInt?).map .explicit
  | _              => .error "CaseLabel: expected int array or \"default\""

instance : Lean.FromJson CaseLabel where fromJson? := parseCaseLabel?

-- CStmt / CCase: mutually recursive
mutual
  -- parse the inner statement node (without loc wrapping)
  private partial def fromJsonCStmtRaw? (j : Json) : Except String CStmt := do
    let kind ← j.getObjValAs? String "kind"
    match kind with
    | "decl"     =>
      return .decl (← j.getObjValAs? String "name")
                   (← j.getObjValAs? CType  "type")
                   (← optF j "init" fromJsonCExpr?)
    -- statement assign; "kind":"assign" in statement position
    | "assign"   =>
      return .assign (← j.getObjValAs? String "op")
                     (← j.getObjVal? "lhs" >>= fromJsonCExpr?)
                     (← j.getObjVal? "rhs" >>= fromJsonCExpr?)
    | "if"       =>
      return .ite (← j.getObjVal? "cond" >>= fromJsonCExpr?)
                  (← j.getObjVal? "then" >>= fromJsonCStmts?)
                  (← optF j "else" fromJsonCStmts?)
    | "while"    =>
      return .whl (← j.getObjVal? "cond" >>= fromJsonCExpr?)
                  (← j.getObjVal? "body" >>= fromJsonCStmts?)
    | "dowhile"  =>
      return .dowhile (← j.getObjVal? "cond" >>= fromJsonCExpr?)
                      (← j.getObjVal? "body" >>= fromJsonCStmts?)
    | "for"      =>
      return .for_ (← optF j "init" fromJsonCStmt?)
                   (← optF j "cond" fromJsonCExpr?)
                   (← optF j "step" fromJsonCStmt?)
                   (← j.getObjVal? "body" >>= fromJsonCStmts?)
    | "switch"   =>
      let scrut    ← j.getObjVal? "scrut" >>= fromJsonCExpr?
      let casesArr ← j.getObjVal? "cases" >>= Json.getArr?
      let cases    ← casesArr.toList.mapM fromJsonCCase?
      return .switch scrut cases
    | "break"    => return .brk
    | "return"   => return .ret (← optF j "value" fromJsonCExpr?)
    | "exprstmt" => return .exprstmt (← j.getObjVal? "expr" >>= fromJsonCExpr?)
    | k          => .error s!"CStmt: unknown kind \"{k}\""

  -- parse statement; if a "loc" field is present, wrap the result in codeLoc
  private partial def fromJsonCStmt? (j : Json) : Except String CStmt := do
    let stmt ← fromJsonCStmtRaw? j
    let loc  ← parseLocOpt? j
    match loc with
    | .none   => return stmt
    | .some l => return .codeLoc l stmt

  private partial def fromJsonCStmts? (j : Json) : Except String (List CStmt) := do
    let arr ← j.getArr?
    arr.toList.mapM fromJsonCStmt?

  private partial def fromJsonCCase? (j : Json) : Except String CCase := do
    let label ← j.getObjVal? "vals" >>= parseCaseLabel?
    let body  ← j.getObjVal? "body" >>= fromJsonCStmts?
    return .mk label body
end

instance : Lean.FromJson CStmt where fromJson? := fromJsonCStmt?
instance : Lean.FromJson CCase where fromJson? := fromJsonCCase?

-- Param
instance : Lean.FromJson Param where
  fromJson? j := do
    let name ← j.getObjValAs? String "name"
    let ty   ← j.getObjValAs? CType  "type"
    return { name, ty }

-- CFunc
instance : Lean.FromJson CFunc where
  fromJson? j := do
    let name   ← j.getObjValAs? String       "name"
    let ret    ← j.getObjValAs? CType         "ret"
    let params ← j.getObjValAs? (List Param)  "params"
    let body   ← j.getObjVal?   "body"       >>= fromJsonCStmts?
    let loc    ← parseLocOpt? j
    return { name, ret, params, body, loc }

-- CProgram: accepts schema_version field (ignored; both v1 and v2 accepted)
instance : Lean.FromJson CProgram where
  fromJson? j := do
    let file      ← j.getObjValAs? String       "file"
    let functions ← j.getObjValAs? (List CFunc) "functions"
    return { file, functions }

-- ToJson: supports the stability check (fromJson? ∘ toJson ∘ fromJson? = fromJson?)

private def toJsonCType : CType → Json
  | .int     => .str "int"
  | .long    => .str "long"
  | .uint    => .str "uint"
  | .char    => .str "char"
  | .array e => Json.mkObj [("array", toJsonCType e)]

instance : Lean.ToJson CType where toJson := toJsonCType

private def toJsonCExpr : CExpr → Json
  | .intlit v        => Json.mkObj [("kind", .str "intlit"), ("value", Lean.toJson v)]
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

instance : Lean.ToJson CExpr where toJson := toJsonCExpr

mutual
  private def toJsonCStmt : CStmt → Json
    | .decl n ty init =>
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
    | .codeLoc _ s => toJsonCStmt s
  termination_by s => sizeOf s

  private def toJsonCStmts : List CStmt → Json
    | ss => .arr (ss.map toJsonCStmt).toArray
  termination_by ss => sizeOf ss

  private def toJsonCCase : CCase → Json
    | .mk label body =>
      let vals : Json := match label with
        | .explicit vs => .arr (vs.map Lean.toJson).toArray
        | .dflt        => .str "default"
      Json.mkObj [("body", toJsonCStmts body), ("vals", vals)]
  termination_by c => sizeOf c
end

instance : Lean.ToJson CStmt where toJson := toJsonCStmt
instance : Lean.ToJson CCase where toJson := toJsonCCase

private def toJsonParam (p : Param) : Json :=
  Json.mkObj [("name", .str p.name), ("type", Lean.toJson p.ty)]

instance : Lean.ToJson Param where toJson := toJsonParam

private def toJsonCFunc (f : CFunc) : Json :=
  Json.mkObj [("body",   .arr (f.body.map   toJsonCStmt).toArray),
              ("kind",   .str "func"),
              ("name",   .str f.name),
              ("params", .arr (f.params.map toJsonParam).toArray),
              ("ret",    Lean.toJson f.ret)]

instance : Lean.ToJson CFunc where toJson := toJsonCFunc

instance : Lean.ToJson CProgram where
  toJson p :=
    Json.mkObj [("file",           .str p.file),
                ("functions",      .arr (p.functions.map toJsonCFunc).toArray),
                ("schema_version", .num 2)]
