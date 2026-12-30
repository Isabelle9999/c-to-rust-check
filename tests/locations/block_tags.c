/* structs and unions defined in a block: a tag has its block's scope
   (C11 6.2.1p4), hides an outer one and is a type of its own */
#include <stddef.h>

struct tag {
  char c[3];
};

/* several declarators, one type, at file scope too */
struct pair {
  int x, y;
} left = {1, 2}, right;

static struct {
  int n;
} one = {5}, two;

int third(struct tag *t) { return t->c[2]; }

int f(int k) {
  if (k == 0) {
    /* an untagged union read as bits */
    union {
      float f;
      unsigned u;
    } v;
    v.f = 1.5f;
    return (int)(v.u >> 20);
  }
  if (k == 1) {
    /* sibling blocks, one tag */
    int r = 0;
    {
      struct s {
        int a, b;
      } v = {3, 4};
      r += v.a * 10 + v.b;
    }
    {
      struct s {
        char c;
      } v = {5};
      r = r * 100 + v.c * 10 + (int)sizeof(struct s);
    }
    return r;
  }
  if (k == 2) {
    /* hidden in the block, back after it */
    int r = (int)sizeof(struct tag);
    {
      struct tag *outer = 0;
      r = r * 100 + (int)sizeof *outer;
      struct tag {
        double d;
      } v = {2.0};
      r = r * 100 + (int)sizeof(struct tag) + (int)v.d;
    }
    struct tag w = {{7, 8, 9}};
    return r * 10 + (int)sizeof(struct tag) + w.c[2];
  }
  if (k == 3) {
    /* a lone declaration hides too, its definition after its use */
    struct tag;
    struct node {
      struct tag *t;
      struct node *next;
    };
    struct tag {
      int v;
    } a = {20}, b = {22};
    struct node n2 = {&b, 0}, n1 = {&a, &n2};
    int r = 0;
    for (struct node *p = &n1; p; p = p->next) r += p->t->v;
    return r;
  }
  if (k == 4) {
    /* a nested definition's tag is in the same scope */
    struct out {
      struct in {
        int i;
      } a, b;
      int z;
    } o = {{1}, {2}, 3};
    struct in j = o.b;
    o.a = j;
    return o.a.i * 100 + o.z * 10 + (int)sizeof(struct in);
  }
  if (k == 5) {
    /* a static of a block's type */
    int r = 0;
    for (int i = 0; i < 3; i++) {
      static struct cnt {
        int n;
        char c;
      } s = {10, 1};
      s.n += s.c;
      struct cnt *p = &s;
      r = p->n;
    }
    return r;
  }
  if (k == 6) {
    /* a compound literal, a sizeof, an offsetof and a cast */
    int r = (struct lit { int a, b; }){k, 7}.b;
    struct lit m = {1, r};
    r = r * 100 + (int)sizeof(struct sz { int a[5]; });
    r = r * 10 + (int)offsetof(struct sz, a[1]);
    void *q = &m;
    return r * 10 + ((struct lit *)q)->b;
  }
  if (k == 7) {
    /* a condition's tag, in the body too, gone after the loop */
    int r = 0;
    while (r < (int)sizeof(struct tag { int a[4]; })) {
      struct tag v = {{r, 2, 3, 4}};
      r += v.a[1] + (int)sizeof(struct tag);
    }
    if (sizeof(struct tag { int a[2]; }) == 8)
      r = r * 10 + (int)sizeof(struct tag);
    else
      r = -(int)sizeof(struct tag);
    return r * 10 + (int)sizeof(struct tag);
  }
  if (k == 8) {
    /* a do's condition is outside its body, a for's body in the for */
    int r = 0;
    do {
      struct tag {
        int a[5];
      } v = {{1}};
      r += v.a[0] + (int)sizeof v;
    } while (r < (int)sizeof(struct tag) * 10);
    for (struct it {
           int i, n;
         } s = {0, 3};
         s.i < s.n; s.i++) {
      struct it t = s;
      r += t.i;
    }
    return r;
  }
  if (k == 9) {
    /* a switch body's tag, in each case */
    int r = 0;
    switch (sizeof(struct tag)) {
      struct arm {
        int a, b;
      };
    case 3:
      r = 1;
      struct arm v;
      v.a = 4;
      v.b = 5;
      r += v.a * v.b;
      break;
    default:
      r = (int)sizeof(struct arm);
    }
    return r;
  }
  if (k == 10) {
    /* several declarators, tagged and not, here and at file scope */
    struct t {
      int x;
    } a, b = {6}, *p = &a, c[2] = {{1}, {2}};
    a = b;
    c[1] = *p;
    union {
      int i;
      char c;
    } u, w = {9};
    u = w;
    right = left;
    two = one;
    return a.x * 10000 + c[1].x * 1000 + u.i * 100 + right.y * 10 + two.n;
  }
  if (k == 11) {
    /* lengths and arms read in order: the outer tag, then the inner */
    struct tag o[sizeof(struct tag { int x; })][sizeof(struct tag)];
    int r = (int)(sizeof o / sizeof o[0][0]) * 10 + (int)sizeof o[0][0];
    {
      r = r * 10 + (int)(k ? sizeof(struct tag { double d; }) : sizeof(struct tag));
    }
    return r;
  }
  if (k == 12) {
    /* a pointer to a function, an assertion, a function declared here */
    struct arg {
      int v;
    };
    int (*fp)(struct arg *, int) = 0;
    _Static_assert(sizeof(struct arg) == 4, "");
    int third(struct tag *);
    struct tag t = {{1, 2, 3}};
    struct arg z = {fp == 0};
    return z.v * 10 + third(&t);
  }
  return -1;
}
