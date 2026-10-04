import CSemantics.LitType

-- Static type context
structure TyCtx where
  vars  : List (String × CType)
  funcs : List (String × CFunc)

-- Static type errors
inductive TypeError where
  | UnboundVar      (name : String)
  | UnknownEnum     (name : String)
  | NotScalar       (ty : CType)
  | NotArithmetic   (ty : CType)
  | NotLvalue       (e : CExpr)
  | ArityMismatch   (callee : String) (expected got : Nat)
  | ArgType         (callee : String) (i : Nat)
  | BadCast         (ty : CType)
  | Unrepresentable (v : Int) (radix : LitRadix) (suffix : String)
  | AssignToConst   (name : String)
  deriving Repr

-- C11 6.3.1.1 integer promotion: sub-int ranks → signed int
def promoteType (it : IntType) : IntType :=
  match it.rank with
  | .bool_ | .char_ | .plainChar_ | .short_ => ⟨true, .int_⟩
  | _                                         => it

-- Usual arithmetic conversions (C11 6.3.1.8): promote both, pick wider/unsigned
def convType (a b : IntType) : IntType :=
  let a' := promoteType a
  let b' := promoteType b
  if a' == b' then a'
  else
    -- rank ordering: int < long < longLong
    let rankOrd : Rank → Nat
      | .bool_      => 0
      | .char_      => 1
      | .plainChar_ => 1
      | .short_     => 2
      | .int_       => 3
      | .long_      => 4
      | .longLong_  => 5
    let ra := rankOrd a'.rank
    let rb := rankOrd b'.rank
    if ra == rb then
      -- same rank: if either is unsigned, result is unsigned
      ⟨a'.signed && b'.signed, a'.rank⟩
    else if ra > rb then
      -- a has higher rank: if a is unsigned, result unsigned a; else if b unsigned and same width, unsigned a
      if !a'.signed then a'
      else if !b'.signed then ⟨false, a'.rank⟩
      else a'
    else
      -- b has higher rank (symmetric)
      if !b'.signed then b'
      else if !a'.signed then ⟨false, b'.rank⟩
      else b'

-- Resolve a CType to its effective scalar IntType (enum → int)
private def resolveIntType (enums : List (String × Int)) (ty : CType) :
    Except TypeError IntType :=
  match ty with
  | .scalar it _  => .ok it
  | .array _      => .error (.NotScalar ty)
  | .enum n       =>
    if enums.any (fun p => p.1 == n) then .ok ⟨true, .int_⟩
    else .error (.UnknownEnum n)

-- Check call argument types against parameter types; ArgType on mismatch
private def checkCallArgs (name : String) (params : List Param)
    (argTys : List CType) (i : Nat) : Except TypeError Unit :=
  match params, argTys with
  | [], [] => .ok ()
  | p :: ps, t :: ts =>
    (match p.ty, t with
     | .array _, .scalar _ _ | .scalar _ _, .array _ => .error (.ArgType name i)
     | .array pElem, .array aElem =>
       if pElem == aElem then .ok () else .error (.ArgType name i)
     | _, _ => .ok ()) *>
    checkCallArgs name ps ts (i + 1)
  | _, _ => .ok ()

-- Static type of an expression; does NOT require core-normal form.
-- termination: call args handled via List.attach membership proof.
def typeOf (ctx : TyCtx) (enums : List (String × Int)) :
    CExpr → Except TypeError CType
  | .intlit v r s =>
    match literalType x86_64 r s v with
    | .some ty => .ok (.scalar ty false)
    | .none    => .error (.Unrepresentable v r s)
  | .var n =>
    match ctx.vars.find? (fun p => p.1 == n) with
    | .some (_, ty) => .ok ty
    | .none         => .error (.UnboundVar n)
  | .enumConst n =>
    if enums.any (fun p => p.1 == n) then .ok (.scalar ⟨true, .int_⟩ false)
    else .error (.UnboundVar n)
  | .cast ty e =>
    -- cast to a scalar type is always valid if operand is scalar
    match ty with
    | .scalar _ _ | .enum _ =>
      typeOf ctx enums e >>= fun srcTy =>
        resolveIntType enums srcTy *> .ok ty
    | .array _ => .error (.BadCast ty)
  | .binop _ l r =>
    typeOf ctx enums l >>= fun lTy =>
    typeOf ctx enums r >>= fun rTy =>
    resolveIntType enums lTy >>= fun li =>
    resolveIntType enums rTy >>= fun ri =>
    .ok (.scalar (convType li ri) false)
  | .unop _ e =>
    typeOf ctx enums e >>= fun ty =>
    resolveIntType enums ty >>= fun it =>
    .ok (.scalar (promoteType it) false)
  | .index b i =>
    typeOf ctx enums b >>= fun ty =>
    match ty with
    | .array it =>
      typeOf ctx enums i >>= fun iTy =>
      resolveIntType enums iTy *>
      .ok (.scalar it false)
    | _ => .error (.NotScalar ty)
  | .ternary c t f =>
    typeOf ctx enums c >>= fun cTy =>
    resolveIntType enums cTy *>
    typeOf ctx enums t >>= fun tTy =>
    typeOf ctx enums f >>= fun fTy =>
    resolveIntType enums tTy >>= fun ti =>
    resolveIntType enums fTy >>= fun fi =>
    .ok (.scalar (convType ti fi) false)
  | .comma _ b => typeOf ctx enums b
  | .incdec _ _ tgt =>
    typeOf ctx enums tgt >>= fun ty =>
    resolveIntType enums ty >>= fun it =>
    (match ty with
     | .scalar _ true =>
       match tgt with
       | .var n => .error (.AssignToConst n)
       | _      => .ok ()
     | _ => .ok ()) *>
    .ok (.scalar it false)
  | .assign _ lhs rhs =>
    -- lvalue check: only var and index are assignable
    (match lhs with
     | .var _ | .index _ _ => .ok ()
     | e => .error (.NotLvalue e)) *>
    typeOf ctx enums lhs >>= fun lTy =>
    typeOf ctx enums rhs >>= fun rTy =>
    resolveIntType enums lTy *>
    resolveIntType enums rTy *>
    -- const-target check
    (match lTy with
     | .scalar _ true =>
       match lhs with
       | .var n => .error (.AssignToConst n)
       | _      => .ok lTy
     | _ => .ok lTy)
  | .call name args =>
    match ctx.funcs.find? (fun p => p.1 == name) with
    | .none => .error (.UnboundVar name)
    | .some (_, cf) =>
      if args.length ≠ cf.params.length then
        .error (.ArityMismatch name cf.params.length args.length)
      else
        (args.attach.mapM (fun ⟨a, _⟩ => typeOf ctx enums a) : Except TypeError (List CType)) >>=
        fun argTys =>
        checkCallArgs name cf.params argTys 0 *>
        .ok cf.ret
termination_by e => sizeOf e
decreasing_by
  all_goals first
    | (have h := List.sizeOf_lt_of_mem ‹_ ∈ (_ : List CExpr)›; simp at h ⊢; omega)
    | simp_wf; omega
