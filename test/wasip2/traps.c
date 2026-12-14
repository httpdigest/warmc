/* The calls the WASI 0.2 interfaces and the canonical ABI say trap, one a
   run: which one is the program's argument.  A write longer than its
   bound, more random bytes than a call gives, an enumeration's or a
   variant's case that is none, a list or a string that is not in the
   memory, a string that is not UTF-8, a result's pointer that is outside
   the memory or not aligned, a handle that names nothing or a thing of
   another kind.  The program says what it is about to do, does it, and
   says that it came back -- which it must not.

   The bounds themselves, which must not trap, are test/wasip2/direct.c's.

   One argument is no trap: `stack` makes the three calls that take more
   arguments than a host's registers hold, by their lowered signatures and
   after a call that left other bits where their last arguments go, and
   says what came of each. */
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <wasi/wasip2.h>

/* What the bindings never send -- a variant's case that is none, for which
   they send its first; a pointer of their own choosing; a string they did
   not check -- is sent here as the bindings send it, by the calls' lowered
   signatures.  WASI_AT is the version this C library imports the
   interfaces at, as "@0.2.x", which the suite reads off a program built
   with it. */
#define IMPORT(interface, name) \
  __attribute__((__import_module__(interface WASI_AT), __import_name__(name)))
#define FS_TYPES "wasi:filesystem/types"
IMPORT(FS_TYPES, "[method]descriptor.set-times")
extern void raw_set_times(int32_t self, int32_t atime_case, int64_t atime_seconds,
                          int32_t atime_nanoseconds, int32_t mtime_case, int64_t mtime_seconds,
                          int32_t mtime_nanoseconds, int32_t ret);
IMPORT(FS_TYPES, "[method]descriptor.set-times-at")
extern void raw_set_times_at(int32_t self, int32_t path_flags, int32_t path, int32_t path_len,
                             int32_t atime_case, int64_t atime_seconds, int32_t atime_nanoseconds,
                             int32_t mtime_case, int64_t mtime_seconds, int32_t mtime_nanoseconds,
                             int32_t ret);
IMPORT(FS_TYPES, "[method]descriptor.stat") extern void raw_stat(int32_t self, int32_t ret);
IMPORT(FS_TYPES, "[method]descriptor.stat-at")
extern void raw_stat_at(int32_t self, int32_t path_flags, int32_t path, int32_t path_len,
                        int32_t ret);
IMPORT(FS_TYPES, "[method]descriptor.open-at")
extern void raw_open_at(int32_t self, int32_t path_flags, int32_t path, int32_t path_len,
                        int32_t open_flags, int32_t flags, int32_t ret);
IMPORT(FS_TYPES, "[method]descriptor.rename-at")
extern void raw_rename_at(int32_t self, int32_t old, int32_t old_len, int32_t other, int32_t new,
                          int32_t new_len, int32_t ret);
IMPORT(FS_TYPES, "[method]descriptor.symlink-at")
extern void raw_symlink_at(int32_t self, int32_t old, int32_t old_len, int32_t new,
                           int32_t new_len, int32_t ret);
IMPORT(FS_TYPES, "[method]descriptor.metadata-hash-at")
extern void raw_metadata_hash_at(int32_t self, int32_t path_flags, int32_t path,
                                 int32_t path_len, int32_t ret);
IMPORT(FS_TYPES, "[method]descriptor.create-directory-at")
extern void raw_create_directory_at(int32_t self, int32_t path, int32_t path_len, int32_t ret);
IMPORT(FS_TYPES, "[method]descriptor.readlink-at")
extern void raw_readlink_at(int32_t self, int32_t path, int32_t path_len, int32_t ret);
IMPORT(FS_TYPES, "[method]descriptor.link-at")
extern void raw_link_at(int32_t self, int32_t flags, int32_t old, int32_t old_len, int32_t other,
                        int32_t new, int32_t new_len, int32_t ret);
IMPORT(FS_TYPES, "[method]descriptor.write")
extern void raw_write(int32_t self, int32_t list, int32_t list_len, int64_t offset, int32_t ret);
IMPORT(FS_TYPES, "[resource-drop]descriptor") extern void raw_drop_descriptor(int32_t self);
IMPORT("wasi:io/streams", "[method]input-stream.blocking-read")
extern void raw_blocking_read(int32_t self, int64_t len, int32_t ret);
IMPORT("wasi:io/poll", "poll") extern void raw_poll(int32_t list, int32_t list_len, int32_t ret);
IMPORT("wasi:cli/exit", "exit") extern void raw_exit(int32_t status);
IMPORT("wasi:cli/environment", "get-arguments") extern void raw_get_arguments(int32_t ret);
IMPORT("wasi:clocks/wall-clock", "now") extern void raw_wall_now(int32_t ret);

/* a call whose arguments past the seventh are all ones: what it leaves
   where the next call's are put */
volatile uint64_t sink;
__attribute__((noinline)) void fill(int a, int b, int c, int d, int e, int f, int g, long long h,
                                    long long i, long long j, long long k) {
  sink = (uint64_t)a + b + c + d + e + f + g + h + i + j + k;
}

static void times_of(filesystem_borrow_descriptor_t d, const char *what) {
  filesystem_descriptor_stat_t st;
  filesystem_error_code_t err = 0;
  if (!filesystem_method_descriptor_stat(d, &st, &err)) {
    printf("%s: stat error-code %d\n", what, err);
    return;
  }
  printf("%s: accessed %llu.%09u, modified %llu.%09u\n", what,
         (unsigned long long)st.data_access_timestamp.val.seconds,
         (unsigned)st.data_access_timestamp.val.nanoseconds,
         (unsigned long long)st.data_modification_timestamp.val.seconds,
         (unsigned)st.data_modification_timestamp.val.nanoseconds);
}

static filesystem_own_descriptor_t preopen(void) {
  filesystem_preopens_list_tuple2_own_descriptor_string_t l;
  filesystem_preopens_get_directories(&l);
  if (!l.len) {
    printf("no preopen\n");
    exit(0);
  }
  return l.ptr[0].f0;
}

static filesystem_own_descriptor_t scratch(void) {
  wasip2_string_t p;
  wasip2_string_set(&p, "traps.bin");
  filesystem_own_descriptor_t d = { 0 };
  filesystem_error_code_t err = 0;
  if (!filesystem_method_descriptor_open_at(
          filesystem_borrow_descriptor(preopen()), 0, &p,
          FILESYSTEM_OPEN_FLAGS_CREATE | FILESYSTEM_OPEN_FLAGS_TRUNCATE,
          FILESYSTEM_DESCRIPTOR_FLAGS_READ | FILESYSTEM_DESCRIPTOR_FLAGS_WRITE, &d, &err)) {
    printf("no scratch file: error-code %d\n", err);
    exit(0);
  }
  return d;
}

static streams_own_output_stream_t scratch_stream(void) {
  streams_own_output_stream_t s = { 0 };
  filesystem_error_code_t err = 0;
  if (!filesystem_method_descriptor_write_via_stream(filesystem_borrow_descriptor(scratch()), 0,
                                                     &s, &err)) {
    printf("no stream: error-code %d\n", err);
    exit(0);
  }
  return s;
}

static uint64_t permit_of(streams_borrow_output_stream_t o) {
  uint64_t n = 0;
  streams_stream_error_t e;
  if (!streams_method_output_stream_check_write(o, &n, &e)) {
    printf("no permit\n");
    exit(0);
  }
  return n;
}

int main(int argc, char **argv) {
  const char *what = argc > 1 ? argv[1] : "";
  streams_stream_error_t e;
  filesystem_error_code_t err = 0;
  wasip2_list_u8_t l;
  printf("before %s\n", what);
  fflush(stdout);

  if (!strcmp(what, "blocking-write-and-flush")) {
    static uint8_t buf[4097];
    wasip2_list_u8_t b = { buf, sizeof buf };
    streams_method_output_stream_blocking_write_and_flush(
        streams_borrow_output_stream(scratch_stream()), &b, &e);
  } else if (!strcmp(what, "blocking-write-zeroes-and-flush")) {
    streams_method_output_stream_blocking_write_zeroes_and_flush(
        streams_borrow_output_stream(scratch_stream()), 4097, &e);
  } else if (!strcmp(what, "write")) {
    streams_borrow_output_stream_t o = streams_borrow_output_stream(scratch_stream());
    uint64_t n = permit_of(o) + 1;
    wasip2_list_u8_t b = { calloc(1, n), n };
    streams_method_output_stream_write(o, &b, &e);
  } else if (!strcmp(what, "write-stdout")) {
    streams_borrow_output_stream_t o = streams_borrow_output_stream(stdout_get_stdout());
    uint64_t n = permit_of(o) + 1;
    wasip2_list_u8_t b = { calloc(1, n), n };
    streams_method_output_stream_write(o, &b, &e);
  } else if (!strcmp(what, "write-zeroes")) {
    streams_borrow_output_stream_t o = streams_borrow_output_stream(scratch_stream());
    streams_method_output_stream_write_zeroes(o, permit_of(o) + 1, &e);
  } else if (!strcmp(what, "write-zeroes-stdout")) {
    streams_borrow_output_stream_t o = streams_borrow_output_stream(stdout_get_stdout());
    streams_method_output_stream_write_zeroes(o, permit_of(o) + 1, &e);
  } else if (!strcmp(what, "list")) {
    /* sixty-four bytes of which the memory holds none */
    wasip2_list_u8_t b = { (uint8_t *)(uintptr_t)0xffffff00u, 64 };
    streams_method_output_stream_write(streams_borrow_output_stream(scratch_stream()), &b, &e);
  } else if (!strcmp(what, "get-random-bytes")) {
    random_get_random_bytes((64ull << 20) + 1, &l);
  } else if (!strcmp(what, "get-insecure-random-bytes")) {
    random_insecure_get_insecure_random_bytes((64ull << 20) + 1, &l);
  } else if (!strcmp(what, "advice")) {
    filesystem_method_descriptor_advise(filesystem_borrow_descriptor(scratch()), 0, 0, 6, &err);
  } else if (!strcmp(what, "new-timestamp")) {
    static uint8_t ret[2];
    raw_set_times(scratch().__handle, 0, 0, 0, 3, 1, 1, (int32_t)(uintptr_t)ret);
  } else if (!strcmp(what, "new-timestamp-first")) {
    static uint8_t ret[2];
    raw_set_times(scratch().__handle, 3, 1, 1, 0, 0, 0, (int32_t)(uintptr_t)ret);
  } else if (!strcmp(what, "new-timestamp-at")) {
    static uint8_t ret[2];
    static const char name[] = "traps.bin";
    filesystem_own_descriptor_t dir = preopen();
    scratch();
    raw_set_times_at(dir.__handle, 0, (int32_t)(uintptr_t)name, sizeof name - 1, 0, 0, 0, 3, 1, 1,
                     (int32_t)(uintptr_t)ret);

  /* ---- no trap: the arguments that go on the stack */
  } else if (!strcmp(what, "stack")) {
    static uint8_t ret[16];
    static const char seed[] = "seed.txt", hard[] = "hard.txt", bin[] = "traps.bin";
    filesystem_own_descriptor_t dir = preopen(), file = scratch();
    memset(ret, 0xaa, sizeof ret);
    fill(1, 2, 3, 4, 5, 6, 7, -1, -1, -1, -1);
    raw_link_at(dir.__handle, 0, (int32_t)(uintptr_t)seed, 8, dir.__handle,
                (int32_t)(uintptr_t)hard, 8, (int32_t)(uintptr_t)ret);
    printf("link-at: result %d\n", ret[0]);
    memset(ret, 0xaa, sizeof ret);
    fill(1, 2, 3, 4, 5, 6, 7, -1, -1, -1, -1);
    raw_set_times(file.__handle, 2, 100, 5, 2, 200, 6, (int32_t)(uintptr_t)ret);
    printf("set-times: result %d\n", ret[0]);
    times_of(filesystem_borrow_descriptor(file), "set-times");
    memset(ret, 0xaa, sizeof ret);
    fill(1, 2, 3, 4, 5, 6, 7, -1, -1, -1, -1);
    raw_set_times_at(dir.__handle, 0, (int32_t)(uintptr_t)bin, 9, 2, 300, 7, 2, 400, 8,
                     (int32_t)(uintptr_t)ret);
    printf("set-times-at: result %d\n", ret[0]);
    times_of(filesystem_borrow_descriptor(file), "set-times-at");

  /* ---- a result's pointer: outside the memory, with its last eight bytes
     outside it, and not aligned as the result is (a descriptor-stat's is
     to eight; a datetime's too) */
  } else if (!strcmp(what, "result-outside")) {
    raw_stat(preopen().__handle, (int32_t)0xfffffff0u);
  } else if (!strcmp(what, "result-outside-list")) {
    raw_get_arguments((int32_t)0xfffffffcu);
  } else if (!strcmp(what, "result-across-the-end")) {
    int32_t dir = preopen().__handle;
    size_t end = (__builtin_wasm_memory_grow(0, 1) + 1) * 65536;
    raw_stat(dir, (int32_t)(end - 96));
  } else if (!strcmp(what, "result-across-the-end-error")) {
    /* and where the call fails, and has two bytes to write */
    static const char name[] = "nope";
    int32_t dir = preopen().__handle;
    size_t end = (__builtin_wasm_memory_grow(0, 1) + 1) * 65536;
    raw_stat_at(dir, 0, (int32_t)(uintptr_t)name, 4, (int32_t)(end - 96));
  } else if (!strcmp(what, "result-unaligned")) {
    static uint64_t ret[14];
    raw_stat(preopen().__handle, (int32_t)(uintptr_t)ret + 4);
  } else if (!strcmp(what, "result-unaligned-error")) {
    static uint64_t ret[14];
    static const char name[] = "nope";
    raw_stat_at(preopen().__handle, 0, (int32_t)(uintptr_t)name, 4, (int32_t)(uintptr_t)ret + 4);
  } else if (!strcmp(what, "result-unaligned-datetime")) {
    static uint64_t ret[3];
    raw_wall_now((int32_t)(uintptr_t)ret + 4);

  /* ---- a string: outside the memory, and what is no UTF-8 -- a byte that
     starts nothing, a character cut short, half of a surrogate pair, a
     character in more bytes than it takes */
  } else if (!strcmp(what, "string-outside")) {
    static uint64_t ret[13];
    raw_stat_at(preopen().__handle, 0, (int32_t)0xffffff00u, 64, (int32_t)(uintptr_t)ret);
  } else if (!strncmp(what, "string-", 7)) {
    static uint64_t ret[13];
    const char *s = !strcmp(what, "string-not-utf8") ? "se\xff" "d"
                  : !strcmp(what, "string-no-continuation") ? "caf\xc3("
                  : !strcmp(what, "string-surrogate") ? "\xed\xa0\x80"
                  : !strcmp(what, "string-overlong") ? "\xc0\xaf"
                  : !strcmp(what, "string-past-the-last") ? "\xf4\x90\x80\x80"
                  : !strcmp(what, "string-continuation") ? "\x80"
                  : 0;
    size_t n = s ? strlen(s) : 0;
    /* cut short, with the byte that would have continued it next in the
       memory */
    if (!strcmp(what, "string-cut-short")) s = "seed\xc3\xa9", n = 5;
    if (!s) { printf("no such case\n"); return 0; }
    raw_stat_at(preopen().__handle, 0, (int32_t)(uintptr_t)s, (int32_t)n,
                (int32_t)(uintptr_t)ret);

  /* ---- and a string is lifted before the call answers anything: of a
     descriptor that is no directory, of flags that go with no others, of
     the other string */
  } else if (!strncmp(what, "name-at-a-file-", 15)) {
    /* every call that takes a name, of a descriptor that is a file: what
       would be not-directory were the name a string */
    static uint64_t ret[13];
    const char *call = what + 15;
    int32_t file = scratch().__handle, bad = (int32_t)(uintptr_t)"se\xff" "d",
            good = (int32_t)(uintptr_t)"seed", r = (int32_t)(uintptr_t)ret;
    if (!strcmp(call, "stat-at")) raw_stat_at(file, 0, bad, 4, r);
    else if (!strcmp(call, "open-at")) raw_open_at(file, 0, bad, 4, 0, FILESYSTEM_DESCRIPTOR_FLAGS_READ, r);
    else if (!strcmp(call, "metadata-hash-at")) raw_metadata_hash_at(file, 0, bad, 4, r);
    else if (!strcmp(call, "create-directory-at")) raw_create_directory_at(file, bad, 4, r);
    else if (!strcmp(call, "readlink-at")) raw_readlink_at(file, bad, 4, r);
    else if (!strcmp(call, "symlink-at-text")) raw_symlink_at(file, bad, 4, good, 4, r);
    else if (!strcmp(call, "symlink-at")) raw_symlink_at(file, good, 4, bad, 4, r);
    else if (!strcmp(call, "rename-at-old")) raw_rename_at(file, bad, 4, file, good, 4, r);
    else if (!strcmp(call, "rename-at-new")) raw_rename_at(file, good, 4, file, bad, 4, r);
    else if (!strcmp(call, "set-times-at")) raw_set_times_at(file, 0, bad, 4, 0, 0, 0, 0, 0, 0, r);
    else { printf("no such case\n"); return 0; }
  } else if (!strcmp(what, "name-with-flags-that-are-none")) {
    static uint32_t ret[2];
    raw_open_at(preopen().__handle, 0, (int32_t)(uintptr_t)"se\xff" "d", 4,
                FILESYSTEM_OPEN_FLAGS_DIRECTORY | FILESYSTEM_OPEN_FLAGS_CREATE,
                FILESYSTEM_DESCRIPTOR_FLAGS_READ, (int32_t)(uintptr_t)ret);
  } else if (!strcmp(what, "name-after-a-name-that-is-none")) {
    /* the first names nothing, which is an error-code; the second is no
       string, which is a trap */
    static uint8_t ret[2];
    int32_t dir = preopen().__handle;
    raw_rename_at(dir, (int32_t)(uintptr_t)"nope", 4, dir, (int32_t)(uintptr_t)"\xc0\xaf", 2,
                  (int32_t)(uintptr_t)ret);
  } else if (!strcmp(what, "name-after-a-text-from-the-root")) {
    static uint8_t ret[2];
    raw_symlink_at(preopen().__handle, (int32_t)(uintptr_t)"/etc", 4,
                   (int32_t)(uintptr_t)"\xc0\xaf", 2, (int32_t)(uintptr_t)ret);
  } else if (!strcmp(what, "new-timestamp-at-first")) {
    static uint8_t ret[2];
    static const char name[] = "traps.bin";
    filesystem_own_descriptor_t dir = preopen();
    scratch();
    raw_set_times_at(dir.__handle, 0, (int32_t)(uintptr_t)name, sizeof name - 1, 3, 1, 1, 0, 0, 0,
                     (int32_t)(uintptr_t)ret);
  } else if (!strcmp(what, "new-timestamp-after-one-too-late")) {
    /* the first is past what a time holds, which is an error-code */
    static uint8_t ret[2];
    raw_set_times(scratch().__handle, 2, INT64_MAX, 2000000000, 3, 1, 1, (int32_t)(uintptr_t)ret);
  } else if (!strcmp(what, "new-timestamp-at-a-file")) {
    static uint8_t ret[2];
    raw_set_times_at(scratch().__handle, 0, (int32_t)(uintptr_t)"x", 1, 0, 0, 0, 3, 1, 1,
                     (int32_t)(uintptr_t)ret);

  /* ---- a list of bytes to a descriptor, and of handles to poll */
  } else if (!strcmp(what, "write-list")) {
    static uint64_t ret[2];
    raw_write(scratch().__handle, (int32_t)0xffffff00u, 64, 0, (int32_t)(uintptr_t)ret);
  } else if (!strcmp(what, "poll-list")) {
    static uint32_t ret[2];
    raw_poll((int32_t)0xffffff00u, 8, (int32_t)(uintptr_t)ret);
  } else if (!strcmp(what, "poll-list-unaligned")) {
    static uint32_t ret[2];
    static uint32_t handles[3];
    poll_own_pollable_t p = monotonic_clock_subscribe_duration(0);
    memcpy((char *)handles + 2, &p.__handle, 4);
    raw_poll((int32_t)(uintptr_t)handles + 2, 1, (int32_t)(uintptr_t)ret);
  } else if (!strcmp(what, "poll-nothing")) {
    static uint32_t ret[2];
    raw_poll((int32_t)(uintptr_t)ret, 0, (int32_t)(uintptr_t)ret);

  /* ---- a result that is neither of its two */
  } else if (!strcmp(what, "exit-status")) {
    raw_exit(2);

  /* ---- handles */
  } else if (!strcmp(what, "handle-none")) {
    static uint64_t ret[13];
    raw_stat(12345, (int32_t)(uintptr_t)ret);
  } else if (!strcmp(what, "handle-dropped")) {
    static uint64_t ret[13];
    int32_t h = scratch().__handle;
    raw_drop_descriptor(h);
    raw_stat(h, (int32_t)(uintptr_t)ret);
  } else if (!strcmp(what, "handle-dropped-twice")) {
    int32_t h = scratch().__handle;
    raw_drop_descriptor(h);
    raw_drop_descriptor(h);
  } else if (!strcmp(what, "handle-of-another-kind")) {
    static uint32_t ret[3];
    raw_blocking_read(scratch().__handle, 4, (int32_t)(uintptr_t)ret);
  } else if (!strcmp(what, "stream-with-a-pollable")) {
    streams_own_input_stream_t in = stdin_get_stdin();
    poll_own_pollable_t p = streams_method_input_stream_subscribe(streams_borrow_input_stream(in));
    (void)p;
    streams_input_stream_drop_own(in);
  } else {
    printf("no such case\n");
    return 0;
  }

  printf("after %s\n", what);
  return 0;
}
