/* core | abs_i | int abs_i(int x) */
/* negation wraps at min value */
int abs_i(int x) {
    int r;
    if (x < 0) {
        r = -x;
    } else {
        r = x;
    }
    return r;
}
