/* surface | const_exprs | int const_exprs(int c) */
/* hand-written: case labels, enumeration values and static assertions
   given by integer constant expressions: character constants, shifts,
   bitwise and conditional operators, casts, and earlier enumerators;
   unsigned long labels, and a null pointer constant written with ?: */
enum Kind {
    NONE,
    DIGIT = 1 << 0,
    ALPHA = DIGIT << 1,
    SPACE = ALPHA << 1,
    PUNCT = SPACE << 1,
    MASK = DIGIT | ALPHA | SPACE | PUNCT,
    WIDE = MASK > 8 ? 'w' : 'n'
};
_Static_assert(MASK == 15, "four classes");

int kind(int c) {
    _Static_assert(WIDE == 'w', "wide");
    int k = NONE;
    switch (c) {
    case ' ': case '\t': case '\n':
        k = SPACE;
        break;
    case '0': case '1': case '9':
        k = DIGIT;
        break;
    case 'a': case 'z': case 'A' + ('z' - 'a'):
        k = ALPHA;
        break;
    case '!': case '?': case (char)300:
        k = PUNCT;
        break;
    case -1: case (1 ? -2 : 0): case ~0u >> 30:
        k = MASK;
        break;
    default:
        k = c > 127 ? WIDE : NONE;
    }
    return k;
}

int wide(unsigned long u) {
    switch (u) {
    case -1ul: return 1;
    case ~0ul - 1: return 2;
    case 0xfffffffffffffffd: return 3;
    }
    return 0;
}

int const_exprs(int c) {
    int s = 0;
    int *p = &s;
    for (int i = 0; i < 4; i++) s = s * 128 + kind(c + 33 * i);
    if (p == (MASK > 8 ? 0 : 1)) return -1;
    return s * 4 + wide((unsigned long)c);
}
