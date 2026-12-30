"""Sampling domains for baseline generation.

Each entry in PROGRAMS is (name, [param_spec, ...]).

Param spec types:
  scalar: {"kind": "scalar", "lo": int, "hi": int}
  array:  {"kind": "array", "lo_len": int, "hi_len": int,
           "lo_elem": int, "hi_elem": int, "sorted": bool}

Adding "hit_key": True to a scalar spec that immediately follows an array
spec causes the generator to alternate hit/miss in the random sample:
even-indexed cases draw the key from the sampled array (guaranteed hit),
odd-indexed cases draw it uniformly from [lo, hi]. Boundary cases always
use the scalar's own interesting values regardless.

bin_search requires a sorted ascending array; mark with "sorted": True so
the generator sorts the sampled element list before encoding.
"""

SEED = 20260101
N_RANDOM = 100

PROGRAMS = [
    (
        "abs_i",
        [{"kind": "scalar", "lo": -1000, "hi": 1000}],
    ),
    (
        "accumulate",
        [
            {
                "kind": "array",
                "lo_len": 0,
                "hi_len": 8,
                "lo_elem": -100,
                "hi_elem": 100,
                "sorted": False,
            }
        ],
    ),
    (
        "bin_search",
        [
            {
                "kind": "array",
                "lo_len": 0,
                "hi_len": 8,
                "lo_elem": -100,
                "hi_elem": 100,
                "sorted": True,
            },
            {"kind": "scalar", "lo": -100, "hi": 100, "hit_key": True},
        ],
    ),
    (
        "clamp01",
        [{"kind": "scalar", "lo": -1000, "hi": 1000}],
    ),
    (
        "fact",
        [{"kind": "scalar", "lo": 0, "hi": 12}],
    ),
    (
        "gcd",
        [
            {"kind": "scalar", "lo": 1, "hi": 10000},
            {"kind": "scalar", "lo": 1, "hi": 10000},
        ],
    ),
    (
        "max2",
        [
            {"kind": "scalar", "lo": -1000, "hi": 1000},
            {"kind": "scalar", "lo": -1000, "hi": 1000},
        ],
    ),
    (
        "min3",
        [
            {"kind": "scalar", "lo": -100, "hi": 100},
            {"kind": "scalar", "lo": -100, "hi": 100},
            {"kind": "scalar", "lo": -100, "hi": 100},
        ],
    ),
    (
        "pow2sum",
        [{"kind": "scalar", "lo": 0, "hi": 20}],
    ),
    (
        "sum_array",
        [
            {
                "kind": "array",
                "lo_len": 0,
                "hi_len": 8,
                "lo_elem": -100,
                "hi_elem": 100,
                "sorted": False,
            }
        ],
    ),
    (
        "weekday",
        [{"kind": "scalar", "lo": 0, "hi": 6}],
    ),
    (
        "popcount32",
        [{"kind": "scalar", "lo": -2147483648, "hi": 2147483647}],
    ),
    (
        "next_pow2_32",
        [{"kind": "scalar", "lo": 0, "hi": 1000000}],
    ),
    (
        "clz32",
        [{"kind": "scalar", "lo": -2147483648, "hi": 2147483647}],
    ),
    (
        "ctz32",
        [{"kind": "scalar", "lo": -2147483648, "hi": 2147483647}],
    ),
    (
        "reverse_bits8",
        [{"kind": "scalar", "lo": -2147483648, "hi": 2147483647}],
    ),
    (
        "is_digit_c",
        [{"kind": "scalar", "lo": -5, "hi": 260}],
    ),
    (
        "is_alpha_c",
        [{"kind": "scalar", "lo": -5, "hi": 200}],
    ),
    (
        "fls32",
        [{"kind": "scalar", "lo": -2147483648, "hi": 2147483647}],
    ),
    (
        "ffs32",
        [{"kind": "scalar", "lo": -2147483648, "hi": 2147483647}],
    ),
    (
        "ffs_linear",
        [{"kind": "scalar", "lo": -2147483648, "hi": 2147483647}],
    ),
    (
        "u8_wrap_add",
        [
            {"kind": "scalar", "lo": 0, "hi": 255},
            {"kind": "scalar", "lo": 0, "hi": 255},
        ],
    ),
    (
        "u16_mul_wrap",
        [
            {"kind": "scalar", "lo": 0, "hi": 46340},
            {"kind": "scalar", "lo": 0, "hi": 46340},
        ],
    ),
    (
        "cast_narrow_chain",
        [{"kind": "scalar", "lo": -2147483648, "hi": 2147483647}],
    ),
    (
        "enum_underlying",
        [{"kind": "scalar", "lo": -2147483648, "hi": 2147483647}],
    ),
    (
        "enum_weekday_next",
        [{"kind": "scalar", "lo": -5, "hi": 10}],
    ),
    (
        "sum_widen_long",
        [
            {"kind": "scalar", "lo": -2147483648, "hi": 2147483647},
            {"kind": "scalar", "lo": -2147483648, "hi": 2147483647},
        ],
    ),
    (
        "gcd_rec",
        [
            {"kind": "scalar", "lo": 1, "hi": 10000},
            {"kind": "scalar", "lo": 1, "hi": 10000},
        ],
    ),
    (
        "fact_rec",
        [{"kind": "scalar", "lo": 0, "hi": 12}],
    ),
    (
        "const_scale",
        [{"kind": "scalar", "lo": -700000000, "hi": 700000000}],
    ),
    (
        "mixed_width_promote",
        [
            {"kind": "scalar", "lo": -2147483648, "hi": 2147483647},
            {"kind": "scalar", "lo": -2147483648, "hi": 2147483647},
        ],
    ),
    (
        "hex_digit_value",
        [{"kind": "scalar", "lo": -20, "hi": 300}],
    ),
    (
        "conv_sites",
        [{"kind": "scalar", "lo": -5, "hi": 5}],
    ),
    (
        "ternary_switch_conv",
        [{"kind": "scalar", "lo": -5, "hi": 5}],
    ),
    (
        "operator_types",
        [{"kind": "scalar", "lo": -5, "hi": 5}],
    ),
    (
        "switch_forms",
        [{"kind": "scalar", "lo": -3, "hi": 12}],
    ),
    (
        "switch_prelabel",
        [{"kind": "scalar", "lo": -5, "hi": 10}],
    ),
    (
        "call_into_array",
        [
            {
                "kind": "array",
                "lo_len": 0,
                "hi_len": 8,
                "lo_elem": -100,
                "hi_elem": 100,
                "sorted": False,
            }
        ],
    ),
    (
        "block_scopes",
        [{"kind": "scalar", "lo": -1000, "hi": 1000}],
    ),
    (
        "pointer_ops",
        [{"kind": "scalar", "lo": -1000, "hi": 1000}],
    ),
    (
        "stale_read",
        [{"kind": "scalar", "lo": -1000, "hi": 1000}],
    ),
    (
        "const_exprs",
        [{"kind": "scalar", "lo": -3, "hi": 130}],
    ),
    (
        "sizeof_consts",
        [{"kind": "scalar", "lo": -5, "hi": 40}],
    ),
    (
        "sieve",
        [{"kind": "scalar", "lo": -5, "hi": 250}],
    ),
    (
        "matrix_trace",
        [{"kind": "scalar", "lo": -1000, "hi": 1000}],
    ),
    (
        "rotate_ptrs",
        [{"kind": "scalar", "lo": -1000, "hi": 1000}],
    ),
    (
        "partition_ptrs",
        [{"kind": "scalar", "lo": -1000, "hi": 1000}],
    ),
    (
        "sizeof_counts",
        [{"kind": "scalar", "lo": -1000, "hi": 1000}],
    ),
    (
        "struct_layout",
        [{"kind": "scalar", "lo": -1000, "hi": 1000}],
    ),
    (
        "linked_nodes",
        [{"kind": "scalar", "lo": -1000, "hi": 1000}],
    ),
    (
        "struct_by_value",
        [{"kind": "scalar", "lo": -1000, "hi": 1000}],
    ),
    (
        "ub_arith",
        [
            {"kind": "scalar", "lo": -2147483648, "hi": 2147483647},
            {"kind": "scalar", "lo": -2147483648, "hi": 2147483647},
        ],
    ),
    (
        "pair_order",
        [
            {"kind": "scalar", "lo": -2147483648, "hi": 2147483647},
            {"kind": "scalar", "lo": -2147483648, "hi": 2147483647},
        ],
    ),
    (
        "stored_values",
        [
            {"kind": "scalar", "lo": -1000, "hi": 1000},
            {"kind": "scalar", "lo": -1000, "hi": 1000},
        ],
    ),
    (
        "static_state",
        [
            {"kind": "scalar", "lo": -2147483648, "hi": 2147483647},
            {"kind": "scalar", "lo": -200, "hi": 200},
        ],
    ),
    (
        "static_memo",
        [
            {"kind": "scalar", "lo": -200, "hi": 200},
            {"kind": "scalar", "lo": -100, "hi": 100},
        ],
    ),
    (
        "init_tables",
        [
            {"kind": "scalar", "lo": -2147483648, "hi": 2147483647},
            {"kind": "scalar", "lo": -2147483648, "hi": 2147483647},
        ],
    ),
    (
        "str_tables",
        [
            {"kind": "scalar", "lo": -2147483648, "hi": 2147483647},
            {"kind": "scalar", "lo": -2147483648, "hi": 2147483647},
        ],
    ),
    (
        "compound_args",
        [
            {"kind": "scalar", "lo": -2147483648, "hi": 2147483647},
            {"kind": "scalar", "lo": -2147483648, "hi": 2147483647},
        ],
    ),
    (
        "init_order",
        [
            {"kind": "scalar", "lo": -2147483648, "hi": 2147483647},
            {"kind": "scalar", "lo": -2147483648, "hi": 2147483647},
        ],
    ),
    (
        "byte_swap",
        [
            {"kind": "scalar", "lo": -2147483648, "hi": 2147483647},
            {"kind": "scalar", "lo": -2147483648, "hi": 2147483647},
        ],
    ),
    (
        "tag_ptrs",
        [
            {"kind": "scalar", "lo": -2147483648, "hi": 2147483647},
            {"kind": "scalar", "lo": -2147483648, "hi": 2147483647},
        ],
    ),
    (
        "alias_views",
        [
            {"kind": "scalar", "lo": -2147483648, "hi": 2147483647},
            {"kind": "scalar", "lo": -2147483648, "hi": 2147483647},
        ],
    ),
    (
        "heap_buffer",
        [
            {"kind": "scalar", "lo": -2147483648, "hi": 2147483647},
            {"kind": "scalar", "lo": -2147483648, "hi": 2147483647},
        ],
    ),
    (
        "heap_hist",
        [{"kind": "scalar", "lo": -1000, "hi": 1000}],
    ),
    (
        "heap_list",
        [{"kind": "scalar", "lo": -1000, "hi": 1000}],
    ),
    # a's ends and -1 and 1 select heap_faults' four undefined paths, so the
    # boundary cases reach every one
    (
        "heap_faults",
        [
            {"kind": "scalar", "lo": -2, "hi": 12},
            {"kind": "scalar", "lo": -2147483648, "hi": 2147483647},
        ],
    ),
    # a's residue picks the table's first entry, its sign the comparator,
    # b's residue the predicate; the full range reaches each of them
    (
        "fn_dispatch",
        [
            {"kind": "scalar", "lo": -2147483648, "hi": 2147483647},
            {"kind": "scalar", "lo": -2147483648, "hi": 2147483647},
        ],
    ),
    # a's residue picks the step that fails, b's the data; the full range
    # reaches every label of the ladder
    (
        "goto_cleanup",
        [
            {"kind": "scalar", "lo": -2147483648, "hi": 2147483647},
            {"kind": "scalar", "lo": -2147483648, "hi": 2147483647},
        ],
    ),
    (
        "goto_nested",
        [
            {"kind": "scalar", "lo": -2147483648, "hi": 2147483647},
            {"kind": "scalar", "lo": -2147483648, "hi": 2147483647},
        ],
    ),
    (
        "goto_retry",
        [{"kind": "scalar", "lo": -2147483648, "hi": 2147483647}],
    ),
    (
        "goto_states",
        [{"kind": "scalar", "lo": -2147483648, "hi": 2147483647}],
    ),
    (
        "continue_forms",
        [
            {"kind": "scalar", "lo": -2147483648, "hi": 2147483647},
            {"kind": "scalar", "lo": -2147483648, "hi": 2147483647},
        ],
    ),
    # a's ends and -1 and 1 select goto_scope's four uses after scope, so
    # the boundary cases reach every one
    (
        "goto_scope",
        [
            {"kind": "scalar", "lo": -2, "hi": 12},
            {"kind": "scalar", "lo": -2147483648, "hi": 2147483647},
        ],
    ),
    (
        "fn_sort",
        [
            {"kind": "scalar", "lo": -2147483648, "hi": 2147483647},
            {"kind": "scalar", "lo": -2147483648, "hi": 2147483647},
        ],
    ),
    (
        "fn_apply",
        [
            {"kind": "scalar", "lo": -2147483648, "hi": 2147483647},
            {"kind": "scalar", "lo": -2147483648, "hi": 2147483647},
        ],
    ),
    (
        "bitfield_flags",
        [
            {"kind": "scalar", "lo": -2147483648, "hi": 2147483647},
            {"kind": "scalar", "lo": -2147483648, "hi": 2147483647},
        ],
    ),
    (
        "packed_records",
        [
            {"kind": "scalar", "lo": -2147483648, "hi": 2147483647},
            {"kind": "scalar", "lo": -2147483648, "hi": 2147483647},
        ],
    ),
    # a's top selects flex_buffer's read past the allocation, so the boundary
    # cases reach it; its bottom, the first case, is defined
    (
        "flex_buffer",
        [
            {"kind": "scalar", "lo": 0, "hi": 8},
            {"kind": "scalar", "lo": -2147483648, "hi": 2147483647},
        ],
    ),
    # b % 24 past the table's 16 slots fills it; a negative b inserts none
    (
        "link_module",
        [
            {"kind": "scalar", "lo": -50, "hi": 50},
            {"kind": "scalar", "lo": -5, "hi": 47},
        ],
    ),
    # both ends clamp every step, the middle some
    (
        "link_state",
        [{"kind": "scalar", "lo": -60, "hi": 60}],
    ),
    # |a| bounds the parity recursion's depth
    (
        "fwd_decls",
        [
            {"kind": "scalar", "lo": -60, "hi": 60},
            {"kind": "scalar", "lo": -100, "hi": 100},
        ],
    ),
    (
        "ht_hash",
        [
            {"kind": "scalar", "lo": -2147483648, "hi": 2147483647},
            {"kind": "scalar", "lo": -2147483648, "hi": 2147483647},
        ],
    ),
    (
        "murmur",
        [
            {"kind": "scalar", "lo": -2147483648, "hi": 2147483647},
            {"kind": "scalar", "lo": -2147483648, "hi": 2147483647},
        ],
    ),
    (
        "sparse_bits",
        [
            {"kind": "scalar", "lo": -2147483648, "hi": 2147483647},
            {"kind": "scalar", "lo": -2147483648, "hi": 2147483647},
        ],
    ),
    (
        "parse_int",
        [
            {"kind": "scalar", "lo": -2147483648, "hi": 2147483647},
            {"kind": "scalar", "lo": -2147483648, "hi": 2147483647},
        ],
    ),
    (
        "base64_parse",
        [
            {"kind": "scalar", "lo": -2147483648, "hi": 2147483647},
            {"kind": "scalar", "lo": -2147483648, "hi": 2147483647},
        ],
    ),
    (
        "json_hex",
        [
            {"kind": "scalar", "lo": -2147483648, "hi": 2147483647},
            {"kind": "scalar", "lo": -2147483648, "hi": 2147483647},
        ],
    ),
    (
        "utf8_check",
        [
            {"kind": "scalar", "lo": -2147483648, "hi": 2147483647},
            {"kind": "scalar", "lo": -2147483648, "hi": 2147483647},
        ],
    ),
    (
        "buffer_grow",
        [
            {"kind": "scalar", "lo": -2147483648, "hi": 2147483647},
            {"kind": "scalar", "lo": -2147483648, "hi": 2147483647},
        ],
    ),
    (
        "vec_ops",
        [
            {"kind": "scalar", "lo": -2147483648, "hi": 2147483647},
            {"kind": "scalar", "lo": -2147483648, "hi": 2147483647},
        ],
    ),
    (
        "ht_table",
        [
            {"kind": "scalar", "lo": -2147483648, "hi": 2147483647},
            {"kind": "scalar", "lo": -2147483648, "hi": 2147483647},
        ],
    ),
    (
        "char_trie",
        [
            {"kind": "scalar", "lo": -2147483648, "hi": 2147483647},
            {"kind": "scalar", "lo": -2147483648, "hi": 2147483647},
        ],
    ),
    (
        "avl_tree",
        [
            {"kind": "scalar", "lo": -2147483648, "hi": 2147483647},
            {"kind": "scalar", "lo": -2147483648, "hi": 2147483647},
        ],
    ),
    (
        "holdem_hands",
        [
            {"kind": "scalar", "lo": -2147483648, "hi": 2147483647},
            {"kind": "scalar", "lo": -2147483648, "hi": 2147483647},
        ],
    ),
    (
        "tree_utoa",
        [
            {"kind": "scalar", "lo": -2147483648, "hi": 2147483647},
            {"kind": "scalar", "lo": -2147483648, "hi": 2147483647},
        ],
    ),
    # |x| % 200 + 1 terms: 0 gives one, the full range up to 200
    (
        "float_sums",
        [{"kind": "scalar", "lo": -2147483648, "hi": 2147483647}],
    ),
    # x % 4 of 3 or -3 leaves int's range; the top end is one
    (
        "float_convert",
        [{"kind": "scalar", "lo": -2147483648, "hi": 2147483647}],
    ),
    # -1 and the top end give NaNs, the bottom a float -0
    (
        "float_bytes",
        [{"kind": "scalar", "lo": -2147483648, "hi": 2147483647}],
    ),
    # the value mod 3, unsigned, picks the switch's arm
    (
        "block_tags",
        [{"kind": "scalar", "lo": -2147483648, "hi": 2147483647}],
    ),
]
