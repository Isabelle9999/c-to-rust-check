import PairOrderRust
import CPrograms

/-! the first refinement proof: on every input where the C defines a result,
the safe Rust translation (`proofs/rust/src/lib.rs`, modeled by
`PairOrderRust.lean`) returns that result, and the off-by-one translation
beside it does not. The C side is `PairOrder.pair_order_c`, over the core
program the pipeline produces. Record: `docs/adr/0016-first-refinement-proof.md`. -/

open Aeneas Aeneas.Std Result pair_order

-- a total spec names the value the program returns; the library's
-- `WP.spec_exists` drops the `= .ok` half
private theorem ok_of_spec {α} {m : Result α} {p : WP.Post α} (h : WP.spec m p) :
    ∃ v, m = .ok v ∧ p v := by
  cases m <;> simp_all

-- the Rust side, by the library's own specs for I32 subtraction and addition;
-- `hdef` discharges their no-overflow side conditions
private theorem rust_val (a b : Std.I32)
    (hdef : max a.val b.val - min a.val b.val + (if b.val < a.val then 1 else 0) ≤ 2147483647) :
    pair_order.pair_order a b ⦃ r =>
      r.val = max a.val b.val - min a.val b.val + (if b.val < a.val then 1 else 0) ⦄ := by
  unfold pair_order.pair_order pair_order.order
  split <;> rename_i h
  -- order swaps: lo = b, hi = a, sw = 1
  · have hlt : b.val < a.val := by scalar_tac
    have hmax : max a.val b.val = a.val := by omega
    have hmin : min a.val b.val = b.val := by omega
    have hif : (if b.val < a.val then (1 : Int) else 0) = 1 := by simp [hlt]
    rw [hmax, hmin, hif] at hdef ⊢
    simp only [bind_ok]
    step
    step
    scalar_tac
  -- order leaves s alone: sw = 0
  · have hlt : ¬ b.val < a.val := by scalar_tac
    have hmax : max a.val b.val = b.val := by omega
    have hmin : min a.val b.val = a.val := by omega
    have hif : (if b.val < a.val then (1 : Int) else 0) = 0 := by simp [hlt]
    rw [hmax, hmin, hif] at hdef ⊢
    simp only [bind_ok]
    step
    step
    scalar_tac

/-- the refinement: on every input the C defines `pair_order` on, the safe
Rust returns a value and the C run gives that same value. `hdef` is the
definedness condition of `PairOrder.pair_order_c`, written by hand. -/
theorem pair_order_refines (a b : Std.I32)
    (hdef : max a.val b.val - min a.val b.val + (if b.val < a.val then 1 else 0) ≤ 2147483647) :
    ∃ r : Std.I32, pair_order.pair_order a b = .ok r ∧
      run (PairOrder.start a.val b.val) 21 = .done (some (.int PairOrder.int32 r.val)) := by
  obtain ⟨r, hok, hr⟩ := ok_of_spec (rust_val a b hdef)
  refine ⟨r, hok, ?_⟩
  rw [hr]
  exact PairOrder.pair_order_c a.val b.val (by scalar_tac) (by scalar_tac) hdef

/-- info: 'pair_order_refines' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in #print axioms pair_order_refines

-- a = b = 0: C gives 0, the off-by-one Rust gives 1
private theorem off_zero : pair_order.pair_order_off 0#i32 0#i32 ⦃ r => r.val = 1 ⦄ := by
  unfold pair_order.pair_order_off pair_order.order
  simp only [gt_iff_lt, lt_irrefl, ite_false, bind_ok]
  step
  step
  step
  scalar_tac

/-- the wrong translation fails the same statement: one input refutes it. -/
theorem pair_order_off_fails : ¬ ∀ (a b : Std.I32),
    max a.val b.val - min a.val b.val + (if b.val < a.val then 1 else 0) ≤ 2147483647 →
    ∃ r : Std.I32, pair_order.pair_order_off a b = .ok r ∧
      run (PairOrder.start a.val b.val) 21 = .done (some (.int PairOrder.int32 r.val)) := by
  intro hall
  obtain ⟨r, hok, hr⟩ := hall 0#i32 0#i32 (by simp)
  obtain ⟨v, hv, hv1⟩ := ok_of_spec off_zero
  rw [hv, Result.ok.injEq] at hok
  subst hok
  have hz : (0#i32 : Std.I32).val = 0 := by scalar_tac
  rw [hv1, hz, PairOrder.pair_order_c 0 0 (by omega) (by omega) (by simp)] at hr
  simp at hr

/-- info: 'pair_order_off_fails' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in #print axioms pair_order_off_fails
