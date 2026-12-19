/* scanf's floating conversions (C11 7.21.6.2p9-p12), run by runFltScanf:
   c makes one conversion of stdin, or of s by sscanf, f's cases from 10
   undefined */
#include <errno.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

/* conversion l into a float and a double, by each of the three */
#define EACH(k, l)                                   \
    if (op == k) n = scanf("%" l, &x);               \
    if (op == k + 1) n = scanf("%l" l, &y);          \
    if (op == k + 2) n = fscanf(in, "%" l, &x);      \
    if (op == k + 3) n = fscanf(in, "%l" l, &y);     \
    if (op == k + 4) n = sscanf(s, "%" l, &x);       \
    if (op == k + 5) n = sscanf(s, "%l" l, &y)

/* under width w */
#define WIDE(w)                                      \
    if (op == 100 + w) n = scanf("%" #w "f", &x);    \
    if (op == 110 + w) n = scanf("%" #w "lf", &y)

/* directives after an item, errno 5 before them, by sscanf and by scanf */
#define AFTER(k, ...)                                \
    if (op == 200 + 2 * k) n = sscanf(s, __VA_ARGS__); \
    if (op == 201 + 2 * k) n = scanf(__VA_ARGS__)

/* the result, both objects' bits, errno, the bytes left */
int c(int op, const char *s) {
    FILE *in = stdin;
    float x = -1;
    double y = -1;
    unsigned a;
    unsigned long long b;
    int n = -2, k;
    int d[2];
    char w[64];
    errno = 0;
    EACH(0, "f");
    EACH(6, "F");
    EACH(12, "e");
    EACH(18, "E");
    EACH(24, "g");
    EACH(30, "G");
    EACH(36, "a");
    EACH(42, "A");
    WIDE(1);
    WIDE(2);
    WIDE(3);
    WIDE(4);
    WIDE(5);
    WIDE(6);
    WIDE(7);
    WIDE(8);
    if (op >= 200)
        errno = 5;
    AFTER(0, "%lf%c", &y, w);
    AFTER(1, "%lf ", &y);
    AFTER(2, "%5lf%c", &y, w);
    AFTER(3, "%lf%s", &y, w);
    AFTER(4, "%lf%5s%c", &y, w, w + 8);
    AFTER(5, "%lf%[e1 ]%c", &y, w, w + 63);
    AFTER(6, "%lf%%", &y);
    AFTER(7, "%lfx", &y);
    AFTER(8, "%lf x", &y);
    AFTER(9, "%lf %c", &y, w);
    AFTER(10, "%lf%f%c", &y, &x, w);
    AFTER(11, "%2c%c", w, w + 2);
    AFTER(12, "%lf%d", &y, d);
    AFTER(13, "%5lf%d", &y, d);
    AFTER(14, "%d%d", d, d + 1);
    AFTER(15, "%1d%c", d, w);
    k = errno;
    memcpy(&a, &x, sizeof a);
    memcpy(&b, &y, sizeof b);
    printf("%d %08x %016llx %d [", n, a, b, k);
    while ((k = getchar()) != EOF)
        putchar(k);
    return printf("]\n");
}

struct pt { int n; float x; double y[2]; };

int f(int k) {
    float x = 0;
    double y = 0;
    int n = 0;
    /* numbers to the end of stdin */
    if (k == 0) {
        double t = 0;
        while ((k = scanf("%lf", &y)) == 1) {
            t += y;
            n++;
        }
        return (int)(t * 10) * 100 + n * 10 + (k == EOF);
    }
    /* a failure after one assignment, and after the end */
    if (k == 1) {
        n = scanf("%lf%f", &y, &x);
        n = n * 10 + (getchar() == 'x');
        return n * 10 + sscanf("2.5 ", "%lf%f", &y, &x);
    }
    /* beside other conversions, white space and ordinary bytes */
    if (k == 2) {
        char w[8];
        n = sscanf("7kg 1.5,-2.5e1 ab .5%", "%dkg %f ,%lg%7s%a%%", &k, &x, &y, w, &x);
        return n * 10000 + k * 1000 + (int)(x * 10) + (int)y + w[1];
    }
    /* into members and elements */
    if (k == 3) {
        struct pt p = {0, 0, {0, 0}};
        n = sscanf("1 2 3 4", "%d%f%lf%lf", &p.n, &p.x, p.y, &p.y[1]);
        return n * 10000 + p.n * 1000 + (int)(p.x * 100 + p.y[0] * 10 + p.y[1]);
    }
    /* errno as found, then set by either of two */
    if (k == 4) {
        errno = 5;
        n = sscanf("0x1p-1074 1x", "%lf%f", &y, &x);
        n = n * 10 + errno;
        n = n * 100 + sscanf("1e99 1", "%f%lf", &x, &y);
        return n + errno;
    }
    /* allocated storage takes the type stored */
    if (k == 5) {
        double *p = malloc(2 * sizeof *p);
        if (!p)
            return -1;
        n = sscanf("1.5 2.5", "%lf%lf", p, p + 1);
        n = n * 100 + (int)((p[0] + p[1]) * 10);
        free(p);
        return n;
    }
    /* undefined */
    if (k == 10) { float *z = 0; return sscanf("1", "%f", z); }
    if (k == 11) { double *z = 0; return scanf("%lf", z); }
    if (k == 12) { float a[2]; return sscanf("1 2 3", "%f%f%f", a, a + 1, a + 2); }
    if (k == 13) { double a[1]; return scanf("%le", a + 1); }
    /* an object of another type: gcc's bytes, a trap in detection mode */
    if (k == 14) { long l = 0; n = sscanf("1.5", "%lf", (double *)&l); return n * 10 + (l == 0x3ff8000000000000); }
    if (k == 15) { int i = 0; n = sscanf("1.5", "%f", (float *)&i); return n * 10 + (i == 0x3fc00000); }
    if (k == 16) { n = sscanf("1.5", "%f", (float *)&y); return n * 10 + (y != 0); }
    /* allocated storage holding a double, read as a long */
    if (k == 17) {
        long *p = malloc(sizeof *p);
        if (!p)
            return -1;
        *p = 0;
        n = sscanf("1.5", "%lf", (double *)p);
        n = n * 10 + (*p == 0x3ff8000000000000);
        free(p);
        return n;
    }
    return -2;
}
