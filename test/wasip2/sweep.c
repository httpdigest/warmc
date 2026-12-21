/* wasi:filesystem by the table: every name of a list, through every call
   that takes a name, with every setting of the call's flags, each on a
   directory made anew -- and what the directory holds afterwards where the
   call changed it.  Then the calls that take no name: a file read and
   written at every kind of offset, its length set, streams that append,
   directories read, pollables; and how far a name goes: chains of links,
   deep trees, long names.  Every line is what both hosts must print.

   With the argument `own` the program does instead what this host does
   and wasmtime refuses, and says what came of it, for the suite to hold
   to what it expects: descriptors that synchronise, a hard link to what a
   link leads to, and the one bound this host has on a name's length.

   /d is the directory the suite seeds. */
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <wasi/wasip2.h>

typedef filesystem_own_descriptor_t desc_t;
typedef filesystem_error_code_t ec_t;
#define B(d) filesystem_borrow_descriptor(d)

static desc_t pre_d;

#define RD  FILESYSTEM_DESCRIPTOR_FLAGS_READ
#define WR  FILESYSTEM_DESCRIPTOR_FLAGS_WRITE
#define MUT FILESYSTEM_DESCRIPTOR_FLAGS_MUTATE_DIRECTORY
#define O_CREATE FILESYSTEM_OPEN_FLAGS_CREATE
#define O_DIR    FILESYSTEM_OPEN_FLAGS_DIRECTORY
#define O_EXCL   FILESYSTEM_OPEN_FLAGS_EXCLUSIVE
#define O_TRUNC  FILESYSTEM_OPEN_FLAGS_TRUNCATE

static wasip2_string_t S(const char *s) {
  wasip2_string_t p = { (uint8_t *)s, strlen(s) };
  return p;
}

static bool open_at(desc_t dir, int pflags, const char *path, int oflags, int dflags,
                    desc_t *out, ec_t *err) {
  wasip2_string_t p = S(path);
  return filesystem_method_descriptor_open_at(B(dir), pflags, &p, oflags, dflags, out, err);
}

static desc_t must_open(desc_t dir, const char *path, int oflags, int dflags) {
  desc_t d = { 0 };
  ec_t err = 0;
  if (!open_at(dir, 0, path, oflags, dflags, &d, &err)) {
    printf("FIXTURE: open %s: error-code %d\n", path, err);
    exit(3);
  }
  return d;
}

static void must(bool ok, const char *what, ec_t err) {
  if (!ok) { printf("FIXTURE: %s: error-code %d\n", what, err); exit(3); }
}

static void put_file(desc_t dir, const char *path, const char *s) {
  desc_t d = must_open(dir, path, O_CREATE | O_TRUNC, RD | WR);
  wasip2_list_u8_t buf = { (uint8_t *)s, strlen(s) };
  filesystem_filesize_t n = 0;
  ec_t err = 0;
  must(filesystem_method_descriptor_write(B(d), &buf, 0, &n, &err), "write", err);
  filesystem_descriptor_drop_own(d);
}

static void put_dir(desc_t dir, const char *path) {
  wasip2_string_t p = S(path);
  ec_t err = 0;
  must(filesystem_method_descriptor_create_directory_at(B(dir), &p, &err), path, err);
}

static void put_link(desc_t dir, const char *target, const char *path) {
  wasip2_string_t t = S(target), p = S(path);
  ec_t err = 0;
  must(filesystem_method_descriptor_symlink_at(B(dir), &t, &p, &err), path, err);
}

/* ---- what a directory holds: its entries by name, each with its type,
   a file's length and a link's target, a directory's own entries inside
   brackets */
typedef struct { char name[64]; int type; } Ent;

static int by_name(const void *a, const void *b) {
  return strcmp(((const Ent *)a)->name, ((const Ent *)b)->name);
}

static int entries(desc_t dir, Ent *out, int max) {
  filesystem_own_directory_entry_stream_t ds;
  ec_t err = 0;
  if (!filesystem_method_descriptor_read_directory(B(dir), &ds, &err)) return -1 - (int)err;
  int n = 0;
  for (;;) {
    filesystem_option_directory_entry_t e;
    if (!filesystem_method_directory_entry_stream_read_directory_entry(
            filesystem_borrow_directory_entry_stream(ds), &e, &err)) {
      n = -1 - (int)err;
      break;
    }
    if (!e.is_some) break;
    if (n < max) {
      size_t l = e.val.name.len < 63 ? e.val.name.len : 63;
      memcpy(out[n].name, e.val.name.ptr, l);
      out[n].name[l] = 0;
      out[n].type = e.val.type;
      n++;
    }
    wasip2_string_free(&e.val.name);
  }
  filesystem_directory_entry_stream_drop_own(ds);
  if (n > 0) qsort(out, (size_t)n, sizeof *out, by_name);
  return n;
}

static char *digest_into(desc_t dir, char *at, char *end, int depth) {
  Ent es[48];
  int n = entries(dir, es, 48);
  if (n < 0) { at += snprintf(at, (size_t)(end - at), "!%d", -1 - n); return at; }
  for (int i = 0; i < n && at < end - 200; i++) {
    at += snprintf(at, (size_t)(end - at), "%s%s", i ? " " : "", es[i].name);
    wasip2_string_t p = S(es[i].name);
    filesystem_descriptor_stat_t st;
    ec_t err = 0;
    if (!filesystem_method_descriptor_stat_at(B(dir), 0, &p, &st, &err)) {
      at += snprintf(at, (size_t)(end - at), "!%d", err);
      continue;
    }
    if (st.type != es[i].type) at += snprintf(at, (size_t)(end - at), "?%d/%d", es[i].type, st.type);
    if (st.type == FILESYSTEM_DESCRIPTOR_TYPE_REGULAR_FILE) {
      at += snprintf(at, (size_t)(end - at), ":%llu", (unsigned long long)st.size);
      if (st.link_count != 1)
        at += snprintf(at, (size_t)(end - at), "x%llu", (unsigned long long)st.link_count);
    } else if (st.type == FILESYSTEM_DESCRIPTOR_TYPE_SYMBOLIC_LINK) {
      wasip2_string_t t;
      if (filesystem_method_descriptor_readlink_at(B(dir), &p, &t, &err)) {
        at += snprintf(at, (size_t)(end - at), "->%.*s", (int)t.len, (const char *)t.ptr);
        wasip2_string_free(&t);
      } else at += snprintf(at, (size_t)(end - at), "->!%d", err);
    } else if (st.type == FILESYSTEM_DESCRIPTOR_TYPE_DIRECTORY) {
      desc_t sub;
      if (depth < 3 && open_at(dir, 0, es[i].name, O_DIR, RD, &sub, &err)) {
        at += snprintf(at, (size_t)(end - at), "[");
        at = digest_into(sub, at, end, depth + 1);
        at += snprintf(at, (size_t)(end - at), "]");
        filesystem_descriptor_drop_own(sub);
      } else at += snprintf(at, (size_t)(end - at), "[!%d]", err);
    } else at += snprintf(at, (size_t)(end - at), "#%d", st.type);
  }
  return at;
}

static char pristine[2048], now[2048];

/* ---- a directory emptied: everything in it unlinked, its directories
   emptied first */
static void wipe(desc_t dir) {
  Ent es[48];
  int n = entries(dir, es, 48);
  for (int i = 0; i < n; i++) {
    wasip2_string_t p = S(es[i].name);
    ec_t err = 0;
    if (es[i].type == FILESYSTEM_DESCRIPTOR_TYPE_DIRECTORY) {
      desc_t sub;
      if (open_at(dir, 0, es[i].name, O_DIR, RD | MUT, &sub, &err)) {
        wipe(sub);
        filesystem_descriptor_drop_own(sub);
      }
      must(filesystem_method_descriptor_remove_directory_at(B(dir), &p, &err), "rmdir", err);
    } else {
      must(filesystem_method_descriptor_unlink_file_at(B(dir), &p, &err), "unlink", err);
    }
  }
}

/* The fixture: /d/fx, holding a file, a directory with a file, an empty
   directory, and links to each kind of place a link can lead. */
static desc_t fx;
static bool dirty = true;

static void fixture(void) {
  if (!dirty) return;
  ec_t err = 0;
  if (fx.__handle) { wipe(fx); filesystem_descriptor_drop_own(fx); }
  else {
    wasip2_string_t p = S("fx");
    filesystem_method_descriptor_create_directory_at(B(pre_d), &p, &err);
  }
  fx = must_open(pre_d, "fx", O_DIR, RD | MUT);
  wipe(fx);
  put_file(fx, "f", "file\n");
  put_dir(fx, "sd");
  put_file(fx, "sd/in", "inner file\n");
  put_dir(fx, "ed");
  put_link(fx, "f", "lf");
  put_link(fx, "sd", "ld");
  put_link(fx, "absent", "dang");
  put_link(fx, "..", "lup");
  put_link(fx, "loop", "loop");
  put_link(fx, ".", "lself");
  put_link(fx, "sd/in", "lin");
  put_link(fx, "lf", "llf");
  digest_into(fx, pristine, pristine + sizeof pristine, 0);
  dirty = false;
}

/* what the call left, where that is not what it found */
static void after(void) {
  digest_into(fx, now, now + sizeof now, 0);
  if (strcmp(now, pristine)) {
    printf("    left: %s\n", now);
    dirty = true;
  }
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

static void sweep_stat(void) {
  for (size_t i = 0; i < NPATHS; i++)
    for (int fl = 0; fl < 2; fl++) {
      fixture();
      wasip2_string_t p = S(PATHS[i]);
      filesystem_descriptor_stat_t st;
      ec_t err = 0;
      if (filesystem_method_descriptor_stat_at(B(fx), fl, &p, &st, &err))
        printf("stat-at %d %s: type %d size %llu\n", fl, show(PATHS[i]), st.type,
               st.type == FILESYSTEM_DESCRIPTOR_TYPE_DIRECTORY ? 0ull
                                                               : (unsigned long long)st.size);
      else printf("stat-at %d %s: error-code %d\n", fl, show(PATHS[i]), err);
      filesystem_metadata_hash_value_t h, h2;
      bool a = filesystem_method_descriptor_metadata_hash_at(B(fx), fl, &p, &h, &err);
      ec_t e1 = err;
      bool b = filesystem_method_descriptor_metadata_hash_at(B(fx), fl, &p, &h2, &err);
      if (!a) printf("metadata-hash-at %d %s: error-code %d\n", fl, show(PATHS[i]), e1);
      else if (!b || h.lower != h2.lower || h.upper != h2.upper)
        printf("metadata-hash-at %d %s: two answers\n", fl, show(PATHS[i]));
    }
}

static void sweep_open(void) {
  static const int OF[] = { 0, O_CREATE, O_DIR, O_CREATE | O_EXCL, O_TRUNC, O_CREATE | O_DIR,
                            O_CREATE | O_TRUNC, O_EXCL, O_DIR | O_TRUNC, O_DIR | O_EXCL,
                            O_CREATE | O_EXCL | O_TRUNC, 15 };
  static const int DF[] = { 0, RD, WR, RD | WR, MUT, RD | MUT, WR | MUT };
  for (size_t i = 0; i < NPATHS; i++)
    for (int fl = 0; fl < 2; fl++)
      for (size_t o = 0; o < sizeof OF / sizeof OF[0]; o++)
        for (size_t f = 0; f < sizeof DF / sizeof DF[0]; f++) {
          fixture();
          desc_t d;
          ec_t err = 0;
          printf("open-at %d %s o%d f%d: ", fl, show(PATHS[i]), OF[o], DF[f]);
          if (!open_at(fx, fl, PATHS[i], OF[o], DF[f], &d, &err)) {
            printf("error-code %d\n", err);
          } else {
            filesystem_descriptor_flags_t got = 0;
            filesystem_descriptor_type_t ty = 0;
            bool a = filesystem_method_descriptor_get_flags(B(d), &got, &err);
            ec_t e1 = err;
            bool b = filesystem_method_descriptor_get_type(B(d), &ty, &err);
            if (a) printf("flags %d ", got); else printf("flags error-code %d ", e1);
            if (b) printf("type %d", ty); else printf("type error-code %d", err);
            /* what it may do, by doing it */
            wasip2_tuple2_list_u8_bool_t r;
            if (filesystem_method_descriptor_read(B(d), 4, 0, &r, &err)) {
              printf(" read %zu", r.f0.len);
              wasip2_list_u8_free(&r.f0);
            } else printf(" read !%d", err);
            wasip2_list_u8_t buf = { (uint8_t *)"W", 1 };
            filesystem_filesize_t n = 0;
            if (filesystem_method_descriptor_write(B(d), &buf, 1, &n, &err))
              printf(" write %llu", (unsigned long long)n);
            else printf(" write !%d", err);
            wasip2_string_t np = S("made");
            if (filesystem_method_descriptor_create_directory_at(B(d), &np, &err)) {
              printf(" mkdir ok");
              filesystem_method_descriptor_remove_directory_at(B(d), &np, &err);
            } else printf(" mkdir !%d", err);
            printf("\n");
            filesystem_descriptor_drop_own(d);
          }
          after();
        }
}

typedef bool (*path_fn)(filesystem_borrow_descriptor_t, wasip2_string_t *, ec_t *);

static void sweep_one(const char *what, path_fn fn) {
  for (size_t i = 0; i < NPATHS; i++) {
    fixture();
    wasip2_string_t p = S(PATHS[i]);
    ec_t err = 0;
    if (fn(B(fx), &p, &err)) printf("%s %s: ok\n", what, show(PATHS[i]));
    else printf("%s %s: error-code %d\n", what, show(PATHS[i]), err);
    after();
  }
}

static void sweep_readlink(void) {
  for (size_t i = 0; i < NPATHS; i++) {
    fixture();
    wasip2_string_t p = S(PATHS[i]), t;
    ec_t err = 0;
    if (filesystem_method_descriptor_readlink_at(B(fx), &p, &t, &err)) {
      printf("readlink-at %s: [%.*s]\n", show(PATHS[i]), (int)t.len, (const char *)t.ptr);
      wasip2_string_free(&t);
    } else printf("readlink-at %s: error-code %d\n", show(PATHS[i]), err);
  }
}

static void sweep_times(void) {
  filesystem_new_timestamp_t t;
  t.tag = FILESYSTEM_NEW_TIMESTAMP_TIMESTAMP;
  t.val.timestamp.seconds = 1000000;
  t.val.timestamp.nanoseconds = 5;
  for (size_t i = 0; i < NPATHS; i++)
    for (int fl = 0; fl < 2; fl++) {
      fixture();
      wasip2_string_t p = S(PATHS[i]);
      ec_t err = 0;
      if (filesystem_method_descriptor_set_times_at(B(fx), fl, &p, &t, &t, &err)) {
        printf("set-times-at %d %s: ok", fl, show(PATHS[i]));
        /* whose times they are now */
        static const char *const WHO[] = { "f", "sd", "ed", "lf", "ld", "dang", "lup", "loop",
                                           "lself", "lin", "llf", "sd/in", "." };
        for (size_t w = 0; w < sizeof WHO / sizeof WHO[0]; w++) {
          wasip2_string_t wp = S(WHO[w]);
          filesystem_descriptor_stat_t st;
          if (filesystem_method_descriptor_stat_at(B(fx), 0, &wp, &st, &err) &&
              st.data_modification_timestamp.is_some &&
              st.data_modification_timestamp.val.seconds == 1000000)
            printf(" %s", WHO[w]);
        }
        printf("\n");
        dirty = true;
      } else printf("set-times-at %d %s: error-code %d\n", fl, show(PATHS[i]), err);
    }
  /* a time that no time of the host holds, of a name that is none, one
     that is a file's and one that leaves the directory: which is said */
  static const char *const WHICH[] = { "absent", "f", "../x", "f/x", "" };
  filesystem_new_timestamp_t late;
  late.tag = FILESYSTEM_NEW_TIMESTAMP_TIMESTAMP;
  late.val.timestamp.seconds = UINT64_MAX;
  late.val.timestamp.nanoseconds = 0;
  for (size_t i = 0; i < sizeof WHICH / sizeof WHICH[0]; i++)
    for (int first = 0; first < 2; first++) {
      fixture();
      wasip2_string_t p = S(WHICH[i]);
      ec_t err = 0;
      if (filesystem_method_descriptor_set_times_at(B(fx), 0, &p, first ? &late : &t, first ? &t : &late, &err))
        printf("set-times-at too late %d %s: ok\n", first, show(WHICH[i]));
      else printf("set-times-at too late %d %s: error-code %d\n", first, show(WHICH[i]), err);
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
      for (int op = 0; op < 2; op++) {
        fixture();
        wasip2_string_t a = S(TWO[i]), b = S(TWO[j]);
        ec_t err = 0;
        bool ok;
        if (op == 0) ok = filesystem_method_descriptor_rename_at(B(fx), &a, B(fx), &b, &err);
        else ok = filesystem_method_descriptor_link_at(B(fx), op - 1, &a, B(fx), &b, &err);
        static const char *const OP[] = { "rename-at", "link-at 0", "link-at 1" };
        if (ok) printf("%s %s %s: ok\n", OP[op], show(TWO[i]), show(TWO[j]));
        else printf("%s %s %s: error-code %d\n", OP[op], show(TWO[i]), show(TWO[j]), err);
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
      wasip2_string_t t = S(TARGETS[i]), p = S(NAMES[j]);
      ec_t err = 0;
      if (filesystem_method_descriptor_symlink_at(B(fx), &t, &p, &err))
        printf("symlink-at %s %s: ok\n", show(TARGETS[i]), show(NAMES[j]));
      else
        printf("symlink-at %s %s: error-code %d\n", show(TARGETS[i]), show(NAMES[j]), err);
      after();
    }
}

/* ---- a file read and written at every kind of offset */
static void rw(void) {
  static const uint64_t OFFS[] = { 0, 1, 4, 5, 6, 100, 1ull << 31, 1ull << 32, (1ull << 63) - 1,
                                   1ull << 63, ~0ull };
  static const uint64_t LENS[] = { 0, 1, 5, 6, 100, 1ull << 21, (1ull << 21) + 1, 1ull << 32,
                                   1ull << 63, ~0ull };
  static const int MODES[] = { RD, WR, RD | WR };
  for (int m = 0; m < 3; m++) {
    fixture();
    desc_t d = must_open(fx, "f", 0, MODES[m]);
    for (size_t o = 0; o < sizeof OFFS / sizeof OFFS[0]; o++)
      for (size_t l = 0; l < sizeof LENS / sizeof LENS[0]; l++) {
        wasip2_tuple2_list_u8_bool_t r;
        ec_t err = 0;
        if (filesystem_method_descriptor_read(B(d), LENS[l], OFFS[o], &r, &err)) {
          printf("read mode %d len %llu at %llu: %zu bytes end %d\n", MODES[m],
                 (unsigned long long)LENS[l], (unsigned long long)OFFS[o], r.f0.len, r.f1);
          wasip2_list_u8_free(&r.f0);
        } else
          printf("read mode %d len %llu at %llu: error-code %d\n", MODES[m],
                 (unsigned long long)LENS[l], (unsigned long long)OFFS[o], err);
      }
    for (size_t o = 0; o < sizeof OFFS / sizeof OFFS[0]; o++)
      for (int n = 0; n < 3; n++) {
        if (OFFS[o] >= 1ull << 31 && OFFS[o] < (1ull << 63) - 1) continue;  /* no big files */
        wasip2_list_u8_t buf = { (uint8_t *)"xyz", (size_t)n };
        filesystem_filesize_t done = 0;
        ec_t err = 0;
        if (filesystem_method_descriptor_write(B(d), &buf, OFFS[o], &done, &err))
          printf("write mode %d %d bytes at %llu: %llu\n", MODES[m], n,
                 (unsigned long long)OFFS[o], (unsigned long long)done);
        else
          printf("write mode %d %d bytes at %llu: error-code %d\n", MODES[m], n,
                 (unsigned long long)OFFS[o], err);
      }
    filesystem_descriptor_drop_own(d);
    after();
    dirty = true;
  }
  /* a directory is no file */
  fixture();
  desc_t d = must_open(fx, "sd", O_DIR, RD);
  wasip2_tuple2_list_u8_bool_t r;
  ec_t err = 0;
  for (int len = 0; len < 2; len++)
    if (filesystem_method_descriptor_read(B(d), (uint64_t)len, 0, &r, &err))
      printf("read a directory, %d: %zu bytes end %d\n", len, r.f0.len, r.f1);
    else printf("read a directory, %d: error-code %d\n", len, err);
  for (int len = 0; len < 2; len++) {
    wasip2_list_u8_t buf = { (uint8_t *)"x", (size_t)len };
    filesystem_filesize_t done = 0;
    if (filesystem_method_descriptor_write(B(d), &buf, 0, &done, &err))
      printf("write a directory, %d: %llu\n", len, (unsigned long long)done);
    else printf("write a directory, %d: error-code %d\n", len, err);
  }
  filesystem_descriptor_drop_own(d);
}

static void sizes(void) {
  static const uint64_t SIZES[] = { 0, 3, 5, 4096, 1ull << 32, (1ull << 63) - 1, 1ull << 63,
                                    ~0ull };
  static const int MODES[] = { RD, WR, RD | WR };
  for (int m = 0; m < 3; m++)
    for (size_t s = 0; s < sizeof SIZES / sizeof SIZES[0]; s++) {
      fixture();
      desc_t d = must_open(fx, "f", 0, MODES[m]);
      ec_t err = 0;
      if (filesystem_method_descriptor_set_size(B(d), SIZES[s], &err))
        printf("set-size mode %d to %llu: ok\n", MODES[m], (unsigned long long)SIZES[s]);
      else
        printf("set-size mode %d to %llu: error-code %d\n", MODES[m],
               (unsigned long long)SIZES[s], err);
      if (filesystem_method_descriptor_sync(B(d), &err)) printf("  sync: ok\n");
      else printf("  sync: error-code %d\n", err);
      if (filesystem_method_descriptor_sync_data(B(d), &err)) printf("  sync-data: ok\n");
      else printf("  sync-data: error-code %d\n", err);
      filesystem_descriptor_drop_own(d);
      after();
      if (dirty) {   /* no file of four gigabytes left lying */
        d = must_open(fx, "f", O_TRUNC, WR);
        filesystem_descriptor_drop_own(d);
      }
    }
  fixture();
  static const int DM[] = { RD, RD | MUT };
  for (int m = 0; m < 2; m++) {
    desc_t d = must_open(fx, "sd", O_DIR, DM[m]);
    ec_t err = 0;
    if (filesystem_method_descriptor_set_size(B(d), 0, &err)) printf("set-size a directory: ok\n");
    else printf("set-size a directory: error-code %d\n", err);
    if (filesystem_method_descriptor_sync(B(d), &err)) printf("sync a directory: ok\n");
    else printf("sync a directory: error-code %d\n", err);
    if (filesystem_method_descriptor_sync_data(B(d), &err)) printf("sync-data a directory: ok\n");
    else printf("sync-data a directory: error-code %d\n", err);
    filesystem_descriptor_stat_t st;
    if (filesystem_method_descriptor_stat(B(d), &st, &err)) printf("stat a directory: type %d\n", st.type);
    else printf("stat a directory: error-code %d\n", err);
    filesystem_descriptor_drop_own(d);
  }
}

/* ---- streams of a file */
static void put(streams_own_output_stream_t s, const char *what, const char *bytes) {
  wasip2_list_u8_t buf = { (uint8_t *)bytes, strlen(bytes) };
  streams_stream_error_t se;
  if (streams_method_output_stream_blocking_write_and_flush(streams_borrow_output_stream(s),
                                                            &buf, &se)) {
    printf("%s: ok\n", what);
  } else if (se.tag == STREAMS_STREAM_ERROR_CLOSED) {
    printf("%s: closed\n", what);
  } else {
    filesystem_error_code_t ec = 0;
    bool some = filesystem_filesystem_error_code(
        io_error_borrow_error(se.val.last_operation_failed), &ec);
    printf("%s: failed, error-code %d\n", what, some ? ec : -1);
    io_error_error_drop_own(se.val.last_operation_failed);
  }
}

static void show_file(const char *what, const char *path) {
  desc_t d = must_open(fx, path, 0, RD);
  wasip2_tuple2_list_u8_bool_t r;
  ec_t err = 0;
  if (!filesystem_method_descriptor_read(B(d), 65536, 0, &r, &err)) {
    printf("%s: read error-code %d\n", what, err);
  } else {
    printf("%s: %zu bytes [", what, r.f0.len);
    for (size_t i = 0; i < r.f0.len && i < 60; i++)
      putchar(r.f0.ptr[i] >= 32 && r.f0.ptr[i] < 127 ? r.f0.ptr[i] : '.');
    printf("]\n");
    wasip2_list_u8_free(&r.f0);
  }
  filesystem_descriptor_drop_own(d);
}

static void appends(void) {
  fixture();
  desc_t d = must_open(fx, "f", 0, RD | WR);
  desc_t d2 = must_open(fx, "f", 0, RD | WR);
  streams_own_output_stream_t a, b, w;
  ec_t err = 0;
  must(filesystem_method_descriptor_append_via_stream(B(d), &a, &err), "append", err);
  must(filesystem_method_descriptor_append_via_stream(B(d), &b, &err), "append", err);
  put(a, "append, first", "A1.");
  put(b, "append by another stream", "B1.");
  put(a, "append again by the first", "A2.");
  show_file("two appending streams", "f");
  /* the file grown by a write at an offset */
  wasip2_list_u8_t buf = { (uint8_t *)"0123456789", 10 };
  filesystem_filesize_t n = 0;
  must(filesystem_method_descriptor_write(B(d2), &buf, 30, &n, &err), "write", err);
  put(a, "append after the file grew", "A3.");
  show_file("appended to the grown file", "f");
  /* the file cut short */
  must(filesystem_method_descriptor_set_size(B(d2), 2, &err), "set-size", err);
  put(b, "append after the file shrank", "B2.");
  show_file("appended to the shrunk file", "f");
  /* a stream at an offset beside one that appends */
  must(filesystem_method_descriptor_write_via_stream(B(d), 1, &w, &err), "write-via-stream", err);
  put(w, "write at an offset", "w");
  put(a, "append after that", "A4.");
  put(w, "write on", "W");
  show_file("offset and append", "f");
  /* a write at an offset through the descriptor an appending stream is of */
  buf.ptr = (uint8_t *)"#";
  buf.len = 1;
  must(filesystem_method_descriptor_write(B(d), &buf, 0, &n, &err), "write", err);
  show_file("a write at nought after appends", "f");
  streams_output_stream_drop_own(a);
  streams_output_stream_drop_own(b);
  streams_output_stream_drop_own(w);
  /* append through a descriptor that may not write, and of a directory */
  desc_t ro = must_open(fx, "f", 0, RD);
  if (filesystem_method_descriptor_append_via_stream(B(ro), &a, &err)) {
    put(a, "append through a reader", "no");
    streams_output_stream_drop_own(a);
  } else printf("append-via-stream of a reader: error-code %d\n", err);
  if (filesystem_method_descriptor_write_via_stream(B(ro), 0, &a, &err)) {
    put(a, "write through a reader", "no");
    streams_output_stream_drop_own(a);
  } else printf("write-via-stream of a reader: error-code %d\n", err);
  desc_t wo = must_open(fx, "f", 0, WR);
  streams_own_input_stream_t in;
  if (filesystem_method_descriptor_read_via_stream(B(wo), 0, &in, &err)) {
    wasip2_list_u8_t got;
    streams_stream_error_t se;
    if (streams_method_input_stream_blocking_read(streams_borrow_input_stream(in), 4, &got, &se))
      printf("read through a writer: %zu bytes\n", got.len);
    else printf("read through a writer: stream-error %d\n", se.tag);
    streams_input_stream_drop_own(in);
  } else printf("read-via-stream of a writer: error-code %d\n", err);
  desc_t dir = must_open(fx, "sd", O_DIR, RD);
  if (filesystem_method_descriptor_append_via_stream(B(dir), &a, &err)) printf("append-via-stream of a directory: ok\n");
  else printf("append-via-stream of a directory: error-code %d\n", err);
  if (filesystem_method_descriptor_write_via_stream(B(dir), 0, &a, &err)) printf("write-via-stream of a directory: ok\n");
  else printf("write-via-stream of a directory: error-code %d\n", err);
  if (filesystem_method_descriptor_read_via_stream(B(dir), 0, &in, &err)) printf("read-via-stream of a directory: ok\n");
  else printf("read-via-stream of a directory: error-code %d\n", err);
  /* a stream outlives the descriptor it was made of */
  must(filesystem_method_descriptor_append_via_stream(B(d), &a, &err), "append", err);
  filesystem_descriptor_drop_own(d);
  put(a, "append after the descriptor was dropped", "late");
  streams_output_stream_drop_own(a);
  show_file("the file at the end", "f");
  filesystem_descriptor_drop_own(d2);
  filesystem_descriptor_drop_own(ro);
  filesystem_descriptor_drop_own(wo);
  filesystem_descriptor_drop_own(dir);
  dirty = true;
}

/* ---- directories read */
static void dirs(void) {
  fixture();
  ec_t err = 0;
  filesystem_own_directory_entry_stream_t ds;
  desc_t f = must_open(fx, "f", 0, RD);
  if (filesystem_method_descriptor_read_directory(B(f), &ds, &err)) printf("read-directory of a file: ok\n");
  else printf("read-directory of a file: error-code %d\n", err);
  filesystem_descriptor_drop_own(f);

  /* a stream outlives its directory's descriptor, and its end is its end
     however often it is asked */
  desc_t ed = must_open(fx, "ed", O_DIR, RD | MUT);
  put_file(ed, "one", "1");
  must(filesystem_method_descriptor_read_directory(B(ed), &ds, &err), "read-directory", err);
  filesystem_descriptor_drop_own(ed);
  for (int i = 0; i < 4; i++) {
    filesystem_option_directory_entry_t e;
    if (!filesystem_method_directory_entry_stream_read_directory_entry(
            filesystem_borrow_directory_entry_stream(ds), &e, &err))
      printf("entry %d: error-code %d\n", i, err);
    else if (!e.is_some) printf("entry %d: none\n", i);
    else {
      printf("entry %d: %.*s type %d\n", i, (int)e.val.name.len, (const char *)e.val.name.ptr,
             e.val.type);
      wasip2_string_free(&e.val.name);
    }
  }
  filesystem_directory_entry_stream_drop_own(ds);

  /* two streams of one directory are two readings of it */
  desc_t sd = must_open(fx, "sd", O_DIR, RD | MUT);
  put_file(sd, "b", "");
  put_file(sd, "c", "");
  filesystem_own_directory_entry_stream_t s1, s2;
  must(filesystem_method_descriptor_read_directory(B(sd), &s1, &err), "read-directory", err);
  filesystem_option_directory_entry_t e;
  int n1 = 0, n2 = 0;
  must(filesystem_method_directory_entry_stream_read_directory_entry(
           filesystem_borrow_directory_entry_stream(s1), &e, &err), "entry", err);
  n1 += e.is_some;
  must(filesystem_method_descriptor_read_directory(B(sd), &s2, &err), "read-directory", err);
  while (filesystem_method_directory_entry_stream_read_directory_entry(
             filesystem_borrow_directory_entry_stream(s2), &e, &err) && e.is_some) n2++;
  while (filesystem_method_directory_entry_stream_read_directory_entry(
             filesystem_borrow_directory_entry_stream(s1), &e, &err) && e.is_some) n1++;
  printf("two streams of a directory of three: %d and %d\n", n1, n2);
  filesystem_directory_entry_stream_drop_own(s1);
  filesystem_directory_entry_stream_drop_own(s2);
  filesystem_descriptor_drop_own(sd);
  dirty = true;
}

/* ---- pollables: the indices a poll gives, in order -- the order is the
   host's own */
static int by_u32(const void *a, const void *b) {
  uint32_t x = *(const uint32_t *)a, y = *(const uint32_t *)b;
  return x < y ? -1 : x > y;
}

static void show_indices(wasip2_list_u32_t *l) {
  qsort(l->ptr, l->len, sizeof *l->ptr, by_u32);
  for (size_t i = 0; i < l->len; i++) printf(" %u", l->ptr[i]);
}

static void polls(void) {
  poll_own_pollable_t now0 = monotonic_clock_subscribe_duration(0);
  poll_own_pollable_t past = monotonic_clock_subscribe_instant(0);
  poll_own_pollable_t far = monotonic_clock_subscribe_duration(3600ull * 1000000000ull);
  poll_own_pollable_t never = monotonic_clock_subscribe_instant(~0ull);
  poll_own_pollable_t huge = monotonic_clock_subscribe_duration(~0ull);
  printf("ready: an hour %d, the last instant %d, "
         "the longest duration %d\n",
         poll_method_pollable_ready(poll_borrow_pollable(far)),
         poll_method_pollable_ready(poll_borrow_pollable(never)),
         poll_method_pollable_ready(poll_borrow_pollable(huge)));
  poll_borrow_pollable_t l[6] = { poll_borrow_pollable(far), poll_borrow_pollable(now0),
                                  poll_borrow_pollable(never), poll_borrow_pollable(past),
                                  poll_borrow_pollable(now0), poll_borrow_pollable(huge) };
  poll_list_borrow_pollable_t in = { l, 6 };
  wasip2_list_u32_t out;
  poll_poll(&in, &out);
  printf("poll of six:");
  show_indices(&out);
  printf("\n");
  wasip2_list_u32_free(&out);
  /* The duration starts at subscription, even if the runner preempts us
     before we get to poll. */
  uint64_t t0 = monotonic_clock_now();
  poll_own_pollable_t soon = monotonic_clock_subscribe_duration(20000000ull);
  poll_borrow_pollable_t l2[3] = { poll_borrow_pollable(far), poll_borrow_pollable(soon),
                                   poll_borrow_pollable(never) };
  in.ptr = l2;
  in.len = 3;
  poll_poll(&in, &out);
  uint64_t dt = monotonic_clock_now() - t0;
  printf("poll that waits for a timer:");
  show_indices(&out);
  printf(", after 20 ms or more: %d, and less than a second: %d\n", dt >= 20000000ull,
         dt < 1000000000ull);
  wasip2_list_u32_free(&out);
  printf("ready then: %d\n", poll_method_pollable_ready(poll_borrow_pollable(soon)));
  poll_method_pollable_block(poll_borrow_pollable(soon));
  /* a file's streams are ready */
  fixture();
  desc_t d = must_open(fx, "f", 0, RD | WR);
  streams_own_input_stream_t in_s;
  streams_own_output_stream_t out_s;
  ec_t err = 0;
  must(filesystem_method_descriptor_read_via_stream(B(d), 0, &in_s, &err), "read-via-stream", err);
  must(filesystem_method_descriptor_write_via_stream(B(d), 0, &out_s, &err), "write-via-stream", err);
  poll_own_pollable_t pi = streams_method_input_stream_subscribe(streams_borrow_input_stream(in_s));
  poll_own_pollable_t po = streams_method_output_stream_subscribe(streams_borrow_output_stream(out_s));
  /* (a file's stream to read is ready on this host at once, and on
     wasmtime when a read of its own in the background has come back) */
  poll_method_pollable_block(poll_borrow_pollable(pi));
  poll_borrow_pollable_t l3[3] = { poll_borrow_pollable(far), poll_borrow_pollable(pi),
                                   poll_borrow_pollable(po) };
  in.ptr = l3;
  in.len = 3;
  poll_poll(&in, &out);
  printf("poll of a file's streams:");
  show_indices(&out);
  printf("\n");
  wasip2_list_u32_free(&out);
  poll_pollable_drop_own(pi);
  poll_pollable_drop_own(po);
  streams_input_stream_drop_own(in_s);
  streams_output_stream_drop_own(out_s);
  filesystem_descriptor_drop_own(d);
  poll_pollable_drop_own(now0);
  poll_pollable_drop_own(past);
  poll_pollable_drop_own(far);
  poll_pollable_drop_own(never);
  poll_pollable_drop_own(huge);
  poll_pollable_drop_own(soon);
}

/* ---- a file where a directory is asked for */
static void at_file(void) {
  fixture();
  desc_t f = must_open(fx, "f", 0, RD | WR);
  static const char *const NAMES[] = { "", ".", "x", "..", "f", "/" };
  for (size_t i = 0; i < sizeof NAMES / sizeof NAMES[0]; i++) {
    wasip2_string_t p = S(NAMES[i]), q = S("y"), t;
    ec_t err = 0;
    desc_t d;
    filesystem_descriptor_stat_t st;
    filesystem_metadata_hash_value_t h;
    filesystem_new_timestamp_t now_ts;
    now_ts.tag = FILESYSTEM_NEW_TIMESTAMP_NOW;
    printf("at a file, %s:", show(NAMES[i]));
#define SAY(what, call) do { err = 0; if (call) printf(" " what " ok"); else printf(" " what " !%d", err); } while (0)
    SAY("open", open_at(f, 0, NAMES[i], 0, RD, &d, &err));
    SAY("create", open_at(f, 0, NAMES[i], O_CREATE, RD | WR, &d, &err));
    SAY("stat", filesystem_method_descriptor_stat_at(B(f), 0, &p, &st, &err));
    SAY("hash", filesystem_method_descriptor_metadata_hash_at(B(f), 0, &p, &h, &err));
    SAY("mkdir", filesystem_method_descriptor_create_directory_at(B(f), &p, &err));
    SAY("unlink", filesystem_method_descriptor_unlink_file_at(B(f), &p, &err));
    SAY("rmdir", filesystem_method_descriptor_remove_directory_at(B(f), &p, &err));
    SAY("readlink", filesystem_method_descriptor_readlink_at(B(f), &p, &t, &err));
    SAY("symlink", filesystem_method_descriptor_symlink_at(B(f), &q, &p, &err));
    SAY("times", filesystem_method_descriptor_set_times_at(B(f), 0, &p, &now_ts, &now_ts, &err));
    SAY("rename from", filesystem_method_descriptor_rename_at(B(f), &p, B(fx), &q, &err));
    SAY("rename to", filesystem_method_descriptor_rename_at(B(fx), &q, B(f), &p, &err));
    SAY("link from", filesystem_method_descriptor_link_at(B(f), 0, &p, B(fx), &q, &err));
    SAY("link to", filesystem_method_descriptor_link_at(B(fx), 0, &q, B(f), &p, &err));
    printf("\n");
    after();
  }
  filesystem_own_directory_entry_stream_t ds;
  ec_t err = 0;
  SAY("read-directory of a file", filesystem_method_descriptor_read_directory(B(f), &ds, &err));
  printf("\n");
  filesystem_descriptor_drop_own(f);
}

/* ---- how far a name goes */
static void stat_name(const char *what, const char *path, size_t len, int flags) {
  wasip2_string_t p = { (uint8_t *)path, len };
  filesystem_descriptor_stat_t st;
  ec_t err = 0;
  if (filesystem_method_descriptor_stat_at(B(pre_d), flags, &p, &st, &err))
    printf("%s: type %d\n", what, st.type);
  else printf("%s: error-code %d\n", what, err);
}

static void chain(const char *stem, const char *first, int n) {
  char name[16], target[16];
  for (int i = 1; i <= n; i++) {
    snprintf(name, sizeof name, "%s%d", stem, i);
    if (i == 1) snprintf(target, sizeof target, "%s", first);
    else snprintf(target, sizeof target, "%s%d", stem, i - 1);
    put_link(pre_d, target, name);
  }
}

static void limits(void) {
  static char longp[4200];
  char what[80], name[40];
  /* a name with a NUL in it is no name the host has */
  stat_name("a name with a NUL in it", "se\0d.txt", 8, 0);
  stat_name("a name that ends in a NUL", "seed.txt\0", 9, 0);
  /* one part of a name is 255 bytes at the most */
  for (int n = 250; n <= 260; n += 5) {
    memset(longp, 'a', (size_t)n);
    snprintf(what, sizeof what, "a name of %d bytes", n);
    stat_name(what, longp, (size_t)n, 0);
  }
  /* a long way that leads nowhere far */
  for (int reps = 500; reps <= 2000; reps *= 2) {
    size_t n = 0;
    for (int i = 0; i < reps; i++) { longp[n++] = '.'; longp[n++] = '/'; }
    memcpy(longp + n, "seed.txt", 8);
    snprintf(what, sizeof what, "a name of %zu bytes that stays where it is", n + 8);
    stat_name(what, longp, n + 8, 0);
  }
  for (int reps = 100; reps <= 400; reps *= 2) {
    size_t n = 0;
    for (int i = 0; i < reps; i++) { memcpy(longp + n, "sub/../", 7); n += 7; }
    memcpy(longp + n, "seed.txt", 8);
    snprintf(what, sizeof what, "down and up %d times", reps);
    stat_name(what, longp, n + 8, 0);
  }
  /* links that lead to links: forty are followed, at a name's end, on the
     way to it, and of both together */
  chain("c", "seed.txt", 45);
  chain("k", "sub", 45);
  for (int i = 38; i <= 42; i++) {
    snprintf(name, sizeof name, "c%d", i);
    snprintf(what, sizeof what, "%d links at the end", i);
    stat_name(what, name, strlen(name), FILESYSTEM_PATH_FLAGS_SYMLINK_FOLLOW);
    snprintf(what, sizeof what, "%d links at the end, not followed", i);
    stat_name(what, name, strlen(name), 0);
    snprintf(name, sizeof name, "k%d/inner.txt", i);
    snprintf(what, sizeof what, "%d links on the way", i);
    stat_name(what, name, strlen(name), 0);
    desc_t d;
    ec_t err = 0;
    snprintf(name, sizeof name, "c%d", i);
    if (open_at(pre_d, FILESYSTEM_PATH_FLAGS_SYMLINK_FOLLOW, name, 0, RD, &d, &err)) {
      printf("%d links opened through: ok\n", i);
      filesystem_descriptor_drop_own(d);
    } else printf("%d links opened through: error-code %d\n", i, err);
  }
  static const int MIX[][2] = { {20, 19}, {20, 20}, {21, 19}, {1, 38}, {1, 39}, {38, 1}, {39, 1},
                                {39, 0}, {40, 0}, {40, 40} };
  for (size_t m = 0; m < sizeof MIX / sizeof MIX[0]; m++) {
    /* sub/m<b> is a link to c<b>, so k<a>/m<b> is a links on the way and
       b + 1 at the end */
    char target[24];
    snprintf(name, sizeof name, "sub/m%d", MIX[m][1]);
    if (MIX[m][1]) snprintf(target, sizeof target, "../c%d", MIX[m][1]);
    else snprintf(target, sizeof target, "inner.txt");
    wasip2_string_t t = S(target), p = S(name);
    ec_t err = 0;
    filesystem_method_descriptor_symlink_at(B(pre_d), &t, &p, &err);
    snprintf(name, sizeof name, "k%d/m%d", MIX[m][0], MIX[m][1]);
    snprintf(what, sizeof what, "%d links on the way and %d at the end", MIX[m][0], MIX[m][1] + 1);
    stat_name(what, name, strlen(name), FILESYSTEM_PATH_FLAGS_SYMLINK_FOLLOW);
  }
  /* names of the host's that are no strings, where the suite could make
     them (odd/ holds one, badlink leads to one): no entry is read past the
     name, and the link's text is not handed out */
  desc_t odd;
  ec_t oerr = 0;
  if (!open_at(pre_d, 0, "odd", O_DIR, RD, &odd, &oerr)) printf("odd: error-code %d\n", oerr);
  else {
    Ent es[8];
    int n = entries(odd, es, 8);
    if (n < 0) printf("odd: read to error-code %d\n", -1 - n);
    else printf("odd: %d entries\n", n);
    filesystem_descriptor_drop_own(odd);
  }
  wasip2_string_t bl = S("badlink"), blt;
  if (filesystem_method_descriptor_readlink_at(B(pre_d), &bl, &blt, &oerr))
    printf("badlink: read, %d bytes\n", (int)blt.len);
  else printf("badlink: error-code %d\n", oerr);
  stat_name("a file from before 1970", "old.txt", 7, 0);
  filesystem_descriptor_stat_t ost;
  wasip2_string_t on = S("old.txt");
  if (filesystem_method_descriptor_stat_at(B(pre_d), 0, &on, &ost, &oerr))
    printf("a file from before 1970: modified at a time: %d\n",
           (int)ost.data_modification_timestamp.is_some);
  /* ... and 1970's first second is one it can */
  static const uint32_t FIRST[] = { 0, 1, 999999999 };
  for (size_t i = 0; i < sizeof FIRST / sizeof FIRST[0]; i++) {
    filesystem_new_timestamp_t ft;
    ft.tag = FILESYSTEM_NEW_TIMESTAMP_TIMESTAMP;
    ft.val.timestamp.seconds = 0;
    ft.val.timestamp.nanoseconds = FIRST[i];
    wasip2_string_t sn = S("seed.txt");
    if (!filesystem_method_descriptor_set_times_at(B(pre_d), 0, &sn, &ft, &ft, &oerr))
      printf("1970's first second and %u: error-code %d\n", (unsigned)FIRST[i], oerr);
    else if (filesystem_method_descriptor_stat_at(B(pre_d), 0, &sn, &ost, &oerr)) {
      if (!ost.data_modification_timestamp.is_some) printf("1970's first second and %u: no time\n", (unsigned)FIRST[i]);
      else printf("1970's first second and %u: modified at %llu.%09u\n", (unsigned)FIRST[i],
                  (unsigned long long)ost.data_modification_timestamp.val.seconds,
                  (unsigned)ost.data_modification_timestamp.val.nanoseconds);
    }
  }

  /* a tree deeper than a thousand directories */
  desc_t cur = pre_d, next;
  ec_t err = 0;
  wasip2_string_t n1 = S("n");
  int depth = 0;
  for (; depth < 1100; depth++) {
    if (!filesystem_method_descriptor_create_directory_at(B(cur), &n1, &err)) break;
    if (!open_at(cur, 0, "n", O_DIR, RD | MUT, &next, &err)) break;
    if (depth) filesystem_descriptor_drop_own(cur);
    cur = next;
  }
  printf("a tree made %d deep (error-code %d)\n", depth, err);
  static const int DEPTHS[] = { 10, 1023, 1024, 1025, 1100, 1101 };
  for (size_t k = 0; k < sizeof DEPTHS / sizeof DEPTHS[0]; k++) {
    size_t n = 0;
    for (int i = 0; i < DEPTHS[k]; i++) { longp[n++] = 'n'; if (i + 1 < DEPTHS[k]) longp[n++] = '/'; }
    snprintf(what, sizeof what, "a name %d deep", DEPTHS[k]);
    stat_name(what, longp, n, 0);
  }
}

/* ---- what this host does and wasmtime refuses */
static void own(void) {
  fixture();
  /* a descriptor that synchronises is opened, and says that it does */
  static const int SY[] = { RD | 4, RD | WR | 8, WR | 16, RD | 28 };
  for (size_t i = 0; i < sizeof SY / sizeof SY[0]; i++) {
    desc_t d;
    ec_t err = 0;
    if (!open_at(fx, 0, "f", 0, SY[i], &d, &err)) {
      printf("open-at f%d: error-code %d\n", SY[i], err);
      continue;
    }
    filesystem_descriptor_flags_t got = 0;
    filesystem_method_descriptor_get_flags(B(d), &got, &err);
    printf("open-at f%d: flags %d\n", SY[i], got);
    filesystem_descriptor_drop_own(d);
  }
  /* a hard link to what a link leads to, inside the directory */
  static const char *const FROM[] = { "f", "lf", "llf", "lin", "dang", "lup", "loop", "ld", "sd",
                                      "lself/lf", "nope" };
  for (size_t i = 0; i < sizeof FROM / sizeof FROM[0]; i++) {
    fixture();
    wasip2_string_t a = S(FROM[i]), b = S("new");
    ec_t err = 0;
    if (filesystem_method_descriptor_link_at(B(fx), FILESYSTEM_PATH_FLAGS_SYMLINK_FOLLOW, &a,
                                             B(fx), &b, &err))
      printf("link-at, following, %s: ok\n", FROM[i]);
    else printf("link-at, following, %s: error-code %d\n", FROM[i], err);
    after();
  }
  /* a name is 4095 bytes at the most */
  static char longp[4200];
  for (size_t want = 4094; want <= 4097; want++) {
    size_t n = 0;
    while (n + 2 <= want - 8) { longp[n++] = '.'; longp[n++] = '/'; }
    while (n < want - 8) longp[n++] = '/';
    memcpy(longp + n, "seed.txt", 8);
    wasip2_string_t p = { (uint8_t *)longp, want };
    filesystem_descriptor_stat_t st;
    ec_t err = 0;
    if (filesystem_method_descriptor_stat_at(B(pre_d), 0, &p, &st, &err))
      printf("a name of %zu bytes: type %d\n", want, st.type);
    else printf("a name of %zu bytes: error-code %d\n", want, err);
  }
}

int main(int argc, char **argv) {
  filesystem_preopens_list_tuple2_own_descriptor_string_t l;
  filesystem_preopens_get_directories(&l);
  for (size_t i = 0; i < l.len; i++)
    if (l.ptr[i].f1.len == 2 && !memcmp(l.ptr[i].f1.ptr, "/d", 2)) pre_d = l.ptr[i].f0;
  /* one section, where the first argument names one: the suite's own
     arguments name none */
  static const char *const SECTIONS[] = { "stat", "open", "mkdir", "unlink", "rmdir", "readlink",
                                          "times", "two", "symlink", "rw", "sizes", "appends",
                                          "dirs", "polls", "atfile", "limits" };
  const char *only = "";
  for (size_t i = 0; argc > 1 && i < sizeof SECTIONS / sizeof SECTIONS[0]; i++)
    if (!strcmp(argv[1], SECTIONS[i])) only = SECTIONS[i];
  if (argc > 1 && !strcmp(argv[1], "own")) {
    own();
    return 0;
  }
#define WANT(s) (!*only || !strcmp(only, s))
  if (WANT("stat")) sweep_stat();
  if (WANT("open")) sweep_open();
  if (WANT("mkdir")) sweep_one("create-directory-at", filesystem_method_descriptor_create_directory_at);
  if (WANT("unlink")) sweep_one("unlink-file-at", filesystem_method_descriptor_unlink_file_at);
  if (WANT("rmdir")) sweep_one("remove-directory-at", filesystem_method_descriptor_remove_directory_at);
  if (WANT("readlink")) sweep_readlink();
  if (WANT("times")) sweep_times();
  if (WANT("two")) sweep_two();
  if (WANT("symlink")) sweep_symlink();
  if (WANT("rw")) rw();
  if (WANT("sizes")) sizes();
  if (WANT("appends")) appends();
  if (WANT("dirs")) dirs();
  if (WANT("polls")) polls();
  if (WANT("atfile")) at_file();
  if (WANT("limits")) limits();
  fixture();
  wipe(fx);
  filesystem_descriptor_drop_own(fx);
  wasip2_string_t p = S("fx");
  ec_t err = 0;
  filesystem_method_descriptor_remove_directory_at(B(pre_d), &p, &err);
  printf("done\n");
  return 0;
}
