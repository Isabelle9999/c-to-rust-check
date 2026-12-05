#include <stdio.h>

/* with an argument, two writes in no order, a note; without, a line on
   stderr, then an index of argv[argc], a null pointer */
int main(int argc, char **argv) {
  if (argc > 1) return putchar('a') + puts("b") - 99;
  fputs("so far\n", stderr);
  return argv[argc][0];
}
