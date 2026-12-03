import Std.Data.HashMap
import CSemantics.Ast
import CSemantics.Runtime
import CSemantics.Types
import CSemantics.Step

-- structured error types; never strings
inductive ValidationError where
  | DuplicateFunction (name : String)
  | UnknownFunction   (callee caller : String)
  | ArityMismatch     (callee : String) (expected got : Nat)
  | UnboundVar        (name fn : String)
  | Redeclaration     (name fn : String)
  | BreakOutsideLoop  (fn : String)
  -- C11 6.8.1p3: one label name twice in a function
  | DuplicateLabel    (name fn : String)
  -- C11 6.8.6.1p1: a goto to a label its function does not have
  | UnknownLabel      (name fn : String)
  -- C11 6.8.6.2p1: a continue in no loop body
  | ContinueOutsideLoop (fn : String)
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
  -- C11 6.7p3, 6.9p3: two objects with static storage, or one and a
  -- function, under one name
  | DuplicateStatic (name : String)
  -- C11 6.7.9p4: a static's initializer is not a constant expression
  -- (6.6p7-9: an integer constant expression, a null pointer constant, or
  -- an address constant)
  | NotConstantInit (name : String)
  -- a static's constant initializer traps (an address out of its object):
  -- every run would, before it starts
  | StaticInitTrap (name : String) (t : Trap)
  -- C11 6.7p4: declarations of one object with incompatible types
  | ConflictingTypes (name : String)
  -- C11 7.1.3: a library function's name is reserved, so the program may
  -- not define one of 7.22.3's four
  | ReservedFunction (name : String)
  -- C11 6.7.2.1p3: a struct with a flexible array member, or a union
  -- holding one, is no array's element and no struct's member
  | FlexibleMember (tag : String)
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

-- OutOfMemory: an array argument's or a static's block could not be
-- placed; StaticTrap: a static's initializer traps (validation rejects it)
inductive InitError where
  | NoSuchFunction   (name : String)
  | ArgCountMismatch (expected got : Nat)
  | ArgTypeMismatch  (name : String)
  | OutOfMemory
  | StaticTrap       (s : CStatic) (t : Trap)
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
  | .callPtr _ _   => false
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
  | .bitfield p _ _ _ _ _ => coreNFExpr p
  | .quiet e       => coreNFExpr e
  | .unseq a b     =>
      (a.attach.all fun ⟨(g, _, lv), _⟩ => coreNFExpr g && (callEntry lv || coreNFExpr lv)) &&
      (b.attach.all fun ⟨(g, _, lv), _⟩ => coreNFExpr g && (callEntry lv || coreNFExpr lv))
  | .initList _    => false
  | .compound _ _  => false
  | .agg _ items   => items.attach.all fun ⟨(_, _, _, _, e), _⟩ => coreNFExpr e
termination_by e => sizeOf e
decreasing_by all_goals first
  | decreasing_tactic
  | (have := List.sizeOf_lt_of_mem ‹_ ∈ _›; simp only [Prod.mk.sizeOf_spec] at this; simp_wf; omega)

-- true iff e is a call whose every argument is a core expression; through a
-- pointer, its callee too
def isCallWithCoreArgs : CExpr → Bool
  | .call _ args => args.attach.all (fun ⟨a, _⟩ => coreNFExpr a)
  | .callPtr fe args => coreNFExpr fe && args.attach.all (fun ⟨a, _⟩ => coreNFExpr a)
  | _            => false

-- inLoop: some enclosing whl catches a brk
def coreNFStmt (inLoop : Bool) : CStmt → Bool
  | .decl _ _ init => init.all (fun e => coreNFExpr e || isCallWithCoreArgs e)
  | .obj _ _ init  => init.all coreNFExpr
  -- a call result goes only into a variable
  | .assign "=" (.var _) r => coreNFExpr r || isCallWithCoreArgs r
  | .assign "=" (.index b i) r => coreNFExpr b && coreNFExpr i && coreNFExpr r
  | .assign "=" (.deref p) r => coreNFExpr p && coreNFExpr r
  | .assign "=" (.bitfield p _ _ _ _ _) r => coreNFExpr p && coreNFExpr r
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
  | .label _ | .goto _ _ => true
  -- lowered to a goto
  | .contin        => false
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
  | .none   =>
    match prog.statics.find? (fun s => !s.init.all coreNFExpr) with
    | .none   => .ok ()
    | .some s => .error ⟨s.loc, .NotCoreForm s.name⟩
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
  -- a function type's own result and parameters (6.2.5p20)
  | .fn ret ps     =>
    checkCType enumTypes fn curLoc ret *>
    ps.attach.forM (fun ⟨p, _⟩ => checkCType enumTypes fn curLoc p)
  | _              => .ok ()

-- the tags 6.7.2.1p3 keeps out of arrays and structs: each struct with a
-- flexible array member and each union holding one, at any depth; a
-- member's own type is defined before it
private def flexTags (ds : List CStructDef) : List String :=
  ds.foldl (fun acc d =>
    if d.flex || d.isUnion && d.fields.any (fun (_, t) => match t with
        | .struct n _ _ _ => acc.contains n
        | _ => false)
    then acc ++ [d.name] else acc) []

-- an array of one of tags anywhere in ty, as checkCType walks it
private def checkFlex (tags : List String) (curLoc : Option Loc) (ty : CType) :
    Except (Located ValidationError) Unit :=
  match ty with
  | .array (.struct n _ _ _) _ =>
    if tags.contains n then .error ⟨curLoc, .FlexibleMember n⟩ else .ok ()
  | .array e _ | .ptr e _ => checkFlex tags curLoc e
  | .fn ret ps =>
    checkFlex tags curLoc ret *>
    ps.attach.forM (fun ⟨p, _⟩ => checkFlex tags curLoc p)
  | _ => .ok ()

-- scope: the names declared so far in the blocks enclosing this expression
-- constVars: names of const-typed scalars (subset of scope)
-- libs: the library functions the program declared (CProgram.libs)
-- curLoc: updated as we descend into codeLoc nodes
private def checkExpr (funs : Std.HashMap String CFunc) (libs : List String)
    (scope : List String) (constVars : List String) (fn : String) (curLoc : Option Loc)
    (enumConsts : List String) (enumTypes : List CEnumDef) :
    CExpr → Except (Located ValidationError) Unit
  | .intlit _ _ _ => .ok ()
  | .var n =>
    if scope.contains n then .ok () else .error ⟨curLoc, .UnboundVar n fn⟩
  | .binop _ l r =>
    checkExpr funs libs scope constVars fn curLoc enumConsts enumTypes l *>
    checkExpr funs libs scope constVars fn curLoc enumConsts enumTypes r
  | .unop _ e => checkExpr funs libs scope constVars fn curLoc enumConsts enumTypes e
  | .incdec _ _ t =>
    (match t with
     | .var n =>
       if constVars.contains n then .error ⟨curLoc, .AssignToConst n fn⟩ else .ok ()
     | _ => .ok ()) *>
    checkExpr funs libs scope constVars fn curLoc enumConsts enumTypes t
  | .ternary c t f =>
    checkExpr funs libs scope constVars fn curLoc enumConsts enumTypes c *>
    checkExpr funs libs scope constVars fn curLoc enumConsts enumTypes t *>
    checkExpr funs libs scope constVars fn curLoc enumConsts enumTypes f
  | .comma a b =>
    checkExpr funs libs scope constVars fn curLoc enumConsts enumTypes a *>
    checkExpr funs libs scope constVars fn curLoc enumConsts enumTypes b
  | .index b i =>
    checkExpr funs libs scope constVars fn curLoc enumConsts enumTypes b *>
    checkExpr funs libs scope constVars fn curLoc enumConsts enumTypes i
  | .call callee args =>
    -- a function the program defines, or a library function it declared
    match (funs.get? callee).map (·.params.length) <|>
          (if libs.contains callee then (heapFn? callee).map (heapSig · |>.2.length) else .none) with
    | .none => .error ⟨curLoc, .UnknownFunction callee fn⟩
    | .some arity =>
      if args.length ≠ arity then
        .error ⟨curLoc, .ArityMismatch callee arity args.length⟩
      else args.attach.forM
        (fun ⟨a, _⟩ => checkExpr funs libs scope constVars fn curLoc enumConsts enumTypes a)
  -- the arity is typeOf's, from the callee's type
  | .callPtr fe args =>
    checkExpr funs libs scope constVars fn curLoc enumConsts enumTypes fe *>
    args.attach.forM
      (fun ⟨a, _⟩ => checkExpr funs libs scope constVars fn curLoc enumConsts enumTypes a)
  | .assign _ l r =>
    (match l with
     | .var n =>
       if constVars.contains n then .error ⟨curLoc, .AssignToConst n fn⟩ else .ok ()
     | _ => .ok ()) *>
    checkExpr funs libs scope constVars fn curLoc enumConsts enumTypes l *>
    checkExpr funs libs scope constVars fn curLoc enumConsts enumTypes r
  | .cast ty e =>
    checkCType enumTypes fn curLoc ty *>
    checkExpr funs libs scope constVars fn curLoc enumConsts enumTypes e
  | .enumConst n =>
    if enumConsts.contains n then .ok () else .error ⟨curLoc, .UnknownEnumConst n fn⟩
  | .addrOf e => checkExpr funs libs scope constVars fn curLoc enumConsts enumTypes e
  | .deref e  => checkExpr funs libs scope constVars fn curLoc enumConsts enumTypes e
  | .sizeofExpr e => checkExpr funs libs scope constVars fn curLoc enumConsts enumTypes e
  | .member e _ _ => checkExpr funs libs scope constVars fn curLoc enumConsts enumTypes e
  | .field p _ _ _ | .bitfield p _ _ _ _ _ =>
    checkExpr funs libs scope constVars fn curLoc enumConsts enumTypes p
  | .quiet e => checkExpr funs libs scope constVars fn curLoc enumConsts enumTypes e
  | .initList items => items.attach.forM (fun ⟨(_, e), _⟩ =>
      checkExpr funs libs scope constVars fn curLoc enumConsts enumTypes e)
  | .compound ty items =>
    checkCType enumTypes fn curLoc ty *>
    items.attach.forM (fun ⟨(_, e), _⟩ =>
      checkExpr funs libs scope constVars fn curLoc enumConsts enumTypes e)
  | .agg _ items => items.attach.forM (fun ⟨(_, _, _, _, e), _⟩ =>
      checkExpr funs libs scope constVars fn curLoc enumConsts enumTypes e)
  | .unseq a b =>
    -- a call entry is not evaluated: it names a call by its result
    -- variable, which may be declared in a branch
    a.attach.forM (fun ⟨(g, _, lv), _⟩ =>
      checkExpr funs libs scope constVars fn curLoc enumConsts enumTypes g *>
      if callEntry lv then .ok () else checkExpr funs libs scope constVars fn curLoc enumConsts enumTypes lv) *>
    b.attach.forM (fun ⟨(g, _, lv), _⟩ =>
      checkExpr funs libs scope constVars fn curLoc enumConsts enumTypes g *>
      if callEntry lv then .ok () else checkExpr funs libs scope constVars fn curLoc enumConsts enumTypes lv)
termination_by e => sizeOf e
decreasing_by all_goals first
  | decreasing_tactic
  | (have := List.sizeOf_lt_of_mem ‹_ ∈ _›; simp only [Prod.mk.sizeOf_spec] at this; simp_wf; omega)

-- curLoc: updated on entry to each codeLoc node
-- scope: the names visible here; returns the names visible after s, so a
-- declaration is visible from its declarator to the end of its block (C11
-- 6.2.1p4, p7). A switch body is one block, so its cases share one scope.
private def checkStmt (funs : Std.HashMap String CFunc) (libs : List String)
    (scope : List String) (constVars : List String) (fn : String) (curLoc : Option Loc)
    (enumConsts : List String) (enumTypes : List CEnumDef) :
    CStmt → Except (Located ValidationError) (List String)
  | .decl n ty init | .obj n ty init =>
    checkCType enumTypes fn curLoc ty *>
    init.elim (.ok ()) (checkExpr funs libs (n :: scope) constVars fn curLoc enumConsts enumTypes) *>
    .ok (n :: scope)
  | .assign _ l r =>
    (match l with
     | .var n =>
       if constVars.contains n then .error ⟨curLoc, .AssignToConst n fn⟩ else .ok ()
     | _ => .ok ()) *>
    checkExpr funs libs scope constVars fn curLoc enumConsts enumTypes l *>
    checkExpr funs libs scope constVars fn curLoc enumConsts enumTypes r *> .ok scope
  | .ite e thn els =>
    checkExpr funs libs scope constVars fn curLoc enumConsts enumTypes e *>
    thn.attach.foldlM (fun sc ⟨s, _⟩ => checkStmt funs libs sc constVars fn curLoc enumConsts enumTypes s) scope *>
    (match els with
     | .none    => .ok scope
     | .some ls => ls.attach.foldlM (fun sc ⟨s, _⟩ => checkStmt funs libs sc constVars fn curLoc enumConsts enumTypes s) scope) *>
    -- the objects its arms declare are the block's (blockObjs), as a
    -- switch case's are the switch body's
    .ok ((stmtObjs (.ite e thn els)).map (·.1) ++ scope)
  | .whl e body =>
    checkExpr funs libs scope constVars fn curLoc enumConsts enumTypes e *>
    body.attach.foldlM (fun sc ⟨s, _⟩ => checkStmt funs libs sc constVars fn curLoc enumConsts enumTypes s) scope *> .ok scope
  | .dowhile e body =>
    body.attach.foldlM (fun sc ⟨s, _⟩ => checkStmt funs libs sc constVars fn curLoc enumConsts enumTypes s) scope *>
    checkExpr funs libs scope constVars fn curLoc enumConsts enumTypes e *> .ok scope
  | .for_ (.some ini) con (.some stp) body => do
    let sc ← checkStmt funs libs scope constVars fn curLoc enumConsts enumTypes ini
    con.elim (.ok ()) (checkExpr funs libs sc constVars fn curLoc enumConsts enumTypes)
    let _ ← checkStmt funs libs sc constVars fn curLoc enumConsts enumTypes stp
    let _ ← body.attach.foldlM (fun sc ⟨s, _⟩ => checkStmt funs libs sc constVars fn curLoc enumConsts enumTypes s) sc
    .ok scope
  | .for_ (.some ini) con .none body => do
    let sc ← checkStmt funs libs scope constVars fn curLoc enumConsts enumTypes ini
    con.elim (.ok ()) (checkExpr funs libs sc constVars fn curLoc enumConsts enumTypes)
    let _ ← body.attach.foldlM (fun sc ⟨s, _⟩ => checkStmt funs libs sc constVars fn curLoc enumConsts enumTypes s) sc
    .ok scope
  | .for_ .none con (.some stp) body =>
    con.elim (.ok ()) (checkExpr funs libs scope constVars fn curLoc enumConsts enumTypes) *>
    checkStmt funs libs scope constVars fn curLoc enumConsts enumTypes stp *>
    body.attach.foldlM (fun sc ⟨s, _⟩ => checkStmt funs libs sc constVars fn curLoc enumConsts enumTypes s) scope *> .ok scope
  | .for_ .none con .none body =>
    con.elim (.ok ()) (checkExpr funs libs scope constVars fn curLoc enumConsts enumTypes) *>
    body.attach.foldlM (fun sc ⟨s, _⟩ => checkStmt funs libs sc constVars fn curLoc enumConsts enumTypes s) scope *> .ok scope
  | .switch e cases =>
    checkExpr funs libs scope constVars fn curLoc enumConsts enumTypes e *>
    cases.attach.foldlM (fun sc ⟨c, _⟩ =>
      match c with
      | .mk _ body => body.attach.foldlM
          (fun sc ⟨s, _⟩ => checkStmt funs libs sc constVars fn curLoc enumConsts enumTypes s) sc) scope *>
    .ok scope
  | .brk | .label _ | .goto _ _ | .contin => .ok scope
  | .ret v => v.elim (.ok ()) (checkExpr funs libs scope constVars fn curLoc enumConsts enumTypes) *> .ok scope
  | .exprstmt e => checkExpr funs libs scope constVars fn curLoc enumConsts enumTypes e *> .ok scope
  | .block body =>
    body.attach.foldlM (fun sc ⟨s, _⟩ => checkStmt funs libs sc constVars fn curLoc enumConsts enumTypes s) scope *> .ok scope
  | .codeLoc l s => checkStmt funs libs scope constVars fn (some l) enumConsts enumTypes s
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
-- inIter: inside a loop body, through a switch too (C11 6.8.6.2p1);
-- labels: the function's labels
private def checkBreaks (fn : String) (inLoop inIter : Bool) (labels : List String) (curLoc : Option Loc) :
    CStmt → Except (Located ValidationError) Unit
  | .brk =>
    if inLoop then .ok () else .error ⟨curLoc, .BreakOutsideLoop fn⟩
  | .contin =>
    if inIter then .ok () else .error ⟨curLoc, .ContinueOutsideLoop fn⟩
  | .goto l _ =>
    if labels.contains l then .ok () else .error ⟨curLoc, .UnknownLabel l fn⟩
  | .decl _ _ _ | .obj _ _ _ | .ret _ | .exprstmt _ | .assign _ _ _ | .label _ => .ok ()
  | .ite _ thn els =>
    thn.attach.forM (fun ⟨s, _⟩ => checkBreaks fn inLoop inIter labels curLoc s) *>
    (match els with
     | .none    => .ok ()
     | .some ls => ls.attach.forM (fun ⟨s, _⟩ => checkBreaks fn inLoop inIter labels curLoc s))
  | .whl _ body =>
    body.attach.forM (fun ⟨s, _⟩ => checkBreaks fn true true labels curLoc s)
  | .dowhile _ body =>
    body.attach.forM (fun ⟨s, _⟩ => checkBreaks fn true true labels curLoc s)
  | .for_ _ _ _ body =>
    body.attach.forM (fun ⟨s, _⟩ => checkBreaks fn true true labels curLoc s)
  | .switch _ cases =>
    cases.attach.forM (fun ⟨c, _⟩ =>
      match c with
      | .mk _ body => body.attach.forM (fun ⟨s, _⟩ => checkBreaks fn true inIter labels curLoc s))
  | .block body =>
    body.attach.forM (fun ⟨s, _⟩ => checkBreaks fn inLoop inIter labels curLoc s)
  | .codeLoc l s => checkBreaks fn inLoop inIter labels (some l) s
termination_by s => sizeOf s
decreasing_by
  all_goals first
    | (have h1 := List.sizeOf_lt_of_mem ‹_ ∈ (_ : List CStmt)›
       have h2 := List.sizeOf_lt_of_mem ‹_ ∈ (_ : List CCase)›
       simp at h1 h2 ⊢; omega)
    | (have h := List.sizeOf_lt_of_mem ‹_ ∈ (_ : List CStmt)›; simp at h ⊢; omega)
    | (simp_wf; omega)

-- labelsIn's walk, each label with its line
private def labelLocs (curLoc : Option Loc) : CStmt → List (String × Option Loc)
  | .label n => [(n, curLoc)]
  | .ite _ thn els =>
      thn.attach.flatMap (fun ⟨s, _⟩ => labelLocs curLoc s) ++
      (match els with
       | .none    => []
       | .some ls => ls.attach.flatMap (fun ⟨s, _⟩ => labelLocs curLoc s))
  | .whl _ body     => body.attach.flatMap (fun ⟨s, _⟩ => labelLocs curLoc s)
  | .dowhile _ body => body.attach.flatMap (fun ⟨s, _⟩ => labelLocs curLoc s)
  | .for_ ini _ _ body =>
      (match ini with | .none => [] | .some s => labelLocs curLoc s) ++
      body.attach.flatMap (fun ⟨s, _⟩ => labelLocs curLoc s)
  | .switch _ cases =>
      cases.attach.flatMap (fun ⟨c, _⟩ =>
        match c with
        | .mk _ body => body.attach.flatMap (fun ⟨s, _⟩ => labelLocs curLoc s))
  | .block body => body.attach.flatMap (fun ⟨s, _⟩ => labelLocs curLoc s)
  | .codeLoc l s => labelLocs (some l) s
  | _ => []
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

-- checkConvCall: when e is a call, look up its callee (through a pointer,
-- the callee's type), then check every argument against its parameter
private def checkConvCall (ctx : TyCtx)
    (enumConsts : List String) (enumTypes : List CEnumDef) (fn : String) (curLoc : Option Loc)
    (e : CExpr) : Except (Located ValidationError) Unit :=
  match e with
  | .call callee args => match calleeSig ctx callee with
    | .none             => .ok ()  -- unknown-function already reported by validate
    | .some (_, params) => checkConvArgsAt ctx enumConsts enumTypes fn curLoc callee params args 0
  | .callPtr fe args => match fnSig ctx fe with
    | .none             => .ok ()  -- not a function pointer: typeOf already rejected it
    | .some (_, params) => checkConvArgsAt ctx enumConsts enumTypes fn curLoc (calleeName fe) params args 0
  | _ => .ok ()

-- checkConvSite: e's type must equal destTy exactly (assign / init / return);
-- when e is itself a call, also check its arguments
private def checkConvSite (ctx : TyCtx)
    (enumConsts : List String) (enumTypes : List CEnumDef) (fn site : String) (curLoc : Option Loc)
    (destTy : CType) (e : CExpr) : Except (Located ValidationError) Unit :=
  (match destTy with
   | .array _ _ => .ok ()
   | _          => checkConvExpr ctx enumConsts enumTypes fn site curLoc destTy e) *>
  checkConvCall ctx enumConsts enumTypes fn curLoc e

-- checkConvStmt: walks an elaborated (core-form) function body, checking the
-- four conversion sites: decl-init, assign, return, and call arguments.
-- curLoc: updated on entry to each codeLoc node, matching checkStmt.
private def checkConvStmt (ctx : TyCtx)
    (enumConsts : List String) (enumTypes : List CEnumDef) (fn : String) (retTy : CType) (curLoc : Option Loc) :
    CStmt → Except (Located ValidationError) Unit
  | .obj _ _ (.some (.agg _ items)) => items.forM fun (_, _, _, lty, e) =>
      checkConvSite ctx enumConsts enumTypes fn "init" curLoc lty e
  | .decl _ ty (.some e) | .obj _ ty (.some e) => checkConvSite ctx enumConsts enumTypes fn "init" curLoc ty e
  | .decl _ _ .none | .obj _ _ .none => .ok ()
  -- a bit-field is stored at its declared type (6.5.16.1p2)
  | .assign _ (.bitfield _ _ _ _ _ ty) rhs => checkConvSite ctx enumConsts enumTypes fn "assign" curLoc ty rhs
  | .assign _ lhs rhs =>
    (match typeOf ctx enumConsts enumTypes lhs with
     | .error _  => .error ⟨curLoc, .ConversionCheckFailed fn "assign"⟩
     | .ok lhsTy => checkConvSite ctx enumConsts enumTypes fn "assign" curLoc lhsTy rhs)
  | .ite _ thn els =>
    thn.attach.forM (fun ⟨s, _⟩ => checkConvStmt ctx enumConsts enumTypes fn retTy curLoc s) *>
    (match els with
     | .none    => .ok ()
     | .some ls => ls.attach.forM (fun ⟨s, _⟩ => checkConvStmt ctx enumConsts enumTypes fn retTy curLoc s))
  | .whl _ body     => body.attach.forM (fun ⟨s, _⟩ => checkConvStmt ctx enumConsts enumTypes fn retTy curLoc s)
  | .dowhile _ body => body.attach.forM (fun ⟨s, _⟩ => checkConvStmt ctx enumConsts enumTypes fn retTy curLoc s)
  | .for_ ini _ stp body =>
    (match ini with | .none => .ok () | .some s => checkConvStmt ctx enumConsts enumTypes fn retTy curLoc s) *>
    (match stp with | .none => .ok () | .some s => checkConvStmt ctx enumConsts enumTypes fn retTy curLoc s) *>
    body.attach.forM (fun ⟨s, _⟩ => checkConvStmt ctx enumConsts enumTypes fn retTy curLoc s)
  | .switch _ cases =>
    cases.attach.forM (fun ⟨c, _⟩ => match c with
      | .mk _ body => body.attach.forM (fun ⟨s, _⟩ => checkConvStmt ctx enumConsts enumTypes fn retTy curLoc s))
  | .brk | .label _ | .goto _ _ | .contin => .ok ()
  | .ret (.some e) => checkConvSite ctx enumConsts enumTypes fn "return" curLoc retTy e
  | .ret .none     => .ok ()
  | .exprstmt e    => checkConvCall ctx enumConsts enumTypes fn curLoc e
  | .block body => body.attach.forM (fun ⟨s, _⟩ => checkConvStmt ctx enumConsts enumTypes fn retTy curLoc s)
  | .codeLoc l s => checkConvStmt ctx enumConsts enumTypes fn retTy (some l) s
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
  -- each function's own object, whose address a designator is
  let statics := prog.statics.map (fun s => (s.name, s.ty)) ++
    funs.toList.map (fun (n, f) => (fnObj n, fnType f))
  let sctx : TyCtx := { vars := statics, funcs := funs.toList, libs := prog.libs }
  prog.statics.forM (fun s => match s.init with
    | some (.agg _ items) => items.forM fun (_, _, _, lty, e) =>
        checkConvSite sctx enumConsts enumTypes s.name "init" s.loc lty e
    | some e => checkConvSite sctx enumConsts enumTypes s.name "init" s.loc s.ty e
    | none => .ok ()) *>
  prog.functions.forM fun f =>
    let varTypes := f.params.map (fun p => (p.name, p.ty)) ++ f.body.flatMap declaredTypes ++ statics
    let ctx : TyCtx := { vars := varTypes, funcs := funs.toList, libs := prog.libs }
    f.body.forM (checkConvStmt ctx enumConsts enumTypes f.name f.ret .none)

-- Redeclaration over params + all decls; each use checked against the names in scope
-- function-level errors (Redeclaration) use f.loc; statement errors use curLoc
-- statics: every function sees them, and none of its names is one of them
private def validateFunc (funs : Std.HashMap String CFunc) (libs : List String)
    (enumConsts : List String) (enumTypes : List CEnumDef) (statics : List CStatic)
    (f : CFunc) : Except (Located ValidationError) Unit :=
  let paramNames  := f.params.map (·.name)
  let bodyDecls   := f.body.flatMap declaredNames
  let staticNames := statics.map (·.name)
  -- a designator, and its function's object in the elaborated program; a
  -- local named like a function hides it, one named like its object not
  let fnNames     := funs.toList.map (·.1)
  let objNames    := fnNames.map fnObj
  let allNames    := paramNames ++ bodyDecls ++ staticNames ++ objNames
  let isConst (ty : CType) := match ty with | .scalar _ true | .enum _ true | .ptr _ true => true | _ => false
  let constParams := f.params.filter (fun p => isConst p.ty) |>.map (·.name)
  let constBody   := f.body.flatMap constDeclNames
  let constVars   := constParams ++ constBody ++ (statics.filter (fun s => isConst s.ty)).map (·.name)
  -- labels have function scope (6.2.1p3); a repeat at its own line
  let named       := f.body.flatMap (labelLocs .none)
  let labels      := named.map (·.1)
  match allNames.find? (fun n => (allNames.filter (· == n)).length > 1),
        named.zipIdx.find? (fun ((n, _), i) => (labels.take i).contains n) with
  | .some dup, _ => .error ⟨f.loc, .Redeclaration dup f.name⟩
  | .none, .some ((dup, l), _) => .error ⟨l <|> f.loc, .DuplicateLabel dup f.name⟩
  | .none, .none =>
    -- checkCType (decl/cast sites) already rejects a signed _Bool; params
    -- and the return type carry no decl/cast node of their own, so they're
    -- checked directly here (narrower than checkCType: no enum-tag check,
    -- since params/return were never checked for that and this isn't the
    -- place to start)
    f.params.forM (fun p => checkNotSignedBool f.name f.loc p.ty) *>
    checkNotSignedBool f.name f.loc f.ret *>
    f.body.forM (checkBreaks f.name false false labels .none) *>
    f.body.foldlM (fun sc s => checkStmt funs libs sc constVars f.name .none enumConsts enumTypes s)
      (paramNames ++ staticNames ++ fnNames ++ objNames) *>
    .ok ()

-- an expression of array type, decaying to its first element's address
private def isArr (ctx : TyCtx) (enums : List CEnumDef) (e : CExpr) : Bool :=
  match typeOf ctx [] enums e with
  | .ok (.array _ _) => true
  | _ => false

-- a function designator, decaying to the function's address (C11 6.3.2.1p4)
private def isFn (ctx : TyCtx) (enums : List CEnumDef) (e : CExpr) : Bool :=
  match typeOf ctx [] enums e with
  | .ok (.fn _ _) => true
  | _ => false

mutual
-- C11 6.6p9: an address constant: the address of a static object or of a
-- function (one of sn) or of a part of one, by &, an array's decay or a
-- function designator's, plus or minus an integer constant expression,
-- through pointer casts
private def addrConst (ctx : TyCtx) (sn : List String) (enums : List CEnumDef) : CExpr → Bool
  | .addrOf lv     => staticLv ctx sn enums lv
  | .field p _ _ _ => addrConst ctx sn enums p
  | .cast (.ptr _ _) e => addrConst ctx sn enums e || isNullPtrConst enums e
  | .binop op p k  =>
      (op == "+" || op == "-") && addrConst ctx sn enums p && (constValue enums k).isSome ||
      op == "+" && (constValue enums p).isSome && addrConst ctx sn enums k
  | e => staticLv ctx sn enums e && (isArr ctx enums e || isFn ctx enums e)
termination_by e => (sizeOf e, 1)

-- an lvalue designating a static object or a part of one, or a function
-- designator (*f is one again), found without reading any object
private def staticLv (ctx : TyCtx) (sn : List String) (enums : List CEnumDef) : CExpr → Bool
  | .var n            => sn.contains n
  | .index b i        => staticLv ctx sn enums b && isArr ctx enums b && (constValue enums i).isSome
  | .member e _ false => staticLv ctx sn enums e
  | .member e _ true  => addrConst ctx sn enums e
  | .deref e          => addrConst ctx sn enums e
  | _                 => false
termination_by e => (sizeOf e, 0)
end

-- C11 6.7.9p4: a static's initializer is a constant expression: an
-- integer constant expression for an integer (6.6p6), a null pointer
-- constant or an address constant for a pointer (6.6p7, p9)
private def constOf (ctx : TyCtx) (sn : List String) (enums : List CEnumDef) (ty : CType) (e : CExpr) : Bool :=
  -- a sizeof the importer left unfolded has an operand in error
  let left := ((mapE (m := StateM Bool) (fun x => do
    if let .sizeofExpr _ := x then set true
    pure x) e).run false).2
  match ty with
  -- an address constant here is still a constant, and so is a sizeof left
  -- unfolded; the type checker says why it does not fit
  | .scalar _ _ | .enum _ _ => (constValue enums e).isSome || addrConst ctx sn enums e || left
  | .ptr _ _ => isNullPtrConst enums e || addrConst ctx sn enums e
  -- a list's zeroing leaf
  | _ => match e with | .agg _ [] => true | _ => false

-- a list's, every expression in it, each for its subobject's type
private def constInit (ctx : TyCtx) (sn : List String) (enums : List CEnumDef) (s : CStatic) : Bool :=
  match s.init, initItems (initWalk ctx [] enums) s.ty s.init with
  | none, _ => true
  | _, some items => match resolveInit (initWalk ctx [] enums) false s.ty items with
    | .ok (leaves, _) => leaves.all fun (_, lty, _, _, e) => constOf ctx sn enums lty e
    -- the type checker says why
    | .error _ => true
  | some (.agg _ items), _ => items.all fun (_, _, _, lty, e) => constOf ctx sn enums lty e
  -- an array takes only a list or a string literal: the type checker says why
  | some e, _ => match s.ty with
    | .array _ _ => true
    | _ => constOf ctx sn enums s.ty e

-- validate: resolution and well-formedness check; surface constructs allowed
def validate (prog : CProgram) : Except (Located ValidationError) ValidatedProgram := do
  let funs ← prog.functions.foldlM (fun m f =>
      if m.contains f.name then .error ⟨.none, .DuplicateFunction f.name⟩
      else .ok (m.insert f.name f))
    (∅ : Std.HashMap String CFunc)
  -- C11 7.1.3: an allocation function's name is reserved
  prog.functions.forM (fun f =>
    if (heapFn? f.name).isSome then .error ⟨f.loc, .ReservedFunction f.name⟩ else .ok ())
  let enumConsts := prog.enums.flatMap (fun e => e.members.map (·.1))
  let enumTypes  := prog.enums
  -- C11 6.7.2.2p2: every enumerator's value must fit in int
  prog.enums.forM (fun e => e.members.forM (fun (name, value) =>
    if value < IntType.minVal x86_64 ⟨true, .int_⟩ || value > IntType.maxVal x86_64 ⟨true, .int_⟩
    then .error ⟨.none, .EnumValueRange name value⟩
    else .ok ()))
  -- C11 6.7.2.1p3: every member's, static's, parameter's, result's,
  -- declared, cast and compound literal type
  let tags := flexTags prog.structs
  prog.structs.forM (fun d => d.fields.forM fun (_, t) =>
    checkFlex tags .none t *>
    match t with
    | .struct n _ _ _ =>
      if !d.isUnion && tags.contains n then .error ⟨.none, .FlexibleMember n⟩ else .ok ()
    | _ => .ok ())
  prog.statics.forM (fun s => checkFlex tags s.loc s.ty)
  prog.functions.forM (fun f =>
    let inner := ((f.body.mapM (mapS (m := StateM (List CType)) fun e => do
      match e with
      | .cast t _ | .compound t _ => modify (t :: ·)
      | _ => pure ()
      pure e)).run []).2
    (f.ret :: f.params.map (·.ty) ++ (f.body.flatMap declaredTypes).map (·.2) ++ inner).forM
      (checkFlex tags f.loc))
  -- statics: a name each, apart from the functions', one type, and a
  -- constant initializer
  let names := prog.statics.map (·.name)
  -- a function's address is a constant too (6.6p9): by its designator, and
  -- in the elaborated program by its object's
  let fns := prog.functions.map (fun f => (fnObj f.name, fnType f))
  let ctx : TyCtx := { vars := prog.statics.map (fun s => (s.name, s.ty)) ++ fns,
                       funcs := funs.toList, lits := prog.lits, structs := prog.structs,
                       libs := prog.libs }
  let sn := names ++ prog.functions.map (·.name) ++ fns.map (·.1)
  prog.statics.forM (fun s =>
    if funs.contains s.name || (names.filter (· == s.name)).length > 1
    then .error ⟨s.loc, .DuplicateStatic s.name⟩
    else if !s.redecls.all (compatible enumTypes s.ty)
    then .error ⟨s.loc, .ConflictingTypes s.name⟩
    else checkCType enumTypes s.name s.loc s.ty *>
      if constInit ctx sn enumTypes s then .ok ()
      else .error ⟨s.loc, .NotConstantInit s.name⟩)
  let _ ← prog.functions.mapM (validateFunc funs prog.libs enumConsts enumTypes prog.statics)
  return { prog, funs }

-- an array argument: a block holding its elements, each converted to the
-- element type it, aligned as a variable of that array type is, its array
-- type its effective type (6.5p6), and its first element's address
private def placeArray (m : Mem) (it : IntType) (vs : Array Value) : Option (Mem × Ptr) := do
  let sz := (Chunk.int it).size
  let ty : CType := .array (.scalar it false) vs.size
  let (m, b) ← alloc m (vs.size * sz) (objAlign ty)
  let m := setEffTy m b 0 ty
  let p := objPtr m b
  let m ← vs.toList.zipIdx.foldlM (fun m (v, i) =>
    (store m ⟨p.addr + i * sz, p.prov⟩ (.int it (convert x86_64 it v).toIntVal)).toOption) m
  return (m, p)

-- objects with static storage (C11 6.2.4p3), set up before the run: a
-- block each, all its bytes zero (6.7.9p10), then each initializer's value;
-- a const one read-only after. then a block for each function whose
-- address the program takes, under its fnObj name, the address its
-- designator is (6.3.2.1p4): one byte, as nothing C defines reads a
-- function's bytes and a size keeps two functions' addresses apart, and
-- read-only, so a store into it traps as a store into code faults; after
-- the statics', so none of theirs moves, and none for a function no
-- expression names, so a program without a designator starts as before;
-- in the one map before any initializer runs, so one may take its address
def initStatics (ss : List CStatic) (fs : List CFunc) :
    Except InitError (Mem × Std.HashMap String (CType × BlockId)) := do
  let objs : Std.HashSet String := .ofList (fs.map (fnObj ·.name))
  let see (e : CExpr) : StateM (List String) CExpr := do
    if let .var n := e then if objs.contains n then modify (n :: ·)
    pure e
  let named := ((fs.forM fun f => f.body.forM fun s => discard (mapS see s)) *>
    ss.forM fun s => s.init.forM fun e => discard (mapE see e)).run [] |>.2
  let fs := fs.filter (fun f => named.contains (fnObj f.name))
  let some (m, os, ids) := allocObjs Mem.empty ∅
      (ss.map (fun s => (s.name, s.ty)) ++ fs.map (fun f => (fnObj f.name, fnType f)))
    | throw .OutOfMemory
  let env : Env := { scalars := ∅, objs := os }
  let m ← (ss.zip ids).foldlM (fun m (s, b) => do
    let at_ (r : Except Trap Mem) := r.mapError (.StaticTrap s)
    let m ← at_ ((storeBytes m (objPtr m b) (List.replicate (typeSize s.ty) (.byte 0))).mapError memTrap)
    let m ← match s.init with
      | none   => pure m
      | some e => at_ (do storeVal m (objPtr m b) (← evalExpr m env e))
    -- a string literal's: a write is its own trap (6.4.5p7)
    return if s.lit.isSome then setLiteral m b else if topConst s.ty then setReadOnly m b else m) m
  -- a function's block: read-only, as its code is
  return ((ids.drop ss.length).foldl setReadOnly m, os)

-- a static's initializer that traps would in every run, before it starts:
-- rejected (out of memory is a run's outcome, not a program's error)
def checkStatics (prog : CProgram) : Except (Located ValidationError) Unit :=
  match initStatics prog.statics prog.functions with
  | .error (.StaticTrap s t) => .error ⟨s.loc, .StaticInitTrap s.name t⟩
  | _ => .ok ()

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
  let (mem0, statics) ← initStatics vp.prog.statics vp.prog.functions
  -- each tag's members and their offsets, for the subobject types an
  -- effective type covers (6.5p6), a bit-field none, since it has no
  -- address, nor a member for the aggregate bullet (6.5p7), so the tags
  -- with one; and the union tags, for a read through a member (6.5.2.3p3)
  let mem0 := { mem0 with
    layouts := vp.prog.structs.foldl (fun ls d =>
      ls.insert d.name (((layoutOf d).1.zipIdx.filter (fun ((n, _), i) =>
        n != "" && (d.widths.lookup i).isNone)).map (fun ((_, ty, off), _) => (ty, off)))) ∅
    bitTags := .ofList ((vp.prog.structs.filter fun d =>
      d.widths.any fun (i, _) => (d.fields[i]?.map (·.1 != "")).getD false).map (·.name))
    unions := .ofList ((vp.prog.structs.filter (·.isUnion)).map (·.name)) }
  let (scalars, mem) ← (f.params.zip args).foldlM
    (fun (sc, m) (p, arg) =>
      match p.ty, arg with
      | .ptr pt@(.scalar it _) _, .array vs =>
          match placeArray m it vs with
          | some (m, q) => .ok (sc.insert p.name (.some (.ptr pt q)), m)
          | none        => .error .OutOfMemory
      | _, .scalar v => .ok (sc.insert p.name (.some v), m)
      | _, .array _  => .error (.ArgTypeMismatch p.name))
    ((∅ : Std.HashMap String (Option Value)), mem0)
  -- each function's block, by the function it holds
  let fns := vp.prog.functions.foldl (fun m f => match statics[fnObj f.name]? with
    | some (_, b) => m.insert b f.name
    | none        => m) ∅
  return { cont := .seq f.body .stop, env := { scalars, objs := statics, detect }, calls := [],
           funcs := vp.funs, fns, mem, statics, entry := fn }
