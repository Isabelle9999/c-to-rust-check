/* surface | conv_sites | int conv_sites(int x) */
/* hand-written: exercises the four implicit-conversion sites C11 requires
   (assignment 6.5.16.1, initialization 6.7.9p11, argument passing 6.5.2.2p7,
   return 6.8.6.4p3) plus compound-assignment/incdec's own write-back
   conversion, across narrowing (char, unsigned char, short), widening-then-
   narrowing (int from long long), and the _Bool zero-compare rule (6.3.1.2).
   every narrowed value is derived from the parameter x, never a literal, so
   the oracle's -Werror build never sees a compile-time-constant narrowing
   (which would trip -Woverflow) or an int-to-bool literal narrowing. */
char toChar(int v) { return v; }
unsigned char toUChar(int v) { return v; }
short toShort(int v) { return v; }
int fromLL(long long v) { return v; }
_Bool toBool(int v) { return v; }
_Bool toBoolLL(long long v) { return v; }

int sinkChar(char c) { return c; }
int sinkUChar(unsigned char c) { return c; }
int sinkShort(short s) { return s; }
int sinkBool(_Bool b) { return b; }

int conv_sites(int x) {
    /* initialization site */
    char c_init = x + 300;
    unsigned char uc_init = x - 1;
    short s_init = x + 70000;
    long long big = (long long)x + 3000000000LL;
    int i_init = big;
    _Bool b0_init = x + 0;
    _Bool b2_init = x + 2;
    _Bool b256_init = x + 256;
    long long bigbool = (long long)x + 4294967296LL;
    _Bool bll_init = bigbool;

    /* assignment site */
    char c_asn; c_asn = x + 300;
    unsigned char uc_asn; uc_asn = x - 1;
    short s_asn; s_asn = x + 70000;
    int i_asn; i_asn = big;
    _Bool b_asn; b_asn = x + 2;

    /* argument-passing site: a wide expression narrowed onto the callee's param */
    int a_char  = sinkChar(x + 300);
    int a_uchar = sinkUChar(x - 1);
    int a_short = sinkShort(x + 70000);
    int a_bool  = sinkBool(x + 256);

    /* return site: the callee's return expression narrowed to its own return type */
    int r_char   = toChar(x + 300);
    int r_uchar  = toUChar(x - 1);
    int r_short  = toShort(x + 70000);
    int r_fromll = fromLL(big);
    int r_bool   = toBool(x - 1);
    int r_boolll = toBoolLL(bigbool);

    /* unsigned <- -1, then compared with 0 (6.3.1.3p2: reduced mod 2^32, not sign-extended) */
    unsigned u = x - 1;
    int cmp = (u > 0);

    /* compound assignment / incdec write back through the target's own type */
    c_asn += 200;
    uc_asn++;
    s_asn--;

    /* accumulate as unsigned: the terms above include large truncated
       magnitudes (e.g. i_init, r_fromll), and unsigned overflow is defined
       (wraps mod 2^32) where signed overflow is UB */
    unsigned total = 0;
    total += (unsigned)c_init + (unsigned)uc_init + (unsigned)s_init + (unsigned)i_init;
    total += (unsigned)b0_init + (unsigned)b2_init + (unsigned)b256_init + (unsigned)bll_init;
    total += (unsigned)c_asn + (unsigned)uc_asn + (unsigned)s_asn + (unsigned)i_asn + (unsigned)b_asn;
    total += (unsigned)a_char + (unsigned)a_uchar + (unsigned)a_short + (unsigned)a_bool;
    total += (unsigned)r_char + (unsigned)r_uchar + (unsigned)r_short + (unsigned)r_fromll
           + (unsigned)r_bool + (unsigned)r_boolll;
    total += u + (unsigned)cmp;
    return (int)total;
}
