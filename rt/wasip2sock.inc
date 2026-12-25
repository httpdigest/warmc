/* wasi:sockets of the WASI 0.2 host; rt/wasip2.c includes this where its
   streams and pollables are.

   The interfaces are wasmtime's to the letter where a program can tell: the
   states a socket goes through and what each call answers in each, the order
   a call's checks are made in, which addresses are refused before the host
   is asked, how the host's errors are named, and what traps.  What differs
   is how the work gets done.  wasmtime hands a connect, a write the kernel
   did not take whole and a datagram it did not take at all to tasks of its
   own that run beside the guest; this host has the guest's thread and no
   other, so what is under way is kept with the socket and pushed on whenever
   the guest calls in -- and while it waits in a poll, where the sockets with
   bytes still to send are waited for along with what the guest asked about.

   Nothing here is open to a program that was not given it: --inherit-network
   gives TCP, UDP and every address, --tcp and --udp each kind alone (=n takes
   it away again), --allow-ip-name-lookup the lookup of names.  Without them
   a socket cannot be made, and one that can be made without the network
   (--tcp alone) can be bound, connected and sent from nowhere. */

extern int socket(int, int, int);
extern int bind(int, const void *, unsigned int);
extern int listen(int, int);
extern int accept(int, void *, void *);
extern int connect(int, const void *, unsigned int);
extern int getsockname(int, void *, void *);
extern int getpeername(int, void *, void *);
extern int getsockopt(int, int, int, void *, void *);
extern int setsockopt(int, int, int, const void *, unsigned int);
extern int shutdown(int, int);
extern long send(int, const void *, usz, int);
extern long recv(int, void *, usz, int);
extern long sendto(int, const void *, usz, int, const void *, unsigned int);
extern long recvfrom(int, void *, usz, int, void *, void *);

#define N_AF_INET       2
#define N_SOCK_STREAM   1
#define N_SOCK_DGRAM    2
#define N_IPPROTO_IP    0
#define N_IPPROTO_TCP   6
#define N_IPPROTO_IPV6  41
#if defined(WARMC_DARWIN)
#define N_AF_INET6      30
#define N_SOL_SOCKET    0xffff
#define N_SO_REUSEADDR  0x0004
#define N_SO_KEEPALIVE  0x0008
#define N_SO_SNDBUF     0x1001
#define N_SO_RCVBUF     0x1002
#define N_SO_ERROR      0x1007
#define N_IP_TTL        4
#define N_IPV6_HOPS     4
#define N_IPV6_V6ONLY   27
#define N_TCP_KEEPIDLE  0x10
#define N_TCP_KEEPINTVL 0x101
#define N_TCP_KEEPCNT   0x102
#define N_MSG_DONTWAIT  0x80
#define E_PERM 1
#define E_INTR 4
#define E_NOMEM 12
#define E_ACCES 13
#define E_INVAL 22
#define E_PIPE 32
#define E_AGAIN 35
#define E_INPROGRESS 36
#define E_DESTADDRREQ 39
#define E_MSGSIZE 40
#define E_PROTOTYPE 41
#define E_NOPROTOOPT 42
#define E_PROTONOSUPPORT 43
#define E_SOCKTNOSUPPORT 44
#define E_PFNOSUPPORT 46
#define E_AFNOSUPPORT 47
#define E_ADDRINUSE 48
#define E_ADDRNOTAVAIL 49
#define E_NETDOWN 50
#define E_NETUNREACH 51
#define E_NETRESET 52
#define E_CONNABORTED 53
#define E_CONNRESET 54
#define E_NOBUFS 55
#define E_ISCONN 56
#define E_NOTCONN 57
#define E_TIMEDOUT 60
#define E_CONNREFUSED 61
#define E_HOSTDOWN 64
#define E_HOSTUNREACH 65
#define E_PROTO 100
#define E_OPNOTSUPP 102
#else
#define N_AF_INET6      10
#define N_SOL_SOCKET    1
#define N_SO_REUSEADDR  2
#define N_SO_ERROR      4
#define N_SO_SNDBUF     7
#define N_SO_RCVBUF     8
#define N_SO_KEEPALIVE  9
#define N_IP_TTL        2
#define N_IPV6_HOPS     16
#define N_IPV6_V6ONLY   26
#define N_TCP_KEEPIDLE  4
#define N_TCP_KEEPINTVL 5
#define N_TCP_KEEPCNT   6
#define N_MSG_DONTWAIT  0x40
#define E_PERM 1
#define E_INTR 4
#define E_AGAIN 11
#define E_NOMEM 12
#define E_ACCES 13
#define E_INVAL 22
#define E_PIPE 32
#define E_NONET 64
#define E_PROTO 71
#define E_DESTADDRREQ 89
#define E_MSGSIZE 90
#define E_PROTOTYPE 91
#define E_NOPROTOOPT 92
#define E_PROTONOSUPPORT 93
#define E_SOCKTNOSUPPORT 94
#define E_OPNOTSUPP 95
#define E_PFNOSUPPORT 96
#define E_AFNOSUPPORT 97
#define E_ADDRINUSE 98
#define E_ADDRNOTAVAIL 99
#define E_NETDOWN 100
#define E_NETUNREACH 101
#define E_NETRESET 102
#define E_CONNABORTED 103
#define E_CONNRESET 104
#define E_NOBUFS 105
#define E_ISCONN 106
#define E_NOTCONN 107
#define E_TIMEDOUT 110
#define E_CONNREFUSED 111
#define E_HOSTDOWN 112
#define E_HOSTUNREACH 113
#define E_INPROGRESS 115
#endif

/* wasi:sockets/network.error-code */
#define NE_UNKNOWN          0
#define NE_ACCESS           1
#define NE_NOTSUP           2
#define NE_INVAL            3
#define NE_NOMEM            4
#define NE_TIMEOUT          5
#define NE_CONFLICT         6
#define NE_NOT_IN_PROGRESS  7
#define NE_WOULD_BLOCK      8
#define NE_STATE            9
#define NE_NOT_BINDABLE    11
#define NE_IN_USE          12
#define NE_UNREACHABLE     13
#define NE_REFUSED         14
#define NE_RESET           15
#define NE_ABORTED         16
#define NE_TOO_LARGE       17
#define NE_UNRESOLVABLE    18
#define NE_PERM_RESOLVER   20

/* The host's error by the name wasi:sockets has for it, as wasmtime names
   it: what is not in the list is `unknown` -- no descriptor left for a
   socket among them, so new-socket-limit is never said. */
static u8 net_ec(int e) {
  switch (e) {
    case E_PERM: case E_ACCES: return NE_ACCESS;
    case E_ADDRINUSE: return NE_IN_USE;
    case E_ADDRNOTAVAIL: return NE_NOT_BINDABLE;
    case E_TIMEDOUT: return NE_TIMEOUT;
    case E_CONNREFUSED: return NE_REFUSED;
    case E_CONNRESET: return NE_RESET;
    case E_CONNABORTED: return NE_ABORTED;
    case E_INVAL: return NE_INVAL;
    case E_HOSTUNREACH: case E_HOSTDOWN: case E_NETDOWN: case E_NETUNREACH:
#if !defined(WARMC_DARWIN)
    case E_NONET:
#endif
      return NE_UNREACHABLE;
    case E_ISCONN: case E_NOTCONN: case E_DESTADDRREQ: return NE_STATE;
    case E_MSGSIZE: return NE_TOO_LARGE;
    case E_NOMEM: case E_NOBUFS: return NE_NOMEM;
    case E_OPNOTSUPP: case E_NOPROTOOPT: case E_PFNOSUPPORT:
    case E_PROTONOSUPPORT: case E_PROTOTYPE: case E_SOCKTNOSUPPORT:
    case E_AFNOSUPPORT:
      return NE_NOTSUP;
    default: return NE_UNKNOWN;
  }
}

/* What the driver was told the program may do (see the head of the file).
   The addresses are all allowed or none, and are asked about where a
   socket first meets one: at a bind, and at a connect, which needs no bind
   before it.  A socket that is bound is one that was allowed, so what only
   a bound socket does -- listening, accepting, datagrams -- asks no more. */
static u8 g_net_tcp, g_net_udp, g_net_lookup, g_net_addrs;

/* An address of either family, as the interfaces have it.  The flow
   information is a number here and in the network's byte order in the
   host's address, as the port is; the scope is a number in both. */
typedef struct {
  u8 v6;
  u16 port;
  u32 flow, scope;
  u8 ip[16];
} Addr;

typedef struct { u8 b[128]; u32 len; } HostAddr;

static void host_addr(const Addr *a, HostAddr *h) {
  for (u32 i = 0; i < sizeof h->b; i++) h->b[i] = 0;
  int fam = a->v6 ? N_AF_INET6 : N_AF_INET;
  h->len = a->v6 ? 28 : 16;
#if defined(WARMC_DARWIN)
  h->b[0] = (u8)h->len;
  h->b[1] = (u8)fam;
#else
  h->b[0] = (u8)fam;
#endif
  h->b[2] = (u8)(a->port >> 8);
  h->b[3] = (u8)a->port;
  if (!a->v6) {
    for (int i = 0; i < 4; i++) h->b[4 + i] = a->ip[i];
    return;
  }
  for (int i = 0; i < 4; i++) h->b[4 + i] = (u8)(a->flow >> (24 - 8 * i));
  for (int i = 0; i < 16; i++) h->b[8 + i] = a->ip[i];
  __builtin_memcpy(h->b + 24, &a->scope, 4);
}

/* 0 where the host's address is of neither family */
static int addr_of_host(const HostAddr *h, Addr *a) {
#if defined(WARMC_DARWIN)
  int fam = h->b[1];
#else
  int fam = h->b[0] | (h->b[1] << 8);
#endif
  for (u32 i = 0; i < sizeof *a; i++) ((u8 *)a)[i] = 0;
  a->port = (u16)((h->b[2] << 8) | h->b[3]);
  if (fam == N_AF_INET) {
    for (int i = 0; i < 4; i++) a->ip[i] = h->b[4 + i];
    return 1;
  }
  if (fam != N_AF_INET6) return 0;
  a->v6 = 1;
  for (int i = 0; i < 4; i++) a->flow = a->flow << 8 | h->b[4 + i];
  for (int i = 0; i < 16; i++) a->ip[i] = h->b[8 + i];
  __builtin_memcpy(&a->scope, h->b + 24, 4);
  return 1;
}

static int addr_same(const Addr *a, const Addr *b) {
  if (a->v6 != b->v6 || a->port != b->port) return 0;
  for (int i = 0; i < (a->v6 ? 16 : 4); i++)
    if (a->ip[i] != b->ip[i]) return 0;
  return !a->v6 || (a->flow == b->flow && a->scope == b->scope);
}

/* what a name is, and the addresses one comes to */
#include "wasip2name.inc"

/* ::a.b.c.d, which was one once, but for :: and ::1 */
static int ip6_compatible(const u8 *ip) {
  for (int i = 0; i < 12; i++) if (ip[i]) return 0;
  return ip[12] || ip[13] || ip[14] || ip[15] > 1;
}

/* The address as a socket of the family could have it: an IPv6 socket is
   IPv6 only, and an address that says IPv4 inside is none of its. */
static int addr_family_ok(const Addr *a, int v6) {
  if (a->v6 != (u8)v6) return 0;
  return !a->v6 || (!ip6_mapped(a->ip) && !ip6_compatible(a->ip));
}

/* One host's: not a group's, nor everybody's.  (An IPv6 address that says
   IPv4 inside is asked about no further: addr_family_ok has none.) */
static int addr_unicast(const Addr *a) {
  const u8 *ip = a->ip;
  if (a->v6) return ip[0] != 0xff;
  if ((ip[0] & 0xf0) == 0xe0) return 0;
  return !(ip[0] == 255 && ip[1] == 255 && ip[2] == 255 && ip[3] == 255);
}

/* Somewhere to send to: an address that is one, and a port */
static int addr_remote_ok(const Addr *a) {
  int any = 0;
  for (int i = 0; i < (a->v6 ? 16 : 4); i++) any |= a->ip[i];
  return any && a->port;
}

/* An ip-socket-address as a call's arguments carry it: its case, and the
   eleven values the wider of the two cases has.  A value wider than its
   type is cut to it, as the canonical ABI cuts it; a case that is none
   traps. */
static void addr_lift(u64 tag, const u64 *v, Addr *a) {
  if ((u32)tag > 1) contract("an ip-socket-address that is of neither family");
  for (u32 i = 0; i < sizeof *a; i++) ((u8 *)a)[i] = 0;
  a->v6 = (u8)tag;
  a->port = (u16)v[0];
  if (!a->v6) {
    for (int i = 0; i < 4; i++) a->ip[i] = (u8)v[1 + i];
    return;
  }
  a->flow = (u32)v[1];
  for (int i = 0; i < 8; i++) {
    a->ip[2 * i] = (u8)(v[2 + i] >> 8);
    a->ip[2 * i + 1] = (u8)v[2 + i];
  }
  a->scope = (u32)v[10];
}

static void put16(WarmInstance *vm, u64 a, u16 v) {
  if (!ok(vm, a, 2)) warmc_trap(TRAP_MEM_OOB);
  __builtin_memcpy(vm->mem_base + a, &v, 2);
}

/* ... and as the memory holds one, in 32 bytes */
static void addr_lower(WarmInstance *vm, u64 at, const Addr *a) {
  put8(vm, at, a->v6);
  put16(vm, at + 4, a->port);
  if (!a->v6) {
    for (int i = 0; i < 4; i++) put8(vm, at + 6 + (u64)i, a->ip[i]);
    return;
  }
  put32(vm, at + 8, a->flow);
  for (int i = 0; i < 8; i++)
    put16(vm, at + 12 + 2 * (u64)i, (u16)((a->ip[2 * i] << 8) | a->ip[2 * i + 1]));
  put32(vm, at + 28, a->scope);
}

/* (its case was looked at when the list it is in was lifted) */
static void addr_lift_mem(WarmInstance *vm, u64 at, Addr *a) {
  const u8 *m = (const u8 *)vm->mem_base + at;
  for (u32 i = 0; i < sizeof *a; i++) ((u8 *)a)[i] = 0;
  a->v6 = m[0];
  a->port = (u16)(m[4] | (m[5] << 8));
  if (!a->v6) {
    for (int i = 0; i < 4; i++) a->ip[i] = m[6 + i];
    return;
  }
  __builtin_memcpy(&a->flow, m + 8, 4);
  for (int i = 0; i < 8; i++) {
    a->ip[2 * i] = m[13 + 2 * i];
    a->ip[2 * i + 1] = m[12 + 2 * i];
  }
  __builtin_memcpy(&a->scope, m + 28, 4);
}

static int sock_local(int fd, Addr *a) {
  HostAddr h;
  u32 n = sizeof h.b;
  for (u32 i = 0; i < sizeof h.b; i++) h.b[i] = 0;
  if (getsockname(fd, h.b, &n) < 0) return -1;
  return addr_of_host(&h, a) ? 0 : -1;
}

static int sock_peer(int fd, Addr *a) {
  HostAddr h;
  u32 n = sizeof h.b;
  for (u32 i = 0; i < sizeof h.b; i++) h.b[i] = 0;
  if (getpeername(fd, h.b, &n) < 0) return -1;
  return addr_of_host(&h, a) ? 0 : -1;
}

static int sock_nonblock(int fd) {
  int fl = fcntl(fd, 3 /* F_GETFL */, 0);
  if (fl < 0) return -1;
  return fcntl(fd, 4 /* F_SETFL */, fl | H_NONBLOCK);
}

static int sock_int(int fd, int level, int name, int *v) {
  u32 n = sizeof *v;
  *v = 0;
  return getsockopt(fd, level, name, v, &n);
}

/* whether the descriptor can be read (1) or written (4) now */
static int fd_now(int fd, short ev) {
  HPollFd f;
  f.fd = fd;
  f.ev = ev;
  f.rev = 0;
  return poll(&f, 1, 0) > 0;
}

/* A new socket of the host's, of a family and a kind, that never blocks
   and, where it is IPv6, speaks nothing else.  -1 with the error-code. */
static int sock_new(int v6, int kind, u8 *ec) {
  int fd = socket(v6 ? N_AF_INET6 : N_AF_INET, kind, 0);
  if (fd < 0) { *ec = net_ec(h_errno); return -1; }
  int one = 1;
  if (sock_nonblock(fd) < 0 ||
      (v6 && setsockopt(fd, N_IPPROTO_IPV6, N_IPV6_V6ONLY, &one, sizeof one) < 0)) {
    *ec = net_ec(h_errno);
    close(fd);
    return -1;
  }
  return fd;
}

/* bind, as both kinds of socket do it */
static int sock_bind(int fd, const Addr *a, u8 *ec) {
  HostAddr h;
  host_addr(a, &h);
  if (bind(fd, h.b, h.len) < 0) { *ec = net_ec(h_errno); return -1; }
  return 0;
}

static void net_result(WarmInstance *vm, u64 ret, u32 at, u8 ec) {
  put8(vm, ret, 1);
  put8(vm, ret + at, ec);
}

/* ---- the options both kinds of socket have */

static void opt_hops_get(WarmInstance *vm, u64 ret, int fd, int v6) {
  int v;
  if (sock_int(fd, v6 ? N_IPPROTO_IPV6 : N_IPPROTO_IP, v6 ? N_IPV6_HOPS : N_IP_TTL, &v) < 0) {
    net_result(vm, ret, 1, net_ec(h_errno));
    return;
  }
  put8(vm, ret, 0);
  put8(vm, ret + 1, (u8)v);
}

static int opt_hops_set(WarmInstance *vm, u64 ret, int fd, int v6, u64 value) {
  int v = (int)(value & 0xff);
  if (!v) { net_result(vm, ret, 1, NE_INVAL); return 0; }
  if (setsockopt(fd, v6 ? N_IPPROTO_IPV6 : N_IPPROTO_IP, v6 ? N_IPV6_HOPS : N_IP_TTL, &v,
                 sizeof v) < 0) {
    net_result(vm, ret, 1, net_ec(h_errno));
    return 0;
  }
  put8(vm, ret, 0);
  return v;
}

/* A buffer's size as the program asked for it: Linux keeps twice what it
   was told, for its own books, and says so. */
static void opt_buf_get(WarmInstance *vm, u64 ret, int fd, int name) {
  int v;
  if (sock_int(fd, N_SOL_SOCKET, name, &v) < 0) {
    net_result(vm, ret, 8, net_ec(h_errno));
    return;
  }
#if !defined(WARMC_DARWIN)
  v /= 2;
#endif
  put8(vm, ret, 0);
  put64(vm, ret + 8, (u64)(unsigned)v);
}

/* The size is a wish: one the host cannot grant (ENOBUFS, where the host
   takes it for a demand) is granted as far as it goes.  What was asked
   for, cut to what an int holds, or 0 where nothing was set. */
static u64 opt_buf_set(WarmInstance *vm, u64 ret, int fd, int name, u64 value) {
  if (!value) { net_result(vm, ret, 1, NE_INVAL); return 0; }
  if (value > 0x7fffffffull) value = 0x7fffffffull;
  int v = (int)value;
  if (setsockopt(fd, N_SOL_SOCKET, name, &v, sizeof v) < 0 && h_errno != E_NOBUFS) {
    net_result(vm, ret, 1, net_ec(h_errno));
    return 0;
  }
  put8(vm, ret, 0);
  return value;
}

/* ---- wasi:sockets/network, instance-network */

static u64 p2_instance_network(WarmInstance *vm) {
  return warmc_res_lower_own(RT_NETWORK, 0);
}

static u64 p2_drop_network(WarmInstance *vm, u64 h) {
  u32 owned = 0;
  warmc_res_drop(RT_NETWORK, (u32)h, &owned);
  return 0;
}

/* a network says nothing but that it is one */
static void network_of(u64 h) {
  warmc_res_lift_borrow(RT_NETWORK, (u32)h);
  warmc_res_release(RT_NETWORK, (u32)h);
}

/* ---- wasi:sockets/tcp */

#define TS_DEFAULT    0
#define TS_LISTENING  1
#define TS_CONNECTING 2
#define TS_CONNECTED  3
#define TS_CLOSED     4

#define OP_NONE    0
#define OP_BIND    1
#define OP_CONNECT 2
#define OP_LISTEN  3

/* An output stream's states, as wasmtime has them: a write the kernel did
   not take whole is under way (WRITING) until a check-write or a pollable
   finds it done, and a shutdown that came meanwhile is owed (CLOSING). */
#define WR_READY   0
#define WR_WRITING 1
#define WR_CLOSING 2
#define WR_CLOSED  3

#define TASK_RUNNING 0
#define TASK_DONE    1
#define TASK_FAILED  2

#define CN_NEW  0   /* connect not yet asked of the host */
#define CN_WAIT 1   /* asked: done when the socket can be written */

struct TcpSock {
  int fd;            /* -1 once the socket is closed (TS_CLOSED) */
  u8 v6;
  u8 state;          /* TS_* */
  u8 op;             /* OP_*: what was started and not yet finished */
  u8 bound;          /* a bind of the host's has succeeded */
  u8 err;            /* TS_CLOSED: what every call answers from then on */
  u8 listener;       /* start-listen has listened: accept answers */
  u8 conn;           /* TS_CONNECTING: CN_* */
  u8 streams;        /* its two streams were made */
  u8 rd_closed;
  u8 wr;             /* WR_* */
  u8 task;           /* WR_WRITING, WR_CLOSING: TASK_* */
  u8 wr_failed;      /* WR_CLOSED: 0 closed, 1 by a write that failed */
  u8 wr_code;        /* ... with this error-code */
  u8 have_peer;
  u8 busy;           /* in g_busy */
  u32 backlog;
  u32 children;      /* its streams and pollables not yet dropped */
  u64 permit;        /* what the last check-write allowed */
  char *pend;        /* bytes a write was given and the kernel has not taken */
  u64 pend_len, pend_off;
  Addr remote, peer;
  struct TcpSock *next_busy;
  /* what was set on it, for the sockets it accepts where the host does
     not hand these on (macOS) */
  u64 opt_rcvbuf, opt_sndbuf, opt_idle;
  u32 opt_hops;
};

/* The sockets with bytes a write left behind: pushed on from every call a
   socket's stream or a pollable gets, and waited for in every poll. */
static TcpSock *g_busy;
static u32 g_nbusy;

static TcpSock *tcp_of(u64 h) {
  TcpSock *t = (TcpSock *)(uptr)warmc_res_lift_borrow(RT_TCP, (u32)h);
  warmc_res_release(RT_TCP, (u32)h);
  return t;
}

static TcpSock *tcp_make(int fd, int v6) {
  TcpSock *t = malloc(sizeof *t);
  if (!t) warmc_trap(TRAP_HEAP_OOM);
  for (u32 i = 0; i < sizeof *t; i++) ((u8 *)t)[i] = 0;
  t->fd = fd;
  t->v6 = (u8)v6;
  t->backlog = 128;
  return t;
}

/* The socket is no more, to the host: every call answers ec from now on */
static void tcp_fail(TcpSock *t, u8 ec) {
  if (t->fd >= 0) close(t->fd);
  t->fd = -1;
  t->state = TS_CLOSED;
  t->err = ec;
}

static void tcp_write_failed(TcpSock *t, int e) {
  free(t->pend);
  t->pend = 0;
  t->pend_len = t->pend_off = 0;
  t->task = TASK_FAILED;
  t->wr_failed = e != E_PIPE;
  t->wr_code = net_ec(e);
}

/* What a write left behind, as far as the kernel takes it now.  When all
   of it is gone the write is done, and a shutdown that was waiting for it
   is made. */
static void tcp_pump(TcpSock *t) {
  if ((t->wr != WR_WRITING && t->wr != WR_CLOSING) || t->task != TASK_RUNNING) return;
  while (t->pend_off < t->pend_len) {
    long r = send(t->fd, t->pend + t->pend_off, (usz)(t->pend_len - t->pend_off),
                  N_MSG_DONTWAIT);
    if (r >= 0) { t->pend_off += (u64)r; continue; }
    int e = h_errno;
    if (e == E_INTR) continue;
    if (e == E_AGAIN) return;
    tcp_write_failed(t, e);
    return;
  }
  free(t->pend);
  t->pend = 0;
  t->pend_len = t->pend_off = 0;
  t->task = TASK_DONE;
  if (t->wr == WR_CLOSING) shutdown(t->fd, 1 /* SHUT_WR */);
}

static void net_pump(void) {
  TcpSock **at = &g_busy;
  while (*at) {
    TcpSock *t = *at;
    tcp_pump(t);
    if (t->task != TASK_RUNNING) {
      *at = t->next_busy;
      t->busy = 0;
      g_nbusy--;
    } else {
      at = &t->next_busy;
    }
  }
}

/* A write that is done is seen to be: the stream is ready again, with no
   permit, or closed -- by the shutdown that waited, or by what failed. */
static void tcp_observe(TcpSock *t) {
  if ((t->wr != WR_WRITING && t->wr != WR_CLOSING) || t->task == TASK_RUNNING) return;
  if (t->task == TASK_FAILED) {
    t->wr = WR_CLOSED;
  } else if (t->wr == WR_CLOSING) {
    t->wr = WR_CLOSED;
  } else {
    t->wr = WR_READY;   /* with no permit: the write spent it */
  }
}

/* What a call on a socket's stream came to */
#define SK_OK     0
#define SK_CLOSED 1
#define SK_FAILED 2

/* An error resource of a socket's stream is the wasi:sockets error-code,
   told from a file's by this bit */
#define ERR_NET 0x100u

static int tcp_wr_closed(const TcpSock *t, u32 *ec) {
  if (!t->wr_failed) return SK_CLOSED;
  *ec = ERR_NET | t->wr_code;
  return SK_FAILED;
}

/* check-write: all a write may be while the socket can be written, and
   nothing while it cannot or a write is under way */
static int tcp_check(TcpSock *t, u64 *permit, u32 *ec) {
  net_pump();
  tcp_observe(t);
  *permit = 0;
  if (t->wr == WR_CLOSED) return tcp_wr_closed(t, ec);
  if (t->wr != WR_READY) return SK_OK;
  if (fd_now(t->fd, 4)) t->permit = IO_FILE_MAX;
  else return SK_OK;
  *permit = t->permit;
  return SK_OK;
}

/* An empty write leaves the permit and any pending write alone.
   A nonempty write spends the permit. Queue any bytes the kernel can't
   accept immediately. */
static int tcp_out(TcpSock *t, const void *p, u64 n, u32 *ec) {
  if (t->wr == WR_CLOSED) return tcp_wr_closed(t, ec);
  if (!n) return SK_OK;
  if (t->wr != WR_READY || n > t->permit) contract("a write that no check-write permits");
  u64 done = 0;
  int e = 0;
  while (done < n) {
    long r = send(t->fd, (const char *)p + done, (usz)(n - done), N_MSG_DONTWAIT);
    if (r >= 0) { done += (u64)r; continue; }
    e = h_errno;
    if (e == E_INTR) { e = 0; continue; }
    break;
  }
  t->permit = 0;
  if (done == n) return SK_OK;
  if (e != E_AGAIN) {
    t->wr = WR_CLOSED;
    t->wr_failed = e != E_PIPE;
    t->wr_code = net_ec(e);
    return tcp_wr_closed(t, ec);
  }
  t->pend = malloc((usz)(n - done));
  if (!t->pend) warmc_trap(TRAP_HEAP_OOM);
  const char *src = (const char *)p + done;
  for (u64 i = 0; i < n - done; i++) t->pend[i] = src[i];
  t->pend_len = n - done;
  t->pend_off = 0;
  t->wr = WR_WRITING;
  t->task = TASK_RUNNING;
  if (!t->busy) {
    t->busy = 1;
    t->next_busy = g_busy;
    g_busy = t;
    g_nbusy++;
  }
  return SK_OK;
}

static int tcp_flush(TcpSock *t, u32 *ec) {
  return t->wr == WR_CLOSED ? tcp_wr_closed(t, ec) : SK_OK;
}

static void tcp_rd_close(TcpSock *t) {
  if (t->rd_closed) return;
  t->rd_closed = 1;
  shutdown(t->fd, 0 /* SHUT_RD */);
}

static u32 pollables_wait(Pollable **ps, u32 len, u32 *hit);

/* wait for one thing, as a pollable of that kind would: a socket's, or a
   descriptor's being readable */
static void wait_for(u8 kind, int fd, void *of) {
  Pollable p;
  p.kind = kind;
  p.fd = fd;
  p.deadline = 0;
  p.owner = 0;
  p.of = of;
  Pollable *pp = &p;
  u32 hit;
  pollables_wait(&pp, 1, &hit);
}

static void sock_wait(u8 kind, void *of) { wait_for(kind, -1, of); }

/* A read of the host's that may wait -- a terminal's, a pipe's -- waits
   here first while a connection has bytes still to send, so that they go
   meanwhile. */
static void net_wait_read(int fd) {
  if (g_busy) wait_for(POLL_READ, fd, 0);
}

/* wait until the stream can be written, and for how much; or it is closed */
static int tcp_write_ready(TcpSock *t, u64 *permit, u32 *ec) {
  for (;;) {
    sock_wait(POLL_TCP_OUT, t);
    int k = tcp_check(t, permit, ec);
    if (k || *permit) return k;
  }
}

/* All of n bytes written and with the host, as blocking-write-and-flush
   does it -- n is within any permit, being 4096 at the most or what a
   splice was cut to.  The stream's closing is the call's answer while the
   bytes are not written, and nobody's once they are. */
static int tcp_out_all(TcpSock *t, const void *src, u64 n, u32 *ec) {
  u64 permit = 0;
  int k = tcp_write_ready(t, &permit, ec);
  if (!k) k = tcp_out(t, src, n, ec);
  if (k) return k;
  if (tcp_flush(t, ec) == SK_FAILED) return SK_FAILED;
  if (tcp_write_ready(t, &permit, ec) == SK_FAILED) return SK_FAILED;
  return SK_OK;
}

/* One read: what the socket has now, up to len and to what one call moves
   -- nothing, where it has nothing and the call does not wait.  The
   connection's end closes the stream, and so does an error, which is said
   once. */
static int tcp_in(TcpSock *t, u64 len, int block, char **out, u64 *n, u32 *ec) {
  *out = 0;
  *n = 0;
  net_pump();
  if (t->rd_closed) return SK_CLOSED;
  if (!len) {
    if (block) sock_wait(POLL_TCP_IN, t);
    return SK_OK;
  }
  if (len > IO_FILE_MAX) len = IO_FILE_MAX;
  char *buf = malloc((usz)len);
  if (!buf) warmc_trap(TRAP_HEAP_OOM);
  for (;;) {
    if (block) sock_wait(POLL_TCP_IN, t);
    long r = recv(t->fd, buf, (usz)len, N_MSG_DONTWAIT);
    if (r > 0) { *out = buf; *n = (u64)r; return SK_OK; }
    if (!r) { free(buf); tcp_rd_close(t); return SK_CLOSED; }
    int e = h_errno;
    if (e == E_INTR) continue;
    if (e == E_AGAIN) {
      if (block) continue;
      free(buf);
      return SK_OK;
    }
    free(buf);
    tcp_rd_close(t);
    *ec = ERR_NET | net_ec(e);
    return SK_FAILED;
  }
}

/* The output stream's handle is dropped: what it was given and the kernel
   has not taken is not dropped with it, and the call waits for that. */
static void tcp_out_dropped(TcpSock *t) {
  while ((t->wr == WR_WRITING || t->wr == WR_CLOSING) && t->task == TASK_RUNNING)
    sock_wait(POLL_TCP_OUT, t);
  net_pump();
  tcp_observe(t);
}

static u64 p2_create_tcp_socket(WarmInstance *vm, u64 family, u64 ret) {
  ret = result_at(vm, ret, 8, 4);
  if ((u32)family > 1) contract("an ip-address-family that is none");
  if (!g_net_tcp) { net_result(vm, ret, 4, NE_ACCESS); return 0; }
  u8 ec = 0;
  int fd = sock_new((int)family, N_SOCK_STREAM, &ec);
  if (fd < 0) { net_result(vm, ret, 4, ec); return 0; }
  put8(vm, ret, 0);
  put32(vm, ret + 4, warmc_res_lower_own(RT_TCP, (u64)(uptr)tcp_make(fd, (int)family)));
  return 0;
}

static u64 p2_tcp_start_bind(WarmInstance *vm, u64 self, u64 net, u64 tag, u64 a0, u64 a1,
                             u64 a2, u64 a3, wide_arg a4, wide_arg a5, wide_arg a6,
                             wide_arg a7, wide_arg a8, wide_arg a9, wide_arg a10,
                             wide_arg ret_w) {
  u64 ret = result_at(vm, arg32(ret_w), 2, 1);
  u64 v[11] = { a0, a1, a2, a3, arg32(a4), arg32(a5), arg32(a6), arg32(a7), arg32(a8),
                arg32(a9), arg32(a10) };
  Addr a;
  addr_lift(tag, v, &a);
  network_of(net);
  TcpSock *t = tcp_of(self);
  u8 ec = 0;
  if (t->op != OP_NONE) ec = NE_CONFLICT;
  else if (t->bound || t->state != TS_DEFAULT) ec = NE_STATE;
  else if (!addr_unicast(&a) || !addr_family_ok(&a, t->v6)) ec = NE_INVAL;
  else if (!g_net_addrs) ec = NE_ACCESS;
  if (ec) { net_result(vm, ret, 1, ec); return 0; }
  /* a port a server has just left is taken again at once */
  int one = 1;
  setsockopt(t->fd, N_SOL_SOCKET, N_SO_REUSEADDR, &one, sizeof one);
  if (sock_bind(t->fd, &a, &ec) < 0) { net_result(vm, ret, 1, ec); return 0; }
  t->bound = 1;
  t->op = OP_BIND;
  put8(vm, ret, 0);
  return 0;
}

static u64 tcp_finish(WarmInstance *vm, u64 self, u64 ret, u8 op) {
  TcpSock *t = tcp_of(self);
  if (t->op != op) { net_result(vm, ret, 1, NE_NOT_IN_PROGRESS); return 0; }
  t->op = OP_NONE;
  put8(vm, ret, 0);
  return 0;
}

static u64 p2_tcp_finish_bind(WarmInstance *vm, u64 self, u64 ret) {
  ret = result_at(vm, ret, 2, 1);
  return tcp_finish(vm, self, ret, OP_BIND);
}

/* start-connect asks nothing of the host: the address is kept, and connect
   is called when finish-connect or a pollable first looks. */
static u64 p2_tcp_start_connect(WarmInstance *vm, u64 self, u64 net, u64 tag, u64 a0, u64 a1,
                                u64 a2, u64 a3, wide_arg a4, wide_arg a5, wide_arg a6,
                                wide_arg a7, wide_arg a8, wide_arg a9, wide_arg a10,
                                wide_arg ret_w) {
  u64 ret = result_at(vm, arg32(ret_w), 2, 1);
  u64 v[11] = { a0, a1, a2, a3, arg32(a4), arg32(a5), arg32(a6), arg32(a7), arg32(a8),
                arg32(a9), arg32(a10) };
  Addr a;
  addr_lift(tag, v, &a);
  network_of(net);
  TcpSock *t = tcp_of(self);
  u8 ec = 0;
  if (t->op != OP_NONE) ec = NE_CONFLICT;
  else if (t->state != TS_DEFAULT) ec = NE_STATE;
  else if (!addr_unicast(&a) || !addr_remote_ok(&a) || !addr_family_ok(&a, t->v6))
    ec = NE_INVAL;
  if (ec) { net_result(vm, ret, 1, ec); return 0; }
  t->remote = a;
  t->state = TS_CONNECTING;
  t->conn = CN_NEW;
  t->op = OP_CONNECT;
  put8(vm, ret, 0);
  return 0;
}

/* A connect under way, looked at: asked of the host the first time, which
   is never the time it is found done -- but for what the host refuses at
   once -- and done when the socket can be written, with the error the
   socket then holds or none. */
static void tcp_connect_step(TcpSock *t) {
  if (t->state != TS_CONNECTING) return;
  if (t->conn == CN_NEW) {
    if (!g_net_addrs) { tcp_fail(t, NE_ACCESS); return; }
    HostAddr h;
    host_addr(&t->remote, &h);
    if (connect(t->fd, h.b, h.len) < 0) {
      int e = h_errno;
      if (e != E_INPROGRESS && e != E_INTR) { tcp_fail(t, net_ec(e)); return; }
    }
    t->conn = CN_WAIT;
    return;
  }
  if (!fd_now(t->fd, 4)) return;
  int e = 0;
  if (sock_int(t->fd, N_SOL_SOCKET, N_SO_ERROR, &e) < 0) e = h_errno;
  if (e) { tcp_fail(t, net_ec(e)); return; }
  t->state = TS_CONNECTED;
}

static Stream *tcp_stream(TcpSock *t, u8 input) {
  Stream *s = stream_make(t->fd, input, 1, 0, 0, 0);
  s->sock = t;
  t->children++;
  return s;
}

static u64 p2_tcp_finish_connect(WarmInstance *vm, u64 self, u64 ret) {
  ret = result_at(vm, ret, 12, 4);
  TcpSock *t = tcp_of(self);
  if (t->op != OP_CONNECT) { net_result(vm, ret, 4, NE_NOT_IN_PROGRESS); return 0; }
  tcp_connect_step(t);
  if (t->state == TS_CONNECTING) { net_result(vm, ret, 4, NE_WOULD_BLOCK); return 0; }
  t->op = OP_NONE;
  if (t->state == TS_CLOSED) { net_result(vm, ret, 4, t->err); return 0; }
  t->streams = 1;
  put8(vm, ret, 0);
  put32(vm, ret + 4, warmc_res_lower_own(RT_INPUT_STREAM, (u64)(uptr)tcp_stream(t, 1)));
  put32(vm, ret + 8, warmc_res_lower_own(RT_OUTPUT_STREAM, (u64)(uptr)tcp_stream(t, 0)));
  return 0;
}

/* A socket that does not listen after all is one that is no more: the
   host's is given up with the attempt, as wasmtime's is. */
static u64 p2_tcp_start_listen(WarmInstance *vm, u64 self, u64 ret) {
  ret = result_at(vm, ret, 2, 1);
  TcpSock *t = tcp_of(self);
  u8 ec = 0;
  if (t->op != OP_NONE) ec = NE_CONFLICT;
  else if (t->state != TS_DEFAULT || !t->bound) ec = NE_STATE;
  if (ec) { net_result(vm, ret, 1, ec); return 0; }
  if (listen(t->fd, (int)t->backlog) < 0) {
    ec = net_ec(h_errno);
    tcp_fail(t, NE_UNKNOWN);
    net_result(vm, ret, 1, ec);
    return 0;
  }
  t->state = TS_LISTENING;
  t->listener = 1;
  t->op = OP_LISTEN;
  put8(vm, ret, 0);
  return 0;
}

static u64 p2_tcp_finish_listen(WarmInstance *vm, u64 self, u64 ret) {
  ret = result_at(vm, ret, 2, 1);
  return tcp_finish(vm, self, ret, OP_LISTEN);
}

/* Linux hands an error the connection met on its way in to accept; other
   hosts keep it for the socket.  It is the connection's, not the
   listener's: aborted. */
static u8 accept_ec(int e) {
#if !defined(WARMC_DARWIN)
  switch (e) {
    case E_CONNRESET: case E_NETRESET: case E_HOSTUNREACH: case E_HOSTDOWN:
    case E_NETDOWN: case E_NETUNREACH: case E_PROTO: case E_NOPROTOOPT:
    case E_NONET: case E_OPNOTSUPP:
      return NE_ABORTED;
  }
#endif
  return net_ec(e);
}

static u64 p2_tcp_accept(WarmInstance *vm, u64 self, u64 ret) {
  ret = result_at(vm, ret, 16, 4);
  TcpSock *t = tcp_of(self);
  if (!t->listener) { net_result(vm, ret, 4, NE_STATE); return 0; }
  HostAddr h;
  int fd;
  for (;;) {
    u32 n = sizeof h.b;
    for (u32 i = 0; i < sizeof h.b; i++) h.b[i] = 0;
    fd = accept(t->fd, h.b, &n);
    if (fd >= 0) break;
    int e = h_errno;
    if (e == E_INTR) continue;
    net_result(vm, ret, 4, e == E_AGAIN ? NE_WOULD_BLOCK : accept_ec(e));
    return 0;
  }
  sock_nonblock(fd);
  TcpSock *c = tcp_make(fd, t->v6);
  c->state = TS_CONNECTED;
  c->streams = 1;
  c->have_peer = (u8)addr_of_host(&h, &c->peer);
#if defined(WARMC_DARWIN)
  /* what macOS does not hand on from the listener, where it was set */
  int v;
  if (t->opt_rcvbuf) {
    v = (int)t->opt_rcvbuf;
    setsockopt(fd, N_SOL_SOCKET, N_SO_RCVBUF, &v, sizeof v);
  }
  if (t->opt_sndbuf) {
    v = (int)t->opt_sndbuf;
    setsockopt(fd, N_SOL_SOCKET, N_SO_SNDBUF, &v, sizeof v);
  }
  if (t->v6 && t->opt_hops) {
    v = (int)t->opt_hops;
    setsockopt(fd, N_IPPROTO_IPV6, N_IPV6_HOPS, &v, sizeof v);
  }
  if (t->opt_idle) {
    v = (int)t->opt_idle;
    setsockopt(fd, N_IPPROTO_TCP, N_TCP_KEEPIDLE, &v, sizeof v);
  }
#endif
  put8(vm, ret, 0);
  put32(vm, ret + 4, warmc_res_lower_own(RT_TCP, (u64)(uptr)c));
  put32(vm, ret + 8, warmc_res_lower_own(RT_INPUT_STREAM, (u64)(uptr)tcp_stream(c, 1)));
  put32(vm, ret + 12, warmc_res_lower_own(RT_OUTPUT_STREAM, (u64)(uptr)tcp_stream(c, 0)));
  return 0;
}

static u64 p2_tcp_local_address(WarmInstance *vm, u64 self, u64 ret) {
  ret = result_at(vm, ret, 36, 4);
  TcpSock *t = tcp_of(self);
  Addr a;
  if ((t->state == TS_DEFAULT && !t->bound) || t->state == TS_CONNECTING)
    net_result(vm, ret, 4, NE_STATE);
  else if (t->state == TS_CLOSED) net_result(vm, ret, 4, t->err);
  else if (sock_local(t->fd, &a) < 0) net_result(vm, ret, 4, net_ec(h_errno));
  else { put8(vm, ret, 0); addr_lower(vm, ret + 4, &a); }
  return 0;
}

static u64 p2_tcp_remote_address(WarmInstance *vm, u64 self, u64 ret) {
  ret = result_at(vm, ret, 36, 4);
  TcpSock *t = tcp_of(self);
  if (t->state == TS_CLOSED) { net_result(vm, ret, 4, t->err); return 0; }
  if (t->state != TS_CONNECTED) { net_result(vm, ret, 4, NE_STATE); return 0; }
  if (!t->have_peer) {
    if (sock_peer(t->fd, &t->peer) < 0) { net_result(vm, ret, 4, net_ec(h_errno)); return 0; }
    t->have_peer = 1;
  }
  put8(vm, ret, 0);
  addr_lower(vm, ret + 4, &t->peer);
  return 0;
}

static u64 p2_tcp_is_listening(WarmInstance *vm, u64 self) {
  return tcp_of(self)->state == TS_LISTENING;
}

static u64 p2_tcp_address_family(WarmInstance *vm, u64 self) {
  return tcp_of(self)->v6;
}

/* The backlog of a socket that listens is set by listening again, and one
   the host will not have is not supported. */
static u64 p2_tcp_set_backlog(WarmInstance *vm, u64 self, u64 value, u64 ret) {
  ret = result_at(vm, ret, 2, 1);
  TcpSock *t = tcp_of(self);
  if (!value) { net_result(vm, ret, 1, NE_INVAL); return 0; }
  if (value > 0x7fffffffull) value = 0x7fffffffull;
  if (t->state == TS_CLOSED) { net_result(vm, ret, 1, t->err); return 0; }
  if (t->state == TS_CONNECTING || t->state == TS_CONNECTED) {
    net_result(vm, ret, 1, NE_STATE);
    return 0;
  }
  if (t->state == TS_LISTENING && listen(t->fd, (int)value) < 0) {
    net_result(vm, ret, 1, NE_NOTSUP);
    return 0;
  }
  t->backlog = (u32)value;
  put8(vm, ret, 0);
  return 0;
}

/* An option is the host's socket's: there is none to ask while a connect
   is under way, nor after the socket is closed.  0, with the error
   written, where there is not. */
static int tcp_opt(WarmInstance *vm, TcpSock *t, u64 ret, u32 at) {
  if (t->state == TS_CONNECTING) { net_result(vm, ret, at, NE_STATE); return 0; }
  if (t->state == TS_CLOSED) { net_result(vm, ret, at, t->err); return 0; }
  return 1;
}

static u64 p2_tcp_keep_alive_enabled(WarmInstance *vm, u64 self, u64 ret) {
  ret = result_at(vm, ret, 2, 1);
  TcpSock *t = tcp_of(self);
  int v;
  if (!tcp_opt(vm, t, ret, 1)) return 0;
  if (sock_int(t->fd, N_SOL_SOCKET, N_SO_KEEPALIVE, &v) < 0) {
    net_result(vm, ret, 1, net_ec(h_errno));
    return 0;
  }
  put8(vm, ret, 0);
  put8(vm, ret + 1, v != 0);
  return 0;
}

static u64 p2_tcp_set_keep_alive_enabled(WarmInstance *vm, u64 self, u64 value, u64 ret) {
  ret = result_at(vm, ret, 2, 1);
  TcpSock *t = tcp_of(self);
  int v = (u32)value != 0;
  if (!tcp_opt(vm, t, ret, 1)) return 0;
  if (setsockopt(t->fd, N_SOL_SOCKET, N_SO_KEEPALIVE, &v, sizeof v) < 0) {
    net_result(vm, ret, 1, net_ec(h_errno));
    return 0;
  }
  put8(vm, ret, 0);
  return 0;
}

/* The two times of keep-alive are whole seconds to the host */
static u64 tcp_time_get(WarmInstance *vm, u64 self, u64 ret, int name) {
  TcpSock *t = tcp_of(self);
  int v;
  if (!tcp_opt(vm, t, ret, 8)) return 0;
  if (sock_int(t->fd, N_IPPROTO_TCP, name, &v) < 0) {
    net_result(vm, ret, 8, net_ec(h_errno));
    return 0;
  }
  put8(vm, ret, 0);
  put64(vm, ret + 8, (u64)(unsigned)v * 1000000000ull);
  return 0;
}

/* ... from one second to 32767, the least any host allows at the most;
   a part of a second is a second more.  The seconds set, or 0. */
static u64 tcp_time_set(WarmInstance *vm, TcpSock *t, u64 value, u64 ret, int name) {
  const u64 second = 1000000000ull;
  if (!value) { net_result(vm, ret, 1, NE_INVAL); return 0; }
  if (!tcp_opt(vm, t, ret, 1)) return 0;
  if (value > 32767 * second) value = 32767 * second;
  int v = (int)((value + second - 1) / second);
  if (setsockopt(t->fd, N_IPPROTO_TCP, name, &v, sizeof v) < 0) {
    net_result(vm, ret, 1, net_ec(h_errno));
    return 0;
  }
  put8(vm, ret, 0);
  return (u64)v;
}

static u64 p2_tcp_keep_alive_idle_time(WarmInstance *vm, u64 self, u64 ret) {
  ret = result_at(vm, ret, 16, 8);
  return tcp_time_get(vm, self, ret, N_TCP_KEEPIDLE);
}

static u64 p2_tcp_set_keep_alive_idle_time(WarmInstance *vm, u64 self, u64 value, u64 ret) {
  ret = result_at(vm, ret, 2, 1);
  TcpSock *t = tcp_of(self);
  u64 set = tcp_time_set(vm, t, value, ret, N_TCP_KEEPIDLE);
  if (set) t->opt_idle = set;
  return 0;
}

static u64 p2_tcp_keep_alive_interval(WarmInstance *vm, u64 self, u64 ret) {
  ret = result_at(vm, ret, 16, 8);
  return tcp_time_get(vm, self, ret, N_TCP_KEEPINTVL);
}

static u64 p2_tcp_set_keep_alive_interval(WarmInstance *vm, u64 self, u64 value, u64 ret) {
  ret = result_at(vm, ret, 2, 1);
  tcp_time_set(vm, tcp_of(self), value, ret, N_TCP_KEEPINTVL);
  return 0;
}

static u64 p2_tcp_keep_alive_count(WarmInstance *vm, u64 self, u64 ret) {
  ret = result_at(vm, ret, 8, 4);
  TcpSock *t = tcp_of(self);
  int v;
  if (!tcp_opt(vm, t, ret, 4)) return 0;
  if (sock_int(t->fd, N_IPPROTO_TCP, N_TCP_KEEPCNT, &v) < 0) {
    net_result(vm, ret, 4, net_ec(h_errno));
    return 0;
  }
  put8(vm, ret, 0);
  put32(vm, ret + 4, (u32)v);
  return 0;
}

static u64 p2_tcp_set_keep_alive_count(WarmInstance *vm, u64 self, u64 value, u64 ret) {
  ret = result_at(vm, ret, 2, 1);
  TcpSock *t = tcp_of(self);
  u32 n = (u32)value;
  if (!n) { net_result(vm, ret, 1, NE_INVAL); return 0; }
  if (n > 127) n = 127;
  int v = (int)n;
  if (!tcp_opt(vm, t, ret, 1)) return 0;
  if (setsockopt(t->fd, N_IPPROTO_TCP, N_TCP_KEEPCNT, &v, sizeof v) < 0) {
    net_result(vm, ret, 1, net_ec(h_errno));
    return 0;
  }
  put8(vm, ret, 0);
  return 0;
}

static u64 p2_tcp_hop_limit(WarmInstance *vm, u64 self, u64 ret) {
  ret = result_at(vm, ret, 2, 1);
  TcpSock *t = tcp_of(self);
  if (tcp_opt(vm, t, ret, 1)) opt_hops_get(vm, ret, t->fd, t->v6);
  return 0;
}

static u64 p2_tcp_set_hop_limit(WarmInstance *vm, u64 self, u64 value, u64 ret) {
  ret = result_at(vm, ret, 2, 1);
  TcpSock *t = tcp_of(self);
  if (!tcp_opt(vm, t, ret, 1)) return 0;
  int set = opt_hops_set(vm, ret, t->fd, t->v6, value);
  if (set) t->opt_hops = (u32)set;
  return 0;
}

static u64 p2_tcp_receive_buffer_size(WarmInstance *vm, u64 self, u64 ret) {
  ret = result_at(vm, ret, 16, 8);
  TcpSock *t = tcp_of(self);
  if (tcp_opt(vm, t, ret, 8)) opt_buf_get(vm, ret, t->fd, N_SO_RCVBUF);
  return 0;
}

static u64 p2_tcp_set_receive_buffer_size(WarmInstance *vm, u64 self, u64 value, u64 ret) {
  ret = result_at(vm, ret, 2, 1);
  TcpSock *t = tcp_of(self);
  if (!tcp_opt(vm, t, ret, 1)) return 0;
  u64 set = opt_buf_set(vm, ret, t->fd, N_SO_RCVBUF, value);
  if (set) t->opt_rcvbuf = set;
  return 0;
}

static u64 p2_tcp_send_buffer_size(WarmInstance *vm, u64 self, u64 ret) {
  ret = result_at(vm, ret, 16, 8);
  TcpSock *t = tcp_of(self);
  if (tcp_opt(vm, t, ret, 8)) opt_buf_get(vm, ret, t->fd, N_SO_SNDBUF);
  return 0;
}

static u64 p2_tcp_set_send_buffer_size(WarmInstance *vm, u64 self, u64 value, u64 ret) {
  ret = result_at(vm, ret, 2, 1);
  TcpSock *t = tcp_of(self);
  if (!tcp_opt(vm, t, ret, 1)) return 0;
  u64 set = opt_buf_set(vm, ret, t->fd, N_SO_SNDBUF, value);
  if (set) t->opt_sndbuf = set;
  return 0;
}

static u64 p2_tcp_subscribe(WarmInstance *vm, u64 self) {
  TcpSock *t = tcp_of(self);
  return pollable_new(POLL_TCP, -1, 0, &t->children, t);
}

/* shutdown is of the streams, and a socket that never had any has nothing
   to shut.  The receiving side is closed at once.  The sending side is
   closed at once where nothing is under way, and when the write under way
   is done where one is; said twice it is said once. */
static u64 p2_tcp_shutdown(WarmInstance *vm, u64 self, u64 how, u64 ret) {
  ret = result_at(vm, ret, 2, 1);
  TcpSock *t = tcp_of(self);
  if ((u32)how > 2) contract("a shutdown-type that is none");
  if (!t->streams) { net_result(vm, ret, 1, NE_STATE); return 0; }
  if (how != 1) tcp_rd_close(t);
  if (how != 0) {
    if (t->wr == WR_READY) {
      t->wr = WR_CLOSED;
      shutdown(t->fd, 1 /* SHUT_WR */);
    } else if (t->wr == WR_WRITING) {
      t->wr = WR_CLOSING;
      if (t->task == TASK_DONE) shutdown(t->fd, 1);
    }
  }
  put8(vm, ret, 0);
  return 0;
}

static u64 p2_drop_tcp(WarmInstance *vm, u64 h) {
  TcpSock *live = tcp_of(h);
  if (live->children) contract("a socket dropped while a stream or a pollable of it is alive");
  u32 owned = 0;
  TcpSock *t = (TcpSock *)(uptr)warmc_res_drop(RT_TCP, (u32)h, &owned);
  /* (it is not among the sockets with bytes to send: its output stream is
     gone, and went when they had) */
  if (t->fd >= 0) {
    /* A connection's two directions end before the socket does, receiving
       first, as wasmtime's two streams end theirs when they go with the
       socket.  It is what the peer is told that differs: with bytes here
       that were never read, a close alone resets the connection on macOS,
       and on Linux resets it without having said that the sending is over. */
    if (t->streams) {
      tcp_rd_close(t);
      if (t->wr != WR_CLOSED) shutdown(t->fd, 1 /* SHUT_WR */);
    }
    close(t->fd);
  }
  free(t->pend);
  free(t);
  return 0;
}

/* ---- wasi:sockets/udp */

struct UdpSock {
  int fd;
  u8 v6;
  u8 op;          /* OP_NONE or OP_BIND */
  u8 bound;
  u8 connected;
  u32 children;   /* its pollables */
  u32 streams;    /* its datagram streams */
  Addr peer;
};

typedef struct {
  UdpSock *s;
  u8 filtered;    /* the socket was connected when the stream was made ... */
  Addr from;      /* ... to here, and a datagram from elsewhere is none */
  u32 children;
} UdpIn;

/* A datagram the kernel had no room for is kept, one, and sent when it
   has: it counted as sent when it was given.  What comes of it, where it
   fails, is the next datagram's answer. */
typedef struct {
  UdpSock *s;
  u64 permit;
  u32 children;
  u8 pending;
  u8 failed;      /* the kept datagram's sending failed ... */
  u8 code;        /* ... with this */
  u8 to_peer;
  Addr to;
  char *pend;
  u32 pend_len;
} UdpOut;

#define UDP_DATAGRAMS 16
#define UDP_DATAGRAM_MAX 65535

static UdpSock *udp_of(u64 h) {
  UdpSock *u = (UdpSock *)(uptr)warmc_res_lift_borrow(RT_UDP, (u32)h);
  warmc_res_release(RT_UDP, (u32)h);
  return u;
}

static u64 p2_create_udp_socket(WarmInstance *vm, u64 family, u64 ret) {
  ret = result_at(vm, ret, 8, 4);
  if ((u32)family > 1) contract("an ip-address-family that is none");
  if (!g_net_udp) { net_result(vm, ret, 4, NE_ACCESS); return 0; }
  u8 ec = 0;
  int fd = sock_new((int)family, N_SOCK_DGRAM, &ec);
  if (fd < 0) { net_result(vm, ret, 4, ec); return 0; }
  UdpSock *u = malloc(sizeof *u);
  if (!u) warmc_trap(TRAP_HEAP_OOM);
  for (u32 i = 0; i < sizeof *u; i++) ((u8 *)u)[i] = 0;
  u->fd = fd;
  u->v6 = (u8)family;
  put8(vm, ret, 0);
  put32(vm, ret + 4, warmc_res_lower_own(RT_UDP, (u64)(uptr)u));
  return 0;
}

static u64 p2_udp_start_bind(WarmInstance *vm, u64 self, u64 net, u64 tag, u64 a0, u64 a1,
                             u64 a2, u64 a3, wide_arg a4, wide_arg a5, wide_arg a6,
                             wide_arg a7, wide_arg a8, wide_arg a9, wide_arg a10,
                             wide_arg ret_w) {
  u64 ret = result_at(vm, arg32(ret_w), 2, 1);
  u64 v[11] = { a0, a1, a2, a3, arg32(a4), arg32(a5), arg32(a6), arg32(a7), arg32(a8),
                arg32(a9), arg32(a10) };
  Addr a;
  addr_lift(tag, v, &a);
  network_of(net);
  UdpSock *u = udp_of(self);
  u8 ec = 0;
  if (u->op != OP_NONE) ec = NE_CONFLICT;
  else if (u->bound) ec = NE_STATE;
  else if (!addr_family_ok(&a, u->v6)) ec = NE_INVAL;
  else if (!g_net_addrs) ec = NE_ACCESS;
  if (ec) { net_result(vm, ret, 1, ec); return 0; }
  if (sock_bind(u->fd, &a, &ec) < 0) { net_result(vm, ret, 1, ec); return 0; }
  u->bound = 1;
  u->op = OP_BIND;
  put8(vm, ret, 0);
  return 0;
}

static u64 p2_udp_finish_bind(WarmInstance *vm, u64 self, u64 ret) {
  ret = result_at(vm, ret, 2, 1);
  UdpSock *u = udp_of(self);
  if (u->op != OP_BIND) { net_result(vm, ret, 1, NE_NOT_IN_PROGRESS); return 0; }
  u->op = OP_NONE;
  put8(vm, ret, 0);
  return 0;
}

/* whom the socket is connected to, as the host says it is */
static void udp_peer(UdpSock *u) {
  Addr a;
  u->connected = 0;
  if (sock_peer(u->fd, &a) < 0) return;
  u->peer = a;
  u->connected = 1;
}

static int udp_disconnect(UdpSock *u) {
  u8 none[128];
  for (u32 i = 0; i < sizeof none; i++) none[i] = 0;
  int r = connect(u->fd, none, sizeof none);
#if defined(WARMC_DARWIN)
  /* macOS says the address is no address, having taken it for the
     request to forget the old one that it is */
  if (r < 0 && (h_errno == E_INVAL || h_errno == E_AFNOSUPPORT)) r = 0;
#endif
  return r;
}

/* The socket's two streams, to one peer or to any.  The pair before it
   must be gone: a socket has one at a time. */
static u64 p2_udp_stream(WarmInstance *vm, u64 self, u64 some, u64 tag, u64 a0, u64 a1,
                         u64 a2, u64 a3, wide_arg a4, wide_arg a5, wide_arg a6, wide_arg a7,
                         wide_arg a8, wide_arg a9, wide_arg a10, wide_arg ret_w) {
  u64 ret = result_at(vm, arg32(ret_w), 12, 4);
  u64 v[11] = { a0, a1, a2, a3, arg32(a4), arg32(a5), arg32(a6), arg32(a7), arg32(a8),
                arg32(a9), arg32(a10) };
  Addr a;
  if ((u32)some > 1) contract("an option that is neither some nor none");
  if (some) addr_lift(tag, v, &a);
  UdpSock *u = udp_of(self);
  if (u->streams) contract("a socket's streams asked for while its last are alive");
  if (!u->bound) { net_result(vm, ret, 4, NE_STATE); return 0; }
  if (some) {
    if (!addr_family_ok(&a, u->v6) || !addr_remote_ok(&a)) {
      net_result(vm, ret, 4, NE_INVAL);
      return 0;
    }
    HostAddr h;
    host_addr(&a, &h);
    int r = connect(u->fd, h.b, h.len), e = r < 0 ? h_errno : 0;
#if !defined(WARMC_DARWIN)
    /* Linux keeps the route of the peer before: forgotten, and again */
    if (e == E_INVAL) {
      udp_disconnect(u);
      r = connect(u->fd, h.b, h.len);
      e = r < 0 ? h_errno : 0;
    }
#endif
    if (e == E_INPROGRESS) e = 0;
    udp_peer(u);
    if (e) { net_result(vm, ret, 4, net_ec(e)); return 0; }
  } else if (u->connected) {
    int r = udp_disconnect(u), e = r < 0 ? h_errno : 0;
    udp_peer(u);
    if (e) { net_result(vm, ret, 4, net_ec(e)); return 0; }
  }
  UdpIn *in = malloc(sizeof *in);
  UdpOut *out = malloc(sizeof *out);
  if (!in || !out) warmc_trap(TRAP_HEAP_OOM);
  for (u32 i = 0; i < sizeof *in; i++) ((u8 *)in)[i] = 0;
  for (u32 i = 0; i < sizeof *out; i++) ((u8 *)out)[i] = 0;
  in->s = out->s = u;
  in->filtered = u->connected;
  in->from = u->peer;
  u->streams = 2;
  put8(vm, ret, 0);
  put32(vm, ret + 4, warmc_res_lower_own(RT_UDP_IN, (u64)(uptr)in));
  put32(vm, ret + 8, warmc_res_lower_own(RT_UDP_OUT, (u64)(uptr)out));
  return 0;
}

static u64 p2_udp_local_address(WarmInstance *vm, u64 self, u64 ret) {
  ret = result_at(vm, ret, 36, 4);
  UdpSock *u = udp_of(self);
  Addr a;
  if (!u->bound) net_result(vm, ret, 4, NE_STATE);
  else if (sock_local(u->fd, &a) < 0) net_result(vm, ret, 4, net_ec(h_errno));
  else { put8(vm, ret, 0); addr_lower(vm, ret + 4, &a); }
  return 0;
}

static u64 p2_udp_remote_address(WarmInstance *vm, u64 self, u64 ret) {
  ret = result_at(vm, ret, 36, 4);
  UdpSock *u = udp_of(self);
  if (!u->connected) { net_result(vm, ret, 4, NE_STATE); return 0; }
  put8(vm, ret, 0);
  addr_lower(vm, ret + 4, &u->peer);
  return 0;
}

static u64 p2_udp_address_family(WarmInstance *vm, u64 self) {
  return udp_of(self)->v6;
}

static u64 p2_udp_hop_limit(WarmInstance *vm, u64 self, u64 ret) {
  ret = result_at(vm, ret, 2, 1);
  UdpSock *u = udp_of(self);
  opt_hops_get(vm, ret, u->fd, u->v6);
  return 0;
}

static u64 p2_udp_set_hop_limit(WarmInstance *vm, u64 self, u64 value, u64 ret) {
  ret = result_at(vm, ret, 2, 1);
  UdpSock *u = udp_of(self);
  opt_hops_set(vm, ret, u->fd, u->v6, value);
  return 0;
}

static u64 p2_udp_receive_buffer_size(WarmInstance *vm, u64 self, u64 ret) {
  ret = result_at(vm, ret, 16, 8);
  opt_buf_get(vm, ret, udp_of(self)->fd, N_SO_RCVBUF);
  return 0;
}

static u64 p2_udp_set_receive_buffer_size(WarmInstance *vm, u64 self, u64 value, u64 ret) {
  ret = result_at(vm, ret, 2, 1);
  opt_buf_set(vm, ret, udp_of(self)->fd, N_SO_RCVBUF, value);
  return 0;
}

static u64 p2_udp_send_buffer_size(WarmInstance *vm, u64 self, u64 ret) {
  ret = result_at(vm, ret, 16, 8);
  opt_buf_get(vm, ret, udp_of(self)->fd, N_SO_SNDBUF);
  return 0;
}

static u64 p2_udp_set_send_buffer_size(WarmInstance *vm, u64 self, u64 value, u64 ret) {
  ret = result_at(vm, ret, 2, 1);
  opt_buf_set(vm, ret, udp_of(self)->fd, N_SO_SNDBUF, value);
  return 0;
}

/* a datagram socket has nothing to wait for that its streams do not */
static u64 p2_udp_subscribe(WarmInstance *vm, u64 self) {
  UdpSock *u = udp_of(self);
  return pollable_new(POLL_NOW, -1, 0, &u->children, u);
}

static u64 p2_drop_udp(WarmInstance *vm, u64 h) {
  UdpSock *live = udp_of(h);
  if (live->children || live->streams)
    contract("a socket dropped while a stream or a pollable of it is alive");
  u32 owned = 0;
  UdpSock *u = (UdpSock *)(uptr)warmc_res_drop(RT_UDP, (u32)h, &owned);
  close(u->fd);
  free(u);
  return 0;
}

static UdpIn *udp_in_of(u64 h) {
  UdpIn *in = (UdpIn *)(uptr)warmc_res_lift_borrow(RT_UDP_IN, (u32)h);
  warmc_res_release(RT_UDP_IN, (u32)h);
  return in;
}

static UdpOut *udp_out_of(u64 h) {
  UdpOut *o = (UdpOut *)(uptr)warmc_res_lift_borrow(RT_UDP_OUT, (u32)h);
  warmc_res_release(RT_UDP_OUT, (u32)h);
  return o;
}

/* The datagrams the socket has now, sixteen at the most and no more than
   one call moves: none is no error.  One that is not from the peer the
   stream is of is dropped unseen.  An error after a
   datagram was taken is not said: the datagrams are. */
static u64 p2_udp_receive(WarmInstance *vm, u64 self, u64 max, u64 ret) {
  ret = result_at(vm, ret, 12, 4);
  UdpIn *in = udp_in_of(self);
  static u8 buf[UDP_DATAGRAM_MAX];
  struct { u8 *data; u32 n; Addr from; } got[UDP_DATAGRAMS];
  u32 n = 0;
  u64 sum = 0;
  if (max > UDP_DATAGRAMS) max = UDP_DATAGRAMS;
  while (n < max && sum < IO_FILE_MAX) {
    HostAddr h;
    u32 hn = sizeof h.b;
    for (u32 i = 0; i < sizeof h.b; i++) h.b[i] = 0;
    long r = recvfrom(in->s->fd, buf, sizeof buf, N_MSG_DONTWAIT, h.b, &hn);
    if (r < 0) {
      int e = h_errno;
      if (e == E_INTR) continue;
      if (e == E_AGAIN || n) break;
      net_result(vm, ret, 4, net_ec(e));
      return 0;
    }
    Addr from;
    if (!addr_of_host(&h, &from)) continue;
    if (in->filtered && !addr_same(&in->from, &from)) continue;
    got[n].data = malloc(r ? (usz)r : 1);
    if (!got[n].data) warmc_trap(TRAP_HEAP_OOM);
    for (long i = 0; i < r; i++) got[n].data[i] = buf[i];
    got[n].n = (u32)r;
    got[n].from = from;
    n++;
    sum += 1 + (u64)r;
  }
  /* the list, and then what each of its datagrams holds, in its order */
  u64 list = guest_alloc(vm, 4, n * 40);
  for (u32 i = 0; i < n; i++) {
    put32(vm, list + (u64)i * 40, (u32)put_bytes(vm, got[i].data, got[i].n));
    put32(vm, list + (u64)i * 40 + 4, got[i].n);
    addr_lower(vm, list + (u64)i * 40 + 8, &got[i].from);
    free(got[i].data);
  }
  put8(vm, ret, 0);
  put32(vm, ret + 4, (u32)list);
  put32(vm, ret + 8, n);
  return 0;
}

static u64 p2_udp_in_subscribe(WarmInstance *vm, u64 self) {
  UdpIn *in = udp_in_of(self);
  return pollable_new(POLL_UDP_IN, in->s->fd, 0, &in->children, in);
}

static u64 p2_drop_udp_in(WarmInstance *vm, u64 h) {
  UdpIn *live = udp_in_of(h);
  if (live->children) contract("a datagram stream dropped while a pollable of it is alive");
  u32 owned = 0;
  UdpIn *in = (UdpIn *)(uptr)warmc_res_drop(RT_UDP_IN, (u32)h, &owned);
  in->s->streams--;
  free(in);
  return 0;
}

/* One datagram to the host.  0 where it went or was kept to go, with *kept
   saying which; else -1 and the error-code. */
static int udp_send_one(UdpOut *o, const void *data, u32 n, int to_peer, const Addr *to,
                        int *kept, u8 *ec) {
  *kept = 0;
  for (;;) {
    long r;
    if (to_peer) {
      r = send(o->s->fd, data, n, N_MSG_DONTWAIT);
    } else {
      HostAddr h;
      host_addr(to, &h);
      r = sendto(o->s->fd, data, n, N_MSG_DONTWAIT, h.b, h.len);
    }
    if (r >= 0) return 0;
    int e = h_errno;
    if (e == E_INTR) continue;
    if (e != E_AGAIN) { *ec = net_ec(e); return -1; }
    *kept = 1;
    return 0;
  }
}

/* the datagram that was kept, tried again */
static void udp_out_step(UdpOut *o) {
  if (!o->pending) return;
  int kept = 0;
  u8 ec = 0;
  if (udp_send_one(o, o->pend, o->pend_len, o->to_peer, &o->to, &kept, &ec) < 0) {
    o->failed = 1;
    o->code = ec;
  } else if (kept) {
    return;
  }
  free(o->pend);
  o->pend = 0;
  o->pending = 0;
}

static u64 p2_udp_check_send(WarmInstance *vm, u64 self, u64 ret) {
  ret = result_at(vm, ret, 16, 8);
  UdpOut *o = udp_out_of(self);
  udp_out_step(o);
  o->permit = o->pending ? 0 : UDP_DATAGRAMS;
  put8(vm, ret, 0);
  put64(vm, ret + 8, o->permit);
  return 0;
}

/* Datagrams, each to where it says or to the socket's peer; as many as
   were sent is the answer, and an error only where none was. */
static u64 p2_udp_send(WarmInstance *vm, u64 self, u64 ptr, u64 len, u64 ret) {
  ret = result_at(vm, ret, 16, 8);
  UdpOut *o = udp_out_of(self);
  ptr &= 0xffffffffu;
  len &= 0xffffffffu;
  if (!ok(vm, ptr, len * 44)) warmc_trap(TRAP_MEM_OOB);
  if (len && (ptr & 3)) contract("a list's pointer that is not aligned");
  /* the list is lifted whole before any of it is sent */
  for (u64 i = 0; i < len; i++) {
    const u8 *m = (const u8 *)vm->mem_base + ptr + i * 44;
    u32 dp, dn;
    __builtin_memcpy(&dp, m, 4);
    __builtin_memcpy(&dn, m + 4, 4);
    if (!ok(vm, dp, dn)) warmc_trap(TRAP_MEM_OOB);
    if (m[8] > 1) contract("an option that is neither some nor none");
    if (m[8] && m[12] > 1) contract("an ip-socket-address that is of neither family");
  }
  if (!len) { put8(vm, ret, 0); put64(vm, ret + 8, 0); return 0; }
  if (len > o->permit) contract("more datagrams than check-send permits");
  o->permit = 0;

  UdpSock *u = o->s;
  u64 count = 0;
  for (u64 i = 0; i < len; i++) {
    const u8 *m = (const u8 *)vm->mem_base + ptr + i * 44;
    u32 dp, dn;
    __builtin_memcpy(&dp, m, 4);
    __builtin_memcpy(&dn, m + 4, 4);
    u8 ec = 0;
    int bad = 0, kept = 0, to_peer = 0;
    Addr to = u->peer;
    udp_out_step(o);
    if (o->pending) break;
    if (o->failed) {
      /* what came of the datagram kept before is this one's answer */
      o->failed = 0;
      ec = o->code;
      bad = 1;
    } else {
      if (m[8]) {
        addr_lift_mem(vm, ptr + i * 44 + 12, &to);
        if (!addr_remote_ok(&to) || !addr_family_ok(&to, u->v6) ||
            (u->connected && !addr_same(&u->peer, &to))) {
          ec = NE_INVAL;
          bad = 1;
        }
      } else if (!u->connected) {
        ec = NE_INVAL;
        bad = 1;
      }
      if (!bad) {
        to_peer = u->connected && addr_same(&u->peer, &to);
        bad = udp_send_one(o, vm->mem_base + dp, dn, to_peer, &to, &kept, &ec) < 0;
      }
    }
    if (bad) {
      if (count) break;
      net_result(vm, ret, 8, ec);
      return 0;
    }
    if (kept) {
      o->pend = malloc(dn ? dn : 1);
      if (!o->pend) warmc_trap(TRAP_HEAP_OOM);
      for (u32 k = 0; k < dn; k++) o->pend[k] = vm->mem_base[dp + k];
      o->pend_len = dn;
      o->to_peer = (u8)to_peer;
      o->to = to;
      o->pending = 1;
    }
    count++;
  }
  put8(vm, ret, 0);
  put64(vm, ret + 8, count);
  return 0;
}

static u64 p2_udp_out_subscribe(WarmInstance *vm, u64 self) {
  UdpOut *o = udp_out_of(self);
  return pollable_new(POLL_UDP_OUT, o->s->fd, 0, &o->children, o);
}

/* a datagram that counted as sent is sent before its stream is gone */
static u64 p2_drop_udp_out(WarmInstance *vm, u64 h) {
  UdpOut *live = udp_out_of(h);
  if (live->children) contract("a datagram stream dropped while a pollable of it is alive");
  u32 owned = 0;
  UdpOut *o = (UdpOut *)(uptr)warmc_res_drop(RT_UDP_OUT, (u32)h, &owned);
  while (o->pending) sock_wait(POLL_UDP_OUT, o);
  o->s->streams--;
  free(o);
  return 0;
}

/* ---- wasi:sockets/ip-name-lookup

   What a name is, rt/wasip2name.inc says.  An address answers itself.  A
   domain's name is looked up when it is asked for, by the system's resolver
   where there is one (macOS) and by this host's own where there is not
   (rt/wasip2dns.inc): the stream that comes back is ready, with every
   address or with the failure. */

#if defined(WARMC_DARWIN)
typedef struct HAddrInfo {
  int flags, family, socktype, protocol;
  u32 addrlen;
  char *canonname;
  u8 *addr;
  struct HAddrInfo *next;
} HAddrInfo;
extern int getaddrinfo(const char *, const char *, const HAddrInfo *, HAddrInfo **);
extern void freeaddrinfo(HAddrInfo *);

/* The system's resolver, asked as wasmtime asks it: for stream sockets'
   addresses of either family, in the order it gives them. */
static void lookup_host(const char *name, Resolve *r) {
  HAddrInfo hints, *res = 0;
  for (u32 i = 0; i < sizeof hints; i++) ((u8 *)&hints)[i] = 0;
  hints.socktype = N_SOCK_STREAM;
  if (getaddrinfo(name, 0, &hints, &res) != 0) { r->err = NE_UNRESOLVABLE; return; }
  for (HAddrInfo *ai = res; ai; ai = ai->next) {
    if (ai->family == N_AF_INET && ai->addrlen >= 8) resolve_found(r, 0, ai->addr + 4);
    else if (ai->family == N_AF_INET6 && ai->addrlen >= 24) resolve_found(r, 1, ai->addr + 8);
  }
  freeaddrinfo(res);
}
#else
#include "wasip2dns.inc"
#endif

static void lift_string(WarmInstance *vm, u64 p, u64 n);

static u64 p2_resolve_addresses(WarmInstance *vm, u64 net, u64 p, u64 n, u64 ret) {
  ret = result_at(vm, ret, 8, 4);
  lift_string(vm, p, n);
  network_of(net);
  p &= 0xffffffffu;
  n &= 0xffffffffu;
  if (!g_net_lookup) { net_result(vm, ret, 4, NE_PERM_RESOLVER); return 0; }
  IpAddr ip;
  u32 dn = 0;
  char *dom = malloc((usz)n + 1);
  Resolve *r = malloc(sizeof *r);
  if (!dom || !r) warmc_trap(TRAP_HEAP_OOM);
  for (u32 i = 0; i < sizeof ip; i++) ((u8 *)&ip)[i] = 0;
  for (u32 i = 0; i < sizeof *r; i++) ((u8 *)r)[i] = 0;
  int kind = name_class((const u8 *)vm->mem_base + p, (u32)n, &ip, dom, &dn);
  if (kind == NAME_NONE) {
    free(dom);
    free(r);
    net_result(vm, ret, 4, NE_INVAL);
    return 0;
  }
  if (kind == NAME_IP) resolve_add(r, &ip);
  else lookup_host(dom, r);
  free(dom);
  put8(vm, ret, 0);
  put32(vm, ret + 4, warmc_res_lower_own(RT_RESOLVE, (u64)(uptr)r));
  return 0;
}

static Resolve *resolve_of(u64 h) {
  Resolve *r = (Resolve *)(uptr)warmc_res_lift_borrow(RT_RESOLVE, (u32)h);
  warmc_res_release(RT_RESOLVE, (u32)h);
  return r;
}

/* the next address, none after the last, or the failure the lookup was */
static u64 p2_resolve_next(WarmInstance *vm, u64 self, u64 ret) {
  ret = result_at(vm, ret, 22, 2);
  Resolve *r = resolve_of(self);
  if (r->err) { net_result(vm, ret, 2, r->err); return 0; }
  put8(vm, ret, 0);
  if (r->next == r->n) { put8(vm, ret + 2, 0); return 0; }
  const IpAddr *a = &r->a[r->next++];
  put8(vm, ret + 2, 1);
  put8(vm, ret + 4, a->v6);
  if (!a->v6) {
    for (int i = 0; i < 4; i++) put8(vm, ret + 6 + (u64)i, a->ip[i]);
    return 0;
  }
  for (int i = 0; i < 8; i++)
    put16(vm, ret + 6 + 2 * (u64)i, (u16)((a->ip[2 * i] << 8) | a->ip[2 * i + 1]));
  return 0;
}

static u64 p2_resolve_subscribe(WarmInstance *vm, u64 self) {
  Resolve *r = resolve_of(self);
  return pollable_new(POLL_NOW, -1, 0, &r->children, r);
}

static u64 p2_drop_resolve(WarmInstance *vm, u64 h) {
  Resolve *live = resolve_of(h);
  if (live->children) contract("a lookup dropped while a pollable of it is alive");
  u32 owned = 0;
  Resolve *r = (Resolve *)(uptr)warmc_res_drop(RT_RESOLVE, (u32)h, &owned);
  free(r->a);
  free(r);
  return 0;
}
