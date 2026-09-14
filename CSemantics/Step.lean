import CSemantics.Eval

-- noncall: guards call-rhs/exprstmt families (handled later)
private def noncall : CExpr → Bool
  | .call _ _ => false
  | _         => true

-- safe array element write; assumes caller has checked bounds
private def arrSet (arr : Array Value) (idx : Int) (v : Value) : Array Value :=
  arr.set! idx.toNat v

-- step result: next config or terminal outcome
inductive Next where
  | cont (c : Config)
  | halt (o : Outcome)
  deriving Repr, BEq

-- executable step; none = stuck (unreachable for validated core programs)
def step? (c : Config) : Option Next :=
  match c.cont with
  | .stop =>
      if c.calls.isEmpty then some (.halt (.done .none)) else none
  | .seq [] k =>
      some (.cont { c with cont := k })
  | .seq (s :: rest) k =>
      match s with
      | .decl name _ .none =>
          some (.cont { c with
            cont := .seq rest k
            env  := { c.env with scalars := c.env.scalars.insert name .none } })
      | .decl name _ (.some e) =>
          match evalExpr c.env e with
          | .error t => some (.halt (.trapped t))
          | .ok v    =>
              some (.cont { c with
                cont := .seq rest k
                env  := { c.env with scalars := c.env.scalars.insert name (.some v) } })
      | .assign op (.var x) e =>
          -- call rhs handled later
          if op == "=" && noncall e then
            if !c.env.scalars.contains x then
              some (.halt (.trapped (.unboundVar x)))
            else
              match evalExpr c.env e with
              | .error t => some (.halt (.trapped t))
              | .ok v    =>
                  some (.cont { c with
                    cont := .seq rest k
                    env  := { c.env with scalars := c.env.scalars.insert x (.some v) } })
          else none
      | .assign op (.index (.var a) i) e =>
          -- call rhs handled later
          if op == "=" && noncall e then
            match c.env.arrays[a]? with
            | .none     => some (.halt (.trapped (.unboundVar a)))
            | .some arr =>
                match evalExpr c.env i with
                | .error t => some (.halt (.trapped t))
                | .ok iv   =>
                    let idx := toInt iv
                    if idx < 0 ∨ idx.toNat ≥ arr.size then
                      some (.halt (.trapped (.indexOOB a idx arr.size)))
                    else
                      match evalExpr c.env e with
                      | .error t => some (.halt (.trapped t))
                      | .ok v    =>
                          some (.cont { c with
                            cont := .seq rest k
                            env  := { c.env with
                              arrays := c.env.arrays.insert a (arrSet arr idx v) } })
          else none
      | .assign _ _ _ => none  -- non-"=", non-core lhs, or call-assign; later
      | .exprstmt e =>
          -- call exprstmt handled later
          if noncall e then
            match evalExpr c.env e with
            | .error t => some (.halt (.trapped t))
            | .ok _    => some (.cont { c with cont := .seq rest k })
          else none
      | .ite cond thn els =>
          match evalExpr c.env cond with
          | .error t => some (.halt (.trapped t))
          | .ok v    =>
              if isZero v then
                some (.cont { c with cont := .seq (els.getD []) (.seq rest k) })
              else
                some (.cont { c with cont := .seq thn (.seq rest k) })
      | .ret v? =>
          match v? with
          | .none   =>
              if c.calls.isEmpty then some (.halt (.done .none)) else none
          | .some e =>
              match evalExpr c.env e with
              | .error t => some (.halt (.trapped t))
              | .ok v    =>
                  if c.calls.isEmpty then some (.halt (.done (.some v))) else none
      | .whl _ _       => none   -- loop family, later
      | .brk           => none   -- loop family, later
      | .dowhile _ _   => none   -- surface only, not in core
      | .for_ _ _ _ _  => none   -- surface only, not in core
      | .switch _ _    => none   -- surface only, not in core
  | .loop _ _ _ => none          -- loop family, later

-- relational small-step semantics; one constructor per step? leaf
inductive Step : Config → Next → Prop
  | stop {c} :
      c.cont = .stop → c.calls.isEmpty = true →
      Step c (.halt (.done .none))
  | seqEmpty {c k} :
      c.cont = .seq [] k →
      Step c (.cont { c with cont := k })
  | declNone {c name ty rest k} :
      c.cont = .seq (.decl name ty .none :: rest) k →
      Step c (.cont { c with
        cont := .seq rest k
        env  := { c.env with scalars := c.env.scalars.insert name .none } })
  | declTrap {c name ty e rest k t} :
      c.cont = .seq (.decl name ty (.some e) :: rest) k →
      evalExpr c.env e = .error t →
      Step c (.halt (.trapped t))
  | declOk {c name ty e rest k v} :
      c.cont = .seq (.decl name ty (.some e) :: rest) k →
      evalExpr c.env e = .ok v →
      Step c (.cont { c with
        cont := .seq rest k
        env  := { c.env with scalars := c.env.scalars.insert name (.some v) } })
  | assignScalarUnbound {c x e rest k} :
      c.cont = .seq (.assign "=" (.var x) e :: rest) k →
      noncall e = true →
      c.env.scalars.contains x = false →
      Step c (.halt (.trapped (.unboundVar x)))
  | assignScalarTrap {c x e rest k t} :
      c.cont = .seq (.assign "=" (.var x) e :: rest) k →
      noncall e = true →
      c.env.scalars.contains x = true →
      evalExpr c.env e = .error t →
      Step c (.halt (.trapped t))
  | assignScalar {c x e rest k v} :
      c.cont = .seq (.assign "=" (.var x) e :: rest) k →
      noncall e = true →
      c.env.scalars.contains x = true →
      evalExpr c.env e = .ok v →
      Step c (.cont { c with
        cont := .seq rest k
        env  := { c.env with scalars := c.env.scalars.insert x (.some v) } })
  | assignArrUnbound {c a i e rest k} :
      c.cont = .seq (.assign "=" (.index (.var a) i) e :: rest) k →
      noncall e = true →
      c.env.arrays[a]? = .none →
      Step c (.halt (.trapped (.unboundVar a)))
  | assignArrIdxTrap {c a arr i e rest k t} :
      c.cont = .seq (.assign "=" (.index (.var a) i) e :: rest) k →
      noncall e = true →
      c.env.arrays[a]? = .some arr →
      evalExpr c.env i = .error t →
      Step c (.halt (.trapped t))
  | assignArrOOB {c a arr i e rest k iv} :
      c.cont = .seq (.assign "=" (.index (.var a) i) e :: rest) k →
      noncall e = true →
      c.env.arrays[a]? = .some arr →
      evalExpr c.env i = .ok iv →
      (toInt iv < 0 ∨ (toInt iv).toNat ≥ arr.size) →
      Step c (.halt (.trapped (.indexOOB a (toInt iv) arr.size)))
  | assignArrValTrap {c a arr i e rest k iv t} :
      c.cont = .seq (.assign "=" (.index (.var a) i) e :: rest) k →
      noncall e = true →
      c.env.arrays[a]? = .some arr →
      evalExpr c.env i = .ok iv →
      ¬(toInt iv < 0 ∨ (toInt iv).toNat ≥ arr.size) →
      evalExpr c.env e = .error t →
      Step c (.halt (.trapped t))
  | assignArr {c a arr i e rest k iv v} :
      c.cont = .seq (.assign "=" (.index (.var a) i) e :: rest) k →
      noncall e = true →
      c.env.arrays[a]? = .some arr →
      evalExpr c.env i = .ok iv →
      ¬(toInt iv < 0 ∨ (toInt iv).toNat ≥ arr.size) →
      evalExpr c.env e = .ok v →
      Step c (.cont { c with
        cont := .seq rest k
        env  := { c.env with
          arrays := c.env.arrays.insert a (arrSet arr (toInt iv) v) } })
  | exprstmtTrap {c e rest k t} :
      c.cont = .seq (.exprstmt e :: rest) k →
      noncall e = true →
      evalExpr c.env e = .error t →
      Step c (.halt (.trapped t))
  | exprstmtOk {c e rest k v} :
      c.cont = .seq (.exprstmt e :: rest) k →
      noncall e = true →
      evalExpr c.env e = .ok v →
      Step c (.cont { c with cont := .seq rest k })
  | iteTrap {c cond thn els rest k t} :
      c.cont = .seq (.ite cond thn els :: rest) k →
      evalExpr c.env cond = .error t →
      Step c (.halt (.trapped t))
  | iteFalse {c cond thn els rest k v} :
      c.cont = .seq (.ite cond thn els :: rest) k →
      evalExpr c.env cond = .ok v →
      isZero v = true →
      Step c (.cont { c with cont := .seq (els.getD []) (.seq rest k) })
  | iteTrue {c cond thn els rest k v} :
      c.cont = .seq (.ite cond thn els :: rest) k →
      evalExpr c.env cond = .ok v →
      isZero v = false →
      Step c (.cont { c with cont := .seq thn (.seq rest k) })
  | retNone {c rest k} :
      c.cont = .seq (.ret .none :: rest) k →
      c.calls.isEmpty = true →
      Step c (.halt (.done .none))
  | retTrap {c e rest k t} :
      c.cont = .seq (.ret (.some e) :: rest) k →
      evalExpr c.env e = .error t →
      Step c (.halt (.trapped t))
  | retOk {c e rest k v} :
      c.cont = .seq (.ret (.some e) :: rest) k →
      evalExpr c.env e = .ok v →
      c.calls.isEmpty = true →
      Step c (.halt (.done (.some v)))

-- soundness: step? gives some n implies Step holds
theorem step?_sound : ∀ c n, step? c = some n → Step c n := by
  intro c n h
  -- we split on c.cont then on the statement
  match hcont : c.cont with
  | .loop _ _ _ =>
      simp [step?, hcont] at h
  | .stop =>
      simp only [step?, hcont] at h
      split at h
      · rename_i hempty
        cases Option.some.inj h
        exact Step.stop hcont hempty
      · simp at h
  | .seq [] k =>
      simp only [step?, hcont] at h
      cases Option.some.inj h
      exact Step.seqEmpty hcont
  | .seq (s :: rest) k =>
      match s with
      | .decl name ty .none =>
          simp only [step?, hcont] at h
          cases Option.some.inj h
          exact Step.declNone hcont
      | .decl name ty (.some e) =>
          simp only [step?, hcont] at h
          split at h
          · rename_i t heval
            cases Option.some.inj h
            exact Step.declTrap hcont heval
          · rename_i v heval
            cases Option.some.inj h
            exact Step.declOk hcont heval
      | .assign op (.var x) e =>
          simp only [step?, hcont] at h
          split at h
          · rename_i hboth
            rw [Bool.and_eq_true] at hboth
            obtain ⟨hop, hnc⟩ := hboth
            have hop' : op = "=" := beq_iff_eq.mp hop
            subst hop'
            cases hx : c.env.scalars.contains x with
            | false =>
              split at h
              · rename_i _hub
                cases Option.some.inj h
                exact Step.assignScalarUnbound hcont hnc hx
              · rename_i hb
                simp [hx] at hb
            | true =>
              split at h
              · rename_i hub
                simp [hx] at hub
              · rename_i _hb
                split at h
                · rename_i t heval
                  cases Option.some.inj h
                  exact Step.assignScalarTrap hcont hnc hx heval
                · rename_i v heval
                  cases Option.some.inj h
                  exact Step.assignScalar hcont hnc hx heval
          · simp at h
      | .assign op (.index (.var a) i) e =>
          simp only [step?, hcont] at h
          split at h
          · rename_i hboth
            rw [Bool.and_eq_true] at hboth
            obtain ⟨hop, hnc⟩ := hboth
            have hop' : op = "=" := beq_iff_eq.mp hop
            subst hop'
            split at h
            · rename_i harr
              cases Option.some.inj h
              exact Step.assignArrUnbound hcont hnc harr
            · rename_i arr harr
              split at h
              · rename_i t heval_i
                cases Option.some.inj h
                exact Step.assignArrIdxTrap hcont hnc harr heval_i
              · rename_i iv heval_i
                split at h
                · rename_i hoob
                  cases Option.some.inj h
                  exact Step.assignArrOOB hcont hnc harr heval_i hoob
                · rename_i hbounds
                  split at h
                  · rename_i t heval_e
                    cases Option.some.inj h
                    exact Step.assignArrValTrap hcont hnc harr heval_i hbounds heval_e
                  · rename_i v heval_e
                    cases Option.some.inj h
                    exact Step.assignArr hcont hnc harr heval_i hbounds heval_e
          · simp at h
      | .assign _ (.intlit _) _ | .assign _ (.binop _ _ _) _ | .assign _ (.unop _ _) _
      | .assign _ (.call _ _) _ | .assign _ (.assign _ _ _) _ | .assign _ (.incdec _ _ _) _
      | .assign _ (.ternary _ _ _) _ | .assign _ (.comma _ _) _
      | .assign _ (.index (.intlit _) _) _ | .assign _ (.index (.binop _ _ _) _) _
      | .assign _ (.index (.unop _ _) _) _ | .assign _ (.index (.index _ _) _) _
      | .assign _ (.index (.call _ _) _) _ | .assign _ (.index (.assign _ _ _) _) _
      | .assign _ (.index (.incdec _ _ _) _) _ | .assign _ (.index (.ternary _ _ _) _) _
      | .assign _ (.index (.comma _ _) _) _ =>
          simp only [step?, hcont] at h; simp at h
      | .exprstmt e =>
          simp only [step?, hcont] at h
          split at h
          · rename_i hnc
            split at h
            · rename_i t heval
              cases Option.some.inj h
              exact Step.exprstmtTrap hcont hnc heval
            · rename_i v heval
              cases Option.some.inj h
              exact Step.exprstmtOk hcont hnc heval
          · simp at h
      | .ite cond thn els =>
          simp only [step?, hcont] at h
          split at h
          · rename_i t heval
            cases Option.some.inj h
            exact Step.iteTrap hcont heval
          · rename_i v heval
            split at h
            · rename_i hzero
              cases Option.some.inj h
              exact Step.iteFalse hcont heval hzero
            · rename_i hnonzero
              cases hiz : isZero v with
              | true => exact absurd hiz hnonzero
              | false =>
                cases Option.some.inj h
                exact Step.iteTrue hcont heval hiz
      | .ret .none =>
          simp only [step?, hcont] at h
          split at h
          · rename_i hempty
            cases Option.some.inj h
            exact Step.retNone hcont hempty
          · simp at h
      | .ret (.some e) =>
          simp only [step?, hcont] at h
          split at h
          · rename_i t heval
            cases Option.some.inj h
            exact Step.retTrap hcont heval
          · rename_i v heval
            split at h
            · rename_i hempty
              cases Option.some.inj h
              exact Step.retOk hcont heval hempty
            · simp at h
      | .whl _ _ | .brk | .dowhile _ _ | .for_ _ _ _ _ | .switch _ _ =>
          simp only [step?, hcont] at h; simp at h

-- completeness: Step implies step? gives the same result
theorem step?_complete : ∀ c n, Step c n → step? c = some n := by
  intro c n h
  cases h with
  | stop hcont hcalls =>
      simp [step?, hcont, hcalls]
  | seqEmpty hcont =>
      simp [step?, hcont]
  | declNone hcont =>
      simp [step?, hcont]
  | declTrap hcont heval =>
      simp [step?, hcont, heval]
  | declOk hcont heval =>
      simp [step?, hcont, heval]
  | assignScalarUnbound hcont hnc hub =>
      simp [step?, hcont, hnc, hub]
  | assignScalarTrap hcont hnc hb heval =>
      simp [step?, hcont, hnc, hb, heval]
  | assignScalar hcont hnc hb heval =>
      simp [step?, hcont, hnc, hb, heval]
  | assignArrUnbound hcont hnc harr =>
      simp [step?, hcont, hnc, harr]
  | assignArrIdxTrap hcont hnc harr heval_i =>
      simp [step?, hcont, hnc, harr, heval_i]
  | assignArrOOB hcont hnc harr heval_i hoob =>
      simp [step?, hcont, hnc, harr, heval_i, if_pos hoob]
  | assignArrValTrap hcont hnc harr heval_i hbounds heval_e =>
      simp [step?, hcont, hnc, harr, heval_i, if_neg hbounds, heval_e]
  | assignArr hcont hnc harr heval_i hbounds heval_e =>
      simp [step?, hcont, hnc, harr, heval_i, if_neg hbounds, heval_e]
  | exprstmtTrap hcont hnc heval =>
      simp [step?, hcont, hnc, heval]
  | exprstmtOk hcont hnc heval =>
      simp [step?, hcont, hnc, heval]
  | iteTrap hcont heval =>
      simp [step?, hcont, heval]
  | iteFalse hcont heval hzero =>
      simp [step?, hcont, heval, hzero]
  | iteTrue hcont heval hnonzero =>
      simp [step?, hcont, heval, hnonzero]
  | retNone hcont hcalls =>
      simp [step?, hcont, hcalls]
  | retTrap hcont heval =>
      simp [step?, hcont, heval]
  | retOk hcont heval hcalls =>
      simp [step?, hcont, heval, hcalls]

theorem step_iff : ∀ c n, step? c = some n ↔ Step c n :=
  fun c n => ⟨step?_sound c n, step?_complete c n⟩

theorem step_det : ∀ c n₁ n₂, Step c n₁ → Step c n₂ → n₁ = n₂ := by
  intro c n₁ n₂ h₁ h₂
  exact Option.some.inj ((step?_complete c n₁ h₁).symm.trans (step?_complete c n₂ h₂))

-- if step? gives a halt, no cont step can exist
theorem halt_no_step : ∀ c o, step? c = some (.halt o) → ∀ c', ¬ Step c (.cont c') := by
  intro c o hhalt c' hcont
  have := step?_complete c (.cont c') hcont
  rw [hhalt] at this
  exact absurd this (by simp)

-- axiom guards: confirm no sorryAx
/-- info: 'step_iff' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in #print axioms step_iff
/-- info: 'step_det' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in #print axioms step_det
