import CSemantics.LitType

-- Static type context
structure TyCtx where
  vars  : List (String × CType)
  funcs : List (String × CFunc)

-- declared (name, type) pairs anywhere in a statement; flow-insensitive, no
-- ordering check. Seeds a function's TyCtx.vars (Elab.lean's elaborator,
-- Validate.lean's checkConversions); Validate.lean's declaredNames (names
-- only, for its scope check) is defined from this.
def declaredTypes : CStmt → List (String × CType)
  | .decl n ty _   => [(n, ty)]
  | .ite _ thn els =>
      thn.attach.flatMap (fun ⟨s, _⟩ => declaredTypes s) ++
      (match els with
       | .none    => []
       | .some ls => ls.attach.flatMap (fun ⟨s, _⟩ => declaredTypes s))
  | .whl _ body     => body.attach.flatMap (fun ⟨s, _⟩ => declaredTypes s)
  | .dowhile _ body => body.attach.flatMap (fun ⟨s, _⟩ => declaredTypes s)
  | .for_ ini _ _ body =>
      (match ini with | .none => [] | .some s => declaredTypes s) ++
      body.attach.flatMap (fun ⟨s, _⟩ => declaredTypes s)
  | .switch _ cases =>
      cases.attach.flatMap (fun ⟨c, _⟩ =>
        match c with
        | .mk _ body => body.attach.flatMap (fun ⟨s, _⟩ => declaredTypes s))
  | .codeLoc _ s => declaredTypes s
  | _ => []
termination_by s => sizeOf s
decreasing_by
  all_goals first
    | (have h1 := List.sizeOf_lt_of_mem ‹_ ∈ (_ : List CStmt)›
       have h2 := List.sizeOf_lt_of_mem ‹_ ∈ (_ : List CCase)›
       simp at h1 h2 ⊢; omega)
    | (have h := List.sizeOf_lt_of_mem ‹_ ∈ (_ : List CStmt)›; simp at h ⊢; omega)
    | simp_wf; omega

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

-- Usual arithmetic conversions (C11 6.3.1.8): promote both, then the common
-- result type from Runtime.lean's usualArithType — shared with Eval.lean's
-- conv so the static and dynamic results cannot drift.
def convType (a b : IntType) : IntType :=
  usualArithType x86_64 (promoteType a) (promoteType b)

-- Resolve a CType to its effective scalar IntType (enum → int, C11 6.7.2.2):
-- enumTypes is the program's enum tag names (CProgram.enums, by .name), not
-- enumerator member names — mirrors Validate.lean's checkCType/enumTypes.
def resolveIntType (enumTypes : List String) (ty : CType) :
    Except TypeError IntType :=
  match ty with
  | .scalar it _  => .ok it
  | .array _      => .error (.NotScalar ty)
  | .enum n       =>
    if enumTypes.contains n then .ok ⟨true, .int_⟩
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
-- enumConsts: enumerator member names (for .enumConst lookup).
-- enumTypes: enum tag names (for resolving .enum CType to an IntType).
-- Both are flattened once from CProgram.enums by the caller, same split as
-- Validate.lean's validate (enumConsts/enumTypes there).
-- termination: call args handled via List.attach membership proof.
def typeOf (ctx : TyCtx) (enumConsts enumTypes : List String) :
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
    if enumConsts.contains n then .ok (.scalar ⟨true, .int_⟩ false)
    else .error (.UnboundVar n)
  | .cast ty e =>
    -- cast to a scalar type is always valid if operand is scalar
    match ty with
    | .scalar _ _ | .enum _ =>
      typeOf ctx enumConsts enumTypes e >>= fun srcTy =>
        resolveIntType enumTypes srcTy *> .ok ty
    | .array _ => .error (.BadCast ty)
  | .binop op l r =>
    typeOf ctx enumConsts enumTypes l >>= fun lTy =>
    typeOf ctx enumConsts enumTypes r >>= fun rTy =>
    resolveIntType enumTypes lTy >>= fun li =>
    resolveIntType enumTypes rTy >>= fun ri =>
    -- C11 6.5.7p3: shifts promote each operand separately; the result has
    -- the promoted left operand's type, not conv's common type.
    -- C11 6.5.8p6/6.5.9p3/6.5.13p3/6.5.14p3: relational, equality, && and ||
    -- always yield plain int, regardless of their operands' common type.
    .ok (.scalar
      (if op == "<<" || op == ">>" then promoteType li
       else if op == "<" || op == "<=" || op == ">" || op == ">=" ||
               op == "==" || op == "!=" || op == "&&" || op == "||" then ⟨true, .int_⟩
       else convType li ri) false)
  | .unop op e =>
    typeOf ctx enumConsts enumTypes e >>= fun ty =>
    resolveIntType enumTypes ty >>= fun it =>
    -- C11 6.5.3.3p5: logical negation ! always yields plain int
    .ok (.scalar (if op == "!" then ⟨true, .int_⟩ else promoteType it) false)
  | .index b i =>
    typeOf ctx enumConsts enumTypes b >>= fun ty =>
    match ty with
    | .array it =>
      typeOf ctx enumConsts enumTypes i >>= fun iTy =>
      resolveIntType enumTypes iTy *>
      .ok (.scalar it false)
    | _ => .error (.NotScalar ty)
  | .ternary c t f =>
    typeOf ctx enumConsts enumTypes c >>= fun cTy =>
    resolveIntType enumTypes cTy *>
    typeOf ctx enumConsts enumTypes t >>= fun tTy =>
    typeOf ctx enumConsts enumTypes f >>= fun fTy =>
    resolveIntType enumTypes tTy >>= fun ti =>
    resolveIntType enumTypes fTy >>= fun fi =>
    .ok (.scalar (convType ti fi) false)
  | .comma _ b => typeOf ctx enumConsts enumTypes b
  | .incdec _ _ tgt =>
    typeOf ctx enumConsts enumTypes tgt >>= fun ty =>
    resolveIntType enumTypes ty >>= fun it =>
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
    typeOf ctx enumConsts enumTypes lhs >>= fun lTy =>
    typeOf ctx enumConsts enumTypes rhs >>= fun rTy =>
    resolveIntType enumTypes lTy *>
    resolveIntType enumTypes rTy *>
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
        (args.attach.mapM (fun ⟨a, _⟩ => typeOf ctx enumConsts enumTypes a) :
            Except TypeError (List CType)) >>=
        fun argTys =>
        checkCallArgs name cf.params argTys 0 *>
        .ok cf.ret
termination_by e => sizeOf e
decreasing_by
  all_goals first
    | (have h := List.sizeOf_lt_of_mem ‹_ ∈ (_ : List CExpr)›; simp at h ⊢; omega)
    | simp_wf; omega
