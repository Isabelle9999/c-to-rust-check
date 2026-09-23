int f(int n, int d) {
    int i;
    int s = 0;
    for (i = 0; i < n; i = i + 10 / d)
        s = s + i;
    return s;
}
