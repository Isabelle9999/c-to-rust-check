/* printf's floating conversions (C11 7.21.6.1p4-p8), run by runFltPrintf:
   m and g print a double given by its bits, f's cases from 20 end at the
   memory limit */
#include <stdio.h>
#include <string.h>

static double val(unsigned long long u) {
    double x;
    memcpy(&x, &u, sizeof x);
    return x;
}

/* every conversion under the flags fl, width w, precision p, none when
   negative */
#define ALL(fl)                                                              \
    printf("[%" fl "*.*f|%" fl "*.*F|%" fl "*.*e|%" fl "*.*E|%" fl "*.*g|%"  \
           fl "*.*G|%" fl "*.*a|%" fl "*.*A]\n", w, p, x, w, p, x, w, p, x,  \
           w, p, x, w, p, x, w, p, x, w, p, x, w, p, x)

/* every flag set */
int m(unsigned long long u, int w, int p) {
    double x = val(u);
    int n = ALL("") + ALL("-") + ALL("+") + ALL(" ");
    n += ALL("#") + ALL("0") + ALL("-+") + ALL("- ");
    n += ALL("-#") + ALL("-0") + ALL("+ ") + ALL("+#");
    n += ALL("+0") + ALL(" #") + ALL(" 0") + ALL("#0");
    n += ALL("-+ ") + ALL("-+#") + ALL("-+0") + ALL("- #");
    n += ALL("- 0") + ALL("-#0") + ALL("+ #") + ALL("+ 0");
    n += ALL("+#0") + ALL(" #0") + ALL("-+ #") + ALL("-+ 0");
    n += ALL("-+#0") + ALL("- #0") + ALL("+ #0") + ALL("-+ #0");
    return n;
}

/* the flags that change the digits */
int g(unsigned long long u, int w, int p) {
    double x = val(u);
    int n = ALL("0");
    return n + ALL("+#");
}

/* external linkage, so no compiler knows the bits */
unsigned long long bits[] = {
    1, 0x3fb999999999999a, 0x7fefffffffffffff, 0xc023fd70a3d70a3d,
    0x7ff0000000000000, 0xfff8000000000000, 0x3ff0000000000000, 0x3fe0000000000000,
};

int f(int k) {
    double least = val(bits[0]), tenth = val(bits[1]), most = val(bits[2]), x = val(bits[3]);
    double inf = val(bits[4]), nan = val(bits[5]), one = val(bits[6]), half = val(bits[7]);
    /* all the digits a double has, and zeros past them */
    if (k == 0) return printf("%.1100f\n", least);
    if (k == 1) return printf("%.2000g\n", tenth);
    if (k == 2) return printf("%#.2000g\n", tenth);
    if (k == 3) return printf("%f\n", most);
    if (k == 4) return printf("%.1100e|%.1100a|%.400f\n", least, least, most);
    /* a negative * width is -, a negative * precision none */
    if (k == 5) return printf("[%*.*f|%*g|%.*e|%0*.*a]\n", -20, -1, x, -12, x, -3, x, -24, 2, x);
    /* a float is promoted */
    if (k == 6) {
        float y = (float)tenth;
        return printf("%f %.9g %a %e\n", y, y, y, -y);
    }
    /* literal widths and precisions, a . alone, and l */
    if (k == 7)
        return printf("[%12.3f|%-12.3e|%012.4g|%.f|%#.f|%+.3lf|% le|%-+12lG|%020a|%.3lA]\n",
                      x, x, x, x, x, x, tenth, tenth, x, x);
    if (k == 8) return printf("[%010f|%-10F|%+e|% G|%#.3a|%010.2A]\n", inf, inf, inf, nan, nan, nan);
    /* beside other conversions, and an extra argument */
    if (k == 9) return printf("%d %.1f %s %g%% %c %x\n", 7, x, "ab", half, 'c', 255u, one);
    /* buffers */
    if (k == 10) {
        char b[32];
        int n = sprintf(b, "%.3e", x);
        puts(b);
        return n;
    }
    if (k == 11) {
        char b[8];
        int n = snprintf(b, sizeof b, "%f", most);
        puts(b);
        n = n * 10 + snprintf(b, 1, "%a", x);
        puts(b);
        return n * 10 + snprintf(0, 0, "%g", tenth);
    }
    if (k == 12) return fprintf(stderr, "%.2f %A\n", x, one) * 100 + fprintf(stdout, "%g", half);
    /* a precision past the 16 MiB limit */
    if (k == 20) return printf("%.16777217f", one);
    if (k == 21) return printf("%.*E", 20000000, one);
    if (k == 22) return fprintf(stderr, "%.16777217g", one);
    if (k == 23) return printf("x%.16777217a", inf);
    /* a width past it */
    if (k == 24) return printf("%*f", 16777217, one);
    return 0;
}
