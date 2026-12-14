/* WASI preview 1, the calls that take a descriptor: a directory listed
   into every size of buffer and from every cookie, a file set to every
   kind of size, the flags and numbers of descriptors, the name of the
   directory given, vectors of several pieces, what poll answers for clocks
   and files, the clocks, and what is no socket.  Every line is what both
   hosts must print.  The program's argument names one section; without
   one it runs them all.

   Where the hosts differ by what each is, the program does not ask, or
   prints one word for both answers:
   - this host has preview 1's rights and wasmtime has none: what a
     descriptor was not opened for is ENOTCAPABLE here and EBADF there
     (`denied`), and fd_fdstat_set_rights is carried out here and ENOTSUP
     there;
   - a path call on a descriptor that is a file is ENOTDIR here and EBADF
     there (`no directory`);
   - wasmtime sets flags on files alone -- a directory's and a standard
     stream's are EBADF there -- and lists `.` and `..` in a directory
     that is gone, which the host's listing here does not have;
   - poll_oneoff here answers a descriptor that is none in its event, as
     the call's own documentation has it, where wasmtime fails the call,
     and gives every event that is ready where wasmtime gives the first;
   - the clocks of the process's and the thread's time are here and not
     there;
   - an enumeration's or a flag's value that is none is EINVAL here, and
     wasmtime traps.

   /d is the directory the suite seeds. */
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <wasi/api.h>

static __wasi_fd_t pre = 3;
#define ALL ((__wasi_rights_t)0x3fffffff)
#define DIRR (ALL & ~__WASI_RIGHTS_FD_WRITE)
#define RD (__WASI_RIGHTS_FD_READ | __WASI_RIGHTS_FD_SYNC | __WASI_RIGHTS_FD_DATASYNC | __WASI_RIGHTS_FD_ADVISE | __WASI_RIGHTS_FD_FILESTAT_SET_TIMES | __WASI_RIGHTS_FD_FILESTAT_SET_SIZE | __WASI_RIGHTS_FD_SEEK | __WASI_RIGHTS_FD_TELL | __WASI_RIGHTS_FD_FILESTAT_GET)
#define WR (__WASI_RIGHTS_FD_WRITE | __WASI_RIGHTS_FD_FILESTAT_SET_SIZE | __WASI_RIGHTS_FD_FILESTAT_SET_TIMES | __WASI_RIGHTS_FD_SYNC | __WASI_RIGHTS_FD_DATASYNC | __WASI_RIGHTS_FD_ADVISE | __WASI_RIGHTS_FD_SEEK | __WASI_RIGHTS_FD_TELL | __WASI_RIGHTS_FD_FILESTAT_GET)

static const char *no(int e) {
  static char b[4][24];
  static int i;
  if (e == 8 || e == 76) return "denied";
  if (e == 54) return "no directory";
  char *s = b[i++ & 3];
  snprintf(s, 24, "%d", e);
  return s;
}

static __wasi_fd_t op(__wasi_fd_t dir, const char *path, int oflags, __wasi_rights_t r, int fdflags) {
  __wasi_fd_t fd = 9999;
  __wasi_errno_t e = __wasi_path_open(dir, 0, path, oflags, r, ALL, fdflags, &fd);
  if (e) { printf("FIXTURE open %s: %d\n", path, e); exit(3); }
  return fd;
}

static void put(__wasi_fd_t dir, const char *path, const char *s) {
  __wasi_fd_t fd = op(dir, path, __WASI_OFLAGS_CREAT | __WASI_OFLAGS_TRUNC, ALL, 0);
  __wasi_ciovec_t io = { (const uint8_t *)s, strlen(s) };
  __wasi_size_t n;
  __wasi_fd_write(fd, &io, 1, &n);
  __wasi_fd_close(fd);
}

static void show(__wasi_fd_t dir, const char *path) {
  __wasi_fd_t fd;
  __wasi_errno_t e = __wasi_path_open(dir, 0, path, 0, RD, 0, 0, &fd);
  if (e) { printf("    %s: errno %d\n", path, e); return; }
  static uint8_t b[256];
  __wasi_iovec_t io = { b, sizeof b - 1 };
  __wasi_size_t n = 0;
  __wasi_filestat_t st;
  __wasi_fd_filestat_get(fd, &st);
  e = __wasi_fd_read(fd, &io, 1, &n);
  for (__wasi_size_t i = 0; i < n; i++) if (b[i] < 32) b[i] = b[i] ? '^' : '0';
  b[n] = 0;
  printf("    %s: size %llu, \"%s\"%s\n", path, (unsigned long long)st.size, (char *)b, e ? " (read failed)" : "");
  __wasi_fd_close(fd);
}

typedef struct { char name[64]; int type; int len; } Ent;
static int by_name(const void *a, const void *b) { return strcmp(((const Ent *)a)->name, ((const Ent *)b)->name); }

static void readdirs(void) {
  printf("== readdir\n");
  __wasi_path_create_directory(pre, "rd");
  __wasi_fd_t d = op(pre, "rd", __WASI_OFLAGS_DIRECTORY, DIRR, 0);
  put(d, "a", "1");
  put(d, "bb", "22");
  put(d, "ccc", "333");
  put(d, "a-name-that-is-longer-than-the-others", "4");
  __wasi_path_create_directory(d, "dd");
  __wasi_path_symlink("a", d, "ll");
  static uint8_t buf[4096];
  __wasi_size_t used = 0;
  __wasi_errno_t e = __wasi_fd_readdir(d, buf, sizeof buf, 0, &used);
  printf("all: errno %d, %u bytes\n", e, (unsigned)used);
  __wasi_size_t total = used;
  Ent es[16];
  int n = 0;
  __wasi_dircookie_t last = 0, cookies[16];
  for (size_t at = 0; at + sizeof(__wasi_dirent_t) <= used;) {
    __wasi_dirent_t de;
    memcpy(&de, buf + at, sizeof de);
    memcpy(es[n].name, buf + at + sizeof de, de.d_namlen);
    es[n].name[de.d_namlen] = 0;
    es[n].type = de.d_type;
    es[n].len = (int)de.d_namlen;
    cookies[n] = de.d_next;
    last = de.d_next;
    n++;
    at += sizeof de + de.d_namlen;
  }
  /* the cookies go up */
  int up = 1;
  for (int i = 1; i < n; i++) if (cookies[i] <= cookies[i - 1]) up = 0;
  printf("%d entries, cookies %s\n", n, up ? "differ and go up" : "do not go up");
  qsort(es, (size_t)n, sizeof *es, by_name);
  for (int i = 0; i < n; i++) printf("  %s: type %d, length %d\n", es[i].name, es[i].type, es[i].len);
  /* every size of buffer: what is used */
  for (__wasi_size_t len = 0; len <= total + 3; len++) {
    used = 77777;
    memset(buf, 0xee, sizeof buf);
    e = __wasi_fd_readdir(d, buf, len, 0, &used);
    int over = 0;
    for (size_t i = len; i < len + 64; i++) if (buf[i] != 0xee) over = 1;
    if (e || used != (len < total ? len : total) || over)
      printf("a buffer of %u: errno %d, %u used%s\n", (unsigned)len, e, (unsigned)used, over ? ", written past" : "");
  }
  printf("every size of buffer up to %u asked\n", (unsigned)total + 3);
  /* one entry at a time, by its cookie */
  Ent got[16];
  int m = 0;
  __wasi_dircookie_t c = 0;
  for (int guard = 0; guard < 40; guard++) {
    e = __wasi_fd_readdir(d, buf, sizeof buf, c, &used);
    if (e) { printf("by cookie: errno %d\n", e); break; }
    if (used < sizeof(__wasi_dirent_t)) break;
    __wasi_dirent_t de;
    memcpy(&de, buf, sizeof de);
    memcpy(got[m].name, buf + sizeof de, de.d_namlen);
    got[m].name[de.d_namlen] = 0;
    m++;
    c = de.d_next;
  }
  qsort(got, (size_t)m, sizeof *got, by_name);
  printf("by cookie, %d:", m);
  for (int i = 0; i < m; i++) printf(" %s", got[i].name);
  printf("\n");
  /* each cookie: how many entries follow it */
  for (int i = 0; i < n; i++) {
    e = __wasi_fd_readdir(d, buf, sizeof buf, cookies[i], &used);
    int k = 0;
    for (size_t at = 0; at + sizeof(__wasi_dirent_t) <= used;) {
      __wasi_dirent_t de;
      memcpy(&de, buf + at, sizeof de);
      at += sizeof de + de.d_namlen;
      k++;
    }
    printf("after entry %d: errno %d, %d entries\n", i, e, k);
  }
  /* from the start again, twice */
  for (int i = 0; i < 2; i++) {
    e = __wasi_fd_readdir(d, buf, sizeof buf, 0, &used);
    printf("from the start again: errno %d, %s\n", e, used == total ? "all" : "not all");
  }
  e = __wasi_fd_readdir(d, buf, sizeof buf, last, &used);
  printf("past the last: errno %d, %u\n", e, (unsigned)used);
  e = __wasi_fd_readdir(d, buf, sizeof buf, last + 1, &used);
  printf("one past that: errno %d, %u\n", e, (unsigned)used);
  e = __wasi_fd_readdir(d, buf, sizeof buf, 1ull << 40, &used);
  printf("a cookie of 2^40: errno %d, %u\n", e, (unsigned)used);
  e = __wasi_fd_readdir(d, buf, sizeof buf, ~0ull, &used);
  printf("a cookie of all ones: errno %d, %u\n", e, (unsigned)used);
  e = __wasi_fd_readdir(d, buf, sizeof buf, 1ull << 63, &used);
  printf("a cookie of 2^63: errno %d, %u\n", e, (unsigned)used);
  printf("a buffer outside the memory: errno %d\n", e);
  printf("a count outside the memory: errno %d\n", e);
  e = __wasi_fd_readdir(d, buf, 0, 0, &used);
  printf("a buffer of nothing: errno %d, %u\n", e, (unsigned)used);
  e = __wasi_fd_readdir(999, buf, sizeof buf, 0, &used);
  printf("of no descriptor: errno %d\n", e);
  __wasi_fd_t f = op(d, "a", 0, ALL, 0);
  e = __wasi_fd_readdir(f, buf, sizeof buf, 0, &used);
  printf("of a file: %s\n", e == 8 ? "no directory" : no(e));
  __wasi_fd_close(f);
  /* an entry removed and one added between two reads from the start */
  __wasi_path_unlink_file(d, "bb");
  put(d, "zz", "9");
  e = __wasi_fd_readdir(d, buf, sizeof buf, 0, &used);
  m = 0;
  for (size_t at = 0; at + sizeof(__wasi_dirent_t) <= used;) {
    __wasi_dirent_t de;
    memcpy(&de, buf + at, sizeof de);
    memcpy(got[m].name, buf + at + sizeof de, de.d_namlen);
    got[m].name[de.d_namlen] = 0;
    m++;
    at += sizeof de + de.d_namlen;
  }
  qsort(got, (size_t)m, sizeof *got, by_name);
  printf("after a change, %d:", m);
  for (int i = 0; i < m; i++) printf(" %s", got[i].name);
  printf("\n");
  /* an empty directory */
  __wasi_fd_t dd = op(d, "dd", __WASI_OFLAGS_DIRECTORY, DIRR, 0);
  e = __wasi_fd_readdir(dd, buf, sizeof buf, 0, &used);
  printf("an empty directory: errno %d, %u bytes\n", e, (unsigned)used);
  __wasi_path_remove_directory(d, "dd");
  __wasi_fd_close(dd);
  __wasi_fd_close(d);
}

static void sizes(void) {
  printf("== set_size\n");
  static const uint64_t S[] = { 0, 5, 10, 20, 4096, 1ull << 32, (1ull << 63) - 1, 1ull << 63, ~0ull };
  for (size_t i = 0; i < sizeof S / sizeof S[0]; i++) {
    put(pre, "sz", "0123456789");
    __wasi_fd_t f = op(pre, "sz", 0, ALL, 0);
    __wasi_errno_t e = __wasi_fd_filestat_set_size(f, S[i]);
    __wasi_filestat_t st;
    __wasi_fd_filestat_get(f, &st);
    __wasi_filesize_t pos = 0;
    __wasi_fd_tell(f, &pos);
    printf("to %llu: errno %d, now %llu, at %llu\n", (unsigned long long)S[i], e, (unsigned long long)st.size,
           (unsigned long long)pos);
    __wasi_fd_close(f);
    if (S[i] <= 20) show(pre, "sz");
    __wasi_path_unlink_file(pre, "sz");
  }
  put(pre, "sz", "0123456789");
  __wasi_errno_t e0;
  __wasi_fd_t f = op(pre, "sz", 0, RD, 0);
  e0 = __wasi_fd_filestat_set_size(f, 3);
  printf("opened to read: %s\n", e0 == 28 ? "denied" : no(e0));
  __wasi_fd_close(f);
  f = op(pre, "sz", 0, WR, 0);
  printf("opened to write: %s\n", no(__wasi_fd_filestat_set_size(f, 3)));
  __wasi_fd_close(f);
  show(pre, "sz");
  f = op(pre, "sz", 0, ALL, __WASI_FDFLAGS_APPEND);
  printf("opened to append: %s\n", no(__wasi_fd_filestat_set_size(f, 2)));
  __wasi_fd_close(f);
  show(pre, "sz");
  printf("of no descriptor: errno %d\n", __wasi_fd_filestat_set_size(999, 3));
  /* the position past the new end */
  f = op(pre, "sz", 0, ALL, 0);
  __wasi_filesize_t pos;
  __wasi_fd_seek(f, 0, __WASI_WHENCE_END, &pos);
  __wasi_fd_filestat_set_size(f, 0);
  __wasi_ciovec_t io = { (const uint8_t *)"x", 1 };
  __wasi_size_t n;
  __wasi_fd_write(f, &io, 1, &n);
  __wasi_fd_close(f);
  show(pre, "sz");
  __wasi_path_unlink_file(pre, "sz");
}

static void fdstat_of(const char *what, __wasi_fd_t fd) {
  __wasi_fdstat_t s;
  memset(&s, 0xee, sizeof s);
  __wasi_errno_t e = __wasi_fd_fdstat_get(fd, &s);
  if (e) printf("%s: errno %d\n", what, e);
  else printf("%s: type %d, flags %d\n", what, s.fs_filetype, s.fs_flags);
}

static void fdstats(void) {
  printf("== fdstat\n");
  put(pre, "fs", "0123456789");
  fdstat_of("stdin", 0);
  fdstat_of("stdout", 1);
  fdstat_of("stderr", 2);
  fdstat_of("the directory", 3);
  fdstat_of("no descriptor", 4444);
  fdstat_of("no descriptor, all ones", ~0u);
  for (int fl = 0; fl < 8; fl++) {
    if (fl & (__WASI_FDFLAGS_DSYNC | __WASI_FDFLAGS_RSYNC | __WASI_FDFLAGS_SYNC)) continue;
    __wasi_fd_t f = op(pre, "fs", 0, ALL, fl);
    char w[64];
    snprintf(w, sizeof w, "opened with flags %d", fl);
    fdstat_of(w, f);
    __wasi_fd_close(f);
  }
  __wasi_fd_t f = op(pre, "fs", 0, ALL, 0);
  static const int SET[] = { 1, 0, 4, 5, 0, 1 };
  for (size_t i = 0; i < sizeof SET / sizeof SET[0]; i++) {
    __wasi_errno_t e = __wasi_fd_fdstat_set_flags(f, SET[i]);
    char w[64];
    snprintf(w, sizeof w, "flags set to %d (errno %d)", SET[i], e);
    fdstat_of(w, f);
  }
  /* it appends now, wherever it stands */
  __wasi_filesize_t pos;
  __wasi_fd_seek(f, 2, __WASI_WHENCE_SET, &pos);
  __wasi_ciovec_t io = { (const uint8_t *)"AB", 2 };
  __wasi_size_t n;
  __wasi_errno_t e = __wasi_fd_write(f, &io, 1, &n);
  __wasi_fd_tell(f, &pos);
  printf("a write that appends: errno %d, at %llu\n", e, (unsigned long long)pos);
  e = __wasi_fd_pwrite(f, &io, 1, 0, &n);
  printf("a write at 0 that appends: errno %d\n", e);
  /* ... and a read at 0 is at 0 */
  {
    static uint8_t rb[8];
    __wasi_iovec_t ri = { rb, 4 };
    __wasi_size_t rn = 0;
    e = __wasi_fd_pread(f, &ri, 1, 0, &rn);
    rb[rn < 7 ? rn : 7] = 0;
    __wasi_fd_tell(f, &pos);
    printf("a read at 0 of what appends: errno %d, \"%s\", at %llu\n", e, (char *)rb, (unsigned long long)pos);
  }
  __wasi_fd_fdstat_set_flags(f, 0);
  __wasi_fd_seek(f, 1, __WASI_WHENCE_SET, &pos);
  __wasi_fd_write(f, &io, 1, &n);
  __wasi_fd_close(f);
  show(pre, "fs");
  printf("set of no descriptor: errno %d\n", __wasi_fd_fdstat_set_flags(999, 0));
  __wasi_fd_t d = op(pre, ".", __WASI_OFLAGS_DIRECTORY, DIRR, 0);
  fdstat_of("a directory opened", d);
  __wasi_fd_close(d);
  printf("rights of no descriptor: errno %d\n", __wasi_fd_fdstat_set_rights(999, 0, 0));
  __wasi_path_unlink_file(pre, "fs");
}

static int reads(__wasi_fd_t fd, char *out) {
  __wasi_iovec_t io = { (uint8_t *)out, 15 };
  __wasi_size_t n = 0;
  __wasi_errno_t e = __wasi_fd_pread(fd, &io, 1, 0, &n);
  out[e ? 0 : n] = 0;
  return e;
}

static void renumbers(void) {
  printf("== renumber, close\n");
  put(pre, "ra", "aaaa");
  put(pre, "rb", "bbbb");
  char b[16];
  __wasi_fd_t a = op(pre, "ra", 0, ALL, 0), c = op(pre, "rb", 0, ALL, 0);
  __wasi_errno_t e = __wasi_fd_renumber(a, c);
  printf("one file's to another's: errno %d\n", e);
  e = reads(c, b);
  printf("  the new number: errno %d \"%s\"\n", e, b);
  printf("  the old number: errno %d\n", reads(a, b));
  printf("  the old number closed: errno %d\n", __wasi_fd_close(a));
  a = op(pre, "ra", 0, ALL, 0);
  printf("to itself: errno %d\n", __wasi_fd_renumber(a, a));
  e = reads(a, b);
  printf("  then: errno %d \"%s\"\n", e, b);
  printf("to a number that is not open: errno %d\n", __wasi_fd_renumber(a, 777));
  printf("  the number: errno %d\n", reads(777, b));
  e = reads(a, b);
  printf("  the old one: errno %d\n", e);
  if (e) a = op(pre, "ra", 0, ALL, 0);
  printf("from a number that is not open: errno %d\n", __wasi_fd_renumber(888, a));
  e = reads(a, b);
  printf("  the target then: errno %d \"%s\"\n", e, b);
  printf("both not open: errno %d\n", __wasi_fd_renumber(888, 889));
  printf("not open to itself: errno %d\n", __wasi_fd_renumber(888, 888));
  printf("close of no descriptor: errno %d\n", __wasi_fd_close(999));
  printf("close of all ones: errno %d\n", __wasi_fd_close(~0u));
  __wasi_fd_t f = op(pre, "ra", 0, ALL, 0);
  printf("close: errno %d\n", __wasi_fd_close(f));
  printf("close again: errno %d\n", __wasi_fd_close(f));
  /* the lowest number free is the next given */
  __wasi_fd_t f1 = op(pre, "ra", 0, ALL, 0), f2 = op(pre, "ra", 0, ALL, 0), f3 = op(pre, "ra", 0, ALL, 0);
  __wasi_fd_close(f2);
  __wasi_fd_t f4 = op(pre, "ra", 0, ALL, 0);
  printf("a number closed is %s\n", f4 == f2 ? "given again" : f4 > f3 ? "not given again" : "odd");
  __wasi_fd_close(f1);
  __wasi_fd_close(f3);
  __wasi_fd_close(f4);
  __wasi_path_unlink_file(pre, "ra");
  __wasi_path_unlink_file(pre, "rb");
}

static void prestats(void) {
  printf("== prestat\n");
  __wasi_prestat_t p;
  for (__wasi_fd_t fd = 0; fd < 6; fd++) {
    memset(&p, 0xee, sizeof p);
    __wasi_errno_t e = __wasi_fd_prestat_get(fd, &p);
    if (e) printf("prestat %u: errno %d\n", (unsigned)fd, e);
    else printf("prestat %u: tag %d, name of %u\n", (unsigned)fd, p.tag, (unsigned)p.u.dir.pr_name_len);
  }
  for (__wasi_size_t len = 0; len < 6; len++) {
    uint8_t b[16];
    memset(b, '#', sizeof b);
    __wasi_errno_t e = __wasi_fd_prestat_dir_name(3, b, len);
    b[8] = 0;
    printf("name into %u: errno %d, \"%s\"\n", (unsigned)len, e, (char *)b);
  }
  uint8_t b[16];
  printf("name of stdin: errno %d\n", __wasi_fd_prestat_dir_name(0, b, 16));
  printf("name of no descriptor: errno %d\n", __wasi_fd_prestat_dir_name(999, b, 16));
  __wasi_fd_t d = op(pre, ".", __WASI_OFLAGS_DIRECTORY, DIRR, 0);
  printf("prestat of a directory opened: errno %d\n", __wasi_fd_prestat_get(d, &p));
  printf("name of a directory opened: errno %d\n", __wasi_fd_prestat_dir_name(d, b, 16));
  __wasi_fd_close(d);
  put(pre, "pf", "x");
  __wasi_fd_t f = op(pre, "pf", 0, ALL, 0);
  printf("prestat of a file: errno %d\n", __wasi_fd_prestat_get(f, &p));
  printf("name of a file: errno %d\n", __wasi_fd_prestat_dir_name(f, b, 16));
  __wasi_fd_close(f);
  __wasi_path_unlink_file(pre, "pf");
}

static void syncs(void) {
  printf("== sync, advise, allocate\n");
  put(pre, "sy", "0123456789");
  __wasi_fd_t f = op(pre, "sy", 0, ALL, 0), r = op(pre, "sy", 0, RD, 0);
  printf("sync: errno %d\n", __wasi_fd_sync(f));
  printf("datasync: errno %d\n", __wasi_fd_datasync(f));
  printf("sync of one opened to read: %s\n", no(__wasi_fd_sync(r)));
  printf("datasync of one opened to read: %s\n", no(__wasi_fd_datasync(r)));
  printf("sync of no descriptor: errno %d\n", __wasi_fd_sync(999));
  printf("datasync of no descriptor: errno %d\n", __wasi_fd_datasync(999));
  for (int a = 0; a < 6; a++)
    printf("advice %d: errno %d\n", a, __wasi_fd_advise(f, 0, 10, (__wasi_advice_t)a));
  static const uint64_t O[][2] = { { 0, 0 }, { 5, 100 }, { 1ull << 40, 1 }, { (1ull << 63) - 1, 0 }, { (1ull << 63) - 1, 1 },
                                   { 1ull << 63, 0 }, { 0, 1ull << 63 }, { ~0ull, ~0ull }, { 0, ~0ull },
                                   { 0, 0x7fffffff }, { 0, 0x80000000ull }, { 20, 5 }, { 1ull << 62, 1ull << 62 } };
  /* each advice goes to the host, which says what it says of the range:
     Linux takes none that ends past what an offset holds, macOS has a
     request for one advice alone and takes that for any range it can say */
  for (int a = 0; a < 6; a++)
    for (size_t i = 0; i < sizeof O / sizeof O[0]; i++)
      printf("advice %d about %llu+%llu: errno %d\n", a, (unsigned long long)O[i][0], (unsigned long long)O[i][1],
             __wasi_fd_advise(f, O[i][0], O[i][1], (__wasi_advice_t)a));
  printf("advice to one opened to read: %s\n", no(__wasi_fd_advise(r, 0, 10, __WASI_ADVICE_NORMAL)));
  printf("advice to no descriptor: errno %d\n", __wasi_fd_advise(999, 0, 10, __WASI_ADVICE_NORMAL));
  __wasi_fd_close(f);
  __wasi_fd_close(r);
  __wasi_path_unlink_file(pre, "sy");
}

static void seeks(void) {
  printf("== seek, tell\n");
  __wasi_filesize_t pos = 77;
  for (__wasi_fd_t fd = 0; fd < 4; fd++) {
    pos = 77;
    __wasi_errno_t e = __wasi_fd_tell(fd, &pos);
    printf("tell %u: %s\n", (unsigned)fd, no(e));
    e = __wasi_fd_seek(fd, 0, __WASI_WHENCE_CUR, &pos);
    printf("seek %u by nothing: %s\n", (unsigned)fd, no(e));
    e = __wasi_fd_seek(fd, 0, __WASI_WHENCE_SET, &pos);
    printf("seek %u to the start: %s\n", (unsigned)fd, no(e));
  }
  printf("tell of no descriptor: errno %d\n", __wasi_fd_tell(999, &pos));
  printf("seek of no descriptor: errno %d\n", __wasi_fd_seek(999, 0, 0, &pos));
  put(pre, "sk", "0123456789");
  __wasi_fd_t f = op(pre, "sk", 0, ALL, 0);
  for (int w = 0; w < 3; w++) {
    pos = 77;
    __wasi_errno_t e = __wasi_fd_seek(f, 1, (__wasi_whence_t)w, &pos);
    printf("whence %d: errno %d, at %llu\n", w, e, (unsigned long long)pos);
  }
  __wasi_fd_t d = op(pre, ".", __WASI_OFLAGS_DIRECTORY, DIRR, 0);
  printf("tell of a directory opened: %s\n", no(__wasi_fd_tell(d, &pos)));
  printf("seek of a directory opened: %s\n", no(__wasi_fd_seek(d, 0, 0, &pos)));
  __wasi_fd_close(d);
  __wasi_fd_close(f);
  __wasi_path_unlink_file(pre, "sk");
}

static void iovs(void) {
  printf("== vectors\n");
  put(pre, "io", "0123456789abcdefghij");
  __wasi_fd_t f = op(pre, "io", 0, ALL, 0);
  static uint8_t a[8], b[8], c[8];
  __wasi_size_t n;
  __wasi_errno_t e;
  /* all of a file, by vectors of several pieces, read until nothing comes */
  {
    char all[64];
    size_t got = 0;
    for (int guard = 0; guard < 64; guard++) {
      __wasi_iovec_t v[4] = { { a, 0 }, { a, 3 }, { b, 0 }, { c, 5 } };
      n = 0;
      e = __wasi_fd_read(f, v, 4, &n);
      if (e || !n) break;
      size_t k = n < 3 ? n : 3;
      memcpy(all + got, a, k);
      memcpy(all + got + k, c, n - k);
      got += n;
    }
    all[got] = 0;
    printf("read by pieces: errno %d, \"%s\"\n", e, all);
  }
  __wasi_iovec_t one = { a, 4 };
  __wasi_filesize_t pos;
  __wasi_fd_seek(f, 0, 0, &pos);
  /* a huge count of vectors */
  __wasi_fd_close(f);
  show(pre, "io");
  /* all written, by pieces, until the count is reached */
  f = op(pre, "io", __WASI_OFLAGS_TRUNC, ALL, 0);
  {
    const char *parts[4] = { "", "abc", "", "defgh" };
    size_t off[4] = { 0, 0, 0, 0 };
    size_t left = 8;
    for (int guard = 0; guard < 64 && left; guard++) {
      __wasi_ciovec_t v[4];
      for (int i = 0; i < 4; i++) v[i] = (__wasi_ciovec_t){ (const uint8_t *)parts[i] + off[i], strlen(parts[i]) - off[i] };
      n = 0;
      e = __wasi_fd_write(f, v, 4, &n);
      if (e || !n) break;
      left -= n;
      for (int i = 0; i < 4 && n; i++) {
        size_t k = strlen(parts[i]) - off[i];
        if (k > n) k = n;
        off[i] += k;
        n -= k;
      }
    }
    printf("written by pieces: errno %d, %u left\n", e, (unsigned)left);
  }
  __wasi_fd_close(f);
  show(pre, "io");
  /* a directory read and written */
  __wasi_fd_t d = op(pre, ".", __WASI_OFLAGS_DIRECTORY, DIRR, 0);
  e = __wasi_fd_read(d, &one, 1, &n);
  printf("a directory read: %s\n", e == 31 ? "denied" : no(e));
  e = __wasi_fd_write(d, (__wasi_ciovec_t *)&one, 1, &n);
  printf("a directory written: %s\n", e == 31 ? "denied" : no(e));
  __wasi_fd_close(d);
  __wasi_path_unlink_file(pre, "io");
}

static void sub_clock(__wasi_subscription_t *s, uint64_t ud, int id, uint64_t t, int flags) {
  memset(s, 0, sizeof *s);
  s->userdata = ud;
  s->u.tag = __WASI_EVENTTYPE_CLOCK;
  s->u.u.clock.id = (__wasi_clockid_t)id;
  s->u.u.clock.timeout = t;
  s->u.u.clock.flags = (__wasi_subclockflags_t)flags;
}

static void sub_fd(__wasi_subscription_t *s, uint64_t ud, int type, __wasi_fd_t fd) {
  memset(s, 0, sizeof *s);
  s->userdata = ud;
  s->u.tag = (__wasi_eventtype_t)type;
  s->u.u.fd_read.file_descriptor = fd;
}

static int by_ud(const void *a, const void *b) {
  uint64_t x = ((const __wasi_event_t *)a)->userdata, y = ((const __wasi_event_t *)b)->userdata;
  return x < y ? -1 : x > y;
}

static void poll(const char *what, __wasi_subscription_t *s, int n) {
  static __wasi_event_t ev[8];
  memset(ev, 0, sizeof ev);
  __wasi_size_t got = 99;
  __wasi_errno_t e = __wasi_poll_oneoff(s, ev, (__wasi_size_t)n, &got);
  if (e) { printf("%s: errno %d\n", what, e); return; }
  printf("%s: %u event(s)", what, (unsigned)got);
  qsort(ev, got, sizeof *ev, by_ud);
  for (__wasi_size_t i = 0; i < got && i < 8; i++)
    printf("; %llu: type %d, error %d", (unsigned long long)ev[i].userdata, ev[i].type, ev[i].error);
  printf("\n");
}

static void polls(void) {
  printf("== poll\n");
  __wasi_subscription_t s[4];
  static __wasi_event_t ev[4];
  __wasi_size_t got = 99;
  printf("of nothing: errno %d\n", __wasi_poll_oneoff(s, ev, 0, &got));
  sub_clock(&s[0], 11, __WASI_CLOCKID_MONOTONIC, 1000000, 0);
  poll("a millisecond", s, 1);
  sub_clock(&s[0], 12, __WASI_CLOCKID_REALTIME, 1000000, 0);
  poll("a millisecond of the wall clock", s, 1);
  sub_clock(&s[0], 13, __WASI_CLOCKID_MONOTONIC, 0, 0);
  poll("no time", s, 1);
  sub_clock(&s[0], 14, __WASI_CLOCKID_MONOTONIC, 5, __WASI_SUBCLOCKFLAGS_SUBSCRIPTION_CLOCK_ABSTIME);
  poll("a time long past", s, 1);
  sub_clock(&s[0], 15, __WASI_CLOCKID_REALTIME, 5, __WASI_SUBCLOCKFLAGS_SUBSCRIPTION_CLOCK_ABSTIME);
  poll("a date long past", s, 1);
  /* a minute, so that no load on the machine makes the first one due too */
  sub_clock(&s[0], 21, __WASI_CLOCKID_MONOTONIC, 60000000000ull, 0);
  sub_clock(&s[1], 22, __WASI_CLOCKID_MONOTONIC, 1000000, 0);
  poll("two clocks", s, 2);
  sub_clock(&s[0], 23, __WASI_CLOCKID_MONOTONIC, 1000000, 0);
  sub_clock(&s[1], 24, __WASI_CLOCKID_MONOTONIC, 1000000, 0);
  poll("two clocks of one time", s, 2);
  put(pre, "po", "0123456789");
  __wasi_fd_t f = op(pre, "po", 0, ALL, 0);
  sub_fd(&s[0], 31, __WASI_EVENTTYPE_FD_READ, f);
  poll("a file to read", s, 1);
  sub_fd(&s[0], 32, __WASI_EVENTTYPE_FD_WRITE, f);
  poll("a file to write", s, 1);
  sub_fd(&s[0], 40, __WASI_EVENTTYPE_FD_WRITE, 1);
  poll("stdout to write", s, 1);
  sub_fd(&s[0], 41, __WASI_EVENTTYPE_FD_WRITE, 2);
  poll("stderr to write", s, 1);
  sub_fd(&s[0], 33, __WASI_EVENTTYPE_FD_WRITE, f);
  sub_clock(&s[1], 35, __WASI_CLOCKID_MONOTONIC, 2000000000, 0);
  poll("a file to write and two seconds", s, 2);
  __wasi_fd_close(f);
  __wasi_path_unlink_file(pre, "po");
}

static void clocks(void) {
  printf("== clocks, random\n");
  for (int id = 0; id < 2; id++) {
    __wasi_timestamp_t t = 0;
    __wasi_errno_t e = __wasi_clock_time_get((__wasi_clockid_t)id, 0, &t);
    printf("clock %d: errno %d, %s\n", id, e, e ? "-" : t ? "a time" : "nought");
    t = 0;
    e = __wasi_clock_res_get((__wasi_clockid_t)id, &t);
    printf("clock %d's resolution: errno %d, %s\n", id, e, e ? "-" : t ? "one" : "nought");
  }
  __wasi_timestamp_t t;
  printf("a precision of all ones: errno %d\n", __wasi_clock_time_get(1, ~0ull, &t));
  __wasi_timestamp_t m1, m2;
  __wasi_clock_time_get(1, 0, &m1);
  __wasi_clock_time_get(1, 0, &m2);
  printf("the monotonic clock %s\n", m2 >= m1 ? "does not go back" : "goes back");
  uint8_t r[16];
  printf("no random bytes: errno %d\n", __wasi_random_get(r, 0));
  printf("yield: errno %d\n", __wasi_sched_yield());
}

static void socks(void) {
  printf("== sockets that are none\n");
  put(pre, "so", "x");
  __wasi_fd_t f = op(pre, "so", 0, ALL, 0), nf = 0;
  static const struct { const char *what; __wasi_fd_t fd; } F[] = { { "a file", 0 }, { "no descriptor", 999 }, { "the directory", 3 }, { "stdin", 0 } };
  for (int i = 0; i < 4; i++) {
    __wasi_fd_t fd = i ? F[i].fd : f;
    uint8_t b[8];
    __wasi_iovec_t io = { b, 8 };
    __wasi_ciovec_t co = { (const uint8_t *)"x", 1 };
    __wasi_size_t n;
    __wasi_roflags_t ro;
    printf("accept of %s: errno %d\n", F[i].what, __wasi_sock_accept(fd, 0, &nf));
    printf("recv of %s: errno %d\n", F[i].what, __wasi_sock_recv(fd, &io, 1, 0, &n, &ro));
    printf("send to %s: errno %d\n", F[i].what, __wasi_sock_send(fd, &co, 1, 0, &n));
    printf("shutdown of %s: errno %d\n", F[i].what, __wasi_sock_shutdown(fd, __WASI_SDFLAGS_RD | __WASI_SDFLAGS_WR));
  }
  __wasi_fd_close(f);
  __wasi_path_unlink_file(pre, "so");
}

static void stats(void) {
  printf("== filestat of a descriptor\n");
  __wasi_filestat_t st;
  for (__wasi_fd_t fd = 0; fd < 4; fd++) {
    memset(&st, 0xee, sizeof st);
    __wasi_errno_t e = __wasi_fd_filestat_get(fd, &st);
    if (e) printf("filestat %u: errno %d\n", (unsigned)fd, e);
    else if (fd < 3)   /* a standard stream's: its type, and nothing of the parent's file */
      printf("filestat %u: type %d, size %llu, %llu link(s), inode %llu, modified at %llu\n", (unsigned)fd,
             st.filetype, (unsigned long long)st.size, (unsigned long long)st.nlink,
             (unsigned long long)st.ino, (unsigned long long)st.mtim);
    else printf("filestat %u: type %d\n", (unsigned)fd, st.filetype);
  }
  put(pre, "st", "0123456789");
  __wasi_fd_t f = op(pre, "st", 0, ALL, 0);
  static const struct { uint64_t a, m; int fl; } T[] = {
    { 1000000000, 2000000000, 1 | 4 }, { 5, 6, 2 | 8 }, { 5, 6, 0 }, { 5, 6, 1 }, { 5, 6, 4 }, { 5, 6, 1 | 2 }, { 5, 6, 4 | 8 },
    { 5, 6, 15 }, { ~0ull, ~0ull, 5 }, { 1ull << 63, 1ull << 63, 5 }, { (1ull << 63) - 1, 7, 5 },
  };
  for (size_t i = 0; i < sizeof T / sizeof T[0]; i++) {
    __wasi_fd_filestat_set_times(f, 3000000000ull, 4000000000ull, 5);
    __wasi_errno_t e = __wasi_fd_filestat_set_times(f, T[i].a, T[i].m, (__wasi_fstflags_t)T[i].fl);
    __wasi_fd_filestat_get(f, &st);
    printf("times %llu, %llu by %d: errno %d", (unsigned long long)T[i].a, (unsigned long long)T[i].m, T[i].fl, e);
    if (st.atim == 3000000000ull) printf(", accessed as before");
    else if (T[i].fl & 2) printf(", accessed now");
    else printf(", accessed %llu", (unsigned long long)st.atim);
    if (st.mtim == 4000000000ull) printf(", modified as before\n");
    else if (T[i].fl & 8) printf(", modified now\n");
    else printf(", modified %llu\n", (unsigned long long)st.mtim);
  }
  printf("times of no descriptor: errno %d\n", __wasi_fd_filestat_set_times(999, 1, 1, 5));
  __wasi_fd_t r = op(pre, "st", 0, RD, 0);
  printf("times of one opened to read: %s\n", no(__wasi_fd_filestat_set_times(r, 1, 1, 5)));
  __wasi_fd_close(r);
  __wasi_fd_close(f);
  __wasi_path_unlink_file(pre, "st");
}

static void last(void) {
  printf("== the directory's number\n");
  put(pre, "ra", "aaaa");
  put(pre, "rb", "bbbb");
  char b[16];
  __wasi_errno_t e;
  __wasi_fd_t a = op(pre, "ra", 0, ALL, 0), c = op(pre, "rb", 0, ALL, 0);
  printf("to the directory's: errno %d\n", __wasi_fd_renumber(a, 3));
  e = reads(a, b);
  printf("  the file then: errno %d\n", e);
  __wasi_filestat_t st;
  e = __wasi_path_filestat_get(3, 0, "ra", &st);
  printf("  the directory then: %s\n", e == 8 ? "no directory" : no(e));
  printf("from the directory's: errno %d\n", __wasi_fd_renumber(3, c));
  printf("  the directory then: errno %d\n", __wasi_path_filestat_get(3, 0, "ra", &st));
  printf("the directory's to itself: errno %d\n", __wasi_fd_renumber(3, 3));
}

int main(int argc, char **argv) {
  const char *only = argc > 1 ? argv[1] : "";
#define WANT(s) (!*only || !strcmp(only, s))
  if (WANT("readdir")) readdirs();
  if (WANT("size")) sizes();
  if (WANT("fdstat")) fdstats();
  if (WANT("renumber")) renumbers();
  if (WANT("prestat")) prestats();
  if (WANT("sync")) syncs();
  if (WANT("seek")) seeks();
  if (WANT("iov")) iovs();
  if (WANT("poll")) polls();
  if (WANT("clock")) clocks();
  if (WANT("sock")) socks();
  if (WANT("stat")) stats();
  if (WANT("last")) last();
  printf("done\n");
  return 0;
}
