/* The resolver of the Linux WASI 0.2 host (rt/wasip2dns.inc) and what a name
   is to it (rt/wasip2name.inc), built for the machine the tests run on, with
   the sanitizers, and put before files, a clock and name servers that this
   program makes up.  Nothing waits and nothing is sent.

   The row (test/run_dns.py) writes the inputs and reads what is said of the
   ones it has a name for.  Looked for in every input: a read or a write out
   of bounds or of nothing (the sanitizers'), memory, a socket or a file not
   given back, a question that is none a server could read, an address of no
   family.  An answer over TCP is in a block of exactly its length, so a
   record read past the message's end is a read past the block's.

     dns_test BATCH

   BATCH is inputs one after another: the length of a name for it (2 bytes,
   the low one first), the name, the input's length (4 bytes), the input.
   An input with a name is said what came of: the questions in the order
   they were sent -- server, zone, transport, type, name -- the seconds the
   lookup took by the clock made up, and the addresses.

   An input is 8 bytes and four texts, then what the servers do:

     0, 1   the length of the name asked about, and 256 more where bit 0 is set
     2, 3   half the length of /etc/resolv.conf, and of /etc/hosts
     4      the length of the machine's own name
     5..7   0xff where there is no resolv.conf, no hosts file, no name

   What the servers do is bytes taken one at a time, each by the next call
   that has a choice to make (nought where they have run out): a socket that
   cannot be made (0xfe), a connect that is refused (0xfd), a datagram that
   is not sent (0xfb), a stream that takes a write in part, and for a
   socket that is waited on for an answer a byte whose low three bits say
   what comes: 0 nothing until the time is up, 1 an interrupted wait, 2 a
   receive that fails, 3 bytes as they are in the input, 4 to 7 the question
   said back with a header and records from the input.  0x40 in it cuts the
   message to a length that follows; 0xe0 gives a stream a length other
   than the message's.

   With -DDNS_TEST_LIBFUZZER there is no main: LLVMFuzzerTestOneInput is for
   a fuzzer to call (clang -fsanitize=fuzzer,address,undefined -Irt), and
   `python3 test/run_dns.py --batch FILE` writes the row's inputs, which
   are a corpus to start it from. */
#define _POSIX_C_SOURCE 200809L
#include <stdint.h>
#include <stddef.h>
#include <stdlib.h>
#include <string.h>
#include <stdio.h>
#include <signal.h>
#include <unistd.h>
typedef uint8_t u8; typedef uint16_t u16; typedef uint32_t u32; typedef uint64_t u64;
typedef int32_t i32; typedef size_t usz;

#define DIE(what) do { fprintf(stderr, "dns_test: %s (line %d)\n", what, __LINE__); abort(); } while (0)

/* which input it was, said where the program is stopped: by a DIE here or
   by a sanitizer, which the row has abort too */
static unsigned long long st_inputs;
static void stopped(int sig) {
  char b[64];
  int n = snprintf(b, sizeof b, "dns_test: stopped in input %llu\n", st_inputs);
  (void)sig;
  if (n > 0 && write(2, b, (size_t)n) < 0) {}
  _exit(134);
}

static const u8 *fz_in; static usz fz_n, fz_at;
static u8 fz_next(void) { return fz_at < fz_n ? fz_in[fz_at++] : 0; }

static long fz_live;            /* blocks not yet given back */
static void *fz_malloc(usz n) {
  if (n > (64u << 20)) DIE("a block of more than 64 MiB");
  void *p = malloc(n);
  if (!p) abort();
  memset(p, 0xa5, n);
  fz_live++;
  return p;
}
static void fz_free(void *p) { if (p) fz_live--; free(p); }

/* what the resolver has of the host it is part of */
static int fz_errno;
#define h_errno fz_errno
#define E_INTR 4
#define E_AGAIN 11
#define E_INPROGRESS 115
#define N_SOCK_STREAM 1
#define N_SOCK_DGRAM 2
#define N_SOL_SOCKET 1
#define N_SO_ERROR 4
#define N_MSG_DONTWAIT 0x40
#define NE_UNRESOLVABLE 18
#define TRAP_HEAP_OOM 1
static void warmc_trap(int c) { (void)c; DIE("a trap"); }
typedef struct { int fd; short ev; short rev; } HPollFd;
typedef struct { u8 v6; u16 port; u32 flow, scope; u8 ip[16]; } Addr;
typedef struct { u8 b[128]; u32 len; } HostAddr;
static usz cstrlen(const char *s) { return strlen(s); }
static void host_addr(const Addr *a, HostAddr *h) {
  memset(h, 0, sizeof *h);
  h->len = a->v6 ? 28 : 16;
  h->b[0] = a->v6;
  memcpy(h->b + 1, a->ip, 16);
  memcpy(h->b + 17, &a->scope, 4);
  h->b[21] = (u8)(a->port >> 8);
  h->b[22] = (u8)a->port;
}

static u64 fz_clock;
static u64 warmc_rt_nanos(int w) { (void)w; return fz_clock += 1000; }
static u16 fz_id;
static void warmc_rt_random(void *p, usz n) {
  fz_id = (u16)(fz_id * 40503u + 12345u);
  memcpy(p, &fz_id, n < 2 ? n : 2);
}

/* what is said of an input that has a name */
static char fz_said[8192];
static usz fz_said_n;
static int fz_saying;
static void say(const char *s) {
  usz n = strlen(s);
  if (!fz_saying || fz_said_n + n >= sizeof fz_said) return;
  memcpy(fz_said + fz_said_n, s, n + 1);
  fz_said_n += n;
}
static void say_ip(int v6, const u8 *ip) {
  char b[64];
  usz k = 0;
  if (!v6) k = (usz)snprintf(b, sizeof b, "%u.%u.%u.%u", ip[0], ip[1], ip[2], ip[3]);
  else for (int i = 0; i < 16; i += 2) k += (usz)snprintf(b + k, sizeof b - k, i ? ":%x" : "%x", ip[i] << 8 | ip[i + 1]);
  say(b);
}

static u64 st_questions, st_tcp, st_found, st_addresses;

/* the files, and the machine's name */
static const u8 *fz_file[2]; static usz fz_file_n[2]; static int fz_file_there[2], fz_file_open[2];
static const u8 *fz_own; static usz fz_own_n; static int fz_own_there;
int fz_openat(int d, const char *path, int fl, ...) {
  (void)d; (void)fl;
  int k = !strcmp(path, "/etc/resolv.conf") ? 0 : !strcmp(path, "/etc/hosts") ? 1 : -1;
  if (k < 0) DIE("a file opened that is neither");
  if (!fz_file_there[k]) return -1;
  if (fz_file_open[k]) DIE("a file opened twice");
  fz_file_open[k] = 1;
  return 100 + k;
}
long fz_pread(int fd, void *buf, usz n, long long at) {
  int k = fd - 100;
  if (k < 0 || k > 1 || !fz_file_open[k]) DIE("a read of no file");
  if (at < 0 || (usz)at > fz_file_n[k]) DIE("a read past the file");
  usz left = fz_file_n[k] - (usz)at;
  if (n > left) n = left;
  if (n > 7) n = 1 + n / 3;          /* a read gives what it likes */
  memcpy(buf, fz_file[k] + at, n);
  return (long)n;
}
/* two interfaces: lo, and one whose name is as long as a name may be */
unsigned int fz_if_nametoindex(const char *name) {
  if (strlen(name) >= 16) DIE("an interface's name of 16 or more");
  return !strcmp(name, "lo") ? 1 : !strcmp(name, "abcdefghijklmno") ? 7 : 0;
}
int fz_gethostname(char *buf, usz n) {
  if (!fz_own_there || !n) return -1;
  usz k = fz_own_n < n - 1 ? fz_own_n : n - 1;
  memcpy(buf, fz_own, k);
  for (usz i = 0; i < k; i++) if (!buf[i]) { k = i; break; }
  buf[k] = 0;
  return 0;
}

/* the sockets */
#define SOCKS 6
typedef struct {
  int open, kind, connected, asked;
  u8 peer[23];
  u8 out[2 + 700]; usz outn;       /* what was sent */
  u8 *in; usz inn, inat;           /* what there is to receive */
  int have, err;
} Sock;
static Sock fz_sock[SOCKS];
static Sock *sock_at(int fd) {
  if (fd < 200 || fd >= 200 + SOCKS || !fz_sock[fd - 200].open) DIE("no such socket");
  return &fz_sock[fd - 200];
}
static int sock_new(int v6, int kind, u8 *ec) {
  (void)v6;
  if (kind != N_SOCK_STREAM && kind != N_SOCK_DGRAM) DIE("a socket of no kind");
  if (fz_next() == 0xfe) { *ec = 1; return -1; }
  for (int i = 0; i < SOCKS; i++)
    if (!fz_sock[i].open) {
      memset(&fz_sock[i], 0, sizeof fz_sock[i]);
      fz_sock[i].open = 1;
      fz_sock[i].kind = kind;
      return 200 + i;
    }
  DIE("more sockets open at once than a lookup has use for");
}
int fz_close(int fd) {
  if (fd == 100 || fd == 101) {
    if (!fz_file_open[fd - 100]) DIE("a file closed twice");
    fz_file_open[fd - 100] = 0;
    return 0;
  }
  Sock *s = sock_at(fd);
  free(s->in);
  s->in = 0;
  s->open = 0;
  return 0;
}
int fz_connect(int fd, const void *addr, unsigned int len) {
  Sock *s = sock_at(fd);
  if (len != 16 && len != 28) DIE("an address of no length");
  memcpy(s->peer, addr, sizeof s->peer);
  if (s->peer[21] != 0 || s->peer[22] != 53) DIE("a port that is not 53");
  u8 b = fz_next();
  if (b == 0xfd) { fz_errno = 101; return -1; }                 /* no way there */
  s->connected = 1;
  if (b == 0xfc || s->kind == N_SOCK_STREAM) { fz_errno = E_INPROGRESS; return -1; }
  return 0;
}

static void a_question(Sock *s, const u8 *q, usz n) {
  if (n < 17 || n > 12 + 255 + 4) DIE("a question of no length");
  if (q[2] != 1 || q[3] || q[4] || q[5] != 1) DIE("a question's flags or count");
  for (int i = 6; i < 12; i++) if (q[i]) DIE("a question with records");
  usz at = 12, total = 1;
  char name[300];
  usz k = 0;
  while (at < n && q[at]) {
    if (q[at] > 63) DIE("a label of more than 63");
    total += (usz)q[at] + 1;
    if (total > 255) DIE("a name of more than 255");
    if (at + 1 + q[at] > n) DIE("a label past the question");
    if (k) name[k++] = '.';
    memcpy(name + k, q + at + 1, q[at]);
    k += q[at];
    at += (usz)q[at] + 1;
  }
  name[k] = 0;
  if (at == 12 || at >= n) DIE("a question's name");
  at++;
  if (at + 4 != n) DIE("a question's end");
  u32 type = (u32)(q[at] << 8 | q[at + 1]), cls = (u32)(q[at + 2] << 8 | q[at + 3]);
  if ((type != 1 && type != 28) || cls != 1) DIE("a question's type or class");
  st_questions++;
  if (s->kind == N_SOCK_STREAM) st_tcp++;
  if (s->asked++) DIE("two questions from one socket");
  if (fz_saying) {
    char b[64];
    u32 zone;
    memcpy(&zone, s->peer + 17, 4);
    say_ip(s->peer[0], s->peer + 1);
    snprintf(b, sizeof b, "%%%u %s %s ", zone, s->kind == N_SOCK_STREAM ? "tcp" : "udp",
             type == 1 ? "A" : "AAAA");
    say(b);
    say(name);
    say(" | ");
  }
}

long fz_send(int fd, const void *buf, usz n, int flags) {
  Sock *s = sock_at(fd);
  if (flags != N_MSG_DONTWAIT) DIE("a send that may block");
  if (!s->connected) DIE("a send before a connect");
  if (!n) DIE("a send of nothing");
  if (s->kind == N_SOCK_DGRAM) {
    if (s->outn) DIE("two datagrams from one socket");
    if (n > 700) DIE("a datagram too long");
    a_question(s, buf, n);
    memcpy(s->out, buf, n);
    s->outn = n;
    return fz_next() == 0xfb ? (fz_errno = 111, -1) : (long)n;
  }
  u8 b = fz_next();
  if (b == 0xfa) { fz_errno = E_AGAIN; return -1; }
  if (b == 0xf9) { fz_errno = E_INTR; return -1; }
  if (b == 0xf8) { fz_errno = 32; return -1; }
  usz take = b >= 0x80 ? 1 + (b & 0x7f) % n : n;
  if (s->outn + take > sizeof s->out) DIE("a stream sent more than a question");
  memcpy(s->out + s->outn, buf, take);
  s->outn += take;
  if (s->outn >= 2 && s->outn == 2 + (usz)(s->out[0] << 8 | s->out[1]))
    a_question(s, s->out + 2, s->outn - 2);
  return (long)take;
}

/* what the server says next, of the question the socket sent: for a stream
   two bytes of length and the message, in a block of just that */
static void respond(Sock *s, u8 op) {
  const u8 *q = s->kind == N_SOCK_STREAM ? s->out + 2 : s->out;
  usz qn = s->kind == N_SOCK_STREAM ? (s->outn >= 2 ? s->outn - 2 : 0) : s->outn;
  static u8 m[4096];
  usz n = 0, cap = sizeof m;
  if ((op & 7) == 3 || qn < 12) {
    n = (usz)fz_next() * 5 + fz_next();
    if (n > cap) n = cap;
    for (usz i = 0; i < n; i++) m[i] = fz_next();
  } else {
    memcpy(m, q, qn);
    n = qn;
    u8 f = fz_next();
    m[2] = (u8)(0x80 | (f & 0x7f));
    m[3] = (u8)(fz_next() & ((op & 7) == 4 ? 0xff : 0x0f));
    if ((op & 7) == 4) m[2] = f;
    if ((op & 7) == 7) { m[6] = fz_next(); m[7] = fz_next(); }
    else m[7] = fz_next() & 7;
    usz tail = (usz)fz_next() * ((op & 7) == 6 ? 4 : 1);
    if (n + tail > cap) tail = cap - n;
    for (usz i = 0; i < tail; i++) m[n + i] = fz_next();
    n += tail;
    if ((op & 0x18) == 0x18) m[fz_next() % 12] ^= fz_next();     /* a header that is another's */
  }
  if (op & 0x40) {
    usz cut = (usz)fz_next() * 5 + fz_next();
    if (cut < n) n = cut;
  }
  usz said = n;
  if ((op & 0xe0) == 0xe0) said = (usz)(fz_next() << 8 | fz_next());
  free(s->in);
  if (s->kind == N_SOCK_STREAM) {
    s->in = malloc(n + 2);
    if (!s->in) abort();
    s->in[0] = (u8)(said >> 8);
    s->in[1] = (u8)said;
    memcpy(s->in + 2, m, n);
    s->inn = n + 2;
  } else {
    s->in = malloc(n ? n : 1);
    if (!s->in) abort();
    memcpy(s->in, m, n);
    s->inn = n;
  }
  s->inat = 0;
  s->have = 1;
}

static int fz_poll(HPollFd *f, unsigned k, int ms) {
  if (k != 1) DIE("a wait for more than one");
  if (ms < 0) DIE("a wait with no end");
  Sock *s = sock_at(f->fd);
  f->rev = 0;
  u8 op = fz_next();
  if (f->ev == 4) {
    if (op == 0xf7) { fz_clock += (u64)ms * 1000000 + 1; return 0; }
    f->rev = 4;
    return 1;
  }
  if (f->ev != 1) DIE("a wait for nothing");
  if (!s->asked) DIE("an answer waited for before the question was sent");
  if (s->have || s->err) { f->rev = 1; return 1; }
  if ((op & 7) == 0) { fz_clock += (u64)ms * 1000000 + 1; return 0; }
  if ((op & 7) == 1) { fz_errno = op & 8 ? E_INTR : 22; return -1; }
  if ((op & 7) == 2) { s->err = op & 8 ? E_AGAIN : op & 16 ? E_INTR : 111; f->rev = 1; return 1; }
  respond(s, op);
  f->rev = 1;
  return 1;
}

long fz_recv(int fd, void *buf, usz cap, int flags) {
  Sock *s = sock_at(fd);
  if (flags != N_MSG_DONTWAIT) DIE("a receive that may block");
  if (!cap) DIE("a receive of nothing");
  if (s->err) { fz_errno = s->err; s->err = 0; return -1; }
  if (!s->have) { fz_errno = E_AGAIN; return -1; }
  usz left = s->inn - s->inat;
  if (s->kind == N_SOCK_DGRAM) {
    usz n = left < cap ? left : cap;
    memcpy(buf, s->in, n);
    s->have = 0;
    return (long)n;
  }
  if (!left) return 0;                                           /* the stream's end */
  usz n = left < cap ? left : cap;
  u8 b = fz_next();
  if (b >= 0x80) n = 1 + (b & 0x7f) % n;
  memcpy(buf, s->in + s->inat, n);
  s->inat += n;
  return (long)n;
}
int fz_getsockopt(int fd, int level, int name, void *v, void *len) {
  sock_at(fd);
  if (level != N_SOL_SOCKET || name != N_SO_ERROR || *(u32 *)len != 4) DIE("an option that is none");
  u8 b = fz_next();
  if (b == 0xf6) { fz_errno = 22; return -1; }
  *(int *)v = b == 0xf5 ? 111 : 0;
  return 0;
}

#define malloc fz_malloc
#define free fz_free
#define openat fz_openat
#define pread fz_pread
#define if_nametoindex fz_if_nametoindex
#define gethostname fz_gethostname
#define close fz_close
#define connect fz_connect
#define send fz_send
#define recv fz_recv
#define getsockopt fz_getsockopt
#define poll fz_poll

#include "wasip2name.inc"
#include "wasip2dns.inc"

#undef malloc
#undef free

static usz take(const u8 **p, usz *left, usz want) {
  usz n = want < *left ? want : *left;
  *p += n;
  *left -= n;
  return n;
}

int LLVMFuzzerTestOneInput(const u8 *data, usz size) {
  const u8 *p = data;
  usz left = size;
  if (left < 8) return 0;
  usz name_n = (usz)p[0] + ((p[1] & 1) ? 256 : 0), conf_n = (usz)p[2] * 2, hosts_n = (usz)p[3] * 2,
      own_n = p[4];
  fz_file_there[0] = p[5] != 0xff;
  fz_file_there[1] = p[6] != 0xff;
  fz_own_there = p[7] != 0xff;
  take(&p, &left, 8);
  const u8 *name = p; name_n = take(&p, &left, name_n);
  fz_file[0] = p; fz_file_n[0] = take(&p, &left, conf_n);
  fz_file[1] = p; fz_file_n[1] = take(&p, &left, hosts_n);
  fz_own = p; fz_own_n = take(&p, &left, own_n);
  fz_in = p; fz_n = left; fz_at = 0;
  fz_clock = 1000000000; fz_live = 0; fz_id = 0;
  memset(fz_sock, 0, sizeof fz_sock);
  fz_file_open[0] = fz_file_open[1] = 0;
  st_inputs++;
  u64 asked = st_questions, from = fz_clock;

  /* as resolve-addresses has it */
  IpAddr ip;
  u32 dn = 0;
  u8 *raw = fz_malloc(name_n ? name_n : 1);     /* its own block, so that a read past it shows */
  memcpy(raw, name, name_n);
  char *dom = fz_malloc(name_n + 1);
  Resolve *r = fz_malloc(sizeof *r);
  memset(&ip, 0, sizeof ip);
  memset(r, 0, sizeof *r);
  int kind = name_class(raw, (u32)name_n, &ip, dom, &dn);
  if (kind == NAME_IP) {
    resolve_add(r, &ip);
  } else if (kind == NAME_DOMAIN) {
    if (dn > name_n) DIE("a domain's name longer than what it was read from");
    if (dom[dn]) DIE("a domain's name with no end");
    for (u32 i = 0; i < dn; i++)
      if ((u8)dom[i] <= 0x20 || (u8)dom[i] >= 0x7f || (dom[i] >= 'A' && dom[i] <= 'Z'))
        DIE("a domain's name with a byte that is none of one");
    lookup_host(dom, r);
    if (r->err && r->err != NE_UNRESOLVABLE) DIE("an error of another kind");
    if (!r->n != !!r->err) DIE("addresses and an error, or neither");
    if (st_questions - asked > 200000) DIE("more questions than any lookup asks");
  }
  for (u32 i = 0; i < r->n; i++) {
    if (r->a[i].v6 > 1) DIE("an address of no family");
    if (!r->a[i].v6) for (int k = 4; k < 16; k++) if (r->a[i].ip[k]) DIE("an IPv4 address with more");
  }
  if (fz_saying) {
    char b[64];
    snprintf(b, sizeof b, "%llu s: ", (unsigned long long)((fz_clock - from) / 1000000000));
    say(b);
    if (kind == NAME_NONE) say("no name");
    else if (!r->n) say("none");
    for (u32 i = 0; i < r->n; i++) { if (i) say(" "); say_ip(r->a[i].v6, r->a[i].ip); }
  }
  st_found += r->n != 0 && kind == NAME_DOMAIN;
  st_addresses += kind == NAME_DOMAIN ? r->n : 0;
  fz_free(r->a);
  fz_free(r);
  fz_free(dom);
  fz_free(raw);
  if (fz_live) DIE("memory not given back");
  for (int i = 0; i < SOCKS; i++) if (fz_sock[i].open) DIE("a socket left open");
  if (fz_file_open[0] || fz_file_open[1]) DIE("a file left open");
  return 0;
}

#ifndef DNS_TEST_LIBFUZZER
int main(int argc, char **argv) {
  if (argc != 2) { fprintf(stderr, "usage: dns_test BATCH\n"); return 2; }
  signal(SIGABRT, stopped);
  FILE *f = fopen(argv[1], "rb");
  if (!f) { fprintf(stderr, "dns_test: cannot read %s\n", argv[1]); return 2; }
  for (;;) {
    u8 h[4];
    char tag[256];
    if (fread(h, 1, 2, f) != 2) break;
    usz tn = (usz)(h[0] | h[1] << 8);
    if (tn >= sizeof tag || fread(tag, 1, tn, f) != tn || fread(h, 1, 4, f) != 4) DIE("a batch cut short");
    tag[tn] = 0;
    usz n = (usz)h[0] | (usz)h[1] << 8 | (usz)h[2] << 16 | (usz)h[3] << 24;
    u8 *in = malloc(n ? n : 1);                 /* its own block, as a fuzzer's is */
    if (!in || fread(in, 1, n, f) != n) DIE("a batch cut short");
    fz_saying = tn != 0;
    fz_said_n = 0;
    fz_said[0] = 0;
    LLVMFuzzerTestOneInput(in, n);
    if (tn) printf("%s: %s\n", tag, fz_said);
    free(in);
  }
  fclose(f);
  printf("%llu inputs, %llu questions, %llu of them over TCP, %llu names found, %llu addresses\n",
         st_inputs, (unsigned long long)st_questions, (unsigned long long)st_tcp,
         (unsigned long long)st_found, (unsigned long long)st_addresses);
  return 0;
}
#endif
