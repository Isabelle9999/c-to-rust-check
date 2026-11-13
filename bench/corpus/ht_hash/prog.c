/* surface | ht_hash | int ht_hash(int a, int b) */
/* adapted; see THIRD_PARTY_NOTICES. hash_key is upstream's, a 64-bit
   FNV-1a hash of a NUL-terminated key, with these changes: its macros
   FNV_OFFSET and FNV_PRIME expanded to their values, `hash ^= ...` written
   `hash = hash ^ ...`, upstream's comments dropped, and uint64_t declared
   here as glibc gives it on x86-64 instead of by <stdint.h>. the entry
   ht_hash is new: it builds two keys in a local char array from a's and
   b's bytes, of lengths 0 to 16 and with bytes above 127, which hash_key
   reads through unsigned char, hashes them and a string literal key, and
   folds the three 64-bit hashes into a nonnegative int */
typedef unsigned long uint64_t;

static uint64_t hash_key(const char* key) {
    uint64_t hash = 14695981039346656037UL;
    for (const char* p = key; *p; p++) {
        hash = hash ^ (uint64_t)(unsigned char)(*p);
        hash *= 1099511628211UL;
    }
    return hash;
}

static void fill(char *key, unsigned n, unsigned x, unsigned y) {
    unsigned i;
    for (i = 0; i < n; i++) {
        unsigned w = (i & 4) ? y : x;
        unsigned c = (w >> ((i & 3) * 8)) & 255u;
        if (c == 0)
            c = 128u + i;
        key[i] = (char)c;
    }
    key[n] = 0;
}

int ht_hash(int a, int b) {
    char key[17];
    unsigned ua = (unsigned)a;
    unsigned ub = (unsigned)b;
    uint64_t r;
    fill(key, ua % 17u, ua, ub);
    r = hash_key(key);
    fill(key, ub % 17u, ub ^ 0x5a5a5a5au, ua);
    r = r ^ (hash_key(key) >> 7);
    r = r ^ (hash_key("ht") << 3);
    r = r ^ (r >> 32);
    return (int)(r & 0x7fffffffu);
}
