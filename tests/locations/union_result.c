union num {
    int i;
    unsigned char b[4];
};

union num f(int n) {
    union num u;
    u.i = n;
    return u;
}
