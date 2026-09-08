/* surface | accumulate | int accumulate(int a[], int len) */
int accumulate(int a[], int len) {
    int s;
    int i;
    s = 0;
    for (i = 0; i < len; i++) {
        s += a[i];
    }
    return s;
}
