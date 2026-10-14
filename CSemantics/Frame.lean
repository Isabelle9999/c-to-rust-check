import CSemantics.Step

-- ── Group 1: arrSet index properties ─────────────────────────────────────────

theorem arrWrite_length (arr : Array Value) (i : Nat) (h : i < arr.size) (v : Value) :
    (arrSet arr i h v).size = arr.size :=
  Array.size_set h

theorem arrWrite_get_same (arr : Array Value) (i : Nat) (h : i < arr.size) (v : Value) :
    (arrSet arr i h v)[i]? = some v := by
  simp [arrSet, Array.size_set, h]

theorem arrWrite_get_other (arr : Array Value) (i j : Nat) (h : i < arr.size) (v : Value)
    (hne : j ≠ i) :
    (arrSet arr i h v)[j]? = arr[j]? := by
  simp [arrSet, Array.getElem?_set_ne h (Ne.symm hne)]

-- ── Group 2: array-name frame ─────────────────────────────────────────────────

theorem arrWrite_other_arrays (env : Env) (a b : String) (arr' : Array Value)
    (hne : b ≠ a) :
    (env.arrays.insert a arr').get? b = env.arrays.get? b := by
  rw [Std.HashMap.get?_insert]
  simp [Ne.symm hne]

-- ── writesArray predicate ──────────────────────────────────────────────────────
-- conservative: returns true for call statements (they may alias-write via params)

def writesArray : CStmt → String → Bool
  | .assign "=" (.index (.var b) _) _, a => b == a
  | .assign "=" (.var _) (.call _ args), a =>
      args.any (fun e => match e with | .var x => x == a | _ => false)
  | .decl _ _ (.some (.call _ args)), a =>
      args.any (fun e => match e with | .var x => x == a | _ => false)
  | .exprstmt (.call _ args), a =>
      args.any (fun e => match e with | .var x => x == a | _ => false)
  | _, _ => false

instance (s : CStmt) (a : String) : Decidable (writesArray s a = false) :=
  inferInstanceAs (Decidable ((writesArray s a) = false))

-- ── Group 2 cont: step-level frame ────────────────────────────────────────────
-- hncall guards out call-entry and call-return steps (their calls stack changes)

theorem step_preserves_untouched_array {c c' : Config} (a : String)
    (hstep : Step c (.cont c'))
    (hncall : c'.calls = c.calls)
    (hnw : ∀ s rest k, c.cont = .seq (s :: rest) k → writesArray s a = false) :
    c'.env.arrays.get? a = c.env.arrays.get? a := by
  cases hstep with
  | seqEmpty _ _                           => rfl
  | scopeExit _                            => rfl
  | loopRetestExit _ _ _                   => rfl
  | loopRetestLoop _ _ _                   => rfl
  | declNone _                             => rfl
  | declOk _ _ _                           => rfl
  | callDecl _ _ _ =>
      -- c'.calls = newFrame :: c.calls ≠ c.calls
      simp at hncall
  | assignScalar _ _ _ _                   => rfl
  | callAssign _ _ _ _ =>
      simp at hncall
  | assignArr hcont _ harr heval_i hbounds heval_e =>
      have hw := hnw _ _ _ hcont
      simp only [writesArray] at hw
      rw [Std.HashMap.get?_insert]
      simp [hw]
  | assignDeref _ _                        => rfl
  | exprstmtOk _ _ _                       => rfl
  | callExprstmt _ _ _ =>
      simp at hncall
  | iteFalse _ _ _                         => rfl
  | iteTrue _ _ _                          => rfl
  | stopFrame hcont hcalls hdest =>
      -- c'.calls = more, c.calls = fr :: more → hncall : more = fr :: more → absurd
      simp [hcalls] at hncall
  | retFrameNone hcont hcalls hdest =>
      simp [hcalls] at hncall
  | retFrameOk hcont heval hcalls hdest =>
      simp [hcalls] at hncall
  | retFrameVoid hcont heval hcalls hdest =>
      simp [hcalls] at hncall
  | whlEnterSkip _ _ _                     => rfl
  | whlEnterLoop _ _ _                     => rfl
  | brkUnwind _ _                          => rfl
  | codeLoc _                              => rfl
  | blockEnter _ _                         => rfl
  | objOk _ _                              => rfl

-- ── Group 3: scalar/array independence ────────────────────────────────────────

theorem scalar_assign_preserves_arrays (env : Env) (sc : Std.HashMap String (Option Value)) :
    { env with scalars := sc }.arrays = env.arrays := rfl

theorem array_assign_preserves_scalars (env : Env) (ar : Std.HashMap String (Array Value)) :
    { env with arrays := ar }.scalars = env.scalars := rfl

-- ── funcs_unchanged: every step leaves funcs intact ───────────────────────────

theorem funcs_unchanged {c c' : Config} (h : Step c (.cont c')) : c'.funcs = c.funcs := by
  cases h <;> rfl

-- ── axiom guards ──────────────────────────────────────────────────────────────

/-- info: 'arrWrite_length' depends on axioms: [propext] -/
#guard_msgs in #print axioms arrWrite_length
/-- info: 'arrWrite_get_same' depends on axioms: [propext] -/
#guard_msgs in #print axioms arrWrite_get_same
/-- info: 'arrWrite_get_other' depends on axioms: [propext] -/
#guard_msgs in #print axioms arrWrite_get_other
/-- info: 'arrWrite_other_arrays' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in #print axioms arrWrite_other_arrays
/-- info: 'step_preserves_untouched_array' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in #print axioms step_preserves_untouched_array
/-- info: 'scalar_assign_preserves_arrays' depends on axioms: [propext, Quot.sound] -/
#guard_msgs in #print axioms scalar_assign_preserves_arrays
/-- info: 'array_assign_preserves_scalars' depends on axioms: [propext, Quot.sound] -/
#guard_msgs in #print axioms array_assign_preserves_scalars
/-- info: 'funcs_unchanged' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in #print axioms funcs_unchanged
