/* surface | buffer_grow | int buffer_grow(int a, int b) */
/* adapted; see THIRD_PARTY_NOTICES. buffer_new_with_size, buffer_resize
   and buffer_free are upstream's, with buffer_t from the header, with these
   changes: the nearest_multiple_of macro expanded at its one use in
   buffer_resize, each chained assignment `x = y = e` written as two
   statements, `y = e;` then `x = y;` (this semantics' 6.5p2 check would
   otherwise snapshot y's address, which the corpus keeps out), NULL
   written 0, `buffer_t *` kept on the line of each
   function name, upstream's comments dropped, and size_t declared here as
   glibc gives it on x86-64 and malloc, calloc, realloc and free declared
   here instead of by <stdlib.h>. the entry buffer_grow is new: it makes a
   buffer of 0 to 64 bytes from a, writes bytes from b into part of it,
   resizes it once or twice to sizes from b, each rounded up to a multiple
   of 1024 (0 stays 0, a one-byte block), and folds the bytes it wrote, the
   zeros calloc gave and the terminator each resize stores, never a byte
   realloc added, with the lengths and the resize statuses, into a
   nonnegative int, then frees the buffer */
typedef unsigned long size_t;

void *malloc(size_t);
void *calloc(size_t, size_t);
void *realloc(void *, size_t);
void free(void *);

typedef struct {
  size_t len;
  char *alloc;
  char *data;
} buffer_t;

buffer_t *
buffer_new_with_size(size_t n) {
  buffer_t *self = malloc(sizeof(buffer_t));
  if (!self) return 0;
  self->len = n;
  self->alloc = calloc(n + 1, 1);
  self->data = self->alloc;
  return self;
}

void
buffer_free(buffer_t *self) {
  free(self->alloc);
  free(self);
}

int
buffer_resize(buffer_t *self, size_t n) {
  n = (((n) + ((1024) - 1)) & ~((1024) - 1));
  self->len = n;
  self->data = realloc(self->alloc, n + 1);
  self->alloc = self->data;
  if (!self->alloc) return -1;
  self->alloc[n] = '\0';
  return 0;
}

/* bytes below lim, then the terminator */
static unsigned fold(buffer_t *self, size_t lim, unsigned h) {
  size_t i;
  for (i = 0; i < lim && i < self->len; i++)
    h = (h ^ (unsigned char)self->data[i]) * 16777619u;
  h = (h ^ (unsigned char)self->data[self->len]) * 16777619u;
  return h * 31u + (unsigned)self->len;
}

int buffer_grow(int a, int b) {
  unsigned ua = (unsigned)a;
  unsigned ub = (unsigned)b;
  size_t n = ua % 65u;
  size_t w = (ub >> 8) % (n + 1);
  size_t i;
  size_t lim = n + 1;
  unsigned h = 2166136261u;
  int st;
  buffer_t *buf = buffer_new_with_size(n);
  if (!buf) return -1;
  for (i = 0; i < w; i++)
    buf->data[i] = (char)(((ub >> (i & 7)) + i * 37u) & 255u);
  h = fold(buf, lim, h);
  st = buffer_resize(buf, ub & 0xfffu);
  if (buf->len + 1 < lim) lim = buf->len + 1;
  h = fold(buf, lim, h) * 3u + (unsigned)(st + 1);
  if (ub & 0x10000u) {
    st = buffer_resize(buf, (ub >> 17) & 0xfffu);
    if (buf->len + 1 < lim) lim = buf->len + 1;
    h = fold(buf, lim, h) * 3u + (unsigned)(st + 1);
  }
  buffer_free(buf);
  return (int)(h >> 1);
}
