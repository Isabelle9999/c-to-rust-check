/* surface | goto_scope | int goto_scope(int a, int b) */
/* hand-written as heap_faults is: four ways a goto ends the lifetime of a
   block's objects (C11 6.2.4p2, 6.2.4p6) while a pointer to one of them
   is kept, one per path, so the sanitizer builds flag those inputs and
   detection mode must trap on each of them and on no other. The jumps
   happen on every input; the value of a selects the one path that reads
   through the kept pointer after its block was left and before the block
   is entered again, and the four selectors are the ends of a's sampling
   domain and -1 and 1, so the boundary cases reach every one; every other
   value of a reads only live objects and is defined. The pointer goes
   through the helpers below, which keep it in a slot, so the read is not
   visible where the object's scope ends: the oracle compiles with -Werror,
   and -Wdangling-pointer rejects a use it can trace back to the object */
struct slot {
    int *p;
};

static void keep(struct slot *s, int *p) {
    s->p = p;
}

static int peek(const struct slot *s, int i) {
    return s->p[i];
}

int goto_scope(int a, int b) {
    struct slot s;
    int h = b % 1000;
    int n = 0;
    keep(&s, &h);
again:
    n++;
    /* a block a backward goto left */
    if (a == -1 && n > 1) h = h + peek(&s, 1);
    {
        int buf[4];
        for (int i = 0; i < 4; i++) buf[i] = h * (i + 1) + n;
        keep(&s, buf);
        h = (h + peek(&s, n % 4)) % 1009;
        if (n < 3) goto again;
        goto past;
    }
past:
    /* a block a forward goto left */
    if (a == -2) h = h + peek(&s, 2);
    int key = (h / 11 + n) % 11;
    int at = 0;
    for (int i = 0;; i++) {
        int row[5];
        for (int j = 0; j < 5; j++) row[j] = (h + i * 7 + j * j) % 11;
        /* sentinel */
        if (i == 2) row[4] = key;
        keep(&s, row);
        for (int j = 0; j < 5; j++) {
            at++;
            if (peek(&s, j) == key) goto hit;
        }
    }
hit:
    /* a loop body a goto left */
    if (a == 1) h = h + peek(&s, 0);
    h = (h * 5 + at) % 1009;
    {
        int outer[2];
        outer[0] = h % 17;
        outer[1] = n;
        {
            int inner[2];
            inner[0] = h % 7;
            inner[1] = h % 13;
            keep(&s, inner);
            h = h + peek(&s, 0) * peek(&s, 1);
            goto mid;
        }
    mid:
        /* an inner block left for its enclosing one */
        if (a == 12) h = h + peek(&s, 1);
        keep(&s, outer);
        h = (h + peek(&s, 0) * 3 + peek(&s, 1)) % 1009;
    }
    return h;
}
