/* C11 7.21.7: the character input and output functions on the three
   standard streams; each case of f writes its output, then returns its
   result */
#include <stdio.h>

/* a pointer to an int read as a FILE *, not converted */
union pun { int *i; FILE *f; };

int f(int k) {
    char b[8];
    int n = 0;
    /* (unsigned char)c written and returned */
    if (k == 0) return putchar('A' + 256);
    /* the string and a newline: length + 1 */
    if (k == 1) return puts("hi");
    if (k == 2) return fputs("oops\n", stderr);
    if (k == 3) {
        n = fputc('o', stdout);
        n += putc('p', stdout);
        n += fputc('e', stderr);
        return n + putc('r', stderr);
    }
    /* a write to stdin, a read from stdout */
    if (k == 4) return fputc('x', stdin);
    if (k == 5) return getc(stdout);
    /* every byte to the end */
    if (k == 6) {
        while (getchar() != EOF) n++;
        return n;
    }
    /* a line, the last line without a newline, then the end, b unchanged */
    if (k == 7) {
        n = fgets(b, 8, stdin) == b;
        fputs(b, stdout);
        n += (fgets(b, 8, stdin) == b) * 10;
        fputs(b, stdout);
        n += (fgets(b, 8, stdin) == 0) * 100;
        fputs(b, stdout);
        return n;
    }
    /* n = 1 stores the null alone, n = 0 nothing, neither reads */
    if (k == 8) {
        b[0] = 'z';
        n = fgets(b, 1, stdin) == b;
        n += (b[0] == 0) * 10;
        n += (fgets(b, 0, stdin) == 0) * 100;
        return n + getchar() * 1000;
    }
    /* a line longer than n - 1 over several calls */
    if (k == 9) {
        while (fgets(b, 4, stdin) != 0) {
            n++;
            fputs(b, stdout);
            putchar('|');
        }
        return n;
    }
    /* one position for getchar and fgets */
    if (k == 10) {
        n = getchar();
        n += fgets(b, 8, stdin) == b;
        fputs(b, stdout);
        return n * 10 + getchar();
    }
    /* byte 255, byte 0, then EOF */
    if (k == 11) {
        n = fgetc(stdin);
        n = n * 1000 + fgetc(stdin);
        return n * 10 + getc(stdin);
    }
    /* undefined */
    if (k == 12) { union pun u; u.i = &k; fputs("so far", stdout); return fputs("x", u.f); }
    if (k == 13) return fputc('x', 0);
    if (k == 14) return puts(0);
    if (k == 15) { char u[2] = {'a', 'b'}; return puts(u); }
    if (k == 16) { char s[4]; putchar('a'); return fgets(s, 8, stdin) != 0; }
    if (k == 17) { char w[4]; return puts(w); }
    /* all of an empty string, to stdin */
    if (k == 18) return fputs("", stdin);
    /* undefined: s no modifiable array, though nothing is stored */
    if (k == 19) { char *p = 0; return fgets(p, 10, stdin) != 0; }
    if (k == 20) return fgets(0, 0, stdin) != 0;
    if (k == 21) return fgets((char *)"ab", 3, stdin) != 0;
    if (k == 22) return fgets(b + 8, 2, stdin) != 0;
    return 0;
}
