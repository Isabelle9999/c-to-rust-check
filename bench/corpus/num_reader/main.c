/* surface | main | int main(int argc, char *argv[]) */
/* hand-written: a reader of numbers from stdin of the kind a statistics
   tool starts with; each argument is a mode flag naming the scanf
   conversion of one column, the columns taken in turn, %d with none,
   kept in an array it allocates and frees; it calls scanf in a loop and
   checks every return: EOF ends the loop, and a 0 is reported on stderr
   and its bad byte skipped with getchar before the same column is read
   again; it prints the count, sum, minimum and maximum, and gives status
   1 when any input was bad and 2 for a bad flag */
#include <stdio.h>
#include <stdlib.h>
#include <stddef.h>
#include <stdint.h>

#define NMODES 12

static const char *const modes[NMODES] = {
    "-d", "-i", "-u", "-o", "-x", "-hhd", "-hd", "-ld", "-lld", "-zu", "-td", "-jd"};

static int same(const char *a, const char *b) {
    while (*a != '\0' && *a == *b) {
        a++;
        b++;
    }
    return *a == *b;
}

/* scanf's result, the value in *out */
static int read_one(int mode, long long *out) {
    int r = 0, d = 0;
    unsigned u = 0;
    signed char hh = 0;
    short h = 0;
    long l = 0;
    long long ll = 0;
    size_t z = 0;
    ptrdiff_t t = 0;
    intmax_t j = 0;
    switch (mode) {
    case 0:
        r = scanf("%d", &d);
        *out = d;
        break;
    case 1:
        r = scanf("%i", &d);
        *out = d;
        break;
    case 2:
        r = scanf("%u", &u);
        *out = u;
        break;
    case 3:
        r = scanf("%o", &u);
        *out = u;
        break;
    case 4:
        r = scanf("%x", &u);
        *out = u;
        break;
    case 5:
        r = scanf("%hhd", &hh);
        *out = hh;
        break;
    case 6:
        r = scanf("%hd", &h);
        *out = h;
        break;
    case 7:
        r = scanf("%ld", &l);
        *out = l;
        break;
    case 8:
        r = scanf("%lld", &ll);
        *out = ll;
        break;
    case 9:
        r = scanf("%zu", &z);
        *out = (long long)z;
        break;
    case 10:
        r = scanf("%td", &t);
        *out = t;
        break;
    default:
        r = scanf("%jd", &j);
        *out = j;
        break;
    }
    return r;
}

int main(int argc, char *argv[]) {
    int *cols;
    int ncols = 0, col = 0, bad = 0, i, m, r, c;
    size_t count = 0;
    long long v, sum = 0, lo = 0, hi = 0;
    cols = malloc((size_t)argc * sizeof *cols);
    if (cols == NULL)
        return 2;
    for (i = 1; i < argc; i++) {
        for (m = 0; m < NMODES && !same(argv[i], modes[m]); m++)
            ;
        if (m == NMODES) {
            fprintf(stderr, "%s: bad flag '%s'\n", argv[0], argv[i]);
            fprintf(stderr, "usage: %s [-d|-i|-u|-o|-x|-hhd|-hd|-ld|-lld|-zu|-td|-jd]...\n",
                    argv[0]);
            free(cols);
            return 2;
        }
        cols[ncols++] = m;
    }
    if (ncols == 0)
        cols[ncols++] = 0;
    while ((r = read_one(cols[col], &v)) != EOF) {
        if (r == 0) {
            c = getchar();
            fprintf(stderr, "%s: number %zu: bad input '%c'\n", argv[0], count + 1, c);
            bad = 1;
            continue;
        }
        if (count == 0 || v < lo)
            lo = v;
        if (count == 0 || v > hi)
            hi = v;
        sum += v;
        count++;
        col = (col + 1) % ncols;
    }
    free(cols);
    printf("count %zu\n", count);
    if (count > 0)
        printf("sum %lld\nmin %lld\nmax %lld\n", sum, lo, hi);
    return bad;
}
