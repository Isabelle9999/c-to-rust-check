/* surface | float_sums | int float_sums(int x) */
/* hand-written: the harmonic sum of 1/k for k up to |x| % 200 + 1 in
   float and in double, forward and backward, as numeric code accumulates
   a series; each order rounds its own way. The four sums' bits, read by
   memcpy into unsigned integers, are hashed, and whether the two orders
   agree in each type is kept beside the hash */
void *memcpy(void *, const void *, unsigned long);

static unsigned mix(unsigned h, unsigned v) {
    return (h ^ v) * 16777619u;
}

int float_sums(int x) {
    unsigned m = x < 0 ? 0u - (unsigned)x : (unsigned)x;
    int n = (int)(m % 200u) + 1;
    float ff = 0.0f, fb = 0.0f;
    double df = 0.0, db = 0.0;
    unsigned u;
    unsigned long long w;
    unsigned h = 2166136261u;
    for (int k = 1; k <= n; k++) {
        ff += 1.0f / (float)k;
        df += 1.0 / k;
    }
    for (int k = n; k >= 1; k--) {
        fb += 1.0f / (float)k;
        db += 1.0 / k;
    }
    memcpy(&u, &ff, sizeof u);
    h = mix(h, u);
    memcpy(&u, &fb, sizeof u);
    h = mix(h, u);
    memcpy(&w, &df, sizeof w);
    h = mix(mix(h, (unsigned)w), (unsigned)(w >> 32));
    memcpy(&w, &db, sizeof w);
    h = mix(mix(h, (unsigned)w), (unsigned)(w >> 32));
    return (int)(h >> 3) * 4 + (ff == fb) * 2 + (df == db);
}
