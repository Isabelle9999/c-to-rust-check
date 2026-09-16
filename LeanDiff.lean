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
  | .int   => some (.int32  (Int32.ofInt i))
  | .long  => some (.int64  (Int64.ofInt i))
  | .uint  => some (.uint32 (UInt32.ofNat i.toNat))
  | .char  => some (.int8   (Int8.ofInt i))
  | _      => none

-- parse whitespace-separated tokens into Args walking the parameter list.
-- array param: consumes <L> then L element tokens; the immediately following
-- scalar param (the length) is bound to L without consuming another token.
private def parseArgs (params : List Param) (tokens : List String)
    : Option (List Arg) :=
  go params tokens
where
  go : List Param → List String → Option (List Arg)
  | [],     []      => some []
  | [],     _ :: _  => none
  | _ :: _, []      => none
  | { ty := .array _, .. } :: lenP :: restP, tok :: restToks => do
      let L ← parseDecInt tok
      if L < 0 then none
      else
        let n := L.toNat
        if restToks.length < n then none
        else
          let elemToks := restToks.take n
          let restToks' := restToks.drop n
          let vs ← elemToks.mapM (fun t => do
            let i ← parseDecInt t; some (.int32 (Int32.ofInt i)))
          let arrArg : Arg := .array vs.toArray
          let lenArg : Arg := .scalar (← parseValue lenP.ty (toString L))
          let rest ← go restP restToks'
          some (arrArg :: lenArg :: rest)
  | { ty := .array _, .. } :: [], _ => none
  | p :: restP, tok :: restToks => do
      let v ← parseValue p.ty tok
      let rest ← go restP restToks
      some (.scalar v :: rest)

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
    match parseArgs params tokens with
    | none =>
      IO.eprintln s!"parse error: {input}"
      IO.Process.exit 1
    | some args =>
      match runProgram vp fn args fuel with
      | .error e => IO.println s!"INITERROR {repr e}"
      | .ok r    => IO.println (renderResult r)
