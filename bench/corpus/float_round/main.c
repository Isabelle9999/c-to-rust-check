/* surface | main | int main(int argc, char *argv[]) */
/* hand-written: the ways to make a number whole, side by side, driver
   [-m MODULUS] NUMBER...; each number, read by strtod, prints with a class
   word that isnan, isinf and signbit choose, then its floor, ceil, trunc
   and round, the fraction trunc leaves when isfinite allows one, and with
   -m its fmod by the modulus, each by %.17g and %a; a NaN prints as
   its word alone; an fmod with no value, by zero or of an infinity, told by
   EDOM in errno, set to 0 before the call, and a bad number are a line on
   stderr and status 1, and the other numbers still print; a bad modulus or
   no number gives a usage line and status 2 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <errno.h>
#include <math.h>

static int usage(const char *prog, const char *why) {
    fprintf(stderr, "%s: %s\n", prog, why);
    fprintf(stderr, "usage: %s [-m MODULUS] NUMBER...\n", prog);
    return 2;
}

/* 0: not a number to its end */
static int read_num(const char *s, double *out) {
    char *end;
    *out = strtod(s, &end);
    return end != s && *end == '\0';
}

static const char *word(double v) {
    if (isnan(v))
        return "not a number";
    if (isinf(v))
        return signbit(v) ? "minus infinity" : "infinity";
    if (v == 0)
        return signbit(v) ? "minus zero" : "zero";
    return signbit(v) ? "negative" : "positive";
}

static void show(const char *name, double v) {
    printf("  %-8s %.17g %a\n", name, v, v);
}

static void whole(double v) {
    show("floor", floor(v));
    show("ceil", ceil(v));
    show("trunc", trunc(v));
    show("round", round(v));
    if (isfinite(v))
        show("fraction", v - trunc(v));
}

int main(int argc, char *argv[]) {
    double v, r, mod = 0.0;
    int i = 1, has_mod = 0, bad = 0;
    if (argc > 2 && strcmp(argv[1], "-m") == 0) {
        if (!read_num(argv[2], &mod) || isnan(mod))
            return usage(argv[0], "bad modulus");
        has_mod = 1;
        i = 3;
    }
    if (i == argc)
        return usage(argv[0], "no number");
    for (; i < argc; i++) {
        if (!read_num(argv[i], &v)) {
            fprintf(stderr, "%s: '%s': bad number\n", argv[0], argv[i]);
            bad = 1;
            continue;
        }
        printf("%s: %s\n", argv[i], word(v));
        if (isnan(v))
            continue;
        whole(v);
        if (!has_mod)
            continue;
        errno = 0;
        r = fmod(v, mod);
        if (errno == EDOM) {
            fprintf(stderr, "%s: '%s': no remainder by %g\n", argv[0], argv[i], mod);
            bad = 1;
        } else {
            show("fmod", r);
        }
    }
    return bad;
}
