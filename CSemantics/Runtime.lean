import Std.Data.HashMap
import CSemantics.Ast

-- one value per scalar CType; no array or pointer value at rung 1
inductive Value where
  | int32  (v : Int32)   -- int
  | int64  (v : Int64)   -- long
  | uint32 (v : UInt32)  -- unsigned
  | int8   (v : Int8)    -- char (signed; documented deviation from iso c)
  deriving Repr, BEq

instance : Inhabited Value := ⟨.int32 0⟩

-- rung-1 state: name-owned arrays, no addresses, no aliasing
-- scalars: none = declared but not yet assigned (reading traps)
structure Env where
  scalars : Std.HashMap String (Option Value)
  arrays  : Std.HashMap String (Array Value)
  deriving Repr, BEq

-- structured trap reasons; never strings
inductive Trap where
  | divByZero | modByZero | shiftOverflow
  | divOverflow                               -- INT_MIN / -1 for signed types
  | indexOOB        (name : String) (idx : Int) (len : Nat)
  | unboundVar      (name : String)
  | uninitRead      (name : String)           -- declared but never assigned
  | notCore         (constructor : String)    -- surface-only in evalExpr
  | unknownFunction (name : String)           -- call to undeclared function
  | badArrayArg     (param : String)          -- array param got non-array-var arg
  | noReturnValue   (fn : String)             -- dest=some but callee returned void
  deriving Repr, BEq

-- continuation frames (Clight-style)
-- loop carries the location where the while was entered (for loop-retest trap reporting)
inductive Cont where
  | stop
  | seq  (rest : List CStmt) (k : Cont)
  | loop (cond : CExpr) (body : List CStmt) (k : Cont) (loc : Option Loc)
  deriving Repr, BEq

-- terminal result
inductive Outcome where
  | done    (v : Option Value)
  | trapped (t : Trap)
  deriving Repr, BEq

-- suspended caller frame
structure Frame where
  cont      : Cont
  env       : Env
  dest      : Option String
  callee    : String                  -- name of the function called
  aliases   : List (String × String)  -- (param name, caller array name)
  callerLoc : Option Loc := none      -- curLoc saved at call entry
  deriving Repr, BEq

-- machine configuration
structure Config where
  cont    : Cont
  env     : Env
  calls   : List Frame
  funcs   : Std.HashMap String CFunc := ∅
  curLoc  : Option Loc := none        -- location of the most recent codeLoc step
  deriving Repr, BEq

-- construction sanity: empty call stack, one scalar binding, one statement
private def exConfig : Config := {
  cont  := .seq [.ret (.some (.var "x"))] .stop
  env   := { scalars := Std.HashMap.ofList [("x", .some (.int32 42))], arrays := ∅ }
  calls := []
}

#guard exConfig.calls.isEmpty &&
       exConfig.env.scalars.get? "x" == .some (.some (.int32 42))
