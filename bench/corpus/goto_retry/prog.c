/* core | goto_retry | int goto_retry(int a) */
/* hand-written: a request that fails transiently, retried by jumping back
   to a label until it succeeds or the attempts run out, each attempt a
   step of a linear congruential generator seeded by a; then a fold over
   the reply's parts that jumps back over a declaration with an
   initializer, which runs again on every arrival */
int goto_retry(int a) {
    unsigned st;
    int tries;
    int got;
    int sum;
    int k;
    st = (unsigned)a;
    tries = 0;
retry:
    tries = tries + 1;
    st = st * 1664525u + 1013904223u;
    got = (int)(st >> 28);
    if (got < 11 && tries < 8) goto retry;
    sum = 0;
    k = 0;
again:
    k = k + 1;
    int part = got * k + tries;
    sum = sum * 7 + part;
    if (k < 3 + got % 3) goto again;
    return sum * 16 + tries;
}
