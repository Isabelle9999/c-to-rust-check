import CSemantics.Eval

-- noncall: guards call-rhs/exprstmt families (handled later)
private def noncall : CExpr → Bool
  | .call _ _ => false
  | _         => true

-- total array write; caller supplies bounds proof
private def arrSet (arr : Array Value) (i : Nat) (h : i < arr.size) (v : Value) : Array Value :=
  arr.set i v h

-- seqCanPop: false for loop frames; seq-empty rule must not fire at loop-retest
private def seqCanPop : Cont → Bool
  | .loop _ _ _ => false
  | _           => true

-- unwindToLoop: skip seq frames to find the nearest enclosing loop's exit continuation
private def unwindToLoop : Cont → Option Cont
  | .stop        => none
  | .loop _ _ k' => some k'
  | .seq _ k     => unwindToLoop k

-- step result: next config or terminal outcome
inductive Next where
  | cont (c : Config)
  | halt (o : Outcome)
  deriving Repr, BEq

-- executable step; none = stuck (unreachable for validated core programs)
def step? (c : Config) : Option Next :=
  match c.cont with
  | .stop =>
      if c.calls.isEmpty then some (.halt (.done .none))
      else none  -- c.calls non-empty; call-return family not yet implemented
  | .loop _ _ _ => none  -- top-level loop frame; unreachable for valid programs
  | .seq [] k =>
      match k with
      | .loop cond body k' =>
          match evalExpr c.env cond with
          | .error t => some (.halt (.trapped t))
          | .ok v    =>
              if isZero v then
                some (.cont { c with cont := k' })
              else
                some (.cont { c with cont := .seq body (.loop cond body k') })
      | .stop =>
          some (.cont { c with cont := k })
      | .seq _ _ =>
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
                    if hOOB : idx < 0 ∨ idx.toNat ≥ arr.size then
                      some (.halt (.trapped (.indexOOB a idx arr.size)))
                    else
                      match evalExpr c.env e with
                      | .error t => some (.halt (.trapped t))
                      | .ok v    =>
                          some (.cont { c with
                            cont := .seq rest k
                            env  := { c.env with
                              arrays := c.env.arrays.insert a
                                (arrSet arr idx.toNat
                                  (Nat.lt_of_not_ge (fun h => hOOB (Or.inr h))) v) } })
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
              if c.calls.isEmpty then some (.halt (.done .none))
              else none  -- call-return family not yet implemented
          | .some e =>
              match evalExpr c.env e with
              | .error t => some (.halt (.trapped t))
              | .ok v    =>
                  if c.calls.isEmpty then some (.halt (.done (.some v)))
                  else none  -- call-return family not yet implemented
      | .whl cond body =>
          match evalExpr c.env cond with
          | .error t => some (.halt (.trapped t))
          | .ok v    =>
              if isZero v then
                some (.cont { c with cont := .seq rest k })
              else
                some (.cont { c with cont := .seq body (.loop cond body (.seq rest k)) })
      | .brk =>
          -- after elaboration, all brk are inside whl bodies (switch breaks stripped)
          -- validate rejects brk outside any loop
          match unwindToLoop k with
          | some k' => some (.cont { c with cont := k' })
          | none    => none
      | .dowhile _ _   => none   -- surface only, not in core
      | .for_ _ _ _ _  => none   -- surface only, not in core
      | .switch _ _    => none   -- surface only, not in core

-- relational small-step semantics; one constructor per step? leaf
inductive Step : Config → Next → Prop
  | stop {c} :
      c.cont = .stop → c.calls.isEmpty = true →
      Step c (.halt (.done .none))
  | seqEmpty {c k} :
      c.cont = .seq [] k →
      seqCanPop k = true →
      Step c (.cont { c with cont := k })
  | loopRetestTrap {c cond body k' t} :
      c.cont = .seq [] (.loop cond body k') →
      evalExpr c.env cond = .error t →
      Step c (.halt (.trapped t))
  | loopRetestExit {c cond body k' v} :
      c.cont = .seq [] (.loop cond body k') →
      evalExpr c.env cond = .ok v →
      isZero v = true →
      Step c (.cont { c with cont := k' })
  | loopRetestLoop {c cond body k' v} :
      c.cont = .seq [] (.loop cond body k') →
      evalExpr c.env cond = .ok v →
      isZero v = false →
      Step c (.cont { c with cont := .seq body (.loop cond body k') })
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
      (hbounds : ¬(toInt iv < 0 ∨ (toInt iv).toNat ≥ arr.size)) →
      evalExpr c.env e = .ok v →
      Step c (.cont { c with
        cont := .seq rest k
        env  := { c.env with
          arrays := c.env.arrays.insert a
            (arrSet arr (toInt iv).toNat
              (Nat.lt_of_not_ge (fun h => hbounds (Or.inr h))) v) } })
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
  | whlEnterTrap {c cond body rest k t} :
      c.cont = .seq (.whl cond body :: rest) k →
      evalExpr c.env cond = .error t →
      Step c (.halt (.trapped t))
  | whlEnterSkip {c cond body rest k v} :
      c.cont = .seq (.whl cond body :: rest) k →
      evalExpr c.env cond = .ok v →
      isZero v = true →
      Step c (.cont { c with cont := .seq rest k })
  | whlEnterLoop {c cond body rest k v} :
      c.cont = .seq (.whl cond body :: rest) k →
      evalExpr c.env cond = .ok v →
      isZero v = false →
      Step c (.cont { c with cont := .seq body (.loop cond body (.seq rest k)) })
  | brkUnwind {c rest k k'} :
      c.cont = .seq (.brk :: rest) k →
      unwindToLoop k = some k' →
      Step c (.cont { c with cont := k' })

-- soundness: step? gives some n implies Step holds
theorem step?_sound : ∀ c n, step? c = some n → Step c n := by
  intro c n h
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
      -- case-split k first so simp can fully evaluate step?
      cases k with
      | stop =>
          simp only [step?, hcont] at h
          cases Option.some.inj h
          exact Step.seqEmpty hcont (by simp [seqCanPop])
      | seq rest k' =>
          simp only [step?, hcont] at h
          cases Option.some.inj h
          exact Step.seqEmpty hcont (by simp [seqCanPop])
      | loop cond body k' =>
          simp only [step?, hcont] at h
          split at h
          · rename_i t heval
            cases Option.some.inj h
            exact Step.loopRetestTrap hcont heval
          · rename_i v heval
            split at h
            · rename_i hzero
              cases Option.some.inj h
              exact Step.loopRetestExit hcont heval hzero
            · rename_i hnonzero
              cases hiz : isZero v with
              | true => exact absurd hiz hnonzero
              | false =>
                cases Option.some.inj h
                exact Step.loopRetestLoop hcont heval hiz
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
      | .whl cond body =>
          simp only [step?, hcont] at h
          split at h
          · rename_i t heval
            cases Option.some.inj h
            exact Step.whlEnterTrap hcont heval
          · rename_i v heval
            split at h
            · rename_i hzero
              cases Option.some.inj h
              exact Step.whlEnterSkip hcont heval hzero
            · rename_i hnonzero
              cases hiz : isZero v with
              | true => exact absurd hiz hnonzero
              | false =>
                cases Option.some.inj h
                exact Step.whlEnterLoop hcont heval hiz
      | .brk =>
          simp only [step?, hcont] at h
          split at h
          · rename_i k' hunwind
            cases Option.some.inj h
            exact Step.brkUnwind hcont hunwind
          · simp at h
      | .dowhile _ _ | .for_ _ _ _ _ | .switch _ _ =>
          simp only [step?, hcont] at h; simp at h

-- completeness: Step implies step? gives the same result
theorem step?_complete : ∀ c n, Step c n → step? c = some n := by
  intro c n h
  cases h with
  | stop hcont hcalls =>
      simp [step?, hcont, hcalls]
  | seqEmpty hcont hpop =>
      rename_i k
      cases k with
      | stop    => simp [step?, hcont]
      | seq _ _ => simp [step?, hcont]
      | loop cond body k' => simp [seqCanPop] at hpop
  | loopRetestTrap hcont heval =>
      simp [step?, hcont, heval]
  | loopRetestExit hcont heval hzero =>
      simp [step?, hcont, heval, hzero]
  | loopRetestLoop hcont heval hnonzero =>
      simp [step?, hcont, heval, hnonzero]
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
      simp [step?, hcont, hnc, harr, heval_i, dif_pos hoob]
  | assignArrValTrap hcont hnc harr heval_i hbounds heval_e =>
      simp [step?, hcont, hnc, harr, heval_i, dif_neg hbounds, heval_e]
  | assignArr hcont hnc harr heval_i hbounds heval_e =>
      simp [step?, hcont, hnc, harr, heval_i, dif_neg hbounds, heval_e]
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
  | whlEnterTrap hcont heval =>
      simp [step?, hcont, heval]
  | whlEnterSkip hcont heval hzero =>
      simp [step?, hcont, heval, hzero]
  | whlEnterLoop hcont heval hnonzero =>
      simp [step?, hcont, heval, hnonzero]
  | brkUnwind hcont hunwind =>
      simp [step?, hcont, hunwind]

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

-- structural witness: k reaches .loop cond body k' through zero or more seq frames
private inductive EnclosedBy : Cont → CExpr → List CStmt → Cont → Prop where
  | base (cond body k') : EnclosedBy (.loop cond body k') cond body k'
  | seq  {rest k cond body k'} :
      EnclosedBy k cond body k' → EnclosedBy (.seq rest k) cond body k'

-- brk correctness: unwindToLoop k = some k' means k encloses a loop with exit k'
theorem unwindToLoop_spec {k k' : Cont} :
    unwindToLoop k = some k' → ∃ cond body, EnclosedBy k cond body k' := by
  induction k with
  | stop =>
      simp [unwindToLoop]
  | loop cond body k'' _ =>
      simp only [unwindToLoop]
      intro h
      refine ⟨cond, body, ?_⟩
      have heq := Option.some.inj h
      rw [← heq]
      exact EnclosedBy.base cond body k''
  | seq rest k ih =>
      simp only [unwindToLoop]
      intro h
      obtain ⟨cond, body, henc⟩ := ih h
      exact ⟨cond, body, EnclosedBy.seq henc⟩

-- axiom guards: confirm no sorryAx
/-- info: 'step?_sound' depends on axioms: [propext, Quot.sound] -/
#guard_msgs in #print axioms step?_sound
/-- info: 'step?_complete' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in #print axioms step?_complete
/-- info: 'step_iff' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in #print axioms step_iff
/-- info: 'step_det' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in #print axioms step_det
/-- info: 'halt_no_step' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in #print axioms halt_no_step
/-- info: 'unwindToLoop_spec' depends on axioms: [propext] -/
#guard_msgs in #print axioms unwindToLoop_spec
