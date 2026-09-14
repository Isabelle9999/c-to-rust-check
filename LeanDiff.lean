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

-- parse a Value from a string token according to CType
private def parseValue (ty : CType) (tok : String) : Option Value := do
  let i ← parseDecInt tok
  match ty with
  | .int   => some (.int32  (Int32.ofInt i))
  | .long  => some (.int64  (Int64.ofInt i))
  | .uint  => some (.uint32 (UInt32.ofNat i.toNat))
  | .char  => some (.int8   (Int8.ofInt i))
  | _      => none  -- array params not handled

-- parse whitespace-separated tokens into Values using param types
private def parseInputs (params : List Param) (tokens : List String)
    : Option (List Value) :=
  if params.length != tokens.length then none
  else (params.zip tokens).mapM (fun (p, tok) => parseValue p.ty tok)

def main (args : List String) : IO Unit := do
  if args.length < 2 then
    IO.eprintln "usage: lean_diff <golden.json> <baseline.txt> [fuel]"
    IO.Process.exit 1
  let goldenPath   := args[0]!
  let baselinePath := args[1]!
  let fuel : Nat :=
    if args.length >= 3 then (args[2]!.toNat?).getD 100000 else 100000
  -- deserialize
  let raw  ← IO.FS.readFile goldenPath
  let json ← IO.ofExcept (Lean.Json.parse raw)
  let prog ← IO.ofExcept (Lean.fromJson? json : Except String CProgram)
  -- validate, elaborate, validate
  let _   ← IO.ofExcept (validate prog  |>.mapError (fun e => s!"validate: {repr e}"))
  let elaborated := elabProg prog
  let vp  ← IO.ofExcept (validate elaborated  |>.mapError (fun e => s!"validate-elab: {repr e}"))
  -- target function: first function in the elaborated program
  let fn  ← match vp.prog.functions.head? with
    | some f => pure f.name
    | none   => IO.eprintln "no functions in program" *> IO.Process.exit 1
  let params := match vp.prog.functions.head? with
    | some f => f.params
    | none   => []
  -- process baseline
  let baseline ← IO.FS.readFile baselinePath
  for line in baseline.splitOn "\n" do
    let line := line.trimAscii.toString
    if line.isEmpty || line.startsWith "#" then continue
    let cols := line.splitOn "\t"
    let input := cols.head?.getD ""
    let tokens := (input.split Char.isWhitespace).toArray.toList.map (·.toString)
                    |>.filter fun s => !s.isEmpty
    match parseInputs params tokens with
    | none =>
      IO.eprintln s!"parse error: {input}"
      IO.Process.exit 1
    | some vals =>
      match runProgram vp fn vals fuel with
      | .error e => IO.println s!"INITERROR {repr e}"
      | .ok r    => IO.println (renderResult r)
