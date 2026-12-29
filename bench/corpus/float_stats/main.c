/* surface | main | int main(int argc, char *argv[]) */
/* hand-written: the summary a measurement log is checked with, over the
   numbers on stdin, read one at a time by scanf's %lf into a double, or
   with -f by %f into a float; it prints the count, sum, mean, least and
   greatest, with the digits that identify a value of the type read; a bad
   item is reported on stderr with the byte after it, which getchar takes,
   and gives status 1; an item out of the type's range is noted on stderr
   and counted as the infinity, subnormal or zero scanf stores, and a NaN
   is counted apart; infinities of both signs have no sum, which is said
   instead; a bad argument gives a usage line and status 2 */
#include <stdio.h>
#include <string.h>
#include <errno.h>

struct stats {
    int count;
    int nans;
    double sum;
    double least;
    double most;
};

/* scanf's result, the value in *out */
static int read_one(int single, double *out) {
    int r;
    float f = 0;
    if (!single)
        return scanf("%lf", out);
    r = scanf("%f", &f);
    *out = f;
    return r;
}

static void add(struct stats *s, double v) {
    if (v != v) {
        s->nans++;
        return;
    }
    if (s->count == 0 || v < s->least)
        s->least = v;
    if (s->count == 0 || v > s->most)
        s->most = v;
    s->sum += v;
    s->count++;
}

static void bad_item(const char *prog, int item) {
    int c = getchar();
    if (c == EOF)
        fprintf(stderr, "%s: item %d: bad number at the end\n", prog, item);
    else if (c > ' ' && c <= '~')
        fprintf(stderr, "%s: item %d: bad number before '%c'\n", prog, item, c);
    else
        fprintf(stderr, "%s: item %d: bad number before byte %d\n", prog, item, c);
}

static void report(const struct stats *s, int digits) {
    printf("count %d\n", s->count);
    if (s->nans > 0)
        printf("not numbers %d\n", s->nans);
    if (s->count == 0)
        return;
    if (s->sum != s->sum)
        printf("no sum: infinities of both signs\n");
    else
        printf("sum %.*g\nmean %.*g\n", digits, s->sum, digits, s->sum / s->count);
    printf("least %.*g\ngreatest %.*g\n", digits, s->least, digits, s->most);
}

int main(int argc, char *argv[]) {
    struct stats s = {0, 0, 0.0, 0.0, 0.0};
    int single = 0, bad = 0, item, r;
    double v = 0.0;
    if (argc == 2 && strcmp(argv[1], "-f") == 0) {
        single = 1;
    } else if (argc != 1) {
        fprintf(stderr, "%s: bad argument '%s'\n", argv[0], argv[1]);
        fprintf(stderr, "usage: %s [-f] < NUMBERS\n", argv[0]);
        return 2;
    }
    for (item = 1;; item++) {
        errno = 0;
        r = read_one(single, &v);
        if (r == EOF)
            break;
        if (r == 0) {
            bad_item(argv[0], item);
            bad = 1;
            continue;
        }
        if (errno == ERANGE)
            fprintf(stderr, "%s: item %d: out of range, taken as %g\n", argv[0], item, v);
        add(&s, v);
    }
    report(&s, single ? 9 : 17);
    return bad;
}
