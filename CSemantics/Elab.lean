import CSemantics.Types

-- fresh temp names: __ct0, __ct1, ...
-- counter passed explicitly; returned incremented
def fresh (n : Nat) : String × Nat := (s!"__ct{n}", n + 1)

-- collect decl names to scan for __ct<k> collisions
private def ctIdsInStmt : CStmt → List String
  | .decl n _ _    => [n]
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
  | .codeLoc _ s    => ctIdsInStmt s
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
  | _            => false

-- TyCtx (Types.lean) carries each function's variable types — grown with
-- every fresh temp introduced below so later typeOf calls can resolve them —
-- and the program's function table. enumConsts/enumTypes are always passed
-- as [] to typeOf here: resolveEnumsProg has already substituted every
-- enumConst and enum CType before elabProg runs, so no enum survives for the
-- elaborator to resolve.

-- IntType underlying a scalar CType; none for array (never a conversion
-- destination here) or enum (unreachable post resolveEnumsProg)
private def destIntType (ty : CType) : Option IntType :=
  match resolveIntType [] ty with
  | .ok it   => some it
  | .error _ => none

private def exprIntType (ctx : TyCtx) (e : CExpr) : Option IntType :=
  match typeOf ctx [] [] e with
  | .error _ => none
  | .ok ty   => destIntType ty

private def addVar (ctx : TyCtx) (n : String) (ty : CType) : TyCtx :=
  { ctx with vars := (n, ty) :: ctx.vars }

-- wrap e in a cast to destTy when e's static type differs from destTy (C11
-- 6.5.16.1 assignment / 6.7.9p11 initialization / 6.5.2.2p7 argument passing /
-- 6.8.6.4p3 return); left alone when either side isn't a resolvable scalar
-- IntType (array; or a typeOf failure, which validate's own checks reject
-- separately).
private def castIfNeeded (ctx : TyCtx) (destTy : CType) (e : CExpr) : CExpr :=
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

private def mkDecl (ctx : TyCtx) (name : String) (ty : CType) (e : CExpr) : CStmt :=
  .decl name ty (.some (castIfNeeded ctx ty e))

-- cast args[i] to params[i]'s type for every scalar parameter; array
-- parameters take no conversion. Length-preserving even when args and params
-- differ in length (an arity mismatch validate rejects separately).
private def castArgsAt (ctx : TyCtx) : List Param → List CExpr → List CExpr
  | [], args => args
  | _,  []   => []
  | p :: ps, a :: as' =>
      (match p.ty with
       | .array _ => a
       | _        => castIfNeeded ctx p.ty a) :: castArgsAt ctx ps as'

private def castArgsTo (ctx : TyCtx) (callee : String) (args : List CExpr) : List CExpr :=
  match ctx.funcs.find? (fun p => p.1 == callee) with
  | .none         => args
  | .some (_, cf) => castArgsAt ctx cf.params args

-- elabExpr: recurse through expression tree; elaborate incdec into plain assigns.
-- Returns (prelude statements, pure residual expression, updated counter, updated ctx).
-- pre-incdec ++x:  emits [x = x + 1],                 residual x (new value)
-- post-incdec x++: emits [decl __ctN = x; x = x + 1], residual __ctN (old value)
-- post-incdec temp declared with x's own static type (via typeOf), not a guess.
-- Call args elaborated via List.attach so membership proof enables termination.
private def elabExpr (ctx : TyCtx) : CExpr → Nat → List CStmt × CExpr × Nat × TyCtx
  | .intlit i r s, n  => ([], .intlit i r s, n, ctx)
  | .var v, n     => ([], .var v, n, ctx)
  | .binop op l r, n =>
      let (pre1, l', n1, ctx1) := elabExpr ctx l n
      let (pre2, r', n2, ctx2) := elabExpr ctx1 r n1
      (pre1 ++ pre2, .binop op l' r', n2, ctx2)
  | .unop op e, n =>
      let (pre, e', n', ctx') := elabExpr ctx e n
      (pre, .unop op e', n', ctx')
  | .index b i, n =>
      let (pre1, b', n1, ctx1) := elabExpr ctx b n
      let (pre2, i', n2, ctx2) := elabExpr ctx1 i n1
      (pre1 ++ pre2, .index b' i', n2, ctx2)
  | .call f args, n =>
      -- elaborate args left-to-right; lift call to a fresh temp typed as f's
      -- own return type (not a guess); call-position statements (assign/decl/
      -- exprstmt) handled in elabStmt before reaching here
      let (pre, args', n1, ctx1) := args.attach.foldl
        (fun (acc : List CStmt × List CExpr × Nat × TyCtx) ⟨e, _⟩ =>
          let (preAcc, esAcc, nAcc, ctxAcc) := acc
          let (pre1, e', n1, ctx1) := elabExpr ctxAcc e nAcc
          (preAcc ++ pre1, esAcc ++ [e'], n1, ctx1))
        ([], [], n, ctx)
      let cfRet := (ctx1.funcs.find? (fun p => p.1 == f)).map (·.2.ret)
        |>.getD (.scalar ⟨true, .int_⟩ false)
      let args'' := castArgsTo ctx1 f args'
      let (t, n2) := fresh n1
      let ctx2 := addVar ctx1 t cfRet
      (pre ++ [mkDecl ctx1 t cfRet (.call f args'')], .var t, n2, ctx2)
  | .assign op lhs rhs, n =>
      -- lvalues are pure (var or index with pure index) in accepted surface; lPre empty in practice
      let (lPre, l', n1, ctx1) := elabExpr ctx lhs n
      let (rPre, r', n2, ctx2) := elabExpr ctx1 rhs n1
      let stmt := match compoundToBinop op with
        | .some bop => mkAssign ctx2 l' (.binop bop l' r')
        | .none     => mkAssign ctx2 l' r'
      (rPre ++ lPre ++ [stmt], l', n2, ctx2)
  | .ternary c t f, n =>
      -- branch preludes inside arms to preserve single-branch evaluation.
      -- r's type is the usual arithmetic conversion of the arms' own types
      -- (C11 6.5.15p5), matching Types.typeOf's .ternary rule exactly, so
      -- the chosen arm's value survives into r unnarrowed; only then is r
      -- registered, so the arms' own elaboration can't see it.
      let (condPre, c', n1, ctx1) := elabExpr ctx c n
      let (r, n2)              := fresh n1
      let (tPre, t', n3, ctx3) := elabExpr ctx1 t n2
      let (fPre, f', n4, ctx4) := elabExpr ctx3 f n3
      let resultTy : CType :=
        match exprIntType ctx4 t', exprIntType ctx4 f' with
        | some ti, some fi => .scalar (convType ti fi) false
        | _, _              => .scalar ⟨true, .int_⟩ false
      let ctx5 := addVar ctx4 r resultTy
      (condPre ++ [.decl r resultTy .none,
                   .ite c'
                     (tPre ++ [mkAssign ctx5 (.var r) t'])
                     (.some (fPre ++ [mkAssign ctx5 (.var r) f']))],
       .var r, n4, ctx5)
  | .comma a b, n =>
      -- CExpr.assign lifting handles bare assign first: l' is pure lvalue; only emit exprstmt for calls
      let (firstPre, first', n1, ctx1) := elabExpr ctx a n
      let (secondPre, b', n2, ctx2)    := elabExpr ctx1 b n1
      let fDiscard : List CStmt  := if containsCall first' then [.exprstmt first'] else []
      (firstPre ++ fDiscard ++ secondPre, b', n2, ctx2)
  | .incdec op pos target, n =>
      let (tPre, target', n0, ctx0) := elabExpr ctx target n
      let delta := if op == "++" then "+" else "-"
      let rhs := .binop delta target' (.intlit 1 .dec "")
      if pos == "pre" then
        (tPre ++ [mkAssign ctx0 target' rhs], target', n0, ctx0)
      else
        let targetTy := (typeOf ctx0 [] [] target').toOption.getD (.scalar ⟨true, .int_⟩ false)
        let (t, n') := fresh n0
        let ctx1 := addVar ctx0 t targetTy
        (tPre ++ [mkDecl ctx0 t targetTy target', mkAssign ctx1 target' rhs],
         .var t, n', ctx1)
  | .cast ty e, n =>
      let (pre, e', n', ctx') := elabExpr ctx e n
      (pre, .cast ty e', n', ctx')
  -- unreachable after resolveEnumsProg; kept for exhaustiveness
  | .enumConst _, n => ([], .intlit 0 .dec "", n, ctx)
termination_by e _ => sizeOf e
decreasing_by
  all_goals first
    | (have h := List.sizeOf_lt_of_mem ‹_ ∈ (_ : List CExpr)›; simp at h ⊢; omega)
    | simp_wf; omega

-- hasFreeBreak: true if s contains a break targeting the enclosing switch
-- does not descend into whl/dowhile/for_/switch (those intercept break)
private def hasFreeBreak : CStmt → Bool
  | .brk                   => true
  | .ite _ thn .none       =>
      thn.attach.any (fun ⟨s, _⟩ => hasFreeBreak s)
  | .ite _ thn (.some els) =>
      thn.attach.any (fun ⟨s, _⟩ => hasFreeBreak s) ||
      els.attach.any (fun ⟨s, _⟩ => hasFreeBreak s)
  | .codeLoc _ s           => hasFreeBreak s
  | _                      => false
termination_by s => sizeOf s
decreasing_by
  all_goals first
    | (have h := List.sizeOf_lt_of_mem ‹_ ∈ (_ : List CStmt)›; simp at h ⊢; omega)
    | simp_wf; omega

-- caseOk: body ends in brk with no other free break; transparent to codeLoc
private def caseOk (body : List CStmt) : Bool :=
  match body.getLast?.map unLoc with
  | .some .brk => !(body.dropLast.any hasFreeBreak)
  | _          => false

private def allCasesOk (cases : List CCase) : Bool :=
  cases.all (fun | .mk _ body => caseOk body)

-- buildOr: (t == (ty)v1) || (t == (ty)v2) || ... for a list of switch case
-- values; each case constant converts to the controlling expression's own
-- (promoted) type ty before the comparison (C11 6.8.4.2p5)
private def buildOr (t : String) (ty : CType) : List Int → CExpr
  | []        => .intlit 0 .dec ""
  | [v]       => .binop "==" (.var t) (.cast ty (.intlit v .dec ""))
  | v :: rest => .binop "||" (.binop "==" (.var t) (.cast ty (.intlit v .dec ""))) (buildOr t ty rest)

-- buildSwitchChain: nested ite from (label, stripped body) list
-- explicit cases form the if-chain in source order; dflt is the final else
private def buildSwitchChain (t : String) (ty : CType)
    (lowered : List (CaseLabel × List CStmt)) : List CStmt :=
  let explicit := lowered.filterMap fun pair =>
    match pair with
    | (.explicit vals, body) => .some (vals, body)
    | _                      => .none
  let dflt := (lowered.filterMap fun pair =>
    match pair with
    | (.dflt, body) => .some body
    | _             => .none).head?
  explicit.foldr
    (fun (vals, body) acc =>
      [.ite (buildOr t ty vals) body (if acc.isEmpty then dflt else .some acc)])
    (dflt.getD [])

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
      (condPre ++ [CStmt.ite cond' [] (.some [CStmt.brk])] ++ body)]

-- elaborate a list of call arguments left-to-right; inner calls lifted by elabExpr;
-- each argument is then cast to its parameter's type (C11 6.5.2.2p7).
-- used by call-position cases in elabStmt to keep the outer call in place
private def elabCallArgs (ctx : TyCtx) (callee : String) (args : List CExpr) (n : Nat) :
    List CStmt × List CExpr × Nat × TyCtx :=
  let (pre, args', n1, ctx1) := args.attach.foldl
    (fun (acc : List CStmt × List CExpr × Nat × TyCtx) ⟨e, _⟩ =>
      let (preAcc, esAcc, nAcc, ctxAcc) := acc
      let (pre1, e', n1, ctx1) := elabExpr ctxAcc e nAcc
      (preAcc ++ pre1, esAcc ++ [e'], n1, ctx1))
    ([], [], n, ctx)
  (pre, castArgsTo ctx1 callee args', n1, ctx1)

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
      let (pre, args', n', ctx') := elabCallArgs ctx f args n
      (pre ++ [.exprstmt (.call f args')], n', ctx')
  | .exprstmt e, n =>
      let (pre, e', n', ctx') := elabExpr ctx e n
      (pre ++ [.exprstmt e'], n', ctx')
  -- call-position: decl initializer is a call. args are cast per callee's params;
  -- if the callee's return type differs from name's declared type, the call's
  -- result can't be cast in place (a bare call must stay in statement position,
  -- never nested inside a .cast), so it's decomposed into a same-typed temp decl
  -- followed by a cast-assignment into name.
  | .decl name ty (.some (.call f args)), n =>
      let (pre, args', n1, ctx1) := elabCallArgs ctx f args n
      match ctx1.funcs.find? (fun p => p.1 == f) with
      | .none =>
          (pre ++ [.decl name ty (.some (.call f args'))], n1, addVar ctx1 name ty)
      | .some (_, cf) =>
          if destIntType ty == destIntType cf.ret then
            (pre ++ [.decl name ty (.some (.call f args'))], n1, addVar ctx1 name ty)
          else
            let (t, n2) := fresh n1
            let ctx2 := addVar ctx1 t cf.ret
            let ctx3 := addVar ctx2 name ty
            (pre ++ [.decl t cf.ret (.some (.call f args')),
                     .decl name ty .none,
                     mkAssign ctx3 (.var name) (.var t)],
             n2, ctx3)
  | .decl name ty (.some e), n =>
      let (pre, e', n', ctx') := elabExpr ctx e n
      (pre ++ [mkDecl ctx' name ty e'], n', addVar ctx' name ty)
  | .decl name ty .none, n =>
      ([.decl name ty .none], n, addVar ctx name ty)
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
      (iniSs ++ whlWithCond condPre condExpr (bodySs ++ stepSs), n4, ctx4)
  | .dowhile cond body, n =>
      -- while(1) { body; condPre; if cond' {} else { break } } — single body, test after
      let (condPre, cond', n0, ctx0) : List CStmt × CExpr × Nat × TyCtx := elabExpr ctx cond n
      let (bodySs, n', ctx') := elabStmts retTy ctx0 body n0
      ([CStmt.whl (.intlit 1 .dec "")
          (bodySs ++ condPre ++ [CStmt.ite cond' [] (.some [CStmt.brk])])], n', ctx')
  | .ite c thn els, n =>
      -- condition evaluated once; condPre runs before the branch
      let (condPre, c', n0, ctx0) : List CStmt × CExpr × Nat × TyCtx := elabExpr ctx c n
      let (thnSs, n1, ctx1) := elabStmts retTy ctx0 thn n0
      let (els', n2, ctx2) : Option (List CStmt) × Nat × TyCtx := match els with
        | .none    => (.none, n1, ctx1)
        | .some ls => let (lsSs, n', ctx') := elabStmts retTy ctx1 ls n1; (.some lsSs, n', ctx')
      let iteSs : List CStmt := [CStmt.ite c' thnSs els']
      (condPre ++ iteSs, n2, ctx2)
  | .whl c body, n =>
      -- condition re-evaluated each iteration; effectful condition restructured
      let (condPre, c', n0, ctx0) : List CStmt × CExpr × Nat × TyCtx := elabExpr ctx c n
      let (bodySs, n', ctx') := elabStmts retTy ctx0 body n0
      (whlWithCond condPre c' bodySs, n', ctx')
  | .switch e cases, n =>
      if !allCasesOk cases then
        -- not break-terminated or has nested free break; leave unchanged for elabCheck
        ([.switch e cases], n, ctx)
      else
        -- tName's type is the controlling expression's own integer-promoted
        -- type (C11 6.8.4.2p5), not a hardcoded int: an already-≥-int
        -- scrutinee (long, long long, unsigned) keeps its own width, and a
        -- narrower one still promotes to int as it always did.
        let (sPre, s', n1, ctx1) : List CStmt × CExpr × Nat × TyCtx := elabExpr ctx e n
        let (tName, n2)    := fresh n1
        let scrutTy : CType :=
          match exprIntType ctx1 s' with
          | some it => .scalar (promoteType it) false
          | none    => .scalar ⟨true, .int_⟩ false
        let ctx1'          := addVar ctx1 tName scrutTy
        let (lowered, n3, ctx2)  := lowerCases retTy ctx1' cases n2
        let chain          := buildSwitchChain tName scrutTy lowered
        (sPre ++ [mkDecl ctx1 tName scrutTy s'] ++ chain, n3, ctx2)
  -- call-position: plain assign whose entire rhs is a call; args cast per callee's
  -- params; result decomposed through a temp when the callee's return type
  -- differs from lhs's static type (same reasoning as the decl-init-call case)
  -- compound ops fall through to generic (they expand to binop, not call-position)
  -- this keeps p = twice(p) unchanged (pow2sum pattern; no type info needed; arg is pure var)
  | .assign "=" lhs (.call f args), n =>
      let (lhsPre, lhs', n0, ctx0) := elabExpr ctx lhs n
      let (pre, args', n1, ctx1) := elabCallArgs ctx0 f args n0
      match ctx1.funcs.find? (fun p => p.1 == f) with
      | .none => (lhsPre ++ pre ++ [.assign "=" lhs' (.call f args')], n1, ctx1)
      | .some (_, cf) =>
          match typeOf ctx1 [] [] lhs' with
          | .error _  => (lhsPre ++ pre ++ [.assign "=" lhs' (.call f args')], n1, ctx1)
          | .ok lhsTy =>
              if destIntType lhsTy == destIntType cf.ret then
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
      let (lhsPre, lhs', n0, ctx0) := elabExpr ctx lhs n
      let (rhsPre, rhs', n1, ctx1) := elabExpr ctx0 rhs n0
      match compoundToBinop op with
      | .some bop => (lhsPre ++ rhsPre ++ [mkAssign ctx1 lhs' (.binop bop lhs' rhs')], n1, ctx1)
      | .none     => (lhsPre ++ rhsPre ++ [mkAssign ctx1 lhs' rhs'], n1, ctx1)
  | .codeLoc l s, n =>
      let (stmts, n', ctx') := elabStmt retTy ctx s n
      (stmts.map (.codeLoc l), n', ctx')
  | other, n => ([other], n, ctx)
termination_by s _ => sizeOf s

private def elabStmts (retTy : CType) (ctx : TyCtx) : List CStmt → Nat → List CStmt × Nat × TyCtx
  | [],        n => ([], n, ctx)
  | s :: rest, n =>
      let (sSs,   n1, ctx1) := elabStmt retTy ctx s n
      let (rest', n2, ctx2) := elabStmts retTy ctx1 rest n1
      (sSs ++ rest', n2, ctx2)
termination_by ss _ => sizeOf ss


-- lowerCases: elaborate each case body, strip trailing brk from elaborated output
private def lowerCases (retTy : CType) (ctx : TyCtx) :
    List CCase → Nat → List (CaseLabel × List CStmt) × Nat × TyCtx
  | [],                   n => ([], n, ctx)
  | .mk lbl body :: rest, n =>
      let (bodySs, n1, ctx1) := elabStmts retTy ctx body n
      let (rest', n2, ctx2)  := lowerCases retTy ctx1 rest n1
      ((lbl, bodySs.dropLast) :: rest', n2, ctx2)
termination_by cs _ => sizeOf cs

end

private def elabFuncs (funcTable : List (String × CFunc)) : List CFunc → Nat → List CFunc × Nat
  | [],      n => ([], n)
  | f :: fs, n =>
      let initVars := f.params.map (fun p => (p.name, p.ty)) ++ f.body.flatMap declaredTypes
      let ctx : TyCtx := { vars := initVars, funcs := funcTable }
      let (body', n1, _) := elabStmts f.ret ctx f.body n
      let (fs',   n2) := elabFuncs funcTable fs n1
      ({ f with body := body' } :: fs', n2)

-- enum pre-pass: substitute enumConst and enum type references before elaboration

private def enumValFlat (enums : List CEnumDef) : List (String × Int) :=
  enums.flatMap (fun e => e.members)

private def enumValOf (flat : List (String × Int)) (name : String) : Int :=
  (flat.find? (fun p => p.1 == name)).map (·.2) |>.getD 0

private def resolveEnumsType (ty : CType) : CType :=
  match ty with
  | .enum _ => .scalar ⟨true, .int_⟩ false
  | other   => other

private def resolveEnumsExpr (flat : List (String × Int)) : CExpr → CExpr
  | .enumConst n    => .intlit (enumValOf flat n) .dec ""
  | .binop op l r   => .binop op (resolveEnumsExpr flat l) (resolveEnumsExpr flat r)
  | .unop op e      => .unop op (resolveEnumsExpr flat e)
  | .index b i      => .index (resolveEnumsExpr flat b) (resolveEnumsExpr flat i)
  | .ternary c t f  => .ternary (resolveEnumsExpr flat c)
                                (resolveEnumsExpr flat t)
                                (resolveEnumsExpr flat f)
  | .comma a b      => .comma (resolveEnumsExpr flat a) (resolveEnumsExpr flat b)
  | .incdec op p e  => .incdec op p (resolveEnumsExpr flat e)
  | .cast ty e      => .cast (resolveEnumsType ty) (resolveEnumsExpr flat e)
  | .assign op l r  => .assign op (resolveEnumsExpr flat l) (resolveEnumsExpr flat r)
  | .call f args    => .call f (args.attach.map (fun ⟨e, _⟩ => resolveEnumsExpr flat e))
  | other           => other
termination_by e => sizeOf e
decreasing_by
  all_goals first
    | (have h := List.sizeOf_lt_of_mem ‹_ ∈ (_ : List CExpr)›; simp at h ⊢; omega)
    | simp_wf; omega

mutual

private def resolveEnumsStmt (flat : List (String × Int)) : CStmt → CStmt
  | .decl n ty init =>
      .decl n (resolveEnumsType ty) (init.map (resolveEnumsExpr flat))
  | .assign op lhs rhs =>
      .assign op (resolveEnumsExpr flat lhs) (resolveEnumsExpr flat rhs)
  | .ite c thn els =>
      .ite (resolveEnumsExpr flat c)
           (thn.attach.map (fun ⟨s, _⟩ => resolveEnumsStmt flat s))
           (match els with
            | .none    => .none
            | .some ls => .some (ls.attach.map (fun ⟨s, _⟩ => resolveEnumsStmt flat s)))
  | .whl c body =>
      .whl (resolveEnumsExpr flat c) (body.attach.map (fun ⟨s, _⟩ => resolveEnumsStmt flat s))
  | .dowhile c body =>
      .dowhile (resolveEnumsExpr flat c) (body.attach.map (fun ⟨s, _⟩ => resolveEnumsStmt flat s))
  | .for_ (.some ini) cond (.some stp) body =>
      .for_ (.some (resolveEnumsStmt flat ini)) (cond.map (resolveEnumsExpr flat))
            (.some (resolveEnumsStmt flat stp)) (body.attach.map (fun ⟨s, _⟩ => resolveEnumsStmt flat s))
  | .for_ (.some ini) cond .none body =>
      .for_ (.some (resolveEnumsStmt flat ini)) (cond.map (resolveEnumsExpr flat))
            .none (body.attach.map (fun ⟨s, _⟩ => resolveEnumsStmt flat s))
  | .for_ .none cond (.some stp) body =>
      .for_ .none (cond.map (resolveEnumsExpr flat))
            (.some (resolveEnumsStmt flat stp)) (body.attach.map (fun ⟨s, _⟩ => resolveEnumsStmt flat s))
  | .for_ .none cond .none body =>
      .for_ .none (cond.map (resolveEnumsExpr flat))
            .none (body.attach.map (fun ⟨s, _⟩ => resolveEnumsStmt flat s))
  | .switch scrut cases =>
      .switch (resolveEnumsExpr flat scrut)
              (cases.attach.map (fun ⟨c, _⟩ => resolveEnumsCase flat c))
  | .ret v      => .ret (v.map (resolveEnumsExpr flat))
  | .exprstmt e => .exprstmt (resolveEnumsExpr flat e)
  | .codeLoc l s => .codeLoc l (resolveEnumsStmt flat s)
  | .brk => .brk
termination_by s => sizeOf s
decreasing_by
  all_goals first
    | (have h := List.sizeOf_lt_of_mem ‹_ ∈ (_ : List CCase)›; simp at h ⊢; omega)
    | (have h := List.sizeOf_lt_of_mem ‹_ ∈ (_ : List CStmt)›; simp at h ⊢; omega)
    | simp_wf; omega

private def resolveEnumsCase (flat : List (String × Int)) : CCase → CCase
  | .mk lbl body => .mk lbl (body.attach.map (fun ⟨s, _⟩ => resolveEnumsStmt flat s))
termination_by c => sizeOf c
decreasing_by
  all_goals first
    | (have h := List.sizeOf_lt_of_mem ‹_ ∈ (_ : List CStmt)›; simp at h ⊢; omega)
    | simp_wf; omega

end

private def resolveEnumsFunc (flat : List (String × Int)) (f : CFunc) : CFunc :=
  { f with
    ret    := resolveEnumsType f.ret
    params := f.params.map (fun p => { p with ty := resolveEnumsType p.ty })
    body   := f.body.map (resolveEnumsStmt flat) }

def resolveEnumsProg (prog : CProgram) : CProgram :=
  let flat := enumValFlat prog.enums
  { prog with functions := prog.functions.map (resolveEnumsFunc flat) }

def elabProg (prog : CProgram) : CProgram :=
  let prog' := resolveEnumsProg prog
  let funcTable := prog'.functions.map (fun f => (f.name, f))
  let (fns', _) := elabFuncs funcTable prog'.functions (initCounter prog')
  { prog' with functions := fns' }

-- hasSwitch: true if s contains any CStmt.switch anywhere in the tree
private def hasSwitch : CStmt → Bool
  | .switch _ _            => true
  | .ite _ thn .none       =>
      thn.attach.any (fun ⟨s, _⟩ => hasSwitch s)
  | .ite _ thn (.some els) =>
      thn.attach.any (fun ⟨s, _⟩ => hasSwitch s) ||
      els.attach.any (fun ⟨s, _⟩ => hasSwitch s)
  | .whl _ body            => body.attach.any (fun ⟨s, _⟩ => hasSwitch s)
  | .dowhile _ body        => body.attach.any (fun ⟨s, _⟩ => hasSwitch s)
  | .for_ _ _ _ body       => body.attach.any (fun ⟨s, _⟩ => hasSwitch s)
  | .codeLoc _ s           => hasSwitch s
  | _                      => false
termination_by s => sizeOf s
decreasing_by
  all_goals first
    | (have h := List.sizeOf_lt_of_mem ‹_ ∈ (_ : List CStmt)›; simp at h ⊢; omega)
    | simp_wf; omega

-- findSwitchLoc: return the Loc of the first switch wrapped in codeLoc, if any
private partial def findSwitchLoc : CStmt → Option Loc
  | .codeLoc l (.switch _ _) => some l
  | .codeLoc _ s             => findSwitchLoc s
  | .ite _ thn els           =>
    thn.findSome? findSwitchLoc |>.orElse (fun _ => (els.getD []).findSome? findSwitchLoc)
  | .whl _ body              => body.findSome? findSwitchLoc
  | .dowhile _ body          => body.findSome? findSwitchLoc
  | .for_ _ _ _ body         => body.findSome? findSwitchLoc
  | _                        => none

-- elabCheck: run elabProg; return error if any CStmt.switch remains (fall-through or nested break)
-- error message includes source location when available (GNU format: file:line:col)
def elabCheck (prog : CProgram) : Except String CProgram :=
  let elaborated := elabProg prog
  match elaborated.functions.find? (fun f => f.body.any hasSwitch) with
  | .none   => .ok elaborated
  | .some f =>
    let locStr := match f.body.findSome? findSwitchLoc with
      | .none => ""
      | .some l =>
        let fileStr := l.file.getD "<unknown>"
        let colStr  := match l.col with | .none => "" | .some c => s!":{c}"
        s!"{fileStr}:{l.line}{colStr}: "
    .error s!"{locStr}function '{f.name}' contains unlowered switch (fall-through or nested break)"
