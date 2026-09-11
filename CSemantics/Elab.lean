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

-- elabExpr: identity for now; expression rules extend this later
def elabExpr (e : CExpr) : CExpr := e

-- maps compound-assignment op to its matching binary op; none for unrecognized
private def compoundToBinop : String → Option String
  | "+=" => .some "+"
  | "-=" => .some "-"
  | "*=" => .some "*"
  | "/=" => .some "/"
  | "%=" => .some "%"
  | _    => .none

mutual

-- elabStmt: for_ and dowhile eliminated; all other statements recurse into children
-- equation style mirrors checkStmt in Validate.lean; termination_by binds both args
private def elabStmt : CStmt → Nat → List CStmt × Nat
  | .for_ ini cond step body, n =>
      -- for (ini?, cond?, step?, body) → [ini?] ++ [while cond' (body' ++ step?)]
      -- missing cond = integer true (intlit 1); missing ini/step contribute nothing
      let (iniSs,  n1) := match ini with
        | .none   => ([], n)
        | .some i => elabStmt i n
      let (bodySs, n2) := elabStmts body n1
      let (stepSs, n3) := match step with
        | .none    => ([], n2)
        | .some st => elabStmt st n2
      let cond' := cond.getD (.intlit 1)
      (iniSs ++ [.whl cond' (bodySs ++ stepSs)], n3)
  | .dowhile cond body, n =>
      -- standard desugaring: body ast duplicated (first execution + loop)
      let (bodySs, n') := elabStmts body n
      (bodySs ++ [.whl cond bodySs], n')
  | .ite c thn els, n =>
      let (thnSs, n1) := elabStmts thn n
      let (els',  n2) := match els with
        | .none    => (.none, n1)
        | .some ls => let (lsSs, n') := elabStmts ls n1; (.some lsSs, n')
      ([.ite c thnSs els'], n2)
  | .whl c body, n =>
      let (bodySs, n') := elabStmts body n
      ([.whl c bodySs], n')
  | .switch e cases, n =>
      let (cases', n') := elabCases cases n
      ([.switch e cases'], n')
  | .assign op lhs rhs, n =>
      -- lhs appears twice: intentional for pure lvalues (var, index with pure index expr);
      -- c evaluates lhs once strictly, so side-effecting lvalues would be wrong here
      let lhs' := elabExpr lhs
      let rhs' := elabExpr rhs
      match compoundToBinop op with
      | .some bop => ([.assign "=" lhs' (.binop bop lhs' rhs')], n)
      | .none     => ([.assign op lhs' rhs'], n)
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
