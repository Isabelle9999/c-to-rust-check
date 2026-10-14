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
  | DuplicateArrayArg (fn arrayVar : String)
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
-- pointers are not executable yet: addrOf, deref, and a cast to a pointer
-- type are excluded from core form (lifted once the memory model runs)
def coreNFExpr : CExpr → Bool
  | .intlit _ _ _ => true
  | .var _        => true
  | .binop _ l r  => coreNFExpr l && coreNFExpr r
  | .unop _ e     => coreNFExpr e
  | .index b i    => coreNFExpr b && coreNFExpr i
  | .cast ty e    => (match ty with | .ptr _ _ => false | _ => true) && coreNFExpr e
  | .call _ _      => false
  | .assign _ _ _  => false
  | .incdec _ _ _  => false
  | .ternary _ _ _ => false
  | .comma _ _     => false
  | .enumConst _   => false
  | .addrOf _      => false
  | .deref _       => false
termination_by e => sizeOf e

-- true iff e is a call whose every argument is a core expression
private def isCallWithCoreArgs : CExpr → Bool
  | .call _ args => args.attach.all (fun ⟨a, _⟩ => coreNFExpr a)
  | _            => false

-- inLoop: some enclosing whl catches a brk
def coreNFStmt (inLoop : Bool) : CStmt → Bool
  -- a pointer-typed declaration is not core form yet (pointers aren't executable)
  | .decl _ (.ptr _ _) _ => false
  | .decl _ _ init => init.all (fun e => coreNFExpr e || isCallWithCoreArgs e)
  -- a call result goes only into a variable
  | .assign "=" (.var _) r => coreNFExpr r || isCallWithCoreArgs r
  | .assign "=" (.index (.var _) i) r => coreNFExpr i && coreNFExpr r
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
  | .block _       => false
  | .codeLoc _ s   => coreNFStmt inLoop s
termination_by s => sizeOf s

-- a pointer-typed parameter or return type also isn't core form yet, even
-- when the body never dereferences it (CSemantics/Eval.lean has no way to
-- evaluate a pointer value): checked alongside the body, not just within it
private def isPtrTy : CType → Bool
  | .ptr _ _ => true
  | _        => false

def coreNFFunc (f : CFunc) : Bool :=
  !f.params.any (fun p => isPtrTy p.ty) && !isPtrTy f.ret && f.body.all (coreNFStmt false)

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

-- C11 6.2.5p6: _Bool is unsigned; reject a signed _Bool scalar or array
-- element wherever a CType appears (decl, cast — both reach checkCType).
private def checkNotSignedBool (fn : String) (curLoc : Option Loc) (ty : CType) :
    Except (Located ValidationError) Unit :=
  match ty with
  | .scalar ⟨true, .bool_⟩ _ => .error ⟨curLoc, .SignedBool fn⟩
  | .array  ⟨true, .bool_⟩   => .error ⟨curLoc, .SignedBool fn⟩
  | _                         => .ok ()

private def checkCType (enumTypes : List CEnumDef) (fn : String) (curLoc : Option Loc)
    (ty : CType) : Except (Located ValidationError) Unit :=
  checkNotSignedBool fn curLoc ty *>
  match ty with
  | .enum n _      =>
    if enumTypes.any (·.name == n) then .ok () else .error ⟨curLoc, .UnknownEnumType n fn⟩
  | .ptr pointee _ => checkCType enumTypes fn curLoc pointee
  | _              => .ok ()

-- scope: params plus all names declared anywhere in the function (flow-insensitive)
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
     | .index (.var n) _ =>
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
      else
        let arrayArgs := (cf.params.zip args).filterMap fun (p, e) =>
          match p.ty, e with
          | .array _, .var a => some a
          | _, _ => none
        match arrayArgs.find? (fun a => (arrayArgs.filter (· == a)).length > 1) with
        | .some dup => .error ⟨curLoc, .DuplicateArrayArg fn dup⟩
        | .none     => args.attach.forM
            (fun ⟨a, _⟩ => checkExpr funs scope constVars fn curLoc enumConsts enumTypes a)
  | .assign _ l r =>
    (match l with
     | .var n =>
       if constVars.contains n then .error ⟨curLoc, .AssignToConst n fn⟩ else .ok ()
     | .index (.var n) _ =>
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
termination_by e => sizeOf e

-- curLoc: updated on entry to each codeLoc node
private def checkStmt (funs : Std.HashMap String CFunc)
    (scope : List String) (constVars : List String) (fn : String) (curLoc : Option Loc)
    (enumConsts : List String) (enumTypes : List CEnumDef) :
    CStmt → Except (Located ValidationError) Unit
  | .decl _ ty init =>
    checkCType enumTypes fn curLoc ty *>
    init.elim (.ok ()) (checkExpr funs scope constVars fn curLoc enumConsts enumTypes)
  | .assign _ l r =>
    (match l with
     | .var n =>
       if constVars.contains n then .error ⟨curLoc, .AssignToConst n fn⟩ else .ok ()
     | .index (.var n) _ =>
       if constVars.contains n then .error ⟨curLoc, .AssignToConst n fn⟩ else .ok ()
     | _ => .ok ()) *>
    checkExpr funs scope constVars fn curLoc enumConsts enumTypes l *>
    checkExpr funs scope constVars fn curLoc enumConsts enumTypes r
  | .ite e thn els =>
    checkExpr funs scope constVars fn curLoc enumConsts enumTypes e *>
    thn.attach.forM (fun ⟨s, _⟩ => checkStmt funs scope constVars fn curLoc enumConsts enumTypes s) *>
    (match els with
     | .none    => .ok ()
     | .some ls => ls.attach.forM (fun ⟨s, _⟩ => checkStmt funs scope constVars fn curLoc enumConsts enumTypes s))
  | .whl e body =>
    checkExpr funs scope constVars fn curLoc enumConsts enumTypes e *>
    body.attach.forM (fun ⟨s, _⟩ => checkStmt funs scope constVars fn curLoc enumConsts enumTypes s)
  | .dowhile e body =>
    checkExpr funs scope constVars fn curLoc enumConsts enumTypes e *>
    body.attach.forM (fun ⟨s, _⟩ => checkStmt funs scope constVars fn curLoc enumConsts enumTypes s)
  | .for_ (.some ini) con (.some stp) body =>
    checkStmt funs scope constVars fn curLoc enumConsts enumTypes ini *>
    con.elim (.ok ()) (checkExpr funs scope constVars fn curLoc enumConsts enumTypes) *>
    checkStmt funs scope constVars fn curLoc enumConsts enumTypes stp *>
    body.attach.forM (fun ⟨s, _⟩ => checkStmt funs scope constVars fn curLoc enumConsts enumTypes s)
  | .for_ (.some ini) con .none body =>
    checkStmt funs scope constVars fn curLoc enumConsts enumTypes ini *>
    con.elim (.ok ()) (checkExpr funs scope constVars fn curLoc enumConsts enumTypes) *>
    body.attach.forM (fun ⟨s, _⟩ => checkStmt funs scope constVars fn curLoc enumConsts enumTypes s)
  | .for_ .none con (.some stp) body =>
    con.elim (.ok ()) (checkExpr funs scope constVars fn curLoc enumConsts enumTypes) *>
    checkStmt funs scope constVars fn curLoc enumConsts enumTypes stp *>
    body.attach.forM (fun ⟨s, _⟩ => checkStmt funs scope constVars fn curLoc enumConsts enumTypes s)
  | .for_ .none con .none body =>
    con.elim (.ok ()) (checkExpr funs scope constVars fn curLoc enumConsts enumTypes) *>
    body.attach.forM (fun ⟨s, _⟩ => checkStmt funs scope constVars fn curLoc enumConsts enumTypes s)
  | .switch e cases =>
    checkExpr funs scope constVars fn curLoc enumConsts enumTypes e *>
    cases.attach.forM (fun ⟨c, _⟩ =>
      match c with
      | .mk _ body => body.attach.forM
          (fun ⟨s, _⟩ => checkStmt funs scope constVars fn curLoc enumConsts enumTypes s))
  | .brk => .ok ()
  | .ret v => v.elim (.ok ()) (checkExpr funs scope constVars fn curLoc enumConsts enumTypes)
  | .exprstmt e => checkExpr funs scope constVars fn curLoc enumConsts enumTypes e
  | .block body =>
    body.attach.forM (fun ⟨s, _⟩ => checkStmt funs scope constVars fn curLoc enumConsts enumTypes s)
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
    match want, got with
    | .ptr wp _, .ptr gp _ =>
      if wp == gp then .ok () else .error ⟨curLoc, .ConversionMismatch fn site want got⟩
    | .ptr _ _, _ | _, .ptr _ _ =>
      .error ⟨curLoc, .ConversionMismatch fn site want got⟩
    | _, _ =>
      match resolveIntType enumTypes want, resolveIntType enumTypes got with
      | .ok w, .ok g => if w == g then .ok () else .error ⟨curLoc, .ConversionMismatch fn site want got⟩
      | _, _         => .error ⟨curLoc, .ConversionCheckFailed fn site⟩

-- checkConvArgsAt: args[i]'s type must equal params[i]'s type exactly, for
-- every non-array parameter (array parameters take no conversion)
private def checkConvArgsAt (ctx : TyCtx) (enumConsts : List String) (enumTypes : List CEnumDef)
    (fn : String) (curLoc : Option Loc) (callee : String) :
    List Param → List CExpr → Nat → Except (Located ValidationError) Unit
  | [], [], _ => .ok ()
  | p :: ps, a :: as', i =>
    (match p.ty with
     | .array _ => .ok ()
     | _        => checkConvExpr ctx enumConsts enumTypes fn s!"arg{i}:{callee}" curLoc p.ty a) *>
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
   | .array _ => .ok ()
   | _        => checkConvExpr ctx enumConsts enumTypes fn site curLoc destTy e) *>
  (match e with
   | .call callee args => checkConvCall funs ctx enumConsts enumTypes fn curLoc callee args
   | _                  => .ok ())

-- checkConvStmt: walks an elaborated (core-form) function body, checking the
-- four conversion sites: decl-init, assign, return, and call arguments.
-- curLoc: updated on entry to each codeLoc node, matching checkStmt.
private def checkConvStmt (funs : Std.HashMap String CFunc) (ctx : TyCtx)
    (enumConsts : List String) (enumTypes : List CEnumDef) (fn : String) (retTy : CType) (curLoc : Option Loc) :
    CStmt → Except (Located ValidationError) Unit
  | .decl _ ty (.some e) => checkConvSite funs ctx enumConsts enumTypes fn "init" curLoc ty e
  | .decl _ _ .none      => .ok ()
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

-- flow-insensitive name check: scope is params + all decls; ordering not enforced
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
    f.body.forM (checkStmt funs allNames constVars f.name .none enumConsts enumTypes)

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
