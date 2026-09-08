/* core | clamp01 | int clamp01(int x) */
int clamp01(int x) {
    int r;
    if (x < 0) {
        r = 0;
    } else if (x > 1) {
        r = 1;
    } else {
        r = x;
    }
    return r;
}
