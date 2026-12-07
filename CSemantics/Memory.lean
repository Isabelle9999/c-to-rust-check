import CSemantics.Runtime

-- a chunk is what a load/store reads/writes: an integer type or a pointer
inductive Chunk where
  | int (ty : IntType)
  | ptr
  deriving Repr, BEq

-- size in bytes; _Bool's 1-bit width rounds up to 1 byte
def Chunk.size : Chunk → Nat
  | .int ty => (rankWidth x86_64 ty.rank + 7) / 8
  | .ptr    => 8

-- what a load returns and a store takes
inductive Scalar where
  | int (ty : IntType) (v : Int)
  | ptr (p : Ptr)
  | indet (c : Chunk)
  deriving Repr, BEq

def chunkOf : Scalar → Chunk
  | .int ty _ => .int ty
  | .ptr _    => .ptr
  | .indet c  => c

-- well-formed: the value a load could actually produce for this chunk
def Scalar.wf : Scalar → Prop
  | .int ty v => ty.minVal x86_64 ≤ v ∧ v ≤ ty.maxVal x86_64
  | .ptr p    => p.addr < 2 ^ 64
  | .indet _  => True

-- byte i (little-endian) of a pointer's address
def addrByte (p : Ptr) (i : Fin 8) : Fin 256 :=
  ⟨p.addr / 256 ^ i.val % 256, Nat.mod_lt _ (by decide)⟩

-- little-endian byte list of a Nat, n bytes
def natBytes : Nat → Nat → List Memval
  | 0, _     => []
  | n + 1, u => .byte ⟨u % 256, Nat.mod_lt _ (by decide)⟩ :: natBytes n (u / 256)

-- reassemble a little-endian byte list to a Nat; a fragment contributes its
-- pointer's address byte (D1 cross-type read); undef makes the whole read
-- indeterminate
def memvalsToNat : List Memval → Option Nat
  | []                => some 0
  | .undef :: _       => none
  | .byte b :: rest   => (memvalsToNat rest).map (fun r => b.val + 256 * r)
  | .frag p i :: rest => (memvalsToNat rest).map (fun r => (addrByte p i).val + 256 * r)

def encode : Scalar → List Memval
  | .int ty v => natBytes ((rankWidth x86_64 ty.rank + 7) / 8) ((v % ty.modulus x86_64).toNat)
  | .ptr p    => [.frag p 0, .frag p 1, .frag p 2, .frag p 3, .frag p 4, .frag p 5, .frag p 6, .frag p 7]
  | .indet c  => List.replicate c.size .undef

-- structured memory error; never strings
inductive MemError where
  | null | dead | outOfBounds | readOnly | literal | invalidBool
  deriving Repr, BEq

-- one stored pointer's eight fragments, in order (D1)
def wholePtr? (cells : List Memval) : Option Ptr :=
  match cells with
  | .frag p0 _ :: _ => if cells = encode (.ptr p0) then some p0 else none
  | _ => none

def decode (c : Chunk) (cells : List Memval) : Except MemError Scalar :=
  match c with
  | .int ty =>
    match memvalsToNat cells with
    | none   => .ok (.indet c)
    | some u =>
      if ty.rank = .bool_ ∧ u % 256 ≠ 0 ∧ u % 256 ≠ 1 then .error .invalidBool
      else .ok (.int ty (mkVal ty u).toIntVal)
  | .ptr =>
    match wholePtr? cells with
    | some p0 => .ok (.ptr p0)
    | none =>
      match memvalsToNat cells with
      | none   => .ok (.indet c)
      | some u => .ok (.ptr ⟨u, none⟩)

-- mkVal only depends on its argument mod the type's modulus
private theorem mkVal_mod (ty : IntType) (a b : Int)
    (h : a % ty.modulus x86_64 = b % ty.modulus x86_64) : mkVal ty a = mkVal ty b := by
  simp only [mkVal, mkValFor, h]

-- reassembling n little-endian bytes of u (u < 256^n) gives back u
private theorem natBytes_decode : ∀ (n u : Nat), u < 256 ^ n → memvalsToNat (natBytes n u) = some u
  | 0, u, h => by
      simp only [Nat.pow_zero] at h
      simp only [natBytes, memvalsToNat, Option.some.injEq]
      omega
  | n + 1, u, h => by
      rw [Nat.pow_succ] at h
      have hdiv : u / 256 < 256 ^ n := by omega
      simp only [natBytes, memvalsToNat, natBytes_decode n (u / 256) hdiv, Option.map_some,
                 Option.some.injEq]
      omega

private theorem pow2_pos (n : Nat) : (0:Int) < 2 ^ n := by
  induction n with
  | zero => decide
  | succ k ih => rw [Int.pow_succ]; omega

private theorem toNat_pow2 (n : Nat) : ((2:Int) ^ n).toNat = 2 ^ n := by
  induction n with
  | zero => rfl
  | succ k ih => rw [Nat.pow_succ, Int.pow_succ]; omega

private theorem pow256_eq_pow2 (s : Nat) : (256:Nat) ^ s = 2 ^ (8 * s) := by
  induction s with
  | zero => rfl
  | succ n ih =>
      have h8 : 8 * (n + 1) = 8 * n + 8 := by omega
      rw [Nat.pow_succ, h8, Nat.pow_add, ih]

-- the unsigned bit pattern of any int value fits in Chunk.size bytes
private theorem intEncode_bound (ty : IntType) (v : Int) :
    (v % ty.modulus x86_64).toNat < 256 ^ Chunk.size (.int ty) := by
  have hpos : (0:Int) < ty.modulus x86_64 := by
    simp only [IntType.modulus]; exact pow2_pos _
  have h1 : 0 ≤ v % ty.modulus x86_64 := Int.emod_nonneg v (by omega)
  have h2 : v % ty.modulus x86_64 < ty.modulus x86_64 := Int.emod_lt_of_pos v hpos
  have h3 : (ty.modulus x86_64).toNat = 2 ^ ty.width x86_64 := by
    simp only [IntType.modulus]; exact toNat_pow2 _
  have h4 : ty.width x86_64 ≤ 8 * Chunk.size (.int ty) := by
    simp only [Chunk.size, IntType.width]; omega
  have h5 : (2:Nat) ^ ty.width x86_64 ≤ 2 ^ (8 * Chunk.size (.int ty)) :=
    Nat.pow_le_pow_right (by omega) h4
  have h6 : (2:Nat) ^ (8 * Chunk.size (.int ty)) = 256 ^ Chunk.size (.int ty) :=
    (pow256_eq_pow2 _).symm
  omega

-- an all-undef byte list of any positive length decodes to indeterminate
private theorem memvalsToNat_replicate_undef (n : Nat) (hn : 1 ≤ n) :
    memvalsToNat (List.replicate n Memval.undef) = none := by
  cases n with
  | zero => omega
  | succ k => simp [List.replicate, memvalsToNat]

theorem decode_encode (s : Scalar) (h : s.wf) :
    decode (chunkOf s) (encode s) = .ok s := by
  cases s with
  | int ty v =>
    obtain ⟨hlo, hhi⟩ := h
    have hbound := intEncode_bound ty v
    simp only [Chunk.size] at hbound
    have hpos : (0:Int) < ty.modulus x86_64 := by
      simp only [IntType.modulus]; exact pow2_pos _
    have hnn : 0 ≤ v % ty.modulus x86_64 := Int.emod_nonneg v (by omega)
    have hlt : v % ty.modulus x86_64 < ty.modulus x86_64 := Int.emod_lt_of_pos v hpos
    have hcast : ((v % ty.modulus x86_64).toNat : Int) = v % ty.modulus x86_64 :=
      Int.toNat_of_nonneg hnn
    have hmv : mkVal ty ((v % ty.modulus x86_64).toNat : Int) = mkVal ty v :=
      mkVal_mod ty _ v (by rw [hcast]; exact Int.emod_eq_of_lt hnn hlt)
    have hid : mkVal ty v = .int ty v := mkVal_id_of_inRange ty v hlo hhi
    simp only [chunkOf, encode, decode]
    rw [natBytes_decode _ _ hbound]
    rcases ty with ⟨signed, rank⟩
    cases rank with
    | bool_ =>
      have hpow1 : (2:Int) ^ (1:Nat) = 2 := rfl
      simp only [IntType.modulus, IntType.width, rankWidth, hpow1] at hnn hlt hmv ⊢
      have hu01 : (v % (2:Int)).toNat = 0 ∨ (v % (2:Int)).toNat = 1 := by omega
      have final : (mkVal ⟨signed, .bool_⟩ ((v % (2:Int)).toNat : Int)).toIntVal = v := by
        rw [hmv, hid]; rfl
      rcases hu01 with h0 | h0 <;> (rw [h0] at final ⊢; simpa using final)
    | char_ => simp_all [Value.toIntVal]
    | plainChar_ => simp_all [Value.toIntVal]
    | short_ => simp_all [Value.toIntVal]
    | int_ => simp_all [Value.toIntVal]
    | long_ => simp_all [Value.toIntVal]
    | longLong_ => simp_all [Value.toIntVal]
  | ptr p => simp [chunkOf, encode, decode, wholePtr?]
  | indet c =>
    cases c with
    | int ty =>
      simp only [chunkOf, encode, decode, Chunk.size]
      rcases ty with ⟨_, rank⟩
      cases rank <;>
        simp only [rankWidth, x86_64] <;>
        rw [memvalsToNat_replicate_undef _ (by omega)]
    | ptr => simp [chunkOf, encode, decode, wholePtr?, Chunk.size, memvalsToNat]

/-- info: 'decode_encode' depends on axioms: [propext, Quot.sound] -/
#guard_msgs in #print axioms decode_encode

-- base rounded up to align; align a power of two ≥ 1
-- none: base + size would reach or pass the largest representable address
-- the block id is the array index it is pushed at; a one-byte gap (D2)
-- separates it from the next allocation
def alloc (m : Mem) (size align : Nat) : Option (Mem × BlockId) :=
  let base := ((m.next + align - 1) / align) * align
  if base + size ≥ 2 ^ 64 then none
  else
    let blk : Block := { base, size, live := true, readOnly := false,
                          bytes := Array.replicate size .undef }
    some ({ m with blocks := m.blocks.push blk, next := base + size + 1 }, m.blocks.size)

-- none unless b denotes a live block; frees keeping base/size for dangling
-- checks, and no longer exposed: synthesis takes only live blocks
def free (m : Mem) (b : BlockId) : Option Mem :=
  if h : b < m.blocks.size then
    let blk := m.blocks[b]
    if blk.live then
      some { m with blocks := m.blocks.set b { blk with live := false, bytes := #[] } h,
                    exposed := m.exposed.erase b }
    else none
  else none

-- drop write permission, after a const object's initializing store; a no-op
-- on an invalid block id, since there is nothing to signal failure into
def setReadOnly (m : Mem) (b : BlockId) : Mem :=
  if h : b < m.blocks.size then
    { m with blocks := m.blocks.set b { m.blocks[b] with readOnly := true } h }
  else m

-- a block written again, as an object set on each pass of a loop
def setWritable (m : Mem) (b : BlockId) : Mem :=
  if h : b < m.blocks.size then
    { m with blocks := m.blocks.set b { m.blocks[b] with readOnly := false } h }
  else m

-- every byte of a block indeterminate again, as alloc gives them: an object
-- reached again without an initializer (C11 6.2.4p6)
def setUndef (m : Mem) (b : BlockId) : Mem :=
  if h : b < m.blocks.size then
    { m with blocks := m.blocks.set b { m.blocks[b] with bytes := Array.replicate m.blocks[b].size .undef } h }
  else m

-- a string literal's block: read-only, a write its own trap
def setLiteral (m : Mem) (b : BlockId) : Mem :=
  if h : b < m.blocks.size then
    { m with blocks := m.blocks.set b { m.blocks[b] with readOnly := true, literal := true } h }
  else m

-- one of a block's effective types (C11 6.5p6): the type ty at off, newest
-- first, so that it is the effective type of every byte it covers and the
-- older records keep the bytes it does not (effTypesAt, Eval.lean); a
-- declared object records its declared type at 0 when it is allocated
def setEffTy (m : Mem) (b : BlockId) (off : Nat) (ty : CType) : Mem :=
  { m with effTys := m.effTys.insert b ((off, ty) :: m.effTys.getD b []) }

-- an allocation (C11 7.22.3): a block aligned to 16, glibc's alignment on
-- x86-64, recorded in heaps with the location of the call that made it and
-- its bytes added to the live total
def heapAlloc (m : Mem) (size : Nat) (loc : Option Loc) : Option (Mem × BlockId) :=
  match alloc m size 16 with
  | none         => none
  | some (m', b) =>
      some ({ m' with heaps := m'.heaps.insert b loc, heapLive := m'.heapLive + size }, b)

-- an allocated block given back (C11 7.22.3.3): freed like any other, and
-- its bytes leave the live total and their effective types (heapTys), which
-- no access reads again; a block that is not live is unchanged, as free
-- gives none for it
def heapFree (m : Mem) (b : BlockId) : Mem :=
  match free m b with
  | none    => m
  | some m' =>
      let n := (m.blocks[b]?.map (·.size)).getD 0
      { m' with heapLive := m'.heapLive - n,
                heapTys := (List.range n).foldl (fun ts d => ts.erase (b, d)) m'.heapTys }

-- blocks whose pointers' bytes are read at an integer type are exposed (TS
-- 6010), each once; a freed one may come back, by its dangling pointers'
-- bytes, but synthesis takes only live blocks
def expose (m : Mem) (bs : List BlockId) : Mem :=
  { m with exposed := bs.foldl (fun ex b => if ex.contains b then ex else b :: ex) m.exposed }

-- the provenance a pointer rebuilt from bytes gets (TS 6010 synthesis): the
-- live exposed block whose range or one past its end holds the address;
-- the gap between blocks (D2) leaves at most one
def synth (m : Mem) (a : Nat) : Option BlockId :=
  m.exposed.find? fun b =>
    (m.blocks[b]?).any fun blk => blk.live && blk.base ≤ a && a ≤ blk.base + blk.size

-- the access [addr, addr+len) lies inside blk's live range
def inRange (blk : Block) (addr len : Nat) : Bool :=
  blk.base ≤ addr && addr + len ≤ blk.base + blk.size

-- inRange depends only on base and size
private theorem inRange_congr (b1 b2 : Block) (hbase : b1.base = b2.base) (hsize : b1.size = b2.size)
    (addr len : Nat) : inRange b1 addr len = inRange b2 addr len := by
  simp only [inRange, hbase, hsize]

-- byte-by-byte write starting at off; total via setD, a no-op past the array
def setBytes (arr : Array Memval) (off : Nat) : List Memval → Array Memval
  | []      => arr
  | b :: bs => setBytes (arr.setIfInBounds off b) (off + 1) bs

-- byte-by-byte read of n cells starting at off; undef past the array
def getBytes (arr : Array Memval) (off : Nat) : Nat → List Memval
  | 0     => []
  | n + 1 => arr.getD off .undef :: getBytes arr (off + 1) n

def load (m : Mem) (c : Chunk) (p : Ptr) : Except MemError Scalar :=
  if p.addr = 0 then .error .null
  else match p.prov with
  | none => .error .outOfBounds
  | some b =>
    if h : b < m.blocks.size then
      let blk := m.blocks[b]
      if !blk.live then .error .dead
      else if !inRange blk p.addr c.size then .error .outOfBounds
      else decode c (getBytes blk.bytes (p.addr - blk.base) c.size)
    else .error .outOfBounds

def store (m : Mem) (p : Ptr) (s : Scalar) : Except MemError Mem :=
  let c := chunkOf s
  if p.addr = 0 then .error .null
  else match p.prov with
  | none => .error .outOfBounds
  | some b =>
    if h : b < m.blocks.size then
      let blk := m.blocks[b]
      if !blk.live then .error .dead
      else if !inRange blk p.addr c.size then .error .outOfBounds
      else if blk.readOnly then .error (if blk.literal then .literal else .readOnly)
      else
        let bytes' := setBytes blk.bytes (p.addr - blk.base) (encode s)
        .ok { m with blocks := m.blocks.set b { blk with bytes := bytes' } h }
    else .error .outOfBounds

def loadBytes (m : Mem) (p : Ptr) (n : Nat) : Except MemError (List Memval) :=
  if p.addr = 0 then .error .null
  else match p.prov with
  | none => .error .outOfBounds
  | some b =>
    if h : b < m.blocks.size then
      let blk := m.blocks[b]
      if !blk.live then .error .dead
      else if !inRange blk p.addr n then .error .outOfBounds
      else .ok (getBytes blk.bytes (p.addr - blk.base) n)
    else .error .outOfBounds

def storeBytes (m : Mem) (p : Ptr) (bs : List Memval) : Except MemError Mem :=
  if p.addr = 0 then .error .null
  else match p.prov with
  | none => .error .outOfBounds
  | some b =>
    if h : b < m.blocks.size then
      let blk := m.blocks[b]
      if !blk.live then .error .dead
      else if !inRange blk p.addr bs.length then .error .outOfBounds
      else if blk.readOnly then .error (if blk.literal then .literal else .readOnly)
      else
        let bytes' := setBytes blk.bytes (p.addr - blk.base) bs
        .ok { m with blocks := m.blocks.set b { blk with bytes := bytes' } h }
    else .error .outOfBounds

theorem setBytes_size (arr : Array Memval) (off : Nat) (cells : List Memval) :
    (setBytes arr off cells).size = arr.size := by
  induction cells generalizing off arr with
  | nil => rfl
  | cons b bs ih => simp only [setBytes, ih, Array.size_setIfInBounds]

private theorem setBytes_getD_untouched (arr : Array Memval) (off : Nat) (cells : List Memval)
    (j : Nat) (hj : j < off ∨ off + cells.length ≤ j) (d : Memval) :
    (setBytes arr off cells).getD j d = arr.getD j d := by
  induction cells generalizing arr off with
  | nil => rfl
  | cons b bs ih =>
    simp only [setBytes]
    rw [ih (arr.setIfInBounds off b) (off + 1) (by simp at hj ⊢; omega)]
    rw [Array.getD_eq_getD_getElem?, Array.getD_eq_getD_getElem?,
        Array.getElem?_setIfInBounds_ne (by simp at hj; omega)]

private theorem setBytes_getD_touched (arr : Array Memval) (off : Nat) (cells : List Memval)
    (hb : off + cells.length ≤ arr.size) (i : Nat) (hi : i < cells.length) (d : Memval) :
    (setBytes arr off cells).getD (off + i) d = cells.getD i d := by
  induction cells generalizing arr off i with
  | nil => simp at hi
  | cons b bs ih =>
    cases i with
    | zero =>
      simp only [Nat.add_zero, List.getD_cons_zero, setBytes]
      rw [setBytes_getD_untouched (arr.setIfInBounds off b) (off + 1) bs off (by omega) d,
          Array.getD_eq_getD_getElem?,
          Array.getElem?_setIfInBounds_self_of_lt (by simp at hb; omega)]
      rfl
    | succ k =>
      simp only [setBytes, List.getD_cons_succ]
      have heq : off + (k + 1) = (off + 1) + k := by omega
      rw [heq, ih (arr.setIfInBounds off b) (off + 1)
            (by simp only [Array.size_setIfInBounds]; simp at hb; omega) k (by simp at hi; omega)]

private theorem getBytes_setBytes_same (arr : Array Memval) (off : Nat) (cells : List Memval)
    (hb : off + cells.length ≤ arr.size) :
    getBytes (setBytes arr off cells) off cells.length = cells := by
  induction cells generalizing arr off with
  | nil => rfl
  | cons c cs ih =>
    simp only [List.length_cons, getBytes, setBytes, List.cons.injEq]
    refine ⟨?_, ih (arr.setIfInBounds off c) (off + 1) (by simp only [Array.size_setIfInBounds]; simp at hb; omega)⟩
    rw [setBytes_getD_untouched (arr.setIfInBounds off c) (off + 1) cs off (by omega) .undef,
        Array.getD_eq_getD_getElem?, Array.getElem?_setIfInBounds_self_of_lt (by simp at hb; omega)]
    rfl

private theorem getBytes_setBytes_other (arr : Array Memval) (off1 : Nat) (cells : List Memval)
    (off2 n2 : Nat) (hdisj : off2 + n2 ≤ off1 ∨ off1 + cells.length ≤ off2) :
    getBytes (setBytes arr off1 cells) off2 n2 = getBytes arr off2 n2 := by
  induction n2 generalizing off2 with
  | zero => rfl
  | succ k ih =>
    simp only [getBytes]
    rw [setBytes_getD_untouched arr off1 cells off2 (by omega) .undef, ih (off2 + 1) (by omega)]


private theorem natBytes_length (n u : Nat) : (natBytes n u).length = n := by
  induction n generalizing u with
  | zero => rfl
  | succ k ih => simp only [natBytes, List.length_cons, ih]

private theorem encode_length (s : Scalar) : (encode s).length = (chunkOf s).size := by
  cases s with
  | int ty v => simp [encode, chunkOf, Chunk.size, natBytes_length]
  | ptr p => simp [encode, chunkOf, Chunk.size]
  | indet c => simp [encode, chunkOf, Chunk.size]

-- well-formed memory (D1/D2): blocks in strictly increasing, non-overlapping
-- order with at least one byte of gap, every base above the reserved low
-- range, next past every block, and every live block's bytes matching its
-- declared size
def Mem.wf (m : Mem) : Prop :=
  4096 ≤ m.next ∧
  (∀ i (_ : i < m.blocks.size) j (_ : j < m.blocks.size), i < j →
    m.blocks[i].base + m.blocks[i].size < m.blocks[j].base) ∧
  (∀ i (_ : i < m.blocks.size), 4096 ≤ m.blocks[i].base) ∧
  (∀ i (_ : i < m.blocks.size), m.blocks[i].base + m.blocks[i].size < m.next) ∧
  (∀ i (_ : i < m.blocks.size), m.blocks[i].live = true → m.blocks[i].bytes.size = m.blocks[i].size)

theorem wf_empty : Mem.empty.wf :=
  ⟨by simp [Mem.empty], fun _ hi => absurd hi (by simp [Mem.empty]),
   fun _ hi => absurd hi (by simp [Mem.empty]), fun _ hi => absurd hi (by simp [Mem.empty]),
   fun _ hi => absurd hi (by simp [Mem.empty])⟩

/-- info: 'wf_empty' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in #print axioms wf_empty

private theorem round_up_ge (n a : Nat) (h : 1 ≤ a) : n ≤ ((n + a - 1) / a) * a := by
  have key := Nat.div_add_mod (n + a - 1) a
  have hmod : (n + a - 1) % a < a := Nat.mod_lt _ h
  have hcomm : a * ((n + a - 1) / a) = ((n + a - 1) / a) * a := Nat.mul_comm _ _
  omega

theorem alloc_wf (m : Mem) (size align : Nat) (halign : 1 ≤ align) (hwf : m.wf)
    (m' : Mem) (b : BlockId) (halloc : alloc m size align = some (m', b)) :
    m'.wf := by
  obtain ⟨hnext, hgap, hbase4096, hnextabove, hbytes⟩ := hwf
  simp only [alloc] at halloc
  split at halloc
  · simp_all
  · rename_i hfits
    simp only [Option.some.injEq, Prod.mk.injEq] at halloc
    obtain ⟨hm, _⟩ := halloc
    have hbge : m.next ≤ ((m.next + align - 1) / align) * align := round_up_ge m.next align halign
    generalize hbase_def : ((m.next + align - 1) / align) * align = base at *
    subst hm
    refine ⟨by simp; omega, ?_, ?_, ?_, ?_⟩
    all_goals simp only [Array.size_push]
    · intro i hi j hj hij
      rcases Nat.lt_or_ge j m.blocks.size with hjlt | hjge
      · have hilt : i < m.blocks.size := by omega
        simp only [Array.getElem_push_lt hilt, Array.getElem_push_lt hjlt]
        exact hgap i hilt j hjlt hij
      · have hjeq : j = m.blocks.size := by omega
        have hilt : i < m.blocks.size := by omega
        simp only [hjeq, Array.getElem_push_lt hilt, Array.getElem_push_eq]
        have := hnextabove i hilt
        omega
    · intro i hi
      rcases Nat.lt_or_ge i m.blocks.size with hilt | hige
      · simp only [Array.getElem_push_lt hilt]
        exact hbase4096 i hilt
      · have hieq : i = m.blocks.size := by omega
        simp only [hieq, Array.getElem_push_eq]
        omega
    · intro i hi
      rcases Nat.lt_or_ge i m.blocks.size with hilt | hige
      · simp only [Array.getElem_push_lt hilt]
        have := hnextabove i hilt
        omega
      · have hieq : i = m.blocks.size := by omega
        simp only [hieq, Array.getElem_push_eq]
        omega
    · intro i hi hlive
      rcases Nat.lt_or_ge i m.blocks.size with hilt | hige
      · rw [Array.getElem_push_lt hilt] at hlive ⊢
        exact hbytes i hilt hlive
      · have hieq : i = m.blocks.size := by omega
        simp only [hieq, Array.getElem_push_eq, Array.size_replicate]

/-- info: 'alloc_wf' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in #print axioms alloc_wf

-- common pattern for free/setReadOnly/store/storeBytes: updating one block
-- in place, without changing its base or size, preserves well-formedness
private theorem block_update_wf (m : Mem) (b : BlockId) (hwf : m.wf) (h : b < m.blocks.size)
    (blk' : Block) (hbase : blk'.base = m.blocks[b].base) (hsize : blk'.size = m.blocks[b].size)
    (hbytes' : blk'.live = true → blk'.bytes.size = blk'.size) :
    ({ m with blocks := m.blocks.set b blk' h } : Mem).wf := by
  obtain ⟨hnext, hgap, hbase4096, hnextabove, hbytes⟩ := hwf
  refine ⟨hnext, ?_, ?_, ?_, ?_⟩
  · intro i hi j hj hij
    have hi' : i < m.blocks.size := by simpa using hi
    have hj' : j < m.blocks.size := by simpa using hj
    rw [Array.getElem_set h hi, Array.getElem_set h hj]
    by_cases hib : b = i
    · have hbj : ¬ b = j := hib ▸ (Nat.ne_of_lt hij)
      rw [ite_eq_left hib, hbase, hsize, ite_eq_right hbj]
      exact hgap b h j hj' (hib ▸ hij)
    · by_cases hjb : b = j
      · rw [ite_eq_right hib, ite_eq_left hjb, hbase]
        exact hgap i hi' b h (hjb ▸ hij)
      · rw [ite_eq_right hib, ite_eq_right hjb]
        exact hgap i hi' j hj' hij
  · intro i hi
    have hi' : i < m.blocks.size := by simpa using hi
    rw [Array.getElem_set h hi]
    by_cases hib : b = i
    · rw [ite_eq_left hib, hbase]; exact hbase4096 b h
    · rw [ite_eq_right hib]; exact hbase4096 i hi'
  · intro i hi
    have hi' : i < m.blocks.size := by simpa using hi
    rw [Array.getElem_set h hi]
    by_cases hib : b = i
    · rw [ite_eq_left hib, hbase, hsize]; exact hnextabove b h
    · rw [ite_eq_right hib]; exact hnextabove i hi'
  · intro i hi hlive
    have hi' : i < m.blocks.size := by simpa using hi
    rw [Array.getElem_set h hi] at hlive ⊢
    by_cases hib : b = i
    · rw [ite_eq_left hib] at hlive ⊢
      exact hbytes' hlive
    · rw [ite_eq_right hib] at hlive ⊢
      exact hbytes i hi' hlive

theorem free_wf (m : Mem) (b : BlockId) (hwf : m.wf) (m' : Mem) (hfree : free m b = some m') :
    m'.wf := by
  simp only [free] at hfree
  split at hfree
  · rename_i h
    split at hfree
    · rename_i hlive
      simp only [Option.some.injEq] at hfree
      rw [← hfree]
      exact block_update_wf m b hwf h _ rfl rfl (by simp)
    · simp_all
  · simp_all

/-- info: 'free_wf' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in #print axioms free_wf

theorem setReadOnly_wf (m : Mem) (b : BlockId) (hwf : m.wf) : (setReadOnly m b).wf := by
  unfold setReadOnly
  split
  · rename_i h
    exact block_update_wf m b hwf h _ rfl rfl (fun _ => (hwf.2.2.2.2 b h) ‹_›)
  · exact hwf

/-- info: 'setReadOnly_wf' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in #print axioms setReadOnly_wf

theorem setWritable_wf (m : Mem) (b : BlockId) (hwf : m.wf) : (setWritable m b).wf := by
  unfold setWritable
  split
  · rename_i h
    exact block_update_wf m b hwf h _ rfl rfl (fun _ => (hwf.2.2.2.2 b h) ‹_›)
  · exact hwf

/-- info: 'setWritable_wf' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in #print axioms setWritable_wf

theorem setLiteral_wf (m : Mem) (b : BlockId) (hwf : m.wf) : (setLiteral m b).wf := by
  unfold setLiteral
  split
  · rename_i h
    exact block_update_wf m b hwf h _ rfl rfl (fun _ => (hwf.2.2.2.2 b h) ‹_›)
  · exact hwf

/-- info: 'setLiteral_wf' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in #print axioms setLiteral_wf

theorem setEffTy_wf (m : Mem) (b : BlockId) (off : Nat) (ty : CType) (hwf : m.wf) :
    (setEffTy m b off ty).wf := hwf

/-- info: 'setEffTy_wf' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in #print axioms setEffTy_wf

-- the map insert and the running total are the only changes alloc does not
-- already make, and wf mentions neither
theorem heapAlloc_wf (m : Mem) (size : Nat) (loc : Option Loc) (hwf : m.wf)
    (m' : Mem) (b : BlockId) (halloc : heapAlloc m size loc = some (m', b)) :
    m'.wf := by
  simp only [heapAlloc] at halloc
  split at halloc
  · simp_all
  · rename_i m1 b1 ha
    simp only [Option.some.injEq, Prod.mk.injEq] at halloc
    obtain ⟨hm, _⟩ := halloc
    rw [← hm]
    exact alloc_wf m size 16 (by omega) hwf m1 b1 ha

/-- info: 'heapAlloc_wf' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in #print axioms heapAlloc_wf

-- the running total and the dropped effective types (heapTys) are the only
-- changes free does not already make, and wf mentions neither
theorem heapFree_wf (m : Mem) (b : BlockId) (hwf : m.wf) : (heapFree m b).wf := by
  unfold heapFree
  cases h : free m b with
  | none    => exact hwf
  | some m' => exact free_wf m b hwf m' h

/-- info: 'heapFree_wf' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in #print axioms heapFree_wf

theorem store_wf (m : Mem) (p : Ptr) (s : Scalar) (hwf : m.wf) (m' : Mem)
    (hstore : store m p s = .ok m') : m'.wf := by
  simp only [store] at hstore
  split at hstore
  · simp_all
  · rename_i hprov
    split at hstore
    · simp_all
    · rename_i b hprov2
      split at hstore
      · rename_i h
        split at hstore
        · simp_all
        · split at hstore
          · simp_all
          · split at hstore
            · simp_all
            · rename_i hlive hinrange hro
              have hlive' : m.blocks[b].live = true := by simp_all
              simp only [Except.ok.injEq] at hstore
              rw [← hstore]
              refine block_update_wf m b hwf h _ rfl rfl (fun _ => ?_)
              rw [setBytes_size]
              exact hwf.2.2.2.2 b h hlive'
      · simp_all

/-- info: 'store_wf' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in #print axioms store_wf

theorem storeBytes_wf (m : Mem) (p : Ptr) (bs : List Memval) (hwf : m.wf) (m' : Mem)
    (hstore : storeBytes m p bs = .ok m') : m'.wf := by
  simp only [storeBytes] at hstore
  split at hstore
  · simp_all
  · rename_i hprov
    split at hstore
    · simp_all
    · rename_i b hprov2
      split at hstore
      · rename_i h
        split at hstore
        · simp_all
        · split at hstore
          · simp_all
          · split at hstore
            · simp_all
            · rename_i hlive hinrange hro
              have hlive' : m.blocks[b].live = true := by simp_all
              simp only [Except.ok.injEq] at hstore
              rw [← hstore]
              refine block_update_wf m b hwf h _ rfl rfl (fun _ => ?_)
              rw [setBytes_size]
              exact hwf.2.2.2.2 b h hlive'
      · simp_all

/-- info: 'storeBytes_wf' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in #print axioms storeBytes_wf

theorem load_store_same (m m' : Mem) (p : Ptr) (s : Scalar) (hwf : m.wf) (hswf : s.wf)
    (hstore : store m p s = .ok m') :
    load m' (chunkOf s) p = .ok s := by
  simp only [store] at hstore
  split at hstore
  · simp_all
  · rename_i hne
    split at hstore
    · simp_all
    · rename_i b hprov2
      split at hstore
      · rename_i h
        split at hstore
        · simp_all
        · split at hstore
          · simp_all
          · split at hstore
            · simp_all
            · rename_i hlive hinrange hro
              have hlive' : m.blocks[b].live = true := by simp_all
              have hinrange' : inRange m.blocks[b] p.addr (chunkOf s).size = true := by simp_all
              have hsizeeq : m.blocks[b].bytes.size = m.blocks[b].size := hwf.2.2.2.2 b h hlive'
              simp only [Except.ok.injEq] at hstore
              simp only [load, hne, hprov2]
              rw [← hstore]
              have hb' : ∀ blk' : Block, b < (m.blocks.set b blk' h).size :=
                fun _ => by rw [Array.size_set]; exact h
              rw [dite_eq_left (hb' _), Array.getElem_set_self h]
              generalize hblkdef :
                ({ base := m.blocks[b].base, size := m.blocks[b].size, live := m.blocks[b].live,
                   readOnly := m.blocks[b].readOnly, literal := m.blocks[b].literal,
                   bytes := setBytes m.blocks[b].bytes (p.addr - m.blocks[b].base) (encode s) } :
                 Block) = blk' at *
              have hbase2 : blk'.base = m.blocks[b].base := by rw [← hblkdef]
              have hsize2 : blk'.size = m.blocks[b].size := by rw [← hblkdef]
              have hlive2 : blk'.live = m.blocks[b].live := by rw [← hblkdef]
              have hbytes2 : blk'.bytes = setBytes m.blocks[b].bytes (p.addr - m.blocks[b].base) (encode s) := by
                rw [← hblkdef]
              rw [inRange_congr blk' m.blocks[b] hbase2 hsize2, hlive2]
              simp only [Bool.not_eq_true'] at *
              rw [ite_eq_right (show m.blocks[b].live ≠ false by simp [hlive'])]
              rw [ite_eq_right (show ¬ inRange m.blocks[b] p.addr (chunkOf s).size = false by simp [hinrange'])]
              have hoff : p.addr - m.blocks[b].base + (encode s).length ≤ m.blocks[b].bytes.size := by
                simp only [inRange, Bool.and_eq_true, decide_eq_true_eq] at hinrange'
                rw [encode_length, hsizeeq]
                omega
              rw [hbytes2, hbase2, ← encode_length, getBytes_setBytes_same _ _ _ hoff]
              exact decode_encode s hswf
      · simp_all

/-- info: 'load_store_same' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in #print axioms load_store_same

theorem load_store_other (m m' : Mem) (p p2 : Ptr) (s : Scalar) (c2 : Chunk)
    (hstore : store m p s = .ok m')
    (hdisj : p.prov ≠ p2.prov ∨
      p2.addr + c2.size ≤ p.addr ∨ p.addr + (chunkOf s).size ≤ p2.addr) :
    load m' c2 p2 = load m c2 p2 := by
  simp only [store] at hstore
  split at hstore
  · simp_all
  · rename_i hne0
    split at hstore
    · simp_all
    · rename_i b hprov2
      split at hstore
      · rename_i h
        split at hstore
        · simp_all
        · split at hstore
          · simp_all
          · split at hstore
            · simp_all
            · rename_i hlive hinrange hro
              have hlive' : m.blocks[b].live = true := by simp_all
              have hinrange' : inRange m.blocks[b] p.addr (chunkOf s).size = true := by simp_all
              simp only [Except.ok.injEq] at hstore
              rw [← hstore]
              generalize hblkdef :
                ({ base := m.blocks[b].base, size := m.blocks[b].size, live := m.blocks[b].live,
                   readOnly := m.blocks[b].readOnly, literal := m.blocks[b].literal,
                   bytes := setBytes m.blocks[b].bytes (p.addr - m.blocks[b].base) (encode s) } :
                 Block) = blk' at *
              have hbase2 : blk'.base = m.blocks[b].base := by rw [← hblkdef]
              have hsize2 : blk'.size = m.blocks[b].size := by rw [← hblkdef]
              have hlive2 : blk'.live = m.blocks[b].live := by rw [← hblkdef]
              have hbytes2 : blk'.bytes = setBytes m.blocks[b].bytes (p.addr - m.blocks[b].base) (encode s) := by
                rw [← hblkdef]
              simp only [load]
              by_cases haddr0 : p2.addr = 0
              · rw [ite_eq_left haddr0]
                rw [ite_eq_left haddr0]
              · rw [ite_eq_right haddr0]
                rw [ite_eq_right haddr0]
                cases hp2 : p2.prov with
                | none => rfl
                | some b2 =>
                  dsimp only
                  by_cases hb2 : b2 < m.blocks.size
                  · have hb2' : b2 < (m.blocks.set b blk' h).size := by rw [Array.size_set]; exact hb2
                    rw [dite_eq_left hb2']
                    rw [dite_eq_left hb2]
                    rw [Array.getElem_set h hb2']
                    by_cases hbeq : b = b2
                    · subst hbeq
                      rw [ite_eq_left rfl]
                      have hpeq : p.prov = p2.prov := by rw [hprov2, hp2]
                      have hdisjbytes :
                          p2.addr + c2.size ≤ p.addr ∨ p.addr + (chunkOf s).size ≤ p2.addr :=
                        hdisj.resolve_left (fun hd => hd hpeq)
                      rw [inRange_congr blk' m.blocks[b] hbase2 hsize2, hlive2]
                      simp only [Bool.not_eq_true'] at *
                      by_cases hl2 : m.blocks[b].live = true
                      · rw [ite_eq_right (show m.blocks[b].live ≠ false by simp [hl2])]
                        rw [ite_eq_right (show m.blocks[b].live ≠ false by simp [hl2])]
                        by_cases hir2 : inRange m.blocks[b] p2.addr c2.size = true
                        · rw [ite_eq_right (show ¬ inRange m.blocks[b] p2.addr c2.size = false by simp [hir2])]
                          rw [ite_eq_right (show ¬ inRange m.blocks[b] p2.addr c2.size = false by simp [hir2])]
                          have hoff :
                              p2.addr - m.blocks[b].base + c2.size ≤ p.addr - m.blocks[b].base ∨
                              p.addr - m.blocks[b].base + (encode s).length ≤ p2.addr - m.blocks[b].base := by
                            simp only [inRange, Bool.and_eq_true, decide_eq_true_eq] at hinrange' hir2
                            rw [encode_length]
                            omega
                          rw [hbytes2, hbase2, getBytes_setBytes_other _ _ _ _ _ hoff]
                        · rw [ite_eq_left (by simpa using hir2)]
                          rw [ite_eq_left (by simpa using hir2)]
                      · rw [ite_eq_left (by simpa using hl2)]
                        rw [ite_eq_left (by simpa using hl2)]
                    · rw [ite_eq_right hbeq]
                  · have hb2'' : ¬ b2 < (m.blocks.set b blk' h).size := by rw [Array.size_set]; exact hb2
                    rw [dite_eq_right hb2'']
                    rw [dite_eq_right hb2]
      · simp_all

/-- info: 'load_store_other' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in #print axioms load_store_other

theorem loadBytes_storeBytes_same (m m' : Mem) (p : Ptr) (bs : List Memval) (hwf : m.wf)
    (hstore : storeBytes m p bs = .ok m') :
    loadBytes m' p bs.length = .ok bs := by
  simp only [storeBytes] at hstore
  split at hstore
  · simp_all
  · rename_i hne
    split at hstore
    · simp_all
    · rename_i b hprov2
      split at hstore
      · rename_i h
        split at hstore
        · simp_all
        · split at hstore
          · simp_all
          · split at hstore
            · simp_all
            · rename_i hlive hinrange hro
              have hlive' : m.blocks[b].live = true := by simp_all
              have hinrange' : inRange m.blocks[b] p.addr bs.length = true := by simp_all
              have hsizeeq : m.blocks[b].bytes.size = m.blocks[b].size := hwf.2.2.2.2 b h hlive'
              simp only [Except.ok.injEq] at hstore
              simp only [loadBytes, hne, hprov2]
              rw [← hstore]
              have hb' : ∀ blk' : Block, b < (m.blocks.set b blk' h).size :=
                fun _ => by rw [Array.size_set]; exact h
              rw [dite_eq_left (hb' _), Array.getElem_set_self h]
              generalize hblkdef :
                ({ base := m.blocks[b].base, size := m.blocks[b].size, live := m.blocks[b].live,
                   readOnly := m.blocks[b].readOnly, literal := m.blocks[b].literal,
                   bytes := setBytes m.blocks[b].bytes (p.addr - m.blocks[b].base) bs } :
                 Block) = blk' at *
              have hbase2 : blk'.base = m.blocks[b].base := by rw [← hblkdef]
              have hsize2 : blk'.size = m.blocks[b].size := by rw [← hblkdef]
              have hlive2 : blk'.live = m.blocks[b].live := by rw [← hblkdef]
              have hbytes2 : blk'.bytes = setBytes m.blocks[b].bytes (p.addr - m.blocks[b].base) bs := by
                rw [← hblkdef]
              rw [inRange_congr blk' m.blocks[b] hbase2 hsize2, hlive2]
              simp only [Bool.not_eq_true'] at *
              rw [ite_eq_right (show m.blocks[b].live ≠ false by simp [hlive'])]
              rw [ite_eq_right (show ¬ inRange m.blocks[b] p.addr bs.length = false by simp [hinrange'])]
              have hoff : p.addr - m.blocks[b].base + bs.length ≤ m.blocks[b].bytes.size := by
                simp only [inRange, Bool.and_eq_true, decide_eq_true_eq] at hinrange'
                rw [hsizeeq]
                omega
              rw [hbytes2, hbase2, getBytes_setBytes_same _ _ _ hoff]
              simp
      · simp_all

/-- info: 'loadBytes_storeBytes_same' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in #print axioms loadBytes_storeBytes_same

theorem loadBytes_storeBytes_other (m m' : Mem) (p p2 : Ptr) (bs : List Memval) (n2 : Nat)
    (hstore : storeBytes m p bs = .ok m')
    (hdisj : p.prov ≠ p2.prov ∨ p2.addr + n2 ≤ p.addr ∨ p.addr + bs.length ≤ p2.addr) :
    loadBytes m' p2 n2 = loadBytes m p2 n2 := by
  simp only [storeBytes] at hstore
  split at hstore
  · simp_all
  · rename_i hne0
    split at hstore
    · simp_all
    · rename_i b hprov2
      split at hstore
      · rename_i h
        split at hstore
        · simp_all
        · split at hstore
          · simp_all
          · split at hstore
            · simp_all
            · rename_i hlive hinrange hro
              have hlive' : m.blocks[b].live = true := by simp_all
              have hinrange' : inRange m.blocks[b] p.addr bs.length = true := by simp_all
              simp only [Except.ok.injEq] at hstore
              rw [← hstore]
              generalize hblkdef :
                ({ base := m.blocks[b].base, size := m.blocks[b].size, live := m.blocks[b].live,
                   readOnly := m.blocks[b].readOnly, literal := m.blocks[b].literal,
                   bytes := setBytes m.blocks[b].bytes (p.addr - m.blocks[b].base) bs } :
                 Block) = blk' at *
              have hbase2 : blk'.base = m.blocks[b].base := by rw [← hblkdef]
              have hsize2 : blk'.size = m.blocks[b].size := by rw [← hblkdef]
              have hlive2 : blk'.live = m.blocks[b].live := by rw [← hblkdef]
              have hbytes2 : blk'.bytes = setBytes m.blocks[b].bytes (p.addr - m.blocks[b].base) bs := by
                rw [← hblkdef]
              simp only [loadBytes]
              by_cases haddr0 : p2.addr = 0
              · rw [ite_eq_left haddr0]
                rw [ite_eq_left haddr0]
              · rw [ite_eq_right haddr0]
                rw [ite_eq_right haddr0]
                cases hp2 : p2.prov with
                | none => rfl
                | some b2 =>
                  dsimp only
                  by_cases hb2 : b2 < m.blocks.size
                  · have hb2' : b2 < (m.blocks.set b blk' h).size := by rw [Array.size_set]; exact hb2
                    rw [dite_eq_left hb2']
                    rw [dite_eq_left hb2]
                    rw [Array.getElem_set h hb2']
                    by_cases hbeq : b = b2
                    · subst hbeq
                      rw [ite_eq_left rfl]
                      have hpeq : p.prov = p2.prov := by rw [hprov2, hp2]
                      have hdisjbytes :
                          p2.addr + n2 ≤ p.addr ∨ p.addr + bs.length ≤ p2.addr :=
                        hdisj.resolve_left (fun hd => hd hpeq)
                      rw [inRange_congr blk' m.blocks[b] hbase2 hsize2, hlive2]
                      simp only [Bool.not_eq_true'] at *
                      by_cases hl2 : m.blocks[b].live = true
                      · rw [ite_eq_right (show m.blocks[b].live ≠ false by simp [hl2])]
                        rw [ite_eq_right (show m.blocks[b].live ≠ false by simp [hl2])]
                        by_cases hir2 : inRange m.blocks[b] p2.addr n2 = true
                        · rw [ite_eq_right (show ¬ inRange m.blocks[b] p2.addr n2 = false by simp [hir2])]
                          rw [ite_eq_right (show ¬ inRange m.blocks[b] p2.addr n2 = false by simp [hir2])]
                          have hoff :
                              p2.addr - m.blocks[b].base + n2 ≤ p.addr - m.blocks[b].base ∨
                              p.addr - m.blocks[b].base + bs.length ≤ p2.addr - m.blocks[b].base := by
                            simp only [inRange, Bool.and_eq_true, decide_eq_true_eq] at hinrange' hir2
                            omega
                          rw [hbytes2, hbase2, getBytes_setBytes_other _ _ _ _ _ hoff]
                        · rw [ite_eq_left (by simpa using hir2)]
                          rw [ite_eq_left (by simpa using hir2)]
                      · rw [ite_eq_left (by simpa using hl2)]
                        rw [ite_eq_left (by simpa using hl2)]
                    · rw [ite_eq_right hbeq]
                  · have hb2'' : ¬ b2 < (m.blocks.set b blk' h).size := by rw [Array.size_set]; exact hb2
                    rw [dite_eq_right hb2'']
                    rw [dite_eq_right hb2]
      · simp_all

/-- info: 'loadBytes_storeBytes_other' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in #print axioms loadBytes_storeBytes_other

theorem load_alloc_unchanged (m m' : Mem) (size align : Nat) (bid : BlockId) (p : Ptr) (c : Chunk)
    (halloc : alloc m size align = some (m', bid)) (hp : p.prov ≠ some bid) :
    load m' c p = load m c p := by
  simp only [alloc] at halloc
  split at halloc
  · simp_all
  · simp only [Option.some.injEq, Prod.mk.injEq] at halloc
    obtain ⟨hm, hbid⟩ := halloc
    subst hbid
    subst hm
    simp only [load]
    by_cases haddr0 : p.addr = 0
    · rw [ite_eq_left haddr0]
      rw [ite_eq_left haddr0]
    · rw [ite_eq_right haddr0]
      rw [ite_eq_right haddr0]
      cases hpprov : p.prov with
      | none => rfl
      | some b2 =>
        dsimp only
        have hne : b2 ≠ m.blocks.size := fun heq => hp (by rw [hpprov, heq])
        generalize hnbdef : ({ base := ((m.next + align - 1) / align) * align, size := size, live := true, readOnly := false, bytes := Array.replicate size Memval.undef } : Block) = nb at *
        by_cases hb2 : b2 < m.blocks.size
        · have hb2' : b2 < (m.blocks.push nb).size := by rw [Array.size_push]; exact Nat.lt_succ_of_lt hb2
          rw [dite_eq_left hb2']
          rw [dite_eq_left hb2]
          rw [Array.getElem_push_lt hb2]
        · have hb2' : ¬ b2 < (m.blocks.push nb).size := by
            rw [Array.size_push]
            intro hc
            exact hne (Nat.le_antisymm (Nat.le_of_lt_succ hc) (Nat.le_of_not_lt hb2))
          rw [dite_eq_right hb2']
          rw [dite_eq_right hb2]

/-- info: 'load_alloc_unchanged' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in #print axioms load_alloc_unchanged

private theorem getBytes_replicate_undef (size off n : Nat) :
    getBytes (Array.replicate size Memval.undef) off n = List.replicate n Memval.undef := by
  induction n generalizing off with
  | zero => rfl
  | succ k ih =>
    simp only [getBytes, List.replicate_succ, ih, List.cons.injEq, and_true]
    rw [Array.getD_eq_getD_getElem?, Array.getElem?_replicate]
    split <;> rfl

theorem load_alloc_same (m m' : Mem) (size align : Nat) (bid : BlockId) (p : Ptr) (c : Chunk)
    (hwf : m.wf) (halign : 1 ≤ align)
    (halloc : alloc m size align = some (m', bid))
    (hp : p.prov = some bid)
    (hlo : m'.next - size - 1 ≤ p.addr) (hhi : p.addr + c.size ≤ m'.next - 1) :
    load m' c p = .ok (.indet c) := by
  simp only [alloc] at halloc
  split at halloc
  · simp_all
  · rename_i hfits
    simp only [Option.some.injEq, Prod.mk.injEq] at halloc
    obtain ⟨hm, hbid⟩ := halloc
    subst hbid
    have hbge : m.next ≤ ((m.next + align - 1) / align) * align := round_up_ge m.next align halign
    subst hm
    dsimp only at hlo hhi
    have haddr0 : ¬ p.addr = 0 := by have := hwf.1; omega
    simp only [load, hp, haddr0]
    generalize hnbdef : ({ base := ((m.next + align - 1) / align) * align, size := size, live := true, readOnly := false, bytes := Array.replicate size Memval.undef } : Block) = nb at *
    have hb' : m.blocks.size < (m.blocks.push nb).size := by rw [Array.size_push]; omega
    rw [dite_eq_left hb']
    rw [Array.getElem_push_eq]
    have hnblive : nb.live = true := by rw [← hnbdef]
    have hnbbase : nb.base = ((m.next + align - 1) / align) * align := by rw [← hnbdef]
    have hnbsize : nb.size = size := by rw [← hnbdef]
    have hnbbytes : nb.bytes = Array.replicate size Memval.undef := by rw [← hnbdef]
    simp only [Bool.not_eq_true'] at *
    rw [ite_eq_right (show nb.live ≠ false by simp [hnblive])]
    have hir : inRange nb p.addr c.size = true := by
      simp only [inRange, Bool.and_eq_true, decide_eq_true_eq, hnbbase, hnbsize]
      omega
    rw [ite_eq_right (show ¬ inRange nb p.addr c.size = false by simp [hir])]
    rw [hnbbytes, hnbbase]
    rw [getBytes_replicate_undef]
    exact decode_encode (.indet c) trivial

/-- info: 'load_alloc_same' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in #print axioms load_alloc_same

theorem load_free (m m' : Mem) (b : BlockId) (p : Ptr) (c : Chunk)
    (hfree : free m b = some m') (hp : p.prov = some b) (haddr0 : ¬ p.addr = 0) :
    load m' c p = .error .dead := by
  simp only [free] at hfree
  split at hfree
  · rename_i h
    split at hfree
    · rename_i hliveSplit
      simp only [Option.some.injEq] at hfree
      rw [← hfree]
      simp only [load, hp, haddr0]
      have hb' : b < (m.blocks.set b { m.blocks[b] with live := false, bytes := #[] } h).size := by
        rw [Array.size_set]; exact h
      rw [dite_eq_left hb']
      rw [Array.getElem_set_self h]
      simp
    · simp_all
  · simp_all

/-- info: 'load_free' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in #print axioms load_free

theorem load_free_other (m m' : Mem) (b : BlockId) (p : Ptr) (c : Chunk)
    (hfree : free m b = some m') (hne : p.prov ≠ some b) :
    load m' c p = load m c p := by
  simp only [free] at hfree
  split at hfree
  · rename_i h
    split at hfree
    · rename_i hliveSplit
      simp only [Option.some.injEq] at hfree
      rw [← hfree]
      simp only [load]
      by_cases haddr0 : p.addr = 0
      · rw [ite_eq_left haddr0]
        rw [ite_eq_left haddr0]
      · rw [ite_eq_right haddr0]
        rw [ite_eq_right haddr0]
        cases hpprov : p.prov with
        | none => rfl
        | some b2 =>
          dsimp only
          have hbne : b ≠ b2 := fun heq => hne (by rw [hpprov, heq])
          by_cases hb2 : b2 < m.blocks.size
          · have hb2' : b2 < (m.blocks.set b { m.blocks[b] with live := false, bytes := #[] } h).size := by
              rw [Array.size_set]; exact hb2
            rw [dite_eq_left hb2']
            rw [dite_eq_left hb2]
            rw [Array.getElem_set h hb2']
            rw [ite_eq_right hbne]
          · have hb2' : ¬ b2 < (m.blocks.set b { m.blocks[b] with live := false, bytes := #[] } h).size := by
              rw [Array.size_set]; exact hb2
            rw [dite_eq_right hb2']
            rw [dite_eq_right hb2]
    · simp_all
  · simp_all

/-- info: 'load_free_other' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in #print axioms load_free_other

private def exPtr0 : Ptr := { addr := 2 ^ 32 + 4096, prov := some 0 }
private def exPtr1 : Ptr := { addr := 2 ^ 32 + 4113, prov := some 1 }
private def exInt : Scalar := .int ⟨true, .int_⟩ 42
private def exPtrVal : Scalar := .ptr exPtr0
private def exLongVal : Scalar := .int ⟨true, .long_⟩ 0x1234

-- sanity: two allocations and the one-byte gap between them (D2); store/load an
-- int and a pointer; a stored pointer read back at an integer chunk gives its
-- address bytes with no provenance; plain bytes read at the pointer chunk
-- carry no provenance; a load after free fails; a block's effective type is
-- recorded at its offset and read back (6.5p6)
#guard match alloc Mem.empty 16 1 with
  | none => false
  | some (m1, b1) =>
    match alloc m1 16 1 with
    | none => false
    | some (m2, b2) =>
      b1 == 0 && b2 == 1 &&
      (match (setEffTy m2 b1 0 (.scalar ⟨true, .int_⟩ false)).effTys[b1]? with
        | some ts => ts == [(0, .scalar ⟨true, .int_⟩ false)]
        | none    => false) &&
      (match m2.blocks[0]?, m2.blocks[1]? with
        | some blk0, some blk1 => blk0.base == 2 ^ 32 + 4096 && blk1.base == 2 ^ 32 + 4096 + 16 + 1
        | _, _ => false) &&
      match store m2 exPtr0 exInt with
      | .error _ => false
      | .ok m3 =>
        (match load m3 (chunkOf exInt) exPtr0 with
          | .ok s => s == exInt
          | .error _ => false) &&
        match store m3 exPtr1 exPtrVal with
        | .error _ => false
        | .ok m4 =>
          (match load m4 (chunkOf exPtrVal) exPtr1 with
            | .ok s => s == exPtrVal
            | .error _ => false) &&
          (match load m4 (.int ⟨true, .long_⟩) exPtr1 with
            | .ok s => s == .int ⟨true, .long_⟩ (2 ^ 32 + 4096)
            | .error _ => false) &&
          match store m4 exPtr1 exLongVal with
          | .error _ => false
          | .ok m5 =>
            (match load m5 .ptr exPtr1 with
              | .ok (.ptr p) => p.addr == 0x1234 && p.prov == none
              | _ => false) &&
            match free m2 0 with
            | none => false
            | some m6 =>
              match load m6 (chunkOf exInt) exPtr0 with
              | .error .dead => true
              | _ => false

-- sanity: an allocation (7.22.3) is recorded in heaps under the location of
-- its call, its base a multiple of 16, its bytes indeterminate; free of it
-- gives a memory once, and the block stays recorded, so a second free gives
-- none
#guard match heapAlloc Mem.empty 12 (some ⟨none, 7, none⟩) with
  | none => false
  | some (m1, b) =>
    (m1.heaps[b]? == some (some ⟨none, 7, none⟩)) &&
    ((m1.blocks[b]?.map (·.base)).getD 0 % 16 == 0) &&
    (match load m1 (.int ⟨true, .int_⟩) ⟨(m1.blocks[b]?.map (·.base)).getD 0, some b⟩ with
      | .ok (.indet _) => true
      | _              => false) &&
    (match free m1 b with
      | none    => false
      | some m2 => m2.heaps.contains b && (free m2 b).isNone)

-- sanity: the live total takes an allocation's bytes and gives them back on
-- the free, and a block that is not live leaves it alone
#guard match heapAlloc Mem.empty 12 none with
  | none => false
  | some (m1, b) =>
    m1.heapLive == 12 && (heapFree m1 b).heapLive == 0 &&
      (heapFree (heapFree m1 b) b).heapLive == 0

-- sanity: _Bool byte 2 is not a valid _Bool representation (C11 6.2.6.1p5)
#guard match decode (.int ⟨false, .bool_⟩) [.byte (2 : Fin 256)] with
  | .error .invalidBool => true
  | _ => false
