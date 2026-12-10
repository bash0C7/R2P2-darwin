/* Feeds a Ruby file to repl_eval and prints what it captured, so a host
 * build can be driven with the exact source the iOS REPL app would send. */
#include <stdio.h>
#include <stdlib.h>
#include "picoruby_bridge.h"

int main(int argc, char **argv) {
  if (argc != 2) { fprintf(stderr, "usage: %s file.rb\n", argv[0]); return 2; }
  FILE *f = fopen(argv[1], "rb");
  if (f == NULL) { perror(argv[1]); return 2; }
  fseek(f, 0, SEEK_END);
  long n = ftell(f);
  rewind(f);
  char *src = (char *)malloc((size_t)n + 1);
  if (src == NULL) { fclose(f); return 2; }
  size_t got = fread(src, 1, (size_t)n, f);
  src[got] = '\0';
  fclose(f);
  char *out = repl_eval(src);
  free(src);
  if (out == NULL) { fprintf(stderr, "repl_eval returned NULL\n"); return 1; }
  fputs(out, stdout);
  free(out);
  return 0;
}
