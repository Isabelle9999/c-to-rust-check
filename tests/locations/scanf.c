/* C11 7.21.6.2: scanf, fscanf and sscanf; each case of f reads its stdin
   or its string, then returns a value combining its results */
#include <stdio.h>
#include <stddef.h>
#include <stdint.h>

int f(int k) {
    char s[16] = "zzzzzzz";
    char t[16] = "";
    char w[16] = "";
    char c = 0;
    int v[5] = {0, 0, 0, 0, 0};
    unsigned x[4] = {0, 0, 0, 0};
    int n = 0;
    /* each integer conversion, with widths */
    if (k == 0) {
        n = scanf("%d%i%u%o%x%X%3d", &v[0], &v[1], &x[0], &x[1], &x[2], &x[3], &v[2]);
        return n * 100000 + v[0] + v[1] + (int)(x[0] + x[1] + x[2] + x[3]) + v[2] * 10 + getchar();
    }
    if (k == 1) {
        n = scanf("%2d%1x%2i%2u%2o%3X", &v[0], &x[0], &v[1], &x[1], &x[2], &x[3]);
        return n * 100000 + v[0] * 1000 + (int)(x[0] * 100 + x[1] + x[2] + x[3]) + v[1] * 10 + getchar();
    }
    /* c, s, [ and %, with widths */
    if (k == 2) {
        n = scanf("%c%2c %3s%c%[0-9]%%%c", &c, s, t, &s[4], w, &s[5]);
        printf("[%c|%s|%s|%s]", c, s, t, w);
        return n * 1000 + getchar();
    }
    if (k == 3) {
        n = scanf("%3s%2[a-z]%s", s, t, w);
        printf("[%s|%s|%s]", s, t, w);
        return n * 1000 + getchar();
    }
    /* each length, into an object of its type */
    if (k == 4) {
        signed char hh = 0;
        unsigned char hu = 0;
        short h = 0;
        unsigned short us = 0;
        long l = 0;
        long long ll = 0;
        unsigned long long ull = 0;
        size_t z = 0;
        ptrdiff_t pt = 0;
        intmax_t j = 0;
        uintmax_t uj = 0;
        n = sscanf("-5 ff -300 65535 -9000000000 9223372036854775807 18446744073709551615 "
                   "4000000000 -7 -123456789012 777",
                   "%hhd%hhx%hd%hu%ld%lld%llu%zu%td%jd%jo",
                   &hh, &hu, &h, &us, &l, &ll, &ull, &z, &pt, &j, &uj);
        printf("%hhd %hhu %hd %hu %ld %lld %llu %zu %td %jd %ju\n", hh, hu, h, us, l, ll, ull, z, pt, j, uj);
        return n;
    }
    /* i's three bases */
    if (k == 5) {
        n = sscanf("0x1F 017 19 -0X10 08", "%i%i%i%i%i%c", &v[0], &v[1], &v[2], &v[3], &v[4], &c);
        return n * 100000 + v[0] * 1000 + v[1] * 100 + v[2] + v[3] * 10 + v[4] + c;
    }
    /* white space directives and ordinary bytes */
    if (k == 6) {
        n = scanf("key =%d ,%d;", &v[0], &v[1]);
        return n * 10000 + v[0] * 100 + v[1] + getchar();
    }
    /* push-back: the item consumed, the next byte left */
    if (k == 7) {
        n = scanf("%d", &v[0]);
        return n * 1000 + v[0] + getchar();
    }
    if (k == 8) {
        n = scanf("%d", &v[0]);
        return n * 100000 + v[0] * 1000 + getchar();
    }
    if (k == 9) {
        n = scanf("%x", &x[0]);
        return n * 1000 + (int)x[0] + getchar();
    }
    /* one position for scanf and fgets */
    if (k == 10) {
        n = scanf("%d", &v[0]);
        n = n * 10 + (fgets(t, 16, stdin) == t);
        fputs(t, stdout);
        return n * 1000 + v[0] * 10 + (getchar() == 'n');
    }
    /* the end at the start, and failures */
    if (k == 11) {
        n = scanf("%d", &v[0]);
        n = n * 10 + sscanf("", "abc");
        n = n * 10 + sscanf("x", "x%d", &v[0]);
        n = n * 10 + sscanf("   ", "%s", s);
        return n * 10 + sscanf("", "%[a]", s);
    }
    if (k == 12) {
        n = scanf("%d%d", &v[0], &v[1]);
        n = n * 10 + sscanf("ab", "ac");
        n = n * 10 + sscanf("1", "%d %d", &v[2], &v[3]);
        n = n * 10 + sscanf("  ", " ");
        n = n * 10 + sscanf("5", "%d%%", &v[2]);
        n = n * 10 + sscanf(" x", "%%");
        return n * 1000 + v[0] + getchar();
    }
    if (k == 13) {
        n = scanf("%5c", s);
        printf("[%s]", s);
        return n;
    }
    /* scansets: ^, ] first, a range, and d-a, which is not a range */
    if (k == 14) {
        n = sscanf("hello, wor]ld-a-d!", "%[^,], %[]a-z]%[d-a]%c", s, t, w, &c);
        printf("[%s|%s|%s|%c]", s, t, w, c);
        return n;
    }
    /* a local string, the streams, and %u into an int * */
    if (k == 15) {
        char line[] = "10 20 30";
        n = sscanf(line, "%d%d%d", &v[0], &v[1], &v[2]);
        return n * 1000 + v[0] + v[1] + v[2];
    }
    if (k == 16) {
        n = fscanf(stdout, "%d", &v[0]);
        n = n * 10 + fscanf(stderr, " ");
        n = n * 10 + fscanf(stdin, "%d", &v[1]);
        return n * 1000 + v[0] + v[1];
    }
    if (k == 17) {
        n = sscanf("4000", "%u", &v[0]);
        return n * 10000 + v[0];
    }
    /* not representable: glibc's value, scanRange in detection mode */
    if (k == 18) { n = sscanf("99999999999", "%d", &v[0]); return n * 10 + (v[0] == 1215752191); }
    if (k == 19) { n = sscanf("-1", "%u", &x[0]); return n * 10 + (x[0] == 4294967295u); }
    if (k == 20) { signed char h = 0; n = sscanf("300", "%hhd", &h); return n * 1000 + h; }
    if (k == 21) { long l = 0; n = sscanf("99999999999999999999", "%ld", &l); return n * 10 + (l == 9223372036854775807L); }
    /* undefined */
    if (k == 22) { char a[4]; return scanf("%s", a); }
    if (k == 23) { char a[2]; return scanf("%3c", a); }
    if (k == 24) { char a[4]; return scanf("%[a-z]", a); }
    if (k == 25) { int *z = 0; return scanf("%d", z); }
    if (k == 26) { char a[2] = {'5', '6'}; return sscanf(a, "%d", &n); }
    if (k == 27) return fscanf((FILE *)&k, "%d", &n);
    /* an int store into a long: gcc's bytes, aliasViolation in detection mode */
    if (k == 28) { long l = 0; n = sscanf("5", "%d", (int *)&l); return n * 10 + (l == 5); }
    /* the other signedness: glibc's bytes, scanRange in detection mode */
    if (k == 29) { n = sscanf("5", "%d", &x[0]); return n * 10 + (x[0] == 5); }
    if (k == 30) { unsigned char u = 0; n = sscanf("7", "%hhd", &u); return n * 1000 + u; }
    /* no 0x under a width of 1, and %% skips white space */
    if (k == 31) {
        n = sscanf("0x5 0x5", "%1x%c %2i", &x[0], &c, &v[0]);
        return n * 10000 + v[0] * 1000 + (int)x[0] * 100 + c;
    }
    if (k == 32) { n = sscanf("  %7", "%%%d", &v[0]); return n * 100 + v[0]; }
    return 0;
}

#include <errno.h>

/* errno 5 before: an integer item past 64 bits sets ERANGE, as glibc, and
   a directive that reads the end again sets it back; undefined from 0 to
   11, the last only for int, in range from 12 */
int g(int k) {
    long l = 0;
    unsigned long u = 0;
    int d = 0, n = 0;
    char c = 0;
    errno = 5;
    if (k == 0) n = sscanf("99999999999999999999", "%ld", &l);
    if (k == 1) n = sscanf("-99999999999999999999", "%ld", &l);
    if (k == 2) n = sscanf("9223372036854775808", "%ld", &l);
    if (k == 3) n = sscanf("99999999999999999999", "%lu", &u);
    if (k == 4) n = sscanf("-99999999999999999999", "%lu", &u);
    if (k == 5) n = sscanf("fffffffffffffffff", "%lx", &u);
    if (k == 6) n = sscanf("0x1ffffffffffffffff", "%li", &l);
    if (k == 7) n = sscanf("99999999999999999999 7", "%ld%d", &l, &d);
    if (k == 8) n = sscanf("99999999999999999999", "%ld%d", &l, &d);
    if (k == 9) n = sscanf("99999999999999999999 ", "%ld%d", &l, &d);
    if (k == 10) n = sscanf("99999999999999999999x", "%ld%c", &l, &c);
    if (k == 11) n = sscanf("99999999999999999999", "%5ld%d", &l, &d);
    if (k == 12) n = sscanf("-9223372036854775808", "%ld", &l);
    if (k == 13) n = sscanf("18446744073709551615", "%lu", &u);
    if (k == 14) n = sscanf("99999999999999999999", "%5ld", &l);
    printf("%ld %lu %d %d ", l, u, d, c);
    return n * 100 + errno;
}
