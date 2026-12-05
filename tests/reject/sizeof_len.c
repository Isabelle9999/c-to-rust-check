int foo(int x) {
    char raw[sizeof(x)];
    raw[0] = 0;
    return raw[0];
}
