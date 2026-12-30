/* adapted: expf (C11 7.12.6.1) and its table; the upstream files, commit and
   license are in THIRD_PARTY_NOTICES.
   changes: one file, the names reserved, the functions static; a call of fma
   for each product that is only a term of a sum, as a compiler fuses them
   where the target can, and for r, whose bits need it; only the branch that
   rounds to an integer by the shift constant; the bit casts through named
   unions; bit patterns and exponents written as constants; no barriers,
   branch hints or double_t, there being no exception flags and no excess
   precision; the table fields expf does not read left out, the scaled ones
   scaled by constants; errno set, below the least subnormal too, as the
   native library */
#include <errno.h>
#include <math.h>
#include <stdint.h>

/* 2^(i/32)'s bits less i << 47 */
static const uint64_t __lib_expf_tab[32] = {
    0x3ff0000000000000, 0x3fefd9b0d3158574, 0x3fefb5586cf9890f, 0x3fef9301d0125b51,
    0x3fef72b83c7d517b, 0x3fef54873168b9aa, 0x3fef387a6e756238, 0x3fef1e9df51fdee1,
    0x3fef06fe0a31b715, 0x3feef1a7373aa9cb, 0x3feedea64c123422, 0x3feece086061892d,
    0x3feebfdad5362a27, 0x3feeb42b569d4f82, 0x3feeab07dd485429, 0x3feea47eb03a5585,
    0x3feea09e667f3bcd, 0x3fee9f75e8ec5f74, 0x3feea11473eb0187, 0x3feea589994cce13,
    0x3feeace5422aa0db, 0x3feeb737b0cdc5e5, 0x3feec49182a3f090, 0x3feed503b23e255d,
    0x3feee89f995ad3ad, 0x3feeff76f2fb5e47, 0x3fef199bdd85529c, 0x3fef3720dcef9069,
    0x3fef5818dcfba487, 0x3fef7c97337b9b5f, 0x3fefa4afa2a490da, 0x3fefd0765b6e4540,
};
/* the shift constant, 32/ln2 and the polynomial for 2^(r/32) */
static const double __lib_expf_shift = 0x1.8p+52;
static const double __lib_expf_invln2n = 0x1.71547652b82fep+0 * 32;
static const double __lib_expf_c[3] = {
    0x1.c6af84b912394p-5 * 0x1p-15,
    0x1.ebfce50fac4f3p-3 * 0x1p-10,
    0x1.62e42ff0c52d6p-1 * 0x1p-5,
};

union __lib_castf {
    float __lib_f;
    uint32_t __lib_i;
};

union __lib_castd {
    double __lib_f;
    uint64_t __lib_i;
};

static uint32_t __lib_bitsf(float __lib_x) {
    union __lib_castf __lib_u;
    __lib_u.__lib_f = __lib_x;
    return __lib_u.__lib_i;
}

static uint64_t __lib_bitsd(double __lib_x) {
    union __lib_castd __lib_u;
    __lib_u.__lib_f = __lib_x;
    return __lib_u.__lib_i;
}

static double __lib_setd(uint64_t __lib_x) {
    union __lib_castd __lib_u;
    __lib_u.__lib_i = __lib_x;
    return __lib_u.__lib_f;
}

/* an infinity or a zero, by a product out of range */
static float __lib_xflowf(float __lib_y) {
    errno = ERANGE;
    return __lib_y * __lib_y;
}

float expf(float __lib_x) {
    uint32_t __lib_ix = __lib_bitsf(__lib_x);
    /* the exponent and the top bits of the fraction */
    uint32_t __lib_abstop = __lib_ix >> 20 & 0x7ff;
    /* |x| >= 88, or a nan */
    if (__lib_abstop >= 0x42b) {
        if (__lib_ix == 0xff800000)
            return 0.0f;
        if (__lib_abstop >= 0x7f8)
            return __lib_x + __lib_x;
        /* x > log(2^128) */
        if (__lib_x > 0x1.62e42ep6f)
            return __lib_xflowf(0x1p97f);
        /* x < log(2^-150) */
        if (__lib_x < -0x1.9fe368p6f)
            return __lib_xflowf(0x1p-95f);
        /* x < log(2^-149): the least subnormal, by the steps below */
        if (__lib_x < -0x1.9d1d9ep6f)
            errno = ERANGE;
    }
    /* x 32/ln2 = k + r, k the nearest integer */
    double __lib_xd = __lib_x;
    double __lib_kd = fma(__lib_expf_invln2n, __lib_xd, __lib_expf_shift);
    uint64_t __lib_ki = __lib_bitsd(__lib_kd);
    __lib_kd -= __lib_expf_shift;
    double __lib_r = fma(__lib_expf_invln2n, __lib_xd, -__lib_kd);
    /* 2^(k/32), then 2^(r/32) */
    double __lib_s = __lib_setd(__lib_expf_tab[__lib_ki % 32] + (__lib_ki << 47));
    double __lib_z = fma(__lib_expf_c[0], __lib_r, __lib_expf_c[1]);
    double __lib_y = fma(__lib_expf_c[2], __lib_r, 1.0);
    __lib_y = fma(__lib_z, __lib_r * __lib_r, __lib_y);
    return (float)(__lib_y * __lib_s);
}
