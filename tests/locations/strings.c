/* string literals: read-only arrays of char with static storage, a
   character array initialized from one, and the bytes of their escapes */
struct rec {
  char name[6];
  const char *tag;
};

static const char *greet = "hi" "!";
static char word[] = "word";
static struct rec recs[] = {{"ab", "x"}, {"cdefgh", 0}};

static int len(const char *s) {
  int n = 0;
  while (s[n]) n++;
  return n;
}

int f(int i) {
  if (i == 0) {
    char *s = "ab";
    s[1] = 'z';
    return s[0];
  }
  if (i == 1) {
    char a[] = "a\x31" "2\1234\0z";
    char b[3] = "abc";
    char c[2][4] = {"ab", {"c"}};
    return (int)sizeof a * 1000 + a[1] + a[2] + a[3] + a[4] + a[6] + b[2] + c[1][0] + c[1][1] + c[0][3];
  }
  if (i == 2) {
    const char *p = "hello" + 1;
    char (*q)[4] = &"abc";
    return len(p) * 1000 + *p + (*q)[2] + (int)sizeof "abc" + "xyz"[2];
  }
  if (i == 3) {
    char w[8] = {'a', 'b', 'c'};
    w[1] = word[0];
    word[0] = 'W';
    return len(greet) * 1000 + greet[2] + recs[0].name[1] + recs[0].tag[0] + recs[1].name[5] +
           (recs[1].tag == 0) + w[1] + word[0] + (int)sizeof word;
  }
  if (i == 4) {
    struct rec r = {.tag = "t", .name = "nm"};
    r.name[2] = r.tag[0];
    return r.name[0] + r.name[2] + r.name[5];
  }
  return 0;
}
