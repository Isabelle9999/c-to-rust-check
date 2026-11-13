/* surface | vec_ops | int vec_ops(int a, int b) */
/* adapted; see THIRD_PARTY_NOTICES. vec_expand_, vec_reserve_,
   vec_compact_ and vec_swap_ are upstream's, with these changes: NULL
   written 0, upstream's comments dropped, realloc and free declared here
   instead of by <stdlib.h>, and the header's vec_t(char), its
   vec_char_t, written out as the typedef'd anonymous struct it expands to.
   the macros vec_unpack_, vec_init, vec_deinit, vec_push, vec_pop,
   vec_swap, vec_reserve and vec_compact are expanded by hand at each use,
   as statements: vec_push's `?:` and commas become an if, its
   `data[length++] = val` and vec_pop's `data[--length]` each split so the
   length steps in a statement of its own, after the store and before the
   read (this semantics' 6.5p2 check would otherwise snapshot the length's
   address, which the corpus keeps out), and vec_init's
   memset a loop storing zero through unsigned char *, whose zero bytes read
   back as a null data pointer. the element type is char, so vec_unpack_'s
   `(char **)&(v)->data` is the data member's own type: with any other
   element type the functions store and load a T * object through a char *
   lvalue, which 6.5p7 makes undefined and detection mode traps. the entry
   vec_ops is new: it pushes 1 to 40 chars from a, reserves a capacity from
   b, swaps pairs of positions from b, pops some, compacts, and folds the
   elements left with the length and capacity into a nonnegative int, then
   frees the data through vec_deinit */
void *realloc(void *, unsigned long);
void free(void *);

typedef struct { char *data; int length, capacity; } vec_char_t;

int vec_expand_(char **data, int *length, int *capacity, int memsz) {
  if (*length + 1 > *capacity) {
    void *ptr;
    int n = (*capacity == 0) ? 1 : *capacity << 1;
    ptr = realloc(*data, n * memsz);
    if (ptr == 0) return -1;
    *data = ptr;
    *capacity = n;
  }
  return 0;
}


int vec_reserve_(char **data, int *length, int *capacity, int memsz, int n) {
  (void) length;
  if (n > *capacity) {
    void *ptr = realloc(*data, n * memsz);
    if (ptr == 0) return -1;
    *data = ptr;
    *capacity = n;
  }
  return 0;
}


int vec_compact_(char **data, int *length, int *capacity, int memsz) {
  if (*length == 0) {
    free(*data);
    *data = 0;
    *capacity = 0;
    return 0;
  } else {
    void *ptr;
    int n = *length;
    ptr = realloc(*data, n * memsz);
    if (ptr == 0) return -1;
    *capacity = n;
    *data = ptr;
  }
  return 0;
}


void vec_swap_(char **data, int *length, int *capacity, int memsz,
               int idx1, int idx2
) {
  unsigned char *a, *b, tmp;
  int count;
  (void) length;
  (void) capacity;
  if (idx1 == idx2) return;
  a = (unsigned char*) *data + idx1 * memsz;
  b = (unsigned char*) *data + idx2 * memsz;
  count = memsz;
  while (count--) {
    tmp = *a;
    *a = *b;
    *b = tmp;
    a++, b++;
  }
}

int vec_ops(int a, int b) {
  unsigned ua = (unsigned)a;
  unsigned ub = (unsigned)b;
  vec_char_t vec;
  vec_char_t *v = &vec;
  unsigned long k;
  unsigned h = 2166136261u;
  int n = 1 + (int)(ua % 40u);
  int i;
  int st = 0;
  for (k = 0; k < sizeof(*(v)); k++) ((unsigned char *)(v))[k] = 0;
  for (i = 0; i < n; i++) {
    char val = (char)((ua >> (i % 24)) + (unsigned)i * 7u);
    if (!vec_expand_((char**)&(v)->data, &(v)->length, &(v)->capacity, sizeof(*(v)->data))) {
      (v)->data[(v)->length] = (val);
      (v)->length++;
    }
  }
  st = st * 4 + 1 + vec_reserve_((char**)&(v)->data, &(v)->length, &(v)->capacity, sizeof(*(v)->data), (int)(ub & 63u));
  h = (h ^ (unsigned)v->capacity) * 16777619u;
  for (i = 0; i < (int)((ub >> 6) & 7u); i++) {
    int i1 = (int)((ub >> (9 + i)) % (unsigned)v->length);
    int i2 = (int)((ub * (unsigned)(i + 3) >> 4) % (unsigned)v->length);
    vec_swap_((char**)&(v)->data, &(v)->length, &(v)->capacity, sizeof(*(v)->data), i1, i2);
  }
  k = (ub >> 20) % (unsigned)(v->length + 1);
  while (k > 0) {
    --(v)->length;
    h = (h ^ (unsigned char)(v)->data[(v)->length]) * 16777619u;
    k--;
  }
  st = st * 4 + 1 + vec_compact_((char**)&(v)->data, &(v)->length, &(v)->capacity, sizeof(*(v)->data));
  for (i = 0; i < v->length; i++)
    h = (h ^ (unsigned char)v->data[i]) * 16777619u;
  h = h * 31u + (unsigned)v->length;
  h = h * 31u + (unsigned)v->capacity;
  h = h * 31u + (unsigned)st;
  free((v)->data);
  for (k = 0; k < sizeof(*(v)); k++) ((unsigned char *)(v))[k] = 0;
  return (int)(h >> 1);
}
