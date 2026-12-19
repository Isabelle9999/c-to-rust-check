/* surface | main | int main(int argc, char *argv[]) */
/* hand-written: a command-line calculator over floating numbers, driver
   [-f] [-s SCALE] EXPR...; each expression has + - * / and parentheses
   with the usual precedence, parsed by recursive descent, over the
   numbers strtod reads, or with -f strtof, every result then rounded to
   float; a number checks endptr for none and errno, set to 0 before the
   call, for ERANGE, and the bytes left after an expression are an error;
   the scale, read by atof, gives each result times it as well; a result
   prints by %.17g and %a; the first error of an expression, or a result
   that is not a number, is a line on stderr and status 1, and the other
   expressions are still evaluated; a bad scale or no expression gives a
   usage line and status 2 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <float.h>
#include <errno.h>

struct calc {
    const char *p;
    const char *why;
    int single;
};

static double expr(struct calc *c);

static int usage(const char *prog, const char *why) {
    fprintf(stderr, "%s: %s\n", prog, why);
    fprintf(stderr, "usage: %s [-f] [-s SCALE] EXPR...\n", prog);
    return 2;
}

static void skip(struct calc *c) {
    while (*c->p == ' ')
        c->p++;
}

/* the first error stays */
static double fail(struct calc *c, const char *why) {
    if (c->why == NULL)
        c->why = why;
    return 0.0;
}

static double number(struct calc *c) {
    char *end;
    double v;
    errno = 0;
    if (c->single)
        v = strtof(c->p, &end);
    else
        v = strtod(c->p, &end);
    if (end == c->p)
        return fail(c, "no number");
    if (errno == ERANGE)
        return fail(c, "out of range");
    c->p = end;
    return v;
}

static double primary(struct calc *c) {
    double v;
    skip(c);
    if (*c->p != '(')
        return number(c);
    c->p++;
    v = expr(c);
    if (c->why != NULL)
        return 0.0;
    if (*c->p != ')')
        return fail(c, "no closing parenthesis");
    c->p++;
    return v;
}

static double term(struct calc *c) {
    double v = primary(c), r;
    char op;
    for (skip(c); c->why == NULL && (*c->p == '*' || *c->p == '/'); skip(c)) {
        op = *c->p++;
        r = primary(c);
        v = op == '*' ? v * r : v / r;
        if (c->single)
            v = (float)v;
    }
    return v;
}

static double expr(struct calc *c) {
    double v = term(c), r;
    char op;
    while (c->why == NULL && (*c->p == '+' || *c->p == '-')) {
        op = *c->p++;
        r = term(c);
        v = op == '+' ? v + r : v - r;
        if (c->single)
            v = (float)v;
    }
    return v;
}

int main(int argc, char *argv[]) {
    struct calc c;
    double v, scale = 1.0;
    int i, single = 0, scaled = 0, bad = 0;
    for (i = 1; i < argc; i++) {
        if (strcmp(argv[i], "-f") == 0) {
            single = 1;
        } else if (strcmp(argv[i], "-s") == 0 && i + 1 < argc) {
            scale = atof(argv[++i]);
            scaled = 1;
        } else {
            break;
        }
    }
    if (!(scale > 0 && scale <= DBL_MAX))
        return usage(argv[0], "bad scale");
    if (i == argc)
        return usage(argv[0], "no expression");
    for (; i < argc; i++) {
        c.p = argv[i];
        c.why = NULL;
        c.single = single;
        v = expr(&c);
        if (*c.p != '\0')
            fail(&c, "trailing bytes");
        if (c.why != NULL) {
            fprintf(stderr, "%s: '%s': %s at '%s'\n", argv[0], argv[i], c.why, c.p);
            bad = 1;
        } else if (v != v) {
            fprintf(stderr, "%s: '%s': not a number\n", argv[0], argv[i]);
            bad = 1;
        } else {
            printf("%s = %.17g, %a", argv[i], v, v);
            if (scaled)
                printf(", scaled %.17g, %a", v * scale, v * scale);
            putchar('\n');
        }
    }
    return bad;
}
