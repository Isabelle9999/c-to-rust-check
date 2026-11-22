/* surface | goto_cleanup | int goto_cleanup(int a, int b) */
/* hand-written: the error path a constructor keeps when it acquires
   three buffers in turn and checks each step, a failed check jumping to
   the label that frees what the earlier steps acquired, in reverse order,
   so every path releases everything it allocated. The residue of a picks
   the step that fails, or none; b seeds what the steps fill and fold */
void *malloc(unsigned long);
void free(void *);

static int fill(int *p, int n, int seed) {
    int s = 0;
    for (int i = 0; i < n; i++) {
        p[i] = (seed + i * 7) % 101;
        s += p[i];
    }
    return s;
}

static int fold(const int *p, int n, int acc) {
    for (int i = 0; i < n; i++) acc = (acc * 31 + p[i]) % 100003;
    return acc;
}

int goto_cleanup(int a, int b) {
    int fail = (int)((unsigned)a % 5u);
    int seed = b % 1000;
    int rc = 0;
    int freed = 0;
    int *x, *y, *z;
    x = malloc(4 * sizeof(int));
    if (!x) goto out;
    rc = fill(x, 4, seed);
    if (fail == 1) goto free_x;
    y = malloc(6 * sizeof(int));
    if (!y) goto free_x;
    rc = rc * 3 + fill(y, 6, seed + rc);
    if (fail == 2 || rc % 9 == 0) goto free_y;
    z = malloc(8 * sizeof(int));
    if (!z) goto free_y;
    rc = rc * 5 + fill(z, 8, seed - rc);
    if (fail == 3) goto free_z;
    rc = fold(x, 4, rc);
    rc = fold(y, 6, rc);
    rc = fold(z, 8, rc);
    if (fail == 4 && rc % 2) goto free_z;
    rc += 100000;
free_z:
    free(z);
    freed += 100;
free_y:
    free(y);
    freed += 10;
free_x:
    free(x);
    freed += 1;
out:
    return rc * 1000 + freed;
}
