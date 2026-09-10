-- AST inductives mirroring the JSON schema emitted by frontend/c_to_json.py

-- scalar and array types; array elem is always scalar in v1 frontend
inductive CType where
  | int | long | uint | char
  | array (elem : CType)
  deriving Repr, BEq

-- function parameter
structure Param where
  name : String
  ty   : CType
  deriving Repr, BEq

-- lvalues reuse CExpr (.var / .index); the frontend's _lv emits the same JSON shape
inductive CExpr where
  | intlit  (value : Int)
  | var     (name : String)
  | binop   (op : String) (l r : CExpr)
  | unop    (op : String) (e : CExpr)
  | incdec  (op : String) (pos : String) (target : CExpr)
  | ternary (cond t f : CExpr)
  | comma   (first second : CExpr)
  | index   (base idx : CExpr)
  | call    (name : String) (args : List CExpr)
  -- surface: assign in expression position; elaborator lifts to CStmt.assign
  | assign  (op : String) (lhs : CExpr) (rhs : CExpr)
  deriving Repr, BEq

-- switch case label: explicit integer list or default
inductive CaseLabel where
  | explicit (vals : List Int)
  | dflt
  deriving Repr, BEq

mutual

inductive CStmt where
  | decl     (name : String) (ty : CType) (init : Option CExpr)
  -- statement assign; core form; surface CExpr.assign elaborates here
  | assign   (op : String) (lhs : CExpr) (rhs : CExpr)
  | ite      (cond : CExpr) (thn : List CStmt) (els : Option (List CStmt))
  | whl      (cond : CExpr) (body : List CStmt)
  | dowhile  (cond : CExpr) (body : List CStmt)
  | for_     (init : Option CStmt) (cond : Option CExpr)
             (step : Option CStmt) (body : List CStmt)
  | switch   (scrut : CExpr) (cases : List CCase)
  | brk
  | ret      (value : Option CExpr)
  | exprstmt (expr : CExpr)

-- single case shape: label (explicit or default) + body; mirrors frontend "vals" field
inductive CCase where
  | mk (label : CaseLabel) (body : List CStmt)

end

deriving instance Repr for CStmt, CCase
deriving instance BEq for CStmt, CCase

structure CFunc where
  name   : String
  ret    : CType
  params : List Param
  body   : List CStmt
  deriving Repr, BEq

structure CProgram where
  file      : String
  functions : List CFunc
  deriving Repr, BEq

-- construction sanity: max2 program
private def max2Ast : CProgram := {
  file := "max2.c"
  functions := [{
    name   := "max2"
    ret    := .int
    params := [⟨"x", .int⟩, ⟨"y", .int⟩]
    body   := [.ite (.binop ">=" (.var "x") (.var "y"))
                    [.ret (.some (.var "x"))]
                    (.some [.ret (.some (.var "y"))])]
  }]
}

#guard (match max2Ast.functions with
        | [f] => f.name == "max2" && f.params.length == 2
        | _   => false)

-- switch sanity: one explicit case (vals [0]) and a default
private def switchEx : CStmt :=
  .switch (.var "d") [
    .mk (.explicit [0]) [.assign "=" (.var "r") (.intlit 0), .brk],
    .mk .dflt           [.assign "=" (.var "r") (.intlit (-1)), .brk]
  ]

#guard (match switchEx with
        | .switch _ [_, .mk .dflt _] => true
        | _ => false)
