import CSemantics.FromJson
import CSemantics.Validate
import CSemantics.Elab
import CSemantics.Run
import Lean.Data.Json

-- parse a decimal integer string, including negative
private def parseDecInt (s : String) : Option Int :=
  if s.startsWith "-" then
    (s.drop 1).toNat?.map (fun n => -(n : Int))
  else
    s.toNat?.map (fun n => (n : Int))

-- parse a scalar Value from a string token according to CType
private def parseValue (ty : CType) (tok : String) : Option Value := do
  let i ← parseDecInt tok
  match ty with
  | .scalar it _ => some (mkVal it i)
  | .array _ _   => none
  | _            => none

-- parse whitespace-separated tokens into Args walking the parameter list.
-- a pointer-to-integer param takes an array: <L> then L element tokens; the
-- immediately following scalar param (the length) is bound to L without
-- consuming another token.
private def parseArgs (params : List Param) (tokens : List String)
    : Option (List Arg) :=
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

-- a program's result as its baseline line gives it (bench/gen_baselines.py's
-- _encode_result): the status & 255, then stdout and stderr, a backslash as
-- two, and ';' and every byte outside 0x20-0x7e as \x and two hex digits
def encodeResult (s : Int) (io : IOState) : String :=
  let esc (bs : List UInt8) := String.join (bs.map fun b =>
    if b == 92 then "\\\\"
    else if 32 ≤ b && b ≤ 126 && b != 59 then String.singleton (Char.ofNat b.toNat)
    else "\\x" ++ String.ofList ((Nat.toDigits 16 (b.toNat + 256)).drop 1))
  s!"rc={s % 256};out={esc io.out};err={esc io.err}"

def main (args : List String) : IO Unit := do
  if args.length < 3 then
    IO.eprintln "usage: lean_diff <golden.json> <baseline.txt> <fn_name|main> [fuel]"
    IO.Process.exit 1
  let goldenPath   := args[0]!
  let baselinePath := args[1]!
  let fnName       := args[2]!
  let fuel : Nat :=
    if args.length >= 4 then (args[3]!.toNat?).getD 100000 else 100000
  -- deserialize
  let raw  ← IO.FS.readFile goldenPath
  let json ← IO.ofExcept (Lean.Json.parse raw)
  let prog ← IO.ofExcept (Lean.fromJson? json : Except String CProgram)
  -- validate (surface) → type-check → elaborate → validate (elaborated) →
  -- check conversions: CSemantics/Run.lean's fullPipeline, shared with
  -- Crun.lean and tests/GoldenTests.lean
  let vp ← IO.ofExcept (fullPipeline prog |>.mapError (fun e => s!"fullPipeline: {repr e}"))
  -- target function: look up by name
  let entry ← match vp.prog.functions.find? (·.name == fnName) with
    | some f => pure f
    | none   => IO.eprintln s!"no function named '{fnName}'" *> IO.Process.exit 1
  let fn     := fnName
  let params := entry.params
  -- process baseline
  let baseline ← IO.FS.readFile baselinePath
  for line in baseline.splitOn "\n" do
    let line := line.trimAscii.toString
    if line.isEmpty || line.startsWith "#" then continue
    let cols := line.splitOn "\t"
    let input := cols.head?.getD ""
    -- main: the input a vector's path, its argv and stdin
    if fn == "main" then
      let j ← IO.ofExcept (Lean.Json.parse (← IO.FS.readFile input))
      if (j.getObjVal? "env").toOption.isSome then
        IO.println "UNSUPPORTED env"
        continue
      let argv ← IO.ofExcept (j.getObjValAs? (List String) "argv")
      let stdin ← IO.ofExcept (j.getObjValAs? String "stdin")
      match initConfig vp fn (mainArgs entry argv) false stdin.toUTF8.toList with
      | .error .OutOfMemory => IO.println (renderResult prog.file (.outOfMemory none) vp.prog.structs)
      | .error e => IO.println s!"INITERROR {repr e}"
      | .ok c =>
        let (_, r, o) := runObs c {} fuel
        IO.println (match exitStatus r with
          | .some s => encodeResult s o.io
          | .none   => renderResult prog.file r vp.prog.structs)
      continue
    let tokens := (input.split Char.isWhitespace).toArray.toList.map (·.toString)
                    |>.filter fun s => !s.isEmpty
    match parseArgs params tokens with
    | none =>
      IO.eprintln s!"parse error: {input}"
      IO.Process.exit 1
    | some args =>
      match runProgram vp fn args fuel with
      | .error e => IO.println s!"INITERROR {repr e}"
      | .ok r    => IO.println (renderResult prog.file r vp.prog.structs)
