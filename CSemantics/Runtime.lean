import Std.Data.HashMap
import CSemantics.Ast

-- one value per scalar CType; no array or pointer value at rung 1
inductive Value where
  | int32  (v : Int32)   -- int
  | int64  (v : Int64)   -- long
  | uint32 (v : UInt32)  -- unsigned
  | int8   (v : Int8)    -- char (signed; documented deviation from iso c)
  deriving Repr, BEq

-- rung-1 state: name-owned arrays, no addresses, no aliasing
structure Env where
  scalars : Std.HashMap String Value
  arrays  : Std.HashMap String (Array Value)
  deriving Repr, BEq

-- structured trap reasons; never strings
inductive Trap where
  | divByZero | modByZero | shiftOverflow
  | indexOOB  (name : String) (idx : Int) (len : Nat)
  | unboundVar (name : String)
  deriving Repr, BEq

-- statement continuation: remaining statements to execute
-- the stepping layer may later revise this to a richer continuation shape
abbrev StmtCont := List CStmt

-- suspended caller frame
structure Frame where
  cont : StmtCont      -- caller's remaining statements
  env  : Env           -- caller's saved environment
  dest : Option String -- variable to receive the returned value
  deriving Repr, BEq

-- machine configuration
structure Config where
  stmt  : StmtCont
  env   : Env
  calls : List Frame
  deriving Repr, BEq

-- construction sanity: empty call stack, one scalar binding, one statement
private def exConfig : Config := {
  stmt  := [.ret (.some (.var "x"))]
  env   := { scalars := Std.HashMap.ofList [("x", .int32 42)], arrays := ∅ }
  calls := []
}

#guard exConfig.calls.isEmpty &&
       exConfig.env.scalars.get? "x" == .some (.int32 42)
