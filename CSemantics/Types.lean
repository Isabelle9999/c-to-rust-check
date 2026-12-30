import CSemantics.Eval
import CSemantics.Format

-- a program's string literals' objects and their bytes, without the null
def CProgram.lits (p : CProgram) : Std.HashMap String (List Nat) :=
  p.statics.foldl (fun m s => match s.lit with | some bs => m.insert s.name bs | none => m) {}

-- Static type context; objs: the elaborator's memory objects (address-taken
-- names, ADR 0002 D3), unused by typeOf; structs: the program's struct and
-- union definitions
structure TyCtx where
  vars    : List (String × CType)
  funcs   : List (String × CFunc)
  objs    : List String := []
  structs : List CStructDef := []
  -- the elaborator's snapshots for C11 6.5p2's checks: each pointer
  -- temporary with the lvalue whose address it holds, and the next number
  snaps   : List (String × CExpr) := []
  snapN   : Nat := 0
  -- enclosing statement
  loc     : Option Loc := none
  -- the string literals' objects and their bytes, without the null
  lits    : Std.HashMap String (List Nat) := {}
  -- the library functions the program declared at file scope (7.22.3's
  -- four), in declaration order
  libs    : List String := []
  -- the innermost loop's continue label (C11 6.8.6.2p2)
  contLbl : Option String := none
  -- the labels the function's gotos name
  labels  : List String := []
  -- each enclosing lowered switch's k and the case being elaborated
  sw      : List (String × Nat) := []

-- round n up to a multiple of a (a ≥ 1)
private def alignUp (n a : Nat) : Nat := (n + a - 1) / a * a

-- the members' first bits, then the size and alignment (ABI 3.1.2, C11
-- 6.7.2.1p11-17): a bit-field of type T takes the next bits of the unit of
-- T's size it lies in, from the least significant, or starts the next one
-- when fewer bits are left than its width, so it never straddles one; a
-- width of 0 moves to the next multiple of T's alignment and takes none;
-- another member starts at the next byte its alignment allows; a union puts
-- every member at bit 0. both are as aligned as their most aligned member,
-- an unnamed bit-field's type not counted, and padded at the end to a
-- multiple of it. under a pack value n, as gcc and clang lay it out on
-- x86-64: a member's alignment is at most n, and a bit-field takes the next
-- bits, straddling or not; a width of 0 still moves to T's alignment
private def place (d : CStructDef) : List (String × CType × Nat) × Nat × Nat :=
  let al (ty : CType) := match d.pack with | some p => min p (typeAlign ty) | none => typeAlign ty
  let (ms, hi, align) := d.fields.zipIdx.foldl (fun (ms, bit, a) ((n, ty), i) =>
      let u := 8 * typeSize ty
      let (pos, w, a) := match d.widths.lookup i with
        | some 0 => (alignUp bit (8 * typeAlign ty), 0, a)
        | some w => (if d.pack.isNone && bit % u + w > u then alignUp bit u else bit, w,
                     if n == "" then a else max a (al ty))
        | none   => (alignUp bit (8 * al ty), u, max a (al ty))
      if d.isUnion then (ms ++ [(n, ty, 0)], max bit w, a)
      else (ms ++ [(n, ty, pos)], pos + w, a))
    ([], 0, 1)
  (ms, alignUp ((hi + 7) / 8) align, align)

-- the members' byte offsets, a bit-field's the byte its first bit lies in,
-- then the size and alignment
def layoutOf (d : CStructDef) : List (String × CType × Nat) × Nat × Nat :=
  let (ms, size, align) := place d
  (ms.map fun (n, ty, b) => (n, ty, b / 8), size, align)

-- the i-th member's bit within its byte and width, if it is a bit-field
def bitAt (d : CStructDef) (i : Nat) : Option (Nat × Nat) :=
  (d.widths.lookup i).bind fun w => ((place d).1[i]?).map fun (_, _, b) => (b % 8, w)

-- declared (name, type) pairs anywhere in a statement; flow-insensitive, no
-- ordering check. Seeds a function's TyCtx.vars (Elab.lean's elaborator,
-- Validate.lean's checkConversions); Validate.lean's declaredNames (names
-- only, for its scope check) is defined from this.
def declaredTypes : CStmt → List (String × CType)
  | .decl n ty _ | .obj n ty _ => [(n, ty)]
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
  | .block body => body.attach.flatMap (fun ⟨s, _⟩ => declaredTypes s)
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

-- label names anywhere in a statement (C11 6.8.1), as declaredTypes walks
def labelsIn : CStmt → List String
  | .label n => [n]
  | .ite _ thn els =>
      thn.attach.flatMap (fun ⟨s, _⟩ => labelsIn s) ++
      (match els with
       | .none    => []
       | .some ls => ls.attach.flatMap (fun ⟨s, _⟩ => labelsIn s))
  | .whl _ body     => body.attach.flatMap (fun ⟨s, _⟩ => labelsIn s)
  | .dowhile _ body => body.attach.flatMap (fun ⟨s, _⟩ => labelsIn s)
  | .for_ ini _ _ body =>
      (match ini with | .none => [] | .some s => labelsIn s) ++
      body.attach.flatMap (fun ⟨s, _⟩ => labelsIn s)
  | .switch _ cases =>
      cases.attach.flatMap (fun ⟨c, _⟩ =>
        match c with
        | .mk _ body => body.attach.flatMap (fun ⟨s, _⟩ => labelsIn s))
  | .block body => body.attach.flatMap (fun ⟨s, _⟩ => labelsIn s)
  | .codeLoc _ s => labelsIn s
  | _ => []
termination_by s => sizeOf s
decreasing_by
  all_goals first
    | (have h1 := List.sizeOf_lt_of_mem ‹_ ∈ (_ : List CStmt)›
       have h2 := List.sizeOf_lt_of_mem ‹_ ∈ (_ : List CCase)›
       simp at h1 h2 ⊢; omega)
    | (have h := List.sizeOf_lt_of_mem ‹_ ∈ (_ : List CStmt)›; simp at h ⊢; omega)
    | simp_wf; omega

-- the labels a statement's gotos name, as labelsIn walks
def gotosIn : CStmt → List String
  | .goto l _ => [l]
  | .ite _ thn els =>
      thn.attach.flatMap (fun ⟨s, _⟩ => gotosIn s) ++
      (match els with
       | .none    => []
       | .some ls => ls.attach.flatMap (fun ⟨s, _⟩ => gotosIn s))
  | .whl _ body     => body.attach.flatMap (fun ⟨s, _⟩ => gotosIn s)
  | .dowhile _ body => body.attach.flatMap (fun ⟨s, _⟩ => gotosIn s)
  | .for_ ini _ _ body =>
      (match ini with | .none => [] | .some s => gotosIn s) ++
      body.attach.flatMap (fun ⟨s, _⟩ => gotosIn s)
  | .switch _ cases =>
      cases.attach.flatMap (fun ⟨c, _⟩ =>
        match c with
        | .mk _ body => body.attach.flatMap (fun ⟨s, _⟩ => gotosIn s))
  | .block body => body.attach.flatMap (fun ⟨s, _⟩ => gotosIn s)
  | .codeLoc _ s => gotosIn s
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
  | BadCast         (ty : CType)
  | Unrepresentable (v : Int) (radix : LitRadix) (suffix : String)
  -- C11 6.5.16p2, 6.5.2.4p1, 6.5.3.1p1: modifiable-lvalue violation; target is
  -- the whole lvalue expression (a var, an index, or a deref), not just a name
  | AssignToConst   (target : CExpr)
  -- C11 6.5.3.2p2: unop * on a non-pointer
  | NotPointer      (ty : CType)
  -- C11 6.5.16.1p1 / 6.7.9p11 / 6.5.2.2p7 / 6.8.6.4p3: assignment, initializer,
  -- argument, or return source type S is not assignable to destination D
  | NotAssignable   (want got : CType)
  -- C11 6.5.9p2: == or != between incompatible operand types
  | BadOperands     (op : String) (l r : CType)
  -- C11 6.8.4.2p3: two case constants equal after conversion to the switch's
  -- own promoted controlling type
  | DuplicateCase   (v : Int)
  -- C11 6.8.4.2p3: a switch with more than one default label
  | DuplicateDefault
  -- C11 6.6: not an integer constant expression, or one whose value is
  -- out of its type's range (6.6p4), where one is required
  | NotConstant     (e : CExpr)
  -- C11 6.7.10p2: a _Static_assert whose constant expression is 0
  | StaticAssert    (e : CExpr)
  -- C11 6.5.2.3p1, p2: . on a struct or union without that member, or on
  -- something else; -> likewise through a pointer
  | NoMember        (ty : CType) (field : String)
  -- C11 6.7.9p1-p7: an initializer list that does not fit its object, or
  -- one where only an expression can stand
  | BadInitializer  (msg : String)
  -- C11 7.21.6.1p2, p9, 7.21.6.2p2, p13: a format not a string literal, or
  -- one with a conversion C leaves undefined or that does not take its
  -- argument's promoted type
  | BadFormat       (callee : String) (msg : String)
  -- C11 6.2.5p19, 6.2.5p20, 6.7p7, 6.5.3.4p1, 6.5.6p2-3: void or a function
  -- type where a complete object type is needed (an object, a pointer's
  -- pointee in arithmetic or *, sizeof)
  | IncompleteType  (ty : CType)
  -- C11 6.8.6.4p1: a value returned from a void function (true), or none
  -- from a function of another type (false)
  | BadReturn       (withValue : Bool)
  -- a bit-field as the operand of & or sizeof (6.5.3.2p1, 6.5.3.4p1)
  | BitfieldOperand (e : CExpr)
  deriving Repr

-- Usual arithmetic conversions (C11 6.3.1.8): promote both, then the common
-- result type from Runtime.lean's usualArithType — shared with Eval.lean's
-- conv so the static and dynamic results cannot drift.
def convType (a b : IntType) : IntType :=
  usualArithType x86_64 (promoteType a) (promoteType b)

-- C11 6.7.2.2p4: an enum's integer type is implementation-defined; gcc and
-- clang on x86-64 choose unsigned int when no enumerator is negative, else int
def enumIntType (members : List (String × Int)) : IntType :=
  if members.any (fun m => m.2 < 0) then ⟨true, .int_⟩ else ⟨false, .int_⟩

-- Resolve a CType to its effective scalar IntType (C11 6.7.2.2p4: an enum
-- resolves to its own integer type, via enumIntType); enumTypes is the
-- program's enum definitions (CProgram.enums) — mirrors Validate.lean's
-- checkCType/enumTypes.
def resolveIntType (enumTypes : List CEnumDef) (ty : CType) :
    Except TypeError IntType :=
  match ty with
  | .scalar it _  => .ok it
  | .array _ _    => .error (.NotScalar ty)
  | .ptr _ _      => .error (.NotScalar ty)
  | .struct _ _ _ _ => .error (.NotScalar ty)
  | .void _       => .error (.NotScalar ty)
  | .float _ _    => .error (.NotScalar ty)
  | .fn _ _       => .error (.NotScalar ty)
  | .enum n _     =>
    match enumTypes.find? (fun e => e.name == n) with
    | .some def_ => .ok (enumIntType def_.members)
    | .none      => .error (.UnknownEnum n)

-- a floating type's dbl; none for any other type
def fltOf : CType → Option Bool
  | .float d _ => some d
  | _          => none

-- C11 6.2.5p18: an arithmetic type, integer or floating (NotScalar otherwise)
def checkArith (enumTypes : List CEnumDef) (ty : CType) : Except TypeError Unit :=
  if (fltOf ty).isSome then .ok () else resolveIntType enumTypes ty *> .ok ()

-- C11 6.3.1.8: the common type of two arithmetic types, a floating one by
-- usualFltType (Runtime.lean), shared with Eval.lean's conv, else convType
def arithType (enumTypes : List CEnumDef) (l r : CType) : Except TypeError CType :=
  match usualFltType (fltOf l) (fltOf r) with
  | some d => checkArith enumTypes l *> checkArith enumTypes r *> .ok (.float d false)
  | none   => do
    return .scalar (convType (← resolveIntType enumTypes l) (← resolveIntType enumTypes r)) false

-- C11 6.5.5p2, 6.5.7p2, 6.5.10p2 to 6.5.12p2, 6.5.16.2p2: operators whose
-- operands are integers, never floating
def intOnly (op : String) : Bool :=
  ["%", "&", "|", "^", "<<", ">>", "%=", "&=", "|=", "^=", "<<=", ">>="].contains op

-- C11 6.6p6: an integer constant expression's operands are integer,
-- character and enumeration constants, floating constants that are a
-- cast's immediate operand, and casts to integer types; its
-- type by typeOf's rules, or none if e is not one, found without evaluating
-- e (6.5.15p4: the arm of ?: not chosen is not evaluated)
private def iceType (enums : List CEnumDef) : CExpr → Option IntType
  | .intlit v r s  => literalType x86_64 r s v
  | .enumConst n   =>
      if enums.any (fun d => d.members.any (·.1 == n)) then some ⟨true, .int_⟩ else none
  -- a classification's operand is floating
  | .unop op e     => if fltClass op then none else do
      let it ← iceType enums e
      return if op == "!" then ⟨true, .int_⟩ else promoteType it
  | .binop op l r  => do
      let (li, ri) := (← iceType enums l, ← iceType enums r)
      return if op == "<<" || op == ">>" then promoteType li
        else if ["<", "<=", ">", ">=", "==", "!=", "&&", "||"].contains op then ⟨true, .int_⟩
        else convType li ri
  | .ternary c t f => do
      let _ ← iceType enums c
      return convType (← iceType enums t) (← iceType enums f)
  | .cast ty (.fltlit _ _) => (resolveIntType enums ty).toOption
  | .cast ty e     => do
      let _ ← iceType enums e
      (resolveIntType enums ty).toOption
  | _              => none

-- C11 6.6p8: an arithmetic constant expression's type, its operands
-- integer constant expressions and floating constants, under the
-- operators a floating operand takes and ?:, math.h's classifications
-- among them, and casts to arithmetic types; none if e is not one
private def aceType (enums : List CEnumDef) (e : CExpr) : Option CType :=
  match iceType enums e with
  | some it => some (.scalar it false)
  | none => match e with
    | .fltlit d _   => some (.float d false)
    | .unop op x    => do
        let t ← aceType enums x
        if op == "!" then some (.scalar ⟨true, .int_⟩ false)
        -- 7.12.3: a floating operand, an int result
        else if fltClass op then (fltOf t).map fun _ => .scalar ⟨true, .int_⟩ false
        else if op == "+" || op == "-" then (arithType enums t t).toOption
        else none
    | .binop op l r => do
        let (a, b) := (← aceType enums l, ← aceType enums r)
        if intOnly op then none
        else if ["<", "<=", ">", ">=", "==", "!=", "&&", "||"].contains op then
          some (.scalar ⟨true, .int_⟩ false)
        else (arithType enums a b).toOption
    | .ternary c t f => do
        let _ ← aceType enums c
        (arithType enums (← aceType enums t) (← aceType enums f)).toOption
    | .cast ty x    =>
        if ty matches .scalar _ _ | .enum _ _ | .float _ _ then aceType enums x *> some ty else none
    | _             => none

private def ev (e : CExpr) : Except Trap Value :=
  evalExpr Mem.empty { scalars := ∅ } e

-- 6.6p4: a signed +, -, *, << or unary - whose exact result is outside its
-- type, which evalExpr wraps as it does at run time, or a floating value
-- cast to an integer type outside its range (fltFits)
private def overflows : CExpr → Bool
  | .binop op l r =>
      overflows l ||
      -- 6.5.13p4, 6.5.14p4: a right operand not evaluated does not overflow
      ((match op, ev l with
        | "&&", .ok v => !isZero v
        | "||", .ok v => isZero v
        | _, _        => true) && overflows r) ||
      match ev (.binop op l r), ev l, ev r with
      | .ok (.int ty _), .ok (.int _ a), .ok (.int _ b) =>
        let out (v : Int) := v < ty.minVal x86_64 || v > ty.maxVal x86_64
        ty.signed && match op with
          | "+"  => out (a + b)
          | "-"  => out (a - b)
          | "*"  => out (a * b)
          | "<<" => a < 0 || out (a * 2 ^ b.toNat)
          | _    => false
      | _, _, _ => false
  | .unop op e =>
      overflows e ||
      match op, ev (.unop op e), ev e with
      | "-", .ok (.int ty _), .ok (.int _ a) => ty.signed && -a > ty.maxVal x86_64
      | _, _, _ => false
  | .cast ty e =>
      overflows e ||
      match ty, ev e with
      | .scalar it _, .ok (.flt d b) => !fltFits it d b
      | _, _ => false
  | _ => false

-- e with each enumeration constant replaced by its value (an int,
-- 6.7.2.2p3) and each ?: by its chosen arm cast to the ?:'s type (6.5.15p5),
-- which evalExpr leaves to the elaborator; a condition that traps or
-- overflows is kept, so the ?: fails only if it is evaluated
def foldICE (enums : List CEnumDef) : CExpr → Option CExpr
  | .enumConst n => do
      let v ← (enums.flatMap (·.members)).lookup n
      return .intlit v .dec ""
  | .unop op e => return .unop op (← foldICE enums e)
  | .binop op l r => return .binop op (← foldICE enums l) (← foldICE enums r)
  | .ternary c t f => do
      let ty ← aceType enums (.ternary c t f)
      let (c, t, f) := (← foldICE enums c, ← foldICE enums t, ← foldICE enums f)
      let arm := match ev c with
        | .ok cv   => if overflows c then c else if isZero cv then f else t
        | .error _ => c
      return .cast ty arm
  | .cast (.enum n c) e => do
      let it ← (resolveIntType enums (.enum n c)).toOption
      return .cast (.scalar it c) (← foldICE enums e)
  | .cast ty e => return .cast ty (← foldICE enums e)
  | e => return e

-- C11 6.6: the value of an integer constant expression, evaluated by
-- evalExpr (6.6p11: by the rules for any expression); none if e is not one,
-- or its evaluation traps or overflows (6.6p4)
def constValue (enums : List CEnumDef) (e : CExpr) : Option Int := do
  let _ ← iceType enums e
  let e ← foldICE enums e
  if overflows e then none
  match ev e with
  | .ok (.int _ v) => some v
  | _              => none

-- C11 6.7.9p4, 6.6p7: e is an arithmetic constant expression whose value
-- converts to ty, evaluated by evalExpr as the run evaluates it, with no
-- trap or overflow (6.6p4)
def arithConst (enums : List CEnumDef) (ty : CType) (e : CExpr) : Bool :=
  (aceType enums e).isSome && match foldICE enums (.cast ty e) with
  | some e => !overflows e && (ev e).toBool
  | none   => false

-- C11 6.3.2.3p3: an integer constant expression whose value is 0, or one
-- cast to void *
def isNullPtrConst (enums : List CEnumDef) (e : CExpr) : Bool :=
  match e with
  | .cast (.ptr (.void false) false) x => constValue enums x == some 0
  | _ => constValue enums e == some 0

-- a type's own top-level const (the scalar's, or the pointer's own; an
-- array's qualifiers are its elements', and a function type has none,
-- C11 6.7.3p9)
def topConst : CType → Bool
  | .scalar _ c       => c
  | .enum _ c         => c
  | .ptr _ c          => c
  | .array e _        => topConst e
  | .struct _ _ _ c   => c
  | .void c           => c
  | .float _ c        => c
  | .fn _ _           => false

-- drop only a type's own top-level const; nested consts (a pointer's pointee)
-- are untouched, since 6.5.16.1p1 pointer compatibility compares pointees
-- with only their own top-level const removed, matching exactly any deeper
def stripTopConst : CType → CType
  | .scalar it _ => .scalar it false
  | .enum n _    => .enum n false
  | .ptr p _     => .ptr p false
  | .struct t s a _ => .struct t s a false
  | .void _      => .void false
  | .float d _   => .float d false
  | other        => other

-- no const of the type's own, an array's elements' included: for an object
-- set by an assignment or a copy
def unconst : CType → CType
  | .array e n => .array (unconst e) n
  | t          => stripTopConst t

-- a member of a const struct or union is const too (C11 6.5.2.3p3); a
-- function type takes no qualifier (6.7.3p9)
def addConst : CType → CType
  | .scalar it _     => .scalar it true
  | .enum n _        => .enum n true
  | .ptr p _         => .ptr p true
  | .array e n       => .array (addConst e) n
  | .struct t s a _  => .struct t s a true
  | .void _          => .void true
  | .float d _       => .float d true
  | .fn r ps         => .fn r ps

-- C11 6.3.2.1p3: an array used as a value is a pointer to its first element;
-- 6.3.2.1p4: a function designator is a pointer to the function
def decay : CType → CType
  | .array e _ => .ptr e false
  | .fn r ps   => .ptr (.fn r ps) false
  | ty         => ty

-- C11 6.2.5p19: void, an incomplete type nothing completes
def isVoid : CType → Bool
  | .void _ => true
  | _       => false

-- no object has this type: void (6.2.5p19), a function type (6.2.5p20) or
-- a struct the program never defines (6.2.5p22, size 0), so pointer
-- arithmetic, indexing and sizeof refuse it
def noObject : CType → Bool
  | .void _ | .fn _ _ | .struct _ 0 _ _ => true
  | _                                   => false

-- C11 6.3.2.3p1: a void * converts to and from a pointer to any object, so
-- two pointers mix when either pointee is void; a pointer to a function has
-- 6.3.2.3p8's conversion only, so it never mixes with a void *
def voidMix (a b : CType) : Bool :=
  match a, b with
  | .fn _ _, _ | _, .fn _ _ => false
  | _, _                    => isVoid a || isVoid b

-- C11 6.2.7p1 (compatible types), 6.7.3p10 (qualified types), 6.7.6.1p2
-- (pointer types): used to compare two pointees. Two pointers are compatible
-- when their own consts match and their pointees are compatible, two
-- arrays when their lengths match and their elements are; an enum is
-- compatible with its own integer type (6.7.2.2p4), either order, but never
-- with another enum; two function types when their results are compatible
-- and their parameter lists are of one length and pairwise compatible
-- (6.7.6.3p15); anything else must be equal.
mutual
def compatible (enumTypes : List CEnumDef) : CType → CType → Bool
  | .ptr p1 c1, .ptr p2 c2 => c1 == c2 && compatible enumTypes p1 p2
  -- 6.7.6.2p6: compatible elements, one length unless one is unknown (an
  -- open array, 0)
  | .array e1 n1, .array e2 n2 => (n1 == n2 || n1 == 0 || n2 == 0) && compatible enumTypes e1 e2
  | .fn r1 p1, .fn r2 p2 => compatible enumTypes r1 r2 && compatibleAll enumTypes p1 p2
  | .enum n c, .scalar it d | .scalar it d, .enum n c =>
    c == d && (resolveIntType enumTypes (.enum n c)).toOption == some it
  | a, b => a == b

-- a function type's parameters are read unqualified (6.7.6.3p15, done by
-- parseParamType?), so they compare as they stand
def compatibleAll (enumTypes : List CEnumDef) : List CType → List CType → Bool
  | [], [] => true
  | a :: as', b :: bs => compatible enumTypes a b && compatibleAll enumTypes as' bs
  | _, _ => false
end

-- C11 6.5.16.1p1 (assignment) / 6.7.9p11 (init) / 6.5.2.2p7 (arg) / 6.8.6.4p3
-- (return): is source expression sExpr of type sTy assignable to destination
-- type d? Both arithmetic; or d a pointer and sExpr a null pointer constant;
-- or both pointers whose pointees, each with only its own top-level const
-- removed, are compatible, and d's pointee is const if sTy's is. An array
-- source is its first element's address; an array destination reports
-- NotScalar, as it is not assignable (6.5.16p2); everything else that isn't
-- one of the above is NotAssignable.
def checkAssignable (enumTypes : List CEnumDef) (d : CType) (sExpr : CExpr) (sTy : CType) :
    Except TypeError Unit :=
  match d, decay sTy with
  | .array _ _, _ => .error (.NotScalar d)
  -- C11 6.5.16.1p1 second bullet: the same struct or union type
  | .struct _ _ _ _, _ =>
    if stripTopConst d == stripTopConst sTy then .ok () else .error (.NotAssignable d sTy)
  | _, .struct _ _ _ _ => .error (.NotAssignable d sTy)
  -- C11 6.5.16.1p1 first bullet: any arithmetic source into any arithmetic
  -- destination, a floating one either side
  | .float _ _, .float _ _ => .ok ()
  | .float _ _, .ptr _ _ => .error (.NotAssignable d sTy)
  | .float _ _, _ => resolveIntType enumTypes sTy *> .ok ()
  | .ptr dPointee _, _ =>
    if isNullPtrConst enumTypes sExpr then .ok ()
    else match decay sTy with
      -- C11 6.5.16.1p1 fourth bullet: void * on either side
      | .ptr sPointee _ =>
        if (compatible enumTypes (stripTopConst dPointee) (stripTopConst sPointee) ||
            voidMix dPointee sPointee) &&
           (!topConst sPointee || topConst dPointee)
        then .ok ()
        else .error (.NotAssignable d sTy)
      | _ => .error (.NotAssignable d sTy)
  -- C11 6.3.1.2, 6.5.16.1p1 last bullet: a _Bool destination accepts a
  -- pointer source (compared with null, not reduced bit-for-bit)
  | .scalar ⟨_, .bool_⟩ _, .ptr _ _ => .ok ()
  | _, .ptr _ _ => .error (.NotAssignable d sTy)
  | _, .float _ _ => resolveIntType enumTypes d *> .ok ()
  | _, _ => resolveIntType enumTypes d *> resolveIntType enumTypes sTy *> .ok ()

-- C11 6.5.16p2, 6.5.2.4p1, 6.5.3.1p1: modifiable lvalue; ty is the lvalue's
-- own static type (var, index, or deref — its topConst already reflects
-- "through a pointer to const" when tgt is a deref)
def checkModifiable (ty : CType) (tgt : CExpr) : Except TypeError Unit :=
  if topConst ty then .error (.AssignToConst tgt) else .ok ()

-- C11 6.3.2.1p1: a struct or union with a const member, at any depth (an
-- array's elements included), is not a modifiable lvalue; fuel: one level
-- per definition, since a member's own struct is defined before it
def constMember (structs : List CStructDef) (ty : CType) : Bool :=
  go structs.length ty
where
  go : Nat → CType → Bool
  | 0, _ => false
  | k + 1, ty =>
    match ty with
    | .array e _ => go k e
    | .struct tag _ _ _ =>
      match structs.find? (·.name == tag) with
      | some d => d.fields.any (fun (_, t) => topConst t || go k t)
      | none   => false
    | _ => false

-- C11 6.5.3.3p1 (!), 6.5.13p2 (&&), 6.5.14p2 (||), condition of if/while/
-- for/do/?: — a pointer operand is accepted alongside arithmetic ones
def checkTruthy (enumTypes : List CEnumDef) (ty : CType) : Except TypeError Unit :=
  match decay ty with
  | .ptr _ _ => .ok ()
  | _        => checkArith enumTypes ty

-- C11 6.5.9p2: == / != operand compatibility — both arithmetic; or both
-- pointers whose pointees are compatible up to their own top-level const
-- (symmetric, no direction), or one a void *; or a pointer and a null
-- pointer constant, (void *)0 included, a function pointer's too
private def checkEqOperands (enumTypes : List CEnumDef) (op : String)
    (l : CExpr) (lTy : CType) (r : CExpr) (rTy : CType) : Except TypeError Unit :=
  match checkArith enumTypes lTy, checkArith enumTypes rTy with
  | .ok _, .ok _ => .ok ()
  | _, _ =>
    match lTy, rTy with
    | .ptr lp _, .ptr rp _ =>
      if compatible enumTypes (stripTopConst lp) (stripTopConst rp) || voidMix lp rp ||
        isNullPtrConst enumTypes l || isNullPtrConst enumTypes r then .ok ()
      else .error (.BadOperands op lTy rTy)
    | .ptr _ _, _ =>
      if isNullPtrConst enumTypes r then .ok () else .error (.BadOperands op lTy rTy)
    | _, .ptr _ _ =>
      if isNullPtrConst enumTypes l then .ok () else .error (.BadOperands op lTy rTy)
    | _, _ => .error (.BadOperands op lTy rTy)

-- C11 6.5.15p3, p6: ?: with a pointer arm — both pointers whose pointees are
-- compatible up to their own top-level const (the result's pointee is const if
-- either arm's is); or a pointer and a null pointer constant, either order,
-- (void *)0 included (the pointer arm's own const dropped); otherwise a
-- void * arm makes it a void *, const if either pointee is (p6); anything
-- else is BadOperands
private def checkTernaryPtrs (enumTypes : List CEnumDef) (tTy fTy : CType) (t f : CExpr) : Except TypeError CType :=
  match tTy, fTy with
  | .ptr tp _, .ptr fp _ =>
    if isNullPtrConst enumTypes f then .ok (stripTopConst tTy)
    else if isNullPtrConst enumTypes t then .ok (stripTopConst fTy)
    else if voidMix tp fp then .ok (.ptr (.void (topConst tp || topConst fp)) false)
    else if compatible enumTypes (stripTopConst tp) (stripTopConst fp)
    then .ok (.ptr (if topConst tp then tp else fp) false)
    else .error (.BadOperands "?:" tTy fTy)
  | .ptr _ _, _ =>
    if isNullPtrConst enumTypes f then .ok (stripTopConst tTy) else .error (.BadOperands "?:" tTy fTy)
  | _, .ptr _ _ =>
    if isNullPtrConst enumTypes t then .ok (stripTopConst fTy) else .error (.BadOperands "?:" tTy fTy)
  | _, _ => .error (.BadOperands "?:" tTy fTy)

-- C11 6.8.4.2p1, p3: the controlling expression must be of integer type
-- (BadOperands for a floating one, NotScalar otherwise); every case label
-- is an integer constant expression (NotConstant otherwise) whose value
-- converts to that type's own promotion (6.8.4.2p5, as the lowering's own
-- cast does) before comparison, and no two may convert to the same value;
-- at most one default label is allowed
def checkSwitchLabels (enumTypes : List CEnumDef) (ty : CType) (cases : List CCase) :
    Except TypeError Unit := do
  if (fltOf ty).isSome then throw (.BadOperands "switch" ty ty)
  let it ← resolveIntType enumTypes ty
  let pty := promoteType it
  let vals ← (cases.flatMap (fun c => match c with
    | .mk (.explicit vs) _ => vs
    | .mk .dflt _          => [])).mapM (fun e => match constValue enumTypes e with
      | some v => .ok (mkVal pty v).toIntVal
      | none   => .error (.NotConstant e))
  match vals.find? (fun v => (vals.filter (· == v)).length > 1) with
  | .some dup => .error (.DuplicateCase dup)
  | .none =>
    let dflts := cases.filter (fun c => match c with | .mk .dflt _ => true | _ => false)
    if dflts.length > 1 then .error .DuplicateDefault else .ok ()

-- C11 6.5.1p2, 6.5.2.1p1, 6.5.3.2p4, 6.5.2.3p3-4, 6.5.2.5p4: a variable,
-- an element, a *e, an e->f and a compound literal are lvalues; e.f is one
-- only when e is (mk().x is not)
def isLvalue : CExpr → Bool
  | .var _ | .index _ _ | .deref _ | .compound _ _ | .bitfield _ _ _ _ _ _ => true
  | .member e _ arrow => arrow || isLvalue e
  | _ => false

-- shared assignment check, for both expression-position (CExpr.assign) and
-- statement-position (CStmt.assign) assignment, given each side's already-
-- computed type: C11 6.5.16.1 ("=") / 6.5.16.2p1 (compound, checked as its
-- binary operator would be) plus the modifiable-lvalue rule (6.5.16p2)
def checkAssignStmt (enumTypes : List CEnumDef) (op : String)
    (lhs : CExpr) (lTy : CType) (rhs : CExpr) (rTy : CType) : Except TypeError Unit := do
  (if isLvalue lhs then .ok () else .error (.NotLvalue lhs))
  (if op == "=" then checkAssignable enumTypes lTy rhs rTy
   -- C11 6.5.16.2p1: p += n and p -= n move a pointer
   else match lTy with
     | .ptr p _ =>
       if op == "+=" || op == "-=" then
         if noObject p then .error (.IncompleteType p)
         else if (fltOf rTy).isSome then .error (.BadOperands op lTy rTy)
         else resolveIntType enumTypes rTy *> .ok ()
       else .error (.NotScalar lTy)
     | _ =>
       if intOnly op && ((fltOf lTy).isSome || (fltOf rTy).isSome) then
         .error (.BadOperands op lTy rTy)
       else checkArith enumTypes lTy *> checkArith enumTypes rTy)
  checkModifiable lTy lhs

-- Check call argument types against parameter types (C11 6.5.2.2p2), each
-- as an assignment to its parameter (checkAssignable)
private def checkCallArgs (enumTypes : List CEnumDef) (params : List Param)
    (args : List CExpr) (argTys : List CType) : Except TypeError Unit :=
  match params, args, argTys with
  | [], [], [] => .ok ()
  | p :: ps, a :: as', t :: ts =>
    checkAssignable enumTypes p.ty a t *> checkCallArgs enumTypes ps as' ts
  | _, _, _ => .ok ()

-- C11 7.22.3: the allocation functions, by name, the library's own
-- null check (7.1.4p1), its character check (7.4p1), its check of a
-- conversion's int result (7.22.1p1), and 7.24's copying functions
inductive HeapFn where
  | malloc | calloc | realloc | free_ | libNonnull | libCtype | libInt
  | memcpy | memmove | memset | strcpy | strncpy | strcat | strncat
  deriving Repr, BEq

def heapFn? : String → Option HeapFn
  | "malloc"  => some .malloc
  | "calloc"  => some .calloc
  | "realloc" => some .realloc
  | "free"    => some .free_
  | "__lib_nonnull" => some .libNonnull
  | "__lib_ctype" => some .libCtype
  | "__lib_int" => some .libInt
  | "memcpy"  => some .memcpy
  | "memmove" => some .memmove
  | "memset"  => some .memset
  | "strcpy"  => some .strcpy
  | "strncpy" => some .strncpy
  | "strcat"  => some .strcat
  | "strncat" => some .strncat
  | _         => none

-- each one's own prototype (7.22.3.1p1, 7.22.3.4p1, 7.22.3.5p1,
-- 7.22.3.3p1), size_t as unsigned long on x86-64, parameters named as the
-- standard names them; the checks' void (const void *), void (int) and
-- int (long); the copies'
-- (7.24.2.1p1 to 7.24.2.4p1, 7.24.3.1p1, 7.24.3.2p1, 7.24.6.1p1), restrict
-- left out
def heapSig : HeapFn → CType × List Param
  | .malloc  => (.ptr (.void false) false, [⟨"size", .scalar x86_64.size false⟩])
  | .calloc  => (.ptr (.void false) false,
      [⟨"nmemb", .scalar x86_64.size false⟩, ⟨"size", .scalar x86_64.size false⟩])
  | .realloc => (.ptr (.void false) false,
      [⟨"ptr", .ptr (.void false) false⟩, ⟨"size", .scalar x86_64.size false⟩])
  | .free_   => (.void false, [⟨"ptr", .ptr (.void false) false⟩])
  | .libNonnull => (.void false, [⟨"p", .ptr (.void true) false⟩])
  | .libCtype => (.void false, [⟨"c", .scalar ⟨true, .int_⟩ false⟩])
  | .libInt => (.scalar ⟨true, .int_⟩ false, [⟨"v", .scalar ⟨true, .long_⟩ false⟩])
  | .memcpy  => (.ptr (.void false) false, [⟨"s1", .ptr (.void false) false⟩,
      ⟨"s2", .ptr (.void true) false⟩, ⟨"n", .scalar x86_64.size false⟩])
  | .memmove => (.ptr (.void false) false, [⟨"s1", .ptr (.void false) false⟩,
      ⟨"s2", .ptr (.void true) false⟩, ⟨"n", .scalar x86_64.size false⟩])
  | .memset  => (.ptr (.void false) false, [⟨"s", .ptr (.void false) false⟩,
      ⟨"c", .scalar ⟨true, .int_⟩ false⟩, ⟨"n", .scalar x86_64.size false⟩])
  | .strcpy  => (.ptr (.scalar mkCharType false) false,
      [⟨"s1", .ptr (.scalar mkCharType false) false⟩, ⟨"s2", .ptr (.scalar mkCharType true) false⟩])
  | .strncpy => (.ptr (.scalar mkCharType false) false,
      [⟨"s1", .ptr (.scalar mkCharType false) false⟩, ⟨"s2", .ptr (.scalar mkCharType true) false⟩,
       ⟨"n", .scalar x86_64.size false⟩])
  | .strcat  => (.ptr (.scalar mkCharType false) false,
      [⟨"s1", .ptr (.scalar mkCharType false) false⟩, ⟨"s2", .ptr (.scalar mkCharType true) false⟩])
  | .strncat => (.ptr (.scalar mkCharType false) false,
      [⟨"s1", .ptr (.scalar mkCharType false) false⟩, ⟨"s2", .ptr (.scalar mkCharType true) false⟩,
       ⟨"n", .scalar x86_64.size false⟩])

-- C11 7.21.7: the character input and output functions, by name, 7.21.8.1's
-- fread, 7.21.6's formatted ones, 7.22.4.4's exit, 7.22.4.1's abort, 7.22.1.3's and
-- 7.22.1.1's string to floating conversions, and 7.12's exact functions, in
-- double and in float
inductive IoFn where
  | putchar | puts | fputs | fputc | putc | getchar | getc | fgetc | fgets | fread | exit_ | abort_
  | printf | fprintf | sprintf | snprintf | scanf | fscanf | sscanf
  | strtod | strtof | atof
  | fabs | fma | sqrt | floor | ceil | trunc | round | fmod
  | fabsf | fmaf | sqrtf | floorf | ceilf | truncf | roundf | fmodf
  deriving Repr, BEq

def ioFn? : String → Option IoFn
  | "putchar" => some .putchar
  | "puts"    => some .puts
  | "fputs"   => some .fputs
  | "fputc"   => some .fputc
  | "putc"    => some .putc
  | "getchar" => some .getchar
  | "getc"    => some .getc
  | "fgetc"   => some .fgetc
  | "fgets"   => some .fgets
  | "fread"   => some .fread
  | "exit"    => some .exit_
  | "abort"   => some .abort_
  | "printf"  => some .printf
  | "fprintf" => some .fprintf
  | "sprintf" => some .sprintf
  | "snprintf" => some .snprintf
  | "scanf"   => some .scanf
  | "fscanf"  => some .fscanf
  | "sscanf"  => some .sscanf
  | "strtod"  => some .strtod
  | "strtof"  => some .strtof
  | "atof"    => some .atof
  | "fabs"    => some .fabs
  | "fma"     => some .fma
  | "sqrt"    => some .sqrt
  | "floor"   => some .floor
  | "ceil"    => some .ceil
  | "trunc"   => some .trunc
  | "round"   => some .round
  | "fmod"    => some .fmod
  | "fabsf"   => some .fabsf
  | "fmaf"    => some .fmaf
  | "sqrtf"   => some .sqrtf
  | "floorf"  => some .floorf
  | "ceilf"   => some .ceilf
  | "truncf"  => some .truncf
  | "roundf"  => some .roundf
  | "fmodf"   => some .fmodf
  | _         => none

-- 7.21.6's: a prototype ending in an ellipsis
def IoFn.variadic : IoFn → Bool
  | .printf | .fprintf | .sprintf | .snprintf | .scanf | .fscanf | .sscanf => true
  | _ => false

def libVariadic (n : String) : Bool := (ioFn? n).any (·.variadic)

-- each one's own prototype (7.21.6.1p1 to 7.21.6.7p1, 7.21.7.1p1 to
-- 7.21.7.9p1, 7.21.8.1p1, 7.22.4.4p1, 7.22.4.1p1, 7.22.1.3p1, 7.22.1.1p1; fabs
-- 7.12.7.2p1, sqrt 7.12.7.5p1, ceil 7.12.9.1p1, floor 7.12.9.2p1, round
-- 7.12.9.6p1, trunc 7.12.9.8p1, fmod 7.12.10.1p1, fma 7.12.13.1p1, each
-- one's float form in the same clause), FILE * a
-- pointer to the incomplete struct __file, parameters named as the standard names them; 7.21.6's fixed
-- ones, before the ellipsis
def ioSig : IoFn → CType × List Param :=
  let int : CType := .scalar ⟨true, .int_⟩ false
  let file : CType := .ptr (.struct "__file" 0 0 false) false
  let cstr : CType := .ptr (.scalar mkCharType true) false
  let buf : CType := .ptr (.scalar mkCharType false) false
  let dbl : CType := .float true false
  let flt : CType := .float false false
  fun
  | .printf   => (int, [⟨"format", cstr⟩])
  | .fprintf  => (int, [⟨"stream", file⟩, ⟨"format", cstr⟩])
  | .sprintf  => (int, [⟨"s", buf⟩, ⟨"format", cstr⟩])
  | .snprintf => (int, [⟨"s", buf⟩, ⟨"n", .scalar x86_64.size false⟩, ⟨"format", cstr⟩])
  | .scanf    => (int, [⟨"format", cstr⟩])
  | .fscanf   => (int, [⟨"stream", file⟩, ⟨"format", cstr⟩])
  | .sscanf   => (int, [⟨"s", cstr⟩, ⟨"format", cstr⟩])
  | .putchar => (int, [⟨"c", int⟩])
  | .puts    => (int, [⟨"s", cstr⟩])
  | .fputs   => (int, [⟨"s", cstr⟩, ⟨"stream", file⟩])
  | .fputc   => (int, [⟨"c", int⟩, ⟨"stream", file⟩])
  | .putc    => (int, [⟨"c", int⟩, ⟨"stream", file⟩])
  | .getchar => (int, [])
  | .getc    => (int, [⟨"stream", file⟩])
  | .fgetc   => (int, [⟨"stream", file⟩])
  | .fgets   => (.ptr (.scalar mkCharType false) false,
      [⟨"s", .ptr (.scalar mkCharType false) false⟩, ⟨"n", int⟩, ⟨"stream", file⟩])
  | .fread   => (.scalar x86_64.size false,
      [⟨"ptr", .ptr (.void false) false⟩, ⟨"size", .scalar x86_64.size false⟩,
       ⟨"nmemb", .scalar x86_64.size false⟩, ⟨"stream", file⟩])
  | .exit_   => (.void false, [⟨"status", int⟩])
  | .abort_  => (.void false, [])
  | .strtod  => (.float true false, [⟨"nptr", cstr⟩, ⟨"endptr", .ptr buf false⟩])
  | .strtof  => (.float false false, [⟨"nptr", cstr⟩, ⟨"endptr", .ptr buf false⟩])
  | .atof    => (.float true false, [⟨"nptr", cstr⟩])
  | .fabs | .sqrt | .floor | .ceil | .trunc | .round => (dbl, [⟨"x", dbl⟩])
  | .fmod    => (dbl, [⟨"x", dbl⟩, ⟨"y", dbl⟩])
  | .fma     => (dbl, [⟨"x", dbl⟩, ⟨"y", dbl⟩, ⟨"z", dbl⟩])
  | .fabsf | .sqrtf | .floorf | .ceilf | .truncf | .roundf => (flt, [⟨"x", flt⟩])
  | .fmodf   => (flt, [⟨"x", flt⟩, ⟨"y", flt⟩])
  | .fmaf    => (flt, [⟨"x", flt⟩, ⟨"y", flt⟩, ⟨"z", flt⟩])

-- a library function's prototype, by name
def libSig? (n : String) : Option (CType × List Param) :=
  (heapFn? n).map heapSig <|> (ioFn? n).map ioSig

-- a callee's result type and parameters: a function the program defines,
-- else a library function it declared
def calleeSig (ctx : TyCtx) (name : String) : Option (CType × List Param) :=
  match ctx.funcs.find? (fun p => p.1 == name) with
  | .some (_, cf) => .some (cf.ret, cf.params)
  | .none         => if ctx.libs.contains name then libSig? name else .none

-- a function's own type (C11 6.2.5p20), each parameter unqualified
-- (6.7.6.3p15), as the front end reads a pointer's function type
def fnType (f : CFunc) : CType := .fn f.ret (f.params.map (stripTopConst ·.ty))

-- C11 6.5.2.2p6: the default argument promotions of an argument's type, an
-- integer type's promotion, a float a double, and an array or function
-- decayed, unqualified
def argPromote : CType → CType
  | .scalar it _ => .scalar (promoteType it) false
  | .float _ _   => .float true false
  | t            => stripTopConst (decay t)

-- the object a function's address is taken of, named as a string
-- literal's __litK is
def fnObj (name : String) : String := "__fn_" ++ name

-- a library function's own type, as fnType gives a defined one's; none for
-- 7.21.6's, whose ellipsis no CType has
def libFnType? (n : String) : Option CType :=
  if libVariadic n then none else (libSig? n).map fun (r, ps) => .fn r (ps.map (stripTopConst ·.ty))

-- each declared library function a designator may name, and its object
def libObjs (libs : List String) : List (String × CType) :=
  libs.filterMap fun n => (libFnType? n).map (fnObj n, ·)

-- v names a function, unless a variable hides it: a defined one or a
-- declared library one
def designates (ctx : TyCtx) (v : String) : Bool :=
  (ctx.vars.lookup v).isNone &&
    ((ctx.funcs.lookup v).isSome || (ctx.libs.contains v && (libFnType? v).isSome))

-- a call through a pointer's callee, by name in messages
def calleeName : CExpr → String
  | .var n => n
  | _      => "(*)"

private def charRank : Rank → Bool
  | .char_ | .plainChar_ => true
  | _ => false

-- a promoted argument's type t takes a conversion's want: an integer of its
-- rank either signed or unsigned (7.16.1.1p2), a double, a pointer to a
-- character type, to void or one, or to a modifiable object of the want's
-- rank, of its floating type, or a character array
private def wantOk (enumTypes : List CEnumDef) : Want → CType → Bool
  | .int it, t => match resolveIntType enumTypes t with
    | .ok g => (promoteType g).rank == it.rank
    | .error _ => false
  | .dbl, .float true _ => true
  | .str, .ptr (.scalar g _) _ => charRank g.rank
  | .ptr, .ptr (.void _) _ => true
  | .ptr, .ptr (.scalar g _) _ => charRank g.rank
  | .intPtr it, .ptr (.scalar g false) _ => g.rank == it.rank
  | .fltPtr d, .ptr (.float g false) _ => g == d
  | .chars, .ptr (.scalar g false) _ => charRank g.rank
  | _, _ => false

-- C11 7.21.6.1p2, p9, 7.21.6.2p2, p13: a call of 7.21.6's function f, its
-- format the last of its k fixed parameters' arguments: a string literal,
-- the elaborated call's under its cast; each conversion's want taken by
-- the promoted argument after it, extra arguments evaluated and ignored
def checkFormat (ctx : TyCtx) (enumTypes : List CEnumDef) (f : String) (k : Nat)
    (args : List CExpr) (tys : List CType) : Except TypeError Unit := do
  let bad := fun {α} (m : String) => (Except.error (.BadFormat f m) : Except TypeError α)
  let bs ← match args[k - 1]? with
    | some (.var n) | some (.cast _ (.var n)) => match ctx.lits.get? n with
      | some bs => pure (bs.map Nat.toUInt8)
      | none => bad "the format is not a string literal"
    | _ => bad "the format is not a string literal"
  let scans := match ioFn? f with
    | some .scanf | some .fscanf | some .sscanf => true
    | _ => false
  let ws ← (if scans then (parseScanf bs).map (·.flatMap fun d => d.wants.map (d.name, ·))
            else (parsePrintf bs).map (·.flatMap fun
              | .spec s => s.wants.map (s.name, ·)
              | .lit _ => [])).mapError (.BadFormat f)
  let rest := tys.drop k
  -- a void argument (6.3.2.2p1, 6.5.2.2p4)
  if let some t := rest.find? (· matches .void _) then .error (.IncompleteType t)
  if rest.length < ws.length then bad "too few arguments"
  (ws.zip rest).zipIdx.forM fun (((n, w), t), i) =>
    if wantOk enumTypes w (argPromote t) then pure ()
    else bad s!"{n}: argument {k + i + 1} does not have the type it takes"

-- member f of the struct or union bt is a bit-field (arrow: of the one bt
-- points to)
private def bitMember (ctx : TyCtx) (bt : CType) (f : String) (arrow : Bool) : Bool :=
  let sty := if arrow then (match decay bt with | .ptr p _ => p | t => t) else bt
  match sty with
  | .struct tag _ _ _ => (ctx.structs.find? (·.name == tag)).any fun d =>
      (d.fields.findIdx? (·.1 == f)).any fun i => (d.widths.lookup i).isSome
  | _ => false

-- Static type of an expression; does NOT require core-normal form.
-- enumConsts: enumerator member names (for .enumConst lookup).
-- enumTypes: enum definitions (for resolving .enum CType to an IntType).
-- enumConsts is flattened once from CProgram.enums by the caller, same split
-- as Validate.lean's validate (enumConsts/enumTypes there).
-- termination: call args handled via List.attach membership proof.
def typeOf (ctx : TyCtx) (enumConsts : List String) (enumTypes : List CEnumDef) :
    CExpr → Except TypeError CType
  | .intlit v r s =>
    match literalType x86_64 r s v with
    | .some ty => .ok (.scalar ty false)
    | .none    => .error (.Unrepresentable v r s)
  | .fltlit d _ => .ok (.float d false)
  | .var n =>
    match ctx.vars.find? (fun p => p.1 == n) with
    | .some (_, ty) => .ok ty
    -- C11 6.3.2.1p4: a function designator, at the function's type
    | .none         => match ctx.funcs.find? (fun p => p.1 == n) with
      | .some (_, f) => .ok (fnType f)
      | .none        => match (if ctx.libs.contains n then libFnType? n else none) with
        | some t => .ok t
        | none   => .error (.UnboundVar n)
  | .enumConst n =>
    if enumConsts.contains n then .ok (.scalar ⟨true, .int_⟩ false)
    else .error (.UnboundVar n)
  | .cast ty e =>
    typeOf ctx enumConsts enumTypes e >>= fun srcTy =>
    let srcTy := decay srcTy
    match ty with
    -- C11 6.5.4p2: to void, an operand of any type, its value discarded
    | .void _ => .ok ty
    | .ptr dp _ =>
      -- C11 6.3.2.3p1, p5, p7: an object pointer to any object pointer type,
      -- a null pointer constant to a pointer, or an integer to a pointer; a
      -- struct or a void expression as the source is BadCast.
      -- 6.3.2.3p8: a pointer to a function converts to a pointer to another
      -- function type and to nothing else, either direction
      if isNullPtrConst enumTypes e then .ok ty
      else match srcTy with
        | .ptr sp _ =>
          match dp, sp with
          | .fn _ _, .fn _ _ => .ok ty
          | .fn _ _, _ | _, .fn _ _ => .error (.BadCast ty)
          | _, _ => .ok ty
        | .scalar _ _ | .enum _ _ =>
          match dp with
          | .fn _ _ => .error (.BadCast ty)
          | _       => resolveIntType enumTypes srcTy *> .ok ty
        | _ => .error (.BadCast ty)
    | .array _ _ | .struct _ _ _ _ | .fn _ _ => .error (.BadCast ty)
    -- C11 6.5.4p2, p4: an arithmetic operand to a floating type, never a
    -- pointer
    | .float _ _ =>
      match srcTy with
      | .float _ _ => .ok ty
      | .scalar _ _ | .enum _ _ => resolveIntType enumTypes srcTy *> .ok ty
      | _ => .error (.BadCast ty)
    | .scalar _ _ | .enum _ _ =>
      match srcTy with
      | .float _ _ => resolveIntType enumTypes ty *> .ok ty
      -- C11 6.3.2.3p6: a pointer to any integer type; to _Bool it is
      -- compared with null instead (6.3.1.2, nothing exposed), a pointer to
      -- a function's too. 6.3.2.3p8 leaves it no conversion to an integer
      | .ptr (.fn _ _) _ =>
        match ty with
        | .scalar ⟨_, .bool_⟩ _ => .ok ty
        | _ => .error (.BadCast ty)
      | .ptr _ _ => resolveIntType enumTypes ty *> .ok ty
      | _ => resolveIntType enumTypes srcTy *> .ok ty
  | .binop op l r =>
    typeOf ctx enumConsts enumTypes l >>= fun lTy =>
    typeOf ctx enumConsts enumTypes r >>= fun rTy =>
    let (lTy, rTy) := (decay lTy, decay rTy)
    -- C11 6.5.6p2: a pointer's other operand is an integer
    let intSide (t : CType) : Except TypeError Unit :=
      if (fltOf t).isSome then .error (.BadOperands op lTy rTy) else resolveIntType enumTypes t *> .ok ()
    -- C11 6.5.6p3, p9, 6.5.8p2: two pointers to compatible types, each up
    -- to its own top-level const, subtract to a ptrdiff_t, long on x86-64,
    -- or compare to an int
    match op, lTy, rTy with
    -- C11 6.5.6p2, p3: arithmetic needs a complete object pointee; void *
    -- compares (6.5.8p2: void is an object type) but moves and subtracts not
    | "-", .ptr p _, _ | "+", .ptr p _, _ | "+", _, .ptr p _ =>
      if noObject p then .error (.IncompleteType p) else
      match op, lTy, rTy with
      | "-", .ptr p _, .ptr q _ =>
        if compatible enumTypes (stripTopConst p) (stripTopConst q)
        then .ok (.scalar x86_64.ptrdiff false)
        else .error (.BadOperands op lTy rTy)
      -- C11 6.5.6p2, p3, p8: a pointer plus or minus an integer, or an
      -- integer plus a pointer, is a pointer of the same type
      | "+", .ptr p _, _ | "-", .ptr p _, _ => intSide rTy *> .ok (.ptr p false)
      | _, _, .ptr p _ => intSide lTy *> .ok (.ptr p false)
      | _, _, _ => .error (.BadOperands op lTy rTy)
    -- C11 6.5.8p2: both pointers to object types (void among them), so
    -- never to a function
    | "<", .ptr p _, .ptr q _ | "<=", .ptr p _, .ptr q _
    | ">", .ptr p _, .ptr q _ | ">=", .ptr p _, .ptr q _ =>
      if noObject p && !isVoid p then .error (.IncompleteType p)
      else if noObject q && !isVoid q then .error (.IncompleteType q)
      else if compatible enumTypes (stripTopConst p) (stripTopConst q)
      then .ok (.scalar ⟨true, .int_⟩ false)
      else .error (.BadOperands op lTy rTy)
    | _, _, _ =>
    if op == "==" || op == "!=" then
      checkEqOperands enumTypes op l lTy r rTy *> .ok (.scalar ⟨true, .int_⟩ false)
    else if op == "&&" || op == "||" then
      checkTruthy enumTypes lTy *> checkTruthy enumTypes rTy *> .ok (.scalar ⟨true, .int_⟩ false)
    -- C11 6.5.5p2, 6.5.7p2, 6.5.10p2 to 6.5.12p2: no floating operand of
    -- %, a shift or a bitwise operator; 6.5.8p6: a comparison is an int
    else if (fltOf lTy).isSome || (fltOf rTy).isSome then
      if intOnly op then .error (.BadOperands op lTy rTy)
      else if op == "<" || op == "<=" || op == ">" || op == ">=" then
        checkArith enumTypes lTy *> checkArith enumTypes rTy *> .ok (.scalar ⟨true, .int_⟩ false)
      else arithType enumTypes lTy rTy
    else
    resolveIntType enumTypes lTy >>= fun li =>
    resolveIntType enumTypes rTy >>= fun ri =>
    -- C11 6.5.7p3: shifts promote each operand separately; the result has
    -- the promoted left operand's type, not conv's common type.
    -- C11 6.5.8p6/6.5.9p3: relational and equality always yield plain int,
    -- regardless of their operands' common type.
    .ok (.scalar
      (if op == "<<" || op == ">>" then promoteType li
       else if op == "<" || op == "<=" || op == ">" || op == ">=" then ⟨true, .int_⟩
       else convType li ri) false)
  | .unop op e =>
    typeOf ctx enumConsts enumTypes e >>= fun ty =>
    let ty := decay ty
    if op == "!" then
      -- C11 6.5.3.3p1, p5: a pointer operand is accepted; result is plain int
      checkTruthy enumTypes ty *> .ok (.scalar ⟨true, .int_⟩ false)
    else if fltClass op then
      -- C11 7.12.3: a floating operand; result is plain int
      if (fltOf ty).isSome then .ok (.scalar ⟨true, .int_⟩ false) else .error (.BadOperands op ty ty)
    else match fltOf ty with
      -- C11 6.5.3.3p1: ~ takes an integer, - and + any arithmetic operand
      | some d => if op == "~" then .error (.BadOperands op ty ty) else .ok (.float d false)
      | none =>
      resolveIntType enumTypes ty >>= fun it =>
      .ok (.scalar (promoteType it) false)
  | .index b i =>
    -- C11 6.5.2.1p1: an array or a pointer, and an integer; the element's
    -- own type, which is an array again for a multidimensional array
    typeOf ctx enumConsts enumTypes b >>= fun ty =>
    typeOf ctx enumConsts enumTypes i >>= fun iTy =>
    (if (fltOf iTy).isSome then .error (.BadOperands "[]" ty iTy) else resolveIntType enumTypes iTy *> .ok ()) *>
    match ty with
    | .ptr p _ | .array p _ =>
      if noObject p then .error (.IncompleteType p) else .ok p
    | _                     => .error (.NotScalar ty)
  | .ternary c t f =>
    typeOf ctx enumConsts enumTypes c >>= fun cTy =>
    -- C11 6.5.15p2: the condition accepts a pointer
    checkTruthy enumTypes cTy *>
    typeOf ctx enumConsts enumTypes t >>= fun tTy =>
    typeOf ctx enumConsts enumTypes f >>= fun fTy =>
    let (tTy, fTy) := (decay tTy, decay fTy)
    match tTy, fTy with
    -- C11 6.5.15p3: both arms void
    | .void _, .void _ => .ok (.void false)
    -- C11 6.5.15p3, p6: a pointer arm; otherwise the arithmetic rule
    | .ptr _ _, _ | _, .ptr _ _ => checkTernaryPtrs enumTypes tTy fTy t f
    | _, _ => arithType enumTypes tTy fTy
  -- C11 6.5.17p2: the left operand is evaluated, so it is checked too
  | .comma a b => typeOf ctx enumConsts enumTypes a *> decay <$> typeOf ctx enumConsts enumTypes b
  | .incdec _ _ tgt =>
    -- C11 6.5.2.4p1, 6.5.3.1p1: the operand is a modifiable lvalue
    (if isLvalue tgt then .ok () else .error (.NotLvalue tgt)) *>
    typeOf ctx enumConsts enumTypes tgt >>= fun ty =>
    checkModifiable ty tgt *>
    match ty with
    -- C11 6.5.2.4p2: p++ moves a pointer by one element, a complete object
    | .ptr p _ => if noObject p then .error (.IncompleteType p) else .ok (stripTopConst ty)
    | .float d _ => .ok (.float d false)
    | _        => resolveIntType enumTypes ty >>= fun it => .ok (.scalar it false)
  | .assign op lhs rhs =>
    typeOf ctx enumConsts enumTypes lhs >>= fun lTy =>
    typeOf ctx enumConsts enumTypes rhs >>= fun rTy =>
    checkAssignStmt enumTypes op lhs lTy rhs rTy *>
    (if constMember ctx.structs lTy then .error (.AssignToConst lhs) else .ok ()) *>
    .ok lTy
  | .call name args =>
    match calleeSig ctx name with
    | .none => .error (.UnboundVar name)
    | .some (ret, params) =>
      -- 6.5.2.2p2, p7: a variadic one at least its fixed parameters
      if args.length < params.length ||
          (!libVariadic name && args.length != params.length) then
        .error (.ArityMismatch name params.length args.length)
      else
        (args.attach.mapM (fun ⟨a, _⟩ => typeOf ctx enumConsts enumTypes a) :
            Except TypeError (List CType)) >>=
        fun argTys =>
        checkCallArgs enumTypes params args argTys *>
        (if libVariadic name then checkFormat ctx enumTypes name params.length args argTys
         else .ok ()) *>
        .ok ret
  -- C11 6.5.2.2p6: through a declaration without a prototype, no count or
  -- type checked
  | .callNp name args =>
    match calleeSig ctx name with
    | .none => .error (.UnboundVar name)
    | .some (ret, _) =>
      (args.attach.mapM (fun ⟨a, _⟩ => typeOf ctx enumConsts enumTypes a) :
          Except TypeError (List CType)) *>
      .ok ret
  -- C11 6.5.2.2p1, p2: a pointer to a function, called with an argument
  -- for each parameter, each assignable to it
  | .callPtr fe args =>
    typeOf ctx enumConsts enumTypes fe >>= fun fty =>
    match decay fty with
    | .ptr (.fn ret ps) _ =>
      if args.length ≠ ps.length then
        .error (.ArityMismatch (calleeName fe) ps.length args.length)
      else
        (args.attach.mapM (fun ⟨a, _⟩ => typeOf ctx enumConsts enumTypes a) :
            Except TypeError (List CType)) >>=
        fun argTys =>
        checkCallArgs enumTypes (ps.map (⟨"", ·⟩)) args argTys *>
        .ok ret
    | _ => .error (.NotPointer fty)
  -- C11 6.5.3.2p3: &*e is e, not an lvalue, so a void * too
  | .addrOf (.deref e) =>
    typeOf ctx enumConsts enumTypes e >>= fun ty =>
    match decay ty with
    | .ptr p _ => .ok (.ptr p false)
    | _        => .error (.NotPointer ty)
  -- C11 6.5.3.2p1: a bit-field has no address
  | .addrOf (.member b f arrow) =>
    typeOf ctx enumConsts enumTypes b >>= fun bt =>
    if bitMember ctx bt f arrow then .error (.BitfieldOperand (.member b f arrow)) else
    (if isLvalue (.member b f arrow) then .ok () else .error (.NotLvalue (.member b f arrow))) *>
    typeOf ctx enumConsts enumTypes (.member b f arrow) >>= fun ty =>
    -- a flexible array member's: no CType points to an array of unknown length
    if isFlex ty then .error (.IncompleteType ty) else
    .ok (.ptr ty false)
  | .addrOf e =>
    -- C11 6.5.3.2p1: operand is a variable, an element a[i] or a *e; the
    -- result is a pointer to the operand's own type, qualifiers kept (an
    -- array's address points to the whole array, 6.5.3.2p3)
    (if isLvalue e then .ok () else .error (.NotLvalue e)) *>
    typeOf ctx enumConsts enumTypes e >>= fun ty =>
    .ok (.ptr ty false)
  | .deref e =>
    -- C11 6.5.3.2p2: operand must be a pointer; result is the pointee type
    typeOf ctx enumConsts enumTypes e >>= fun ty =>
    -- not to void: gcc warns, and its value could not be used
    match decay ty with
    | .ptr (.void c) _ => .error (.IncompleteType (.void c))
    -- nor to a struct the program never defines (6.2.5p22)
    | .ptr (.struct t 0 a c) _ => .error (.IncompleteType (.struct t 0 a c))
    | .ptr pointee _ => .ok pointee
    | _              => .error (.NotPointer ty)
  -- C11 6.5.3.4p1: a bit-field has no size, a flexible array member's
  -- type is incomplete
  | .sizeofExpr (.member b f arrow) =>
    typeOf ctx enumConsts enumTypes b >>= fun bt =>
    if bitMember ctx bt f arrow then .error (.BitfieldOperand (.member b f arrow)) else
    typeOf ctx enumConsts enumTypes (.member b f arrow) >>= fun ty =>
    if noObject ty || isFlex ty then .error (.IncompleteType ty) else .ok (.scalar x86_64.size false)
  -- C11 6.5.3.4p1, p2, p5: e is typed, not evaluated, and not decayed, and
  -- a complete object type, so neither void nor a function type; the result
  -- is a size_t, unsigned long on x86-64
  | .sizeofExpr e =>
    typeOf ctx enumConsts enumTypes e >>= fun ty =>
    if noObject ty then .error (.IncompleteType ty) else .ok (.scalar x86_64.size false)
  -- C11 6.5.2.3p3, p4: the member's type, const if the struct or union is
  | .member e f arrow =>
    typeOf ctx enumConsts enumTypes e >>= fun ty =>
    (if arrow then
       match decay ty with
       | .ptr p _ => .ok p
       | _        => .error (.NotPointer ty)
     else .ok ty) >>= fun sty =>
    match sty with
    | .struct tag _ _ c =>
      match ctx.structs.find? (·.name == tag) with
      | some d =>
        match d.fields.findIdx? (·.1 == f) with
        | some i =>
          match d.fields[i]?, d.widths.lookup i with
          -- a bit-field at its promoted type (bitType)
          | some (_, fty), some w =>
            let bt := bitType ((resolveIntType enumTypes fty).toOption.map (.scalar · false) |>.getD fty) w
            .ok (if c || topConst fty then addConst bt else bt)
          | some (_, fty), none => .ok (if c then addConst fty else fty)
          | none, _ => .error (.NoMember sty f)
        | none => .error (.NoMember sty f)
      | none => .error (.NoMember sty f)
    | _ => .error (.NoMember sty f)
  -- a flexible array member's is its first element's address
  | .field _ _ _ ty => .ok (.ptr (match ty with | .array t 0 => t | _ => ty) false)
  | .bitfield _ _ _ _ w ty => .ok (bitType ty w)
  | .unseq _ _ => .ok (.scalar ⟨true, .int_⟩ false)
  | .quiet e => typeOf ctx enumConsts enumTypes e
  | .initList _ => .error (.BadInitializer "an initializer list is not an expression")
  -- C11 6.5.2.5p4: its type, an open array's length given by the importer;
  -- the type checker checks its list as a declaration's (Run.lean)
  | .compound ty _ => .ok ty
  | .agg ty _ => .ok ty
termination_by e => sizeOf e
decreasing_by
  all_goals first
    | (have h := List.sizeOf_lt_of_mem ‹_ ∈ (_ : List CExpr)›; simp at h ⊢; omega)
    | simp_wf; omega
    | simp_wf

-- a call through a pointer's result type and parameters, from the
-- callee's own static type, in calleeSig's shape
def fnSig (ctx : TyCtx) (fe : CExpr) : Option (CType × List Param) :=
  match (typeOf ctx [] [] fe).toOption.map decay with
  | some (.ptr (.fn ret ps) _) => some (ret, ps.map (⟨"", ·⟩))
  | _ => none

-- C11 6.7.9p17-20: the subobjects an initializer list sets, in order, each
-- with its path from the object, type, byte offset and expression; an
-- expression meets the first scalar left, or a whole struct or union of
-- its own type (p13), and a list without braces for an aggregate takes as
-- many items as the aggregate needs (p20); a designator starts again from
-- the list's own object (p17); the subobjects not set are zero (p21); a
-- bit-field's leaf has its bit within the byte and width (bitAt)
abbrev Leaf := List (Sum Nat String) × CType × Nat × Option (Nat × Nat) × CExpr

-- one past the last byte a leaf sets: a bit-field's, the bytes its bits
-- lie in
private def leafEnd : Leaf → Nat
  | (_, _, o, some (b, w), _) => o + (b + w + 7) / 8
  | (_, t, o, none, _) => o + typeSize t

-- an object type's subobjects: count (none: the length of an array that
-- the initializer gives), and the one at a position: designator, type,
-- offset, bit-field's bits; an unnamed member takes no item (p9)
private def subCount (structs : List CStructDef) (open_ : Bool) : CType → Option Nat
  | .array _ n => if open_ then none else some n
  | .struct tag _ _ _ => some ((structs.find? (·.name == tag)).map
      (fun d => (d.fields.filter (·.1 != "")).length) |>.getD 0)
  | _ => some 0

private def subAt (structs : List CStructDef) (ty : CType) (i : Nat) :
    Option (Sum Nat String × CType × Nat × Option (Nat × Nat)) :=
  match ty with
  | .array e _ => some (.inl i, e, i * typeSize e, none)
  | .struct tag _ _ _ => (structs.find? (·.name == tag)).bind fun d =>
      (((layoutOf d).1.zipIdx.filter (·.1.1 != ""))[i]?).map fun ((f, t, o), j) =>
        (.inr f, t, o, bitAt d j)
  | _ => none

private def isUnionTy (structs : List CStructDef) : CType → Bool
  | .struct tag _ _ _ => (structs.find? (·.name == tag)).any (·.isUnion)
  | _ => false

private def isAgg : CType → Bool
  | .array _ _ | .struct _ _ _ _ => true
  | _ => false

-- the walk; fuel bounds it (each call takes one), open_ marks the
-- outermost array, whose length the items give (p22)
structure InitWalk where
  structs : List CStructDef
  -- an expression's struct or union type, for p13
  tyOf    : CExpr → Option CType
  -- the string literals' objects, by name, and their bytes without the null
  lits    : Std.HashMap String (List Nat) := {}

-- an array of a character type, its element type and length (p14)
def charArr : CType → Option (CType × Nat)
  | .array e@(.scalar ⟨_, .char_⟩ _) n | .array e@(.scalar ⟨_, .plainChar_⟩ _) n => some (e, n)
  | _ => none

-- the bytes of string literal e, if it is one
private def litOf (w : InitWalk) : CExpr → Option (List Nat)
  | .var n => w.lits.get? n
  | _ => none

-- a character array from a string literal (p14): its bytes in order, the
-- null too if there is room or the length is the literal's; more bytes than
-- the array holds is a constraint violation (p2)
private def strLeaves (ty : CType) (path : List (Sum Nat String)) (off : Nat) (open_ : Bool)
    (bs : List Nat) (ls : List Leaf) : Except String (List Leaf × Nat) :=
  match charArr ty with
  | none => .error "not a character array"
  | some (e, n) =>
    if !open_ && bs.length > n then .error "initializer-string for array is too long"
    else
      let k := if open_ then bs.length + 1 else min n (bs.length + 1)
      let new : List Leaf := ((bs ++ [0]).take k).zipIdx.map fun ((b : Nat), i) =>
        (path ++ [Sum.inl i], e, off + i, none, CExpr.intlit (b : Int) .dec "")
      .ok (new.reverse ++ ls, if open_ then k else 0)

private def sameStruct : CType → CType → Bool
  | .struct a _ _ _, .struct b _ _ _ => a == b
  | _, _ => false

-- the walk's state: its leaves, newest first; for an open array, the
-- length so far; one past the last byte any leaf sets
private structure St where
  ls : List Leaf
  mx : Nat
  hi : Nat

-- a leaf added
private def St.add (st : St) (l : Leaf) : St :=
  { st with ls := l :: st.ls, hi := max st.hi (leafEnd l) }

-- a leaf zeroing a subobject: .agg with no items
private def clearOf (path : List (Sum Nat String)) (ty : CType) (off : Nat) : Leaf :=
  (path, ty, off, none, .agg ty [])

-- the last leaf so far that sets a byte of [off, off + size); none at once
-- past every leaf, as when items go forward
private def lastIn (st : St) (off size : Nat) : Option Leaf :=
  if st.hi ≤ off then none
  else st.ls.find? fun l@(_, _, o, _, _) => o < off + size && off < leafEnd l

-- a list in braces initializes its whole subobject, what earlier items set
-- in it included (DR 253): a zeroing leaf first, unless it is still zero
private def braceClear (ty : CType) (path : List (Sum Nat String)) (off : Nat) (st : St) : St :=
  match lastIn st off (typeSize ty) with
  | none => st
  | some l@(_, _, o, _, .agg _ []) => if o ≤ off && off + typeSize ty ≤ leafEnd l then st
                                      else st.add (clearOf path ty off)
  | some _ => st.add (clearOf path ty off)

-- a union holds one member: choosing another than the one an earlier item
-- set starts it again; a designator into a member keeps the rest of what
-- set the union whole (DR 413)
private def unionClear (w : InitWalk) (ty : CType) (path : List (Sum Nat String)) (off : Nat)
    (d : Sum Nat String) (st : St) : St :=
  if !isUnionTy w.structs ty then st else
  match lastIn st off (typeSize ty) with
  | some (p, _, _, _, _) =>
    if p.length > path.length && p.take path.length == path && p[path.length]? != some d then
      st.add (clearOf path ty off)
    else st
  | none => st

mutual
-- the subobjects of ty from position pos on, from items, until ty is full
-- or the items end; implicit (a list without braces) stops at a
-- designator, which belongs to the list with braces around it
private def fill (w : InitWalk) (fuel : Nat) (open_ : Bool) (ty : CType)
    (path : List (Sum Nat String)) (off pos : Nat) (implicit : Bool)
    (items : List (List (Sum Nat String) × CExpr)) (st : St) :
    Except String (St × List (List (Sum Nat String) × CExpr)) :=
  match fuel with
  | 0 => .error "initializer too deep"
  | fuel + 1 =>
  match items with
  | [] => .ok (st, [])
  | (ds, e) :: rest =>
    if !ds.isEmpty then
      if implicit then .ok (st, items)
      else do
        let (st, rest', p) ← designate w fuel open_ ty path off ds e rest st
        fill w fuel open_ ty path off p false rest' st
    else
      let full : Bool := match subCount w.structs open_ ty with
        | some n => pos ≥ n
        | none   => false
      if full then
        if implicit then .ok (st, items)
        -- C11 6.7.9p2
        else .error "too many initializers"
      else match subAt w.structs ty pos with
        | none => .error "too many initializers"
        | some (d, sty, soff, bits) =>
          -- a gcc extension
          if isFlex sty then .error "initialization of a flexible array member" else do
          let st := { st with mx := if open_ then max st.mx (pos + 1) else st.mx }
          let st := unionClear w ty path off d st
          let (st, rest') ← one w fuel sty (path ++ [d]) (off + soff) bits e rest st
          let next := if isUnionTy w.structs ty then (subCount w.structs open_ ty).getD 0 else pos + 1
          fill w fuel open_ ty path off next implicit rest' st

-- one subobject of type ty from expression or list e, without designators;
-- bits: a bit-field's (bitAt)
private def one (w : InitWalk) (fuel : Nat) (ty : CType) (path : List (Sum Nat String)) (off : Nat)
    (bits : Option (Nat × Nat)) (e : CExpr) (rest : List (List (Sum Nat String) × CExpr)) (st : St) :
    Except String (St × List (List (Sum Nat String) × CExpr)) :=
  match fuel with
  | 0 => .error "initializer too deep"
  | fuel + 1 =>
  -- p14: a character array from a string literal, in braces or not
  let lit := match e with
    | .initList [([], x)] => litOf w x
    | x => litOf w x
  match charArr ty, lit with
  | some _, some bs => do
    let st := braceClear ty path off st
    let (ls, _) ← strLeaves ty path off false bs st.ls
    .ok ({ st with ls, hi := max st.hi (off + typeSize ty) }, rest)
  | _, _ =>
  match e with
  | .initList [] => .error "empty initializer"
  | .initList its =>
    if isAgg ty then do
      let (st, _) ← fill w fuel false ty path off 0 false its (braceClear ty path off st)
      .ok (st, rest)
    -- p11: a scalar's initializer, in braces at most once
    else match its with
      | [([], x)] => match x with
        | .initList _ => .error "too many braces around a scalar initializer"
        | _ => .ok (st.add (path, ty, off, bits, x), rest)
      -- p6, p7: a designator names an element or a member
      | (_ :: _, _) :: _ => .error "designator in a scalar's initializer"
      | _ => .error "too many initializers"
  | x =>
    if !isAgg ty || (w.tyOf x).any (sameStruct ty) then
      .ok (st.add (path, ty, off, bits, x), rest)
    else
      fill w fuel false ty path off 0 true (([], x) :: rest) st

-- a designated item: the subobject the designators name, then, inside the
-- first one, the items after it in order; the position after the first
private def designate (w : InitWalk) (fuel : Nat) (open_ : Bool) (ty : CType)
    (path : List (Sum Nat String)) (off : Nat) (ds : List (Sum Nat String)) (e : CExpr)
    (rest : List (List (Sum Nat String) × CExpr)) (st : St) :
    Except String (St × List (List (Sum Nat String) × CExpr) × Nat) :=
  match fuel with
  | 0 => .error "initializer too deep"
  | fuel + 1 =>
  match ds with
  | [] => .error "no designator"
  | d :: ds' => do
    -- C11 6.7.9p6, p7: an index in the array's bounds, a member's name
    let pos ← match d, ty with
      | .inl i, .array _ n => if !open_ && i ≥ n then .error "array index in initializer out of bounds"
                              else .ok i
      | .inr f, .struct tag _ _ _ =>
        match (w.structs.find? (·.name == tag)).bind (fun s =>
            (s.fields.filter (·.1 != "")).findIdx? (·.1 == f)) with
        | some i => .ok i
        | none => .error s!"no member {f} to initialize"
      | .inl _, _ => .error "array index in initializer of a non-array"
      | .inr f, _ => .error s!"member {f} in initializer of a non-struct"
    let some (sd, sty, soff, bits) := subAt w.structs ty pos | .error "bad designator"
    if isFlex sty then .error "initialization of a flexible array member"
    let st := { st with mx := if open_ then max st.mx (pos + 1) else st.mx }
    let next := if isUnionTy w.structs ty then (subCount w.structs open_ ty).getD 0 else pos + 1
    let st := unionClear w ty path off sd st
    if ds'.isEmpty then do
      let (st, rest') ← one w fuel sty (path ++ [sd]) (off + soff) bits e rest st
      .ok (st, rest', next)
    else if isAgg sty then do
      let (st, rest', p) ← designate w fuel false sty (path ++ [sd]) (off + soff) ds' e rest st
      let (st, rest'') ← fill w fuel false sty (path ++ [sd]) (off + soff) p true rest' st
      .ok (st, rest'', next)
    else .error "designator into a scalar"
end

-- an initializer list for an object of type ty: its subobjects set, in
-- order, and, for an array whose length it gives (open_), that length
def resolveInit (w : InitWalk) (open_ : Bool) (ty : CType)
    (items : List (List (Sum Nat String) × CExpr)) : Except String (List Leaf × Nat) := do
  -- a bound on the walk, far past any program's: every call takes an item
  -- or goes one type down
  let fuel := 2 ^ 24
  let st : St := { ls := [], mx := 0, hi := 0 }
  if items.isEmpty then .error "empty initializer"
  -- p14, p22: a character array from a string literal sized by it
  else if let (some _, [([], x)]) := (charArr ty, items) then
    match litOf w x with
    | some bs => strLeaves ty [] 0 open_ bs [] |>.map fun (ls, n) => (ls.reverse, n)
    | none => do
      let (st, _) ← fill w fuel open_ ty [] 0 0 false items st
      .ok (st.ls.reverse, st.mx)
  else if isAgg ty then do
    let (st, _) ← fill w fuel open_ ty [] 0 0 false items st
    .ok (st.ls.reverse, st.mx)
  else do
    let (st, _) ← one w fuel ty [] 0 none (.initList items) [] st
    .ok (st.ls.reverse, st.mx)

-- the leaves a list runs, from resolveInit's, as gcc and clang run them:
-- one that a later leaf sets again, or sets a subobject around, is not
-- evaluated (C11 6.7.9p19 and its footnote, DR 208); the rest in the
-- order of their offsets, a bit-field's in bits (p23 leaves it open), a
-- later leaf inside an earlier one still after it, the sort being
-- stable. A leaf past every
-- byte set so far drops nothing, so dropping is linear on a list that
-- goes forward
def settle (ls : List Leaf) : List Leaf :=
  let (kept, _) := ls.foldl (fun (ks, hi) l =>
    let (p, _, o, _, _) := l
    let ks := if hi ≤ o then ks else ks.filter fun (q, _, _, _, _) => !p.isPrefixOf q
    (l :: ks, max hi (leafEnd l))) (([] : List Leaf), 0)
  kept.reverse.mergeSort fun (_, _, o, b, _) (_, _, o', b', _) =>
    8 * o + (b.map (·.1)).getD 0 ≤ 8 * o' + (b'.map (·.1)).getD 0

-- the walk for code typed by ctx
def initWalk (ctx : TyCtx) (enumConsts : List String := []) (enums : List CEnumDef := []) : InitWalk :=
  { structs := ctx.structs, tyOf := fun e => (typeOf ctx enumConsts enums e).toOption, lits := ctx.lits }

-- a declaration's initializer as a list: its own, or a string literal for a
-- character array (p14); none for an expression
def initItems (w : InitWalk) (ty : CType) : Option CExpr → Option (List (List (Sum Nat String) × CExpr))
  | some (.initList its) => some its
  | some e => if (charArr ty).isSome && (litOf w e).isSome then some [([], e)] else none
  | none => none

-- e assignable to d (C11 6.5.16.1), e's type checked first
def assignableTo (ctx : TyCtx) (enumConsts : List String) (enums : List CEnumDef) (d : CType)
    (e : CExpr) : Except TypeError Unit := do
  checkAssignable enums d e (← typeOf ctx enumConsts enums e)

-- C11 6.7.9p11: the initializer must be assignable to the declared type;
-- a list's expressions each to its subobject's (p17-20), by chk; an array
-- of unknown size has the length its list gives (p22)
-- p14: a character array from a string literal as from a list
def checkInit (ctx : TyCtx) (enumConsts : List String) (enums : List CEnumDef)
    (chk : CType → CExpr → Except TypeError Unit) (ty : CType) (init : Option CExpr) :
    Except TypeError Unit :=
  let w := initWalk ctx enumConsts enums
  match initItems w ty init, ty, init with
  | some items, _, _ =>
    match resolveInit w false ty items with
    | .error m => .error (.BadInitializer m)
    | .ok (leaves, _) => leaves.forM fun (_, lty, _, _, e) => match e with
        -- a zeroing leaf
        | .agg _ [] => .ok ()
        | _ => chk lty e
  | none, .array _ _, some (.var v) =>
    if w.lits.contains v then .error (.BadInitializer "a string literal for an array not of characters")
    else chk ty (.var v)
  | none, .array _ 0, _ => .error (.BadInitializer "an array of unknown size needs an initializer list")
  | none, _, some e => chk ty e
  | none, _, none => .ok ()

-- C11 6.5.2.5p2-3: each compound literal in e, nested ones too, has its
-- list checked as a declaration's of its type
def checkCompounds (ctx : TyCtx) (enumConsts : List String) (enums : List CEnumDef) (e : CExpr) :
    Except TypeError Unit :=
  let f (x : CExpr) : StateM (List (CType × List (List (Sum Nat String) × CExpr))) CExpr := do
    if let .compound ty its := x then modify ((ty, its) :: ·)
    pure x
  ((mapE f e).run []).2.reverse.forM fun (ty, its) =>
    checkInit ctx enumConsts enums (assignableTo ctx enumConsts enums) ty (some (.initList its))

-- each sizeof e by its value, an unsigned long (6.5.3.4p2, p5), once e's
-- type is known and its compound literals' lists check; e is not evaluated.
-- the "ul" suffix spells x86_64.size, which literalType gives it
def foldSizeof (ctx : TyCtx) (enumConsts : List String) (enums : List CEnumDef) :
    CExpr → CExpr
  | .sizeofExpr e => match checkCompounds ctx enumConsts enums e *> typeOf ctx enumConsts enums e with
    | .ok ty   => .intlit (typeSize ty) .dec "ul"
    | .error _ => .sizeofExpr e
  | .binop op l r  => .binop op (foldSizeof ctx enumConsts enums l) (foldSizeof ctx enumConsts enums r)
  | .unop op e     => .unop op (foldSizeof ctx enumConsts enums e)
  | .cast ty e     => .cast ty (foldSizeof ctx enumConsts enums e)
  | .ternary c t f =>
      .ternary (foldSizeof ctx enumConsts enums c) (foldSizeof ctx enumConsts enums t)
        (foldSizeof ctx enumConsts enums f)
  | .index b i     => .index (foldSizeof ctx enumConsts enums b) (foldSizeof ctx enumConsts enums i)
  | .addrOf e      => .addrOf (foldSizeof ctx enumConsts enums e)
  | .deref e       => .deref (foldSizeof ctx enumConsts enums e)
  | .member e f a  => .member (foldSizeof ctx enumConsts enums e) f a
  | .initList its  => .initList (its.attach.map fun ⟨(d, e), _⟩ => (d, foldSizeof ctx enumConsts enums e))
  | e              => e
termination_by e => sizeOf e
decreasing_by
  all_goals first
    | decreasing_tactic
    | (have := List.sizeOf_lt_of_mem ‹_ ∈ _›; simp only [Prod.mk.sizeOf_spec] at *; simp_wf; omega)
