import CSemantics.FromJson
import CSemantics.Validate
import CSemantics.Elab
import CSemantics.Run
import CSemantics.Types
import Lean.Data.Json

-- mirrors Run.lean's private locToString (not importable: that def is private there)
private def locToString (l : Loc) : String :=
  let fileStr := l.file.getD "<unknown>"
  let colStr  := match l.col with | .none => "" | .some c => s!":{c}"
  s!"{fileStr}:{l.line}{colStr}"

private def withLoc (loc : Option Loc) (msg : String) : String :=
  match loc with
  | .none   => msg
  | .some l => s!"{locToString l}: {msg}"

private def exitWith {α : Type} (code : UInt8) (msg : String) : IO α := do
  IO.eprintln msg
  IO.Process.exit code

-- collect (name, declared type) pairs from a function's params + body decls,
-- mirroring Validate.lean's declaredNames (flow-insensitive). written partial:
-- this is CLI-driver glue, not part of the proved core, so no termination proof.
private partial def declaredTypesStmt : CStmt → List (String × CType)
  | .decl n ty _    => [(n, ty)]
  | .ite _ thn els  => thn.flatMap declaredTypesStmt ++ (els.getD []).flatMap declaredTypesStmt
  | .whl _ body     => body.flatMap declaredTypesStmt
  | .dowhile _ body => body.flatMap declaredTypesStmt
  | .for_ ini _ _ body =>
      (match ini with | .none => [] | .some s => declaredTypesStmt s) ++
      body.flatMap declaredTypesStmt
  | .switch _ cases =>
      cases.flatMap (fun c => match c with | .mk _ body => body.flatMap declaredTypesStmt)
  | .codeLoc _ s => declaredTypesStmt s
  | _ => []

-- whole-program static type-check: calls Types.typeOf on every expression
-- position, mirroring Validate.lean's checkStmt traversal (curLoc threaded
-- through codeLoc nodes) but reporting a located TypeError. Types.lean's
-- typeOf itself carries no location, so the location is tracked here in the
-- driver rather than in CSemantics/Types.lean. enumConsts/enumTypes mirror
-- Validate.lean's validate: enumerator member names vs. enum tag names.
private partial def typeCheckExpr (ctx : TyCtx) (enumConsts enumTypes : List String)
    (curLoc : Option Loc) (e : CExpr) : Except (Option Loc × TypeError) Unit :=
  match typeOf ctx enumConsts enumTypes e with
  | .ok _    => .ok ()
  | .error t => .error (curLoc, t)

private partial def typeCheckStmt (ctx : TyCtx) (enumConsts enumTypes : List String)
    (curLoc : Option Loc) : CStmt → Except (Option Loc × TypeError) Unit
  | .decl _ _ init  => init.elim (.ok ()) (typeCheckExpr ctx enumConsts enumTypes curLoc)
  | .assign _ l r   =>
      typeCheckExpr ctx enumConsts enumTypes curLoc l *>
      typeCheckExpr ctx enumConsts enumTypes curLoc r
  | .ite e thn els  =>
      typeCheckExpr ctx enumConsts enumTypes curLoc e *>
      thn.forM (typeCheckStmt ctx enumConsts enumTypes curLoc) *>
      (els.getD []).forM (typeCheckStmt ctx enumConsts enumTypes curLoc)
  | .whl e body     =>
      typeCheckExpr ctx enumConsts enumTypes curLoc e *>
      body.forM (typeCheckStmt ctx enumConsts enumTypes curLoc)
  | .dowhile e body =>
      typeCheckExpr ctx enumConsts enumTypes curLoc e *>
      body.forM (typeCheckStmt ctx enumConsts enumTypes curLoc)
  | .for_ ini cond step body =>
      (match ini with | .none => .ok () | .some s => typeCheckStmt ctx enumConsts enumTypes curLoc s) *>
      cond.elim (.ok ()) (typeCheckExpr ctx enumConsts enumTypes curLoc) *>
      (match step with | .none => .ok () | .some s => typeCheckStmt ctx enumConsts enumTypes curLoc s) *>
      body.forM (typeCheckStmt ctx enumConsts enumTypes curLoc)
  | .switch e cases =>
      typeCheckExpr ctx enumConsts enumTypes curLoc e *>
      cases.forM (fun c => match c with
        | .mk _ body => body.forM (typeCheckStmt ctx enumConsts enumTypes curLoc))
  | .brk            => .ok ()
  | .ret v          => v.elim (.ok ()) (typeCheckExpr ctx enumConsts enumTypes curLoc)
  | .exprstmt e     => typeCheckExpr ctx enumConsts enumTypes curLoc e
  | .codeLoc l s    => typeCheckStmt ctx enumConsts enumTypes (some l) s

private def typeCheckProg (prog : CProgram) : Except (Option Loc × TypeError) Unit :=
  let enumConsts := prog.enums.flatMap (fun e => e.members.map (·.1))
  let enumTypes  := prog.enums.map (·.name)
  let funcs := prog.functions.map (fun f => (f.name, f))
  prog.functions.forM fun f =>
    let scope := f.params.map (fun p => (p.name, p.ty)) ++ f.body.flatMap declaredTypesStmt
    let ctx : TyCtx := { vars := scope, funcs := funcs }
    f.body.forM (typeCheckStmt ctx enumConsts enumTypes f.loc)

-- step-counting variant of Run.lean's `run`/`trapLoc`, used only by --steps:
-- CSemantics/Run.lean's `run` does not expose how many steps it took, so
-- this mirrors its exact match structure (over the public `step?`) while
-- threading a counter alongside the same RunResult.
private def runCounted (c : Config) : Nat → Nat × RunResult
  | 0     => (0, .outOfFuel c.curLoc)
  | n + 1 =>
    match step? c with
    | none                      => (0, .stuck c)
    | some (.halt (.done v))    => (0, .done v)
    | some (.halt (.trapped t)) =>
        let loc := match t with
          | .noReturnValue _ => c.calls.head?.bind (·.callerLoc)
          | _ => match c.cont with
                 | .seq [] (.loop _ _ _ l) => l
                 | _                       => c.curLoc
        (0, .trapped t loc)
    | some (.cont c')           =>
        let (k, r) := runCounted c' n
        (k + 1, r)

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
  | .array _     => none
  | .enum _      => none

-- parse whitespace-already-split tokens into Args walking the parameter
-- list: an array param consumes <L> then L element tokens; the immediately
-- following scalar param (the length) binds to L without consuming another
-- token. mirrors LeanDiff.lean's parseArgs exactly.
private def parseArgs (params : List Param) (tokens : List String) : Option (List Arg) :=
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
            let i ← parseDecInt t; some (mkVal ⟨true, .int_⟩ i))
          let arrArg : Arg := .array vs.toArray
          let lenArg : Arg := .scalar (← parseValue lenP.ty (toString L))
          let rest ← go restP restToks'
          some (arrArg :: lenArg :: rest)
  | { ty := .array _, .. } :: [], _ => none
  | p :: restP, tok :: restToks => do
      let v ← parseValue p.ty tok
      let rest ← go restP restToks
      some (.scalar v :: rest)

private def usage := "usage: crun <file.c> <fn> [--fuel N] [--steps] <arg>..."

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
  let (fuel, steps, argToks) ← match scanArgs (args.drop 2) 100000 false [] with
    | .ok r    => pure r
    | .error e => exitWith 1 s!"crun: {e}"

  -- 1. parse via the front-end
  let out ← IO.Process.output { cmd := "python3", args := #["frontend/c_to_json.py", file] }
  if out.exitCode != 0 then exitWith 1 out.stderr.trimAscii.toString
  let prog : CProgram ← match (do
      let j ← Lean.Json.parse out.stdout
      (Lean.fromJson? j : Except String CProgram)) with
    | .ok p    => pure p
    | .error e => exitWith 1 s!"crun: parse error: {e}"

  -- 2. validate (surface form)
  match validate prog with
  | .error le => exitWith 3 (withLoc le.loc s!"ValidationError {repr le.err}")
  | .ok _ =>

  -- 3. type-check (surface form)
  match typeCheckProg prog with
  | .error (loc, te) => exitWith 2 (withLoc loc s!"TypeError {repr te}")
  | .ok () =>

  -- 4. elaborate; validate again (mechanically required: ValidatedProgram's
  -- constructor is private to `validate`, and runProgram needs one built
  -- from the elaborated, core-form program)
  let elaborated := elabProg prog
  match validate elaborated with
  | .error le => exitWith 3 (withLoc le.loc s!"ValidationError {repr le.err}")
  | .ok vp =>

  let entry ← match vp.prog.functions.find? (·.name == fn) with
    | .some f => pure f
    | .none   => exitWith 4 s!"crun: no function named '{fn}'"
  let argList ← match parseArgs entry.params argToks with
    | .some a => pure a
    | .none   => exitWith 4 "crun: bad arguments for entry function"

  -- 5. run
  match initConfig vp fn argList with
  | .error e  => exitWith 4 s!"crun: {repr e}"
  | .ok c0 =>
    let (n, r) := runCounted c0 fuel
    if steps then IO.eprintln s!"STEPS {n}"
    IO.println (renderResult r)
    match r with
    | .done _      => IO.Process.exit 0
    | .trapped _ _ => IO.Process.exit 5
    | .outOfFuel _ => IO.Process.exit 6
    | .stuck _     => IO.Process.exit 7
