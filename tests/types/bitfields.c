typedef unsigned int flags_t;
enum mode { OFF, ON, AUTO };

struct hdr {
    unsigned int ver : 4;
    unsigned int len : 4;
    int : 0;
    signed int tag : 7;
    int : 3;
    _Bool ok : 1;
    flags_t fl : 2 * 3;
    enum mode m : 2;
    char c : 3;
    short s : 9;
    long long big : 40;
    int after;
};

union word {
    unsigned int lo : 16;
    int whole;
};

struct hdr *f_hdr(struct hdr *p) { return p; }
const struct hdr *f_const_hdr(const struct hdr *p) { return p; }
union word *f_word(union word *p) { return p; }
int f_null(struct hdr *p, union word *q) { return (p == 0) + (q != 0); }
