/* surface | main | int main(int argc, char *argv[]) */
/* hand-written: a column printer of the kind a numeric tool checks its
   report formats with, driver STYLE WIDTH PRECISION; it prints a built-in
   table of doubles by the style's conversion, %f, %e, %g or %a, with the
   width and precision of its arguments taken by *, once plain and once
   under each flag, a precision of -1 the conversion's own; a table of
   floats follows, each by the style, by the nine digits that identify it
   and by %a; every row ends with a cell snprintf cuts to its array, its
   full length beside it when it did not fit; a bad argument gives a usage
   line on stderr and status 2 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <float.h>

#define MAX_WIDTH 40
#define MAX_PREC 40
#define CELL 12

/* plain, then each flag */
#define FLAGS(c) "|%*.*" c "|%-*.*" c "|%+*.*" c "|% *.*" c "|%0*.*" c "|%#*.*" c

struct dbl_row {
    const char *name;
    double v;
};

struct flt_row {
    const char *name;
    float v;
};

static const struct dbl_row dbls[] = {
    {"zero", 0.0},          {"minus zero", -0.0},  {"tenth", 0.1},
    {"tie", 2.5},           {"minus tie", -0.125}, {"third", 1.0 / 3},
    {"carry", 999999.5},    {"small", 0.00001234}, {"avogadro", 6.02214076e23},
    {"least", DBL_TRUE_MIN}, {"infinity", 1.0 / 0.0}};

static const struct flt_row flts[] = {
    {"tenth", 0.1f}, {"third", 1.0f / 3}, {"odd", 16777215.0f}, {"greatest", FLT_MAX}};

static int usage(const char *prog, const char *why) {
    fprintf(stderr, "%s: %s\n", prog, why);
    fprintf(stderr, "usage: %s f|e|g|a WIDTH PRECISION\n", prog);
    return 2;
}

/* 0: not a number from lo to hi */
static int read_int(const char *s, int lo, int hi, int *out) {
    char *end;
    long v = strtol(s, &end, 10);
    if (end == s || *end != '\0' || v < lo || v > hi)
        return 0;
    *out = (int)v;
    return 1;
}

static void flag_cells(char style, int w, int p, double v) {
    switch (style) {
    case 'f':
        printf(FLAGS("f"), w, p, v, w, p, v, w, p, v, w, p, v, w, p, v, w, p, v);
        break;
    case 'e':
        printf(FLAGS("e"), w, p, v, w, p, v, w, p, v, w, p, v, w, p, v, w, p, v);
        break;
    case 'g':
        printf(FLAGS("g"), w, p, v, w, p, v, w, p, v, w, p, v, w, p, v, w, p, v);
        break;
    default:
        printf(FLAGS("a"), w, p, v, w, p, v, w, p, v, w, p, v, w, p, v, w, p, v);
        break;
    }
}

/* the whole length, cut or not */
static int cut_cell(char *cell, size_t size, char style, int p, double v) {
    int len;
    switch (style) {
    case 'f':
        len = snprintf(cell, size, "%.*f", p, v);
        break;
    case 'e':
        len = snprintf(cell, size, "%.*e", p, v);
        break;
    case 'g':
        len = snprintf(cell, size, "%.*g", p, v);
        break;
    default:
        len = snprintf(cell, size, "%.*a", p, v);
        break;
    }
    return len;
}

static void end_row(char style, int p, double v) {
    char cell[CELL];
    int len = cut_cell(cell, CELL, style, p, v);
    if (len >= CELL)
        printf("|%s.. of %d\n", cell, len);
    else
        printf("|%s\n", cell);
}

int main(int argc, char *argv[]) {
    int w, p;
    size_t i;
    char style;
    if (argc != 4)
        return usage(argv[0], "three arguments expected");
    style = argv[1][0];
    if (style == '\0' || argv[1][1] != '\0' || strchr("fega", style) == NULL)
        return usage(argv[0], "bad style");
    if (!read_int(argv[2], 0, MAX_WIDTH, &w))
        return usage(argv[0], "bad width");
    if (!read_int(argv[3], -1, MAX_PREC, &p))
        return usage(argv[0], "bad precision");
    for (i = 0; i < sizeof dbls / sizeof dbls[0]; i++) {
        printf("%-10s", dbls[i].name);
        flag_cells(style, w, p, dbls[i].v);
        end_row(style, p, dbls[i].v);
    }
    for (i = 0; i < sizeof flts / sizeof flts[0]; i++) {
        printf("%-10s|%.9g|%a", flts[i].name, flts[i].v, flts[i].v);
        end_row(style, p, flts[i].v);
    }
    return 0;
}
