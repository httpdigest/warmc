/* The wasi:* calls no library makes for a program, made by wasi-libc's own
   bindings: the clocks' resolution, a descriptor's type, whether two are
   one object, advice, times a datetime cannot be or that carry, skipping
   and splicing streams, zeroes, an error's code, and the insecure random
   numbers.  Every line is what both hosts must print: counts a call must
   give exactly come from the blocking calls, and a call that may give fewer
   is asked again until it has given them all.

   /d is the directory the suite seeds; /v1 and /v2, where the suite gives
   them, are the roots of two file systems whose inode numbers are the
   same. */
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <wasi/wasip2.h>

typedef filesystem_own_descriptor_t desc_t;

static desc_t pre_d, pre_v1, pre_v2;
static bool have_v;
/* errors described by their text too, which is this host's own: asked for
   by an argument, and not of wasmtime */
static bool describe;

static void preopens(void) {
  filesystem_preopens_list_tuple2_own_descriptor_string_t l;
  filesystem_preopens_get_directories(&l);
  int v = 0;
  for (size_t i = 0; i < l.len; i++) {
    const char *n = (const char *)l.ptr[i].f1.ptr;
    size_t len = l.ptr[i].f1.len;
    if (len == 2 && !memcmp(n, "/d", 2)) pre_d = l.ptr[i].f0;
    if (len == 3 && !memcmp(n, "/v1", 3)) { pre_v1 = l.ptr[i].f0; v++; }
    if (len == 3 && !memcmp(n, "/v2", 3)) { pre_v2 = l.ptr[i].f0; v++; }
  }
  have_v = v == 2;
}

#define RD FILESYSTEM_DESCRIPTOR_FLAGS_READ
#define WR FILESYSTEM_DESCRIPTOR_FLAGS_WRITE

static bool open_at(desc_t dir, const char *path, int oflags, int dflags, desc_t *out,
                    filesystem_error_code_t *err) {
  wasip2_string_t p;
  wasip2_string_set(&p, path);
  return filesystem_method_descriptor_open_at(filesystem_borrow_descriptor(dir),
                                              FILESYSTEM_PATH_FLAGS_SYMLINK_FOLLOW, &p, oflags,
                                              dflags, out, err);
}

static desc_t must_open(const char *path, int oflags, int dflags) {
  desc_t d = { 0 };
  filesystem_error_code_t err = 0;
  if (!open_at(pre_d, path, oflags, dflags, &d, &err))
    printf("open %s: error-code %d\n", path, err);
  return d;
}

/* a file of the program's own, holding s */
static desc_t make_file(const char *path, const char *s) {
  desc_t d = must_open(path, FILESYSTEM_OPEN_FLAGS_CREATE | FILESYSTEM_OPEN_FLAGS_TRUNCATE,
                       RD | WR);
  wasip2_list_u8_t buf = { (uint8_t *)s, strlen(s) };
  filesystem_filesize_t n = 0;
  filesystem_error_code_t err = 0;
  if (!filesystem_method_descriptor_write(filesystem_borrow_descriptor(d), &buf, 0, &n, &err))
    printf("write %s: error-code %d\n", path, err);
  return d;
}

/* a file's bytes, the ones that print as themselves and the rest as dots,
   and how many there are */
static void show_file(const char *what, desc_t d) {
  wasip2_tuple2_list_u8_bool_t r;
  filesystem_error_code_t err = 0;
  if (!filesystem_method_descriptor_read(filesystem_borrow_descriptor(d), 65536, 0, &r, &err)) {
    printf("%s: read error-code %d\n", what, err);
    return;
  }
  printf("%s: %zu bytes [", what, r.f0.len);
  for (size_t i = 0; i < r.f0.len && i < 40; i++)
    putchar(r.f0.ptr[i] >= 32 && r.f0.ptr[i] < 127 ? r.f0.ptr[i] : '.');
  printf("]\n");
}

static void show_times(const char *what, desc_t d) {
  filesystem_descriptor_stat_t st;
  filesystem_error_code_t err = 0;
  if (!filesystem_method_descriptor_stat(filesystem_borrow_descriptor(d), &st, &err)) {
    printf("  %s: stat error-code %d\n", what, err);
    return;
  }
  printf("  %s: atime %llu.%09u mtime %llu.%09u\n", what,
         (unsigned long long)st.data_access_timestamp.val.seconds,
         (unsigned)st.data_access_timestamp.val.nanoseconds,
         (unsigned long long)st.data_modification_timestamp.val.seconds,
         (unsigned)st.data_modification_timestamp.val.nanoseconds);
}

static filesystem_new_timestamp_t at(uint64_t sec, uint32_t nsec) {
  filesystem_new_timestamp_t t;
  t.tag = FILESYSTEM_NEW_TIMESTAMP_TIMESTAMP;
  t.val.timestamp.seconds = sec;
  t.val.timestamp.nanoseconds = nsec;
  return t;
}

static void set_times(const char *what, desc_t d, filesystem_new_timestamp_t a,
                      filesystem_new_timestamp_t m) {
  filesystem_error_code_t err = 0;
  if (filesystem_method_descriptor_set_times(filesystem_borrow_descriptor(d), &a, &m, &err))
    printf("set-times %s: ok\n", what);
  else
    printf("set-times %s: error-code %d\n", what, err);
}

static void set_times_at(const char *what, const char *path, filesystem_new_timestamp_t a,
                         filesystem_new_timestamp_t m) {
  wasip2_string_t p;
  wasip2_string_set(&p, path);
  filesystem_error_code_t err = 0;
  if (filesystem_method_descriptor_set_times_at(filesystem_borrow_descriptor(pre_d),
                                                FILESYSTEM_PATH_FLAGS_SYMLINK_FOLLOW, &p, &a, &m,
                                                &err))
    printf("set-times-at %s: ok\n", what);
  else
    printf("set-times-at %s: error-code %d\n", what, err);
}

static void type_of(const char *what, desc_t d) {
  filesystem_descriptor_type_t t = 0;
  filesystem_error_code_t err = 0;
  if (filesystem_method_descriptor_get_type(filesystem_borrow_descriptor(d), &t, &err))
    printf("get-type %s: %d\n", what, t);
  else
    printf("get-type %s: error-code %d\n", what, err);
}

static void same(const char *what, desc_t a, desc_t b) {
  printf("is-same-object %s: %d\n", what,
         filesystem_method_descriptor_is_same_object(filesystem_borrow_descriptor(a),
                                                     filesystem_borrow_descriptor(b)));
}

static void advise(const char *what, desc_t d, uint64_t off, uint64_t len, int advice) {
  filesystem_error_code_t err = 0;
  if (filesystem_method_descriptor_advise(filesystem_borrow_descriptor(d), off, len, advice,
                                          &err))
    printf("advise %s: ok\n", what);
  else
    printf("advise %s: error-code %d\n", what, err);
}

/* what a stream call that failed left: closed, or the error's code -- and
   that the error has something to say for itself */
static void stream_error(streams_stream_error_t *e) {
  if (e->tag == STREAMS_STREAM_ERROR_CLOSED) {
    printf("closed\n");
    return;
  }
  filesystem_error_code_t ec = 0;
  bool some = filesystem_filesystem_error_code(
      io_error_borrow_error(e->val.last_operation_failed), &ec);
  wasip2_string_t s;
  io_error_method_error_to_debug_string(io_error_borrow_error(e->val.last_operation_failed), &s);
  if (some) printf("failed, error-code %d, described: %d\n", ec, s.len > 0);
  else printf("failed, no error-code, described: %d\n", s.len > 0);
  if (describe) printf("  described as [%.*s]\n", (int)s.len, (const char *)s.ptr);
  wasip2_string_free(&s);
  io_error_error_drop_own(e->val.last_operation_failed);
}

static void u64_result(const char *what, bool ok, uint64_t n, streams_stream_error_t *e) {
  printf("%s: ", what);
  if (ok) printf("%llu\n", (unsigned long long)n);
  else stream_error(e);
}

static void void_result(const char *what, bool ok, streams_stream_error_t *e) {
  printf("%s: ", what);
  if (ok) printf("ok\n");
  else stream_error(e);
}

static streams_own_input_stream_t reader(desc_t d, uint64_t off) {
  streams_own_input_stream_t s = { 0 };
  filesystem_error_code_t err = 0;
  if (!filesystem_method_descriptor_read_via_stream(filesystem_borrow_descriptor(d), off, &s,
                                                    &err))
    printf("read-via-stream: error-code %d\n", err);
  return s;
}

static streams_own_output_stream_t writer(desc_t d, uint64_t off) {
  streams_own_output_stream_t s = { 0 };
  filesystem_error_code_t err = 0;
  if (!filesystem_method_descriptor_write_via_stream(filesystem_borrow_descriptor(d), off, &s,
                                                     &err))
    printf("write-via-stream: error-code %d\n", err);
  return s;
}

static void settle(streams_own_output_stream_t out) {
  streams_stream_error_t e;
  if (!streams_method_output_stream_blocking_flush(streams_borrow_output_stream(out), &e)) {
    printf("blocking-flush: ");
    stream_error(&e);
  }
}

static void wait_in(streams_own_input_stream_t in) {
  poll_own_pollable_t p = streams_method_input_stream_subscribe(streams_borrow_input_stream(in));
  poll_method_pollable_block(poll_borrow_pollable(p));
  poll_pollable_drop_own(p);
}

static void read_some(const char *what, streams_own_input_stream_t in, uint64_t n) {
  wasip2_list_u8_t b;
  streams_stream_error_t e;
  printf("%s: ", what);
  if (!streams_method_input_stream_blocking_read(streams_borrow_input_stream(in), n, &b, &e)) {
    stream_error(&e);
    return;
  }
  printf("[%.*s]\n", (int)b.len, (const char *)b.ptr);
  wasip2_list_u8_free(&b);
}

static void clocks(void) {
  uint64_t r = monotonic_clock_resolution();
  printf("monotonic resolution, a nanosecond to a millisecond: %d\n", r >= 1 && r <= 1000000);
  if (describe) {
    /* the resolution is of the clock that is read: no two readings of it
       are closer than the half of what is said to be its step (the half,
       as a step that is no whole number of nanoseconds is rounded) */
    uint64_t least = ~0ull, last = monotonic_clock_now();
    for (int i = 0; i < 20000; i++) {
      uint64_t t = monotonic_clock_now();
      if (t != last && t - last < least) least = t - last;
      last = t;
    }
    printf("  monotonic resolution borne out by the clock's steps: %d\n", r <= 2 * least);
  }
  wall_clock_datetime_t w;
  wall_clock_resolution(&w);
  printf("wall resolution: %llu.%09u\n", (unsigned long long)w.seconds, (unsigned)w.nanoseconds);
}

static void objects(void) {
  desc_t seed = must_open("seed.txt", 0, RD);
  desc_t again = must_open("seed.txt", 0, RD | WR);
  desc_t link = must_open("inside", 0, RD);
  desc_t inner = must_open("sub/inner.txt", 0, RD);
  desc_t sub = must_open("sub", FILESYSTEM_OPEN_FLAGS_DIRECTORY, RD);
  desc_t sub_link = must_open("subdir-link", FILESYSTEM_OPEN_FLAGS_DIRECTORY, RD);

  type_of("the preopen", pre_d);
  type_of("a file", seed);
  type_of("a file by a link", link);
  type_of("a directory", sub);

  same("a file and itself", seed, seed);
  same("a file opened twice", seed, again);
  same("a file and a link to it", seed, link);
  same("two files", seed, inner);
  same("a directory and itself", sub, sub);
  same("a directory and a link to it", sub, sub_link);
  same("a directory and the one it is in", sub, pre_d);
  same("a file and a directory", seed, sub);
  if (have_v) {
    same("a file system's root and itself", pre_v1, pre_v1);
    same("two file systems' roots", pre_v1, pre_v2);
  }

  advise("a file, normal", seed, 0, 4, FILESYSTEM_ADVICE_NORMAL);
  advise("a file, will-need", seed, 0, 4, FILESYSTEM_ADVICE_WILL_NEED);
  advise("a file, will-need, to its end", seed, 0, 0, FILESYSTEM_ADVICE_WILL_NEED);
  advise("a file, will-need, longer than an int", seed, 0, 1ull << 40,
         FILESYSTEM_ADVICE_WILL_NEED);
  advise("a file, will-need, past any offset", seed, 1ull << 63, 1, FILESYSTEM_ADVICE_WILL_NEED);
  advise("a file, no-reuse", seed, 1, 2, FILESYSTEM_ADVICE_NO_REUSE);
  /* past the file's end: advice of a kind the host takes, of one it does
     not, and of a length it cannot be told */
  advise("a file, will-need, past its end", seed, 1 << 20, 1 << 20, FILESYSTEM_ADVICE_WILL_NEED);
  advise("a file, normal, past its end", seed, 1 << 20, 1 << 20, FILESYSTEM_ADVICE_NORMAL);
  advise("a file, dont-need, past its end", seed, 1 << 20, 1 << 20, FILESYSTEM_ADVICE_DONT_NEED);
  advise("a file, will-need, past its end, longer than an int", seed, 1 << 20, (1ull << 32) + 5,
         FILESYSTEM_ADVICE_WILL_NEED);
  advise("a directory", sub, 0, 0, FILESYSTEM_ADVICE_SEQUENTIAL);
  advise("the preopen", pre_d, 0, 0, FILESYSTEM_ADVICE_WILL_NEED);

  filesystem_descriptor_drop_own(seed);
  filesystem_descriptor_drop_own(again);
  filesystem_descriptor_drop_own(link);
  filesystem_descriptor_drop_own(inner);
  filesystem_descriptor_drop_own(sub);
  filesystem_descriptor_drop_own(sub_link);
}

static void times(void) {
  desc_t f = make_file("times.txt", "t");
  filesystem_new_timestamp_t keep = { .tag = FILESYSTEM_NEW_TIMESTAMP_NO_CHANGE };

  set_times("plain", f, at(100, 5), at(200, 6));
  show_times("times.txt", f);
  /* nanoseconds past a second are seconds */
  set_times("carried", f, at(100, 2500000000u), at(200, 1000000000u));
  show_times("times.txt", f);
  set_times("carried to the top", f, at(1, 4294967295u), keep);
  show_times("times.txt", f);
  /* seconds no time holds, by themselves and by what is carried */
  set_times("past the last second", f, at(1ull << 63, 0), keep);
  set_times("carried past the last second", f, keep, at((1ull << 63) - 1, 1000000000u));
  set_times("carried past the last number", f, at(~0ull, 4000000000u), keep);
  set_times("the last second but one carried", f, keep, at((1ull << 63) - 5, 4000000000u));
  show_times("times.txt", f);

  set_times_at("plain", "times.txt", at(300, 7), at(400, 8));
  show_times("times.txt", f);
  set_times_at("carried", "times.txt", at(300, 3999999999u), at(400, 2000000001u));
  show_times("times.txt", f);
  set_times_at("past the last second", "times.txt", keep, at(1ull << 63, 0));
  set_times_at("carried past the last second", "times.txt", at((1ull << 63) - 1, 1999999999u),
               keep);
  /* a time that is none is said before a name that is none */
  set_times_at("past the last second, of nothing", "absent", at(1ull << 63, 0), keep);
  set_times_at("of nothing", "absent", at(1, 1), keep);
  show_times("times.txt", f);
  filesystem_descriptor_drop_own(f);
}

static void zeroes(void) {
  desc_t f = make_file("zeroes.bin", "");
  streams_own_output_stream_t out = writer(f, 0);
  streams_borrow_output_stream_t o = streams_borrow_output_stream(out);
  streams_stream_error_t e;
  wasip2_list_u8_t abc = { (uint8_t *)"abcdef", 6 };

  void_result("write", streams_method_output_stream_write(o, &abc, &e), &e);
  void_result("flush", streams_method_output_stream_flush(o, &e), &e);
  settle(out);
  void_result("write-zeroes 5", streams_method_output_stream_write_zeroes(o, 5, &e), &e);
  settle(out);
  void_result("write-zeroes 0", streams_method_output_stream_write_zeroes(o, 0, &e), &e);
  settle(out);
  void_result("blocking-write-zeroes-and-flush 3",
              streams_method_output_stream_blocking_write_zeroes_and_flush(o, 3, &e), &e);
  wasip2_list_u8_t xyz = { (uint8_t *)"xyz", 3 };
  void_result("blocking-write-and-flush",
              streams_method_output_stream_blocking_write_and_flush(o, &xyz, &e), &e);
  show_file("zeroes.bin", f);
  void_result("blocking-write-zeroes-and-flush 4096",
              streams_method_output_stream_blocking_write_zeroes_and_flush(o, 4096, &e), &e);
  void_result("blocking-write-zeroes-and-flush 0",
              streams_method_output_stream_blocking_write_zeroes_and_flush(o, 0, &e), &e);
  /* the most a write may be: 4096 bytes where it waits, and what check-write
     permits where it does not */
  static uint8_t page[4096];
  memset(page, 'p', sizeof page);
  wasip2_list_u8_t most = { page, sizeof page };
  void_result("blocking-write-and-flush of 4096",
              streams_method_output_stream_blocking_write_and_flush(o, &most, &e), &e);
  uint64_t permit = 0;
  if (streams_method_output_stream_check_write(o, &permit, &e)) {
    void_result("write-zeroes of all check-write permits",
                streams_method_output_stream_write_zeroes(o, permit, &e), &e);
    settle(out);
    wasip2_list_u8_t all = { calloc(1, permit), permit };
    void_result("write of all check-write permits",
                streams_method_output_stream_write(o, &all, &e), &e);
    settle(out);
    free(all.ptr);
  }
  filesystem_descriptor_stat_t st;
  filesystem_error_code_t err = 0;
  if (filesystem_method_descriptor_stat(filesystem_borrow_descriptor(f), &st, &err))
    printf("zeroes.bin: %llu bytes more than two permits\n",
           (unsigned long long)(st.size - 2 * permit));
  streams_output_stream_drop_own(out);

  /* zeroes over what is there, from where the stream starts */
  streams_own_output_stream_t mid = writer(f, 2);
  void_result("write-zeroes over bytes",
              streams_method_output_stream_write_zeroes(streams_borrow_output_stream(mid), 2, &e),
              &e);
  settle(mid);
  streams_output_stream_drop_own(mid);
  show_file("zeroes.bin", f);
  filesystem_descriptor_drop_own(f);
}

static void skips(void) {
  desc_t f = make_file("digits.txt", "0123456789");
  streams_own_input_stream_t in = reader(f, 0);
  streams_borrow_input_stream_t i = streams_borrow_input_stream(in);
  streams_stream_error_t e;
  uint64_t n = 0;

  u64_result("blocking-skip 3", streams_method_input_stream_blocking_skip(i, 3, &n, &e), n, &e);
  read_some("then", in, 2);
  /* skip may skip none yet: what it has skipped by when it has skipped two */
  uint64_t total = 0;
  bool ok = true;
  for (int tries = 0; ok && total < 2 && tries < 1000; tries++) {
    ok = streams_method_input_stream_skip(i, 2 - total, &n, &e);
    if (ok) {
      total += n;
      if (!n) wait_in(in);
    }
  }
  u64_result("skip, until 2", ok, total, &e);
  read_some("then", in, 1);
  u64_result("blocking-skip 0", streams_method_input_stream_blocking_skip(i, 0, &n, &e), n, &e);
  u64_result("blocking-skip 1000", streams_method_input_stream_blocking_skip(i, 1000, &n, &e), n,
             &e);
  u64_result("blocking-skip at the end", streams_method_input_stream_blocking_skip(i, 1, &n, &e),
             n, &e);
  u64_result("skip at the end", streams_method_input_stream_skip(i, 1, &n, &e), n, &e);
  streams_input_stream_drop_own(in);
  filesystem_descriptor_drop_own(f);
}

static void splices(void) {
  desc_t from = make_file("from.txt", "0123456789");
  desc_t to = make_file("to.txt", "");
  streams_own_input_stream_t in = reader(from, 0);
  streams_own_output_stream_t out = writer(to, 0);
  streams_borrow_input_stream_t i = streams_borrow_input_stream(in);
  streams_borrow_output_stream_t o = streams_borrow_output_stream(out);
  streams_stream_error_t e;
  uint64_t n = 0;

  u64_result("blocking-splice 4", streams_method_output_stream_blocking_splice(o, i, 4, &n, &e), n,
             &e);
  show_file("to.txt", to);
  /* splice may move none yet: what it has moved by when it has moved three */
  uint64_t total = 0;
  bool ok = true;
  for (int tries = 0; ok && total < 3 && tries < 1000; tries++) {
    ok = streams_method_output_stream_splice(o, i, 3 - total, &n, &e);
    if (ok) {
      total += n;
      settle(out);
      if (!n) wait_in(in);
    }
  }
  u64_result("splice, until 3", ok, total, &e);
  show_file("to.txt", to);
  u64_result("blocking-splice 0", streams_method_output_stream_blocking_splice(o, i, 0, &n, &e), n,
             &e);
  u64_result("blocking-splice 100", streams_method_output_stream_blocking_splice(o, i, 100, &n, &e),
             n, &e);
  show_file("to.txt", to);
  u64_result("blocking-splice at the end",
             streams_method_output_stream_blocking_splice(o, i, 1, &n, &e), n, &e);
  u64_result("blocking-splice 0 at the end",
             streams_method_output_stream_blocking_splice(o, i, 0, &n, &e), n, &e);
  show_file("to.txt", to);
  streams_input_stream_drop_own(in);
  streams_output_stream_drop_own(out);

  /* a stream spliced into the file it reads, behind itself */
  streams_own_input_stream_t head = reader(to, 0);
  streams_own_output_stream_t tail = writer(to, 10);
  u64_result("blocking-splice a file onto its end",
             streams_method_output_stream_blocking_splice(streams_borrow_output_stream(tail),
                                                          streams_borrow_input_stream(head), 5, &n,
                                                          &e),
             n, &e);
  streams_input_stream_drop_own(head);
  streams_output_stream_drop_own(tail);
  show_file("to.txt", to);
  filesystem_descriptor_drop_own(from);
  filesystem_descriptor_drop_own(to);

  /* no more than the destination's check-write permits: the standard
     output's is less than one read of a file gives */
  static char line[100000];
  memset(line, 'z', sizeof line - 1);
  desc_t wide = make_file("wide.txt", line);
  streams_own_input_stream_t win = reader(wide, 0);
  streams_own_output_stream_t std = stdout_get_stdout();
  fflush(stdout);
  bool moved = streams_method_output_stream_blocking_splice(streams_borrow_output_stream(std),
                                                            streams_borrow_input_stream(win),
                                                            sizeof line, &n, &e);
  printf("\n");
  u64_result("blocking-splice to the standard output", moved, n, &e);
  read_some("then", win, 4);
  streams_input_stream_drop_own(win);
  streams_output_stream_drop_own(std);
  filesystem_descriptor_drop_own(wide);
}

static void errors(void) {
  /* a read from where no file reaches fails, and the error says how */
  desc_t f = make_file("far.txt", "x");
  streams_own_input_stream_t in = reader(f, 1ull << 63);
  streams_stream_error_t e;
  uint64_t n = 0;
  read_some("a read from past any offset", in, 1);
  streams_input_stream_drop_own(in);
  in = reader(f, 1ull << 63);
  u64_result("a skip from there",
             streams_method_input_stream_blocking_skip(streams_borrow_input_stream(in), 1, &n, &e),
             n, &e);
  streams_input_stream_drop_own(in);

  streams_own_output_stream_t out = writer(f, 1ull << 63);
  wasip2_list_u8_t x = { (uint8_t *)"x", 1 };
  void_result("a write there",
              streams_method_output_stream_blocking_write_and_flush(
                  streams_borrow_output_stream(out), &x, &e),
              &e);
  streams_output_stream_drop_own(out);
  out = writer(f, 1ull << 63);
  void_result("zeroes there",
              streams_method_output_stream_blocking_write_zeroes_and_flush(
                  streams_borrow_output_stream(out), 1, &e),
              &e);
  streams_output_stream_drop_own(out);

  /* a splice whose source fails, and one whose destination does */
  desc_t g = make_file("near.txt", "abc");
  in = reader(f, 1ull << 63);
  out = writer(g, 3);
  u64_result("a splice from there",
             streams_method_output_stream_blocking_splice(streams_borrow_output_stream(out),
                                                          streams_borrow_input_stream(in), 1, &n,
                                                          &e),
             n, &e);
  streams_input_stream_drop_own(in);
  streams_output_stream_drop_own(out);
  in = reader(g, 0);
  out = writer(f, 1ull << 63);
  u64_result("a splice to there",
             streams_method_output_stream_blocking_splice(streams_borrow_output_stream(out),
                                                          streams_borrow_input_stream(in), 1, &n,
                                                          &e),
             n, &e);
  streams_input_stream_drop_own(in);
  streams_output_stream_drop_own(out);
  show_file("near.txt", g);
  filesystem_descriptor_drop_own(f);
  filesystem_descriptor_drop_own(g);

  /* a stream the descriptor was not opened for */
  filesystem_error_code_t err = 0;
  desc_t ro = must_open("seed.txt", 0, RD);
  streams_own_output_stream_t wo = { 0 };
  if (filesystem_method_descriptor_write_via_stream(filesystem_borrow_descriptor(ro), 0, &wo,
                                                    &err)) {
    void_result("a write to a file opened to read",
                streams_method_output_stream_blocking_write_and_flush(
                    streams_borrow_output_stream(wo), &x, &e),
                &e);
    streams_output_stream_drop_own(wo);
  } else {
    printf("write-via-stream of a file opened to read: error-code %d\n", err);
  }
  if (filesystem_method_descriptor_append_via_stream(filesystem_borrow_descriptor(ro), &wo,
                                                     &err)) {
    void_result("an append to a file opened to read",
                streams_method_output_stream_blocking_write_and_flush(
                    streams_borrow_output_stream(wo), &x, &e),
                &e);
    streams_output_stream_drop_own(wo);
  } else {
    printf("append-via-stream of a file opened to read: error-code %d\n", err);
  }
  filesystem_descriptor_drop_own(ro);
  desc_t only_w = must_open("far.txt", 0, WR);
  streams_own_input_stream_t ri = { 0 };
  if (filesystem_method_descriptor_read_via_stream(filesystem_borrow_descriptor(only_w), 0, &ri,
                                                   &err)) {
    read_some("a read of a file opened to write", ri, 1);
    streams_input_stream_drop_own(ri);
  } else {
    printf("read-via-stream of a file opened to write: error-code %d\n", err);
  }
  filesystem_descriptor_drop_own(only_w);
  show_file("seed.txt", must_open("seed.txt", 0, RD));
}

static bool all_zero(const uint8_t *p, size_t n) {
  for (size_t i = 0; i < n; i++)
    if (p[i]) return false;
  return true;
}

/* a list as long as was asked for, and filled to its end */
static void random_list(const char *what, wasip2_list_u8_t *l) {
  size_t tail = l->len < 32 ? l->len : 32;
  printf("%s: %zu bytes, the last of them random: %d\n", what, l->len,
         tail < 32 || !all_zero(l->ptr + l->len - tail, tail));
  wasip2_list_u8_free(l);
}

static void randoms(void) {
  wasip2_list_u8_t l;
  random_get_random_bytes(0, &l);
  random_list("get-random-bytes 0", &l);
  random_get_random_bytes(3u << 20, &l);
  random_list("get-random-bytes of 3 MiB", &l);
  /* the most one call gives */
  random_get_random_bytes(64u << 20, &l);
  random_list("get-random-bytes of 64 MiB", &l);
  random_insecure_get_insecure_random_bytes(0, &l);
  random_list("get-insecure-random-bytes 0", &l);
  random_insecure_get_insecure_random_bytes(40, &l);
  random_list("get-insecure-random-bytes 40", &l);
  random_insecure_get_insecure_random_bytes(3u << 20, &l);
  random_list("get-insecure-random-bytes of 3 MiB", &l);
  uint64_t a = random_insecure_get_insecure_random_u64();
  uint64_t b = random_insecure_get_insecure_random_u64();
  printf("get-insecure-random-u64, twice, differs: %d\n", a != b);
  wasip2_tuple2_u64_u64_t s1, s2;
  random_insecure_seed_insecure_seed(&s1);
  random_insecure_seed_insecure_seed(&s2);
  printf("insecure-seed, twice, is one seed: %d, and not nought: %d\n",
         s1.f0 == s2.f0 && s1.f1 == s2.f1, (s1.f0 | s1.f1) != 0);
}

/* The numbers handles have.  A handle is the number of an entry in the
   program's table, which holds what the program was given and nothing
   besides: the first is 1, and the entry of the one dropped last is the
   next one's.  The preopens are given anew each time they are asked for,
   and dropping what was given leaves them to be asked for again. */
static void handles(void) {
  filesystem_preopens_list_tuple2_own_descriptor_string_t a, b;
  poll_own_pollable_t p = monotonic_clock_subscribe_duration(0);
  printf("a pollable, the first handle of all: %d\n", p.__handle);
  filesystem_preopens_get_directories(&a);
  filesystem_preopens_get_directories(&b);
  printf("the preopens:");
  for (size_t i = 0; i < a.len; i++) printf(" %d", a.ptr[i].f0.__handle);
  printf(", and asked for again:");
  for (size_t i = 0; i < b.len; i++) printf(" %d", b.ptr[i].f0.__handle);
  printf("\n");
  for (size_t i = 0; i < a.len; i++) filesystem_descriptor_drop_own(a.ptr[i].f0);
  poll_pollable_drop_own(p);
  poll_own_pollable_t q = monotonic_clock_subscribe_duration(0);
  poll_own_pollable_t r = monotonic_clock_subscribe_duration(0);
  printf("after the first of them and the pollable were dropped: %d and %d\n", q.__handle,
         r.__handle);
  poll_pollable_drop_own(q);
  poll_pollable_drop_own(r);
  for (size_t i = 0; i < b.len; i++) filesystem_descriptor_drop_own(b.ptr[i].f0);
}

int main(int argc, char **argv) {
  describe = argc > 1 && !strcmp(argv[1], "describe");
  handles();
  preopens();
  clocks();
  objects();
  times();
  zeroes();
  skips();
  splices();
  errors();
  randoms();
  return 0;
}
