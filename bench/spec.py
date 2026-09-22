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
]
