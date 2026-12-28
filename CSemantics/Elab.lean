import CSemantics.Types

-- fresh temp names: __ct0, __ct1, ...
-- counter passed explicitly; returned incremented
def fresh (n : Nat) : String × Nat := (s!"__ct{n}", n + 1)

-- a snapshot temporary of C11 6.5p2's checks, __cs<n>, numbered apart
-- from __ct<n> so the other temporaries keep their names; dropped after
-- elaboration when no check reads it
private def freshS (ctx : TyCtx) : String × TyCtx :=
  (s!"__cs{ctx.snapN}", { ctx with snapN := ctx.snapN + 1 })

-- collect decl names to scan for __ct<k> collisions
private def ctIdsInStmt : CStmt → List String
  | .decl n _ _ | .obj n _ _ => [n]
  | .assign _ _ _  => []
  | .ite _ thn els =>
      thn.attach.flatMap (fun ⟨s, _⟩ => ctIdsInStmt s) ++
      (match els with
       | .none    => []
       | .some ls => ls.attach.flatMap (fun ⟨s, _⟩ => ctIdsInStmt s))
  | .whl _ body     => body.attach.flatMap (fun ⟨s, _⟩ => ctIdsInStmt s)
  | .dowhile _ body => body.attach.flatMap (fun ⟨s, _⟩ => ctIdsInStmt s)
  | .for_ ini _ _ body =>
      (match ini with | .none => [] | .some s => ctIdsInStmt s) ++
      body.attach.flatMap (fun ⟨s, _⟩ => ctIdsInStmt s)
  | .switch _ cases =>
      cases.attach.flatMap (fun ⟨c, _⟩ =>
        match c with
        | .mk _ body => body.attach.flatMap (fun ⟨s, _⟩ => ctIdsInStmt s))
  | .brk            => []
  -- a label too: a continue label is one
  | .label n        => [n]
  | .goto _ _ | .contin | .badCall _ _ _ => []
  | .ret _          => []
  | .exprstmt _     => []
  | .block body     => body.attach.flatMap (fun ⟨s, _⟩ => ctIdsInStmt s)
  | .codeLoc _ s    => ctIdsInStmt s
termination_by s => sizeOf s
decreasing_by
  all_goals first
    | (have h1 := List.sizeOf_lt_of_mem ‹_ ∈ (_ : List CStmt)›
       have h2 := List.sizeOf_lt_of_mem ‹_ ∈ (_ : List CCase)›
       simp at h1 h2 ⊢; omega)
    | (have h := List.sizeOf_lt_of_mem ‹_ ∈ (_ : List CStmt)›; simp at h ⊢; omega)
    | simp_wf; omega

-- names whose address & takes (ADR 0002 D3); the elaborator adds and drops
-- no & on a variable, so the surface body names the same ones
private def addrTakenExpr : CExpr → List String
  | .addrOf (.var n) => [n]
  | .binop _ l r     => addrTakenExpr l ++ addrTakenExpr r
  | .unop _ e        => addrTakenExpr e
  | .incdec _ _ t    => addrTakenExpr t
  | .ternary c t f   => addrTakenExpr c ++ addrTakenExpr t ++ addrTakenExpr f
  | .comma a b       => addrTakenExpr a ++ addrTakenExpr b
  | .index b i       => addrTakenExpr b ++ addrTakenExpr i
  | .call _ args | .callNp _ args => args.attach.flatMap (fun ⟨e, _⟩ => addrTakenExpr e)
  | .callPtr fe args => addrTakenExpr fe ++ args.attach.flatMap (fun ⟨e, _⟩ => addrTakenExpr e)
  | .assign _ l r    => addrTakenExpr l ++ addrTakenExpr r
  | .cast _ e        => addrTakenExpr e
  | .addrOf e        => addrTakenExpr e
  | .deref e         => addrTakenExpr e
  | .member e _ _    => addrTakenExpr e
  | .initList items  => items.attach.flatMap (fun ⟨(_, e), _⟩ => addrTakenExpr e)
  | .compound _ items => items.attach.flatMap (fun ⟨(_, e), _⟩ => addrTakenExpr e)
  | _                => []
termination_by e => sizeOf e
decreasing_by
  all_goals first
    | (have h := List.sizeOf_lt_of_mem ‹_ ∈ (_ : List CExpr)›; simp at h ⊢; omega)
    | (have := List.sizeOf_lt_of_mem ‹_ ∈ _›; simp only [Prod.mk.sizeOf_spec] at *; simp_wf; omega)
    | simp_wf; omega
    | simp_wf

private def addrTaken : CStmt → List String
  | .decl _ _ init | .obj _ _ init => init.elim [] addrTakenExpr
  | .assign _ l r  => addrTakenExpr l ++ addrTakenExpr r
  | .ite c thn els =>
      addrTakenExpr c ++ thn.attach.flatMap (fun ⟨s, _⟩ => addrTaken s) ++
      (match els with
       | .none    => []
       | .some ls => ls.attach.flatMap (fun ⟨s, _⟩ => addrTaken s))
  | .whl c body     => addrTakenExpr c ++ body.attach.flatMap (fun ⟨s, _⟩ => addrTaken s)
  | .dowhile c body => addrTakenExpr c ++ body.attach.flatMap (fun ⟨s, _⟩ => addrTaken s)
  | .for_ ini c st body =>
      (match ini with | .none => [] | .some s => addrTaken s) ++ c.elim [] addrTakenExpr ++
      (match st with | .none => [] | .some s => addrTaken s) ++
      body.attach.flatMap (fun ⟨s, _⟩ => addrTaken s)
  | .switch e cases =>
      addrTakenExpr e ++ cases.attach.flatMap (fun ⟨c, _⟩ =>
        match c with
        | .mk _ body => body.attach.flatMap (fun ⟨s, _⟩ => addrTaken s))
  | .brk            => []
  | .label _ | .goto _ _ | .contin => []
  | .badCall _ _ args => args.flatMap addrTakenExpr
  | .ret v          => v.elim [] addrTakenExpr
  | .exprstmt e     => addrTakenExpr e
  | .block body     => body.attach.flatMap (fun ⟨s, _⟩ => addrTaken s)
  | .codeLoc _ s    => addrTaken s
termination_by s => sizeOf s
decreasing_by
  all_goals first
    | (have h1 := List.sizeOf_lt_of_mem ‹_ ∈ (_ : List CStmt)›
       have h2 := List.sizeOf_lt_of_mem ‹_ ∈ (_ : List CCase)›
       simp at h1 h2 ⊢; omega)
    | (have h := List.sizeOf_lt_of_mem ‹_ ∈ (_ : List CStmt)›; simp at h ⊢; omega)
    | simp_wf; omega

-- a continue not inside a nested loop; a switch does not stop it
private def contIn : CStmt → Bool
  | .contin => true
  | .ite _ thn els =>
      thn.attach.any (fun ⟨s, _⟩ => contIn s) ||
      (match els with
       | .none    => false
       | .some ls => ls.attach.any (fun ⟨s, _⟩ => contIn s))
  | .switch _ cases =>
      cases.attach.any (fun ⟨c, _⟩ =>
        match c with
        | .mk _ body => body.attach.any (fun ⟨s, _⟩ => contIn s))
  | .block body => body.attach.any (fun ⟨s, _⟩ => contIn s)
  | .codeLoc _ s => contIn s
  | _ => false
termination_by s => sizeOf s
decreasing_by
  all_goals first
    | (have h1 := List.sizeOf_lt_of_mem ‹_ ∈ (_ : List CStmt)›
       have h2 := List.sizeOf_lt_of_mem ‹_ ∈ (_ : List CCase)›
       simp at h1 h2 ⊢; omega)
    | (have h := List.sizeOf_lt_of_mem ‹_ ∈ (_ : List CStmt)›; simp at h ⊢; omega)
    | simp_wf; omega

-- start counter above any existing __ct<k> suffix to avoid collisions
def initCounter (prog : CProgram) : Nat :=
  let ids := prog.functions.flatMap fun f =>
    f.params.map (·.name) ++ f.body.flatMap ctIdsInStmt
  let suffixes := ids.filterMap fun s =>
    if s.startsWith "__ct" then (s.drop 4).toNat? else .none
  suffixes.foldl (fun m k => Nat.max m (k + 1)) 0

-- declaredTypes (CSemantics/Types.lean) seeds each function's TyCtx before
-- elaborating its body.

-- maps compound-assignment op to its matching binary op; none for unrecognized
private def compoundToBinop : String → Option String
  | "+=" => .some "+"
  | "-=" => .some "-"
  | "*=" => .some "*"
  | "/=" => .some "/"
  | "%=" => .some "%"
  | "&=" => .some "&"
  | "|=" => .some "|"
  | "^=" => .some "^"
  | "<<=" => .some "<<"
  | ">>=" => .some ">>"
  | _    => .none

-- TyCtx (Types.lean) carries each function's variable types — grown with
-- every fresh temp introduced below so later typeOf calls can resolve them —
-- and the program's function table. enumConsts/enumTypes are always passed
-- as [] to typeOf here: resolveEnumsProg has already substituted every
-- enumConst and enum CType before elabProg runs, so no enum survives for the
-- elaborator to resolve.

-- IntType underlying a scalar CType; none for array (never a conversion
-- destination here), pointer, or enum (unreachable post resolveEnumsProg)
private def destIntType (ty : CType) : Option IntType :=
  match resolveIntType [] ty with
  | .ok it   => some it
  | .error _ => none

private def exprIntType (ctx : TyCtx) (e : CExpr) : Option IntType :=
  match typeOf ctx [] [] e with
  | .error _ => none
  | .ok ty   => destIntType ty

-- e's own static CType, unreduced; used for pointer destinations, where the
-- pointee's identity (not just its width/signedness) must be compared
private def exprCType (ctx : TyCtx) (e : CExpr) : Option CType :=
  (typeOf ctx [] [] e).toOption

-- e has pointer type, so e[i] is *(e + i) (C11 6.5.2.1p2)
private def isPtr (ctx : TyCtx) (e : CExpr) : Bool :=
  match exprCType ctx e with
  | some (.ptr _ _) => true
  | _               => false

-- an integer literal of value v; past long long's range it takes a u
-- suffix, and so the type unsigned long (C11 6.4.4.1p5)
private def litOf (v : Int) : CExpr :=
  .intlit v .dec (if (literalType x86_64 .dec "" v).isSome then "" else "u")

private def addVar (ctx : TyCtx) (n : String) (ty : CType) : TyCtx :=
  { ctx with vars := (n, ty) :: ctx.vars }

-- a value of type b goes into type a with no conversion (checkConversions'
-- test: pointers by pointee, integers by integer type, floating types by
-- size)
private def sameType (a b : CType) : Bool :=
  match decay a, decay b with
  | .ptr p _, .ptr q _ => p == q
  | .struct _ _ _ _, _ | _, .struct _ _ _ _ => stripTopConst a == stripTopConst b
  | .float d _, .float e _ => d == e
  | .float _ _, _ | _, .float _ _ => false
  | _, _               => destIntType a == destIntType b

-- wrap e in a cast to destTy when e's static type differs from destTy (C11
-- 6.5.16.1 assignment / 6.7.9p11 initialization / 6.5.2.2p7 argument passing /
-- 6.8.6.4p3 return). For a pointer destTy, a cast is wrapped only when e is a
-- null pointer constant, or its pointee differs: it gains destTy's own
-- top-level const (ADR 0002 D2), or one side is a void * (6.5.16.1p1);
-- already-equal pointers are left alone, as is anything
-- checkAssignable has already rejected upstream. Left alone when either side
-- isn't a resolvable scalar IntType (array; or a typeOf failure, which
-- validate's own checks reject separately).
private def castIfNeeded (ctx : TyCtx) (destTy : CType) (e : CExpr) : CExpr :=
  match destTy, (exprCType ctx e).map decay with
  | .ptr destPointee _, srcTy =>
    if isNullPtrConst [] e then .cast destTy e
    else match srcTy with
      | some (.ptr srcPointee _) => if destPointee != srcPointee then .cast destTy e else e
      | _ => e
  -- C11 6.3.1.2: a pointer source is compared with null, not truncated
  | .scalar ⟨_, .bool_⟩ _, some (.ptr _ _) => .cast destTy e
  -- a floating type is the same only at its own size; between it and an
  -- integer type always a conversion (6.3.1.4, 6.3.1.5)
  | .float d _, some (.float s _) => if d == s then e else .cast destTy e
  | .float _ _, _ => if (exprIntType ctx e).isSome then .cast destTy e else e
  | _, some (.float _ _) => if (destIntType destTy).isSome then .cast destTy e else e
  | _, _ =>
    match destIntType destTy, exprIntType ctx e with
    | some want, some got => if got == want then e else .cast destTy e
    | _, _                 => e

-- cast e to lhs's own static type; used at assignment sites, where the
-- destination is an expression (a variable or array element) rather than a
-- CType already in hand
private def castToExprType (ctx : TyCtx) (lhs e : CExpr) : CExpr :=
  match lhs, typeOf ctx [] [] lhs with
  -- a bit-field takes its declared type, not its promoted one (6.5.16.1p2)
  | .bitfield _ _ _ _ _ ty, _ => castIfNeeded ctx ty e
  | _, .error _   => e
  | _, .ok destTy => castIfNeeded ctx destTy e

-- x op= y's value (6.5.16.2p3); + and * of one floating type take y first,
-- so of two NaNs y's is kept, as clang does when x needs no conversion
private def compBin (ctx : TyCtx) (op : String) (l r : CExpr) : CExpr :=
  let e := CExpr.binop op l r
  match exprCType ctx l, exprCType ctx e with
  | some (.float a _), some (.float b _) =>
    if a == b && (op == "+" || op == "*") then .binop op r l else e
  | _, _ => e

private def mkAssign (ctx : TyCtx) (lhs rhs : CExpr) : CStmt :=
  .assign "=" lhs (castToExprType ctx lhs rhs)

-- a memory object is declared by obj, every other variable by decl
private def mkDecl (ctx : TyCtx) (name : String) (ty : CType) (e : CExpr) : CStmt :=
  if ctx.objs.contains name then .obj name ty (.some (castIfNeeded ctx ty e))
  else .decl name ty (.some (castIfNeeded ctx ty e))

-- cast args[i] to params[i]'s type, and each argument past the parameters,
-- a variadic call's, to its own type's default argument promotions (C11
-- 6.5.2.2p7), a float to double. Length-preserving even when an arity
-- mismatch validate rejects separately leaves fewer.
private def castArgsAt (ctx : TyCtx) : List Param → List CExpr → List CExpr
  | [], args => args.map fun a => match exprCType ctx a with
    | some t => castIfNeeded ctx (argPromote t) a
    | none   => a
  | _,  []   => []
  | p :: ps, a :: as' => castIfNeeded ctx p.ty a :: castArgsAt ctx ps as'

private def castArgsTo (ctx : TyCtx) (callee : String) (args : List CExpr) : List CExpr :=
  match calleeSig ctx callee with
  | .none             => args
  | .some (_, params) => castArgsAt ctx params args

-- C11 6.5p2: an access an evaluation makes: of lv, a write or a read,
-- made when guard is nonzero; late when it is not sequenced before the
-- value of the expression it is in (an assignment's store comes after
-- that value, 6.5.16p3). The elaborator collects them per operand and
-- checks two operands with no order between them (CExpr.unseq).
structure Access where
  guard : CExpr
  write : Bool
  lv    : CExpr
  late  : Bool := false

private def one : CExpr := .intlit 1 .dec ""

-- the call of f whose result is t, as one access: what its body reads and
-- writes is known only when it runs (the runner's footprints, Run.lean),
-- and its body has no order with the evaluations around it (6.5.2.2p10)
private def callAcc (f t : String) : Access := ⟨one, true, .call f [.var t], false⟩

private def core (a : List Access) : List (CExpr × Bool × CExpr) := a.map fun x => (x.guard, x.write, x.lv)

-- the read of e itself, when e is an object's value: a variable (not an
-- elaborator temporary), *p, or an array element, but not an array
private def ownRead (ctx : TyCtx) (e : CExpr) : List Access :=
  let arr := match exprCType ctx e with | some (.array _ _) => true | _ => false
  match e with
  | .var v => if v.startsWith "__c" || arr then [] else [⟨one, false, e, false⟩]
  | .deref _ | .index _ _ | .bitfield _ _ _ _ _ _ => if arr then [] else [⟨one, false, e, false⟩]
  | _ => []

-- the named object an address points into, if one is known
private def addrBase : CExpr → Option String
  | .addrOf (.var v) => some v
  | .addrOf (.index b _) => lvBase b
  | .field p _ _ _ => addrBase p
  | _ => none
where
  lvBase : CExpr → Option String
    | .var v => some v
    | .index b _ => lvBase b
    | .deref p | .bitfield p _ _ _ _ _ => addrBase p
    | _ => none

-- a member address under a pack value below a: its struct's or an
-- enclosing member's
private def underPack (ctx : TyCtx) (a : Nat) : CExpr → Bool
  | .field p _ _ _ => (match exprCType ctx p with
      | some (.ptr (.struct tag _ _ _) _) => ((ctx.structs.find? (·.name == tag)).bind (·.pack)).any (· < a)
      | _ => false) || underPack ctx a p
  | _ => false

-- two lvalues may be one object: a variable outside memory only itself;
-- memory objects unless both have known, different names; a snapshot
-- stands for the lvalue it was taken of; a call any memory object
private def mayAlias (ctx : TyCtx) (l l' : CExpr) : Bool :=
  let orig (e : CExpr) := match e with
    | .deref (.var p) | .bitfield (.var p) _ _ _ _ _ => (ctx.snaps.lookup p).getD e
    | _ => e
  let scalar (e : CExpr) := match e with
    | .var v => !ctx.objs.contains v
    | _ => false
  match l, l' with
  | .call _ _, x | x, .call _ _ | .callPtr _ _, x | x, .callPtr _ _
  | .callNp _ _, x | x, .callNp _ _ => !scalar x
  | _, _ =>
  match scalar l, scalar l' with
  | true, true => l == l'
  | false, false => match addrBase.lvBase (orig l), addrBase.lvBase (orig l') with
      | some x, some y => x == y
      | _, _ => true
  | _, _ => false

private def clash (ctx : TyCtx) (x y : Access) : Bool :=
  (x.write || y.write) && mayAlias ctx x.lv y.lv

-- C11 6.5p2 between two operands with no order between them: a check of
-- the accesses that may clash, none when none can
private def unseqCheck (ctx : TyCtx) (a b : List Access) : List CStmt :=
  let a' := a.filter fun x => b.any (clash ctx x)
  let b' := b.filter fun y => a.any (clash ctx · y)
  if a'.isEmpty then [] else [.exprstmt (.unseq (core a') (core b'))]

-- an assignment's store against the late writes in its operands
private def storeCheck (ctx : TyCtx) (w : Access) (a : List Access) : List CStmt :=
  unseqCheck ctx [w] (a.filter fun x => x.write && x.late)

-- accesses made only when g is nonzero
private def guarded (g : CExpr) (a : List Access) : List Access :=
  a.map fun x => { x with guard := if x.guard == one then g else .binop "&&" g x.guard }

-- accesses sequenced before what follows: not late
private def early (a : List Access) : List Access := a.map ({ · with late := false })

-- a guard already fixed: 1, or built from snapshot temporaries
private def stable : CExpr → Bool
  | .var v => v.startsWith "__cs"
  | .intlit 1 _ _ => true
  | .unop "!" e => stable e
  | .binop "&&" a b => stable a && stable b
  | _ => false

-- the address an access's lvalue has now, when it can change later: of
-- *e, e; of a[i], &a[i]; of a bit-field of the struct e points to, e, so
-- the access keeps its bits; none for a variable outside memory, *&x, or a
-- snapshot; a snapshot is assigned, so its type is a pointer (an array
-- *a's is its first element's) and not const
private def snapAddr (ctx : TyCtx) : CExpr → Option (CExpr × CType)
  | .deref (.var p) | .bitfield (.var p) _ _ _ _ _ =>
      if p.startsWith "__cs" then none
      else (exprCType ctx (.var p)).map fun t => (.var p, unconst (decay t))
  | .deref (.addrOf (.var _)) | .bitfield (.addrOf (.var _)) _ _ _ _ _ => none
  | .deref e | .bitfield e _ _ _ _ _ => (exprCType ctx e).map fun t => (e, unconst (decay t))
  | .index b i =>
      (exprCType ctx (.addrOf (.index b i))).map fun t => (.addrOf (.index b i), unconst (decay t))
  | _ => none

-- C11 6.5p2 compares the objects accessed when the accesses happen, so
-- where an operand's value is used by a statement and later code of the
-- same expression may change an index, a pointer or a condition, each
-- guard and address is kept in a snapshot temporary (the address set only
-- when the guard holds), evaluated quietly so it never traps where the
-- program would not; pruneSnaps drops the ones no check reads
-- (both lists newest first, so a long list is linear)
private def snap (ctx : TyCtx) (a : List Access) : List CStmt × List Access × TyCtx :=
  let (ss, acc, ctx) := a.foldl (fun (ss, acc, ctx) x =>
    let int : CType := .scalar ⟨true, .int_⟩ false
    let (ss1, g, ctx1) : List CStmt × CExpr × TyCtx :=
      if stable x.guard then ([], x.guard, ctx) else
        let (t, ctx1) := freshS ctx
        ([.decl t int (.some (.quiet (.unop "!" (.unop "!" x.guard))))], .var t, addVar ctx1 t int)
    match snapAddr ctx1 x.lv with
    | none => (ss1.reverse ++ ss, { x with guard := g } :: acc, ctx1)
    | some (addr, pty) =>
        let (p, ctx2) := freshS ctx1
        let ctx3 := { addVar ctx2 p pty with snaps := (p, x.lv) :: ctx2.snaps }
        let set := if g == one then [CStmt.decl p pty (.some (.quiet addr))]
          else [.decl p pty .none, .ite g [.assign "=" (.var p) (.quiet addr)] .none]
        let lv := match x.lv with
          | .bitfield _ f o s w t => .bitfield (.var p) f o s w t
          | _ => .deref (.var p)
        (set.reverse ++ ss1.reverse ++ ss, { x with guard := g, lv } :: acc, ctx3))
    ([], [], ctx)
  (ss.reverse, acc.reverse, ctx)

-- snapshot declarations made inside a branch, moved before it so the
-- checks after the branch can read them; the branch keeps their values
private def hoistSnaps (ss : List CStmt) : List CStmt × List CStmt :=
  ss.foldr (fun s (ds, rest) => match s with
    | .decl x ty init =>
        if x.startsWith "__cs" then
          (.decl x ty .none :: ds, (init.map fun e => [CStmt.assign "=" (.var x) e]).getD [] ++ rest)
        else (ds, s :: rest)
    | _ => (ds, s :: rest)) ([], [])

-- the read of e's value, and its check against the late writes inside e's
-- own address: in a[a[0]++] the read of the element has no order with
-- the store to a[0] (C11 6.5.2.4p2)
private def readOf (ctx : TyCtx) (e : CExpr) (a : List Access) : List CStmt × List Access :=
  let r := ownRead ctx e
  (unseqCheck ctx r (a.filter fun x => x.write && x.late), a ++ r)

-- a list that is a block of C and declares a memory object, an if's arm's
-- included, becomes a block, so the objects die with it (C11 6.2.4p6); any
-- other list stays as it is
private def wrapObjs (ss : List CStmt) : List CStmt :=
  if (blockObjs ss).isEmpty then ss else [.block ss]

-- a list's expressions, a nested list's too, each smaller than the list
-- it came from, so the elaborator may recurse on the ones settle keeps
private def flatItems (top : List (List (Sum Nat String) × CExpr)) :
    (its : List (List (Sum Nat String) × CExpr)) → sizeOf its ≤ sizeOf top →
    List { x : CExpr // sizeOf x < sizeOf top }
  | [], _ => []
  | (_, .initList inner) :: rest, h =>
    flatItems top inner (by simp at h ⊢; omega) ++ flatItems top rest (by simp at h ⊢; omega)
  | (_, e) :: rest, h => ⟨e, by simp at h; omega⟩ :: flatItems top rest (by simp at h ⊢; omega)
termination_by its => sizeOf its

-- the first of xs that is e, and the ones after it
private def after {p : CExpr → Prop} (e : CExpr) : List { x // p x } → Option ({ x // p x } × List { x // p x })
  | [] => none
  | x :: r => if x.1 == e then some (x, r) else after e r

-- a list's items run in turn, each one's statements, then its value (C11
-- 6.7.9p23 leaves the order open; gcc and clang take this one): a value
-- that a later item's statements could change is kept in a temporary first
private def inTurn (ctx : TyCtx) (its : List (List CStmt × CExpr × CType)) (n : Nat) :
    List CStmt × List CExpr × Nat :=
  let (ss, vs, n, _) := its.foldr (fun (pre, e, ty) (ss, vs, n, later) =>
    let mine (v : String) := pre.any fun s => match s with
      | .decl x _ _ | .obj x _ _ => x == v
      | _ => false
    let fixed := match e with
      | .intlit _ _ _ | .fltlit _ _ | .agg _ [] => true
      | .var v | .deref (.addrOf (.var v)) => mine v
      | _ => false
    let later' := later || !pre.isEmpty
    if later && !fixed then
      let (t, n') := fresh n
      (pre ++ [.decl t ty (.some (castIfNeeded ctx ty e))] ++ ss, .var t :: vs, n', later')
    else (pre ++ ss, castIfNeeded ctx ty e :: vs, n, later')) ([], [], n, false)
  (ss, vs, n)

-- a callee the arguments' statements ss could change, kept in a temporary
-- before them, as inTurn keeps a value: gcc and clang read it first
private def calleeFirst (ctx : TyCtx) (fe : CExpr) (ss : List CStmt) (n : Nat) :
    List CStmt × CExpr × Nat × TyCtx :=
  let fixed := match fe with
    | .var v => !ctx.objs.contains v
    | .addrOf (.var _) => true
    | _ => false
  match fixed || ss.isEmpty, exprCType ctx fe with
  | false, some ty =>
      let (t, n') := fresh n
      let ty := unconst (decay ty)
      ([mkDecl ctx t ty fe], .var t, n', addVar ctx t ty)
  | _, _ => ([], fe, n, ctx)

-- an assignment's value is the value stored (C11 6.5.16p3), kept in a
-- temporary: a call later in the expression may change the object before
-- the value is used (6.5.2.2p10). A variable is read back right after the
-- store; any other lvalue's address may depend on the object just stored
-- (a[a[0]] = 5), so the temporary holds the converted right operand and
-- the store takes it; a bit-field's value is the field's after the store
-- (6.5.16p3), so its struct's address is kept and the field read back
private def storeVal (ctx : TyCtx) (lhs rhs : CExpr) (n : Nat) : List CStmt × CExpr × Nat × TyCtx :=
  let ty := (typeOf ctx [] [] lhs).toOption.getD (.scalar ⟨true, .int_⟩ false)
  let (t, n') := fresh n
  let ctx' := addVar ctx t ty
  match lhs with
  | .var _ => ([mkAssign ctx lhs rhs, mkDecl ctx t ty lhs], .var t, n', ctx')
  | .bitfield p f o s w fty =>
      let (a, n2) := fresh n'
      let pty := ((exprCType ctx p).map (unconst ∘ decay)).getD (.ptr (.void false) false)
      let ctx2 := addVar ctx' a pty
      let lv := CExpr.bitfield (.var a) f o s w fty
      ([mkDecl ctx a pty p, mkAssign ctx2 lv rhs, mkDecl ctx2 t ty lv], .var t, n2, ctx2)
  | _ => ([mkDecl ctx t ty rhs, mkAssign ctx' lhs (.var t)], .var t, n', ctx')

-- a value computed for its effects: only a temporary or a constant, which
-- can neither trap nor change anything, is dropped
private def discard : CExpr → List CStmt
  | .var v => if v.startsWith "__c" then [] else [.exprstmt (.var v)]
  | .intlit _ _ _ | .fltlit _ _ => []
  | e => [.exprstmt e]

-- elabExprA: recurse through expression tree; elaborate incdec into plain assigns.

-- Returns (prelude statements, pure residual expression, updated counter,
-- updated ctx, the accesses the expression makes except reading the
-- residual itself (ownRead), and none inside a called function, which is
-- indeterminately sequenced, C11 6.5.2.2p10).
-- pre-incdec ++x:  emits [x = x + 1],                 residual x (new value)
-- post-incdec x++: emits [decl __ctN = x; x = x + 1], residual __ctN (old value)
-- post-incdec temp declared with x's own static type (via typeOf), not a guess.
-- Call args elaborated via List.attach so membership proof enables termination.
private def elabExprA (ctx : TyCtx) : CExpr → Nat → List CStmt × CExpr × Nat × TyCtx × List Access
  | .intlit i r s, n  => ([], .intlit i r s, n, ctx, [])
  | .fltlit d b, n    => ([], .fltlit d b, n, ctx, [])
  -- a memory object is read and written as *&v (C11 6.5.3.2p3's own
  -- equivalence); an array stays itself, its first element's address
  -- C11 6.3.2.1p4: a function designator is its object's address, unless
  -- a variable hides the function
  | .var v, n     =>
      if designates ctx v then ([], .addrOf (.var (fnObj v)), n, ctx, []) else
      let arr := match ctx.vars.lookup v with | some (.array _ _) => true | _ => false
      ([], if ctx.objs.contains v && !arr then .deref (.addrOf (.var v)) else .var v, n, ctx, [])
  | .binop op l r, n =>
      let (pre1, l', n1, ctx1, a1) := elabExprA ctx l n
      let (pre2, r', n2, ctx2, a2) := elabExprA ctx1 r n1
      let (cl, al) := readOf ctx1 l' a1
      let (cr, ar) := readOf ctx2 r' a2
      let pre1 := pre1 ++ cl
      let pre2 := pre2 ++ cr
      -- C11 6.5.13p4, 6.5.14p4: the right operand's statements run only
      -- when the left operand does not decide the result
      if (op == "&&" || op == "||") && !pre2.isEmpty then
        let (t, n3) := fresh n2
        let (g, ctx3) := freshS ctx2
        let ty : CType := .scalar ⟨true, .int_⟩ false
        let ctx4 := addVar (addVar ctx3 t ty) g ty
        -- the left operand's objects, taken where its value is used; then
        -- the right one's, inside its branch; g: whether it ran (the left
        -- operand is sequenced before it)
        let (sl, al', ctx5) := snap ctx4 al
        let (sr, ar', ctx6) := snap ctx5 ar
        let (hr, pre2') := hoistSnaps (pre2 ++ sr)
        let lit (v : Int) : CExpr := .intlit v .dec ""
        -- an arm is no block of C: its objects are its block's (blockObjs)
        let full := pre2' ++ [mkAssign ctx6 (.var t) (.binop op (lit (if op == "&&" then 1 else 0)) r')]
        let short := [mkAssign ctx6 (.var t) (lit (if op == "&&" then 0 else 1))]
        (pre1 ++ [.decl t ty .none, .decl g ty (.some (.unop "!" (.unop "!" l')))] ++ sl ++ hr ++
           [if op == "&&" then .ite l' full (.some short) else .ite l' short (.some full)],
         .var t, n3, ctx6,
         early al' ++ guarded (if op == "&&" then .var g else .unop "!" (.var g)) ar')
      else if op == "&&" || op == "||" then
        (pre1 ++ pre2, .binop op l' r', n2, ctx2,
         early al ++ guarded (if op == "&&" then l' else .unop "!" l') ar)
      else
      let chk := unseqCheck ctx2 al ar
      -- C11 6.5.9p5: a null pointer constant compared with a pointer is
      -- cast to that pointer's own type
      if op == "==" || op == "!=" then
        match (exprCType ctx2 l').map decay, (exprCType ctx2 r').map decay with
        | some (.ptr p c), _ =>
          (pre1 ++ pre2 ++ chk, .binop op l' (if isNullPtrConst [] r' then .cast (.ptr p c) r' else r'), n2, ctx2, al ++ ar)
        | _, some (.ptr p c) =>
          (pre1 ++ pre2 ++ chk, .binop op (if isNullPtrConst [] l' then .cast (.ptr p c) l' else l') r', n2, ctx2, al ++ ar)
        | _, _ => (pre1 ++ pre2 ++ chk, .binop op l' r', n2, ctx2, al ++ ar)
      else
        (pre1 ++ pre2 ++ chk, .binop op l' r', n2, ctx2, al ++ ar)
  | .unop op e, n =>
      let (pre, e', n', ctx', a) := elabExprA ctx e n
      let (c, a') := readOf ctx' e' a
      (pre ++ c, .unop op e', n', ctx', a')
  | .index b i, n =>
      let (pre1, b', n1, ctx1, a1) := elabExprA ctx b n
      let (pre2, i', n2, ctx2, a2) := elabExprA ctx1 i n1
      let (cb, ab) := readOf ctx1 b' a1
      let (ci, ai) := readOf ctx2 i' a2
      (pre1 ++ cb ++ pre2 ++ ci ++ unseqCheck ctx2 ab ai,
       if isPtr ctx2 b' then .deref (.binop "+" b' i') else .index b' i', n2, ctx2, ab ++ ai)
  | .call f args, n =>
      -- elaborate args left-to-right; lift call to a fresh temp typed as f's
      -- own return type (not a guess); call-position statements (assign/decl/
      -- exprstmt) handled in elabStmt before reaching here; the arguments
      -- have no order between them, and they and their side effects come
      -- before the call (C11 6.5.2.2p10)
      let (pre, args', n1, ctx1, acc) := args.attach.foldl
        (fun (acc : List CStmt × List CExpr × Nat × TyCtx × List Access) ⟨e, _⟩ =>
          let (preAcc, esAcc, nAcc, ctxAcc, aAcc) := acc
          let (pre1, e', n1, ctx1, a1) := elabExprA ctxAcc e nAcc
          let (c, ae) := readOf ctx1 e' a1
          (preAcc ++ pre1 ++ c ++ unseqCheck ctx1 aAcc ae, esAcc ++ [e'], n1, ctx1, aAcc ++ ae))
        ([], [], n, ctx, [])
      let (sa, acc', ctx2) := snap ctx1 acc
      let cfRet := (calleeSig ctx2 f).map (·.1) |>.getD (.scalar ⟨true, .int_⟩ false)
      let args'' := castArgsTo ctx2 f args'
      -- a void call has no value to keep (6.3.2.2); its residual is unused,
      -- and the temporary declared after it keys its footprint (observe)
      if isVoid cfRet then
        let t := s!"__cv{n1}"
        let ity : CType := .scalar ⟨true, .int_⟩ false
        (pre ++ sa ++ [.exprstmt (.call f args''), .decl t ity (.some (.intlit 0 .dec ""))], .intlit 0 .dec "",
         n1 + 1, addVar ctx2 t ity, early acc' ++ [callAcc f t])
      else
      let (t, n2) := fresh n1
      let ctx3 := addVar ctx2 t cfRet
      (pre ++ sa ++ [mkDecl ctx2 t cfRet (.call f args'')], .var t, n2, ctx3, early acc' ++ [callAcc f t])
  | .callNp f args, n =>
      -- a mismatch: the arguments left to right as a call's, then the
      -- trap (C11 6.5.2.2p6); t is never read
      let (pre, args', n1, ctx1, acc) := args.attach.foldl
        (fun (acc : List CStmt × List CExpr × Nat × TyCtx × List Access) ⟨e, _⟩ =>
          let (preAcc, esAcc, nAcc, ctxAcc, aAcc) := acc
          let (pre1, e', n1, ctx1, a1) := elabExprA ctxAcc e nAcc
          let (c, ae) := readOf ctx1 e' a1
          (preAcc ++ pre1 ++ c ++ unseqCheck ctx1 aAcc ae, esAcc ++ [e'], n1, ctx1, aAcc ++ ae))
        ([], [], n, ctx, [])
      let (sa, acc', ctx2) := snap ctx1 acc
      let (cfRet, ps) := (calleeSig ctx2 f).getD (.scalar ⟨true, .int_⟩ false, [])
      let bad := CStmt.badCall f (args.length != ps.length) args'
      if isVoid cfRet then
        (pre ++ sa ++ [bad], .intlit 0 .dec "", n1, ctx2, early acc')
      else
      let (t, n2) := fresh n1
      (pre ++ sa ++ [bad, .decl t cfRet .none], .var t, n2, addVar ctx2 t cfRet, early acc')
  | .callPtr fe args, n =>
      -- the callee, then the arguments, left to right (C11 6.5.2.2p10
      -- leaves the order open), with no order between any two of them;
      -- the callee read before the arguments' statements (calleeFirst);
      -- lifted to a temporary typed by the callee's own type, as a call is
      let (pre0, fe', n0, ctx0, a0) := elabExprA ctx fe n
      let (c0, af) := readOf ctx0 fe' a0
      let (pre, args', n1, ctx1, acc) := args.attach.foldl
        (fun (acc : List CStmt × List CExpr × Nat × TyCtx × List Access) ⟨e, _⟩ =>
          let (preAcc, esAcc, nAcc, ctxAcc, aAcc) := acc
          let (pre1, e', n1, ctx1, a1) := elabExprA ctxAcc e nAcc
          let (c, ae) := readOf ctx1 e' a1
          (preAcc ++ pre1 ++ c ++ unseqCheck ctx1 aAcc ae, esAcc ++ [e'], n1, ctx1, aAcc ++ ae))
        ([], [], n0, ctx0, af)
      let (b, fe'', n1, ctx1) := calleeFirst ctx1 fe' pre n1
      let pre := pre0 ++ c0 ++ b ++ pre
      let (sa, acc', ctx2) := snap ctx1 acc
      let (cfRet, ps) := (fnSig ctx2 fe'').getD (.scalar ⟨true, .int_⟩ false, [])
      let call := CExpr.callPtr fe'' (castArgsAt ctx2 ps args')
      if isVoid cfRet then
        let t := s!"__cv{n1}"
        let ity : CType := .scalar ⟨true, .int_⟩ false
        (pre ++ sa ++ [.exprstmt call, .decl t ity (.some (.intlit 0 .dec ""))], .intlit 0 .dec "",
         n1 + 1, addVar ctx2 t ity, early acc' ++ [callAcc (calleeName fe) t])
      else
      let (t, n2) := fresh n1
      (pre ++ sa ++ [mkDecl ctx2 t cfRet call], .var t, n2, addVar ctx2 t cfRet,
       early acc' ++ [callAcc (calleeName fe) t])
  | .assign op lhs rhs, n =>
      -- lvalues are pure (var or index with pure index) in accepted surface; lPre empty in practice
      let (lPre, l', n1, ctx1, al) := elabExprA ctx lhs n
      let (rPre, r', n2, ctx2, ar0) := elabExprA ctx1 rhs n1
      let (stmts, v, n3, ctx2') := storeVal ctx2 l' (match compoundToBinop op with
        | .some bop => compBin ctx2 bop l' r'
        | .none     => r') n2
      -- C11 6.5.16p3: the store follows both operands' value computations,
      -- but not the late side effects inside them
      let lr := al ++ (if (compoundToBinop op).isSome then [⟨one, false, l', false⟩] else [])
      let (cr, ar) := readOf ctx2 r' ar0
      let (s, acc, ctx3) := snap ctx2' (lr ++ ar ++ [⟨one, true, l', true⟩])
      let lr' := acc.take lr.length
      let ar' := (acc.drop lr.length).dropLast
      let w := acc.getLast?.getD ⟨one, true, l', true⟩
      (rPre ++ lPre ++ cr ++ s ++ unseqCheck ctx3 lr' ar' ++ storeCheck ctx3 w (lr' ++ ar') ++ stmts, v, n3, ctx3,
       lr' ++ ar' ++ [w])
  | .ternary c t f, n =>
      -- an integer constant expression stays a constant, so a null pointer
      -- constant written with ?: is still one (6.3.2.3p3, 6.6)
      if let (some v, some ty) := (constValue [] (.ternary c t f), exprCType ctx (.ternary c t f)) then
        ([], .cast ty (litOf v), n, ctx, [])
      else
      -- branch preludes inside arms to preserve single-branch evaluation.
      -- r's type is whatever Types.typeOf's own .ternary rule gives the
      -- elaborated ternary — the usual arithmetic conversion of the arms'
      -- own types (C11 6.5.15p5), or the pointer-arm result (p3, p6) — read
      -- back from typeOf itself so the rule exists only once; only then is r
      -- registered, so the arms' own elaboration can't see it.
      let void := (exprCType ctx (.ternary c t f)).any isVoid
      let (condPre, c', n1, ctx1, ac) := elabExprA ctx c n
      let (r, n2)              := fresh n1
      let (tPre, t', n3, ctx3, aT) := elabExprA ctx1 t n2
      let (fPre, f', n4, ctx4, af) := elabExprA ctx3 f n3
      let resultTy : CType :=
        (typeOf ctx4 [] [] (.ternary c' t' f')).toOption.getD (.scalar ⟨true, .int_⟩ false)
      let ctx5 := addVar ctx4 r resultTy
      -- the condition is sequenced before the arm that runs (6.5.15p4); g
      -- keeps which ran; each arm's objects are taken inside it; an arm is
      -- no block of C, so its objects are its block's (blockObjs)
      let (cc, ac2) := readOf ctx1 c' ac
      let (cT, aT2) := readOf ctx3 t' aT
      let (cF, aF2) := readOf ctx4 f' af
      let (g, ctx6) := freshS ctx5
      let ty : CType := .scalar ⟨true, .int_⟩ false
      let ctx7 := addVar ctx6 g ty
      let (sc, ac', ctx8) := snap ctx7 ac2
      let (sT, aT', ctx9) := snap ctx8 aT2
      let (sF, aF', ctx10) := snap ctx9 aF2
      let (hT, tPre') := hoistSnaps (tPre ++ cT ++ sT)
      let (hF, fPre') := hoistSnaps (fPre ++ cF ++ sF)
      -- two void arms: no result (6.5.15p5); each arm runs for its effects
      if void then
        (condPre ++ cc ++ [.decl g ty (.some (.unop "!" (.unop "!" c')))] ++ sc ++ hT ++ hF ++
           [.ite c' (tPre' ++ discard t') (.some (fPre' ++ discard f'))],
         .intlit 0 .dec "", n4, ctx10, early ac' ++ guarded (.var g) aT' ++ guarded (.unop "!" (.var g)) aF')
      else
      (condPre ++ cc ++ [.decl r resultTy .none, .decl g ty (.some (.unop "!" (.unop "!" c')))] ++ sc ++ hT ++ hF ++
         [.ite c' (tPre' ++ [mkAssign ctx5 (.var r) t']) (.some (fPre' ++ [mkAssign ctx5 (.var r) f']))],
       .var r, n4, ctx10, early ac' ++ guarded (.var g) aT' ++ guarded (.unop "!" (.var g)) aF')
  | .comma a b, n =>
      -- the first operand is evaluated as a void expression, as an
      -- expression statement is, and sequenced before the second (6.5.17p2)
      let (firstPre, first', n1, ctx1, aa0) := elabExprA ctx a n
      let (ca, aa) := readOf ctx1 first' aa0
      let (sa, aa', ctx2) := snap ctx1 aa
      let (secondPre, b', n2, ctx3, ab) := elabExprA ctx2 b n1
      (firstPre ++ ca ++ discard first' ++ sa ++ secondPre, b', n2, ctx3, early aa' ++ ab)
  | .incdec op pos target, n =>
      let (tPre, target', n0, ctx0, aT) := elabExprA ctx target n
      let delta := if op == "++" then "+" else "-"
      let rhs := .binop delta target' (.intlit 1 .dec "")
      -- E++ and ++E store as E += 1 does (6.5.2.4p2, 6.5.3.1p2)
      let (s, acc, ctx1) := snap ctx0 (aT ++ [⟨one, false, target', false⟩, ⟨one, true, target', true⟩])
      let w := acc.getLast?.getD ⟨one, true, target', true⟩
      let chk := storeCheck ctx1 w acc.dropLast
      if pos == "pre" then
        let (stmts, v, n1, ctx2) := storeVal ctx1 target' rhs n0
        (tPre ++ s ++ chk ++ stmts, v, n1, ctx2, acc)
      else
        let targetTy := (typeOf ctx0 [] [] target').toOption.getD (.scalar ⟨true, .int_⟩ false)
        let (t, n') := fresh n0
        let ctx2 := addVar ctx1 t targetTy
        (tPre ++ s ++ chk ++ [mkDecl ctx0 t targetTy target', mkAssign ctx2 target' rhs],
         .var t, n', ctx2, acc)
  | .cast ty e, n =>
      let (pre, e', n', ctx', a) := elabExprA ctx e n
      let (c, a') := readOf ctx' e' a
      -- 6.3.2.2: e is evaluated for its effects, its value discarded
      if isVoid ty then (pre ++ c ++ discard e', .intlit 0 .dec "", n', ctx', a')
      else (pre ++ c, .cast ty e', n', ctx', a')
  -- unreachable after resolveEnumsProg; kept for exhaustiveness
  | .enumConst _, n => ([], .intlit 0 .dec "", n, ctx, [])
  -- core only, never in a surface program
  | .unseq a b, n => ([], .unseq a b, n, ctx, [])
  | .quiet e, n => ([], .quiet e, n, ctx, [])
  -- surface only, inside a declaration or a compound literal
  | .initList its, n => ([], .initList its, n, ctx, [])
  -- C11 6.5.2.5p5: an object of the enclosing block, set where the literal
  -- is evaluated, as a declaration's list sets its object (6.7.9), the
  -- items settle keeps in turn; they are indeterminately sequenced (p23),
  -- so no check between them; its own name, so nothing else aliases it
  | .compound ty items, n =>
      let occ := flatItems items items (Nat.le_refl _)
      -- the type checker rejects a list in error first
      let ls := match resolveInit (initWalk ctx) false ty items with
        | .ok (leaves, _) => settle leaves
        | .error _ => []
      -- each kept leaf elaborated by its item, looked for from the last
      -- one found on, so a list that goes forward is linear; a zero, a
      -- floating constant or a string's byte is its own value
      let (its, n1, ctx1, accs, _) := ls.foldl (fun (its, n, c, accs, rest) (_, lty, _, _, e) =>
          let found := match e with
            | .intlit _ _ _ | .fltlit _ _ | .agg _ [] => none
            | _ => after e rest <|> after e occ
          match found with
          | some (⟨x, _⟩, rest') =>
            let (pre, e', n', c', a) := elabExprA c x n
            let (ck, a') := readOf c' e' a
            ((pre ++ ck, e', lty) :: its, n', c', a' :: accs, rest')
          | none => (([], e, lty) :: its, n, c, accs, rest)) ([], n, ctx, [], occ)
      let (pre, vs, n2) := inTurn ctx1 its.reverse n1
      let (sa, acc', ctx2) := snap ctx1 accs.reverse.flatten
      let (o, n3) := fresh n2
      let ctx3 := { addVar ctx2 o ty with objs := o :: ctx2.objs }
      let v := match ty, ls.zip vs with
        | .array _ _, lv | .struct _ _ _ _, lv => .agg ty (lv.map fun ((p, lty, off, b, _), v) => (p, off, b, lty, v))
        | _, [(_, v)] => v
        | _, _ => .compound ty items
      let arr := match ty with | .array _ _ => true | _ => false
      (pre ++ sa ++ [.obj o ty (.some v)], if arr then .var o else .deref (.addrOf (.var o)), n3, ctx3, acc')
  | .agg ty items, n => ([], .agg ty items, n, ctx, [])
  -- C11 6.5.3.2p3: &*e is equivalent to e; neither operator is evaluated
  | .addrOf (.deref inner), n =>
      let (pre, e', n', ctx', a) := elabExprA ctx inner n
      let (c, a') := readOf ctx' e' a
      (pre ++ c, e', n', ctx', a')
  -- 6.5.3.2p3: &f is the address f's designator gives
  | .addrOf (.var v), n =>
      let v := if designates ctx v then fnObj v else v
      ([], .addrOf (.var v), n, ctx, [])
  | .addrOf e, n =>
      let (pre, e', n', ctx', a) := elabExprA ctx e n
      -- &p[i] is p + i, as &*e is e; a packed member's address is cast to
      -- its pointer type, which checks its alignment (6.3.2.3p7)
      (pre, (match e' with
        | .deref x@(.field _ _ _ t) => if underPack ctx' (typeAlign t) x then .cast (.ptr t false) x else x
        | .deref x => x
        | _ => .addrOf e'), n', ctx', a)
  | .deref e, n =>
      let (pre, e', n', ctx', a) := elabExprA ctx e n
      let (c, a') := readOf ctx' e' a
      -- 6.3.2.1p4: *f designates the function again, so its address is f's
      match exprCType ctx' e' with
      | some (.ptr (.fn _ _) _) => (pre ++ c, e', n', ctx', a')
      | _ => (pre ++ c, .deref e', n', ctx', a')
  -- C11 6.5.2.3p3, p4: e.f is the member at f's offset in the struct or
  -- union e designates, e->f in the one e points to: *(the member's
  -- address); e's own address is the pointer under its *, or &e for an
  -- element; a struct value with no object (a call's result) is first
  -- stored in one
  | .member e f arrow, n =>
      let (pre, e', n1, ctx1, a) := elabExprA ctx e n
      let sty := match (exprCType ctx1 e').map (fun t => if arrow then decay t else t) with
        | some (.ptr p _) => if arrow then some p else none
        | some t          => if arrow then none else some t
        | none            => none
      let fty := (exprCType ctx1 (.member e' f arrow)).getD (.scalar ⟨true, .int_⟩ false)
      let off := match sty with
        | some (.struct tag _ _ _) =>
            ((ctx1.structs.find? (·.name == tag)).bind (fun d =>
              ((layoutOf d).1.find? (·.1 == f)).map (·.2.2))).getD 0
        | _ => 0
      -- a bit-field's bits (bitAt) and declared type
      let bits := match sty with
        | some (.struct tag _ _ _) => (ctx1.structs.find? (·.name == tag)).bind fun d =>
            (d.fields.findIdx? (·.1 == f)).bind fun i =>
              (bitAt d i).bind fun b => (d.fields[i]?).map fun (_, t) => (b, t)
        | _ => none
      let (pre2, base, n2, ctx2) : List CStmt × CExpr × Nat × TyCtx :=
        if arrow then ([], e', n1, ctx1) else match e' with
          | .deref p     => ([], p, n1, ctx1)
          | .index b i   => ([], .addrOf (.index b i), n1, ctx1)
          | v =>
              let (o, n2) := fresh n1
              let oty := sty.getD (.scalar ⟨true, .int_⟩ false)
              let ctx2 := { addVar ctx1 o oty with objs := o :: ctx1.objs }
              ([.obj o oty (.some v)], .addrOf (.var o), n2, ctx2)
      let (c, a') := if arrow then readOf ctx1 e' a else ([], a)
      -- a flexible array member is its first element's address, bounded by
      -- the block it lies in (6.7.2.1p18)
      (pre ++ c ++ pre2, (match bits, fty with
        | some ((s, w), dty), _ => .bitfield base f off s w dty
        | none, .array _ 0 => .field base f off fty
        | none, _ => .deref (.field base f off fty)), n2, ctx2, a')
  | .field p f off ty, n =>
      let (pre, p', n', ctx', a) := elabExprA ctx p n
      (pre, .field p' f off ty, n', ctx', a)
  | .bitfield p f off s w ty, n =>
      let (pre, p', n', ctx', a) := elabExprA ctx p n
      (pre, .bitfield p' f off s w ty, n', ctx', a)
  -- C11 6.5.3.4p2: the size of e's type, e not evaluated
  | .sizeofExpr e, n =>
      ([], (match exprCType ctx e with
            | some ty => .intlit (typeSize ty) .dec "ul"
            | none    => .sizeofExpr e), n, ctx, [])
termination_by e _ => sizeOf e
decreasing_by
  all_goals first
    | (have h := List.sizeOf_lt_of_mem ‹_ ∈ (_ : List CExpr)›; simp at h ⊢; omega)
    | (have := List.sizeOf_lt_of_mem ‹_ ∈ _›; simp only [Prod.mk.sizeOf_spec] at *; simp_wf; omega)
    | (cases ‹CType› <;> simp_wf <;> omega)
    | simp_wf; omega
    | simp_wf

-- an expression whose value a statement uses
private def elabExpr (ctx : TyCtx) (e : CExpr) (n : Nat) : List CStmt × CExpr × Nat × TyCtx :=
  let (pre, e', n', ctx', a) := elabExprA ctx e n
  (pre ++ (readOf ctx' e' a).1, e', n', ctx')

-- hoistTop: a declaration at the top level of a (already-elaborated) case
-- body becomes a bare, non-const redeclaration — hoisted ahead of the
-- switch's dispatch, so the object exists even when control jumps to a
-- later case (C11 6.8.4.2p7's example; 6.2.4p6: the object's lifetime is
-- the enclosing block's, not the declaration's) — plus, left in the body's
-- own place, an assignment of its initializer (nothing, if it had none).
-- Dropping const is safe: the surface program already passed the const
-- check, so nothing else in the function ever assigns to this name; the
-- hoisted name is assigned only here, where it was initialized. Only a
-- top-level decl is hoisted; one nested inside an inner if/while/etc. keeps
-- its own scope and is left alone. A memory object stays in its place: the
-- switch body's block allocates it on entry (blockObjs), so it exists in
-- every case, and its obj statement sets it, const kept.
private def hoistTop : CStmt → List CStmt × List CStmt
  | .decl n ty (.some e)              => ([.assign "=" (.var n) e], [.decl n (unconst ty) .none])
  | .decl n ty .none                  => ([], [.decl n (unconst ty) .none])
  | .codeLoc l (.decl n ty (.some e)) => ([.codeLoc l (.assign "=" (.var n) e)], [.decl n (unconst ty) .none])
  | .codeLoc _ (.decl n ty .none)     => ([], [.decl n (unconst ty) .none])
  | other                             => ([other], [])

-- hoistBody: apply hoistTop to every top-level statement of an already-
-- elaborated case body, in order; returns (the case's own residual body,
-- the declarations hoisted out of it)
private def hoistBody (body : List CStmt) : List CStmt × List CStmt :=
  (body.flatMap (fun s => (hoistTop s).1), body.flatMap (fun s => (hoistTop s).2))

-- buildOr: (t == (ty)v1) || (t == (ty)v2) || ... for a list of switch case
-- values; each case constant converts to the controlling expression's own
-- (promoted) type ty before the comparison (C11 6.8.4.2p5)
private def buildOr (t : String) (ty : CType) : List Int → CExpr
  | []        => .intlit 0 .dec ""
  | [v]       => .binop "==" (.var t) (.cast ty (litOf v))
  | v :: rest => .binop "||" (.binop "==" (.var t) (.cast ty (litOf v))) (buildOr t ty rest)

-- buildKChain: if (t==c1) k=1; else if (t==c2) k=2; ... — explicit cases
-- only, in source order, each setting k to its own 1-based position. A
-- default case contributes no branch: k keeps its initializer (the
-- default's own position) when nothing explicit matches.
private def buildKChain (ctx : TyCtx) (t : String) (ty : CType) (kName : String) :
    List (Nat × CaseLabel) → List CStmt
  | []                  => []
  | (_, .dflt) :: rest  => buildKChain ctx t ty kName rest
  | (_, .explicit []) :: rest => buildKChain ctx t ty kName rest
  | (i, .explicit vals) :: rest =>
    let elseBranch := buildKChain ctx t ty kName rest
    [.ite (buildOr t ty (vals.filterMap (constValue []))) [mkAssign ctx (.var kName) (.intlit (i : Int) .dec "")]
          (if elseBranch.isEmpty then .none else .some elseBranch)]

-- test at the loop's line
private def atLoop (ctx : TyCtx) (ss : List CStmt) : List CStmt :=
  match ctx.loc with
  | some l => ss.map (.codeLoc l)
  | none => ss

-- whlWithCond: build a while from (condPre, cond', body).
-- pure condition (empty condPre) keeps the simple form unchanged.
-- side-effecting condition restructures so condPre runs each iteration:
--   while (1) { condPre; if cond' then () else break; body }
-- this is the standard loop-with-effectful-condition desugaring.
private def whlWithCond (ctx : TyCtx) (condPre : List CStmt) (cond' : CExpr)
    (body : List CStmt) : List CStmt :=
  if condPre.isEmpty then
    [CStmt.whl cond' body]
  else
    -- the condition's objects are the loop's, one each for every pass
    wrapObjs [CStmt.whl (.intlit 1 .dec "") (atLoop ctx (condPre ++ [CStmt.ite cond' [] (.some [CStmt.brk])]) ++ body)]

-- a loop's continue label, when its body has a continue (C11 6.8.6.2p2)
private def contFor (body : List CStmt) (n : Nat) : Option String × Nat :=
  if body.any contIn then let (l, m) := fresh n; (some l, m) else (none, n)

-- elaborate a list of call arguments left-to-right; inner calls lifted by elabExpr;
-- each argument is then cast to its parameter's type (C11 6.5.2.2p7).
-- used by call-position cases in elabStmt to keep the outer call in place;
-- the arguments have no order between them (6.5.2.2p10), and their
-- accesses are returned, after a0 (a callee's)
private def elabCallArgs (ctx : TyCtx) (params : List Param) (args : List CExpr) (n : Nat)
    (a0 : List Access := []) : List CStmt × List CExpr × Nat × TyCtx × List Access :=
  let (pre, args', n1, ctx1, acc) := args.attach.foldl
    (fun (acc : List CStmt × List CExpr × Nat × TyCtx × List Access) ⟨e, _⟩ =>
      let (preAcc, esAcc, nAcc, ctxAcc, aAcc) := acc
      let (pre1, e', n1, ctx1, a1) := elabExprA ctxAcc e nAcc
      let (c, ae) := readOf ctx1 e' a1
      (preAcc ++ pre1 ++ c ++ unseqCheck ctx1 aAcc ae, esAcc ++ [e'], n1, ctx1, aAcc ++ ae))
    ([], [], n, ctx, a0)
  (pre, castArgsAt ctx1 params args', n1, ctx1, acc)

-- a call through a pointer: the callee as an argument before the rest,
-- read before their statements (calleeFirst); the callee's name for
-- messages, the call, its result type, and the accesses
private def elabPtrCall (ctx : TyCtx) (fe : CExpr) (args : List CExpr) (n : Nat) :
    List CStmt × String × CExpr × Option CType × Nat × TyCtx × List Access :=
  let (pre0, fe', n0, ctx0, a0) := elabExprA ctx fe n
  let (c0, af) := readOf ctx0 fe' a0
  -- the callee's type, which its temporary keeps
  let sig := fnSig ctx0 fe'
  let (pre, es, n1, ctx1, acc) := elabCallArgs ctx0 ((sig.map (·.2)).getD []) args n0 af
  let (b, fe'', n2, ctx2) := calleeFirst ctx1 fe' pre n1
  (pre0 ++ c0 ++ b ++ pre, calleeName fe, .callPtr fe'' es, sig.map (·.1), n2, ctx2, acc)

mutual

-- elabStmt: for_ and dowhile eliminated; incdec and compound-assign elaborated;
-- conditions and scrutinees elaborated; side-effecting conditions restructured.
-- equation style; termination_by ignores the counter (structural on first argument).
-- retTy: the enclosing function's declared return type, fixed for the whole
-- traversal, used to cast `return` expressions (C11 6.8.6.4p3).
private def elabStmt (retTy : CType) (ctx : TyCtx) : CStmt → Nat → List CStmt × Nat × TyCtx
  | .exprstmt (.incdec op _ target), n =>
      -- value discarded; pos irrelevant at statement position
      let delta := if op == "++" then "+" else "-"
      let (tPre, target', n', ctx', aT) := elabExprA ctx target n
      -- its store against the late writes inside its operand, as E += 1's
      -- (C11 6.5.2.4p2, 6.5.16p3)
      (tPre ++ storeCheck ctx' ⟨one, true, target', true⟩ aT ++
         [mkAssign ctx' target' (.binop delta target' (.intlit 1 .dec ""))], n', ctx')
  -- call-position: entire exprstmt is a call; elaborate+cast args only, keep call in place
  | .exprstmt (.call f args), n =>
      let (pre, args', n', ctx', _) := elabCallArgs ctx (((calleeSig ctx f).map (·.2)).getD []) args n
      (pre ++ [.exprstmt (.call f args')], n', ctx')
  -- through a pointer: the callee first, as an argument before the rest
  | .exprstmt (.callPtr fe args), n =>
      let (pre, _, call, _, n', ctx', _) := elabPtrCall ctx fe args n
      (pre ++ [.exprstmt call], n', ctx')
  | .exprstmt e, n =>
      let (pre, e', n', ctx') := elabExpr ctx e n
      -- a void expression leaves no value to evaluate
      (pre ++ (if (exprCType ctx e).any isVoid then [] else [.exprstmt e']), n', ctx')
  -- call-position: decl initializer is a call. args are cast per callee's params;
  -- if the callee's return type differs from name's declared type, the call's
  -- result can't be cast in place (a bare call must stay in statement position,
  -- never nested inside a .cast), so it's decomposed into a same-typed temp
  -- decl followed by name's own decl, cast-initialized from the temp — one
  -- declaration, not a bare decl plus a separate assignment: the latter
  -- would be rejected as AssignToConst when name is const, even though a
  -- decl's own initializer (unlike an assignment) is never subject to that
  -- check, and this is name's one and only initialization either way.
  | .decl name ty (.some (.call f args)), n =>
      let (pre, args', n1, ctx1, _) := elabCallArgs ctx (((calleeSig ctx f).map (·.2)).getD []) args n
      match (calleeSig ctx1 f).map (·.1) with
      | .none =>
          (pre ++ [.decl name ty (.some (.call f args'))], n1, addVar ctx1 name ty)
      | .some cfRet =>
          if !ctx1.objs.contains name && sameType ty cfRet then
            (pre ++ [.decl name ty (.some (.call f args'))], n1, addVar ctx1 name ty)
          else
            let (t, n2) := fresh n1
            let ctx2 := addVar ctx1 t cfRet
            let ctx3 := addVar ctx2 name ty
            (pre ++ [.decl t cfRet (.some (.call f args')),
                     mkDecl ctx3 name ty (.var t)],
             n2, ctx3)
  -- through a pointer, as a call by name
  | .decl name ty (.some (.callPtr fe args)), n =>
      let (pre, _, call, ret, n1, ctx1, _) := elabPtrCall ctx fe args n
      match ret with
      | .none =>
          (pre ++ [.decl name ty (.some call)], n1, addVar ctx1 name ty)
      | .some cfRet =>
          if !ctx1.objs.contains name && sameType ty cfRet then
            (pre ++ [.decl name ty (.some call)], n1, addVar ctx1 name ty)
          else
            let (t, n2) := fresh n1
            let ctx2 := addVar ctx1 t cfRet
            let ctx3 := addVar ctx2 name ty
            (pre ++ [.decl t cfRet (.some call), mkDecl ctx3 name ty (.var t)], n2, ctx3)
  -- C11 6.7.9: an initializer list sets the subobjects it names, the rest
  -- zero; its expressions run in order, each converted to its subobject's
  -- type, then the object takes the whole value; a scalar's is its one
  -- expression (p11)
  | .decl name ty (.some init), n =>
    match initItems (initWalk ctx) ty (some init) with
    | none =>
      let (pre, e', n', ctx') := elabExpr ctx init n
      (pre ++ [mkDecl ctx' name ty e'], n', addVar ctx' name ty)
    | some items =>
      match resolveInit (initWalk ctx) false ty items with
      | .ok (leaves, _) =>
        match ty, leaves with
        | .array _ _, _ | .struct _ _ _ _, _ =>
          let ls := settle leaves
          -- newest first, so a long list is linear
          let (its, n1, ctx1) := ls.foldl (fun (its, n, c) (_, lty, _, _, e) =>
              let (pre, e', n', c') := elabExpr c e n
              ((pre, e', lty) :: its, n', c')) ([], n, ctx)
          let (pre, vs, n2) := inTurn ctx1 its.reverse n1
          (pre ++ [.obj name ty (.some (.agg ty (ls.zip vs |>.map fun ((p, lty, off, b, _), v) => (p, off, b, lty, v))))],
           n2, addVar ctx1 name ty)
        | _, [(_, _, _, _, e)] =>
          let (pre, e', n', ctx') := elabExpr ctx e n
          (pre ++ [mkDecl ctx' name ty e'], n', addVar ctx' name ty)
        | _, _ => ([.decl name ty (.some (.initList items))], n, addVar ctx name ty)
      -- the type checker rejects it first
      | .error _ => ([.decl name ty (.some (.initList items))], n, addVar ctx name ty)
  | .decl name ty .none, n =>
      ([if ctx.objs.contains name then .obj name ty .none else .decl name ty .none],
       n, addVar ctx name ty)
  | .ret (.some e), n =>
      let (pre, e', n', ctx') := elabExpr ctx e n
      (pre ++ [.ret (.some (castIfNeeded ctx' retTy e'))], n', ctx')
  | .ret .none, n =>
      ([.ret .none], n, ctx)
  | .for_ ini cond step body, n =>
      -- for (ini?, cond?, step?) body → [ini?] ++ whlWithCond on elaborated cond
      let (iniSs, n1, ctx1) := match ini with
        | .none   => ([], n, ctx)
        | .some i => elabStmt retTy ctx i n
      let (condPre, condExpr, n2, ctx2) : List CStmt × CExpr × Nat × TyCtx := match cond with
        | .none   => ([], CExpr.intlit 1 .dec "", n1, ctx1)
        | .some c => elabExpr ctx1 c n1
      -- a continue's label, before the step
      let (cl, n2) := contFor body n2
      let (bodySs, n3, ctx3) := elabStmts retTy { ctx2 with contLbl := cl } body n2
      let (stepSs, n4, ctx4) := match step with
        | .none    => ([], n3, ctx3)
        | .some st => elabStmt retTy ctx3 st n3
      -- a for is a block, its init's, condition's and step's objects its own
      (wrapObjs (iniSs ++ whlWithCond ctx condPre condExpr
          (wrapObjs bodySs ++ atLoop ctx (cl.toList.map .label) ++ stepSs)), n4,
       { ctx4 with contLbl := ctx.contLbl })
  | .dowhile cond body, n =>
      -- while(1) { body; condPre; if cond' {} else { break } } — single body, test after
      let (condPre, cond', n0, ctx0) : List CStmt × CExpr × Nat × TyCtx := elabExpr ctx cond n
      -- a continue's label, before the test
      let (cl, n0) := contFor body n0
      let (bodySs, n', ctx') := elabStmts retTy { ctx0 with contLbl := cl } body n0
      (wrapObjs [CStmt.whl (.intlit 1 .dec "")
          (wrapObjs bodySs ++ atLoop ctx (cl.toList.map .label ++ condPre ++
            [CStmt.ite cond' [] (.some [CStmt.brk])]))], n', { ctx' with contLbl := ctx.contLbl })
  | .ite c thn els, n =>
      -- condition evaluated once; condPre runs before the branch
      let (condPre, c', n0, ctx0) : List CStmt × CExpr × Nat × TyCtx := elabExpr ctx c n
      let (thnSs, n1, ctx1) := elabStmts retTy ctx0 thn n0
      let (els', n2, ctx2) : Option (List CStmt) × Nat × TyCtx := match els with
        | .none    => (.none, n1, ctx1)
        | .some ls => let (lsSs, n', ctx') := elabStmts retTy ctx1 ls n1; (.some (wrapObjs lsSs), n', ctx')
      let iteSs : List CStmt := [CStmt.ite c' (wrapObjs thnSs) els']
      -- an if is a block, its condition's objects its own (6.8.4p3)
      (wrapObjs (condPre ++ iteSs), n2, ctx2)
  | .whl c body, n =>
      -- condition re-evaluated each iteration; effectful condition restructured
      let (condPre, c', n0, ctx0) : List CStmt × CExpr × Nat × TyCtx := elabExpr ctx c n
      -- a continue's label, at the body's end
      let (cl, n0) := contFor body n0
      let (bodySs, n', ctx') := elabStmts retTy { ctx0 with contLbl := cl } body n0
      (whlWithCond ctx condPre c' (wrapObjs bodySs ++ atLoop ctx (cl.toList.map .label)), n',
       { ctx' with contLbl := ctx.contLbl })
  -- one lowering for every switch (C11 6.8.4.2), no matter its case shapes:
  --   T t = <scrutinee>; U x; ...; int k = d;
  --   if (t == (T)c1) k = 1; else if (t == (T)c2) k = 2; ...
  --   while (1) { if (k <= 1) { body1 } ... if (k <= n) { bodyn } break; }
  -- cases are numbered 1..n in source order, default included; the if-chain
  -- only sets k for explicit cases, so k keeps its initializer — the
  -- default's own position, or n+1 if there is none — when nothing
  -- explicit matches. Execution enters at the first matching case (or the
  -- default, wherever it sits) and the "k <= i" guards (not "k == i") keep
  -- every later case's body running too, until a break leaves the one-pass
  -- loop (C11 6.8.6.3) or a return leaves the function; break and return
  -- inside a body are elaborated as written and stay. A continue is a goto
  -- to its loop's label (6.8.6.2p2) and passes through this while (1). A
  -- label a goto names in case i sets k = i, this switch's and every
  -- enclosing one's, so a jump into it runs the later cases too.
  | .switch e cases, n =>
      -- tName's type is the controlling expression's own integer-promoted
      -- type (C11 6.8.4.2p5), not a hardcoded int: an already-≥-int
      -- scrutinee (long, long long, unsigned) keeps its own width, and a
      -- narrower one still promotes to int as it always did. kName selects
      -- which numbered case the while-loop's cascade enters at.
      let (sPre, s', n1, ctx1) : List CStmt × CExpr × Nat × TyCtx := elabExpr ctx e n
      let (tName, n2) := fresh n1
      let scrutTy : CType :=
        match exprIntType ctx1 s' with
        | some it => .scalar (promoteType it) false
        | none    => .scalar ⟨true, .int_⟩ false
      let ctx1' := addVar ctx1 tName scrutTy
      let (kName, n3) := fresh n2
      let kTy : CType := .scalar ⟨true, .int_⟩ false
      let ctx2 := addVar ctx1' kName kTy
      let (lowered, n4, ctx3) := lowerCases retTy ctx2 kName 1 cases n3
      -- number every case entry (default included) 1..n in source order;
      -- an empty body (pycparser's stacked-label shape) is just a body
      let numbered := lowered.mapIdx (fun idx (lbl, body) => (idx + 1, lbl, body))
      let total : Nat := numbered.length
      let d : Int := (numbered.find? (fun (_, lbl, _) => lbl == .dflt)).map (fun (i, _, _) => (i : Int))
        |>.getD ((total : Int) + 1)
      let kDecl := mkDecl ctx1' kName kTy (.intlit d .dec "")
      let withHoist := numbered.map (fun (i, lbl, body) => (i, lbl, hoistBody body))
      let hoisted := withHoist.flatMap (fun (_, _, (_, decls)) => decls)
      let ifChain := buildKChain ctx2 tName scrutTy kName (withHoist.map (fun (i, lbl, _) => (i, lbl)))
      let loopBody :=
        withHoist.map (fun (i, _, (resid, _)) =>
          CStmt.ite (.binop "<=" (.var kName) (.intlit (i : Int) .dec "")) resid .none) ++
        [CStmt.brk]
      let whileLoop := CStmt.whl (.intlit 1 .dec "") loopBody
      -- a switch is a block, its controlling expression's objects its own;
      -- one holding a label a goto names stays a block, as a block does, so
      -- a jump into it enters it and binds t, k and the hoisted with no value
      let ss := sPre ++ [mkDecl ctx1 tName scrutTy s'] ++ hoisted ++ [kDecl] ++ ifChain ++ [whileLoop]
      (if (ss.flatMap labelsIn).any ctx.labels.contains then [.block ss] else wrapObjs ss, n4, ctx3)
  -- call-position: plain assign whose entire rhs is a call; args cast per callee's
  -- params; result decomposed through a temp when the callee's return type
  -- differs from lhs's static type (same reasoning as the decl-init-call case)
  -- compound ops fall through to generic (they expand to binop, not call-position)
  -- this keeps p = twice(p) unchanged (pow2sum pattern; no type info needed; arg is pure var)
  | .assign "=" lhs (.call f args), n =>
      let (lhsPre0, lhs', n0, ctx0, al) := elabExprA ctx lhs n
      let (pre, args', n1, ctx1, aa) := elabCallArgs ctx0 (((calleeSig ctx0 f).map (·.2)).getD []) args n0
      -- C11 6.5.16p3: the store follows the operands' value computations,
      -- not the late side effects inside them; the arguments' own side
      -- effects precede the call, and the call's body is indeterminately
      -- sequenced with all of it (6.5.2.2p10)
      -- the arguments' statements first, then the checks that read their
      -- snapshots
      let lhsPre := lhsPre0 ++ pre ++ unseqCheck ctx1 al aa ++ storeCheck ctx1 ⟨one, true, lhs', true⟩ al
      match (calleeSig ctx1 f).map (·.1) with
      | .none => (lhsPre ++ [.assign "=" lhs' (.call f args')], n1, ctx1)
      | .some cfRet =>
          match typeOf ctx1 [] [] lhs' with
          | .error _  => (lhsPre ++ [.assign "=" lhs' (.call f args')], n1, ctx1)
          | .ok lhsTy =>
              -- only a variable takes a call result directly
              if (match lhs' with | .var _ => true | _ => false) && sameType lhsTy cfRet then
                (lhsPre ++ [.assign "=" lhs' (.call f args')], n1, ctx1)
              else
                -- the target's own accesses have no order with the call
                let (t, n2) := fresh n1
                let ctx2 := addVar ctx1 t cfRet
                (lhsPre ++ [.decl t cfRet (.some (.call f args'))] ++ unseqCheck ctx2 al [callAcc f t] ++
                   [mkAssign ctx2 lhs' (.var t)],
                 n2, ctx2)
  -- through a pointer, as a call by name
  | .assign "=" lhs (.callPtr fe args), n =>
      let (lhsPre0, lhs', n0, ctx0, al) := elabExprA ctx lhs n
      let (pre, name, call, ret, n1, ctx1, aa) := elabPtrCall ctx0 fe args n0
      let lhsPre := lhsPre0 ++ pre ++ unseqCheck ctx1 al aa ++ storeCheck ctx1 ⟨one, true, lhs', true⟩ al
      match ret with
      | .none => (lhsPre ++ [.assign "=" lhs' call], n1, ctx1)
      | .some cfRet =>
          match typeOf ctx1 [] [] lhs' with
          | .error _  => (lhsPre ++ [.assign "=" lhs' call], n1, ctx1)
          | .ok lhsTy =>
              if (match lhs' with | .var _ => true | _ => false) && sameType lhsTy cfRet then
                (lhsPre ++ [.assign "=" lhs' call], n1, ctx1)
              else
                let (t, n2) := fresh n1
                let ctx2 := addVar ctx1 t cfRet
                (lhsPre ++ [.decl t cfRet (.some call)] ++
                   unseqCheck ctx2 al [callAcc name t] ++ [mkAssign ctx2 lhs' (.var t)],
                 n2, ctx2)
  | .assign op lhs rhs, n =>
      -- lhs appears twice: intentional for pure lvalues (var, index with pure index expr);
      -- c evaluates lhs once strictly, so side-effecting lvalues would be wrong here
      let (lhsPre, lhs', n0, ctx0, al0) := elabExprA ctx lhs n
      let (rhsPre, rhs', n1, ctx1, ar0) := elabExprA ctx0 rhs n0
      -- C11 6.5.16p3: the store follows both operands' value computations,
      -- but not the late side effects inside them
      let al := al0 ++ (if (compoundToBinop op).isSome then [⟨one, false, lhs', false⟩] else [])
      let (cr, ar) := readOf ctx1 rhs' ar0
      let chk := cr ++ unseqCheck ctx1 al ar ++ storeCheck ctx1 ⟨one, true, lhs', true⟩ (al ++ ar)
      match compoundToBinop op with
      | .some bop => (lhsPre ++ rhsPre ++ chk ++ [mkAssign ctx1 lhs' (compBin ctx1 bop lhs' rhs')], n1, ctx1)
      | .none     => (lhsPre ++ rhsPre ++ chk ++ [mkAssign ctx1 lhs' rhs'], n1, ctx1)
  -- a block's statements each carry their own location; one holding a
  -- label a goto names stays, so a jump into it enters it
  | .block body, n | .codeLoc _ (.block body), n =>
      let (ss, n', ctx') := elabStmts retTy ctx body n
      (if (ss.flatMap labelsIn).any ctx.labels.contains then [.block ss] else wrapObjs ss, n', ctx')
  -- a label a goto names, then each enclosing switch's k set to its case;
  -- any other is dropped
  | .label l, n =>
      (if ctx.labels.contains l then
         .label l :: ctx.sw.map fun (k, i) => mkAssign ctx (.var k) (.intlit (i : Int) .dec "")
       else [], n, ctx)
  -- numbered by elabFuncs
  | .goto l _, n => ([.goto l 0], n, ctx)
  -- the goto C11 6.8.6.2p2 defines; validate rejected one outside a loop
  | .contin, n => ((ctx.contLbl.map fun cl => [.goto cl 0]).getD [.contin], n, ctx)
  | .codeLoc l s, n =>
      let (stmts, n', ctx') := elabStmt retTy { ctx with loc := some l } s n
      -- a switch's block: the location goes on the statements inside
      (stmts.map (fun t => match t with
         | .block ss => .block (ss.map (.codeLoc l))
         | t         => .codeLoc l t), n', { ctx' with loc := ctx.loc })
  | other, n => ([other], n, ctx)
termination_by s _ => sizeOf s

private def elabStmts (retTy : CType) (ctx : TyCtx) : List CStmt → Nat → List CStmt × Nat × TyCtx
  | [],        n => ([], n, ctx)
  | s :: rest, n =>
      let (sSs,   n1, ctx1) := elabStmt retTy ctx s n
      let (rest', n2, ctx2) := elabStmts retTy ctx1 rest n1
      (sSs ++ rest', n2, ctx2)
termination_by ss _ => sizeOf ss


-- lowerCases: elaborate each case body as written; break and return stay
-- (the uniform switch lowering above numbers and dispatches to them);
-- case i's body with (kName, i) on ctx.sw
private def lowerCases (retTy : CType) (ctx : TyCtx) (kName : String) (i : Nat) :
    List CCase → Nat → List (CaseLabel × List CStmt) × Nat × TyCtx
  | [],                   n => ([], n, ctx)
  | .mk lbl body :: rest, n =>
      let (bodySs, n1, ctx1) := elabStmts retTy { ctx with sw := (kName, i) :: ctx.sw } body n
      let (rest', n2, ctx2)  := lowerCases retTy { ctx1 with sw := ctx.sw } kName (i + 1) rest n1
      ((lbl, bodySs) :: rest', n2, ctx2)
termination_by cs _ => sizeOf cs

end

-- the names an expression reads
private def namesE : CExpr → List String
  | .var v => [v]
  | .binop _ l r | .index l r => namesE l ++ namesE r
  | .unop _ e | .cast _ e | .addrOf e | .deref e | .field e _ _ _ | .bitfield e _ _ _ _ _ | .quiet e => namesE e
  | .call _ args | .callNp _ args => args.attach.flatMap fun ⟨a, _⟩ => namesE a
  | .callPtr fe args => namesE fe ++ args.attach.flatMap fun ⟨a, _⟩ => namesE a
  | .unseq a b =>
      (a.attach.flatMap fun ⟨(g, _, lv), _⟩ => namesE g ++ namesE lv) ++
      (b.attach.flatMap fun ⟨(g, _, lv), _⟩ => namesE g ++ namesE lv)
  | .agg _ items => items.attach.flatMap fun ⟨(_, _, _, _, e), _⟩ => namesE e
  | _ => []
termination_by e => sizeOf e
decreasing_by all_goals first
  | decreasing_tactic
  | (have := List.sizeOf_lt_of_mem ‹_ ∈ _›; simp only [Prod.mk.sizeOf_spec] at this; simp_wf; omega)

-- the names a core statement reads; a snapshot temporary's own
-- declaration and assignment do not read it
private def namesS : CStmt → List String
  | .decl _ _ init | .obj _ _ init => init.elim [] namesE
  | .assign _ (.var _) r => namesE r
  | .assign _ l r => namesE l ++ namesE r
  | .ite c thn els =>
      namesE c ++ thn.attach.flatMap (fun ⟨s, _⟩ => namesS s) ++
      (match els with | none => [] | some ls => ls.attach.flatMap fun ⟨s, _⟩ => namesS s)
  | .whl c body => namesE c ++ body.attach.flatMap fun ⟨s, _⟩ => namesS s
  | .ret v => v.elim [] namesE
  | .exprstmt e => namesE e
  | .block body => body.attach.flatMap fun ⟨s, _⟩ => namesS s
  | .codeLoc _ s => namesS s
  | _ => []
termination_by s => sizeOf s
decreasing_by all_goals first
  | (have h := List.sizeOf_lt_of_mem ‹_ ∈ (_ : List CStmt)›; simp at h ⊢; omega)
  | simp_wf; omega

-- a snapshot statement (C11 6.5p2's) no one reads: the declaration of or
-- an assignment to an unread snapshot temporary, or an if on snapshots
-- left with nothing to do
private def deadSnap (used : List String) : CStmt → Bool
  | .decl x _ _ | .assign _ (.var x) _ => x.startsWith "__cs" && !used.contains x
  | .ite c [] none | .ite c [] (some []) =>
      let ns := namesE c
      !ns.isEmpty && ns.all (·.startsWith "__cs")
  | _ => false

mutual
-- drop the dead snapshot statements
private def pruneS (used : List String) : CStmt → List CStmt
  | .ite c thn els =>
      let s := CStmt.ite c (pruneL used thn) (pruneO used els)
      if deadSnap used s then [] else [s]
  | .whl c body => [.whl c (pruneL used body)]
  | .block body => [.block (pruneL used body)]
  | .codeLoc l s => (pruneS used s).map (.codeLoc l)
  | s => if deadSnap used s then [] else [s]

private def pruneL (used : List String) : List CStmt → List CStmt
  | [] => []
  | s :: ss => pruneS used s ++ pruneL used ss

private def pruneO (used : List String) : Option (List CStmt) → Option (List CStmt)
  | none => none
  | some ss => some (pruneL used ss)
end

-- until no snapshot is left unread: dropping one can leave another unread
private def pruneSnaps (body : List CStmt) : Nat → List CStmt
  | 0 => body
  | k + 1 =>
      let body' := pruneL (body.flatMap namesS) body
      if body' == body then body else pruneSnaps body' k

mutual
-- number the gotos from n in statement order, so each names its own position
private def numS : CStmt → Nat → CStmt × Nat
  | .ite c thn els, n =>
      let (thn, n) := numL thn n
      let (els, n) := numO els n
      (.ite c thn els, n)
  | .whl c body, n => let (b, n) := numL body n; (.whl c b, n)
  | .block body, n => let (b, n) := numL body n; (.block b, n)
  | .codeLoc l s, n => let (s, n) := numS s n; (.codeLoc l s, n)
  | .goto l _, n => (.goto l n, n + 1)
  | s, n => (s, n)

private def numL : List CStmt → Nat → List CStmt × Nat
  | [], n => ([], n)
  | s :: ss, n =>
      let (s, n) := numS s n
      let (ss, n) := numL ss n
      (s :: ss, n)

private def numO : Option (List CStmt) → Nat → Option (List CStmt) × Nat
  | none, n => (none, n)
  | some ss, n => let (ss, n) := numL ss n; (some ss, n)
end

private def elabFuncs (funcTable : List (String × CFunc)) (structs : List CStructDef)
    (statics : List (String × CType)) (lits : Std.HashMap String (List Nat)) (libs : List String) :
    List CFunc → Nat → List CFunc × Nat
  | [],      n => ([], n)
  | f :: fs, n =>
      -- every array, struct and union is an object too (D3), parameters
      -- included, and so is every static and every function's own object
      let objs := statics.map (·.1) ++ f.body.flatMap addrTaken ++
        (f.params.map (fun p => (p.name, p.ty)) ++ f.body.flatMap declaredTypes).filterMap
        (fun (x, ty) => match ty with | .array _ _ | .struct _ _ _ _ => some x | _ => none)
      -- an address-taken parameter is an object too (D3): it is renamed,
      -- and the body starts by declaring the object from it, at the
      -- function's own location
      let atLoc (s : CStmt) : CStmt := match f.loc with | some l => .codeLoc l s | none => s
      let (params, pre, n1) := f.params.foldl (fun (ps, pre, m) p =>
          if objs.contains p.name then
            let (t, m') := fresh m
            (ps ++ [{ p with name := t }], pre ++ [atLoc (.obj p.name p.ty (.some (.var t)))], m')
          else (ps ++ [p], pre, m))
        ([], [], n)
      let initVars := params.map (fun p => (p.name, p.ty)) ++
        f.params.map (fun p => (p.name, p.ty)) ++ f.body.flatMap declaredTypes ++ statics
      let ctx : TyCtx := { vars := initVars, funcs := funcTable, objs := objs, structs := structs,
                           lits, libs, labels := f.body.flatMap gotosIn }
      -- main's closing brace returns 0 from every call (5.1.2.2.3p1)
      let body := if f.name == "main" then f.body ++ [atLoc (.ret (.some (.intlit 0 .dec "")))] else f.body
      let (body', n2, ctx') := elabStmts f.ret ctx body n1
      let (fs',   n3) := elabFuncs funcTable structs statics lits libs fs n2
      -- each pass drops a statement, and a snapshot made at most three
      let body'' := pruneSnaps body' (3 * ctx'.snapN + 1)
      ({ f with params := params, body := (numL (wrapObjs (pre ++ body'')) 0).1 } :: fs', n3)

-- enum pre-pass: substitute enumConst and enum type references before elaboration

private def enumValFlat (enums : List CEnumDef) : List (String × Int) :=
  enums.flatMap (fun e => e.members)

private def enumValOf (flat : List (String × Int)) (name : String) : Int :=
  (flat.find? (fun p => p.1 == name)).map (·.2) |>.getD 0

private def resolveEnumsType (enums : List CEnumDef) : CType → CType
  | .enum n c => .scalar ((resolveIntType enums (.enum n c)).toOption.getD ⟨true, .int_⟩) c
  | .ptr p c  => .ptr (resolveEnumsType enums p) c
  | .array e n => .array (resolveEnumsType enums e) n
  | .fn r ps  => .fn (resolveEnumsType enums r) (ps.attach.map (fun ⟨p, _⟩ => resolveEnumsType enums p))
  | other     => other

private def resolveEnumsExpr (enums : List CEnumDef) : CExpr → CExpr
  | .enumConst n    => .intlit (enumValOf (enumValFlat enums) n) .dec ""
  | .binop op l r   => .binop op (resolveEnumsExpr enums l) (resolveEnumsExpr enums r)
  | .unop op e      => .unop op (resolveEnumsExpr enums e)
  | .index b i      => .index (resolveEnumsExpr enums b) (resolveEnumsExpr enums i)
  | .ternary c t f  => .ternary (resolveEnumsExpr enums c)
                                (resolveEnumsExpr enums t)
                                (resolveEnumsExpr enums f)
  | .comma a b      => .comma (resolveEnumsExpr enums a) (resolveEnumsExpr enums b)
  | .incdec op p e  => .incdec op p (resolveEnumsExpr enums e)
  | .cast ty e      => .cast (resolveEnumsType enums ty) (resolveEnumsExpr enums e)
  | .assign op l r  => .assign op (resolveEnumsExpr enums l) (resolveEnumsExpr enums r)
  | .call f args    => .call f (args.attach.map (fun ⟨e, _⟩ => resolveEnumsExpr enums e))
  | .callNp f args  => .callNp f (args.attach.map (fun ⟨e, _⟩ => resolveEnumsExpr enums e))
  | .callPtr fe args => .callPtr (resolveEnumsExpr enums fe)
      (args.attach.map (fun ⟨e, _⟩ => resolveEnumsExpr enums e))
  | .addrOf e       => .addrOf (resolveEnumsExpr enums e)
  | .deref e        => .deref (resolveEnumsExpr enums e)
  | .sizeofExpr e   => .sizeofExpr (resolveEnumsExpr enums e)
  | .member e f a   => .member (resolveEnumsExpr enums e) f a
  | .initList its   => .initList (its.attach.map fun ⟨(d, e), _⟩ => (d, resolveEnumsExpr enums e))
  | .compound ty its => .compound (resolveEnumsType enums ty)
      (its.attach.map fun ⟨(d, e), _⟩ => (d, resolveEnumsExpr enums e))
  | .agg ty its     => .agg (resolveEnumsType enums ty)
      (its.attach.map fun ⟨(d, o, b, t, e), _⟩ => (d, o, b, resolveEnumsType enums t, resolveEnumsExpr enums e))
  | other           => other
termination_by e => sizeOf e
decreasing_by
  all_goals first
    | (have h := List.sizeOf_lt_of_mem ‹_ ∈ (_ : List CExpr)›; simp at h ⊢; omega)
    | (have := List.sizeOf_lt_of_mem ‹_ ∈ _›; simp only [Prod.mk.sizeOf_spec] at *; simp_wf; omega)
    | simp_wf; omega
    | simp_wf

mutual

private def resolveEnumsStmt (enums : List CEnumDef) : CStmt → CStmt
  | .decl n ty init =>
      .decl n (resolveEnumsType enums ty) (init.map (resolveEnumsExpr enums))
  | .obj n ty init =>
      .obj n (resolveEnumsType enums ty) (init.map (resolveEnumsExpr enums))
  | .assign op lhs rhs =>
      .assign op (resolveEnumsExpr enums lhs) (resolveEnumsExpr enums rhs)
  | .ite c thn els =>
      .ite (resolveEnumsExpr enums c)
           (thn.attach.map (fun ⟨s, _⟩ => resolveEnumsStmt enums s))
           (match els with
            | .none    => .none
            | .some ls => .some (ls.attach.map (fun ⟨s, _⟩ => resolveEnumsStmt enums s)))
  | .whl c body =>
      .whl (resolveEnumsExpr enums c) (body.attach.map (fun ⟨s, _⟩ => resolveEnumsStmt enums s))
  | .dowhile c body =>
      .dowhile (resolveEnumsExpr enums c) (body.attach.map (fun ⟨s, _⟩ => resolveEnumsStmt enums s))
  | .for_ (.some ini) cond (.some stp) body =>
      .for_ (.some (resolveEnumsStmt enums ini)) (cond.map (resolveEnumsExpr enums))
            (.some (resolveEnumsStmt enums stp)) (body.attach.map (fun ⟨s, _⟩ => resolveEnumsStmt enums s))
  | .for_ (.some ini) cond .none body =>
      .for_ (.some (resolveEnumsStmt enums ini)) (cond.map (resolveEnumsExpr enums))
            .none (body.attach.map (fun ⟨s, _⟩ => resolveEnumsStmt enums s))
  | .for_ .none cond (.some stp) body =>
      .for_ .none (cond.map (resolveEnumsExpr enums))
            (.some (resolveEnumsStmt enums stp)) (body.attach.map (fun ⟨s, _⟩ => resolveEnumsStmt enums s))
  | .for_ .none cond .none body =>
      .for_ .none (cond.map (resolveEnumsExpr enums))
            .none (body.attach.map (fun ⟨s, _⟩ => resolveEnumsStmt enums s))
  | .switch scrut cases =>
      .switch (resolveEnumsExpr enums scrut)
              (cases.attach.map (fun ⟨c, _⟩ => resolveEnumsCase enums c))
  | .ret v      => .ret (v.map (resolveEnumsExpr enums))
  | .exprstmt e => .exprstmt (resolveEnumsExpr enums e)
  | .block body => .block (body.attach.map (fun ⟨s, _⟩ => resolveEnumsStmt enums s))
  | .codeLoc l s => .codeLoc l (resolveEnumsStmt enums s)
  | .brk => .brk
  | .label n => .label n
  | .goto l i => .goto l i
  | .contin => .contin
  | .badCall f b args => .badCall f b (args.map (resolveEnumsExpr enums))
termination_by s => sizeOf s
decreasing_by
  all_goals first
    | (have h := List.sizeOf_lt_of_mem ‹_ ∈ (_ : List CCase)›; simp at h ⊢; omega)
    | (have h := List.sizeOf_lt_of_mem ‹_ ∈ (_ : List CStmt)›; simp at h ⊢; omega)
    | simp_wf; omega

private def resolveEnumsCase (enums : List CEnumDef) : CCase → CCase
  | .mk (.explicit vs) body =>
      .mk (.explicit (vs.map (resolveEnumsExpr enums))) (body.attach.map (fun ⟨s, _⟩ => resolveEnumsStmt enums s))
  | .mk .dflt body => .mk .dflt (body.attach.map (fun ⟨s, _⟩ => resolveEnumsStmt enums s))
termination_by c => sizeOf c
decreasing_by
  all_goals first
    | (have h := List.sizeOf_lt_of_mem ‹_ ∈ (_ : List CStmt)›; simp at h ⊢; omega)
    | simp_wf; omega

end

private def resolveEnumsFunc (enums : List CEnumDef) (f : CFunc) : CFunc :=
  { f with
    ret    := resolveEnumsType enums f.ret
    params := f.params.map (fun p => { p with ty := resolveEnumsType enums p.ty })
    body   := f.body.map (resolveEnumsStmt enums) }

def resolveEnumsProg (prog : CProgram) : CProgram :=
  { prog with
    functions := prog.functions.map (resolveEnumsFunc prog.enums)
    statics   := prog.statics.map (fun s => { s with
      ty := resolveEnumsType prog.enums s.ty, init := s.init.map (resolveEnumsExpr prog.enums) })
    structs   := prog.structs.map (fun d =>
      { d with fields := d.fields.map (fun (n, t) => (n, resolveEnumsType prog.enums t)) }) }

-- a call through a declaration without a prototype whose promoted
-- arguments match the callee's parameters (C11 6.5.2.2p6) is a call
-- through its prototype, whose conversions give the same values
def matchNp (prog : CProgram) : CProgram :=
  let funcTable := prog.functions.map (fun f => (f.name, f))
  let statics := prog.statics.map (fun s => (s.name, s.ty)) ++
    prog.functions.map (fun f => (fnObj f.name, fnType f))
  let fix (f : CFunc) : CFunc :=
    let ctx : TyCtx := { vars := f.params.map (fun p => (p.name, p.ty)) ++
                           f.body.flatMap declaredTypes ++ statics,
                         funcs := funcTable, structs := prog.structs, lits := prog.lits,
                         libs := prog.libs }
    let ok (a : CExpr) (p : Param) : Bool := match typeOf ctx [] [] a with
      | .ok t => compatible prog.enums (argPromote t) (stripTopConst p.ty)
      | .error _ => false
    let g (e : CExpr) : CExpr := match e with
      | .callNp n args => match calleeSig ctx n with
        | some (_, ps) =>
          if args.length == ps.length && (args.zip ps).all (fun (a, p) => ok a p)
          then .call n args else e
        | none => e
      | _ => e
    { f with body := f.body.map fun s => Id.run (mapS (m := Id) (pure ∘ g) s) }
  { prog with functions := prog.functions.map fix }

-- each integer constant expression in an address constant by its value
private def foldConsts (e : CExpr) : CExpr :=
  match constValue [] e with
  | some v => litOf v
  | none => match e with
    | .addrOf x     => .addrOf (foldConsts x)
    | .index b i    => .index (foldConsts b) (foldConsts i)
    | .binop op l r => .binop op (foldConsts l) (foldConsts r)
    | .cast ty x    => .cast ty (foldConsts x)
    | .member x f a => .member (foldConsts x) f a
    | .deref x      => .deref (foldConsts x)
    | _             => e
termination_by sizeOf e

-- a static's initializer, a constant (validate): an integer one is its
-- value, a pointer one an address, an arithmetic one (6.6p8) its
-- elaborated expression, each ?: its chosen arm (foldICE), which
-- initStatics evaluates as the run does, an invalid operation's NaN
-- positive (Env.fold)
private def elabConst (ctx : TyCtx) (ty : CType) (e : CExpr) : CExpr :=
  match ty with
  | .ptr _ _ => castIfNeeded ctx ty (elabExpr ctx (foldConsts e) 0).2.1
  | _ => match constValue [] e with
    | some v => castIfNeeded ctx ty (litOf v)
    | none   =>
      if ty matches .scalar _ _ | .float _ _ then
        castIfNeeded ctx ty (elabExpr ctx ((foldICE [] e).getD e) 0).2.1
      else e

-- an initializer list's: each subobject's (C11 6.7.9p4)
private def elabStatic (ctx : TyCtx) (s : CStatic) : CStatic :=
  { s with init := s.init.map fun e => match initItems (initWalk ctx) s.ty (some e) with
    | some items => match resolveInit (initWalk ctx) false s.ty items, s.ty with
      | .ok (leaves, _), .array _ _ | .ok (leaves, _), .struct _ _ _ _ =>
        .agg s.ty ((settle leaves).map fun (p, lty, off, b, e) => (p, off, b, lty, elabConst ctx lty e))
      | .ok ([(_, _, _, _, e)], _), _ => elabConst ctx s.ty e
      | _, _ => e
    | none => elabConst ctx s.ty e }

def elabProg (prog : CProgram) : CProgram :=
  let prog' := matchNp (resolveEnumsProg prog)
  let funcTable := prog'.functions.map (fun f => (f.name, f))
  -- each function's own object too, whose address its designator is
  let statics := prog'.statics.map (fun s => (s.name, s.ty)) ++
    prog'.functions.map (fun f => (fnObj f.name, fnType f)) ++ libObjs prog'.libs
  let ctx : TyCtx := { vars := statics, funcs := funcTable, objs := statics.map (·.1),
                       structs := prog'.structs, lits := prog'.lits, libs := prog'.libs }
  let (fns', _) := elabFuncs funcTable prog'.structs statics prog'.lits prog'.libs prog'.functions
    (initCounter prog')
  { prog' with functions := fns', statics := prog'.statics.map (elabStatic ctx) }
