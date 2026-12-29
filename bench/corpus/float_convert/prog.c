/* surface | float_convert | int float_convert(int x) */
/* hand-written: x carried through double, float and unsigned long long
   and back, as code moving a value between storage formats does: the
   double holds every int, the float rounds past 2^24, and the magnitude
   goes through unsigned long long to both floating types and back to
   integers by halves, which int holds. The results are compared and
   mixed, and x % 4 scaled by 1e9 is converted back to int: when x % 4 is
   3 or -3 that value is outside int's range and the conversion is
   undefined (C11 6.3.1.4p1), so those inputs are undefined */
int float_convert(int x) {
    double d = x;
    float f = (float)x;
    double a = d < 0 ? -d : d;
    unsigned long long u = (unsigned long long)a;
    double du = (double)u;
    float fu = (float)u;
    long long lf = (long long)f;
    long long err = lf - x;
    int half = (int)(du / 2.0);
    int fhalf = (int)(fu / 2.0f);
    int r = 0;
    unsigned h;
    int sc;
    r += d == (double)f;
    r += 2 * (du == a);
    r += 4 * ((double)fu >= a);
    r += 8 * (lf == (long long)x);
    r += 16 * ((float)d == f);
    r += 32 * (half == fhalf);
    r += 64 * (f < d);
    /* the scale that leaves int's range */
    sc = (int)((double)(x % 4) * 1e9 + ((double)fu * 0.5 + d / 3.0) / 1e9);
    h = (unsigned)r;
    h = h * 31u + (unsigned)(err + 128);
    h = h * 31u + (unsigned)half;
    h = h * 31u + (unsigned)fhalf;
    h = h * 31u + (unsigned)sc;
    return (int)(h >> 1);
}
