/* surface | sizeof_consts | int sizeof_consts(int k) */
/* hand-written: sizeof e as an integer constant expression in array
   lengths, case labels, enumeration values, bit-field widths, static
   assertions and designators, sizing an object, a member, a string
   literal, and an array whose initializer gives its length */
static const short primes[] = {2, 3, 5, 7, 11, 13, 17};
static long acc;

enum Sizes {
    NPRIMES = sizeof primes / sizeof primes[0],
    WORD = sizeof acc,
    TAG = sizeof "tag!"
};
_Static_assert(NPRIMES == 7, "seven primes");

struct Packet {
    unsigned int kind : sizeof "kind";
    unsigned int len : sizeof acc;
    unsigned char body[sizeof primes];
};

int sizeof_consts(int k) {
    struct Packet pk = {0};
    long x = k;
    int m = k < 0 ? -k : k;
    char buf[sizeof x + sizeof k];
    int table[16] = {[sizeof pk.body] = 100, [sizeof x] = 50, [sizeof "ab"] = 3};
    int s = 0;
    _Static_assert(sizeof pk.body == 14, "body");
    pk.kind = (unsigned int)k & 31;
    pk.len = (unsigned int)(x * WORD) & 255;
    for (int i = 0; i < (int)sizeof buf; i++)
        buf[i] = (char)(i * 3 + k);
    pk.body[m % sizeof pk.body] = (unsigned char)m;
    switch (k) {
    case sizeof x:
        s = table[8];
        break;
    case sizeof k:
        s = table[3];
        break;
    case sizeof primes:
        s = table[14];
        break;
    case sizeof pk.body + sizeof "x":
        s = -1;
        break;
    case TAG:
        s = primes[k % NPRIMES] + (int)acc;
        break;
    default:
        s = buf[m % sizeof buf] + primes[m % NPRIMES] + pk.body[m % sizeof pk.body];
    }
    return s * 1000 + (int)pk.kind * 10 + (int)pk.len % 10;
}
