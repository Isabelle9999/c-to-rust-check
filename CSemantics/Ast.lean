-- AST inductives mirroring the JSON schema emitted by frontend/c_to_json.py

-- integer rank in the C type hierarchy
inductive Rank where
  | bool_ | char_ | plainChar_ | short_ | int_ | long_ | longLong_
  deriving Repr, BEq, DecidableEq

-- C integer type: signedness + rank
structure IntType where
  signed : Bool
  rank   : Rank
  deriving Repr, BEq

-- literal radix; char_ for character-constant literals
inductive LitRadix where
  | dec | hex | oct | char_
  deriving Repr, BEq

-- enum definition: tag name + ordered (enumerator, value) list
structure CEnumDef where
  name    : String
  members : List (String × Int)
  deriving Repr, BEq, Inhabited

-- scalar, array, enum, pointer, and struct or union types; an array's
-- length is part of its type, and a parameter declared as an array is a
-- pointer (C11 6.7.6.3p7). ptr's isConst is the pointer's own constness;
-- pointee carries its own. A struct or union is named by its tag (one tag
-- namespace, 6.2.3) and carries its size and alignment, fixed when the
-- document is read; its members are in CProgram.structs.
inductive CType where
  | scalar (ty : IntType) (isConst : Bool)
  | array  (elem : CType) (len : Nat)
  | enum   (name : String) (isConst : Bool)
  | ptr    (pointee : CType) (isConst : Bool)
  | struct (tag : String) (size align : Nat) (isConst : Bool)
  -- C11 6.2.5p19: no values; a function's result, a pointer's pointee or a
  -- cast's type, never an object's
  | void   (isConst : Bool)
  -- C11 6.2.5p10: float (dbl false), binary32, or double (dbl true),
  -- binary64 (Annex F)
  | float  (dbl isConst : Bool)
  -- C11 6.2.5p20: a function type names its result and its parameters'
  -- types; it carries no qualifier (6.7.3p9) and is never an object's type.
  -- no variadic case: the front end rejects an ellipsis parameter
  | fn     (ret : CType) (params : List CType)
  deriving Repr, BEq

-- struct or union definition: tag, kind, members in declaration order;
-- widths: each bit-field's member position and width (C11 6.7.2.1p9). an
-- unnamed bit-field is the member named "" (p12), which no expression names.
-- pack: the n of a #pragma pack(n) in effect at the definition, so no member
-- is aligned past n (the definition's own, not C's). flex: the last member
-- is a flexible array member, typed .array T 0, the one array of length 0
-- (C11 6.7.2.1p18)
structure CStructDef where
  name    : String
  isUnion : Bool
  fields  : List (String × CType)
  widths  : List (Nat × Nat) := []
  pack    : Option Nat := none
  flex    : Bool := false
  deriving Repr, BEq, Inhabited

-- function parameter
structure Param where
  name : String
  ty   : CType
  deriving Repr, BEq

-- lvalues reuse CExpr (.var / .index); the frontend's _lv emits the same JSON shape
inductive CExpr where
  | intlit  (value : Int) (radix : LitRadix) (suffix : String)
  -- C11 6.4.4.2: a floating constant, double (dbl true) or float, as its
  -- bits, the front end's rounding of its text
  | fltlit  (dbl : Bool) (bits : Nat)
  | var     (name : String)
  | binop   (op : String) (l r : CExpr)
  | unop    (op : String) (e : CExpr)
  | incdec  (op : String) (pos : String) (target : CExpr)
  | ternary (cond t f : CExpr)
  | comma   (first second : CExpr)
  | index   (base idx : CExpr)
  | call    (name : String) (args : List CExpr)
  -- a call through a pointer to a function (C11 6.5.2.2p1)
  | callPtr (fn : CExpr) (args : List CExpr)
  -- surface only: a call through a declaration without a prototype
  -- (C11 6.5.2.2p6)
  | callNp  (name : String) (args : List CExpr)
  -- surface: assign in expression position; elaborator lifts to CStmt.assign
  | assign  (op : String) (lhs : CExpr) (rhs : CExpr)
  -- explicit type conversion; evaluates operand then applies convert to target type
  | cast      (ty : CType) (e : CExpr)
  -- enum constant reference; resolveEnumsProg substitutes this with intlit before elab
  | enumConst (name : String)
  -- &e; e must be a variable or a deref (C11 6.5.3.2p1)
  | addrOf    (e : CExpr)
  -- *e; e must be a pointer (C11 6.5.3.2p2); also usable as an lvalue
  | deref     (e : CExpr)
  -- sizeof e: the size of e's type, e not evaluated (C11 6.5.3.4p2); the
  -- elaborator puts the size in its place
  | sizeofExpr (e : CExpr)
  -- e.f (arrow false) or e->f (arrow true) (C11 6.5.2.3); the elaborator
  -- turns it into a member's address
  | member    (e : CExpr) (field : String) (arrow : Bool)
  -- core only: the address of member name, of type ty at byte offset off,
  -- of the struct or union p points to
  | field     (p : CExpr) (name : String) (off : Nat) (ty : CType)
  -- core only: the bit-field name of the struct or union p points to, its
  -- width bits from bit shift of the byte off bytes in (C11 6.7.2.1p11), of
  -- declared type ty; an lvalue, read by evalExpr and written by assignBits
  | bitfield  (p : CExpr) (name : String) (off shift width : Nat) (ty : CType)
  -- core only: C11 6.5p2 between two evaluations with no order between
  -- them; each access is (guard, write, lvalue), counted when its guard is
  -- nonzero; traps when one side writes an object the other side accesses.
  -- An access f(t) is a call (6.5.2.2p10), skipped here; the runner's
  -- observer compares it (Run.lean)
  | unseq     (a b : List (CExpr × Bool × CExpr))
  -- core only: e's value, or 0 when evaluating e traps; the checks' own
  -- snapshots never trap (the program traps there itself)
  | quiet     (e : CExpr)
  -- surface: { items } (C11 6.7.9), an initializer; each item has its
  -- designators, an element's index (.inl, the importer's value of its
  -- constant expression) or a member's name (.inr), and its expression or
  -- nested list
  | initList  (items : List (List (Sum Nat String) × CExpr))
  -- surface: (ty){ items } (C11 6.5.2.5), an unnamed object of type ty set
  -- by its list as a declaration's is; an lvalue. The importer gives an
  -- array of unknown size its list's length, and makes one outside a
  -- function a static; the elaborator makes one inside a function an object
  -- of its block
  | compound  (ty : CType) (items : List (List (Sum Nat String) × CExpr))
  -- core only: the value of an object of type ty that is zero but for the
  -- items: each at its path, byte offset, bit-field's bit in that byte and
  -- width (none for any other), and type, from its expression
  | agg       (ty : CType) (items : List (List (Sum Nat String) × Nat × Option (Nat × Nat) × CType × CExpr))
  deriving Repr, BEq

-- switch case label: integer constant expressions (C11 6.8.4.2p3) or default
inductive CaseLabel where
  | explicit (vals : List CExpr)
  | dflt
  deriving Repr, BEq

-- source location in GNU error-message format (file:line:col)
-- file = none means the program's own file; col = none when unknown
structure Loc where
  file : Option String
  line : Nat
  col  : Option Nat
  deriving Repr, BEq

mutual

inductive CStmt where
  | decl     (name : String) (ty : CType) (init : Option CExpr)
  -- statement assign; core form; surface CExpr.assign elaborates here
  | assign   (op : String) (lhs : CExpr) (rhs : CExpr)
  | ite      (cond : CExpr) (thn : List CStmt) (els : Option (List CStmt))
  | whl      (cond : CExpr) (body : List CStmt)
  | dowhile  (cond : CExpr) (body : List CStmt)
  | for_     (init : Option CStmt) (cond : Option CExpr)
             (step : Option CStmt) (body : List CStmt)
  | switch   (scrut : CExpr) (cases : List CCase)
  | brk
  -- a position a goto reaches; does nothing (C11 6.8.1). a labeled
  -- statement is its marker before its statement
  | label    (name : String)
  -- C11 6.8.6.1; id: the goto's number in its function, 0 until the
  -- elaborator numbers it
  | goto     (label : String) (id : Nat)
  -- surface only: continue (6.8.6.2), lowered to a goto
  | contin
  -- core only: a call whose arguments, after the default argument
  -- promotions, do not match fn's parameters (C11 6.5.2.2p6), in number
  -- when byCount
  | badCall  (fn : String) (byCount : Bool) (args : List CExpr)
  | ret      (value : Option CExpr)
  | exprstmt (expr : CExpr)
  -- compound statement { ... } (C11 6.8.2); the elaborator keeps one that
  -- declares a memory object and splices any other (names are unique per
  -- function)
  | block    (body : List CStmt)
  -- core only: declaration of a memory object (an address-taken variable),
  -- allocated on entry to the block whose body holds it
  | obj      (name : String) (ty : CType) (init : Option CExpr)
  -- source location wrapper; invariant: never directly wraps codeLoc
  | codeLoc  (loc : Loc) (s : CStmt)

-- single case shape: label (explicit or default) + body; mirrors frontend "vals" field
inductive CCase where
  | mk (label : CaseLabel) (body : List CStmt)

end

deriving instance Repr for CStmt, CCase
deriving instance BEq for CStmt, CCase

-- redecls: the types of its other declarations; npRets: the result types
-- of its declarations without a prototype
structure CFunc where
  name    : String
  ret     : CType
  params  : List Param
  body    : List CStmt
  loc     : Option Loc := none
  redecls : List CType := []
  npRets  : List CType := []
  -- the library's own, from frontend/lib
  lib     : Bool := false
  deriving Repr, BEq

-- an object with static storage duration (C11 6.2.4p3): one at file scope,
-- or a block-scope static under a name of its own; its initializer is a
-- constant expression (6.7.9p4), and with none it is zero (6.7.9p10);
-- redecls: the types of its other declarations
structure CStatic where
  name    : String
  ty      : CType
  init    : Option CExpr
  loc     : Option Loc := none
  redecls : List CType := []
  -- a string literal's object (6.4.5p6), read-only; bytes: its bytes,
  -- without the null
  lit     : Option (List Nat) := none
  -- one of the three standard streams (C11 7.21.1p3), 0 stdin, 1 stdout,
  -- 2 stderr
  stream  : Option Nat := none
  -- the library's own, from frontend/lib
  lib     : Bool := false
  deriving Repr, BEq

structure CProgram where
  file      : String
  functions : List CFunc
  enums     : List CEnumDef := []
  structs   : List CStructDef := []
  -- _Static_assert declarations (C11 6.7.10), each with its location
  asserts   : List (CExpr × Option Loc) := []
  statics   : List CStatic := []
  -- the library functions the program declared at file scope (C11 7.22.3's
  -- four and 7.21.7's), in declaration order
  libs      : List String := []
  -- each name the front end emitted in place of a source name, with that
  -- source name, for messages
  names     : List (String × String) := []
  deriving Repr, BEq

-- e with f applied to every expression in it, innermost first
partial def mapE {m : Type → Type} [Monad m] (f : CExpr → m CExpr) (e : CExpr) : m CExpr := do
  let g := mapE f
  let x : CExpr ← match e with
    | .binop o l r     => do pure (CExpr.binop o (← g l) (← g r))
    | .unop o x        => do pure (CExpr.unop o (← g x))
    | .incdec o p x    => do pure (CExpr.incdec o p (← g x))
    | .ternary c t e   => do pure (CExpr.ternary (← g c) (← g t) (← g e))
    | .comma a b       => do pure (CExpr.comma (← g a) (← g b))
    | .index b i       => do pure (CExpr.index (← g b) (← g i))
    | .call n as       => do pure (CExpr.call n (← as.mapM g))
    | .callPtr x as    => do pure (CExpr.callPtr (← g x) (← as.mapM g))
    | .callNp n as     => do pure (CExpr.callNp n (← as.mapM g))
    | .assign o l r    => do pure (CExpr.assign o (← g l) (← g r))
    | .cast t x        => do pure (CExpr.cast t (← g x))
    | .addrOf x        => do pure (CExpr.addrOf (← g x))
    | .deref x         => do pure (CExpr.deref (← g x))
    | .sizeofExpr x    => do pure (CExpr.sizeofExpr (← g x))
    | .member x n a    => do pure (CExpr.member (← g x) n a)
    | .initList its    => do pure (CExpr.initList (← its.mapM fun (d, x) => do pure (d, ← g x)))
    | .compound t its  => do pure (CExpr.compound t (← its.mapM fun (d, x) => do pure (d, ← g x)))
    | .field p n o t   => do pure (CExpr.field (← g p) n o t)
    | .bitfield p n o s w t => do pure (CExpr.bitfield (← g p) n o s w t)
    | .quiet x         => do pure (CExpr.quiet (← g x))
    | .unseq a b       => do
      let h (acc : CExpr × Bool × CExpr) : m (CExpr × Bool × CExpr) := do
        pure (← g acc.1, acc.2.1, ← g acc.2.2)
      pure (CExpr.unseq (← a.mapM h) (← b.mapM h))
    | .agg t its       => do pure (CExpr.agg t (← its.mapM fun (d, o, b, t, x) => do pure (d, o, b, t, ← g x)))
    | x                => pure x
  f x

-- s with f applied to every expression in it
partial def mapS {m : Type → Type} [Monad m] (f : CExpr → m CExpr) (s : CStmt) : m CStmt := do
  let e := mapE f
  let g := mapS f
  match s with
  | .decl n t i     => return .decl n t (← i.mapM e)
  | .obj n t i      => return .obj n t (← i.mapM e)
  | .assign o l r   => return .assign o (← e l) (← e r)
  | .ite c t el     => return .ite (← e c) (← t.mapM g) (← el.mapM (·.mapM g))
  | .whl c b        => return .whl (← e c) (← b.mapM g)
  | .dowhile c b    => return .dowhile (← e c) (← b.mapM g)
  | .for_ i c st b  => return .for_ (← i.mapM g) (← c.mapM e) (← st.mapM g) (← b.mapM g)
  | .switch x cs    => return .switch (← e x) (← cs.mapM fun (.mk l b) => do
      let l ← match l with
        | .explicit vs => pure (CaseLabel.explicit (← vs.mapM e))
        | .dflt => pure CaseLabel.dflt
      return .mk l (← b.mapM g))
  | .ret v          => return .ret (← v.mapM e)
  | .exprstmt x     => return .exprstmt (← e x)
  | .block b        => return .block (← b.mapM g)
  | .codeLoc l x    => return .codeLoc l (← g x)
  | .brk            => return .brk
  | .label n        => return .label n
  | .goto l i       => return .goto l i
  | .contin         => return .contin
  | .badCall f b as => return .badCall f b (← as.mapM e)

-- strip outermost codeLoc wrapper; identity on non-codeLoc statements
def unLoc : CStmt → CStmt
  | .codeLoc _ s => s
  | s            => s

-- the objects a block allocates on entry (C11 6.2.4p6): those its
-- statements declare, in an if's arms too, since the arms the elaborator
-- makes for ?:, && and || are no blocks of C, and in a loop's own list,
-- its condition's and step's, since a loop is entered once (6.8.5p5); a
-- block or switch inside allocates its own, and an if's arm, a loop's body
-- and a loop are blocks when they declare one (Elab.lean's wrapObjs)
mutual
def stmtObjs : CStmt → List (String × CType)
  | .obj n ty _          => [(n, ty)]
  | .ite _ t none        => blockObjs t
  | .ite _ t (some e)    => blockObjs t ++ blockObjs e
  | .whl _ b             => blockObjs b
  | .codeLoc _ s         => stmtObjs s
  | _                    => []

def blockObjs : List CStmt → List (String × CType)
  | []      => []
  | s :: ss => stmtObjs s ++ blockObjs ss
end

-- strip codeLoc everywhere in the statement tree (used in tests only, not in proofs)
mutual
  partial def stripLocs : CStmt → CStmt
    | .codeLoc _ s   => stripLocs s
    | .ite c thn els =>
        .ite c (thn.map stripLocs)
               (els.map (List.map stripLocs))
    | .whl c body    => .whl c (body.map stripLocs)
    | .dowhile c b   => .dowhile c (b.map stripLocs)
    | .for_ i c st b =>
        .for_ (i.map stripLocs) c (st.map stripLocs) (b.map stripLocs)
    | .switch e cs   => .switch e (cs.map stripLocsCase)
    | .block body    => .block (body.map stripLocs)
    | s              => s

  partial def stripLocsCase : CCase → CCase
    | .mk l body => .mk l (body.map stripLocs)
end

-- construction sanity: max2 program
private def max2Ast : CProgram := {
  file := "max2.c"
  functions := [{
    name   := "max2"
    ret    := .scalar ⟨true, .int_⟩ false
    params := [⟨"x", .scalar ⟨true, .int_⟩ false⟩, ⟨"y", .scalar ⟨true, .int_⟩ false⟩]
    body   := [.ite (.binop ">=" (.var "x") (.var "y"))
                    [.ret (.some (.var "x"))]
                    (.some [.ret (.some (.var "y"))])]
  }]
}

#guard (match max2Ast.functions with
        | [f] => f.name == "max2" && f.params.length == 2
        | _   => false)

-- switch sanity: one explicit case (vals [0]) and a default
private def switchEx : CStmt :=
  .switch (.var "d") [
    .mk (.explicit [.intlit 0 .dec ""]) [.assign "=" (.var "r") (.intlit 0 .dec ""), .brk],
    .mk .dflt           [.assign "=" (.var "r") (.intlit (-1) .dec ""), .brk]
  ]

#guard (match switchEx with
        | .switch _ [_, .mk .dflt _] => true
        | _ => false)

-- unLoc sanity
#guard (unLoc (.codeLoc ⟨none, 1, none⟩ .brk) == .brk)
#guard (unLoc .brk == .brk)
