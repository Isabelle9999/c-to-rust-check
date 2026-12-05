/* part of this repository, under its MIT license */
#include <stdlib.h>
#include <ctype.h>
#include <errno.h>
#include <limits.h>
#include <string.h>
#include "lib.h"

int abs(int __lib_n) { return __lib_n < 0 ? -__lib_n : __lib_n; }

long labs(long __lib_n) { return __lib_n < 0 ? -__lib_n : __lib_n; }

long long llabs(long long __lib_n) { return __lib_n < 0 ? -__lib_n : __lib_n; }

div_t div(int __lib_n, int __lib_d) {
    div_t __lib_r;
    __lib_r.quot = __lib_n / __lib_d;
    __lib_r.rem = __lib_n % __lib_d;
    return __lib_r;
}

ldiv_t ldiv(long __lib_n, long __lib_d) {
    ldiv_t __lib_r;
    __lib_r.quot = __lib_n / __lib_d;
    __lib_r.rem = __lib_n % __lib_d;
    return __lib_r;
}

lldiv_t lldiv(long long __lib_n, long long __lib_d) {
    lldiv_t __lib_r;
    __lib_r.quot = __lib_n / __lib_d;
    __lib_r.rem = __lib_n % __lib_d;
    return __lib_r;
}

/* 7.22.1.4p2-p7, as glibc: the value in unsigned long long, a negative
   one negated there; sgn strtol's limits, else strtoul's. the digits
   accumulate unsigned, so nothing here overflows */
unsigned long long __lib_strto(const char *__lib_s, char **__lib_end, int __lib_b, int __lib_sgn) {
    __lib_nonnull(__lib_s);
    /* glibc's einval, no end stored */
    if (__lib_b < 0 || __lib_b == 1 || __lib_b > 36) {
        errno = 22;
        return 0;
    }
    const unsigned char *__lib_p = (const unsigned char *)__lib_s;
    const unsigned char *__lib_x = 0;
    while (isspace(*__lib_p))
        __lib_p++;
    int __lib_neg = *__lib_p == '-';
    if (*__lib_p == '-' || *__lib_p == '+')
        __lib_p++;
    if (*__lib_p == '0' && (__lib_b == 0 || __lib_b == 16) &&
        (__lib_p[1] == 'x' || __lib_p[1] == 'X')) {
        __lib_x = __lib_p + 1;
        __lib_p += 2;
        __lib_b = 16;
    } else if (__lib_b == 0)
        __lib_b = *__lib_p == '0' ? 8 : 10;
    const unsigned char *__lib_d = __lib_p;
    unsigned long long __lib_m = 0;
    int __lib_ov = 0;
    int __lib_v;
    while (1) {
        if (*__lib_p >= '0' && *__lib_p <= '9')
            __lib_v = *__lib_p - '0';
        else if (*__lib_p >= 'a' && *__lib_p <= 'z')
            __lib_v = *__lib_p - 'a' + 10;
        else if (*__lib_p >= 'A' && *__lib_p <= 'Z')
            __lib_v = *__lib_p - 'A' + 10;
        else
            break;
        if (__lib_v >= __lib_b)
            break;
        if (__lib_m > (ULLONG_MAX - __lib_v) / __lib_b)
            __lib_ov = 1;
        else
            __lib_m = __lib_m * __lib_b + __lib_v;
        __lib_p++;
    }
    /* nothing converted: the start, or a lone 0x's x; stored as bytes,
       its object's type kept */
    char *__lib_e = __lib_p != __lib_d ? (char *)__lib_p : __lib_x != 0 ? (char *)__lib_x : (char *)__lib_s;
    if (__lib_end != 0)
        memcpy(__lib_end, &__lib_e, sizeof __lib_e);
    if (__lib_p == __lib_d)
        return 0;
    if (__lib_sgn) {
        unsigned long long __lib_lim = __lib_neg ? (unsigned long long)LONG_MAX + 1 : LONG_MAX;
        if (__lib_ov || __lib_m > __lib_lim) {
            errno = ERANGE;
            return __lib_lim;
        }
    } else if (__lib_ov) {
        errno = ERANGE;
        return ULONG_MAX;
    }
    return __lib_neg ? -__lib_m : __lib_m;
}

/* the two's complement value, no conversion out of range */
long strtol(const char *__lib_s, char **__lib_end, int __lib_b) {
    unsigned long long __lib_r = __lib_strto(__lib_s, __lib_end, __lib_b, 1);
    return __lib_r > LONG_MAX ? -(long)(-__lib_r - 1) - 1 : (long)__lib_r;
}

/* long long as wide as long */
long long strtoll(const char *__lib_s, char **__lib_end, int __lib_b) {
    return strtol(__lib_s, __lib_end, __lib_b);
}

unsigned long strtoul(const char *__lib_s, char **__lib_end, int __lib_b) {
    return __lib_strto(__lib_s, __lib_end, __lib_b, 0);
}

unsigned long long strtoull(const char *__lib_s, char **__lib_end, int __lib_b) {
    return strtoul(__lib_s, __lib_end, __lib_b);
}

/* 7.22.1.2, as glibc: strtol's value, atoi's checked against int */
int atoi(const char *__lib_s) { return __lib_int(strtol(__lib_s, 0, 10)); }

long atol(const char *__lib_s) { return strtol(__lib_s, 0, 10); }

long long atoll(const char *__lib_s) { return strtol(__lib_s, 0, 10); }
