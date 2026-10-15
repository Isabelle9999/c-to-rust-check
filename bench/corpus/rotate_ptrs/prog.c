/* surface | rotate_ptrs | int rotate_ptrs(int k) */
/* hand-written: an array of pointers into a local array, rotated through
   a parameter declared int *ps[]; every read goes through both levels */
int rot(int *ps[], int n) {
    int *first = ps[0];
    for (int i = 0; i + 1 < n; i++) ps[i] = ps[i + 1];
    ps[n - 1] = first;
    return *ps[0];
}

int rotate_ptrs(int k) {
    int v[5];
    int *ps[5];
    for (int i = 0; i < 5; i++) {
        v[i] = (i + 1) * (i + 1);
        ps[i] = &v[i];
    }
    int s = 0;
    int steps = k % 7;
    if (steps < 0) steps = -steps;
    for (int i = 0; i < steps; i++) s = s * 3 + rot(ps, 5);
    *ps[2] += k;
    return s + v[0] + v[1] + v[2] + v[3] + v[4];
}
