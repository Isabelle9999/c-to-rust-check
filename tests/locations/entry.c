#include <stdio.h>
#include <stdlib.h>

/* each argument on its line, then exit */
static void show(int argc, char **argv) {
  for (int i = 0; i < argc; i++) {
    fputs(argv[i], stdout);
    putchar('\n');
  }
  fputs("done\n", stderr);
  exit(argc + 254);
}

int main(int argc, char **argv) {
  show(argc, argv);
  return 0;
}
