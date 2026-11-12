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

-- ── axiom guards ──────────────────────────────────────────────────────────────

/-- info: 'funcs_unchanged' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in #print axioms funcs_unchanged

/-- info: 'statics_unchanged' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in #print axioms statics_unchanged

/-- info: 'fns_unchanged' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in #print axioms fns_unchanged
