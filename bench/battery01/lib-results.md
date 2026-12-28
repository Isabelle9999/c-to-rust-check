# Battery 01 of the public test corpus: library vectors

commit: 37960ee08a7c644ee66e29855eca33903f702e67

## Summary

- test cases: 80
- vectors: 1003
- has_ub vectors, not run: 46
- exact: 957/957 (100.0%)
- within tolerance: 0/957 (0.0%)
- failing: 0/957 (0.0%)

## Test cases

| test case | set | driver | vectors | has_ub | exact | within tolerance | failing |
|---|---|---|---|---|---|---|---|
| 001_helloworld_lib | B01_synthetic | generated | 1 | 0 | 1 | 0 | 0 |
| 003_string_slicing_lib | B01_synthetic | hand-written | 7 | 0 | 7 | 0 | 0 |
| 004_nineality_sieve_lib | B01_synthetic | generated | 2 | 0 | 2 | 0 | 0 |
| 005_static_loop_lib | B01_synthetic | generated | 3 | 0 | 3 | 0 | 0 |
| 006_static_alias_lib | B01_synthetic | generated | 3 | 0 | 3 | 0 | 0 |
| 007_errno_pow_lib | B01_synthetic | generated | 7 | 0 | 7 | 0 | 0 |
| 008_long_run_lib | B01_synthetic | generated | 0 | 0 | 0 | 0 | 0 |
| 009_stack_buffer_overflow_lib | B01_synthetic | generated | 7 | 2 | 5 | 0 | 0 |
| 010_integer_overflow_lib | B01_synthetic | generated | 3 | 1 | 2 | 0 | 0 |
| 011_uninit_char_ptr_lib | B01_synthetic | generated | 2 | 1 | 1 | 0 | 0 |
| 012_uninit_int_ptr_lib | B01_synthetic | generated | 2 | 1 | 1 | 0 | 0 |
| 013_poor_quality_addition_lib | B01_synthetic | generated | 1 | 0 | 1 | 0 | 0 |
| 014_dead_code_lib | B01_synthetic | generated | 1 | 0 | 1 | 0 | 0 |
| 015_return_stack_buffer_lib | B01_synthetic | generated | 2 | 1 | 1 | 0 | 0 |
| 016_divide_by_zero_float_lib | B01_synthetic | generated | 4 | 1 | 3 | 0 | 0 |
| 017_signed_length_confusion_lib | B01_synthetic | generated | 6 | 0 | 6 | 0 | 0 |
| 018_stack_buffer_overflow_loop1_lib | B01_synthetic | generated | 1 | 0 | 1 | 0 | 0 |
| 019_integer_overflow_char_max_multiply_lib | B01_synthetic | generated | 2 | 1 | 1 | 0 | 0 |
| 020_stack_linked_list_lib | B01_synthetic | hand-written | 4 | 0 | 4 | 0 | 0 |
| 021_complex_goto_lib | B01_synthetic | generated | 30 | 0 | 30 | 0 | 0 |
| 022_stdlib_div_lib | B01_synthetic | generated | 6 | 1 | 5 | 0 | 0 |
| 023_struct_and_errno_lib | B01_synthetic | generated | 6 | 0 | 6 | 0 | 0 |
| 024_struct_and_static_lib | B01_synthetic | generated | 2 | 0 | 2 | 0 | 0 |
| 025_struct_and_errno_and_static_lib | B01_synthetic | generated | 6 | 0 | 6 | 0 | 0 |
| 026_goto_and_static_lib | B01_synthetic | generated | 6 | 0 | 6 | 0 | 0 |
| 027_ctype_ascii_lib | B01_synthetic | generated | 20 | 0 | 20 | 0 | 0 |
| 028_strchr_lib | B01_synthetic | generated | 2 | 0 | 2 | 0 | 0 |
| 029_strcspn_lib | B01_synthetic | generated | 6 | 0 | 6 | 0 | 0 |
| 030_mutable_buffer_overlap_extrahard_lib | B01_synthetic | generated | 5 | 1 | 4 | 0 | 0 |
| 031_disjoint_arrays_lib | B01_synthetic | generated | 4 | 0 | 4 | 0 | 0 |
| 032_comma_operator_lib | B01_synthetic | generated | 2 | 0 | 2 | 0 | 0 |
| 033_bitfield_lib | B01_synthetic | generated | 1 | 0 | 1 | 0 | 0 |
| 034_cast_to_char_ptr_int_lib | B01_synthetic | generated | 4 | 0 | 4 | 0 | 0 |
| 035_cast_to_char_ptr_float_lib | B01_synthetic | generated | 6 | 0 | 6 | 0 | 0 |
| 036_cast_to_char_ptr_struct_lib | B01_synthetic | generated | 2 | 0 | 2 | 0 | 0 |
| 037_cast_to_char_ptr_int_no_strict_aliasing_lib | B01_synthetic | generated | 4 | 0 | 4 | 0 | 0 |
| 038_cast_to_char_ptr_float_no_strict_aliasing_lib | B01_synthetic | generated | 6 | 0 | 6 | 0 | 0 |
| 039_cast_to_char_ptr_struct_no_strict_aliasing_lib | B01_synthetic | generated | 2 | 0 | 2 | 0 | 0 |
| 040_storage_class_auto_lib | B01_synthetic | generated | 2 | 0 | 2 | 0 | 0 |
| 041_storage_class_register_lib | B01_synthetic | generated | 2 | 0 | 2 | 0 | 0 |
| 042_float_union_lib | B01_synthetic | generated | 5 | 0 | 5 | 0 | 0 |
| 043_iso646_and_digraphs_lib | B01_synthetic | generated | 8 | 0 | 8 | 0 | 0 |
| bin2hex_lib | B01_organic | generated | 5 | 0 | 5 | 0 | 0 |
| bitwriter_add_lib | B01_organic | hand-written | 5 | 2 | 3 | 0 | 0 |
| collided_lib | B01_organic | hand-written | 8 | 0 | 8 | 0 | 0 |
| colourblind_lib | B01_organic | hand-written | 5 | 0 | 5 | 0 | 0 |
| contrast_ratio_lib | B01_organic | generated | 16 | 0 | 16 | 0 | 0 |
| crc16_lib | B01_organic | generated | 3 | 0 | 3 | 0 | 0 |
| dequantize_granule_lib | B01_organic | generated | 2 | 1 | 1 | 0 | 0 |
| div_euclid_lib | B01_organic | generated | 10 | 0 | 10 | 0 | 0 |
| encode_quant_lib | B01_organic | generated | 23 | 0 | 23 | 0 | 0 |
| flac_validate_lib | B01_organic | generated | 6 | 0 | 6 | 0 | 0 |
| flip_horizontal_lib | B01_organic | generated | 5 | 0 | 5 | 0 | 0 |
| float2half_lib | B01_organic | generated | 24 | 0 | 24 | 0 | 0 |
| gaussian_kernel_lib | B01_organic | generated | 5 | 1 | 4 | 0 | 0 |
| half2float_lib | B01_organic | generated | 5 | 0 | 5 | 0 | 0 |
| hdr_bitrate_lib | B01_organic | generated | 117 | 14 | 103 | 0 | 0 |
| hdr_compare_lib | B01_organic | generated | 30 | 0 | 30 | 0 | 0 |
| hex2bin_lib | B01_organic | hand-written | 5 | 0 | 5 | 0 | 0 |
| hsl_to_rgb_lib | B01_organic | generated | 66 | 0 | 66 | 0 | 0 |
| hsv_to_rgb_lib | B01_organic | generated | 80 | 0 | 80 | 0 | 0 |
| ima_parse_lib | B01_organic | generated | 5 | 0 | 5 | 0 | 0 |
| ldexp_q2_lib | B01_organic | generated | 68 | 6 | 62 | 0 | 0 |
| max_size_frame_lib | B01_organic | generated | 85 | 0 | 85 | 0 | 0 |
| md5_digest_lib | B01_organic | generated | 5 | 0 | 5 | 0 | 0 |
| merge_sort_lib | B01_organic | hand-written | 5 | 1 | 4 | 0 | 0 |
| next_double_lib | B01_organic | generated | 75 | 0 | 75 | 0 | 0 |
| normalize_lib | B01_organic | generated | 5 | 0 | 5 | 0 | 0 |
| pow43_lib | B01_organic | generated | 91 | 8 | 83 | 0 | 0 |
| premultiply_lib | B01_organic | generated | 5 | 0 | 5 | 0 | 0 |
| read_side_info_lib | B01_organic | hand-written | 5 | 1 | 4 | 0 | 0 |
| rev16_lib | B01_organic | generated | 5 | 0 | 5 | 0 | 0 |
| rgb_to_hsv_lib | B01_organic | generated | 5 | 0 | 5 | 0 | 0 |
| synth_pair_lib | B01_organic | generated | 3 | 0 | 3 | 0 | 0 |
| tfm_lib | B01_organic | generated | 5 | 0 | 5 | 0 | 0 |
| to_barycentric_lib | B01_organic | generated | 5 | 0 | 5 | 0 | 0 |
| tritanopia_lib | B01_organic | generated | 5 | 1 | 4 | 0 | 0 |
| update_frame_header_lib | B01_organic | generated | 5 | 0 | 5 | 0 | 0 |
| update_md5_lib | B01_organic | generated | 1 | 1 | 0 | 0 | 0 |
| wcscat_lib | B01_organic | generated | 5 | 0 | 5 | 0 | 0 |

## Within tolerance, not exact

| test case | vector | field | gcc build's bits | vector's bits |
|---|---|---|---|---|

## Under the semantics

fuel: 1000000

- unmarked UB: 75
- pass, unmarked UB in detection mode: 75
- pass: 735
- fail: 0
- rejected: 223
- trapped: 0
- out of fuel: 1
- resource (memory): 0
- has_ub: 44
- no vectors: 1

pass fraction, non-UB vectors: 735/957 (76.8%)

pass fraction, non-UB vectors of test cases not rejected: 735/736 (99.9%)

test cases passing every non-UB vector: 63/64 (98.4%)

## Rejections

| reason | test cases | vectors |
|---|---|---|
| RejectUnsupported(ParseError) | 1 | 8 |
| RejectUnsupported(abort undeclared) | 1 | 5 |
| RejectUnsupported(include <alloca.h>) | 1 | 1 |
| RejectUnsupported(math.h's expf) | 1 | 5 |
| RejectUnsupported(math.h's fabsf) | 1 | 66 |
| RejectUnsupported(math.h's floorf) | 1 | 80 |
| RejectUnsupported(math.h's sqrtf) | 2 | 10 |
| RejectUnsupported(struct or union defined in a block) | 3 | 34 |
| RejectVLA | 2 | 9 |
| TypeError TypeError.BadFormat "printf" "%llx: argument 2 does not have the type it takes" | 1 | 5 |

## Vectors

| test case | vector | outcome | detail | steps | explanation |
|---|---|---|---|---|---|
| 001_helloworld_lib | test1.json | pass |  | 29 |  |
| 003_string_slicing_lib | helloworld.json | pass |  | 471 |  |
| 003_string_slicing_lib | helloworld_2.json | pass |  | 489 |  |
| 003_string_slicing_lib | helloworld_3.json | pass |  | 510 |  |
| 003_string_slicing_lib | long.json | pass |  | 4235 |  |
| 003_string_slicing_lib | off_end.json | pass |  | 705 |  |
| 003_string_slicing_lib | start_too_large.json | pass |  | 697 |  |
| 003_string_slicing_lib | stop_before_start.json | pass |  | 708 |  |
| 004_nineality_sieve_lib | test1.json | pass |  | 99 |  |
| 004_nineality_sieve_lib | test2.json | pass |  | 75 |  |
| 005_static_loop_lib | test1.json | pass |  | 141 |  |
| 005_static_loop_lib | test2.json | pass |  | 141 |  |
| 005_static_loop_lib | test3.json | pass |  | 141 |  |
| 006_static_alias_lib | test1.json | pass |  | 186 |  |
| 006_static_alias_lib | test2.json | pass |  | 160 |  |
| 006_static_alias_lib | test3.json | pass |  | 199 |  |
| 007_errno_pow_lib | test1.json | pass |  | 335 |  |
| 007_errno_pow_lib | test11.json | pass |  | 211 |  |
| 007_errno_pow_lib | test12.json | pass |  | 219 |  |
| 007_errno_pow_lib | test2.json | pass |  | 199 |  |
| 007_errno_pow_lib | test3.json | pass |  | 335 |  |
| 007_errno_pow_lib | test4.json | pass |  | 335 |  |
| 007_errno_pow_lib | test5.json | pass |  | 335 |  |
| 008_long_run_lib |  | no vectors |  |  |  |
| 009_stack_buffer_overflow_lib | test01_ok1.json | pass |  | 422 |  |
| 009_stack_buffer_overflow_lib | test04_neg1.json | pass |  | 334 |  |
| 009_stack_buffer_overflow_lib | test05_neg2.json | pass |  | 246 |  |
| 009_stack_buffer_overflow_lib | test06_overflow_buf1.json | pass |  | 334 |  |
| 009_stack_buffer_overflow_lib | test07_overflow_buf2.json | has_ub | indexOOB | 211 |  |
| 009_stack_buffer_overflow_lib | test08_overflow_int1.json | pass |  | 334 |  |
| 009_stack_buffer_overflow_lib | test09_overflow_int2.json | has_ub | indexOOB | 211 |  |
| 010_integer_overflow_lib | empty.json | pass |  | 92 |  |
| 010_integer_overflow_lib | overflow.json | has_ub | fmtArg | 65 |  |
| 010_integer_overflow_lib | short.json | pass |  | 92 |  |
| 011_uninit_char_ptr_lib | bad.json | has_ub | uninitRead | 25 |  |
| 011_uninit_char_ptr_lib | good.json | pass |  | 47 |  |
| 012_uninit_int_ptr_lib | bad.json | has_ub | uninitRead | 25 |  |
| 012_uninit_int_ptr_lib | good.json | pass |  | 51 |  |
| 013_poor_quality_addition_lib | test.json | pass |  | 91 |  |
| 014_dead_code_lib | test.json | pass |  | 82 |  |
| 015_return_stack_buffer_lib | bad.json | has_ub | deadPtrUse | 32 |  |
| 015_return_stack_buffer_lib | good.json | pass |  | 47 |  |
| 016_divide_by_zero_float_lib | test01.json | pass |  | 181 |  |
| 016_divide_by_zero_float_lib | test02.json | pass |  | 182 |  |
| 016_divide_by_zero_float_lib | test03.json | pass |  | 182 |  |
| 016_divide_by_zero_float_lib | test04.json | has_ub | floatRange | 128 |  |
| 017_signed_length_confusion_lib | test02.json | pass |  | 54 |  |
| 017_signed_length_confusion_lib | test03.json | pass |  | 54 |  |
| 017_signed_length_confusion_lib | test04.json | pass |  | 54 |  |
| 017_signed_length_confusion_lib | test05.json | pass |  | 54 |  |
| 017_signed_length_confusion_lib | test06.json | pass |  | 50 |  |
| 017_signed_length_confusion_lib | test07.json | pass |  | 50 |  |
| 018_stack_buffer_overflow_loop1_lib | good.json | rejected | RejectUnsupported(include <alloca.h>) |  |  |
| 019_integer_overflow_char_max_multiply_lib | bad.json | has_ub | fmtArg | 33 |  |
| 019_integer_overflow_char_max_multiply_lib | good.json | pass |  | 78 |  |
| 020_stack_linked_list_lib | test1.json | pass |  | 181 |  |
| 020_stack_linked_list_lib | test2.json | pass |  | 181 |  |
| 020_stack_linked_list_lib | test3.json | pass |  | 179 |  |
| 020_stack_linked_list_lib | test4.json | pass |  | 179 |  |
| 021_complex_goto_lib | test01.json | pass |  | 49 |  |
| 021_complex_goto_lib | test02.json | pass |  | 86 |  |
| 021_complex_goto_lib | test03.json | pass |  | 104 |  |
| 021_complex_goto_lib | test04.json | pass |  | 122 |  |
| 021_complex_goto_lib | test05.json | pass |  | 140 |  |
| 021_complex_goto_lib | test06.json | pass |  | 158 |  |
| 021_complex_goto_lib | test07.json | pass |  | 72 |  |
| 021_complex_goto_lib | test08.json | pass |  | 90 |  |
| 021_complex_goto_lib | test09.json | pass |  | 108 |  |
| 021_complex_goto_lib | test10.json | pass |  | 126 |  |
| 021_complex_goto_lib | test11.json | pass |  | 140 |  |
| 021_complex_goto_lib | test12.json | pass |  | 162 |  |
| 021_complex_goto_lib | test13.json | pass |  | 95 |  |
| 021_complex_goto_lib | test14.json | pass |  | 94 |  |
| 021_complex_goto_lib | test15.json | pass |  | 112 |  |
| 021_complex_goto_lib | test16.json | pass |  | 130 |  |
| 021_complex_goto_lib | test17.json | pass |  | 148 |  |
| 021_complex_goto_lib | test18.json | pass |  | 166 |  |
| 021_complex_goto_lib | test19.json | pass |  | 118 |  |
| 021_complex_goto_lib | test20.json | pass |  | 117 |  |
| 021_complex_goto_lib | test21.json | pass |  | 116 |  |
| 021_complex_goto_lib | test22.json | pass |  | 134 |  |
| 021_complex_goto_lib | test23.json | pass |  | 152 |  |
| 021_complex_goto_lib | test24.json | pass |  | 170 |  |
| 021_complex_goto_lib | test25.json | pass |  | 141 |  |
| 021_complex_goto_lib | test26.json | pass |  | 147 |  |
| 021_complex_goto_lib | test27.json | pass |  | 146 |  |
| 021_complex_goto_lib | test28.json | pass |  | 145 |  |
| 021_complex_goto_lib | test29.json | pass |  | 163 |  |
| 021_complex_goto_lib | test30.json | pass |  | 181 |  |
| 022_stdlib_div_lib | test01.json | pass |  | 65 |  |
| 022_stdlib_div_lib | test02.json | pass |  | 65 |  |
| 022_stdlib_div_lib | test03.json | pass |  | 65 |  |
| 022_stdlib_div_lib | test04.json | pass |  | 65 |  |
| 022_stdlib_div_lib | test05.json | pass |  | 65 |  |
| 022_stdlib_div_lib | test06.json | has_ub | divByZero | 41 |  |
| 023_struct_and_errno_lib | test01.json | pass |  | 169 |  |
| 023_struct_and_errno_lib | test03.json | pass |  | 313 |  |
| 023_struct_and_errno_lib | test04.json | pass |  | 413 |  |
| 023_struct_and_errno_lib | test05.json | pass |  | 413 |  |
| 023_struct_and_errno_lib | test06.json | pass |  | 940 |  |
| 023_struct_and_errno_lib | test07.json | pass |  | 475 |  |
| 024_struct_and_static_lib | test1.json | pass |  | 119 |  |
| 024_struct_and_static_lib | test2.json | pass |  | 119 |  |
| 025_struct_and_errno_and_static_lib | test01.json | pass |  | 169 |  |
| 025_struct_and_errno_and_static_lib | test03.json | pass |  | 316 |  |
| 025_struct_and_errno_and_static_lib | test04.json | pass |  | 416 |  |
| 025_struct_and_errno_and_static_lib | test05.json | pass |  | 416 |  |
| 025_struct_and_errno_and_static_lib | test06.json | pass |  | 940 |  |
| 025_struct_and_errno_and_static_lib | test07.json | pass |  | 478 |  |
| 026_goto_and_static_lib | test01.json | pass |  | 88 |  |
| 026_goto_and_static_lib | test02.json | pass |  | 89 |  |
| 026_goto_and_static_lib | test03.json | pass |  | 89 |  |
| 026_goto_and_static_lib | test04.json | pass |  | 92 |  |
| 026_goto_and_static_lib | test05.json | pass |  | 92 |  |
| 026_goto_and_static_lib | test06.json | pass |  | 95 |  |
| 027_ctype_ascii_lib | test01.json | pass |  | 331 |  |
| 027_ctype_ascii_lib | test02.json | pass |  | 331 |  |
| 027_ctype_ascii_lib | test03.json | pass |  | 331 |  |
| 027_ctype_ascii_lib | test04.json | pass |  | 331 |  |
| 027_ctype_ascii_lib | test05.json | pass |  | 331 |  |
| 027_ctype_ascii_lib | test06.json | pass |  | 331 |  |
| 027_ctype_ascii_lib | test07.json | pass |  | 331 |  |
| 027_ctype_ascii_lib | test08.json | pass |  | 331 |  |
| 027_ctype_ascii_lib | test09.json | pass |  | 331 |  |
| 027_ctype_ascii_lib | test10.json | pass |  | 331 |  |
| 027_ctype_ascii_lib | test12.json | pass |  | 331 |  |
| 027_ctype_ascii_lib | test13.json | pass |  | 331 |  |
| 027_ctype_ascii_lib | test14.json | pass |  | 331 |  |
| 027_ctype_ascii_lib | test15.json | pass |  | 331 |  |
| 027_ctype_ascii_lib | test16.json | pass |  | 331 |  |
| 027_ctype_ascii_lib | test17.json | pass |  | 331 |  |
| 027_ctype_ascii_lib | test18.json | pass |  | 331 |  |
| 027_ctype_ascii_lib | test19.json | pass |  | 331 |  |
| 027_ctype_ascii_lib | test20.json | pass |  | 331 |  |
| 027_ctype_ascii_lib | test21.json | pass |  | 331 |  |
| 028_strchr_lib | test01.json | pass |  | 621 |  |
| 028_strchr_lib | test02.json | pass |  | 1421 |  |
| 029_strcspn_lib | test01.json | pass |  | 439 |  |
| 029_strcspn_lib | test02.json | pass |  | 392 |  |
| 029_strcspn_lib | test03.json | pass |  | 451 |  |
| 029_strcspn_lib | test04.json | pass |  | 475 |  |
| 029_strcspn_lib | test05.json | pass |  | 546 |  |
| 029_strcspn_lib | test06.json | pass |  | 406 |  |
| 030_mutable_buffer_overlap_extrahard_lib | test01.json | rejected | RejectVLA |  |  |
| 030_mutable_buffer_overlap_extrahard_lib | test03.json | rejected | RejectVLA |  |  |
| 030_mutable_buffer_overlap_extrahard_lib | test04.json | rejected | RejectVLA |  |  |
| 030_mutable_buffer_overlap_extrahard_lib | test07.json | rejected | RejectVLA |  |  |
| 030_mutable_buffer_overlap_extrahard_lib | test08.json | rejected | RejectVLA |  |  |
| 031_disjoint_arrays_lib | test01.json | rejected | RejectVLA |  |  |
| 031_disjoint_arrays_lib | test02.json | rejected | RejectVLA |  |  |
| 031_disjoint_arrays_lib | test03.json | rejected | RejectVLA |  |  |
| 031_disjoint_arrays_lib | test04.json | rejected | RejectVLA |  |  |
| 032_comma_operator_lib | test01.json | pass |  | 98 |  |
| 032_comma_operator_lib | test02.json | pass |  | 163 |  |
| 033_bitfield_lib | test01.json | pass |  | 98 |  |
| 034_cast_to_char_ptr_int_lib | test01.json | pass |  | 62 |  |
| 034_cast_to_char_ptr_int_lib | test02.json | pass |  | 62 |  |
| 034_cast_to_char_ptr_int_lib | test03.json | pass |  | 62 |  |
| 034_cast_to_char_ptr_int_lib | test04.json | pass |  | 62 |  |
| 035_cast_to_char_ptr_float_lib | test01.json | pass |  | 87 |  |
| 035_cast_to_char_ptr_float_lib | test02.json | pass |  | 87 |  |
| 035_cast_to_char_ptr_float_lib | test03.json | pass |  | 87 |  |
| 035_cast_to_char_ptr_float_lib | test04.json | pass |  | 87 |  |
| 035_cast_to_char_ptr_float_lib | test05.json | pass |  | 87 |  |
| 035_cast_to_char_ptr_float_lib | test06.json | pass |  | 87 |  |
| 036_cast_to_char_ptr_struct_lib | test01.json | pass |  | 128 |  |
| 036_cast_to_char_ptr_struct_lib | test02.json | pass |  | 128 |  |
| 037_cast_to_char_ptr_int_no_strict_aliasing_lib | test01.json | pass |  | 66 |  |
| 037_cast_to_char_ptr_int_no_strict_aliasing_lib | test02.json | pass |  | 66 |  |
| 037_cast_to_char_ptr_int_no_strict_aliasing_lib | test03.json | pass |  | 66 |  |
| 037_cast_to_char_ptr_int_no_strict_aliasing_lib | test04.json | pass |  | 66 |  |
| 038_cast_to_char_ptr_float_no_strict_aliasing_lib | test01.json | pass |  | 91 |  |
| 038_cast_to_char_ptr_float_no_strict_aliasing_lib | test02.json | pass |  | 91 |  |
| 038_cast_to_char_ptr_float_no_strict_aliasing_lib | test03.json | pass |  | 91 |  |
| 038_cast_to_char_ptr_float_no_strict_aliasing_lib | test04.json | pass |  | 91 |  |
| 038_cast_to_char_ptr_float_no_strict_aliasing_lib | test05.json | pass |  | 91 |  |
| 038_cast_to_char_ptr_float_no_strict_aliasing_lib | test06.json | pass |  | 91 |  |
| 039_cast_to_char_ptr_struct_no_strict_aliasing_lib | test01.json | pass |  | 132 |  |
| 039_cast_to_char_ptr_struct_no_strict_aliasing_lib | test02.json | pass |  | 132 |  |
| 040_storage_class_auto_lib | test01.json | pass |  | 33 |  |
| 040_storage_class_auto_lib | test02.json | pass |  | 33 |  |
| 041_storage_class_register_lib | test01.json | pass |  | 33 |  |
| 041_storage_class_register_lib | test02.json | pass |  | 33 |  |
| 042_float_union_lib | test01.json | rejected | TypeError TypeError.BadFormat "printf" "%llx: argument 2 does not have the type it takes" |  |  |
| 042_float_union_lib | test02.json | rejected | TypeError TypeError.BadFormat "printf" "%llx: argument 2 does not have the type it takes" |  |  |
| 042_float_union_lib | test03.json | rejected | TypeError TypeError.BadFormat "printf" "%llx: argument 2 does not have the type it takes" |  |  |
| 042_float_union_lib | test04.json | rejected | TypeError TypeError.BadFormat "printf" "%llx: argument 2 does not have the type it takes" |  |  |
| 042_float_union_lib | test05.json | rejected | TypeError TypeError.BadFormat "printf" "%llx: argument 2 does not have the type it takes" |  |  |
| 043_iso646_and_digraphs_lib | test01.json | rejected | RejectUnsupported(ParseError) |  |  |
| 043_iso646_and_digraphs_lib | test02.json | rejected | RejectUnsupported(ParseError) |  |  |
| 043_iso646_and_digraphs_lib | test03.json | rejected | RejectUnsupported(ParseError) |  |  |
| 043_iso646_and_digraphs_lib | test04.json | rejected | RejectUnsupported(ParseError) |  |  |
| 043_iso646_and_digraphs_lib | test05.json | rejected | RejectUnsupported(ParseError) |  |  |
| 043_iso646_and_digraphs_lib | test06.json | rejected | RejectUnsupported(ParseError) |  |  |
| 043_iso646_and_digraphs_lib | test07.json | rejected | RejectUnsupported(ParseError) |  |  |
| 043_iso646_and_digraphs_lib | test08.json | rejected | RejectUnsupported(ParseError) |  |  |
| bin2hex_lib | 1.json | rejected | RejectUnsupported(abort undeclared) |  |  |
| bin2hex_lib | 2.json | rejected | RejectUnsupported(abort undeclared) |  |  |
| bin2hex_lib | 3.json | rejected | RejectUnsupported(abort undeclared) |  |  |
| bin2hex_lib | 4.json | rejected | RejectUnsupported(abort undeclared) |  |  |
| bin2hex_lib | 5.json | rejected | RejectUnsupported(abort undeclared) |  |  |
| bitwriter_add_lib | 1.json | pass |  | 168 |  |
| bitwriter_add_lib | 2.json | has_ub | shiftOverflow | 140 |  |
| bitwriter_add_lib | 3.json | pass |  | 168 |  |
| bitwriter_add_lib | 4.json | has_ub | shiftOverflow | 122 |  |
| bitwriter_add_lib | 5.json | pass |  | 168 |  |
| collided_lib | 1.json | pass |  | 543 |  |
| collided_lib | 2.json | pass |  | 636 |  |
| collided_lib | 3.json | pass |  | 636 |  |
| collided_lib | 4.json | pass |  | 555 |  |
| collided_lib | 5.json | pass |  | 543 |  |
| collided_lib | 6.json | pass |  | 636 |  |
| collided_lib | 7.json | pass |  | 636 |  |
| collided_lib | 8.json | pass |  | 555 |  |
| colourblind_lib | 1.json | pass |  | 177 |  |
| colourblind_lib | 2.json | pass |  | 185 |  |
| colourblind_lib | 3.json | pass |  | 185 |  |
| colourblind_lib | 4.json | pass |  | 177 |  |
| colourblind_lib | 5.json | pass |  | 181 |  |
| contrast_ratio_lib | 1.json | pass |  | 244 |  |
| contrast_ratio_lib | 10.json | pass |  | 980 |  |
| contrast_ratio_lib | 11.json | pass |  | 1164 |  |
| contrast_ratio_lib | 14.json | pass |  | 1174 |  |
| contrast_ratio_lib | 15.json | pass |  | 1174 |  |
| contrast_ratio_lib | 16.json | pass |  | 1174 |  |
| contrast_ratio_lib | 17.json | pass |  | 622 |  |
| contrast_ratio_lib | 18.json | pass |  | 990 |  |
| contrast_ratio_lib | 19.json | pass |  | 1358 |  |
| contrast_ratio_lib | 2.json | pass |  | 1295 |  |
| contrast_ratio_lib | 20.json | pass |  | 637 |  |
| contrast_ratio_lib | 3.json | pass |  | 753 |  |
| contrast_ratio_lib | 4.json | pass |  | 743 |  |
| contrast_ratio_lib | 5.json | pass |  | 990 |  |
| contrast_ratio_lib | 8.json | pass |  | 1348 |  |
| contrast_ratio_lib | 9.json | pass |  | 806 |  |
| crc16_lib | 1.json | pass |  | 361 |  |
| crc16_lib | 2.json | pass |  | 323 |  |
| crc16_lib | 3.json | pass |  | 714 |  |
| dequantize_granule_lib | 1.json | has_ub | ptrArithOOB | 8119 |  |
| dequantize_granule_lib | 2.json | pass |  | 109543 |  |
| div_euclid_lib | 1.json | pass |  | 69 |  |
| div_euclid_lib | 10.json | pass |  | 98 |  |
| div_euclid_lib | 2.json | pass |  | 78 |  |
| div_euclid_lib | 3.json | pass |  | 95 |  |
| div_euclid_lib | 4.json | pass |  | 95 |  |
| div_euclid_lib | 5.json | pass |  | 101 |  |
| div_euclid_lib | 6.json | pass |  | 104 |  |
| div_euclid_lib | 7.json | pass |  | 98 |  |
| div_euclid_lib | 8.json | pass |  | 101 |  |
| div_euclid_lib | 9.json | pass |  | 104 |  |
| encode_quant_lib | 1.json | pass |  | 243 |  |
| encode_quant_lib | 10.json | pass |  | 241 |  |
| encode_quant_lib | 11.json | pass |  | 247 |  |
| encode_quant_lib | 12.json | pass |  | 241 |  |
| encode_quant_lib | 13.json | pass |  | 247 |  |
| encode_quant_lib | 14.json | pass |  | 239 |  |
| encode_quant_lib | 15.json | pass |  | 247 |  |
| encode_quant_lib | 16.json | pass |  | 247 |  |
| encode_quant_lib | 17.json | pass |  | 247 |  |
| encode_quant_lib | 18.json | pass |  | 247 |  |
| encode_quant_lib | 19.json | pass |  | 247 |  |
| encode_quant_lib | 2.json | pass |  | 241 |  |
| encode_quant_lib | 20.json | pass |  | 256 |  |
| encode_quant_lib | 21.json | pass |  | 243 |  |
| encode_quant_lib | 22.json | pass |  | 259 |  |
| encode_quant_lib | 23.json | pass |  | 251 |  |
| encode_quant_lib | 3.json | pass |  | 249 |  |
| encode_quant_lib | 4.json | pass |  | 241 |  |
| encode_quant_lib | 5.json | pass |  | 247 |  |
| encode_quant_lib | 6.json | pass |  | 260 |  |
| encode_quant_lib | 7.json | pass |  | 257 |  |
| encode_quant_lib | 8.json | pass |  | 257 |  |
| encode_quant_lib | 9.json | pass |  | 257 |  |
| flac_validate_lib | 1.json | pass |  | 212 |  |
| flac_validate_lib | 2.json | pass |  | 218 |  |
| flac_validate_lib | 3.json | pass |  | 224 |  |
| flac_validate_lib | 4.json | pass |  | 230 |  |
| flac_validate_lib | 5.json | pass |  | 257 |  |
| flac_validate_lib | 6.json | pass |  | 255 |  |
| flip_horizontal_lib | 1.json | pass |  | 1524 |  |
| flip_horizontal_lib | 2.json | pass |  | 1546 |  |
| flip_horizontal_lib | 3.json | pass |  | 1590 |  |
| flip_horizontal_lib | 4.json | pass |  | 1513 |  |
| flip_horizontal_lib | 5.json | pass |  | 1374 |  |
| float2half_lib | 1.json | rejected | RejectUnsupported(struct or union defined in a block) |  |  |
| float2half_lib | 10.json | rejected | RejectUnsupported(struct or union defined in a block) |  |  |
| float2half_lib | 11.json | rejected | RejectUnsupported(struct or union defined in a block) |  |  |
| float2half_lib | 12.json | rejected | RejectUnsupported(struct or union defined in a block) |  |  |
| float2half_lib | 13.json | rejected | RejectUnsupported(struct or union defined in a block) |  |  |
| float2half_lib | 14.json | rejected | RejectUnsupported(struct or union defined in a block) |  |  |
| float2half_lib | 15.json | rejected | RejectUnsupported(struct or union defined in a block) |  |  |
| float2half_lib | 16.json | rejected | RejectUnsupported(struct or union defined in a block) |  |  |
| float2half_lib | 17.json | rejected | RejectUnsupported(struct or union defined in a block) |  |  |
| float2half_lib | 18.json | rejected | RejectUnsupported(struct or union defined in a block) |  |  |
| float2half_lib | 2.json | rejected | RejectUnsupported(struct or union defined in a block) |  |  |
| float2half_lib | 23.json | rejected | RejectUnsupported(struct or union defined in a block) |  |  |
| float2half_lib | 24.json | rejected | RejectUnsupported(struct or union defined in a block) |  |  |
| float2half_lib | 25.json | rejected | RejectUnsupported(struct or union defined in a block) |  |  |
| float2half_lib | 26.json | rejected | RejectUnsupported(struct or union defined in a block) |  |  |
| float2half_lib | 27.json | rejected | RejectUnsupported(struct or union defined in a block) |  |  |
| float2half_lib | 28.json | rejected | RejectUnsupported(struct or union defined in a block) |  |  |
| float2half_lib | 3.json | rejected | RejectUnsupported(struct or union defined in a block) |  |  |
| float2half_lib | 4.json | rejected | RejectUnsupported(struct or union defined in a block) |  |  |
| float2half_lib | 5.json | rejected | RejectUnsupported(struct or union defined in a block) |  |  |
| float2half_lib | 6.json | rejected | RejectUnsupported(struct or union defined in a block) |  |  |
| float2half_lib | 7.json | rejected | RejectUnsupported(struct or union defined in a block) |  |  |
| float2half_lib | 8.json | rejected | RejectUnsupported(struct or union defined in a block) |  |  |
| float2half_lib | 9.json | rejected | RejectUnsupported(struct or union defined in a block) |  |  |
| gaussian_kernel_lib | 1.json | rejected | RejectUnsupported(math.h's expf) |  |  |
| gaussian_kernel_lib | 2.json | rejected | RejectUnsupported(math.h's expf) |  |  |
| gaussian_kernel_lib | 3.json | rejected | RejectUnsupported(math.h's expf) |  |  |
| gaussian_kernel_lib | 4.json | rejected | RejectUnsupported(math.h's expf) |  |  |
| gaussian_kernel_lib | 5.json | rejected | RejectUnsupported(math.h's expf) |  |  |
| half2float_lib | 1.json | rejected | RejectUnsupported(struct or union defined in a block) |  |  |
| half2float_lib | 2.json | rejected | RejectUnsupported(struct or union defined in a block) |  |  |
| half2float_lib | 3.json | rejected | RejectUnsupported(struct or union defined in a block) |  |  |
| half2float_lib | 4.json | rejected | RejectUnsupported(struct or union defined in a block) |  |  |
| half2float_lib | 5.json | rejected | RejectUnsupported(struct or union defined in a block) |  |  |
| hdr_bitrate_lib | 1.json | pass |  | 119 |  |
| hdr_bitrate_lib | 10.json | pass |  | 119 |  |
| hdr_bitrate_lib | 100.json | pass |  | 119 |  |
| hdr_bitrate_lib | 101.json | has_ub | indexOOB | 77 |  |
| hdr_bitrate_lib | 102.json | pass |  | 119 |  |
| hdr_bitrate_lib | 103.json | pass |  | 119 |  |
| hdr_bitrate_lib | 104.json | pass |  | 119 |  |
| hdr_bitrate_lib | 105.json | pass |  | 119 |  |
| hdr_bitrate_lib | 106.json | pass |  | 119 |  |
| hdr_bitrate_lib | 107.json | pass |  | 119 |  |
| hdr_bitrate_lib | 11.json | pass |  | 119 |  |
| hdr_bitrate_lib | 110.json | has_ub | indexOOB | 77 |  |
| hdr_bitrate_lib | 111.json | has_ub | indexOOB | 77 |  |
| hdr_bitrate_lib | 112.json | has_ub | indexOOB | 77 |  |
| hdr_bitrate_lib | 113.json | has_ub | indexOOB | 77 |  |
| hdr_bitrate_lib | 115.json | has_ub | indexOOB | 77 |  |
| hdr_bitrate_lib | 117.json | has_ub | indexOOB | 77 |  |
| hdr_bitrate_lib | 118.json | pass |  | 119 |  |
| hdr_bitrate_lib | 119.json | has_ub | indexOOB | 77 |  |
| hdr_bitrate_lib | 12.json | pass |  | 119 |  |
| hdr_bitrate_lib | 120.json | pass |  | 119 |  |
| hdr_bitrate_lib | 121.json | pass |  | 119 |  |
| hdr_bitrate_lib | 13.json | pass |  | 119 |  |
| hdr_bitrate_lib | 14.json | pass |  | 119 |  |
| hdr_bitrate_lib | 15.json | pass |  | 119 |  |
| hdr_bitrate_lib | 16.json | has_ub | indexOOB | 77 |  |
| hdr_bitrate_lib | 17.json | pass |  | 119 |  |
| hdr_bitrate_lib | 18.json | pass |  | 119 |  |
| hdr_bitrate_lib | 19.json | pass |  | 119 |  |
| hdr_bitrate_lib | 2.json | pass |  | 119 |  |
| hdr_bitrate_lib | 20.json | pass |  | 119 |  |
| hdr_bitrate_lib | 21.json | pass |  | 119 |  |
| hdr_bitrate_lib | 22.json | pass |  | 119 |  |
| hdr_bitrate_lib | 23.json | pass |  | 119 |  |
| hdr_bitrate_lib | 24.json | pass |  | 119 |  |
| hdr_bitrate_lib | 25.json | pass |  | 119 |  |
| hdr_bitrate_lib | 26.json | pass |  | 119 |  |
| hdr_bitrate_lib | 27.json | pass |  | 119 |  |
| hdr_bitrate_lib | 28.json | pass |  | 119 |  |
| hdr_bitrate_lib | 29.json | pass |  | 119 |  |
| hdr_bitrate_lib | 3.json | pass |  | 119 |  |
| hdr_bitrate_lib | 30.json | pass |  | 119 |  |
| hdr_bitrate_lib | 31.json | pass |  | 119 |  |
| hdr_bitrate_lib | 32.json | has_ub | indexOOB | 77 |  |
| hdr_bitrate_lib | 33.json | pass |  | 119 |  |
| hdr_bitrate_lib | 34.json | pass |  | 119 |  |
| hdr_bitrate_lib | 35.json | pass |  | 119 |  |
| hdr_bitrate_lib | 36.json | pass |  | 119 |  |
| hdr_bitrate_lib | 37.json | pass |  | 119 |  |
| hdr_bitrate_lib | 38.json | pass |  | 119 |  |
| hdr_bitrate_lib | 39.json | pass |  | 119 |  |
| hdr_bitrate_lib | 4.json | pass |  | 119 |  |
| hdr_bitrate_lib | 40.json | pass |  | 119 |  |
| hdr_bitrate_lib | 41.json | pass |  | 119 |  |
| hdr_bitrate_lib | 42.json | pass |  | 119 |  |
| hdr_bitrate_lib | 43.json | pass |  | 119 |  |
| hdr_bitrate_lib | 44.json | pass |  | 119 |  |
| hdr_bitrate_lib | 45.json | pass |  | 119 |  |
| hdr_bitrate_lib | 46.json | pass |  | 119 |  |
| hdr_bitrate_lib | 47.json | pass |  | 119 |  |
| hdr_bitrate_lib | 48.json | has_ub | indexOOB | 77 |  |
| hdr_bitrate_lib | 49.json | pass |  | 119 |  |
| hdr_bitrate_lib | 5.json | pass |  | 119 |  |
| hdr_bitrate_lib | 50.json | pass |  | 119 |  |
| hdr_bitrate_lib | 51.json | pass |  | 119 |  |
| hdr_bitrate_lib | 52.json | pass |  | 119 |  |
| hdr_bitrate_lib | 53.json | pass |  | 119 |  |
| hdr_bitrate_lib | 54.json | pass |  | 119 |  |
| hdr_bitrate_lib | 55.json | pass |  | 119 |  |
| hdr_bitrate_lib | 56.json | pass |  | 119 |  |
| hdr_bitrate_lib | 57.json | pass |  | 119 |  |
| hdr_bitrate_lib | 58.json | pass |  | 119 |  |
| hdr_bitrate_lib | 59.json | pass |  | 119 |  |
| hdr_bitrate_lib | 6.json | pass |  | 119 |  |
| hdr_bitrate_lib | 60.json | pass |  | 119 |  |
| hdr_bitrate_lib | 61.json | pass |  | 119 |  |
| hdr_bitrate_lib | 62.json | pass |  | 119 |  |
| hdr_bitrate_lib | 63.json | pass |  | 119 |  |
| hdr_bitrate_lib | 64.json | has_ub | indexOOB | 77 |  |
| hdr_bitrate_lib | 65.json | pass |  | 119 |  |
| hdr_bitrate_lib | 66.json | pass |  | 119 |  |
| hdr_bitrate_lib | 67.json | pass |  | 119 |  |
| hdr_bitrate_lib | 68.json | pass |  | 119 |  |
| hdr_bitrate_lib | 69.json | pass |  | 119 |  |
| hdr_bitrate_lib | 7.json | pass |  | 119 |  |
| hdr_bitrate_lib | 70.json | pass |  | 119 |  |
| hdr_bitrate_lib | 71.json | pass |  | 119 |  |
| hdr_bitrate_lib | 72.json | pass |  | 119 |  |
| hdr_bitrate_lib | 73.json | pass |  | 119 |  |
| hdr_bitrate_lib | 74.json | pass |  | 119 |  |
| hdr_bitrate_lib | 75.json | pass |  | 119 |  |
| hdr_bitrate_lib | 76.json | pass |  | 119 |  |
| hdr_bitrate_lib | 77.json | pass |  | 119 |  |
| hdr_bitrate_lib | 78.json | pass |  | 119 |  |
| hdr_bitrate_lib | 79.json | pass |  | 119 |  |
| hdr_bitrate_lib | 8.json | pass |  | 119 |  |
| hdr_bitrate_lib | 80.json | has_ub | indexOOB | 77 |  |
| hdr_bitrate_lib | 81.json | pass |  | 119 |  |
| hdr_bitrate_lib | 82.json | pass |  | 119 |  |
| hdr_bitrate_lib | 83.json | pass |  | 119 |  |
| hdr_bitrate_lib | 84.json | pass |  | 119 |  |
| hdr_bitrate_lib | 85.json | pass |  | 119 |  |
| hdr_bitrate_lib | 86.json | pass |  | 119 |  |
| hdr_bitrate_lib | 87.json | pass |  | 119 |  |
| hdr_bitrate_lib | 88.json | pass |  | 119 |  |
| hdr_bitrate_lib | 89.json | pass |  | 119 |  |
| hdr_bitrate_lib | 9.json | pass |  | 119 |  |
| hdr_bitrate_lib | 90.json | pass |  | 119 |  |
| hdr_bitrate_lib | 91.json | pass |  | 119 |  |
| hdr_bitrate_lib | 92.json | pass |  | 119 |  |
| hdr_bitrate_lib | 93.json | pass |  | 119 |  |
| hdr_bitrate_lib | 94.json | pass |  | 119 |  |
| hdr_bitrate_lib | 95.json | pass |  | 119 |  |
| hdr_bitrate_lib | 96.json | has_ub | indexOOB | 77 |  |
| hdr_bitrate_lib | 97.json | pass |  | 119 |  |
| hdr_bitrate_lib | 98.json | pass |  | 119 |  |
| hdr_bitrate_lib | 99.json | pass |  | 119 |  |
| hdr_compare_lib | 1.json | pass |  | 214 |  |
| hdr_compare_lib | 10.json | pass |  | 214 |  |
| hdr_compare_lib | 11.json | pass |  | 214 |  |
| hdr_compare_lib | 12.json | pass |  | 214 |  |
| hdr_compare_lib | 13.json | pass |  | 214 |  |
| hdr_compare_lib | 14.json | pass |  | 214 |  |
| hdr_compare_lib | 15.json | pass |  | 214 |  |
| hdr_compare_lib | 16.json | pass |  | 214 |  |
| hdr_compare_lib | 17.json | pass |  | 214 |  |
| hdr_compare_lib | 18.json | pass |  | 214 |  |
| hdr_compare_lib | 19.json | pass |  | 214 |  |
| hdr_compare_lib | 2.json | pass |  | 214 |  |
| hdr_compare_lib | 20.json | pass |  | 214 |  |
| hdr_compare_lib | 21.json | pass |  | 214 |  |
| hdr_compare_lib | 22.json | pass |  | 214 |  |
| hdr_compare_lib | 23.json | pass |  | 214 |  |
| hdr_compare_lib | 24.json | pass |  | 214 |  |
| hdr_compare_lib | 25.json | pass |  | 214 |  |
| hdr_compare_lib | 26.json | pass |  | 214 |  |
| hdr_compare_lib | 27.json | pass |  | 214 |  |
| hdr_compare_lib | 28.json | pass |  | 214 |  |
| hdr_compare_lib | 29.json | pass |  | 214 |  |
| hdr_compare_lib | 3.json | pass |  | 214 |  |
| hdr_compare_lib | 30.json | pass |  | 214 |  |
| hdr_compare_lib | 4.json | pass |  | 214 |  |
| hdr_compare_lib | 5.json | pass |  | 214 |  |
| hdr_compare_lib | 6.json | pass |  | 214 |  |
| hdr_compare_lib | 7.json | pass |  | 214 |  |
| hdr_compare_lib | 8.json | pass |  | 214 |  |
| hdr_compare_lib | 9.json | pass |  | 214 |  |
| hex2bin_lib | 1.json | pass |  | 403 |  |
| hex2bin_lib | 2.json | pass |  | 662 |  |
| hex2bin_lib | 3.json | pass |  | 788 |  |
| hex2bin_lib | 4.json | pass |  | 1796 |  |
| hex2bin_lib | 5.json | pass |  | 662 |  |
| hsl_to_rgb_lib | 1.json | rejected | RejectUnsupported(math.h's fabsf) |  |  |
| hsl_to_rgb_lib | 10.json | rejected | RejectUnsupported(math.h's fabsf) |  |  |
| hsl_to_rgb_lib | 11.json | rejected | RejectUnsupported(math.h's fabsf) |  |  |
| hsl_to_rgb_lib | 12.json | rejected | RejectUnsupported(math.h's fabsf) |  |  |
| hsl_to_rgb_lib | 13.json | rejected | RejectUnsupported(math.h's fabsf) |  |  |
| hsl_to_rgb_lib | 14.json | rejected | RejectUnsupported(math.h's fabsf) |  |  |
| hsl_to_rgb_lib | 15.json | rejected | RejectUnsupported(math.h's fabsf) |  |  |
| hsl_to_rgb_lib | 16.json | rejected | RejectUnsupported(math.h's fabsf) |  |  |
| hsl_to_rgb_lib | 17.json | rejected | RejectUnsupported(math.h's fabsf) |  |  |
| hsl_to_rgb_lib | 18.json | rejected | RejectUnsupported(math.h's fabsf) |  |  |
| hsl_to_rgb_lib | 19.json | rejected | RejectUnsupported(math.h's fabsf) |  |  |
| hsl_to_rgb_lib | 2.json | rejected | RejectUnsupported(math.h's fabsf) |  |  |
| hsl_to_rgb_lib | 20.json | rejected | RejectUnsupported(math.h's fabsf) |  |  |
| hsl_to_rgb_lib | 21.json | rejected | RejectUnsupported(math.h's fabsf) |  |  |
| hsl_to_rgb_lib | 22.json | rejected | RejectUnsupported(math.h's fabsf) |  |  |
| hsl_to_rgb_lib | 23.json | rejected | RejectUnsupported(math.h's fabsf) |  |  |
| hsl_to_rgb_lib | 24.json | rejected | RejectUnsupported(math.h's fabsf) |  |  |
| hsl_to_rgb_lib | 25.json | rejected | RejectUnsupported(math.h's fabsf) |  |  |
| hsl_to_rgb_lib | 26.json | rejected | RejectUnsupported(math.h's fabsf) |  |  |
| hsl_to_rgb_lib | 27.json | rejected | RejectUnsupported(math.h's fabsf) |  |  |
| hsl_to_rgb_lib | 28.json | rejected | RejectUnsupported(math.h's fabsf) |  |  |
| hsl_to_rgb_lib | 29.json | rejected | RejectUnsupported(math.h's fabsf) |  |  |
| hsl_to_rgb_lib | 3.json | rejected | RejectUnsupported(math.h's fabsf) |  |  |
| hsl_to_rgb_lib | 30.json | rejected | RejectUnsupported(math.h's fabsf) |  |  |
| hsl_to_rgb_lib | 31.json | rejected | RejectUnsupported(math.h's fabsf) |  |  |
| hsl_to_rgb_lib | 32.json | rejected | RejectUnsupported(math.h's fabsf) |  |  |
| hsl_to_rgb_lib | 33.json | rejected | RejectUnsupported(math.h's fabsf) |  |  |
| hsl_to_rgb_lib | 34.json | rejected | RejectUnsupported(math.h's fabsf) |  |  |
| hsl_to_rgb_lib | 35.json | rejected | RejectUnsupported(math.h's fabsf) |  |  |
| hsl_to_rgb_lib | 36.json | rejected | RejectUnsupported(math.h's fabsf) |  |  |
| hsl_to_rgb_lib | 37.json | rejected | RejectUnsupported(math.h's fabsf) |  |  |
| hsl_to_rgb_lib | 38.json | rejected | RejectUnsupported(math.h's fabsf) |  |  |
| hsl_to_rgb_lib | 39.json | rejected | RejectUnsupported(math.h's fabsf) |  |  |
| hsl_to_rgb_lib | 4.json | rejected | RejectUnsupported(math.h's fabsf) |  |  |
| hsl_to_rgb_lib | 40.json | rejected | RejectUnsupported(math.h's fabsf) |  |  |
| hsl_to_rgb_lib | 41.json | rejected | RejectUnsupported(math.h's fabsf) |  |  |
| hsl_to_rgb_lib | 42.json | rejected | RejectUnsupported(math.h's fabsf) |  |  |
| hsl_to_rgb_lib | 43.json | rejected | RejectUnsupported(math.h's fabsf) |  |  |
| hsl_to_rgb_lib | 44.json | rejected | RejectUnsupported(math.h's fabsf) |  |  |
| hsl_to_rgb_lib | 45.json | rejected | RejectUnsupported(math.h's fabsf) |  |  |
| hsl_to_rgb_lib | 46.json | rejected | RejectUnsupported(math.h's fabsf) |  |  |
| hsl_to_rgb_lib | 47.json | rejected | RejectUnsupported(math.h's fabsf) |  |  |
| hsl_to_rgb_lib | 48.json | rejected | RejectUnsupported(math.h's fabsf) |  |  |
| hsl_to_rgb_lib | 49.json | rejected | RejectUnsupported(math.h's fabsf) |  |  |
| hsl_to_rgb_lib | 5.json | rejected | RejectUnsupported(math.h's fabsf) |  |  |
| hsl_to_rgb_lib | 50.json | rejected | RejectUnsupported(math.h's fabsf) |  |  |
| hsl_to_rgb_lib | 51.json | rejected | RejectUnsupported(math.h's fabsf) |  |  |
| hsl_to_rgb_lib | 52.json | rejected | RejectUnsupported(math.h's fabsf) |  |  |
| hsl_to_rgb_lib | 53.json | rejected | RejectUnsupported(math.h's fabsf) |  |  |
| hsl_to_rgb_lib | 54.json | rejected | RejectUnsupported(math.h's fabsf) |  |  |
| hsl_to_rgb_lib | 55.json | rejected | RejectUnsupported(math.h's fabsf) |  |  |
| hsl_to_rgb_lib | 56.json | rejected | RejectUnsupported(math.h's fabsf) |  |  |
| hsl_to_rgb_lib | 57.json | rejected | RejectUnsupported(math.h's fabsf) |  |  |
| hsl_to_rgb_lib | 58.json | rejected | RejectUnsupported(math.h's fabsf) |  |  |
| hsl_to_rgb_lib | 59.json | rejected | RejectUnsupported(math.h's fabsf) |  |  |
| hsl_to_rgb_lib | 6.json | rejected | RejectUnsupported(math.h's fabsf) |  |  |
| hsl_to_rgb_lib | 60.json | rejected | RejectUnsupported(math.h's fabsf) |  |  |
| hsl_to_rgb_lib | 61.json | rejected | RejectUnsupported(math.h's fabsf) |  |  |
| hsl_to_rgb_lib | 62.json | rejected | RejectUnsupported(math.h's fabsf) |  |  |
| hsl_to_rgb_lib | 63.json | rejected | RejectUnsupported(math.h's fabsf) |  |  |
| hsl_to_rgb_lib | 64.json | rejected | RejectUnsupported(math.h's fabsf) |  |  |
| hsl_to_rgb_lib | 65.json | rejected | RejectUnsupported(math.h's fabsf) |  |  |
| hsl_to_rgb_lib | 66.json | rejected | RejectUnsupported(math.h's fabsf) |  |  |
| hsl_to_rgb_lib | 7.json | rejected | RejectUnsupported(math.h's fabsf) |  |  |
| hsl_to_rgb_lib | 8.json | rejected | RejectUnsupported(math.h's fabsf) |  |  |
| hsl_to_rgb_lib | 9.json | rejected | RejectUnsupported(math.h's fabsf) |  |  |
| hsv_to_rgb_lib | 1.json | rejected | RejectUnsupported(math.h's floorf) |  |  |
| hsv_to_rgb_lib | 10.json | rejected | RejectUnsupported(math.h's floorf) |  |  |
| hsv_to_rgb_lib | 11.json | rejected | RejectUnsupported(math.h's floorf) |  |  |
| hsv_to_rgb_lib | 12.json | rejected | RejectUnsupported(math.h's floorf) |  |  |
| hsv_to_rgb_lib | 13.json | rejected | RejectUnsupported(math.h's floorf) |  |  |
| hsv_to_rgb_lib | 14.json | rejected | RejectUnsupported(math.h's floorf) |  |  |
| hsv_to_rgb_lib | 15.json | rejected | RejectUnsupported(math.h's floorf) |  |  |
| hsv_to_rgb_lib | 16.json | rejected | RejectUnsupported(math.h's floorf) |  |  |
| hsv_to_rgb_lib | 17.json | rejected | RejectUnsupported(math.h's floorf) |  |  |
| hsv_to_rgb_lib | 18.json | rejected | RejectUnsupported(math.h's floorf) |  |  |
| hsv_to_rgb_lib | 19.json | rejected | RejectUnsupported(math.h's floorf) |  |  |
| hsv_to_rgb_lib | 2.json | rejected | RejectUnsupported(math.h's floorf) |  |  |
| hsv_to_rgb_lib | 20.json | rejected | RejectUnsupported(math.h's floorf) |  |  |
| hsv_to_rgb_lib | 21.json | rejected | RejectUnsupported(math.h's floorf) |  |  |
| hsv_to_rgb_lib | 22.json | rejected | RejectUnsupported(math.h's floorf) |  |  |
| hsv_to_rgb_lib | 23.json | rejected | RejectUnsupported(math.h's floorf) |  |  |
| hsv_to_rgb_lib | 24.json | rejected | RejectUnsupported(math.h's floorf) |  |  |
| hsv_to_rgb_lib | 25.json | rejected | RejectUnsupported(math.h's floorf) |  |  |
| hsv_to_rgb_lib | 26.json | rejected | RejectUnsupported(math.h's floorf) |  |  |
| hsv_to_rgb_lib | 27.json | rejected | RejectUnsupported(math.h's floorf) |  |  |
| hsv_to_rgb_lib | 28.json | rejected | RejectUnsupported(math.h's floorf) |  |  |
| hsv_to_rgb_lib | 29.json | rejected | RejectUnsupported(math.h's floorf) |  |  |
| hsv_to_rgb_lib | 3.json | rejected | RejectUnsupported(math.h's floorf) |  |  |
| hsv_to_rgb_lib | 30.json | rejected | RejectUnsupported(math.h's floorf) |  |  |
| hsv_to_rgb_lib | 31.json | rejected | RejectUnsupported(math.h's floorf) |  |  |
| hsv_to_rgb_lib | 32.json | rejected | RejectUnsupported(math.h's floorf) |  |  |
| hsv_to_rgb_lib | 33.json | rejected | RejectUnsupported(math.h's floorf) |  |  |
| hsv_to_rgb_lib | 34.json | rejected | RejectUnsupported(math.h's floorf) |  |  |
| hsv_to_rgb_lib | 35.json | rejected | RejectUnsupported(math.h's floorf) |  |  |
| hsv_to_rgb_lib | 36.json | rejected | RejectUnsupported(math.h's floorf) |  |  |
| hsv_to_rgb_lib | 37.json | rejected | RejectUnsupported(math.h's floorf) |  |  |
| hsv_to_rgb_lib | 38.json | rejected | RejectUnsupported(math.h's floorf) |  |  |
| hsv_to_rgb_lib | 39.json | rejected | RejectUnsupported(math.h's floorf) |  |  |
| hsv_to_rgb_lib | 4.json | rejected | RejectUnsupported(math.h's floorf) |  |  |
| hsv_to_rgb_lib | 40.json | rejected | RejectUnsupported(math.h's floorf) |  |  |
| hsv_to_rgb_lib | 41.json | rejected | RejectUnsupported(math.h's floorf) |  |  |
| hsv_to_rgb_lib | 42.json | rejected | RejectUnsupported(math.h's floorf) |  |  |
| hsv_to_rgb_lib | 43.json | rejected | RejectUnsupported(math.h's floorf) |  |  |
| hsv_to_rgb_lib | 44.json | rejected | RejectUnsupported(math.h's floorf) |  |  |
| hsv_to_rgb_lib | 45.json | rejected | RejectUnsupported(math.h's floorf) |  |  |
| hsv_to_rgb_lib | 46.json | rejected | RejectUnsupported(math.h's floorf) |  |  |
| hsv_to_rgb_lib | 47.json | rejected | RejectUnsupported(math.h's floorf) |  |  |
| hsv_to_rgb_lib | 48.json | rejected | RejectUnsupported(math.h's floorf) |  |  |
| hsv_to_rgb_lib | 49.json | rejected | RejectUnsupported(math.h's floorf) |  |  |
| hsv_to_rgb_lib | 5.json | rejected | RejectUnsupported(math.h's floorf) |  |  |
| hsv_to_rgb_lib | 50.json | rejected | RejectUnsupported(math.h's floorf) |  |  |
| hsv_to_rgb_lib | 51.json | rejected | RejectUnsupported(math.h's floorf) |  |  |
| hsv_to_rgb_lib | 52.json | rejected | RejectUnsupported(math.h's floorf) |  |  |
| hsv_to_rgb_lib | 53.json | rejected | RejectUnsupported(math.h's floorf) |  |  |
| hsv_to_rgb_lib | 54.json | rejected | RejectUnsupported(math.h's floorf) |  |  |
| hsv_to_rgb_lib | 55.json | rejected | RejectUnsupported(math.h's floorf) |  |  |
| hsv_to_rgb_lib | 56.json | rejected | RejectUnsupported(math.h's floorf) |  |  |
| hsv_to_rgb_lib | 57.json | rejected | RejectUnsupported(math.h's floorf) |  |  |
| hsv_to_rgb_lib | 58.json | rejected | RejectUnsupported(math.h's floorf) |  |  |
| hsv_to_rgb_lib | 59.json | rejected | RejectUnsupported(math.h's floorf) |  |  |
| hsv_to_rgb_lib | 6.json | rejected | RejectUnsupported(math.h's floorf) |  |  |
| hsv_to_rgb_lib | 60.json | rejected | RejectUnsupported(math.h's floorf) |  |  |
| hsv_to_rgb_lib | 61.json | rejected | RejectUnsupported(math.h's floorf) |  |  |
| hsv_to_rgb_lib | 62.json | rejected | RejectUnsupported(math.h's floorf) |  |  |
| hsv_to_rgb_lib | 63.json | rejected | RejectUnsupported(math.h's floorf) |  |  |
| hsv_to_rgb_lib | 64.json | rejected | RejectUnsupported(math.h's floorf) |  |  |
| hsv_to_rgb_lib | 65.json | rejected | RejectUnsupported(math.h's floorf) |  |  |
| hsv_to_rgb_lib | 66.json | rejected | RejectUnsupported(math.h's floorf) |  |  |
| hsv_to_rgb_lib | 67.json | rejected | RejectUnsupported(math.h's floorf) |  |  |
| hsv_to_rgb_lib | 68.json | rejected | RejectUnsupported(math.h's floorf) |  |  |
| hsv_to_rgb_lib | 69.json | rejected | RejectUnsupported(math.h's floorf) |  |  |
| hsv_to_rgb_lib | 7.json | rejected | RejectUnsupported(math.h's floorf) |  |  |
| hsv_to_rgb_lib | 70.json | rejected | RejectUnsupported(math.h's floorf) |  |  |
| hsv_to_rgb_lib | 71.json | rejected | RejectUnsupported(math.h's floorf) |  |  |
| hsv_to_rgb_lib | 72.json | rejected | RejectUnsupported(math.h's floorf) |  |  |
| hsv_to_rgb_lib | 73.json | rejected | RejectUnsupported(math.h's floorf) |  |  |
| hsv_to_rgb_lib | 74.json | rejected | RejectUnsupported(math.h's floorf) |  |  |
| hsv_to_rgb_lib | 75.json | rejected | RejectUnsupported(math.h's floorf) |  |  |
| hsv_to_rgb_lib | 76.json | rejected | RejectUnsupported(math.h's floorf) |  |  |
| hsv_to_rgb_lib | 77.json | rejected | RejectUnsupported(math.h's floorf) |  |  |
| hsv_to_rgb_lib | 78.json | rejected | RejectUnsupported(math.h's floorf) |  |  |
| hsv_to_rgb_lib | 79.json | rejected | RejectUnsupported(math.h's floorf) |  |  |
| hsv_to_rgb_lib | 8.json | rejected | RejectUnsupported(math.h's floorf) |  |  |
| hsv_to_rgb_lib | 80.json | rejected | RejectUnsupported(math.h's floorf) |  |  |
| hsv_to_rgb_lib | 9.json | rejected | RejectUnsupported(math.h's floorf) |  |  |
| ima_parse_lib | r1.json | rejected | RejectUnsupported(struct or union defined in a block) |  |  |
| ima_parse_lib | r2.json | rejected | RejectUnsupported(struct or union defined in a block) |  |  |
| ima_parse_lib | r3.json | rejected | RejectUnsupported(struct or union defined in a block) |  |  |
| ima_parse_lib | r4.json | rejected | RejectUnsupported(struct or union defined in a block) |  |  |
| ima_parse_lib | r5.json | rejected | RejectUnsupported(struct or union defined in a block) |  |  |
| ldexp_q2_lib | 1.json | pass |  | 139 |  |
| ldexp_q2_lib | 10.json | pass |  | 139 |  |
| ldexp_q2_lib | 11.json | pass |  | 139 |  |
| ldexp_q2_lib | 12.json | pass |  | 139 |  |
| ldexp_q2_lib | 13.json | pass |  | 139 |  |
| ldexp_q2_lib | 14.json | pass |  | 139 |  |
| ldexp_q2_lib | 15.json | pass |  | 139 |  |
| ldexp_q2_lib | 16.json | pass |  | 157 |  |
| ldexp_q2_lib | 17.json | pass |  | 157 |  |
| ldexp_q2_lib | 18.json | pass |  | 157 |  |
| ldexp_q2_lib | 19.json | pass |  | 175 |  |
| ldexp_q2_lib | 2.json | has_ub | shiftOverflow | 90 |  |
| ldexp_q2_lib | 20.json | pass |  | 175 |  |
| ldexp_q2_lib | 21.json | pass |  | 211 |  |
| ldexp_q2_lib | 22.json | pass |  | 283 |  |
| ldexp_q2_lib | 23.json | pass |  | 175 |  |
| ldexp_q2_lib | 24.json | pass |  | 211 |  |
| ldexp_q2_lib | 25.json | pass |  | 193 |  |
| ldexp_q2_lib | 26.json | pass |  | 139 |  |
| ldexp_q2_lib | 27.json | pass |  | 139 |  |
| ldexp_q2_lib | 28.json | pass |  | 139 |  |
| ldexp_q2_lib | 29.json | pass |  | 139 |  |
| ldexp_q2_lib | 3.json | has_ub | shiftOverflow | 90 |  |
| ldexp_q2_lib | 30.json | pass |  | 139 |  |
| ldexp_q2_lib | 31.json | pass |  | 139 |  |
| ldexp_q2_lib | 32.json | pass |  | 139 |  |
| ldexp_q2_lib | 33.json | pass |  | 139 |  |
| ldexp_q2_lib | 34.json | pass |  | 139 |  |
| ldexp_q2_lib | 35.json | pass |  | 139 |  |
| ldexp_q2_lib | 36.json | pass |  | 139 |  |
| ldexp_q2_lib | 37.json | pass |  | 139 |  |
| ldexp_q2_lib | 38.json | pass |  | 157 |  |
| ldexp_q2_lib | 39.json | pass |  | 139 |  |
| ldexp_q2_lib | 4.json | has_ub | shiftOverflow | 90 |  |
| ldexp_q2_lib | 40.json | pass |  | 139 |  |
| ldexp_q2_lib | 41.json | pass |  | 139 |  |
| ldexp_q2_lib | 42.json | pass |  | 139 |  |
| ldexp_q2_lib | 43.json | pass |  | 139 |  |
| ldexp_q2_lib | 44.json | pass |  | 139 |  |
| ldexp_q2_lib | 45.json | pass |  | 139 |  |
| ldexp_q2_lib | 46.json | pass |  | 139 |  |
| ldexp_q2_lib | 47.json | pass |  | 139 |  |
| ldexp_q2_lib | 48.json | pass |  | 139 |  |
| ldexp_q2_lib | 49.json | pass |  | 139 |  |
| ldexp_q2_lib | 5.json | has_ub | shiftOverflow | 90 |  |
| ldexp_q2_lib | 50.json | pass |  | 139 |  |
| ldexp_q2_lib | 51.json | has_ub | shiftOverflow | 90 |  |
| ldexp_q2_lib | 52.json | has_ub | shiftOverflow | 90 |  |
| ldexp_q2_lib | 53.json | out of fuel | at lib.c:8:9 | 1000000 | divergence D1: a loop of 17,895,698 passes, more steps than the fuel |
| ldexp_q2_lib | 54.json | pass |  | 1633 |  |
| ldexp_q2_lib | 55.json | pass |  | 15133 |  |
| ldexp_q2_lib | 59.json | pass |  | 283 |  |
| ldexp_q2_lib | 6.json | pass |  | 139 |  |
| ldexp_q2_lib | 60.json | pass |  | 283 |  |
| ldexp_q2_lib | 61.json | pass |  | 877 |  |
| ldexp_q2_lib | 62.json | pass |  | 157 |  |
| ldexp_q2_lib | 63.json | pass |  | 157 |  |
| ldexp_q2_lib | 64.json | pass |  | 157 |  |
| ldexp_q2_lib | 65.json | pass |  | 157 |  |
| ldexp_q2_lib | 66.json | pass |  | 175 |  |
| ldexp_q2_lib | 67.json | pass |  | 193 |  |
| ldexp_q2_lib | 68.json | pass |  | 157 |  |
| ldexp_q2_lib | 69.json | pass |  | 175 |  |
| ldexp_q2_lib | 7.json | pass |  | 139 |  |
| ldexp_q2_lib | 70.json | pass |  | 139 |  |
| ldexp_q2_lib | 71.json | pass |  | 139 |  |
| ldexp_q2_lib | 8.json | pass |  | 139 |  |
| ldexp_q2_lib | 9.json | pass |  | 139 |  |
| max_size_frame_lib | 1.json | pass |  | 87 |  |
| max_size_frame_lib | 10.json | pass |  | 87 |  |
| max_size_frame_lib | 11.json | pass |  | 87 |  |
| max_size_frame_lib | 12.json | pass |  | 87 |  |
| max_size_frame_lib | 13.json | pass |  | 87 |  |
| max_size_frame_lib | 14.json | pass |  | 87 |  |
| max_size_frame_lib | 15.json | pass |  | 87 |  |
| max_size_frame_lib | 16.json | pass |  | 87 |  |
| max_size_frame_lib | 17.json | pass |  | 87 |  |
| max_size_frame_lib | 18.json | pass |  | 87 |  |
| max_size_frame_lib | 19.json | pass |  | 87 |  |
| max_size_frame_lib | 2.json | pass |  | 87 |  |
| max_size_frame_lib | 20.json | pass |  | 87 |  |
| max_size_frame_lib | 21.json | pass |  | 87 |  |
| max_size_frame_lib | 22.json | pass |  | 87 |  |
| max_size_frame_lib | 23.json | pass |  | 87 |  |
| max_size_frame_lib | 24.json | pass |  | 87 |  |
| max_size_frame_lib | 25.json | pass |  | 87 |  |
| max_size_frame_lib | 26.json | pass |  | 87 |  |
| max_size_frame_lib | 27.json | pass |  | 87 |  |
| max_size_frame_lib | 28.json | pass |  | 87 |  |
| max_size_frame_lib | 29.json | pass |  | 87 |  |
| max_size_frame_lib | 3.json | pass |  | 87 |  |
| max_size_frame_lib | 30.json | pass |  | 87 |  |
| max_size_frame_lib | 31.json | pass |  | 87 |  |
| max_size_frame_lib | 32.json | pass |  | 87 |  |
| max_size_frame_lib | 33.json | pass |  | 87 |  |
| max_size_frame_lib | 34.json | pass |  | 87 |  |
| max_size_frame_lib | 35.json | pass |  | 87 |  |
| max_size_frame_lib | 36.json | pass |  | 87 |  |
| max_size_frame_lib | 37.json | pass |  | 87 |  |
| max_size_frame_lib | 38.json | pass |  | 87 |  |
| max_size_frame_lib | 39.json | pass |  | 87 |  |
| max_size_frame_lib | 4.json | pass |  | 87 |  |
| max_size_frame_lib | 40.json | pass |  | 87 |  |
| max_size_frame_lib | 41.json | pass |  | 87 |  |
| max_size_frame_lib | 42.json | pass |  | 87 |  |
| max_size_frame_lib | 43.json | pass |  | 87 |  |
| max_size_frame_lib | 44.json | pass |  | 87 |  |
| max_size_frame_lib | 45.json | pass |  | 87 |  |
| max_size_frame_lib | 46.json | pass |  | 87 |  |
| max_size_frame_lib | 47.json | pass |  | 87 |  |
| max_size_frame_lib | 48.json | pass |  | 87 |  |
| max_size_frame_lib | 49.json | pass |  | 87 |  |
| max_size_frame_lib | 5.json | pass |  | 87 |  |
| max_size_frame_lib | 50.json | pass |  | 87 |  |
| max_size_frame_lib | 51.json | pass |  | 87 |  |
| max_size_frame_lib | 52.json | pass |  | 87 |  |
| max_size_frame_lib | 53.json | pass |  | 87 |  |
| max_size_frame_lib | 54.json | pass |  | 87 |  |
| max_size_frame_lib | 55.json | pass |  | 87 |  |
| max_size_frame_lib | 56.json | pass |  | 87 |  |
| max_size_frame_lib | 57.json | pass |  | 87 |  |
| max_size_frame_lib | 58.json | pass |  | 87 |  |
| max_size_frame_lib | 59.json | pass |  | 87 |  |
| max_size_frame_lib | 6.json | pass |  | 87 |  |
| max_size_frame_lib | 60.json | pass |  | 87 |  |
| max_size_frame_lib | 61.json | pass |  | 87 |  |
| max_size_frame_lib | 62.json | pass |  | 87 |  |
| max_size_frame_lib | 63.json | pass |  | 87 |  |
| max_size_frame_lib | 64.json | pass |  | 87 |  |
| max_size_frame_lib | 65.json | pass |  | 87 |  |
| max_size_frame_lib | 66.json | pass |  | 87 |  |
| max_size_frame_lib | 67.json | pass |  | 87 |  |
| max_size_frame_lib | 68.json | pass |  | 87 |  |
| max_size_frame_lib | 69.json | pass |  | 87 |  |
| max_size_frame_lib | 7.json | pass |  | 87 |  |
| max_size_frame_lib | 70.json | pass |  | 87 |  |
| max_size_frame_lib | 71.json | pass |  | 87 |  |
| max_size_frame_lib | 72.json | pass |  | 87 |  |
| max_size_frame_lib | 73.json | pass |  | 87 |  |
| max_size_frame_lib | 74.json | pass |  | 87 |  |
| max_size_frame_lib | 75.json | pass |  | 87 |  |
| max_size_frame_lib | 76.json | pass |  | 87 |  |
| max_size_frame_lib | 77.json | pass |  | 87 |  |
| max_size_frame_lib | 78.json | pass |  | 87 |  |
| max_size_frame_lib | 79.json | pass |  | 87 |  |
| max_size_frame_lib | 8.json | pass |  | 87 |  |
| max_size_frame_lib | 80.json | pass |  | 87 |  |
| max_size_frame_lib | 81.json | pass |  | 87 |  |
| max_size_frame_lib | 82.json | pass |  | 87 |  |
| max_size_frame_lib | 83.json | pass |  | 87 |  |
| max_size_frame_lib | 84.json | pass |  | 87 |  |
| max_size_frame_lib | 85.json | pass |  | 87 |  |
| max_size_frame_lib | 9.json | pass |  | 87 |  |
| md5_digest_lib | 1.json | pass |  | 556 |  |
| md5_digest_lib | 2.json | pass |  | 556 |  |
| md5_digest_lib | 3.json | pass |  | 556 |  |
| md5_digest_lib | 4.json | pass |  | 556 |  |
| md5_digest_lib | 5.json | pass |  | 556 |  |
| merge_sort_lib | 1.json | pass |  | 757 |  |
| merge_sort_lib | 2.json | has_ub | nullArg | 99 |  |
| merge_sort_lib | 3.json | pass |  | 702 |  |
| merge_sort_lib | 4.json | pass |  | 768 |  |
| merge_sort_lib | 5.json | pass |  | 3513 |  |
| next_double_lib | 1.json | pass |  | 143 |  |
| next_double_lib | 10.json | pass |  | 143 |  |
| next_double_lib | 11.json | pass |  | 143 |  |
| next_double_lib | 12.json | pass |  | 143 |  |
| next_double_lib | 13.json | pass |  | 143 |  |
| next_double_lib | 14.json | pass |  | 143 |  |
| next_double_lib | 15.json | pass |  | 143 |  |
| next_double_lib | 16.json | pass |  | 143 |  |
| next_double_lib | 17.json | pass |  | 143 |  |
| next_double_lib | 18.json | pass |  | 143 |  |
| next_double_lib | 19.json | pass |  | 143 |  |
| next_double_lib | 2.json | pass |  | 143 |  |
| next_double_lib | 20.json | pass |  | 143 |  |
| next_double_lib | 21.json | pass |  | 143 |  |
| next_double_lib | 22.json | pass |  | 143 |  |
| next_double_lib | 23.json | pass |  | 143 |  |
| next_double_lib | 24.json | pass |  | 143 |  |
| next_double_lib | 25.json | pass |  | 143 |  |
| next_double_lib | 26.json | pass |  | 143 |  |
| next_double_lib | 27.json | pass |  | 143 |  |
| next_double_lib | 28.json | pass |  | 143 |  |
| next_double_lib | 29.json | pass |  | 143 |  |
| next_double_lib | 3.json | pass |  | 143 |  |
| next_double_lib | 30.json | pass |  | 143 |  |
| next_double_lib | 31.json | pass |  | 143 |  |
| next_double_lib | 32.json | pass |  | 143 |  |
| next_double_lib | 33.json | pass |  | 143 |  |
| next_double_lib | 34.json | pass |  | 143 |  |
| next_double_lib | 35.json | pass |  | 143 |  |
| next_double_lib | 36.json | pass |  | 143 |  |
| next_double_lib | 37.json | pass |  | 143 |  |
| next_double_lib | 38.json | pass |  | 143 |  |
| next_double_lib | 39.json | pass |  | 143 |  |
| next_double_lib | 4.json | pass |  | 143 |  |
| next_double_lib | 40.json | pass |  | 143 |  |
| next_double_lib | 41.json | pass |  | 143 |  |
| next_double_lib | 42.json | pass |  | 143 |  |
| next_double_lib | 43.json | pass |  | 143 |  |
| next_double_lib | 44.json | pass |  | 143 |  |
| next_double_lib | 45.json | pass |  | 143 |  |
| next_double_lib | 46.json | pass |  | 143 |  |
| next_double_lib | 47.json | pass |  | 143 |  |
| next_double_lib | 48.json | pass |  | 143 |  |
| next_double_lib | 49.json | pass |  | 143 |  |
| next_double_lib | 5.json | pass |  | 143 |  |
| next_double_lib | 50.json | pass |  | 143 |  |
| next_double_lib | 51.json | pass |  | 143 |  |
| next_double_lib | 52.json | pass |  | 143 |  |
| next_double_lib | 53.json | pass |  | 143 |  |
| next_double_lib | 54.json | pass |  | 143 |  |
| next_double_lib | 55.json | pass |  | 143 |  |
| next_double_lib | 56.json | pass |  | 143 |  |
| next_double_lib | 57.json | pass |  | 143 |  |
| next_double_lib | 58.json | pass |  | 143 |  |
| next_double_lib | 59.json | pass |  | 143 |  |
| next_double_lib | 6.json | pass |  | 143 |  |
| next_double_lib | 60.json | pass |  | 143 |  |
| next_double_lib | 61.json | pass |  | 143 |  |
| next_double_lib | 62.json | pass |  | 143 |  |
| next_double_lib | 63.json | pass |  | 143 |  |
| next_double_lib | 64.json | pass |  | 143 |  |
| next_double_lib | 65.json | pass |  | 143 |  |
| next_double_lib | 66.json | pass |  | 143 |  |
| next_double_lib | 67.json | pass |  | 143 |  |
| next_double_lib | 68.json | pass |  | 143 |  |
| next_double_lib | 69.json | pass |  | 143 |  |
| next_double_lib | 7.json | pass |  | 143 |  |
| next_double_lib | 70.json | pass |  | 143 |  |
| next_double_lib | 71.json | pass |  | 143 |  |
| next_double_lib | 72.json | pass |  | 143 |  |
| next_double_lib | 73.json | pass |  | 143 |  |
| next_double_lib | 74.json | pass |  | 143 |  |
| next_double_lib | 75.json | pass |  | 143 |  |
| next_double_lib | 8.json | pass |  | 143 |  |
| next_double_lib | 9.json | pass |  | 143 |  |
| normalize_lib | 1.json | rejected | RejectUnsupported(math.h's sqrtf) |  |  |
| normalize_lib | 2.json | rejected | RejectUnsupported(math.h's sqrtf) |  |  |
| normalize_lib | 3.json | rejected | RejectUnsupported(math.h's sqrtf) |  |  |
| normalize_lib | 4.json | rejected | RejectUnsupported(math.h's sqrtf) |  |  |
| normalize_lib | 5.json | rejected | RejectUnsupported(math.h's sqrtf) |  |  |
| pow43_lib | 1.json | pass |  | 82 |  |
| pow43_lib | 10.json | pass |  | 82 |  |
| pow43_lib | 11.json | pass |  | 82 |  |
| pow43_lib | 12.json | pass |  | 82 |  |
| pow43_lib | 13.json | pass |  | 82 |  |
| pow43_lib | 14.json | has_ub | indexOOB | 57 |  |
| pow43_lib | 15.json | has_ub | indexOOB | 57 |  |
| pow43_lib | 16.json | pass |  | 90 |  |
| pow43_lib | 17.json | pass |  | 90 |  |
| pow43_lib | 18.json | pass |  | 90 |  |
| pow43_lib | 19.json | pass |  | 90 |  |
| pow43_lib | 2.json | pass |  | 82 |  |
| pow43_lib | 20.json | pass |  | 90 |  |
| pow43_lib | 21.json | pass |  | 90 |  |
| pow43_lib | 22.json | pass |  | 90 |  |
| pow43_lib | 23.json | pass |  | 90 |  |
| pow43_lib | 24.json | pass |  | 90 |  |
| pow43_lib | 25.json | pass |  | 90 |  |
| pow43_lib | 26.json | pass |  | 90 |  |
| pow43_lib | 27.json | pass |  | 90 |  |
| pow43_lib | 28.json | pass |  | 90 |  |
| pow43_lib | 29.json | has_ub | indexOOB | 65 |  |
| pow43_lib | 3.json | pass |  | 82 |  |
| pow43_lib | 30.json | has_ub | indexOOB | 65 |  |
| pow43_lib | 31.json | pass |  | 94 |  |
| pow43_lib | 32.json | pass |  | 94 |  |
| pow43_lib | 33.json | pass |  | 94 |  |
| pow43_lib | 34.json | pass |  | 94 |  |
| pow43_lib | 35.json | pass |  | 94 |  |
| pow43_lib | 36.json | pass |  | 94 |  |
| pow43_lib | 37.json | pass |  | 94 |  |
| pow43_lib | 38.json | pass |  | 94 |  |
| pow43_lib | 39.json | pass |  | 94 |  |
| pow43_lib | 4.json | pass |  | 82 |  |
| pow43_lib | 40.json | pass |  | 94 |  |
| pow43_lib | 41.json | pass |  | 94 |  |
| pow43_lib | 42.json | pass |  | 94 |  |
| pow43_lib | 43.json | pass |  | 94 |  |
| pow43_lib | 44.json | pass |  | 94 |  |
| pow43_lib | 45.json | pass |  | 94 |  |
| pow43_lib | 46.json | pass |  | 90 |  |
| pow43_lib | 47.json | pass |  | 90 |  |
| pow43_lib | 48.json | pass |  | 90 |  |
| pow43_lib | 49.json | pass |  | 90 |  |
| pow43_lib | 5.json | pass |  | 82 |  |
| pow43_lib | 50.json | pass |  | 94 |  |
| pow43_lib | 51.json | pass |  | 94 |  |
| pow43_lib | 52.json | pass |  | 94 |  |
| pow43_lib | 53.json | pass |  | 94 |  |
| pow43_lib | 54.json | pass |  | 94 |  |
| pow43_lib | 55.json | pass |  | 94 |  |
| pow43_lib | 56.json | pass |  | 90 |  |
| pow43_lib | 57.json | pass |  | 90 |  |
| pow43_lib | 58.json | pass |  | 90 |  |
| pow43_lib | 59.json | pass |  | 90 |  |
| pow43_lib | 6.json | pass |  | 82 |  |
| pow43_lib | 60.json | pass |  | 90 |  |
| pow43_lib | 61.json | pass |  | 90 |  |
| pow43_lib | 62.json | pass |  | 90 |  |
| pow43_lib | 63.json | pass |  | 90 |  |
| pow43_lib | 64.json | pass |  | 90 |  |
| pow43_lib | 65.json | pass |  | 90 |  |
| pow43_lib | 66.json | pass |  | 90 |  |
| pow43_lib | 67.json | pass |  | 90 |  |
| pow43_lib | 68.json | pass |  | 90 |  |
| pow43_lib | 69.json | pass |  | 90 |  |
| pow43_lib | 7.json | pass |  | 82 |  |
| pow43_lib | 70.json | pass |  | 90 |  |
| pow43_lib | 71.json | pass |  | 94 |  |
| pow43_lib | 72.json | pass |  | 94 |  |
| pow43_lib | 73.json | pass |  | 94 |  |
| pow43_lib | 74.json | pass |  | 94 |  |
| pow43_lib | 75.json | pass |  | 94 |  |
| pow43_lib | 76.json | pass |  | 90 |  |
| pow43_lib | 77.json | pass |  | 90 |  |
| pow43_lib | 78.json | pass |  | 90 |  |
| pow43_lib | 79.json | pass |  | 94 |  |
| pow43_lib | 8.json | pass |  | 82 |  |
| pow43_lib | 80.json | pass |  | 94 |  |
| pow43_lib | 81.json | has_ub | indexOOB | 57 |  |
| pow43_lib | 82.json | has_ub | indexOOB | 57 |  |
| pow43_lib | 83.json | has_ub | indexOOB | 57 |  |
| pow43_lib | 84.json | has_ub | indexOOB | 65 |  |
| pow43_lib | 85.json | pass |  | 82 |  |
| pow43_lib | 86.json | pass |  | 94 |  |
| pow43_lib | 87.json | pass |  | 90 |  |
| pow43_lib | 88.json | pass |  | 90 |  |
| pow43_lib | 89.json | pass |  | 90 |  |
| pow43_lib | 9.json | pass |  | 82 |  |
| pow43_lib | 90.json | pass |  | 90 |  |
| pow43_lib | 91.json | pass |  | 90 |  |
| premultiply_lib | 1.json | pass |  | 1742 |  |
| premultiply_lib | 2.json | pass |  | 1742 |  |
| premultiply_lib | 3.json | pass |  | 1742 |  |
| premultiply_lib | 4.json | pass |  | 1742 |  |
| premultiply_lib | 5.json | pass |  | 1742 |  |
| read_side_info_lib | c1.json | has_ub | ptrArithOOB | 3216 |  |
| read_side_info_lib | c2.json | pass |  | 12952 |  |
| read_side_info_lib | c3.json | pass |  | 12616 |  |
| read_side_info_lib | c4.json | pass |  | 12976 |  |
| read_side_info_lib | c5.json | pass |  | 12976 |  |
| rev16_lib | 1.json | pass |  | 55 |  |
| rev16_lib | 2.json | pass |  | 55 |  |
| rev16_lib | 3.json | pass |  | 55 |  |
| rev16_lib | 4.json | pass |  | 55 |  |
| rev16_lib | 5.json | pass |  | 55 |  |
| rgb_to_hsv_lib | 1.json | pass |  | 411 |  |
| rgb_to_hsv_lib | 2.json | pass |  | 412 |  |
| rgb_to_hsv_lib | 3.json | pass |  | 412 |  |
| rgb_to_hsv_lib | 4.json | pass |  | 412 |  |
| rgb_to_hsv_lib | 5.json | pass |  | 412 |  |
| synth_pair_lib | 1.json | pass |  | 49224 |  |
| synth_pair_lib | 2.json | pass |  | 49518 |  |
| synth_pair_lib | 3.json | pass |  | 49125 |  |
| tfm_lib | 1.json | rejected | RejectUnsupported(math.h's sqrtf) |  |  |
| tfm_lib | 2.json | rejected | RejectUnsupported(math.h's sqrtf) |  |  |
| tfm_lib | 3.json | rejected | RejectUnsupported(math.h's sqrtf) |  |  |
| tfm_lib | 4.json | rejected | RejectUnsupported(math.h's sqrtf) |  |  |
| tfm_lib | 5.json | rejected | RejectUnsupported(math.h's sqrtf) |  |  |
| to_barycentric_lib | 1.json | pass |  | 561 |  |
| to_barycentric_lib | 2.json | pass |  | 561 |  |
| to_barycentric_lib | 3.json | pass |  | 561 |  |
| to_barycentric_lib | 4.json | pass |  | 561 |  |
| to_barycentric_lib | 5.json | pass |  | 561 |  |
| tritanopia_lib | 1.json | pass |  | 1329 |  |
| tritanopia_lib | 2.json | pass |  | 1329 |  |
| tritanopia_lib | 3.json | has_ub | floatRange | 1109 |  |
| tritanopia_lib | 4.json | pass |  | 1329 |  |
| tritanopia_lib | 5.json | pass |  | 1329 |  |
| update_frame_header_lib | 1.json | pass |  | 303 |  |
| update_frame_header_lib | 2.json | pass |  | 207 |  |
| update_frame_header_lib | 3.json | pass |  | 188 |  |
| update_frame_header_lib | 4.json | pass |  | 192 |  |
| update_frame_header_lib | 5.json | pass |  | 196 |  |
| update_md5_lib | 1.json | has_ub | oobDeref | 167194 |  |
| wcscat_lib | 1.json | pass |  | 123 |  |
| wcscat_lib | 2.json | pass |  | 277 |  |
| wcscat_lib | 3.json | pass |  | 237 |  |
| wcscat_lib | 4.json | pass |  | 963 |  |
| wcscat_lib | 5.json | pass |  | 521 |  |

## UB report

| test case | vector | has_ub | note | trap | J.2 | location |
|---|---|---|---|---|---|---|
| 009_stack_buffer_overflow_lib | test07_overflow_buf2.json | Buffer overflow |  | indexOOB | 49 | driver.c:28:9 |
| 009_stack_buffer_overflow_lib | test09_overflow_int2.json | This test should segfault |  | indexOOB | 49 | driver.c:28:9 |
| 010_integer_overflow_lib | overflow.json | Integer overflow |  | fmtArg | 153 | driver.c:10:5 |
| 011_uninit_char_ptr_lib | bad.json | Program is killed after segmentation fault |  | uninitRead | 11 | driver.c:19:5 |
| 012_uninit_int_ptr_lib | bad.json | Uses an uninitialized pointer |  | uninitRead | 11 | driver.c:16:5 |
| 015_return_stack_buffer_lib | bad.json | Returns buffer allocated on the stack |  | deadPtrUse | 10 | driver.c:10:5 |
| 016_divide_by_zero_float_lib | test04.json | Divides by zero: floating point |  | floatRange | 17 | driver.c:25:9 |
| 019_integer_overflow_char_max_multiply_lib | bad.json | This test exhibits integer overflow in C |  | fmtArg | 153 | driver.c:20:5 |
| 022_stdlib_div_lib | test06.json | Divides by 0 |  | divByZero | 45 | driver.c:10:11 |
| 030_mutable_buffer_overlap_extrahard_lib | test04.json | Overflow |  | rejected: RejectVLA |  |  |
| bitwriter_add_lib | 2.json | shift exponent 100 is too large for 64-bit type 'tflac_uint' |  | shiftOverflow | 51 | lib.c:14:9 |
| bitwriter_add_lib | 4.json | shift exponent 18446744073709551580 is too large for 64-bit type 'tflac_uint' |  | shiftOverflow | 51 | lib.c:8:5 |
| dequantize_granule_lib | 1.json | Applying zero offset to NULL pointer |  | ptrArithOOB | 46 | lib.c:21:15 |
| gaussian_kernel_lib | 3.json | heap-buffer-overflow |  | rejected: RejectUnsupported(math.h's expf) |  |  |
| hdr_bitrate_lib | 101.json | index 15 out of bounds |  | indexOOB | 49 | lib.c:12:5 |
| hdr_bitrate_lib | 110.json | index -1 out of bounds |  | indexOOB | 49 | lib.c:12:5 |
| hdr_bitrate_lib | 111.json | index -1 out of bounds |  | indexOOB | 49 | lib.c:12:5 |
| hdr_bitrate_lib | 112.json | index -1 out of bounds |  | indexOOB | 49 | lib.c:12:5 |
| hdr_bitrate_lib | 113.json | index -1 out of bounds |  | indexOOB | 49 | lib.c:12:5 |
| hdr_bitrate_lib | 115.json | index -1 out of bounds |  | indexOOB | 49 | lib.c:12:5 |
| hdr_bitrate_lib | 117.json | index -1 out of bounds |  | indexOOB | 49 | lib.c:12:5 |
| hdr_bitrate_lib | 119.json | index 15 out of bounds |  | indexOOB | 49 | lib.c:12:5 |
| hdr_bitrate_lib | 16.json | index 15 out of bounds |  | indexOOB | 49 | lib.c:12:5 |
| hdr_bitrate_lib | 32.json | index 15 out of bounds |  | indexOOB | 49 | lib.c:12:5 |
| hdr_bitrate_lib | 48.json | index 15 out of bounds |  | indexOOB | 49 | lib.c:12:5 |
| hdr_bitrate_lib | 64.json | index 15 out of bounds |  | indexOOB | 49 | lib.c:12:5 |
| hdr_bitrate_lib | 80.json | index 15 out of bounds |  | indexOOB | 49 | lib.c:12:5 |
| hdr_bitrate_lib | 96.json | index 15 out of bounds |  | indexOOB | 49 | lib.c:12:5 |
| ldexp_q2_lib | 2.json | shift exponent -1 is negative |  | shiftOverflow | 51 | lib.c:9:9 |
| ldexp_q2_lib | 3.json | shift exponent -3 is negative |  | shiftOverflow | 51 | lib.c:9:9 |
| ldexp_q2_lib | 4.json | shift exponent -25 is negative |  | shiftOverflow | 51 | lib.c:9:9 |
| ldexp_q2_lib | 5.json | shift exponent -13 is negative |  | shiftOverflow | 51 | lib.c:9:9 |
| ldexp_q2_lib | 51.json | shift exponent -250 is negative |  | shiftOverflow | 51 | lib.c:9:9 |
| ldexp_q2_lib | 52.json | shift exponent -536870912 is negative |  | shiftOverflow | 51 | lib.c:9:9 |
| merge_sort_lib | 2.json | Dereferences NULL pointer |  | nullArg | 108 | lib.c:43:5 |
| next_double_lib | 1.json | (not marked) |  | aliasViolation | 37 | lib.c:19:5 |
| next_double_lib | 10.json | (not marked) |  | aliasViolation | 37 | lib.c:19:5 |
| next_double_lib | 11.json | (not marked) |  | aliasViolation | 37 | lib.c:19:5 |
| next_double_lib | 12.json | (not marked) |  | aliasViolation | 37 | lib.c:19:5 |
| next_double_lib | 13.json | (not marked) |  | aliasViolation | 37 | lib.c:19:5 |
| next_double_lib | 14.json | (not marked) |  | aliasViolation | 37 | lib.c:19:5 |
| next_double_lib | 15.json | (not marked) |  | aliasViolation | 37 | lib.c:19:5 |
| next_double_lib | 16.json | (not marked) |  | aliasViolation | 37 | lib.c:19:5 |
| next_double_lib | 17.json | (not marked) |  | aliasViolation | 37 | lib.c:19:5 |
| next_double_lib | 18.json | (not marked) |  | aliasViolation | 37 | lib.c:19:5 |
| next_double_lib | 19.json | (not marked) |  | aliasViolation | 37 | lib.c:19:5 |
| next_double_lib | 2.json | (not marked) |  | aliasViolation | 37 | lib.c:19:5 |
| next_double_lib | 20.json | (not marked) |  | aliasViolation | 37 | lib.c:19:5 |
| next_double_lib | 21.json | (not marked) |  | aliasViolation | 37 | lib.c:19:5 |
| next_double_lib | 22.json | (not marked) |  | aliasViolation | 37 | lib.c:19:5 |
| next_double_lib | 23.json | (not marked) |  | aliasViolation | 37 | lib.c:19:5 |
| next_double_lib | 24.json | (not marked) |  | aliasViolation | 37 | lib.c:19:5 |
| next_double_lib | 25.json | (not marked) |  | aliasViolation | 37 | lib.c:19:5 |
| next_double_lib | 26.json | (not marked) |  | aliasViolation | 37 | lib.c:19:5 |
| next_double_lib | 27.json | (not marked) |  | aliasViolation | 37 | lib.c:19:5 |
| next_double_lib | 28.json | (not marked) |  | aliasViolation | 37 | lib.c:19:5 |
| next_double_lib | 29.json | (not marked) |  | aliasViolation | 37 | lib.c:19:5 |
| next_double_lib | 3.json | (not marked) |  | aliasViolation | 37 | lib.c:19:5 |
| next_double_lib | 30.json | (not marked) |  | aliasViolation | 37 | lib.c:19:5 |
| next_double_lib | 31.json | (not marked) |  | aliasViolation | 37 | lib.c:19:5 |
| next_double_lib | 32.json | (not marked) |  | aliasViolation | 37 | lib.c:19:5 |
| next_double_lib | 33.json | (not marked) |  | aliasViolation | 37 | lib.c:19:5 |
| next_double_lib | 34.json | (not marked) |  | aliasViolation | 37 | lib.c:19:5 |
| next_double_lib | 35.json | (not marked) |  | aliasViolation | 37 | lib.c:19:5 |
| next_double_lib | 36.json | (not marked) |  | aliasViolation | 37 | lib.c:19:5 |
| next_double_lib | 37.json | (not marked) |  | aliasViolation | 37 | lib.c:19:5 |
| next_double_lib | 38.json | (not marked) |  | aliasViolation | 37 | lib.c:19:5 |
| next_double_lib | 39.json | (not marked) |  | aliasViolation | 37 | lib.c:19:5 |
| next_double_lib | 4.json | (not marked) |  | aliasViolation | 37 | lib.c:19:5 |
| next_double_lib | 40.json | (not marked) |  | aliasViolation | 37 | lib.c:19:5 |
| next_double_lib | 41.json | (not marked) |  | aliasViolation | 37 | lib.c:19:5 |
| next_double_lib | 42.json | (not marked) |  | aliasViolation | 37 | lib.c:19:5 |
| next_double_lib | 43.json | (not marked) |  | aliasViolation | 37 | lib.c:19:5 |
| next_double_lib | 44.json | (not marked) |  | aliasViolation | 37 | lib.c:19:5 |
| next_double_lib | 45.json | (not marked) |  | aliasViolation | 37 | lib.c:19:5 |
| next_double_lib | 46.json | (not marked) |  | aliasViolation | 37 | lib.c:19:5 |
| next_double_lib | 47.json | (not marked) |  | aliasViolation | 37 | lib.c:19:5 |
| next_double_lib | 48.json | (not marked) |  | aliasViolation | 37 | lib.c:19:5 |
| next_double_lib | 49.json | (not marked) |  | aliasViolation | 37 | lib.c:19:5 |
| next_double_lib | 5.json | (not marked) |  | aliasViolation | 37 | lib.c:19:5 |
| next_double_lib | 50.json | (not marked) |  | aliasViolation | 37 | lib.c:19:5 |
| next_double_lib | 51.json | (not marked) |  | aliasViolation | 37 | lib.c:19:5 |
| next_double_lib | 52.json | (not marked) |  | aliasViolation | 37 | lib.c:19:5 |
| next_double_lib | 53.json | (not marked) |  | aliasViolation | 37 | lib.c:19:5 |
| next_double_lib | 54.json | (not marked) |  | aliasViolation | 37 | lib.c:19:5 |
| next_double_lib | 55.json | (not marked) |  | aliasViolation | 37 | lib.c:19:5 |
| next_double_lib | 56.json | (not marked) |  | aliasViolation | 37 | lib.c:19:5 |
| next_double_lib | 57.json | (not marked) |  | aliasViolation | 37 | lib.c:19:5 |
| next_double_lib | 58.json | (not marked) |  | aliasViolation | 37 | lib.c:19:5 |
| next_double_lib | 59.json | (not marked) |  | aliasViolation | 37 | lib.c:19:5 |
| next_double_lib | 6.json | (not marked) |  | aliasViolation | 37 | lib.c:19:5 |
| next_double_lib | 60.json | (not marked) |  | aliasViolation | 37 | lib.c:19:5 |
| next_double_lib | 61.json | (not marked) |  | aliasViolation | 37 | lib.c:19:5 |
| next_double_lib | 62.json | (not marked) |  | aliasViolation | 37 | lib.c:19:5 |
| next_double_lib | 63.json | (not marked) |  | aliasViolation | 37 | lib.c:19:5 |
| next_double_lib | 64.json | (not marked) |  | aliasViolation | 37 | lib.c:19:5 |
| next_double_lib | 65.json | (not marked) |  | aliasViolation | 37 | lib.c:19:5 |
| next_double_lib | 66.json | (not marked) |  | aliasViolation | 37 | lib.c:19:5 |
| next_double_lib | 67.json | (not marked) |  | aliasViolation | 37 | lib.c:19:5 |
| next_double_lib | 68.json | (not marked) |  | aliasViolation | 37 | lib.c:19:5 |
| next_double_lib | 69.json | (not marked) |  | aliasViolation | 37 | lib.c:19:5 |
| next_double_lib | 7.json | (not marked) |  | aliasViolation | 37 | lib.c:19:5 |
| next_double_lib | 70.json | (not marked) |  | aliasViolation | 37 | lib.c:19:5 |
| next_double_lib | 71.json | (not marked) |  | aliasViolation | 37 | lib.c:19:5 |
| next_double_lib | 72.json | (not marked) |  | aliasViolation | 37 | lib.c:19:5 |
| next_double_lib | 73.json | (not marked) |  | aliasViolation | 37 | lib.c:19:5 |
| next_double_lib | 74.json | (not marked) |  | aliasViolation | 37 | lib.c:19:5 |
| next_double_lib | 75.json | (not marked) |  | aliasViolation | 37 | lib.c:19:5 |
| next_double_lib | 8.json | (not marked) |  | aliasViolation | 37 | lib.c:19:5 |
| next_double_lib | 9.json | (not marked) |  | aliasViolation | 37 | lib.c:19:5 |
| pow43_lib | 14.json | index -48 out of bounds |  | indexOOB | 49 | lib.c:38:9 |
| pow43_lib | 15.json | index -84 out of bounds |  | indexOOB | 49 | lib.c:38:9 |
| pow43_lib | 29.json | index 272 out of bounds |  | indexOOB | 49 | lib.c:46:5 |
| pow43_lib | 30.json | index 528 out of bounds |  | indexOOB | 49 | lib.c:46:5 |
| pow43_lib | 81.json | index -113 out of bounds |  | indexOOB | 49 | lib.c:38:9 |
| pow43_lib | 82.json | index -184 out of bounds |  | indexOOB | 49 | lib.c:38:9 |
| pow43_lib | 83.json | index -984 out of bounds |  | indexOOB | 49 | lib.c:38:9 |
| pow43_lib | 84.json | index 1579 out of bounds |  | indexOOB | 49 | lib.c:46:5 |
| read_side_info_lib | c1.json | Applying zero offset to NULL pointer |  | ptrArithOOB | 46 | lib.c:6:19 |
| tritanopia_lib | 3.json | -55.5838 is outside the range of representable values of type 'unsigned char' |  | floatRange | 17 | lib.c:29:16 |
| update_md5_lib | 1.json | yes |  | oobDeref | 47 | lib.c:38:9 |

unexplained: 0
