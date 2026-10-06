int voidFn() { return; }
int caller() {
    int x = voidFn();
    return x;
}
