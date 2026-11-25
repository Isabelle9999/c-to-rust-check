import CSemantics.FromJson
import CSemantics.Validate
import CSemantics.Elab
import CSemantics.Run
import CSemantics.Types
import Lean.Data.Json

private def withLoc (file : String) (loc : Option Loc) (msg : String) : String :=
  match loc with
  | .none   => msg
  | .some l => s!"{locToString file l}: {msg}"

private def exitWith {α : Type} (code : UInt8) (msg : String) : IO α := do
  IO.eprintln msg
  IO.Process.exit code

-- parse a decimal integer, including negative (mirrors LeanDiff.lean's parseDecInt)
private def parseDecInt (s : String) : Option Int :=
  if s.startsWith "-" then
    (s.drop 1).toNat?.map (fun n => -(n : Int))
  else
    s.toNat?.map (fun n => (n : Int))

-- parse a scalar Value from a string token according to CType
-- (mirrors LeanDiff.lean's parseValue)
private def parseValue (ty : CType) (tok : String) : Option Value := do
  let i ← parseDecInt tok
  match ty with
  | .scalar it _ => some (mkVal it i)
  | .array _ _   => none
  | _            => none

-- parse whitespace-already-split tokens into Args walking the parameter
-- list: a pointer-to-integer param takes an array, <L> then L element
-- tokens; the immediately following scalar param (the length) binds to L
-- without consuming another token. mirrors LeanDiff.lean's parseArgs exactly.
private def parseArgs (params : List Param) (tokens : List String) : Option (List Arg) :=
  go params tokens
where
  go : List Param → List String → Option (List Arg)
  | [],     []      => some []
  | [],     _ :: _  => none
  | _ :: _, []      => none
  | { ty := .ptr (.scalar it _) _, .. } :: lenP :: restP, tok :: restToks => do
      let L ← parseDecInt tok
      if L < 0 then none
      else
        let n := L.toNat
        if restToks.length < n then none
        else
          let elemToks := restToks.take n
          let restToks' := restToks.drop n
          let vs ← elemToks.mapM (fun t => do
            let i ← parseDecInt t; some (mkVal it i))
          let arrArg : Arg := .array vs.toArray
          let lenArg : Arg := .scalar (← parseValue lenP.ty (toString L))
          let rest ← go restP restToks'
          some (arrArg :: lenArg :: rest)
  | p :: restP, tok :: restToks => do
      let v ← parseValue p.ty tok
      let rest ← go restP restToks
      some (.scalar v :: rest)

private def usage := "usage: crun <file.c|dir> <fn> [--fuel N] [--steps] [--detect] [--report] [--defined] [--stdin <file>] [--] <arg>..."

-- --report: the run as one JSON object (ADR 0018); a defined run whose
-- result may depend on call order lists where (ADR 0021), and the blocks it
-- left allocated (7.22.3), which are a note and not a trap. a run of main
-- (io) ends by exit with its status, rc the one a process exits with, and
-- every object has its stdout and stderr, a byte a code point each
private def report (file : String) (n : Nat) (r : RunResult) (structs : List CStructDef)
    (notes : List (Option Loc × List String)) (leaks : List (Option Loc × Nat))
    (io : Option IOState := none) : Lean.Json :=
  let loc : Option Loc → Lean.Json
    | .some l => .str (locToString file l)
    | .none   => .null
  let bytes (bs : List UInt8) : Lean.Json := .str (String.ofList (bs.map (Char.ofNat ·.toNat)))
  let ends := (if notes.isEmpty then [] else
        [("order", Lean.toJson (notes.map fun (l, cs) => Lean.Json.mkObj [("loc", loc l), ("calls", Lean.toJson cs)]))]) ++
      if leaks.isEmpty then [] else
        [("leaks", Lean.toJson (leaks.map fun (l, b) => Lean.Json.mkObj [("loc", loc l), ("bytes", Lean.toJson b)]))]
  let exit (s : Int) : List (String × Lean.Json) :=
    [("outcome", ("exit" : Lean.Json)), ("status", Lean.toJson s), ("rc", Lean.toJson (s % 256)), ("steps", n)] ++ ends
  .mkObj ((match r with
  | .exited s => exit s
  | .done _ => match io with
    | .some _ => exit ((exitStatus r).getD 0)
    | .none   => [("outcome", ("defined" : Lean.Json)), ("result", renderResult file r structs), ("steps", n)] ++ ends
  | .trapped t l => [("outcome", "undefined"),
      ("trap", ((toString (repr t)).splitOn " ").head!.replace "Trap." ""),
      ("j2", Lean.toJson t.j2), ("clauses", Lean.toJson (t.j2.map j2Clause)),
      ("loc", loc l), ("steps", n)]
  | .outOfFuel l => [("outcome", "resource"), ("limit", "fuel"), ("loc", loc l), ("steps", n)]
  | .outOfMemory l => [("outcome", "resource"), ("limit", "memory"), ("loc", loc l), ("steps", n)]
  | .stuck _ => [("outcome", "stuck"), ("steps", n)]) ++
    match io with
    | .some io => [("stdout", bytes io.out), ("stderr", bytes io.err)]
    | .none    => [])

-- scan CLI tokens for --fuel N, --steps and --stdin <file>, collecting the
-- rest as argument tokens in order (array args are "<len> <elem0> <elem1>
-- ..." per parseArgs), and --detect, --report and --defined as mode flags.
-- for main the options end at the first other token, which starts its argv;
-- for any entry they end at --, which is not passed on
private def scanArgs (isMain : Bool) : List String → Nat → Bool → Option String → List String →
    List String → Except String (Nat × Bool × Option String × List String × List String)
  | [], fuel, steps, inp, fl, toks => .ok (fuel, steps, inp, fl, toks)
  | "--" :: rest, fuel, steps, inp, fl, toks => .ok (fuel, steps, inp, fl, toks ++ rest)
  | "--fuel" :: n :: rest, _, steps, inp, fl, toks =>
      match n.toNat? with
      | .some f => scanArgs isMain rest f steps inp fl toks
      | .none   => .error s!"bad --fuel value: {n}"
  | ["--fuel"], _, _, _, _, _ => .error "--fuel requires a value"
  | "--stdin" :: f :: rest, fuel, steps, _, fl, toks => scanArgs isMain rest fuel steps (some f) fl toks
  | ["--stdin"], _, _, _, _, _ => .error "--stdin requires a file"
  | "--steps" :: rest, fuel, _, inp, fl, toks => scanArgs isMain rest fuel true inp fl toks
  | "--detect" :: rest, fuel, steps, inp, fl, toks => scanArgs isMain rest fuel steps inp (fl ++ ["--detect"]) toks
  | "--report" :: rest, fuel, steps, inp, fl, toks => scanArgs isMain rest fuel steps inp (fl ++ ["--report"]) toks
  | "--defined" :: rest, fuel, steps, inp, fl, toks => scanArgs isMain rest fuel steps inp (fl ++ ["--defined"]) toks
  | tok :: rest, fuel, steps, inp, fl, toks =>
      if isMain then .ok (fuel, steps, inp, fl, toks ++ tok :: rest)
      else scanArgs isMain rest fuel steps inp fl (toks ++ [tok])

def main (args : List String) : IO Unit := do
  if args.length < 2 then exitWith 1 usage
  let file := args[0]!
  let fn   := args[1]!
  -- main: a program run, its argv the tokens after the options
  let isMain := fn == "main"
  let (fuel, steps, inp, opts, argToks) ← match scanArgs isMain (args.drop 2) 100000 false none [] [] with
    | .ok r    => pure r
    | .error e => exitWith 1 s!"crun: {e}"
  -- --detect: detection mode (ADR 0017); --report runs in it too, unless
  -- --defined
  let rep := opts.contains "--report"
  let dfn := opts.contains "--defined"
  if dfn && opts.contains "--detect" then exitWith 1 "crun: --defined and --detect together"
  let detect := (rep && !dfn) || opts.contains "--detect"

  -- 1. parse via the front-end; a directory is its main.c, else its prog.c,
  -- then its other .c files in name order; with neither, its .c files in
  -- name order
  let units ← if ← System.FilePath.isDir file then do
      let es ← System.FilePath.readDir file
      let cs := (es.toList.filter (·.fileName.endsWith ".c")).map (·.fileName)
      let path (n : String) := (System.FilePath.mk file / n).toString
      let other (f : String) := (cs.filter (· != f)).mergeSort.map path
      match ["main.c", "prog.c"].find? cs.contains with
      | .some f => pure (path f :: other f)
      | .none   => if cs.isEmpty then exitWith 1 s!"crun: no .c file in {file}" else pure (other "")
    else pure [file]
  let out ← IO.Process.output { cmd := "python3", args := #["frontend/c_to_json.py"] ++ units.toArray }
  if out.exitCode != 0 then exitWith 1 out.stderr.trimAscii.toString
  let prog : CProgram ← match (do
      let j ← Lean.Json.parse out.stdout
      (Lean.fromJson? j : Except String CProgram)) with
    | .ok p    => pure p
    | .error e => exitWith 1 s!"crun: parse error: {e}"

  -- 2-4b. validate (surface) → type-check (surface) → elaborate → validate
  -- (elaborated) → check core form → check conversions (CSemantics/Run.lean's
  -- fullPipeline; also used by LeanDiff.lean and tests/GoldenTests.lean)
  let vp ← match fullPipeline prog with
    | .error (.validation le)  => exitWith 3 (withLoc prog.file le.loc s!"ValidationError {repr le.err}")
    | .error (.typeError loc e) => exitWith 2 (withLoc prog.file loc s!"TypeError {repr e}")
    | .ok vp => pure vp

  let entry ← match vp.prog.functions.find? (·.name == fn) with
    | .some f => pure f
    | .none   => exitWith 4 s!"crun: no function named '{fn}'"
  let argList ← if isMain then pure (mainArgs entry argToks) else match parseArgs entry.params argToks with
    | .some a => pure a
    | .none   => exitWith 4 "crun: bad arguments for entry function"
  let stdin ← match inp with
    | .some f => do pure (← IO.FS.readBinFile f).toList
    | .none   => pure []
  let io : Option IOState := if isMain then some {} else none

  -- 5. run
  match initConfig vp fn argList detect stdin with
  -- a block that cannot be placed before the run: the memory limit
  | .error .OutOfMemory =>
    let r : RunResult := .outOfMemory none
    if steps then IO.eprintln "STEPS 0"
    if rep then IO.println (report prog.file 0 r vp.prog.structs [] [] io).compress
    else if isMain then IO.eprintln (renderResult prog.file r vp.prog.structs)
    else IO.println (renderResult prog.file r vp.prog.structs)
    IO.Process.exit 8
  | .error e  => exitWith 4 s!"crun: {repr e}"
  | .ok c0 =>
    let (n, r, o) := runObs c0 {} fuel
    -- the run's trace, as bytes; main's goes in its report
    if !(isMain && rep) then
      let so ← IO.getStdout
      so.write (ByteArray.mk o.io.out.toArray)
      so.flush
      let se ← IO.getStderr
      se.write (ByteArray.mk o.io.err.toArray)
      se.flush
    if steps then IO.eprintln s!"STEPS {n}"
    let ended := match r with | .done _ | .exited _ => true | _ => false
    -- a result another call order may change (C11 6.5.2.2p10), and the
    -- blocks the run left allocated (7.22.3)
    if !rep && ended then
      for (l, cs) in o.notes do
        IO.eprintln (withLoc prog.file l s!"order-dependent: {", ".intercalate cs}")
      for (l, b) in o.leaks do
        IO.eprintln (withLoc prog.file l s!"leak: {b} bytes")
    if rep then IO.println (report prog.file n r vp.prog.structs o.notes o.leaks (io.map fun _ => o.io)).compress
    else if !isMain then IO.println (renderResult prog.file r vp.prog.structs)
    else if !ended then IO.eprintln (renderResult prog.file r vp.prog.structs)
    -- main's status, as a process exits with it (5.1.2.2.3, 7.22.4.4p5)
    if isMain then
      if let .some s := exitStatus r then IO.Process.exit (s % 256).toNat.toUInt8
    match r with
    | .done _ | .exited _ => IO.Process.exit 0
    | .trapped _ _ => IO.Process.exit 5
    | .outOfFuel _ => IO.Process.exit 6
    | .stuck _     => IO.Process.exit 7
    | .outOfMemory _ => IO.Process.exit 8
