/* WASI preview 1 by the table: every name of a list through every call
   that takes a name, with every setting of the call's flags, each on a
   directory made anew, and what the directory holds afterwards where the
   call changed it; then a file read and written at every kind of offset,
   and how far a name goes: chains of links, deep trees, long names.  Every
   line is what both hosts must print.  The program's argument names one
   section; without one it runs them all.

   Where the hosts differ by what each is, the program does not ask, or
   prints one word for both answers:
   - this host has preview 1's rights and wasmtime has none, so a
     descriptor used for what it was not opened for is ENOTCAPABLE here and
     EBADF there (`denied`), and wasmtime reads what was opened for neither
     and writes what was made or cut short without the right;
   - a path call on a descriptor that is a file is ENOTDIR here, as it is of
     path_open on both, and EBADF there (`no directory`);
   - wasmtime answers a read of no bytes EINTR, has no fd_allocate, refuses
     the flags that synchronise, and lets a seek past the last offset wrap.

   /d is the directory the suite seeds; old.txt in it is from before 1970. */
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <wasi/api.h>

/* the calls that take a name, with the name's length said: wasi-libc's own
   wrappers take it from a string's end */
#define P1(name) __attribute__((__import_module__("wasi_snapshot_preview1"), __import_name__(name)))
P1("path_open") extern int32_t raw_path_open(int32_t, int32_t, const char *, size_t, int32_t, int64_t, int64_t, int32_t, __wasi_fd_t *);
P1("path_filestat_get") extern int32_t raw_path_filestat_get(int32_t, int32_t, const char *, size_t, __wasi_filestat_t *);
P1("path_create_directory") extern int32_t raw_path_create_directory(int32_t, const char *, size_t);
P1("path_unlink_file") extern int32_t raw_path_unlink_file(int32_t, const char *, size_t);
P1("path_remove_directory") extern int32_t raw_path_remove_directory(int32_t, const char *, size_t);
P1("path_readlink") extern int32_t raw_path_readlink(int32_t, const char *, size_t, uint8_t *, size_t, __wasi_size_t *);
P1("path_symlink") extern int32_t raw_path_symlink(const char *, size_t, int32_t, const char *, size_t);
P1("path_rename") extern int32_t raw_path_rename(int32_t, const char *, size_t, int32_t, const char *, size_t);
P1("path_link") extern int32_t raw_path_link(int32_t, int32_t, const char *, size_t, int32_t, const char *, size_t);
P1("path_filestat_set_times") extern int32_t raw_path_filestat_set_times(int32_t, int32_t, const char *, size_t, int64_t, int64_t, int32_t);
#define __wasi_path_open raw_path_open
#define __wasi_path_filestat_get raw_path_filestat_get
#define __wasi_path_create_directory raw_path_create_directory
#define __wasi_path_unlink_file raw_path_unlink_file
#define __wasi_path_remove_directory raw_path_remove_directory
#define __wasi_path_readlink raw_path_readlink
#define __wasi_path_symlink raw_path_symlink
#define __wasi_path_rename raw_path_rename
#define __wasi_path_link raw_path_link
#define __wasi_path_filestat_set_times raw_path_filestat_set_times

static __wasi_fd_t pre = 3, fx = 0;
#define ALL ((__wasi_rights_t)0x3fffffff)
#define DIRR (ALL & ~__WASI_RIGHTS_FD_WRITE)

static void must(__wasi_errno_t e, const char *what) {
  if (e) { printf("FIXTURE: %s: errno %d\n", what, e); exit(3); }
}

static __wasi_fd_t open_dir(__wasi_fd_t dir, const char *path) {
  __wasi_fd_t fd;
  must(__wasi_path_open(dir, 0, path, strlen(path), __WASI_OFLAGS_DIRECTORY, DIRR, ALL, 0, &fd), path);
  return fd;
}

static void put_file(__wasi_fd_t dir, const char *path, const char *s) {
  __wasi_fd_t fd;
  must(__wasi_path_open(dir, 0, path, strlen(path), __WASI_OFLAGS_CREAT | __WASI_OFLAGS_TRUNC, ALL, ALL, 0, &fd), path);
  __wasi_ciovec_t io = { (const uint8_t *)s, strlen(s) };
  __wasi_size_t n;
  must(__wasi_fd_write(fd, &io, 1, &n), "write");
  __wasi_fd_close(fd);
}

typedef struct { char name[64]; int type; } Ent;

static int by_name(const void *a, const void *b) {
  return strcmp(((const Ent *)a)->name, ((const Ent *)b)->name);
}

static int entries(__wasi_fd_t dir, Ent *out, int max) {
  static uint8_t buf[8192];
  __wasi_dircookie_t cookie = 0;
  int n = 0;
  for (;;) {
    __wasi_size_t used = 0;
    __wasi_errno_t e = __wasi_fd_readdir(dir, buf, sizeof buf, cookie, &used);
    if (e) return -1 - (int)e;
    size_t at = 0;
    while (at + sizeof(__wasi_dirent_t) <= used) {
      __wasi_dirent_t d;
      memcpy(&d, buf + at, sizeof d);
      if (at + sizeof d + d.d_namlen > used) break;
      const char *name = (const char *)buf + at + sizeof d;
      cookie = d.d_next;
      at += sizeof d + d.d_namlen;
      if ((d.d_namlen == 1 && name[0] == '.') || (d.d_namlen == 2 && name[0] == '.' && name[1] == '.')) continue;
      if (n < max) {
        size_t l = d.d_namlen < 63 ? d.d_namlen : 63;
        memcpy(out[n].name, name, l);
        out[n].name[l] = 0;
        out[n].type = d.d_type;
        n++;
      }
    }
    if (used < sizeof buf) break;
  }
  qsort(out, (size_t)n, sizeof *out, by_name);
  return n;
}

static char *digest_into(__wasi_fd_t dir, char *at, char *end, int depth) {
  Ent es[48];
  int n = entries(dir, es, 48);
  if (n < 0) { at += snprintf(at, (size_t)(end - at), "!%d", -1 - n); return at; }
  for (int i = 0; i < n && at < end - 200; i++) {
    at += snprintf(at, (size_t)(end - at), "%s%s", i ? " " : "", es[i].name);
    __wasi_filestat_t st;
    __wasi_errno_t e = __wasi_path_filestat_get(dir, 0, es[i].name, strlen(es[i].name), &st);
    if (e) { at += snprintf(at, (size_t)(end - at), "!%d", e); continue; }
    if (st.filetype != es[i].type) at += snprintf(at, (size_t)(end - at), "?%d/%d", es[i].type, st.filetype);
    if (st.filetype == __WASI_FILETYPE_REGULAR_FILE) {
      at += snprintf(at, (size_t)(end - at), ":%llu", (unsigned long long)st.size);
      if (st.nlink != 1) at += snprintf(at, (size_t)(end - at), "x%llu", (unsigned long long)st.nlink);
    } else if (st.filetype == __WASI_FILETYPE_SYMBOLIC_LINK) {
      uint8_t t[128];
      __wasi_size_t tn = 0;
      e = __wasi_path_readlink(dir, es[i].name, strlen(es[i].name), t, sizeof t, &tn);
      if (e) at += snprintf(at, (size_t)(end - at), "->!%d", e);
      else at += snprintf(at, (size_t)(end - at), "->%.*s", (int)tn, (const char *)t);
    } else if (st.filetype == __WASI_FILETYPE_DIRECTORY) {
      __wasi_fd_t sub;
      e = __wasi_path_open(dir, 0, es[i].name, strlen(es[i].name), __WASI_OFLAGS_DIRECTORY, DIRR, ALL, 0, &sub);
      if (depth < 3 && !e) {
        at += snprintf(at, (size_t)(end - at), "[");
        at = digest_into(sub, at, end, depth + 1);
        at += snprintf(at, (size_t)(end - at), "]");
        __wasi_fd_close(sub);
      } else at += snprintf(at, (size_t)(end - at), "[!%d]", e);
    } else at += snprintf(at, (size_t)(end - at), "#%d", st.filetype);
  }
  return at;
}

static char pristine[2048], now[2048];

static void wipe(__wasi_fd_t dir) {
  Ent es[48];
  int n = entries(dir, es, 48);
  for (int i = 0; i < n; i++) {
    if (es[i].type == __WASI_FILETYPE_DIRECTORY) {
      __wasi_fd_t sub;
      if (!__wasi_path_open(dir, 0, es[i].name, strlen(es[i].name), __WASI_OFLAGS_DIRECTORY, DIRR, ALL, 0, &sub)) {
        wipe(sub);
        __wasi_fd_close(sub);
      }
      must(__wasi_path_remove_directory(dir, es[i].name, strlen(es[i].name)), "rmdir");
    } else must(__wasi_path_unlink_file(dir, es[i].name, strlen(es[i].name)), "unlink");
  }
}

static bool dirty = true;
#define LINK(t, n) must(__wasi_path_symlink(t, strlen(t), fx, n, strlen(n)), n)

static void fixture(void) {
  if (!dirty) return;
  if (fx) { wipe(fx); __wasi_fd_close(fx); }
  else __wasi_path_create_directory(pre, "fx", 2);
  fx = open_dir(pre, "fx");
  wipe(fx);
  put_file(fx, "f", "file\n");
  must(__wasi_path_create_directory(fx, "sd", 2), "sd");
  put_file(fx, "sd/in", "inner file\n");
  must(__wasi_path_create_directory(fx, "ed", 2), "ed");
  LINK("f", "lf"); LINK("sd", "ld"); LINK("absent", "dang"); LINK("..", "lup"); LINK("loop", "loop");
  LINK(".", "lself"); LINK("sd/in", "lin"); LINK("lf", "llf");
  digest_into(fx, pristine, pristine + sizeof pristine, 0);
  dirty = false;
}

static void after(void) {
  digest_into(fx, now, now + sizeof now, 0);
  if (strcmp(now, pristine)) { printf("    left: %s\n", now); dirty = true; }
}

static const char *const PATHS[] = {
  "", ".", "..", "/", "f", "f/", "f/.", "f/..", "f/x", "sd", "sd/", "sd//", "sd/.", "sd/..",
  "sd/../f", "sd/in", "sd/in/", "ed", "ed/", "lf", "lf/", "ld", "ld/", "ld/in", "ld/..",
  "ld/../f", "dang", "dang/", "dang/x", "lup", "lup/", "lup/fx", "lup/fx/f", "loop", "loop/",
  "loop/x", "lself", "lself/", "lself/f", "lself/lself/sd/in", "lin", "llf", "nope", "nope/",
  "nope/x", "./f", "./sd/./in", "sd//in", "../fx/f", "../seed.txt", "sd/../../seed.txt",
  "sd/../..", "/f", "//f", "f//", "ed/..", "ed/../ed/", "nope/..", "nope/../f", "f/../f",
  "lf/../f", "dang/..", ".\\f", "sd\\in", " f", "f ", "...", "sd/...", "\x7f", "\xc3\xa9",
  "../", "../x/", "nope/x/", "/x/", "sd/../../", "lup/x/", "ld/new", "lself/new", "dang/new",
  "sd/new/", "ed/new", "ed/new/", "ed/.", "lin/", "llf/", "f/../..", "sd/in/..", "sd/in/.",
};
#define NPATHS (sizeof PATHS / sizeof PATHS[0])
static const char *show(const char *p) { return *p ? p : "(empty)"; }

/* an errno, with one word for the answers that are one on this host and
   another on wasmtime */
static const char *no(__wasi_errno_t e) {
  static char buf[4][16];
  static int at;
  if (e == __WASI_ERRNO_BADF || e == __WASI_ERRNO_NOTCAPABLE) return "denied";
  char *s = buf[at++ & 3];
  snprintf(s, 16, "!%d", e);
  return s;
}
static const char *nodir(__wasi_errno_t e) {
  return e == __WASI_ERRNO_BADF || e == __WASI_ERRNO_NOTDIR ? "no directory" : no(e);
}

static void sweep_stat(void) {
  for (size_t i = 0; i < NPATHS; i++)
    for (int fl = 0; fl < 2; fl++) {
      fixture();
      __wasi_filestat_t st;
      __wasi_errno_t e = __wasi_path_filestat_get(fx, (__wasi_lookupflags_t)fl, PATHS[i], strlen(PATHS[i]), &st);
      if (!e) printf("filestat_get %d %s: type %d size %llu\n", fl, show(PATHS[i]), st.filetype,
                     st.filetype == __WASI_FILETYPE_DIRECTORY ? 0ull : (unsigned long long)st.size);
      else printf("filestat_get %d %s: errno %d\n", fl, show(PATHS[i]), e);
    }
}

static void sweep_open(const char *only) {
  static const int OF[] = { 0, 1, 2, 5, 8, 3, 9, 4, 10, 6, 13, 15 };
  static const __wasi_rights_t R[] = { ALL & ~(__WASI_RIGHTS_FD_READ | __WASI_RIGHTS_FD_WRITE),
                                       ALL & ~__WASI_RIGHTS_FD_WRITE, ALL & ~__WASI_RIGHTS_FD_READ,
                                       ALL, ALL };
  static const int FF[] = { 0, 1, 4, 1 | 4 };
  for (size_t i = 0; i < NPATHS; i++) {
    if (only && strcmp(only, PATHS[i])) continue;
    for (int fl = 0; fl < 2; fl++)
      for (size_t o = 0; o < sizeof OF / sizeof OF[0]; o++)
        for (size_t r = 0; r < sizeof R / sizeof R[0]; r++)
          for (size_t f = 0; f < sizeof FF / sizeof FF[0]; f++) {
            /* the flags with every right alone, and of a dozen names: they
               are the descriptor's, and no name's */
            if (r == 4 || (FF[f] && (r != 3 || i >= 12))) continue;
            fixture();
            __wasi_fd_t fd;
            printf("path_open %d %s o%d r%zu f%d: ", fl, show(PATHS[i]), OF[o], r, FF[f]);
            __wasi_errno_t e = __wasi_path_open(fx, (__wasi_lookupflags_t)fl, PATHS[i], strlen(PATHS[i]),
                                                (__wasi_oflags_t)OF[o], R[r], R[r], (__wasi_fdflags_t)FF[f], &fd);
            if (e) printf("errno %d\n", e);
            else {
              __wasi_fdstat_t fs;
              e = __wasi_fd_fdstat_get(fd, &fs);
              if (e) printf("fdstat errno %d", e);
              else printf("type %d flags %d", fs.fs_filetype, fs.fs_flags);
              bool reads = r == 1 || r == 3, writes = r == 2 || r == 3;
              uint8_t b[4];
              __wasi_iovec_t io = { b, 4 };
              __wasi_size_t n = 0;
              if (reads || writes || fs.fs_filetype == __WASI_FILETYPE_DIRECTORY) {
                e = __wasi_fd_pread(fd, &io, 1, 0, &n);
                if (e) printf(" read %s", no(e)); else printf(" read %u", (unsigned)n);
              }
              if (writes || !(OF[o] & (1 | 8))) {
                __wasi_ciovec_t co = { (const uint8_t *)"W", 1 };
                e = __wasi_fd_write(fd, &co, 1, &n);
                if (e) printf(" write %s", no(e)); else printf(" write %u", (unsigned)n);
              }
              e = __wasi_path_create_directory(fd, "made", 4);
              if (e) printf(" mkdir %s", nodir(e));
              else { printf(" mkdir ok"); __wasi_path_remove_directory(fd, "made", 4); }
              printf("\n");
              __wasi_fd_close(fd);
            }
            after();
          }
  }
}

typedef __wasi_errno_t (*path_fn)(__wasi_fd_t, const char *, size_t);
static __wasi_errno_t do_mkdir(__wasi_fd_t fd, const char *p, size_t n) { return __wasi_path_create_directory(fd, p, n); }
static __wasi_errno_t do_unlink(__wasi_fd_t fd, const char *p, size_t n) { return __wasi_path_unlink_file(fd, p, n); }
static __wasi_errno_t do_rmdir(__wasi_fd_t fd, const char *p, size_t n) { return __wasi_path_remove_directory(fd, p, n); }

static void sweep_one(const char *what, path_fn fn) {
  for (size_t i = 0; i < NPATHS; i++) {
    fixture();
    __wasi_errno_t e = fn(fx, PATHS[i], strlen(PATHS[i]));
    if (!e) printf("%s %s: ok\n", what, show(PATHS[i]));
    else printf("%s %s: errno %d\n", what, show(PATHS[i]), e);
    after();
  }
}

static void sweep_readlink(void) {
  for (size_t i = 0; i < NPATHS; i++)
    for (int cap = 0; cap < 3; cap++) {
      fixture();
      uint8_t t[128];
      static const size_t CAPS[] = { 128, 2, 0 };
      __wasi_size_t n = 0;
      __wasi_errno_t e = __wasi_path_readlink(fx, PATHS[i], strlen(PATHS[i]), t, CAPS[cap], &n);
      if (!e) printf("readlink %zu %s: [%.*s]\n", CAPS[cap], show(PATHS[i]), (int)n, (const char *)t);
      else printf("readlink %zu %s: errno %d\n", CAPS[cap], show(PATHS[i]), e);
    }
}

static void sweep_times(void) {
  static const int FST[] = { 1 | 4, 2 | 8, 1 | 2, 4 | 8, 0, 1 | 8, 3 | 4, 15, 4 };
  for (size_t i = 0; i < NPATHS; i++)
    for (int fl = 0; fl < 2; fl++)
      for (size_t k = 0; k < (i < 12 ? sizeof FST / sizeof FST[0] : 1); k++) {
        fixture();
        __wasi_errno_t e = __wasi_path_filestat_set_times(fx, (__wasi_lookupflags_t)fl, PATHS[i], strlen(PATHS[i]),
                                                          1000000000000000ull, 1000000000000000ull,
                                                          (__wasi_fstflags_t)FST[k]);
        if (e) { printf("set_times %d f%d %s: errno %d\n", fl, FST[k], show(PATHS[i]), e); continue; }
        printf("set_times %d f%d %s: ok", fl, FST[k], show(PATHS[i]));
        static const char *const WHO[] = { "f", "sd", "ed", "lf", "ld", "dang", "lup", "loop", "lself", "lin", "llf", "sd/in", "." };
        for (size_t w = 0; w < sizeof WHO / sizeof WHO[0]; w++) {
          __wasi_filestat_t st;
          if (!__wasi_path_filestat_get(fx, 0, WHO[w], strlen(WHO[w]), &st))
            printf(" %s%s%s", WHO[w], st.atim == 1000000000000000ull ? "+a" : "", st.mtim == 1000000000000000ull ? "+m" : "");
        }
        printf("\n");
        dirty = true;
      }
}

static const char *const TWO[] = {
  "f", "f/", "sd", "sd/", "ed", "ed/", "lf", "ld", "ld/", "dang", "lup", "loop", "nope",
  "nope/", "sd/in", "sd/new", "ed/new", "", ".", "..", "sd/..", "../x", "/x", "lself/new",
  "ld/new", "dang/new", "nope/new", "f/new", "sd/sd2", "lin",
};
#define NTWO (sizeof TWO / sizeof TWO[0])

static void sweep_two(void) {
  for (size_t i = 0; i < NTWO; i++)
    for (size_t j = 0; j < NTWO; j++)
      for (int op = 0; op < 3; op++) {
        fixture();
        __wasi_errno_t e;
        if (op == 0) e = __wasi_path_rename(fx, TWO[i], strlen(TWO[i]), fx, TWO[j], strlen(TWO[j]));
        else e = __wasi_path_link(fx, (__wasi_lookupflags_t)(op - 1), TWO[i], strlen(TWO[i]), fx, TWO[j], strlen(TWO[j]));
        static const char *const OP[] = { "rename", "link 0", "link 1" };
        if (!e) printf("%s %s %s: ok\n", OP[op], show(TWO[i]), show(TWO[j]));
        else printf("%s %s %s: errno %d\n", OP[op], show(TWO[i]), show(TWO[j]), e);
        after();
      }
}

static void sweep_symlink(void) {
  static const char *const TARGETS[] = { "", "f", "/f", "/", "..", "../..", "sd/", "nope",
                                         "a/b/c", ".", "f/", "\xc3\xa9", "//", "./f", "..." };
  static const char *const NAMES[] = { "new", "f", "sd", "sd/", "sd/new", "", ".", "..",
                                       "nope/new", "dang", "lf", "ld/new", "new/", "../new",
                                       "/new", "lup/new", "lself/new" };
  for (size_t i = 0; i < sizeof TARGETS / sizeof TARGETS[0]; i++)
    for (size_t j = 0; j < sizeof NAMES / sizeof NAMES[0]; j++) {
      fixture();
      __wasi_errno_t e = __wasi_path_symlink(TARGETS[i], strlen(TARGETS[i]), fx, NAMES[j], strlen(NAMES[j]));
      if (!e) printf("symlink %s %s: ok\n", show(TARGETS[i]), show(NAMES[j]));
      else printf("symlink %s %s: errno %d\n", show(TARGETS[i]), show(NAMES[j]), e);
      after();
    }
}

/* a file read and written at every kind of offset, and by nothing */
static void rw(void) {
  static const uint64_t OFFS[] = { 0, 1, 4, 5, 6, 100, 1ull << 32, (1ull << 63) - 1, 1ull << 63, ~0ull };
  static const __wasi_rights_t R[] = { ALL & ~(__WASI_RIGHTS_FD_READ | __WASI_RIGHTS_FD_WRITE),
                                       ALL & ~__WASI_RIGHTS_FD_WRITE, ALL & ~__WASI_RIGHTS_FD_READ, ALL };
  for (int m = 1; m < 4; m++) {
    fixture();
    __wasi_fd_t fd;
    __wasi_errno_t e = __wasi_path_open(fx, 0, "f", 1, 0, R[m], R[m], 0, &fd);
    if (e) { printf("rw mode %d: open errno %d\n", m, e); continue; }
    for (size_t o = 0; o < sizeof OFFS / sizeof OFFS[0]; o++)
      for (int len = 3; len < 8; len += 3) {
        /* (of an offset that is none, wasmtime says so on Linux before it
           says that the descriptor does not read) */
        if (m == 2 && OFFS[o] >> 63) continue;
        uint8_t b[8];
        __wasi_iovec_t io[2] = { { b, 0 }, { b, (size_t)len } };
        __wasi_size_t n = 0;
        e = __wasi_fd_pread(fd, io, 2, OFFS[o], &n);
        if (e) printf("pread mode %d len %d at %llu: %s\n", m, len, (unsigned long long)OFFS[o], no(e));
        else printf("pread mode %d len %d at %llu: %u\n", m, len, (unsigned long long)OFFS[o], (unsigned)n);
      }
    for (size_t o = 0; o < sizeof OFFS / sizeof OFFS[0]; o++)
      for (int len = 0; len < 3; len++) {
        if (OFFS[o] >= 1ull << 31 && OFFS[o] < (1ull << 63) - 1) continue;
        /* nothing written where no offset is: the host is not asked here */
        if (!len && OFFS[o] >= (1ull << 63) - 1) continue;
        /* and wasmtime says of an offset that is none before it says that
           the descriptor does not write */
        if (m == 1 && OFFS[o] >> 63) continue;
        __wasi_ciovec_t co = { (const uint8_t *)"xyz", (size_t)len };
        __wasi_size_t n = 0;
        e = __wasi_fd_pwrite(fd, &co, 1, OFFS[o], &n);
        if (e) printf("pwrite mode %d %d bytes at %llu: %s\n", m, len, (unsigned long long)OFFS[o], no(e));
        else printf("pwrite mode %d %d bytes at %llu: %u\n", m, len, (unsigned long long)OFFS[o], (unsigned)n);
      }
    static const uint64_t SIZES[] = { 3, 0, 4096, 1ull << 32, (1ull << 63) - 1, 1ull << 63, ~0ull };
    for (size_t s = 0; s < sizeof SIZES / sizeof SIZES[0]; s++) {
      e = __wasi_fd_filestat_set_size(fd, SIZES[s]);
      printf("set_size mode %d to %llu: %s\n", m, (unsigned long long)SIZES[s], e ? no(e) : "ok");
      __wasi_fd_filestat_set_size(fd, 5);
    }
    static const int64_t SEEKS[][2] = { {0, 0}, {3, 0}, {-1, 0}, {0, 1}, {-1, 1}, {0, 2}, {-6, 2}, {10, 2}, {INT64_MIN, 1} };
    for (size_t s = 0; s < sizeof SEEKS / sizeof SEEKS[0]; s++) {
      __wasi_filesize_t pos = 0;
      __wasi_fd_seek(fd, 2, 0, &pos);
      e = __wasi_fd_seek(fd, SEEKS[s][0], (__wasi_whence_t)SEEKS[s][1], &pos);
      if (e) printf("seek mode %d %lld whence %lld: errno %d\n", m, (long long)SEEKS[s][0], (long long)SEEKS[s][1], e);
      else printf("seek mode %d %lld whence %lld: %llu\n", m, (long long)SEEKS[s][0], (long long)SEEKS[s][1], (unsigned long long)pos);
    }
    e = __wasi_fd_sync(fd); printf("sync mode %d: errno %d\n", m, e);
    e = __wasi_fd_datasync(fd); printf("datasync mode %d: errno %d\n", m, e);
    for (int adv = 0; adv < 6; adv++) { e = __wasi_fd_advise(fd, 0, 100, (__wasi_advice_t)adv); printf("advise mode %d %d: errno %d\n", m, adv, e); }
    __wasi_fd_close(fd);
    after();
    dirty = true;
  }
  /* a directory is no file */
  fixture();
  __wasi_fd_t d = open_dir(fx, "sd");
  uint8_t b[8];
  __wasi_iovec_t io = { b, 4 };
  __wasi_ciovec_t co = { (const uint8_t *)"x", 1 };
  __wasi_size_t n = 0;
  __wasi_filesize_t pos = 0;
  /* (it is synchronised and advised about here, as a host's is) */
  printf("directory: read %s", no(__wasi_fd_read(d, &io, 1, &n)));
  printf(" pread %s", no(__wasi_fd_pread(d, &io, 1, 0, &n)));
  printf(" write %s", no(__wasi_fd_write(d, &co, 1, &n)));
  printf(" pwrite %s", no(__wasi_fd_pwrite(d, &co, 1, 0, &n)));
  printf(" seek %s", no(__wasi_fd_seek(d, 0, 0, &pos)));
  printf(" tell %s", no(__wasi_fd_tell(d, &pos)));
  printf(" set_size %s", no(__wasi_fd_filestat_set_size(d, 0)));
  printf(" set_times %d\n", __wasi_fd_filestat_set_times(d, 0, 0, 4 | 8));
  __wasi_fd_close(d);
  /* a file where a directory is asked for */
  __wasi_fd_t f;
  must(__wasi_path_open(fx, 0, "f", 1, 0, ALL, ALL, 0, &f), "f");
  static const char *const NAMES[] = { "", ".", "x", "..", "f", "/" };
  for (size_t i = 0; i < sizeof NAMES / sizeof NAMES[0]; i++) {
    const char *p = NAMES[i];
    size_t pn = strlen(p);
    __wasi_filestat_t st;
    __wasi_fd_t o;
    uint8_t t[16];
    printf("at a file, %s: open %s", show(p), nodir(__wasi_path_open(f, 0, p, pn, 0, ALL, ALL, 0, &o)));
    printf(", create %s", nodir(__wasi_path_open(f, 0, p, pn, 1, ALL, ALL, 0, &o)));
    printf(", stat %s", nodir(__wasi_path_filestat_get(f, 0, p, pn, &st)));
    printf(", mkdir %s", nodir(__wasi_path_create_directory(f, p, pn)));
    printf(", unlink %s", nodir(__wasi_path_unlink_file(f, p, pn)));
    printf(", rmdir %s", nodir(__wasi_path_remove_directory(f, p, pn)));
    printf(", readlink %s", nodir(__wasi_path_readlink(f, p, pn, t, sizeof t, &n)));
    printf(", symlink %s", nodir(__wasi_path_symlink("y", 1, f, p, pn)));
    printf(", times %s", nodir(__wasi_path_filestat_set_times(f, 0, p, pn, 0, 0, 2 | 8)));
    printf(", rename from %s", nodir(__wasi_path_rename(f, p, pn, fx, "y", 1)));
    printf(", rename to %s", nodir(__wasi_path_rename(fx, "y", 1, f, p, pn)));
    printf(", link from %s", nodir(__wasi_path_link(f, 0, p, pn, fx, "y", 1)));
    printf(", link to %s", nodir(__wasi_path_link(fx, 0, "y", 1, f, p, pn)));
    printf(", readdir %s\n", nodir(__wasi_fd_readdir(f, t, sizeof t, 0, &n)));
    after();
  }
  __wasi_fd_close(f);
}

/* chains of links, deep trees, long names */
static void limits(void) {
  char name[32], target[32];
  for (int i = 1; i <= 45; i++) {
    snprintf(name, sizeof name, "c%d", i);
    if (i == 1) strcpy(target, "seed.txt"); else snprintf(target, sizeof target, "c%d", i - 1);
    __wasi_path_symlink(target, strlen(target), pre, name, strlen(name));
    snprintf(name, sizeof name, "k%d", i);
    if (i == 1) strcpy(target, "sub"); else snprintf(target, sizeof target, "k%d", i - 1);
    __wasi_path_symlink(target, strlen(target), pre, name, strlen(name));
  }
  int last_ok = 0, first_bad = 0, bad = -1;
  __wasi_filestat_t st;
  for (int i = 1; i <= 45; i++) {
    snprintf(name, sizeof name, "c%d", i);
    __wasi_errno_t e = __wasi_path_filestat_get(pre, 1, name, strlen(name), &st);
    if (!e) last_ok = i; else if (!first_bad) { first_bad = i; bad = e; }
  }
  printf("a chain of links is followed up to %d long; %d long is errno %d\n", last_ok, first_bad, bad);
  last_ok = first_bad = 0; bad = -1;
  for (int i = 1; i <= 45; i++) {
    snprintf(name, sizeof name, "k%d/inner.txt", i);
    __wasi_errno_t e = __wasi_path_filestat_get(pre, 0, name, strlen(name), &st);
    if (!e) last_ok = i; else if (!first_bad) { first_bad = i; bad = e; }
  }
  printf("a chain of links on the way is followed up to %d long; %d long is errno %d\n", last_ok, first_bad, bad);
  last_ok = first_bad = 0; bad = -1;
  for (int i = 1; i <= 45; i++) {
    __wasi_fd_t fd;
    snprintf(name, sizeof name, "c%d", i);
    __wasi_errno_t e = __wasi_path_open(pre, 1, name, strlen(name), 0, __WASI_RIGHTS_FD_READ, 0, 0, &fd);
    if (!e) { last_ok = i; __wasi_fd_close(fd); } else if (!first_bad) { first_bad = i; bad = e; }
  }
  printf("a chain of links is opened through up to %d long; %d long is errno %d\n", last_ok, first_bad, bad);
  /* both kinds in one name: one count */
  static const int MIX[][2] = { {20, 19}, {20, 20}, {21, 19}, {1, 38}, {1, 39}, {38, 1}, {39, 1},
                                {39, 0}, {40, 0}, {40, 40} };
  for (size_t m = 0; m < sizeof MIX / sizeof MIX[0]; m++) {
    char mixed[64], lname[32];
    /* sub/m<b> is a link to c<b>, so k<a>/m<b> is a links on the way and
       b + 1 at the end */
    snprintf(lname, sizeof lname, "sub/m%d", MIX[m][1]);
    if (MIX[m][1]) snprintf(target, sizeof target, "../c%d", MIX[m][1]);
    else strcpy(target, "inner.txt");
    __wasi_path_symlink(target, strlen(target), pre, lname, strlen(lname));
    snprintf(mixed, sizeof mixed, "k%d/m%d", MIX[m][0], MIX[m][1]);
    __wasi_errno_t e = __wasi_path_filestat_get(pre, 1, mixed, strlen(mixed), &st);
    printf("%d links on the way and %d at the end: errno %d\n", MIX[m][0], MIX[m][1] + 1, e);
  }
  /* a deep tree */
  __wasi_fd_t cur = pre, next;
  int depth = 0;
  __wasi_errno_t e = 0;
  for (; depth < 1100; depth++) {
    if ((e = __wasi_path_create_directory(cur, "n", 1))) break;
    if ((e = __wasi_path_open(cur, 0, "n", 1, __WASI_OFLAGS_DIRECTORY, DIRR, ALL, 0, &next))) break;
    if (depth) __wasi_fd_close(cur);
    cur = next;
  }
  printf("a tree made %d deep (errno %d)\n", depth, e);
  static char deep[4096];
  static const int DEPTHS[] = { 10, 1023, 1024, 1025, 1100 };
  for (size_t k = 0; k < sizeof DEPTHS / sizeof DEPTHS[0]; k++) {
    size_t n = 0;
    for (int i = 0; i < DEPTHS[k]; i++) { deep[n++] = 'n'; if (i + 1 < DEPTHS[k]) deep[n++] = '/'; }
    printf("a name %d deep: errno %d\n", DEPTHS[k], __wasi_path_filestat_get(pre, 0, deep, n, &st));
  }
  static char longp[9000];
  for (int n = 250; n <= 260; n += 5) {
    memset(longp, 'a', (size_t)n);
    printf("a name of %d: errno %d\n", n, __wasi_path_filestat_get(pre, 0, longp, (size_t)n, &st));
  }
  printf("a name with a NUL in it: errno %d\n", __wasi_path_filestat_get(pre, 0, "se\0d.txt", 8, &st));
  static const char *const BAD[] = { "se\xff" "d", "seed\xc3", "\xed\xa0\x80", "\xc0\xaf",
                                     "\xf4\x90\x80\x80", "\x80" };
  for (size_t i = 0; i < sizeof BAD / sizeof BAD[0]; i++) {
    __wasi_fd_t fd;
    printf("a name that is not UTF-8, %zu: stat errno %d", i,
           __wasi_path_filestat_get(pre, 0, BAD[i], strlen(BAD[i]), &st));
    printf(", made errno %d", __wasi_path_open(pre, 0, BAD[i], strlen(BAD[i]), 1, ALL, ALL, 0, &fd));
    printf(", as a link's text errno %d\n", __wasi_path_symlink(BAD[i], strlen(BAD[i]), pre, "bad", 3));
  }
  /* UTF-8 at its edges, by names that are not there: the first and the
     last code point of each length and either side of the surrogates are
     names (ENOENT); a form longer than the shortest, a surrogate, a code
     point past the last, a byte that starts nothing, and a character cut
     short or with a byte that does not continue it are none (EILSEQ) */
  static const struct { const char *s; size_t n; } EDGES[] = {
    { "\xc2\x80", 2 }, { "\xdf\xbf", 2 }, { "\xe0\xa0\x80", 3 }, { "\xed\x9f\xbf", 3 },
    { "\xee\x80\x80", 3 }, { "\xef\xbf\xbf", 3 }, { "\xf0\x90\x80\x80", 4 },
    { "\xf4\x8f\xbf\xbf", 4 },
    { "\xc1\xbf", 2 }, { "\xe0\x9f\xbf", 3 }, { "\xf0\x8f\xbf\xbf", 4 }, { "\xed\xa0\x80", 3 },
    { "\xed\xbf\xbf", 3 }, { "\xf4\x90\x80\x80", 4 }, { "\xf8\x88\x80\x80\x80", 5 },
    { "\x80", 1 }, { "\xff", 1 },
    /* cut short, with the bytes that would have continued it next in the memory */
    { "seed\xc3\xa9", 5 }, { "\xe2\x82\xac", 2 }, { "\xf0\x9f\x98\x80", 3 },
    { "\xf0\x9f\x98\x80", 2 },
    { "\xc3(", 2 }, { "\xe2(\xa1", 3 }, { "\xe2\x82(", 3 }, { "\xf0\x9f\x98(", 4 },
  };
  for (size_t i = 0; i < sizeof EDGES / sizeof EDGES[0]; i++)
    printf("UTF-8's edges, %zu: errno %d\n", i,
           __wasi_path_filestat_get(pre, 0, EDGES[i].s, EDGES[i].n, &st));
  printf("a name that is UTF-8: made errno %d\n",
         __wasi_path_create_directory(pre, "\xc3\xa9\xe2\x82\xac\xf0\x9f\x98\x80", 9));
  /* names of the host's that are no strings, where the suite could make
     them (odd/ holds one, badlink leads to one): the directory is not
     listed past the name, and the link's text is not handed out */
  __wasi_fd_t odd;
  e = __wasi_path_open(pre, 0, "odd", 3, __WASI_OFLAGS_DIRECTORY, DIRR, ALL, 0, &odd);
  if (e) printf("odd: errno %d\n", e);
  else {
    static uint8_t ents[1024];
    __wasi_size_t got = 0;
    e = __wasi_fd_readdir(odd, ents, sizeof ents, 0, &got);
    if (e) printf("odd: read to errno %d\n", e);
    else printf("odd: read, %s\n", got ? "some entries" : "none");
    __wasi_fd_close(odd);
  }
  uint8_t text[64];
  __wasi_size_t tn = 0;
  e = __wasi_path_readlink(pre, "badlink", 7, text, sizeof text, &tn);
  if (e) printf("badlink: errno %d\n", e);
  else printf("badlink: read, %u bytes\n", (unsigned)tn);
  /* a time before 1970 is none the 64 bits without a sign say: 0 */
  e = __wasi_path_filestat_get(pre, 0, "old.txt", 7, &st);
  if (e) printf("a file from before 1970: errno %d\n", e);
  else printf("a file from before 1970: modified at %llu\n", (unsigned long long)st.mtim);
  /* ... and 1970's first second is said */
  static const uint64_t FIRST[] = { 0, 1, 999999999 };
  for (size_t i = 0; i < sizeof FIRST / sizeof FIRST[0]; i++) {
    e = __wasi_path_filestat_set_times(pre, 0, "seed.txt", 8, (int64_t)FIRST[i], (int64_t)FIRST[i],
                                       __WASI_FSTFLAGS_ATIM | __WASI_FSTFLAGS_MTIM);
    if (!e) e = __wasi_path_filestat_get(pre, 0, "seed.txt", 8, &st);
    if (e) printf("1970's first second and %llu: errno %d\n", (unsigned long long)FIRST[i], e);
    else printf("1970's first second and %llu: modified at %llu\n", (unsigned long long)FIRST[i],
                (unsigned long long)st.mtim);
  }
}

int main(int argc, char **argv) {
  /* one section, where the first argument names one: the suite's own
     arguments name none */
  static const char *const SECTIONS[] = { "stat", "open", "mkdir", "unlink", "rmdir", "readlink",
                                          "times", "two", "symlink", "rw", "limits" };
  const char *only = "";
  for (size_t i = 0; argc > 1 && i < sizeof SECTIONS / sizeof SECTIONS[0]; i++)
    if (!strcmp(argv[1], SECTIONS[i])) only = SECTIONS[i];
#define WANT(s) (!*only || !strcmp(only, s))
  if (WANT("stat")) sweep_stat();
  if (WANT("open")) sweep_open(*only && argc > 2 ? argv[2] : 0);
  if (WANT("mkdir")) sweep_one("create_directory", do_mkdir);
  if (WANT("unlink")) sweep_one("unlink_file", do_unlink);
  if (WANT("rmdir")) sweep_one("remove_directory", do_rmdir);
  if (WANT("readlink")) sweep_readlink();
  if (WANT("times")) sweep_times();
  if (WANT("two")) sweep_two();
  if (WANT("symlink")) sweep_symlink();
  if (WANT("rw")) rw();
  if (WANT("limits")) limits();
  fixture();
  wipe(fx);
  __wasi_fd_close(fx);
  __wasi_path_remove_directory(pre, "fx", 2);
  printf("done\n");
  return 0;
}
