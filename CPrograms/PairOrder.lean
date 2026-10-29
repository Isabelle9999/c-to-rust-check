import CSemantics

/-! `bench/corpus/pair_order`, after the pipeline: the core program the
refinement proof runs. A test checks that `fullPipeline` gives exactly this
program and that `initConfig` gives `start`. -/

namespace PairOrder

def ast : CProgram :=
  { file := "prog.c",
    functions := [{ name := "order",
                    ret := CType.scalar { signed := true, rank := Rank.int_ } false,
                    params := [{ name := "p", ty := CType.ptr (CType.struct "pair" 8 4 false) false }],
                    body := [CStmt.codeLoc
                               { file := none, line := 12, col := some 5 }
                               (CStmt.ite
                                 (CExpr.binop
                                   ">"
                                   (CExpr.deref
                                     (CExpr.field
                                       (CExpr.var "p")
                                       "lo"
                                       0
                                       (CType.scalar { signed := true, rank := Rank.int_ } false)))
                                   (CExpr.deref
                                     (CExpr.field
                                       (CExpr.var "p")
                                       "hi"
                                       4
                                       (CType.scalar { signed := true, rank := Rank.int_ } false))))
                                 [CStmt.codeLoc
                                    { file := none, line := 13, col := some 13 }
                                    (CStmt.decl
                                      "t"
                                      (CType.scalar { signed := true, rank := Rank.int_ } false)
                                      (some (CExpr.deref
                                         (CExpr.field
                                           (CExpr.var "p")
                                           "lo"
                                           0
                                           (CType.scalar { signed := true, rank := Rank.int_ } false))))),
                                  CStmt.codeLoc
                                    { file := none, line := 14, col := some 9 }
                                    (CStmt.assign
                                      "="
                                      (CExpr.deref
                                        (CExpr.field
                                          (CExpr.var "p")
                                          "lo"
                                          0
                                          (CType.scalar { signed := true, rank := Rank.int_ } false)))
                                      (CExpr.deref
                                        (CExpr.field
                                          (CExpr.var "p")
                                          "hi"
                                          4
                                          (CType.scalar { signed := true, rank := Rank.int_ } false)))),
                                  CStmt.codeLoc
                                    { file := none, line := 15, col := some 9 }
                                    (CStmt.assign
                                      "="
                                      (CExpr.deref
                                        (CExpr.field
                                          (CExpr.var "p")
                                          "hi"
                                          4
                                          (CType.scalar { signed := true, rank := Rank.int_ } false)))
                                      (CExpr.var "t")),
                                  CStmt.codeLoc
                                    { file := none, line := 16, col := some 9 }
                                    (CStmt.ret (some (CExpr.intlit 1 (LitRadix.dec) "")))]
                                 none),
                             CStmt.codeLoc
                               { file := none, line := 18, col := some 5 }
                               (CStmt.ret (some (CExpr.intlit 0 (LitRadix.dec) "")))],
                    loc := some { file := none, line := 11, col := some 5 } },
                  { name := "pair_order",
                    ret := CType.scalar { signed := true, rank := Rank.int_ } false,
                    params := [{ name := "a", ty := CType.scalar { signed := true, rank := Rank.int_ } false },
                               { name := "b", ty := CType.scalar { signed := true, rank := Rank.int_ } false }],
                    body := [CStmt.block
                               [CStmt.codeLoc
                                  { file := none, line := 22, col := some 17 }
                                  (CStmt.obj "s" (CType.struct "pair" 8 4 false) none),
                                CStmt.codeLoc
                                  { file := none, line := 23, col := some 5 }
                                  (CStmt.assign
                                    "="
                                    (CExpr.deref
                                      (CExpr.field
                                        (CExpr.addrOf (CExpr.var "s"))
                                        "lo"
                                        0
                                        (CType.scalar { signed := true, rank := Rank.int_ } false)))
                                    (CExpr.var "a")),
                                CStmt.codeLoc
                                  { file := none, line := 24, col := some 5 }
                                  (CStmt.assign
                                    "="
                                    (CExpr.deref
                                      (CExpr.field
                                        (CExpr.addrOf (CExpr.var "s"))
                                        "hi"
                                        4
                                        (CType.scalar { signed := true, rank := Rank.int_ } false)))
                                    (CExpr.var "b")),
                                CStmt.codeLoc
                                  { file := none, line := 25, col := some 9 }
                                  (CStmt.decl
                                    "sw"
                                    (CType.scalar { signed := true, rank := Rank.int_ } false)
                                    (some (CExpr.call "order" [CExpr.addrOf (CExpr.var "s")]))),
                                CStmt.codeLoc
                                  { file := none, line := 26, col := some 5 }
                                  (CStmt.ret
                                    (some (CExpr.binop
                                       "+"
                                       (CExpr.binop
                                         "-"
                                         (CExpr.deref
                                           (CExpr.field
                                             (CExpr.addrOf (CExpr.var "s"))
                                             "hi"
                                             4
                                             (CType.scalar { signed := true, rank := Rank.int_ } false)))
                                         (CExpr.deref
                                           (CExpr.field
                                             (CExpr.addrOf (CExpr.var "s"))
                                             "lo"
                                             0
                                             (CType.scalar { signed := true, rank := Rank.int_ } false))))
                                       (CExpr.var "sw"))))]],
                    loc := some { file := none, line := 21, col := some 5 } }],
    enums := [],
    structs := [{ name := "pair",
                  isUnion := false,
                  fields := [("lo", CType.scalar { signed := true, rank := Rank.int_ } false),
                             ("hi", CType.scalar { signed := true, rank := Rank.int_ } false)] }],
    asserts := [] }

def int32 : IntType := { signed := true, rank := Rank.int_ }

def funs : Std.HashMap String CFunc :=
  ast.functions.foldl (fun m f => m.insert f.name f) ∅

def body : List CStmt :=
  ((ast.functions.find? (·.name == "pair_order")).map (·.body)).getD []

-- the configuration a call pair_order(a, b) starts in
def start (a b : Int) : Config :=
  { cont := .seq body .stop,
    env := { scalars := ((∅ : Std.HashMap String (Option Value)).insert "a"
      (some (.int int32 a))).insert "b" (some (.int int32 b)) },
    calls := [], funcs := funs }

end PairOrder
