/* core | fact | int fact(int n) */
int fact(int n) {
    int r;
    int i;
    r = 1;
    i = 1;
    while (i <= n) {
        r = r * i;
        i = i + 1;
    }
    return r;
}
