import CSemantics.Step
import CSemantics.Validate
import CSemantics.Elab

-- six-outcome result; outOfFuel, outOfMemory and stuck are distinct from
-- semantic outcomes; exited: a call to exit (7.22.4.4), its status as given
inductive RunResult where
  | done        (v : Option Value)
  | exited      (status : Int)
  | trapped     (t : Trap) (loc : Option Loc)
  | outOfFuel   (loc : Option Loc)
  | outOfMemory (loc : Option Loc)
  | stuck       (c : Config)
  deriving Repr, BEq

-- in the library's own functions, the program's call of the outermost of
-- them: where any outcome there is reported
private def libLoc (c : Config) : Option (Option Loc) :=
  (c.calls.takeWhile (fun fr => (c.funcs[fr.callee]?.map (·.lib)).getD false)).getLast?.map
    (·.callerLoc)

-- an outcome's location other than a trap's: libLoc's, else curLoc
private def outLoc (c : Config) : Option Loc := (libLoc c).getD c.curLoc

-- pick the right location for a trap about to be raised from config c
private def trapLoc (c : Config) (t : Trap) : Option Loc :=
  match libLoc c, t with
  | some l, _ => l
  | none, .noReturnValue _ => c.calls.head?.bind (·.callerLoc)
  | none, _ =>
    match c.cont with
    | .seq [] (.loop _ _ _ loc) => loc
    | _                         => c.curLoc

-- a trap in the library's own functions: a read past an argument's array
-- the argument's (argTrap, 7.1.4p1); a null one stays the read's,
-- __lib_nonnull's to report
private def libTrap (c : Config) (t : Trap) : Trap :=
  if (libLoc c).isSome && t matches .oobDeref then argTrap c.env.detect t else t

-- fuel-bounded runner; structural recursion on Nat, total
def run (c : Config) : Nat → RunResult
  | 0     => .outOfFuel (outLoc c)
  | n + 1 => match step? c with
             | none                      => .stuck c
             | some (.halt (.done v))    => .done v
             | some (.halt (.trapped t)) => .trapped (libTrap c t) (trapLoc c t)
             | some (.halt .outOfMemory) => .outOfMemory (outLoc c)
             | some (.halt (.exit s))    => .exited s
             | some (.cont c')           => run c' n

theorem run_zero (c : Config) : run c 0 = .outOfFuel (outLoc c) := rfl

theorem run_mono_of_cont {c c' : Config} {n : Nat}
    (hs : step? c = some (.cont c')) : run c (n + 1) = run c' n := by
  simp [run, hs]

private def isTerminal : RunResult → Bool
  | .done _ | .exited _ | .trapped _ _ | .outOfMemory _ => true
  | _                                       => false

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
          have hrk : run c (k + 1) = .trapped (libTrap c t) (trapLoc c t) := by simp [run, hs]
          rw [hrk] at h; rw [hrk]
          cases m with
          | zero  => omega
          | succ j => simp [run, hs]
        | outOfMemory =>
          have hrk : run c (k + 1) = .outOfMemory (outLoc c) := by simp [run, hs]
          rw [hrk] at h; rw [hrk]
          cases m with
          | zero  => omega
          | succ j => simp [run, hs]
        | exit s =>
          have hrk : run c (k + 1) = .exited s := by simp [run, hs]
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
        | outOfMemory => simp [run, hs] at h
        | exit s => simp [run, hs] at h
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

-- C11 6.5.2.2p10: a call's body has no order with the evaluations around
-- it in its expression, so a result can depend on the order the run takes
-- (left to right). An observer over step?, which it leaves as it is:
-- each active call's footprint, the bits its statements read and write,
-- its own calls' included; at a check (CExpr.unseq), a call entry's
-- footprint against the other side's accesses and calls

-- bits touched: (write, first bit, size in bits), as accLoc gives them
abbrev Foot := Std.HashSet (Bool × Nat × Nat)

-- the blocks an allocation returned (C11 7.22.3) that are still live, each
-- with the location of the call that made it and its size, in block order
def leaksOf (m : Mem) : List (Option Loc × Nat) :=
  (List.range m.blocks.size).filterMap fun b =>
    match m.heaps[b]?, m.blocks[b]? with
    | some loc, some blk => if blk.live then some (loc, blk.size) else none
    | _, _               => none

-- per active frame, innermost first: its footprint so far and its finished
-- calls' footprints by result variable; the notes, each a check's location
-- and the calls whose order matters there; and the blocks the run left
-- allocated, in detection mode; and the run's trace; and where the program's
-- unsigned arithmetic wrapped (6.2.5p9), in detection mode, each location
-- once, in the order first met
structure Obs where
  frames : List (Foot × Std.HashMap String Foot) := [(∅, ∅)]
  notes  : List (Option Loc × List String) := []
  leaks  : List (Option Loc × Nat) := []
  io     : IOState := {}
  wraps  : List (Option Loc) := []

mutual

-- the lvalues evaluating e reads (6.3.2.1p2), its address computations'
-- included; not a check's (unseq, quiet)
def readsE (mem : Mem) (env : Env) : CExpr → List CExpr
  | .deref p =>
      -- an array-typed object is not read; it becomes a pointer
      (match evalExpr mem env p with | .ok (.ptr (.array _ _) _) => [] | _ => [.deref p]) ++
        readsE mem env p
  | .index b i =>
      -- an array-typed element is not read; it becomes a pointer
      (match evalArr mem env (.index b i) with | .ok _ => [] | .error _ => [.index b i]) ++
        addrReads mem env b ++ readsE mem env i
  | .addrOf e => addrReads mem env e
  | .binop op l r =>
      -- && and || evaluate r only when l does not decide
      let skip := (op == "&&" || op == "||") &&
        match evalExpr mem env l with
        | .ok v => (op == "&&") == isZero v
        | .error _ => true
      readsE mem env l ++ (if skip then [] else readsE mem env r)
  | .unop _ e => readsE mem env e
  | .cast _ e => readsE mem env e
  | .field p _ _ _ => readsE mem env p
  | .bitfield p f off sh w ty => .bitfield p f off sh w ty :: readsE mem env p
  | .call _ args | .callNp _ args => args.attach.flatMap fun ⟨a, _⟩ => readsE mem env a
  | .callPtr fe args => readsE mem env fe ++ args.attach.flatMap fun ⟨a, _⟩ => readsE mem env a
  | .agg _ items => items.attach.flatMap fun ⟨(_, _, _, _, e), _⟩ => readsE mem env e
  | _ => []
termination_by e => sizeOf e
decreasing_by all_goals first
  | decreasing_tactic
  | (have := List.sizeOf_lt_of_mem ‹_ ∈ _›; simp_wf; omega)
  | (have := List.sizeOf_lt_of_mem ‹_ ∈ _›; simp only [Prod.mk.sizeOf_spec] at *; simp_wf; omega)

-- the lvalues computing lv's address reads
def addrReads (mem : Mem) (env : Env) : CExpr → List CExpr
  | .deref p | .bitfield p _ _ _ _ _ => readsE mem env p
  | .index b i => addrReads mem env b ++ readsE mem env i
  | _ => []
termination_by e => sizeOf e

end

-- evaluating e wraps: some +, - or * whose converted operands have an
-- unsigned type, or a unary - of one, has a mathematical result outside it
-- (C11 6.2.5p9). not a pointer's arithmetic, a shift, a conversion or a
-- cast, nor with an operand that is indeterminate or traps; not in a check
-- (unseq, quiet), whose copies the program evaluates itself
def wrapsE (mem : Mem) (env : Env) : CExpr → Bool
  | .binop op l r =>
      -- && and || evaluate r only when l does not decide
      let skip := (op == "&&" || op == "||") &&
        match evalExpr mem env l with
        | .ok v => (op == "&&") == isZero v
        | .error _ => true
      wrapsE mem env l || (!skip && wrapsE mem env r) ||
        (op == "+" || op == "-" || op == "*") &&
          match evalExpr mem env l, evalExpr mem env r with
          | .ok lv, .ok rv => match conv lv rv with
            | (.int ty a, .int _ b) =>
                let v := if op == "+" then a + b else if op == "-" then a - b else a * b
                !ty.signed && (v < 0 || v > ty.maxVal x86_64)
            | _ => false
          | _, _ => false
  | .unop op e =>
      wrapsE mem env e || op == "-" &&
        match (evalExpr mem env e).map promote with
        | .ok (.int ty a) => !ty.signed && a != 0
        | _ => false
  | .index b i => wrapsE mem env b || wrapsE mem env i
  | .deref e | .addrOf e | .cast _ e | .field e _ _ _ | .bitfield e _ _ _ _ _ => wrapsE mem env e
  | .call _ args | .callNp _ args => args.attach.any fun ⟨a, _⟩ => wrapsE mem env a
  | .callPtr fe args => wrapsE mem env fe || args.attach.any fun ⟨a, _⟩ => wrapsE mem env a
  | .agg _ items => items.attach.any fun ⟨(_, _, _, _, e), _⟩ => wrapsE mem env e
  | _ => false
termination_by e => sizeOf e
decreasing_by all_goals first
  | decreasing_tactic
  | (have := List.sizeOf_lt_of_mem ‹_ ∈ _›; simp_wf; omega)
  | (have := List.sizeOf_lt_of_mem ‹_ ∈ _›; simp only [Prod.mk.sizeOf_spec] at *; simp_wf; omega)

-- the bits an I/O call e touches as c's next step makes it (ioCall): its
-- stream, a byte below every block (Mem.empty) at 1 for stdin, whose
-- position all reads share, 2 for stdout, 3 for stderr; the bytes fgets
-- stores (7.21.7.2p2), fread from stdin (7.21.8.1p2), and sprintf and
-- snprintf (7.21.6.5p2, 7.21.6.6p2);
-- the string puts and fputs read, and each %s string printf's family
-- reads (printfOut); each object scanf's family stores, errno when
-- the call sets it, and the string
-- sscanf reads (scanIn); the bytes strtod, strtof and atof read
-- (strtodIn), the end stored and errno when out of range; errno on a
-- domain error of sqrt or fmod (mathVal); the bytes 7.24's copying functions read and
-- store, by strAt and strUpTo as heapCall reads them, and strcat's and
-- strncat's destination string. none for exit, nor a call that traps
def ioFoot (c : Config) : CExpr → List (Bool × Nat × Nat)
  | .call f args =>
      let m := seen c.mem c.env args
      let on (n : Nat) : List (Bool × Nat × Nat) := [(true, 8 * (n + 1), 8)]
      -- the string and its null
      let rd (p : Ptr) : List (Bool × Nat × Nat) :=
        match strAt false m p (bytesLeft m p) with
        | .ok bs => [(false, 8 * p.addr, 8 * (bs.length + 1))]
        | .error _ => []
      -- the %s strings' bytes, and the output's length
      -- errno, which a length past INT_MAX (printfRes), a value out of
      -- range (strtodCall), a scan (scanCall) or a domain error (mathVal) sets
      let en : List (Bool × Nat × Nat) := match c.statics["errno"]? with
        | some (_, b) => [(true, 8 * (objPtr m b).addr, 32)]
        | none => []
      let pf (fv : Value) (as : List Value) : Option (List (Bool × Nat × Nat) × Nat) :=
        (printfOut false m fv as).toOption.map fun (bs, rs) =>
          (rs.map (fun (a, n) => (false, 8 * a, 8 * n)) ++
            (if bs.length > 2147483647 then en else []), bs.length)
      -- n bytes stored at q
      let st (q : Ptr) (n : Nat) : List (Bool × Nat × Nat) := [(true, 8 * q.addr, 8 * n)]
      -- each object a scan of inp stores, and errno when it sets it
      let sc (fv : Value) (inp : List UInt8) (as : List Value) : List (Bool × Nat × Nat) :=
        match scanIn false m fv inp with
        | .ok (_, ss, _, e) => (if e.isSome then en else []) ++ (ss.zip as).flatMap fun
            | (.int _ _ _ _, .ptr t q) => st q (typeSize t)
            | (.flt _ _ _, .ptr t q) => st q (typeSize t)
            | (.chars bs, .ptr _ q) => st q bs.length
            | _ => []
        | .error _ => []
      -- strtod's bytes, its end and errno
      let sd (dbl : Bool) (p q : Ptr) : List (Bool × Nat × Nat) :=
        match strtodIn false m dbl p with
        | .ok (n, _, _, r) => (false, 8 * p.addr, 8 * n) :: (if r then en else []) ++
            (if q.addr == 0 then [] else st q 8)
        | .error _ => []
      let inp := c.io.stdin
      -- n bytes read at p
      let ld (p : Ptr) (n : Nat) : List (Bool × Nat × Nat) := if n == 0 then [] else [(false, 8 * p.addr, 8 * n)]
      let str (p : Ptr) : Option (List UInt8) := (strAt false m p (bytesLeft m p)).toOption
      let upTo (p : Ptr) (n : Nat) : Option (List UInt8) := (strUpTo false m p (bytesLeft m p) n).toOption
      match heapFn? f, args.mapM (evalDet m c.env) with
      | some .memcpy, .ok [.ptr _ d, .ptr _ s, nv] | some .memmove, .ok [.ptr _ d, .ptr _ s, nv] =>
          let n := (toInt nv).toNat
          if n == 0 then [] else ld s n ++ st d n
      | some .memset, .ok [.ptr _ d, _, nv] =>
          let n := (toInt nv).toNat
          if n == 0 then [] else st d n
      | some .strcpy, .ok [.ptr _ d, .ptr _ s] =>
          ((str s).map fun bs => ld s (bs.length + 1) ++ st d (bs.length + 1)).getD []
      | some .strncpy, .ok [.ptr _ d, .ptr _ s, nv] =>
          let n := (toInt nv).toNat
          if n == 0 then [] else ((upTo s n).map fun bs => ld s (upToLen bs n) ++ st d n).getD []
      | some .strcat, .ok [.ptr _ d, .ptr _ s] =>
          match str d, str s with
          | some ds, some ss => ld d (ds.length + 1) ++ ld s (ss.length + 1) ++
              st ⟨d.addr + ds.length, d.prov⟩ (ss.length + 1)
          | _, _ => []
      | some .strncat, .ok [.ptr _ d, .ptr _ s, nv] =>
          let n := (toInt nv).toNat
          match str d, upTo s n with
          | some ds, some ss => ld d (ds.length + 1) ++ ld s (upToLen ss n) ++
              st ⟨d.addr + ds.length, d.prov⟩ (ss.length + 1)
          | _, _ => []
      | _, _ =>
      match ioFn? f, args.mapM (evalDet m c.env) with
      | some .puts, .ok [.ptr _ p] => on 1 ++ rd p
      | some .putchar, .ok _ | some .puts, .ok _ => on 1
      | some .getchar, .ok _ => on 0
      | some .printf, .ok (fv :: as) => on 1 ++ ((pf fv as).map (·.1)).getD []
      | some .fprintf, .ok (fs :: fv :: as) =>
          match streamOf m c.files fs with
          | .ok k => on k ++ (if k == 0 then [] else ((pf fv as).map (·.1)).getD [])
          | .error _ => []
      | some .sprintf, .ok (.ptr _ q :: fv :: as) =>
          ((pf fv as).map fun (rs, n) => rs ++ st q (n + 1)).getD []
      | some .snprintf, .ok (.ptr _ q :: nv :: fv :: as) =>
          let k := toInt nv
          ((pf fv as).map fun (rs, n) =>
            rs ++ (if k > 0 then st q (min n (k - 1).toNat + 1) else [])).getD []
      | some .scanf, .ok (fv :: as) => on 0 ++ sc fv inp as
      | some .fscanf, .ok (fs :: fv :: as) =>
          match streamOf m c.files fs with
          | .ok k => on k ++ (if k == 0 then sc fv inp as else [])
          | .error _ => []
      | some .sscanf, .ok (.ptr _ p :: fv :: as) =>
          match strAt false m p (bytesLeft m p) with
          | .ok bs => (false, 8 * p.addr, 8 * (bs.length + 1)) :: sc fv bs as
          | .error _ => []
      | some .strtod, .ok [.ptr _ p, .ptr _ q] => sd true p q
      | some .strtof, .ok [.ptr _ p, .ptr _ q] => sd false p q
      | some .atof, .ok [.ptr _ p] => sd true p ⟨0, none⟩
      | some .printf, _ | some .fprintf, _ | some .sprintf, _ | some .snprintf, _
      | some .scanf, _ | some .fscanf, _ | some .sscanf, _ => []
      | some .exit_, _ | none, _ | some _, .error _ => []
      | some g, .ok vs =>
          if let some (_, e) := mathVal g vs then (if e then en else []) else
          match vs.getLast?.map (streamOf m c.files), g, vs with
          | some (.ok k), .fgets, [.ptr _ q, nv, _] =>
              let n := toInt nv
              -- the null alone, or the line and its null
              let len := if n == 1 then 1
                else if n > 1 && k == 0 then
                  let j := (c.io.line (n - 1).toNat).length
                  if j > 0 then j + 1 else 0
                else 0
              on k ++ (if len > 0 then [(true, 8 * q.addr, 8 * len)] else [])
          -- the request's bytes, or all stdin has
          | some (.ok k), .fread, [.ptr _ q, sv, nv, _] =>
              let n := if k == 0 then min (toInt sv * toInt nv).toNat c.io.stdin.length else 0
              on k ++ (if n > 0 then [(true, 8 * q.addr, 8 * n)] else [])
          | some (.ok k), .fputs, [.ptr _ p, _] => on k ++ rd p
          | some (.ok k), _, _ => on k
          | _, _, _ => []
  | _ => []

-- what c's next step evaluates, what it reads, what it stores to
def stepExprs (c : Config) : List CExpr × Option CExpr × Option CExpr :=
  -- a call evaluates its arguments
  let ev (e : CExpr) := match e with | .call _ args => args | e => [e]
  match c.cont with
    | .seq [] (.loop cond _ _ _) => ([cond], some cond, none)
    | .seq (s :: _) _ => match s with
      | .decl _ _ (some e) | .exprstmt e => (ev e, some e, none)
      | .obj _ _ (some e) | .ret (some e) | .ite e _ _ | .whl e _ => ([e], some e, none)
      | .assign _ (.var x) e => (ev e, some e, some (.var x))
      | .assign _ (.index b i) e => ([b, i, e], some e, some (.index b i))
      | .assign _ (.deref p) e => ([p, e], some e, some (.deref p))
      | .assign _ (.bitfield p f off sh wd ty) e => ([p, e], some e, some (.bitfield p f off sh wd ty))
      | .assign _ lhs e => ([], some e, some lhs)
      | _ => ([], none, none)
    | _ => ([], none, none)

-- the bits c's next step reads and writes, in the memory the step
-- evaluates in: with the exposures of what it evaluates (step?'s seen)
def stepFoot (c : Config) : List (Bool × Nat × Nat) :=
  let (es, e, w) := stepExprs c
  let m := seen c.mem c.env es
  let ls := ((w.map (addrReads m c.env)).getD []) ++ ((e.map (readsE m c.env)).getD [])
  let loc (w : Bool) (lv : CExpr) := match accLoc m c.env (.intlit 1 .dec "", w, lv) with
    | some (w, .inr (p, n)) => [(w, p, n)]
    | _ => []
  -- a call statement's own, an I/O call's
  let io := match c.cont with
    | .seq (.decl _ _ (some e) :: _) _ | .seq (.exprstmt e :: _) _ | .seq (.assign _ _ e :: _) _ => ioFoot c e
    | _ => []
  ls.flatMap (loc false) ++ (w.map (loc true)).getD [] ++ io

-- at a check: each call entry's footprint against the other side's
-- accesses and call entries; the calls of each pair that share a bit one
-- of them writes
def orderNotes (c : Config) (done : Std.HashMap String Foot) (a b : List (CExpr × Bool × CExpr)) :
    List (List String) :=
  let on (g : CExpr) := match evalExpr c.mem c.env g with
    | .ok (.indet _ _) => false
    | .ok v => !isZero v
    | .error _ => false
  let side (xs : List (CExpr × Bool × CExpr)) : List (Option String × List (Bool × Nat × Nat)) :=
    xs.filterMap fun (g, w, lv) => match lv with
      | .call f [.var t] => if on g then some (some f, ((done.get? t).getD ∅).toList) else none
      | _ => match accLoc c.mem c.env (g, w, lv) with
        | some (w, .inr (p, n)) => some (none, [(w, p, n)])
        | _ => none
  let hit (x y : List (Bool × Nat × Nat)) :=
    x.any fun (w, p, n) => y.any fun (w', q, m) => (w || w') && p < q + m && q < p + n
  (side a).flatMap fun (f, x) => (side b).filterMap fun (g, y) =>
    if (f.isSome || g.isSome) && hit x y then some (f.toList ++ g.toList) else none

-- a void call's key: the temporary the elaborator declares after a void
-- call in an expression, where it returns to
def voidKey : Kont → Option String
  | .seq (s :: _) _ => match unLoc s with
    | .decl t _ _ => if t.startsWith "__cv" then some t else none
    | _ => none
  | _ => none

-- o's wraps with c's next step's: its location where it wraps, the one a
-- signed overflow there would trap at; in detection mode, and not in the
-- library's own functions, whose arithmetic is not the program's
def noteWraps (c : Config) (o : Obs) : List (Option Loc) :=
  if !c.env.detect || (libLoc c).isSome then o.wraps else
  let l := trapLoc c .signedOverflow
  if o.wraps.contains l then o.wraps else
  let es := (stepExprs c).1
  if es.any (wrapsE (seen c.mem c.env es) c.env) then o.wraps ++ [l] else o.wraps

-- the observer across one step from c to c'
def observe (c c' : Config) (o : Obs) : Obs :=
  match o.frames with
  | [] => o
  | (fp, done) :: up =>
    -- the outermost frame's own footprint is never compared
    let fp := if up.isEmpty then fp else (stepFoot c).foldl (·.insert ·) fp
    -- an I/O call's footprint, by its result variable as a call's; a
    -- switch case's declaration is an assignment (hoistTop)
    let done := match c.cont with
      | .seq (.decl t _ (some e) :: _) _ | .seq (.assign _ (.var t) e :: _) _ => match ioFoot c e with
        | [] => done
        | io => done.insert t (io.foldl (·.insert ·) ∅)
      | _ => done
    let notes := match c.cont with
      -- in the memory the check evaluates in, as stepFoot
      | .seq (.exprstmt (.unseq a b) :: _) _ =>
          (orderNotes { c with mem := seen c.mem c.env [.unseq a b] } done a b).foldl (fun ns cs =>
            if ns.contains (c.curLoc, cs) then ns else ns ++ [(c.curLoc, cs)]) o.notes
      | _ => o.notes
    let frames :=
      if c'.calls.length > c.calls.length then (∅, ∅) :: (fp, done) :: up
      else if c'.calls.length < c.calls.length then
        match up, c.calls with
        | (pf, pd) :: rest, fr :: _ =>
            (if rest.isEmpty then pf else fp.fold (·.insert ·) pf,
             match fr.dest, voidKey fr.cont with
             | some x, _ | none, some x => pd.insert x fp
             | none, none => pd) :: rest
        | _, _ => (fp, done) :: up
      else (fp, done) :: up
    { frames, notes, wraps := noteWraps c o }

-- the observer at the step that ends the run: the blocks left allocated,
-- in detection mode, and in both modes the trace of the configuration the
-- run stops in, which is the run's: a halting step writes nothing
-- (ioCall), and no step removes output (out_extends)
def ending (c : Config) (o : Obs) : Obs :=
  let o := { o with io := c.io }
  if c.env.detect then { o with leaks := leaksOf c.mem } else o

-- run with the observer: run's result (runObs_run), the steps taken, and
-- the observer; a last return and exit evaluate too, so their wraps count
def runObs (c : Config) (o : Obs) : Nat → Nat × RunResult × Obs
  | 0     => (0, .outOfFuel (outLoc c), ending c o)
  | n + 1 => match step? c with
             | none                      => (0, .stuck c, ending c o)
             | some (.halt (.done v))    => (0, .done v, ending c { o with wraps := noteWraps c o })
             | some (.halt (.trapped t)) => (0, .trapped (libTrap c t) (trapLoc c t), ending c o)
             | some (.halt .outOfMemory) => (0, .outOfMemory (outLoc c), ending c o)
             | some (.halt (.exit s))    => (0, .exited s, ending c { o with wraps := noteWraps c o })
             | some (.cont c')           =>
                 let (k, r, o') := runObs c' (observe c c' o) n
                 (k + 1, r, o')

theorem runObs_run (c : Config) (o : Obs) (n : Nat) : (runObs c o n).2.1 = run c n := by
  induction n generalizing c o with
  | zero => rfl
  | succ n ih =>
    cases h : step? c with
    | none => simp [runObs, run, h]
    | some nx =>
      cases nx with
      | halt r => cases r <;> simp [runObs, run, h]
      | cont c' => simp [runObs, run, h, ih]

-- entry point: build initial config and run with given fuel
-- a block that cannot be placed before the run (a static's, an array
-- argument's) is the runner's memory limit, as it is during the run
def runProgram (prog : ValidatedProgram) (fn : String) (args : List Arg)
    (fuel : Nat) (detect : Bool := false) : Except InitError RunResult :=
  match initConfig prog fn args detect with
  | .error .OutOfMemory => .ok (.outOfMemory none)
  | r => r.map (run · fuel)

-- format a Loc in GNU error format: file:line:col or file:line. A Loc
-- whose file is none is in the program's own file (CSemantics/Ast.lean);
-- the caller passes that name as `file`.
def locToString (file : String) (l : Loc) : String :=
  let fileStr := l.file.getD file
  let colStr  := match l.col with | .none => "" | .some c => s!":{c}"
  s!"{fileStr}:{l.line}{colStr}"

-- a floating value's bits, 8 or 16 hex digits
def fltStr (dbl : Bool) (b : Nat) : String :=
  "FLOAT 0x" ++ String.ofList ((Nat.toDigits 16 (b + 2 ^ (if dbl then 64 else 32))).drop 1)

-- the structured view of a struct or union value: its members decoded
-- from its bytes, in declaration order, as {x = 1, a = {2, 3}}; a union
-- shows its first member, the one an initializer would set (C11 6.7.9p17);
-- a member never written is INDET, a pointer PTR and its address, a
-- floating one FLOAT and its bits; a
-- bit-field its bits' value, sign-extended for a signed type; an unnamed
-- member and a flexible array member not shown
partial def viewValue (structs : List CStructDef) (ty : CType) (cells : List Memval) : String :=
  let list (xs : List String) := "{" ++ ", ".intercalate xs ++ "}"
  match ty with
  | .struct tag _ _ _ =>
      match structs.find? (·.name == tag) with
      | some d =>
          let ms := (layoutOf d).1.zipIdx.filter fun ((n, t, _), _) => n != "" && !isFlex t
          let ms := if d.isUnion then ms.take 1 else ms
          list (ms.map (fun ((n, t, off), i) =>
            n ++ " = " ++ match bitAt d i with
              | some (b, w) =>
                match memvalsToNat ((cells.drop off).take ((b + w + 7) / 8)) with
                | some u =>
                  let v : Int := (u / 2 ^ b % 2 ^ w : Nat)
                  let signed := match t with | .scalar it _ => it.signed | _ => false
                  toString (if signed && v ≥ 2 ^ (w - 1) then v - 2 ^ w else v)
                | none => "INDET"
              | none => viewValue structs t ((cells.drop off).take (typeSize t))))
      | none => "INDET"
  | .array e len =>
      list ((List.range len).map (fun i =>
        viewValue structs e ((cells.drop (i * typeSize e)).take (typeSize e))))
  | _ =>
      match decode (chunkOfType ty) cells, ty with
      | .ok (.int _ v), .float dbl _ => fltStr dbl v.toNat
      | .ok (.int _ v), _ => toString v
      | .ok (.ptr p), _   => s!"PTR {p.addr}"
      | _, _              => "INDET"

-- canonical result renderer matching oracle printf("%d\n", _result)
-- traps and out-of-fuel include location when available (GNU format: file:line:col: ...)
def renderResult (file : String) (r : RunResult) (structs : List CStructDef := []) : String :=
  match r with
  | .done (.some (.int _ v)) => toString v
  | .done (.some (.ptr _ p)) => s!"PTR {p.addr}"
  -- unreachable: returning an indeterminate value traps (D5)
  | .done (.some (.indet _ _)) => "INDET"
  | .done (.some (.agg ty cells)) => viewValue structs ty cells
  | .done (.some (.flt dbl b)) => fltStr dbl b
  | .done .none               => "DONE_VOID"
  | .exited s                 => s!"EXIT {s}"
  | .trapped t loc            =>
    let locPfx := match loc with | .none => "" | .some l => locToString file l ++ ": "
    s!"{locPfx}TRAP {repr t}"
  | .outOfFuel loc            =>
    match loc with | .none => "OUTOFFUEL" | .some l => s!"{locToString file l}: OUTOFFUEL"
  | .outOfMemory loc          =>
    match loc with | .none => "OUTOFMEMORY" | .some l => s!"{locToString file l}: OUTOFMEMORY"
  | .stuck _                  => "STUCK"

-- a message with each quoted emitted name its source name (CProgram.names)
def srcNames (names : List (String × String)) (msg : String) : String :=
  names.foldl (fun m (e, s) => m.replace s!"\"{e}\"" s!"\"{s}\"") msg

-- main's exit status: exit's argument or main's return value (5.1.2.2.3),
-- its closing brace an elaborated return 0; read this way only for a run
-- whose entry is main
def exitStatus : RunResult → Option Int
  | .exited s          => some s
  | .done (some v)     => some (toInt v)
  | .done none         => some 0
  | _                  => none

/-- info: 'run_zero' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in #print axioms run_zero

/-- info: 'run_mono_of_cont' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in #print axioms run_mono_of_cont

/-- info: 'run_halt_stable' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in #print axioms run_halt_stable

/-- info: 'run_stuck_stable' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in #print axioms run_stuck_stable

/-- info: 'runObs_run' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in #print axioms runObs_run

-- whole-program static type-check: calls Types.typeOf on every expression
-- position, mirroring Validate.lean's checkStmt traversal (curLoc threaded
-- through codeLoc nodes) but reporting a located TypeError. Types.lean's
-- typeOf itself carries no location, so the location is tracked here, in
-- the pipeline glue, rather than in CSemantics/Types.lean. enumConsts/
-- enumTypes mirror Validate.lean's validate: enumerator member names vs.
-- enum definitions.
-- wrap a pure Types.lean result with the current location
private def wrapTE {α : Type} (curLoc : Option Loc) : Except TypeError α → Except (Option Loc × TypeError) α
  | .ok a    => .ok a
  | .error e => .error (curLoc, e)

-- e's type, its compound literals checked
private def exprType (ctx : TyCtx) (enumConsts : List String) (enumTypes : List CEnumDef)
    (curLoc : Option Loc) (e : CExpr) : Except (Option Loc × TypeError) CType :=
  wrapTE curLoc (checkCompounds ctx enumConsts enumTypes e *> typeOf ctx enumConsts enumTypes e)

private def typeCheckExpr (ctx : TyCtx) (enumConsts : List String) (enumTypes : List CEnumDef)
    (curLoc : Option Loc) (e : CExpr) : Except (Option Loc × TypeError) Unit :=
  exprType ctx enumConsts enumTypes curLoc e *> .ok ()

-- a condition: a scalar, compared with 0 (C11 6.8.4.1p1, 6.8.5p2)
private def typeCheckCond (ctx : TyCtx) (enumConsts : List String) (enumTypes : List CEnumDef)
    (curLoc : Option Loc) (e : CExpr) : Except (Option Loc × TypeError) Unit := do
  wrapTE curLoc (checkTruthy enumTypes (← exprType ctx enumConsts enumTypes curLoc e)) *> .ok ()

-- e assignable to d, its compound literals checked
private def typeCheckAssign (ctx : TyCtx) (enumConsts : List String) (enumTypes : List CEnumDef)
    (curLoc : Option Loc) (d : CType) (e : CExpr) : Except (Option Loc × TypeError) Unit :=
  wrapTE curLoc (checkCompounds ctx enumConsts enumTypes e *> assignableTo ctx enumConsts enumTypes d e)

-- retTy: the enclosing function's declared return type, fixed for the whole
-- traversal (C11 6.8.6.4p3), mirroring Elab.lean's elabStmt
private def typeCheckStmt (ctx : TyCtx) (enumConsts : List String) (enumTypes : List CEnumDef) (retTy : CType)
    (curLoc : Option Loc) : CStmt → Except (Option Loc × TypeError) Unit
  -- C11 6.7p7: an object's type is complete, so never void nor a struct
  -- the program never defines
  | .decl _ (.void c) _ | .obj _ (.void c) _ => .error (curLoc, .IncompleteType (.void c))
  | .decl _ (.struct t 0 a c) _ | .obj _ (.struct t 0 a c) _ =>
    .error (curLoc, .IncompleteType (.struct t 0 a c))
  | .decl _ ty init | .obj _ ty init =>
    wrapTE curLoc (checkInit ctx enumConsts enumTypes (fun d e =>
      checkCompounds ctx enumConsts enumTypes e *> assignableTo ctx enumConsts enumTypes d e) ty init)
  | .assign op l r  => do
      let lTy ← exprType ctx enumConsts enumTypes curLoc l
      let rTy ← exprType ctx enumConsts enumTypes curLoc r
      wrapTE curLoc (checkAssignStmt enumTypes op l lTy r rTy) *>
      if constMember ctx.structs lTy then .error (curLoc, .AssignToConst l) else .ok ()
  | .ite e thn els  =>
      typeCheckCond ctx enumConsts enumTypes curLoc e *>
      thn.attach.forM (fun ⟨s, _⟩ => typeCheckStmt ctx enumConsts enumTypes retTy curLoc s) *>
      (match els with
       | .none    => .ok ()
       | .some ls => ls.attach.forM (fun ⟨s, _⟩ => typeCheckStmt ctx enumConsts enumTypes retTy curLoc s))
  | .whl e body     =>
      typeCheckCond ctx enumConsts enumTypes curLoc e *>
      body.attach.forM (fun ⟨s, _⟩ => typeCheckStmt ctx enumConsts enumTypes retTy curLoc s)
  | .dowhile e body =>
      typeCheckCond ctx enumConsts enumTypes curLoc e *>
      body.attach.forM (fun ⟨s, _⟩ => typeCheckStmt ctx enumConsts enumTypes retTy curLoc s)
  | .for_ ini cond step body =>
      (match ini with | .none => .ok () | .some s => typeCheckStmt ctx enumConsts enumTypes retTy curLoc s) *>
      cond.elim (.ok ()) (typeCheckCond ctx enumConsts enumTypes curLoc) *>
      (match step with | .none => .ok () | .some s => typeCheckStmt ctx enumConsts enumTypes retTy curLoc s) *>
      body.attach.forM (fun ⟨s, _⟩ => typeCheckStmt ctx enumConsts enumTypes retTy curLoc s)
  | .switch e cases =>
      (exprType ctx enumConsts enumTypes curLoc e >>= fun eTy =>
       wrapTE curLoc (checkSwitchLabels enumTypes eTy cases)) *>
      cases.attach.forM (fun ⟨c, _⟩ => match c with
        | .mk _ body => body.attach.forM (fun ⟨s, _⟩ => typeCheckStmt ctx enumConsts enumTypes retTy curLoc s))
  | .brk | .label _ | .goto _ _ | .contin | .badCall _ _ _ => .ok ()
  -- C11 6.8.6.4p1: a value from a function not void, assignable to its
  -- return type (p3), and none from a void one
  | .ret v          => match v, retTy with
    | some _, .void _ => .error (curLoc, .BadReturn true)
    | none, .void _   => .ok ()
    | none, _         => .error (curLoc, .BadReturn false)
    | some e, _       => typeCheckAssign ctx enumConsts enumTypes curLoc retTy e
  | .exprstmt e     => typeCheckExpr ctx enumConsts enumTypes curLoc e
  | .block body     => body.attach.forM (fun ⟨s, _⟩ => typeCheckStmt ctx enumConsts enumTypes retTy curLoc s)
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
    Except (Option Loc × TypeError) Unit := do
  -- C11 6.7.10p2: each _Static_assert's constant expression is nonzero
  prog.asserts.forM fun (e, loc) =>
    match constValue enumTypes e with
    | some 0 => .error (loc, .StaticAssert e)
    | some _ => .ok ()
    | none   => .error (loc, .NotConstant e)
  let statics := prog.statics.map (fun s => (s.name, s.ty))
  let funcs := prog.functions.map (fun g => (g.name, g))
  -- a static's initializer as an initialization (6.7.9p11)
  let ctx0 : TyCtx := { vars := statics, funcs, structs := prog.structs, lits := prog.lits,
                        libs := prog.libs }
  prog.statics.forM fun s =>
    typeCheckStmt ctx0 enumConsts enumTypes (.scalar ⟨true, .int_⟩ false) s.loc (.decl s.name s.ty s.init)
  prog.functions.forM fun f => do
    -- C11 6.7.6.3p4: a parameter's type is complete
    if let some p := f.params.find? (fun p => isVoid p.ty || p.ty matches .struct _ 0 _ _) then
      .error (f.loc, .IncompleteType p.ty)
    let scope := f.params.map (fun p => (p.name, p.ty)) ++ f.body.flatMap declaredTypes ++ statics
    let ctx : TyCtx := { vars := scope, funcs, structs := prog.structs, lits := prog.lits,
                         libs := prog.libs }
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
-- runs before checkCoreForm so such a construct is still elaborated,
-- validated, and conversion-checked in full, and only then stopped — never
-- earlier, and never at runtime. Shared by Crun.lean,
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
  let _ ← (checkStatics elaborated).mapError .validation
  return vp

-- core form left to run: a brk only above a loop frame, a loop frame only
-- under a seq
def contOK : Kont → Bool
  | .stop            => true
  | .seq ss k        => ss.all (coreNFStmt (unwindToLoop k).isSome) && contOK k
  | .loop _ body k _ => body.all (coreNFStmt true) && seqCanPop k && contOK k
  | .scope _ k       => contOK k

-- progress invariant: the continuation, suspended callers, function bodies
def Runnable (c : Config) : Prop :=
  contOK c.cont ∧ seqCanPop c.cont ∧
  (∀ fr ∈ c.calls, contOK fr.cont ∧ seqCanPop fr.cont) ∧
  ∀ (n : String) (f : CFunc), c.funcs[n]? = some f → f.body.all (coreNFStmt false)

private theorem contOK_unwind {k k' : Kont} (hk : contOK k) (hu : unwindToLoop k = some k') :
    contOK k' ∧ seqCanPop k' := by
  induction k with
  | stop => simp [unwindToLoop] at hu
  | loop cond body k'' l ih =>
      simp only [unwindToLoop, Option.some.injEq] at hu; subst hu
      simp only [contOK, Bool.and_eq_true] at hk
      exact ⟨hk.2, hk.1.2⟩
  | seq ss k ih =>
      simp only [unwindToLoop] at hu
      simp only [contOK, Bool.and_eq_true] at hk
      exact ih hk.2 hu
  | scope ids k ih =>
      simp only [unwindToLoop] at hu
      simp only [contOK] at hk
      exact ih hk hu

private theorem all_drop {q : CStmt → Bool} {ss : List CStmt} (n : Nat) (h : ss.all q = true) :
    (ss.drop n).all q = true :=
  List.all_eq_true.mpr fun x hx => List.all_eq_true.mp h x (List.mem_of_mem_drop hx)

private theorem coreNF_unLoc {b : Bool} {s : CStmt} (h : coreNFStmt b s = true) :
    coreNFStmt b (unLoc s) = true := by
  cases s with
  | codeLoc l s => simpa [unLoc, coreNFStmt] using h
  | _ => exact h

-- the continuation a goto builds is one a run reaches: core below each
-- frame, a loop frame under a seq
theorem contOK_kontAt {ss : List CStmt} {k k' : Kont} {loc : Option Loc}
    {ids : List (List BlockId)} {p : List (Nat × Bool)}
    (hs : ss.all (coreNFStmt (unwindToLoop k).isSome) = true) (hk : contOK k = true)
    (h : kontAt ss k loc ids p = some k') : contOK k' = true ∧ seqCanPop k' = true := by
  induction p generalizing ss k loc ids with
  | nil => simp [kontAt] at h
  | cons x p ih =>
    obtain ⟨i, e⟩ := x
    cases p with
    | nil =>
        simp only [kontAt, Option.some.injEq] at h; subst h
        simp only [contOK, Bool.and_eq_true, seqCanPop]
        exact ⟨⟨all_drop i hs, hk⟩, trivial⟩
    | cons y q =>
        simp only [kontAt] at h
        split at h
        · simp at h
        · rename_i s hget
          have hs2 := coreNF_unLoc (List.all_eq_true.mp hs s (List.mem_of_getElem? hget))
          have hr : contOK (.seq (ss.drop (i + 1)) k) = true := by
            simp only [contOK, Bool.and_eq_true]; exact ⟨all_drop _ hs, hk⟩
          split at h
          · rename_i b b0 bs hu
            rw [hu] at hs2
            refine ih ?_ (by simpa [contOK] using hr) h
            simpa [coreNFStmt, unwindToLoop] using hs2
          · rename_i c b _ hu
            rw [hu] at hs2
            simp only [coreNFStmt, Bool.and_eq_true] at hs2
            refine ih ?_ ?_ h
            · simpa [unwindToLoop] using hs2.2
            · simp only [contOK, Bool.and_eq_true, seqCanPop] at hr ⊢
              exact ⟨⟨by simpa using hs2.2, trivial⟩, hr⟩
          · rename_i _ cnd thn els hu
            rw [hu] at hs2
            refine ih ?_ hr h
            cases e <;> cases els <;> simp_all [coreNFStmt, unwindToLoop]
          · simp at h

-- a goto's continuation is kontAt's over the running function's body
private theorem jump_kont {c : Config} {l : String} {n : Nat} {k k' : Kont} {env : Env} {m : Mem}
    (h : jump c l n k = .ok (k', env, m)) :
    ∃ cf ids p, c.funcs[curFn c]? = some cf ∧ kontAt cf.body .stop none ids p = some k' := by
  simp only [jump] at h
  repeat' split at h
  all_goals first
    | (cases h; done)
    | (cases h; exact ⟨_, _, _, by assumption, by assumption⟩)

private theorem contOK_tail {s : CStmt} {rest : List CStmt} {k : Kont}
    (h : contOK (.seq (s :: rest) k)) :
    coreNFStmt (unwindToLoop k).isSome s ∧ contOK (.seq rest k) := by
  simp only [contOK, List.all_cons, Bool.and_eq_true] at h ⊢
  exact ⟨h.1.1, h.1.2, h.2⟩

-- a call through a pointer is core where a call is, so its statement over
-- the name it resolves to is core too
private theorem coreNF_callPtr {fe : CExpr} {args : List CExpr} (f : String)
    (h : isCallWithCoreArgs (.callPtr fe args) = true) : isCallWithCoreArgs (.call f args) = true := by
  simp only [isCallWithCoreArgs, Bool.and_eq_true] at h ⊢
  exact h.2

private theorem coreNF_assign {b : Bool} {op : String} {l r : CExpr}
    (h : coreNFStmt b (.assign op l r) = true) :
    op = "=" ∧ ((∃ x, l = .var x) ∨ (∃ b i, l = .index b i) ∨ (∃ p, l = .deref p) ∨
      (∃ p f off sh w ty, l = .bitfield p f off sh w ty)) := by
  unfold coreNFStmt at h
  split at h <;> simp_all

-- a runnable config always steps
theorem step_progress {c : Config} (h : Runnable c) : step? c ≠ none := by
  obtain ⟨hk, hpop, -, -⟩ := h
  match hc : c.cont with
  | .stop =>
      simp only [step?, hc]
      repeat' split
      all_goals simp
  | .loop _ _ _ _ | .scope _ _ => simp [hc, seqCanPop] at hpop
  | .seq [] k =>
      simp only [step?, hc]
      repeat' split
      all_goals simp
  | .seq (s :: rest) k =>
      simp only [hc, contOK, List.all_cons, Bool.and_eq_true] at hk
      have hs := hk.1.1
      cases s with
      | assign op l r =>
          obtain ⟨rfl, ⟨x, rfl⟩ | ⟨a, i, rfl⟩ | ⟨p, rfl⟩ | ⟨p, f, off, sh, w, ty, rfl⟩⟩ := coreNF_assign hs
          · cases r <;> simp only [step?, hc, noncall] <;> repeat' split
            all_goals simp_all
          · simp only [step?, hc]
            repeat' split
            all_goals simp_all
          · simp only [step?, hc]
            repeat' split
            all_goals simp_all
          · simp only [step?, hc]
            repeat' split
            all_goals simp_all
      | brk =>
          simp only [coreNFStmt, Option.isSome_iff_exists] at hs
          obtain ⟨k', hk'⟩ := hs
          simp [step?, hc, hk']
      | dowhile _ _ | for_ _ _ _ _ | switch _ _ | contin =>
          simp [coreNFStmt] at hs
      | decl _ _ init =>
          cases init with
          | none => simp [step?, hc]
          | some e =>
              cases e <;> simp only [step?, hc, noncall, Bool.false_eq_true, ↓reduceIte] <;>
                repeat' split
              all_goals simp_all
      | exprstmt e =>
          cases e <;> simp only [step?, hc, noncall, Bool.false_eq_true, ↓reduceIte] <;>
            repeat' split
          all_goals simp_all
      | _ =>
          simp only [step?, hc]
          repeat' split
          all_goals simp_all

-- every step keeps a config runnable
theorem step_runnable {c c' : Config} (h : Runnable c) (hs : Step c (.cont c')) :
    Runnable c' := by
  obtain ⟨hk, hpop, hfr, hf⟩ := h
  cases hs with
  | stopFrame _ hcalls _ | retFrameNone _ hcalls _ | retFrameOk _ _ hcalls _
  | retFrameVoid _ _ hcalls _ =>
      rw [hcalls] at hfr
      obtain ⟨h1, h2⟩ := hfr _ List.mem_cons_self
      exact ⟨h1, h2, fun fr hm => hfr fr (List.mem_cons_of_mem _ hm), hf⟩
  | seqEmpty hcont hpop' =>
      rw [hcont] at hk
      simp only [contOK, List.all_nil, Bool.true_and] at hk
      exact ⟨hk, hpop', hfr, hf⟩
  | scopeExit hcont =>
      rw [hcont] at hk
      simp only [contOK, List.all_nil, Bool.true_and] at hk ⊢
      exact ⟨hk, rfl, hfr, hf⟩
  | loopRetestExit hcont _ _ =>
      rw [hcont] at hk
      simp only [contOK, List.all_nil, Bool.true_and, Bool.and_eq_true] at hk
      exact ⟨hk.2, hk.1.2, hfr, hf⟩
  | loopRetestLoop hcont _ _ =>
      rw [hcont] at hk
      simp only [contOK, List.all_nil, Bool.true_and, Bool.and_eq_true] at hk
      refine ⟨?_, rfl, hfr, hf⟩
      simp only [contOK, unwindToLoop, Option.isSome_some, Bool.and_eq_true]
      exact ⟨hk.1.1, hk⟩
  | codeLoc hcont =>
      rw [hcont] at hk
      obtain ⟨hs, hr⟩ := contOK_tail hk
      refine ⟨?_, rfl, hfr, hf⟩
      simp only [coreNFStmt] at hs
      simp only [contOK, List.all_cons, Bool.and_eq_true] at hr ⊢
      exact ⟨⟨hs, hr.1⟩, hr.2⟩
  | declNone hcont | declOk hcont _ _ | assignScalar hcont _ _ _ | assignIndex hcont _
  | exprstmtOk hcont _ _ | whlEnterSkip hcont _ _ | assignDeref hcont _ | assignBits hcont _ | objOk hcont _
  | heapDecl hcont _ _ | heapAssign hcont _ _ _ | heapExprstmt hcont _ _ | labelSkip hcont
  | ioDecl hcont _ _ _ | ioAssign hcont _ _ _ _ | ioExprstmt hcont _ _ _ =>
      rw [hcont] at hk
      exact ⟨(contOK_tail hk).2, rfl, hfr, hf⟩
  | ptrDecl hcont _ | ptrAssign hcont _ _ | ptrExprstmt hcont _ =>
      rw [hcont] at hk
      refine ⟨?_, rfl, hfr, hf⟩
      simp only [contOK, List.all_cons, Bool.and_eq_true] at hk ⊢
      refine ⟨⟨?_, hk.1.2⟩, hk.2⟩
      have hs := hk.1.1
      simp only [coreNFStmt, Option.all_some, coreNFExpr, Bool.false_or] at hs ⊢
      exact coreNF_callPtr _ hs
  | gotoJump _ hj =>
      obtain ⟨cf, _, _, hcf, hk'⟩ := jump_kont hj
      obtain ⟨h1, h2⟩ := contOK_kontAt (by simpa [unwindToLoop] using hf _ _ hcf) rfl hk'
      exact ⟨h1, h2, hfr, hf⟩
  | brkUnwind hcont hu =>
      rw [hcont] at hk
      obtain ⟨h1, h2⟩ := contOK_unwind (contOK_tail hk).2 hu
      exact ⟨h1, h2, hfr, hf⟩
  | callDecl hcont _ _ hfunc _ | callAssign hcont _ _ _ hfunc _ | callExprstmt hcont _ _ hfunc _ =>
      rw [hcont] at hk
      refine ⟨?_, rfl, ?_, hf⟩
      · simp only [contOK, unwindToLoop, Option.isSome_none, Bool.and_true]
        exact hf _ _ hfunc
      · intro fr hm
        simp only [List.mem_cons] at hm
        rcases hm with rfl | hm
        · exact ⟨(contOK_tail hk).2, rfl⟩
        · exact hfr fr hm
  | @iteFalse _ _ els _ _ _ hcont _ _ =>
      rw [hcont] at hk
      obtain ⟨hs, hr⟩ := contOK_tail hk
      refine ⟨?_, rfl, hfr, hf⟩
      cases els <;> simp_all [coreNFStmt, contOK, unwindToLoop]
  | @iteTrue _ _ els _ _ _ hcont _ _ =>
      rw [hcont] at hk
      obtain ⟨hs, hr⟩ := contOK_tail hk
      refine ⟨?_, rfl, hfr, hf⟩
      cases els <;> simp_all [coreNFStmt, contOK, unwindToLoop]
  | whlEnterLoop hcont _ _ =>
      rw [hcont] at hk
      obtain ⟨hs, hr⟩ := contOK_tail hk
      refine ⟨?_, rfl, hfr, hf⟩
      simp_all [coreNFStmt, contOK, unwindToLoop, seqCanPop]
  | blockEnter hcont _ =>
      rw [hcont] at hk
      obtain ⟨hs, hr⟩ := contOK_tail hk
      refine ⟨?_, rfl, hfr, hf⟩
      simp_all [coreNFStmt, contOK, unwindToLoop]

private theorem run_runnable {c : Config} (h : Runnable c) (n : Nat) (c0 : Config) :
    run c n ≠ .stuck c0 := by
  induction n generalizing c with
  | zero => simp [run]
  | succ n ih =>
      cases hs : step? c with
      | none => exact absurd hs (step_progress h)
      | some nx =>
          cases nx with
          | halt o => cases o <;> simp [run, hs]
          | cont c' =>
              rw [run_mono_of_cont hs]
              exact ih (step_runnable h (step?_sound c _ hs))

private theorem bind_ok {ε α β : Type} {x : Except ε α} {f : α → Except ε β} {b : β}
    (h : x >>= f = .ok b) : ∃ a, x = .ok a ∧ f a = .ok b := by
  cases x with
  | error e => cases h
  | ok a => exact ⟨a, rfl, h⟩

private theorem mapError_ok {ε ε' α : Type} {x : Except ε α} {f : ε → ε'} {a : α}
    (h : x.mapError f = .ok a) : x = .ok a := by
  cases x <;> simp_all [Except.mapError]

private theorem pipeline_ok {prog : CProgram} {vp : ValidatedProgram}
    (h : fullPipeline prog = .ok vp) :
    validate (elabProg prog) = .ok vp ∧ checkCoreForm (elabProg prog) = .ok () := by
  simp only [fullPipeline] at h
  obtain ⟨_, -, h⟩ := bind_ok h
  obtain ⟨_, -, h⟩ := bind_ok h
  obtain ⟨_, hv, h⟩ := bind_ok h
  obtain ⟨_, -, h⟩ := bind_ok h
  obtain ⟨_, hc, h⟩ := bind_ok h
  obtain ⟨_, -, h⟩ := bind_ok h
  cases h
  exact ⟨mapError_ok hv, mapError_ok hc⟩

private theorem foldl_funs (fs : List CFunc) (m r : Std.HashMap String CFunc)
    (h : fs.foldlM (fun m f => if m.contains f.name then
            (.error ⟨.none, .DuplicateFunction f.name⟩ : Except (Located ValidationError) _)
          else .ok (m.insert f.name f)) m = .ok r)
    (n : String) (g : CFunc) (hg : r[n]? = some g) : m[n]? = some g ∨ g ∈ fs := by
  induction fs generalizing m with
  | nil =>
      simp only [List.foldlM_nil] at h
      cases h; exact .inl hg
  | cons f fs ih =>
      simp only [List.foldlM_cons] at h
      split at h
      · simp [bind, Except.bind] at h
      · rcases ih _ h with h1 | h1
        · rw [Std.HashMap.getElem?_insert] at h1
          split at h1
          · cases h1; exact .inr List.mem_cons_self
          · exact .inl h1
        · exact .inr (List.mem_cons_of_mem _ h1)

private theorem validate_funs {prog : CProgram} {vp : ValidatedProgram}
    (h : validate prog = .ok vp) {n : String} {f : CFunc} (hf : vp.funs[n]? = some f) :
    f ∈ prog.functions := by
  unfold validate at h
  simp only [bind, Except.bind] at h
  split at h
  · simp at h
  · rename_i funs hfold
    repeat' split at h
    all_goals cases h
    rcases foldl_funs _ _ _ hfold n f hf with h | h
    · simp at h
    · exact h

private theorem checkCoreForm_body {prog : CProgram} (h : checkCoreForm prog = .ok ())
    {f : CFunc} (hf : f ∈ prog.functions) : f.body.all (coreNFStmt false) = true := by
  unfold checkCoreForm at h
  split at h
  · rename_i hn
    have := List.find?_eq_none.mp hn f hf
    simp [coreNFFunc] at this
    exact List.all_eq_true.mpr this
  · cases h

private theorem initConfig_runnable {vp : ValidatedProgram} {fn : String} {args : List Arg}
    {detect : Bool} {c : Config} (hf : ∀ (n : String) (f : CFunc), vp.funs[n]? = some f →
      f.body.all (coreNFStmt false) = true)
    (h : initConfig vp fn args detect = .ok c) : Runnable c := by
  unfold initConfig at h
  simp only [Std.HashMap.get?_eq_getElem?] at h
  split at h
  · cases h
  · rename_i f hget
    obtain ⟨_, hg, h⟩ := bind_ok h
    cases hg
    split at h
    · obtain ⟨_, h1, -⟩ := bind_ok h
      cases h1
    · obtain ⟨_, -, h⟩ := bind_ok h
      obtain ⟨_, -, h⟩ := bind_ok h
      cases h
      refine ⟨?_, rfl, by simp, hf⟩
      simp only [contOK, unwindToLoop, Option.isSome_none, Bool.and_true]
      exact hf _ _ hget

-- a program fullPipeline accepts never gets stuck, in either mode
theorem run_not_stuck {prog : CProgram} {vp : ValidatedProgram} {fn : String}
    {args : List Arg} {fuel : Nat} {detect : Bool} {r : RunResult} (hp : fullPipeline prog = .ok vp)
    (hr : runProgram vp fn args fuel detect = .ok r) (c : Config) : r ≠ .stuck c := by
  obtain ⟨hv, hc⟩ := pipeline_ok hp
  unfold runProgram at hr
  cases hi : initConfig vp fn args detect with
  | error e =>
      cases e <;> simp [hi, Except.map] at hr <;> subst hr <;> simp
  | ok c0 =>
      simp only [hi, Except.map, Except.ok.injEq] at hr
      subst hr
      exact run_runnable (initConfig_runnable
        (fun _ _ hf => checkCoreForm_body hc (validate_funs hv hf)) hi) fuel c

/-- info: 'contOK_kontAt' depends on axioms: [propext, Quot.sound] -/
#guard_msgs in #print axioms contOK_kontAt

/-- info: 'step_progress' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in #print axioms step_progress

/-- info: 'step_runnable' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in #print axioms step_runnable

/-- info: 'run_not_stuck' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in #print axioms run_not_stuck
