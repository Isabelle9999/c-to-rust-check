/* part of this repository, under its MIT license */
#include <stdlib.h>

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
