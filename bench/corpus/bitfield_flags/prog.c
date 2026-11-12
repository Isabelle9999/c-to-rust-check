/* surface | bitfield_flags | int bitfield_flags(int a, int b) */
/* hand-written: the status word a device driver or a protocol decoder
   keeps, one-bit flags, small counters, a signed delta and level, an
   unnamed pad and a zero-width field that closes the first unit, packed
   into bit-fields; decoded from a, updated per chunk of b by flag ors,
   increments and compound assignments that wrap at the fields' widths,
   copied whole halfway and folded into a checksum of the fields read back
   from both copies */
struct status {
    unsigned int ready : 1;
    unsigned int error : 1;
    _Bool busy : 1;
    unsigned int : 2;
    unsigned int retries : 3;
    unsigned int seq : 6;
    signed int delta : 5;
    int level : 7;
    unsigned int : 0;
    unsigned int code : 12;
    unsigned int mode : 4;
    unsigned int flags : 8;
};

static void decode(struct status *s, unsigned w) {
    s->ready = w & 1u;
    s->error = w >> 1 & 1u;
    s->busy = (w >> 2 & 1u) != 0;
    s->retries = w >> 3 & 7u;
    s->seq = w >> 6 & 63u;
    s->mode = w >> 12 & 15u;
    s->delta = (int)(w >> 16 & 31u) - 16;
    s->level = (int)(w >> 21 & 63u) - 32;
    s->code = w >> 20 & 4095u;
    s->flags = 0;
}

static unsigned fold(const struct status *s) {
    unsigned h = 17u;
    h = h * 31u + s->ready;
    h = h * 31u + s->error;
    h = h * 31u + s->busy;
    h = h * 31u + s->retries;
    h = h * 31u + s->seq;
    h = h * 31u + (unsigned)s->delta;
    h = h * 31u + (unsigned)s->level;
    h = h * 31u + s->code;
    h = h * 31u + s->mode;
    h = h * 31u + s->flags;
    h = h * 31u + (unsigned)(s->delta < 0) + (unsigned)(s->level < 0) * 2u;
    return h;
}

int bitfield_flags(int a, int b) {
    struct status s = {0, 0, 0, 0, 0, 0, 0, 0, 0, 0};
    struct status snap = {0, 0, 0, 0, 0, 0, 0, 0, 0, 0};
    unsigned v = (unsigned)b;
    decode(&s, (unsigned)a);
    for (int i = 0; i < 6; i++) {
        unsigned c = v >> (5 * i) & 31u;
        s.flags = s.flags | 1u << (c & 7u);
        if (c & 8u) s.error = 1;
        s.ready = s.ready ^ (c & 1u);
        if (s.busy) s.busy = 0;
        else s.busy = c > 15u;
        s.retries++;
        ++s.seq;
        s.seq += c * 3u;
        s.delta += (int)c - 9;
        s.level -= (int)(c & 7u) * 5;
        s.code = s.code * 5u + c;
        s.mode += 3;
        if (i == 2) snap = s;
    }
    return (int)((fold(&s) ^ fold(&snap) * 7u) >> 1);
}
