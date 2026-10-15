import CSemantics.Eval
import CSemantics.Types

-- noncall: true for any rhs that is NOT a call expression
def noncall : CExpr → Bool
  | .call _ _ => false
  | _         => true

-- total array write; caller supplies bounds proof
def arrSet (arr : Array Value) (i : Nat) (h : i < arr.size) (v : Value) : Array Value :=
  arr.set i v h

-- seqCanPop: false for loop and scope frames; seq-empty must not fire at
-- loop-retest or scope exit
def seqCanPop : Cont → Bool
  | .loop _ _ _ _ => false
  | .scope _ _    => false
  | _             => true

-- unwindToLoop: skip seq and scope frames to find the nearest enclosing loop's exit continuation
def unwindToLoop : Cont → Option Cont
  | .stop           => none
  | .loop _ _ k' _ => some k'
  | .seq _ k        => unwindToLoop k
  | .scope _ k      => unwindToLoop k

-- blocks of the scope frames in k, up to the nearest loop frame (toLoop) or
-- to the end of the activation
def scopes (toLoop : Bool) : Cont → List BlockId
  | .stop         => []
  | .seq _ k      => scopes toLoop k
  | .loop _ _ k _ => if toLoop then [] else scopes toLoop k
  | .scope ids k  => ids ++ scopes toLoop k

-- evalCallArgs: process params×args returning (scalars, arrays, aliases) or a Trap
private def evalCallArgs (mem : Mem) (env : Env) (params : List Param) (args : List CExpr)
    : Except Trap (Std.HashMap String (Option Value) × Std.HashMap String (Array Value) × List (String × String)) :=
  (params.zip args).foldlM (fun (sc, ar, al) (p, e) =>
    match p.ty with
    | .array _ =>
        match e with
        | .var a =>
            match env.arrays.get? a with
            | .none     => .error (.badArrayArg p.name)
            | .some arr => .ok (sc, ar.insert p.name arr, al ++ [(p.name, a)])
        | _ => .error (.badArrayArg p.name)
    | _ =>
        match evalDet mem env e with
        | .error t => .error t
        | .ok v    => .ok (sc.insert p.name (.some v), ar, al))
  ((∅ : Std.HashMap String (Option Value)), (∅ : Std.HashMap String (Array Value)), [])

-- propagateArrays: apply aliases to copy callee array writes back to caller env
private def propagateArrays (aliases : List (String × String))
    (calleeArrays callerArrays : Std.HashMap String (Array Value))
    : Std.HashMap String (Array Value) :=
  aliases.foldl (fun ar (p, a) =>
    match calleeArrays.get? p with
    | .none     => ar
    | .some arr => ar.insert a arr)
  callerArrays

def storeVal (mem : Mem) (p : Ptr) (v : Value) : Except Trap Mem :=
  let s : Scalar := match v with
    | .int ty n => .int ty n
    | .ptr _ q  => .ptr q
    | .indet ty => .indet (chunkOfType ty)
  (store mem p s).mapError memTrap

-- *pe = e: the pointer, then the value (C11 6.5.16p3 leaves the order open)
def storeAt (mem : Mem) (env : Env) (pe e : CExpr) : Except Trap Mem := do
  let pv ← evalExpr mem env pe
  let v ← evalExpr mem env e
  match pv with
  | .ptr _ p => storeVal mem p v
  | .int _ _ => throw (.notCore "deref")
  -- D5: the address of a store
  | .indet _ => throw .indetUse

-- an obj statement: store the initializer in the object's block, then a
-- const object turns read-only (D1); without one, the block is still as
-- allocated, never written
def initObj (mem : Mem) (env : Env) (x : String) (ty : CType) (init : Option CExpr) :
    Except Trap Mem := do
  let b ← match env.objs[x]? with
    | .some (_, b) => pure b
    | .none        => throw (.unboundVar x)
  let m ← match init with
    | .none   => pure mem
    | .some e => do let v ← evalExpr mem env e; storeVal mem (objPtr mem b) v
  return if topConst ty then setReadOnly m b else m

-- one block per object, sized and aligned by its chunk (on x86-64 a
-- scalar's alignment is its size), each name bound to its block; none: the
-- allocator ran out of addresses
def allocObjs (m : Mem) (os : Std.HashMap String (CType × BlockId)) :
    List (String × CType) → Option (Mem × Std.HashMap String (CType × BlockId) × List BlockId)
  | [] => some (m, os, [])
  | (n, ty) :: rest =>
      match alloc m (chunkOfType ty).size (chunkOfType ty).size with
      | none         => none
      | some (m1, b) =>
          match allocObjs m1 (os.insert n (ty, b)) rest with
          | none                => none
          | some (m2, os2, ids) => some (m2, os2, b :: ids)

def freeAll (m : Mem) (ids : List BlockId) : Mem :=
  ids.foldl (fun m b => (free m b).getD m) m

-- step result: next config or terminal outcome
inductive Next where
  | cont (c : Config)
  | halt (o : Outcome)
  deriving Repr, BEq

-- executable step; none = stuck (never for a program fullPipeline accepts)
def step? (c : Config) : Option Next :=
  match c.cont with
  | .stop =>
      match c.calls with
      | [] => some (.halt (.done .none))
      | fr :: more =>
          match fr.dest with
          | .none   =>
              some (.cont { c with
                cont   := fr.cont
                env    := { fr.env with arrays := propagateArrays fr.aliases c.env.arrays fr.env.arrays }
                calls  := more
                curLoc := fr.callerLoc })
          | .some _ => some (.halt (.trapped (.noReturnValue fr.callee)))
  | .loop _ _ _ _ => none
  | .scope _ _ => none
  | .seq [] k =>
      match k with
      | .scope ids k' =>
          some (.cont { c with cont := .seq [] k', mem := freeAll c.mem ids })
      | .loop cond body k' l =>
          match evalDet c.mem c.env cond with
          | .error t => some (.halt (.trapped t))
          | .ok v    =>
              if isZero v then
                some (.cont { c with cont := k' })
              else
                some (.cont { c with cont := .seq body (.loop cond body k' l) })
      | .stop =>
          some (.cont { c with cont := k })
      | .seq _ _ =>
          some (.cont { c with cont := k })
  | .seq (s :: rest) k =>
      match s with
      | .codeLoc l inner =>
          some (.cont { c with cont := .seq (inner :: rest) k, curLoc := some l })
      | .decl name _ .none =>
          some (.cont { c with
            cont := .seq rest k
            env  := { c.env with scalars := c.env.scalars.insert name .none } })
      | .decl name _ (.some e) =>
          if noncall e then
            match evalExpr c.mem c.env e with
            | .error t => some (.halt (.trapped t))
            | .ok v    =>
                some (.cont { c with
                  cont := .seq rest k
                  env  := { c.env with scalars := c.env.scalars.insert name (.some v) } })
          else
            match e with
            | .call f args =>
                match c.funcs[f]? with
                | .none     => some (.halt (.trapped (.unknownFunction f)))
                | .some cf  =>
                    match evalCallArgs c.mem c.env cf.params args with
                    | .error t          => some (.halt (.trapped t))
                    | .ok (sc, ar, al) =>
                        some (.cont { c with
                          cont  := .seq cf.body .stop
                          env   := { scalars := sc, arrays := ar }
                          calls := { cont      := .seq rest k
                                     env       := { c.env with scalars := c.env.scalars.insert name .none }
                                     dest      := .some name
                                     callee    := f
                                     aliases   := al
                                     callerLoc := c.curLoc } :: c.calls })
            -- noncall = true for all; unreachable since noncall e = false iff e = .call
            | .intlit _ _ _ | .var _ | .binop _ _ _ | .unop _ _ | .index _ _
            | .assign _ _ _ | .incdec _ _ _ | .ternary _ _ _ | .comma _ _ | .cast _ _ | .enumConst _
            | .addrOf _ | .deref _ => none
      | .assign op (.var x) e =>
          if op == "=" && noncall e then
            if !c.env.scalars.contains x then
              some (.halt (.trapped (.unboundVar x)))
            else
              match evalExpr c.mem c.env e with
              | .error t => some (.halt (.trapped t))
              | .ok v    =>
                  some (.cont { c with
                    cont := .seq rest k
                    env  := { c.env with scalars := c.env.scalars.insert x (.some v) } })
          else if op == "=" then
            if !c.env.scalars.contains x then
              some (.halt (.trapped (.unboundVar x)))
            else
              match e with
              | .call f args =>
                  match c.funcs[f]? with
                  | .none     => some (.halt (.trapped (.unknownFunction f)))
                  | .some cf  =>
                      match evalCallArgs c.mem c.env cf.params args with
                      | .error t          => some (.halt (.trapped t))
                      | .ok (sc, ar, al) =>
                          some (.cont { c with
                            cont  := .seq cf.body .stop
                            env   := { scalars := sc, arrays := ar }
                            calls := { cont      := .seq rest k
                                       env       := c.env
                                       dest      := .some x
                                       callee    := f
                                       aliases   := al
                                       callerLoc := c.curLoc } :: c.calls })
              -- noncall = true for all; unreachable since noncall e = false iff e = .call
              | .intlit _ _ _ | .var _ | .binop _ _ _ | .unop _ _ | .index _ _
              | .assign _ _ _ | .incdec _ _ _ | .ternary _ _ _ | .comma _ _ | .cast _ _ | .enumConst _
              | .addrOf _ | .deref _ => none
          else none
      | .assign op (.index (.var a) i) e =>
          if op == "=" && noncall e then
            match c.env.arrays[a]? with
            | .none     => some (.halt (.trapped (.unboundVar a)))
            | .some arr =>
                match evalDet c.mem c.env i with
                | .error t => some (.halt (.trapped t))
                | .ok iv   =>
                    let idx := toInt iv
                    if hOOB : idx < 0 ∨ idx.toNat ≥ arr.size then
                      some (.halt (.trapped (.indexOOB a idx arr.size)))
                    else
                      match evalExpr c.mem c.env e with
                      | .error t => some (.halt (.trapped t))
                      | .ok v    =>
                          some (.cont { c with
                            cont := .seq rest k
                            env  := { c.env with
                              arrays := c.env.arrays.insert a
                                (arrSet arr idx.toNat
                                  (Nat.lt_of_not_ge (fun h => hOOB (Or.inr h))) v) } })
          else none
      | .assign op (.deref pe) e =>
          if op == "=" then
            match storeAt c.mem c.env pe e with
            | .error t => some (.halt (.trapped t))
            | .ok m    => some (.cont { c with cont := .seq rest k, mem := m })
          else none
      | .assign _ _ _ => none
      | .exprstmt e =>
          if noncall e then
            match evalExpr c.mem c.env e with
            | .error t => some (.halt (.trapped t))
            | .ok _    => some (.cont { c with cont := .seq rest k })
          else
            match e with
            | .call f args =>
                match c.funcs[f]? with
                | .none     => some (.halt (.trapped (.unknownFunction f)))
                | .some cf  =>
                    match evalCallArgs c.mem c.env cf.params args with
                    | .error t          => some (.halt (.trapped t))
                    | .ok (sc, ar, al) =>
                        some (.cont { c with
                          cont  := .seq cf.body .stop
                          env   := { scalars := sc, arrays := ar }
                          calls := { cont      := .seq rest k
                                     env       := c.env
                                     dest      := .none
                                     callee    := f
                                     aliases   := al
                                     callerLoc := c.curLoc } :: c.calls })
            -- noncall = true for all; unreachable since noncall e = false iff e = .call
            | .intlit _ _ _ | .var _ | .binop _ _ _ | .unop _ _ | .index _ _
            | .assign _ _ _ | .incdec _ _ _ | .ternary _ _ _ | .comma _ _ | .cast _ _ | .enumConst _
            | .addrOf _ | .deref _ => none
      | .ite cond thn els =>
          match evalDet c.mem c.env cond with
          | .error t => some (.halt (.trapped t))
          | .ok v    =>
              if isZero v then
                some (.cont { c with cont := .seq (els.getD []) (.seq rest k) })
              else
                some (.cont { c with cont := .seq thn (.seq rest k) })
      | .ret v? =>
          match v? with
          | .none   =>
              match c.calls with
              | [] => some (.halt (.done .none))
              | fr :: more =>
                  match fr.dest with
                  | .none   =>
                      some (.cont { c with
                        cont   := fr.cont
                        env    := { fr.env with arrays := propagateArrays fr.aliases c.env.arrays fr.env.arrays }
                        calls  := more
                        curLoc := fr.callerLoc
                        mem    := freeAll c.mem (scopes false k) })
                  | .some _ => some (.halt (.trapped (.noReturnValue fr.callee)))
          | .some e =>
              match evalDet c.mem c.env e with
              | .error t => some (.halt (.trapped t))
              | .ok v    =>
                  match c.calls with
                  | [] => some (.halt (.done (.some v)))
                  | fr :: more =>
                      let callerArrays := propagateArrays fr.aliases c.env.arrays fr.env.arrays
                      match fr.dest with
                      | .none   =>
                          some (.cont { c with
                            cont   := fr.cont
                            env    := { fr.env with arrays := callerArrays }
                            calls  := more
                            curLoc := fr.callerLoc
                            mem    := freeAll c.mem (scopes false k) })
                      | .some x =>
                          some (.cont { c with
                            cont   := fr.cont
                            env    := { fr.env with scalars := fr.env.scalars.insert x (.some v)
                                                    arrays  := callerArrays }
                            calls  := more
                            curLoc := fr.callerLoc
                            mem    := freeAll c.mem (scopes false k) })
      | .whl cond body =>
          match evalDet c.mem c.env cond with
          | .error t => some (.halt (.trapped t))
          | .ok v    =>
              if isZero v then
                some (.cont { c with cont := .seq rest k })
              else
                some (.cont { c with cont := .seq body (.loop cond body (.seq rest k) c.curLoc) })
      | .brk =>
          match unwindToLoop k with
          | some k' => some (.cont { c with cont := k', mem := freeAll c.mem (scopes true k) })
          | none    => none
      -- entering a block allocates its objects (C11 6.2.4p6, D4)
      | .block body =>
          match allocObjs c.mem c.env.objs (blockObjs body) with
          | none              => some (.halt .outOfMemory)
          | some (m, os, ids) =>
              some (.cont { c with
                cont := .seq body (.scope ids (.seq rest k))
                env  := { c.env with objs := os }
                mem  := m })
      | .obj name ty init =>
          match initObj c.mem c.env name ty init with
          | .error t => some (.halt (.trapped t))
          | .ok m    => some (.cont { c with cont := .seq rest k, mem := m })
      | .dowhile _ _   => none
      | .for_ _ _ _ _  => none
      | .switch _ _    => none

-- relational small-step semantics
inductive Step : Config → Next → Prop
  | stop {c} :
      c.cont = .stop → c.calls = [] →
      Step c (.halt (.done .none))
  | stopFrame {c fr more} :
      c.cont = .stop → c.calls = fr :: more → fr.dest = .none →
      Step c (.cont { c with
        cont   := fr.cont
        env    := { fr.env with arrays := propagateArrays fr.aliases c.env.arrays fr.env.arrays }
        calls  := more
        curLoc := fr.callerLoc })
  | stopFrameNoReturn {c fr more x} :
      c.cont = .stop → c.calls = fr :: more → fr.dest = .some x →
      Step c (.halt (.trapped (.noReturnValue fr.callee)))
  | seqEmpty {c k} :
      c.cont = .seq [] k →
      seqCanPop k = true →
      Step c (.cont { c with cont := k })
  | scopeExit {c ids k} :
      c.cont = .seq [] (.scope ids k) →
      Step c (.cont { c with cont := .seq [] k, mem := freeAll c.mem ids })
  | loopRetestTrap {c cond body k' l t} :
      c.cont = .seq [] (.loop cond body k' l) →
      evalDet c.mem c.env cond = .error t →
      Step c (.halt (.trapped t))
  | loopRetestExit {c cond body k' l v} :
      c.cont = .seq [] (.loop cond body k' l) →
      evalDet c.mem c.env cond = .ok v →
      isZero v = true →
      Step c (.cont { c with cont := k' })
  | loopRetestLoop {c cond body k' l v} :
      c.cont = .seq [] (.loop cond body k' l) →
      evalDet c.mem c.env cond = .ok v →
      isZero v = false →
      Step c (.cont { c with cont := .seq body (.loop cond body k' l) })
  | codeLoc {c l s rest k} :
      c.cont = .seq (.codeLoc l s :: rest) k →
      Step c (.cont { c with cont := .seq (s :: rest) k, curLoc := some l })
  | declNone {c name ty rest k} :
      c.cont = .seq (.decl name ty .none :: rest) k →
      Step c (.cont { c with
        cont := .seq rest k
        env  := { c.env with scalars := c.env.scalars.insert name .none } })
  | declTrap {c name ty e rest k t} :
      c.cont = .seq (.decl name ty (.some e) :: rest) k →
      noncall e = true →
      evalExpr c.mem c.env e = .error t →
      Step c (.halt (.trapped t))
  | declOk {c name ty e rest k v} :
      c.cont = .seq (.decl name ty (.some e) :: rest) k →
      noncall e = true →
      evalExpr c.mem c.env e = .ok v →
      Step c (.cont { c with
        cont := .seq rest k
        env  := { c.env with scalars := c.env.scalars.insert name (.some v) } })
  | callDeclUnknown {c name ty f args rest k} :
      c.cont = .seq (.decl name ty (.some (.call f args)) :: rest) k →
      c.funcs[f]? = none →
      Step c (.halt (.trapped (.unknownFunction f)))
  | callDeclArgTrap {c name ty f args rest k cf t} :
      c.cont = .seq (.decl name ty (.some (.call f args)) :: rest) k →
      c.funcs[f]? = some cf →
      evalCallArgs c.mem c.env cf.params args = .error t →
      Step c (.halt (.trapped t))
  | callDecl {c name ty f args rest k cf sc ar al} :
      c.cont = .seq (.decl name ty (.some (.call f args)) :: rest) k →
      c.funcs[f]? = some cf →
      evalCallArgs c.mem c.env cf.params args = .ok (sc, ar, al) →
      Step c (.cont { c with
        cont  := .seq cf.body .stop
        env   := { scalars := sc, arrays := ar }
        calls := { cont      := .seq rest k
                   env       := { c.env with scalars := c.env.scalars.insert name .none }
                   dest      := .some name
                   callee    := f
                   aliases   := al
                   callerLoc := c.curLoc } :: c.calls })
  | assignScalarUnbound {c x e rest k} :
      c.cont = .seq (.assign "=" (.var x) e :: rest) k →
      noncall e = true →
      c.env.scalars.contains x = false →
      Step c (.halt (.trapped (.unboundVar x)))
  | assignScalarTrap {c x e rest k t} :
      c.cont = .seq (.assign "=" (.var x) e :: rest) k →
      noncall e = true →
      c.env.scalars.contains x = true →
      evalExpr c.mem c.env e = .error t →
      Step c (.halt (.trapped t))
  | assignScalar {c x e rest k v} :
      c.cont = .seq (.assign "=" (.var x) e :: rest) k →
      noncall e = true →
      c.env.scalars.contains x = true →
      evalExpr c.mem c.env e = .ok v →
      Step c (.cont { c with
        cont := .seq rest k
        env  := { c.env with scalars := c.env.scalars.insert x (.some v) } })
  | callAssignUnbound {c x f args rest k} :
      c.cont = .seq (.assign "=" (.var x) (.call f args) :: rest) k →
      c.env.scalars.contains x = false →
      Step c (.halt (.trapped (.unboundVar x)))
  | callAssignUnknown {c x f args rest k} :
      c.cont = .seq (.assign "=" (.var x) (.call f args) :: rest) k →
      c.env.scalars.contains x = true →
      c.funcs[f]? = none →
      Step c (.halt (.trapped (.unknownFunction f)))
  | callAssignArgTrap {c x f args rest k cf t} :
      c.cont = .seq (.assign "=" (.var x) (.call f args) :: rest) k →
      c.env.scalars.contains x = true →
      c.funcs[f]? = some cf →
      evalCallArgs c.mem c.env cf.params args = .error t →
      Step c (.halt (.trapped t))
  | callAssign {c x f args rest k cf sc ar al} :
      c.cont = .seq (.assign "=" (.var x) (.call f args) :: rest) k →
      c.env.scalars.contains x = true →
      c.funcs[f]? = some cf →
      evalCallArgs c.mem c.env cf.params args = .ok (sc, ar, al) →
      Step c (.cont { c with
        cont  := .seq cf.body .stop
        env   := { scalars := sc, arrays := ar }
        calls := { cont      := .seq rest k
                   env       := c.env
                   dest      := .some x
                   callee    := f
                   aliases   := al
                   callerLoc := c.curLoc } :: c.calls })
  | assignArrUnbound {c a i e rest k} :
      c.cont = .seq (.assign "=" (.index (.var a) i) e :: rest) k →
      noncall e = true →
      c.env.arrays[a]? = .none →
      Step c (.halt (.trapped (.unboundVar a)))
  | assignArrIdxTrap {c a arr i e rest k t} :
      c.cont = .seq (.assign "=" (.index (.var a) i) e :: rest) k →
      noncall e = true →
      c.env.arrays[a]? = .some arr →
      evalDet c.mem c.env i = .error t →
      Step c (.halt (.trapped t))
  | assignArrOOB {c a arr i e rest k iv} :
      c.cont = .seq (.assign "=" (.index (.var a) i) e :: rest) k →
      noncall e = true →
      c.env.arrays[a]? = .some arr →
      evalDet c.mem c.env i = .ok iv →
      (toInt iv < 0 ∨ (toInt iv).toNat ≥ arr.size) →
      Step c (.halt (.trapped (.indexOOB a (toInt iv) arr.size)))
  | assignArrValTrap {c a arr i e rest k iv t} :
      c.cont = .seq (.assign "=" (.index (.var a) i) e :: rest) k →
      noncall e = true →
      c.env.arrays[a]? = .some arr →
      evalDet c.mem c.env i = .ok iv →
      ¬(toInt iv < 0 ∨ (toInt iv).toNat ≥ arr.size) →
      evalExpr c.mem c.env e = .error t →
      Step c (.halt (.trapped t))
  | assignArr {c a arr i e rest k iv v} :
      c.cont = .seq (.assign "=" (.index (.var a) i) e :: rest) k →
      noncall e = true →
      c.env.arrays[a]? = .some arr →
      evalDet c.mem c.env i = .ok iv →
      (hbounds : ¬(toInt iv < 0 ∨ (toInt iv).toNat ≥ arr.size)) →
      evalExpr c.mem c.env e = .ok v →
      Step c (.cont { c with
        cont := .seq rest k
        env  := { c.env with
          arrays := c.env.arrays.insert a
            (arrSet arr (toInt iv).toNat
              (Nat.lt_of_not_ge (fun h => hbounds (Or.inr h))) v) } })
  | assignDerefTrap {c pe e rest k t} :
      c.cont = .seq (.assign "=" (.deref pe) e :: rest) k →
      storeAt c.mem c.env pe e = .error t →
      Step c (.halt (.trapped t))
  | assignDeref {c pe e rest k m} :
      c.cont = .seq (.assign "=" (.deref pe) e :: rest) k →
      storeAt c.mem c.env pe e = .ok m →
      Step c (.cont { c with cont := .seq rest k, mem := m })
  | exprstmtTrap {c e rest k t} :
      c.cont = .seq (.exprstmt e :: rest) k →
      noncall e = true →
      evalExpr c.mem c.env e = .error t →
      Step c (.halt (.trapped t))
  | exprstmtOk {c e rest k v} :
      c.cont = .seq (.exprstmt e :: rest) k →
      noncall e = true →
      evalExpr c.mem c.env e = .ok v →
      Step c (.cont { c with cont := .seq rest k })
  | callExprstmtUnknown {c f args rest k} :
      c.cont = .seq (.exprstmt (.call f args) :: rest) k →
      c.funcs[f]? = none →
      Step c (.halt (.trapped (.unknownFunction f)))
  | callExprstmtArgTrap {c f args rest k cf t} :
      c.cont = .seq (.exprstmt (.call f args) :: rest) k →
      c.funcs[f]? = some cf →
      evalCallArgs c.mem c.env cf.params args = .error t →
      Step c (.halt (.trapped t))
  | callExprstmt {c f args rest k cf sc ar al} :
      c.cont = .seq (.exprstmt (.call f args) :: rest) k →
      c.funcs[f]? = some cf →
      evalCallArgs c.mem c.env cf.params args = .ok (sc, ar, al) →
      Step c (.cont { c with
        cont  := .seq cf.body .stop
        env   := { scalars := sc, arrays := ar }
        calls := { cont      := .seq rest k
                   env       := c.env
                   dest      := .none
                   callee    := f
                   aliases   := al
                   callerLoc := c.curLoc } :: c.calls })
  | iteTrap {c cond thn els rest k t} :
      c.cont = .seq (.ite cond thn els :: rest) k →
      evalDet c.mem c.env cond = .error t →
      Step c (.halt (.trapped t))
  | iteFalse {c cond thn els rest k v} :
      c.cont = .seq (.ite cond thn els :: rest) k →
      evalDet c.mem c.env cond = .ok v →
      isZero v = true →
      Step c (.cont { c with cont := .seq (els.getD []) (.seq rest k) })
  | iteTrue {c cond thn els rest k v} :
      c.cont = .seq (.ite cond thn els :: rest) k →
      evalDet c.mem c.env cond = .ok v →
      isZero v = false →
      Step c (.cont { c with cont := .seq thn (.seq rest k) })
  | retNone {c rest k} :
      c.cont = .seq (.ret .none :: rest) k →
      c.calls = [] →
      Step c (.halt (.done .none))
  | retFrameNone {c fr more rest k} :
      c.cont = .seq (.ret .none :: rest) k →
      c.calls = fr :: more → fr.dest = .none →
      Step c (.cont { c with
        cont   := fr.cont
        env    := { fr.env with arrays := propagateArrays fr.aliases c.env.arrays fr.env.arrays }
        calls  := more
        curLoc := fr.callerLoc
        mem    := freeAll c.mem (scopes false k) })
  | retFrameNoReturn {c fr more x rest k} :
      c.cont = .seq (.ret .none :: rest) k →
      c.calls = fr :: more → fr.dest = .some x →
      Step c (.halt (.trapped (.noReturnValue fr.callee)))
  | retTrap {c e rest k t} :
      c.cont = .seq (.ret (.some e) :: rest) k →
      evalDet c.mem c.env e = .error t →
      Step c (.halt (.trapped t))
  | retOk {c e rest k v} :
      c.cont = .seq (.ret (.some e) :: rest) k →
      evalDet c.mem c.env e = .ok v →
      c.calls = [] →
      Step c (.halt (.done (.some v)))
  | retFrameOk {c fr more e v x rest k} :
      c.cont = .seq (.ret (.some e) :: rest) k →
      evalDet c.mem c.env e = .ok v →
      c.calls = fr :: more → fr.dest = .some x →
      Step c (.cont { c with
        cont   := fr.cont
        env    := { fr.env with scalars := fr.env.scalars.insert x (.some v)
                                arrays  := propagateArrays fr.aliases c.env.arrays fr.env.arrays }
        calls  := more
        curLoc := fr.callerLoc
        mem    := freeAll c.mem (scopes false k) })
  | retFrameVoid {c fr more e v rest k} :
      c.cont = .seq (.ret (.some e) :: rest) k →
      evalDet c.mem c.env e = .ok v →
      c.calls = fr :: more → fr.dest = .none →
      Step c (.cont { c with
        cont   := fr.cont
        env    := { fr.env with arrays := propagateArrays fr.aliases c.env.arrays fr.env.arrays }
        calls  := more
        curLoc := fr.callerLoc
        mem    := freeAll c.mem (scopes false k) })
  | whlEnterTrap {c cond body rest k t} :
      c.cont = .seq (.whl cond body :: rest) k →
      evalDet c.mem c.env cond = .error t →
      Step c (.halt (.trapped t))
  | whlEnterSkip {c cond body rest k v} :
      c.cont = .seq (.whl cond body :: rest) k →
      evalDet c.mem c.env cond = .ok v →
      isZero v = true →
      Step c (.cont { c with cont := .seq rest k })
  | whlEnterLoop {c cond body rest k v} :
      c.cont = .seq (.whl cond body :: rest) k →
      evalDet c.mem c.env cond = .ok v →
      isZero v = false →
      Step c (.cont { c with cont := .seq body (.loop cond body (.seq rest k) c.curLoc) })
  | brkUnwind {c rest k k'} :
      c.cont = .seq (.brk :: rest) k →
      unwindToLoop k = some k' →
      Step c (.cont { c with cont := k', mem := freeAll c.mem (scopes true k) })
  | blockEnter {c body rest k m os ids} :
      c.cont = .seq (.block body :: rest) k →
      allocObjs c.mem c.env.objs (blockObjs body) = some (m, os, ids) →
      Step c (.cont { c with
        cont := .seq body (.scope ids (.seq rest k))
        env  := { c.env with objs := os }
        mem  := m })
  | blockOutOfMemory {c body rest k} :
      c.cont = .seq (.block body :: rest) k →
      allocObjs c.mem c.env.objs (blockObjs body) = none →
      Step c (.halt .outOfMemory)
  | objTrap {c name ty init rest k t} :
      c.cont = .seq (.obj name ty init :: rest) k →
      initObj c.mem c.env name ty init = .error t →
      Step c (.halt (.trapped t))
  | objOk {c name ty init rest k m} :
      c.cont = .seq (.obj name ty init :: rest) k →
      initObj c.mem c.env name ty init = .ok m →
      Step c (.cont { c with cont := .seq rest k, mem := m })

-- soundness: step? gives some n implies Step holds
theorem step?_sound : ∀ c n, step? c = some n → Step c n := by
  intro c n h
  match hcont : c.cont with
  | .loop _ _ _ _ | .scope _ _ =>
      simp [step?, hcont] at h
  | .stop =>
      simp only [step?, hcont] at h
      cases hcalls : c.calls with
      | nil =>
          simp only [hcalls] at h; cases Option.some.inj h
          exact Step.stop hcont hcalls
      | cons fr more =>
          simp only [hcalls] at h
          cases hdest : fr.dest with
          | none =>
              simp only [hdest] at h; cases Option.some.inj h
              exact Step.stopFrame hcont hcalls hdest
          | some x =>
              simp only [hdest] at h; cases Option.some.inj h
              exact Step.stopFrameNoReturn hcont hcalls hdest
  | .seq [] k =>
      cases k with
      | stop =>
          simp only [step?, hcont] at h; cases Option.some.inj h
          exact Step.seqEmpty hcont (by simp [seqCanPop])
      | seq rest k' =>
          simp only [step?, hcont] at h; cases Option.some.inj h
          exact Step.seqEmpty hcont (by simp [seqCanPop])
      | scope ids k' =>
          simp only [step?, hcont] at h; cases Option.some.inj h
          exact Step.scopeExit hcont
      | loop cond body k' l =>
          simp only [step?, hcont] at h
          split at h
          · rename_i t heval; cases Option.some.inj h
            exact Step.loopRetestTrap hcont heval
          · rename_i v heval
            split at h
            · rename_i hzero; cases Option.some.inj h
              exact Step.loopRetestExit hcont heval hzero
            · rename_i hnonzero
              cases hiz : isZero v with
              | true  => exact absurd hiz hnonzero
              | false => cases Option.some.inj h; exact Step.loopRetestLoop hcont heval hiz
  | .seq (s :: rest) k =>
      match s with
      | .codeLoc l inner =>
          simp only [step?, hcont] at h; cases Option.some.inj h
          exact Step.codeLoc hcont
      | .decl name ty .none =>
          simp only [step?, hcont] at h; cases Option.some.inj h
          exact Step.declNone hcont
      | .decl name ty (.some e) =>
          cases e with
          | call f args =>
              simp [step?, hcont, noncall] at h
              split at h
              · rename_i hfunc; cases Option.some.inj h
                exact Step.callDeclUnknown hcont hfunc
              · rename_i cf hfunc; split at h
                · rename_i t hargs; cases Option.some.inj h
                  exact Step.callDeclArgTrap hcont hfunc hargs
                · rename_i sc ar al hargs; cases Option.some.inj h
                  exact Step.callDecl hcont hfunc hargs
          | intlit _ _ _ | var _ | binop _ _ _ | unop _ _ | index _ _ | assign _ _ _ | incdec _ _ _ | ternary _ _ _ | comma _ _ | cast _ _ | enumConst _ | addrOf _ | deref _ =>
              simp [step?, hcont, noncall] at h
              split at h
              · rename_i t heval; cases Option.some.inj h
                exact Step.declTrap hcont (by simp [noncall]) heval
              · rename_i v heval; cases Option.some.inj h
                exact Step.declOk hcont (by simp [noncall]) heval
      | .assign op (.var x) e =>
          cases e with
          | call f args =>
              by_cases hop : op = "="
              · subst hop
                cases hx : c.env.scalars.contains x with
                | false =>
                    simp [step?, hcont, noncall, hx] at h
                    subst h
                    exact Step.callAssignUnbound hcont hx
                | true =>
                    simp [step?, hcont, noncall, hx] at h
                    split at h
                    · rename_i hfunc; cases Option.some.inj h
                      exact Step.callAssignUnknown hcont hx hfunc
                    · rename_i cf hfunc; split at h
                      · rename_i t hargs; cases Option.some.inj h
                        exact Step.callAssignArgTrap hcont hx hfunc hargs
                      · rename_i sc ar al hargs; cases Option.some.inj h
                        exact Step.callAssign hcont hx hfunc hargs
              · simp [step?, hcont, noncall, hop] at h
          | intlit _ _ _ | var _ | binop _ _ _ | unop _ _ | index _ _ | assign _ _ _ | incdec _ _ _ | ternary _ _ _ | comma _ _ | cast _ _ | enumConst _ | addrOf _ | deref _ =>
              by_cases hop : op = "="
              · subst hop
                cases hx : c.env.scalars.contains x with
                | false =>
                    simp [step?, hcont, noncall, hx] at h
                    subst h
                    exact Step.assignScalarUnbound hcont (by simp [noncall]) hx
                | true =>
                    simp [step?, hcont, noncall, hx] at h
                    split at h
                    · rename_i t heval; cases Option.some.inj h
                      exact Step.assignScalarTrap hcont (by simp [noncall]) hx heval
                    · rename_i v heval; cases Option.some.inj h
                      exact Step.assignScalar hcont (by simp [noncall]) hx heval
              · simp [step?, hcont, noncall, hop] at h
      | .assign op (.index (.var a) i) e =>
          simp only [step?, hcont] at h
          split at h
          · rename_i hboth
            rw [Bool.and_eq_true] at hboth
            obtain ⟨hop, hnc⟩ := hboth
            have hop' : op = "=" := beq_iff_eq.mp hop
            subst hop'
            split at h
            · rename_i harr; cases Option.some.inj h
              exact Step.assignArrUnbound hcont hnc harr
            · rename_i arr harr
              split at h
              · rename_i t heval_i; cases Option.some.inj h
                exact Step.assignArrIdxTrap hcont hnc harr heval_i
              · rename_i iv heval_i
                split at h
                · rename_i hoob; cases Option.some.inj h
                  exact Step.assignArrOOB hcont hnc harr heval_i hoob
                · rename_i hbounds
                  split at h
                  · rename_i t heval_e; cases Option.some.inj h
                    exact Step.assignArrValTrap hcont hnc harr heval_i hbounds heval_e
                  · rename_i v heval_e; cases Option.some.inj h
                    exact Step.assignArr hcont hnc harr heval_i hbounds heval_e
          · simp at h
      | .assign op (.deref pe) e =>
          simp only [step?, hcont] at h
          split at h
          · rename_i hop
            have hop' : op = "=" := beq_iff_eq.mp hop
            subst hop'
            split at h
            · rename_i t hs; cases Option.some.inj h
              exact Step.assignDerefTrap hcont hs
            · rename_i m hs; cases Option.some.inj h
              exact Step.assignDeref hcont hs
          · simp at h
      | .assign _ (.intlit _ _ _) _ | .assign _ (.binop _ _ _) _ | .assign _ (.unop _ _) _
      | .assign _ (.call _ _) _ | .assign _ (.assign _ _ _) _ | .assign _ (.incdec _ _ _) _
      | .assign _ (.ternary _ _ _) _ | .assign _ (.comma _ _) _ | .assign _ (.cast _ _) _
      | .assign _ (.enumConst _) _ | .assign _ (.addrOf _) _
      | .assign _ (.index (.intlit _ _ _) _) _ | .assign _ (.index (.binop _ _ _) _) _
      | .assign _ (.index (.unop _ _) _) _ | .assign _ (.index (.index _ _) _) _
      | .assign _ (.index (.call _ _) _) _ | .assign _ (.index (.assign _ _ _) _) _
      | .assign _ (.index (.incdec _ _ _) _) _ | .assign _ (.index (.ternary _ _ _) _) _
      | .assign _ (.index (.comma _ _) _) _ | .assign _ (.index (.cast _ _) _) _
      | .assign _ (.index (.enumConst _) _) _
      | .assign _ (.index (.addrOf _) _) _ | .assign _ (.index (.deref _) _) _ =>
          simp only [step?, hcont] at h; simp at h
      | .exprstmt e =>
          cases e with
          | call f args =>
              simp [step?, hcont, noncall] at h
              split at h
              · rename_i hfunc; cases Option.some.inj h
                exact Step.callExprstmtUnknown hcont hfunc
              · rename_i cf hfunc; split at h
                · rename_i t hargs; cases Option.some.inj h
                  exact Step.callExprstmtArgTrap hcont hfunc hargs
                · rename_i sc ar al hargs; cases Option.some.inj h
                  exact Step.callExprstmt hcont hfunc hargs
          | intlit _ _ _ | var _ | binop _ _ _ | unop _ _ | index _ _ | assign _ _ _ | incdec _ _ _ | ternary _ _ _ | comma _ _ | cast _ _ | enumConst _ | addrOf _ | deref _ =>
              simp [step?, hcont, noncall] at h
              split at h
              · rename_i t heval; cases Option.some.inj h
                exact Step.exprstmtTrap hcont (by simp [noncall]) heval
              · rename_i v heval; cases Option.some.inj h
                exact Step.exprstmtOk hcont (by simp [noncall]) heval
      | .ite cond thn els =>
          simp only [step?, hcont] at h
          split at h
          · rename_i t heval; cases Option.some.inj h
            exact Step.iteTrap hcont heval
          · rename_i v heval
            split at h
            · rename_i hzero; cases Option.some.inj h
              exact Step.iteFalse hcont heval hzero
            · rename_i hnonzero
              cases hiz : isZero v with
              | true  => exact absurd hiz hnonzero
              | false => cases Option.some.inj h; exact Step.iteTrue hcont heval hiz
      | .ret .none =>
          simp only [step?, hcont] at h
          cases hcalls : c.calls with
          | nil =>
              simp only [hcalls] at h; cases Option.some.inj h
              exact Step.retNone hcont hcalls
          | cons fr more =>
              simp only [hcalls] at h
              cases hdest : fr.dest with
              | none =>
                  simp only [hdest] at h; cases Option.some.inj h
                  exact Step.retFrameNone hcont hcalls hdest
              | some x =>
                  simp only [hdest] at h; cases Option.some.inj h
                  exact Step.retFrameNoReturn hcont hcalls hdest
      | .ret (.some e) =>
          simp only [step?, hcont] at h
          split at h
          · rename_i t heval; cases Option.some.inj h
            exact Step.retTrap hcont heval
          · rename_i v heval
            cases hcalls : c.calls with
            | nil =>
                simp only [hcalls] at h; cases Option.some.inj h
                exact Step.retOk hcont heval hcalls
            | cons fr more =>
                simp only [hcalls] at h
                cases hdest : fr.dest with
                | none =>
                    simp only [hdest] at h; cases Option.some.inj h
                    exact Step.retFrameVoid hcont heval hcalls hdest
                | some x =>
                    simp only [hdest] at h; cases Option.some.inj h
                    exact Step.retFrameOk hcont heval hcalls hdest
      | .whl cond body =>
          simp only [step?, hcont] at h
          split at h
          · rename_i t heval; cases Option.some.inj h
            exact Step.whlEnterTrap hcont heval
          · rename_i v heval
            split at h
            · rename_i hzero; cases Option.some.inj h
              exact Step.whlEnterSkip hcont heval hzero
            · rename_i hnonzero
              cases hiz : isZero v with
              | true  => exact absurd hiz hnonzero
              | false => cases Option.some.inj h; exact Step.whlEnterLoop hcont heval hiz
      | .brk =>
          simp only [step?, hcont] at h
          split at h
          · rename_i k' hunwind; cases Option.some.inj h
            exact Step.brkUnwind hcont hunwind
          · simp at h
      | .block body =>
          simp only [step?, hcont] at h
          split at h
          · rename_i halloc; cases Option.some.inj h
            exact Step.blockOutOfMemory hcont halloc
          · rename_i m os ids halloc; cases Option.some.inj h
            exact Step.blockEnter hcont halloc
      | .obj name ty init =>
          simp only [step?, hcont] at h
          split at h
          · rename_i t hi; cases Option.some.inj h
            exact Step.objTrap hcont hi
          · rename_i m hi; cases Option.some.inj h
            exact Step.objOk hcont hi
      | .dowhile _ _ | .for_ _ _ _ _ | .switch _ _ =>
          simp only [step?, hcont] at h; simp at h

-- completeness: Step implies step? gives the same result
theorem step?_complete : ∀ c n, Step c n → step? c = some n := by
  intro c n h
  cases h with
  | stop hcont hcalls =>
      simp [step?, hcont, hcalls]
  | stopFrame hcont hcalls hdest =>
      simp [step?, hcont, hcalls, hdest]
  | stopFrameNoReturn hcont hcalls hdest =>
      simp [step?, hcont, hcalls, hdest]
  | seqEmpty hcont hpop =>
      rename_i k
      cases k with
      | stop    => simp [step?, hcont]
      | seq _ _ => simp [step?, hcont]
      | loop cond body k' _ => simp [seqCanPop] at hpop
      | scope _ _ => simp [seqCanPop] at hpop
  | scopeExit hcont =>
      simp [step?, hcont]
  | loopRetestTrap hcont heval =>
      simp [step?, hcont, heval]
  | loopRetestExit hcont heval hzero =>
      simp [step?, hcont, heval, hzero]
  | loopRetestLoop hcont heval hnonzero =>
      simp [step?, hcont, heval, hnonzero]
  | codeLoc hcont =>
      simp [step?, hcont]
  | declNone hcont =>
      simp [step?, hcont]
  | declTrap hcont hnc heval =>
      simp [step?, hcont, hnc, heval]
  | declOk hcont hnc heval =>
      simp [step?, hcont, hnc, heval]
  | callDeclUnknown hcont hfunc =>
      simp [step?, hcont, noncall, hfunc]
  | callDeclArgTrap hcont hfunc hargs =>
      simp [step?, hcont, noncall, hfunc, hargs]
  | callDecl hcont hfunc hargs =>
      simp [step?, hcont, noncall, hfunc, hargs]
  | assignScalarUnbound hcont hnc hub =>
      simp [step?, hcont, hnc, hub]
  | assignScalarTrap hcont hnc hb heval =>
      simp [step?, hcont, hnc, hb, heval]
  | assignScalar hcont hnc hb heval =>
      simp [step?, hcont, hnc, hb, heval]
  | callAssignUnbound hcont hub =>
      simp [step?, hcont, noncall, hub]
  | callAssignUnknown hcont hbound hfunc =>
      simp [step?, hcont, noncall, hbound, hfunc]
  | callAssignArgTrap hcont hbound hfunc hargs =>
      simp [step?, hcont, noncall, hbound, hfunc, hargs]
  | callAssign hcont hbound hfunc hargs =>
      simp [step?, hcont, noncall, hbound, hfunc, hargs]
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
  | assignDerefTrap hcont hs =>
      simp [step?, hcont, hs]
  | assignDeref hcont hs =>
      simp [step?, hcont, hs]
  | exprstmtTrap hcont hnc heval =>
      simp [step?, hcont, hnc, heval]
  | exprstmtOk hcont hnc heval =>
      simp [step?, hcont, hnc, heval]
  | callExprstmtUnknown hcont hfunc =>
      simp [step?, hcont, noncall, hfunc]
  | callExprstmtArgTrap hcont hfunc hargs =>
      simp [step?, hcont, noncall, hfunc, hargs]
  | callExprstmt hcont hfunc hargs =>
      simp [step?, hcont, noncall, hfunc, hargs]
  | iteTrap hcont heval =>
      simp [step?, hcont, heval]
  | iteFalse hcont heval hzero =>
      simp [step?, hcont, heval, hzero]
  | iteTrue hcont heval hnonzero =>
      simp [step?, hcont, heval, hnonzero]
  | retNone hcont hcalls =>
      simp [step?, hcont, hcalls]
  | retFrameNone hcont hcalls hdest =>
      simp [step?, hcont, hcalls, hdest]
  | retFrameNoReturn hcont hcalls hdest =>
      simp [step?, hcont, hcalls, hdest]
  | retTrap hcont heval =>
      simp [step?, hcont, heval]
  | retOk hcont heval hcalls =>
      simp [step?, hcont, heval, hcalls]
  | retFrameOk hcont heval hcalls hdest =>
      simp [step?, hcont, heval, hcalls, hdest]
  | retFrameVoid hcont heval hcalls hdest =>
      simp [step?, hcont, heval, hcalls, hdest]
  | whlEnterTrap hcont heval =>
      simp [step?, hcont, heval]
  | whlEnterSkip hcont heval hzero =>
      simp [step?, hcont, heval, hzero]
  | whlEnterLoop hcont heval hnonzero =>
      simp [step?, hcont, heval, hnonzero]
  | brkUnwind hcont hunwind =>
      simp [step?, hcont, hunwind]
  | blockEnter hcont halloc =>
      simp [step?, hcont, halloc]
  | blockOutOfMemory hcont halloc =>
      simp [step?, hcont, halloc]
  | objTrap hcont hi =>
      simp [step?, hcont, hi]
  | objOk hcont hi =>
      simp [step?, hcont, hi]

theorem step_iff : ∀ c n, step? c = some n ↔ Step c n :=
  fun c n => ⟨step?_sound c n, step?_complete c n⟩

theorem step_det : ∀ c n₁ n₂, Step c n₁ → Step c n₂ → n₁ = n₂ := by
  intro c n₁ n₂ h₁ h₂
  exact Option.some.inj ((step?_complete c n₁ h₁).symm.trans (step?_complete c n₂ h₂))

theorem halt_no_step : ∀ c o, step? c = some (.halt o) → ∀ c', ¬ Step c (.cont c') := by
  intro c o hhalt c' hcont
  have := step?_complete c (.cont c') hcont
  rw [hhalt] at this
  exact absurd this (by simp)

private inductive EnclosedBy : Cont → CExpr → List CStmt → Cont → Prop where
  | base (cond body k' loc) : EnclosedBy (.loop cond body k' loc) cond body k'
  | seq  {rest k cond body k'} :
      EnclosedBy k cond body k' → EnclosedBy (.seq rest k) cond body k'
  | scope {ids k cond body k'} :
      EnclosedBy k cond body k' → EnclosedBy (.scope ids k) cond body k'

theorem unwindToLoop_spec {k k' : Cont} :
    unwindToLoop k = some k' → ∃ cond body, EnclosedBy k cond body k' := by
  induction k with
  | stop =>
      simp [unwindToLoop]
  | loop cond body k'' _ _ =>
      simp only [unwindToLoop]
      intro h
      refine ⟨cond, body, ?_⟩
      have heq := Option.some.inj h
      rw [← heq]
      exact EnclosedBy.base cond body k'' _
  | seq rest k ih =>
      simp only [unwindToLoop]
      intro h
      obtain ⟨cond, body, henc⟩ := ih h
      exact ⟨cond, body, EnclosedBy.seq henc⟩
  | scope ids k ih =>
      simp only [unwindToLoop]
      intro h
      obtain ⟨cond, body, henc⟩ := ih h
      exact ⟨cond, body, EnclosedBy.scope henc⟩

/-- info: 'step?_sound' depends on axioms: [propext, Classical.choice, Quot.sound] -/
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
