# Battery 01 of the public test corpus: executable vectors

commit: 37960ee08a7c644ee66e29855eca33903f702e67

fuel: 10000000

## Summary

- test cases: 43
- vectors: 221
- UB vectors: 13
- unmarked UB: 1
- pass: 139
- fail: 0
- rejected: 70
- unsupported (env): 0
- trapped: 0
- out of fuel: 0
- resource (memory): 0
- has_ub: 12
- no vectors: 1

pass fraction, non-UB vectors: 139/208 (66.8%)

pass fraction, non-UB vectors of test cases neither rejected nor unsupported: 139/139 (100.0%)

test cases passing every non-UB vector: 27/27 (100.0%)

## Rejections

| reason | test cases | vectors |
|---|---|---|
| RejectFloat | 2 | 12 |
| RejectUnsupported(fread undeclared) | 1 | 2 |
| RejectUnsupported(include <alloca.h>) | 1 | 1 |
| RejectUnsupported(include <math.h>) | 2 | 16 |
| RejectUnsupported(preprocessor: iso646.h: No such file or directory) | 1 | 8 |
| RejectUnsupported(sizeof e in an array length) | 1 | 4 |
| RejectUnsupported(typedef to non-scalar: house_t: RejectFloat) | 5 | 18 |
| RejectUnsupported(typedef to non-scalar: raw_double_t: RejectFloat) | 1 | 5 |
| RejectVLA | 1 | 4 |

## Vectors

| test case | vector | outcome | detail | steps | explanation |
|---|---|---|---|---|---|
| 001_helloworld | test1.json | pass |  | 3 |  |
| 001_helloworld | test2.json | pass |  | 3 |  |
| 001_helloworld | test3.json | pass |  | 3 |  |
| 001_helloworld_with_header | test1.json | pass |  | 7 |  |
| 001_helloworld_with_header | test2.json | pass |  | 7 |  |
| 001_helloworld_with_header | test3.json | pass |  | 7 |  |
| 002_stdin_echo | empty.json | pass |  | 11 |  |
| 002_stdin_echo | helloworld.json | pass |  | 27 |  |
| 002_stdin_echo | long.json | pass |  | 43 |  |
| 002_stdin_echo | nul.json | pass |  | 19 |  |
| 003_string_slicing | empty.json | pass |  | 8 |  |
| 003_string_slicing | four_args.json | pass |  | 8 |  |
| 003_string_slicing | helloworld.json | pass |  | 71 |  |
| 003_string_slicing | helloworld_2.json | pass |  | 199 |  |
| 003_string_slicing | helloworld_3.json | pass |  | 328 |  |
| 003_string_slicing | long.json | pass |  | 791 |  |
| 003_string_slicing | nul.json | pass |  | 8 |  |
| 003_string_slicing | off_end.json | pass |  | 379 |  |
| 003_string_slicing | start_not_number.json | pass |  | 184 |  |
| 003_string_slicing | start_too_large.json | pass |  | 248 |  |
| 003_string_slicing | stop_before_start.json | pass |  | 366 |  |
| 003_string_slicing | stop_not_number.json | pass |  | 321 |  |
| 004_nineality_sieve | test1.json | pass |  | 206 |  |
| 004_nineality_sieve | test2.json | pass |  | 182 |  |
| 004_nineality_sieve | test3.json | pass |  | 6 |  |
| 004_nineality_sieve | test4.json | pass |  | 106 |  |
| 005_static_loop | test1.json | pass |  | 248 |  |
| 005_static_loop | test2.json | pass |  | 248 |  |
| 005_static_loop | test3.json | pass |  | 250 |  |
| 006_static_alias | test1.json | pass |  | 413 |  |
| 006_static_alias | test2.json | pass |  | 373 |  |
| 006_static_alias | test3.json | pass |  | 444 |  |
| 007_errno_pow | test1.json | rejected | RejectUnsupported(include <math.h>) |  |  |
| 007_errno_pow | test10.json | rejected | RejectUnsupported(include <math.h>) |  |  |
| 007_errno_pow | test11.json | rejected | RejectUnsupported(include <math.h>) |  |  |
| 007_errno_pow | test12.json | rejected | RejectUnsupported(include <math.h>) |  |  |
| 007_errno_pow | test2.json | rejected | RejectUnsupported(include <math.h>) |  |  |
| 007_errno_pow | test3.json | rejected | RejectUnsupported(include <math.h>) |  |  |
| 007_errno_pow | test4.json | rejected | RejectUnsupported(include <math.h>) |  |  |
| 007_errno_pow | test5.json | rejected | RejectUnsupported(include <math.h>) |  |  |
| 007_errno_pow | test6.json | rejected | RejectUnsupported(include <math.h>) |  |  |
| 007_errno_pow | test7.json | rejected | RejectUnsupported(include <math.h>) |  |  |
| 007_errno_pow | test8.json | rejected | RejectUnsupported(include <math.h>) |  |  |
| 007_errno_pow | test9.json | rejected | RejectUnsupported(include <math.h>) |  |  |
| 008_long_run |  | no vectors |  |  |  |
| 009_stack_buffer_overflow | test01_ok1.json | pass |  | 660 |  |
| 009_stack_buffer_overflow | test02_fgets_fail1.json | pass |  | 455 |  |
| 009_stack_buffer_overflow | test03_fgets_fail2.json | pass |  | 250 |  |
| 009_stack_buffer_overflow | test04_neg1.json | pass |  | 574 |  |
| 009_stack_buffer_overflow | test05_neg2.json | pass |  | 488 |  |
| 009_stack_buffer_overflow | test06_overflow_buf1.json | pass |  | 604 |  |
| 009_stack_buffer_overflow | test07_overflow_buf2.json | has_ub | indexOOB | 525 |  |
| 009_stack_buffer_overflow | test08_overflow_int1.json | pass |  | 716 |  |
| 009_stack_buffer_overflow | test09_overflow_int2.json | has_ub | convRange | 408 |  |
| 010_integer_overflow | empty.json | pass |  | 16 |  |
| 010_integer_overflow | long.json | pass |  | 16 |  |
| 010_integer_overflow | overflow.json | has_ub | fmtArg | 12 |  |
| 010_integer_overflow | short.json | pass |  | 16 |  |
| 011_uninit_char_ptr | bad.json | has_ub | uninitRead | 12 |  |
| 011_uninit_char_ptr | good.json | pass |  | 26 |  |
| 012_uninit_int_ptr | bad.json | has_ub | uninitRead | 12 |  |
| 012_uninit_int_ptr | good.json | pass |  | 30 |  |
| 013_poor_quality_addition | test.json | pass |  | 85 |  |
| 014_dead_code | test.json | pass |  | 76 |  |
| 015_return_stack_buffer | bad.json | has_ub | deadPtrUse | 19 |  |
| 015_return_stack_buffer | good.json | pass |  | 26 |  |
| 016_divide_by_zero_float | test01.json | rejected | RejectUnsupported(include <math.h>) |  |  |
| 016_divide_by_zero_float | test02.json | rejected | RejectUnsupported(include <math.h>) |  |  |
| 016_divide_by_zero_float | test03.json | rejected | RejectUnsupported(include <math.h>) |  |  |
| 016_divide_by_zero_float | test04.json | rejected | RejectUnsupported(include <math.h>) |  |  |
| 017_signed_length_confusion | test01.json | has_ub | arrayArg | 35 |  |
| 017_signed_length_confusion | test02.json | pass |  | 168 |  |
| 017_signed_length_confusion | test03.json | pass |  | 184 |  |
| 017_signed_length_confusion | test04.json | pass |  | 184 |  |
| 017_signed_length_confusion | test05.json | pass |  | 184 |  |
| 017_signed_length_confusion | test06.json | pass |  | 196 |  |
| 017_signed_length_confusion | test07.json | pass |  | 212 |  |
| 017_signed_length_confusion | test08.json | has_ub | arrayArg | 154 |  |
| 018_stack_buffer_overflow_loop1 | good.json | rejected | RejectUnsupported(include <alloca.h>) |  |  |
| 019_integer_overflow_char_max_multiply | bad.json | has_ub | fmtArg | 20 |  |
| 019_integer_overflow_char_max_multiply | good.json | pass |  | 57 |  |
| 021_complex_goto | test01.json | pass |  | 14 |  |
| 021_complex_goto | test02.json | pass |  | 51 |  |
| 021_complex_goto | test03.json | pass |  | 69 |  |
| 021_complex_goto | test04.json | pass |  | 87 |  |
| 021_complex_goto | test05.json | pass |  | 105 |  |
| 021_complex_goto | test06.json | pass |  | 123 |  |
| 021_complex_goto | test07.json | pass |  | 37 |  |
| 021_complex_goto | test08.json | pass |  | 55 |  |
| 021_complex_goto | test09.json | pass |  | 73 |  |
| 021_complex_goto | test10.json | pass |  | 91 |  |
| 021_complex_goto | test11.json | pass |  | 105 |  |
| 021_complex_goto | test12.json | pass |  | 127 |  |
| 021_complex_goto | test13.json | pass |  | 60 |  |
| 021_complex_goto | test14.json | pass |  | 59 |  |
| 021_complex_goto | test15.json | pass |  | 77 |  |
| 021_complex_goto | test16.json | pass |  | 95 |  |
| 021_complex_goto | test17.json | pass |  | 113 |  |
| 021_complex_goto | test18.json | pass |  | 131 |  |
| 021_complex_goto | test19.json | pass |  | 83 |  |
| 021_complex_goto | test20.json | pass |  | 82 |  |
| 021_complex_goto | test21.json | pass |  | 81 |  |
| 021_complex_goto | test22.json | pass |  | 99 |  |
| 021_complex_goto | test23.json | pass |  | 117 |  |
| 021_complex_goto | test24.json | pass |  | 135 |  |
| 021_complex_goto | test25.json | pass |  | 106 |  |
| 021_complex_goto | test26.json | pass |  | 112 |  |
| 021_complex_goto | test27.json | pass |  | 111 |  |
| 021_complex_goto | test28.json | pass |  | 110 |  |
| 021_complex_goto | test29.json | pass |  | 128 |  |
| 021_complex_goto | test30.json | pass |  | 146 |  |
| 022_stdlib_div | test01.json | pass |  | 23 |  |
| 022_stdlib_div | test02.json | pass |  | 23 |  |
| 022_stdlib_div | test03.json | pass |  | 23 |  |
| 022_stdlib_div | test04.json | pass |  | 23 |  |
| 022_stdlib_div | test05.json | pass |  | 23 |  |
| 022_stdlib_div | test06.json | has_ub | divByZero | 13 |  |
| 023_struct_and_errno | test01.json | rejected | RejectUnsupported(typedef to non-scalar: house_t: RejectFloat) |  |  |
| 023_struct_and_errno | test03.json | rejected | RejectUnsupported(typedef to non-scalar: house_t: RejectFloat) |  |  |
| 023_struct_and_errno | test04.json | rejected | RejectUnsupported(typedef to non-scalar: house_t: RejectFloat) |  |  |
| 023_struct_and_errno | test05.json | rejected | RejectUnsupported(typedef to non-scalar: house_t: RejectFloat) |  |  |
| 023_struct_and_errno | test06.json | rejected | RejectUnsupported(typedef to non-scalar: house_t: RejectFloat) |  |  |
| 023_struct_and_errno | test07.json | rejected | RejectUnsupported(typedef to non-scalar: house_t: RejectFloat) |  |  |
| 024_struct_and_static | test1.json | rejected | RejectUnsupported(typedef to non-scalar: house_t: RejectFloat) |  |  |
| 024_struct_and_static | test2.json | rejected | RejectUnsupported(typedef to non-scalar: house_t: RejectFloat) |  |  |
| 025_struct_and_errno_and_static | test01.json | rejected | RejectUnsupported(typedef to non-scalar: house_t: RejectFloat) |  |  |
| 025_struct_and_errno_and_static | test03.json | rejected | RejectUnsupported(typedef to non-scalar: house_t: RejectFloat) |  |  |
| 025_struct_and_errno_and_static | test04.json | rejected | RejectUnsupported(typedef to non-scalar: house_t: RejectFloat) |  |  |
| 025_struct_and_errno_and_static | test05.json | rejected | RejectUnsupported(typedef to non-scalar: house_t: RejectFloat) |  |  |
| 025_struct_and_errno_and_static | test06.json | rejected | RejectUnsupported(typedef to non-scalar: house_t: RejectFloat) |  |  |
| 025_struct_and_errno_and_static | test07.json | rejected | RejectUnsupported(typedef to non-scalar: house_t: RejectFloat) |  |  |
| 026_goto_and_static | test01.json | pass |  | 27 |  |
| 026_goto_and_static | test02.json | pass |  | 28 |  |
| 026_goto_and_static | test03.json | pass |  | 28 |  |
| 026_goto_and_static | test04.json | pass |  | 31 |  |
| 026_goto_and_static | test05.json | pass |  | 31 |  |
| 026_goto_and_static | test06.json | pass |  | 34 |  |
| 027_ctype_ascii | test01.json | pass |  | 256 |  |
| 027_ctype_ascii | test02.json | pass |  | 256 |  |
| 027_ctype_ascii | test03.json | pass |  | 256 |  |
| 027_ctype_ascii | test04.json | pass |  | 256 |  |
| 027_ctype_ascii | test05.json | pass |  | 256 |  |
| 027_ctype_ascii | test06.json | pass |  | 256 |  |
| 027_ctype_ascii | test07.json | pass |  | 256 |  |
| 027_ctype_ascii | test08.json | pass |  | 256 |  |
| 027_ctype_ascii | test09.json | pass |  | 256 |  |
| 027_ctype_ascii | test10.json | pass |  | 256 |  |
| 027_ctype_ascii | test11.json | pass |  | 256 |  |
| 027_ctype_ascii | test12.json | pass |  | 256 |  |
| 027_ctype_ascii | test13.json | pass |  | 256 |  |
| 027_ctype_ascii | test14.json | pass |  | 256 |  |
| 027_ctype_ascii | test15.json | pass |  | 256 |  |
| 027_ctype_ascii | test16.json | pass |  | 256 |  |
| 027_ctype_ascii | test17.json | pass |  | 256 |  |
| 027_ctype_ascii | test18.json | pass |  | 256 |  |
| 027_ctype_ascii | test19.json | pass |  | 256 |  |
| 027_ctype_ascii | test20.json | pass |  | 256 |  |
| 027_ctype_ascii | test21.json | pass |  | 256 |  |
| 028_strchr | test01.json | rejected | RejectUnsupported(fread undeclared) |  |  |
| 028_strchr | test02.json | rejected | RejectUnsupported(fread undeclared) |  |  |
| 029_strcspn | test01.json | pass |  | 172 |  |
| 029_strcspn | test02.json | pass |  | 115 |  |
| 029_strcspn | test03.json | pass |  | 194 |  |
| 029_strcspn | test04.json | pass |  | 147 |  |
| 029_strcspn | test05.json | pass |  | 237 |  |
| 029_strcspn | test06.json | pass |  | 174 |  |
| 030_mutable_buffer_overlap_extrahard | test01.json | pass |  | 87 |  |
| 030_mutable_buffer_overlap_extrahard | test02.json | pass |  | 87 |  |
| 030_mutable_buffer_overlap_extrahard | test03.json | pass |  | 87 |  |
| 030_mutable_buffer_overlap_extrahard | test04.json | has_ub | signedOverflow | 41 |  |
| 030_mutable_buffer_overlap_extrahard | test06.json | has_ub | scanRange | 11 |  |
| 030_mutable_buffer_overlap_extrahard | test07.json | pass |  | 1827 |  |
| 030_mutable_buffer_overlap_extrahard | test08.json | pass |  | 1827 |  |
| 030_mutable_buffer_overlap_extrahard | test09.json | pass |  | 69 |  |
| 031_disjoint_arrays | test01.json | rejected | RejectVLA |  |  |
| 031_disjoint_arrays | test02.json | rejected | RejectVLA |  |  |
| 031_disjoint_arrays | test03.json | rejected | RejectVLA |  |  |
| 031_disjoint_arrays | test04.json | rejected | RejectVLA |  |  |
| 032_comma_operator | test01.json | pass |  | 81 |  |
| 032_comma_operator | test02.json | pass |  | 146 |  |
| 033_bitfield | test01.json | pass |  | 33 |  |
| 034_cast_to_char_ptr_int | test01.json | pass |  | 45 |  |
| 034_cast_to_char_ptr_int | test02.json | pass |  | 45 |  |
| 034_cast_to_char_ptr_int | test03.json | pass |  | 45 |  |
| 034_cast_to_char_ptr_int | test04.json | pass |  | 45 |  |
| 035_cast_to_char_ptr_float | test01.json | rejected | RejectFloat |  |  |
| 035_cast_to_char_ptr_float | test02.json | rejected | RejectFloat |  |  |
| 035_cast_to_char_ptr_float | test03.json | rejected | RejectFloat |  |  |
| 035_cast_to_char_ptr_float | test04.json | rejected | RejectFloat |  |  |
| 035_cast_to_char_ptr_float | test05.json | rejected | RejectFloat |  |  |
| 035_cast_to_char_ptr_float | test06.json | rejected | RejectFloat |  |  |
| 036_cast_to_char_ptr_struct | test01.json | rejected | RejectUnsupported(typedef to non-scalar: house_t: RejectFloat) |  |  |
| 036_cast_to_char_ptr_struct | test02.json | rejected | RejectUnsupported(typedef to non-scalar: house_t: RejectFloat) |  |  |
| 037_cast_to_char_ptr_int_no_strict_aliasing | test01.json | rejected | RejectUnsupported(sizeof e in an array length) |  |  |
| 037_cast_to_char_ptr_int_no_strict_aliasing | test02.json | rejected | RejectUnsupported(sizeof e in an array length) |  |  |
| 037_cast_to_char_ptr_int_no_strict_aliasing | test03.json | rejected | RejectUnsupported(sizeof e in an array length) |  |  |
| 037_cast_to_char_ptr_int_no_strict_aliasing | test04.json | rejected | RejectUnsupported(sizeof e in an array length) |  |  |
| 038_cast_to_char_ptr_float_no_strict_aliasing | test01.json | rejected | RejectFloat |  |  |
| 038_cast_to_char_ptr_float_no_strict_aliasing | test02.json | rejected | RejectFloat |  |  |
| 038_cast_to_char_ptr_float_no_strict_aliasing | test03.json | rejected | RejectFloat |  |  |
| 038_cast_to_char_ptr_float_no_strict_aliasing | test04.json | rejected | RejectFloat |  |  |
| 038_cast_to_char_ptr_float_no_strict_aliasing | test05.json | rejected | RejectFloat |  |  |
| 038_cast_to_char_ptr_float_no_strict_aliasing | test06.json | rejected | RejectFloat |  |  |
| 039_cast_to_char_ptr_struct_no_strict_aliasing | test01.json | rejected | RejectUnsupported(typedef to non-scalar: house_t: RejectFloat) |  |  |
| 039_cast_to_char_ptr_struct_no_strict_aliasing | test02.json | rejected | RejectUnsupported(typedef to non-scalar: house_t: RejectFloat) |  |  |
| 040_storage_class_auto | test01.json | pass |  | 16 |  |
| 040_storage_class_auto | test02.json | pass |  | 16 |  |
| 041_storage_class_register | test01.json | pass |  | 16 |  |
| 041_storage_class_register | test02.json | pass |  | 16 |  |
| 042_float_union | test01.json | rejected | RejectUnsupported(typedef to non-scalar: raw_double_t: RejectFloat) |  |  |
| 042_float_union | test02.json | rejected | RejectUnsupported(typedef to non-scalar: raw_double_t: RejectFloat) |  |  |
| 042_float_union | test03.json | rejected | RejectUnsupported(typedef to non-scalar: raw_double_t: RejectFloat) |  |  |
| 042_float_union | test04.json | rejected | RejectUnsupported(typedef to non-scalar: raw_double_t: RejectFloat) |  |  |
| 042_float_union | test05.json | rejected | RejectUnsupported(typedef to non-scalar: raw_double_t: RejectFloat) |  |  |
| 043_iso646_and_digraphs | test01.json | rejected | RejectUnsupported(preprocessor: iso646.h: No such file or directory) |  |  |
| 043_iso646_and_digraphs | test02.json | rejected | RejectUnsupported(preprocessor: iso646.h: No such file or directory) |  |  |
| 043_iso646_and_digraphs | test03.json | rejected | RejectUnsupported(preprocessor: iso646.h: No such file or directory) |  |  |
| 043_iso646_and_digraphs | test04.json | rejected | RejectUnsupported(preprocessor: iso646.h: No such file or directory) |  |  |
| 043_iso646_and_digraphs | test05.json | rejected | RejectUnsupported(preprocessor: iso646.h: No such file or directory) |  |  |
| 043_iso646_and_digraphs | test06.json | rejected | RejectUnsupported(preprocessor: iso646.h: No such file or directory) |  |  |
| 043_iso646_and_digraphs | test07.json | rejected | RejectUnsupported(preprocessor: iso646.h: No such file or directory) |  |  |
| 043_iso646_and_digraphs | test08.json | rejected | RejectUnsupported(preprocessor: iso646.h: No such file or directory) |  |  |

## UB report

| test case | vector | has_ub | note | trap | J.2 | location |
|---|---|---|---|---|---|---|
| 009_stack_buffer_overflow | test07_overflow_buf2.json | Buffer overflow |  | indexOOB | 49 | main.c:42:13 |
| 009_stack_buffer_overflow | test08_overflow_int1.json | (not marked) |  | convRange | 119 | main.c:94:13 |
| 009_stack_buffer_overflow | test09_overflow_int2.json | This test should segfault |  | convRange | 119 | main.c:94:13 |
| 010_integer_overflow | overflow.json | Integer overflow |  | fmtArg | 153 | main.c:8:5 |
| 011_uninit_char_ptr | bad.json | Program is killed after segmentation fault |  | uninitRead | 11 | main.c:17:5 |
| 012_uninit_int_ptr | bad.json | Uses an uninitialized pointer |  | uninitRead | 11 | main.c:14:5 |
| 015_return_stack_buffer | bad.json | Returns buffer allocated on the stack |  | deadPtrUse | 10 | main.c:8:5 |
| 016_divide_by_zero_float | test04.json | Divides by zero: floating point |  | rejected: RejectUnsupported(include <math.h>) |  |  |
| 017_signed_length_confusion | test01.json | buffer overflow or fail in call to fgets |  | arrayArg | 109 | main.c:39:13 |
| 017_signed_length_confusion | test08.json | Possible buffer overflow |  | arrayArg | 109 | main.c:39:13 |
| 019_integer_overflow_char_max_multiply | bad.json | This test exhibits integer overflow in C |  | fmtArg | 153 | main.c:18:5 |
| 022_stdlib_div | test06.json | Divides by 0 |  | divByZero | 45 | main.c:10:11 |
| 030_mutable_buffer_overlap_extrahard | test04.json | Overflow |  | signedOverflow | 36 | main.c:8:9 |
| 030_mutable_buffer_overlap_extrahard | test06.json | Overflow |  | scanRange | 165 | main.c:23:9 |

unexplained: 0
