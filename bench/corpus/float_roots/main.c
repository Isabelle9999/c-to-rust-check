/* surface | main | int main(void) */
/* hand-written: a solver of quadratics, each line of stdin, up to 127 bytes,
   the coefficients of a x^2 + b x + c; it prints the discriminant with the
   rounding error of each product added back by fma, and the one plain
   products give when it differs; sqrt tells a negative one by EDOM in
   errno, set to 0 before the call; the greater root in magnitude comes
   first, from a sum of two terms of one sign, and the other from the
   product of the two; each root prints by %.17g and %a with the size of a
   Newton step from it, by fabs, and whether that is past a few last places;
   a zero a gives a line's root; a malformed line, a coefficient that is not
   finite and an overflow are a line on stderr and status 1, and the other
   lines are still solved */
#include <stdio.h>
#include <errno.h>
#include <float.h>
#include <math.h>

struct quad {
    double a;
    double b;
    double c;
};

static int fail(int line, const char *why) {
    fprintf(stderr, "line %d: %s\n", line, why);
    return 1;
}

/* b^2 - 4ac */
static double disc(const struct quad *q) {
    double w = 4 * q->a * q->c;
    double e = fma(-4 * q->a, q->c, w);
    double f = fma(q->b, q->b, -w);
    return f + e;
}

static int root(int line, const struct quad *q, double x) {
    double value, slope, step;
    if (!isfinite(x))
        return fail(line, "root out of range");
    value = fma(fma(q->a, x, q->b), x, q->c);
    slope = fma(2 * q->a, x, q->b);
    step = fabs(value / slope);
    printf("  x = %.17g %a", x, x);
    if (!isfinite(step))
        printf(", no step\n");
    else if (step <= 4 * DBL_EPSILON * fabs(x))
        printf(", step %a\n", step);
    else
        printf(", step %a, not settled\n", step);
    return 0;
}

static int linear(int line, const struct quad *q) {
    if (q->b == 0) {
        printf("  %s\n", q->c == 0 ? "every x" : "no x");
        return 0;
    }
    printf("  linear\n");
    return root(line, q, -q->c / q->b);
}

static int solve(int line, const struct quad *q) {
    double d, plain, s, t;
    int bad;
    if (!isfinite(q->a) || !isfinite(q->b) || !isfinite(q->c))
        return fail(line, "coefficient not finite");
    printf("line %d: %.17g %.17g %.17g\n", line, q->a, q->b, q->c);
    if (q->a == 0)
        return linear(line, q);
    d = disc(q);
    if (!isfinite(d))
        return fail(line, "discriminant overflows");
    printf("  discriminant %.17g %a\n", d, d);
    plain = q->b * q->b - 4 * q->a * q->c;
    if (plain != d)
        printf("  by plain products %.17g %a\n", plain, plain);
    errno = 0;
    s = sqrt(d);
    if (errno == EDOM) {
        printf("  no real root\n");
        return 0;
    }
    if (s == 0)
        return root(line, q, -q->b / (2 * q->a));
    t = -(q->b + (signbit(q->b) ? -s : s)) / 2;
    bad = root(line, q, t / q->a);
    return root(line, q, q->c / t) || bad;
}

int main(void) {
    char buf[128], extra;
    struct quad q;
    int line, bad = 0;
    for (line = 1; fgets(buf, sizeof buf, stdin) != NULL; line++) {
        if (sscanf(buf, "%lf %lf %lf %c", &q.a, &q.b, &q.c, &extra) != 3)
            bad = fail(line, "three numbers expected");
        else if (solve(line, &q))
            bad = 1;
    }
    return bad;
}
