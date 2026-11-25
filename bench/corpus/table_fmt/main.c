/* surface | main | int main(int argc, char *argv[]) */
/* hand-written: a column formatter of the kind a report tool has,
   printing its numeric arguments as a table with printf; options first,
   a column width and a flag adding octal and hex columns, then the
   numbers, each read with a digit reader of its own into an array it
   allocates and frees; each row aligns, signs, pads and cuts its cells,
   and a totals line builds its cells with snprintf, cut to the width,
   and sprintf; a bad argument gives a usage line on stderr and status 1 */
#include <stdio.h>
#include <stdlib.h>
#include <stddef.h>
#include <stdint.h>

#define MAX_NUMS 16
#define MAX_WIDTH 12
#define MAX_DIGITS 8

static const char *const kinds[] = {"neg", "zero", "pos"};

/* 0: not a number */
static int read_num(const char *s, int *out) {
    int neg = 0, n = 0, k = 0;
    if (*s == '-') {
        neg = 1;
        s++;
    }
    for (; *s != '\0'; s++, k++) {
        if (*s < '0' || *s > '9' || k == MAX_DIGITS)
            return 0;
        n = n * 10 + (*s - '0');
    }
    if (k == 0)
        return 0;
    *out = neg ? -n : n;
    return 1;
}

static signed char digits(int v) {
    signed char d = 1;
    for (; v >= 10 || v <= -10; v /= 10)
        d++;
    return d;
}

static int usage(const char *prog) {
    fprintf(stderr, "usage: %s [-w WIDTH] [-x] NUM...\n", prog);
    return 1;
}

static void row(size_t no, int v, const char *text, int width, int hex) {
    short sg = (short)(v < 0 ? -1 : v > 0);
    printf("%2zu %-*s|%*d|%+10d|% 10d|%05d|%.3d|%4.0d|%-4.4s|%hhd|%hd", no,
           width, kinds[sg + 1], width, v, v, v, v, v, v / 1000, text,
           digits(v), sg);
    if (hex)
        printf("|%#o|%#x|%#X", (unsigned)v, (unsigned)v, (unsigned)v);
    putchar('\n');
}

int main(int argc, char *argv[]) {
    int width = 6, hex = 0, i, lo, len;
    int *vals, *pmax;
    long sum = 0;
    long long sq = 0;
    size_t n, k;
    char cell[16], range[24];
    for (i = 1; i < argc; i++) {
        const char *a = argv[i];
        if (a[0] != '-' || (a[1] >= '0' && a[1] <= '9'))
            break;
        if (a[1] == 'x' && a[2] == '\0')
            hex = 1;
        else if (a[1] == 'w' && a[2] == '\0' && i + 1 < argc &&
                 read_num(argv[i + 1], &width) && width >= 1 && width <= MAX_WIDTH)
            i++;
        else
            return usage(argv[0]);
    }
    if (i == argc || argc - i > MAX_NUMS)
        return usage(argv[0]);
    n = (size_t)(argc - i);
    vals = malloc(n * sizeof *vals);
    if (vals == NULL)
        return 1;
    for (k = 0; k < n; k++) {
        if (!read_num(argv[i + k], &vals[k])) {
            fprintf(stderr, "%s: bad number '%s'\n", argv[0], argv[i + k]);
            free(vals);
            return usage(argv[0]);
        }
    }
    printf("%2s %-*s|%*s|%10s|%10s|%5s|%3s|%4s|%-4s|%s|%s", "no", width, "kind",
           width, "value", "signed", "spaced", "zeros", "pre", "kilo", "text",
           "dg", "sg");
    if (hex)
        printf("|oct|hex|HEX");
    putchar('\n');
    lo = vals[0];
    pmax = vals;
    for (k = 0; k < n; k++) {
        row(k + 1, vals[k], argv[i + k], width, hex);
        sum += vals[k];
        sq += (long long)vals[k] * vals[k];
        if (vals[k] < lo)
            lo = vals[k];
        if (vals[k] > *pmax)
            pmax = &vals[k];
    }
    sprintf(range, "%d..%d", lo, *pmax);
    len = snprintf(cell, (size_t)width + 1, "%ld", sum);
    if (len > width)
        cell[width - 1] = '*';
    printf("count %zu, sum %*s (%d digits), squares %lld\n", n, width, cell, len, sq);
    printf("range %-*s max at %td, spread %jd\n", width, range, pmax - vals,
           (intmax_t)*pmax - lo);
    free(vals);
    return 0;
}
