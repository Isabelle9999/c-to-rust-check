/* surface | main | int main(int argc, char *argv[]) */
/* hand-written: a table of powers, driver BASE FROM TO [STEP]; it raises the
   base to each exponent from FROM to TO, STEP apart, 1 when not given, and
   prints each power by %.17g and %a, a subnormal one marked; errno, set to
   0 before each pow, tells the rows with no plain value: EDOM is a negative
   base to a fraction, which prints no row, and ERANGE a zero base to a
   negative power, an overflow, the result compared with HUGE_VAL of either
   sign, or an underflow to 0; each is a line on stderr and status 1, and
   the other rows still print; a bad number, a step not above 0 or not
   finite, or a range of no or too many rows gives a usage line and
   status 2 */
#include <stdio.h>
#include <stdlib.h>
#include <float.h>
#include <errno.h>
#include <math.h>

#define MAX_ROWS 32

static int usage(const char *prog, const char *why) {
    fprintf(stderr, "%s: %s\n", prog, why);
    fprintf(stderr, "usage: %s BASE FROM TO [STEP]\n", prog);
    return 2;
}

/* 0: not a number to its end, or a NaN */
static int read_num(const char *s, double *out) {
    char *end;
    *out = strtod(s, &end);
    return end != s && *end == '\0' && !isnan(*out);
}

/* what ERANGE means for base to a power of value r */
static const char *range(double base, double r) {
    if (base == 0)
        return "zero to a negative power";
    if (r == HUGE_VAL)
        return "overflow";
    if (r == -HUGE_VAL)
        return "negative overflow";
    return "underflow";
}

/* 1: errno set */
static int row(const char *prog, double base, double y) {
    double r;
    int err;
    errno = 0;
    r = pow(base, y);
    err = errno;
    if (err == EDOM) {
        fprintf(stderr, "%s: %.17g ^ %g: no real value\n", prog, base, y);
        return 1;
    }
    printf("%.17g ^ %-6g = %.17g %a", base, y, r, r);
    if (r != 0 && fabs(r) < DBL_MIN)
        printf(" subnormal");
    putchar('\n');
    if (err == ERANGE) {
        fprintf(stderr, "%s: %.17g ^ %g: %s\n", prog, base, y, range(base, r));
        return 1;
    }
    return 0;
}

int main(int argc, char *argv[]) {
    double base, from, to, step = 1.0, last;
    int i, bad = 0;
    if (argc != 4 && argc != 5)
        return usage(argv[0], "three or four numbers expected");
    if (!read_num(argv[1], &base) || !read_num(argv[2], &from) ||
        !read_num(argv[3], &to) || (argc == 5 && !read_num(argv[4], &step)))
        return usage(argv[0], "bad number");
    if (step <= 0 || !isfinite(step))
        return usage(argv[0], "bad step");
    last = floor((to - from) / step);
    if (!(last >= 0 && last < MAX_ROWS))
        return usage(argv[0], "bad range");
    for (i = 0; i <= (int)last; i++) {
        if (row(argv[0], base, from + i * step))
            bad = 1;
    }
    return bad;
}
