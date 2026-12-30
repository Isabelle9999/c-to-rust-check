import CSemantics.Eval
import CSemantics.Types

-- noncall: true for any rhs that is NOT a call expression
def noncall : CExpr → Bool
  | .call _ _ | .callPtr _ _ => false
  | _         => true

-- seqCanPop: false for loop and scope frames; seq-empty must not fire at
-- loop-retest or scope exit
def seqCanPop : Kont → Bool
  | .loop _ _ _ _ => false
  | .scope _ _    => false
  | _             => true

-- unwindToLoop: skip seq and scope frames to find the nearest enclosing loop's exit continuation
def unwindToLoop : Kont → Option Kont
  | .stop           => none
  | .loop _ _ k' _ => some k'
  | .seq _ k        => unwindToLoop k
  | .scope _ k      => unwindToLoop k

-- blocks of the scope frames in k, up to the nearest loop frame (toLoop) or
-- to the end of the activation
def scopes (toLoop : Bool) : Kont → List BlockId
  | .stop         => []
  | .seq _ k      => scopes toLoop k
  | .loop _ _ k _ => if toLoop then [] else scopes toLoop k
  | .scope ids k  => ids ++ scopes toLoop k

-- the function running: the innermost call's callee, else the run's first
def curFn (c : Config) : String :=
  match c.calls with
  | fr :: _ => fr.callee
  | []      => c.entry

-- each scope frame's blocks, innermost first, to the end of the activation
def scopeFrames : Kont → List (List BlockId)
  | .stop         => []
  | .seq _ k      => scopeFrames k
  | .loop _ _ k _ => scopeFrames k
  | .scope ids k  => ids :: scopeFrames k

-- the position of the first statement p holds of, in statement order: at
-- each level the index of the statement holding it and whether through an
-- if's else arm; a codeLoc adds no level
mutual
def pathIn (p : CStmt → Bool) (s : CStmt) : Option (Bool × List (Nat × Bool)) :=
  if p s then some (false, []) else
  match s with
  | .codeLoc _ s        => pathIn p s
  | .block b | .whl _ b => (pathFrom p 0 b).map ((false, ·))
  | .ite _ t none       => (pathFrom p 0 t).map ((false, ·))
  | .ite _ t (some e)   =>
      match pathFrom p 0 t with
      | some q => some (false, q)
      | none   => (pathFrom p 0 e).map ((true, ·))
  | _                   => none

def pathFrom (p : CStmt → Bool) (i : Nat) : List CStmt → Option (List (Nat × Bool))
  | []      => none
  | s :: ss =>
      match pathIn p s with
      | some (e, q) => some ((i, e) :: q)
      | none        => pathFrom p (i + 1) ss
end

def pathTo (p : CStmt → Bool) (ss : List CStmt) : Option (List (Nat × Bool)) :=
  pathFrom p 0 ss

-- the continuation a run that reached the path's position in ss has: the
-- frames blockEnter (a block's from ids, outermost first), whlEnterLoop (at
-- loc, the nearest codeLoc above) and iteTrue/iteFalse push
def kontAt (ss : List CStmt) (k : Kont) (loc : Option Loc) (ids : List (List BlockId)) :
    List (Nat × Bool) → Option Kont
  | []           => none
  | [(i, _)]     => some (.seq (ss.drop i) k)
  | (i, e) :: p  =>
      match ss[i]? with
      | none   => none
      | some s =>
          let loc := match s with
            | .codeLoc l _ => some l
            | _            => loc
          match unLoc s, ids with
          | .block b, b0 :: bs => kontAt b (.scope b0 (.seq (ss.drop (i + 1)) k)) loc bs p
          | .whl c b, _        => kontAt b (.loop c b (.seq (ss.drop (i + 1)) k) loc) loc ids p
          | .ite _ t els, _    =>
              kontAt (if e then els.getD [] else t) (.seq (ss.drop (i + 1)) k) loc ids p
          | _, _               => none

-- the list, index and statement (codeLoc seen through) at each level of a path
def levels (ss : List CStmt) : List (Nat × Bool) → List (List CStmt × Nat × CStmt)
  | []          => []
  | (i, e) :: p =>
      match ss[i]?.map unLoc with
      | none   => []
      | some s =>
          let inner := match s, e with
            | .block b, _ | .whl _ b, _ => b
            | .ite _ t _, false         => t
            | .ite _ _ els, true        => els.getD []
            | _, _                      => []
          (ss, i, s) :: levels inner p

-- the scalars the statements declare directly
def declsIn (ss : List CStmt) : List String :=
  ss.filterMap fun s => match unLoc s with
    | .decl x _ _ => some x
    | _           => none

-- evalCallArgs: each argument's value bound to its parameter, or a Trap; an
-- array argument is its first element's address (C11 6.3.2.1p3, 6.7.6.3p7)
def evalCallArgs (mem : Mem) (env : Env) (params : List Param) (args : List CExpr)
    : Except Trap (Std.HashMap String (Option Value)) :=
  (params.zip args).foldlM (fun sc (p, e) =>
    match evalDet mem env e with
    | .error t => .error t
    | .ok v    => .ok (sc.insert p.name (.some v)))
  (∅ : Std.HashMap String (Option Value))

-- the memory es is evaluated in: the blocks es exposes, taken first, so a
-- statement sees its own exposures (TS 6010), to a fixed point, since an
-- exposure can be found only once another is taken (a load through a
-- pointer the same statement rebuilds)
def seen (mem : Mem) (env : Env) (es : List CExpr) : Mem :=
  expose mem (go mem mem.blocks.size)
where
  -- everything exposed after the passes; a pass that exposes nothing new is
  -- the last, and a growing one takes a block, so blocks.size passes do
  go (m : Mem) : Nat → List BlockId
  | 0     => m.exposed
  | k + 1 =>
      let m' := expose m (exposedBy m env es)
      if m'.exposed.length == m.exposed.length then m.exposed else go m' k

-- a struct or union value is stored as its bytes
def storeVal (mem : Mem) (p : Ptr) (v : Value) : Except Trap Mem :=
  match v with
  | .int ty n  => (store mem p (.int ty n)).mapError memTrap
  | .ptr _ q   => (store mem p (.ptr q)).mapError memTrap
  | .indet ty _ => (store mem p (.indet (chunkOfType ty))).mapError memTrap
  | .agg _ bs  => (storeBytes mem p bs).mapError memTrap
  | .flt dbl b => (store mem p (.int ⟨false, if dbl then .long_ else .int_⟩ b)).mapError memTrap

-- allocated storage takes its effective type from a store (C11 6.5p6), byte
-- by byte: the bytes it writes lose theirs, then each scalar of the stored
-- type (leavesAt) a store types gives each of its bytes its start and type,
-- so a character, a union and padding leave theirs untyped; the bytes it
-- does not reach keep their own. called in detection mode only, the one
-- that reads them (heapReadOk)
def recordEffTy (mem : Mem) (ty : CType) (p : Ptr) : Mem :=
  match p.prov with
  | none   => mem
  | some b =>
      if !mem.heaps.contains b then mem
      else
        let off := p.addr - (mem.blocks[b]?.map (·.base)).getD 0
        let ls := (leavesAt mem mem.layouts.size off ty).filter (typesBytes ·.2)
        let ts := (List.range (typeSize ty)).foldl (fun ts d => ts.erase (b, off + d)) mem.heapTys
        let ts := ls.foldl (fun ts (o, t) =>
          (List.range (typeSize t)).foldl (fun ts d => ts.insert (b, o + d) (o, t)) ts) ts
        { mem with heapTys := ts }

-- *pe = e: the pointer, then the value (C11 6.5.16p3 leaves the order open);
-- in detection mode the pointee type, and each struct pe is a member of
-- (designOk), must be one 6.5p7 allows for a declared object, while a store
-- into allocated storage gives it its type and is never refused (6.5p6)
def storeAt (mem : Mem) (env : Env) (pe e : CExpr) : Except Trap Mem := do
  let mem := seen mem env [pe, e]
  let pv ← evalExpr mem env pe
  let v ← evalExpr mem env e
  match pv with
  | .ptr ty p => do
      effTypeOk env.detect mem ty p
      if env.detect then designOk mem env pe
      let m ← storeVal mem p v
      return if env.detect then recordEffTy m ty p else m
  -- D5: the address of a store
  | .indet _ o => throw o.trap
  | _        => throw (.notCore "deref")

-- p->f = e for a bit-field f (C11 6.5.16.1p2): p as the read checks it
-- (designOk's member check, the struct its own member),
-- then the value, 0 or 1 for _Bool, else modulo 2^width, so a value a signed
-- field cannot hold wraps as gcc gives (6.3.1.3p3), an indeterminate one 0;
-- the field's bits replaced in its bytes, a never-written byte's other bits
-- taken as 0, and stored whole, so a read-only block traps. a bit-field is
-- no object (6.5p6): no effective type recorded
def storeBits (mem : Mem) (env : Env) (p : CExpr) (off shift width : Nat) (ty : CType) (e : CExpr) :
    Except Trap Mem := do
  let mem := seen mem env [p, e]
  match ← evalExpr mem env p with
  | .ptr sty q => do
      arrayAt mem sty q
      effTypeOk env.detect mem sty q (some (0, sty))
      if env.detect then designOk mem env p
      let v ← evalExpr mem env e
      let fq : Ptr := ⟨q.addr + off, q.prov⟩
      let old ← (loadBytes mem fq ((shift + width + 7) / 8)).mapError memTrap
      (storeBytes mem fq (setBits old.toArray 0 shift width (fieldBits ty width v)).toList).mapError memTrap
  | .indet _ o => throw o.trap
  | _        => throw (.notCore "bitfield")

-- b[i] = e: the element's address (D8: i below b's length), then the value
def storeIndex (mem : Mem) (env : Env) (b i e : CExpr) : Except Trap Mem := do
  let mem := seen mem env [b, i, e]
  let (p, ty, len, n) ← evalArr mem env b
  let q ← elemPtr n p ty len (← evalExpr mem env i) false
  let v ← evalExpr mem env e
  effTypeOk env.detect mem ty q
  if env.detect then designOk mem env b
  let m ← storeVal mem q v
  return if env.detect then recordEffTy m ty q else m

-- an obj statement: store the initializer in the object's block, then a
-- const object turns read-only (D1); without one, its bytes indeterminate,
-- as allocated, also when a backward goto reaches it again (C11 6.2.4p6).
-- An object of a loop's condition is set on each pass, a const one too
-- (C11 6.5.2.5p15)
def initObj (mem : Mem) (env : Env) (x : String) (ty : CType) (init : Option CExpr) :
    Except Trap Mem := do
  let b ← match env.objs[x]? with
    | .some (_, b) => pure b
    | .none        => throw (.unboundVar x)
  let m ← match init with
    | .none   => pure (setUndef (if topConst ty then setWritable mem b else mem) b)
    | .some e => do
      let mem := seen mem env [e]
      let v ← evalExpr mem env e
      storeVal (if topConst ty then setWritable mem b else mem) (objPtr mem b) v
  return if topConst ty then setReadOnly m b else m

-- one block per object, sized and aligned by its type, each name bound to
-- its block and its declared type recorded as the block's effective type
-- (C11 6.5p6); none: the allocator ran out of addresses, or an object is
-- over 16 MiB, beyond any native stack
def maxObj : Nat := 2 ^ 24

def allocObjs (m : Mem) (os : Std.HashMap String (CType × BlockId)) :
    List (String × CType) → Option (Mem × Std.HashMap String (CType × BlockId) × List BlockId)
  | [] => some (m, os, [])
  | (n, ty) :: rest =>
      match if typeSize ty > maxObj then none else alloc m (typeSize ty) (objAlign ty) with
      | none         => none
      | some (m1, b) =>
          match allocObjs (setEffTy m1 b 0 ty) (os.insert n (ty, b)) rest with
          | none                => none
          | some (m2, os2, ids) => some (m2, os2, b :: ids)

def freeAll (m : Mem) (ids : List BlockId) : Mem :=
  ids.foldl (fun m b => (free m b).getD m) m

-- goto l (C11 6.8.6.1), the n-th of the function: the label's position by a
-- search of the function's body; the blocks enclosing both ends keep their
-- objects, the ones it leaves end and the ones it enters start them
-- indeterminate (6.2.4p6, 6.8p3); a scalar whose declaration it passes in
-- a list it enters has no value, and in one both ends share keeps the value
-- it has, none if not bound yet; a const object whose declaration it
-- passes is read-only, as initObj leaves it (D1)
def jump (c : Config) (l : String) (n : Nat) (k : Kont) : Except Outcome (Kont × Env × Mem) :=
  let f := curFn c
  match c.funcs[f]? with
  | none    => .error (.trapped (.unknownFunction f))
  | some cf =>
  match pathTo (· == .label l) cf.body, pathTo (· == .goto l n) cf.body with
  | some pl, some pg =>
      let d := ((pl.zip pg).takeWhile fun (a, b) => a == b).length
      let lv := levels cf.body pl
      -- frames of the blocks enclosing both ends
      let nk := ((lv.take d).filter fun (_, _, s) => s matches .block _).length
      let fs := scopeFrames k
      let mem := (fs.take (fs.length - nk)).foldl freeAll c.mem
      let entered := (lv.drop d).filterMap fun (_, _, s) => match s with
        | .block b => some b
        | _        => none
      let r := entered.foldl (fun r b => r.bind fun (m, os, acc) =>
        (allocObjs m os (blockObjs b)).map fun (m, os, ids) => (m, os, acc ++ [ids]))
        (some (mem, c.env.objs, []))
      match r with
      | none => .error .outOfMemory
      | some (m, os, nids) =>
          -- at level d the statements between a goto and the label after
          -- it, and below, those before the label's position
          let pd := match lv[d]?, pg[d]? with
            | some (ss, i, _), some (j, _) => if j < i then (ss.drop (j + 1)).take (i - j - 1) else []
            | _, _ => []
          let pe := (lv.drop (d + 1)).map fun (ss, i, _) => ss.take i
          let sc := (declsIn pd).foldl (fun sc x => if sc.contains x then sc else sc.insert x none) c.env.scalars
          let env := { c.env with objs := os, scalars := (pe.flatMap declsIn).foldl (fun sc x => sc.insert x none) sc }
          -- passed const objects
          let m := (pd :: pe).flatMap blockObjs |>.foldl (fun m (x, _) => match os[x]? with
            | some (ty, b) => if topConst ty then setReadOnly m b else m
            | none         => m) m
          match kontAt cf.body .stop none ((fs.drop (fs.length - nk)).reverse ++ nids) pl with
          | none    => .error (.trapped (.unknownLabel l))
          | some k' => .ok (k', env, m)
  | _, _ => .error (.trapped (.unknownLabel l))

-- a block of n bytes, or none for a request this allocator cannot meet: one
-- over the object limit on its own or together with the live heap
-- (Mem.heapLive, which heapAlloc and heapFree keep, so a run's allocations
-- cost no more than their own), or one it has no addresses left for (C11
-- 7.22.3 lets any allocation fail)
def heapNew (m : Mem) (loc : Option Loc) (n : Nat) : Mem × Option BlockId :=
  if n > maxObj || m.heapLive + n > maxObj then (m, none)
  else match heapAlloc m n loc with
    | none         => (m, none)
    | some (m', b) => (m', some b)

-- the value a call gives: the block's address, or the null pointer (7.22.3)
def heapPtr (m : Mem) (b? : Option BlockId) : Value :=
  match b? with
  | none   => .ptr (.void false) ⟨0, none⟩
  | some b => .ptr (.void false) (objPtr m b)

-- the live allocated block a pointer passed to free or realloc names
-- (7.22.3.3, 7.22.3.5): a pointer no allocation returned, an interior one, or one with
-- no provenance is invalidFree; a block already deallocated is doubleFree,
-- also through an address with no provenance, since a freed block is not
-- exposed and so an address rebuilt from an integer finds none (synth)
def heapBlock (m : Mem) (p : Ptr) : Except Trap BlockId := do
  let some b := p.prov
    | if m.heaps.keys.any (fun b => (objPtr m b).addr == p.addr && m.blocks[b]?.any (!·.live))
      then throw .doubleFree else throw .invalidFree
  if !m.heaps.contains b then throw .invalidFree
  if (objPtr m b).addr != p.addr then throw .invalidFree
  if !(m.blocks[b]?.any (·.live)) then throw .doubleFree
  return b

-- the function a call through a pointer calls (C11 6.5.2.2p1): the
-- callee's value, determinate (D5); a null one is nullDeref, as fp(x) is
-- (*fp)(x); one at no function's own address, or at a function whose type
-- the pointee is not compatible with, is badFnCall (6.3.2.3p8). enums are
-- resolved before a run, so one enum for another is not trapped. a library
-- function's type is its prototype's (libFnType?), its call the step a
-- call by name takes
def fnOf (c : Config) (fe : CExpr) : Except Trap String := do
  let .ptr pt p ← evalDet (seen c.mem c.env [fe]) c.env fe | throw (.notCore "callptr")
  if p.addr == 0 then throw .nullDeref
  let some b := p.prov | throw .badFnCall
  let some f := c.fns[b]? | throw .badFnCall
  if (objPtr c.mem b).addr != p.addr then throw .badFnCall
  let some t := (c.funcs[f]?.map fnType) <|> libFnType? f | throw (.unknownFunction f)
  if !compatible [] pt t then throw .badFnCall
  return f

-- the bytes left in p's block from p
def bytesLeft (mem : Mem) (p : Ptr) : Nat :=
  match p.prov.bind (mem.blocks[·]?) with
  | some blk => blk.base + blk.size - p.addr
  | none     => 0

-- an access a library function makes through a pointer argument
-- (7.1.4p1): in detection mode a null one is nullArg and one past the
-- array arrayArg; any other trap, and in defined mode every one, the
-- access's own
def argTrap (det : Bool) : Trap → Trap
  | .nullDeref => if det then .nullArg else .nullDeref
  | .oobDeref  => if det then .arrayArg else .oobDeref
  | t          => t

-- the string at p (7.1.1p1), each byte a load of an unsigned char
-- (7.24.1p3), to its null: a null p is nullDeref, a byte past the block
-- oobDeref, a never-written one indetUse, each through argTrap where a
-- library call reads it; n the bytes left in the block
def strAt (det : Bool) (mem : Mem) (p : Ptr) : Nat → Except Trap (List UInt8)
  | 0 => do
      let _ ← loadVal det mem (.scalar ⟨false, .char_⟩ false) p
      throw .oobDeref
  | n + 1 => do
      match ← loadVal det mem (.scalar ⟨false, .char_⟩ false) p with
      | .int _ 0   => return []
      | .int _ v   => return UInt8.ofNat v.toNat :: (← strAt det mem ⟨p.addr + 1, p.prov⟩ n)
      | .indet _ o => throw o.trap
      | _          => throw (.notCore "string")

-- strAt to at most k bytes (7.21.6.1p8, s with a precision): to a null
-- or k bytes, none read past them
def strUpTo (det : Bool) (mem : Mem) (p : Ptr) : Nat → Nat → Except Trap (List UInt8)
  | _, 0 => pure []
  | 0, _ + 1 => do
      let _ ← loadVal det mem (.scalar ⟨false, .char_⟩ false) p
      throw .oobDeref
  | n + 1, k + 1 => do
      match ← loadVal det mem (.scalar ⟨false, .char_⟩ false) p with
      | .int _ 0   => return []
      | .int _ v   => return UInt8.ofNat v.toNat :: (← strUpTo det mem ⟨p.addr + 1, p.prov⟩ n k)
      | .indet _ o => throw o.trap
      | _          => throw (.notCore "string")

-- the bytes stored at p and on, each as an unsigned char, as a store by
-- the program (storeAt): one past the array is oobDeref
def storeChars (det : Bool) (mem : Mem) (p : Ptr) : List UInt8 → Except Trap Mem
  | [] => pure mem
  | b :: bs => do
      let m ← (store mem p (.int ⟨false, .char_⟩ b.toNat)).mapError memTrap
      let m := if det then recordEffTy m (.scalar ⟨false, .char_⟩ false) p else m
      storeChars det m ⟨p.addr + 1, p.prov⟩ bs

-- the bytes strUpTo reads for k: the string and its null, or k bytes
-- when they came first
def upToLen (bs : List UInt8) (k : Nat) : Nat :=
  if bs.length < k then bs.length + 1 else k

-- the effective types n bytes copied from s give d's (6.5p6, third
-- sentence), as realloc keeps them: the records wholly inside the bytes
-- read, each byte's (heapTys) for allocated storage, each scalar's of the
-- declared type (leavesAt over Mem.effTys) for a declared object, shifted
-- to d and written as recordEffTy writes them, the bytes copied losing
-- their own first, when d's block is allocated; a declared d keeps its
-- declared type
def copyTys (mem : Mem) (d s : Ptr) (n : Nat) : Mem :=
  match d.prov, s.prov with
  | some db, some sb =>
      if !mem.heaps.contains db then mem
      else
        let doff := d.addr - (mem.blocks[db]?.map (·.base)).getD 0
        let soff := s.addr - (mem.blocks[sb]?.map (·.base)).getD 0
        let inside (o : Nat) (t : CType) := soff ≤ o && o + typeSize t ≤ soff + n
        -- each byte's offset, its record's start, its type, from s
        let rs : List (Nat × Nat × CType) :=
          if mem.heaps.contains sb then
            (List.range n).filterMap fun i =>
              (mem.heapTys[(sb, soff + i)]?).filter (fun (o, t) => inside o t) |>.map
                fun (o, t) => (i, o - soff, t)
          else
            (((mem.effTys.getD sb []).flatMap fun (o, t) => leavesAt mem mem.layouts.size o t).filter
              fun (o, t) => typesBytes t && inside o t).flatMap fun (o, t) =>
                (List.range (typeSize t)).map fun i => (o - soff + i, o - soff, t)
        let ts := (List.range n).foldl (fun ts i => ts.erase (db, doff + i)) mem.heapTys
        { mem with heapTys := rs.foldl (fun ts (i, o, t) => ts.insert (db, doff + i) (doff + o, t)) ts }
  | _, _ => mem

-- a call to one of C11 7.22.3's four functions, the library's null
-- check, or one of 7.24's copying functions: each argument by evalDet,
-- left to right (D5), then the memory the call leaves and the value it
-- gives, or the trap free and realloc raise. a zero size is a block of no
-- bytes at its own address, which the bounds check makes a trap to
-- dereference; realloc keeps the old block's own cells, so a pointer
-- fragment keeps its provenance and a never-written byte stays
-- indeterminate, and the effective types of the bytes it kept (6.5p6)
def heapCall (mem : Mem) (env : Env) (loc : Option Loc) (h : HeapFn) (args : List CExpr)
    : Except Trap (Mem × Option Value) := do
  let vs ← args.mapM (evalDet mem env)
  -- a copy's checks: a null argument (7.1.4p1) in detection mode, and two
  -- byte ranges of one block that intersect, an empty one none
  let nn (ps : List Ptr) : Except Trap Unit :=
    if env.detect && ps.any (·.addr == 0) then throw .nullArg else pure ()
  let ovl (p : Ptr) (m : Nat) (q : Ptr) (n : Nat) : Bool :=
    p.prov.isSome && p.prov == q.prov && 0 < m && 0 < n && overlaps (.inr (p.addr, m)) (.inr (q.addr, n))
  -- a copy's accesses through its arguments
  let arg := argTrap env.detect
  let vp (p : Ptr) : Option Value := some (.ptr (.void false) p)
  let cp (p : Ptr) : Option Value := some (.ptr (.scalar mkCharType false) p)
  match h, vs with
  | .malloc, [n] =>
      let (m, b?) := heapNew mem loc (toInt n).toNat
      return (m, some (heapPtr m b?))
  -- 7.22.3.2: a product past unsigned long is a request no allocator meets
  | .calloc, [n, s] =>
      let cnt := toInt n * toInt s
      if cnt > x86_64.size.maxVal x86_64 then return (mem, some (heapPtr mem none))
      let (m, b?) := heapNew mem loc cnt.toNat
      match b? with
      | none   => return (m, some (heapPtr m none))
      | some b =>
          let m ← (storeBytes m (objPtr m b) (List.replicate cnt.toNat (.byte 0))).mapError memTrap
          return (m, some (heapPtr m (some b)))
  | .realloc, [pv, nv] =>
      let .ptr _ q := pv | throw (.notCore "heap-arg")
      let n := (toInt nv).toNat
      -- a null pointer is malloc; a zero size frees and gives null (7.22.3.5)
      if q.addr == 0 then
        let (m, b?) := heapNew mem loc n
        return (m, some (heapPtr m b?))
      let b ← heapBlock mem q
      if n == 0 then
        return (heapFree mem b, some (heapPtr mem none))
      let some blk := mem.blocks[b]? | throw .invalidFree
      let copy := min blk.size n
      let cells := getBytes blk.bytes 0 copy
      -- the records wholly inside the kept bytes; one across the cut
      -- leaves its kept bytes untyped
      let kept := (List.range copy).filterMap fun d =>
        (mem.heapTys[(b, d)]?).filter (fun (s, t) => s + typeSize t ≤ copy) |>.map (d, ·)
      -- the ranges realloc added (7.22.3.5): the old block's, cut to the
      -- bytes kept, then the bytes past the old block
      let added := (mem.grown.getD b []).filterMap (fun (s, e) =>
        if s < copy then some (s, min e copy) else none) ++
        (if copy < n then [(copy, n)] else [])
      -- the old block's bytes leave the live total before the new block is
      -- asked for, so the limit is over the new block alone; the old block
      -- is left alone when the new one cannot be had
      match heapNew (heapFree mem b) loc n with
      | (_, none)     => return (mem, some (heapPtr mem none))
      | (m, some b2) =>
          let m ← if copy == 0 then pure m
                  else (storeBytes m (objPtr m b2) cells).mapError memTrap
          let m := { m with heapTys := kept.foldl (fun ts (d, r) => ts.insert (b2, d) r) m.heapTys,
                            grown := if added.isEmpty then m.grown else m.grown.insert b2 added }
          return (m, some (heapPtr m (some b2)))
  | .free_, [pv] =>
      let .ptr _ q := pv | throw (.notCore "heap-arg")
      -- free(0) does nothing (7.22.3.3p2)
      if q.addr == 0 then return (mem, none)
      let b ← heapBlock mem q
      return (heapFree mem b, none)
  -- the library's check (7.1.4p1): null traps in detection mode, and
  -- otherwise does nothing
  | .libNonnull, [pv] =>
      let .ptr _ q := pv | throw (.notCore "heap-arg")
      if q.addr == 0 && env.detect then throw .nullArg
      return (mem, none)
  -- the library's character check (7.4p1): neither EOF nor an unsigned
  -- char value traps in detection mode, and otherwise does nothing
  | .libCtype, [cv] =>
      let c := toInt cv
      if c != -1 && (c < 0 || c > 255) && env.detect then throw .ctypeArg
      return (mem, none)
  -- the library's check of a conversion's int result (7.22.1p1): a value
  -- int cannot represent traps in detection mode, and otherwise is reduced
  -- to int, as glibc's (int)strtol
  | .libInt, [lv] =>
      let v := toInt lv
      let t : IntType := ⟨true, .int_⟩
      if (v < t.minVal x86_64 || v > t.maxVal x86_64) && env.detect then throw .convRange
      return (mem, some (mkVal t v))
  -- 7.24.2.1, 7.24.2.2: n bytes of s2 stored at s1 as they are, so a
  -- pointer fragment keeps its provenance and a never-written byte stays
  -- indeterminate, and in detection mode their effective types (copyTys);
  -- n = 0 copies nothing (7.24.1p2); memcpy's overlap traps (7.24.2.1p2)
  | .memcpy, [.ptr _ d, .ptr _ s, nv] | .memmove, [.ptr _ d, .ptr _ s, nv] =>
      nn [d, s]
      let n := (toInt nv).toNat
      if n == 0 then return (mem, vp d)
      if h == .memcpy && ovl d n s n then throw .overlap
      let cells ← (loadBytes mem s n).mapError (arg ∘ memTrap)
      let m ← (storeBytes mem d cells).mapError (arg ∘ memTrap)
      return (if env.detect then copyTys m d s n else m, vp d)
  -- 7.24.6.1: n bytes of (unsigned char)c, each as a character store;
  -- at most one past the block, the first store that fails
  | .memset, [.ptr _ d, cv, nv] =>
      nn [d]
      let n := (toInt nv).toNat
      if n == 0 then return (mem, vp d)
      let k := min n (bytesLeft mem d + 1)
      return (← (storeChars env.detect mem d (List.replicate k (UInt8.ofNat (toInt cv % 256).toNat))).mapError arg, vp d)
  -- 7.24.2.3: the string at s2 and its null
  | .strcpy, [.ptr _ d, .ptr _ s] =>
      nn [d, s]
      let bs ← (strAt env.detect mem s (bytesLeft mem s)).mapError arg
      if ovl d (bs.length + 1) s (bs.length + 1) then throw .overlap
      return (← (storeChars env.detect mem d (bs ++ [0])).mapError arg, cp d)
  -- 7.24.2.4: at most n bytes of s2, then nulls to n (p3), so no null when
  -- s2 has n bytes before its own; the nulls at most to one past the block
  | .strncpy, [.ptr _ d, .ptr _ s, nv] =>
      nn [d, s]
      let n := (toInt nv).toNat
      if n == 0 then return (mem, cp d)
      let bs ← (strUpTo env.detect mem s (bytesLeft mem s) n).mapError arg
      if ovl d n s (upToLen bs n) then throw .overlap
      return (← (storeChars env.detect mem d (bs ++ List.replicate (min n (bytesLeft mem d + 1) - bs.length) 0)).mapError arg, cp d)
  -- 7.24.3.1: s2 and its null over the null of s1's string
  | .strcat, [.ptr _ d, .ptr _ s] =>
      nn [d, s]
      let ds ← (strAt env.detect mem d (bytesLeft mem d)).mapError arg
      let ss ← (strAt env.detect mem s (bytesLeft mem s)).mapError arg
      if ovl d (ds.length + ss.length + 1) s (ss.length + 1) then throw .overlap
      return (← (storeChars env.detect mem ⟨d.addr + ds.length, d.prov⟩ (ss ++ [0])).mapError arg, cp d)
  -- 7.24.3.2: at most n bytes of s2 and a null there (p2)
  | .strncat, [.ptr _ d, .ptr _ s, nv] =>
      nn [d, s]
      let n := (toInt nv).toNat
      let ds ← (strAt env.detect mem d (bytesLeft mem d)).mapError arg
      let ss ← (strUpTo env.detect mem s (bytesLeft mem s) n).mapError arg
      if ovl d (ds.length + ss.length + 1) s (upToLen ss n) then throw .overlap
      return (← (storeChars env.detect mem ⟨d.addr + ds.length, d.prov⟩ (ss ++ [0])).mapError arg, cp d)
  -- an arity validate rejects (ArityMismatch)
  | _, _ => throw (.notCore "heap-args")

-- the stream a FILE * argument is (7.21.1p3): a pointer to one of the
-- three streams' blocks, at its own address; any other, null too, is
-- badStream (7.1.4p1)
def streamOf (mem : Mem) (files : Std.HashMap BlockId Nat) : Value → Except Trap Nat
  | .ptr _ ⟨a, some b⟩ =>
      match files[b]? with
      | some n => if (objPtr mem b).addr == a then .ok n else .error .badStream
      | none   => .error .badStream
  | _ => .error .badStream

-- C11 7.21.6.1p3-p9: the bytes the format at fv writes with the arguments
-- vs after it (Spec.fmt), and each %s string's bytes read, its address
-- and length; the format by strAt and parsePrintf. each conversion takes
-- its * width, * precision, then its value, left to right; a negative *
-- width is - and its magnitude, a negative * precision none (p5). an
-- integer for a conversion's counterpart (7.16.1.1p2) not representable
-- in its type traps fmtArg in detection mode, else is reduced to it, as
-- va_arg reads it. %s of a null pointer is nullDeref, nullArg through
-- argTrap at the call; with a precision it reads at most that many bytes
-- (p8). a width, or an integer or floating conversion's precision, past
-- the 16 MiB object limit (maxObj) ends the call at the memory limit
-- before its bytes are built, and so does the call's output, counted as
-- it is built, past that limit (D2)
def printfOut (det : Bool) (mem : Mem) (fv : Value) (vs : List Value) :
    Except Outcome (List UInt8 × List (Nat × Nat)) := do
  let .ptr _ fp := fv | throw (.trapped (.notCore "io-arg"))
  match parsePrintf (← (strAt det mem fp (bytesLeft mem fp)).mapError .trapped) with
  | .ok ps => go 0 ps vs
  -- checkFormat parsed it first
  | .error _ => throw (.trapped (.notCore "format"))
where
  num (t : IntType) : Value → Except Outcome Int
    | .int _ v =>
        if v < t.minVal x86_64 || v > t.maxVal x86_64 then
          if det then throw (.trapped .fmtArg) else pure (mkVal t v).toIntVal
        else pure v
    | _ => throw (.trapped (.notCore "io-arg"))
  conv (s : Spec) (as : List Value) : Except Outcome (List UInt8 × List (Nat × Nat)) := do
    let int : IntType := ⟨true, .int_⟩
    let (w, left, as) ← match s.width, as with
      | .star, a :: as => do let v ← num int a; pure (v.natAbs, s.minus || v < 0, as)
      | .lit n, as => pure (n, s.minus, as)
      | _, as => pure (0, s.minus, as)
    let (prec, as) ← match s.prec, as with
      | .star, a :: as => do let v ← num int a; pure (if v < 0 then none else some v.toNat, as)
      | .lit n, as => pure (some n, as)
      | _, as => pure (none, as)
    let (a, rs) ← match s.conv, as with
      | '%', _ => return ([37], [])
      | 's', [.ptr _ p] =>
          if p.addr == 0 then throw (.trapped .nullDeref)
          else do
            let bs ← (match prec with
              | some k => strUpTo det mem p (bytesLeft mem p) k
              | none   => strAt det mem p (bytesLeft mem p)).mapError .trapped
            -- the null too, unless the precision's bytes came first
            let n := if prec == some bs.length then bs.length else bs.length + 1
            pure (PArg.str bs, [(p.addr, n)])
      | 'p', [.ptr _ p] => pure (.ptr p.addr, [])
      | _, [.flt true b] => pure (.flt b, [])
      | _, [a] => do pure (.int (← num s.argType a), [])
      | _, _ => throw (.trapped (.notCore "io-args"))
    if w > maxObj || ("diuoxXfFeEgGaA".contains s.conv && prec.getD 0 > maxObj) then throw .outOfMemory
    pure (s.fmt w left prec a, rs)
  -- n: the call's bytes so far
  go (n : Nat) : List Piece → List Value → Except Outcome (List UInt8 × List (Nat × Nat))
    | [], _ => pure ([], [])
    | .lit b :: ps, vs => do
        if n + 1 > maxObj then throw .outOfMemory
        let (o, r) ← go (n + 1) ps vs
        pure (b :: o, r)
    | .spec s :: ps, vs => do
        let k := s.wants.length
        let (o, r) ← conv s (vs.take k)
        if n + o.length > maxObj then throw .outOfMemory
        let (o', r') ← go (n + o.length) ps (vs.drop k)
        pure (o ++ o', r ++ r')

-- C11 7.21.6.2: the format at fv, by strAt and parseScanf, over the input
-- bytes inp (scan): the bytes consumed, the stores, the result and what
-- errno is set to, if it is
def scanIn (det : Bool) (mem : Mem) (fv : Value) (inp : List UInt8) :
    Except Trap (Nat × List Asg × Int × Option Int) := do
  let .ptr _ fp := fv | throw (.notCore "io-arg")
  match parseScanf (← strAt det mem fp (bytesLeft mem fp)) with
  | .ok ds => pure (scan ds inp)
  -- checkFormat parsed it first
  | .error _ => throw (.notCore "format")

-- v in errno where the program links it (7.5p3)
def setErrno (mem : Mem) (statics : Std.HashMap String (CType × BlockId)) (v : Int) : Except Trap Mem :=
  match statics["errno"]? with
  | some (_, b) => (store mem (objPtr mem b) (.int ⟨true, .int_⟩ v)).mapError memTrap
  | none => pure mem

-- scanIn, then each store through its pointer in vs, in order (p10): an
-- integer at the pointee's type by store, a value 64 bits, the
-- conversion's type or the object's cannot hold, or an object of the
-- conversion's other signedness (p12), scanRange in detection mode, else
-- as glibc stores it, reduced to the object's width; a type the
-- object's effective type refuses aliasViolation there, by effTypeOk as
-- storeAt; a floating value by storeVal, checked so too, no trap when out
-- of range; c's, s's and ['s bytes by storeChars. then errno, when scanIn
-- sets it. the memory, the bytes consumed, the result
def scanCall (det : Bool) (mem : Mem) (statics : Std.HashMap String (CType × BlockId)) (fv : Value)
    (inp : List UInt8) (vs : List Value) : Except Trap (Mem × Nat × Int) := do
  let (n, st, r, e) ← scanIn det mem fv inp
  let m ← go mem st vs
  return (← e.elim (pure m) (setErrno m statics), n, r)
where
  go (mem : Mem) : List Asg → List Value → Except Trap Mem
    | [], _ => pure mem
    | .int v ct ok _ :: as, .ptr t p :: vs => do
        let .scalar it _ := t | throw (.notCore "io-arg")
        if det && !(ok && it.signed == ct.signed && it.minVal x86_64 ≤ v && v ≤ it.maxVal x86_64) then
          throw .scanRange
        effTypeOk det mem t p
        let m ← (store mem p (.int it (mkVal it v).toIntVal)).mapError memTrap
        go (if det then recordEffTy m t p else m) as vs
    | .flt dbl b _ :: as, .ptr t p :: vs => do
        effTypeOk det mem t p
        let m ← storeVal mem p (.flt dbl b)
        go (if det then recordEffTy m t p else m) as vs
    | .chars bs :: as, .ptr _ p :: vs => do go (← storeChars det mem p bs) as vs
    | _, _ => throw (.notCore "io-args")

-- bytes written to stream n: 1 stdout, 2 stderr
def IOState.put (io : IOState) (n : Nat) (bs : List UInt8) : IOState :=
  if n == 1 then { io with outRev := bs.reverse ++ io.outRev }
  else if n == 2 then { io with errRev := bs.reverse ++ io.errRev }
  else io

-- 7.21.6.1p14: the value printf's family gives for n bytes; past INT_MAX
-- -1, and EOVERFLOW (75) in errno where the program links it, as glibc's
def printfRes (mem : Mem) (statics : Std.HashMap String (CType × BlockId)) (n : Nat) :
    Except Trap (Mem × Value) := do
  let int : IntType := ⟨true, .int_⟩
  if n ≤ 2147483647 then return (mem, .int int n)
  return (← setErrno mem statics 75, .int int (-1))

-- C11 7.22.1.3p2: what strtod (strtof when not dbl) makes of the string at
-- p, read by strAt to its null (7.1.4p1): the bytes read, the end's
-- offset, the value's bits and whether out of range; nothing converted is
-- 0, the end at the start (p7, p10)
def strtodIn (det : Bool) (mem : Mem) (dbl : Bool) (p : Ptr) : Except Trap (Nat × Nat × Nat × Bool) := do
  let bs ← strAt det mem p (bytesLeft mem p)
  let w := (bs.takeWhile fun b => isWs (Char.ofNat b.toNat)).length
  match fltItem dbl (bs.drop w) with
  | some (n, b, r) => return (bs.length + 1, w + n, b, r)
  | none           => return (bs.length + 1, 0, 0, false)

-- strtodIn, then ERANGE (34) in errno when out of range (p10), and the end,
-- the string's provenance kept, at a non-null q (p5) as bytes, no lvalue's
-- type, as strtol's; allocated storage takes char *
def strtodCall (det : Bool) (mem : Mem) (statics : Std.HashMap String (CType × BlockId)) (dbl : Bool)
    (p q : Ptr) : Except Trap (Mem × Value) := do
  let (_, n, b, r) ← strtodIn det mem dbl p
  let m ← if r then setErrno mem statics 34 else pure mem
  if q.addr == 0 then return (m, .flt dbl b)
  let m ← (storeBytes m q (encode (.ptr ⟨p.addr + n, p.prov⟩))).mapError memTrap
  return (if det then recordEffTy m (.ptr (.scalar mkCharType false) false) q else m, .flt dbl b)

-- what 7.12's g makes of its arguments: its value, of g's type, and whether
-- it is a domain error (7.12.1p2), which glibc reports in errno for sqrt,
-- fmod, sqrtf and fmodf, a NaN of none, and never for fma or fmaf; none for
-- any other function
def mathVal (g : IoFn) (vs : List Value) : Option (Value × Bool) :=
  let val (dbl : Bool) (r : Nat) (e : Bool) : Option (Value × Bool) := some (.flt dbl r, e)
  let dom (dbl : Bool) (r : Nat) (nan : Bool) := val dbl r (fltNaN dbl r && !nan)
  match g, vs with
  | .fabs,  [.flt true x] => val true (mathAbs true x) false
  | .floor, [.flt true x] => val true (mathFloor true x) false
  | .ceil,  [.flt true x] => val true (mathCeil true x) false
  | .trunc, [.flt true x] => val true (mathTrunc true x) false
  | .round, [.flt true x] => val true (mathRound true x) false
  | .fma,   [.flt true x, .flt true y, .flt true z] => val true (mathFma true x y z) false
  | .sqrt,  [.flt true x] => dom true (mathSqrt true x) (fltNaN true x)
  | .fmod,  [.flt true x, .flt true y] =>
      dom true (mathMod true x y) (fltNaN true x || fltNaN true y)
  | .fabsf,  [.flt false x] => val false (mathAbs false x) false
  | .floorf, [.flt false x] => val false (mathFloor false x) false
  | .ceilf,  [.flt false x] => val false (mathCeil false x) false
  | .truncf, [.flt false x] => val false (mathTrunc false x) false
  | .roundf, [.flt false x] => val false (mathRound false x) false
  | .fmaf,   [.flt false x, .flt false y, .flt false z] => val false (mathFma false x y z) false
  | .sqrtf,  [.flt false x] => dom false (mathSqrt false x) (fltNaN false x)
  | .fmodf,  [.flt false x, .flt false y] =>
      dom false (mathMod false x y) (fltNaN false x || fltNaN false y)
  | _, _ => none

-- the next byte of stdin as unsigned char converted to int, or EOF at the
-- end (7.21.7.1p2-3)
def IOState.next (io : IOState) : Int × IOState :=
  match io.stdin with
  | b :: bs => (b.toNat, { io with stdin := bs })
  | []      => (-1, io)

-- at most n bytes of stdin, through the first newline (7.21.7.2p2)
def IOState.line (io : IOState) (n : Nat) : List UInt8 :=
  let bs := io.stdin.take n
  match bs.findIdx? (· == 10) with
  | some i => bs.take (i + 1)
  | none   => bs

-- a call to one of C11 7.21.7's functions on the three standard streams:
-- each argument by evalDet, left to right (D5), then the memory, streams
-- and value the call gives, or its trap. putchar, fputc and putc write
-- (unsigned char)c and give it (7.21.7.3p2, 7.21.7.8p2, 7.21.7.9p2); puts
-- writes the string and a newline to stdout (7.21.7.9p2), giving its
-- length + 1 up to INT_MAX, and fputs the string (7.21.7.4p2), giving 1,
-- as glibc does; a write to stdin gives EOF and writes nothing, but
-- fputs of an empty string 1, as glibc's. getchar,
-- getc and fgetc read stdin's next byte (7.21.7.1p2), and on stdout or
-- stderr give EOF. fgets(s, n, f) reads at most n - 1 bytes, through a
-- newline, and stores them and a null (7.21.7.2p2): n <= 0 gives a null
-- pointer and n = 1 stores the null alone, as glibc does; the end before
-- any byte, or f stdout or stderr, gives a null pointer, nothing stored
-- (p3). the stream is checked first, then s, which points at a byte of a
-- live, modifiable array before anything returns, so a null, dead,
-- one-past or read-only s traps its store's trap (7.1.4p1). each access
-- through a pointer argument, a string read, a store, printfOut's and
-- scanCall's, traps through argTrap. no trap writes output.
-- fread(ptr, size, nmemb, f) takes, as glibc's, the stream, then the
-- request, the product size * nmemb, 0 only when a factor is 0, and a
-- product past the array, one of 2^64 or more included, traps (7.1.4p1):
-- a request of 0 gives 0, nothing read
-- or stored, though a null ptr is nullArg in detection mode (7.1.4p1);
-- otherwise ptr points at a byte of a live, modifiable array, checked as
-- fgets's s, then f stdout or stderr gives 0, nothing read, and stdin's
-- first request bytes, or all it has, are stored at ptr and read
-- (7.21.8.1p2). it gives nmemb when all were read, else the bytes read /
-- size (p3): a partial element at the end is stored but not counted.
-- exit(status) ends the run, from any call depth, with its status as
-- given (7.22.4.4p5). abort() ends it by the trap aborted (7.22.4.1p2),
-- in both modes, the streams as they are. 7.21.6's output, formed by printfOut before any
-- byte is stored: printf writes it to stdout (7.21.6.3p2) and fprintf to
-- its stream (7.21.6.1p2), each giving the bytes written (p14), fprintf
-- to stdin -1, nothing read, as glibc's; sprintf stores it and a null,
-- giving its length (7.21.6.6p2-3); snprintf(s, n, ...) stores at most
-- n - 1 bytes of it and a null, nothing for n = 0, giving its whole
-- length (7.21.6.5p2-3); each length by printfRes. 7.21.6.2's input,
-- by scanCall: scanf (7.21.6.4p2) and fscanf (7.21.6.2p2) read stdin's
-- unread bytes and drop the bytes consumed, so getchar and fgets read on
-- from there; fscanf of stdout or stderr gives -1, nothing read or stored, as
-- glibc's; sscanf reads its string to the null (7.21.6.7p2).
-- strtod and strtof (7.22.1.3) by strtodCall, and atof (7.22.1.1), strtod
-- with a null end. 7.12's exact functions by mathVal, a domain error EDOM
-- (33) in errno
def ioCall (mem : Mem) (env : Env) (files : Std.HashMap BlockId Nat)
    (statics : Std.HashMap String (CType × BlockId)) (io : IOState) (g : IoFn)
    (args : List CExpr) : Except Outcome (Mem × IOState × Option Value) :=
  match g, args with
  | .exit_, [a] => do throw (.exit (toInt (← (evalDet mem env a).mapError .trapped)))
  | .abort_, [] => throw (.trapped .aborted)
  | _, _ => do
  let vs ← (args.mapM (evalDet mem env)).mapError .trapped
  let int (v : Int) : Value := .int ⟨true, .int_⟩ v
  let res (m : Mem) (bs : List UInt8) := (printfRes m statics bs.length).mapError Outcome.trapped
  -- the call's accesses through its arguments
  let arg (t : Trap) : Outcome := .trapped (argTrap env.detect t)
  let out (o : Outcome) : Outcome := match o with
    | .trapped t => arg t
    | o          => o
  let file (f : Value) := (streamOf mem files f).mapError Outcome.trapped
  let str (v : Value) : Except Outcome (List UInt8) := match v with
    | .ptr _ p => (strAt env.detect mem p (bytesLeft mem p)).mapError arg
    | _        => throw (.trapped (.notCore "io-arg"))
  match g, vs with
  | .putchar, [c] =>
      let b := (toInt c % 256).toNat
      return (mem, io.put 1 [UInt8.ofNat b], some (int b))
  | .fputc, [c, f] | .putc, [c, f] =>
      let n ← file f
      let b := (toInt c % 256).toNat
      if n == 0 then return (mem, io, some (int (-1)))
      return (mem, io.put n [UInt8.ofNat b], some (int b))
  | .puts, [s] =>
      let bs ← str s
      return (mem, io.put 1 (bs ++ [10]), some (int (min (bs.length + 1) 2147483647)))
  -- the string first, as glibc's fputs takes its length before the stream;
  -- to stdin, all of an empty string is written
  | .fputs, [s, f] =>
      let bs ← str s
      let n ← file f
      if n == 0 then return (mem, io, some (int (if bs.isEmpty then 1 else -1)))
      return (mem, io.put n bs, some (int 1))
  | .getchar, [] =>
      let (v, io) := io.next
      return (mem, io, some (int v))
  | .getc, [f] | .fgetc, [f] =>
      let n ← file f
      if n != 0 then return (mem, io, some (int (-1)))
      let (v, io) := io.next
      return (mem, io, some (int v))
  | .fgets, [sv, nv, f] =>
      let k ← file f
      let .ptr _ q := sv | throw (.trapped (.notCore "io-arg"))
      -- s at a byte of a live, modifiable array, stored to or not
      let _ ← (storeBytes mem q []).mapError (arg ∘ memTrap)
      let _ ← (loadBytes mem q 1).mapError (arg ∘ memTrap)
      let n := toInt nv
      let null : Value := .ptr (.scalar mkCharType false) ⟨0, none⟩
      if n ≤ 0 then return (mem, io, some null)
      if n == 1 then return (← (storeChars env.detect mem q [0]).mapError arg, io, some sv)
      if k != 0 then return (mem, io, some null)
      let bs := io.line (n - 1).toNat
      if bs.isEmpty then return (mem, io, some null)
      let m ← (storeChars env.detect mem q (bs ++ [0])).mapError arg
      return (m, { io with stdin := io.stdin.drop bs.length }, some sv)
  -- the stream first (7.1.4p1), then the request; one no array holds
  -- traps (7.1.4p1, 7.21.8.1p2)
  | .fread, [pv, sv, nv, f] =>
      let k ← file f
      let .ptr _ q := pv | throw (.trapped (.notCore "io-arg"))
      let ul (v : Nat) : Option Value := some (.int x86_64.size v)
      let req := (toInt sv * toInt nv).toNat
      if req == 0 then
        if env.detect && q.addr == 0 then throw (.trapped .nullArg)
        return (mem, io, ul 0)
      -- ptr a live, modifiable array of the whole request, at most one
      -- past the block, as memset
      let _ ← (storeBytes mem q []).mapError (arg ∘ memTrap)
      let _ ← (loadBytes mem q (min req (bytesLeft mem q + 1))).mapError (arg ∘ memTrap)
      if k != 0 then return (mem, io, ul 0)
      let bs := io.stdin.take req
      let m ← (storeChars env.detect mem q bs).mapError arg
      let n := if bs.length == req then (toInt nv).toNat else bs.length / (toInt sv).toNat
      return (m, { io with stdin := io.stdin.drop bs.length }, ul n)
  | .printf, fv :: as =>
      let (bs, _) ← (printfOut env.detect mem fv as).mapError out
      let (m, v) ← res mem bs
      return (m, io.put 1 bs, some v)
  | .fprintf, f :: fv :: as =>
      let n ← file f
      if n == 0 then return (mem, io, some (int (-1)))
      let (bs, _) ← (printfOut env.detect mem fv as).mapError out
      let (m, v) ← res mem bs
      return (m, io.put n bs, some v)
  | .sprintf, sv :: fv :: as =>
      let (bs, _) ← (printfOut env.detect mem fv as).mapError out
      let .ptr _ q := sv | throw (.trapped (.notCore "io-arg"))
      let (m, v) ← res (← (storeChars env.detect mem q (bs ++ [0])).mapError arg) bs
      return (m, io, some v)
  | .snprintf, sv :: nv :: fv :: as =>
      let (bs, _) ← (printfOut env.detect mem fv as).mapError out
      let n := toInt nv
      if n == 0 then
        let (m, v) ← res mem bs
        return (m, io, some v)
      let .ptr _ q := sv | throw (.trapped (.notCore "io-arg"))
      let (m, v) ← res (← (storeChars env.detect mem q (bs.take (n - 1).toNat ++ [0])).mapError arg) bs
      return (m, io, some v)
  | .scanf, fv :: as =>
      let (m, n, r) ← (scanCall env.detect mem statics fv io.stdin as).mapError arg
      return (m, { io with stdin := io.stdin.drop n }, some (int r))
  | .fscanf, f :: fv :: as =>
      let k ← file f
      if k != 0 then return (mem, io, some (int (-1)))
      let (m, n, r) ← (scanCall env.detect mem statics fv io.stdin as).mapError arg
      return (m, { io with stdin := io.stdin.drop n }, some (int r))
  | .sscanf, sv :: fv :: as =>
      let bs ← str sv
      let (m, _, r) ← (scanCall env.detect mem statics fv bs as).mapError arg
      return (m, io, some (int r))
  | .strtod, [.ptr _ p, .ptr _ q] | .strtof, [.ptr _ p, .ptr _ q] =>
      let (m, v) ← (strtodCall env.detect mem statics (g == .strtod) p q).mapError arg
      return (m, io, some v)
  | .atof, [.ptr _ p] =>
      let (m, v) ← (strtodCall env.detect mem statics true p ⟨0, none⟩).mapError arg
      return (m, io, some v)
  | _, _ =>
      -- an arity validate rejects (ArityMismatch)
      let some (v, e) := mathVal g vs | throw (.trapped (.notCore "io-args"))
      let m ← if e then (setErrno mem statics 33).mapError Outcome.trapped else pure mem
      return (m, io, some v)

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
                env    := fr.env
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
          let m := seen c.mem c.env [cond]
          match evalCond m c.env cond with
          | .error t => some (.halt (.trapped t))
          | .ok v    =>
              if isZero v then
                some (.cont { c with cont := k', mem := m })
              else
                some (.cont { c with cont := .seq body (.loop cond body k' l), mem := m })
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
      | .decl name ty (.some e) =>
          if noncall e then
            let m := seen c.mem c.env [e]
            match evalExpr m c.env e with
            | .error t => some (.halt (.trapped t))
            | .ok v    =>
                some (.cont { c with
                  cont := .seq rest k
                  env  := { c.env with scalars := c.env.scalars.insert name (.some v) }
                  mem  := m })
          else
            match e with
            | .call f args =>
                match heapFn? f with
                | .some hf =>
                    match heapCall (seen c.mem c.env args) c.env c.curLoc hf args with
                    | .error t         => some (.halt (.trapped t))
                    | .ok (m, .some v) =>
                        some (.cont { c with
                          cont := .seq rest k
                          env  := { c.env with scalars := c.env.scalars.insert name (.some v) }
                          mem  := m })
                    | .ok (_, .none)   => some (.halt (.trapped (.noReturnValue f)))
                | .none =>
                match ioFn? f with
                | .some g =>
                    match ioCall (seen c.mem c.env args) c.env c.files c.statics c.io g args with
                    | .error o             => some (.halt o)
                    | .ok (m, io, .some v) =>
                        some (.cont { c with
                          cont := .seq rest k
                          env  := { c.env with scalars := c.env.scalars.insert name (.some v) }
                          mem  := m
                          io   := io })
                    | .ok (_, _, .none)    => some (.halt (.trapped (.noReturnValue f)))
                | .none =>
                match c.funcs[f]? with
                | .none     => some (.halt (.trapped (.unknownFunction f)))
                | .some cf  =>
                    let m := seen c.mem c.env args
                    match evalCallArgs m c.env cf.params args with
                    | .error t          => some (.halt (.trapped t))
                    | .ok sc =>
                        some (.cont { c with
                          cont  := .seq cf.body .stop
                          env   := { scalars := sc, objs := c.statics, detect := c.env.detect }
                          calls := { cont      := .seq rest k
                                     env       := { c.env with scalars := c.env.scalars.insert name .none }
                                     dest      := .some name
                                     callee    := f
                                     callerLoc := c.curLoc } :: c.calls
                          mem   := m })
            -- the callee resolved, the same statement over its name
            | .callPtr fe args =>
                match fnOf c fe with
                | .error t => some (.halt (.trapped t))
                | .ok f    =>
                    some (.cont { c with
                      cont := .seq (.decl name ty (.some (.call f args)) :: rest) k
                      mem  := seen c.mem c.env [fe] })
            -- noncall = true for all; unreachable since noncall e = false iff e is a call
            | .intlit _ _ _ | .fltlit _ _ | .var _ | .binop _ _ _ | .unop _ _ | .index _ _ | .callNp _ _
            | .assign _ _ _ | .incdec _ _ _ | .ternary _ _ _ | .comma _ _ | .cast _ _ | .enumConst _
            | .addrOf _ | .deref _ | .sizeofExpr _ | .member _ _ _ | .field _ _ _ _ | .bitfield _ _ _ _ _ _ | .unseq _ _ | .quiet _
            | .initList _ | .compound _ _ | .agg _ _ => none
      | .assign op (.var x) e =>
          if op == "=" && noncall e then
            if !c.env.scalars.contains x then
              some (.halt (.trapped (.unboundVar x)))
            else
              let m := seen c.mem c.env [e]
              match evalExpr m c.env e with
              | .error t => some (.halt (.trapped t))
              | .ok v    =>
                  some (.cont { c with
                    cont := .seq rest k
                    env  := { c.env with scalars := c.env.scalars.insert x (.some v) }
                    mem  := m })
          else if op == "=" then
            if !c.env.scalars.contains x then
              some (.halt (.trapped (.unboundVar x)))
            else
              match e with
              | .call f args =>
                  match heapFn? f with
                  | .some hf =>
                      match heapCall (seen c.mem c.env args) c.env c.curLoc hf args with
                      | .error t         => some (.halt (.trapped t))
                      | .ok (m, .some v) =>
                          some (.cont { c with
                            cont := .seq rest k
                            env  := { c.env with scalars := c.env.scalars.insert x (.some v) }
                            mem  := m })
                      | .ok (_, .none)   => some (.halt (.trapped (.noReturnValue f)))
                  | .none =>
                  match ioFn? f with
                  | .some g =>
                      match ioCall (seen c.mem c.env args) c.env c.files c.statics c.io g args with
                      | .error o             => some (.halt o)
                      | .ok (m, io, .some v) =>
                          some (.cont { c with
                            cont := .seq rest k
                            env  := { c.env with scalars := c.env.scalars.insert x (.some v) }
                            mem  := m
                            io   := io })
                      | .ok (_, _, .none)    => some (.halt (.trapped (.noReturnValue f)))
                  | .none =>
                  match c.funcs[f]? with
                  | .none     => some (.halt (.trapped (.unknownFunction f)))
                  | .some cf  =>
                      let m := seen c.mem c.env args
                      match evalCallArgs m c.env cf.params args with
                      | .error t          => some (.halt (.trapped t))
                      | .ok sc =>
                          some (.cont { c with
                            cont  := .seq cf.body .stop
                            env   := { scalars := sc, objs := c.statics, detect := c.env.detect }
                            calls := { cont      := .seq rest k
                                       env       := c.env
                                       dest      := .some x
                                       callee    := f
                                       callerLoc := c.curLoc } :: c.calls
                            mem   := m })
              | .callPtr fe args =>
                  match fnOf c fe with
                  | .error t => some (.halt (.trapped t))
                  | .ok f    =>
                      some (.cont { c with
                        cont := .seq (.assign "=" (.var x) (.call f args) :: rest) k
                        mem  := seen c.mem c.env [fe] })
              -- noncall = true for all; unreachable since noncall e = false iff e is a call
              | .intlit _ _ _ | .fltlit _ _ | .var _ | .binop _ _ _ | .unop _ _ | .index _ _ | .callNp _ _
              | .assign _ _ _ | .incdec _ _ _ | .ternary _ _ _ | .comma _ _ | .cast _ _ | .enumConst _
              | .addrOf _ | .deref _ | .sizeofExpr _ | .member _ _ _ | .field _ _ _ _ | .bitfield _ _ _ _ _ _ | .unseq _ _ | .quiet _
              | .initList _ | .compound _ _ | .agg _ _ => none
          else none
      | .assign op (.index b i) e =>
          if op == "=" then
            match storeIndex c.mem c.env b i e with
            | .error t => some (.halt (.trapped t))
            | .ok m    => some (.cont { c with cont := .seq rest k, mem := m })
          else none
      | .assign op (.deref pe) e =>
          if op == "=" then
            match storeAt c.mem c.env pe e with
            | .error t => some (.halt (.trapped t))
            | .ok m    => some (.cont { c with cont := .seq rest k, mem := m })
          else none
      | .assign op (.bitfield p _ off sh w ty) e =>
          if op == "=" then
            match storeBits c.mem c.env p off sh w ty e with
            | .error t => some (.halt (.trapped t))
            | .ok m    => some (.cont { c with cont := .seq rest k, mem := m })
          else none
      | .assign _ _ _ => none
      | .exprstmt e =>
          if noncall e then
            let m := seen c.mem c.env [e]
            match evalExpr m c.env e with
            | .error t => some (.halt (.trapped t))
            | .ok _    => some (.cont { c with cont := .seq rest k, mem := m })
          else
            match e with
            | .call f args =>
                match heapFn? f with
                | .some hf =>
                    match heapCall (seen c.mem c.env args) c.env c.curLoc hf args with
                    | .error t    => some (.halt (.trapped t))
                    | .ok (m, _)  => some (.cont { c with cont := .seq rest k, mem := m })
                | .none =>
                match ioFn? f with
                | .some g =>
                    match ioCall (seen c.mem c.env args) c.env c.files c.statics c.io g args with
                    | .error o        => some (.halt o)
                    | .ok (m, io, _)  => some (.cont { c with cont := .seq rest k, mem := m, io := io })
                | .none =>
                match c.funcs[f]? with
                | .none     => some (.halt (.trapped (.unknownFunction f)))
                | .some cf  =>
                    let m := seen c.mem c.env args
                    match evalCallArgs m c.env cf.params args with
                    | .error t          => some (.halt (.trapped t))
                    | .ok sc =>
                        some (.cont { c with
                          cont  := .seq cf.body .stop
                          env   := { scalars := sc, objs := c.statics, detect := c.env.detect }
                          calls := { cont      := .seq rest k
                                     env       := c.env
                                     dest      := .none
                                     callee    := f
                                     callerLoc := c.curLoc } :: c.calls
                          mem   := m })
            | .callPtr fe args =>
                match fnOf c fe with
                | .error t => some (.halt (.trapped t))
                | .ok f    =>
                    some (.cont { c with
                      cont := .seq (.exprstmt (.call f args) :: rest) k
                      mem  := seen c.mem c.env [fe] })
            -- noncall = true for all; unreachable since noncall e = false iff e is a call
            | .intlit _ _ _ | .fltlit _ _ | .var _ | .binop _ _ _ | .unop _ _ | .index _ _ | .callNp _ _
            | .assign _ _ _ | .incdec _ _ _ | .ternary _ _ _ | .comma _ _ | .cast _ _ | .enumConst _
            | .addrOf _ | .deref _ | .sizeofExpr _ | .member _ _ _ | .field _ _ _ _ | .bitfield _ _ _ _ _ _ | .unseq _ _ | .quiet _
            | .initList _ | .compound _ _ | .agg _ _ => none
      | .ite cond thn els =>
          let m := seen c.mem c.env [cond]
          match evalCond m c.env cond with
          | .error t => some (.halt (.trapped t))
          | .ok v    =>
              if isZero v then
                some (.cont { c with cont := .seq (els.getD []) (.seq rest k), mem := m })
              else
                some (.cont { c with cont := .seq thn (.seq rest k), mem := m })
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
                        env    := fr.env
                        calls  := more
                        curLoc := fr.callerLoc
                        mem    := freeAll c.mem (scopes false k) })
                  | .some _ => some (.halt (.trapped (.noReturnValue fr.callee)))
          | .some e =>
              let m := seen c.mem c.env [e]
              match evalDet m c.env e with
              | .error t => some (.halt (.trapped t))
              | .ok v    =>
                  match c.calls with
                  | [] => some (.halt (.done (.some v)))
                  | fr :: more =>
                      match fr.dest with
                      | .none   =>
                          some (.cont { c with
                            cont   := fr.cont
                            env    := fr.env
                            calls  := more
                            curLoc := fr.callerLoc
                            mem    := freeAll m (scopes false k) })
                      | .some x =>
                          some (.cont { c with
                            cont   := fr.cont
                            env    := { fr.env with scalars := fr.env.scalars.insert x (.some v) }
                            calls  := more
                            curLoc := fr.callerLoc
                            mem    := freeAll m (scopes false k) })
      | .whl cond body =>
          let m := seen c.mem c.env [cond]
          match evalCond m c.env cond with
          | .error t => some (.halt (.trapped t))
          | .ok v    =>
              if isZero v then
                some (.cont { c with cont := .seq rest k, mem := m })
              else
                some (.cont { c with cont := .seq body (.loop cond body (.seq rest k) c.curLoc), mem := m })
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
      | .label _ => some (.cont { c with cont := .seq rest k })
      | .goto l n =>
          match jump c l n k with
          | .ok (k', env, m) => some (.cont { c with cont := k', env := env, mem := m })
          | .error o         => some (.halt o)
      -- the arguments by evalDet, left to right (D5), then the trap
      | .badCall f n args =>
          match args.mapM (evalDet (seen c.mem c.env args) c.env) with
          | .error t => some (.halt (.trapped t))
          | .ok _    => some (.halt (.trapped (if n then .argCount f else .argType f)))
      | .dowhile _ _   => none
      | .for_ _ _ _ _  => none
      | .switch _ _    => none
      | .contin        => none

-- relational small-step semantics
inductive Step : Config → Next → Prop
  | stop {c} :
      c.cont = .stop → c.calls = [] →
      Step c (.halt (.done .none))
  | stopFrame {c fr more} :
      c.cont = .stop → c.calls = fr :: more → fr.dest = .none →
      Step c (.cont { c with
        cont   := fr.cont
        env    := fr.env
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
      evalCond (seen c.mem c.env [cond]) c.env cond = .error t →
      Step c (.halt (.trapped t))
  | loopRetestExit {c cond body k' l v} :
      c.cont = .seq [] (.loop cond body k' l) →
      evalCond (seen c.mem c.env [cond]) c.env cond = .ok v →
      isZero v = true →
      Step c (.cont { c with cont := k', mem := seen c.mem c.env [cond] })
  | loopRetestLoop {c cond body k' l v} :
      c.cont = .seq [] (.loop cond body k' l) →
      evalCond (seen c.mem c.env [cond]) c.env cond = .ok v →
      isZero v = false →
      Step c (.cont { c with cont := .seq body (.loop cond body k' l), mem := seen c.mem c.env [cond] })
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
      evalExpr (seen c.mem c.env [e]) c.env e = .error t →
      Step c (.halt (.trapped t))
  | declOk {c name ty e rest k v} :
      c.cont = .seq (.decl name ty (.some e) :: rest) k →
      noncall e = true →
      evalExpr (seen c.mem c.env [e]) c.env e = .ok v →
      Step c (.cont { c with
        cont := .seq rest k
        env  := { c.env with scalars := c.env.scalars.insert name (.some v) }
        mem  := seen c.mem c.env [e] })
  | heapDeclTrap {c name ty f args rest k hf t} :
      c.cont = .seq (.decl name ty (.some (.call f args)) :: rest) k →
      heapFn? f = some hf →
      heapCall (seen c.mem c.env args) c.env c.curLoc hf args = .error t →
      Step c (.halt (.trapped t))
  | heapDecl {c name ty f args rest k hf m v} :
      c.cont = .seq (.decl name ty (.some (.call f args)) :: rest) k →
      heapFn? f = some hf →
      heapCall (seen c.mem c.env args) c.env c.curLoc hf args = .ok (m, some v) →
      Step c (.cont { c with
        cont := .seq rest k
        env  := { c.env with scalars := c.env.scalars.insert name (.some v) }
        mem  := m })
  | heapDeclNoReturn {c name ty f args rest k hf m} :
      c.cont = .seq (.decl name ty (.some (.call f args)) :: rest) k →
      heapFn? f = some hf →
      heapCall (seen c.mem c.env args) c.env c.curLoc hf args = .ok (m, none) →
      Step c (.halt (.trapped (.noReturnValue f)))
  | ioDeclHalt {c name ty f args rest k g o} :
      c.cont = .seq (.decl name ty (.some (.call f args)) :: rest) k →
      heapFn? f = none →
      ioFn? f = some g →
      ioCall (seen c.mem c.env args) c.env c.files c.statics c.io g args = .error o →
      Step c (.halt o)
  | ioDecl {c name ty f args rest k g m io v} :
      c.cont = .seq (.decl name ty (.some (.call f args)) :: rest) k →
      heapFn? f = none →
      ioFn? f = some g →
      ioCall (seen c.mem c.env args) c.env c.files c.statics c.io g args = .ok (m, io, some v) →
      Step c (.cont { c with
        cont := .seq rest k
        env  := { c.env with scalars := c.env.scalars.insert name (.some v) }
        mem  := m
        io   := io })
  | ioDeclNoReturn {c name ty f args rest k g m io} :
      c.cont = .seq (.decl name ty (.some (.call f args)) :: rest) k →
      heapFn? f = none →
      ioFn? f = some g →
      ioCall (seen c.mem c.env args) c.env c.files c.statics c.io g args = .ok (m, io, none) →
      Step c (.halt (.trapped (.noReturnValue f)))
  | callDeclUnknown {c name ty f args rest k} :
      c.cont = .seq (.decl name ty (.some (.call f args)) :: rest) k →
      heapFn? f = none →
      ioFn? f = none →
      c.funcs[f]? = none →
      Step c (.halt (.trapped (.unknownFunction f)))
  | callDeclArgTrap {c name ty f args rest k cf t} :
      c.cont = .seq (.decl name ty (.some (.call f args)) :: rest) k →
      heapFn? f = none →
      ioFn? f = none →
      c.funcs[f]? = some cf →
      evalCallArgs (seen c.mem c.env args) c.env cf.params args = .error t →
      Step c (.halt (.trapped t))
  | callDecl {c name ty f args rest k cf sc} :
      c.cont = .seq (.decl name ty (.some (.call f args)) :: rest) k →
      heapFn? f = none →
      ioFn? f = none →
      c.funcs[f]? = some cf →
      evalCallArgs (seen c.mem c.env args) c.env cf.params args = .ok sc →
      Step c (.cont { c with
        cont  := .seq cf.body .stop
        env   := { scalars := sc, objs := c.statics, detect := c.env.detect }
        calls := { cont      := .seq rest k
                   env       := { c.env with scalars := c.env.scalars.insert name .none }
                   dest      := .some name
                   callee    := f
                   callerLoc := c.curLoc } :: c.calls
        mem   := seen c.mem c.env args })
  | ptrDeclTrap {c name ty fe args rest k t} :
      c.cont = .seq (.decl name ty (.some (.callPtr fe args)) :: rest) k →
      fnOf c fe = .error t →
      Step c (.halt (.trapped t))
  | ptrDecl {c name ty fe args rest k f} :
      c.cont = .seq (.decl name ty (.some (.callPtr fe args)) :: rest) k →
      fnOf c fe = .ok f →
      Step c (.cont { c with
        cont := .seq (.decl name ty (.some (.call f args)) :: rest) k
        mem  := seen c.mem c.env [fe] })
  | assignScalarUnbound {c x e rest k} :
      c.cont = .seq (.assign "=" (.var x) e :: rest) k →
      noncall e = true →
      c.env.scalars.contains x = false →
      Step c (.halt (.trapped (.unboundVar x)))
  | assignScalarTrap {c x e rest k t} :
      c.cont = .seq (.assign "=" (.var x) e :: rest) k →
      noncall e = true →
      c.env.scalars.contains x = true →
      evalExpr (seen c.mem c.env [e]) c.env e = .error t →
      Step c (.halt (.trapped t))
  | assignScalar {c x e rest k v} :
      c.cont = .seq (.assign "=" (.var x) e :: rest) k →
      noncall e = true →
      c.env.scalars.contains x = true →
      evalExpr (seen c.mem c.env [e]) c.env e = .ok v →
      Step c (.cont { c with
        cont := .seq rest k
        env  := { c.env with scalars := c.env.scalars.insert x (.some v) }
        mem  := seen c.mem c.env [e] })
  | callAssignUnbound {c x f args rest k} :
      c.cont = .seq (.assign "=" (.var x) (.call f args) :: rest) k →
      c.env.scalars.contains x = false →
      Step c (.halt (.trapped (.unboundVar x)))
  | heapAssignTrap {c x f args rest k hf t} :
      c.cont = .seq (.assign "=" (.var x) (.call f args) :: rest) k →
      c.env.scalars.contains x = true →
      heapFn? f = some hf →
      heapCall (seen c.mem c.env args) c.env c.curLoc hf args = .error t →
      Step c (.halt (.trapped t))
  | heapAssign {c x f args rest k hf m v} :
      c.cont = .seq (.assign "=" (.var x) (.call f args) :: rest) k →
      c.env.scalars.contains x = true →
      heapFn? f = some hf →
      heapCall (seen c.mem c.env args) c.env c.curLoc hf args = .ok (m, some v) →
      Step c (.cont { c with
        cont := .seq rest k
        env  := { c.env with scalars := c.env.scalars.insert x (.some v) }
        mem  := m })
  | heapAssignNoReturn {c x f args rest k hf m} :
      c.cont = .seq (.assign "=" (.var x) (.call f args) :: rest) k →
      c.env.scalars.contains x = true →
      heapFn? f = some hf →
      heapCall (seen c.mem c.env args) c.env c.curLoc hf args = .ok (m, none) →
      Step c (.halt (.trapped (.noReturnValue f)))
  | ioAssignHalt {c x f args rest k g o} :
      c.cont = .seq (.assign "=" (.var x) (.call f args) :: rest) k →
      c.env.scalars.contains x = true →
      heapFn? f = none →
      ioFn? f = some g →
      ioCall (seen c.mem c.env args) c.env c.files c.statics c.io g args = .error o →
      Step c (.halt o)
  | ioAssign {c x f args rest k g m io v} :
      c.cont = .seq (.assign "=" (.var x) (.call f args) :: rest) k →
      c.env.scalars.contains x = true →
      heapFn? f = none →
      ioFn? f = some g →
      ioCall (seen c.mem c.env args) c.env c.files c.statics c.io g args = .ok (m, io, some v) →
      Step c (.cont { c with
        cont := .seq rest k
        env  := { c.env with scalars := c.env.scalars.insert x (.some v) }
        mem  := m
        io   := io })
  | ioAssignNoReturn {c x f args rest k g m io} :
      c.cont = .seq (.assign "=" (.var x) (.call f args) :: rest) k →
      c.env.scalars.contains x = true →
      heapFn? f = none →
      ioFn? f = some g →
      ioCall (seen c.mem c.env args) c.env c.files c.statics c.io g args = .ok (m, io, none) →
      Step c (.halt (.trapped (.noReturnValue f)))
  | callAssignUnknown {c x f args rest k} :
      c.cont = .seq (.assign "=" (.var x) (.call f args) :: rest) k →
      c.env.scalars.contains x = true →
      heapFn? f = none →
      ioFn? f = none →
      c.funcs[f]? = none →
      Step c (.halt (.trapped (.unknownFunction f)))
  | callAssignArgTrap {c x f args rest k cf t} :
      c.cont = .seq (.assign "=" (.var x) (.call f args) :: rest) k →
      c.env.scalars.contains x = true →
      heapFn? f = none →
      ioFn? f = none →
      c.funcs[f]? = some cf →
      evalCallArgs (seen c.mem c.env args) c.env cf.params args = .error t →
      Step c (.halt (.trapped t))
  | callAssign {c x f args rest k cf sc} :
      c.cont = .seq (.assign "=" (.var x) (.call f args) :: rest) k →
      c.env.scalars.contains x = true →
      heapFn? f = none →
      ioFn? f = none →
      c.funcs[f]? = some cf →
      evalCallArgs (seen c.mem c.env args) c.env cf.params args = .ok sc →
      Step c (.cont { c with
        cont  := .seq cf.body .stop
        env   := { scalars := sc, objs := c.statics, detect := c.env.detect }
        calls := { cont      := .seq rest k
                   env       := c.env
                   dest      := .some x
                   callee    := f
                   callerLoc := c.curLoc } :: c.calls
        mem   := seen c.mem c.env args })
  | ptrAssignUnbound {c x fe args rest k} :
      c.cont = .seq (.assign "=" (.var x) (.callPtr fe args) :: rest) k →
      c.env.scalars.contains x = false →
      Step c (.halt (.trapped (.unboundVar x)))
  | ptrAssignTrap {c x fe args rest k t} :
      c.cont = .seq (.assign "=" (.var x) (.callPtr fe args) :: rest) k →
      c.env.scalars.contains x = true →
      fnOf c fe = .error t →
      Step c (.halt (.trapped t))
  | ptrAssign {c x fe args rest k f} :
      c.cont = .seq (.assign "=" (.var x) (.callPtr fe args) :: rest) k →
      c.env.scalars.contains x = true →
      fnOf c fe = .ok f →
      Step c (.cont { c with
        cont := .seq (.assign "=" (.var x) (.call f args) :: rest) k
        mem  := seen c.mem c.env [fe] })
  | assignIndexTrap {c b i e rest k t} :
      c.cont = .seq (.assign "=" (.index b i) e :: rest) k →
      storeIndex c.mem c.env b i e = .error t →
      Step c (.halt (.trapped t))
  | assignIndex {c b i e rest k m} :
      c.cont = .seq (.assign "=" (.index b i) e :: rest) k →
      storeIndex c.mem c.env b i e = .ok m →
      Step c (.cont { c with cont := .seq rest k, mem := m })
  | assignDerefTrap {c pe e rest k t} :
      c.cont = .seq (.assign "=" (.deref pe) e :: rest) k →
      storeAt c.mem c.env pe e = .error t →
      Step c (.halt (.trapped t))
  | assignDeref {c pe e rest k m} :
      c.cont = .seq (.assign "=" (.deref pe) e :: rest) k →
      storeAt c.mem c.env pe e = .ok m →
      Step c (.cont { c with cont := .seq rest k, mem := m })
  | assignBitsTrap {c p f off sh w ty e rest k t} :
      c.cont = .seq (.assign "=" (.bitfield p f off sh w ty) e :: rest) k →
      storeBits c.mem c.env p off sh w ty e = .error t →
      Step c (.halt (.trapped t))
  | assignBits {c p f off sh w ty e rest k m} :
      c.cont = .seq (.assign "=" (.bitfield p f off sh w ty) e :: rest) k →
      storeBits c.mem c.env p off sh w ty e = .ok m →
      Step c (.cont { c with cont := .seq rest k, mem := m })
  | exprstmtTrap {c e rest k t} :
      c.cont = .seq (.exprstmt e :: rest) k →
      noncall e = true →
      evalExpr (seen c.mem c.env [e]) c.env e = .error t →
      Step c (.halt (.trapped t))
  | exprstmtOk {c e rest k v} :
      c.cont = .seq (.exprstmt e :: rest) k →
      noncall e = true →
      evalExpr (seen c.mem c.env [e]) c.env e = .ok v →
      Step c (.cont { c with cont := .seq rest k, mem := seen c.mem c.env [e] })
  | heapExprstmtTrap {c f args rest k hf t} :
      c.cont = .seq (.exprstmt (.call f args) :: rest) k →
      heapFn? f = some hf →
      heapCall (seen c.mem c.env args) c.env c.curLoc hf args = .error t →
      Step c (.halt (.trapped t))
  | heapExprstmt {c f args rest k hf m v?} :
      c.cont = .seq (.exprstmt (.call f args) :: rest) k →
      heapFn? f = some hf →
      heapCall (seen c.mem c.env args) c.env c.curLoc hf args = .ok (m, v?) →
      Step c (.cont { c with cont := .seq rest k, mem := m })
  | ioExprstmtHalt {c f args rest k g o} :
      c.cont = .seq (.exprstmt (.call f args) :: rest) k →
      heapFn? f = none →
      ioFn? f = some g →
      ioCall (seen c.mem c.env args) c.env c.files c.statics c.io g args = .error o →
      Step c (.halt o)
  | ioExprstmt {c f args rest k g m io v?} :
      c.cont = .seq (.exprstmt (.call f args) :: rest) k →
      heapFn? f = none →
      ioFn? f = some g →
      ioCall (seen c.mem c.env args) c.env c.files c.statics c.io g args = .ok (m, io, v?) →
      Step c (.cont { c with cont := .seq rest k, mem := m, io := io })
  | callExprstmtUnknown {c f args rest k} :
      c.cont = .seq (.exprstmt (.call f args) :: rest) k →
      heapFn? f = none →
      ioFn? f = none →
      c.funcs[f]? = none →
      Step c (.halt (.trapped (.unknownFunction f)))
  | callExprstmtArgTrap {c f args rest k cf t} :
      c.cont = .seq (.exprstmt (.call f args) :: rest) k →
      heapFn? f = none →
      ioFn? f = none →
      c.funcs[f]? = some cf →
      evalCallArgs (seen c.mem c.env args) c.env cf.params args = .error t →
      Step c (.halt (.trapped t))
  | callExprstmt {c f args rest k cf sc} :
      c.cont = .seq (.exprstmt (.call f args) :: rest) k →
      heapFn? f = none →
      ioFn? f = none →
      c.funcs[f]? = some cf →
      evalCallArgs (seen c.mem c.env args) c.env cf.params args = .ok sc →
      Step c (.cont { c with
        cont  := .seq cf.body .stop
        env   := { scalars := sc, objs := c.statics, detect := c.env.detect }
        calls := { cont      := .seq rest k
                   env       := c.env
                   dest      := .none
                   callee    := f
                   callerLoc := c.curLoc } :: c.calls
        mem   := seen c.mem c.env args })
  | ptrExprstmtTrap {c fe args rest k t} :
      c.cont = .seq (.exprstmt (.callPtr fe args) :: rest) k →
      fnOf c fe = .error t →
      Step c (.halt (.trapped t))
  | ptrExprstmt {c fe args rest k f} :
      c.cont = .seq (.exprstmt (.callPtr fe args) :: rest) k →
      fnOf c fe = .ok f →
      Step c (.cont { c with
        cont := .seq (.exprstmt (.call f args) :: rest) k
        mem  := seen c.mem c.env [fe] })
  | iteTrap {c cond thn els rest k t} :
      c.cont = .seq (.ite cond thn els :: rest) k →
      evalCond (seen c.mem c.env [cond]) c.env cond = .error t →
      Step c (.halt (.trapped t))
  | iteFalse {c cond thn els rest k v} :
      c.cont = .seq (.ite cond thn els :: rest) k →
      evalCond (seen c.mem c.env [cond]) c.env cond = .ok v →
      isZero v = true →
      Step c (.cont { c with cont := .seq (els.getD []) (.seq rest k), mem := seen c.mem c.env [cond] })
  | iteTrue {c cond thn els rest k v} :
      c.cont = .seq (.ite cond thn els :: rest) k →
      evalCond (seen c.mem c.env [cond]) c.env cond = .ok v →
      isZero v = false →
      Step c (.cont { c with cont := .seq thn (.seq rest k), mem := seen c.mem c.env [cond] })
  | retNone {c rest k} :
      c.cont = .seq (.ret .none :: rest) k →
      c.calls = [] →
      Step c (.halt (.done .none))
  | retFrameNone {c fr more rest k} :
      c.cont = .seq (.ret .none :: rest) k →
      c.calls = fr :: more → fr.dest = .none →
      Step c (.cont { c with
        cont   := fr.cont
        env    := fr.env
        calls  := more
        curLoc := fr.callerLoc
        mem    := freeAll c.mem (scopes false k) })
  | retFrameNoReturn {c fr more x rest k} :
      c.cont = .seq (.ret .none :: rest) k →
      c.calls = fr :: more → fr.dest = .some x →
      Step c (.halt (.trapped (.noReturnValue fr.callee)))
  | retTrap {c e rest k t} :
      c.cont = .seq (.ret (.some e) :: rest) k →
      evalDet (seen c.mem c.env [e]) c.env e = .error t →
      Step c (.halt (.trapped t))
  | retOk {c e rest k v} :
      c.cont = .seq (.ret (.some e) :: rest) k →
      evalDet (seen c.mem c.env [e]) c.env e = .ok v →
      c.calls = [] →
      Step c (.halt (.done (.some v)))
  | retFrameOk {c fr more e v x rest k} :
      c.cont = .seq (.ret (.some e) :: rest) k →
      evalDet (seen c.mem c.env [e]) c.env e = .ok v →
      c.calls = fr :: more → fr.dest = .some x →
      Step c (.cont { c with
        cont   := fr.cont
        env    := { fr.env with scalars := fr.env.scalars.insert x (.some v) }
        calls  := more
        curLoc := fr.callerLoc
        mem    := freeAll (seen c.mem c.env [e]) (scopes false k) })
  | retFrameVoid {c fr more e v rest k} :
      c.cont = .seq (.ret (.some e) :: rest) k →
      evalDet (seen c.mem c.env [e]) c.env e = .ok v →
      c.calls = fr :: more → fr.dest = .none →
      Step c (.cont { c with
        cont   := fr.cont
        env    := fr.env
        calls  := more
        curLoc := fr.callerLoc
        mem    := freeAll (seen c.mem c.env [e]) (scopes false k) })
  | whlEnterTrap {c cond body rest k t} :
      c.cont = .seq (.whl cond body :: rest) k →
      evalCond (seen c.mem c.env [cond]) c.env cond = .error t →
      Step c (.halt (.trapped t))
  | whlEnterSkip {c cond body rest k v} :
      c.cont = .seq (.whl cond body :: rest) k →
      evalCond (seen c.mem c.env [cond]) c.env cond = .ok v →
      isZero v = true →
      Step c (.cont { c with cont := .seq rest k, mem := seen c.mem c.env [cond] })
  | whlEnterLoop {c cond body rest k v} :
      c.cont = .seq (.whl cond body :: rest) k →
      evalCond (seen c.mem c.env [cond]) c.env cond = .ok v →
      isZero v = false →
      Step c (.cont { c with cont := .seq body (.loop cond body (.seq rest k) c.curLoc), mem := seen c.mem c.env [cond] })
  | brkUnwind {c rest k k'} :
      c.cont = .seq (.brk :: rest) k →
      unwindToLoop k = some k' →
      Step c (.cont { c with cont := k', mem := freeAll c.mem (scopes true k) })
  | labelSkip {c x rest k} :
      c.cont = .seq (.label x :: rest) k →
      Step c (.cont { c with cont := .seq rest k })
  | gotoJump {c l n rest k k' env m} :
      c.cont = .seq (.goto l n :: rest) k →
      jump c l n k = .ok (k', env, m) →
      Step c (.cont { c with cont := k', env := env, mem := m })
  | gotoHalt {c l n rest k o} :
      c.cont = .seq (.goto l n :: rest) k →
      jump c l n k = .error o →
      Step c (.halt o)
  | badCallArgTrap {c f n args rest k t} :
      c.cont = .seq (.badCall f n args :: rest) k →
      args.mapM (evalDet (seen c.mem c.env args) c.env) = .error t →
      Step c (.halt (.trapped t))
  | badCallMismatch {c f n args rest k vs} :
      c.cont = .seq (.badCall f n args :: rest) k →
      args.mapM (evalDet (seen c.mem c.env args) c.env) = .ok vs →
      Step c (.halt (.trapped (if n then .argCount f else .argType f)))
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
              · rename_i hf hheap
                split at h
                · rename_i t hcall; cases Option.some.inj h
                  exact Step.heapDeclTrap hcont hheap hcall
                · rename_i m v hcall; cases Option.some.inj h
                  exact Step.heapDecl hcont hheap hcall
                · rename_i m hcall; cases Option.some.inj h
                  exact Step.heapDeclNoReturn hcont hheap hcall
              · rename_i hheap
                split at h
                · rename_i g hio
                  split at h
                  · rename_i o hcall; cases Option.some.inj h
                    exact Step.ioDeclHalt hcont hheap hio hcall
                  · rename_i m io v hcall; cases Option.some.inj h
                    exact Step.ioDecl hcont hheap hio hcall
                  · rename_i m io hcall; cases Option.some.inj h
                    exact Step.ioDeclNoReturn hcont hheap hio hcall
                · rename_i hio
                  split at h
                  · rename_i hfunc; cases Option.some.inj h
                    exact Step.callDeclUnknown hcont hheap hio hfunc
                  · rename_i cf hfunc; split at h
                    · rename_i t hargs; cases Option.some.inj h
                      exact Step.callDeclArgTrap hcont hheap hio hfunc hargs
                    · rename_i sc hargs; cases Option.some.inj h
                      exact Step.callDecl hcont hheap hio hfunc hargs
          | callPtr fe args =>
              simp [step?, hcont, noncall] at h
              split at h
              · rename_i t hf; cases Option.some.inj h
                exact Step.ptrDeclTrap hcont hf
              · rename_i f hf; cases Option.some.inj h
                exact Step.ptrDecl hcont hf
          | intlit _ _ _ | fltlit _ _ | var _ | binop _ _ _ | unop _ _ | index _ _ | assign _ _ _ | incdec _ _ _ | ternary _ _ _ | comma _ _ | cast _ _ | enumConst _ | addrOf _ | deref _ | sizeofExpr _ | member _ _ _ | field _ _ _ _ | bitfield _ _ _ _ _ _ | unseq _ _ | quiet _ | initList _ | compound _ _ | agg _ _ | callNp _ _ =>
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
                    · rename_i hf hheap
                      split at h
                      · rename_i t hcall; cases Option.some.inj h
                        exact Step.heapAssignTrap hcont hx hheap hcall
                      · rename_i m v hcall; cases Option.some.inj h
                        exact Step.heapAssign hcont hx hheap hcall
                      · rename_i m hcall; cases Option.some.inj h
                        exact Step.heapAssignNoReturn hcont hx hheap hcall
                    · rename_i hheap
                      split at h
                      · rename_i g hio
                        split at h
                        · rename_i o hcall; cases Option.some.inj h
                          exact Step.ioAssignHalt hcont hx hheap hio hcall
                        · rename_i m io v hcall; cases Option.some.inj h
                          exact Step.ioAssign hcont hx hheap hio hcall
                        · rename_i m io hcall; cases Option.some.inj h
                          exact Step.ioAssignNoReturn hcont hx hheap hio hcall
                      · rename_i hio
                        split at h
                        · rename_i hfunc; cases Option.some.inj h
                          exact Step.callAssignUnknown hcont hx hheap hio hfunc
                        · rename_i cf hfunc; split at h
                          · rename_i t hargs; cases Option.some.inj h
                            exact Step.callAssignArgTrap hcont hx hheap hio hfunc hargs
                          · rename_i sc hargs; cases Option.some.inj h
                            exact Step.callAssign hcont hx hheap hio hfunc hargs
              · simp [step?, hcont, noncall, hop] at h
          | callPtr fe args =>
              by_cases hop : op = "="
              · subst hop
                cases hx : c.env.scalars.contains x with
                | false =>
                    simp [step?, hcont, noncall, hx] at h
                    subst h
                    exact Step.ptrAssignUnbound hcont hx
                | true =>
                    simp [step?, hcont, noncall, hx] at h
                    split at h
                    · rename_i t hf; cases Option.some.inj h
                      exact Step.ptrAssignTrap hcont hx hf
                    · rename_i f hf; cases Option.some.inj h
                      exact Step.ptrAssign hcont hx hf
              · simp [step?, hcont, noncall, hop] at h
          | intlit _ _ _ | fltlit _ _ | var _ | binop _ _ _ | unop _ _ | index _ _ | assign _ _ _ | incdec _ _ _ | ternary _ _ _ | comma _ _ | cast _ _ | enumConst _ | addrOf _ | deref _ | sizeofExpr _ | member _ _ _ | field _ _ _ _ | bitfield _ _ _ _ _ _ | unseq _ _ | quiet _ | initList _ | compound _ _ | agg _ _ | callNp _ _ =>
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
      | .assign op (.index b i) e =>
          simp only [step?, hcont] at h
          split at h
          · rename_i hop
            have hop' : op = "=" := beq_iff_eq.mp hop
            subst hop'
            split at h
            · rename_i t hs; cases Option.some.inj h
              exact Step.assignIndexTrap hcont hs
            · rename_i m hs; cases Option.some.inj h
              exact Step.assignIndex hcont hs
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
      | .assign op (.bitfield p f off sh w ty) e =>
          simp only [step?, hcont] at h
          split at h
          · rename_i hop
            have hop' : op = "=" := beq_iff_eq.mp hop
            subst hop'
            split at h
            · rename_i t hs; cases Option.some.inj h
              exact Step.assignBitsTrap hcont hs
            · rename_i m hs; cases Option.some.inj h
              exact Step.assignBits hcont hs
          · simp at h
      | .assign _ (.intlit _ _ _) _ | .assign _ (.fltlit _ _) _ | .assign _ (.binop _ _ _) _ | .assign _ (.unop _ _) _
      | .assign _ (.call _ _) _ | .assign _ (.callPtr _ _) _ | .assign _ (.callNp _ _) _ | .assign _ (.assign _ _ _) _ | .assign _ (.incdec _ _ _) _
      | .assign _ (.ternary _ _ _) _ | .assign _ (.comma _ _) _ | .assign _ (.cast _ _) _
      | .assign _ (.enumConst _) _ | .assign _ (.addrOf _) _ | .assign _ (.sizeofExpr _) _
      | .assign _ (.member _ _ _) _ | .assign _ (.field _ _ _ _) _ | .assign _ (.unseq _ _) _ | .assign _ (.quiet _) _
      | .assign _ (.initList _) _ | .assign _ (.compound _ _) _ | .assign _ (.agg _ _) _ =>
          simp only [step?, hcont] at h; simp at h
      | .exprstmt e =>
          cases e with
          | call f args =>
              simp [step?, hcont, noncall] at h
              split at h
              · rename_i hf hheap
                split at h
                · rename_i t hcall; cases Option.some.inj h
                  exact Step.heapExprstmtTrap hcont hheap hcall
                · rename_i m v? hcall; cases Option.some.inj h
                  exact Step.heapExprstmt hcont hheap hcall
              · rename_i hheap
                split at h
                · rename_i g hio
                  split at h
                  · rename_i o hcall; cases Option.some.inj h
                    exact Step.ioExprstmtHalt hcont hheap hio hcall
                  · rename_i m io v? hcall; cases Option.some.inj h
                    exact Step.ioExprstmt hcont hheap hio hcall
                · rename_i hio
                  split at h
                  · rename_i hfunc; cases Option.some.inj h
                    exact Step.callExprstmtUnknown hcont hheap hio hfunc
                  · rename_i cf hfunc; split at h
                    · rename_i t hargs; cases Option.some.inj h
                      exact Step.callExprstmtArgTrap hcont hheap hio hfunc hargs
                    · rename_i sc hargs; cases Option.some.inj h
                      exact Step.callExprstmt hcont hheap hio hfunc hargs
          | callPtr fe args =>
              simp [step?, hcont, noncall] at h
              split at h
              · rename_i t hf; cases Option.some.inj h
                exact Step.ptrExprstmtTrap hcont hf
              · rename_i f hf; cases Option.some.inj h
                exact Step.ptrExprstmt hcont hf
          | intlit _ _ _ | fltlit _ _ | var _ | binop _ _ _ | unop _ _ | index _ _ | assign _ _ _ | incdec _ _ _ | ternary _ _ _ | comma _ _ | cast _ _ | enumConst _ | addrOf _ | deref _ | sizeofExpr _ | member _ _ _ | field _ _ _ _ | bitfield _ _ _ _ _ _ | unseq _ _ | quiet _ | initList _ | compound _ _ | agg _ _ | callNp _ _ =>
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
      | .label x =>
          simp only [step?, hcont] at h; cases Option.some.inj h
          exact Step.labelSkip hcont
      | .goto l n =>
          simp only [step?, hcont] at h
          split at h
          · rename_i k' env m hj; cases Option.some.inj h
            exact Step.gotoJump hcont hj
          · rename_i o hj; cases Option.some.inj h
            exact Step.gotoHalt hcont hj
      | .badCall f n args =>
          simp only [step?, hcont] at h
          split at h
          · rename_i t ha; cases Option.some.inj h
            exact Step.badCallArgTrap hcont ha
          · rename_i vs ha; cases Option.some.inj h
            exact Step.badCallMismatch hcont ha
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
      | .dowhile _ _ | .for_ _ _ _ _ | .switch _ _ | .contin =>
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
  | heapDeclTrap hcont hheap hcall =>
      simp [step?, hcont, noncall, hheap, hcall]
  | heapDecl hcont hheap hcall =>
      simp [step?, hcont, noncall, hheap, hcall]
  | heapDeclNoReturn hcont hheap hcall =>
      simp [step?, hcont, noncall, hheap, hcall]
  | ioDeclHalt hcont hheap hio hcall =>
      simp [step?, hcont, noncall, hheap, hio, hcall]
  | ioDecl hcont hheap hio hcall =>
      simp [step?, hcont, noncall, hheap, hio, hcall]
  | ioDeclNoReturn hcont hheap hio hcall =>
      simp [step?, hcont, noncall, hheap, hio, hcall]
  | callDeclUnknown hcont hheap hio hfunc =>
      simp [step?, hcont, noncall, hheap, hio, hfunc]
  | callDeclArgTrap hcont hheap hio hfunc hargs =>
      simp [step?, hcont, noncall, hheap, hio, hfunc, hargs]
  | callDecl hcont hheap hio hfunc hargs =>
      simp [step?, hcont, noncall, hheap, hio, hfunc, hargs]
  | ptrDeclTrap hcont hf =>
      simp [step?, hcont, noncall, hf]
  | ptrDecl hcont hf =>
      simp [step?, hcont, noncall, hf]
  | assignScalarUnbound hcont hnc hub =>
      simp [step?, hcont, hnc, hub]
  | assignScalarTrap hcont hnc hb heval =>
      simp [step?, hcont, hnc, hb, heval]
  | assignScalar hcont hnc hb heval =>
      simp [step?, hcont, hnc, hb, heval]
  | callAssignUnbound hcont hub =>
      simp [step?, hcont, noncall, hub]
  | heapAssignTrap hcont hbound hheap hcall =>
      simp [step?, hcont, noncall, hbound, hheap, hcall]
  | heapAssign hcont hbound hheap hcall =>
      simp [step?, hcont, noncall, hbound, hheap, hcall]
  | heapAssignNoReturn hcont hbound hheap hcall =>
      simp [step?, hcont, noncall, hbound, hheap, hcall]
  | ioAssignHalt hcont hbound hheap hio hcall =>
      simp [step?, hcont, noncall, hbound, hheap, hio, hcall]
  | ioAssign hcont hbound hheap hio hcall =>
      simp [step?, hcont, noncall, hbound, hheap, hio, hcall]
  | ioAssignNoReturn hcont hbound hheap hio hcall =>
      simp [step?, hcont, noncall, hbound, hheap, hio, hcall]
  | callAssignUnknown hcont hbound hheap hio hfunc =>
      simp [step?, hcont, noncall, hbound, hheap, hio, hfunc]
  | callAssignArgTrap hcont hbound hheap hio hfunc hargs =>
      simp [step?, hcont, noncall, hbound, hheap, hio, hfunc, hargs]
  | callAssign hcont hbound hheap hio hfunc hargs =>
      simp [step?, hcont, noncall, hbound, hheap, hio, hfunc, hargs]
  | ptrAssignUnbound hcont hub =>
      simp [step?, hcont, noncall, hub]
  | ptrAssignTrap hcont hbound hf =>
      simp [step?, hcont, noncall, hbound, hf]
  | ptrAssign hcont hbound hf =>
      simp [step?, hcont, noncall, hbound, hf]
  | assignIndexTrap hcont hs =>
      simp [step?, hcont, hs]
  | assignIndex hcont hs =>
      simp [step?, hcont, hs]
  | assignDerefTrap hcont hs =>
      simp [step?, hcont, hs]
  | assignDeref hcont hs =>
      simp [step?, hcont, hs]
  | assignBitsTrap hcont hs =>
      simp [step?, hcont, hs]
  | assignBits hcont hs =>
      simp [step?, hcont, hs]
  | exprstmtTrap hcont hnc heval =>
      simp [step?, hcont, hnc, heval]
  | exprstmtOk hcont hnc heval =>
      simp [step?, hcont, hnc, heval]
  | heapExprstmtTrap hcont hheap hcall =>
      simp [step?, hcont, noncall, hheap, hcall]
  | heapExprstmt hcont hheap hcall =>
      simp [step?, hcont, noncall, hheap, hcall]
  | ioExprstmtHalt hcont hheap hio hcall =>
      simp [step?, hcont, noncall, hheap, hio, hcall]
  | ioExprstmt hcont hheap hio hcall =>
      simp [step?, hcont, noncall, hheap, hio, hcall]
  | callExprstmtUnknown hcont hheap hio hfunc =>
      simp [step?, hcont, noncall, hheap, hio, hfunc]
  | callExprstmtArgTrap hcont hheap hio hfunc hargs =>
      simp [step?, hcont, noncall, hheap, hio, hfunc, hargs]
  | callExprstmt hcont hheap hio hfunc hargs =>
      simp [step?, hcont, noncall, hheap, hio, hfunc, hargs]
  | ptrExprstmtTrap hcont hf =>
      simp [step?, hcont, noncall, hf]
  | ptrExprstmt hcont hf =>
      simp [step?, hcont, noncall, hf]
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
  | labelSkip hcont =>
      simp [step?, hcont]
  | gotoJump hcont hj =>
      simp [step?, hcont, hj]
  | gotoHalt hcont hj =>
      simp [step?, hcont, hj]
  | badCallArgTrap hcont ha =>
      simp [step?, hcont, ha]
  | badCallMismatch hcont ha =>
      simp [step?, hcont, ha]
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

private inductive EnclosedBy : Kont → CExpr → List CStmt → Kont → Prop where
  | base (cond body k' loc) : EnclosedBy (.loop cond body k' loc) cond body k'
  | seq  {rest k cond body k'} :
      EnclosedBy k cond body k' → EnclosedBy (.seq rest k) cond body k'
  | scope {ids k cond body k'} :
      EnclosedBy k cond body k' → EnclosedBy (.scope ids k) cond body k'

theorem unwindToLoop_spec {k k' : Kont} :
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
