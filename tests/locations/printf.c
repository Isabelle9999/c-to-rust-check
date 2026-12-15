/* C11 7.21.6: printf, fprintf, sprintf and snprintf; each case of f
   writes its output, then returns its result */
#include <stdio.h>
#include <limits.h>
#include <stddef.h>
#include <stdint.h>

int f(int k) {
    char b[16];
    int n = 0;
    /* flags, widths and precisions */
    if (k == 0)
        return printf("[%-5d|%+d|% d|%05d|%-+6i|% 05d|%+.3d|%8.4d|%+05d]\n",
                      42, 42, 42, -42, 7, 7, -7, -123, 5);
    if (k == 1)
        return printf("[%-6u|%06u|%.4u|%#o|%#5o|%-#8.3o|%x|%#x|%#08x|%-#10X|%.6X|%#06X]\n",
                      7u, 7u, 7u, 8u, 8u, 8u, 255u, 255u, 255u, 255u, 255u, 255u);
    /* a negative * width is -, a negative * precision none */
    if (k == 2)
        return printf("[%*d|%-*d|%*d|%.*d|%.*d|%*.*x|%*s|%0*d]\n",
                      5, 1, 5, 2, -5, 3, 3, 4, -1, 5, 6, 3, 255u, -3, "a", -4, 9);
    /* each length on 0, -1 and its type's limits */
    if (k == 3)
        return printf("%hhd %hhd %hhd %hhd %hhu %hhu %hhx|%hd %hd %hd %hd %hu %hu %ho\n",
                      (signed char)0, (signed char)-1, SCHAR_MIN, SCHAR_MAX, (unsigned char)0,
                      UCHAR_MAX, UCHAR_MAX, (short)0, (short)-1, SHRT_MIN, SHRT_MAX,
                      (unsigned short)0, USHRT_MAX, USHRT_MAX);
    if (k == 4)
        return printf("%d %d %d %d %u %u %x|%ld %ld %ld %ld %lu %lu %lx\n",
                      0, -1, INT_MIN, INT_MAX, 0u, UINT_MAX, UINT_MAX,
                      0L, -1L, LONG_MIN, LONG_MAX, 0UL, ULONG_MAX, ULONG_MAX);
    if (k == 5)
        return printf("%lld %lld %lld %lld %llu %llX|%zu %zu %zd %zx|%td %td %td %tu|%jd %jd %jd %ju %jo\n",
                      0LL, -1LL, LLONG_MIN, LLONG_MAX, ULLONG_MAX, ULLONG_MAX,
                      (size_t)0, SIZE_MAX, (ptrdiff_t)-1, SIZE_MAX,
                      (ptrdiff_t)0, (ptrdiff_t)-1, PTRDIFF_MIN, (size_t)PTRDIFF_MAX,
                      (intmax_t)0, (intmax_t)-1, INTMAX_MIN, UINTMAX_MAX, UINTMAX_MAX);
    /* # with 0, precision 0 with value 0, hh and h narrowing */
    if (k == 6)
        return printf("[%#o|%#x|%#X|%.0d|%.0u|%.0x|%#.0o|%#.0x|%5.0d|%hhd|%hhu|%hd|%.0d|%+.0d]\n",
                      0u, 0u, 0u, 0, 0u, 0u, 0u, 0u, 0, 300, 300, 70000, 1, 0);
    /* characters, strings, %% and a null %p */
    if (k == 7) {
        char s[] = "hello";
        return printf("[%c|%3c|%-3c|%c|%s|%.2s|%.9s|%8.3s|%-7s|%.0s|%%|%p|%8p|%-8p]\n",
                      'A', 'b', 'c', 256 + 'd', s, s, s, s, s, s, (void *)0, (void *)0, (void *)0);
    }
    if (k == 8) {
        char u[3] = {'a', 'b', 'c'};
        return printf("%.3s|%.2s|%.*s\n", u, u, 3, u);
    }
    /* streams */
    if (k == 9) {
        n = fprintf(stderr, "e%d\n", k);
        return n * 10 + fprintf(stdout, "o");
    }
    if (k == 10) {
        n = fprintf(stdin, "ab");
        return n * 10 + fprintf(stdin, "%d", k);
    }
    /* buffers */
    if (k == 11) {
        n = sprintf(b, "%d-%s", -12, "xy");
        puts(b);
        return n;
    }
    if (k == 12) {
        n = snprintf(b, 4, "%d", 123456);
        puts(b);
        n = n * 10 + snprintf(b, 1, "abc");
        puts(b);
        return n * 10 + snprintf(0, 0, "%s", "hello");
    }
    /* counterparts, and an extra argument */
    if (k == 13) return printf("%u %d %x %c\n", 5, 7u, 9, 66u);
    if (k == 14) return printf("x\n", fprintf(stderr, "e"));
    /* not representable in both: glibc's output, fmtArg in detection mode */
    if (k == 15) return printf("%u\n", -1);
    if (k == 16) return printf("%d\n", 3000000000u);
    /* this allocator's address */
    if (k == 17) return printf("%p %#lx", (void *)b, (unsigned long)b);
    /* undefined */
    if (k == 18) { printf("so far"); return printf("%s", (char *)0); }
    if (k == 19) { char u[2] = {'a', 'b'}; return printf("%s", u); }
    if (k == 20) { char d[4]; printf("ok"); return sprintf(d, "abcde"); }
    if (k == 21) { char d[4]; return snprintf(d, 8, "%s", "abcdef"); }
    if (k == 22) return fprintf((FILE *)&k, "x");
    /* past the 16 MiB limit: the memory outcome, nothing written */
    if (k == 23) return printf("%*d", 20000000, k);
    if (k == 24) return fprintf(stderr, "%.20000000d", k);
    if (k == 25) return printf("%16777216d%16777216d", k, k);
    if (k == 26) return printf("%.16777216d", -1);
    return 0;
}
