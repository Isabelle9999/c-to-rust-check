/* surface | main | int main(int argc, char *argv[]) */
/* hand-written: a row smoothed by a bell-shaped kernel, driver SIZE RADIUS
   with up to 64 floats on stdin; the kernel has SIZE weights, each expf of
   minus half the square of its distance from the middle over RADIUS, the
   distances halves when SIZE is even; a RADIUS below 0 turns the bell over,
   its weights growing outward; each weight prints with its bits, read
   through a union, the weights are divided by their sum, and each number of
   the row prints as the weighted sum about it, the row's ends repeated; every
   float prints by %.9g and %a; ERANGE from expf, errno set to 0 before the
   call, is a line on stderr, an underflow's weight kept and an overflow
   ending the run with status 3; a number that is bad or not finite, too many
   of them or none give a line and status 1, a bad SIZE or RADIUS a usage
   line and status 2; a kernel with no weight at all, an even one far too
   narrow, aborts */
#include <stdio.h>
#include <stdlib.h>
#include <errno.h>
#include <math.h>

#define MAX_ROW 64
#define MAX_SIZE 15

static int usage(const char *prog, const char *why) {
    fprintf(stderr, "%s: %s\n", prog, why);
    fprintf(stderr, "usage: %s SIZE RADIUS < NUMBERS\n", prog);
    return 2;
}

/* the count, or -1 after a line on stderr */
static int read_row(const char *prog, float row[MAX_ROW]) {
    int n = 0, r;
    float v = 0;
    while ((r = scanf("%f", &v)) != EOF) {
        if (r != 1 || !isfinite(v)) {
            fprintf(stderr, "%s: number %d: bad or not finite\n", prog, n + 1);
            return -1;
        }
        if (n == MAX_ROW) {
            fprintf(stderr, "%s: more than %d numbers\n", prog, MAX_ROW);
            return -1;
        }
        row[n++] = v;
    }
    if (n == 0) {
        fprintf(stderr, "%s: no numbers\n", prog);
        return -1;
    }
    return n;
}

/* the weights, not yet divided; their sum, infinite after an overflow */
static float fill(const char *prog, float kernel[], int size, float radius) {
    float sum = 0;
    for (int i = 0; i < size; i++) {
        float x = ((float)i - (float)(size - 1) / 2.0f) / radius;
        float power = x * x / 2.0f;
        if (radius > 0)
            power = -power;
        errno = 0;
        float w = expf(power);
        if (errno == ERANGE)
            fprintf(stderr, "%s: weight %d: expf(%.9g) %s\n", prog, i, power,
                    isinf(w) ? "overflows" : "underflows");
        {
            union {
                float f;
                unsigned int u;
            } bits;
            bits.f = w;
            printf("weight %d: expf(%.9g) = %.9g %a %08x\n", i, power, w, w, bits.u);
        }
        kernel[i] = w;
        sum += w;
    }
    return sum;
}

static float smooth(const float row[], int n, const float kernel[], int size, int at) {
    float sum = 0;
    for (int i = 0; i < size; i++) {
        int j = at + i - size / 2;
        if (j < 0)
            j = 0;
        if (j >= n)
            j = n - 1;
        sum += kernel[i] * row[j];
    }
    return sum;
}

int main(int argc, char *argv[]) {
    float row[MAX_ROW], kernel[MAX_SIZE], radius, sum;
    char *end;
    long size;
    int n;
    if (argc != 3)
        return usage(argv[0], "two arguments expected");
    size = strtol(argv[1], &end, 10);
    if (end == argv[1] || *end != '\0' || size < 1 || size > MAX_SIZE)
        return usage(argv[0], "bad size");
    radius = strtof(argv[2], &end);
    if (end == argv[2] || *end != '\0' || isnan(radius) || radius == 0)
        return usage(argv[0], "bad radius");
    n = read_row(argv[0], row);
    if (n < 0)
        return 1;
    sum = fill(argv[0], kernel, (int)size, radius);
    if (isinf(sum)) {
        fprintf(stderr, "%s: the weights have no finite sum\n", argv[0]);
        return 3;
    }
    if (!(sum > 0)) {
        fprintf(stderr, "%s: no weight\n", argv[0]);
        abort();
    }
    printf("sum %.9g %a\n", sum, sum);
    for (int i = 0; i < size; i++)
        kernel[i] /= sum;
    for (int i = 0; i < n; i++) {
        float v = smooth(row, n, kernel, (int)size, i);
        printf("%.9g -> %.9g %a\n", row[i], v, v);
    }
    return 0;
}
