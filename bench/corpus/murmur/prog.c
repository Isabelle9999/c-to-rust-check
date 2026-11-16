/* surface | murmur | int murmur(int a, int b) */
/* adapted; see THIRD_PARTY_NOTICES. murmurhash is upstream's, a 32-bit
   hash of len bytes from key, with these changes: the branch that reads
   each chunk through htole32 dropped (x86-64 is little-endian, so
   upstream does not take it), every `x ^= y` written `x = x ^ y`, NULL
   written 0, a fall-through comment before `case 2:` and `case 1:`,
   upstream's comments dropped, and uint32_t and uint8_t declared here as
   glibc gives them on x86-64 instead of by <stdint.h>. the entry murmur
   is new: it hashes two keys of lengths a & 31 and (a >> 5) & 31, so
   every `len & 3` case runs, seeded from b. each key is a block from
   malloc filled by character stores, not a char array: murmurhash reads
   the key in uint32_t chunks, which 6.5p7 refuses for a declared char
   array, while allocated bytes written by character stores have no
   effective type, and malloc's 16-byte alignment keeps the cast to
   `const uint32_t *` aligned. both blocks are freed */
typedef unsigned int uint32_t;
typedef unsigned char uint8_t;

void *malloc(unsigned long);
void free(void *);

uint32_t murmurhash (const char *key, uint32_t len, uint32_t seed) {
  uint32_t c1 = 0xcc9e2d51;
  uint32_t c2 = 0x1b873593;
  uint32_t r1 = 15;
  uint32_t r2 = 13;
  uint32_t m = 5;
  uint32_t n = 0xe6546b64;
  uint32_t h = 0;
  uint32_t k = 0;
  uint8_t *d = (uint8_t *) key;
  const uint32_t *chunks = 0;
  const uint8_t *tail = 0;
  int i = 0;
  int l = len / 4;

  h = seed;

  chunks = (const uint32_t *) (d + l * 4);
  tail = (const uint8_t *) (d + l * 4);

  for (i = -l; i != 0; ++i) {
    k = chunks[i];

    k *= c1;
    k = (k << r1) | (k >> (32 - r1));
    k *= c2;

    h = h ^ k;
    h = (h << r2) | (h >> (32 - r2));
    h = h * m + n;
  }

  k = 0;

  switch (len & 3) {
    case 3: k = k ^ (tail[2] << 16);
    /* fall through */
    case 2: k = k ^ (tail[1] << 8);

    /* fall through */
    case 1:
      k = k ^ tail[0];
      k *= c1;
      k = (k << r1) | (k >> (32 - r1));
      k *= c2;
      h = h ^ k;
  }

  h = h ^ len;

  h = h ^ (h >> 16);
  h *= 0x85ebca6b;
  h = h ^ (h >> 13);
  h *= 0xc2b2ae35;
  h = h ^ (h >> 16);

  return h;
}

static uint32_t hash_one(uint32_t len, uint32_t x, uint32_t seed) {
    char *key = malloc(len);
    uint32_t i;
    uint32_t h;
    if (key == 0)
        return 0;
    for (i = 0; i < len; i++)
        key[i] = (char)((x >> (i & 7)) + seed * i);
    h = murmurhash(key, len, seed);
    free(key);
    return h;
}

int murmur(int a, int b) {
    uint32_t ua = (unsigned)a;
    uint32_t ub = (unsigned)b;
    uint32_t h = hash_one(ua & 31u, ua, ub);
    h = h ^ hash_one((ua >> 5) & 31u, ua ^ ub, ub + 1u);
    return (int)(h >> 1);
}
