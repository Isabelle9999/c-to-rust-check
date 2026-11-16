/* surface | char_trie | int char_trie(int a, int b) */
/* adapted; see THIRD_PARTY_NOTICES. trie_alloc, trie_walk, trie_del and
   trie_free are upstream's, with struct trie_edge and trie from the header,
   with these changes: the four functions and two types renamed, dropping
   the prefix upstream's names take from the project's name, the macros
   SZ_MAX, MIN and INT_MAX expanded to what they give, NULL written 0, the
   header's comment on idxpool dropped, size_t declared here as glibc gives
   it on x86-64 and malloc, calloc and free declared here instead of by
   <stdlib.h>, <stddef.h>, <limits.h> and <errno.h>. errno is dropped, each
   `errno = ...;` with it. trie_alloc's gotos to its three labels become
   early returns that free what was allocated before them, in the order the
   labels did. one upstream defect is fixed, since a corpus program may not
   leak: upstream's trie_del sets the bucket head to NULL when the deleted
   edge is its bucket's first, which drops every later edge in that bucket
   from the table, so trie_free never frees them and they leak; here
   trie_del sets it to `p->next`, the next edge. the entry char_trie is
   new: it allocates a trie of 32 to 64 nodes (at least 2, since one node
   gives ecap 0 and trie_walk would take h modulo 0) over an alphabet of 4
   to 26, inserts words of symbols from a and b with creat set, looks words
   up with creat clear, deletes some words' last edges, inserts more words
   so freed indexes come back from the pool, and folds every index walked
   to and the count of -1 results into a nonnegative int, then frees the
   trie */
typedef unsigned long size_t;

void *malloc(size_t);
void *calloc(size_t, size_t);
void free(void *);

struct trie_edge {
	struct trie_edge *next;
	int from, sym, to;
};

typedef struct {
	struct trie_edge **etab;
	int *idxpool, *idxptr, idxmax;
	int maxn, alphsz, ecap;
} trie;

trie *trie_alloc(size_t n, size_t m)
{
	trie *tr;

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

int trie_walk(trie *tr, int from, int sym, int creat)
{
	struct trie_edge *p;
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
		if (tr->idxptr != tr->idxpool)
			p->to = *--tr->idxptr;
		else
			p->to = tr->idxmax++;
		return p->to;
	}
	return -1;
}

void trie_del(trie *tr, int from, int sym)
{
	struct trie_edge *p, *q;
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
	*tr->idxptr++ = p->to;
	free(p);
}

void trie_free(trie *tr)
{
	struct trie_edge *p, *q;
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
static unsigned word(trie *tr, unsigned s, int creat, unsigned *h,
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
		node = trie_walk(tr, node, c, creat);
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
	trie *tr = trie_alloc(32 + ua % 33u, 4 + ub % 23u);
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
			trie_del(tr, from[j], sym[j]);
	for (j = 0; j < 6; j++) {
		int f, c;
		s = word(tr, s, 1, &h, &fails, &f, &c);
	}
	h = h * 31u + (unsigned)fails;
	trie_free(tr);
	return (int)(h >> 1);
}
