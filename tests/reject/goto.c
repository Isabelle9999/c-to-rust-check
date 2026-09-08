int foo(int x) {
    if (x > 0) {
        goto done;
    }
    done:
    return x;
}
