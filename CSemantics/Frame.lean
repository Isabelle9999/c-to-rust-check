import CSemantics.Step

-- ── funcs_unchanged: every step leaves funcs intact ───────────────────────────

theorem funcs_unchanged {c c' : Config} (h : Step c (.cont c')) : c'.funcs = c.funcs := by
  cases h <;> rfl

-- ── axiom guards ──────────────────────────────────────────────────────────────

/-- info: 'funcs_unchanged' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in #print axioms funcs_unchanged
