/* surface | sparse_bits | int sparse_bits(int a, int b) */
/* adapted; see THIRD_PARTY_NOTICES. hash_fnv1a, popcount_32 and
   position_to_offset are upstream's: a 64-bit FNV-1a hash of klen bytes,
   a 32-bit population count, and the count of set bits below a position
   in a bitmap of uint32_t words. the changes: the `const` on hash_fnv1a's
   and position_to_offset's result types dropped (a qualifier there has no
   effect, and gcc warns of it), the macro BITCHUNK_SIZE expanded to its
   definition `(sizeof(uint32_t) * 8)`, upstream's comments dropped, and
   size_t, uint32_t, uint64_t and uint8_t declared here as glibc gives
   them on x86-64 instead of by <stdlib.h> and <inttypes.h>. the entry
   sparse_bits is new: it builds a bitmap of four words from a and b, sums
   position_to_offset over the positions below 128 the inputs pick, adds
   popcount_32 of both inputs, and hashes a char key of at most 32 bytes,
   since hash_fnv1a's uint8_t counter wraps past 255 */
typedef unsigned long size_t;
typedef unsigned int uint32_t;
typedef unsigned long uint64_t;
typedef unsigned char uint8_t;

static uint64_t hash_fnv1a(const char *key, const size_t klen) {
	static const uint64_t fnv_prime = 1099511628211ULL;
	static const uint64_t fnv_offset_bias = 14695981039346656037ULL;

	const int iterations = klen;

	uint8_t i;
	uint64_t hash = fnv_offset_bias;

	for(i = 0; i < iterations; i++) {
		hash = hash ^ key[i];
		hash = hash * fnv_prime;
	}

	return hash;
}

static inline uint32_t popcount_32(uint32_t x) {
	const uint32_t m1 = 0x55555555;
	const uint32_t m2 = 0x33333333;
	const uint32_t m4 = 0x0f0f0f0f;
	x -= (x >> 1) & m1;
	x = (x & m2) + ((x >> 2) & m2);
	x = (x + (x >> 4)) & m4;
	x += x >>  8;
	return (x + (x >> 16)) & 0x3f;
}

static uint32_t position_to_offset(const uint32_t *bitmap,
									   const uint32_t position) {
	uint32_t retval = 0;
	uint32_t pos = position;
	uint32_t bitmap_iter = 0;

	for (; pos >= (sizeof(uint32_t) * 8); pos -= (sizeof(uint32_t) * 8))
		retval += popcount_32(bitmap[bitmap_iter++]);

	return retval + popcount_32(bitmap[bitmap_iter] & (((uint32_t)1 << pos) - 1u));
}

int sparse_bits(int a, int b) {
    uint32_t ua = (unsigned)a;
    uint32_t ub = (unsigned)b;
    uint32_t bitmap[4];
    char key[32];
    uint32_t sum = 0;
    uint32_t pos;
    uint32_t i;
    uint64_t h;
    bitmap[0] = ua;
    bitmap[1] = ub;
    bitmap[2] = ua ^ ub;
    bitmap[3] = ua & ~ub;
    for (pos = ua & 7u; pos < 128u; pos += 1u + ((ub >> (pos & 15u)) & 7u))
        sum += position_to_offset(bitmap, pos);
    sum += popcount_32(ua) + popcount_32(ub);
    for (i = 0; i < 32u; i++)
        key[i] = (char)((ua >> (i & 15u)) ^ (ub << (i & 7u)));
    h = hash_fnv1a(key, (ua >> 3) & 31u);
    h = h ^ hash_fnv1a(key, 32);
    return (int)((sum ^ (uint32_t)h ^ (uint32_t)(h >> 32)) & 0x7fffffffu);
}
