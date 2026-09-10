import Std.Data.HashMap
import CSemantics.Ast
import CSemantics.Runtime

-- structured error types; never strings
inductive ValidationError where
  | DuplicateFunction (name : String)
  | UnknownFunction   (callee caller : String)
  | ArityMismatch     (callee : String) (expected got : Nat)
  | UnboundVar        (name fn : String)
  deriving Repr

-- array params in entry position: the runner layer defines the passing convention
inductive InitError where
  | NoSuchFunction     (name : String)
  | ArgCountMismatch   (expected got : Nat)
  | ArgTypeUnsupported (param : String)
  deriving Repr

-- constructor private: only validate can produce a ValidatedProgram
structure ValidatedProgram where
  private mk ::
  prog : CProgram
  funs : Std.HashMap String CFunc
  deriving Repr

-- coreNF: true iff program uses only core constructs
-- surface exprs rejected: assign, incdec, ternary, comma
-- surface stmts rejected: dowhile, for_, switch
private partial def coreNFExpr : CExpr → Bool
  | .intlit _    => true
  | .var _       => true
  | .binop _ l r => coreNFExpr l && coreNFExpr r
  | .unop _ e    => coreNFExpr e
  | .index b i   => coreNFExpr b && coreNFExpr i
  | .call _ args => args.all coreNFExpr
  | _            => false

private partial def coreNFStmt : CStmt → Bool
  | .decl _ _ init => init.all coreNFExpr
  | .assign _ l r  => coreNFExpr l && coreNFExpr r
  | .ite e thn els => coreNFExpr e && thn.all coreNFStmt &&
                      (els.getD []).all coreNFStmt
  | .whl e body    => coreNFExpr e && body.all coreNFStmt
  | .ret v         => v.all coreNFExpr
  | .brk           => true
  | .exprstmt e    => coreNFExpr e
  | _              => false

def coreNF (prog : CProgram) : Bool :=
  prog.functions.all fun f => f.body.all coreNFStmt

-- collect declared variable names anywhere in a statement (flow-insensitive)
private partial def collectDecls : CStmt → List String
  | .decl n _ _   => [n]
  | .ite _ thn els  => (thn ++ els.getD []).flatMap collectDecls
  | .whl _ body     => body.flatMap collectDecls
  | .dowhile _ body => body.flatMap collectDecls
  | .for_ ini _ _ body =>
    ini.elim [] collectDecls ++ body.flatMap collectDecls
  | .switch _ cases =>
    cases.flatMap (fun | .mk _ body => body.flatMap collectDecls)
  | _ => []

-- check variable references and calls in an expression
private partial def checkExpr (funs : Std.HashMap String CFunc)
    (scope : List String) (fn : String) : CExpr → Except ValidationError Unit
  | .intlit _ => .ok ()
  | .var n =>
    if scope.contains n then .ok () else .error (.UnboundVar n fn)
  | .binop _ l r =>
    checkExpr funs scope fn l *> checkExpr funs scope fn r
  | .unop _ e => checkExpr funs scope fn e
  | .incdec _ _ t => checkExpr funs scope fn t
  | .ternary c t f =>
    checkExpr funs scope fn c *>
    checkExpr funs scope fn t *>
    checkExpr funs scope fn f
  | .comma a b =>
    checkExpr funs scope fn a *> checkExpr funs scope fn b
  | .index b i =>
    checkExpr funs scope fn b *> checkExpr funs scope fn i
  | .call callee args =>
    match funs.get? callee with
    | .none => .error (.UnknownFunction callee fn)
    | .some cf =>
      if args.length ≠ cf.params.length then
        .error (.ArityMismatch callee cf.params.length args.length)
      else
        args.forM (checkExpr funs scope fn)
  | .assign _ l r =>
    checkExpr funs scope fn l *> checkExpr funs scope fn r

-- check variable references and calls in a statement
private partial def checkStmt (funs : Std.HashMap String CFunc)
    (scope : List String) (fn : String) : CStmt → Except ValidationError Unit
  | .decl _ _ init =>
    init.elim (.ok ()) (checkExpr funs scope fn)
  | .assign _ l r =>
    checkExpr funs scope fn l *> checkExpr funs scope fn r
  | .ite e thn els =>
    checkExpr funs scope fn e *>
    thn.forM (checkStmt funs scope fn) *>
    (els.getD []).forM (checkStmt funs scope fn)
  | .whl e body =>
    checkExpr funs scope fn e *> body.forM (checkStmt funs scope fn)
  | .dowhile e body =>
    checkExpr funs scope fn e *> body.forM (checkStmt funs scope fn)
  | .for_ ini con stp body =>
    ini.elim (.ok ()) (checkStmt funs scope fn) *>
    con.elim (.ok ()) (checkExpr funs scope fn) *>
    stp.elim (.ok ()) (checkStmt funs scope fn) *>
    body.forM (checkStmt funs scope fn)
  | .switch e cases =>
    checkExpr funs scope fn e *>
    cases.forM (fun | .mk _ body => body.forM (checkStmt funs scope fn))
  | .brk => .ok ()
  | .ret v => v.elim (.ok ()) (checkExpr funs scope fn)
  | .exprstmt e => checkExpr funs scope fn e

private def validateFunc (funs : Std.HashMap String CFunc)
    (f : CFunc) : Except ValidationError Unit :=
  let scope := f.params.map (·.name) ++ f.body.flatMap collectDecls
  f.body.forM (checkStmt funs scope f.name)

-- validate: resolution and well-formedness check; surface constructs allowed
def validate (prog : CProgram) : Except ValidationError ValidatedProgram := do
  let funs ← prog.functions.foldlM (fun m f =>
      if m.contains f.name then .error (.DuplicateFunction f.name)
      else .ok (m.insert f.name f))
    (∅ : Std.HashMap String CFunc)
  let _ ← prog.functions.mapM (validateFunc funs)
  return { prog, funs }

private def isArrayTy : CType → Bool
  | .array _ => true
  | _ => false

-- initConfig: build starting Config for a validated program's entry function
-- array-parameter entry points rejected; the runner layer defines array passing
def initConfig (vp : ValidatedProgram) (fn : String) (args : List Value)
    : Except InitError Config := do
  let f ← match vp.funs.get? fn with
    | .none   => .error (.NoSuchFunction fn)
    | .some f => .ok f
  if args.length ≠ f.params.length then
    .error (.ArgCountMismatch f.params.length args.length)
  if let .some p := f.params.find? (fun p => isArrayTy p.ty) then
    .error (.ArgTypeUnsupported p.name)
  let scalars := Std.HashMap.ofList ((f.params.map (·.name)).zip args)
  return { stmt := f.body, env := { scalars, arrays := ∅ }, calls := [] }
