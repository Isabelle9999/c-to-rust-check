/* surface | char_trie | int char_trie(int a, int b) */
/* adapted; see THIRD_PARTY_NOTICES. chtrie_alloc, chtrie_walk, chtrie_del
   and chtrie_free are upstream's, with struct chtrie_edge and chtrie from
   the header, with these changes: the macros SZ_MAX, MIN and INT_MAX
   expanded to what they give, NULL written 0, size_t declared here as
   glibc gives it on x86-64 and malloc, calloc and free declared here
   instead of by <stdlib.h>, <stddef.h>, <limits.h> and <errno.h>. errno is
   dropped, each `errno = ...;` with it. chtrie_alloc's gotos to its three
   labels become early returns that free what was allocated before them, in
   the order the labels did. chtrie_walk's `p->to = *--tr->idxptr` and
   `p->to = tr->idxmax++`, and chtrie_del's `*tr->idxptr++ = p->to`, are
   each split so the member steps in a statement of its own, before the
   read or after the store as the operator puts it (this semantics' 6.5p2
   check would otherwise snapshot the member's address, which the corpus
   keeps out). chtrie_del's `tr->etab[h] = NULL` is fixed to
   `tr->etab[h] = p->next`: as written, deleting a bucket's first edge drops
   every later edge in that bucket from the table, so chtrie_free never
   frees them and they leak. the entry char_trie is new: it allocates a
   trie of 32 to 64 nodes (at least 2, since one node gives ecap 0 and
   chtrie_walk would take h modulo 0) over an alphabet of 4 to 26, inserts
   words of symbols from a and b with creat set, looks words up with creat
   clear, deletes some words' last edges, inserts more words so freed
   indexes come back from the pool, and folds every index walked to and the
   count of -1 results into a nonnegative int, then frees the trie */
typedef unsigned long size_t;

void *malloc(size_t);
void *calloc(size_t, size_t);
void free(void *);

struct chtrie_edge {
	struct chtrie_edge *next;
	int from, sym, to;
};

typedef struct {
	struct chtrie_edge **etab;
	int *idxpool, *idxptr, idxmax;
	int maxn, alphsz, ecap;
} chtrie;

chtrie *chtrie_alloc(size_t n, size_t m)
{
	chtrie *tr;

	if (n < 1) n = 1;
	if (m < 1) m = 1;
	if (n > 2147483647 || m > 2147483647) {
		return 0;
	}
	if (((2147483647)<(((size_t)-1))?(2147483647):(((size_t)-1))) - (n-1) < (n-1) / 3) {
		return 0;
	}
	if (!(tr = calloc(1, sizeof *tr)))
		return 0;
	tr->maxn = n;
	tr->alphsz = m;
	tr->ecap = (n-1) + (n-1)/3;
	if (!(tr->etab = calloc(tr->ecap, sizeof tr->etab[0]))) {
		free(tr);
		return 0;
	}
	if (!(tr->idxpool = calloc(n, sizeof tr->idxpool[0]))) {
		free(tr->etab);
		free(tr);
		return 0;
	}
	tr->idxmax = 1;
	tr->idxptr = tr->idxpool;
	return tr;
}

int chtrie_walk(chtrie *tr, int from, int sym, int creat)
{
	struct chtrie_edge *p;
	unsigned long h;

	h = (unsigned long)from*tr->alphsz + sym;
	h %= tr->ecap;
	for (p = tr->etab[h]; p; p = p->next)
		if (p->from == from && p->sym == sym)
			return p->to;
	if (creat) {
		if (tr->idxptr == tr->idxpool && tr->idxmax >= tr->maxn) {
			return -1;
		}
		if (!(p = malloc(sizeof *p)))
			return -1;
		p->next = tr->etab[h];
		tr->etab[h] = p;
		p->from = from;
		p->sym = sym;
		if (tr->idxptr != tr->idxpool) {
			--tr->idxptr;
			p->to = *tr->idxptr;
		} else {
			p->to = tr->idxmax;
			tr->idxmax++;
		}
		return p->to;
	}
	return -1;
}

void chtrie_del(chtrie *tr, int from, int sym)
{
	struct chtrie_edge *p, *q;
	unsigned long h;

	h = (unsigned long)from*tr->alphsz + sym;
	h %= tr->ecap;
	for (p = tr->etab[h], q = 0; p; q = p, p = p->next)
		if (p->from == from && p->sym == sym)
			break;
	if (!p)
		return;
	if (q)
		q->next = p->next;
	else
		tr->etab[h] = p->next;
	*tr->idxptr = p->to;
	tr->idxptr++;
	free(p);
}

void chtrie_free(chtrie *tr)
{
	struct chtrie_edge *p, *q;
	int i;

	for (i = 0; i < tr->ecap; i++) {
		p = tr->etab[i];
		while (p) {
			q = p->next;
			free(p);
			p = q;
		}
	}
	free(tr->etab);
	free(tr->idxpool);
	free(tr);
}

/* one word from the generator */
static unsigned word(chtrie *tr, unsigned s, int creat, unsigned *h,
                     int *fails, int *from, int *sym)
{
	unsigned len, k;
	int node = 0;
	s = s * 1103515245u + 12345u;
	len = 1 + (s >> 16) % 5u;
	for (k = 0; k < len; k++) {
		int c;
		s = s * 1103515245u + 12345u;
		c = (int)((s >> 16) % (unsigned)tr->alphsz);
		*from = node;
		*sym = c;
		node = chtrie_walk(tr, node, c, creat);
		if (node < 0) {
			(*fails)++;
			break;
		}
		*h = (*h ^ (unsigned)node) * 16777619u;
	}
	return s;
}

int char_trie(int a, int b)
{
	unsigned ua = (unsigned)a;
	unsigned ub = (unsigned)b;
	unsigned h = 2166136261u;
	unsigned s = ua ^ (ub << 7);
	unsigned t;
	int fails = 0;
	int from[10], sym[10];
	int j;
	chtrie *tr = chtrie_alloc(32 + ua % 33u, 4 + ub % 23u);
	if (!tr) return -1;
	t = s;
	for (j = 0; j < 10; j++)
		s = word(tr, s, 1, &h, &fails, &from[j], &sym[j]);
	/* the same words, then others */
	for (j = 0; j < 4; j++) {
		int f, c;
		t = word(tr, t, 0, &h, &fails, &f, &c);
	}
	t = ub ^ 0x5bd1e995u;
	for (j = 0; j < 4; j++) {
		int f, c;
		t = word(tr, t, 0, &h, &fails, &f, &c);
	}
	for (j = 0; j < 10; j++)
		if ((ub >> (j + 8)) & 1u)
			chtrie_del(tr, from[j], sym[j]);
	for (j = 0; j < 6; j++) {
		int f, c;
		s = word(tr, s, 1, &h, &fails, &f, &c);
	}
	h = h * 31u + (unsigned)fails;
	chtrie_free(tr);
	return (int)(h >> 1);
}
