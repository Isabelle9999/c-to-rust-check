/* strtod, strtof and atof (C11 7.22.1.3, 7.22.1.1), run by runStrtod:
   c prints one of them on s, f's cases from 10 undefined */
#include <errno.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

/* the bits, the end's offset, errno */
int c(int op, const char *s) {
    char *e = (char *)s;
    unsigned long long u = 0;
    errno = 0;
    if (op == 1) {
        float x = strtof(s, &e);
        unsigned b;
        memcpy(&b, &x, sizeof b);
        u = b;
    } else {
        double x = op ? atof(s) : strtod(s, &e);
        memcpy(&u, &x, sizeof u);
    }
    int n = errno;
    return printf("%016llx %d %d\n", u, (int)(e - s), n);
}

int f(int k) {
    /* errno as found */
    if (k == 0) {
        errno = 5;
        strtod("0x1p-1074", 0);
        int a = errno;
        errno = 7;
        strtof("", 0);
        return a * 100 + errno;
    }
    /* through pointers */
    if (k == 1) {
        double (*p)(const char *) = atof;
        return (int)(p(" 2.5x") * 100);
    }
    if (k == 2) {
        double (*p)(const char *, char **) = strtod;
        float (*q)(const char *, char **) = strtof;
        char *e;
        double d = p("1.25e1,", &e);
        return (int)(d * 100) + (int)q("0x.8p3", 0) + (*e == ',');
    }
    /* a const char * end through a cast */
    if (k == 3) {
        const char *s = " 42.5 x", *e = s;
        double d = strtod(s, (char **)&e);
        int r = (int)(d * 10) * 10 + (int)(e - s);
        strtof(s + 5, (char **)&e);
        return r * 10 + (int)(e - s);
    }
    /* an end in allocated storage, read as it was stored */
    if (k == 4) {
        char **p = malloc(sizeof *p);
        if (!p)
            return -1;
        strtod("1.5x", p);
        int r = **p;
        free(p);
        return r;
    }
    /* a write through the end */
    if (k == 5) {
        char a[] = "1e5z", *e;
        strtod(a, &e);
        *e = 'y';
        return a[3] * 10 + (e == a + 3);
    }
    /* a parsing loop */
    if (k == 6) {
        const char *s = "1, 2.5,0x10,-3e1,.5,";
        double t = 0;
        char *e;
        int n = 0;
        while (*s) {
            t += strtod(s, &e);
            if (*e != ',')
                return -1;
            s = e + 1;
            n++;
        }
        return (int)(t * 10) * 10 + n;
    }
    /* undefined */
    if (k == 10) return (int)strtod(0, 0);
    if (k == 11) return (int)strtof(0, 0);
    if (k == 12) return (int)atof(0);
    if (k == 13) { char a[2] = {'1', '2'}; return (int)strtod(a, 0); }
    if (k == 14) { char a[2] = {' ', ' '}; return (int)atof(a); }
    /* allocated storage holding a char *, read as a long */
    if (k == 15) {
        long *p = malloc(sizeof *p);
        if (!p)
            return -1;
        strtod("1", (char **)p);
        return *p != 0;
    }
    /* a byte never written */
    if (k == 16) { char a[4]; a[0] = '1'; return (int)strtod(a, 0); }
    /* unterminated, read to the null whatever follows the item */
    if (k == 17) { char a[2] = {'1', ' '}; return (int)strtod(a, 0); }
    if (k == 18) { char a[4] = {'1', 'x', 'y', 'z'}; return (int)strtof(a, 0); }
    if (k == 19) { char a[3] = {' ', '1', ','}; return (int)atof(a); }
    return -2;
}
