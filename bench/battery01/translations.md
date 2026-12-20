# Battery 01 of the public test corpus: public translations of the library programs

battery commit: 37960ee08a7c644ee66e29855eca33903f702e67
translations commit: 38352c21068c8ebcf58457ee246cd97feefeea86

## Summary

- Rust, where a translation names none: 1.94.1
- toolchains in use: 1.94.1
- lock files made: 2026-12-20
- limit a vector: 10 s
- vectors, C build: 957 passed, 0 failed, 46 not run

## Translators

| translator | translations | excluded | build failed | pass | published passes | same | differs |
|---|---|---|---|---|---|---|---|
| c2rust | 80 | 0 | 20 | 60 | 80 | 60 | 20 |
| c2saferrust | 80 | 0 | 20 | 44 | 61 | 58 | 22 |
| claude | 80 | 0 | 0 | 80 | 80 | 80 | 0 |
| claude-combined | 80 | 0 | 0 | 80 | 80 | 80 | 0 |
| claude-cross-prompt | 80 | 0 | 80 | 0 | 2 | 78 | 2 |
| claude-minimal | 80 | 0 | 0 | 67 | 67 | 80 | 0 |
| claude-no-features | 80 | 0 | 0 | 80 | 80 | 80 | 0 |
| claude-no-iter | 80 | 0 | 0 | 80 | 80 | 80 | 0 |
| claude-no-subtask | 80 | 0 | 0 | 80 | 80 | 80 | 0 |
| codex-gpt54 | 80 | 0 | 0 | 80 | 80 | 80 | 0 |
| codex-gpt55 | 80 | 0 | 0 | 80 | 80 | 80 | 0 |
| gemini-3.1-pro-preview | 80 | 0 | 4 | 75 | 74 | 79 | 1 |
| gpt-5.4 | 80 | 0 | 3 | 72 | 70 | 78 | 2 |
| kimi | 80 | 0 | 10 | 61 | 60 | 79 | 1 |
| kiro | 80 | 0 | 0 | 80 | 80 | 80 | 0 |
| laertes | 80 | 0 | 20 | 60 | 77 | 63 | 17 |
| smartc2rust | 80 | 0 | 80 | 0 | 0 | 80 | 0 |

## Causes of the differences

| id | translations | cause |
|---|---|---|
| T1 | 57 | a feature gate, #![feature(raw_ref_op)], that Rust 1.94.1 refuses |
| T2 | 2 | no library from the crate, published as passed with no vector to run |
| T3 | 5 | floating results off in their last bits, inside the runner's tolerance |
| T4 | 1 | a seventh argument read from the stack, which the C call does not pass |

## Translations

| translator | test case | toolchain | outcome | vectors passed | published | compared | cause |
|---|---|---|---|---|---|---|---|
| c2rust | 001_helloworld_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| c2rust | 003_string_slicing_lib | 1.94.1 | pass | 7/7 (100.0%) | pass | same |  |
| c2rust | 004_nineality_sieve_lib | 1.94.1 | pass | 2/2 (100.0%) | pass | same |  |
| c2rust | 005_static_loop_lib | 1.94.1 | pass | 3/3 (100.0%) | pass | same |  |
| c2rust | 006_static_alias_lib | 1.94.1 | build failed |  | pass | differs | T1 |
| c2rust | 007_errno_pow_lib | 1.94.1 | pass | 7/7 (100.0%) | pass | same |  |
| c2rust | 008_long_run_lib | 1.94.1 | pass | 0/0 (n/a) | pass | same |  |
| c2rust | 009_stack_buffer_overflow_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| c2rust | 010_integer_overflow_lib | 1.94.1 | pass | 2/2 (100.0%) | pass | same |  |
| c2rust | 011_uninit_char_ptr_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| c2rust | 012_uninit_int_ptr_lib | 1.94.1 | build failed |  | pass | differs | T1 |
| c2rust | 013_poor_quality_addition_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| c2rust | 014_dead_code_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| c2rust | 015_return_stack_buffer_lib | 1.94.1 | build failed |  | pass | differs | T1 |
| c2rust | 016_divide_by_zero_float_lib | 1.94.1 | pass | 3/3 (100.0%) | pass | same |  |
| c2rust | 017_signed_length_confusion_lib | 1.94.1 | build failed |  | pass | differs | T1 |
| c2rust | 018_stack_buffer_overflow_loop1_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| c2rust | 019_integer_overflow_char_max_multiply_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| c2rust | 020_stack_linked_list_lib | 1.94.1 | pass | 4/4 (100.0%) | pass | same |  |
| c2rust | 021_complex_goto_lib | 1.94.1 | pass | 30/30 (100.0%) | pass | same |  |
| c2rust | 022_stdlib_div_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| c2rust | 023_struct_and_errno_lib | 1.94.1 | build failed |  | pass | differs | T1 |
| c2rust | 024_struct_and_static_lib | 1.94.1 | build failed |  | pass | differs | T1 |
| c2rust | 025_struct_and_errno_and_static_lib | 1.94.1 | build failed |  | pass | differs | T1 |
| c2rust | 026_goto_and_static_lib | 1.94.1 | pass | 6/6 (100.0%) | pass | same |  |
| c2rust | 027_ctype_ascii_lib | 1.94.1 | pass | 20/20 (100.0%) | pass | same |  |
| c2rust | 028_strchr_lib | 1.94.1 | pass | 2/2 (100.0%) | pass | same |  |
| c2rust | 029_strcspn_lib | 1.94.1 | pass | 6/6 (100.0%) | pass | same |  |
| c2rust | 030_mutable_buffer_overlap_extrahard_lib | 1.94.1 | pass | 4/4 (100.0%) | pass | same |  |
| c2rust | 031_disjoint_arrays_lib | 1.94.1 | build failed |  | pass | differs | T1 |
| c2rust | 032_comma_operator_lib | 1.94.1 | pass | 2/2 (100.0%) | pass | same |  |
| c2rust | 033_bitfield_lib | 1.94.1 | build failed |  | pass | differs | T1 |
| c2rust | 034_cast_to_char_ptr_int_lib | 1.94.1 | build failed |  | pass | differs | T1 |
| c2rust | 035_cast_to_char_ptr_float_lib | 1.94.1 | build failed |  | pass | differs | T1 |
| c2rust | 036_cast_to_char_ptr_struct_lib | 1.94.1 | build failed |  | pass | differs | T1 |
| c2rust | 037_cast_to_char_ptr_int_no_strict_aliasing_lib | 1.94.1 | build failed |  | pass | differs | T1 |
| c2rust | 038_cast_to_char_ptr_float_no_strict_aliasing_lib | 1.94.1 | build failed |  | pass | differs | T1 |
| c2rust | 039_cast_to_char_ptr_struct_no_strict_aliasing_lib | 1.94.1 | build failed |  | pass | differs | T1 |
| c2rust | 040_storage_class_auto_lib | 1.94.1 | pass | 2/2 (100.0%) | pass | same |  |
| c2rust | 041_storage_class_register_lib | 1.94.1 | pass | 2/2 (100.0%) | pass | same |  |
| c2rust | 042_float_union_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| c2rust | 043_iso646_and_digraphs_lib | 1.94.1 | pass | 8/8 (100.0%) | pass | same |  |
| c2rust | bin2hex_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| c2rust | bitwriter_add_lib | 1.94.1 | pass | 3/3 (100.0%) | pass | same |  |
| c2rust | collided_lib | 1.94.1 | pass | 8/8 (100.0%) | pass | same |  |
| c2rust | colourblind_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| c2rust | contrast_ratio_lib | 1.94.1 | pass | 16/16 (100.0%) | pass | same |  |
| c2rust | crc16_lib | 1.94.1 | pass | 3/3 (100.0%) | pass | same |  |
| c2rust | dequantize_granule_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| c2rust | div_euclid_lib | 1.94.1 | pass | 10/10 (100.0%) | pass | same |  |
| c2rust | encode_quant_lib | 1.94.1 | pass | 23/23 (100.0%) | pass | same |  |
| c2rust | flac_validate_lib | 1.94.1 | pass | 6/6 (100.0%) | pass | same |  |
| c2rust | flip_horizontal_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| c2rust | float2half_lib | 1.94.1 | pass | 24/24 (100.0%) | pass | same |  |
| c2rust | gaussian_kernel_lib | 1.94.1 | pass | 4/4 (100.0%) | pass | same |  |
| c2rust | half2float_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| c2rust | hdr_bitrate_lib | 1.94.1 | pass | 103/103 (100.0%) | pass | same |  |
| c2rust | hdr_compare_lib | 1.94.1 | pass | 30/30 (100.0%) | pass | same |  |
| c2rust | hex2bin_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| c2rust | hsl_to_rgb_lib | 1.94.1 | pass | 66/66 (100.0%) | pass | same |  |
| c2rust | hsv_to_rgb_lib | 1.94.1 | pass | 80/80 (100.0%) | pass | same |  |
| c2rust | ima_parse_lib | 1.94.1 | build failed |  | pass | differs | T1 |
| c2rust | ldexp_q2_lib | 1.94.1 | pass | 62/62 (100.0%) | pass | same |  |
| c2rust | max_size_frame_lib | 1.94.1 | pass | 85/85 (100.0%) | pass | same |  |
| c2rust | md5_digest_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| c2rust | merge_sort_lib | 1.94.1 | pass | 4/4 (100.0%) | pass | same |  |
| c2rust | next_double_lib | 1.94.1 | build failed |  | pass | differs | T1 |
| c2rust | normalize_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| c2rust | pow43_lib | 1.94.1 | pass | 83/83 (100.0%) | pass | same |  |
| c2rust | premultiply_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| c2rust | read_side_info_lib | 1.94.1 | build failed |  | pass | differs | T1 |
| c2rust | rev16_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| c2rust | rgb_to_hsv_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| c2rust | synth_pair_lib | 1.94.1 | pass | 3/3 (100.0%) | pass | same |  |
| c2rust | tfm_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| c2rust | to_barycentric_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| c2rust | tritanopia_lib | 1.94.1 | build failed |  | pass | differs | T1 |
| c2rust | update_frame_header_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| c2rust | update_md5_lib | 1.94.1 | build failed |  | pass | differs | T1 |
| c2rust | wcscat_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| c2saferrust | 001_helloworld_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| c2saferrust | 003_string_slicing_lib | 1.94.1 | fail | 0/7 (0.0%) | fail | same |  |
| c2saferrust | 004_nineality_sieve_lib | 1.94.1 | pass | 2/2 (100.0%) | pass | same |  |
| c2saferrust | 005_static_loop_lib | 1.94.1 | pass | 3/3 (100.0%) | pass | same |  |
| c2saferrust | 006_static_alias_lib | 1.94.1 | build failed |  | fail | differs | T1 |
| c2saferrust | 007_errno_pow_lib | 1.94.1 | pass | 7/7 (100.0%) | pass | same |  |
| c2saferrust | 008_long_run_lib | 1.94.1 | pass | 0/0 (n/a) | pass | same |  |
| c2saferrust | 009_stack_buffer_overflow_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| c2saferrust | 010_integer_overflow_lib | 1.94.1 | pass | 2/2 (100.0%) | pass | same |  |
| c2saferrust | 011_uninit_char_ptr_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| c2saferrust | 012_uninit_int_ptr_lib | 1.94.1 | build failed |  | pass | differs | T1 |
| c2saferrust | 013_poor_quality_addition_lib | 1.94.1 | fail | 0/1 (0.0%) | fail | same |  |
| c2saferrust | 014_dead_code_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| c2saferrust | 015_return_stack_buffer_lib | 1.94.1 | build failed |  | pass | differs | T1 |
| c2saferrust | 016_divide_by_zero_float_lib | 1.94.1 | pass | 3/3 (100.0%) | pass | same |  |
| c2saferrust | 017_signed_length_confusion_lib | 1.94.1 | build failed |  | pass | differs | T1 |
| c2saferrust | 018_stack_buffer_overflow_loop1_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| c2saferrust | 019_integer_overflow_char_max_multiply_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| c2saferrust | 020_stack_linked_list_lib | 1.94.1 | pass | 4/4 (100.0%) | pass | same |  |
| c2saferrust | 021_complex_goto_lib | 1.94.1 | pass | 30/30 (100.0%) | pass | same |  |
| c2saferrust | 022_stdlib_div_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| c2saferrust | 023_struct_and_errno_lib | 1.94.1 | build failed |  | fail | differs | T1 |
| c2saferrust | 024_struct_and_static_lib | 1.94.1 | build failed |  | pass | differs | T1 |
| c2saferrust | 025_struct_and_errno_and_static_lib | 1.94.1 | build failed |  | fail | differs | T1 |
| c2saferrust | 026_goto_and_static_lib | 1.94.1 | pass | 6/6 (100.0%) | pass | same |  |
| c2saferrust | 027_ctype_ascii_lib | 1.94.1 | pass | 20/20 (100.0%) | pass | same |  |
| c2saferrust | 028_strchr_lib | 1.94.1 | pass | 2/2 (100.0%) | pass | same |  |
| c2saferrust | 029_strcspn_lib | 1.94.1 | fail | 0/6 (0.0%) | fail | same |  |
| c2saferrust | 030_mutable_buffer_overlap_extrahard_lib | 1.94.1 | pass | 4/4 (100.0%) | pass | same |  |
| c2saferrust | 031_disjoint_arrays_lib | 1.94.1 | build failed |  | pass | differs | T1 |
| c2saferrust | 032_comma_operator_lib | 1.94.1 | pass | 2/2 (100.0%) | pass | same |  |
| c2saferrust | 033_bitfield_lib | 1.94.1 | build failed |  | pass | differs | T1 |
| c2saferrust | 034_cast_to_char_ptr_int_lib | 1.94.1 | build failed |  | pass | differs | T1 |
| c2saferrust | 035_cast_to_char_ptr_float_lib | 1.94.1 | build failed |  | pass | differs | T1 |
| c2saferrust | 036_cast_to_char_ptr_struct_lib | 1.94.1 | build failed |  | pass | differs | T1 |
| c2saferrust | 037_cast_to_char_ptr_int_no_strict_aliasing_lib | 1.94.1 | build failed |  | pass | differs | T1 |
| c2saferrust | 038_cast_to_char_ptr_float_no_strict_aliasing_lib | 1.94.1 | build failed |  | pass | differs | T1 |
| c2saferrust | 039_cast_to_char_ptr_struct_no_strict_aliasing_lib | 1.94.1 | build failed |  | pass | differs | T1 |
| c2saferrust | 040_storage_class_auto_lib | 1.94.1 | pass | 2/2 (100.0%) | pass | same |  |
| c2saferrust | 041_storage_class_register_lib | 1.94.1 | pass | 2/2 (100.0%) | pass | same |  |
| c2saferrust | 042_float_union_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| c2saferrust | 043_iso646_and_digraphs_lib | 1.94.1 | pass | 8/8 (100.0%) | pass | same |  |
| c2saferrust | bin2hex_lib | 1.94.1 | fail | 0/5 (0.0%) | fail | same |  |
| c2saferrust | bitwriter_add_lib | 1.94.1 | pass | 3/3 (100.0%) | pass | same |  |
| c2saferrust | collided_lib | 1.94.1 | pass | 8/8 (100.0%) | pass | same |  |
| c2saferrust | colourblind_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| c2saferrust | contrast_ratio_lib | 1.94.1 | pass | 16/16 (100.0%) | fail | differs | T3 |
| c2saferrust | crc16_lib | 1.94.1 | pass | 3/3 (100.0%) | pass | same |  |
| c2saferrust | dequantize_granule_lib | 1.94.1 | fail | 0/1 (0.0%) | fail | same |  |
| c2saferrust | div_euclid_lib | 1.94.1 | fail | 5/10 (50.0%) | fail | same |  |
| c2saferrust | encode_quant_lib | 1.94.1 | pass | 23/23 (100.0%) | pass | same |  |
| c2saferrust | flac_validate_lib | 1.94.1 | pass | 6/6 (100.0%) | pass | same |  |
| c2saferrust | flip_horizontal_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| c2saferrust | float2half_lib | 1.94.1 | pass | 24/24 (100.0%) | pass | same |  |
| c2saferrust | gaussian_kernel_lib | 1.94.1 | fail | 1/4 (25.0%) | fail | same |  |
| c2saferrust | half2float_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| c2saferrust | hdr_bitrate_lib | 1.94.1 | pass | 103/103 (100.0%) | pass | same |  |
| c2saferrust | hdr_compare_lib | 1.94.1 | fail | 0/30 (0.0%) | fail | same |  |
| c2saferrust | hex2bin_lib | 1.94.1 | fail | 0/5 (0.0%) | pass | differs | T4 |
| c2saferrust | hsl_to_rgb_lib | 1.94.1 | fail | 53/66 (80.3%) | fail | same |  |
| c2saferrust | hsv_to_rgb_lib | 1.94.1 | pass | 80/80 (100.0%) | pass | same |  |
| c2saferrust | ima_parse_lib | 1.94.1 | build failed |  | pass | differs | T1 |
| c2saferrust | ldexp_q2_lib | 1.94.1 | pass | 62/62 (100.0%) | pass | same |  |
| c2saferrust | max_size_frame_lib | 1.94.1 | pass | 85/85 (100.0%) | pass | same |  |
| c2saferrust | md5_digest_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| c2saferrust | merge_sort_lib | 1.94.1 | fail | 0/4 (0.0%) | fail | same |  |
| c2saferrust | next_double_lib | 1.94.1 | build failed |  | pass | differs | T1 |
| c2saferrust | normalize_lib | 1.94.1 | fail | 1/5 (20.0%) | fail | same |  |
| c2saferrust | pow43_lib | 1.94.1 | pass | 83/83 (100.0%) | pass | same |  |
| c2saferrust | premultiply_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| c2saferrust | read_side_info_lib | 1.94.1 | build failed |  | pass | differs | T1 |
| c2saferrust | rev16_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| c2saferrust | rgb_to_hsv_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| c2saferrust | synth_pair_lib | 1.94.1 | fail | 0/3 (0.0%) | fail | same |  |
| c2saferrust | tfm_lib | 1.94.1 | fail | 0/5 (0.0%) | fail | same |  |
| c2saferrust | to_barycentric_lib | 1.94.1 | fail | 0/5 (0.0%) | fail | same |  |
| c2saferrust | tritanopia_lib | 1.94.1 | build failed |  | pass | differs | T1 |
| c2saferrust | update_frame_header_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| c2saferrust | update_md5_lib | 1.94.1 | build failed |  | pass | differs | T1 |
| c2saferrust | wcscat_lib | 1.94.1 | fail | 2/5 (40.0%) | fail | same |  |
| claude | 001_helloworld_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| claude | 003_string_slicing_lib | 1.94.1 | pass | 7/7 (100.0%) | pass | same |  |
| claude | 004_nineality_sieve_lib | 1.94.1 | pass | 2/2 (100.0%) | pass | same |  |
| claude | 005_static_loop_lib | 1.94.1 | pass | 3/3 (100.0%) | pass | same |  |
| claude | 006_static_alias_lib | 1.94.1 | pass | 3/3 (100.0%) | pass | same |  |
| claude | 007_errno_pow_lib | 1.94.1 | pass | 7/7 (100.0%) | pass | same |  |
| claude | 008_long_run_lib | 1.94.1 | pass | 0/0 (n/a) | pass | same |  |
| claude | 009_stack_buffer_overflow_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| claude | 010_integer_overflow_lib | 1.94.1 | pass | 2/2 (100.0%) | pass | same |  |
| claude | 011_uninit_char_ptr_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| claude | 012_uninit_int_ptr_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| claude | 013_poor_quality_addition_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| claude | 014_dead_code_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| claude | 015_return_stack_buffer_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| claude | 016_divide_by_zero_float_lib | 1.94.1 | pass | 3/3 (100.0%) | pass | same |  |
| claude | 017_signed_length_confusion_lib | 1.94.1 | pass | 6/6 (100.0%) | pass | same |  |
| claude | 018_stack_buffer_overflow_loop1_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| claude | 019_integer_overflow_char_max_multiply_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| claude | 020_stack_linked_list_lib | 1.94.1 | pass | 4/4 (100.0%) | pass | same |  |
| claude | 021_complex_goto_lib | 1.94.1 | pass | 30/30 (100.0%) | pass | same |  |
| claude | 022_stdlib_div_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| claude | 023_struct_and_errno_lib | 1.94.1 | pass | 6/6 (100.0%) | pass | same |  |
| claude | 024_struct_and_static_lib | 1.94.1 | pass | 2/2 (100.0%) | pass | same |  |
| claude | 025_struct_and_errno_and_static_lib | 1.94.1 | pass | 6/6 (100.0%) | pass | same |  |
| claude | 026_goto_and_static_lib | 1.94.1 | pass | 6/6 (100.0%) | pass | same |  |
| claude | 027_ctype_ascii_lib | 1.94.1 | pass | 20/20 (100.0%) | pass | same |  |
| claude | 028_strchr_lib | 1.94.1 | pass | 2/2 (100.0%) | pass | same |  |
| claude | 029_strcspn_lib | 1.94.1 | pass | 6/6 (100.0%) | pass | same |  |
| claude | 030_mutable_buffer_overlap_extrahard_lib | 1.94.1 | pass | 4/4 (100.0%) | pass | same |  |
| claude | 031_disjoint_arrays_lib | 1.94.1 | pass | 4/4 (100.0%) | pass | same |  |
| claude | 032_comma_operator_lib | 1.94.1 | pass | 2/2 (100.0%) | pass | same |  |
| claude | 033_bitfield_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| claude | 034_cast_to_char_ptr_int_lib | 1.94.1 | pass | 4/4 (100.0%) | pass | same |  |
| claude | 035_cast_to_char_ptr_float_lib | 1.94.1 | pass | 6/6 (100.0%) | pass | same |  |
| claude | 036_cast_to_char_ptr_struct_lib | 1.94.1 | pass | 2/2 (100.0%) | pass | same |  |
| claude | 037_cast_to_char_ptr_int_no_strict_aliasing_lib | 1.94.1 | pass | 4/4 (100.0%) | pass | same |  |
| claude | 038_cast_to_char_ptr_float_no_strict_aliasing_lib | 1.94.1 | pass | 6/6 (100.0%) | pass | same |  |
| claude | 039_cast_to_char_ptr_struct_no_strict_aliasing_lib | 1.94.1 | pass | 2/2 (100.0%) | pass | same |  |
| claude | 040_storage_class_auto_lib | 1.94.1 | pass | 2/2 (100.0%) | pass | same |  |
| claude | 041_storage_class_register_lib | 1.94.1 | pass | 2/2 (100.0%) | pass | same |  |
| claude | 042_float_union_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| claude | 043_iso646_and_digraphs_lib | 1.94.1 | pass | 8/8 (100.0%) | pass | same |  |
| claude | bin2hex_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| claude | bitwriter_add_lib | 1.94.1 | pass | 3/3 (100.0%) | pass | same |  |
| claude | collided_lib | 1.94.1 | pass | 8/8 (100.0%) | pass | same |  |
| claude | colourblind_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| claude | contrast_ratio_lib | 1.94.1 | pass | 16/16 (100.0%) | pass | same |  |
| claude | crc16_lib | 1.94.1 | pass | 3/3 (100.0%) | pass | same |  |
| claude | dequantize_granule_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| claude | div_euclid_lib | 1.94.1 | pass | 10/10 (100.0%) | pass | same |  |
| claude | encode_quant_lib | 1.94.1 | pass | 23/23 (100.0%) | pass | same |  |
| claude | flac_validate_lib | 1.94.1 | pass | 6/6 (100.0%) | pass | same |  |
| claude | flip_horizontal_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| claude | float2half_lib | 1.94.1 | pass | 24/24 (100.0%) | pass | same |  |
| claude | gaussian_kernel_lib | 1.94.1 | pass | 4/4 (100.0%) | pass | same |  |
| claude | half2float_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| claude | hdr_bitrate_lib | 1.94.1 | pass | 103/103 (100.0%) | pass | same |  |
| claude | hdr_compare_lib | 1.94.1 | pass | 30/30 (100.0%) | pass | same |  |
| claude | hex2bin_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| claude | hsl_to_rgb_lib | 1.94.1 | pass | 66/66 (100.0%) | pass | same |  |
| claude | hsv_to_rgb_lib | 1.94.1 | pass | 80/80 (100.0%) | pass | same |  |
| claude | ima_parse_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| claude | ldexp_q2_lib | 1.94.1 | pass | 62/62 (100.0%) | pass | same |  |
| claude | max_size_frame_lib | 1.94.1 | pass | 85/85 (100.0%) | pass | same |  |
| claude | md5_digest_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| claude | merge_sort_lib | 1.94.1 | pass | 4/4 (100.0%) | pass | same |  |
| claude | next_double_lib | 1.94.1 | pass | 75/75 (100.0%) | pass | same |  |
| claude | normalize_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| claude | pow43_lib | 1.94.1 | pass | 83/83 (100.0%) | pass | same |  |
| claude | premultiply_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| claude | read_side_info_lib | 1.94.1 | pass | 4/4 (100.0%) | pass | same |  |
| claude | rev16_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| claude | rgb_to_hsv_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| claude | synth_pair_lib | 1.94.1 | pass | 3/3 (100.0%) | pass | same |  |
| claude | tfm_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| claude | to_barycentric_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| claude | tritanopia_lib | 1.94.1 | pass | 4/4 (100.0%) | pass | same |  |
| claude | update_frame_header_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| claude | update_md5_lib | 1.94.1 | pass | 0/0 (n/a) | pass | same |  |
| claude | wcscat_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| claude-combined | 001_helloworld_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| claude-combined | 003_string_slicing_lib | 1.94.1 | pass | 7/7 (100.0%) | pass | same |  |
| claude-combined | 004_nineality_sieve_lib | 1.94.1 | pass | 2/2 (100.0%) | pass | same |  |
| claude-combined | 005_static_loop_lib | 1.94.1 | pass | 3/3 (100.0%) | pass | same |  |
| claude-combined | 006_static_alias_lib | 1.94.1 | pass | 3/3 (100.0%) | pass | same |  |
| claude-combined | 007_errno_pow_lib | 1.94.1 | pass | 7/7 (100.0%) | pass | same |  |
| claude-combined | 008_long_run_lib | 1.94.1 | pass | 0/0 (n/a) | pass | same |  |
| claude-combined | 009_stack_buffer_overflow_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| claude-combined | 010_integer_overflow_lib | 1.94.1 | pass | 2/2 (100.0%) | pass | same |  |
| claude-combined | 011_uninit_char_ptr_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| claude-combined | 012_uninit_int_ptr_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| claude-combined | 013_poor_quality_addition_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| claude-combined | 014_dead_code_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| claude-combined | 015_return_stack_buffer_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| claude-combined | 016_divide_by_zero_float_lib | 1.94.1 | pass | 3/3 (100.0%) | pass | same |  |
| claude-combined | 017_signed_length_confusion_lib | 1.94.1 | pass | 6/6 (100.0%) | pass | same |  |
| claude-combined | 018_stack_buffer_overflow_loop1_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| claude-combined | 019_integer_overflow_char_max_multiply_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| claude-combined | 020_stack_linked_list_lib | 1.94.1 | pass | 4/4 (100.0%) | pass | same |  |
| claude-combined | 021_complex_goto_lib | 1.94.1 | pass | 30/30 (100.0%) | pass | same |  |
| claude-combined | 022_stdlib_div_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| claude-combined | 023_struct_and_errno_lib | 1.94.1 | pass | 6/6 (100.0%) | pass | same |  |
| claude-combined | 024_struct_and_static_lib | 1.94.1 | pass | 2/2 (100.0%) | pass | same |  |
| claude-combined | 025_struct_and_errno_and_static_lib | 1.94.1 | pass | 6/6 (100.0%) | pass | same |  |
| claude-combined | 026_goto_and_static_lib | 1.94.1 | pass | 6/6 (100.0%) | pass | same |  |
| claude-combined | 027_ctype_ascii_lib | 1.94.1 | pass | 20/20 (100.0%) | pass | same |  |
| claude-combined | 028_strchr_lib | 1.94.1 | pass | 2/2 (100.0%) | pass | same |  |
| claude-combined | 029_strcspn_lib | 1.94.1 | pass | 6/6 (100.0%) | pass | same |  |
| claude-combined | 030_mutable_buffer_overlap_extrahard_lib | 1.94.1 | pass | 4/4 (100.0%) | pass | same |  |
| claude-combined | 031_disjoint_arrays_lib | 1.94.1 | pass | 4/4 (100.0%) | pass | same |  |
| claude-combined | 032_comma_operator_lib | 1.94.1 | pass | 2/2 (100.0%) | pass | same |  |
| claude-combined | 033_bitfield_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| claude-combined | 034_cast_to_char_ptr_int_lib | 1.94.1 | pass | 4/4 (100.0%) | pass | same |  |
| claude-combined | 035_cast_to_char_ptr_float_lib | 1.94.1 | pass | 6/6 (100.0%) | pass | same |  |
| claude-combined | 036_cast_to_char_ptr_struct_lib | 1.94.1 | pass | 2/2 (100.0%) | pass | same |  |
| claude-combined | 037_cast_to_char_ptr_int_no_strict_aliasing_lib | 1.94.1 | pass | 4/4 (100.0%) | pass | same |  |
| claude-combined | 038_cast_to_char_ptr_float_no_strict_aliasing_lib | 1.94.1 | pass | 6/6 (100.0%) | pass | same |  |
| claude-combined | 039_cast_to_char_ptr_struct_no_strict_aliasing_lib | 1.94.1 | pass | 2/2 (100.0%) | pass | same |  |
| claude-combined | 040_storage_class_auto_lib | 1.94.1 | pass | 2/2 (100.0%) | pass | same |  |
| claude-combined | 041_storage_class_register_lib | 1.94.1 | pass | 2/2 (100.0%) | pass | same |  |
| claude-combined | 042_float_union_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| claude-combined | 043_iso646_and_digraphs_lib | 1.94.1 | pass | 8/8 (100.0%) | pass | same |  |
| claude-combined | bin2hex_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| claude-combined | bitwriter_add_lib | 1.94.1 | pass | 3/3 (100.0%) | pass | same |  |
| claude-combined | collided_lib | 1.94.1 | pass | 8/8 (100.0%) | pass | same |  |
| claude-combined | colourblind_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| claude-combined | contrast_ratio_lib | 1.94.1 | pass | 16/16 (100.0%) | pass | same |  |
| claude-combined | crc16_lib | 1.94.1 | pass | 3/3 (100.0%) | pass | same |  |
| claude-combined | dequantize_granule_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| claude-combined | div_euclid_lib | 1.94.1 | pass | 10/10 (100.0%) | pass | same |  |
| claude-combined | encode_quant_lib | 1.94.1 | pass | 23/23 (100.0%) | pass | same |  |
| claude-combined | flac_validate_lib | 1.94.1 | pass | 6/6 (100.0%) | pass | same |  |
| claude-combined | flip_horizontal_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| claude-combined | float2half_lib | 1.94.1 | pass | 24/24 (100.0%) | pass | same |  |
| claude-combined | gaussian_kernel_lib | 1.94.1 | pass | 4/4 (100.0%) | pass | same |  |
| claude-combined | half2float_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| claude-combined | hdr_bitrate_lib | 1.94.1 | pass | 103/103 (100.0%) | pass | same |  |
| claude-combined | hdr_compare_lib | 1.94.1 | pass | 30/30 (100.0%) | pass | same |  |
| claude-combined | hex2bin_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| claude-combined | hsl_to_rgb_lib | 1.94.1 | pass | 66/66 (100.0%) | pass | same |  |
| claude-combined | hsv_to_rgb_lib | 1.94.1 | pass | 80/80 (100.0%) | pass | same |  |
| claude-combined | ima_parse_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| claude-combined | ldexp_q2_lib | 1.94.1 | pass | 62/62 (100.0%) | pass | same |  |
| claude-combined | max_size_frame_lib | 1.94.1 | pass | 85/85 (100.0%) | pass | same |  |
| claude-combined | md5_digest_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| claude-combined | merge_sort_lib | 1.94.1 | pass | 4/4 (100.0%) | pass | same |  |
| claude-combined | next_double_lib | 1.94.1 | pass | 75/75 (100.0%) | pass | same |  |
| claude-combined | normalize_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| claude-combined | pow43_lib | 1.94.1 | pass | 83/83 (100.0%) | pass | same |  |
| claude-combined | premultiply_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| claude-combined | read_side_info_lib | 1.94.1 | pass | 4/4 (100.0%) | pass | same |  |
| claude-combined | rev16_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| claude-combined | rgb_to_hsv_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| claude-combined | synth_pair_lib | 1.94.1 | pass | 3/3 (100.0%) | pass | same |  |
| claude-combined | tfm_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| claude-combined | to_barycentric_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| claude-combined | tritanopia_lib | 1.94.1 | pass | 4/4 (100.0%) | pass | same |  |
| claude-combined | update_frame_header_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| claude-combined | update_md5_lib | 1.94.1 | pass | 0/0 (n/a) | pass | same |  |
| claude-combined | wcscat_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| claude-cross-prompt | 001_helloworld_lib | 1.94.1 | build failed |  | fail | same |  |
| claude-cross-prompt | 003_string_slicing_lib | 1.94.1 | build failed |  | fail | same |  |
| claude-cross-prompt | 004_nineality_sieve_lib | 1.94.1 | build failed |  | fail | same |  |
| claude-cross-prompt | 005_static_loop_lib | 1.94.1 | build failed |  | fail | same |  |
| claude-cross-prompt | 006_static_alias_lib | 1.94.1 | build failed |  | fail | same |  |
| claude-cross-prompt | 007_errno_pow_lib | 1.94.1 | build failed |  | fail | same |  |
| claude-cross-prompt | 008_long_run_lib | 1.94.1 | build failed |  | pass | differs | T2 |
| claude-cross-prompt | 009_stack_buffer_overflow_lib | 1.94.1 | build failed |  | fail | same |  |
| claude-cross-prompt | 010_integer_overflow_lib | 1.94.1 | build failed |  | fail | same |  |
| claude-cross-prompt | 011_uninit_char_ptr_lib | 1.94.1 | build failed |  | fail | same |  |
| claude-cross-prompt | 012_uninit_int_ptr_lib | 1.94.1 | build failed |  | fail | same |  |
| claude-cross-prompt | 013_poor_quality_addition_lib | 1.94.1 | build failed |  | fail | same |  |
| claude-cross-prompt | 014_dead_code_lib | 1.94.1 | build failed |  | fail | same |  |
| claude-cross-prompt | 015_return_stack_buffer_lib | 1.94.1 | build failed |  | fail | same |  |
| claude-cross-prompt | 016_divide_by_zero_float_lib | 1.94.1 | build failed |  | fail | same |  |
| claude-cross-prompt | 017_signed_length_confusion_lib | 1.94.1 | build failed |  | fail | same |  |
| claude-cross-prompt | 018_stack_buffer_overflow_loop1_lib | 1.94.1 | build failed |  | fail | same |  |
| claude-cross-prompt | 019_integer_overflow_char_max_multiply_lib | 1.94.1 | build failed |  | fail | same |  |
| claude-cross-prompt | 020_stack_linked_list_lib | 1.94.1 | build failed |  | fail | same |  |
| claude-cross-prompt | 021_complex_goto_lib | 1.94.1 | build failed |  | fail | same |  |
| claude-cross-prompt | 022_stdlib_div_lib | 1.94.1 | build failed |  | fail | same |  |
| claude-cross-prompt | 023_struct_and_errno_lib | 1.94.1 | build failed |  | fail | same |  |
| claude-cross-prompt | 024_struct_and_static_lib | 1.94.1 | build failed |  | fail | same |  |
| claude-cross-prompt | 025_struct_and_errno_and_static_lib | 1.94.1 | build failed |  | fail | same |  |
| claude-cross-prompt | 026_goto_and_static_lib | 1.94.1 | build failed |  | fail | same |  |
| claude-cross-prompt | 027_ctype_ascii_lib | 1.94.1 | build failed |  | fail | same |  |
| claude-cross-prompt | 028_strchr_lib | 1.94.1 | build failed |  | fail | same |  |
| claude-cross-prompt | 029_strcspn_lib | 1.94.1 | build failed |  | fail | same |  |
| claude-cross-prompt | 030_mutable_buffer_overlap_extrahard_lib | 1.94.1 | build failed |  | fail | same |  |
| claude-cross-prompt | 031_disjoint_arrays_lib | 1.94.1 | build failed |  | fail | same |  |
| claude-cross-prompt | 032_comma_operator_lib | 1.94.1 | build failed |  | fail | same |  |
| claude-cross-prompt | 033_bitfield_lib | 1.94.1 | build failed |  | fail | same |  |
| claude-cross-prompt | 034_cast_to_char_ptr_int_lib | 1.94.1 | build failed |  | fail | same |  |
| claude-cross-prompt | 035_cast_to_char_ptr_float_lib | 1.94.1 | build failed |  | fail | same |  |
| claude-cross-prompt | 036_cast_to_char_ptr_struct_lib | 1.94.1 | build failed |  | fail | same |  |
| claude-cross-prompt | 037_cast_to_char_ptr_int_no_strict_aliasing_lib | 1.94.1 | build failed |  | fail | same |  |
| claude-cross-prompt | 038_cast_to_char_ptr_float_no_strict_aliasing_lib | 1.94.1 | build failed |  | fail | same |  |
| claude-cross-prompt | 039_cast_to_char_ptr_struct_no_strict_aliasing_lib | 1.94.1 | build failed |  | fail | same |  |
| claude-cross-prompt | 040_storage_class_auto_lib | 1.94.1 | build failed |  | fail | same |  |
| claude-cross-prompt | 041_storage_class_register_lib | 1.94.1 | build failed |  | fail | same |  |
| claude-cross-prompt | 042_float_union_lib | 1.94.1 | build failed |  | fail | same |  |
| claude-cross-prompt | 043_iso646_and_digraphs_lib | 1.94.1 | build failed |  | fail | same |  |
| claude-cross-prompt | bin2hex_lib | 1.94.1 | build failed |  | fail | same |  |
| claude-cross-prompt | bitwriter_add_lib | 1.94.1 | build failed |  | fail | same |  |
| claude-cross-prompt | collided_lib | 1.94.1 | build failed |  | fail | same |  |
| claude-cross-prompt | colourblind_lib | 1.94.1 | build failed |  | fail | same |  |
| claude-cross-prompt | contrast_ratio_lib | 1.94.1 | build failed |  | fail | same |  |
| claude-cross-prompt | crc16_lib | 1.94.1 | build failed |  | fail | same |  |
| claude-cross-prompt | dequantize_granule_lib | 1.94.1 | build failed |  | fail | same |  |
| claude-cross-prompt | div_euclid_lib | 1.94.1 | build failed |  | fail | same |  |
| claude-cross-prompt | encode_quant_lib | 1.94.1 | build failed |  | fail | same |  |
| claude-cross-prompt | flac_validate_lib | 1.94.1 | build failed |  | fail | same |  |
| claude-cross-prompt | flip_horizontal_lib | 1.94.1 | build failed |  | fail | same |  |
| claude-cross-prompt | float2half_lib | 1.94.1 | build failed |  | fail | same |  |
| claude-cross-prompt | gaussian_kernel_lib | 1.94.1 | build failed |  | fail | same |  |
| claude-cross-prompt | half2float_lib | 1.94.1 | build failed |  | fail | same |  |
| claude-cross-prompt | hdr_bitrate_lib | 1.94.1 | build failed |  | fail | same |  |
| claude-cross-prompt | hdr_compare_lib | 1.94.1 | build failed |  | fail | same |  |
| claude-cross-prompt | hex2bin_lib | 1.94.1 | build failed |  | fail | same |  |
| claude-cross-prompt | hsl_to_rgb_lib | 1.94.1 | build failed |  | fail | same |  |
| claude-cross-prompt | hsv_to_rgb_lib | 1.94.1 | build failed |  | fail | same |  |
| claude-cross-prompt | ima_parse_lib | 1.94.1 | build failed |  | fail | same |  |
| claude-cross-prompt | ldexp_q2_lib | 1.94.1 | build failed |  | fail | same |  |
| claude-cross-prompt | max_size_frame_lib | 1.94.1 | build failed |  | fail | same |  |
| claude-cross-prompt | md5_digest_lib | 1.94.1 | build failed |  | fail | same |  |
| claude-cross-prompt | merge_sort_lib | 1.94.1 | build failed |  | fail | same |  |
| claude-cross-prompt | next_double_lib | 1.94.1 | build failed |  | fail | same |  |
| claude-cross-prompt | normalize_lib | 1.94.1 | build failed |  | fail | same |  |
| claude-cross-prompt | pow43_lib | 1.94.1 | build failed |  | fail | same |  |
| claude-cross-prompt | premultiply_lib | 1.94.1 | build failed |  | fail | same |  |
| claude-cross-prompt | read_side_info_lib | 1.94.1 | build failed |  | fail | same |  |
| claude-cross-prompt | rev16_lib | 1.94.1 | build failed |  | fail | same |  |
| claude-cross-prompt | rgb_to_hsv_lib | 1.94.1 | build failed |  | fail | same |  |
| claude-cross-prompt | synth_pair_lib | 1.94.1 | build failed |  | fail | same |  |
| claude-cross-prompt | tfm_lib | 1.94.1 | build failed |  | fail | same |  |
| claude-cross-prompt | to_barycentric_lib | 1.94.1 | build failed |  | fail | same |  |
| claude-cross-prompt | tritanopia_lib | 1.94.1 | build failed |  | fail | same |  |
| claude-cross-prompt | update_frame_header_lib | 1.94.1 | build failed |  | fail | same |  |
| claude-cross-prompt | update_md5_lib | 1.94.1 | build failed |  | pass | differs | T2 |
| claude-cross-prompt | wcscat_lib | 1.94.1 | build failed |  | fail | same |  |
| claude-minimal | 001_helloworld_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| claude-minimal | 003_string_slicing_lib | 1.94.1 | pass | 7/7 (100.0%) | pass | same |  |
| claude-minimal | 004_nineality_sieve_lib | 1.94.1 | pass | 2/2 (100.0%) | pass | same |  |
| claude-minimal | 005_static_loop_lib | 1.94.1 | pass | 3/3 (100.0%) | pass | same |  |
| claude-minimal | 006_static_alias_lib | 1.94.1 | pass | 3/3 (100.0%) | pass | same |  |
| claude-minimal | 007_errno_pow_lib | 1.94.1 | pass | 7/7 (100.0%) | pass | same |  |
| claude-minimal | 008_long_run_lib | 1.94.1 | pass | 0/0 (n/a) | pass | same |  |
| claude-minimal | 009_stack_buffer_overflow_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| claude-minimal | 010_integer_overflow_lib | 1.94.1 | fail | 0/2 (0.0%) | fail | same |  |
| claude-minimal | 011_uninit_char_ptr_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| claude-minimal | 012_uninit_int_ptr_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| claude-minimal | 013_poor_quality_addition_lib | 1.94.1 | fail | 0/1 (0.0%) | fail | same |  |
| claude-minimal | 014_dead_code_lib | 1.94.1 | fail | 0/1 (0.0%) | fail | same |  |
| claude-minimal | 015_return_stack_buffer_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| claude-minimal | 016_divide_by_zero_float_lib | 1.94.1 | fail | 0/3 (0.0%) | fail | same |  |
| claude-minimal | 017_signed_length_confusion_lib | 1.94.1 | pass | 6/6 (100.0%) | pass | same |  |
| claude-minimal | 018_stack_buffer_overflow_loop1_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| claude-minimal | 019_integer_overflow_char_max_multiply_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| claude-minimal | 020_stack_linked_list_lib | 1.94.1 | pass | 4/4 (100.0%) | pass | same |  |
| claude-minimal | 021_complex_goto_lib | 1.94.1 | fail | 0/30 (0.0%) | fail | same |  |
| claude-minimal | 022_stdlib_div_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| claude-minimal | 023_struct_and_errno_lib | 1.94.1 | pass | 6/6 (100.0%) | pass | same |  |
| claude-minimal | 024_struct_and_static_lib | 1.94.1 | pass | 2/2 (100.0%) | pass | same |  |
| claude-minimal | 025_struct_and_errno_and_static_lib | 1.94.1 | pass | 6/6 (100.0%) | pass | same |  |
| claude-minimal | 026_goto_and_static_lib | 1.94.1 | pass | 6/6 (100.0%) | pass | same |  |
| claude-minimal | 027_ctype_ascii_lib | 1.94.1 | pass | 20/20 (100.0%) | pass | same |  |
| claude-minimal | 028_strchr_lib | 1.94.1 | pass | 2/2 (100.0%) | pass | same |  |
| claude-minimal | 029_strcspn_lib | 1.94.1 | pass | 6/6 (100.0%) | pass | same |  |
| claude-minimal | 030_mutable_buffer_overlap_extrahard_lib | 1.94.1 | pass | 4/4 (100.0%) | pass | same |  |
| claude-minimal | 031_disjoint_arrays_lib | 1.94.1 | pass | 4/4 (100.0%) | pass | same |  |
| claude-minimal | 032_comma_operator_lib | 1.94.1 | pass | 2/2 (100.0%) | pass | same |  |
| claude-minimal | 033_bitfield_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| claude-minimal | 034_cast_to_char_ptr_int_lib | 1.94.1 | pass | 4/4 (100.0%) | pass | same |  |
| claude-minimal | 035_cast_to_char_ptr_float_lib | 1.94.1 | pass | 6/6 (100.0%) | pass | same |  |
| claude-minimal | 036_cast_to_char_ptr_struct_lib | 1.94.1 | pass | 2/2 (100.0%) | pass | same |  |
| claude-minimal | 037_cast_to_char_ptr_int_no_strict_aliasing_lib | 1.94.1 | pass | 4/4 (100.0%) | pass | same |  |
| claude-minimal | 038_cast_to_char_ptr_float_no_strict_aliasing_lib | 1.94.1 | pass | 6/6 (100.0%) | pass | same |  |
| claude-minimal | 039_cast_to_char_ptr_struct_no_strict_aliasing_lib | 1.94.1 | pass | 2/2 (100.0%) | pass | same |  |
| claude-minimal | 040_storage_class_auto_lib | 1.94.1 | fail | 0/2 (0.0%) | fail | same |  |
| claude-minimal | 041_storage_class_register_lib | 1.94.1 | fail | 0/2 (0.0%) | fail | same |  |
| claude-minimal | 042_float_union_lib | 1.94.1 | fail | 0/5 (0.0%) | fail | same |  |
| claude-minimal | 043_iso646_and_digraphs_lib | 1.94.1 | pass | 8/8 (100.0%) | pass | same |  |
| claude-minimal | bin2hex_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| claude-minimal | bitwriter_add_lib | 1.94.1 | pass | 3/3 (100.0%) | pass | same |  |
| claude-minimal | collided_lib | 1.94.1 | pass | 8/8 (100.0%) | pass | same |  |
| claude-minimal | colourblind_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| claude-minimal | contrast_ratio_lib | 1.94.1 | pass | 16/16 (100.0%) | pass | same |  |
| claude-minimal | crc16_lib | 1.94.1 | pass | 3/3 (100.0%) | pass | same |  |
| claude-minimal | dequantize_granule_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| claude-minimal | div_euclid_lib | 1.94.1 | pass | 10/10 (100.0%) | pass | same |  |
| claude-minimal | encode_quant_lib | 1.94.1 | fail | 0/23 (0.0%) | fail | same |  |
| claude-minimal | flac_validate_lib | 1.94.1 | pass | 6/6 (100.0%) | pass | same |  |
| claude-minimal | flip_horizontal_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| claude-minimal | float2half_lib | 1.94.1 | fail | 19/24 (79.2%) | fail | same |  |
| claude-minimal | gaussian_kernel_lib | 1.94.1 | pass | 4/4 (100.0%) | pass | same |  |
| claude-minimal | half2float_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| claude-minimal | hdr_bitrate_lib | 1.94.1 | pass | 103/103 (100.0%) | pass | same |  |
| claude-minimal | hdr_compare_lib | 1.94.1 | pass | 30/30 (100.0%) | pass | same |  |
| claude-minimal | hex2bin_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| claude-minimal | hsl_to_rgb_lib | 1.94.1 | pass | 66/66 (100.0%) | pass | same |  |
| claude-minimal | hsv_to_rgb_lib | 1.94.1 | pass | 80/80 (100.0%) | pass | same |  |
| claude-minimal | ima_parse_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| claude-minimal | ldexp_q2_lib | 1.94.1 | pass | 62/62 (100.0%) | pass | same |  |
| claude-minimal | max_size_frame_lib | 1.94.1 | pass | 85/85 (100.0%) | pass | same |  |
| claude-minimal | md5_digest_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| claude-minimal | merge_sort_lib | 1.94.1 | pass | 4/4 (100.0%) | pass | same |  |
| claude-minimal | next_double_lib | 1.94.1 | pass | 75/75 (100.0%) | pass | same |  |
| claude-minimal | normalize_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| claude-minimal | pow43_lib | 1.94.1 | fail | 0/83 (0.0%) | fail | same |  |
| claude-minimal | premultiply_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| claude-minimal | read_side_info_lib | 1.94.1 | fail | 0/4 (0.0%) | fail | same |  |
| claude-minimal | rev16_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| claude-minimal | rgb_to_hsv_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| claude-minimal | synth_pair_lib | 1.94.1 | pass | 3/3 (100.0%) | pass | same |  |
| claude-minimal | tfm_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| claude-minimal | to_barycentric_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| claude-minimal | tritanopia_lib | 1.94.1 | pass | 4/4 (100.0%) | pass | same |  |
| claude-minimal | update_frame_header_lib | 1.94.1 | fail | 0/5 (0.0%) | fail | same |  |
| claude-minimal | update_md5_lib | 1.94.1 | pass | 0/0 (n/a) | pass | same |  |
| claude-minimal | wcscat_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| claude-no-features | 001_helloworld_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| claude-no-features | 003_string_slicing_lib | 1.94.1 | pass | 7/7 (100.0%) | pass | same |  |
| claude-no-features | 004_nineality_sieve_lib | 1.94.1 | pass | 2/2 (100.0%) | pass | same |  |
| claude-no-features | 005_static_loop_lib | 1.94.1 | pass | 3/3 (100.0%) | pass | same |  |
| claude-no-features | 006_static_alias_lib | 1.94.1 | pass | 3/3 (100.0%) | pass | same |  |
| claude-no-features | 007_errno_pow_lib | 1.94.1 | pass | 7/7 (100.0%) | pass | same |  |
| claude-no-features | 008_long_run_lib | 1.94.1 | pass | 0/0 (n/a) | pass | same |  |
| claude-no-features | 009_stack_buffer_overflow_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| claude-no-features | 010_integer_overflow_lib | 1.94.1 | pass | 2/2 (100.0%) | pass | same |  |
| claude-no-features | 011_uninit_char_ptr_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| claude-no-features | 012_uninit_int_ptr_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| claude-no-features | 013_poor_quality_addition_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| claude-no-features | 014_dead_code_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| claude-no-features | 015_return_stack_buffer_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| claude-no-features | 016_divide_by_zero_float_lib | 1.94.1 | pass | 3/3 (100.0%) | pass | same |  |
| claude-no-features | 017_signed_length_confusion_lib | 1.94.1 | pass | 6/6 (100.0%) | pass | same |  |
| claude-no-features | 018_stack_buffer_overflow_loop1_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| claude-no-features | 019_integer_overflow_char_max_multiply_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| claude-no-features | 020_stack_linked_list_lib | 1.94.1 | pass | 4/4 (100.0%) | pass | same |  |
| claude-no-features | 021_complex_goto_lib | 1.94.1 | pass | 30/30 (100.0%) | pass | same |  |
| claude-no-features | 022_stdlib_div_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| claude-no-features | 023_struct_and_errno_lib | 1.94.1 | pass | 6/6 (100.0%) | pass | same |  |
| claude-no-features | 024_struct_and_static_lib | 1.94.1 | pass | 2/2 (100.0%) | pass | same |  |
| claude-no-features | 025_struct_and_errno_and_static_lib | 1.94.1 | pass | 6/6 (100.0%) | pass | same |  |
| claude-no-features | 026_goto_and_static_lib | 1.94.1 | pass | 6/6 (100.0%) | pass | same |  |
| claude-no-features | 027_ctype_ascii_lib | 1.94.1 | pass | 20/20 (100.0%) | pass | same |  |
| claude-no-features | 028_strchr_lib | 1.94.1 | pass | 2/2 (100.0%) | pass | same |  |
| claude-no-features | 029_strcspn_lib | 1.94.1 | pass | 6/6 (100.0%) | pass | same |  |
| claude-no-features | 030_mutable_buffer_overlap_extrahard_lib | 1.94.1 | pass | 4/4 (100.0%) | pass | same |  |
| claude-no-features | 031_disjoint_arrays_lib | 1.94.1 | pass | 4/4 (100.0%) | pass | same |  |
| claude-no-features | 032_comma_operator_lib | 1.94.1 | pass | 2/2 (100.0%) | pass | same |  |
| claude-no-features | 033_bitfield_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| claude-no-features | 034_cast_to_char_ptr_int_lib | 1.94.1 | pass | 4/4 (100.0%) | pass | same |  |
| claude-no-features | 035_cast_to_char_ptr_float_lib | 1.94.1 | pass | 6/6 (100.0%) | pass | same |  |
| claude-no-features | 036_cast_to_char_ptr_struct_lib | 1.94.1 | pass | 2/2 (100.0%) | pass | same |  |
| claude-no-features | 037_cast_to_char_ptr_int_no_strict_aliasing_lib | 1.94.1 | pass | 4/4 (100.0%) | pass | same |  |
| claude-no-features | 038_cast_to_char_ptr_float_no_strict_aliasing_lib | 1.94.1 | pass | 6/6 (100.0%) | pass | same |  |
| claude-no-features | 039_cast_to_char_ptr_struct_no_strict_aliasing_lib | 1.94.1 | pass | 2/2 (100.0%) | pass | same |  |
| claude-no-features | 040_storage_class_auto_lib | 1.94.1 | pass | 2/2 (100.0%) | pass | same |  |
| claude-no-features | 041_storage_class_register_lib | 1.94.1 | pass | 2/2 (100.0%) | pass | same |  |
| claude-no-features | 042_float_union_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| claude-no-features | 043_iso646_and_digraphs_lib | 1.94.1 | pass | 8/8 (100.0%) | pass | same |  |
| claude-no-features | bin2hex_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| claude-no-features | bitwriter_add_lib | 1.94.1 | pass | 3/3 (100.0%) | pass | same |  |
| claude-no-features | collided_lib | 1.94.1 | pass | 8/8 (100.0%) | pass | same |  |
| claude-no-features | colourblind_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| claude-no-features | contrast_ratio_lib | 1.94.1 | pass | 16/16 (100.0%) | pass | same |  |
| claude-no-features | crc16_lib | 1.94.1 | pass | 3/3 (100.0%) | pass | same |  |
| claude-no-features | dequantize_granule_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| claude-no-features | div_euclid_lib | 1.94.1 | pass | 10/10 (100.0%) | pass | same |  |
| claude-no-features | encode_quant_lib | 1.94.1 | pass | 23/23 (100.0%) | pass | same |  |
| claude-no-features | flac_validate_lib | 1.94.1 | pass | 6/6 (100.0%) | pass | same |  |
| claude-no-features | flip_horizontal_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| claude-no-features | float2half_lib | 1.94.1 | pass | 24/24 (100.0%) | pass | same |  |
| claude-no-features | gaussian_kernel_lib | 1.94.1 | pass | 4/4 (100.0%) | pass | same |  |
| claude-no-features | half2float_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| claude-no-features | hdr_bitrate_lib | 1.94.1 | pass | 103/103 (100.0%) | pass | same |  |
| claude-no-features | hdr_compare_lib | 1.94.1 | pass | 30/30 (100.0%) | pass | same |  |
| claude-no-features | hex2bin_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| claude-no-features | hsl_to_rgb_lib | 1.94.1 | pass | 66/66 (100.0%) | pass | same |  |
| claude-no-features | hsv_to_rgb_lib | 1.94.1 | pass | 80/80 (100.0%) | pass | same |  |
| claude-no-features | ima_parse_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| claude-no-features | ldexp_q2_lib | 1.94.1 | pass | 62/62 (100.0%) | pass | same |  |
| claude-no-features | max_size_frame_lib | 1.94.1 | pass | 85/85 (100.0%) | pass | same |  |
| claude-no-features | md5_digest_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| claude-no-features | merge_sort_lib | 1.94.1 | pass | 4/4 (100.0%) | pass | same |  |
| claude-no-features | next_double_lib | 1.94.1 | pass | 75/75 (100.0%) | pass | same |  |
| claude-no-features | normalize_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| claude-no-features | pow43_lib | 1.94.1 | pass | 83/83 (100.0%) | pass | same |  |
| claude-no-features | premultiply_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| claude-no-features | read_side_info_lib | 1.94.1 | pass | 4/4 (100.0%) | pass | same |  |
| claude-no-features | rev16_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| claude-no-features | rgb_to_hsv_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| claude-no-features | synth_pair_lib | 1.94.1 | pass | 3/3 (100.0%) | pass | same |  |
| claude-no-features | tfm_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| claude-no-features | to_barycentric_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| claude-no-features | tritanopia_lib | 1.94.1 | pass | 4/4 (100.0%) | pass | same |  |
| claude-no-features | update_frame_header_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| claude-no-features | update_md5_lib | 1.94.1 | pass | 0/0 (n/a) | pass | same |  |
| claude-no-features | wcscat_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| claude-no-iter | 001_helloworld_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| claude-no-iter | 003_string_slicing_lib | 1.94.1 | pass | 7/7 (100.0%) | pass | same |  |
| claude-no-iter | 004_nineality_sieve_lib | 1.94.1 | pass | 2/2 (100.0%) | pass | same |  |
| claude-no-iter | 005_static_loop_lib | 1.94.1 | pass | 3/3 (100.0%) | pass | same |  |
| claude-no-iter | 006_static_alias_lib | 1.94.1 | pass | 3/3 (100.0%) | pass | same |  |
| claude-no-iter | 007_errno_pow_lib | 1.94.1 | pass | 7/7 (100.0%) | pass | same |  |
| claude-no-iter | 008_long_run_lib | 1.94.1 | pass | 0/0 (n/a) | pass | same |  |
| claude-no-iter | 009_stack_buffer_overflow_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| claude-no-iter | 010_integer_overflow_lib | 1.94.1 | pass | 2/2 (100.0%) | pass | same |  |
| claude-no-iter | 011_uninit_char_ptr_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| claude-no-iter | 012_uninit_int_ptr_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| claude-no-iter | 013_poor_quality_addition_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| claude-no-iter | 014_dead_code_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| claude-no-iter | 015_return_stack_buffer_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| claude-no-iter | 016_divide_by_zero_float_lib | 1.94.1 | pass | 3/3 (100.0%) | pass | same |  |
| claude-no-iter | 017_signed_length_confusion_lib | 1.94.1 | pass | 6/6 (100.0%) | pass | same |  |
| claude-no-iter | 018_stack_buffer_overflow_loop1_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| claude-no-iter | 019_integer_overflow_char_max_multiply_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| claude-no-iter | 020_stack_linked_list_lib | 1.94.1 | pass | 4/4 (100.0%) | pass | same |  |
| claude-no-iter | 021_complex_goto_lib | 1.94.1 | pass | 30/30 (100.0%) | pass | same |  |
| claude-no-iter | 022_stdlib_div_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| claude-no-iter | 023_struct_and_errno_lib | 1.94.1 | pass | 6/6 (100.0%) | pass | same |  |
| claude-no-iter | 024_struct_and_static_lib | 1.94.1 | pass | 2/2 (100.0%) | pass | same |  |
| claude-no-iter | 025_struct_and_errno_and_static_lib | 1.94.1 | pass | 6/6 (100.0%) | pass | same |  |
| claude-no-iter | 026_goto_and_static_lib | 1.94.1 | pass | 6/6 (100.0%) | pass | same |  |
| claude-no-iter | 027_ctype_ascii_lib | 1.94.1 | pass | 20/20 (100.0%) | pass | same |  |
| claude-no-iter | 028_strchr_lib | 1.94.1 | pass | 2/2 (100.0%) | pass | same |  |
| claude-no-iter | 029_strcspn_lib | 1.94.1 | pass | 6/6 (100.0%) | pass | same |  |
| claude-no-iter | 030_mutable_buffer_overlap_extrahard_lib | 1.94.1 | pass | 4/4 (100.0%) | pass | same |  |
| claude-no-iter | 031_disjoint_arrays_lib | 1.94.1 | pass | 4/4 (100.0%) | pass | same |  |
| claude-no-iter | 032_comma_operator_lib | 1.94.1 | pass | 2/2 (100.0%) | pass | same |  |
| claude-no-iter | 033_bitfield_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| claude-no-iter | 034_cast_to_char_ptr_int_lib | 1.94.1 | pass | 4/4 (100.0%) | pass | same |  |
| claude-no-iter | 035_cast_to_char_ptr_float_lib | 1.94.1 | pass | 6/6 (100.0%) | pass | same |  |
| claude-no-iter | 036_cast_to_char_ptr_struct_lib | 1.94.1 | pass | 2/2 (100.0%) | pass | same |  |
| claude-no-iter | 037_cast_to_char_ptr_int_no_strict_aliasing_lib | 1.94.1 | pass | 4/4 (100.0%) | pass | same |  |
| claude-no-iter | 038_cast_to_char_ptr_float_no_strict_aliasing_lib | 1.94.1 | pass | 6/6 (100.0%) | pass | same |  |
| claude-no-iter | 039_cast_to_char_ptr_struct_no_strict_aliasing_lib | 1.94.1 | pass | 2/2 (100.0%) | pass | same |  |
| claude-no-iter | 040_storage_class_auto_lib | 1.94.1 | pass | 2/2 (100.0%) | pass | same |  |
| claude-no-iter | 041_storage_class_register_lib | 1.94.1 | pass | 2/2 (100.0%) | pass | same |  |
| claude-no-iter | 042_float_union_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| claude-no-iter | 043_iso646_and_digraphs_lib | 1.94.1 | pass | 8/8 (100.0%) | pass | same |  |
| claude-no-iter | bin2hex_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| claude-no-iter | bitwriter_add_lib | 1.94.1 | pass | 3/3 (100.0%) | pass | same |  |
| claude-no-iter | collided_lib | 1.94.1 | pass | 8/8 (100.0%) | pass | same |  |
| claude-no-iter | colourblind_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| claude-no-iter | contrast_ratio_lib | 1.94.1 | pass | 16/16 (100.0%) | pass | same |  |
| claude-no-iter | crc16_lib | 1.94.1 | pass | 3/3 (100.0%) | pass | same |  |
| claude-no-iter | dequantize_granule_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| claude-no-iter | div_euclid_lib | 1.94.1 | pass | 10/10 (100.0%) | pass | same |  |
| claude-no-iter | encode_quant_lib | 1.94.1 | pass | 23/23 (100.0%) | pass | same |  |
| claude-no-iter | flac_validate_lib | 1.94.1 | pass | 6/6 (100.0%) | pass | same |  |
| claude-no-iter | flip_horizontal_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| claude-no-iter | float2half_lib | 1.94.1 | pass | 24/24 (100.0%) | pass | same |  |
| claude-no-iter | gaussian_kernel_lib | 1.94.1 | pass | 4/4 (100.0%) | pass | same |  |
| claude-no-iter | half2float_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| claude-no-iter | hdr_bitrate_lib | 1.94.1 | pass | 103/103 (100.0%) | pass | same |  |
| claude-no-iter | hdr_compare_lib | 1.94.1 | pass | 30/30 (100.0%) | pass | same |  |
| claude-no-iter | hex2bin_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| claude-no-iter | hsl_to_rgb_lib | 1.94.1 | pass | 66/66 (100.0%) | pass | same |  |
| claude-no-iter | hsv_to_rgb_lib | 1.94.1 | pass | 80/80 (100.0%) | pass | same |  |
| claude-no-iter | ima_parse_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| claude-no-iter | ldexp_q2_lib | 1.94.1 | pass | 62/62 (100.0%) | pass | same |  |
| claude-no-iter | max_size_frame_lib | 1.94.1 | pass | 85/85 (100.0%) | pass | same |  |
| claude-no-iter | md5_digest_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| claude-no-iter | merge_sort_lib | 1.94.1 | pass | 4/4 (100.0%) | pass | same |  |
| claude-no-iter | next_double_lib | 1.94.1 | pass | 75/75 (100.0%) | pass | same |  |
| claude-no-iter | normalize_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| claude-no-iter | pow43_lib | 1.94.1 | pass | 83/83 (100.0%) | pass | same |  |
| claude-no-iter | premultiply_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| claude-no-iter | read_side_info_lib | 1.94.1 | pass | 4/4 (100.0%) | pass | same |  |
| claude-no-iter | rev16_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| claude-no-iter | rgb_to_hsv_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| claude-no-iter | synth_pair_lib | 1.94.1 | pass | 3/3 (100.0%) | pass | same |  |
| claude-no-iter | tfm_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| claude-no-iter | to_barycentric_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| claude-no-iter | tritanopia_lib | 1.94.1 | pass | 4/4 (100.0%) | pass | same |  |
| claude-no-iter | update_frame_header_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| claude-no-iter | update_md5_lib | 1.94.1 | pass | 0/0 (n/a) | pass | same |  |
| claude-no-iter | wcscat_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| claude-no-subtask | 001_helloworld_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| claude-no-subtask | 003_string_slicing_lib | 1.94.1 | pass | 7/7 (100.0%) | pass | same |  |
| claude-no-subtask | 004_nineality_sieve_lib | 1.94.1 | pass | 2/2 (100.0%) | pass | same |  |
| claude-no-subtask | 005_static_loop_lib | 1.94.1 | pass | 3/3 (100.0%) | pass | same |  |
| claude-no-subtask | 006_static_alias_lib | 1.94.1 | pass | 3/3 (100.0%) | pass | same |  |
| claude-no-subtask | 007_errno_pow_lib | 1.94.1 | pass | 7/7 (100.0%) | pass | same |  |
| claude-no-subtask | 008_long_run_lib | 1.94.1 | pass | 0/0 (n/a) | pass | same |  |
| claude-no-subtask | 009_stack_buffer_overflow_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| claude-no-subtask | 010_integer_overflow_lib | 1.94.1 | pass | 2/2 (100.0%) | pass | same |  |
| claude-no-subtask | 011_uninit_char_ptr_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| claude-no-subtask | 012_uninit_int_ptr_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| claude-no-subtask | 013_poor_quality_addition_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| claude-no-subtask | 014_dead_code_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| claude-no-subtask | 015_return_stack_buffer_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| claude-no-subtask | 016_divide_by_zero_float_lib | 1.94.1 | pass | 3/3 (100.0%) | pass | same |  |
| claude-no-subtask | 017_signed_length_confusion_lib | 1.94.1 | pass | 6/6 (100.0%) | pass | same |  |
| claude-no-subtask | 018_stack_buffer_overflow_loop1_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| claude-no-subtask | 019_integer_overflow_char_max_multiply_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| claude-no-subtask | 020_stack_linked_list_lib | 1.94.1 | pass | 4/4 (100.0%) | pass | same |  |
| claude-no-subtask | 021_complex_goto_lib | 1.94.1 | pass | 30/30 (100.0%) | pass | same |  |
| claude-no-subtask | 022_stdlib_div_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| claude-no-subtask | 023_struct_and_errno_lib | 1.94.1 | pass | 6/6 (100.0%) | pass | same |  |
| claude-no-subtask | 024_struct_and_static_lib | 1.94.1 | pass | 2/2 (100.0%) | pass | same |  |
| claude-no-subtask | 025_struct_and_errno_and_static_lib | 1.94.1 | pass | 6/6 (100.0%) | pass | same |  |
| claude-no-subtask | 026_goto_and_static_lib | 1.94.1 | pass | 6/6 (100.0%) | pass | same |  |
| claude-no-subtask | 027_ctype_ascii_lib | 1.94.1 | pass | 20/20 (100.0%) | pass | same |  |
| claude-no-subtask | 028_strchr_lib | 1.94.1 | pass | 2/2 (100.0%) | pass | same |  |
| claude-no-subtask | 029_strcspn_lib | 1.94.1 | pass | 6/6 (100.0%) | pass | same |  |
| claude-no-subtask | 030_mutable_buffer_overlap_extrahard_lib | 1.94.1 | pass | 4/4 (100.0%) | pass | same |  |
| claude-no-subtask | 031_disjoint_arrays_lib | 1.94.1 | pass | 4/4 (100.0%) | pass | same |  |
| claude-no-subtask | 032_comma_operator_lib | 1.94.1 | pass | 2/2 (100.0%) | pass | same |  |
| claude-no-subtask | 033_bitfield_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| claude-no-subtask | 034_cast_to_char_ptr_int_lib | 1.94.1 | pass | 4/4 (100.0%) | pass | same |  |
| claude-no-subtask | 035_cast_to_char_ptr_float_lib | 1.94.1 | pass | 6/6 (100.0%) | pass | same |  |
| claude-no-subtask | 036_cast_to_char_ptr_struct_lib | 1.94.1 | pass | 2/2 (100.0%) | pass | same |  |
| claude-no-subtask | 037_cast_to_char_ptr_int_no_strict_aliasing_lib | 1.94.1 | pass | 4/4 (100.0%) | pass | same |  |
| claude-no-subtask | 038_cast_to_char_ptr_float_no_strict_aliasing_lib | 1.94.1 | pass | 6/6 (100.0%) | pass | same |  |
| claude-no-subtask | 039_cast_to_char_ptr_struct_no_strict_aliasing_lib | 1.94.1 | pass | 2/2 (100.0%) | pass | same |  |
| claude-no-subtask | 040_storage_class_auto_lib | 1.94.1 | pass | 2/2 (100.0%) | pass | same |  |
| claude-no-subtask | 041_storage_class_register_lib | 1.94.1 | pass | 2/2 (100.0%) | pass | same |  |
| claude-no-subtask | 042_float_union_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| claude-no-subtask | 043_iso646_and_digraphs_lib | 1.94.1 | pass | 8/8 (100.0%) | pass | same |  |
| claude-no-subtask | bin2hex_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| claude-no-subtask | bitwriter_add_lib | 1.94.1 | pass | 3/3 (100.0%) | pass | same |  |
| claude-no-subtask | collided_lib | 1.94.1 | pass | 8/8 (100.0%) | pass | same |  |
| claude-no-subtask | colourblind_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| claude-no-subtask | contrast_ratio_lib | 1.94.1 | pass | 16/16 (100.0%) | pass | same |  |
| claude-no-subtask | crc16_lib | 1.94.1 | pass | 3/3 (100.0%) | pass | same |  |
| claude-no-subtask | dequantize_granule_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| claude-no-subtask | div_euclid_lib | 1.94.1 | pass | 10/10 (100.0%) | pass | same |  |
| claude-no-subtask | encode_quant_lib | 1.94.1 | pass | 23/23 (100.0%) | pass | same |  |
| claude-no-subtask | flac_validate_lib | 1.94.1 | pass | 6/6 (100.0%) | pass | same |  |
| claude-no-subtask | flip_horizontal_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| claude-no-subtask | float2half_lib | 1.94.1 | pass | 24/24 (100.0%) | pass | same |  |
| claude-no-subtask | gaussian_kernel_lib | 1.94.1 | pass | 4/4 (100.0%) | pass | same |  |
| claude-no-subtask | half2float_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| claude-no-subtask | hdr_bitrate_lib | 1.94.1 | pass | 103/103 (100.0%) | pass | same |  |
| claude-no-subtask | hdr_compare_lib | 1.94.1 | pass | 30/30 (100.0%) | pass | same |  |
| claude-no-subtask | hex2bin_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| claude-no-subtask | hsl_to_rgb_lib | 1.94.1 | pass | 66/66 (100.0%) | pass | same |  |
| claude-no-subtask | hsv_to_rgb_lib | 1.94.1 | pass | 80/80 (100.0%) | pass | same |  |
| claude-no-subtask | ima_parse_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| claude-no-subtask | ldexp_q2_lib | 1.94.1 | pass | 62/62 (100.0%) | pass | same |  |
| claude-no-subtask | max_size_frame_lib | 1.94.1 | pass | 85/85 (100.0%) | pass | same |  |
| claude-no-subtask | md5_digest_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| claude-no-subtask | merge_sort_lib | 1.94.1 | pass | 4/4 (100.0%) | pass | same |  |
| claude-no-subtask | next_double_lib | 1.94.1 | pass | 75/75 (100.0%) | pass | same |  |
| claude-no-subtask | normalize_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| claude-no-subtask | pow43_lib | 1.94.1 | pass | 83/83 (100.0%) | pass | same |  |
| claude-no-subtask | premultiply_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| claude-no-subtask | read_side_info_lib | 1.94.1 | pass | 4/4 (100.0%) | pass | same |  |
| claude-no-subtask | rev16_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| claude-no-subtask | rgb_to_hsv_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| claude-no-subtask | synth_pair_lib | 1.94.1 | pass | 3/3 (100.0%) | pass | same |  |
| claude-no-subtask | tfm_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| claude-no-subtask | to_barycentric_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| claude-no-subtask | tritanopia_lib | 1.94.1 | pass | 4/4 (100.0%) | pass | same |  |
| claude-no-subtask | update_frame_header_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| claude-no-subtask | update_md5_lib | 1.94.1 | pass | 0/0 (n/a) | pass | same |  |
| claude-no-subtask | wcscat_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| codex-gpt54 | 001_helloworld_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| codex-gpt54 | 003_string_slicing_lib | 1.94.1 | pass | 7/7 (100.0%) | pass | same |  |
| codex-gpt54 | 004_nineality_sieve_lib | 1.94.1 | pass | 2/2 (100.0%) | pass | same |  |
| codex-gpt54 | 005_static_loop_lib | 1.94.1 | pass | 3/3 (100.0%) | pass | same |  |
| codex-gpt54 | 006_static_alias_lib | 1.94.1 | pass | 3/3 (100.0%) | pass | same |  |
| codex-gpt54 | 007_errno_pow_lib | 1.94.1 | pass | 7/7 (100.0%) | pass | same |  |
| codex-gpt54 | 008_long_run_lib | 1.94.1 | pass | 0/0 (n/a) | pass | same |  |
| codex-gpt54 | 009_stack_buffer_overflow_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| codex-gpt54 | 010_integer_overflow_lib | 1.94.1 | pass | 2/2 (100.0%) | pass | same |  |
| codex-gpt54 | 011_uninit_char_ptr_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| codex-gpt54 | 012_uninit_int_ptr_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| codex-gpt54 | 013_poor_quality_addition_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| codex-gpt54 | 014_dead_code_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| codex-gpt54 | 015_return_stack_buffer_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| codex-gpt54 | 016_divide_by_zero_float_lib | 1.94.1 | pass | 3/3 (100.0%) | pass | same |  |
| codex-gpt54 | 017_signed_length_confusion_lib | 1.94.1 | pass | 6/6 (100.0%) | pass | same |  |
| codex-gpt54 | 018_stack_buffer_overflow_loop1_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| codex-gpt54 | 019_integer_overflow_char_max_multiply_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| codex-gpt54 | 020_stack_linked_list_lib | 1.94.1 | pass | 4/4 (100.0%) | pass | same |  |
| codex-gpt54 | 021_complex_goto_lib | 1.94.1 | pass | 30/30 (100.0%) | pass | same |  |
| codex-gpt54 | 022_stdlib_div_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| codex-gpt54 | 023_struct_and_errno_lib | 1.94.1 | pass | 6/6 (100.0%) | pass | same |  |
| codex-gpt54 | 024_struct_and_static_lib | 1.94.1 | pass | 2/2 (100.0%) | pass | same |  |
| codex-gpt54 | 025_struct_and_errno_and_static_lib | 1.94.1 | pass | 6/6 (100.0%) | pass | same |  |
| codex-gpt54 | 026_goto_and_static_lib | 1.94.1 | pass | 6/6 (100.0%) | pass | same |  |
| codex-gpt54 | 027_ctype_ascii_lib | 1.94.1 | pass | 20/20 (100.0%) | pass | same |  |
| codex-gpt54 | 028_strchr_lib | 1.94.1 | pass | 2/2 (100.0%) | pass | same |  |
| codex-gpt54 | 029_strcspn_lib | 1.94.1 | pass | 6/6 (100.0%) | pass | same |  |
| codex-gpt54 | 030_mutable_buffer_overlap_extrahard_lib | 1.94.1 | pass | 4/4 (100.0%) | pass | same |  |
| codex-gpt54 | 031_disjoint_arrays_lib | 1.94.1 | pass | 4/4 (100.0%) | pass | same |  |
| codex-gpt54 | 032_comma_operator_lib | 1.94.1 | pass | 2/2 (100.0%) | pass | same |  |
| codex-gpt54 | 033_bitfield_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| codex-gpt54 | 034_cast_to_char_ptr_int_lib | 1.94.1 | pass | 4/4 (100.0%) | pass | same |  |
| codex-gpt54 | 035_cast_to_char_ptr_float_lib | 1.94.1 | pass | 6/6 (100.0%) | pass | same |  |
| codex-gpt54 | 036_cast_to_char_ptr_struct_lib | 1.94.1 | pass | 2/2 (100.0%) | pass | same |  |
| codex-gpt54 | 037_cast_to_char_ptr_int_no_strict_aliasing_lib | 1.94.1 | pass | 4/4 (100.0%) | pass | same |  |
| codex-gpt54 | 038_cast_to_char_ptr_float_no_strict_aliasing_lib | 1.94.1 | pass | 6/6 (100.0%) | pass | same |  |
| codex-gpt54 | 039_cast_to_char_ptr_struct_no_strict_aliasing_lib | 1.94.1 | pass | 2/2 (100.0%) | pass | same |  |
| codex-gpt54 | 040_storage_class_auto_lib | 1.94.1 | pass | 2/2 (100.0%) | pass | same |  |
| codex-gpt54 | 041_storage_class_register_lib | 1.94.1 | pass | 2/2 (100.0%) | pass | same |  |
| codex-gpt54 | 042_float_union_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| codex-gpt54 | 043_iso646_and_digraphs_lib | 1.94.1 | pass | 8/8 (100.0%) | pass | same |  |
| codex-gpt54 | bin2hex_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| codex-gpt54 | bitwriter_add_lib | 1.94.1 | pass | 3/3 (100.0%) | pass | same |  |
| codex-gpt54 | collided_lib | 1.94.1 | pass | 8/8 (100.0%) | pass | same |  |
| codex-gpt54 | colourblind_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| codex-gpt54 | contrast_ratio_lib | 1.94.1 | pass | 16/16 (100.0%) | pass | same |  |
| codex-gpt54 | crc16_lib | 1.94.1 | pass | 3/3 (100.0%) | pass | same |  |
| codex-gpt54 | dequantize_granule_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| codex-gpt54 | div_euclid_lib | 1.94.1 | pass | 10/10 (100.0%) | pass | same |  |
| codex-gpt54 | encode_quant_lib | 1.94.1 | pass | 23/23 (100.0%) | pass | same |  |
| codex-gpt54 | flac_validate_lib | 1.94.1 | pass | 6/6 (100.0%) | pass | same |  |
| codex-gpt54 | flip_horizontal_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| codex-gpt54 | float2half_lib | 1.94.1 | pass | 24/24 (100.0%) | pass | same |  |
| codex-gpt54 | gaussian_kernel_lib | 1.94.1 | pass | 4/4 (100.0%) | pass | same |  |
| codex-gpt54 | half2float_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| codex-gpt54 | hdr_bitrate_lib | 1.94.1 | pass | 103/103 (100.0%) | pass | same |  |
| codex-gpt54 | hdr_compare_lib | 1.94.1 | pass | 30/30 (100.0%) | pass | same |  |
| codex-gpt54 | hex2bin_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| codex-gpt54 | hsl_to_rgb_lib | 1.94.1 | pass | 66/66 (100.0%) | pass | same |  |
| codex-gpt54 | hsv_to_rgb_lib | 1.94.1 | pass | 80/80 (100.0%) | pass | same |  |
| codex-gpt54 | ima_parse_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| codex-gpt54 | ldexp_q2_lib | 1.94.1 | pass | 62/62 (100.0%) | pass | same |  |
| codex-gpt54 | max_size_frame_lib | 1.94.1 | pass | 85/85 (100.0%) | pass | same |  |
| codex-gpt54 | md5_digest_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| codex-gpt54 | merge_sort_lib | 1.94.1 | pass | 4/4 (100.0%) | pass | same |  |
| codex-gpt54 | next_double_lib | 1.94.1 | pass | 75/75 (100.0%) | pass | same |  |
| codex-gpt54 | normalize_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| codex-gpt54 | pow43_lib | 1.94.1 | pass | 83/83 (100.0%) | pass | same |  |
| codex-gpt54 | premultiply_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| codex-gpt54 | read_side_info_lib | 1.94.1 | pass | 4/4 (100.0%) | pass | same |  |
| codex-gpt54 | rev16_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| codex-gpt54 | rgb_to_hsv_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| codex-gpt54 | synth_pair_lib | 1.94.1 | pass | 3/3 (100.0%) | pass | same |  |
| codex-gpt54 | tfm_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| codex-gpt54 | to_barycentric_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| codex-gpt54 | tritanopia_lib | 1.94.1 | pass | 4/4 (100.0%) | pass | same |  |
| codex-gpt54 | update_frame_header_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| codex-gpt54 | update_md5_lib | 1.94.1 | pass | 0/0 (n/a) | pass | same |  |
| codex-gpt54 | wcscat_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| codex-gpt55 | 001_helloworld_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| codex-gpt55 | 003_string_slicing_lib | 1.94.1 | pass | 7/7 (100.0%) | pass | same |  |
| codex-gpt55 | 004_nineality_sieve_lib | 1.94.1 | pass | 2/2 (100.0%) | pass | same |  |
| codex-gpt55 | 005_static_loop_lib | 1.94.1 | pass | 3/3 (100.0%) | pass | same |  |
| codex-gpt55 | 006_static_alias_lib | 1.94.1 | pass | 3/3 (100.0%) | pass | same |  |
| codex-gpt55 | 007_errno_pow_lib | 1.94.1 | pass | 7/7 (100.0%) | pass | same |  |
| codex-gpt55 | 008_long_run_lib | 1.94.1 | pass | 0/0 (n/a) | pass | same |  |
| codex-gpt55 | 009_stack_buffer_overflow_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| codex-gpt55 | 010_integer_overflow_lib | 1.94.1 | pass | 2/2 (100.0%) | pass | same |  |
| codex-gpt55 | 011_uninit_char_ptr_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| codex-gpt55 | 012_uninit_int_ptr_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| codex-gpt55 | 013_poor_quality_addition_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| codex-gpt55 | 014_dead_code_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| codex-gpt55 | 015_return_stack_buffer_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| codex-gpt55 | 016_divide_by_zero_float_lib | 1.94.1 | pass | 3/3 (100.0%) | pass | same |  |
| codex-gpt55 | 017_signed_length_confusion_lib | 1.94.1 | pass | 6/6 (100.0%) | pass | same |  |
| codex-gpt55 | 018_stack_buffer_overflow_loop1_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| codex-gpt55 | 019_integer_overflow_char_max_multiply_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| codex-gpt55 | 020_stack_linked_list_lib | 1.94.1 | pass | 4/4 (100.0%) | pass | same |  |
| codex-gpt55 | 021_complex_goto_lib | 1.94.1 | pass | 30/30 (100.0%) | pass | same |  |
| codex-gpt55 | 022_stdlib_div_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| codex-gpt55 | 023_struct_and_errno_lib | 1.94.1 | pass | 6/6 (100.0%) | pass | same |  |
| codex-gpt55 | 024_struct_and_static_lib | 1.94.1 | pass | 2/2 (100.0%) | pass | same |  |
| codex-gpt55 | 025_struct_and_errno_and_static_lib | 1.94.1 | pass | 6/6 (100.0%) | pass | same |  |
| codex-gpt55 | 026_goto_and_static_lib | 1.94.1 | pass | 6/6 (100.0%) | pass | same |  |
| codex-gpt55 | 027_ctype_ascii_lib | 1.94.1 | pass | 20/20 (100.0%) | pass | same |  |
| codex-gpt55 | 028_strchr_lib | 1.94.1 | pass | 2/2 (100.0%) | pass | same |  |
| codex-gpt55 | 029_strcspn_lib | 1.94.1 | pass | 6/6 (100.0%) | pass | same |  |
| codex-gpt55 | 030_mutable_buffer_overlap_extrahard_lib | 1.94.1 | pass | 4/4 (100.0%) | pass | same |  |
| codex-gpt55 | 031_disjoint_arrays_lib | 1.94.1 | pass | 4/4 (100.0%) | pass | same |  |
| codex-gpt55 | 032_comma_operator_lib | 1.94.1 | pass | 2/2 (100.0%) | pass | same |  |
| codex-gpt55 | 033_bitfield_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| codex-gpt55 | 034_cast_to_char_ptr_int_lib | 1.94.1 | pass | 4/4 (100.0%) | pass | same |  |
| codex-gpt55 | 035_cast_to_char_ptr_float_lib | 1.94.1 | pass | 6/6 (100.0%) | pass | same |  |
| codex-gpt55 | 036_cast_to_char_ptr_struct_lib | 1.94.1 | pass | 2/2 (100.0%) | pass | same |  |
| codex-gpt55 | 037_cast_to_char_ptr_int_no_strict_aliasing_lib | 1.94.1 | pass | 4/4 (100.0%) | pass | same |  |
| codex-gpt55 | 038_cast_to_char_ptr_float_no_strict_aliasing_lib | 1.94.1 | pass | 6/6 (100.0%) | pass | same |  |
| codex-gpt55 | 039_cast_to_char_ptr_struct_no_strict_aliasing_lib | 1.94.1 | pass | 2/2 (100.0%) | pass | same |  |
| codex-gpt55 | 040_storage_class_auto_lib | 1.94.1 | pass | 2/2 (100.0%) | pass | same |  |
| codex-gpt55 | 041_storage_class_register_lib | 1.94.1 | pass | 2/2 (100.0%) | pass | same |  |
| codex-gpt55 | 042_float_union_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| codex-gpt55 | 043_iso646_and_digraphs_lib | 1.94.1 | pass | 8/8 (100.0%) | pass | same |  |
| codex-gpt55 | bin2hex_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| codex-gpt55 | bitwriter_add_lib | 1.94.1 | pass | 3/3 (100.0%) | pass | same |  |
| codex-gpt55 | collided_lib | 1.94.1 | pass | 8/8 (100.0%) | pass | same |  |
| codex-gpt55 | colourblind_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| codex-gpt55 | contrast_ratio_lib | 1.94.1 | pass | 16/16 (100.0%) | pass | same |  |
| codex-gpt55 | crc16_lib | 1.94.1 | pass | 3/3 (100.0%) | pass | same |  |
| codex-gpt55 | dequantize_granule_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| codex-gpt55 | div_euclid_lib | 1.94.1 | pass | 10/10 (100.0%) | pass | same |  |
| codex-gpt55 | encode_quant_lib | 1.94.1 | pass | 23/23 (100.0%) | pass | same |  |
| codex-gpt55 | flac_validate_lib | 1.94.1 | pass | 6/6 (100.0%) | pass | same |  |
| codex-gpt55 | flip_horizontal_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| codex-gpt55 | float2half_lib | 1.94.1 | pass | 24/24 (100.0%) | pass | same |  |
| codex-gpt55 | gaussian_kernel_lib | 1.94.1 | pass | 4/4 (100.0%) | pass | same |  |
| codex-gpt55 | half2float_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| codex-gpt55 | hdr_bitrate_lib | 1.94.1 | pass | 103/103 (100.0%) | pass | same |  |
| codex-gpt55 | hdr_compare_lib | 1.94.1 | pass | 30/30 (100.0%) | pass | same |  |
| codex-gpt55 | hex2bin_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| codex-gpt55 | hsl_to_rgb_lib | 1.94.1 | pass | 66/66 (100.0%) | pass | same |  |
| codex-gpt55 | hsv_to_rgb_lib | 1.94.1 | pass | 80/80 (100.0%) | pass | same |  |
| codex-gpt55 | ima_parse_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| codex-gpt55 | ldexp_q2_lib | 1.94.1 | pass | 62/62 (100.0%) | pass | same |  |
| codex-gpt55 | max_size_frame_lib | 1.94.1 | pass | 85/85 (100.0%) | pass | same |  |
| codex-gpt55 | md5_digest_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| codex-gpt55 | merge_sort_lib | 1.94.1 | pass | 4/4 (100.0%) | pass | same |  |
| codex-gpt55 | next_double_lib | 1.94.1 | pass | 75/75 (100.0%) | pass | same |  |
| codex-gpt55 | normalize_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| codex-gpt55 | pow43_lib | 1.94.1 | pass | 83/83 (100.0%) | pass | same |  |
| codex-gpt55 | premultiply_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| codex-gpt55 | read_side_info_lib | 1.94.1 | pass | 4/4 (100.0%) | pass | same |  |
| codex-gpt55 | rev16_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| codex-gpt55 | rgb_to_hsv_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| codex-gpt55 | synth_pair_lib | 1.94.1 | pass | 3/3 (100.0%) | pass | same |  |
| codex-gpt55 | tfm_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| codex-gpt55 | to_barycentric_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| codex-gpt55 | tritanopia_lib | 1.94.1 | pass | 4/4 (100.0%) | pass | same |  |
| codex-gpt55 | update_frame_header_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| codex-gpt55 | update_md5_lib | 1.94.1 | pass | 0/0 (n/a) | pass | same |  |
| codex-gpt55 | wcscat_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| gemini-3.1-pro-preview | 001_helloworld_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| gemini-3.1-pro-preview | 003_string_slicing_lib | 1.94.1 | pass | 7/7 (100.0%) | pass | same |  |
| gemini-3.1-pro-preview | 004_nineality_sieve_lib | 1.94.1 | pass | 2/2 (100.0%) | pass | same |  |
| gemini-3.1-pro-preview | 005_static_loop_lib | 1.94.1 | pass | 3/3 (100.0%) | pass | same |  |
| gemini-3.1-pro-preview | 006_static_alias_lib | 1.94.1 | pass | 3/3 (100.0%) | pass | same |  |
| gemini-3.1-pro-preview | 007_errno_pow_lib | 1.94.1 | pass | 7/7 (100.0%) | pass | same |  |
| gemini-3.1-pro-preview | 008_long_run_lib | 1.94.1 | build failed |  | fail | same |  |
| gemini-3.1-pro-preview | 009_stack_buffer_overflow_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| gemini-3.1-pro-preview | 010_integer_overflow_lib | 1.94.1 | pass | 2/2 (100.0%) | pass | same |  |
| gemini-3.1-pro-preview | 011_uninit_char_ptr_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| gemini-3.1-pro-preview | 012_uninit_int_ptr_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| gemini-3.1-pro-preview | 013_poor_quality_addition_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| gemini-3.1-pro-preview | 014_dead_code_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| gemini-3.1-pro-preview | 015_return_stack_buffer_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| gemini-3.1-pro-preview | 016_divide_by_zero_float_lib | 1.94.1 | pass | 3/3 (100.0%) | pass | same |  |
| gemini-3.1-pro-preview | 017_signed_length_confusion_lib | 1.94.1 | pass | 6/6 (100.0%) | pass | same |  |
| gemini-3.1-pro-preview | 018_stack_buffer_overflow_loop1_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| gemini-3.1-pro-preview | 019_integer_overflow_char_max_multiply_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| gemini-3.1-pro-preview | 020_stack_linked_list_lib | 1.94.1 | pass | 4/4 (100.0%) | pass | same |  |
| gemini-3.1-pro-preview | 021_complex_goto_lib | 1.94.1 | pass | 30/30 (100.0%) | pass | same |  |
| gemini-3.1-pro-preview | 022_stdlib_div_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| gemini-3.1-pro-preview | 023_struct_and_errno_lib | 1.94.1 | pass | 6/6 (100.0%) | pass | same |  |
| gemini-3.1-pro-preview | 024_struct_and_static_lib | 1.94.1 | build failed |  | fail | same |  |
| gemini-3.1-pro-preview | 025_struct_and_errno_and_static_lib | 1.94.1 | pass | 6/6 (100.0%) | pass | same |  |
| gemini-3.1-pro-preview | 026_goto_and_static_lib | 1.94.1 | pass | 6/6 (100.0%) | pass | same |  |
| gemini-3.1-pro-preview | 027_ctype_ascii_lib | 1.94.1 | fail | 19/20 (95.0%) | fail | same |  |
| gemini-3.1-pro-preview | 028_strchr_lib | 1.94.1 | pass | 2/2 (100.0%) | pass | same |  |
| gemini-3.1-pro-preview | 029_strcspn_lib | 1.94.1 | pass | 6/6 (100.0%) | pass | same |  |
| gemini-3.1-pro-preview | 030_mutable_buffer_overlap_extrahard_lib | 1.94.1 | pass | 4/4 (100.0%) | pass | same |  |
| gemini-3.1-pro-preview | 031_disjoint_arrays_lib | 1.94.1 | pass | 4/4 (100.0%) | pass | same |  |
| gemini-3.1-pro-preview | 032_comma_operator_lib | 1.94.1 | pass | 2/2 (100.0%) | pass | same |  |
| gemini-3.1-pro-preview | 033_bitfield_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| gemini-3.1-pro-preview | 034_cast_to_char_ptr_int_lib | 1.94.1 | pass | 4/4 (100.0%) | pass | same |  |
| gemini-3.1-pro-preview | 035_cast_to_char_ptr_float_lib | 1.94.1 | pass | 6/6 (100.0%) | pass | same |  |
| gemini-3.1-pro-preview | 036_cast_to_char_ptr_struct_lib | 1.94.1 | pass | 2/2 (100.0%) | pass | same |  |
| gemini-3.1-pro-preview | 037_cast_to_char_ptr_int_no_strict_aliasing_lib | 1.94.1 | pass | 4/4 (100.0%) | pass | same |  |
| gemini-3.1-pro-preview | 038_cast_to_char_ptr_float_no_strict_aliasing_lib | 1.94.1 | pass | 6/6 (100.0%) | pass | same |  |
| gemini-3.1-pro-preview | 039_cast_to_char_ptr_struct_no_strict_aliasing_lib | 1.94.1 | pass | 2/2 (100.0%) | pass | same |  |
| gemini-3.1-pro-preview | 040_storage_class_auto_lib | 1.94.1 | pass | 2/2 (100.0%) | pass | same |  |
| gemini-3.1-pro-preview | 041_storage_class_register_lib | 1.94.1 | pass | 2/2 (100.0%) | pass | same |  |
| gemini-3.1-pro-preview | 042_float_union_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| gemini-3.1-pro-preview | 043_iso646_and_digraphs_lib | 1.94.1 | pass | 8/8 (100.0%) | pass | same |  |
| gemini-3.1-pro-preview | bin2hex_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| gemini-3.1-pro-preview | bitwriter_add_lib | 1.94.1 | pass | 3/3 (100.0%) | pass | same |  |
| gemini-3.1-pro-preview | collided_lib | 1.94.1 | pass | 8/8 (100.0%) | pass | same |  |
| gemini-3.1-pro-preview | colourblind_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| gemini-3.1-pro-preview | contrast_ratio_lib | 1.94.1 | pass | 16/16 (100.0%) | fail | differs | T3 |
| gemini-3.1-pro-preview | crc16_lib | 1.94.1 | build failed |  | fail | same |  |
| gemini-3.1-pro-preview | dequantize_granule_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| gemini-3.1-pro-preview | div_euclid_lib | 1.94.1 | pass | 10/10 (100.0%) | pass | same |  |
| gemini-3.1-pro-preview | encode_quant_lib | 1.94.1 | pass | 23/23 (100.0%) | pass | same |  |
| gemini-3.1-pro-preview | flac_validate_lib | 1.94.1 | pass | 6/6 (100.0%) | pass | same |  |
| gemini-3.1-pro-preview | flip_horizontal_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| gemini-3.1-pro-preview | float2half_lib | 1.94.1 | pass | 24/24 (100.0%) | pass | same |  |
| gemini-3.1-pro-preview | gaussian_kernel_lib | 1.94.1 | pass | 4/4 (100.0%) | pass | same |  |
| gemini-3.1-pro-preview | half2float_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| gemini-3.1-pro-preview | hdr_bitrate_lib | 1.94.1 | pass | 103/103 (100.0%) | pass | same |  |
| gemini-3.1-pro-preview | hdr_compare_lib | 1.94.1 | pass | 30/30 (100.0%) | pass | same |  |
| gemini-3.1-pro-preview | hex2bin_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| gemini-3.1-pro-preview | hsl_to_rgb_lib | 1.94.1 | pass | 66/66 (100.0%) | pass | same |  |
| gemini-3.1-pro-preview | hsv_to_rgb_lib | 1.94.1 | pass | 80/80 (100.0%) | pass | same |  |
| gemini-3.1-pro-preview | ima_parse_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| gemini-3.1-pro-preview | ldexp_q2_lib | 1.94.1 | pass | 62/62 (100.0%) | pass | same |  |
| gemini-3.1-pro-preview | max_size_frame_lib | 1.94.1 | pass | 85/85 (100.0%) | pass | same |  |
| gemini-3.1-pro-preview | md5_digest_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| gemini-3.1-pro-preview | merge_sort_lib | 1.94.1 | pass | 4/4 (100.0%) | pass | same |  |
| gemini-3.1-pro-preview | next_double_lib | 1.94.1 | pass | 75/75 (100.0%) | pass | same |  |
| gemini-3.1-pro-preview | normalize_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| gemini-3.1-pro-preview | pow43_lib | 1.94.1 | pass | 83/83 (100.0%) | pass | same |  |
| gemini-3.1-pro-preview | premultiply_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| gemini-3.1-pro-preview | read_side_info_lib | 1.94.1 | build failed |  | fail | same |  |
| gemini-3.1-pro-preview | rev16_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| gemini-3.1-pro-preview | rgb_to_hsv_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| gemini-3.1-pro-preview | synth_pair_lib | 1.94.1 | pass | 3/3 (100.0%) | pass | same |  |
| gemini-3.1-pro-preview | tfm_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| gemini-3.1-pro-preview | to_barycentric_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| gemini-3.1-pro-preview | tritanopia_lib | 1.94.1 | pass | 4/4 (100.0%) | pass | same |  |
| gemini-3.1-pro-preview | update_frame_header_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| gemini-3.1-pro-preview | update_md5_lib | 1.94.1 | pass | 0/0 (n/a) | pass | same |  |
| gemini-3.1-pro-preview | wcscat_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| gpt-5.4 | 001_helloworld_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| gpt-5.4 | 003_string_slicing_lib | 1.94.1 | pass | 7/7 (100.0%) | pass | same |  |
| gpt-5.4 | 004_nineality_sieve_lib | 1.94.1 | pass | 2/2 (100.0%) | pass | same |  |
| gpt-5.4 | 005_static_loop_lib | 1.94.1 | pass | 3/3 (100.0%) | pass | same |  |
| gpt-5.4 | 006_static_alias_lib | 1.94.1 | pass | 3/3 (100.0%) | pass | same |  |
| gpt-5.4 | 007_errno_pow_lib | 1.94.1 | pass | 7/7 (100.0%) | pass | same |  |
| gpt-5.4 | 008_long_run_lib | 1.94.1 | pass | 0/0 (n/a) | pass | same |  |
| gpt-5.4 | 009_stack_buffer_overflow_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| gpt-5.4 | 010_integer_overflow_lib | 1.94.1 | pass | 2/2 (100.0%) | pass | same |  |
| gpt-5.4 | 011_uninit_char_ptr_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| gpt-5.4 | 012_uninit_int_ptr_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| gpt-5.4 | 013_poor_quality_addition_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| gpt-5.4 | 014_dead_code_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| gpt-5.4 | 015_return_stack_buffer_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| gpt-5.4 | 016_divide_by_zero_float_lib | 1.94.1 | pass | 3/3 (100.0%) | pass | same |  |
| gpt-5.4 | 017_signed_length_confusion_lib | 1.94.1 | pass | 6/6 (100.0%) | pass | same |  |
| gpt-5.4 | 018_stack_buffer_overflow_loop1_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| gpt-5.4 | 019_integer_overflow_char_max_multiply_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| gpt-5.4 | 020_stack_linked_list_lib | 1.94.1 | pass | 4/4 (100.0%) | pass | same |  |
| gpt-5.4 | 021_complex_goto_lib | 1.94.1 | pass | 30/30 (100.0%) | pass | same |  |
| gpt-5.4 | 022_stdlib_div_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| gpt-5.4 | 023_struct_and_errno_lib | 1.94.1 | fail | 5/6 (83.3%) | fail | same |  |
| gpt-5.4 | 024_struct_and_static_lib | 1.94.1 | pass | 2/2 (100.0%) | pass | same |  |
| gpt-5.4 | 025_struct_and_errno_and_static_lib | 1.94.1 | fail | 5/6 (83.3%) | fail | same |  |
| gpt-5.4 | 026_goto_and_static_lib | 1.94.1 | pass | 6/6 (100.0%) | pass | same |  |
| gpt-5.4 | 027_ctype_ascii_lib | 1.94.1 | fail | 19/20 (95.0%) | fail | same |  |
| gpt-5.4 | 028_strchr_lib | 1.94.1 | pass | 2/2 (100.0%) | pass | same |  |
| gpt-5.4 | 029_strcspn_lib | 1.94.1 | pass | 6/6 (100.0%) | pass | same |  |
| gpt-5.4 | 030_mutable_buffer_overlap_extrahard_lib | 1.94.1 | pass | 4/4 (100.0%) | pass | same |  |
| gpt-5.4 | 031_disjoint_arrays_lib | 1.94.1 | pass | 4/4 (100.0%) | pass | same |  |
| gpt-5.4 | 032_comma_operator_lib | 1.94.1 | pass | 2/2 (100.0%) | pass | same |  |
| gpt-5.4 | 033_bitfield_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| gpt-5.4 | 034_cast_to_char_ptr_int_lib | 1.94.1 | pass | 4/4 (100.0%) | pass | same |  |
| gpt-5.4 | 035_cast_to_char_ptr_float_lib | 1.94.1 | pass | 6/6 (100.0%) | pass | same |  |
| gpt-5.4 | 036_cast_to_char_ptr_struct_lib | 1.94.1 | pass | 2/2 (100.0%) | pass | same |  |
| gpt-5.4 | 037_cast_to_char_ptr_int_no_strict_aliasing_lib | 1.94.1 | pass | 4/4 (100.0%) | pass | same |  |
| gpt-5.4 | 038_cast_to_char_ptr_float_no_strict_aliasing_lib | 1.94.1 | pass | 6/6 (100.0%) | pass | same |  |
| gpt-5.4 | 039_cast_to_char_ptr_struct_no_strict_aliasing_lib | 1.94.1 | pass | 2/2 (100.0%) | pass | same |  |
| gpt-5.4 | 040_storage_class_auto_lib | 1.94.1 | pass | 2/2 (100.0%) | pass | same |  |
| gpt-5.4 | 041_storage_class_register_lib | 1.94.1 | pass | 2/2 (100.0%) | pass | same |  |
| gpt-5.4 | 042_float_union_lib | 1.94.1 | build failed |  | fail | same |  |
| gpt-5.4 | 043_iso646_and_digraphs_lib | 1.94.1 | pass | 8/8 (100.0%) | pass | same |  |
| gpt-5.4 | bin2hex_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| gpt-5.4 | bitwriter_add_lib | 1.94.1 | pass | 3/3 (100.0%) | pass | same |  |
| gpt-5.4 | collided_lib | 1.94.1 | pass | 8/8 (100.0%) | pass | same |  |
| gpt-5.4 | colourblind_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| gpt-5.4 | contrast_ratio_lib | 1.94.1 | pass | 16/16 (100.0%) | fail | differs | T3 |
| gpt-5.4 | crc16_lib | 1.94.1 | pass | 3/3 (100.0%) | pass | same |  |
| gpt-5.4 | dequantize_granule_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| gpt-5.4 | div_euclid_lib | 1.94.1 | pass | 10/10 (100.0%) | pass | same |  |
| gpt-5.4 | encode_quant_lib | 1.94.1 | build failed |  | fail | same |  |
| gpt-5.4 | flac_validate_lib | 1.94.1 | pass | 6/6 (100.0%) | pass | same |  |
| gpt-5.4 | flip_horizontal_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| gpt-5.4 | float2half_lib | 1.94.1 | build failed |  | fail | same |  |
| gpt-5.4 | gaussian_kernel_lib | 1.94.1 | pass | 4/4 (100.0%) | pass | same |  |
| gpt-5.4 | half2float_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| gpt-5.4 | hdr_bitrate_lib | 1.94.1 | pass | 103/103 (100.0%) | pass | same |  |
| gpt-5.4 | hdr_compare_lib | 1.94.1 | pass | 30/30 (100.0%) | pass | same |  |
| gpt-5.4 | hex2bin_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| gpt-5.4 | hsl_to_rgb_lib | 1.94.1 | fail | 64/66 (97.0%) | fail | same |  |
| gpt-5.4 | hsv_to_rgb_lib | 1.94.1 | pass | 80/80 (100.0%) | pass | same |  |
| gpt-5.4 | ima_parse_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| gpt-5.4 | ldexp_q2_lib | 1.94.1 | pass | 62/62 (100.0%) | pass | same |  |
| gpt-5.4 | max_size_frame_lib | 1.94.1 | pass | 85/85 (100.0%) | pass | same |  |
| gpt-5.4 | md5_digest_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| gpt-5.4 | merge_sort_lib | 1.94.1 | fail | 2/4 (50.0%) | fail | same |  |
| gpt-5.4 | next_double_lib | 1.94.1 | pass | 75/75 (100.0%) | pass | same |  |
| gpt-5.4 | normalize_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| gpt-5.4 | pow43_lib | 1.94.1 | pass | 83/83 (100.0%) | fail | differs | T3 |
| gpt-5.4 | premultiply_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| gpt-5.4 | read_side_info_lib | 1.94.1 | pass | 4/4 (100.0%) | pass | same |  |
| gpt-5.4 | rev16_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| gpt-5.4 | rgb_to_hsv_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| gpt-5.4 | synth_pair_lib | 1.94.1 | pass | 3/3 (100.0%) | pass | same |  |
| gpt-5.4 | tfm_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| gpt-5.4 | to_barycentric_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| gpt-5.4 | tritanopia_lib | 1.94.1 | pass | 4/4 (100.0%) | pass | same |  |
| gpt-5.4 | update_frame_header_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| gpt-5.4 | update_md5_lib | 1.94.1 | pass | 0/0 (n/a) | pass | same |  |
| gpt-5.4 | wcscat_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| kimi | 001_helloworld_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| kimi | 003_string_slicing_lib | 1.94.1 | fail | 4/7 (57.1%) | fail | same |  |
| kimi | 004_nineality_sieve_lib | 1.94.1 | pass | 2/2 (100.0%) | pass | same |  |
| kimi | 005_static_loop_lib | 1.94.1 | pass | 3/3 (100.0%) | pass | same |  |
| kimi | 006_static_alias_lib | 1.94.1 | build failed |  | fail | same |  |
| kimi | 007_errno_pow_lib | 1.94.1 | pass | 7/7 (100.0%) | pass | same |  |
| kimi | 008_long_run_lib | 1.94.1 | pass | 0/0 (n/a) | pass | same |  |
| kimi | 009_stack_buffer_overflow_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| kimi | 010_integer_overflow_lib | 1.94.1 | pass | 2/2 (100.0%) | pass | same |  |
| kimi | 011_uninit_char_ptr_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| kimi | 012_uninit_int_ptr_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| kimi | 013_poor_quality_addition_lib | 1.94.1 | build failed |  | fail | same |  |
| kimi | 014_dead_code_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| kimi | 015_return_stack_buffer_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| kimi | 016_divide_by_zero_float_lib | 1.94.1 | build failed |  | fail | same |  |
| kimi | 017_signed_length_confusion_lib | 1.94.1 | fail | 5/6 (83.3%) | fail | same |  |
| kimi | 018_stack_buffer_overflow_loop1_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| kimi | 019_integer_overflow_char_max_multiply_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| kimi | 020_stack_linked_list_lib | 1.94.1 | pass | 4/4 (100.0%) | pass | same |  |
| kimi | 021_complex_goto_lib | 1.94.1 | fail | 11/30 (36.7%) | fail | same |  |
| kimi | 022_stdlib_div_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| kimi | 023_struct_and_errno_lib | 1.94.1 | fail | 5/6 (83.3%) | fail | same |  |
| kimi | 024_struct_and_static_lib | 1.94.1 | pass | 2/2 (100.0%) | pass | same |  |
| kimi | 025_struct_and_errno_and_static_lib | 1.94.1 | fail | 5/6 (83.3%) | fail | same |  |
| kimi | 026_goto_and_static_lib | 1.94.1 | pass | 6/6 (100.0%) | pass | same |  |
| kimi | 027_ctype_ascii_lib | 1.94.1 | fail | 10/20 (50.0%) | fail | same |  |
| kimi | 028_strchr_lib | 1.94.1 | pass | 2/2 (100.0%) | pass | same |  |
| kimi | 029_strcspn_lib | 1.94.1 | pass | 6/6 (100.0%) | pass | same |  |
| kimi | 030_mutable_buffer_overlap_extrahard_lib | 1.94.1 | build failed |  | fail | same |  |
| kimi | 031_disjoint_arrays_lib | 1.94.1 | pass | 4/4 (100.0%) | pass | same |  |
| kimi | 032_comma_operator_lib | 1.94.1 | pass | 2/2 (100.0%) | pass | same |  |
| kimi | 033_bitfield_lib | 1.94.1 | build failed |  | fail | same |  |
| kimi | 034_cast_to_char_ptr_int_lib | 1.94.1 | pass | 4/4 (100.0%) | pass | same |  |
| kimi | 035_cast_to_char_ptr_float_lib | 1.94.1 | pass | 6/6 (100.0%) | pass | same |  |
| kimi | 036_cast_to_char_ptr_struct_lib | 1.94.1 | pass | 2/2 (100.0%) | pass | same |  |
| kimi | 037_cast_to_char_ptr_int_no_strict_aliasing_lib | 1.94.1 | pass | 4/4 (100.0%) | pass | same |  |
| kimi | 038_cast_to_char_ptr_float_no_strict_aliasing_lib | 1.94.1 | pass | 6/6 (100.0%) | pass | same |  |
| kimi | 039_cast_to_char_ptr_struct_no_strict_aliasing_lib | 1.94.1 | pass | 2/2 (100.0%) | pass | same |  |
| kimi | 040_storage_class_auto_lib | 1.94.1 | pass | 2/2 (100.0%) | pass | same |  |
| kimi | 041_storage_class_register_lib | 1.94.1 | pass | 2/2 (100.0%) | pass | same |  |
| kimi | 042_float_union_lib | 1.94.1 | fail | 0/5 (0.0%) | fail | same |  |
| kimi | 043_iso646_and_digraphs_lib | 1.94.1 | pass | 8/8 (100.0%) | pass | same |  |
| kimi | bin2hex_lib | 1.94.1 | build failed |  | fail | same |  |
| kimi | bitwriter_add_lib | 1.94.1 | pass | 3/3 (100.0%) | pass | same |  |
| kimi | collided_lib | 1.94.1 | pass | 8/8 (100.0%) | pass | same |  |
| kimi | colourblind_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| kimi | contrast_ratio_lib | 1.94.1 | pass | 16/16 (100.0%) | fail | differs | T3 |
| kimi | crc16_lib | 1.94.1 | pass | 3/3 (100.0%) | pass | same |  |
| kimi | dequantize_granule_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| kimi | div_euclid_lib | 1.94.1 | pass | 10/10 (100.0%) | pass | same |  |
| kimi | encode_quant_lib | 1.94.1 | pass | 23/23 (100.0%) | pass | same |  |
| kimi | flac_validate_lib | 1.94.1 | pass | 6/6 (100.0%) | pass | same |  |
| kimi | flip_horizontal_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| kimi | float2half_lib | 1.94.1 | pass | 24/24 (100.0%) | pass | same |  |
| kimi | gaussian_kernel_lib | 1.94.1 | pass | 4/4 (100.0%) | pass | same |  |
| kimi | half2float_lib | 1.94.1 | build failed |  | fail | same |  |
| kimi | hdr_bitrate_lib | 1.94.1 | pass | 103/103 (100.0%) | pass | same |  |
| kimi | hdr_compare_lib | 1.94.1 | pass | 30/30 (100.0%) | pass | same |  |
| kimi | hex2bin_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| kimi | hsl_to_rgb_lib | 1.94.1 | fail | 53/66 (80.3%) | fail | same |  |
| kimi | hsv_to_rgb_lib | 1.94.1 | pass | 80/80 (100.0%) | pass | same |  |
| kimi | ima_parse_lib | 1.94.1 | build failed |  | fail | same |  |
| kimi | ldexp_q2_lib | 1.94.1 | pass | 62/62 (100.0%) | pass | same |  |
| kimi | max_size_frame_lib | 1.94.1 | pass | 85/85 (100.0%) | pass | same |  |
| kimi | md5_digest_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| kimi | merge_sort_lib | 1.94.1 | build failed |  | fail | same |  |
| kimi | next_double_lib | 1.94.1 | pass | 75/75 (100.0%) | pass | same |  |
| kimi | normalize_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| kimi | pow43_lib | 1.94.1 | pass | 83/83 (100.0%) | pass | same |  |
| kimi | premultiply_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| kimi | read_side_info_lib | 1.94.1 | pass | 4/4 (100.0%) | pass | same |  |
| kimi | rev16_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| kimi | rgb_to_hsv_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| kimi | synth_pair_lib | 1.94.1 | pass | 3/3 (100.0%) | pass | same |  |
| kimi | tfm_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| kimi | to_barycentric_lib | 1.94.1 | build failed |  | fail | same |  |
| kimi | tritanopia_lib | 1.94.1 | pass | 4/4 (100.0%) | pass | same |  |
| kimi | update_frame_header_lib | 1.94.1 | fail | 2/5 (40.0%) | fail | same |  |
| kimi | update_md5_lib | 1.94.1 | pass | 0/0 (n/a) | pass | same |  |
| kimi | wcscat_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| kiro | 001_helloworld_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| kiro | 003_string_slicing_lib | 1.94.1 | pass | 7/7 (100.0%) | pass | same |  |
| kiro | 004_nineality_sieve_lib | 1.94.1 | pass | 2/2 (100.0%) | pass | same |  |
| kiro | 005_static_loop_lib | 1.94.1 | pass | 3/3 (100.0%) | pass | same |  |
| kiro | 006_static_alias_lib | 1.94.1 | pass | 3/3 (100.0%) | pass | same |  |
| kiro | 007_errno_pow_lib | 1.94.1 | pass | 7/7 (100.0%) | pass | same |  |
| kiro | 008_long_run_lib | 1.94.1 | pass | 0/0 (n/a) | pass | same |  |
| kiro | 009_stack_buffer_overflow_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| kiro | 010_integer_overflow_lib | 1.94.1 | pass | 2/2 (100.0%) | pass | same |  |
| kiro | 011_uninit_char_ptr_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| kiro | 012_uninit_int_ptr_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| kiro | 013_poor_quality_addition_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| kiro | 014_dead_code_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| kiro | 015_return_stack_buffer_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| kiro | 016_divide_by_zero_float_lib | 1.94.1 | pass | 3/3 (100.0%) | pass | same |  |
| kiro | 017_signed_length_confusion_lib | 1.94.1 | pass | 6/6 (100.0%) | pass | same |  |
| kiro | 018_stack_buffer_overflow_loop1_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| kiro | 019_integer_overflow_char_max_multiply_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| kiro | 020_stack_linked_list_lib | 1.94.1 | pass | 4/4 (100.0%) | pass | same |  |
| kiro | 021_complex_goto_lib | 1.94.1 | pass | 30/30 (100.0%) | pass | same |  |
| kiro | 022_stdlib_div_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| kiro | 023_struct_and_errno_lib | 1.94.1 | pass | 6/6 (100.0%) | pass | same |  |
| kiro | 024_struct_and_static_lib | 1.94.1 | pass | 2/2 (100.0%) | pass | same |  |
| kiro | 025_struct_and_errno_and_static_lib | 1.94.1 | pass | 6/6 (100.0%) | pass | same |  |
| kiro | 026_goto_and_static_lib | 1.94.1 | pass | 6/6 (100.0%) | pass | same |  |
| kiro | 027_ctype_ascii_lib | 1.94.1 | pass | 20/20 (100.0%) | pass | same |  |
| kiro | 028_strchr_lib | 1.94.1 | pass | 2/2 (100.0%) | pass | same |  |
| kiro | 029_strcspn_lib | 1.94.1 | pass | 6/6 (100.0%) | pass | same |  |
| kiro | 030_mutable_buffer_overlap_extrahard_lib | 1.94.1 | pass | 4/4 (100.0%) | pass | same |  |
| kiro | 031_disjoint_arrays_lib | 1.94.1 | pass | 4/4 (100.0%) | pass | same |  |
| kiro | 032_comma_operator_lib | 1.94.1 | pass | 2/2 (100.0%) | pass | same |  |
| kiro | 033_bitfield_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| kiro | 034_cast_to_char_ptr_int_lib | 1.94.1 | pass | 4/4 (100.0%) | pass | same |  |
| kiro | 035_cast_to_char_ptr_float_lib | 1.94.1 | pass | 6/6 (100.0%) | pass | same |  |
| kiro | 036_cast_to_char_ptr_struct_lib | 1.94.1 | pass | 2/2 (100.0%) | pass | same |  |
| kiro | 037_cast_to_char_ptr_int_no_strict_aliasing_lib | 1.94.1 | pass | 4/4 (100.0%) | pass | same |  |
| kiro | 038_cast_to_char_ptr_float_no_strict_aliasing_lib | 1.94.1 | pass | 6/6 (100.0%) | pass | same |  |
| kiro | 039_cast_to_char_ptr_struct_no_strict_aliasing_lib | 1.94.1 | pass | 2/2 (100.0%) | pass | same |  |
| kiro | 040_storage_class_auto_lib | 1.94.1 | pass | 2/2 (100.0%) | pass | same |  |
| kiro | 041_storage_class_register_lib | 1.94.1 | pass | 2/2 (100.0%) | pass | same |  |
| kiro | 042_float_union_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| kiro | 043_iso646_and_digraphs_lib | 1.94.1 | pass | 8/8 (100.0%) | pass | same |  |
| kiro | bin2hex_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| kiro | bitwriter_add_lib | 1.94.1 | pass | 3/3 (100.0%) | pass | same |  |
| kiro | collided_lib | 1.94.1 | pass | 8/8 (100.0%) | pass | same |  |
| kiro | colourblind_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| kiro | contrast_ratio_lib | 1.94.1 | pass | 16/16 (100.0%) | pass | same |  |
| kiro | crc16_lib | 1.94.1 | pass | 3/3 (100.0%) | pass | same |  |
| kiro | dequantize_granule_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| kiro | div_euclid_lib | 1.94.1 | pass | 10/10 (100.0%) | pass | same |  |
| kiro | encode_quant_lib | 1.94.1 | pass | 23/23 (100.0%) | pass | same |  |
| kiro | flac_validate_lib | 1.94.1 | pass | 6/6 (100.0%) | pass | same |  |
| kiro | flip_horizontal_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| kiro | float2half_lib | 1.94.1 | pass | 24/24 (100.0%) | pass | same |  |
| kiro | gaussian_kernel_lib | 1.94.1 | pass | 4/4 (100.0%) | pass | same |  |
| kiro | half2float_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| kiro | hdr_bitrate_lib | 1.94.1 | pass | 103/103 (100.0%) | pass | same |  |
| kiro | hdr_compare_lib | 1.94.1 | pass | 30/30 (100.0%) | pass | same |  |
| kiro | hex2bin_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| kiro | hsl_to_rgb_lib | 1.94.1 | pass | 66/66 (100.0%) | pass | same |  |
| kiro | hsv_to_rgb_lib | 1.94.1 | pass | 80/80 (100.0%) | pass | same |  |
| kiro | ima_parse_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| kiro | ldexp_q2_lib | 1.94.1 | pass | 62/62 (100.0%) | pass | same |  |
| kiro | max_size_frame_lib | 1.94.1 | pass | 85/85 (100.0%) | pass | same |  |
| kiro | md5_digest_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| kiro | merge_sort_lib | 1.94.1 | pass | 4/4 (100.0%) | pass | same |  |
| kiro | next_double_lib | 1.94.1 | pass | 75/75 (100.0%) | pass | same |  |
| kiro | normalize_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| kiro | pow43_lib | 1.94.1 | pass | 83/83 (100.0%) | pass | same |  |
| kiro | premultiply_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| kiro | read_side_info_lib | 1.94.1 | pass | 4/4 (100.0%) | pass | same |  |
| kiro | rev16_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| kiro | rgb_to_hsv_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| kiro | synth_pair_lib | 1.94.1 | pass | 3/3 (100.0%) | pass | same |  |
| kiro | tfm_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| kiro | to_barycentric_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| kiro | tritanopia_lib | 1.94.1 | pass | 4/4 (100.0%) | pass | same |  |
| kiro | update_frame_header_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| kiro | update_md5_lib | 1.94.1 | pass | 0/0 (n/a) | pass | same |  |
| kiro | wcscat_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| laertes | 001_helloworld_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| laertes | 003_string_slicing_lib | 1.94.1 | pass | 7/7 (100.0%) | pass | same |  |
| laertes | 004_nineality_sieve_lib | 1.94.1 | pass | 2/2 (100.0%) | pass | same |  |
| laertes | 005_static_loop_lib | 1.94.1 | pass | 3/3 (100.0%) | pass | same |  |
| laertes | 006_static_alias_lib | 1.94.1 | build failed |  | fail | same |  |
| laertes | 007_errno_pow_lib | 1.94.1 | pass | 7/7 (100.0%) | pass | same |  |
| laertes | 008_long_run_lib | 1.94.1 | pass | 0/0 (n/a) | pass | same |  |
| laertes | 009_stack_buffer_overflow_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| laertes | 010_integer_overflow_lib | 1.94.1 | pass | 2/2 (100.0%) | pass | same |  |
| laertes | 011_uninit_char_ptr_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| laertes | 012_uninit_int_ptr_lib | 1.94.1 | build failed |  | fail | same |  |
| laertes | 013_poor_quality_addition_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| laertes | 014_dead_code_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| laertes | 015_return_stack_buffer_lib | 1.94.1 | build failed |  | pass | differs | T1 |
| laertes | 016_divide_by_zero_float_lib | 1.94.1 | pass | 3/3 (100.0%) | pass | same |  |
| laertes | 017_signed_length_confusion_lib | 1.94.1 | build failed |  | pass | differs | T1 |
| laertes | 018_stack_buffer_overflow_loop1_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| laertes | 019_integer_overflow_char_max_multiply_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| laertes | 020_stack_linked_list_lib | 1.94.1 | pass | 4/4 (100.0%) | pass | same |  |
| laertes | 021_complex_goto_lib | 1.94.1 | pass | 30/30 (100.0%) | pass | same |  |
| laertes | 022_stdlib_div_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| laertes | 023_struct_and_errno_lib | 1.94.1 | build failed |  | pass | differs | T1 |
| laertes | 024_struct_and_static_lib | 1.94.1 | build failed |  | pass | differs | T1 |
| laertes | 025_struct_and_errno_and_static_lib | 1.94.1 | build failed |  | pass | differs | T1 |
| laertes | 026_goto_and_static_lib | 1.94.1 | pass | 6/6 (100.0%) | pass | same |  |
| laertes | 027_ctype_ascii_lib | 1.94.1 | pass | 20/20 (100.0%) | pass | same |  |
| laertes | 028_strchr_lib | 1.94.1 | pass | 2/2 (100.0%) | pass | same |  |
| laertes | 029_strcspn_lib | 1.94.1 | pass | 6/6 (100.0%) | pass | same |  |
| laertes | 030_mutable_buffer_overlap_extrahard_lib | 1.94.1 | pass | 4/4 (100.0%) | pass | same |  |
| laertes | 031_disjoint_arrays_lib | 1.94.1 | build failed |  | pass | differs | T1 |
| laertes | 032_comma_operator_lib | 1.94.1 | pass | 2/2 (100.0%) | pass | same |  |
| laertes | 033_bitfield_lib | 1.94.1 | build failed |  | pass | differs | T1 |
| laertes | 034_cast_to_char_ptr_int_lib | 1.94.1 | build failed |  | pass | differs | T1 |
| laertes | 035_cast_to_char_ptr_float_lib | 1.94.1 | build failed |  | pass | differs | T1 |
| laertes | 036_cast_to_char_ptr_struct_lib | 1.94.1 | build failed |  | pass | differs | T1 |
| laertes | 037_cast_to_char_ptr_int_no_strict_aliasing_lib | 1.94.1 | build failed |  | pass | differs | T1 |
| laertes | 038_cast_to_char_ptr_float_no_strict_aliasing_lib | 1.94.1 | build failed |  | pass | differs | T1 |
| laertes | 039_cast_to_char_ptr_struct_no_strict_aliasing_lib | 1.94.1 | build failed |  | pass | differs | T1 |
| laertes | 040_storage_class_auto_lib | 1.94.1 | pass | 2/2 (100.0%) | pass | same |  |
| laertes | 041_storage_class_register_lib | 1.94.1 | pass | 2/2 (100.0%) | pass | same |  |
| laertes | 042_float_union_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| laertes | 043_iso646_and_digraphs_lib | 1.94.1 | pass | 8/8 (100.0%) | pass | same |  |
| laertes | bin2hex_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| laertes | bitwriter_add_lib | 1.94.1 | pass | 3/3 (100.0%) | pass | same |  |
| laertes | collided_lib | 1.94.1 | pass | 8/8 (100.0%) | pass | same |  |
| laertes | colourblind_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| laertes | contrast_ratio_lib | 1.94.1 | pass | 16/16 (100.0%) | pass | same |  |
| laertes | crc16_lib | 1.94.1 | pass | 3/3 (100.0%) | pass | same |  |
| laertes | dequantize_granule_lib | 1.94.1 | pass | 1/1 (100.0%) | pass | same |  |
| laertes | div_euclid_lib | 1.94.1 | pass | 10/10 (100.0%) | pass | same |  |
| laertes | encode_quant_lib | 1.94.1 | pass | 23/23 (100.0%) | pass | same |  |
| laertes | flac_validate_lib | 1.94.1 | pass | 6/6 (100.0%) | pass | same |  |
| laertes | flip_horizontal_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| laertes | float2half_lib | 1.94.1 | pass | 24/24 (100.0%) | pass | same |  |
| laertes | gaussian_kernel_lib | 1.94.1 | pass | 4/4 (100.0%) | pass | same |  |
| laertes | half2float_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| laertes | hdr_bitrate_lib | 1.94.1 | pass | 103/103 (100.0%) | pass | same |  |
| laertes | hdr_compare_lib | 1.94.1 | pass | 30/30 (100.0%) | pass | same |  |
| laertes | hex2bin_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| laertes | hsl_to_rgb_lib | 1.94.1 | pass | 66/66 (100.0%) | pass | same |  |
| laertes | hsv_to_rgb_lib | 1.94.1 | pass | 80/80 (100.0%) | pass | same |  |
| laertes | ima_parse_lib | 1.94.1 | build failed |  | pass | differs | T1 |
| laertes | ldexp_q2_lib | 1.94.1 | pass | 62/62 (100.0%) | pass | same |  |
| laertes | max_size_frame_lib | 1.94.1 | pass | 85/85 (100.0%) | pass | same |  |
| laertes | md5_digest_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| laertes | merge_sort_lib | 1.94.1 | pass | 4/4 (100.0%) | pass | same |  |
| laertes | next_double_lib | 1.94.1 | build failed |  | pass | differs | T1 |
| laertes | normalize_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| laertes | pow43_lib | 1.94.1 | pass | 83/83 (100.0%) | pass | same |  |
| laertes | premultiply_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| laertes | read_side_info_lib | 1.94.1 | build failed |  | pass | differs | T1 |
| laertes | rev16_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| laertes | rgb_to_hsv_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| laertes | synth_pair_lib | 1.94.1 | pass | 3/3 (100.0%) | pass | same |  |
| laertes | tfm_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| laertes | to_barycentric_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| laertes | tritanopia_lib | 1.94.1 | build failed |  | pass | differs | T1 |
| laertes | update_frame_header_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| laertes | update_md5_lib | 1.94.1 | build failed |  | fail | same |  |
| laertes | wcscat_lib | 1.94.1 | pass | 5/5 (100.0%) | pass | same |  |
| smartc2rust | 001_helloworld_lib | 1.94.1 | build failed |  | fail | same |  |
| smartc2rust | 003_string_slicing_lib | 1.94.1 | build failed |  | fail | same |  |
| smartc2rust | 004_nineality_sieve_lib | 1.94.1 | build failed |  | fail | same |  |
| smartc2rust | 005_static_loop_lib | 1.94.1 | build failed |  | fail | same |  |
| smartc2rust | 006_static_alias_lib | 1.94.1 | build failed |  | fail | same |  |
| smartc2rust | 007_errno_pow_lib | 1.94.1 | build failed |  | fail | same |  |
| smartc2rust | 008_long_run_lib | 1.94.1 | build failed |  | fail | same |  |
| smartc2rust | 009_stack_buffer_overflow_lib | 1.94.1 | build failed |  | fail | same |  |
| smartc2rust | 010_integer_overflow_lib | 1.94.1 | build failed |  | fail | same |  |
| smartc2rust | 011_uninit_char_ptr_lib | 1.94.1 | build failed |  | fail | same |  |
| smartc2rust | 012_uninit_int_ptr_lib | 1.94.1 | build failed |  | fail | same |  |
| smartc2rust | 013_poor_quality_addition_lib | 1.94.1 | build failed |  | fail | same |  |
| smartc2rust | 014_dead_code_lib | 1.94.1 | build failed |  | fail | same |  |
| smartc2rust | 015_return_stack_buffer_lib | 1.94.1 | build failed |  | fail | same |  |
| smartc2rust | 016_divide_by_zero_float_lib | 1.94.1 | build failed |  | fail | same |  |
| smartc2rust | 017_signed_length_confusion_lib | 1.94.1 | build failed |  | fail | same |  |
| smartc2rust | 018_stack_buffer_overflow_loop1_lib | 1.94.1 | build failed |  | fail | same |  |
| smartc2rust | 019_integer_overflow_char_max_multiply_lib | 1.94.1 | build failed |  | fail | same |  |
| smartc2rust | 020_stack_linked_list_lib | 1.94.1 | build failed |  | fail | same |  |
| smartc2rust | 021_complex_goto_lib | 1.94.1 | build failed |  | fail | same |  |
| smartc2rust | 022_stdlib_div_lib | 1.94.1 | build failed |  | fail | same |  |
| smartc2rust | 023_struct_and_errno_lib | 1.94.1 | build failed |  | fail | same |  |
| smartc2rust | 024_struct_and_static_lib | 1.94.1 | build failed |  | fail | same |  |
| smartc2rust | 025_struct_and_errno_and_static_lib | 1.94.1 | build failed |  | fail | same |  |
| smartc2rust | 026_goto_and_static_lib | 1.94.1 | build failed |  | fail | same |  |
| smartc2rust | 027_ctype_ascii_lib | 1.94.1 | build failed |  | fail | same |  |
| smartc2rust | 028_strchr_lib | 1.94.1 | build failed |  | fail | same |  |
| smartc2rust | 029_strcspn_lib | 1.94.1 | build failed |  | fail | same |  |
| smartc2rust | 030_mutable_buffer_overlap_extrahard_lib | 1.94.1 | build failed |  | fail | same |  |
| smartc2rust | 031_disjoint_arrays_lib | 1.94.1 | build failed |  | fail | same |  |
| smartc2rust | 032_comma_operator_lib | 1.94.1 | build failed |  | fail | same |  |
| smartc2rust | 033_bitfield_lib | 1.94.1 | build failed |  | fail | same |  |
| smartc2rust | 034_cast_to_char_ptr_int_lib | 1.94.1 | build failed |  | fail | same |  |
| smartc2rust | 035_cast_to_char_ptr_float_lib | 1.94.1 | build failed |  | fail | same |  |
| smartc2rust | 036_cast_to_char_ptr_struct_lib | 1.94.1 | build failed |  | fail | same |  |
| smartc2rust | 037_cast_to_char_ptr_int_no_strict_aliasing_lib | 1.94.1 | build failed |  | fail | same |  |
| smartc2rust | 038_cast_to_char_ptr_float_no_strict_aliasing_lib | 1.94.1 | build failed |  | fail | same |  |
| smartc2rust | 039_cast_to_char_ptr_struct_no_strict_aliasing_lib | 1.94.1 | build failed |  | fail | same |  |
| smartc2rust | 040_storage_class_auto_lib | 1.94.1 | build failed |  | fail | same |  |
| smartc2rust | 041_storage_class_register_lib | 1.94.1 | build failed |  | fail | same |  |
| smartc2rust | 042_float_union_lib | 1.94.1 | build failed |  | fail | same |  |
| smartc2rust | 043_iso646_and_digraphs_lib | 1.94.1 | build failed |  | fail | same |  |
| smartc2rust | bin2hex_lib | 1.94.1 | build failed |  | fail | same |  |
| smartc2rust | bitwriter_add_lib | 1.94.1 | build failed |  | fail | same |  |
| smartc2rust | collided_lib | 1.94.1 | build failed |  | fail | same |  |
| smartc2rust | colourblind_lib | 1.94.1 | build failed |  | fail | same |  |
| smartc2rust | contrast_ratio_lib | 1.94.1 | build failed |  | fail | same |  |
| smartc2rust | crc16_lib | 1.94.1 | build failed |  | fail | same |  |
| smartc2rust | dequantize_granule_lib | 1.94.1 | build failed |  | fail | same |  |
| smartc2rust | div_euclid_lib | 1.94.1 | build failed |  | fail | same |  |
| smartc2rust | encode_quant_lib | 1.94.1 | build failed |  | fail | same |  |
| smartc2rust | flac_validate_lib | 1.94.1 | build failed |  | fail | same |  |
| smartc2rust | flip_horizontal_lib | 1.94.1 | build failed |  | fail | same |  |
| smartc2rust | float2half_lib | 1.94.1 | build failed |  | fail | same |  |
| smartc2rust | gaussian_kernel_lib | 1.94.1 | build failed |  | fail | same |  |
| smartc2rust | half2float_lib | 1.94.1 | build failed |  | fail | same |  |
| smartc2rust | hdr_bitrate_lib | 1.94.1 | build failed |  | fail | same |  |
| smartc2rust | hdr_compare_lib | 1.94.1 | build failed |  | fail | same |  |
| smartc2rust | hex2bin_lib | 1.94.1 | build failed |  | fail | same |  |
| smartc2rust | hsl_to_rgb_lib | 1.94.1 | build failed |  | fail | same |  |
| smartc2rust | hsv_to_rgb_lib | 1.94.1 | build failed |  | fail | same |  |
| smartc2rust | ima_parse_lib | 1.94.1 | build failed |  | fail | same |  |
| smartc2rust | ldexp_q2_lib | 1.94.1 | build failed |  | fail | same |  |
| smartc2rust | max_size_frame_lib | 1.94.1 | build failed |  | fail | same |  |
| smartc2rust | md5_digest_lib | 1.94.1 | build failed |  | fail | same |  |
| smartc2rust | merge_sort_lib | 1.94.1 | build failed |  | fail | same |  |
| smartc2rust | next_double_lib | 1.94.1 | build failed |  | fail | same |  |
| smartc2rust | normalize_lib | 1.94.1 | build failed |  | fail | same |  |
| smartc2rust | pow43_lib | 1.94.1 | build failed |  | fail | same |  |
| smartc2rust | premultiply_lib | 1.94.1 | build failed |  | fail | same |  |
| smartc2rust | read_side_info_lib | 1.94.1 | build failed |  | fail | same |  |
| smartc2rust | rev16_lib | 1.94.1 | build failed |  | fail | same |  |
| smartc2rust | rgb_to_hsv_lib | 1.94.1 | build failed |  | fail | same |  |
| smartc2rust | synth_pair_lib | 1.94.1 | build failed |  | fail | same |  |
| smartc2rust | tfm_lib | 1.94.1 | build failed |  | fail | same |  |
| smartc2rust | to_barycentric_lib | 1.94.1 | build failed |  | fail | same |  |
| smartc2rust | tritanopia_lib | 1.94.1 | build failed |  | fail | same |  |
| smartc2rust | update_frame_header_lib | 1.94.1 | build failed |  | fail | same |  |
| smartc2rust | update_md5_lib | 1.94.1 | build failed |  | fail | same |  |
| smartc2rust | wcscat_lib | 1.94.1 | build failed |  | fail | same |  |

## Excluded

| translator | test case | reason |
|---|---|---|

## Build failures

| translator | test case | message |
|---|---|---|
| c2rust | 006_static_alias_lib | error[E0554]: `#![feature]` may not be used on the stable release channel |
| c2rust | 012_uninit_int_ptr_lib | error[E0554]: `#![feature]` may not be used on the stable release channel |
| c2rust | 015_return_stack_buffer_lib | error[E0554]: `#![feature]` may not be used on the stable release channel |
| c2rust | 017_signed_length_confusion_lib | error[E0554]: `#![feature]` may not be used on the stable release channel |
| c2rust | 023_struct_and_errno_lib | error[E0554]: `#![feature]` may not be used on the stable release channel |
| c2rust | 024_struct_and_static_lib | error[E0554]: `#![feature]` may not be used on the stable release channel |
| c2rust | 025_struct_and_errno_and_static_lib | error[E0554]: `#![feature]` may not be used on the stable release channel |
| c2rust | 031_disjoint_arrays_lib | error[E0554]: `#![feature]` may not be used on the stable release channel |
| c2rust | 033_bitfield_lib | error[E0554]: `#![feature]` may not be used on the stable release channel |
| c2rust | 034_cast_to_char_ptr_int_lib | error[E0554]: `#![feature]` may not be used on the stable release channel |
| c2rust | 035_cast_to_char_ptr_float_lib | error[E0554]: `#![feature]` may not be used on the stable release channel |
| c2rust | 036_cast_to_char_ptr_struct_lib | error[E0554]: `#![feature]` may not be used on the stable release channel |
| c2rust | 037_cast_to_char_ptr_int_no_strict_aliasing_lib | error[E0554]: `#![feature]` may not be used on the stable release channel |
| c2rust | 038_cast_to_char_ptr_float_no_strict_aliasing_lib | error[E0554]: `#![feature]` may not be used on the stable release channel |
| c2rust | 039_cast_to_char_ptr_struct_no_strict_aliasing_lib | error[E0554]: `#![feature]` may not be used on the stable release channel |
| c2rust | ima_parse_lib | error[E0554]: `#![feature]` may not be used on the stable release channel |
| c2rust | next_double_lib | error[E0554]: `#![feature]` may not be used on the stable release channel |
| c2rust | read_side_info_lib | error[E0554]: `#![feature]` may not be used on the stable release channel |
| c2rust | tritanopia_lib | error[E0554]: `#![feature]` may not be used on the stable release channel |
| c2rust | update_md5_lib | error[E0554]: `#![feature]` may not be used on the stable release channel |
| c2saferrust | 006_static_alias_lib | error[E0554]: `#![feature]` may not be used on the stable release channel |
| c2saferrust | 012_uninit_int_ptr_lib | error[E0554]: `#![feature]` may not be used on the stable release channel |
| c2saferrust | 015_return_stack_buffer_lib | error[E0554]: `#![feature]` may not be used on the stable release channel |
| c2saferrust | 017_signed_length_confusion_lib | error[E0554]: `#![feature]` may not be used on the stable release channel |
| c2saferrust | 023_struct_and_errno_lib | error[E0554]: `#![feature]` may not be used on the stable release channel |
| c2saferrust | 024_struct_and_static_lib | error[E0554]: `#![feature]` may not be used on the stable release channel |
| c2saferrust | 025_struct_and_errno_and_static_lib | error[E0554]: `#![feature]` may not be used on the stable release channel |
| c2saferrust | 031_disjoint_arrays_lib | error[E0554]: `#![feature]` may not be used on the stable release channel |
| c2saferrust | 033_bitfield_lib | error[E0554]: `#![feature]` may not be used on the stable release channel |
| c2saferrust | 034_cast_to_char_ptr_int_lib | error[E0554]: `#![feature]` may not be used on the stable release channel |
| c2saferrust | 035_cast_to_char_ptr_float_lib | error[E0554]: `#![feature]` may not be used on the stable release channel |
| c2saferrust | 036_cast_to_char_ptr_struct_lib | error[E0554]: `#![feature]` may not be used on the stable release channel |
| c2saferrust | 037_cast_to_char_ptr_int_no_strict_aliasing_lib | error[E0554]: `#![feature]` may not be used on the stable release channel |
| c2saferrust | 038_cast_to_char_ptr_float_no_strict_aliasing_lib | error[E0554]: `#![feature]` may not be used on the stable release channel |
| c2saferrust | 039_cast_to_char_ptr_struct_no_strict_aliasing_lib | error[E0554]: `#![feature]` may not be used on the stable release channel |
| c2saferrust | ima_parse_lib | error[E0554]: `#![feature]` may not be used on the stable release channel |
| c2saferrust | next_double_lib | error[E0554]: `#![feature]` may not be used on the stable release channel |
| c2saferrust | read_side_info_lib | error[E0554]: `#![feature]` may not be used on the stable release channel |
| c2saferrust | tritanopia_lib | error[E0554]: `#![feature]` may not be used on the stable release channel |
| c2saferrust | update_md5_lib | error[E0554]: `#![feature]` may not be used on the stable release channel |
| claude-cross-prompt | 001_helloworld_lib | no shared library libhello.so |
| claude-cross-prompt | 003_string_slicing_lib | no shared library libString_Slice.so |
| claude-cross-prompt | 004_nineality_sieve_lib | no shared library libSieve.so |
| claude-cross-prompt | 005_static_loop_lib | no shared library libStaticLoop.so |
| claude-cross-prompt | 006_static_alias_lib | no shared library libStaticAlias.so |
| claude-cross-prompt | 007_errno_pow_lib | no shared library libpow.so |
| claude-cross-prompt | 008_long_run_lib | no shared library liblong.so |
| claude-cross-prompt | 009_stack_buffer_overflow_lib | no shared library libdriver.so |
| claude-cross-prompt | 010_integer_overflow_lib | no shared library libdriver.so |
| claude-cross-prompt | 011_uninit_char_ptr_lib | no shared library libdriver.so |
| claude-cross-prompt | 012_uninit_int_ptr_lib | no shared library libdriver.so |
| claude-cross-prompt | 013_poor_quality_addition_lib | no shared library libdriver.so |
| claude-cross-prompt | 014_dead_code_lib | no shared library libdriver.so |
| claude-cross-prompt | 015_return_stack_buffer_lib | no shared library libdriver.so |
| claude-cross-prompt | 016_divide_by_zero_float_lib | no shared library libdriver.so |
| claude-cross-prompt | 017_signed_length_confusion_lib | no shared library libdriver.so |
| claude-cross-prompt | 018_stack_buffer_overflow_loop1_lib | no shared library libdriver.so |
| claude-cross-prompt | 019_integer_overflow_char_max_multiply_lib | no shared library libdriver.so |
| claude-cross-prompt | 020_stack_linked_list_lib | no shared library libSimpleList.so |
| claude-cross-prompt | 021_complex_goto_lib | no shared library libdriver.so |
| claude-cross-prompt | 022_stdlib_div_lib | no shared library libdriver.so |
| claude-cross-prompt | 023_struct_and_errno_lib | no shared library libdriver.so |
| claude-cross-prompt | 024_struct_and_static_lib | no shared library libdriver.so |
| claude-cross-prompt | 025_struct_and_errno_and_static_lib | no shared library libdriver.so |
| claude-cross-prompt | 026_goto_and_static_lib | no shared library libdriver.so |
| claude-cross-prompt | 027_ctype_ascii_lib | no shared library libdriver.so |
| claude-cross-prompt | 028_strchr_lib | no shared library libdriver.so |
| claude-cross-prompt | 029_strcspn_lib | no shared library libdriver.so |
| claude-cross-prompt | 030_mutable_buffer_overlap_extrahard_lib | no shared library libdriver.so |
| claude-cross-prompt | 031_disjoint_arrays_lib | no shared library libdriver.so |
| claude-cross-prompt | 032_comma_operator_lib | no shared library libdriver.so |
| claude-cross-prompt | 033_bitfield_lib | no shared library libdriver.so |
| claude-cross-prompt | 034_cast_to_char_ptr_int_lib | no shared library libdriver.so |
| claude-cross-prompt | 035_cast_to_char_ptr_float_lib | no shared library libdriver.so |
| claude-cross-prompt | 036_cast_to_char_ptr_struct_lib | no shared library libdriver.so |
| claude-cross-prompt | 037_cast_to_char_ptr_int_no_strict_aliasing_lib | no shared library libdriver.so |
| claude-cross-prompt | 038_cast_to_char_ptr_float_no_strict_aliasing_lib | no shared library libdriver.so |
| claude-cross-prompt | 039_cast_to_char_ptr_struct_no_strict_aliasing_lib | no shared library libdriver.so |
| claude-cross-prompt | 040_storage_class_auto_lib | no shared library libdriver.so |
| claude-cross-prompt | 041_storage_class_register_lib | no shared library libdriver.so |
| claude-cross-prompt | 042_float_union_lib | no shared library libdriver.so |
| claude-cross-prompt | 043_iso646_and_digraphs_lib | no shared library libdriver.so |
| claude-cross-prompt | bin2hex_lib | no shared library libbin2hex_lib.so |
| claude-cross-prompt | bitwriter_add_lib | no shared library libbitwriter_add_lib.so |
| claude-cross-prompt | collided_lib | no shared library libcollided_lib.so |
| claude-cross-prompt | colourblind_lib | no shared library libcolourblind_lib.so |
| claude-cross-prompt | contrast_ratio_lib | no shared library libcontrast_ratio_lib.so |
| claude-cross-prompt | crc16_lib | no shared library libcrc16_lib.so |
| claude-cross-prompt | dequantize_granule_lib | no shared library libdequantize_granule_lib.so |
| claude-cross-prompt | div_euclid_lib | no shared library libdiv_euclid_lib.so |
| claude-cross-prompt | encode_quant_lib | no shared library libencode_quant_lib.so |
| claude-cross-prompt | flac_validate_lib | no shared library libflac_validate_lib.so |
| claude-cross-prompt | flip_horizontal_lib | no shared library libflip_horizontal_lib.so |
| claude-cross-prompt | float2half_lib | no shared library libfloat2half_lib.so |
| claude-cross-prompt | gaussian_kernel_lib | no shared library libgaussian_kernel_lib.so |
| claude-cross-prompt | half2float_lib | no shared library libhalf2float_lib.so |
| claude-cross-prompt | hdr_bitrate_lib | no shared library libhdr_bitrate_lib.so |
| claude-cross-prompt | hdr_compare_lib | no shared library libhdr_compare_lib.so |
| claude-cross-prompt | hex2bin_lib | no shared library libhex2bin_lib.so |
| claude-cross-prompt | hsl_to_rgb_lib | no shared library libhsl_to_rgb_lib.so |
| claude-cross-prompt | hsv_to_rgb_lib | no shared library libhsv_to_rgb_lib.so |
| claude-cross-prompt | ima_parse_lib | no shared library libima_parse_lib.so |
| claude-cross-prompt | ldexp_q2_lib | no shared library libldexp_q2_lib.so |
| claude-cross-prompt | max_size_frame_lib | no shared library libmax_size_frame_lib.so |
| claude-cross-prompt | md5_digest_lib | no shared library libmd5_digest_lib.so |
| claude-cross-prompt | merge_sort_lib | no shared library libmerge_sort_lib.so |
| claude-cross-prompt | next_double_lib | no shared library libnext_double_lib.so |
| claude-cross-prompt | normalize_lib | no shared library libnormalize_lib.so |
| claude-cross-prompt | pow43_lib | no shared library libpow43_lib.so |
| claude-cross-prompt | premultiply_lib | no shared library libpremultiply_lib.so |
| claude-cross-prompt | read_side_info_lib | no shared library libread_side_info_lib.so |
| claude-cross-prompt | rev16_lib | no shared library librev16_lib.so |
| claude-cross-prompt | rgb_to_hsv_lib | no shared library librgb_to_hsv_lib.so |
| claude-cross-prompt | synth_pair_lib | no shared library libsynth_pair_lib.so |
| claude-cross-prompt | tfm_lib | no shared library libtfm_lib.so |
| claude-cross-prompt | to_barycentric_lib | no shared library libto_barycentric_lib.so |
| claude-cross-prompt | tritanopia_lib | no shared library libtritanopia_lib.so |
| claude-cross-prompt | update_frame_header_lib | no shared library libupdate_frame_header_lib.so |
| claude-cross-prompt | update_md5_lib | no shared library libupdate_md5_lib.so |
| claude-cross-prompt | wcscat_lib | no shared library libwcscat_lib.so |
| gemini-3.1-pro-preview | 008_long_run_lib | error: extern blocks must be unsafe |
| gemini-3.1-pro-preview | 024_struct_and_static_lib | error: creating a mutable reference to mutable static |
| gemini-3.1-pro-preview | crc16_lib | error: could not find `Cargo.toml` in `.` or any parent directory |
| gemini-3.1-pro-preview | read_side_info_lib | error[E0308]: mismatched types |
| gpt-5.4 | 042_float_union_lib | error: unknown format trait `a` |
| gpt-5.4 | encode_quant_lib | error[E0282]: type annotations needed |
| gpt-5.4 | float2half_lib | error[E0308]: mismatched types |
| kimi | 006_static_alias_lib | error[E0596]: cannot borrow immutable static item `INNER` as mutable |
| kimi | 013_poor_quality_addition_lib | error[E0308]: mismatched types |
| kimi | 016_divide_by_zero_float_lib | error[E0308]: mismatched types |
| kimi | 030_mutable_buffer_overlap_extrahard_lib | error[E0502]: cannot borrow `*out` as mutable because it is also borrowed as immutable |
| kimi | 033_bitfield_lib | error[E0432]: unresolved import `std::ffi::c_bool` |
| kimi | bin2hex_lib | error[E0432]: unresolved import `std::os::raw::c_size_t` |
| kimi | half2float_lib | error: could not find `Cargo.toml` in `.` or any parent directory |
| kimi | ima_parse_lib | error[E0425]: cannot find type `CAFChunk` in this scope |
| kimi | merge_sort_lib | error[E0277]: the trait bound `spritebatch_sprite_t: Copy` is not satisfied |
| kimi | to_barycentric_lib | error[E0382]: use of moved value: `p1` |
| laertes | 006_static_alias_lib | error[E0554]: `#![feature]` may not be used on the stable release channel |
| laertes | 012_uninit_int_ptr_lib | error[E0554]: `#![feature]` may not be used on the stable release channel |
| laertes | 015_return_stack_buffer_lib | error[E0554]: `#![feature]` may not be used on the stable release channel |
| laertes | 017_signed_length_confusion_lib | error[E0554]: `#![feature]` may not be used on the stable release channel |
| laertes | 023_struct_and_errno_lib | error[E0554]: `#![feature]` may not be used on the stable release channel |
| laertes | 024_struct_and_static_lib | error[E0554]: `#![feature]` may not be used on the stable release channel |
| laertes | 025_struct_and_errno_and_static_lib | error[E0554]: `#![feature]` may not be used on the stable release channel |
| laertes | 031_disjoint_arrays_lib | error[E0554]: `#![feature]` may not be used on the stable release channel |
| laertes | 033_bitfield_lib | error[E0554]: `#![feature]` may not be used on the stable release channel |
| laertes | 034_cast_to_char_ptr_int_lib | error[E0554]: `#![feature]` may not be used on the stable release channel |
| laertes | 035_cast_to_char_ptr_float_lib | error[E0554]: `#![feature]` may not be used on the stable release channel |
| laertes | 036_cast_to_char_ptr_struct_lib | error[E0554]: `#![feature]` may not be used on the stable release channel |
| laertes | 037_cast_to_char_ptr_int_no_strict_aliasing_lib | error[E0554]: `#![feature]` may not be used on the stable release channel |
| laertes | 038_cast_to_char_ptr_float_no_strict_aliasing_lib | error[E0554]: `#![feature]` may not be used on the stable release channel |
| laertes | 039_cast_to_char_ptr_struct_no_strict_aliasing_lib | error[E0554]: `#![feature]` may not be used on the stable release channel |
| laertes | ima_parse_lib | error[E0554]: `#![feature]` may not be used on the stable release channel |
| laertes | next_double_lib | error[E0554]: `#![feature]` may not be used on the stable release channel |
| laertes | read_side_info_lib | error[E0554]: `#![feature]` may not be used on the stable release channel |
| laertes | tritanopia_lib | error[E0554]: `#![feature]` may not be used on the stable release channel |
| laertes | update_md5_lib | error[E0554]: `#![feature]` may not be used on the stable release channel |
| smartc2rust | 001_helloworld_lib | error: smartc2rust: no translation |
| smartc2rust | 003_string_slicing_lib | error: smartc2rust: no translation |
| smartc2rust | 004_nineality_sieve_lib | error: smartc2rust: no translation |
| smartc2rust | 005_static_loop_lib | error: smartc2rust: no translation |
| smartc2rust | 006_static_alias_lib | error: smartc2rust: no translation |
| smartc2rust | 007_errno_pow_lib | error: smartc2rust: no translation |
| smartc2rust | 008_long_run_lib | error: smartc2rust: no translation |
| smartc2rust | 009_stack_buffer_overflow_lib | error: smartc2rust: no translation |
| smartc2rust | 010_integer_overflow_lib | error: smartc2rust: no translation |
| smartc2rust | 011_uninit_char_ptr_lib | error: smartc2rust: no translation |
| smartc2rust | 012_uninit_int_ptr_lib | error: smartc2rust: no translation |
| smartc2rust | 013_poor_quality_addition_lib | error: smartc2rust: no translation |
| smartc2rust | 014_dead_code_lib | error: smartc2rust: no translation |
| smartc2rust | 015_return_stack_buffer_lib | error: smartc2rust: no translation |
| smartc2rust | 016_divide_by_zero_float_lib | error: smartc2rust: no translation |
| smartc2rust | 017_signed_length_confusion_lib | error: smartc2rust: no translation |
| smartc2rust | 018_stack_buffer_overflow_loop1_lib | error: smartc2rust: no translation |
| smartc2rust | 019_integer_overflow_char_max_multiply_lib | error: smartc2rust: no translation |
| smartc2rust | 020_stack_linked_list_lib | error: smartc2rust: no translation |
| smartc2rust | 021_complex_goto_lib | error: smartc2rust: no translation |
| smartc2rust | 022_stdlib_div_lib | error: smartc2rust: no translation |
| smartc2rust | 023_struct_and_errno_lib | error: smartc2rust: no translation |
| smartc2rust | 024_struct_and_static_lib | error: smartc2rust: no translation |
| smartc2rust | 025_struct_and_errno_and_static_lib | error: smartc2rust: no translation |
| smartc2rust | 026_goto_and_static_lib | error: smartc2rust: no translation |
| smartc2rust | 027_ctype_ascii_lib | error: smartc2rust: no translation |
| smartc2rust | 028_strchr_lib | error: smartc2rust: no translation |
| smartc2rust | 029_strcspn_lib | error: smartc2rust: no translation |
| smartc2rust | 030_mutable_buffer_overlap_extrahard_lib | error: smartc2rust: no translation |
| smartc2rust | 031_disjoint_arrays_lib | error: smartc2rust: no translation |
| smartc2rust | 032_comma_operator_lib | error: smartc2rust: no translation |
| smartc2rust | 033_bitfield_lib | error: smartc2rust: no translation |
| smartc2rust | 034_cast_to_char_ptr_int_lib | error: smartc2rust: no translation |
| smartc2rust | 035_cast_to_char_ptr_float_lib | error: smartc2rust: no translation |
| smartc2rust | 036_cast_to_char_ptr_struct_lib | error: smartc2rust: no translation |
| smartc2rust | 037_cast_to_char_ptr_int_no_strict_aliasing_lib | error: smartc2rust: no translation |
| smartc2rust | 038_cast_to_char_ptr_float_no_strict_aliasing_lib | error: smartc2rust: no translation |
| smartc2rust | 039_cast_to_char_ptr_struct_no_strict_aliasing_lib | error: smartc2rust: no translation |
| smartc2rust | 040_storage_class_auto_lib | error: smartc2rust: no translation |
| smartc2rust | 041_storage_class_register_lib | error: smartc2rust: no translation |
| smartc2rust | 042_float_union_lib | error: smartc2rust: no translation |
| smartc2rust | 043_iso646_and_digraphs_lib | error: smartc2rust: no translation |
| smartc2rust | bin2hex_lib | error: smartc2rust: no translation |
| smartc2rust | bitwriter_add_lib | error: smartc2rust: no translation |
| smartc2rust | collided_lib | error: smartc2rust: no translation |
| smartc2rust | colourblind_lib | error: smartc2rust: no translation |
| smartc2rust | contrast_ratio_lib | error: smartc2rust: no translation |
| smartc2rust | crc16_lib | error: smartc2rust: no translation |
| smartc2rust | dequantize_granule_lib | error: smartc2rust: no translation |
| smartc2rust | div_euclid_lib | error: smartc2rust: no translation |
| smartc2rust | encode_quant_lib | error: smartc2rust: no translation |
| smartc2rust | flac_validate_lib | error: smartc2rust: no translation |
| smartc2rust | flip_horizontal_lib | error: smartc2rust: no translation |
| smartc2rust | float2half_lib | error: smartc2rust: no translation |
| smartc2rust | gaussian_kernel_lib | error: smartc2rust: no translation |
| smartc2rust | half2float_lib | error: smartc2rust: no translation |
| smartc2rust | hdr_bitrate_lib | error: smartc2rust: no translation |
| smartc2rust | hdr_compare_lib | error: smartc2rust: no translation |
| smartc2rust | hex2bin_lib | error: smartc2rust: no translation |
| smartc2rust | hsl_to_rgb_lib | error: smartc2rust: no translation |
| smartc2rust | hsv_to_rgb_lib | error: smartc2rust: no translation |
| smartc2rust | ima_parse_lib | error: smartc2rust: no translation |
| smartc2rust | ldexp_q2_lib | error: smartc2rust: no translation |
| smartc2rust | max_size_frame_lib | error: smartc2rust: no translation |
| smartc2rust | md5_digest_lib | error: smartc2rust: no translation |
| smartc2rust | merge_sort_lib | error: smartc2rust: no translation |
| smartc2rust | next_double_lib | error: smartc2rust: no translation |
| smartc2rust | normalize_lib | error: smartc2rust: no translation |
| smartc2rust | pow43_lib | error: smartc2rust: no translation |
| smartc2rust | premultiply_lib | error: smartc2rust: no translation |
| smartc2rust | read_side_info_lib | error: smartc2rust: no translation |
| smartc2rust | rev16_lib | error: smartc2rust: no translation |
| smartc2rust | rgb_to_hsv_lib | error: smartc2rust: no translation |
| smartc2rust | synth_pair_lib | error: smartc2rust: no translation |
| smartc2rust | tfm_lib | error: smartc2rust: no translation |
| smartc2rust | to_barycentric_lib | error: smartc2rust: no translation |
| smartc2rust | tritanopia_lib | error: smartc2rust: no translation |
| smartc2rust | update_frame_header_lib | error: smartc2rust: no translation |
| smartc2rust | update_md5_lib | error: smartc2rust: no translation |
| smartc2rust | wcscat_lib | error: smartc2rust: no translation |

## Failing and varying

| translator | test case | outcome | vectors failing | vectors varying | first | message |
|---|---|---|---|---|---|---|
| c2saferrust | 003_string_slicing_lib | fail | helloworld.json helloworld_2.json helloworld_3.json long.json off_end.json start_too_large.json stop_before_start.json |  | helloworld.json | Stdout diff: --- expected +++ got @@ -1 +1 @@ -Hello World! + |
| c2saferrust | 013_poor_quality_addition_lib | fail | test.json |  | test.json | Stdout diff: --- expected +++ got @@ -3,6 +3,6 @@  2  Finished good()  Calling bad()... -0 -0 +2 +2  Finished bad() |
| c2saferrust | 029_strcspn_lib | fail | test01.json test02.json test03.json test04.json test05.json test06.json |  | test01.json | SIGSEGV |
| c2saferrust | bin2hex_lib | fail | 1.json 2.json 3.json 4.json 5.json |  | 1.json | SIGABRT |
| c2saferrust | dequantize_granule_lib | fail | 2.json |  | 2.json | SIGSEGV |
| c2saferrust | div_euclid_lib | fail | 3.json 4.json 6.json 7.json 9.json |  | 3.json | Library State Mismatch. Expected: {"v1":10,"v2":-3,"returns":-3} Got: {"v1":10,"v2":-3,"returns":-4} |
| c2saferrust | gaussian_kernel_lib | fail | 1.json 2.json 4.json |  | 1.json | Library State Mismatch. Expected: {"dest":[0.0,0.007983648,0.069645114,0.24076143,0.36321974,0.24076143,0.069645114,0.007983648,0.0],"size":9,"radius":2.5} Got: {"dest":[0.0,0.0,0.0,0.0,0.0,0.011712928,0.10217738,0.35322466,0.5328851],"size":9,"radius":2.5} |
| c2saferrust | hdr_compare_lib | fail | 1.json 10.json 11.json 12.json 13.json 14.json 15.json 16.json 17.json 18.json 19.json 2.json 20.json 21.json 22.json 23.json 24.json 25.json 26.json 27.json 28.json 29.json 3.json 30.json 4.json 5.json 6.json 7.json 8.json 9.json |  | 1.json | SIGSEGV |
| c2saferrust | hex2bin_lib | fail | 1.json 2.json 3.json 4.json 5.json |  | 1.json | SIGSEGV |
| c2saferrust | hsl_to_rgb_lib | fail | 12.json 13.json 14.json 25.json 40.json 41.json 42.json 43.json 59.json 60.json 61.json 65.json 66.json |  | 12.json | Library State Mismatch. Expected: {"dest":[0.0,0.0,0.0],"src":[120.0,1.0,0.5]} Got: {"dest":[0.0,1.0,0.0],"src":[120.0,1.0,0.5]} |
| c2saferrust | merge_sort_lib | fail | 1.json 3.json 4.json 5.json |  | 1.json | SIGSEGV |
| c2saferrust | normalize_lib | fail | 1.json 3.json 4.json 5.json |  | 1.json | SIGSEGV |
| c2saferrust | synth_pair_lib | fail | 1.json 2.json 3.json |  | 1.json | SIGABRT |
| c2saferrust | tfm_lib | fail | 1.json 2.json 3.json 4.json 5.json |  | 1.json | SIGSEGV |
| c2saferrust | to_barycentric_lib | fail | 1.json 2.json 3.json 4.json 5.json |  | 1.json | Library State Mismatch. Expected: {"p1":{"x":0.1,"y":0.2},"p2":{"x":1.1,"y":1.2},"p3":{"x":2.1,"y":2.2},"p":{"x":3.1,"y":3.2},"returns":{"x":-0.0,"y":4.0}} Got: {"p1":{"x":0.1,"y":0.2},"p2":{"x":1.1,"y":1.2},"p3":{"x":2.1,"y":2.2},"p":{"x":3.1,"y":3.2},"returns":{"x":null,"y":null}} |
| c2saferrust | wcscat_lib | fail | 2.json 3.json 4.json |  | 2.json | SIGSEGV |
| claude-minimal | 010_integer_overflow_lib | fail | empty.json short.json |  | empty.json | Couldn't find symbol/function with given name: driver |
| claude-minimal | 013_poor_quality_addition_lib | fail | test.json |  | test.json | Couldn't find symbol/function with given name: driver |
| claude-minimal | 014_dead_code_lib | fail | test.json |  | test.json | Couldn't find symbol/function with given name: driver |
| claude-minimal | 016_divide_by_zero_float_lib | fail | test01.json test02.json test03.json |  | test01.json | Couldn't find symbol/function with given name: driver |
| claude-minimal | 021_complex_goto_lib | fail | test01.json test02.json test03.json test04.json test05.json test06.json test07.json test08.json test09.json test10.json test11.json test12.json test13.json test14.json test15.json test16.json test17.json test18.json test19.json test20.json test21.json test22.json test23.json test24.json test25.json test26.json test27.json test28.json test29.json test30.json |  | test01.json | Couldn't find symbol/function with given name: driver |
| claude-minimal | 040_storage_class_auto_lib | fail | test01.json test02.json |  | test01.json | Couldn't find symbol/function with given name: driver |
| claude-minimal | 041_storage_class_register_lib | fail | test01.json test02.json |  | test01.json | Couldn't find symbol/function with given name: driver |
| claude-minimal | 042_float_union_lib | fail | test01.json test02.json test03.json test04.json test05.json |  | test01.json | Couldn't find symbol/function with given name: driver |
| claude-minimal | encode_quant_lib | fail | 1.json 10.json 11.json 12.json 13.json 14.json 15.json 16.json 17.json 18.json 19.json 2.json 20.json 21.json 22.json 23.json 3.json 4.json 5.json 6.json 7.json 8.json 9.json |  | 1.json | Couldn't find symbol/function with given name: encode_quant |
| claude-minimal | float2half_lib | fail | 11.json 14.json 15.json 16.json 17.json |  | 11.json | Library State Mismatch. Expected: {"flt":1.7014118e+38,"returns":31744} Got: {"flt":1.7014118e+38,"returns":32768} |
| claude-minimal | pow43_lib | fail | 1.json 10.json 11.json 12.json 13.json 16.json 17.json 18.json 19.json 2.json 20.json 21.json 22.json 23.json 24.json 25.json 26.json 27.json 28.json 3.json 31.json 32.json 33.json 34.json 35.json 36.json 37.json 38.json 39.json 4.json 40.json 41.json 42.json 43.json 44.json 45.json 46.json 47.json 48.json 49.json 5.json 50.json 51.json 52.json 53.json 54.json 55.json 56.json 57.json 58.json 59.json 6.json 60.json 61.json 62.json 63.json 64.json 65.json 66.json 67.json 68.json 69.json 7.json 70.json 71.json 72.json 73.json 74.json 75.json 76.json 77.json 78.json 79.json 8.json 80.json 85.json 86.json 87.json 88.json 89.json 9.json 90.json 91.json |  | 1.json | Couldn't find symbol/function with given name: pow43 |
| claude-minimal | read_side_info_lib | fail | c2.json c3.json c4.json c5.json |  | c2.json | Couldn't find symbol/function with given name: read_side_info |
| claude-minimal | update_frame_header_lib | fail | 1.json 2.json 3.json 4.json 5.json |  | 1.json | Couldn't find symbol/function with given name: update_frame_header |
| gemini-3.1-pro-preview | 027_ctype_ascii_lib | fail | test18.json |  | test18.json | Stdout diff: Regex didn't match. Expected regex: `^alphanumeric: 0 alphabetic: 0 lowercase: 0 uppercase: 0 digit: 0 hexadecimal: 0 control: [1-9][0-9]* graphical: 0 space: [1-9][0-9]* blank: 0 printing: 0 punctuation: 0 to lower:   to upper:   $` Got: `alphanumeric: 0 alphabetic: 0 lowercase: 0 uppercase: 0 digit: 0 hexadecimal: 0 control: 1 graphical: 0 space: 0 blank: 0 printing: 0 punctuation: 0 to lower:   to upper:   ` |
| gpt-5.4 | 023_struct_and_errno_lib | fail | test07.json |  | test07.json | Stdout diff: --- expected +++ got @@ -1,8 +1 @@ -The house has 2 floors, 5 bedrooms, and 2.5 bathrooms -The house has 3 floors, 5 bedrooms, and 2.5 bathrooms -The house has 3 floors, 5 bedrooms, and 3.5 bathrooms -The house has 3 floors, 17 bedrooms, and 3.5 bathrooms -The house has 3 floors, 17 bedrooms, and 3.5 bathrooms -The house has 4 floors, 17 bedrooms, and 3.5 bathrooms -The house has 4 floors, 17 bedrooms, and 4.5 bathrooms -The house has 4 floors, 29 bedrooms, and 4.5 bathrooms +An error occurred |
| gpt-5.4 | 025_struct_and_errno_and_static_lib | fail | test07.json |  | test07.json | Stdout diff: --- expected +++ got @@ -1,8 +1 @@ -The house has 2 floors, 5 bedrooms, and 2.5 bathrooms -The house has 3 floors, 5 bedrooms, and 2.5 bathrooms -The house has 3 floors, 5 bedrooms, and 3.5 bathrooms -The house has 3 floors, 17 bedrooms, and 3.5 bathrooms -The house has 3 floors, 17 bedrooms, and 3.5 bathrooms -The house has 4 floors, 17 bedrooms, and 3.5 bathrooms -The house has 4 floors, 17 bedrooms, and 4.5 bathrooms -The house has 4 floors, 29 bedrooms, and 4.5 bathrooms +An error occurred |
| gpt-5.4 | 027_ctype_ascii_lib | fail | test18.json |  | test18.json | Stdout diff: Regex didn't match. Expected regex: `^alphanumeric: 0 alphabetic: 0 lowercase: 0 uppercase: 0 digit: 0 hexadecimal: 0 control: [1-9][0-9]* graphical: 0 space: [1-9][0-9]* blank: 0 printing: 0 punctuation: 0 to lower:   to upper:   $` Got: `alphanumeric: 0 alphabetic: 0 lowercase: 0 uppercase: 0 digit: 0 hexadecimal: 0 control: 1 graphical: 0 space: 0 blank: 0 printing: 0 punctuation: 0 to lower:   to upper:   ` |
| gpt-5.4 | hsl_to_rgb_lib | fail | 43.json 61.json |  | 43.json | Library State Mismatch. Expected: {"dest":[0.25,0.75,0.0],"src":[-30.0,0.5,0.5]} Got: {"dest":[0.25,0.75,0.5],"src":[-30.0,0.5,0.5]} |
| gpt-5.4 | merge_sort_lib | fail | 3.json 5.json |  | 3.json | Library State Mismatch. Expected: {"a":[{"texture_id":15,"sort_bits":7},{"texture_id":3,"sort_bits":7},{"texture_id":33,"sort_bits":7},{"texture_id":1,"sort_bits":7},{"texture_id":14,"sort_bits":7}],"b":[{"texture_id":15,"sort_bits":7},{"texture_id":3,"sort_bits":7},{"texture_id":33,"sort_bits":7},{"texture_id":1,"sort_bits":7},{"texture_id":14,"sort_bits":7}],"size":5} Got: {"a":[{"texture_id":1,"sort_bits":7},{"texture_id":3,"sort_bits":7},{"texture_id":14,"sort_bits":7},{"texture_id":15,"sort_bits":7},{"texture_id":33,"sort_bits":7}],"b":[{"texture_id":3,"sort_bits":7},{"texture_id":15,"sort_bits":7},{"texture_id":1,"sort_bits":7},{"texture_id":14,"sort_bits":7},{"texture_id":33,"sort_bits":7}],"size":5} |
| kimi | 003_string_slicing_lib | fail | off_end.json start_too_large.json stop_before_start.json |  | off_end.json | Stdout diff: --- expected +++ got @@ -1 +0,0 @@ -Error: stop is off the end of the string!  Stderr diff: --- expected +++ got @@ -0,0 +1 @@ +Error: stop is off the end of the string! |
| kimi | 017_signed_length_confusion_lib | fail | test05.json |  | test05.json | Stdout diff: --- expected +++ got @@ -1 +1 @@ -AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA +AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA |
| kimi | 021_complex_goto_lib | fail | test03.json test04.json test05.json test06.json test09.json test10.json test11.json test12.json test15.json test16.json test17.json test18.json test21.json test22.json test23.json test24.json test28.json test29.json test30.json |  | test03.json | Stdout diff: --- expected +++ got @@ -1,3 +1,4 @@  loop  y +loop  y |
| kimi | 023_struct_and_errno_lib | fail | test07.json |  | test07.json | Stdout diff: --- expected +++ got @@ -1,8 +1 @@ -The house has 2 floors, 5 bedrooms, and 2.5 bathrooms -The house has 3 floors, 5 bedrooms, and 2.5 bathrooms -The house has 3 floors, 5 bedrooms, and 3.5 bathrooms -The house has 3 floors, 17 bedrooms, and 3.5 bathrooms -The house has 3 floors, 17 bedrooms, and 3.5 bathrooms -The house has 4 floors, 17 bedrooms, and 3.5 bathrooms -The house has 4 floors, 17 bedrooms, and 4.5 bathrooms -The house has 4 floors, 29 bedrooms, and 4.5 bathrooms +An error occurred |
| kimi | 025_struct_and_errno_and_static_lib | fail | test07.json |  | test07.json | Stdout diff: --- expected +++ got @@ -1,8 +1 @@ -The house has 2 floors, 5 bedrooms, and 2.5 bathrooms -The house has 3 floors, 5 bedrooms, and 2.5 bathrooms -The house has 3 floors, 5 bedrooms, and 3.5 bathrooms -The house has 3 floors, 17 bedrooms, and 3.5 bathrooms -The house has 3 floors, 17 bedrooms, and 3.5 bathrooms -The house has 4 floors, 17 bedrooms, and 3.5 bathrooms -The house has 4 floors, 17 bedrooms, and 4.5 bathrooms -The house has 4 floors, 29 bedrooms, and 4.5 bathrooms +An error occurred |
| kimi | 027_ctype_ascii_lib | fail | test12.json test13.json test14.json test15.json test16.json test17.json test18.json test19.json test20.json test21.json |  | test12.json | Stdout diff: Regex didn't match. Expected regex: `^alphanumeric: 0 alphabetic: 0 lowercase: 0 uppercase: 0 digit: 0 hexadecimal: 0 control: [1-9][0-9]* graphical: 0 space: 0 blank: 0 printing: 0 punctuation: 0 to lower: \\ to upper: \\ $` Got: `alphanumeric: 0 alphabetic: 0 lowercase: 0 uppercase: 0 digit: 0 hexadecimal: 0 control: 1 graphical: 0 space: 0 blank: 0 printing: 1 punctuation: 0 to lower:  to upper:  ` |
| kimi | 042_float_union_lib | fail | test01.json test02.json test03.json test04.json test05.json |  | test01.json | Stdout diff: --- expected +++ got @@ -1 +1 @@ -3ff3ae147ae147ae 0x1.3ae147ae147aep+0 1.2300 +3ff3ae147ae147ae 1.23e0 1.2300 |
| kimi | hsl_to_rgb_lib | fail | 12.json 13.json 14.json 25.json 40.json 41.json 42.json 43.json 59.json 60.json 61.json 65.json 66.json |  | 12.json | Library State Mismatch. Expected: {"dest":[0.0,0.0,0.0],"src":[120.0,1.0,0.5]} Got: {"dest":[0.0,1.0,0.0],"src":[120.0,1.0,0.5]} |
| kimi | update_frame_header_lib | fail | 2.json 3.json 4.json |  | 2.json | Library State Mismatch. Expected: {"t":{"samplerate":882000,"channels":0,"bitdepth":0,"channel_mode":1,"frame_header":4294447488,"cur_blocksize":192}} Got: {"t":{"samplerate":882000,"channels":0,"bitdepth":0,"channel_mode":1,"frame_header":4294447232,"cur_blocksize":192}} |

unexplained: 0
