/* surface | ternary_switch_conv | int ternary_switch_conv(int x) */
/* hand-written: regression coverage for the ?: and switch temporaries'
   own typing (C11 6.5.15p5 ?:'s common type; 6.8.4.2p5 the switch
   controlling expression's own promoted type). Every narrowed or widened
   value is derived from the parameter x, never a literal, so the oracle's
   -Werror build never sees a compile-time-constant conversion.
   A fourth shape (?: mixing unsigned and a negative int, C11 6.3.1.8) is
   covered separately in tests/GoldenTests.lean's runMixedSignTernaryDiffTest:
   gcc's -Wsign-compare (part of -Wextra) flags any ?: whose operands differ
   in signedness, unconditionally, so it can't appear in an -Werror corpus
   program; see that test's own comment for the same reasoning bench/corpus's
   -Wbool-operation workaround already uses. */
int ternary_switch_conv(int x) {
    /* long long ?: whose chosen arm exceeds int: the common type is long
       long (6.5.15p5), not int, and must reach the comparison below
       unnarrowed */
    long long wide = (long long)x + 5000000000LL;
    long long picked = (x != 0) ? wide : 0LL;
    int r1 = (picked > 4000000000LL) ? 1 : 0;

    /* switch on a long long whose value truncates to another case's
       label at int width: the controlling expression's own promoted
       type (long long here) must not narrow to int (6.8.4.2p5) */
    long long sv = (long long)x + 4294967301LL;
    int r2;
    switch (sv) {
        case 5: r2 = 1; break;
        default: r2 = 0; break;
    }

    /* switch on an unsigned char: the controlling expression promotes to
       int (6.3.1.1), the same destination the old hardcoded temp always
       picked, so this is a correctness check rather than a regression
       trigger */
    unsigned char uc = (unsigned char)((unsigned)x + 200u);
    int r3;
    switch (uc) {
        case 200: r3 = 1; break;
        default: r3 = 0; break;
    }

    unsigned total = (unsigned)r1 + (unsigned)r2 + (unsigned)r3;
    return (int)total;
}
