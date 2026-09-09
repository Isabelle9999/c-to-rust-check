import CSemantics.FromJson

private def ofExcept {α : Type} : Except String α → IO α
  | .ok v    => pure v
  | .error s => throw (IO.userError s)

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
  for name in names do
    let text ← IO.FS.readFile s!"tests/golden/{name}.json"
    let j    ← ofExcept (Lean.Json.parse text)
    let v0 : CProgram ← ofExcept (Lean.fromJson? j)
    -- structural round-trip: deserialize(serialize(v0)) == v0 via derived BEq
    let v1 : CProgram ← ofExcept (Lean.fromJson? (Lean.toJson v0))
    if !(v0 == v1) then
      IO.eprintln s!"{name}: structural round-trip FAILED"
      IO.Process.exit 1
    IO.println s!"{name}: round-trip ok"
  -- targeted field-survival checks for three goldens
  let parseGolden (name : String) : IO CProgram := do
    let text ← IO.FS.readFile s!"tests/golden/{name}.json"
    ofExcept (Lean.Json.parse text >>= Lean.fromJson?)
  checkWeekday  (← parseGolden "weekday")
  IO.println "weekday: field checks ok"
  checkMin3     (← parseGolden "min3")
  IO.println "min3: field checks ok"
  checkPow2sum  (← parseGolden "pow2sum")
  IO.println "pow2sum: field checks ok"
  IO.println "all 11 goldens passed"
