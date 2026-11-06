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
-- type alone need not say which of the two it is
private def renderDecl : CType → String → String
  | .scalar it c, d => (if c then "const " else "") ++ renderIntType it ++ (if d.isEmpty then "" else " " ++ d)
  | .enum n c, d    => (if c then "const " else "") ++ "enum " ++ n ++ (if d.isEmpty then "" else " " ++ d)
  | .struct n _ _ c, d => (if c then "const " else "") ++ "__s_" ++ n ++ (if d.isEmpty then "" else " " ++ d)
  | .array e len, d => renderDecl e (d ++ "[" ++ toString len ++ "]")
  | .ptr p c, d     =>
      let d := "*" ++ (if c then " const" ++ (if d.isEmpty then "" else " " ++ d) else d)
      renderDecl p (match p with | .array _ _ => "(" ++ d ++ ")" | _ => d)

private def renderType (ty : CType) : String := renderDecl ty ""

private def commas (xs : List String) : String :=
  xs.foldl (fun acc s => if acc.isEmpty then s else acc ++ ", " ++ s) ""

-- an initializer item's designators, [i] or .f each, then " = "
private def renderDesig (ds : List (Sum Nat String)) : String :=
  if ds.isEmpty then "" else
  String.join (ds.map fun d => match d with | .inl i => s!"[{i}]" | .inr f => "." ++ f) ++ " = "

private def renderExpr : CExpr → String
  -- radix and suffix kept, so the literal keeps its type (6.4.4.1p5)
  | .intlit i .hex s => "0x" ++ String.ofList (Nat.toDigits 16 i.toNat) ++ s
  | .intlit i .oct s => "0" ++ String.ofList (Nat.toDigits 8 i.toNat) ++ s
  | .intlit i _ s    => toString i ++ s
  | .var n           => n
  | .binop op l r    => "(" ++ renderExpr l ++ " " ++ op ++ " " ++ renderExpr r ++ ")"
  | .unop op e       => "(" ++ op ++ renderExpr e ++ ")"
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
  | .assign op l r   => "(" ++ renderExpr l ++ " " ++ op ++ " " ++ renderExpr r ++ ")"
  | .cast ty e       => "((" ++ renderType ty ++ ")(" ++ renderExpr e ++ "))"
  | .enumConst n     => n
  | .addrOf e        => "(&" ++ renderExpr e ++ ")"
  | .deref e         => "(*" ++ renderExpr e ++ ")"
  | .sizeofExpr e    => "(sizeof " ++ renderExpr e ++ ")"
  | .member e f a    => "(" ++ renderExpr e ++ (if a then "->" else ".") ++ f ++ ")"
  | .field p f _ _   => "(&" ++ renderExpr p ++ "->" ++ f ++ ")"
  -- the check changes nothing on an input that is defined
  | .unseq _ _       => "((void)0)"
  | .quiet e         => "(" ++ renderExpr e ++ ")"
  | .initList items  => "{" ++ commas (items.attach.map fun ⟨(ds, e), _⟩ =>
      renderDesig ds ++ renderExpr e) ++ "}"
  -- zero, all of it (6.7.9p21)
  | .agg _ []        => "{0}"
  -- a zeroing item for the whole object voids the items before it, which
  -- are left out
  | .agg _ items     =>
      let root (it : List (Sum Nat String) × Nat × CType × CExpr) : Bool := match it with
        | ([], _, _, .agg _ []) => true
        | _ => false
      let k := items.zipIdx.foldl (fun k (it, i) => if root it then i + 1 else k) 0
      "{" ++ commas ((items.attach.zipIdx.filter (·.2 ≥ k)).map fun (⟨(ds, _, _, e), _⟩, _) =>
        renderDesig ds ++ renderExpr e) ++ "}"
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
  | .decl n ty (.some e) | .obj n ty (.some e) => renderDecl ty n ++ " = " ++ renderExpr e
  | .decl n ty .none | .obj n ty .none => renderDecl ty n
  | .assign op l r       => renderExpr l ++ " " ++ op ++ " " ++ renderExpr r
  | .exprstmt e          => renderExpr e
  | .ite _ _ _           => "#error unsupported for-header statement"
  | .whl _ _             => "#error unsupported for-header statement"
  | .dowhile _ _         => "#error unsupported for-header statement"
  | .for_ _ _ _ _        => "#error unsupported for-header statement"
  | .switch _ _          => "#error unsupported for-header statement"
  | .brk                 => "#error unsupported for-header statement"
  | .ret _               => "#error unsupported for-header statement"
  | .block _             => "#error unsupported for-header statement"
  | .codeLoc _ s         => renderForPart s

mutual

private def renderStmt : String → CStmt → String
  | ind, .decl n ty (.some e) | ind, .obj n ty (.some e) =>
      ind ++ renderDecl ty n ++ " = " ++ renderExpr e ++ ";\n"
  | ind, .decl n ty .none | ind, .obj n ty .none =>
      ind ++ renderDecl ty n ++ ";\n"
  | ind, .assign op l r =>
      ind ++ renderExpr l ++ " " ++ op ++ " " ++ renderExpr r ++ ";\n"
  | ind, .ite c thn .none =>
      let ind1 := ind ++ "    "
      ind ++ "if (" ++ renderExpr c ++ ") {\n" ++
      renderStmts ind1 thn ++
      ind ++ "}\n"
  | ind, .ite c thn (.some els) =>
      let ind1 := ind ++ "    "
      ind ++ "if (" ++ renderExpr c ++ ") {\n" ++
      renderStmts ind1 thn ++
      ind ++ "} else {\n" ++
      renderStmts ind1 els ++
      ind ++ "}\n"
  | ind, .whl c body =>
      let ind1 := ind ++ "    "
      ind ++ "while (" ++ renderExpr c ++ ") {\n" ++
      renderStmts ind1 body ++
      ind ++ "}\n"
  | ind, .dowhile c body =>
      let ind1 := ind ++ "    "
      ind ++ "do {\n" ++
      renderStmts ind1 body ++
      ind ++ "} while (" ++ renderExpr c ++ ");\n"
  | ind, .for_ ini cond step body =>
      let ind1    := ind ++ "    "
      let iniStr  : String := match ini  with | .none => "" | .some s => renderForPart s
      let condStr : String := match cond with | .none => "" | .some e => renderExpr e
      let stepStr : String := match step with | .none => "" | .some s => renderForPart s
      ind ++ "for (" ++ iniStr ++ "; " ++ condStr ++ "; " ++ stepStr ++ ") {\n" ++
      renderStmts ind1 body ++
      ind ++ "}\n"
  | ind, .switch scrut cases =>
      let ind1 := ind ++ "    "
      ind ++ "switch (" ++ renderExpr scrut ++ ") {\n" ++
      renderCases ind1 cases ++
      ind ++ "}\n"
  | ind, .brk           => ind ++ "break;\n"
  | ind, .ret (.some e) => ind ++ "return " ++ renderExpr e ++ ";\n"
  | ind, .ret .none     => ind ++ "return;\n"
  -- a check changes nothing, so the C has none
  | _, .exprstmt (.unseq _ _) => ""
  | ind, .exprstmt e    => ind ++ renderExpr e ++ ";\n"
  | ind, .block body    => ind ++ "{\n" ++ renderStmts (ind ++ "    ") body ++ ind ++ "}\n"
  | ind, .codeLoc _ s   => renderStmt ind s
termination_by _ s => sizeOf s

private def renderStmts : String → List CStmt → String
  | _,   []      => ""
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
      let labels := vals.foldl (fun acc v => acc ++ ind ++ "case " ++ renderExpr v ++ ":\n") ""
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
  renderDecl f.ret (f.name ++ "(" ++ commas (f.params.map (fun p => renderDecl p.ty p.name)) ++ ")") ++ " {\n" ++
  renderStmts "    " f.body ++ "}\n"

private def renderEnumDef (e : CEnumDef) : String :=
  let n    := e.members.length
  let rows := e.members.mapIdx (fun i (nm, v) =>
    "  " ++ nm ++ " = " ++ toString v ++ (if i + 1 < n then "," else "") ++ "\n")
  "enum " ++ e.name ++ " {\n" ++ String.join rows ++ "};\n"

-- each tag's typedef first, so a member may point to a struct defined later;
-- then the definitions in order
private def renderStructDefs (ds : List CStructDef) : String :=
  let kw (d : CStructDef) := if d.isUnion then "union " else "struct "
  String.join (ds.map (fun d => "typedef " ++ kw d ++ d.name ++ " __s_" ++ d.name ++ ";\n")) ++
  String.join (ds.map (fun d => kw d ++ d.name ++ " {\n" ++
    String.join (d.fields.map (fun (n, t) => "  " ++ renderDecl t n ++ ";\n")) ++ "};\n"))

-- Render a CProgram to compilable C.
-- Enum definitions are emitted first, then structs and unions, then objects
-- with static storage, all at file scope, each declared before any is
-- defined, so an initializer may take any one's address; then static
-- assertions, then functions in their original order.
-- bytes as a C string literal: printable characters as they are, but for
-- the quote, the backslash and the question mark (no trigraph forms); the
-- rest in three octal digits, so no escape runs into what follows
private def cString (bs : List Nat) : String :=
  "\"" ++ String.join (bs.map fun b =>
    if b == 34 || b == 92 || b == 63 then "\\" ++ String.singleton (Char.ofNat b)
    else if 32 ≤ b && b < 127 then String.singleton (Char.ofNat b)
    else "\\" ++ String.ofList ((Nat.toDigits 8 (b + 512)).drop 1)) ++ "\""

def render (prog : CProgram) : String :=
  -- a string literal's object renders as the literal: its name read as its
  -- text, and no declaration of its own
  let lits := prog.lits
  let sub (e : CExpr) : Id CExpr := match e with
    | .var n => match lits.get? n with
      | some bs => .var (cString bs)
      | none => e
    | _ => e
  let p : CProgram := { prog with
    functions := prog.functions.map fun (f : CFunc) => { f with body := f.body.map (mapS sub) }
    statics := prog.statics.filter (·.lit.isNone) |>.map fun (s : CStatic) => { s with init := s.init.map (mapE sub) } }
  let enumPart := String.join (p.enums.map renderEnumDef) ++ renderStructDefs p.structs ++
    String.join (p.statics.map (fun s => "extern " ++ renderDecl s.ty s.name ++ ";\n")) ++
    String.join (p.statics.map (fun s =>
      renderDecl s.ty s.name ++ (s.init.map (" = " ++ renderExpr ·)).getD "" ++ ";\n"))
  let assertPart := String.join (p.asserts.map (fun (e, _) =>
    "_Static_assert(" ++ renderExpr e ++ ", \"\");\n"))
  let funcPart := String.join (p.functions.map renderFuncDef)
  enumPart ++ assertPart ++ funcPart
