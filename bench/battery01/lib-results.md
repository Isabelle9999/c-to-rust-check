# Battery 01 of the public test corpus: library vectors, natively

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
