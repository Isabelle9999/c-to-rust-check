/* core | u16_mul_wrap | int u16_mul_wrap(int a, int b) */
/* hand-written: unsigned short multiplication wraparound mod 65536.
   domain bounded so the intermediate product (computed in promoted int)
   never exceeds INT_MAX, which would be signed-overflow UB before the
   result is narrowed back to unsigned short. */
int u16_mul_wrap(int a, int b) {
    unsigned short ua;
    unsigned short ub;
    unsigned short r;
    ua = (unsigned short)a;
    ub = (unsigned short)b;
    r = (unsigned short)(ua * ub);
    return (int)r;
}
