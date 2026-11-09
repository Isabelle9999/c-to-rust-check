int voidFn(void) { }
int caller() {
    int x = voidFn();
    return x;
}
