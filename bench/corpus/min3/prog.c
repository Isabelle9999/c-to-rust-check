/* surface | min3 | int min3(int a, int b, int c) */
int min3(int a, int b, int c) {
    int t;
    int r;
    r = (t = c, a < b ? a < t ? a : t : b < t ? b : t);
    return r;
}
