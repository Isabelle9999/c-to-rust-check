import Std.Data.HashMap
import CSemantics.Ast
import CSemantics.Runtime

-- structured error types; never strings
inductive ValidationError where
  | DuplicateFunction (name : String)
  | UnknownFunction   (callee caller : String)
  | ArityMismatch     (callee : String) (expected got : Nat)
  | UnboundVar        (name fn : String)
  | Redeclaration     (name fn : String)
  | BreakOutsideLoop  (fn : String)
  | DuplicateArrayArg (fn arrayVar : String)
  deriving Repr

-- validation error paired with an optional source location
structure Located (α : Type) where
  loc : Option Loc
  err : α
  deriving Repr

-- argument to an entry function: scalar or array
inductive Arg where
  | scalar (v : Value)
  | array  (vs : Array Value)

-- array params in entry position: the runner layer defines the passing convention
inductive InitError where
  | NoSuchFunction   (name : String)
  | ArgCountMismatch (expected got : Nat)
  | ArgTypeMismatch  (name : String)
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
private def coreNFExpr : CExpr → Bool
  | .intlit _ _ _ => true
  | .var _        => true
  | .binop _ l r  => coreNFExpr l && coreNFExpr r
  | .unop _ e     => coreNFExpr e
  | .index b i    => coreNFExpr b && coreNFExpr i
  | .cast _ e     => coreNFExpr e
  | .call _ _      => false
  | .assign _ _ _  => false
  | .incdec _ _ _  => false
  | .ternary _ _ _ => false
  | .comma _ _     => false
termination_by e => sizeOf e

-- true iff e is a call whose every argument is a core expression
private def isCallWithCoreArgs : CExpr → Bool
  | .call _ args => args.attach.all (fun ⟨a, _⟩ => coreNFExpr a)
  | _            => false

private def coreNFStmt : CStmt → Bool
  | .decl _ _ init => init.all (fun e => coreNFExpr e || isCallWithCoreArgs e)
  | .assign "=" l r => coreNFExpr l && (coreNFExpr r || isCallWithCoreArgs r)
  | .assign _ _ _   => false
  | .ite e thn els =>
      coreNFExpr e &&
      thn.attach.all (fun ⟨s, _⟩ => coreNFStmt s) &&
      (match els with
       | .none    => true
       | .some ls => ls.attach.all (fun ⟨s, _⟩ => coreNFStmt s))
  | .whl e body    => coreNFExpr e && body.attach.all (fun ⟨s, _⟩ => coreNFStmt s)
  | .ret v         => v.all coreNFExpr
  | .brk           => true
  | .exprstmt e    => coreNFExpr e || isCallWithCoreArgs e
  | .dowhile _ _   => false
  | .for_ _ _ _ _  => false
  | .switch _ _    => false
  | .codeLoc _ s   => coreNFStmt s
termination_by s => sizeOf s

def coreNF (prog : CProgram) : Bool :=
  prog.functions.all fun f => f.body.all coreNFStmt

-- all names declared anywhere in a statement; flow-insensitive, no ordering check
private def declaredNames : CStmt → List String
  | .decl n _ _   => [n]
  | .ite _ thn els =>
      thn.attach.flatMap (fun ⟨s, _⟩ => declaredNames s) ++
      (match els with
       | .none    => []
       | .some ls => ls.attach.flatMap (fun ⟨s, _⟩ => declaredNames s))
  | .whl _ body     => body.attach.flatMap (fun ⟨s, _⟩ => declaredNames s)
  | .dowhile _ body => body.attach.flatMap (fun ⟨s, _⟩ => declaredNames s)
  | .for_ ini _ _ body =>
      (match ini with | .none => [] | .some s => declaredNames s) ++
      body.attach.flatMap (fun ⟨s, _⟩ => declaredNames s)
  | .switch _ cases =>
      cases.attach.flatMap (fun ⟨c, _⟩ =>
        match c with
        | .mk _ body => body.attach.flatMap (fun ⟨s, _⟩ => declaredNames s))
  | .codeLoc _ s => declaredNames s
  | _ => []
termination_by s => sizeOf s
decreasing_by
  -- switch inner goal has BOTH s ∈ body (List CStmt) and CCase.mk _ body ∈ cases
  -- (List CCase); type-annotating the list lets ‹_ ∈ (_ : T)› pick the right one
  all_goals first
    | (have h1 := List.sizeOf_lt_of_mem ‹_ ∈ (_ : List CStmt)›
       have h2 := List.sizeOf_lt_of_mem ‹_ ∈ (_ : List CCase)›
       simp at h1 h2 ⊢; omega)
    | (have h := List.sizeOf_lt_of_mem ‹_ ∈ (_ : List CStmt)›; simp at h ⊢; omega)
    | (simp_wf; omega)

-- scope: params plus all names declared anywhere in the function (flow-insensitive)
-- curLoc: updated as we descend into codeLoc nodes
private def checkExpr (funs : Std.HashMap String CFunc)
    (scope : List String) (fn : String) (curLoc : Option Loc) :
    CExpr → Except (Located ValidationError) Unit
  | .intlit _ _ _ => .ok ()
  | .var n =>
    if scope.contains n then .ok () else .error ⟨curLoc, .UnboundVar n fn⟩
  | .binop _ l r =>
    checkExpr funs scope fn curLoc l *> checkExpr funs scope fn curLoc r
  | .unop _ e => checkExpr funs scope fn curLoc e
  | .incdec _ _ t => checkExpr funs scope fn curLoc t
  | .ternary c t f =>
    checkExpr funs scope fn curLoc c *>
    checkExpr funs scope fn curLoc t *>
    checkExpr funs scope fn curLoc f
  | .comma a b =>
    checkExpr funs scope fn curLoc a *> checkExpr funs scope fn curLoc b
  | .index b i =>
    checkExpr funs scope fn curLoc b *> checkExpr funs scope fn curLoc i
  | .call callee args =>
    match funs.get? callee with
    | .none => .error ⟨curLoc, .UnknownFunction callee fn⟩
    | .some cf =>
      if args.length ≠ cf.params.length then
        .error ⟨curLoc, .ArityMismatch callee cf.params.length args.length⟩
      else
        let arrayArgs := (cf.params.zip args).filterMap fun (p, e) =>
          match p.ty, e with
          | .array _, .var a => some a
          | _, _ => none
        match arrayArgs.find? (fun a => (arrayArgs.filter (· == a)).length > 1) with
        | .some dup => .error ⟨curLoc, .DuplicateArrayArg fn dup⟩
        | .none     => args.attach.forM (fun ⟨a, _⟩ => checkExpr funs scope fn curLoc a)
  | .assign _ l r =>
    checkExpr funs scope fn curLoc l *> checkExpr funs scope fn curLoc r
  | .cast _ e => checkExpr funs scope fn curLoc e
termination_by e => sizeOf e

-- curLoc: updated on entry to each codeLoc node
private def checkStmt (funs : Std.HashMap String CFunc)
    (scope : List String) (fn : String) (curLoc : Option Loc) :
    CStmt → Except (Located ValidationError) Unit
  | .decl _ _ init =>
    init.elim (.ok ()) (checkExpr funs scope fn curLoc)
  | .assign _ l r =>
    checkExpr funs scope fn curLoc l *> checkExpr funs scope fn curLoc r
  | .ite e thn els =>
    checkExpr funs scope fn curLoc e *>
    thn.attach.forM (fun ⟨s, _⟩ => checkStmt funs scope fn curLoc s) *>
    (match els with
     | .none    => .ok ()
     | .some ls => ls.attach.forM (fun ⟨s, _⟩ => checkStmt funs scope fn curLoc s))
  | .whl e body =>
    checkExpr funs scope fn curLoc e *>
    body.attach.forM (fun ⟨s, _⟩ => checkStmt funs scope fn curLoc s)
  | .dowhile e body =>
    checkExpr funs scope fn curLoc e *>
    body.attach.forM (fun ⟨s, _⟩ => checkStmt funs scope fn curLoc s)
  | .for_ ini con stp body =>
    (match ini with | .none => .ok () | .some s => checkStmt funs scope fn curLoc s) *>
    con.elim (.ok ()) (checkExpr funs scope fn curLoc) *>
    (match stp with | .none => .ok () | .some s => checkStmt funs scope fn curLoc s) *>
    body.attach.forM (fun ⟨s, _⟩ => checkStmt funs scope fn curLoc s)
  | .switch e cases =>
    checkExpr funs scope fn curLoc e *>
    cases.attach.forM (fun ⟨c, _⟩ =>
      match c with
      | .mk _ body => body.attach.forM (fun ⟨s, _⟩ => checkStmt funs scope fn curLoc s))
  | .brk => .ok ()
  | .ret v => v.elim (.ok ()) (checkExpr funs scope fn curLoc)
  | .exprstmt e => checkExpr funs scope fn curLoc e
  | .codeLoc l s => checkStmt funs scope fn (some l) s
termination_by s => sizeOf s
decreasing_by
  -- switch inner goal has BOTH s ∈ body (List CStmt) and CCase.mk _ body ∈ cases
  -- (List CCase); type-annotating the list lets ‹_ ∈ (_ : T)› pick the right one
  all_goals first
    | (have h1 := List.sizeOf_lt_of_mem ‹_ ∈ (_ : List CStmt)›
       have h2 := List.sizeOf_lt_of_mem ‹_ ∈ (_ : List CCase)›
       simp at h1 h2 ⊢; omega)
    | (have h := List.sizeOf_lt_of_mem ‹_ ∈ (_ : List CStmt)›; simp at h ⊢; omega)
    | (simp_wf; omega)

-- brk is valid only when nested (at any depth of ite) inside whl/dowhile/for_/switch
-- after elaboration all remaining brk are inside whl bodies (switch breaks stripped)
-- curLoc: updated on entry to each codeLoc node
private def checkBreaks (fn : String) (inLoop : Bool) (curLoc : Option Loc) :
    CStmt → Except (Located ValidationError) Unit
  | .brk =>
    if inLoop then .ok () else .error ⟨curLoc, .BreakOutsideLoop fn⟩
  | .decl _ _ _ | .ret _ | .exprstmt _ | .assign _ _ _ => .ok ()
  | .ite _ thn els =>
    thn.attach.forM (fun ⟨s, _⟩ => checkBreaks fn inLoop curLoc s) *>
    (match els with
     | .none    => .ok ()
     | .some ls => ls.attach.forM (fun ⟨s, _⟩ => checkBreaks fn inLoop curLoc s))
  | .whl _ body =>
    body.attach.forM (fun ⟨s, _⟩ => checkBreaks fn true curLoc s)
  | .dowhile _ body =>
    body.attach.forM (fun ⟨s, _⟩ => checkBreaks fn true curLoc s)
  | .for_ _ _ _ body =>
    body.attach.forM (fun ⟨s, _⟩ => checkBreaks fn true curLoc s)
  | .switch _ cases =>
    cases.attach.forM (fun ⟨c, _⟩ =>
      match c with
      | .mk _ body => body.attach.forM (fun ⟨s, _⟩ => checkBreaks fn true curLoc s))
  | .codeLoc l s => checkBreaks fn inLoop (some l) s
termination_by s => sizeOf s
decreasing_by
  all_goals first
    | (have h1 := List.sizeOf_lt_of_mem ‹_ ∈ (_ : List CStmt)›
       have h2 := List.sizeOf_lt_of_mem ‹_ ∈ (_ : List CCase)›
       simp at h1 h2 ⊢; omega)
    | (have h := List.sizeOf_lt_of_mem ‹_ ∈ (_ : List CStmt)›; simp at h ⊢; omega)
    | (simp_wf; omega)

-- flow-insensitive name check: scope is params + all decls; ordering not enforced
-- function-level errors (Redeclaration) use f.loc; statement errors use curLoc
private def validateFunc (funs : Std.HashMap String CFunc)
    (f : CFunc) : Except (Located ValidationError) Unit :=
  let paramNames := f.params.map (·.name)
  let bodyDecls  := f.body.flatMap declaredNames
  let allNames   := paramNames ++ bodyDecls
  match allNames.find? (fun n => (allNames.filter (· == n)).length > 1) with
  | .some dup => .error ⟨f.loc, .Redeclaration dup f.name⟩
  | .none     =>
    f.body.forM (checkBreaks f.name false .none) *>
    f.body.forM (checkStmt funs allNames f.name .none)

-- validate: resolution and well-formedness check; surface constructs allowed
def validate (prog : CProgram) : Except (Located ValidationError) ValidatedProgram := do
  let funs ← prog.functions.foldlM (fun m f =>
      if m.contains f.name then .error ⟨.none, .DuplicateFunction f.name⟩
      else .ok (m.insert f.name f))
    (∅ : Std.HashMap String CFunc)
  let _ ← prog.functions.mapM (validateFunc funs)
  return { prog, funs }

-- initConfig: build starting Config for a validated program's entry function
-- each Arg must match its corresponding Param type (scalar↔scalar, array↔array)
def initConfig (vp : ValidatedProgram) (fn : String) (args : List Arg)
    : Except InitError Config := do
  let f ← match vp.funs.get? fn with
    | .none   => .error (.NoSuchFunction fn)
    | .some f => .ok f
  if args.length ≠ f.params.length then
    .error (.ArgCountMismatch f.params.length args.length)
  let (scalars, arrays) ← (f.params.zip args).foldlM
    (fun (sc, ar) (p, arg) =>
      match p.ty, arg with
      | .array _, .array vs => .ok (sc, ar.insert p.name vs)
      | .array _, .scalar _ => .error (.ArgTypeMismatch p.name)
      | _,        .scalar v => .ok (sc.insert p.name (.some v), ar)
      | _,        .array _  => .error (.ArgTypeMismatch p.name))
    ((∅ : Std.HashMap String (Option Value)), (∅ : Std.HashMap String (Array Value)))
  return { cont := .seq f.body .stop, env := { scalars, arrays }, calls := [], funcs := vp.funs }
