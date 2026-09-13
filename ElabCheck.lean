import CSemantics.FromJson
import CSemantics.Elab
import CSemantics.Render
import Lean.Data.Json

def main (args : List String) : IO Unit := do
  if args.length < 2 then
    IO.eprintln "usage: elabcheck <golden.json> <identity|elab>"
    IO.Process.exit 1
  let path := args[0]!
  let mode := args[1]!
  let raw  ← IO.FS.readFile path
  let json ← IO.ofExcept (Lean.Json.parse raw)
  let prog ← IO.ofExcept (Lean.fromJson? json : Except String CProgram)
  let out  := if mode == "elab" then render (elabProg prog) else render prog
  IO.print out
