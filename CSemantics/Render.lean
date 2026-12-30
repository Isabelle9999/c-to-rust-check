import CSemantics.Types

private def renderIntType : IntType → String
  | ⟨_, .bool_⟩         => "_Bool"
  | ⟨true,  .plainChar_⟩ => "char"
  | ⟨false, .plainChar_⟩ => "char"
  | ⟨true,  .char_⟩     => "signed char"
  | ⟨false, .char_⟩     => "unsigned char"
  | ⟨true,  .short_⟩    => "short"
  | ⟨false, .short_⟩    => "unsigned short"
  | ⟨true,  .int_⟩      => "int"
  | ⟨false, .int_⟩      => "unsigned int"
  | ⟨true,  .long_⟩     => "long"
  | ⟨false, .long_⟩     => "unsigned long"
  | ⟨true,  .longLong_⟩ => "long long"
  | ⟨false, .longLong_⟩ => "unsigned long long"

-- a declaration of d at type ty (C11 6.7.6): an array's length follows the
-- declarator and a pointer's star precedes it, in parentheses when the
-- pointer points to an array; renderType is the abstract form, d empty; a
-- struct or union goes by the typedef name render gives its tag, so the
-- type alone need not say which of the two it is; the headers' FILE, div_t,
-- ldiv_t and lldiv_t as the real headers'
private def libTag : String → Option String
  | "__file"  => some "FILE"
  | "__div"   => some "div_t"
  | "__ldiv"  => some "ldiv_t"
  | "__lldiv" => some "lldiv_t"
  | _         => none

private def renderDecl : CType → String → String
  | .scalar it c, d => (if c then "const " else "") ++ renderIntType it ++ (if d.isEmpty then "" else " " ++ d)
  | .enum n c, d    => (if c then "const " else "") ++ "enum " ++ n ++ (if d.isEmpty then "" else " " ++ d)
  | .struct n _ _ c, d => (if c then "const " else "") ++ (libTag n).getD ("__s_" ++ n) ++
      (if d.isEmpty then "" else " " ++ d)
  | .void c, d      => (if c then "const " else "") ++ "void" ++ (if d.isEmpty then "" else " " ++ d)
  | .float b c, d   => (if c then "const " else "") ++ (if b then "double" else "float") ++
      (if d.isEmpty then "" else " " ++ d)
  | .array e len, d => renderDecl e (d ++ "[" ++ toString len ++ "]")
  -- a function type's parameters follow the declarator (6.7.6.3); none is
  -- (void), a prototype (p10), as () declares none (p14)
  | .fn ret ps, d   =>
      renderDecl ret (d ++ "(" ++ (if ps.isEmpty then "void" else
        String.intercalate ", " (ps.attach.map (fun ⟨p, _⟩ => renderDecl p ""))) ++ ")")
  | .ptr p c, d     =>
      let d := "*" ++ (if c then " const" ++ (if d.isEmpty then "" else " " ++ d) else d)
      renderDecl p (match p with | .array _ _ | .fn _ _ => "(" ++ d ++ ")" | _ => d)

private def renderType (ty : CType) : String := renderDecl ty ""

private def commas (xs : List String) : String :=
  xs.foldl (fun acc s => if acc.isEmpty then s else acc ++ ", " ++ s) ""

-- a function's declarator, void for no parameters (C11 6.7.6.3p10)
private def renderSig (f : CFunc) : String :=
  renderDecl f.ret (f.name ++ "(" ++
    (if f.params.isEmpty then "void" else commas (f.params.map (fun p => renderDecl p.ty p.name))) ++ ")")

-- an item zeroing the whole object, as a union given another member is:
-- settle has dropped the items before it, and C zeroes what a list leaves
-- (6.7.9p21), so it renders as nothing
private def rootZero : List (Sum Nat String) × Nat × Option (Nat × Nat) × CType × CExpr → Bool
  | ([], _, _, _, .agg _ []) => true
  | _ => false

-- an initializer item's designators, [i] or .f each, then " = "
private def renderDesig (ds : List (Sum Nat String)) : String :=
  if ds.isEmpty then "" else
  String.join (ds.map fun d => match d with | .inl i => s!"[{i}]" | .inr f => "." ++ f) ++ " = "

-- bytes as a C string literal: printable characters as they are, but for
-- the quote, the backslash and the question mark (no trigraph forms); the
-- rest in three octal digits, so no escape runs into what follows
private def cString (bs : List Nat) : String :=
  "\"" ++ String.join (bs.map fun b =>
    if b == 34 || b == 92 || b == 63 then "\\" ++ String.singleton (Char.ofNat b)
    else if 32 ≤ b && b < 127 then String.singleton (Char.ofNat b)
    else "\\" ++ String.ofList ((Nat.toDigits 8 (b + 512)).drop 1)) ++ "\""

section
-- the string literals' objects and their bytes (CProgram.lits)
variable (lits : Std.HashMap String (List Nat))

private def renderExpr : CExpr → String
  -- radix and suffix kept, so the literal keeps its type (6.4.4.1p5)
  | .intlit i .hex s => "0x" ++ String.ofList (Nat.toDigits 16 i.toNat) ++ s
  | .intlit i .oct s => "0" ++ String.ofList (Nat.toDigits 8 i.toNat) ++ s
  | .intlit i _ s    => toString i ++ s
  -- a hexadecimal constant of the same bits (6.4.4.2), 0x1.8p+0, f for a
  -- float; a subnormal 0x0. at the least exponent; never negative; an
  -- infinity or NaN the builtin math.h's macro is
  | .fltlit true 0x7ff0000000000000 => "__builtin_huge_val()"
  | .fltlit false 0x7f800000 => "__builtin_inff()"
  | .fltlit false 0x7fc00000 => "__builtin_nanf(\"\")"
  | .fltlit d b      =>
      let (m, bias) : Nat × Int := if d then (52, 1023) else (23, 127)
      let e : Nat := b / 2 ^ m
      let f := b % 2 ^ m * 2 ^ ((4 - m % 4) % 4)
      let ds := (((Nat.toDigits 16 (f + 16 ^ ((m + 3) / 4))).drop 1).reverse.dropWhile (· == '0')).reverse
      let x : Int := if e == 0 then 1 - bias else e - bias
      "0x" ++ (if e == 0 then "0" else "1") ++ (if ds.isEmpty then "" else "." ++ String.ofList ds) ++
        "p" ++ (if x ≥ 0 then "+" else "") ++ toString x ++ (if d then "" else "f")
  -- a string literal's object as the literal
  | .var n           => match lits.get? n with
    | some bs => cString bs
    -- a function's object (fnObj) as the function, so &f stays &f
    | none    => if n.startsWith "__fn_" then (n.drop 5).toString else n
  | .binop op l r    => "(" ++ renderExpr l ++ " " ++ op ++ " " ++ renderExpr r ++ ")"
  | .unop op e       =>
      if fltClass op then op ++ "(" ++ renderExpr e ++ ")" else "(" ++ op ++ renderExpr e ++ ")"
  | .incdec op pos t =>
      if pos == "pre" then "(" ++ op ++ renderExpr t ++ ")"
      else                  "(" ++ renderExpr t ++ op ++ ")"
  | .ternary c t f   =>
      "(" ++ renderExpr c ++ " ? " ++ renderExpr t ++ " : " ++ renderExpr f ++ ")"
  | .comma a b       => "(" ++ renderExpr a ++ ", " ++ renderExpr b ++ ")"
  | .index b i       => "(" ++ renderExpr b ++ "[" ++ renderExpr i ++ "])"
  | .call n args     =>
      let argStrs := args.attach.map fun ⟨e, _⟩ => renderExpr e
      n ++ "(" ++ commas argStrs ++ ")"
  | .callPtr fe args =>
      "(" ++ renderExpr fe ++ ")(" ++ commas (args.attach.map fun ⟨e, _⟩ => renderExpr e) ++ ")"
  | .callNp n args   => n ++ "(" ++ commas (args.attach.map fun ⟨e, _⟩ => renderExpr e) ++ ")"
  | .assign op l r   => "(" ++ renderExpr l ++ " " ++ op ++ " " ++ renderExpr r ++ ")"
  | .cast ty e       => "((" ++ renderType ty ++ ")(" ++ renderExpr e ++ "))"
  | .enumConst n     => n
  | .addrOf e        => "(&" ++ renderExpr e ++ ")"
  | .deref e         => "(*" ++ renderExpr e ++ ")"
  | .sizeofExpr e    => "(sizeof " ++ renderExpr e ++ ")"
  | .member e f a    => "(" ++ renderExpr e ++ (if a then "->" else ".") ++ f ++ ")"
  -- a flexible array member decays to its first element's address
  | .field p f _ (.array _ 0) => "(" ++ renderExpr p ++ "->" ++ f ++ ")"
  | .field p f _ _   => "(&" ++ renderExpr p ++ "->" ++ f ++ ")"
  | .bitfield p f _ _ _ _ => "(" ++ renderExpr p ++ "->" ++ f ++ ")"
  -- the check changes nothing on an input that is defined
  | .unseq _ _       => "((void)0)"
  | .quiet e         => "(" ++ renderExpr e ++ ")"
  | .initList items  => "{" ++ commas (items.attach.map fun ⟨(ds, e), _⟩ =>
      renderDesig ds ++ renderExpr e) ++ "}"
  | .compound ty items => "((" ++ renderType ty ++ "){" ++ commas (items.attach.map fun ⟨(ds, e), _⟩ =>
      renderDesig ds ++ renderExpr e) ++ "})"
  -- zero, all of it, with no item left (6.7.9p21)
  | .agg _ items     =>
      let its := items.attach.filter fun ⟨it, _⟩ => !rootZero it
      if its.isEmpty then "{0}" else
      "{" ++ commas (its.map fun ⟨(ds, _, _, _, e), _⟩ => renderDesig ds ++ renderExpr e) ++ "}"
termination_by e => sizeOf e
decreasing_by
  all_goals first
    | (have h := List.sizeOf_lt_of_mem ‹_ ∈ (_ : List CExpr)›; simp at h ⊢; omega)
    | (have h := List.sizeOf_lt_of_mem ‹_ ∈ _›; simp only [Prod.mk.sizeOf_spec] at *; simp_wf; omega)
    | simp_wf; omega
    | simp_wf

-- Render for-init or for-step without trailing semicolon.
-- unsupported for-header statements must fail compilation rather than vanish
private def renderForPart : CStmt → String
  | .decl n ty (.some e) | .obj n ty (.some e) => renderDecl ty n ++ " = " ++ renderExpr lits e
  | .decl n ty .none | .obj n ty .none => renderDecl ty n
  | .assign op l r       => renderExpr lits l ++ " " ++ op ++ " " ++ renderExpr lits r
  | .exprstmt e          => renderExpr lits e
  | .ite _ _ _           => "#error unsupported for-header statement"
  | .whl _ _             => "#error unsupported for-header statement"
  | .dowhile _ _         => "#error unsupported for-header statement"
  | .for_ _ _ _ _        => "#error unsupported for-header statement"
  | .switch _ _          => "#error unsupported for-header statement"
  | .brk                 => "#error unsupported for-header statement"
  | .label _             => "#error unsupported for-header statement"
  | .goto _ _            => "#error unsupported for-header statement"
  | .contin              => "#error unsupported for-header statement"
  | .badCall _ _ _       => "#error unsupported for-header statement"
  | .ret _              => "#error unsupported for-header statement"
  | .block _             => "#error unsupported for-header statement"
  | .codeLoc _ s         => renderForPart s

-- the program's functions, for a badCall's result type
variable (fns : List CFunc)

-- a badCall through a pointer to f's type without a prototype, as the
-- source calls it (C11 6.5.2.2p6)
private def badCallC (f : String) (as : List CExpr) : String :=
  let r := ((fns.find? (·.name == f)).map (·.ret)).getD (.scalar ⟨true, .int_⟩ false)
  "((" ++ renderDecl r "(*)()" ++ ")(void (*)(void))" ++ f ++ ")(" ++ commas (as.map (renderExpr lits)) ++ ")"

mutual

private def renderStmt : String → CStmt → String
  | ind, .decl n ty (.some e) | ind, .obj n ty (.some e) =>
      ind ++ renderDecl ty n ++ " = " ++ renderExpr lits e ++ ";\n"
  | ind, .decl n ty .none | ind, .obj n ty .none =>
      ind ++ renderDecl ty n ++ ";\n"
  | ind, .assign op l r =>
      ind ++ renderExpr lits l ++ " " ++ op ++ " " ++ renderExpr lits r ++ ";\n"
  | ind, .ite c thn .none =>
      let ind1 := ind ++ "    "
      ind ++ "if (" ++ renderExpr lits c ++ ") {\n" ++
      renderStmts ind1 thn ++
      ind ++ "}\n"
  | ind, .ite c thn (.some els) =>
      let ind1 := ind ++ "    "
      ind ++ "if (" ++ renderExpr lits c ++ ") {\n" ++
      renderStmts ind1 thn ++
      ind ++ "} else {\n" ++
      renderStmts ind1 els ++
      ind ++ "}\n"
  | ind, .whl c body =>
      let ind1 := ind ++ "    "
      ind ++ "while (" ++ renderExpr lits c ++ ") {\n" ++
      renderStmts ind1 body ++
      ind ++ "}\n"
  | ind, .dowhile c body =>
      let ind1 := ind ++ "    "
      ind ++ "do {\n" ++
      renderStmts ind1 body ++
      ind ++ "} while (" ++ renderExpr lits c ++ ");\n"
  | ind, .for_ ini cond step body =>
      let ind1    := ind ++ "    "
      let iniStr  : String := match ini  with | .none => "" | .some s => renderForPart lits s
      let condStr : String := match cond with | .none => "" | .some e => renderExpr lits e
      let stepStr : String := match step with | .none => "" | .some s => renderForPart lits s
      ind ++ "for (" ++ iniStr ++ "; " ++ condStr ++ "; " ++ stepStr ++ ") {\n" ++
      renderStmts ind1 body ++
      ind ++ "}\n"
  | ind, .switch scrut cases =>
      let ind1 := ind ++ "    "
      ind ++ "switch (" ++ renderExpr lits scrut ++ ") {\n" ++
      renderCases ind1 cases ++
      ind ++ "}\n"
  | ind, .brk           => ind ++ "break;\n"
  -- a null statement after, so it labels a statement
  | ind, .label n       => ind ++ n ++ ": ;\n"
  | ind, .goto l _      => ind ++ "goto " ++ l ++ ";\n"
  | ind, .contin        => ind ++ "continue;\n"
  | ind, .badCall f _ as => ind ++ badCallC lits fns f as ++ ";\n"
  | ind, .ret (.some e) => ind ++ "return " ++ renderExpr lits e ++ ";\n"
  | ind, .ret .none     => ind ++ "return;\n"
  -- a check changes nothing, so the C has none
  | _, .exprstmt (.unseq _ _) => ""
  -- an expression statement is a void expression (6.8.3p2)
  | ind, .exprstmt (.call f as) => ind ++ renderExpr lits (.call f as) ++ ";\n"
  | ind, .exprstmt (.callPtr fe as) => ind ++ renderExpr lits (.callPtr fe as) ++ ";\n"
  | ind, .exprstmt e    => ind ++ "(void)" ++ renderExpr lits e ++ ";\n"
  | ind, .block body    => ind ++ "{\n" ++ renderStmts (ind ++ "    ") body ++ ind ++ "}\n"
  | ind, .codeLoc _ s   => renderStmt ind s
termination_by _ s => sizeOf s

private def renderStmts : String → List CStmt → String
  | _,   []      => ""
  -- a badCall's result kept in the temporary declared after it, so the C
  -- reads the call's value
  | ind, s :: d :: ss => match unLoc s, unLoc d with
    | .badCall f _ as, .decl t ty .none =>
        ind ++ renderDecl ty t ++ " = " ++ badCallC lits fns f as ++ ";\n" ++ renderStmts ind ss
    | _, _ => renderStmt ind s ++ renderStmts ind (d :: ss)
  | ind, s :: ss => renderStmt ind s ++ renderStmts ind ss
termination_by _ ss => sizeOf ss

-- a /* fall through */ comment on its own line right before each case's
-- labels: gcc's -Wimplicit-fallthrough (part of -Wall -Wextra -Werror in
-- the oracle builds) rejects C that falls into a label unless that comment
-- comes right before it; before the first label or right after a break it
-- is harmless (checked with gcc and clang)
private def renderCase : String → CCase → String
  | ind, .mk (.explicit vals) body =>
      let ind1   := ind ++ "    "
      let labels := vals.foldl (fun acc v => acc ++ ind ++ "case " ++ renderExpr lits v ++ ":\n") ""
      ind ++ "/* fall through */\n" ++ labels ++ renderStmts ind1 body
  | ind, .mk .dflt body =>
      let ind1 := ind ++ "    "
      ind ++ "/* fall through */\n" ++ "default:\n" ++ renderStmts ind1 body
termination_by _ c => sizeOf c

private def renderCases : String → List CCase → String
  | _,   []      => ""
  | ind, c :: cs => renderCase ind c ++ renderCases ind cs
termination_by _ cs => sizeOf cs

end

private def renderFuncDef (f : CFunc) : String :=
  renderSig f ++ " {\n" ++
  renderStmts lits fns "    " f.body ++ "}\n"

end

private def renderEnumDef (e : CEnumDef) : String :=
  let n    := e.members.length
  let rows := e.members.mapIdx (fun i (nm, v) =>
    "  " ++ nm ++ " = " ++ toString v ++ (if i + 1 < n then "," else "") ++ "\n")
  "enum " ++ e.name ++ " {\n" ++ String.join rows ++ "};\n"

-- each tag's typedef first, so a member may point to a struct defined later;
-- then the definitions in order, a packed one between its pragmas; a
-- flexible array member as T a[]; a header's own left to the real header
private def renderStructDefs (ds : List CStructDef) : String :=
  -- a library unit's own tags are __lib_ (7.1.3p1), left out with it
  let ds := ds.filter (fun d => (libTag d.name).isNone && !d.name.startsWith "__lib_")
  let kw (d : CStructDef) := if d.isUnion then "union " else "struct "
  let def_ (d : CStructDef) := kw d ++ d.name ++ " {\n" ++
    String.join (d.fields.zipIdx.map (fun ((n, t), i) => "  " ++
      (match t with | .array e 0 => renderDecl e (n ++ "[]") | _ => renderDecl t n) ++
      ((d.widths.lookup i).map (s!" : {·}")).getD "" ++ ";\n")) ++ "};\n"
  String.join (ds.map (fun d => "typedef " ++ kw d ++ d.name ++ " __s_" ++ d.name ++ ";\n")) ++
  String.join (ds.map (fun d => match d.pack with
    | some p => s!"#pragma pack(push, {p})\n" ++ def_ d ++ "#pragma pack(pop)\n"
    | none => def_ d))

-- lv set to v, a value of type ty, by a copy: C assigns no array and no
-- const object; a struct's value that is no list is an object's (the
-- elaborator's core keeps them in objects)
private def copyTo (lv : CExpr) (ty : CType) (v : CExpr) : CStmt :=
  let src : CExpr := match v, ty with
    | .agg _ items, _ =>
      let its := (items.filter (!rootZero ·)).map fun (ds, _, _, _, e) => (ds, e)
      .compound ty (if its.isEmpty then [([], .intlit 0 .dec "")] else its)
    | e, .struct _ _ _ _ => e
    | e, _ => .compound ty [([], e)]
  .exprstmt (.call "__builtin_memcpy" [.addrOf lv, .addrOf src, .sizeofExpr lv])

mutual
-- the objects of an if's arms and of a loop's own list (Ast.lean's
-- stmtObjs) are their block's, but C ends one declared in an arm with the
-- arm, and one in a loop with the pass: each is declared before the if or
-- loop and set by a copy where it was made
private partial def hoistArms (ss : List CStmt) : List CStmt := ss.flatMap hoistS

private partial def hoistS : CStmt → List CStmt
  | .ite c t e =>
      (stmtObjs (.ite c t e)).map (fun (n, ty) => .obj n (unconst ty) .none) ++
        [.ite c (armSet t) (e.map armSet)]
  | .whl c b =>
      (blockObjs b).map (fun (n, ty) => .obj n (unconst ty) .none) ++ [.whl c (armSet b)]
  | .codeLoc l s => match (hoistS s).reverse with
    | x :: xs => xs.reverse ++ [.codeLoc l x]
    | [] => []
  | .dowhile c b => [.dowhile c (hoistArms b)]
  | .for_ i c st b => [.for_ i c st (hoistArms b)]
  | .switch e cs => [.switch e (cs.map fun (.mk l b) => .mk l (hoistArms b))]
  | .block b => [.block (hoistArms b)]
  | s => [s]

-- an arm's or loop's statements, its objects set by a copy, an inner if's
-- too; a loop with objects of its own comes in a block (the elaborator's
-- wrapObjs), which stmtObjs stops at, so hoistS declares them inside it
private partial def armSet (ss : List CStmt) : List CStmt := ss.flatMap fun s => match s with
  | .obj n ty (.some v) => [copyTo (.var n) ty v]
  | .obj _ _ .none => []
  | .codeLoc l (.obj n ty (.some v)) => [.codeLoc l (copyTo (.var n) ty v)]
  | .codeLoc _ (.obj _ _ .none) => []
  | .ite c t e => [.ite c (armSet t) (e.map armSet)]
  | .codeLoc l (.ite c t e) => [.codeLoc l (.ite c (armSet t) (e.map armSet))]
  | s => hoistS s
end

-- the real header declaring a library name: a function, a stream or errno;
-- exit and abort are stdlib.h's (7.22.4.4, 7.22.4.1), as strtod, strtof and atof are, and 7.12's
-- functions math.h's, though ioFn? names them; the library's checks none; the
-- copying functions string.h's, though heapFn? names them
private def libHeader (n : String) : Option String :=
  if n == "__lib_nonnull" || n == "__lib_ctype" || n == "__lib_int" then none
  else if ["isalnum", "isalpha", "isblank", "iscntrl", "isdigit", "isgraph", "islower", "isprint",
      "ispunct", "isspace", "isupper", "isxdigit", "tolower", "toupper"].contains n then some "ctype.h"
  else if n == "setlocale" then some "locale.h"
  else if ["memchr", "memcmp", "memcpy", "memmove", "memset", "strcat", "strchr", "strcmp",
      "strcpy", "strcspn", "strlen", "strncat", "strncmp", "strncpy", "strrchr", "strspn",
      "strstr"].contains n then some "string.h"
  else if n == "exit" || n == "abort" || (heapFn? n).isSome ||
      ["abs", "labs", "llabs", "div", "ldiv", "lldiv", "atoi", "atol", "atoll", "strtol", "strtoll",
        "strtoul", "strtoull", "strtod", "strtof", "atof"].contains n then some "stdlib.h"
  else if ["fabs", "fma", "sqrt", "floor", "ceil", "trunc", "round", "fmod", "pow", "expf",
      "fabsf", "fmaf", "sqrtf", "floorf", "ceilf", "truncf", "roundf", "fmodf"].contains n then some "math.h"
  else if (ioFn? n).isSome || ["stdin", "stdout", "stderr"].contains n then some "stdio.h"
  else if n == "errno" then some "errno.h"
  else none

-- Render a CProgram to compilable C.
-- The real standard headers for the library names it uses come first,
-- stdlib.h for an allocation function, exit or strtod, so
-- it compiles against the C library the native builds link; then enum
-- definitions, then structs and unions, then each object with static
-- storage declared and each function's prototype, all at file scope; then
-- static assertions, then functions in their original order, then the
-- objects defined, so an initializer may take any object's address or a
-- function's, and a call may come before its callee's definition. The
-- library's own functions and objects are the real library's.
def render (prog : CProgram) : String :=
  -- a string literal's object has no declaration of its own, nor a stream
  let lits := prog.lits
  let statics := prog.statics.filter (fun s => s.lit.isNone && s.stream.isNone && !s.lib)
  let fns := prog.functions.filter (!·.lib)
  let hs := (prog.libs ++ ((prog.functions.filter (·.lib)).map (·.name)) ++
    ((prog.statics.filter (fun s => s.lib || s.stream.isSome)).map (·.name))).filterMap libHeader
  let libPart := String.join ((["stdio.h", "stdlib.h", "string.h", "errno.h", "ctype.h", "locale.h", "math.h"].filter hs.contains).map
    (s!"#include <{·}>\n"))
  let enumPart := String.join (prog.enums.map renderEnumDef) ++ renderStructDefs prog.structs ++
    String.join (statics.map (fun s => "extern " ++ renderDecl s.ty s.name ++ ";\n")) ++
    String.join (fns.map (renderSig · ++ ";\n"))
  let defPart := String.join (statics.map (fun s =>
      renderDecl s.ty s.name ++ (s.init.map (" = " ++ renderExpr lits ·)).getD "" ++ ";\n"))
  let assertPart := String.join (prog.asserts.map (fun (e, _) =>
    "_Static_assert(" ++ renderExpr lits e ++ ", \"\");\n"))
  let funcPart := String.join (fns.map fun f => renderFuncDef lits prog.functions { f with body := hoistArms f.body })
  -- the copies' callee declared, as the front end reads a call
  let copyPart := if (funcPart.splitOn "__builtin_memcpy(").length > 1 then
    "void *__builtin_memcpy(void *, const void *, unsigned long);\n" else ""
  libPart ++ copyPart ++ enumPart ++ assertPart ++ funcPart ++ defPart
