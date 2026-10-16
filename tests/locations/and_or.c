/* the right operand of && and || runs only when the left one does not
   decide the result: bump counts its runs, and bump(p) would read
   through a null pointer */
int bump(int *c) { *c = *c + 1; return *c; }
int f(int k) {
  int c = 0;
  int *p = 0;
  int a = k || bump(&c);
  int b = k && bump(&c);
  int d = (k > 1) || (k > 0 && bump(&c) > 0);
  int e = p && bump(p);
  if (k == 3) c = c / (k - 3);
  return a * 1000 + b * 100 + d * 10 + c + e;
}
