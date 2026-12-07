int foo(int x) {
    goto done;
    done:
    int y = x;
    return y;
}
