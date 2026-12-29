/* part of this repository, under its MIT license */
#ifndef __math_h
#define __math_h

/* 7.12p3 to p5 */
#define HUGE_VAL (__builtin_huge_val())
#define INFINITY (__builtin_inff())
#define NAN (__builtin_nanf(""))

/* 7.12.3 */
#define isfinite(x) __builtin_isfinite(x)
#define isinf(x) __builtin_isinf_sign(x)
#define isnan(x) __builtin_isnan(x)
#define signbit(x) __builtin_signbit(x)

/* 7.12.7, 7.12.9, 7.12.10, 7.12.13 */
double fabs(double);
double pow(double, double);
double sqrt(double);
double ceil(double);
double floor(double);
double round(double);
double trunc(double);
double fmod(double, double);
double fma(double, double, double);

#endif
