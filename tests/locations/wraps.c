/* C11 6.2.5p9: where unsigned arithmetic wraps. f(k) is one case, each a
   defined program; main runs the cases it is given, and with none exits
   with an argument that wraps. A case marked none wraps nowhere */
#include <limits.h>
#include <stdio.h>
#include <stdlib.h>
struct bits { unsigned int f : 3; unsigned int g; };
static unsigned int one(unsigned int x) { return x; }
static unsigned int next(unsigned int x) {
    return x + 1;
}
int f(int k) {
    unsigned int m = UINT_MAX;
    unsigned int z = 0;
    unsigned int r = 0;
    int a[4] = {10, 11, 12, 13};
    /* each operator one past its last value, then at it, none */
    if (k == 0) return (m + 1) == 0;
    if (k == 1) return (m - 1 + 1) == m;
    if (k == 2) return (z - 1) == m;
    if (k == 3) return (m - m) == 0;
    if (k == 4) return (65536u * (z + 65536u)) == 0;
    if (k == 5) return (65535u * (z + 65537u)) == m;
    if (k == 6) return -(z + 1) == m;
    if (k == 7) return -z == 0;
    /* the wider types: past unsigned int's maximum is none */
    if (k == 8) {
        unsigned long l = ULONG_MAX;
        l = l + 2;
        return (int)l;
    }
    if (k == 9) {
        unsigned long l = m;
        l = l + 1;
        return l == 4294967296ul;
    }
    if (k == 10) {
        unsigned long long l = 4294967296ull;
        l = l * (l + 3);
        return (int)(l >> 32);
    }
    /* int arithmetic stored narrower, in an object and in a bit-field: none */
    if (k == 11) {
        unsigned char c = 250;
        unsigned char d = 10;
        c = c + d;
        c += 252;
        c++;
        return c;
    }
    if (k == 12) {
        struct bits b = {7, 0};
        b.f += 2;
        b.f--;
        return b.f;
    }
    /* bits a left shift loses, and a conversion and a cast of -1: none */
    if (k == 13) return (m << 4) == 4294967280u;
    if (k == 14) {
        unsigned int u = -1;
        return u == m && (unsigned int)-1 == m && (unsigned char)(k - 270) == 0;
    }
    /* one line, many wraps */
    if (k == 15) {
        unsigned int h = 2166136261u;
        for (int i = 0; i < 20; i++) {
            h = (h ^ (unsigned int)i) * 16777619u;
        }
        return (int)(h % 1000);
    }
    /* a loop's condition, at its last test alone */
    if (k == 16) {
        unsigned int u = 2;
        while (u - 1 < 5) {
            r += 3;
            u = u >> 1;
        }
        return (int)r;
    }
    /* a for's step, and a do's condition */
    if (k == 17) {
        for (unsigned int u = 3; u < 4; u--)
            r += u;
        return (int)r;
    }
    if (k == 18) {
        do {
            r++;
        } while (r - 3 > 5);
        return (int)r;
    }
    if (k == 19) {
        if (m + 2 == 1)
            r = 5;
        return (int)r;
    }
    /* a call's argument, by name and through a pointer */
    if (k == 20) {
        r = one(m + 4);
        return (int)r;
    }
    if (k == 21) {
        unsigned int (*p)(unsigned int) = one;
        r = p(m + 5);
        return (int)r;
    }
    /* an index, a store's target, a member */
    if (k == 22) {
        int x = a[m + 3];
        return x;
    }
    if (k == 23) {
        a[m + 2] = 7;
        return a[1];
    }
    if (k == 24) {
        struct bits b = {0, 4};
        b.g -= 6;
        return b.g == 4294967294u;
    }
    /* a return, the function's last step, and a called one's */
    if (k == 25)
        return m + 7;
    if (k == 26) return (int)next(m);
    /* assignments */
    if (k == 27) {
        m += 3;
        return (int)m;
    }
    if (k == 28) {
        ++m;
        return (int)m;
    }
    if (k == 29) {
        r = z-- + 1;
        return (int)r + (z == m);
    }
    /* behind && and ||, not evaluated, none, then evaluated */
    if (k == 30) return (z && m + 1) + (m || z - 1);
    if (k == 31) return m && m + 1;
    if (k == 32) return z || z - 1;
    if (k == 33) return z ? (int)(m + 1) : 33;
    /* two lines in the order they ran */
    if (k == 34) {
        r = m + 2;
        r = r - 3;
        return r == 4294967294u;
    }
    if (k == 35) {
        r = m * 2;
        r = next(m) + (r == 4294967294u);
        return (int)r;
    }
    /* an int operand converted to unsigned int */
    if (k == 36) {
        int n = -1;
        return n + (z + 1) == 0;
    }
    /* a pointer's arithmetic: none */
    if (k == 37) {
        int *p = a + (z + 3);
        p = p + -1;
        return *p + (int)(p - a);
    }
    /* the library negates in unsigned long long: its own, none */
    if (k == 38) return strtoul("-5", 0, 10) == ULONG_MAX - 4;
    /* the same call's argument is the program's */
    if (k == 39) return (int)strtoul("12", 0, (int)(m + 11));
    return -1;
}
int main(int argc, char **argv) {
    unsigned int m = UINT_MAX;
    if (argc == 1)
        exit((int)(m + 4));
    for (int i = 1; i < argc; i++) printf("%d\n", f(atoi(argv[i])));
    return 0;
}
