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

private def usage := "usage: crun <file.c|dir> <fn> [--fuel N] [--steps] [--detect] [--report] <arg>..."

-- --report: the run as one JSON object (ADR 0018); a defined run whose
-- result may depend on call order lists where (ADR 0021), and the blocks it
-- left allocated (7.22.3), which are a note and not a trap
private def report (file : String) (n : Nat) (r : RunResult) (structs : List CStructDef)
    (notes : List (Option Loc × List String)) (leaks : List (Option Loc × Nat)) : Lean.Json :=
  let loc : Option Loc → Lean.Json
    | .some l => .str (locToString file l)
    | .none   => .null
  match r with
  | .done _ => .mkObj ([("outcome", ("defined" : Lean.Json)), ("result", renderResult file r structs), ("steps", n)] ++
      (if notes.isEmpty then [] else
        [("order", Lean.toJson (notes.map fun (l, cs) => Lean.Json.mkObj [("loc", loc l), ("calls", Lean.toJson cs)]))]) ++
      if leaks.isEmpty then [] else
        [("leaks", Lean.toJson (leaks.map fun (l, b) => Lean.Json.mkObj [("loc", loc l), ("bytes", Lean.toJson b)]))])
  | .trapped t l => .mkObj [("outcome", "undefined"),
      ("trap", ((toString (repr t)).splitOn " ").head!.replace "Trap." ""),
      ("j2", Lean.toJson t.j2), ("clauses", Lean.toJson (t.j2.map j2Clause)),
      ("loc", loc l), ("steps", n)]
  | .outOfFuel l => .mkObj [("outcome", "resource"), ("limit", "fuel"), ("loc", loc l), ("steps", n)]
  | .outOfMemory l => .mkObj [("outcome", "resource"), ("limit", "memory"), ("loc", loc l), ("steps", n)]
  | .stuck _ => .mkObj [("outcome", "stuck"), ("steps", n)]

-- scan CLI tokens for --fuel N and --steps, collecting the rest as argument
-- tokens in order (array args are "<len> <elem0> <elem1> ..." per parseArgs)
private def scanArgs : List String → Nat → Bool → List String →
    Except String (Nat × Bool × List String)
  | [], fuel, steps, toks => .ok (fuel, steps, toks)
  | "--fuel" :: n :: rest, _, steps, toks =>
      match n.toNat? with
      | .some f => scanArgs rest f steps toks
      | .none   => .error s!"bad --fuel value: {n}"
  | ["--fuel"], _, _, _ => .error "--fuel requires a value"
  | "--steps" :: rest, fuel, _, toks => scanArgs rest fuel true toks
  | tok :: rest, fuel, steps, toks => scanArgs rest fuel steps (toks ++ [tok])

def main (args : List String) : IO Unit := do
  if args.length < 2 then exitWith 1 usage
  let file := args[0]!
  let fn   := args[1]!
  -- --detect: detection mode (ADR 0017); --report runs in it too
  let rep := (args.drop 2).contains "--report"
  let detect := rep || (args.drop 2).contains "--detect"
  let (fuel, steps, argToks) ← match scanArgs ((args.drop 2).filter (fun a => a != "--detect" && a != "--report")) 100000 false [] with
    | .ok r    => pure r
    | .error e => exitWith 1 s!"crun: {e}"

  -- 1. parse via the front-end; a directory is its prog.c, then its other
  -- .c files in name order
  let units ← if ← System.FilePath.isDir file then do
      let es ← System.FilePath.readDir file
      let other := es.toList.filter (fun e => e.fileName.endsWith ".c" && e.fileName != "prog.c")
      pure ((System.FilePath.mk file / "prog.c").toString ::
        (other.map (·.path.toString)).mergeSort)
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
  let argList ← match parseArgs entry.params argToks with
    | .some a => pure a
    | .none   => exitWith 4 "crun: bad arguments for entry function"

  -- 5. run
  match initConfig vp fn argList detect with
  -- a block that cannot be placed before the run: the memory limit
  | .error .OutOfMemory =>
    let r : RunResult := .outOfMemory none
    if steps then IO.eprintln "STEPS 0"
    IO.println (if rep then (report prog.file 0 r vp.prog.structs [] []).compress
      else renderResult prog.file r vp.prog.structs)
    IO.Process.exit 8
  | .error e  => exitWith 4 s!"crun: {repr e}"
  | .ok c0 =>
    let (n, r, o) := runObs c0 {} fuel
    -- the run's trace, as bytes
    let so ← IO.getStdout
    so.write (ByteArray.mk o.io.out.toArray)
    so.flush
    let se ← IO.getStderr
    se.write (ByteArray.mk o.io.err.toArray)
    se.flush
    if steps then IO.eprintln s!"STEPS {n}"
    -- a result another call order may change (C11 6.5.2.2p10), and the
    -- blocks the run left allocated (7.22.3)
    if !rep then
      if let .done _ := r then
        for (l, cs) in o.notes do
          IO.eprintln (withLoc prog.file l s!"order-dependent: {", ".intercalate cs}")
        for (l, b) in o.leaks do
          IO.eprintln (withLoc prog.file l s!"leak: {b} bytes")
    IO.println (if rep then (report prog.file n r vp.prog.structs o.notes o.leaks).compress
      else renderResult prog.file r vp.prog.structs)
    match r with
    | .done _      => IO.Process.exit 0
    | .trapped _ _ => IO.Process.exit 5
    | .outOfFuel _ => IO.Process.exit 6
    | .stuck _     => IO.Process.exit 7
    | .outOfMemory _ => IO.Process.exit 8
