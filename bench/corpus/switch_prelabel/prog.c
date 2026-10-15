/* surface | switch_prelabel | int switch_prelabel(int x) */
/* hand-written: a declaration before a switch's first case label is in
   scope in every case, but its own position is never reached (C11
   6.8.4.2p7), so each case assigns it before use. */
int switch_prelabel(int x) {
    int r = 0;
    switch (x) {
        int t;
        case 1:
            t = 10;
            r = t + 1;
            break;
        case 2:
            t = 20;
            r = t * 2;
            /* falls through */
        default:
            t = 3;
            r = r + t;
    }
    return r;
}
