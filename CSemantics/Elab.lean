import CSemantics.Ast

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

-- elabExpr: recurse through expression tree; elaborate incdec into plain assigns.
-- Returns (prelude statements, pure residual expression, updated counter).
-- pre-incdec ++x:  emits [x = x + 1],                 residual x (new value)
-- post-incdec x++: emits [decl __ctN = x; x = x + 1], residual __ctN (old value)
-- post-incdec temp declared as int; elaborator has no type information.
-- Call args elaborated via List.attach so membership proof enables termination.
private def elabExpr : CExpr → Nat → List CStmt × CExpr × Nat
  | .intlit i r s, n  => ([], .intlit i r s, n)
  | .var v, n     => ([], .var v, n)
  | .binop op l r, n =>
      let (pre1, l', n1) := elabExpr l n
      let (pre2, r', n2) := elabExpr r n1
      (pre1 ++ pre2, .binop op l' r', n2)
  | .unop op e, n =>
      let (pre, e', n') := elabExpr e n
      (pre, .unop op e', n')
  | .index b i, n =>
      let (pre1, b', n1) := elabExpr b n
      let (pre2, i', n2) := elabExpr i n1
      (pre1 ++ pre2, .index b' i', n2)
  | .call f args, n =>
      -- elaborate args left-to-right; lift call to a fresh temp
      -- call-position statements (assign/decl/exprstmt) handled in elabStmt before reaching here
      let (pre, args', n1) := args.attach.foldl
        (fun (acc : List CStmt × List CExpr × Nat) ⟨e, _⟩ =>
          let (preAcc, esAcc, nAcc) := acc
          let (pre1, e', n1) := elabExpr e nAcc
          (preAcc ++ pre1, esAcc ++ [e'], n1))
        ([], [], n)
      let (t, n2) := fresh n1
      (pre ++ [.decl t (.scalar ⟨true, .int_⟩ false) (.some (.call f args'))], .var t, n2)
  | .assign op lhs rhs, n =>
      -- lvalues are pure (var or index with pure index) in accepted surface; lPre empty in practice
      let (lPre, l', n1) := elabExpr lhs n
      let (rPre, r', n2) := elabExpr rhs n1
      let stmt := match compoundToBinop op with
        | .some bop => CStmt.assign "=" l' (.binop bop l' r')
        | .none     => CStmt.assign op l' r'
      (rPre ++ lPre ++ [stmt], l', n2)
  | .ternary c t f, n =>
      -- branch preludes inside arms to preserve single-branch evaluation
      let (condPre, c', n1) := elabExpr c n
      let (r, n2)           := fresh n1
      let (tPre, t', n3)    := elabExpr t n2
      let (fPre, f', n4)    := elabExpr f n3
      (condPre ++ [.decl r (.scalar ⟨true, .int_⟩ false) .none,
                   .ite c'
                     (tPre ++ [.assign "=" (.var r) t'])
                     (.some (fPre ++ [.assign "=" (.var r) f']))],
       .var r, n4)
  | .comma a b, n =>
      -- CExpr.assign lifting handles bare assign first: l' is pure lvalue; only emit exprstmt for calls
      let (firstPre, first', n1) := elabExpr a n
      let (secondPre, b', n2)    := elabExpr b n1
      let fDiscard : List CStmt  := if containsCall first' then [.exprstmt first'] else []
      (firstPre ++ fDiscard ++ secondPre, b', n2)
  | .incdec op pos target, n =>
      let (tPre, target', n0) := elabExpr target n
      let delta := if op == "++" then "+" else "-"
      if pos == "pre" then
        (tPre ++ [.assign "=" target' (.binop delta target' (.intlit 1 .dec ""))], target', n0)
      else
        let (t, n') := fresh n0
        (tPre ++ [.decl t (.scalar ⟨true, .int_⟩ false) (.some target'),
                  .assign "=" target' (.binop delta target' (.intlit 1 .dec ""))],
         .var t, n')
  | .cast ty e, n =>
      let (pre, e', n') := elabExpr e n
      (pre, .cast ty e', n')
  -- unreachable after resolveEnumsProg; kept for exhaustiveness
  | .enumConst _, n => ([], .intlit 0 .dec "", n)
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

-- buildOr: (t == v1) || (t == v2) || ... for a list of switch case values
private def buildOr (t : String) : List Int → CExpr
  | []        => .intlit 0 .dec ""
  | [v]       => .binop "==" (.var t) (.intlit v .dec "")
  | v :: rest => .binop "||" (.binop "==" (.var t) (.intlit v .dec "")) (buildOr t rest)

-- buildSwitchChain: nested ite from (label, stripped body) list
-- explicit cases form the if-chain in source order; dflt is the final else
private def buildSwitchChain (t : String) (lowered : List (CaseLabel × List CStmt)) : List CStmt :=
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
      [.ite (buildOr t vals) body (if acc.isEmpty then dflt else .some acc)])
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

-- elaborate a list of call arguments left-to-right; inner calls lifted by elabExpr
-- used by call-position cases in elabStmt to keep the outer call in place
private def elabCallArgs (args : List CExpr) (n : Nat) : List CStmt × List CExpr × Nat :=
  args.attach.foldl
    (fun (acc : List CStmt × List CExpr × Nat) ⟨e, _⟩ =>
      let (preAcc, esAcc, nAcc) := acc
      let (pre1, e', n1) := elabExpr e nAcc
      (preAcc ++ pre1, esAcc ++ [e'], n1))
    ([], [], n)

mutual

-- elabStmt: for_ and dowhile eliminated; incdec and compound-assign elaborated;
-- conditions and scrutinees elaborated; side-effecting conditions restructured.
-- equation style; termination_by ignores the counter (structural on first argument).
private def elabStmt : CStmt → Nat → List CStmt × Nat
  | .exprstmt (.incdec op _ target), n =>
      -- value discarded; pos irrelevant at statement position
      let delta := if op == "++" then "+" else "-"
      let (tPre, target', n') := elabExpr target n
      (tPre ++ [.assign "=" target' (.binop delta target' (.intlit 1 .dec ""))], n')
  -- call-position: entire exprstmt is a call; elaborate args only, keep call in place
  | .exprstmt (.call f args), n =>
      let (pre, args', n') := elabCallArgs args n
      (pre ++ [.exprstmt (.call f args')], n')
  | .exprstmt e, n =>
      let (pre, e', n') := elabExpr e n
      (pre ++ [.exprstmt e'], n')
  -- call-position: decl initializer is a call; elaborate args only, keep call in place
  | .decl name ty (.some (.call f args)), n =>
      let (pre, args', n') := elabCallArgs args n
      (pre ++ [.decl name ty (.some (.call f args'))], n')
  | .decl name ty (.some e), n =>
      let (pre, e', n') := elabExpr e n
      (pre ++ [.decl name ty (.some e')], n')
  | .decl name ty .none, n =>
      ([.decl name ty .none], n)
  | .ret (.some e), n =>
      let (pre, e', n') := elabExpr e n
      (pre ++ [.ret (.some e')], n')
  | .ret .none, n =>
      ([.ret .none], n)
  | .for_ ini cond step body, n =>
      -- for (ini?, cond?, step?) body → [ini?] ++ whlWithCond on elaborated cond
      let (iniSs, n1) := match ini with
        | .none   => ([], n)
        | .some i => elabStmt i n
      let (condPre, condExpr, n2) : List CStmt × CExpr × Nat := match cond with
        | .none   => ([], CExpr.intlit 1 .dec "", n1)
        | .some c => elabExpr c n1
      let (bodySs, n3) := elabStmts body n2
      let (stepSs, n4) := match step with
        | .none    => ([], n3)
        | .some st => elabStmt st n3
      (iniSs ++ whlWithCond condPre condExpr (bodySs ++ stepSs), n4)
  | .dowhile cond body, n =>
      -- while(1) { body; condPre; if cond' {} else { break } } — single body, test after
      let (condPre, cond', n0) : List CStmt × CExpr × Nat := elabExpr cond n
      let (bodySs, n') := elabStmts body n0
      ([CStmt.whl (.intlit 1 .dec "")
          (bodySs ++ condPre ++ [CStmt.ite cond' [] (.some [CStmt.brk])])], n')
  | .ite c thn els, n =>
      -- condition evaluated once; condPre runs before the branch
      let (condPre, c', n0) : List CStmt × CExpr × Nat := elabExpr c n
      let (thnSs, n1) := elabStmts thn n0
      let (els', n2) : Option (List CStmt) × Nat := match els with
        | .none    => (.none, n1)
        | .some ls => let (lsSs, n') := elabStmts ls n1; (.some lsSs, n')
      let iteSs : List CStmt := [CStmt.ite c' thnSs els']
      (condPre ++ iteSs, n2)
  | .whl c body, n =>
      -- condition re-evaluated each iteration; effectful condition restructured
      let (condPre, c', n0) : List CStmt × CExpr × Nat := elabExpr c n
      let (bodySs, n') := elabStmts body n0
      (whlWithCond condPre c' bodySs, n')
  | .switch e cases, n =>
      if !allCasesOk cases then
        -- not break-terminated or has nested free break; leave unchanged for elabCheck
        ([.switch e cases], n)
      else
        let (sPre, s', n1) : List CStmt × CExpr × Nat := elabExpr e n
        let (tName, n2)    := fresh n1
        let (lowered, n3)  := lowerCases cases n2
        let chain          := buildSwitchChain tName lowered
        (sPre ++ [.decl tName (.scalar ⟨true, .int_⟩ false) (.some s')] ++ chain, n3)
  -- call-position: plain assign whose entire rhs is a call; elaborate args only, keep call in place
  -- compound ops fall through to generic (they expand to binop, not call-position)
  -- this keeps p = twice(p) unchanged (pow2sum pattern; no type info needed; arg is pure var)
  | .assign "=" lhs (.call f args), n =>
      let (lhsPre, lhs', n0) := elabExpr lhs n
      let (pre, args', n1) := elabCallArgs args n0
      (lhsPre ++ pre ++ [.assign "=" lhs' (.call f args')], n1)
  | .assign op lhs rhs, n =>
      -- lhs appears twice: intentional for pure lvalues (var, index with pure index expr);
      -- c evaluates lhs once strictly, so side-effecting lvalues would be wrong here
      let (lhsPre, lhs', n0) := elabExpr lhs n
      let (rhsPre, rhs', n1) := elabExpr rhs n0
      match compoundToBinop op with
      | .some bop => (lhsPre ++ rhsPre ++ [.assign "=" lhs' (.binop bop lhs' rhs')], n1)
      | .none     => (lhsPre ++ rhsPre ++ [.assign op lhs' rhs'], n1)
  | .codeLoc l s, n =>
      let (stmts, n') := elabStmt s n
      (stmts.map (.codeLoc l), n')
  | other, n => ([other], n)
termination_by s _ => sizeOf s

private def elabStmts : List CStmt → Nat → List CStmt × Nat
  | [],        n => ([], n)
  | s :: rest, n =>
      let (sSs,   n1) := elabStmt s n
      let (rest', n2) := elabStmts rest n1
      (sSs ++ rest', n2)
termination_by ss _ => sizeOf ss


-- lowerCases: elaborate each case body, strip trailing brk from elaborated output
private def lowerCases : List CCase → Nat → List (CaseLabel × List CStmt) × Nat
  | [],                   n => ([], n)
  | .mk lbl body :: rest, n =>
      let (bodySs, n1) := elabStmts body n
      let (rest', n2)  := lowerCases rest n1
      ((lbl, bodySs.dropLast) :: rest', n2)
termination_by cs _ => sizeOf cs

end

private def elabFuncs : List CFunc → Nat → List CFunc × Nat
  | [],      n => ([], n)
  | f :: fs, n =>
      let (body', n1) := elabStmts f.body n
      let (fs',   n2) := elabFuncs fs n1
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
  let (fns', _) := elabFuncs prog'.functions (initCounter prog')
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
