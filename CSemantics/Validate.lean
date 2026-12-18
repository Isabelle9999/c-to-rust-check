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
  -- C11 5.1.2.2.1p1: main returns int and takes no parameters, or an int
  -- and a pointer to a pointer to char
  | BadMain
  deriving Repr

-- validation error paired with an optional source location
structure Located (α : Type) where
  loc : Option Loc
  err : α
  deriving Repr

-- argument to an entry function: a scalar, or an array for a pointer
-- parameter, passed as its first element's address, or strings for a
-- pointer to a pointer to char, passed as their pointer array's
inductive Arg where
  | scalar  (v : Value)
  | array   (vs : Array Value)
  | strings (ss : List (List UInt8))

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
  | .fltlit _ _   => true
  | .var _        => true
  | .binop _ l r  => coreNFExpr l && coreNFExpr r
  | .unop _ e     => coreNFExpr e
  | .index b i    => coreNFExpr b && coreNFExpr i
  | .cast _ e     => coreNFExpr e
  | .call _ _      => false
  | .callPtr _ _   => false
  | .callNp _ _    => false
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
  | .badCall _ _ args => args.all coreNFExpr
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
  | .intlit _ _ _ | .fltlit _ _ => .ok ()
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
          (if libs.contains callee then (libSig? callee).map (·.2.length) else .none) with
    | .none => .error ⟨curLoc, .UnknownFunction callee fn⟩
    | .some arity =>
      -- a variadic one at least its fixed parameters (6.5.2.2p2)
      if args.length < arity || (!libVariadic callee && args.length != arity) then
        .error ⟨curLoc, .ArityMismatch callee arity args.length⟩
      else args.attach.forM
        (fun ⟨a, _⟩ => checkExpr funs libs scope constVars fn curLoc enumConsts enumTypes a)
  -- through a declaration without a prototype: no arity (C11 6.5.2.2p6)
  | .callNp callee args =>
    if !funs.contains callee then .error ⟨curLoc, .UnknownFunction callee fn⟩ else
    args.attach.forM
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
  | .badCall f _ args =>
    if !funs.contains f then .error ⟨curLoc, .UnknownFunction f fn⟩ else
    args.forM (checkExpr funs libs scope constVars fn curLoc enumConsts enumTypes) *> .ok scope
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
  | .decl _ _ _ | .obj _ _ _ | .ret _ | .exprstmt _ | .assign _ _ _ | .label _
  | .badCall _ _ _ => .ok ()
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
    -- a floating value unconverted only into its own floating type
    | .float w _, .float g _ =>
      if w == g then .ok () else .error ⟨curLoc, .ConversionMismatch fn site want got⟩
    | .float _ _, _ | _, .float _ _ =>
      .error ⟨curLoc, .ConversionMismatch fn site want got⟩
    | _, _ =>
      match resolveIntType enumTypes want, resolveIntType enumTypes got with
      | .ok w, .ok g => if w == g then .ok () else .error ⟨curLoc, .ConversionMismatch fn site want got⟩
      | _, _         => .error ⟨curLoc, .ConversionCheckFailed fn site⟩

-- checkConvArgsAt: args[i]'s type must equal params[i]'s type exactly, and
-- an argument past them its own type's promotion (C11 6.5.2.2p7)
private def checkConvArgsAt (ctx : TyCtx) (enumConsts : List String) (enumTypes : List CEnumDef)
    (fn : String) (curLoc : Option Loc) (callee : String) :
    List Param → List CExpr → Nat → Except (Located ValidationError) Unit
  | [], [], _ => .ok ()
  | p :: ps, a :: as', i =>
    checkConvExpr ctx enumConsts enumTypes fn s!"arg{i}:{callee}" curLoc p.ty a *>
    checkConvArgsAt ctx enumConsts enumTypes fn curLoc callee ps as' (i + 1)
  | [], a :: as', i =>
    (match typeOf ctx enumConsts enumTypes a with
     | .ok t    => checkConvExpr ctx enumConsts enumTypes fn s!"arg{i}:{callee}" curLoc (argPromote t) a
     | .error _ => .error ⟨curLoc, .ConversionCheckFailed fn s!"arg{i}:{callee}"⟩) *>
    checkConvArgsAt ctx enumConsts enumTypes fn curLoc callee [] as' (i + 1)
  | _, [], _ => .ok ()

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
  | .brk | .label _ | .goto _ _ | .contin | .badCall _ _ _ => .ok ()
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
    funs.toList.map (fun (n, f) => (fnObj n, fnType f)) ++ libObjs prog.libs
  let sctx : TyCtx := { vars := statics, funcs := funs.toList, lits := prog.lits, libs := prog.libs }
  prog.statics.forM (fun s => match s.init with
    | some (.agg _ items) => items.forM fun (_, _, _, lty, e) =>
        checkConvSite sctx enumConsts enumTypes s.name "init" s.loc lty e
    | some e => checkConvSite sctx enumConsts enumTypes s.name "init" s.loc s.ty e
    | none => .ok ()) *>
  prog.functions.forM fun f =>
    let varTypes := f.params.map (fun p => (p.name, p.ty)) ++ f.body.flatMap declaredTypes ++ statics
    -- a format's literal (checkFormat)
    let ctx : TyCtx := { vars := varTypes, funcs := funs.toList, lits := prog.lits, libs := prog.libs }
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
  let fnNames     := funs.toList.map (·.1) ++ libs.filter (libFnType? · |>.isSome)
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
-- integer constant expression (6.6p6) or an arithmetic constant
-- expression (6.6p8) for an arithmetic type, a null pointer constant or an
-- address constant for a pointer (6.6p7, p9)
private def constOf (ctx : TyCtx) (sn : List String) (enums : List CEnumDef) (ty : CType) (e : CExpr) : Bool :=
  -- a sizeof the importer left unfolded has an operand in error
  let left := ((mapE (m := StateM Bool) (fun x => do
    if let .sizeofExpr _ := x then set true
    pure x) e).run false).2
  match ty with
  -- an address constant here is still a constant, and so is a sizeof left
  -- unfolded; the type checker says why it does not fit
  | .scalar _ _ | .enum _ _ | .float _ _ =>
      (constValue enums e).isSome || arithConst enums ty e || addrConst ctx sn enums e || left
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
  -- C11 7.1.3: a library function's name is reserved
  prog.functions.forM (fun f =>
    if (libSig? f.name).isSome then .error ⟨f.loc, .ReservedFunction f.name⟩ else .ok ())
  -- C11 5.1.2.2.1p1: main's two forms, or their equivalents
  prog.functions.forM (fun f =>
    let ok := f.ret == .scalar ⟨true, .int_⟩ false && match f.params.map (stripTopConst ·.ty) with
      | [] | [.scalar ⟨true, .int_⟩ false, .ptr (.ptr (.scalar ⟨_, .plainChar_⟩ false) false) false] => true
      | _ => false
    if f.name != "main" || ok then .ok () else .error ⟨f.loc, .BadMain⟩)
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
  let fns := prog.functions.map (fun f => (fnObj f.name, fnType f)) ++ libObjs prog.libs
  let ctx : TyCtx := { vars := prog.statics.map (fun s => (s.name, s.ty)) ++ fns,
                       funcs := funs.toList, lits := prog.lits, structs := prog.structs,
                       libs := prog.libs }
  -- not the library's: errno is no address constant (7.5p2)
  let sn := (prog.statics.filter (!·.lib)).map (·.name) ++ prog.functions.map (·.name) ++
    prog.libs.filter (libFnType? · |>.isSome) ++ fns.map (·.1)
  prog.statics.forM (fun s =>
    if funs.contains s.name || (names.filter (· == s.name)).length > 1
    then .error ⟨s.loc, .DuplicateStatic s.name⟩
    else if !s.redecls.all (compatible enumTypes s.ty)
    then .error ⟨s.loc, .ConflictingTypes s.name⟩
    else checkCType enumTypes s.name s.loc s.ty *>
      if constInit ctx sn enumTypes s then .ok ()
      else .error ⟨s.loc, .NotConstantInit s.name⟩)
  -- C11 6.7p4, 6.2.7p2: every declaration of a function has a compatible type
  prog.functions.forM (fun f =>
    if f.redecls.all (compatible enumTypes (fnType f)) then .ok ()
    else .error ⟨f.loc, .ConflictingTypes f.name⟩)
  -- 6.7.6.3p15: one without a prototype, with the result and parameters
  -- the default argument promotions leave as they are
  prog.functions.forM (fun f =>
    if f.npRets.isEmpty || f.npRets.all (compatible enumTypes f.ret) &&
        f.params.all fun p =>
          compatible enumTypes (argPromote (stripTopConst p.ty)) (stripTopConst p.ty)
    then .ok ()
    else .error ⟨f.loc, .ConflictingTypes f.name⟩)
  let _ ← prog.functions.mapM (validateFunc funs prog.libs enumConsts enumTypes prog.statics)
  return { prog, funs }

-- direct callees, as checkExpr walks; an unseq call entry skipped
def callsE : CExpr → List String
  | .intlit _ _ _ | .fltlit _ _ | .var _ | .enumConst _ => []
  | .call f args | .callNp f args => f :: args.attach.flatMap fun ⟨a, _⟩ => callsE a
  | .binop _ l r | .comma l r | .index l r | .assign _ l r => callsE l ++ callsE r
  | .ternary c t f => callsE c ++ callsE t ++ callsE f
  | .unop _ e | .incdec _ _ e | .cast _ e | .addrOf e | .deref e | .sizeofExpr e
  | .member e _ _ | .field e _ _ _ | .bitfield e _ _ _ _ _ | .quiet e => callsE e
  | .callPtr fe args => callsE fe ++ args.attach.flatMap fun ⟨a, _⟩ => callsE a
  | .initList items | .compound _ items => items.attach.flatMap fun ⟨(_, e), _⟩ => callsE e
  | .agg _ items => items.attach.flatMap fun ⟨(_, _, _, _, e), _⟩ => callsE e
  | .unseq a b =>
      (a.attach.flatMap fun ⟨(g, _, lv), _⟩ => callsE g ++ if callEntry lv then [] else callsE lv) ++
      (b.attach.flatMap fun ⟨(g, _, lv), _⟩ => callsE g ++ if callEntry lv then [] else callsE lv)
termination_by e => sizeOf e
decreasing_by all_goals first
  | decreasing_tactic
  | (have := List.sizeOf_lt_of_mem ‹_ ∈ _›; simp only [Prod.mk.sizeOf_spec] at this; simp_wf; omega)

-- variables read, as checkExpr walks
def varsE : CExpr → List String
  | .var n => [n]
  | .intlit _ _ _ | .fltlit _ _ | .enumConst _ => []
  | .call _ args | .callNp _ args => args.attach.flatMap fun ⟨a, _⟩ => varsE a
  | .binop _ l r | .comma l r | .index l r | .assign _ l r => varsE l ++ varsE r
  | .ternary c t f => varsE c ++ varsE t ++ varsE f
  | .unop _ e | .incdec _ _ e | .cast _ e | .addrOf e | .deref e | .sizeofExpr e
  | .member e _ _ | .field e _ _ _ | .bitfield e _ _ _ _ _ | .quiet e => varsE e
  | .callPtr fe args => varsE fe ++ args.attach.flatMap fun ⟨a, _⟩ => varsE a
  | .initList items | .compound _ items => items.attach.flatMap fun ⟨(_, e), _⟩ => varsE e
  | .agg _ items => items.attach.flatMap fun ⟨(_, _, _, _, e), _⟩ => varsE e
  | .unseq a b =>
      (a.attach.flatMap fun ⟨(g, _, lv), _⟩ => varsE g ++ if callEntry lv then [] else varsE lv) ++
      (b.attach.flatMap fun ⟨(g, _, lv), _⟩ => varsE g ++ if callEntry lv then [] else varsE lv)
termination_by e => sizeOf e
decreasing_by all_goals first
  | decreasing_tactic
  | (have := List.sizeOf_lt_of_mem ‹_ ∈ _›; simp only [Prod.mk.sizeOf_spec] at this; simp_wf; omega)

-- direct callees, as checkStmt walks; no case label
def callsS : CStmt → List String
  | .decl _ _ init | .obj _ _ init => init.elim [] callsE
  | .assign _ l r => callsE l ++ callsE r
  | .ite c thn els =>
      callsE c ++ thn.attach.flatMap (fun ⟨s, _⟩ => callsS s) ++
      (match els with
       | .none    => []
       | .some ls => ls.attach.flatMap (fun ⟨s, _⟩ => callsS s))
  | .whl c body | .dowhile c body => callsE c ++ body.attach.flatMap (fun ⟨s, _⟩ => callsS s)
  | .for_ ini c st body =>
      (match ini with | .none => [] | .some s => callsS s) ++ c.elim [] callsE ++
      (match st with | .none => [] | .some s => callsS s) ++
      body.attach.flatMap (fun ⟨s, _⟩ => callsS s)
  | .switch e cases =>
      callsE e ++ cases.attach.flatMap (fun ⟨c, _⟩ =>
        match c with
        | .mk _ body => body.attach.flatMap (fun ⟨s, _⟩ => callsS s))
  | .brk | .label _ | .goto _ _ | .contin => []
  | .badCall f _ args => f :: args.flatMap callsE
  | .ret v => v.elim [] callsE
  | .exprstmt e => callsE e
  | .block body => body.attach.flatMap (fun ⟨s, _⟩ => callsS s)
  | .codeLoc _ s => callsS s
termination_by s => sizeOf s
decreasing_by
  all_goals first
    | (have h1 := List.sizeOf_lt_of_mem ‹_ ∈ (_ : List CStmt)›
       have h2 := List.sizeOf_lt_of_mem ‹_ ∈ (_ : List CCase)›
       simp at h1 h2 ⊢; omega)
    | (have h := List.sizeOf_lt_of_mem ‹_ ∈ (_ : List CStmt)›; simp at h ⊢; omega)
    | simp_wf; omega

-- variables read, as checkStmt walks
def varsS : CStmt → List String
  | .decl _ _ init | .obj _ _ init => init.elim [] varsE
  | .assign _ l r => varsE l ++ varsE r
  | .ite c thn els =>
      varsE c ++ thn.attach.flatMap (fun ⟨s, _⟩ => varsS s) ++
      (match els with
       | .none    => []
       | .some ls => ls.attach.flatMap (fun ⟨s, _⟩ => varsS s))
  | .whl c body | .dowhile c body => varsE c ++ body.attach.flatMap (fun ⟨s, _⟩ => varsS s)
  | .for_ ini c st body =>
      (match ini with | .none => [] | .some s => varsS s) ++ c.elim [] varsE ++
      (match st with | .none => [] | .some s => varsS s) ++
      body.attach.flatMap (fun ⟨s, _⟩ => varsS s)
  | .switch e cases =>
      varsE e ++ cases.attach.flatMap (fun ⟨c, _⟩ =>
        match c with
        | .mk _ body => body.attach.flatMap (fun ⟨s, _⟩ => varsS s))
  | .brk | .label _ | .goto _ _ | .contin => []
  | .badCall _ _ args => args.flatMap varsE
  | .ret v => v.elim [] varsE
  | .exprstmt e => varsE e
  | .block body => body.attach.flatMap (fun ⟨s, _⟩ => varsS s)
  | .codeLoc _ s => varsS s
termination_by s => sizeOf s
decreasing_by
  all_goals first
    | (have h1 := List.sizeOf_lt_of_mem ‹_ ∈ (_ : List CStmt)›
       have h2 := List.sizeOf_lt_of_mem ‹_ ∈ (_ : List CCase)›
       simp at h1 h2 ⊢; omega)
    | (have h := List.sizeOf_lt_of_mem ‹_ ∈ (_ : List CStmt)›; simp at h ⊢; omega)
    | simp_wf; omega

-- names a for step declares, which checkStmt scopes and declaredNames
-- does not list
def stepNames : CStmt → List String
  | .ite _ thn els =>
      thn.attach.flatMap (fun ⟨s, _⟩ => stepNames s) ++
      (match els with
       | .none    => []
       | .some ls => ls.attach.flatMap (fun ⟨s, _⟩ => stepNames s))
  | .whl _ body | .dowhile _ body => body.attach.flatMap (fun ⟨s, _⟩ => stepNames s)
  | .for_ ini _ st body =>
      (match ini with | .none => [] | .some s => stepNames s) ++
      (match st with | .none => [] | .some s => declaredNames s ++ stepNames s) ++
      body.attach.flatMap (fun ⟨s, _⟩ => stepNames s)
  | .switch _ cases =>
      cases.attach.flatMap (fun ⟨c, _⟩ =>
        match c with
        | .mk _ body => body.attach.flatMap (fun ⟨s, _⟩ => stepNames s))
  | .block body => body.attach.flatMap (fun ⟨s, _⟩ => stepNames s)
  | .codeLoc _ s => stepNames s
  | _ => []
termination_by s => sizeOf s
decreasing_by
  all_goals first
    | (have h1 := List.sizeOf_lt_of_mem ‹_ ∈ (_ : List CStmt)›
       have h2 := List.sizeOf_lt_of_mem ‹_ ∈ (_ : List CCase)›
       simp at h1 h2 ⊢; omega)
    | (have h := List.sizeOf_lt_of_mem ‹_ ∈ (_ : List CStmt)›; simp at h ⊢; omega)
    | simp_wf; omega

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

-- argv's strings (5.1.2.2.1p2): a char array each, its bytes and a null,
-- placed as placeArray places one, then the array of their addresses and
-- a null pointer, its array type its effective type; each block writable
private def placeStrings (m : Mem) (it : IntType) (ss : List (List UInt8)) : Option (Mem × Ptr) := do
  let (m, ps) ← ss.foldlM (fun (m, ps) s => do
    let (m, q) ← placeArray m it ((s ++ [0]).map fun (b : UInt8) => Value.int ⟨false, .char_⟩ b.toNat).toArray
    return (m, ps ++ [q])) (m, [])
  let pt : CType := .ptr (.scalar it false) false
  let ty : CType := .array pt (ps.length + 1)
  let (m, b) ← alloc m (typeSize ty) (objAlign ty)
  let m := setEffTy m b 0 ty
  let p := objPtr m b
  let m ← (ps ++ [(⟨0, none⟩ : Ptr)]).zipIdx.foldlM (fun m (q, i) =>
    (store m ⟨p.addr + i * typeSize pt, p.prov⟩ (.ptr q)).toOption) m
  return (m, p)

-- objects with static storage (C11 6.2.4p3), set up before the run: a
-- block each, all its bytes zero (6.7.9p10), then each initializer's value;
-- a const one read-only after. then a block for each function, a declared
-- library one's too (libObjs), whose address the program takes, under its
-- fnObj name, the address its
-- designator is (6.3.2.1p4): one byte, as nothing C defines reads a
-- function's bytes and a size keeps two functions' addresses apart, and
-- read-only, so a store into it traps as a store into code faults; after
-- the statics', so none of theirs moves, and none for a function no
-- expression names, so a program without a designator starts as before;
-- in the one map before any initializer runs, so one may take its address.
-- last, a block for each standard stream the program names (7.21.1p3),
-- one read-only byte, as a function's, its address in the stream's
-- pointer object; with each stream's number
def initStatics (ss : List CStatic) (fs : List CFunc) (libs : List String) :
    Except InitError (Mem × Std.HashMap String (CType × BlockId) × List (Nat × BlockId)) := do
  let objs : Std.HashSet String := .ofList (fs.map (fnObj ·.name) ++ (libObjs libs).map (·.1))
  let see (e : CExpr) : StateM (List String) CExpr := do
    if let .var n := e then if objs.contains n then modify (n :: ·)
    pure e
  let named := ((fs.forM fun f => f.body.forM fun s => discard (mapS see s)) *>
    ss.forM fun s => s.init.forM fun e => discard (mapE see e)).run [] |>.2
  let fs := fs.filter (fun f => named.contains (fnObj f.name))
  let ls := (libObjs libs).filter (named.contains ·.1)
  let some (m, os, ids) := allocObjs Mem.empty ∅
      (ss.map (fun s => (s.name, s.ty)) ++ fs.map (fun f => (fnObj f.name, fnType f)) ++ ls)
    | throw .OutOfMemory
  let env : Env := { scalars := ∅, objs := os, fold := true }
  let m ← (ss.zip ids).foldlM (fun m (s, b) => do
    let at_ (r : Except Trap Mem) := r.mapError (.StaticTrap s)
    let m ← at_ ((storeBytes m (objPtr m b) (List.replicate (typeSize s.ty) (.byte 0))).mapError memTrap)
    let m ← match s.init with
      | none   => pure m
      | some e => at_ (do storeVal m (objPtr m b) (← evalExpr m env e))
    -- a string literal's: a write is its own trap (6.4.5p7)
    return if s.lit.isSome then setLiteral m b else if topConst s.ty then setReadOnly m b else m) m
  -- a function's block: read-only, as its code is
  let m := (ids.drop ss.length).foldl setReadOnly m
  let (m, strs) ← (ss.zip ids).foldlM (fun (m, strs) (s, b) => do
    let some n := s.stream | return (m, strs)
    let some (m, fb) := alloc m 1 1 | throw .OutOfMemory
    let m ← (storeVal m (objPtr m b) (.ptr (.struct "__file" 0 0 false) (objPtr m fb))).mapError (.StaticTrap s)
    return (setReadOnly m fb, strs ++ [(n, fb)])) (m, [])
  return (m, os, strs)

-- a static's initializer that traps would in every run, before it starts:
-- rejected (out of memory is a run's outcome, not a program's error)
def checkStatics (prog : CProgram) : Except (Located ValidationError) Unit :=
  match initStatics prog.statics prog.functions prog.libs with
  | .error (.StaticTrap s t) => .error ⟨s.loc, .StaticInitTrap s.name t⟩
  | _ => .ok ()

-- initConfig: build starting Config for a validated program's entry function;
-- a scalar Arg binds its parameter, and an array Arg is placed in memory
-- for a pointer-to-integer parameter (C11 6.7.6.3p7); detect selects
-- detection mode (ADR 0017); stdin is the bytes the run reads
def initConfig (vp : ValidatedProgram) (fn : String) (args : List Arg) (detect : Bool := false)
    (stdin : List UInt8 := []) : Except InitError Config := do
  let f ← match vp.funs.get? fn with
    | .none   => .error (.NoSuchFunction fn)
    | .some f => .ok f
  if args.length ≠ f.params.length then
    .error (.ArgCountMismatch f.params.length args.length)
  let (mem0, statics, strs) ← initStatics vp.prog.statics vp.prog.functions vp.prog.libs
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
      | .ptr pt@(.ptr (.scalar it _) _) _, .strings ss =>
          match placeStrings m it ss with
          | some (m, q) => .ok (sc.insert p.name (.some (.ptr pt q)), m)
          | none        => .error .OutOfMemory
      | _, .scalar v => .ok (sc.insert p.name (.some v), m)
      | _, .array _ | _, .strings _ => .error (.ArgTypeMismatch p.name))
    ((∅ : Std.HashMap String (Option Value)), mem0)
  -- each function's block, by the function it holds, a library one's too
  let fns := (vp.prog.functions.map (·.name) ++ vp.prog.libs).foldl (fun m n =>
    match statics[fnObj n]? with
    | some (_, b) => m.insert b n
    | none        => m) ∅
  -- each stream's block, by its number
  let files := strs.foldl (fun m (n, b) => m.insert b n) ∅
  return { cont := .seq f.body .stop, env := { scalars, objs := statics, detect }, calls := [],
           funcs := vp.funs, fns, mem, statics, entry := fn, io := { stdin }, files }

-- main's arguments (5.1.2.2.1p2): none for a main without parameters,
-- else argc and argv's strings, argv[0] ./driver and then argv, as UTF-8
def mainArgs (f : CFunc) (argv : List String) : List Arg :=
  if f.params.isEmpty then [] else
  let ss := "./driver" :: argv
  [.scalar (.int ⟨true, .int_⟩ ss.length), .strings (ss.map (·.toUTF8.toList))]

private theorem bind_ok {ε α β : Type} {x : Except ε α} {f : α → Except ε β} {b : β}
    (h : x >>= f = .ok b) : ∃ a, x = .ok a ∧ f a = .ok b := by
  cases x with
  | error e => cases h
  | ok a => exact ⟨a, rfl, h⟩

private theorem seq_ok {ε α β : Type} {x : Except ε α} {y : Except ε β} {b : β}
    (h : (x *> y) = .ok b) : (∃ a, x = .ok a) ∧ y = .ok b := by
  cases x with
  | error e => cases h
  | ok a => exact ⟨⟨a, rfl⟩, h⟩

private theorem forM_ok {ε α : Type} {l : List α} {g : α → Except ε PUnit}
    (h : l.forM g = .ok ()) : ∀ a ∈ l, g a = .ok () := by
  induction l with
  | nil => simp
  | cons a l ih =>
    simp only [List.forM_eq_forM, List.forM_cons] at h
    obtain ⟨⟨⟩, ha, h⟩ := bind_ok h
    intro b hb
    rcases List.mem_cons.mp hb with rfl | hb
    · exact ha
    · exact ih h b hb

private theorem foldlM_ok {ε α β : Type} {l : List α} {f : β → α → Except ε β}
    (P : β → Prop) (Q : α → Prop) (hf : ∀ a ∈ l, ∀ b b', P b → f b a = .ok b' → P b' ∧ Q a) :
    ∀ b b', P b → l.foldlM f b = .ok b' → P b' ∧ ∀ a ∈ l, Q a := by
  induction l with
  | nil =>
    intro b b' hb h
    simp only [List.foldlM_nil] at h
    cases h; exact ⟨hb, by simp⟩
  | cons a l ih =>
    intro b b' hb h
    simp only [List.foldlM_cons] at h
    obtain ⟨c, hc, h⟩ := bind_ok h
    obtain ⟨pc, qa⟩ := hf a List.mem_cons_self b c hb hc
    obtain ⟨pb', ql⟩ := ih (fun a ha => hf a (List.mem_cons_of_mem _ ha)) c b' pc h
    exact ⟨pb', fun x hx => (List.mem_cons.mp hx).elim (fun e => e ▸ qa) (ql x)⟩

-- a checked expression's calls and variables resolve
private theorem checkExpr_ok {funs : Std.HashMap String CFunc} {libs scope cv : List String}
    {fn : String} {loc : Option Loc} {ec : List String} {et : List CEnumDef} (e : CExpr)
    (h : checkExpr funs libs scope cv fn loc ec et e = .ok ()) :
    (∀ g ∈ callsE e, funs.contains g ∨ (libs.contains g ∧ (libSig? g).isSome)) ∧
    ∀ x ∈ varsE e, x ∈ scope := by
  match e, h with
  | .intlit _ _ _, _ | .fltlit _ _, _ | .enumConst _, _ => simp [callsE, varsE]
  | .var n, h =>
    simp only [checkExpr] at h
    split at h
    · simp_all [callsE, varsE]
    · cases h
  | .binop _ l r, h | .comma l r, h | .index l r, h =>
    simp only [checkExpr] at h
    obtain ⟨⟨⟨⟩, hl⟩, hr⟩ := seq_ok h
    have := checkExpr_ok l hl
    have := checkExpr_ok r hr
    simp only [callsE, varsE, List.mem_append]; grind
  | .call callee args, h =>
    simp only [checkExpr] at h
    split at h
    · cases h
    · rename_i arity heq
      split at h
      · cases h
      · have ih := fun a (ha : a ∈ args) => checkExpr_ok a (forM_ok h ⟨a, ha⟩ (List.mem_attach _ _))
        have hc : funs.contains callee ∨ (libs.contains callee ∧ (libSig? callee).isSome) := by
          cases hg : funs.get? callee with
          | some _ =>
            left; simp only [Std.HashMap.get?_eq_getElem?] at hg
            rw [Std.HashMap.contains_eq_isSome_getElem?, hg]; rfl
          | none =>
            simp only [hg, Option.map_none] at heq
            split at heq
            · obtain ⟨a, ha, -⟩ := Option.map_eq_some_iff.mp heq
              exact .inr ⟨‹_›, by simp [ha]⟩
            · cases heq
        simp only [callsE, varsE, List.mem_cons, List.mem_flatMap, List.mem_attach, true_and,
          Subtype.exists, exists_prop]
        grind
  | .callNp callee args, h =>
    simp only [checkExpr] at h
    split at h
    · cases h
    · rename_i hc
      have ih := fun a (ha : a ∈ args) => checkExpr_ok a (forM_ok h ⟨a, ha⟩ (List.mem_attach _ _))
      simp only [Bool.not_eq_true', Bool.not_eq_false] at hc
      simp only [callsE, varsE, List.mem_cons, List.mem_flatMap, List.mem_attach, true_and,
        Subtype.exists, exists_prop]
      grind
  | .callPtr fe args, h =>
    simp only [checkExpr] at h
    obtain ⟨⟨⟨⟩, hf⟩, h⟩ := seq_ok h
    have := checkExpr_ok fe hf
    have ih := fun a (ha : a ∈ args) => checkExpr_ok a (forM_ok h ⟨a, ha⟩ (List.mem_attach _ _))
    simp only [callsE, varsE, List.mem_append, List.mem_flatMap, List.mem_attach, true_and,
      Subtype.exists, exists_prop]
    grind
  | .unop _ x, h | .addrOf x, h | .deref x, h | .sizeofExpr x, h | .member x _ _, h
  | .field x _ _ _, h | .bitfield x _ _ _ _ _, h | .quiet x, h =>
    simp only [checkExpr] at h
    have := checkExpr_ok x h
    simpa only [callsE, varsE] using this
  | .incdec _ _ x, h | .cast _ x, h =>
    rw [checkExpr.eq_def] at h; dsimp only at h
    obtain ⟨-, h⟩ := seq_ok h
    have := checkExpr_ok x h
    simpa only [callsE, varsE] using this
  | .ternary c t f, h =>
    simp only [checkExpr] at h
    obtain ⟨⟨_, h1⟩, h2⟩ := seq_ok h
    obtain ⟨⟨⟨⟩, h0⟩, h1⟩ := seq_ok h1
    have := checkExpr_ok c h0
    have := checkExpr_ok t h1
    have := checkExpr_ok f h2
    simp only [callsE, varsE, List.mem_append]; grind
  | .assign _ l r, h =>
    rw [checkExpr.eq_def] at h; dsimp only at h
    obtain ⟨⟨_, h1⟩, h2⟩ := seq_ok h
    obtain ⟨-, h1⟩ := seq_ok h1
    have := checkExpr_ok l h1
    have := checkExpr_ok r h2
    simp only [callsE, varsE, List.mem_append]; grind
  | .initList items, h =>
    simp only [checkExpr] at h
    have ih := fun d x (hx : (d, x) ∈ items) =>
      checkExpr_ok x (forM_ok h ⟨(d, x), hx⟩ (List.mem_attach _ _))
    simp only [callsE, varsE, List.mem_flatMap, List.mem_attach, true_and,
      Subtype.exists, exists_prop, Prod.exists]
    grind
  | .compound _ items, h =>
    simp only [checkExpr] at h
    obtain ⟨-, h⟩ := seq_ok h
    have ih := fun d x (hx : (d, x) ∈ items) =>
      checkExpr_ok x (forM_ok h ⟨(d, x), hx⟩ (List.mem_attach _ _))
    simp only [callsE, varsE, List.mem_flatMap, List.mem_attach, true_and,
      Subtype.exists, exists_prop, Prod.exists]
    grind
  | .agg _ items, h =>
    simp only [checkExpr] at h
    have ih := fun d o b t x (hx : (d, o, b, t, x) ∈ items) =>
      checkExpr_ok x (forM_ok h ⟨(d, o, b, t, x), hx⟩ (List.mem_attach _ _))
    simp only [callsE, varsE, List.mem_flatMap, List.mem_attach, true_and,
      Subtype.exists, exists_prop, Prod.exists]
    grind
  | .unseq a b, h =>
    simp only [checkExpr] at h
    obtain ⟨⟨⟨⟩, ha⟩, hb⟩ := seq_ok h
    have iha := fun g w lv (hx : (g, w, lv) ∈ a) =>
      let h := seq_ok (forM_ok ha ⟨(g, w, lv), hx⟩ (List.mem_attach _ _))
      (⟨checkExpr_ok g (by obtain ⟨⟨⟨⟩, h⟩, -⟩ := h; exact h),
        fun (hc : callEntry lv = false) => checkExpr_ok lv (by simpa [hc] using h.2)⟩ :
        _ ∧ (callEntry lv = false → _))
    have ihb := fun g w lv (hx : (g, w, lv) ∈ b) =>
      let h := seq_ok (forM_ok hb ⟨(g, w, lv), hx⟩ (List.mem_attach _ _))
      (⟨checkExpr_ok g (by obtain ⟨⟨⟨⟩, h⟩, -⟩ := h; exact h),
        fun (hc : callEntry lv = false) => checkExpr_ok lv (by simpa [hc] using h.2)⟩ :
        _ ∧ (callEntry lv = false → _))
    simp only [callsE, varsE, List.mem_append, List.mem_flatMap, List.mem_attach, true_and,
      Subtype.exists, exists_prop, Prod.exists]
    grind
termination_by sizeOf e
decreasing_by all_goals first
  | decreasing_tactic
  | (have := List.sizeOf_lt_of_mem ‹_ ∈ _›; simp only [Prod.mk.sizeOf_spec] at this; simp_wf; omega)

-- the objects a block allocates it declares
mutual
private theorem stmtObjs_sub : ∀ (s : CStmt) (p : String × CType),
    p ∈ stmtObjs s → p ∈ declaredTypes s
  | .obj _ _ _, _, h => by simpa [stmtObjs, declaredTypes] using h
  | .ite _ t none, p, h => by
    simp only [stmtObjs] at h
    obtain ⟨s, hs, hp⟩ := blockObjs_sub t p h
    simp only [declaredTypes, List.mem_append, List.mem_flatMap, List.mem_attach, true_and,
      Subtype.exists, exists_prop, List.not_mem_nil, or_false]
    exact ⟨s, hs, hp⟩
  | .ite _ t (some e), p, h => by
    simp only [stmtObjs, List.mem_append] at h
    simp only [declaredTypes, List.mem_append, List.mem_flatMap, List.mem_attach, true_and,
      Subtype.exists, exists_prop]
    rcases h with h | h
    · obtain ⟨s, hs, hp⟩ := blockObjs_sub t p h
      exact .inl ⟨s, hs, hp⟩
    · obtain ⟨s, hs, hp⟩ := blockObjs_sub e p h
      exact .inr ⟨s, hs, hp⟩
  | .whl _ b, p, h => by
    simp only [stmtObjs] at h
    obtain ⟨s, hs, hp⟩ := blockObjs_sub b p h
    simp only [declaredTypes, List.mem_flatMap, List.mem_attach, true_and, Subtype.exists,
      exists_prop]
    exact ⟨s, hs, hp⟩
  | .codeLoc _ s, p, h => by
    simp only [stmtObjs] at h
    simpa only [declaredTypes] using stmtObjs_sub s p h
  | .decl _ _ _, _, h | .assign _ _ _, _, h | .dowhile _ _, _, h | .for_ _ _ _ _, _, h
  | .switch _ _, _, h | .brk, _, h | .label _, _, h | .goto _ _, _, h | .contin, _, h
  | .badCall _ _ _, _, h | .ret _, _, h | .exprstmt _, _, h | .block _, _, h => by
    simp [stmtObjs] at h

private theorem blockObjs_sub : ∀ (l : List CStmt) (p : String × CType),
    p ∈ blockObjs l → ∃ s ∈ l, p ∈ declaredTypes s
  | [], _, h => by simp [blockObjs] at h
  | s :: l, p, h => by
    simp only [blockObjs, List.mem_append] at h
    rcases h with h | h
    · exact ⟨s, List.mem_cons_self, stmtObjs_sub s p h⟩
    · obtain ⟨s', hs, hp⟩ := blockObjs_sub l p h
      exact ⟨s', List.mem_cons_of_mem _ hs, hp⟩
end

-- a body's statements, each checked in the scope the one before leaves
private theorem body_ok {ε : Type} {L : List String} {body : List CStmt}
    {f : List String → {s // s ∈ body} → Except ε (List String)} {R : CStmt → Prop}
    {scope sc : List String}
    (ih : ∀ s (hm : s ∈ body) b b', (∀ x ∈ b, x ∈ L) → f b ⟨s, hm⟩ = .ok b' →
      R s ∧ ∀ x ∈ b', x ∈ L)
    (hs : ∀ x ∈ scope, x ∈ L) (h : body.attach.foldlM f scope = .ok sc) :
    (∀ s ∈ body, R s) ∧ ∀ x ∈ sc, x ∈ L := by
  obtain ⟨p, q⟩ := foldlM_ok (fun b => ∀ x ∈ b, x ∈ L) (fun a => R a.1)
    (fun ⟨s, hm⟩ _ b b' hb hf => (ih s hm b b' hb hf).symm) scope sc hs h
  exact ⟨fun s hm => q ⟨s, hm⟩ (List.mem_attach _ _), p⟩

-- a checked statement's calls and variables resolve, and the scope after
-- it stays within L, given the names it declares are in L
private theorem checkStmt_ok {funs : Std.HashMap String CFunc} {libs cv : List String}
    {fn : String} {ec : List String} {et : List CEnumDef} {L : List String}
    (s : CStmt) (scope : List String) (loc : Option Loc) (sc : List String)
    (hs : ∀ x ∈ scope, x ∈ L) (hd : ∀ p ∈ declaredTypes s, p.1 ∈ L)
    (ht : ∀ x ∈ stepNames s, x ∈ L)
    (h : checkStmt funs libs scope cv fn loc ec et s = .ok sc) :
    ((∀ g ∈ callsS s, funs.contains g ∨ (libs.contains g ∧ (libSig? g).isSome)) ∧
      ∀ x ∈ varsS s, x ∈ L) ∧ ∀ x ∈ sc, x ∈ L := by
  match s, h with
  | .decl n ty init, h | .obj n ty init, h =>
    simp only [checkStmt] at h
    obtain ⟨⟨_, h1⟩, h2⟩ := seq_ok h
    obtain ⟨-, h1⟩ := seq_ok h1
    cases h2
    have hn : n ∈ L := hd (n, ty) (by simp [declaredTypes])
    cases init with
    | none => simp only [callsS, varsS, Option.elim]; grind
    | some e =>
      have := checkExpr_ok e h1
      simp only [callsS, varsS, Option.elim]; grind
  | .assign _ l r, h =>
    rw [checkStmt.eq_def] at h; dsimp only at h
    obtain ⟨⟨_, h1⟩, h2⟩ := seq_ok h
    cases h2
    obtain ⟨⟨_, h1⟩, h2⟩ := seq_ok h1
    obtain ⟨-, h1⟩ := seq_ok h1
    have := checkExpr_ok l h1
    have := checkExpr_ok r h2
    simp only [callsS, varsS, List.mem_append]; grind
  | .brk, h | .label _, h | .goto _ _, h | .contin, h =>
    simp only [checkStmt] at h
    cases h
    simp only [callsS, varsS]; grind
  | .exprstmt e, h =>
    simp only [checkStmt] at h
    obtain ⟨⟨⟨⟩, h1⟩, h2⟩ := seq_ok h
    cases h2
    have := checkExpr_ok e h1
    simp only [callsS, varsS]; grind
  | .ret v, h =>
    simp only [checkStmt] at h
    obtain ⟨⟨⟨⟩, h1⟩, h2⟩ := seq_ok h
    cases h2
    cases v with
    | none => simp only [callsS, varsS, Option.elim]; grind
    | some e =>
      have := checkExpr_ok e h1
      simp only [callsS, varsS, Option.elim]; grind
  | .badCall f _ args, h =>
    simp only [checkStmt] at h
    split at h
    · cases h
    · rename_i hc
      obtain ⟨⟨⟨⟩, h1⟩, h2⟩ := seq_ok h
      cases h2
      have ih := fun a (ha : a ∈ args) => checkExpr_ok a (forM_ok h1 a ha)
      simp only [Bool.not_eq_true', Bool.not_eq_false] at hc
      simp only [callsS, varsS, List.mem_cons, List.mem_flatMap]
      grind
  | .codeLoc l t, h =>
    simp only [checkStmt] at h
    simpa only [callsS, varsS] using
      checkStmt_ok t scope (some l) sc hs (fun p hp => hd p (by simp only [declaredTypes]; exact hp))
        (fun x hx => ht x (by simp only [stepNames]; exact hx)) h
  | .block body, h =>
    simp only [checkStmt] at h
    obtain ⟨⟨_, h1⟩, h2⟩ := seq_ok h
    cases h2
    have := body_ok (fun s hm b b' hb hf => checkStmt_ok s b loc b' hb
      (fun p hp => hd p (by simp only [declaredTypes]; exact List.mem_flatMap.mpr ⟨⟨s, hm⟩, List.mem_attach _ _, hp⟩))
      (fun x hx => ht x (by simp only [stepNames]; exact List.mem_flatMap.mpr ⟨⟨s, hm⟩, List.mem_attach _ _, hx⟩)) hf) hs h1
    simp only [callsS, varsS, List.mem_flatMap, List.mem_attach,
      true_and, Subtype.exists, exists_prop]
    grind
  | .ite e thn none, h =>
      rw [checkStmt.eq_def] at h
      dsimp only at h
      obtain ⟨⟨_, h1⟩, h2⟩ := seq_ok h
      cases h2
      obtain ⟨⟨_, h1⟩, h3⟩ := seq_ok h1
      obtain ⟨⟨⟨⟩, h0⟩, h1⟩ := seq_ok h1
      have := checkExpr_ok e h0
      have : ∀ x ∈ (stmtObjs (.ite e thn none)).map (·.1), x ∈ L :=
        fun x hx => by
          obtain ⟨p, hp, rfl⟩ := List.mem_map.mp hx
          exact hd p (stmtObjs_sub _ p hp)
      have := body_ok (fun s hm b b' hb hf => checkStmt_ok s b loc b' hb
        (fun p hp => hd p (by simp only [declaredTypes]; exact List.mem_append_left _ (List.mem_flatMap.mpr ⟨⟨s, hm⟩, List.mem_attach _ _, hp⟩)))
        (fun x hx => ht x (by simp only [stepNames]; exact List.mem_append_left _ (List.mem_flatMap.mpr ⟨⟨s, hm⟩, List.mem_attach _ _, hx⟩))) hf) hs h1
      simp only [callsS, varsS, List.mem_append, List.mem_flatMap, List.mem_attach,
      true_and, Subtype.exists, exists_prop]
      grind
  | .ite e thn (some ls), h =>
      rw [checkStmt.eq_def] at h
      dsimp only at h
      obtain ⟨⟨_, h1⟩, h2⟩ := seq_ok h
      cases h2
      obtain ⟨⟨_, h1⟩, h3⟩ := seq_ok h1
      obtain ⟨⟨⟨⟩, h0⟩, h1⟩ := seq_ok h1
      have := checkExpr_ok e h0
      have : ∀ x ∈ (stmtObjs (.ite e thn (some ls))).map (·.1), x ∈ L :=
        fun x hx => by
          obtain ⟨p, hp, rfl⟩ := List.mem_map.mp hx
          exact hd p (stmtObjs_sub _ p hp)
      have := body_ok (fun s hm b b' hb hf => checkStmt_ok s b loc b' hb
        (fun p hp => hd p (by simp only [declaredTypes]; exact List.mem_append_left _ (List.mem_flatMap.mpr ⟨⟨s, hm⟩, List.mem_attach _ _, hp⟩)))
        (fun x hx => ht x (by simp only [stepNames]; exact List.mem_append_left _ (List.mem_flatMap.mpr ⟨⟨s, hm⟩, List.mem_attach _ _, hx⟩))) hf) hs h1
      have := body_ok (fun s hm b b' hb hf => checkStmt_ok s b loc b' hb
        (fun p hp => hd p (by simp only [declaredTypes]; exact List.mem_append_right _ (List.mem_flatMap.mpr ⟨⟨s, hm⟩, List.mem_attach _ _, hp⟩)))
        (fun x hx => ht x (by simp only [stepNames]; exact List.mem_append_right _ (List.mem_flatMap.mpr ⟨⟨s, hm⟩, List.mem_attach _ _, hx⟩))) hf) hs h3
      simp only [callsS, varsS, List.mem_append, List.mem_flatMap, List.mem_attach,
      true_and, Subtype.exists, exists_prop]
      grind
  | .whl e body, h =>
    simp only [checkStmt] at h
    obtain ⟨⟨_, h1⟩, h2⟩ := seq_ok h
    cases h2
    obtain ⟨⟨⟨⟩, h0⟩, h1⟩ := seq_ok h1
    have := checkExpr_ok e h0
    have := body_ok (fun s hm b b' hb hf => checkStmt_ok s b loc b' hb
      (fun p hp => hd p (by simp only [declaredTypes]; exact List.mem_flatMap.mpr ⟨⟨s, hm⟩, List.mem_attach _ _, hp⟩))
      (fun x hx => ht x (by simp only [stepNames]; exact List.mem_flatMap.mpr ⟨⟨s, hm⟩, List.mem_attach _ _, hx⟩)) hf) hs h1
    simp only [callsS, varsS, List.mem_append, List.mem_flatMap, List.mem_attach,
      true_and, Subtype.exists, exists_prop]
    grind
  | .dowhile e body, h =>
    simp only [checkStmt] at h
    obtain ⟨⟨_, h1⟩, h2⟩ := seq_ok h
    cases h2
    obtain ⟨⟨_, h1⟩, h0⟩ := seq_ok h1
    have := checkExpr_ok e h0
    have := body_ok (fun s hm b b' hb hf => checkStmt_ok s b loc b' hb
      (fun p hp => hd p (by simp only [declaredTypes]; exact List.mem_flatMap.mpr ⟨⟨s, hm⟩, List.mem_attach _ _, hp⟩))
      (fun x hx => ht x (by simp only [stepNames]; exact List.mem_flatMap.mpr ⟨⟨s, hm⟩, List.mem_attach _ _, hx⟩)) hf) hs h1
    simp only [callsS, varsS, List.mem_append, List.mem_flatMap, List.mem_attach,
      true_and, Subtype.exists, exists_prop]
    grind
  | .switch e cases, h =>
    simp only [checkStmt] at h
    obtain ⟨⟨_, h1⟩, h2⟩ := seq_ok h
    cases h2
    obtain ⟨⟨⟨⟩, h0⟩, h1⟩ := seq_ok h1
    have := checkExpr_ok e h0
    obtain ⟨-, hc⟩ := foldlM_ok (fun b => ∀ x ∈ b, x ∈ L)
      (fun a => ∀ lbl body, a.1 = .mk lbl body → ∀ s ∈ body,
        (∀ g ∈ callsS s, funs.contains g ∨ (libs.contains g ∧ (libSig? g).isSome)) ∧
          ∀ x ∈ varsS s, x ∈ L)
      (fun ⟨c, hcm⟩ _ b b' hb hf => by
        cases c with
        | mk lbl body =>
          have := body_ok (fun s hm b b' hb hf => checkStmt_ok s b loc b' hb
            (fun p hp => hd p (by simp only [declaredTypes]; exact List.mem_flatMap.mpr ⟨⟨_, hcm⟩, List.mem_attach _ _, List.mem_flatMap.mpr ⟨⟨s, hm⟩, List.mem_attach _ _, hp⟩⟩))
            (fun x hx => ht x (by simp only [stepNames]; exact List.mem_flatMap.mpr ⟨⟨_, hcm⟩, List.mem_attach _ _, List.mem_flatMap.mpr ⟨⟨s, hm⟩, List.mem_attach _ _, hx⟩⟩)) hf) hb hf
          exact ⟨this.2, fun _ _ he => by cases he; exact this.1⟩) scope _ hs h1
    simp only [callsS, varsS, List.mem_append, List.mem_flatMap, List.mem_attach, true_and,
      Subtype.exists]
    refine ⟨⟨?_, ?_⟩, hs⟩
    · rintro g (hg | ⟨⟨lbl, body⟩, hm, hg⟩)
      · exact this.1 g hg
      · simp only [List.mem_flatMap, List.mem_attach, true_and, Subtype.exists, exists_prop] at hg
        obtain ⟨s, hm', hg⟩ := hg
        exact (hc ⟨_, hm⟩ (List.mem_attach _ _) lbl body rfl s hm').1 g hg
    · rintro x (hx | ⟨⟨lbl, body⟩, hm, hx⟩)
      · exact hs x (this.2 x hx)
      · simp only [List.mem_flatMap, List.mem_attach, true_and, Subtype.exists, exists_prop] at hx
        obtain ⟨s, hm', hx⟩ := hx
        exact (hc ⟨_, hm⟩ (List.mem_attach _ _) lbl body rfl s hm').2 x hx
  | .for_ (some ini) con (some stp) body, h =>
    simp only [checkStmt] at h
    obtain ⟨sc1, hi, h⟩ := bind_ok h
    obtain ⟨_, hc, h⟩ := bind_ok h
    obtain ⟨_, hst, h⟩ := bind_ok h
    obtain ⟨_, hbd, h⟩ := bind_ok h
    cases h
    have hi := checkStmt_ok ini scope loc sc1 hs
      (fun p hp => hd p (by simp only [declaredTypes]; exact List.mem_append_left _ (hp)))
      (fun x hx => ht x (by simp only [stepNames]; exact List.mem_append_left _ (List.mem_append_left _ (hx)))) hi
    have hst := checkStmt_ok stp sc1 loc _ hi.2
      (fun p hp => ht p.1 (by simp only [stepNames]; exact List.mem_append_left _ (List.mem_append_right _ (List.mem_append_left _ (List.mem_map_of_mem (f := (·.1)) hp)))))
      (fun x hx => ht x (by simp only [stepNames]; exact List.mem_append_left _ (List.mem_append_right _ (List.mem_append_right _ (hx))))) hst
    have := body_ok (fun s hm b b' hb hf => checkStmt_ok s b loc b' hb
      (fun p hp => hd p (by simp only [declaredTypes]; exact List.mem_append_right _ (List.mem_flatMap.mpr ⟨⟨s, hm⟩, List.mem_attach _ _, hp⟩)))
      (fun x hx => ht x (by simp only [stepNames]; exact List.mem_append_right _ (List.mem_flatMap.mpr ⟨⟨s, hm⟩, List.mem_attach _ _, hx⟩))) hf) hi.2 hbd
    cases con with
    | none =>
      simp only [callsS, varsS, Option.elim, List.mem_append, List.mem_flatMap, List.mem_attach,
      true_and, Subtype.exists, exists_prop]
      grind
    | some c =>
      have := checkExpr_ok c (by simpa only [Option.elim] using hc)
      simp only [callsS, varsS, Option.elim, List.mem_append, List.mem_flatMap, List.mem_attach,
      true_and, Subtype.exists, exists_prop]
      grind
  | .for_ (some ini) con none body, h =>
    simp only [checkStmt] at h
    obtain ⟨sc1, hi, h⟩ := bind_ok h
    obtain ⟨_, hc, h⟩ := bind_ok h
    obtain ⟨_, hbd, h⟩ := bind_ok h
    cases h
    have hi := checkStmt_ok ini scope loc sc1 hs
      (fun p hp => hd p (by simp only [declaredTypes]; exact List.mem_append_left _ (hp)))
      (fun x hx => ht x (by simp only [stepNames]; exact List.mem_append_left _ (List.mem_append_left _ (hx)))) hi
    have := body_ok (fun s hm b b' hb hf => checkStmt_ok s b loc b' hb
      (fun p hp => hd p (by simp only [declaredTypes]; exact List.mem_append_right _ (List.mem_flatMap.mpr ⟨⟨s, hm⟩, List.mem_attach _ _, hp⟩)))
      (fun x hx => ht x (by simp only [stepNames]; exact List.mem_append_right _ (List.mem_flatMap.mpr ⟨⟨s, hm⟩, List.mem_attach _ _, hx⟩))) hf) hi.2 hbd
    cases con with
    | none =>
      simp only [callsS, varsS, Option.elim, List.mem_append, List.mem_flatMap, List.mem_attach,
      true_and, Subtype.exists, exists_prop]
      grind
    | some c =>
      have := checkExpr_ok c (by simpa only [Option.elim] using hc)
      simp only [callsS, varsS, Option.elim, List.mem_append, List.mem_flatMap, List.mem_attach,
      true_and, Subtype.exists, exists_prop]
      grind
  | .for_ none con (some stp) body, h =>
    simp only [checkStmt] at h
    obtain ⟨⟨_, h1⟩, h2⟩ := seq_ok h
    cases h2
    obtain ⟨⟨_, h1⟩, hbd⟩ := seq_ok h1
    obtain ⟨⟨_, hc⟩, hst⟩ := seq_ok h1
    have hst := checkStmt_ok stp scope loc _ hs
      (fun p hp => ht p.1 (by simp only [stepNames]; exact List.mem_append_left _ (List.mem_append_right _ (List.mem_append_left _ (List.mem_map_of_mem (f := (·.1)) hp)))))
      (fun x hx => ht x (by simp only [stepNames]; exact List.mem_append_left _ (List.mem_append_right _ (List.mem_append_right _ (hx))))) hst
    have := body_ok (fun s hm b b' hb hf => checkStmt_ok s b loc b' hb
      (fun p hp => hd p (by simp only [declaredTypes]; exact List.mem_append_right _ (List.mem_flatMap.mpr ⟨⟨s, hm⟩, List.mem_attach _ _, hp⟩)))
      (fun x hx => ht x (by simp only [stepNames]; exact List.mem_append_right _ (List.mem_flatMap.mpr ⟨⟨s, hm⟩, List.mem_attach _ _, hx⟩))) hf) hs hbd
    cases con with
    | none =>
      simp only [callsS, varsS, Option.elim, List.mem_append, List.mem_flatMap, List.mem_attach,
      true_and, Subtype.exists, exists_prop]
      grind
    | some c =>
      have := checkExpr_ok c (by simpa only [Option.elim] using hc)
      simp only [callsS, varsS, Option.elim, List.mem_append, List.mem_flatMap, List.mem_attach,
      true_and, Subtype.exists, exists_prop]
      grind
  | .for_ none con none body, h =>
    simp only [checkStmt] at h
    obtain ⟨⟨_, h1⟩, h2⟩ := seq_ok h
    cases h2
    obtain ⟨⟨_, hc⟩, hbd⟩ := seq_ok h1
    have := body_ok (fun s hm b b' hb hf => checkStmt_ok s b loc b' hb
      (fun p hp => hd p (by simp only [declaredTypes]; exact List.mem_append_right _ (List.mem_flatMap.mpr ⟨⟨s, hm⟩, List.mem_attach _ _, hp⟩)))
      (fun x hx => ht x (by simp only [stepNames]; exact List.mem_append_right _ (List.mem_flatMap.mpr ⟨⟨s, hm⟩, List.mem_attach _ _, hx⟩))) hf) hs hbd
    cases con with
    | none =>
      simp only [callsS, varsS, Option.elim, List.mem_append, List.mem_flatMap, List.mem_attach,
      true_and, Subtype.exists, exists_prop]
      grind
    | some c =>
      have := checkExpr_ok c (by simpa only [Option.elim] using hc)
      simp only [callsS, varsS, Option.elim, List.mem_append, List.mem_flatMap, List.mem_attach,
      true_and, Subtype.exists, exists_prop]
      grind
termination_by sizeOf s
decreasing_by
  all_goals first
    | (have h1 := List.sizeOf_lt_of_mem ‹_ ∈ (_ : List CStmt)›
       have h2 := List.sizeOf_lt_of_mem ‹_ ∈ (_ : List CCase)›
       simp at h1 h2 ⊢; omega)
    | (have h := List.sizeOf_lt_of_mem ‹_ ∈ (_ : List CStmt)›; simp at h ⊢; omega)
    | (simp_wf; omega)

private theorem mapM_ok {ε α β : Type} {l : List α} {g : α → Except ε β} {r : List β}
    (h : l.mapM g = .ok r) : ∀ a ∈ l, ∃ b, g a = .ok b := by
  induction l generalizing r with
  | nil => simp
  | cons a l ih =>
    simp only [List.mapM_cons] at h
    obtain ⟨b, hb, h⟩ := bind_ok h
    obtain ⟨_, hl, -⟩ := bind_ok h
    intro x hx
    rcases List.mem_cons.mp hx with rfl | hx
    · exact ⟨b, hb⟩
    · exact ih hl x hx

-- the table holds the functions' names only
private theorem funs_names {fs : List CFunc} {funs : Std.HashMap String CFunc}
    (h : fs.foldlM (fun (m : Std.HashMap String CFunc) f => if m.contains f.name then
            (.error ⟨.none, .DuplicateFunction f.name⟩ : Except (Located ValidationError) _)
          else .ok (m.insert f.name f)) ∅ = .ok funs) :
    ∀ x, funs.contains x → x ∈ fs.map (·.name) := by
  refine (foldlM_ok (fun m => ∀ x, m.contains x → x ∈ fs.map (·.name)) (fun _ => True)
    (fun a ha b b' hb hf => ?_) ∅ funs (by simp) h).1
  split at hf
  · cases hf
  · cases hf
    refine ⟨fun x hx => ?_, trivial⟩
    rw [Std.HashMap.contains_insert] at hx
    rcases Bool.or_eq_true_iff.mp hx with hx | hx
    · rw [beq_iff_eq] at hx
      exact hx ▸ List.mem_map_of_mem ha
    · exact hb x hx

private theorem validate_ok {p : CProgram} {vp : ValidatedProgram} (h : validate p = .ok vp) :
    vp.prog = p ∧ (∀ x, vp.funs.contains x → x ∈ p.functions.map (·.name)) ∧
    ∀ f ∈ p.functions, validateFunc vp.funs p.libs (p.enums.flatMap fun e => e.members.map (·.1))
      p.enums p.statics f = .ok () := by
  unfold validate at h
  simp only [bind, Except.bind] at h
  split at h
  · cases h
  · rename_i funs hfold
    repeat' split at h
    all_goals cases h
    refine ⟨rfl, funs_names hfold, fun f hf => ?_⟩
    obtain ⟨⟨⟩, hv⟩ := mapM_ok ‹List.mapM _ _ = Except.ok _› f hf
    exact hv

-- a validated function's statements: their calls resolve, and the names
-- they read are its parameters, its locals, statics or functions
private theorem validateFunc_ok {funs : Std.HashMap String CFunc} {libs ec : List String}
    {et : List CEnumDef} {statics : List CStatic} {f : CFunc}
    (h : validateFunc funs libs ec et statics f = .ok ()) : ∀ s ∈ f.body,
      (∀ g ∈ callsS s, funs.contains g ∨ (libs.contains g ∧ (libSig? g).isSome)) ∧
      ∀ x ∈ varsS s, x ∈ f.params.map (·.name) ++ f.body.flatMap declaredNames ++
        f.body.flatMap stepNames ++ statics.map (·.name) ++
        (funs.toList.map (·.1) ++ libs.filter (libFnType? · |>.isSome)) ++
        (funs.toList.map (·.1) ++ libs.filter (libFnType? · |>.isSome)).map fnObj := by
  unfold validateFunc at h
  dsimp only at h
  split at h
  · cases h
  · cases h
  · obtain ⟨⟨_, h⟩, -⟩ := seq_ok h
    obtain ⟨-, h⟩ := seq_ok h
    refine (foldlM_ok (fun b => ∀ x ∈ b, x ∈ _) _ (fun s hs b b' hb hf =>
      (checkStmt_ok s b .none b' hb
        (fun p hp => List.mem_append_left _ (List.mem_append_left _ (List.mem_append_left _
          (List.mem_append_left _ (List.mem_append_right _
            (List.mem_flatMap.mpr ⟨s, hs, List.mem_map_of_mem (f := (·.1)) hp⟩))))))
        (fun x hx => List.mem_append_left _ (List.mem_append_left _ (List.mem_append_left _
          (List.mem_append_right _ (List.mem_flatMap.mpr ⟨s, hs, hx⟩))))) hf).symm)
      _ _ ?_ h).2
    intro x hx
    simp only [List.mem_append] at hx ⊢
    grind

-- a validated program is the program it validated
theorem validate_prog {p : CProgram} {vp : ValidatedProgram} (h : validate p = .ok vp) :
    vp.prog = p :=
  (validate_ok h).1

-- the function table: each direct call in a validated program names a
-- function the table holds, or a library function it declared
theorem validate_calls {p : CProgram} {vp : ValidatedProgram} (h : validate p = .ok vp)
    {f : CFunc} (hf : f ∈ p.functions) {g : String} (hg : g ∈ f.body.flatMap callsS) :
    vp.funs.contains g ∨ (p.libs.contains g ∧ (libSig? g).isSome) := by
  obtain ⟨s, hs, hg⟩ := List.mem_flatMap.mp hg
  exact (validateFunc_ok ((validate_ok h).2.2 f hf) s hs).1 g hg

-- the global table: each name an expression reads is a parameter, a
-- local, a static, a function or a function's object, a declared library
-- function's too
theorem validate_vars {p : CProgram} {vp : ValidatedProgram} (h : validate p = .ok vp)
    {f : CFunc} (hf : f ∈ p.functions) {x : String} (hx : x ∈ f.body.flatMap varsS) :
    x ∈ f.params.map (·.name) ++ f.body.flatMap declaredNames ++ f.body.flatMap stepNames ++
      p.statics.map (·.name) ++ p.functions.map (·.name) ++ p.functions.map (fnObj ·.name) ++
      p.libs.filter (libFnType? · |>.isSome) ++ (p.libs.filter (libFnType? · |>.isSome)).map fnObj := by
  obtain ⟨_, hn, hv⟩ := validate_ok h
  obtain ⟨s, hs, hx⟩ := List.mem_flatMap.mp hx
  have hk : ∀ y ∈ vp.funs.toList.map (·.1), y ∈ p.functions.map (·.name) := fun y hy => by
    have : y ∈ vp.funs.keys := by rw [← Std.HashMap.map_fst_toList_eq_keys]; exact hy
    exact hn y (Std.HashMap.mem_iff_contains.mp (Std.HashMap.mem_keys.mp this))
  have ho : x ∈ (vp.funs.toList.map (·.1)).map fnObj → x ∈ p.functions.map (fnObj ·.name) :=
    fun hx => by
      obtain ⟨y, hy, rfl⟩ := List.mem_map.mp hx
      obtain ⟨g, hg, rfl⟩ := List.mem_map.mp (hk y hy)
      exact List.mem_map_of_mem (f := (fnObj ·.name)) hg
  have hm := (validateFunc_ok (hv f hf) s hs).2 x hx
  have := hk x
  simp only [List.map_append, List.mem_append] at hm ⊢
  grind

-- a run starts with the validated table; funcs_unchanged keeps it
theorem initConfig_funcs {vp : ValidatedProgram} {fn : String} {args : List Arg} {d : Bool}
    {c : Config} (h : initConfig vp fn args d = .ok c) : c.funcs = vp.funs := by
  unfold initConfig at h
  simp only [Std.HashMap.get?_eq_getElem?] at h
  split at h
  · cases h
  · obtain ⟨_, hg, h⟩ := bind_ok h
    cases hg
    split at h
    · obtain ⟨_, h1, -⟩ := bind_ok h
      cases h1
    · obtain ⟨_, -, h⟩ := bind_ok h
      obtain ⟨_, -, h⟩ := bind_ok h
      cases h
      rfl

/-- info: 'validate_prog' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in #print axioms validate_prog

/-- info: 'validate_calls' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in #print axioms validate_calls

/-- info: 'validate_vars' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in #print axioms validate_vars

/-- info: 'initConfig_funcs' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in #print axioms initConfig_funcs
