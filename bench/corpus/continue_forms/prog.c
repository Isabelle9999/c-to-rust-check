/* surface | continue_forms | int continue_forms(int a, int b) */
/* hand-written: the passes a small tokenizer makes over a buffer of
   character classes generated from a and b, each skipping what it does
   not count with continue: a for that skips blanks, a while that skips
   odd classes, a do that skips repeats, and a for whose switch on the
   class skips blanks and unmatched closers, its continue reaching the
   loop through the switch */
int continue_forms(int a, int b) {
    int buf[24];
    unsigned h = (unsigned)a ^ ((unsigned)b << 7);
    for (int i = 0; i < 24; i++) {
        h = h * 1103515245u + 12345u;
        buf[i] = (int)((h >> 16) % 13u);
    }
    int nz = 0, sum = 0;
    for (int i = 0; i < 24; i++) {
        if (buf[i] == 0) continue;
        nz++;
        sum += buf[i];
    }
    int i = 0, evens = 0;
    while (i < 24) {
        int v = buf[i++];
        if (v % 2) continue;
        evens = (evens * 3 + v) % 10007;
    }
    int j = 0, runs = 0;
    do {
        j++;
        if (j < 24 && buf[j] == buf[j - 1]) continue;
        runs++;
    } while (j < 24);
    int depth = 0, maxd = 0, toks = 0;
    for (int k = 0; k < 24; k++) {
        switch (buf[k]) {
        case 0:
        case 1:
            continue;
        case 2:
            depth++;
            if (depth > maxd) maxd = depth;
            break;
        case 3:
            if (depth == 0) continue;
            depth--;
            break;
        default:
            if (buf[k] > 9) continue;
            break;
        }
        toks = toks * 2 % 997 + k;
    }
    unsigned r = (unsigned)nz;
    r = r * 31u + (unsigned)sum;
    r = r * 31u + (unsigned)evens;
    r = r * 31u + (unsigned)runs;
    r = r * 31u + (unsigned)(depth * 16 + maxd);
    r = r * 31u + (unsigned)toks;
    return (int)(r >> 1);
}
