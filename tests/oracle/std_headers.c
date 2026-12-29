#include <stdio.h>
#include <stdlib.h>
#include <stddef.h>
#include <limits.h>
#include <stdbool.h>
#include <stdint.h>
#include <errno.h>
#include <string.h>
#include <ctype.h>
#include <locale.h>
#include <iso646.h>
#include <float.h>
#include <math.h>
/* each macro's value, size and signedness, then each type's size and
   signedness, a line each after its source line's number */

static void pu(unsigned long long v) {
    if (v >= 10)
        pu(v / 10);
    putchar((int)('0' + v % 10));
}

static void line(int at, int neg, unsigned long long mag, unsigned long size, int sgn) {
    pu((unsigned long long)at);
    putchar(' ');
    if (neg)
        putchar('-');
    pu(mag);
    putchar(' ');
    pu(size);
    putchar(' ');
    putchar(sgn ? 's' : 'u');
    putchar('\n');
}

/* each by its line, no name */
#define M(x)                                                                    \
    line(__LINE__, (x) * 1 < 0,                                                 \
         (x) * 1 < 0 ? 0ULL - (unsigned long long)(x) : (unsigned long long)(x), \
         sizeof(x), (x) * 0 - 1 < 0)

#define T(t) line(__LINE__, 0, 0, sizeof(t), (t)-1 < 0)

/* a struct type's size alone */
#define S(t) line(__LINE__, 0, 0, sizeof(t), 0)

/* a floating macro's bits, by memcpy into u */
#define B(t, u, x)                                          \
    do {                                                    \
        t fv = (x);                                         \
        u fb;                                               \
        memcpy(&fb, &fv, sizeof fb);                        \
        line(__LINE__, 0, fb, sizeof(x), (x) * 0 - 1 < 0);  \
    } while (0)

static void str(int at, const char *s) {
    pu((unsigned long long)at);
    putchar(' ');
    while (*s)
        putchar(*s++);
    putchar('\n');
}

/* a macro's expansion, spelled */
#define Q(x) str(__LINE__, #x)
#define E(x) Q(x)

/* 7.19p3: offsetof a macro */
#ifndef offsetof
#error offsetof is not a macro
#endif

/* 7.21.1p3: the streams macros */
#ifndef stdin
#error stdin is not a macro
#endif
#ifndef stdout
#error stdout is not a macro
#endif
#ifndef stderr
#error stderr is not a macro
#endif

/* 7.9p1: the eleven macros */
#ifndef and
#error and is not a macro
#endif
#ifndef and_eq
#error and_eq is not a macro
#endif
#ifndef bitand
#error bitand is not a macro
#endif
#ifndef bitor
#error bitor is not a macro
#endif
#ifndef compl
#error compl is not a macro
#endif
#ifndef not
#error not is not a macro
#endif
#ifndef not_eq
#error not_eq is not a macro
#endif
#ifndef or
#error or is not a macro
#endif
#ifndef or_eq
#error or_eq is not a macro
#endif
#ifndef xor
#error xor is not a macro
#endif
#ifndef xor_eq
#error xor_eq is not a macro
#endif

/* members past padding, in an array, in a nested struct and a union */
struct off {
    char c;
    long l;
    short s[3];
    struct {
        int i;
        char d;
    } in;
    union {
        char u;
        long v;
    } un;
};

int main(void) {
    int a = 6, b = 3;
    M(a and b);
    M(a and 0);
    M(a bitand b);
    M(a bitor b);
    M(compl a);
    M(not a);
    M(not 0);
    M(a not_eq b);
    M(a or 0);
    M(0 or 0);
    M(a xor b);
    E(and);
    E(and_eq);
    E(bitand);
    E(bitor);
    E(compl);
    E(not);
    E(not_eq);
    E(or);
    E(or_eq);
    E(xor);
    E(xor_eq);
    M(CHAR_BIT);
    M(SCHAR_MIN);
    M(SCHAR_MAX);
    M(UCHAR_MAX);
    M(CHAR_MIN);
    M(CHAR_MAX);
    M(MB_LEN_MAX);
    M(SHRT_MIN);
    M(SHRT_MAX);
    M(USHRT_MAX);
    M(INT_MIN);
    M(INT_MAX);
    M(UINT_MAX);
    M(LONG_MIN);
    M(LONG_MAX);
    M(ULONG_MAX);
    M(LLONG_MIN);
    M(LLONG_MAX);
    M(ULLONG_MAX);
    M(INT8_MIN);
    M(INT16_MIN);
    M(INT32_MIN);
    M(INT64_MIN);
    M(INT8_MAX);
    M(INT16_MAX);
    M(INT32_MAX);
    M(INT64_MAX);
    M(UINT8_MAX);
    M(UINT16_MAX);
    M(UINT32_MAX);
    M(UINT64_MAX);
    M(INT_LEAST8_MIN);
    M(INT_LEAST16_MIN);
    M(INT_LEAST32_MIN);
    M(INT_LEAST64_MIN);
    M(INT_LEAST8_MAX);
    M(INT_LEAST16_MAX);
    M(INT_LEAST32_MAX);
    M(INT_LEAST64_MAX);
    M(UINT_LEAST8_MAX);
    M(UINT_LEAST16_MAX);
    M(UINT_LEAST32_MAX);
    M(UINT_LEAST64_MAX);
    M(INT_FAST8_MIN);
    M(INT_FAST16_MIN);
    M(INT_FAST32_MIN);
    M(INT_FAST64_MIN);
    M(INT_FAST8_MAX);
    M(INT_FAST16_MAX);
    M(INT_FAST32_MAX);
    M(INT_FAST64_MAX);
    M(UINT_FAST8_MAX);
    M(UINT_FAST16_MAX);
    M(UINT_FAST32_MAX);
    M(UINT_FAST64_MAX);
    M(INTPTR_MIN);
    M(INTPTR_MAX);
    M(UINTPTR_MAX);
    M(INTMAX_MIN);
    M(INTMAX_MAX);
    M(UINTMAX_MAX);
    M(PTRDIFF_MIN);
    M(PTRDIFF_MAX);
    M(SIZE_MAX);
    M(WCHAR_MIN);
    M(WCHAR_MAX);
    M(SIG_ATOMIC_MIN);
    M(SIG_ATOMIC_MAX);
    M(WINT_MIN);
    M(WINT_MAX);
    M(INT8_C(-7));
    M(INT16_C(-7));
    M(INT32_C(-7));
    M(INT64_C(-7));
    M(UINT8_C(7));
    M(UINT16_C(7));
    M(UINT32_C(7));
    M(UINT64_C(7));
    M(INTMAX_C(-7));
    M(UINTMAX_C(7));
    M(EOF);
    M(EXIT_SUCCESS);
    M(EXIT_FAILURE);
    M(true);
    M(false);
    M(NULL == 0);
    M(EDOM);
    M(ERANGE);
    M(EILSEQ);
    M(LC_CTYPE);
    M(LC_NUMERIC);
    M(LC_TIME);
    M(LC_COLLATE);
    M(LC_MONETARY);
    M(LC_ALL);
    M(FLT_RADIX);
    M(FLT_ROUNDS);
    M(FLT_EVAL_METHOD);
    M(DECIMAL_DIG);
    M(FLT_MANT_DIG);
    M(FLT_DIG);
    M(FLT_DECIMAL_DIG);
    M(FLT_MIN_EXP);
    M(FLT_MIN_10_EXP);
    M(FLT_MAX_EXP);
    M(FLT_MAX_10_EXP);
    B(float, unsigned, FLT_MAX);
    B(float, unsigned, FLT_EPSILON);
    B(float, unsigned, FLT_MIN);
    B(float, unsigned, FLT_TRUE_MIN);
    M(FLT_HAS_SUBNORM);
    M(DBL_MANT_DIG);
    M(DBL_DIG);
    M(DBL_DECIMAL_DIG);
    M(DBL_MIN_EXP);
    M(DBL_MIN_10_EXP);
    M(DBL_MAX_EXP);
    M(DBL_MAX_10_EXP);
    B(double, unsigned long long, DBL_MAX);
    B(double, unsigned long long, DBL_EPSILON);
    B(double, unsigned long long, DBL_MIN);
    B(double, unsigned long long, DBL_TRUE_MIN);
    M(DBL_HAS_SUBNORM);
    B(double, unsigned long long, HUGE_VAL);
    B(float, unsigned, INFINITY);
    B(float, unsigned, NAN);
    M(offsetof(struct off, c));
    M(offsetof(struct off, l));
    M(offsetof(struct off, s));
    M(offsetof(struct off, s[2]));
    M(offsetof(struct off, s[3]));
    M(offsetof(struct off, in.d));
    M(offsetof(struct off, un.v));
    M(sizeof(char[offsetof(struct off, in)]));
    T(size_t);
    T(ptrdiff_t);
    T(wchar_t);
    T(bool);
    T(int8_t);
    T(int16_t);
    T(int32_t);
    T(int64_t);
    T(uint8_t);
    T(uint16_t);
    T(uint32_t);
    T(uint64_t);
    T(int_least8_t);
    T(int_least16_t);
    T(int_least32_t);
    T(int_least64_t);
    T(uint_least8_t);
    T(uint_least16_t);
    T(uint_least32_t);
    T(uint_least64_t);
    T(int_fast8_t);
    T(int_fast16_t);
    T(int_fast32_t);
    T(int_fast64_t);
    T(uint_fast8_t);
    T(uint_fast16_t);
    T(uint_fast32_t);
    T(uint_fast64_t);
    T(intptr_t);
    T(uintptr_t);
    T(intmax_t);
    T(uintmax_t);
    S(div_t);
    S(ldiv_t);
    S(lldiv_t);
    return 0;
}
