/* core | goto_states | int goto_states(int a) */
/* hand-written: a scanner written as a state machine whose states are
   labels, the shape a generated lexer takes, run over the decimal digits
   of a from the lowest: it stays level, rises or falls as each digit
   compares with the one before, and counts the runs, peaks, valleys,
   level steps and the longest climb it passes through */
int goto_states(int a) {
    unsigned u;
    int prev;
    int d;
    int runs;
    int peaks;
    int valleys;
    int flats;
    int climb;
    int best;
    u = (unsigned)a;
    if (a < 0) {
        u = 0u - u;
    }
    prev = (int)(u % 10u);
    u = u / 10u;
    runs = 1;
    peaks = 0;
    valleys = 0;
    flats = 0;
    climb = 0;
    best = 0;
level:
    if (u == 0u) goto done;
    d = (int)(u % 10u);
    u = u / 10u;
    if (d == prev) {
        flats = flats + 1;
        goto level;
    }
    runs = runs + 1;
    if (d > prev) {
        prev = d;
        climb = 1;
        goto up;
    }
    prev = d;
    goto down;
up:
    if (climb > best) {
        best = climb;
    }
    if (u == 0u) goto done;
    d = (int)(u % 10u);
    u = u / 10u;
    if (d > prev) {
        prev = d;
        climb = climb + 1;
        goto up;
    }
    if (d == prev) {
        flats = flats + 1;
        goto level;
    }
    prev = d;
    peaks = peaks + 1;
    runs = runs + 1;
    goto down;
down:
    if (u == 0u) goto done;
    d = (int)(u % 10u);
    u = u / 10u;
    if (d < prev) {
        prev = d;
        goto down;
    }
    if (d == prev) {
        flats = flats + 1;
        goto level;
    }
    prev = d;
    valleys = valleys + 1;
    runs = runs + 1;
    climb = 1;
    goto up;
done:
    d = ((((runs * 16 + peaks) * 16 + valleys) * 16 + flats) * 16 + best) * 2;
    if (a < 0) {
        d = d + 1;
    }
    return d;
}
