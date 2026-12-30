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

/* 7.12.6, 7.12.7, 7.12.9, 7.12.10, 7.12.13 */
float expf(float);
double fabs(double);
float fabsf(float);
double pow(double, double);
double sqrt(double);
float sqrtf(float);
double ceil(double);
float ceilf(float);
double floor(double);
float floorf(float);
double round(double);
float roundf(float);
double trunc(double);
float truncf(float);
double fmod(double, double);
float fmodf(float, float);
double fma(double, double, double);
float fmaf(float, float, float);

#endif
