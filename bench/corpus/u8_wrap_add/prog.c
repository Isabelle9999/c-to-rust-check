/* core | u8_wrap_add | int u8_wrap_add(int a, int b) */
/* hand-written: unsigned char addition wraparound (255+1 wraps to 0),
   well-defined in C (unsigned arithmetic is always modular, never UB). */
int u8_wrap_add(int a, int b) {
    unsigned char ua;
    unsigned char ub;
    unsigned char r;
    ua = (unsigned char)a;
    ub = (unsigned char)b;
    r = (unsigned char)(ua + ub);
    return (int)r;
}
