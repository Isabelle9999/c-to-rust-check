/* surface | main | int main(int argc, char *argv[]) */
/* hand-written: a permission-mask tool of the kind chmod's symbolic modes
   are, spelled with iso646.h's macros; each argument, an optional set of
   u, g and o, then +, - or ^ and a set of r, w and x, sets, clears or flips
   those bits of a mask that starts at 0644; it prints the mask in octal and
   as rwx letters, a line when group or others may write and one when
   group's bits and others' differ; a bad
   argument gives a usage line on stderr and status 2 */
#include <stdio.h>
#include <iso646.h>

static unsigned who(char c) {
    if (c == 'u')
        return 0700;
    if (c == 'g')
        return 0070;
    if (c == 'o')
        return 0007;
    return 0;
}

static unsigned perm(char c) {
    if (c == 'r')
        return 0444;
    if (c == 'w')
        return 0222;
    if (c == 'x')
        return 0111;
    return 0;
}

/* the mask after one argument, or -1 */
static long apply(unsigned m, const char *a) {
    unsigned w = 0, p = 0;
    char op;
    while (who(*a) not_eq 0) {
        w = w bitor who(*a);
        a++;
    }
    if (w == 0)
        w = 0777;
    op = *a;
    if (op not_eq '+' and op not_eq '-' and op not_eq '^')
        return -1;
    a++;
    if (*a == '\0')
        return -1;
    while (*a not_eq '\0') {
        if (not perm(*a))
            return -1;
        p = p bitor perm(*a);
        a++;
    }
    p and_eq w;
    if (op == '+')
        m or_eq p;
    else if (op == '-')
        m and_eq compl p;
    else
        m xor_eq p;
    return (long)m;
}

int main(int argc, char *argv[]) {
    const char *s = "rwxrwxrwx";
    unsigned m = 0644;
    long r;
    int i, k;
    for (i = 1; i < argc; i++) {
        r = apply(m, argv[i]);
        if (r < 0) {
            fprintf(stderr, "usage: %s [ugo][+-^][rwx]...\n", argv[0]);
            return 2;
        }
        m = (unsigned)r;
    }
    printf("%04o ", m);
    for (k = 0; k < 9; k++)
        putchar((m >> (8 - k)) bitand 1 ? s[k] : '-');
    putchar('\n');
    if ((m bitand 0020) or (m bitand 0002))
        printf("group or others may write\n");
    if (((m >> 3) xor m) bitand 0007)
        printf("group and others differ\n");
    return 0;
}
