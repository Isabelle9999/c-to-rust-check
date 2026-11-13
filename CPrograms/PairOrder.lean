import CSemantics

/-! `bench/corpus/pair_order`, after the pipeline: the core program the
refinement proof runs. A test checks that `fullPipeline` gives exactly this
program and that `initConfig` gives `start`. -/

namespace PairOrder

def ast : CProgram :=
  { file := "prog.c",
    functions := [{ name := "order",
                    ret := CType.scalar { signed := true, rank := Rank.int_ } false,
                    params := [{ name := "p", ty := CType.ptr (CType.struct "pair" 8 4 false) false }],
                    body := [CStmt.codeLoc
                               { file := none, line := 12, col := some 5 }
                               (CStmt.ite
                                 (CExpr.binop
                                   ">"
                                   (CExpr.deref
                                     (CExpr.field
                                       (CExpr.var "p")
                                       "lo"
                                       0
                                       (CType.scalar { signed := true, rank := Rank.int_ } false)))
                                   (CExpr.deref
                                     (CExpr.field
                                       (CExpr.var "p")
                                       "hi"
                                       4
                                       (CType.scalar { signed := true, rank := Rank.int_ } false))))
                                 [CStmt.codeLoc
                                    { file := none, line := 13, col := some 13 }
                                    (CStmt.decl
                                      "t"
                                      (CType.scalar { signed := true, rank := Rank.int_ } false)
                                      (some (CExpr.deref
                                         (CExpr.field
                                           (CExpr.var "p")
                                           "lo"
                                           0
                                           (CType.scalar { signed := true, rank := Rank.int_ } false))))),
                                  CStmt.codeLoc
                                    { file := none, line := 14, col := some 9 }
                                    (CStmt.assign
                                      "="
                                      (CExpr.deref
                                        (CExpr.field
                                          (CExpr.var "p")
                                          "lo"
                                          0
                                          (CType.scalar { signed := true, rank := Rank.int_ } false)))
                                      (CExpr.deref
                                        (CExpr.field
                                          (CExpr.var "p")
                                          "hi"
                                          4
                                          (CType.scalar { signed := true, rank := Rank.int_ } false)))),
                                  CStmt.codeLoc
                                    { file := none, line := 15, col := some 9 }
                                    (CStmt.assign
                                      "="
                                      (CExpr.deref
                                        (CExpr.field
                                          (CExpr.var "p")
                                          "hi"
                                          4
                                          (CType.scalar { signed := true, rank := Rank.int_ } false)))
                                      (CExpr.var "t")),
                                  CStmt.codeLoc
                                    { file := none, line := 16, col := some 9 }
                                    (CStmt.ret (some (CExpr.intlit 1 (LitRadix.dec) "")))]
                                 none),
                             CStmt.codeLoc
                               { file := none, line := 18, col := some 5 }
                               (CStmt.ret (some (CExpr.intlit 0 (LitRadix.dec) "")))],
                    loc := some { file := none, line := 11, col := some 5 } },
                  { name := "pair_order",
                    ret := CType.scalar { signed := true, rank := Rank.int_ } false,
                    params := [{ name := "a", ty := CType.scalar { signed := true, rank := Rank.int_ } false },
                               { name := "b", ty := CType.scalar { signed := true, rank := Rank.int_ } false }],
                    body := [CStmt.block
                               [CStmt.codeLoc
                                  { file := none, line := 22, col := some 17 }
                                  (CStmt.obj "s" (CType.struct "pair" 8 4 false) none),
                                CStmt.codeLoc
                                  { file := none, line := 23, col := some 5 }
                                  (CStmt.assign
                                    "="
                                    (CExpr.deref
                                      (CExpr.field
                                        (CExpr.addrOf (CExpr.var "s"))
                                        "lo"
                                        0
                                        (CType.scalar { signed := true, rank := Rank.int_ } false)))
                                    (CExpr.var "a")),
                                CStmt.codeLoc
                                  { file := none, line := 24, col := some 5 }
                                  (CStmt.assign
                                    "="
                                    (CExpr.deref
                                      (CExpr.field
                                        (CExpr.addrOf (CExpr.var "s"))
                                        "hi"
                                        4
                                        (CType.scalar { signed := true, rank := Rank.int_ } false)))
                                    (CExpr.var "b")),
                                CStmt.codeLoc
                                  { file := none, line := 25, col := some 9 }
                                  (CStmt.decl
                                    "sw"
                                    (CType.scalar { signed := true, rank := Rank.int_ } false)
                                    (some (CExpr.call "order" [CExpr.addrOf (CExpr.var "s")]))),
                                CStmt.codeLoc
                                  { file := none, line := 26, col := some 5 }
                                  (CStmt.ret
                                    (some (CExpr.binop
                                       "+"
                                       (CExpr.binop
                                         "-"
                                         (CExpr.deref
                                           (CExpr.field
                                             (CExpr.addrOf (CExpr.var "s"))
                                             "hi"
                                             4
                                             (CType.scalar { signed := true, rank := Rank.int_ } false)))
                                         (CExpr.deref
                                           (CExpr.field
                                             (CExpr.addrOf (CExpr.var "s"))
                                             "lo"
                                             0
                                             (CType.scalar { signed := true, rank := Rank.int_ } false))))
                                       (CExpr.var "sw"))))]],
                    loc := some { file := none, line := 21, col := some 5 } }],
    enums := [],
    structs := [{ name := "pair",
                  isUnion := false,
                  fields := [("lo", CType.scalar { signed := true, rank := Rank.int_ } false),
                             ("hi", CType.scalar { signed := true, rank := Rank.int_ } false)] }],
    asserts := [] }

def int32 : IntType := { signed := true, rank := Rank.int_ }

def funs : Std.HashMap String CFunc :=
  ast.functions.foldl (fun m f => m.insert f.name f) ∅

def body : List CStmt :=
  ((ast.functions.find? (·.name == "pair_order")).map (·.body)).getD []

-- the program's one struct, as initConfig fills Mem.layouts from it; the
-- step set leaves int32 unfolded, hence the literals
def pairLayouts : Std.HashMap String (List (CType × Nat)) :=
  Std.HashMap.ofList
    [("pair", [(CType.scalar { signed := true, rank := Rank.int_ } false, 0),
               (CType.scalar { signed := true, rank := Rank.int_ } false, 4)])]

def memStart : Mem := { Mem.empty with layouts := pairLayouts }

-- the configuration a call pair_order(a, b) starts in
def start (a b : Int) : Config :=
  { cont := .seq body .stop,
    env := { scalars := ((∅ : Std.HashMap String (Option Value)).insert "a"
      (some (.int int32 a))).insert "b" (some (.int int32 b)) },
    calls := [], funcs := funs, mem := memStart }


set_option maxHeartbeats 1000000
set_option maxRecDepth 8000

-- one step of the run, and the last one
private theorem run_cont {c c' : Config} {n : Nat} {r : RunResult}
    (hs : step? c = some (.cont c')) (hr : run c' n = r) : run c (n + 1) = r := by
  rw [run_mono_of_cont hs]; exact hr

private theorem run_done {c : Config} {n : Nat} {v : Option Value}
    (hs : step? c = some (.halt (.done v))) : run c (n + 1) = .done v := by
  simp [run, hs]

-- the one block pair_order's s lives in, with bytes bs, as allocated and
-- after each store, and ex exposed; the step set leaves int32 unfolded,
-- hence the literal. its effective type is s's own, as allocObjs records it
-- (6.5p6)
private def blk (bs : Array Memval) (ex : List BlockId := []) : Mem :=
  { blocks := #[{ base := 4294971392, size := 8, live := true, readOnly := false, bytes := bs }],
    next := 4294971401, exposed := ex, layouts := pairLayouts,
    effTys := (∅ : Std.HashMap BlockId (List (Nat × CType))).insert 0
      [(0, CType.struct "pair" 8 4 false)] }

-- the same block as allocated, before its effective type is recorded
private def blk0 (bs : Array Memval) : Mem := { blk bs with effTys := ∅ }

-- exposure changes what is exposed only, so the step set never computes it
private theorem expose_blk (bs : Array Memval) (ex xs : List BlockId) :
    expose (blk bs ex) xs = blk bs (xs.foldl (fun ex b => if ex.contains b then ex else b :: ex) ex) := rfl

private def undef8 : Array Memval := Array.replicate 8 .undef

private theorem alloc_blk : alloc memStart 8 4 = some (blk0 undef8, 0) := by
  simp [alloc, Mem.empty, memStart, blk, blk0, undef8]

-- no block of this memory came from an allocation, so a store's type is
-- checked as a declared object's, and the store records no effective type
-- (6.5p6)
private theorem storeEffTyOk_blk (det : Bool) (bs : Array Memval) (ex : List BlockId)
    (ty : CType) (p : Ptr) :
    storeEffTyOk det (blk bs ex) ty p = effTypeOk det (blk bs ex) ty p := by
  cases hp : p.prov <;> simp [storeEffTyOk, blk, hp]

private theorem recordEffTy_blk (bs : Array Memval) (ex : List BlockId) (ty : CType) (p : Ptr) :
    recordEffTy (blk bs ex) ty p = blk bs ex := by
  unfold recordEffTy
  cases p.prov with
  | none   => rfl
  | some b => simp [blk]

-- allocObjs records the block's effective type right after it allocates
private theorem setEffTy_blk (bs : Array Memval) :
    setEffTy (blk0 bs) 0 0 (.struct "pair" 8 4 false) = blk bs := by
  simp [setEffTy, blk, blk0]

private theorem wf_blk (bs : Array Memval) (ex : List BlockId) (h : bs.size = 8) : (blk bs ex).wf := by
  refine ⟨by simp [blk], ?_, ?_, ?_, ?_⟩ <;> intro i hi <;> simp [blk] at hi <;> subst hi <;>
    simp [blk, h]

private theorem objPtr_blk (bs : Array Memval) (ex : List BlockId) : objPtr (blk bs ex) 0 = ⟨4294971392, some 0⟩ := by
  simp [objPtr, blk]

-- &s->f reads the whole struct first (C11 6.5.2.3p3, D8)
private theorem loadBytes_blk (bs : Array Memval) (ex : List BlockId) :
    loadBytes (blk bs ex) ⟨4294971392, some 0⟩ 8 = .ok (getBytes bs 0 8) := by
  simp [loadBytes, blk, inRange]

private theorem store_lo (bs : Array Memval) (ex : List BlockId) (v : Int) :
    store (blk bs ex) ⟨4294971392, some 0⟩ (.int ⟨true, .int_⟩ v)
      = .ok (blk (setBytes bs 0 (encode (.int ⟨true, .int_⟩ v))) ex) := by
  simp [store, blk, chunkOf, Chunk.size, rankWidth, x86_64, inRange]

private theorem store_hi (bs : Array Memval) (ex : List BlockId) (v : Int) :
    store (blk bs ex) ⟨4294971396, some 0⟩ (.int ⟨true, .int_⟩ v)
      = .ok (blk (setBytes bs 4 (encode (.int ⟨true, .int_⟩ v))) ex) := by
  -- the offset, else the kernel unfolds the subtraction
  have h : (4294971396 : Nat) - 4294971392 = 4 := by decide
  simp [store, blk, chunkOf, Chunk.size, rankWidth, x86_64, inRange, h]

private theorem load_lo (bs : Array Memval) (ex : List BlockId) (hs : bs.size = 8) (v : Int)
    (hv : (Scalar.int ⟨true, .int_⟩ v).wf) :
    load (blk (setBytes bs 0 (encode (.int ⟨true, .int_⟩ v))) ex) (.int ⟨true, .int_⟩)
        ⟨4294971392, some 0⟩ = .ok (.int ⟨true, .int_⟩ v) :=
  load_store_same (blk bs ex) _ ⟨4294971392, some 0⟩ (.int ⟨true, .int_⟩ v) (wf_blk bs ex hs) hv
    (store_lo bs ex v)

private theorem load_hi (bs : Array Memval) (ex : List BlockId) (hs : bs.size = 8) (v : Int)
    (hv : (Scalar.int ⟨true, .int_⟩ v).wf) :
    load (blk (setBytes bs 4 (encode (.int ⟨true, .int_⟩ v))) ex) (.int ⟨true, .int_⟩)
        ⟨4294971396, some 0⟩ = .ok (.int ⟨true, .int_⟩ v) :=
  load_store_same (blk bs ex) _ ⟨4294971396, some 0⟩ (.int ⟨true, .int_⟩ v) (wf_blk bs ex hs) hv
    (store_hi bs ex v)

-- a store to hi leaves lo as it was
private theorem load_lo_of_hi (bs : Array Memval) (ex : List BlockId) (v : Int) :
    load (blk (setBytes bs 4 (encode (.int ⟨true, .int_⟩ v))) ex) (.int ⟨true, .int_⟩)
        ⟨4294971392, some 0⟩ = load (blk bs ex) (.int ⟨true, .int_⟩) ⟨4294971392, some 0⟩ :=
  load_store_other (blk bs ex) _ ⟨4294971396, some 0⟩ ⟨4294971392, some 0⟩ (.int ⟨true, .int_⟩ v)
    (.int ⟨true, .int_⟩) (store_hi bs ex v) (by simp [chunkOf, Chunk.size, rankWidth, x86_64])

-- an int in range is its own wrapped value
private theorem inRange32 (v : Int) (hlo : -2147483648 ≤ v) (hhi : v ≤ 2147483647) :
    mkVal ⟨true, .int_⟩ v = .int ⟨true, .int_⟩ v := by
  refine mkVal_id_of_inRange ⟨true, .int_⟩ v ?_ ?_ <;>
    simp [IntType.minVal, IntType.maxVal, IntType.modulus, IntType.width, rankWidth,
          x86_64] <;> omega

-- one step? of the run, evaluated on a concrete configuration
syntax "csimp" : tactic
macro_rules
  | `(tactic| csimp) => `(tactic| simp [start, body, ast, funs, step?, blockObjs, stmtObjs, unLoc,
      allocObjs, maxObj, typeSize, typeAlign, chunkOfType, Chunk.size, IntType.minVal,
      IntType.maxVal, IntType.modulus, IntType.width, initObj, topConst, storeAt, storeVal,
      evalExpr, evalDet, evalCond, evalCallArgs, noncall, arrayAt, loadVal, isZero, scopes,
      seen, expose_blk, effTypeOk, setEffTy_blk, storeEffTyOk_blk, recordEffTy_blk,
      freeAll, conv, promote, intTy, applyBinop, applyBinopSame, checked, usualArithType, ptrTy?,
      notDead, int32, Std.HashMap.getElem_insert, alloc_blk, objPtr_blk, loadBytes_blk,
      store_lo, store_hi, load_lo, load_hi, load_lo_of_hi, setBytes_size, undef8, pure,
      Except.pure, bind, Except.bind, Except.mapError, Value.toIntVal, *] <;> rfl)

syntax "cstep" : tactic
macro_rules
  | `(tactic| cstep) => `(tactic| refine run_cont (by csimp) ?_)

set_option linter.unusedSimpArgs false in
/-- the C side of the refinement proof: `pair_order(a, b)` runs to
`max - min + sw` on every input C defines it on. `hdef` is that definedness
condition (6.5p5); off it this semantics still wraps (docs/semantics.md), and
the theorem says nothing. Fuel 21: the swapping run takes 20 steps and then
halts; `bench/perf-baseline.txt` records 15 for its first baseline input,
which does not swap. -/
theorem pair_order_c (a b : Int)
    (ha : -2147483648 ≤ a ∧ a ≤ 2147483647) (hb : -2147483648 ≤ b ∧ b ≤ 2147483647)
    (hdef : max a b - min a b + (if b < a then 1 else 0) ≤ 2147483647) :
    run (start a b) 21 =
      .done (some (.int int32 (max a b - min a b + (if b < a then 1 else 0)))) := by
  obtain ⟨ha1, ha2⟩ := ha
  obtain ⟨hb1, hb2⟩ := hb
  -- what the step set needs about a and b: in range, so stored, loaded and
  -- converted unchanged
  have wa : (Scalar.int ⟨true, .int_⟩ a).wf := by
    simp [Scalar.wf, IntType.minVal, IntType.maxVal, IntType.modulus, IntType.width,
          rankWidth, x86_64]
    omega
  have wb : (Scalar.int ⟨true, .int_⟩ b).wf := by
    simp [Scalar.wf, IntType.minVal, IntType.maxVal, IntType.modulus, IntType.width,
          rankWidth, x86_64]
    omega
  have ma : mkVal ⟨true, .int_⟩ a = .int ⟨true, .int_⟩ a := inRange32 a ha1 ha2
  have mb : mkVal ⟨true, .int_⟩ b = .int ⟨true, .int_⟩ b := inRange32 b hb1 hb2
  have m0 : mkVal ⟨true, .int_⟩ 0 = .int ⟨true, .int_⟩ 0 := inRange32 0 (by omega) (by omega)
  have m1 : mkVal ⟨true, .int_⟩ 1 = .int ⟨true, .int_⟩ 1 := inRange32 1 (by omega) (by omega)
  have rw32 : rankWidth x86_64 Rank.int_ = 32 := rfl
  have beq32 : ((⟨true, .int_⟩ : IntType) == ⟨true, .int_⟩) = true := rfl
  have htl : "".toLower = "" := by simp [String.toLower, String.map, String.mapAux]
  have lit0 : literalType x86_64 .dec "" 0 = some ⟨true, .int_⟩ := by
    simp [literalType, IntType.minVal, IntType.maxVal, IntType.modulus, IntType.width,
          rankWidth, x86_64, htl]
  have lit1 : literalType x86_64 .dec "" 1 = some ⟨true, .int_⟩ := by
    simp [literalType, IntType.minVal, IntType.maxVal, IntType.modulus, IntType.width,
          rankWidth, x86_64, htl]
  by_cases hlt : b < a
  -- order swaps: lo = b, hi = a, sw = 1
  · have hmax : max a b = a := by omega
    have hmin : min a b = b := by omega
    have hif : (if b < a then (1 : Int) else 0) = 1 := by simp [hlt]
    rw [hmax, hmin, hif] at hdef ⊢
    have md : mkVal ⟨true, .int_⟩ (a - b) = .int ⟨true, .int_⟩ (a - b) :=
      inRange32 _ (by omega) (by omega)
    have ms : mkVal ⟨true, .int_⟩ (a - b + 1) = .int ⟨true, .int_⟩ (a - b + 1) :=
      inRange32 _ (by omega) (by omega)
    iterate 20 cstep
    refine run_done ?_
    csimp
  -- order leaves s alone: sw = 0
  · have hmax : max a b = b := by omega
    have hmin : min a b = a := by omega
    have hif : (if b < a then (1 : Int) else 0) = 0 := by simp [hlt]
    rw [hmax, hmin, hif] at hdef ⊢
    have md : mkVal ⟨true, .int_⟩ (b - a) = .int ⟨true, .int_⟩ (b - a) :=
      inRange32 _ (by omega) (by omega)
    iterate 15 cstep
    refine run_done ?_
    csimp

/-- info: 'PairOrder.pair_order_c' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in #print axioms pair_order_c

end PairOrder
