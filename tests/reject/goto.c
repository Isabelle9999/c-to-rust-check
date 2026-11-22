int foo(int x) {
    void *p = &&done;
    goto *p;
    done:
    return x;
}
