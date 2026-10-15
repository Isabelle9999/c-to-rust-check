/* surface | matrix_trace | int matrix_trace(int n) */
/* hand-written: a two-dimensional local array filled in place through a
   pointer to its rows; each row summed through a pointer to its first
   element; one element updated through its address, taken from a row
   returned as a pointer to it */
int row_sum(const int *r, int len) {
    int s = 0;
    for (int j = 0; j < len; j++) s += r[j];
    return s;
}

int fill(int m[][4], int rows, int seed) {
    for (int i = 0; i < rows; i++)
        for (int j = 0; j < 4; j++)
            m[i][j] = (seed * (i + 1) + j * 7) % 13 - 6;
    return rows;
}

int (*rowp(int m[][4], int i))[4] {
    return m + i;
}

int matrix_trace(int n) {
    int m[4][4];
    fill(m, 4, n);
    int t = 0;
    for (int i = 0; i < 4; i++) t += m[i][i];
    int best = row_sum(m[0], 4);
    for (int i = 1; i < 4; i++) {
        int s = row_sum(m[i], 4);
        if (s > best) best = s;
    }
    int (*last)[4] = rowp(m, 3);
    int *p = &(*last)[3];
    *p += t;
    return t * 100 + best * 10 + m[3][3];
}
