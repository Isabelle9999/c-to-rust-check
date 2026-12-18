/* C11 6.4.4.2, F.5: floating constants, decimal and hexadecimal, each
   rounded once to nearest even to its own type; each case a constant's
   bits */
#include <string.h>

unsigned long long dbl(int k) {
    double d = 0.0;
    switch (k) {
    case 0: d = 1.5; break;
    case 1: d = 0x1.8p1; break;
    case 2: d = .5e-3; break;
    case 3: d = 0.1; break;
    /* halfway between two doubles, below it in the text */
    case 4: d = 1e23; break;
    /* the least subnormal, by both forms */
    case 5: d = 4.9406564584124654e-324; break;
    case 6: d = 0x1p-1074; break;
    /* just above half the least subnormal */
    case 7: d = 2.4703282292062328e-324; break;
    case 8: d = 0x0.0000000000001p-1022; break;
    /* the least normal, the greatest subnormal, the greatest finite */
    case 9: d = 2.2250738585072014e-308; break;
    case 10: d = 0x0.fffffffffffffp-1022; break;
    case 11: d = 1.7976931348623157e308; break;
    case 12: d = 0x1.fffffffffffffp1023; break;
    /* ties: to the even neighbour, down then up */
    case 13: d = 9007199254740993.0; break;
    case 14: d = 0x1.00000000000008p0; break;
    case 15: d = 0x1.00000000000018p0; break;
    case 16: d = 1.; break;
    case 17: d = 1E10; break;
    case 18: d = 0X1P+4; break;
    case 19: d = 123456789012345678901234567890.0; break;
    }
    unsigned long long v;
    memcpy(&v, &d, sizeof v);
    return v;
}

unsigned flt(int k) {
    float f = 0.0f;
    switch (k) {
    case 0: f = 0.1f; break;
    case 1: f = 1.5F; break;
    case 2: f = 0x1.8p1f; break;
    /* the least normal, the least subnormal, the greatest finite */
    case 3: f = 1.17549435e-38f; break;
    case 4: f = 0x1p-149f; break;
    case 5: f = 1e-45f; break;
    case 6: f = 3.40282347e38f; break;
    case 7: f = 0x1.fffffep127f; break;
    /* above the tie by less than a double's step: through double it
       would round to 1 */
    case 8: f = 1.00000005960464477550f; break;
    /* a tie, to even */
    case 9: f = 16777217.0f; break;
    case 10: f = 0x0.fffffep-126f; break;
    case 11: f = 3.14159265358979323846f; break;
    }
    unsigned v;
    memcpy(&v, &f, sizeof v);
    return v;
}
