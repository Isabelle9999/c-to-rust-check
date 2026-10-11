/* surface | operator_types | int operator_types(int x) */
/* hand-written: result types the usual arithmetic conversions do not
   decide: shifts (C11 6.5.7p3) and <, &&, ! (6.5.8p6, 6.5.13p3,
   6.5.3.3p5). each flag is 1 under the C rule and 0 if that one operator
   gets the wrong type; destinations are wide enough to keep the difference.
   f1: unsigned int << long long count wraps in unsigned int
   f2: negative int >> unsigned long long count stays negative
   f3, f4, f5: ua < ub, ua && ub and !ua are int, so in unsigned long long
   r - 2 wraps
   f6: (c ? (ua < ub) : -1) has type int, so -1 stays negative */
int operator_types(int x) {
    int m = x < 0 ? -x : x;

    long long cnt1 = (long long)(m % 3) + 1;
    unsigned int u = 3000000000u + (unsigned int)m;
    unsigned long long r1 = u << cnt1;
    int f1 = r1 <= 4294967295ULL;

    unsigned long long cnt2 = (unsigned long long)(m % 3) + 1;
    int neg = -100 - m;
    long long r2 = neg >> cnt2;
    int f2 = r2 < 0;

    unsigned long long ua = 1000ULL + (unsigned long long)m;
    unsigned long long ub = 2000ULL + (unsigned long long)m;
    unsigned long long r3 = ua < ub;
    unsigned long long r4 = ua && ub;
    unsigned long long r5 = !ua;
    int f3 = r3 - 2 > 1000;
    int f4 = r4 - 2 > 1000;
    int f5 = r5 - 2 > 1000;

    int c = m % 2;
    int f6 = (c ? (ua < ub) : -1) < 0;

    return f1 + 2 * f2 + 4 * f3 + 8 * f4 + 16 * f5 + 32 * f6
         + 64 * (int)(r1 % 1000);
}
