/* WASI preview 1, a pointer that is outside the memory or not aligned as
   what it points to is: the call traps where it has to dereference the
   pointer, as preview 1's witx says and wasmtime does, and does not answer
   errno.fault.  One case a run: `ptrs list` names the cases, `ptrs CASE`
   makes the call and prints its errno where it returns.  The cases come in
   four kinds -- outside the memory; no bytes, outside the memory, which
   nothing is dereferenced for; not aligned; and a call that fails before it
   comes to the pointer, which does not look at it -- and each must end on
   both hosts the same way, by the same line or by a trap, with the same
   directory left behind.

   What the two hosts are not held to, each being what it is: wasmtime reads
   a name before it looks at path_open's descriptor, and the vectors before
   fd_read's and fd_write's, and an empty name's pointer though it has no
   bytes, where this host looks at the descriptor first and at no pointer of
   nothing; so a bad pointer beside a descriptor that is none, or an empty
   name outside the memory, is not asked about.

   /d is the directory the suite seeds: seed.txt, and inside, a link to it. */
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <wasi/api.h>

#define P1(name) __attribute__((__import_module__("wasi_snapshot_preview1"), __import_name__(name)))
P1("args_sizes_get") extern int32_t r_args_sizes_get(int32_t, int32_t);
P1("args_get") extern int32_t r_args_get(int32_t, int32_t);
P1("environ_sizes_get") extern int32_t r_environ_sizes_get(int32_t, int32_t);
P1("environ_get") extern int32_t r_environ_get(int32_t, int32_t);
P1("clock_res_get") extern int32_t r_clock_res_get(int32_t, int32_t);
P1("clock_time_get") extern int32_t r_clock_time_get(int32_t, int64_t, int32_t);
P1("fd_fdstat_get") extern int32_t r_fd_fdstat_get(int32_t, int32_t);
P1("fd_filestat_get") extern int32_t r_fd_filestat_get(int32_t, int32_t);
P1("fd_prestat_get") extern int32_t r_fd_prestat_get(int32_t, int32_t);
P1("fd_prestat_dir_name") extern int32_t r_fd_prestat_dir_name(int32_t, int32_t, int32_t);
P1("fd_read") extern int32_t r_fd_read(int32_t, int32_t, int32_t, int32_t);
P1("fd_pread") extern int32_t r_fd_pread(int32_t, int32_t, int32_t, int64_t, int32_t);
P1("fd_write") extern int32_t r_fd_write(int32_t, int32_t, int32_t, int32_t);
P1("fd_pwrite") extern int32_t r_fd_pwrite(int32_t, int32_t, int32_t, int64_t, int32_t);
P1("fd_readdir") extern int32_t r_fd_readdir(int32_t, int32_t, int32_t, int64_t, int32_t);
P1("fd_seek") extern int32_t r_fd_seek(int32_t, int64_t, int32_t, int32_t);
P1("fd_tell") extern int32_t r_fd_tell(int32_t, int32_t);
P1("path_open") extern int32_t r_path_open(int32_t, int32_t, int32_t, int32_t, int32_t, int64_t, int64_t, int32_t, int32_t);
P1("path_filestat_get") extern int32_t r_path_filestat_get(int32_t, int32_t, int32_t, int32_t, int32_t);
P1("path_filestat_set_times") extern int32_t r_path_filestat_set_times(int32_t, int32_t, int32_t, int32_t, int64_t, int64_t, int32_t);
P1("path_create_directory") extern int32_t r_path_create_directory(int32_t, int32_t, int32_t);
P1("path_unlink_file") extern int32_t r_path_unlink_file(int32_t, int32_t, int32_t);
P1("path_remove_directory") extern int32_t r_path_remove_directory(int32_t, int32_t, int32_t);
P1("path_readlink") extern int32_t r_path_readlink(int32_t, int32_t, int32_t, int32_t, int32_t, int32_t);
P1("path_symlink") extern int32_t r_path_symlink(int32_t, int32_t, int32_t, int32_t, int32_t);
P1("path_rename") extern int32_t r_path_rename(int32_t, int32_t, int32_t, int32_t, int32_t, int32_t);
P1("path_link") extern int32_t r_path_link(int32_t, int32_t, int32_t, int32_t, int32_t, int32_t, int32_t);
P1("poll_oneoff") extern int32_t r_poll_oneoff(int32_t, int32_t, int32_t, int32_t);
P1("random_get") extern int32_t r_random_get(int32_t, int32_t);

#define ALL ((int64_t)0x3fffffff)
#define OUT ((int32_t)0xfffffff0u)   /* sixteen bytes before the end of what 32 bits address */
#define A(p) ((int32_t)(uintptr_t)(p))

static _Alignas(16) uint8_t mem[256];
#define AT(off) A(mem + (off))       /* mem is aligned to 16: AT(1) is odd, AT(4) is 4 past 8 */
static const char seed[] = "seed.txt", fresh[] = "made-by-a-case", lnk[] = "inside";
static __wasi_iovec_t iov = { mem + 64, 8 };
static __wasi_ciovec_t civ = { (const uint8_t *)"x", 1 };
static __wasi_subscription_t sub;

static int32_t file(void) {
  __wasi_fd_t fd = 0;
  if (__wasi_path_open(3, 0, seed, 0, ALL, ALL, 0, &fd)) { printf("FIXTURE\n"); exit(3); }
  return (int32_t)fd;
}

/* the end of the memory, for what lies across it */
static int32_t end(void) { return (int32_t)(__builtin_wasm_memory_size(0) * 65536u); }

typedef int32_t (*Case)(void);
#define CASE(name, expr) static int32_t c_##name(void) { return (expr); }
/* -- outside the memory */
CASE(args_sizes_count, r_args_sizes_get(OUT, AT(0)))
CASE(args_sizes_size, r_args_sizes_get(AT(0), OUT))
CASE(args_get_argv, r_args_get(OUT, AT(0)))
CASE(args_get_buf, r_args_get(AT(0), OUT))
CASE(environ_sizes_count, r_environ_sizes_get(OUT, AT(0)))
CASE(environ_sizes_size, r_environ_sizes_get(AT(0), OUT))
CASE(environ_get_env, r_environ_get(OUT, AT(0)))
CASE(environ_get_buf, r_environ_get(AT(0), OUT))
CASE(clock_res, r_clock_res_get(0, OUT))
CASE(clock_time, r_clock_time_get(0, 0, OUT))
CASE(fdstat, r_fd_fdstat_get(3, OUT))
CASE(filestat, r_fd_filestat_get(3, OUT))
CASE(filestat_stream, r_fd_filestat_get(1, OUT))
CASE(prestat, r_fd_prestat_get(3, OUT + 12))
CASE(prestat_name, r_fd_prestat_dir_name(3, OUT, 64))
CASE(read_iovs, r_fd_read(file(), OUT, 4, AT(0)))
CASE(read_iovs_across, r_fd_read(file(), end() - 8, 2, AT(0)))
CASE(read_piece, (iov.buf = (uint8_t *)(uintptr_t)OUT, iov.buf_len = 64, r_fd_read(file(), A(&iov), 1, AT(0))))
CASE(read_count, r_fd_read(file(), A(&iov), 1, OUT + 12))
CASE(pread_iovs, r_fd_pread(file(), OUT, 4, 0, AT(0)))
CASE(pread_piece, (iov.buf = (uint8_t *)(uintptr_t)OUT, iov.buf_len = 64, r_fd_pread(file(), A(&iov), 1, 0, AT(0))))
CASE(pread_count, r_fd_pread(file(), A(&iov), 1, 0, OUT + 12))
CASE(write_iovs, r_fd_write(file(), OUT, 4, AT(0)))
CASE(write_piece, (civ.buf = (const uint8_t *)(uintptr_t)OUT, civ.buf_len = 64, r_fd_write(file(), A(&civ), 1, AT(0))))
CASE(write_count, r_fd_write(file(), A(&civ), 1, OUT + 12))
CASE(pwrite_iovs, r_fd_pwrite(file(), OUT, 4, 0, AT(0)))
CASE(pwrite_piece, (civ.buf = (const uint8_t *)(uintptr_t)OUT, civ.buf_len = 64, r_fd_pwrite(file(), A(&civ), 1, 0, AT(0))))
CASE(pwrite_count, r_fd_pwrite(file(), A(&civ), 1, 0, OUT + 12))
CASE(readdir_buf, r_fd_readdir(3, OUT, 64, 0, AT(0)))
CASE(readdir_count, r_fd_readdir(3, AT(64), 64, 0, OUT + 12))
CASE(seek_pos, r_fd_seek(file(), 0, 0, OUT + 8))
CASE(tell_pos, r_fd_tell(file(), OUT + 8))
CASE(open_fd, r_path_open(3, 0, A(seed), 8, 0, ALL, ALL, 0, OUT + 12))
CASE(open_made_fd, r_path_open(3, 0, A(fresh), 14, 1, ALL, ALL, 0, OUT + 12))
CASE(open_name, r_path_open(3, 0, OUT, 8, 0, ALL, ALL, 0, AT(0)))
CASE(open_name_across, r_path_open(3, 0, end() - 4, 8, 0, ALL, ALL, 0, AT(0)))
CASE(stat_name, r_path_filestat_get(3, 0, OUT, 8, AT(0)))
CASE(stat_buf, r_path_filestat_get(3, 0, A(seed), 8, OUT))
CASE(times_name, r_path_filestat_set_times(3, 0, OUT, 8, 0, 0, 0))
CASE(mkdir_name, r_path_create_directory(3, OUT, 8))
CASE(unlink_name, r_path_unlink_file(3, OUT, 8))
CASE(rmdir_name, r_path_remove_directory(3, OUT, 8))
CASE(readlink_name, r_path_readlink(3, OUT, 8, AT(0), 64, AT(128)))
CASE(readlink_buf, r_path_readlink(3, A(lnk), 6, OUT, 64, AT(128)))
CASE(readlink_count, r_path_readlink(3, A(lnk), 6, AT(0), 64, OUT + 12))
CASE(symlink_text, r_path_symlink(OUT, 8, 3, A(fresh), 14))
CASE(symlink_name, r_path_symlink(A(seed), 8, 3, OUT, 8))
CASE(rename_old, r_path_rename(3, OUT, 8, 3, A(fresh), 14))
CASE(rename_new, r_path_rename(3, A(seed), 8, 3, OUT, 8))
CASE(link_old, r_path_link(3, 0, OUT, 8, 3, A(fresh), 14))
CASE(link_new, r_path_link(3, 0, A(seed), 8, 3, OUT, 8))
CASE(poll_in, r_poll_oneoff(OUT - 64, AT(0), 1, AT(128)))
CASE(poll_out, r_poll_oneoff(A(&sub), OUT - 32, 1, AT(128)))
CASE(poll_count, r_poll_oneoff(A(&sub), AT(0), 1, OUT + 12))
CASE(random, r_random_get(OUT, 64))
CASE(random_across, r_random_get(end() - 4, 8))
/* -- up to the memory's last byte, and one past it */
CASE(last_clock_time, r_clock_time_get(0, 0, end() - 8))
CASE(past_clock_time, r_clock_time_get(0, 0, end()))
CASE(last_random, r_random_get(end() - 8, 8))
CASE(past_random, r_random_get(end() - 8, 9))
CASE(last_prestat_name, r_fd_prestat_dir_name(3, end() - 2, 2))
CASE(past_prestat_name, r_fd_prestat_dir_name(3, end() - 1, 2))
/* a buffer that runs out of the memory, and a listing that ends before it
   does; and one whose second entry, whichever it is, does not */
CASE(last_readdir, r_fd_readdir(3, end() - 600, 4096, 0, AT(0)))
CASE(past_readdir, r_fd_readdir(3, end() - 40, 4096, 0, AT(0)))
/* -- no bytes, outside the memory: nothing to dereference */
CASE(random_none_out, r_random_get(OUT, 0))
CASE(random_none_last, r_random_get(-1, 0))
CASE(random_none_end, r_random_get(end(), 0))
CASE(read_piece_none, (iov.buf = (uint8_t *)(uintptr_t)OUT, iov.buf_len = 0, r_fd_read(file(), A(&iov), 1, AT(0))))
CASE(read_no_iovs, r_fd_read(file(), OUT, 0, AT(0)))
CASE(write_piece_none, (civ.buf = (const uint8_t *)(uintptr_t)OUT, civ.buf_len = 0, r_fd_write(file(), A(&civ), 1, AT(0))))
CASE(write_no_iovs, r_fd_write(file(), OUT, 0, AT(0)))
CASE(readdir_none, r_fd_readdir(3, OUT, 0, 0, AT(0)))
CASE(prestat_name_none, r_fd_prestat_dir_name(3, OUT, 0))
CASE(readlink_buf_none, r_path_readlink(3, A(lnk), 6, OUT, 0, AT(128)))
CASE(poll_none, r_poll_oneoff(OUT, OUT, 0, AT(128)))
/* -- not aligned */
CASE(odd_args_sizes, r_args_sizes_get(AT(1), AT(8)))
CASE(odd_args_sizes_size, r_args_sizes_get(AT(0), AT(10)))
CASE(odd_args_argv, r_args_get(AT(2), AT(64)))
CASE(odd_environ_sizes, r_environ_sizes_get(AT(2), AT(8)))
CASE(odd_clock_res, r_clock_res_get(0, AT(4)))
CASE(odd_clock_time, r_clock_time_get(0, 0, AT(4)))
CASE(odd_clock_time_1, r_clock_time_get(0, 0, AT(1)))
CASE(odd_fdstat, r_fd_fdstat_get(3, AT(4)))
CASE(odd_fdstat_1, r_fd_fdstat_get(3, AT(1)))
CASE(odd_filestat, r_fd_filestat_get(3, AT(4)))
CASE(odd_filestat_stream, r_fd_filestat_get(1, AT(4)))
CASE(odd_prestat, r_fd_prestat_get(3, AT(2)))
CASE(odd_prestat_name, r_fd_prestat_dir_name(3, AT(1), 64))
CASE(odd_read_iovs, (memcpy(mem + 2, &iov, 8), r_fd_read(file(), AT(2), 1, AT(32))))
CASE(odd_read_piece, (iov.buf = mem + 65, iov.buf_len = 7, r_fd_read(file(), A(&iov), 1, AT(0))))
CASE(odd_read_count, r_fd_read(file(), A(&iov), 1, AT(2)))
CASE(odd_write_iovs, (memcpy(mem + 2, &civ, 8), r_fd_write(file(), AT(2), 1, AT(32))))
CASE(odd_write_count, r_fd_write(file(), A(&civ), 1, AT(1)))
CASE(odd_pread_count, r_fd_pread(file(), A(&iov), 1, 0, AT(2)))
CASE(odd_pwrite_count, r_fd_pwrite(file(), A(&civ), 1, 0, AT(2)))
CASE(odd_readdir_buf, r_fd_readdir(3, AT(65), 64, 0, AT(0)))
CASE(odd_readdir_count, r_fd_readdir(3, AT(64), 64, 0, AT(2)))
CASE(odd_seek, r_fd_seek(file(), 0, 0, AT(4)))
CASE(odd_tell, r_fd_tell(file(), AT(4)))
CASE(odd_open_fd, r_path_open(3, 0, A(seed), 8, 0, ALL, ALL, 0, AT(2)))
CASE(odd_stat_buf, r_path_filestat_get(3, 0, A(seed), 8, AT(4)))
CASE(odd_readlink_count, r_path_readlink(3, A(lnk), 6, AT(0), 64, AT(130)))
CASE(odd_poll_in, (memcpy(mem + 4, &sub, sizeof sub), r_poll_oneoff(AT(4), AT(64), 1, AT(128))))
CASE(odd_poll_out, r_poll_oneoff(A(&sub), AT(68), 1, AT(128)))
CASE(odd_poll_count, r_poll_oneoff(A(&sub), AT(64), 1, AT(130)))
/* -- a descriptor that is none, or a call that fails: the pointer is not come to */
CASE(nofd_read_count, r_fd_read(999, A(&iov), 1, OUT + 12))
CASE(nofd_fdstat, r_fd_fdstat_get(999, OUT))
CASE(nofd_filestat, r_fd_filestat_get(999, OUT))
CASE(nofd_prestat, r_fd_prestat_get(999, OUT + 12))
CASE(nofd_prestat_name, r_fd_prestat_dir_name(999, OUT, 64))
CASE(nofd_seek, r_fd_seek(999, 0, 0, OUT + 8))
CASE(nofd_tell, r_fd_tell(999, OUT + 8))
CASE(nofd_readdir, r_fd_readdir(999, OUT, 64, 0, AT(0)))
CASE(nofd_open_fd, r_path_open(999, 0, A(seed), 8, 0, ALL, ALL, 0, OUT + 12))
CASE(nofd_stat_name, r_path_filestat_get(999, 0, OUT, 8, AT(0)))
CASE(nofd_stat_buf, r_path_filestat_get(999, 0, A(seed), 8, OUT))
CASE(nofd_mkdir_name, r_path_create_directory(999, OUT, 8))
CASE(nofd_unlink_name, r_path_unlink_file(999, OUT, 8))
CASE(nofd_readlink_name, r_path_readlink(999, OUT, 8, AT(0), 64, AT(128)))
CASE(nofd_readlink_buf, r_path_readlink(999, A(lnk), 6, OUT, 64, AT(128)))
CASE(nofd_symlink_name, r_path_symlink(A(seed), 8, 999, OUT, 8))
CASE(nofd_symlink_text, r_path_symlink(OUT, 8, 999, A(fresh), 14))
CASE(nofd_rename_old, r_path_rename(999, OUT, 8, 3, A(fresh), 14))
CASE(nofd_rename_new, r_path_rename(3, A(seed), 8, 999, OUT, 8))
CASE(nofd_link_old, r_path_link(999, 0, OUT, 8, 3, A(fresh), 14))
CASE(nofd_times_name, r_path_filestat_set_times(999, 0, OUT, 8, 0, 0, 0))
CASE(fails_open_fd, r_path_open(3, 0, A(fresh), 14, 0, ALL, ALL, 0, OUT + 12))
CASE(fails_stat_buf, r_path_filestat_get(3, 0, A(fresh), 14, OUT))
CASE(fails_seek, r_fd_seek(file(), -5, 0, OUT + 8))
CASE(fails_readlink_buf, r_path_readlink(3, A(seed), 8, OUT, 64, AT(128)))
CASE(fails_readlink_count, r_path_readlink(3, A(seed), 8, AT(0), 64, OUT + 12))
CASE(fails_prestat_name, r_fd_prestat_dir_name(3, OUT, 1))
CASE(fails_poll_count, (sub.u.u.clock.id = 9, r_poll_oneoff(A(&sub), AT(0), 1, OUT + 12)))
CASE(fails_tell_stream, r_fd_tell(1, OUT + 8))

static const struct { const char *name; Case fn; } CASES[] = {
#define C(name) { #name, c_##name },
  C(args_sizes_count) C(args_sizes_size) C(args_get_argv) C(args_get_buf) C(environ_sizes_count)
  C(environ_sizes_size) C(environ_get_env) C(environ_get_buf) C(clock_res) C(clock_time) C(fdstat)
  C(filestat) C(filestat_stream) C(prestat) C(prestat_name) C(read_iovs) C(read_iovs_across) C(read_piece) C(read_count)
  C(pread_iovs) C(pread_piece) C(pread_count) C(write_iovs) C(write_piece) C(write_count) C(pwrite_iovs)
  C(pwrite_piece) C(pwrite_count) C(readdir_buf) C(readdir_count) C(seek_pos) C(tell_pos) C(open_fd)
  C(open_made_fd) C(open_name) C(open_name_across) C(stat_name) C(stat_buf) C(times_name) C(mkdir_name)
  C(unlink_name) C(rmdir_name) C(readlink_name) C(readlink_buf) C(readlink_count) C(symlink_text)
  C(symlink_name) C(rename_old) C(rename_new) C(link_old) C(link_new) C(poll_in) C(poll_out)
  C(poll_count) C(random) C(random_across)
  C(last_clock_time) C(past_clock_time) C(last_random) C(past_random) C(last_prestat_name)
  C(past_prestat_name) C(last_readdir) C(past_readdir)
  C(random_none_out) C(random_none_last) C(random_none_end) C(read_piece_none) C(read_no_iovs)
  C(write_piece_none) C(write_no_iovs) C(readdir_none) C(prestat_name_none)
  C(readlink_buf_none) C(poll_none)
  C(odd_args_sizes) C(odd_args_sizes_size) C(odd_args_argv) C(odd_environ_sizes) C(odd_clock_res)
  C(odd_clock_time) C(odd_clock_time_1) C(odd_fdstat) C(odd_fdstat_1) C(odd_filestat) C(odd_filestat_stream) C(odd_prestat) C(odd_prestat_name)
  C(odd_read_iovs) C(odd_read_piece) C(odd_read_count) C(odd_write_iovs) C(odd_write_count)
  C(odd_pread_count) C(odd_pwrite_count) C(odd_readdir_buf) C(odd_readdir_count) C(odd_seek) C(odd_tell)
  C(odd_open_fd) C(odd_stat_buf) C(odd_readlink_count) C(odd_poll_in) C(odd_poll_out) C(odd_poll_count)
  C(nofd_read_count)
  C(nofd_fdstat) C(nofd_filestat) C(nofd_prestat) C(nofd_prestat_name) C(nofd_seek) C(nofd_tell)
  C(nofd_readdir) C(nofd_open_fd) C(nofd_stat_name) C(nofd_stat_buf) C(nofd_mkdir_name)
  C(nofd_unlink_name) C(nofd_readlink_name) C(nofd_readlink_buf) C(nofd_symlink_name) C(nofd_symlink_text)
  C(nofd_rename_old) C(nofd_rename_new) C(nofd_link_old) C(nofd_times_name)
  C(fails_open_fd) C(fails_stat_buf) C(fails_seek) C(fails_readlink_buf) C(fails_readlink_count)
  C(fails_prestat_name) C(fails_poll_count) C(fails_tell_stream)
};

int main(int argc, char **argv) {
  memset(&sub, 0, sizeof sub);
  sub.userdata = 7;
  sub.u.tag = __WASI_EVENTTYPE_CLOCK;
  sub.u.u.clock.id = __WASI_CLOCKID_MONOTONIC;
  sub.u.u.clock.timeout = 1000;
  const char *what = argc > 1 ? argv[1] : "list";
  if (!strcmp(what, "list")) {
    for (size_t i = 0; i < sizeof CASES / sizeof CASES[0]; i++) printf("%s\n", CASES[i].name);
    return 0;
  }
  for (size_t i = 0; i < sizeof CASES / sizeof CASES[0]; i++)
    if (!strcmp(what, CASES[i].name)) {
      int32_t e = CASES[i].fn();
      printf("%s: errno %d\n", what, e);
      return 0;
    }
  printf("no such case\n");
  return 2;
}
