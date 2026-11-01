import CSemantics.Types

-- fresh temp names: __ct0, __ct1, ...
-- counter passed explicitly; returned incremented
def fresh (n : Nat) : String × Nat := (s!"__ct{n}", n + 1)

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
  | .call _ args     => args.attach.flatMap (fun ⟨e, _⟩ => addrTakenExpr e)
  | .assign _ l r    => addrTakenExpr l ++ addrTakenExpr r
  | .cast _ e        => addrTakenExpr e
  | .addrOf e        => addrTakenExpr e
  | .deref e         => addrTakenExpr e
  | .member e _ _    => addrTakenExpr e
  | _                => []
termination_by e => sizeOf e
decreasing_by
  all_goals first
    | (have h := List.sizeOf_lt_of_mem ‹_ ∈ (_ : List CExpr)›; simp at h ⊢; omega)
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
  | _    => .none

-- residuals from elabExpr are pure except for calls; comma discards first's value
-- but must still call it when it contains a call
private def containsCall : CExpr → Bool
  | .call _ _    => true
  | .binop _ l r => containsCall l || containsCall r
  | .unop _ e    => containsCall e
  | .index b i   => containsCall b || containsCall i
  | .cast _ e    => containsCall e
  | .addrOf e    => containsCall e
  | .deref e     => containsCall e
  | .member e _ _ => containsCall e
  | .field p _ _ _ => containsCall p
  | _            => false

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
-- test: pointers by pointee, integers by integer type)
private def sameType (a b : CType) : Bool :=
  match decay a, decay b with
  | .ptr p _, .ptr q _ => p == q
  | .struct _ _ _ _, _ | _, .struct _ _ _ _ => stripTopConst a == stripTopConst b
  | _, _               => destIntType a == destIntType b

-- wrap e in a cast to destTy when e's static type differs from destTy (C11
-- 6.5.16.1 assignment / 6.7.9p11 initialization / 6.5.2.2p7 argument passing /
-- 6.8.6.4p3 return). For a pointer destTy, a cast is wrapped only when e is a
-- null pointer constant, or its pointee gains destTy's own top-level const
-- (ADR 0002 D2); already-equal pointers are left alone, as is anything
-- checkAssignable has already rejected upstream. Left alone when either side
-- isn't a resolvable scalar IntType (array; or a typeOf failure, which
-- validate's own checks reject separately).
private def castIfNeeded (ctx : TyCtx) (destTy : CType) (e : CExpr) : CExpr :=
  match destTy, (exprCType ctx e).map decay with
  | .ptr destPointee _, srcTy =>
    if isNullPtrConst [] e then .cast destTy e
    else match srcTy with
      | some (.ptr srcPointee _) =>
        if stripTopConst destPointee == stripTopConst srcPointee && destPointee != srcPointee
        then .cast destTy e
        else e
      | _ => e
  -- C11 6.3.1.2: a pointer source is compared with null, not truncated
  | .scalar ⟨_, .bool_⟩ _, some (.ptr _ _) => .cast destTy e
  | _, _ =>
    match destIntType destTy, exprIntType ctx e with
    | some want, some got => if got == want then e else .cast destTy e
    | _, _                 => e

-- cast e to lhs's own static type; used at assignment sites, where the
-- destination is an expression (a variable or array element) rather than a
-- CType already in hand
private def castToExprType (ctx : TyCtx) (lhs e : CExpr) : CExpr :=
  match typeOf ctx [] [] lhs with
  | .error _   => e
  | .ok destTy => castIfNeeded ctx destTy e

private def mkAssign (ctx : TyCtx) (lhs rhs : CExpr) : CStmt :=
  .assign "=" lhs (castToExprType ctx lhs rhs)

-- a memory object is declared by obj, every other variable by decl
private def mkDecl (ctx : TyCtx) (name : String) (ty : CType) (e : CExpr) : CStmt :=
  if ctx.objs.contains name then .obj name ty (.some (castIfNeeded ctx ty e))
  else .decl name ty (.some (castIfNeeded ctx ty e))

-- cast args[i] to params[i]'s type. Length-preserving even when args and
-- params differ in length (an arity mismatch validate rejects separately).
private def castArgsAt (ctx : TyCtx) : List Param → List CExpr → List CExpr
  | [], args => args
  | _,  []   => []
  | p :: ps, a :: as' => castIfNeeded ctx p.ty a :: castArgsAt ctx ps as'

private def castArgsTo (ctx : TyCtx) (callee : String) (args : List CExpr) : List CExpr :=
  match ctx.funcs.find? (fun p => p.1 == callee) with
  | .none         => args
  | .some (_, cf) => castArgsAt ctx cf.params args

-- C11 6.5p2: an access an evaluation makes, as (guarded, write, lvalue),
-- made when the guarded is nonzero; the elaborator collects them per
-- operand and checks two operands with no order between them (CExpr.unseq)
abbrev Access := CExpr × Bool × CExpr

private def one : CExpr := .intlit 1 .dec ""

-- the read of e itself, when e is an object's value: a variable (not an
-- elaborator temporary), *p, or an array element, but not an array
private def ownRead (ctx : TyCtx) (e : CExpr) : List Access :=
  let arr := match exprCType ctx e with | some (.array _ _) => true | _ => false
  match e with
  | .var v => if v.startsWith "__ct" || arr then [] else [(one, false, e)]
  | .deref _ | .index _ _ => if arr then [] else [(one, false, e)]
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
    | .deref p => addrBase p
    | _ => none

-- two lvalues may be one object: a variable outside memory only itself;
-- memory objects unless both have known, different names
private def mayAlias (ctx : TyCtx) (l l' : CExpr) : Bool :=
  let scalar (e : CExpr) := match e with
    | .var v => !ctx.objs.contains v
    | _ => false
  match scalar l, scalar l' with
  | true, true => l == l'
  | false, false => match addrBase.lvBase l, addrBase.lvBase l' with
      | some x, some y => x == y
      | _, _ => true
  | _, _ => false

private def clash (ctx : TyCtx) (x y : Access) : Bool :=
  (x.2.1 || y.2.1) && mayAlias ctx x.2.2 y.2.2

-- C11 6.5p2 between two operands with no order between them: a unseqCheck of
-- the accesses that may clash, none when none can
private def unseqCheck (ctx : TyCtx) (a b : List Access) : List CStmt :=
  let a' := a.filter fun x => b.any (clash ctx x)
  let b' := b.filter fun y => a.any (clash ctx · y)
  if a'.isEmpty then [] else [.exprstmt (.unseq a' b')]

-- accesses made only when g is nonzero
private def guarded (g : CExpr) (a : List Access) : List Access :=
  a.map fun (g', w, l) => (if g' == one then g else .binop "&&" g g', w, l)

-- elabExprA: recurse through expression tree; elaborate incdec into plain assigns.
-- Returns (prelude statements, pure residual expression, updated counter,
-- updated ctx, the accesses the expression makes except reading the
-- residual itself (ownRead), and none inside a called function, which is
-- indeterminately sequenced, C11 6.5.2.2p10; and its late writes, those
-- not sequenced before its value: none inside a call's arguments (they
-- precede the call), none before a , && || or ?: sequence point).
-- pre-incdec ++x:  emits [x = x + 1],                 residual x (new value)
-- post-incdec x++: emits [decl __ctN = x; x = x + 1], residual __ctN (old value)
-- post-incdec temp declared with x's own static type (via typeOf), not a guess.
-- Call args elaborated via List.attach so membership proof enables termination.
private def elabExprA (ctx : TyCtx) : CExpr → Nat → List CStmt × CExpr × Nat × TyCtx × List Access × List Access
  | .intlit i r s, n  => ([], .intlit i r s, n, ctx, [], [])
  -- a memory object is read and written as *&v (C11 6.5.3.2p3's own
  -- equivalence); an array stays itself, its first element's address
  | .var v, n     =>
      let arr := match ctx.vars.lookup v with | some (.array _ _) => true | _ => false
      ([], if ctx.objs.contains v && !arr then .deref (.addrOf (.var v)) else .var v, n, ctx, [], [])
  | .binop op l r, n =>
      let (pre1, l', n1, ctx1, a1, w1) := elabExprA ctx l n
      let (pre2, r', n2, ctx2, a2, w2) := elabExprA ctx1 r n1
      let al := a1 ++ ownRead ctx1 l'
      let ar := a2 ++ ownRead ctx2 r'
      -- C11 6.5.13p4, 6.5.14p4: the right operand's statements run only
      -- when the left operand does not decide the result
      if (op == "&&" || op == "||") && !pre2.isEmpty then
        let (t, n3) := fresh n2
        let (g, n4) := fresh n3
        let ty : CType := .scalar ⟨true, .int_⟩ false
        let ctx3 := addVar (addVar ctx2 t ty) g ty
        let lit (v : Int) : CExpr := .intlit v .dec ""
        let full := pre2 ++ [mkAssign ctx3 (.var t) (.binop op (lit (if op == "&&" then 1 else 0)) r')]
        let short := [mkAssign ctx3 (.var t) (lit (if op == "&&" then 0 else 1))]
        -- g: whether the right operand ran, kept for the checks around it
        (pre1 ++ [.decl t ty .none, .decl g ty (.some (.unop "!" (.unop "!" l'))),
                  if op == "&&" then .ite l' full (.some short) else .ite l' short (.some full)],
         .var t, n4, ctx3,
         al ++ guarded (if op == "&&" then .var g else .unop "!" (.var g)) ar,
         guarded (if op == "&&" then .var g else .unop "!" (.var g)) w2)
      else if op == "&&" || op == "||" then
        (pre1 ++ pre2, .binop op l' r', n2, ctx2,
         al ++ guarded (if op == "&&" then l' else .unop "!" l') ar,
         guarded (if op == "&&" then l' else .unop "!" l') w2)
      else
      let chk := unseqCheck ctx2 al ar
      -- C11 6.5.9p5: a null pointer constant compared with a pointer is
      -- cast to that pointer's own type
      if op == "==" || op == "!=" then
        match (exprCType ctx2 l').map decay, (exprCType ctx2 r').map decay with
        | some (.ptr p c), _ =>
          (pre1 ++ pre2 ++ chk, .binop op l' (if isNullPtrConst [] r' then .cast (.ptr p c) r' else r'), n2, ctx2, al ++ ar, w1 ++ w2)
        | _, some (.ptr p c) =>
          (pre1 ++ pre2 ++ chk, .binop op (if isNullPtrConst [] l' then .cast (.ptr p c) l' else l') r', n2, ctx2, al ++ ar, w1 ++ w2)
        | _, _ => (pre1 ++ pre2 ++ chk, .binop op l' r', n2, ctx2, al ++ ar, w1 ++ w2)
      else
        (pre1 ++ pre2 ++ chk, .binop op l' r', n2, ctx2, al ++ ar, w1 ++ w2)
  | .unop op e, n =>
      let (pre, e', n', ctx', a, w) := elabExprA ctx e n
      (pre, .unop op e', n', ctx', a ++ ownRead ctx' e', w)
  | .index b i, n =>
      let (pre1, b', n1, ctx1, a1, w1) := elabExprA ctx b n
      let (pre2, i', n2, ctx2, a2, w2) := elabExprA ctx1 i n1
      let ab := a1 ++ ownRead ctx1 b'
      let ai := a2 ++ ownRead ctx2 i'
      (pre1 ++ pre2 ++ unseqCheck ctx2 ab ai,
       if isPtr ctx2 b' then .deref (.binop "+" b' i') else .index b' i', n2, ctx2, ab ++ ai, w1 ++ w2)
  | .call f args, n =>
      -- elaborate args left-to-right; lift call to a fresh temp typed as f's
      -- own return type (not a guess); call-position statements (assign/decl/
      -- exprstmt) handled in elabStmt before reaching here; the arguments
      -- have no order between them (C11 6.5.2.2p10)
      let (pre, args', n1, ctx1, acc) := args.attach.foldl
        (fun (acc : List CStmt × List CExpr × Nat × TyCtx × List Access) ⟨e, _⟩ =>
          let (preAcc, esAcc, nAcc, ctxAcc, aAcc) := acc
          let (pre1, e', n1, ctx1, a1, _) := elabExprA ctxAcc e nAcc
          let ae := a1 ++ ownRead ctx1 e'
          (preAcc ++ pre1 ++ unseqCheck ctx1 aAcc ae, esAcc ++ [e'], n1, ctx1, aAcc ++ ae))
        ([], [], n, ctx, [])
      let cfRet := (ctx1.funcs.find? (fun p => p.1 == f)).map (·.2.ret)
        |>.getD (.scalar ⟨true, .int_⟩ false)
      let args'' := castArgsTo ctx1 f args'
      let (t, n2) := fresh n1
      let ctx2 := addVar ctx1 t cfRet
      (pre ++ [mkDecl ctx1 t cfRet (.call f args'')], .var t, n2, ctx2, acc, [])
  | .assign op lhs rhs, n =>
      -- lvalues are pure (var or index with pure index) in accepted surface; lPre empty in practice
      let (lPre, l', n1, ctx1, al, wl) := elabExprA ctx lhs n
      let (rPre, r', n2, ctx2, ar0, wr) := elabExprA ctx1 rhs n1
      let ar := ar0 ++ ownRead ctx2 r'
      let stmt := match compoundToBinop op with
        | .some bop => mkAssign ctx2 l' (.binop bop l' r')
        | .none     => mkAssign ctx2 l' r'
      -- C11 6.5.16p3: the store follows both operands' value computations,
      -- but not the side effects inside them that do not precede them
      let lr := al ++ (if (compoundToBinop op).isSome then [(one, false, l')] else [])
      let w : Access := (one, true, l')
      (rPre ++ lPre ++ unseqCheck ctx2 lr ar ++ unseqCheck ctx2 [w] (wl ++ wr) ++ [stmt], l', n2, ctx2,
       lr ++ ar ++ [w], wl ++ wr ++ [w])
  | .ternary c t f, n =>
      -- an integer constant expression stays a constant, so a null pointer
      -- constant written with ?: is still one (6.3.2.3p3, 6.6)
      if let (some v, some ty) := (constValue [] (.ternary c t f), exprCType ctx (.ternary c t f)) then
        ([], .cast ty (litOf v), n, ctx, [], [])
      else
      -- branch preludes inside arms to preserve single-branch evaluation.
      -- r's type is whatever Types.typeOf's own .ternary rule gives the
      -- elaborated ternary — the usual arithmetic conversion of the arms'
      -- own types (C11 6.5.15p5), or the pointer-arm result (p3, p6) — read
      -- back from typeOf itself so the rule exists only once; only then is r
      -- registered, so the arms' own elaboration can't see it.
      let (condPre, c', n1, ctx1, ac, _) := elabExprA ctx c n
      let (r, n2)              := fresh n1
      let (tPre, t', n3, ctx3, aT, wt) := elabExprA ctx1 t n2
      let (fPre, f', n4, ctx4, af, wf) := elabExprA ctx3 f n3
      let resultTy : CType :=
        (typeOf ctx4 [] [] (.ternary c' t' f')).toOption.getD (.scalar ⟨true, .int_⟩ false)
      let ctx5 := addVar ctx4 r resultTy
      let aT' := aT ++ ownRead ctx3 t'
      let af' := af ++ ownRead ctx4 f'
      let ite := CStmt.ite c'
        (tPre ++ [mkAssign ctx5 (.var r) t'])
        (.some (fPre ++ [mkAssign ctx5 (.var r) f']))
      -- which arm ran: the condition itself while neither arm changes
      -- anything, else kept in g before the arms run
      if tPre.isEmpty && fPre.isEmpty then
        (condPre ++ [.decl r resultTy .none, ite], .var r, n4, ctx5,
         ac ++ ownRead ctx1 c' ++ guarded c' aT' ++ guarded (.unop "!" c') af',
         guarded c' wt ++ guarded (.unop "!" c') wf)
      else
        let (g, n5) := fresh n4
        let ty : CType := .scalar ⟨true, .int_⟩ false
        let ctx6 := addVar ctx5 g ty
        (condPre ++ [.decl r resultTy .none, .decl g ty (.some (.unop "!" (.unop "!" c'))), ite],
         .var r, n5, ctx6,
         ac ++ ownRead ctx1 c' ++ guarded (.var g) aT' ++ guarded (.unop "!" (.var g)) af',
         guarded (.var g) wt ++ guarded (.unop "!" (.var g)) wf)
  | .comma a b, n =>
      -- CExpr.assign lifting handles bare assign first: l' is pure lvalue; only emit exprstmt for calls
      let (firstPre, first', n1, ctx1, aa, _) := elabExprA ctx a n
      let (secondPre, b', n2, ctx2, ab, wb) := elabExprA ctx1 b n1
      let fDiscard : List CStmt  := if containsCall first' then [.exprstmt first'] else []
      (firstPre ++ fDiscard ++ secondPre, b', n2, ctx2, aa ++ ab, wb)
  | .incdec op pos target, n =>
      let (tPre, target', n0, ctx0, aT, wt) := elabExprA ctx target n
      let delta := if op == "++" then "+" else "-"
      let rhs := .binop delta target' (.intlit 1 .dec "")
      let acc := aT ++ [(one, false, target'), (one, true, target')]
      if pos == "pre" then
        (tPre ++ [mkAssign ctx0 target' rhs], target', n0, ctx0, acc, wt ++ [(one, true, target')])
      else
        let targetTy := (typeOf ctx0 [] [] target').toOption.getD (.scalar ⟨true, .int_⟩ false)
        let (t, n') := fresh n0
        let ctx1 := addVar ctx0 t targetTy
        (tPre ++ [mkDecl ctx0 t targetTy target', mkAssign ctx1 target' rhs],
         .var t, n', ctx1, acc, wt ++ [(one, true, target')])
  | .cast ty e, n =>
      let (pre, e', n', ctx', a, w) := elabExprA ctx e n
      (pre, .cast ty e', n', ctx', a ++ ownRead ctx' e', w)
  -- unreachable after resolveEnumsProg; kept for exhaustiveness
  | .enumConst _, n => ([], .intlit 0 .dec "", n, ctx, [], [])
  -- core only, never in a surface program
  | .unseq a b, n => ([], .unseq a b, n, ctx, [], [])
  -- C11 6.5.3.2p3: &*e is equivalent to e; neither operator is evaluated
  | .addrOf (.deref inner), n =>
      let (pre, e', n', ctx', a, w) := elabExprA ctx inner n
      (pre, e', n', ctx', a ++ ownRead ctx' e', w)
  | .addrOf (.var v), n => ([], .addrOf (.var v), n, ctx, [], [])
  | .addrOf e, n =>
      let (pre, e', n', ctx', a, w) := elabExprA ctx e n
      -- &p[i] is p + i, as &*e is e
      (pre, (match e' with | .deref x => x | _ => .addrOf e'), n', ctx', a, w)
  | .deref e, n =>
      let (pre, e', n', ctx', a, w) := elabExprA ctx e n
      (pre, .deref e', n', ctx', a ++ ownRead ctx' e', w)
  -- C11 6.5.2.3p3, p4: e.f is the member at f's offset in the struct or
  -- union e designates, e->f in the one e points to: *(the member's
  -- address); e's own address is the pointer under its *, or &e for an
  -- element; a struct value with no object (a call's result) is first
  -- stored in one
  | .member e f arrow, n =>
      let (pre, e', n1, ctx1, a, w) := elabExprA ctx e n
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
      let (pre2, base, n2, ctx2) : List CStmt × CExpr × Nat × TyCtx :=
        if arrow then ([], e', n1, ctx1) else match e' with
          | .deref p     => ([], p, n1, ctx1)
          | .index b i   => ([], .addrOf (.index b i), n1, ctx1)
          | v =>
              let (o, n2) := fresh n1
              let oty := sty.getD (.scalar ⟨true, .int_⟩ false)
              let ctx2 := { addVar ctx1 o oty with objs := o :: ctx1.objs }
              ([.obj o oty (.some v)], .addrOf (.var o), n2, ctx2)
      (pre ++ pre2, .deref (.field base f off fty), n2, ctx2,
       a ++ (if arrow then ownRead ctx1 e' else []), w)
  | .field p f off ty, n =>
      let (pre, p', n', ctx', a, w) := elabExprA ctx p n
      (pre, .field p' f off ty, n', ctx', a, w)
  -- C11 6.5.3.4p2: the size of e's type, e not evaluated
  | .sizeofExpr e, n =>
      ([], (match exprCType ctx e with
            | some ty => .intlit (typeSize ty) .dec "ul"
            | none    => .sizeofExpr e), n, ctx, [], [])
termination_by e _ => sizeOf e
decreasing_by
  all_goals first
    | (have h := List.sizeOf_lt_of_mem ‹_ ∈ (_ : List CExpr)›; simp at h ⊢; omega)
    | simp_wf; omega
    | simp_wf

private def elabExpr (ctx : TyCtx) (e : CExpr) (n : Nat) : List CStmt × CExpr × Nat × TyCtx :=
  let (pre, e', n', ctx', _, _) := elabExprA ctx e n
  (pre, e', n', ctx')

-- drop const from a declared scalar type: a hoisted declaration (split from
-- its initializer, see hoistTop) carries no initializer, so it cannot stay
-- const
private def dropConstTy : CType → CType
  | .scalar it _ => .scalar it false
  | .ptr p _     => .ptr p false
  | other        => other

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
-- its own scope and is left alone.
private def hoistTop : CStmt → List CStmt × List CStmt
  | .decl n ty (.some e)              => ([.assign "=" (.var n) e], [.decl n (dropConstTy ty) .none])
  | .decl n ty .none                  => ([], [.decl n (dropConstTy ty) .none])
  | .codeLoc l (.decl n ty (.some e)) => ([.codeLoc l (.assign "=" (.var n) e)], [.decl n (dropConstTy ty) .none])
  | .codeLoc _ (.decl n ty .none)     => ([], [.decl n (dropConstTy ty) .none])
  | .obj n ty (.some e)               => ([.assign "=" (.deref (.addrOf (.var n))) e], [.obj n (dropConstTy ty) .none])
  | .obj n ty .none                   => ([], [.obj n (dropConstTy ty) .none])
  | .codeLoc l (.obj n ty (.some e))  => ([.codeLoc l (.assign "=" (.deref (.addrOf (.var n))) e)], [.obj n (dropConstTy ty) .none])
  | .codeLoc _ (.obj n ty .none)      => ([], [.obj n (dropConstTy ty) .none])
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

-- a list that declares a memory object becomes a block, so the objects
-- die with it (C11 6.2.4p6); any other list stays as it is
private def wrapObjs (ss : List CStmt) : List CStmt :=
  if (blockObjs ss).isEmpty then ss else [.block ss]

-- whlWithCond: build a while from (condPre, cond', body).
-- pure condition (empty condPre) keeps the simple form unchanged.
-- side-effecting condition restructures so condPre runs each iteration:
--   while (1) { condPre; if cond' then () else break; body }
-- this is the standard loop-with-effectful-condition desugaring.
private def whlWithCond (condPre : List CStmt) (cond' : CExpr)
    (body : List CStmt) : List CStmt :=
  if condPre.isEmpty then
    [CStmt.whl cond' body]
  else
    [CStmt.whl (.intlit 1 .dec "")
      (wrapObjs (condPre ++ [CStmt.ite cond' [] (.some [CStmt.brk])] ++ body))]

-- elaborate a list of call arguments left-to-right; inner calls lifted by elabExpr;
-- each argument is then cast to its parameter's type (C11 6.5.2.2p7).
-- used by call-position cases in elabStmt to keep the outer call in place;
-- the arguments have no order between them (6.5.2.2p10), and their
-- accesses are returned
private def elabCallArgs (ctx : TyCtx) (callee : String) (args : List CExpr) (n : Nat) :
    List CStmt × List CExpr × Nat × TyCtx × List Access :=
  let (pre, args', n1, ctx1, acc) := args.attach.foldl
    (fun (acc : List CStmt × List CExpr × Nat × TyCtx × List Access) ⟨e, _⟩ =>
      let (preAcc, esAcc, nAcc, ctxAcc, aAcc) := acc
      let (pre1, e', n1, ctx1, a1, _) := elabExprA ctxAcc e nAcc
      let ae := a1 ++ ownRead ctx1 e'
      (preAcc ++ pre1 ++ unseqCheck ctx1 aAcc ae, esAcc ++ [e'], n1, ctx1, aAcc ++ ae))
    ([], [], n, ctx, [])
  (pre, castArgsTo ctx1 callee args', n1, ctx1, acc)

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
      let (tPre, target', n', ctx') := elabExpr ctx target n
      (tPre ++ [mkAssign ctx' target' (.binop delta target' (.intlit 1 .dec ""))], n', ctx')
  -- call-position: entire exprstmt is a call; elaborate+cast args only, keep call in place
  | .exprstmt (.call f args), n =>
      let (pre, args', n', ctx', _) := elabCallArgs ctx f args n
      (pre ++ [.exprstmt (.call f args')], n', ctx')
  | .exprstmt e, n =>
      let (pre, e', n', ctx') := elabExpr ctx e n
      (pre ++ [.exprstmt e'], n', ctx')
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
      let (pre, args', n1, ctx1, _) := elabCallArgs ctx f args n
      match ctx1.funcs.find? (fun p => p.1 == f) with
      | .none =>
          (pre ++ [.decl name ty (.some (.call f args'))], n1, addVar ctx1 name ty)
      | .some (_, cf) =>
          if !ctx1.objs.contains name && sameType ty cf.ret then
            (pre ++ [.decl name ty (.some (.call f args'))], n1, addVar ctx1 name ty)
          else
            let (t, n2) := fresh n1
            let ctx2 := addVar ctx1 t cf.ret
            let ctx3 := addVar ctx2 name ty
            (pre ++ [.decl t cf.ret (.some (.call f args')),
                     mkDecl ctx3 name ty (.var t)],
             n2, ctx3)
  | .decl name ty (.some e), n =>
      let (pre, e', n', ctx') := elabExpr ctx e n
      (pre ++ [mkDecl ctx' name ty e'], n', addVar ctx' name ty)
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
      let (bodySs, n3, ctx3) := elabStmts retTy ctx2 body n2
      let (stepSs, n4, ctx4) := match step with
        | .none    => ([], n3, ctx3)
        | .some st => elabStmt retTy ctx3 st n3
      (iniSs ++ whlWithCond condPre condExpr (wrapObjs bodySs ++ stepSs), n4, ctx4)
  | .dowhile cond body, n =>
      -- while(1) { body; condPre; if cond' {} else { break } } — single body, test after
      let (condPre, cond', n0, ctx0) : List CStmt × CExpr × Nat × TyCtx := elabExpr ctx cond n
      let (bodySs, n', ctx') := elabStmts retTy ctx0 body n0
      ([CStmt.whl (.intlit 1 .dec "")
          (wrapObjs (wrapObjs bodySs ++ condPre ++ [CStmt.ite cond' [] (.some [CStmt.brk])]))], n', ctx')
  | .ite c thn els, n =>
      -- condition evaluated once; condPre runs before the branch
      let (condPre, c', n0, ctx0) : List CStmt × CExpr × Nat × TyCtx := elabExpr ctx c n
      let (thnSs, n1, ctx1) := elabStmts retTy ctx0 thn n0
      let (els', n2, ctx2) : Option (List CStmt) × Nat × TyCtx := match els with
        | .none    => (.none, n1, ctx1)
        | .some ls => let (lsSs, n', ctx') := elabStmts retTy ctx1 ls n1; (.some (wrapObjs lsSs), n', ctx')
      let iteSs : List CStmt := [CStmt.ite c' (wrapObjs thnSs) els']
      (condPre ++ iteSs, n2, ctx2)
  | .whl c body, n =>
      -- condition re-evaluated each iteration; effectful condition restructured
      let (condPre, c', n0, ctx0) : List CStmt × CExpr × Nat × TyCtx := elabExpr ctx c n
      let (bodySs, n', ctx') := elabStmts retTy ctx0 body n0
      (whlWithCond condPre c' (wrapObjs bodySs), n', ctx')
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
  -- inside a body are elaborated as written and stay. A continue would be
  -- caught by this same loop rather than an enclosing one, but the front
  -- end rejects continue (frontend/c_to_json.py), so this never arises.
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
      let (lowered, n4, ctx3) := lowerCases retTy ctx2 cases n3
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
      -- in a block when an object is hoisted, so it dies with the switch
      (wrapObjs (sPre ++ [mkDecl ctx1 tName scrutTy s'] ++ hoisted ++ [kDecl] ++ ifChain ++ [whileLoop]),
       n4, ctx3)
  -- call-position: plain assign whose entire rhs is a call; args cast per callee's
  -- params; result decomposed through a temp when the callee's return type
  -- differs from lhs's static type (same reasoning as the decl-init-call case)
  -- compound ops fall through to generic (they expand to binop, not call-position)
  -- this keeps p = twice(p) unchanged (pow2sum pattern; no type info needed; arg is pure var)
  | .assign "=" lhs (.call f args), n =>
      let (lhsPre0, lhs', n0, ctx0, al, wl) := elabExprA ctx lhs n
      let (pre, args', n1, ctx1, aa) := elabCallArgs ctx0 f args n0
      -- C11 6.5.16p3: the store follows the operands' value computations,
      -- not the late side effects inside them; the arguments' own side
      -- effects precede the call, and the call's body is indeterminately
      -- sequenced with all of it (6.5.2.2p10)
      let lhsPre := lhsPre0 ++ unseqCheck ctx1 al aa ++ unseqCheck ctx1 [(one, true, lhs')] wl
      match ctx1.funcs.find? (fun p => p.1 == f) with
      | .none => (lhsPre ++ pre ++ [.assign "=" lhs' (.call f args')], n1, ctx1)
      | .some (_, cf) =>
          match typeOf ctx1 [] [] lhs' with
          | .error _  => (lhsPre ++ pre ++ [.assign "=" lhs' (.call f args')], n1, ctx1)
          | .ok lhsTy =>
              -- only a variable takes a call result directly
              if (match lhs' with | .var _ => true | _ => false) && sameType lhsTy cf.ret then
                (lhsPre ++ pre ++ [.assign "=" lhs' (.call f args')], n1, ctx1)
              else
                let (t, n2) := fresh n1
                let ctx2 := addVar ctx1 t cf.ret
                (lhsPre ++ pre ++ [.decl t cf.ret (.some (.call f args')),
                                   mkAssign ctx2 lhs' (.var t)],
                 n2, ctx2)
  | .assign op lhs rhs, n =>
      -- lhs appears twice: intentional for pure lvalues (var, index with pure index expr);
      -- c evaluates lhs once strictly, so side-effecting lvalues would be wrong here
      let (lhsPre, lhs', n0, ctx0, al0, wl) := elabExprA ctx lhs n
      let (rhsPre, rhs', n1, ctx1, ar0, wr) := elabExprA ctx0 rhs n0
      -- C11 6.5.16p3: the store follows both operands' value computations,
      -- but not the side effects inside them that do not precede them
      let al := al0 ++ (if (compoundToBinop op).isSome then [(one, false, lhs')] else [])
      let ar := ar0 ++ ownRead ctx1 rhs'
      let chk := unseqCheck ctx1 al ar ++ unseqCheck ctx1 [(one, true, lhs')] (wl ++ wr)
      match compoundToBinop op with
      | .some bop => (lhsPre ++ rhsPre ++ chk ++ [mkAssign ctx1 lhs' (.binop bop lhs' rhs')], n1, ctx1)
      | .none     => (lhsPre ++ rhsPre ++ chk ++ [mkAssign ctx1 lhs' rhs'], n1, ctx1)
  -- a block's statements each carry their own location
  | .block body, n | .codeLoc _ (.block body), n =>
      let (ss, n', ctx') := elabStmts retTy ctx body n
      (wrapObjs ss, n', ctx')
  | .codeLoc l s, n =>
      let (stmts, n', ctx') := elabStmt retTy ctx s n
      -- a switch's block: the location goes on the statements inside
      (stmts.map (fun t => match t with
         | .block ss => .block (ss.map (.codeLoc l))
         | t         => .codeLoc l t), n', ctx')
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
-- (the uniform switch lowering above numbers and dispatches to them)
private def lowerCases (retTy : CType) (ctx : TyCtx) :
    List CCase → Nat → List (CaseLabel × List CStmt) × Nat × TyCtx
  | [],                   n => ([], n, ctx)
  | .mk lbl body :: rest, n =>
      let (bodySs, n1, ctx1) := elabStmts retTy ctx body n
      let (rest', n2, ctx2)  := lowerCases retTy ctx1 rest n1
      ((lbl, bodySs) :: rest', n2, ctx2)
termination_by cs _ => sizeOf cs

end

private def elabFuncs (funcTable : List (String × CFunc)) (structs : List CStructDef) :
    List CFunc → Nat → List CFunc × Nat
  | [],      n => ([], n)
  | f :: fs, n =>
      -- every array, struct and union is an object too (D3), parameters
      -- included
      let objs := f.body.flatMap addrTaken ++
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
        f.params.map (fun p => (p.name, p.ty)) ++ f.body.flatMap declaredTypes
      let ctx : TyCtx := { vars := initVars, funcs := funcTable, objs := objs, structs := structs }
      let (body', n2, _) := elabStmts f.ret ctx f.body n1
      let (fs',   n3) := elabFuncs funcTable structs fs n2
      ({ f with params := params, body := wrapObjs (pre ++ body') } :: fs', n3)

-- enum pre-pass: substitute enumConst and enum type references before elaboration

private def enumValFlat (enums : List CEnumDef) : List (String × Int) :=
  enums.flatMap (fun e => e.members)

private def enumValOf (flat : List (String × Int)) (name : String) : Int :=
  (flat.find? (fun p => p.1 == name)).map (·.2) |>.getD 0

private def resolveEnumsType (enums : List CEnumDef) : CType → CType
  | .enum n c => .scalar ((resolveIntType enums (.enum n c)).toOption.getD ⟨true, .int_⟩) c
  | .ptr p c  => .ptr (resolveEnumsType enums p) c
  | .array e n => .array (resolveEnumsType enums e) n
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
  | .addrOf e       => .addrOf (resolveEnumsExpr enums e)
  | .deref e        => .deref (resolveEnumsExpr enums e)
  | .sizeofExpr e   => .sizeofExpr (resolveEnumsExpr enums e)
  | .member e f a   => .member (resolveEnumsExpr enums e) f a
  | other           => other
termination_by e => sizeOf e
decreasing_by
  all_goals first
    | (have h := List.sizeOf_lt_of_mem ‹_ ∈ (_ : List CExpr)›; simp at h ⊢; omega)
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
    structs   := prog.structs.map (fun d =>
      { d with fields := d.fields.map (fun (n, t) => (n, resolveEnumsType prog.enums t)) }) }

def elabProg (prog : CProgram) : CProgram :=
  let prog' := resolveEnumsProg prog
  let funcTable := prog'.functions.map (fun f => (f.name, f))
  let (fns', _) := elabFuncs funcTable prog'.structs prog'.functions (initCounter prog')
  { prog' with functions := fns' }
