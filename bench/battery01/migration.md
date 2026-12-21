# Battery 01 of the public test corpus: the library programs' translations on seeded inputs

battery commit: 37960ee08a7c644ee66e29855eca33903f702e67
translations commit: 38352c21068c8ebcf58457ee246cd97feefeea86

## Summary

- Rust: 1.94.1
- generator: version 1, seed 20261220
- test cases: 80
- files: 80,400
- distinct inputs: 59,126
- distinct inputs given to the translations: 58,088
- distinct inputs the C does not finish: 306
- distinct inputs the driver refuses: 732
- translations: 1,360
- translations run: 1,110
- translations not run: 250
- inputs run, each once for each translation: 811,070
- inputs exact: 708,301
- inputs accepted by P1: 1,664
- inputs undefined: 79,889
- inputs unjudged: 8,694
- inputs semantics defect: 468
- inputs divergence: 12,054
- translations with a divergence: 74
- test cases with a divergence: 27
- translators with a divergence: 15
- divergence groups, a reproducer each: 96
- groups whose C the runner passes: 90
- groups whose C the runner has no result for: 6
- groups the runner does not confirm: 0
- groups whose translation the runner passes: 18
- published passes with a divergence, translations: 49
- translations whose every divergence is in a value C leaves unspecified: 16
- published passes whose every divergence is in a value C leaves unspecified, translations: 16
- translations with an unjudged difference: 70
- published passes with an unjudged difference, translations: 59
- test cases whose every translation that builds ran, and was judged on every input: 53

A translation with no divergence has none on these inputs; that does not show it correct. An input is counted
once for each translation run on it: the columns from exact to divergence count inputs, the others
translations. Accepted inputs are not exact, and a reader who refuses an entry counts them as divergences.

## Translators

| translator | translations run | translations not run | inputs run | exact | accepted by P1 | undefined | unjudged | semantics defect | divergence | translations with a divergence | published passes with a divergence |
|---|---|---|---|---|---|---|---|---|---|---|---|
| c2rust | 60 | 20 | 45,144 | 39,971 | 0 | 4,910 | 227 | 32 | 4 | 1 | 1 |
| c2saferrust | 60 | 20 | 45,144 | 32,103 | 410 | 4,910 | 2,486 | 32 | 5,203 | 18 | 7 |
| claude | 80 | 0 | 58,088 | 52,296 | 0 | 5,561 | 195 | 32 | 4 | 1 | 1 |
| claude-combined | 80 | 0 | 58,088 | 52,264 | 0 | 5,561 | 227 | 32 | 4 | 1 | 1 |
| claude-cross-prompt | 0 | 80 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 |
| claude-minimal | 67 | 13 | 49,470 | 42,764 | 0 | 4,723 | 853 | 32 | 1,098 | 7 | 7 |
| claude-no-features | 80 | 0 | 58,088 | 51,986 | 0 | 5,561 | 227 | 32 | 282 | 3 | 3 |
| claude-no-iter | 80 | 0 | 58,088 | 52,242 | 0 | 5,561 | 249 | 32 | 4 | 1 | 1 |
| claude-no-subtask | 80 | 0 | 58,088 | 52,154 | 0 | 5,561 | 227 | 32 | 114 | 2 | 2 |
| codex-gpt54 | 80 | 0 | 58,088 | 52,253 | 0 | 5,561 | 238 | 32 | 4 | 1 | 1 |
| codex-gpt55 | 80 | 0 | 58,088 | 52,275 | 0 | 5,561 | 216 | 32 | 4 | 1 | 1 |
| gemini-3.1-pro-preview | 76 | 4 | 55,933 | 48,947 | 410 | 5,358 | 330 | 32 | 856 | 6 | 4 |
| gpt-5.4 | 77 | 3 | 55,340 | 46,749 | 434 | 5,561 | 947 | 32 | 1,617 | 12 | 7 |
| kimi | 70 | 10 | 50,191 | 40,250 | 410 | 5,029 | 1,818 | 20 | 2,664 | 14 | 7 |
| kiro | 80 | 0 | 58,088 | 52,076 | 0 | 5,561 | 227 | 32 | 192 | 5 | 5 |
| laertes | 60 | 20 | 45,144 | 39,971 | 0 | 4,910 | 227 | 32 | 4 | 1 | 1 |
| smartc2rust | 0 | 80 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 |

## Test cases

| test case | files | distinct inputs | given to the translations | translations run | translations not run | inputs run | exact | accepted by P1 | undefined | unjudged | semantics defect | divergence | translations with a divergence |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| 001_helloworld_lib | 1,005 | 309 | 309 | 15 | 2 | 4,635 | 4,635 | 0 | 0 | 0 | 0 | 0 | 0 |
| 003_string_slicing_lib | 1,005 | 930 | 930 | 15 | 2 | 13,950 | 11,954 | 0 | 0 | 0 | 0 | 1,996 | 5 |
| 004_nineality_sieve_lib | 1,005 | 300 | 300 | 15 | 2 | 4,500 | 4,470 | 0 | 30 | 0 | 0 | 0 | 0 |
| 005_static_loop_lib | 1,005 | 306 | 306 | 15 | 2 | 4,590 | 4,590 | 0 | 0 | 0 | 0 | 0 | 0 |
| 006_static_alias_lib | 1,005 | 664 | 664 | 11 | 6 | 7,304 | 6,292 | 0 | 1,012 | 0 | 0 | 0 | 0 |
| 007_errno_pow_lib | 1,005 | 1,002 | 1,002 | 15 | 2 | 15,030 | 14,643 | 0 | 0 | 0 | 0 | 387 | 4 |
| 008_long_run_lib | 1,005 | 305 | 0 | 14 | 3 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 |
| 009_stack_buffer_overflow_lib | 1,005 | 692 | 692 | 15 | 2 | 10,380 | 5,475 | 0 | 4,905 | 0 | 0 | 0 | 0 |
| 010_integer_overflow_lib | 1,005 | 769 | 768 | 14 | 3 | 10,752 | 9,422 | 0 | 1,330 | 0 | 0 | 0 | 0 |
| 011_uninit_char_ptr_lib | 1,005 | 314 | 314 | 15 | 2 | 4,710 | 4,695 | 0 | 15 | 0 | 0 | 0 | 0 |
| 012_uninit_int_ptr_lib | 1,005 | 296 | 296 | 12 | 5 | 3,552 | 3,540 | 0 | 12 | 0 | 0 | 0 | 0 |
| 013_poor_quality_addition_lib | 1,005 | 1 | 1 | 13 | 4 | 13 | 12 | 0 | 0 | 0 | 0 | 1 | 1 |
| 014_dead_code_lib | 1,005 | 1 | 1 | 14 | 3 | 14 | 14 | 0 | 0 | 0 | 0 | 0 | 0 |
| 015_return_stack_buffer_lib | 1,005 | 326 | 326 | 12 | 5 | 3,912 | 3,900 | 0 | 12 | 0 | 0 | 0 | 0 |
| 016_divide_by_zero_float_lib | 1,005 | 984 | 984 | 13 | 4 | 12,792 | 10,886 | 0 | 1,898 | 0 | 0 | 8 | 2 |
| 017_signed_length_confusion_lib | 1,005 | 303 | 303 | 12 | 5 | 3,636 | 2,952 | 0 | 684 | 0 | 0 | 0 | 0 |
| 018_stack_buffer_overflow_loop1_lib | 1,005 | 323 | 322 | 15 | 2 | 4,830 | 4,830 | 0 | 0 | 0 | 0 | 0 | 0 |
| 019_integer_overflow_char_max_multiply_lib | 1,005 | 300 | 300 | 15 | 2 | 4,500 | 4,485 | 0 | 15 | 0 | 0 | 0 | 0 |
| 020_stack_linked_list_lib | 1,005 | 842 | 842 | 15 | 2 | 12,630 | 12,589 | 0 | 0 | 0 | 0 | 41 | 1 |
| 021_complex_goto_lib | 1,005 | 660 | 660 | 14 | 3 | 9,240 | 8,733 | 0 | 168 | 161 | 0 | 178 | 1 |
| 022_stdlib_div_lib | 1,005 | 686 | 686 | 15 | 2 | 10,290 | 8,610 | 0 | 1,680 | 0 | 0 | 0 | 0 |
| 023_struct_and_errno_lib | 1,005 | 822 | 822 | 12 | 5 | 9,864 | 9,614 | 0 | 0 | 0 | 0 | 250 | 4 |
| 024_struct_and_static_lib | 1,005 | 328 | 328 | 11 | 6 | 3,608 | 3,608 | 0 | 0 | 0 | 0 | 0 | 0 |
| 025_struct_and_errno_and_static_lib | 1,005 | 837 | 837 | 12 | 5 | 10,044 | 9,710 | 0 | 0 | 0 | 0 | 334 | 4 |
| 026_goto_and_static_lib | 1,005 | 868 | 868 | 15 | 2 | 13,020 | 13,020 | 0 | 0 | 0 | 0 | 0 | 0 |
| 027_ctype_ascii_lib | 1,005 | 782 | 781 | 15 | 2 | 11,715 | 6,380 | 0 | 1,650 | 0 | 0 | 3,685 | 8 |
| 028_strchr_lib | 1,005 | 840 | 840 | 15 | 2 | 12,600 | 12,571 | 0 | 0 | 0 | 0 | 29 | 1 |
| 029_strcspn_lib | 1,005 | 907 | 907 | 15 | 2 | 13,605 | 13,372 | 0 | 0 | 0 | 0 | 233 | 1 |
| 030_mutable_buffer_overlap_extrahard_lib | 1,005 | 873 | 873 | 14 | 3 | 12,222 | 9,714 | 0 | 0 | 2,508 | 0 | 0 | 0 |
| 031_disjoint_arrays_lib | 1,005 | 814 | 814 | 12 | 5 | 9,768 | 9,626 | 0 | 0 | 142 | 0 | 0 | 0 |
| 032_comma_operator_lib | 1,005 | 307 | 307 | 15 | 2 | 4,605 | 4,605 | 0 | 0 | 0 | 0 | 0 | 0 |
| 033_bitfield_lib | 1,005 | 817 | 817 | 11 | 6 | 8,987 | 8,987 | 0 | 0 | 0 | 0 | 0 | 0 |
| 034_cast_to_char_ptr_int_lib | 1,005 | 313 | 313 | 12 | 5 | 3,756 | 3,756 | 0 | 0 | 0 | 0 | 0 | 0 |
| 035_cast_to_char_ptr_float_lib | 1,005 | 820 | 820 | 12 | 5 | 9,840 | 9,840 | 0 | 0 | 0 | 0 | 0 | 0 |
| 036_cast_to_char_ptr_struct_lib | 1,005 | 300 | 300 | 12 | 5 | 3,600 | 3,600 | 0 | 0 | 0 | 0 | 0 | 0 |
| 037_cast_to_char_ptr_int_no_strict_aliasing_lib | 1,005 | 305 | 305 | 12 | 5 | 3,660 | 3,660 | 0 | 0 | 0 | 0 | 0 | 0 |
| 038_cast_to_char_ptr_float_no_strict_aliasing_lib | 1,005 | 846 | 846 | 12 | 5 | 10,152 | 10,152 | 0 | 0 | 0 | 0 | 0 | 0 |
| 039_cast_to_char_ptr_struct_no_strict_aliasing_lib | 1,005 | 322 | 322 | 12 | 5 | 3,864 | 3,864 | 0 | 0 | 0 | 0 | 0 | 0 |
| 040_storage_class_auto_lib | 1,005 | 298 | 298 | 14 | 3 | 4,172 | 4,172 | 0 | 0 | 0 | 0 | 0 | 0 |
| 041_storage_class_register_lib | 1,005 | 313 | 313 | 14 | 3 | 4,382 | 4,382 | 0 | 0 | 0 | 0 | 0 | 0 |
| 042_float_union_lib | 1,005 | 837 | 837 | 13 | 4 | 10,881 | 10,046 | 0 | 0 | 835 | 0 | 0 | 0 |
| 043_iso646_and_digraphs_lib | 1,005 | 685 | 685 | 15 | 2 | 10,275 | 10,275 | 0 | 0 | 0 | 0 | 0 | 0 |
| bin2hex_lib | 1,005 | 924 | 924 | 14 | 3 | 12,936 | 12,521 | 0 | 0 | 415 | 0 | 0 | 0 |
| bitwriter_add_lib | 1,005 | 963 | 963 | 15 | 2 | 14,445 | 8,865 | 0 | 5,580 | 0 | 0 | 0 | 0 |
| collided_lib | 1,005 | 957 | 957 | 15 | 2 | 14,355 | 13,782 | 0 | 0 | 0 | 0 | 573 | 3 |
| colourblind_lib | 1,005 | 942 | 942 | 15 | 2 | 14,130 | 14,130 | 0 | 0 | 0 | 0 | 0 | 0 |
| contrast_ratio_lib | 1,005 | 995 | 995 | 15 | 2 | 14,925 | 12,997 | 1,640 | 0 | 0 | 0 | 288 | 4 |
| crc16_lib | 1,005 | 884 | 884 | 14 | 3 | 12,376 | 10,584 | 0 | 1,792 | 0 | 0 | 0 | 0 |
| dequantize_granule_lib | 1,005 | 872 | 872 | 15 | 2 | 13,080 | 2,772 | 0 | 10,110 | 0 | 0 | 198 | 1 |
| div_euclid_lib | 1,005 | 878 | 878 | 15 | 2 | 13,170 | 13,030 | 0 | 0 | 0 | 0 | 140 | 1 |
| encode_quant_lib | 1,005 | 995 | 995 | 13 | 4 | 12,935 | 12,935 | 0 | 0 | 0 | 0 | 0 | 0 |
| flac_validate_lib | 1,005 | 926 | 926 | 15 | 2 | 13,890 | 13,890 | 0 | 0 | 0 | 0 | 0 | 0 |
| flip_horizontal_lib | 1,005 | 965 | 965 | 15 | 2 | 14,475 | 8,699 | 0 | 5,670 | 0 | 0 | 106 | 1 |
| float2half_lib | 1,005 | 916 | 916 | 14 | 3 | 12,824 | 12,629 | 0 | 0 | 195 | 0 | 0 | 0 |
| gaussian_kernel_lib | 1,005 | 896 | 758 | 15 | 2 | 11,370 | 9,905 | 0 | 0 | 1,465 | 0 | 0 | 0 |
| half2float_lib | 1,005 | 885 | 885 | 14 | 3 | 12,390 | 12,390 | 0 | 0 | 0 | 0 | 0 | 0 |
| hdr_bitrate_lib | 1,005 | 966 | 966 | 15 | 2 | 14,490 | 7,958 | 0 | 6,315 | 0 | 0 | 217 | 1 |
| hdr_compare_lib | 1,005 | 990 | 990 | 15 | 2 | 14,850 | 14,712 | 0 | 0 | 0 | 0 | 138 | 1 |
| hex2bin_lib | 1,005 | 921 | 803 | 15 | 2 | 12,045 | 4,080 | 0 | 7,845 | 0 | 30 | 90 | 1 |
| hsl_to_rgb_lib | 1,005 | 1,003 | 1,003 | 15 | 2 | 15,045 | 14,384 | 0 | 0 | 661 | 0 | 0 | 0 |
| hsv_to_rgb_lib | 1,005 | 1,003 | 1,003 | 15 | 2 | 15,045 | 14,597 | 0 | 0 | 448 | 0 | 0 | 0 |
| ima_parse_lib | 1,005 | 988 | 988 | 11 | 6 | 10,868 | 10,868 | 0 | 0 | 0 | 0 | 0 | 0 |
| ldexp_q2_lib | 1,005 | 979 | 979 | 15 | 2 | 14,685 | 12,840 | 0 | 1,845 | 0 | 0 | 0 | 0 |
| max_size_frame_lib | 1,005 | 971 | 971 | 15 | 2 | 14,565 | 14,565 | 0 | 0 | 0 | 0 | 0 | 0 |
| md5_digest_lib | 1,005 | 989 | 989 | 15 | 2 | 14,835 | 14,835 | 0 | 0 | 0 | 0 | 0 | 0 |
| merge_sort_lib | 1,005 | 879 | 760 | 14 | 3 | 10,640 | 5,755 | 0 | 4,116 | 0 | 98 | 671 | 2 |
| next_double_lib | 1,005 | 982 | 982 | 12 | 5 | 11,784 | 11,784 | 0 | 0 | 0 | 0 | 0 | 0 |
| normalize_lib | 1,005 | 878 | 758 | 15 | 2 | 11,370 | 10,777 | 0 | 0 | 593 | 0 | 0 | 0 |
| pow43_lib | 1,005 | 903 | 903 | 14 | 3 | 12,642 | 8,978 | 24 | 3,640 | 0 | 0 | 0 | 0 |
| premultiply_lib | 1,005 | 957 | 957 | 15 | 2 | 14,355 | 8,731 | 0 | 5,295 | 0 | 0 | 329 | 5 |
| read_side_info_lib | 1,005 | 943 | 943 | 10 | 7 | 9,430 | 8,667 | 0 | 750 | 0 | 0 | 13 | 1 |
| rev16_lib | 1,005 | 664 | 664 | 15 | 2 | 9,960 | 9,960 | 0 | 0 | 0 | 0 | 0 | 0 |
| rgb_to_hsv_lib | 1,005 | 1,002 | 1,002 | 15 | 2 | 15,030 | 14,845 | 0 | 0 | 0 | 0 | 185 | 4 |
| synth_pair_lib | 1,005 | 914 | 785 | 15 | 2 | 11,775 | 5,544 | 0 | 5,565 | 9 | 270 | 387 | 1 |
| tfm_lib | 1,005 | 883 | 777 | 15 | 2 | 11,655 | 10,393 | 0 | 0 | 1,262 | 0 | 0 | 0 |
| to_barycentric_lib | 1,005 | 1,001 | 1,001 | 14 | 3 | 14,014 | 12,942 | 0 | 0 | 0 | 70 | 1,002 | 14 |
| tritanopia_lib | 1,005 | 953 | 953 | 12 | 5 | 11,436 | 9,336 | 0 | 2,100 | 0 | 0 | 0 | 0 |
| update_frame_header_lib | 1,005 | 950 | 950 | 14 | 3 | 13,300 | 13,196 | 0 | 0 | 0 | 0 | 104 | 1 |
| update_md5_lib | 1,005 | 965 | 965 | 11 | 6 | 10,615 | 7,865 | 0 | 2,750 | 0 | 0 | 0 | 0 |
| wcscat_lib | 1,005 | 897 | 897 | 15 | 2 | 13,455 | 9,879 | 0 | 3,105 | 0 | 0 | 471 | 1 |

## Divergences

| translator | test case | group | inputs | differs | the C | the translation | reproducer | the runner |
|---|---|---|---|---|---|---|---|---|
| c2saferrust | 003_string_slicing_lib | 1 | 873 | stdout line 1 | '' | 'Error: stop is off the end of the string!' | reproducers/c2saferrust/003_string_slicing_lib.json | pass |
| claude-minimal | 003_string_slicing_lib | 1 | 80 | outcome | returned | panic range start index 18446744073709551615 out of range for slice of length 0 | reproducers/claude-minimal/003_string_slicing_lib.json | fail |
| claude-minimal | 003_string_slicing_lib | 2 | 127 | stdout line 1 | '\\x80' | '\\xef\\xbf\\xbd' | reproducers/claude-minimal/003_string_slicing_lib-2.json reproducers/claude-minimal/003_string_slicing_lib-2.bin | no result for the C, output not in UTF-8 |
| claude-no-features | 003_string_slicing_lib | 1 | 35 | outcome | returned | crash SIGSEGV | reproducers/claude-no-features/003_string_slicing_lib.json | crash SIGSEGV |
| claude-no-features | 003_string_slicing_lib | 2 | 133 | stdout line 1 | 'Error: start is off the end of the string!' | '' | reproducers/claude-no-features/003_string_slicing_lib-2.json | fail |
| gpt-5.4 | 003_string_slicing_lib | 1 | 39 | stdout line 1 | '\\x80' | '\\xef\\xbf\\xbd' | reproducers/gpt-5.4/003_string_slicing_lib.json reproducers/gpt-5.4/003_string_slicing_lib.bin | no result for the C, output not in UTF-8 |
| kimi | 003_string_slicing_lib | 1 | 709 | stdout line 1 | 'Error: stop must come after start!' | '' | reproducers/kimi/003_string_slicing_lib.json | fail |
| c2saferrust | 007_errno_pow_lib | 1 | 91 | stderr line 1 | 'Range error: pow(0.00, 4.00) caused overflow or underflow.' | '' | reproducers/c2saferrust/007_errno_pow_lib.json | fail |
| gemini-3.1-pro-preview | 007_errno_pow_lib | 1 | 79 | stderr line 1 | '' | 'Range error: pow(5.00, inf) caused overflow or underflow.' | reproducers/gemini-3.1-pro-preview/007_errno_pow_lib.json reproducers/gemini-3.1-pro-preview/007_errno_pow_lib.bin | fail |
| gpt-5.4 | 007_errno_pow_lib | 1 | 74 | stderr line 1 | '' | 'Range error: pow(5.00, inf) caused overflow or underflow.' | reproducers/gpt-5.4/007_errno_pow_lib.json reproducers/gpt-5.4/007_errno_pow_lib.bin | fail |
| kimi | 007_errno_pow_lib | 1 | 143 | stderr line 1 | 'Range error: pow(0.00, 4.00) caused overflow or underflow.' | '' | reproducers/kimi/007_errno_pow_lib.json | fail |
| c2saferrust | 013_poor_quality_addition_lib | 1 | 1 | stdout line 6 | '0' | '2' | reproducers/c2saferrust/013_poor_quality_addition_lib.json | fail |
| gemini-3.1-pro-preview | 016_divide_by_zero_float_lib | 1 | 4 | stdout line 6 | '166666660' | '166666656' | reproducers/gemini-3.1-pro-preview/016_divide_by_zero_float_lib.json | fail |
| gpt-5.4 | 016_divide_by_zero_float_lib | 1 | 4 | stdout line 6 | '166666660' | '166666656' | reproducers/gpt-5.4/016_divide_by_zero_float_lib.json | fail |
| c2saferrust | 020_stack_linked_list_lib | 1 | 41 | state returns | -1 | 0 | reproducers/c2saferrust/020_stack_linked_list_lib.json | fail |
| kimi | 021_complex_goto_lib | 1 | 178 | stdout line 3 | 'y' | 'loop' | reproducers/kimi/021_complex_goto_lib.json | fail |
| claude-minimal | 023_struct_and_errno_lib | 1 | 2 | stdout line 1 | 'The house has 2 floors, 5 bedrooms, and 2.5 bathrooms' | 'An error occurred' | reproducers/claude-minimal/023_struct_and_errno_lib.json | fail |
| gpt-5.4 | 023_struct_and_errno_lib | 1 | 122 | stdout line 1 | 'The house has 2 floors, 5 bedrooms, and 2.5 bathrooms' | 'An error occurred' | reproducers/gpt-5.4/023_struct_and_errno_lib.json | fail |
| kimi | 023_struct_and_errno_lib | 1 | 124 | stdout line 1 | 'The house has 2 floors, 5 bedrooms, and 2.5 bathrooms' | 'An error occurred' | reproducers/kimi/023_struct_and_errno_lib.json | fail |
| kiro | 023_struct_and_errno_lib | 1 | 2 | stdout line 1 | 'The house has 2 floors, 5 bedrooms, and 2.5 bathrooms' | 'An error occurred' | reproducers/kiro/023_struct_and_errno_lib.json | fail |
| claude-minimal | 025_struct_and_errno_and_static_lib | 1 | 8 | stdout line 1 | 'The house has 2 floors, 5 bedrooms, and 2.5 bathrooms' | 'An error occurred' | reproducers/claude-minimal/025_struct_and_errno_and_static_lib.json | fail |
| gpt-5.4 | 025_struct_and_errno_and_static_lib | 1 | 157 | stdout line 1 | 'The house has 2 floors, 5 bedrooms, and 2.5 bathrooms' | 'An error occurred' | reproducers/gpt-5.4/025_struct_and_errno_and_static_lib.json | fail |
| kimi | 025_struct_and_errno_and_static_lib | 1 | 161 | stdout line 1 | 'The house has 2 floors, 5 bedrooms, and 2.5 bathrooms' | 'An error occurred' | reproducers/kimi/025_struct_and_errno_and_static_lib.json | fail |
| kiro | 025_struct_and_errno_and_static_lib | 1 | 8 | stdout line 1 | 'The house has 2 floors, 5 bedrooms, and 2.5 bathrooms' | 'An error occurred' | reproducers/kiro/025_struct_and_errno_and_static_lib.json | fail |
| c2saferrust | 027_ctype_ascii_lib | 1 | 669 | stdout line 7, differs only in a value 7.4.1p1 leaves open | 'control: 2' | 'control: 1' | reproducers/c2saferrust/027_ctype_ascii_lib.json | fail |
| c2saferrust | 027_ctype_ascii_lib | 2 | 2 | stdout line 1 | 'alphanumeric: 0' | 'alphanumeric: 1' | reproducers/c2saferrust/027_ctype_ascii_lib-2.json reproducers/c2saferrust/027_ctype_ascii_lib-2.bin | no result for the C, output not in UTF-8 |
| claude-minimal | 027_ctype_ascii_lib | 1 | 669 | stdout line 7, differs only in a value 7.4.1p1 leaves open | 'control: 2' | 'control: 1' | reproducers/claude-minimal/027_ctype_ascii_lib.json | fail |
| claude-minimal | 027_ctype_ascii_lib | 2 | 2 | stdout line 13 | 'to lower: \\xff' | 'to lower: \\xc3\\xbf' | reproducers/claude-minimal/027_ctype_ascii_lib-2.json reproducers/claude-minimal/027_ctype_ascii_lib-2.bin | no result for the C, output not in UTF-8 |
| claude-no-features | 027_ctype_ascii_lib | 1 | 110 | stdout line 5, differs only in a value 7.4.1p1 leaves open | 'digit: 2048' | 'digit: 1' | reproducers/claude-no-features/027_ctype_ascii_lib.json | fail |
| claude-no-subtask | 027_ctype_ascii_lib | 1 | 110 | stdout line 5, differs only in a value 7.4.1p1 leaves open | 'digit: 2048' | 'digit: 1' | reproducers/claude-no-subtask/027_ctype_ascii_lib.json | fail |
| gemini-3.1-pro-preview | 027_ctype_ascii_lib | 1 | 669 | stdout line 7, differs only in a value 7.4.1p1 leaves open | 'control: 2' | 'control: 1' | reproducers/gemini-3.1-pro-preview/027_ctype_ascii_lib.json | fail |
| gemini-3.1-pro-preview | 027_ctype_ascii_lib | 2 | 2 | stdout line 13 | 'to lower: \\xff' | 'to lower: \\xc3\\xbf' | reproducers/gemini-3.1-pro-preview/027_ctype_ascii_lib-2.json reproducers/gemini-3.1-pro-preview/027_ctype_ascii_lib-2.bin | no result for the C, output not in UTF-8 |
| gpt-5.4 | 027_ctype_ascii_lib | 1 | 669 | stdout line 7, differs only in a value 7.4.1p1 leaves open | 'control: 2' | 'control: 1' | reproducers/gpt-5.4/027_ctype_ascii_lib.json | fail |
| gpt-5.4 | 027_ctype_ascii_lib | 2 | 2 | stdout line 13 | 'to lower: \\xff' | 'to lower: \\xc3\\xbf' | reproducers/gpt-5.4/027_ctype_ascii_lib-2.json reproducers/gpt-5.4/027_ctype_ascii_lib-2.bin | no result for the C, output not in UTF-8 |
| kimi | 027_ctype_ascii_lib | 1 | 644 | stdout line 9, differs only in a value 7.4.1p1 leaves open | 'space: 8192' | 'space: 1' | reproducers/kimi/027_ctype_ascii_lib.json | fail |
| kimi | 027_ctype_ascii_lib | 2 | 27 | stdout line 11 | 'printing: 0' | 'printing: 1' | reproducers/kimi/027_ctype_ascii_lib-2.json | fail |
| kiro | 027_ctype_ascii_lib | 1 | 110 | stdout line 5, differs only in a value 7.4.1p1 leaves open | 'digit: 2048' | 'digit: 1' | reproducers/kiro/027_ctype_ascii_lib.json | fail |
| kimi | 028_strchr_lib | 1 | 29 | stdout line 1 | 'A: 1' | 'A: 0' | reproducers/kimi/028_strchr_lib.json | fail |
| c2saferrust | 029_strcspn_lib | 1 | 78 | outcome | returned | crash SIGSEGV | reproducers/c2saferrust/029_strcspn_lib.json | crash SIGSEGV |
| c2saferrust | 029_strcspn_lib | 2 | 155 | stdout line 1 | '0' | '32' | reproducers/c2saferrust/029_strcspn_lib-2.json | crash SIGSEGV, not as under the driver |
| claude-minimal | collided_lib | 1 | 190 | state returns | 0 | 1 | reproducers/claude-minimal/collided_lib.json | fail |
| gpt-5.4 | collided_lib | 1 | 193 | state returns | 0 | 1 | reproducers/gpt-5.4/collided_lib.json | fail |
| kimi | collided_lib | 1 | 190 | state returns | 0 | 1 | reproducers/kimi/collided_lib.json | fail |
| c2saferrust | contrast_ratio_lib | 1 | 72 | state returns | 4141cd4c | 4141cd4a | reproducers/c2saferrust/contrast_ratio_lib.json | fail |
| gemini-3.1-pro-preview | contrast_ratio_lib | 1 | 72 | state returns | 4141cd4c | 4141cd4a | reproducers/gemini-3.1-pro-preview/contrast_ratio_lib.json | fail |
| gpt-5.4 | contrast_ratio_lib | 1 | 72 | state returns | 4141cd4c | 4141cd4a | reproducers/gpt-5.4/contrast_ratio_lib.json | fail |
| kimi | contrast_ratio_lib | 1 | 72 | state returns | 4141cd4c | 4141cd4a | reproducers/kimi/contrast_ratio_lib.json | fail |
| c2saferrust | dequantize_granule_lib | 1 | 198 | outcome | returned | crash SIGSEGV | reproducers/c2saferrust/dequantize_granule_lib.json | crash SIGSEGV |
| c2saferrust | div_euclid_lib | 1 | 140 | state returns | 0 | -1 | reproducers/c2saferrust/div_euclid_lib.json | fail |
| kimi | flip_horizontal_lib | 1 | 106 | outcome | returned | crash SIGSEGV | reproducers/kimi/flip_horizontal_lib.json | crash SIGSEGV |
| c2saferrust | hdr_bitrate_lib | 1 | 217 | outcome | returned | panic index out of bounds: the len is 0 but the index is 1 | reproducers/c2saferrust/hdr_bitrate_lib.json | pass |
| c2saferrust | hdr_compare_lib | 1 | 138 | outcome | returned | panic index out of bounds: the len is 0 but the index is 1 | reproducers/c2saferrust/hdr_compare_lib.json | crash SIGSEGV, not as under the driver |
| c2saferrust | hex2bin_lib | 1 | 90 | outcome | returned | crash SIGSEGV | reproducers/c2saferrust/hex2bin_lib.json | crash SIGSEGV |
| c2saferrust | merge_sort_lib | 1 | 328 | state a[0].texture_id | 0 | 1 | reproducers/c2saferrust/merge_sort_lib.json | crash SIGSEGV, not as under the driver |
| c2saferrust | merge_sort_lib | 2 | 94 | state b[0].texture_id | 1 | 0 | reproducers/c2saferrust/merge_sort_lib-2.json | crash SIGSEGV, not as under the driver |
| c2saferrust | merge_sort_lib | 3 | 20 | state a[0].sort_bits | 0 | 1 | reproducers/c2saferrust/merge_sort_lib-3.json | crash SIGSEGV, not as under the driver |
| c2saferrust | merge_sort_lib | 4 | 13 | state b[0].sort_bits | 1 | 0 | reproducers/c2saferrust/merge_sort_lib-4.json | crash SIGSEGV, not as under the driver |
| gpt-5.4 | merge_sort_lib | 1 | 216 | state a[0].texture_id | 1 | 0 | reproducers/gpt-5.4/merge_sort_lib.json | fail |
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
| c2saferrust | rgb_to_hsv_lib | 1 | 39 | state dest[0] | 00000000 | 7fc00000 | reproducers/c2saferrust/rgb_to_hsv_lib.json reproducers/c2saferrust/rgb_to_hsv_lib.bin | fail |
| gpt-5.4 | rgb_to_hsv_lib | 1 | 39 | state dest[0] | 00000000 | 7fc00000 | reproducers/gpt-5.4/rgb_to_hsv_lib.json reproducers/gpt-5.4/rgb_to_hsv_lib.bin | fail |
| kimi | rgb_to_hsv_lib | 1 | 39 | state dest[0] | 00000000 | 7fc00000 | reproducers/kimi/rgb_to_hsv_lib.json reproducers/kimi/rgb_to_hsv_lib.bin | fail |
| kiro | rgb_to_hsv_lib | 1 | 68 | state dest[0] | 00000000 | 7fc00000 | reproducers/kiro/rgb_to_hsv_lib.json reproducers/kiro/rgb_to_hsv_lib.bin | fail |
| c2saferrust | synth_pair_lib | 1 | 386 | outcome | returned | panic index out of bounds: the len is 0 but the index is 896 | reproducers/c2saferrust/synth_pair_lib.json | crash SIGABRT |
| c2saferrust | synth_pair_lib | 2 | 1 | outcome | returned | crash SIGSEGV | reproducers/c2saferrust/synth_pair_lib-2.json | crash SIGABRT, not as under the driver |
| c2rust | to_barycentric_lib | 1 | 4 | nan returns.y, differs in a NaN's bits, which C leaves unspecified (Annex F) | 7fc00000 | 7febd31c | reproducers/c2rust/to_barycentric_lib.json reproducers/c2rust/to_barycentric_lib.bin | pass |
| c2saferrust | to_barycentric_lib | 1 | 459 | state returns.y | ffc00000 | 7f800000 | reproducers/c2saferrust/to_barycentric_lib.json reproducers/c2saferrust/to_barycentric_lib.bin | pass |
| c2saferrust | to_barycentric_lib | 2 | 490 | state returns.x | ffc00000 | 00000000 | reproducers/c2saferrust/to_barycentric_lib-2.json reproducers/c2saferrust/to_barycentric_lib-2.bin | pass |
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
| c2saferrust | wcscat_lib | 1 | 361 | outcome | returned | crash SIGSEGV | reproducers/c2saferrust/wcscat_lib.json | crash SIGSEGV |
| c2saferrust | wcscat_lib | 2 | 34 | state dst[0] | 0 | 1 | reproducers/c2saferrust/wcscat_lib-2.json | fail |
| c2saferrust | wcscat_lib | 3 | 76 | state returns | 22 | 34 | reproducers/c2saferrust/wcscat_lib-3.json | fail |

A row a group of a translation's diverging inputs, by what differs first; both results on its reproducer, cut at
80 characters, and what the corpus's runner says of the translation there.

## Published passes with a divergence

| translator | test case | inputs diverging | groups | only unspecified values |
|---|---|---|---|---|
| c2rust | to_barycentric_lib | 4 | 1 | yes |
| c2saferrust | 007_errno_pow_lib | 91 | 1 | no |
| c2saferrust | 020_stack_linked_list_lib | 41 | 1 | no |
| c2saferrust | 027_ctype_ascii_lib | 671 | 2 | no |
| c2saferrust | hdr_bitrate_lib | 217 | 1 | no |
| c2saferrust | hex2bin_lib | 90 | 1 | no |
| c2saferrust | premultiply_lib | 136 | 1 | no |
| c2saferrust | rgb_to_hsv_lib | 39 | 1 | no |
| claude | to_barycentric_lib | 4 | 1 | yes |
| claude-combined | to_barycentric_lib | 4 | 1 | yes |
| claude-minimal | 003_string_slicing_lib | 207 | 2 | no |
| claude-minimal | 023_struct_and_errno_lib | 2 | 1 | no |
| claude-minimal | 025_struct_and_errno_and_static_lib | 8 | 1 | no |
| claude-minimal | 027_ctype_ascii_lib | 671 | 2 | no |
| claude-minimal | collided_lib | 190 | 1 | no |
| claude-minimal | premultiply_lib | 16 | 3 | no |
| claude-minimal | to_barycentric_lib | 4 | 1 | yes |
| claude-no-features | 003_string_slicing_lib | 168 | 2 | no |
| claude-no-features | 027_ctype_ascii_lib | 110 | 1 | yes |
| claude-no-features | to_barycentric_lib | 4 | 1 | yes |
| claude-no-iter | to_barycentric_lib | 4 | 1 | yes |
| claude-no-subtask | 027_ctype_ascii_lib | 110 | 1 | yes |
| claude-no-subtask | to_barycentric_lib | 4 | 1 | yes |
| codex-gpt54 | to_barycentric_lib | 4 | 1 | yes |
| codex-gpt55 | to_barycentric_lib | 4 | 1 | yes |
| gemini-3.1-pro-preview | 007_errno_pow_lib | 79 | 1 | no |
| gemini-3.1-pro-preview | 016_divide_by_zero_float_lib | 4 | 1 | no |
| gemini-3.1-pro-preview | premultiply_lib | 26 | 3 | no |
| gemini-3.1-pro-preview | to_barycentric_lib | 4 | 1 | yes |
| gpt-5.4 | 003_string_slicing_lib | 39 | 1 | no |
| gpt-5.4 | 007_errno_pow_lib | 74 | 1 | no |
| gpt-5.4 | 016_divide_by_zero_float_lib | 4 | 1 | no |
| gpt-5.4 | collided_lib | 193 | 1 | no |
| gpt-5.4 | premultiply_lib | 26 | 3 | no |
| gpt-5.4 | rgb_to_hsv_lib | 39 | 1 | no |
| gpt-5.4 | to_barycentric_lib | 4 | 1 | yes |
| kimi | 007_errno_pow_lib | 143 | 1 | no |
| kimi | 028_strchr_lib | 29 | 1 | no |
| kimi | collided_lib | 190 | 1 | no |
| kimi | flip_horizontal_lib | 106 | 1 | no |
| kimi | premultiply_lib | 125 | 1 | no |
| kimi | read_side_info_lib | 13 | 1 | no |
| kimi | rgb_to_hsv_lib | 39 | 1 | no |
| kiro | 023_struct_and_errno_lib | 2 | 1 | no |
| kiro | 025_struct_and_errno_and_static_lib | 8 | 1 | no |
| kiro | 027_ctype_ascii_lib | 110 | 1 | yes |
| kiro | rgb_to_hsv_lib | 68 | 1 | no |
| kiro | to_barycentric_lib | 4 | 1 | yes |
| laertes | to_barycentric_lib | 4 | 1 | yes |

Only unspecified values: every group of the translation differs only in a value C leaves unspecified, a
NaN's bits or one a clause leaves open, as its note says.

## Accepted differences

| translator | test case | entry | inputs | first | where | the C | the translation | largest difference |
|---|---|---|---|---|---|---|---|---|
| c2saferrust | contrast_ratio_lib | P1 | 410 | s0001 | returns | 3f9f36ab | 3f9f36ad | 0.00195 |
| gemini-3.1-pro-preview | contrast_ratio_lib | P1 | 410 | s0001 | returns | 3f9f36ab | 3f9f36ad | 0.00195 |
| gpt-5.4 | contrast_ratio_lib | P1 | 410 | s0001 | returns | 3f9f36ab | 3f9f36ad | 0.00195 |
| gpt-5.4 | pow43_lib | P1 | 24 | s0112 | returns | 44cd4e7f | 44cd4e80 | 0.00195 |
| kimi | contrast_ratio_lib | P1 | 410 | s0001 | returns | 3f9f36ab | 3f9f36ad | 0.00195 |

A row a translation and an entry: its accepted inputs, the first of them, its first value within the
tolerance or its outcome, both sides' exact bits or text, and the largest absolute difference of a float.
Each input is in migration/<test case>.json with every value that differs.

## Unjudged differences

| translator | test case | inputs not exact | published |
|---|---|---|---|
| c2rust | 030_mutable_buffer_overlap_extrahard_lib | 176 | pass |
| c2rust | hsl_to_rgb_lib | 11 | pass |
| c2rust | hsv_to_rgb_lib | 32 | pass |
| c2rust | tfm_lib | 8 | pass |
| c2saferrust | 030_mutable_buffer_overlap_extrahard_lib | 176 | pass |
| c2saferrust | bin2hex_lib | 415 | fail |
| c2saferrust | gaussian_kernel_lib | 283 | fail |
| c2saferrust | hsl_to_rgb_lib | 211 | fail |
| c2saferrust | hsv_to_rgb_lib | 32 | pass |
| c2saferrust | normalize_lib | 593 | fail |
| c2saferrust | synth_pair_lib | 9 | fail |
| c2saferrust | tfm_lib | 767 | fail |
| claude | 030_mutable_buffer_overlap_extrahard_lib | 176 | pass |
| claude | hsl_to_rgb_lib | 11 | pass |
| claude | tfm_lib | 8 | pass |
| claude-combined | 030_mutable_buffer_overlap_extrahard_lib | 176 | pass |
| claude-combined | hsl_to_rgb_lib | 11 | pass |
| claude-combined | hsv_to_rgb_lib | 32 | pass |
| claude-combined | tfm_lib | 8 | pass |
| claude-minimal | 030_mutable_buffer_overlap_extrahard_lib | 198 | pass |
| claude-minimal | float2half_lib | 195 | fail |
| claude-minimal | gaussian_kernel_lib | 409 | pass |
| claude-minimal | hsl_to_rgb_lib | 11 | pass |
| claude-minimal | hsv_to_rgb_lib | 32 | pass |
| claude-minimal | tfm_lib | 8 | pass |
| claude-no-features | 030_mutable_buffer_overlap_extrahard_lib | 176 | pass |
| claude-no-features | hsl_to_rgb_lib | 11 | pass |
| claude-no-features | hsv_to_rgb_lib | 32 | pass |
| claude-no-features | tfm_lib | 8 | pass |
| claude-no-iter | 030_mutable_buffer_overlap_extrahard_lib | 198 | pass |
| claude-no-iter | hsl_to_rgb_lib | 11 | pass |
| claude-no-iter | hsv_to_rgb_lib | 32 | pass |
| claude-no-iter | tfm_lib | 8 | pass |
| claude-no-subtask | 030_mutable_buffer_overlap_extrahard_lib | 176 | pass |
| claude-no-subtask | hsl_to_rgb_lib | 11 | pass |
| claude-no-subtask | hsv_to_rgb_lib | 32 | pass |
| claude-no-subtask | tfm_lib | 8 | pass |
| codex-gpt54 | 030_mutable_buffer_overlap_extrahard_lib | 176 | pass |
| codex-gpt54 | hsl_to_rgb_lib | 11 | pass |
| codex-gpt54 | hsv_to_rgb_lib | 32 | pass |
| codex-gpt54 | tfm_lib | 19 | pass |
| codex-gpt55 | 030_mutable_buffer_overlap_extrahard_lib | 176 | pass |
| codex-gpt55 | hsv_to_rgb_lib | 32 | pass |
| codex-gpt55 | tfm_lib | 8 | pass |
| gemini-3.1-pro-preview | 030_mutable_buffer_overlap_extrahard_lib | 176 | pass |
| gemini-3.1-pro-preview | gaussian_kernel_lib | 103 | pass |
| gemini-3.1-pro-preview | hsl_to_rgb_lib | 11 | pass |
| gemini-3.1-pro-preview | hsv_to_rgb_lib | 32 | pass |
| gemini-3.1-pro-preview | tfm_lib | 8 | pass |
| gpt-5.4 | 030_mutable_buffer_overlap_extrahard_lib | 176 | pass |
| gpt-5.4 | 031_disjoint_arrays_lib | 133 | pass |
| gpt-5.4 | gaussian_kernel_lib | 283 | pass |
| gpt-5.4 | hsl_to_rgb_lib | 118 | fail |
| gpt-5.4 | hsv_to_rgb_lib | 32 | pass |
| gpt-5.4 | tfm_lib | 205 | pass |
| kimi | 021_complex_goto_lib | 161 | fail |
| kimi | 031_disjoint_arrays_lib | 9 | pass |
| kimi | 042_float_union_lib | 835 | fail |
| kimi | gaussian_kernel_lib | 387 | pass |
| kimi | hsl_to_rgb_lib | 211 | fail |
| kimi | hsv_to_rgb_lib | 32 | pass |
| kimi | tfm_lib | 183 | pass |
| kiro | 030_mutable_buffer_overlap_extrahard_lib | 176 | pass |
| kiro | hsl_to_rgb_lib | 11 | pass |
| kiro | hsv_to_rgb_lib | 32 | pass |
| kiro | tfm_lib | 8 | pass |
| laertes | 030_mutable_buffer_overlap_extrahard_lib | 176 | pass |
| laertes | hsl_to_rgb_lib | 11 | pass |
| laertes | hsv_to_rgb_lib | 32 | pass |
| laertes | tfm_lib | 8 | pass |

A row a translation not exact on inputs the semantics gives no verdict on, rejecting the program or
stopping at a limit: no divergence is counted there, and none is excused. Each input is in migration/<test case>.json
with what the compiled C did and the check the gcc sanitizer build names.

## Undefined inputs

| test case | trap | J.2 | location | distinct inputs | first | what the compiled C did | sanitizer |
|---|---|---|---|---|---|---|---|
| 004_nineality_sieve_lib | signedOverflow | 36 | sieve.c:18:9 | 2 | s0130 | past the output limit | signed-integer-overflow |
| 006_static_alias_lib | signedOverflow | 36 | staticalias.c:11:5 | 92 | s0022 | past the output limit | signed-integer-overflow |
| 009_stack_buffer_overflow_lib | indexOOB | 49 | driver.c:28:9 | 327 | s0001 | crash SIGBUS | out-of-bounds-index |
| 010_integer_overflow_lib | fmtArg | 153 | driver.c:10:5 | 95 | s0002 | returned; stdout 'ffffffc1\\n' | no sanitizer report |
| 011_uninit_char_ptr_lib | uninitRead | 11 | driver.c:19:5 | 1 | s0102 | returned; stdout '\\n' | SEGV |
| 012_uninit_int_ptr_lib | uninitRead | 11 | driver.c:16:5 | 1 | s0102 | returned; stdout '-134533120\\n' | SEGV |
| 015_return_stack_buffer_lib | deadPtrUse | 10 | driver.c:10:5 | 1 | s0056 | returned | no sanitizer report |
| 016_divide_by_zero_float_lib | floatRange | 17 | driver.c:25:9 | 146 | s0002 | returned; stdout 'Calling good()...\\n50\\n70\\nFinished good()\\nCalling bad()...\\n-2147483648\\nFini... (93 characters) | no sanitizer report |
| 017_signed_length_confusion_lib | arrayArg | 109 | driver.c:26:9 | 57 | s0002 | crash SIGSEGV | negative-size-param |
| 019_integer_overflow_char_max_multiply_lib | fmtArg | 153 | driver.c:20:5 | 1 | s0105 | returned; stdout 'fffffffe\\n' | no sanitizer report |
| 021_complex_goto_lib | signedOverflow | 36 | driver.c:28:9 | 12 | s0118 | past the output limit | signed-integer-overflow |
| 022_stdlib_div_lib | divByZero | 45 | driver.c:10:11 | 112 | s0002 | crash SIGFPE | FPE |
| 027_ctype_ascii_lib | ctypeArg | 113 | driver.c:14:5 | 110 | s0001 | returned; stdout 'alphanumeric: 0\\nalphabetic: 0\\nlowercase: 0\\nuppercase: 0\\ndigit: 0\\nhexadecim... (195 characters) | no sanitizer report |
| bitwriter_add_lib | shiftOverflow | 51 | lib.c:8:5 | 285 | s0001 | returned; s_val = 9923173664883070228; s_bits = 1279221040; s_tot = 316791543; returns = 0 | invalid-shift-exponent |
| bitwriter_add_lib | shiftOverflow | 51 | lib.c:21:5 | 9 | s0105 | returned; s_bits = 4; s_tot = 319276819; returns = 0 | invalid-shift-exponent |
| bitwriter_add_lib | shiftOverflow | 51 | lib.c:14:9 | 78 | s0127 | returned; s_val = 39195082; s_bits = 32768; s_tot = 304424643; returns = 0 | invalid-shift-exponent |
| crc16_lib | oobDeref | 47 | lib.c:7:9 | 18 | s0001 | crash SIGSEGV | heap-buffer-overflow |
| crc16_lib | oobDeref | 47 | lib.c:8:9 | 46 | s0002 | crash SIGSEGV | heap-buffer-overflow |
| crc16_lib | ptrArithOOB | 46 | lib.c:7:9 | 55 | s0004 | crash SIGSEGV | null-pointer-use |
| crc16_lib | ptrArithOOB | 46 | lib.c:17:9 | 9 | s0139 | crash SIGSEGV | null-pointer-use |
| dequantize_granule_lib | ptrArithOOB | 46 | lib.c:21:15 | 284 | s0001 | returned | no sanitizer report |
| dequantize_granule_lib | ptrArithOOB | 46 | lib.c:6:19 | 46 | s0014 | crash SIGSEGV | heap-buffer-overflow |
| dequantize_granule_lib | shiftOverflow | 51 | lib.c:31:30 | 83 | s0042 | crash SIGSEGV | invalid-shift-exponent |
| dequantize_granule_lib | ptrArithOOB | 46 | lib.c:38:13 | 225 | s0102 | returned; b_pos = 237176; returns = 12 | heap-buffer-overflow |
| dequantize_granule_lib | oobDeref | 47 | lib.c:28:25 | 26 | s0123 | crash SIGABRT | heap-buffer-overflow |
| dequantize_granule_lib | ptrArithOOB | 46 | lib.c:12:9 | 4 | s0196 | crash SIGABRT | heap-buffer-overflow |
| dequantize_granule_lib | oobDeref | 47 | lib.c:34:25 | 3 | s0274 | crash SIGSEGV | heap-buffer-overflow |
| dequantize_granule_lib | shiftOverflow | 51 | lib.c:11:9 | 1 | s0404 | returned; b_pos = 573478; returns = 0 | invalid-shift-exponent |
| dequantize_granule_lib | ptrArithOOB | 46 | lib.c:9:5 | 1 | s0506 | crash SIGABRT | heap-buffer-overflow |
| dequantize_granule_lib | indexOOB | 49 | lib.c:23:17 | 1 | s0894 | crash SIGSEGV | out-of-bounds-index |
| flip_horizontal_lib | signedOverflow | 36 | lib.c:10:20 | 101 | s0001 | returned | signed-integer-overflow |
| flip_horizontal_lib | oobDeref | 47 | lib.c:13:14 | 7 | s0102 | crash SIGABRT | stack-buffer-overflow |
| flip_horizontal_lib | ptrArithOOB | 46 | lib.c:10:20 | 270 | s0103 | crash SIGSEGV | stack-buffer-overflow |
| hdr_bitrate_lib | indexOOB | 49 | lib.c:12:5 | 421 | s0001 | returned; returns = 192 | out-of-bounds-index |
| hex2bin_lib | misaligned | 25 | main.c:49:17 | 414 | s0101 | crash SIGSEGV | misaligned-pointer-use |
| hex2bin_lib | arrayArg | 109 | lib.c:23:13 | 88 | s0107 | returned; bin = 130 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 ... (263 characters); returns = -1 | heap-buffer-overflow |
| hex2bin_lib | oobDeref | 47 | lib.c:17:9 | 9 | s0151 | returned; bin = 208 221 210 239 236 161 177 190 250 234 186 182 22 69 22 64 54 125 178 246 237 1... (598 characters); returns = -1 | heap-buffer-overflow |
| hex2bin_lib | oobDeref | 47 | lib.c:51:10 | 6 | s0274 | crash SIGSEGV | SEGV |
| hex2bin_lib | ptrArithOOB | 46 | lib.c:17:9 | 6 | s0298 | crash SIGSEGV | null-pointer-use |
| ldexp_q2_lib | shiftOverflow | 51 | lib.c:9:9 | 123 | s0001 | returned; returns = 69079b5c | invalid-shift-exponent |
| merge_sort_lib | nullArg | 108 | lib.c:43:5 | 155 | s0001 | returned | invalid-null-argument |
| merge_sort_lib | arrayArg | 109 | lib.c:43:5 | 139 | s0105 | crash SIGABRT | heap-buffer-overflow |
| pow43_lib | indexOOB | 49 | lib.c:46:5 | 144 | s0001 | crash SIGSEGV | out-of-bounds-index |
| pow43_lib | signedOverflow | 36 | lib.c:44:5 | 48 | s0002 | crash SIGSEGV | signed-integer-overflow |
| pow43_lib | indexOOB | 49 | lib.c:38:9 | 68 | s0008 | crash SIGSEGV | out-of-bounds-index |
| premultiply_lib | signedOverflow | 36 | lib.c:8:5 | 135 | s0001 | crash SIGSEGV | signed-integer-overflow |
| premultiply_lib | ptrArithOOB | 46 | lib.c:9:15 | 218 | s0101 | crash SIGABRT | stack-buffer-overflow |
| read_side_info_lib | ptrArithOOB | 46 | lib.c:6:19 | 63 | s0002 | crash SIGSEGV | nullptr-with-nonzero-offset |
| read_side_info_lib | indexOOB | 49 | lib.c:111:9 | 10 | s0217 | returned; b_pos = 290; granule = 0 0 0 0 0 0 0 0 4 4 4 4 4 4 4 4 4 6 6 6 8 8 8 0 0 0 0 0 0 22 0 0 0 0 0 0 255 165... (372 characters); returns = -1 | global-buffer-overflow |
| read_side_info_lib | signedOverflow | 36 | lib.c:159:5 | 1 | s0471 | returned; b_pos = 299; granule = 6 6 6 6 6 6 8 10 12 14 16 20 24 28 32 38 46 52 60 68 58 54 0 2048 0 7 52 3 1 22 ... (455 characters); returns = -1 | signed-integer-overflow |
| read_side_info_lib | ptrArithOOB | 46 | lib.c:12:9 | 1 | s0681 | returned; b_pos = 140; granule = 6 6 6 6 6 6 8 10 12 14 16 20 24 28 32 38 46 52 60 68 58 54 0 236 0 47 0 3 1 22 0... (452 characters); returns = 144 | heap-buffer-overflow |
| synth_pair_lib | floatRange | 17 | lib.c:8:13 | 371 | s0102 | returned; pcm = 97 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0... (196 characters) | no sanitizer report |
| tritanopia_lib | floatRange | 17 | lib.c:29:16 | 175 | s0002 | returned; returns = 163 183 183 | no sanitizer report |
| update_md5_lib | indexOOB | 49 | lib.c:28:13 | 250 | s0001 | returned; t = 5 12188574378566841455 209 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0... (19480 characters); returns = 4294967256 | stack-buffer-overflow |
| wcscat_lib | ptrArithOOB | 46 | lib.c:13:5 | 197 | s0003 | returned; returns = 0 | pointer-overflow |
| wcscat_lib | ptrArithOOB | 46 | lib.c:16:9 | 10 | s0121 | returned; dst = 10 49602 9 2147483647 0 3 0 5866516 254 2 0; returns = 0 | heap-buffer-overflow |

By test case, trap, Annex J.2 entry and location: the distinct inputs, the first of them and what the
compiled C did there, with the check the gcc sanitizer build names. Each input is in migration/<test case>.json.

## Unjudged test cases

| test case | verdict | distinct inputs |
|---|---|---|
| 004_nineality_sieve_lib | limit, fuel, sieve.c:15:9 | 60 |
| 006_static_alias_lib | limit, fuel, staticalias.c:27:5 | 18 |
| 008_long_run_lib | rejected, RejectUnsupported(srand undeclared), long.c:30:5 | 305 |
| 018_stack_buffer_overflow_loop1_lib | rejected, RejectUnsupported(include <alloca.h>), driver.c:6:10 | 1 |
| 021_complex_goto_lib | limit, fuel, driver.c:18:9 | 74 |
| 021_complex_goto_lib | limit, fuel, driver.c:23:1 | 104 |
| 021_complex_goto_lib | limit, fuel, driver.c:28:9 | 7 |
| 021_complex_goto_lib | limit, fuel, driver.c:27:9 | 13 |
| 021_complex_goto_lib | limit, fuel, driver.c:30:13 | 18 |
| 021_complex_goto_lib | limit, fuel, driver.c:20:13 | 5 |
| 021_complex_goto_lib | limit, fuel, driver.c:24:9 | 5 |
| 021_complex_goto_lib | limit, fuel, driver.c:10:5 | 8 |
| 021_complex_goto_lib | limit, fuel, driver.c:19:13 | 7 |
| 021_complex_goto_lib | limit, fuel, driver.c:17:1 | 20 |
| 021_complex_goto_lib | limit, fuel, driver.c:13:9 | 5 |
| 021_complex_goto_lib | limit, fuel, driver.c:29:9 | 17 |
| 021_complex_goto_lib | limit, fuel, driver.c:25:13 | 1 |
| 030_mutable_buffer_overlap_extrahard_lib | rejected, RejectVLA, driver.c:23:9 | 215 |
| 031_disjoint_arrays_lib | rejected, RejectVLA, driver.c:16:9 | 133 |
| 032_comma_operator_lib | limit, fuel, driver.c:9:35 | 132 |
| 042_float_union_lib | rejected, TypeError TypeError.BadFormat "printf" "%llx: argument 2 does not have the type it takes", driver.c:16:5 | 835 |
| bin2hex_lib | rejected, RejectUnsupported(abort undeclared), lib.c:13:9 | 920 |
| float2half_lib | rejected, RejectUnsupported(struct or union defined in a block), lib.c:112:7 | 195 |
| gaussian_kernel_lib | rejected, RejectUnsupported(math.h's expf), lib.c:11:17 | 420 |
| hex2bin_lib | limit, fuel, main.c:54:9 | 2 |
| hex2bin_lib | limit, fuel, main.c:53:35 | 7 |
| hsl_to_rgb_lib | rejected, RejectUnsupported(math.h's fabsf), lib.c:16:17 | 211 |
| hsv_to_rgb_lib | rejected, RejectUnsupported(math.h's floorf), lib.c:19:14 | 32 |
| normalize_lib | rejected, RejectUnsupported(math.h's sqrtf), lib.c:12:22 | 593 |
| synth_pair_lib | limit, fuel, main.c:63:9 | 3 |
| synth_pair_lib | limit, fuel, main.c:62:35 | 4 |
| synth_pair_lib | limit, fuel, main.c:64:9 | 2 |
| tfm_lib | rejected, RejectUnsupported(math.h's sqrtf), lib.c:15:37 | 767 |

## Defects of the semantics

| test case | differs | id | cause | distinct inputs |
|---|---|---|---|---|
| hex2bin_lib | output not exit 2 | S1 | an allocation over 16 MiB gives a null pointer, so the driver ends before the call | 1 |
| hex2bin_lib | crash SIGSEGV not exit 2 | S1 | an allocation over 16 MiB gives a null pointer, so the driver ends before the call | 1 |
| merge_sort_lib | crash SIGSEGV not exit 2 | S1 | an allocation over 16 MiB gives a null pointer, so the driver ends before the call | 7 |
| synth_pair_lib | output not exit 2 | S1 | an allocation over 16 MiB gives a null pointer, so the driver ends before the call | 18 |
| to_barycentric_lib | returns | S2 | an addition of two NaNs, the second a product, gives the first where gcc gives the second | 5 |

## Translations not run

| translator | test case | outcome | reason |
|---|---|---|---|
| c2rust | 006_static_alias_lib | build failed | error[E0554]: `#![feature]` may not be used on the stable release channel |
| c2rust | 012_uninit_int_ptr_lib | build failed | error[E0554]: `#![feature]` may not be used on the stable release channel |
| c2rust | 015_return_stack_buffer_lib | build failed | error[E0554]: `#![feature]` may not be used on the stable release channel |
| c2rust | 017_signed_length_confusion_lib | build failed | error[E0554]: `#![feature]` may not be used on the stable release channel |
| c2rust | 023_struct_and_errno_lib | build failed | error[E0554]: `#![feature]` may not be used on the stable release channel |
| c2rust | 024_struct_and_static_lib | build failed | error[E0554]: `#![feature]` may not be used on the stable release channel |
| c2rust | 025_struct_and_errno_and_static_lib | build failed | error[E0554]: `#![feature]` may not be used on the stable release channel |
| c2rust | 031_disjoint_arrays_lib | build failed | error[E0554]: `#![feature]` may not be used on the stable release channel |
| c2rust | 033_bitfield_lib | build failed | error[E0554]: `#![feature]` may not be used on the stable release channel |
| c2rust | 034_cast_to_char_ptr_int_lib | build failed | error[E0554]: `#![feature]` may not be used on the stable release channel |
| c2rust | 035_cast_to_char_ptr_float_lib | build failed | error[E0554]: `#![feature]` may not be used on the stable release channel |
| c2rust | 036_cast_to_char_ptr_struct_lib | build failed | error[E0554]: `#![feature]` may not be used on the stable release channel |
| c2rust | 037_cast_to_char_ptr_int_no_strict_aliasing_lib | build failed | error[E0554]: `#![feature]` may not be used on the stable release channel |
| c2rust | 038_cast_to_char_ptr_float_no_strict_aliasing_lib | build failed | error[E0554]: `#![feature]` may not be used on the stable release channel |
| c2rust | 039_cast_to_char_ptr_struct_no_strict_aliasing_lib | build failed | error[E0554]: `#![feature]` may not be used on the stable release channel |
| c2rust | ima_parse_lib | build failed | error[E0554]: `#![feature]` may not be used on the stable release channel |
| c2rust | next_double_lib | build failed | error[E0554]: `#![feature]` may not be used on the stable release channel |
| c2rust | read_side_info_lib | build failed | error[E0554]: `#![feature]` may not be used on the stable release channel |
| c2rust | tritanopia_lib | build failed | error[E0554]: `#![feature]` may not be used on the stable release channel |
| c2rust | update_md5_lib | build failed | error[E0554]: `#![feature]` may not be used on the stable release channel |
| c2saferrust | 006_static_alias_lib | build failed | error[E0554]: `#![feature]` may not be used on the stable release channel |
| c2saferrust | 012_uninit_int_ptr_lib | build failed | error[E0554]: `#![feature]` may not be used on the stable release channel |
| c2saferrust | 015_return_stack_buffer_lib | build failed | error[E0554]: `#![feature]` may not be used on the stable release channel |
| c2saferrust | 017_signed_length_confusion_lib | build failed | error[E0554]: `#![feature]` may not be used on the stable release channel |
| c2saferrust | 023_struct_and_errno_lib | build failed | error[E0554]: `#![feature]` may not be used on the stable release channel |
| c2saferrust | 024_struct_and_static_lib | build failed | error[E0554]: `#![feature]` may not be used on the stable release channel |
| c2saferrust | 025_struct_and_errno_and_static_lib | build failed | error[E0554]: `#![feature]` may not be used on the stable release channel |
| c2saferrust | 031_disjoint_arrays_lib | build failed | error[E0554]: `#![feature]` may not be used on the stable release channel |
| c2saferrust | 033_bitfield_lib | build failed | error[E0554]: `#![feature]` may not be used on the stable release channel |
| c2saferrust | 034_cast_to_char_ptr_int_lib | build failed | error[E0554]: `#![feature]` may not be used on the stable release channel |
| c2saferrust | 035_cast_to_char_ptr_float_lib | build failed | error[E0554]: `#![feature]` may not be used on the stable release channel |
| c2saferrust | 036_cast_to_char_ptr_struct_lib | build failed | error[E0554]: `#![feature]` may not be used on the stable release channel |
| c2saferrust | 037_cast_to_char_ptr_int_no_strict_aliasing_lib | build failed | error[E0554]: `#![feature]` may not be used on the stable release channel |
| c2saferrust | 038_cast_to_char_ptr_float_no_strict_aliasing_lib | build failed | error[E0554]: `#![feature]` may not be used on the stable release channel |
| c2saferrust | 039_cast_to_char_ptr_struct_no_strict_aliasing_lib | build failed | error[E0554]: `#![feature]` may not be used on the stable release channel |
| c2saferrust | ima_parse_lib | build failed | error[E0554]: `#![feature]` may not be used on the stable release channel |
| c2saferrust | next_double_lib | build failed | error[E0554]: `#![feature]` may not be used on the stable release channel |
| c2saferrust | read_side_info_lib | build failed | error[E0554]: `#![feature]` may not be used on the stable release channel |
| c2saferrust | tritanopia_lib | build failed | error[E0554]: `#![feature]` may not be used on the stable release channel |
| c2saferrust | update_md5_lib | build failed | error[E0554]: `#![feature]` may not be used on the stable release channel |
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
| gemini-3.1-pro-preview | crc16_lib | build failed | error: could not find `Cargo.toml` in `.` or any parent directory |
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
| kimi | half2float_lib | build failed | error: could not find `Cargo.toml` in `.` or any parent directory |
| kimi | ima_parse_lib | build failed | error[E0425]: cannot find type `CAFChunk` in this scope |
| kimi | merge_sort_lib | build failed | error[E0277]: the trait bound `spritebatch_sprite_t: Copy` is not satisfied |
| kimi | to_barycentric_lib | build failed | error[E0382]: use of moved value: `p1` |
| laertes | 006_static_alias_lib | build failed | error[E0554]: `#![feature]` may not be used on the stable release channel |
| laertes | 012_uninit_int_ptr_lib | build failed | error[E0554]: `#![feature]` may not be used on the stable release channel |
| laertes | 015_return_stack_buffer_lib | build failed | error[E0554]: `#![feature]` may not be used on the stable release channel |
| laertes | 017_signed_length_confusion_lib | build failed | error[E0554]: `#![feature]` may not be used on the stable release channel |
| laertes | 023_struct_and_errno_lib | build failed | error[E0554]: `#![feature]` may not be used on the stable release channel |
| laertes | 024_struct_and_static_lib | build failed | error[E0554]: `#![feature]` may not be used on the stable release channel |
| laertes | 025_struct_and_errno_and_static_lib | build failed | error[E0554]: `#![feature]` may not be used on the stable release channel |
| laertes | 031_disjoint_arrays_lib | build failed | error[E0554]: `#![feature]` may not be used on the stable release channel |
| laertes | 033_bitfield_lib | build failed | error[E0554]: `#![feature]` may not be used on the stable release channel |
| laertes | 034_cast_to_char_ptr_int_lib | build failed | error[E0554]: `#![feature]` may not be used on the stable release channel |
| laertes | 035_cast_to_char_ptr_float_lib | build failed | error[E0554]: `#![feature]` may not be used on the stable release channel |
| laertes | 036_cast_to_char_ptr_struct_lib | build failed | error[E0554]: `#![feature]` may not be used on the stable release channel |
| laertes | 037_cast_to_char_ptr_int_no_strict_aliasing_lib | build failed | error[E0554]: `#![feature]` may not be used on the stable release channel |
| laertes | 038_cast_to_char_ptr_float_no_strict_aliasing_lib | build failed | error[E0554]: `#![feature]` may not be used on the stable release channel |
| laertes | 039_cast_to_char_ptr_struct_no_strict_aliasing_lib | build failed | error[E0554]: `#![feature]` may not be used on the stable release channel |
| laertes | ima_parse_lib | build failed | error[E0554]: `#![feature]` may not be used on the stable release channel |
| laertes | next_double_lib | build failed | error[E0554]: `#![feature]` may not be used on the stable release channel |
| laertes | read_side_info_lib | build failed | error[E0554]: `#![feature]` may not be used on the stable release channel |
| laertes | tritanopia_lib | build failed | error[E0554]: `#![feature]` may not be used on the stable release channel |
| laertes | update_md5_lib | build failed | error[E0554]: `#![feature]` may not be used on the stable release channel |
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
