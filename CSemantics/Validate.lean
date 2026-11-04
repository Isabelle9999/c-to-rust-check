import Std.Data.HashMap
import CSemantics.Ast
import CSemantics.Runtime
import CSemantics.Types

-- structured error types; never strings
inductive ValidationError where
  | DuplicateFunction (name : String)
  | UnknownFunction   (callee caller : String)
  | ArityMismatch     (callee : String) (expected got : Nat)
  | UnboundVar        (name fn : String)
  | Redeclaration     (name fn : String)
  | BreakOutsideLoop  (fn : String)
  | UnknownEnumConst  (name fn : String)
  | UnknownEnumType   (name fn : String)
  | AssignToConst     (name fn : String)
  -- fullPipeline's post-elaboration gate: a function the elaborator did not
  -- reduce to core form (checkCoreForm). A located rejection in place of a
  -- `step?` stuck state, for any future elaborator gap.
  | NotCoreForm       (fn : String)
  -- C11 6.5.16.1 (assignment), 6.7.9p11 (initialization), 6.5.2.2p7 (argument
  -- passing), 6.8.6.4p3 (return): the elaborated source's type must equal the
  -- destination's exactly. `site` names where: "assign", "init", "return", or
  -- "arg<i>:<callee>".
  | ConversionMismatch   (fn site : String) (want got : CType)
  -- typeOf itself failed, or resolved to a non-scalar, on an elaborated
  -- program where this should be unreachable: an elaborator-internal bug.
  | ConversionCheckFailed (fn site : String)
  -- C11 6.2.5p6: _Bool is unsigned; ⟨true, .bool_⟩ is not a valid C type.
  | SignedBool (fn : String)
  -- C11 6.7.2.2p2: an enumerator's value must fit in int.
  | EnumValueRange (name : String) (value : Int)
  deriving Repr

-- validation error paired with an optional source location
structure Located (α : Type) where
  loc : Option Loc
  err : α
  deriving Repr

-- argument to an entry function: a scalar, or an array for a pointer
-- parameter, passed as its first element's address
inductive Arg where
  | scalar (v : Value)
  | array  (vs : Array Value)

-- OutOfMemory: an array argument's block could not be placed
inductive InitError where
  | NoSuchFunction   (name : String)
  | ArgCountMismatch (expected got : Nat)
  | ArgTypeMismatch  (name : String)
  | OutOfMemory
  deriving Repr

-- constructor private: only validate can produce a ValidatedProgram
structure ValidatedProgram where
  private mk ::
  prog : CProgram
  funs : Std.HashMap String CFunc
  deriving Repr

-- an unseq entry for a call: f's call whose result is t, compared by the
-- runner's footprints (Run.lean), not evaluated
def callEntry : CExpr → Bool
  | .call _ [.var _] => true
  | _ => false

-- coreNF: true iff program uses only core constructs
-- surface exprs rejected: assign, incdec, ternary, comma
-- surface stmts rejected: dowhile, for_, switch
-- & applies to a variable or an array element (the elaborator turns &*e
-- into e)
def coreNFExpr : CExpr → Bool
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
  | .enumConst _   => false
  | .addrOf (.var _) => true
  | .addrOf (.index b i) => coreNFExpr b && coreNFExpr i
  | .addrOf _      => false
  | .deref e       => coreNFExpr e
  | .sizeofExpr _  => false
  | .member _ _ _  => false
  | .field p _ _ _ => coreNFExpr p
  | .quiet e       => coreNFExpr e
  | .unseq a b     =>
      (a.attach.all fun ⟨(g, _, lv), _⟩ => coreNFExpr g && (callEntry lv || coreNFExpr lv)) &&
      (b.attach.all fun ⟨(g, _, lv), _⟩ => coreNFExpr g && (callEntry lv || coreNFExpr lv))
termination_by e => sizeOf e
decreasing_by all_goals first
  | decreasing_tactic
  | (have := List.sizeOf_lt_of_mem ‹_ ∈ _›; simp only [Prod.mk.sizeOf_spec] at this; simp_wf; omega)

-- true iff e is a call whose every argument is a core expression
private def isCallWithCoreArgs : CExpr → Bool
  | .call _ args => args.attach.all (fun ⟨a, _⟩ => coreNFExpr a)
  | _            => false

-- inLoop: some enclosing whl catches a brk
def coreNFStmt (inLoop : Bool) : CStmt → Bool
  | .decl _ _ init => init.all (fun e => coreNFExpr e || isCallWithCoreArgs e)
  | .obj _ _ init  => init.all coreNFExpr
  -- a call result goes only into a variable
  | .assign "=" (.var _) r => coreNFExpr r || isCallWithCoreArgs r
  | .assign "=" (.index b i) r => coreNFExpr b && coreNFExpr i && coreNFExpr r
  | .assign "=" (.deref p) r => coreNFExpr p && coreNFExpr r
  | .assign _ _ _   => false
  | .ite e thn els =>
      coreNFExpr e &&
      thn.attach.all (fun ⟨s, _⟩ => coreNFStmt inLoop s) &&
      (match els with
       | .none    => true
       | .some ls => ls.attach.all (fun ⟨s, _⟩ => coreNFStmt inLoop s))
  | .whl e body    => coreNFExpr e && body.attach.all (fun ⟨s, _⟩ => coreNFStmt true s)
  | .ret v         => v.all coreNFExpr
  | .brk           => inLoop
  | .exprstmt e    => coreNFExpr e || isCallWithCoreArgs e
  | .dowhile _ _   => false
  | .for_ _ _ _ _  => false
  | .switch _ _    => false
  | .block body    => body.attach.all (fun ⟨s, _⟩ => coreNFStmt inLoop s)
  | .codeLoc _ s   => coreNFStmt inLoop s
termination_by s => sizeOf s

def coreNFFunc (f : CFunc) : Bool :=
  f.body.all (coreNFStmt false)

def coreNF (prog : CProgram) : Bool :=
  prog.functions.all coreNFFunc

-- checkCoreForm: the elaborated program must be entirely in core form; the
-- first function that isn't fails at its own f.loc (function-level errors
-- use f.loc, as Redeclaration does)
def checkCoreForm (prog : CProgram) : Except (Located ValidationError) Unit :=
  match prog.functions.find? (fun f => !coreNFFunc f) with
  | .none   => .ok ()
  | .some f => .error ⟨f.loc, .NotCoreForm f.name⟩

-- all names declared anywhere in a statement; flow-insensitive, no ordering
-- check. Same walk as Types.lean's declaredTypes, dropping each pair's type.
private def declaredNames (s : CStmt) : List String := (declaredTypes s).map (·.1)

-- names of const-typed scalars declared anywhere in a statement (flow-insensitive)
private def constDeclNames : CStmt → List String
  | .decl n (.scalar _ true) _ => [n]
  | .decl n (.enum _ true) _   => [n]
  | .decl n (.ptr _ true) _    => [n]
  | .ite _ thn els =>
      thn.attach.flatMap (fun ⟨s, _⟩ => constDeclNames s) ++
      (match els with
       | .none    => []
       | .some ls => ls.attach.flatMap (fun ⟨s, _⟩ => constDeclNames s))
  | .whl _ body     => body.attach.flatMap (fun ⟨s, _⟩ => constDeclNames s)
  | .dowhile _ body => body.attach.flatMap (fun ⟨s, _⟩ => constDeclNames s)
  | .for_ ini _ _ body =>
      (match ini with | .none => [] | .some s => constDeclNames s) ++
      body.attach.flatMap (fun ⟨s, _⟩ => constDeclNames s)
  | .switch _ cases =>
      cases.attach.flatMap (fun ⟨c, _⟩ =>
        match c with
        | .mk _ body => body.attach.flatMap (fun ⟨s, _⟩ => constDeclNames s))
  | .block body => body.attach.flatMap (fun ⟨s, _⟩ => constDeclNames s)
  | .codeLoc _ s => constDeclNames s
  | _ => []
termination_by s => sizeOf s
decreasing_by
  all_goals first
    | (have h1 := List.sizeOf_lt_of_mem ‹_ ∈ (_ : List CStmt)›
       have h2 := List.sizeOf_lt_of_mem ‹_ ∈ (_ : List CCase)›
       simp at h1 h2 ⊢; omega)
    | (have h := List.sizeOf_lt_of_mem ‹_ ∈ (_ : List CStmt)›; simp at h ⊢; omega)
    | (simp_wf; omega)

-- C11 6.2.5p6: _Bool is unsigned; reject a signed _Bool scalar wherever a
-- CType appears (decl, cast — both reach checkCType, which also reaches
-- array elements and pointees).
private def checkNotSignedBool (fn : String) (curLoc : Option Loc) (ty : CType) :
    Except (Located ValidationError) Unit :=
  match ty with
  | .scalar ⟨true, .bool_⟩ _ => .error ⟨curLoc, .SignedBool fn⟩
  | _                         => .ok ()

private def checkCType (enumTypes : List CEnumDef) (fn : String) (curLoc : Option Loc)
    (ty : CType) : Except (Located ValidationError) Unit :=
  checkNotSignedBool fn curLoc ty *>
  match ty with
  | .enum n _      =>
    if enumTypes.any (·.name == n) then .ok () else .error ⟨curLoc, .UnknownEnumType n fn⟩
  | .ptr pointee _ => checkCType enumTypes fn curLoc pointee
  | .array e _     => checkCType enumTypes fn curLoc e
  | _              => .ok ()

-- scope: the names declared so far in the blocks enclosing this expression
-- constVars: names of const-typed scalars (subset of scope)
-- curLoc: updated as we descend into codeLoc nodes
private def checkExpr (funs : Std.HashMap String CFunc)
    (scope : List String) (constVars : List String) (fn : String) (curLoc : Option Loc)
    (enumConsts : List String) (enumTypes : List CEnumDef) :
    CExpr → Except (Located ValidationError) Unit
  | .intlit _ _ _ => .ok ()
  | .var n =>
    if scope.contains n then .ok () else .error ⟨curLoc, .UnboundVar n fn⟩
  | .binop _ l r =>
    checkExpr funs scope constVars fn curLoc enumConsts enumTypes l *>
    checkExpr funs scope constVars fn curLoc enumConsts enumTypes r
  | .unop _ e => checkExpr funs scope constVars fn curLoc enumConsts enumTypes e
  | .incdec _ _ t =>
    (match t with
     | .var n =>
       if constVars.contains n then .error ⟨curLoc, .AssignToConst n fn⟩ else .ok ()
     | _ => .ok ()) *>
    checkExpr funs scope constVars fn curLoc enumConsts enumTypes t
  | .ternary c t f =>
    checkExpr funs scope constVars fn curLoc enumConsts enumTypes c *>
    checkExpr funs scope constVars fn curLoc enumConsts enumTypes t *>
    checkExpr funs scope constVars fn curLoc enumConsts enumTypes f
  | .comma a b =>
    checkExpr funs scope constVars fn curLoc enumConsts enumTypes a *>
    checkExpr funs scope constVars fn curLoc enumConsts enumTypes b
  | .index b i =>
    checkExpr funs scope constVars fn curLoc enumConsts enumTypes b *>
    checkExpr funs scope constVars fn curLoc enumConsts enumTypes i
  | .call callee args =>
    match funs.get? callee with
    | .none => .error ⟨curLoc, .UnknownFunction callee fn⟩
    | .some cf =>
      if args.length ≠ cf.params.length then
        .error ⟨curLoc, .ArityMismatch callee cf.params.length args.length⟩
      else args.attach.forM
        (fun ⟨a, _⟩ => checkExpr funs scope constVars fn curLoc enumConsts enumTypes a)
  | .assign _ l r =>
    (match l with
     | .var n =>
       if constVars.contains n then .error ⟨curLoc, .AssignToConst n fn⟩ else .ok ()
     | _ => .ok ()) *>
    checkExpr funs scope constVars fn curLoc enumConsts enumTypes l *>
    checkExpr funs scope constVars fn curLoc enumConsts enumTypes r
  | .cast ty e =>
    checkCType enumTypes fn curLoc ty *>
    checkExpr funs scope constVars fn curLoc enumConsts enumTypes e
  | .enumConst n =>
    if enumConsts.contains n then .ok () else .error ⟨curLoc, .UnknownEnumConst n fn⟩
  | .addrOf e => checkExpr funs scope constVars fn curLoc enumConsts enumTypes e
  | .deref e  => checkExpr funs scope constVars fn curLoc enumConsts enumTypes e
  | .sizeofExpr e => checkExpr funs scope constVars fn curLoc enumConsts enumTypes e
  | .member e _ _ => checkExpr funs scope constVars fn curLoc enumConsts enumTypes e
  | .field p _ _ _ => checkExpr funs scope constVars fn curLoc enumConsts enumTypes p
  | .quiet e => checkExpr funs scope constVars fn curLoc enumConsts enumTypes e
  | .unseq a b =>
    -- a call entry is not evaluated: it names a call by its result
    -- variable, which may be declared in a branch
    a.attach.forM (fun ⟨(g, _, lv), _⟩ =>
      checkExpr funs scope constVars fn curLoc enumConsts enumTypes g *>
      if callEntry lv then .ok () else checkExpr funs scope constVars fn curLoc enumConsts enumTypes lv) *>
    b.attach.forM (fun ⟨(g, _, lv), _⟩ =>
      checkExpr funs scope constVars fn curLoc enumConsts enumTypes g *>
      if callEntry lv then .ok () else checkExpr funs scope constVars fn curLoc enumConsts enumTypes lv)
termination_by e => sizeOf e
decreasing_by all_goals first
  | decreasing_tactic
  | (have := List.sizeOf_lt_of_mem ‹_ ∈ _›; simp only [Prod.mk.sizeOf_spec] at this; simp_wf; omega)

-- curLoc: updated on entry to each codeLoc node
-- scope: the names visible here; returns the names visible after s, so a
-- declaration is visible from its declarator to the end of its block (C11
-- 6.2.1p4, p7). A switch body is one block, so its cases share one scope.
private def checkStmt (funs : Std.HashMap String CFunc)
    (scope : List String) (constVars : List String) (fn : String) (curLoc : Option Loc)
    (enumConsts : List String) (enumTypes : List CEnumDef) :
    CStmt → Except (Located ValidationError) (List String)
  | .decl n ty init | .obj n ty init =>
    checkCType enumTypes fn curLoc ty *>
    init.elim (.ok ()) (checkExpr funs (n :: scope) constVars fn curLoc enumConsts enumTypes) *>
    .ok (n :: scope)
  | .assign _ l r =>
    (match l with
     | .var n =>
       if constVars.contains n then .error ⟨curLoc, .AssignToConst n fn⟩ else .ok ()
     | _ => .ok ()) *>
    checkExpr funs scope constVars fn curLoc enumConsts enumTypes l *>
    checkExpr funs scope constVars fn curLoc enumConsts enumTypes r *> .ok scope
  | .ite e thn els =>
    checkExpr funs scope constVars fn curLoc enumConsts enumTypes e *>
    thn.attach.foldlM (fun sc ⟨s, _⟩ => checkStmt funs sc constVars fn curLoc enumConsts enumTypes s) scope *>
    (match els with
     | .none    => .ok scope
     | .some ls => ls.attach.foldlM (fun sc ⟨s, _⟩ => checkStmt funs sc constVars fn curLoc enumConsts enumTypes s) scope) *>
    .ok scope
  | .whl e body =>
    checkExpr funs scope constVars fn curLoc enumConsts enumTypes e *>
    body.attach.foldlM (fun sc ⟨s, _⟩ => checkStmt funs sc constVars fn curLoc enumConsts enumTypes s) scope *> .ok scope
  | .dowhile e body =>
    body.attach.foldlM (fun sc ⟨s, _⟩ => checkStmt funs sc constVars fn curLoc enumConsts enumTypes s) scope *>
    checkExpr funs scope constVars fn curLoc enumConsts enumTypes e *> .ok scope
  | .for_ (.some ini) con (.some stp) body => do
    let sc ← checkStmt funs scope constVars fn curLoc enumConsts enumTypes ini
    con.elim (.ok ()) (checkExpr funs sc constVars fn curLoc enumConsts enumTypes)
    let _ ← checkStmt funs sc constVars fn curLoc enumConsts enumTypes stp
    let _ ← body.attach.foldlM (fun sc ⟨s, _⟩ => checkStmt funs sc constVars fn curLoc enumConsts enumTypes s) sc
    .ok scope
  | .for_ (.some ini) con .none body => do
    let sc ← checkStmt funs scope constVars fn curLoc enumConsts enumTypes ini
    con.elim (.ok ()) (checkExpr funs sc constVars fn curLoc enumConsts enumTypes)
    let _ ← body.attach.foldlM (fun sc ⟨s, _⟩ => checkStmt funs sc constVars fn curLoc enumConsts enumTypes s) sc
    .ok scope
  | .for_ .none con (.some stp) body =>
    con.elim (.ok ()) (checkExpr funs scope constVars fn curLoc enumConsts enumTypes) *>
    checkStmt funs scope constVars fn curLoc enumConsts enumTypes stp *>
    body.attach.foldlM (fun sc ⟨s, _⟩ => checkStmt funs sc constVars fn curLoc enumConsts enumTypes s) scope *> .ok scope
  | .for_ .none con .none body =>
    con.elim (.ok ()) (checkExpr funs scope constVars fn curLoc enumConsts enumTypes) *>
    body.attach.foldlM (fun sc ⟨s, _⟩ => checkStmt funs sc constVars fn curLoc enumConsts enumTypes s) scope *> .ok scope
  | .switch e cases =>
    checkExpr funs scope constVars fn curLoc enumConsts enumTypes e *>
    cases.attach.foldlM (fun sc ⟨c, _⟩ =>
      match c with
      | .mk _ body => body.attach.foldlM
          (fun sc ⟨s, _⟩ => checkStmt funs sc constVars fn curLoc enumConsts enumTypes s) sc) scope *>
    .ok scope
  | .brk => .ok scope
  | .ret v => v.elim (.ok ()) (checkExpr funs scope constVars fn curLoc enumConsts enumTypes) *> .ok scope
  | .exprstmt e => checkExpr funs scope constVars fn curLoc enumConsts enumTypes e *> .ok scope
  | .block body =>
    body.attach.foldlM (fun sc ⟨s, _⟩ => checkStmt funs sc constVars fn curLoc enumConsts enumTypes s) scope *> .ok scope
  | .codeLoc l s => checkStmt funs scope constVars fn (some l) enumConsts enumTypes s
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
  | .decl _ _ _ | .obj _ _ _ | .ret _ | .exprstmt _ | .assign _ _ _ => .ok ()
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
  | .block body =>
    body.attach.forM (fun ⟨s, _⟩ => checkBreaks fn inLoop curLoc s)
  | .codeLoc l s => checkBreaks fn inLoop (some l) s
termination_by s => sizeOf s
decreasing_by
  all_goals first
    | (have h1 := List.sizeOf_lt_of_mem ‹_ ∈ (_ : List CStmt)›
       have h2 := List.sizeOf_lt_of_mem ‹_ ∈ (_ : List CCase)›
       simp at h1 h2 ⊢; omega)
    | (have h := List.sizeOf_lt_of_mem ‹_ ∈ (_ : List CStmt)›; simp at h ⊢; omega)
    | (simp_wf; omega)

-- checkConvExpr: e's static type (via Types.typeOf) must equal `want`
-- exactly: for a pointer, pointee-exact (the pointer's own const, like a
-- scalar's, is irrelevant to representation); otherwise IntType-exact (so
-- const differences, which carry no representation change, are ignored)
private def checkConvExpr (ctx : TyCtx) (enumConsts : List String) (enumTypes : List CEnumDef)
    (fn site : String) (curLoc : Option Loc) (want : CType) (e : CExpr) :
    Except (Located ValidationError) Unit :=
  match typeOf ctx enumConsts enumTypes e with
  | .error _  => .error ⟨curLoc, .ConversionCheckFailed fn site⟩
  | .ok got   =>
    match want, decay got with
    | .struct _ _ _ _, _ | _, .struct _ _ _ _ =>
      if stripTopConst want == stripTopConst got then .ok ()
      else .error ⟨curLoc, .ConversionMismatch fn site want got⟩
    | .ptr wp _, .ptr gp _ =>
      if wp == gp then .ok () else .error ⟨curLoc, .ConversionMismatch fn site want got⟩
    | .ptr _ _, _ | _, .ptr _ _ =>
      .error ⟨curLoc, .ConversionMismatch fn site want got⟩
    | _, _ =>
      match resolveIntType enumTypes want, resolveIntType enumTypes got with
      | .ok w, .ok g => if w == g then .ok () else .error ⟨curLoc, .ConversionMismatch fn site want got⟩
      | _, _         => .error ⟨curLoc, .ConversionCheckFailed fn site⟩

-- checkConvArgsAt: args[i]'s type must equal params[i]'s type exactly
private def checkConvArgsAt (ctx : TyCtx) (enumConsts : List String) (enumTypes : List CEnumDef)
    (fn : String) (curLoc : Option Loc) (callee : String) :
    List Param → List CExpr → Nat → Except (Located ValidationError) Unit
  | [], [], _ => .ok ()
  | p :: ps, a :: as', i =>
    checkConvExpr ctx enumConsts enumTypes fn s!"arg{i}:{callee}" curLoc p.ty a *>
    checkConvArgsAt ctx enumConsts enumTypes fn curLoc callee ps as' (i + 1)
  | _, _, _ => .ok ()

-- checkConvCall: look up callee, then check every argument against its parameter
private def checkConvCall (funs : Std.HashMap String CFunc) (ctx : TyCtx)
    (enumConsts : List String) (enumTypes : List CEnumDef) (fn : String) (curLoc : Option Loc)
    (callee : String) (args : List CExpr) : Except (Located ValidationError) Unit :=
  match funs.get? callee with
  | .none    => .ok ()  -- unknown-function already reported by validate
  | .some cf => checkConvArgsAt ctx enumConsts enumTypes fn curLoc callee cf.params args 0

-- checkConvSite: e's type must equal destTy exactly (assign / init / return);
-- when e is itself a call, also check its arguments
private def checkConvSite (funs : Std.HashMap String CFunc) (ctx : TyCtx)
    (enumConsts : List String) (enumTypes : List CEnumDef) (fn site : String) (curLoc : Option Loc)
    (destTy : CType) (e : CExpr) : Except (Located ValidationError) Unit :=
  (match destTy with
   | .array _ _ => .ok ()
   | _          => checkConvExpr ctx enumConsts enumTypes fn site curLoc destTy e) *>
  (match e with
   | .call callee args => checkConvCall funs ctx enumConsts enumTypes fn curLoc callee args
   | _                  => .ok ())

-- checkConvStmt: walks an elaborated (core-form) function body, checking the
-- four conversion sites: decl-init, assign, return, and call arguments.
-- curLoc: updated on entry to each codeLoc node, matching checkStmt.
private def checkConvStmt (funs : Std.HashMap String CFunc) (ctx : TyCtx)
    (enumConsts : List String) (enumTypes : List CEnumDef) (fn : String) (retTy : CType) (curLoc : Option Loc) :
    CStmt → Except (Located ValidationError) Unit
  | .decl _ ty (.some e) | .obj _ ty (.some e) => checkConvSite funs ctx enumConsts enumTypes fn "init" curLoc ty e
  | .decl _ _ .none | .obj _ _ .none => .ok ()
  | .assign _ lhs rhs =>
    (match typeOf ctx enumConsts enumTypes lhs with
     | .error _  => .error ⟨curLoc, .ConversionCheckFailed fn "assign"⟩
     | .ok lhsTy => checkConvSite funs ctx enumConsts enumTypes fn "assign" curLoc lhsTy rhs)
  | .ite _ thn els =>
    thn.attach.forM (fun ⟨s, _⟩ => checkConvStmt funs ctx enumConsts enumTypes fn retTy curLoc s) *>
    (match els with
     | .none    => .ok ()
     | .some ls => ls.attach.forM (fun ⟨s, _⟩ => checkConvStmt funs ctx enumConsts enumTypes fn retTy curLoc s))
  | .whl _ body     => body.attach.forM (fun ⟨s, _⟩ => checkConvStmt funs ctx enumConsts enumTypes fn retTy curLoc s)
  | .dowhile _ body => body.attach.forM (fun ⟨s, _⟩ => checkConvStmt funs ctx enumConsts enumTypes fn retTy curLoc s)
  | .for_ ini _ stp body =>
    (match ini with | .none => .ok () | .some s => checkConvStmt funs ctx enumConsts enumTypes fn retTy curLoc s) *>
    (match stp with | .none => .ok () | .some s => checkConvStmt funs ctx enumConsts enumTypes fn retTy curLoc s) *>
    body.attach.forM (fun ⟨s, _⟩ => checkConvStmt funs ctx enumConsts enumTypes fn retTy curLoc s)
  | .switch _ cases =>
    cases.attach.forM (fun ⟨c, _⟩ => match c with
      | .mk _ body => body.attach.forM (fun ⟨s, _⟩ => checkConvStmt funs ctx enumConsts enumTypes fn retTy curLoc s))
  | .brk           => .ok ()
  | .ret (.some e) => checkConvSite funs ctx enumConsts enumTypes fn "return" curLoc retTy e
  | .ret .none     => .ok ()
  | .exprstmt (.call callee args) => checkConvCall funs ctx enumConsts enumTypes fn curLoc callee args
  | .exprstmt _                   => .ok ()
  | .block body => body.attach.forM (fun ⟨s, _⟩ => checkConvStmt funs ctx enumConsts enumTypes fn retTy curLoc s)
  | .codeLoc l s => checkConvStmt funs ctx enumConsts enumTypes fn retTy (some l) s
termination_by s => sizeOf s
decreasing_by
  all_goals first
    | (have h1 := List.sizeOf_lt_of_mem ‹_ ∈ (_ : List CStmt)›
       have h2 := List.sizeOf_lt_of_mem ‹_ ∈ (_ : List CCase)›
       simp at h1 h2 ⊢; omega)
    | (have h := List.sizeOf_lt_of_mem ‹_ ∈ (_ : List CStmt)›; simp at h ⊢; omega)
    | (simp_wf; omega)

-- checkConversions: C11 6.5.16.1 / 6.7.9p11 / 6.5.2.2p7 / 6.8.6.4p3 — the
-- elaborator inserts a `.cast` at every assignment, initialization, argument,
-- and return whose source's static type differs from the destination; this
-- checks the result, so an elaborator bug that omits one is rejected instead
-- of silently computing with a mismatched type. Call only on an elaborated
-- (core-form) program: `prog` here is the elaborated program's own AST (not a
-- ValidatedProgram), mirroring Run.lean's typeCheckProg, which is run on the
-- surface program the same way.
def checkConversions (funs : Std.HashMap String CFunc)
    (enumConsts : List String) (enumTypes : List CEnumDef) (prog : CProgram) :
    Except (Located ValidationError) Unit :=
  prog.functions.forM fun f =>
    let varTypes := f.params.map (fun p => (p.name, p.ty)) ++ f.body.flatMap declaredTypes
    let ctx : TyCtx := { vars := varTypes, funcs := funs.toList }
    f.body.forM (checkConvStmt funs ctx enumConsts enumTypes f.name f.ret .none)

-- Redeclaration over params + all decls; each use checked against the names in scope
-- function-level errors (Redeclaration) use f.loc; statement errors use curLoc
private def validateFunc (funs : Std.HashMap String CFunc)
    (enumConsts : List String) (enumTypes : List CEnumDef)
    (f : CFunc) : Except (Located ValidationError) Unit :=
  let paramNames  := f.params.map (·.name)
  let bodyDecls   := f.body.flatMap declaredNames
  let allNames    := paramNames ++ bodyDecls
  let constParams := f.params.filter (fun p => match p.ty with | .scalar _ true | .enum _ true | .ptr _ true => true | _ => false) |>.map (·.name)
  let constBody   := f.body.flatMap constDeclNames
  let constVars   := constParams ++ constBody
  match allNames.find? (fun n => (allNames.filter (· == n)).length > 1) with
  | .some dup => .error ⟨f.loc, .Redeclaration dup f.name⟩
  | .none     =>
    -- checkCType (decl/cast sites) already rejects a signed _Bool; params
    -- and the return type carry no decl/cast node of their own, so they're
    -- checked directly here (narrower than checkCType: no enum-tag check,
    -- since params/return were never checked for that and this isn't the
    -- place to start)
    f.params.forM (fun p => checkNotSignedBool f.name f.loc p.ty) *>
    checkNotSignedBool f.name f.loc f.ret *>
    f.body.forM (checkBreaks f.name false .none) *>
    f.body.foldlM (fun sc s => checkStmt funs sc constVars f.name .none enumConsts enumTypes s) paramNames *>
    .ok ()

-- validate: resolution and well-formedness check; surface constructs allowed
def validate (prog : CProgram) : Except (Located ValidationError) ValidatedProgram := do
  let funs ← prog.functions.foldlM (fun m f =>
      if m.contains f.name then .error ⟨.none, .DuplicateFunction f.name⟩
      else .ok (m.insert f.name f))
    (∅ : Std.HashMap String CFunc)
  let enumConsts := prog.enums.flatMap (fun e => e.members.map (·.1))
  let enumTypes  := prog.enums
  -- C11 6.7.2.2p2: every enumerator's value must fit in int
  prog.enums.forM (fun e => e.members.forM (fun (name, value) =>
    if value < IntType.minVal x86_64 ⟨true, .int_⟩ || value > IntType.maxVal x86_64 ⟨true, .int_⟩
    then .error ⟨.none, .EnumValueRange name value⟩
    else .ok ()))
  let _ ← prog.functions.mapM (validateFunc funs enumConsts enumTypes)
  return { prog, funs }

-- an array argument: a block holding its elements, each converted to the
-- element type it, and its first element's address
private def placeArray (m : Mem) (it : IntType) (vs : Array Value) : Option (Mem × Ptr) := do
  let sz := (Chunk.int it).size
  let (m, b) ← alloc m (vs.size * sz) sz
  let p := objPtr m b
  let m ← vs.toList.zipIdx.foldlM (fun m (v, i) =>
    (store m ⟨p.addr + i * sz, p.prov⟩ (.int it (convert x86_64 it v).toIntVal)).toOption) m
  return (m, p)

-- initConfig: build starting Config for a validated program's entry function;
-- a scalar Arg binds its parameter, and an array Arg is placed in memory
-- for a pointer-to-integer parameter (C11 6.7.6.3p7); detect selects
-- detection mode (ADR 0017)
def initConfig (vp : ValidatedProgram) (fn : String) (args : List Arg) (detect : Bool := false)
    : Except InitError Config := do
  let f ← match vp.funs.get? fn with
    | .none   => .error (.NoSuchFunction fn)
    | .some f => .ok f
  if args.length ≠ f.params.length then
    .error (.ArgCountMismatch f.params.length args.length)
  let (scalars, mem) ← (f.params.zip args).foldlM
    (fun (sc, m) (p, arg) =>
      match p.ty, arg with
      | .ptr pt@(.scalar it _) _, .array vs =>
          match placeArray m it vs with
          | some (m, q) => .ok (sc.insert p.name (.some (.ptr pt q)), m)
          | none        => .error .OutOfMemory
      | _, .scalar v => .ok (sc.insert p.name (.some v), m)
      | _, .array _  => .error (.ArgTypeMismatch p.name))
    ((∅ : Std.HashMap String (Option Value)), Mem.empty)
  return { cont := .seq f.body .stop, env := { scalars, detect }, calls := [], funcs := vp.funs, mem }
