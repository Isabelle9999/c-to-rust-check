import CSemantics.FromJson
import CSemantics.Validate
import CSemantics.Elab

private def ofExcept {α : Type} : Except String α → IO α
  | .ok v    => pure v
  | .error s => throw (IO.userError s)

private def parseGolden (name : String) : IO CProgram := do
  let text ← IO.FS.readFile s!"tests/golden/{name}.json"
  ofExcept (Lean.Json.parse text >>= Lean.fromJson?)

-- Search expression tree for any node satisfying pred
private partial def anyInExpr (pred : CExpr → Bool) : CExpr → Bool
  | e =>
    if pred e then true
    else match e with
    | .binop _ l r   => anyInExpr pred l || anyInExpr pred r
    | .unop _ e'     => anyInExpr pred e'
    | .incdec _ _ t  => anyInExpr pred t
    | .ternary c t f => anyInExpr pred c || anyInExpr pred t || anyInExpr pred f
    | .comma a b     => anyInExpr pred a || anyInExpr pred b
    | .index b i     => anyInExpr pred b || anyInExpr pred i
    | .call _ args   => args.any (anyInExpr pred)
    | .assign _ l r  => anyInExpr pred l || anyInExpr pred r
    | _              => false

-- Search statement tree for any expression satisfying pred
private partial def anyExprInStmt (pred : CExpr → Bool) : CStmt → Bool
  | .decl _ _ (.some e) => anyInExpr pred e
  | .assign _ l r       => anyInExpr pred l || anyInExpr pred r
  | .ite e thn els      =>
    anyInExpr pred e || thn.any (anyExprInStmt pred) ||
    (els.getD []).any (anyExprInStmt pred)
  | .whl e body         => anyInExpr pred e || body.any (anyExprInStmt pred)
  | .dowhile e body     => anyInExpr pred e || body.any (anyExprInStmt pred)
  | .for_ ini con stp body =>
    (ini.map (anyExprInStmt pred)).getD false ||
    (con.map (anyInExpr pred)).getD false ||
    (stp.map (anyExprInStmt pred)).getD false ||
    body.any (anyExprInStmt pred)
  | .switch e cases =>
    anyInExpr pred e ||
    cases.any (fun | .mk _ body => body.any (anyExprInStmt pred))
  | .ret (.some e)  => anyInExpr pred e
  | .exprstmt e     => anyInExpr pred e
  | _               => false

-- Search statement tree for any statement satisfying pred
private partial def anyInStmt (pred : CStmt → Bool) : CStmt → Bool
  | s =>
    if pred s then true
    else match s with
    | .ite _ thn els  =>
      thn.any (anyInStmt pred) || (els.getD []).any (anyInStmt pred)
    | .whl _ body     => body.any (anyInStmt pred)
    | .dowhile _ body => body.any (anyInStmt pred)
    | .for_ ini _ stp body =>
      (ini.map (anyInStmt pred)).getD false ||
      (stp.map (anyInStmt pred)).getD false ||
      body.any (anyInStmt pred)
    | .switch _ cases =>
      cases.any (fun | .mk _ body => body.any (anyInStmt pred))
    | _ => false

private def progHasExpr (pred : CExpr → Bool) (prog : CProgram) : Bool :=
  prog.functions.any fun f => f.body.any (anyExprInStmt pred)

private def progHasStmt (pred : CStmt → Bool) (prog : CProgram) : Bool :=
  prog.functions.any fun f => f.body.any (anyInStmt pred)

-- Collect all CCase lists from switches anywhere in the program
private partial def switchCasesInStmt : CStmt → List CCase
  | .switch _ cases  => cases
  | .ite _ thn els   => (thn ++ els.getD []).flatMap switchCasesInStmt
  | .whl _ body      => body.flatMap switchCasesInStmt
  | .dowhile _ body  => body.flatMap switchCasesInStmt
  | .for_ _ _ _ body => body.flatMap switchCasesInStmt
  | _                => []

private def allSwitchCases (prog : CProgram) : List CCase :=
  prog.functions.flatMap fun f => f.body.flatMap switchCasesInStmt

-- Field-survival checks
-- weekday: switch must have both a dflt case and an explicit case with a non-empty int list
private def checkWeekday (prog : CProgram) : IO Unit := do
  let cases := allSwitchCases prog
  if !cases.any (fun | .mk .dflt _ => true | _ => false) then
    throw (IO.userError "weekday: no CaseLabel.dflt found in switch cases")
  if !cases.any (fun | .mk (.explicit (_ :: _)) _ => true | _ => false) then
    throw (IO.userError "weekday: no CaseLabel.explicit with non-empty list found")

-- min3: must contain CExpr.assign (expression-position assign, inside comma)
private def checkMin3 (prog : CProgram) : IO Unit := do
  if !progHasExpr (fun | .assign _ _ _ => true | _ => false) prog then
    throw (IO.userError "min3: no CExpr.assign (expression-position assign) found")

-- pow2sum: must have an incdec with pos="post" and a decl with init=some
private def checkPow2sum (prog : CProgram) : IO Unit := do
  if !progHasExpr (fun | .incdec _ "post" _ => true | _ => false) prog then
    throw (IO.userError "pow2sum: no CExpr.incdec with pos=\"post\" found")
  if !progHasStmt (fun | .decl _ _ (.some _) => true | _ => false) prog then
    throw (IO.userError "pow2sum: no CStmt.decl with init=some found")

def main : IO Unit := do
  let names : List String :=
    ["abs_i", "accumulate", "bsearch", "clamp01", "fact",
     "gcd", "max2", "min3", "pow2sum", "sum_array", "weekday"]

  -- structural round-trip: deserialize(serialize(v0)) == v0 via derived BEq
  for name in names do
    let text ← IO.FS.readFile s!"tests/golden/{name}.json"
    let j    ← ofExcept (Lean.Json.parse text)
    let v0 : CProgram ← ofExcept (Lean.fromJson? j)
    let v1 : CProgram ← ofExcept (Lean.fromJson? (Lean.toJson v0))
    if !(v0 == v1) then
      IO.eprintln s!"{name}: structural round-trip FAILED"
      IO.Process.exit 1
    IO.println s!"{name}: round-trip ok"

  -- targeted field-survival checks for three goldens
  checkWeekday  (← parseGolden "weekday")
  IO.println "weekday: field checks ok"
  checkMin3     (← parseGolden "min3")
  IO.println "min3: field checks ok"
  checkPow2sum  (← parseGolden "pow2sum")
  IO.println "pow2sum: field checks ok"
  IO.println "all 11 goldens passed"

  -- input classification: six core programs must classify true
  for name in (["abs_i", "clamp01", "fact", "gcd", "max2", "sum_array"] : List String) do
    let prog ← parseGolden name
    if !coreNF prog then
      throw (IO.userError s!"coreNF: expected true for core program {name}")
    IO.println s!"{name}: input coreNF=true (core) ok"

  -- input classification: five surface programs must classify false
  for name in (["accumulate", "bsearch", "min3", "pow2sum", "weekday"] : List String) do
    let prog ← parseGolden name
    if coreNF prog then
      throw (IO.userError s!"coreNF: expected false for surface program {name}")
    IO.println s!"{name}: input coreNF=false (surface) ok"

  -- validate: all eleven goldens must pass well-formedness check
  for name in names do
    let prog ← parseGolden name
    match validate prog with
    | .ok _ => IO.println s!"{name}: validates ok"
    | .error e => throw (IO.userError s!"{name}: validate failed: {repr e}")

  -- negative validate: unbound variable
  let ubProg : CProgram := {
    file := "t.c", functions := [{
      name := "f", ret := .int, params := [],
      body := [.ret (.some (.var "x"))] }] }
  match validate ubProg with
  | .error (.UnboundVar _ _) => IO.println "neg unbound-var: ok"
  | .ok _   => throw (IO.userError "neg unbound-var: expected error, got ok")
  | .error e => throw (IO.userError s!"neg unbound-var: wrong error: {repr e}")

  -- negative validate: call to unknown function
  let ukProg : CProgram := {
    file := "t.c", functions := [{
      name := "f", ret := .int, params := [],
      body := [.ret (.some (.call "g" []))] }] }
  match validate ukProg with
  | .error (.UnknownFunction _ _) => IO.println "neg unknown-fn: ok"
  | .ok _    => throw (IO.userError "neg unknown-fn: expected error, got ok")
  | .error e => throw (IO.userError s!"neg unknown-fn: wrong error: {repr e}")

  -- negative validate: arity mismatch (g takes 1 param, called with 0)
  let arProg : CProgram := {
    file := "t.c", functions := [
      { name := "g", ret := .int, params := [⟨"x", .int⟩],
        body := [.ret (.some (.intlit 0))] },
      { name := "f", ret := .int, params := [],
        body := [.ret (.some (.call "g" []))] }] }
  match validate arProg with
  | .error (.ArityMismatch _ _ _) => IO.println "neg arity-mismatch: ok"
  | .ok _    => throw (IO.userError "neg arity-mismatch: expected error, got ok")
  | .error e => throw (IO.userError s!"neg arity-mismatch: wrong error: {repr e}")

  -- negative validate: duplicate function name
  let dupProg : CProgram := {
    file := "t.c", functions := [
      { name := "f", ret := .int, params := [], body := [.ret (.some (.intlit 0))] },
      { name := "f", ret := .int, params := [], body := [.ret (.some (.intlit 1))] }] }
  match validate dupProg with
  | .error (.DuplicateFunction _) => IO.println "neg dup-fn: ok"
  | .ok _    => throw (IO.userError "neg dup-fn: expected error, got ok")
  | .error e => throw (IO.userError s!"neg dup-fn: wrong error: {repr e}")

  -- initConfig: max2 with x=3, y=5 yields correct Config
  let max2Prog ← parseGolden "max2"
  match validate max2Prog with
  | .error e => throw (IO.userError s!"initConfig: validate max2 failed: {repr e}")
  | .ok vp =>
    match initConfig vp "max2" [.int32 3, .int32 5] with
    | .error e => throw (IO.userError s!"initConfig: init failed: {repr e}")
    | .ok cfg =>
      let max2Func ← match max2Prog.functions.head? with
        | .some f => pure f
        | .none   => throw (IO.userError "initConfig: max2 has no functions")
      if !(cfg.stmt == max2Func.body) then
        throw (IO.userError "initConfig: stmt does not match max2 body")
      if !(cfg.env.scalars.get? "x" == .some (.int32 3)) then
        throw (IO.userError "initConfig: x not bound to int32 3")
      if !(cfg.env.scalars.get? "y" == .some (.int32 5)) then
        throw (IO.userError "initConfig: y not bound to int32 5")
      if !cfg.calls.isEmpty then
        throw (IO.userError "initConfig: calls not empty")
      IO.println "initConfig max2: ok"

  -- fresh name generator: three successive calls yield __ct0, __ct1, __ct2
  let (n0, c1) := fresh 0
  let (n1, c2) := fresh c1
  let (n2, _)  := fresh c2
  if !(n0 == "__ct0" && n1 == "__ct1" && n2 == "__ct2") then
    throw (IO.userError s!"fresh: expected __ct0/__ct1/__ct2, got {n0}/{n1}/{n2}")
  IO.println "elab fresh names: deterministic and distinct ok"

  -- hand-built program with a for loop and a do-while
  let handProg : CProgram := {
    file := "test.c",
    functions := [{
      name := "f", ret := .int, params := [],
      body := [
        .decl "x" .int .none,
        .for_ (.some (.decl "i" .int (.some (.intlit 0))))
              (.some (.binop "<" (.var "i") (.intlit 5)))
              (.some (.exprstmt (.incdec "++" "post" (.var "i"))))
              [.assign "=" (.var "x") (.binop "+" (.var "x") (.var "i"))],
        .dowhile (.binop ">" (.var "x") (.intlit 0))
                 [.assign "=" (.var "x") (.binop "-" (.var "x") (.intlit 1))],
        .ret (.some (.var "x"))
      ]
    }]
  }
  let handElab := elabProg handProg
  if progHasStmt (fun | .for_ _ _ _ _ => true | _ => false) handElab then
    throw (IO.userError "elab hand-built: for_ found after elaboration")
  if progHasStmt (fun | .dowhile _ _ => true | _ => false) handElab then
    throw (IO.userError "elab hand-built: dowhile found after elaboration")
  IO.println "elab hand-built: no for_ or dowhile ok"

  -- dowhile single-body: body with value-used post-increment declares temp exactly once
  -- old duplication emitted bodySs twice; the temp decl inside bodySs would appear in two scopes
  let dwTempBody : List CStmt := [
    .dowhile (.binop "<" (.var "x") (.intlit 10))
             [.assign "=" (.var "y") (.incdec "++" "post" (.var "x"))] ]
  let dwTempF : CFunc := { name := "f", ret := .int, params := [⟨"x", .int⟩, ⟨"y", .int⟩], body := dwTempBody }
  let dwTempProg : CProgram := { file := "t.c", functions := [dwTempF] }
  let dwTempElab := elabProg dwTempProg
  if progHasStmt (fun | .dowhile _ _ => true | _ => false) dwTempElab then
    throw (IO.userError "elab dowhile temp: dowhile found after elaboration")
  let dwElabBody := (dwTempElab.functions.head?.map (·.body)).getD []
  match dwElabBody with
  | [CStmt.whl (CExpr.intlit 1) whlBody] =>
    let ctDecls := whlBody.filter (fun | .decl n _ _ => n.startsWith "__ct" | _ => false)
    if ctDecls.length != 1 then
      throw (IO.userError s!"elab dowhile temp: expected 1 __ct decl in loop body, got {ctDecls.length}")
    IO.println "elab dowhile temp: no dowhile, temp declared exactly once ok"
  | _ => throw (IO.userError s!"elab dowhile temp: unexpected body {repr dwElabBody}")

  -- corpus programs known to contain for/do-while: elaboration eliminates them
  -- not asserting full coreNF here: other surface constructs remain (incdec, etc.)
  for name in (["bsearch", "accumulate", "pow2sum"] : List String) do
    let prog ← parseGolden name
    let elabbed := elabProg prog
    if progHasStmt (fun | .for_ _ _ _ _ => true | _ => false) elabbed then
      throw (IO.userError s!"elab {name}: for_ found after elaboration")
    if progHasStmt (fun | .dowhile _ _ => true | _ => false) elabbed then
      throw (IO.userError s!"elab {name}: dowhile found after elaboration")
    IO.println s!"elab {name}: no for_ or dowhile ok"

  -- compound assignment: each of the five ops maps to the correct binop
  let compoundOps : List (String × String) :=
    [("+=", "+"), ("-=", "-"), ("*=", "*"), ("/=", "/"), ("%=", "%")]
  for (cop, expectedBop) in compoundOps do
    let body : List CStmt := [.assign cop (.var "a") (.var "b")]
    let f : CFunc := { name := "f", ret := .int, params := [], body := body }
    let p : CProgram := { file := "t.c", functions := [f] }
    let firstStmt : Option CStmt :=
      (elabProg p).functions.head?.bind (fun f => f.body.head?)
    match firstStmt with
    | .some (CStmt.assign "=" _ rhs) =>
      match rhs with
      | CExpr.binop bop _ _ =>
        if bop != expectedBop then
          throw (IO.userError s!"compound {cop}: wrong binop {bop}, want {expectedBop}")
        IO.println s!"elab compound {cop}: ok"
      | _ => throw (IO.userError s!"compound {cop}: rhs not a binop: {repr rhs}")
    | other => throw (IO.userError s!"compound {cop}: unexpected {repr other}")

  -- corpus: no compound-op assign remains after elaboration
  -- not asserting full coreNF: incdec and other surface constructs remain in both programs
  let compoundOpSet : List String := ["+=", "-=", "*=", "/=", "%="]
  for name in (["accumulate", "pow2sum"] : List String) do
    let prog ← parseGolden name
    let elabbed := elabProg prog
    if progHasStmt (fun | .assign op _ _ => compoundOpSet.contains op | _ => false) elabbed then
      throw (IO.userError s!"elab {name}: compound assign found after elaboration")
    IO.println s!"elab {name}: no compound assign ok"

  -- incdec: no incdec expression remains in hand-built program after elaboration
  if progHasExpr (fun | .incdec _ _ _ => true | _ => false) handElab then
    throw (IO.userError "elab hand-built: incdec found after elaboration")
  IO.println "elab hand-built: no incdec ok"

  -- incdec: expression-position pre-increment (++x)
  -- assign "=" y (++x)  elaborates to: [x = x+1; y = x]
  let preIncBody : List CStmt := [
    .decl "x" .int (.some (.intlit 3)),
    .decl "y" .int .none,
    .assign "=" (.var "y") (.incdec "++" "pre" (.var "x")),
    .ret (.some (.var "y")) ]
  let preIncF : CFunc := { name := "f", ret := .int, params := [], body := preIncBody }
  let preIncProg : CProgram := { file := "t.c", functions := [preIncF] }
  let preIncElab := elabProg preIncProg
  if progHasExpr (fun | .incdec _ _ _ => true | _ => false) preIncElab then
    throw (IO.userError "elab pre-inc expr: incdec found after elaboration")
  IO.println "elab pre-inc expr: no incdec ok"

  -- incdec: expression-position post-increment (x++)
  -- assign "=" y (x++)  elaborates to: [decl __ctN = x; x = x+1; y = __ctN]
  let postIncBody : List CStmt := [
    .decl "x" .int (.some (.intlit 3)),
    .decl "y" .int .none,
    .assign "=" (.var "y") (.incdec "++" "post" (.var "x")),
    .ret (.some (.var "y")) ]
  let postIncF : CFunc := { name := "f", ret := .int, params := [], body := postIncBody }
  let postIncProg : CProgram := { file := "t.c", functions := [postIncF] }
  let postIncElab := elabProg postIncProg
  if progHasExpr (fun | .incdec _ _ _ => true | _ => false) postIncElab then
    throw (IO.userError "elab post-inc expr: incdec found after elaboration")
  if !progHasStmt (fun | .decl n _ (.some _) => n.startsWith "__ct" | _ => false) postIncElab then
    throw (IO.userError "elab post-inc expr: no __ct temp decl found")
  IO.println "elab post-inc expr: no incdec, temp decl present ok"

  -- incdec: expression-position pre-decrement (--x)
  -- assign "=" y (--x)  elaborates to: [x = x-1; y = x]
  let preDecBody : List CStmt := [
    .decl "x" .int (.some (.intlit 3)),
    .decl "y" .int .none,
    .assign "=" (.var "y") (.incdec "--" "pre" (.var "x")),
    .ret (.some (.var "y")) ]
  let preDecF : CFunc := { name := "f", ret := .int, params := [], body := preDecBody }
  let preDecProg : CProgram := { file := "t.c", functions := [preDecF] }
  let preDecElab := elabProg preDecProg
  if progHasExpr (fun | .incdec _ _ _ => true | _ => false) preDecElab then
    throw (IO.userError "elab pre-dec expr: incdec found after elaboration")
  IO.println "elab pre-dec expr: no incdec ok"

  -- incdec: expression-position post-decrement (x--)
  -- assign "=" y (x--)  elaborates to: [decl __ctN = x; x = x-1; y = __ctN]
  let postDecBody : List CStmt := [
    .decl "x" .int (.some (.intlit 3)),
    .decl "y" .int .none,
    .assign "=" (.var "y") (.incdec "--" "post" (.var "x")),
    .ret (.some (.var "y")) ]
  let postDecF : CFunc := { name := "f", ret := .int, params := [], body := postDecBody }
  let postDecProg : CProgram := { file := "t.c", functions := [postDecF] }
  let postDecElab := elabProg postDecProg
  if progHasExpr (fun | .incdec _ _ _ => true | _ => false) postDecElab then
    throw (IO.userError "elab post-dec expr: incdec found after elaboration")
  if !progHasStmt (fun | .decl n _ (.some _) => n.startsWith "__ct" | _ => false) postDecElab then
    throw (IO.userError "elab post-dec expr: no __ct temp decl found")
  IO.println "elab post-dec expr: no incdec, temp decl present ok"

  -- corpus: pow2sum uses n-- (statement-position post-decrement); none should remain after elab
  let pow2sumProg ← parseGolden "pow2sum"
  let pow2sumElab := elabProg pow2sumProg
  if progHasExpr (fun | .incdec _ _ _ => true | _ => false) pow2sumElab then
    throw (IO.userError "elab pow2sum: incdec found after elaboration")
  IO.println "elab pow2sum: no incdec ok"

  -- elab: while with side-effecting condition (i++ < n) is restructured
  -- expected form: while(1) { condPre; if cond' then () else break }
  let whlSEBody : List CStmt := [
    .decl "i" .int (.some (.intlit 0)),
    .decl "n" .int (.some (.intlit 5)),
    .whl (.binop "<" (.incdec "++" "post" (.var "i")) (.var "n")) [],
    .ret (.some (.var "i")) ]
  let whlSEF : CFunc := { name := "f", ret := .int, params := [], body := whlSEBody }
  let whlSEProg : CProgram := { file := "t.c", functions := [whlSEF] }
  let whlSEElab := elabProg whlSEProg
  if progHasExpr (fun | .incdec _ _ _ => true | _ => false) whlSEElab then
    throw (IO.userError "elab whl side-eff: incdec found after elaboration")
  if !progHasStmt (fun | .brk => true | _ => false) whlSEElab then
    throw (IO.userError "elab whl side-eff: no brk found in restructured loop")
  IO.println "elab whl side-eff cond: no incdec, brk present ok"

  -- elab: if with side-effecting condition (x++ > 0) elaborates condPre before ite
  let ifSEBody : List CStmt := [
    .decl "x" .int (.some (.intlit 5)),
    .ite (.binop ">" (.incdec "++" "post" (.var "x")) (.intlit 0))
         [.ret (.some (.intlit 1))]
         (.some [.ret (.some (.intlit 0))]),
    .ret (.some (.intlit 0)) ]
  let ifSEF : CFunc := { name := "f", ret := .int, params := [], body := ifSEBody }
  let ifSEProg : CProgram := { file := "t.c", functions := [ifSEF] }
  let ifSEElab := elabProg ifSEProg
  if progHasExpr (fun | .incdec _ _ _ => true | _ => false) ifSEElab then
    throw (IO.userError "elab if side-eff: incdec found after elaboration")
  IO.println "elab if side-eff cond: no incdec ok"

  -- elab: pure while condition is preserved exactly (no spurious restructuring)
  let pureWBody : List CStmt := [
    .decl "x" .int (.some (.intlit 0)),
    .whl (.binop "<" (.var "x") (.intlit 5))
         [.assign "=" (.var "x") (.binop "+" (.var "x") (.intlit 1))],
    .ret (.some (.var "x")) ]
  let pureWF : CFunc := { name := "f", ret := .int, params := [], body := pureWBody }
  let pureWProg : CProgram := { file := "t.c", functions := [pureWF] }
  let pureWElab := elabProg pureWProg
  if !progHasStmt (fun | .whl (.binop "<" (.var "x") (.intlit 5)) _ => true | _ => false) pureWElab then
    throw (IO.userError "elab pure whl: pure condition was not preserved")
  if progHasStmt (fun | .whl (.intlit 1) _ => true | _ => false) pureWElab then
    throw (IO.userError "elab pure whl: pure condition was spuriously restructured")
  IO.println "elab pure whl: pure condition unchanged ok"

  -- ternary structure: y = (a < b ? a : b) lowers to decl+ite with both arms assigning temp
  let ternCond : CExpr := .binop "<" (.var "a") (.var "b")
  let ternBodySrc : List CStmt := [.assign "=" (.var "y") (.ternary ternCond (.var "a") (.var "b"))]
  let ternFuncSrc : CFunc := { name := "f", ret := .int, params := [], body := ternBodySrc }
  let ternProgSrc : CProgram := { file := "t.c", functions := [ternFuncSrc] }
  let ternElab := elabProg ternProgSrc
  if progHasExpr (fun | .ternary _ _ _ => true | _ => false) ternElab then
    throw (IO.userError "elab ternary structure: ternary found after elaboration")
  let ternElabBody := (ternElab.functions.head?.map (·.body)).getD []
  match ternElabBody with
  | [CStmt.decl r .int .none, CStmt.ite _ thn (.some els), CStmt.assign "=" (CExpr.var "y") (CExpr.var rRef)] =>
    if rRef != r then
      throw (IO.userError "elab ternary structure: final assign does not use temp")
    if !thn.any (fun | .assign "=" (.var n) _ => n == r | _ => false) then
      throw (IO.userError "elab ternary structure: then-arm does not assign temp")
    if !els.any (fun | .assign "=" (.var n) _ => n == r | _ => false) then
      throw (IO.userError "elab ternary structure: else-arm does not assign temp")
  | _ => throw (IO.userError s!"elab ternary structure: unexpected body {repr ternElabBody}")
  IO.println "elab ternary structure: decl+ite with both arms assigning temp ok"

  -- ternary short-circuit: y = (c ? x++ : z++) must not run both increments
  -- x++ prelude must be inside the then-arm; z++ prelude must be inside the else-arm
  let xInc : CExpr := .incdec "++" "post" (.var "x")
  let zInc : CExpr := .incdec "++" "post" (.var "z")
  let scBodySrc : List CStmt := [.assign "=" (.var "y") (.ternary (.var "c") xInc zInc)]
  let scFuncSrc : CFunc := { name := "f", ret := .int, params := [], body := scBodySrc }
  let scProgSrc : CProgram := { file := "t.c", functions := [scFuncSrc] }
  let scElab := elabProg scProgSrc
  if progHasExpr (fun | .ternary _ _ _ => true | _ => false) scElab then
    throw (IO.userError "elab ternary sc: ternary found after elaboration")
  let scElabBody := (scElab.functions.head?.map (·.body)).getD []
  match scElabBody with
  | [CStmt.decl _ .int .none, CStmt.ite _ thn (.some els), CStmt.assign "=" (CExpr.var "y") _] =>
    if !thn.any (fun | .assign "=" (.var "x") _ => true | _ => false) then
      throw (IO.userError "elab ternary sc: x increment not in then-arm")
    if thn.any (fun | .assign "=" (.var "z") _ => true | _ => false) then
      throw (IO.userError "elab ternary sc: z increment leaked into then-arm")
    if !els.any (fun | .assign "=" (.var "z") _ => true | _ => false) then
      throw (IO.userError "elab ternary sc: z increment not in else-arm")
    if els.any (fun | .assign "=" (.var "x") _ => true | _ => false) then
      throw (IO.userError "elab ternary sc: x increment leaked into else-arm")
  | _ => throw (IO.userError s!"elab ternary sc: unexpected body {repr scElabBody}")
  IO.println "elab ternary sc: branch preludes inside arms only ok"

  -- comma: y = (a, b) lowers to no comma; y assigned from b
  let commaBodySrc : List CStmt := [.assign "=" (.var "y") (.comma (.var "a") (.var "b"))]
  let commaFuncSrc : CFunc := { name := "f", ret := .int, params := [], body := commaBodySrc }
  let commaProgSrc : CProgram := { file := "t.c", functions := [commaFuncSrc] }
  let commaElab := elabProg commaProgSrc
  if progHasExpr (fun | .comma _ _ => true | _ => false) commaElab then
    throw (IO.userError "elab comma: comma found after elaboration")
  let commaElabBody := (commaElab.functions.head?.map (·.body)).getD []
  match commaElabBody with
  | [CStmt.assign "=" (CExpr.var "y") (CExpr.var "b")] => pure ()
  | _ => throw (IO.userError s!"elab comma: unexpected body {repr commaElabBody}")
  IO.println "elab comma: no comma, y assigned from b ok"

  -- comma ordering: y = (x++, x) - x increment must precede y assignment
  let commaOrdExpr : CExpr := .comma (.incdec "++" "post" (.var "x")) (.var "x")
  let commaOrdBodySrc : List CStmt := [.assign "=" (.var "y") commaOrdExpr]
  let commaOrdFuncSrc : CFunc := { name := "f", ret := .int, params := [], body := commaOrdBodySrc }
  let commaOrdProgSrc : CProgram := { file := "t.c", functions := [commaOrdFuncSrc] }
  let commaOrdElab := elabProg commaOrdProgSrc
  let commaOrdBody := (commaOrdElab.functions.head?.map (·.body)).getD []
  match commaOrdBody with
  | [_, CStmt.assign "=" (CExpr.var "x") _, CStmt.assign "=" (CExpr.var "y") _] => pure ()
  | _ => throw (IO.userError s!"elab comma ordering: unexpected body {repr commaOrdBody}")
  IO.println "elab comma ordering: x increment precedes y assignment ok"

  -- corpus: min3 uses nested ternary, comma, and expression-position assign; all eliminated after elab
  let min3Src ← parseGolden "min3"
  let min3ElabProg := elabProg min3Src
  if progHasExpr (fun | .ternary _ _ _ => true | _ => false) min3ElabProg then
    throw (IO.userError "elab min3: ternary found after elaboration")
  if progHasExpr (fun | .comma _ _ => true | _ => false) min3ElabProg then
    throw (IO.userError "elab min3: comma found after elaboration")
  if progHasExpr (fun | .assign _ _ _ => true | _ => false) min3ElabProg then
    throw (IO.userError "elab min3: CExpr.assign found after elaboration")
  if !coreNF min3ElabProg then
    throw (IO.userError "elab min3: not in coreNF after elaboration")
  IO.println "elab min3: no ternary, no comma, no CExpr.assign; coreNF ok"

  -- switch: break-terminated single-value cases lower to no switch, no brk
  let swBreakBody : List CStmt := [
    .decl "y" .int .none,
    .switch (.var "x") [
      .mk (.explicit [1]) [.assign "=" (.var "y") (.intlit 10), .brk],
      .mk (.explicit [2]) [.assign "=" (.var "y") (.intlit 20), .brk],
      .mk .dflt           [.assign "=" (.var "y") (.intlit 0),  .brk]
    ],
    .ret (.some (.var "y")) ]
  let swBreakF : CFunc := { name := "f", ret := .int, params := [⟨"x", .int⟩], body := swBreakBody }
  let swBreakProg : CProgram := { file := "t.c", functions := [swBreakF] }
  let swBreakElab := elabProg swBreakProg
  if progHasStmt (fun | .switch _ _ => true | _ => false) swBreakElab then
    throw (IO.userError "elab switch break: switch found after elaboration")
  if progHasStmt (fun | .brk => true | _ => false) swBreakElab then
    throw (IO.userError "elab switch break: brk found after elaboration")
  IO.println "elab switch break-terminated: no switch, no brk ok"

  -- switch: multi-value case [1,2,3] produces || chain in the if condition
  let swMultiBody : List CStmt := [
    .decl "y" .int .none,
    .switch (.var "x") [
      .mk (.explicit [1, 2, 3]) [.assign "=" (.var "y") (.intlit 1), .brk],
      .mk .dflt                 [.assign "=" (.var "y") (.intlit 0), .brk]
    ],
    .ret (.some (.var "y")) ]
  let swMultiF : CFunc := { name := "f", ret := .int, params := [⟨"x", .int⟩], body := swMultiBody }
  let swMultiProg : CProgram := { file := "t.c", functions := [swMultiF] }
  let swMultiElab := elabProg swMultiProg
  if progHasStmt (fun | .switch _ _ => true | _ => false) swMultiElab then
    throw (IO.userError "elab switch multi: switch found after elaboration")
  if !progHasExpr (fun | .binop "||" _ _ => true | _ => false) swMultiElab then
    throw (IO.userError "elab switch multi: no || in elaborated program")
  IO.println "elab switch multi-value: no switch, || chain present ok"

  -- switch: fall-through (no trailing brk in first case) rejected by elabCheck
  let swFallBody : List CStmt := [
    .switch (.var "x") [
      .mk (.explicit [1]) [.assign "=" (.var "y") (.intlit 10)],
      .mk (.explicit [2]) [.assign "=" (.var "y") (.intlit 20), .brk]
    ] ]
  let swFallF : CFunc := { name := "f", ret := .int, params := [⟨"x", .int⟩, ⟨"y", .int⟩], body := swFallBody }
  let swFallProg : CProgram := { file := "t.c", functions := [swFallF] }
  match elabCheck swFallProg with
  | .error _ => IO.println "elab switch fall-through: elabCheck rejects ok"
  | .ok _    => throw (IO.userError "elab switch fall-through: elabCheck should have rejected")

  -- switch: nested free break (brk inside inner ite, targets switch) rejected by elabCheck
  let swNestBody : List CStmt := [
    .switch (.var "x") [
      .mk (.explicit [1]) [
        .ite (.binop ">" (.var "x") (.intlit 0)) [.brk] .none,
        .assign "=" (.var "y") (.intlit 10),
        .brk
      ]
    ] ]
  let swNestF : CFunc := { name := "f", ret := .int, params := [⟨"x", .int⟩, ⟨"y", .int⟩], body := swNestBody }
  let swNestProg : CProgram := { file := "t.c", functions := [swNestF] }
  match elabCheck swNestProg with
  | .error _ => IO.println "elab switch nested-break: elabCheck rejects ok"
  | .ok _    => throw (IO.userError "elab switch nested-break: elabCheck should have rejected")

  -- corpus: weekday switch lowers fully; no switch or brk after elaboration
  let weekdaySrc ← parseGolden "weekday"
  let weekdayElab := elabProg weekdaySrc
  if progHasStmt (fun | .switch _ _ => true | _ => false) weekdayElab then
    throw (IO.userError "elab weekday: switch found after elaboration")
  if progHasStmt (fun | .brk => true | _ => false) weekdayElab then
    throw (IO.userError "elab weekday: brk found after elaboration")
  IO.println "elab weekday: no switch, no brk ok"

  -- expr-assign: y = (x = 5) lowers to [x = 5; y = x]; residual is lvalue x, not rhs 5
  let ea1Body : List CStmt := [.assign "=" (.var "y") (.assign "=" (.var "x") (.intlit 5))]
  let ea1F : CFunc := { name := "f", ret := .int, params := [⟨"x", .int⟩, ⟨"y", .int⟩], body := ea1Body }
  let ea1Prog : CProgram := { file := "t.c", functions := [ea1F] }
  let ea1Elab := elabProg ea1Prog
  if progHasExpr (fun | .assign _ _ _ => true | _ => false) ea1Elab then
    throw (IO.userError "elab expr-assign simple: CExpr.assign found after elaboration")
  let ea1Body' := (ea1Elab.functions.head?.map (·.body)).getD []
  match ea1Body' with
  | [CStmt.assign "=" (CExpr.var "x") (CExpr.intlit 5),
     CStmt.assign "=" (CExpr.var "y") (CExpr.var "x")] =>
    IO.println "elab expr-assign simple: x=5 then y=x ok"
  | _ => throw (IO.userError s!"elab expr-assign simple: unexpected body {repr ea1Body'}")

  -- expr-assign: y = (x = g()) — g() lifted to __ctN; x from temp; y from lvalue x
  let ea2Body : List CStmt := [.assign "=" (.var "y") (.assign "=" (.var "x") (.call "g" []))]
  let ea2F : CFunc := { name := "h", ret := .int, params := [⟨"x", .int⟩, ⟨"y", .int⟩], body := ea2Body }
  let ea2Prog : CProgram := { file := "t.c", functions := [ea2F] }
  let ea2Elab := elabProg ea2Prog
  if progHasExpr (fun | .assign _ _ _ => true | _ => false) ea2Elab then
    throw (IO.userError "elab expr-assign call: CExpr.assign found after elaboration")
  let ea2Body' := (ea2Elab.functions.head?.map (·.body)).getD []
  match ea2Body' with
  | [CStmt.decl _ .int (.some (CExpr.call "g" [])),
     CStmt.assign "=" (CExpr.var "x") _,
     CStmt.assign "=" (CExpr.var "y") (CExpr.var "x")] =>
    IO.println "elab expr-assign call: g() lifted to temp, x from temp, y from lvalue x ok"
  | _ => throw (IO.userError s!"elab expr-assign call: unexpected body {repr ea2Body'}")

  -- expr-assign compound: y = (x += 2) lowers to [x = x+2; y = x]
  let ea3Body : List CStmt := [.assign "=" (.var "y") (.assign "+=" (.var "x") (.intlit 2))]
  let ea3F : CFunc := { name := "f", ret := .int, params := [⟨"x", .int⟩, ⟨"y", .int⟩], body := ea3Body }
  let ea3Prog : CProgram := { file := "t.c", functions := [ea3F] }
  let ea3Elab := elabProg ea3Prog
  if progHasExpr (fun | .assign _ _ _ => true | _ => false) ea3Elab then
    throw (IO.userError "elab expr-assign compound: CExpr.assign found after elaboration")
  let ea3Body' := (ea3Elab.functions.head?.map (·.body)).getD []
  match ea3Body' with
  | [CStmt.assign "=" (CExpr.var "x") (CExpr.binop "+" (CExpr.var "x") (CExpr.intlit 2)),
     CStmt.assign "=" (CExpr.var "y") (CExpr.var "x")] =>
    IO.println "elab expr-assign compound: x=x+2 then y=x ok"
  | _ => throw (IO.userError s!"elab expr-assign compound: unexpected body {repr ea3Body'}")

  -- gate: all eleven corpus programs must be in coreNF and pass elabCheck after elaboration
  for name in names do
    let src ← parseGolden name
    let elaborated := elabProg src
    if !coreNF elaborated then
      let hasAssign  := progHasExpr (fun | .assign _ _ _ => true | _ => false) elaborated
      let hasIncdec  := progHasExpr (fun | .incdec _ _ _ => true | _ => false) elaborated
      let hasTernary := progHasExpr (fun | .ternary _ _ _ => true | _ => false) elaborated
      let hasComma   := progHasExpr (fun | .comma _ _ => true | _ => false) elaborated
      let hasFor_    := progHasStmt (fun | .for_ _ _ _ _ => true | _ => false) elaborated
      let hasDow     := progHasStmt (fun | .dowhile _ _ => true | _ => false) elaborated
      let hasSw      := progHasStmt (fun | .switch _ _ => true | _ => false) elaborated
      throw (IO.userError s!"coreNF gate: {name} not core: assign={hasAssign} incdec={hasIncdec} ternary={hasTernary} comma={hasComma} for={hasFor_} dowhile={hasDow} switch={hasSw}")
    match elabCheck src with
    | .error e => throw (IO.userError s!"elabCheck gate: {name}: {e}")
    | .ok _    => pure ()
    IO.println s!"coreNF gate: {name}: elaborated coreNF=true ok"
  IO.println "coreNF gate: all eleven programs in core form, elabCheck ok"

  -- ── Guarantee 1: call lifting ─────────────────────────────────────────

  -- call lift nested: y = f(x)+1 → decl __ctN = f(x); y = __ctN + 1
  let clProg1 : CProgram := {
    file := "t.c", functions := [
      { name := "f", ret := .int, params := [⟨"a", .int⟩],
        body := [.ret (.some (.var "a"))] },
      { name := "g", ret := .int, params := [⟨"x", .int⟩, ⟨"y", .int⟩],
        body := [.assign "=" (.var "y") (.binop "+" (.call "f" [.var "x"]) (.intlit 1)),
                 .ret (.some (.var "y"))] }] }
  let clElab1 := elabProg clProg1
  let clGBody1 := ((clElab1.functions.find? (·.name == "g")).map (·.body)).getD []
  match clGBody1 with
  | [CStmt.decl t .int (.some (CExpr.call "f" [CExpr.var "x"])),
     CStmt.assign "=" (CExpr.var "y") (CExpr.binop "+" (CExpr.var t') (CExpr.intlit 1)),
     CStmt.ret _] =>
    if t != t' then
      throw (IO.userError s!"elab call lift nested: temp mismatch: decl {t} but binop uses {t'}")
    IO.println "elab call lift nested: y=f(x)+1 → decl __ctN=f(x); y=__ctN+1 ok"
  | _ => throw (IO.userError s!"elab call lift nested: unexpected body {repr clGBody1}")

  -- call-in-arg: y = f(g(x)) — inner g(x) lifted to temp; outer f stays in call-position
  let clProg2 : CProgram := {
    file := "t.c", functions := [
      { name := "g2", ret := .int, params := [⟨"a", .int⟩],
        body := [.ret (.some (.var "a"))] },
      { name := "f2", ret := .int, params := [⟨"a", .int⟩],
        body := [.ret (.some (.var "a"))] },
      { name := "h2", ret := .int, params := [⟨"x", .int⟩, ⟨"y", .int⟩],
        body := [.assign "=" (.var "y") (.call "f2" [.call "g2" [.var "x"]]),
                 .ret (.some (.var "y"))] }] }
  let clElab2 := elabProg clProg2
  let clHBody2 := ((clElab2.functions.find? (·.name == "h2")).map (·.body)).getD []
  match clHBody2 with
  | [CStmt.decl t .int (.some (CExpr.call "g2" [CExpr.var "x"])),
     CStmt.assign "=" (CExpr.var "y") (CExpr.call "f2" [CExpr.var t']),
     CStmt.ret _] =>
    if t != t' then
      throw (IO.userError s!"elab call-in-arg: temp mismatch: decl {t} but call-arg uses {t'}")
    IO.println "elab call-in-arg: y=f(g(x)) → decl __ctN=g(x); y=f(__ctN) ok"
  | _ => throw (IO.userError s!"elab call-in-arg: unexpected body {repr clHBody2}")

  -- call-position preserved: p = twice(p) stays unchanged in elaborated pow2sum
  let pow2SrcCP ← parseGolden "pow2sum"
  let pow2ElabCP := elabProg pow2SrcCP
  if !progHasStmt (fun | .assign "=" _ (CExpr.call "twice" _) => true | _ => false) pow2ElabCP then
    throw (IO.userError "elab call-pos preserved: p=twice(p) not found after elaboration")
  if progHasStmt (fun | .decl _ .int (.some (.call "twice" _)) => true | _ => false) pow2ElabCP then
    throw (IO.userError "elab call-pos preserved: unexpected temp decl introduced for twice()")
  IO.println "elab call-pos preserved: p=twice(p) unchanged in call-position ok"

  -- call in return: return f(x) lifts call to temp then returns temp
  let retCallProg : CProgram := {
    file := "t.c", functions := [
      { name := "fRet", ret := .int, params := [⟨"a", .int⟩],
        body := [.ret (.some (.var "a"))] },
      { name := "gRet", ret := .int, params := [⟨"x", .int⟩],
        body := [.ret (.some (.call "fRet" [.var "x"]))] }] }
  let retCallElab := elabProg retCallProg
  let retCallGBody := ((retCallElab.functions.find? (·.name == "gRet")).map (·.body)).getD []
  match retCallGBody with
  | [CStmt.decl t .int (.some (CExpr.call "fRet" [CExpr.var "x"])),
     CStmt.ret (.some (CExpr.var t'))] =>
    if t != t' then
      throw (IO.userError s!"elab call ret: temp mismatch: decl {t} but ret uses {t'}")
    IO.println "elab call ret: return f(x) → decl __ctN=f(x); return __ctN ok"
  | _ => throw (IO.userError s!"elab call ret: unexpected body {repr retCallGBody}")

  -- ── Guarantee 2: coreNF matches semantics contract ────────────────────

  -- coreNF: call nested in binop is NOT core; same program after elaboration IS core
  let coreNFTestProg : CProgram := {
    file := "t.c", functions := [
      { name := "fCNF", ret := .int, params := [⟨"a", .int⟩],
        body := [.ret (.some (.var "a"))] },
      { name := "gCNF", ret := .int, params := [⟨"x", .int⟩, ⟨"y", .int⟩],
        body := [.assign "=" (.var "y") (.binop "+" (.call "fCNF" [.var "x"]) (.intlit 1)),
                 .ret (.some (.var "y"))] }] }
  if coreNF coreNFTestProg then
    throw (IO.userError "coreNF pre-elab: expected non-core (call nested in binop)")
  if !coreNF (elabProg coreNFTestProg) then
    throw (IO.userError "coreNF post-elab: expected core after elaboration")
  IO.println "coreNF: call-in-binop not core before elab; core after elab ok"

  -- validate elab: all eleven elaborated programs pass well-formedness check
  for name in names do
    let src ← parseGolden name
    let elaborated := elabProg src
    match validate elaborated with
    | .ok _  => IO.println s!"validate elab {name}: ok"
    | .error e => throw (IO.userError s!"validate elab {name}: {repr e}")
  IO.println "validate elab: all eleven elaborated programs well-formed ok"

  -- ── Guarantee 3: no shadowing ─────────────────────────────────────────

  -- redeclaration: two declarations of x in the same function body
  let redecl1Prog : CProgram := {
    file := "t.c", functions := [{
      name := "f", ret := .int, params := [],
      body := [.decl "x" .int .none, .decl "x" .int .none, .ret (.some (.intlit 0))] }] }
  match validate redecl1Prog with
  | .error (.Redeclaration "x" "f") => IO.println "neg redeclaration body: ok"
  | .ok _    => throw (IO.userError "neg redeclaration body: expected Redeclaration, got ok")
  | .error e => throw (IO.userError s!"neg redeclaration body: wrong error: {repr e}")

  -- redeclaration: parameter x redeclared in the body
  let redecl2Prog : CProgram := {
    file := "t.c", functions := [{
      name := "f", ret := .int, params := [⟨"x", .int⟩],
      body := [.decl "x" .int .none, .ret (.some (.var "x"))] }] }
  match validate redecl2Prog with
  | .error (.Redeclaration "x" "f") => IO.println "neg redeclaration param: ok"
  | .ok _    => throw (IO.userError "neg redeclaration param: expected Redeclaration, got ok")
  | .error e => throw (IO.userError s!"neg redeclaration param: wrong error: {repr e}")

  IO.println "all tests passed"
