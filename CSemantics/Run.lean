import CSemantics.Step
import CSemantics.Validate

-- four-outcome result; outOfFuel and stuck are distinct from semantic outcomes
inductive RunResult where
  | done      (v : Option Value)
  | trapped   (t : Trap)
  | outOfFuel
  | stuck     (c : Config)
  deriving Repr, BEq

-- fuel-bounded runner; structural recursion on Nat, total
def run (c : Config) : Nat → RunResult
  | 0     => .outOfFuel
  | n + 1 => match step? c with
             | none                      => .stuck c
             | some (.halt (.done v))    => .done v
             | some (.halt (.trapped t)) => .trapped t
             | some (.cont c')           => run c' n

theorem run_zero (c : Config) : run c 0 = .outOfFuel := rfl

theorem run_mono_of_cont {c c' : Config} {n : Nat}
    (hs : step? c = some (.cont c')) : run c (n + 1) = run c' n := by
  simp [run, hs]

private def isTerminal : RunResult → Bool
  | .done _ | .trapped _ => true
  | _                    => false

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
          have hrk : run c (k + 1) = .trapped t := by simp [run, hs]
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
def runProgram (prog : ValidatedProgram) (fn : String) (args : List Value)
    (fuel : Nat) : Except InitError RunResult :=
  (initConfig prog fn args).map (run · fuel)

-- canonical result renderer matching oracle printf("%d\n", _result)
def renderResult (r : RunResult) : String :=
  match r with
  | .done (.some (.int32  v)) => s!"{v.toInt}"
  | .done (.some (.int64  v)) => s!"{v.toInt}"
  | .done (.some (.uint32 v)) => s!"{v.toNat}"
  | .done (.some (.int8   v)) => s!"{v.toInt}"
  | .done .none               => "DONE_VOID"
  | .trapped t                => s!"TRAP {repr t}"
  | .outOfFuel                => "OUTOFFUEL"
  | .stuck _                  => "STUCK"

/-- info: 'run_zero' depends on axioms: [propext, Quot.sound] -/
#guard_msgs in #print axioms run_zero

/-- info: 'run_mono_of_cont' depends on axioms: [propext, Quot.sound] -/
#guard_msgs in #print axioms run_mono_of_cont

/-- info: 'run_halt_stable' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in #print axioms run_halt_stable

/-- info: 'run_stuck_stable' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in #print axioms run_stuck_stable
