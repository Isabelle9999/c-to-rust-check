# Battery 01 of the public test corpus: the library programs' translations on seeded inputs

battery commit: 37960ee08a7c644ee66e29855eca33903f702e67
translations commit: 38352c21068c8ebcf58457ee246cd97feefeea86

## Summary

- Rust, where a translation names none: 1.94.1
- where its feature gates are all raw_ref_op: nightly-2026-01-18
- generator: version 1, seed 20261220, 1,000 distinct inputs a test case, or every state where it has fewer, each public vector's among them
- test cases: 80
- files: 133,412
- distinct inputs: 78,002
- distinct inputs given to the translations: 75,866
- distinct inputs the C does not finish: 1,001
- distinct inputs the driver refuses: 1,135
- translations: 1,360
- translations run: 1,167
- translations not run: 193
- inputs run, each once for each translation: 1,109,168
- inputs exact: 957,956
- inputs accepted by P1: 1,694
- inputs accepted by P2: 90
- inputs undefined: 126,269
- inputs unjudged: 4,989
- inputs semantics defect: 1,248
- inputs divergence: 16,922
- translations with a divergence: 98
- test cases with a divergence: 35
- translators with a divergence: 15
- divergence groups, a reproducer each: 131
- groups whose C the runner passes: 129
- groups whose C the runner has no result for: 2
- groups the runner does not confirm: 0
- groups whose translation the runner passes: 34
- published passes with a divergence, translations: 62
- translations whose every divergence is in a value C leaves unspecified: 27
- published passes whose every divergence is in a value C leaves unspecified, translations: 27
- translations with an unjudged difference: 23
- published passes with an unjudged difference, translations: 19
- test cases whose every translation that builds ran, and was judged on every input: 57

A translation with no divergence has none on these inputs; that does not show it correct. An input is counted
once for each translation run on it: the columns from exact to divergence count inputs, the others
translations. Accepted inputs are not exact, and a reader who refuses an entry counts them as divergences.

## Translators

| translator | translations run | translations not run | inputs run | exact | accepted by P1 | accepted by P2 | undefined | unjudged | semantics defect | divergence | translations with a divergence | published passes with a divergence |
|---|---|---|---|---|---|---|---|---|---|---|---|---|
| c2rust | 80 | 0 | 75,866 | 66,806 | 0 | 0 | 8,713 | 248 | 84 | 15 | 2 | 2 |
| c2saferrust | 80 | 0 | 75,866 | 58,122 | 433 | 0 | 8,713 | 262 | 84 | 8,252 | 25 | 7 |
| claude | 80 | 0 | 75,866 | 66,806 | 0 | 0 | 8,713 | 248 | 84 | 15 | 2 | 2 |
| claude-combined | 80 | 0 | 75,866 | 66,806 | 0 | 0 | 8,713 | 248 | 84 | 15 | 2 | 2 |
| claude-cross-prompt | 0 | 80 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 |
| claude-minimal | 67 | 13 | 64,865 | 55,932 | 0 | 45 | 7,006 | 288 | 84 | 1,510 | 10 | 9 |
| claude-no-features | 80 | 0 | 75,866 | 66,468 | 0 | 0 | 8,713 | 248 | 84 | 353 | 4 | 4 |
| claude-no-iter | 80 | 0 | 75,866 | 66,776 | 0 | 0 | 8,713 | 278 | 84 | 15 | 2 | 2 |
| claude-no-subtask | 80 | 0 | 75,866 | 66,660 | 0 | 0 | 8,713 | 248 | 84 | 161 | 3 | 3 |
| codex-gpt54 | 80 | 0 | 75,866 | 66,806 | 0 | 0 | 8,713 | 248 | 84 | 15 | 2 | 2 |
| codex-gpt55 | 80 | 0 | 75,866 | 66,817 | 0 | 0 | 8,713 | 248 | 84 | 4 | 1 | 1 |
| gemini-3.1-pro-preview | 76 | 4 | 72,866 | 62,683 | 410 | 0 | 8,398 | 248 | 84 | 1,043 | 7 | 5 |
| gpt-5.4 | 77 | 3 | 72,866 | 61,194 | 440 | 45 | 8,713 | 414 | 84 | 1,976 | 13 | 7 |
| kimi | 70 | 10 | 67,045 | 54,316 | 411 | 0 | 7,688 | 1,267 | 72 | 3,291 | 17 | 8 |
| kiro | 80 | 0 | 75,866 | 66,579 | 0 | 0 | 8,713 | 248 | 84 | 242 | 6 | 6 |
| laertes | 77 | 3 | 72,866 | 65,185 | 0 | 0 | 7,334 | 248 | 84 | 15 | 2 | 2 |
| smartc2rust | 0 | 80 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 |

## Test cases

| test case | files | distinct inputs | given to the translations | translations run | translations not run | inputs run | exact | accepted by P1 | accepted by P2 | undefined | unjudged | semantics defect | divergence | translations with a divergence |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| 001_helloworld_lib | 3,370 | 1,000 | 1,000 | 15 | 2 | 15,000 | 15,000 | 0 | 0 | 0 | 0 | 0 | 0 | 0 |
| 003_string_slicing_lib | 1,090 | 1,000 | 1,000 | 15 | 2 | 15,000 | 12,827 | 0 | 90 | 0 | 0 | 0 | 2,083 | 4 |
| 004_nineality_sieve_lib | 3,607 | 1,000 | 1,000 | 15 | 2 | 15,000 | 14,970 | 0 | 0 | 30 | 0 | 0 | 0 | 0 |
| 005_static_loop_lib | 3,607 | 1,000 | 1,000 | 15 | 2 | 15,000 | 15,000 | 0 | 0 | 0 | 0 | 0 | 0 | 0 |
| 006_static_alias_lib | 1,558 | 1,000 | 1,000 | 13 | 4 | 13,000 | 7,866 | 0 | 0 | 4,914 | 0 | 0 | 220 | 1 |
| 007_errno_pow_lib | 1,006 | 1,000 | 1,000 | 15 | 2 | 15,000 | 14,613 | 0 | 0 | 0 | 0 | 0 | 387 | 4 |
| 008_long_run_lib | 3,472 | 1,000 | 0 | 14 | 3 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 |
| 009_stack_buffer_overflow_lib | 1,503 | 1,000 | 1,000 | 15 | 2 | 15,000 | 8,040 | 0 | 0 | 6,960 | 0 | 0 | 0 | 0 |
| 010_integer_overflow_lib | 1,350 | 1,000 | 999 | 14 | 3 | 13,986 | 12,180 | 0 | 0 | 1,806 | 0 | 0 | 0 | 0 |
| 011_uninit_char_ptr_lib | 3,691 | 1,000 | 1,000 | 15 | 2 | 15,000 | 14,985 | 0 | 0 | 15 | 0 | 0 | 0 | 0 |
| 012_uninit_int_ptr_lib | 3,701 | 1,000 | 1,000 | 14 | 3 | 14,000 | 13,986 | 0 | 0 | 14 | 0 | 0 | 0 | 0 |
| 013_poor_quality_addition_lib | 6 | 1 | 1 | 13 | 4 | 13 | 12 | 0 | 0 | 0 | 0 | 0 | 1 | 1 |
| 014_dead_code_lib | 6 | 1 | 1 | 14 | 3 | 14 | 14 | 0 | 0 | 0 | 0 | 0 | 0 | 0 |
| 015_return_stack_buffer_lib | 3,613 | 1,000 | 1,000 | 15 | 2 | 15,000 | 14,985 | 0 | 0 | 15 | 0 | 0 | 0 | 0 |
| 016_divide_by_zero_float_lib | 1,024 | 1,000 | 1,000 | 13 | 4 | 13,000 | 11,029 | 0 | 0 | 1,963 | 0 | 0 | 8 | 2 |
| 017_signed_length_confusion_lib | 3,547 | 1,000 | 1,000 | 15 | 2 | 15,000 | 12,119 | 0 | 0 | 2,880 | 0 | 0 | 1 | 1 |
| 018_stack_buffer_overflow_loop1_lib | 3,508 | 1,000 | 999 | 15 | 2 | 14,985 | 14,985 | 0 | 0 | 0 | 0 | 0 | 0 | 0 |
| 019_integer_overflow_char_max_multiply_lib | 3,515 | 1,000 | 1,000 | 15 | 2 | 15,000 | 14,985 | 0 | 0 | 15 | 0 | 0 | 0 | 0 |
| 020_stack_linked_list_lib | 1,185 | 1,000 | 1,000 | 15 | 2 | 15,000 | 14,955 | 0 | 0 | 0 | 0 | 0 | 45 | 1 |
| 021_complex_goto_lib | 1,546 | 1,000 | 1,000 | 14 | 3 | 14,000 | 13,202 | 0 | 0 | 308 | 248 | 0 | 242 | 1 |
| 022_stdlib_div_lib | 1,495 | 1,000 | 1,000 | 15 | 2 | 15,000 | 12,525 | 0 | 0 | 2,475 | 0 | 0 | 0 | 0 |
| 023_struct_and_errno_lib | 1,286 | 1,000 | 1,000 | 15 | 2 | 15,000 | 14,516 | 0 | 0 | 0 | 0 | 0 | 484 | 5 |
| 024_struct_and_static_lib | 3,600 | 1,000 | 1,000 | 14 | 3 | 14,000 | 14,000 | 0 | 0 | 0 | 0 | 0 | 0 | 0 |
| 025_struct_and_errno_and_static_lib | 1,269 | 1,000 | 1,000 | 15 | 2 | 15,000 | 13,634 | 0 | 0 | 0 | 0 | 0 | 1,366 | 5 |
| 026_goto_and_static_lib | 1,144 | 1,000 | 1,000 | 15 | 2 | 15,000 | 15,000 | 0 | 0 | 0 | 0 | 0 | 0 | 0 |
| 027_ctype_ascii_lib | 1,324 | 1,000 | 999 | 15 | 2 | 14,985 | 8,032 | 0 | 0 | 2,280 | 0 | 0 | 4,673 | 8 |
| 028_strchr_lib | 1,247 | 1,000 | 1,000 | 15 | 2 | 15,000 | 14,965 | 0 | 0 | 0 | 0 | 0 | 35 | 1 |
| 029_strcspn_lib | 1,142 | 1,000 | 1,000 | 15 | 2 | 15,000 | 14,736 | 0 | 0 | 0 | 0 | 0 | 264 | 1 |
| 030_mutable_buffer_overlap_extrahard_lib | 1,153 | 1,000 | 1,000 | 14 | 3 | 14,000 | 10,468 | 0 | 0 | 0 | 3,532 | 0 | 0 | 0 |
| 031_disjoint_arrays_lib | 1,273 | 1,000 | 1,000 | 15 | 2 | 15,000 | 14,827 | 0 | 0 | 0 | 173 | 0 | 0 | 0 |
| 032_comma_operator_lib | 3,670 | 1,000 | 1,000 | 15 | 2 | 15,000 | 15,000 | 0 | 0 | 0 | 0 | 0 | 0 | 0 |
| 033_bitfield_lib | 1,197 | 1,000 | 1,000 | 14 | 3 | 14,000 | 14,000 | 0 | 0 | 0 | 0 | 0 | 0 | 0 |
| 034_cast_to_char_ptr_int_lib | 3,603 | 1,000 | 1,000 | 15 | 2 | 15,000 | 15,000 | 0 | 0 | 0 | 0 | 0 | 0 | 0 |
| 035_cast_to_char_ptr_float_lib | 1,205 | 1,000 | 1,000 | 15 | 2 | 15,000 | 15,000 | 0 | 0 | 0 | 0 | 0 | 0 | 0 |
| 036_cast_to_char_ptr_struct_lib | 3,658 | 1,000 | 1,000 | 15 | 2 | 15,000 | 15,000 | 0 | 0 | 0 | 0 | 0 | 0 | 0 |
| 037_cast_to_char_ptr_int_no_strict_aliasing_lib | 3,473 | 1,000 | 1,000 | 15 | 2 | 15,000 | 15,000 | 0 | 0 | 0 | 0 | 0 | 0 | 0 |
| 038_cast_to_char_ptr_float_no_strict_aliasing_lib | 1,172 | 1,000 | 1,000 | 15 | 2 | 15,000 | 15,000 | 0 | 0 | 0 | 0 | 0 | 0 | 0 |
| 039_cast_to_char_ptr_struct_no_strict_aliasing_lib | 3,422 | 1,000 | 1,000 | 15 | 2 | 15,000 | 15,000 | 0 | 0 | 0 | 0 | 0 | 0 | 0 |
| 040_storage_class_auto_lib | 3,568 | 1,000 | 1,000 | 14 | 3 | 14,000 | 14,000 | 0 | 0 | 0 | 0 | 0 | 0 | 0 |
| 041_storage_class_register_lib | 3,653 | 1,000 | 1,000 | 14 | 3 | 14,000 | 14,000 | 0 | 0 | 0 | 0 | 0 | 0 | 0 |
| 042_float_union_lib | 1,189 | 1,000 | 1,000 | 13 | 4 | 13,000 | 12,002 | 0 | 0 | 0 | 998 | 0 | 0 | 0 |
| 043_iso646_and_digraphs_lib | 1,485 | 1,000 | 1,000 | 15 | 2 | 15,000 | 15,000 | 0 | 0 | 0 | 0 | 0 | 0 | 0 |
| bin2hex_lib | 1,098 | 1,000 | 1,000 | 14 | 3 | 14,000 | 11,401 | 0 | 0 | 2,254 | 0 | 0 | 345 | 1 |
| bitwriter_add_lib | 1,045 | 1,000 | 1,000 | 15 | 2 | 15,000 | 9,045 | 0 | 0 | 5,955 | 0 | 0 | 0 | 0 |
| collided_lib | 1,056 | 1,000 | 1,000 | 15 | 2 | 15,000 | 14,412 | 0 | 0 | 0 | 0 | 0 | 588 | 3 |
| colourblind_lib | 1,084 | 1,000 | 1,000 | 15 | 2 | 15,000 | 15,000 | 0 | 0 | 0 | 0 | 0 | 0 | 0 |
| contrast_ratio_lib | 1,012 | 1,000 | 1,000 | 15 | 2 | 15,000 | 13,072 | 1,640 | 0 | 0 | 0 | 0 | 288 | 4 |
| crc16_lib | 1,135 | 1,000 | 1,000 | 14 | 3 | 14,000 | 10,920 | 0 | 0 | 3,080 | 0 | 0 | 0 | 0 |
| dequantize_granule_lib | 1,155 | 1,000 | 1,000 | 15 | 2 | 15,000 | 3,206 | 0 | 0 | 11,565 | 0 | 0 | 229 | 1 |
| div_euclid_lib | 1,143 | 1,000 | 1,000 | 15 | 2 | 15,000 | 14,829 | 0 | 0 | 0 | 0 | 0 | 171 | 1 |
| encode_quant_lib | 1,016 | 1,000 | 1,000 | 13 | 4 | 13,000 | 13,000 | 0 | 0 | 0 | 0 | 0 | 0 | 0 |
| flac_validate_lib | 1,087 | 1,000 | 1,000 | 15 | 2 | 15,000 | 15,000 | 0 | 0 | 0 | 0 | 0 | 0 | 0 |
| flip_horizontal_lib | 1,043 | 1,000 | 1,000 | 15 | 2 | 15,000 | 9,015 | 0 | 0 | 5,865 | 0 | 0 | 120 | 1 |
| float2half_lib | 1,112 | 1,000 | 1,000 | 14 | 3 | 14,000 | 13,792 | 0 | 0 | 0 | 0 | 0 | 208 | 1 |
| gaussian_kernel_lib | 1,132 | 1,000 | 797 | 15 | 2 | 11,955 | 5,725 | 0 | 0 | 5,835 | 28 | 345 | 22 | 1 |
| half2float_lib | 1,121 | 1,000 | 1,000 | 14 | 3 | 14,000 | 14,000 | 0 | 0 | 0 | 0 | 0 | 0 | 0 |
| hdr_bitrate_lib | 1,073 | 1,000 | 1,000 | 15 | 2 | 15,000 | 8,417 | 0 | 0 | 6,315 | 0 | 0 | 268 | 1 |
| hdr_compare_lib | 1,035 | 1,000 | 1,000 | 15 | 2 | 15,000 | 14,855 | 0 | 0 | 0 | 0 | 0 | 145 | 1 |
| hex2bin_lib | 1,095 | 1,000 | 812 | 15 | 2 | 12,180 | 4,215 | 0 | 0 | 7,845 | 0 | 30 | 90 | 1 |
| hsl_to_rgb_lib | 1,005 | 1,000 | 1,000 | 15 | 2 | 15,000 | 14,353 | 3 | 0 | 0 | 0 | 0 | 644 | 14 |
| hsv_to_rgb_lib | 1,009 | 1,000 | 1,000 | 15 | 2 | 15,000 | 14,535 | 0 | 0 | 465 | 0 | 0 | 0 | 0 |
| ima_parse_lib | 1,017 | 1,000 | 1,000 | 14 | 3 | 14,000 | 14,000 | 0 | 0 | 0 | 0 | 0 | 0 | 0 |
| ldexp_q2_lib | 1,034 | 1,000 | 1,000 | 15 | 2 | 15,000 | 13,110 | 0 | 0 | 1,890 | 0 | 0 | 0 | 0 |
| max_size_frame_lib | 1,057 | 1,000 | 1,000 | 15 | 2 | 15,000 | 15,000 | 0 | 0 | 0 | 0 | 0 | 0 | 0 |
| md5_digest_lib | 1,016 | 1,000 | 1,000 | 15 | 2 | 15,000 | 15,000 | 0 | 0 | 0 | 0 | 0 | 0 | 0 |
| merge_sort_lib | 1,140 | 1,000 | 820 | 14 | 3 | 11,480 | 5,993 | 0 | 0 | 4,690 | 0 | 98 | 699 | 2 |
| next_double_lib | 1,034 | 1,000 | 1,000 | 15 | 2 | 15,000 | 15,000 | 0 | 0 | 0 | 0 | 0 | 0 | 0 |
| normalize_lib | 1,149 | 1,000 | 808 | 15 | 2 | 12,120 | 7,484 | 22 | 0 | 4,095 | 0 | 195 | 324 | 1 |
| pow43_lib | 1,145 | 1,000 | 1,000 | 14 | 3 | 14,000 | 9,631 | 29 | 0 | 4,340 | 0 | 0 | 0 | 0 |
| premultiply_lib | 1,050 | 1,000 | 1,000 | 15 | 2 | 15,000 | 8,971 | 0 | 0 | 5,700 | 0 | 0 | 329 | 5 |
| read_side_info_lib | 1,072 | 1,000 | 1,000 | 13 | 4 | 13,000 | 11,752 | 0 | 0 | 1,235 | 0 | 0 | 13 | 1 |
| rev16_lib | 1,562 | 1,000 | 1,000 | 15 | 2 | 15,000 | 15,000 | 0 | 0 | 0 | 0 | 0 | 0 | 0 |
| rgb_to_hsv_lib | 1,004 | 1,000 | 1,000 | 15 | 2 | 15,000 | 14,823 | 0 | 0 | 0 | 0 | 0 | 177 | 4 |
| synth_pair_lib | 1,106 | 1,000 | 800 | 15 | 2 | 12,000 | 5,656 | 0 | 0 | 5,565 | 10 | 375 | 394 | 1 |
| tfm_lib | 1,149 | 1,000 | 830 | 15 | 2 | 12,450 | 5,062 | 0 | 0 | 6,825 | 0 | 135 | 428 | 3 |
| to_barycentric_lib | 1,004 | 1,000 | 1,000 | 14 | 3 | 14,000 | 12,929 | 0 | 0 | 0 | 0 | 70 | 1,001 | 14 |
| tritanopia_lib | 1,054 | 1,000 | 1,000 | 15 | 2 | 15,000 | 12,270 | 0 | 0 | 2,730 | 0 | 0 | 0 | 0 |
| update_frame_header_lib | 1,060 | 1,000 | 1,000 | 14 | 3 | 14,000 | 13,896 | 0 | 0 | 0 | 0 | 0 | 104 | 1 |
| update_md5_lib | 1,041 | 1,000 | 1,000 | 13 | 4 | 13,000 | 0 | 0 | 0 | 13,000 | 0 | 0 | 0 | 0 |
| wcscat_lib | 1,129 | 1,000 | 1,000 | 15 | 2 | 15,000 | 11,129 | 0 | 0 | 3,345 | 0 | 0 | 526 | 1 |

## Divergences

| translator | test case | group | inputs | differs | the C | the translation | reproducer | the runner |
|---|---|---|---|---|---|---|---|---|
| c2saferrust | 003_string_slicing_lib | 1 | 930 | stdout line 1 | '' | 'Error: stop is off the end of the string!' | reproducers/c2saferrust/003_string_slicing_lib.json | pass |
| claude-minimal | 003_string_slicing_lib | 1 | 91 | outcome | returned | panic range start index 18446744073709551615 out of range for slice of length 0 | reproducers/claude-minimal/003_string_slicing_lib.json | fail |
| claude-minimal | 003_string_slicing_lib | 2 | 101 | stdout line 1 | 'Error: stop is off the end of the string!' | 'Error: stop must come after start!' | reproducers/claude-minimal/003_string_slicing_lib-2.json | fail |
| claude-no-features | 003_string_slicing_lib | 1 | 46 | outcome | returned | crash SIGSEGV | reproducers/claude-no-features/003_string_slicing_lib.json | crash SIGSEGV |
| claude-no-features | 003_string_slicing_lib | 2 | 146 | stdout line 1 | 'Error: start is off the end of the string!' | '' | reproducers/claude-no-features/003_string_slicing_lib-2.json | fail |
| kimi | 003_string_slicing_lib | 1 | 769 | stdout line 1 | 'Error: stop must come after start!' | '' | reproducers/kimi/003_string_slicing_lib.json | fail |
| c2saferrust | 006_static_alias_lib | 1 | 220 | stdout line 2 | '2' | '1' | reproducers/c2saferrust/006_static_alias_lib.json | fail |
| c2saferrust | 007_errno_pow_lib | 1 | 91 | stderr line 1 | 'Range error: pow(0.00, 4.00) caused overflow or underflow.' | '' | reproducers/c2saferrust/007_errno_pow_lib.json | fail |
| gemini-3.1-pro-preview | 007_errno_pow_lib | 1 | 79 | stderr line 1 | '' | 'Range error: pow(5.00, inf) caused overflow or underflow.' | reproducers/gemini-3.1-pro-preview/007_errno_pow_lib.json reproducers/gemini-3.1-pro-preview/007_errno_pow_lib.bin | fail |
| gpt-5.4 | 007_errno_pow_lib | 1 | 74 | stderr line 1 | '' | 'Range error: pow(5.00, inf) caused overflow or underflow.' | reproducers/gpt-5.4/007_errno_pow_lib.json reproducers/gpt-5.4/007_errno_pow_lib.bin | fail |
| kimi | 007_errno_pow_lib | 1 | 143 | stderr line 1 | 'Range error: pow(0.00, 4.00) caused overflow or underflow.' | '' | reproducers/kimi/007_errno_pow_lib.json | fail |
| c2saferrust | 013_poor_quality_addition_lib | 1 | 1 | stdout line 6 | '0' | '2' | reproducers/c2saferrust/013_poor_quality_addition_lib.json | fail |
| gemini-3.1-pro-preview | 016_divide_by_zero_float_lib | 1 | 4 | stdout line 6 | '166666660' | '166666656' | reproducers/gemini-3.1-pro-preview/016_divide_by_zero_float_lib.json | fail |
| gpt-5.4 | 016_divide_by_zero_float_lib | 1 | 4 | stdout line 6 | '166666660' | '166666656' | reproducers/gpt-5.4/016_divide_by_zero_float_lib.json | fail |
| kimi | 017_signed_length_confusion_lib | 1 | 1 | stdout line 1 | 'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA... (101 characters) | 'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA... (100 characters) | reproducers/kimi/017_signed_length_confusion_lib.json | fail |
| c2saferrust | 020_stack_linked_list_lib | 1 | 45 | state returns | -1 | 0 | reproducers/c2saferrust/020_stack_linked_list_lib.json | fail |
| kimi | 021_complex_goto_lib | 1 | 242 | stdout line 3 | 'y' | 'loop' | reproducers/kimi/021_complex_goto_lib.json | fail |
| c2saferrust | 023_struct_and_errno_lib | 1 | 159 | stdout line 1 | 'The house has 2 floors, 5 bedrooms, and 2.5 bathrooms' | 'An error occurred' | reproducers/c2saferrust/023_struct_and_errno_lib.json | fail |
| claude-minimal | 023_struct_and_errno_lib | 1 | 5 | stdout line 1 | 'The house has 2 floors, 5 bedrooms, and 2.5 bathrooms' | 'An error occurred' | reproducers/claude-minimal/023_struct_and_errno_lib.json | fail |
| gpt-5.4 | 023_struct_and_errno_lib | 1 | 156 | stdout line 1 | 'The house has 2 floors, 5 bedrooms, and 2.5 bathrooms' | 'An error occurred' | reproducers/gpt-5.4/023_struct_and_errno_lib.json | fail |
| kimi | 023_struct_and_errno_lib | 1 | 159 | stdout line 1 | 'The house has 2 floors, 5 bedrooms, and 2.5 bathrooms' | 'An error occurred' | reproducers/kimi/023_struct_and_errno_lib.json | fail |
| kiro | 023_struct_and_errno_lib | 1 | 5 | stdout line 1 | 'The house has 2 floors, 5 bedrooms, and 2.5 bathrooms' | 'An error occurred' | reproducers/kiro/023_struct_and_errno_lib.json | fail |
| c2saferrust | 025_struct_and_errno_and_static_lib | 1 | 974 | stdout line 1 | 'An error occurred' | '' | reproducers/c2saferrust/025_struct_and_errno_and_static_lib.json | fail |
| claude-minimal | 025_struct_and_errno_and_static_lib | 1 | 10 | stdout line 1 | 'The house has 2 floors, 5 bedrooms, and 2.5 bathrooms' | 'An error occurred' | reproducers/claude-minimal/025_struct_and_errno_and_static_lib.json | fail |
| gpt-5.4 | 025_struct_and_errno_and_static_lib | 1 | 184 | stdout line 1 | 'The house has 2 floors, 5 bedrooms, and 2.5 bathrooms' | 'An error occurred' | reproducers/gpt-5.4/025_struct_and_errno_and_static_lib.json | fail |
| kimi | 025_struct_and_errno_and_static_lib | 1 | 188 | stdout line 1 | 'The house has 2 floors, 5 bedrooms, and 2.5 bathrooms' | 'An error occurred' | reproducers/kimi/025_struct_and_errno_and_static_lib.json | fail |
| kiro | 025_struct_and_errno_and_static_lib | 1 | 10 | stdout line 1 | 'The house has 2 floors, 5 bedrooms, and 2.5 bathrooms' | 'An error occurred' | reproducers/kiro/025_struct_and_errno_and_static_lib.json | fail |
| c2saferrust | 027_ctype_ascii_lib | 1 | 845 | stdout line 7, differs only in a value 7.4.1p1 leaves open | 'control: 2' | 'control: 1' | reproducers/c2saferrust/027_ctype_ascii_lib.json | fail |
| c2saferrust | 027_ctype_ascii_lib | 2 | 2 | stdout line 1 | 'alphanumeric: 0' | 'alphanumeric: 1' | reproducers/c2saferrust/027_ctype_ascii_lib-2.json reproducers/c2saferrust/027_ctype_ascii_lib-2.bin | no result for the C, output not in UTF-8 |
| claude-minimal | 027_ctype_ascii_lib | 1 | 845 | stdout line 7, differs only in a value 7.4.1p1 leaves open | 'control: 2' | 'control: 1' | reproducers/claude-minimal/027_ctype_ascii_lib.json | fail |
| claude-minimal | 027_ctype_ascii_lib | 2 | 2 | stdout line 13 | 'to lower: \\xff' | 'to lower: \\xc3\\xbf' | reproducers/claude-minimal/027_ctype_ascii_lib-2.json reproducers/claude-minimal/027_ctype_ascii_lib-2.bin | no result for the C, output not in UTF-8 |
| claude-no-features | 027_ctype_ascii_lib | 1 | 146 | stdout line 5, differs only in a value 7.4.1p1 leaves open | 'digit: 2048' | 'digit: 1' | reproducers/claude-no-features/027_ctype_ascii_lib.json | fail |
| claude-no-subtask | 027_ctype_ascii_lib | 1 | 146 | stdout line 5, differs only in a value 7.4.1p1 leaves open | 'digit: 2048' | 'digit: 1' | reproducers/claude-no-subtask/027_ctype_ascii_lib.json | fail |
| gemini-3.1-pro-preview | 027_ctype_ascii_lib | 1 | 844 | stdout line 7, differs only in a value 7.4.1p1 leaves open | 'control: 2' | 'control: 1' | reproducers/gemini-3.1-pro-preview/027_ctype_ascii_lib.json | fail |
| gemini-3.1-pro-preview | 027_ctype_ascii_lib | 2 | 3 | stdout line 9 | 'space: 8192' | 'space: 0' | reproducers/gemini-3.1-pro-preview/027_ctype_ascii_lib-2.json | fail |
| gpt-5.4 | 027_ctype_ascii_lib | 1 | 844 | stdout line 7, differs only in a value 7.4.1p1 leaves open | 'control: 2' | 'control: 1' | reproducers/gpt-5.4/027_ctype_ascii_lib.json | fail |
| gpt-5.4 | 027_ctype_ascii_lib | 2 | 3 | stdout line 9 | 'space: 8192' | 'space: 0' | reproducers/gpt-5.4/027_ctype_ascii_lib-2.json | fail |
| kimi | 027_ctype_ascii_lib | 1 | 803 | stdout line 9, differs only in a value 7.4.1p1 leaves open | 'space: 8192' | 'space: 1' | reproducers/kimi/027_ctype_ascii_lib.json | fail |
| kimi | 027_ctype_ascii_lib | 2 | 44 | stdout line 11 | 'printing: 0' | 'printing: 1' | reproducers/kimi/027_ctype_ascii_lib-2.json | fail |
| kiro | 027_ctype_ascii_lib | 1 | 146 | stdout line 5, differs only in a value 7.4.1p1 leaves open | 'digit: 2048' | 'digit: 1' | reproducers/kiro/027_ctype_ascii_lib.json | fail |
| kimi | 028_strchr_lib | 1 | 35 | stdout line 1 | 'A: 1' | 'A: 0' | reproducers/kimi/028_strchr_lib.json | fail |
| c2saferrust | 029_strcspn_lib | 1 | 97 | outcome | returned | crash SIGSEGV | reproducers/c2saferrust/029_strcspn_lib.json | crash SIGSEGV |
| c2saferrust | 029_strcspn_lib | 2 | 167 | stdout line 1 | '1' | '0' | reproducers/c2saferrust/029_strcspn_lib-2.json | crash SIGSEGV, not as under the driver |
| c2saferrust | bin2hex_lib | 1 | 256 | outcome | returned | crash SIGABRT | reproducers/c2saferrust/bin2hex_lib.json | crash SIGABRT |
| c2saferrust | bin2hex_lib | 2 | 30 | outcome | crash SIGABRT | crash SIGSEGV | reproducers/c2saferrust/bin2hex_lib-2.json reproducers/c2saferrust/bin2hex_lib-2.bin | crash SIGSEGV |
| c2saferrust | bin2hex_lib | 3 | 48 | outcome | crash SIGABRT | returned | reproducers/c2saferrust/bin2hex_lib-3.json reproducers/c2saferrust/bin2hex_lib-3.bin | fail |
| c2saferrust | bin2hex_lib | 4 | 11 | state hex[1] | 1 | 0 | reproducers/c2saferrust/bin2hex_lib-4.json | fail |
| claude-minimal | collided_lib | 1 | 195 | state returns | 0 | 1 | reproducers/claude-minimal/collided_lib.json | fail |
| gpt-5.4 | collided_lib | 1 | 198 | state returns | 0 | 1 | reproducers/gpt-5.4/collided_lib.json | fail |
| kimi | collided_lib | 1 | 195 | state returns | 0 | 1 | reproducers/kimi/collided_lib.json | fail |
| c2saferrust | contrast_ratio_lib | 1 | 72 | state returns | 4141cd4c | 4141cd4a | reproducers/c2saferrust/contrast_ratio_lib.json | fail |
| gemini-3.1-pro-preview | contrast_ratio_lib | 1 | 72 | state returns | 4141cd4c | 4141cd4a | reproducers/gemini-3.1-pro-preview/contrast_ratio_lib.json | fail |
| gpt-5.4 | contrast_ratio_lib | 1 | 72 | state returns | 4141cd4c | 4141cd4a | reproducers/gpt-5.4/contrast_ratio_lib.json | fail |
| kimi | contrast_ratio_lib | 1 | 72 | state returns | 4141cd4c | 4141cd4a | reproducers/kimi/contrast_ratio_lib.json | fail |
| c2saferrust | dequantize_granule_lib | 1 | 229 | outcome | returned | crash SIGSEGV | reproducers/c2saferrust/dequantize_granule_lib.json | crash SIGSEGV |
| c2saferrust | div_euclid_lib | 1 | 171 | state returns | 0 | -1 | reproducers/c2saferrust/div_euclid_lib.json | fail |
| kimi | flip_horizontal_lib | 1 | 120 | outcome | returned | crash SIGSEGV | reproducers/kimi/flip_horizontal_lib.json | crash SIGSEGV |
| claude-minimal | float2half_lib | 1 | 208 | state returns | 48128 | 32768 | reproducers/claude-minimal/float2half_lib.json | fail |
| claude-minimal | gaussian_kernel_lib | 1 | 22 | state dest[0] | 00000000 | ffc00000 | reproducers/claude-minimal/gaussian_kernel_lib.json | fail |
| c2saferrust | hdr_bitrate_lib | 1 | 268 | outcome | returned | panic index out of bounds: the len is 0 but the index is 1 | reproducers/c2saferrust/hdr_bitrate_lib.json | pass |
| c2saferrust | hdr_compare_lib | 1 | 145 | outcome | returned | panic index out of bounds: the len is 0 but the index is 1 | reproducers/c2saferrust/hdr_compare_lib.json | crash SIGSEGV, not as under the driver |
| c2saferrust | hex2bin_lib | 1 | 90 | outcome | returned | crash SIGSEGV | reproducers/c2saferrust/hex2bin_lib.json | crash SIGSEGV |
| c2rust | hsl_to_rgb_lib | 1 | 11 | nan dest[2], differs in a NaN's bits, which C leaves unspecified (Annex F) | ffc00123 | 7fc00123 | reproducers/c2rust/hsl_to_rgb_lib.json reproducers/c2rust/hsl_to_rgb_lib.bin | pass |
| c2saferrust | hsl_to_rgb_lib | 1 | 194 | state dest[1] | c0000000 | 00000000 | reproducers/c2saferrust/hsl_to_rgb_lib.json | fail |
| c2saferrust | hsl_to_rgb_lib | 2 | 11 | nan dest[2], differs in a NaN's bits, which C leaves unspecified (Annex F) | ffc00123 | 7fc00123 | reproducers/c2saferrust/hsl_to_rgb_lib-2.json reproducers/c2saferrust/hsl_to_rgb_lib-2.bin | pass |
| claude | hsl_to_rgb_lib | 1 | 11 | nan dest[2], differs in a NaN's bits, which C leaves unspecified (Annex F) | ffc00123 | 7fc00123 | reproducers/claude/hsl_to_rgb_lib.json reproducers/claude/hsl_to_rgb_lib.bin | pass |
| claude-combined | hsl_to_rgb_lib | 1 | 11 | nan dest[2], differs in a NaN's bits, which C leaves unspecified (Annex F) | ffc00123 | 7fc00123 | reproducers/claude-combined/hsl_to_rgb_lib.json reproducers/claude-combined/hsl_to_rgb_lib.bin | pass |
| claude-minimal | hsl_to_rgb_lib | 1 | 11 | nan dest[2], differs in a NaN's bits, which C leaves unspecified (Annex F) | ffc00123 | 7fc00123 | reproducers/claude-minimal/hsl_to_rgb_lib.json reproducers/claude-minimal/hsl_to_rgb_lib.bin | pass |
| claude-no-features | hsl_to_rgb_lib | 1 | 11 | nan dest[2], differs in a NaN's bits, which C leaves unspecified (Annex F) | ffc00123 | 7fc00123 | reproducers/claude-no-features/hsl_to_rgb_lib.json reproducers/claude-no-features/hsl_to_rgb_lib.bin | pass |
| claude-no-iter | hsl_to_rgb_lib | 1 | 11 | nan dest[2], differs in a NaN's bits, which C leaves unspecified (Annex F) | ffc00123 | 7fc00123 | reproducers/claude-no-iter/hsl_to_rgb_lib.json reproducers/claude-no-iter/hsl_to_rgb_lib.bin | pass |
| claude-no-subtask | hsl_to_rgb_lib | 1 | 11 | nan dest[2], differs in a NaN's bits, which C leaves unspecified (Annex F) | ffc00123 | 7fc00123 | reproducers/claude-no-subtask/hsl_to_rgb_lib.json reproducers/claude-no-subtask/hsl_to_rgb_lib.bin | pass |
| codex-gpt54 | hsl_to_rgb_lib | 1 | 11 | nan dest[2], differs in a NaN's bits, which C leaves unspecified (Annex F) | ffc00123 | 7fc00123 | reproducers/codex-gpt54/hsl_to_rgb_lib.json reproducers/codex-gpt54/hsl_to_rgb_lib.bin | pass |
| gemini-3.1-pro-preview | hsl_to_rgb_lib | 1 | 11 | nan dest[2], differs in a NaN's bits, which C leaves unspecified (Annex F) | ffc00123 | 7fc00123 | reproducers/gemini-3.1-pro-preview/hsl_to_rgb_lib.json reproducers/gemini-3.1-pro-preview/hsl_to_rgb_lib.bin | pass |
| gpt-5.4 | hsl_to_rgb_lib | 1 | 102 | state dest[2] | 3d088880 | bd088880 | reproducers/gpt-5.4/hsl_to_rgb_lib.json | fail |
| gpt-5.4 | hsl_to_rgb_lib | 2 | 11 | nan dest[2], differs in a NaN's bits, which C leaves unspecified (Annex F) | ffc00123 | 7fc00123 | reproducers/gpt-5.4/hsl_to_rgb_lib-2.json reproducers/gpt-5.4/hsl_to_rgb_lib-2.bin | pass |
| kimi | hsl_to_rgb_lib | 1 | 194 | state dest[1] | c0000000 | 00000000 | reproducers/kimi/hsl_to_rgb_lib.json | fail |
| kimi | hsl_to_rgb_lib | 2 | 11 | nan dest[2], differs in a NaN's bits, which C leaves unspecified (Annex F) | ffc00123 | 7fc00123 | reproducers/kimi/hsl_to_rgb_lib-2.json reproducers/kimi/hsl_to_rgb_lib-2.bin | pass |
| kiro | hsl_to_rgb_lib | 1 | 11 | nan dest[2], differs in a NaN's bits, which C leaves unspecified (Annex F) | ffc00123 | 7fc00123 | reproducers/kiro/hsl_to_rgb_lib.json reproducers/kiro/hsl_to_rgb_lib.bin | pass |
| laertes | hsl_to_rgb_lib | 1 | 11 | nan dest[2], differs in a NaN's bits, which C leaves unspecified (Annex F) | ffc00123 | 7fc00123 | reproducers/laertes/hsl_to_rgb_lib.json reproducers/laertes/hsl_to_rgb_lib.bin | pass |
| c2saferrust | merge_sort_lib | 1 | 340 | state a[0].texture_id | 0 | 1 | reproducers/c2saferrust/merge_sort_lib.json | crash SIGSEGV, not as under the driver |
| c2saferrust | merge_sort_lib | 2 | 101 | state b[0].texture_id | 1 | 0 | reproducers/c2saferrust/merge_sort_lib-2.json | crash SIGSEGV, not as under the driver |
| c2saferrust | merge_sort_lib | 3 | 20 | state a[0].sort_bits | 0 | 1 | reproducers/c2saferrust/merge_sort_lib-3.json | crash SIGSEGV, not as under the driver |
| c2saferrust | merge_sort_lib | 4 | 13 | state b[0].sort_bits | 1 | 0 | reproducers/c2saferrust/merge_sort_lib-4.json | crash SIGSEGV, not as under the driver |
| gpt-5.4 | merge_sort_lib | 1 | 225 | state a[0].texture_id | 1 | 0 | reproducers/gpt-5.4/merge_sort_lib.json | fail |
| c2saferrust | normalize_lib | 1 | 206 | state dest[0] | 3f800000 | 00000000 | reproducers/c2saferrust/normalize_lib.json | crash SIGSEGV, not as under the driver |
| c2saferrust | normalize_lib | 2 | 118 | outcome | returned | crash SIGSEGV | reproducers/c2saferrust/normalize_lib-2.json | crash SIGSEGV |
| c2saferrust | premultiply_lib | 1 | 136 | outcome | returned | crash SIGSEGV | reproducers/c2saferrust/premultiply_lib.json | crash SIGSEGV |
| claude-minimal | premultiply_lib | 1 | 12 | outcome | returned | crash SIGSEGV | reproducers/claude-minimal/premultiply_lib.json | crash SIGSEGV |
| claude-minimal | premultiply_lib | 2 | 3 | state pix[0].r | 0 | 1 | reproducers/claude-minimal/premultiply_lib-2.json | fail |
| claude-minimal | premultiply_lib | 3 | 1 | state pix[0].g | 0 | 1 | reproducers/claude-minimal/premultiply_lib-3.json | fail |
| gemini-3.1-pro-preview | premultiply_lib | 1 | 2 | state pix[0].g | 0 | 1 | reproducers/gemini-3.1-pro-preview/premultiply_lib.json | fail |
| gemini-3.1-pro-preview | premultiply_lib | 2 | 13 | state pix[0].r | 0 | 1 | reproducers/gemini-3.1-pro-preview/premultiply_lib-2.json | fail |
| gemini-3.1-pro-preview | premultiply_lib | 3 | 11 | outcome | returned | crash SIGSEGV | reproducers/gemini-3.1-pro-preview/premultiply_lib-3.json | crash SIGSEGV |
| gpt-5.4 | premultiply_lib | 1 | 2 | state pix[0].g | 0 | 1 | reproducers/gpt-5.4/premultiply_lib.json | fail |
| gpt-5.4 | premultiply_lib | 2 | 13 | state pix[0].r | 0 | 1 | reproducers/gpt-5.4/premultiply_lib-2.json | fail |
| gpt-5.4 | premultiply_lib | 3 | 11 | outcome | returned | crash SIGSEGV | reproducers/gpt-5.4/premultiply_lib-3.json | crash SIGSEGV |
| kimi | premultiply_lib | 1 | 125 | outcome | returned | crash SIGSEGV | reproducers/kimi/premultiply_lib.json | crash SIGSEGV |
| kimi | read_side_info_lib | 1 | 13 | state granule[1].table_select[0] | 4 | 0 | reproducers/kimi/read_side_info_lib.json | fail |
| c2saferrust | rgb_to_hsv_lib | 1 | 37 | state dest[0] | 00000000 | 7fc00000 | reproducers/c2saferrust/rgb_to_hsv_lib.json reproducers/c2saferrust/rgb_to_hsv_lib.bin | fail |
| gpt-5.4 | rgb_to_hsv_lib | 1 | 37 | state dest[0] | 00000000 | 7fc00000 | reproducers/gpt-5.4/rgb_to_hsv_lib.json reproducers/gpt-5.4/rgb_to_hsv_lib.bin | fail |
| kimi | rgb_to_hsv_lib | 1 | 37 | state dest[0] | 00000000 | 7fc00000 | reproducers/kimi/rgb_to_hsv_lib.json reproducers/kimi/rgb_to_hsv_lib.bin | fail |
| kiro | rgb_to_hsv_lib | 1 | 66 | state dest[0] | 00000000 | 7fc00000 | reproducers/kiro/rgb_to_hsv_lib.json reproducers/kiro/rgb_to_hsv_lib.bin | fail |
| c2saferrust | synth_pair_lib | 1 | 393 | outcome | returned | panic index out of bounds: the len is 0 but the index is 896 | reproducers/c2saferrust/synth_pair_lib.json | crash SIGABRT |
| c2saferrust | synth_pair_lib | 2 | 1 | outcome | returned | crash SIGSEGV | reproducers/c2saferrust/synth_pair_lib-2.json | crash SIGABRT, not as under the driver |
| c2saferrust | tfm_lib | 1 | 161 | state dest[1] | bf800000 | 00000000 | reproducers/c2saferrust/tfm_lib.json | crash SIGSEGV, not as under the driver |
| c2saferrust | tfm_lib | 2 | 41 | outcome | returned | panic index out of bounds: the len is 0 but the index is 0 | reproducers/c2saferrust/tfm_lib-2.json | crash SIGSEGV, not as under the driver |
| c2saferrust | tfm_lib | 3 | 154 | outcome | returned | crash SIGSEGV | reproducers/c2saferrust/tfm_lib-3.json | crash SIGSEGV |
| gpt-5.4 | tfm_lib | 1 | 35 | state dest[1] | 7fc00000 | 00000000 | reproducers/gpt-5.4/tfm_lib.json reproducers/gpt-5.4/tfm_lib.bin | fail |
| gpt-5.4 | tfm_lib | 2 | 1 | nan dest[0], differs in a NaN's bits, which C leaves unspecified (Annex F) | 7fc00000 | ffc00000 | reproducers/gpt-5.4/tfm_lib-2.json reproducers/gpt-5.4/tfm_lib-2.bin | pass |
| kimi | tfm_lib | 1 | 35 | state dest[1] | 7fc00000 | 00000000 | reproducers/kimi/tfm_lib.json reproducers/kimi/tfm_lib.bin | fail |
| kimi | tfm_lib | 2 | 1 | nan dest[0], differs in a NaN's bits, which C leaves unspecified (Annex F) | 7fc00000 | ffc00000 | reproducers/kimi/tfm_lib-2.json reproducers/kimi/tfm_lib-2.bin | pass |
| c2rust | to_barycentric_lib | 1 | 4 | nan returns.y, differs in a NaN's bits, which C leaves unspecified (Annex F) | 7fc00000 | 7febd31c | reproducers/c2rust/to_barycentric_lib.json reproducers/c2rust/to_barycentric_lib.bin | pass |
| c2saferrust | to_barycentric_lib | 1 | 489 | state returns.x | ffc00000 | 00000000 | reproducers/c2saferrust/to_barycentric_lib.json reproducers/c2saferrust/to_barycentric_lib.bin | pass |
| c2saferrust | to_barycentric_lib | 2 | 459 | state returns.y | ffc00000 | 7f800000 | reproducers/c2saferrust/to_barycentric_lib-2.json reproducers/c2saferrust/to_barycentric_lib-2.bin | pass |
| c2saferrust | to_barycentric_lib | 3 | 1 | nan returns.y, differs in a NaN's bits, which C leaves unspecified (Annex F) | ffc00123 | 7fc00000 | reproducers/c2saferrust/to_barycentric_lib-3.json reproducers/c2saferrust/to_barycentric_lib-3.bin | pass |
| claude | to_barycentric_lib | 1 | 4 | nan returns.y, differs in a NaN's bits, which C leaves unspecified (Annex F) | 7fc00000 | 7febd31c | reproducers/claude/to_barycentric_lib.json reproducers/claude/to_barycentric_lib.bin | pass |
| claude-combined | to_barycentric_lib | 1 | 4 | nan returns.y, differs in a NaN's bits, which C leaves unspecified (Annex F) | 7fc00000 | 7febd31c | reproducers/claude-combined/to_barycentric_lib.json reproducers/claude-combined/to_barycentric_lib.bin | pass |
| claude-minimal | to_barycentric_lib | 1 | 4 | nan returns.y, differs in a NaN's bits, which C leaves unspecified (Annex F) | 7fc00000 | 7febd31c | reproducers/claude-minimal/to_barycentric_lib.json reproducers/claude-minimal/to_barycentric_lib.bin | pass |
| claude-no-features | to_barycentric_lib | 1 | 4 | nan returns.y, differs in a NaN's bits, which C leaves unspecified (Annex F) | 7fc00000 | 7febd31c | reproducers/claude-no-features/to_barycentric_lib.json reproducers/claude-no-features/to_barycentric_lib.bin | pass |
| claude-no-iter | to_barycentric_lib | 1 | 4 | nan returns.y, differs in a NaN's bits, which C leaves unspecified (Annex F) | 7fc00000 | 7febd31c | reproducers/claude-no-iter/to_barycentric_lib.json reproducers/claude-no-iter/to_barycentric_lib.bin | pass |
| claude-no-subtask | to_barycentric_lib | 1 | 4 | nan returns.y, differs in a NaN's bits, which C leaves unspecified (Annex F) | 7fc00000 | 7febd31c | reproducers/claude-no-subtask/to_barycentric_lib.json reproducers/claude-no-subtask/to_barycentric_lib.bin | pass |
| codex-gpt54 | to_barycentric_lib | 1 | 4 | nan returns.y, differs in a NaN's bits, which C leaves unspecified (Annex F) | 7fc00000 | 7febd31c | reproducers/codex-gpt54/to_barycentric_lib.json reproducers/codex-gpt54/to_barycentric_lib.bin | pass |
| codex-gpt55 | to_barycentric_lib | 1 | 4 | nan returns.y, differs in a NaN's bits, which C leaves unspecified (Annex F) | 7fc00000 | 7febd31c | reproducers/codex-gpt55/to_barycentric_lib.json reproducers/codex-gpt55/to_barycentric_lib.bin | pass |
| gemini-3.1-pro-preview | to_barycentric_lib | 1 | 4 | nan returns.y, differs in a NaN's bits, which C leaves unspecified (Annex F) | 7fc00000 | 7febd31c | reproducers/gemini-3.1-pro-preview/to_barycentric_lib.json reproducers/gemini-3.1-pro-preview/to_barycentric_lib.bin | pass |
| gpt-5.4 | to_barycentric_lib | 1 | 4 | nan returns.y, differs in a NaN's bits, which C leaves unspecified (Annex F) | 7fc00000 | 7febd31c | reproducers/gpt-5.4/to_barycentric_lib.json reproducers/gpt-5.4/to_barycentric_lib.bin | pass |
| kiro | to_barycentric_lib | 1 | 4 | nan returns.y, differs in a NaN's bits, which C leaves unspecified (Annex F) | 7fc00000 | 7febd31c | reproducers/kiro/to_barycentric_lib.json reproducers/kiro/to_barycentric_lib.bin | pass |
| laertes | to_barycentric_lib | 1 | 4 | nan returns.y, differs in a NaN's bits, which C leaves unspecified (Annex F) | 7fc00000 | 7febd31c | reproducers/laertes/to_barycentric_lib.json reproducers/laertes/to_barycentric_lib.bin | pass |
| kimi | update_frame_header_lib | 1 | 104 | state t.frame_header | 4294467712 | 4294471296 | reproducers/kimi/update_frame_header_lib.json | fail |
| c2saferrust | wcscat_lib | 1 | 390 | outcome | returned | crash SIGSEGV | reproducers/c2saferrust/wcscat_lib.json | crash SIGSEGV |
| c2saferrust | wcscat_lib | 2 | 56 | state dst[0] | 0 | 1 | reproducers/c2saferrust/wcscat_lib-2.json | fail |
| c2saferrust | wcscat_lib | 3 | 80 | state returns | 22 | 34 | reproducers/c2saferrust/wcscat_lib-3.json | fail |

A row a group of a translation's diverging inputs, by what differs first; both results on its reproducer, cut at
80 characters, and what the corpus's runner says of the translation there.

## Published passes with a divergence

| translator | test case | inputs diverging | groups | only unspecified values |
|---|---|---|---|---|
| c2rust | hsl_to_rgb_lib | 11 | 1 | yes |
| c2rust | to_barycentric_lib | 4 | 1 | yes |
| c2saferrust | 007_errno_pow_lib | 91 | 1 | no |
| c2saferrust | 020_stack_linked_list_lib | 45 | 1 | no |
| c2saferrust | 027_ctype_ascii_lib | 847 | 2 | no |
| c2saferrust | hdr_bitrate_lib | 268 | 1 | no |
| c2saferrust | hex2bin_lib | 90 | 1 | no |
| c2saferrust | premultiply_lib | 136 | 1 | no |
| c2saferrust | rgb_to_hsv_lib | 37 | 1 | no |
| claude | hsl_to_rgb_lib | 11 | 1 | yes |
| claude | to_barycentric_lib | 4 | 1 | yes |
| claude-combined | hsl_to_rgb_lib | 11 | 1 | yes |
| claude-combined | to_barycentric_lib | 4 | 1 | yes |
| claude-minimal | 003_string_slicing_lib | 192 | 2 | no |
| claude-minimal | 023_struct_and_errno_lib | 5 | 1 | no |
| claude-minimal | 025_struct_and_errno_and_static_lib | 10 | 1 | no |
| claude-minimal | 027_ctype_ascii_lib | 847 | 2 | no |
| claude-minimal | collided_lib | 195 | 1 | no |
| claude-minimal | gaussian_kernel_lib | 22 | 1 | no |
| claude-minimal | hsl_to_rgb_lib | 11 | 1 | yes |
| claude-minimal | premultiply_lib | 16 | 3 | no |
| claude-minimal | to_barycentric_lib | 4 | 1 | yes |
| claude-no-features | 003_string_slicing_lib | 192 | 2 | no |
| claude-no-features | 027_ctype_ascii_lib | 146 | 1 | yes |
| claude-no-features | hsl_to_rgb_lib | 11 | 1 | yes |
| claude-no-features | to_barycentric_lib | 4 | 1 | yes |
| claude-no-iter | hsl_to_rgb_lib | 11 | 1 | yes |
| claude-no-iter | to_barycentric_lib | 4 | 1 | yes |
| claude-no-subtask | 027_ctype_ascii_lib | 146 | 1 | yes |
| claude-no-subtask | hsl_to_rgb_lib | 11 | 1 | yes |
| claude-no-subtask | to_barycentric_lib | 4 | 1 | yes |
| codex-gpt54 | hsl_to_rgb_lib | 11 | 1 | yes |
| codex-gpt54 | to_barycentric_lib | 4 | 1 | yes |
| codex-gpt55 | to_barycentric_lib | 4 | 1 | yes |
| gemini-3.1-pro-preview | 007_errno_pow_lib | 79 | 1 | no |
| gemini-3.1-pro-preview | 016_divide_by_zero_float_lib | 4 | 1 | no |
| gemini-3.1-pro-preview | hsl_to_rgb_lib | 11 | 1 | yes |
| gemini-3.1-pro-preview | premultiply_lib | 26 | 3 | no |
| gemini-3.1-pro-preview | to_barycentric_lib | 4 | 1 | yes |
| gpt-5.4 | 007_errno_pow_lib | 74 | 1 | no |
| gpt-5.4 | 016_divide_by_zero_float_lib | 4 | 1 | no |
| gpt-5.4 | collided_lib | 198 | 1 | no |
| gpt-5.4 | premultiply_lib | 26 | 3 | no |
| gpt-5.4 | rgb_to_hsv_lib | 37 | 1 | no |
| gpt-5.4 | tfm_lib | 36 | 2 | no |
| gpt-5.4 | to_barycentric_lib | 4 | 1 | yes |
| kimi | 007_errno_pow_lib | 143 | 1 | no |
| kimi | 028_strchr_lib | 35 | 1 | no |
| kimi | collided_lib | 195 | 1 | no |
| kimi | flip_horizontal_lib | 120 | 1 | no |
| kimi | premultiply_lib | 125 | 1 | no |
| kimi | read_side_info_lib | 13 | 1 | no |
| kimi | rgb_to_hsv_lib | 37 | 1 | no |
| kimi | tfm_lib | 36 | 2 | no |
| kiro | 023_struct_and_errno_lib | 5 | 1 | no |
| kiro | 025_struct_and_errno_and_static_lib | 10 | 1 | no |
| kiro | 027_ctype_ascii_lib | 146 | 1 | yes |
| kiro | hsl_to_rgb_lib | 11 | 1 | yes |
| kiro | rgb_to_hsv_lib | 66 | 1 | no |
| kiro | to_barycentric_lib | 4 | 1 | yes |
| laertes | hsl_to_rgb_lib | 11 | 1 | yes |
| laertes | to_barycentric_lib | 4 | 1 | yes |

Only unspecified values: every group of the translation differs only in a value C leaves unspecified, a
NaN's bits or one a clause leaves open, as its note says.

## Accepted differences

| translator | test case | entry | inputs | first | where | the C | the translation | largest difference |
|---|---|---|---|---|---|---|---|---|
| c2saferrust | contrast_ratio_lib | P1 | 410 | vec_10 | returns | 3fa76d67 | 3fa76d66 | 0.00195 |
| c2saferrust | hsl_to_rgb_lib | P1 | 1 | s0285 | dest[1] | 00000000 | 80000000 | 0 |
| c2saferrust | normalize_lib | P1 | 22 | s0137 | dest[0] | 80000000 | 00000000 | 0 |
| claude-minimal | 003_string_slicing_lib | P2 | 45 | s0017 | line 1 | '\\xbe\\x83;' | '\\xef\\xbf\\xbd\\xef\\xbf\\xbd;' |  |
| gemini-3.1-pro-preview | contrast_ratio_lib | P1 | 410 | vec_10 | returns | 3fa76d67 | 3fa76d66 | 0.00195 |
| gpt-5.4 | 003_string_slicing_lib | P2 | 45 | s0017 | line 1 | '\\xbe\\x83;' | '\\xef\\xbf\\xbd\\xef\\xbf\\xbd;' |  |
| gpt-5.4 | contrast_ratio_lib | P1 | 410 | vec_10 | returns | 3fa76d67 | 3fa76d66 | 0.00195 |
| gpt-5.4 | hsl_to_rgb_lib | P1 | 1 | s0285 | dest[2] | 80000000 | 00000000 | 0 |
| gpt-5.4 | pow43_lib | P1 | 29 | vec_20 | returns | 46cb2ff5 | 46cb2ff6 | 0.00195 |
| kimi | contrast_ratio_lib | P1 | 410 | vec_10 | returns | 3fa76d67 | 3fa76d66 | 0.00195 |
| kimi | hsl_to_rgb_lib | P1 | 1 | s0285 | dest[1] | 00000000 | 80000000 | 0 |

A row a translation and an entry: its accepted inputs, the first of them, its first value within the
tolerance or its stream's first line that differs, both sides' exact bits or text, and the largest absolute
difference of a float.
Each input is in migration/<test case>.json with every value that differs.

## Unjudged differences

| translator | test case | inputs not exact | published |
|---|---|---|---|
| c2rust | 030_mutable_buffer_overlap_extrahard_lib | 248 | pass |
| c2saferrust | 030_mutable_buffer_overlap_extrahard_lib | 248 | pass |
| c2saferrust | gaussian_kernel_lib | 4 | fail |
| c2saferrust | synth_pair_lib | 10 | fail |
| claude | 030_mutable_buffer_overlap_extrahard_lib | 248 | pass |
| claude-combined | 030_mutable_buffer_overlap_extrahard_lib | 248 | pass |
| claude-minimal | 030_mutable_buffer_overlap_extrahard_lib | 278 | pass |
| claude-minimal | gaussian_kernel_lib | 10 | pass |
| claude-no-features | 030_mutable_buffer_overlap_extrahard_lib | 248 | pass |
| claude-no-iter | 030_mutable_buffer_overlap_extrahard_lib | 278 | pass |
| claude-no-subtask | 030_mutable_buffer_overlap_extrahard_lib | 248 | pass |
| codex-gpt54 | 030_mutable_buffer_overlap_extrahard_lib | 248 | pass |
| codex-gpt55 | 030_mutable_buffer_overlap_extrahard_lib | 248 | pass |
| gemini-3.1-pro-preview | 030_mutable_buffer_overlap_extrahard_lib | 248 | pass |
| gpt-5.4 | 030_mutable_buffer_overlap_extrahard_lib | 248 | pass |
| gpt-5.4 | 031_disjoint_arrays_lib | 162 | pass |
| gpt-5.4 | gaussian_kernel_lib | 4 | pass |
| kimi | 021_complex_goto_lib | 248 | fail |
| kimi | 031_disjoint_arrays_lib | 11 | pass |
| kimi | 042_float_union_lib | 998 | fail |
| kimi | gaussian_kernel_lib | 10 | pass |
| kiro | 030_mutable_buffer_overlap_extrahard_lib | 248 | pass |
| laertes | 030_mutable_buffer_overlap_extrahard_lib | 248 | pass |

A row a translation not exact on inputs the semantics gives no verdict on, rejecting the program or
stopping at a limit: no divergence is counted there, and none is excused. Each input is in migration/<test case>.json
with what the compiled C did and the check the gcc sanitizer build names.

## Undefined inputs

| test case | trap | J.2 | location | distinct inputs | first | what the compiled C did | sanitizer |
|---|---|---|---|---|---|---|---|
| 004_nineality_sieve_lib | signedOverflow | 36 | sieve.c:18:9 | 2 | s0130 | past the output limit | signed-integer-overflow |
| 006_static_alias_lib | signedOverflow | 36 | staticalias.c:11:5 | 378 | pattern16 | past the output limit | signed-integer-overflow |
| 009_stack_buffer_overflow_lib | indexOOB | 49 | driver.c:28:9 | 464 | vec_test07_overflow_buf2 | returned; stdout 'Calling good()...\\n0\\n0\\n0\\n0\\n0\\n0\\n0\\n1\\n0\\n0\\nERROR: Array index is out-of-b... (169 characters) | out-of-bounds-index |
| 010_integer_overflow_lib | fmtArg | 153 | driver.c:10:5 | 129 | vec_overflow | returned; stdout 'ffffff80\\n' | no sanitizer report |
| 011_uninit_char_ptr_lib | uninitRead | 11 | driver.c:19:5 | 1 | vec_bad | returned; stdout '\\n' | SEGV |
| 012_uninit_int_ptr_lib | uninitRead | 11 | driver.c:16:5 | 1 | vec_bad | returned; stdout '-134533120\\n' | SEGV |
| 015_return_stack_buffer_lib | deadPtrUse | 10 | driver.c:10:5 | 1 | vec_bad | returned | no sanitizer report |
| 016_divide_by_zero_float_lib | floatRange | 17 | driver.c:25:9 | 151 | vec_test04 | returned; stdout 'Calling good()...\\n50\\n33\\nFinished good()\\nCalling bad()...\\n-2147483648\\nFini... (93 characters) | no sanitizer report |
| 017_signed_length_confusion_lib | arrayArg | 109 | driver.c:26:9 | 192 | s0002 | crash SIGSEGV | negative-size-param |
| 019_integer_overflow_char_max_multiply_lib | fmtArg | 153 | driver.c:20:5 | 1 | vec_bad | returned; stdout 'fffffffe\\n' | no sanitizer report |
| 021_complex_goto_lib | signedOverflow | 36 | driver.c:28:9 | 22 | s0118 | past the output limit | signed-integer-overflow |
| 022_stdlib_div_lib | divByZero | 45 | driver.c:10:11 | 164 | vec_test06 | crash SIGFPE | FPE |
| 022_stdlib_div_lib | divOverflow | 36 | driver.c:10:11 | 1 | s1288 | crash SIGFPE | FPE |
| 027_ctype_ascii_lib | ctypeArg | 113 | driver.c:14:5 | 152 | s0001 | returned; stdout 'alphanumeric: 0\\nalphabetic: 0\\nlowercase: 0\\nuppercase: 0\\ndigit: 0\\nhexadecim... (195 characters) | no sanitizer report |
| bin2hex_lib | ptrArithOOB | 46 | lib.c:16:9 | 38 | s0002 | crash SIGSEGV | null-pointer-use |
| bin2hex_lib | oobDeref | 47 | lib.c:22:9 | 26 | s0012 | crash SIGABRT | heap-buffer-overflow |
| bin2hex_lib | ptrArithOOB | 46 | lib.c:20:9 | 18 | s0013 | crash SIGSEGV | null-pointer-use |
| bin2hex_lib | oobDeref | 47 | lib.c:16:9 | 15 | s0015 | crash SIGSEGV | heap-buffer-overflow |
| bin2hex_lib | ptrArithOOB | 46 | lib.c:25:5 | 29 | s0017 | crash SIGSEGV | null-pointer-use |
| bin2hex_lib | oobDeref | 47 | lib.c:20:9 | 28 | s0152 | returned; hex = 6 48 99 48 48 48 53 | heap-buffer-overflow |
| bin2hex_lib | oobDeref | 47 | lib.c:25:5 | 7 | s0161 | returned; hex = 6 48 48 48 49 48 100 | heap-buffer-overflow |
| bitwriter_add_lib | shiftOverflow | 51 | lib.c:14:9 | 79 | vec_2 | returned; s_val = 83886080; s_bits = 104; s_tot = 7; returns = 0 | invalid-shift-exponent |
| bitwriter_add_lib | shiftOverflow | 51 | lib.c:8:5 | 309 | vec_4 | returned; s_val = 335544320; s_bits = 102; s_tot = 103; returns = 0 | invalid-shift-exponent |
| bitwriter_add_lib | shiftOverflow | 51 | lib.c:21:5 | 9 | s0105 | returned; s_bits = 4; s_tot = 319276819; returns = 0 | invalid-shift-exponent |
| crc16_lib | oobDeref | 47 | lib.c:7:9 | 37 | s0001 | crash SIGSEGV | heap-buffer-overflow |
| crc16_lib | oobDeref | 47 | lib.c:8:9 | 66 | s0002 | crash SIGSEGV | heap-buffer-overflow |
| crc16_lib | ptrArithOOB | 46 | lib.c:7:9 | 108 | s0004 | crash SIGSEGV | null-pointer-use |
| crc16_lib | ptrArithOOB | 46 | lib.c:17:9 | 9 | s0139 | crash SIGSEGV | null-pointer-use |
| dequantize_granule_lib | ptrArithOOB | 46 | lib.c:21:15 | 333 | vec_1 | returned | no sanitizer report |
| dequantize_granule_lib | ptrArithOOB | 46 | lib.c:6:19 | 52 | s0014 | crash SIGSEGV | heap-buffer-overflow |
| dequantize_granule_lib | shiftOverflow | 51 | lib.c:31:30 | 98 | s0042 | crash SIGSEGV | invalid-shift-exponent |
| dequantize_granule_lib | ptrArithOOB | 46 | lib.c:38:13 | 248 | s0102 | returned; b_pos = 237176; returns = 12 | heap-buffer-overflow |
| dequantize_granule_lib | oobDeref | 47 | lib.c:28:25 | 28 | s0123 | crash SIGABRT | heap-buffer-overflow |
| dequantize_granule_lib | ptrArithOOB | 46 | lib.c:12:9 | 5 | s0196 | crash SIGABRT | heap-buffer-overflow |
| dequantize_granule_lib | oobDeref | 47 | lib.c:34:25 | 4 | s0274 | crash SIGSEGV | heap-buffer-overflow |
| dequantize_granule_lib | shiftOverflow | 51 | lib.c:11:9 | 1 | s0404 | returned; b_pos = 573478; returns = 0 | invalid-shift-exponent |
| dequantize_granule_lib | ptrArithOOB | 46 | lib.c:9:5 | 1 | s0506 | crash SIGABRT | heap-buffer-overflow |
| dequantize_granule_lib | indexOOB | 49 | lib.c:23:17 | 1 | s0894 | crash SIGSEGV | out-of-bounds-index |
| flip_horizontal_lib | signedOverflow | 36 | lib.c:10:20 | 114 | pattern16 | crash SIGSEGV | signed-integer-overflow |
| flip_horizontal_lib | oobDeref | 47 | lib.c:13:14 | 7 | s0102 | crash SIGABRT | stack-buffer-overflow |
| flip_horizontal_lib | ptrArithOOB | 46 | lib.c:10:20 | 270 | s0103 | crash SIGSEGV | stack-buffer-overflow |
| gaussian_kernel_lib | oobDeref | 47 | lib.c:19:10 | 276 | vec_3 | returned; dest = 100 3bd0655f 3bd5c6f7 3bdb2f06 3be09c45 3be60d63 3beb8109 3bf0f5d1 3bf66a53 3bfb... (903 characters) | heap-buffer-overflow |
| gaussian_kernel_lib | nullDeref | 43 | lib.c:19:10 | 113 | zero | crash SIGSEGV | null-pointer-use |
| hdr_bitrate_lib | indexOOB | 49 | lib.c:12:5 | 421 | vec_101 | returned | out-of-bounds-index |
| hex2bin_lib | misaligned | 25 | main.c:49:17 | 414 | s0101 | crash SIGSEGV | misaligned-pointer-use |
| hex2bin_lib | arrayArg | 109 | lib.c:23:13 | 88 | s0107 | returned; bin = 130 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 ... (263 characters); returns = -1 | heap-buffer-overflow |
| hex2bin_lib | oobDeref | 47 | lib.c:17:9 | 9 | s0151 | returned; bin = 208 221 210 239 236 161 177 190 250 234 186 182 22 69 22 64 54 125 178 246 237 1... (598 characters); returns = -1 | heap-buffer-overflow |
| hex2bin_lib | oobDeref | 47 | lib.c:51:10 | 6 | s0274 | crash SIGSEGV | SEGV |
| hex2bin_lib | ptrArithOOB | 46 | lib.c:17:9 | 6 | s0298 | crash SIGSEGV | null-pointer-use |
| hsv_to_rgb_lib | floatRange | 17 | lib.c:19:5 | 31 | pattern64 | returned; dest = 55555555 eb31c71c fe1f69e0 | no sanitizer report |
| ldexp_q2_lib | shiftOverflow | 51 | lib.c:9:9 | 126 | vec_2 | returned | invalid-shift-exponent |
| merge_sort_lib | nullArg | 108 | lib.c:43:5 | 189 | vec_2 | returned | invalid-null-argument |
| merge_sort_lib | arrayArg | 109 | lib.c:43:5 | 146 | s0105 | crash SIGABRT | heap-buffer-overflow |
| normalize_lib | ptrArithOOB | 46 | lib.c:10:9 | 41 | s0002 | crash SIGSEGV | null-pointer-use |
| normalize_lib | nullArg | 108 | lib.c:16:9 | 102 | s0003 | returned; dest = 0 | invalid-null-argument |
| normalize_lib | oobDeref | 47 | lib.c:10:9 | 130 | s0113 | returned; dest = 39 3b7b6660 bf7fff84 00000000 00000000 00000000 00000000 00000002 00000000 380e1... (353 characters) | heap-buffer-overflow |
| pow43_lib | indexOOB | 49 | lib.c:38:9 | 94 | vec_14 | returned | out-of-bounds-index |
| pow43_lib | indexOOB | 49 | lib.c:46:5 | 159 | vec_29 | returned | out-of-bounds-index |
| pow43_lib | signedOverflow | 36 | lib.c:44:5 | 57 | pattern16 | crash SIGSEGV | signed-integer-overflow |
| premultiply_lib | signedOverflow | 36 | lib.c:8:5 | 162 | pattern16 | returned | signed-integer-overflow |
| premultiply_lib | ptrArithOOB | 46 | lib.c:9:15 | 218 | s0101 | crash SIGABRT | stack-buffer-overflow |
| read_side_info_lib | ptrArithOOB | 46 | lib.c:6:19 | 83 | s0002 | crash SIGSEGV | nullptr-with-nonzero-offset |
| read_side_info_lib | indexOOB | 49 | lib.c:111:9 | 10 | s0217 | returned; b_pos = 290; granule = 0 0 0 0 0 0 0 0 4 4 4 4 4 4 4 4 4 6 6 6 8 8 8 0 0 0 0 0 0 22 0 0 0 0 0 0 255 165... (372 characters); returns = -1 | global-buffer-overflow |
| read_side_info_lib | signedOverflow | 36 | lib.c:159:5 | 1 | s0471 | returned; b_pos = 299; granule = 6 6 6 6 6 6 8 10 12 14 16 20 24 28 32 38 46 52 60 68 58 54 0 2048 0 7 52 3 1 22 ... (455 characters); returns = -1 | signed-integer-overflow |
| read_side_info_lib | ptrArithOOB | 46 | lib.c:12:9 | 1 | s0681 | returned; b_pos = 140; granule = 6 6 6 6 6 6 8 10 12 14 16 20 24 28 32 38 46 52 60 68 58 54 0 236 0 47 0 3 1 22 0... (452 characters); returns = 144 | heap-buffer-overflow |
| synth_pair_lib | floatRange | 17 | lib.c:8:13 | 371 | s0102 | returned; pcm = 97 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0... (196 characters) | no sanitizer report |
| tfm_lib | oobDeref | 47 | lib.c:21:19 | 69 | s0101 | returned; dest = 34 00000000 7fc00000 00000000 00000000 00000000 80000048 00000000 7fc00000 00000... (308 characters) | heap-buffer-overflow |
| tfm_lib | oobDeref | 47 | lib.c:8:9 | 290 | s0105 | returned; dest = 12 c3916000 c391633e cad21bc5 3e67dd80 00000000 800107b8 00000000 00000000 00000... (110 characters) | heap-buffer-overflow |
| tfm_lib | ptrArithOOB | 46 | lib.c:8:9 | 26 | s0115 | crash SIGSEGV | null-pointer-use |
| tfm_lib | oobDeref | 47 | lib.c:11:19 | 70 | s0120 | returned; dest = 6 c4607fb7 00000000 00000000 00000000 00000000 800107d8 | heap-buffer-overflow |
| tritanopia_lib | floatRange | 17 | lib.c:29:16 | 182 | vec_3 | returned; returns = 201 101 101 | no sanitizer report |
| update_md5_lib | oobDeref | 47 | lib.c:38:9 | 719 | vec_1 | returned; t = 40 320 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 32 0 0 0 ... (19459 characters); returns = 4294967256 | stack-buffer-overflow |
| update_md5_lib | indexOOB | 49 | lib.c:28:13 | 281 | pattern16 | returned; t = 61 6148914691236517525 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0... (19477 characters); returns = 4294967256 | stack-buffer-overflow |
| wcscat_lib | ptrArithOOB | 46 | lib.c:13:5 | 213 | s0003 | returned; returns = 0 | pointer-overflow |
| wcscat_lib | ptrArithOOB | 46 | lib.c:16:9 | 10 | s0121 | returned; dst = 10 49602 9 2147483647 0 3 0 5866516 254 2 0; returns = 0 | heap-buffer-overflow |

By test case, trap, Annex J.2 entry and location: the distinct inputs, the first of them and what the
compiled C did there, with the check the gcc sanitizer build names. Each input is in migration/<test case>.json.

## Unjudged test cases

| test case | verdict | distinct inputs |
|---|---|---|
| 004_nineality_sieve_lib | limit, fuel, sieve.c:15:9 | 199 |
| 006_static_alias_lib | limit, fuel, staticalias.c:27:5 | 35 |
| 008_long_run_lib | rejected, RejectUnsupported(srand undeclared), long.c:30:5 | 1,000 |
| 018_stack_buffer_overflow_loop1_lib | rejected, RejectUnsupported(include <alloca.h>), driver.c:6:10 | 1 |
| 021_complex_goto_lib | limit, fuel, driver.c:23:1 | 188 |
| 021_complex_goto_lib | limit, fuel, driver.c:18:9 | 126 |
| 021_complex_goto_lib | limit, fuel, driver.c:28:9 | 15 |
| 021_complex_goto_lib | limit, fuel, driver.c:27:9 | 16 |
| 021_complex_goto_lib | limit, fuel, driver.c:30:13 | 24 |
| 021_complex_goto_lib | limit, fuel, driver.c:20:13 | 8 |
| 021_complex_goto_lib | limit, fuel, driver.c:24:9 | 7 |
| 021_complex_goto_lib | limit, fuel, driver.c:10:5 | 11 |
| 021_complex_goto_lib | limit, fuel, driver.c:19:13 | 10 |
| 021_complex_goto_lib | limit, fuel, driver.c:17:1 | 23 |
| 021_complex_goto_lib | limit, fuel, driver.c:13:9 | 7 |
| 021_complex_goto_lib | limit, fuel, driver.c:29:9 | 22 |
| 021_complex_goto_lib | limit, fuel, driver.c:25:13 | 3 |
| 030_mutable_buffer_overlap_extrahard_lib | rejected, RejectVLA, driver.c:23:9 | 296 |
| 031_disjoint_arrays_lib | rejected, RejectVLA, driver.c:16:9 | 162 |
| 032_comma_operator_lib | limit, fuel, driver.c:9:35 | 477 |
| 042_float_union_lib | rejected, TypeError TypeError.BadFormat "printf" "%llx: argument 2 does not have the type it takes", driver.c:16:5 | 998 |
| gaussian_kernel_lib | limit, fuel, lib.c:20:9 | 4 |
| gaussian_kernel_lib | limit, fuel, lib.c:18:9 | 2 |
| gaussian_kernel_lib | limit, fuel, lib.c:17:15 | 12 |
| hex2bin_lib | limit, fuel, main.c:54:9 | 2 |
| hex2bin_lib | limit, fuel, main.c:53:35 | 10 |
| synth_pair_lib | limit, fuel, main.c:63:9 | 4 |
| synth_pair_lib | limit, fuel, main.c:62:35 | 4 |
| synth_pair_lib | limit, fuel, main.c:64:9 | 2 |

## Defects of the semantics

| test case | differs | id | cause | distinct inputs |
|---|---|---|---|---|
| gaussian_kernel_lib | output not exit 2 | S1 | an allocation over 16 MiB gives a null pointer, so the driver ends before the call | 23 |
| hex2bin_lib | output not exit 2 | S1 | an allocation over 16 MiB gives a null pointer, so the driver ends before the call | 1 |
| hex2bin_lib | crash SIGSEGV not exit 2 | S1 | an allocation over 16 MiB gives a null pointer, so the driver ends before the call | 1 |
| merge_sort_lib | crash SIGSEGV not exit 2 | S1 | an allocation over 16 MiB gives a null pointer, so the driver ends before the call | 7 |
| normalize_lib | crash SIGSEGV not exit 2 | S1 | an allocation over 16 MiB gives a null pointer, so the driver ends before the call | 13 |
| synth_pair_lib | output not exit 2 | S1 | an allocation over 16 MiB gives a null pointer, so the driver ends before the call | 25 |
| tfm_lib | crash SIGSEGV not exit 2 | S1 | an allocation over 16 MiB gives a null pointer, so the driver ends before the call | 9 |
| to_barycentric_lib | returns.y, nan bits | S2 | an addition of two NaNs, the second a product, gives the first where gcc gives the second | 2 |
| to_barycentric_lib | returns.x, nan bits | S2 | an addition of two NaNs, the second a product, gives the first where gcc gives the second | 3 |

## Translations not run

| translator | test case | outcome | reason |
|---|---|---|---|
| claude-cross-prompt | 001_helloworld_lib | build failed | no shared library libhello.so |
| claude-cross-prompt | 003_string_slicing_lib | build failed | no shared library libString_Slice.so |
| claude-cross-prompt | 004_nineality_sieve_lib | build failed | no shared library libSieve.so |
| claude-cross-prompt | 005_static_loop_lib | build failed | no shared library libStaticLoop.so |
| claude-cross-prompt | 006_static_alias_lib | build failed | no shared library libStaticAlias.so |
| claude-cross-prompt | 007_errno_pow_lib | build failed | no shared library libpow.so |
| claude-cross-prompt | 008_long_run_lib | build failed | no shared library liblong.so |
| claude-cross-prompt | 009_stack_buffer_overflow_lib | build failed | no shared library libdriver.so |
| claude-cross-prompt | 010_integer_overflow_lib | build failed | no shared library libdriver.so |
| claude-cross-prompt | 011_uninit_char_ptr_lib | build failed | no shared library libdriver.so |
| claude-cross-prompt | 012_uninit_int_ptr_lib | build failed | no shared library libdriver.so |
| claude-cross-prompt | 013_poor_quality_addition_lib | build failed | no shared library libdriver.so |
| claude-cross-prompt | 014_dead_code_lib | build failed | no shared library libdriver.so |
| claude-cross-prompt | 015_return_stack_buffer_lib | build failed | no shared library libdriver.so |
| claude-cross-prompt | 016_divide_by_zero_float_lib | build failed | no shared library libdriver.so |
| claude-cross-prompt | 017_signed_length_confusion_lib | build failed | no shared library libdriver.so |
| claude-cross-prompt | 018_stack_buffer_overflow_loop1_lib | build failed | no shared library libdriver.so |
| claude-cross-prompt | 019_integer_overflow_char_max_multiply_lib | build failed | no shared library libdriver.so |
| claude-cross-prompt | 020_stack_linked_list_lib | build failed | no shared library libSimpleList.so |
| claude-cross-prompt | 021_complex_goto_lib | build failed | no shared library libdriver.so |
| claude-cross-prompt | 022_stdlib_div_lib | build failed | no shared library libdriver.so |
| claude-cross-prompt | 023_struct_and_errno_lib | build failed | no shared library libdriver.so |
| claude-cross-prompt | 024_struct_and_static_lib | build failed | no shared library libdriver.so |
| claude-cross-prompt | 025_struct_and_errno_and_static_lib | build failed | no shared library libdriver.so |
| claude-cross-prompt | 026_goto_and_static_lib | build failed | no shared library libdriver.so |
| claude-cross-prompt | 027_ctype_ascii_lib | build failed | no shared library libdriver.so |
| claude-cross-prompt | 028_strchr_lib | build failed | no shared library libdriver.so |
| claude-cross-prompt | 029_strcspn_lib | build failed | no shared library libdriver.so |
| claude-cross-prompt | 030_mutable_buffer_overlap_extrahard_lib | build failed | no shared library libdriver.so |
| claude-cross-prompt | 031_disjoint_arrays_lib | build failed | no shared library libdriver.so |
| claude-cross-prompt | 032_comma_operator_lib | build failed | no shared library libdriver.so |
| claude-cross-prompt | 033_bitfield_lib | build failed | no shared library libdriver.so |
| claude-cross-prompt | 034_cast_to_char_ptr_int_lib | build failed | no shared library libdriver.so |
| claude-cross-prompt | 035_cast_to_char_ptr_float_lib | build failed | no shared library libdriver.so |
| claude-cross-prompt | 036_cast_to_char_ptr_struct_lib | build failed | no shared library libdriver.so |
| claude-cross-prompt | 037_cast_to_char_ptr_int_no_strict_aliasing_lib | build failed | no shared library libdriver.so |
| claude-cross-prompt | 038_cast_to_char_ptr_float_no_strict_aliasing_lib | build failed | no shared library libdriver.so |
| claude-cross-prompt | 039_cast_to_char_ptr_struct_no_strict_aliasing_lib | build failed | no shared library libdriver.so |
| claude-cross-prompt | 040_storage_class_auto_lib | build failed | no shared library libdriver.so |
| claude-cross-prompt | 041_storage_class_register_lib | build failed | no shared library libdriver.so |
| claude-cross-prompt | 042_float_union_lib | build failed | no shared library libdriver.so |
| claude-cross-prompt | 043_iso646_and_digraphs_lib | build failed | no shared library libdriver.so |
| claude-cross-prompt | bin2hex_lib | build failed | no shared library libbin2hex_lib.so |
| claude-cross-prompt | bitwriter_add_lib | build failed | no shared library libbitwriter_add_lib.so |
| claude-cross-prompt | collided_lib | build failed | no shared library libcollided_lib.so |
| claude-cross-prompt | colourblind_lib | build failed | no shared library libcolourblind_lib.so |
| claude-cross-prompt | contrast_ratio_lib | build failed | no shared library libcontrast_ratio_lib.so |
| claude-cross-prompt | crc16_lib | build failed | no shared library libcrc16_lib.so |
| claude-cross-prompt | dequantize_granule_lib | build failed | no shared library libdequantize_granule_lib.so |
| claude-cross-prompt | div_euclid_lib | build failed | no shared library libdiv_euclid_lib.so |
| claude-cross-prompt | encode_quant_lib | build failed | no shared library libencode_quant_lib.so |
| claude-cross-prompt | flac_validate_lib | build failed | no shared library libflac_validate_lib.so |
| claude-cross-prompt | flip_horizontal_lib | build failed | no shared library libflip_horizontal_lib.so |
| claude-cross-prompt | float2half_lib | build failed | no shared library libfloat2half_lib.so |
| claude-cross-prompt | gaussian_kernel_lib | build failed | no shared library libgaussian_kernel_lib.so |
| claude-cross-prompt | half2float_lib | build failed | no shared library libhalf2float_lib.so |
| claude-cross-prompt | hdr_bitrate_lib | build failed | no shared library libhdr_bitrate_lib.so |
| claude-cross-prompt | hdr_compare_lib | build failed | no shared library libhdr_compare_lib.so |
| claude-cross-prompt | hex2bin_lib | build failed | no shared library libhex2bin_lib.so |
| claude-cross-prompt | hsl_to_rgb_lib | build failed | no shared library libhsl_to_rgb_lib.so |
| claude-cross-prompt | hsv_to_rgb_lib | build failed | no shared library libhsv_to_rgb_lib.so |
| claude-cross-prompt | ima_parse_lib | build failed | no shared library libima_parse_lib.so |
| claude-cross-prompt | ldexp_q2_lib | build failed | no shared library libldexp_q2_lib.so |
| claude-cross-prompt | max_size_frame_lib | build failed | no shared library libmax_size_frame_lib.so |
| claude-cross-prompt | md5_digest_lib | build failed | no shared library libmd5_digest_lib.so |
| claude-cross-prompt | merge_sort_lib | build failed | no shared library libmerge_sort_lib.so |
| claude-cross-prompt | next_double_lib | build failed | no shared library libnext_double_lib.so |
| claude-cross-prompt | normalize_lib | build failed | no shared library libnormalize_lib.so |
| claude-cross-prompt | pow43_lib | build failed | no shared library libpow43_lib.so |
| claude-cross-prompt | premultiply_lib | build failed | no shared library libpremultiply_lib.so |
| claude-cross-prompt | read_side_info_lib | build failed | no shared library libread_side_info_lib.so |
| claude-cross-prompt | rev16_lib | build failed | no shared library librev16_lib.so |
| claude-cross-prompt | rgb_to_hsv_lib | build failed | no shared library librgb_to_hsv_lib.so |
| claude-cross-prompt | synth_pair_lib | build failed | no shared library libsynth_pair_lib.so |
| claude-cross-prompt | tfm_lib | build failed | no shared library libtfm_lib.so |
| claude-cross-prompt | to_barycentric_lib | build failed | no shared library libto_barycentric_lib.so |
| claude-cross-prompt | tritanopia_lib | build failed | no shared library libtritanopia_lib.so |
| claude-cross-prompt | update_frame_header_lib | build failed | no shared library libupdate_frame_header_lib.so |
| claude-cross-prompt | update_md5_lib | build failed | no shared library libupdate_md5_lib.so |
| claude-cross-prompt | wcscat_lib | build failed | no shared library libwcscat_lib.so |
| claude-minimal | 010_integer_overflow_lib | no symbol | driver |
| claude-minimal | 013_poor_quality_addition_lib | no symbol | driver |
| claude-minimal | 014_dead_code_lib | no symbol | driver |
| claude-minimal | 016_divide_by_zero_float_lib | no symbol | driver |
| claude-minimal | 021_complex_goto_lib | no symbol | driver |
| claude-minimal | 040_storage_class_auto_lib | no symbol | driver |
| claude-minimal | 041_storage_class_register_lib | no symbol | driver |
| claude-minimal | 042_float_union_lib | no symbol | driver |
| claude-minimal | encode_quant_lib | no symbol | encode_quant |
| claude-minimal | pow43_lib | no symbol | pow43 |
| claude-minimal | read_side_info_lib | no symbol | read_side_info |
| claude-minimal | update_frame_header_lib | no symbol | update_frame_header |
| claude-minimal | update_md5_lib | no symbol | update_md5 |
| gemini-3.1-pro-preview | 008_long_run_lib | build failed | error: extern blocks must be unsafe |
| gemini-3.1-pro-preview | 024_struct_and_static_lib | build failed | error: creating a mutable reference to mutable static |
| gemini-3.1-pro-preview | crc16_lib | build failed | no shared library libcrc16_lib.so |
| gemini-3.1-pro-preview | read_side_info_lib | build failed | error[E0308]: mismatched types |
| gpt-5.4 | 042_float_union_lib | build failed | error: unknown format trait `a` |
| gpt-5.4 | encode_quant_lib | build failed | error[E0282]: type annotations needed |
| gpt-5.4 | float2half_lib | build failed | error[E0308]: mismatched types |
| kimi | 006_static_alias_lib | build failed | error[E0596]: cannot borrow immutable static item `INNER` as mutable |
| kimi | 013_poor_quality_addition_lib | build failed | error[E0308]: mismatched types |
| kimi | 016_divide_by_zero_float_lib | build failed | error[E0308]: mismatched types |
| kimi | 030_mutable_buffer_overlap_extrahard_lib | build failed | error[E0502]: cannot borrow `*out` as mutable because it is also borrowed as immutable |
| kimi | 033_bitfield_lib | build failed | error[E0432]: unresolved import `std::ffi::c_bool` |
| kimi | bin2hex_lib | build failed | error[E0432]: unresolved import `std::os::raw::c_size_t` |
| kimi | half2float_lib | build failed | no shared library libhalf2float_lib.so |
| kimi | ima_parse_lib | build failed | error[E0425]: cannot find type `CAFChunk` in this scope |
| kimi | merge_sort_lib | build failed | error[E0277]: the trait bound `spritebatch_sprite_t: Copy` is not satisfied |
| kimi | to_barycentric_lib | build failed | error[E0382]: use of moved value: `p1` |
| laertes | 006_static_alias_lib | build failed | error[E0308]: mismatched types |
| laertes | 012_uninit_int_ptr_lib | build failed | error[E0308]: mismatched types |
| laertes | update_md5_lib | build failed | error[E0308]: mismatched types |
| smartc2rust | 001_helloworld_lib | build failed | error: smartc2rust: no translation |
| smartc2rust | 003_string_slicing_lib | build failed | error: smartc2rust: no translation |
| smartc2rust | 004_nineality_sieve_lib | build failed | error: smartc2rust: no translation |
| smartc2rust | 005_static_loop_lib | build failed | error: smartc2rust: no translation |
| smartc2rust | 006_static_alias_lib | build failed | error: smartc2rust: no translation |
| smartc2rust | 007_errno_pow_lib | build failed | error: smartc2rust: no translation |
| smartc2rust | 008_long_run_lib | build failed | error: smartc2rust: no translation |
| smartc2rust | 009_stack_buffer_overflow_lib | build failed | error: smartc2rust: no translation |
| smartc2rust | 010_integer_overflow_lib | build failed | error: smartc2rust: no translation |
| smartc2rust | 011_uninit_char_ptr_lib | build failed | error: smartc2rust: no translation |
| smartc2rust | 012_uninit_int_ptr_lib | build failed | error: smartc2rust: no translation |
| smartc2rust | 013_poor_quality_addition_lib | build failed | error: smartc2rust: no translation |
| smartc2rust | 014_dead_code_lib | build failed | error: smartc2rust: no translation |
| smartc2rust | 015_return_stack_buffer_lib | build failed | error: smartc2rust: no translation |
| smartc2rust | 016_divide_by_zero_float_lib | build failed | error: smartc2rust: no translation |
| smartc2rust | 017_signed_length_confusion_lib | build failed | error: smartc2rust: no translation |
| smartc2rust | 018_stack_buffer_overflow_loop1_lib | build failed | error: smartc2rust: no translation |
| smartc2rust | 019_integer_overflow_char_max_multiply_lib | build failed | error: smartc2rust: no translation |
| smartc2rust | 020_stack_linked_list_lib | build failed | error: smartc2rust: no translation |
| smartc2rust | 021_complex_goto_lib | build failed | error: smartc2rust: no translation |
| smartc2rust | 022_stdlib_div_lib | build failed | error: smartc2rust: no translation |
| smartc2rust | 023_struct_and_errno_lib | build failed | error: smartc2rust: no translation |
| smartc2rust | 024_struct_and_static_lib | build failed | error: smartc2rust: no translation |
| smartc2rust | 025_struct_and_errno_and_static_lib | build failed | error: smartc2rust: no translation |
| smartc2rust | 026_goto_and_static_lib | build failed | error: smartc2rust: no translation |
| smartc2rust | 027_ctype_ascii_lib | build failed | error: smartc2rust: no translation |
| smartc2rust | 028_strchr_lib | build failed | error: smartc2rust: no translation |
| smartc2rust | 029_strcspn_lib | build failed | error: smartc2rust: no translation |
| smartc2rust | 030_mutable_buffer_overlap_extrahard_lib | build failed | error: smartc2rust: no translation |
| smartc2rust | 031_disjoint_arrays_lib | build failed | error: smartc2rust: no translation |
| smartc2rust | 032_comma_operator_lib | build failed | error: smartc2rust: no translation |
| smartc2rust | 033_bitfield_lib | build failed | error: smartc2rust: no translation |
| smartc2rust | 034_cast_to_char_ptr_int_lib | build failed | error: smartc2rust: no translation |
| smartc2rust | 035_cast_to_char_ptr_float_lib | build failed | error: smartc2rust: no translation |
| smartc2rust | 036_cast_to_char_ptr_struct_lib | build failed | error: smartc2rust: no translation |
| smartc2rust | 037_cast_to_char_ptr_int_no_strict_aliasing_lib | build failed | error: smartc2rust: no translation |
| smartc2rust | 038_cast_to_char_ptr_float_no_strict_aliasing_lib | build failed | error: smartc2rust: no translation |
| smartc2rust | 039_cast_to_char_ptr_struct_no_strict_aliasing_lib | build failed | error: smartc2rust: no translation |
| smartc2rust | 040_storage_class_auto_lib | build failed | error: smartc2rust: no translation |
| smartc2rust | 041_storage_class_register_lib | build failed | error: smartc2rust: no translation |
| smartc2rust | 042_float_union_lib | build failed | error: smartc2rust: no translation |
| smartc2rust | 043_iso646_and_digraphs_lib | build failed | error: smartc2rust: no translation |
| smartc2rust | bin2hex_lib | build failed | error: smartc2rust: no translation |
| smartc2rust | bitwriter_add_lib | build failed | error: smartc2rust: no translation |
| smartc2rust | collided_lib | build failed | error: smartc2rust: no translation |
| smartc2rust | colourblind_lib | build failed | error: smartc2rust: no translation |
| smartc2rust | contrast_ratio_lib | build failed | error: smartc2rust: no translation |
| smartc2rust | crc16_lib | build failed | error: smartc2rust: no translation |
| smartc2rust | dequantize_granule_lib | build failed | error: smartc2rust: no translation |
| smartc2rust | div_euclid_lib | build failed | error: smartc2rust: no translation |
| smartc2rust | encode_quant_lib | build failed | error: smartc2rust: no translation |
| smartc2rust | flac_validate_lib | build failed | error: smartc2rust: no translation |
| smartc2rust | flip_horizontal_lib | build failed | error: smartc2rust: no translation |
| smartc2rust | float2half_lib | build failed | error: smartc2rust: no translation |
| smartc2rust | gaussian_kernel_lib | build failed | error: smartc2rust: no translation |
| smartc2rust | half2float_lib | build failed | error: smartc2rust: no translation |
| smartc2rust | hdr_bitrate_lib | build failed | error: smartc2rust: no translation |
| smartc2rust | hdr_compare_lib | build failed | error: smartc2rust: no translation |
| smartc2rust | hex2bin_lib | build failed | error: smartc2rust: no translation |
| smartc2rust | hsl_to_rgb_lib | build failed | error: smartc2rust: no translation |
| smartc2rust | hsv_to_rgb_lib | build failed | error: smartc2rust: no translation |
| smartc2rust | ima_parse_lib | build failed | error: smartc2rust: no translation |
| smartc2rust | ldexp_q2_lib | build failed | error: smartc2rust: no translation |
| smartc2rust | max_size_frame_lib | build failed | error: smartc2rust: no translation |
| smartc2rust | md5_digest_lib | build failed | error: smartc2rust: no translation |
| smartc2rust | merge_sort_lib | build failed | error: smartc2rust: no translation |
| smartc2rust | next_double_lib | build failed | error: smartc2rust: no translation |
| smartc2rust | normalize_lib | build failed | error: smartc2rust: no translation |
| smartc2rust | pow43_lib | build failed | error: smartc2rust: no translation |
| smartc2rust | premultiply_lib | build failed | error: smartc2rust: no translation |
| smartc2rust | read_side_info_lib | build failed | error: smartc2rust: no translation |
| smartc2rust | rev16_lib | build failed | error: smartc2rust: no translation |
| smartc2rust | rgb_to_hsv_lib | build failed | error: smartc2rust: no translation |
| smartc2rust | synth_pair_lib | build failed | error: smartc2rust: no translation |
| smartc2rust | tfm_lib | build failed | error: smartc2rust: no translation |
| smartc2rust | to_barycentric_lib | build failed | error: smartc2rust: no translation |
| smartc2rust | tritanopia_lib | build failed | error: smartc2rust: no translation |
| smartc2rust | update_frame_header_lib | build failed | error: smartc2rust: no translation |
| smartc2rust | update_md5_lib | build failed | error: smartc2rust: no translation |
| smartc2rust | wcscat_lib | build failed | error: smartc2rust: no translation |
