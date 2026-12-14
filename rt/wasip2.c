#include "wasifs.h"

extern void *malloc(usz);
extern void free(void *);
extern void (*signal(int, void (*)(int)))(int);
extern int isatty(int);

/* The host's kinds of resource, apart from any a component defines */
#define RT_ERROR         (WARMC_RES_HOST + 0)
#define RT_POLLABLE      (WARMC_RES_HOST + 1)
#define RT_INPUT_STREAM  (WARMC_RES_HOST + 2)
#define RT_OUTPUT_STREAM (WARMC_RES_HOST + 3)
#define RT_DESCRIPTOR    (WARMC_RES_HOST + 4)
#define RT_DIRSTREAM     (WARMC_RES_HOST + 5)
#define RT_TERM_INPUT    (WARMC_RES_HOST + 6)
#define RT_TERM_OUTPUT   (WARMC_RES_HOST + 7)
#define RT_NETWORK       (WARMC_RES_HOST + 8)
#define RT_TCP           (WARMC_RES_HOST + 9)
#define RT_UDP           (WARMC_RES_HOST + 10)
#define RT_UDP_IN        (WARMC_RES_HOST + 11)
#define RT_UDP_OUT       (WARMC_RES_HOST + 12)
#define RT_RESOLVE       (WARMC_RES_HOST + 13)

#define EC_ACCESS        0
#define EC_BADF          3
#define EC_EXIST         7
#define EC_ILSEQ         9
#define EC_INVALID      12
#define EC_IO           13
#define EC_ISDIR        14
#define EC_LOOP         15
#define EC_NAMETOOLONG  18
#define EC_NOENT        20
#define EC_NOMEM        22
#define EC_NOSPC        23
#define EC_NOTDIR       24
#define EC_NOTEMPTY     25
#define EC_UNSUPPORTED  27
#define EC_OVERFLOW     30
#define EC_PERM         31
#define EC_PIPE         32
#define EC_ROFS         33
#define EC_SPIPE        34
#define EC_XDEV         36

/* A stream is either one of the three standard descriptors, where reading and
   writing are the syscalls of those names and there is no position to keep,
   or a view onto a file taken with read/write/append-via-stream, where there
   is: preview2 has no seek, so the offset a stream was opened at and the
   bytes it has moved since are the whole of where it is.  Rust's std reaches
   files this way and never calls descriptor.read or descriptor.write, which
   is how tinygo reaches them. */
typedef struct TcpSock TcpSock;
typedef struct UdpSock UdpSock;

typedef struct {
  int fd;
  u8 input;
  u8 no_close;
  u8 seekable;
  u8 append;
  u64 pos;
  u32 children;   /* pollables subscribed to it and not yet dropped */
  TcpSock *sock;  /* the connection it is one direction of, or none: a
                     socket's stream is the socket's (rt/wasip2sock.inc) */
} Stream;

/* How much one call moves at the most.  The interfaces leave that to the
   host: a read is given no more than it asked for and may be given less, and
   a write may be of no more than check-write permits.  What a guest makes of
   a short count is its own business, and a program can show it: wasi-libc's
   write() is one check-write and one write of what that permits, and
   tinygo's os.File.Write is one write() and no loop around it, so
   os.WriteFile writes one permit's worth of a longer file and says nothing.
   These are wasmtime's numbers -- for a file its -S max-io-size, 2 MiB
   unless it is told otherwise, and 64 KiB for the three standard streams --
   so a program does on this host what it does on the one the suites hold it
   to. */
#define IO_FILE_MAX  ((u64)2 << 20)
#define IO_STDIO_MAX ((u64)64 << 10)

static u64 io_max(const Stream *s) {
  return s->seekable ? IO_FILE_MAX : IO_STDIO_MAX;
}

static int g_argc;
static char **g_argv;
static int g_env_inherit;
static char **g_env;
static u32 g_nenv, g_env_cap;

static void err(const char *s) {
  const char *p = s;
  while (*p) p++;
  warmc_rt_write(2, s, (usz)(p - s));
}

static void err_u64(unsigned long long v) {
  char b[24];
  int i = 24;
  if (!v) { warmc_rt_write(2, "0", 1); return; }
  while (v) { b[--i] = (char)('0' + (v % 10)); v /= 10; }
  warmc_rt_write(2, b + i, (usz)(24 - i));
}

static int str_eq(const char *a, const char *b) {
  while (*a && *a == *b) { a++; b++; }
  return *a == *b;
}

static usz cstrlen(const char *s) {
  const char *p = s;
  while (*p) p++;
  return (usz)(p - s);
}

static int ok(WarmInstance *vm, u64 off, u64 len) {
  return vm && off + len >= off && off + len <= vm->mem_size;
}

/* What is written is written into the memory or the call traps: a result
   that went nowhere would be a call that came back with nothing said. */
static int put8(WarmInstance *vm, u64 a, u8 v) {
  if (!ok(vm, a, 1)) warmc_trap(TRAP_MEM_OOB);
  vm->mem_base[a] = (char)v;
  return 1;
}

static int put32(WarmInstance *vm, u64 a, u32 v) {
  if (!ok(vm, a, 4)) warmc_trap(TRAP_MEM_OOB);
  __builtin_memcpy(vm->mem_base + a, &v, 4);
  return 1;
}

static int put64(WarmInstance *vm, u64 a, u64 v) {
  if (!ok(vm, a, 8)) warmc_trap(TRAP_MEM_OOB);
  __builtin_memcpy(vm->mem_base + a, &v, 8);
  return 1;
}

/* What the interfaces say traps: a call that breaks their contract. */
__attribute__((noreturn)) static void contract(const char *why) {
  err("warmc-wasi: ");
  err(why);
  err("\n");
  warmc_trap(TRAP_UNREACHABLE);
  __builtin_unreachable();
}

/* Where a call's result goes: the pointer the canonical ABI passes for a
   result that is more than one value, which holds the whole of it within
   the memory, aligned as the result's type is, or the call traps.  The
   size and the alignment are the type's as the canonical ABI lays it out;
   test/wasip2_layout.py holds each call here to its interface's. */
static u64 result_at(WarmInstance *vm, u64 ret, u32 size, u32 align) {
  if (!ok(vm, ret, size)) warmc_trap(TRAP_MEM_OOB);
  if (ret & (align - 1)) contract("a result's pointer that is not aligned");
  return ret;
}

/* A string is UTF-8, to the guest and from it (wasifs_utf8_ok). */
static int utf8_ok(const u8 *s, u64 n) { return wasifs_utf8_ok(s, (usz)n); }

static WarmInstance *g_alloc_vm;
static FuncRef g_alloc_fn;

/* Room in the guest's memory, by the guest's own cabi_realloc: asked for
   whatever is lowered into the memory, a list of nothing among it -- whose
   pointer is the allocator's to choose, as any other -- and held to what
   the canonical ABI holds it to: aligned, and inside the memory. */
static u64 guest_alloc(WarmInstance *vm, u32 align, u32 size) {
  if (vm != g_alloc_vm) {
    const ExportDesc *e = warmc_find_export(vm, "cabi_realloc");
    if (!e) {
      err("warmc-wasip2: the component exports no cabi_realloc, so a list "
          "cannot be returned to it\n");
      warmc_trap(TRAP_UNREACHABLE);
    }
    g_alloc_fn = warmc_export_func(vm, e);
    g_alloc_vm = vm;
  }
  u64 iargs[8] = { 0, 0, align, size };
  u64 fargs[WARMC_FARGS_WORDS] = { 0 };
  u64 ret[WARMC_RETBUF_WORDS] = { 0 };
  u32 trap = warmc_invoke_catching(g_alloc_fn.code,
                                   (WarmInstance *)g_alloc_fn.instance,
                                   iargs, fargs, ret);
  if (trap) warmc_trap(trap);
  u64 p = ret[0] & 0xffffffffu;
  if (p & (align - 1)) contract("an allocation that cabi_realloc did not align");
  if (!ok(vm, p, size)) warmc_trap(TRAP_MEM_OOB);
  return p;
}

static u64 put_bytes(WarmInstance *vm, const void *src, u64 n) {
  u64 p = guest_alloc(vm, 1, (u32)n);
  /* A loop, not __builtin_memcpy: a length known only at run time lowers
     to a call to memcpy, and a Linux link of this host has no libc. */
  const u8 *s = src;
  for (u64 i = 0; i < n; i++) vm->mem_base[p + i] = (char)s[i];
  return p;
}

static void put_string(WarmInstance *vm, u64 at, const char *s, u64 n) {
  put32(vm, at, (u32)put_bytes(vm, s, n));
  put32(vm, at + 4, (u32)n);
}

static Stream *stream_of(u32 rt, u64 h) {
  Stream *s = (Stream *)(uptr)warmc_res_lift_borrow(rt, (u32)h);
  warmc_res_release(rt, (u32)h);
  return s;
}

static Stream *stream_make(int fd, u8 input, u8 no_close, u8 seekable,
                           u8 append, u64 pos) {
  Stream *s = malloc(sizeof *s);
  if (!s) warmc_trap(TRAP_HEAP_OOM);
  s->fd = fd;
  s->input = input;
  s->no_close = no_close;
  s->seekable = seekable;
  s->append = append;
  s->pos = pos;
  s->children = 0;
  s->sock = 0;
  return s;
}

static u64 stdio_handle(int fd, u8 input) {
  return warmc_res_lower_own(input ? RT_INPUT_STREAM : RT_OUTPUT_STREAM,
                             (u64)(uptr)stream_make(fd, input, 1, 0, 0, 0));
}

static u32 ec_of_host(int e);

/* warmc passes the arguments past the eighth in 16-byte slots, so a
   parameter there is declared as something that fills one (as path_open's
   are in rt/wasi.c): a u64 would be read from the half of a slot the caller
   did not write.  An i32 there is the slot's low four bytes and no more --
   the caller writes those alone, and the rest are what an earlier call
   left. */
typedef unsigned __int128 wide_arg;

static u64 arg32(wide_arg a) { return (u64)a & 0xffffffffu; }

extern int poll(void *fds, unsigned nfds, int timeout);
extern int nanosleep(const void *req, void *rem);

/* What a pollable is of: a clock's deadline, a descriptor that can be read
   or written, or one of the things a socket waits for. */
#define POLL_TIMER   0
#define POLL_READ    1
#define POLL_WRITE   2
#define POLL_TCP     3   /* a tcp-socket: its connect, or a connection to accept */
#define POLL_TCP_IN  4   /* a connection's input stream */
#define POLL_TCP_OUT 5   /* ... and its output stream */
#define POLL_NOW     6   /* ready whenever it is asked */
#define POLL_UDP_IN  7   /* datagrams to receive */
#define POLL_UDP_OUT 8   /* room to send one */

typedef struct {
  u8 kind;
  int fd;
  u64 deadline;
  u32 *owner;       /* its parent's count of children, or none */
  void *of;         /* the socket or the datagram stream it is of */
} Pollable;

typedef struct { int fd; short ev; short rev; } HPollFd;

/* A pollable is a child of what it was subscribed to, which is not dropped
   before it: the parent counts its children. */
static u64 pollable_new(u8 kind, int fd, u64 deadline, u32 *owner, void *of) {
  Pollable *p = malloc(sizeof *p);
  if (!p) warmc_trap(TRAP_HEAP_OOM);
  p->kind = kind;
  p->fd = fd;
  p->deadline = deadline;
  p->owner = owner;
  p->of = of;
  if (owner) (*owner)++;
  return warmc_res_lower_own(RT_POLLABLE, (u64)(uptr)p);
}

#include "wasip2sock.inc"
/* A result<T, stream-error> has its payload at `at`: 4 where T is nothing
   or a list, 8 where it is a u64.  An error resource is the error-code of
   the operation that failed: wasi:filesystem's where the stream is a
   descriptor's, which filesystem-error-code hands back, and wasi:sockets'
   (with ERR_NET) where it is a connection's; error.to-debug-string names
   either. */
static void stream_ok(WarmInstance *vm, u64 ret) { put8(vm, ret, 0); }

static void stream_closed(WarmInstance *vm, u64 ret, u32 at) {
  put8(vm, ret, 1);
  put8(vm, ret + at, 1);
}

static void stream_failed(WarmInstance *vm, u64 ret, u32 at, u32 ec) {
  put8(vm, ret, 1);
  put8(vm, ret + at, 0);
  put32(vm, ret + at + 4, warmc_res_lower_own(RT_ERROR, ec));
}

/* what a call on a stream came to, where that is not ok (SK_*) */
static void stream_end(WarmInstance *vm, u64 ret, u32 at, int k, u32 ec) {
  if (k == SK_CLOSED) stream_closed(vm, ret, at);
  else stream_failed(vm, ret, at, ec);
}

static u64 p2_exit(WarmInstance *vm, u64 status) {
  if ((u32)status > 1) contract("an exit status that is neither ok nor error");
  warmc_rt_exit((int)(status & 1));
  return 0;
}

/* exit-with-code carries the whole u8 status; rustc's std calls it for any
   std::process::exit code other than 0 and 1. */
static u64 p2_exit_with_code(WarmInstance *vm, u64 code) {
  warmc_rt_exit((int)(code & 0xff));
  return 0;
}

static u64 p2_get_stdin(WarmInstance *vm) { return stdio_handle(0, 1); }
static u64 p2_get_stdout(WarmInstance *vm) { return stdio_handle(1, 0); }
static u64 p2_get_stderr(WarmInstance *vm) { return stdio_handle(2, 0); }

static u64 p2_stream_drop(WarmInstance *vm, u64 h, u32 rt) {
  u32 owned = 0;
  /* a pollable of it polls its descriptor: a stream outlives its children,
     as a resource does in the component model */
  Stream *live = (Stream *)(uptr)warmc_res_lift_borrow(rt, (u32)h);
  warmc_res_release(rt, (u32)h);
  if (live && live->children) {
    err("warmc-wasi: a stream dropped while a pollable of it is alive\n");
    warmc_trap(TRAP_UNREACHABLE);
  }
  Stream *s = (Stream *)(uptr)warmc_res_drop(rt, (u32)h, &owned);
  if (s && s->sock) {
    /* the connection is the socket's, which lives on */
    if (!s->input) tcp_out_dropped(s->sock);
    s->sock->children--;
  } else if (s && !s->no_close) {
    close(s->fd);
  }
  free(s);
  return 0;
}

static u64 p2_drop_input(WarmInstance *vm, u64 h) {
  return p2_stream_drop(vm, h, RT_INPUT_STREAM);
}

static u64 p2_drop_output(WarmInstance *vm, u64 h) {
  return p2_stream_drop(vm, h, RT_OUTPUT_STREAM);
}

static u64 p2_drop_error(WarmInstance *vm, u64 h) {
  u32 owned = 0;
  warmc_res_drop(RT_ERROR, (u32)h, &owned);
  return 0;
}

static u32 error_code_of(u64 h) {
  u32 ec = (u32)warmc_res_lift_borrow(RT_ERROR, (u32)h);
  warmc_res_release(RT_ERROR, (u32)h);
  return ec;
}

/* wasi:filesystem/types.filesystem-error-code: some, where the error is a
   descriptor's, and none where it is a connection's. */
static u64 p2_filesystem_error_code(WarmInstance *vm, u64 h, u64 ret) {
  ret = result_at(vm, ret, 2, 1);
  u32 ec = error_code_of(h);
  if (ec & ERR_NET) { put8(vm, ret, 0); return 0; }
  put8(vm, ret, 1);
  put8(vm, ret + 1, (u8)ec);
  return 0;
}

/* error.to-debug-string: the error-code by the name wasi:filesystem gives
   it, which is for a person to read and for no program to take apart. */
static const char *const EC_NAMES[37] = {
  "access", "would-block", "already", "bad-descriptor", "busy", "deadlock",
  "quota", "exist", "file-too-large", "illegal-byte-sequence", "in-progress",
  "interrupted", "invalid", "io", "is-directory", "loop", "too-many-links",
  "message-size", "name-too-long", "no-device", "no-entry", "no-lock",
  "insufficient-memory", "insufficient-space", "not-directory", "not-empty",
  "not-recoverable", "unsupported", "no-tty", "no-such-device", "overflow",
  "not-permitted", "pipe", "read-only", "invalid-seek", "text-file-busy",
  "cross-device",
};

static const char *const NE_NAMES[21] = {
  "unknown", "access-denied", "not-supported", "invalid-argument", "out-of-memory",
  "timeout", "concurrency-conflict", "not-in-progress", "would-block", "invalid-state",
  "new-socket-limit", "address-not-bindable", "address-in-use", "remote-unreachable",
  "connection-refused", "connection-reset", "connection-aborted", "datagram-too-large",
  "name-unresolvable", "temporary-resolver-failure", "permanent-resolver-failure",
};

static u64 p2_error_debug_string(WarmInstance *vm, u64 h, u64 ret) {
  ret = result_at(vm, ret, 8, 4);
  u32 ec = error_code_of(h);
  const char *name = ec & ERR_NET ? NE_NAMES[ec & 0xff] : EC_NAMES[ec];
  put_string(vm, ret, name, cstrlen(name));
  return 0;
}

/* Bytes to the end of a file, wherever that is when they are written: the
   file may have grown, or been cut, since the stream was made, by another
   stream, a descriptor or another program.  The host appends for as long
   as the write takes -- the descriptor is a dup of the guest's, whose
   writes at an offset an appending descriptor would send to the end as
   well on Linux -- and where the bytes go is the kernel's to say, in one
   step with writing them.  The count, or the error negated. */
static long append_bytes(int fd, const char *p, usz n) {
  int fl = fcntl(fd, 3 /* F_GETFL */, 0);
  if (fl < 0) return -(long)h_errno;
  if (fcntl(fd, 4 /* F_SETFL */, fl | H_APPEND) < 0) return -(long)h_errno;
  long r = warmc_rt_write(fd, p, n);
  fcntl(fd, 4, fl);
  return r;
}

/* All of n bytes to an output stream, at its position where it has one.
   0, or -1 with *ec the error-code of the write that failed: a pipe's,
   where the other end is gone, is the stream closed and not an operation
   that failed. */
static int stream_put(Stream *s, const void *src, u64 n, u32 *ec) {
  const char *p = src;
  u64 done = 0;
  int bad = 0;
  while (done < n) {
    long r;
    int e;
    if (s->append) {
      r = append_bytes(s->fd, p + done, (usz)(n - done));
      e = (int)-r;
    } else if (s->seekable) {
      r = pwrite(s->fd, p + done, (usz)(n - done), (long long)(s->pos + done));
      e = h_errno;
    } else {
      r = warmc_rt_write(s->fd, p + done, (usz)(n - done));
      e = (int)-r;
    }
    if (r < 0) { *ec = ec_of_host(e); bad = -1; break; }
    if (!r) break;
    done += (u64)r;
  }
  s->pos += done;
  return bad;
}

static void stream_put_failed(WarmInstance *vm, u64 ret, u32 at, u32 ec) {
  if (ec == EC_PIPE) stream_closed(vm, ret, at);
  else stream_failed(vm, ret, at, ec);
}

/* a list of bytes, lifted: one that is not in the memory is no list, and
   the canonical ABI traps */
static const char *bytes_at(WarmInstance *vm, u64 ptr, u64 len) {
  if (!ok(vm, ptr, len)) warmc_trap(TRAP_MEM_OOB);
  return (const char *)vm->mem_base + ptr;
}

static u64 stream_write(WarmInstance *vm, Stream *s, u64 ptr, u64 len,
                        u64 ret) {
  const char *p = bytes_at(vm, ptr, len);
  u32 ec = 0;
  if (stream_put(s, p, len, &ec) < 0)
    stream_put_failed(vm, ret, 4, ec);
  else
    stream_ok(vm, ret);
  return 0;
}

/* The same of a connection's stream, where a write is of what the last
   check-write permitted and no more, and a blocking one waits for the
   permit and for the bytes to be with the host. */
static u64 sock_write(WarmInstance *vm, TcpSock *t, const void *p, u64 len, int all,
                      u64 ret) {
  u32 ec = 0;
  int k = all ? tcp_out_all(t, p, len, &ec) : tcp_out(t, p, len, &ec);
  if (k) stream_end(vm, ret, 4, k, ec);
  else stream_ok(vm, ret);
  return 0;
}

/* blocking-write-and-flush is a write of at most 4096 bytes, and a longer
   one traps, as the interface has it and as wasmtime does. */
#define BLOCKING_WRITE_MAX 4096

static u64 p2_write_and_flush(WarmInstance *vm, u64 self, u64 ptr, u64 len,
                              u64 ret) {
  ret = result_at(vm, ret, 12, 4);
  Stream *s = stream_of(RT_OUTPUT_STREAM, self);
  ptr &= 0xffffffffu;
  len &= 0xffffffffu;
  if (len > BLOCKING_WRITE_MAX)
    contract("blocking-write-and-flush of more than 4096 bytes");
  if (s->sock) return sock_write(vm, s->sock, bytes_at(vm, ptr, len), len, 1, ret);
  return stream_write(vm, s, ptr, len, ret);
}

/* The non-blocking half of the same path.  A guest that writes through
   check-write/write/flush rather than blocking-write-and-flush -- which is
   what Rust's std and wasi-libc do -- never touches the call above.  The
   permit is a bound the guest must not exceed, not a promise about what one
   write will take: this host's writes go straight to a descriptor and are
   whole whatever their length, so the bound is io_max's and not one of its
   own, and a write of more than it traps. */
static u64 p2_stream_write(WarmInstance *vm, u64 self, u64 ptr, u64 len,
                           u64 ret) {
  ret = result_at(vm, ret, 12, 4);
  Stream *s = stream_of(RT_OUTPUT_STREAM, self);
  ptr &= 0xffffffffu;
  len &= 0xffffffffu;
  if (s->sock) return sock_write(vm, s->sock, bytes_at(vm, ptr, len), len, 0, ret);
  if (len > io_max(s)) contract("a write of more than check-write permits");
  return stream_write(vm, s, ptr, len, ret);
}

/* Zeroes are written as bytes are, under the bounds of the write of the
   same kind. */
static const char g_zeroes[4096];

static u64 stream_write_zeroes(WarmInstance *vm, Stream *s, u64 len, u64 ret) {
  u32 ec = 0;
  while (len) {
    u64 n = len < sizeof g_zeroes ? len : sizeof g_zeroes;
    if (stream_put(s, g_zeroes, n, &ec) < 0) {
      stream_put_failed(vm, ret, 4, ec);
      return 0;
    }
    len -= n;
  }
  stream_ok(vm, ret);
  return 0;
}

/* ... which a connection's stream is asked for there and then, as
   wasmtime's is: what an earlier check-write said does not count. */
static u64 p2_write_zeroes(WarmInstance *vm, u64 self, u64 len, u64 ret) {
  ret = result_at(vm, ret, 12, 4);
  Stream *s = stream_of(RT_OUTPUT_STREAM, self);
  if (s->sock) {
    u64 permit = 0;
    u32 ec = 0;
    int k = tcp_check(s->sock, &permit, &ec);
    if (k) { stream_end(vm, ret, 4, k, ec); return 0; }
    /* a write of as many bytes would trap as well: this is before the
       zeroes are made, which may be more than there is memory for */
    if (len > permit) contract("more zeroes than check-write permits");
    char *z = malloc(len ? (usz)len : 1);
    if (!z) warmc_trap(TRAP_HEAP_OOM);
    for (u64 i = 0; i < len; i++) z[i] = 0;
    sock_write(vm, s->sock, z, len, 0, ret);
    free(z);
    return 0;
  }
  if (len > io_max(s)) contract("more zeroes than check-write permits");
  return stream_write_zeroes(vm, s, len, ret);
}

static u64 p2_blocking_write_zeroes(WarmInstance *vm, u64 self, u64 len,
                                    u64 ret) {
  ret = result_at(vm, ret, 12, 4);
  Stream *s = stream_of(RT_OUTPUT_STREAM, self);
  if (len > BLOCKING_WRITE_MAX)
    contract("blocking-write-zeroes-and-flush of more than 4096 bytes");
  if (s->sock) return sock_write(vm, s->sock, g_zeroes, len, 1, ret);
  return stream_write_zeroes(vm, s, len, ret);
}

static u64 p2_check_write(WarmInstance *vm, u64 self, u64 ret) {
  ret = result_at(vm, ret, 16, 8);
  Stream *s = stream_of(RT_OUTPUT_STREAM, self);
  u64 permit = io_max(s);
  u32 ec = 0;
  int k = s->sock ? tcp_check(s->sock, &permit, &ec) : SK_OK;
  if (k) { stream_end(vm, ret, 8, k, ec); return 0; }
  put8(vm, ret, 0);
  put64(vm, ret + 8, permit);
  return 0;
}

static u64 p2_get_terminal(WarmInstance *vm, u64 ret, int fd, u32 rt) {
  if (!isatty(fd)) { put8(vm, ret, 0); return 0; }
  put8(vm, ret, 1);
  put32(vm, ret + 4, warmc_res_lower_own(rt, (u64)(unsigned)fd));
  return 0;
}

static u64 p2_terminal_stdin(WarmInstance *vm, u64 ret) {
  ret = result_at(vm, ret, 8, 4);
  return p2_get_terminal(vm, ret, 0, RT_TERM_INPUT);
}
static u64 p2_terminal_stdout(WarmInstance *vm, u64 ret) {
  ret = result_at(vm, ret, 8, 4);
  return p2_get_terminal(vm, ret, 1, RT_TERM_OUTPUT);
}
static u64 p2_terminal_stderr(WarmInstance *vm, u64 ret) {
  ret = result_at(vm, ret, 8, 4);
  return p2_get_terminal(vm, ret, 2, RT_TERM_OUTPUT);
}

static u64 p2_drop_term_in(WarmInstance *vm, u64 h) {
  u32 owned = 0;
  warmc_res_drop(RT_TERM_INPUT, (u32)h, &owned);
  return 0;
}

static u64 p2_drop_term_out(WarmInstance *vm, u64 h) {
  u32 owned = 0;
  warmc_res_drop(RT_TERM_OUTPUT, (u32)h, &owned);
  return 0;
}

/* What was written is with the host when the write comes back, but for a
   connection's, where flush still has nothing to hurry -- the bytes go as
   the kernel takes them -- and blocking-flush waits until they have gone
   and more may be written. */
static u64 stream_flush(WarmInstance *vm, u64 self, u64 ret, int block) {
  Stream *s = stream_of(RT_OUTPUT_STREAM, self);
  u32 ec = 0;
  int k = SK_OK;
  if (s->sock) {
    u64 permit = 0;
    k = tcp_flush(s->sock, &ec);
    if (!k && block) k = tcp_write_ready(s->sock, &permit, &ec);
  }
  if (k) stream_end(vm, ret, 4, k, ec);
  else stream_ok(vm, ret);
  return 0;
}

static u64 p2_flush(WarmInstance *vm, u64 self, u64 ret) {
  ret = result_at(vm, ret, 12, 4);
  return stream_flush(vm, self, ret, 0);
}

static u64 p2_blocking_flush(WarmInstance *vm, u64 self, u64 ret) {
  ret = result_at(vm, ret, 12, 4);
  return stream_flush(vm, self, ret, 1);
}

/* What one read of an input stream gives: at most len bytes and at most
   what one call moves, in a buffer that is the caller's to free.  The
   count -- nought, where any were asked for, is the stream's end -- or -1
   with *ec the error-code. */
static long stream_take(Stream *s, u64 len, char **out, u32 *ec) {
  *out = 0;
  if (len > io_max(s)) len = io_max(s);
  if (!len) return 0;
  char *buf = malloc((usz)len);
  if (!buf) { *ec = EC_NOMEM; return -1; }
  long r;
  int e;
  if (s->seekable) {
    r = pread(s->fd, buf, (usz)len, (long long)s->pos);
    e = h_errno;
  } else {
    net_wait_read(s->fd);
    r = warmc_rt_read(s->fd, buf, (usz)len);
    e = (int)-r;
  }
  if (r < 0) { free(buf); *ec = ec_of_host(e); return -1; }
  s->pos += (u64)r;
  *out = buf;
  return r;
}

/* One read of a stream of either kind: SK_OK with the bytes, which are
   none only where none were asked for or a connection has none now and
   the read does not wait. */
static int stream_in(Stream *s, u64 len, int block, char **out, u64 *n, u32 *ec) {
  if (s->sock) return tcp_in(s->sock, len, block, out, n, ec);
  long r = stream_take(s, len, out, ec);
  if (r < 0) return SK_FAILED;
  if (!r && len) { free(*out); *out = 0; return SK_CLOSED; }
  *n = (u64)r;
  return SK_OK;
}

static u64 stream_read(WarmInstance *vm, u64 self, u64 len, u64 ret, int block) {
  Stream *s = stream_of(RT_INPUT_STREAM, self);
  char *buf;
  u64 n = 0;
  u32 ec = 0;
  int k = stream_in(s, len, block, &buf, &n, &ec);
  if (k) { stream_end(vm, ret, 4, k, ec); return 0; }

  put8(vm, ret, 0);
  u64 p = put_bytes(vm, buf, n);
  free(buf);
  put32(vm, ret + 4, (u32)p);
  put32(vm, ret + 8, (u32)n);
  return 0;
}

static u64 p2_blocking_read(WarmInstance *vm, u64 self, u64 len, u64 ret) {
  ret = result_at(vm, ret, 12, 4);
  return stream_read(vm, self, len, ret, 1);
}

/* read is what a connection has now, and of a file or a standard stream
   what blocking-read is: there the host's read is the wait. */
static u64 p2_input_read(WarmInstance *vm, u64 self, u64 len, u64 ret) {
  ret = result_at(vm, ret, 12, 4);
  return stream_read(vm, self, len, ret, 0);
}

/* skip and blocking-skip: a read whose bytes nobody wants. */
static u64 stream_skip(WarmInstance *vm, u64 self, u64 len, u64 ret, int block) {
  Stream *s = stream_of(RT_INPUT_STREAM, self);
  char *buf;
  u64 n = 0;
  u32 ec = 0;
  int k = stream_in(s, len, block, &buf, &n, &ec);
  if (k) { stream_end(vm, ret, 8, k, ec); return 0; }
  free(buf);
  put8(vm, ret, 0);
  put64(vm, ret + 8, n);
  return 0;
}

static u64 p2_skip(WarmInstance *vm, u64 self, u64 len, u64 ret) {
  ret = result_at(vm, ret, 16, 8);
  return stream_skip(vm, self, len, ret, 0);
}

static u64 p2_blocking_skip(WarmInstance *vm, u64 self, u64 len, u64 ret) {
  ret = result_at(vm, ret, 16, 8);
  return stream_skip(vm, self, len, ret, 1);
}

/* splice and blocking-splice: one read of the source, of no more than was
   asked for and no more than the destination's check-write permits, written
   to the destination whole.  The source's end is the call's, as wasmtime has
   it: the error is `closed` though the destination is open. */
static u64 stream_splice(WarmInstance *vm, u64 self, u64 src, u64 len, u64 ret,
                         int block) {
  Stream *d = stream_of(RT_OUTPUT_STREAM, self);
  Stream *s = stream_of(RT_INPUT_STREAM, src);
  u64 permit = io_max(d), n = 0;
  u32 ec = 0;
  int k = SK_OK;
  if (d->sock)
    k = block ? tcp_write_ready(d->sock, &permit, &ec) : tcp_check(d->sock, &permit, &ec);
  if (k) { stream_end(vm, ret, 8, k, ec); return 0; }
  if (len > permit) len = permit;
  char *buf = 0;
  /* nothing to move is nothing asked of the source */
  if (len) k = stream_in(s, len, block, &buf, &n, &ec);
  if (k) { stream_end(vm, ret, 8, k, ec); return 0; }
  if (d->sock) {
    k = block ? tcp_out_all(d->sock, buf, n, &ec)
              : n ? tcp_out(d->sock, buf, n, &ec) : SK_OK;
  } else if (stream_put(d, buf, n, &ec) < 0) {
    free(buf);
    stream_put_failed(vm, ret, 8, ec);
    return 0;
  }
  free(buf);
  if (k) { stream_end(vm, ret, 8, k, ec); return 0; }
  put8(vm, ret, 0);
  put64(vm, ret + 8, n);
  return 0;
}

static u64 p2_splice(WarmInstance *vm, u64 self, u64 src, u64 len, u64 ret) {
  ret = result_at(vm, ret, 16, 8);
  return stream_splice(vm, self, src, len, ret, 0);
}

static u64 p2_blocking_splice(WarmInstance *vm, u64 self, u64 src, u64 len, u64 ret) {
  ret = result_at(vm, ret, 16, 8);
  return stream_splice(vm, self, src, len, ret, 1);
}

static u64 p2_random_u64(WarmInstance *vm) {
  u64 v = 0;
  warmc_rt_random(&v, sizeof v);
  return v;
}

/* As many bytes as were asked for, or none: a list shorter than its length
   would be taken for the whole of it.  The most one call gives is
   wasmtime's (-S max-random-size, 64 MiB), and a longer one traps there
   too.  The insecure interface is answered by the same generator, which
   is as good as it asks for and better. */
#define RANDOM_MAX ((u64)64 << 20)

static u64 p2_random_bytes(WarmInstance *vm, u64 len, u64 ret) {
  ret = result_at(vm, ret, 8, 4);
  if (len > RANDOM_MAX) contract("more random bytes than 64 MiB in one call");
  u64 p = guest_alloc(vm, 1, (u32)len);
  if (len) warmc_rt_random(vm->mem_base + p, (usz)len);
  put32(vm, ret, (u32)p);
  put32(vm, ret + 4, (u32)len);
  return 0;
}

/* insecure-seed is one value for the life of the program, as its interface
   says: a hash map's seed, asked for again, is the same seed. */
static u64 p2_insecure_seed(WarmInstance *vm, u64 ret) {
  ret = result_at(vm, ret, 16, 8);
  static u64 seed[2];
  static u8 made;
  if (!made) {
    warmc_rt_random(seed, sizeof seed);
    made = 1;
  }
  put64(vm, ret, seed[0]);
  put64(vm, ret + 8, seed[1]);
  return 0;
}

/* In slices of at most a day, whose seconds fit a long where it is 32 bits
   (Windows): a deadline years away sleeps rather than spinning. */
static void sleep_ns(u64 ns) {
  const u64 day = 86400ull * 1000000000ull;
  while (ns) {
    u64 part = ns < day ? ns : day;
    long ts[2];
    ts[0] = (long)(part / 1000000000ull);
    ts[1] = (long)(part % 1000000000ull);
    long rem[2];
    while (nanosleep(ts, rem) < 0 && h_errno == 4) { ts[0] = rem[0]; ts[1] = rem[1]; }
    ns -= part;
  }
}

/* A pollable, looked at: 1 where it is ready.  Where it is not, what would
   make it so is said: a descriptor's event in *f (whose fd is -1 where
   there is none), or the clock's reaching *when.  A look is also where
   what a socket has under way is moved on -- a connect asked of the host
   or found done, a write seen to be finished, a kept datagram sent. */
static int pollable_step(Pollable *p, u64 now, HPollFd *f, u64 *when) {
  f->fd = -1;
  f->ev = 0;
  f->rev = 0;
  switch (p->kind) {
    case POLL_TIMER:
      if (now >= p->deadline) return 1;
      *when = p->deadline;
      return 0;
    case POLL_NOW:
      return 1;
    case POLL_READ:
    case POLL_WRITE:
      f->fd = p->fd;
      f->ev = p->kind == POLL_READ ? 1 : 4;
      break;
    case POLL_TCP: {
      /* a connect under way is waited for, and by a socket that listens a
         connection to accept; a socket with neither has nothing to wait
         for */
      TcpSock *t = p->of;
      if (t->op == OP_CONNECT) {
        tcp_connect_step(t);
        if (t->state != TS_CONNECTING) return 1;
        f->fd = t->fd;
        f->ev = 4;
        return 0;
      }
      if (t->op != OP_NONE || !t->listener) return 1;
      f->fd = t->fd;
      f->ev = 1;
      break;
    }
    case POLL_TCP_IN: {
      TcpSock *t = p->of;
      if (t->rd_closed) return 1;
      f->fd = t->fd;
      f->ev = 1;
      break;
    }
    case POLL_TCP_OUT: {
      TcpSock *t = p->of;
      tcp_observe(t);
      if (t->wr == WR_CLOSED) return 1;
      f->fd = t->fd;
      f->ev = 4;
      if (t->wr != WR_READY) return 0;
      break;
    }
    case POLL_UDP_IN:
      f->fd = ((UdpIn *)p->of)->s->fd;
      f->ev = 1;
      break;
    default: {
      UdpOut *o = p->of;
      udp_out_step(o);
      if (!o->pending) return 1;
      f->fd = o->s->fd;
      f->ev = 4;
      return 0;
    }
  }
  int ready = poll(f, 1, 0) > 0;
  f->rev = 0;
  return ready;
}

/* Which of some pollables are ready, waiting until one is: their numbers
   in the list, in its order, and how many.  Each is looked at; where none
   is ready the wait is for every descriptor that would make one so and for
   the sockets with bytes still to send, and its bound is the soonest
   timer's deadline, every round from the clock as it is then. */
static u32 pollables_wait(Pollable **ps, u32 len, u32 *hit) {
  HPollFd few[8];
  HPollFd *fds = few;
  u32 cap = sizeof few / sizeof few[0];
  u32 n = 0;
  for (;;) {
    net_pump();
    if (len + g_nbusy > cap) {
      if (fds != few) free(fds);
      cap = len + g_nbusy;
      fds = malloc(sizeof(HPollFd) * cap);
      if (!fds) warmc_trap(TRAP_HEAP_OOM);
    }
    n = 0;
    u32 nfd = 0;
    u64 now = warmc_rt_nanos(0);
    u64 soonest = 0;
    int have_timer = 0;
    for (u32 i = 0; i < len; i++) {
      u64 when = 0;
      if (pollable_step(ps[i], now, &fds[nfd], &when)) { hit[n++] = i; continue; }
      if (fds[nfd].fd >= 0) {
        nfd++;
      } else if (!have_timer || when < soonest) {
        soonest = when;
        have_timer = 1;
      }
    }
    if (n) break;
    for (TcpSock *t = g_busy; t; t = t->next_busy) {
      fds[nfd].fd = t->fd;
      fds[nfd].ev = 4;
      fds[nfd].rev = 0;
      nfd++;
    }
    if (!nfd) {
      if (!have_timer) break;
      sleep_ns(soonest - now);
      continue;
    }
    /* the wait ends at the soonest timer, at most a day on: poll's
       milliseconds are an int.  Whatever ends it, the next round looks at
       everything again. */
    u64 wait_ms = have_timer ? (soonest - now + 999999ull) / 1000000ull : 0;
    if (wait_ms > 86400000ull) wait_ms = 86400000ull;
    poll(fds, nfd, have_timer ? (int)wait_ms : -1);
  }
  if (fds != few) free(fds);
  return n;
}

/* a duration past the end of the clock's range is at its end */
static u64 p2_subscribe_duration(WarmInstance *vm, u64 ns) {
  u64 now = warmc_rt_nanos(0);
  return pollable_new(POLL_TIMER, -1, ns > ~(u64)0 - now ? ~(u64)0 : now + ns, 0, 0);
}

static u64 p2_subscribe_instant(WarmInstance *vm, u64 when) {
  return pollable_new(POLL_TIMER, -1, when, 0, 0);
}

static u64 p2_stream_subscribe(WarmInstance *vm, u64 self, u32 rt) {
  Stream *s = stream_of(rt, self);
  if (s->sock)
    return pollable_new(rt == RT_INPUT_STREAM ? POLL_TCP_IN : POLL_TCP_OUT, -1, 0,
                        &s->children, s->sock);
  return pollable_new(rt == RT_INPUT_STREAM ? POLL_READ : POLL_WRITE, s->fd, 0,
                      &s->children, 0);
}

static u64 p2_input_subscribe(WarmInstance *vm, u64 self) {
  return p2_stream_subscribe(vm, self, RT_INPUT_STREAM);
}

static u64 p2_output_subscribe(WarmInstance *vm, u64 self) {
  return p2_stream_subscribe(vm, self, RT_OUTPUT_STREAM);
}

static Pollable *pollable_of(u64 h) {
  Pollable *p = (Pollable *)(uptr)warmc_res_lift_borrow(RT_POLLABLE, (u32)h);
  warmc_res_release(RT_POLLABLE, (u32)h);
  return p;
}

static u64 p2_pollable_ready(WarmInstance *vm, u64 self) {
  Pollable *p = pollable_of(self);
  HPollFd f;
  u64 when = 0;
  net_pump();
  return (u64)pollable_step(p, warmc_rt_nanos(0), &f, &when);
}

static u64 p2_pollable_block(WarmInstance *vm, u64 self) {
  Pollable *p = pollable_of(self);
  u32 hit;
  pollables_wait(&p, 1, &hit);
  return 0;
}

static u64 p2_drop_pollable(WarmInstance *vm, u64 h) {
  u32 owned = 0;
  Pollable *p = (Pollable *)(uptr)warmc_res_drop(RT_POLLABLE, (u32)h, &owned);
  if (p && p->owner) (*p->owner)--;
  free(p);
  return 0;
}

/* What is ready of a list of pollables, waiting for one to be.  An empty
   list is a trap, as wasi:io/poll says, there being nothing it could wait
   for. */
static u64 p2_poll(WarmInstance *vm, u64 ptr, u64 len, u64 ret) {
  ret = result_at(vm, ret, 8, 4);
  ptr &= 0xffffffffu;
  len &= 0xffffffffu;
  if (!len) {
    err("warmc-wasi: poll of an empty list\n");
    warmc_trap(TRAP_UNREACHABLE);
  }
  if (!ok(vm, ptr, len * 4)) warmc_trap(TRAP_MEM_OOB);
  if (ptr & 3) contract("a list's pointer that is not aligned");

  Pollable **ps = malloc(sizeof(Pollable *) * (usz)len);
  u32 *hit = malloc(sizeof(u32) * (usz)len);
  if (!ps || !hit) {
    free(ps); free(hit);
    warmc_trap(TRAP_HEAP_OOM);
  }
  for (u64 i = 0; i < len; i++) {
    u32 h = 0;
    __builtin_memcpy(&h, vm->mem_base + ptr + i * 4, 4);
    ps[i] = pollable_of(h);
  }

  u32 n = pollables_wait(ps, (u32)len, hit);
  u64 out = guest_alloc(vm, 4, n * 4);
  for (u32 i = 0; i < n; i++) put32(vm, out + (u64)i * 4, hit[i]);
  put32(vm, ret, (u32)out);
  put32(vm, ret + 4, n);
  free(ps);
  free(hit);
  return 0;
}

static u64 p2_monotonic_now(WarmInstance *vm) { return warmc_rt_nanos(0); }

/* The resolution of the two clocks warmc_rt_nanos reads, as the system
   states it. */
extern int clock_getres(int, void *);
#if defined(WARMC_DARWIN)
#define H_CLOCK_MONOTONIC 8   /* CLOCK_UPTIME_RAW */
#else
#define H_CLOCK_MONOTONIC 1
#endif
#define H_CLOCK_REALTIME 0

static u64 clock_resolution(int id) {
  long ts[2] = { 0, 0 };
  clock_getres(id, ts);
  return (u64)ts[0] * 1000000000ull + (u64)ts[1];
}

static u64 p2_monotonic_resolution(WarmInstance *vm) {
  return clock_resolution(H_CLOCK_MONOTONIC);
}

static u64 p2_wall_resolution(WarmInstance *vm, u64 ret) {
  ret = result_at(vm, ret, 16, 8);
  u64 ns = clock_resolution(H_CLOCK_REALTIME);
  put64(vm, ret, ns / 1000000000ull);
  put32(vm, ret + 8, (u32)(ns % 1000000000ull));
  return 0;
}

static u64 p2_wall_now(WarmInstance *vm, u64 ret) {
  ret = result_at(vm, ret, 16, 8);
  u64 ns = warmc_rt_nanos(1);
  put64(vm, ret, ns / 1000000000ull);
  put32(vm, ret + 8, (u32)(ns % 1000000000ull));
  return 0;
}

static u64 p2_get_arguments(WarmInstance *vm, u64 ret) {
  ret = result_at(vm, ret, 8, 4);
  u32 n = (u32)g_argc;
  u64 arr = guest_alloc(vm, 4, n * 8);
  for (u32 i = 0; i < n; i++)
    put_string(vm, arr + (u64)i * 8, g_argv[i], cstrlen(g_argv[i]));
  put32(vm, ret, (u32)arr);
  put32(vm, ret + 4, n);
  return 0;
}

static u64 p2_get_environment(WarmInstance *vm, u64 ret) {
  ret = result_at(vm, ret, 8, 4);
  char **src = g_env_inherit ? warmc_rt_environ() : g_env;
  u32 all = 0, n = 0;
  if (g_env_inherit) { while (src && src[all]) all++; }
  else all = g_nenv;
  /* the host's own variables are inherited where they are strings: one
     that is not UTF-8 is none the guest could be given */
  for (u32 i = 0; i < all; i++)
    n += (u32)utf8_ok((const u8 *)src[i], cstrlen(src[i]));

  u64 arr = guest_alloc(vm, 4, n * 16);
  for (u32 i = 0, at = 0; i < all; i++) {
    const char *e = src[i];
    if (!utf8_ok((const u8 *)e, cstrlen(e))) continue;
    usz k = 0;
    while (e[k] && e[k] != '=') k++;
    put_string(vm, arr + (u64)at * 16, e, k);
    const char *v = e[k] ? e + k + 1 : e + k;
    put_string(vm, arr + (u64)at * 16 + 8, v, cstrlen(v));
    at++;
  }
  put32(vm, ret, (u32)arr);
  put32(vm, ret + 4, n);
  return 0;
}

static u64 p2_initial_cwd(WarmInstance *vm, u64 ret) {
  ret = result_at(vm, ret, 12, 4);
  put8(vm, ret, 0);
  return 0;
}

/* open-flags */
#define OF_CREATE    1
#define OF_DIRECTORY 2
#define OF_EXCL      4
#define OF_TRUNC     8

/* descriptor-flags, the ones this host answers with */
#define DF_READ   1
#define DF_WRITE  2
#define DF_SYNCS  (4 | 8 | 16)
#define DF_MUTATE 32

typedef struct {
  int fd;
  u8 preopen;
  u8 flags;   /* what get-flags answers: see p2_get_flags */
  u8 dir;     /* a directory's: the only kind a name is looked up under */
  const char *guest;
} Desc;

typedef struct {
  void *dir;
} DirStream;

/* What --dir gave, kept by the host: a handle is made of each when the
   guest asks for them (get-directories), a new one every time it asks, and
   its table holds none it was not given. */
static Desc *g_pre[64];
static u32 g_npre;

static u32 ec_of_p1(u32 e) {
  switch (e) {
    case 2:  return 0;
    case 6:  return 1;
    case 7:  return 2;
    case 8:  return EC_BADF;
    case 10: return 4;
    case 16: return 5;
    case 19: return 6;
    case 20: return EC_EXIST;
    case 22: return 8;
    case 25: return 9;
    case 26: return 10;
    case 27: return 11;
    case 21: case 28: return EC_INVALID;
    case 29: return EC_IO;
    case 31: return EC_ISDIR;
    case 32: return EC_LOOP;
    case 34: return 16;
    case 35: return 17;
    case 37: return EC_NAMETOOLONG;
    case 43: return 19;
    case 44: return EC_NOENT;
    case 46: return 21;
    case 33: case 41: case 48: return EC_NOMEM;
    case 51: return EC_NOSPC;
    case 54: return EC_NOTDIR;
    case 55: return EC_NOTEMPTY;
    case 56: return 26;
    case 52: case 58: return EC_UNSUPPORTED;
    case 59: return 28;
    case 60: return 29;
    case 61: return EC_OVERFLOW;
    case 63: return EC_PERM;
    case 64: return EC_PIPE;
    case 69: return EC_ROFS;
    case 70: return EC_SPIPE;
    case 74: return 35;
    case 75: return EC_XDEV;
    default: return EC_IO;
  }
}

static u32 ec_of_host(int e) { return ec_of_p1(wasifs_errno(e)); }

static u8 p2_filetype(u8 ft) {
  switch (ft) {
    case FT_BLOCK:   return 1;
    case FT_CHAR:    return 2;
    case FT_DIR:     return 3;
    case FT_REGULAR: return 6;
    case FT_SYMLINK: return 5;
    default:         return 0;
  }
}

static Desc *desc_of(u64 h) {
  Desc *d = (Desc *)(uptr)warmc_res_lift_borrow(RT_DESCRIPTOR, (u32)h);
  warmc_res_release(RT_DESCRIPTOR, (u32)h);
  return d;
}

static void res_err(WarmInstance *vm, u64 ret, u32 payload_off, u32 ec) {
  put8(vm, ret, 1);
  put8(vm, ret + payload_off, (u8)ec);
}

/* The descriptor a name is looked up under, which is a directory's: under
   a file's there is nothing, whatever the name and whatever else the call
   was given, and that is said before any of it is looked at.  NULL, with
   not-directory written, for one that is not. */
static Desc *dir_of(WarmInstance *vm, u64 h, u64 ret, u32 payload_off) {
  Desc *d = desc_of(h);
  if (d->dir) return d;
  res_err(vm, ret, payload_off, EC_NOTDIR);
  return 0;
}

static int is_dir(int fd) {
  u8 st[ST_SIZE];
  return fstat(fd, st) == 0 && wasifs_filetype(st) == FT_DIR;
}

/* A string that is not in the memory, or is not UTF-8, is no string: the
   canonical ABI traps, and before the call is made -- so a call that takes
   a string lifts it before it answers anything, of its descriptor too. */
static void lift_string(WarmInstance *vm, u64 p, u64 n) {
  p &= 0xffffffffu;
  n &= 0xffffffffu;
  if (!ok(vm, p, n)) warmc_trap(TRAP_MEM_OOB);
  if (!utf8_ok((const u8 *)vm->mem_base + p, n))
    contract("a string that is not UTF-8");
}

static u32 read_path(WarmInstance *vm, u64 p, u64 n, char *out) {
  p &= 0xffffffffu;
  n &= 0xffffffffu;
  lift_string(vm, p, n);
  if (n >= PATHMAX) return EC_NAMETOOLONG;
  for (u64 i = 0; i < n; i++) {
    char c = vm->mem_base[p + i];
    if (!c) return EC_INVALID;
    out[i] = c;
  }
  out[n] = 0;
  return 0;
}

/* trailed, when not NULL, takes the path's last slashes off and says
   whether there were any (wasifs_trim_slash) */
static u32 at_leaf(Desc *d, WarmInstance *vm, u64 p, u64 n, int follow,
                   int *dir, char *leaf, int *trailed) {
  char path[PATHMAX];
  u32 ec = read_path(vm, p, n, path);
  if (ec) return ec;
  if (trailed) *trailed = wasifs_trim_slash(path);
  u32 rc = wasifs_walk_leaf(d->fd, path, dir, leaf, follow);
  if (rc) return ec_of_p1(rc);
  if (!leaf[0]) leaf[0] = '.', leaf[1] = 0;
  return 0;
}

static u64 p2_get_directories(WarmInstance *vm, u64 ret) {
  ret = result_at(vm, ret, 8, 4);
  u64 arr = guest_alloc(vm, 4, g_npre * 12);
  for (u32 i = 0; i < g_npre; i++) {
    Desc *d = g_pre[i];
    put32(vm, arr + (u64)i * 12, warmc_res_lower_own(RT_DESCRIPTOR,
                                                     (u64)(uptr)d));
    put_string(vm, arr + (u64)i * 12 + 4, d->guest, cstrlen(d->guest));
  }
  put32(vm, ret, (u32)arr);
  put32(vm, ret + 4, g_npre);
  return 0;
}

static void put_stat(WarmInstance *vm, u64 at, const u8 *st) {
  put8(vm, at, p2_filetype(wasifs_filetype(st)));
  put64(vm, at + 8, wasifs_st_small(st, ST_OFF_NLINK));
  put64(vm, at + 16, wasifs_st_u64(st, ST_OFF_FSIZE));
  static const int off[3] = { ST_OFF_ATIME, ST_OFF_MTIME, ST_OFF_CTIME };
  for (int i = 0; i < 3; i++) {
    u64 slot = at + 24 + (u64)i * 24;
    /* the host's seconds and nanoseconds as they are, which a datetime
       holds up to the last of them; a time before 1970 is one a datetime
       cannot say, and the time is none */
    long long sec = (long long)wasifs_st_u64(st, off[i]);
    u64 nsec = wasifs_st_u64(st, off[i] + 8);
    if (sec < 0) { put8(vm, slot, 0); continue; }
    put8(vm, slot, 1);
    put64(vm, slot + 8, (u64)sec);
    put32(vm, slot + 16, (u32)nsec);
  }
}

static u64 p2_stat(WarmInstance *vm, u64 self, u64 ret) {
  ret = result_at(vm, ret, 104, 8);
  Desc *d = desc_of(self);
  u8 st[ST_SIZE];
  if (fstat(d->fd, st) < 0) { res_err(vm, ret, 8, ec_of_host(h_errno)); return 0; }
  put8(vm, ret, 0);
  put_stat(vm, ret + 8, st);
  return 0;
}

static u64 p2_stat_at(WarmInstance *vm, u64 self, u64 flags, u64 p, u64 n,
                      u64 ret) {
  ret = result_at(vm, ret, 104, 8);
  lift_string(vm, p, n);
  Desc *d = dir_of(vm, self, ret, 8);
  if (!d) return 0;
  int dir = -1;
  char leaf[PATHMAX];
  u32 ec = at_leaf(d, vm, p, n, (int)(flags & 1), &dir, leaf, 0);
  if (ec) { res_err(vm, ret, 8, ec); return 0; }

  u8 st[ST_SIZE];
  /* at_leaf followed what was to be followed: the leaf it hands back is
     looked at as it stands, so a link put there since is not gone through */
  int r = fstatat(dir, leaf, st, H_AT_NOFOLLOW);
  int e = h_errno;
  wasifs_walk_done(d->fd, dir);
  if (r < 0) { res_err(vm, ret, 8, ec_of_host(e)); return 0; }
  put8(vm, ret, 0);
  put_stat(vm, ret + 8, st);
  return 0;
}

static u64 p2_open_at(WarmInstance *vm, u64 self, u64 pflags, u64 p, u64 n,
                      u64 oflags, u64 dflags, u64 ret) {
  ret = result_at(vm, ret, 8, 4);
  lift_string(vm, p, n);
  Desc *d = dir_of(vm, self, ret, 4);
  if (!d) return 0;
  char path[PATHMAX];
  u32 ec = read_path(vm, p, n, path);
  if (ec) { res_err(vm, ret, 4, ec); return 0; }

  /* what is not opened to be written is opened to be read, asked or not;
     and what is made, or cut short, is opened to be written, asked or not */
  u8 df = (u8)(dflags & DF_SYNCS);
  if ((dflags & DF_WRITE) || (oflags & (OF_CREATE | OF_TRUNC))) df |= DF_WRITE;
  if ((dflags & DF_READ) || !(dflags & DF_WRITE)) df |= DF_READ;
  int hf = 0;
  if ((df & 3) == 3) hf |= H_RDWR;
  else if (df & DF_WRITE) hf |= H_WRONLY;
  else hf |= H_RDONLY;
  if (df & DF_SYNCS) hf |= H_SYNC;

  int fd = -1;
  u32 rc = wasifs_open(d->fd, path, (pflags & 1) != 0, (u32)oflags & 15, hf, &fd);
  if (rc) { res_err(vm, ret, 4, ec_of_p1(rc)); return 0; }

  Desc *nd = malloc(sizeof *nd);
  if (!nd) { close(fd); res_err(vm, ret, 4, EC_NOMEM); return 0; }
  nd->fd = fd;
  nd->preopen = 0;
  nd->flags = df;
  nd->dir = (u8)is_dir(fd);
  nd->guest = 0;
  put8(vm, ret, 0);
  put32(vm, ret + 4, warmc_res_lower_own(RT_DESCRIPTOR, (u64)(uptr)nd));
  return 0;
}

static u64 p2_read(WarmInstance *vm, u64 self, u64 len, u64 off, u64 ret) {
  ret = result_at(vm, ret, 16, 4);
  Desc *d = desc_of(self);
  if (len > IO_FILE_MAX) len = IO_FILE_MAX;
  /* a read of nothing is a read: the host says what it says of the
     descriptor and the offset -- of a directory, that it is one, whatever
     the length -- and that nothing came is the file's end */
  char *buf = malloc(len ? (usz)len : 1);
  if (!buf) { res_err(vm, ret, 4, EC_NOMEM); return 0; }
  long r = pread(d->fd, buf, (usz)len, (long long)off);
  if (r < 0) {
    u32 ec = ec_of_host(h_errno);
    free(buf);
    res_err(vm, ret, 4, ec == EC_ISDIR ? EC_BADF : ec);
    return 0;
  }

  put8(vm, ret, 0);
  u64 q = put_bytes(vm, buf, (u64)r);
  free(buf);
  put32(vm, ret + 4, (u32)q);
  put32(vm, ret + 8, (u32)r);
  put8(vm, ret + 12, (u8)(r == 0));
  return 0;
}

static u64 p2_write(WarmInstance *vm, u64 self, u64 p, u64 n, u64 off,
                    u64 ret) {
  ret = result_at(vm, ret, 16, 8);
  Desc *d = desc_of(self);
  p &= 0xffffffffu;
  n &= 0xffffffffu;
  /* a list that is not in the memory is no list: the canonical ABI traps */
  if (!ok(vm, p, n)) warmc_trap(TRAP_MEM_OOB);
  /* one call of the host's, as wasmtime's is, and what it took is the
     answer.  A write of nothing is made too: the host says what it says of
     the descriptor and the offset, as of one of something -- of a
     directory's that it is not open to write, which none ever is */
  long r = pwrite(d->fd, vm->mem_base + p, (usz)n, (long long)off);
  if (r < 0) { res_err(vm, ret, 8, ec_of_host(h_errno)); return 0; }
  put8(vm, ret, 0);
  put64(vm, ret + 8, (u64)r);
  return 0;
}

/* Rust's std reaches a file through a stream rather than through
   descriptor.read and descriptor.write, so a host that has only the latter
   pair answers tinygo and traps on rustc.  The descriptor is dup'd rather
   than shared so that dropping either end leaves the other working, which is
   what a guest that closes a File while a reader is alive expects. */
static u64 via_stream(WarmInstance *vm, u64 self, u64 offset, u64 ret,
                      u8 input, u8 append) {
  Desc *d = desc_of(self);
  /* A directory has no stream, and wasmtime says so here rather than at the
     first read: the difference is visible to a guest, which gets a stream it
     can only fail on instead of an error it can branch on.  For a stream to
     read the code is is-directory, what the kernel says for a read of one
     and what wasmtime answers since 49 (before that it said bad-descriptor);
     rustc's std turns it into ErrorKind::IsADirectory.  For a stream to
     write it is bad-descriptor, as it is for descriptor.read and
     descriptor.write, which is wasmtime's answer there. */
  {
    u8 st[ST_SIZE];
    if (fstat(d->fd, st) < 0) {
      res_err(vm, ret, 4, ec_of_host(h_errno));
      return 0;
    }
    if (wasifs_filetype(st) == FT_DIR) {
      res_err(vm, ret, 4, input ? EC_ISDIR : EC_BADF);
      return 0;
    }
  }
  int fd = dup(d->fd);
  if (fd < 0) { res_err(vm, ret, 4, ec_of_host(h_errno)); return 0; }
  /* An appending stream has no place of its own: each write of it goes to
     the file's end as it is then (stream_put). */
  Stream *s = stream_make(fd, input, 0, 1, append, offset);
  put8(vm, ret, 0);
  put32(vm, ret + 4,
        warmc_res_lower_own(input ? RT_INPUT_STREAM : RT_OUTPUT_STREAM,
                            (u64)(uptr)s));
  return 0;
}

static u64 p2_read_via_stream(WarmInstance *vm, u64 self, u64 off, u64 ret) {
  ret = result_at(vm, ret, 8, 4);
  return via_stream(vm, self, off, ret, 1, 0);
}

static u64 p2_write_via_stream(WarmInstance *vm, u64 self, u64 off, u64 ret) {
  ret = result_at(vm, ret, 8, 4);
  return via_stream(vm, self, off, ret, 0, 0);
}

static u64 p2_append_via_stream(WarmInstance *vm, u64 self, u64 ret) {
  ret = result_at(vm, ret, 8, 4);
  return via_stream(vm, self, 0, ret, 0, 1);
}

/* A descriptor's flags are the ones it was opened with: read and write as
   open-at opened it, and the synchronisation asked of it.  mutate-directory
   is a preopen's alone, which --dir gives whole: wasi-libc's access() asks
   the preopen a path is under for it before it answers W_OK.  A directory
   open-at opened answers read whatever was asked, as wasmtime's does. */
static u64 p2_get_flags(WarmInstance *vm, u64 self, u64 ret) {
  ret = result_at(vm, ret, 2, 1);
  Desc *d = desc_of(self);
  put8(vm, ret, 0);
  put8(vm, ret + 1, d->flags);
  return 0;
}

/* Two files are the same object when their hashes match, which is all a guest
   does with this, so (inode, modification time ^ size) says the two things it
   has to: which file, and whether it has changed since. */
static void put_hash(WarmInstance *vm, u64 at, const u8 *st) {
  put64(vm, at, wasifs_st_u64(st, ST_OFF_INO));
  put64(vm, at + 8,
        wasifs_st_time(st, ST_OFF_MTIME) ^ wasifs_st_u64(st, ST_OFF_FSIZE));
}

static u64 p2_metadata_hash(WarmInstance *vm, u64 self, u64 ret) {
  ret = result_at(vm, ret, 24, 8);
  Desc *d = desc_of(self);
  u8 st[ST_SIZE];
  if (fstat(d->fd, st) < 0) { res_err(vm, ret, 8, ec_of_host(h_errno)); return 0; }
  put8(vm, ret, 0);
  put_hash(vm, ret + 8, st);
  return 0;
}

static u64 p2_metadata_hash_at(WarmInstance *vm, u64 self, u64 flags, u64 p,
                               u64 n, u64 ret) {
  ret = result_at(vm, ret, 24, 8);
  lift_string(vm, p, n);
  Desc *d = dir_of(vm, self, ret, 8);
  if (!d) return 0;
  int dir = -1;
  char leaf[PATHMAX];
  u32 ec = at_leaf(d, vm, p, n, (int)(flags & 1), &dir, leaf, 0);
  if (ec) { res_err(vm, ret, 8, ec); return 0; }
  u8 st[ST_SIZE];
  /* at_leaf followed what was to be followed: the leaf it hands back is
     looked at as it stands, so a link put there since is not gone through */
  int r = fstatat(dir, leaf, st, H_AT_NOFOLLOW);
  int e = h_errno;
  wasifs_walk_done(d->fd, dir);
  if (r < 0) { res_err(vm, ret, 8, ec_of_host(e)); return 0; }
  put8(vm, ret, 0);
  put_hash(vm, ret + 8, st);
  return 0;
}

static u64 p2_read_directory(WarmInstance *vm, u64 self, u64 ret) {
  ret = result_at(vm, ret, 8, 4);
  Desc *d = desc_of(self);
  int fd = dup(d->fd);
  if (fd < 0) { res_err(vm, ret, 4, ec_of_host(h_errno)); return 0; }
  void *dir = fdopendir(fd);
  if (!dir) { int e = h_errno; close(fd); res_err(vm, ret, 4, ec_of_host(e)); return 0; }
  rewinddir(dir);

  DirStream *ds = malloc(sizeof *ds);
  if (!ds) { closedir(dir); res_err(vm, ret, 4, EC_NOMEM); return 0; }
  ds->dir = dir;
  put8(vm, ret, 0);
  put32(vm, ret + 4, warmc_res_lower_own(RT_DIRSTREAM, (u64)(uptr)ds));
  return 0;
}

static u64 p2_read_directory_entry(WarmInstance *vm, u64 self, u64 ret) {
  ret = result_at(vm, ret, 20, 4);
  DirStream *ds =
      (DirStream *)(uptr)warmc_res_lift_borrow(RT_DIRSTREAM, (u32)self);
  warmc_res_release(RT_DIRSTREAM, (u32)self);

  for (;;) {
    u8 *e = readdir(ds->dir);
    if (!e) { put8(vm, ret, 0); put8(vm, ret + 4, 0); return 0; }
    const char *name = (const char *)(e + DE_NAME);
    if (wasifs_str_eq(name, ".") || wasifs_str_eq(name, "..")) continue;
    /* a name that is no string is not handed on as one */
    if (!utf8_ok((const u8 *)name, cstrlen(name))) {
      res_err(vm, ret, 4, EC_ILSEQ);
      return 0;
    }
    put8(vm, ret, 0);
    put8(vm, ret + 4, 1);
    put8(vm, ret + 8, p2_filetype(wasifs_de_filetype(e[DE_TYPE])));
    put_string(vm, ret + 12, name, cstrlen(name));
    return 0;
  }
}

static u64 path_op(WarmInstance *vm, u64 self, u64 p, u64 n, u64 ret, int op) {
  lift_string(vm, p, n);
  Desc *d = dir_of(vm, self, ret, 1);
  if (!d) return 0;
  int dir = -1;
  char leaf[PATHMAX];
  /* a directory is made, and one removed, by a name that ends in a slash
     as by the name */
  int trailed;
  u32 ec = at_leaf(d, vm, p, n, 0, &dir, leaf, op != 1 ? &trailed : 0);
  if (ec) { res_err(vm, ret, 1, ec); return 0; }

  int r;
  if (op == 0) r = mkdirat(dir, leaf, 0777);
  else if (op == 1) r = unlinkat(dir, leaf, 0);
  else r = unlinkat(dir, leaf, H_AT_REMOVEDIR);
  int e = h_errno;
  wasifs_walk_done(d->fd, dir);
  if (r < 0) { res_err(vm, ret, 1, ec_of_host(e)); return 0; }
  put8(vm, ret, 0);
  return 0;
}

static u64 p2_create_directory_at(WarmInstance *vm, u64 s, u64 p, u64 n, u64 r) {
  r = result_at(vm, r, 2, 1);
  return path_op(vm, s, p, n, r, 0);
}
static u64 p2_unlink_file_at(WarmInstance *vm, u64 s, u64 p, u64 n, u64 r) {
  r = result_at(vm, r, 2, 1);
  return path_op(vm, s, p, n, r, 1);
}
static u64 p2_remove_directory_at(WarmInstance *vm, u64 s, u64 p, u64 n, u64 r) {
  r = result_at(vm, r, 2, 1);
  return path_op(vm, s, p, n, r, 2);
}

static u64 p2_readlink_at(WarmInstance *vm, u64 self, u64 p, u64 n, u64 ret) {
  ret = result_at(vm, ret, 12, 4);
  lift_string(vm, p, n);
  Desc *d = dir_of(vm, self, ret, 4);
  if (!d) return 0;
  int dir = -1;
  char leaf[PATHMAX];
  u32 ec = at_leaf(d, vm, p, n, 0, &dir, leaf, 0);
  if (ec) { res_err(vm, ret, 4, ec); return 0; }

  char link[PATHMAX];
  long r = readlinkat(dir, leaf, link, PATHMAX - 1);
  int e = h_errno;
  wasifs_walk_done(d->fd, dir);
  if (r < 0) { res_err(vm, ret, 4, ec_of_host(e)); return 0; }
  if (!utf8_ok((const u8 *)link, (u64)r)) { res_err(vm, ret, 4, EC_ILSEQ); return 0; }
  put8(vm, ret, 0);
  put_string(vm, ret + 4, link, (u64)r);
  return 0;
}

static u64 p2_symlink_at(WarmInstance *vm, u64 self, u64 op, u64 on, u64 np,
                         u64 nn, u64 ret) {
  ret = result_at(vm, ret, 2, 1);
  lift_string(vm, op, on);
  lift_string(vm, np, nn);
  Desc *d = dir_of(vm, self, ret, 1);
  if (!d) return 0;
  char old[PATHMAX];
  u32 ec = read_path(vm, op, on, old);
  if (ec) { res_err(vm, ret, 1, ec); return 0; }
  /* A link to an absolute target is not made, and wasmtime says so before it
     looks at the link's own name.  One whose target climbs is made, and is
     not followed out of the preopen. */
  if (old[0] == '/') { res_err(vm, ret, 1, EC_PERM); return 0; }
  int dir = -1;
  char leaf[PATHMAX];
  ec = at_leaf(d, vm, np, nn, 0, &dir, leaf, 0);
  if (ec) { res_err(vm, ret, 1, ec); return 0; }

  int r = symlinkat(old, dir, leaf);
  int e = h_errno;
  wasifs_walk_done(d->fd, dir);
  if (r < 0) { res_err(vm, ret, 1, ec_of_host(e)); return 0; }
  put8(vm, ret, 0);
  return 0;
}

static u64 two_place(WarmInstance *vm, u64 self, u64 p1, u64 n1, u64 other,
                     u64 p2, u64 n2, u64 ret, int link, u64 flags) {
  lift_string(vm, p1, n1);
  lift_string(vm, p2, n2);
  Desc *a = dir_of(vm, self, ret, 1);
  if (!a) return 0;
  Desc *b = dir_of(vm, other, ret, 1);
  if (!b) return 0;
  char pa[PATHMAX], pb[PATHMAX];
  u32 ec = read_path(vm, p1, n1, pa);
  if (!ec) ec = read_path(vm, p2, n2, pb);
  if (ec) { res_err(vm, ret, 1, ec); return 0; }
  u32 rc = wasifs_two(a->fd, pa, b->fd, pb, link, link && (flags & 1));
  if (rc) { res_err(vm, ret, 1, ec_of_p1(rc)); return 0; }
  put8(vm, ret, 0);
  return 0;
}

static u64 p2_rename_at(WarmInstance *vm, u64 s, u64 p1, u64 n1, u64 o, u64 p2,
                        u64 n2, u64 ret) {
  ret = result_at(vm, ret, 2, 1);
  return two_place(vm, s, p1, n1, o, p2, n2, ret, 0, 0);
}

static u64 p2_link_at(WarmInstance *vm, u64 s, u64 fl, u64 p1, u64 n1, u64 o,
                      u64 p2, u64 n2, wide_arg ret_w) {
  u64 ret = result_at(vm, arg32(ret_w), 2, 1);
  return two_place(vm, s, p1, n1, o, p2, n2, ret, 1, fl);
}

/* sync and sync-data both: one call of the host's does what either asks, and
   macOS has no other.  wasi-libc's fsync is the first and its fdatasync the
   second. */
static u64 p2_sync(WarmInstance *vm, u64 self, u64 ret) {
  ret = result_at(vm, ret, 2, 1);
  Desc *d = desc_of(self);
  if (fsync(d->fd) < 0) { res_err(vm, ret, 1, ec_of_host(h_errno)); return 0; }
  put8(vm, ret, 0);
  return 0;
}

/* wasi-libc's ftruncate, and its truncate by a name, which opens the file to
   write and comes here.  A directory has no length to set, and the answer is
   wasmtime's, the kernel's being another on each host.  A length no signed
   offset holds is a negative one to the host, which refuses it as invalid. */
static u64 p2_set_size(WarmInstance *vm, u64 self, u64 size, u64 ret) {
  ret = result_at(vm, ret, 2, 1);
  Desc *d = desc_of(self);
  u8 st[ST_SIZE];
  if (fstat(d->fd, st) < 0) { res_err(vm, ret, 1, ec_of_host(h_errno)); return 0; }
  if (wasifs_filetype(st) == FT_DIR) { res_err(vm, ret, 1, EC_BADF); return 0; }
  if (ftruncate(d->fd, (long long)size) < 0) {
    res_err(vm, ret, 1, ec_of_host(h_errno));
    return 0;
  }
  put8(vm, ret, 0);
  return 0;
}

static u64 p2_get_type(WarmInstance *vm, u64 self, u64 ret) {
  ret = result_at(vm, ret, 2, 1);
  Desc *d = desc_of(self);
  u8 st[ST_SIZE];
  if (fstat(d->fd, st) < 0) { res_err(vm, ret, 1, ec_of_host(h_errno)); return 0; }
  put8(vm, ret, 0);
  put8(vm, ret + 1, p2_filetype(wasifs_filetype(st)));
  return 0;
}

/* The advice goes to the host where it has a call to take it
   (wasifs_advise).  A directory is not advised about: bad-descriptor, as
   wasmtime answers. */

static u64 p2_advise(WarmInstance *vm, u64 self, u64 off, u64 len, u64 advice,
                     u64 ret) {
  ret = result_at(vm, ret, 2, 1);
  Desc *d = desc_of(self);
  if ((u32)advice > WASIFS_ADVICE_LAST) contract("an advice that is none");
  u8 st[ST_SIZE];
  if (fstat(d->fd, st) < 0) { res_err(vm, ret, 1, ec_of_host(h_errno)); return 0; }
  if (wasifs_filetype(st) == FT_DIR) { res_err(vm, ret, 1, EC_BADF); return 0; }
  if (wasifs_advise(d->fd, off, len, (u32)advice) < 0) {
    res_err(vm, ret, 1, ec_of_host(h_errno));
    return 0;
  }
  put8(vm, ret, 0);
  return 0;
}

/* A new-timestamp as utimensat takes one: left as it is, the time the call
   is made at, or a datetime -- whose nanoseconds past a second are carried
   into its seconds, and which is `overflow` where the seconds then leave
   what a time of the host holds, as wasmtime answers. */
#if defined(WARMC_DARWIN)
#define H_UTIME_NOW  (-1)
#define H_UTIME_OMIT (-2)
#else
#define H_UTIME_NOW  ((1l << 30) - 1l)
#define H_UTIME_OMIT ((1l << 30) - 2l)
#endif

/* a new-timestamp is one of its three cases, whatever else the call finds
   wrong: lifted before anything is answered, as a string is */
static void lift_new_timestamp(u64 kind) {
  if (kind > 2) contract("a new-timestamp that is none");
}

static u32 new_timestamp(u64 kind, u64 sec, u64 nsec, long long *ts) {
  if (kind == 0) { ts[0] = 0; ts[1] = H_UTIME_OMIT; return 0; }
  if (kind == 1) { ts[0] = 0; ts[1] = H_UTIME_NOW; return 0; }
  u64 carry = nsec / 1000000000ull;
  if (sec > 0x7fffffffffffffffull - carry) return EC_OVERFLOW;
  ts[0] = (long long)(sec + carry);
  ts[1] = (long long)(nsec % 1000000000ull);
  return 0;
}

static u64 p2_set_times(WarmInstance *vm, u64 self, u64 ak, u64 as, u64 an,
                        u64 mk, u64 ms, u64 mn, wide_arg ret_w) {
  u64 ret = result_at(vm, arg32(ret_w), 2, 1);
  Desc *d = desc_of(self);
  lift_new_timestamp(ak);
  lift_new_timestamp(mk);
  long long ts[4];
  u32 ec = new_timestamp(ak, as, an, ts);
  if (!ec) ec = new_timestamp(mk, ms, mn, ts + 2);
  if (ec) { res_err(vm, ret, 1, ec); return 0; }
  if (futimens(d->fd, ts) < 0) { res_err(vm, ret, 1, ec_of_host(h_errno)); return 0; }
  put8(vm, ret, 0);
  return 0;
}

static u64 p2_set_times_at(WarmInstance *vm, u64 self, u64 flags, u64 p, u64 n,
                           u64 ak, u64 as, u64 an, wide_arg mk_w,
                           wide_arg ms_w, wide_arg mn_w, wide_arg ret_w) {
  u64 ret = result_at(vm, arg32(ret_w), 2, 1);
  u64 mk = arg32(mk_w), ms = (u64)ms_w, mn = arg32(mn_w);
  lift_string(vm, p, n);
  lift_new_timestamp(ak);
  lift_new_timestamp(mk);
  Desc *d = dir_of(vm, self, ret, 1);
  if (!d) return 0;
  long long ts[4];
  u32 ec = new_timestamp(ak, as, an, ts);
  if (!ec) ec = new_timestamp(mk, ms, mn, ts + 2);
  if (ec) { res_err(vm, ret, 1, ec); return 0; }
  int dir = -1;
  char leaf[PATHMAX];
  ec = at_leaf(d, vm, p, n, (int)(flags & 1), &dir, leaf, 0);
  if (ec) { res_err(vm, ret, 1, ec); return 0; }
  /* at_leaf followed what was to be followed: the times are the leaf's as
     it stands, a link's own where the link was not to be gone through */
  int r = utimensat(dir, leaf, ts, H_AT_NOFOLLOW);
  int e = h_errno;
  wasifs_walk_done(d->fd, dir);
  if (r < 0) { res_err(vm, ret, 1, ec_of_host(e)); return 0; }
  put8(vm, ret, 0);
  return 0;
}

/* Two descriptors are of one object when they are of one inode of one
   device, whatever was done to it between the two being opened: unlike the
   hashes above, which say whether it changed as well. */
static u64 p2_is_same_object(WarmInstance *vm, u64 self, u64 other) {
  Desc *a = desc_of(self);
  Desc *b = desc_of(other);
  u8 sa[ST_SIZE], sb[ST_SIZE];
  if (fstat(a->fd, sa) < 0 || fstat(b->fd, sb) < 0) return 0;
  for (int i = 0; i < ST_DEV_SIZE; i++)
    if (sa[i] != sb[i]) return 0;
  return wasifs_st_u64(sa, ST_OFF_INO) == wasifs_st_u64(sb, ST_OFF_INO);
}

static u64 p2_drop_descriptor(WarmInstance *vm, u64 h) {
  u32 owned = 0;
  Desc *d = (Desc *)(uptr)warmc_res_drop(RT_DESCRIPTOR, (u32)h, &owned);
  if (d && !d->preopen) { close(d->fd); free(d); }
  return 0;
}

static u64 p2_drop_dirstream(WarmInstance *vm, u64 h) {
  u32 owned = 0;
  DirStream *ds =
      (DirStream *)(uptr)warmc_res_drop(RT_DIRSTREAM, (u32)h, &owned);
  if (ds) { closedir(ds->dir); free(ds); }
  return 0;
}

typedef struct { const char *name; void *fn; } Binding;

static const Binding BINDINGS[] = {
  { "wasi:cli/environment#get-arguments", (void *)p2_get_arguments },
  { "wasi:cli/environment#get-environment", (void *)p2_get_environment },
  { "wasi:cli/environment#initial-cwd", (void *)p2_initial_cwd },
  { "wasi:cli/exit#exit", (void *)p2_exit },
  { "wasi:cli/exit#exit-with-code", (void *)p2_exit_with_code },
  { "wasi:cli/stdin#get-stdin", (void *)p2_get_stdin },
  { "wasi:cli/stdout#get-stdout", (void *)p2_get_stdout },
  { "wasi:cli/stderr#get-stderr", (void *)p2_get_stderr },
  { "wasi:clocks/monotonic-clock#now", (void *)p2_monotonic_now },
  { "wasi:clocks/monotonic-clock#subscribe-duration",
    (void *)p2_subscribe_duration },
  { "wasi:clocks/monotonic-clock#subscribe-instant",
    (void *)p2_subscribe_instant },
  { "wasi:clocks/monotonic-clock#resolution",
    (void *)p2_monotonic_resolution },
  { "wasi:clocks/wall-clock#now", (void *)p2_wall_now },
  { "wasi:clocks/wall-clock#resolution", (void *)p2_wall_resolution },
  { "wasi:io/poll#poll", (void *)p2_poll },
  { "wasi:io/poll#[method]pollable.block", (void *)p2_pollable_block },
  { "wasi:io/poll#[method]pollable.ready", (void *)p2_pollable_ready },
  { "wasi:io/poll#[resource-drop]pollable", (void *)p2_drop_pollable },
  { "wasi:io/streams#[method]input-stream.subscribe",
    (void *)p2_input_subscribe },
  { "wasi:io/streams#[method]output-stream.subscribe",
    (void *)p2_output_subscribe },
  { "wasi:io/error#[resource-drop]error", (void *)p2_drop_error },
  { "wasi:io/error#[method]error.to-debug-string",
    (void *)p2_error_debug_string },
  { "wasi:filesystem/types#filesystem-error-code",
    (void *)p2_filesystem_error_code },
  { "wasi:io/streams#[method]input-stream.skip", (void *)p2_skip },
  { "wasi:io/streams#[method]input-stream.blocking-skip",
    (void *)p2_blocking_skip },
  { "wasi:io/streams#[method]output-stream.flush", (void *)p2_flush },
  { "wasi:io/streams#[method]output-stream.write-zeroes",
    (void *)p2_write_zeroes },
  { "wasi:io/streams#[method]output-stream.blocking-write-zeroes-and-flush",
    (void *)p2_blocking_write_zeroes },
  { "wasi:io/streams#[method]output-stream.splice", (void *)p2_splice },
  { "wasi:io/streams#[method]output-stream.blocking-splice",
    (void *)p2_blocking_splice },
  { "wasi:io/streams#[method]input-stream.blocking-read",
    (void *)p2_blocking_read },
  { "wasi:io/streams#[method]input-stream.read", (void *)p2_input_read },
  { "wasi:filesystem/types#[method]descriptor.read-via-stream",
    (void *)p2_read_via_stream },
  { "wasi:filesystem/types#[method]descriptor.write-via-stream",
    (void *)p2_write_via_stream },
  { "wasi:filesystem/types#[method]descriptor.append-via-stream",
    (void *)p2_append_via_stream },
  { "wasi:filesystem/types#[method]descriptor.get-flags", (void *)p2_get_flags },
  { "wasi:filesystem/types#[method]descriptor.metadata-hash",
    (void *)p2_metadata_hash },
  { "wasi:filesystem/types#[method]descriptor.metadata-hash-at",
    (void *)p2_metadata_hash_at },
  { "wasi:io/streams#[method]output-stream.blocking-flush",
    (void *)p2_blocking_flush },
  { "wasi:io/streams#[method]output-stream.blocking-write-and-flush",
    (void *)p2_write_and_flush },
  { "wasi:io/streams#[resource-drop]input-stream", (void *)p2_drop_input },
  { "wasi:io/streams#[resource-drop]output-stream", (void *)p2_drop_output },
  { "wasi:io/streams#[method]output-stream.write", (void *)p2_stream_write },
  { "wasi:io/streams#[method]output-stream.check-write", (void *)p2_check_write },
  { "wasi:cli/terminal-stdin#get-terminal-stdin", (void *)p2_terminal_stdin },
  { "wasi:cli/terminal-stdout#get-terminal-stdout", (void *)p2_terminal_stdout },
  { "wasi:cli/terminal-stderr#get-terminal-stderr", (void *)p2_terminal_stderr },
  { "wasi:cli/terminal-input#[resource-drop]terminal-input",
    (void *)p2_drop_term_in },
  { "wasi:cli/terminal-output#[resource-drop]terminal-output",
    (void *)p2_drop_term_out },
  { "wasi:random/random#get-random-bytes", (void *)p2_random_bytes },
  { "wasi:random/random#get-random-u64", (void *)p2_random_u64 },
  { "wasi:random/insecure#get-insecure-random-bytes",
    (void *)p2_random_bytes },
  { "wasi:random/insecure#get-insecure-random-u64", (void *)p2_random_u64 },
  { "wasi:random/insecure-seed#insecure-seed", (void *)p2_insecure_seed },
  { "wasi:filesystem/preopens#get-directories",
    (void *)p2_get_directories },
  { "wasi:filesystem/types#[method]descriptor.stat", (void *)p2_stat },
  { "wasi:filesystem/types#[method]descriptor.stat-at",
    (void *)p2_stat_at },
  { "wasi:filesystem/types#[method]descriptor.open-at",
    (void *)p2_open_at },
  { "wasi:filesystem/types#[method]descriptor.read", (void *)p2_read },
  { "wasi:filesystem/types#[method]descriptor.write", (void *)p2_write },
  { "wasi:filesystem/types#[method]descriptor.read-directory",
    (void *)p2_read_directory },
  { "wasi:filesystem/types#[method]directory-entry-stream.read-directory-entry",
    (void *)p2_read_directory_entry },
  { "wasi:filesystem/types#[method]descriptor.create-directory-at",
    (void *)p2_create_directory_at },
  { "wasi:filesystem/types#[method]descriptor.unlink-file-at",
    (void *)p2_unlink_file_at },
  { "wasi:filesystem/types#[method]descriptor.remove-directory-at",
    (void *)p2_remove_directory_at },
  { "wasi:filesystem/types#[method]descriptor.readlink-at",
    (void *)p2_readlink_at },
  { "wasi:filesystem/types#[method]descriptor.symlink-at",
    (void *)p2_symlink_at },
  { "wasi:filesystem/types#[method]descriptor.rename-at",
    (void *)p2_rename_at },
  { "wasi:filesystem/types#[method]descriptor.link-at",
    (void *)p2_link_at },
  { "wasi:filesystem/types#[method]descriptor.sync-data", (void *)p2_sync },
  { "wasi:filesystem/types#[method]descriptor.sync", (void *)p2_sync },
  { "wasi:filesystem/types#[method]descriptor.set-size",
    (void *)p2_set_size },
  { "wasi:filesystem/types#[method]descriptor.get-type",
    (void *)p2_get_type },
  { "wasi:filesystem/types#[method]descriptor.advise", (void *)p2_advise },
  { "wasi:filesystem/types#[method]descriptor.set-times",
    (void *)p2_set_times },
  { "wasi:filesystem/types#[method]descriptor.set-times-at",
    (void *)p2_set_times_at },
  { "wasi:filesystem/types#[method]descriptor.is-same-object",
    (void *)p2_is_same_object },
  { "wasi:filesystem/types#[resource-drop]descriptor",
    (void *)p2_drop_descriptor },
  { "wasi:filesystem/types#[resource-drop]directory-entry-stream",
    (void *)p2_drop_dirstream },
  { "wasi:sockets/instance-network#instance-network", (void *)p2_instance_network },
  { "wasi:sockets/network#[resource-drop]network", (void *)p2_drop_network },
  { "wasi:sockets/tcp-create-socket#create-tcp-socket", (void *)p2_create_tcp_socket },
  { "wasi:sockets/tcp#[method]tcp-socket.start-bind", (void *)p2_tcp_start_bind },
  { "wasi:sockets/tcp#[method]tcp-socket.finish-bind", (void *)p2_tcp_finish_bind },
  { "wasi:sockets/tcp#[method]tcp-socket.start-connect", (void *)p2_tcp_start_connect },
  { "wasi:sockets/tcp#[method]tcp-socket.finish-connect", (void *)p2_tcp_finish_connect },
  { "wasi:sockets/tcp#[method]tcp-socket.start-listen", (void *)p2_tcp_start_listen },
  { "wasi:sockets/tcp#[method]tcp-socket.finish-listen", (void *)p2_tcp_finish_listen },
  { "wasi:sockets/tcp#[method]tcp-socket.accept", (void *)p2_tcp_accept },
  { "wasi:sockets/tcp#[method]tcp-socket.local-address", (void *)p2_tcp_local_address },
  { "wasi:sockets/tcp#[method]tcp-socket.remote-address", (void *)p2_tcp_remote_address },
  { "wasi:sockets/tcp#[method]tcp-socket.is-listening", (void *)p2_tcp_is_listening },
  { "wasi:sockets/tcp#[method]tcp-socket.address-family", (void *)p2_tcp_address_family },
  { "wasi:sockets/tcp#[method]tcp-socket.set-listen-backlog-size",
    (void *)p2_tcp_set_backlog },
  { "wasi:sockets/tcp#[method]tcp-socket.keep-alive-enabled",
    (void *)p2_tcp_keep_alive_enabled },
  { "wasi:sockets/tcp#[method]tcp-socket.set-keep-alive-enabled",
    (void *)p2_tcp_set_keep_alive_enabled },
  { "wasi:sockets/tcp#[method]tcp-socket.keep-alive-idle-time",
    (void *)p2_tcp_keep_alive_idle_time },
  { "wasi:sockets/tcp#[method]tcp-socket.set-keep-alive-idle-time",
    (void *)p2_tcp_set_keep_alive_idle_time },
  { "wasi:sockets/tcp#[method]tcp-socket.keep-alive-interval",
    (void *)p2_tcp_keep_alive_interval },
  { "wasi:sockets/tcp#[method]tcp-socket.set-keep-alive-interval",
    (void *)p2_tcp_set_keep_alive_interval },
  { "wasi:sockets/tcp#[method]tcp-socket.keep-alive-count",
    (void *)p2_tcp_keep_alive_count },
  { "wasi:sockets/tcp#[method]tcp-socket.set-keep-alive-count",
    (void *)p2_tcp_set_keep_alive_count },
  { "wasi:sockets/tcp#[method]tcp-socket.hop-limit", (void *)p2_tcp_hop_limit },
  { "wasi:sockets/tcp#[method]tcp-socket.set-hop-limit", (void *)p2_tcp_set_hop_limit },
  { "wasi:sockets/tcp#[method]tcp-socket.receive-buffer-size",
    (void *)p2_tcp_receive_buffer_size },
  { "wasi:sockets/tcp#[method]tcp-socket.set-receive-buffer-size",
    (void *)p2_tcp_set_receive_buffer_size },
  { "wasi:sockets/tcp#[method]tcp-socket.send-buffer-size",
    (void *)p2_tcp_send_buffer_size },
  { "wasi:sockets/tcp#[method]tcp-socket.set-send-buffer-size",
    (void *)p2_tcp_set_send_buffer_size },
  { "wasi:sockets/tcp#[method]tcp-socket.subscribe", (void *)p2_tcp_subscribe },
  { "wasi:sockets/tcp#[method]tcp-socket.shutdown", (void *)p2_tcp_shutdown },
  { "wasi:sockets/tcp#[resource-drop]tcp-socket", (void *)p2_drop_tcp },
  { "wasi:sockets/udp-create-socket#create-udp-socket", (void *)p2_create_udp_socket },
  { "wasi:sockets/udp#[method]udp-socket.start-bind", (void *)p2_udp_start_bind },
  { "wasi:sockets/udp#[method]udp-socket.finish-bind", (void *)p2_udp_finish_bind },
  { "wasi:sockets/udp#[method]udp-socket.stream", (void *)p2_udp_stream },
  { "wasi:sockets/udp#[method]udp-socket.local-address", (void *)p2_udp_local_address },
  { "wasi:sockets/udp#[method]udp-socket.remote-address", (void *)p2_udp_remote_address },
  { "wasi:sockets/udp#[method]udp-socket.address-family", (void *)p2_udp_address_family },
  { "wasi:sockets/udp#[method]udp-socket.unicast-hop-limit", (void *)p2_udp_hop_limit },
  { "wasi:sockets/udp#[method]udp-socket.set-unicast-hop-limit",
    (void *)p2_udp_set_hop_limit },
  { "wasi:sockets/udp#[method]udp-socket.receive-buffer-size",
    (void *)p2_udp_receive_buffer_size },
  { "wasi:sockets/udp#[method]udp-socket.set-receive-buffer-size",
    (void *)p2_udp_set_receive_buffer_size },
  { "wasi:sockets/udp#[method]udp-socket.send-buffer-size",
    (void *)p2_udp_send_buffer_size },
  { "wasi:sockets/udp#[method]udp-socket.set-send-buffer-size",
    (void *)p2_udp_set_send_buffer_size },
  { "wasi:sockets/udp#[method]udp-socket.subscribe", (void *)p2_udp_subscribe },
  { "wasi:sockets/udp#[resource-drop]udp-socket", (void *)p2_drop_udp },
  { "wasi:sockets/udp#[method]incoming-datagram-stream.receive", (void *)p2_udp_receive },
  { "wasi:sockets/udp#[method]incoming-datagram-stream.subscribe",
    (void *)p2_udp_in_subscribe },
  { "wasi:sockets/udp#[resource-drop]incoming-datagram-stream", (void *)p2_drop_udp_in },
  { "wasi:sockets/udp#[method]outgoing-datagram-stream.check-send",
    (void *)p2_udp_check_send },
  { "wasi:sockets/udp#[method]outgoing-datagram-stream.send", (void *)p2_udp_send },
  { "wasi:sockets/udp#[method]outgoing-datagram-stream.subscribe",
    (void *)p2_udp_out_subscribe },
  { "wasi:sockets/udp#[resource-drop]outgoing-datagram-stream", (void *)p2_drop_udp_out },
  { "wasi:sockets/ip-name-lookup#resolve-addresses", (void *)p2_resolve_addresses },
  { "wasi:sockets/ip-name-lookup#[method]resolve-address-stream.resolve-next-address",
    (void *)p2_resolve_next },
  { "wasi:sockets/ip-name-lookup#[method]resolve-address-stream.subscribe",
    (void *)p2_resolve_subscribe },
  { "wasi:sockets/ip-name-lookup#[resource-drop]resolve-address-stream",
    (void *)p2_drop_resolve },
};

#define NBINDINGS (sizeof BINDINGS / sizeof BINDINGS[0])

/* An interface name carries a version -- wasi:io/streams@0.2.0 from tinygo,
   @0.2.12 from rustc -- and the 0.2 series is one compatible interface with
   things added to it, which is why clink accepts any @0.2.x.  The table is
   keyed without a version and the version is skipped here, so a guest built
   against a later patch of the same interface is not a guest this host
   silently fails to answer. */
static int name_eq_unversioned(const char *key, const char *name) {
  while (*key && *name) {
    if (*name == '@') {
      while (*name && *name != '#') name++;
      continue;
    }
    if (*key != *name) return 0;
    key++; name++;
  }
  if (*name == '@') while (*name && *name != '#') name++;
  return *key == *name;
}

static void *p2_lookup(const char *name) {
  for (unsigned i = 0; i < NBINDINGS; i++)
    if (name_eq_unversioned(BINDINGS[i].name, name)) return BINDINGS[i].fn;
  return 0;
}

static int add_env(char *kv) {
  if (g_nenv == g_env_cap) {
    u32 cap = g_env_cap ? g_env_cap * 2 : 16;
    char **v = malloc(sizeof(char *) * cap);
    if (!v) return 0;
    for (u32 i = 0; i < g_nenv; i++) v[i] = g_env[i];
    free(g_env);
    g_env = v;
    g_env_cap = cap;
  }
  g_env[g_nenv++] = kv;
  return 1;
}

static int add_preopen(const char *spec) {
  char host[PATHMAX];
  const char *guest = spec;
  usz i = 0;
  for (; spec[i] && !(spec[i] == ':' && spec[i + 1] == ':'); i++) {
    if (i >= PATHMAX - 1) return 0;
    host[i] = spec[i];
  }
  host[i] = 0;
  /* the guest name outlives this frame: the argument itself when it is all
     a host path, else what follows `::`, or a copy of the host path when
     that is empty */
  guest = spec[i] ? spec + i + 2 : spec;
  if (!guest[0]) {
    char *g = malloc(i + 1);
    if (!g) return 0;
    for (usz k = 0; k <= i; k++) g[k] = host[k];
    guest = g;
  }

  int fd = openat(H_AT_FDCWD, host, H_RDONLY | H_DIRECTORY);
  if (fd < 0) return 0;

  Desc *d = malloc(sizeof *d);
  if (!d) { close(fd); return 0; }
  d->fd = fd;
  d->preopen = 1;
  d->flags = DF_READ | DF_MUTATE;
  d->dir = 1;
  d->guest = guest;
  if (g_npre == sizeof g_pre / sizeof g_pre[0]) { close(fd); free(d); return 0; }
  g_pre[g_npre++] = d;
  return 1;
}

/* --name, --name=y or --name=n: 1 or 0, and -1 where the argument is not
   that switch */
static int switch_of(const char *a, const char *name) {
  usz i = 0;
  while (name[i] && a[i] == name[i]) i++;
  if (name[i]) return -1;
  if (!a[i]) return 1;
  if (a[i] != '=' || !a[i + 1] || a[i + 2]) return -1;
  return a[i + 1] == 'y' ? 1 : a[i + 1] == 'n' ? 0 : -1;
}

static int drive(int argc, char **argv) {
  signal(13 , (void (*)(int))1 );

  int keep = 1;
  /* the network: all of it, and each kind of socket where it is said */
  int net = 0, tcp = -1, udp = -1, yn;
  for (int i = 1; i < argc; i++) {
    char *a = argv[i];
    if (a[0] == '-' && a[1] == '-' && a[2] == 'd' && a[3] == 'i' &&
        a[4] == 'r' && a[5] == '=') {
      if (!add_preopen(a + 6)) {
        err("warmc-wasip2: cannot preopen "); err(a + 6); err("\n");
        return 74;
      }
      continue;
    }
    if (str_eq(a, "--dir") && i + 1 < argc) {
      if (!add_preopen(argv[++i])) {
        err("warmc-wasip2: cannot preopen "); err(argv[i]); err("\n");
        return 74;
      }
      continue;
    }
    if (a[0] == '-' && a[1] == '-' && a[2] == 'e' && a[3] == 'n' &&
        a[4] == 'v' && a[5] == '=') {
      if (!add_env(a + 6)) { err("warmc-wasip2: out of memory\n"); return 74; }
      continue;
    }
    if (str_eq(a, "--env") && i + 1 < argc) {
      if (!add_env(argv[++i])) { err("warmc-wasip2: out of memory\n"); return 74; }
      continue;
    }
    if (str_eq(a, "--inherit-env")) { g_env_inherit = 1; continue; }
    if ((yn = switch_of(a, "--inherit-network")) >= 0) { net = yn; continue; }
    if ((yn = switch_of(a, "--tcp")) >= 0) { tcp = yn; continue; }
    if ((yn = switch_of(a, "--udp")) >= 0) { udp = yn; continue; }
    if ((yn = switch_of(a, "--allow-ip-name-lookup")) >= 0) {
      g_net_lookup = (u8)yn;
      continue;
    }
    if (str_eq(a, "--")) {
      for (int j = i + 1; j < argc; j++) argv[keep++] = argv[j];
      break;
    }
    argv[keep++] = argv[i];
  }
  g_argc = keep;
  g_argv = argv;
  g_net_addrs = (u8)net;
  g_net_tcp = (u8)(tcp < 0 ? net : tcp);
  g_net_udp = (u8)(udp < 0 ? net : udp);
  /* what the guest is given as strings are strings: an argument or a
     variable of --env that is not UTF-8 is not passed on as one, and the
     program is not run without it */
  for (int i = 0; i < keep; i++)
    if (!utf8_ok((const u8 *)argv[i], cstrlen(argv[i]))) {
      err("warmc-wasip2: an argument that is not UTF-8\n");
      return 74;
    }
  for (u32 i = 0; i < g_nenv; i++)
    if (!utf8_ok((const u8 *)g_env[i], cstrlen(g_env[i]))) {
      err("warmc-wasip2: an --env that is not UTF-8\n");
      return 74;
    }

  warmc_host_lookup = p2_lookup;
  /* as the preview1 host: a core instance that fails to link or to
     instantiate, a trap in its start function included, is 71 */
  u32 e = warmc_component_instantiate_catching();
  if (e) {
    err("warmc-wasip2: the component failed to instantiate or link: ");
    err(warmc_trap_name(e));
    err(" ("); err_u64(e); err(")\n");
    return 71;
  }

  const ExportDesc *ex = 0;
  WarmInstance *v = 0;
  for (u32 i = 0; i < warmc_component->nexports && !v; i++)
    if (name_eq_unversioned("wasi:cli/run#run",
                            warmc_component->exports[i].name))
      v = warmc_component_export(warmc_component->exports[i].name, &ex);
  if (!v) {
    err("warmc-wasip2: the component does not export wasi:cli/run@0.2.x;"
        " it is not a command\n");
    return 72;
  }

  FuncRef fr = warmc_export_func(v, ex);
  u64 iargs[8] = { 0 }, fargs[WARMC_FARGS_WORDS] = { 0 };
  u64 ret[WARMC_RETBUF_WORDS] = { 0 };
  u32 trap = warmc_invoke_catching(fr.code, (WarmInstance *)fr.instance,
                                   iargs, fargs, ret);
  if (trap) {
    err("warmc-wasip2: trap: ");
    err(warmc_trap_name(trap));
    err("\n");
    return 73;
  }

  warmc_report_run(v);
  return (ret[0] & 1) ? 1 : 0;
}

int (*warmc_driver_hook)(int argc, char **argv) = drive;
