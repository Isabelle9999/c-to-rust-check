import CSemantics.FromJson
import CSemantics.Validate
import CSemantics.Elab
import CSemantics.Eval
import CSemantics.Step
import CSemantics.Run
import CSemantics.Render
import CSemantics.LitType
import CSemantics.Types
import CPrograms

private def ofExcept {α : Type} : Except String α → IO α
  | .ok v    => pure v
  | .error s => throw (IO.userError s)

private def parseGolden (name : String) : IO CProgram := do
  let text ← IO.FS.readFile s!"tests/golden/{name}.json"
  ofExcept (Lean.Json.parse text >>= Lean.fromJson?)

-- corpus program names, sorted
private def corpusNames : IO (List String) := do
  let entries ← System.FilePath.readDir "bench/corpus"
  let mut names : List String := []
  for e in entries do
    if ← System.FilePath.pathExists (e.path / "prog.c") then
      names := names ++ [e.fileName]
  pure names.mergeSort

-- program-level corpus program names, sorted: the directories holding main.c
private def programNames : IO (List String) := do
  let entries ← System.FilePath.readDir "bench/corpus"
  let mut names : List String := []
  for e in entries do
    if ← System.FilePath.pathExists (e.path / "main.c") then
      names := names ++ [e.fileName]
  pure names.mergeSort

-- Parse a decimal integer string (positive or negative)
private def parseDecIntLocal (s : String) : Option Int :=
  if s.startsWith "-" then
    (s.drop 1).toNat?.map (fun n => -(n : Int))
  else
    s.toNat?.map (fun n => (n : Int))

-- Parse whitespace-separated tokens into Args per parameter list.
-- a pointer-to-integer param takes an array: <L> then L element tokens; the
-- immediately following scalar param (the length) is bound to L without
-- consuming another token.
private def parseArgsLocal (params : List Param) (tokens : List String)
    : Option (List Arg) :=
  go params tokens
where
  go : List Param → List String → Option (List Arg)
  | [],     []       => some []
  | [],     _ :: _   => none
  | _ :: _, []       => none
  | { ty := .ptr (.scalar it _) _, .. } :: lenP :: restP, tok :: restToks => do
      let L ← parseDecIntLocal tok
      if L < 0 then none
      else
        let n := L.toNat
        if restToks.length < n then none
        else
          let elemToks := restToks.take n
          let restToks' := restToks.drop n
          let vs ← elemToks.mapM (fun t => do
            let i ← parseDecIntLocal t; some (mkVal it i))
          let arrArg : Arg := .array vs.toArray
          let lenArg : Arg := .scalar (← match lenP.ty with
            | .scalar it _ => some (mkVal it L)
            | _            => none)
          let rest ← go restP restToks'
          some (arrArg :: lenArg :: rest)
  | p :: restP, tok :: restToks => do
      let i ← parseDecIntLocal tok
      let v ← match p.ty with
        | .scalar it _ => some (mkVal it i)
        | _            => none
      let rest ← go restP restToks
      some (.scalar v :: rest)

-- args from the first baseline input
private def firstBaselineArgs (name : String) (params : List Param) : IO (List Arg) := do
  let baseline ← IO.FS.readFile s!"bench/baseline/{name}.txt"
  let dataLines := (baseline.splitOn "\n").filter (fun l => !l.isEmpty && !l.startsWith "#")
  let line ← match dataLines.head? with
    | some l => pure l
    | none   => throw (IO.userError s!"{name}: no baseline input")
  let inputStr := (line.splitOn "\t").head?.getD ""
  let tokens := (inputStr.split Char.isWhitespace).toList.map (·.toString) |>.filter (!·.isEmpty)
  match parseArgsLocal params tokens with
  | some args => pure args
  | none      => throw (IO.userError s!"{name}: cannot parse baseline input {inputStr}")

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
  | .codeLoc _ s    => anyExprInStmt pred s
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
    | .codeLoc _ s    => anyInStmt pred s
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
  | .codeLoc _ s     => switchCasesInStmt s
  | _                => []

-- strip codeLoc nodes and CFunc.loc from an entire program (for round-trip comparison)
-- toJson strips both: toJsonCStmt drops codeLoc wrappers; toJsonCFunc omits the loc field
private def stripLocsProgram (p : CProgram) : CProgram :=
  { p with
    functions := p.functions.map (fun f =>
      { f with body := f.body.map stripLocs, loc := .none })
    asserts := p.asserts.map (fun (e, _) => (e, .none))
    statics := p.statics.map ({ · with loc := .none }) }

-- compare RunResult outcomes ignoring the optional location field
private def runResultEqIgnoreLoc : RunResult → RunResult → Bool
  | .done v1,       .done v2       => v1 == v2
  | .trapped t1 _,  .trapped t2 _  => t1 == t2
  | .outOfFuel _,   .outOfFuel _   => true
  | .outOfMemory _, .outOfMemory _ => true
  | .exited s1,     .exited s2     => s1 == s2
  | .stuck c1,      .stuck c2      => c1 == c2
  | _,              _              => false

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

-- LCG step: Knuth 64-bit multiplicative
private def lcgStep (s : UInt64) : UInt64 :=
  s * 6364136223846793005 + 1442695040888963407

-- shorthand Value constructors (used throughout tests)
private def vi32 (n : Int) : Value := mkVal ⟨true, .int_⟩ n
private def vi64 (n : Int) : Value := mkVal ⟨true, .long_⟩ n
private def vu32 (n : Int) : Value := mkVal ⟨false, .int_⟩ n
private def vi8  (n : Int) : Value := mkVal ⟨true, .char_⟩ n

-- additional Value constructors for the full 12-type integer matrix
private def vbool   (n : Int) : Value := mkVal ⟨false, .bool_⟩ n
private def vuchar  (n : Int) : Value := mkVal ⟨false, .char_⟩ n
private def vushort (n : Int) : Value := mkVal ⟨false, .short_⟩ n
private def vu64    (n : Int) : Value := mkVal ⟨false, .long_⟩ n
private def vllong  (n : Int) : Value := mkVal ⟨true,  .longLong_⟩ n
private def vullong (n : Int) : Value := mkVal ⟨false, .longLong_⟩ n

-- C type name for an IntType (matches C11 spelling)
private def cTypeName (ty : IntType) : String :=
  match ty.signed, ty.rank with
  | false, .bool_      => "_Bool"
  | true,  .bool_      => "_Bool"
  | true,  .plainChar_ => "char"
  | false, .plainChar_ => "char"
  | true,  .char_      => "signed char"
  | false, .char_      => "unsigned char"
  | true,  .short_    => "short"
  | false, .short_    => "unsigned short"
  | true,  .int_      => "int"
  | false, .int_      => "unsigned int"
  | true,  .long_     => "long"
  | false, .long_     => "unsigned long"
  | true,  .longLong_ => "long long"
  | false, .longLong_ => "unsigned long long"

-- printf format for a Value result type
private def fmtFor (ty : IntType) : String :=
  match ty.signed, ty.rank with
  | false, .long_     => "%lu"
  | false, .longLong_ => "%llu"
  | true,  .long_     => "%ld"
  | true,  .longLong_ => "%lld"
  | false, _          => "%u"
  | true,  _          => "%d"

-- C literal for a concrete integer value of the given IntType
private def cLiteralFor (ty : IntType) (v : Int) : String :=
  match ty.signed, ty.rank with
  | false, .bool_     => toString v
  | true,  .bool_     => toString v
  | true,  .plainChar_ => s!"(char)({v})"
  | false, .plainChar_ => s!"(char)({v})"
  | true,  .char_      => "(int8_t)(" ++ toString v ++ ")"
  | false, .char_      => s!"(unsigned char)({v})"
  | true,  .short_    => s!"(short)({v})"
  | false, .short_    => s!"(unsigned short)({v})"
  | true,  .int_      =>
    if v == -2147483648 then "(-2147483647-1)" else toString v
  | false, .int_      => toString v ++ "u"
  | true,  .long_     =>
    if v == -9223372036854775808 then "(long)(-9223372036854775807LL-1)"
    else s!"(long)({v}LL)"
  | false, .long_     => s!"(unsigned long)({v}ULL)"
  | true,  .longLong_ =>
    if v == -9223372036854775808 then "(-9223372036854775807LL-1)"
    else toString v ++ "LL"
  | false, .longLong_ => s!"({v}ULL)"

-- C expression string for a binary op on variables a and b, given the Lean common type ct.
-- Signed arithmetic uses an unsigned intermediate cast to get defined wrapping behaviour.
private def cExprForOp (op : String) (ct : IntType) : String :=
  let n  := cTypeName ct
  let cn := s!"({n})"
  let wu : String := if ct.signed then
    match ct.rank with
    | .int_ | .char_ | .plainChar_ | .short_ | .bool_ => "(unsigned int)"
    | .long_ | .longLong_               => "(unsigned long long)"
  else cn
  match op with
  | "+"  => s!"{cn}({wu}{cn}a + {wu}{cn}b)"
  | "-"  => s!"{cn}({wu}{cn}a - {wu}{cn}b)"
  | "*"  => s!"{cn}({wu}{cn}a * {wu}{cn}b)"
  | "/"  => s!"{cn}({cn}a / {cn}b)"
  | "%"  => s!"{cn}({cn}a % {cn}b)"
  | "<"  => s!"(int)({cn}a < {cn}b)"
  | "==" => s!"(int)({cn}a == {cn}b)"
  | "&"  => s!"{cn}({cn}a & {cn}b)"
  -- shifts: ct here is the promoted *left* operand's type (C11 6.5.7p3), not
  -- the usual-arithmetic-conversions common type the other ops above use.
  -- "<<": a is widened to unsigned first so the C reference is well-defined
  -- (6.5.7p4) for every nonnegative a, matching mkVal's wrap exactly; the
  -- caller excludes negative a, so no UB is left to rely on.
  -- ">>": arithmetic right-shift of a negative signed value is merely
  -- implementation-defined (not UB) and matches gcc/clang (docs/semantics.md
  -- §5), so no such cast is needed here.
  | "<<" => s!"{cn}({wu}{cn}a << b)"
  | ">>" => s!"{cn}({cn}a >> b)"
  | _    => "0"

-- Build C lines and expected-output list for a type-pair differential.
-- Returns (cLines, expList, trapCount).
private def buildPairTest
    (tyA tyB : IntType) (ops : List String)
    (boundsA boundsB : List Int)
    (rSeed : UInt64) (nRandom : Nat)
    : List String × List String × Nat := Id.run do
  let mut s : UInt64 := rSeed
  let mut rPairs : List (Int × Int) := []
  for _ in List.range nRandom do
    let s1 := lcgStep s
    let s2 := lcgStep s1
    rPairs := rPairs ++ [((mkVal tyA (Int.ofNat s1.toNat)).toIntVal,
                          (mkVal tyB (Int.ofNat s2.toNat)).toIntVal)]
    s := s2
  let allPairs := boundsA.flatMap (fun a => boundsB.map (a, ·)) ++ rPairs
  -- determine common result type by evaluating 0+0 (never traps)
  let ct : IntType :=
    let e0 : Env := { scalars := Std.HashMap.ofList [("a", .some (mkVal tyA 0)), ("b", .some (mkVal tyB 0))] }
    match evalExpr Mem.empty e0 (.binop "+" (.var "a") (.var "b")) with
    | .ok (.int ty _) => ty
    | _               => ⟨true, .int_⟩
  -- shifts (C11 6.5.7p3): result type is the promoted left operand's type,
  -- not conv's common type ct
  let sct : IntType := promoteType tyA
  let cta := cTypeName tyA
  let ctb := cTypeName tyB
  let mut cLines  : List String := []
  let mut expList : List String := []
  let mut trapCnt : Nat := 0
  for op in ops do
    for (a, b) in allPairs do
      -- 6.5.7p4: a negative left operand of << is undefined in ISO C; skip
      -- so the generated C reference never relies on that undefined result
      if op == "<<" && a < 0 then continue
      let env : Env := { scalars := Std.HashMap.ofList [("a", .some (mkVal tyA a)), ("b", .some (mkVal tyB b))] }
      match evalExpr Mem.empty env (.binop op (.var "a") (.var "b")) with
      | .error _ | .ok (.ptr _ _) | .ok (.indet _ _) | .ok (.agg _ _) | .ok (.flt _ _) => trapCnt := trapCnt + 1
      | .ok (.int ty n) =>
          let fmt  := fmtFor ty
          let rty  := if op == "<<" || op == ">>" then sct else ct
          let expr := cExprForOp op rty
          let la   := cLiteralFor tyA a
          let lb   := cLiteralFor tyB b
          expList := expList ++ [toString n]
          cLines  := cLines  ++
            ["  { " ++ cta ++ " a=(" ++ la ++ "); " ++ ctb ++ " b=(" ++ lb ++
             "); printf(\"" ++ fmt ++ "\\n\"," ++ expr ++ "); }"]
  return (cLines, expList, trapCnt)

-- Compile cLines as a C program and run it against both gcc and clang,
-- comparing output to expList.  Throws on any divergence or compiler error.
private def runCompilerPair (tag tmpFile : String)
    (cLines expList : List String) (trapCnt : Nat) : IO Unit := do
  let cSrc :=
    "#include <stdio.h>\n#include <stdint.h>\nint main(void) {\n" ++
    String.join (cLines.map (· ++ "\n")) ++
    "  return 0;\n}\n"
  let tmpDir := "/tmp/lean_arith_diff"
  let _ ← IO.Process.output { cmd := "mkdir", args := #["-p", tmpDir] }
  IO.FS.writeFile s!"{tmpDir}/{tmpFile}.c" cSrc
  -- lake's env resolves 'clang' to lean's bundled toolchain (no system headers); use absolute paths
  for (compilerPath, compilerName) in [("/usr/bin/gcc", "gcc"), ("/usr/bin/clang", "clang")] do
    if !(← System.FilePath.pathExists compilerPath) then
      throw (IO.userError s!"compiler not found: {compilerPath}")
    let binFile := s!"{tmpDir}/{tmpFile}_{compilerName}"
    let cc ← IO.Process.output {
      cmd  := compilerPath,
      args := #["-std=c11", "-Wall", "-Wextra", "-Werror", "-O0",
                "-o", binFile, s!"{tmpDir}/{tmpFile}.c"]
    }
    if cc.exitCode != 0 then
      throw (IO.userError s!"{tag}: {compilerName} compile failed:\n{cc.stderr}")
    let run ← IO.Process.output { cmd := binFile, args := #[] }
    if run.exitCode != 0 then
      throw (IO.userError s!"{tag}: {compilerName} run failed")
    let cOut := run.stdout.splitOn "\n" |>.filter (!·.isEmpty)
    if cOut.length != expList.length then
      throw (IO.userError
        s!"{tag}: {compilerName}: got {cOut.length} lines, expected {expList.length}")
    let mut failCnt : Nat := 0
    for (got, exp) in cOut.zip expList do
      if got != exp then
        failCnt := failCnt + 1
        IO.eprintln s!"{tag}: {compilerName}: expected {exp} got {got}"
    if failCnt > 0 then
      throw (IO.userError s!"{tag}: {compilerName}: {failCnt} failures")
  IO.println s!"{tag}: {expList.length} passed, 0 failed (skipped {trapCnt} traps) [gcc, clang]"

-- Compile cSrc with gcc (-Wall -Wextra -Werror -O0 plus gccExtraFlag, e.g.
-- "-Wno-error=bool-operation", to relax exactly the one warning the test's
-- own construct trips unconditionally) and with clang (the same flags,
-- unmodified — clang has no equivalent warning), run each binary on every
-- input in sequence (argv, one per line of stdout), and compare every line
-- against `runProgram vp fn [x] ...`. Shared by runBoolIncDecDiffTest and
-- runMixedSignTernaryDiffTest, which differ only in the program, its
-- source, the inputs, and which warning needs relaxing.
private def runProgramDiffTest (tag : String) (vp : ValidatedProgram) (fn : String)
    (cSrc : String) (inputs : List Int) (gccExtraFlag : String) : IO Unit := do
  let tmpDir := s!"/tmp/lean_{fn}_diff"
  let _ ← IO.Process.output { cmd := "mkdir", args := #["-p", tmpDir] }
  IO.FS.writeFile s!"{tmpDir}/t.c" cSrc
  let argStrs : Array String := (inputs.map toString).toArray
  let compilers : List (String × String × Array String) := [
    ("/usr/bin/gcc", "gcc", #["-std=c11", "-Wall", "-Wextra", "-Werror", gccExtraFlag, "-O0"]),
    ("/usr/bin/clang", "clang", #["-std=c11", "-Wall", "-Wextra", "-Werror", "-O0"]) ]
  for (compilerPath, compilerName, flags) in compilers do
    if !(← System.FilePath.pathExists compilerPath) then
      throw (IO.userError s!"{tag}: compiler not found: {compilerPath}")
    let binFile := s!"{tmpDir}/t_{compilerName}"
    let cc ← IO.Process.output { cmd := compilerPath, args := flags ++ #["-o", binFile, s!"{tmpDir}/t.c"] }
    if cc.exitCode != 0 then
      throw (IO.userError s!"{tag}: {compilerName} compile failed:\n{cc.stderr}")
    let run ← IO.Process.output { cmd := binFile, args := argStrs }
    if run.exitCode != 0 then
      throw (IO.userError s!"{tag}: {compilerName} run failed")
    let cOut := run.stdout.splitOn "\n" |>.filter (!·.isEmpty)
    if cOut.length != inputs.length then
      throw (IO.userError
        s!"{tag}: {compilerName}: got {cOut.length} lines, expected {inputs.length}")
    for (x, expStr) in inputs.zip cOut do
      match runProgram vp fn [.scalar (vi32 x)] 1000 with
      | .error e => throw (IO.userError s!"{tag}: x={x}: init error {repr e}")
      | .ok (.done (.some (.int _ v))) =>
          if toString v != expStr then
            throw (IO.userError s!"{tag}: x={x}: lean={v} {compilerName}={expStr}")
      | .ok other => throw (IO.userError s!"{tag}: x={x}: unexpected {repr other}")
  IO.println s!"{tag}: {inputs.length} inputs match gcc and clang"

-- _Bool ++/-- differential test: C11 6.3.1.2's compare-with-zero rule applies
-- to the write-back of ++/-- on a _Bool target, same as any other assignment
-- (CSemantics/Elab.lean's mkAssign). Built by hand rather than via
-- bench/corpus because gcc's -Wbool-operation -- which fires on any ++/--
-- applied to a _Bool lvalue, independent of value -- can't be suppressed
-- from the C source itself: frontend/c_to_json.py rejects any remaining
-- preprocessor directive, including #pragma, so no per-file escape exists.
-- gcc is compiled here with that one check downgraded to a non-fatal
-- warning (-Wno-error=bool-operation); every other warning still aborts the
-- build. clang has no such warning and compiles under the unmodified flags.
private def runBoolIncDecDiffTest : IO Unit := do
  let body : List CStmt := [
    .decl "b" (.scalar ⟨false, .bool_⟩ false) (.some (.var "x")),
    .exprstmt (.incdec "++" "post" (.var "b")),
    .decl "r1" (.scalar ⟨true, .int_⟩ false) (.some (.var "b")),
    .exprstmt (.incdec "--" "post" (.var "b")),
    .decl "r2" (.scalar ⟨true, .int_⟩ false) (.some (.var "b")),
    .ret (.some (.binop "+" (.binop "*" (.var "r1") (.intlit 10 .dec "")) (.var "r2"))) ]
  let f : CFunc := { name := "bool_incdec", ret := .scalar ⟨true, .int_⟩ false,
                      params := [⟨"x", .scalar ⟨true, .int_⟩ false⟩], body := body }
  let prog : CProgram := { file := "t.c", functions := [f] }
  let vp ← IO.ofExcept (fullPipeline prog |>.mapError (fun e => s!"bool incdec diff: {repr e}"))
  let cSrc :=
    "#include <stdio.h>\n" ++
    "int bool_incdec(int x) {\n" ++
    "    _Bool b = x;\n" ++
    "    b++;\n" ++
    "    int r1 = b;\n" ++
    "    b--;\n" ++
    "    int r2 = b;\n" ++
    "    return r1 * 10 + r2;\n" ++
    "}\n" ++
    "int main(int argc, char **argv) {\n" ++
    "    (void)argc;\n" ++
    "    for (int i = 1; i < argc; i++) {\n" ++
    "        int x = 0;\n" ++
    "        sscanf(argv[i], \"%d\", &x);\n" ++
    "        printf(\"%d\\n\", bool_incdec(x));\n" ++
    "    }\n" ++
    "    return 0;\n" ++
    "}\n"
  runProgramDiffTest "bool incdec diff" vp "bool_incdec" cSrc [0, 1, 2, 256, -1]
    "-Wno-error=bool-operation"

-- ?: mixing unsigned and a negative int differential test: C11 6.3.1.8's
-- usual arithmetic conversions give the ?: a common type of unsigned, and
-- the chosen (possibly negative) arm converts to it as part of producing
-- the ?:'s own value (CSemantics/Elab.lean's resultTy in the .ternary
-- case), not afterward. Built by hand rather than via bench/corpus because
-- gcc's -Wsign-compare (part of -Wextra) flags any ?: whose operands
-- differ in signedness, unconditionally — the same kind of unsuppressible,
-- value-independent warning runBoolIncDecDiffTest above works around for
-- -Wbool-operation, and for the same reason (no #pragma escape through
-- frontend/c_to_json.py). The ?: itself is compared, not stored into an
-- explicitly unsigned variable first: storing it would convert an
-- int-typed temporary's value back to the same unsigned value regardless
-- of what type the elaborator gave the temporary, making the test pass
-- whether or not the ?: is typed correctly. -2147482648 (not INT_MIN)
-- is the lowest input: x - 1000 at INT_MIN itself underflows int, which
-- C leaves undefined, so the compilers' answer there would not be a
-- reference.
private def runMixedSignTernaryDiffTest : IO Unit := do
  let body : List CStmt := [
    .decl "ua" (.scalar ⟨false, .int_⟩ false)
      (.some (.binop "+" (.cast (.scalar ⟨false, .int_⟩ false) (.var "x")) (.intlit 1000 .dec "u"))),
    .decl "negb" (.scalar ⟨true, .int_⟩ false) (.some (.binop "-" (.var "x") (.intlit 1000 .dec ""))),
    .ret (.some (.binop ">"
      (.ternary (.binop ">=" (.var "x") (.intlit 0 .dec "")) (.var "ua") (.var "negb"))
      (.intlit 0 .dec ""))) ]
  let f : CFunc := { name := "mixed_sign_ternary", ret := .scalar ⟨true, .int_⟩ false,
                      params := [⟨"x", .scalar ⟨true, .int_⟩ false⟩], body := body }
  let prog : CProgram := { file := "t.c", functions := [f] }
  let vp ← IO.ofExcept (fullPipeline prog |>.mapError (fun e => s!"mixed-sign ternary diff: {repr e}"))
  let cSrc :=
    "#include <stdio.h>\n" ++
    "int mixed_sign_ternary(int x) {\n" ++
    "    unsigned ua = (unsigned)x + 1000u;\n" ++
    "    int negb = x - 1000;\n" ++
    "    return ((x >= 0) ? ua : negb) > 0;\n" ++
    "}\n" ++
    "int main(int argc, char **argv) {\n" ++
    "    (void)argc;\n" ++
    "    for (int i = 1; i < argc; i++) {\n" ++
    "        int x = 0;\n" ++
    "        sscanf(argv[i], \"%d\", &x);\n" ++
    "        printf(\"%d\\n\", mixed_sign_ternary(x));\n" ++
    "    }\n" ++
    "    return 0;\n" ++
    "}\n"
  runProgramDiffTest "mixed-sign ternary diff" vp "mixed_sign_ternary" cSrc
    [-5, -1, 0, 1, 5, 2147483647, -2147482648] "-Wno-error=sign-compare"

-- render an Int as a C int32_t literal safe for INT_MIN
private def i32ToLit (v : Int) : String :=
  if v == -2147483648 then "(-2147483647-1)" else toString v

-- C expression string for binary op on two int32_t variables a and b
private def cExprI32 (op : String) : String :=
  match op with
  | "+" | "-" | "*" => s!"(int32_t)((uint32_t)a {op} (uint32_t)b)"
  | "/" | "%"       => s!"a {op} b"
  | "<" | "<=" | ">" | ">=" | "==" | "!=" => s!"(int32_t)(a {op} b)"
  | "&" | "|" | "^" => s!"a {op} b"
  | "<<"  => "(int32_t)((uint32_t)a << (unsigned int)b)"
  | ">>"  => "a >> b"
  | "&&" | "||" => s!"(int32_t)(a {op} b)"
  | _     => "0"

-- compare two Except Trap Value results
private def excEq (a b : Except Trap Value) : Bool :=
  match a, b with
  | .ok va,    .ok vb    => va == vb
  | .error ta, .error tb => ta == tb
  | _,         _         => false

-- unit tests: hand-written edge cases for evalExpr
-- an int array object "a" holding vs, in a block of its own
private def arrObj (vs : List Int) : Env × Mem := Id.run do
  let ty : CType := .array (.scalar ⟨true, .int_⟩ false) vs.length
  let some (m, b) := alloc Mem.empty (typeSize ty) 4 | return ({ scalars := ∅ }, Mem.empty)
  let p := objPtr m b
  let m := vs.zipIdx.foldl (fun m (v, i) =>
    (store m ⟨p.addr + 4 * i, p.prov⟩ (.int ⟨true, .int_⟩ v)).toOption.getD m) m
  return ({ scalars := ∅, objs := Std.HashMap.ofList [("a", (ty, b))] }, m)

private def runEvalUnitTests : IO Unit := do
  let emp : Env := { scalars := ∅ }
  let i32 := fun (n : Int) => @id CExpr (.intlit n .dec "")
  let check (desc : String) (e : CExpr) (expected : Except Trap Value) : IO Unit := do
    let got := evalExpr Mem.empty emp e
    if !excEq got expected then
      throw (IO.userError s!"eval unit: {desc}: expected {repr expected} got {repr got}")

  -- truncating division: -7/2 = -3, -7%2 = -1
  check "-7/2=-3"  (.binop "/" (i32 (-7)) (i32 2)) (.ok (vi32 (-3)))
  check "-7%2=-1"  (.binop "%" (i32 (-7)) (i32 2)) (.ok (vi32 (-1)))

  -- INT_MIN / -1 → divOverflow
  check "INT_MIN/-1 div" (.binop "/" (i32 (-2147483648)) (i32 (-1))) (.error .divOverflow)
  check "INT_MIN/-1 mod" (.binop "%" (i32 (-2147483648)) (i32 (-1))) (.error .divOverflow)

  -- 1<<31 wraps to INT_MIN
  check "1<<31=INT_MIN" (.binop "<<" (i32 1) (i32 31)) (.ok (vi32 (-2147483648)))

  -- uint32 max > int32 zero: uint32 wins common type → both uint32
  let envU : Env := {
    scalars := Std.HashMap.ofList [("u", .some (vu32 0xFFFFFFFF)), ("z", .some (vi32 0))] }
  let gotU := evalExpr Mem.empty envU (.binop ">" (.var "u") (.var "z"))
  if !excEq gotU (.ok (vi32 1)) then
    throw (IO.userError s!"eval unit: uint32 max > int32 0: expected ok(vi32 1) got {repr gotU}")

  -- short-circuit &&: 0 && (1/0) = 0, no trap
  check "0&&(1/0)=0" (.binop "&&" (i32 0) (.binop "/" (i32 1) (i32 0))) (.ok (vi32 0))
  -- short-circuit ||: 1 || (1/0) = 1, no trap
  check "1||(1/0)=1" (.binop "||" (i32 1) (.binop "/" (i32 1) (i32 0))) (.ok (vi32 1))
  -- an integer times a pointer is not core form, not an indeterminate value
  check "1*null" (.binop "*" (i32 1) (.cast (.ptr (.scalar ⟨true, .int_⟩ false) false) (i32 0)))
    (.error (.notCore "ptr-op"))
  -- arithmetic on a null pointer traps (D8)
  check "1+null" (.binop "+" (i32 1) (.cast (.ptr (.scalar ⟨true, .int_⟩ false) false) (i32 0)))
    (.error .ptrArithOOB)

  -- uninitialized read traps
  let envUninit : Env := { scalars := Std.HashMap.ofList [("x", .none)] }
  let gotUninit := evalExpr Mem.empty envUninit (.var "x")
  if !excEq gotUninit (.error (.uninitRead "x")) then
    throw (IO.userError s!"eval unit: uninit read: expected uninitRead got {repr gotUninit}")

  -- OOB array access traps
  let (envArr, memArr) := arrObj [0, 1]
  let gotOOB := evalExpr memArr envArr (.index (.var "a") (i32 2))
  if !excEq gotOOB (.error (.indexOOB "a" 2 2)) then
    throw (IO.userError s!"eval unit: OOB: expected indexOOB got {repr gotOOB}")
  -- negative index also traps
  let gotNeg := evalExpr memArr envArr (.index (.var "a") (i32 (-1)))
  if !excEq gotNeg (.error (.indexOOB "a" (-1) 2)) then
    throw (IO.userError s!"eval unit: neg index: expected indexOOB got {repr gotNeg}")

  -- -1 (int32) < 1 (uint32) = 0: int32 -1 is reinterpreted as uint32 UINT_MAX
  let envLtU : Env := {
    scalars := Std.HashMap.ofList [("u1", .some (vu32 1))] }
  let gotLtU := evalExpr Mem.empty envLtU (.binop "<" (.intlit (-1) .dec "") (.var "u1"))
  if !excEq gotLtU (.ok (vi32 0)) then
    throw (IO.userError s!"eval unit: -1 < 1u: expected vi32 0 got {repr gotLtU}")
  -- int8(100) + int8(100) = 200, not -56: int8 promotes to int32 before arithmetic
  let envI8x : Env := {
    scalars := Std.HashMap.ofList [("p", .some (vi8 100)), ("q", .some (vi8 100))] }
  let gotI8x := evalExpr Mem.empty envI8x (.binop "+" (.var "p") (.var "q"))
  if !excEq gotI8x (.ok (vi32 200)) then
    throw (IO.userError s!"eval unit: int8 100+100: expected vi32 200 got {repr gotI8x}")

  -- conv branch tests (C11 6.3.1.8 four different-sign cases, LP64):
  -- branch b (signed can represent all unsigned): long + unsigned int → long
  let envLUI : Env := { scalars := Std.HashMap.ofList [("a", .some (vi64 100)), ("b", .some (vu32 1))] }
  match evalExpr Mem.empty envLUI (.binop "+" (.var "a") (.var "b")) with
  | .ok (.int ⟨true, .long_⟩ _) => pure ()
  | r => throw (IO.userError s!"conv: long+uint→long: got {repr r}")
  -- branch a (unsigned rank > signed rank): long + unsigned long long → unsigned long long
  let envLULL : Env := { scalars := Std.HashMap.ofList [("a", .some (vi64 100)), ("b", .some (vullong 1))] }
  match evalExpr Mem.empty envLULL (.binop "+" (.var "a") (.var "b")) with
  | .ok (.int ⟨false, .longLong_⟩ _) => pure ()
  | r => throw (IO.userError s!"conv: long+ullong→ullong: got {repr r}")
  -- branch c (neither): long long + unsigned long → unsigned long long
  let envLLUL : Env := { scalars := Std.HashMap.ofList [("a", .some (vllong 100)), ("b", .some (vu64 1))] }
  match evalExpr Mem.empty envLLUL (.binop "+" (.var "a") (.var "b")) with
  | .ok (.int ⟨false, .longLong_⟩ _) => pure ()
  | r => throw (IO.userError s!"conv: llong+ulong→ullong: got {repr r}")
  -- branch a (unsigned rank = signed rank): int + unsigned int → unsigned int
  let envIUI : Env := { scalars := Std.HashMap.ofList [("a", .some (vi32 1)), ("b", .some (vu32 1))] }
  match evalExpr Mem.empty envIUI (.binop "+" (.var "a") (.var "b")) with
  | .ok (.int ⟨false, .int_⟩ _) => pure ()
  | r => throw (IO.userError s!"conv: int+uint→uint: got {repr r}")

  IO.println "evalExpr unit tests: ok"

-- differential test: compare evalExpr int32 results against gcc
private def runArithDiffTest : IO Unit := do
  -- boundary values
  let boundary : List Int :=
    [0, 1, -1, 2147483647, -2147483648, 2, -2,
     100, -100, 127, -128, 255, -256, 32767, -32768]
  -- 200 seeded random pairs
  let mut rPairs : List (Int × Int) := []
  let mut s : UInt64 := 42
  for _ in List.range 200 do
    let s1 := lcgStep s
    let s2 := lcgStep s1
    let a := (vi32 (Int.ofNat s1.toUInt32.toNat)).toIntVal
    let b := (vi32 (Int.ofNat s2.toUInt32.toNat)).toIntVal
    rPairs := (a, b) :: rPairs
    s := s2
  let bPairs : List (Int × Int) :=
    boundary.flatMap (fun a => boundary.map (fun b => (a, b)))
  let allPairs := bPairs ++ rPairs

  let ops : List String := ["+", "-", "*", "/", "%",
    "<", "<=", ">", ">=", "==", "!=",
    "&", "|", "^", "<<", ">>", "&&", "||"]

  let emp : Env := { scalars := ∅ }
  let mut cLines  : List String := []
  let mut expList : List String := []
  let mut trapCnt : Nat := 0

  for op in ops do
    for pair in allPairs do
      let (a, b) := pair
      let e : CExpr := .binop op (.intlit a .dec "") (.intlit b .dec "")
      match evalExpr Mem.empty emp e with
      | .error _ => trapCnt := trapCnt + 1
      | .ok v =>
          let vs := match v with
            | .int _ n => toString n
            | .ptr _ _ | .indet _ _ | .agg _ _ | .flt _ _ => "ptr"
          expList := expList ++ [vs]
          let al := i32ToLit a
          let bl := i32ToLit b
          let expr := cExprI32 op
          -- use ++ to avoid Lean's s!"{}" interpolation issues with C braces
          let cLine := "  { int32_t a=(" ++ al ++ "); int32_t b=(" ++ bl ++
                        "); printf(\"%d\\n\"," ++ expr ++ "); }"
          cLines := cLines ++ [cLine]

  runCompilerPair "arith-diff int32" "t" cLines expList trapCnt

-- render an Int as a C long long literal safe for LLONG_MIN
private def i64ToLit (v : Int) : String :=
  if v == -9223372036854775808 then "(-9223372036854775807LL-1)"
  else toString v ++ "LL"

-- render an Int as an unsigned C literal
private def u32ToLit (v : Int) : String := toString v ++ "u"

-- render an Int as a C int8_t cast literal
private def i8ToLit (v : Int) : String := "(int8_t)(" ++ toString v ++ ")"

-- differential test: int32 × int64 (C: int op long; result long or int)
private def runDiffI32I64 : IO Unit := do
  let boundA : List Int :=
    [2147483647, -2147483648, 0, 1, -1, 2, -2, 100]
  let boundB : List Int :=
    [9223372036854775807, -9223372036854775808,
     2147483647, -2147483648, 0, 1, -1, 2, -2, 100]
  let mut rPairs : List (Int × Int) := []
  let mut s : UInt64 := 101
  for _ in List.range 100 do
    let s1 := lcgStep s
    let s2 := lcgStep s1
    rPairs := ((vi32 (Int.ofNat s1.toUInt32.toNat)).toIntVal,
               (vi64 (Int.ofNat s2.toNat)).toIntVal) :: rPairs
    s := s2
  let allPairs :=
    boundA.flatMap (fun a => boundB.map (fun b => (a, b))) ++ rPairs
  let ops : List String := ["+", "-", "*", "/", "%", "<", "==", "&", "<<", ">>"]
  let mut cLines  : List String := []
  let mut expList : List String := []
  let mut trapCnt : Nat := 0
  for op in ops do
    for pair in allPairs do
      let (a, b) := pair
      -- 6.5.7p4: a negative left operand of << is undefined in ISO C; skip
      -- so the generated C reference never relies on that undefined result
      if op == "<<" && a < 0 then continue
      let env : Env := {
        scalars := Std.HashMap.ofList [("a", .some (vi32 a)), ("b", .some (vi64 b))] }
      match evalExpr Mem.empty env (.binop op (.var "a") (.var "b")) with
      | .error _ => trapCnt := trapCnt + 1
      | .ok v =>
          let (fmt, vs) := match v with
            | .int ty n =>
              if ty == (⟨true, .long_⟩ : IntType) then ("%lld", toString n)
              else if ty == (⟨false, .int_⟩ : IntType) then ("%u", toString n)
              else ("%d", toString n)
            | .ptr _ _ | .indet _ _ | .agg _ _ | .flt _ _ => ("%d", "ptr")
          expList := expList ++ [vs]
          -- shifts (C11 6.5.7p3): a is int32 already (rank ≥ int), so
          -- promotion is a no-op and the result stays int32, regardless of
          -- b's (int64) type — unlike every op above, which converts both
          -- operands to the usual-arithmetic-conversions common type long long
          let expr := match op with
            | "+"  => "(long long)((int64_t)((uint64_t)(int64_t)a + (uint64_t)b))"
            | "-"  => "(long long)((int64_t)((uint64_t)(int64_t)a - (uint64_t)b))"
            | "*"  => "(long long)((int64_t)((uint64_t)(int64_t)a * (uint64_t)b))"
            | "/"  => "(long long)((int64_t)a / b)"
            | "%"  => "(long long)((int64_t)a % b)"
            | "<"  => "(int)((int64_t)a < b)"
            | "==" => "(int)((int64_t)a == b)"
            | "&"  => "(long long)((int64_t)a & b)"
            | "<<" => "(int)((unsigned int)a << b)"
            | ">>" => "(int)(a >> b)"
            | _    => "0"
          let cLine :=
            "  { int32_t a=(" ++ i32ToLit a ++ "); int64_t b=(" ++ i64ToLit b ++
            "); printf(\"" ++ fmt ++ "\\n\"," ++ expr ++ "); }"
          cLines := cLines ++ [cLine]
  runCompilerPair "arith-diff i32×i64" "t64" cLines expList trapCnt

-- differential test: int32 × uint32 (C: int op unsigned; -1 < 1u must be 0)
private def runDiffI32U32 : IO Unit := do
  let boundA : List Int :=
    [-1, -2147483648, 2147483647, 0, 1, 2, -2, 100]
  let boundB : List Int := [4294967295, 0, 1, 2, 100]
  let mut rPairs : List (Int × Int) := []
  let mut s : UInt64 := 202
  for _ in List.range 100 do
    let s1 := lcgStep s
    let s2 := lcgStep s1
    rPairs := ((vi32 (Int.ofNat s1.toUInt32.toNat)).toIntVal,
               Int.ofNat s2.toUInt32.toNat) :: rPairs
    s := s2
  let allPairs :=
    boundA.flatMap (fun a => boundB.map (fun b => (a, b))) ++ rPairs
  let ops : List String := ["+", "-", "*", "/", "%", "<", ">", "==", "&", "<<", ">>"]
  let mut cLines  : List String := []
  let mut expList : List String := []
  let mut trapCnt : Nat := 0
  for op in ops do
    for pair in allPairs do
      let (a, b) := pair
      -- 6.5.7p4: a negative left operand of << is undefined in ISO C; skip
      -- so the generated C reference never relies on that undefined result
      if op == "<<" && a < 0 then continue
      let env : Env := {
        scalars := Std.HashMap.ofList [("a", .some (vi32 a)), ("b", .some (vu32 b))] }
      match evalExpr Mem.empty env (.binop op (.var "a") (.var "b")) with
      | .error _ => trapCnt := trapCnt + 1
      | .ok v =>
          let (fmt, vs) := match v with
            | .int ty n =>
              if ty == (⟨false, .int_⟩ : IntType) then ("%u", toString n)
              else if ty == (⟨true, .long_⟩ : IntType) then ("%lld", toString n)
              else ("%d", toString n)
            | .ptr _ _ | .indet _ _ | .agg _ _ | .flt _ _ => ("%d", "ptr")
          expList := expList ++ [vs]
          -- shifts (C11 6.5.7p3): a is int32 already (rank ≥ int); the
          -- result stays signed int32, unlike every op above, which converts
          -- both operands to the usual-arithmetic-conversions common type
          -- uint32 (int/uint same rank, mixed sign: unsigned wins)
          let expr := match op with
            | "+"  => "((uint32_t)a + b)"
            | "-"  => "((uint32_t)a - b)"
            | "*"  => "((uint32_t)a * b)"
            | "/"  => "((uint32_t)a / b)"
            | "%"  => "((uint32_t)a % b)"
            | "<"  => "(int)((uint32_t)a < b)"
            | ">"  => "(int)((uint32_t)a > b)"
            | "==" => "(int)((uint32_t)a == b)"
            | "&"  => "((uint32_t)a & b)"
            | "<<" => "(int)((unsigned int)a << b)"
            | ">>" => "a >> b"
            | _    => "0"
          let cLine :=
            "  { int32_t a=(" ++ i32ToLit a ++ "); uint32_t b=(" ++ u32ToLit b ++
            "); printf(\"" ++ fmt ++ "\\n\"," ++ expr ++ "); }"
          cLines := cLines ++ [cLine]
  runCompilerPair "arith-diff i32×u32" "tu32" cLines expList trapCnt

-- differential test: int8 × int8 and int8 × int32 (C: char arith promotes to int)
private def runDiffI8 : IO Unit := do
  -- sub-test A: int8 × int8 (100+100=200, not -56)
  let bound8 : List Int :=
    [-128, 127, 0, -1, 1, 100, -100]
  let mut rPairs8 : List (Int × Int) := []
  let mut s : UInt64 := 303
  for _ in List.range 100 do
    let s1 := lcgStep s
    let s2 := lcgStep s1
    rPairs8 := ((vi8 (Int.ofNat (s1.toNat % 256))).toIntVal,
                (vi8 (Int.ofNat (s2.toNat % 256))).toIntVal) :: rPairs8
    s := s2
  let allPairs8 :=
    bound8.flatMap (fun a => bound8.map (fun b => (a, b))) ++ rPairs8
  let ops8 : List String := ["+", "-", "*", "/", "%", "<", "=="]
  let mut cLines8  : List String := []
  let mut expList8 : List String := []
  let mut trapCnt8 : Nat := 0
  for op in ops8 do
    for pair in allPairs8 do
      let (a, b) := pair
      let env : Env := {
        scalars := Std.HashMap.ofList [("a", .some (vi8 a)), ("b", .some (vi8 b))] }
      match evalExpr Mem.empty env (.binop op (.var "a") (.var "b")) with
      | .error _ => trapCnt8 := trapCnt8 + 1
      | .ok v =>
          let vs := match v with
            | .int _ n => toString n
            | .ptr _ _ | .indet _ _ | .agg _ _ | .flt _ _ => "ptr"
          expList8 := expList8 ++ [vs]
          let expr := match op with
            | "+"  => "(a + b)"
            | "-"  => "(a - b)"
            | "*"  => "(a * b)"
            | "/"  => "(a / b)"
            | "%"  => "(a % b)"
            | "<"  => "(a < b)"
            | "==" => "(a == b)"
            | _    => "0"
          let cLine :=
            "  { int8_t a=" ++ i8ToLit a ++ "; int8_t b=" ++ i8ToLit b ++
            "; printf(\"%d\\n\"," ++ expr ++ "); }"
          cLines8 := cLines8 ++ [cLine]
  -- sub-test B: int8 × int32
  let bound8b  : List Int := [-128, 127, 0, -1, 1]
  let bound32b : List Int := [2147483647, -2147483648, 0, 1, -1, 100]
  let mut rPairsB : List (Int × Int) := []
  s := 404
  for _ in List.range 100 do
    let s1 := lcgStep s
    let s2 := lcgStep s1
    rPairsB := ((vi8 (Int.ofNat (s1.toNat % 256))).toIntVal,
                (vi32 (Int.ofNat s2.toUInt32.toNat)).toIntVal) :: rPairsB
    s := s2
  let allPairsB :=
    bound8b.flatMap (fun a => bound32b.map (fun b => (a, b))) ++ rPairsB
  let opsB : List String := ["+", "-", "*", "/", "%", "<", "=="]
  let mut cLinesB  : List String := []
  let mut expListB : List String := []
  let mut trapCntB : Nat := 0
  for op in opsB do
    for pair in allPairsB do
      let (a, b) := pair
      let env : Env := {
        scalars := Std.HashMap.ofList [("a", .some (vi8 a)), ("b", .some (vi32 b))] }
      match evalExpr Mem.empty env (.binop op (.var "a") (.var "b")) with
      | .error _ => trapCntB := trapCntB + 1
      | .ok v =>
          let vs := match v with
            | .int _ n => toString n
            | .ptr _ _ | .indet _ _ | .agg _ _ | .flt _ _ => "ptr"
          expListB := expListB ++ [vs]
          let expr := match op with
            | "+"  => "(int32_t)((uint32_t)(int32_t)(int8_t)a + (uint32_t)b)"
            | "-"  => "(int32_t)((uint32_t)(int32_t)(int8_t)a - (uint32_t)b)"
            | "*"  => "(int32_t)((uint32_t)(int32_t)(int8_t)a * (uint32_t)b)"
            | "/"  => "(int32_t)(int8_t)a / b"
            | "%"  => "(int32_t)(int8_t)a % b"
            | "<"  => "(int)((int32_t)(int8_t)a < b)"
            | "==" => "(int)((int32_t)(int8_t)a == b)"
            | _    => "0"
          let cLine :=
            "  { int8_t a=" ++ i8ToLit a ++ "; int32_t b=(" ++ i32ToLit b ++
            "); printf(\"%d\\n\"," ++ expr ++ "); }"
          cLinesB := cLinesB ++ [cLine]
  runCompilerPair "arith-diff i8×i8"  "t8a" cLines8  expList8  trapCnt8
  runCompilerPair "arith-diff i8×i32" "t8b" cLinesB  expListB  trapCntB

-- differential test: int32 × int8 (C: int op char; char promotes to int first)
private def runDiffIntChar : IO Unit := do
  let boundA : List Int := [2147483647, -2147483648, 0, 1, -1, 100, -100]
  let boundB : List Int := [-128, 127, 0, -1, 1, 100, -100]
  let mut rPairs : List (Int × Int) := []
  let mut s : UInt64 := 505
  for _ in List.range 100 do
    let s1 := lcgStep s
    let s2 := lcgStep s1
    rPairs := ((vi32 (Int.ofNat s1.toUInt32.toNat)).toIntVal,
               (vi8 (Int.ofNat (s2.toNat % 256))).toIntVal) :: rPairs
    s := s2
  let allPairs :=
    boundA.flatMap (fun a => boundB.map (fun b => (a, b))) ++ rPairs
  let ops : List String := ["+", "-", "*", "/", "%", "<", "=="]
  let mut cLines  : List String := []
  let mut expList : List String := []
  let mut trapCnt : Nat := 0
  for op in ops do
    for pair in allPairs do
      let (a, b) := pair
      let env : Env := {
        scalars := Std.HashMap.ofList [("a", .some (vi32 a)), ("b", .some (vi8 b))] }
      match evalExpr Mem.empty env (.binop op (.var "a") (.var "b")) with
      | .error _ => trapCnt := trapCnt + 1
      | .ok v =>
          let vs := match v with | .int _ n => toString n | .ptr _ _ | .indet _ _ | .agg _ _ | .flt _ _ => "ptr"
          expList := expList ++ [vs]
          let expr := match op with
            | "+"  => "(int32_t)((uint32_t)a + (uint32_t)(int32_t)(int8_t)b)"
            | "-"  => "(int32_t)((uint32_t)a - (uint32_t)(int32_t)(int8_t)b)"
            | "*"  => "(int32_t)((uint32_t)a * (uint32_t)(int32_t)(int8_t)b)"
            | "/"  => "a / (int32_t)(int8_t)b"
            | "%"  => "a % (int32_t)(int8_t)b"
            | "<"  => "(int)(a < (int32_t)(int8_t)b)"
            | "==" => "(int)(a == (int32_t)(int8_t)b)"
            | _    => "0"
          let cLine :=
            "  { int32_t a=(" ++ i32ToLit a ++ "); int8_t b=" ++ i8ToLit b ++
            "; printf(\"%d\\n\"," ++ expr ++ "); }"
          cLines := cLines ++ [cLine]
  runCompilerPair "arith-diff int×char" "tintchar" cLines expList trapCnt

-- differential test: uint32 × uint32 (C: unsigned op unsigned; modular arithmetic)
private def runDiffUintUint : IO Unit := do
  let boundA : List Int := [4294967295, 0, 1, 2, 100, 2147483647, 2147483648]
  let boundB : List Int := [4294967295, 0, 1, 2, 100]
  let mut rPairs : List (Int × Int) := []
  let mut s : UInt64 := 606
  for _ in List.range 100 do
    let s1 := lcgStep s
    let s2 := lcgStep s1
    rPairs := (Int.ofNat s1.toUInt32.toNat, Int.ofNat s2.toUInt32.toNat) :: rPairs
    s := s2
  let allPairs :=
    boundA.flatMap (fun a => boundB.map (fun b => (a, b))) ++ rPairs
  let ops : List String := ["+", "-", "*", "/", "%", "<", ">", "==", "&", ">>"]
  let mut cLines  : List String := []
  let mut expList : List String := []
  let mut trapCnt : Nat := 0
  for op in ops do
    for pair in allPairs do
      let (a, b) := pair
      let env : Env := {
        scalars := Std.HashMap.ofList [("a", .some (vu32 a)), ("b", .some (vu32 b))] }
      match evalExpr Mem.empty env (.binop op (.var "a") (.var "b")) with
      | .error _ => trapCnt := trapCnt + 1
      | .ok v =>
          let (fmt, vs) := match v with
            | .int ty n =>
              if ty == (⟨false, .int_⟩ : IntType) then ("%u", toString n)
              else ("%d", toString n)
            | .ptr _ _ | .indet _ _ | .agg _ _ | .flt _ _ => ("%d", "ptr")
          expList := expList ++ [vs]
          let expr := match op with
            | "+"  => "(a + b)"
            | "-"  => "(a - b)"
            | "*"  => "(a * b)"
            | "/"  => "(a / b)"
            | "%"  => "(a % b)"
            | "<"  => "(int)(a < b)"
            | ">"  => "(int)(a > b)"
            | "==" => "(int)(a == b)"
            | "&"  => "(a & b)"
            | ">>" => "(a >> b)"
            | _    => "0"
          let cLine :=
            "  { uint32_t a=(" ++ u32ToLit a ++ "); uint32_t b=(" ++ u32ToLit b ++
            "); printf(\"" ++ fmt ++ "\\n\"," ++ expr ++ "); }"
          cLines := cLines ++ [cLine]
  runCompilerPair "arith-diff uint×uint" "tuu" cLines expList trapCnt

-- differential test: uint32 × int32 (C: a is uint32, b is int32; conv makes both uint32)
private def runDiffUintInt : IO Unit := do
  let boundA : List Int := [4294967295, 0, 1, 2147483648, 100]
  let boundB : List Int := [-1, -2147483648, 2147483647, 0, 1, -100, 100]
  let mut rPairs : List (Int × Int) := []
  let mut s : UInt64 := 707
  for _ in List.range 100 do
    let s1 := lcgStep s
    let s2 := lcgStep s1
    rPairs := (Int.ofNat s1.toUInt32.toNat,
               (vi32 (Int.ofNat s2.toUInt32.toNat)).toIntVal) :: rPairs
    s := s2
  let allPairs :=
    boundA.flatMap (fun a => boundB.map (fun b => (a, b))) ++ rPairs
  let ops : List String := ["+", "-", "*", "/", "%", "<", ">", "=="]
  let mut cLines  : List String := []
  let mut expList : List String := []
  let mut trapCnt : Nat := 0
  for op in ops do
    for pair in allPairs do
      let (a, b) := pair
      let env : Env := {
        scalars := Std.HashMap.ofList [("a", .some (vu32 a)), ("b", .some (vi32 b))] }
      match evalExpr Mem.empty env (.binop op (.var "a") (.var "b")) with
      | .error _ => trapCnt := trapCnt + 1
      | .ok v =>
          let (fmt, vs) := match v with
            | .int ty n =>
              if ty == (⟨false, .int_⟩ : IntType) then ("%u", toString n)
              else ("%d", toString n)
            | .ptr _ _ | .indet _ _ | .agg _ _ | .flt _ _ => ("%d", "ptr")
          expList := expList ++ [vs]
          let expr := match op with
            | "+"  => "(a + (uint32_t)b)"
            | "-"  => "(a - (uint32_t)b)"
            | "*"  => "(a * (uint32_t)b)"
            | "/"  => "(a / (uint32_t)b)"
            | "%"  => "(a % (uint32_t)b)"
            | "<"  => "(int)(a < (uint32_t)b)"
            | ">"  => "(int)(a > (uint32_t)b)"
            | "==" => "(int)(a == (uint32_t)b)"
            | _    => "0"
          let cLine :=
            "  { uint32_t a=(" ++ u32ToLit a ++ "); int32_t b=(" ++ i32ToLit b ++
            "); printf(\"" ++ fmt ++ "\\n\"," ++ expr ++ "); }"
          cLines := cLines ++ [cLine]
  runCompilerPair "arith-diff uint×int" "tui" cLines expList trapCnt

-- CI matrix: 18 type pairs against both gcc and clang
-- covers every integer-promotion path including same-rank mixed-sign 64-bit pairs
private def runMatrixCITests : IO Unit := do
  let ops := ["+", "-", "*", "/", "%", "<", "==", "&", "<<", ">>"]
  let bBool : List Int := [0, 1]
  let bI8   : List Int := [-128, -1, 0, 1, 127]
  let bU8   : List Int := [0, 1, 127, 128, 255]
  let bU16  : List Int := [0, 1, 32767, 32768, 65535]
  let bI32  : List Int := [-2147483648, -1, 0, 1, 2147483647]
  let bU32  : List Int := [0, 1, 2147483647, 2147483648, 4294967295]
  let bI64  : List Int := [-9223372036854775808, -1, 0, 1, 9223372036854775807]
  let bU64  : List Int := [0, 1, 9223372036854775807, 9223372036854775808, 18446744073709551615]
  let tBool  : IntType := ⟨false, .bool_⟩
  let tChar  : IntType := ⟨true,  .plainChar_⟩
  let tSchar : IntType := ⟨true,  .char_⟩
  let tUchar : IntType := ⟨false, .char_⟩
  let tUshort: IntType := ⟨false, .short_⟩
  let tInt   : IntType := ⟨true,  .int_⟩
  let tUint  : IntType := ⟨false, .int_⟩
  let tLong  : IntType := ⟨true,  .long_⟩
  let tUlong : IntType := ⟨false, .long_⟩
  let tLlong : IntType := ⟨true,  .longLong_⟩
  let tUllong: IntType := ⟨false, .longLong_⟩
  let go (tag file : String) (tyA tyB : IntType) (ba bb : List Int) (seed : UInt64) : IO Unit := do
    let (cl, el, tc) := buildPairTest tyA tyB ops ba bb seed 30
    runCompilerPair tag file cl el tc
  go "arith-diff bool×bool"     "m_bb"    tBool   tBool    bBool bBool  2001
  go "arith-diff schar×schar"   "m_ss"    tSchar  tSchar   bI8   bI8    2002
  go "arith-diff schar×int"     "m_si"    tSchar  tInt     bI8   bI32   2003
  go "arith-diff int×schar"     "m_is"    tInt    tSchar   bI32  bI8    2004
  go "arith-diff uchar×schar"   "m_ucs"   tUchar  tSchar   bU8   bI8    2005
  go "arith-diff ushort×ushort" "m_us"    tUshort tUshort  bU16  bU16   2006
  go "arith-diff int×uint"      "m_iu"    tInt    tUint    bI32  bU32   2007
  go "arith-diff uint×uint"     "m_uu"    tUint   tUint    bU32  bU32   2008
  go "arith-diff uint×int"      "m_ui"    tUint   tInt     bU32  bI32   2009
  go "arith-diff int×long"      "m_il"    tInt    tLong    bI32  bI64   2010
  go "arith-diff int×llong"     "m_ill"   tInt    tLlong   bI32  bI64   2011
  go "arith-diff long×long"     "m_ll"    tLong   tLong    bI64  bI64   2012
  go "arith-diff llong×llong"   "m_llll"  tLlong  tLlong   bI64  bI64   2013
  go "arith-diff uint×long"     "m_ul"    tUint   tLong    bU32  bI64   2014
  go "arith-diff ullong×ullong" "m_ull"   tUllong tUllong  bU64  bU64   2015
  go "arith-diff long×ulong"    "m_lu"    tLong   tUlong   bI64  bU64   2016
  go "arith-diff llong×ullong"  "m_llull" tLlong  tUllong  bI64  bU64   2017
  go "arith-diff llong×ulong"   "m_llul"  tLlong  tUlong   bI64  bU64   2018
  go "arith-diff char×int"      "m_ci"    tChar   tInt     bI8   bI32   2019
  go "arith-diff char×uchar"    "m_cu"    tChar   tUchar   bI8   bU8    2020

-- ── Named semantic cases, verified against both gcc and clang ────────────────
-- Lean trap assertions + C comparison for the non-UB named cases.
private def runNamedCases : IO Unit := do
  -- Lean trap assertions (UB in C; verify Lean traps correctly)
  let emp : Env := { scalars := ∅ }
  let assertTrap (desc : String) (e : CExpr) (expected : Trap) : IO Unit := do
    match evalExpr Mem.empty emp e with
    | .error t =>
      if t != expected then
        throw (IO.userError s!"named: {desc}: got {repr t}, want {repr expected}")
    | .ok v => throw (IO.userError s!"named: {desc}: expected trap, got {repr v}")
  -- INT_MIN / -1 → divOverflow
  assertTrap "INT_MIN/-1" (.binop "/" (.intlit (-2147483648) .dec "") (.intlit (-1) .dec "")) .divOverflow
  -- LLONG_MIN / -1 → divOverflow (use llong variable so conv gives llong type)
  let envLL : Env := { scalars := Std.HashMap.ofList [("a", .some (vllong (-9223372036854775808))), ("b", .some (vi32 (-1)))] }
  match evalExpr Mem.empty envLL (.binop "/" (.var "a") (.var "b")) with
  | .error .divOverflow => pure ()
  | r => throw (IO.userError s!"named: LLONG_MIN/-1: {repr r}")
  -- shift by exactly width traps
  let envI  : Env := { scalars := Std.HashMap.ofList [("x", .some (vi32 1))] }
  let envLLL: Env := { scalars := Std.HashMap.ofList [("x", .some (vllong 1))] }
  match evalExpr Mem.empty envI   (.binop "<<" (.var "x") (.intlit 32 .dec "")) with
  | .error .shiftOverflow => pure ()
  | r => throw (IO.userError s!"named: int<<32: {repr r}")
  match evalExpr Mem.empty envLLL (.binop "<<" (.var "x") (.intlit 64 .dec "")) with
  | .error .shiftOverflow => pure ()
  | r => throw (IO.userError s!"named: llong<<64: {repr r}")
  -- Lean value assertions
  -- unsigned wraparound: uint UINT_MAX+1=0
  let envUW : Env := { scalars := Std.HashMap.ofList [("a", .some (vu32 4294967295)), ("b", .some (vu32 1))] }
  match evalExpr Mem.empty envUW (.binop "+" (.var "a") (.var "b")) with
  | .ok (.int _ 0) => pure ()
  | r => throw (IO.userError s!"named: uint UINT_MAX+1: {repr r}")
  -- ullong wraparound
  let envULW : Env := { scalars := Std.HashMap.ofList [("a", .some (vullong 18446744073709551615)), ("b", .some (vullong 1))] }
  match evalExpr Mem.empty envULW (.binop "+" (.var "a") (.var "b")) with
  | .ok (.int _ 0) => pure ()
  | r => throw (IO.userError s!"named: ullong ULLONG_MAX+1: {repr r}")
  -- char+char=200 (promotes to int, not wrapped at 8-bit)
  let envCC : Env := { scalars := Std.HashMap.ofList [("a", .some (vi8 100)), ("b", .some (vi8 100))] }
  match evalExpr Mem.empty envCC (.binop "+" (.var "a") (.var "b")) with
  | .ok (.int _ 200) => pure ()
  | r => throw (IO.userError s!"named: schar 100+100: {repr r}")
  -- -1 < 1u = 0 (int -1 converts to UINT_MAX when common type is uint)
  let envLTU : Env := { scalars := Std.HashMap.ofList [("a", .some (vi32 (-1))), ("b", .some (vu32 1))] }
  match evalExpr Mem.empty envLTU (.binop "<" (.var "a") (.var "b")) with
  | .ok (.int _ 0) => pure ()
  | r => throw (IO.userError s!"named: -1 < 1u: {repr r}")
  -- _Bool conversion: any nonzero → 1, zero → 0
  if (mkVal ⟨false, .bool_⟩ 5).toIntVal != 1 then
    throw (IO.userError "named: _Bool(5) should be 1")
  if (mkVal ⟨false, .bool_⟩ 0).toIntVal != 0 then
    throw (IO.userError "named: _Bool(0) should be 0")
  IO.println "named-cases: Lean assertions ok"
  -- C comparison for the non-UB named cases against both compilers
  -- Use cast forms to avoid -Wsign-compare warnings from gcc/clang -Wextra
  let cSrc :=
    "#include <stdio.h>\n#include <stdint.h>\nint main(void) {\n" ++
    -- unsigned wraparound at every unsigned width
    "  { unsigned int  x=4294967295u; printf(\"%u\\n\",x+1u); }\n" ++
    "  { unsigned long x=(unsigned long)(18446744073709551615ULL); printf(\"%lu\\n\",x+1UL); }\n" ++
    "  { unsigned long long x=18446744073709551615ULL; printf(\"%llu\\n\",x+1ULL); }\n" ++
    -- char+char does not wrap at 8 bits (promotes to int)
    "  { signed char a=(signed char)100; signed char b=(signed char)100; printf(\"%d\\n\",a+b); }\n" ++
    -- -1 < 1u is false (0): cast to uint to avoid -Wsign-compare
    "  { unsigned int b=1u; printf(\"%d\\n\",(int)((unsigned int)(-1) < b)); }\n" ++
    -- value converted to _Bool becomes 0 or 1
    "  { printf(\"%d\\n\",(int)((_Bool)5)); }\n" ++
    "  { printf(\"%d\\n\",(int)((_Bool)0)); }\n" ++
    -- shifting by exactly width: verified as Lean trap above; no C UB test here
    -- llong boundary: LLONG_MAX+1 wraps to LLONG_MIN (via unsigned intermediate)
    "  { long long x=9223372036854775807LL;" ++
      " printf(\"%lld\\n\",(long long)((unsigned long long)x+1ULL)); }\n" ++
    -- ullong boundary: ULLONG_MAX+1 = 0
    "  { unsigned long long x=18446744073709551615ULL; printf(\"%llu\\n\",x+1ULL); }\n" ++
    "  return 0;\n}\n"
  let expList := ["0", "0", "0", "200", "0", "1", "0", "-9223372036854775808", "0"]
  let tmpDir := "/tmp/lean_arith_diff"
  let _ ← IO.Process.output { cmd := "mkdir", args := #["-p", tmpDir] }
  IO.FS.writeFile s!"{tmpDir}/named.c" cSrc
  -- lake's env resolves 'clang' to lean's bundled toolchain; use absolute paths
  for (compilerPath, compilerName) in [("/usr/bin/gcc", "gcc"), ("/usr/bin/clang", "clang")] do
    if !(← System.FilePath.pathExists compilerPath) then
      throw (IO.userError s!"compiler not found: {compilerPath}")
    let binFile := s!"{tmpDir}/named_{compilerName}"
    let cc ← IO.Process.output {
      cmd := compilerPath,
      args := #["-std=c11", "-Wall", "-Wextra", "-Werror", "-O0",
                "-o", binFile, s!"{tmpDir}/named.c"]
    }
    if cc.exitCode != 0 then
      throw (IO.userError s!"named-cases: {compilerName} compile failed:\n{cc.stderr}")
    let run ← IO.Process.output { cmd := binFile, args := #[] }
    let cOut := run.stdout.splitOn "\n" |>.filter (!·.isEmpty)
    if cOut.length != expList.length then
      throw (IO.userError s!"named-cases: {compilerName}: got {cOut.length}, expected {expList.length}")
    let mut failCnt : Nat := 0
    for (got, exp) in cOut.zip expList do
      if got != exp then
        failCnt := failCnt + 1
        IO.eprintln s!"named-cases: {compilerName}: expected {exp} got {got}"
    if failCnt > 0 then
      throw (IO.userError s!"named-cases: {compilerName}: {failCnt} failures")
  IO.println "arith-diff named-cases: 9 passed, 0 failed (skipped 0 traps) [gcc, clang]"

-- short rank tag for filenames (avoids dots from repr)
private def rankTag : Rank → String
  | .bool_      => "bl"
  | .char_      => "c"
  | .plainChar_ => "pc"
  | .short_     => "s"
  | .int_       => "i"
  | .long_      => "l"
  | .longLong_  => "ll"

-- full 12-type matrix: all 144 ordered type pairs against gcc and clang
-- run via: LEAN_FULL_MATRIX=1 lake test  (or LEAN_FULL_MATRIX=1 bash tests/arith_diff.sh)
-- reports divergences but does not abort on divergence so all pairs run
private def runFullMatrix : IO Unit := do
  let ops := ["+", "-", "*", "/", "%", "<", "==", "&", ">>"]
  let allTypes : List IntType :=
    [ ⟨false, .bool_⟩,  ⟨true,  .plainChar_⟩,
      ⟨true,  .char_⟩,  ⟨false, .char_⟩,
      ⟨true,  .short_⟩, ⟨false, .short_⟩,
      ⟨true,  .int_⟩,   ⟨false, .int_⟩,
      ⟨true,  .long_⟩,  ⟨false, .long_⟩,
      ⟨true,  .longLong_⟩, ⟨false, .longLong_⟩ ]
  let typeBounds (ty : IntType) : List Int :=
    match ty.signed, ty.rank with
    | false, .bool_      => [0, 1]
    | true,  .bool_      => [0, 1]
    | true,  .plainChar_ => [-128, -1, 0, 1, 127]
    | false, .plainChar_ => [0, 1, 127, 128, 255]
    | true,  .char_      => [-128, -1, 0, 1, 127]
    | false, .char_      => [0, 1, 127, 128, 255]
    | true,  .short_     => [-32768, -1, 0, 1, 32767]
    | false, .short_     => [0, 1, 32767, 32768, 65535]
    | true,  .int_       => [-2147483648, -1, 0, 1, 2147483647]
    | false, .int_       => [0, 1, 2147483647, 2147483648, 4294967295]
    | true,  .long_      => [-9223372036854775808, -1, 0, 1, 9223372036854775807]
    | false, .long_      => [0, 1, 9223372036854775807, 9223372036854775808, 18446744073709551615]
    | true,  .longLong_  => [-9223372036854775808, -1, 0, 1, 9223372036854775807]
    | false, .longLong_  => [0, 1, 9223372036854775807, 9223372036854775808, 18446744073709551615]
  let mut totalCases : Nat := 0
  let mut totalTrapped : Nat := 0
  let mut allDivs : List String := []
  let mut seed : UInt64 := 5000
  let tmpDir := "/tmp/lean_arith_diff_full"
  let _ ← IO.Process.output { cmd := "mkdir", args := #["-p", tmpDir] }
  for tyA in allTypes do
    for tyB in allTypes do
      seed := lcgStep seed
      let tag := s!"{cTypeName tyA}×{cTypeName tyB}"
      let fname := s!"f_{tyA.signed}_{rankTag tyA.rank}_{tyB.signed}_{rankTag tyB.rank}"
      let (cl, el, tc) := buildPairTest tyA tyB ops (typeBounds tyA) (typeBounds tyB) seed 15
      totalTrapped := totalTrapped + tc
      totalCases   := totalCases   + el.length
      let cSrc :=
        "#include <stdio.h>\n#include <stdint.h>\nint main(void) {\n" ++
        String.join (cl.map (· ++ "\n")) ++
        "  return 0;\n}\n"
      IO.FS.writeFile s!"{tmpDir}/{fname}.c" cSrc
      -- lake's env resolves 'clang' to lean's bundled toolchain; use absolute paths
      for (compilerPath, compilerName) in [("/usr/bin/gcc", "gcc"), ("/usr/bin/clang", "clang")] do
        let binFile := s!"{tmpDir}/{fname}_{compilerName}"
        let cc ← IO.Process.output {
          cmd  := compilerPath,
          args := #["-std=c11", "-Wall", "-Wextra", "-Werror", "-O0",
                    "-o", binFile, s!"{tmpDir}/{fname}.c"]
        }
        if cc.exitCode != 0 then
          throw (IO.userError s!"full-matrix {tag}: {compilerName} compile failed:\n{cc.stderr}")
        let run ← IO.Process.output { cmd := binFile, args := #[] }
        let cOut := run.stdout.splitOn "\n" |>.filter (!·.isEmpty)
        if cOut.length != el.length then
          throw (IO.userError s!"full-matrix {tag}: {compilerName}: count mismatch")
        for (got, exp) in cOut.zip el do
          if got != exp then
            allDivs := allDivs ++ [s!"  {tag}: {compilerName}: expected {exp} got {got}"]
  for d in allDivs do
    IO.eprintln d
  IO.println s!"arith-diff full-matrix: {totalCases} passed, {allDivs.length} failed (skipped {totalTrapped} traps) [gcc, clang]"
  if allDivs.length > 0 then
    throw (IO.userError s!"full-matrix: {allDivs.length} divergences (see above)")

-- apply step? repeatedly until halt, returning the Outcome (or error if stuck/out-of-fuel)
private def runToHalt (c : Config) (fuel : Nat) : IO Outcome := do
  match fuel with
  | 0     => throw (IO.userError "step test: out of fuel")
  | n + 1 =>
    match step? c with
    | .none            => throw (IO.userError "step test: stuck")
    | .some (.halt o)  => pure o
    | .some (.cont c') => runToHalt c' n

private def check (desc : String) (o : Outcome) (expected : Outcome) : IO Unit := do
  if o != expected then
    throw (IO.userError s!"step test {desc}: expected {repr expected} got {repr o}")

private def runStepTests : IO Unit := do
  -- helper: build a simple env from scalar pairs
  let mkEnv (pairs : List (String × Value)) : Env :=
    { scalars := Std.HashMap.ofList (pairs.map (fun (n, v) => (n, .some v))) }

  -- max2(1, 2): ite-false (1 >= 2 = 0) → ret y = 2
  let max2Body : List CStmt :=
    [.ite (.binop ">=" (.var "x") (.var "y"))
          [.ret (.some (.var "x"))]
          (.some [.ret (.some (.var "y"))])]
  let max2Cfg12 : Config := { cont := .seq max2Body .stop, env := mkEnv [("x", vi32 1), ("y", vi32 2)], calls := [] }
  -- assert step 1: ite-false, step 2: ret y
  match step? max2Cfg12 with
  | .some (.cont cfg1) =>
    match step? cfg1 with
    | .some (.halt o) => check "max2(1,2)" o (.done (.some (vi32 2)))
    | other => throw (IO.userError s!"max2(1,2) step2: unexpected {repr other}")
  | other => throw (IO.userError s!"max2(1,2) step1: unexpected {repr other}")
  IO.println "step test max2(1,2): ok"

  -- max2(3, 2): ite-true (3 >= 2 = 1) → ret x = 3
  let max2Cfg32 : Config := { cont := .seq max2Body .stop, env := mkEnv [("x", vi32 3), ("y", vi32 2)], calls := [] }
  check "max2(3,2)" (← runToHalt max2Cfg32 10) (.done (.some (vi32 3)))
  IO.println "step test max2(3,2): ok"

  -- abs_i(-5): ite-true (-5 < 0), ret -(-5) = 5
  let absBody : List CStmt :=
    [.ite (.binop "<" (.var "x") (.intlit 0 .dec ""))
          [.ret (.some (.unop "-" (.var "x")))]
          .none,
     .ret (.some (.var "x"))]
  let absCfg : Config := { cont := .seq absBody .stop, env := mkEnv [("x", vi32 (-5))], calls := [] }
  check "abs_i(-5)" (← runToHalt absCfg 10) (.done (.some (vi32 5)))
  IO.println "step test abs_i(-5): ok"

  -- abs_i(3): ite-false, ret x = 3
  let absCfg3 : Config := { cont := .seq absBody .stop, env := mkEnv [("x", vi32 3)], calls := [] }
  check "abs_i(3)" (← runToHalt absCfg3 10) (.done (.some (vi32 3)))
  IO.println "step test abs_i(3): ok"

  -- clamp01(5): decl r, ite false (5 < 0), ite true (5 > 1), assign r=1, ret r=1
  let clamp01Body : List CStmt :=
    [.decl "r" (.scalar ⟨true, .int_⟩ false) .none,
     .ite (.binop "<" (.var "x") (.intlit 0 .dec ""))
          [.assign "=" (.var "r") (.intlit 0 .dec "")]
          (.some [.ite (.binop ">" (.var "x") (.intlit 1 .dec ""))
                       [.assign "=" (.var "r") (.intlit 1 .dec "")]
                       (.some [.assign "=" (.var "r") (.var "x")])]),
     .ret (.some (.var "r"))]
  let clamp01Cfg5 : Config := { cont := .seq clamp01Body .stop, env := mkEnv [("x", vi32 5)], calls := [] }
  check "clamp01(5)" (← runToHalt clamp01Cfg5 20) (.done (.some (vi32 1)))
  IO.println "step test clamp01(5): ok"

  -- clamp01(0): r = 0 (no branch taken for < or >, assign r = x = 0)
  let clamp01Cfg0 : Config := { cont := .seq clamp01Body .stop, env := mkEnv [("x", vi32 0)], calls := [] }
  check "clamp01(0)" (← runToHalt clamp01Cfg0 20) (.done (.some (vi32 0)))
  IO.println "step test clamp01(0): ok"

  -- decl without init then read → trapped uninitRead
  let uninitBody : List CStmt :=
    [.decl "y" (.scalar ⟨true, .int_⟩ false) .none, .ret (.some (.var "y"))]
  let uninitCfg : Config := { cont := .seq uninitBody .stop, env := { scalars := ∅ }, calls := [] }
  check "uninit-read" (← runToHalt uninitCfg 10) (.trapped (.uninitRead "y"))
  IO.println "step test uninit-read: ok"

  -- assign to undeclared name → trapped unboundVar
  let unboundBody : List CStmt :=
    [.assign "=" (.var "z") (.intlit 1 .dec "")]
  let unboundCfg : Config := { cont := .seq unboundBody .stop, env := { scalars := ∅ }, calls := [] }
  check "unbound-var" (← runToHalt unboundCfg 10) (.trapped (.unboundVar "z"))
  IO.println "step test unbound-var: ok"

  -- division by zero in assign rhs → trapped divByZero
  let divzeroBody : List CStmt :=
    [.decl "x" (.scalar ⟨true, .int_⟩ false) (.some (.intlit 0 .dec "")),
     .decl "r" (.scalar ⟨true, .int_⟩ false) .none,
     .assign "=" (.var "r") (.binop "/" (.intlit 1 .dec "") (.var "x"))]
  let divzeroCfg : Config := { cont := .seq divzeroBody .stop, env := { scalars := ∅ }, calls := [] }
  check "div-by-zero" (← runToHalt divzeroCfg 10) (.trapped .divByZero)
  IO.println "step test div-by-zero: ok"

  -- whl(1) with empty body runs forever: outOfFuel under small fuel (not stuck)
  let infloopCfg : Config := {
    cont  := .seq [.whl (.intlit 1 .dec "") []] .stop
    env   := { scalars := ∅ }
    calls := []
  }
  match run infloopCfg 5 with
  | .outOfFuel _ => IO.println "whl(1) no break: outOfFuel ok"
  | r            => throw (IO.userError s!"whl(1) no break: expected .outOfFuel, got {repr r}")

  -- whl: count from 0 to 3; exits when i reaches 3, returns done(.int32 3)
  let whlCountBody : List CStmt := [
    .decl "i" (.scalar ⟨true, .int_⟩ false) (.some (.intlit 0 .dec "")),
    .whl (.binop "<" (.var "i") (.intlit 3 .dec ""))
         [.assign "=" (.var "i") (.binop "+" (.var "i") (.intlit 1 .dec ""))],
    .ret (.some (.var "i"))
  ]
  let whlCountCfg : Config := {
    cont  := .seq whlCountBody .stop
    env   := { scalars := ∅ }
    calls := []
  }
  check "whl count to 3" (← runToHalt whlCountCfg 50) (.done (.some (vi32 3)))
  IO.println "whl count to 3: ok"

  -- whl(1) with if-guarded brk (effectful-condition shape the elaborator emits)
  -- while(1) { if (x < 3) { x = x + 1; } else { brk; } }; starts x=0, exits with x=3
  let whlBrkCfg : Config := {
    cont := .seq [
      .decl "x" (.scalar ⟨true, .int_⟩ false) (.some (.intlit 0 .dec "")),
      .whl (.intlit 1 .dec "") [
        .ite (.binop "<" (.var "x") (.intlit 3 .dec ""))
             [.assign "=" (.var "x") (.binop "+" (.var "x") (.intlit 1 .dec ""))]
             (.some [.brk])
      ],
      .ret (.some (.var "x"))
    ] .stop
    env   := { scalars := ∅ }
    calls := []
  }
  check "whl(1) if-guarded brk" (← runToHalt whlBrkCfg 50) (.done (.some (vi32 3)))
  IO.println "whl(1) if-guarded brk: ok"

  -- brk nested inside ite inside whl exits the whl, not just the ite
  -- while(1) { if (1) { brk } }; exits immediately, returns 0
  let brkInIteCfg : Config := {
    cont := .seq [
      .decl "r" (.scalar ⟨true, .int_⟩ false) (.some (.intlit 0 .dec "")),
      .whl (.intlit 1 .dec "") [
        .ite (.intlit 1 .dec "") [.brk] .none
      ],
      .ret (.some (.var "r"))
    ] .stop
    env   := { scalars := ∅ }
    calls := []
  }
  check "brk in ite in whl" (← runToHalt brkInIteCfg 20) (.done (.some (vi32 0)))
  IO.println "brk in ite in whl: ok"

  IO.println "all step? tests passed"

-- stuck-freedom: every corpus program reaches .done on its first baseline input
-- (not .stuck, not .outOfFuel, not .trapped)
private def runStuckFreedomTests : IO Unit := do
  let names ← corpusNames
  for name in names do
    let prog ← parseGolden name
    let vp ← ofExcept (fullPipeline prog |>.mapError (fun e => s!"stuck-free {name}: {repr e}"))
    let entry ← match vp.prog.functions.find? (·.name == name) with
      | some f => pure f
      | none   => throw (IO.userError s!"stuck-free {name}: no function named {name}")
    let args ← firstBaselineArgs name entry.params
    match runProgram vp name args 100000 with
    | .error e         => throw (IO.userError s!"stuck-free {name}: init error {repr e}")
    | .ok (.done _)      => IO.println s!"stuck-free {name}: done ok"
    | .ok (.stuck _)     => throw (IO.userError s!"stuck-free {name}: unexpected .stuck")
    | .ok (.outOfFuel _) => throw (IO.userError s!"stuck-free {name}: unexpected .outOfFuel")
    | .ok (.outOfMemory _) => throw (IO.userError s!"stuck-free {name}: unexpected .outOfMemory")
    | .ok (.exited s)    => throw (IO.userError s!"stuck-free {name}: unexpected .exited {s}")
    | .ok (.trapped t _) => throw (IO.userError s!"stuck-free {name}: unexpected .trapped {repr t}")
  IO.println s!"stuck-freedom: all {names.length} done ok"

-- a program's result as its baseline line gives it (mirrors LeanDiff.lean's
-- encodeResult)
private def encodeResultLocal (s : Int) (io : IOState) : String :=
  let esc (bs : List UInt8) := String.join (bs.map fun b =>
    if b == 92 then "\\\\"
    else if 32 ≤ b && b ≤ 126 && b != 59 then String.singleton (Char.ofNat b.toNat)
    else "\\x" ++ String.ofList ((Nat.toDigits 16 (b.toNat + 256)).drop 1))
  s!"rc={s % 256};out={esc io.out};err={esc io.err}"

-- program-level corpus programs: each golden's round trip and validate, and
-- each DEFINED vector, run as main with its argv and stdin, gives its
-- baseline's result line in both modes, with no trap and no leak in
-- detection mode
private def runPrograms : IO Unit := do
  for name in ← programNames do
    let v0 ← parseGolden name
    let v1 : CProgram ← ofExcept (Lean.fromJson? (Lean.toJson v0))
    if !(stripLocsProgram v0 == v1) then
      throw (IO.userError s!"program {name}: structural round-trip failed")
    if let .error le := validate v0 then
      throw (IO.userError s!"program {name}: validate failed: {repr le.err}")
    let vp ← ofExcept (fullPipeline v0 |>.mapError (fun e => s!"program {name}: {repr e}"))
    let some f := vp.prog.functions.find? (·.name == "main")
      | throw (IO.userError s!"program {name}: no main")
    for line in (← IO.FS.readFile s!"bench/baseline/{name}.txt").splitOn "\n" do
      if line.isEmpty || line.startsWith "#" then continue
      let [path, want] := line.splitOn "\t"
        | throw (IO.userError s!"program {name}: bad baseline line {line}")
      let j ← ofExcept (Lean.Json.parse (← IO.FS.readFile path))
      if (j.getObjVal? "env").toOption.isSome then
        throw (IO.userError s!"program {name}: {path}: env is not supported")
      let argv ← ofExcept (j.getObjValAs? (List String) "argv")
      let stdin ← ofExcept (j.getObjValAs? String "stdin")
      for d in [false, true] do
        let c ← ofExcept (initConfig vp "main" (mainArgs f argv) d stdin.toUTF8.toList
          |>.mapError (fun e => s!"program {name}: {path}: {repr e}"))
        let (_, r, o) := runObs c {} 100000
        let got := match exitStatus r with
          | some s => encodeResultLocal s o.io
          | none   => renderResult v0.file r vp.prog.structs
        if got != want then
          throw (IO.userError s!"program {name}: {path} detect={d}: expected {want}, got {got}")
        if d && ((r matches .trapped _ _) || !o.leaks.isEmpty) then
          throw (IO.userError s!"program {name}: {path}: detection mode: {repr r}, leaks {repr o.leaks}")
    IO.println s!"program {name}: every vector agrees in both modes"
  IO.println "programs: every vector of every program-level corpus program agrees with its baseline, in both modes"

-- trap-path differential: three scalar programs that trigger defined trap outcomes
-- native C behavior for these inputs is undefined; the Lean semantics deliberately
-- traps with an explicit constructor instead
private def runTrapTests : IO Unit := do
  let mkEnv (pairs : List (String × Value)) : Env :=
    { scalars := Std.HashMap.ofList (pairs.map (fun (n, v) => (n, .some v))) }

  -- 1. division by zero: 5 / x with x = 0 → .trapped .divByZero
  let divzeroBody : List CStmt :=
    [.ret (.some (.binop "/" (.intlit 5 .dec "") (.var "x")))]
  let divzeroCfg : Config := {
    cont  := .seq divzeroBody .stop
    env   := mkEnv [("x", vi32 0)]
    calls := [] }
  check "trap div-by-zero" (← runToHalt divzeroCfg 10) (.trapped .divByZero)
  IO.println "trap test div-by-zero: ok"

  -- 2. INT_MIN / -1 signed overflow → .trapped .divOverflow
  let i32Min : Value := vi32 (-2147483648)
  let divoverBody : List CStmt :=
    [.ret (.some (.binop "/" (.var "a") (.var "b")))]
  let divoverCfg : Config := {
    cont  := .seq divoverBody .stop
    env   := mkEnv [("a", i32Min), ("b", vi32 (-1))]
    calls := [] }
  check "trap div-overflow" (← runToHalt divoverCfg 10) (.trapped .divOverflow)
  IO.println "trap test div-overflow (INT_MIN / -1): ok"

  -- 3. modulo by zero: 5 % x with x = 0 → .trapped .modByZero
  let modzeroBody : List CStmt :=
    [.ret (.some (.binop "%" (.intlit 5 .dec "") (.var "x")))]
  let modzeroCfg : Config := {
    cont  := .seq modzeroBody .stop
    env   := mkEnv [("x", vi32 0)]
    calls := [] }
  check "trap mod-by-zero" (← runToHalt modzeroCfg 10) (.trapped .modByZero)
  IO.println "trap test mod-by-zero: ok"

  -- 4. array read at index == len → .trapped (.indexOOB "a" 2 2)
  let arrReadOOBBody : List CStmt :=
    [.ret (.some (.index (.var "a") (.intlit 2 .dec "")))]
  let (envA, memA) := arrObj [10, 20]
  let arrReadOOBCfg : Config := {
    cont   := .seq arrReadOOBBody .stop
    env    := envA
    mem    := memA
    calls  := [] }
  check "trap arr-read-oob-at-len"
    (← runToHalt arrReadOOBCfg 10) (.trapped (.indexOOB "a" 2 2))
  IO.println "trap test arr-read-oob (index==len): ok"

  -- 5. array read at index == -1 → .trapped (.indexOOB "a" (-1) 2)
  let arrReadNegBody : List CStmt :=
    [.ret (.some (.index (.var "a") (.intlit (-1) .dec "")))]
  let arrReadNegCfg : Config := {
    cont   := .seq arrReadNegBody .stop
    env    := envA
    mem    := memA
    calls  := [] }
  check "trap arr-read-neg"
    (← runToHalt arrReadNegCfg 10) (.trapped (.indexOOB "a" (-1) 2))
  IO.println "trap test arr-read-oob (index==-1): ok"

  -- 6. array write at index == len → .trapped (.indexOOB "a" 2 2)
  let arrWriteOOBBody : List CStmt :=
    [.assign "=" (.index (.var "a") (.intlit 2 .dec "")) (.intlit 99 .dec ""),
     .ret (.some (.intlit 0 .dec ""))]
  let arrWriteOOBCfg : Config := {
    cont   := .seq arrWriteOOBBody .stop
    env    := envA
    mem    := memA
    calls  := [] }
  check "trap arr-write-oob-at-len"
    (← runToHalt arrWriteOOBCfg 10) (.trapped (.indexOOB "a" 2 2))
  IO.println "trap test arr-write-oob (index==len): ok"

  -- 7. int 1 << (long long)40: count checked against the promoted left
  -- operand's width (32), not the long long count operand's width (64)
  let shiftWidthBody : List CStmt :=
    [.ret (.some (.binop "<<" (.var "x") (.var "n")))]
  let shiftWidthCfg : Config := {
    cont  := .seq shiftWidthBody .stop
    env   := mkEnv [("x", vi32 1), ("n", vllong 40)]
    calls := [] }
  check "trap shift-overflow (int<<40 llong count)"
    (← runToHalt shiftWidthCfg 10) (.trapped .shiftOverflow)
  IO.println "trap test shift-overflow (int<<40 llong count): ok"

  IO.println "trap tests: all 7 ok"

-- call-family tests: verify call semantics including return, scalar isolation,
-- array aliasing, noReturnValue trap, and pow2sum differential correctness
private def runCallTests : IO Unit := do
  let _mkCfg (funcs : Std.HashMap String CFunc) (body : List CStmt)
      (scalars : List (String × Option Value)) : Config := {
    cont  := .seq body .stop
    env   := { scalars := Std.HashMap.ofList scalars }
    calls := []
    funcs }

  -- helper: build a minimal one-function program and run it
  let runFn (fns : List CFunc) (fn : String) (args : List Arg) : IO RunResult := do
    let prog : CProgram := { file := "t.c", functions := fns }
    let vp ← IO.ofExcept (validate prog |>.mapError (fun le => s!"validate: {repr le.err}"))
    match runProgram vp fn args 100000 with
    | .error e => throw (IO.userError s!"init error: {repr e}")
    | .ok r    => return r

  -- 1. pow2sum output correctness: pow2sum(n) = 2^(n+1)-1 via dowhile + calls
  let prog ← parseGolden "pow2sum"
  let elaborated := elabProg prog
  let vp ← IO.ofExcept (validate elaborated |>.mapError (fun le => s!"validate-elab: {repr le.err}"))
  let checkPow2 (n : Int) (expected : Int) : IO Unit := do
    let r := runProgram vp "pow2sum" [.scalar (vi32 n)] 100000
    match r with
    | .error e => throw (IO.userError s!"pow2sum({n}): init error {repr e}")
    | .ok (.done (.some (.int _ v))) =>
        if v ≠ expected then
          throw (IO.userError s!"pow2sum({n}): expected {expected}, got {v}")
    | .ok r => throw (IO.userError s!"pow2sum({n}): unexpected {repr r}")
  checkPow2 0  1
  checkPow2 1  1
  checkPow2 3  7
  checkPow2 5  31
  checkPow2 10 1023
  IO.println "call test pow2sum differential: ok"

  -- 2. scalar isolation: callee modifying its own param does not affect caller's variable
  -- double(x) { x = x + x; return x } — x in caller is unchanged
  let doubleFn : CFunc := {
    name := "double", ret := .scalar ⟨true, .int_⟩ false, params := [⟨"x", .scalar ⟨true, .int_⟩ false⟩],
    body := [.assign "=" (.var "x") (.binop "+" (.var "x") (.var "x")),
             .ret (.some (.var "x"))] }
  -- caller: decl a = 5; decl b = double(a); return a  (should be 5, not 10)
  let callerBody : List CStmt := [
    .decl "a" (.scalar ⟨true, .int_⟩ false) (.some (.intlit 5 .dec "")),
    .decl "b" (.scalar ⟨true, .int_⟩ false) (.some (.call "double" [.var "a"])),
    .ret (.some (.var "a")) ]
  let callerFn : CFunc := {
    name := "caller", ret := .scalar ⟨true, .int_⟩ false, params := [], body := callerBody }
  let r ← runFn [doubleFn, callerFn] "caller" []
  match r with
  | .done (.some (.int _ 5)) => IO.println "call test scalar isolation: ok"
  | _ => throw (IO.userError s!"call test scalar isolation: expected 5, got {repr r}")

  -- 3. noReturnValue trap: call a void-returning function in value position
  -- voidFn() { return; }   caller: decl x = voidFn()  → noReturnValue trap
  let voidFn : CFunc := {
    name := "voidFn", ret := .scalar ⟨true, .int_⟩ false, params := [],
    body := [.ret .none] }
  let callVoidBody : List CStmt := [
    .decl "x" (.scalar ⟨true, .int_⟩ false) (.some (.call "voidFn" [])),
    .ret (.some (.var "x")) ]
  let callVoidFn : CFunc := {
    name := "callVoidFn", ret := .scalar ⟨true, .int_⟩ false, params := [], body := callVoidBody }
  let r2 ← runFn [voidFn, callVoidFn] "callVoidFn" []
  match r2 with
  | .trapped (.noReturnValue "voidFn") _ => IO.println "call test noReturnValue trap: ok"
  | _ => throw (IO.userError s!"call test noReturnValue: expected trap, got {repr r2}")

  -- 4. unknownFunction trap via Config.funcs lookup (step? directly, no validation bypass)
  --    Build a raw Config with an empty funcs map and a call statement
  let rawCfg : Config := {
    cont  := .seq [.exprstmt (.call "missing" [])] .stop
    env   := { scalars := ∅ }
    calls := []
    funcs := ∅ }
  let r3 ← runToHalt rawCfg 10
  check "call test unknownFunction raw" r3 (.trapped (.unknownFunction "missing"))
  IO.println "call test unknownFunction trap (raw): ok"

  -- 5. recursive factorial: fact(n) calls fact(n-1); fact(5) = 120
  let factRec : CFunc := {
    name := "fact", ret := .scalar ⟨true, .int_⟩ false, params := [⟨"n", .scalar ⟨true, .int_⟩ false⟩],
    body := [.ite (.binop "==" (.var "n") (.intlit 0 .dec ""))
                 [.ret (.some (.intlit 1 .dec ""))]
                 (.some [.decl "__t" (.scalar ⟨true, .int_⟩ false) (.some (.call "fact" [.binop "-" (.var "n") (.intlit 1 .dec "")])),
                         .ret (.some (.binop "*" (.var "n") (.var "__t")))])] }
  let rFact ← runFn [factRec] "fact" [.scalar (vi32 5)]
  match rFact with
  | .done (.some (.int _ 120)) => IO.println "call test recursive fact(5)=120: ok"
  | _ => throw (IO.userError s!"call test recursive fact: expected 120, got {repr rFact}")

  -- 6. by-reference array write: setfirst writes a[0]=42 through its
  -- pointer parameter; the caller reads back a[0] from the same block
  let ip : CType := .ptr (.scalar ⟨true, .int_⟩ false) false
  let a0 : CExpr := .deref (.binop "+" (.var "a") (.intlit 0 .dec ""))
  let setfirstFn : CFunc := {
    name := "setfirst", ret := .scalar ⟨true, .int_⟩ false,
    params := [⟨"a", ip⟩, ⟨"len", .scalar ⟨true, .int_⟩ false⟩],
    body := [.assign "=" a0 (.intlit 42 .dec ""),
             .ret (.some (.intlit 0 .dec ""))] }
  let arrCallerFn : CFunc := {
    name := "arrCaller", ret := .scalar ⟨true, .int_⟩ false,
    params := [⟨"a", ip⟩, ⟨"len", .scalar ⟨true, .int_⟩ false⟩],
    body := [.exprstmt (.call "setfirst" [.var "a", .var "len"]),
             .ret (.some a0)] }
  let rArr ← runFn [setfirstFn, arrCallerFn] "arrCaller"
                   [.array #[vi32 10, vi32 20, vi32 30], .scalar (vi32 3)]
  match rArr with
  | .done (.some (.int _ 42)) => IO.println "call test array by-ref write a[0]=42: ok"
  | _ => throw (IO.userError s!"call test array by-ref: expected 42, got {repr rArr}")

  -- 7. deep recursion: countdown(n) calls countdown(n-1) until 0;
  --    fuel=5000 must yield outOfFuel (not stuck); fuel=1_000_000 must yield done
  let countdownFn : CFunc := {
    name := "countdown", ret := .scalar ⟨true, .int_⟩ false, params := [⟨"n", .scalar ⟨true, .int_⟩ false⟩],
    body := [.ite (.binop "==" (.var "n") (.intlit 0 .dec ""))
                 [.ret (.some (.intlit 0 .dec ""))]
                 (.some [.decl "__r" (.scalar ⟨true, .int_⟩ false) (.some (.call "countdown" [.binop "-" (.var "n") (.intlit 1 .dec "")])),
                         .ret (.some (.var "__r"))])] }
  let cdProg : CProgram := { file := "t.c", functions := [countdownFn] }
  let cdVp ← IO.ofExcept (validate cdProg |>.mapError (fun le => s!"validate countdown: {repr le.err}"))
  match runProgram cdVp "countdown" [.scalar (vi32 10000)] 5000 with
  | .error e     => throw (IO.userError s!"call test deep recursion init: {repr e}")
  | .ok (.outOfFuel _) => IO.println "call test deep recursion outOfFuel: ok"
  | .ok r        => throw (IO.userError s!"call test deep recursion low fuel: expected outOfFuel, got {repr r}")
  match runProgram cdVp "countdown" [.scalar (vi32 10000)] 1000000 with
  | .error e          => throw (IO.userError s!"call test deep recursion init: {repr e}")
  | .ok (.done _)     => IO.println "call test deep recursion done: ok"
  | .ok r             => throw (IO.userError s!"call test deep recursion high fuel: expected done, got {repr r}")

  -- 8. call from within while: sum of fact(i) for i in 0..3 = 1+1+2+6 = 10
  let sumFactsFn : CFunc := {
    name := "sumFacts", ret := .scalar ⟨true, .int_⟩ false, params := [],
    body := [
      .decl "sum" (.scalar ⟨true, .int_⟩ false) (.some (.intlit 0 .dec "")),
      .decl "i"   (.scalar ⟨true, .int_⟩ false) (.some (.intlit 0 .dec "")),
      .whl (.binop "<=" (.var "i") (.intlit 3 .dec "")) [
        .decl "__t" (.scalar ⟨true, .int_⟩ false) (.some (.call "fact" [.var "i"])),
        .assign "=" (.var "sum") (.binop "+" (.var "sum") (.var "__t")),
        .assign "=" (.var "i")   (.binop "+" (.var "i")   (.intlit 1 .dec ""))
      ],
      .ret (.some (.var "sum")) ] }
  let rSum ← runFn [factRec, sumFactsFn] "sumFacts" []
  match rSum with
  | .done (.some (.int _ 10)) => IO.println "call test call-in-while sum(fact 0..3)=10: ok"
  | _ => throw (IO.userError s!"call test call-in-while: expected 10, got {repr rSum}")

  IO.println "call tests: all ok"

-- ── source location tests (a–f) ──────────────────────────────────────────────────────────

-- a. trap location: codeLoc-wrapped statement sets curLoc; trap renderResult shows file:line:col
private def runLocTestA : IO Unit := do
  let loc : Loc := { file := .some "test.c", line := 5, col := .some 3 }
  let f : CFunc := {
    name := "f", ret := .scalar ⟨true, .int_⟩ false, params := [],
    body := [.decl "r" (.scalar ⟨true, .int_⟩ false) .none,
             .codeLoc loc (.assign "=" (.var "r") (.binop "/" (.intlit 1 .dec "") (.intlit 0 .dec ""))),
             .ret (.some (.var "r"))] }
  let prog : CProgram := { file := "test.c", functions := [f] }
  let vp ← IO.ofExcept (validate prog |>.mapError (fun le => s!"validate: {repr le.err}"))
  match runProgram vp "f" [] 1000 with
  | .ok (.trapped .divByZero (.some l)) =>
    if l != loc then throw (IO.userError s!"loc test a: got loc {repr l}, expected {repr loc}")
    let s := renderResult prog.file (.trapped .divByZero (.some l))
    if !s.startsWith "test.c:5:3: " then
      throw (IO.userError s!"loc test a: bad prefix in {repr s}")
    IO.println "loc test a (trap location): ok"
  | .ok r => throw (IO.userError s!"loc test a: expected divByZero, got {repr r}")
  | .error e => throw (IO.userError s!"loc test a: init error {repr e}")

-- b. outOfFuel location: curLoc is set by codeLoc when fuel runs out in infinite loop
private def runLocTestB : IO Unit := do
  let loc : Loc := { file := .some "loop.c", line := 7, col := .some 1 }
  let f : CFunc := {
    name := "f", ret := .scalar ⟨true, .int_⟩ false, params := [],
    body := [.codeLoc loc (.whl (.intlit 1 .dec "") [])] }
  let prog : CProgram := { file := "loop.c", functions := [f] }
  let vp ← IO.ofExcept (validate prog |>.mapError (fun le => s!"validate: {repr le.err}"))
  match runProgram vp "f" [] 10 with
  | .ok (.outOfFuel (.some l)) =>
    if l.line != 7 then throw (IO.userError s!"loc test b: expected line 7, got {l.line}")
    let s := renderResult prog.file (.outOfFuel (.some l))
    if !s.startsWith "loop.c:7:1: " then
      throw (IO.userError s!"loc test b: bad prefix in {repr s}")
    IO.println "loc test b (outOfFuel location): ok"
  | .ok r => throw (IO.userError s!"loc test b: expected outOfFuel, got {repr r}")
  | .error e => throw (IO.userError s!"loc test b: init error {repr e}")

-- c. loop retest location: trapLoc at loop retest uses the stored loop-entry loc, not curLoc
-- body has its own codeLoc updating curLoc to bodyLoc; at retest, trap uses loopLoc
private def runLocTestC : IO Unit := do
  let loopLoc : Loc := { file := .some "t.c", line := 3, col := .some 1 }
  let bodyLoc : Loc := { file := .some "t.c", line := 4, col := .some 5 }
  -- while (1/x) { x = x-1 }; x starts at 1; after one body x=0; retest 1/0 → divByZero
  -- at retest, trapLoc returns the stored loopLoc, not bodyLoc
  let f : CFunc := {
    name := "f", ret := .scalar ⟨true, .int_⟩ false, params := [],
    body := [.decl "x" (.scalar ⟨true, .int_⟩ false) (.some (.intlit 1 .dec "")),
             .codeLoc loopLoc (.whl (.binop "/" (.intlit 1 .dec "") (.var "x")) [
               .codeLoc bodyLoc (.assign "=" (.var "x") (.binop "-" (.var "x") (.intlit 1 .dec "")))
             ])] }
  let prog : CProgram := { file := "t.c", functions := [f] }
  let vp ← IO.ofExcept (validate prog |>.mapError (fun le => s!"validate: {repr le.err}"))
  match runProgram vp "f" [] 1000 with
  | .ok (.trapped .divByZero (.some l)) =>
    if l != loopLoc then
      throw (IO.userError s!"loc test c: expected loopLoc {repr loopLoc}, got {repr l}")
    IO.println "loc test c (loop retest uses loop-entry loc): ok"
  | .ok r => throw (IO.userError s!"loc test c: expected divByZero, got {repr r}")
  | .error e => throw (IO.userError s!"loc test c: init error {repr e}")

-- d. noReturnValue: trap location is the caller's curLoc at the call site (callerLoc)
private def runLocTestD : IO Unit := do
  let callLoc : Loc := { file := .some "t.c", line := 10, col := .some 3 }
  let voidFn : CFunc := { name := "voidFn", ret := .scalar ⟨true, .int_⟩ false, params := [], body := [.ret .none] }
  let callerFn : CFunc := {
    name := "caller", ret := .scalar ⟨true, .int_⟩ false, params := [],
    body := [.codeLoc callLoc (.decl "x" (.scalar ⟨true, .int_⟩ false) (.some (.call "voidFn" []))),
             .ret (.some (.var "x"))] }
  let prog : CProgram := { file := "t.c", functions := [voidFn, callerFn] }
  let vp ← IO.ofExcept (validate prog |>.mapError (fun le => s!"validate: {repr le.err}"))
  match runProgram vp "caller" [] 1000 with
  | .ok (.trapped (.noReturnValue "voidFn") (.some l)) =>
    if l != callLoc then
      throw (IO.userError s!"loc test d: expected callLoc {repr callLoc}, got {repr l}")
    IO.println "loc test d (noReturnValue uses callerLoc): ok"
  | .ok r => throw (IO.userError s!"loc test d: expected noReturnValue trap, got {repr r}")
  | .error e => throw (IO.userError s!"loc test d: init error {repr e}")

-- e. invariance: stripping codeLoc nodes gives the same run outcome
-- (codeLoc only affects location fields, not value or trap)
private def runLocTestE : IO Unit := do
  let testCases : List (String × String × List Arg) :=
    [("abs_i", "abs_i", [.scalar (vi32 (-5))]),
     ("max2",  "max2",  [.scalar (vi32 3), .scalar (vi32 5)]),
     ("fact",  "fact",  [.scalar (vi32 5)])]
  for (name, fn, args) in testCases do
    let prog ← parseGolden name
    let r1 ← match validate prog with
      | .ok vp  => match runProgram vp fn args 100000 with
                   | .ok r   => pure r
                   | .error e => throw (IO.userError s!"loc test e: init error {repr e}")
      | .error le => throw (IO.userError s!"loc test e: validate error {repr le.err}")
    let progStripped := stripLocsProgram prog
    let r2 ← match validate progStripped with
      | .ok vp  => match runProgram vp fn args 100000 with
                   | .ok r   => pure r
                   | .error e => throw (IO.userError s!"loc test e: stripped init error {repr e}")
      | .error le => throw (IO.userError s!"loc test e: stripped validate error {repr le.err}")
    if !runResultEqIgnoreLoc r1 r2 then
      throw (IO.userError s!"loc test e: invariance failed for {name}: {repr r1} vs {repr r2}")
    IO.println s!"loc test e (invariance): {name} ok"
  IO.println "loc test e (invariance): all ok"

-- helper to read a location fixture JSON
private def readLocFixture (name : String) : IO CProgram := do
  let text ← IO.FS.readFile s!"tests/locations/{name}.json"
  ofExcept (Lean.Json.parse text >>= Lean.fromJson?)

-- fixture a: div_zero — divByZero in an assignment statement; trap at that statement's line
private def runLocFixtureA : IO Unit := do
  let prog ← readLocFixture "div_zero"
  let elaborated := elabProg prog
  let vp ← IO.ofExcept (validate elaborated |>.mapError (fun le => s!"fixture a validate: {repr le.err}"))
  match runProgram vp "f" [.scalar (vi32 0)] 1000 with
  | .ok (.trapped .divByZero (.some l)) =>
    if l.line != 3 then
      throw (IO.userError s!"fixture a: expected line 3, got {l.line}")
    -- the fixture's own locs carry no file (the frontend omits it when it
    -- matches the program's own file); rendered with the program's own
    -- file name, the result still starts with that file's name
    let s := renderResult prog.file (.trapped .divByZero (.some l))
    if !s.startsWith "div_zero.c:3:5: " then
      throw (IO.userError s!"fixture a: bad prefix in {repr s}")
    IO.println "fixture a (div_zero: divByZero at line 3): ok"
  | .ok r => throw (IO.userError s!"fixture a: expected divByZero, got {repr r}")
  | .error e => throw (IO.userError s!"fixture a: init error {repr e}")

-- fixture b: loop_retest — divByZero on re-test after body; trap uses loop-entry loc
private def runLocFixtureB : IO Unit := do
  let prog ← readLocFixture "loop_retest"
  let elaborated := elabProg prog
  let vp ← IO.ofExcept (validate elaborated |>.mapError (fun le => s!"fixture b validate: {repr le.err}"))
  match runProgram vp "f" [.scalar (vi32 1)] 1000 with
  | .ok (.trapped .divByZero (.some l)) =>
    if l.line != 2 then
      throw (IO.userError s!"fixture b: expected loop line 2, got {l.line}")
    IO.println "fixture b (loop_retest: divByZero at loop line 2): ok"
  | .ok r => throw (IO.userError s!"fixture b: expected divByZero, got {repr r}")
  | .error e => throw (IO.userError s!"fixture b: init error {repr e}")

-- fixture c: no_return — noReturnValue trap at the call site's line
private def runLocFixtureC : IO Unit := do
  let prog ← readLocFixture "no_return"
  let elaborated := elabProg prog
  let vp ← IO.ofExcept (validate elaborated |>.mapError (fun le => s!"fixture c validate: {repr le.err}"))
  match runProgram vp "caller" [] 1000 with
  | .ok (.trapped (.noReturnValue "voidFn") (.some l)) =>
    if l.line != 3 then
      throw (IO.userError s!"fixture c: expected line 3, got {l.line}")
    IO.println "fixture c (no_return: noReturnValue at line 3): ok"
  | .ok r => throw (IO.userError s!"fixture c: expected noReturnValue, got {repr r}")
  | .error e => throw (IO.userError s!"fixture c: init error {repr e}")

-- fixture d: temp_trap — trap in elaborator-created temp uses the surface statement's line
private def runLocFixtureD : IO Unit := do
  let prog ← readLocFixture "temp_trap"
  let elaborated := elabProg prog
  let vp ← IO.ofExcept (validate elaborated |>.mapError (fun le => s!"fixture d validate: {repr le.err}"))
  match runProgram vp "g" [.scalar (vi32 1), .scalar (vi32 0)] 1000 with
  | .ok (.trapped .divByZero (.some l)) =>
    if l.line != 4 then
      throw (IO.userError s!"fixture d: expected line 4, got {l.line}")
    IO.println "fixture d (temp_trap: divByZero at surface stmt line 4): ok"
  | .ok r => throw (IO.userError s!"fixture d: expected divByZero, got {repr r}")
  | .error e => throw (IO.userError s!"fixture d: init error {repr e}")

-- fixture e: unbound — validation error at the statement's line
private def runLocFixtureE : IO Unit := do
  let prog ← readLocFixture "unbound"
  match validate prog with
  | .error le =>
    match le.err with
    | .UnboundVar "x" "f" =>
      match le.loc with
      | .some l =>
        if l.line != 2 then
          throw (IO.userError s!"fixture e: expected line 2, got {l.line}")
        IO.println "fixture e (unbound: UnboundVar x at line 2): ok"
      | .none => throw (IO.userError "fixture e: expected loc, got none")
    | e => throw (IO.userError s!"fixture e: expected UnboundVar x f, got {repr e}")
  | .ok _ => throw (IO.userError "fixture e: expected validation error, got ok")

-- fixture f: fallthrough — every switch shape runs now, through fullPipeline:
-- f(1) falls from case 1 (no break) into case 2 (y=20); f(3) matches
-- neither case (no default), so y is never assigned and the return at
-- line 7 traps uninitRead
private def runLocFixtureF : IO Unit := do
  let prog ← readLocFixture "fallthrough"
  let vp ← IO.ofExcept (fullPipeline prog |>.mapError (fun e => s!"fixture f: {repr e}"))
  match runProgram vp "f" [.scalar (vi32 1)] 1000 with
  | .ok (.done (.some (.int _ 20))) => IO.println "fixture f (fallthrough): f(1)=20 ok"
  | .ok r => throw (IO.userError s!"fixture f: f(1): expected done 20, got {repr r}")
  | .error e => throw (IO.userError s!"fixture f: f(1): init error {repr e}")
  match runProgram vp "f" [.scalar (vi32 3)] 1000 with
  | .ok (.trapped (.uninitRead "y") (.some l)) =>
    if l.line != 7 then
      throw (IO.userError s!"fixture f: f(3): expected line 7, got {l.line}")
    IO.println "fixture f (fallthrough): f(3) traps uninitRead y at line 7 ok"
  | .ok r => throw (IO.userError s!"fixture f: f(3): expected uninitRead y, got {repr r}")
  | .error e => throw (IO.userError s!"fixture f: f(3): init error {repr e}")

-- fixture g: for_step_trap — divByZero in the for-step expression; trap at step's line,
-- not the body's last statement's line.  d=0 causes 10/d to trap on the first step.
private def runLocFixtureG : IO Unit := do
  let prog ← readLocFixture "for_step_trap"
  let elaborated := elabProg prog
  let vp ← IO.ofExcept (validate elaborated |>.mapError (fun le => s!"fixture g validate: {repr le.err}"))
  match runProgram vp "f" [.scalar (vi32 3), .scalar (vi32 0)] 1000 with
  | .ok (.trapped .divByZero (.some l)) =>
    if l.line != 4 then
      throw (IO.userError s!"fixture g: expected step line 4, got {l.line}")
    if l.line == 5 then
      throw (IO.userError "fixture g: trap incorrectly attributed to body (line 5)")
    IO.println "fixture g (for_step_trap: divByZero at step line 4): ok"
  | .ok r => throw (IO.userError s!"fixture g: expected divByZero, got {repr r}")
  | .error e => throw (IO.userError s!"fixture g: init error {repr e}")

-- fixture h: switch_prelabel — a declaration before a switch's first case
-- label is in scope in every case but its own position is never reached
-- (C11 6.8.4.2p7); f(0) matches case 0, so the leading "int i = 4" never
-- runs and i is read uninitialized; f(1) matches no case, so the default
-- (not the leading case) returns 1
private def runLocFixtureH : IO Unit := do
  let prog ← readLocFixture "switch_prelabel"
  let vp ← IO.ofExcept (fullPipeline prog |>.mapError (fun e => s!"fixture h: {repr e}"))
  match runProgram vp "f" [.scalar (vi32 0)] 1000 with
  | .ok (.trapped (.uninitRead "i") (.some l)) =>
    if l.line != 4 then
      throw (IO.userError s!"fixture h: f(0): expected line 4, got {l.line}")
    IO.println "fixture h (switch_prelabel): f(0) traps uninitRead i at line 4 ok"
  | .ok r => throw (IO.userError s!"fixture h: f(0): expected uninitRead i, got {repr r}")
  | .error e => throw (IO.userError s!"fixture h: f(0): init error {repr e}")
  match runProgram vp "f" [.scalar (vi32 1)] 1000 with
  | .ok (.done (.some (.int _ 1))) => IO.println "fixture h (switch_prelabel): f(1)=1 ok"
  | .ok r => throw (IO.userError s!"fixture h: f(1): expected done 1, got {repr r}")
  | .error e => throw (IO.userError s!"fixture h: f(1): init error {repr e}")

-- fixture i: ptr_traps — a dereference traps on null, on an object whose
-- block or loop iteration or switch ended or whose function returned, a
-- store on a const object through a cast pointer, and a return of
-- never-written bytes; the same functions run to a value otherwise
private def runLocFixtureI : IO Unit := do
  let prog ← readLocFixture "ptr_traps"
  let vp ← IO.ofExcept (fullPipeline prog |>.mapError (fun e => s!"fixture i: {repr e}"))
  let traps : List (String × Int × Trap × Nat) :=
    [("null_deref", 0, .nullDeref, 4), ("after_scope", 3, .deadDeref, 12),
     ("after_return", 3, .deadDeref, 21), ("const_write", 3, .constWrite, 26),
     ("uninit", 0, .indetUse, 33), ("after_switch", 1, .deadDeref, 43),
     ("in_loop", 3, .deadDeref, 51)]
  for (fn, a, t, line) in traps do
    match runProgram vp fn [.scalar (vi32 a)] 1000 with
    | .ok (.trapped t' (.some l)) =>
      if t' != t || l.line != line then
        throw (IO.userError s!"fixture i: {fn}({a}): expected {repr t} at line {line}, got {repr t'} at line {l.line}")
    | .ok r => throw (IO.userError s!"fixture i: {fn}({a}): expected {repr t}, got {repr r}")
    | .error e => throw (IO.userError s!"fixture i: {fn}({a}): init error {repr e}")
  let dones : List (String × Int × Int) :=
    [("null_deref", 4, 4), ("uninit", 6, 6), ("after_switch", 2, 2), ("in_loop", 1, 0)]
  for (fn, a, v) in dones do
    match runProgram vp fn [.scalar (vi32 a)] 1000 with
    | .ok (.done (.some (.int _ v'))) =>
      if v' != v then throw (IO.userError s!"fixture i: {fn}({a}): expected {v}, got {v'}")
    | .ok r => throw (IO.userError s!"fixture i: {fn}({a}): expected done {v}, got {repr r}")
    | .error e => throw (IO.userError s!"fixture i: {fn}({a}): init error {repr e}")
  IO.println "fixture i (ptr_traps): 7 traps at their lines, 4 runs to a value ok"

-- fixture j: indet — an indeterminate value traps where it decides a
-- condition, computes an address, divides, or crosses a call (cases 1-16),
-- and is copied and computed with otherwise (17-24); tests/oracle/indet.c
-- runs the same f under clang's memory sanitizer
private def runLocFixtureJ : IO Unit := do
  let prog ← readLocFixture "indet"
  let vp ← IO.ofExcept (fullPipeline prog |>.mapError (fun e => s!"fixture j: {repr e}"))
  let run (k : Nat) :=
    runProgram vp "f" [.array #[vi32 1, vi32 2, vi32 3, vi32 4], .scalar (vi32 4), .scalar (vi32 k)] 1000
  -- case k is on line 16 + k; case 16 traps at ret_indet's return, line 8
  for k in List.range' 1 16 do
    let line := if k == 16 then 8 else 16 + k
    match run k with
    | .ok (.trapped .indetUse (.some l)) =>
      if l.line != line then
        throw (IO.userError s!"fixture j: f({k}): expected Trap.indetUse at line {line}, got line {l.line}")
    | .ok r => throw (IO.userError s!"fixture j: f({k}): expected Trap.indetUse, got {repr r}")
    | .error e => throw (IO.userError s!"fixture j: f({k}): init error {repr e}")
  for k in List.range' 17 8 do
    match run k with
    | .ok (.done (.some (.int _ 4))) => pure ()
    | .ok r => throw (IO.userError s!"fixture j: f({k}): expected done 4, got {repr r}")
    | .error e => throw (IO.userError s!"fixture j: f({k}): init error {repr e}")
  IO.println "fixture j (indet): 16 traps at their lines, 8 runs to a value ok"

-- run a C source text's f through the front end and the pipeline
private def runSrc (src : String) (args : List Arg) (detect : Bool := false) : IO RunResult := do
  let path := "/tmp/lean_run_src.c"
  IO.FS.writeFile path (src ++ "\n")
  let fe ← IO.Process.output { cmd := "python3", args := #["frontend/c_to_json.py", path] }
  let prog : CProgram ← ofExcept (do (Lean.fromJson? (← Lean.Json.parse fe.stdout) : Except String CProgram))
  let vp ← IO.ofExcept (fullPipeline prog |>.mapError (fun e => s!"runSrc: {repr e}"))
  IO.ofExcept (runProgram vp "f" args 10000 detect |>.mapError (fun e => s!"runSrc: {repr e}"))

-- run several named files' f: written to a fresh directory, the .c ones
-- given to the front end in order as one program
private def runSrcs (files : List (String × String)) (args : List Arg) (detect : Bool := false) :
    IO RunResult := do
  let dir := "/tmp/lean_run_srcs"
  if ← System.FilePath.pathExists dir then IO.FS.removeDirAll dir
  IO.FS.createDirAll dir
  for (name, src) in files do IO.FS.writeFile s!"{dir}/{name}" (src ++ "\n")
  let cs := files.filterMap fun (n, _) => if n.endsWith ".c" then some s!"{dir}/{n}" else none
  let fe ← IO.Process.output { cmd := "python3", args := #["frontend/c_to_json.py"] ++ cs.toArray }
  if fe.exitCode != 0 then throw (IO.userError s!"runSrcs: {fe.stderr}")
  let prog : CProgram ← ofExcept (do (Lean.fromJson? (← Lean.Json.parse fe.stdout) : Except String CProgram))
  let vp ← IO.ofExcept (fullPipeline prog |>.mapError (fun e => s!"runSrcs: {repr e}"))
  IO.ofExcept (runProgram vp "f" args 10000 detect |>.mapError (fun e => s!"runSrcs: {repr e}"))

-- runSrc fed stdin, through runObs: the result and the run's trace
private def runSrcIO (src : String) (args : List Arg) (stdin : List UInt8) (detect : Bool := false) :
    IO (RunResult × IOState) := do
  let path := "/tmp/lean_run_src.c"
  IO.FS.writeFile path (src ++ "\n")
  let fe ← IO.Process.output { cmd := "python3", args := #["frontend/c_to_json.py", path] }
  let prog : CProgram ← ofExcept (do (Lean.fromJson? (← Lean.Json.parse fe.stdout) : Except String CProgram))
  let vp ← IO.ofExcept (fullPipeline prog |>.mapError (fun e => s!"runSrcIO: {repr e}"))
  let c ← IO.ofExcept (initConfig vp "f" args detect stdin |>.mapError (fun e => s!"runSrcIO: {repr e}"))
  let (_, r, o) := runObs c {} 10000
  return (r, o.io)

-- runSrcIO for a program: main run with mainArgs and stdin, through
-- runObs: the result and the observer
private def runMainSrc (src : String) (argv : List String) (stdin : List UInt8) (detect : Bool := false) :
    IO (RunResult × Obs) := do
  let path := "/tmp/lean_run_src.c"
  IO.FS.writeFile path (src ++ "\n")
  let fe ← IO.Process.output { cmd := "python3", args := #["frontend/c_to_json.py", path] }
  if fe.exitCode != 0 then throw (IO.userError s!"runMainSrc: {fe.stderr}")
  let prog : CProgram ← ofExcept (do (Lean.fromJson? (← Lean.Json.parse fe.stdout) : Except String CProgram))
  let vp ← IO.ofExcept (fullPipeline prog |>.mapError (fun e => s!"runMainSrc: {repr e}"))
  let some f := vp.prog.functions.find? (·.name == "main") | throw (IO.userError "runMainSrc: no main")
  let c ← IO.ofExcept (initConfig vp "main" (mainArgs f argv) detect stdin |>.mapError (fun e => s!"runMainSrc: {repr e}"))
  let (_, r, o) := runObs c {} 10000
  return (r, o)

-- fixture k: arrays as objects (tests/locations/arrays.c); case k of f is on
-- line 31 + k, and case 6 traps in row, on line 9
private def runLocFixtureK : IO Unit := do
  let prog ← readLocFixture "arrays"
  let vp ← IO.ofExcept (fullPipeline prog |>.mapError (fun e => s!"fixture k: {repr e}"))
  let traps : List (Nat × Trap) := [
    (1, .indexOOB "a" 3 3), (2, .indexOOB "a" 2 2), (3, .indexOOB "a" (-1) 3), (4, .ptrArithOOB),
    (5, .oobDeref), (6, .oobDeref), (7, .indexOOB "v" 4 3), (8, .indetUse), (9, .deadPtrUse),
    (10, .deadDeref), (18, .oobDeref), (21, .crossObjectPtrOp), (22, .crossObjectPtrOp),
    (23, .crossObjectPtrOp), (24, .crossObjectPtrOp), (25, .deadPtrUse), (26, .deadPtrUse),
    (27, .deadPtrUse), (28, .deadPtrUse), (29, .deadPtrUse), (30, .deadPtrUse), (31, .deadPtrUse),
    (36, .deadPtrUse), (37, .deadPtrUse), (38, .deadPtrUse), (39, .deadPtrUse), (40, .deadPtrUse),
    (41, .deadPtrUse)]
  for (k, t) in traps do
    let line := if k == 6 then 9 else 31 + k
    match runProgram vp "f" [.scalar (vi32 k)] 10000 with
    | .ok (.trapped t' (.some l)) =>
      if t' != t || l.line != line then
        throw (IO.userError s!"fixture k: f({k}): expected {repr t} at line {line}, got {repr t'} at line {l.line}")
    | .ok r => throw (IO.userError s!"fixture k: f({k}): expected {repr t}, got {repr r}")
    | .error e => throw (IO.userError s!"fixture k: f({k}): init error {repr e}")
  let runs : List (Nat × Int) :=
    [(11, 6), (12, 20), (13, 4), (14, 8), (15, 30), (16, 12), (17, 2), (19, 2), (20, 9),
     (32, 112), (33, 12), (34, 1), (35, 3)]
  for (k, v) in runs do
    match runProgram vp "f" [.scalar (vi32 k)] 10000 with
    | .ok (.done (.some (.int _ v'))) =>
      if v' != v then throw (IO.userError s!"fixture k: f({k}): expected {v}, got {v'}")
    | .ok r => throw (IO.userError s!"fixture k: f({k}): expected {v}, got {repr r}")
    | .error e => throw (IO.userError s!"fixture k: f({k}): init error {repr e}")
  -- a const array is read-only once declared (C11 6.7.3p9); an object over
  -- 16 MiB ends the run, a resource limit (no native stack holds one)
  match ← runSrc "int f(int k) { const int c[2]; int *q = (int *)c; q[0] = k; return 0; }" [.scalar (vi32 1)] with
  | .trapped .constWrite _ => pure ()
  | r => throw (IO.userError s!"fixture k: const array: expected constWrite, got {repr r}")
  -- *p for a pointer to an array requires the array in a live block
  match ← runSrc "int f(int k) { int (*p)[5] = 0; int *q = &(*p)[k]; return q != 0; }" [.scalar (vi32 1)] with
  | .trapped .nullDeref _ => pure ()
  | r => throw (IO.userError s!"fixture k: null pointer to an array: expected nullDeref, got {repr r}")
  match ← runSrc "int f(int k) { char big[16777217]; big[0] = 1; return big[0] + k; }" [.scalar (vi32 1)] with
  | .outOfMemory _ => pure ()
  | r => throw (IO.userError s!"fixture k: 16 MiB object: expected outOfMemory, got {repr r}")
  IO.println "fixture k (arrays): 28 traps at their lines, 13 runs to a value, three limits ok"

-- sizeof's operand is typed, never evaluated (C11 6.5.3.4p2): no increment,
-- no call, no trap from a null pointer or an index past the array
private def runSizeofChecks : IO Unit := do
  let src := "int g(int v) { return 1 / v; } " ++
    "int f(int k) { int a[3][5]; int (*p)[5] = 0; int x = k; " ++
    "long n = sizeof(x++) + sizeof *p + sizeof a[k + 9] + sizeof a / sizeof a[0][0] " ++
    "+ sizeof g(0) + sizeof(int[3]) + _Alignof(short[4]); return x * 1000 + (int)n; }"
  match ← runSrc src [.scalar (vi32 7)] with
  | .done (some (.int _ 7077)) => IO.println "sizeof: operands typed, not evaluated, ok"
  | r => throw (IO.userError s!"sizeof: expected 7077, got {repr r}")

-- sizeof e of an object, a member, a literal and an array of unknown size
-- by its list is an integer constant expression (C11 6.6p6) in each of
-- the seven positions, with gcc's and clang's values in both modes; a
-- false assertion, a duplicate label and an incomplete operand rejected
private def runSizeofConsts : IO Unit := do
  let src := "#include <stddef.h>\n" ++
    "static int t[] = {3, 1, 4, 1, 5, 9};\n" ++
    "static long g;\n" ++
    "struct P { char c; long v; short s[sizeof t / sizeof t[0]]; };\n" ++
    "struct B { unsigned lo : sizeof g; unsigned hi : sizeof \"abc\"; };\n" ++
    "enum { N = sizeof t / sizeof t[0], M = sizeof g * 2 };\n" ++
    "_Static_assert(sizeof t == 24, \"t\");\n" ++
    "int f(int k) {\n" ++
    "  struct P p = {0};\n" ++
    "  long x = k;\n" ++
    "  char buf[sizeof x + sizeof k];\n" ++
    "  int d[8] = {[sizeof p.c] = 7, [sizeof \"hello\" + 1] = 9};\n" ++
    "  struct B b = {0};\n" ++
    "  _Static_assert(sizeof p.s == 12, \"s\");\n" ++
    "  b.hi = 15;\n" ++
    "  switch (k) {\n" ++
    "  case sizeof x: return (int)sizeof buf;\n" ++
    "  case sizeof p.v + sizeof k: return d[1];\n" ++
    "  case sizeof \"ab\": return d[7];\n" ++
    "  case sizeof t / sizeof t[0]: return N + M;\n" ++
    "  case sizeof k: return (int)offsetof(struct P, s[sizeof x - 3]);\n" ++
    "  default: return (int)b.hi + (int)offsetof(struct P, s[sizeof p.c]) + (int)g + t[0];\n" ++
    "  }\n" ++
    "}\n"
  let runs : List (Int × Int) := [(0, 36), (3, 9), (4, 26), (6, 22), (8, 12), (12, 7)]
  for (k, v) in runs do
    for d in [false, true] do
      match ← runSrc src [.scalar (vi32 k)] d with
      | .done (some (.int _ v')) =>
        if v' != v then throw (IO.userError s!"sizeof consts: f({k}) detect={d}: expected {v}, got {v'}")
      | r => throw (IO.userError s!"sizeof consts: f({k}) detect={d}: expected {v}, got {repr r}")
  -- against gcc and clang, as runIo's
  let tmpDir := "/tmp/lean_sizeof_consts"
  let _ ← IO.Process.output { cmd := "mkdir", args := #["-p", tmpDir] }
  IO.FS.writeFile s!"{tmpDir}/t.c" ("#include <stdio.h>\n#include <stdlib.h>\n" ++ src ++
    "int main(int argc, char **argv) {\n    (void)argc;\n    printf(\"%d\\n\", f(atoi(argv[1])));\n" ++
    "    return 0;\n}\n")
  for (cc, name) in [("/usr/bin/gcc", "gcc"), ("/usr/bin/clang", "clang")] do
    if !(← System.FilePath.pathExists cc) then
      throw (IO.userError s!"sizeof consts: compiler not found: {cc}")
    for opt in ["-O0", "-O2"] do
      let bin := s!"{tmpDir}/t_{name}{opt}"
      let out ← IO.Process.output { cmd := cc, args :=
        #["-std=c11", "-Wall", "-Wextra", "-Werror", opt, "-o", bin, s!"{tmpDir}/t.c"] }
      if out.exitCode != 0 then
        throw (IO.userError s!"sizeof consts: {name} {opt} compile failed:\n{out.stderr}")
      for (k, v) in runs do
        let r ← IO.Process.output { cmd := bin, args := #[toString k] }
        if r.exitCode != 0 || r.stdout != s!"{v}\n" then
          throw (IO.userError s!"sizeof consts: f({k}): lean={v} {name} {opt}={repr r.stdout} rc {r.exitCode}")
  let path := "/tmp/lean_sizeof_consts.c"
  let check (src : String) : IO (Except String (Except PipelineError ValidatedProgram)) := do
    IO.FS.writeFile path (src ++ "\n")
    let fe ← IO.Process.output { cmd := "python3", args := #["frontend/c_to_json.py", path] }
    if fe.exitCode != 0 then return .error fe.stderr
    return (do (Lean.fromJson? (← Lean.Json.parse fe.stdout) : Except String CProgram)).map fullPipeline
  match ← check "int f(int k) { long x = k; _Static_assert(sizeof x == 4, \"x\"); return (int)x; }" with
  | .ok (.error (.typeError _ (.StaticAssert _))) => pure ()
  | r => throw (IO.userError s!"sizeof consts: false assertion: expected StaticAssert, got {repr (r.map (·.map (·.prog.file)))}")
  match ← check ("int f(int k) { int x = k; switch (k) { case sizeof x: return 1; case 4: return 2; } " ++
      "return x; }") with
  | .ok (.error (.typeError _ (.DuplicateCase 4))) => pure ()
  | r => throw (IO.userError s!"sizeof consts: duplicate label: expected DuplicateCase 4, got {repr (r.map (·.map (·.prog.file)))}")
  match ← check "int f(int k) { struct T *p; char b[sizeof *p]; (void)p; b[0] = 0; return k + b[0]; }" with
  | .error e =>
    if (e.splitOn "array length is not an integer constant expression").length < 2 then
      throw (IO.userError s!"sizeof consts: incomplete operand: wrong error {e}")
  | .ok _ => throw (IO.userError "sizeof consts: sizeof of an incomplete type in an array length read")
  IO.println ("sizeof consts: sizeof e of an object, a member, a literal and an array of unknown size by its " ++
    "initializer is an integer constant expression in array lengths, case labels, enumerator values, " ++
    "bit-field widths, static assertions, designators and offsetof, with the values gcc and clang give in " ++
    "both modes; a failing assertion StaticAssert, a duplicate label DuplicateCase, an operand of " ++
    "incomplete type rejected when read")

-- a chain of 24 arrays each sized by the two before it: each sizeof's
-- vars lists every object it depends on once, so the JSON stays under a
-- megabyte, with gcc's and clang's values in both modes; a defined and a
-- declared function's address, past a parameter of its name, and an open
-- compound literal fold too
private def runSizeofChain : IO Unit := do
  let n := 24
  let decls := String.join ((List.range n).map fun i =>
    if i < 2 then s!"char a{i}[1];\n" else s!"char a{i}[sizeof a{i - 1} + sizeof a{i - 2}];\n")
  let cases := String.join ((List.range n).map fun i => s!"  case {i}: return (int)sizeof a{i};\n")
  let src := decls ++ "int g(int);\n" ++
    "int h(int g) { char b[sizeof g]; return (int)sizeof b; }\n" ++
    "int f(int k) {\n" ++
    "  char p[sizeof &f + sizeof &g];\n" ++
    "  char q[sizeof (int[]){1, 2, 3}];\n" ++
    "  switch (k) {\n" ++ cases ++
    "  default: return (int)(sizeof p * 100 + sizeof q) + h(k);\n" ++
    "  }\n" ++
    "}\n" ++
    "int g(int v) { return v; }\n"
  let path := "/tmp/lean_sizeof_chain.c"
  IO.FS.writeFile path src
  let fe ← IO.Process.output { cmd := "python3", args := #["frontend/c_to_json.py", path] }
  if fe.exitCode != 0 then throw (IO.userError s!"sizeof chain: {fe.stderr}")
  if fe.stdout.length ≥ 1000000 then
    throw (IO.userError s!"sizeof chain: {fe.stdout.length} bytes of JSON")
  let runs : List (Int × Int) := [(0, 1), (1, 1), (2, 2), (12, 233), (23, 46368), (24, 1616)]
  for (k, v) in runs do
    match ← runSrc src [.scalar (vi32 k)] with
    | .done (some (.int _ v')) =>
      if v' != v then throw (IO.userError s!"sizeof chain: f({k}): expected {v}, got {v'}")
    | r => throw (IO.userError s!"sizeof chain: f({k}): expected {v}, got {repr r}")
  -- against gcc and clang, as runSizeofConsts'
  let tmpDir := "/tmp/lean_sizeof_chain"
  let _ ← IO.Process.output { cmd := "mkdir", args := #["-p", tmpDir] }
  IO.FS.writeFile s!"{tmpDir}/t.c" ("#include <stdio.h>\n#include <stdlib.h>\n" ++ src ++
    "int main(int argc, char **argv) {\n    (void)argc;\n    printf(\"%d\\n\", f(atoi(argv[1])));\n" ++
    "    return 0;\n}\n")
  for (cc, name) in [("/usr/bin/gcc", "gcc"), ("/usr/bin/clang", "clang")] do
    if !(← System.FilePath.pathExists cc) then
      throw (IO.userError s!"sizeof chain: compiler not found: {cc}")
    for opt in ["-O0", "-O2"] do
      let bin := s!"{tmpDir}/t_{name}{opt}"
      let out ← IO.Process.output { cmd := cc, args :=
        #["-std=c11", "-Wall", "-Wextra", "-Werror", opt, "-o", bin, s!"{tmpDir}/t.c"] }
      if out.exitCode != 0 then
        throw (IO.userError s!"sizeof chain: {name} {opt} compile failed:\n{out.stderr}")
      for (k, v) in runs do
        let r ← IO.Process.output { cmd := bin, args := #[toString k] }
        if r.exitCode != 0 || r.stdout != s!"{v}\n" then
          throw (IO.userError s!"sizeof chain: f({k}): lean={v} {name} {opt}={repr r.stdout} rc {r.exitCode}")
  IO.println ("sizeof chain: 24 arrays sized by the two before them in " ++
    s!"{fe.stdout.length} bytes of JSON, a function's address and an open compound literal, " ++
    "with the values gcc and clang give in both modes")

-- &=, |=, ^=, <<= and >>= (C11 6.5.16.2) on a narrow type, a long, an
-- element, a bit-field and in an expression, with gcc's and clang's values
-- in both modes; a shift's traps; a pointer or const target rejected
private def runCompoundBits : IO Unit := do
  let src := "struct S { unsigned a : 3; int b : 5; };\n" ++
    "int f(int k) {\n" ++
    "  unsigned char c = 0x81;\n" ++
    "  long l = 3;\n" ++
    "  unsigned m = 0644;\n" ++
    "  int r[3] = {16, 32, 64};\n" ++
    "  int i = 0;\n" ++
    "  struct S v = {5, -3};\n" ++
    "  signed char s = 100;\n" ++
    "  c <<= k % 4;\n" ++
    "  l <<= 30 + k;\n" ++
    "  m |= 0022;\n" ++
    "  m &= ~0044u;\n" ++
    "  m ^= (unsigned)k;\n" ++
    "  r[i++] >>= 2;\n" ++
    "  r[i] |= k;\n" ++
    "  v.a ^= k;\n" ++
    "  v.b &= 6;\n" ++
    "  s <<= 1;\n" ++
    "  i = (k ^= 5) + c;\n" ++
    "  return (int)(l >> 32) + (int)m + r[0] + r[1] + v.a + v.b + s + i + k;\n" ++
    "}\n"
  let runs : List (Int × Int) := [(0, 530), (1, 403), (3, 420), (9, 818)]
  for (k, v) in runs do
    for d in [false, true] do
      match ← runSrc src [.scalar (vi32 k)] d with
      | .done (some (.int _ v')) =>
        if v' != v then throw (IO.userError s!"compound bits: f({k}) detect={d}: expected {v}, got {v'}")
      | r => throw (IO.userError s!"compound bits: f({k}) detect={d}: expected {v}, got {repr r}")
  -- against gcc and clang, as runSizeofConsts'
  let tmpDir := "/tmp/lean_compound_bits"
  let _ ← IO.Process.output { cmd := "mkdir", args := #["-p", tmpDir] }
  IO.FS.writeFile s!"{tmpDir}/t.c" ("#include <stdio.h>\n#include <stdlib.h>\n" ++ src ++
    "int main(int argc, char **argv) {\n    (void)argc;\n    printf(\"%d\\n\", f(atoi(argv[1])));\n" ++
    "    return 0;\n}\n")
  for (cc, name) in [("/usr/bin/gcc", "gcc"), ("/usr/bin/clang", "clang")] do
    if !(← System.FilePath.pathExists cc) then
      throw (IO.userError s!"compound bits: compiler not found: {cc}")
    for opt in ["-O0", "-O2"] do
      let bin := s!"{tmpDir}/t_{name}{opt}"
      let out ← IO.Process.output { cmd := cc, args :=
        #["-std=c11", "-Wall", "-Wextra", "-Werror", opt, "-o", bin, s!"{tmpDir}/t.c"] }
      if out.exitCode != 0 then
        throw (IO.userError s!"compound bits: {name} {opt} compile failed:\n{out.stderr}")
      for (k, v) in runs do
        let r ← IO.Process.output { cmd := bin, args := #[toString k] }
        if r.exitCode != 0 || r.stdout != s!"{v}\n" then
          throw (IO.userError s!"compound bits: f({k}): lean={v} {name} {opt}={repr r.stdout} rc {r.exitCode}")
  -- 6.5.7p3, p4
  match ← runSrc "int f(int k) { int x = 2147483647; x <<= k; return x; }" [.scalar (vi32 1)] true with
  | .trapped .badLeftShift _ => pure ()
  | r => throw (IO.userError s!"compound bits: <<= past int: expected badLeftShift, got {repr r}")
  match ← runSrc "int f(int k) { int y = 1; y >>= k; return y; }" [.scalar (vi32 40)] with
  | .trapped .shiftOverflow _ => pure ()
  | r => throw (IO.userError s!"compound bits: >>= 40: expected shiftOverflow, got {repr r}")
  let path := "/tmp/lean_compound_bits.c"
  let check (src : String) : IO (Except String (Except PipelineError ValidatedProgram)) := do
    IO.FS.writeFile path (src ++ "\n")
    let fe ← IO.Process.output { cmd := "python3", args := #["frontend/c_to_json.py", path] }
    if fe.exitCode != 0 then return .error fe.stderr
    return (do (Lean.fromJson? (← Lean.Json.parse fe.stdout) : Except String CProgram)).map fullPipeline
  -- 6.5.16.2p2: integer operands only
  match ← check "int f(int *p) { p &= 1; return 0; }" with
  | .ok (.error (.typeError _ (.NotScalar _))) => pure ()
  | r => throw (IO.userError s!"compound bits: p &= 1: expected NotScalar, got {repr (r.map (·.map (·.prog.file)))}")
  match ← check "int f(int k) { const int c = 3; c |= k; return c; }" with
  | .ok (.error (.validation ⟨_, .AssignToConst _ _⟩)) => pure ()
  | r => throw (IO.userError s!"compound bits: const |=: expected AssignToConst, got {repr (r.map (·.map (·.prog.file)))}")
  IO.println ("compound bits: &=, |=, ^=, <<= and >>= give gcc's and clang's values in both modes; " ++
    "badLeftShift and shiftOverflow trapped; a pointer operand NotScalar, a const target AssignToConst")

-- one undefined program per trap class (tests/locations/trap_classes.c):
-- every Trap constructor is either reached by its input k, with exactly
-- that trap, or listed as one no validated program reaches
private def trapInput : Trap → Option Int
  | .divByZero => some 1 | .modByZero => some 2 | .shiftOverflow => some 3
  | .divOverflow => some 4 | .indexOOB _ _ _ => some 5 | .uninitRead _ => some 6
  | .nullDeref => some 7 | .deadDeref => some 8 | .oobDeref => some 9
  | .constWrite => some 10 | .indetUse => some 11 | .ptrArithOOB => some 12
  | .deadPtrUse => some 13 | .crossObjectPtrOp => some 14 | .noReturnValue _ => some 15
  | .signedOverflow => some 16 | .badLeftShift => some 17 | .unsequenced => some 20
  | .literalWrite => some 21 | .misaligned => some 22 | .invalidBool => some 23
  | .addrTruncated => some 24 | .aliasViolation => some 25
  -- rejected before a run: validate (unboundVar, unknownFunction,
  -- unknownLabel), core form (notCore), the type checker
  -- (unrepresentableLiteral)
  | .unboundVar _ | .notCore _ | .unknownFunction _ | .unknownLabel _
  | .unrepresentableLiteral _ _ _ => none
  -- reached by runHeapOps instead: trap_classes.c cannot declare the
  -- allocation functions without moving the lines tests/crun_test.sh pins
  | .doubleFree | .invalidFree | .mallocIndet | .reallocIndet => none
  -- reached by runFnPtrs instead
  | .badFnCall => none
  -- reached by runNoProto instead
  | .argCount _ | .argType _ => none
  -- reached by runIo instead
  | .badStream => none
  -- reached by runPrintf instead
  | .fmtArg => none
  -- reached by runScanf instead
  | .scanRange => none
  -- reached by runStrSearch instead
  | .nullArg => none
  -- reached by runStrCopy instead
  | .arrayArg => none
  -- reached by runStrCopy instead
  | .overlap => none
  -- reached by runCtype instead
  | .ctypeArg => none
  -- reached by runStrto instead
  | .convRange => none
  -- reached by runFltConv instead
  | .floatRange => none
  -- reached by runAbort instead
  | .aborted => none

private def runTrapClasses : IO Unit := do
  let src ← IO.FS.readFile "tests/locations/trap_classes.c"
  let traps : List Trap := [.divByZero, .modByZero, .shiftOverflow, .divOverflow,
    .indexOOB "a" 5 3, .uninitRead "u", .nullDeref, .deadDeref, .oobDeref, .constWrite,
    .indetUse, .ptrArithOOB, .deadPtrUse, .crossObjectPtrOp, .noReturnValue "fall",
    .signedOverflow, .badLeftShift, .unsequenced, .literalWrite, .misaligned, .invalidBool,
    .addrTruncated, .aliasViolation]
  for t in traps do
    let some k := trapInput t | throw (IO.userError s!"trap classes: {repr t} has no input")
    -- detection mode: signedOverflow, badLeftShift, misaligned,
    -- addrTruncated and aliasViolation exist only there, and it changes no
    -- other trap
    match ← runSrc src [.scalar (vi32 k)] true with
    | .trapped t' _ =>
      if t' != t then throw (IO.userError s!"trap classes: f({k}): expected {repr t}, got {repr t'}")
    | r => throw (IO.userError s!"trap classes: f({k}): expected {repr t}, got {repr r}")
  -- the other half of J.2's left-shift entry: a result outside the type
  match ← runSrc src [.scalar (vi32 18)] true with
  | .trapped .badLeftShift _ => pure ()
  | r => throw (IO.userError s!"trap classes: f(18): expected Trap.badLeftShift, got {repr r}")
  -- the alias check defers to the access's own trap (effTypeOk, Eval.lean):
  -- f(26) reads one past an array's end, f(27) reads a dead object through
  -- short *, f(28) and f(29) read and write a long at the array's last
  -- element, starting inside the block and running past its end, each with
  -- the same trap in both modes
  for (k, t) in [((26 : Int), Trap.oobDeref), (27, .deadDeref), (28, .oobDeref),
      (29, .oobDeref)] do
    for d in [false, true] do
      match ← runSrc src [.scalar (vi32 k)] d with
      | .trapped t' _ =>
        if t' != t then
          throw (IO.userError s!"trap classes: f({k}) detect={d}: expected {repr t}, got {repr t'}")
      | r => throw (IO.userError s!"trap classes: f({k}) detect={d}: expected {repr t}, got {repr r}")
  IO.println s!"trap classes: {traps.length} reached, each with its own trap, and four accesses whose own trap the alias check leaves"

-- docs/semantics.md §5.5 against Trap.j2 and j2Clause: one row per trap a
-- run can end with, its J.2 entries and their clauses, and no other row,
-- none for aborted, which is defined (7.22.4.1)
private def runUbTable : IO Unit := do
  let traps : List Trap := [.divByZero, .modByZero, .shiftOverflow, .divOverflow,
    .indexOOB "a" 5 3, .uninitRead "u", .nullDeref, .deadDeref, .oobDeref, .constWrite,
    .indetUse, .ptrArithOOB, .deadPtrUse, .crossObjectPtrOp, .noReturnValue "fall",
    .signedOverflow, .badLeftShift, .unsequenced, .literalWrite, .misaligned, .invalidBool,
    .addrTruncated, .aliasViolation, .doubleFree, .invalidFree, .mallocIndet, .reallocIndet,
    .badFnCall, .argCount "g", .argType "g", .badStream, .fmtArg, .scanRange, .nullArg, .arrayArg, .overlap, .ctypeArg, .convRange, .unboundVar "x",
    .floatRange, .aborted,
    .notCore "c", .unknownFunction "g", .unknownLabel "L", .unrepresentableLiteral 0 .dec ""]
  let name (t : Trap) := ((toString (repr t)).splitOn " ").head!.replace "Trap." ""
  let doc ← IO.FS.readFile "docs/semantics.md"
  let sec := ((doc.splitOn "## 5.5 Undefined behavior table").getD 1 "").splitOn "\n## " |>.head!
  let rows := sec.splitOn "\n" |>.filter (·.startsWith "| `") |>.map fun l =>
    (l.splitOn "|").map (·.trimAscii.toString)
  let want := traps.filter (!·.j2.isEmpty) |>.map fun t =>
    [s!"`{name t}`", ", ".intercalate (t.j2.map toString),
     "; ".intercalate (t.j2.map j2Clause |>.eraseDups)]
  let got := rows.map (·.drop 1 |>.take 3)
  if got != want then
    throw (IO.userError s!"ub table: docs/semantics.md §5.5 rows {got} differ from Trap.j2 {want}")
  IO.println s!"ub table: {got.length} traps, each with its J.2 entries and clauses"

-- the types of the snapshot temporaries a statement declares
private partial def snapTypes : CStmt → List CType
  | .decl x ty _ => if x.startsWith "__cs" then [ty] else []
  | .ite _ t e => (t ++ e.getD []).flatMap snapTypes
  | .whl _ b | .block b => b.flatMap snapTypes
  | .codeLoc _ s => snapTypes s
  | _ => []

-- the checks a statement makes, each as its entries
private partial def checks : CStmt → List (List (CExpr × Bool × CExpr))
  | .exprstmt (.unseq a b) => [a ++ b]
  | .ite _ t e => (t ++ e.getD []).flatMap checks
  | .whl _ b | .block b => b.flatMap checks
  | .codeLoc _ s => checks s
  | _ => []

-- C11 6.5p2 (tests/locations/unsequenced.c): each odd input traps
-- unsequenced on its line, each even one runs to the value gcc and clang
-- give, and the corpus programs' elaborations have exactly the snapshots,
-- and the checks without a call (6.5.2.2p10), the table lists
private def runUnseq : IO Unit := do
  let src ← IO.FS.readFile "tests/locations/unsequenced.c"
  for (k, line) in [(1, 32), (3, 34), (5, 10), (7, 38), (9, 40), (11, 42), (13, 44), (15, 46),
      (17, 48), (19, 50), (21, 52), (23, 54), (25, 56), (27, 58), (29, 60), (31, 62),
      (35, 66), (37, 68), (41, 72)] do
    match ← runSrc src [.scalar (vi32 k)] with
    | .trapped .unsequenced (some l) =>
      if l.line != line then
        throw (IO.userError s!"unsequenced: f({k}): expected line {line}, got {l.line}")
    | r => throw (IO.userError s!"unsequenced: f({k}): expected Trap.unsequenced, got {repr r}")
  for (k, v) in [(2, 2), (4, 4), (6, 19), (8, 8), (10, 11), (12, 16), (14, 14), (16, 5),
      (18, 1), (20, 6), (22, 8), (24, 22), (26, 9), (28, 10), (30, 10), (32, 2),
      (34, 34), (36, 36), (38, 3), (40, 40), (42, 5)] do
    match ← runSrc src [.scalar (vi32 k)] with
    | .done (some (.int _ v')) =>
      if v' != v then throw (IO.userError s!"unsequenced: f({k}): expected {v}, got {v'}")
    | r => throw (IO.userError s!"unsequenced: f({k}): expected {v}, got {repr r}")
  -- other traps the checks leave as they are: 33 divides by zero before an
  -- index out of range (a snapshot never traps first), 39's if with an
  -- empty body still evaluates its condition, and 43 reads one past an
  -- array (not an object, so no clash with the next one)
  for (k, t) in [(33, Trap.divByZero), (39, .divByZero), (43, .oobDeref)] do
    match ← runSrc src [.scalar (vi32 k)] with
    | .trapped t' _ => if t' != t then throw (IO.userError s!"unsequenced: f({k}): expected {repr t}, got {repr t'}")
    | r => throw (IO.userError s!"unsequenced: f({k}): expected {repr t}, got {repr r}")
  -- snapshots and checks without a call per corpus program, none elsewhere
  let want := [("buffer_grow", (2, 2)), ("char_trie", (3, 5)), ("vec_ops", (2, 4))]
  let names ← corpusNames
  for (name, _) in want do
    if !names.contains name then
      throw (IO.userError s!"unsequenced: {name} is not a corpus program")
  for name in names do
    let p := elabProg (← parseGolden name)
    let (ws, wc) := (want.lookup name).getD (0, 0)
    let s := (p.functions.flatMap (·.body.flatMap snapTypes)).length
    let c := ((p.functions.flatMap (·.body.flatMap checks)).filter fun c => !c.any (callEntry ·.2.2)).length
    if s != ws || c != wc || (ws == 0 && ((toString (repr p)).splitOn "__cs").length > 1) then
      throw (IO.userError s!"unsequenced: corpus program {name} has {s} snapshots and {c} checks without a call, expected {ws} and {wc}")
  -- a snapshot is a pointer, never an array (42 snapshots *a)
  let fe ← IO.Process.output { cmd := "python3", args := #["frontend/c_to_json.py", "tests/locations/unsequenced.c"] }
  let prog : CProgram ← ofExcept (do (Lean.fromJson? (← Lean.Json.parse fe.stdout) : Except String CProgram))
  if (elabProg prog).functions.any (·.body.any fun s => (snapTypes s).any fun
      | .array _ _ => true | _ => false) then
    throw (IO.userError "unsequenced: a snapshot has an array type")
  IO.println "unsequenced: 19 traps at their lines, 21 runs to a value, and the corpus's snapshots and checks without a call as listed"

-- C11 6.5.17p2 (tests/locations/comma_void.c): the comma's left operands
-- are evaluated though their values are unused, so f(0) divides by zero,
-- f(2) and f(-1) index out of range, on line 9; their values are reads,
-- so f(3) reads an element while a[0] is stored (6.5.2.4p2), on line 7,
-- and f(4) reads a[1] with no order against its store (6.5p2), on line 8;
-- f(1) gives 5
private def runCommaVoid : IO Unit := do
  let src ← IO.FS.readFile "tests/locations/comma_void.c"
  for (k, t, line) in [(0, Trap.divByZero, 9), (2, .indexOOB "a" 2 2, 9), (-1, .indexOOB "a" (-1) 2, 9),
      (3, .unsequenced, 7), (4, .unsequenced, 8)] do
    match ← runSrc src [.scalar (vi32 k)] with
    | .trapped t' (some l) =>
      if t' != t || l.line != line then
        throw (IO.userError s!"comma void: f({k}): expected {repr t} on line {line}, got {repr t'} on line {l.line}")
    | r => throw (IO.userError s!"comma void: f({k}): expected {repr t}, got {repr r}")
  match ← runSrc src [.scalar (vi32 1)] with
  | .done (some (.int _ 5)) => pure ()
  | r => throw (IO.userError s!"comma void: f(1): expected 5, got {repr r}")
  IO.println "comma void: left operands trap on their lines, f(1) gives 5"

-- C11 6.5.2.2p10 (tests/locations/call_order.c): f(k) notes, on its line,
-- the calls whose order its result can depend on: one writing what another
-- part of the expression reads or writes; none for reads only, different
-- objects, a call that did not run (7; 9's second time round, though it
-- wrote a[1] the first), or an array a call only takes the address of
-- (10); bf(0) notes seta, which stores the field read beside it, bf(1)
-- none, as seta stores another field of the byte; cp(k) a copy's bytes,
-- by name or through a pointer. In the corpus, only
-- stored_values's three assignments next to put, on every input
private def runCallOrder : IO Unit := do
  let notes (vp : ValidatedProgram) (fn : String) (args : List Arg) : IO (List (Nat × List String)) := do
    let c ← ofExcept (initConfig vp fn args false |>.mapError (fun e => s!"call order: {repr e}"))
    let (_, r, o) := runObs c {} 100000
    let .done _ := r | throw (IO.userError s!"call order: {fn}: {repr r}")
    pure (o.notes.map fun (l, cs) => ((l.map (·.line)).getD 0, cs))
  let fe ← IO.Process.output { cmd := "python3", args := #["frontend/c_to_json.py", "tests/locations/call_order.c"] }
  let prog : CProgram ← ofExcept (do (Lean.fromJson? (← Lean.Json.parse fe.stdout) : Except String CProgram))
  let vp ← ofExcept (fullPipeline prog |>.mapError (fun e => s!"call order: {repr e}"))
  for (k, want) in [(0, [(36, ["put", "put"])]), (1, [(37, ["put"])]), (2, []), (3, [(39, ["get", "pick"])]),
      (4, []), (5, [(40, ["put"])]), (6, [(41, ["put"])]), (7, []), (8, [(42, ["get", "put"])]), (9, []), (10, []),
      (11, []), (12, [(45, ["setv"])])] do
    let got ← notes vp "f" [.scalar (vi32 k)]
    if got != want then throw (IO.userError s!"call order: f({k}): expected {want}, got {got}")
  -- a bit-field a call stores, read beside it; another field of its byte is no note
  for (k, want) in [(0, [(56, ["seta"])]), (1, [])] do
    let got ← notes vp "bf" [.scalar (vi32 k)]
    if got != want then throw (IO.userError s!"call order: bf({k}): expected {want}, got {got}")
  -- a copy's footprint (ioFoot): the bytes it stores, read beside it, and
  -- the bytes it reads, stored beside it; none for reads only (2) or bytes
  -- past its store (8); through a pointer (9) as by name
  for (k, want) in [(0, [(66, ["memset"])]), (1, [(67, ["strcpy"])]), (2, []), (3, [(69, ["memcpy"])]),
      (4, [(70, ["memmove"])]), (5, [(71, ["strncpy"])]), (6, [(72, ["strcat"])]), (7, [(73, ["strncat"])]),
      (8, []), (9, [(75, ["ms"])])] do
    let got ← notes vp "cp" [.scalar (vi32 k)]
    if got != want then throw (IO.userError s!"call order: cp({k}): expected {want}, got {got}")
  -- x reached through an integer, by the check (f(11)) or by s's store
  -- (f(-11)): each is found in the memory its statement evaluates in, with
  -- that statement's own exposures (§5.13); gcc and clang give f(11) = 111
  let path := "/tmp/lean_call_order.c"
  IO.FS.writeFile path ("typedef unsigned long uintptr_t;\nint x;\nint g(void) { x = 2; return 1; }\n" ++
    "int s(void) { *(int *)(uintptr_t)&x = 2; return 1; }\n" ++
    "int f(int k) { x = k; if (k > 0) return *(int *)(uintptr_t)&x * 10 + g(); return x * 10 + s(); }\n")
  let fe ← IO.Process.output { cmd := "python3", args := #["frontend/c_to_json.py", path] }
  let prog : CProgram ← ofExcept (do (Lean.fromJson? (← Lean.Json.parse fe.stdout) : Except String CProgram))
  let rt ← ofExcept (fullPipeline prog |>.mapError (fun e => s!"call order: {repr e}"))
  for (k, want) in [(11, [(5, ["g"])]), (-11, [(5, ["s"])])] do
    let got ← notes rt "f" [.scalar (vi32 k)]
    if got != want then throw (IO.userError s!"call order: a round trip: f({k}): expected {want}, got {got}")
  let mut seen : List (String × Nat × List String) := []
  for name in ← corpusNames do
    let vp ← ofExcept (fullPipeline (← parseGolden name) |>.mapError (fun e => s!"call order {name}: {repr e}"))
    let some entry := vp.prog.functions.find? (·.name == name)
      | throw (IO.userError s!"call order: no function {name}")
    for line in (← IO.FS.readFile s!"bench/baseline/{name}.txt").splitOn "\n" do
      let line := line.trimAscii.toString
      if line.isEmpty || line.startsWith "#" then continue
      let inputStr := (line.splitOn "\t").head?.getD ""
      let tokens := (inputStr.split Char.isWhitespace).toList.map (·.toString) |>.filter (!·.isEmpty)
      let some args := parseArgsLocal entry.params tokens
        | throw (IO.userError s!"call order {name}: cannot parse input {inputStr}")
      let got ← notes vp name args
      if name == "stored_values" && got != [(30, ["put"]), (31, ["put"]), (33, ["put"])] then
        throw (IO.userError s!"call order: stored_values {inputStr}: {got}")
      seen := (got.map fun (l, cs) => (name, l, cs)).foldl (fun s x => if s.contains x then s else s ++ [x]) seen
  if seen != [("stored_values", 30, ["put"]), ("stored_values", 31, ["put"]), ("stored_values", 33, ["put"])] then
    throw (IO.userError s!"call order: corpus notes {seen}")
  IO.println "call order: f's notes on their lines, each copy's bytes by name and through a pointer, a check and a call reaching an object through an integer too; in the corpus only stored_values's three, on every input"

-- a loop's test (tests/locations/loop_test.c) runs before or after each
-- pass: from the second, what it traps or notes is at the loop's line, a
-- do loop's at its do; f(0)-f(4) and f(7) divide by zero there, f(5) and
-- f(6) note put once, there
private def runLoopTest : IO Unit := do
  let fe ← IO.Process.output { cmd := "python3", args := #["frontend/c_to_json.py", "tests/locations/loop_test.c"] }
  let prog : CProgram ← ofExcept (do (Lean.fromJson? (← Lean.Json.parse fe.stdout) : Except String CProgram))
  let vp ← ofExcept (fullPipeline prog |>.mapError (fun e => s!"loop test: {repr e}"))
  for (k, line) in [(0, 18), (1, 22), (2, 27), (3, 32), (4, 36), (7, 49)] do
    match runProgram vp "f" [.scalar (vi32 k)] 1000 with
    | .ok (.trapped .divByZero (some l)) =>
      if l.line != line then throw (IO.userError s!"loop test: f({k}): expected line {line}, got {l.line}")
    | r => throw (IO.userError s!"loop test: f({k}): expected divByZero, got {repr r}")
  for (k, line) in [(5, 40), (6, 44)] do
    let c ← ofExcept (initConfig vp "f" [.scalar (vi32 k)] false |>.mapError (fun e => s!"loop test: {repr e}"))
    let (_, r, o) := runObs c {} 1000
    let .done _ := r | throw (IO.userError s!"loop test: f({k}): {repr r}")
    let got := o.notes.map fun (l, cs) => ((l.map (·.line)).getD 0, cs)
    if got != [(line, ["put"])] then throw (IO.userError s!"loop test: f({k}): expected put on line {line}, got {got}")
  IO.println "loop test: a loop's test traps and notes at the loop's line on every pass"

-- labels (C11 6.8.1), goto (6.8.6.1), continue (6.8.6.2) and the null
-- statement (6.8.3) read from the front end, then checked by validate
private def runLabelChecks : IO Unit := do
  let path := "/tmp/lean_labels.c"
  let read (src : String) : IO CProgram := do
    IO.FS.writeFile path (src ++ "\n")
    let fe ← IO.Process.output { cmd := "python3", args := #["frontend/c_to_json.py", path] }
    if fe.exitCode ≠ 0 then throw (IO.userError s!"labels: {src}: front end: {fe.stderr}")
    ofExcept (do (Lean.fromJson? (← Lean.Json.parse fe.stdout) : Except String CProgram))
  let prog ← read "int f(int k) {\n  L1: L2: k++;\n  ;\n  while (k) { continue; }\n  goto L1;\n  out: ;\n  return k;\n}"
  match (prog.functions.map (·.body.map stripLocs) : List (List CStmt)) with
  | [[.label "L1", .label "L2", .exprstmt (.incdec _ _ (.var "k")), .whl _ [.contin], .goto "L1" 0,
      .label "out", .ret (some (.var "k"))]] => pure ()
  | b => throw (IO.userError s!"labels: imported body: {repr b}")
  let reject (src : String) (ok : ValidationError → Bool) (line : Nat) : IO Unit := do
    match validate (← read src) with
    | .error le =>
      if !ok le.err || (le.loc.map (·.line)) != some line then
        throw (IO.userError s!"labels: {src}: got {repr le.err} at {repr le.loc}")
    | .ok _ => throw (IO.userError s!"labels: {src}: accepted")
  -- at the second occurrence, as gcc reports it
  reject "int f(int k) {\n  L: k++;\n  L: return k;\n}"
    (fun | .DuplicateLabel "L" "f" => true | _ => false) 3
  reject "int f(int k) {\n  L: k++;\n  M: k++;\n  L: k++;\n  L: return k;\n}"
    (fun | .DuplicateLabel "L" "f" => true | _ => false) 4
  reject "int f(int k) {\n  L: k++;\n  while (k) {\n    k--;\n    L: ;\n  }\n  return k;\n}"
    (fun | .DuplicateLabel "L" "f" => true | _ => false) 5
  reject "int f(int k) {\n  if (k) goto out;\n  return k;\n}"
    (fun | .UnknownLabel "out" "f" => true | _ => false) 2
  reject "int f(int k) {\n  switch (k) {\n  case 1:\n    continue;\n  }\n  return k;\n}"
    (fun | .ContinueOutsideLoop "f" => true | _ => false) 4
  let ok ← read ("int f(int k) {\n  while (k) {\n    k--;\n    switch (k) { case 1: continue; }\n  }\n" ++
    "  for (; k < 3; k++) { if (k) continue; }\n  do { continue; } while (0);\n  return k;\n}")
  match validate ok with
  | .ok _ => pure ()
  | .error le => throw (IO.userError s!"labels: continue in a loop: {repr le.err} at {repr le.loc}")
  IO.println ("labels: read from the front end, each before its statement and a null statement as " ++
    "nothing; a label twice in a function, a goto to a label it does not have and a continue " ++
    "outside a loop rejected, each for its reason at its line")

-- goto (C11 6.8.6.1) to its label, with the lifetimes 6.2.4p6 and 6.8p3
-- give the blocks a jump leaves, keeps and enters, each in both modes
private def runGotoSteps : IO Unit := do
  let out := "int f(int k) { int r = 0; int *p = 0; while (1) { while (1) { int y = k; p = &y; " ++
    "r = 7; goto out; } } out: if (k) return *p; return r; }"
  let two := "int f(int k) { int n = 0; if (k) goto L; { int a[1] = {5}; L: n++; if (n < 3) goto L; " ++
    "return a[0] * 10 + n; } }"
  let cpass := "int f(int k) { int *p; if (k) goto L; const int a[2] = {1, 2}; L: p = (int *)a; p[0] = 3; " ++
    "return p[0]; }"
  let callee := "static int g(int n) { int s = 0; again: if (n <= 0) goto out; s += n; n--; goto again; " ++
    "out: return s; } int f(int k) { int t = 0; if (k) goto out; t = 100; out: return t + g(k + 3); }"
  let cases : List (String × Int × (RunResult → Bool)) := [
    -- over a declaration with an initializer: no value
    ("int f(int k) { goto L; int x = 1; L: return x + k; }", 0,
      fun | .trapped (.uninitRead "x") _ => true | _ => false),
    -- over one without: bound, so stored and read
    ("int f(int k) { goto L; int x; L: x = k + 1; return x; }", 4,
      fun | .done (some (.int _ 5)) => true | _ => false),
    -- a retry loop
    ("int f(int k) { int n = 0; again: n++; if (n < 3) goto again; return n + k; }", 0,
      fun | .done (some (.int _ 3)) => true | _ => false),
    -- out of two loops; a pointer to an object of the block it left is dead
    (out, 0, fun | .done (some (.int _ 7)) => true | _ => false),
    (out, 1, fun | .trapped .deadDeref _ => true | _ => false),
    -- into a loop body: the rest of it, then the test
    ("int f(int k) { int i = k; int s = 0; goto in; while (i < 3) { s += 10; in: s++; i++; } " ++
      "return s; }", 0,
      fun | .done (some (.int _ 23)) => true | _ => false),
    -- into a block past an array's initializer
    ("int f(int k) { goto in; { int a[2] = {1, 2}; in: return a[k]; } }", 0,
      fun | .trapped .indetUse _ => true | _ => false),
    -- into a block past a scalar's initializer: no value
    ("int f(int k) { goto in; { int x = 1; in: return x + k; } }", 0,
      fun | .trapped (.uninitRead "x") _ => true | _ => false),
    -- into a loop body past one
    ("int f(int k) { goto in; while (k < 3) { int y = 2; in: return y + k; } return 0; }", 0,
      fun | .trapped (.uninitRead "y") _ => true | _ => false),
    -- back over an object with an initializer: it runs again
    ("int f(int k) { int n = 0; int s = k; { back: ; int a[1] = {n}; s += a[0]; n++; " ++
      "if (n < 3) goto back; } return s; }", 0,
      fun | .done (some (.int _ 3)) => true | _ => false),
    -- back over one without: indeterminate again
    ("int f(int k) { int n = 0; { back: ; int a[1]; if (n) return a[0]; a[0] = k; n++; " ++
      "goto back; } }", 5,
      fun | .trapped .indetUse _ => true | _ => false),
    -- a block enclosing both ends keeps its object's address and value
    ("int f(int k) { int r = 0; int n = 0; { int x = k; int *p = &x; again: n++; " ++
      "{ int y = n; int *q = &y; if (*q < 2) goto again; } r = (p == &x) * 10 + *p; } return r; }", 5,
      fun | .done (some (.int _ 15)) => true | _ => false),
    -- from an if's then arm into its else arm
    ("int f(int k) { int r = 0; if (k) { r = 1; goto e; } else { r = 2; e: r += 10; } return r; }", 1,
      fun | .done (some (.int _ 11)) => true | _ => false),
    -- the goto's own number: from outside the block, then back inside it
    (two, 0, fun | .done (some (.int _ 53)) => true | _ => false),
    (two, 1, fun | .trapped .indetUse _ => true | _ => false),
    -- in a called function: its own body searched, not the entry's
    (callee, 0, fun | .done (some (.int _ 106)) => true | _ => false),
    (callee, 2, fun | .done (some (.int _ 15)) => true | _ => false),
    -- a const object a forward jump passes, or one in a block it enters,
    -- read-only as its declaration leaves it
    (cpass, 0, fun | .trapped .constWrite _ => true | _ => false),
    (cpass, 1, fun | .trapped .constWrite _ => true | _ => false),
    ("int f(int k) { goto L; { const int a[2] = {1, 2}; L: ; int *p = (int *)a; p[k] = 3; " ++
      "return p[k]; } }", 0,
      fun | .trapped .constWrite _ => true | _ => false)]
  for (src, k, ok) in cases do
    for d in [false, true] do
      let r ← runSrc src [.scalar (vi32 k)] d
      if !ok r then throw (IO.userError s!"goto: {src} f({k}) detect={d}: got {repr r}")
  -- a body without the label: step? itself traps
  let body : List CStmt := [.goto "L" 0, .ret (some (.intlit 0 .dec ""))]
  let fn : CFunc := { name := "g", ret := .scalar ⟨true, .int_⟩ false, params := [], body }
  let c : Config := { cont := .seq body .stop, env := { scalars := ∅ }, calls := [],
                      funcs := (∅ : Std.HashMap String CFunc).insert "g" fn, entry := "g" }
  match step? c with
  | some (.halt (.trapped (.unknownLabel "L"))) => pure ()
  | r => throw (IO.userError s!"goto: no label: got {repr r}")
  IO.println ("goto: jumps forward, backward, out of loops and blocks and into them reach their " ++
    "labels with the lifetimes C11 6.2.4p6 gives, a const object they pass read-only, each goto " ++
    "from its own position, and in a called function, in both modes; a goto whose label is not " ++
    "found traps unknownLabel")

-- continue as the goto C11 6.8.6.2p2 defines, and labels through the for,
-- do and switch lowerings: each body's elaboration, its values against
-- C's in both modes, and its render compiled
private def runJumpElab : IO Unit := do
  let path := "/tmp/lean_jumps.c"
  let cases : List (String × List (Int × Int) × (List CStmt → Bool)) := [
    -- continue in a for: the label before the step
    ("int f(int k){ int s = 0; for (int i = 0; i < k; i++) { if (i == 1) continue; s += i; } " ++
      "return s; }", [(4, 5)],
      fun | [_, _, .whl _ [.ite _ [.goto "__ct0" 0] none, _, .label "__ct0", _], _] => true | _ => false),
    -- in a while: at the body's end
    ("int f(int k){ int s = 0; while (k > 0) { k--; if (k == 2) continue; s += k; } return s; }",
      [(4, 4)],
      fun | [_, .whl _ [_, .ite _ [.goto "__ct0" 0] none, _, .label "__ct0"], _] => true | _ => false),
    -- in a do: before the test
    ("int f(int k){ int s = 0; do { k--; if (k == 2) continue; s += k; } while (k > 0); return s; }",
      [(4, 4), (3, 1)],
      fun | [_, .whl _ [_, .ite _ [.goto "__ct0" 0] none, _, .label "__ct0", .ite _ [] (some [.brk])], _] => true
          | _ => false),
    -- through a switch's while (1) to its loop
    ("int f(int k){ int s = 0; for (int i = 0; i < k; i++) { switch (i) { case 1: continue; " ++
      "default: s += i; } s += 10; } return s; }", [(4, 35)],
      fun | [_, _, .whl _ [_, _, _, .whl _ (.ite _ [.goto "__ct0" 0] none :: _), _, .label "__ct0", _], _] => true
          | _ => false),
    -- nested loops: each to its own
    ("int f(int k){ int s = 0; while (k > 0) { k--; for (int i = 0; i < k; i++) { if (i == 1) " ++
      "continue; s += i; } if (k == 1) continue; s += 100; } return s; }", [(4, 302)],
      fun | [_, .whl _ [_, _, .whl _ [.ite _ [.goto "__ct1" 0] none, _, .label "__ct1", _],
              .ite _ [.goto "__ct0" 1] none, _, .label "__ct0"], _] => true
          | _ => false),
    -- a label in a for, its block kept
    ("int f(int k){ int s = 0; for (int i = 0; i < 3; i++) { if (i == k) goto in; s += 1; " ++
      "in: s += 10; } return s; }", [(0, 32), (5, 33)],
      fun | [_, .block [_, .whl _ [.ite _ [.goto "in" 0] none, _, .label "in", _, _]], _] => true
          | _ => false),
    -- in a do
    ("int f(int k){ int s = 0; do { again: s++; if (s < k) goto again; } while (0); return s; }",
      [(3, 3)],
      fun | [_, .whl _ [.label "again", _, .ite _ [.goto "again" 0] none, .ite _ [] (some [.brk])], _] => true
          | _ => false),
    -- in a switch case, then its k: a jump in from before the switch
    -- falls through the later cases
    ("int f(int k){ int s = 0; if (k == 9) goto mid; switch (k) { case 0: s += 1; mid: s += 10; " ++
      "case 1: s += 100; } return s; }", [(9, 110), (0, 111), (1, 100)],
      fun | [_, _, .block [_, _, _, .whl _ [.ite _ [_, .label "mid", .assign "=" (.var "__ct1") (.intlit 1 _ _), _] none,
              _, .brk]], _] => true
          | _ => false),
    -- from one case back to an earlier one, then through the case between
    ("int f(int k){ int s = 0; int n = 0; switch (k) { case 0: back: s += 1; case 1: s += 10; " ++
      "break; case 2: s += 100; if (n++ < 1) goto back; } return s; }", [(2, 111), (0, 11), (1, 10)],
      fun | [_, _, .block [_, _, _, _, .whl _ (.ite _ [.label "back", .assign "=" (.var "__ct1") (.intlit 1 _ _), _] none :: _)],
              _] => true
          | _ => false),
    -- into an inner switch's case from outside both: both k set, or the
    -- run reads an unset one
    ("int f(int k){ int s = 0; if (k == 9) goto in; switch (k) { case 0: s += 1; switch (s) { " ++
      "case 5: s += 2; in: s += 10; case 6: s += 100; } case 1: s += 1000; } return s; }",
      [(9, 1110), (0, 1001)], fun _ => true),
    -- an unused label dropped
    ("int f(int k){ unused: k++; return k; }", [(1, 2)],
      fun | [.assign _ _ _, .ret _] => true | _ => false),
    -- a labeled block with no object stays a block
    ("int f(int k){ int s = 0; if (k) goto in; { int x = 1; s = x; in: s += 1; } return s; }",
      [(1, 1), (0, 2)],
      fun | [_, _, .block [_, _, .label "in", _], _] => true | _ => false),
    -- gotos numbered in order
    ("int f(int k){ if (k == 1) goto a; if (k == 2) goto b; goto c; a: k += 10; b: k += 100; " ++
      "c: return k; }", [(1, 111), (2, 102), (0, 0)],
      fun | [.ite _ [.goto "a" 0] none, .ite _ [.goto "b" 1] none, .goto "c" 2, .label "a", _, .label "b", _,
              .label "c", _] => true
          | _ => false)]
  for (src, runs, shape) in cases do
    IO.FS.writeFile path (src ++ "\n")
    let fe ← IO.Process.output { cmd := "python3", args := #["frontend/c_to_json.py", path] }
    let prog : CProgram ← ofExcept (do (Lean.fromJson? (← Lean.Json.parse fe.stdout) : Except String CProgram))
    let vp ← ofExcept (fullPipeline prog |>.mapError (fun e => s!"jumps: {src}: {repr e}"))
    let body := ((vp.prog.functions.find? (·.name == "f")).map (·.body.map stripLocs)).getD []
    if !shape body then throw (IO.userError s!"jumps: {src}: elaborates to {repr body}")
    for (k, v) in runs do
      for d in [false, true] do
        match runProgram vp "f" [.scalar (vi32 k)] 10000 d with
        | .ok (.done (some (.int _ v'))) =>
          if v' != v then throw (IO.userError s!"jumps: {src} f({k}) detect={d}: expected {v}, got {v'}")
        | r => throw (IO.userError s!"jumps: {src} f({k}) detect={d}: expected {v}, got {repr r}")
    IO.FS.writeFile "/tmp/lean_jumps_render.c" (render vp.prog)
    -- translation_validate.sh's flags for an elaborated render
    let cc ← IO.Process.output { cmd := "gcc", args := #["-std=c11", "-Wall", "-Wextra", "-Werror",
      "-Wno-unused-variable", "-c", "/tmp/lean_jumps_render.c", "-o", "/tmp/lean_jumps_render.o"] }
    if cc.exitCode != 0 then throw (IO.userError s!"jumps: {src}: rendered program does not compile: {cc.stderr}")
  IO.println ("jump elaboration: continue reaches its loop in for, while and do and through a switch; " ++
    "labels kept through every lowering, unused ones dropped; a jump into a switch case falls through; " ++
    "gotos numbered; the render compiles")

-- goto (tests/locations/goto.c): one case per jump shape. Cases 0 to 14,
-- 21 and 22 are the ones C defines: each gives the value gcc and clang
-- give at -O0 and -O2, in both modes. Cases 15 to 20 and 23 to 25 are the
-- ones the jumps leave undefined: 15 to 20 and 24 trap on their lines in
-- both modes, 23 and 25 are the deviation table's missed reports, their
-- values pinned. A native
-- build compiles them but main does not run them, since a native build may
-- do anything there
private def runGoto : IO Unit := do
  let fe ← IO.Process.output { cmd := "python3", args := #["frontend/c_to_json.py", "tests/locations/goto.c"] }
  let prog : CProgram ← ofExcept (do (Lean.fromJson? (← Lean.Json.parse fe.stdout) : Except String CProgram))
  let vp ← ofExcept (fullPipeline prog |>.mapError (fun e => s!"goto: {repr e}"))
  let run (k : Int) (d : Bool) := runProgram vp "f" [.scalar (vi32 k)] 10000 d
  let vals : List Int := [10137, 2687, 5243, 209, 8126, 1046, 418, 2308, 1110, 1111, 369, 66, 133, 11, 9, 5, 6]
  let ks : List Int := (List.range 15).map Int.ofNat ++ [21, 22]
  for (k, v) in ks.zip vals do
    for d in [false, true] do
      match run k d with
      | .ok (.done (some (.int _ v'))) =>
        if v' != v then throw (IO.userError s!"goto: f({k}) detect={d}: expected {v}, got {v'}")
      | r => throw (IO.userError s!"goto: f({k}) detect={d}: expected {v}, got {repr r}")
  -- a use C leaves undefined traps on its own line, in both modes
  for (k, t, line) in [((15 : Int), Trap.uninitRead "u", 227), (16, .deadDeref, 238),
      (17, .deadPtrUse, 249), (18, .indetUse, 258), (19, .indetUse, 267), (20, .indetUse, 277),
      (24, .uninitRead "w", 335)] do
    for d in [false, true] do
      match run k d with
      | .ok (.trapped t' (some l)) =>
        if t' != t || l.line != line then
          throw (IO.userError s!"goto: f({k}) detect={d}: expected {repr t} on line {line}, got {repr t'} on {l.line}")
      | r => throw (IO.userError s!"goto: f({k}) detect={d}: expected {repr t}, got {repr r}")
  -- the missed reports: the earlier pass's value, the value kept, in both modes
  for (k, v) in [((23 : Int), (55 : Int)), (25, 7)] do
    for d in [false, true] do
      match run k d with
      | .ok (.done (some (.int _ v'))) =>
        if v' != v then throw (IO.userError s!"goto: f({k}) detect={d}: expected {v}, got {v'}")
      | r => throw (IO.userError s!"goto: f({k}) detect={d}: expected {v}, got {repr r}")
  -- against gcc and clang, as runFnPtrs compares. the undefined cases are
  -- warnings by design, each off by the flag that names it: gcc's
  -- maybe-uninitialized (15, 16, 18, 19) and dangling-pointer (16, 17),
  -- clang's uninitialized (15)
  let src ← IO.FS.readFile "tests/locations/goto.c"
  let cSrc := "#include <stdio.h>\n" ++ src ++
    "int main(void) {\n" ++
    "    int ks[] = {" ++ ", ".intercalate (ks.map toString) ++ "};\n" ++
    s!"    for (int i = 0; i < {ks.length}; i++) printf(\"%d\\n\", f(ks[i]));\n" ++
    "    return 0;\n" ++
    "}\n"
  let tmpDir := "/tmp/lean_goto"
  let _ ← IO.Process.output { cmd := "mkdir", args := #["-p", tmpDir] }
  IO.FS.writeFile s!"{tmpDir}/t.c" cSrc
  let quiet := #["-Wno-maybe-uninitialized", "-Wno-dangling-pointer"]
  for (compilerPath, compilerName, off) in [("/usr/bin/gcc", "gcc", quiet),
      ("/usr/bin/clang", "clang", #["-Wno-uninitialized"])] do
    if !(← System.FilePath.pathExists compilerPath) then
      throw (IO.userError s!"goto: compiler not found: {compilerPath}")
    for opt in ["-O0", "-O2"] do
      let binFile := s!"{tmpDir}/t_{compilerName}{opt}"
      let cc ← IO.Process.output { cmd := compilerPath, args :=
        #["-std=c11", "-Wall", "-Wextra", "-Werror"] ++ off ++ #[opt, "-o", binFile, s!"{tmpDir}/t.c"] }
      if cc.exitCode != 0 then
        throw (IO.userError s!"goto: {compilerName} {opt} compile failed:\n{cc.stderr}")
      let r ← IO.Process.output { cmd := binFile, args := #[] }
      if r.exitCode != 0 then throw (IO.userError s!"goto: {compilerName} {opt} run failed")
      let cOut := r.stdout.splitOn "\n" |>.filter (!·.isEmpty)
      if cOut.length != vals.length then
        throw (IO.userError s!"goto: {compilerName} {opt}: got {cOut.length} lines, expected {vals.length}")
      for (k, (got, v)) in ks.zip (cOut.zip vals) do
        let .some nv := parseDecIntLocal got
          | throw (IO.userError s!"goto: {compilerName} {opt}: f({k}): unreadable {got}")
        if nv != v then
          throw (IO.userError s!"goto: f({k}): lean={v} {compilerName} {opt}={nv}")
  -- the elaborated program renders as C gcc compiles
  IO.FS.writeFile "/tmp/lean_goto_render.c" (render vp.prog)
  -- translation_validate.sh's flags for an elaborated render
  let rc ← IO.Process.output { cmd := "gcc", args := #["-std=c11", "-Wall", "-Wextra", "-Werror",
    "-Wno-unused-variable"] ++ quiet ++ #["-c", "/tmp/lean_goto_render.c", "-o", "/tmp/lean_goto_render.o"] }
  if rc.exitCode != 0 then
    throw (IO.userError s!"goto: rendered program does not compile: {rc.stderr}")
  IO.println ("goto fixture: each jump C defines gives gcc's and clang's value in both modes, a forward " ++
    "jump past a declaration already reached keeping its value; each one C leaves undefined traps on " ++
    "its line, a switch body entered again included, but the missed reports, their values pinned")

-- objects with static storage (tests/locations/statics.c): f(0) reads a
-- zero pointer, f(1) writes a const one; f(2)-f(5) give C's values. Then
-- static initializers that are not constants, or trap, are rejected
private def runStatics : IO Unit := do
  let fe ← IO.Process.output { cmd := "python3", args := #["frontend/c_to_json.py", "tests/locations/statics.c"] }
  let prog : CProgram ← ofExcept (do (Lean.fromJson? (← Lean.Json.parse fe.stdout) : Except String CProgram))
  let vp ← ofExcept (fullPipeline prog |>.mapError (fun e => s!"statics: {repr e}"))
  for (k, t, line) in [(0, Trap.nullDeref, 34), (1, Trap.constWrite, 37)] do
    match runProgram vp "f" [.scalar (vi32 k)] 1000 with
    | .ok (.trapped t' (some l)) =>
      if t' != t || l.line != line then
        throw (IO.userError s!"statics: f({k}): expected {repr t} on line {line}, got {repr t'} on {l.line}")
    | r => throw (IO.userError s!"statics: f({k}): expected {repr t}, got {repr r}")
  for (k, v) in [(2, 86), (3, 2), (4, 11), (5, 111)] do
    match runProgram vp "f" [.scalar (vi32 k)] 1000 with
    | .ok (.done (some (.int _ v'))) =>
      if v' != v then throw (IO.userError s!"statics: f({k}): expected {v}, got {v'}")
    | r => throw (IO.userError s!"statics: f({k}): expected {v}, got {repr r}")
  let path := "/tmp/lean_statics.c"
  for (src, want) in [
      ("int h = 1; int g = h; int f(void){ return g; }", "NotConstantInit \"g\""),
      ("int f(int x){ static int c = x; return c; }", "NotConstantInit \"c_1\""),
      ("int a[3]; int *p = &a[5]; int f(void){ return p != 0; }",
        "StaticInitTrap \"p\" (Trap.indexOOB \"a\" 5 3)"),
      ("int f; int f(void){ return 0; }", "DuplicateStatic \"f\""),
      ("int x = 2; long x; int f(void){ return x; }", "ConflictingTypes \"x\"")] do
    IO.FS.writeFile path (src ++ "\n")
    let fe ← IO.Process.output { cmd := "python3", args := #["frontend/c_to_json.py", path] }
    let prog : CProgram ← ofExcept (do (Lean.fromJson? (← Lean.Json.parse fe.stdout) : Except String CProgram))
    match fullPipeline prog with
    | .error e =>
      if ((toString (repr e)).splitOn want).length < 2 then
        throw (IO.userError s!"statics: {src}: expected {want}, got {repr e}")
    | .ok _ => throw (IO.userError s!"statics: {src}: accepted, expected {want}")
  -- a sizeof in an initializer is its value, of a static or of the
  -- function's own object; declarations agree by type, not spelling; a
  -- static past the 16 MiB object limit is the memory outcome
  for (src, want) in [
      ("int f(void){ static int a[5]; static int n = sizeof a / sizeof a[0]; return n + a[0]; }",
        RunResult.done (some (vi32 5))),
      ("int f(void){ int b[4]; static int n = sizeof b; b[0] = 1; return n + b[0]; }",
        .done (some (vi32 17))),
      ("typedef int I; extern I x; int x = 2; int f(void){ return x; }", .done (some (vi32 2))),
      ("int big[30000000]; int f(void){ return big[5]; }", .outOfMemory none)] do
    let r ← runSrc src []
    if r != want then throw (IO.userError s!"statics: {src}: expected {repr want}, got {repr r}")
  IO.println "statics: zero, constant, alive for the run; non-constant and trapping initializers rejected"

-- string literals (tests/locations/strings.c): f(0) writes to one, its own
-- trap on its line; f(1)-f(4) give gcc's and clang's values (escapes and
-- joined pieces, character arrays from literals, in lists and structs,
-- literals as pointers and arrays). Then a render gcc compiles, literals
-- in assertions too, and literals C rejects, each for its reason
private def runStrings : IO Unit := do
  let fe ← IO.Process.output { cmd := "python3", args := #["frontend/c_to_json.py", "tests/locations/strings.c"] }
  let prog : CProgram ← ofExcept (do (Lean.fromJson? (← Lean.Json.parse fe.stdout) : Except String CProgram))
  let vp ← ofExcept (fullPipeline prog |>.mapError (fun e => s!"strings: {repr e}"))
  match runProgram vp "f" [.scalar (vi32 0)] 1000 with
  | .ok (.trapped .literalWrite (some l)) =>
    if l.line != 21 then throw (IO.userError s!"strings: f(0): literalWrite on line {l.line}, not 21")
  | r => throw (IO.userError s!"strings: f(0): expected literalWrite, got {repr r}")
  for (k, v) in [(1, 8554), (2, 4326), (3, 3567), (4, 226)] do
    match runProgram vp "f" [.scalar (vi32 k)] 1000 with
    | .ok (.done (some (.int _ v'))) =>
      if v' != v then throw (IO.userError s!"strings: f({k}): expected {v}, got {v'}")
    | r => throw (IO.userError s!"strings: f({k}): expected {v}, got {repr r}")
  -- a literal's object is named apart from the program's own names
  let r ← try runSrc "int __lit0 = 5; int f(void){ int __lit1 = 7; const char *p = \"ab\"; return __lit0 + __lit1 + p[1]; }" []
    catch e => throw (IO.userError s!"strings: a literal beside __lit0 and __lit1: {e}")
  if r != .done (some (vi32 110)) then
    throw (IO.userError s!"strings: a literal beside __lit0 and __lit1: expected 110, got {repr r}")
  let path := "/tmp/lean_strings.c"
  -- a literal renders as itself, in an assertion too, as C gcc compiles,
  -- read and elaborated as elabcheck renders them (a sizeof e in an
  -- assertion is not yet a constant, so the checks would stop it)
  let src := "_Static_assert(sizeof \"abcd\" == 5, \"\"); static const char *g = \"a\\\"?\\n\";\n" ++
    "int f(void){ _Static_assert(sizeof \"xy\" == 3, \"\"); return g[1] + \"q\"[0]; }"
  IO.FS.writeFile path (src ++ "\n")
  let fe ← IO.Process.output { cmd := "python3", args := #["frontend/c_to_json.py", path] }
  let prog : CProgram ← ofExcept (do (Lean.fromJson? (← Lean.Json.parse fe.stdout) : Except String CProgram))
  for p in [prog, elabProg prog] do
    IO.FS.writeFile "/tmp/lean_strings_render.c" (render p)
    let cc ← IO.Process.output { cmd := "gcc", args := #["-std=c11", "-Wall", "-Wextra", "-Werror", "-c",
      "/tmp/lean_strings_render.c", "-o", "/tmp/lean_strings_render.o"] }
    if cc.exitCode != 0 then throw (IO.userError s!"strings: rendered literals do not compile: {cc.stderr}")
  let verdict (src : String) : IO String := do
    IO.FS.writeFile path (src ++ "\n")
    let fe ← IO.Process.output { cmd := "python3", args := #["frontend/c_to_json.py", path] }
    if fe.exitCode != 0 then return fe.stderr
    match (do (Lean.fromJson? (← Lean.Json.parse fe.stdout) : Except String CProgram)) with
    | .error e => pure e
    | .ok prog => match fullPipeline prog with
      | .error e => pure (toString (repr e))
      | .ok _ => pure "accepted"
  for (src, want) in [
      ("int f(void){ char s[2] = \"abc\"; return s[0]; }", "initializer-string for array is too long"),
      ("struct R { char s[2]; }; int f(void){ struct R r = {\"abc\"}; return r.s[0]; }",
        "initializer-string for array is too long"),
      ("int f(void){ int a[] = \"abc\"; return a[0]; }", "a string literal for an array not of characters"),
      ("int f(void){ int a[4] = \"abc\"; return a[0]; }", "a string literal for an array not of characters"),
      ("int f(void){ char *p = L\"ab\"; return p != 0; }", "wide or UTF string literal"),
      ("int f(void){ char *p = \"\\q\"; return p != 0; }", "string escape '\\q'"),
      ("int f(void){ char *p = \"\\x100\"; return p != 0; }", "escape past a char"),
      ("int f(void){ char *p = \"\\400\"; return p != 0; }", "escape past a char"),
      ("int f(void){ char a[] = {\"ab\", \"cd\"}; return a[0]; }", "NotAssignable"),
      ("static int a[3] = \"ab\"; int f(void){ return a[0]; }", "a string literal for an array not of characters"),
      ("static int x = (int)\"ab\"; int f(void){ return x; }", "NotConstantInit \"x\""),
      ("int g; static int x = &g; int f(void){ return x; }", "NotAssignable"),
      ("int f(void){ char *p = \"\\u0041\"; return p != 0; }", "bad universal character name")] do
    let got ← verdict src
    if (got.splitOn want).length < 2 then throw (IO.userError s!"strings: {src}: expected {want}, got {got}")
  IO.println "strings: literals read-only with their own trap; arrays from them as gcc and clang; literals C rejects rejected"

-- compound literals (tests/locations/compounds.c): f(0) reads one after
-- its block ends, f(9) one after its if ends, f(1), f(6) and f(10) write
-- const ones, a block's, a static one and a case's, f(11) indexes one past
-- its end in a statement it starts; f(2)-f(5), f(7) and f(8) give gcc's and
-- clang's values (an arm's object lives to its block's end, a static one, a
-- new one each pass of a loop's body but one for its condition, const ones
-- in a switch's case). Then a literal's object named apart from the
-- program's names, a check against the expression around it, and
-- literals C rejects, each for its reason. Then a render gcc compiles and
-- runs to C's value, read and elaborated, and a loop condition's object
-- declared before the loop
private def runCompounds : IO Unit := do
  let fe ← IO.Process.output { cmd := "python3", args := #["frontend/c_to_json.py", "tests/locations/compounds.c"] }
  let prog : CProgram ← ofExcept (do (Lean.fromJson? (← Lean.Json.parse fe.stdout) : Except String CProgram))
  let vp ← ofExcept (fullPipeline prog |>.mapError (fun e => s!"compounds: {repr e}"))
  for (k, t, line) in [(0, Trap.deadDeref, 20), (1, Trap.constWrite, 24), (6, Trap.constWrite, 66),
      (9, Trap.deadDeref, 95), (10, Trap.constWrite, 100)] do
    match runProgram vp "f" [.scalar (vi32 k)] 1000 with
    | .ok (.trapped t' (some l)) =>
      if t' != t || l.line != line then
        throw (IO.userError s!"compounds: f({k}): expected {repr t} on line {line}, got {repr t'} on {l.line}")
    | r => throw (IO.userError s!"compounds: f({k}): expected {repr t}, got {repr r}")
  match runProgram vp "f" [.scalar (vi32 11)] 1000 with
  | .ok (.trapped (.indexOOB _ 11 2) (some l)) =>
    if l.line != 106 then throw (IO.userError s!"compounds: f(11): indexOOB on line {l.line}, not 106")
  | r => throw (IO.userError s!"compounds: f(11): expected indexOOB, got {repr r}")
  for (k, v) in [(2, 3204), (3, 4461), (4, 3092), (5, 2), (7, 323), (8, 64)] do
    match runProgram vp "f" [.scalar (vi32 k)] 1000 with
    | .ok (.done (some (.int _ v'))) =>
      if v' != v then throw (IO.userError s!"compounds: f({k}): expected {v}, got {v'}")
    | r => throw (IO.userError s!"compounds: f({k}): expected {v}, got {repr r}")
  -- a static literal's object is named apart from the program's own names
  let r ← try runSrc "int __cl0 = 5; int *g = (int[]){1}; int f(void){ return __cl0 + g[0]; }" []
    catch e => throw (IO.userError s!"compounds: a literal beside __cl0: {e}")
  if r != .done (some (vi32 6)) then throw (IO.userError s!"compounds: a literal beside __cl0: {repr r}")
  -- its items have no order with the operand beside it (6.5p2)
  match ← runSrc "int f(void){ int c = 0; return c + *(int[]){c++}; }" [] with
  | .trapped .unsequenced _ => pure ()
  | r => throw (IO.userError s!"compounds: c + *(int[])\{c++}: expected unsequenced, got {repr r}")
  let path := "/tmp/lean_compounds.c"
  -- the literals' objects are named apart from the enumerators too, so
  -- the program renders as C gcc compiles
  IO.FS.writeFile path ("enum { __cl0 = 4, __lit0 = 5 }; static int *g = (int[]){1};\n" ++
    "int f(void) { const char *s = \"x\"; return __cl0 + __lit0 + g[0] + s[0]; }\nint main(void) { return f(); }\n")
  let fe ← IO.Process.output { cmd := "python3", args := #["frontend/c_to_json.py", path] }
  let prog : CProgram ← ofExcept (do (Lean.fromJson? (← Lean.Json.parse fe.stdout) : Except String CProgram))
  IO.FS.writeFile "/tmp/lean_compounds_names.c" (render (elabProg prog))
  let cc ← IO.Process.output { cmd := "gcc", args := #["-std=c11", "-Wall", "-Wextra", "-Werror",
    "/tmp/lean_compounds_names.c", "-o", "/tmp/lean_compounds_names"] }
  if cc.exitCode != 0 then throw (IO.userError s!"compounds: names beside the enumerators: {cc.stderr}")
  let run ← IO.Process.output { cmd := "/tmp/lean_compounds_names" }
  if run.exitCode != 130 then throw (IO.userError s!"compounds: names beside the enumerators give {run.exitCode}, not 130")
  let verdict (src : String) : IO String := do
    IO.FS.writeFile path (src ++ "\n")
    let fe ← IO.Process.output { cmd := "python3", args := #["frontend/c_to_json.py", path] }
    if fe.exitCode != 0 then return fe.stderr
    match (do (Lean.fromJson? (← Lean.Json.parse fe.stdout) : Except String CProgram)) with
    | .error e => pure e
    | .ok prog => match fullPipeline prog with
      | .error e => pure (toString (repr e))
      | .ok _ => pure "accepted"
  for (src, want) in [
      ("int f(void){ return ((int[2]){1, 2, 3})[0]; }", "too many initializers"),
      ("int f(void){ return (int){1, 2}; }", "too many initializers"),
      ("int f(void){ return (int)sizeof (int[]){(int *)0}; }", "NotAssignable"),
      ("int f(void){ int *p = (int[]){\"ab\"}; return p[0]; }", "NotAssignable"),
      ("int f(void){ static int *p = (int[]){1}; return *p; }", "NotConstantInit"),
      ("int f(void){ static int n = sizeof (int[1]){1, 2}; return n; }", "too many initializers"),
      ("int x = (int){3}; int f(void){ return x; }", "NotConstantInit \"x\""),
      ("int f(int n){ return ((int[n]){0})[0]; }", "RejectVLA"),
      ("int f(void){ (const int){1} = 2; return 0; }", "AssignToConst"),
      ("struct P { int x; }; int f(void){ return (struct P){1}.z; }", "NoMember"),
      ("int f(void){ return ((struct { int a; }){1}).b; }", "NoMember")] do
    let got ← verdict src
    if (got.splitOn want).length < 2 then throw (IO.userError s!"compounds: {src}: expected {want}, got {got}")
  -- read and elaborated, as elabcheck renders them, the literals render as
  -- C gcc compiles and runs to C's value, with no object read after its
  -- end: an arm's objects declared before its if, arrays, const objects
  -- and a call's struct set by a copy
  let src := "struct P { int x, y; }; static int *g = (int[]){10, 20};\n" ++
    "static struct P mk(int v) { return (struct P){v, v + 1}; }\n" ++
    "static int sum(const int *a, int n) { int s = 0; for (int i = 0; i < n; i++) s += a[i]; return s; }\n" ++
    "int f(void) { int c = g[0] > 5; int *p = c ? (int[]){1, 2, 3} : (int[]){4, 5, 6};\n" ++
    "  const struct P *q = c && sum((int[]){1}, 1) ? &(const struct P){c, 2} : 0; int r = q ? q->y : 0;\n" ++
    "  r += c ? mk(1).y : 0;\n" ++
    "  int *pv = 0, *pq; int t = 0; while (t < 2 && (pq = &(int){t}) != 0) { if (pv) r += *pv; pv = pq; t++; }\n" ++
    "  switch (c) { case 1: r += (c ? (int[]){7} : (int[]){8})[0]; int w[2] = {3, 4}; r += w[1]; break; }\n" ++
    "  return r + p[2] + (int[]){c}[0] + g[1]; }\n" ++
    "int main(void) { return f(); }"
  IO.FS.writeFile path (src ++ "\n")
  let fe ← IO.Process.output { cmd := "python3", args := #["frontend/c_to_json.py", path] }
  let prog : CProgram ← ofExcept (do (Lean.fromJson? (← Lean.Json.parse fe.stdout) : Except String CProgram))
  for p in [prog, elabProg prog] do
    IO.FS.writeFile "/tmp/lean_compounds_render.c" (render p)
    let cc ← IO.Process.output { cmd := "gcc", args := #["-std=c11", "-Wall", "-Wextra", "-Werror",
      "/tmp/lean_compounds_render.c", "-o", "/tmp/lean_compounds_render"] }
    if cc.exitCode != 0 then throw (IO.userError s!"compounds: rendered literals do not compile: {cc.stderr}")
    let run ← IO.Process.output { cmd := "/tmp/lean_compounds_render" }
    if run.exitCode != 40 then throw (IO.userError s!"compounds: rendered literals give {run.exitCode}, not 40")
  -- a loop condition's object is the loop's, one for every pass: declared
  -- before the loop, where C keeps it alive from pass to pass
  IO.FS.writeFile path "int f(void) { int t = 0; while (t < 2 && (int[1]){t}[0] >= 0) t++; return t; }\n"
  let fe ← IO.Process.output { cmd := "python3", args := #["frontend/c_to_json.py", path] }
  let prog : CProgram ← ofExcept (do (Lean.fromJson? (← Lean.Json.parse fe.stdout) : Except String CProgram))
  let out := render (elabProg prog)
  match out.splitOn "[1];", out.splitOn "while (" with
  | d :: _ :: _, w :: _ :: _ =>
    if d.length > w.length then throw (IO.userError s!"compounds: a loop condition's object declared in the loop: {out}")
  | _, _ => throw (IO.userError s!"compounds: a loop condition's object not rendered: {out}")
  IO.println "compounds: objects of their block or static, set by their lists; literals C rejects rejected"

-- structs and unions defined in a block (tests/locations/block_tags.c):
-- f(0) to f(12) give gcc's and clang's values at -O0 and -O2, in both
-- modes, and so does the elaborated render, compiled by gcc and read back: an
-- untagged union read as bits, sibling blocks with one tag, an outer tag
-- hidden and back, a lone declaration, a nested definition, a static, a
-- compound literal, a sizeof and an offsetof, tags in the conditions of
-- while, if and do and in a for, a switch body, several declarators,
-- lengths and arms in the text's order, a pointer to a function, an
-- assertion and a function declared in the block. Then uses C rejects, each for its reason
private def runBlockTags : IO Unit := do
  let read (path : String) : IO CProgram := do
    let fe ← IO.Process.output { cmd := "python3", args := #["frontend/c_to_json.py", path] }
    if fe.exitCode != 0 then throw (IO.userError s!"block tags: {fe.stderr}")
    ofExcept (do (Lean.fromJson? (← Lean.Json.parse fe.stdout) : Except String CProgram))
  let vals : List Int := [1020, 3451, 303112, 42, 234, 13, 72047, 1883, 45, 21, 66925, 1638, 13]
  let ks : List Int := (List.range vals.length).map Int.ofNat
  let check (what : String) (prog : CProgram) : IO CProgram := do
    let vp ← ofExcept (fullPipeline prog |>.mapError (fun e => s!"block tags: {what}: {repr e}"))
    for (k, v) in ks.zip vals do
      for d in [false, true] do
        match runProgram vp "f" [.scalar (vi32 k)] 1000 d with
        | .ok (.done (some (.int _ v'))) =>
          if v' != v then
            throw (IO.userError s!"block tags: {what}: f({k}) detect={d}: expected {v}, got {v'}")
        | r => throw (IO.userError s!"block tags: {what}: f({k}) detect={d}: expected {v}, got {repr r}")
    return vp.prog
  let core ← check "source" (← read "tests/locations/block_tags.c")
  let tmpDir := "/tmp/lean_block_tags"
  let _ ← IO.Process.output { cmd := "mkdir", args := #["-p", tmpDir] }
  IO.FS.writeFile s!"{tmpDir}/render.c" (render core)
  let _ ← check "render" (← read s!"{tmpDir}/render.c")
  -- the source against gcc and clang, the render against gcc, with
  -- translation_validate.sh's flags for one
  for (name, off, ccs) in [("tests/locations/block_tags.c", "-Wall", ["gcc", "clang"]),
      (s!"{tmpDir}/render.c", "-Wno-unused-variable", ["gcc"])] do
    IO.FS.writeFile s!"{tmpDir}/t.c" ("#include <stdio.h>\n" ++ (← IO.FS.readFile name) ++
      s!"int main(void) \{ for (int i = 0; i < {ks.length}; i++) printf(\"%d\\n\", f(i)); return 0; }\n")
    for cc in ccs do
      for opt in ["-O0", "-O2"] do
        let bin := s!"{tmpDir}/t_{cc}{opt}"
        let c ← IO.Process.output { cmd := s!"/usr/bin/{cc}", args :=
          #["-std=c11", "-Wall", "-Wextra", "-Werror", off, opt, "-o", bin, s!"{tmpDir}/t.c"] }
        if c.exitCode != 0 then throw (IO.userError s!"block tags: {name}: {cc} {opt} compile failed:\n{c.stderr}")
        let r ← IO.Process.output { cmd := bin }
        let got := r.stdout.splitOn "\n" |>.filter (!·.isEmpty)
        if r.exitCode != 0 || got != vals.map toString then
          throw (IO.userError s!"block tags: {name}: {cc} {opt} gives {got}, not {vals}")
  let path := s!"{tmpDir}/reject.c"
  let verdict (src : String) : IO String := do
    IO.FS.writeFile path (src ++ "\n")
    let fe ← IO.Process.output { cmd := "python3", args := #["frontend/c_to_json.py", path] }
    if fe.exitCode != 0 then return fe.stderr
    match (do (Lean.fromJson? (← Lean.Json.parse fe.stdout) : Except String CProgram)) with
    | .error e => pure e
    | .ok prog => match fullPipeline prog with
      | .error e => pure (toString (repr e))
      | .ok _ => pure "accepted"
  for (src, want) in [
      -- one tag and the same members, two types (6.7.2.3p5)
      ("int f(void){ struct T { int x; } a = {1}; { struct T { int x; } b = {2}; a = b; } return a.x; }",
        "NotAssignable"),
      ("struct T { int x; } g; int f(void){ struct T { int x; } a = {1}; g = a; return g.x; }", "NotAssignable"),
      ("int f(void){ struct { int x; } a = {1}; struct { int x; } b; b = a; return b.x; }", "NotAssignable"),
      -- the block's tag past its block
      ("int f(void){ { struct T { int x; } a = {1}; if (a.x) a.x = 2; } struct T b; return sizeof b; }",
        "IncompleteType"),
      ("int f(void){ if (sizeof(struct T { int x; }) == 4) {} return sizeof(struct T); }", "of incomplete type"),
      ("int f(void){ struct T { int x; }; struct T { int x; }; return 0; }", "struct or union T defined twice"),
      ("int f(void){ struct T { struct T { int x; } y; }; return 0; }", "struct or union T defined twice"),
      ("int f(void){ struct T; struct T a; return sizeof a; }", "IncompleteType"),
      ("int f(void){ static struct T a; return sizeof a; }", "incomplete type"),
      ("int f(void){ struct T { struct T x; }; return 0; }", "member of incomplete type"),
      -- the file's T, hidden by the lone declaration
      ("struct T { int x; }; int f(void){ struct T; struct T a; return sizeof a; }", "IncompleteType"),
      ("int f(void){ struct T { int x; } a = {1}; union T; return a.x; }", "T both a struct and a union"),
      -- a function declared with the block's type
      ("struct T { int x; }; int g(struct T *p){ return p->x; }\n" ++
        "int f(void){ struct T { int x; } a = {1}; int g(struct T *); return g(&a); }", "ConflictingTypes")] do
    let got ← verdict src
    if (got.splitOn want).length < 2 then throw (IO.userError s!"block tags: {src}: expected {want}, got {got}")
  IO.println ("block tags: a struct or union defined in a block has its block's scope, hides an outer tag and is " ++
    "a type of its own, with gcc's and clang's values in both modes; its render reads back the same; " ++
    "uses C rejects rejected, each for its reason")

-- initializer lists (tests/locations/inits.c): f(0) divides by zero in a
-- list, f(1) uses an item that read the object it initializes, f(6) writes
-- a const array; f(2)-f(5) give C's values, f(3) a later list and another
-- union member starting a subobject again, f(5) a designator into a member
-- an expression set keeping the rest; f(7)-f(15) items in the order of
-- their subobjects, each one's side effects and value before the next, and
-- one a later item sets again, or sets a subobject around, never run, as
-- gcc and clang (f(5) and f(11) as clang; gcc drops the expression), so
-- f(16)'s division by zero never runs, and f(17)'s struct is read before
-- the later item's call changes it, and f(18)'s bit-fields of one byte run
-- in the order of their bits. Then lists C rejects, each for its reason
private def runInits : IO Unit := do
  let fe ← IO.Process.output { cmd := "python3", args := #["frontend/c_to_json.py", "tests/locations/inits.c"] }
  let prog : CProgram ← ofExcept (do (Lean.fromJson? (← Lean.Json.parse fe.stdout) : Except String CProgram))
  let vp ← ofExcept (fullPipeline prog |>.mapError (fun e => s!"inits: {repr e}"))
  for (k, t, line) in [(0, Trap.divByZero, 51), (1, Trap.indetUse, 56), (6, Trap.constWrite, 90)] do
    match runProgram vp "f" [.scalar (vi32 k)] 1000 with
    | .ok (.trapped t' (some l)) =>
      if t' != t || l.line != line then
        throw (IO.userError s!"inits: f({k}): expected {repr t} on line {line}, got {repr t'} on {l.line}")
    | r => throw (IO.userError s!"inits: f({k}): expected {repr t}, got {repr r}")
  for (k, v) in [(2, 408), (3, 1190), (4, 983), (5, 75), (7, 2), (8, 1233), (9, 323), (10, 20011),
      (11, 1731), (12, 333), (13, 135), (14, 520), (15, 613256401), (16, 34), (17, 119),
      (18, 1234123)] do
    match runProgram vp "f" [.scalar (vi32 k)] 1000 with
    | .ok (.done (some (.int _ v'))) =>
      if v' != v then throw (IO.userError s!"inits: f({k}): expected {v}, got {v'}")
    | r => throw (IO.userError s!"inits: f({k}): expected {v}, got {repr r}")
  let path := "/tmp/lean_inits.c"
  let verdict (src : String) : IO String := do
    IO.FS.writeFile path (src ++ "\n")
    let fe ← IO.Process.output { cmd := "python3", args := #["frontend/c_to_json.py", path] }
    match (do (Lean.fromJson? (← Lean.Json.parse fe.stdout) : Except String CProgram)) with
    | .error e => pure e
    | .ok prog => match fullPipeline prog with
      | .error e => pure (toString (repr e))
      | .ok _ => pure "accepted"
  for (src, want) in [
      ("int f(void){ int a[2] = {1, 2, 3}; return a[0]; }", "too many initializers"),
      ("int f(void){ int x = {1, 2}; return x; }", "too many initializers"),
      ("union U { int i; char c; }; int f(void){ union U u = {1, 2}; return u.i; }", "too many initializers"),
      ("int f(void){ int a[] = {}; return 0; }", "empty initializer"),
      ("int f(void){ int x = {{1}}; return x; }", "too many braces around a scalar initializer"),
      ("int f(void){ int x = {[0] = 1}; return x; }", "designator in a scalar's initializer"),
      ("struct P { int x; }; int f(void){ struct P p = {.z = 1}; return p.x; }", "no member z to initialize"),
      ("int f(void){ int a[2] = {[2] = 1}; return a[0]; }", "array index in initializer out of bounds"),
      ("int f(void){ int a[2] = {.x = 1}; return a[0]; }", "member x in initializer of a non-struct"),
      ("struct P { int x; }; int f(void){ struct P p = {[0] = 1}; return p.x; }",
        "array index in initializer of a non-array"),
      ("int f(void){ int a[2] = {[0][1] = 1}; return a[0]; }", "designator into a scalar"),
      ("int f(void){ int a[2] = {[-1] = 1}; return a[0]; }", "array index in initializer is negative"),
      ("int f(void){ int y = 1; int a[2] = {[y] = 1}; return a[0]; }",
        "array index in initializer is not an integer constant expression"),
      ("int f(void){ char a[] = {[9223372036854775807] = 1}; return a[0]; }", "array type is too large"),
      ("int y; static int t[1] = {y}; int f(void){ return t[0]; }", "NotConstantInit \"t\""),
      -- an overridden item still checked (6.7.9p4), as gcc does
      ("int y; static int t[1] = {[0] = y, [0] = 2}; int f(void){ return t[0]; }", "NotConstantInit \"t\""),
      ("struct P { int x; }; int f(void){ struct P p = {1}; int a[1] = {p}; return a[0]; }", "NotAssignable"),
      ("int f(void){ int a[] = {1, (int)sizeof a}; return a[1]; }",
        "sizeof of an array of unknown size in its own initializer")] do
    let got ← verdict src
    if (got.splitOn want).length < 2 then throw (IO.userError s!"inits: {src}: expected {want}, got {got}")
  -- a declaration's length completes an open definition's (6.7.6.2p6)
  let r ← runSrc "int a[3]; int a[] = {1, 2, 3}; int f(void){ return a[2] + (int)sizeof a; }" []
  if r != .done (some (vi32 15)) then throw (IO.userError s!"inits: a[3] then a[]: {repr r}")
  -- a zeroing item for the whole object renders as C gcc compiles
  let src := "union U { char c; int i; }; union U g = {.i = -1, .c = 0};\n" ++
    "int f(void){ union U x = {.i = -1, .c = 0}; return x.c + g.c; }"
  IO.FS.writeFile path (src ++ "\n")
  let fe ← IO.Process.output { cmd := "python3", args := #["frontend/c_to_json.py", path] }
  let prog : CProgram ← ofExcept (do (Lean.fromJson? (← Lean.Json.parse fe.stdout) : Except String CProgram))
  let vp ← ofExcept (fullPipeline prog |>.mapError (fun e => s!"inits: {repr e}"))
  IO.FS.writeFile "/tmp/lean_inits_render.c" (render vp.prog)
  let cc ← IO.Process.output { cmd := "gcc", args := #["-std=c11", "-w", "-c", "/tmp/lean_inits_render.c",
    "-o", "/tmp/lean_inits_render.o"] }
  if cc.exitCode != 0 then throw (IO.userError s!"inits: rendered union list does not compile: {cc.stderr}")
  -- the static's list and the local's, the items before the zeroing one dropped
  if ((render vp.prog).splitOn "{.c = ((char)(0))}").length != 3 then
    throw (IO.userError ("inits: rendered union lists not {.c = ((char)(0))}: " ++ render vp.prog))
  -- an array of unknown size reaches the checker only through a document
  let doc := "{\"schema_version\": 30, \"file\": \"t.c\", \"functions\": [{\"name\": \"f\", \"ret\": \"int\", " ++
    "\"params\": [], \"body\": [{\"kind\": \"decl\", \"name\": \"a\", \"type\": {\"array\": \"int\", \"open\": true}}, " ++
    "{\"kind\": \"return\", \"value\": {\"kind\": \"intlit\", \"radix\": 10, \"suffix\": \"\", \"value\": 0}}]}]}"
  let prog : CProgram ← ofExcept (do (Lean.fromJson? (← Lean.Json.parse doc) : Except String CProgram))
  match fullPipeline prog with
  | .error e =>
    if ((toString (repr e)).splitOn "an array of unknown size needs an initializer list").length < 2 then
      throw (IO.userError s!"inits: open array without a list: {repr e}")
  | .ok _ => throw (IO.userError "inits: open array without a list accepted")
  IO.println "inits: lists give C's objects, their items run as gcc and clang run them; lists C rejects rejected, each for its reason"

-- void (tests/locations/voids.c): each value gcc and clang give at -O0 and
-- -O2; detection mode traps a misaligned cast on its line and changes no
-- other result; each void program C rejects rejected for its reason
private def runVoids : IO Unit := do
  let fe ← IO.Process.output { cmd := "python3", args := #["frontend/c_to_json.py", "tests/locations/voids.c"] }
  let prog : CProgram ← ofExcept (do (Lean.fromJson? (← Lean.Json.parse fe.stdout) : Except String CProgram))
  let vp ← ofExcept (fullPipeline prog |>.mapError (fun e => s!"voids: {repr e}"))
  let run (k : Int) (d : Bool) := runProgram vp "f" [.scalar (vi32 k)] 10000 d
  for (k, v) in [(0, 41), (1, 7), (2, 52), (3, 3412), (4, 73), (5, 111), (6, 13), (7, 84148994),
      (8, 1), (9, 100992003), (11, 101), (12, 21), (13, 13), (14, 134678021), (15, 84148994), (16, 16),
      (17, 17)] do
    match run k false with
    | .ok (.done (some (.int _ v'))) =>
      if v' != v then throw (IO.userError s!"voids: f({k}): expected {v}, got {v'}")
    | r => throw (IO.userError s!"voids: f({k}): expected {v}, got {repr r}")
    if ![7, 9, 15].contains k && (run k true).toOption != (run k false).toOption then
      throw (IO.userError s!"voids: f({k}): detection mode gives {repr (run k true)}")
  for (k, d, t, line) in [(7, true, Trap.misaligned, 67), (9, true, Trap.misaligned, 69),
      (10, false, Trap.divByZero, 70), (15, true, Trap.misaligned, 94)] do
    match run k d with
    | .ok (.trapped t' (some l)) =>
      if t' != t || l.line != line then
        throw (IO.userError s!"voids: f({k}): expected {repr t} on line {line}, got {repr t'} on {l.line}")
    | r => throw (IO.userError s!"voids: f({k}): expected {repr t}, got {repr r}")
  -- a pointer rebuilt from bytes takes its object only once that object is
  -- exposed (TS 6010): q is given b's address each time (b sits 8 bytes
  -- past a); b is exposed when a byte of a pointer to it is read, by k = 1
  -- and by k = 2's right operand of &&, not by k = 3's, which is skipped,
  -- and by k = 4's own statement, which sees its own exposure (§5.12)
  let ex := "int f(int k) { int a = 5; int b = 7; int *p = &a; int *pb = &b; int *q = 0; " ++
    "unsigned char *x = (unsigned char *)&q; unsigned char *y = (unsigned char *)&p; " ++
    "for (int i = 0; i < 8; i++) x[i] = y[i]; int z = k == 2 && *(unsigned char *)&pb; " ++
    "if (k == 1) { unsigned char t = *(unsigned char *)&pb; x[0] = t; } " ++
    "else x[0] = (unsigned char)(x[0] + 8); " ++
    "if (k == 4) return (*(unsigned char *)&pb & 0) + *q; return *q + (pb == &b) + z; }"
  for (k, v) in [(0, none), (1, some 8), (2, some 9), (3, none), (4, some 7)] do
    match ← runSrc ex [.scalar (vi32 k)], v with
    | .trapped .oobDeref _, none => pure ()
    | .done (some (.int _ r)), some v' => if r != v' then throw (IO.userError s!"voids: exposure: f({k}): expected {v'}, got {r}")
    | r, _ => throw (IO.userError s!"voids: exposure: f({k}): expected {v}, got {repr r}")
  -- and only a live object: pt's bytes are read, exposing t, after t ends
  let dead := "int f(int k) { int *d = 0; int *pt = 0; { int t = k; pt = &t; } " ++
    "unsigned char *x = (unsigned char *)&d; unsigned char *y = (unsigned char *)&pt; " ++
    "for (int i = 0; i < 8; i++) x[i] = y[i]; return *d; }"
  match ← runSrc dead [.scalar (vi32 1)] with
  | .trapped .oobDeref _ => pure ()
  | r => throw (IO.userError s!"voids: a pointer rebuilt to an ended object: expected oobDeref, got {repr r}")
  -- the elaborated program renders as C gcc compiles
  IO.FS.writeFile "/tmp/lean_voids_render.c" (render vp.prog)
  -- translation_validate.sh's flags for an elaborated render
  let cc ← IO.Process.output { cmd := "gcc", args := #["-std=c11", "-Wall", "-Wextra", "-Werror",
    "-Wno-unused-variable", "-c", "/tmp/lean_voids_render.c", "-o", "/tmp/lean_voids_render.o"] }
  if cc.exitCode != 0 then throw (IO.userError s!"voids: rendered program does not compile: {cc.stderr}")
  let path := "/tmp/lean_voids.c"
  let verdict (src : String) : IO String := do
    IO.FS.writeFile path (src ++ "\n")
    let fe ← IO.Process.output { cmd := "python3", args := #["frontend/c_to_json.py", path] }
    match (do (Lean.fromJson? (← Lean.Json.parse fe.stdout) : Except String CProgram)) with
    | .error e => pure e
    | .ok prog => match fullPipeline prog with
      | .error e => pure (toString (repr e))
      | .ok _ => pure "accepted"
  let inc := "IncompleteType (CType.void false)"
  for (src, want) in [
      ("int f(void){ int x = 1; void *v = &x; return *v; }", inc),
      ("int f(void){ int a[2]; void *v = a; v = v + 1; return 0; }", inc),
      ("int f(void){ int a[2]; void *v = a; v++; return 0; }", inc),
      ("int f(void){ int a[2]; void *v = a; v += 1; return 0; }", inc),
      ("int f(void){ int a[2]; void *v = a; v *= 2; return 0; }", "NotScalar (CType.ptr (CType.void false) false)"),
      ("int f(void){ int a[2]; void *v = a; void *w = a; return (int)(v - w); }", inc),
      ("int f(void){ int a[2]; void *v = a; v[0]; return 0; }", inc),
      ("int f(void){ void *v = 0; return (int)sizeof(*v); }", inc),
      ("int f(void){ void x; return 0; }", inc),
      ("int g(void x){ return 0; } int f(void){ return 0; }", inc),
      ("int f(void){ return (int)sizeof(void); }", "sizeof or _Alignof of void"),
      ("int f(void){ return (int)_Alignof(void); }", "sizeof or _Alignof of void"),
      ("struct S { void v; }; int f(void){ return 0; }", "member of incomplete type"),
      ("int f(void){ void *a[2]; void (*p)[2] = 0; return a[0] == p; }", "array of void"),
      ("void g(void){ return 1; } int f(void){ g(); return 0; }", "BadReturn true"),
      ("int g(void){ return; } int f(void){ return g(); }", "BadReturn false"),
      ("void g(void){ } int f(void){ return g(); }", "NotScalar (CType.void false)"),
      ("void g(void){ } int f(void){ int x = g(); return x; }", "NotScalar (CType.void false)"),
      ("int f(void){ int x = 1; return x + (void)0; }", "NotScalar (CType.void false)"),
      ("int f(int c){ int x = 1; return c ? (void)0 : x; }", "NotScalar (CType.void false)"),
      ("int f(void){ int x = 1; const void *v = &x; int *p = v; return *p; }", "NotAssignable")] do
    let got ← verdict src
    if (got.splitOn want).length < 2 then throw (IO.userError s!"voids: {src}: expected {want}, got {got}")
  IO.println "voids: void functions, expressions and pointers as gcc and clang run them; pointers copied byte by byte keep their objects once exposed; misaligned casts trap in detection mode; void programs C rejects rejected, each for its reason"

-- float and double (tests/locations/floats.c): each case's value as gcc
-- and clang give it at -O0 through a driver printing every case, the
-- copies' bits the bits they started from; detection mode traps the two
-- reads 6.5p7 does not allow on their lines and changes no other result;
-- a floating result printed as its bits; an indeterminate floating
-- operand, a pointer read through a double, the conversion check and a
-- fltlit's bit range; the types C or this front end rejects, and writes
-- to const floating objects, rejected, each for its reason
private def runFloats : IO Unit := do
  let src ← IO.FS.readFile "tests/locations/floats.c"
  let fe ← IO.Process.output { cmd := "python3", args := #["frontend/c_to_json.py", "tests/locations/floats.c"] }
  let prog : CProgram ← ofExcept (do (Lean.fromJson? (← Lean.Json.parse fe.stdout) : Except String CProgram))
  let vp ← ofExcept (fullPipeline prog |>.mapError (fun e => s!"floats: {repr e}"))
  let fb : List Int := [0x3f800000, 0x7fa00001, 0x80000000, 0xff800000]
  let db : List Int := [0x3ff0000000000000, 0x7ff4000000000123, 0x8000000000000000, 0x000fffffffffffff]
  let ks (n : Nat) : List Int := (List.range n).map Int.ofNat
  let cases : List (String × String × List Int) := [("copy_f", "%u", ks 4), ("copy_d", "%llu", ks 4),
    ("call_f", "%u", ks 4), ("call_d", "%llu", ks 4), ("array_d", "%llu", ks 4), ("layout", "%d", ks 8),
    ("member", "%llu", ks 4), ("bytes_f", "%d", ks 4), ("bytes_d", "%d", ks 8), ("union_f", "%u", ks 4),
    ("union_d", "%llu", ks 4), ("alias", "%d", ks 3)]
  let run (fn : String) (k : Int) (d : Bool) := runProgram vp fn [.scalar (vi32 k)] 100000 d
  let mut got : List String := []
  for (fn, _, xs) in cases do
    for k in xs do
      match run fn k false with
      | .ok (.done (some (.int _ v))) => got := got ++ [toString v]
      | r => throw (IO.userError s!"floats: {fn}({k}): {repr r}")
      if !(fn == "alias" && k < 2) && (run fn k true).toOption != (run fn k false).toOption then
        throw (IO.userError s!"floats: {fn}({k}): detection mode gives {repr (run fn k true)}")
  -- the bits each copy started from, the ABI's sizes and offsets, the
  -- bytes little-endian
  let want := (fb ++ db ++ fb ++ db ++ db.reverse).map toString ++
    ["24", "8", "8", "16", "4", "4", "8", "8"]
  if got.take want.length != want then
    throw (IO.userError s!"floats: copies and layout: expected {want}, got {got.take want.length}")
  let bytes := ["1", "0", "192", "63", "24", "45", "68", "84", "251", "33", "9", "64"]
  if (got.drop (want.length + 4)).take 12 != bytes then
    throw (IO.userError s!"floats: bytes: expected {bytes}, got {(got.drop (want.length + 4)).take 12}")
  for (k, line) in [(0, 170), (1, 172)] do
    match run "alias" k true with
    | .ok (.trapped .aliasViolation (some l)) =>
      if l.line != line then throw (IO.userError s!"floats: alias({k}): trapped on line {l.line}, not {line}")
    | r => throw (IO.userError s!"floats: alias({k}): expected aliasViolation, got {repr r}")
  -- every case printed by a driver gcc and clang compile
  let calls := cases.flatMap fun (fn, fmt, xs) => xs.map fun k => s!"    printf(\"{fmt}\\n\", {fn}({k}));\n"
  let tmpDir := "/tmp/lean_floats_diff"
  IO.FS.createDirAll tmpDir
  IO.FS.writeFile s!"{tmpDir}/t.c" ("#include <stdio.h>\n" ++ src ++ "\nint main(void) {\n" ++
    String.join calls ++ "    return 0;\n}\n")
  for (cc, name) in [("/usr/bin/gcc", "gcc"), ("/usr/bin/clang", "clang")] do
    let bin := s!"{tmpDir}/t_{name}"
    let c ← IO.Process.output { cmd := cc, args := #["-std=c11", "-Wall", "-Wextra", "-Werror", "-O0",
      "-o", bin, s!"{tmpDir}/t.c"] }
    if c.exitCode != 0 then throw (IO.userError s!"floats: {name} compile failed:\n{c.stderr}")
    let r ← IO.Process.output { cmd := bin, args := #[] }
    let out := r.stdout.splitOn "\n" |>.filter (!·.isEmpty)
    if r.exitCode != 0 || out != got then
      throw (IO.userError s!"floats: {name} gives {out}, the run {got}")
  -- a floating result, alone and as a member
  let path := "/tmp/lean_floats.c"
  let pipe (src : String) : IO (Except String ValidatedProgram) := do
    IO.FS.writeFile path (src ++ "\n")
    let fe ← IO.Process.output { cmd := "python3", args := #["frontend/c_to_json.py", path] }
    if fe.exitCode != 0 then return .error fe.stderr
    match (do (Lean.fromJson? (← Lean.Json.parse fe.stdout) : Except String CProgram)) with
    | .error e => return .error e
    | .ok prog => return fullPipeline prog |>.mapError (toString ∘ repr)
  let res := "#include <string.h>\nstruct cdf { char c; double d; float f; };\n" ++
    "struct cdf f(int k) { struct cdf s; s.c = (char)k; unsigned long long u = 0x400921fb54442d18ull; " ++
    "unsigned w = 0x3fc00001u; memcpy(&s.d, &u, 8); memcpy(&s.f, &w, 4); return s; }\n" ++
    "float g(int k) { float x; unsigned u = 0x7fa00001u + (unsigned)k; memcpy(&x, &u, 4); return x; }\n" ++
    "double h(int k) { double x; unsigned long long u = (unsigned long long)k; memcpy(&x, &u, 8); return x; }\n" ++
    "int u(int k) { double a[2]; a[0] = 1; double b = 1.0 / a[1] + a[0]; (void)b; return k; }\n" ++
    "int v(int k) { double a[2]; a[0] = 1; return a[1] < 2 + k; }\n" ++
    "union up { int *p; double d; }; int w(int k) { int x = 5 + k; union up u; u.p = &x; double d = u.d; " ++
    "unsigned long long b; memcpy(&b, &d, 8); return *(int *)b; }"
  let rvp ← IO.ofExcept (← pipe res)
  for (fn, want) in [("f", "{c = 1, d = FLOAT 0x400921fb54442d18, f = FLOAT 0x3fc00001}"),
      ("g", "FLOAT 0x7fa00002"), ("h", "FLOAT 0x0000000000000001")] do
    match runProgram rvp fn [.scalar (vi32 1)] 10000 with
    | .ok r =>
      let s := renderResult "t.c" r rvp.prog.structs
      if s != want then throw (IO.userError s!"floats: {fn}: expected {want}, got {s}")
    | .error e => throw (IO.userError s!"floats: {fn}: {repr e}")
  -- an indeterminate divisor no trap, an indeterminate comparison a trap,
  -- a pointer read through a double still exposed; in both modes
  for (fn, want) in [("u", some (1 : Int)), ("v", none), ("w", some 6)] do
    for d in [false, true] do
      match runProgram rvp fn [.scalar (vi32 1)] 10000 d, want with
      | .ok (.done (some (.int _ x))), some y =>
        if x != y then throw (IO.userError s!"floats: {fn} (detect {d}): expected {y}, got {x}")
      | .ok (.trapped .indetUse _), none => pure ()
      | r, _ => throw (IO.userError s!"floats: {fn} (detect {d}): expected {want}, got {repr r}")
  -- the conversion check rejects a double the elaborator left unconverted
  IO.FS.writeFile path "int f(void) { double d = 1; return 0; }\n"
  let cfe ← IO.Process.output { cmd := "python3", args := #["frontend/c_to_json.py", path] }
  let cp : CProgram ← ofExcept (do (Lean.fromJson? (← Lean.Json.parse cfe.stdout) : Except String CProgram))
  let cvp ← ofExcept (validate cp |>.mapError (fun e => s!"floats: conversion check: {repr e.err}"))
  match checkConversions cvp.funs [] [] cp with
  | .error le => match le.err with
    | .ConversionMismatch _ _ (.float true _) (.scalar _ _) => pure ()
    | e => throw (IO.userError s!"floats: conversion check: expected ConversionMismatch, got {repr e}")
  | .ok _ => throw (IO.userError "floats: conversion check: an unconverted int into a double accepted")
  -- a fltlit's bits within its type's width
  for (j, t) in [("{\"kind\":\"fltlit\",\"type\":\"float\",\"bits\":4294967296}", "float"),
      ("{\"kind\":\"fltlit\",\"type\":\"double\",\"bits\":18446744073709551616}", "double")] do
    match (Lean.Json.parse j >>= Lean.fromJson? : Except String CExpr) with
    | .error e =>
      if (e.splitOn "out of range").length < 2 then throw (IO.userError s!"floats: fltlit {t}: {e}")
    | .ok _ => throw (IO.userError s!"floats: fltlit {t}: bits past its width accepted")
  -- the elaborated program renders as C gcc compiles
  IO.FS.writeFile "/tmp/lean_floats_render.c" (render vp.prog)
  let cc ← IO.Process.output { cmd := "gcc", args := #["-std=c11", "-Wall", "-Wextra", "-Werror",
    "-Wno-unused-variable", "-c", "/tmp/lean_floats_render.c", "-o", "/tmp/lean_floats_render.o"] }
  if cc.exitCode != 0 then throw (IO.userError s!"floats: rendered program does not compile: {cc.stderr}")
  let verdict (src : String) : IO String := do
    match ← pipe src with
    | .error e => pure e
    | .ok _ => pure "accepted"
  for (src, want) in [
      ("long double g(long double x) { return x; } int f(void) { return 0; }", "1:13: RejectLongDouble"),
      ("typedef long double ld; int f(void) { return 0; }", "1:21: RejectUnsupported(typedef to non-scalar: ld: RejectLongDouble)"),
      ("int f(void) { double _Complex z; return 0; }", "1:31: RejectComplex"),
      ("int f(void) { float x; double *p = &x; return 0; }", "NotAssignable"),
      ("int f(void) { double x; float *p = &x; return 0; }", "NotAssignable"),
      ("int f(void) { float x; unsigned *p = &x; return 0; }", "NotAssignable"),
      ("struct S { float x : 3; }; int f(void) { return 0; }", "bit-field x of a type not an integer type"),
      ("int f(void) { const double d = 1; d = 2; return 0; }", "AssignToConst"),
      ("int f(void) { const float a[2] = {1, 2}; a[1] = 3; return 0; }", "AssignToConst")] do
    let v ← verdict src
    if (v.splitOn want).length < 2 then throw (IO.userError s!"floats: {src}: expected {want}, got {v}")
  IO.println "floats: float and double objects of 4 and 8 bytes at their ABI alignment, copied, passed, returned, and held in arrays, structs and unions, their bytes as gcc and clang give them through a character type, a union member and memcpy; each floating type its own effective type in detection mode"

-- floating constants (tests/locations/fltconsts.c): each constant's bits,
-- read by memcpy, as gcc and clang give them at -O0 through a driver
-- printing every case; the elaborated program renders as C gcc compiles,
-- each constant a hexadecimal one, and the render's re-parse gives the
-- same bits
private def runFltConsts : IO Unit := do
  let src ← IO.FS.readFile "tests/locations/fltconsts.c"
  let load (path : String) : IO ValidatedProgram := do
    let fe ← IO.Process.output { cmd := "python3", args := #["frontend/c_to_json.py", path] }
    if fe.exitCode != 0 then throw (IO.userError s!"fltconsts: {path}: {fe.stderr}")
    let prog : CProgram ← ofExcept (do (Lean.fromJson? (← Lean.Json.parse fe.stdout) : Except String CProgram))
    ofExcept (fullPipeline prog |>.mapError (fun e => s!"fltconsts: {path}: {repr e}"))
  let vp ← load "tests/locations/fltconsts.c"
  let cases : List (String × String × List Int) :=
    [("dbl", "%llu", (List.range 20).map Int.ofNat), ("flt", "%u", (List.range 12).map Int.ofNat)]
  let bits (vp : ValidatedProgram) : IO (List String) := do
    let mut got : List String := []
    for (fn, _, xs) in cases do
      for k in xs do
        match runProgram vp fn [.scalar (vi32 k)] 10000 with
        | .ok (.done (some (.int _ v))) => got := got ++ [toString v]
        | r => throw (IO.userError s!"fltconsts: {fn}({k}): {repr r}")
    return got
  let got ← bits vp
  -- every case printed by a driver gcc and clang compile
  let calls := cases.flatMap fun (fn, fmt, xs) => xs.map fun k => s!"    printf(\"{fmt}\\n\", {fn}({k}));\n"
  let tmpDir := "/tmp/lean_fltconsts_diff"
  IO.FS.createDirAll tmpDir
  IO.FS.writeFile s!"{tmpDir}/t.c" ("#include <stdio.h>\n" ++ src ++ "\nint main(void) {\n" ++
    String.join calls ++ "    return 0;\n}\n")
  for (cc, name) in [("/usr/bin/gcc", "gcc"), ("/usr/bin/clang", "clang")] do
    let bin := s!"{tmpDir}/t_{name}"
    let c ← IO.Process.output { cmd := cc, args := #["-std=c11", "-Wall", "-Wextra", "-Werror", "-O0",
      "-o", bin, s!"{tmpDir}/t.c"] }
    if c.exitCode != 0 then throw (IO.userError s!"fltconsts: {name} compile failed:\n{c.stderr}")
    let r ← IO.Process.output { cmd := bin, args := #[] }
    let out := r.stdout.splitOn "\n" |>.filter (!·.isEmpty)
    if r.exitCode != 0 || out != got then
      throw (IO.userError s!"fltconsts: {name} gives {out}, the run {got}")
  -- the elaborated program renders as C gcc compiles, with
  -- translation_validate.sh's flags
  let rpath := "/tmp/lean_fltconsts_render.c"
  IO.FS.writeFile rpath (render vp.prog)
  let cc ← IO.Process.output { cmd := "gcc", args := #["-std=c11", "-Wall", "-Wextra", "-Werror",
    "-Wno-unused-variable", "-c", rpath, "-o", "/tmp/lean_fltconsts_render.o"] }
  if cc.exitCode != 0 then throw (IO.userError s!"fltconsts: rendered program does not compile: {cc.stderr}")
  -- 1.5, the least double subnormal, the least float subnormal, 0.1f
  for s in ["0x1.8p+0;", "0x0.0000000000001p-1022;", "0x0.000002p-126f;", "0x1.99999ap-4f;"] do
    if ((render vp.prog).splitOn s).length < 2 then
      throw (IO.userError s!"fltconsts: the render has no {s}")
  let again ← bits (← load rpath)
  if again != got then throw (IO.userError s!"fltconsts: the render's re-parse gives {again}, not {got}")
  IO.println "float constants: decimal and hexadecimal constants rounded once to nearest even to their own type, as gcc and clang give their bits; the render prints each as a hexadecimal constant of the same bits"

-- conversions between integer and floating types (tests/locations/fltconv.c):
-- each case's defined-mode result as gcc gives it at -O0 through a driver
-- printing every case, and as clang does but for the rows clangVals lists;
-- in detection mode a floating value out of its integer type's range, an
-- infinity or a NaN traps floatRange on its conversion's line, and every
-- other case gives its defined-mode result
private def runFltConv : IO Unit := do
  let src ← IO.FS.readFile "tests/locations/fltconv.c"
  let fe ← IO.Process.output { cmd := "python3", args := #["frontend/c_to_json.py", "tests/locations/fltconv.c"] }
  let prog : CProgram ← ofExcept (do (Lean.fromJson? (← Lean.Json.parse fe.stdout) : Except String CProgram))
  let vp ← ofExcept (fullPipeline prog |>.mapError (fun e => s!"fltconv: {repr e}"))
  let ks (n : Nat) : List Int := (List.range n).map Int.ofNat
  let cases : List (String × List Int) := [("ints", ks 120), ("rounds", ks 9), ("f2d", ks 9),
    ("fdf", ks 9), ("d2f", ks 16), ("tobool", ks 10), ("d2i", ks 242), ("f2i", ks 154)]
  -- the integer part of each value of dsrc and fsrc; none for an infinity or NaN
  let dvals : List (Option Int) := [some (-2), some 2, some 2147483647, some (-2147483648),
    some 4294967295, some (2 ^ 31), some (-2 ^ 31 - 1), some (2 ^ 64), some (-1), some 10000000000,
    some (2 ^ 63), some (-2 ^ 63), some 255, some (-128), some 65535, some 32768, none, none, none,
    some 0, some (2 ^ 64 - 2048), some (10 ^ 30)]
  let fvals : List (Option Int) := [some (-2), some (2 ^ 31), some (-2147483904), some (2 ^ 32),
    some 10000000000, some (-1), some (2 ^ 63), some (2 ^ 64), none, none, some 65536, some (-32769),
    some 0, some (3 * 2 ^ 62)]
  -- k % 11's integer type, and the text of its conversion's line in d2i's
  -- callees and in f2i
  let dsts : List (IntType × String × String) := [
    (⟨true, .char_⟩, "signed char to_sc(", "(signed char)f;"),
    (⟨false, .char_⟩, "unsigned char to_uc(", "(unsigned char)f;"),
    (⟨true, .plainChar_⟩, "char to_c(", "return (char)f;"),
    (⟨true, .short_⟩, "short to_s(", "return (short)f;"),
    (⟨false, .short_⟩, "unsigned short to_us(", "(unsigned short)f;"),
    (⟨true, .int_⟩, "int to_i(", "return (int)f;"),
    (⟨false, .int_⟩, "unsigned to_u(", "(unsigned)f;"),
    (⟨true, .long_⟩, "return id_l(d);", "return (long)f;"),
    (⟨false, .long_⟩, "unsigned long to_ul(", "(unsigned long)f;"),
    (⟨true, .longLong_⟩, "long long to_ll(", "return (long long)f;"),
    (⟨false, .longLong_⟩, "unsigned long long to_ull(", "(unsigned long long)f;")]
  let lines := src.splitOn "\n"
  let lineOf (s : String) : Nat := ((lines.findIdx? (fun l => (l.splitOn s).length > 1)).getD 0) + 1
  let run (fn : String) (k : Int) (d : Bool) := runProgram vp fn [.scalar (vi32 k)] 100000 d
  let mut got : List String := []
  let mut traps := 0
  for (fn, xs) in cases do
    for k in xs do
      let v ← match run fn k false with
        | .ok (.done (some (.int _ v))) => pure v
        | r => throw (IO.userError s!"fltconv: {fn}({k}): {repr r}")
      got := got ++ [toString v]
      -- the line of an out-of-range row's conversion
      let out : Option Nat :=
        if fn != "d2i" && fn != "f2i" then none else
        let (it, dm, fm) := dsts.getD (k % 11).toNat (⟨true, .int_⟩, "", "")
        let t := ((if fn == "d2i" then dvals else fvals).getD (k / 11).toNat none)
        let fits := match t with
          | some t => decide (it.minVal x86_64 ≤ t ∧ t ≤ it.maxVal x86_64)
          | none   => false
        if fits then none else some (lineOf (if fn == "d2i" then dm else fm))
      match out, run fn k true with
      | none, r =>
        if r.toOption != (run fn k false).toOption then
          throw (IO.userError s!"fltconv: {fn}({k}): detection mode gives {repr r}")
      | some line, .ok (.trapped .floatRange (some l)) =>
        traps := traps + 1
        if l.line != line then
          throw (IO.userError s!"fltconv: {fn}({k}): trapped on line {l.line}, not {line}")
      | some _, r => throw (IO.userError s!"fltconv: {fn}({k}): expected floatRange, got {repr r}")
  -- the bits the task's rounding cases name: 2^24 + 1 to float, 2^53 + 1 to
  -- double, and 0x8000008000000001 to float, which through double is 0x5f000000
  let r3 := (got.drop 120).take 3
  if r3 != ["1266679808", "4845873199050653696", "1593835521"] then
    throw (IO.userError s!"fltconv: rounds: {r3}")
  -- crun's report of the trap
  if Trap.floatRange.j2 != [17] || Trap.floatRange.j2.map j2Clause != ["6.3.1.4"] then
    throw (IO.userError s!"fltconv: floatRange is J.2 {Trap.floatRange.j2}")
  -- where clang's -O0 differs from gcc's: unsigned long and unsigned long
  -- long of 2^64 and up, +inf included, are 2^63, gcc's 0
  let clangVals : List ((String × Int) × String) :=
    [(("d2i", 85), "9223372036854775808"), (("d2i", 87), "9223372036854775808"),
     (("d2i", 184), "9223372036854775808"), (("d2i", 186), "9223372036854775808"),
     (("d2i", 239), "9223372036854775808"), (("d2i", 241), "9223372036854775808"),
     (("f2i", 85), "9223372036854775808"), (("f2i", 87), "9223372036854775808"),
     (("f2i", 96), "9223372036854775808"), (("f2i", 98), "9223372036854775808")]
  let rows := cases.flatMap fun (fn, xs) => xs.map (fn, ·)
  let calls := rows.map fun (fn, k) => s!"    printf(\"%llu\\n\", (unsigned long long){fn}({k}));\n"
  let tmpDir := "/tmp/lean_fltconv_diff"
  IO.FS.createDirAll tmpDir
  IO.FS.writeFile s!"{tmpDir}/t.c" ("#include <stdio.h>\n" ++ src ++ "\nint main(void) {\n" ++
    String.join calls ++ "    return 0;\n}\n")
  for (cc, name) in [("/usr/bin/gcc", "gcc"), ("/usr/bin/clang", "clang")] do
    let bin := s!"{tmpDir}/t_{name}"
    let c ← IO.Process.output { cmd := cc, args := #["-std=c11", "-Wall", "-Wextra", "-Werror", "-O0",
      "-o", bin, s!"{tmpDir}/t.c"] }
    if c.exitCode != 0 then throw (IO.userError s!"fltconv: {name} compile failed:\n{c.stderr}")
    let r ← IO.Process.output { cmd := bin, args := #[] }
    let out := r.stdout.splitOn "\n" |>.filter (!·.isEmpty)
    let want := if name == "gcc" then got else
      (rows.zip got).map fun (row, g) => (clangVals.lookup row).getD g
    if r.exitCode != 0 || out != want then
      let diff := ((rows.zip (out.zip want)).filter fun (_, o, w) => o != w).take 20
      throw (IO.userError s!"fltconv: {name} differs at {diff}")
  for (row, v) in clangVals do
    if (rows.zip got).lookup row == some v then
      throw (IO.userError s!"fltconv: clangVals {row} is gcc's value too")
  if traps != 251 then throw (IO.userError s!"fltconv: {traps} traps, not 251")
  -- an indeterminate value converted stays one, its use trapping; a
  -- pointer and a floating type do not convert (6.5.4p4, 6.5.16.1p1)
  let path := "/tmp/lean_fltconv.c"
  let pipe (src : String) : IO (Except String ValidatedProgram) := do
    IO.FS.writeFile path (src ++ "\n")
    let fe ← IO.Process.output { cmd := "python3", args := #["frontend/c_to_json.py", path] }
    if fe.exitCode != 0 then return .error fe.stderr
    match (do (Lean.fromJson? (← Lean.Json.parse fe.stdout) : Except String CProgram)) with
    | .error e => return .error e
    | .ok prog => return fullPipeline prog |>.mapError (toString ∘ repr)
  let ivp ← IO.ofExcept (← pipe ("int f(int k) { float x; float *p = &x; double a[1]; " ++
    "if (k) { int i = x; return i + (p != 0); } int j = (int)(float)a[0]; return j; }"))
  for k in [0, 1] do
    for d in [false, true] do
      match runProgram ivp "f" [.scalar (vi32 k)] 10000 d with
      | .ok (.trapped .indetUse _) => pure ()
      | r => throw (IO.userError s!"fltconv: indeterminate f({k}) detect={d}: {repr r}")
  for (src, want) in [
      ("int f(int *p) { float x = (float)p; (void)x; return 0; }", "BadCast"),
      ("int f(double d) { int *p = (int *)d; return p != 0; }", "BadCast"),
      ("int f(int *p) { double d = p; (void)d; return 0; }", "NotAssignable"),
      ("int f(double d) { int *p = d; return p != 0; }", "NotAssignable")] do
    let v ← match ← pipe src with
      | .error e => pure e
      | .ok _ => pure "accepted"
    if (v.splitOn want).length < 2 then throw (IO.userError s!"fltconv: {src}: expected {want}, got {v}")
  IO.println "float conversions: between every integer type, float, double and _Bool, implicit and by cast, as gcc and clang give them; a value out of an integer type's range, an infinity or a NaN traps floatRange in detection mode with J.2 17 and gives gcc's value in defined mode"

-- floating operators (tests/locations/fltops.c): each case's bits or value
-- as clang gives it at -O0 through a driver printing every case, and as gcc
-- does but for the rows gccVals lists; detection mode gives the same, since
-- no floating operation traps; the rejections, each for its reason
private def runFltOps : IO Unit := do
  let src ← IO.FS.readFile "tests/locations/fltops.c"
  let fe ← IO.Process.output { cmd := "python3", args := #["frontend/c_to_json.py", "tests/locations/fltops.c"] }
  let prog : CProgram ← ofExcept (do (Lean.fromJson? (← Lean.Json.parse fe.stdout) : Except String CProgram))
  let vp ← ofExcept (fullPipeline prog |>.mapError (fun e => s!"fltops: {repr e}"))
  let ks (n : Nat) : List Int := (List.range n).map Int.ofNat
  let cases : List (String × List Int) := [("fops", ks 784), ("fcmp", ks 196), ("dops", ks 784),
    ("dcmp", ks 196), ("fcond", ks 14), ("dcond", ks 14), ("mixed", ks 56),
    ("comp", ks 36)]
  let run (fn : String) (k : Int) (d : Bool) := runProgram vp fn [.scalar (vi32 k)] 100000 d
  let mut got : List String := []
  for (fn, xs) in cases do
    for k in xs do
      let r := run fn k false
      let v ← match r with
        | .ok (.done (some (.int _ v))) => pure v
        | r => throw (IO.userError s!"fltops: {fn}({k}): {repr r}")
      if (run fn k true).toOption != r.toOption then
        throw (IO.userError s!"fltops: {fn}({k}): detection mode gives {repr (run fn k true)}")
      got := got ++ [toString v]
  let rows := cases.flatMap fun (fn, xs) => xs.map (fn, ·)
  let at_ (fn : String) (k : Int) : String := ((rows.zip got).lookup (fn, k)).getD ""
  -- the task's named results: 2^24 + 1 in float stays 2^24, 0 * -1 is -0,
  -- inf - inf and 0 / 0 the default NaN, 1 / 0 an infinity, - of a
  -- signaling NaN only its sign flipped, and of two NaNs the left one's,
  -- quieted, under each of + - * /, either order; x += y and x *= y keep
  -- y's when x is not converted, x -= y, x /= y and a converted x x's
  let fk (i j op : Nat) : Int := ((i * 14 + j) * 4 + op : Nat)
  let named : List ((String × Int) × Nat) := [(("mixed", 0), 0x4b800000), (("mixed", 3), 0x8000000000000000),
    (("mixed", 4), 0x80000000), (("mixed", 5), 0xfff8000000000000), (("mixed", 6), 0xfff8000000000000),
    (("mixed", 7), 0x7ff0000000000000), (("mixed", 18), 0xffa00002), (("mixed", 37), 3),
    (("mixed", 44), 1), (("fops", fk 7 7 1), 0xffc00000), (("fops", fk 0 0 3), 0xffc00000),
    (("comp", 0), 0xfff8000000000123), (("comp", 1), 0xfff8000000000123), (("comp", 2), 0xffc00123),
    (("comp", 3), 0xffc00123), (("comp", 4), 0xfff8002460000000), (("comp", 14), 0xfff8000000000123),
    (("comp", 17), 0x7ffc000000000002), (("comp", 18), 0x7ff8000000000001), (("comp", 19), 0x7ff8000000000001),
    (("comp", 20), 0x7ff8000000000001), (("comp", 25), 0x7fc00001)] ++
    (List.range 4).flatMap fun op => [(("fops", fk 9 10 op), 0x7fc00001), (("fops", fk 10 9 op), 0xffc00123),
      (("fops", fk 11 9 op), 0x7fe00002), (("dops", fk 9 10 op), 0x7ff8000000000001),
      (("dops", fk 10 9 op), 0xfff8000000000123), (("dops", fk 11 9 op), 0x7ffc000000000002)]
  for ((fn, k), v) in named do
    if at_ fn k != toString v then throw (IO.userError s!"fltops: {fn}({k}): {at_ fn k}, not {v}")
  -- where gcc's -O0 differs: of two NaNs under + or *, the one gcc keeps
  -- depends on the operands' form, a call or a conversion, not their
  -- order; in mixed, and where x is converted, it keeps the right one's,
  -- clang and the semantics the left; in x += y and x *= y of a variable
  -- y, or a static x and an element y, it keeps x's, clang and the
  -- semantics y's
  let gccVals : List ((String × Int) × String) :=
    [(("mixed", 10), "9221120237041090561"), (("mixed", 11), "9222246138021675008"),
     (("mixed", 55), "4290773283"), (("comp", 25), "4290772992"), (("comp", 26), "4290772992")] ++
    [13, 27, 28, 31, 33, 34, 35].map (fun k => (("comp", k), "9221120237041090561")) ++
    [29, 30, 32].map (fun k => (("comp", k), "2143289345"))
  let calls := rows.map fun (fn, k) => s!"    printf(\"%llu\\n\", (unsigned long long){fn}({k}));\n"
  let tmpDir := "/tmp/lean_fltops_diff"
  IO.FS.createDirAll tmpDir
  IO.FS.writeFile s!"{tmpDir}/t.c" ("#include <stdio.h>\n" ++ src ++ "\nint main(void) {\n" ++
    String.join calls ++ "    return 0;\n}\n")
  for (cc, name) in [("/usr/bin/gcc", "gcc"), ("/usr/bin/clang", "clang")] do
    let bin := s!"{tmpDir}/t_{name}"
    let c ← IO.Process.output { cmd := cc, args := #["-std=c11", "-Wall", "-Wextra", "-Werror", "-O0",
      "-o", bin, s!"{tmpDir}/t.c"] }
    if c.exitCode != 0 then throw (IO.userError s!"fltops: {name} compile failed:\n{c.stderr}")
    let r ← IO.Process.output { cmd := bin, args := #[] }
    let out := r.stdout.splitOn "\n" |>.filter (!·.isEmpty)
    let want := if name == "clang" then got else
      (rows.zip got).map fun (row, g) => (gccVals.lookup row).getD g
    if r.exitCode != 0 || out != want then
      let diff := ((rows.zip (out.zip want)).filter fun (_, o, w) => o != w).take 20
      throw (IO.userError s!"fltops: {name} differs at {diff}")
  for (row, v) in gccVals do
    if (rows.zip got).lookup row == some v then
      throw (IO.userError s!"fltops: gccVals {row} is the semantics' value too")
  -- C11 6.5.5p2, 6.5.7p2, 6.5.10p2 to 6.5.12p2, 6.5.3.3p1, 6.8.4.2p1,
  -- 6.5.6p2, 6.5.2.1p1, 6.5.16.2p2: integer operands only
  let path := "/tmp/lean_fltops.c"
  let verdict (src : String) : IO String := do
    IO.FS.writeFile path (src ++ "\n")
    let fe ← IO.Process.output { cmd := "python3", args := #["frontend/c_to_json.py", path] }
    if fe.exitCode != 0 then pure fe.stderr
    else match (do (Lean.fromJson? (← Lean.Json.parse fe.stdout) : Except String CProgram)) with
      | .error e => pure e
      | .ok prog => match fullPipeline prog with
        | .error (.typeError _ (.BadOperands o _ _)) => pure s!"BadOperands \"{o}\""
        | .error e => pure (toString (repr e))
        | .ok _ => pure "accepted"
  for (src, op) in [
      ("double f(double a, double b) { return a % b; }", "%"),
      ("int f(double a, int b) { return a & b; }", "&"),
      ("int f(int a, float b) { return a | b; }", "|"),
      ("int f(double a) { return a ^ 1; }", "^"),
      ("int f(double a) { return a << 1; }", "<<"),
      ("int f(int a, double b) { return a >> b; }", ">>"),
      ("int f(float a) { return ~a; }", "~"),
      ("int f(double d) { switch (d) { case 1: return 1; } return 0; }", "switch"),
      ("int f(int *p) { return *(p + 1.0); }", "+"),
      ("int f(int *p) { return p[1.5f]; }", "[]"),
      ("int f(int *p) { p -= 1.0; return *p; }", "-="),
      ("int f(float x) { x %= 2; return 0; }", "%="),
      ("int f(int i) { i <<= 1.0; return i; }", "<<=")] do
    let v ← verdict src
    let want := s!"BadOperands \"{op}\""
    if (v.splitOn want).length < 2 then throw (IO.userError s!"fltops: {src}: expected {want}, got {v}")
  IO.println "float operators: arithmetic, unary plus and minus, comparisons, logical operators, conditions, ?:, ++, -- and compound assignment on float and double as gcc and clang give their bits, NaNs propagated as SSE does; %, the bitwise operators, shifts and a floating switch rejected, each for its reason"

-- floating calls, float.h and constant expressions
-- (tests/locations/fltcalls.c): each case's bits or value as gcc and clang
-- give them at -O0, each with its own float.h, through a driver printing
-- every case, in both modes; a mismatched call through a declaration
-- without a prototype traps argType on its line; a float past printf's format is cast to
-- double; the rejections, each for its reason
private def runFltCalls : IO Unit := do
  let src ← IO.FS.readFile "tests/locations/fltcalls.c"
  let fe ← IO.Process.output { cmd := "python3", args := #["frontend/c_to_json.py", "tests/locations/fltcalls.c"] }
  let prog : CProgram ← ofExcept (do (Lean.fromJson? (← Lean.Json.parse fe.stdout) : Except String CProgram))
  let vp ← ofExcept (fullPipeline prog |>.mapError (fun e => s!"fltcalls: {repr e}"))
  let ks (n : Nat) : List Int := (List.range n).map Int.ofNat
  let cases : List (String × List Int) := [("calls", ks 10), ("statics", ks 31), ("consts", ks 7),
    ("limits", ks 29)]
  let run (fn : String) (k : Int) (d : Bool) := runProgram vp fn [.scalar (vi32 k)] 100000 d
  let mut got : List String := []
  for (fn, xs) in cases do
    for k in xs do
      let r := run fn k false
      let v ← match r with
        | .ok (.done (some (.int _ v))) => pure v
        | r => throw (IO.userError s!"fltcalls: {fn}({k}): {repr r}")
      if (run fn k true).toOption != r.toOption then
        throw (IO.userError s!"fltcalls: {fn}({k}): detection mode gives {repr (run fn k true)}")
      got := got ++ [toString v]
  let rows := cases.flatMap fun (fn, xs) => xs.map (fn, ·)
  -- the task's named values: 1.0 / 3, 2 as a float, 2.5 * 2 as an int,
  -- (int)2.5 as an array length and case (int)3.9; and 0.0 / 0.0 in a
  -- static's initializer, the positive default NaN; 1 ? 0.5 : 2.0 and
  -- 0.5 + 0.0 ? 7.9 * 1 : 1 to an int there
  for (row, v) in [(("statics", (0 : Int)), "4599676419421066581"), (("statics", 1), "1073741824"),
      (("statics", 2), "5"), (("statics", 16), "9221120237041090560"), (("consts", 0), "8"),
      (("consts", 3), "39"), (("statics", 23), "4602678819172646912"), (("statics", 25), "7"),
      (("statics", 29), "9221120237041090560")] do
    if (rows.zip got).lookup row != some v then
      throw (IO.userError s!"fltcalls: {row}: {(rows.zip got).lookup row}, not {v}")
  let calls := rows.map fun (fn, k) => s!"    printf(\"%llu\\n\", (unsigned long long){fn}({k}));\n"
  let tmpDir := "/tmp/lean_fltcalls_diff"
  IO.FS.createDirAll tmpDir
  IO.FS.writeFile s!"{tmpDir}/t.c" ("#include <stdio.h>\n" ++ src ++ "\nint main(void) {\n" ++
    String.join calls ++ "    return 0;\n}\n")
  -- clang warns by default of every call through a declaration without a
  -- prototype, as runNoProto's build
  for (cc, name, off) in [("/usr/bin/gcc", "gcc", "-Wall"),
      ("/usr/bin/clang", "clang", "-Wno-deprecated-non-prototype")] do
    let bin := s!"{tmpDir}/t_{name}"
    let c ← IO.Process.output { cmd := cc, args := #["-std=c11", "-Wall", "-Wextra", "-Werror", off, "-O0",
      "-o", bin, s!"{tmpDir}/t.c"] }
    if c.exitCode != 0 then throw (IO.userError s!"fltcalls: {name} compile failed:\n{c.stderr}")
    let r ← IO.Process.output { cmd := bin, args := #[] }
    let out := r.stdout.splitOn "\n" |>.filter (!·.isEmpty)
    if r.exitCode != 0 || out != got then
      let diff := ((rows.zip (out.zip got)).filter fun (_, o, w) => o != w).take 20
      throw (IO.userError s!"fltcalls: {name} differs at {diff}")
  -- C11 6.5.2.2p6: a float to an int parameter and an int to a double one
  -- through a declaration without a prototype, on their lines
  let lines := src.splitOn "\n"
  let lineOf (s : String) : Nat := ((lines.findIdx? (fun l => (l.splitOn s).length > 1)).getD 0) + 1
  for (k, t, s) in [((0 : Int), Trap.argType "ival", "return ival(y);"),
      (1, .argType "twice", "return (int)twice(3);")] do
    for d in [false, true] do
      match run "bad" k d with
      | .ok (.trapped t' (some l)) =>
        if t' != t || l.line != lineOf s then
          throw (IO.userError s!"fltcalls: bad({k}) detect={d}: {repr t'} on line {l.line}")
      | r => throw (IO.userError s!"fltcalls: bad({k}) detect={d}: expected {repr t}, got {repr r}")
  let path := "/tmp/lean_fltcalls.c"
  let pipe (src : String) : IO (Except String ValidatedProgram) := do
    IO.FS.writeFile path (src ++ "\n")
    let fe ← IO.Process.output { cmd := "python3", args := #["frontend/c_to_json.py", path] }
    if fe.exitCode != 0 then return .error fe.stderr
    match (do (Lean.fromJson? (← Lean.Json.parse fe.stdout) : Except String CProgram)) with
    | .error e => return .error e
    | .ok prog => return fullPipeline prog |>.mapError (toString ∘ repr)
  -- 6.5.2.2p7: a float past printf's format is cast to double
  let pvp ← IO.ofExcept (← pipe "#include <stdio.h>\nint f(void) { float x = 1; return printf(\"\\n\", x); }")
  let body := ((pvp.prog.functions.find? (·.name == "f")).map (·.body.map stripLocs)).getD []
  let cast := body.any fun s => match s with
    | .decl _ _ (some (.call "printf" [_, .cast (.float true false) (.var "x")])) => true
    | _ => false
  if !cast then throw (IO.userError s!"fltcalls: printf's float argument elaborates to {repr body}")
  -- 6.6p8: a ?: in a static's initializer is its chosen arm, cast to the
  -- ?:'s type
  let initOf (n : String) := (vp.prog.statics.find? (·.name == n)).bind (·.init)
  match initOf "sq", initOf "sqf" with
  | some (.cast (.float true false) (.fltlit true 4602678819172646912)),
    some (.cast (.float false false) (.fltlit false 1075838976)) => pure ()
  | a, b => throw (IO.userError s!"fltcalls: sq and sqf elaborate to {repr a} and {repr b}")
  for (src, want) in [
      -- 6.7.6.3p15: a float parameter the promotions change
      ("double k(); double k(float x) { return x; }", "ConflictingTypes \"k\""),
      ("#include <stdio.h>\nint f(void) { float x = 1; return printf(\"%d\\n\", x); }",
        "%d: argument 2 does not have the type it takes"),
      ("#include <stdio.h>\nint f(void) { double x = 1; return printf(\"%Lf\\n\", x); }",
        "%L: long double"),
      -- 6.6p4: out of the static's type, or an integer overflow
      ("static int i = 1e10; int f(void) { return i; }", "NotConstantInit \"i\""),
      ("static int i = (int)1e10; int f(void) { return i; }", "NotConstantInit \"i\""),
      ("static unsigned u = -1.0; int f(void) { return (int)u; }", "NotConstantInit \"u\""),
      ("static double d = 2147483647 + 1 + 0.5; int f(void) { return d > 0; }", "NotConstantInit \"d\""),
      ("static int i = 1 ? 1e10 : 0; int f(void) { return i; }", "NotConstantInit \"i\""),
      -- 6.6p8: a ?: arm not a constant
      ("double x; static double d = 1 ? 0.5 : x; int f(void) { return d > 0; }", "NotConstantInit \"d\""),
      -- 6.6p6: a floating constant only as a cast's immediate operand
      ("int a[(int)(2.5 * 2)]; int f(void) { return sizeof a; }",
        "array length is not an integer constant expression"),
      ("int f(int k) { switch (k) { case (int)(2.5 * 2): return 1; } return 0; }", "NotConstant"),
      ("int f(int k) { switch (k) { case (int)-2.5: return 1; } return 0; }", "NotConstant"),
      ("int f(int k) { switch (k) { case 2.5: return 1; } return 0; }", "NotConstant"),
      ("int f(int k) { switch (k) { case (int)1e10: return 1; } return 0; }", "NotConstant"),
      ("enum { E = (int)(2.5 * 2) }; int f(void) { return E; }",
        "E's value is not an integer constant expression"),
      ("struct s { unsigned x : (int)(2.5 * 2); }; int f(void) { struct s v = {1}; return (int)v.x; }",
        "bit-field x's width is not an integer constant expression"),
      ("_Static_assert((int)(2.5 * 2) == 5, \"x\"); int f(void) { return 0; }", "NotConstant")] do
    let v ← match ← pipe src with
      | .error e => pure e
      | .ok _ => pure "accepted"
    if (v.splitOn want).length < 2 then throw (IO.userError s!"fltcalls: {src}: expected {want}, got {v}")
  IO.println "float calls: floating parameters and results, a float argument promoted to double without a prototype and past a format, float.h's values, and floating constant expressions in static initializers and integer constant expressions as gcc and clang give them"

-- a statement sees its own exposures (TS 6010): an object a statement's
-- expressions expose is exposed for all of them, so a round trip through an
-- integer, a pointer copied byte by byte and a struct holding one keep
-- their object in the statement that exposes it, in every statement kind
-- that evaluates: a return, an object's and a scalar's initializer, a
-- scalar assignment, either store, an if's and a while's condition, a
-- loop's retest, and a call's argument where the call initializes, assigns
-- or is the statement, the round trip the first exposure of x in each, so
-- each fails if its rule evaluated without `seen`; two round trips nested in
-- one statement too, where the second exposure is found only once the first
-- is taken (the fixed point in `seen`); an object exposed only
-- after it ends still gives no provenance, and a synthesis sequenced before
-- the exposure succeeds too, where TS 6010 gives no provenance (that input
-- is not reported). An unsequenced check is its own statement, and its
-- lvalues are reached through an integer here, so it needs the exposures
-- too (`exposes`'s unseq case); a cast to _Bool exposes nothing. The struct
-- copy, the synthesis before the exposure and the _Bool program are this
-- allocator's layout: b sits 8 bytes past a. One program is a
-- strict-aliasing case (`alias`), the nested round trip written through an
-- `unsigned long *` lvalue: it reads an `int *` object through a type 6.5p7
-- does not allow, so detection mode traps there while defined mode keeps
-- its value; every other read of a pointer's bytes here is at a character
-- type
private def runExposure : IO Unit := do
  for (name, src, v, alias) in [
      ("a round trip through an integer",
        "int f(int k) { int x = k; return *(int *)(unsigned long)&x; }",
        (.ok 5 : Except Trap Int), false),
      -- the same round trip in each other statement that evaluates
      ("a round trip in an object's initializer",
        "int f(int k) { int x = k; int y = *(int *)(unsigned long)&x; int *py = &y; return *py; }",
        .ok 5, false),
      ("a round trip stored to an element",
        "int f(int k) { int x = k; int a[2]; a[0] = *(int *)(unsigned long)&x; return a[0]; }",
        .ok 5, false),
      ("a round trip stored through",
        "int f(int k) { int x = 0; *(int *)(unsigned long)&x = k; return x; }",
        .ok 5, false),
      ("a round trip in an if's condition",
        "int f(int k) { int x = k; if (*(int *)(unsigned long)&x == k) return 5; return 0; }",
        .ok 5, false),
      ("a round trip in a call's argument",
        "int g(int *p) { return *p; } int f(int k) { int x = k; return g((int *)(unsigned long)&x); }",
        .ok 5, false),
      ("a round trip in a scalar's initializer",
        "int f(int k) { int x = k; int y = *(int *)(unsigned long)&x; return y; }",
        .ok 5, false),
      ("a round trip assigned to a scalar",
        "int f(int k) { int x = k; int y = 0; y = *(int *)(unsigned long)&x; return y; }",
        .ok 5, false),
      ("a round trip in a while's condition",
        "int f(int k) { int x = k; int n = 0; while (*(int *)(unsigned long)&x > n) n++; return n; }",
        .ok 5, false),
      -- the first test's || skips the round trip, so the retest exposes x
      ("a round trip in a loop's retest",
        "int f(int k) { int x = k; int n = 0; " ++
          "while (n == 0 || *(int *)(unsigned long)&x != k) n = n + 4; return n + 1; }",
        .ok 5, false),
      ("a round trip in an assigning call's argument",
        "int g(int *p) { return *p; } int f(int k) { int x = k; int y = 0; " ++
          "y = g((int *)(unsigned long)&x); return y; }",
        .ok 5, false),
      ("a round trip in a call statement's argument",
        "void s(int *p, int k) { *p = k; } int f(int k) { int x = 0; " ++
          "s((int *)(unsigned long)&x, k); return x; }",
        .ok 5, false),
      ("a pointer copied byte by byte",
        "int f(int k) { int b = k; int *pb = &b; unsigned char *y = (unsigned char *)&pb; " ++
          "return *(int *)((unsigned long)y[0] | ((unsigned long)y[1] << 8) | " ++
          "((unsigned long)y[2] << 16) | ((unsigned long)y[3] << 24) | " ++
          "((unsigned long)y[4] << 32) | ((unsigned long)y[5] << 40) | " ++
          "((unsigned long)y[6] << 48) | ((unsigned long)y[7] << 56)); }", .ok 5, false),
      ("a struct holding a pointer copied byte by byte",
        "struct S { int *p; }; int f(int k) { int a = k; int b = k + 1; struct S s; struct S t; " ++
          "s.p = &a; unsigned char *d = (unsigned char *)&t; unsigned char *y = (unsigned char *)&s; " ++
          "for (int i = 0; i < 8; i++) d[i] = y[i]; d[0] = (unsigned char)(d[0] + 8); " ++
          "return (int)((unsigned long)&b & 0) + *t.p; }", .ok 6, false),
      -- the inner cast exposes p, and only then does the character read of
      -- p's own bytes expose a: one pass finds the first exposure alone
      ("two round trips in one statement",
        "int f(int k) { int a = k + 1; int *p = &a; return *(int *)(" ++
          "(unsigned long)((unsigned char *)(unsigned long)&p)[0] | " ++
          "((unsigned long)((unsigned char *)(unsigned long)&p)[1] << 8) | " ++
          "((unsigned long)((unsigned char *)(unsigned long)&p)[2] << 16) | " ++
          "((unsigned long)((unsigned char *)(unsigned long)&p)[3] << 24) | " ++
          "((unsigned long)((unsigned char *)(unsigned long)&p)[4] << 32) | " ++
          "((unsigned long)((unsigned char *)(unsigned long)&p)[5] << 40) | " ++
          "((unsigned long)((unsigned char *)(unsigned long)&p)[6] << 48) | " ++
          "((unsigned long)((unsigned char *)(unsigned long)&p)[7] << 56)); }", .ok 6, false),
      -- the same shape through an unsigned long lvalue: the read that takes
      -- the exposure is itself a 6.5p7 violation (§5.14)
      ("two round trips through a punned lvalue",
        "int f(int k) { int a = k + 1; int *p = &a; " ++
          "return *(int *)*(unsigned long *)(unsigned long)&p; }", .ok 6, true),
      ("an object exposed after it ends",
        "int f(int k) { int *d = 0; int *pt = 0; { int t = k; pt = &t; } " ++
          "unsigned char *x = (unsigned char *)&d; unsigned char *y = (unsigned char *)&pt; " ++
          "for (int i = 0; i < 8; i++) x[i] = y[i]; " ++
          "return (*(unsigned char *)&pt & 0) + *d; }", .error .oobDeref, false),
      ("a synthesis before the exposure",
        "int f(int k) { int a = k; int b = k + 1; int *p = &a; int *pb = &b; int *q = p; " ++
          "unsigned char *x = (unsigned char *)&q; x[0] = (unsigned char)(x[0] + 8); " ++
          "return *q + (*(unsigned char *)&pb & 0); }", .ok 6, false),
      -- the check reads x through a round trip, so without the exposure its
      -- lvalue has no object and the clash with x++ goes unreported
      ("a check reading through an integer",
        "int f(int k) { int x = k; return x++ + *(int *)(unsigned long)&x; }",
        .error .unsequenced, false),
      ("a check storing through an integer",
        "int f(int k) { int x = k; *(int *)(unsigned long)&x = x++; return x; }",
        .error .unsequenced, false),
      -- (_Bool)pb compares with null and exposes nothing, so the address 8
      -- past a has no object and the read through it traps
      ("a cast to _Bool exposes nothing",
        "int f(int k) { int a = k; int b = k + 1; int *pa = &a; int *pb = &b; " ++
          "unsigned long ua = (unsigned long)pa; _Bool t = (_Bool)pb; " ++
          "int *q = (int *)(ua + 8); return *q + (int)t; }", .error .oobDeref, false)] do
    for d in [false, true] do
      let got ← runSrc src [.scalar (vi32 5)] d
      if alias && d then
        match got with
        | .trapped .aliasViolation _ => pure ()
        | r => throw (IO.userError
            s!"exposure: {name} in detection mode: expected Trap.aliasViolation, got {repr r}")
      else
        match got, v with
        | .trapped t _, .error t' =>
          if t != t' then throw (IO.userError s!"exposure: {name}: expected {repr t'}, got {repr t}")
        | .done (some (.int _ r)), .ok v' =>
          if r != v' then throw (IO.userError s!"exposure: {name}: expected {v'}, got {r}")
        | r, _ => throw (IO.userError s!"exposure: {name}: expected {repr v}, got {repr r}")
  IO.println "exposure: a statement sees its own exposures: a round trip through an integer in every statement that evaluates, a byte copy, two nested round trips and an unsequenced check's lvalues keep their object; an object exposed after it ends, and a cast to _Bool, give none; the punned nested round trip traps in detection mode"

-- casts between pointers and integers (tests/locations/ptrints.c): each
-- value gcc and clang give at -O0 and -O2, none of them an address, and
-- detection mode changes none of them; a narrowing cast truncates in
-- defined mode and traps in detection mode; the casts C rejects are
-- rejected, each for its reason
private def runPtrInts : IO Unit := do
  let fe ← IO.Process.output { cmd := "python3", args := #["frontend/c_to_json.py", "tests/locations/ptrints.c"] }
  let prog : CProgram ← ofExcept (do (Lean.fromJson? (← Lean.Json.parse fe.stdout) : Except String CProgram))
  let vp ← ofExcept (fullPipeline prog |>.mapError (fun e => s!"ptrints: {repr e}"))
  let run (k : Int) (d : Bool) := runProgram vp "f" [.scalar (vi32 k)] 10000 d
  for (k, v) in [(0, 0), (1, 9), (2, 12), (3, 11), (4, 11), (5, 11), (7, 10), (8, 8), (9, 10),
      (10, 44), (11, 12)] do
    match run k false with
    | .ok (.done (some (.int _ v'))) =>
      if v' != v then throw (IO.userError s!"ptrints: f({k}): expected {v}, got {v'}")
    | r => throw (IO.userError s!"ptrints: f({k}): expected {v}, got {repr r}")
    if (run k true).toOption != (run k false).toOption then
      throw (IO.userError s!"ptrints: f({k}): detection mode gives {repr (run k true)}")
  -- an address no exposed block holds is copied and compared (f(5)), but a
  -- read through it is outside every object
  match run 6 false with
  | .ok (.trapped .oobDeref (some l)) =>
    if l.line != 51 then throw (IO.userError s!"ptrints: f(6): expected line 51, got {l.line}")
  | r => throw (IO.userError s!"ptrints: f(6): expected Trap.oobDeref, got {repr r}")
  -- a cast of an address to a type too narrow for it truncates, as gcc and
  -- clang do, and traps in detection mode (6.3.2.3p6); going through an
  -- address type first is a conversion between integers, which C defines
  let narrow := "int f(int k) { int x = k; unsigned long u = (unsigned long)&x; " ++
    "unsigned char a = (unsigned char)&x; unsigned char b = (unsigned char)u; " ++
    "return (a == b) * 10 + (int)(u != 0); }"
  match ← runSrc narrow [.scalar (vi32 3)] with
  | .done (some (.int _ 11)) => pure ()
  | r => throw (IO.userError s!"ptrints: a narrowing cast: expected 11, got {repr r}")
  match ← runSrc narrow [.scalar (vi32 3)] true with
  | .trapped .addrTruncated _ => pure ()
  | r => throw (IO.userError s!"ptrints: a narrowing cast in detection mode: expected Trap.addrTruncated, got {repr r}")
  -- addresses start above 2^32, as on x86-64, so a 32-bit destination
  -- truncates in defined mode and traps too (§5.13)
  let wide := "int f(int k) { int x = k; unsigned long u = (unsigned long)&x; " ++
    "unsigned a = (unsigned)&x; unsigned b = (unsigned)u; " ++
    "return (a == b) * 10 + (int)(u > 4294967295ul); }"
  match ← runSrc wide [.scalar (vi32 3)] with
  | .done (some (.int _ 11)) => pure ()
  | r => throw (IO.userError s!"ptrints: a 32-bit destination: expected 11, got {repr r}")
  match ← runSrc wide [.scalar (vi32 3)] true with
  | .trapped .addrTruncated _ => pure ()
  | r => throw (IO.userError
      s!"ptrints: a 32-bit destination in detection mode: expected Trap.addrTruncated, got {repr r}")
  -- a 64-bit destination holds every address, so a negative sentinel
  -- round trips through intptr_t in both modes, as gcc, clang and their
  -- sanitizers run it
  let sentinel := "typedef long intptr_t; int f(int k) { void *p = (void *)(intptr_t)-1; " ++
    "intptr_t i = (intptr_t)p; return (i == -1) * k; }"
  for d in [false, true] do
    match ← runSrc sentinel [.scalar (vi32 1)] d with
    | .done (some (.int _ 1)) => pure ()
    | r => throw (IO.userError s!"ptrints: a sentinel through intptr_t (detect {d}): expected 1, got {repr r}")
  -- an integer cast to a pointer type its address is not aligned for keeps
  -- the address in defined mode, as gcc and clang do, and traps in detection
  -- mode, the stricter direction of the deviation table (§5.12, §5.13)
  let tagged := "int f(int k) { int a = k; unsigned long u = (unsigned long)&a; " ++
    "int *q = (int *)(u | 1); return (int)((unsigned long)q == (u | 1)); }"
  match ← runSrc tagged [.scalar (vi32 3)] with
  | .done (some (.int _ 1)) => pure ()
  | r => throw (IO.userError s!"ptrints: an unaligned integer cast to a pointer: expected 1, got {repr r}")
  match ← runSrc tagged [.scalar (vi32 3)] true with
  | .trapped .misaligned _ => pure ()
  | r => throw (IO.userError
      s!"ptrints: an unaligned integer cast to a pointer in detection mode: expected Trap.misaligned, got {repr r}")
  -- the same trap on a program C defines throughout: the tag is cleared on
  -- the pointer side, so nothing is ever accessed through the unaligned
  -- pointer and gcc, clang and both sanitizer builds give k. no sanitizer
  -- flags a cast alone, so the oracle calls every input of such a program
  -- defined and detection mode reports it, which is why no corpus program
  -- tags on the pointer side (§5.13)
  let ptrSide := "int f(int k) { int a = k; unsigned long u = (unsigned long)&a; " ++
    "int *p = (int *)(u | 1); p = (int *)((unsigned long)p & ~(unsigned long)1); return *p; }"
  match ← runSrc ptrSide [.scalar (vi32 5)] with
  | .done (some (.int _ 5)) => pure ()
  | r => throw (IO.userError
      s!"ptrints: a tag cleared on the pointer side: expected 5, got {repr r}")
  match ← runSrc ptrSide [.scalar (vi32 5)] true with
  | .trapped .misaligned _ => pure ()
  | r => throw (IO.userError
      s!"ptrints: a tag cleared on the pointer side in detection mode: expected Trap.misaligned, got {repr r}")
  -- an int keeps only the low half of an address, so the rebuilt pointer
  -- is outside every object, as a native run crashes on it; the cast from
  -- the pointer itself traps first in detection mode (§5.13)
  for (name, src, t) in [
      ("a narrow integer cast to a pointer",
        "int f(int k) { int a = k; unsigned long u = (unsigned long)&a; " ++
          "int n = (int)u; int *p = (int *)n; return *p; }", Trap.oobDeref),
      ("an address cast to int and back",
        "int f(int k) { int a = k; int n = (int)&a; int *p = (int *)n; return *p; }",
        Trap.addrTruncated)] do
    for d in [false, true] do
      match ← runSrc src [.scalar (vi32 5)] d with
      | .trapped t' _ =>
        if t' != (if d then t else .oobDeref) then
          throw (IO.userError s!"ptrints: {name}: expected {repr (if d then t else .oobDeref)}, got {repr t'}")
      | r => throw (IO.userError s!"ptrints: {name}: expected a trap, got {repr r}")
  -- a dangling pointer cast to an integer is a use of it, not a copy (D8)
  match ← runSrc ("int *dangle(int k) { int v = k; int *p = &v; return p; } " ++
      "int f(int k) { int *d = dangle(k); unsigned long u = (unsigned long)d; return u != 0; }")
      [.scalar (vi32 5)] with
  | .trapped .deadPtrUse _ => pure ()
  | r => throw (IO.userError s!"ptrints: a dangling pointer cast to an integer: expected Trap.deadPtrUse, got {repr r}")
  -- the elaborated program renders as C gcc compiles
  IO.FS.writeFile "/tmp/lean_ptrints_render.c" (render vp.prog)
  -- translation_validate.sh's flags for an elaborated render
  let cc ← IO.Process.output { cmd := "gcc", args := #["-std=c11", "-Wall", "-Wextra", "-Werror",
    "-Wno-unused-variable", "-c", "/tmp/lean_ptrints_render.c", "-o", "/tmp/lean_ptrints_render.o"] }
  if cc.exitCode != 0 then throw (IO.userError s!"ptrints: rendered program does not compile: {cc.stderr}")
  let path := "/tmp/lean_ptrints.c"
  -- a front-end rejection prints its reason on stderr, with no JSON
  let verdict (src : String) : IO String := do
    IO.FS.writeFile path (src ++ "\n")
    let fe ← IO.Process.output { cmd := "python3", args := #["frontend/c_to_json.py", path] }
    if fe.exitCode != 0 then pure fe.stderr
    else match (do (Lean.fromJson? (← Lean.Json.parse fe.stdout) : Except String CProgram)) with
      | .error e => pure e
      | .ok prog => match fullPipeline prog with
        | .error e => pure (toString (repr e))
        | .ok _ => pure "accepted"
  for (src, want) in [
      ("int f(void){ int x = 1; unsigned long u = &x; return (int)u; }", "NotAssignable"),
      ("int f(void){ unsigned long u = 4096; int *p = u; return *p; }", "NotAssignable"),
      ("struct S { int x; }; int f(void){ struct S s; s.x = 1; int *p = (int *)s; return *p; }",
        "BadCast"),
      ("int f(void){ int x = 1; int *p = &x; return ((int[2])p)[0]; }", "Cast to non-scalar")] do
    let got ← verdict src
    if (got.splitOn want).length < 2 then throw (IO.userError s!"ptrints: {src}: expected {want}, got {got}")
  IO.println "ptrints: casts between pointers and integers as gcc and clang run them; a narrowing cast traps in detection mode; casts C rejects rejected, each for its reason"

-- object alignment: the x86-64 System V ABI (3.1.2) gives an array variable
-- of 16 bytes or more at least 16-byte alignment, so (uintptr_t)&a[0] % 16
-- is 0 for an int[4], a file-scope int[8], an array argument's placed block
-- and a char[16] under gcc and clang at -O0 and -O2 alike, and must be 0
-- here too. Below the threshold the ABI fixes nothing and the builds
-- disagree among themselves (a char[8] is 8 past a multiple of 16 under
-- gcc -O0 and 0 under gcc -O2), so those cases are held to the object's own
-- alignment, which is all C and the ABI give. _Alignof keeps typeAlign
private def runObjAlign : IO Unit := do
  -- objAlign's threshold, on the types themselves
  let ca (n : Nat) : CType := .array (.scalar ⟨false, .char_⟩ false) n
  let ia (n : Nat) : CType := .array (.scalar ⟨true, .int_⟩ false) n
  for (ty, oa, ta) in [(ca 16, 16, 1), (ca 15, 1, 1), (ia 4, 16, 4), (ia 3, 4, 4),
      (.array (ia 3) 2, 16, 4), (.struct "pair" 8 4 false, 4, 4),
      (.scalar ⟨true, .int_⟩ false, 4, 4)] do
    if objAlign ty != oa || typeAlign ty != ta then
      throw (IO.userError
        s!"objalign: {repr ty}: expected objAlign {oa} typeAlign {ta}, got {objAlign ty} {typeAlign ty}")
  -- the 5-byte pads leave the allocator's next address off 16, so an array
  -- placed at its type's alignment alone would land off 16 and be caught
  let fSrc :=
    "typedef unsigned long uintptr_t;\n" ++
    "struct pair { int x; int y; };\n" ++
    "static char pads[5];\n" ++
    "static int gl[8];\n" ++
    "int f(int k, int *p) {\n" ++
    "    char pad[5];\n" ++
    "    int a[4];\n" ++
    "    char c16[16];\n" ++
    "    char c8[8];\n" ++
    "    struct pair st;\n" ++
    "    pads[0] = (char)k;\n" ++
    "    pad[0] = (char)k;\n" ++
    "    a[0] = k;\n" ++
    "    c16[0] = (char)k;\n" ++
    "    c8[0] = (char)k;\n" ++
    "    st.x = k;\n" ++
    "    st.y = k;\n" ++
    "    if (k == 0) return (int)((uintptr_t)&a[0] % 16);\n" ++
    "    if (k == 1) return (int)((uintptr_t)&gl[0] % 16);\n" ++
    "    if (k == 2) return (int)((uintptr_t)p % 16);\n" ++
    "    if (k == 3) return (int)((uintptr_t)&c16[0] % 16);\n" ++
    "    if (k == 4) return (int)((uintptr_t)&c8[0] % 16);\n" ++
    "    if (k == 5) return (int)((uintptr_t)&st % 16);\n" ++
    "    return pads[0] + pad[0] + a[0] + c16[0] + c8[0] + st.x;\n" ++
    "}\n"
  -- the alignment each case's object has: 16 for the four arrays of 16
  -- bytes or more, its type's for the char[8] and the struct
  let aligns : List Nat := [16, 16, 16, 16, 1, 4]
  let arr : Arg := .array #[vi32 0, vi32 1, vi32 2, vi32 3, vi32 4, vi32 5, vi32 6, vi32 7]
  let mut lean : List Int := []
  for k in List.range 6 do
    match ← runSrc fSrc [.scalar (vi32 k), arr] with
    | .done (some (.int _ v)) => lean := lean ++ [v]
    | r => throw (IO.userError s!"objalign: f({k}): expected a residue, got {repr r}")
  let cSrc :=
    "#include <stdio.h>\n" ++ fSrc ++
    "int main(void) {\n" ++
    "    int arr[8];\n" ++
    "    for (int i = 0; i < 8; i++) arr[i] = i;\n" ++
    "    for (int k = 0; k < 6; k++) printf(\"%d\\n\", f(k, arr));\n" ++
    "    return 0;\n" ++
    "}\n"
  let tmpDir := "/tmp/lean_objalign"
  let _ ← IO.Process.output { cmd := "mkdir", args := #["-p", tmpDir] }
  IO.FS.writeFile s!"{tmpDir}/t.c" cSrc
  for (compilerPath, compilerName) in [("/usr/bin/gcc", "gcc"), ("/usr/bin/clang", "clang")] do
    if !(← System.FilePath.pathExists compilerPath) then
      throw (IO.userError s!"objalign: compiler not found: {compilerPath}")
    for opt in ["-O0", "-O2"] do
      let binFile := s!"{tmpDir}/t_{compilerName}{opt}"
      let flags := #["-std=c11", "-Wall", "-Wextra", "-Werror", opt, "-o", binFile,
                     s!"{tmpDir}/t.c"]
      let cc ← IO.Process.output { cmd := compilerPath, args := flags }
      if cc.exitCode != 0 then
        throw (IO.userError s!"objalign: {compilerName} {opt} compile failed:\n{cc.stderr}")
      let run ← IO.Process.output { cmd := binFile, args := #[] }
      if run.exitCode != 0 then throw (IO.userError s!"objalign: {compilerName} {opt} run failed")
      let cOut := run.stdout.splitOn "\n" |>.filter (!·.isEmpty)
      if cOut.length != 6 then
        throw (IO.userError
          s!"objalign: {compilerName} {opt}: got {cOut.length} lines, expected 6")
      for (k, (got, (lv, a))) in (List.range 6).zip (cOut.zip (lean.zip aligns)) do
        let .some nv := parseDecIntLocal got
          | throw (IO.userError s!"objalign: {compilerName} {opt}: f({k}): unreadable {got}")
        if nv % (a : Int) != 0 then
          throw (IO.userError
            s!"objalign: {compilerName} {opt}: f({k}) = {nv} is not a multiple of {a}")
        if lv % (a : Int) != 0 then
          throw (IO.userError s!"objalign: lean: f({k}) = {lv} is not a multiple of {a}")
        -- at 16 the ABI fixes the residue itself, so every build agrees
        if a == 16 && lv != nv then
          throw (IO.userError s!"objalign: f({k}): lean={lv} {compilerName} {opt}={nv}")
  IO.println "object alignment: an array variable of 16 bytes or more is 16-byte aligned, as gcc and clang place it"

-- effective types (C11 6.5p6-7): a declared object's types at each offset,
-- and the lvalue types 6.5p7 allows for each. The layouts are initConfig's,
-- from layoutOf; the blocks are allocObjs' and placeArray's, each with its
-- object's declared type at offset 0
private def runEffTypes : IO Unit := do
  let ti : CType := .scalar ⟨true, .int_⟩ false
  let tsh : CType := .scalar ⟨true, .short_⟩ false
  let tuc : CType := .scalar ⟨false, .char_⟩ false
  let tsc : CType := .scalar ⟨true, .char_⟩ false
  let tpc : CType := .scalar mkCharType false
  let inner : CType := .struct "inner" 8 4 false
  let outer : CType := .struct "outer" 16 4 false
  let un : CType := .struct "un" 4 4 false
  let defs : List CStructDef :=
    [{ name := "inner", isUnion := false, fields := [("x", ti), ("y", tsh)] },
     { name := "outer", isUnion := false, fields := [("in", inner), ("arr", .array ti 2)] },
     { name := "un", isUnion := true, fields := [("i", ti), ("p", .array tsh 2), ("c", tuc)] },
     { name := "sw", isUnion := false, fields := [("s", tsc)] },
     { name := "pw", isUnion := false, fields := [("s", tpc)] }]
  for d in defs do
    let (_, size, align) := layoutOf d
    let want := match d.name with
      | "inner" => (8, 4) | "outer" => (16, 4) | "sw" | "pw" => (1, 1) | _ => (4, 4)
    if (size, align) != want then
      throw (IO.userError s!"eff types: {d.name}: expected size and align {want}, got {(size, align)}")
  let ls := defs.foldl (fun ls d =>
    ls.insert d.name ((layoutOf d).1.map (fun (_, ty, off) => (ty, off)))) ∅
  let m : Mem := { Mem.empty with layouts := ls }
  -- one block per object, as allocObjs leaves them, and one with nothing
  -- recorded, as allocated storage is until a store gives it a type
  let objs : List (String × CType × Nat × Nat) :=
    [("o", outer, 16, 4), ("u", un, 4, 4), ("a", .array ti 3, 12, 16),
     ("p", .ptr ti false, 8, 8), ("c", .array tuc 4, 4, 1), ("raw", ti, 4, 4),
     ("pc", tpc, 1, 1), ("sc", tsc, 1, 1)]
  let mut mem := m
  let mut ids : Std.HashMap String BlockId := ∅
  for (n, ty, size, align) in objs do
    let some (m', b) := alloc mem size align
      | throw (IO.userError s!"eff types: {n}: out of memory")
    mem := if n == "raw" then m' else setEffTy m' b 0 ty
    ids := ids.insert n b
  let bid (n : String) : IO BlockId := match ids[n]? with
    | some b => pure b
    | none   => throw (IO.userError s!"eff types: no block for {n}")
  let o ← bid "o"; let u ← bid "u"; let a ← bid "a"
  let p ← bid "p"; let c ← bid "c"; let raw ← bid "raw"
  let pc ← bid "pc"; let sc ← bid "sc"
  -- the subobject types at each offset: a member's, every member of a union
  -- at 0, an array's element, and none in padding
  for (name, got, want) in [
      ("outer at 0", effTypesAt mem o 0, [outer, inner, ti]),
      ("inner.y at 4", effTypesAt mem o 4, [tsh]),
      ("outer.arr at 8", effTypesAt mem o 8, [.array ti 2, ti]),
      ("inner's padding at 6", effTypesAt mem o 6, []),
      ("a union at 0", effTypesAt mem u 0, [un, ti, .array tsh 2, tsh, tuc]),
      ("an array at 0", effTypesAt mem a 0, [.array ti 3, ti]),
      ("an array element at 4", effTypesAt mem a 4, [ti]),
      ("nothing recorded", effTypesAt mem raw 0, [])] do
    if got != want then
      throw (IO.userError s!"eff types: {name}: expected {repr want}, got {repr got}")
  -- the lvalue types 6.5p7 allows there
  for (name, got, want) in [
      ("its own type", aliasOk mem ti a 4, true),
      ("its own type, const", aliasOk mem (.scalar ⟨true, .int_⟩ true) a 4, true),
      ("the unsigned counterpart", aliasOk mem (.scalar ⟨false, .int_⟩ false) a 4, true),
      ("char", aliasOk mem (.scalar mkCharType false) o 6, true),
      ("signed char", aliasOk mem (.scalar ⟨true, .char_⟩ false) o 6, true),
      ("unsigned char", aliasOk mem tuc o 6, true),
      ("a union's int member", aliasOk mem ti u 0, true),
      ("a union's array member", aliasOk mem (.array tsh 2) u 0, true),
      ("a union's char member", aliasOk mem tuc u 0, true),
      ("the whole struct", aliasOk mem outer o 0, true),
      ("a member struct at its own offset", aliasOk mem inner o 0, true),
      ("a union holding the int object's type", aliasOk mem un a 4, true),
      -- plain char is the counterpart of neither (6.2.5p15): the first is a
      -- missed report kept (docs §5.14), the reverse refused
      ("a struct holding signed char over a plain char", aliasOk mem (.struct "sw" 1 1 false) pc 0, true),
      ("a struct holding plain char over a signed char", aliasOk mem (.struct "pw" 1 1 false) sc 0, false),
      ("a block with nothing recorded", aliasOk mem tsh raw 0, true),
      ("a different rank", aliasOk mem tsh a 4, false),
      ("int * through void **", aliasOk mem (.ptr (.ptr (.void false) false) false) p 0, false),
      ("_Bool over a character object", aliasOk mem (.scalar ⟨false, .bool_⟩ false) c 0, false),
      ("an int lvalue in padding", aliasOk mem ti o 6, false),
      -- only a type whose extent covers the access counts, so an aggregate
      -- is not read through one the object's own type does not reach
      ("a struct over the int array covering it", aliasOk mem inner o 8, false),
      ("a struct wider than the object", aliasOk mem outer a 0, false),
      -- an int array counts as its elements, by leaf (overArray)
      ("two ints over an int array's last two elements", aliasOk mem (.array ti 2) a 4, true),
      ("a struct with a short leaf over an int array", aliasOk mem inner a 0, false),
      -- a pointer's struct type for a member access (designOk): the aggregate
      -- bullet only over an object no member holds
      ("a member struct's type at its offset, for a member access", aliasOk mem inner o 0 true, true),
      ("a union holding int over a struct's int member, for a member access", aliasOk mem un o 0 true, false),
      ("a union holding int over an int element, for a member access", aliasOk mem un a 4 true, true)] do
    if got != want then
      throw (IO.userError s!"eff types: {name}: expected {want}, got {got}")
  -- per byte (6.5p6's second sentence): a store's type covers the bytes it
  -- writes and replaces what was recorded there, while the bytes it does not
  -- cover keep theirs, or none. storage with no declared type takes its types
  -- this way, and a block with nothing over the bytes refuses no lvalue type
  let tl : CType := .scalar ⟨true, .long_⟩ false
  let some (m0, h) := alloc mem 8 8
    | throw (IO.userError "eff types: h: out of memory")
  let mi := setEffTy m0 h 0 ti
  let mis := setEffTy mi h 2 tsh
  let mil := setEffTy mi h 0 tl
  for (name, got, want) in [
      ("an int store's type at its offset", effTypesAt mi h 0, [ti]),
      ("bytes the int store did not cover", effTypesAt mi h 4, []),
      ("a short store over the int's last two bytes", effTypesAt mis h 2, [tsh]),
      ("the int's bytes the short store left", effTypesAt mis h 0, [ti]),
      ("a long store over all eight", effTypesAt mil h 0, [tl])] do
    if got != want then
      throw (IO.userError s!"eff types: {name}: expected {repr want}, got {repr got}")
  for (name, got, want) in [
      ("a short where nothing is recorded", aliasOk mi tsh h 4, true),
      ("a short where the int is", aliasOk mi tsh h 0, false),
      ("the int at its own offset", aliasOk mi ti h 0, true),
      ("an int over bytes the short store took", aliasOk mis ti h 2, false),
      ("the int type the long store replaced", aliasOk mil ti h 0, false),
      ("the long at its own offset", aliasOk mil tl h 0, true)] do
    if got != want then
      throw (IO.userError s!"eff types: {name}: expected {want}, got {got}")
  -- allocated storage (6.5p6): each byte untyped or a byte of the scalar
  -- stored over it, a store recorded byte by byte (recordEffTy) and a read
  -- checked scalar by scalar (heapReadOk); a declared block records none
  let some (m1, hp) := heapAlloc { mem with unions := .ofList ["un"] } 16 none
    | throw (IO.userError "eff types: hp: out of memory")
  let st (m : Mem) (ty : CType) (off : Nat) := recordEffTy m ty ⟨(objPtr m hp).addr + off, some hp⟩
  let hi := st m1 ti 0
  let hs := st hi tsh 2
  let hin := st m1 inner 0
  let hout := st m1 outer 0
  for (name, got, want) in [
      ("a declared object's store", (recordEffTy mem ti (objPtr mem a)).heapTys.isEmpty, true),
      ("an int where nothing is stored", heapReadOk m1 ti hp 0, true),
      ("the stored int", heapReadOk hi ti hp 0, true),
      ("its unsigned counterpart", heapReadOk hi (.scalar ⟨false, .int_⟩ false) hp 0, true),
      ("a short at the int's start", heapReadOk hi tsh hp 0, false),
      ("a short inside the int", heapReadOk hi tsh hp 2, false),
      ("a short past the int", heapReadOk hi tsh hp 4, true),
      ("a long over the int and untyped bytes", heapReadOk hi tl hp 0, false),
      ("a character type inside the int", heapReadOk hi tuc hp 1, true),
      ("the int after a character store into it", heapReadOk (st hi tuc 1) ti hp 0, true),
      ("the int after a short store over its last bytes", heapReadOk hs ti hp 0, false),
      ("the short that store typed", heapReadOk hs tsh hp 2, true),
      ("the int's first bytes, still the int's", heapReadOk hs tsh hp 0, false),
      ("the int typed again by a later int store", heapReadOk (st hs ti 0) ti hp 0, true),
      ("a struct stored whole", heapReadOk hin inner hp 0, true),
      ("its first member", heapReadOk hin ti hp 0, true),
      ("an int over its short member and padding", heapReadOk hin ti hp 4, false),
      ("its padding, untyped", heapReadOk hin tsh hp 6, true),
      ("a struct over an int and a short stored one by one", heapReadOk (st hi tsh 4) inner hp 0, true),
      ("a struct over two ints", heapReadOk (st hi ti 4) inner hp 0, false),
      ("a nested struct's array member", heapReadOk hout (.array ti 2) hp 8, true),
      ("an element of it", heapReadOk hout ti hp 12, true),
      ("the nested struct", heapReadOk hout inner hp 0, true),
      ("a union over the int, not checked", heapReadOk hi un hp 0, true),
      ("a short after a whole union store", heapReadOk (st hi un 0) tsh hp 0, true)] do
    if got != want then
      throw (IO.userError s!"eff types: {name}: expected {want}, got {got}")
  -- through the pipeline: the same object read and written through a short *,
  -- whose address is 2-aligned, so the misaligned check does not fire first
  for (name, src, v) in [
      ("an int read through short *",
        "int f(int k) { int v = k; short *q = (short *)&v; return *q; }", (5 : Int)),
      ("an int written through short *",
        "int f(int k) { int v = k; short *q = (short *)&v; *q = 1; return v; }", 1)] do
    match ← runSrc src [.scalar (vi32 5)] with
    | .done (some (.int _ r)) =>
      if r != v then throw (IO.userError s!"eff types: {name}: expected {v}, got {r}")
    | r => throw (IO.userError s!"eff types: {name}: expected {v}, got {repr r}")
    match ← runSrc src [.scalar (vi32 5)] true with
    | .trapped .aliasViolation _ => pure ()
    | r => throw (IO.userError s!"eff types: {name} in detection mode: expected Trap.aliasViolation, got {repr r}")
  -- an array argument's block records its array type (placeArray), so its
  -- first int read through short * traps in detection mode too
  let asrc := "int f(int *a) { short *q = (short *)a; return *q; }"
  let aarg : List Arg := [.array #[vi32 5, vi32 6]]
  match ← runSrc asrc aarg with
  | .done (some (.int _ 5)) => pure ()
  | r => throw (IO.userError s!"eff types: an array argument read through short *: expected 5, got {repr r}")
  match ← runSrc asrc aarg true with
  | .trapped .aliasViolation _ => pure ()
  | r => throw (IO.userError s!"eff types: an array argument read through short * in detection mode: expected Trap.aliasViolation, got {repr r}")
  -- a struct holding unsigned char read over a plain char object: allowed, a
  -- missed report kept, so detection mode gives the value too
  let csrc := "struct cw { unsigned char s; }; int f(int k) { char c = k; struct cw w = *(struct cw *)&c; return w.s; }"
  for d in [false, true] do
    match ← runSrc csrc [.scalar (vi32 6)] d with
    | .done (some (.int _ 6)) => pure ()
    | r => throw (IO.userError s!"eff types: a struct holding unsigned char over a plain char (detect {d}): expected 6, got {repr r}")
  -- a whole struct wrap read and written over a struct pt's int member:
  -- allowed, a missed report kept (the deviation table), though w->x traps
  let wdefs := "struct pt { int x; int y; }; struct wrap { int x; }; "
  for (name, src) in [
      ("read", wdefs ++ "int f(int k) { struct pt p; p.x = k; p.y = 0; struct wrap t = *(struct wrap *)&p; return t.x; }"),
      ("written", wdefs ++ "int f(int k) { struct pt p; p.x = 0; p.y = 0; struct wrap t; t.x = k; " ++
        "struct wrap *w = (struct wrap *)&p; *w = t; return p.x; }")] do
    for d in [false, true] do
      match ← runSrc src [.scalar (vi32 7)] d with
      | .done (some (.int _ 7)) => pure ()
      | r => throw (IO.userError s!"eff types: a whole struct wrap {name} over a struct pt (detect {d}): expected 7, got {repr r}")
  -- a 20-deep -> chain in detection mode: designOk walks it once per level
  -- (exponential before, about 150 s at this depth)
  let arrows := String.join (List.replicate 20 "->next")
  let lsrc := "struct node { int v; struct node *next; }; int f(int k) { struct node n[21]; " ++
    "for (int i = 0; i < 20; i++) { n[i].v = i; n[i].next = &n[i + 1]; } n[20].v = k; n[20].next = 0; " ++
    s!"struct node *p = &n[0]; return p{arrows}->v; }"
  let t0 ← IO.monoMsNow
  match ← runSrc lsrc [.scalar (vi32 9)] true with
  | .done (some (.int _ 9)) => pure ()
  | r => throw (IO.userError s!"eff types: a 20-deep member chain in detection mode: expected 9, got {repr r}")
  let ms := (← IO.monoMsNow) - t0
  if ms > 5000 then
    throw (IO.userError s!"eff types: a 20-deep member chain in detection mode took {ms} ms, over 5000")
  IO.println "effective types: a declared object's types at each offset, the lvalue types 6.5p7 allows for each, and a store's types per byte"

-- aliasing (tests/locations/aliasing.c): one case per access of C11 6.5p7.
-- Cases 0 to 16, 30, 31, 33 to 35, 38 to 44 and 57 are the ones it allows: each
-- gives the value gcc and clang give at -O0 and -O2, and detection mode
-- leaves it alone. Cases 17 to 29, 32, 36, 37, 45 to 56, 58 and 59 are the ones it
-- refuses: detection mode traps on the case's line, while defined mode reads
-- or writes the bytes. A refused case's
-- defined-mode value is this semantics' own and is not compared with a
-- native build, since -O2 may assume the violation away, so main runs the
-- allowed cases only
private def runAliasing : IO Unit := do
  let fe ← IO.Process.output { cmd := "python3", args := #["frontend/c_to_json.py", "tests/locations/aliasing.c"] }
  let prog : CProgram ← ofExcept (do (Lean.fromJson? (← Lean.Json.parse fe.stdout) : Except String CProgram))
  let vp ← ofExcept (fullPipeline prog |>.mapError (fun e => s!"aliasing: {repr e}"))
  let run (k : Int) (d : Bool) := runProgram vp "f" [.scalar (vi32 k)] 10000 d
  let allowed : List Nat := List.range 17 ++ [30, 31, 33, 34, 35] ++ List.range' 38 7 ++ [57]
  let vals : List Int := [1, 2, 3, 4, 5, 6, 12, 5, 7, 37, 41, 122, 13, 156, 15, 2, 16,
    2, 18, 1, 1, 1, 1, 254, 3, 50, 27, 14, 28, 29, 1, 32, 32, 33, 1, 35, 1, 37, 38, 39,
    40, 41, 42, 13, 44, 46, 46, 65536, 48, 49, 50, 51, 52, 53, 54, 9, 56, 57, 58, 59]
  let mut lean : List Int := []
  for (k, v) in (List.range vals.length).zip vals do
    match run k false with
    | .ok (.done (some (.int _ v'))) =>
      if v' != v then throw (IO.userError s!"aliasing: f({k}): expected {v}, got {v'}")
      lean := lean ++ [v']
    | r => throw (IO.userError s!"aliasing: f({k}): expected {v}, got {repr r}")
  -- an access p7 refuses traps on its own line
  for (k, line) in [(17, 145), (18, 147), (19, 150), (20, 152), (21, 158), (22, 162),
      (23, 164), (24, 166), (25, 168), (26, 171), (27, 173), (28, 175), (29, 178),
      (32, 186), (36, 194), (37, 195), (45, 209), (46, 212), (47, 215), (48, 218),
      (49, 219), (50, 220), (51, 222), (52, 226), (53, 227), (54, 228), (55, 229),
      (56, 230), (58, 235), (59, 236)] do
    match run k true with
    | .ok (.trapped .aliasViolation (some l)) =>
      if l.line != line then
        throw (IO.userError s!"aliasing: f({k}): expected a trap on line {line}, got {l.line}")
    | r => throw (IO.userError s!"aliasing: f({k}): expected Trap.aliasViolation, got {repr r}")
  -- an access it allows is the same in both modes
  for k in allowed do
    if (run k true).toOption != (run k false).toOption then
      throw (IO.userError s!"aliasing: f({k}): detection mode gives {repr (run k true)}")
  -- the allowed cases against gcc and clang, as runObjAlign compares
  let src ← IO.FS.readFile "tests/locations/aliasing.c"
  let cSrc := "#include <stdio.h>\n" ++ src ++
    "int main(void) {\n" ++
    String.join (allowed.map fun k => s!"    printf(\"%d\\n\", f({k}));\n") ++
    "    return 0;\n" ++
    "}\n"
  let tmpDir := "/tmp/lean_aliasing"
  let _ ← IO.Process.output { cmd := "mkdir", args := #["-p", tmpDir] }
  IO.FS.writeFile s!"{tmpDir}/t.c" cSrc
  for (compilerPath, compilerName) in [("/usr/bin/gcc", "gcc"), ("/usr/bin/clang", "clang")] do
    if !(← System.FilePath.pathExists compilerPath) then
      throw (IO.userError s!"aliasing: compiler not found: {compilerPath}")
    for opt in ["-O0", "-O2"] do
      let binFile := s!"{tmpDir}/t_{compilerName}{opt}"
      let cc ← IO.Process.output { cmd := compilerPath, args :=
        #["-std=c11", "-Wall", "-Wextra", "-Werror", opt, "-o", binFile, s!"{tmpDir}/t.c"] }
      if cc.exitCode != 0 then
        throw (IO.userError s!"aliasing: {compilerName} {opt} compile failed:\n{cc.stderr}")
      let r ← IO.Process.output { cmd := binFile, args := #[] }
      if r.exitCode != 0 then throw (IO.userError s!"aliasing: {compilerName} {opt} run failed")
      let cOut := r.stdout.splitOn "\n" |>.filter (!·.isEmpty)
      if cOut.length != allowed.length then
        throw (IO.userError
          s!"aliasing: {compilerName} {opt}: got {cOut.length} lines, expected {allowed.length}")
      for (k, (got, lv)) in allowed.zip (cOut.zip (allowed.map (lean.getD · 0))) do
        let .some nv := parseDecIntLocal got
          | throw (IO.userError s!"aliasing: {compilerName} {opt}: f({k}): unreadable {got}")
        if nv != lv then
          throw (IO.userError s!"aliasing: f({k}): lean={lv} {compilerName} {opt}={nv}")
  -- the elaborated program renders as C gcc compiles
  IO.FS.writeFile "/tmp/lean_aliasing_render.c" (render vp.prog)
  -- translation_validate.sh's flags for an elaborated render
  let rc ← IO.Process.output { cmd := "gcc", args := #["-std=c11", "-Wall", "-Wextra", "-Werror",
    "-Wno-unused-variable", "-c", "/tmp/lean_aliasing_render.c", "-o", "/tmp/lean_aliasing_render.o"] }
  if rc.exitCode != 0 then
    throw (IO.userError s!"aliasing: rendered program does not compile: {rc.stderr}")
  IO.println "aliasing: each access 6.5p7 allows gives the value gcc and clang give in both modes; each one it refuses traps in detection mode on its line"

-- the allocation functions (C11 7.22.3): the four declared at file scope,
-- every call shape typed through its own prototype and elaborated to a
-- void * temporary and a cast, both renders compiling; each declaration or
-- call C or 7.1.3 rejects rejected for its reason
private def runHeapDecls : IO Unit := do
  let path := "/tmp/lean_heap.c"
  IO.FS.writeFile path
    ("typedef unsigned long size_t;\nvoid *malloc(size_t);\nvoid *calloc(size_t, size_t);\n" ++
     "void *realloc(void *, size_t);\nvoid free(void *);\n" ++
     "int f(void) { int *p = malloc(sizeof(int)); p = realloc(p, 2 * sizeof(int));\n" ++
     "  char *c = calloc(4, 1); p[0] = 3; int r = p[0] + c[0];\n" ++
     "  free(p); free(c); return r; }\n")
  let fe ← IO.Process.output { cmd := "python3", args := #["frontend/c_to_json.py", path] }
  let prog : CProgram ← ofExcept (do (Lean.fromJson? (← Lean.Json.parse fe.stdout) : Except String CProgram))
  if prog.libs != ["malloc", "calloc", "realloc", "free"] then
    throw (IO.userError s!"heap: libs: {prog.libs}")
  let vp ← ofExcept (fullPipeline prog |>.mapError (fun e => s!"heap: {repr e}"))
  let body := match vp.prog.functions with
    | [f] => f.body.map stripLocs
    | _   => []
  let voidP : CType := .ptr (.void false) false
  let ulong : CType := .scalar x86_64.size false
  -- each call's result goes to a void * temporary, in source order
  let temps := body.filterMap fun s => match s with
    | .decl t ty (some (.call g _)) => if ty == voidP then some (t, g) else none
    | _ => none
  if temps.map (·.2) != ["malloc", "realloc", "calloc"] then
    throw (IO.userError s!"heap: void * temporaries: {repr temps}")
  -- and the destination takes it through a cast, by its own declaration or
  -- by an assignment
  let casts := body.filterMap fun s => match s with
    | .decl _ ty (some (.cast cty (.var t))) => if ty == cty then some t else none
    | .assign "=" _ (.cast _ (.var t)) => some t
    | _ => none
  if casts != temps.map (·.1) then
    throw (IO.userError s!"heap: casts from the temporaries: {repr casts}")
  -- each argument converted to its parameter's type (6.5.2.2p7): a cast
  -- where it differs, none where the argument already has it
  let argCasts := body.flatMap fun s => match s with
    | .decl _ _ (some (.call g as)) =>
      as.map fun a => (g, match a with | .cast t _ => some t | _ => none)
    | _ => []
  if argCasts != [("malloc", none), ("realloc", some voidP), ("realloc", none),
                  ("calloc", some ulong), ("calloc", some ulong)] then
    throw (IO.userError s!"heap: argument casts: {repr argCasts}")
  -- a void call stays an expression statement
  let frees := body.filterMap fun s => match s with
    | .exprstmt (.call "free" [a]) => some a
    | _ => none
  if frees != [.cast voidP (.var "p"), .cast voidP (.var "c")] then
    throw (IO.userError s!"heap: free calls: {repr frees}")
  -- both renders carry the prototypes, so both compile
  for (mode, p, flags) in [("identity", prog, #[]),
      ("elab", vp.prog, #["-Wno-unused-variable"])] do
    let out := s!"/tmp/lean_heap_{mode}.c"
    IO.FS.writeFile out (render p)
    -- translation_validate.sh's flags for each mode
    let cc ← IO.Process.output { cmd := "gcc", args := #["-std=c11", "-Wall", "-Wextra",
      "-Werror"] ++ flags ++ #["-c", out, "-o", s!"/tmp/lean_heap_{mode}.o"] }
    if cc.exitCode != 0 then
      throw (IO.userError s!"heap: the {mode} render does not compile: {cc.stderr}")
  -- the declarations and calls C or 7.22.3 rejects: the front end's reason
  -- where it rejects, the pipeline's otherwise
  let verdict (src : String) : IO String := do
    IO.FS.writeFile path (src ++ "\n")
    let fe ← IO.Process.output { cmd := "python3", args := #["frontend/c_to_json.py", path] }
    if fe.exitCode != 0 then pure fe.stderr else
    match (do (Lean.fromJson? (← Lean.Json.parse fe.stdout) : Except String CProgram)) with
    | .error e => pure e
    | .ok prog => match fullPipeline prog with
      | .error e => pure (toString (repr e))
      | .ok vp => match runProgram vp "f" [] 10000 false with
        | .ok (.done (some (.int _ v))) => pure s!"accepted {v}"
        | r => pure s!"accepted, ran {repr r}"
  for (src, want) in [
      ("void *malloc(int); int f(void){ return 0; }", "malloc not its 7.22.3 prototype"),
      ("int malloc(unsigned long); int f(void){ return 0; }", "malloc not its 7.22.3 prototype"),
      ("void *malloc(unsigned long); int f(void){ int *p = malloc(1, 2); return p != 0; }",
        "ArityMismatch \"malloc\" 1 2"),
      ("void free(void *); int f(void){ free(1); return 0; }", "NotAssignable"),
      ("int f(void){ int *p = malloc(4); return p != 0; }", "UnknownFunction \"malloc\""),
      -- declared only after the call (6.5.1p2), and after a first call
      -- while a later call follows it
      ("int f(void){ int *p = malloc(4); return p != 0; } void *malloc(unsigned long);",
        "UnknownFunction \"malloc\" \"f\""),
      ("void *g(void){ return malloc(4); } void *malloc(unsigned long); void free(void *);" ++
        " int f(void){ void *p = malloc(4); free(p); free(g()); return 0; }",
        "UnknownFunction \"malloc\" \"g\""),
      -- a parameter's own qualifier is not its type's (6.7.6.3p15)
      ("void *malloc(const unsigned long); void free(void *const p);" ++
        " int f(void){ int *p = malloc(4); free(p); return 0; }", "accepted"),
      -- gcc and clang accept a definition of one of the four, so it is no
      -- oracle case; the front end rejects it (7.1.3)
      ("void *malloc(unsigned long n){ return (void *)n; } int f(void){ return 0; }",
        "definition of malloc"),
      -- an object named after one of the four: reserved where it has
      -- linkage (7.1.3), and where it has none it hides the function once
      -- declared, so a call would name it (6.2.1p4); before any declaration
      -- the name is not reserved and nothing is hidden
      ("int free; int f(void){ return free + 3; }", "free declared as an object"),
      ("extern int malloc; int f(void){ return 0; }", "malloc declared as an object"),
      ("int f(void){ extern int realloc; return 0; }", "realloc declared as an object"),
      -- with internal linkage it is reserved only where a header is
      -- included (7.1.3p1), and every include is rejected; a later extern
      -- keeps that linkage (6.2.2p4)
      ("static int calloc = 3; int f(void){ return calloc; }", "accepted 3"),
      ("static int free = 3; extern int free; int f(void){ return free + 1; }", "accepted 4"),
      -- one name for it and a declared function, in either order (6.7p3)
      ("void *calloc(unsigned long, unsigned long); static int calloc; int f(void){ return 0; }",
        "calloc declared as an object"),
      ("static int calloc; void *calloc(unsigned long, unsigned long); int f(void){ return 0; }",
        "calloc declared as an object"),
      -- an enumeration constant: one name with a declared function, in
      -- either order (6.7p3), or hiding it in a block (6.2.1p4)
      ("void *malloc(unsigned long); enum e { malloc = 2 }; int f(int k){ return malloc + k; }",
        "malloc declared as an enumeration constant"),
      ("enum e { free = 1 }; void free(void *); int f(void){ return free + 3; }",
        "free declared as an enumeration constant"),
      ("void free(void *); int f(void){ enum e { free = 1 } x = free; return x; }",
        "free declared as an enumeration constant"),
      ("enum e { realloc = 2 }; int f(void){ return realloc + 1; }", "accepted 3"),
      ("int f(void){ int malloc = 2; return malloc + 3; }", "accepted 5"),
      ("int f(void){ static int calloc = 4; return calloc; }", "accepted 4"),
      ("int f(void){ int k = 0; for (int realloc = 0; realloc < 3; realloc++) k += realloc;" ++
        " return k; }", "accepted 3"),
      ("int g(int free){ return free + 1; } int f(void){ return g(6); }", "accepted 7"),
      -- the scope ends before the declaration, which the later call uses
      ("int g(void){ int free = 8; return free; } void *malloc(unsigned long);" ++
        " void free(void *); int f(void){ void *p = malloc(4); free(p); return g(); }",
        "accepted 8"),
      -- a call in such an object's scope calls the object, no function
      -- pointer (6.5.2.2p1)
      ("int f(void){ int malloc = 2; void *p = malloc(4); return p != 0; }",
        "TypeError.NotPointer (CType.scalar { signed := true, rank := Rank.int_ } false)"),
      ("void *malloc(unsigned long); int f(void){ static int malloc = 4; return malloc; }",
        "malloc hides the library function"),
      ("void *realloc(void *, unsigned long); int f(void){" ++
        " for (int realloc = 0; realloc < 1; realloc++) {} return 0; }",
        "realloc hides the library function"),
      ("void *malloc(unsigned long); void free(void *); int f(void){ int *p = malloc(4);" ++
        " { int free = 1; free(p); } return 1; }", "free hides the library function"),
      ("void free(void *); int g(int *free){ free(free); return 1; } int f(void){ return 0; }",
        "free hides the library function")] do
    let got ← verdict src
    if (got.splitOn want).length < 2 then
      throw (IO.userError s!"heap: {src}: expected {want}, got {got}")
  -- a document the front end would never emit: a definition of one of the
  -- four reaches validate, which rejects the reserved name
  let doc := "{\"schema_version\": 30, \"file\": \"t.c\", \"libs\": [\"malloc\"], \"functions\": " ++
    "[{\"name\": \"malloc\", \"ret\": {\"ptr\": \"void\"}, \"params\": [{\"name\": \"n\", " ++
    "\"type\": \"ulong\"}], \"body\": [{\"kind\": \"return\", \"value\": {\"kind\": \"cast\", " ++
    "\"type\": {\"ptr\": \"void\"}, \"e\": {\"kind\": \"var\", \"name\": \"n\"}}}]}]}"
  let prog : CProgram ← ofExcept (do (Lean.fromJson? (← Lean.Json.parse doc) : Except String CProgram))
  match fullPipeline prog with
  | .error e =>
    if ((toString (repr e)).splitOn "ReservedFunction \"malloc\"").length < 2 then
      throw (IO.userError s!"heap: a definition of malloc: {repr e}")
  | .ok _ => throw (IO.userError "heap: a definition of malloc accepted")
  -- and a name no header of the repo's declares
  match (Lean.fromJson? (← ofExcept (Lean.Json.parse
      "{\"schema_version\": 30, \"file\": \"t.c\", \"libs\": [\"atexit\"], \"functions\": []}"))
      : Except String CProgram) with
  | .error e =>
    if (e.splitOn "unknown library function atexit").length < 2 then
      throw (IO.userError s!"heap: libs with an unknown name: {e}")
  | .ok _ => throw (IO.userError "heap: libs with an unknown name accepted")
  IO.println "heap declarations: the four functions declared, their calls elaborated and rendered; each declaration C rejects rejected for its reason"

-- the repo's standard headers (frontend/include): each 7.21.7 function
-- declared by stdio.h called and converted by its prototype, the render
-- including the real headers; FILE an incomplete type, used only through
-- a pointer; each call or use C or the headers reject rejected; offsetof
private def runStdDecls : IO Unit := do
  let src := "#include <stdio.h>\n#include <stdlib.h>\n" ++
    "int f(int k) {\n  char s[8] = \"ab\";\n  char c = 'x';\n  int r = putchar(c);\n" ++
    "  r += puts(s) + fputs(s, stdout) + fputc(k, stderr) + putc(k, stdout);\n" ++
    "  r += getchar() + getc(stdin) + fgetc(stdin);\n  char *q = fgets(s, 8, stdin);\n" ++
    "  void *m = malloc(4);\n  free(m);\n  return r + (q != 0); }"
  let path := "/tmp/lean_std_decls.c"
  IO.FS.writeFile path (src ++ "\n")
  let fe ← IO.Process.output { cmd := "python3", args := #["frontend/c_to_json.py", path] }
  if fe.exitCode != 0 then throw (IO.userError s!"std decls: front end: {fe.stderr}")
  let prog : CProgram ← ofExcept (do (Lean.fromJson? (← Lean.Json.parse fe.stdout) : Except String CProgram))
  if (prog.statics.filter (·.lit.isNone)).map (fun s => (s.name, s.stream)) !=
      [("stdin", some 0), ("stdout", some 1), ("stderr", some 2)] then
    throw (IO.userError s!"std decls: streams: {repr prog.statics}")
  let vp ← ofExcept (fullPipeline prog |>.mapError (fun e => s!"std decls: {repr e}"))
  let body := match vp.prog.functions with
    | [f] => f.body.map stripLocs
    | _   => []
  -- every expression of the elaborated body
  let es := ((body.mapM (mapS (m := StateM (List CExpr)) fun e => do
    modify (e :: ·); pure e)).run []).2
  let int : CType := .scalar ⟨true, .int_⟩ false
  if !es.contains (.call "putchar" [.cast int (.var "c")]) then
    throw (IO.userError s!"std decls: putchar's char argument not cast to int: {repr body}")
  let called := ["putchar", "puts", "fputs", "fputc", "putc", "getchar", "getc", "fgetc", "fgets"]
  for g in called do
    if !es.any (fun e => match e with | .call h _ => h == g | _ => false) then
      throw (IO.userError s!"std decls: no call of {g}")
  -- the render includes the real headers and none of the repo's FILE
  let r := render vp.prog
  if !r.startsWith "#include <stdio.h>\n#include <stdlib.h>\n" || (r.splitOn "__file").length > 1 then
    throw (IO.userError s!"std decls: render: {r}")
  -- exit declared by the program itself, and no allocation function
  let exitSrc := "void exit(int); int puts(const char *); int main(void){puts(\"x\"); exit(2);}"
  IO.FS.writeFile path (exitSrc ++ "\n")
  let fe ← IO.Process.output { cmd := "python3", args := #["frontend/c_to_json.py", path] }
  if fe.exitCode != 0 then throw (IO.userError s!"std decls: exit: front end: {fe.stderr}")
  let ep : CProgram ← ofExcept (do (Lean.fromJson? (← Lean.Json.parse fe.stdout) : Except String CProgram))
  let evp ← ofExcept (fullPipeline ep |>.mapError (fun e => s!"std decls: exit: {repr e}"))
  for (out, src) in [("/tmp/lean_std_render.c", r), ("/tmp/lean_std_exit.c", render evp.prog)] do
    IO.FS.writeFile out src
    -- translation_validate.sh's flags for an elaborated render
    let rc ← IO.Process.output { cmd := "gcc", args := #["-std=c11", "-Wall", "-Wextra", "-Werror",
      "-Wno-unused-variable", "-c", out, "-o", out ++ ".o"] }
    if rc.exitCode != 0 then
      throw (IO.userError s!"std decls: rendered program does not compile: {rc.stderr}")
  -- the front end's reason where it rejects, the pipeline's otherwise
  let verdict (src : String) (d : Bool) : IO String := do
    IO.FS.writeFile path (src ++ "\n")
    let fe ← IO.Process.output { cmd := "python3", args := #["frontend/c_to_json.py", path] }
    if fe.exitCode != 0 then pure fe.stderr else
    match (do (Lean.fromJson? (← Lean.Json.parse fe.stdout) : Except String CProgram)) with
    | .error e => pure e
    | .ok prog => match fullPipeline prog with
      | .error e => pure (toString (repr e))
      | .ok vp => match runProgram vp "f" [.scalar (vi32 3)] 10000 d with
        | .ok (.done (some (.int _ v))) => pure s!"accepted {v}"
        | r => pure s!"accepted, ran {repr r}"
  let io := "#include <stdio.h>\n"
  for (src, want) in [
      (io ++ "int f(int k){ return putchar(1, 2) + k; }", "ArityMismatch \"putchar\" 1 2"),
      (io ++ "int f(int k){ return fputs(1, stdout) + k; }", "TypeError"),
      (io ++ "int f(int k){ return (int)sizeof *stdout + k; }", "IncompleteType"),
      -- sizeof of a type is its value once read, so the importer refuses it
      (io ++ "int f(int k){ return (int)sizeof(FILE) + k; }", "incomplete type struct __file"),
      (io ++ "int f(int k){ FILE f; (void)f; return k; }", "IncompleteType"),
      (io ++ "int f(int k){ return *stdout == 0 ? k : 0; }", "IncompleteType"),
      (io ++ "int f(FILE p){ (void)p; return 0; }", "IncompleteType"),
      (io ++ "FILE a[2]; int f(int k){ return k; }", "array of incomplete type"),
      (io ++ "struct s { FILE f; }; int f(int k){ return k; }", "member of incomplete type"),
      -- 6.2.5p22: a pointer to a struct the program never defines
      ("struct opaque; int f(int k) { struct opaque *p = 0; return p == 0; }", "accepted 1"),
      (io ++ "int f(int k){ FILE *p = stdout; return (p == stdout) + (int)sizeof(FILE *) + k; }",
        "accepted 12")] do
    let got ← verdict src false
    if (got.splitOn want).length < 2 then
      throw (IO.userError s!"std decls: {src}: expected {want}, got {got}")
  -- offsetof (7.19p3) from the layout, an integer constant expression: in
  -- an array length and an assertion; each designator C or p3 rejects
  let sd := "#include <stddef.h>\nstruct s { char c; int b[3]; struct { short h; char d; } in; int w : 3; };\n"
  for (src, want) in [
      (sd ++ "int f(int k){ return (int)offsetof(struct s, b[2]) + k; }", "accepted 15"),
      (sd ++ "_Static_assert(offsetof(struct s, in.d) == 18, \"\");\n" ++
        "int f(int k){ char p[offsetof(struct s, in)]; (void)p; return (int)sizeof p + k; }", "accepted 19"),
      (sd ++ "int f(int k){ return (int)offsetof(struct s, b[3]) + k; }", "accepted 19"),
      (sd ++ "int f(int k){ return (int)offsetof(struct s, b[4]) + k; }", "offsetof: index 4 past an array of 3"),
      (sd ++ "int f(int k){ return (int)offsetof(struct s, b[3].x) + k; }", "offsetof: index 3 past an array of 3"),
      (sd ++ "int f(int k){ return (int)offsetof(struct s, w) + k; }", "offsetof of bit-field w"),
      (sd ++ "int f(int k){ return (int)offsetof(struct s, z) + k; }", "struct s has no member z"),
      (sd ++ "struct t;\nint f(int k){ return (int)offsetof(struct t, a) + k; }", "offsetof of incomplete type struct t"),
      (sd ++ "int f(int k){ return (int)offsetof(struct s, c.d) + k; }", "offsetof: a step its type does not have"),
      ("struct s { int a; };\nint f(int k){ return (int)offsetof(struct s, a) + k; }", "offsetof undeclared")] do
    let got ← verdict src false
    if (got.splitOn want).length < 2 then
      throw (IO.userError s!"std decls: {src}: expected {want}, got {got}")
  -- a pointer converted to an incomplete struct's pointer, not misaligned
  -- in detection mode either (6.3.2.3p1, p7)
  for src in [io ++ "int f(int k){ void *p = stdout; FILE *g = p; return (g == stdout) + k; }",
      "struct handle; int f(int k) { void *p = &k; struct handle *h = p; return (h != 0) + k; }"] do
    for d in [false, true] do
      let got ← verdict src d
      if got != "accepted 4" then
        throw (IO.userError s!"std decls: {src} detect={d}: expected accepted 4, got {got}")
  IO.println "std decls: the repo's headers read; library calls checked and converted by their prototypes; incomplete struct types only through pointers, a pointer converted to one aligned in both modes; offsetof read from the layout as a constant, each designator C rejects rejected; the render includes the real headers, stdlib.h for exit, and compiles"

-- the library's C units (frontend/lib), linked when a unit names what they
-- define: each defined case of tests/locations/absdiv.c gives gcc's and
-- clang's result in both modes; each undefined one traps at the program's
-- call, the minimum's abs the minimum in defined mode; the render includes
-- the real headers and none of the library
private def runLibLink : IO Unit := do
  let src ← IO.FS.readFile "tests/locations/absdiv.c"
  -- case k's result, k from 0
  let defs : List Int := [0, 1, 1, 2147483647, 2147483647, 0, 1, 1, 675344, 675344,
    0, 1, 1, 675344, 675344, 94, -94, -92, 92, -14793417, 477206, -32,
    94, -94, -92, 92, -20935695, 675344, -32, 94, -94, -92, 92, -20935695, 675344, -32,
    65, 0, 5, 333484]
  let cases := defs.zipIdx.map fun (v, k) => ((k : Int), v)
  for (k, v) in cases do
    for d in [false, true] do
      match ← runSrc src [.scalar (vi32 k)] d with
      | .done (some (.int _ v')) =>
        if v' != v then throw (IO.userError s!"lib link: f({k}) detect={d}: expected {v}, got {v'}")
      | r => throw (IO.userError s!"lib link: f({k}) detect={d}: expected {v}, got {repr r}")
  -- k, its line, its trap, and abs's result in defined mode
  let undefs : List (Int × Nat × Trap × Option Int) := [
    (40, 68, .signedOverflow, some (-2147483648)), (41, 69, .signedOverflow, some (-675345)),
    (42, 70, .signedOverflow, some (-675345)), (43, 71, .divOverflow, none),
    (44, 72, .divOverflow, none), (45, 73, .divOverflow, none), (46, 74, .divByZero, none)]
  for (k, line, t, wrap) in undefs do
    for d in [false, true] do
      match wrap.filter (fun _ => !d), ← runSrc src [.scalar (vi32 k)] d with
      | some w, .done (some (.int _ v)) =>
        if v != w then throw (IO.userError s!"lib link: f({k}) detect={d}: expected {w}, got {v}")
      | none, .trapped t' (some l) =>
        if t' != t || l.line != line || l.file.isSome then
          throw (IO.userError s!"lib link: f({k}) detect={d}: expected {repr t} on line {line}, got {repr t'} at {repr l}")
      | _, r => throw (IO.userError s!"lib link: f({k}) detect={d}: expected {repr t} on line {line}, got {repr r}")
  -- against gcc and clang; the undefined cases are compiled, not run
  let tmpDir := "/tmp/lean_lib_link"
  let _ ← IO.Process.output { cmd := "mkdir", args := #["-p", tmpDir] }
  let mainC := "int main(int argc, char **argv) {\n    (void)argc;\n" ++
    "    printf(\"%d\\n\", f(atoi(argv[1])));\n    return 0;\n}\n"
  IO.FS.writeFile s!"{tmpDir}/t.c" ("#include <stdio.h>\n" ++ src ++ mainC)
  let check (bin what : String) : IO Unit := do
    for (k, v) in cases do
      let out ← IO.Process.output { cmd := bin, args := #[toString k] }
      if out.exitCode != 0 || out.stdout != s!"{v}\n" then
        throw (IO.userError s!"lib link: f({k}): lean={v} {what}={repr out.stdout} rc {out.exitCode}")
  for (cc, name) in [("/usr/bin/gcc", "gcc"), ("/usr/bin/clang", "clang")] do
    if !(← System.FilePath.pathExists cc) then
      throw (IO.userError s!"lib link: compiler not found: {cc}")
    for opt in ["-O0", "-O2"] do
      let bin := s!"{tmpDir}/t_{name}{opt}"
      let r ← IO.Process.output { cmd := cc, args :=
        #["-std=c11", "-Wall", "-Wextra", "-Werror", opt, "-o", bin, s!"{tmpDir}/t.c"] }
      if r.exitCode != 0 then
        throw (IO.userError s!"lib link: {name} {opt} compile failed:\n{r.stderr}")
      check bin s!"{name} {opt}"
  -- the render: the real headers, none of the library
  let path := s!"{tmpDir}/absdiv.c"
  IO.FS.writeFile path src
  let fe ← IO.Process.output { cmd := "python3", args := #["frontend/c_to_json.py", path] }
  if fe.exitCode != 0 then throw (IO.userError s!"lib link: front end: {fe.stderr}")
  let prog : CProgram ← ofExcept (do (Lean.fromJson? (← Lean.Json.parse fe.stdout) : Except String CProgram))
  let vp ← ofExcept (fullPipeline prog |>.mapError (fun e => s!"lib link: {repr e}"))
  let r := render vp.prog
  if !r.startsWith "#include <stdlib.h>\n#include <string.h>\n#include <errno.h>\n" ||
      ["__lib_", "__div", "int abs("].any (fun s => (r.splitOn s).length > 1) then
    throw (IO.userError s!"lib link: render: {r}")
  IO.FS.writeFile s!"{tmpDir}/render.c" r
  -- runStdDecls' flags
  let rc ← IO.Process.output { cmd := "gcc", args := #["-std=c11", "-Wall", "-Wextra", "-Werror",
    "-Wno-unused-variable", "-c", s!"{tmpDir}/render.c", "-o", s!"{tmpDir}/render.o"] }
  if rc.exitCode != 0 then
    throw (IO.userError s!"lib link: rendered program does not compile: {rc.stderr}")
  IO.FS.writeFile s!"{tmpDir}/main.c" ("#include <stdio.h>\n#include <stdlib.h>\nint f(int);\n" ++ mainC)
  let lk ← IO.Process.output { cmd := "gcc", args := #["-std=c11", "-o", s!"{tmpDir}/render",
    s!"{tmpDir}/render.o", s!"{tmpDir}/main.c"] }
  if lk.exitCode != 0 then
    throw (IO.userError s!"lib link: rendered program does not link: {lk.stderr}")
  check s!"{tmpDir}/render" "render"
  -- the step and memory limits inside the library at the program's call,
  -- as a trap there: strlen's loop over a 4999-byte string (string.c),
  -- the fuel ending at each of its steps, and a function marked the
  -- library's whose block is over 16 MiB
  let pipe (src : String) (ls : List String) : IO ValidatedProgram := do
    IO.FS.writeFile s!"{tmpDir}/limits.c" src
    let fe ← IO.Process.output { cmd := "python3", args := #["frontend/c_to_json.py", s!"{tmpDir}/limits.c"] }
    if fe.exitCode != 0 then throw (IO.userError s!"lib link: limits: {fe.stderr}")
    let prog : CProgram ← ofExcept (do (Lean.fromJson? (← Lean.Json.parse fe.stdout) : Except String CProgram))
    let mark (g : CFunc) : CFunc := { g with lib := g.lib || ls.contains g.name }
    let prog := { prog with functions := prog.functions.map mark }
    ofExcept (fullPipeline prog |>.mapError (fun e => s!"lib link: limits: {repr e}"))
  let vp ← pipe ("#include <string.h>\nchar s[5000];\nint f(int k) {\n    memset(s, 'a', 4999);\n" ++
    "    return (int)strlen(s) + k;\n}\n") []
  for fuel in [3000, 3001, 3002, 3003, 3004, 3005] do
    match runProgram vp "f" [.scalar (vi32 1)] fuel with
    | .ok (.outOfFuel (some l)) =>
      if l.line != 5 || l.file.isSome then
        throw (IO.userError s!"lib link: strlen, fuel {fuel}: expected line 5, got {repr l}")
    | r => throw (IO.userError s!"lib link: strlen, fuel {fuel}: expected outOfFuel, got {repr r}")
  let vp ← pipe ("int g(int k) {\n    k = k + 1;\n    {\n        char a[16777217];\n" ++
    "        a[0] = (char)k;\n        return a[0];\n    }\n}\n" ++
    "int f(int k) {\n    return g(k) + 1;\n}\n") ["g"]
  for d in [false, true] do
    match runProgram vp "f" [.scalar (vi32 1)] 10000 d with
    | .ok (.outOfMemory (some l)) =>
      if l.line != 10 || l.file.isSome then
        throw (IO.userError s!"lib link: 16 MiB block detect={d}: expected line 10, got {repr l}")
    | r => throw (IO.userError s!"lib link: 16 MiB block detect={d}: expected outOfMemory, got {repr r}")
  -- errno's thread storage duration (7.5p2): no address constant (6.6p9)
  IO.FS.writeFile s!"{tmpDir}/ep.c" ("#include <errno.h>\nstatic int *ep = &errno;\n" ++
    "int f(int k) {\n    *ep = k;\n    return errno;\n}\n")
  let fe ← IO.Process.output { cmd := "python3", args := #["frontend/c_to_json.py", s!"{tmpDir}/ep.c"] }
  if fe.exitCode != 0 then throw (IO.userError s!"lib link: &errno: {fe.stderr}")
  let prog : CProgram ← ofExcept (do (Lean.fromJson? (← Lean.Json.parse fe.stdout) : Except String CProgram))
  match fullPipeline prog with
  | .error e =>
    if ((toString (repr e)).splitOn "NotConstantInit \"ep\"").length < 2 then
      throw (IO.userError s!"lib link: &errno: expected NotConstantInit for ep, got {repr e}")
  | .ok _ => throw (IO.userError "lib link: &errno: accepted, expected NotConstantInit for ep")
  IO.println "lib link:the library's C units linked when a unit names what they define, their own names reserved and the program's unchanged; abs, labs, llabs, div, ldiv and lldiv as gcc and clang give them, the minimum's abs signedOverflow in detection mode and its div by -1 divOverflow, each at the program's call, and the step and memory limits there too; errno 0 at the start, &errno in a static's initializer NotConstantInit; the render includes the real headers and none of the library"

-- string.h's search and compare functions, in C (tests/locations/strsearch.c):
-- each defined case gives gcc's and clang's result in both modes; each
-- undefined one traps at the program's call, a null argument nullArg in
-- detection mode and, with a size of 0, nothing in defined mode; the render
-- includes string.h and none of the library
private def runStrSearch : IO Unit := do
  let src ← IO.FS.readFile "tests/locations/strsearch.c"
  -- case k's result, k from 0
  let defs : List Int := [0, 1, 6, 0, -1, 1, 0, -1, 1, 0, 1, 0, -1, 0, -1, 0, 1, -1,
    -1, 0, 0, 2, 5, -1, 6, 0, -1, 0, 3, 5, 0, -1, 6, 3, 0, 0, -1, 0, 0, 2, 3, -1, -1,
    0, 1, 2, 6, 0, 0, 0, 0, 2, 5, 6, 6, 0, 0, -1, -1, 1, 0, 1, 2, -1, 6, -1, 0, 1, 1]
  let cases := defs.zipIdx.map fun (v, k) => ((k : Int), v)
  for (k, v) in cases do
    for d in [false, true] do
      match ← runSrc src [.scalar (vi32 k)] d with
      | .done (some (.int _ v')) =>
        if v' != v then throw (IO.userError s!"string search: f({k}) detect={d}: expected {v}, got {v'}")
      | r => throw (IO.userError s!"string search: f({k}) detect={d}: expected {v}, got {repr r}")
  -- k, its line, its trap in detection mode, and in defined mode its trap
  -- or its result
  let undefs : List (Int × Nat × Trap × Except Trap Int) := [
    (69, 87, .arrayArg, .error .oobDeref), (70, 88, .arrayArg, .error .oobDeref),
    (71, 89, .indetUse, .error .indetUse), (72, 90, .nullArg, .error .nullDeref),
    (73, 91, .nullArg, .error .nullDeref), (74, 92, .nullArg, .error .nullDeref),
    (75, 93, .nullArg, .ok 0), (76, 94, .nullArg, .ok (-1)), (77, 95, .nullArg, .ok 0),
    (78, 96, .arrayArg, .error .oobDeref), (79, 98, .arrayArg, .error .oobDeref),
    (80, 99, .arrayArg, .error .oobDeref), (81, 100, .arrayArg, .error .oobDeref),
    -- a null known at run time, each pointer parameter the cases above leave
    (82, 101, .nullArg, .error .nullDeref), (83, 102, .nullArg, .error .nullDeref),
    (84, 103, .nullArg, .error .nullDeref), (85, 104, .nullArg, .error .nullDeref),
    (86, 105, .nullArg, .error .nullDeref), (87, 106, .nullArg, .error .nullDeref),
    (88, 107, .nullArg, .error .nullDeref), (89, 108, .nullArg, .ok 0),
    (90, 109, .nullArg, .ok 0), (91, 110, .nullArg, .error .nullDeref)]
  for (k, line, t, dm) in undefs do
    for d in [false, true] do
      let want : Except Trap Int := if d then .error t else dm
      match want, ← runSrc src [.scalar (vi32 k)] d with
      | .ok w, .done (some (.int _ v)) =>
        if v != w then throw (IO.userError s!"string search: f({k}) detect={d}: expected {w}, got {v}")
      | .error te, .trapped t' (some l) =>
        if t' != te || l.line != line || l.file.isSome then
          throw (IO.userError s!"string search: f({k}) detect={d}: expected {repr te} on line {line}, got {repr t'} at {repr l}")
      | _, r => throw (IO.userError s!"string search: f({k}) detect={d}: expected {repr want} on line {line}, got {repr r}")
  -- against gcc and clang, as runIo builds stdio.c; the undefined cases are
  -- compiled, not run, their null arguments and short array seen
  let tmpDir := "/tmp/lean_str_search"
  let _ ← IO.Process.output { cmd := "mkdir", args := #["-p", tmpDir] }
  let mainC := "int main(int argc, char **argv) {\n    (void)argc;\n" ++
    "    printf(\"%d\\n\", f(atoi(argv[1])));\n    return 0;\n}\n"
  IO.FS.writeFile s!"{tmpDir}/t.c" ("#include <stdio.h>\n#include <stdlib.h>\n" ++ src ++ mainC)
  let check (bin what : String) : IO Unit := do
    for (k, v) in cases do
      let out ← IO.Process.output { cmd := bin, args := #[toString k] }
      if out.exitCode != 0 || out.stdout != s!"{v}\n" then
        throw (IO.userError s!"string search: f({k}): lean={v} {what}={repr out.stdout} rc {out.exitCode}")
  let gccOff := #["-Wno-nonnull", "-Wno-stringop-overread"]
  for (cc, name, off) in [("/usr/bin/gcc", "gcc", gccOff), ("/usr/bin/clang", "clang", #["-Wno-nonnull"])] do
    if !(← System.FilePath.pathExists cc) then
      throw (IO.userError s!"string search: compiler not found: {cc}")
    for opt in ["-O0", "-O2"] do
      let bin := s!"{tmpDir}/t_{name}{opt}"
      let r ← IO.Process.output { cmd := cc, args :=
        #["-std=c11", "-Wall", "-Wextra", "-Werror"] ++ off ++ #[opt, "-o", bin, s!"{tmpDir}/t.c"] }
      if r.exitCode != 0 then
        throw (IO.userError s!"string search: {name} {opt} compile failed:\n{r.stderr}")
      check bin s!"{name} {opt}"
  -- the render: string.h, none of the library, the check left out
  let path := s!"{tmpDir}/strsearch.c"
  IO.FS.writeFile path src
  let fe ← IO.Process.output { cmd := "python3", args := #["frontend/c_to_json.py", path] }
  if fe.exitCode != 0 then throw (IO.userError s!"string search: front end: {fe.stderr}")
  let prog : CProgram ← ofExcept (do (Lean.fromJson? (← Lean.Json.parse fe.stdout) : Except String CProgram))
  if !prog.libs.contains "__lib_nonnull" then
    throw (IO.userError s!"string search: libs {prog.libs} without __lib_nonnull")
  let vp ← ofExcept (fullPipeline prog |>.mapError (fun e => s!"string search: {repr e}"))
  let r := render vp.prog
  if !r.startsWith "#include <string.h>\n" || (r.splitOn "__lib_").length > 1 then
    throw (IO.userError s!"string search: render: {r}")
  IO.FS.writeFile s!"{tmpDir}/render.c" r
  let rc ← IO.Process.output { cmd := "gcc", args := #["-std=c11", "-Wall", "-Wextra", "-Werror",
    "-Wno-unused-variable"] ++ gccOff ++ #["-c", s!"{tmpDir}/render.c", "-o", s!"{tmpDir}/render.o"] }
  if rc.exitCode != 0 then
    throw (IO.userError s!"string search: rendered program does not compile: {rc.stderr}")
  IO.println "string search: strlen, strcmp, strncmp, strchr, strrchr, strstr, strspn, strcspn, memcmp and memchr give gcc's and clang's results; a read past the array arrayArg in detection mode and its access's trap in defined mode, at the program's call, an unterminated set or needle too; a null argument nullArg in detection mode whatever the size, nothing in defined mode for a size of 0"

-- string.h's copying functions, Lean models (tests/locations/strcopy.c):
-- each defined case gives gcc's and clang's result in both modes, a hash
-- of the destination's bytes; the lean-only cases their effective types
-- and indeterminate bytes; each undefined one traps on its line, an
-- overlap in both modes where ASan reports its param-overlap check
private def runStrCopy : IO Unit := do
  let src ← IO.FS.readFile "tests/locations/strcopy.c"
  -- case k's result, k from 0
  let defs : List Int := [401800, 886278, 835810, 401800, 886278, 835810, 317415, 631733, 0,
    184459, 102203, 401800, 627989, 352497, 839181, 835810, 401800, 886278, 662435, 772532,
    835866, 291703, 662435, 157991, 401800, 291703, 291703, 662435, 939882, 233487, 42,
    1234567, 7654321]
  let cases := defs.zipIdx.map fun (v, k) => ((k : Int), v)
  for (k, v) in cases do
    for d in [false, true] do
      match ← runSrc src [.scalar (vi32 k)] d with
      | .done (some (.int _ v')) =>
        if v' != v then throw (IO.userError s!"string copy: f({k}) detect={d}: expected {v}, got {v'}")
      | r => throw (IO.userError s!"string copy: f({k}) detect={d}: expected {v}, got {repr r}")
  -- the lean-only and undefined cases: k, its line, and in detection and
  -- defined mode its trap or its result
  let undefs : List (Int × Nat × Except Trap Int × Except Trap Int) := [
    (33, 63, .error .aliasViolation, .ok 3), (34, 64, .error .indetUse, .error .indetUse),
    (35, 65, .ok 772, .ok 772),
    (36, 67, .error .overlap, .error .overlap), (37, 68, .error .overlap, .error .overlap),
    (38, 69, .error .overlap, .error .overlap), (39, 70, .error .overlap, .error .overlap),
    (40, 71, .error .overlap, .error .overlap),
    (41, 72, .error .nullArg, .ok 1), (42, 73, .error .nullArg, .ok 1), (43, 74, .error .nullArg, .ok 1),
    (44, 75, .error .nullArg, .error .nullDeref), (45, 76, .error .nullArg, .error .nullDeref),
    (46, 77, .error .arrayArg, .error .oobDeref), (47, 78, .error .arrayArg, .error .oobDeref),
    (48, 79, .error .literalWrite, .error .literalWrite),
    (49, 81, .error .arrayArg, .error .oobDeref), (50, 82, .error .arrayArg, .error .oobDeref),
    (51, 84, .error .nullArg, .error .nullDeref), (52, 85, .error .nullArg, .error .nullDeref),
    (53, 86, .error .nullArg, .error .nullDeref), (54, 87, .error .nullArg, .error .nullDeref),
    (55, 88, .error .nullArg, .error .nullDeref), (56, 89, .error .nullArg, .ok 401800)]
  for (k, line, dt, dm) in undefs do
    for d in [false, true] do
      let want := if d then dt else dm
      match want, ← runSrc src [.scalar (vi32 k)] d with
      | .ok w, .done (some (.int _ v)) =>
        if v != w then throw (IO.userError s!"string copy: f({k}) detect={d}: expected {w}, got {v}")
      | .error te, .trapped t' (some l) =>
        if t' != te || l.line != line || l.file.isSome then
          throw (IO.userError s!"string copy: f({k}) detect={d}: expected {repr te} on line {line}, got {repr t'} at {repr l}")
      | _, r => throw (IO.userError s!"string copy: f({k}) detect={d}: expected {repr want} on line {line}, got {repr r}")
  -- against gcc and clang, as runStrSearch builds strsearch.c; the
  -- undefined cases compiled, not run, with the warnings constant
  -- arguments raise off, a defined case's zero sizes and short copies too
  let tmpDir := "/tmp/lean_str_copy"
  let _ ← IO.Process.output { cmd := "mkdir", args := #["-p", tmpDir] }
  let mainC := "int main(int argc, char **argv) {\n    (void)argc;\n" ++
    "    printf(\"%d\\n\", f(atoi(argv[1])));\n    return 0;\n}\n"
  IO.FS.writeFile s!"{tmpDir}/t.c" ("#include <stdio.h>\n#include <stdlib.h>\n" ++ src ++ mainC)
  let run (bin : String) (k : Int) (env : Array (String × Option String) := #[]) : IO IO.Process.Output :=
    IO.Process.output { cmd := bin, args := #[toString k], env }
  let gccOff := #["-Wno-nonnull", "-Wno-restrict", "-Wno-memset-transposed-args",
    "-Wno-stringop-truncation", "-Wno-stringop-overflow", "-Wno-stringop-overread", "-Wno-array-bounds",
    "-Wno-maybe-uninitialized"]
  let clangOff := #["-Wno-nonnull", "-Wno-memset-transposed-args", "-Wno-uninitialized-const-pointer"]
  for (cc, name, off) in [("/usr/bin/gcc", "gcc", gccOff), ("/usr/bin/clang", "clang", clangOff)] do
    if !(← System.FilePath.pathExists cc) then
      throw (IO.userError s!"string copy: compiler not found: {cc}")
    for opt in ["-O0", "-O2"] do
      let bin := s!"{tmpDir}/t_{name}{opt}"
      let r ← IO.Process.output { cmd := cc, args :=
        #["-std=c11", "-Wall", "-Wextra", "-Werror"] ++ off ++ #[opt, "-o", bin, s!"{tmpDir}/t.c"] }
      if r.exitCode != 0 then
        throw (IO.userError s!"string copy: {name} {opt} compile failed:\n{r.stderr}")
      for (k, v) in cases do
        let out ← run bin k
        if out.exitCode != 0 || out.stdout != s!"{v}\n" then
          throw (IO.userError s!"string copy: f({k}): lean={v} {name} {opt}={repr out.stdout} rc {out.exitCode}")
  -- the oracle's gcc+ubsan+asan build (VERSIONS.md), as runScanf builds
  -- scanf.c: each overlap's param-overlap check, and no defined case's
  let asan := s!"{tmpDir}/t_asan"
  let cc ← IO.Process.output { cmd := "/usr/bin/gcc", args :=
    #["-std=c11", "-Wall", "-Wextra", "-Werror"] ++ gccOff ++ #["-O0",
      "-fsanitize=undefined,address,pointer-compare,pointer-subtract", "-fno-sanitize-recover=all",
      "-g", "-o", asan, s!"{tmpDir}/t.c"] }
  if cc.exitCode != 0 then throw (IO.userError s!"string copy: gcc asan compile failed:\n{cc.stderr}")
  let env := #[("ASAN_OPTIONS", some "detect_invalid_pointer_pairs=2"),
    ("UBSAN_OPTIONS", some "report_error_type=1:print_summary=1")]
  for (k, _) in cases do
    let out ← run asan k env
    if (out.stderr.splitOn "SUMMARY").length > 1 then
      throw (IO.userError s!"string copy: f({k}) asan: expected no report, got {repr out.stderr}")
  for (k, fn) in [((36 : Int), "memcpy"), (37, "strcpy"), (38, "strncpy"), (39, "strcat"), (40, "strncat")] do
    let out ← run asan k env
    if (out.stderr.splitOn s!"SUMMARY: AddressSanitizer: {fn}-param-overlap").length < 2 then
      throw (IO.userError s!"string copy: f({k}) asan: expected {fn}-param-overlap, got {repr out.stderr}")
  IO.println "string copy: memcpy, memmove, memset, strcpy, strncpy, strcat and strncat give gcc's and clang's results and bytes; memcpy and memmove copy provenance, indeterminate bytes and effective types; an overlap other than memmove's traps overlap in both modes where ASan reports it; a null argument, each pointer parameter's, nullArg in detection mode; a read or store past the array arrayArg in detection mode and its access's trap in defined mode"

-- ctype.h and setlocale, in C (tests/locations/chars.c): each defined case
-- gives gcc's and clang's result in both modes, the natives run with no
-- locale variable; an argument below EOF glibc's table in defined mode and
-- ctypeArg in detection mode; the undefined ones trap on their lines
private def runCtype : IO Unit := do
  let src ← IO.FS.readFile "tests/locations/chars.c"
  -- case k's result, k from 0
  let defs : List Int := [804193, 492380, 827890, 590441, 888036, 570275, 404925, 298771, 196,
    54534, 420634, 499393, -270233, -660621, 1, 1, 1, 1, 1, 1, 1]
  let cases := defs.zipIdx.map fun (v, k) => ((k : Int), v)
  for (k, v) in cases do
    for d in [false, true] do
      match ← runSrc src [.scalar (vi32 k)] d with
      | .done (some (.int _ v')) =>
        if v' != v then throw (IO.userError s!"ctype: f({k}) detect={d}: expected {v}, got {v'}")
      | r => throw (IO.userError s!"ctype: f({k}) detect={d}: expected {v}, got {repr r}")
  -- the out-of-range and undefined cases: k, its line, and in detection and
  -- defined mode its trap or its result
  let outs : List (Int × Nat × Except Trap Int × Except Trap Int) := [
    (21, 42, .error .ctypeArg, .ok 0), (22, 43, .error .ctypeArg, .ok 206),
    (23, 44, .error .ctypeArg, .ok 0)]
  let undefs : List (Int × Nat × Except Trap Int × Except Trap Int) := [
    (24, 46, .error .ctypeArg, .ok 0), (25, 47, .error .ctypeArg, .ok 1000),
    (26, 48, .error .literalWrite, .error .literalWrite),
    -- the ten other classes of 256
    (27, 49, .error .ctypeArg, .ok 0), (28, 50, .error .ctypeArg, .ok 0),
    (29, 51, .error .ctypeArg, .ok 0), (30, 52, .error .ctypeArg, .ok 0),
    (31, 53, .error .ctypeArg, .ok 0), (32, 54, .error .ctypeArg, .ok 0),
    (33, 55, .error .ctypeArg, .ok 0), (34, 56, .error .ctypeArg, .ok 0),
    (35, 57, .error .ctypeArg, .ok 0), (36, 58, .error .ctypeArg, .ok 0)]
  for (k, line, dt, dm) in outs ++ undefs do
    for d in [false, true] do
      let want := if d then dt else dm
      match want, ← runSrc src [.scalar (vi32 k)] d with
      | .ok w, .done (some (.int _ v)) =>
        if v != w then throw (IO.userError s!"ctype: f({k}) detect={d}: expected {w}, got {v}")
      | .error te, .trapped t' (some l) =>
        if t' != te || l.line != line || l.file.isSome then
          throw (IO.userError s!"ctype: f({k}) detect={d}: expected {repr te} on line {line}, got {repr t'} at {repr l}")
      | _, r => throw (IO.userError s!"ctype: f({k}) detect={d}: expected {repr want} on line {line}, got {repr r}")
  -- against gcc and clang, as runStrCopy builds strcopy.c, the defined and
  -- out-of-range cases run with every locale variable glibc reads removed,
  -- so setlocale's "" is "C"; the undefined ones compiled, not run
  let tmpDir := "/tmp/lean_ctype"
  let _ ← IO.Process.output { cmd := "mkdir", args := #["-p", tmpDir] }
  let mainC := "int main(int argc, char **argv) {\n    (void)argc;\n" ++
    "    printf(\"%d\\n\", f(atoi(argv[1])));\n    return 0;\n}\n"
  IO.FS.writeFile s!"{tmpDir}/t.c" ("#include <stdio.h>\n#include <stdlib.h>\n" ++ src ++ mainC)
  let env : Array (String × Option String) := #["LC_ALL", "LANG", "LC_CTYPE", "LC_NUMERIC",
    "LC_TIME", "LC_COLLATE", "LC_MONETARY", "LC_MESSAGES", "LC_PAPER", "LC_NAME", "LC_ADDRESS",
    "LC_TELEPHONE", "LC_MEASUREMENT", "LC_IDENTIFICATION"].map (·, none)
  let natives := cases ++ outs.filterMap fun (k, _, _, dm) => dm.toOption.map (k, ·)
  for (cc, name) in [("/usr/bin/gcc", "gcc"), ("/usr/bin/clang", "clang")] do
    if !(← System.FilePath.pathExists cc) then
      throw (IO.userError s!"ctype: compiler not found: {cc}")
    for opt in ["-O0", "-O2"] do
      let bin := s!"{tmpDir}/t_{name}{opt}"
      let r ← IO.Process.output { cmd := cc, args :=
        #["-std=c11", "-Wall", "-Wextra", "-Werror", opt, "-o", bin, s!"{tmpDir}/t.c"] }
      if r.exitCode != 0 then
        throw (IO.userError s!"ctype: {name} {opt} compile failed:\n{r.stderr}")
      for (k, v) in natives do
        let out ← IO.Process.output { cmd := bin, args := #[toString k], env }
        if out.exitCode != 0 || out.stdout != s!"{v}\n" then
          throw (IO.userError s!"ctype: f({k}): lean={v} {name} {opt}={repr out.stdout} rc {out.exitCode}")
  IO.println "ctype: the twelve classification functions, tolower and toupper give glibc's values for EOF and every unsigned char value; any other argument traps ctypeArg in detection mode and gives glibc's table result in defined mode; setlocale stays in the C locale, giving \"C\" for \"C\", \"POSIX\", \"\" and a query and a null pointer for any other name"

-- the strto and ato families, in C (tests/locations/strto.c): each defined
-- case gives gcc's and clang's result in both modes, a mix of the value,
-- the end's offset and errno; an atoi value int cannot represent glibc's
-- in defined mode, natively too, and convRange in detection mode; the
-- undefined ones trap on their lines
private def runStrto : IO Unit := do
  let src ← IO.FS.readFile "tests/locations/strto.c"
  -- case k's result, k from 0
  let defs : List Int := [1230300, 110400, 5110300, -420300, 2550200, 12950200, 260400, 310400,
    150300, 100, 100, 100, 100, 70700, 50200, -160500, 0, 0, 0, 0, 559751901, -559761999,
    559751935, -559762033, 559752334, 559751600, 119480201, 119482000, 119482035, 119482134,
    12100, 160600, 119470200, -559762033, 1230300, 222, 222, -77, 507, -123, 646352, 85422, -85422]
  -- and past the undefined ones, a const char * end, no trap in either mode
  let cases := defs.zipIdx.map (fun (v, k) => ((k : Int), v)) ++ [(48, 420303)]
  for (k, v) in cases do
    for d in [false, true] do
      match ← runSrc src [.scalar (vi32 k)] d with
      | .done (some (.int _ v')) =>
        if v' != v then throw (IO.userError s!"strto: f({k}) detect={d}: expected {v}, got {v'}")
      | r => throw (IO.userError s!"strto: f({k}) detect={d}: expected {v}, got {repr r}")
  -- the out-of-range and undefined cases: k, its line, and in detection and
  -- defined mode its trap or its result
  let outs : List (Int × Nat × Except Trap Int × Except Trap Int) := [
    (43, 108, .error .convRange, .ok 1215752191), (44, 109, .error .convRange, .ok 2147483647)]
  let undefs : List (Int × Nat × Except Trap Int × Except Trap Int) := [
    (45, 111, .error .nullArg, .error .nullDeref), (46, 112, .error .nullArg, .error .nullDeref),
    (47, 113, .error .arrayArg, .error .oobDeref)]
  for (k, line, dt, dm) in outs ++ undefs do
    for d in [false, true] do
      let want := if d then dt else dm
      match want, ← runSrc src [.scalar (vi32 k)] d with
      | .ok w, .done (some (.int _ v)) =>
        if v != w then throw (IO.userError s!"strto: f({k}) detect={d}: expected {w}, got {v}")
      | .error te, .trapped t' (some l) =>
        if t' != te || l.line != line || l.file.isSome then
          throw (IO.userError s!"strto: f({k}) detect={d}: expected {repr te} on line {line}, got {repr t'} at {repr l}")
      | _, r => throw (IO.userError s!"strto: f({k}) detect={d}: expected {repr want} on line {line}, got {repr r}")
  -- against gcc and clang, as runCtype builds chars.c; the undefined
  -- cases compiled, not run, with the null arguments' warning off
  let tmpDir := "/tmp/lean_strto"
  let _ ← IO.Process.output { cmd := "mkdir", args := #["-p", tmpDir] }
  let mainC := "int main(int argc, char **argv) {\n    (void)argc;\n" ++
    "    printf(\"%d\\n\", f(atoi(argv[1])));\n    return 0;\n}\n"
  IO.FS.writeFile s!"{tmpDir}/t.c" ("#include <stdio.h>\n#include <stdlib.h>\n" ++ src ++ mainC)
  let natives := cases ++ outs.filterMap fun (k, _, _, dm) => dm.toOption.map (k, ·)
  for (cc, name) in [("/usr/bin/gcc", "gcc"), ("/usr/bin/clang", "clang")] do
    if !(← System.FilePath.pathExists cc) then
      throw (IO.userError s!"strto: compiler not found: {cc}")
    for opt in ["-O0", "-O2"] do
      let bin := s!"{tmpDir}/t_{name}{opt}"
      let r ← IO.Process.output { cmd := cc, args :=
        #["-std=c11", "-Wall", "-Wextra", "-Werror", "-Wno-nonnull", opt, "-o", bin, s!"{tmpDir}/t.c"] }
      if r.exitCode != 0 then
        throw (IO.userError s!"strto: {name} {opt} compile failed:\n{r.stderr}")
      for (k, v) in natives do
        let out ← IO.Process.output { cmd := bin, args := #[toString k] }
        if out.exitCode != 0 || out.stdout != s!"{v}\n" then
          throw (IO.userError s!"strto: f({k}): lean={v} {name} {opt}={repr out.stdout} rc {out.exitCode}")
  IO.println "strto: strtol, strtoll, strtoul, strtoull, atoi, atol and atoll give glibc's values, end pointers and errno for every base, sign, prefix and limit, as gcc and clang run them; an atoi value int cannot represent traps convRange in detection mode and gives glibc's value in defined mode; a null string nullArg in detection mode; an end declared const char * stored without a trap"

-- strtod, strtof and atof (tests/locations/strtod.c): c on each named and
-- each generated string, and f's defined cases, give gcc's and clang's
-- output at -O0 and -O2 in both modes: the result's bits, the end's offset
-- and errno; f's undefined cases trap on their lines; order notes in Lean
-- only
private def runStrtod : IO Unit := do
  let src ← IO.FS.readFile "tests/locations/strtod.c"
  let fe ← IO.Process.output { cmd := "python3", args := #["frontend/c_to_json.py", "tests/locations/strtod.c"] }
  if fe.exitCode != 0 then throw (IO.userError s!"strtod: {fe.stderr}")
  let prog : CProgram ← ofExcept (do (Lean.fromJson? (← Lean.Json.parse fe.stdout) : Except String CProgram))
  let vp ← ofExcept (fullPipeline prog |>.mapError (fun e => s!"strtod: {repr e}"))
  let named : List String := [
    -- overflow and the greatest finite values
    "1e309", "-1e309", "1.7976931348623158e308", "1.7976931348623159e308", "-1.7976931348623159e308",
    "0x1.fffffffffffff7p1023", "0x1.fffffffffffff8p1023", "0x1p1024", "3.4028235e38", "3.4028236e38",
    "0x1.fffffefp127", "0x1.ffffffp127", "0x1p128",
    -- subnormals, and values that round to 0
    "4.9406564584124654e-324", "1e-400", "-1e-400", "0x1p-1074", "-0x1p-1074", "0x1p-1075", "0x1.8p-1075",
    "0x1.0000000000000000001p-1075", "0x1.8p-1074", "0x3p-1074", "0x1p-149", "0x1p-150", "0x1.8p-150", "1e-45",
    "7e-46", "1.4e-45",
    -- about the least normal: tiny after rounding or not
    "2.2250738585072011e-308", "2.2250738585072012e-308", "2.2250738585072014e-308",
    "0x1.fffffffffffff7p-1023", "0x1.fffffffffffff8p-1023", "0x1.ffffffffffffep-1023", "0x1.fffffffffffffp-1023",
    "0x1.fffffcp-127", "0x1.fffffep-127", "0x1.fffffefp-127", "0x1.ffffffp-127", "1.17549435e-38", "0x1p-1022",
    "0x1p-126",
    -- exponents no power is built for
    "0e99999999999999999999", "-0x0p99999999999", "1e99999999999999999999", "0x1p99999999999",
    "1e-99999999999999999999", "-0x1p-99999999999", "0.0000000000000000000000000000000000000000000001e46",
    "100000000000000000000000000000000000000000000000000e-50",
    -- one rounding
    "1.00000005960464477550", "1.00000005960464477539", "1.000000059604644775390625", "0.1", "1e23", "9007199254740993",
    "9007199254740993.00000000000000000000000000000000000000001", "16777217", "16777219", "123456789.125e-3",
    -- where the item ends
    "0", "-0", "+0.0", "0x", "0x.", "0x.p1", "0xg", "0X1P+4", "0x1p+", "0x1p-x", "0x.8", "0x8.", "0x1.8p1.5", "1e",
    "1E+5", "1e+x", "1e-", "1e5e5", "5.", "5.e1", ".5", "-.5e1", ".e1", "1.0L", "1.5f", "0b1", "00012", "1.2.3",
    "1,5", "1 2", "1_0", "", "-", "+", ".", "-.", "+-1", "--1", "e5", "x1", " \t\n\x0b\x0c\r7.5", "  ", " -", "\x087",
    "1\x802", "0x1.23456789abcdefABCDEFp3", "0xdeadbeef.cafe",
    -- infinities
    "inf", "-inf", "INFINITY", "iNfInItY", "infx", "infinit", "infinityx", "in", "+infinity", " inf ",
    -- nans and their payloads
    "nan", "-nan", "NaN", "na", "nanx", "nan()", "nan(123)", "-nan(123)", "nan(0x123)", "NAN(017)", "nan(12x)", "nan(",
    "nan(1", "nan(a-b)", "nan(a b)", "nan(_1)", "nan(abc)", "nan(0)", "nan(08)", "nan(0x)", "nan(0xAbC)", "nan(0b1)",
    "nan(0b11)", "nan(0B11)", "nan(4194304)", "nan(8388607)", "nan(2251799813685248)", "nan(0x7ffffffffffff)",
    "nan(18446744073709551615)", "nan(18446744073709551616)", "nan(0xffffffffffffffffffff)", "nan(1)x", "nan(1.5)"]
  -- decimal and hexadecimal strings from a fixed seed
  let mut s : UInt64 := 0x7374726f64
  let mut gen : List String := []
  let hex (n : Nat) := String.ofList (Nat.toDigits 16 n)
  let ex (n : Nat) (x : Int) := s!"{n}e{x}"
  for i in List.range 40 do
    for dbl in [true, false] do
      let (p, lo, qs) : Nat × Int × Nat := if dbl then (53, -1074, 2046) else (24, -149, 254)
      let a := lcgStep s
      let b := lcgStep a
      s := lcgStep b
      -- halfway between m * 2^q and its neighbour, a third of them at the
      -- least exponent: n * 2^x, in hexadecimal and all its decimal
      -- digits, and the decimals just below and above
      let low := i % 3 == 0
      let q : Int := if low then lo else lo + ((b >>> 20).toNat % qs : Nat)
      let m := (a >>> 11).toNat % 2 ^ (p - 1)
      let m := if low then m / 2 ^ ((b >>> 40).toNat % p) else m + 2 ^ (p - 1)
      let n := 2 * m + 1
      let x := q - 1
      let (dn, dx) : Nat × Int := if x ≥ 0 then (n * 2 ^ x.toNat, 0) else (n * 5 ^ (-x).toNat, x)
      gen := gen ++ [s!"0x{hex n}p{x}", s!"-0x{hex n}.0000000001p{x}", ex dn dx, ex (10 * dn - 1) (dx - 1),
        ex (10 * dn + 1) (dx - 1)]
      -- digits about a point, with an exponent
      let k := 1 + (b >>> 8).toNat % 24
      let ds := toString (a.toNat * 2 ^ 64 + b.toNat)
      let w := (a >>> 30).toNat % (k + 1)
      let e : Int := ((b >>> 33).toNat % (if dbl then 680 else 100) : Nat) - (if dbl then 350 else 52)
      gen := gen ++ [s!"{ds.take w}.{(ds.drop w).take (k + 1 - w)}e{e}",
        s!"0x{(hex a.toNat).take w}.{hex b.toNat}p{e}"]
  let strs := named ++ gen
  let rows : List (Nat × String) :=
    strs.flatMap (fun t => [(0, t), (1, t)]) ++ named.map ((2, ·))
  -- a string's bytes, each character below 256 one
  let bytes (t : String) : List UInt8 := t.toList.map (·.toNat.toUInt8)
  let mut got : List String := []
  for (op, t) in rows do
    let args : List Arg := [.scalar (vi32 op),
      .array ((bytes t ++ [0]).map fun x : UInt8 => mkVal mkCharType x.toNat).toArray]
    let mut outs : List String := []
    for d in [false, true] do
      let c ← ofExcept (initConfig vp "c" args d |>.mapError (fun e => s!"strtod: {repr t}: {repr e}"))
      match runObs c {} 10000 with
      | (_, .done (some _), o) => outs := outs ++ [String.ofList (o.io.out.map (Char.ofNat ·.toNat))]
      | (_, r, _) => throw (IO.userError s!"strtod: op {op} {repr t} detect={d}: got {repr r}")
    match outs with
    | [a, b] =>
      if a != b then throw (IO.userError s!"strtod: op {op} {repr t}: {a}, in detection mode {b}")
      got := a :: got
    | _ => pure ()
  got := got.reverse
  -- rows whose bits, end and errno the standard's rounding or glibc's rule
  -- gives by hand
  for (op, t, want) in [(0, "1e309", "7ff0000000000000 5 34"), (0, "4.9406564584124654e-324", "0000000000000001 23 34"),
      (0, "-1e-400", "8000000000000000 7 34"), (0, "0x1p-1074", "0000000000000001 9 0"),
      (0, "1.7976931348623158e308", "7fefffffffffffff 22 0"), (0, "1.7976931348623159e308", "7ff0000000000000 22 34"),
      (1, "1.00000005960464477550", "000000003f800001 22 0"), (0, "0e99999999999999999999", "0000000000000000 22 0"),
      (0, "0x.p1", "0000000000000000 1 0"), (0, "-nan(123)", "fff800000000007b 9 0"),
      (1, "nan(0x123)", "000000007fc00123 10 0")] do
    if (rows.zip got).lookup (op, t) != some (want ++ "\n") then
      throw (IO.userError s!"strtod: op {op} {t}: expected {want}, got {(rows.zip got).lookup (op, t)}")
  -- f's cases, the last defined in defined mode only
  let cases : List (Int × Int) := [(0, 507), (1, 250), (2, 1255), (3, 42555), (4, 120), (5, 1211), (6, -995),
    (15, 1)]
  let run (k : Int) (d : Bool) : IO RunResult :=
    ofExcept (runProgram vp "f" [.scalar (vi32 k)] 10000 d |>.mapError (fun e => s!"strtod: f({k}): {repr e}"))
  for (k, v) in cases do
    for d in [false, true] do
      if k == 15 && d then continue
      match ← run k d with
      | .done (some (.int _ v')) =>
        if v' != v then throw (IO.userError s!"strtod: f({k}) detect={d}: expected {v}, got {v'}")
      | r => throw (IO.userError s!"strtod: f({k}) detect={d}: expected {v}, got {repr r}")
  for (k, line, d, t) in ([(10, 89, true, .nullArg), (10, 89, false, .nullDeref), (11, 90, true, .nullArg),
      (11, 90, false, .nullDeref), (12, 91, true, .nullArg), (12, 91, false, .nullDeref), (13, 92, true, .arrayArg),
      (13, 92, false, .oobDeref), (14, 93, true, .arrayArg), (14, 93, false, .oobDeref),
      (15, 100, true, .aliasViolation), (16, 103, true, .indetUse), (16, 103, false, .indetUse)] :
      List (Int × Nat × Bool × Trap)) do
    match ← run k d with
    | .trapped t' (some l) =>
      if t' != t || l.line != line || l.file.isSome then
        throw (IO.userError s!"strtod: f({k}) detect={d}: expected {repr t} on line {line}, got {repr t'} at {repr l}")
    | r => throw (IO.userError s!"strtod: f({k}) detect={d}: expected {repr t} on line {line}, got {repr r}")
  -- an unterminated string, whatever byte follows the item (7.1.4p1)
  for k in [17, 18, 19] do
    for d in [false, true] do
      let t : Trap := if d then .arrayArg else .oobDeref
      match ← run k d with
      | .trapped t' (some l) =>
        if t' != t || l.line != (88 + k).toNat then
          throw (IO.userError s!"strtod: f({k}) detect={d}: expected {repr t} on line {88 + k}, got {repr t'} at {repr l}")
      | r => throw (IO.userError s!"strtod: f({k}) detect={d}: expected {repr t}, got {repr r}")
  -- order notes (6.5.2.2p10): two calls that both set errno, or both store
  -- one end, or one whose string is stored beside it; none when neither
  -- does. each as a declaration and in a switch case
  for (name, a, b, want) in [("overflow", "strtod(\"1e999\", 0)", "atof(\"1e-999\")", [(4, ["strtod", "atof"])]),
      ("float overflow", "strtod(\"1e99\", 0)", "strtof(\"1e99\", 0)", []),
      ("end", "strtod(\"1\", &e)", "strtof(\"2\", &e)", [(4, ["strtod", "strtof"])]),
      ("in range", "strtod(\"1\", 0)", "atof(\"2\")", []),
      ("errno read", "strtof(\"1e99\", 0)", "errno", [(4, ["strtof"])]),
      ("string", "strtod(s, 0)", "s[0] = '2'", [(4, ["strtod"])])] do
    for (pre, post) in [("int r = ", ""), ("int r = 0; switch (r) { case 0: r = ", " }")] do
      for d in [false, true] do
        let (_, o) ← runMainSrc ("#include <errno.h>\n#include <stdlib.h>\n" ++
          "static int two(double a, double b) { return a < b; }\n" ++
          s!"int main(void) \{ char *e = 0, s[4] = \"1\"; {pre}two({a}, {b});{post} " ++
          "return r + (e != 0) + (errno != 0); }") [] [] d
        let notes := o.notes.map fun (l, cs) => ((l.map (·.line)).getD 0, cs)
        if notes != want then
          throw (IO.userError s!"strtod: {name}: {pre}: detect={d}: expected notes {want}, got {notes}")
  -- against gcc and clang, one driver over every row and f's defined cases
  let tmpDir := "/tmp/lean_strtod"
  IO.FS.createDirAll tmpDir
  let oct (n : Nat) := String.ofList ((Nat.toDigits 8 (n + 512)).drop 1)
  let lit (t : String) := "\"" ++ String.join ((bytes t).map fun x =>
    if 32 ≤ x && x < 127 then String.singleton (Char.ofNat x.toNat) else "\\" ++ oct x.toNat) ++ "\""
  IO.FS.writeFile s!"{tmpDir}/t.c" (src ++ "static const struct { int op; const char *s; } rows[] = {\n" ++
    String.join (rows.map fun (op, t) => s!"    \{{op}, {lit t}},\n") ++ "};\n" ++
    "int main(void) {\n    for (unsigned i = 0; i < sizeof rows / sizeof *rows; i++)\n" ++
    "        c(rows[i].op, rows[i].s);\n" ++
    String.join (cases.map fun (k, _) => s!"    printf(\"%d\\n\", f({k}));\n") ++ "    return 0;\n}\n")
  let want := got ++ cases.map fun (_, v) => s!"{v}\n"
  let keys : List String := rows.map (fun (op, t) => s!"{["strtod", "strtof", "atof"].getD op ""} {repr t}") ++
    cases.map fun (k, _) => s!"f({k})"
  let mut divs := 0
  for (cc, name) in [("/usr/bin/gcc", "gcc"), ("/usr/bin/clang", "clang")] do
    if !(← System.FilePath.pathExists cc) then
      throw (IO.userError s!"strtod: compiler not found: {cc}")
    for opt in ["-O0", "-O2"] do
      let bin := s!"{tmpDir}/t_{name}{opt}"
      let r ← IO.Process.output { cmd := cc, args :=
        #["-std=c11", "-Wall", "-Wextra", "-Werror", "-Wno-nonnull", opt, "-o", bin, s!"{tmpDir}/t.c"] }
      if r.exitCode != 0 then
        throw (IO.userError s!"strtod: {name} {opt} compile failed:\n{r.stderr}")
      let out ← IO.Process.output { cmd := bin, args := #[] }
      let ls := (out.stdout.splitOn "\n").dropLast.map (· ++ "\n")
      if out.exitCode != 0 || ls.length != want.length then
        throw (IO.userError s!"strtod: {name} {opt}: exit {out.exitCode}, {ls.length} lines, not {want.length}")
      for (k, w, l) in keys.zip (want.zip ls) do
        if w != l then
          divs := divs + 1
          IO.eprintln s!"strtod: {k}: lean={repr w} {name} {opt}={repr l}"
  if divs != 0 then throw (IO.userError s!"strtod: {divs} divergences")
  -- the elaborated program's render, with translation_validate.sh's flags
  IO.FS.writeFile s!"{tmpDir}/render.c" (render vp.prog)
  let rc ← IO.Process.output { cmd := "gcc", args := #["-std=c11", "-Wall", "-Wextra", "-Werror",
    "-Wno-unused-variable", "-Wno-nonnull", "-c", s!"{tmpDir}/render.c", "-o", s!"{tmpDir}/render.o"] }
  if rc.exitCode != 0 then throw (IO.userError s!"strtod: rendered program does not compile: {rc.stderr}")
  IO.println s!"strtod: {rows.length} rows, {gen.length} strings generated, each in both modes and four builds"
  IO.println "strtod: strtod, strtof and atof give the value rounded once to nearest even, the end pointer and errno as glibc gives them, as gcc and clang run them, for decimal and hexadecimal constants, infinities, NaNs and their payloads, overflow and underflow; a null string traps nullArg in detection mode"

-- the type of a pointer to a function (C11 6.2.5p20, 6.7.6.1): one declared,
-- cast, compared and rendered, and the conversions 6.3.2.3 does not give,
-- each rejected for its reason
private def runFnTypes : IO Unit := do
  let path := "/tmp/lean_fnptr.c"
  let src := "int f(int k) { int (*fp)(int) = 0; int (*gp)(int) = (int (*)(int))fp; " ++
    "return (fp == 0) + (gp == fp) + (!fp) + k; }"
  IO.FS.writeFile path (src ++ "\n")
  let fe ← IO.Process.output { cmd := "python3", args := #["frontend/c_to_json.py", path] }
  let prog : CProgram ← ofExcept (do (Lean.fromJson? (← Lean.Json.parse fe.stdout) : Except String CProgram))
  let vp ← ofExcept (fullPipeline prog |>.mapError (fun e => s!"fnTypes: {repr e}"))
  -- both objects have the one pointer type, the pointee a function type
  let int_ : CType := .scalar ⟨true, .int_⟩ false
  let fnPtr : CType := .ptr (.fn int_ [int_]) false
  let body : List CStmt := match vp.prog.functions with
    | [g] => g.body.map stripLocs
    | _   => []
  let decls := body.filterMap fun s => match s with
    | .decl n ty _ => some (n, ty)
    | _            => none
  if decls.lookup "fp" != some fnPtr || decls.lookup "gp" != some fnPtr then
    throw (IO.userError s!"fnTypes: the declared types: {repr decls}")
  -- a null function pointer compares equal to 0 and to a cast of itself
  for k in [0, 1, 2] do
    match ← runSrc src [.scalar (vi32 k)] with
    | .done (some (.int _ v)) =>
      if v != 3 + k then throw (IO.userError s!"fnTypes: f({k}): expected {3 + k}, got {v}")
    | r => throw (IO.userError s!"fnTypes: f({k}): {repr r}")
  -- the elaborated program renders as C gcc compiles
  IO.FS.writeFile "/tmp/lean_fnptr_render.c" (render vp.prog)
  -- translation_validate.sh's flags for an elaborated render
  let cc ← IO.Process.output { cmd := "gcc", args := #["-std=c11", "-Wall", "-Wextra", "-Werror",
    "-Wno-unused-variable", "-c", "/tmp/lean_fnptr_render.c", "-o", "/tmp/lean_fnptr_render.o"] }
  if cc.exitCode != 0 then
    throw (IO.userError s!"fnTypes: the elaborated render does not compile: {cc.stderr}")
  -- the conversions C gives between two function pointer types (6.3.2.3p8),
  -- which gcc and clang refuse under -Wcast-function-type, so neither is an
  -- oracle case
  let verdict (src : String) : IO String := do
    IO.FS.writeFile path (src ++ "\n")
    let fe ← IO.Process.output { cmd := "python3", args := #["frontend/c_to_json.py", path] }
    if fe.exitCode != 0 then pure fe.stderr else
    match (do (Lean.fromJson? (← Lean.Json.parse fe.stdout) : Except String CProgram)) with
    | .error e => pure e
    | .ok prog => match fullPipeline prog with
      | .error e => pure (toString (repr e))
      | .ok _ => pure "accepted"
  for src in [
      "int f(void){ int (*p)(int) = 0; int (*q)(long) = (int (*)(long))p; return q == 0; }",
      "int f(void){ int (*p)(const int) = 0; int (*q)(int) = p; return q == 0; }"] do
    let got ← verdict src
    if got != "accepted" then throw (IO.userError s!"fnTypes: {src}: {got}")
  -- and the ones it does not, each for its reason; the two integer
  -- conversions are the ones 6.3.2.3p5 and p6 leave to the implementation,
  -- rejected here as not supported, so gcc and clang accept them and they
  -- are no oracle cases either
  let inc := "IncompleteType"
  for (src, want) in [
      ("int f(void){ int (*fp)(int) = 0; void *v = fp; return v == 0; }", "NotAssignable"),
      ("int f(void){ void *v = 0; int (*fp)(int) = v; return fp == 0; }", "NotAssignable"),
      ("int f(void){ void *v = 0; int (*fp)(int) = (int (*)(int))v; return fp == 0; }", "BadCast"),
      ("int f(void){ int (*fp)(int) = 0; unsigned long u = (unsigned long)fp; return u == 0; }",
        "BadCast"),
      ("int f(void){ unsigned long u = 0; int (*fp)(int) = (int (*)(int))u; return fp == 0; }",
        "BadCast"),
      ("int f(void){ int (*fp)(int) = 0; int (*gp)(int) = fp + 1; return gp == 0; }", inc),
      ("int f(void){ int (*fp)(int) = 0; return fp[0]; }", inc),
      ("int f(void){ int (*fp)(int) = 0; fp++; return fp == 0; }", inc),
      ("int f(void){ int (*p)(int) = 0; int (*q)(int) = 0; return p < q; }", inc),
      ("int f(void){ int (*fp)(int) = 0; return (int)sizeof *fp; }", inc),
      ("int f(void){ int (*fp)(int) = 0; int g = fp; return g; }", "NotAssignable"),
      -- a void * beside one, compared or as the other arm (voidMix)
      ("int f(void){ int (*fp)(int) = 0; void *vp = 0; return fp == vp; }", "BadOperands"),
      ("int f(void){ int (*fp)(int) = 0; void *vp = 0; return vp != fp; }", "BadOperands"),
      ("int f(int k){ int (*fp)(int) = 0; void *vp = 0; return (k ? fp : vp) == 0; }",
        "BadOperands"),
      ("int f(int k){ int (*fp)(int) = 0; const void *vp = 0; return (k ? vp : fp) == 0; }",
        "BadOperands"),
      -- a declaration of function type declares a function, here never
      -- defined (6.9p5); a cast to one: the front end's reason
      ("int f(void){ int (fo)(int); return fo == 0; }", "UnboundVar \"fo\""),
      ("int f(void){ int (*fp)(int) = 0; return (int (int))fp == 0; }", "Cast to non-scalar")] do
    let got ← verdict src
    if (got.splitOn want).length < 2 then
      throw (IO.userError s!"fnTypes: {src}: expected {want}, got {got}")
  -- a document whose function type carries a qualifier (6.7.3p9)
  let doc := "{\"schema_version\": 30, \"file\": \"t.c\", \"functions\": [{\"name\": \"f\", " ++
    "\"ret\": \"int\", \"params\": [{\"name\": \"p\", \"type\": {\"ptr\": {\"const\": true, " ++
    "\"fn\": \"int\", \"params\": [\"int\"]}}}], \"body\": [{\"kind\": \"return\", \"value\": " ++
    "{\"kind\": \"intlit\", \"radix\": 10, \"suffix\": \"\", \"value\": 0}}]}]}"
  match (Lean.fromJson? (← ofExcept (Lean.Json.parse doc)) : Except String CProgram) with
  | .error e =>
    if (e.splitOn "a function type is const").length < 2 then
      throw (IO.userError s!"fnTypes: a const function type: {e}")
  | .ok _ => throw (IO.userError "fnTypes: a const function type accepted")
  IO.println "function-pointer types: a pointer to a function declared, cast, compared and rendered; the conversions C forbids rejected, each for its reason"

-- the allocation functions as steps (C11 7.22.3): what each call gives, and
-- the undefined behavior of allocated storage. every program declares what
-- it calls and runs in both modes; a trap case is detection mode's and
-- defined mode's alike, except the punned object, which 6.5p7 refuses only
-- in detection mode
private def heapDecls : String :=
  "typedef unsigned long size_t;\nvoid *malloc(size_t);\nvoid *calloc(size_t, size_t);\n" ++
  "void *realloc(void *, size_t);\nvoid free(void *);\n"

private def runHeapOps : IO Unit := do
  for (name, src, v) in [
      ("a block written and read",
        "int f(int k) { int *p = malloc(sizeof(int)); *p = k + 1; int r = *p; free(p); return r; }",
        (6 : Int)),
      ("calloc's bytes are zero",
        "int f(int k) { char *c = calloc(4, 1); int r = c[0] + c[1] + c[2] + c[3] + k; free(c); return r; }",
        5),
      ("realloc keeps the first bytes and grows",
        "int f(int k) { int *p = malloc(sizeof(int)); p[0] = k; p = realloc(p, 2 * sizeof(int));" ++
        " p[1] = 7; int r = p[0] + p[1]; free(p); return r; }", 12),
      ("realloc to zero frees and gives null",
        "int f(int k) { int *p = malloc(sizeof(int)); p[0] = k; p = realloc(p, 0); return p == 0; }", 1),
      ("realloc of null allocates",
        "int f(int k) { int *p = realloc(0, sizeof(int)); p[0] = k; int r = p[0]; free(p); return r; }", 5),
      ("a zero size gives a pointer that frees",
        "int f(int k) { void *p = malloc(0); int r = (p != 0) + k; free(p); return r; }", 6),
      ("a request past the object limit gives null",
        "int f(int k) { void *p = malloc(16777217); return (p == 0) + k; }", 6),
      ("free of a null pointer does nothing",
        "int f(int k) { free(0); return k; }", 5),
      ("a block's address is 16-aligned",
        "int f(int k) { char *p = malloc(3); unsigned long a = (unsigned long)p;" ++
        " int r = (a % 16 == 0) + k; free(p); return r; }", 6),
      -- 6.5p6's last sentence: a byte no store has typed is read at any
      -- type, whatever else in the block is typed, so both modes agree
      ("bytes no store has typed are read beside typed ones",
        "int f(int k) { int *h = calloc(4, sizeof(int)); h[0] = k; h[2] = k + 1;" ++
        " int r = h[0] + h[1] + h[2] + h[3]; free(h); return r; }", 11),
      -- 6.5p6's second sentence: a store that writes the bytes again gives
      -- them its own type, the type they had before among them, so the read
      -- that follows is one 6.5p7 allows and both modes give the value
      ("bytes typed back by a later store",
        "int f(int k) { int *p = malloc(sizeof(int)); *p = k; short *q = (short *)p; *q = 1;" ++
        " *p = k + 1; int r = *p; free(p); return r; }", 6),
      -- the live blocks' bytes, which heapNew's limit is over, go back down
      -- on a free: the second request is null and the third fits again
      ("freed bytes come back to the allocation limit",
        "int f(int k) { char *a = malloc(10485760); char *b = malloc(10485760);" ++
        " int r = (a != 0) + (b == 0); free(a); char *c = malloc(10485760);" ++
        " r += (c != 0) + k; free(c); return r; }", 8),
      -- realloc gives the old block's bytes back before it asks for the new
      -- one, so the two together may be over the limit
      ("realloc grows a block past what both blocks together fit in",
        "int f(int k) { char *p = malloc(1048576); p[0] = k; char *q = realloc(p, 16777216);" ++
        " int r = (q != 0) * 10 + q[0]; free(q); return r; }", 15),
      -- a request realloc cannot meet leaves the old block as it was
      -- (7.22.3.5p3)
      ("a failed realloc leaves the old block",
        "int f(int k) { int *p = malloc(sizeof(int)); *p = k + 2; int *q = realloc(p, 16777217);" ++
        " int r = (q == 0) * 10 + *p; free(p); return r; }", 17),
      -- a read through a union member reinterprets the bytes (6.5.2.3p3),
      -- so it is not checked
      ("a union member read after another was stored",
        "union u { int i; short s; }; int f(int k) { union u *p = malloc(sizeof *p);" ++
        " p->i = 65536 * k + 1; int r = p->s; free(p); return r; }", 1),
      -- a union member stored through a struct member and an array element
      ("a union member read after a store into its struct member",
        "union n { struct { int x; int y; } st; short s; }; int f(int k) { union n *p = malloc(sizeof *p);" ++
        " p->st.x = 65536 * k + 1; int r = p->s; free(p); return r; }", 1),
      ("a union's array member read after a store into another",
        "union ar { int a[2]; short s[4]; }; int f(int k) { union ar *p = malloc(sizeof *p);" ++
        " p->a[0] = 65536 * k + 1; int r = p->s[0]; free(p); return r; }", 1),
      ("a union inside a struct, the struct's other member kept",
        "union u { int i; short s; }; struct w { int a; union u v; }; int f(int k) {" ++
        " struct w *p = malloc(sizeof *p); p->a = k; p->v.i = 65537; int r = p->v.s + p->a;" ++
        " free(p); return r; }", 6),
      -- the effective types of allocated storage, byte by byte (6.5p6):
      -- a read of untyped bytes beside typed ones, of bytes a later store
      -- typed again, through a union member, and of a whole struct or union
      ("untyped bytes beside a stored array element",
        "struct s1 { int a[2]; }; int f(int k) { struct s1 *p = calloc(1, sizeof *p); p->a[1] = k;" ++
        " short *q = (short *)p; int r = *q; free(p); return r; }", 0),
      ("untyped bytes of an array element beside a stored one",
        "struct s1 { int a[2]; }; int f(int k) { struct s1 *p = calloc(1, sizeof *p); p->a[0] = k;" ++
        " short *q = (short *)&p->a[1]; int r = *q; free(p); return r; }", 0),
      ("untyped bytes in a union beside a stored struct member",
        "struct pt { int x; int y; }; union w { struct pt s; long l; }; int f(int k) {" ++
        " union w *p = calloc(1, sizeof *p); p->s.x = k; short *q = (short *)((char *)p + 4);" ++
        " int r = *q; free(p); return r; }", 0),
      ("a member an int store typed, beside a short store",
        "struct pt { int x; int y; }; int f(int k) { struct pt *p = calloc(1, sizeof *p);" ++
        " int *q = (int *)p; q[1] = k; short *h = (short *)q; *h = 2; int r = p->y; free(p);" ++
        " return r; }", 5),
      ("a union member stored through a pointer to it, read through another",
        "union u { int i; short s; }; int f(int k) { union u *p = malloc(sizeof *p); int *q = &p->i;" ++
        " *q = 65536 * k + 1; int r = p->s; free(p); return r; }", 1),
      ("an int, then a short member over its first bytes, read at short",
        "union u { int i; short s; }; int f(int k) { union u *p = malloc(sizeof *p); int *q = (int *)p;" ++
        " *q = k; p->s = 2; short *h = (short *)p; int r = *h; free(p); return r; }", 2),
      ("a whole union copied after a member store",
        "union u { int i; short s; }; int f(int k) { union u *p = malloc(sizeof *p); p->s = k;" ++
        " union u t = *p; int r = t.s; free(p); return r; }", 5),
      ("a struct built member by member, copied whole",
        "struct pt { int x; int y; }; int f(int k) { struct pt *s = malloc(sizeof *s); s->x = k;" ++
        " s->y = 2; struct pt t = *s; free(s); return t.x + t.y; }", 7),
      ("a stored long reused as a struct, member by member",
        "struct pt { int x; int y; }; int f(int k) { long *l = malloc(8); *l = 5;" ++
        " struct pt *s = (struct pt *)l; s->x = 1; s->y = k; int r = s->x + s->y; free(s);" ++
        " return r; }", 6),
      ("a stored long reused as a struct, stores only",
        "struct pt { int x; int y; }; int f(int k) { long *l = malloc(8); *l = 5;" ++
        " struct pt *s = (struct pt *)l; s->x = 1; s->y = k; free(s); return 1; }", 1),
      ("a stored long cut to four bytes by realloc, read through int *",
        "int f(int k) { long *l = malloc(8); *l = k; int *q = realloc(l, 4); int r = *q; free(q);" ++
        " return r; }", 5),
      ("a block reused at another struct type, its old int in padding",
        "struct pt { int x; int y; }; struct nd { char t; long v; }; int f(int k) {" ++
        " struct pt *a = malloc(16); a->x = 1; a->y = 2; struct nd *n = (struct nd *)a; n->t = 'a';" ++
        " n->v = k; struct nd c = *n; free(n); return c.t + (int)c.v; }", 102)] do
    for d in [false, true] do
      match ← runSrc (heapDecls ++ src) [.scalar (vi32 5)] d with
      | .done (some (.int _ r)) =>
        if r != v then throw (IO.userError s!"heap ops: {name} detect={d}: expected {v}, got {r}")
      | r => throw (IO.userError s!"heap ops: {name} detect={d}: expected {v}, got {repr r}")
  for (name, src, t) in [
      ("a read after free",
        "int f(int k) { int *p = malloc(sizeof(int)); *p = k; free(p); return *p; }", Trap.deadDeref),
      -- calls first (6.5.2.2p10 allows either order), so the read follows
      -- the free; gcc and clang read first and give k
      ("a read the run orders after a call that frees its block",
        "int rel(int *p) { free(p); return 0; } int f(int k) { int *p = malloc(4); *p = k;" ++
        " return *p + rel(p); }", .deadDeref),
      ("arithmetic on a pointer into a freed block",
        "int f(int k) { int *p = malloc(2 * sizeof(int)); free(p); int *q = p + 1; return *q + k; }",
        .deadPtrUse),
      ("a second free",
        "int f(int k) { int *p = malloc(sizeof(int)); free(p); free(p); return k; }", .doubleFree),
      -- realloc to zero frees its block (7.22.3.5, as glibc), so a free
      -- after it is a second free, as the address sanitizer reports
      ("a free after realloc to zero",
        "int f(int k) { int *p = malloc(sizeof(int)); *p = k; void *q = realloc(p, 0); free(p);" ++
        " return q == 0; }", .doubleFree),
      -- the freed block is no longer exposed, so the address has no
      -- provenance, but an allocation returned it
      ("a second free through an address rebuilt from an integer",
        "int f(int k) { int *p = malloc(sizeof(int)); unsigned long a = (unsigned long)p; free(p);" ++
        " free((void *)a); return k; }", .doubleFree),
      ("free of a local's address",
        "int f(int k) { int v = k; free(&v); return v; }", .invalidFree),
      ("free of an interior pointer",
        "int f(int k) { int *p = malloc(2 * sizeof(int)); free(p + 1); return k; }", .invalidFree),
      ("free of a string literal",
        "int f(int k) { char *s = \"ab\"; free(s); return k; }", .invalidFree),
      ("a write one past the block",
        "int f(int k) { int *p = malloc(sizeof(int)); p[1] = k; free(p); return k; }", .oobDeref),
      -- an untyped byte is never an aliasing trap, whatever is typed
      -- beside it: a never-written one is indeterminate, as MSan reports,
      -- J.2's entry for malloc's value (7.22.3.4)
      ("a never-written int beside a stored one",
        "int f(int k) { int *p = malloc(8); p[0] = k; int r = p[1]; free(p); return r; }", .mallocIndet),
      -- the bytes realloc adds are its own entry (7.22.3.5), also kept by
      -- a later realloc; the bytes it copies are the old block's
      ("a never-written int realloc added",
        "int f(int k) { int *p = malloc(4); p[0] = k; p = realloc(p, 8); int r = p[1]; free(p);" ++
        " return r; }", .reallocIndet),
      ("bytes realloc added, copied by a second realloc",
        "int f(int k) { int *p = malloc(4); p = realloc(p, 8); p[0] = k; p = realloc(p, 16);" ++
        " int r = p[1]; free(p); return r; }", .reallocIndet),
      ("malloc's never-written bytes copied by realloc",
        "int f(int k) { int *p = malloc(8); p[1] = k; p = realloc(p, 16); p[2] = k; int r = p[0];" ++
        " free(p); return r; }", .mallocIndet),
      ("a struct's never-written member in a realloc'd block",
        "struct pt { int x; int y; }; int f(int k) { struct pt *p = malloc(4); p = realloc(p, 8);" ++
        " p->x = k; if (p->y) k = 0; free(p); return k; }", .reallocIndet),
      -- an automatic object's is J.2 entry 11 still, also with a block live
      ("a local's never-written element beside a block",
        "int f(int k) { int *p = malloc(4); *p = k; int a[2]; a[0] = *p; free(p); return a[1]; }",
        .indetUse)] do
    for d in [false, true] do
      match ← runSrc (heapDecls ++ src) [.scalar (vi32 5)] d with
      | .trapped t' _ =>
        if t' != t then
          throw (IO.userError s!"heap ops: {name} detect={d}: expected {repr t}, got {repr t'}")
      | r => throw (IO.userError s!"heap ops: {name} detect={d}: expected {repr t}, got {repr r}")
  -- a store gives allocated bytes an effective type (6.5p6), so a read of
  -- them through another type is one 6.5p7 refuses; defined mode reads the
  -- bytes. the three stores that type a block: *p, p[i], and a store that
  -- types bytes a store already typed, whose type replaces the first
  for (name, src, v) in [
      ("a punned allocated object",
        "int f(int k) { int *p = malloc(sizeof(int)); *p = k; short *q = (short *)p;" ++
        " int r = *q; free(p); return r; }", (5 : Int)),
      ("a punned allocated object typed through an index",
        "int f(int k) { int *p = malloc(sizeof(int)); p[0] = k; short *q = (short *)p;" ++
        " int r = *q; free(p); return r; }", 5),
      ("bytes typed again by a second store",
        "int f(int k) { int *p = malloc(sizeof(int)); *p = k; short *q = (short *)p; *q = 1;" ++
        " int r = *p; free(p); return r; }", 1),
      -- a byte inside a typed scalar is typed, so it is not one 6.5p6's
      -- last sentence reads at any type
      ("a byte inside a stored int",
        "int f(int k) { int *p = malloc(sizeof(int)); *p = k; char *c = (char *)p;" ++
        " short *q = (short *)(c + 2); int r = *q; free(p); return r; }", 0),
      -- 6.5p6's last sentence is over the bytes the access reaches, all of
      -- them: a read that starts on untyped bytes and runs into typed ones
      -- is reported just as the other way round is
      ("a read from untyped bytes into typed ones",
        "int f(int k) { long *lp = malloc(8); unsigned char *c = (unsigned char *)lp;" ++
        " c[0] = 0; c[1] = 0; c[2] = 0; c[3] = 0; int *ip = (int *)lp + 1; *ip = k;" ++
        " long r = *lp; free(lp); return (int)(r >> 32); }", 5),
      -- realloc keeps the effective types of the bytes it copies (6.5p6)
      ("a punned object kept by realloc",
        "int f(int k) { int *p = malloc(sizeof(int)); *p = k; p = realloc(p, 8); short *q = (short *)p;" ++
        " int r = *q; free(p); return r; }", 5),
      -- a struct read over members stored one by one: each stored object
      -- must be the member the struct has at its offset, which a short at
      -- the second int's place is not
      ("a struct over a stored member of another type",
        "struct pt { int x; int y; }; int f(int k) { int *p = malloc(8); *p = k;" ++
        " *(short *)((char *)p + 4) = 1; struct pt t = *(struct pt *)p; free(p); return t.x; }", 5),
      -- a union a member's store typed is read only at its members' types
      ("a union's bytes read through a type no member has",
        "union v { int i[2]; short s; }; int f(int k) { union v *p = malloc(sizeof *p); p->i[0] = k;" ++
        " p->i[1] = 0; long *q = (long *)p; int r = (int)*q; free(p); return r; }", 5),
      -- a type of one size and another rank, as long and long long are
      ("a stored long read through long long *",
        "int f(int k) { long *l = malloc(8); *l = k; long long *q = (long long *)l; int r = (int)*q;" ++
        " free(l); return r; }", 5),
      -- a store through a union member types the bytes as the member's type
      -- (6.5p6), so a read not through a member is checked against it
      ("a union's int member read through short *",
        "union u { int i; short s; }; int f(int k) { union u *p = malloc(sizeof *p);" ++
        " p->i = 65536 * k + 1; short *q = (short *)p; int r = *q; free(p); return r; }", 1),
      -- a store gives only the bytes it writes their type: the int's first
      -- two keep the int's, which no longer covers four bytes
      ("a short stored over an int's last bytes, the int read",
        "int f(int k) { int *p = malloc(sizeof(int)); *p = k; short *h = (short *)p + 1; *h = 0;" ++
        " int r = *p; free(p); return r; }", 5)] do
    match ← runSrc (heapDecls ++ src) [.scalar (vi32 5)] with
    | .done (some (.int _ r)) =>
      if r != v then throw (IO.userError s!"heap ops: {name}: expected {v}, got {r}")
    | r => throw (IO.userError s!"heap ops: {name}: expected {v}, got {repr r}")
    match ← runSrc (heapDecls ++ src) [.scalar (vi32 5)] true with
    | .trapped .aliasViolation _ => pure ()
    | r =>
      throw (IO.userError s!"heap ops: {name} in detection mode: expected Trap.aliasViolation, got {repr r}")
  -- a freed block's effective types go with it (heapFree), which no read
  -- can tell, so the records themselves; another block's stay
  let ti : CType := .scalar ⟨true, .int_⟩ false
  let some (m1, b1) := heapAlloc Mem.empty 8 none
    | throw (IO.userError "heap ops: b1: out of memory")
  let some (m2, b2) := heapAlloc m1 4 none
    | throw (IO.userError "heap ops: b2: out of memory")
  let m3 := recordEffTy (recordEffTy m2 ti ⟨(objPtr m2 b1).addr + 4, some b1⟩) ti (objPtr m2 b2)
  let m4 := heapFree m3 b1
  let at1 (m : Mem) := ((List.range 8).filter (fun d => m.heapTys.contains (b1, d))).length
  for (name, got, want) in [
      ("the stored block's records before the free", at1 m3, 4),
      ("the freed block's records", at1 m4, 0),
      ("the live block's records", m4.heapTys.size, 4),
      ("a second free", (heapFree m4 b1).heapTys.size, 4)] do
    if got != want then
      throw (IO.userError s!"heap ops: {name}: expected {want}, got {got}")
  -- records kept in detection mode only, the one that reads them: a store
  -- by storeAt and one by storeIndex leave none in defined mode
  let some (m5, b5) := heapAlloc Mem.empty 8 none
    | throw (IO.userError "heap ops: b5: out of memory")
  let ta : CType := .array ti 2
  let env (d : Bool) : Env := { scalars := .ofList [("p", some (.ptr ti (objPtr m5 b5))),
    ("q", some (.ptr ta (objPtr m5 b5)))], detect := d }
  let one := CExpr.intlit 1 .dec ""
  for d in [false, true] do
    let want := if d then 4 else 0
    match storeAt m5 (env d) (.var "p") one, storeIndex m5 (env d) (.deref (.var "q")) one one with
    | .ok ma, .ok mb =>
      for (name, got) in [("*p = 1", ma.heapTys.size), ("(*q)[1] = 1", mb.heapTys.size)] do
        if got != want then
          throw (IO.userError s!"heap ops: {name} detect={d}: expected {want} records, got {got}")
    | ra, rb => throw (IO.userError s!"heap ops: stores detect={d}: got {repr ra}, {repr rb}")
  IO.println "heap: malloc, calloc, realloc and free as C gives them; a use after free, a double free, an invalid free, a heap overflow and a punned allocated object trap"

-- heap (tests/locations/heap.c): one case per behavior of C11 7.22.3.
-- Cases 0 to 10 are the ones C defines the same way everywhere: each gives
-- the value gcc and clang give at -O0 and -O2, and detection mode leaves it
-- alone. Case 11 is realloc to zero, which C leaves to the implementation
-- (clang -O2 gives 0 where gcc and this allocator give 1), so main stops
-- before it. Cases 12 to 17 are the ones C leaves undefined: detection mode
-- traps on the case's line, and an undefined case's defined-mode value is
-- this semantics' own and is not compared with a native build, since a
-- native build may do anything there. Cases 18 to 34 are defined, compared
-- as 0 to 10 are: a character copy over a stored int, which leaves the bytes
-- it writes untyped, structs stored member by member, some members untyped
-- or char, then copied, union members read after another was stored, reads
-- of untyped bytes beside typed ones, a block reused at another type, and
-- realloc cutting a stored long. Cases 35 to 37 are undefined again, the
-- effective types of allocated storage (6.5p6-7) refusing a read, after
-- them so no line moves. Cases 38 and 39 are defined, compared as 0 to 10
-- are: a union's array member read through arithmetic on its elements and
-- through a second subscript, after another member was stored (viaUnion's
-- two arms). Case 10 keeps its block, which detection mode reports with the
-- location of the call that made it
private def runHeap : IO Unit := do
  let fe ← IO.Process.output { cmd := "python3", args := #["frontend/c_to_json.py", "tests/locations/heap.c"] }
  let prog : CProgram ← ofExcept (do (Lean.fromJson? (← Lean.Json.parse fe.stdout) : Except String CProgram))
  let vp ← ofExcept (fullPipeline prog |>.mapError (fun e => s!"heap: {repr e}"))
  let run (k : Int) (d : Bool) := runProgram vp "f" [.scalar (vi32 k)] 10000 d
  -- the cases a native build runs, 0 to 10, 18 to 34, 38 and 39
  let shared := 11
  let ks : List Int := (List.range 12).map Int.ofNat ++ (List.range 17).map (Int.ofNat · + 18) ++
    [38, 39]
  let vals : List Int := [1, 1, 18, 15, 5, 6, 6, 5, 89, 10, 11, 1, 20, 19, 117, 6, 22, 1,
    0, 0, 0, 1, 1, 2, 3, 3, 3, 33, 131, 38, 5]
  let mut lean : List Int := []
  for (k, v) in ks.zip vals do
    match run k false with
    | .ok (.done (some (.int _ v'))) =>
      if v' != v then throw (IO.userError s!"heap: f({k}): expected {v}, got {v'}")
      lean := lean ++ [v']
    | r => throw (IO.userError s!"heap: f({k}): expected {v}, got {repr r}")
    if (run k true).toOption != (run k false).toOption then
      throw (IO.userError s!"heap: f({k}): detection mode gives {repr (run k true)}")
  -- a case C leaves undefined traps on its own line
  for (k, t, line) in [(12, Trap.deadDeref, 99), (13, .doubleFree, 101), (14, .invalidFree, 103),
      (15, .invalidFree, 105), (16, .oobDeref, 107), (17, .aliasViolation, 113),
      (35, .aliasViolation, 291), (36, .aliasViolation, 300), (37, .aliasViolation, 310)] do
    match run k true with
    | .ok (.trapped t' (some l)) =>
      if t' != t || l.line != line then
        throw (IO.userError s!"heap: f({k}): expected {repr t} on line {line}, got {repr t'} on {l.line}")
    | r => throw (IO.userError s!"heap: f({k}): expected {repr t}, got {repr r}")
  -- a memory error traps in defined mode too; only 6.5p7's access needs
  -- detection mode, where defined mode reads the bytes
  for (k, t) in [(12, Trap.deadDeref), (13, .doubleFree), (14, .invalidFree), (15, .invalidFree),
      (16, .oobDeref)] do
    match run k false with
    | .ok (.trapped t' _) =>
      if t' != t then throw (IO.userError s!"heap: f({k}): defined mode gives {repr t'}")
    | r => throw (IO.userError s!"heap: f({k}): defined mode expected {repr t}, got {repr r}")
  for (k, v) in [((17 : Int), (17 : Int)), (35, 35), (36, 1), (37, 37)] do
    match run k false with
    | .ok (.done (some (.int _ v'))) =>
      if v' != v then throw (IO.userError s!"heap: f({k}): defined mode expected {v}, got {v'}")
    | r => throw (IO.userError s!"heap: f({k}): defined mode expected {v}, got {repr r}")
  -- the cases C defines against gcc and clang, as runAliasing compares. The
  -- undefined cases are warnings by design, each off by the flag that names
  -- it, so the translation unit still builds
  let src ← IO.FS.readFile "tests/locations/heap.c"
  let cSrc := "#include <stdio.h>\n" ++ src ++
    "int main(void) {\n" ++
    s!"    for (int k = 0; k < {shared}; k++) printf(\"%d\\n\", f(k));\n" ++
    "    for (int k = 18; k < 35; k++) printf(\"%d\\n\", f(k));\n" ++
    "    for (int k = 38; k < 40; k++) printf(\"%d\\n\", f(k));\n" ++
    "    return 0;\n" ++
    "}\n"
  let tmpDir := "/tmp/lean_heap"
  let _ ← IO.Process.output { cmd := "mkdir", args := #["-p", tmpDir] }
  IO.FS.writeFile s!"{tmpDir}/t.c" cSrc
  let quiet := #["-Wno-use-after-free", "-Wno-free-nonheap-object", "-Wno-maybe-uninitialized"]
  for (compilerPath, compilerName, off) in [("/usr/bin/gcc", "gcc", quiet),
      ("/usr/bin/clang", "clang", #["-Wno-free-nonheap-object"])] do
    if !(← System.FilePath.pathExists compilerPath) then
      throw (IO.userError s!"heap: compiler not found: {compilerPath}")
    for opt in ["-O0", "-O2"] do
      let binFile := s!"{tmpDir}/t_{compilerName}{opt}"
      let cc ← IO.Process.output { cmd := compilerPath, args :=
        #["-std=c11", "-Wall", "-Wextra", "-Werror"] ++ off ++ #[opt, "-o", binFile, s!"{tmpDir}/t.c"] }
      if cc.exitCode != 0 then
        throw (IO.userError s!"heap: {compilerName} {opt} compile failed:\n{cc.stderr}")
      let r ← IO.Process.output { cmd := binFile, args := #[] }
      if r.exitCode != 0 then throw (IO.userError s!"heap: {compilerName} {opt} run failed")
      let cOut := r.stdout.splitOn "\n" |>.filter (!·.isEmpty)
      if cOut.length != shared + 19 then
        throw (IO.userError s!"heap: {compilerName} {opt}: got {cOut.length} lines, expected {shared + 19}")
      for (k, (got, lv)) in (ks.take shared ++ ks.drop 12).zip (cOut.zip (lean.take shared ++ lean.drop 12)) do
        let .some nv := parseDecIntLocal got
          | throw (IO.userError s!"heap: {compilerName} {opt}: f({k}): unreadable {got}")
        if nv != lv then
          throw (IO.userError s!"heap: f({k}): lean={lv} {compilerName} {opt}={nv}")
  -- the elaborated program renders as C gcc compiles
  IO.FS.writeFile "/tmp/lean_heap_render.c" (render vp.prog)
  -- translation_validate.sh's flags for an elaborated render
  let rc ← IO.Process.output { cmd := "gcc", args := #["-std=c11", "-Wall", "-Wextra", "-Werror",
    "-Wno-unused-variable"] ++ quiet ++ #["-c", "/tmp/lean_heap_render.c", "-o", "/tmp/lean_heap_render.o"] }
  if rc.exitCode != 0 then
    throw (IO.userError s!"heap: rendered program does not compile: {rc.stderr}")
  -- the block case 10 leaves allocated: detection mode reports it with the
  -- location of its malloc and its size, defined mode reports none, and the
  -- run is the same either way
  for (d, want) in [(false, ([] : List (Nat × Nat))), (true, [(94, 4)])] do
    let c ← ofExcept (initConfig vp "f" [.scalar (vi32 10)] d |>.mapError (fun e => s!"heap: {repr e}"))
    let (_, r, o) := runObs c {} 10000
    match r with
    | .done (some (.int _ 11)) => pure ()
    | r => throw (IO.userError s!"heap: f(10) detect={d}: expected 11, got {repr r}")
    let got := o.leaks.map fun (l, b) => ((l.map (·.line)).getD 0, b)
    if got != want then
      throw (IO.userError s!"heap: f(10) detect={d}: expected leaks {want}, got {got}")
  -- a case that frees what it allocated leaves none
  let c ← ofExcept (initConfig vp "f" [.scalar (vi32 0)] true |>.mapError (fun e => s!"heap: {repr e}"))
  let (_, _, o) := runObs c {} 10000
  if !o.leaks.isEmpty then throw (IO.userError s!"heap: f(0): expected no leaks, got {o.leaks.length}")
  IO.println "heap fixture: each allocation C defines gives the value gcc and clang give in both modes; each one it leaves undefined traps in detection mode on its line; a run's leaked blocks are reported there, with their allocation's location"

-- a function designator as a pointer value (C11 6.3.2.1p4), and a call
-- through one (6.5.2.2p1): every case of the fixture C defines, none
-- showing an address, gives what gcc and clang give at -O0 and -O2, and the
-- same in detection mode; f, &f and *f elaborate to the one address of the
-- function's object; a call through a pointer to no function, or to one of
-- an incompatible type, traps on its line in both modes, as does a store
-- into a function; one through another enum's type does not. an indirect
-- call's order notes name its callee's spelling
private def runFnPtrs : IO Unit := do
  let fe ← IO.Process.output { cmd := "python3", args := #["frontend/c_to_json.py", "tests/locations/fnptrs.c"] }
  let prog : CProgram ← ofExcept (do (Lean.fromJson? (← Lean.Json.parse fe.stdout) : Except String CProgram))
  let vp ← ofExcept (fullPipeline prog |>.mapError (fun e => s!"fnptrs: {repr e}"))
  let run (k : Int) (d : Bool) := runProgram vp "f" [.scalar (vi32 k)] 10000 d
  let vals : List Int := [15, 1, 111, 11, 111, 311, 11, 111, 11, 11,
    11, 14, 226, 32, 17, 32, 64, 18, 20, 1217, 1111, 1056, 101, 29203, 11001, 30]
  -- f(22) to f(25) are the traps below
  let ks : List Int := (List.range 22).map Int.ofNat ++ [26, 27, 28, 29]
  let mut lean : List Int := []
  for (k, v) in ks.zip vals do
    match run k false with
    | .ok (.done (some (.int _ v'))) =>
      if v' != v then throw (IO.userError s!"fnptrs: f({k}): expected {v}, got {v'}")
      lean := lean ++ [v']
    | r => throw (IO.userError s!"fnptrs: f({k}): expected {v}, got {repr r}")
    if (run k true).toOption != (run k false).toOption then
      throw (IO.userError s!"fnptrs: f({k}): detection mode gives {repr (run k true)}")
  -- a call C leaves undefined traps on its own line, in both modes
  for (k, t, line) in [((22 : Int), Trap.badFnCall, 135), (23, .badFnCall, 141), (24, .nullDeref, 146),
      (25, .constWrite, 152), (31, .badFnCall, 203), (32, .badFnCall, 208), (33, .badFnCall, 212),
      (34, .badFnCall, 216)] do
    for d in [false, true] do
      match run k d with
      | .ok (.trapped t' (some l)) =>
        if t' != t || l.line != line then
          throw (IO.userError s!"fnptrs: f({k}) detect={d}: expected {repr t} on line {line}, got {repr t'} on {l.line}")
      | r => throw (IO.userError s!"fnptrs: f({k}) detect={d}: expected {repr t}, got {repr r}")
  -- f(30): undefined, not trapped (enums resolved before the run), pinned
  for d in [false, true] do
    match run 30 d with
    | .ok (.done (some (.int _ 1))) => pure ()
    | r => throw (IO.userError s!"fnptrs: f(30) detect={d}: expected 1, got {repr r}")
  -- against gcc and clang, as runAliasing compares. the incompatible cast
  -- f(22) makes is a warning by design, off by the flag that names it
  let src ← IO.FS.readFile "tests/locations/fnptrs.c"
  let cSrc := "#include <stdio.h>\n" ++ src ++
    "int main(void) {\n" ++
    "    static const int ks[] = {" ++ ", ".intercalate (ks.map toString) ++ "};\n" ++
    s!"    for (int i = 0; i < {ks.length}; i++) printf(\"%d\\n\", f(ks[i]));\n" ++
    "    return 0;\n" ++
    "}\n"
  let tmpDir := "/tmp/lean_fnptrs"
  let _ ← IO.Process.output { cmd := "mkdir", args := #["-p", tmpDir] }
  IO.FS.writeFile s!"{tmpDir}/t.c" cSrc
  for (compilerPath, compilerName, off) in [("/usr/bin/gcc", "gcc", "-Wno-cast-function-type"),
      ("/usr/bin/clang", "clang", "-Wno-cast-function-type-mismatch")] do
    if !(← System.FilePath.pathExists compilerPath) then
      throw (IO.userError s!"fnptrs: compiler not found: {compilerPath}")
    for opt in ["-O0", "-O2"] do
      let binFile := s!"{tmpDir}/t_{compilerName}{opt}"
      let cc ← IO.Process.output { cmd := compilerPath, args :=
        #["-std=c11", "-Wall", "-Wextra", "-Werror", off, opt, "-o", binFile, s!"{tmpDir}/t.c"] }
      if cc.exitCode != 0 then
        throw (IO.userError s!"fnptrs: {compilerName} {opt} compile failed:\n{cc.stderr}")
      let r ← IO.Process.output { cmd := binFile, args := #[] }
      if r.exitCode != 0 then throw (IO.userError s!"fnptrs: {compilerName} {opt} run failed")
      let cOut := r.stdout.splitOn "\n" |>.filter (!·.isEmpty)
      if cOut.length != vals.length then
        throw (IO.userError
          s!"fnptrs: {compilerName} {opt}: got {cOut.length} lines, expected {vals.length}")
      for (k, (got, lv)) in ks.zip (cOut.zip lean) do
        let .some nv := parseDecIntLocal got
          | throw (IO.userError s!"fnptrs: {compilerName} {opt}: f({k}): unreadable {got}")
        if nv != lv then
          throw (IO.userError s!"fnptrs: f({k}): lean={lv} {compilerName} {opt}={nv}")
  -- the elaborated program renders as C gcc compiles
  IO.FS.writeFile "/tmp/lean_fnptrs_render.c" (render vp.prog)
  -- translation_validate.sh's flags for an elaborated render
  let rc ← IO.Process.output { cmd := "gcc", args := #["-std=c11", "-Wall", "-Wextra", "-Werror",
    "-Wno-unused-variable", "-Wno-cast-function-type", "-c", "/tmp/lean_fnptrs_render.c", "-o",
    "/tmp/lean_fnptrs_render.o"] }
  if rc.exitCode != 0 then
    throw (IO.userError s!"fnptrs: rendered program does not compile: {rc.stderr}")
  -- the fixture's static table holds its functions' addresses
  let addr (n : String) : CExpr := .addrOf (.var ("__fn_" ++ n))
  match vp.prog.statics.find? (·.name == "tab") with
  | some { init := some (.agg _ items), .. } =>
    if items.map (·.2.2.2.2) != [addr "g", addr "h", addr "g"] then
      throw (IO.userError s!"fnptrs: tab's items: {repr items}")
  | s => throw (IO.userError s!"fnptrs: tab: {repr s}")
  -- g, &g, *g and **g elaborate to one expression
  let path := "/tmp/lean_fnptrs_shape.c"
  IO.FS.writeFile path ("int g(int x) { return x; }\n" ++
    "int f(int k) { int (*a)(int) = g; int (*b)(int) = &g; int (*c)(int) = *g; " ++
    "int (*d)(int) = **g; return (a == b) + (c == d) + k; }\n")
  let fe ← IO.Process.output { cmd := "python3", args := #["frontend/c_to_json.py", path] }
  let prog : CProgram ← ofExcept (do (Lean.fromJson? (← Lean.Json.parse fe.stdout) : Except String CProgram))
  let vp ← ofExcept (fullPipeline prog |>.mapError (fun e => s!"fnptrs: {repr e}"))
  let body := ((vp.prog.functions.find? (·.name == "f")).map (·.body.map stripLocs)).getD []
  let inits := body.filterMap fun s => match s with
    | .decl n _ (some e) => some (n, e)
    | _                  => none
  if inits != ["a", "b", "c", "d"].map (·, addr "g") then
    throw (IO.userError s!"fnptrs: the designators elaborate to {repr inits}")
  match runProgram vp "f" [.scalar (vi32 1)] 10000 false with
  | .ok (.done (some (.int _ 3))) => pure ()
  | r => throw (IO.userError s!"fnptrs: the designators' program: expected 3, got {repr r}")
  -- an indirect call stays in statement position with its own callee, its
  -- argument cast to the parameter's type and its result through a
  -- temporary of the result's type, as a direct call's
  let path := "/tmp/lean_fnptrs_call.c"
  IO.FS.writeFile path ("int g(int x) { return x; }\n" ++
    "int f(int k) { int (*p)(int) = g; char c = (char)k; long r = p(c); return (int)r; }\n")
  let fe ← IO.Process.output { cmd := "python3", args := #["frontend/c_to_json.py", path] }
  let prog : CProgram ← ofExcept (do (Lean.fromJson? (← Lean.Json.parse fe.stdout) : Except String CProgram))
  let vp ← ofExcept (fullPipeline prog |>.mapError (fun e => s!"fnptrs: {repr e}"))
  let body := ((vp.prog.functions.find? (·.name == "f")).map (·.body.map stripLocs)).getD []
  let int_ : CType := .scalar ⟨true, .int_⟩ false
  let long_ : CType := .scalar ⟨true, .long_⟩ false
  let want : List CStmt := [.decl "__ct0" int_ (some (.callPtr (.var "p") [.cast int_ (.var "c")])),
    .decl "r" long_ (some (.cast long_ (.var "__ct0")))]
  if (body.drop 2).take 2 != want then
    throw (IO.userError s!"fnptrs: the indirect call elaborates to {repr body}")
  match runProgram vp "f" [.scalar (vi32 7)] 10000 false with
  | .ok (.done (some (.int _ 7))) => pure ()
  | r => throw (IO.userError s!"fnptrs: the indirect call's program: expected 7, got {repr r}")
  -- a parameter's qualifier is not part of the function's type (6.7.6.3p15):
  -- the type checker's side, then fnOf's
  let consts := [
    ("int g(const int x) { return x + 1; }\nint r(int *const p) { return *p; }\n" ++
      "int f(int k) { int (*p)(int) = g; int (*q)(int *) = r; return p(k) + q(&k); }", 15),
    ("int g(const int x) { return x + 1; }\n" ++
      "int f(int k) { int (*p)(int) = (int (*)(int))g; return p(k); }", 8)]
  for (src, n) in consts do
    for d in [false, true] do
      match ← runSrc src [.scalar (vi32 7)] d with
      | .done (some (.int _ v)) =>
        if v != n then
          throw (IO.userError s!"fnptrs: const parameter (detect {d}): expected {n}, got {v}")
      | r => throw (IO.userError s!"fnptrs: const parameter (detect {d}): expected {n}, got {repr r}")
  -- the callee and an argument unsequenced (6.5p2, 6.5.2.2p10): a write in
  -- one and an access in the other trap on the call's line in both modes,
  -- the call in an expression and as an initializer
  let gh := "int g(int x) { return x + 1; }\nint h(int x) { return x * 2; }\nint f(int k) {\n"
  let tI := "    int (*t[2])(int) = {g, h};\n    int i = k;\n"
  let qI := "    int (*q)(int) = g;\n"
  for (i, src, line) in [(0, tI ++ "    return t[i++](i);\n", 6),
      (1, tI ++ "    int r = t[i++](i);\n    return r;\n", 6),
      (2, qI ++ "    return q((q = h, 5));\n", 5),
      (3, qI ++ "    int r = q((q = h, 5));\n    return r;\n", 5)] do
    let path := s!"/tmp/lean_fnptrs_unseq{i}.c"
    IO.FS.writeFile path (gh ++ src ++ "}\n")
    let fe ← IO.Process.output { cmd := "python3", args := #["frontend/c_to_json.py", path] }
    let prog : CProgram ← ofExcept (do (Lean.fromJson? (← Lean.Json.parse fe.stdout) : Except String CProgram))
    let vp ← ofExcept (fullPipeline prog |>.mapError (fun e => s!"fnptrs: unseq{i}: {repr e}"))
    for d in [false, true] do
      match runProgram vp "f" [.scalar (vi32 1)] 10000 d with
      | .ok (.trapped .unsequenced (some l)) =>
        if l.line != line then
          throw (IO.userError s!"fnptrs: unseq{i} detect={d}: expected line {line}, got {l.line}")
      | r => throw (IO.userError s!"fnptrs: unseq{i} detect={d}: expected unsequenced, got {repr r}")
  -- order notes (6.5.2.2p10) for indirect calls: a callee's read of a
  -- pointer another call sets, and a call writing what the expression
  -- reads, named by the callee's spelling, global or local, else (*)
  let use := "int g(int x) { return x + 1; }\nint h(int x) { return x * 2; }\nint (*gp)(int) = g;\n" ++
    "int use(int k) { return gp(k); }\nint retarget(int k) { gp = h; return k; }\n" ++
    "int f(int k) {\n    int r = use(k) + retarget(k);\n    return r;\n}\n"
  let wr := "int x;\nint w(int v) { x = v; return 1; }\nvoid wv(int v) { x = v; }\n" ++
    "int (*p)(int) = w;\nvoid (*pv)(int) = wv;\nint f(int k) {\n    int (*q)(int) = w;\n" ++
    "    int a = x + p(k);\n    int b = x + (*p)(k);\n    int c = x + q(k);\n    int d = x + (pv(k), 1);\n" ++
    "    int e[2] = {0, 0};\n    x = 0;\n    e[x] = p(1);\n    return a + b + c + d + e[0];\n}\n"
  for (i, src, v, want) in [(0, use, (7 : Int), [(7, ["use", "retarget"])]),
      (1, wr, 16, [(8, ["p"]), (9, ["(*)"]), (10, ["q"]), (11, ["pv"]), (14, ["p"])])] do
    let path := s!"/tmp/lean_fnptrs_order{i}.c"
    IO.FS.writeFile path src
    let fe ← IO.Process.output { cmd := "python3", args := #["frontend/c_to_json.py", path] }
    let prog : CProgram ← ofExcept (do (Lean.fromJson? (← Lean.Json.parse fe.stdout) : Except String CProgram))
    let vp ← ofExcept (fullPipeline prog |>.mapError (fun e => s!"fnptrs: order{i}: {repr e}"))
    let c ← ofExcept (initConfig vp "f" [.scalar (vi32 3)] false |>.mapError (fun e => s!"fnptrs: order{i}: {repr e}"))
    let (_, r, o) := runObs c {} 10000
    match r with
    | .done (some (.int _ v')) =>
      if v' != v then throw (IO.userError s!"fnptrs: order{i}: expected {v}, got {v'}")
    | r => throw (IO.userError s!"fnptrs: order{i}: expected {v}, got {repr r}")
    let got := o.notes.map fun (l, cs) => ((l.map (·.line)).getD 0, cs)
    if got != want then throw (IO.userError s!"fnptrs: order{i}: expected notes {want}, got {got}")
  -- the library functions the semantics runs as steps, through pointers
  -- (tests/locations/libptrs.c): each case's result, stdout and exit as
  -- gcc and clang give them in both modes; a misuse's trap at the
  -- program's call
  let src ← IO.FS.readFile "tests/locations/libptrs.c"
  let b (s : String) : List UInt8 := s.toUTF8.toList
  let lvals : List (Int × Int × String) := [(0, 349075, ""), (1, 586562, ""), (2, 974395, ""),
    (3, 672151, ""), (4, 138744, ""), (5, 966757, ""), (6, 966757, ""), (7, 42, ""), (8, 0, ""),
    (9, 9, ""), (10, 69, "Abc\nd\n"), (11, 127, "")]
  for (k, v, so) in lvals do
    for d in [false, true] do
      match ← runSrcIO src [.scalar (vi32 k)] [] d with
      | (.done (some (.int _ v')), io) =>
        if v' != v || io.out != b so || !io.err.isEmpty then
          throw (IO.userError s!"lib pointers: f({k}) detect={d}: expected {v} {repr so}, got {v'} {repr io.out}")
      | (r, _) => throw (IO.userError s!"lib pointers: f({k}) detect={d}: expected {v}, got {repr r}")
  for d in [false, true] do
    match ← runSrc src [.scalar (vi32 12)] d with
    | .exited 3 => pure ()
    | r => throw (IO.userError s!"lib pointers: f(12) detect={d}: expected exit 3, got {repr r}")
  for (k, t, line) in [((13 : Int), Trap.overlap, 43), (14, .doubleFree, 44), (15, .badFnCall, 45),
      (16, .badFnCall, 46)] do
    for d in [false, true] do
      match ← runSrc src [.scalar (vi32 k)] d with
      | .trapped t' (some l) =>
        if t' != t || l.line != line || l.file.isSome then
          throw (IO.userError s!"lib pointers: f({k}) detect={d}: expected {repr t} on line {line}, got {repr t'} at {repr l}")
      | r => throw (IO.userError s!"lib pointers: f({k}) detect={d}: expected {repr t}, got {repr r}")
  -- against gcc and clang; the undefined cases are compiled, not run
  let mainC := "int main(int argc, char **argv) {\n    (void)argc;\n" ++
    "    printf(\"%d\\n\", f(atoi(argv[1])));\n    return 0;\n}\n"
  IO.FS.writeFile s!"{tmpDir}/libptrs.c" (src ++ mainC)
  let gccOff := #["-Wno-cast-function-type", "-Wno-restrict", "-Wno-stringop-truncation",
    "-Wno-maybe-uninitialized", "-Wno-use-after-free"]
  for (cc, name, off) in [("/usr/bin/gcc", "gcc", gccOff),
      ("/usr/bin/clang", "clang", #["-Wno-cast-function-type-mismatch"])] do
    for opt in ["-O0", "-O2"] do
      let bin := s!"{tmpDir}/libptrs_{name}{opt}"
      let r ← IO.Process.output { cmd := cc, args :=
        #["-std=c11", "-Wall", "-Wextra", "-Werror"] ++ off ++ #[opt, "-o", bin, s!"{tmpDir}/libptrs.c"] }
      if r.exitCode != 0 then
        throw (IO.userError s!"lib pointers: {name} {opt} compile failed:\n{r.stderr}")
      for (k, v, so) in lvals ++ [(12, 0, "")] do
        let out ← IO.Process.output { cmd := bin, args := #[toString k] }
        let want := if k == 12 then ("", 3) else (so ++ s!"{v}\n", 0)
        if (out.stdout, out.exitCode) != want then
          throw (IO.userError s!"lib pointers: f({k}): {name} {opt} gives {repr out.stdout} rc {out.exitCode}")
  -- the render takes each address by its name again, and compiles
  let fe ← IO.Process.output { cmd := "python3", args := #["frontend/c_to_json.py", "tests/locations/libptrs.c"] }
  let prog : CProgram ← ofExcept (do (Lean.fromJson? (← Lean.Json.parse fe.stdout) : Except String CProgram))
  let vp ← ofExcept (fullPipeline prog |>.mapError (fun e => s!"lib pointers: {repr e}"))
  IO.FS.writeFile s!"{tmpDir}/libptrs_render.c" (render vp.prog)
  let rc ← IO.Process.output { cmd := "gcc", args := #["-std=c11", "-Wall", "-Wextra", "-Werror",
    "-Wno-unused-variable", "-Wno-cast-function-type", "-c", s!"{tmpDir}/libptrs_render.c", "-o",
    s!"{tmpDir}/libptrs_render.o"] }
  if rc.exitCode != 0 then
    throw (IO.userError s!"lib pointers: rendered program does not compile: {rc.stderr}")
  IO.println "function pointers: a designator, &f and *f are one pointer value; tables, members, byte copies, casts and callbacks give the value gcc and clang give in both modes; a call through a pointer no function or another function's type traps, as does a callee unsequenced with an argument; an indirect call's order notes name its callee; the library's step functions through pointers as gcc and clang run them, a misuse trapped at the program's call"

-- function declarations (C11 6.7.6.3): a call through a prototype to a
-- function defined later, mutual recursion, a block-scope prototype hiding
-- a local (6.2.1p4), static and static inline functions, and parameters
-- unnamed or named apart give C's values in both modes; declarations of one
-- function not compatible (6.7p4, 6.2.7p2) are ConflictingTypes; a use of
-- one declared and never defined is rejected; the render of a forward call
-- compiles
private def runFnDecls : IO Unit := do
  let fwd := "int g(int x);\nint f(int k) { return g(k) + 1; }\nint g(int x) { return x * 3; }"
  for (src, k, v) in [(fwd, (4 : Int), (13 : Int)),
      ("int odd(int n);\nint even(int n) { return n == 0 ? 1 : odd(n - 1); }\n" ++
        "int odd(int n) { return n == 0 ? 0 : even(n - 1); }\n" ++
        "int f(int k) { return even(k) * 10 + odd(k + 1); }", 6, 11),
      ("int f(int k) { int g = k; { int g(int); k = g(k); } return k + g; }\n" ++
        "int g(int x) { return x * 2; }", 5, 15),
      ("static int s(int);\nstatic inline int si(int x) { return x + 1; }\n" ++
        "int f(int k) { return s(k) + si(k); }\nstatic int s(int x) { return x * 10; }", 2, 23),
      ("int g(int a, int b);\nint g(int, int);\nint f(int k) { return g(k, 1); }\n" ++
        "int g(int x, int y) { return x - y; }", 9, 8)] do
    for d in [false, true] do
      match ← runSrc src [.scalar (vi32 k)] d with
      | .done (some (.int _ v')) =>
        if v' != v then throw (IO.userError s!"fn decls: {src}: f({k}) detect={d}: expected {v}, got {v'}")
      | r => throw (IO.userError s!"fn decls: {src}: f({k}) detect={d}: expected {v}, got {repr r}")
  let path := "/tmp/lean_fn_decls.c"
  let verdict (src : String) : IO String := do
    IO.FS.writeFile path (src ++ "\n")
    let fe ← IO.Process.output { cmd := "python3", args := #["frontend/c_to_json.py", path] }
    if fe.exitCode != 0 then pure fe.stderr else
    match (do (Lean.fromJson? (← Lean.Json.parse fe.stdout) : Except String CProgram)) with
    | .error e => pure e
    | .ok prog => match fullPipeline prog with
      | .error e => pure (toString (repr e))
      | .ok vp => match runProgram vp "f" [] 10000 false with
        | .ok (.done (some (.int _ v))) => pure s!"accepted {v}"
        | r => pure s!"accepted, ran {repr r}"
  for (src, want) in [
      ("int g(int); long g(int x) { return x; } int f(void) { return 0; }", "ConflictingTypes \"g\""),
      ("int g(int x) { return x; } int f(void) { long g(int); return 0; }", "ConflictingTypes \"g\""),
      -- a parameter's qualifier, and an array parameter's adjustment, are
      -- not part of the type (6.7.6.3p7, p15)
      ("int g(const int); int g(int x) { return x; } int f(void) { return g(4); }", "accepted 4"),
      ("int g(int a[3]); int g(int *a) { return a[0]; } int f(void) { int b[3] = {5, 6, 7}; return g(b); }",
        "accepted 5"),
      -- declared and never defined (6.9p5)
      ("int g(int); int f(void) { return g(1); }", "UnknownFunction \"g\""),
      ("int f(void) { int (fo)(int); int (*p)(int) = fo; return p == 0; }", "UnboundVar \"fo\"")] do
    let got ← verdict src
    if (got.splitOn want).length < 2 then
      throw (IO.userError s!"fn decls: {src}: expected {want}, got {got}")
  -- both renders carry a prototype for each function, so both compile
  IO.FS.writeFile path (fwd ++ "\n")
  let fe ← IO.Process.output { cmd := "python3", args := #["frontend/c_to_json.py", path] }
  let prog : CProgram ← ofExcept (do (Lean.fromJson? (← Lean.Json.parse fe.stdout) : Except String CProgram))
  let vp ← ofExcept (fullPipeline prog |>.mapError (fun e => s!"fn decls: {repr e}"))
  for (mode, p, flags) in [("identity", prog, #[]), ("elab", vp.prog, #["-Wno-unused-variable"])] do
    let out := s!"/tmp/lean_fn_decls_{mode}.c"
    IO.FS.writeFile out (render p)
    -- translation_validate.sh's flags for each mode
    let cc ← IO.Process.output { cmd := "gcc", args := #["-std=c11", "-Wall", "-Wextra",
      "-Werror"] ++ flags ++ #["-c", out, "-o", s!"/tmp/lean_fn_decls_{mode}.o"] }
    if cc.exitCode != 0 then
      throw (IO.userError s!"fn decls: the {mode} render does not compile: {cc.stderr}")
  IO.println ("fn decls: prototypes, forward, block-scope and static declarations read; calls before " ++
    "the definition run; incompatible declarations rejected as ConflictingTypes; the render compiles")

-- declarations without a prototype (C11 6.7.6.3p14-15, 6.5.2.2p6): each
-- defined case of tests/locations/noproto.c gives gcc's and clang's value
-- in both modes; each undefined one traps on its line, argCount, argType
-- or an argument's own trap first; a matching call elaborates to a call
-- through the prototype, a mismatched one to badCall; a block's () keeps
-- the file's prototype unless an object hides it; a definition not
-- compatible with such a declaration is ConflictingTypes; the render
-- compiles
private def runNoProto : IO Unit := do
  let fe ← IO.Process.output { cmd := "python3", args := #["frontend/c_to_json.py", "tests/locations/noproto.c"] }
  let prog : CProgram ← ofExcept (do (Lean.fromJson? (← Lean.Json.parse fe.stdout) : Except String CProgram))
  let vp ← ofExcept (fullPipeline prog |>.mapError (fun e => s!"noproto: {repr e}"))
  let run (k : Int) (d : Bool) := runProgram vp "f" [.scalar (vi32 k)] 10000 d
  let vals : List Int := [81, 123, 77, 266, 12, 11]
  let ks : List Int := (List.range vals.length).map Int.ofNat
  for (k, v) in ks.zip vals do
    for d in [false, true] do
      match run k d with
      | .ok (.done (some (.int _ v'))) =>
        if v' != v then throw (IO.userError s!"noproto: f({k}) detect={d}: expected {v}, got {v'}")
      | r => throw (IO.userError s!"noproto: f({k}) detect={d}: expected {v}, got {repr r}")
  for (k, t, line) in [((6 : Int), Trap.argCount "g", 32), (7, .argCount "g", 33), (8, .argType "g", 34),
      (9, .argType "g", 35), (10, .divByZero, 37)] do
    for d in [false, true] do
      match run k d with
      | .ok (.trapped t' (some l)) =>
        if t' != t || l.line != line then
          throw (IO.userError s!"noproto: f({k}) detect={d}: expected {repr t} on line {line}, got {repr t'} on {l.line}")
      | r => throw (IO.userError s!"noproto: f({k}) detect={d}: expected {repr t}, got {repr r}")
  -- against gcc and clang, as runFnPtrs compares; the undefined cases are
  -- compiled, not run
  let src ← IO.FS.readFile "tests/locations/noproto.c"
  let cSrc := "#include <stdio.h>\n" ++ src ++
    "int main(void) {\n" ++
    "    static const int ks[] = {" ++ ", ".intercalate (ks.map toString) ++ "};\n" ++
    s!"    for (int i = 0; i < {ks.length}; i++) printf(\"%d\\n\", f(ks[i]));\n" ++
    "    return 0;\n" ++
    "}\n"
  let tmpDir := "/tmp/lean_noproto"
  let _ ← IO.Process.output { cmd := "mkdir", args := #["-p", tmpDir] }
  IO.FS.writeFile s!"{tmpDir}/t.c" cSrc
  -- gcc -O2 inlines case 7's g(), whose x is unset by design; clang warns
  -- by default of every argument passed without a prototype
  for (compilerPath, compilerName, off) in [("/usr/bin/gcc", "gcc", "-Wno-maybe-uninitialized"),
      ("/usr/bin/clang", "clang", "-Wno-deprecated-non-prototype")] do
    if !(← System.FilePath.pathExists compilerPath) then
      throw (IO.userError s!"noproto: compiler not found: {compilerPath}")
    for opt in ["-O0", "-O2"] do
      let binFile := s!"{tmpDir}/t_{compilerName}{opt}"
      let cc ← IO.Process.output { cmd := compilerPath, args :=
        #["-std=c11", "-Wall", "-Wextra", "-Werror", off, opt, "-o", binFile, s!"{tmpDir}/t.c"] }
      if cc.exitCode != 0 then
        throw (IO.userError s!"noproto: {compilerName} {opt} compile failed:\n{cc.stderr}")
      let r ← IO.Process.output { cmd := binFile, args := #[] }
      if r.exitCode != 0 then throw (IO.userError s!"noproto: {compilerName} {opt} run failed")
      let cOut := r.stdout.splitOn "\n" |>.filter (!·.isEmpty)
      if cOut.length != vals.length then
        throw (IO.userError
          s!"noproto: {compilerName} {opt}: got {cOut.length} lines, expected {vals.length}")
      for (k, (got, v)) in ks.zip (cOut.zip vals) do
        let .some nv := parseDecIntLocal got
          | throw (IO.userError s!"noproto: {compilerName} {opt}: f({k}): unreadable {got}")
        if nv != v then
          throw (IO.userError s!"noproto: f({k}): lean={v} {compilerName} {opt}={nv}")
  -- the elaborated program renders as C gcc compiles, with
  -- translation_validate.sh's flags for an elaborated render
  IO.FS.writeFile "/tmp/lean_noproto_render.c" (render vp.prog)
  let rc ← IO.Process.output { cmd := "gcc", args := #["-std=c11", "-Wall", "-Wextra", "-Werror",
    "-Wno-unused-variable", "-c", "/tmp/lean_noproto_render.c", "-o", "/tmp/lean_noproto_render.o"] }
  if rc.exitCode != 0 then
    throw (IO.userError s!"noproto: rendered program does not compile: {rc.stderr}")
  -- a matching call is a call with its argument cast, a mismatched one a
  -- badCall with the arguments as they are
  let path := "/tmp/lean_noproto_shape.c"
  IO.FS.writeFile path ("int g();\n" ++
    "int f(int k) { char c = (char)k; if (k > 5) return g(c, 1); return g(c); }\n" ++
    "int g(int x) { return x; }\n")
  let fe ← IO.Process.output { cmd := "python3", args := #["frontend/c_to_json.py", path] }
  let prog : CProgram ← ofExcept (do (Lean.fromJson? (← Lean.Json.parse fe.stdout) : Except String CProgram))
  let vp ← ofExcept (fullPipeline prog |>.mapError (fun e => s!"noproto: shape: {repr e}"))
  let body := ((vp.prog.functions.find? (·.name == "f")).map (·.body.map stripLocs)).getD []
  let rec flat : List CStmt → List CStmt
    | [] => []
    | .ite _ t none :: ss => flat t ++ flat ss
    | .ite _ t (some e) :: ss => flat t ++ flat e ++ flat ss
    | s :: ss => s :: flat ss
  let int_ : CType := .scalar ⟨true, .int_⟩ false
  let ss := flat body
  let good := ss.filter fun s => match s with
    | .decl _ t (some (.call "g" as)) => t == int_ && as == [.cast int_ (.var "c")]
    | _ => false
  let bad := ss.filter fun s => match s with | .badCall _ _ _ => true | _ => false
  if good.length != 1 || bad != [.badCall "g" true [.var "c", .intlit 1 .dec ""]] then
    throw (IO.userError s!"noproto: the calls elaborate to {repr body}")
  match runProgram vp "f" [.scalar (vi32 4)] 10000 false, runProgram vp "f" [.scalar (vi32 6)] 10000 false with
  | .ok (.done (some (.int _ 4))), .ok (.trapped (.argCount "g") _) => pure ()
  | r, r' => throw (IO.userError s!"noproto: shape: expected 4 and argCount, got {repr r}, {repr r'}")
  -- a later () in the block keeps the composite's prototype (6.2.7p4):
  -- gcc and clang give 23
  IO.FS.writeFile path ("int f(int k) {\n  int g(int);\n  int g();\n  return g(2L) + k;\n}\n" ++
    "int g(int x) { return x * 10; }\n")
  let fe ← IO.Process.output { cmd := "python3", args := #["frontend/c_to_json.py", path] }
  let prog : CProgram ← ofExcept (do (Lean.fromJson? (← Lean.Json.parse fe.stdout) : Except String CProgram))
  let vp ← ofExcept (fullPipeline prog |>.mapError (fun e => s!"noproto: composite: {repr e}"))
  for d in [false, true] do
    match runProgram vp "f" [.scalar (vi32 3)] 10000 d with
    | .ok (.done (some (.int _ 23))) => pure ()
    | r => throw (IO.userError s!"noproto: composite: detect={d}: expected 23, got {repr r}")
  -- an object hiding the file's prototype: the block's () forms no
  -- composite (6.2.7p4), so g(2L) is undefined (6.5.2.2p6) and traps
  IO.FS.writeFile path ("int g(int);\nint f(int a) { int r = 0; if (a == 1) { int g = 1; " ++
    "{ int g(); r = g(2L); } } return r; }\nint g(int x) { return x * 10; }\n")
  let fe ← IO.Process.output { cmd := "python3", args := #["frontend/c_to_json.py", path] }
  let prog : CProgram ← ofExcept (do (Lean.fromJson? (← Lean.Json.parse fe.stdout) : Except String CProgram))
  let vp ← ofExcept (fullPipeline prog |>.mapError (fun e => s!"noproto: hidden: {repr e}"))
  for d in [false, true] do
    match runProgram vp "f" [.scalar (vi32 1)] 10000 d, runProgram vp "f" [.scalar (vi32 0)] 10000 d with
    | .ok (.trapped (.argType "g") (some l)), .ok (.done (some (.int _ 0))) =>
      if l.line != 2 then throw (IO.userError s!"noproto: hidden: detect={d}: trapped on line {l.line}")
    | r, r' => throw (IO.userError s!"noproto: hidden: detect={d}: expected argType g and 0, got {repr r}, {repr r'}")
  -- 6.7.6.3p15: a parameter the promotions change, or another result
  for s in ["int g(); int g(char c) { return c; }", "int g(); long g(void) { return 0; }"] do
    IO.FS.writeFile path (s ++ "\n")
    let fe ← IO.Process.output { cmd := "python3", args := #["frontend/c_to_json.py", path] }
    let prog : CProgram ← ofExcept (do (Lean.fromJson? (← Lean.Json.parse fe.stdout) : Except String CProgram))
    match fullPipeline prog with
    | .error e =>
      if ((toString (repr e)).splitOn "ConflictingTypes \"g\"").length < 2 then
        throw (IO.userError s!"noproto: {s}: expected ConflictingTypes g, got {repr e}")
    | .ok _ => throw (IO.userError s!"noproto: {s}: accepted")
  -- the step itself: a badCall with no arguments halts with its trap
  let cfg : Config := { cont := .seq [.badCall "g" true []] .stop, env := { scalars := ∅ }, calls := [] }
  match step? cfg with
  | some (.halt (.trapped (.argCount "g"))) => pure ()
  | _ => throw (IO.userError "noproto: a badCall does not step to argCount")
  IO.println ("noproto: calls through a declaration without a prototype run when the promoted arguments " ++
    "match the definition, give gcc's and clang's values, and trap argCount or argType on their line when " ++
    "they do not; incompatible declarations rejected")

-- formatted i/o (C11 7.21.6): the seven's literal formats checked against
-- their promoted arguments, the arguments past the format promoted
-- (6.5.2.2p7); each rejection with its reason
private def runFormats : IO Unit := do
  let path := "/tmp/lean_formats.c"
  let check (src : String) : IO (Except String (Except PipelineError ValidatedProgram)) := do
    IO.FS.writeFile path (src ++ "\n")
    let fe ← IO.Process.output { cmd := "python3", args := #["frontend/c_to_json.py", path] }
    if fe.exitCode != 0 then return .error fe.stderr
    let prog : CProgram ← ofExcept (do (Lean.fromJson? (← Lean.Json.parse fe.stdout) : Except String CProgram))
    return .ok (fullPipeline prog)
  let io := "#include <stdio.h>\n"
  -- each printf conversion with each flag C gives it a meaning, widths,
  -- precisions, * for both, each length; each scanf conversion with
  -- widths and lengths, white space, ordinary bytes, %% and scansets; the
  -- counterparts (7.16.1.1p2), and adjacent literals
  let src := io ++ "int f(int k) {\n" ++
    "  char c = 'a'; short h = 2; unsigned short uh = 2; unsigned char uc = 3; signed char sc = 4;\n" ++
    "  long l = 5; long long ll = 6; unsigned u = 7; unsigned long ul = 8; unsigned long long ull = 9;\n" ++
    "  char b[16] = \"xy\"; unsigned char ub[4] = \"u\"; signed char sb[4] = \"s\"; void *p = b; int n = 0;\n" ++
    "  int r = printf(\"%d %i %-d %+d % d %05d %5d %.3d %-+5.2d %*d %.*d %*.*d %.d\\n\",\n" ++
    "    k, k, k, k, k, k, k, k, k, 3, k, 2, k, 4, 2, k, k);\n" ++
    "  r += printf(\"%u %o %#o %x %#x %X %#X %-8x %08X %.0u %5.3o %-#10x\\n\", u, u, u, u, u, u, u, u, u, u, u, u);\n" ++
    "  r += printf(\"%c %-3c %5c %s %-5s %.2s %*s %-*.*s %p %-20p %20p %%\\n\", k, c, uc, b, b, b, 4, b, 6, 1, b, p, p, p);\n" ++
    "  r += printf(\"%hhd %hd %ld %lld %zd %td %jd %hhi %li\\n\", sc, h, l, ll, l, l, l, c, l);\n" ++
    "  r += printf(\"%hhu %hu %lu %llu %zu %tu %ju %hhx %ho %lX %llo %zx %to %jX\\n\",\n" ++
    "    uc, uh, ul, ull, ul, ul, ul, uc, uh, ul, ull, ul, ul, ul);\n" ++
    "  r += printf(\"%u %d %hhu %zd %s %s\\n\", k, u, c, l, ub, sb);\n" ++
    "  r += printf(\"%d\" \"\\n\", k);\n" ++
    "  r += fprintf(stderr, \"%s=%d\\n\", b, k) + sprintf(b, \"%x\", u) + snprintf(b, sizeof b, \"%lu\", ul);\n" ++
    "  r += scanf(\"%d %i %u %o %x %X %c %s %5d %3c %10s\", &n, &n, &u, &u, &u, &u, b, b, &n, b, b);\n" ++
    "  r += scanf(\"%hhd %hd %ld %lld %zd %td %jd %hhu %hu %lu %llu %zu %tu %ju\",\n" ++
    "    &sc, &h, &l, &ll, &l, &l, &l, &uc, &uh, &ul, &ull, &ul, &ul, &ul);\n" ++
    "  r += scanf(\" a=%d,%%\\t\\n%[^\\n] %[]a-] %3[a-z]\", &n, b, b, b);\n" ++
    "  r += fscanf(stdin, \"%d\", &n) + sscanf(\"12 34\", \"%d %u\", &n, &u) + scanf(\"%d\", &u);\n" ++
    "  return r + n; }"
  let vp ← match ← check src with
    | .ok (.ok vp) => pure vp
    | r => throw (IO.userError s!"formats: the accepted program: {repr (r.map (·.map (·.prog.file)))}")
  -- translation_validate.sh's flags for an elaborated render
  IO.FS.writeFile "/tmp/lean_formats_render.c" (render vp.prog)
  let rc ← IO.Process.output { cmd := "gcc", args := #["-std=c11", "-Wall", "-Wextra", "-Werror",
    "-Wno-unused-variable", "-c", "/tmp/lean_formats_render.c", "-o", "/tmp/lean_formats_render.o"] }
  if rc.exitCode != 0 then
    throw (IO.userError s!"formats: rendered program does not compile: {rc.stderr}")
  -- accepted, not rendered: gcc's -Wformat warns of these, C does not
  -- (7.21.6.1p2, 7.16.1.1p2)
  for s in ["int f(int k){ return printf(\"%d\\n\", k, k, \"x\"); }",
      "int f(char *s){ return printf(\"%p %s\", s, (const unsigned char *)s); }",
      "int f(char *s){ return sscanf(s, \"%d\", &(int){0}, 1); }"] do
    match ← check (io ++ s) with
    | .ok (.ok _) => pure ()
    | r => throw (IO.userError s!"formats: {s}: expected accepted, got {repr (r.map (·.map (·.prog.file)))}")
  -- a program with a call accepted runs
  match ← runSrc (io ++ "int f(int k){ if (k < 0) return printf(\"%d\\n\", k); return k + 1; }")
      [.scalar (vi32 4)] with
  | .done (some (.int _ 5)) => pure ()
  | r => throw (IO.userError s!"formats: run: expected 5, got {repr r}")
  -- sizeof of a call in a static's initializer, its value folded
  match ← runSrc (io ++ "static int k = sizeof(printf(\"%d\\n\", 1));\nint f(void) { return k; }") [] with
  | .done (some (.int _ 4)) => pure ()
  | r => throw (IO.userError s!"formats: sizeof static: expected 4, got {repr r}")
  -- the elaborated call: each argument after the format its promotion, the
  -- format under its const char * cast; an array decays to the char * it
  -- is (castIfNeeded leaves it), a long as it is
  match ← check (io ++ "int f(int k) { char c = 'a'; short h = 2; unsigned char uc = 3; _Bool t = 1;\n" ++
      "  char b[4] = \"x\"; long l = 5; return printf(\"%d %d %d %d %s %ld\\n\", c, h, uc, t, b, l) + k; }") with
  | .ok (.ok vp) =>
    let body := ((vp.prog.functions.find? (·.name == "f")).map (·.body.map stripLocs)).getD []
    let es := ((body.mapM (mapS (m := StateM (List CExpr)) fun e => do
      modify (e :: ·); pure e)).run []).2
    let int : CType := .scalar ⟨true, .int_⟩ false
    let cstr : CType := .ptr (.scalar mkCharType true) false
    let ok := es.any fun e => match e with
      | .call "printf" (.cast t (.var n) :: as) =>
        t == cstr && n.startsWith "__lit" &&
        as == [.cast int (.var "c"), .cast int (.var "h"), .cast int (.var "uc"), .cast int (.var "t"),
               .var "b", .var "l"]
      | _ => false
    if !ok then throw (IO.userError s!"formats: the call elaborates to {repr body}")
  | r => throw (IO.userError s!"formats: shape: {repr (r.map (·.map (·.prog.file)))}")
  -- rejected, each with its reason
  let fn := "int f(int k, long l, unsigned u, int *ip, const int *cp, char *cs, void *vp) {\n  "
  let rejects : List (String × String × String) := [
    ("const char *s = \"%d\"; return printf(s, k);", "printf", "the format is not a string literal"),
    ("char s[] = \"%d\"; return printf(s, k);", "printf", "the format is not a string literal"),
    ("return printf(\"%f\", k);", "printf", "%f: argument 2 does not have the type it takes"),
    ("return printf(\"%e\", k);", "printf", "%e: argument 2 does not have the type it takes"),
    ("return printf(\"%g\", k);", "printf", "%g: argument 2 does not have the type it takes"),
    ("return printf(\"%a\", k);", "printf", "%a: argument 2 does not have the type it takes"),
    ("return printf(\"%Lf\", k);", "printf", "%L: long double"),
    ("return printf(\"%hf\", 1.0);", "printf", "%hf: a length modifier with f"),
    ("return printf(\"%n\", ip);", "printf", "%n: the n conversion"),
    ("return printf(\"%k\", k);", "printf", "%k: no conversion k"),
    ("return printf(\"a%\");", "printf", "%: the format ends inside a conversion specification"),
    ("return printf(\"%lc\", k);", "printf", "%lc: wide characters"),
    ("return printf(\"%ls\", cs);", "printf", "%ls: wide characters"),
    ("return printf(\"%#d\", k);", "printf", "%#d: the # flag with d"),
    ("return printf(\"%#s\", cs);", "printf", "%#s: the # flag with s"),
    ("return printf(\"%#c\", k);", "printf", "%#c: the # flag with c"),
    ("return printf(\"%#p\", vp);", "printf", "%#p: the # flag with p"),
    ("return printf(\"%0s\", cs);", "printf", "%0s: the 0 flag with s"),
    ("return printf(\"%0c\", k);", "printf", "%0c: the 0 flag with c"),
    ("return printf(\"%0p\", vp);", "printf", "%0p: the 0 flag with p"),
    ("return printf(\"%+u\", u);", "printf", "%+u: the + flag with u"),
    ("return printf(\"% x\", u);", "printf", "% x: the space flag with x"),
    ("return printf(\"%+s\", cs);", "printf", "%+s: the + flag with s"),
    ("return printf(\"%+c\", k);", "printf", "%+c: the + flag with c"),
    ("return printf(\"% p\", vp);", "printf", "% p: the space flag with p"),
    ("return printf(\"%.3c\", k);", "printf", "%.3c: a precision with c"),
    ("return printf(\"%.3p\", vp);", "printf", "%.3p: a precision with p"),
    ("return printf(\"%hp\", vp);", "printf", "%hp: a length modifier with p"),
    ("return printf(\"%hs\", cs);", "printf", "%hs: a length modifier with s"),
    ("return printf(\"%hc\", k);", "printf", "%hc: a length modifier with c"),
    ("return printf(\"%l%\");", "printf", "%l%: a length modifier with %"),
    ("return printf(\"%5%\");", "printf", "%5%: anything between % and %"),
    ("return printf(\"%2147483648d\", k);", "printf", "%2147483648d: a width or precision past INT_MAX"),
    ("return printf(\"%d %d\", k);", "printf", "too few arguments"),
    ("return printf(\"%ld\", k);", "printf", "%ld: argument 2 does not have the type it takes"),
    ("return printf(\"%d\", l);", "printf", "%d: argument 2 does not have the type it takes"),
    ("return printf(\"%c\", l);", "printf", "%c: argument 2 does not have the type it takes"),
    ("return printf(\"%s\", ip);", "printf", "%s: argument 2 does not have the type it takes"),
    ("return printf(\"%p\", ip);", "printf", "%p: argument 2 does not have the type it takes"),
    ("return printf(\"%zu\", u);", "printf", "%zu: argument 2 does not have the type it takes"),
    ("return printf(\"%*d\", l, k);", "printf", "%*d: argument 2 does not have the type it takes"),
    ("return fprintf(stderr, \"%s\", k);", "fprintf", "%s: argument 3 does not have the type it takes"),
    ("return scanf(\"%*d\");", "scanf", "%*: assignment suppression"),
    ("return scanf(\"%0d\", ip);", "scanf", "%0d: a width of 0"),
    ("return scanf(\"%ld\", ip);", "scanf", "%ld: argument 2 does not have the type it takes"),
    ("return scanf(\"%d\", cp);", "scanf", "%d: argument 2 does not have the type it takes"),
    ("return scanf(\"%d\", k);", "scanf", "%d: argument 2 does not have the type it takes"),
    ("return scanf(\"%hhd\", cs);", "scanf", "%hhd: argument 2 does not have the type it takes"),
    ("return scanf(\"%c\", ip);", "scanf", "%c: argument 2 does not have the type it takes"),
    ("return scanf(\"%5[\", cs);", "scanf", "%5[: an unterminated ["),
    ("return scanf(\"%lf\", ip);", "scanf", "%lf: argument 2 does not have the type it takes"),
    ("double d; return scanf(\"%f\", &d);", "scanf", "%f: argument 2 does not have the type it takes"),
    ("float x; return scanf(\"%lf\", &x);", "scanf", "%lf: argument 2 does not have the type it takes"),
    ("const float x = 0; return scanf(\"%f\", &x);", "scanf", "%f: argument 2 does not have the type it takes"),
    ("double d; return scanf(\"%Lf\", &d);", "scanf", "%L: long double"),
    ("float x; return scanf(\"%hf\", &x);", "scanf", "%hf: a length modifier with f"),
    ("return scanf(\"%n\", ip);", "scanf", "%n: the n conversion"),
    ("return scanf(\"%ls\", cs);", "scanf", "%ls: wide characters"),
    ("return scanf(\"%hs\", cs);", "scanf", "%hs: a length modifier with s"),
    ("return scanf(\"%d %d\", ip);", "scanf", "too few arguments"),
    ("return sscanf(cs, \"%d\", u);", "sscanf", "%d: argument 3 does not have the type it takes")]
  for (body, g, msg) in rejects do
    match ← check (io ++ fn ++ body ++ " }") with
    | .ok (.error (.typeError _ (.BadFormat g' m))) =>
      if g' != g || m != msg then
        throw (IO.userError s!"formats: {body}: expected {g} {repr msg}, got {g'} {repr m}")
    | r => throw (IO.userError s!"formats: {body}: expected BadFormat {repr msg}, got {repr (r.map (·.map (·.prog.file)))}")
  -- fewer arguments than the fixed parameters, and a fixed one not its
  -- parameter's type
  for (body, g, want, got) in [("return printf();", "printf", 1, 0),
      ("char b[4]; return snprintf(b, 4);", "snprintf", 3, 2)] do
    match ← check (io ++ fn ++ body ++ " }") with
    | .ok (.error (.validation ⟨_, .ArityMismatch g' w n⟩)) =>
      if g' != g || w != want || n != got then
        throw (IO.userError s!"formats: {body}: expected ArityMismatch {g} {want} {got}")
    | r => throw (IO.userError s!"formats: {body}: expected ArityMismatch, got {repr (r.map (·.map (·.prog.file)))}")
  match ← check (io ++ fn ++ "return fprintf(\"x\", \"y\"); }") with
  | .ok (.error (.typeError _ (.NotAssignable _ _))) => pure ()
  | r => throw (IO.userError s!"formats: fprintf(\"x\", \"y\"): expected a TypeError, got {repr (r.map (·.map (·.prog.file)))}")
  -- a void argument (6.3.2.2p1, 6.5.2.2p4)
  match ← check (io ++ "void g(void) { }\nint f(int k) { return printf(\"x%d\\n\", k, g()); }") with
  | .ok (.error (.typeError _ (.IncompleteType (.void _)))) => pure ()
  | r => throw (IO.userError s!"formats: void argument: expected IncompleteType, got {repr (r.map (·.map (·.prog.file)))}")
  IO.println ("formats: printf's and scanf's literal formats checked against their arguments' promoted types; " ++
    "each conversion, flag and length C leaves undefined, and each long double, %n or non-literal format, " ++
    "rejected with its reason; the arguments past the format promoted (6.5.2.2p7), a void one rejected " ++
    "as IncompleteType; sizeof of a call in a static's initializer folded")

-- character I/O (C11 7.21.7): each defined case of tests/locations/stdio.c,
-- fed its stdin, gives gcc's and clang's result, stdout and stderr in both
-- modes; each undefined one traps on its line, badStream, its string's
-- own access trap or fgets's destination's, with its output so far
private def runIo : IO Unit := do
  let src ← IO.FS.readFile "tests/locations/stdio.c"
  let b (s : String) : List UInt8 := s.toUTF8.toList
  -- k, stdin, result, stdout, stderr
  let defs : List (Int × List UInt8 × Int × String × String) := [
    (0, [], 65, "A", ""), (1, [], 3, "hi\n", ""), (2, [], 1, "", "oops\n"), (3, [], 438, "op", "er"),
    (4, [], -1, "", ""), (5, [], -1, "", ""), (6, b "abc\nde", 6, "", ""),
    (7, b "ab\ncd", 111, "ab\ncdcd", ""), (8, b "q", 113111, "", ""),
    (9, b "abcdefg\n", 3, "abc|def|g\n|", ""), (10, b "xy\nz\n", 1332, "y\n", ""),
    (11, [255, 0], 2549999, "", ""), (18, [], 1, "", ""),
    -- fread: the bytes read, a partial element stored and not counted
    (23, b "abc", 3, "abc", ""), (24, [1, 0, 0, 0, 2, 3], 1017699, "", ""), (25, b "q", 113, "", ""),
    (26, [], 0, "", ""), (27, b "abcd\nxy", 3120, "abcd\n", "")]
  for (k, i, v, so, se) in defs do
    for d in [false, true] do
      match ← runSrcIO src [.scalar (vi32 k)] i d with
      | (.done (some (.int _ v')), io) =>
        if v' != v || io.out != b so || io.err != b se then
          throw (IO.userError s!"io: f({k}) detect={d}: expected {v} {repr so} {repr se}, got {v'} {repr io.out} {repr io.err}")
      | (r, _) => throw (IO.userError s!"io: f({k}) detect={d}: expected {v}, got {repr r}")
  -- k, stdin, trap in detection and in defined mode, line, stdout before it
  let undefs : List (Int × List UInt8 × Trap × Trap × Nat × String) := [
    (12, [], .badStream, .badStream, 72, "so far"), (13, [], .badStream, .badStream, 73, ""),
    (14, [], .nullArg, .nullDeref, 74, ""), (15, [], .arrayArg, .oobDeref, 75, ""),
    (16, b "abcdefgh\n", .arrayArg, .oobDeref, 76, "a"), (17, [], .indetUse, .indetUse, 77, ""),
    -- fgets at the end, n <= 0 and n > 1, with s null, a literal, one past
    (19, [], .nullArg, .nullDeref, 81, ""), (20, [], .nullArg, .nullDeref, 82, ""),
    (21, [], .literalWrite, .literalWrite, 83, ""), (22, [], .arrayArg, .oobDeref, 84, ""),
    -- fread's request past ptr with stdin short, ptr null, one byte short,
    -- a literal; a stream not one of the three; a request of all of size_t,
    -- past 2^64 and of 2^64
    (28, b "abc", .arrayArg, .oobDeref, 117, ""),
    (29, [], .nullArg, .nullDeref, 119, ""), (30, b "abcdefghi", .arrayArg, .oobDeref, 120, ""),
    (31, [], .badStream, .badStream, 121, ""), (32, b "ab", .literalWrite, .literalWrite, 122, ""),
    (34, b "abc", .arrayArg, .oobDeref, 126, ""), (35, b "abc", .arrayArg, .oobDeref, 128, ""),
    (36, b "abc", .arrayArg, .oobDeref, 130, "")]
  for (k, i, dt, dm, line, so) in undefs do
    for d in [false, true] do
      let t := if d then dt else dm
      match ← runSrcIO src [.scalar (vi32 k)] i d with
      | (.trapped t' (some l), io) =>
        if t' != t || l.line != line || io.out != b so || !io.err.isEmpty then
          throw (IO.userError s!"io: f({k}) detect={d}: expected {repr t} on line {line} after {repr so}, got {repr t'} on {l.line} after {repr io.out}")
      | (r, _) => throw (IO.userError s!"io: f({k}) detect={d}: expected {repr t}, got {repr r}")
  -- fread's null ptr with a request of 0: nullArg in detection mode only
  for d in [false, true] do
    match ← runSrcIO src [.scalar (vi32 33)] [] d, d with
    | (.trapped .nullArg (some l), _), true =>
      if l.line != 124 then throw (IO.userError s!"io: f(33): expected nullArg on line 124, got {l.line}")
    | (.done (some (.int _ 0)), _), false => pure ()
    | (r, _), _ => throw (IO.userError s!"io: f(33) detect={d}: got {repr r}")
  -- against gcc and clang, each case fed its stdin, its result printed after
  -- its own output; the undefined cases are compiled, not run
  let cSrc := "#include <stdlib.h>\n" ++ src ++
    "int main(int argc, char **argv) {\n" ++
    "    (void)argc;\n" ++
    "    printf(\"%d\\n\", f(atoi(argv[1])));\n" ++
    "    return 0;\n" ++
    "}\n"
  let tmpDir := "/tmp/lean_io"
  let _ ← IO.Process.output { cmd := "mkdir", args := #["-p", tmpDir] }
  IO.FS.writeFile s!"{tmpDir}/t.c" cSrc
  -- the undefined cases' null arguments, unset array and short buffer,
  -- which the compilers see
  for (compilerPath, compilerName, off) in [("/usr/bin/gcc", "gcc", #["-Wno-nonnull",
      "-Wno-maybe-uninitialized", "-Wno-stringop-overflow", "-Wno-attribute-warning"]),
      ("/usr/bin/clang", "clang", #["-Wno-nonnull"])] do
    if !(← System.FilePath.pathExists compilerPath) then
      throw (IO.userError s!"io: compiler not found: {compilerPath}")
    for opt in ["-O0", "-O2"] do
      let binFile := s!"{tmpDir}/t_{compilerName}{opt}"
      let cc ← IO.Process.output { cmd := compilerPath, args :=
        #["-std=c11", "-Wall", "-Wextra", "-Werror"] ++ off ++ #[opt, "-o", binFile, s!"{tmpDir}/t.c"] }
      if cc.exitCode != 0 then
        throw (IO.userError s!"io: {compilerName} {opt} compile failed:\n{cc.stderr}")
      for (k, i, v, so, se) in defs ++ [(33, [], 0, "", "")] do
        let sp : IO.Process.SpawnArgs := { cmd := binFile, args := #[toString k] }
        let child ← IO.Process.spawn { sp with stdin := .piped, stdout := .piped, stderr := .piped }
        let (hin, child) ← child.takeStdin
        hin.write (ByteArray.mk i.toArray)
        hin.flush
        let out ← IO.asTask child.stdout.readToEnd Task.Priority.dedicated
        let err ← child.stderr.readToEnd
        let rc ← child.wait
        let out ← IO.ofExcept out.get
        let want := so ++ toString v ++ "\n"
        if rc != 0 || out != want || err != se then
          throw (IO.userError s!"io: f({k}): lean={repr want} {repr se} {compilerName} {opt}={repr out} {repr err} rc {rc}")
  IO.println "io: putchar, puts, fputs, fputc, putc, getchar, getc, fgetc, fgets and fread give gcc's and clang's output, results and stdin positions, fread's partial element at the end stored and not counted; a stream not one of the three traps badStream; a null or too short string or destination traps nullArg or arrayArg in detection mode and its access's trap in defined mode, the output before the trap kept; fread's null pointer with nothing to read nullArg in detection mode only"

-- formatted output (C11 7.21.6): each defined case of
-- tests/locations/printf.c gives gcc's and clang's result, stdout and
-- stderr in both modes, the two not representable in both in defined mode
-- and fmtArg in detection mode; each undefined one traps on its line with
-- its output so far; %p, the 0 flag with - or a precision, and the order
-- notes in Lean only
private def runPrintf : IO Unit := do
  let src ← IO.FS.readFile "tests/locations/printf.c"
  let b (s : String) : List UInt8 := s.toUTF8.toList
  -- k, result, stdout, stderr
  let defs : List (Int × Int × String × String) := [
    (0, 55, "[42   |+42| 42|-0042|+7    | 0007|-007|   -0123|+0005]\n", ""),
    (1, 82, "[7     |000007|0007|010|  010|010     |ff|0xff|0x0000ff|0XFF      |0000FF|0X00FF]\n", ""),
    (2, 42, "[    1|2    |3    |004|5|   0ff|a  |9   ]\n", ""),
    (3, 56, "0 -1 -128 127 0 255 ff|0 -1 -32768 32767 0 65535 177777\n", ""),
    (4, 136, "0 -1 -2147483648 2147483647 0 4294967295 ffffffff|0 -1 -9223372036854775808 " ++
      "9223372036854775807 0 18446744073709551615 ffffffffffffffff\n", ""),
    (5, 243, "0 -1 -9223372036854775808 9223372036854775807 18446744073709551615 FFFFFFFFFFFFFFFF|" ++
      "0 18446744073709551615 -1 ffffffffffffffff|0 -1 -9223372036854775808 9223372036854775807|" ++
      "0 -1 -9223372036854775808 18446744073709551615 1777777777777777777777\n", ""),
    (6, 35, "[0|0|0||||0||     |44|44|4464|1|+]\n", ""),
    (7, 73, "[A|  b|c  |d|hello|he|hello|     hel|hello  ||%|(nil)|   (nil)|(nil)   ]\n", ""),
    (8, 11, "abc|ab|abc\n", ""), (9, 31, "o", "e9\n"), (10, -11, "", ""), (11, 6, "-12-xy\n", ""),
    (12, 635, "123\n\n", ""), (13, 8, "5 7 9 B\n", ""), (14, 2, "x\n", "e"),
    (15, 11, "4294967295\n", ""), (16, 12, "-1294967296\n", "")]
  for (k, v, so, se) in defs do
    for d in [false, true] do
      match ← runSrcIO src [.scalar (vi32 k)] [] d, d && (k == 15 || k == 16) with
      | (.trapped .fmtArg (some l), io), true =>
        if l.line != (if k == 15 then 78 else 79) || !io.out.isEmpty || !io.err.isEmpty then
          throw (IO.userError s!"printf: f({k}) detect: expected fmtArg on its line, got line {l.line} after {repr io.out}")
      | (.done (some (.int _ v')), io), false =>
        if v' != v || io.out != b so || io.err != b se then
          throw (IO.userError s!"printf: f({k}) detect={d}: expected {v} {repr so} {repr se}, got {v'} {repr io.out} {repr io.err}")
      | (r, _), _ => throw (IO.userError s!"printf: f({k}) detect={d}: expected {v}, got {repr r}")
  -- this allocator's address, as glibc's %#lx
  for d in [false, true] do
    match ← runSrcIO src [.scalar (vi32 17)] [] d with
    | (.done (some (.int _ v)), io) =>
      let s := String.fromUTF8! (ByteArray.mk io.out.toArray)
      match s.splitOn " " with
      | [p, q] =>
        if p != q || !p.startsWith "0x" || p.length < 3 || v != s.length then
          throw (IO.userError s!"printf: %p detect={d}: got {repr s} {v}")
      | _ => throw (IO.userError s!"printf: %p detect={d}: got {repr s}")
    | (r, _) => throw (IO.userError s!"printf: %p detect={d}: got {repr r}")
  -- k, trap in detection and in defined mode, line, stdout before it
  let undefs : List (Int × Trap × Trap × Nat × String) := [
    (18, .nullArg, .nullDeref, 83, "so far"), (19, .arrayArg, .oobDeref, 84, ""),
    (20, .arrayArg, .oobDeref, 85, "ok"), (21, .arrayArg, .oobDeref, 86, ""),
    (22, .badStream, .badStream, 87, "")]
  for (k, dt, dm, line, so) in undefs do
    for d in [false, true] do
      let t := if d then dt else dm
      match ← runSrcIO src [.scalar (vi32 k)] [] d with
      | (.trapped t' (some l), io) =>
        if t' != t || l.line != line || io.out != b so || !io.err.isEmpty then
          throw (IO.userError s!"printf: f({k}) detect={d}: expected {repr t} on line {line} after {repr so}, got {repr t'} on {l.line} after {repr io.out}")
      | (r, _) => throw (IO.userError s!"printf: f({k}) detect={d}: expected {repr t}, got {repr r}")
  -- a * width and a precision past the 16 MiB limit, and two widths at it
  -- and a precision at it on a negative value, the call's output past it:
  -- the memory outcome on its line, nothing written
  for (k, line) in [(23, 89), (24, 90), (25, 91), (26, 92)] do
    for d in [false, true] do
      match ← runSrcIO src [.scalar (vi32 k)] [] d with
      | (.outOfMemory (some l), io) =>
        if l.line != line || !io.out.isEmpty || !io.err.isEmpty then
          throw (IO.userError s!"printf: f({k}) detect={d}: expected outOfMemory on line {line}, got line {l.line} after {repr io.out} {repr io.err}")
      | (r, _) => throw (IO.userError s!"printf: f({k}) detect={d}: expected outOfMemory, got {repr r}")
  -- a length past INT_MAX (printfRes): -1 and errno EOVERFLOW, as glibc's;
  -- no run builds 2^31 bytes in a test's time
  IO.FS.writeFile "/tmp/lean_run_src.c" "#include <errno.h>\nint f(void) { return errno; }\n"
  let fe ← IO.Process.output { cmd := "python3", args := #["frontend/c_to_json.py", "/tmp/lean_run_src.c"] }
  let prog : CProgram ← ofExcept (do (Lean.fromJson? (← Lean.Json.parse fe.stdout) : Except String CProgram))
  let vp ← IO.ofExcept (fullPipeline prog |>.mapError (fun e => s!"printf: errno: {repr e}"))
  let c ← IO.ofExcept (initConfig vp "f" [] |>.mapError (fun e => s!"printf: errno: {repr e}"))
  let some (_, eb) := c.statics["errno"]? | throw (IO.userError "printf: errno: no errno static")
  let ld (m : Mem) := (loadBytes m (objPtr c.mem eb) 4).toOption
  match printfRes c.mem c.statics 2147483647 with
  | .ok (m, .int _ 2147483647) =>
    if ld m != ld c.mem then throw (IO.userError "printf: INT_MAX: errno changed")
  | r => throw (IO.userError s!"printf: INT_MAX: expected 2147483647, got {repr (r.map (·.2))}")
  match printfRes c.mem c.statics 2147483648 with
  | .ok (m, .int _ (-1)) =>
    if ld m != some [.byte 75, .byte 0, .byte 0, .byte 0] then
      throw (IO.userError s!"printf: past INT_MAX: expected errno 75, got {repr (ld m)}")
  | r => throw (IO.userError s!"printf: past INT_MAX: expected -1, got {repr (r.map (·.2))}")
  -- the 0 flag with - or a precision, which -Wformat rejects, a negative *
  -- precision with it, # with a precision, and fprintf(stdin, ""): glibc's
  -- bytes, probed
  let probe := "#include <stdio.h>\nint f(int k) {\n" ++
    "  int r = printf(\"[%-08d|%08.3x|%05.*d|%0-5d|%#.3o|%#.0o|%#5.0x|%+5d|% -5d]\\n\", " ++
    "5, 255u, -1, 8, 3, 8u, 0u, 0u, 3, k);\n  return r + fprintf(stdin, \"\") + fprintf(stdin, \"ab\"); }"
  for d in [false, true] do
    match ← runSrcIO probe [.scalar (vi32 3)] [] d with
    | (.done (some (.int _ 54)), io) =>
      if io.out != b "[5       |     0ff|00008|3    |010|0|     |   +3| 3   ]\n" then
        throw (IO.userError s!"printf: probe detect={d}: got {repr io.out}")
    | (r, _) => throw (IO.userError s!"printf: probe detect={d}: got {repr r}")
  -- order notes (6.5.2.2p10): two printf calls, gcc "ba" and clang "ab";
  -- sprintf's store beside a read of its buffer, and a %s read beside a
  -- store to its string
  let hdr := "#include <stdio.h>\n#include <stdlib.h>\n"
  let two := "static int two(int a, int b) { return a - b; }\n"
  let buf := "static char buf[4] = \"ab\";\nstatic int wr(void) { buf[0] = 'x'; return 0; }\n"
  for (name, src, want) in [
      ("printf", hdr ++ two ++ "int main(void) { return two(printf(\"a\"), printf(\"b\")); }",
        [(4, ["printf", "printf"])]),
      ("sprintf", hdr ++ two ++ buf ++ "int main(void) { return two(sprintf(buf, \"x\"), buf[0]); }",
        [(6, ["sprintf"])]),
      ("snprintf", hdr ++ two ++ buf ++ "int main(void) { return two(snprintf(buf, 1, \"x\"), buf[0]); }",
        [(6, ["snprintf"])]),
      ("%s", hdr ++ two ++ buf ++ "int main(void) { char t[4]; return two(sprintf(t, \"%s\", buf), wr()); }",
        [(6, ["sprintf", "wr"])]),
      ("streams", hdr ++ two ++ "int main(void) { return two(printf(\"a\"), fprintf(stderr, \"b\")); }", [])] do
    for d in [false, true] do
      let (_, o) ← runMainSrc src [] [] d
      let got := o.notes.map fun (l, cs) => ((l.map (·.line)).getD 0, cs)
      if got != want then throw (IO.userError s!"printf: {name} detect={d}: expected notes {want}, got {got}")
  -- against gcc and clang, each defined case's result printed after its
  -- own output; %p and the undefined cases compiled, not run
  let cSrc := "#include <stdlib.h>\n" ++ src ++
    "int main(int argc, char **argv) {\n" ++
    "    (void)argc;\n" ++
    "    printf(\"%d\\n\", f(atoi(argv[1])));\n" ++
    "    return 0;\n" ++
    "}\n"
  let tmpDir := "/tmp/lean_printf"
  let _ ← IO.Process.output { cmd := "mkdir", args := #["-p", tmpDir] }
  IO.FS.writeFile s!"{tmpDir}/t.c" cSrc
  -- an extra argument, a null %s, a short destination, a size past it
  let fmt := #["-Wno-format-extra-args", "-Wno-format-overflow", "-Wno-format-truncation"]
  for (compilerPath, compilerName, off) in [("/usr/bin/gcc", "gcc", #["-Wno-nonnull",
      "-Wno-maybe-uninitialized", "-Wno-stringop-overflow", "-Wno-attribute-warning"] ++ fmt),
      ("/usr/bin/clang", "clang", #["-Wno-nonnull", "-Wno-fortify-source"] ++ fmt)] do
    if !(← System.FilePath.pathExists compilerPath) then
      throw (IO.userError s!"printf: compiler not found: {compilerPath}")
    for opt in ["-O0", "-O2"] do
      let binFile := s!"{tmpDir}/t_{compilerName}{opt}"
      let cc ← IO.Process.output { cmd := compilerPath, args :=
        #["-std=c11", "-Wall", "-Wextra", "-Werror"] ++ off ++ #[opt, "-o", binFile, s!"{tmpDir}/t.c"] }
      if cc.exitCode != 0 then
        throw (IO.userError s!"printf: {compilerName} {opt} compile failed:\n{cc.stderr}")
      for (k, v, so, se) in defs do
        let sp : IO.Process.SpawnArgs := { cmd := binFile, args := #[toString k] }
        let child ← IO.Process.spawn { sp with stdin := .piped, stdout := .piped, stderr := .piped }
        let (hin, child) ← child.takeStdin
        hin.flush
        let out ← IO.asTask child.stdout.readToEnd Task.Priority.dedicated
        let err ← child.stderr.readToEnd
        let rc ← child.wait
        let out ← IO.ofExcept out.get
        let want := so ++ toString v ++ "\n"
        if rc != 0 || out != want || err != se then
          throw (IO.userError s!"printf: f({k}): lean={repr want} {repr se} {compilerName} {opt}={repr out} {repr err} rc {rc}")
  IO.println ("printf: printf, fprintf, sprintf and snprintf give glibc's bytes and results for every flag, " ++
    "width, precision and length on the edge values, as gcc and clang print them; a value for a " ++
    "conversion's counterpart not representable in both traps fmtArg in detection mode; a null or too " ++
    "short string or destination traps nullArg or arrayArg in detection mode and its access's trap in " ++
    "defined mode, the output before it kept; a width or precision past 16 MiB, or a call's output past it, ends at the " ++
    "memory limit, nothing written; a result past INT_MAX is -1 with errno EOVERFLOW")

-- printf's floating conversions (tests/locations/fltprintf.c): m's every
-- conversion under every flag set on the named values at each width and
-- precision, g's on generated bit patterns, and f's cases give gcc's and
-- clang's output and result at -O0 and -O2 in both modes; f's cases past
-- the 16 MiB limit end there on their lines, nothing written
private def runFltPrintf : IO Unit := do
  let t0 ← IO.monoMsNow
  let path := "tests/locations/fltprintf.c"
  let src ← IO.FS.readFile path
  let fe ← IO.Process.output { cmd := "python3", args := #["frontend/c_to_json.py", path] }
  if fe.exitCode != 0 then throw (IO.userError s!"float printf: {fe.stderr}")
  let prog : CProgram ← ofExcept (do (Lean.fromJson? (← Lean.Json.parse fe.stdout) : Except String CProgram))
  let vp ← ofExcept (fullPipeline prog |>.mapError (fun e => s!"float printf: {repr e}"))
  let str (bs : List UInt8) : String := String.ofList (bs.map (Char.ofNat ·.toNat))
  -- one call in both modes, the same in each: its result, stdout, stderr
  let run (fn : String) (args : List Arg) (key : String) : IO (Int × String × String) := do
    let mut outs : List (Int × String × String) := []
    for d in [false, true] do
      let c ← ofExcept (initConfig vp fn args d |>.mapError (fun e => s!"float printf: {key}: {repr e}"))
      match runObs c {} 10000 with
      | (_, .done (some (.int _ v)), o) => outs := outs ++ [(v, str o.io.out, str o.io.err)]
      | (_, r, _) => throw (IO.userError s!"float printf: {key} detect={d}: got {repr r}")
    match outs with
    | [a, b] =>
      if a != b then throw (IO.userError s!"float printf: {key}: {repr a}, in detection mode {repr b}")
      return a
    | _ => throw (IO.userError s!"float printf: {key}: no result")
  let named : List Nat := [
    -- both zeros, the least and greatest subnormals, the least normal and
    -- the largest finite, the infinities, NaNs of both signs
    0, 0x8000000000000000, 1, 0xfffffffffffff, 0x10000000000000, 0x7fefffffffffffff,
    0x7ff0000000000000, 0xfff0000000000000, 0x7ff8000000000000, 0xfff8000000000001,
    -- 0.5, 1.5, 2.5, 0.1, 9.995, 999999.5, 1e100
    0x3fe0000000000000, 0x3ff8000000000000, 0x4004000000000000, 0x3fb999999999999a, 0x4023fd70a3d70a3d,
    0x412e847f00000000, 0x54b249ad2594c37d,
    -- a carry at g's bounds: 999.5 to 1e+03, 9.9999996 to 10, 0.000099999996
    -- to 0.0001
    0x408f3c0000000000, 0x4023fffff29406b3, 0x3f1a36e2d984a9ab,
    -- 0x1.fffffffffffffp+0, 0x1.08p+0, 0x1.18p+0
    0x3fffffffffffffff, 0x3ff0800000000000, 0x3ff1800000000000]
  -- from a fixed seed, in turn any bits, an exponent near 0, and few
  -- fraction bits, so ties
  let mut s : UInt64 := 0x7072696e7466
  let mut gen : List Nat := []
  for i in List.range 300 do
    let a := lcgStep s
    s := lcgStep a
    let b := (a >>> 32).toNat * 2 ^ 32 + (s >>> 32).toNat
    let ex := 1023 - 20 + b / 2 ^ 52 % 45
    let sg := b / 2 ^ 63 * 2 ^ 63
    gen := (match i % 3 with
      | 0 => b
      | 1 => sg + ex * 2 ^ 52 + b % 2 ^ 52
      | _ => sg + ex * 2 ^ 52 + b % 2 ^ 12 * 2 ^ 40) :: gen
  let precs : List Int := [-1, 0, 1, 3, 13, 17, 40]
  -- the function, its bits, width and precision
  let rows : List (String × Nat × Int × Int) :=
    (named.flatMap fun b => [0, 1, 20].flatMap fun w => precs.map fun p => ("m", b, w, p)) ++
    gen.flatMap fun b => precs.map fun p => ("g", b, 20, p)
  let key : String × Nat × Int × Int → String := fun (fn, b, w, p) =>
    s!"{fn}(0x{String.ofList (Nat.toDigits 16 b)}, {w}, {p})"
  let mut got : Array String := #[]
  for r in rows do
    let (fn, b, w, p) := r
    let (v, o, _) ← run fn [.scalar (vullong b), .scalar (vi32 w), .scalar (vi32 p)] (key r)
    got := got.push s!"{o}{v}\n"
  -- f's cases; those whose output the standard or glibc's form gives by
  -- hand: result, stdout, stderr
  let hand : List (Int × Int × String × String) := [
    (5, 75, "[-9.995000           |-9.995      |-9.995000e+00|-0x1.40p+3              ]\n", ""),
    (6, 49, "0.100000 0.100000001 0x1.99999ap-4 -1.000000e-01\n", ""),
    (7, 118, "[      -9.995|-9.995e+00  |-0000009.995|-10|-10.|-9.995| 1.000000e-01|+0.1        |" ++
      "-0x1.3fd70a3d70a3dp+3|-0X1.3FDP+3]\n", ""),
    (8, 50, "[       inf|INF       |+inf|-NAN|-nan|      -NAN]\n", ""),
    (9, 21, "7 -10.0 ab 0.5% c ff\n", ""), (10, 10, "-9.995e+00\n", ""), (11, 31813, "1797693\n\n", ""),
    (12, 1303, "0.5", "-9.99 0X1P+0\n")]
  let mut singles : List (Int × Int × String × String) := []
  for k in (List.range 13).map Int.ofNat do
    let r ← run "f" [.scalar (vi32 k)] s!"f({k})"
    if let some w := hand.lookup k then
      if r != w then throw (IO.userError s!"float printf: f({k}): expected {repr w}, got {repr r}")
    singles := singles ++ [(k, r)]
  -- past the limit, on the line
  for (k, line) in [(20, 87), (21, 88), (22, 89), (23, 90), (24, 92)] do
    for d in [false, true] do
      let c ← ofExcept (initConfig vp "f" [.scalar (vi32 k)] d |>.mapError (fun e => s!"float printf: f({k}): {repr e}"))
      match runObs c {} 10000 with
      | (_, .outOfMemory (some l), o) =>
        if l.line != line || !o.io.out.isEmpty || !o.io.err.isEmpty then
          throw (IO.userError s!"float printf: f({k}) detect={d}: expected outOfMemory on line {line}, got line {l.line} after {repr (str o.io.out)}")
      | (_, r, _) => throw (IO.userError s!"float printf: f({k}) detect={d}: expected outOfMemory, got {repr r}")
  let t1 ← IO.monoMsNow
  -- against gcc and clang: every row without an argument, f's case with one
  let tmpDir := "/tmp/lean_fltprintf"
  IO.FS.createDirAll tmpDir
  IO.FS.writeFile s!"{tmpDir}/t.c" ("#include <stdlib.h>\n" ++ src ++
    "static const struct { int all; unsigned long long u; int w, p; } rows[] = {\n" ++
    String.join (rows.map fun (fn, b, w, p) =>
      s!"    \{{if fn == "m" then 1 else 0}, 0x{String.ofList (Nat.toDigits 16 b)}ull, {w}, {p}},\n") ++ "};\n" ++
    "int main(int argc, char **argv) {\n" ++
    "    if (argc > 1) {\n        printf(\"%d\\n\", f(atoi(argv[1])));\n        return 0;\n    }\n" ++
    "    for (unsigned i = 0; i < sizeof rows / sizeof *rows; i++)\n" ++
    "        printf(\"%d\\n\", (rows[i].all ? m : g)(rows[i].u, rows[i].w, rows[i].p));\n" ++
    "    return 0;\n}\n")
  let mut divs := 0
  for (cc, name) in [("/usr/bin/gcc", "gcc"), ("/usr/bin/clang", "clang")] do
    if !(← System.FilePath.pathExists cc) then
      throw (IO.userError s!"float printf: compiler not found: {cc}")
    for opt in ["-O0", "-O2"] do
      let bin := s!"{tmpDir}/t_{name}{opt}"
      -- the 0 flag with - and space with +, an extra argument, a cut output
      let r ← IO.Process.output { cmd := cc, args := #["-std=c11", "-Wall", "-Wextra", "-Werror", "-Wno-format",
        "-Wno-format-extra-args", "-Wno-format-truncation", opt, "-o", bin, s!"{tmpDir}/t.c"] }
      if r.exitCode != 0 then
        throw (IO.userError s!"float printf: {name} {opt} compile failed:\n{r.stderr}")
      let out ← IO.Process.output { cmd := bin, args := #[] }
      if out.exitCode != 0 then throw (IO.userError s!"float printf: {name} {opt}: exit {out.exitCode}")
      if out.stdout != String.join got.toList then
        -- the first differing row, its lines 33 for m, 3 for g
        let mut ls := out.stdout.splitOn "\n"
        for (r, g) in rows.zip got.toList do
          let n := if r.1 == "m" then 33 else 3
          for (a, b) in (g.splitOn "\n").zip (ls.take n) do
            if a != b then
              divs := divs + 1
              if divs ≤ 20 then IO.eprintln s!"float printf: {key r}: lean={repr a} {name} {opt}={repr b}"
          ls := ls.drop n
        if divs == 0 then throw (IO.userError s!"float printf: {name} {opt}: {ls.length} lines past the rows")
      for (k, v, so, se) in singles do
        let out ← IO.Process.output { cmd := bin, args := #[toString k] }
        if out.exitCode != 0 || out.stdout != s!"{so}{v}\n" || out.stderr != se then
          divs := divs + 1
          IO.eprintln s!"float printf: f({k}): lean={repr so} {repr se} {v} {name} {opt}={repr out.stdout} {repr out.stderr}"
  if divs != 0 then throw (IO.userError s!"float printf: {divs} divergences")
  -- the elaborated program's render, with the driver's flags
  IO.FS.writeFile s!"{tmpDir}/render.c" (render vp.prog)
  let rc ← IO.Process.output { cmd := "gcc", args := #["-std=c11", "-Wall", "-Wextra", "-Werror",
    "-Wno-unused-variable", "-Wno-format", "-Wno-format-extra-args", "-Wno-format-truncation", "-c",
    s!"{tmpDir}/render.c", "-o", s!"{tmpDir}/render.o"] }
  if rc.exitCode != 0 then throw (IO.userError s!"float printf: rendered program does not compile: {rc.stderr}")
  -- an indeterminate double, an array's element
  match ← runSrc "#include <stdio.h>\nint f(void) { double a[1]; return printf(\"%f\", a[0]); }" [] with
  | .trapped .indetUse _ => pure ()
  | r => throw (IO.userError s!"float printf: indeterminate: expected indetUse, got {repr r}")
  let n := (rows.map fun r => if r.1 == "m" then 256 else 16).foldl (· + ·) 0
  IO.println s!"float printf: {n} conversions over {named.length + gen.length} values, each in both modes and four builds, {t1 - t0} ms in lean, {(← IO.monoMsNow) - t1} ms natively"
  IO.println "float printf: %f, %e, %g, %a and their capitals print the exact value rounded once to the precision, ties to even, under every flag, width and precision as gcc's and clang's builds print it, infinities and NaNs with their signs among them; a precision past 16 MiB ends at the memory limit"

-- formatted input (C11 7.21.6.2): each defined case of
-- tests/locations/scanf.c, fed its stdin, gives gcc's and clang's result
-- and stdout in both modes, the four out of range and the three into an
-- object of the conversion's other signedness in defined mode and
-- scanRange in detection mode, an int store into a long aliasViolation
-- there; each undefined one traps on its line; gcc's
-- ASan build reports each store past an array and no defined case; the
-- order notes in Lean only
private def runScanf : IO Unit := do
  let src ← IO.FS.readFile "tests/locations/scanf.c"
  let b (s : String) : List UInt8 := s.toUTF8.toList
  -- k, stdin, result, stdout
  let defs : List (Int × String × Int × String) := [
    (0, "12 -34 56 17 ff FF 12345", 701841, ""), (1, "12345671777FFz", 614821, ""),
    (2, "abc  xyzw123% r", 6114, "[a|bczzw z|xyz|123]"), (3, "abcdefg hi", 3032, "[abc|de|fg]"),
    (4, "", 11, "-5 255 -300 65535 -9000000000 9223372036854775807 18446744073709551615 " ++
      "4000000000 -7 -123456789012 511\n"),
    (5, "", 632415, ""), (6, "key = 12 , 34;\n", 21244, ""), (7, "-x", 120, ""), (8, "12x", 112120, ""),
    (9, "0xg", 103, ""), (10, "42 rest of line\nnext", 11421, " rest of line\n"), (11, "", -11111, ""),
    (12, "7 y", 101010128, ""), (13, "ab", -1, "[abzzzzz]"), (14, "", 4, "[hello|wor]ld|-a-d|!]"),
    (15, "", 3060, ""), (16, "9", -108991, ""), (17, "", 14000, ""),
    (18, "", 11, ""), (19, "", 11, ""), (20, "", 1044, ""), (21, "", 11, ""), (28, "", 11, ""),
    (29, "", 11, ""), (30, "", 1007, ""), (31, "", 35120, ""), (32, "", 107, "")]
  -- detection mode's trap and line
  let dt (k : Int) : Option (Trap × Nat) :=
    if k == 28 then some (.aliasViolation, 142)
    else if k == 17 then some (.scanRange, 126)
    else if k == 29 || k == 30 then some (.scanRange, (k + 115).toNat)
    else if k ≥ 18 && k ≤ 21 then some (.scanRange, (k + 112).toNat) else none
  for (k, i, v, so) in defs do
    for d in [false, true] do
      match ← runSrcIO src [.scalar (vi32 k)] (b i) d, if d then dt k else none with
      | (.trapped t (some l), io), some (t', line) =>
        if t != t' || l.line != line || !io.out.isEmpty || !io.err.isEmpty then
          throw (IO.userError s!"scanf: f({k}) detect: expected {repr t'} on line {line}, got {repr t} on {l.line} after {repr io.out}")
      | (.done (some (.int _ v')), io), none =>
        if v' != v || io.out != b so || !io.err.isEmpty then
          throw (IO.userError s!"scanf: f({k}) detect={d}: expected {v} {repr so}, got {v'} {repr io.out} {repr io.err}")
      | (r, _), _ => throw (IO.userError s!"scanf: f({k}) detect={d}: expected {v}, got {repr r}")
  -- k, stdin, trap in defined and in detection mode, line
  let undefs : List (Int × String × Trap × Trap × Nat) := [
    (22, "abcdefgh", .oobDeref, .arrayArg, 135), (23, "xyz", .oobDeref, .arrayArg, 136),
    (24, "abcdef", .oobDeref, .arrayArg, 137), (25, "5", .nullDeref, .nullArg, 138),
    (26, "", .oobDeref, .arrayArg, 139), (27, "", .badStream, .badStream, 140)]
  for (k, i, dm, dt, line) in undefs do
    for d in [false, true] do
      let t := if d then dt else dm
      match ← runSrcIO src [.scalar (vi32 k)] (b i) d with
      | (.trapped t' (some l), io) =>
        if t' != t || l.line != line || !io.out.isEmpty || !io.err.isEmpty then
          throw (IO.userError s!"scanf: f({k}) detect={d}: expected {repr t} on line {line}, got {repr t'} on {l.line}")
      | (r, _) => throw (IO.userError s!"scanf: f({k}) detect={d}: expected {repr t}, got {repr r}")
  -- order notes (6.5.2.2p10): two scanf calls on stdin's one position, an
  -- sscanf's store beside a read of its object, and none across streams
  let hdr := "#include <stdio.h>\n#include <stdlib.h>\n"
  let two := "static int two(int a, int b) { return a - b; }\n"
  for (name, src, want) in [
      ("scanf", hdr ++ two ++ "int main(void) { int a, c; return two(scanf(\"%d\", &a), scanf(\"%d\", &c)); }",
        [(4, ["scanf", "scanf"])]),
      ("sscanf", hdr ++ two ++ "static int x;\nint main(void) { return two(sscanf(\"5\", \"%d\", &x), x); }",
        [(5, ["sscanf"])]),
      ("streams", hdr ++ two ++ "int main(void) { int a; return two(scanf(\"%d\", &a), printf(\"b\")); }", [])] do
    for d in [false, true] do
      let (_, o) ← runMainSrc src [] [] d
      let got := o.notes.map fun (l, cs) => ((l.map (·.line)).getD 0, cs)
      if got != want then throw (IO.userError s!"scanf: {name} detect={d}: expected notes {want}, got {got}")
  -- against gcc and clang, each defined case fed its stdin, its result
  -- printed after its own output, glibc's stores out of range included;
  -- the undefined cases compiled, not run
  let cSrc := "#include <stdlib.h>\n" ++ src ++
    "int main(int argc, char **argv) {\n" ++
    "    (void)argc;\n" ++
    "    printf(\"%d\\n\", f(atoi(argv[1])));\n" ++
    "    return 0;\n" ++
    "}\n"
  let tmpDir := "/tmp/lean_scanf"
  let _ ← IO.Process.output { cmd := "mkdir", args := #["-p", tmpDir] }
  IO.FS.writeFile s!"{tmpDir}/t.c" cSrc
  let run (bin : String) (k : Int) (i : String) (env : Array (String × Option String) := #[]) :
      IO (UInt32 × String × String) := do
    let sp : IO.Process.SpawnArgs := { cmd := bin, args := #[toString k], env }
    let child ← IO.Process.spawn { sp with stdin := .piped, stdout := .piped, stderr := .piped }
    let (hin, child) ← child.takeStdin
    hin.write i.toUTF8
    hin.flush
    let out ← IO.asTask child.stdout.readToEnd Task.Priority.dedicated
    let err ← child.stderr.readToEnd
    let rc ← child.wait
    return (rc, ← IO.ofExcept out.get, err)
  let off := #["-Wno-nonnull", "-Wno-maybe-uninitialized", "-Wno-stringop-overflow", "-Wno-attribute-warning"]
  for (compilerPath, compilerName, off) in [("/usr/bin/gcc", "gcc", off),
      ("/usr/bin/clang", "clang", #["-Wno-nonnull", "-Wno-fortify-source"])] do
    if !(← System.FilePath.pathExists compilerPath) then
      throw (IO.userError s!"scanf: compiler not found: {compilerPath}")
    for opt in ["-O0", "-O2"] do
      let binFile := s!"{tmpDir}/t_{compilerName}{opt}"
      let cc ← IO.Process.output { cmd := compilerPath, args :=
        #["-std=c11", "-Wall", "-Wextra", "-Werror"] ++ off ++ #[opt, "-o", binFile, s!"{tmpDir}/t.c"] }
      if cc.exitCode != 0 then
        throw (IO.userError s!"scanf: {compilerName} {opt} compile failed:\n{cc.stderr}")
      for (k, i, v, so) in defs do
        let (rc, out, err) ← run binFile k i
        let want := so ++ toString v ++ "\n"
        if rc != 0 || out != want || err != "" then
          throw (IO.userError s!"scanf: f({k}): lean={repr want} {compilerName} {opt}={repr out} {repr err} rc {rc}")
  -- the oracle's gcc+ubsan+asan build (VERSIONS.md): ASan's scanf
  -- interceptor reports each store past an array, and no defined case;
  -- not f(26)'s unterminated string, which glibc reads with its own strlen
  let asan := s!"{tmpDir}/t_asan"
  let cc ← IO.Process.output { cmd := "/usr/bin/gcc", args :=
    #["-std=c11", "-Wall", "-Wextra", "-Werror"] ++ off ++ #["-O0",
      "-fsanitize=undefined,address,pointer-compare,pointer-subtract", "-fno-sanitize-recover=all",
      "-g", "-o", asan, s!"{tmpDir}/t.c"] }
  if cc.exitCode != 0 then throw (IO.userError s!"scanf: gcc asan compile failed:\n{cc.stderr}")
  let env := #[("ASAN_OPTIONS", some "detect_invalid_pointer_pairs=2"),
    ("UBSAN_OPTIONS", some "report_error_type=1:print_summary=1")]
  for (k, i, _, _) in defs.filter (fun d => d.1 < 18 || d.1 > 30) do
    let (_, _, err) ← run asan k i env
    if (err.splitOn "SUMMARY").length > 1 then
      throw (IO.userError s!"scanf: f({k}) asan: expected no report, got {repr err}")
  for (k, i, t, _) in undefs.filter fun u => u.2.2.1 == .oobDeref && u.1 != 26 do
    let (_, _, err) ← run asan k i env
    if (err.splitOn "SUMMARY: AddressSanitizer").length < 2 then
      throw (IO.userError s!"scanf: f({k}) asan: expected a report for {repr t}, got {repr err}")
  -- g's cases, errno 5 before: gcc's and clang's output and result in
  -- defined mode, glibc's erange past 64 bits; scanRange on its line in
  -- detection mode to 11, the same output from 12
  let fe ← IO.Process.output { cmd := "python3", args := #["frontend/c_to_json.py", "tests/locations/scanf.c"] }
  if fe.exitCode != 0 then throw (IO.userError s!"scanf: g: {fe.stderr}")
  let prog : CProgram ← ofExcept (do (Lean.fromJson? (← Lean.Json.parse fe.stdout) : Except String CProgram))
  let vp ← ofExcept (fullPipeline prog |>.mapError (fun e => s!"scanf: g: {repr e}"))
  let ls := src.splitOn "\n"
  let g0 := ls.findIdx (· == "int g(int k) {")
  let gl (k : Int) : Nat := g0 + 1 + ((ls.drop g0).findIdx fun l => (l.splitOn s!"(k == {k}) ").length > 1)
  let mut gs : List String := []
  for k in List.range 15 do
    for d in [false, true] do
      let c ← ofExcept (initConfig vp "g" [.scalar (vi32 k)] d [] |>.mapError (fun e => s!"scanf: g({k}): {repr e}"))
      match runObs c {} 10000, d && k < 12 with
      | (_, .done (some (.int _ v)), o), false =>
        let s := String.ofList (o.io.out.map (Char.ofNat ·.toNat)) ++ s!"{v}\n"
        if d && gs.head? != some s then throw (IO.userError s!"scanf: g({k}): {repr gs.head?}, in detection mode {repr s}")
        if !d then gs := s :: gs
      | (_, .trapped .scanRange (some l), _), true =>
        if l.line != gl k then throw (IO.userError s!"scanf: g({k}): expected line {gl k}, got {l.line}")
      | (_, r, _), _ => throw (IO.userError s!"scanf: g({k}) detect={d}: got {repr r}")
  gs := gs.reverse
  if gs.head? != some "9223372036854775807 0 0 0 134\n" then
    throw (IO.userError s!"scanf: g(0): expected LONG_MAX and errno 34, got {repr gs.head?}")
  IO.FS.writeFile s!"{tmpDir}/g.c" ("#include <stdlib.h>\n" ++ src ++
    "int main(int argc, char **argv) {\n    (void)argc;\n    printf(\"%d\\n\", g(atoi(argv[1])));\n    return 0;\n}\n")
  for (cc, name, off) in [("/usr/bin/gcc", "gcc", off), ("/usr/bin/clang", "clang", #["-Wno-nonnull", "-Wno-fortify-source"])] do
    for opt in ["-O0", "-O2"] do
      let bin := s!"{tmpDir}/g_{name}{opt}"
      let r ← IO.Process.output { cmd := cc, args :=
        #["-std=c11", "-Wall", "-Wextra", "-Werror"] ++ off ++ #[opt, "-o", bin, s!"{tmpDir}/g.c"] }
      if r.exitCode != 0 then throw (IO.userError s!"scanf: g: {name} {opt} compile failed:\n{r.stderr}")
      for (k, w) in (List.range 15).zip gs do
        let (rc, out, err) ← run bin k ""
        if rc != 0 || out != w || err != "" then
          throw (IO.userError s!"scanf: g({k}): lean={repr w} {name} {opt}={repr out} {repr err} rc {rc}")
  IO.println ("scanf: scanf, fscanf and sscanf give glibc's assignments, results and stdin positions for " ++
    "every conversion, width and length, as gcc and clang read them; a value the object cannot represent " ++
    "or an object of the conversion's other signedness traps scanRange in detection mode and stores " ++
    "glibc's value in defined mode, an int store into a long " ++
    "aliasViolation in detection mode; a null or past-the-array store traps nullArg or arrayArg in " ++
    "detection mode and its access's trap in defined mode")

-- scanf's floating conversions (tests/locations/fltscanf.c): c's every
-- letter, by the three functions into a float and a double, on a few
-- inputs, and %f and %lf under no width and 1 to 8 on each named one, with
-- one width on each generated one, and a directive after an item, give gcc's and clang's result, stored
-- bits, errno and bytes left at -O0 and -O2 in both modes, and so do f's
-- defined cases; f's undefined cases trap on their lines; order notes in
-- Lean only
private def runFltScanf : IO Unit := do
  let t0 ← IO.monoMsNow
  let path := "tests/locations/fltscanf.c"
  let src ← IO.FS.readFile path
  let fe ← IO.Process.output { cmd := "python3", args := #["frontend/c_to_json.py", path] }
  if fe.exitCode != 0 then throw (IO.userError s!"float scanf: {fe.stderr}")
  let prog : CProgram ← ofExcept (do (Lean.fromJson? (← Lean.Json.parse fe.stdout) : Except String CProgram))
  let vp ← ofExcept (fullPipeline prog |>.mapError (fun e => s!"float scanf: {repr e}"))
  let one := "1.00000005960464477550"
  let named : List String := [
    -- the end, and white space
    "", "  ", " \t\n\x0b\x0c\r7.5 8", "\n-1\n",
    -- an item that is no whole constant
    "1ex", "1e+x", "1e", "1e-", "1e--", "100ergs", "0xg", "0x", "0xx", "-0x", "0x.", "0x.p1", "0x1px", "0x1p+", "0x1.8p-x",
    "0ex", "+-1", ".x", "-x", "-", "+", ".", "-.", "..1", ".e5", "x", "e5", "--1", ",1",
    -- where a whole one ends
    "1.5.2", "1..2", "1e5.2", "1e5e5", "1E+5x", "0x1p3p", "0x1e+1", "0X1P3", "0x.8", "0x1.", "0x1g", "0b1", "0e5", "1.x",
    "5.", ".5", "-.5e1", "1p3", "1.0L", "1.5f", "1,5", "1_0", "00012", "-0", "1\x802",
    -- inf and infinity
    "inf", "-inf", "+INF", "infx", "infinity", "iNfInItYx", "infi", "infin", "infix5", "infinitx5", "i", "ix5", "in", "in5",
    "in f", "-i", "-ix5",
    -- nan and nan(chars)
    "nan", "-nan", "NaNx", "nana", "nan)", "nan (", "nx5", "nax5", "n", "na", "-nx5", "nan(", "nan(12", "nan(12)", "nan(12)x",
    "-nan(0x12)", "nan()", "nan(_)1", "nan(a-b)5", "nan( 1)", "nan(1.5)", "nan((1)", "nan(1\x80)",
    -- values, rounded once, and errno
    "123.456", "0x1p3", "1e999", "-1e999", "1e-999", "-1e-999", "1e39", "3.4028235e38", "3.4028236e38", "1e-45", "7e-46",
    "0x1p-149", "0x1p-150", "0x1p-1074", "0x1p-1075", "4.9406564584124654e-324", one, "1.000000059604644775390625",
    "9007199254740993", "0.1", "0x1.fffffffffffff7p-1023", "0x1.fffffffffffff8p-1023", "1e99999999999999999999",
    "0e99999999999999999999"]
  -- pieces of constants joined, from a fixed seed
  let ps : Array String := #["0x", "0X", "0", "1", "9", "12", ".", ".", "e", "E", "p", "P", "+", "-", "a", "F", "x", "i", "n",
    "in", "na", "inf", "INF", "inity", "infinity", "nan", "nan(", "nan(1", "(", ")", "_", " ", ","]
  let mut s : UInt64 := 0x7363616e66
  let mut gen : List String := []
  for i in List.range 500 do
    let mut t := ""
    for _ in List.range (2 + i % 5) do
      s := lcgStep s
      t := t ++ ps[(s >>> 33).toNat % ps.size]!
    gen := t :: gen
  let rows : List (Nat × String) :=
    (List.range 48).flatMap (fun op => ["-1.5e1x", "0x1.8p1", "1ex", "nan(7)", "-infinity", "1e999", "1e-60", ""].map (op, ·)) ++
    (0 :: 1 :: (List.range 8).flatMap fun w => [101 + w, 111 + w]).flatMap (fun op => named.map (op, ·)) ++
    gen.flatMap (fun t => [(0, t), (1, t), (112 + t.length % 7, t)]) ++
    -- a directive after an item, errno 5 before: each on each of these, and
    -- those with no %d on the generated ones
    (List.range 32).flatMap (fun k => ["1e999", "1e999 ", "1e999x", "1e999 x", "1e999%", "1e999 1", "1e999 1e999", "1e-999",
      "1.5", "1.5 ", "", "  ", "x", "7", "7 ", "7 8", "12345", "inf", "infinity", "nan(1)", "nan"].map (200 + k, ·)) ++
    gen.flatMap fun t => [(200 + (t.hash % 24).toNat, t), (200 + (t.hash / 24 % 24).toNat, t)]
  let key : Nat × String → String := fun (op, t) => s!"op {op} {repr t}"
  -- a string's bytes, each character below 256 one
  let bytes (t : String) : List UInt8 := t.toList.map (·.toNat.toUInt8)
  let str (bs : List UInt8) : String := String.ofList (bs.map (Char.ofNat ·.toNat))
  let mut got : Array String := #[]
  for (op, t) in rows do
    let args : List Arg := [.scalar (vi32 op),
      .array ((bytes t ++ [0]).map fun x : UInt8 => mkVal mkCharType x.toNat).toArray]
    let mut outs : List String := []
    for d in [false, true] do
      let c ← ofExcept (initConfig vp "c" args d (bytes t) |>.mapError (fun e => s!"float scanf: {key (op, t)}: {repr e}"))
      match runObs c {} 10000 with
      | (_, .done (some _), o) => outs := outs ++ [str o.io.out]
      | (_, r, _) => throw (IO.userError s!"float scanf: {key (op, t)} detect={d}: got {repr r}")
    match outs with
    | [a, b] =>
      if a != b then throw (IO.userError s!"float scanf: {key (op, t)}: {a}, in detection mode {b}")
      got := got.push a
    | _ => pure ()
  -- rows the standard, or glibc's rule, gives by hand: the result, the
  -- double's bits, errno, the bytes left
  let m1 := "bff0000000000000"
  let all := Std.HashMap.ofList (rows.zip got.toList)
  let hand : List (Nat × String × Int × String × Nat × String) := [
    (1, "", -1, m1, 0, ""), (1, "  ", -1, m1, 0, ""), (1, "1ex", 0, m1, 0, "x"), (1, "1e+x", 0, m1, 0, "x"),
    (1, "100ergs", 0, m1, 0, "rgs"), (1, "0xg", 0, m1, 0, "g"), (1, "0x1px", 0, m1, 0, "x"), (1, "0x", 0, m1, 0, ""),
    (1, "1.5.2", 1, "3ff8000000000000", 0, ".2"), (1, "nan(12)", 1, "7ff800000000000c", 0, ""),
    (1, "nx5", 0, m1, 0, "5"), (1, "infix5", 0, m1, 0, "5"), (1, "nan(a-b)5", 0, m1, 0, "b)5"), (1, "+-1", 0, m1, 0, "-1"),
    (1, "0b1", 1, "0000000000000000", 0, "b1"), (1, "infx", 1, "7ff0000000000000", 0, "x"),
    (1, "1e999", 1, "7ff0000000000000", 34, ""), (1, "-1e-999", 1, "8000000000000000", 34, ""),
    (111, "0x1p3", 1, "0000000000000000", 0, "x1p3"), (112, "0x1p3", 0, m1, 0, "1p3"),
    (113, "0x1p3", 1, "3ff0000000000000", 0, "p3"), (114, "0x1p3", 0, m1, 0, "3"),
    (113, "infinity", 1, "7ff0000000000000", 0, "inity"), (114, "infinity", 0, m1, 0, "nity"),
    (117, "infinity", 0, m1, 0, "y"), (118, "infinity", 1, "7ff0000000000000", 0, ""),
    (113, "nan(12)", 1, "7ff8000000000000", 0, "(12)"), (114, "nan(12)", 0, m1, 0, "12)"),
    (115, "nan(12)", 0, m1, 0, "2)"), (117, "nan(12)", 1, "7ff800000000000c", 0, ""), (113, "-inf", 0, m1, 0, "f"),
    (114, "123.456", 1, "405ec00000000000", 0, "456"), (112, "nax5", 0, m1, 0, "x5"),
    -- errno 5 before: 34 kept, the 5 set back, or 0 after white space
    (201, "1e999", 1, "7ff0000000000000", 5, ""), (201, "1e999 ", 2, "7ff0000000000000", 34, ""), (201, "", -1, m1, 0, ""),
    (203, "1e999", 1, "7ff0000000000000", 5, ""), (203, "1e999 ", 1, "7ff0000000000000", 34, ""),
    (205, "1e999", 1, "7ff0000000000000", 34, ""), (225, "1e999", 1, "7ff0000000000000", 5, ""),
    (225, "1e999 ", 1, "7ff0000000000000", 0, ""), (227, "1e999", 1, "7ff0000000000000", 0, ""),
    (229, "7", 1, m1, 5, ""), (229, "7 ", 1, m1, 0, "")]
  for (op, t, want) in (0, one, s!"1 3f800001 {m1} 0 []\n") ::
      hand.map (fun (op, t, n, b, e, l) => (op, t, s!"{n} bf800000 {b} {e} [{l}]\n")) do
    if all[(op, t)]? != some want then
      throw (IO.userError s!"float scanf: {key (op, t)}: expected {repr want}, got {repr all[(op, t)]?}")
  -- f's cases: stdin and result, those from 14 in defined mode only
  let cases : List (Int × String × Int) := [(0, "1 2.5\n0x10 -3e1 .5\n", -9949), (0, "1 x", 1010), (0, "", 1),
    (1, "1.5 x", 111), (2, "", 57078), (3, "", 41234), (4, "", 2536), (5, "", 240), (14, "", 11), (15, "", 11), (16, "", 11),
    (17, "", 11)]
  let lineOf (p : String) : Nat := ((src.splitOn "\n").findIdx fun l => (l.splitOn p).length > 1) + 1
  let run (k : Int) (i : String) (d : Bool) : IO RunResult := do
    let c ← ofExcept (initConfig vp "f" [.scalar (vi32 k)] d (bytes i) |>.mapError (fun e => s!"float scanf: f({k}): {repr e}"))
    return (runObs c {} 10000).2.1
  for (k, i, v) in cases do
    for d in [false, true] do
      match ← run k i d, d && k ≥ 14 with
      | .done (some (.int _ v')), false =>
        if v' != v then throw (IO.userError s!"float scanf: f({k}) {repr i} detect={d}: expected {v}, got {v'}")
      | .trapped .aliasViolation (some l), true =>
        -- the read of allocated storage, not the store
        let line := lineOf (if k == 17 then "(*p == 0x" else s!"k == {k})")
        if l.line != line then throw (IO.userError s!"float scanf: f({k}): expected line {line}, got {l.line}")
      | r, _ => throw (IO.userError s!"float scanf: f({k}) {repr i} detect={d}: expected {v}, got {repr r}")
  for (k, dt, dm) in ([(10, .nullArg, .nullDeref), (11, .nullArg, .nullDeref), (12, .arrayArg, .oobDeref),
      (13, .arrayArg, .oobDeref)] : List (Int × Trap × Trap)) do
    for d in [false, true] do
      let t := if d then dt else dm
      match ← run k "1" d with
      | .trapped t' (some l) =>
        if t' != t || l.line != lineOf s!"k == {k})" || l.file.isSome then
          throw (IO.userError s!"float scanf: f({k}) detect={d}: expected {repr t}, got {repr t'} at {repr l}")
      | r => throw (IO.userError s!"float scanf: f({k}) detect={d}: expected {repr t}, got {repr r}")
  -- order notes (6.5.2.2p10): two calls that store one object, or both set
  -- errno; none when neither does. each as a declaration and in a switch
  -- case
  for (name, a, b, want) in [
      ("object", "sscanf(\"1\", \"%lf\", &x)", "sscanf(\"2\", \"%lf\", &x)", [(4, ["sscanf", "sscanf"])]),
      ("errno", "sscanf(\"1e999\", \"%lf\", &x)", "sscanf(\"1e-99\", \"%f\", &z)", [(4, ["sscanf", "sscanf"])]),
      ("in range", "sscanf(\"1\", \"%lf\", &x)", "sscanf(\"2\", \"%f\", &z)", []),
      ("set back", "sscanf(\"1e999\", \"%lf%lf\", &x, &x)", "sscanf(\"1e-99\", \"%f\", &z)", []),
      ("the end", "sscanf(\" \", \"%lf\", &x)", "sscanf(\"1e-99\", \"%f\", &z)", [(4, ["sscanf", "sscanf"])])] do
    for (pre, post) in [("int r = ", ""), ("int r = 0; switch (r) { case 0: r = ", " }")] do
      for d in [false, true] do
        let (_, o) ← runMainSrc ("#include <errno.h>\n#include <stdio.h>\n" ++
          "static int two(int a, int b) { return a - b; }\n" ++
          s!"int main(void) \{ double x = 0; float z = 0; {pre}two({a}, {b});{post} " ++
          "return r + (x < z) + (errno < 0); }") [] [] d
        let notes := o.notes.map fun (l, cs) => ((l.map (·.line)).getD 0, cs)
        if notes != want then
          throw (IO.userError s!"float scanf: {name}: {pre}: detect={d}: expected notes {want}, got {notes}")
  let t1 ← IO.monoMsNow
  -- against gcc and clang, one driver over every row and f's defined cases,
  -- its stdin each one's bytes
  let tmpDir := "/tmp/lean_fltscanf"
  IO.FS.createDirAll tmpDir
  let oct (n : Nat) := String.ofList ((Nat.toDigits 8 (n + 512)).drop 1)
  let lit (t : String) := "\"" ++ String.join ((bytes t).map fun x =>
    if 32 ≤ x && x < 127 then String.singleton (Char.ofNat x.toNat) else "\\" ++ oct x.toNat) ++ "\""
  IO.FS.writeFile s!"{tmpDir}/t.c" ("#define _POSIX_C_SOURCE 200809L\n" ++ src ++
    "static struct { int op; char s[64]; } rows[] = {\n" ++
    String.join (rows.map fun (op, t) => s!"    \{{op}, {lit t}},\n") ++ "}, cases[] = {\n" ++
    String.join (cases.map fun (k, i, _) => s!"    \{{k}, {lit i}},\n") ++ "};\n" ++
    "static FILE *in(char *s) {\n    FILE *p = fmemopen(s, strlen(s), \"r\");\n    if (!p) exit(3);\n    return p;\n}\n" ++
    "int main(void) {\n    for (unsigned i = 0; i < sizeof rows / sizeof *rows; i++) {\n" ++
    "        stdin = in(rows[i].s);\n        c(rows[i].op, rows[i].s);\n        fclose(stdin);\n    }\n" ++
    "    for (unsigned i = 0; i < sizeof cases / sizeof *cases; i++) {\n" ++
    "        stdin = in(cases[i].s);\n        printf(\"%d\\n\", f(cases[i].op));\n        fclose(stdin);\n    }\n" ++
    "    return 0;\n}\n")
  let want := String.join got.toList ++ String.join (cases.map fun (_, _, v) => s!"{v}\n")
  let mut divs := 0
  for (cc, name, off) in [("/usr/bin/gcc", "gcc", #["-Wno-nonnull", "-Wno-maybe-uninitialized", "-Wno-stringop-overflow"]),
      ("/usr/bin/clang", "clang", #["-Wno-nonnull"])] do
    if !(← System.FilePath.pathExists cc) then
      throw (IO.userError s!"float scanf: compiler not found: {cc}")
    for opt in ["-O0", "-O2"] do
      let bin := s!"{tmpDir}/t_{name}{opt}"
      let r ← IO.Process.output { cmd := cc, args :=
        #["-std=c11", "-Wall", "-Wextra", "-Werror"] ++ off ++ #[opt, "-o", bin, s!"{tmpDir}/t.c"] }
      if r.exitCode != 0 then
        throw (IO.userError s!"float scanf: {name} {opt} compile failed:\n{r.stderr}")
      -- bytes, not all of them utf-8
      let child ← IO.Process.spawn { cmd := bin, stdout := .piped }
      let out := str (← child.stdout.readBinToEnd).toList
      let rc ← child.wait
      if rc != 0 then throw (IO.userError s!"float scanf: {name} {opt}: exit {rc}")
      if out != want then
        -- a row ends in ], which no input holds
        let ls := out.splitOn "]\n"
        for (r, w, l) in rows.zip (got.toList.zip ls) do
          if w != l ++ "]\n" then
            divs := divs + 1
            if divs ≤ 20 then IO.eprintln s!"float scanf: {key r}: lean={repr w} {name} {opt}={repr l}"
        if divs == 0 then throw (IO.userError s!"float scanf: {name} {opt}: f's cases: {repr (ls.getLastD "")}")
  if divs != 0 then throw (IO.userError s!"float scanf: {divs} divergences")
  -- the elaborated program's render, with translation_validate.sh's flags
  IO.FS.writeFile s!"{tmpDir}/render.c" (render vp.prog)
  let rc ← IO.Process.output { cmd := "gcc", args := #["-std=c11", "-Wall", "-Wextra", "-Werror",
    "-Wno-unused-variable", "-Wno-nonnull", "-c", s!"{tmpDir}/render.c", "-o", s!"{tmpDir}/render.o"] }
  if rc.exitCode != 0 then throw (IO.userError s!"float scanf: rendered program does not compile: {rc.stderr}")
  -- out of range in a program that does not link errno
  match ← runSrc "#include <stdio.h>\nint f(void) { float x = 0; return sscanf(\"1e999\", \"%f\", &x) + (x > 1e38f); }" [] with
  | .done (some (.int _ 2)) => pure ()
  | r => throw (IO.userError s!"float scanf: no errno: expected 2, got {repr r}")
  IO.println s!"float scanf: {rows.length} rows, {named.length} inputs named and {gen.length} generated, each in both modes and four builds, {t1 - t0} ms in lean, {(← IO.monoMsNow) - t1} ms natively"
  IO.println "float scanf: %f, %e, %g, %a and their capitals read the longest item into a float, or with l a double, rounded once as strtod rounds it, with glibc's result, errno and bytes left for every width, partial item, infinity and NaN, as gcc's and clang's builds read it; a store to an object of another effective type traps in detection mode"

-- program entry (C11 5.1.2.2.1, 5.1.2.2.3, 7.22.4.4): each defined program,
-- run as main with its argv and stdin, gives its stdout, stderr and status
-- in both modes, and gcc's and clang's at -O0 and -O2 as ./driver, the
-- status & 255 their exit code; a read past an argument's null traps, a
-- block left at exit is a leak note, and main's other forms are BadMain
private def runEntry : IO Unit := do
  let b (s : String) : List UInt8 := s.toUTF8.toList
  let hdr := "#include <stdio.h>\n#include <stdlib.h>\n"
  -- name, source, argv, stdin, stdout, stderr, status
  let defs : List (String × String × List String × String × String × String × Int) := [
    ("deep", hdr ++ "static void g(void) {\n  puts(\"in g\"); exit(3); }\n" ++
      "static void h(void) { fputs(\"in h\\n\", stderr); g(); puts(\"after\"); }\n" ++
      "int main(void) { putchar('a'); h(); return 0; }", [], "", "ain g\n", "in h\n", 3),
    ("wide", hdr ++ "int main(void) { exit(300); }", [], "", "", "", 300),
    ("failure", hdr ++ "int main(void) { exit(EXIT_FAILURE); }", [], "", "", "", 1),
    ("ret", "int main(void) { return 7; }", [], "", "", "", 7),
    ("brace", hdr ++ "int main(void) {\n  puts(\"x\"); }", [], "", "x\n", "", 0),
    ("noproto", "int main() { return 2; }", [], "", "", "", 2),
    ("argv", hdr ++ "int main(int argc, char **argv) {\n" ++
      "  if (argc != 3 || argv[3] != 0) return 100;\n" ++
      "  fputs(argv[0], stdout); putchar('\\n');\n" ++
      "  argv[1][0] = 'A';\n" ++
      "  char *t = argv[1]; argv[1] = argv[2]; argv[2] = t;\n" ++
      "  puts(argv[1]); puts(argv[2]); putchar(getchar());\n" ++
      "  return argc; }", ["a", "bc"], "z", "./driver\nbc\nA\nz", "", 3),
    ("leak", hdr ++ "int main(void) { int *p = malloc(4); if (!p) return 1; *p = 1; exit(0); }",
      [], "", "", "", 0),
    ("typedef", "typedef char *str;\nint main(int c, str v[]) { return c + (v[c] == 0); }",
      [], "", "", "", 2),
    -- a literal on the line after the headers, and on one with their macros
    ("first", hdr ++ "int main(void) { puts(\"hello\"); return 0; }", [], "", "hello\n", "", 0),
    ("usage", hdr ++ "int main(int argc, char **argv) {\n  (void)argv;\n" ++
      "  if (argc < 2) { fputs(\"usage: driver FILE\\n\", stderr); exit(EXIT_FAILURE); }\n" ++
      "  return fputs(\"x\", stdout) == EOF; }", [], "", "", "usage: driver FILE\n", 1),
    -- a recursive call of main reaching its closing brace returns 0
    ("recurse", hdr ++ "int main(int argc, char *argv[]) {\n  if (argc > 1) { putchar('r'); }\n" ++
      "  else { int r = main(2, argv); putchar('0' + r); putchar('\\n'); return 5 + r; }\n}",
      [], "", "r0\n", "", 5),
    -- a negative character written as unsigned char (7.21.7.3p2)
    ("negchar", hdr ++ "int main(void) {\n  int r = putchar(-191);\n  r += fputc(-200, stderr);\n" ++
      "  r += putc(-158, stdout);\n  return r; }", [], "", "Ab", "8", 219)]
  for (name, src, argv, i, so, se, st) in defs do
    for d in [false, true] do
      let (r, o) ← runMainSrc src argv (b i) d
      if exitStatus r != some st || o.io.out != b so || o.io.err != b se then
        throw (IO.userError s!"entry: {name} detect={d}: expected {st} {repr so} {repr se}, got {repr r} {repr o.io.out} {repr o.io.err}")
      -- exit's status as given, the leak noted in detection mode
      if name == "wide" && !(r matches .exited 300) then
        throw (IO.userError s!"entry: wide: expected exited 300, got {repr r}")
      if name == "leak" && (o.leaks.map (·.2) != if d then [4] else []) then
        throw (IO.userError s!"entry: leak detect={d}: got {repr o.leaks}")
  -- one byte past "bc"'s null
  for d in [false, true] do
    match ← runMainSrc "int main(int argc, char **argv) { (void)argc; return argv[2][3]; }" ["a", "bc"] [] d with
    | (.trapped .oobDeref _, _) => pure ()
    | (r, _) => throw (IO.userError s!"entry: argv[2][3] detect={d}: expected oobDeref, got {repr r}")
  -- main's other forms
  let verdict (src : String) : IO String := do
    IO.FS.writeFile "/tmp/lean_entry_v.c" (src ++ "\n")
    let fe ← IO.Process.output { cmd := "python3", args := #["frontend/c_to_json.py", "/tmp/lean_entry_v.c"] }
    if fe.exitCode != 0 then return fe.stderr
    let prog : CProgram ← ofExcept (do (Lean.fromJson? (← Lean.Json.parse fe.stdout) : Except String CProgram))
    return match fullPipeline prog with
      | .error e => toString (repr e)
      | .ok _ => "ok"
  for src in ["int main(int a) { return a; }", "void main(void) { }", "long main(void) { return 0; }",
      "int main(int a, char *b) { return a + *b; }", "int main(int a, const char **b) { return a + **b; }"] do
    let got ← verdict src
    if (got.splitOn "BadMain").length < 2 then
      throw (IO.userError s!"entry: {src}: expected BadMain, got {got}")
  -- order notes (6.5.2.2p10): two calls on one stream, gcc "ba" and clang
  -- "ab"; fgets's stores read beside its caller, gcc 219 and clang 194, as
  -- a store by hand, and fread's; none for two streams
  let two := "static int two(int a, int b) { return a - b; }\n"
  let rd := "static char *rd(char *b) { return fgets(b, 8, stdin); }\n" ++
    "static char *wr(char *b) { b[0] = 'a'; return b; }\n" ++
    "static int sum(char *p, char c) { return p[0] + c; }\n" ++
    "int main(int argc, char **argv) {\n  char buf[8] = \"x\"; (void)argv;\n" ++
    "  if (argc > 1) return sum(wr(buf), buf[0]);\n  return sum(rd(buf), buf[0]); }"
  let fr := "static unsigned long rd(char *b) { return fread(b, 1, 2, stdin); }\n" ++
    "static int add(unsigned long n, char c) { return (int)n + c; }\n" ++
    "int main(void) {\n  char buf[8] = \"x\";\n  return add(rd(buf), buf[0]); }"
  -- the string puts and fputs read stored beside them: gcc "xb", clang "ab"
  let wb := "static char buf[4] = \"ab\";\nstatic int wr(void) { buf[0] = 'x'; return 0; }\n"
  for (name, src, argv, want) in [
      ("streams", hdr ++ two ++ "int main(void) { return two(putchar('a'), putchar('b')); }", [], [(4, ["putchar", "putchar"])]),
      ("two", hdr ++ two ++ "int main(void) { int a = two(putchar('a'), fputc('b', stderr));\n" ++
        "  return a + two(getchar(), fputs(\"c\", stderr)); }", [], []),
      ("fgets", hdr ++ rd, [], [(9, ["rd"])]), ("store", hdr ++ rd, ["w"], [(8, ["wr"])]),
      ("fread", hdr ++ fr, [], [(7, ["rd"])]),
      ("puts", hdr ++ two ++ wb ++ "int main(void) { return two(puts(buf), wr()); }", [], [(6, ["puts", "wr"])]),
      ("fputs", hdr ++ two ++ wb ++ "int main(void) { return two(fputs(buf, stdout), wr()); }", [],
        [(6, ["fputs", "wr"])])] do
    for d in [false, true] do
      let (_, o) ← runMainSrc src argv (b "q\n") d
      let got := o.notes.map fun (l, cs) => ((l.map (·.line)).getD 0, cs)
      if got != want then throw (IO.userError s!"entry: {name} detect={d}: expected notes {want}, got {got}")
  -- against gcc and clang, each run as ./driver with its argv and stdin
  let tmpDir := "/tmp/lean_entry"
  let _ ← IO.Process.output { cmd := "mkdir", args := #["-p", tmpDir] }
  for (name, src, argv, i, so, se, st) in defs do
    IO.FS.writeFile s!"{tmpDir}/{name}.c" (src ++ "\n")
    for (compilerPath, compilerName) in [("/usr/bin/gcc", "gcc"), ("/usr/bin/clang", "clang")] do
      if !(← System.FilePath.pathExists compilerPath) then
        throw (IO.userError s!"entry: compiler not found: {compilerPath}")
      for opt in ["-O0", "-O2"] do
        let cc ← IO.Process.output { cmd := compilerPath, args :=
          #["-std=c11", "-Wall", "-Wextra", "-Werror", opt, "-o", s!"{tmpDir}/driver", s!"{tmpDir}/{name}.c"] }
        if cc.exitCode != 0 then
          throw (IO.userError s!"entry: {name}: {compilerName} {opt} compile failed:\n{cc.stderr}")
        let sp : IO.Process.SpawnArgs := { cmd := "./driver", args := argv.toArray, cwd := tmpDir }
        let child ← IO.Process.spawn { sp with stdin := .piped, stdout := .piped, stderr := .piped }
        let (hin, child) ← child.takeStdin
        hin.write (ByteArray.mk (b i).toArray)
        hin.flush
        let out ← IO.asTask child.stdout.readToEnd Task.Priority.dedicated
        let err ← child.stderr.readToEnd
        let rc ← child.wait
        let out ← IO.ofExcept out.get
        if rc.toNat != (st % 256).toNat || out != so || err != se then
          throw (IO.userError s!"entry: {name}: lean={repr so} {repr se} {st % 256} {compilerName} {opt}={repr out} {repr err} rc {rc}")
  IO.println ("entry: main's three forms run with argc and argv as 5.1.2.2.1 gives them, other forms rejected " ++
    "as BadMain; exit ends the run from any depth with its status; main's return and closing brace give " ++
    "the status, a recursive call's closing brace 0; stdout, stderr and status & 255 agree with gcc and clang; calls on one stream, and " ++
    "fgets's and fread's stores and the strings puts and fputs read, are order notes")

-- abort (C11 7.22.4.1): each program that calls it ends by the trap aborted
-- on its line in both modes, with no J.2 entry and what was written before it
-- kept, and gcc's and clang's builds at -O0 and -O2 die by SIGABRT with the
-- same stderr; their stdout is not compared, as they do not flush it (p2). a
-- condition not taken returns, and what is undefined before the call traps
-- first in detection mode
private def runAbort : IO Unit := do
  let b (s : String) : List UInt8 := s.toUTF8.toList
  let hdr := "#include <stdio.h>\n#include <stdlib.h>\n"
  -- name, source, stdout, stderr, the line of the call, none where it returns 4
  let defs : List (String × String × String × String × Option Nat) := [
    ("main", hdr ++ "int main(void) {\n  abort();\n}", "", "", some 4),
    ("deep", hdr ++ "static void g(int n) {\n  if (n < 0) return;\n  if (n == 0)\n    abort();\n  g(n - 1);\n  puts(\"after\");\n}\n" ++
      "static int h(void) { g(3); return 1; }\nint main(void) { return h(); }", "", "", some 6),
    ("loop", hdr ++ "int main(void) {\n  for (int i = 0;; i++) {\n    if (i == 3)\n      abort();\n" ++
      "    fputc('0' + i, stderr);\n  }\n}", "", "012", some 6),
    ("pointer", hdr ++ "static void run(void (*f)(void)) {\n  f();\n}\n" ++
      "int main(void) {\n  run(abort);\n  return 0;\n}", "", "", some 4),
    ("output", hdr ++ "int main(void) {\n  puts(\"out\");\n  fputs(\"err\\n\", stderr);\n  abort();\n}",
      "out\n", "err\n", some 6),
    ("operand", hdr ++ "int main(void) {\n  int x = 1;\n  x += (fputs(\"a\", stderr), abort(), 1);\n  return x;\n}",
      "", "a", some 5),
    ("blocks", hdr ++ "int main(void) {\n  int *p = malloc(4);\n  if (!p) return 1;\n  *p = 1;\n  abort();\n}",
      "", "", some 7),
    ("not taken", hdr ++ "int main(int argc, char **argv) {\n  (void)argv;\n  if (argc > 5)\n    abort();\n" ++
      "  fputs(\"on\", stderr);\n  return 4;\n}", "", "on", none)]
  for (name, src, so, se, line) in defs do
    for d in [false, true] do
      let (r, o) ← runMainSrc src [] [] d
      let ok := match r, line with
        | .trapped .aborted (some l), some n => l.line == n
        | .done _, none => exitStatus r == some 4
        | _, _ => false
      if !ok || o.io.out != b so || o.io.err != b se then
        throw (IO.userError s!"abort: {name} detect={d}: expected line {line} {repr so} {repr se}, got {repr r} {repr o.io.out} {repr o.io.err}")
  if !Trap.aborted.j2.isEmpty then
    throw (IO.userError s!"abort: J.2 entries {Trap.aborted.j2}")
  -- what is undefined before the call
  let over := hdr ++ "int main(int argc, char **argv) {\n  (void)argv;\n  int x = 2147483647;\n  x += argc;\n" ++
    "  if (x < 0)\n    abort();\n  return 0;\n}"
  for d in [false, true] do
    let (r, _) ← runMainSrc over [] [] d
    let want := if d then Trap.signedOverflow else .aborted
    match r with
    | .trapped t (some l) =>
      if t != want || l.line != (if d then 6 else 8) then
        throw (IO.userError s!"abort: overflow detect={d}: expected {repr want}, got {repr r}")
    | _ => throw (IO.userError s!"abort: overflow detect={d}: expected {repr want}, got {repr r}")
  let tmpDir := "/tmp/lean_abort"
  let _ ← IO.Process.output { cmd := "mkdir", args := #["-p", tmpDir] }
  -- declared by the program itself, its render includes the real header
  IO.FS.writeFile s!"{tmpDir}/own.c" "void abort(void);\nint f(int k) { if (k) abort(); return k; }\n"
  let fe ← IO.Process.output { cmd := "python3", args := #["frontend/c_to_json.py", s!"{tmpDir}/own.c"] }
  if fe.exitCode != 0 then throw (IO.userError s!"abort: {fe.stderr}")
  let prog : CProgram ← ofExcept (do (Lean.fromJson? (← Lean.Json.parse fe.stdout) : Except String CProgram))
  let vp ← ofExcept (fullPipeline prog |>.mapError (fun e => s!"abort: {repr e}"))
  if ((render vp.prog).splitOn "#include <stdlib.h>").length != 2 then
    throw (IO.userError s!"abort: the render does not include stdlib.h: {render vp.prog}")
  IO.FS.writeFile s!"{tmpDir}/render.c" (render vp.prog)
  let cc ← IO.Process.output { cmd := "gcc", args := #["-std=c11", "-Wall", "-Wextra", "-Werror",
    "-Wno-unused-variable", "-c", s!"{tmpDir}/render.c", "-o", s!"{tmpDir}/render.o"] }
  if cc.exitCode != 0 then throw (IO.userError s!"abort: rendered program does not compile: {cc.stderr}")
  -- against gcc and clang; a child killed by a signal has 128 and its number
  for (name, src, _, se, line) in defs do
    IO.FS.writeFile s!"{tmpDir}/t.c" (src ++ "\n")
    for (compilerPath, compilerName) in [("/usr/bin/gcc", "gcc"), ("/usr/bin/clang", "clang")] do
      if !(← System.FilePath.pathExists compilerPath) then
        throw (IO.userError s!"abort: compiler not found: {compilerPath}")
      for opt in ["-O0", "-O2"] do
        let cc ← IO.Process.output { cmd := compilerPath, args :=
          #["-std=c11", "-Wall", "-Wextra", "-Werror", opt, "-o", s!"{tmpDir}/driver", s!"{tmpDir}/t.c"] }
        if cc.exitCode != 0 then
          throw (IO.userError s!"abort: {name}: {compilerName} {opt} compile failed:\n{cc.stderr}")
        let run ← IO.Process.output { cmd := "./driver", cwd := tmpDir }
        let rc := if line.isSome then 134 else 4
        if run.exitCode != rc || run.stderr != se then
          throw (IO.userError s!"abort: {name}: expected {rc} {repr se}, {compilerName} {opt}={run.exitCode} {repr run.stderr}")
  IO.println ("abort: a call ends the run by the trap aborted on its line, with no J.2 entry and the output before it kept, " ++
    "from any call depth and through a pointer, in both modes, where gcc's and clang's builds die by SIGABRT")

-- several translation units (C11 5.1.1.1, 6.2.2): a program split over two
-- units and a header gives its value in both modes, each unit's static
-- helper and enumeration its own, an object one unit writes the other
-- reads; a trap in a header's function names the header, and a trap's
-- column is the source's on a line gcc -E rewrites; an internal function
-- and the other unit's external one of its name are two; declarations of
-- an external name not compatible across the units (6.2.7p2), through a
-- function's type or a struct tag's (6.2.7p1), are ConflictingTypes; two
-- definitions, a call the unit declares nothing for, and a call of an
-- internal function its unit does not define, are the front end's
-- rejections; a tag spelled two ways alike is one type
private def runLink : IO Unit := do
  let hdr := "#ifndef H_H\n#define H_H\nstruct acc { int sum; int n; };\n" ++
    "int add(struct acc *a, int v);\nint other(int k);\nextern int shared;\n" ++
    "static int div_by(int a, int b) { return a / b; }\n#endif"
  let prog := "#include \"h.h\"\nenum mode { LO = 1, HI = 2 };\n" ++
    "static int helper(int x) { return x + LO; }\n" ++
    "int f(int k) {\n  struct acc a = {0, 0};\n  add(&a, k);\n  add(&a, helper(k));\n" ++
    "  shared = k * 10;\n  return a.sum * 1000 + other(k) * 10 + div_by(100, k);\n}"
  let b := "#include \"h.h\"\nenum mode { LO = 5, HI = 7 };\nint shared;\n" ++
    "static int helper(int x) { return x * HI; }\n" ++
    "int add(struct acc *a, int v) { a->sum += v; a->n++; return a->n; }\n" ++
    "int other(int k) { return helper(k) + shared + LO; }"
  let files := [("h.h", hdr), ("prog.c", prog), ("b.c", b)]
  -- f(k) = (2k + 1) * 1000 + (17k + 5) * 10 + 100 / k
  for (k, v) in [((2 : Int), (5440 : Int)), (3, 7593)] do
    for d in [false, true] do
      match ← runSrcs files [.scalar (vi32 k)] d with
      | .done (some (.int _ v')) =>
        if v' != v then throw (IO.userError s!"link: f({k}) detect={d}: expected {v}, got {v'}")
      | r => throw (IO.userError s!"link: f({k}) detect={d}: expected {v}, got {repr r}")
  match ← runSrcs files [.scalar (vi32 0)] with
  | .trapped .divByZero (some l) =>
    if l.file != some "h.h" || l.line != 7 then
      throw (IO.userError s!"link: f(0): expected divByZero at h.h:7, got {repr l}")
  | r => throw (IO.userError s!"link: f(0): expected divByZero, got {repr r}")
  -- columns the source's on lines gcc -E rewrites: tabs, runs of spaces,
  -- a comment, after a macro, inside a macro's expansion, in a header
  let files := [("h.h", "static int dv(int a, int b) {\n\t\tint r = a;  /* note */  int z = a  /  b;\n" ++
      "\treturn r + z;\n}"),
    ("prog.c", "#include \"h.h\"\n#define D(x) dv((x), (x) - 2)\n#define CHK(x) if (x) return 1 / ((x) - 1);\n" ++
      "int f(int k) {\n\tint   v   = D(k) ;  int w = 10  /  (k - 1);\n\t  CHK(k == 4)\n\treturn v + w;\n}")]
  for (k, file, line, col) in [((1 : Int), "prog.c", 5, 26), (2, "h.h", 2, 31), (4, "prog.c", 6, 4)] do
    match ← runSrcs files [.scalar (vi32 k)] with
    | .trapped .divByZero (some l) =>
      if l.file != (if file == "prog.c" then none else some file) || l.line != line || l.col != some col then
        throw (IO.userError s!"link: columns: f({k}): expected divByZero at {file}:{line}:{col}, got {repr l}")
    | r => throw (IO.userError s!"link: columns: f({k}): expected divByZero, got {repr r}")
  match ← runSrcs files [.scalar (vi32 3)] with
  | .done (some (.int _ 11)) => pure ()
  | r => throw (IO.userError s!"link: columns: f(3): expected 11, got {repr r}")
  -- an internal name renamed apart from the other unit's external one,
  -- which no earlier unit has: gcc and clang give 12
  match ← runSrcs [("a.c", "static int h(void) { return 5; }\nint k(void);\nint f(void) { return h() + k(); }"),
      ("b.c", "int h(void) { return 7; }\nint k(void) { return h(); }")] [] with
  | .done (some (.int _ 12)) => pure ()
  | r => throw (IO.userError s!"link: static h and external h: expected 12, got {repr r}")
  for (a, b, want) in [
      ("int g(int);\nint f(void) { return g(1); }", "long g(int x) { return x; }",
        "ConflictingTypes \"g\""),
      ("struct s { int a; };\nextern struct s v;\nint f(void) { return v.a; }",
        "struct s { long a; };\nstruct s v;", "ConflictingTypes \"v\""),
      ("int g(void) { return 1; }\nint f(void) { return g(); }", "int g(void) { return 2; }",
        "RejectUnsupported(g defined twice)"),
      -- 6.5.1p2: the other unit's definition declares nothing here
      ("int f(void) { return g(3) + 1; }", "long g(long x) { return x * 2; }",
        "RejectUnsupported(g undeclared)"),
      ("int f(int k) { int (*p)(int) = g; return p(k); }", "int g(int x) { return x * 3; }",
        "RejectUnsupported(g undeclared)"),
      -- 6.9p3: named as the source names it, not as renamed
      ("static int h(void);\nint f(void) { return h(); }", "int h(void) { return 2; }",
        "RejectUnsupported(h not defined here)"),
      -- a length other than a literal is compared as spelled
      ("struct s { int b[3]; };\nint get(struct s *p);\n" ++
        "int f(void) { struct s v = {{1, 2, 3}}; return get(&v); }",
        "struct s { int b[1 + 2]; };\nint get(struct s *p) { return p->b[2]; }",
        "ConflictingTypes \"get\"")] do
    let got ← try (do let r ← runSrcs [("a.c", a), ("b.c", b)] []; pure s!"ran {repr r}")
      catch e => pure (toString e)
    if (got.splitOn want).length < 2 then
      throw (IO.userError s!"link: {a} | {b}: expected {want}, got {got}")
  -- one tag in two spellings is one type (6.2.7p1): an enumerator's value
  -- given or implicit, a member through a typedef, a length's radix and
  -- suffix
  for (a, b, v) in [
      ("enum e { A, B };\nint pick(enum e x);\nint f(void) { return pick(B); }",
        "enum e { A = 0, B = 1 };\nint pick(enum e x) { return x == B ? 7 : 3; }", (7 : Int)),
      ("typedef int I;\nstruct s { I a; int b[3]; };\nint get(struct s *p);\n" ++
        "int f(void) { struct s v = {4, {1, 2, 3}}; return get(&v); }",
        "struct s { int a; int b[0x3u]; };\nint get(struct s *p) { return p->a * 10 + p->b[2]; }",
        43)] do
    match ← runSrcs [("a.c", a), ("b.c", b)] [] with
    | .done (some (.int _ v')) =>
      if v' != v then throw (IO.userError s!"link: {a} | {b}: expected {v}, got {v'}")
    | r => throw (IO.userError s!"link: {a} | {b}: expected {v}, got {repr r}")
  -- a struct a block defines and the other unit's alike are one type, so
  -- either reads the other's object (6.5p7), gcc and clang giving 42; members
  -- of other names make two
  let two := "struct T { int v; int w; }"
  let call := "int g(void *q);\n"
  let get := "struct T *p = q; struct T b = *p; return b.v * 10 + p->w; }"
  for (a, b) in [
      (call ++ "int f(void) { " ++ two ++ " a = {4, 2}; return g(&a); }", "int g(void *q) { " ++ two ++ "; " ++ get),
      (call ++ two ++ ";\nint f(void) { struct T a = {4, 2}; return g(&a); }", "int g(void *q) { " ++ two ++ "; " ++ get),
      (call ++ "int f(void) { " ++ two ++ " a = {4, 2}; return g(&a); }", two ++ ";\nint g(void *q) { " ++ get)] do
    for d in [false, true] do
      match ← runSrcs [("a.c", a), ("b.c", b)] [] d with
      | .done (some (.int _ 42)) => pure ()
      | r => throw (IO.userError s!"link: {a} | {b} detect={d}: expected 42, got {repr r}")
  match ← runSrcs [("a.c", call ++ "int f(void) { " ++ two ++ " a = {4, 2}; return g(&a); }"),
      ("b.c", "int g(void *q) { struct T { int v; int x; }; struct T *p = q; struct T b = *p; return b.v; }")] [] true with
  | .trapped .aliasViolation _ => pure ()
  | r => throw (IO.userError s!"link: another struct T: expected aliasViolation, got {repr r}")
  -- not supported: two alike in one unit, blocks' or the file's, in either
  -- unit. the other unit's is one with only one of them, so a read C allows
  -- (6.2.7p1), gcc and clang giving the value, traps in detection mode
  let h := "static int h(void) { "
  let f := "int f(void) { " ++ two ++ " a = {5, 3}; return 100 * g(&a) + h("
  let g := "(void *q) { " ++ two ++ "; " ++ get
  for (a, b, v) in [
      (call ++ h ++ two ++ " a = {4, 2}; return g(&a); }\n" ++ f ++ "); }", "int g" ++ g, (5342 : Int)),
      (call ++ two ++ ";\n" ++ h ++ "struct T a = {4, 2}; return g(&a); }\n" ++ f ++ "); }", "int g" ++ g, 5342),
      (call ++ "int h(void *q);\n" ++ f ++ "&a); }", "int g" ++ g ++ "\nint h" ++ g, 5353)] do
    match ← runSrcs [("a.c", a), ("b.c", b)] [] with
    | .done (some (.int _ v')) =>
      if v' != v then throw (IO.userError s!"link: {a} | {b}: expected {v}, got {v'}")
    | r => throw (IO.userError s!"link: {a} | {b}: expected {v}, got {repr r}")
    match ← runSrcs [("a.c", a), ("b.c", b)] [] true with
    | .trapped .aliasViolation (some l) =>
      if l.file != some "b.c" then
        throw (IO.userError s!"link: {a} | {b}: expected aliasViolation in b.c, got {repr l}")
    | r => throw (IO.userError s!"link: {a} | {b}: expected aliasViolation, got {repr r}")
  -- a header's two untagged structs alike stay two, each the same type in
  -- both units, with one more alike before the include in either, or where
  -- a macro makes the header's differ; gcc and clang give the values
  let un := "struct { int v; int w; }"
  let hdr := "typedef struct { W v; int w; } A;\ntypedef struct { W v; int w; } B;\n" ++
    "int ga(A *p);\nint gb(B *p);\nint gv(void *q);"
  let inc := "#include \"h.h\"\n"
  let int := "#define W int\n"
  let ext := "typedef " ++ un ++ " E;\n"
  let fs := "int f(void) { A a = {3, 1}; B b = {3, 2}; return 100 * ga(&a) + gb(&b); }"
  let gs := "int ga(A *p) { return p->v * 10 + p->w; }\nint gb(B *p) { return p->v * 10 + p->w; }"
  let fv := "int f(void) { B b = {3, 2}; return gv(&b); }"
  let gv := "int gv(void *q) { B *p = q; B b = *p; return b.v * 10 + p->w; }"
  for (a, b, v) in [
      (int ++ inc ++ fs, int ++ inc ++ gs, (3132 : Int)),
      (int ++ ext ++ inc ++ fs, int ++ inc ++ gs, 3132),
      (int ++ inc ++ fs, int ++ ext ++ inc ++ gs, 3132),
      (int ++ inc ++ fv, int ++ inc ++ gv, 32),
      (int ++ ext ++ inc ++ fv, int ++ inc ++ gv, 32),
      (int ++ inc ++ fv, int ++ ext ++ inc ++ gv, 32),
      (int ++ inc ++ "int f(void) { A a = {3, 2}; return gv(&a); }",
        "#define W long\n" ++ inc ++ ext ++ "int gv(void *q) { E *p = q; E b = *p; return b.v * 10 + p->w; }", 32)] do
    for d in [false, true] do
      match ← runSrcs [("h.h", hdr), ("a.c", a), ("b.c", b)] [] d with
      | .done (some (.int _ v')) =>
        if v' != v then throw (IO.userError s!"link: {a} | {b} detect={d}: expected {v}, got {v'}")
      | r => throw (IO.userError s!"link: {a} | {b} detect={d}: expected {v}, got {repr r}")
  -- the header's A, one with the first unit's E, is not the last's E
  for d in [false, true] do
    match ← runSrcs [("h.h", hdr), ("a.c", ext ++ "int h(void);\nint f(void) { E e = {1, 0}; return e.v * 100 + h(); }"),
        ("b.c", int ++ inc ++ gs), ("c.c", int ++ ext ++ inc ++ "int h(void) { A a = {3, 2}; return ga(&a); }")] [] d with
    | .done (some (.int _ 132)) => pure ()
    | r => throw (IO.userError s!"link: untagged in three units detect={d}: expected 132, got {repr r}")
  -- a header's struct with a member of an untagged enumeration is one type;
  -- a block's enum T beside the file's struct T (6.2.1p4) is neither the
  -- other unit's enum T nor its struct T; gcc and clang give the values
  let eh := "typedef enum { P, Q } E;\ntypedef struct { int v; E e; } A;\nint g(A *q);\nint gv(void *q);"
  let eg := "int g(A *p) { return p->v * 10 + (int)p->e; }\n" ++
    "int gv(void *q) { A *p = q; A b = *p; return b.v * 10 + (int)p->e; }"
  let et := "struct T { long v; int w; };\n" ++
    "int g(void) { int r; { enum T { X = 2 } x = X; r = (int)x; } struct T t = {0, 1}; return r * 16 + (int)sizeof t + t.w; }"
  for (a, b, v) in [
      (inc ++ "int f(void) { A a = {3, Q}; return g(&a); }", inc ++ eg, (31 : Int)),
      (inc ++ "int f(void) { A a = {3, Q}; return gv(&a); }", inc ++ eg, 31),
      ("int g(void);\nenum T { X = 1, Y = 7 };\nint f(void) { return X * 1000 + g(); }", et, 1049),
      ("int g(void);\nstruct T { int v; };\nint f(void) { return (int)sizeof(struct T) * 100 + g(); }", et, 449)] do
    for d in [false, true] do
      match ← runSrcs [("h.h", eh), ("a.c", a), ("b.c", b)] [] d with
      | .done (some (.int _ v')) =>
        if v' != v then throw (IO.userError s!"link: {a} | {b} detect={d}: expected {v}, got {v'}")
      | r => throw (IO.userError s!"link: {a} | {b} detect={d}: expected {v}, got {repr r}")
  -- two of one unit alike are two (6.7.2.3p5), whatever an earlier unit has:
  -- a read through the other is undefined (6.5p7), an assignment invalid
  let o := "int o(void) { " ++ un ++ " s = {1, 2}; return s.v; }"
  let rd := "int f(void) { " ++ un ++ " a = {3, 2}; " ++ un ++ " *p = (void *)&a, b = *p; return b.v; }"
  for fs in [[("b.c", rd)], [("a.c", o), ("b.c", rd)]] do
    match ← runSrcs fs [] true with
    | .trapped .aliasViolation _ => pure ()
    | r => throw (IO.userError s!"link: {fs}: expected aliasViolation, got {repr r}")
  let refused (fs : List (String × String)) (want : String) : IO Unit := do
    let got ← try (do let r ← runSrcs fs []; pure s!"ran {repr r}") catch e => pure (toString e)
    if (got.splitOn want).length < 2 then
      throw (IO.userError s!"link: {fs}: expected {want}, got {got}")
  let asg := "int f(void) { " ++ un ++ " a = {3, 2}; " ++ un ++ " b; b = a; return b.v; }"
  refused [("b.c", asg)] "NotAssignable"
  refused [("a.c", o), ("b.c", asg)] "NotAssignable"
  -- not supported: with no header, one unit's untagged type is one with only
  -- one of the other's two alike, though C has it compatible with both
  refused [("a.c", "typedef " ++ un ++ " A;\nint ga(A *p);\nint gb(A *p);\n" ++
      "int f(void) { A a = {3, 2}; return ga(&a) + gb(&a); }"),
    ("b.c", "typedef " ++ un ++ " A;\ntypedef " ++ un ++ " B;\n" ++ gs)] "ConflictingTypes \"gb\""
  IO.println ("link: several translation units run as one program; internal names apart, external " ++
    "names one, a header's types one, incompatible declarations and two definitions rejected, " ++
    "locations name their file")

-- bit-fields (C11 6.7.2.1p9-p12, ABI 3.1.2): each case of the fixture, a
-- size, an alignment, an offset or the bytes a list sets read through
-- unsigned char, or a field read, stored, compound-assigned or incremented
-- (6.3.1.1p2, 6.5.16.1p2), gives what gcc and clang give at -O0 and -O2,
-- the same in detection mode; a field wider than int (case 30) is clang's
-- alone, as gcc computes it at its own width; the undefined cases trap on
-- their lines in both modes, one field stored twice unordered (case 35,
-- 6.5p2) too; a pointer's bytes read through a bit-field expose it (cases
-- 31, 32); ++ past int on a 31-bit field traps in detection mode only
-- (case 36); a struct of bit-fields over a long, over an unsigned object
-- or array (a bit-field no member of its unit's type), another struct
-- type, and a wrapper over a member object trap aliasViolation in
-- detection mode only (37 to 45); a store elaborates to a .bitfield target and a
-- cast to the declared type; the elaborated render compiles; a width C
-- forbids, a struct with no named member, and & or sizeof of a bit-field
-- are rejected, each for its reason
private def runBitfields : IO Unit := do
  let fe ← IO.Process.output { cmd := "python3", args := #["frontend/c_to_json.py", "tests/locations/bitfields.c"] }
  let prog : CProgram ← ofExcept (do (Lean.fromJson? (← Lean.Json.parse fe.stdout) : Except String CProgram))
  let vp ← ofExcept (fullPipeline prog |>.mapError (fun e => s!"bitfields: {repr e}"))
  let fn (k : Int) := if k < 37 then "f" else "g"
  let run (k : Int) (d : Bool) := runProgram vp (fn k) [.scalar (vi32 k)] 100000 d
  let vals : List Int := [404, 804, 822, 433, 24044, 15551, 88, 44007, 2309, 12091009, 44046,
    411, 4815, 13013, 6, 11, 31632, 11717, 10, 93, 10, 43163, 7003100, 742, 2241, 26125, 326,
    27254, 2828, 52930, 256, 42, 42]
  let ks : List Int := (List.range vals.length).map Int.ofNat
  for (k, v) in ks.zip vals do
    match run k false with
    | .ok (.done (some (.int _ v'))) =>
      if v' != v then throw (IO.userError s!"bitfields: f({k}): expected {v}, got {v'}")
    | r => throw (IO.userError s!"bitfields: f({k}): expected {v}, got {repr r}")
    if (run k true).toOption != (run k false).toOption then
      throw (IO.userError s!"bitfields: f({k}): detection mode gives {repr (run k true)}")
  -- an undefined case traps on its own line, in both modes
  for (k, t, line) in [(33, Trap.indetUse, 311), (34, .constWrite, 318), (35, .unsequenced, 325)] do
    for d in [false, true] do
      match run k d with
      | .ok (.trapped t' (some l)) =>
        if t' != t || l.line != line then
          throw (IO.userError s!"bitfields: f({k}): expected {repr t} on line {line}, got {repr t'} on {l.line}")
      | r => throw (IO.userError s!"bitfields: f({k}): expected {repr t}, got {repr r}")
  -- ++ on a 31-bit unsigned field at its largest value overflows int:
  -- detection mode traps, defined mode wraps and stores 0
  match run 36 true, run 36 false with
  | .ok (.trapped .signedOverflow (some l)), .ok (.done (some (.int _ 0))) =>
    if l.line != 331 then throw (IO.userError s!"bitfields: f(36): trapped on line {l.line}")
  | r, r' => throw (IO.userError s!"bitfields: f(36): expected signedOverflow and 0, got {repr r}, {repr r'}")
  -- 6.5p7 through a bit-field: the read's and the store's own check (37,
  -- 38, 41 to 45) and the struct the access goes through (39, 40, designOk)
  -- trap on their lines in detection mode; defined mode gives gcc's -O0 value
  for (k, v, line) in [(37, 5, 369), (38, 3, 375), (39, 3, 380), (40, 5, 384), (43, 35, 391),
      (41, 13293, 399), (42, 4697, 404), (44, 294, 412), (45, 4711, 417)] do
    match run k true, run k false with
    | .ok (.trapped .aliasViolation (some l)), .ok (.done (some (.int _ v'))) =>
      if l.line != line || v' != v then
        throw (IO.userError s!"bitfields: g({k}): trapped on line {l.line}, gave {v'}")
    | r, r' => throw (IO.userError s!"bitfields: g({k}): expected aliasViolation and {v}, got {repr r}, {repr r'}")
  -- against gcc and clang, as runFnPtrs compares
  let src ← IO.FS.readFile "tests/locations/bitfields.c"
  let cSrc := "#include <stdio.h>\n" ++ src ++
    "int main(void) {\n" ++
    String.join (ks.map fun k => s!"    printf(\"%d\\n\", {fn k}({k}));\n") ++
    "    return 0;\n" ++
    "}\n"
  let tmpDir := "/tmp/lean_bitfields"
  let _ ← IO.Process.output { cmd := "mkdir", args := #["-p", tmpDir] }
  IO.FS.writeFile s!"{tmpDir}/t.c" cSrc
  -- gcc: case 18's u : 32 is unsigned, so its < 0 is false, which gcc
  -- warns of; case 31 is undefined by design
  let quiet := #["-Wno-type-limits", "-Wno-maybe-uninitialized"]
  for (compilerPath, compilerName, off) in [("/usr/bin/gcc", "gcc", quiet), ("/usr/bin/clang", "clang", #[])] do
    if !(← System.FilePath.pathExists compilerPath) then
      throw (IO.userError s!"bitfields: compiler not found: {compilerPath}")
    for opt in ["-O0", "-O2"] do
      let binFile := s!"{tmpDir}/t_{compilerName}{opt}"
      let cc ← IO.Process.output { cmd := compilerPath, args :=
        #["-std=c11", "-Wall", "-Wextra", "-Werror", opt] ++ off ++ #["-o", binFile, s!"{tmpDir}/t.c"] }
      if cc.exitCode != 0 then
        throw (IO.userError s!"bitfields: {compilerName} {opt} compile failed:\n{cc.stderr}")
      let r ← IO.Process.output { cmd := binFile, args := #[] }
      if r.exitCode != 0 then throw (IO.userError s!"bitfields: {compilerName} {opt} run failed")
      let cOut := r.stdout.splitOn "\n" |>.filter (!·.isEmpty)
      if cOut.length != vals.length then
        throw (IO.userError
          s!"bitfields: {compilerName} {opt}: got {cOut.length} lines, expected {vals.length}")
      for (k, (got, v)) in ks.zip (cOut.zip vals) do
        let .some nv := parseDecIntLocal got
          | throw (IO.userError s!"bitfields: {compilerName} {opt}: f({k}): unreadable {got}")
        -- gcc's own value for a field wider than int is 0 (§5.17)
        let v := if compilerName == "gcc" && k == 30 then 0 else v
        if nv != v then
          throw (IO.userError s!"bitfields: f({k}): lean={v} {compilerName} {opt}={nv}")
  -- the elaborated program renders as C gcc compiles, with
  -- translation_validate.sh's flags for an elaborated render
  IO.FS.writeFile "/tmp/lean_bitfields_render.c" (render vp.prog)
  let rc ← IO.Process.output { cmd := "gcc", args := #["-std=c11", "-Wall", "-Wextra", "-Werror",
    "-Wno-unused-variable"] ++ quiet ++ #["-c", "/tmp/lean_bitfields_render.c", "-o", "/tmp/lean_bitfields_render.o"] }
  if rc.exitCode != 0 then
    throw (IO.userError s!"bitfields: rendered program does not compile: {rc.stderr}")
  -- a store is to a .bitfield target, of the value cast to the field's
  -- declared type, not its promoted one
  let path := s!"{tmpDir}/store.c"
  IO.FS.writeFile path ("struct s { int a; _Bool b : 1; };\n" ++
    "int f(int k) { struct s x = {0, 0}; x.b = (long)k << 32; return x.b; }\n")
  let fe ← IO.Process.output { cmd := "python3", args := #["frontend/c_to_json.py", path] }
  let prog : CProgram ← ofExcept (do (Lean.fromJson? (← Lean.Json.parse fe.stdout) : Except String CProgram))
  let vp ← ofExcept (fullPipeline prog |>.mapError (fun e => s!"bitfields: {repr e}"))
  let body := ((vp.prog.functions.find? (·.name == "f")).map (·.body.map stripLocs)).getD []
  let bool_ : CType := .scalar ⟨false, .bool_⟩ false
  let store (s : CStmt) : Bool := match s with
    | .assign "=" (.bitfield (.addrOf (.var "x")) "b" 4 0 1 t) (.cast t' _) => t == bool_ && t' == bool_
    | _ => false
  if !(body.flatMap fun s => match s with | .block ss => ss | s => [s]).any store then
    throw (IO.userError s!"bitfields: the store elaborates to {repr body}")
  match runProgram vp "f" [.scalar (vi32 1)] 10000 false with
  | .ok (.done (some (.int _ 1))) => pure ()
  | r => throw (IO.userError s!"bitfields: the store's program: expected 1, got {repr r}")
  -- a gap, pinned: a field read of allocated storage over a stored long is
  -- not checked, so detection mode gives 5 too, as gcc -O0 and clang
  -- -O0 and -O2 do (gcc -O2 drops the store and gives 0)
  let path := s!"{tmpDir}/heap.c"
  IO.FS.writeFile path ("void *malloc(unsigned long);\nvoid free(void *);\n" ++
    "struct bf { unsigned lo : 3; unsigned hi : 5; };\n" ++
    "int f(int k) { long *m = malloc(8); if (!m) return -1; *m = 0x35 + k; " ++
    "int r = ((struct bf *)m)->lo; free(m); return r; }\n")
  let fe ← IO.Process.output { cmd := "python3", args := #["frontend/c_to_json.py", path] }
  let prog : CProgram ← ofExcept (do (Lean.fromJson? (← Lean.Json.parse fe.stdout) : Except String CProgram))
  let vp ← ofExcept (fullPipeline prog |>.mapError (fun e => s!"bitfields: heap: {repr e}"))
  for d in [false, true] do
    match runProgram vp "f" [.scalar (vi32 0)] 10000 d with
    | .ok (.done (some (.int _ 5))) => pure ()
    | r => throw (IO.userError s!"bitfields: heap detect={d}: expected 5, got {repr r}")
  -- each rejected for its reason: the importer's message, or the type error
  let rejects : List (String × String) := [
    ("struct s { int b : 33; };", "width 33 exceeds its type's 32"),
    ("struct s { int b : -1; };", "width -1 is negative"),
    ("struct s { int a; int b : 0; };", "bit-field b has a width of 0"),
    ("struct s { _Bool b : 2; };", "width 2 exceeds its type's 1"),
    ("struct s { int : 3; };", "no named members"),
    ("struct s { int a; unsigned b : 3; };\nint g(int k) { struct s x = {k, k}; return &x.b != 0; }",
      "BitfieldOperand"),
    ("struct s { int a; unsigned b : 3; };\nint g(int k) { struct s x = {k, k}; return (int)sizeof x.b; }",
      "BitfieldOperand"),
    ("struct s { int a; unsigned b : 3; };\nint g(int k) { struct s x = {k, k}; int *q = &x.b; return *q; }",
      "BitfieldOperand"),
    ("struct s { const int a : 3; int b; };\nint g(int k) { struct s x = {0, 0}; x.a = k; return x.b; }",
      "AssignToConst"),
    ("struct s { const int a : 3; int b; };\nint g(int k) { struct s x = {0, k}; x.a++; return x.b; }",
      "AssignToConst")]
  for (i, (decl, why)) in (List.range rejects.length).zip rejects do
    let path := s!"{tmpDir}/r{i}.c"
    IO.FS.writeFile path (decl ++ "\nint f(int k) { return k; }\n")
    let fe ← IO.Process.output { cmd := "python3", args := #["frontend/c_to_json.py", path] }
    let msg := match (do (Lean.fromJson? (← Lean.Json.parse fe.stdout) : Except String CProgram)) with
      | .error m => m
      | .ok p => match fullPipeline p with
        | .error e => s!"{repr e}"
        | .ok _ => "accepted"
    if (msg.splitOn why).length < 2 then
      throw (IO.userError s!"bitfields: {decl}: expected {why}, got {msg}")
  IO.println "bit-fields: layout and initializers give the bytes gcc and clang give; reads, stores, compound assignments and increments give the values gcc and clang give in both modes; widths and operands C forbids rejected, each for its reason"

-- tests/locations/packed.c: under #pragma pack(1), (2), (4), push and pop,
-- and pack(), each size, alignment, offset read through unsigned char, a
-- misaligned member read, stored and incremented, a copy, a struct passed
-- by value and bit-fields give what gcc and clang give at -O0 and -O2, the
-- same in detection mode; a misaligned member's address read through gives
-- the compilers' value in defined mode and traps misaligned at the & in
-- detection mode, as a packed array member's decay does at a const int *
-- parameter; the elaborated render compiles
private def runPacked : IO Unit := do
  let fe ← IO.Process.output { cmd := "python3", args := #["frontend/c_to_json.py", "tests/locations/packed.c"] }
  let prog : CProgram ← ofExcept (do (Lean.fromJson? (← Lean.Json.parse fe.stdout) : Except String CProgram))
  let vp ← ofExcept (fullPipeline prog |>.mapError (fun e => s!"packed: {repr e}"))
  let run (k : Int) (d : Bool) := runProgram vp "f" [.scalar (vi32 k)] 100000 d
  let vals : List Int := [151157, 162272, 164052, 5658, 314520216, 20097, 61509, 5146535,
    10209180, 844, 12]
  let ks : List Int := (List.range vals.length).map Int.ofNat
  for (k, v) in ks.zip vals do
    match run k false with
    | .ok (.done (some (.int _ v'))) =>
      if v' != v then throw (IO.userError s!"packed: f({k}): expected {v}, got {v'}")
    | r => throw (IO.userError s!"packed: f({k}): expected {v}, got {repr r}")
    if k + 1 < ks.length && (run k true).toOption != (run k false).toOption then
      throw (IO.userError s!"packed: f({k}): detection mode gives {repr (run k true)}")
  -- the last case's & traps on its line, in detection mode only
  match run 10 true with
  | .ok (.trapped .misaligned (some l)) =>
    if l.line != 204 then throw (IO.userError s!"packed: f(10): misaligned on line {l.line}, expected 204")
  | r => throw (IO.userError s!"packed: f(10): expected misaligned, got {repr r}")
  -- against gcc and clang, as runBitfields compares
  let src ← IO.FS.readFile "tests/locations/packed.c"
  let cSrc := "#include <stdio.h>\n" ++ src ++
    "int main(void) {\n" ++
    s!"    for (int i = 0; i < {ks.length}; i++) printf(\"%d\\n\", f(i));\n" ++
    "    return 0;\n" ++
    "}\n"
  let tmpDir := "/tmp/lean_packed"
  let _ ← IO.Process.output { cmd := "mkdir", args := #["-p", tmpDir] }
  IO.FS.writeFile s!"{tmpDir}/t.c" cSrc
  for (compilerPath, compilerName) in [("/usr/bin/gcc", "gcc"), ("/usr/bin/clang", "clang")] do
    if !(← System.FilePath.pathExists compilerPath) then
      throw (IO.userError s!"packed: compiler not found: {compilerPath}")
    for opt in ["-O0", "-O2"] do
      let binFile := s!"{tmpDir}/t_{compilerName}{opt}"
      let cc ← IO.Process.output { cmd := compilerPath, args :=
        #["-std=c11", "-Wall", "-Wextra", "-Werror", opt, "-o", binFile, s!"{tmpDir}/t.c"] }
      if cc.exitCode != 0 then
        throw (IO.userError s!"packed: {compilerName} {opt} compile failed:\n{cc.stderr}")
      let r ← IO.Process.output { cmd := binFile, args := #[] }
      if r.exitCode != 0 then throw (IO.userError s!"packed: {compilerName} {opt} run failed")
      let cOut := r.stdout.splitOn "\n" |>.filter (!·.isEmpty)
      if cOut.length != vals.length then
        throw (IO.userError
          s!"packed: {compilerName} {opt}: got {cOut.length} lines, expected {vals.length}")
      for (k, (got, v)) in ks.zip (cOut.zip vals) do
        let .some nv := parseDecIntLocal got
          | throw (IO.userError s!"packed: {compilerName} {opt}: f({k}): unreadable {got}")
        if nv != v then
          throw (IO.userError s!"packed: f({k}): lean={v} {compilerName} {opt}={nv}")
  -- the elaborated program renders as C gcc compiles, with
  -- translation_validate.sh's flags for an elaborated render
  IO.FS.writeFile "/tmp/lean_packed_render.c" (render vp.prog)
  let rc ← IO.Process.output { cmd := "gcc", args := #["-std=c11", "-Wall", "-Wextra", "-Werror",
    "-Wno-unused-variable", "-c", "/tmp/lean_packed_render.c", "-o", "/tmp/lean_packed_render.o"] }
  if rc.exitCode != 0 then
    throw (IO.userError s!"packed: rendered program does not compile: {rc.stderr}")
  -- a packed array member's decay is not checked, but its conversion to
  -- const int * at a call is a cast: 1 in defined mode, misaligned at the
  -- call in detection mode, where the sanitizers report nothing
  let path := s!"{tmpDir}/decay.c"
  IO.FS.writeFile path ("#pragma pack(push, 1)\nstruct pa { char c; int a[2]; };\n#pragma pack(pop)\n" ++
    "int first(const int *p) { return p != 0; }\n" ++
    "int f(int k) {\n    struct pa s = {0, {k, 2}};\n    return first(s.a);\n}\n")
  let fe ← IO.Process.output { cmd := "python3", args := #["frontend/c_to_json.py", path] }
  let prog : CProgram ← ofExcept (do (Lean.fromJson? (← Lean.Json.parse fe.stdout) : Except String CProgram))
  let vp ← ofExcept (fullPipeline prog |>.mapError (fun e => s!"packed: decay: {repr e}"))
  match runProgram vp "f" [.scalar (vi32 1)] 10000 false, runProgram vp "f" [.scalar (vi32 1)] 10000 true with
  | .ok (.done (some (.int _ 1))), .ok (.trapped .misaligned (some l)) =>
    if l.line != 7 then throw (IO.userError s!"packed: decay: misaligned on line {l.line}, expected 7")
  | r, r' => throw (IO.userError s!"packed: decay: expected 1 and misaligned, got {repr r}, {repr r'}")
  IO.println "packed structs: #pragma pack lays out, reads and writes members as gcc and clang do; a misaligned member's address traps in detection mode"

-- tests/locations/flex.c: flexible array members (C11 6.7.2.1p18). each
-- shape's size, the member's offset through unsigned char and alignment, an
-- allocation filled and summed, a copy, a realloc and an element in a
-- declared object's padding give what gcc and clang give at -O0 and -O2,
-- the same in detection mode; an element past an allocation and one past a
-- declared object trap on their lines in both modes; the elaborated render
-- compiles; the uses C forbids are rejected, each for its reason
private def runFlex : IO Unit := do
  let fe ← IO.Process.output { cmd := "python3", args := #["frontend/c_to_json.py", "tests/locations/flex.c"] }
  let prog : CProgram ← ofExcept (do (Lean.fromJson? (← Lean.Json.parse fe.stdout) : Except String CProgram))
  let vp ← ofExcept (fullPipeline prog |>.mapError (fun e => s!"flex: {repr e}"))
  let run (k : Int) (d : Bool) := runProgram vp "f" [.scalar (vi32 k)] 100000 d
  let vals : List Int := [444, 444, 1728, 655, 756, 430, 126]
  let ks : List Int := (List.range vals.length).map Int.ofNat
  for (k, v) in ks.zip vals do
    for d in [false, true] do
      match run k d with
      | .ok (.done (some (.int _ v'))) =>
        if v' != v then throw (IO.userError s!"flex: f({k}) detect={d}: expected {v}, got {v'}")
      | r => throw (IO.userError s!"flex: f({k}) detect={d}: expected {v}, got {repr r}")
  -- past the allocation, past the declared object
  for (k, line) in [((7 : Int), 101), (8, 108)] do
    for d in [false, true] do
      match run k d with
      | .ok (.trapped .oobDeref (some l)) =>
        if l.line != line then
          throw (IO.userError s!"flex: f({k}) detect={d}: oobDeref on line {l.line}, expected {line}")
      | r => throw (IO.userError s!"flex: f({k}) detect={d}: expected oobDeref, got {repr r}")
  -- against gcc and clang, as runPacked compares; the undefined cases'
  -- warnings off, so the translation unit builds
  let src ← IO.FS.readFile "tests/locations/flex.c"
  let cSrc := "#include <stdio.h>\n" ++ src ++
    "int main(void) {\n" ++
    s!"    for (int i = 0; i < {ks.length}; i++) printf(\"%d\\n\", f(i));\n" ++
    "    return 0;\n" ++
    "}\n"
  let tmpDir := "/tmp/lean_flex"
  let _ ← IO.Process.output { cmd := "mkdir", args := #["-p", tmpDir] }
  IO.FS.writeFile s!"{tmpDir}/t.c" cSrc
  let quiet := #["-Wno-array-bounds", "-Wno-maybe-uninitialized"]
  for (compilerPath, compilerName, off) in [("/usr/bin/gcc", "gcc", quiet), ("/usr/bin/clang", "clang", #[])] do
    if !(← System.FilePath.pathExists compilerPath) then
      throw (IO.userError s!"flex: compiler not found: {compilerPath}")
    for opt in ["-O0", "-O2"] do
      let binFile := s!"{tmpDir}/t_{compilerName}{opt}"
      let cc ← IO.Process.output { cmd := compilerPath, args :=
        #["-std=c11", "-Wall", "-Wextra", "-Werror", opt] ++ off ++ #["-o", binFile, s!"{tmpDir}/t.c"] }
      if cc.exitCode != 0 then
        throw (IO.userError s!"flex: {compilerName} {opt} compile failed:\n{cc.stderr}")
      let r ← IO.Process.output { cmd := binFile, args := #[] }
      if r.exitCode != 0 then throw (IO.userError s!"flex: {compilerName} {opt} run failed")
      let cOut := r.stdout.splitOn "\n" |>.filter (!·.isEmpty)
      if cOut.length != vals.length then
        throw (IO.userError
          s!"flex: {compilerName} {opt}: got {cOut.length} lines, expected {vals.length}")
      for (k, (got, v)) in ks.zip (cOut.zip vals) do
        let .some nv := parseDecIntLocal got
          | throw (IO.userError s!"flex: {compilerName} {opt}: f({k}): unreadable {got}")
        if nv != v then
          throw (IO.userError s!"flex: f({k}): lean={v} {compilerName} {opt}={nv}")
  -- the elaborated program renders as C gcc compiles
  IO.FS.writeFile "/tmp/lean_flex_render.c" (render vp.prog)
  let rc ← IO.Process.output { cmd := "gcc", args := #["-std=c11", "-Wall", "-Wextra", "-Werror",
    "-Wno-unused-variable"] ++ quiet ++ #["-c", "/tmp/lean_flex_render.c", "-o", "/tmp/lean_flex_render.o"] }
  if rc.exitCode != 0 then
    throw (IO.userError s!"flex: rendered program does not compile: {rc.stderr}")
  -- each rejected for its reason: the type error, validate's, or the list's
  let s := "struct s { int n; int a[]; };\n"
  let rejects : List (String × String) := [
    (s ++ "int g(struct s *p) { return (int)sizeof p->a; }", "IncompleteType"),
    (s ++ "int g(struct s *p) { return &p->a == 0; }", "IncompleteType"),
    (s ++ "struct s xs[2];", "FlexibleMember"),
    (s ++ "int g(void) { struct s xs[2]; xs[0].n = 1; return xs[0].n; }", "FlexibleMember"),
    (s ++ "struct t { int k; struct s m; };", "FlexibleMember"),
    (s ++ "union u { struct s m; int k; };\nstruct t { int k; union u m; };", "FlexibleMember"),
    (s ++ "int g(void) { struct s x = {1, {2}}; return x.n; }", "initialization of a flexible array member"),
    (s ++ "int g(void) { struct s x = {.a = {2}}; return x.n; }", "initialization of a flexible array member"),
    (s ++ "int g(void) { struct s x = {1, 2}; return x.n; }", "initialization of a flexible array member")]
  for (i, (decl, why)) in (List.range rejects.length).zip rejects do
    let path := s!"{tmpDir}/r{i}.c"
    IO.FS.writeFile path (decl ++ "\nint f(int k) { return k; }\n")
    let fe ← IO.Process.output { cmd := "python3", args := #["frontend/c_to_json.py", path] }
    let msg := match (do (Lean.fromJson? (← Lean.Json.parse fe.stdout) : Except String CProgram)) with
      | .error m => m
      | .ok p => match fullPipeline p with
        | .error e => s!"{repr e}"
        | .ok _ => "accepted"
    if (msg.splitOn why).length < 2 then
      throw (IO.userError s!"flex: {decl}: expected {why}, got {msg}")
  IO.println "flexible array members: sizeof leaves the array out, malloc gives it room, an access past the allocation traps; uses C forbids rejected, each for its reason"

-- the refinement proof runs CPrograms.PairOrder: it must be the pipeline's
-- own output for the corpus program, and start what initConfig starts
private def runPairOrderLink : IO Unit := do
  let prog ← parseGolden "pair_order"
  let vp ← match fullPipeline prog with
    | .ok vp => pure vp
    | .error e => throw (IO.userError s!"pair_order link: pipeline: {repr e}")
  if toString (repr vp.prog) != toString (repr PairOrder.ast) then
    throw (IO.userError "pair_order link: the pipeline's core program differs from PairOrder.ast")
  for (a, b) in [((3 : Int), (9 : Int)), (9, 3), (-2147483648, 2147483647)] do
    match initConfig vp "pair_order" [.scalar (.int PairOrder.int32 a), .scalar (.int PairOrder.int32 b)] with
    | .ok c =>
      if !(c == PairOrder.start a b) then
        throw (IO.userError s!"pair_order link: start {a} {b} differs from initConfig")
    | .error e => throw (IO.userError s!"pair_order link: initConfig: {repr e}")
  IO.println "pair_order link: core program and start configuration match the pipeline"

-- invariance: coreNF, validate outcome, elabCheck acceptance, and run result are
-- identical for each corpus program and for stripLocs of it
private def runLocInvariance : IO Unit := do
  let names ← corpusNames
  for name in names do
    let prog ← parseGolden name
    let stripped := stripLocsProgram prog
    if coreNF prog != coreNF stripped then
      throw (IO.userError s!"invariance {name}: coreNF differs")
    let valOk := (validate prog).isOk
    let valOkS := (validate stripped).isOk
    if valOk != valOkS then
      throw (IO.userError s!"invariance {name}: validate outcome differs: {valOk} vs {valOkS}")
    let vp1 ← IO.ofExcept (validate (elabProg prog) |>.mapError (fun le => s!"invariance {name}: {repr le.err}"))
    let vp2 ← IO.ofExcept (validate (elabProg stripped) |>.mapError (fun le => s!"invariance {name} stripped: {repr le.err}"))
    let entry ← match vp1.prog.functions.find? (·.name == name) with
      | some f => pure f
      | none   => throw (IO.userError s!"invariance {name}: no function named {name}")
    let args ← firstBaselineArgs name entry.params
    match runProgram vp1 name args 100000, runProgram vp2 name args 100000 with
    | .ok r1, .ok r2 =>
      if !runResultEqIgnoreLoc r1 r2 then
        throw (IO.userError s!"invariance {name}: run result differs: {repr r1} vs {repr r2}")
    | .error e, _ => throw (IO.userError s!"invariance {name}: init error: {repr e}")
    | _, .error e => throw (IO.userError s!"invariance {name} stripped: init error: {repr e}")
    IO.println s!"invariance: {name} ok"
  IO.println s!"invariance: all {names.length} programs identical with/without locs"

-- coverage check.  strict=true (while bodies, function bodies): every statement
-- must be a codeLoc, a dowhile-continuation/switch-guard ite, or a
-- dowhile/switch-loop-exit brk.
-- strict=false (ite branches): also allows naked assigns/decls/objs from ternary and
-- complex-expression elaboration.
-- for-init and for-step now carry their own locs and appear as codeLoc-wrapped
-- statements in while bodies; naked assign/decl in a while body means a missing loc.
-- the bare-ite/bare-brk allowance also covers the lowered switch's own
-- while(1) body: the "if (k <= i) { ... }" guards cascading through its
-- numbered cases, and the loop's own closing break that exits it.
private partial def covOk (strict : Bool) (stmts : List CStmt) : Bool :=
  stmts.all fun s => match s with
    | .codeLoc _ inner =>
      match inner with
      | .whl _ body => covOk true body
      | .ite _ thn els =>
        covOk false thn && (match els with | .none => true | .some ls => covOk false ls)
      | _ => true
    | .ite _ thn els =>   -- switch-chain continuation ite / dowhile test
      covOk false thn && (match els with | .none => true | .some ls => covOk false ls)
    | .brk => true        -- dowhile-generated break inside test ite
    | .block body => covOk strict body  -- a block of memory objects
    | .decl _ _ _ | .obj _ _ _ | .assign _ _ _ | .ret _ | .exprstmt _ => !strict
    | _ => false

-- coverage: in every elaborated corpus program, every statement in function bodies
-- is codeLoc-wrapped or is a switch-chain continuation ite in an else branch
private def runLocCoverage : IO Unit := do
  let names ← corpusNames
  for name in names do
    let prog ← parseGolden name
    let elaborated := elabProg prog
    for f in elaborated.functions do
      if !covOk true f.body then
        throw (IO.userError s!"coverage {name}: function {f.name} has uncovered statement")
    IO.println s!"coverage: {name} ok"
  IO.println s!"coverage: all {names.length} programs satisfy codeLoc coverage"

-- f. coverage: every corpus program has codeLoc nodes (goldens emit loc fields)
private def runLocTestF : IO Unit := do
  let names ← corpusNames
  for name in names do
    let prog ← parseGolden name
    let hasLoc := prog.functions.any fun f =>
      f.body.any (anyInStmt (fun | .codeLoc _ _ => true | _ => false))
    if !hasLoc then
      throw (IO.userError s!"loc test f: {name} has no codeLoc nodes")
    IO.println s!"loc test f (coverage): {name} has codeLoc ok"
  IO.println s!"loc test f (coverage invariant): all {names.length} programs have codeLoc nodes"

-- ── type-fixture tests: radix, suffix, const, cast field-survival ────────────

-- Parse a type fixture JSON and return the single CProgram.
private def parseTypeFixture (name : String) : IO CProgram := do
  let text ← IO.FS.readFile s!"tests/types/{name}.json"
  ofExcept (Lean.Json.parse text >>= Lean.fromJson?)

-- round-trip a type fixture: parse → toJson → parse must be identical (mod locs)
private def roundTripTypeFixture (name : String) : IO Unit := do
  let text ← IO.FS.readFile s!"tests/types/{name}.json"
  let j    ← ofExcept (Lean.Json.parse text)
  let v0 : CProgram ← ofExcept (Lean.fromJson? j)
  let v1 : CProgram ← ofExcept (Lean.fromJson? (Lean.toJson v0))
  if !(stripLocsProgram v0 == v1) then
    IO.eprintln s!"type fixture {name}: round-trip FAILED"
    IO.Process.exit 1
  IO.println s!"type fixture {name}: round-trip ok"

-- find the first intlit in any expr of the program
private partial def firstIntlit : CProgram → Option (Int × LitRadix × String) :=
  fun prog =>
    prog.functions.findSome? fun f =>
      f.body.findSome? findIntlitStmt
where
  findIntlitExpr : CExpr → Option (Int × LitRadix × String)
    | .intlit v r s => some (v, r, s)
    | .binop _ l r  => findIntlitExpr l |>.orElse (fun () => findIntlitExpr r)
    | .unop _ e     => findIntlitExpr e
    | .cast _ e     => findIntlitExpr e
    | .ternary c t f => findIntlitExpr c |>.orElse (fun () =>
        findIntlitExpr t |>.orElse (fun () => findIntlitExpr f))
    | .assign _ l r => findIntlitExpr l |>.orElse (fun () => findIntlitExpr r)
    | .comma a b    => findIntlitExpr a |>.orElse (fun () => findIntlitExpr b)
    | .index b i    => findIntlitExpr b |>.orElse (fun () => findIntlitExpr i)
    | .call _ args | .callNp _ args => args.findSome? findIntlitExpr
    | .callPtr fe args => findIntlitExpr fe |>.orElse (fun () => args.findSome? findIntlitExpr)
    | .addrOf e | .deref e | .sizeofExpr e | .member e _ _ | .field e _ _ _ | .bitfield e _ _ _ _ _ =>
        findIntlitExpr e
    | .initList its | .compound _ its => its.findSome? (findIntlitExpr ·.2)
    | .agg _ its    => its.findSome? (findIntlitExpr ·.2.2.2.2)
    | .fltlit _ _   => none
    | .incdec _ _ _ | .var _ | .enumConst _ | .unseq _ _ | .quiet _ => none
  findIntlitStmt : CStmt → Option (Int × LitRadix × String)
    | .decl _ _ (.some e)   => findIntlitExpr e
    | .assign _ _ r         => findIntlitExpr r
    | .ite e thn els =>
        findIntlitExpr e |>.orElse (fun () =>
          thn.findSome? findIntlitStmt |>.orElse (fun () =>
            (els.getD []).findSome? findIntlitStmt))
    | .whl e body           => findIntlitExpr e |>.orElse (fun () => body.findSome? findIntlitStmt)
    | .dowhile e body       => findIntlitExpr e |>.orElse (fun () => body.findSome? findIntlitStmt)
    | .for_ ini _ stp body  =>
        (ini.bind findIntlitStmt).orElse (fun () =>
          (stp.bind findIntlitStmt).orElse (fun () => body.findSome? findIntlitStmt))
    | .switch e cases =>
        findIntlitExpr e |>.orElse (fun () =>
          cases.findSome? (fun | .mk _ body => body.findSome? findIntlitStmt))
    | .ret (.some e)        => findIntlitExpr e
    | .exprstmt e           => findIntlitExpr e
    | .codeLoc _ s          => findIntlitStmt s
    | _                     => none

-- find the first cast in any expr of the program
private partial def firstCastExpr : CProgram → Option (CType × CExpr) :=
  fun prog =>
    prog.functions.findSome? fun f => f.body.findSome? findCastStmt
where
  findCastExpr : CExpr → Option (CType × CExpr)
    | .cast ty e   => some (ty, e)
    | .binop _ l r => findCastExpr l |>.orElse (fun () => findCastExpr r)
    | .unop _ e    => findCastExpr e
    | .ternary c t f => findCastExpr c |>.orElse (fun () =>
        findCastExpr t |>.orElse (fun () => findCastExpr f))
    | .assign _ l r => findCastExpr l |>.orElse (fun () => findCastExpr r)
    | .comma a b    => findCastExpr a |>.orElse (fun () => findCastExpr b)
    | .index b i    => findCastExpr b |>.orElse (fun () => findCastExpr i)
    | .call _ args  => args.findSome? findCastExpr
    | _             => none
  findCastStmt : CStmt → Option (CType × CExpr)
    | .decl _ _ (.some e) => findCastExpr e
    | .assign _ _ r       => findCastExpr r
    | .ret (.some e)      => findCastExpr e
    | .exprstmt e         => findCastExpr e
    | .codeLoc _ s        => findCastStmt s
    | _                   => none

-- schema_version gate: v20 and missing-version docs must be rejected with a
-- clear error naming found and expected versions, before any field is read
private def runSchemaVersionTest : IO Unit := do
  -- schema_version 29: error must name both versions, not mention "radix"
  let sv29doc := "{\"schema_version\": 29, \"file\": \"t.c\", \"functions\": []}"
  let j ← ofExcept (Lean.Json.parse sv29doc)
  match (Lean.fromJson? j : Except String CProgram) with
  | .ok _  => throw (IO.userError "schema_version gate: v29 doc unexpectedly accepted")
  | .error msg =>
    if !msg.startsWith "schema_version:" then
      throw (IO.userError s!"schema_version gate: error has wrong prefix: {msg}")
    if (msg.splitOn "29").length < 2 then
      throw (IO.userError s!"schema_version gate: error does not name found version 29: {msg}")
    if (msg.splitOn "30").length < 2 then
      throw (IO.userError s!"schema_version gate: error does not name expected version 30: {msg}")
    if (msg.splitOn "radix").length > 1 then
      throw (IO.userError s!"schema_version gate: error mentions 'radix' (too late): {msg}")
    IO.println s!"schema_version gate (v29 rejected): {msg}"
  -- missing schema_version: also rejected before field parsing
  let nodoc := "{\"file\": \"t.c\", \"functions\": []}"
  let j2 ← ofExcept (Lean.Json.parse nodoc)
  match (Lean.fromJson? j2 : Except String CProgram) with
  | .ok _  => throw (IO.userError "schema_version gate: missing-version doc unexpectedly accepted")
  | .error msg2 =>
    if !msg2.startsWith "schema_version:" then
      throw (IO.userError s!"schema_version gate: missing-version error has wrong prefix: {msg2}")
    if (msg2.splitOn "30").length < 2 then
      throw (IO.userError s!"schema_version gate: missing-version error does not name expected 30: {msg2}")
    if (msg2.splitOn "radix").length > 1 then
      throw (IO.userError s!"schema_version gate: missing-version error mentions 'radix': {msg2}")
    IO.println s!"schema_version gate (missing rejected): {msg2}"
  IO.println "schema_version gate: ok"

private def runTypeFixtureTests : IO Unit := do
  -- round-trip all 15 type fixtures (including enum, void_params, pointer_types,
  -- fn_pointers, bitfields, packed, flex)
  for name in (["all_types", "type_spellings", "typedef_basic", "typedef_chain",
                "const_param", "restrict_drop", "cast_expr", "lit_radix", "enum",
                "void_params", "pointer_types", "fn_pointers", "bitfields", "packed",
                "flex"] : List String) do
    roundTripTypeFixture name

  -- all_types: 12 canonical param types survive round-trip
  let allTypes ← parseTypeFixture "all_types"
  let paramTypes := allTypes.functions.map fun f => f.params.head?.map (·.ty)
  let expectedTypes : List CType := [
    .scalar ⟨false, .bool_⟩ false,
    .scalar mkCharType false,
    .scalar ⟨true,  .char_⟩ false,
    .scalar ⟨false, .char_⟩ false,
    .scalar ⟨true,  .short_⟩ false,
    .scalar ⟨false, .short_⟩ false,
    .scalar ⟨true,  .int_⟩ false,
    .scalar ⟨false, .int_⟩ false,
    .scalar ⟨true,  .long_⟩ false,
    .scalar ⟨false, .long_⟩ false,
    .scalar ⟨true,  .longLong_⟩ false,
    .scalar ⟨false, .longLong_⟩ false,
  ]
  let pairs := paramTypes.zip expectedTypes
  for (got, expected) in pairs do
    if got != .some expected then
      throw (IO.userError s!"all_types: expected param {repr expected}, got {repr got}")
  IO.println "all_types: 12 canonical types ok"

  -- const_param: const survives round-trip
  let constProg ← parseTypeFixture "const_param"
  let constFunc ← match constProg.functions with
    | f :: _ => pure f
    | [] => throw (IO.userError "const_param: no functions")
  let paramTy ← match constFunc.params with
    | p :: _ => pure p.ty
    | [] => throw (IO.userError "const_param: no params")
  if paramTy != .scalar ⟨true, .int_⟩ true then
    throw (IO.userError s!"const_param: expected const int, got {repr paramTy}")
  IO.println "const_param: const=true survives round-trip ok"

  -- cast_expr: cast node survives with correct type
  let castProg ← parseTypeFixture "cast_expr"
  match firstCastExpr castProg with
  | .none => throw (IO.userError "cast_expr: no cast found")
  | .some (ty, _) =>
    if ty != .scalar ⟨true, .long_⟩ false then
      throw (IO.userError s!"cast_expr: expected cast type=long, got {repr ty}")
    IO.println "cast_expr: cast type survives round-trip ok"

  -- lit_radix: radix and suffix survive round-trip
  let radixProg ← parseTypeFixture "lit_radix"
  -- first function is f_dec (radix=.dec, suffix="")
  match firstIntlit radixProg with
  | .none => throw (IO.userError "lit_radix: no intlit found")
  | .some (v, r, s) =>
    if r != .dec then throw (IO.userError s!"lit_radix: expected .dec radix, got {repr r}")
    if v != 42 then throw (IO.userError s!"lit_radix: expected value 42, got {v}")
    if s != "" then throw (IO.userError s!"lit_radix: expected suffix=\"\", got {repr s}")
    IO.println "lit_radix: dec radix/value/suffix survive round-trip ok"

  IO.println "all type fixture tests passed"

-- ── literal type unit tests (C11 6.4.4.1) ───────────────────────────────────

private def checkLitType (label : String) (radix : LitRadix) (suffix : String) (v : Int)
    (expected : Option IntType) : IO Unit :=
  let got := literalType x86_64 radix suffix v
  if got != expected then
    throw (IO.userError s!"literalType {label}: expected {repr expected}, got {repr got}")
  else IO.println s!"literalType {label}: ok"

private def runLitTypeTests : IO Unit := do
  -- decimal unsuffixed: 42 → int
  checkLitType "dec 42 -> int"     .dec "" 42    (.some ⟨true, .int_⟩)
  -- decimal unsuffixed: INT_MAX → int
  checkLitType "dec INT_MAX -> int" .dec "" 2147483647 (.some ⟨true, .int_⟩)
  -- decimal unsuffixed: INT_MAX+1 → long (x86_64: long is 64-bit)
  checkLitType "dec INT_MAX+1 -> long" .dec "" 2147483648 (.some ⟨true, .long_⟩)
  -- hex unsuffixed: INT_MAX+1 → unsigned int (hex candidate list includes uint)
  checkLitType "hex INT_MAX+1 -> uint" .hex "" 2147483648 (.some ⟨false, .int_⟩)
  -- decimal u-suffix: 0 → uint
  checkLitType "dec 0u -> uint"    .dec "u" 0    (.some ⟨false, .int_⟩)
  -- decimal l-suffix: 0 → long
  checkLitType "dec 0l -> long"    .dec "l" 0    (.some ⟨true, .long_⟩)
  -- decimal ul: 0 → ulong
  checkLitType "dec 0ul -> ulong"  .dec "ul" 0   (.some ⟨false, .long_⟩)
  -- the "ul" the importer and foldSizeof give a size spells x86_64.size
  checkLitType "dec 0ul -> x86_64.size" .dec "ul" 0 (.some x86_64.size)
  -- decimal ll: 0 → llong
  checkLitType "dec 0ll -> llong"  .dec "ll" 0   (.some ⟨true, .longLong_⟩)
  -- decimal ull: 0 → ullong
  checkLitType "dec 0ull -> ullong" .dec "ull" 0  (.some ⟨false, .longLong_⟩)
  -- char constant: always int
  checkLitType "char '*' -> int"   .char_ "" 42  (.some ⟨true, .int_⟩)
  IO.println "all literalType tests passed"

-- ── enum fixture test ────────────────────────────────────────────────────────

private def runEnumFixtureTest : IO Unit := do
  let prog ← parseTypeFixture "enum"
  -- enum table: direction with 4 members
  if prog.enums.length != 1 then
    throw (IO.userError s!"enum fixture: expected 1 enum, got {prog.enums.length}")
  let ed := prog.enums[0]!
  if ed.name != "direction" then
    throw (IO.userError s!"enum fixture: expected name=direction, got {ed.name}")
  let members := ed.members
  if members.length != 4 then
    throw (IO.userError s!"enum fixture: expected 4 members, got {members.length}")
  let valMap := members.toArray
  if valMap[0]! != ("NORTH", 0) then throw (IO.userError "enum fixture: NORTH≠0")
  if valMap[1]! != ("SOUTH", 1) then throw (IO.userError "enum fixture: SOUTH≠1")
  if valMap[2]! != ("EAST",  2) then throw (IO.userError "enum fixture: EAST≠2")
  if valMap[3]! != ("WEST",  3) then throw (IO.userError "enum fixture: WEST≠3")
  IO.println "enum fixture: enums table ok"
  -- round-trip
  let v1 : CProgram ← ofExcept (Lean.fromJson? (Lean.toJson prog))
  if !(stripLocsProgram prog == v1) then
    throw (IO.userError "enum fixture: round-trip FAILED")
  IO.println "enum fixture: round-trip ok"
  -- enumconst nodes in f_dir body
  let hasEnumConst := prog.functions.any fun f =>
    f.body.any (anyExprInStmt (fun | .enumConst _ => true | _ => false))
  if !hasEnumConst then
    throw (IO.userError "enum fixture: no CExpr.enumConst found after round-trip")
  IO.println "enum fixture: enumConst nodes survive round-trip ok"
  -- resolveEnumsProg substitutes enumConst with intlit
  let resolved := resolveEnumsProg prog
  let hasEnumConstAfter := resolved.functions.any fun f =>
    f.body.any (anyExprInStmt (fun | .enumConst _ => true | _ => false))
  if hasEnumConstAfter then
    throw (IO.userError "enum fixture: enumConst still present after resolveEnumsProg")
  IO.println "enum fixture: resolveEnumsProg removes all enumConst ok"
  -- static checker: enum arithmetic type-checks to int (regression test for
  -- resolveIntType's .enum case, which used to check the tag against the flat
  -- member-name list instead of the enum tag list, rejecting every arithmetic
  -- use of an enum-typed value with UnknownEnum)
  let enumConsts := prog.enums.flatMap (fun e => e.members.map (·.1))
  let enumTypes  := prog.enums
  let fDir ← match prog.functions.find? (·.name == "f_dir") with
    | .some f => pure f
    | .none   => throw (IO.userError "enum fixture: f_dir not found")
  let retExpr ← match fDir.body.findSome? (fun s => match unLoc s with
      | .ret (.some e) => some e
      | _              => none) with
    | .some e => pure e
    | .none   => throw (IO.userError "enum fixture: f_dir has no return expr")
  let ctx : TyCtx := { vars := fDir.params.map (fun p => (p.name, p.ty)), funcs := [] }
  match typeOf ctx enumConsts enumTypes retExpr with
  | .ok ty =>
    if ty != .scalar ⟨true, .int_⟩ false then
      throw (IO.userError s!"enum fixture: f_dir return expr typed {repr ty}, expected int")
    IO.println "enum fixture: enum arithmetic ((int)d + NORTH) type-checks to int ok"
  | .error e =>
    throw (IO.userError s!"enum fixture: f_dir return expr failed to type-check: {repr e}")
  IO.println "all enum fixture tests passed"

  -- void_params: f_void(void) and g_empty() both parse to empty params
  let vpProg ← parseTypeFixture "void_params"
  let fVoid := vpProg.functions.find? (·.name == "f_void")
  let gEmpty := vpProg.functions.find? (·.name == "g_empty")
  match fVoid with
  | .none   => throw (IO.userError "void_params fixture: f_void not found")
  | .some f =>
    if f.params.length != 0 then
      throw (IO.userError s!"void_params f_void: expected 0 params, got {f.params.length}")
  IO.println "void_params f_void(void): 0 params ok"
  match gEmpty with
  | .none   => throw (IO.userError "void_params fixture: g_empty not found")
  | .some g =>
    if g.params.length != 0 then
      throw (IO.userError s!"void_params g_empty: expected 0 params, got {g.params.length}")
  IO.println "void_params g_empty(): 0 params ok"
  -- void as a result, a pointee and a const pointee
  let sig (n : String) := (vpProg.functions.find? (·.name == n)).map fun f => (f.ret, f.params.map (·.ty))
  let vp : CType := .ptr (.void false) false
  let cvp : CType := .ptr (.void true) false
  for (n, want) in [("g_void", (CType.void false, [CType.ptr (.scalar ⟨true, .int_⟩ false) false])),
      ("g_vptr", (vp, [vp])), ("g_cvptr", (cvp, [cvp]))] do
    if sig n != some want then
      throw (IO.userError s!"void_params {n}: expected {repr want}, got {repr (sig n)}")
  IO.println "void_params: void results and pointees ok"

-- ── type checker tests ────────────────────────────────────────────────────────

private def runTypeCheckerTests : IO Unit := do
  let int_ : CType := .scalar ⟨true, .int_⟩ false
  let ctx0 : TyCtx := { vars := [], funcs := [] }
  -- intlit 42 → .scalar int false
  match typeOf ctx0 [] [] (.intlit 42 .dec "") with
  | .ok ty => if ty != int_ then throw (IO.userError s!"typeOf intlit: wrong type {repr ty}")
  | .error e => throw (IO.userError s!"typeOf intlit: error {repr e}")
  IO.println "typeOf intlit 42: ok"

  -- var "x" with x:int in ctx → .scalar int false
  let ctx1 : TyCtx := { vars := [("x", int_)], funcs := [] }
  match typeOf ctx1 [] [] (.var "x") with
  | .ok ty => if ty != int_ then throw (IO.userError s!"typeOf var: wrong type {repr ty}")
  | .error e => throw (IO.userError s!"typeOf var: error {repr e}")
  IO.println "typeOf var x:int: ok"

  -- var unbound → UnboundVar
  match typeOf ctx0 [] [] (.var "z") with
  | .error (.UnboundVar _) => IO.println "typeOf unbound var: ok"
  | .ok ty   => throw (IO.userError s!"typeOf unbound var: expected error, got {repr ty}")
  | .error e => throw (IO.userError s!"typeOf unbound var: wrong error {repr e}")

  -- binop adds two ints → int
  match typeOf ctx1 [] [] (.binop "+" (.var "x") (.intlit 1 .dec "")) with
  | .ok ty => if ty != int_ then throw (IO.userError s!"typeOf binop: wrong type {repr ty}")
  | .error e => throw (IO.userError s!"typeOf binop: error {repr e}")
  IO.println "typeOf binop x+1: ok"

  -- enumConst NORTH in enums table → int
  let enumConstNames : List String := ["NORTH", "SOUTH"]
  match typeOf ctx0 enumConstNames [] (.enumConst "NORTH") with
  | .ok ty => if ty != int_ then throw (IO.userError s!"typeOf enumConst: wrong type {repr ty}")
  | .error e => throw (IO.userError s!"typeOf enumConst: error {repr e}")
  IO.println "typeOf enumConst NORTH: ok"

  -- enumConst unknown → UnboundVar
  match typeOf ctx0 [] [] (.enumConst "UNKNOWN") with
  | .error (.UnboundVar _) => IO.println "typeOf unknown enumConst: ok"
  | .ok ty   => throw (IO.userError s!"typeOf unknown enumConst: expected error, got {repr ty}")
  | .error e => throw (IO.userError s!"typeOf unknown enumConst: wrong error {repr e}")

  -- arity mismatch: call g() where g : (int) → int, called with 0 args
  let cf : CFunc := { name := "g", ret := int_, params := [⟨"a", int_⟩], body := [.ret (.some (.intlit 0 .dec ""))] }
  let ctx2 : TyCtx := { vars := [], funcs := [("g", cf)] }
  match typeOf ctx2 [] [] (.call "g" []) with
  | .error (.ArityMismatch _ 1 0) => IO.println "typeOf arity mismatch: ok"
  | .ok ty   => throw (IO.userError s!"typeOf arity mismatch: expected error, got {repr ty}")
  | .error e => throw (IO.userError s!"typeOf arity mismatch: wrong error {repr e}")

  -- ── negative test per constraint family ─────────────────────────────────────

  -- 1. non-integer operand in binop (array in arithmetic)
  let intArr : CType := .array int_ 3
  let arrCtx : TyCtx := { vars := [("arr", intArr)], funcs := [] }
  match typeOf arrCtx [] [] (.binop "*" (.var "arr") (.intlit 1 .dec "")) with
  | .error (.NotScalar _) => IO.println "typeOf array-in-arith: ok"
  | r => throw (IO.userError s!"typeOf array-in-arith: expected NotScalar, got {repr r}")
  -- an array plus an integer is a pointer to its element type
  match typeOf arrCtx [] [] (.binop "+" (.var "arr") (.intlit 1 .dec "")) with
  | .ok (.ptr (.scalar ⟨true, .int_⟩ false) false) => IO.println "typeOf array-plus-int: ok"
  | r => throw (IO.userError s!"typeOf array-plus-int: expected int *, got {repr r}")
  -- two pointers subtract to a long, x86-64's ptrdiff_t (C11 6.5.6p9)
  match typeOf arrCtx [] [] (.binop "-" (.var "arr") (.var "arr")) with
  | .ok (.scalar ⟨true, .long_⟩ false) => IO.println "typeOf pointer-difference: ok"
  | r => throw (IO.userError s!"typeOf pointer-difference: expected long, got {repr r}")
  -- sizeof is an unsigned long, x86-64's size_t (C11 6.5.3.4p5)
  match typeOf arrCtx [] [] (.sizeofExpr (.var "arr")) with
  | .ok (.scalar ⟨false, .long_⟩ false) => IO.println "typeOf sizeof: ok"
  | r => throw (IO.userError s!"typeOf sizeof: expected unsigned long, got {repr r}")

  -- 2. array assigned to scalar (RHS is array)
  match typeOf arrCtx [] [] (.assign "=" (.var "x") (.var "arr")) with
  | .error (.UnboundVar _) => IO.println "typeOf array-rhs (unbound x caught first): ok"
  | r => throw (IO.userError s!"typeOf array-rhs: expected error, got {repr r}")
  -- test with x in scope: RHS array is a pointer → NotAssignable
  let mixCtx : TyCtx := { vars := [("x", int_), ("arr", intArr)], funcs := [] }
  match typeOf mixCtx [] [] (.assign "=" (.var "x") (.var "arr")) with
  | .error (.NotAssignable _ _) => IO.println "typeOf array-assigned-to-scalar: ok"
  | r => throw (IO.userError s!"typeOf array-assigned-to-scalar: expected NotAssignable, got {repr r}")

  -- 3. index base not array
  match typeOf ctx1 [] [] (.index (.var "x") (.intlit 0 .dec "")) with
  | .error (.NotScalar _) => IO.println "typeOf index-base-not-array: ok"
  | r => throw (IO.userError s!"typeOf index-base-not-array: expected NotScalar, got {repr r}")

  -- 4. index not integer (array used as index)
  let arr2Ctx : TyCtx := { vars := [("arr", intArr), ("arr2", intArr)], funcs := [] }
  match typeOf arr2Ctx [] [] (.index (.var "arr") (.var "arr2")) with
  | .error (.NotScalar _) => IO.println "typeOf index-not-integer: ok"
  | r => throw (IO.userError s!"typeOf index-not-integer: expected NotScalar, got {repr r}")

  -- 5. non-lvalue assignment target (intlit on left)
  match typeOf ctx0 [] [] (.assign "=" (.intlit 1 .dec "") (.intlit 2 .dec "")) with
  | .error (.NotLvalue _) => IO.println "typeOf non-lvalue target: ok"
  | r => throw (IO.userError s!"typeOf non-lvalue target: expected NotLvalue, got {repr r}")

  -- 6. const target (const local assigned)
  let constCtx : TyCtx := { vars := [("c", .scalar ⟨true, .int_⟩ true)], funcs := [] }
  match typeOf constCtx [] [] (.assign "=" (.var "c") (.intlit 2 .dec "")) with
  | .error (.AssignToConst (.var "c")) => IO.println "typeOf const-assign: ok"
  | r => throw (IO.userError s!"typeOf const-assign: expected AssignToConst, got {repr r}")

  -- 7. const target via incdec
  match typeOf constCtx [] [] (.incdec "++" "pre" (.var "c")) with
  | .error (.AssignToConst (.var "c")) => IO.println "typeOf const-incdec: ok"
  | r => throw (IO.userError s!"typeOf const-incdec: expected AssignToConst, got {repr r}")

  -- 8. scalar/array param mismatch (passing an array, a pointer, where an
  -- int is expected)
  let cfSc : CFunc := { name := "h", ret := int_, params := [⟨"x", int_⟩], body := [] }
  let ctx3 : TyCtx := { vars := [("arr", intArr)], funcs := [("h", cfSc)] }
  match typeOf ctx3 [] [] (.call "h" [.var "arr"]) with
  | .error (.NotAssignable _ _) => IO.println "typeOf scalar-param-gets-array: ok"
  | r => throw (IO.userError s!"typeOf scalar-param-gets-array: expected NotAssignable, got {repr r}")

  -- 9. array element type mismatch (passing int[] where short * expected)
  let shortPtr : CType := .ptr (.scalar ⟨true, .short_⟩ false) false
  let cfArr : CFunc := { name := "k", ret := int_, params := [⟨"a", shortPtr⟩, ⟨"n", int_⟩], body := [] }
  let ctx4 : TyCtx := { vars := [("arr", intArr), ("n", int_)], funcs := [("k", cfArr)] }
  match typeOf ctx4 [] [] (.call "k" [.var "arr", .var "n"]) with
  | .error (.NotAssignable _ _) => IO.println "typeOf array-elem-type-mismatch: ok"
  | r => throw (IO.userError s!"typeOf array-elem-type-mismatch: expected NotAssignable, got {repr r}")

  -- 10. a pointer result in multiplication → NotScalar
  let cfRet : CFunc := { name := "m", ret := .ptr int_ false, params := [], body := [] }
  let ctx5 : TyCtx := { vars := [], funcs := [("m", cfRet)] }
  match typeOf ctx5 [] [] (.binop "*" (.call "m" []) (.intlit 1 .dec "")) with
  | .error (.NotScalar _) => IO.println "typeOf pointer-return-in-arith: ok"
  | r => throw (IO.userError s!"typeOf pointer-return-in-arith: expected NotScalar, got {repr r}")

  -- 11. an array as a condition is its address, compared with null
  match typeOf arrCtx [] [] (.ternary (.var "arr") (.intlit 1 .dec "") (.intlit 0 .dec "")) with
  | .ok (.scalar ⟨true, .int_⟩ false) => IO.println "typeOf array-condition: ok"
  | r => throw (IO.userError s!"typeOf array-condition: expected int, got {repr r}")

  -- 12. cast to non-scalar type
  match typeOf ctx0 [] [] (.cast (.array int_ 2) (.intlit 1 .dec "")) with
  | .error (.BadCast _) => IO.println "typeOf cast-to-non-scalar: ok"
  | r => throw (IO.userError s!"typeOf cast-to-non-scalar: expected BadCast, got {repr r}")

  -- 13. literal not representable (2^64 exceeds all types)
  match typeOf ctx0 [] [] (.intlit 18446744073709551616 .dec "") with
  | .error (.Unrepresentable _ _ _) => IO.println "typeOf unrepresentable-literal: ok"
  | r => throw (IO.userError s!"typeOf unrepresentable-literal: expected Unrepresentable, got {repr r}")

  -- 14. a pointer cast to any integer type (C11 6.3.2.3p6)
  let intPtr : CType := .ptr int_ false
  let ptrCtx : TyCtx := { vars := [("p", intPtr), ("q", intPtr), ("u", .scalar x86_64.uintptr false)],
                          funcs := [] }
  for it in [x86_64.uintptr, x86_64.intptr, ⟨true, .int_⟩, ⟨false, .char_⟩, ⟨false, .bool_⟩] do
    match typeOf ptrCtx [] [] (.cast (.scalar it false) (.var "p")) with
    | .ok (.scalar it' false) =>
      if it' != it then throw (IO.userError s!"typeOf pointer-to-integer cast: wrong type {repr it'}")
    | r => throw (IO.userError s!"typeOf pointer-to-integer cast: expected {repr it}, got {repr r}")
  IO.println "typeOf pointer-to-integer cast: ok"

  -- 15. an integer cast to a pointer type (C11 6.3.2.3p5)
  match typeOf ptrCtx [] [] (.cast intPtr (.var "u")) with
  | .ok ty => if ty != intPtr then throw (IO.userError s!"typeOf integer-to-pointer cast: wrong type {repr ty}")
  | r => throw (IO.userError s!"typeOf integer-to-pointer cast: expected int *, got {repr r}")
  IO.println "typeOf integer-to-pointer cast: ok"

  -- 16. the address types come from the target: sizeof's own, a pointer
  -- difference's, and the two a pointer round-trips through, each wide
  -- enough for any address
  match typeOf ptrCtx [] [] (.sizeofExpr (.var "p")) with
  | .ok (.scalar it false) =>
    if it != x86_64.size then throw (IO.userError s!"typeOf sizeof: expected x86_64.size, got {repr it}")
  | r => throw (IO.userError s!"typeOf sizeof: expected x86_64.size, got {repr r}")
  match typeOf ptrCtx [] [] (.binop "-" (.var "p") (.var "q")) with
  | .ok (.scalar it false) =>
    if it != x86_64.ptrdiff then throw (IO.userError s!"typeOf p - q: expected x86_64.ptrdiff, got {repr it}")
  | r => throw (IO.userError s!"typeOf p - q: expected x86_64.ptrdiff, got {repr r}")
  for it in [x86_64.size, x86_64.uintptr, x86_64.ptrdiff, x86_64.intptr] do
    if it.width x86_64 != 64 then
      throw (IO.userError s!"address type {repr it} is not 64 bits wide")
  IO.println "typeOf address types from the target: ok"

  IO.println "all type checker tests passed"

-- ── literal differential test ─────────────────────────────────────────────────

-- Format Nat as hexadecimal digits (no prefix)
private partial def natToHexStr : Nat → String
  | 0 => "0"
  | n =>
    let rec go : Nat → String
      | 0 => ""
      | m =>
        let d := m % 16
        let c := if d < 10 then Char.ofNat ('0'.toNat + d)
                 else Char.ofNat ('a'.toNat + d - 10)
        go (m / 16) ++ String.singleton c
    go n

-- Format Nat as octal digits (no leading 0)
private partial def natToOctStr : Nat → String
  | 0 => "0"
  | n =>
    let rec go : Nat → String
      | 0 => ""
      | m => go (m / 8) ++ toString (m % 8)
    go n

-- Format a C literal from value + radix + suffix
private def cLitSpelling (v : Int) (r : LitRadix) (suf : String) : String :=
  let n := v.toNat
  match r with
  | .dec   => toString v ++ suf
  | .hex   => "0x" ++ natToHexStr n ++ suf
  | .oct   => (if n == 0 then "0" else "0" ++ natToOctStr n) ++ suf
  | .char_ => ""

-- Literal differential: for boundary values near 2^31/2^32/2^63/2^64, every
-- (value, radix, suffix) that literalType accepts, test three properties vs gcc/clang:
--   (i)   signedness: _Generic selects 1 for signed, 0 for unsigned
--   (ii)  shift by 33 (only for 64-bit types): (long long)((L) >> 33)
--   (iii) value fidelity: (long long)(L)
private def runLitDiffTest : IO Unit := do
  let boundaries : List Int := [
    2147483647,           -- INT_MAX  (2^31 - 1)
    2147483648,           -- 2^31
    2147483649,           -- 2^31 + 1
    4294967295,           -- UINT_MAX (2^32 - 1)
    4294967296,           -- 2^32
    9223372036854775807,  -- LLONG_MAX (2^63 - 1)
    9223372036854775808,  -- 2^63
    18446744073709551615  -- ULLONG_MAX (2^64 - 1)
  ]
  let radixes  : List LitRadix := [.dec, .hex, .oct]
  let suffixes : List String   := ["", "u", "U", "l", "L", "ul", "UL", "lu", "LU", "ll", "LL", "ull", "ULL"]
  let emp : Env := { scalars := ∅ }
  let mut cLines  : List String := []
  let mut expList : List String := []
  let mut skipCnt : Nat := 0

  for v in boundaries do
    for r in radixes do
      for suf in suffixes do
        match literalType x86_64 r suf v with
        | .none => skipCnt := skipCnt + 1
        | .some litTy =>
          let cLit := cLitSpelling v r suf
          -- (i) signedness: _Generic on -(L), maps each signed type to 1, unsigned to 0
          let expI := if litTy.signed then "1" else "0"
          let cLineI :=
            "  printf(\"%d\\n\", _Generic(-(" ++ cLit ++ "), " ++
            "int: 1, long: 1, long long: 1, " ++
            "unsigned int: 0, unsigned long: 0, unsigned long long: 0));"
          cLines := cLines ++ [cLineI]
          expList := expList ++ [expI]
          -- (ii) shift-right-33: only for 64-bit types (long / long long and their unsigned)
          let is64bit := litTy.rank == .long_ || litTy.rank == .longLong_
          if is64bit then
            let shiftExpr : CExpr :=
              .cast (.scalar ⟨true, .longLong_⟩ false)
                    (.binop ">>" (.intlit v r suf) (.intlit 33 .dec ""))
            match evalExpr Mem.empty emp shiftExpr with
            | .error _ | .ok (.ptr _ _) | .ok (.indet _ _) | .ok (.agg _ _) | .ok (.flt _ _) => skipCnt := skipCnt + 1
            | .ok (.int _ n) =>
              let cLineII :=
                "  { long long _sr = (long long)((" ++ cLit ++ ") >> 33); printf(\"%lld\\n\", _sr); }"
              cLines := cLines ++ [cLineII]
              expList := expList ++ [toString n]
          -- (iii) value fidelity: (long long)(L)
          let castExpr : CExpr :=
            .cast (.scalar ⟨true, .longLong_⟩ false) (.intlit v r suf)
          match evalExpr Mem.empty emp castExpr with
          | .error _ | .ok (.ptr _ _) | .ok (.indet _ _) | .ok (.agg _ _) | .ok (.flt _ _) => skipCnt := skipCnt + 1
          | .ok (.int _ n) =>
            let cLineIII := "  printf(\"%lld\\n\", (long long)(" ++ cLit ++ "));"
            cLines := cLines ++ [cLineIII]
            expList := expList ++ [toString n]

  runCompilerPair "literal-diff" "litdiff" cLines expList skipCnt

-- ── type-vs-eval consistency test ──────────────────────────────────────────────

-- Consistency: typeOf type == evalExpr IntType for arithmetic expressions;
-- declared return type == run-result IntType for every corpus/baseline input.
-- Part 1 (arithmetic differential expressions, int-only) was removed: it
-- only ever exercised int-op-int (every op here yields int for that pair
-- regardless of op), a case runOperatorTypeOracleTest already covers as one
-- of its 144 type pairs, checked against a compiler rather than itself.
private def runConsistencyTest : IO Unit := do
  let emp : Env := { scalars := ∅ }
  let ctx0 : TyCtx := { vars := [], funcs := [] }
  let mut cnt : Nat := 0

  -- Part 2: literal type consistency
  let litVals : List Int :=
    [0, 1, 127, 2147483647, 2147483648, 4294967295, 9223372036854775807]
  for lv in litVals do
    let e : CExpr := .intlit lv .dec ""
    match typeOf ctx0 [] [] e, evalExpr Mem.empty emp e with
    | .ok (.scalar tyChk _), .ok (.int tyEval _) =>
      if tyChk != tyEval then
        throw (IO.userError
          s!"consistency literal: type mismatch {lv}: typeOf={repr tyChk} eval={repr tyEval}")
      cnt := cnt + 1
    | _, _ => pure ()

  -- Part 3: corpus programs — declared return type matches run-result IntType
  let names ← corpusNames
  for name in names do
    let prog ← parseGolden name
    let vp ← ofExcept (fullPipeline prog |>.mapError (fun e => s!"consistency {name}: {repr e}"))
    -- the entry is the function the program is named for, as in its baseline
    let entry ← match vp.prog.functions.find? (·.name == name) with
      | some f => pure f
      | none   => throw (IO.userError s!"consistency {name}: no function {name}")
    -- a struct result is checked as a whole: the run returns that struct
    let retIntTy ← match entry.ret with
      | .scalar it _     => pure (some it)
      | .struct _ _ _ _  => pure none
      | other            => throw (IO.userError s!"consistency {name}: non-scalar return {repr other}")
    let baseline ← IO.FS.readFile s!"bench/baseline/{name}.txt"
    for line in baseline.splitOn "\n" do
      let line := line.trimAscii.toString
      if line.isEmpty || line.startsWith "#" then continue
      let cols := line.splitOn "\t"
      let inputStr := cols.head?.getD ""
      let tokens := (inputStr.split Char.isWhitespace).toList
                      |>.map (·.toString) |>.filter (!·.isEmpty)
      match parseArgsLocal entry.params tokens with
      | none => throw (IO.userError s!"consistency {name}: baseline input does not parse: {inputStr}")
      | some args =>
        match runProgram vp entry.name args 100000 with
        | .error e => throw (IO.userError s!"consistency {name}: {repr e} on input {inputStr}")
        | .ok (.done (.some (.agg tyRun _))) =>
          if tyRun != entry.ret then
            throw (IO.userError
              s!"consistency {name}: return type mismatch: run={repr tyRun} declared={repr entry.ret} input={inputStr}")
          cnt := cnt + 1
        | .ok (.done (.some (.int tyRun _))) =>
          if some tyRun != retIntTy then
            throw (IO.userError
              s!"consistency {name}: return type mismatch: run={repr tyRun} declared={repr retIntTy} input={inputStr}")
          cnt := cnt + 1
        | .ok _ => pure ()  -- void/trap/fuel: skip

  IO.println s!"consistency: {cnt} type agreements verified, 0 mismatches"

-- the traps a sanitizer label may correspond to (ADR 0018)
private def labelTraps : String → List Trap
  | "signed-integer-overflow" => [.signedOverflow, .divOverflow]
  | "invalid-shift-base" => [.badLeftShift]
  | "invalid-shift-exponent" => [.shiftOverflow]
  | "integer-divide-by-zero" => [.divByZero, .modByZero]
  -- the address sanitizer's heap labels (§5.15)
  | "heap-use-after-free" => [.deadDeref, .deadPtrUse]
  | "double-free" => [.doubleFree]
  | "bad-free" => [.invalidFree]
  | "heap-buffer-overflow" => [.oobDeref, .ptrArithOOB, .arrayArg]
  -- a block a goto left (§5.18)
  | "stack-use-after-scope" => [.deadDeref, .deadPtrUse]
  -- the library's copies and null arguments (§5.22)
  | "memcpy-param-overlap" | "strcpy-param-overlap" | "strncpy-param-overlap"
  | "strcat-param-overlap" | "strncat-param-overlap" => [.overlap]
  | "invalid-null-argument" => [.nullArg]
  -- a floating value out of an integer type's range (§5.23)
  | "float-cast-overflow" => [.floatRange]
  | _ => []

-- detection mode (ADR 0017) against the sanitizer builds: on every corpus
-- input the baselines record as defined, both modes give the same result;
-- on every input a sanitizer flags (bench/baseline/<name>.ub.txt), detection
-- mode traps with a trap the sanitizer's label allows, a program-level
-- program's vectors run as main
private def runDetectOracle : IO Unit := do
  let mut agree : Nat := 0
  let mut trapped : Nat := 0
  for name in ← corpusNames do
    let prog ← parseGolden name
    let vp ← ofExcept (fullPipeline prog |>.mapError (fun e => s!"detect {name}: {repr e}"))
    let some entry := vp.prog.functions.find? (·.name == name)
      | throw (IO.userError s!"detect {name}: no function {name}")
    let ubPath := s!"bench/baseline/{name}.ub.txt"
    let ubText ← if ← System.FilePath.pathExists ubPath then IO.FS.readFile ubPath else pure ""
    for (file, ub) in [(← IO.FS.readFile s!"bench/baseline/{name}.txt", false), (ubText, true)] do
      for line in file.splitOn "\n" do
        let line := line.trimAscii.toString
        if line.isEmpty || line.startsWith "#" then continue
        let inputStr := (line.splitOn "\t").head?.getD ""
        let tokens := (inputStr.split Char.isWhitespace).toList.map (·.toString) |>.filter (!·.isEmpty)
        let some args := parseArgsLocal entry.params tokens
          | throw (IO.userError s!"detect {name}: cannot parse input {inputStr}")
        let d ← ofExcept (runProgram vp entry.name args 100000 true |>.mapError (fun e => s!"detect {name}: {repr e}"))
        if ub then
          let label := ((line.splitOn "\t").getD 1 "").trimAscii.toString
          let .trapped t _ := d
            | throw (IO.userError s!"detect {name}: sanitizer-flagged input {inputStr} ran to {repr d}")
          if !(labelTraps label).contains t then
            throw (IO.userError s!"detect {name}: input {inputStr}: sanitizer says {label}, run trapped {repr t}")
          trapped := trapped + 1
        else
          let w ← ofExcept (runProgram vp entry.name args 100000 |>.mapError (fun e => s!"detect {name}: {repr e}"))
          if d != w then
            throw (IO.userError s!"detect {name}: defined input {inputStr}: detection {repr d}, defined {repr w}")
          agree := agree + 1
  -- program-level: each flagged vector run as main
  let mut vecs : Nat := 0
  for name in ← programNames do
    let ubPath := s!"bench/baseline/{name}.ub.txt"
    if !(← System.FilePath.pathExists ubPath) then continue
    let vp ← ofExcept (fullPipeline (← parseGolden name) |>.mapError (fun e => s!"detect {name}: {repr e}"))
    let some f := vp.prog.functions.find? (·.name == "main")
      | throw (IO.userError s!"detect {name}: no main")
    for line in (← IO.FS.readFile ubPath).splitOn "\n" do
      if line.isEmpty then continue
      let [path, label] := line.splitOn "\t"
        | throw (IO.userError s!"detect {name}: bad ub line {line}")
      let j ← ofExcept (Lean.Json.parse (← IO.FS.readFile path))
      let argv ← ofExcept (j.getObjValAs? (List String) "argv")
      let stdin ← ofExcept (j.getObjValAs? String "stdin")
      let c ← ofExcept (initConfig vp "main" (mainArgs f argv) true stdin.toUTF8.toList
        |>.mapError (fun e => s!"detect {name}: {path}: {repr e}"))
      let (_, r, _) := runObs c {} 100000
      let .trapped t _ := r
        | throw (IO.userError s!"detect {name}: sanitizer-flagged vector {path} ran to {repr r}")
      if !(labelTraps label).contains t then
        throw (IO.userError s!"detect {name}: {path}: sanitizer says {label}, run trapped {repr t}")
      vecs := vecs + 1
  IO.println s!"detect oracle: {agree} defined inputs agree in both modes, {trapped} sanitizer-flagged inputs trap, {vecs} sanitizer-flagged program vectors trap"

-- compiler-oracle test for result types: one C file that, for every ordered
-- pair of the 12 canonical integer types (144 pairs: 12×12 — bool, char,
-- schar, uchar, short, ushort, int, uint, long, ulong, llong, ullong, the
-- same set frontend/c_to_json.py and runFullMatrix use), declares variables
-- a and b of those types holding 1 and prints the _Generic-detected result
-- type of a op b for every op below (the same list runConsistencyTest's
-- Part 1 used before it was folded into this test) and of 1 ? a : b, plus,
-- per type, of -a, ~a and !a (36 more cases; 2592 + 144 + 36 = 2772 total).
-- gcc and clang must agree on every line; typeOf must match that compiler
-- ground truth for every binop, unop and ternary case (2736); evalExpr must
-- match it for every binop and unop case (2628) — not ?:, which the
-- elaborator lowers into a decl/ite rather than evaluating directly.
-- Regression test for: convType picking the common type by rank alone (long
-- and long long share a width on this target, so "can the signed type
-- represent all values of the unsigned type", C11 6.3.1.8, needs a width
-- check, not just a rank check); the shift result type being the promoted
-- left operand's type (C11 6.5.7p3); and <, <=, >, >=, ==, !=, &&, || and !
-- always having type int (C11 6.5.8p6, 6.5.9p3, 6.5.13p3, 6.5.14p3,
-- 6.5.3.3p5) regardless of their operands' type.
private def oracleBinops : List String :=
  ["+", "-", "*", "/", "%", "<", "<=", ">", ">=", "==", "!=", "&", "|", "^", "<<", ">>", "&&", "||"]

-- print expr's _Generic-detected type; every op below always yields a result
-- of rank ≥ int, so these six alternatives are always exhaustive
private def genericTypePrint (expr : String) : String :=
  "printf(\"%s\\n\", _Generic((" ++ expr ++ "), " ++
  "int: \"int\", unsigned int: \"unsigned int\", long: \"long\", " ++
  "unsigned long: \"unsigned long\", long long: \"long long\", " ++
  -- float and double for runFltMatrix
  "float: \"float\", double: \"double\", " ++
  "unsigned long long: \"unsigned long long\"));"

private def runOperatorTypeOracleTest : IO Unit := do
  let allTypes : List IntType :=
    [ ⟨false, .bool_⟩,  ⟨true,  .plainChar_⟩,
      ⟨true,  .char_⟩,  ⟨false, .char_⟩,
      ⟨true,  .short_⟩, ⟨false, .short_⟩,
      ⟨true,  .int_⟩,   ⟨false, .int_⟩,
      ⟨true,  .long_⟩,  ⟨false, .long_⟩,
      ⟨true,  .longLong_⟩, ⟨false, .longLong_⟩ ]
  -- cases, built in lockstep with cLines: tag "bin"/"tern"/"un"; tyB and op
  -- are unused (tyA repeated, op "?:") for the "tern"/"un" tags respectively
  let mut cLines : List String := []
  let mut cases  : List (String × IntType × IntType × String) := []
  for tyA in allTypes do
    for tyB in allTypes do
      let decl := s!"{cTypeName tyA} a={cLiteralFor tyA 1}; {cTypeName tyB} b={cLiteralFor tyB 1};"
      for op in oracleBinops do
        cLines := cLines ++ ["  { " ++ decl ++ " " ++ genericTypePrint s!"a {op} b" ++ " }"]
        cases  := cases ++ [("bin", tyA, tyB, op)]
      cLines := cLines ++ ["  { " ++ decl ++ " " ++ genericTypePrint "1 ? a : b" ++ " }"]
      cases  := cases ++ [("tern", tyA, tyB, "?:")]
  for ty in allTypes do
    let decl := s!"{cTypeName ty} a={cLiteralFor ty 1};"
    for op in (["-", "~", "!"] : List String) do
      cLines := cLines ++ ["  { " ++ decl ++ " " ++ genericTypePrint s!"{op}a" ++ " }"]
      cases  := cases ++ [("un", ty, ty, op)]

  let cSrc :=
    "#include <stdio.h>\n#include <stdint.h>\nint main(void) {\n" ++
    String.join (cLines.map (· ++ "\n")) ++
    "  return 0;\n}\n"
  let tmpDir := "/tmp/lean_operator_type_oracle"
  let _ ← IO.Process.output { cmd := "mkdir", args := #["-p", tmpDir] }
  IO.FS.writeFile s!"{tmpDir}/t.c" cSrc
  -- gcc: -Wno-error=bool-operation for ~ on _Bool, the same relaxation
  -- runBoolIncDecDiffTest uses; clang has no equivalent warning
  let compilers : List (String × String × Array String) := [
    ("/usr/bin/gcc", "gcc",
      #["-std=c11", "-Wall", "-Wextra", "-Werror", "-Wno-error=bool-operation", "-O0"]),
    ("/usr/bin/clang", "clang",
      #["-std=c11", "-Wall", "-Wextra", "-Werror", "-O0"]) ]
  let mut outs : List (String × List String) := []
  for (compilerPath, compilerName, flags) in compilers do
    if !(← System.FilePath.pathExists compilerPath) then
      throw (IO.userError s!"operator type oracle: compiler not found: {compilerPath}")
    let binFile := s!"{tmpDir}/t_{compilerName}"
    let cc ← IO.Process.output { cmd := compilerPath, args := flags ++ #["-o", binFile, s!"{tmpDir}/t.c"] }
    if cc.exitCode != 0 then
      throw (IO.userError s!"operator type oracle: {compilerName} compile failed:\n{cc.stderr}")
    let run ← IO.Process.output { cmd := binFile, args := #[] }
    if run.exitCode != 0 then
      throw (IO.userError s!"operator type oracle: {compilerName} run failed")
    let lines := run.stdout.splitOn "\n" |>.filter (!·.isEmpty)
    if lines.length != cLines.length then
      throw (IO.userError
        s!"operator type oracle: {compilerName}: got {lines.length} lines, expected {cLines.length}")
    outs := outs ++ [(compilerName, lines)]
  let gccLines   := (outs.find? (fun p => p.1 == "gcc")).map (·.2)   |>.getD []
  let clangLines := (outs.find? (fun p => p.1 == "clang")).map (·.2) |>.getD []
  let mut agreeMismatch : Nat := 0
  for (g, c) in gccLines.zip clangLines do
    if g != c then agreeMismatch := agreeMismatch + 1
  if agreeMismatch > 0 then
    throw (IO.userError s!"operator type oracle: gcc/clang disagree on {agreeMismatch} of {cLines.length} cases")

  let ctx (tyA tyB : IntType) : TyCtx :=
    { vars := [("a", .scalar tyA false), ("b", .scalar tyB false)], funcs := [] }
  let env (tyA tyB : IntType) : Env :=
    { scalars := Std.HashMap.ofList [("a", .some (mkVal tyA 1)), ("b", .some (mkVal tyB 1))] }
  let mut typeOfMismatch : Nat := 0
  let mut evalMismatch   : Nat := 0
  let mut typeOfChecked  : Nat := 0
  let mut evalChecked    : Nat := 0
  for ((tag, tyA, tyB, op), compilerTy) in cases.zip gccLines do
    let e : CExpr := match tag with
      | "bin"  => .binop op (.var "a") (.var "b")
      | "tern" => .ternary (.intlit 1 .dec "") (.var "a") (.var "b")
      | _      => .unop op (.var "a")
    match typeOf (ctx tyA tyB) [] [] e with
    | .ok (.scalar tyChk _) => do
        typeOfChecked := typeOfChecked + 1
        if cTypeName tyChk != compilerTy then
          typeOfMismatch := typeOfMismatch + 1
          IO.eprintln
            s!"typeOf mismatch: {tag} {cTypeName tyA} {op} {cTypeName tyB}: typeOf={cTypeName tyChk} compiler={compilerTy}"
    | r => throw (IO.userError s!"operator type oracle: typeOf error on {tag} {op}: {repr r}")
    if tag != "tern" then
      match evalExpr Mem.empty (env tyA tyB) e with
      | .ok (.int tyEval _) => do
          evalChecked := evalChecked + 1
          if cTypeName tyEval != compilerTy then
            evalMismatch := evalMismatch + 1
            IO.eprintln
              s!"evalExpr mismatch: {tag} {cTypeName tyA} {op} {cTypeName tyB}: eval={cTypeName tyEval} compiler={compilerTy}"
      | r => throw (IO.userError s!"operator type oracle: evalExpr error on {tag} {op}: {repr r}")
  if typeOfMismatch > 0 || evalMismatch > 0 then
    throw (IO.userError
      s!"operator type oracle: {typeOfMismatch} typeOf mismatches, {evalMismatch} evalExpr mismatches")
  IO.println
    s!"operator type oracle: {cLines.length} cases ({gccLines.length} gcc/clang agree), \
       typeOf {typeOfChecked} checked 0 mismatches, evalExpr {evalChecked} checked 0 mismatches"

-- the floating operator and conversion matrix: every operator and
-- conversion on each type's special values, evaluated by evalExpr in
-- defined mode, as gcc and clang give the result's bits or value at -O0,
-- each operand read from a volatile object set from its bits by memcpy,
-- but for the rows clangVals and gccVals list; detection mode gives the same but
-- floatRange, on exactly the rows clang's float-cast-overflow check
-- reports; each result type as _Generic gives it
private def runFltMatrix : IO Unit := do
  let t0 ← IO.monoMsNow
  let hex (d : Bool) (b : Nat) : String :=
    String.ofList ((Nat.toDigits 16 (b + 2 ^ (if d then 64 else 32))).drop 1)
  -- each zero and infinity, quiet NaNs with payloads 1 and the largest,
  -- the least and greatest subnormal and normal, 1 and its neighbours,
  -- then integers as the type rounds them
  let vals (d : Bool) : List Nat :=
    let (mw, ew) : Nat × Nat := if d then (52, 11) else (23, 8)
    let (s, inf, q, one) := (2 ^ (mw + ew), (2 ^ ew - 1) * 2 ^ mw, 2 ^ (mw - 1), (2 ^ (ew - 1) - 1) * 2 ^ mw)
    [0, s, inf, s + inf, inf + q + 1, inf + 2 ^ mw - 1, s + inf + q + 1, s + inf + 2 ^ mw - 1,
      1, 2 ^ mw - 1, 2 ^ mw, inf - 1, one - 1, one, one + 1] ++
    ([2 ^ 31, -2 ^ 31, 2 ^ 63, -2 ^ 63, 2 ^ 53 + 1, 2 ^ 53 - 1, 2 ^ 24 + 1, 2 ^ 24 - 1] : List Int).map (intToFlt d)
  let ints : List IntType :=
    [ ⟨false, .bool_⟩,  ⟨true,  .plainChar_⟩,
      ⟨true,  .char_⟩,  ⟨false, .char_⟩,
      ⟨true,  .short_⟩, ⟨false, .short_⟩,
      ⟨true,  .int_⟩,   ⟨false, .int_⟩,
      ⟨true,  .long_⟩,  ⟨false, .long_⟩,
      ⟨true,  .longLong_⟩, ⟨false, .longLong_⟩ ]
  -- buildPairTest's boundary lists
  let bounds (it : IntType) : List Int :=
    let mx := it.maxVal x86_64
    if it.rank == .bool_ then [0, 1]
    else if it.signed then [it.minVal x86_64, -1, 0, 1, mx] else [0, 1, mx / 2, mx / 2 + 1, mx]
  let ty (d : Bool) : String := if d then "double" else "float"
  let obj (d : Bool) (x : String) : String := (if d then "d" else "f") ++ x
  let set (d : Bool) (x : String) (b : Nat) : String :=
    s!"s{obj d ""}(&{obj d x}, 0x{hex d b}{if d then "ull" else "u"}); "
  -- key, operands, expression, the C setting the operands, the C expression
  let mut cases : Array (String × List (String × Value) × CExpr × String × String) := #[]
  let a : CExpr := .var "a"
  let b : CExpr := .var "b"
  for d in [false, true] do
    for x in vals d do
      for y in vals d do
        for op in ["+", "-", "*", "/", "<", "<=", ">", ">=", "==", "!="] do
          cases := cases.push (s!"{hex d x} {op} {hex d y}", [("a", .flt d x), ("b", .flt d y)],
            .binop op a b, set d "a" x ++ set d "b" y, s!"{obj d "a"} {op} {obj d "b"}")
      for op in ["-", "+", "!"] do
        cases := cases.push (s!"{op}{hex d x}", [("a", .flt d x)], .unop op a, set d "a" x, s!"{op}{obj d "a"}")
      for it in ints do
        cases := cases.push (s!"({cTypeName it}){hex d x}", [("a", .flt d x)], .cast (.scalar it false) a,
          set d "a" x, s!"({cTypeName it}){obj d "a"}")
      cases := cases.push (s!"({ty !d}){hex d x}", [("a", .flt d x)], .cast (.float (!d) false) a,
        set d "a" x, s!"({ty !d}){obj d "a"}")
  for x in vals false do
    for y in vals true do
      for op in ["+", "<"] do
        cases := cases.push (s!"{hex false x} {op} {hex true y}", [("a", .flt false x), ("b", .flt true y)],
          .binop op a b, set false "a" x ++ set true "b" y, s!"fa {op} db")
        cases := cases.push (s!"{hex true y} {op} {hex false x}", [("a", .flt true y), ("b", .flt false x)],
          .binop op a b, set true "a" y ++ set false "b" x, s!"da {op} fb")
  for it in ints do
    for n in bounds it do
      for d in [false, true] do
        cases := cases.push (s!"({ty d})({cTypeName it}){n}", [("a", mkVal it n)], .cast (.float d false) a,
          s!"volatile {cTypeName it} a = {cLiteralFor it n}; ", s!"({ty d})a")
  -- each case in both modes: the defined one's result, printed as the C
  -- prints it, and the cases detection mode traps floatRange on
  let mut got : Array String := #[]
  let mut lines : Array String := #[]
  let mut traps : List Nat := []
  for ((key, vs, e, pre, ce), i) in cases.toList.zipIdx do
    let env (det : Bool) : Env := { scalars := Std.HashMap.ofList (vs.map fun (n, v) => (n, some v)), detect := det }
    let v ← match evalExpr Mem.empty (env false) e with
      | .ok v => pure v
      | .error t => throw (IO.userError s!"float matrix: {key}: {repr t}")
    match evalExpr Mem.empty (env true) e with
    | .error .floatRange => traps := traps ++ [i]
    | r => if r.toOption != some v then throw (IO.userError s!"float matrix: {key}: detection mode gives {repr r}")
    let (p, s) ← match v with
      | .flt d x => pure (s!"p{obj d ""}", hex d x)
      | .int it n => pure (if it.signed then "pi" else "pu", toString n)
      | _ => throw (IO.userError s!"float matrix: {key}: {repr v}")
    got := got.push s
    lines := lines.push s!"  \{ {pre}{p}({ce}); }"
  -- where clang's -O0 differs from gcc's, the semantics following gcc:
  -- unsigned long and unsigned long long of +inf and of the greatest
  -- finite value are 2^63, gcc's 0
  let clangVals : List (String × String) := ["7f800000", "7f7fffff", "7ff0000000000000",
    "7fefffffffffffff"].flatMap fun x =>
      ["unsigned long", "unsigned long long"].map fun t => (s!"({t}){x}", "9223372036854775808")
  -- where gcc's -O0 differs, the semantics following clang: of a double
  -- NaN plus a float NaN, gcc keeps the float's, widened, clang the left
  let nans (d : Bool) := (vals d).filter (fltNaN d)
  let gccVals : List (String × String) := (nans true).flatMap fun y =>
    (nans false).map fun x => (s!"{hex true y} + {hex false x}", hex true (fltToFlt false true x))
  let hdr := ["#include <stdio.h>", "#include <stdint.h>", "#include <string.h>",
    "static volatile float fa, fb;", "static volatile double da, db;",
    "static void sf(volatile float *p, unsigned u) { float t; memcpy(&t, &u, 4); *p = t; }",
    "static void sd(volatile double *p, unsigned long long u) { double t; memcpy(&t, &u, 8); *p = t; }",
    "static void pf(float r) { unsigned u; memcpy(&u, &r, 4); printf(\"%08x\\n\", u); }",
    "static void pd(double r) { unsigned long long u; memcpy(&u, &r, 8); printf(\"%016llx\\n\", u); }",
    "static void pi(long long r) { printf(\"%lld\\n\", r); }",
    "static void pu(unsigned long long r) { printf(\"%llu\\n\", r); }",
    "int main(void) {"]
  let tmpDir := "/tmp/lean_fltmatrix_diff"
  IO.FS.createDirAll tmpDir
  IO.FS.writeFile s!"{tmpDir}/t.c" (String.join ((hdr ++ lines.toList ++ ["  return 0;", "}"]).map (· ++ "\n")))
  let keys := cases.toList.map (·.1)
  let mut divs : List String := []
  -- the sanitizer build: float-cast-overflow, recovering, so every row runs
  for (cc, name, san) in [("/usr/bin/gcc", "gcc", false), ("/usr/bin/clang", "clang", false),
      ("/usr/bin/clang", "clang-fco", true)] do
    let bin := s!"{tmpDir}/t_{name}"
    let fl := if san then #["-fsanitize=float-cast-overflow", "-fsanitize-recover=float-cast-overflow"] else #[]
    let c ← IO.Process.output { cmd := cc, args := #["-std=c11", "-Wall", "-Wextra", "-Werror", "-O0"] ++ fl ++
      #["-o", bin, s!"{tmpDir}/t.c"] }
    if c.exitCode != 0 then throw (IO.userError s!"float matrix: {name} compile failed:\n{c.stderr}")
    let r ← IO.Process.output { cmd := bin, args := #[] }
    let out := r.stdout.splitOn "\n" |>.filter (!·.isEmpty)
    if r.exitCode != 0 || out.length != got.size then
      throw (IO.userError s!"float matrix: {name}: exit {r.exitCode}, {out.length} lines, not {got.size}")
    if san then
      -- each report's source line, against the rows detection mode traps
      let rep := (r.stderr.splitOn "\n").filterMap fun l =>
        if (l.splitOn "runtime error:").length < 2 then none else ((l.splitOn ":").getD 1 "").toNat?
      let want := traps.map (· + hdr.length + 1)
      for l in rep do
        if !want.contains l then divs := divs ++ [s!"{name}: reports line {l}, row {keys.getD (l - hdr.length - 1) "?"}"]
      for l in want do
        if !rep.contains l then divs := divs ++ [s!"{name}: no report for row {keys.getD (l - hdr.length - 1) "?"}"]
      if rep.length != want.length then
        divs := divs ++ [s!"{name}: {rep.length} reports, {want.length} out-of-range rows"]
    else
      for (k, o, g) in keys.zip (out.zip got.toList) do
        let w := ((if name == "clang" then clangVals else gccVals).lookup k).getD g
        if o != w then divs := divs ++ [s!"{name}: {k}: expected {w} got {o}"]
  for (k, v) in clangVals ++ gccVals do
    if (keys.zip got.toList).lookup k == some v then
      divs := divs ++ [s!"{k}: the listed value is the semantics' too"]
  for x in divs do IO.eprintln s!"float matrix: {x}"
  if !divs.isEmpty then throw (IO.userError s!"float matrix: {divs.length} divergences")
  -- result types: every ordered pair with a floating type under + - * / <
  -- == and ?:, as _Generic gives them and typeOf
  let tys : List CType := ints.map (.scalar · false) ++ [.float false false, .float true false]
  let tn : CType → String
    | .scalar it _ => cTypeName it
    | .float d _   => ty d
    | _            => "?"
  let mut tl : List String := []
  let mut te : List String := []
  for ta in tys do
    for tb in tys do
      if !(ta matches .float ..) && !(tb matches .float ..) then continue
      let ctx : TyCtx := { vars := [("a", ta), ("b", tb)], funcs := [] }
      for op in ["+", "-", "*", "/", "<", "==", "?:"] do
        let (e, ce) := if op == "?:" then (CExpr.ternary (.intlit 1 .dec "") a b, "1 ? a : b")
          else (.binop op a b, s!"a {op} b")
        match typeOf ctx [] [] e with
        | .ok t => te := te ++ [tn t]
        | .error err => throw (IO.userError s!"float matrix: typeOf {tn ta} {op} {tn tb}: {repr err}")
        tl := tl ++ [s!"  \{ {tn ta} a = 1; {tn tb} b = 1; {genericTypePrint ce} }"]
  runCompilerPair "float matrix types" "fltmatrix_types" tl te 0
  IO.println s!"float matrix: {cases.size} cases, {traps.length} out of range, {tl.length} result types, {(← IO.monoMsNow) - t0} ms"
  IO.println "float matrix: every operator and conversion on float and double special values as gcc and clang give their bits and result types, at zero divergence; each out-of-range conversion floatRange in detection mode and reported by clang's float-cast-overflow check"

-- math.h's constants and classification macros (tests/locations/fltclass.c):
-- every case in both modes as gcc and clang give it at -O0 and -O2, each
-- with its own math.h, through a driver printing every case, a
-- classification as a truth value, isinf's sign and the rest as they are;
-- the elaborated render compiles and its re-parse gives the same results;
-- the rejections, each for its reason
private def runFltClass : IO Unit := do
  let src ← IO.FS.readFile "tests/locations/fltclass.c"
  let load (path : String) : IO ValidatedProgram := do
    let fe ← IO.Process.output { cmd := "python3", args := #["frontend/c_to_json.py", path] }
    if fe.exitCode != 0 then throw (IO.userError s!"fltclass: {path}: {fe.stderr}")
    let prog : CProgram ← ofExcept (do (Lean.fromJson? (← Lean.Json.parse fe.stdout) : Except String CProgram))
    ofExcept (fullPipeline prog |>.mapError (fun e => s!"fltclass: {path}: {repr e}"))
  let vp ← load "tests/locations/fltclass.c"
  -- fcls and dcls: macro k % 4 of value k / 4, isinf's at 1
  let rows : List (String × Int) := [("fcls", 64), ("dcls", 64), ("consts", 15), ("statics", 15), ("once", 6)].flatMap
    fun (fn, n) => (List.range n).map fun k => (fn, Int.ofNat k)
  let truth : String × Int → Bool := fun (fn, k) => (fn == "fcls" || fn == "dcls") && k % 4 != 1
  let vals (vp : ValidatedProgram) : IO (List Int) := rows.mapM fun (fn, k) => do
    let r := runProgram vp fn [.scalar (vi32 k)] 100000
    if (runProgram vp fn [.scalar (vi32 k)] 100000 true).toOption != r.toOption then
      throw (IO.userError s!"fltclass: {fn}({k}): the two modes differ")
    match r with
    | .ok (.done (some (.int _ v))) => return v
    | r => throw (IO.userError s!"fltclass: {fn}({k}): {repr r}")
  let got ← vals vp
  -- by hand: HUGE_VAL, INFINITY, NAN, -INFINITY and (double)NAN, the same
  -- in statics, and a true classification 1, isinf of -inf -1
  let bits : List Int := [0x7ff0000000000000, 0x7f800000, 0x7fc00000, 0xff800000, 0x7ff8000000000000]
  for (row, v) in (bits.zipIdx.flatMap fun (b, i) =>
      [(("consts", Int.ofNat i), b), (("consts", Int.ofNat i + 6), b)]) ++
      ["fcls", "dcls"].flatMap fun fn =>
        -- the infinities, then a quiet and a signaling NaN, the second negative
        ([0, 1, 0, 0, 0, -1, 0, 1, 1, 0, 0, 0, 1, 0, 0, 1, 1, 0, 0, 0, 1, 0, 0, 1] : List Int).zipIdx.map
          fun (v, i) => ((fn, Int.ofNat i + 40), v) do
    if (rows.zip got).lookup row != some v then
      throw (IO.userError s!"fltclass: {row}: {(rows.zip got).lookup row}, not {v}")
  let want := (rows.zip got).map fun (row, v) => toString (if truth row && v != 0 then 1 else v)
  let calls := rows.map fun (fn, k) =>
    s!"    printf(\"{if fn == "consts" then "%llu" else "%d"}\\n\", {fn}({k}){if truth (fn, k) then " != 0" else ""});\n"
  let tmpDir := "/tmp/lean_fltclass_diff"
  IO.FS.createDirAll tmpDir
  IO.FS.writeFile s!"{tmpDir}/t.c" ("#include <stdio.h>\n" ++ src ++ "\nint main(void) {\n" ++
    String.join calls ++ "    return 0;\n}\n")
  for cc in ["gcc", "clang"] do
    for opt in ["-O0", "-O2"] do
      let bin := s!"{tmpDir}/t_{cc}{opt}"
      let c ← IO.Process.output { cmd := s!"/usr/bin/{cc}", args := #["-std=c11", "-Wall", "-Wextra", "-Werror", opt,
        "-o", bin, s!"{tmpDir}/t.c"] }
      if c.exitCode != 0 then throw (IO.userError s!"fltclass: {cc} {opt} compile failed:\n{c.stderr}")
      let r ← IO.Process.output { cmd := bin, args := #[] }
      let out := r.stdout.splitOn "\n" |>.filter (!·.isEmpty)
      if r.exitCode != 0 || out != want then
        let diff := ((rows.zip (out.zip want)).filter fun (_, o, w) => o != w).take 20
        throw (IO.userError s!"fltclass: {cc} {opt} differs at {diff}")
  -- with translation_validate.sh's flags
  let rpath := "/tmp/lean_fltclass_render.c"
  IO.FS.writeFile rpath (render vp.prog)
  let cc ← IO.Process.output { cmd := "gcc", args := #["-std=c11", "-Wall", "-Wextra", "-Werror",
    "-Wno-unused-variable", "-c", rpath, "-o", "/tmp/lean_fltclass_render.o"] }
  if cc.exitCode != 0 then throw (IO.userError s!"fltclass: rendered program does not compile: {cc.stderr}")
  let again ← vals (← load rpath)
  if again != got then throw (IO.userError s!"fltclass: the render's re-parse gives {again}, not {got}")
  -- an indeterminate operand gives an indeterminate result
  for op in ["__builtin_isnan", "__builtin_isinf_sign", "__builtin_isfinite", "__builtin_signbit"] do
    for d in [false, true] do
      let env : Env := { scalars := Std.HashMap.ofList [("a", some (.indet (.float d false) .auto))] }
      match evalExpr Mem.empty env (.unop op (.var "a")) with
      | .ok (.indet (.scalar ⟨true, .int_⟩ false) _) => pure ()
      | r => throw (IO.userError s!"fltclass: {op} of an indeterminate value: {repr r}")
  let path := "/tmp/lean_fltclass.c"
  let pipe (src : String) : IO (Except String ValidatedProgram) := do
    IO.FS.writeFile path ("#include <math.h>\n" ++ src ++ "\n")
    let fe ← IO.Process.output { cmd := "python3", args := #["frontend/c_to_json.py", path] }
    if fe.exitCode != 0 then return .error fe.stderr
    match (do (Lean.fromJson? (← Lean.Json.parse fe.stdout) : Except String CProgram)) with
    | .error e => return .error e
    | .ok prog => return fullPipeline prog |>.mapError fun
        | .typeError _ (.BadOperands o _ _) => s!"BadOperands \"{o}\""
        | e => toString (repr e)
  -- the call lifted to a temporary, the operator over it
  let pvp ← IO.ofExcept (← pipe "double g(void) { return 1; }\nint f(void) { return isnan(g()); }")
  let body := ((pvp.prog.functions.find? (·.name == "f")).map (·.body.map stripLocs)).getD []
  let lifted := match body with
    | [.decl t (.float true false) (some (.call "g" [])), .ret (some (.unop "__builtin_isnan" (.var t')))] => t == t'
    | _ => false
  if !lifted || !coreNF pvp.prog then throw (IO.userError s!"fltclass: isnan(g()) elaborates to {repr body}")
  for (src, want) in [
      ("int f(void) { return isnan(1); }", "BadOperands \"__builtin_isnan\""),
      ("int f(double *p) { return isnan(p); }", "BadOperands \"__builtin_isnan\""),
      ("int f(double *p) { return isinf(p); }", "BadOperands \"__builtin_isinf_sign\""),
      ("int f(char c) { return isfinite(c); }", "BadOperands \"__builtin_isfinite\""),
      ("int f(int i) { return signbit(i); }", "BadOperands \"__builtin_signbit\""),
      -- 6.6p6: not an integer constant expression
      ("int f(int k) { switch (k) { case isnan(1.0): return 1; } return 0; }", "NotConstant"),
      -- 6.7.6.2p4: so this length's array is a variable length one
      ("int a[isfinite(1.0)]; int f(void) { return sizeof a; }", "RejectVLA"),
      ("_Static_assert(signbit(-1.0), \"x\"); int f(void) { return 0; }", "NotConstant"),
      ("static int i = INFINITY; int f(void) { return i; }", "NotConstantInit \"i\"")] do
    let v ← match ← pipe src with
      | .error e => pure e
      | .ok _ => pure "accepted"
    if (v.splitOn want).length < 2 then throw (IO.userError s!"fltclass: {src}: expected {want}, got {v}")
  IO.println "float classes: isnan, isinf, isfinite and signbit on every class of float and double value, and the bits of HUGE_VAL, INFINITY and NAN, as gcc and clang give them, at run time and in static initializers; an operand evaluated once; an integer or pointer operand and a use in an integer constant expression rejected, each for its reason"

-- a call of one of math.h's exact functions: its number in the fixture's c
-- and its operands' bits, those it does not take 0
private abbrev MathCall := Nat × Nat × Nat × Nat

-- runFltMath's calls: those by hand, each with its result's bits and errno,
-- and the rest
private def dblMathRows : List (MathCall × Nat × Nat) × List MathCall := Id.run do
  let sgn : Nat := 2 ^ 63
  -- 2^e, e from -1022 to 1023
  let exp2 (e : Int) : Nat := (e + 1023).toNat * 2 ^ 52
  -- each zero, the least and greatest subnormal and normal, 0.5, 2^51, 2^52
  -- and 2^53 with their neighbours, 1.5, 2.5, infinity, then quiet and
  -- signaling NaNs with payloads; and all negated
  let (inf, qnan, snan) : Nat × Nat × Nat := (0x7ff0000000000000, 0x7ff8000000000123, 0x7ff0000000000456)
  let pos : List Nat := [0, 1, 2 ^ 52 - 1, 2 ^ 52, inf - 1] ++
    ([-1, 51, 52, 53].flatMap fun e => [exp2 e - 1, exp2 e, exp2 e + 1]) ++
    [0x3ff8000000000000, 0x4004000000000000, inf, qnan, snan, 0x7fffffffffffffff]
  -- bit patterns from a fixed seed, each the high halves of two draws
  let mut s : UInt64 := 0x666c746d617468
  let mut draws : Array Nat := #[]
  for _ in List.range 24000 do
    let a := lcgStep s
    s := lcgStep a
    draws := draws.push ((a >>> 32).toNat * 2 ^ 32 + (s >>> 32).toNat)
  let drawn := draws
  let d (i : Nat) : Nat := drawn.getD i 0
  -- n with exponent e, its sign and fraction kept
  let scaled (n : Nat) (e : Int) : Nat := n / sgn * sgn + exp2 e + n % 2 ^ 52
  let ones := pos ++ pos.map (· + sgn) ++ (List.range 2000).map d
  let two : List Nat := pos ++ [0, 1, exp2 (-1), 0x3ff8000000000000, exp2 53 + 1, inf - 1, inf, qnan + 1, snan + 1].map (· + sgn)
  -- fmod: any bits, and x some 2000 binades above y
  let mods := (two.flatMap fun x => two.map fun y => (x, y)) ++ (List.range 2000).map fun i =>
    let (x, y, n) := (d (2000 + 3 * i), d (2001 + 3 * i), d (2002 + 3 * i))
    if i % 2 == 0 then (x, y) else (scaled x (1023 - (n % 47 : Nat)), scaled y (-1022 + (n / 64 % 47 : Nat)))
  let three : List Nat := [0, sgn, inf, sgn + inf, qnan, sgn + snan, exp2 0, sgn + exp2 0, exp2 0 + 1, 1, sgn + 1,
    2 ^ 52, inf - 1, sgn + inf - 1]
  let fmas := (three.flatMap fun x => three.flatMap fun y => three.map fun z => (x, y, z)) ++
    (List.range 4000).map fun i =>
      let (x, y, z, n) := (d (8000 + 4 * i), d (8001 + 4 * i), d (8002 + 4 * i), d (8003 + 4 * i))
      let (ex, ey) : Int × Int := ((n % 601 : Nat) - 300, (n / 1024 % 601 : Nat) - 300)
      let (x', y') := (scaled x ex, scaled y ey)
      let k := n / 2 ^ 32
      match i % 5 with
      -- any bits, or z about the product
      | 0 => if i % 2 == 0 then (x, y, z) else (x', y', scaled z (ex + ey + (k % 110 : Nat) - 55))
      -- z the rounded product negated, or beside it: the sum cancels
      | 1 => (x', y', (-(Float.ofBits (.ofNat x') * Float.ofBits (.ofNat y'))).toBits.toNat + k % 2)
      -- odd 27-bit factors, most products 54 bits, halfway between two
      -- doubles, which a z far below decides
      | 2 =>
        let odd (b : Nat) : Nat := exp2 0 + (b % 2 ^ 25 * 2 + 1) * 2 ^ 26
        (odd x, sgn * (n % 2) + odd y, scaled z (-60 - (k % 900 : Nat)))
      -- a product within a bit of half of z's last place
      | 3 => (exp2 (-53) + n % 3, exp2 0 - 1 + n / 8 % 3, scaled z 0)
      -- subnormal and overflowing results
      | _ =>
        if k % 2 == 0 then (x', scaled y (max (-1022) (-1022 - ex - (k / 2 % 56 : Nat))), z / sgn * sgn + z % 2 ^ (k / 256 % 53))
        else (x', scaled y (min 1023 (1023 - ex - (k / 2 % 2 : Nat))), scaled z (1023 - (k / 256 % 60 : Nat)))
  -- by hand: op and operands, the result, errno
  let bad := sgn + inf + 2 ^ 51
  let hand : List (MathCall × Nat × Nat) := [
    ((7, exp2 0 + 1, exp2 0 + 1, sgn + exp2 0 + 2), exp2 (-104), 0),
    ((1, exp2 1, 0, 0), 0x3ff6a09e667f3bcd, 0), ((5, exp2 (-1) - 1, 0, 0), 0, 0),
    ((6, 0xc018000000000000, 0x4008000000000000, 0), sgn, 0), ((3, sgn + exp2 (-1), 0, 0), sgn, 0),
    ((1, sgn + exp2 0, 0, 0), bad, 33), ((1, sgn, 0, 0), sgn, 0), ((6, exp2 0, 0, 0), bad, 33),
    ((7, inf, 0, qnan), qnan, 0), ((7, inf, 0, 0), bad, 0), ((0, sgn + snan, 0, 0), snan, 0),
    ((2, sgn + snan, 0, 0), sgn + snan + 2 ^ 51, 0)]
  return (hand, ((List.range 6).flatMap fun op => ones.map fun x => (op, x, 0, 0)) ++
    mods.map (fun (x, y) => (6, x, y, 0)) ++ fmas.map (7, ·))

-- math.h's exact functions in one type, by its fixture: c's bits and errno
-- on every row, in both modes, as gcc and clang give them at -O0 and -O2,
-- gcc -O2's other NaNs listed by name; f's cases; order notes; the render
private def checkFltMath (dbl : Bool) (hand : List (MathCall × Nat × Nat)) (others : List MathCall)
    (cases : List (Int × Int)) : IO Unit := do
  let t0 ← IO.monoMsNow
  -- the float functions' names end in f, and so does their fixture's
  let f := if dbl then "" else "f"
  let fix := "fltmath" ++ f
  let path := s!"tests/locations/{fix}.c"
  let src ← IO.FS.readFile path
  let fe ← IO.Process.output { cmd := "python3", args := #["frontend/c_to_json.py", path] }
  if fe.exitCode != 0 then throw (IO.userError s!"{fix}: {fe.stderr}")
  let prog : CProgram ← ofExcept (do (Lean.fromJson? (← Lean.Json.parse fe.stdout) : Except String CProgram))
  let vp ← ofExcept (fullPipeline prog |>.mapError (fun e => s!"{fix}: {repr e}"))
  let rows := hand.map (·.1) ++ others
  let digits := if dbl then 16 else 8
  let hex (n : Nat) : String := String.ofList ((Nat.toDigits 16 (n + 16 ^ digits)).drop 1)
  let names := ["fabs", "sqrt", "floor", "ceil", "trunc", "round", "fmod", "fma"].map (· ++ f)
  let key : MathCall → String := fun (op, x, y, z) =>
    " ".intercalate (names.getD op "" :: ([x, y, z].take (if op < 6 then 1 else op - 4)).map hex)
  -- c's line for a row, the same in both modes
  let run (r : MathCall) : Except String String := do
    let (op, x, y, z) := r
    let outs ← [false, true].mapM fun det => do
      let int (u : Nat) : Value := if dbl then vullong u else vu32 u
      let c ← initConfig vp "c" ([vi32 op, int x, int y, int z].map .scalar) det
        |>.mapError fun e => s!"{fix}: {key r}: {repr e}"
      match runObs c {} 10000 with
      | (_, .done (some _), o) => return String.ofList (o.io.out.map (Char.ofNat ·.toNat))
      | (_, v, _) => throw s!"{fix}: {key r} detect={det}: got {repr v}"
    match outs with
    | [a, b] => if a == b then return a else throw s!"{fix}: {key r}: {a}, in detection mode {b}"
    | _ => throw s!"{fix}: modes"
  -- in sixteen parts, side by side
  let n := rows.length / 16 + 1
  let parts : List (Task (Except String (List String))) := (List.range 16).map fun i =>
    Task.spawn fun _ => ((rows.drop (i * n)).take n).mapM run
  let lines : Except String (List (List String)) := parts.mapM (·.get)
  let got := (← ofExcept lines).flatten
  for ((r, v, e), g) in hand.zip got do
    if g != s!"{hex v} {e}\n" then throw (IO.userError s!"{fix}: {key r}: expected {hex v} {e}, got {g}")
  for (k, v) in cases do
    for det in [false, true] do
      match runProgram vp "f" [.scalar (vi32 k)] 10000 det with
      | .ok (.done (some (.int _ v'))) =>
        if v' != v then throw (IO.userError s!"{fix}: f({k}) detect={det}: expected {v}, got {v'}")
      | r => throw (IO.userError s!"{fix}: f({k}) detect={det}: expected {v}, got {repr r}")
  -- where gcc's -O2 gives another NaN, the semantics following the other
  -- three builds: floor, ceil and trunc give a signaling NaN back as it is;
  -- fmod keeps, of two NaNs quieted, the one of greater significand, the
  -- positive one of equals; fma keeps x's before y's
  let nan := fltNaN dbl
  let quiet := fltQuiet dbl
  let frac (x : Nat) := quiet x % 2 ^ (if dbl then 52 else 23)
  let gccVals : List (String × Nat) := rows.filterMap fun r =>
    let (op, x, y, _) := r
    let (was, now) := if [2, 3, 4].contains op && nan x then (quiet x, x)
      else if op == 6 && nan x && nan y then
        (quiet x, quiet (if frac y > frac x || (frac y == frac x && !fltNeg dbl y) then y else x))
      else if op == 7 && nan x && nan y then (quiet y, quiet x) else (0, 0)
    if was == now then none else some (key r, now)
  let keys := rows.map key
  let sem := Std.HashMap.ofList (keys.zip got)
  let mut divs : List String := []
  for (k, v) in gccVals do
    -- each a NaN where the semantics gives another, errno unset
    let g := sem.getD k ""
    let b := (g.toList.take digits).foldl (fun n c => n * 16 + (if c.isDigit then c.toNat - 48 else c.toNat - 87)) 0
    if !nan v || !nan b || g != s!"{hex b} 0\n" || b == v then
      divs := divs ++ [s!"{k}: {hex v} is listed, the semantics gives {g}"]
  let other := Std.HashMap.ofList (gccVals.map fun (k, v) => (k, s!"{hex v} 0\n"))
  -- against gcc and clang, the operands read from a volatile table, so no
  -- call is folded at translation time
  let tmpDir := s!"/tmp/lean_{fix}"
  IO.FS.createDirAll tmpDir
  IO.FS.writeFile s!"{tmpDir}/t.c" (src ++
    "static volatile const struct { int op; unsigned long long x, y, z; } rows[] = {\n" ++
    String.join (rows.map fun (op, x, y, z) => s!"    \{{op}, 0x{hex x}, 0x{hex y}, 0x{hex z}},\n") ++ "};\n" ++
    "int main(void) {\n    for (unsigned i = 0; i < sizeof rows / sizeof *rows; i++)\n" ++
    "        c(rows[i].op, rows[i].x, rows[i].y, rows[i].z);\n" ++
    String.join (cases.map fun (k, _) => s!"    printf(\"%d\\n\", f({k}));\n") ++ "    return 0;\n}\n")
  let allKeys := keys ++ cases.map fun (k, _) => s!"f({k})"
  let want := got ++ cases.map fun (_, v) => s!"{v}\n"
  for cc in ["gcc", "clang"] do
    for opt in ["-O0", "-O2"] do
      let bin := s!"{tmpDir}/t_{cc}{opt}"
      let r ← IO.Process.output { cmd := s!"/usr/bin/{cc}", args :=
        #["-std=c11", "-Wall", "-Wextra", "-Werror", opt, "-o", bin, s!"{tmpDir}/t.c", "-lm"] }
      if r.exitCode != 0 then throw (IO.userError s!"{fix}: {cc} {opt} compile failed:\n{r.stderr}")
      let out ← IO.Process.output { cmd := bin, args := #[] }
      let ls := (out.stdout.splitOn "\n").dropLast.map (· ++ "\n")
      if out.exitCode != 0 || ls.length != want.length then
        throw (IO.userError s!"{fix}: {cc} {opt}: exit {out.exitCode}, {ls.length} lines, not {want.length}")
      for (k, w, l) in allKeys.zip (want.zip ls) do
        let w := if cc == "gcc" && opt == "-O2" then other.getD k w else w
        if l != w then divs := s!"{k}: expected {repr w} {cc} {opt}={repr l}" :: divs
  for x in divs do IO.eprintln s!"{fix}: {x}"
  if !divs.isEmpty then throw (IO.userError s!"{fix}: {divs.length} divergences")
  -- order notes (6.5.2.2p10): two calls that both set errno, or one beside a
  -- read of it; none when a call leaves it. each as a declaration and in a
  -- switch case
  for (name, a, b, want) in [("both", s!"sqrt{f}(-1)", s!"fmod{f}(1, 0)", [(4, [s!"sqrt{f}", s!"fmod{f}"])]),
      ("one", s!"sqrt{f}(-1)", s!"fmod{f}(1, 2)", []), ("neither", s!"sqrt{f}(4)", s!"floor{f}(1.5)", []),
      ("fma", s!"fma{f}(INFINITY, 0, 1)", s!"sqrt{f}(-1)", []),
      ("errno read", s!"fmod{f}(INFINITY, 1)", "errno", [(4, [s!"fmod{f}"])]),
      ("a NaN operand", s!"sqrt{f}(NAN)", "errno", [])] do
    for (pre, post) in [("int r = ", ""), ("int r = 0; switch (r) { case 0: r = ", " }")] do
      for det in [false, true] do
        let (_, o) ← runMainSrc ("#include <errno.h>\n#include <math.h>\n" ++
          "static int two(double a, double b) { return a < b; }\n" ++
          s!"int main(void) \{ {pre}two({a}, {b});{post} return r + (errno != 0); }") [] [] det
        let notes := o.notes.map fun (l, cs) => ((l.map (·.line)).getD 0, cs)
        if notes != want then
          throw (IO.userError s!"{fix}: {name}: {pre}: detect={det}: expected notes {want}, got {notes}")
  -- the elaborated program's render, with translation_validate.sh's flags
  let text := render vp.prog
  if (text.splitOn "#include <math.h>\n").length != 2 then
    throw (IO.userError s!"{fix}: the render does not include math.h")
  IO.FS.writeFile s!"{tmpDir}/render.c" text
  let rc ← IO.Process.output { cmd := "gcc", args := #["-std=c11", "-Wall", "-Wextra", "-Werror",
    "-Wno-unused-variable", "-c", s!"{tmpDir}/render.c", "-o", s!"{tmpDir}/render.o"] }
  if rc.exitCode != 0 then throw (IO.userError s!"{fix}: rendered program does not compile: {rc.stderr}")
  IO.println s!"{fix}: {rows.length} rows, each in both modes and four builds, {gccVals.length} listed for gcc -O2, {(← IO.monoMsNow) - t0} ms"

private def runFltMath : IO Unit := do
  let (hand, others) := dblMathRows
  checkFltMath true hand others [(0, 150), (1, -250), (2, -2112), (3, 1023), (4, 534), (5, 10)]
  IO.println "float math: fabs, fma, sqrt, floor, ceil, trunc, round and fmod computed exactly and rounded at most once, with the bits and errno gcc's and clang's builds give on zeros, subnormals, halfway cases, infinities, NaNs and generated values, in both modes; calls through function pointers and order notes for errno"

-- runFltMathf's calls, as dblMathRows gives runFltMath's
private def fltMathRows : List (MathCall × Nat × Nat) × List MathCall := Id.run do
  let sgn : Nat := 2 ^ 31
  -- 2^e, e from -126 to 127
  let exp2 (e : Int) : Nat := (e + 127).toNat * 2 ^ 23
  -- each zero, the least and greatest subnormal and normal, 0.5, 2^22, 2^23
  -- and 2^24 with their neighbours, 1.5, 2.5, infinity, then quiet and
  -- signaling NaNs with payloads; and all negated
  let (inf, qnan, snan) : Nat × Nat × Nat := (0x7f800000, 0x7fc00123, 0x7f800456)
  let pos : List Nat := [0, 1, 2 ^ 23 - 1, 2 ^ 23, inf - 1] ++
    ([-1, 22, 23, 24].flatMap fun e => [exp2 e - 1, exp2 e, exp2 e + 1]) ++
    [0x3fc00000, 0x40200000, inf, qnan, snan, 0x7fffffff]
  -- bit patterns from a fixed seed, each the high half of a draw
  let mut s : UInt64 := 0x666c746d61746866
  let mut draws : Array Nat := #[]
  for _ in List.range 24000 do
    s := lcgStep s
    draws := draws.push (s >>> 32).toNat
  let drawn := draws
  let d (i : Nat) : Nat := drawn.getD i 0
  -- n with exponent e, its sign and fraction kept
  let scaled (n : Nat) (e : Int) : Nat := n / sgn * sgn + exp2 e + n % 2 ^ 23
  let ones := pos ++ pos.map (· + sgn) ++ (List.range 2000).map d
  let two : List Nat := pos ++ [0, 1, exp2 (-1), 0x3fc00000, exp2 24 + 1, inf - 1, inf, qnan + 1, snan + 1].map (· + sgn)
  -- fmodf: any bits, and x some 250 binades above y
  let mods := (two.flatMap fun x => two.map fun y => (x, y)) ++ (List.range 2000).map fun i =>
    let (x, y, n) := (d (2000 + 3 * i), d (2001 + 3 * i), d (2002 + 3 * i))
    if i % 2 == 0 then (x, y) else (scaled x (127 - (n % 7 : Nat)), scaled y (-126 + (n / 64 % 7 : Nat)))
  let three : List Nat := [0, sgn, inf, sgn + inf, qnan, sgn + snan, exp2 0, sgn + exp2 0, exp2 0 + 1, 1, sgn + 1,
    2 ^ 23, inf - 1, sgn + inf - 1]
  let fmas := (three.flatMap fun x => three.flatMap fun y => three.map fun z => (x, y, z)) ++
    (List.range 4000).map fun i =>
      let (x, y, z, n) := (d (8000 + 4 * i), d (8001 + 4 * i), d (8002 + 4 * i), d (8003 + 4 * i))
      let (ex, ey) : Int × Int := ((n % 91 : Nat) - 45, (n / 128 % 91 : Nat) - 45)
      let (x', y') := (scaled x ex, scaled y ey)
      let k := n / 2 ^ 16
      match i % 5 with
      -- any bits, or z about the product
      | 0 => if i % 2 == 0 then (x, y, z) else (x', y', scaled z (ex + ey + (k % 52 : Nat) - 26))
      -- z the rounded product negated, or beside it: the sum cancels
      | 1 => (x', y', (-(Float32.ofBits (.ofNat x') * Float32.ofBits (.ofNat y'))).toBits.toNat + k % 2)
      -- an odd 12-bit factor and an odd 13-bit one: a product of 25 bits is
      -- halfway between two floats and exact in double, and a z far below,
      -- lost in a double sum, decides
      | 2 => (exp2 0 + (x % 2 ^ 10 * 2 + 1) * 2 ^ 12, sgn * (n % 2) + exp2 0 + (y % 2 ^ 11 * 2 + 1) * 2 ^ 11,
          scaled z (-60 - (k % 60 : Nat)))
      -- a product within a bit of half of z's last place
      | 3 => (exp2 (-24) + n % 3, exp2 0 - 1 + n / 8 % 3, scaled z 0)
      -- subnormal and overflowing results
      | _ =>
        if k % 2 == 0 then (x', scaled y (max (-126) (-126 - ex - (k / 2 % 27 : Nat))), z / sgn * sgn + z % 2 ^ (k / 256 % 24))
        else (x', scaled y (min 127 (127 - ex - (k / 2 % 2 : Nat))), scaled z (127 - (k / 256 % 30 : Nat)))
  -- by hand: op and operands, the result, errno. the first fmaf is 2^-46;
  -- the next two halfway but for z, which a double sum drops
  let bad := sgn + inf + 2 ^ 22
  let q : Nat := 2 ^ 22
  let hand : List (MathCall × Nat × Nat) := [
    ((7, exp2 0 + 1, exp2 0 + 1, sgn + exp2 0 + 2), exp2 (-46), 0),
    ((7, 0x3f800800, 0x3f800800, exp2 (-80)), 0x3f801001, 0),
    ((7, 0x3f800800, 0x3f800800, sgn + exp2 (-80)), 0x3f801000, 0),
    ((1, exp2 1, 0, 0), 0x3fb504f3, 0), ((5, exp2 (-1) - 1, 0, 0), 0, 0),
    ((6, 0xc0c00000, 0x40400000, 0), sgn, 0), ((3, sgn + exp2 (-1), 0, 0), sgn, 0),
    ((1, sgn + exp2 0, 0, 0), bad, 33), ((1, sgn, 0, 0), sgn, 0),
    ((6, exp2 0, 0, 0), bad, 33), ((6, inf, exp2 0, 0), bad, 33),
    ((7, inf, 0, qnan), qnan, 0), ((7, inf, 0, 0), bad, 0), ((7, inf, exp2 0, sgn + inf), bad, 0),
    -- fabsf leaves a signaling NaN signaling, the others quiet it
    ((0, sgn + snan, 0, 0), snan, 0), ((1, snan, 0, 0), snan + q, 0),
    ((2, sgn + snan, 0, 0), sgn + snan + q, 0), ((5, snan, 0, 0), snan + q, 0),
    -- of several NaNs, x's; y's, then x's, then z's
    ((6, snan, qnan, 0), snan + q, 0), ((7, qnan, snan, qnan + 1), snan + q, 0),
    ((7, snan, exp2 0, qnan), snan + q, 0), ((7, exp2 0, exp2 0, snan), snan + q, 0)]
  return (hand, ((List.range 6).flatMap fun op => ones.map fun x => (op, x, 0, 0)) ++
    mods.map (fun (x, y) => (6, x, y, 0)) ++ fmas.map (7, ·))

-- math.h's exact functions in float (tests/locations/fltmathf.c), as
-- runFltMath runs double's
private def runFltMathf : IO Unit := do
  let (hand, others) := fltMathRows
  checkFltMath false hand others [(0, 151), (1, -250), (2, -2112), (3, 1023), (4, 534), (5, 10)]
  IO.println "float math in float: fabsf, fmaf, sqrtf, floorf, ceilf, truncf, roundf and fmodf computed exactly on float's bits and rounded at most once, with the bits and errno gcc's and clang's builds give, in both modes; a signaling NaN through fabsf stays signaling; calls through function pointers and order notes for errno"

-- math.h's pow, the library's C unit frontend/lib/math.c (tests/locations/pow.c):
-- c's bits and errno on every row, in both modes, as gcc and clang give them
-- at -O0 and -O2; f's cases; order notes; the render
private def runPow : IO Unit := do
  let t0 ← IO.monoMsNow
  let src ← IO.FS.readFile "tests/locations/pow.c"
  let fe ← IO.Process.output { cmd := "python3", args := #["frontend/c_to_json.py", "tests/locations/pow.c"] }
  if fe.exitCode != 0 then throw (IO.userError s!"pow: {fe.stderr}")
  let prog : CProgram ← ofExcept (do (Lean.fromJson? (← Lean.Json.parse fe.stdout) : Except String CProgram))
  let vp ← ofExcept (fullPipeline prog |>.mapError (fun e => s!"pow: {repr e}"))
  let sgn : Nat := 2 ^ 63
  let bits (x : Float) : Nat := x.toBits.toNat
  let inf : Nat := 0x7ff0000000000000
  -- by hand: the vectors' calls, then nans: x and y, the result, errno
  let hand : List ((Nat × Nat) × Nat × Nat) := [
    ((bits 2, bits 3), bits 8, 0), ((bits 5, 0), bits 1, 0), ((bits 9, bits 0.5), bits 3, 0),
    ((bits 2.5, bits 4), bits 39.0625, 0), ((bits 10, bits (-2)), bits 0.01, 0),
    ((bits (-2), bits 0.5), sgn + inf + 2 ^ 51, 33), ((0, bits (-1)), inf, 34),
    ((sgn, bits (-1)), sgn + inf, 34), ((bits 2, bits (-1074)), 1, 0), ((bits (-2), bits (-1077)), sgn, 34),
    ((inf + 2 ^ 51, 0), bits 1, 0), ((inf + 1, 0), inf + 2 ^ 51 + 1, 0), ((bits 1, inf + 1), inf + 2 ^ 51 + 1, 0)]
  -- each zero, the least and greatest subnormal and normal, 0.5, 1 and its
  -- neighbours, 2, 3, 10, 2.5, 2^53 - 1, 2^53 and 2^53 + 2, infinity, quiet
  -- and signaling nans; and all negated
  let pos : List Nat := [0, 1, 2 ^ 52 - 1, 2 ^ 52, inf - 1, bits 0.5, bits 1 - 1, bits 1, bits 1 + 1, bits 2, bits 3,
    bits 10, bits 2.5, bits 9007199254740991, bits 9007199254740992, bits 9007199254740994, inf, inf + 2 ^ 51,
    inf + 2 ^ 51 + 0x123, inf + 0x456]
  let vals := pos ++ pos.map (· + sgn)
  let pairs := vals.flatMap fun x => vals.map fun y => (x, y)
  -- about a bound 2^t: a base of either sign some last places from its root
  -- by an odd integer, and powers of 2 and 10 by y's own last places; with
  -- the least result at or over the bound
  let bounds : List (Float × Nat) := [(1024, inf), (-1022, 2 ^ 52), (Float.log2 1.5 - 1074, 2), (-1075, 1)]
  let near (b : Nat) : List Nat := (List.range 9).map (b + · - 4)
  let edges : List (List (Nat × Nat) × Nat) := bounds.flatMap fun (t, least) =>
    let roots := ([3, -5, 7, -301] : List Float).flatMap fun n => (near (bits (Float.exp2 (t / n)))).map (·, bits n)
    [(roots ++ ([2, 10] : List Float).flatMap (fun b => (near (bits (t / Float.log2 b))).map (bits b, ·)), least),
     (roots.map fun (x, y) => (x + sgn, y), least)]
  -- and whole powers of -2 and of a subnormal beside them
  let ints : List (Nat × Nat) := ([-1077, -1076, -1075, -1074, -1073, -1023, -1022, -1021, 1022, 1023, 1024, 1025] : List Float).flatMap
    fun y => [(bits 2, bits y), (bits (-2), bits y)]
  let rows := hand.map (·.1) ++ pairs ++ edges.flatMap (·.1) ++ ints ++
    ([1, 2, 3, -1, 0.5, 1.5] : List Float).flatMap fun y => [(1, bits y), (sgn + 2 ^ 51 + 1, bits y)]
  let hex (n : Nat) : String := String.ofList ((Nat.toDigits 16 (n + 2 ^ 64)).drop 1)
  let key : Nat × Nat → String := fun (x, y) => s!"pow {hex x} {hex y}"
  -- c's line for a row, the same in both modes
  let run (r : Nat × Nat) : Except String String := do
    let outs ← [false, true].mapM fun det => do
      let c ← initConfig vp "c" ([vullong r.1, vullong r.2].map .scalar) det
        |>.mapError fun e => s!"pow: {key r}: {repr e}"
      match runObs c {} 10000 with
      | (_, .done (some _), o) => return String.ofList (o.io.out.map (Char.ofNat ·.toNat))
      | (_, v, _) => throw s!"pow: {key r} detect={det}: got {repr v}"
    match outs with
    | [a, b] => if a == b then return a else throw s!"pow: {key r}: {a}, in detection mode {b}"
    | _ => throw "pow: modes"
  -- in sixteen parts, side by side
  let n := rows.length / 16 + 1
  let parts : List (Task (Except String (List String))) := (List.range 16).map fun i =>
    Task.spawn fun _ => ((rows.drop (i * n)).take n).mapM run
  let lines : Except String (List (List String)) := parts.mapM (·.get)
  let got := (← ofExcept lines).flatten
  for ((r, v, e), g) in hand.zip got do
    if g != s!"{hex v} {e}\n" then throw (IO.userError s!"pow: {key r}: expected {hex v} {e}, got {g}")
  -- each bound has results on both sides, of the base's sign
  let sem := Std.HashMap.ofList ((rows.map key).zip got)
  for (es, least) in edges do
    let mags := es.map fun r => ((sem.getD (key r) "").toList.take 16).foldl
      (fun n c => n * 16 + (if c.isDigit then c.toNat - 48 else c.toNat - 87)) 0 % sgn
    if !(mags.any (· ≥ least) && mags.any (· < least)) then
      throw (IO.userError s!"pow: no result on one side of {hex least}: {mags.map hex}")
  let cases : List (Int × Int) := [(0, -237), (1, 102439), (2, 53434), (3, 64)]
  for (k, v) in cases do
    for det in [false, true] do
      match runProgram vp "f" [.scalar (vi32 k)] 10000 det with
      | .ok (.done (some (.int _ v'))) =>
        if v' != v then throw (IO.userError s!"pow: f({k}) detect={det}: expected {v}, got {v'}")
      | r => throw (IO.userError s!"pow: f({k}) detect={det}: expected {v}, got {repr r}")
  -- against gcc and clang, as runFltMath reads its table
  let tmpDir := "/tmp/lean_pow"
  IO.FS.createDirAll tmpDir
  IO.FS.writeFile s!"{tmpDir}/t.c" (src ++ "static volatile const struct { unsigned long long x, y; } rows[] = {\n" ++
    String.join (rows.map fun (x, y) => s!"    \{0x{hex x}, 0x{hex y}},\n") ++ "};\n" ++
    "int main(void) {\n    for (unsigned i = 0; i < sizeof rows / sizeof *rows; i++)\n" ++
    "        c(rows[i].x, rows[i].y);\n" ++
    String.join (cases.map fun (k, _) => s!"    printf(\"%d\\n\", f({k}));\n") ++ "    return 0;\n}\n")
  let keys := rows.map key ++ cases.map fun (k, _) => s!"f({k})"
  let want := got ++ cases.map fun (_, v) => s!"{v}\n"
  let mut divs : List String := []
  for cc in ["gcc", "clang"] do
    for opt in ["-O0", "-O2"] do
      let bin := s!"{tmpDir}/t_{cc}{opt}"
      let r ← IO.Process.output { cmd := s!"/usr/bin/{cc}", args :=
        #["-std=c11", "-Wall", "-Wextra", "-Werror", opt, "-o", bin, s!"{tmpDir}/t.c", "-lm"] }
      if r.exitCode != 0 then throw (IO.userError s!"pow: {cc} {opt} compile failed:\n{r.stderr}")
      let out ← IO.Process.output { cmd := bin, args := #[] }
      let ls := (out.stdout.splitOn "\n").dropLast.map (· ++ "\n")
      if out.exitCode != 0 || ls.length != want.length then
        throw (IO.userError s!"pow: {cc} {opt}: exit {out.exitCode}, {ls.length} lines, not {want.length}")
      for (k, w, l) in keys.zip (want.zip ls) do
        if l != w then divs := s!"{k}: lean={repr w} {cc} {opt}={repr l}" :: divs
  for x in divs do IO.eprintln s!"pow: {x}"
  if !divs.isEmpty then throw (IO.userError s!"pow: {divs.length} divergences")
  -- order notes (6.5.2.2p10): two calls that both set errno, or one beside a
  -- read of it; none when a call leaves it
  for (name, a, b, want) in [("both", "pow(0, -1)", "pow(-2, 0.5)", [(4, ["pow", "pow"])]),
      ("another", "sqrt(-1)", "pow(10, 400)", [(4, ["sqrt", "pow"])]), ("one", "pow(0, -1)", "pow(2, 3)", []),
      ("neither", "pow(2, 3)", "pow(9, 0.5)", []), ("errno read", "pow(10, -400)", "errno", [(4, ["pow"])])] do
    for det in [false, true] do
      let (_, o) ← runMainSrc ("#include <errno.h>\n#include <math.h>\n" ++
        "static int two(double a, double b) { return a < b; }\n" ++
        s!"int main(void) \{ int r = two({a}, {b}); return r + (errno != 0); }") [] [] det
      let notes := o.notes.map fun (l, cs) => ((l.map (·.line)).getD 0, cs)
      if notes != want then
        throw (IO.userError s!"pow: {name}: detect={det}: expected notes {want}, got {notes}")
  -- the elaborated program's render, with translation_validate.sh's flags
  let text := render vp.prog
  if (text.splitOn "#include <math.h>\n").length != 2 || (text.splitOn "__lib_").length != 1 then
    throw (IO.userError "pow: the render does not include math.h, or has the unit")
  IO.FS.writeFile s!"{tmpDir}/render.c" text
  let rc ← IO.Process.output { cmd := "gcc", args := #["-std=c11", "-Wall", "-Wextra", "-Werror",
    "-Wno-unused-variable", "-c", s!"{tmpDir}/render.c", "-o", s!"{tmpDir}/render.o"] }
  if rc.exitCode != 0 then throw (IO.userError s!"pow: rendered program does not compile: {rc.stderr}")
  IO.println s!"pow: {rows.length} rows, each in both modes and four builds, {(← IO.monoMsNow) - t0} ms"
  IO.println "pow: the library's C unit gives the bits and errno gcc's and clang's builds give on every pair of special values, at the overflow and underflow bounds and for negative bases, in both modes with no trap of its own; int arguments, a function pointer, order notes and the render"

-- math.h's expf, the library's C unit frontend/lib/mathf.c
-- (tests/locations/expf.c), as runPow runs pow; and pow and expf in one program
private def runExpf : IO Unit := do
  let t0 ← IO.monoMsNow
  let src ← IO.FS.readFile "tests/locations/expf.c"
  let fe ← IO.Process.output { cmd := "python3", args := #["frontend/c_to_json.py", "tests/locations/expf.c"] }
  if fe.exitCode != 0 then throw (IO.userError s!"expf: {fe.stderr}")
  let prog : CProgram ← ofExcept (do (Lean.fromJson? (← Lean.Json.parse fe.stdout) : Except String CProgram))
  let vp ← ofExcept (fullPipeline prog |>.mapError (fun e => s!"expf: {repr e}"))
  let sgn : Nat := 2 ^ 31
  let bits (x : Float) : Nat := x.toFloat32.toBits.toNat
  let inf : Nat := 0x7f800000
  -- by hand: x, the result, errno; -103.5 is below log(2^-149), -104 below
  -- log(2^-150)
  let hand : List (Nat × Nat × Nat) := [
    (0, bits 1, 0), (sgn, bits 1, 0), (1, bits 1, 0), (sgn + 1, bits 1, 0), (bits 1, 0x402df854, 0),
    (0x3f317218, bits 2, 0), (inf, inf, 0), (sgn + inf, 0, 0), (bits 100, inf, 34),
    (bits (-103.5), 1, 34), (bits (-104), 0, 34), (inf - 1, inf, 34), (sgn + inf - 1, 0, 34),
    (inf + 2 ^ 22, inf + 2 ^ 22, 0), (sgn + inf + 2 ^ 22 + 5, sgn + inf + 2 ^ 22 + 5, 0),
    (inf + 1, inf + 2 ^ 22 + 1, 0), (sgn + inf + 0x456, sgn + inf + 2 ^ 22 + 0x456, 0)]
  -- each zero, the least and greatest subnormal and normal, 2^-29, 0.5, 1
  -- and its neighbours, 2, 3, 10, 2.5, 64, 80, 2^24, infinity, quiet and
  -- signaling nans; and all negated
  let pos : List Nat := [0, 1, 2 ^ 23 - 1, 2 ^ 23, inf - 1, bits (Float.exp2 (-29)), bits 0.5, bits 1 - 1, bits 1,
    bits 1 + 1, bits 2, bits 3, bits 10, bits 2.5, bits 64, bits 80, bits 16777216, inf, inf + 2 ^ 22,
    inf + 2 ^ 22 + 0x123, inf + 0x456]
  let near (n b : Nat) : List Nat := (List.range (2 * n + 1)).map (b + · - n)
  -- about each bound, and what only one side of it gives: an infinity, ERANGE
  -- with the least subnormal, 0, a subnormal
  let edges : List (List Nat × (String → Bool)) := [(near 8 0x42b17218, (· == "7f800000 34\n")),
    (near 8 0xc2ce8ed0, (· == "00000001 34\n")), (near 8 0xc2cff1b5, (· == "00000000 34\n")),
    (near 8 0xc2aeac50, (·.startsWith "007"))]
  -- about 88, -88 and the two inputs that need r fused, and where each table
  -- index changes, at odd multiples of ln2/64
  let turns := (List.range 64).flatMap fun i =>
    near 2 (bits ((2 * (137 * i.toFloat - 4784) + 1) * 0.6931471805599453 / 64))
  let rows := hand.map (·.1) ++ pos ++ pos.map (· + sgn) ++ edges.flatMap (·.1) ++
    [0x42b00000, 0xc2b00000, 0x4202422f, 0xc27c65d9].flatMap (near 8) ++ turns
  let hex (n : Nat) : String := String.ofList ((Nat.toDigits 16 (n + 2 ^ 32)).drop 1)
  let key (x : Nat) : String := s!"expf {hex x}"
  -- c's line for a row, the same in both modes
  let run (r : Nat) : Except String String := do
    let outs ← [false, true].mapM fun det => do
      let c ← initConfig vp "c" [.scalar (mkVal ⟨false, .int_⟩ r)] det
        |>.mapError fun e => s!"expf: {key r}: {repr e}"
      match runObs c {} 10000 with
      | (_, .done (some _), o) => return String.ofList (o.io.out.map (Char.ofNat ·.toNat))
      | (_, v, _) => throw s!"expf: {key r} detect={det}: got {repr v}"
    match outs with
    | [a, b] => if a == b then return a else throw s!"expf: {key r}: {a}, in detection mode {b}"
    | _ => throw "expf: modes"
  -- in sixteen parts, side by side
  let n := rows.length / 16 + 1
  let parts : List (Task (Except String (List String))) := (List.range 16).map fun i =>
    Task.spawn fun _ => ((rows.drop (i * n)).take n).mapM run
  let lines : Except String (List (List String)) := parts.mapM (·.get)
  let got := (← ofExcept lines).flatten
  for ((r, v, e), g) in hand.zip got do
    if g != s!"{hex v} {e}\n" then throw (IO.userError s!"expf: {key r}: expected {hex v} {e}, got {g}")
  -- each bound has results on both sides
  let sem := Std.HashMap.ofList (rows.zip got)
  for (es, side) in edges do
    let ls := es.map (sem.getD · "")
    if !(ls.any side && ls.any (!side ·)) then
      throw (IO.userError s!"expf: no result on one side of a bound: {ls}")
  let cases : List (Int × Int) := [(0, 2012), (1, 1), (2, 14872), (3, 53436), (4, 15)]
  for (k, v) in cases do
    for det in [false, true] do
      match runProgram vp "f" [.scalar (vi32 k)] 10000 det with
      | .ok (.done (some (.int _ v'))) =>
        if v' != v then throw (IO.userError s!"expf: f({k}) detect={det}: expected {v}, got {v'}")
      | r => throw (IO.userError s!"expf: f({k}) detect={det}: expected {v}, got {repr r}")
  -- against gcc and clang, the operands from a volatile table
  let tmpDir := "/tmp/lean_expf"
  IO.FS.createDirAll tmpDir
  IO.FS.writeFile s!"{tmpDir}/t.c" (src ++ "static volatile const unsigned rows[] = {\n" ++
    String.join (rows.map fun x => s!"    0x{hex x},\n") ++ "};\n" ++
    "int main(void) {\n    for (unsigned i = 0; i < sizeof rows / sizeof *rows; i++)\n" ++
    "        c(rows[i]);\n" ++
    String.join (cases.map fun (k, _) => s!"    printf(\"%d\\n\", f({k}));\n") ++ "    return 0;\n}\n")
  let keys := rows.map key ++ cases.map fun (k, _) => s!"f({k})"
  let want := got ++ cases.map fun (_, v) => s!"{v}\n"
  let mut divs : List String := []
  for cc in ["gcc", "clang"] do
    for opt in ["-O0", "-O2"] do
      let bin := s!"{tmpDir}/t_{cc}{opt}"
      let r ← IO.Process.output { cmd := s!"/usr/bin/{cc}", args :=
        #["-std=c11", "-Wall", "-Wextra", "-Werror", opt, "-o", bin, s!"{tmpDir}/t.c", "-lm"] }
      if r.exitCode != 0 then throw (IO.userError s!"expf: {cc} {opt} compile failed:\n{r.stderr}")
      let out ← IO.Process.output { cmd := bin, args := #[] }
      let ls := (out.stdout.splitOn "\n").dropLast.map (· ++ "\n")
      if out.exitCode != 0 || ls.length != want.length then
        throw (IO.userError s!"expf: {cc} {opt}: exit {out.exitCode}, {ls.length} lines, not {want.length}")
      for (k, w, l) in keys.zip (want.zip ls) do
        if l != w then divs := s!"{k}: lean={repr w} {cc} {opt}={repr l}" :: divs
  for x in divs do IO.eprintln s!"expf: {x}"
  if !divs.isEmpty then throw (IO.userError s!"expf: {divs.length} divergences")
  -- order notes (6.5.2.2p10): two calls that both set errno, or one beside a
  -- read of it; none when a call leaves it
  for (name, a, b, want) in [("both", "expf(100)", "expf(-200)", [(4, ["expf", "expf"])]),
      ("another", "sqrtf(-1)", "expf(100)", [(4, ["sqrtf", "expf"])]), ("one", "expf(100)", "expf(1)", []),
      ("neither", "expf(-100)", "sqrtf(4)", []), ("errno read", "expf(-103.5f)", "errno", [(4, ["expf"])])] do
    for det in [false, true] do
      let (_, o) ← runMainSrc ("#include <errno.h>\n#include <math.h>\n" ++
        "static int two(double a, double b) { return a < b; }\n" ++
        s!"int main(void) \{ int r = two({a}, {b}); return r + (errno != 0); }") [] [] det
      let notes := o.notes.map fun (l, cs) => ((l.map (·.line)).getD 0, cs)
      if notes != want then
        throw (IO.userError s!"expf: {name}: detect={det}: expected notes {want}, got {notes}")
  -- both units linked, their own names apart
  let (_, both) ← runMainSrc ("#include <math.h>\n#include <stdio.h>\n" ++
    "int main(void) { printf(\"%d %d\\n\", (int)pow(2, 10), (int)expf(3)); return 0; }") [] []
  if String.ofList (both.io.out.map (Char.ofNat ·.toNat)) != "1024 20\n" then
    throw (IO.userError "expf: beside pow")
  -- the elaborated program's render, with translation_validate.sh's flags
  let text := render vp.prog
  if (text.splitOn "#include <math.h>\n").length != 2 || (text.splitOn "__lib_").length != 1 then
    throw (IO.userError "expf: the render does not include math.h, or has the unit")
  IO.FS.writeFile s!"{tmpDir}/render.c" text
  let rc ← IO.Process.output { cmd := "gcc", args := #["-std=c11", "-Wall", "-Wextra", "-Werror",
    "-Wno-unused-variable", "-c", s!"{tmpDir}/render.c", "-o", s!"{tmpDir}/render.o"] }
  if rc.exitCode != 0 then throw (IO.userError s!"expf: rendered program does not compile: {rc.stderr}")
  IO.println s!"expf: {rows.length} rows, each in both modes and four builds, {(← IO.monoMsNow) - t0} ms"
  IO.println "expf: the library's C unit gives the bits and errno gcc's and clang's builds give on special values and about every bound, in both modes with no trap of its own; converted arguments, a function pointer, order notes and the render"

-- compile rendered C with gcc or clang; write src to a temp .c file first
private def compileRendered (src : String) (name compiler : String) : IO (Nat × String) := do
  let srcPath := s!"/tmp/render_check_{name}.c"
  let outPath := s!"/tmp/render_check_{name}_{compiler}.o"
  IO.FS.writeFile srcPath src
  let res ← IO.Process.output {
    cmd  := compiler
    args := #["-std=c11", "-Wall", "-Wextra", "-Werror", "-O0",
              "-c", srcPath, "-o", outPath] }
  return (res.exitCode.toNat, res.stderr)

private def runRenderCheck : IO Unit := do
  let fixtures : List String :=
    ["all_types", "type_spellings", "typedef_basic", "typedef_chain",
     "const_param", "restrict_drop", "cast_expr", "lit_radix", "enum",
     "void_params", "pointer_types", "fn_pointers", "bitfields", "packed", "flex"]
  for name in fixtures do
    let prog ← parseTypeFixture name
    let src  := render prog
    for compiler in (["gcc", "clang"] : List String) do
      let (code, stderr) ← compileRendered src name compiler
      if code ≠ 0 then
        IO.eprintln s!"render-check {name} [{compiler}]: compile FAILED"
        IO.eprintln stderr
        IO.Process.exit 1
      IO.println s!"render-check {name} [{compiler}]: ok"
  IO.println "render check: all type fixtures compile ok"

-- ── accept/reject oracle (ADR 0002 D2, D8, D9; ADR 0004; ADR 0005; ADR 0007; ADR 0022; ADR 0023; ADR 0024; ADR 0025; ADR 0026; ADR 0027) ─
-- each entry's Bool is C's own verdict (true = accept, false = reject);
-- the pinned gcc and clang (VERSIONS.md) agree with every one under
-- -std=c11 -pedantic-errors -Wall -Wextra -Werror -c
private def oracleCases : List (Bool × String) := [
  (true,  "int f(void){ int x = 1; int *p = &x; return *p; }"),
  (true,  "int f(void){ int x = 1; const int *p = &x; return *p; }"),
  (true,  "int f(void){ const int x = 1; const int *p = &x; return *p; }"),
  (true,  "int f(void){ int x = 1; int *const p = &x; *p = 2; return x; }"),
  (true,  "int f(void){ int *p = 0; return p == 0; }"),
  (true,  "int f(void){ int x = 1; int *p = &x; int **pp = &p; return **pp; }"),
  (true,  "int f(void){ int x = 1; int *p = &x; return !p; }"),
  (true,  "int f(void){ int x = 1; int *p = &x; const int *q = p; return p == q; }"),
  (true,  "int g(const int *p){ return *p; } int f(void){ int x = 3; return g(&x); }"),
  (true,  "int *g(int *p){ return p; } int f(void){ int x = 3; return *g(&x); }"),
  (true,  "int f(void){ int x = 1; int *p = &x; const int *q = (const int *)p; return *q; }"),
  (true,  "int f(void){ int *p = (int *)0; return p == 0; }"),
  (true,  "int f(void){ int x = 1; int *p = &x; return *&*p; }"),
  (true,  "int f(void){ int x = 1; int *p = &x; return p && 1; }"),
  (true,  "int f(void){ int x = 1; int *p = &x; return 0 != p; }"),
  (true,  "int f(void){ int x = 1; int *p = &x; if (p) { return 1; } return 0; }"),
  (true,  "int f(void){ int x = 1; const int *p = &x; int *q = (int *)p; return *q; }"),
  (false, "int f(void){ const int x = 1; int *p = &x; return *p; }"),
  (false, "int f(void){ int x = 1; int *p = x; return *p; }"),
  (false, "int f(void){ int x = 1; int *p = &x; int y = p; return y; }"),
  (false, "int f(void){ long x = 1; int *p = &x; return *p; }"),
  (false, "int f(void){ int x = 1; const int *p = &x; *p = 2; return x; }"),
  (false, "int f(void){ int x = 1; int y = 2; int *const p = &x; p = &y; return *p; }"),
  (false, "int f(void){ int x = 1; return *x; }"),
  (false, "int f(void){ int x = 1; int *p = &x; return p == 1; }"),
  (false, "int f(void){ int x = 1; return &(x + 1) != 0; }"),
  (false, "int f(void){ int x = 1; long *q = 0; int *p = &x; return p == q; }"),
  (false, "int g(int *p){ return *p; } int f(void){ const int x = 3; return g(&x); }"),
  (false, "int *g(void){ return 1; } int f(void){ return *g(); }"),
  (false, "int f(void){ unsigned x = 1; int *p = &x; return *p; }"),
  (false, "int f(void){ int x = 1; int *p = &x; const int **pp = &p; return **pp; }"),
  (true,  "typedef int *ip; int f(void){ int x = 1; ip p = &x; return *p; }"),
  (false, "typedef const int *cip; int f(void){ int x = 1; cip p = &x; *p = 2; return x; }"),
  (true,  "typedef int *ip; int f(void){ int x = 1; const ip p = &x; *p = 2; return x; }"),
  (false, "typedef int *ip; int f(void){ int x = 1; int y = 2; const ip p = &x; p = &y; return *p; }"),
  (true,  "int f(void){ int c = 1; int x = 1; int y = 2; int *p = c ? &x : &y; return *p; }"),
  (true,  "int f(void){ int c = 1; int x = 1; const int *q = &x; const int *p = c ? &x : q; return *p; }"),
  (false, "int f(void){ int c = 1; int x = 1; const int *q = &x; int *p = c ? &x : q; return *p; }"),
  (true,  "int f(void){ int c = 1; int x = 1; int *p = c ? &x : 0; return p != 0; }"),
  (true,  "int f(void){ int c = 0; int x = 1; int *p = c ? 0 : &x; return *p; }"),
  (false, "int f(void){ int c = 1; int x = 1; long y = 2; return *(c ? &x : &y) != 0; }"),
  (false, "int f(void){ int c = 1; int x = 1; int *p = c ? &x : 1; return *p; }"),
  (true,  "int f(void){ int x = 1; int *p = &x; _Bool b = p; return b; }"),
  (true,  "int f(void){ int x = 1; int *p = &x; return (_Bool)p; }"),
  (true,  "_Bool g(int *p){ return p; } int f(void){ int x = 1; return g(&x); }"),
  (false, "enum E { A, B }; int f(void){ const enum E x = A; x = B; return x; }"),
  (false, "enum E { A, B }; int f(void){ enum E e = A; const enum E *p = &e; *p = B; return e; }"),
  (true,  "enum E { A, B }; int f(void){ enum E e = B; unsigned *p = &e; return *p == 1; }"),
  (false, "enum E { A, B }; int f(void){ enum E e = B; int *p = &e; return *p; }"),
  (true,  "enum S { M = -1, N }; int f(void){ enum S s = N; int *p = &s; return *p; }"),
  (false, "enum E { A }; enum F { C }; int f(void){ enum E e = A; enum F *p = &e; return *p; }"),
  (false, "enum E { X = 2147483647, Y }; int f(void){ return Y > 0; }"),
  (true,  "enum E { X = 2147483647 }; int f(void){ return X > 0; }"),
  (false, "enum E { X = -2147483649L }; int f(void){ return X < 0; }"),
  (true,  "enum E { X = -2147483647 - 1 }; int f(void){ return X < 0; }"),
  (false, "int f(int x){ int y = 0; switch (x) { case 1: y = 1; break; case 1: y = 2; break; } return y; }"),
  (false, "int f(int x){ int y = 0; switch (x) { default: y = 1; break; default: y = 2; break; } return y; }"),
  (false, "int f(unsigned u){ int y = 0; switch (u) { case -1: y = 1; break; case 4294967295u: y = 2; break; } return y; }"),
  (true,  "int f(long long w){ int y = 0; switch (w) { case 1: y = 1; break; case 4294967297LL: y = 2; break; } return y; }"),
  (true,  "int f(int x){ int y = 0; switch (x) { int t; case 1: t = 2; y = t; break; default: y = 3; } return y; }"),
  (true,  "int f(int c){ int s = 0; if (c) { int t = 1; s = t; } else { int t = 2; s = t; } return s; }"),
  (true,  "int f(int n){ int s = 0; for (int i = 0; i < n; i++) s += i; for (int i = 0; i < n; i++) s += i; return s; }"),
  (true,  "int f(int n){ int s = 0; for (int i = 0, j = n; i < j; i++) s += j; return s; }"),
  (true,  "int f(int n){ int x = n; { int x = 1; n = x; } return x + n; }"),
  (true,  "int f(int n){ switch (n) { case 1: { int t = 1; return t; } default: { int t = 2; return t; } } }"),
  (false, "int f(int x){ int x = 1; return x; }"),
  (false, "int f(void){ int x = 1; int x = 2; return x; }"),
  (true,  "int f(int *p){ return p == (1 - 1); }"),
  (true,  "enum { NIL }; int f(int *p){ return p == NIL; }"),
  (true,  "enum { A = 1 << 2, B = A | 1, C = A > 1 ? 7 : 8 }; int f(void){ return A + B + C; }"),
  (true,  "int f(int x){ switch (x) { case 'a': return 1; case (1 ? 2 : 3): return 2; case 1 << 3: return 3; } return 0; }"),
  (true,  "_Static_assert(1 + 1 == 2, \"two\"); int f(void){ _Static_assert(2 > 1, \"gt\"); return 0; }"),
  (false, "_Static_assert(1 == 2, \"no\"); int f(void){ return 0; }"),
  (false, "int f(void){ _Static_assert(0, \"no\"); return 0; }"),
  (false, "int f(int x){ switch (x) { case 2147483647 + 1: return 1; } return 0; }"),
  (false, "enum { BIG = 2147483647 + 1 }; int f(void){ return BIG; }"),
  (false, "int f(int x){ switch (x) { case x: return 1; } return 0; }"),
  (false, "int f(int x){ switch (x) { case 1 / 0: return 1; } return 0; }"),
  (false, "int f(int x){ switch (x) { case 2: case 1 + 1: return 1; } return 0; }"),
  (false, "int f(int x){ switch (x) { case -2147483647 - 1 - 1: return 1; } return 0; }"),
  (true,  "int f(int x){ switch (x) { case 0u - 1: return 1; } return 0; }"),
  (true,  "int f(int x){ switch (x) { case (1 ? 2 : 1 / 0): return 1; case (0 && 2147483647 + 1): return 2; case (1 || (1 / 0 ? 3 : 4) > 3): return 3; case (0 ? (1 / 0 ? 3 : 4) : 5): return 4; } return 0; }"),
  (true,  "_Static_assert(((1 ? 1 : 0L) << 40) != 0, \"long\"); int f(void){ return 0; }"),
  (false, "int f(int x){ switch (x) { case (1 / 0 ? 1 : 2): return 1; } return 0; }"),
  (false, "int f(int x){ switch (x) { case (int)(0 && x): return 1; } return 0; }"),
  (false, "int f(int x){ switch (x) { case ((0 && x) ? 1 : 2): return 1; } return 0; }"),
  (false, "_Static_assert((2147483647 + 1) ? 1 : 1, \"x\"); int f(void){ return 0; }"),
  (false, "_Static_assert(1); int f(void){ return 0; }"),
  (true,  "int f(int x){ switch (x) { _Static_assert(1, \"a\"); case 1: x = 2; _Static_assert(1, \"b\"); return x; } return 0; }"),
  (true,  "int g(int N){ int MAX = N; return MAX; } enum { N = 3, MAX = 10, LIMIT = MAX * 2 }; _Static_assert(N == 3, \"n\"); int f(int x){ return x + LIMIT; }"),
  (true,  "int f(int n){ int x = n; int *p = &x; int *r = (int *)(1 ? 0 : 0); int *s = n ? &x : (1 ? 0 : 0); return (p == (1 ? 0 : 0)) + ((0 ? 1 : 0) == p) + (r == 0) + (s == p); }"),
  (false, "int f(int a[const 3], int n){ a = a + 1; return n; }"),
  (false, "int f(int a[-1], int n){ return n; }"),
  (false, "int f(int a[0], int n){ return n; }"),
  (false, "int f(int x){ switch (x) { case (1 ? 2 : x): return 1; } return 0; }"),
  (true,  "long f(int *p, const int *q){ return p - q; }"),
  (true,  "int f(const int *p, int *q){ return (p < q) + (p >= q); }"),
  (false, "int f(int *p, long *q){ return p < q; }"),
  (false, "long f(int *p, unsigned *q){ return p - q; }"),
  (false, "int f(int (*p)[3], int (*q)[4]){ return p <= q; }"),
  (false, "int f(int *p){ return p > 0; }"),
  (false, "long f(int *p, int n){ return n - p; }"),
  (true,  "enum { N = sizeof(long) * 2 }; _Static_assert(_Alignof(long) == 8, \"a\"); int f(int x){ char b[N + sizeof(int[3])]; b[0] = 1; switch (x) { case sizeof(short): return b[0]; } return (int)sizeof b; }"),
  (true,  "int f(int x){ int a[4]; long n = sizeof a / sizeof a[0] + sizeof(int (*)[3]) + sizeof &x; return (int)n + x; }"),
  (false, "int f(int x){ return (int)sizeof(void) + x; }"),
  (false, "int f(int x){ return (int)sizeof(int[0]) + x; }"),
  (false, "int f(int x){ const int c = 1; return (int)sizeof(c = 2) + x; }"),
  (false, "int f(int x){ return (int)sizeof(enum U) + x; }"),
  (false, "enum E { A = sizeof(enum E) }; int f(int x){ return A + x; }"),
  (false, "int f(int x){ return (int)sizeof(char[0x4000000000000000][2]) + x; }"),
  -- structs and unions (C11 6.5.2.3, 6.5.16.1p1, 6.3.2.1p1, 6.8.4.1p1)
  (true,  "struct p { int x; long y; }; struct p mk(int k){ struct p r; r.x = k; r.y = k; return r; } int f(int k){ struct p a = mk(k); struct p *q = &a; q->y += a.x; return (int)q->y; }"),
  (true,  "union u { int i; unsigned char b[4]; }; int f(int k){ union u v; v.i = k; return v.b[0]; }"),
  (true,  "struct n { int v; struct n *next; }; int f(int k){ struct n a; struct n b; a.v = k; a.next = &b; b.v = 1; b.next = 0; return a.next->v + (a.next->next == 0); }"),
  (true,  "struct p { int x; }; int g(const struct p *q){ return q->x; } int f(int k){ struct p b; b.x = k; return g(&b); }"),
  (false, "struct cp { const int id; int v; }; int f(int k){ struct cp x; struct cp y; y.v = k; x = y; return x.v; }"),
  (false, "struct cp { const int id; int v; }; struct w { struct cp c; }; int f(int k){ struct w x; struct w y; y.c.v = k; x = y; return x.c.v; }"),
  (false, "struct cp { const int id; int v; }; int f(int k){ struct cp x; x.id = k; return x.id; }"),
  (false, "struct p { int x; }; int f(int k){ struct p a; a.x = k; return a.z; }"),
  (false, "int f(int k){ int a = k; return a.x; }"),
  (false, "struct p { int x; }; struct q { int x; }; int f(int k){ struct p a; struct q b; a.x = k; b = a; return b.x; }"),
  (false, "struct p { int x; }; int f(int k){ struct p a; a.x = k; struct p *q = &a; return q.x; }"),
  (false, "struct p { int x; }; int f(int k){ struct p a; a.x = k; return a->x; }"),
  (false, "struct p { int x; }; int f(int k){ const struct p a; struct p b; b.x = k; a = b; return a.x; }"),
  (false, "struct p { int x; }; int f(int k){ struct p a; a.x = k; if (a) return 1; return 0; }"),
  (true,  "int g = 1; int f(void){ return g; }"),
  (true,  "int g; int *p = &g; int f(void){ return *p; }"),
  (true,  "int a[3]; int *p = a + 3; int f(void){ return p != 0; }"),
  (true,  "struct s { int x; int y; } v; int *p = &v.y; int f(void){ return *p; }"),
  (true,  "int f(void){ static int c; c = c + 1; return c; }"),
  (true,  "int f(void){ static int c = 2 * 3; return c; }"),
  (true,  "int g; int g = 1; int f(void){ return g; }"),
  (true,  "extern int g; int g = 2; int f(void){ return g; }"),
  (true,  "int f(void){ extern int q; return q; } int q = 3;"),
  (true,  "static int g = 1; extern int g; int f(void){ return g; }"),
  (true,  "int f(int x){ register int r = x; return r; }"),
  (true,  "const int k = 5; int f(void){ return k; }"),
  (true,  "int m[2][3]; int *p = &m[1][2]; int f(void){ return *p; }"),
  (true,  "int *p = 0; int f(void){ return p == 0; }"),
  (true,  "int f(void){ static int a[5]; static int n = sizeof a / sizeof a[0]; return n + a[0]; }"),
  (true,  "int f(void){ int b[4]; static int n = sizeof b; b[0] = 1; return n + b[0]; }"),
  (true,  "typedef int I; extern I x; int x = 2; int f(void){ return x; }"),
  (true,  "typedef int I; int x = 2; int f(void){ extern I x; return x; }"),
  (true,  "extern int y; int f(int y){ return y; }"),
  (true,  "int n = 4; int f(int n){ return n * 2; }"),
  (true,  "extern int x; int f(void){ return (int)sizeof x; }"),
  (true,  "int f(void){ extern int g; static int *p = &g; return *p; } int g = 3;"),
  (true,  "enum e { n_1 = 5 }; int f(void){ static int n; n = n + 1; return n + n_1; }"),
  (true,  "int f(void){ extern long q; return (int)sizeof q; }"),
  (true,  "long g(void){ return 1; } int n1 = sizeof g(); int f(void){ return n1; }"),
  (false, "int h = 1; int g = h; int f(void){ return g; }"),
  (false, "int f(int x){ static int c = x; return c; }"),
  (false, "int g = 1; int g = 2; int f(void){ return g; }"),
  (false, "static int g; int g; int f(void){ return g; }"),
  (false, "int g; static int g; int f(void){ return g; }"),
  (false, "int f; int f(void){ return 0; }"),
  (false, "int f(int x){ register int r = x; int *p = &r; return *p; }"),
  (false, "const int k = 5; int f(void){ k = 1; return k; }"),
  (false, "int g = 2147483647 + 1; int f(void){ return g; }"),
  (false, "int f(void){ for (static int i = 0; i < 1; i++) {} return 0; }"),
  (false, "int g; long *p = &g; int f(void){ return *p != 0; }"),
  (false, "int q = 3; int f(void){ extern long q; return (int)q; }"),
  (false, "int g; int *p = 5; int f(void){ return *p; }"),
  (false, "int g; int *p = &g; int *q = p; int f(void){ return *q; }"),
  (false, "int f(void){ extern int g; g = 3; return 0; } static int g;"),
  (false, "int f(register int x){ int *p = &x; return *p; }"),
  (false, "auto int x = 3; int f(void){ return x; }"),
  (false, "int f(void){ static auto int c; return c; }"),
  (false, "int x = 2; long x; int f(void){ return x; }"),
  (false, "int f(void){ return g; } int g;"),
  (false, "int g(void){ return 1; } int f(void){ extern int g; return 0; }"),
  (true, "int f(void){ int a[3] = {1, 2, 3}; return a[2]; }"),
  (true, "int f(void){ int a[] = {1, 2, 3}; return (int)sizeof a; }"),
  (true, "int f(void){ int a[4] = {[2] = 1, [0] = 3}; return a[0]; }"),
  (true, "struct P { int x; int y; }; int f(void){ struct P p = {.y = 2, .x = 1}; return p.x; }"),
  (true, "struct P { int x; int y; }; int f(void){ struct P p = {1, 2}; struct P q = p; return q.y; }"),
  (true, "union U { int i; char c; }; int f(void){ union U u = {.c = 1}; return u.c; }"),
  (true, "union U { int i; char c; }; int f(void){ union U u = {3}; return u.i; }"),
  (true, "int f(void){ int a[2][2] = {{1, 2}, {3, 4}}; return a[1][0]; }"),
  (true, "int f(void){ int x = {3}; return x; }"),
  (true, "int f(void){ int y = 1; int *p[2] = {&y, 0}; return *p[0]; }"),
  (true, "static int t[] = {1, 2}; int f(void){ return t[1]; }"),
  (true, "static int t[3] = {[1] = 5}; int *p[] = {&t[1], t}; int f(void){ return *p[0]; }"),
  (true, "struct P { int x; int y; }; static struct P ps[] = {{1, 2}, {3, 4}}; int f(void){ return ps[1].x; }"),
  (true, "int f(void){ static int a[] = {[4] = 1}; return (int)sizeof a; }"),
  (true, "struct P { int x; int y; }; struct Q { struct P p; int n; }; int f(void){ struct Q q = {.p.y = 1, .n = 2}; return q.p.y; }"),
  (true, "enum { N = 2 }; int f(void){ int a[N + 1] = {[N] = 7}; return a[N]; }"),
  (true, "struct N { struct N *n; int v; }; static struct N a = {&a, 1}; int f(void){ return a.n->v; }"),
  (true, "int f(void){ int a[2] = {0}; return a[1]; }"),
  (true, "struct P { int x; int y; }; int f(void){ struct P p = {0}; return p.y; }"),
  (false, "int f(void){ int a[2] = {1, 2, 3}; return a[0]; }"),
  (false, "int f(void){ int a[] = {}; return 0; }"),
  (false, "int f(void){ int x = {1, 2}; return x; }"),
  (false, "struct P { int x; int y; }; int f(void){ struct P p = {.z = 1}; return p.x; }"),
  (false, "int f(void){ int a[2] = {[2] = 1}; return a[0]; }"),
  (false, "int f(void){ int a[2] = {[-1] = 1}; return a[0]; }"),
  (false, "int f(void){ int y = 1; int a[2] = {[y] = 1}; return a[0]; }"),
  (false, "int f(void){ int a[]; return 0; }"),
  (false, "int f(void){ int a[] = 1; return 0; }"),
  (false, "struct P { int x; int y; }; int f(void){ struct P p = {1, 2, 3}; return p.x; }"),
  (false, "union U { int i; char c; }; int f(void){ union U u = {1, 2}; return u.i; }"),
  (false, "int f(void){ int a[2] = {.x = 1}; return a[0]; }"),
  (false, "struct P { int x; int y; }; int f(void){ struct P p = {[0] = 1}; return p.x; }"),
  (false, "int y; static int t[1] = {y}; int f(void){ return t[0]; }"),
  (false, "int f(void){ int y = 1; static int t[1] = {y}; return t[0]; }"),
  (false, "struct P { int x; int y; }; int f(void){ struct P p = {1, 2}; int x = p; return x; }"),
  (false, "struct P { int x; int y; }; int f(void){ int x = 1; struct P p = x; return p.x; }"),
  (false, "int f(void){ int y = 1; int *p[1] = {y}; return 0; }"),
  (false, "int f(void){ const int a[2] = {1, 2}; a[0] = 3; return a[0]; }"),
  (false, "int f(void){ int x = {}; return x; }"),
  (false, "int f(void){ int x = {[0] = 1}; return x; }"),
  (true,  "int a[3]; int a[] = {1, 2, 3}; int f(void){ return a[2] + (int)sizeof a; }"),
  (false, "int a[] = {1, 2}; int a[3]; int f(void){ return a[0]; }"),
  (false, "int f(void){ int a[] = {1, (int)sizeof a}; return a[1]; }"),
  (false, "int f(void){ static int a[] = {1, (int)sizeof a}; return a[1]; }"),
  (true,  "int f(void){ int a[] = {1, (int)sizeof a[0]}; return a[1]; }"),
  (true,  "int f(void){ char s[] = \"abc\"; return (int)sizeof s; }"),
  (true,  "int f(void){ char s[8] = {\"ab\"}; return s[7]; }"),
  (true,  "int f(void){ const char *p = \"ab\" \"cd\"; return p[3]; }"),
  (true,  "int f(void){ return \"abc\"[1]; }"),
  (true,  "int f(void){ return (int)sizeof \"abc\"; }"),
  (true,  "int f(void){ char (*p)[4] = &\"abc\"; return (*p)[0]; }"),
  (true,  "int f(void){ unsigned char u[] = \"\\xff\"; return u[0]; }"),
  (true,  "int f(void){ signed char c[] = \"\\x7f\"; return c[0]; }"),
  (true,  "static const char *t[] = {\"a\", \"bc\", 0}; int f(void){ return t[1][1]; }"),
  (true,  "struct R { char n[4]; const char *p; }; static struct R r = {\"ab\", \"cd\"}; int f(void){ return r.p[1] + r.n[0]; }"),
  (true,  "int f(void){ char s[2][3] = {\"ab\", \"c\"}; return s[1][0]; }"),
  (true,  "int f(void){ char *p = \"a\\0b\"; return p[2]; }"),
  (false, "int f(void){ char s[2] = \"abc\"; return s[0]; }"),
  (false, "int f(void){ int a[] = \"abc\"; return a[0]; }"),
  (false, "int f(void){ int a[4] = \"abc\"; return a[0]; }"),
  (false, "int f(void){ char a[] = {\"ab\", \"cd\"}; return a[0]; }"),
  (false, "int f(void){ char *p = \"\\q\"; return p != 0; }"),
  (false, "int f(void){ char *p = \"\\x100\"; return p != 0; }"),
  (false, "int f(void){ char *p = \"\\400\"; return p != 0; }"),
  (false, "int f(void){ char s[4]; s = \"abc\"; return s[0]; }"),
  (false, "struct R { char s[2]; }; int f(void){ struct R r = {\"abc\"}; return r.s[0]; }"),
  (true,  "int f(void){ int *p = (int[]){1, 2, 3}; return p[2]; }"),
  (true,  "struct P { int x, y; }; int f(void){ struct P *p = &(struct P){1, 2}; return p->y; }"),
  (true,  "int f(void){ return (int[]){4, 5}[1]; }"),
  (true,  "struct P { int x, y; }; int f(void){ return (struct P){.y = 2}.y; }"),
  (true,  "int f(void){ return (int)sizeof (int[]){1, 2, 3}; }"),
  (true,  "int *g = (int[]){1, 2}; int f(void){ return g[1]; }"),
  (true,  "static const int *g = (const int[]){1, 2}; int f(void){ return g[0]; }"),
  (true,  "int f(int c){ int *p = c ? (int[]){1} : (int[]){2}; return *p; }"),
  (true,  "int f(void){ (int){1} = 2; return ++(int){3}; }"),
  (true,  "int f(void){ const char *s = (const char[]){\"ab\"}; return s[1]; }"),
  (true,  "int f(void){ int **pp = (int *[]){(int[]){1}}; return **pp; }"),
  (false, "int f(void){ return ((int[2]){1, 2, 3})[0]; }"),
  (false, "int f(void){ static int *p = (int[]){1}; return *p; }"),
  (false, "int f(int n){ return ((int[n]){0})[0]; }"),
  (false, "int f(void){ return ((int[]){})[0]; }"),
  (false, "int f(void){ (const int){1} = 2; return 0; }"),
  (false, "int f(void){ int *p = (int[]){\"ab\"}; return p[0]; }"),
  (false, "struct P { int x; }; int f(void){ return (struct P){1}.z; }"),
  (false, "int f(void){ int *p = &(int[]){1, 2}; return *p; }"),
  -- an overridden item is still checked
  (false, "struct P { int x; }; int f(void){ struct P p = {1}; int a[1] = {[0] = p, [0] = 2}; return a[0]; }"),
  (false, "struct P { int x; }; int f(void){ struct P p = {1}; return (int[1]){[0] = p, [0] = 2}[0]; }"),
  -- void: functions, expressions, pointers (6.2.5p19, 6.3.2.2, 6.3.2.3p1)
  (true,  "void g(int *p){ *p = 1; } int f(void){ int x = 0; g(&x); return x; }"),
  (true,  "void g(int *p){ if (*p) return; *p = 2; } int f(void){ int x = 0; g(&x); return x; }"),
  (true,  "int f(int x){ (void)x; return 1; }"),
  (true,  "int f(void){ int x = 1; void *v = &x; int *p = v; return *p; }"),
  (true,  "int f(void){ int x = 1; void *v = &x; return *(int *)v; }"),
  (true,  "int f(void){ int x = 1; const void *v = &x; const int *p = v; return *p; }"),
  (true,  "int f(void){ int x = 1; int *p = &x; void *v = p; return v == p; }"),
  (true,  "int f(void){ int x = 1; void *v = &x; return v != 0; }"),
  (true,  "int f(void){ void *v = (void *)0; return v == 0; }"),
  (true,  "int f(void){ int *p = (void *)0; return p == 0; }"),
  (true,  "void *g(void *p){ return p; } int f(void){ int x = 4; int *p = g(&x); return *p; }"),
  (true,  "int f(void){ int x = 0x01020304; unsigned char *b = (unsigned char *)&x; return b[0]; }"),
  (true,  "int f(void){ int a[2] = {1, 2}; void *p = &a[0]; void *q = &a[1]; return p < q; }"),
  (true,  "int f(int c){ int x = 1; void *v = &x; int *p = &x; void *r = c ? v : p; return r == v; }"),
  (true,  "int g(int *p){ return *p; } int f(int c){ int x = 1; c ? (void)g(&x) : (void)0; return x; }"),
  (true,  "int f(void){ int x = 1; return ((void)0, x); }"),
  (true,  "int f(void){ int x = 3; long *l = (long *)&x; int *p = (int *)l; return *p; }"),
  (true,  "int f(void){ int x = 1; const void *v = &x; return v == (void *)&x; }"),
  (true,  "void g(void){ } int f(void){ g(); return 0; }"),
  (false, "int f(void){ int x = 1; void *v = &x; return *v; }"),
  (false, "int f(void){ int x = 1; void *v = &x; v = v + 1; return 0; }"),
  (false, "int f(void){ int a[2]; void *v = a; v++; return 0; }"),
  (false, "int f(void){ int a[2]; void *v = a; void *w = a; return (int)(v - w); }"),
  (false, "int f(void){ int a[2]; void *v = a; v += 1; return 0; }"),
  (false, "int f(void){ int a[2]; void *v = a; return ((char *)v)[0] + (v[0], 0); }"),
  (false, "int f(void){ return (int)sizeof(void); }"),
  (false, "int f(void){ void *v = 0; return (int)sizeof(*v); }"),
  (false, "int f(void){ void x; return 0; }"),
  (false, "struct S { void v; }; int f(void){ return 0; }"),
  (false, "int f(void){ void *v = 0; int x = (void)0; return x + (v != 0); }"),
  (false, "void g(void){ return 1; } int f(void){ g(); return 0; }"),
  (false, "int g(void){ return; } int f(void){ return g(); }"),
  (false, "int f(void){ int x = 1; const void *v = &x; int *p = v; return *p; }"),
  (false, "int f(void){ int x = 1; return x + (void)0; }"),
  (false, "void g(void){ } int f(void){ return g(); }"),
  (false, "int f(void){ int x = 1; int y = (int)(void)x; return y; }"),
  (false, "void g(void){ } int f(void){ int x = g(); return x; }"),
  (false, "int f(int c){ int x = 1; return c ? (void)0 : x; }"),
  (true,  "int f(int k){ int a = 5; int *q = &a; return *(k ? q : (void *)0); }"),
  (false, "int f(void){ return (int)_Alignof(void); }"),
  -- casts between pointers and integers (6.3.2.3p5, p6); a narrowing one
  -- is no oracle case, since -Wpointer-to-int-cast and -Wint-to-pointer-cast
  -- are on by default and these builds use -Werror
  (true,  "int f(void){ int x = 1; unsigned long u = (unsigned long)&x; int *p = (int *)u; return *p; }"),
  (true,  "int f(void){ int x = 1; return (unsigned long)&x != 0; }"),
  (true,  "typedef unsigned long uintptr_t; int f(void){ int x = 1; uintptr_t u = (uintptr_t)&x; return *(int *)u; }"),
  (false, "int f(void){ int x = 1; unsigned long u = &x; return (int)u; }"),
  (false, "int f(void){ unsigned long u = 4096; int *p = u; return *p; }"),
  (false, "struct S { int x; }; int f(void){ struct S s; s.x = 1; int *p = (int *)s; return *p; }"),
  -- the allocation functions declared at file scope (7.22.3); a definition
  -- of one is no oracle case, since gcc and clang accept it (runHeapDecls)
  (true,  "void *malloc(unsigned long); void *calloc(unsigned long, unsigned long);\n" ++
          "void *realloc(void *, unsigned long); void free(void *);\n" ++
          "int f(void){ int *p = malloc(4); p = realloc(p, 8); char *c = calloc(4, 1);\n" ++
          "p[0] = 1; int r = p[0] + c[0]; free(p); free(c); return r; }"),
  (true,  "typedef unsigned long size_t; void *malloc(size_t);\nvoid free(void *);\n" ++
          "int f(void){ int *p = malloc(sizeof(int)); if (!p) { return 0; } *p = 2;\n" ++
          "int r = *p; free(p); return r; }"),
  (true,  "void free(void *); int f(void){ free(0); return 0; }"),
  (true,  "void *calloc(unsigned long, unsigned long); void free(void *);\n" ++
          "int f(void){ char *c = calloc(2, 3); int r = c ? c[5] : 0; free(c); return r; }"),
  (false, "void *malloc(int); int f(void){ return 0; }"),
  (false, "int malloc(unsigned long); int f(void){ return 0; }"),
  (false, "int f(void){ int *p = malloc(4); return p != 0; }"),
  (false, "void free(void *); int f(void){ int x = 1; free(&x, 1); return x; }"),
  -- a parameter's own qualifier is not part of the prototype (6.7.6.3p15)
  (true,  "typedef unsigned long size_t; void *malloc(const size_t n); void free(void *const p);\n" ++
          "int f(void){ int *p = malloc(4); free(p); return 0; }"),
  -- a call before the declaration calls an undeclared function (6.5.1p2)
  (false, "int f(void){ int *p = malloc(4); return p != 0; }\nvoid *malloc(unsigned long);"),
  (false, "void *g(void){ return malloc(4); }\nvoid *malloc(unsigned long); void free(void *);\n" ++
          "int f(void){ void *p = malloc(4); free(p); free(g()); return 0; }"),
  -- pointers to functions (6.2.5p20, 6.7.6.1); a cast between two function
  -- pointer types C does not make compatible is no oracle case, since
  -- -Wcast-function-type is on under -Wextra and these builds use -Werror,
  -- and neither is a cast between a function pointer and an integer, which
  -- 6.3.2.3p5 and p6 leave to the implementation and gcc and clang accept
  (true,  "int f(void){ int (*fp)(int) = 0; return fp == 0; }"),
  (true,  "int g(int (*p)(int)){ return p == 0; } int f(void){ return g(0); }"),
  (true,  "struct S { int (*op)(int); }; int f(void){ struct S s; s.op = 0; return s.op == 0; }"),
  (true,  "int f(void){ int (*tab[2])(int) = {0, 0}; return tab[0] == 0; }"),
  (true,  "typedef int (*fp_t)(int); int f(void){ fp_t t = 0; return t == 0; }"),
  (true,  "int f(void){ int (*p)(int) = 0; int (*q)(const int) = (int (*)(const int))p;\n" ++
          "return q == 0; }"),
  (true,  "int f(void){ int (*p)(int) = (int (*)(int))0; return p == 0; }"),
  (true,  "int f(void){ int (*const p)(int) = 0; return p == 0; }"),
  (true,  "int f(void){ int (*p)(int) = 0; int n = 0; if (p) { n = 1; } return (p == 0) + !p + n; }"),
  (true,  "int (*g(int (*p)(int)))(int){ return p; } int f(void){ return g(0) == 0; }"),
  (false, "int f(void){ int (*fp)(int) = 0; void *v = fp; return v == 0; }"),
  (false, "int f(void){ void *v = 0; int (*fp)(int) = v; return fp == 0; }"),
  -- nor compared with one, nor an arm beside one (6.5.9p2, 6.5.15p3)
  (false, "int f(void){ int (*fp)(int) = 0; void *vp = 0; return fp == vp; }"),
  (false, "int f(void){ int (*fp)(int) = 0; void *vp = 0; return vp != fp; }"),
  (false, "int f(int k){ int (*fp)(int) = 0; void *vp = 0; return (k ? fp : vp) == 0; }"),
  (false, "int f(int k){ int (*fp)(int) = 0; const void *vp = 0; return (k ? vp : fp) == 0; }"),
  (false, "int f(void){ int (*fp)(int) = 0; int (*gp)(int) = fp + 1; return gp == 0; }"),
  (false, "int f(void){ int (*fp)(int) = 0; return fp[0]; }"),
  (false, "int f(void){ int (*p)(int) = 0; int (*q)(int) = 0; return p < q; }"),
  (false, "int f(void){ int (*p)(int) = 0; int (*q)(int) = 0; return (int)(p - q); }"),
  (false, "int f(void){ int (*fp)(int) = 0; return (int)sizeof *fp; }"),
  (false, "int g(int); int f(void){ int h = g; return h; }"),
  -- a function designator is a pointer to the function (6.3.2.1p4), by &
  -- and by * too (6.5.3.2p3, p4), and an address constant (6.6p9)
  (true,  "int g(int x){ return x; } int f(void){ int (*fp)(int) = g; return fp == 0; }"),
  (true,  "int g(int x){ return x; } int f(void){ int (*fp)(int) = &g; return fp == 0; }"),
  (true,  "int g(int x){ return x; } int f(void){ int (*fp)(int) = *g; return fp == 0; }"),
  (true,  "int g(int x){ return x; } int f(void){ int (*fp)(int) = **g; return fp == 0; }"),
  (true,  "int g(int x){ return x; } int f(void){ int (*fp)(int) = 0; return fp == g; }"),
  (true,  "int g(int x){ return x; } int h(int x){ return -x; }\n" ++
          "int f(void){ int (*t[2])(int) = {g, &h}; return t[0] == g; }"),
  (true,  "int g(int x){ return x; } static int (*p)(int) = g; int f(void){ return p == &g; }"),
  (true,  "int g(int x){ return x; } int h(int (*p)(int)){ return p == g; } int f(void){ return h(g); }"),
  (true,  "int g(int x){ return x; } int h(int x){ return -x; }\n" ++
          "int f(int k){ int (*p)(int) = k ? g : h; return p == h; }"),
  (false, "int g(int x){ return x; } int f(void){ g = 0; return 0; }"),
  (false, "int g(int x){ return x; } int f(void){ return (int)sizeof g; }"),
  (false, "int g(int x){ return x; } int f(void){ int (*p)(int) = g + 1; return p == 0; }"),
  (false, "int g(int x){ return x; } int f(void){ int (*p)(int) = &g + 1; return p == 0; }"),
  (false, "int g(int x){ return x; } int f(void){ int n = g; return n; }"),
  (false, "int g(int x){ return x; } int f(void){ long (*p)(long) = g; return p == 0; }"),
  (false, "int g(int x){ return x; } int f(void){ long (*p)(int) = g; return p == 0; }"),
  (false, "int g(int x){ return x; } int f(void){ int (*p)(unsigned) = g; return p == 0; }"),
  -- a call through one: an argument per parameter, each assignable (6.5.2.2p2)
  (false, "int g(int x){ return x; } int f(void){ int (*p)(int) = g; return p(1, 2); }"),
  (false, "int g(int x){ return x; } int f(void){ int (*p)(int) = g; return p(); }"),
  (false, "int g(int *x){ return *x; } int f(void){ long l = 1; int (*p)(int *) = g; return p(&l); }"),
  -- bit-fields of the types 6.7.2.1p5 names, laid out as the ABI (3.1.2)
  -- lays them: adjacent ones share a unit, one never straddles its unit,
  -- int : 0 ends one, an unnamed one pads and does not align the struct
  (true,  "struct S { unsigned a : 3; unsigned b : 5; unsigned c : 8; };\n" ++
          "_Static_assert(sizeof(struct S) == 4, \"\"); _Static_assert(_Alignof(struct S) == 4, \"\");\n" ++
          "int f(void){ return 0; }"),
  (true,  "struct S { unsigned a : 30; unsigned b : 4; }; _Static_assert(sizeof(struct S) == 8, \"\");\n" ++
          "int f(void){ return 0; }"),
  (true,  "struct S { int a : 3; int : 0; int b : 3; }; _Static_assert(sizeof(struct S) == 8, \"\");\n" ++
          "int f(void){ return 0; }"),
  (true,  "struct S { _Bool a : 1; unsigned : 7; signed int b : 2; };\n" ++
          "_Static_assert(sizeof(struct S) == 4, \"\"); _Static_assert(_Alignof(struct S) == 4, \"\");\n" ++
          "int f(void){ return 0; }"),
  (true,  "struct S { _Bool a : 1; int : 9; };\n" ++
          "_Static_assert(sizeof(struct S) == 2, \"\"); _Static_assert(_Alignof(struct S) == 1, \"\");\n" ++
          "int f(void){ return 0; }"),
  (true,  "union U { unsigned a : 3; int b : 12; };\n" ++
          "_Static_assert(sizeof(union U) == 4, \"\"); _Static_assert(_Alignof(union U) == 4, \"\");\n" ++
          "int f(void){ return 0; }"),
  (false, "struct S { unsigned a : 3; unsigned b : 5; }; _Static_assert(sizeof(struct S) == 1, \"\");\n" ++
          "int f(void){ return 0; }"),
  -- 6.7.2.1p4: a width at most the type's, not negative, 0 only unnamed
  (false, "struct S { int b : 33; }; int f(void){ return 0; }"),
  (false, "struct S { int b : -1; }; int f(void){ return 0; }"),
  (false, "struct S { int a; int b : 0; }; int f(void){ return 0; }"),
  (false, "struct S { _Bool b : 2; }; int f(void){ return 0; }"),
  -- 6.7.2.1p8: a struct with no named member
  (false, "struct s { int : 3; }; int f(void){ return 0; }"),
  -- a bit-field read and stored (6.3.1.1p2, 6.5.16.1p2), but with no
  -- address or size (6.5.3.2p1, 6.5.3.4p1), and an int, never a pointer
  (true,  "struct S { int a; unsigned b : 3; }; int f(void){ struct S s = {0, 0}; s.b = 5; return s.b; }"),
  (true,  "struct S { _Bool t : 1; signed int b : 4; }; int f(void){ struct S s = {0, 0}; s.b++; return s.b; }"),
  (true,  "struct S { int a; unsigned b : 5; }; int f(void){ struct S s = {1, 2}; s.b += 3; return s.b; }"),
  (true,  "struct S { int a; int b : 4; }; int f(void){ struct S s = {0, 0}; struct S *p = &s; p->b = 3; return s.b; }"),
  (true,  "struct S { _Bool t : 1; unsigned b : 3; }; int f(void){ struct S s = {1, 2}; if (s.t) return s.b; return 0; }"),
  (false, "struct S { int a; unsigned b : 3; }; int f(void){ struct S s = {0, 0}; return &s.b != 0; }"),
  (false, "struct S { int a; unsigned b : 3; }; int f(void){ struct S s = {0, 0}; return (int)sizeof s.b; }"),
  (false, "struct S { int a; unsigned b : 3; }; int g(int *p){ return *p; }\n" ++
          "int f(void){ struct S s = {0, 0}; return g(s.b); }"),
  -- #pragma pack: no member aligned past the pack value, the struct no
  -- further, and a packed struct inside an unpacked one at its own
  -- alignment; the same assertions with the unpacked sizes rejected
  (true,  "#pragma pack(1)\nstruct S { char c; int i; short s; };\n#pragma pack()\n" ++
          "struct T { char c; struct S s; int i; };\n" ++
          "_Static_assert(sizeof(struct S) == 7, \"\"); _Static_assert(_Alignof(struct S) == 1, \"\");\n" ++
          "_Static_assert(sizeof(struct T) == 12, \"\");\nint f(void){ return 0; }"),
  (true,  "#pragma pack(2)\nstruct S { char c; int i; };\n#pragma pack()\n" ++
          "struct T { char c; struct S s; };\n" ++
          "_Static_assert(sizeof(struct S) == 6, \"\"); _Static_assert(_Alignof(struct S) == 2, \"\");\n" ++
          "_Static_assert(sizeof(struct T) == 8, \"\");\nint f(void){ return 0; }"),
  (true,  "#pragma pack(push, 1)\nstruct S { char c; long long l; };\n#pragma pack(pop)\n" ++
          "struct T { char c; struct S s; };\n" ++
          "_Static_assert(sizeof(struct S) == 9, \"\"); _Static_assert(_Alignof(struct S) == 1, \"\");\n" ++
          "_Static_assert(sizeof(struct T) == 10, \"\");\nint f(void){ return 0; }"),
  (false, "#pragma pack(1)\nstruct S { char c; int i; short s; };\n#pragma pack()\n" ++
          "struct T { char c; struct S s; int i; };\n" ++
          "_Static_assert(sizeof(struct S) == 12, \"\"); _Static_assert(_Alignof(struct S) == 4, \"\");\n" ++
          "_Static_assert(sizeof(struct T) == 20, \"\");\nint f(void){ return 0; }"),
  (false, "#pragma pack(2)\nstruct S { char c; int i; };\n#pragma pack()\n" ++
          "struct T { char c; struct S s; };\n" ++
          "_Static_assert(sizeof(struct S) == 8, \"\"); _Static_assert(_Alignof(struct S) == 4, \"\");\n" ++
          "_Static_assert(sizeof(struct T) == 12, \"\");\nint f(void){ return 0; }"),
  (false, "#pragma pack(push, 1)\nstruct S { char c; long long l; };\n#pragma pack(pop)\n" ++
          "struct T { char c; struct S s; };\n" ++
          "_Static_assert(sizeof(struct S) == 16, \"\"); _Static_assert(_Alignof(struct S) == 8, \"\");\n" ++
          "_Static_assert(sizeof(struct T) == 24, \"\");\nint f(void){ return 0; }"),
  -- flexible array members: sizeof leaves the array out, with the padding
  -- after it, and the struct is as aligned as the element; the same
  -- assertions counting one element rejected; an allocation gives it room;
  -- sizeof of it, one not last, alone or in a union, an array of the
  -- struct and a list setting the array rejected
  (true,  "struct S { int n; char a[]; };\n" ++
          "_Static_assert(sizeof(struct S) == 4, \"\"); _Static_assert(_Alignof(struct S) == 4, \"\");\n" ++
          "int f(void){ return 0; }"),
  (true,  "struct S { char c; int a[]; };\n" ++
          "_Static_assert(sizeof(struct S) == 4, \"\"); _Static_assert(_Alignof(struct S) == 4, \"\");\n" ++
          "int f(void){ return 0; }"),
  (true,  "struct S { long n; char c; int a[]; };\n" ++
          "_Static_assert(sizeof(struct S) == 16, \"\"); _Static_assert(_Alignof(struct S) == 8, \"\");\n" ++
          "int f(void){ return 0; }"),
  (true,  "void *malloc(unsigned long);\nstruct S { int n; int a[]; };\n" ++
          "int f(void){ struct S *p = malloc(sizeof(struct S) + 4 * sizeof(int)); p->a[3] = 1; return 0; }"),
  (false, "struct S { int n; char a[]; };\n" ++
          "_Static_assert(sizeof(struct S) == 5, \"\"); _Static_assert(_Alignof(struct S) == 4, \"\");\n" ++
          "int f(void){ return 0; }"),
  (false, "struct S { char c; int a[]; };\n" ++
          "_Static_assert(sizeof(struct S) == 8, \"\"); _Static_assert(_Alignof(struct S) == 4, \"\");\n" ++
          "int f(void){ return 0; }"),
  (false, "struct S { long n; char c; int a[]; };\n" ++
          "_Static_assert(sizeof(struct S) == 20, \"\"); _Static_assert(_Alignof(struct S) == 8, \"\");\n" ++
          "int f(void){ return 0; }"),
  (false, "struct S { int n; int a[]; }; int f(struct S *p){ return (int)sizeof p->a; }"),
  (false, "struct S { int a[]; int n; }; int f(void){ return 0; }"),
  (false, "struct S { int a[]; }; int f(void){ return 0; }"),
  (false, "union S { int n; int a[]; }; int f(void){ return 0; }"),
  (false, "struct S { int n; int a[]; }; struct S xs[2]; int f(void){ return 0; }"),
  (false, "struct S { int n; int a[]; }; int f(void){ struct S s = {1, {2}}; return s.n; }"),
  -- one name for an enumeration constant and a function (6.7p3)
  (false, "enum e { g = 0 }; int g(int x){ return x; } int f(void){ return 0; }"),
  -- an object of internal linkage named after one (7.1.3p1), and one name
  -- for it, or an enumeration constant, and a declared function (6.7p3)
  (true,  "static int calloc = 3; int f(void){ return calloc; }"),
  (true,  "static int free = 3; extern int free; int f(void){ return free; }"),
  (true,  "enum e { realloc = 2 }; int f(void){ return realloc + 1; }"),
  (false, "void *calloc(unsigned long, unsigned long); static int calloc;\n" ++
          "int f(void){ return calloc; }"),
  (false, "static int calloc; void *calloc(unsigned long, unsigned long);\n" ++
          "int f(void){ return calloc; }"),
  (false, "void *malloc(unsigned long); enum e { malloc = 2 };\n" ++
          "int f(int k){ return malloc + k; }"),
  (false, "enum e { free = 1 }; void free(void *);\nint f(void){ return free + 3; }"),
  -- a label twice (6.8.1p3), a goto to no label (6.8.6.1p1), a continue
  -- in no loop (6.8.6.2p1), a label on a declaration (6.8.1), and the
  -- computed goto and label address C does not have
  -- a forward goto, a backward one and one out of a nested loop
  (true,  "int f(int k){ if (k) goto out; k = 2; out: return k; }"),
  (true,  "int f(int k){ int n = 0; again: n++; if (n < k) goto again; return n; }"),
  (true,  "int f(int k){ int i, j; for (i = 0; i < k; i++) for (j = 0; j < k; j++) " ++
          "if (i * j > 4) goto done; done: return k; }"),
  -- continue in each loop and through a switch, and the null statement
  (true,  "int f(int k){ int s = 0; for (int i = 0; i < k; i++) { if (i & 1) continue; s += i; } return s; }"),
  (true,  "int f(int k){ int s = 0; while (k-- > 0) { if (k & 1) continue; s += k; } return s; }"),
  (true,  "int f(int k){ int s = 0; do { if (--k & 1) continue; s += k; } while (k > 0); return s; }"),
  (true,  "int f(int k){ int s = 0; while (k-- > 0) { switch (k) { case 1: continue; default: s++; } } " ++
          "return s; }"),
  (true,  "void f(int *p){ if (!p) goto out; *p = 1; out: ; }"),
  -- clang's -Wempty-body passes a null body on its own line
  (true,  "int f(int k){ int i; for (i = 0; i < k; i++)\n  ;\n  return i; }"),
  (false, "int f(int k){ L: k++; L: return k; }"),
  (false, "int f(int k){ if (k) goto out; return k; }"),
  (false, "int f(int k){ if (k) continue; return k; }"),
  (false, "int f(int k){ switch (k) { case 1: continue; } return k; }"),
  (false, "int f(int k){ goto L; L: int x = k; return x; }"),
  (false, "int f(void *p){ goto *p; out: return 0; }"),
  (false, "int f(void){ void *p = &&out; out: return p != 0; }"),
  -- function declarations (6.7.6.3): a call before the definition, mutual
  -- recursion, a block-scope prototype, static and static inline
  -- functions, extern, and unnamed parameters (6.7.6.3p1)
  (true,  "int g(int x);\nint f(int k){ return g(k); }\nint g(int x){ return x + 1; }"),
  (true,  "int odd(int n);\nint even(int n){ return n == 0 ? 1 : odd(n - 1); }\n" ++
          "int odd(int n){ return n == 0 ? 0 : even(n - 1); }\nint f(int k){ return even(k); }"),
  (true,  "int f(int k){ int g(int); return g(k); }\nint g(int x){ return x; }"),
  (true,  "static int g(int x){ return x; }\nstatic inline int h(int x){ return x + 1; }\n" ++
          "int f(int k){ return g(k) + h(k); }"),
  (true,  "extern int g(int);\nint f(int k){ return g(k); }\nint g(int x){ return x; }"),
  (true,  "int g(int, int);\nint f(int k){ return g(k, 1); }\nint g(int a, int b){ return a + b; }"),
  -- incompatible declarations (6.7p4), both linkages (6.2.2p7), static in
  -- a block (6.7.1p7), and an identifier list in a declaration (6.7.6.3p3)
  (false, "int g(int);\nint g(long);\nint g(int x){ return x; }\nint f(int k){ return g(k); }"),
  (false, "int g(int);\nstatic int g(int x){ return x; }\nint f(int k){ return g(k); }"),
  (false, "int f(int k){ static int g(int); return g(k); }\nstatic int g(int x){ return x; }"),
  (false, "int g(a);\nint f(int k){ return k; }"),
  -- a definition not compatible with a declaration without a prototype
  -- (6.7.6.3p15); none is accepted, as -pedantic-errors rejects every such
  -- declaration (-Wstrict-prototypes)
  (false, "int g(); int g(char c) { return c; }"),
  (false, "int g(); long g(void) { return 0; }"),
  -- the repo's standard headers, the compilers reading the real ones; a
  -- FILE object or its size is no case, as glibc's FILE is complete
  (true,  "#include <stdio.h>\n#include <stdlib.h>\n#include <stddef.h>\n#include <limits.h>\n" ++
          "#include <stdbool.h>\n#include <stdint.h>\nint f(void){ size_t n = sizeof(int64_t); " ++
          "bool b = n == 8; FILE *p = stdout; int *q = NULL; " ++
          "return (p == stdout) + b + (q == NULL) + (EOF < 0) + (INT_MAX > 0); }"),
  (false, "#include <stdio.h>\nint f(void){ return putchar(1, 2); }"),
  -- 7.21.6's formats: the counterparts (7.16.1.1p2) and character
  -- pointers, and conversions C leaves undefined or whose argument does not
  -- take its type; scanf's %d into an unsigned int * is no case, as
  -- -pedantic-errors rejects it in gcc
  (true,  "#include <stdio.h>\nint f(int k){ unsigned u = 1; unsigned char uc = 2; char c = 3; long l = 4; " ++
          "signed char sb[4] = \"a\"; unsigned char ub[4] = \"b\"; char b[4] = \"c\"; " ++
          "int r = printf(\"%hhd %u %d %s %hd %zd %jd %td %x %c\\n\", k, k, u, ub, c, l, l, l, k, u); " ++
          "return r + scanf(\"%c %s %3[a-z]\", &uc, sb, b); }"),
  -- the floating conversions: a double and a promoted float, every flag,
  -- and l; an argument or a length they do not take
  (true,  "#include <stdio.h>\nint f(double d, float x, int k){ return printf(\"%f %f %+.3e %#g %-12a %0*.*lf\\n\", " ++
          "d, x, d, d, d, k, k, d); }"),
  (false, "#include <stdio.h>\nint f(int k){ return printf(\"%f\", k); }"),
  (false, "#include <stdio.h>\nint f(double d){ return printf(\"%d\", d); }"),
  (false, "#include <stdio.h>\nint f(double d){ return printf(\"%hf\", d); }"),
  (false, "#include <stdio.h>\nint f(double d){ return printf(\"%Lf\", d); }"),
  (false, "#include <stdio.h>\nint f(unsigned u){ return printf(\"%+u\", u); }"),
  (false, "#include <stdio.h>\nint f(int k){ return printf(\"% x\", k); }"),
  (false, "#include <stdio.h>\nint f(void){ return printf(\"%+s\", \"a\"); }"),
  (false, "#include <stdio.h>\nint f(int k){ return printf(\"%#d\", k); }"),
  (false, "#include <stdio.h>\nint f(unsigned u){ return printf(\"%#u\", u); }"),
  (false, "#include <stdio.h>\nint f(void){ return printf(\"%05s\", \"a\"); }"),
  (false, "#include <stdio.h>\nint f(void *p){ return printf(\"%020p\", p); }"),
  (false, "#include <stdio.h>\nint f(int k){ return printf(\"%.3c\", k); }"),
  (false, "#include <stdio.h>\nint f(void *p){ return printf(\"%.3p\", p); }"),
  (false, "#include <stdio.h>\nint f(int k){ return printf(\"%ld\", k); }"),
  (false, "#include <stdio.h>\nint f(long l){ return printf(\"%c\", l); }"),
  (false, "#include <stdio.h>\nint f(unsigned u){ return printf(\"%Lx\", u); }"),
  (false, "#include <stdio.h>\nint f(void *p){ return printf(\"%hp\", p); }"),
  (false, "#include <stdio.h>\nint f(unsigned u){ return printf(\"%zu\", u); }"),
  (false, "#include <stdio.h>\nint f(int k){ return printf(\"%d %d\", k); }"),
  (false, "#include <stdio.h>\nint f(int *p){ return scanf(\"%d %d\", p); }"),
  (false, "#include <stdio.h>\nint f(int *p){ return scanf(\"%ld\", p); }"),
  (true,  "#include <stdio.h>\nint f(float *x, double *d){ return scanf(\"%f %le %5lg\", x, d, d); }"),
  (false, "#include <stdio.h>\nint f(double *d){ return scanf(\"%f\", d); }"),
  (false, "#include <stdio.h>\nint f(float *x){ return scanf(\"%lf\", x); }")]

-- our own verdict: frontend-reject or any pipeline error means reject
private def pipelineAccepts (src : String) (path : String) : IO Bool := do
  -- C11 5.1.1.2p2: a source file ends in a new-line
  IO.FS.writeFile path (src ++ "\n")
  let feOut ← IO.Process.output { cmd := "python3", args := #["frontend/c_to_json.py", path] }
  if feOut.exitCode ≠ 0 then return false
  match (do
      let j ← Lean.Json.parse feOut.stdout
      (Lean.fromJson? j : Except String CProgram)) with
  | .error _ => return false
  | .ok prog =>
    match fullPipeline prog with
    | .ok _    => return true
    | .error _ => return false

private def runOracleTest : IO Unit := do
  let tmpDir := "/tmp/lean_ptr_oracle"
  let _ ← IO.Process.output { cmd := "mkdir", args := #["-p", tmpDir] }
  -- runProgramDiffTest's compiler list, with -pedantic-errors -c as specified
  let compilers : List (String × String × Array String) := [
    ("/usr/bin/gcc", "gcc",
      #["-std=c11", "-pedantic-errors", "-Wall", "-Wextra", "-Werror", "-c"]),
    ("/usr/bin/clang", "clang",
      #["-std=c11", "-pedantic-errors", "-Wall", "-Wextra", "-Werror", "-c"]) ]
  let mut idx : Nat := 0
  let mut failures : Nat := 0
  for (expectAccept, src) in oracleCases do
    let path := s!"{tmpDir}/case_{idx}.c"
    let ourVerdict ← pipelineAccepts src path
    let mut compilerVerdicts : List (String × Bool) := []
    for (compilerPath, compilerName, flags) in compilers do
      let objPath := s!"{tmpDir}/case_{idx}_{compilerName}.o"
      let cc ← IO.Process.output { cmd := compilerPath, args := flags ++ #[path, "-o", objPath] }
      compilerVerdicts := compilerVerdicts ++ [(compilerName, cc.exitCode == 0)]
    let allOk := ourVerdict == expectAccept &&
                 compilerVerdicts.all (fun (_, v) => v == expectAccept)
    if !allOk then
      failures := failures + 1
      IO.eprintln s!"accept/reject oracle case {idx} MISMATCH (expected {expectAccept}): \
        ours={ourVerdict} compilers={repr compilerVerdicts}\n  src: {src}"
    idx := idx + 1
  if failures > 0 then
    throw (IO.userError s!"accept/reject oracle: {failures} of {idx} cases disagree with C")
  IO.println s!"accept/reject oracle: all {idx} cases match C's verdict (pipeline, gcc, clang)"

def main : IO Unit := do
  let names ← corpusNames

  -- structural round-trip: toJson strips codeLoc nodes; compare stripLocsProgram v0 == v1
  for name in names do
    let text ← IO.FS.readFile s!"tests/golden/{name}.json"
    let j    ← ofExcept (Lean.Json.parse text)
    let v0 : CProgram ← ofExcept (Lean.fromJson? j)
    let v1 : CProgram ← ofExcept (Lean.fromJson? (Lean.toJson v0))
    if !(stripLocsProgram v0 == v1) then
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
  IO.println s!"all {names.length} goldens passed"

  -- input classification: six core programs must classify true
  for name in (["abs_i", "clamp01", "fact", "gcd", "max2", "sum_array"] : List String) do
    let prog ← parseGolden name
    if !coreNF prog then
      throw (IO.userError s!"coreNF: expected true for core program {name}")
    IO.println s!"{name}: input coreNF=true (core) ok"

  -- input classification: five surface programs must classify false
  for name in (["accumulate", "bin_search", "min3", "pow2sum", "weekday"] : List String) do
    let prog ← parseGolden name
    if coreNF prog then
      throw (IO.userError s!"coreNF: expected false for surface program {name}")
    IO.println s!"{name}: input coreNF=false (surface) ok"

  -- validate: every golden must pass well-formedness check
  for name in names do
    let prog ← parseGolden name
    match validate prog with
    | .ok _ => IO.println s!"{name}: validates ok"
    | .error le => throw (IO.userError s!"{name}: validate failed: {repr le.err}")

  -- negative validate: unbound variable
  let ubProg : CProgram := {
    file := "t.c", functions := [{
      name := "f", ret := .scalar ⟨true, .int_⟩ false, params := [],
      body := [.ret (.some (.var "x"))] }] }
  match validate ubProg with
  | .error { err := .UnboundVar _ _, .. } => IO.println "neg unbound-var: ok"
  | .ok _    => throw (IO.userError "neg unbound-var: expected error, got ok")
  | .error le => throw (IO.userError s!"neg unbound-var: wrong error: {repr le.err}")

  -- negative validate: call to unknown function
  let ukProg : CProgram := {
    file := "t.c", functions := [{
      name := "f", ret := .scalar ⟨true, .int_⟩ false, params := [],
      body := [.ret (.some (.call "g" []))] }] }
  match validate ukProg with
  | .error { err := .UnknownFunction _ _, .. } => IO.println "neg unknown-fn: ok"
  | .ok _    => throw (IO.userError "neg unknown-fn: expected error, got ok")
  | .error le => throw (IO.userError s!"neg unknown-fn: wrong error: {repr le.err}")

  -- negative validate: arity mismatch (g takes 1 param, called with 0)
  let arProg : CProgram := {
    file := "t.c", functions := [
      { name := "g", ret := .scalar ⟨true, .int_⟩ false, params := [⟨"x", .scalar ⟨true, .int_⟩ false⟩],
        body := [.ret (.some (.intlit 0 .dec ""))] },
      { name := "f", ret := .scalar ⟨true, .int_⟩ false, params := [],
        body := [.ret (.some (.call "g" []))] }] }
  match validate arProg with
  | .error { err := .ArityMismatch _ _ _, .. } => IO.println "neg arity-mismatch: ok"
  | .ok _    => throw (IO.userError "neg arity-mismatch: expected error, got ok")
  | .error le => throw (IO.userError s!"neg arity-mismatch: wrong error: {repr le.err}")

  -- negative validate: duplicate function name
  let dupProg : CProgram := {
    file := "t.c", functions := [
      { name := "f", ret := .scalar ⟨true, .int_⟩ false, params := [], body := [.ret (.some (.intlit 0 .dec ""))] },
      { name := "f", ret := .scalar ⟨true, .int_⟩ false, params := [], body := [.ret (.some (.intlit 1 .dec ""))] }] }
  match validate dupProg with
  | .error { err := .DuplicateFunction _, .. } => IO.println "neg dup-fn: ok"
  | .ok _    => throw (IO.userError "neg dup-fn: expected error, got ok")
  | .error le => throw (IO.userError s!"neg dup-fn: wrong error: {repr le.err}")

  -- negative validate: brk outside any loop context
  let brkOutProg : CProgram := {
    file := "t.c", functions := [{
      name := "f", ret := .scalar ⟨true, .int_⟩ false, params := [],
      body := [.brk, .ret (.some (.intlit 0 .dec ""))] }] }
  match validate brkOutProg with
  | .error { err := .BreakOutsideLoop _, .. } => IO.println "neg brk-outside-loop: ok"
  | .ok _    => throw (IO.userError "neg brk-outside-loop: expected error, got ok")
  | .error le => throw (IO.userError s!"neg brk-outside-loop: wrong error: {repr le.err}")

  -- negative validate: assign to const local variable
  let constLocalProg : CProgram := {
    file := "t.c", functions := [{
      name := "f", ret := .scalar ⟨true, .int_⟩ false, params := [],
      body := [
        .decl "c" (.scalar ⟨true, .int_⟩ true) (.some (.intlit 1 .dec "")),
        .assign "=" (.var "c") (.intlit 2 .dec ""),
        .ret (.some (.var "c")) ] }] }
  match validate constLocalProg with
  | .error { err := .AssignToConst "c" "f", .. } => IO.println "neg const-local-assign: ok"
  | .ok _    => throw (IO.userError "neg const-local-assign: expected AssignToConst, got ok")
  | .error le => throw (IO.userError s!"neg const-local-assign: wrong error: {repr le.err}")

  -- negative validate: assign to const parameter
  let constParamProg : CProgram := {
    file := "t.c", functions := [{
      name := "f", ret := .scalar ⟨true, .int_⟩ false,
      params := [⟨"a", .scalar ⟨true, .int_⟩ true⟩],
      body := [
        .assign "=" (.var "a") (.intlit 5 .dec ""),
        .ret (.some (.var "a")) ] }] }
  match validate constParamProg with
  | .error { err := .AssignToConst "a" "f", .. } => IO.println "neg const-param-assign: ok"
  | .ok _    => throw (IO.userError "neg const-param-assign: expected AssignToConst, got ok")
  | .error le => throw (IO.userError s!"neg const-param-assign: wrong error: {repr le.err}")

  -- negative validate: incdec on const variable
  let constIncdecProg : CProgram := {
    file := "t.c", functions := [{
      name := "f", ret := .scalar ⟨true, .int_⟩ false, params := [],
      body := [
        .decl "c" (.scalar ⟨true, .int_⟩ true) (.some (.intlit 0 .dec "")),
        .exprstmt (.incdec "++" "pre" (.var "c")),
        .ret (.some (.var "c")) ] }] }
  match validate constIncdecProg with
  | .error { err := .AssignToConst "c" "f", .. } => IO.println "neg const-incdec: ok"
  | .ok _    => throw (IO.userError "neg const-incdec: expected AssignToConst, got ok")
  | .error le => throw (IO.userError s!"neg const-incdec: wrong error: {repr le.err}")

  -- initConfig: max2 with x=3, y=5 yields correct Config
  let max2Prog ← parseGolden "max2"
  match validate max2Prog with
  | .error le => throw (IO.userError s!"initConfig: validate max2 failed: {repr le.err}")
  | .ok vp =>
    match initConfig vp "max2" [.scalar (vi32 3), .scalar (vi32 5)] with
    | .error e => throw (IO.userError s!"initConfig: init failed: {repr e}")
    | .ok cfg =>
      let max2Func ← match max2Prog.functions.head? with
        | .some f => pure f
        | .none   => throw (IO.userError "initConfig: max2 has no functions")
      if !(cfg.cont == .seq max2Func.body .stop) then
        throw (IO.userError "initConfig: cont does not match max2 body")
      if !(cfg.env.scalars.get? "x" == .some (.some (vi32 3))) then
        throw (IO.userError "initConfig: x not bound to vi32 3")
      if !(cfg.env.scalars.get? "y" == .some (.some (vi32 5))) then
        throw (IO.userError "initConfig: y not bound to vi32 5")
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
      name := "f", ret := .scalar ⟨true, .int_⟩ false, params := [],
      body := [
        .decl "x" (.scalar ⟨true, .int_⟩ false) .none,
        .for_ (.some (.decl "i" (.scalar ⟨true, .int_⟩ false) (.some (.intlit 0 .dec ""))))
              (.some (.binop "<" (.var "i") (.intlit 5 .dec "")))
              (.some (.exprstmt (.incdec "++" "post" (.var "i"))))
              [.assign "=" (.var "x") (.binop "+" (.var "x") (.var "i"))],
        .dowhile (.binop ">" (.var "x") (.intlit 0 .dec ""))
                 [.assign "=" (.var "x") (.binop "-" (.var "x") (.intlit 1 .dec ""))],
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
    .dowhile (.binop "<" (.var "x") (.intlit 10 .dec ""))
             [.assign "=" (.var "y") (.incdec "++" "post" (.var "x"))] ]
  let dwTempF : CFunc := { name := "f", ret := .scalar ⟨true, .int_⟩ false, params := [⟨"x", .scalar ⟨true, .int_⟩ false⟩, ⟨"y", .scalar ⟨true, .int_⟩ false⟩], body := dwTempBody }
  let dwTempProg : CProgram := { file := "t.c", functions := [dwTempF] }
  let dwTempElab := elabProg dwTempProg
  if progHasStmt (fun | .dowhile _ _ => true | _ => false) dwTempElab then
    throw (IO.userError "elab dowhile temp: dowhile found after elaboration")
  let dwElabBody := (dwTempElab.functions.head?.map (·.body)).getD []
  match dwElabBody with
  | [CStmt.whl (CExpr.intlit 1 .dec "") whlBody] =>
    let ctDecls := whlBody.filter (fun | .decl n _ _ => n.startsWith "__ct" | _ => false)
    if ctDecls.length != 1 then
      throw (IO.userError s!"elab dowhile temp: expected 1 __ct decl in loop body, got {ctDecls.length}")
    IO.println "elab dowhile temp: no dowhile, temp declared exactly once ok"
  | _ => throw (IO.userError s!"elab dowhile temp: unexpected body {repr dwElabBody}")

  -- corpus programs known to contain for/do-while: elaboration eliminates them
  -- not asserting full coreNF here: other surface constructs remain (incdec, etc.)
  for name in (["bin_search", "accumulate", "pow2sum"] : List String) do
    let prog ← parseGolden name
    let elabbed := elabProg prog
    if progHasStmt (fun | .for_ _ _ _ _ => true | _ => false) elabbed then
      throw (IO.userError s!"elab {name}: for_ found after elaboration")
    if progHasStmt (fun | .dowhile _ _ => true | _ => false) elabbed then
      throw (IO.userError s!"elab {name}: dowhile found after elaboration")
    IO.println s!"elab {name}: no for_ or dowhile ok"

  -- compound assignment: each of the ten ops maps to the correct binop
  let compoundOps : List (String × String) :=
    [("+=", "+"), ("-=", "-"), ("*=", "*"), ("/=", "/"), ("%=", "%"),
     ("&=", "&"), ("|=", "|"), ("^=", "^"), ("<<=", "<<"), (">>=", ">>")]
  for (cop, expectedBop) in compoundOps do
    let body : List CStmt := [.assign cop (.var "a") (.var "b")]
    let f : CFunc := { name := "f", ret := .scalar ⟨true, .int_⟩ false, params := [], body := body }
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
  let compoundOpSet : List String :=
    ["+=", "-=", "*=", "/=", "%=", "&=", "|=", "^=", "<<=", ">>="]
  for name in (["accumulate", "pow2sum", "iso646_ops"] : List String) do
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
    .decl "x" (.scalar ⟨true, .int_⟩ false) (.some (.intlit 3 .dec "")),
    .decl "y" (.scalar ⟨true, .int_⟩ false) .none,
    .assign "=" (.var "y") (.incdec "++" "pre" (.var "x")),
    .ret (.some (.var "y")) ]
  let preIncF : CFunc := { name := "f", ret := .scalar ⟨true, .int_⟩ false, params := [], body := preIncBody }
  let preIncProg : CProgram := { file := "t.c", functions := [preIncF] }
  let preIncElab := elabProg preIncProg
  if progHasExpr (fun | .incdec _ _ _ => true | _ => false) preIncElab then
    throw (IO.userError "elab pre-inc expr: incdec found after elaboration")
  IO.println "elab pre-inc expr: no incdec ok"

  -- incdec: expression-position post-increment (x++)
  -- assign "=" y (x++)  elaborates to: [decl __ctN = x; x = x+1; y = __ctN]
  let postIncBody : List CStmt := [
    .decl "x" (.scalar ⟨true, .int_⟩ false) (.some (.intlit 3 .dec "")),
    .decl "y" (.scalar ⟨true, .int_⟩ false) .none,
    .assign "=" (.var "y") (.incdec "++" "post" (.var "x")),
    .ret (.some (.var "y")) ]
  let postIncF : CFunc := { name := "f", ret := .scalar ⟨true, .int_⟩ false, params := [], body := postIncBody }
  let postIncProg : CProgram := { file := "t.c", functions := [postIncF] }
  let postIncElab := elabProg postIncProg
  if progHasExpr (fun | .incdec _ _ _ => true | _ => false) postIncElab then
    throw (IO.userError "elab post-inc expr: incdec found after elaboration")
  if !progHasStmt (fun | .decl n _ (.some _) => n.startsWith "__ct" | _ => false) postIncElab then
    throw (IO.userError "elab post-inc expr: no __ct temp decl found")
  IO.println "elab post-inc expr: no incdec, temp decl present ok"

  -- sizeof: y = sizeof(x++) elaborates to y = 4ul; x++ never runs (C11 6.5.3.4p2)
  let szBody : List CStmt := [
    .decl "x" (.scalar ⟨true, .int_⟩ false) (.some (.intlit 3 .dec "")),
    .decl "y" (.scalar ⟨false, .long_⟩ false) .none,
    .assign "=" (.var "y") (.sizeofExpr (.incdec "++" "post" (.var "x"))),
    .ret (.some (.var "x")) ]
  let szF : CFunc := { name := "f", ret := .scalar ⟨true, .int_⟩ false, params := [], body := szBody }
  let szElab := elabProg { file := "t.c", functions := [szF] }
  if progHasExpr (fun | .sizeofExpr _ | .incdec _ _ _ => true | _ => false) szElab ||
     progHasStmt (fun | .decl n _ (.some _) => n.startsWith "__ct" | _ => false) szElab ||
     !progHasStmt (fun | .assign "=" (.var "y") (.intlit 4 .dec "ul") => true | _ => false) szElab then
    throw (IO.userError "elab sizeof: expected y = 4ul, with no sizeof, increment or temp")
  IO.println "elab sizeof: y = 4ul, operand not elaborated ok"

  -- incdec: expression-position pre-decrement (--x)
  -- assign "=" y (--x)  elaborates to: [x = x-1; y = x]
  let preDecBody : List CStmt := [
    .decl "x" (.scalar ⟨true, .int_⟩ false) (.some (.intlit 3 .dec "")),
    .decl "y" (.scalar ⟨true, .int_⟩ false) .none,
    .assign "=" (.var "y") (.incdec "--" "pre" (.var "x")),
    .ret (.some (.var "y")) ]
  let preDecF : CFunc := { name := "f", ret := .scalar ⟨true, .int_⟩ false, params := [], body := preDecBody }
  let preDecProg : CProgram := { file := "t.c", functions := [preDecF] }
  let preDecElab := elabProg preDecProg
  if progHasExpr (fun | .incdec _ _ _ => true | _ => false) preDecElab then
    throw (IO.userError "elab pre-dec expr: incdec found after elaboration")
  IO.println "elab pre-dec expr: no incdec ok"

  -- incdec: expression-position post-decrement (x--)
  -- assign "=" y (x--)  elaborates to: [decl __ctN = x; x = x-1; y = __ctN]
  let postDecBody : List CStmt := [
    .decl "x" (.scalar ⟨true, .int_⟩ false) (.some (.intlit 3 .dec "")),
    .decl "y" (.scalar ⟨true, .int_⟩ false) .none,
    .assign "=" (.var "y") (.incdec "--" "post" (.var "x")),
    .ret (.some (.var "y")) ]
  let postDecF : CFunc := { name := "f", ret := .scalar ⟨true, .int_⟩ false, params := [], body := postDecBody }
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
    .decl "i" (.scalar ⟨true, .int_⟩ false) (.some (.intlit 0 .dec "")),
    .decl "n" (.scalar ⟨true, .int_⟩ false) (.some (.intlit 5 .dec "")),
    .whl (.binop "<" (.incdec "++" "post" (.var "i")) (.var "n")) [],
    .ret (.some (.var "i")) ]
  let whlSEF : CFunc := { name := "f", ret := .scalar ⟨true, .int_⟩ false, params := [], body := whlSEBody }
  let whlSEProg : CProgram := { file := "t.c", functions := [whlSEF] }
  let whlSEElab := elabProg whlSEProg
  if progHasExpr (fun | .incdec _ _ _ => true | _ => false) whlSEElab then
    throw (IO.userError "elab whl side-eff: incdec found after elaboration")
  if !progHasStmt (fun | .brk => true | _ => false) whlSEElab then
    throw (IO.userError "elab whl side-eff: no brk found in restructured loop")
  IO.println "elab whl side-eff cond: no incdec, brk present ok"

  -- elab: if with side-effecting condition (x++ > 0) elaborates condPre before ite
  let ifSEBody : List CStmt := [
    .decl "x" (.scalar ⟨true, .int_⟩ false) (.some (.intlit 5 .dec "")),
    .ite (.binop ">" (.incdec "++" "post" (.var "x")) (.intlit 0 .dec ""))
         [.ret (.some (.intlit 1 .dec ""))]
         (.some [.ret (.some (.intlit 0 .dec ""))]),
    .ret (.some (.intlit 0 .dec "")) ]
  let ifSEF : CFunc := { name := "f", ret := .scalar ⟨true, .int_⟩ false, params := [], body := ifSEBody }
  let ifSEProg : CProgram := { file := "t.c", functions := [ifSEF] }
  let ifSEElab := elabProg ifSEProg
  if progHasExpr (fun | .incdec _ _ _ => true | _ => false) ifSEElab then
    throw (IO.userError "elab if side-eff: incdec found after elaboration")
  IO.println "elab if side-eff cond: no incdec ok"

  -- elab: pure while condition is preserved exactly (no spurious restructuring)
  let pureWBody : List CStmt := [
    .decl "x" (.scalar ⟨true, .int_⟩ false) (.some (.intlit 0 .dec "")),
    .whl (.binop "<" (.var "x") (.intlit 5 .dec ""))
         [.assign "=" (.var "x") (.binop "+" (.var "x") (.intlit 1 .dec ""))],
    .ret (.some (.var "x")) ]
  let pureWF : CFunc := { name := "f", ret := .scalar ⟨true, .int_⟩ false, params := [], body := pureWBody }
  let pureWProg : CProgram := { file := "t.c", functions := [pureWF] }
  let pureWElab := elabProg pureWProg
  if !progHasStmt (fun | .whl (.binop "<" (.var "x") (.intlit 5 .dec "")) _ => true | _ => false) pureWElab then
    throw (IO.userError "elab pure whl: pure condition was not preserved")
  if progHasStmt (fun | .whl (.intlit 1 .dec "") _ => true | _ => false) pureWElab then
    throw (IO.userError "elab pure whl: pure condition was spuriously restructured")
  IO.println "elab pure whl: pure condition unchanged ok"

  -- ternary structure: y = (a < b ? a : b) lowers to decl+ite with both arms assigning temp
  let ternCond : CExpr := .binop "<" (.var "a") (.var "b")
  let ternBodySrc : List CStmt := [.assign "=" (.var "y") (.ternary ternCond (.var "a") (.var "b"))]
  let ternFuncSrc : CFunc := { name := "f", ret := .scalar ⟨true, .int_⟩ false, params := [], body := ternBodySrc }
  let ternProgSrc : CProgram := { file := "t.c", functions := [ternFuncSrc] }
  let ternElab := elabProg ternProgSrc
  if progHasExpr (fun | .ternary _ _ _ => true | _ => false) ternElab then
    throw (IO.userError "elab ternary structure: ternary found after elaboration")
  let ternElabBody := (ternElab.functions.head?.map (·.body)).getD []
  match ternElabBody with
  | [CStmt.decl r (.scalar ⟨true, .int_⟩ false) .none, CStmt.ite _ thn (.some els), CStmt.assign "=" (CExpr.var "y") (CExpr.var rRef)] =>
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
  let scFuncSrc : CFunc := { name := "f", ret := .scalar ⟨true, .int_⟩ false, params := [], body := scBodySrc }
  let scProgSrc : CProgram := { file := "t.c", functions := [scFuncSrc] }
  let scElab := elabProg scProgSrc
  if progHasExpr (fun | .ternary _ _ _ => true | _ => false) scElab then
    throw (IO.userError "elab ternary sc: ternary found after elaboration")
  let scElabBody := (scElab.functions.head?.map (·.body)).getD []
  match scElabBody with
  | [CStmt.decl _ (.scalar ⟨true, .int_⟩ false) .none, CStmt.ite _ thn (.some els), CStmt.assign "=" (CExpr.var "y") _] =>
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

  -- comma: y = (a, b) lowers to no comma; a evaluated as a void
  -- expression (C11 6.5.17p2), then y assigned from b
  let commaBodySrc : List CStmt := [.assign "=" (.var "y") (.comma (.var "a") (.var "b"))]
  let commaFuncSrc : CFunc := { name := "f", ret := .scalar ⟨true, .int_⟩ false, params := [], body := commaBodySrc }
  let commaProgSrc : CProgram := { file := "t.c", functions := [commaFuncSrc] }
  let commaElab := elabProg commaProgSrc
  if progHasExpr (fun | .comma _ _ => true | _ => false) commaElab then
    throw (IO.userError "elab comma: comma found after elaboration")
  let commaElabBody := (commaElab.functions.head?.map (·.body)).getD []
  match commaElabBody with
  | [CStmt.exprstmt (CExpr.var "a"), CStmt.assign "=" (CExpr.var "y") (CExpr.var "b")] => pure ()
  | _ => throw (IO.userError s!"elab comma: unexpected body {repr commaElabBody}")
  IO.println "elab comma: no comma, a evaluated, y assigned from b ok"

  -- comma ordering: y = (x++, x) - x increment must precede y assignment
  let commaOrdExpr : CExpr := .comma (.incdec "++" "post" (.var "x")) (.var "x")
  let commaOrdBodySrc : List CStmt := [.assign "=" (.var "y") commaOrdExpr]
  let commaOrdFuncSrc : CFunc := { name := "f", ret := .scalar ⟨true, .int_⟩ false, params := [], body := commaOrdBodySrc }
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

  -- switch: multi-value case [1,2,3] produces || chain in the if condition
  let swMultiBody : List CStmt := [
    .decl "y" (.scalar ⟨true, .int_⟩ false) .none,
    .switch (.var "x") [
      .mk (.explicit [.intlit 1 .dec "", .intlit 2 .dec "", .intlit 3 .dec ""]) [.assign "=" (.var "y") (.intlit 1 .dec ""), .brk],
      .mk .dflt                 [.assign "=" (.var "y") (.intlit 0 .dec ""), .brk]
    ],
    .ret (.some (.var "y")) ]
  let swMultiF : CFunc := { name := "f", ret := .scalar ⟨true, .int_⟩ false, params := [⟨"x", .scalar ⟨true, .int_⟩ false⟩], body := swMultiBody }
  let swMultiProg : CProgram := { file := "t.c", functions := [swMultiF] }
  let swMultiElab := elabProg swMultiProg
  if progHasStmt (fun | .switch _ _ => true | _ => false) swMultiElab then
    throw (IO.userError "elab switch multi: switch found after elaboration")
  if !progHasExpr (fun | .binop "||" _ _ => true | _ => false) swMultiElab then
    throw (IO.userError "elab switch multi: no || in elaborated program")
  IO.println "elab switch multi-value: no switch, || chain present ok"

  -- expr-assign: y = (x = 5) lowers to [x = 5; t = x; y = t]: the value is
  -- x's right after the store, kept in a temporary, not a later read of x
  let ea1Body : List CStmt := [.assign "=" (.var "y") (.assign "=" (.var "x") (.intlit 5 .dec ""))]
  let ea1F : CFunc := { name := "f", ret := .scalar ⟨true, .int_⟩ false, params := [⟨"x", .scalar ⟨true, .int_⟩ false⟩, ⟨"y", .scalar ⟨true, .int_⟩ false⟩], body := ea1Body }
  let ea1Prog : CProgram := { file := "t.c", functions := [ea1F] }
  let ea1Elab := elabProg ea1Prog
  if progHasExpr (fun | .assign _ _ _ => true | _ => false) ea1Elab then
    throw (IO.userError "elab expr-assign simple: CExpr.assign found after elaboration")
  let ea1Body' := (ea1Elab.functions.head?.map (·.body)).getD []
  match ea1Body' with
  | [CStmt.assign "=" (CExpr.var "x") (CExpr.intlit 5 .dec ""),
     CStmt.decl t (.scalar ⟨true, .int_⟩ false) (.some (CExpr.var "x")),
     CStmt.assign "=" (CExpr.var "y") (CExpr.var t1)] =>
    if t != t1 then throw (IO.userError s!"elab expr-assign simple: unexpected body {repr ea1Body'}")
    IO.println "elab expr-assign simple: x=5, t=x, y=t ok"
  | _ => throw (IO.userError s!"elab expr-assign simple: unexpected body {repr ea1Body'}")

  -- expr-assign: y = (x = g()) — g() lifted to __ctN; x from it; y from x's
  -- value right after the store
  let ea2Body : List CStmt := [.assign "=" (.var "y") (.assign "=" (.var "x") (.call "g" []))]
  let ea2F : CFunc := { name := "h", ret := .scalar ⟨true, .int_⟩ false, params := [⟨"x", .scalar ⟨true, .int_⟩ false⟩, ⟨"y", .scalar ⟨true, .int_⟩ false⟩], body := ea2Body }
  let ea2Prog : CProgram := { file := "t.c", functions := [ea2F] }
  let ea2Elab := elabProg ea2Prog
  if progHasExpr (fun | .assign _ _ _ => true | _ => false) ea2Elab then
    throw (IO.userError "elab expr-assign call: CExpr.assign found after elaboration")
  let ea2Body' := (ea2Elab.functions.head?.map (·.body)).getD []
  match ea2Body' with
  | [CStmt.decl _ (.scalar ⟨true, .int_⟩ false) (.some (CExpr.call "g" [])),
     CStmt.assign "=" (CExpr.var "x") _,
     CStmt.decl t _ (.some (CExpr.var "x")),
     CStmt.assign "=" (CExpr.var "y") (CExpr.var t1)] =>
    if t != t1 then throw (IO.userError s!"elab expr-assign call: unexpected body {repr ea2Body'}")
    IO.println "elab expr-assign call: g() lifted to temp, x from it, y from x's value after the store ok"
  | _ => throw (IO.userError s!"elab expr-assign call: unexpected body {repr ea2Body'}")

  -- expr-assign compound: y = (x += 2) lowers to [x = x+2; t = x; y = t]
  let ea3Body : List CStmt := [.assign "=" (.var "y") (.assign "+=" (.var "x") (.intlit 2 .dec ""))]
  let ea3F : CFunc := { name := "f", ret := .scalar ⟨true, .int_⟩ false, params := [⟨"x", .scalar ⟨true, .int_⟩ false⟩, ⟨"y", .scalar ⟨true, .int_⟩ false⟩], body := ea3Body }
  let ea3Prog : CProgram := { file := "t.c", functions := [ea3F] }
  let ea3Elab := elabProg ea3Prog
  if progHasExpr (fun | .assign _ _ _ => true | _ => false) ea3Elab then
    throw (IO.userError "elab expr-assign compound: CExpr.assign found after elaboration")
  let ea3Body' := (ea3Elab.functions.head?.map (·.body)).getD []
  match ea3Body' with
  | [CStmt.assign "=" (CExpr.var "x") (CExpr.binop "+" (CExpr.var "x") (CExpr.intlit 2 .dec "")),
     CStmt.decl t _ (.some (CExpr.var "x")),
     CStmt.assign "=" (CExpr.var "y") (CExpr.var t1)] =>
    if t != t1 then throw (IO.userError s!"elab expr-assign compound: unexpected body {repr ea3Body'}")
    IO.println "elab expr-assign compound: x=x+2, t=x, y=t ok"
  | _ => throw (IO.userError s!"elab expr-assign compound: unexpected body {repr ea3Body'}")

  -- gate: every corpus program must be in coreNF after elaboration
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
    IO.println s!"coreNF gate: {name}: elaborated coreNF=true ok"
  IO.println s!"coreNF gate: all {names.length} programs in core form ok"

  -- checkCoreForm: weekday's golden (unelaborated, surface) still has its
  -- switch, so checkCoreForm rejects it located at the function's own
  -- f.loc (line 2); elabProg lowers the switch, so checkCoreForm then
  -- passes
  let weekdaySrcCF ← parseGolden "weekday"
  match checkCoreForm weekdaySrcCF with
  | .error ⟨.some l, .NotCoreForm "weekday"⟩ =>
    if l.line != 2 then
      throw (IO.userError s!"checkCoreForm weekday pre-elab: expected line 2, got {l.line}")
    IO.println "checkCoreForm weekday (pre-elab): NotCoreForm at line 2 ok"
  | r => throw (IO.userError s!"checkCoreForm weekday pre-elab: expected NotCoreForm at line 2, got {repr r}")
  match checkCoreForm (elabProg weekdaySrcCF) with
  | .ok () => IO.println "checkCoreForm weekday (post-elab): ok"
  | .error e => throw (IO.userError s!"checkCoreForm weekday post-elab: expected ok, got {repr e}")

  -- const long y = g(41) with int g: the call result reaches y through one
  -- cast-initialized declaration, so AssignToConst has nothing to reject
  let constSplitG : CFunc := { name := "g", ret := .scalar ⟨true, .int_⟩ false, params := [⟨"x", .scalar ⟨true, .int_⟩ false⟩], body := [.ret (.some (.binop "+" (.var "x") (.intlit 1 .dec "")))] }
  let constSplitF : CFunc := { name := "f", ret := .scalar ⟨true, .int_⟩ false, params := [], body := [.decl "y" (.scalar ⟨true, .long_⟩ true) (.some (.call "g" [.intlit 41 .dec ""])), .ret (.some (.var "y"))] }
  let constSplitProg : CProgram := { file := "t.c", functions := [constSplitG, constSplitF] }
  let vpConstSplit ← IO.ofExcept
    (fullPipeline constSplitProg |>.mapError (fun e => s!"const split: {repr e}"))
  match runProgram vpConstSplit "f" [] 1000 with
  | .ok (.done (.some (.int _ 42))) =>
    IO.println "const split (decl-with-call, const, mismatched ret): f()=42 ok"
  | .ok r => throw (IO.userError s!"const split: expected done 42, got {repr r}")
  | .error e => throw (IO.userError s!"const split: init error {repr e}")

  -- ── Guarantee 1: call lifting ─────────────────────────────────────────

  -- call lift nested: y = f(x)+1 → decl __ctN = f(x); y = __ctN + 1
  let clProg1 : CProgram := {
    file := "t.c", functions := [
      { name := "f", ret := .scalar ⟨true, .int_⟩ false, params := [⟨"a", .scalar ⟨true, .int_⟩ false⟩],
        body := [.ret (.some (.var "a"))] },
      { name := "g", ret := .scalar ⟨true, .int_⟩ false, params := [⟨"x", .scalar ⟨true, .int_⟩ false⟩, ⟨"y", .scalar ⟨true, .int_⟩ false⟩],
        body := [.assign "=" (.var "y") (.binop "+" (.call "f" [.var "x"]) (.intlit 1 .dec "")),
                 .ret (.some (.var "y"))] }] }
  let clElab1 := elabProg clProg1
  let clGBody1 := ((clElab1.functions.find? (·.name == "g")).map (·.body)).getD []
  match clGBody1 with
  | [CStmt.decl t (.scalar ⟨true, .int_⟩ false) (.some (CExpr.call "f" [CExpr.var "x"])),
     CStmt.assign "=" (CExpr.var "y") (CExpr.binop "+" (CExpr.var t') (CExpr.intlit 1 .dec "")),
     CStmt.ret _] =>
    if t != t' then
      throw (IO.userError s!"elab call lift nested: temp mismatch: decl {t} but binop uses {t'}")
    IO.println "elab call lift nested: y=f(x)+1 → decl __ctN=f(x); y=__ctN+1 ok"
  | _ => throw (IO.userError s!"elab call lift nested: unexpected body {repr clGBody1}")

  -- call-in-arg: y = f(g(x)) — inner g(x) lifted to temp; outer f stays in call-position
  let clProg2 : CProgram := {
    file := "t.c", functions := [
      { name := "g2", ret := .scalar ⟨true, .int_⟩ false, params := [⟨"a", .scalar ⟨true, .int_⟩ false⟩],
        body := [.ret (.some (.var "a"))] },
      { name := "f2", ret := .scalar ⟨true, .int_⟩ false, params := [⟨"a", .scalar ⟨true, .int_⟩ false⟩],
        body := [.ret (.some (.var "a"))] },
      { name := "h2", ret := .scalar ⟨true, .int_⟩ false, params := [⟨"x", .scalar ⟨true, .int_⟩ false⟩, ⟨"y", .scalar ⟨true, .int_⟩ false⟩],
        body := [.assign "=" (.var "y") (.call "f2" [.call "g2" [.var "x"]]),
                 .ret (.some (.var "y"))] }] }
  let clElab2 := elabProg clProg2
  let clHBody2 := ((clElab2.functions.find? (·.name == "h2")).map (·.body)).getD []
  match clHBody2 with
  | [CStmt.decl t (.scalar ⟨true, .int_⟩ false) (.some (CExpr.call "g2" [CExpr.var "x"])),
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
  if progHasStmt (fun | .decl _ (.scalar ⟨true, .int_⟩ false) (.some (.call "twice" _)) => true | _ => false) pow2ElabCP then
    throw (IO.userError "elab call-pos preserved: unexpected temp decl introduced for twice()")
  IO.println "elab call-pos preserved: p=twice(p) unchanged in call-position ok"

  -- call in return: return f(x) lifts call to temp then returns temp
  let retCallProg : CProgram := {
    file := "t.c", functions := [
      { name := "fRet", ret := .scalar ⟨true, .int_⟩ false, params := [⟨"a", .scalar ⟨true, .int_⟩ false⟩],
        body := [.ret (.some (.var "a"))] },
      { name := "gRet", ret := .scalar ⟨true, .int_⟩ false, params := [⟨"x", .scalar ⟨true, .int_⟩ false⟩],
        body := [.ret (.some (.call "fRet" [.var "x"]))] }] }
  let retCallElab := elabProg retCallProg
  let retCallGBody := ((retCallElab.functions.find? (·.name == "gRet")).map (·.body)).getD []
  match retCallGBody with
  | [CStmt.decl t (.scalar ⟨true, .int_⟩ false) (.some (CExpr.call "fRet" [CExpr.var "x"])),
     CStmt.ret (.some (CExpr.var t'))] =>
    if t != t' then
      throw (IO.userError s!"elab call ret: temp mismatch: decl {t} but ret uses {t'}")
    IO.println "elab call ret: return f(x) → decl __ctN=f(x); return __ctN ok"
  | _ => throw (IO.userError s!"elab call ret: unexpected body {repr retCallGBody}")

  -- ── Guarantee 2: coreNF matches semantics contract ────────────────────

  -- coreNF: call nested in binop is NOT core; same program after elaboration IS core
  let coreNFTestProg : CProgram := {
    file := "t.c", functions := [
      { name := "fCNF", ret := .scalar ⟨true, .int_⟩ false, params := [⟨"a", .scalar ⟨true, .int_⟩ false⟩],
        body := [.ret (.some (.var "a"))] },
      { name := "gCNF", ret := .scalar ⟨true, .int_⟩ false, params := [⟨"x", .scalar ⟨true, .int_⟩ false⟩, ⟨"y", .scalar ⟨true, .int_⟩ false⟩],
        body := [.assign "=" (.var "y") (.binop "+" (.call "fCNF" [.var "x"]) (.intlit 1 .dec "")),
                 .ret (.some (.var "y"))] }] }
  if coreNF coreNFTestProg then
    throw (IO.userError "coreNF pre-elab: expected non-core (call nested in binop)")
  if !coreNF (elabProg coreNFTestProg) then
    throw (IO.userError "coreNF post-elab: expected core after elaboration")
  IO.println "coreNF: call-in-binop not core before elab; core after elab ok"

  -- validate elab: every elaborated program passes well-formedness check
  for name in names do
    let src ← parseGolden name
    let elaborated := elabProg src
    match validate elaborated with
    | .ok _  => IO.println s!"validate elab {name}: ok"
    | .error le => throw (IO.userError s!"validate elab {name}: {repr le.err}")
  IO.println s!"validate elab: all {names.length} elaborated programs well-formed ok"

  -- ── Guarantee 3: one declaration per name in a function ───────────────

  -- redeclaration: two declarations of x in the same function body
  let redecl1Prog : CProgram := {
    file := "t.c", functions := [{
      name := "f", ret := .scalar ⟨true, .int_⟩ false, params := [],
      body := [.decl "x" (.scalar ⟨true, .int_⟩ false) .none, .decl "x" (.scalar ⟨true, .int_⟩ false) .none, .ret (.some (.intlit 0 .dec ""))] }] }
  match validate redecl1Prog with
  | .error { err := .Redeclaration "x" "f", .. } => IO.println "neg redeclaration body: ok"
  | .ok _    => throw (IO.userError "neg redeclaration body: expected Redeclaration, got ok")
  | .error le => throw (IO.userError s!"neg redeclaration body: wrong error: {repr le.err}")

  -- redeclaration: parameter x redeclared in the body
  let redecl2Prog : CProgram := {
    file := "t.c", functions := [{
      name := "f", ret := .scalar ⟨true, .int_⟩ false, params := [⟨"x", .scalar ⟨true, .int_⟩ false⟩],
      body := [.decl "x" (.scalar ⟨true, .int_⟩ false) .none, .ret (.some (.var "x"))] }] }
  match validate redecl2Prog with
  | .error { err := .Redeclaration "x" "f", .. } => IO.println "neg redeclaration param: ok"
  | .ok _    => throw (IO.userError "neg redeclaration param: expected Redeclaration, got ok")
  | .error le => throw (IO.userError s!"neg redeclaration param: wrong error: {repr le.err}")

  -- ── Guarantee 4: no duplicate array arguments ────────────────────────────

  -- positive: the same pointer passed to two pointer params (an array
  -- shared by both) → validates ok
  let ip : CType := .ptr (.scalar ⟨true, .int_⟩ false) false
  let dupArrCallee : CFunc := {
    name := "g", ret := .scalar ⟨true, .int_⟩ false,
    params := [⟨"p", ip⟩, ⟨"q", ip⟩],
    body := [.ret (.some (.intlit 0 .dec ""))] }
  let dupArrCaller : CFunc := {
    name := "h", ret := .scalar ⟨true, .int_⟩ false,
    params := [⟨"a", ip⟩],
    body := [.exprstmt (.call "g" [.var "a", .var "a"]), .ret (.some (.intlit 0 .dec ""))] }
  let dupArrProg : CProgram := { file := "t.c", functions := [dupArrCallee, dupArrCaller] }
  match validate dupArrProg with
  | .ok _    => IO.println "pos shared-array-args: ok"
  | .error le => throw (IO.userError s!"pos shared-array-args: expected ok, got {repr le.err}")

  -- ── evalExpr: unit tests and differential arithmetic test ────────────────
  runEvalUnitTests
  runArithDiffTest
  runDiffI32I64
  runDiffI32U32
  runDiffI8
  runDiffIntChar
  runDiffUintUint
  runDiffUintInt

  -- ── CI matrix: 15 type pairs against both gcc and clang ─────────────────
  runMatrixCITests

  -- ── named semantic cases against both gcc and clang ──────────────────────
  runNamedCases

  -- ── full 12-type matrix (all 144 ordered pairs): LEAN_FULL_MATRIX=1 only ─
  let fullMatrix ← IO.getEnv "LEAN_FULL_MATRIX"
  if fullMatrix.isSome then runFullMatrix

  -- ── step? stepping tests ─────────────────────────────────────────────────
  runStepTests

  -- ── stuck-freedom: 7 corpus programs reach .done ─────────────────────────
  runStuckFreedomTests

  -- program-level corpus programs on their vectors
  runPrograms

  -- ── trap-path differential: 3 scalar programs reach defined traps ─────────
  runTrapTests

  -- ── call-family: return, isolation, noReturnValue, unknownFunction ─────────
  runCallTests

  -- ── source location tests (a–f) ─────────────────────────────────────────
  runLocTestA
  runLocTestB
  runLocTestC
  runLocTestD
  runLocTestE
  runLocTestF

  -- ── location fixture tests (a–f via JSON) ────────────────────────────────
  runLocFixtureA
  runLocFixtureB
  runLocFixtureC
  runLocFixtureD
  runLocFixtureE
  runLocFixtureF
  runLocFixtureG
  runLocFixtureH
  runLocFixtureI
  runLocFixtureJ
  runLocFixtureK
  runSizeofChecks
  runSizeofConsts
  runSizeofChain
  runCompoundBits
  runTrapClasses
  runUbTable
  runUnseq
  runCommaVoid
  runCallOrder
  runLoopTest
  runLabelChecks
  runGotoSteps
  runJumpElab
  runGoto
  runStatics
  runInits
  runVoids
  runFloats
  runFltConsts
  runFltConv
  runFltOps
  runFltCalls
  runFltMatrix
  runFltClass
  runFltMath
  runFltMathf
  runPow
  runExpf
  runExposure
  runPtrInts
  runObjAlign
  runEffTypes
  runAliasing
  runHeapDecls
  runStdDecls
  runLibLink
  runStrSearch
  runStrCopy
  runCtype
  runStrto
  runStrtod
  runHeapOps
  runHeap
  runFnPtrs
  runFnDecls
  runNoProto
  runIo
  runPrintf
  runFltPrintf
  runScanf
  runFltScanf
  runFormats
  runEntry
  runAbort
  runLink
  runBitfields
  runPacked
  runFlex
  runFnTypes
  runStrings
  runCompounds
  runBlockTags
  runPairOrderLink
  runDetectOracle

  -- ── location invariance: locs don't affect coreNF/validate/run ─
  runLocInvariance

  -- ── coverage: elaborated programs have codeLoc-wrapped statements ─────────
  runLocCoverage

  -- ── schema_version gate ──────────────────────────────────────────────────
  runSchemaVersionTest

  -- ── type fixture tests: radix, suffix, const, cast field-survival ─────────
  runTypeFixtureTests

  -- ── literal type unit tests (C11 6.4.4.1) ─────────────────────────────────
  runLitTypeTests

  -- ── enum fixture test ──────────────────────────────────────────────────────
  runEnumFixtureTest

  -- ── type checker tests ─────────────────────────────────────────────────────
  runTypeCheckerTests

  -- ── literal differential: boundary literals vs gcc/clang ──────────────────
  runLitDiffTest

  -- ── type-vs-eval consistency ───────────────────────────────────────────────
  runConsistencyTest

  -- ── operator type oracle: typeOf/evalExpr vs gcc/clang, 12×12 types ─────────
  runOperatorTypeOracleTest

  -- ── render check: type fixtures compile under gcc and clang ────────────────
  runRenderCheck

  -- ── accept/reject oracle vs gcc and clang (ADR 0002 D2, D8, D9; ADR 0004; ADR 0005; ADR 0007; ADR 0022) ──
  runOracleTest

  -- ── _Bool ++/-- differential: C11 6.3.1.2 write-back vs gcc and clang ──────
  runBoolIncDecDiffTest

  -- ── ?: mixing unsigned and a negative int vs gcc and clang ─────────────────
  runMixedSignTernaryDiffTest

  -- ── lean differential gate ───────────────────────────────────────────────
  let diffOut ← IO.Process.output { cmd := "bash", args := #["scripts/lean_diff.sh"] }
  IO.print diffOut.stdout
  if diffOut.exitCode ≠ 0 then
    IO.eprint diffOut.stderr
    throw (IO.userError "lean differential gate: FAIL")
  IO.println "lean differential: PASS"

  IO.println "all tests passed"
