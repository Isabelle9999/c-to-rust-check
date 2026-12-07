import CSemantics.Step

-- ── funcs_unchanged: every step leaves funcs intact ───────────────────────────

theorem funcs_unchanged {c c' : Config} (h : Step c (.cont c')) : c'.funcs = c.funcs := by
  cases h <;> rfl

-- statics_unchanged: every step leaves the static objects' table intact

theorem statics_unchanged {c c' : Config} (h : Step c (.cont c')) : c'.statics = c.statics := by
  cases h <;> rfl

-- fns_unchanged: every step leaves the function blocks' table intact

theorem fns_unchanged {c c' : Config} (h : Step c (.cont c')) : c'.fns = c.fns := by
  cases h <;> rfl

-- files_unchanged: every step leaves the stream blocks' table intact

theorem files_unchanged {c c' : Config} (h : Step c (.cont c')) : c'.files = c.files := by
  cases h <;> rfl

-- an I/O call only appends to stdout and stderr
theorem put_extends (io : IOState) (n : Nat) (bs : List UInt8) :
    io.out <+: (io.put n bs).out ∧ io.err <+: (io.put n bs).err := by
  unfold IOState.put IOState.out IOState.err
  split
  · rw [List.reverse_append]
    exact ⟨List.prefix_append _ _, List.prefix_refl _⟩
  · split
    · rw [List.reverse_append]
      exact ⟨List.prefix_refl _, List.prefix_append _ _⟩
    · exact ⟨List.prefix_refl _, List.prefix_refl _⟩

theorem next_extends (io : IOState) :
    io.out <+: io.next.2.out ∧ io.err <+: io.next.2.err := by
  unfold IOState.next
  split <;> exact ⟨List.prefix_refl _, List.prefix_refl _⟩

theorem ioCall_extends {mem env files io g args m io' v}
    (h : ioCall mem env files io g args = .ok (m, io', v)) :
    io.out <+: io'.out ∧ io.err <+: io'.err := by
  unfold ioCall at h
  split at h
  -- exit returns no value
  · simp only [Except.mapError, bind, Except.bind] at h
    repeat' split at h
    all_goals cases h
  simp only [Except.mapError] at h
  split at h
  · cases h
  rename_i r hr
  cases h
  simp only [bind, Except.bind, pure, Except.pure] at hr
  repeat' split at hr
  all_goals first
    | (cases hr; done)
    | (cases hr <;> first
        | exact put_extends _ _ _
        | exact next_extends _
        | exact ⟨List.prefix_refl _, List.prefix_refl _⟩)

-- out_extends: no step removes output; each step's stdout and stderr
-- extend the ones before it

theorem out_extends {c c' : Config} (h : Step c (.cont c')) :
    c.io.out <+: c'.io.out ∧ c.io.err <+: c'.io.err := by
  cases h
  case ioDecl hcall => exact ioCall_extends hcall
  case ioAssign hcall => exact ioCall_extends hcall
  case ioExprstmt hcall => exact ioCall_extends hcall
  all_goals exact ⟨List.prefix_refl _, List.prefix_refl _⟩

-- ── axiom guards ──────────────────────────────────────────────────────────────

/-- info: 'funcs_unchanged' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in #print axioms funcs_unchanged

/-- info: 'statics_unchanged' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in #print axioms statics_unchanged

/-- info: 'fns_unchanged' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in #print axioms fns_unchanged

/-- info: 'files_unchanged' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in #print axioms files_unchanged

/-- info: 'out_extends' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in #print axioms out_extends
