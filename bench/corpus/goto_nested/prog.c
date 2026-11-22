/* surface | goto_nested | int goto_nested(int a, int b) */
/* hand-written: a table lookup that leaves both of its loops by one goto
   when it finds the key, the way a search over a grid of cells does, then
   counts the later cells holding the key by jumping into the body of a
   row scan to resume it at the cell after the hit. b seeds the grid's
   cells, a picks the key, which half the inputs do not find */
int goto_nested(int a, int b) {
    int g[6][8];
    unsigned h = (unsigned)b;
    for (int r = 0; r < 6; r++)
        for (int c = 0; c < 8; c++) {
            h = h * 1103515245u + 12345u;
            g[r][c] = (int)((h >> 16) % 50u);
        }
    int want = (int)((unsigned)a % 64u);
    int r, c;
    int seen = 0;
    for (r = 0; r < 6; r++) {
        for (c = 0; c < 8; c++) {
            seen++;
            if (g[r][c] == want) goto found;
        }
    }
    return -seen;
found:;
    int more = 0;
    int i = r, j = c;
    /* resume mid-row */
    goto resume;
    while (i < 6) {
        j = 0;
        while (j < 8) {
            if (g[i][j] == want) more++;
        resume:
            j++;
        }
        i++;
    }
    return ((r * 8 + c) * 64 + more) * 64 + seen;
}
