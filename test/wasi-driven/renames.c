/* A rename for each pair of its arguments, the way test/wasi-driven/renames.py
   asks for them:

     renames OLD NEW [OLD NEW ...]

   The n-th pair is renamed below the directory named n in the first
   preopened one, by path_rename itself -- no library reads the names on
   the way -- and the errno it answers is printed, one a line. */
#include <stdio.h>
#include <wasi/api.h>

int main(int argc, char **argv) {
  for (int i = 1, n = 0; i + 1 < argc; i += 2, n++) {
    char from[512], to[512];
    snprintf(from, sizeof from, "%d/%s", n, argv[i]);
    snprintf(to, sizeof to, "%d/%s", n, argv[i + 1]);
    printf("%u\n", (unsigned)__wasi_path_rename(3, from, 3, to));
  }
  return 0;
}
