import CSemantics.Ast

-- fresh temp names: __ct0, __ct1, ...
-- counter passed explicitly; returned incremented
def fresh (n : Nat) : String × Nat := (s!"__ct{n}", n + 1)

-- collect decl names to scan for __ct<k> collisions
private partial def ctIdsInStmt : CStmt → List String
  | .decl n _ _        => [n]
  | .for_ ini _ _ body =>
      (ini.map ctIdsInStmt).getD [] ++ body.flatMap ctIdsInStmt
  | .ite _ thn els     =>
      thn.flatMap ctIdsInStmt ++ (els.getD []).flatMap ctIdsInStmt
  | .whl _ body        => body.flatMap ctIdsInStmt
  | .dowhile _ body    => body.flatMap ctIdsInStmt
  | .switch _ cases    =>
      cases.flatMap (fun | .mk _ body => body.flatMap ctIdsInStmt)
  | _                  => []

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

-- elabExpr: recurse through expression tree; elaborate incdec into plain assigns.
-- Returns (prelude statements, pure residual expression, updated counter).
-- pre-incdec ++x:  emits [x = x + 1],                 residual x (new value)
-- post-incdec x++: emits [decl __ctN = x; x = x + 1], residual __ctN (old value)
-- post-incdec temp declared as int; elaborator has no type information.
-- Call args elaborated via List.attach so membership proof enables termination.
private def elabExpr : CExpr → Nat → List CStmt × CExpr × Nat
  | .intlit i, n  => ([], .intlit i, n)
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
      let (pre, args', n') := args.attach.foldl
        (fun (acc : List CStmt × List CExpr × Nat) ⟨e, _⟩ =>
          let (preAcc, esAcc, nAcc) := acc
          let (pre1, e', n1) := elabExpr e nAcc
          (preAcc ++ pre1, esAcc ++ [e'], n1))
        ([], [], n)
      (pre, .call f args', n')
  | .assign op lhs rhs, n =>
      let (pre1, lhs', n1) := elabExpr lhs n
      let (pre2, rhs', n2) := elabExpr rhs n1
      (pre1 ++ pre2, .assign op lhs' rhs', n2)
  | .ternary c t f, n =>
      -- branch preludes inside arms to preserve single-branch evaluation
      let (condPre, c', n1) := elabExpr c n
      let (r, n2)           := fresh n1
      let (tPre, t', n3)    := elabExpr t n2
      let (fPre, f', n4)    := elabExpr f n3
      (condPre ++ [.decl r .int .none,
                   .ite c'
                     (tPre ++ [.assign "=" (.var r) t'])
                     (.some (fPre ++ [.assign "=" (.var r) f']))],
       .var r, n4)
  | .comma a b, n =>
      -- comma correctness for side-effecting first that is a bare assign
      -- is completed by the assignment-lifting rule
      let (firstPre, first', n1) := elabExpr a n
      let (secondPre, b', n2)    := elabExpr b n1
      (firstPre ++ [.exprstmt first'] ++ secondPre, b', n2)
  | .incdec op pos target, n =>
      let (tPre, target', n0) := elabExpr target n
      let delta := if op == "++" then "+" else "-"
      if pos == "pre" then
        (tPre ++ [.assign "=" target' (.binop delta target' (.intlit 1))], target', n0)
      else
        let (t, n') := fresh n0
        (tPre ++ [.decl t .int (.some target'),
                  .assign "=" target' (.binop delta target' (.intlit 1))],
         .var t, n')
termination_by e _ => sizeOf e
decreasing_by
  all_goals first
    | (have h := List.sizeOf_lt_of_mem ‹_ ∈ (_ : List CExpr)›; simp at h ⊢; omega)
    | simp_wf; omega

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
    [CStmt.whl (.intlit 1)
      (condPre ++ [CStmt.ite cond' [] (.some [CStmt.brk])] ++ body)]

mutual

-- elabStmt: for_ and dowhile eliminated; incdec and compound-assign elaborated;
-- conditions and scrutinees elaborated; side-effecting conditions restructured.
-- equation style; termination_by ignores the counter (structural on first argument).
private def elabStmt : CStmt → Nat → List CStmt × Nat
  | .exprstmt (.incdec op _ target), n =>
      -- value discarded; pos irrelevant at statement position
      let delta := if op == "++" then "+" else "-"
      let (tPre, target', n') := elabExpr target n
      (tPre ++ [.assign "=" target' (.binop delta target' (.intlit 1))], n')
  | .exprstmt e, n =>
      let (pre, e', n') := elabExpr e n
      (pre ++ [.exprstmt e'], n')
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
        | .none   => ([], CExpr.intlit 1, n1)
        | .some c => elabExpr c n1
      let (bodySs, n3) := elabStmts body n2
      let (stepSs, n4) := match step with
        | .none    => ([], n3)
        | .some st => elabStmt st n3
      (iniSs ++ whlWithCond condPre condExpr (bodySs ++ stepSs), n4)
  | .dowhile cond body, n =>
      -- body runs first, then while; effectful condition restructured via whlWithCond
      let (condPre, cond', n0) : List CStmt × CExpr × Nat := elabExpr cond n
      let (bodySs, n') := elabStmts body n0
      (bodySs ++ whlWithCond condPre cond' bodySs, n')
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
      -- scrutinee evaluated once; ePre runs before the switch
      let (ePre, e', n0) : List CStmt × CExpr × Nat := elabExpr e n
      let (cases', n') := elabCases cases n0
      let switchSs : List CStmt := [CStmt.switch e' cases']
      (ePre ++ switchSs, n')
  | .assign op lhs rhs, n =>
      -- lhs appears twice: intentional for pure lvalues (var, index with pure index expr);
      -- c evaluates lhs once strictly, so side-effecting lvalues would be wrong here
      let (lhsPre, lhs', n0) := elabExpr lhs n
      let (rhsPre, rhs', n1) := elabExpr rhs n0
      match compoundToBinop op with
      | .some bop => (lhsPre ++ rhsPre ++ [.assign "=" lhs' (.binop bop lhs' rhs')], n1)
      | .none     => (lhsPre ++ rhsPre ++ [.assign op lhs' rhs'], n1)
  | other, n => ([other], n)
termination_by s _ => sizeOf s

private def elabStmts : List CStmt → Nat → List CStmt × Nat
  | [],        n => ([], n)
  | s :: rest, n =>
      let (sSs,   n1) := elabStmt s n
      let (rest', n2) := elabStmts rest n1
      (sSs ++ rest', n2)
termination_by ss _ => sizeOf ss

private def elabCase : CCase → Nat → CCase × Nat
  | .mk label body, n =>
      let (bodySs, n') := elabStmts body n
      (.mk label bodySs, n')
termination_by c _ => sizeOf c

private def elabCases : List CCase → Nat → List CCase × Nat
  | [],        n => ([], n)
  | c :: rest, n =>
      let (c',    n1) := elabCase c n
      let (rest', n2) := elabCases rest n1
      (c' :: rest', n2)
termination_by cs _ => sizeOf cs

end

private def elabFuncs : List CFunc → Nat → List CFunc × Nat
  | [],      n => ([], n)
  | f :: fs, n =>
      let (body', n1) := elabStmts f.body n
      let (fs',   n2) := elabFuncs fs n1
      ({ f with body := body' } :: fs', n2)

def elabProg (prog : CProgram) : CProgram :=
  let (fns', _) := elabFuncs prog.functions (initCounter prog)
  { prog with functions := fns' }
