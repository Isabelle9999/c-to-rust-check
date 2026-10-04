import CSemantics.Runtime

-- C11 6.4.4.1: select the first type in the candidate list that can represent v.
-- char_ radix → character constant; type is always int (C11 6.4.4.4p10).
-- Returns none if no candidate fits (triggers unrepresentableLiteral trap in Eval).
def literalType (t : Target) (radix : LitRadix) (suffix : String) (v : Int) : Option IntType :=
  let fits (ty : IntType) : Bool :=
    decide (ty.minVal t ≤ v ∧ v ≤ ty.maxVal t)
  match radix with
  | .char_ => some ⟨true, .int_⟩
  | _ =>
    -- suffix canonicalised to lowercase
    let s := suffix.toLower
    -- candidate lists per C11 6.4.4.1 Table 6
    let cands : List IntType :=
      if s == "" then
        match radix with
        | .dec => [⟨true, .int_⟩, ⟨true, .long_⟩, ⟨true, .longLong_⟩]
        | _    => [⟨true, .int_⟩, ⟨false, .int_⟩,
                   ⟨true, .long_⟩, ⟨false, .long_⟩,
                   ⟨true, .longLong_⟩, ⟨false, .longLong_⟩]
      else if s == "u" then
        [⟨false, .int_⟩, ⟨false, .long_⟩, ⟨false, .longLong_⟩]
      else if s == "l" then
        match radix with
        | .dec => [⟨true, .long_⟩, ⟨true, .longLong_⟩]
        | _    => [⟨true, .long_⟩, ⟨false, .long_⟩,
                   ⟨true, .longLong_⟩, ⟨false, .longLong_⟩]
      else if s == "ul" || s == "lu" then
        [⟨false, .long_⟩, ⟨false, .longLong_⟩]
      else if s == "ll" then
        match radix with
        | .dec => [⟨true, .longLong_⟩]
        | _    => [⟨true, .longLong_⟩, ⟨false, .longLong_⟩]
      else -- "ull", "llu", or unrecognised → unsigned long long only
        [⟨false, .longLong_⟩]
    cands.find? fits
