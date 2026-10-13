import CSemantics.Step
import CSemantics.Validate
import CSemantics.Elab

-- four-outcome result; outOfFuel and stuck are distinct from semantic outcomes
inductive RunResult where
  | done      (v : Option Value)
  | trapped   (t : Trap) (loc : Option Loc)
  | outOfFuel (loc : Option Loc)
  | stuck     (c : Config)
  deriving Repr, BEq

-- pick the right location for a trap about to be raised from config c
private def trapLoc (c : Config) (t : Trap) : Option Loc :=
  match t with
  | .noReturnValue _ => c.calls.head?.bind (·.callerLoc)
  | _ =>
    match c.cont with
    | .seq [] (.loop _ _ _ loc) => loc
    | _                         => c.curLoc

-- fuel-bounded runner; structural recursion on Nat, total
def run (c : Config) : Nat → RunResult
  | 0     => .outOfFuel c.curLoc
  | n + 1 => match step? c with
             | none                      => .stuck c
             | some (.halt (.done v))    => .done v
             | some (.halt (.trapped t)) => .trapped t (trapLoc c t)
             | some (.cont c')           => run c' n

theorem run_zero (c : Config) : run c 0 = .outOfFuel c.curLoc := rfl

theorem run_mono_of_cont {c c' : Config} {n : Nat}
    (hs : step? c = some (.cont c')) : run c (n + 1) = run c' n := by
  simp [run, hs]

private def isTerminal : RunResult → Bool
  | .done _ | .trapped _ _ => true
  | _                      => false

-- helper with explicit n for induction
private theorem run_halt_stable' (n : Nat) :
    ∀ (c : Config), isTerminal (run c n) = true → ∀ m, n ≤ m → run c m = run c n := by
  induction n with
  | zero =>
    intro c h
    simp [run, isTerminal] at h
  | succ k ih =>
    intro c h m hle
    cases hs : step? c with
    | none =>
      simp [run, hs, isTerminal] at h
    | some next =>
      cases next with
      | halt o =>
        cases o with
        | done v =>
          have hrk : run c (k + 1) = .done v := by simp [run, hs]
          rw [hrk] at h; rw [hrk]
          cases m with
          | zero  => omega
          | succ j => simp [run, hs]
        | trapped t =>
          have hrk : run c (k + 1) = .trapped t (trapLoc c t) := by simp [run, hs]
          rw [hrk] at h; rw [hrk]
          cases m with
          | zero  => omega
          | succ j => simp [run, hs]
      | cont c' =>
        have hrk : run c (k + 1) = run c' k := by simp [run, hs]
        rw [hrk] at h; rw [hrk]
        cases m with
        | zero  => omega
        | succ j =>
          simp only [run, hs]
          exact ih c' h j (by omega)

-- terminal results are stable: more fuel gives the same answer
theorem run_halt_stable {c : Config} {n : Nat}
    (h : isTerminal (run c n) = true) :
    ∀ m, n ≤ m → run c m = run c n :=
  run_halt_stable' n c h

-- helper with explicit n for induction
private theorem run_stuck_stable' (n : Nat) (c0 : Config) :
    ∀ (c : Config), run c n = .stuck c0 → ∀ m, n ≤ m → run c m = .stuck c0 := by
  induction n with
  | zero =>
    intro c h
    simp [run] at h
  | succ k ih =>
    intro c h m hle
    cases hs : step? c with
    | none =>
      simp only [run, hs] at h
      cases m with
      | zero  => omega
      | succ j =>
        simp only [run, hs]
        exact h
    | some next =>
      cases next with
      | halt o =>
        cases o with
        | done v    => simp [run, hs] at h
        | trapped t => simp [run, hs] at h
      | cont c' =>
        simp only [run, hs] at h
        cases m with
        | zero  => omega
        | succ j =>
          simp only [run, hs]
          exact ih c' h j (by omega)

-- stuck results are also stable
theorem run_stuck_stable {c c0 : Config} {n : Nat}
    (h : run c n = .stuck c0) :
    ∀ m, n ≤ m → run c m = .stuck c0 :=
  run_stuck_stable' n c0 c h

-- entry point: build initial config and run with given fuel
def runProgram (prog : ValidatedProgram) (fn : String) (args : List Arg)
    (fuel : Nat) : Except InitError RunResult :=
  (initConfig prog fn args).map (run · fuel)

-- format a Loc in GNU error format: file:line:col or file:line. A Loc
-- whose file is none is in the program's own file (CSemantics/Ast.lean);
-- the caller passes that name as `file`.
def locToString (file : String) (l : Loc) : String :=
  let fileStr := l.file.getD file
  let colStr  := match l.col with | .none => "" | .some c => s!":{c}"
  s!"{fileStr}:{l.line}{colStr}"

-- canonical result renderer matching oracle printf("%d\n", _result)
-- traps and out-of-fuel include location when available (GNU format: file:line:col: ...)
def renderResult (file : String) (r : RunResult) : String :=
  match r with
  | .done (.some (.int _ v)) => toString v
  | .done .none               => "DONE_VOID"
  | .trapped t loc            =>
    let locPfx := match loc with | .none => "" | .some l => locToString file l ++ ": "
    s!"{locPfx}TRAP {repr t}"
  | .outOfFuel loc            =>
    match loc with | .none => "OUTOFFUEL" | .some l => s!"{locToString file l}: OUTOFFUEL"
  | .stuck _                  => "STUCK"

/-- info: 'run_zero' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in #print axioms run_zero

/-- info: 'run_mono_of_cont' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in #print axioms run_mono_of_cont

/-- info: 'run_halt_stable' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in #print axioms run_halt_stable

/-- info: 'run_stuck_stable' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in #print axioms run_stuck_stable

-- whole-program static type-check: calls Types.typeOf on every expression
-- position, mirroring Validate.lean's checkStmt traversal (curLoc threaded
-- through codeLoc nodes) but reporting a located TypeError. Types.lean's
-- typeOf itself carries no location, so the location is tracked here, in
-- the pipeline glue, rather than in CSemantics/Types.lean. enumConsts/
-- enumTypes mirror Validate.lean's validate: enumerator member names vs.
-- enum definitions.
private def typeCheckExpr (ctx : TyCtx) (enumConsts : List String) (enumTypes : List CEnumDef)
    (curLoc : Option Loc) (e : CExpr) : Except (Option Loc × TypeError) Unit :=
  match typeOf ctx enumConsts enumTypes e with
  | .ok _    => .ok ()
  | .error t => .error (curLoc, t)

-- wrap a pure Types.lean result with the current location
private def wrapTE {α : Type} (curLoc : Option Loc) : Except TypeError α → Except (Option Loc × TypeError) α
  | .ok a    => .ok a
  | .error e => .error (curLoc, e)

-- checkAssignable, run here where e's static type is already in hand
private def typeCheckAssign (ctx : TyCtx) (enumConsts : List String) (enumTypes : List CEnumDef)
    (curLoc : Option Loc) (d : CType) (e : CExpr) : Except (Option Loc × TypeError) Unit :=
  match typeOf ctx enumConsts enumTypes e with
  | .error t => .error (curLoc, t)
  | .ok eTy  => wrapTE curLoc (checkAssignable enumTypes d e eTy)

-- retTy: the enclosing function's declared return type, fixed for the whole
-- traversal (C11 6.8.6.4p3), mirroring Elab.lean's elabStmt
private def typeCheckStmt (ctx : TyCtx) (enumConsts : List String) (enumTypes : List CEnumDef) (retTy : CType)
    (curLoc : Option Loc) : CStmt → Except (Option Loc × TypeError) Unit
  -- C11 6.7.9p11: the initializer must be assignable to the declared type
  | .decl _ ty init => init.elim (.ok ()) (typeCheckAssign ctx enumConsts enumTypes curLoc ty)
  | .assign op l r  =>
      match typeOf ctx enumConsts enumTypes l, typeOf ctx enumConsts enumTypes r with
      | .error t, _ => .error (curLoc, t)
      | _, .error t => .error (curLoc, t)
      | .ok lTy, .ok rTy => wrapTE curLoc (checkAssignStmt enumTypes op l lTy r rTy)
  | .ite e thn els  =>
      typeCheckExpr ctx enumConsts enumTypes curLoc e *>
      thn.attach.forM (fun ⟨s, _⟩ => typeCheckStmt ctx enumConsts enumTypes retTy curLoc s) *>
      (match els with
       | .none    => .ok ()
       | .some ls => ls.attach.forM (fun ⟨s, _⟩ => typeCheckStmt ctx enumConsts enumTypes retTy curLoc s))
  | .whl e body     =>
      typeCheckExpr ctx enumConsts enumTypes curLoc e *>
      body.attach.forM (fun ⟨s, _⟩ => typeCheckStmt ctx enumConsts enumTypes retTy curLoc s)
  | .dowhile e body =>
      typeCheckExpr ctx enumConsts enumTypes curLoc e *>
      body.attach.forM (fun ⟨s, _⟩ => typeCheckStmt ctx enumConsts enumTypes retTy curLoc s)
  | .for_ ini cond step body =>
      (match ini with | .none => .ok () | .some s => typeCheckStmt ctx enumConsts enumTypes retTy curLoc s) *>
      cond.elim (.ok ()) (typeCheckExpr ctx enumConsts enumTypes curLoc) *>
      (match step with | .none => .ok () | .some s => typeCheckStmt ctx enumConsts enumTypes retTy curLoc s) *>
      body.attach.forM (fun ⟨s, _⟩ => typeCheckStmt ctx enumConsts enumTypes retTy curLoc s)
  | .switch e cases =>
      (match typeOf ctx enumConsts enumTypes e with
       | .error t => .error (curLoc, t)
       | .ok eTy  => wrapTE curLoc (checkSwitchLabels enumTypes eTy cases)) *>
      cases.attach.forM (fun ⟨c, _⟩ => match c with
        | .mk _ body => body.attach.forM (fun ⟨s, _⟩ => typeCheckStmt ctx enumConsts enumTypes retTy curLoc s))
  | .brk            => .ok ()
  -- C11 6.8.6.4p3: the returned value must be assignable to the function's return type
  | .ret v          => v.elim (.ok ()) (typeCheckAssign ctx enumConsts enumTypes curLoc retTy)
  | .exprstmt e     => typeCheckExpr ctx enumConsts enumTypes curLoc e
  | .codeLoc l s    => typeCheckStmt ctx enumConsts enumTypes retTy (some l) s
termination_by s => sizeOf s
decreasing_by
  all_goals first
    | (have h1 := List.sizeOf_lt_of_mem ‹_ ∈ (_ : List CStmt)›
       have h2 := List.sizeOf_lt_of_mem ‹_ ∈ (_ : List CCase)›
       simp at h1 h2 ⊢; omega)
    | (have h := List.sizeOf_lt_of_mem ‹_ ∈ (_ : List CStmt)›; simp at h ⊢; omega)
    | (simp_wf; omega)

private def typeCheckProg (prog : CProgram) (enumConsts : List String) (enumTypes : List CEnumDef) :
    Except (Option Loc × TypeError) Unit :=
  prog.functions.forM fun f =>
    let scope := f.params.map (fun p => (p.name, p.ty)) ++ f.body.flatMap declaredTypes
    let ctx : TyCtx := { vars := scope, funcs := prog.functions.map (fun g => (g.name, g)) }
    f.body.forM (typeCheckStmt ctx enumConsts enumTypes f.ret f.loc)

-- one stage of the pipeline below failed; each variant carries exactly what
-- that stage's own Except carries, so a caller can report it the same way
-- it always has (location + repr).
inductive PipelineError where
  | validation (e : Located ValidationError)
  | typeError  (loc : Option Loc) (e : TypeError)
  deriving Repr

-- the full sequence crun runs on a freshly-parsed program: validate the
-- surface form, type-check it, elaborate to core form, validate the
-- elaborated form, check that the elaborator inserted a conversion wherever
-- one was needed (CSemantics/Validate.lean's checkConversions), then check
-- that it is in core form (checkCoreForm: anything the elaborator failed to
-- lower is a located rejection here, never a stuck run). checkConversions
-- runs before checkCoreForm so a not-yet-executable construct (pointers) is
-- still elaborated, validated, and conversion-checked in full, and only then
-- stopped — never earlier, and never at runtime. Shared by Crun.lean,
-- LeanDiff.lean, and any test needing the same sequence, so the three can't
-- drift from each other — see docs/adr/0003-implicit-conversions.md.
def fullPipeline (prog : CProgram) : Except PipelineError ValidatedProgram := do
  let _ ← (validate prog).mapError .validation
  let enumConsts := prog.enums.flatMap (fun e => e.members.map (·.1))
  let enumTypes  := prog.enums
  let _ ← (typeCheckProg prog enumConsts enumTypes).mapError (fun (loc, e) => .typeError loc e)
  let elaborated := elabProg prog
  let vp ← (validate elaborated).mapError .validation
  let _ ← (checkConversions vp.funs enumConsts enumTypes elaborated).mapError .validation
  let _ ← (checkCoreForm elaborated).mapError .validation
  return vp
