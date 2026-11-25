/* surface | main | int main(int argc, char *argv[]) */
/* hand-written: a number checker of the kind a command-line tool runs on
   its numeric arguments, driver [-b BASE] [-g GROUP] [-u] [-l] NUM...;
   the base comes from atoi and the group from atol, or atoll with -l, and
   each number goes through strtol, strtoll with -l, strtoul with -u or
   strtoull with both, errno set to 0 before each call; it checks endptr
   for no digits and for trailing bytes and errno for ERANGE, each a line
   on stderr and status 1; it prints each signed number's magnitude and
   its quotient and remainder by the group, by abs and div when both fit
   in an int, else by labs and ldiv, and by llabs and lldiv with -l, and
   each unsigned one in decimal and hex with / and %; a bad flag, base or
   group or no number gives a usage line and status 2 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <limits.h>
#include <errno.h>

static int usage(const char *prog, const char *why) {
    fprintf(stderr, "%s: %s\n", prog, why);
    fprintf(stderr, "usage: %s [-b BASE] [-g GROUP] [-u] [-l] NUM...\n", prog);
    return 2;
}

/* 0 when the conversion read the whole string in range */
static int check(const char *prog, const char *s, const char *end, int e) {
    if (end == s) {
        fprintf(stderr, "%s: '%s': no digits\n", prog, s);
        return 1;
    }
    if (*end != '\0') {
        fprintf(stderr, "%s: '%s': trailing bytes '%s'\n", prog, s, end);
        return 1;
    }
    if (e == ERANGE) {
        fprintf(stderr, "%s: '%s': out of range\n", prog, s);
        return 1;
    }
    return 0;
}

int main(int argc, char *argv[]) {
    int base = 10, uns = 0, wide = 0, bad = 0, i;
    const char *group = "10";
    long g;
    long long gl;
    char *end;
    long v;
    long long vl;
    unsigned long u;
    unsigned long long ul;
    div_t d;
    ldiv_t ld;
    lldiv_t lld;
    for (i = 1; i < argc; i++) {
        if (strcmp(argv[i], "-u") == 0)
            uns = 1;
        else if (strcmp(argv[i], "-l") == 0)
            wide = 1;
        else if (strcmp(argv[i], "-b") == 0 && i + 1 < argc)
            base = atoi(argv[++i]);
        else if (strcmp(argv[i], "-g") == 0 && i + 1 < argc)
            group = argv[++i];
        else if (argv[i][0] == '-' && argv[i][1] >= 'a' && argv[i][1] <= 'z')
            return usage(argv[0], "bad flag");
        else
            break;
    }
    if (base != 0 && (base < 2 || base > 36))
        return usage(argv[0], "bad base");
    g = atol(group);
    gl = atoll(group);
    if (g <= 0)
        return usage(argv[0], "bad group");
    if (i == argc)
        return usage(argv[0], "no number");
    for (; i < argc; i++) {
        errno = 0;
        if (uns && wide) {
            ul = strtoull(argv[i], &end, base);
            if (check(argv[0], argv[i], end, errno)) {
                bad = 1;
                continue;
            }
            printf("%s: %llu 0x%llx, %llu groups and %llu\n", argv[i], ul, ul,
                   ul / (unsigned long long)gl, ul % (unsigned long long)gl);
        } else if (uns) {
            u = strtoul(argv[i], &end, base);
            if (check(argv[0], argv[i], end, errno)) {
                bad = 1;
                continue;
            }
            printf("%s: %lu 0x%lx, %lu groups and %lu\n", argv[i], u, u,
                   u / (unsigned long)g, u % (unsigned long)g);
        } else if (wide) {
            vl = strtoll(argv[i], &end, base);
            if (check(argv[0], argv[i], end, errno)) {
                bad = 1;
                continue;
            }
            lld = lldiv(vl, gl);
            printf("%s: %lld, size %lld, %lld groups and %lld\n", argv[i], vl, llabs(vl),
                   lld.quot, lld.rem);
        } else {
            v = strtol(argv[i], &end, base);
            if (check(argv[0], argv[i], end, errno)) {
                bad = 1;
                continue;
            }
            if (v >= -INT_MAX && v <= INT_MAX && g <= INT_MAX) {
                d = div((int)v, (int)g);
                printf("%s: %ld, size %d, %d groups and %d\n", argv[i], v, abs((int)v),
                       d.quot, d.rem);
            } else {
                ld = ldiv(v, g);
                printf("%s: %ld, size %ld, %ld groups and %ld\n", argv[i], v, labs(v),
                       ld.quot, ld.rem);
            }
        }
    }
    return bad;
}
