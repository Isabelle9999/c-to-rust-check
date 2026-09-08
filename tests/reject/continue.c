int foo(int n) {
    int i;
    for (i = 0; i < n; i++) {
        if (i == 0) {
            continue;
        }
    }
    return n;
}
