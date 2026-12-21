/* wasi:sockets, asked everything a program can ask of it, by wasi-libc's own
   bindings: every call of a TCP socket in every state a socket can be in,
   which addresses may be bound and connected to, the options and their
   bounds, bytes through a connection in every way a stream moves them,
   datagrams, and the names an address can be looked up by.  Each line is
   what both hosts must print.  Nothing leaves the machine: every peer is
   the program's own, on the loopback addresses.

   A port the system picks is printed as `*`.  What depends on how fast
   the kernel moves bytes is not printed, the bytes are: a call that may
   find nothing there yet -- the loopback delivers when it pleases, and a
   pollable may say ready of what is not -- is made again until it finds
   what was sent.

   The first argument names the part: states, addrs, options, io, udp,
   lookup, denied, peer:PORT, drop:PORT and shut:PORT, resolve (of the names that
   follow; order, the same with each name's addresses as they come), args
   (which prints the arguments after it, for what the host took for its
   own) -- or trap:NAME, by the name of what traps.

   What the bindings never send -- a variant's case that is none -- is sent
   by the calls' lowered signatures.  WASI_AT is the version this C library
   imports the interfaces at, as "@0.2.x". */
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <wasi/wasip2.h>

#define IMPORT(interface, name) \
  __attribute__((__import_module__(interface WASI_AT), __import_name__(name)))
IMPORT("wasi:sockets/tcp", "[method]tcp-socket.start-bind")
extern void raw_tcp_start_bind(int32_t self, int32_t network, int32_t address_case, int32_t,
                               int32_t, int32_t, int32_t, int32_t, int32_t, int32_t, int32_t,
                               int32_t, int32_t, int32_t, int32_t ret);
IMPORT("wasi:sockets/udp", "[method]udp-socket.stream")
extern void raw_udp_stream(int32_t self, int32_t option_case, int32_t address_case, int32_t,
                           int32_t, int32_t, int32_t, int32_t, int32_t, int32_t, int32_t,
                           int32_t, int32_t, int32_t, int32_t ret);

typedef tcp_own_tcp_socket_t tcp_t;
typedef udp_own_udp_socket_t udp_t;
typedef network_ip_socket_address_t addr_t;
typedef streams_own_input_stream_t in_t;
typedef streams_own_output_stream_t out_t;
typedef poll_own_pollable_t pollable_t;

static network_own_network_t net;
static bool have_v6;

static const char *const EC[] = {
  "unknown", "access-denied", "not-supported", "invalid-argument", "out-of-memory",
  "timeout", "concurrency-conflict", "not-in-progress", "would-block", "invalid-state",
  "new-socket-limit", "address-not-bindable", "address-in-use", "remote-unreachable",
  "connection-refused", "connection-reset", "connection-aborted", "datagram-too-large",
  "name-unresolvable", "temporary-resolver-failure", "permanent-resolver-failure",
};

static const char *ec(unsigned e) { return e < 21 ? EC[e] : "?"; }

static const char *const FAM[] = { "v4", "v6" };

static addr_t v4(uint8_t a, uint8_t b, uint8_t c, uint8_t d, uint16_t port) {
  addr_t x;
  memset(&x, 0, sizeof x);
  x.tag = NETWORK_IP_SOCKET_ADDRESS_IPV4;
  x.val.ipv4.port = port;
  x.val.ipv4.address = (network_ipv4_address_t){ a, b, c, d };
  return x;
}

static addr_t v6(uint16_t g0, uint16_t g1, uint16_t g2, uint16_t g3, uint16_t g4, uint16_t g5,
                 uint16_t g6, uint16_t g7, uint16_t port) {
  addr_t x;
  memset(&x, 0, sizeof x);
  x.tag = NETWORK_IP_SOCKET_ADDRESS_IPV6;
  x.val.ipv6.port = port;
  x.val.ipv6.address = (network_ipv6_address_t){ g0, g1, g2, g3, g4, g5, g6, g7 };
  return x;
}

static addr_t loopback(int fam, uint16_t port) {
  return fam ? v6(0, 0, 0, 0, 0, 0, 0, 1, port) : v4(127, 0, 0, 1, port);
}

static addr_t wildcard(int fam, uint16_t port) {
  return fam ? v6(0, 0, 0, 0, 0, 0, 0, 0, port) : v4(0, 0, 0, 0, port);
}

static uint16_t port_of(const addr_t *a) {
  return a->tag ? a->val.ipv6.port : a->val.ipv4.port;
}

/* an address, its port as `*` where the system picked it (known says not) */
static void put_addr(const addr_t *a, bool known) {
  if (a->tag == NETWORK_IP_SOCKET_ADDRESS_IPV4) {
    const network_ipv4_address_t *i = &a->val.ipv4.address;
    printf("%d.%d.%d.%d", i->f0, i->f1, i->f2, i->f3);
  } else {
    const network_ipv6_address_t *i = &a->val.ipv6.address;
    printf("[%x:%x:%x:%x:%x:%x:%x:%x]", i->f0, i->f1, i->f2, i->f3, i->f4, i->f5, i->f6,
           i->f7);
    if (a->val.ipv6.flow_info || a->val.ipv6.scope_id)
      printf("(flow %u scope %u)", (unsigned)a->val.ipv6.flow_info,
             (unsigned)a->val.ipv6.scope_id);
  }
  if (known || !port_of(a)) printf(":%u", port_of(a));
  else printf(":*");
}

/* whether a pollable is ready, asked once */
static bool ready_now(pollable_t p) {
  bool r = poll_method_pollable_ready(poll_borrow_pollable(p));
  poll_pollable_drop_own(p);
  return r;
}

static void block(pollable_t p) {
  poll_method_pollable_block(poll_borrow_pollable(p));
  poll_pollable_drop_own(p);
}

static tcp_t tcp_new(int fam) {
  tcp_t s = { 0 };
  tcp_create_socket_error_code_t e = 0;
  if (!tcp_create_socket_create_tcp_socket(fam, &s, &e)) {
    printf("create-tcp-socket %s: %s\n", FAM[fam], ec(e));
    exit(1);
  }
  return s;
}

#define T(s) tcp_borrow_tcp_socket(s)
#define NET network_borrow_network(net)

/* ---- the states of a TCP socket */

enum {
  ST_NEW,          /* as it was made */
  ST_BINDING,      /* start-bind */
  ST_BOUND,        /* finish-bind */
  ST_TO_LISTEN,    /* start-listen */
  ST_LISTENING,    /* finish-listen */
  ST_TO_CONNECT,   /* start-connect, and never looked at */
  ST_CONNECT_ASKED,/* ... looked at once: finish-connect said would-block */
  ST_CONNECT_DONE, /* ... waited for, and finish-connect not yet called */
  ST_CONNECTED,    /* finish-connect */
  ST_ACCEPTED,     /* a connection, the listener's side */
  ST_REFUSED_DONE, /* a connect that was refused, waited for */
  ST_REFUSED,      /* ... and finish-connect has said so */
  ST_HALF_SHUT,    /* connected, and shut down for sending */
  N_STATES
};

static const char *const STATE[N_STATES] = {
  "new", "binding", "bound", "to-listen", "listening", "to-connect", "connect-asked",
  "connect-done", "connected", "accepted", "refused-done", "refused", "half-shut",
};

/* the listener every connection of this part is made to, and its address */
static tcp_t lst[2];
static addr_t lst_addr[2];
/* a port nothing listens at */
static addr_t dead[2];

/* what a state's socket came with, to be dropped before it is */
static in_t st_in[2];
static out_t st_out[2];
static tcp_t st_peer;
static int st_streams, st_have_peer;

static void must(bool ok, unsigned e, const char *what) {
  if (!ok) {
    printf("setup: %s: %s\n", what, ec(e));
    exit(1);
  }
}

static void listener_make(int fam) {
  tcp_error_code_t e = 0;
  addr_t a = loopback(fam, 0);
  lst[fam] = tcp_new(fam);
  must(tcp_method_tcp_socket_start_bind(T(lst[fam]), NET, &a, &e), e, "listener start-bind");
  must(tcp_method_tcp_socket_finish_bind(T(lst[fam]), &e), e, "listener finish-bind");
  must(tcp_method_tcp_socket_start_listen(T(lst[fam]), &e), e, "listener start-listen");
  must(tcp_method_tcp_socket_finish_listen(T(lst[fam]), &e), e, "listener finish-listen");
  must(tcp_method_tcp_socket_local_address(T(lst[fam]), &lst_addr[fam], &e), e,
       "listener local-address");

  /* a port that was bound and is no more is one nothing listens at */
  tcp_t d = tcp_new(fam);
  must(tcp_method_tcp_socket_start_bind(T(d), NET, &a, &e), e, "dead start-bind");
  must(tcp_method_tcp_socket_finish_bind(T(d), &e), e, "dead finish-bind");
  must(tcp_method_tcp_socket_local_address(T(d), &dead[fam], &e), e, "dead local-address");
  tcp_tcp_socket_drop_own(d);
}

/* the connections nobody accepted, accepted and dropped */
static void listener_drain(int fam) {
  tcp_tuple3_own_tcp_socket_own_input_stream_own_output_stream_t got;
  tcp_error_code_t e = 0;
  while (tcp_method_tcp_socket_accept(T(lst[fam]), &got, &e)) {
    streams_input_stream_drop_own(got.f1);
    streams_output_stream_drop_own(got.f2);
    tcp_tcp_socket_drop_own(got.f0);
  }
}

/* a connect, waited for until finish-connect says what came of it */
static bool connect_wait(tcp_t s, tcp_tuple2_own_input_stream_own_output_stream_t *io,
                         tcp_error_code_t *e) {
  for (;;) {
    block(tcp_method_tcp_socket_subscribe(T(s)));
    if (tcp_method_tcp_socket_finish_connect(T(s), io, e)) return true;
    if (*e != NETWORK_ERROR_CODE_WOULD_BLOCK) return false;
  }
}

static tcp_t state_make(int fam, int st) {
  tcp_error_code_t e = 0;
  tcp_tuple2_own_input_stream_own_output_stream_t io;
  tcp_t s = tcp_new(fam);
  addr_t a = loopback(fam, 0);
  st_streams = 0;
  st_have_peer = 0;
  if (st >= ST_BINDING && st <= ST_LISTENING)
    must(tcp_method_tcp_socket_start_bind(T(s), NET, &a, &e), e, "start-bind");
  if (st >= ST_BOUND && st <= ST_LISTENING)
    must(tcp_method_tcp_socket_finish_bind(T(s), &e), e, "finish-bind");
  if (st >= ST_TO_LISTEN && st <= ST_LISTENING)
    must(tcp_method_tcp_socket_start_listen(T(s), &e), e, "start-listen");
  if (st == ST_LISTENING)
    must(tcp_method_tcp_socket_finish_listen(T(s), &e), e, "finish-listen");
  if (st >= ST_TO_CONNECT && st != ST_ACCEPTED) {
    bool refused = st == ST_REFUSED_DONE || st == ST_REFUSED;
    must(tcp_method_tcp_socket_start_connect(T(s), NET, refused ? &dead[fam] : &lst_addr[fam],
                                             &e),
         e, "start-connect");
    if (st == ST_CONNECT_DONE || st == ST_REFUSED_DONE)
      block(tcp_method_tcp_socket_subscribe(T(s)));
    if (st == ST_CONNECTED || st == ST_HALF_SHUT) {
      must(connect_wait(s, &io, &e), e, "finish-connect");
      st_in[0] = io.f0;
      st_out[0] = io.f1;
      st_streams = 1;
    }
    if (st == ST_REFUSED && connect_wait(s, &io, &e)) {
      printf("setup: a connection to a port nothing listens at\n");
      exit(1);
    }
    if (st == ST_HALF_SHUT)
      must(tcp_method_tcp_socket_shutdown(T(s), TCP_SHUTDOWN_TYPE_SEND, &e), e, "shutdown");
  }
  if (st == ST_ACCEPTED) {
    /* s connects, and what the listener accepts is the socket in the state */
    tcp_tuple3_own_tcp_socket_own_input_stream_own_output_stream_t got;
    must(tcp_method_tcp_socket_start_connect(T(s), NET, &lst_addr[fam], &e), e,
         "start-connect");
    must(connect_wait(s, &io, &e), e, "finish-connect");
    block(tcp_method_tcp_socket_subscribe(T(lst[fam])));
    must(tcp_method_tcp_socket_accept(T(lst[fam]), &got, &e), e, "accept");
    st_peer = s;
    st_have_peer = 1;
    st_in[1] = io.f0;
    st_out[1] = io.f1;
    st_in[0] = got.f1;
    st_out[0] = got.f2;
    st_streams = 1;
    s = got.f0;
  }
  return s;
}

static void state_drop(tcp_t s) {
  if (st_streams) {
    streams_input_stream_drop_own(st_in[0]);
    streams_output_stream_drop_own(st_out[0]);
  }
  tcp_tcp_socket_drop_own(s);
  if (st_have_peer) {
    streams_input_stream_drop_own(st_in[1]);
    streams_output_stream_drop_own(st_out[1]);
    tcp_tcp_socket_drop_own(st_peer);
  }
}

static void say(bool ok, unsigned e) { printf("%s", ok ? "ok" : ec(e)); }

#define SECOND 1000000000ull

/* One call on a socket in a state, and what it answers.  0 when there is
   no call of that number. */
static int state_call(int fam, tcp_t s, int call) {
  tcp_error_code_t e = 0;
  tcp_tuple2_own_input_stream_own_output_stream_t io;
  tcp_tuple3_own_tcp_socket_own_input_stream_own_output_stream_t got;
  addr_t a;
  bool b = false, ok;
  uint64_t u = 0;
  uint32_t w = 0;
  uint8_t h = 0;
  switch (call) {
    case 0:
      a = loopback(fam, 0);
      printf("start-bind: ");
      say(tcp_method_tcp_socket_start_bind(T(s), NET, &a, &e), e);
      break;
    case 1:
      printf("finish-bind: ");
      say(tcp_method_tcp_socket_finish_bind(T(s), &e), e);
      break;
    case 2:
      printf("start-connect: ");
      say(tcp_method_tcp_socket_start_connect(T(s), NET, &lst_addr[fam], &e), e);
      break;
    case 3:
      printf("finish-connect: ");
      ok = tcp_method_tcp_socket_finish_connect(T(s), &io, &e);
      say(ok, e);
      if (ok) {
        streams_input_stream_drop_own(io.f0);
        streams_output_stream_drop_own(io.f1);
      }
      break;
    case 4:
      printf("start-listen: ");
      say(tcp_method_tcp_socket_start_listen(T(s), &e), e);
      break;
    case 5:
      printf("finish-listen: ");
      say(tcp_method_tcp_socket_finish_listen(T(s), &e), e);
      break;
    case 6:
      printf("accept: ");
      ok = tcp_method_tcp_socket_accept(T(s), &got, &e);
      say(ok, e);
      if (ok) {
        streams_input_stream_drop_own(got.f1);
        streams_output_stream_drop_own(got.f2);
        tcp_tcp_socket_drop_own(got.f0);
      }
      break;
    case 7:
      printf("local-address: ");
      ok = tcp_method_tcp_socket_local_address(T(s), &a, &e);
      if (ok) put_addr(&a, false);
      else say(ok, e);
      break;
    case 8:
      printf("remote-address: ");
      ok = tcp_method_tcp_socket_remote_address(T(s), &a, &e);
      if (ok) put_addr(&a, false);
      else say(ok, e);
      break;
    case 9:
      printf("is-listening: %d", tcp_method_tcp_socket_is_listening(T(s)));
      break;
    case 10:
      printf("address-family: %d", tcp_method_tcp_socket_address_family(T(s)));
      break;
    case 11:
      printf("set-listen-backlog-size 5: ");
      say(tcp_method_tcp_socket_set_listen_backlog_size(T(s), 5, &e), e);
      break;
    case 12:
      printf("set-listen-backlog-size 0: ");
      say(tcp_method_tcp_socket_set_listen_backlog_size(T(s), 0, &e), e);
      break;
    case 13:
      printf("keep-alive-enabled: ");
      ok = tcp_method_tcp_socket_keep_alive_enabled(T(s), &b, &e);
      if (ok) printf("%d", b);
      else say(ok, e);
      break;
    case 14:
      printf("set-keep-alive-enabled: ");
      say(tcp_method_tcp_socket_set_keep_alive_enabled(T(s), true, &e), e);
      break;
    case 15:
      printf("keep-alive-idle-time: ");
      ok = tcp_method_tcp_socket_keep_alive_idle_time(T(s), &u, &e);
      if (ok) printf("%llu", (unsigned long long)u);
      else say(ok, e);
      break;
    case 16:
      printf("set-keep-alive-idle-time 5 s: ");
      say(tcp_method_tcp_socket_set_keep_alive_idle_time(T(s), 5 * SECOND, &e), e);
      break;
    case 17:
      printf("set-keep-alive-idle-time 0: ");
      say(tcp_method_tcp_socket_set_keep_alive_idle_time(T(s), 0, &e), e);
      break;
    case 18:
      printf("keep-alive-interval: ");
      ok = tcp_method_tcp_socket_keep_alive_interval(T(s), &u, &e);
      if (ok) printf("%llu", (unsigned long long)u);
      else say(ok, e);
      break;
    case 19:
      printf("set-keep-alive-interval 5 s: ");
      say(tcp_method_tcp_socket_set_keep_alive_interval(T(s), 5 * SECOND, &e), e);
      break;
    case 20:
      printf("set-keep-alive-interval 0: ");
      say(tcp_method_tcp_socket_set_keep_alive_interval(T(s), 0, &e), e);
      break;
    case 21:
      printf("keep-alive-count: ");
      ok = tcp_method_tcp_socket_keep_alive_count(T(s), &w, &e);
      if (ok) printf("%u", (unsigned)w);
      else say(ok, e);
      break;
    case 22:
      printf("set-keep-alive-count 3: ");
      say(tcp_method_tcp_socket_set_keep_alive_count(T(s), 3, &e), e);
      break;
    case 23:
      printf("set-keep-alive-count 0: ");
      say(tcp_method_tcp_socket_set_keep_alive_count(T(s), 0, &e), e);
      break;
    case 24:
      printf("hop-limit: ");
      ok = tcp_method_tcp_socket_hop_limit(T(s), &h, &e);
      if (ok) printf("%u", h);
      else say(ok, e);
      break;
    case 25:
      printf("set-hop-limit 9: ");
      say(tcp_method_tcp_socket_set_hop_limit(T(s), 9, &e), e);
      break;
    case 26:
      printf("set-hop-limit 0: ");
      say(tcp_method_tcp_socket_set_hop_limit(T(s), 0, &e), e);
      break;
    case 27:
      printf("receive-buffer-size: ");
      ok = tcp_method_tcp_socket_receive_buffer_size(T(s), &u, &e);
      if (ok) printf("some");
      else say(ok, e);
      break;
    case 28:
      printf("set-receive-buffer-size 65536: ");
      say(tcp_method_tcp_socket_set_receive_buffer_size(T(s), 65536, &e), e);
      break;
    case 29:
      printf("set-receive-buffer-size 0: ");
      say(tcp_method_tcp_socket_set_receive_buffer_size(T(s), 0, &e), e);
      break;
    case 30:
      printf("send-buffer-size: ");
      ok = tcp_method_tcp_socket_send_buffer_size(T(s), &u, &e);
      if (ok) printf("some");
      else say(ok, e);
      break;
    case 31:
      printf("set-send-buffer-size 65536: ");
      say(tcp_method_tcp_socket_set_send_buffer_size(T(s), 65536, &e), e);
      break;
    case 32:
      printf("set-send-buffer-size 0: ");
      say(tcp_method_tcp_socket_set_send_buffer_size(T(s), 0, &e), e);
      break;
    case 33:
      printf("shutdown receive: ");
      say(tcp_method_tcp_socket_shutdown(T(s), TCP_SHUTDOWN_TYPE_RECEIVE, &e), e);
      break;
    case 34:
      printf("shutdown send: ");
      say(tcp_method_tcp_socket_shutdown(T(s), TCP_SHUTDOWN_TYPE_SEND, &e), e);
      break;
    case 35:
      printf("shutdown both: ");
      say(tcp_method_tcp_socket_shutdown(T(s), TCP_SHUTDOWN_TYPE_BOTH, &e), e);
      break;
    default:
      return 0;
  }
  return 1;
}

/* What follows a call, asked of the same socket: where it is now. */
static void state_after(tcp_t s) {
  tcp_error_code_t e = 0;
  addr_t a;
  bool ok = tcp_method_tcp_socket_local_address(T(s), &a, &e);
  printf(" | local ");
  if (ok) put_addr(&a, false);
  else say(ok, e);
  ok = tcp_method_tcp_socket_remote_address(T(s), &a, &e);
  printf(" remote ");
  if (ok) put_addr(&a, false);
  else say(ok, e);
  printf(" listening %d", tcp_method_tcp_socket_is_listening(T(s)));
  printf(" finish-bind ");
  say(tcp_method_tcp_socket_finish_bind(T(s), &e), e);
  printf(" finish-listen ");
  say(tcp_method_tcp_socket_finish_listen(T(s), &e), e);
}

/* Even the first finish-connect can complete on loopback.  For the row
   that observes would-block and the rows that follow it, we need a socket
   still connecting.  Give back both streams before trying a fresh one. */
static tcp_error_code_t first_finish(int fam, tcp_t *s) {
  tcp_tuple2_own_input_stream_own_output_stream_t io;
  tcp_error_code_t e = 0;
  for (int attempt = 0; attempt < 16; attempt++) {
    *s = state_make(fam, ST_TO_CONNECT);
    if (!tcp_method_tcp_socket_finish_connect(T(*s), &io, &e)) {
      must(e == NETWORK_ERROR_CODE_WOULD_BLOCK, e, "first finish-connect");
      return e;
    }
    streams_input_stream_drop_own(io.f0);
    streams_output_stream_drop_own(io.f1);
    tcp_tcp_socket_drop_own(*s);
    listener_drain(fam);
  }
  printf("setup: the first finish-connect never said would-block\n");
  exit(1);
}

static void states(void) {
  for (int fam = 0; fam < 2; fam++) {
    if (fam && !have_v6) break;
    listener_make(fam);
    for (int st = 0; st < N_STATES; st++) {
      for (int call = 0;; call++) {
        listener_drain(fam);
        tcp_t s;
        bool first = st == ST_TO_CONNECT && call == 3;
        tcp_error_code_t e = 0;
        if (st == ST_CONNECT_ASKED || first) e = first_finish(fam, &s);
        else s = state_make(fam, st);
        printf("%s %s: ", FAM[fam], STATE[st]);
        /* whether a connect the host was asked for a moment ago is done by
           now is the kernel's and each host's own business */
        if (st == ST_CONNECT_ASKED && call == 3) {
          printf("finish-connect: (either)\n");
          state_drop(s);
          continue;
        }
        if (first) {
          printf("finish-connect: %s", ec(e));
        } else if (!state_call(fam, s, call)) {
          printf("-\n");
          state_drop(s);
          break;
        }
        state_after(s);
        printf("\n");
        state_drop(s);
      }
    }
    listener_drain(fam);
    tcp_tcp_socket_drop_own(lst[fam]);
  }
}

/* ---- the addresses a socket may be bound and connected to */

#define U(s) udp_borrow_udp_socket(s)

static udp_t udp_new(int fam) {
  udp_t s = { 0 };
  udp_create_socket_error_code_t e = 0;
  if (!udp_create_socket_create_udp_socket(fam, &s, &e)) {
    printf("create-udp-socket %s: %s\n", FAM[fam], ec(e));
    exit(1);
  }
  return s;
}

static addr_t with_port(addr_t a, uint16_t port) {
  if (a.tag) a.val.ipv6.port = port;
  else a.val.ipv4.port = port;
  return a;
}

static addr_t v6x(addr_t a, uint32_t flow, uint32_t scope) {
  a.val.ipv6.flow_info = flow;
  a.val.ipv6.scope_id = scope;
  return a;
}

static void addrs(void) {
  struct { const char *name; addr_t a; } t[] = {
    { "0.0.0.0", v4(0, 0, 0, 0, 0) },
    { "127.0.0.1", v4(127, 0, 0, 1, 0) },
    { "192.0.2.1", v4(192, 0, 2, 1, 0) },
    { "223.255.255.255", v4(223, 255, 255, 255, 0) },
    { "224.0.0.1", v4(224, 0, 0, 1, 0) },
    { "239.255.255.255", v4(239, 255, 255, 255, 0) },
    { "240.0.0.1", v4(240, 0, 0, 1, 0) },
    { "255.255.255.254", v4(255, 255, 255, 254, 0) },
    { "255.255.255.255", v4(255, 255, 255, 255, 0) },
    { "::", v6(0, 0, 0, 0, 0, 0, 0, 0, 0) },
    { "::1", v6(0, 0, 0, 0, 0, 0, 0, 1, 0) },
    { "::2", v6(0, 0, 0, 0, 0, 0, 0, 2, 0) },
    { "::127.0.0.1", v6(0, 0, 0, 0, 0, 0, 0x7f00, 1, 0) },
    { "::1:0:0", v6(0, 0, 0, 0, 0, 1, 0, 0, 0) },
    { "::ffff:127.0.0.1", v6(0, 0, 0, 0, 0, 0xffff, 0x7f00, 1, 0) },
    { "::ffff:0.0.0.0", v6(0, 0, 0, 0, 0, 0xffff, 0, 0, 0) },
    { "::ffff:224.0.0.1", v6(0, 0, 0, 0, 0, 0xffff, 0xe000, 1, 0) },
    { "::fffe:127.0.0.1", v6(0, 0, 0, 0, 0, 0xfffe, 0x7f00, 1, 0) },
    { "1::ffff:127.0.0.1", v6(1, 0, 0, 0, 0, 0xffff, 0x7f00, 1, 0) },
    { "100::ffff:127.0.0.1", v6(0x100, 0, 0, 0, 0, 0xffff, 0x7f00, 1, 0) },
    { "2001:db8::1", v6(0x2001, 0xdb8, 0, 0, 0, 0, 0, 1, 0) },
    { "feff::1", v6(0xfeff, 0, 0, 0, 0, 0, 0, 1, 0) },
    { "ff00::", v6(0xff00, 0, 0, 0, 0, 0, 0, 0, 0) },
    { "ff02::1", v6(0xff02, 0, 0, 0, 0, 0, 0, 1, 0) },
    /* a link's own address is one with the link's number: the loopback
       has such an address on some systems, and is their first link */
    { "fe80::1 scope 1", v6x(v6(0xfe80, 0, 0, 0, 0, 0, 0, 1, 0), 0, 1) },
    { "fe80::1 scope 0", v6x(v6(0xfe80, 0, 0, 0, 0, 0, 0, 1, 0), 0, 0) },
    { "::1 flow 0x12345", v6x(v6(0, 0, 0, 0, 0, 0, 0, 1, 0), 0x12345, 0) },
    { "::1 flow 0xffffffff", v6x(v6(0, 0, 0, 0, 0, 0, 0, 1, 0), 0xffffffffu, 0) },
  };
  int n = sizeof t / sizeof t[0];
  for (int fam = 0; fam < 2; fam++) {
    if (fam && !have_v6) break;
    listener_make(fam);
    uint16_t port = port_of(&lst_addr[fam]);
    for (int i = 0; i < n; i++) {
      tcp_error_code_t e = 0;
      addr_t a = t[i].a, got;
      bool ok;

      tcp_t s = tcp_new(fam);
      ok = tcp_method_tcp_socket_start_bind(T(s), NET, &a, &e);
      printf("%s tcp %s: start-bind ", FAM[fam], t[i].name);
      say(ok, e);
      if (ok && tcp_method_tcp_socket_local_address(T(s), &got, &e)) {
        printf(" at ");
        put_addr(&got, false);
      }
      tcp_tcp_socket_drop_own(s);

      /* start-connect asks the host nothing, and nothing follows it here:
         no byte is sent to any of these */
      s = tcp_new(fam);
      a = with_port(t[i].a, port);
      printf(", start-connect ");
      say(tcp_method_tcp_socket_start_connect(T(s), NET, &a, &e), e);
      tcp_tcp_socket_drop_own(s);
      s = tcp_new(fam);
      a = with_port(t[i].a, 0);
      printf(", to port 0 ");
      say(tcp_method_tcp_socket_start_connect(T(s), NET, &a, &e), e);
      tcp_tcp_socket_drop_own(s);
      printf("\n");

      udp_t u = udp_new(fam);
      a = t[i].a;
      ok = udp_method_udp_socket_start_bind(U(u), NET, &a, &e);
      printf("%s udp %s: start-bind ", FAM[fam], t[i].name);
      say(ok, e);
      if (ok && udp_method_udp_socket_local_address(U(u), &got, &e)) {
        printf(" at ");
        put_addr(&got, false);
      }
      udp_udp_socket_drop_own(u);

      /* a datagram socket's peer is the host's note of where to send:
         nothing is sent by saying it */
      for (int zero = 0; zero < 2; zero++) {
        udp_tuple2_own_incoming_datagram_stream_own_outgoing_datagram_stream_t io;
        addr_t local = loopback(fam, 0);
        u = udp_new(fam);
        must(udp_method_udp_socket_start_bind(U(u), NET, &local, &e), e, "udp start-bind");
        must(udp_method_udp_socket_finish_bind(U(u), &e), e, "udp finish-bind");
        a = with_port(t[i].a, zero ? 0 : 9);
        ok = udp_method_udp_socket_stream(U(u), &a, &io, &e);
        printf(zero ? ", to port 0 " : ", stream ");
        say(ok, e);
        bool peer = udp_method_udp_socket_remote_address(U(u), &got, &e);
        if (peer) {
          printf(" peer ");
          put_addr(&got, true);
        }
        if (ok) {
          udp_incoming_datagram_stream_drop_own(io.f0);
          udp_outgoing_datagram_stream_drop_own(io.f1);
        }
        udp_udp_socket_drop_own(u);
      }
      printf("\n");
    }

    /* a port something has is in use, to a second socket of the kind */
    {
      tcp_error_code_t e = 0;
      tcp_t s = tcp_new(fam);
      printf("%s tcp, the listener's address: start-bind ", FAM[fam]);
      say(tcp_method_tcp_socket_start_bind(T(s), NET, &lst_addr[fam], &e), e);
      tcp_tcp_socket_drop_own(s);
      addr_t la = loopback(fam, 0), got;
      udp_t u = udp_new(fam), u2 = udp_new(fam);
      must(udp_method_udp_socket_start_bind(U(u), NET, &la, &e), e, "udp start-bind");
      must(udp_method_udp_socket_finish_bind(U(u), &e), e, "udp finish-bind");
      must(udp_method_udp_socket_local_address(U(u), &got, &e), e, "udp local-address");
      printf("\n%s udp, a bound socket's address: start-bind ", FAM[fam]);
      say(udp_method_udp_socket_start_bind(U(u2), NET, &got, &e), e);
      printf("\n");
      udp_udp_socket_drop_own(u2);
      udp_udp_socket_drop_own(u);
    }

    /* two things wrong at once, the socket's state and the address: which
       is said */
    {
      tcp_error_code_t e = 0;
      tcp_tuple2_own_input_stream_own_output_stream_t io;
      addr_t la = loopback(fam, 0);
      addr_t group = fam ? v6(0xff02, 0, 0, 0, 0, 0, 0, 1, port) : v4(224, 0, 0, 1, port);
      tcp_t s = tcp_new(fam);
      must(tcp_method_tcp_socket_start_bind(T(s), NET, &la, &e), e, "start-bind");
      printf("%s tcp, a group's address: binding, start-bind ", FAM[fam]);
      say(tcp_method_tcp_socket_start_bind(T(s), NET, &group, &e), e);
      printf(", start-connect ");
      say(tcp_method_tcp_socket_start_connect(T(s), NET, &group, &e), e);
      must(tcp_method_tcp_socket_finish_bind(T(s), &e), e, "finish-bind");
      printf("; bound, start-bind ");
      say(tcp_method_tcp_socket_start_bind(T(s), NET, &group, &e), e);
      printf(", start-connect ");
      say(tcp_method_tcp_socket_start_connect(T(s), NET, &group, &e), e);
      must(tcp_method_tcp_socket_start_connect(T(s), NET, &lst_addr[fam], &e), e,
           "start-connect");
      printf("; connecting, start-bind ");
      say(tcp_method_tcp_socket_start_bind(T(s), NET, &group, &e), e);
      printf(", start-connect ");
      say(tcp_method_tcp_socket_start_connect(T(s), NET, &group, &e), e);
      must(connect_wait(s, &io, &e), e, "finish-connect");
      printf("; connected, start-bind ");
      say(tcp_method_tcp_socket_start_bind(T(s), NET, &group, &e), e);
      printf(", start-connect ");
      say(tcp_method_tcp_socket_start_connect(T(s), NET, &group, &e), e);
      printf("\n");
      streams_input_stream_drop_own(io.f0);
      streams_output_stream_drop_own(io.f1);
      tcp_tcp_socket_drop_own(s);

      udp_tuple2_own_incoming_datagram_stream_own_outgoing_datagram_stream_t dio;
      addr_t nowhere = loopback(fam, 0), other = loopback(!fam, 9);
      udp_t u = udp_new(fam);
      printf("%s udp, not bound: stream to port 0 ", FAM[fam]);
      say(udp_method_udp_socket_stream(U(u), &nowhere, &dio, &e), e);
      printf(", to the other family ");
      say(udp_method_udp_socket_stream(U(u), &other, &dio, &e), e);
      must(udp_method_udp_socket_start_bind(U(u), NET, &la, &e), e, "udp start-bind");
      printf("; binding, start-bind of the other family ");
      say(udp_method_udp_socket_start_bind(U(u), NET, &other, &e), e);
      must(udp_method_udp_socket_finish_bind(U(u), &e), e, "udp finish-bind");
      printf("; bound, start-bind of the other family ");
      say(udp_method_udp_socket_start_bind(U(u), NET, &other, &e), e);
      printf("\n");
      udp_udp_socket_drop_own(u);
    }
    listener_drain(fam);
    tcp_tcp_socket_drop_own(lst[fam]);
  }
}

/* ---- the options and their bounds */

static void opt_u64(const char *name, tcp_t s,
                    bool (*set)(tcp_borrow_tcp_socket_t, uint64_t, tcp_error_code_t *),
                    bool (*get)(tcp_borrow_tcp_socket_t, uint64_t *, tcp_error_code_t *),
                    const uint64_t *v, int n) {
  for (int i = 0; i < n; i++) {
    tcp_error_code_t e = 0;
    uint64_t got = 0;
    printf("  %s %llu: ", name, (unsigned long long)v[i]);
    say(set(T(s), v[i], &e), e);
    if (get(T(s), &got, &e)) printf(", is %llu\n", (unsigned long long)got);
    else printf(", is %s\n", ec(e));
  }
}

static void udp_opt_u64(const char *name, udp_t s,
                        bool (*set)(udp_borrow_udp_socket_t, uint64_t, udp_error_code_t *),
                        bool (*get)(udp_borrow_udp_socket_t, uint64_t *, udp_error_code_t *),
                        const uint64_t *v, int n) {
  for (int i = 0; i < n; i++) {
    udp_error_code_t e = 0;
    uint64_t got = 0;
    printf("  %s %llu: ", name, (unsigned long long)v[i]);
    say(set(U(s), v[i], &e), e);
    if (get(U(s), &got, &e)) printf(", is %llu\n", (unsigned long long)got);
    else printf(", is %s\n", ec(e));
  }
}

static void tcp_options_of(tcp_t s) {
  static const uint64_t times[] = {
    0, 1, SECOND - 1, SECOND, SECOND + 1, 3 * SECOND / 2, 2 * SECOND, 2 * SECOND + 1,
    7200 * SECOND, 32767 * SECOND, 32767 * SECOND + 1, 32768 * SECOND, 1000000 * SECOND,
    0x7fffffffffffffffull, 0xffffffffffffffffull,
  };
  static const uint64_t sizes[] = {
    0, 1, 1024, 65536, 100000, 0x7fffffffull, 0x80000000ull, 0x100000000ull,
    0xffffffffffffffffull, 32768,
  };
  static const uint32_t counts[] = { 0, 1, 3, 127, 128, 255, 256, 0x7fffffff, 0xffffffffu, 8 };
  static const uint8_t hops[] = { 0, 1, 64, 255, 17 };
  tcp_error_code_t e = 0;
  opt_u64("keep-alive-idle-time", s, tcp_method_tcp_socket_set_keep_alive_idle_time,
          tcp_method_tcp_socket_keep_alive_idle_time, times, sizeof times / sizeof times[0]);
  opt_u64("keep-alive-interval", s, tcp_method_tcp_socket_set_keep_alive_interval,
          tcp_method_tcp_socket_keep_alive_interval, times, sizeof times / sizeof times[0]);
  opt_u64("receive-buffer-size", s, tcp_method_tcp_socket_set_receive_buffer_size,
          tcp_method_tcp_socket_receive_buffer_size, sizes, sizeof sizes / sizeof sizes[0]);
  opt_u64("send-buffer-size", s, tcp_method_tcp_socket_set_send_buffer_size,
          tcp_method_tcp_socket_send_buffer_size, sizes, sizeof sizes / sizeof sizes[0]);
  for (unsigned i = 0; i < sizeof counts / sizeof counts[0]; i++) {
    uint32_t got = 0;
    printf("  keep-alive-count %u: ", (unsigned)counts[i]);
    say(tcp_method_tcp_socket_set_keep_alive_count(T(s), counts[i], &e), e);
    if (tcp_method_tcp_socket_keep_alive_count(T(s), &got, &e)) printf(", is %u\n", (unsigned)got);
    else printf(", is %s\n", ec(e));
  }
  for (unsigned i = 0; i < sizeof hops; i++) {
    uint8_t got = 0;
    printf("  hop-limit %u: ", hops[i]);
    say(tcp_method_tcp_socket_set_hop_limit(T(s), hops[i], &e), e);
    if (tcp_method_tcp_socket_hop_limit(T(s), &got, &e)) printf(", is %u\n", got);
    else printf(", is %s\n", ec(e));
  }
  for (int on = 1; on >= 0; on--) {
    bool got = false;
    printf("  keep-alive-enabled %d: ", on);
    say(tcp_method_tcp_socket_set_keep_alive_enabled(T(s), on, &e), e);
    if (tcp_method_tcp_socket_keep_alive_enabled(T(s), &got, &e)) printf(", is %d\n", got);
    else printf(", is %s\n", ec(e));
  }
}

/* the options a socket has without being asked for any */
static void tcp_options_now(tcp_t s) {
  tcp_error_code_t e = 0;
  uint64_t u = 0;
  uint32_t w = 0;
  uint8_t h = 0;
  bool b = false;
  if (tcp_method_tcp_socket_keep_alive_enabled(T(s), &b, &e)) printf(" enabled %d", b);
  if (tcp_method_tcp_socket_keep_alive_idle_time(T(s), &u, &e))
    printf(" idle %llu", (unsigned long long)u);
  if (tcp_method_tcp_socket_keep_alive_interval(T(s), &u, &e))
    printf(" interval %llu", (unsigned long long)u);
  if (tcp_method_tcp_socket_keep_alive_count(T(s), &w, &e)) printf(" count %u", (unsigned)w);
  if (tcp_method_tcp_socket_hop_limit(T(s), &h, &e)) printf(" hops %u", h);
  if (tcp_method_tcp_socket_receive_buffer_size(T(s), &u, &e))
    printf(" receive %llu", (unsigned long long)u);
  if (tcp_method_tcp_socket_send_buffer_size(T(s), &u, &e))
    printf(" send %llu", (unsigned long long)u);
  printf("\n");
}

static void options(void) {
  static const uint64_t backlogs[] = {
    0, 1, 128, 0x7fffffffull, 0x80000000ull, 0x100000000ull, 0xffffffffffffffffull,
  };
  static const uint64_t sizes[] = { 0, 1, 1024, 65536, 0x80000000ull, 0xffffffffffffffffull };
  static const uint8_t hops[] = { 0, 1, 255, 33 };
  for (int fam = 0; fam < 2; fam++) {
    if (fam && !have_v6) break;
    tcp_error_code_t e = 0;
    tcp_t s = tcp_new(fam);
    printf("%s tcp, new:", FAM[fam]);
    tcp_options_now(s);
    tcp_options_of(s);
    tcp_tcp_socket_drop_own(s);

    /* the backlog, before the socket listens and while it does */
    for (int st = ST_NEW; st <= ST_LISTENING; st += ST_LISTENING - ST_NEW) {
      s = state_make(fam, st);
      for (unsigned i = 0; i < sizeof backlogs / sizeof backlogs[0]; i++) {
        printf("  %s set-listen-backlog-size %llu: ", STATE[st],
               (unsigned long long)backlogs[i]);
        say(tcp_method_tcp_socket_set_listen_backlog_size(T(s), backlogs[i], &e), e);
        printf("\n");
      }
      state_drop(s);
    }

    /* what a listener was told is what the sockets it accepts have */
    listener_make(fam);
    must(tcp_method_tcp_socket_set_receive_buffer_size(T(lst[fam]), 50000, &e), e, "set");
    must(tcp_method_tcp_socket_set_send_buffer_size(T(lst[fam]), 60000, &e), e, "set");
    must(tcp_method_tcp_socket_set_hop_limit(T(lst[fam]), 42, &e), e, "set");
    must(tcp_method_tcp_socket_set_keep_alive_enabled(T(lst[fam]), true, &e), e, "set");
    must(tcp_method_tcp_socket_set_keep_alive_idle_time(T(lst[fam]), 77 * SECOND, &e), e, "set");
    must(tcp_method_tcp_socket_set_keep_alive_interval(T(lst[fam]), 11 * SECOND, &e), e, "set");
    must(tcp_method_tcp_socket_set_keep_alive_count(T(lst[fam]), 5, &e), e, "set");
    printf("%s tcp, a listener:", FAM[fam]);
    tcp_options_now(lst[fam]);
    s = state_make(fam, ST_ACCEPTED);
    printf("%s tcp, accepted from it:", FAM[fam]);
    tcp_options_now(s);
    printf("%s tcp, the socket that connected:", FAM[fam]);
    tcp_options_now(st_peer);
    tcp_options_of(s);
    state_drop(s);
    listener_drain(fam);
    tcp_tcp_socket_drop_own(lst[fam]);

    udp_t u = udp_new(fam);
    uint64_t w = 0;
    uint8_t h = 0;
    printf("%s udp, new:", FAM[fam]);
    if (udp_method_udp_socket_unicast_hop_limit(U(u), &h, &e)) printf(" hops %u", h);
    if (udp_method_udp_socket_receive_buffer_size(U(u), &w, &e))
      printf(" receive %llu", (unsigned long long)w);
    if (udp_method_udp_socket_send_buffer_size(U(u), &w, &e))
      printf(" send %llu", (unsigned long long)w);
    printf(" family %d\n", udp_method_udp_socket_address_family(U(u)));
    udp_opt_u64("receive-buffer-size", u, udp_method_udp_socket_set_receive_buffer_size,
                udp_method_udp_socket_receive_buffer_size, sizes, sizeof sizes / sizeof sizes[0]);
    udp_opt_u64("send-buffer-size", u, udp_method_udp_socket_set_send_buffer_size,
                udp_method_udp_socket_send_buffer_size, sizes, sizeof sizes / sizeof sizes[0]);
    for (unsigned i = 0; i < sizeof hops; i++) {
      uint8_t got = 0;
      printf("  unicast-hop-limit %u: ", hops[i]);
      say(udp_method_udp_socket_set_unicast_hop_limit(U(u), hops[i], &e), e);
      if (udp_method_udp_socket_unicast_hop_limit(U(u), &got, &e)) printf(", is %u\n", got);
      else printf(", is %s\n", ec(e));
    }
    udp_udp_socket_drop_own(u);
  }
}

/* ---- bytes through a connection */

typedef struct { tcp_t sock; in_t in; out_t out; } conn_t;

#define IN(c) streams_borrow_input_stream((c).in)
#define OUT(c) streams_borrow_output_stream((c).out)

/* a connection's two ends: who connected, and whom the listener accepted */
static void pair_make(int fam, conn_t *c, conn_t *a) {
  tcp_error_code_t e = 0;
  tcp_tuple2_own_input_stream_own_output_stream_t io;
  tcp_tuple3_own_tcp_socket_own_input_stream_own_output_stream_t got;
  c->sock = tcp_new(fam);
  must(tcp_method_tcp_socket_start_connect(T(c->sock), NET, &lst_addr[fam], &e), e,
       "start-connect");
  must(connect_wait(c->sock, &io, &e), e, "finish-connect");
  c->in = io.f0;
  c->out = io.f1;
  block(tcp_method_tcp_socket_subscribe(T(lst[fam])));
  must(tcp_method_tcp_socket_accept(T(lst[fam]), &got, &e), e, "accept");
  a->sock = got.f0;
  a->in = got.f1;
  a->out = got.f2;
}

static void conn_drop(conn_t *c) {
  streams_input_stream_drop_own(c->in);
  streams_output_stream_drop_own(c->out);
  tcp_tcp_socket_drop_own(c->sock);
}

/* a stream's error: closed, or failed -- and then whether the error is a
   file's, which no socket's is, and whether it has words for a person,
   which are the host's own */
static void say_stream(bool ok, streams_stream_error_t *e) {
  if (ok) {
    printf("ok");
  } else if (e->tag == STREAMS_STREAM_ERROR_CLOSED) {
    printf("closed");
  } else {
    filesystem_error_code_t fe = 0;
    bool is = filesystem_filesystem_error_code(io_error_borrow_error(e->val.last_operation_failed),
                                               &fe);
    wasip2_string_t words = { 0, 0 };
    io_error_method_error_to_debug_string(io_error_borrow_error(e->val.last_operation_failed),
                                          &words);
    printf("last-operation-failed (a file's: %d, in words: %d)", is, words.len > 0);
    if (words.len) free(words.ptr);
    io_error_error_drop_own(e->val.last_operation_failed);
  }
}

static void say_bytes(const wasip2_list_u8_t *l) {
  printf("%u \"", (unsigned)l->len);
  for (size_t i = 0; i < l->len && i < 48; i++) {
    uint8_t c = l->ptr[i];
    if (c >= 0x20 && c < 0x7f && c != '"') putchar(c);
    else printf("\\x%02x", c);
  }
  printf("\"");
}

static void wait_in(conn_t *c) { block(streams_method_input_stream_subscribe(IN(*c))); }
static void wait_out(conn_t *c) { block(streams_method_output_stream_subscribe(OUT(*c))); }

/* what may be written, once something may be or the stream is closed */
static void do_check(const char *who, conn_t *c) {
  streams_stream_error_t se;
  uint64_t n = 0;
  bool ok;
  do {
    wait_out(c);
    ok = streams_method_output_stream_check_write(OUT(*c), &n, &se);
  } while (ok && !n);
  printf("%s check-write: ", who);
  if (ok) printf("%llu\n", (unsigned long long)n);
  else { say_stream(ok, &se); printf("\n"); }
}

static void do_write(const char *who, conn_t *c, const char *text) {
  streams_stream_error_t se;
  wasip2_list_u8_t l = { (uint8_t *)text, strlen(text) };
  printf("%s write \"%s\": ", who, text);
  say_stream(streams_method_output_stream_write(OUT(*c), &l, &se), &se);
  printf("\n");
}

/* a read of bytes that were sent: until it has some, or the stream ends */
static void do_read(const char *who, conn_t *c, uint64_t len, bool wait) {
  streams_stream_error_t se;
  wasip2_list_u8_t l = { 0, 0 };
  bool ok;
  for (;;) {
    if (!wait && len) wait_in(c);
    ok = wait ? streams_method_input_stream_blocking_read(IN(*c), len, &l, &se)
              : streams_method_input_stream_read(IN(*c), len, &l, &se);
    if (!ok || l.len || !len) break;
  }
  printf("%s %s %llu: ", who, wait ? "blocking-read" : "read", (unsigned long long)len);
  if (ok) { say_bytes(&l); if (l.len) free(l.ptr); }
  else say_stream(ok, &se);
  printf("\n");
}

/* a read where nothing was sent: it does not wait, and has no bytes */
static void do_read_nothing(const char *who, conn_t *c, uint64_t len) {
  streams_stream_error_t se;
  wasip2_list_u8_t l = { 0, 0 };
  bool ok = streams_method_input_stream_read(IN(*c), len, &l, &se);
  printf("%s read %llu of nothing: ", who, (unsigned long long)len);
  if (ok) { say_bytes(&l); if (l.len) free(l.ptr); }
  else say_stream(ok, &se);
  printf("\n");
}

/* n bytes of a pattern through the connection, written as the stream
   permits and read as they come, by the one thread there is */
static void transfer(conn_t *from, conn_t *to, uint64_t n, bool shut) {
  streams_stream_error_t se;
  uint64_t sent = 0, got = 0, sum_out = 0, sum_in = 0, most = 0;
  uint8_t *buf = malloc(4 << 20);
  bool closed = false;
  while (got < n || (shut && !closed)) {
    bool moved = false;
    uint64_t permit = 0;
    if (sent < n) {
      if (!streams_method_output_stream_check_write(OUT(*from), &permit, &se)) {
        printf("transfer: check-write: ");
        say_stream(false, &se);
        printf("\n");
        break;
      }
      if (permit > most) most = permit;
      if (permit) {
        uint64_t k = n - sent < permit ? n - sent : permit;
        for (uint64_t i = 0; i < k; i++) {
          buf[i] = (uint8_t)((sent + i) * 2654435761u >> 24);
          sum_out = sum_out * 31 + buf[i];
        }
        wasip2_list_u8_t l = { buf, k };
        if (!streams_method_output_stream_write(OUT(*from), &l, &se)) {
          printf("transfer: write: ");
          say_stream(false, &se);
          printf("\n");
          break;
        }
        sent += k;
        moved = true;
        if (sent == n && shut) {
          tcp_error_code_t e = 0;
          /* said while the last write may still be under way: the bytes
             come first, the end after them */
          printf("transfer: shutdown send: ");
          say(tcp_method_tcp_socket_shutdown(T(from->sock), TCP_SHUTDOWN_TYPE_SEND, &e), e);
          printf("\n");
        }
      }
    }
    wasip2_list_u8_t l = { 0, 0 };
    if (!streams_method_input_stream_read(IN(*to), 1 << 20, &l, &se)) {
      if (se.tag == STREAMS_STREAM_ERROR_CLOSED) closed = true;
      else { printf("transfer: read: "); say_stream(false, &se); printf("\n"); }
      if (!shut || got < n) break;
      continue;
    }
    for (size_t i = 0; i < l.len; i++) sum_in = sum_in * 31 + l.ptr[i];
    got += l.len;
    if (l.len) { moved = true; free(l.ptr); }
    if (!moved) {
      /* nothing to do now: until there is something to read, or -- while
         there is something left to write -- room to write it */
      poll_own_pollable_t pi = streams_method_input_stream_subscribe(IN(*to));
      poll_own_pollable_t po = streams_method_output_stream_subscribe(OUT(*from));
      poll_borrow_pollable_t two[2] = { poll_borrow_pollable(pi), poll_borrow_pollable(po) };
      poll_list_borrow_pollable_t list = { two, sent < n ? 2 : 1 };
      wasip2_list_u32_t ready;
      poll_poll(&list, &ready);
      free(ready.ptr);
      poll_pollable_drop_own(pi);
      poll_pollable_drop_own(po);
    }
  }
  free(buf);
  printf("transfer of %llu: sent %llu, received %llu, the same bytes: %d, largest permit %llu"
         ", closed after: %d\n",
         (unsigned long long)n, (unsigned long long)sent, (unsigned long long)got,
         sum_out == sum_in, (unsigned long long)most, closed);
}

/* An IPv6 socket is one of IPv6 alone: what listens at every IPv6 address
   is not there for a connection over IPv4. */
static void v6_only(void) {
  tcp_error_code_t e = 0;
  tcp_tuple2_own_input_stream_own_output_stream_t io;
  addr_t all = v6(0, 0, 0, 0, 0, 0, 0, 0, 0), at;
  tcp_t l = tcp_new(1), c = tcp_new(0);
  must(tcp_method_tcp_socket_start_bind(T(l), NET, &all, &e), e, "start-bind");
  must(tcp_method_tcp_socket_finish_bind(T(l), &e), e, "finish-bind");
  must(tcp_method_tcp_socket_start_listen(T(l), &e), e, "start-listen");
  must(tcp_method_tcp_socket_finish_listen(T(l), &e), e, "finish-listen");
  must(tcp_method_tcp_socket_local_address(T(l), &at, &e), e, "local-address");
  addr_t to = v4(127, 0, 0, 1, port_of(&at));
  must(tcp_method_tcp_socket_start_connect(T(c), NET, &to, &e), e, "start-connect");
  bool ok = connect_wait(c, &io, &e);
  printf("a listener at every IPv6 address, connected to over IPv4: ");
  say(ok, e);
  printf("\n");
  if (ok) {
    streams_input_stream_drop_own(io.f0);
    streams_output_stream_drop_own(io.f1);
  }
  tcp_tcp_socket_drop_own(c);
  tcp_tcp_socket_drop_own(l);
}

static void io(void) {
  if (have_v6) v6_only();
  for (int fam = 0; fam < 2; fam++) {
    if (fam && !have_v6) break;
    streams_stream_error_t se;
    tcp_error_code_t e = 0;
    conn_t c, a;
    uint64_t n = 0;
    bool ok;
    printf("-- %s\n", FAM[fam]);
    listener_make(fam);
    pair_make(fam, &c, &a);

    /* a write is of what check-write permitted; nothing needs no permit */
    do_write("client", &c, "");
    do_check("client", &c);
    do_write("client", &c, "hello");
    do_write("client", &c, "");
    printf("client flush: ");
    say_stream(streams_method_output_stream_flush(OUT(c), &se), &se);
    printf("\nclient blocking-flush: ");
    say_stream(streams_method_output_stream_blocking_flush(OUT(c), &se), &se);
    printf("\n");
    do_read("server", &a, 3, false);
    /* more than any read is of is asked for, and what there is comes */
    do_read("server", &a, 1ull << 62, false);
    do_read_nothing("server", &a, 100);
    /* a write of nothing spends no permit either: the write after it is the
       one that was asked for */
    do_check("client", &c);
    do_write("client", &c, "");
    do_write("client", &c, "!");
    do_read("server", &a, 100, false);
    do_read_nothing("server", &a, 100);
    do_read_nothing("server", &a, 0);
    printf("server input ready: %d\n",
           ready_now(streams_method_input_stream_subscribe(IN(a))));

    /* the other way, and the reads that wait */
    do_check("server", &a);
    do_write("server", &a, "0123456789");
    do_read("client", &c, 4, true);
    do_read("client", &c, 0, true);
    do ok = streams_method_input_stream_blocking_skip(IN(c), 2, &n, &se);
    while (ok && !n);
    printf("client blocking-skip 2: %llu\n", (unsigned long long)n);
    do {
      wait_in(&c);
      ok = streams_method_input_stream_skip(IN(c), 3, &n, &se);
    } while (ok && !n);
    printf("client skip 3: %llu\n", (unsigned long long)n);
    do_read("client", &c, 100, false);
    ok = streams_method_input_stream_skip(IN(c), 3, &n, &se);
    printf("client skip 3 of nothing: ");
    if (ok) printf("%llu\n", (unsigned long long)n);
    else { say_stream(ok, &se); printf("\n"); }

    /* the calls that wait for the permit themselves */
    {
      wasip2_list_u8_t l = { (uint8_t *)"abc", 3 };
      printf("client blocking-write-and-flush: ");
      say_stream(streams_method_output_stream_blocking_write_and_flush(OUT(c), &l, &se), &se);
      printf("\n");
      l.len = 0;
      printf("client blocking-write-and-flush of nothing: ");
      say_stream(streams_method_output_stream_blocking_write_and_flush(OUT(c), &l, &se), &se);
      printf("\n");
      do_read("server", &a, 100, true);
      printf("client blocking-write-zeroes-and-flush 5: ");
      say_stream(streams_method_output_stream_blocking_write_zeroes_and_flush(OUT(c), 5, &se),
                 &se);
      printf("\n");
      do_read("server", &a, 100, true);
      /* write-zeroes asks for its own permit, whatever was left */
      printf("client write-zeroes 4: ");
      say_stream(streams_method_output_stream_write_zeroes(OUT(c), 4, &se), &se);
      printf("\nclient write-zeroes 0: ");
      say_stream(streams_method_output_stream_write_zeroes(OUT(c), 0, &se), &se);
      printf("\n");
      do_read("server", &a, 100, true);
    }

    /* from one connection's input to its output, and back to who sent it */
    do_check("client", &c);
    do_write("client", &c, "to be echoed");
    do {
      wait_in(&a);
      wait_out(&a);
      ok = streams_method_output_stream_splice(OUT(a), IN(a), 5, &n, &se);
    } while (ok && !n);
    printf("server splice 5: %llu\n", (unsigned long long)n);
    do ok = streams_method_output_stream_blocking_splice(OUT(a), IN(a), 100, &n, &se);
    while (ok && !n);
    printf("server blocking-splice 100: %llu\n", (unsigned long long)n);
    ok = streams_method_output_stream_splice(OUT(a), IN(a), 100, &n, &se);
    printf("server splice of nothing: ");
    if (ok) printf("%llu\n", (unsigned long long)n);
    else { say_stream(ok, &se); printf("\n"); }
    ok = streams_method_output_stream_splice(OUT(a), IN(a), 0, &n, &se);
    printf("server splice 0: ");
    if (ok) printf("%llu\n", (unsigned long long)n);
    else { say_stream(ok, &se); printf("\n"); }
    do_read("client", &c, 5, true);
    do_read("client", &c, 100, true);

    /* more than the kernel takes at once, both ways at once */
    transfer(&c, &a, 5000000, false);
    transfer(&a, &c, 300000, false);

    /* the streams gone, the connection is still the sockets' */
    conn_drop(&c);
    conn_drop(&a);

    /* one side stops sending: the other reads to the end, and may still
       send */
    pair_make(fam, &c, &a);
    do_check("client", &c);
    do_write("client", &c, "last words");
    printf("client shutdown send: ");
    say(tcp_method_tcp_socket_shutdown(T(c.sock), TCP_SHUTDOWN_TYPE_SEND, &e), e);
    printf("\nclient shutdown send again: ");
    say(tcp_method_tcp_socket_shutdown(T(c.sock), TCP_SHUTDOWN_TYPE_SEND, &e), e);
    printf("\n");
    do_check("client", &c);
    do_write("client", &c, "more");
    do_write("client", &c, "");
    printf("client flush: ");
    say_stream(streams_method_output_stream_flush(OUT(c), &se), &se);
    printf("\nclient blocking-flush: ");
    say_stream(streams_method_output_stream_blocking_flush(OUT(c), &se), &se);
    printf("\nclient write-zeroes 1: ");
    say_stream(streams_method_output_stream_write_zeroes(OUT(c), 1, &se), &se);
    printf("\nclient output ready: %d\n",
           ready_now(streams_method_output_stream_subscribe(OUT(c))));
    do_read("server", &a, 100, true);
    do_read("server", &a, 100, true);
    do_read("server", &a, 100, false);
    do_read_nothing("server", &a, 0);
    ok = streams_method_input_stream_blocking_skip(IN(a), 1, &n, &se);
    printf("server blocking-skip at the end: ");
    say_stream(ok, &se);
    printf("\n");
    do_check("server", &a);
    do_write("server", &a, "heard");
    do_read("client", &c, 100, true);
    printf("server shutdown both: ");
    say(tcp_method_tcp_socket_shutdown(T(a.sock), TCP_SHUTDOWN_TYPE_BOTH, &e), e);
    printf("\n");
    do_read("client", &c, 100, true);
    do_check("server", &a);
    conn_drop(&c);
    conn_drop(&a);

    /* a side that stops receiving reads no more */
    pair_make(fam, &c, &a);
    printf("client shutdown receive: ");
    say(tcp_method_tcp_socket_shutdown(T(c.sock), TCP_SHUTDOWN_TYPE_RECEIVE, &e), e);
    printf("\n");
    do_read_nothing("client", &c, 100);
    do_read("client", &c, 100, true);
    do_read("client", &c, 0, true);
    printf("client input ready: %d\n",
           ready_now(streams_method_input_stream_subscribe(IN(c))));
    do_check("client", &c);
    do_write("client", &c, "still");
    do_read("server", &a, 100, true);
    conn_drop(&c);
    conn_drop(&a);

    /* the end said while bytes are still on their way: they arrive, and
       then the end */
    pair_make(fam, &c, &a);
    transfer(&c, &a, 3000000, true);
    do_check("client", &c);
    conn_drop(&c);
    conn_drop(&a);

    /* The peer gone altogether: reads end, and writes find out -- after
       the first, which the system takes and the peer's answers with a
       reset.  A write that meets the reset on its way in is told one thing
       or another, as the system pleases, so the reset is given the time to
       arrive before the next. */
    pair_make(fam, &c, &a);
    conn_drop(&a);
    do_read("client", &c, 100, true);
    do_read("client", &c, 100, true);
    do_check("client", &c);
    do_write("client", &c, "x");
    block(monotonic_clock_subscribe_duration(100000000));
    for (int i = 0; i < 100000; i++) {
      wasip2_list_u8_t l = { (uint8_t *)"x", 1 };
      wait_out(&c);
      if (!streams_method_output_stream_check_write(OUT(c), &n, &se)) {
        printf("client check-write, the peer gone: ");
        say_stream(false, &se);
        printf("\n");
        break;
      }
      if (n && !streams_method_output_stream_write(OUT(c), &l, &se)) {
        printf("client write, the peer gone: ");
        say_stream(false, &se);
        printf("\n");
        break;
      }
    }
    do_check("client", &c);
    do_write("client", &c, "");
    conn_drop(&c);

    /* The peer gone with a byte it never read: the system resets the
       connection, at once or when more arrives, and a read or a write is
       told so -- which of the two, and when, is the system's; that the
       error is no file's is the host's.  The system is given the time to
       have done its part before each step. */
    pair_make(fam, &c, &a);
    do_check("client", &c);
    do_write("client", &c, "x");
    block(monotonic_clock_subscribe_duration(100000000));
    conn_drop(&a);
    block(monotonic_clock_subscribe_duration(100000000));
    do_check("client", &c);
    do_write("client", &c, "y");
    block(monotonic_clock_subscribe_duration(100000000));
    do_read("client", &c, 100, true);
    do_read("client", &c, 100, true);
    do_check("client", &c);
    do_write("client", &c, "z");
    conn_drop(&c);

    /* a connection's bytes to the program's own output, by the host */
    pair_make(fam, &c, &a);
    do_check("server", &a);
    do_write("server", &a, "spliced to stdout\n");
    fflush(stdout);
    {
      stdout_own_output_stream_t so = stdout_get_stdout();
      do ok = streams_method_output_stream_blocking_splice(streams_borrow_output_stream(so),
                                                           IN(c), 100, &n, &se);
      while (ok && !n);
      streams_output_stream_drop_own(so);
      printf("blocking-splice to stdout: %llu\n", (unsigned long long)n);
    }
    conn_drop(&c);
    conn_drop(&a);

    /* where the peer is: said once, it is known for good -- the host may
       have nothing to say of a connection that is shut */
    for (int asked = 1; asked >= 0; asked--) {
      addr_t got;
      pair_make(fam, &c, &a);
      printf("client remote-address, %s: ", asked ? "asked before the shutdown" : "not asked before");
      if (asked) {
        ok = tcp_method_tcp_socket_remote_address(T(c.sock), &got, &e);
        if (ok) put_addr(&got, false);
        else say(ok, e);
        printf(", and after: ");
      }
      must(tcp_method_tcp_socket_shutdown(T(c.sock), TCP_SHUTDOWN_TYPE_BOTH, &e), e, "shutdown");
      ok = tcp_method_tcp_socket_remote_address(T(c.sock), &got, &e);
      if (ok) put_addr(&got, false);
      else say(ok, e);
      printf("\n");
      conn_drop(&c);
      conn_drop(&a);
    }

    /* a write the kernel did not take whole is done when the peer has read
       it, whether or not anybody waited for the stream: the next
       check-write permits again */
    {
      tcp_tuple2_own_input_stream_own_output_stream_t cio;
      tcp_tuple3_own_tcp_socket_own_input_stream_own_output_stream_t got;
      c.sock = tcp_new(fam);
      must(tcp_method_tcp_socket_set_send_buffer_size(T(c.sock), 65536, &e), e, "set");
      must(tcp_method_tcp_socket_start_connect(T(c.sock), NET, &lst_addr[fam], &e), e,
           "start-connect");
      must(connect_wait(c.sock, &cio, &e), e, "finish-connect");
      c.in = cio.f0;
      c.out = cio.f1;
      block(tcp_method_tcp_socket_subscribe(T(lst[fam])));
      must(tcp_method_tcp_socket_accept(T(lst[fam]), &got, &e), e, "accept");
      a.sock = got.f0;
      a.in = got.f1;
      a.out = got.f2;
      do {
        wait_out(&c);
        must(streams_method_output_stream_check_write(OUT(c), &n, &se), 0, "check-write");
      } while (!n);
      uint64_t all = n, m = 0, had = 0;
      wasip2_list_u8_t l = { calloc(1, all), all };
      ok = streams_method_output_stream_write(OUT(c), &l, &se);
      bool ok2 = streams_method_output_stream_check_write(OUT(c), &m, &se);
      printf("a write of %llu with nobody reading: %d, check-write %d %llu", (unsigned long long)all,
             ok, ok2, (unsigned long long)m);
      free(l.ptr);
      while (had < all) {
        wasip2_list_u8_t r = { 0, 0 };
        if (!streams_method_input_stream_blocking_read(IN(a), 1 << 20, &r, &se)) break;
        had += r.len;
        if (r.len) free(r.ptr);
      }
      block(monotonic_clock_subscribe_duration(100000000));
      ok2 = streams_method_output_stream_check_write(OUT(c), &m, &se);
      printf(", read by the peer: %d, check-write then %d %llu\n", had == all, ok2,
             (unsigned long long)m);
      conn_drop(&c);
      conn_drop(&a);
    }

    /* A port a server has just left is taken again at once, though the
       connection it had there is not long over: the side that accepted
       closed first, and holds the port a while by the protocol's rules. */
    {
      wasip2_list_u8_t r = { 0, 0 };
      pair_make(fam, &c, &a);
      conn_drop(&a);
      bool at_end = !streams_method_input_stream_blocking_read(IN(c), 10, &r, &se);
      conn_drop(&c);
      block(monotonic_clock_subscribe_duration(50000000));
      listener_drain(fam);
      tcp_tcp_socket_drop_own(lst[fam]);
      tcp_t again = tcp_new(fam);
      printf("the listener's port, after it: the client saw the end %d, start-bind ", at_end);
      say(tcp_method_tcp_socket_start_bind(T(again), NET, &lst_addr[fam], &e), e);
      printf("\n");
      tcp_tcp_socket_drop_own(again);
    }
  }
}

/* ---- datagrams */

typedef struct {
  udp_t sock;
  udp_own_incoming_datagram_stream_t in;
  udp_own_outgoing_datagram_stream_t out;
  addr_t at;
} dgram_t;

#define DIN(d) udp_borrow_incoming_datagram_stream((d).in)
#define DOUT(d) udp_borrow_outgoing_datagram_stream((d).out)

static void dgram_bind(int fam, dgram_t *d) {
  udp_error_code_t e = 0;
  addr_t a = loopback(fam, 0);
  d->sock = udp_new(fam);
  must(udp_method_udp_socket_start_bind(U(d->sock), NET, &a, &e), e, "udp start-bind");
  must(udp_method_udp_socket_finish_bind(U(d->sock), &e), e, "udp finish-bind");
  must(udp_method_udp_socket_local_address(U(d->sock), &d->at, &e), e, "udp local-address");
}

/* Bound to a port by its number -- one that a socket just had and gave
   up: Linux takes the port a socket was given without asking for one away
   again when the socket's peer is taken away, and leaves one it asked for. */
static void dgram_bind_port(int fam, dgram_t *d) {
  udp_error_code_t e = 0;
  dgram_t was;
  dgram_bind(fam, &was);
  udp_udp_socket_drop_own(was.sock);
  d->sock = udp_new(fam);
  must(udp_method_udp_socket_start_bind(U(d->sock), NET, &was.at, &e), e, "udp start-bind");
  must(udp_method_udp_socket_finish_bind(U(d->sock), &e), e, "udp finish-bind");
  must(udp_method_udp_socket_local_address(U(d->sock), &d->at, &e), e, "udp local-address");
}

static bool dgram_stream(dgram_t *d, addr_t *peer, udp_error_code_t *e) {
  udp_tuple2_own_incoming_datagram_stream_own_outgoing_datagram_stream_t io;
  if (!udp_method_udp_socket_stream(U(d->sock), peer, &io, e)) return false;
  d->in = io.f0;
  d->out = io.f1;
  return true;
}

static void dgram_unstream(dgram_t *d) {
  udp_incoming_datagram_stream_drop_own(d->in);
  udp_outgoing_datagram_stream_drop_own(d->out);
}

static bool same_addr(const addr_t *a, const addr_t *b) {
  if (a->tag != b->tag || port_of(a) != port_of(b)) return false;
  return a->tag ? !memcmp(&a->val.ipv6.address, &b->val.ipv6.address, 16)
                : !memcmp(&a->val.ipv4.address, &b->val.ipv4.address, 4);
}

static udp_outgoing_datagram_t dgram(const char *text, size_t len, const addr_t *to) {
  udp_outgoing_datagram_t d;
  memset(&d, 0, sizeof d);
  d.data.ptr = (uint8_t *)text;
  d.data.len = len;
  if (to) {
    d.remote_address.is_some = true;
    d.remote_address.val = *to;
  }
  return d;
}

/* a send of some datagrams, after asking how many may be sent */
static void do_send(const char *what, dgram_t *d, udp_outgoing_datagram_t *list, size_t n) {
  udp_error_code_t e = 0;
  uint64_t permit = 0, sent = 0;
  udp_list_outgoing_datagram_t l = { list, n };
  bool ok = udp_method_outgoing_datagram_stream_check_send(DOUT(*d), &permit, &e);
  printf("%s: check-send ", what);
  if (ok) printf("%llu", (unsigned long long)permit);
  else say(ok, e);
  ok = udp_method_outgoing_datagram_stream_send(DOUT(*d), &l, &sent, &e);
  printf(", send ");
  if (ok) printf("%llu\n", (unsigned long long)sent);
  else { say(ok, e); printf("\n"); }
}

/* What a socket has received, and from which of the sockets here: asked
   for max at a time until `want` of them have come, which were sent. */
static void do_receive(const char *what, dgram_t *d, uint64_t max, unsigned want, dgram_t *all,
                       const char *const *names, int nall) {
  udp_error_code_t e = 0;
  unsigned have = 0;
  printf("%s: receive %llu:", what, (unsigned long long)max);
  do {
    udp_list_incoming_datagram_t l = { 0, 0 };
    if (want) block(udp_method_incoming_datagram_stream_subscribe(DIN(*d)));
    /* no more than are still to come, so that none is taken from the
       call after this one */
    uint64_t ask = want && want - have < max ? want - have : max;
    if (!udp_method_incoming_datagram_stream_receive(DIN(*d), ask, &l, &e)) {
      printf(" %s\n", ec(e));
      return;
    }
    if (l.len > ask) printf(" (%u at once)", (unsigned)l.len);
    for (size_t i = 0; i < l.len; i++) {
      const char *from = "?";
      for (int k = 0; k < nall; k++)
        if (same_addr(&l.ptr[i].remote_address, &all[k].at)) from = names[k];
      printf(" [");
      say_bytes(&l.ptr[i].data);
      printf(" from %s]", from);
      if (l.ptr[i].data.len) free(l.ptr[i].data.ptr);
    }
    have += l.len;
    if (l.len) free(l.ptr);
  } while (have < want);
  printf(" %u in all\n", have);
}

static void udp(void) {
  static const char *const names[3] = { "a", "b", "c" };
  for (int fam = 0; fam < 2; fam++) {
    if (fam && !have_v6) break;
    udp_error_code_t e = 0;
    addr_t got;
    dgram_t d[3];
    udp_outgoing_datagram_t list[20];
    bool ok;
    printf("-- %s\n", FAM[fam]);

    /* the states of a datagram socket */
    udp_t s = udp_new(fam);
    addr_t la = loopback(fam, 0);
    printf("new: local-address ");
    say(udp_method_udp_socket_local_address(U(s), &got, &e), e);
    printf(", remote-address ");
    say(udp_method_udp_socket_remote_address(U(s), &got, &e), e);
    printf(", finish-bind ");
    say(udp_method_udp_socket_finish_bind(U(s), &e), e);
    {
      udp_tuple2_own_incoming_datagram_stream_own_outgoing_datagram_stream_t io;
      printf(", stream ");
      say(udp_method_udp_socket_stream(U(s), NULL, &io, &e), e);
    }
    printf(", ready %d\n", ready_now(udp_method_udp_socket_subscribe(U(s))));
    printf("start-bind ");
    say(udp_method_udp_socket_start_bind(U(s), NET, &la, &e), e);
    printf(", again ");
    say(udp_method_udp_socket_start_bind(U(s), NET, &la, &e), e);
    printf(", local-address ");
    ok = udp_method_udp_socket_local_address(U(s), &got, &e);
    if (ok) put_addr(&got, false);
    else say(ok, e);
    printf(", finish-bind ");
    say(udp_method_udp_socket_finish_bind(U(s), &e), e);
    printf(", again ");
    say(udp_method_udp_socket_finish_bind(U(s), &e), e);
    printf(", start-bind ");
    say(udp_method_udp_socket_start_bind(U(s), NET, &la, &e), e);
    printf(", remote-address ");
    say(udp_method_udp_socket_remote_address(U(s), &got, &e), e);
    printf(", family %d\n", udp_method_udp_socket_address_family(U(s)));
    udp_udp_socket_drop_own(s);

    for (int i = 0; i < 3; i++) {
      if (i) dgram_bind(fam, &d[i]);
      else dgram_bind_port(fam, &d[i]);
      must(dgram_stream(&d[i], NULL, &e), e, "stream");
    }
    addr_t other = loopback(!fam, 9), port0 = with_port(d[1].at, 0);
    addr_t nowhere = wildcard(fam, 9);

    /* to whoever each datagram says */
    list[0] = dgram("one", 3, &d[1].at);
    do_send("a to b", &d[0], list, 1);
    do_receive("b", &d[1], 10, 1, d, names, 3);
    do_receive("b, nothing there", &d[1], 10, 0, d, names, 3);
    list[0] = dgram("x", 1, &d[1].at);
    list[1] = dgram("yy", 2, &d[2].at);
    list[2] = dgram("", 0, &d[1].at);
    list[3] = dgram("zzzz", 4, &d[1].at);
    do_send("a to b, c, b, b", &d[0], list, 4);
    do_receive("b, two", &d[1], 2, 2, d, names, 3);
    do_receive("b, none asked for", &d[1], 0, 0, d, names, 3);
    do_receive("b, the rest", &d[1], 100, 1, d, names, 3);
    do_receive("c", &d[2], 100, 1, d, names, 3);
    do_send("a, no datagrams", &d[0], list, 0);

    /* the ones that cannot be sent: only the first one's error is said,
       and after a datagram went none is */
    list[0] = dgram("lost", 4, NULL);
    do_send("a to nobody", &d[0], list, 1);
    list[0] = dgram("lost", 4, &other);
    do_send("a to the other family", &d[0], list, 1);
    list[0] = dgram("lost", 4, &port0);
    do_send("a to port 0", &d[0], list, 1);
    list[0] = dgram("lost", 4, &nowhere);
    do_send("a to no address", &d[0], list, 1);
    {
      static char big[65536];
      list[0] = dgram(big, 65536, &d[1].at);
      do_send("a, 65536 bytes", &d[0], list, 1);
      /* fewer than a length can say, and more than a datagram can hold */
      list[0] = dgram(big, 65530, &d[1].at);
      do_send("a, 65530 bytes", &d[0], list, 1);
      list[0] = dgram(big, 1000, &d[1].at);
      do_send("a, 1000 bytes", &d[0], list, 1);
      do_receive("b", &d[1], 10, 1, d, names, 3);
    }
    list[0] = dgram("kept", 4, &d[1].at);
    list[1] = dgram("lost", 4, NULL);
    list[2] = dgram("unsent", 6, &d[1].at);
    do_send("a to b, nobody, b", &d[0], list, 3);
    list[0] = dgram("lost", 4, NULL);
    list[1] = dgram("unsent", 6, &d[1].at);
    do_send("a to nobody, b", &d[0], list, 2);
    do_receive("b", &d[1], 10, 1, d, names, 3);
    do_receive("b, no more", &d[1], 10, 0, d, names, 3);
    for (int i = 0; i < 16; i++) list[i] = dgram("sixteen", 7, &d[1].at);
    do_send("a to b, 16", &d[0], list, 16);
    do_receive("b", &d[1], 3, 3, d, names, 3);
    do_receive("b", &d[1], 100, 13, d, names, 3);

    /* more waiting than one call gives: sixteen, and then the rest */
    for (int i = 0; i < 16; i++) list[i] = dgram("more", 4, &d[1].at);
    do_send("a to b, 16", &d[0], list, 16);
    do_send("a to b, 4 more", &d[0], list, 4);
    block(monotonic_clock_subscribe_duration(100000000));
    for (int round = 0; round < 2; round++) {
      udp_list_incoming_datagram_t l = { 0, 0 };
      ok = udp_method_incoming_datagram_stream_receive(DIN(d[1]), 100, &l, &e);
      printf("b, %s: receive 100: ", round ? "the rest" : "twenty waiting");
      if (ok) printf("%u at once\n", (unsigned)l.len);
      else { say(ok, e); printf("\n"); }
      for (size_t i = 0; ok && i < l.len; i++)
        if (l.ptr[i].data.len) free(l.ptr[i].data.ptr);
      if (ok && l.len) free(l.ptr);
    }

    /* a send of no datagrams spends nothing: the one after it is still
       within what check-send said */
    {
      udp_list_outgoing_datagram_t none = { list, 0 }, one = { list, 1 };
      uint64_t permit = 0, sent = 0;
      list[0] = dgram("after none", 10, &d[1].at);
      udp_method_outgoing_datagram_stream_check_send(DOUT(d[0]), &permit, &e);
      ok = udp_method_outgoing_datagram_stream_send(DOUT(d[0]), &none, &sent, &e);
      printf("a, none and then one, asked once: send ");
      if (ok) printf("%llu", (unsigned long long)sent);
      else say(ok, e);
      ok = udp_method_outgoing_datagram_stream_send(DOUT(d[0]), &one, &sent, &e);
      printf(", send ");
      if (ok) printf("%llu\n", (unsigned long long)sent);
      else { say(ok, e); printf("\n"); }
      do_receive("b", &d[1], 10, 1, d, names, 3);
    }

    /* a socket with a peer: to it alone, from it alone -- a datagram of
       somebody else's that was waiting when the peer was named is none of
       the stream's either */
    list[0] = dgram("early, from c", 13, &d[0].at);
    do_send("c to a, before a has a peer", &d[2], list, 1);
    block(udp_method_incoming_datagram_stream_subscribe(DIN(d[0])));
    dgram_unstream(&d[0]);
    must(dgram_stream(&d[0], &d[1].at, &e), e, "stream to b");
    ok = udp_method_udp_socket_remote_address(U(d[0].sock), &got, &e);
    printf("a, connected to b: remote-address %s\n",
           ok && same_addr(&got, &d[1].at) ? "b" : ok ? "?" : ec(e));
    list[0] = dgram("to my peer", 10, NULL);
    list[1] = dgram("by name", 7, &d[1].at);
    do_send("a to its peer, twice", &d[0], list, 2);
    do_receive("b", &d[1], 10, 2, d, names, 3);
    list[0] = dgram("lost", 4, &d[2].at);
    do_send("a to c", &d[0], list, 1);
    {
      /* the peer's port at another host, and the peer by an address that
         says more than the host does of it */
      addr_t x = d[1].at;
      if (fam) x.val.ipv6.address.f7 = 2;
      else x.val.ipv4.address.f3 = 2;
      list[0] = dgram("lost", 4, &x);
      do_send("a to its peer's port at another host", &d[0], list, 1);
      if (fam) {
        x = d[1].at;
        x.val.ipv6.flow_info = 5;
        list[0] = dgram("lost", 4, &x);
        do_send("a to its peer, with a flow", &d[0], list, 1);
        x = d[1].at;
        x.val.ipv6.scope_id = 7;
        list[0] = dgram("lost", 4, &x);
        do_send("a to its peer, with a scope", &d[0], list, 1);
      }
    }
    list[0] = dgram("from c", 6, &d[0].at);
    do_send("c to a", &d[2], list, 1);
    list[0] = dgram("from b", 6, &d[0].at);
    do_send("b to a", &d[1], list, 1);
    do_receive("a", &d[0], 10, 1, d, names, 3);
    do_receive("a, no more", &d[0], 10, 0, d, names, 3);

    /* another peer, and none again */
    dgram_unstream(&d[0]);
    must(dgram_stream(&d[0], &d[2].at, &e), e, "stream to c");
    ok = udp_method_udp_socket_remote_address(U(d[0].sock), &got, &e);
    printf("a, connected to c: remote-address %s\n",
           ok && same_addr(&got, &d[2].at) ? "c" : ok ? "?" : ec(e));
    list[0] = dgram("to c now", 8, NULL);
    do_send("a to its peer", &d[0], list, 1);
    do_receive("c", &d[2], 10, 1, d, names, 3);
    dgram_unstream(&d[0]);
    {
      /* a peer that cannot be one leaves the socket as it was */
      udp_tuple2_own_incoming_datagram_stream_own_outgoing_datagram_stream_t io;
      printf("a, stream to port 0: ");
      say(udp_method_udp_socket_stream(U(d[0].sock), &port0, &io, &e), e);
      ok = udp_method_udp_socket_remote_address(U(d[0].sock), &got, &e);
      printf(", remote-address %s\n", ok && same_addr(&got, &d[2].at) ? "c" : ok ? "?" : ec(e));
    }
    must(dgram_stream(&d[0], NULL, &e), e, "stream to none");
    printf("a, connected to none: remote-address ");
    say(udp_method_udp_socket_remote_address(U(d[0].sock), &got, &e), e);
    /* what the system leaves of the address is the system's; the port it
       leaves, since the socket asked for it by number */
    ok = udp_method_udp_socket_local_address(U(d[0].sock), &got, &e);
    printf(", local-address ");
    if (ok) put_addr(&got, false);
    else say(ok, e);
    printf(", the port it had: %d\n", ok && port_of(&got) == port_of(&d[0].at));
    list[0] = dgram("from b again", 12, &d[0].at);
    do_send("b to a", &d[1], list, 1);
    do_receive("a", &d[0], 10, 1, d, names, 3);
    do_receive("a, no more", &d[0], 10, 0, d, names, 3);
    list[0] = dgram("free again", 10, &d[2].at);
    do_send("a to c", &d[0], list, 1);
    do_receive("c", &d[2], 10, 1, d, names, 3);

    /* the pollables: a socket's is ready, an outgoing stream's when a
       datagram can be sent, an incoming one's when one is there */
    block(udp_method_udp_socket_subscribe(U(d[0].sock)));
    block(udp_method_outgoing_datagram_stream_subscribe(DOUT(d[0])));
    printf("pollables: socket %d, in %d", ready_now(udp_method_udp_socket_subscribe(U(d[0].sock))),
           ready_now(udp_method_incoming_datagram_stream_subscribe(DIN(d[0]))));
    list[0] = dgram("!", 1, &d[0].at);
    {
      udp_list_outgoing_datagram_t l = { list, 1 };
      uint64_t n = 0;
      udp_method_outgoing_datagram_stream_check_send(DOUT(d[1]), &n, &e);
      udp_method_outgoing_datagram_stream_send(DOUT(d[1]), &l, &n, &e);
    }
    block(udp_method_incoming_datagram_stream_subscribe(DIN(d[0])));
    printf(", in with a datagram %d\n",
           ready_now(udp_method_incoming_datagram_stream_subscribe(DIN(d[0]))));

    for (int i = 0; i < 3; i++) {
      dgram_unstream(&d[i]);
      udp_udp_socket_drop_own(d[i].sock);
    }
  }
}

/* ---- names */

static bool in_order;   /* the addresses as they come, not sorted */

static void lookup_one(const char *name, size_t len) {
  ip_name_lookup_own_resolve_address_stream_t r;
  ip_name_lookup_error_code_t e = 0;
  wasip2_string_t s = { (uint8_t *)name, len };
  printf("\"");
  for (size_t i = 0; i < len && i < 40; i++) {
    uint8_t c = (uint8_t)name[i];
    if (c >= 0x20 && c < 0x7f) putchar(c);
    else printf("\\x%02x", c);
  }
  printf("\"%s: ", len > 40 ? "..." : "");
  if (!ip_name_lookup_resolve_addresses(network_borrow_network(net), &s, &r, &e)) {
    printf("%s\n", ec(e));
    return;
  }
  ip_name_lookup_borrow_resolve_address_stream_t b =
      ip_name_lookup_borrow_resolve_address_stream(r);
  block(ip_name_lookup_method_resolve_address_stream_subscribe(b));
  /* the addresses in an order of this program's, IPv4 first: the order
     they come in is the resolver's, and not the same twice */
  char found[2][40][48];
  int nfound[2] = { 0, 0 };
  const char *end = "";
  for (int i = 0; i < 40; i++) {
    ip_name_lookup_option_ip_address_t a;
    if (!ip_name_lookup_method_resolve_address_stream_resolve_next_address(b, &a, &e)) {
      /* a lookup that failed says so every time */
      ip_name_lookup_error_code_t e2 = 0;
      bool again = ip_name_lookup_method_resolve_address_stream_resolve_next_address(b, &a, &e2);
      printf("%s%s", ec(e), !again && e2 == e ? " (and again)" : " (then not)");
      break;
    }
    if (!a.is_some) {
      bool again = ip_name_lookup_method_resolve_address_stream_resolve_next_address(b, &a, &e);
      end = again && !a.is_some ? "." : "(an address after the end)";
      break;
    }
    int six = a.val.tag != NETWORK_IP_ADDRESS_IPV4;
    char now[48];
    char *to = in_order ? now : found[six][nfound[six]++];
    if (!six) {
      network_ipv4_address_t *v = &a.val.val.ipv4;
      snprintf(to, 48, "%d.%d.%d.%d", v->f0, v->f1, v->f2, v->f3);
    } else {
      network_ipv6_address_t *v = &a.val.val.ipv6;
      snprintf(to, 48, "[%x:%x:%x:%x:%x:%x:%x:%x]", v->f0, v->f1, v->f2, v->f3, v->f4, v->f5,
               v->f6, v->f7);
    }
    if (in_order) printf("%s ", to);
  }
  for (int six = 0; six < 2; six++) {
    qsort(found[six], nfound[six], 48, (int (*)(const void *, const void *))strcmp);
    for (int i = 0; i < nfound[six]; i++)
      if (!i || strcmp(found[six][i], found[six][i - 1])) printf("%s ", found[six][i]);
  }
  printf("%s\n", end);
  ip_name_lookup_resolve_address_stream_drop_own(r);
}

static void lookup(void) {
  /* Every one of these is an address, the machine's own name for itself,
     or no name at all: none is one a name server is asked about.  The
     names that are, are test/wasip2/fakedns.sh's, where the servers are
     the test's own. */
  static const char *const names[] = {
    "127.0.0.1", "1.2.3.4", "255.255.255.255", "0.0.0.0", "256.1.1.1", "1.2.3.256",
    "1.2.3", "1.2", "1", "1.2.3.4.5", "1.2.3.4.", ".1.2.3.4", "1..2.3",
    "0x7f.1", "0X7F.0.0.1", "0x7f000001", "0x", "0x.1", "1.0x", "0x100000000", "0xffffffff",
    "0x1.0x2.0x3.0x4", "017700000001", "0177.0.0.1", "08.1.1.1", "09", "00.00.00.00",
    "4294967295", "4294967296", "1.16777215", "1.16777216", "1.2.65535", "1.2.65536",
    "1.256.3", "99999999999999999999", "0x99999999999999999999", "+1.2.3.4", "a1.2.3.4",
    "0x10000000000000000", "18446744073709551616", "1.18446744073709551616",
    "::1", "::", "[::1]", "[::]", "[::1", "::1]", "[]", "[", "]", "[[::1]]", "[::1]x",
    "[1.2.3.4]", "1:2:3:4:5:6:7:8", "[1:2:3:4:5:6:7:8]", "1:2:3:4:5:6:7:8:9", "1:2:3:4:5:6:7",
    "1:2:3:4:5:6:7::", "::2:3:4:5:6:7:8", "1::8", "1:::8", "1::2::3", ":1", "1:", ":",
    ":::", "::ffff:1.2.3.4", "[::ffff:1.2.3.4]", "::1.2.3.4", "1:2:3:4:5:6:1.2.3.4",
    "1:2:3:4:5:1.2.3.4", "1:2:3:4:5:6:7:1.2.3.4", "::1.2.3", "::1.2.3.4.5", "::01.2.3.4",
    "::1.2.3.256", "::1.2.3.4:5", "::12345", "::fffff", "::FFFF:0:1", "[::ABCD]", "::g",
    "::1.2..4", "::1.2.3.", "::1.2x3.4", "::1:", "1:2:3:4:5:6:7:8:", "1:2:3:4::5:6:7:8",
    "::1:2:3:4:5:6:7:8", "x::1]",
    "fe80::1%1", "[fe80::1%1]", "[::1%25lo]", "::0x1", " ::1", "::1 ", "[::1]:80", "[::1].",
    "localhost", "LOCALHOST", "LocalHost", "local%68ost", "%6c%6F%63alhost", "%31.2.3.4",
    "%5b::1%5d", "%", "%z", "%4", "a%", "%00", "%20", "%25",
    "", " ", "a b", "a\tb", "a/b", "a\\b", "a:b", "a#b", "a?b", "a@b", "a<b", "a>b", "a[b",
    "a]b", "a^b", "a|b", "a\x7f" "b", "127.0.0.1:80",
  };
  for (unsigned i = 0; i < sizeof names / sizeof names[0]; i++)
    lookup_one(names[i], strlen(names[i]));
  lookup_one("a\0b", 3);
  /* a % with one digit after it, the string's last: the byte behind the
     string is not the string's */
  lookup_one("%41", 2);
  /* longer than a domain's name can be, and an address all the same; or
     no name, its last label being a number that the one before is not */
  static char big[400];
  memset(big, '0', 300);
  big[1] = 'x';
  memcpy(big + 300, "7f000001", 8);
  lookup_one(big, 308);
  memset(big, 'a', 300);
  memcpy(big + 300, ".1", 2);
  lookup_one(big, 302);
  memcpy(big + 300, ".0x", 3);
  lookup_one(big, 303);
  /* ... and where it is a name, it is nobody's: no question could hold a
     label of it, so no server is asked about it */
  lookup_one(big, 300);
}

/* ---- what a program not given the network is told */

static void denied(void) {
  for (int fam = 0; fam < 2; fam++) {
    tcp_t s = { 0 };
    udp_t u = { 0 };
    tcp_error_code_t e = 0;
    addr_t a = loopback(fam, 0), to = loopback(fam, 9), got;
    printf("%s create-tcp-socket: ", FAM[fam]);
    bool ok = tcp_create_socket_create_tcp_socket(fam, &s, &e);
    say(ok, e);
    printf("\n");
    if (ok) {
      tcp_tuple2_own_input_stream_own_output_stream_t io;
      printf("  hop-limit: ");
      uint8_t h = 0;
      say(tcp_method_tcp_socket_hop_limit(T(s), &h, &e), e);
      printf("\n  start-listen: ");
      say(tcp_method_tcp_socket_start_listen(T(s), &e), e);
      printf("\n  start-bind: ");
      bool bound = tcp_method_tcp_socket_start_bind(T(s), NET, &a, &e);
      say(bound, e);
      printf(", finish-bind: ");
      say(tcp_method_tcp_socket_finish_bind(T(s), &e), e);
      printf(", local-address: ");
      say(tcp_method_tcp_socket_local_address(T(s), &got, &e), e);
      printf("\n");
      if (!bound) {
        /* a connect is allowed to be asked for, and then is not made */
        printf("  start-connect: ");
        say(tcp_method_tcp_socket_start_connect(T(s), NET, &to, &e), e);
        printf(", ready %d", ready_now(tcp_method_tcp_socket_subscribe(T(s))));
        printf(", finish-connect: ");
        say(tcp_method_tcp_socket_finish_connect(T(s), &io, &e), e);
        printf(", again: ");
        say(tcp_method_tcp_socket_finish_connect(T(s), &io, &e), e);
        printf(", local-address: ");
        say(tcp_method_tcp_socket_local_address(T(s), &got, &e), e);
        printf(", hop-limit: ");
        say(tcp_method_tcp_socket_hop_limit(T(s), &h, &e), e);
        printf(", start-bind: ");
        say(tcp_method_tcp_socket_start_bind(T(s), NET, &a, &e), e);
        printf("\n");
      }
      tcp_tcp_socket_drop_own(s);
      /* an address no socket takes is said to be that, allowed or not */
      addr_t group = fam ? v6(0xff02, 0, 0, 0, 0, 0, 0, 1, 0) : v4(224, 0, 0, 1, 0);
      addr_t other = loopback(!fam, 0);
      s = tcp_new(fam);
      printf("  start-bind of a group's address: ");
      say(tcp_method_tcp_socket_start_bind(T(s), NET, &group, &e), e);
      printf(", of the other family's: ");
      say(tcp_method_tcp_socket_start_bind(T(s), NET, &other, &e), e);
      printf("\n");
      tcp_tcp_socket_drop_own(s);
    }
    printf("%s create-udp-socket: ", FAM[fam]);
    ok = udp_create_socket_create_udp_socket(fam, &u, &e);
    say(ok, e);
    printf("\n");
    if (ok) {
      udp_tuple2_own_incoming_datagram_stream_own_outgoing_datagram_stream_t io;
      addr_t other = loopback(!fam, 0);
      printf("  start-bind of the other family's address: ");
      say(udp_method_udp_socket_start_bind(U(u), NET, &other, &e), e);
      printf("\n  start-bind: ");
      bool bound = udp_method_udp_socket_start_bind(U(u), NET, &a, &e);
      say(bound, e);
      printf(", finish-bind: ");
      say(udp_method_udp_socket_finish_bind(U(u), &e), e);
      printf(", stream: ");
      bool st = udp_method_udp_socket_stream(U(u), NULL, &io, &e);
      say(st, e);
      if (st) {
        udp_incoming_datagram_stream_drop_own(io.f0);
        udp_outgoing_datagram_stream_drop_own(io.f1);
      }
      printf(", stream to a peer: ");
      st = udp_method_udp_socket_stream(U(u), &to, &io, &e);
      say(st, e);
      if (st) {
        udp_incoming_datagram_stream_drop_own(io.f0);
        udp_outgoing_datagram_stream_drop_own(io.f1);
      }
      printf("\n");
      udp_udp_socket_drop_own(u);
    }
  }
  /* an address needs no looking up, and is not looked up either */
  lookup_one("localhost", 9);
  lookup_one("127.0.0.1", 9);
  lookup_one("", 0);
  lookup_one("a b", 3);
}

/* ---- a peer outside the program

   The suite's own (test/wasip2/sockpeer.py), on the loopback, which says on
   the program's standard input what it saw.  What is asked here is what no
   peer inside the program can show: that bytes a write left with the host
   go on to the peer while the program waits for something else, and are
   all there before the end that a drop or a shutdown makes. */

static void peer(const char *port_text, bool dropping, bool shutting) {
  streams_stream_error_t se;
  tcp_error_code_t e = 0;
  tcp_tuple2_own_input_stream_own_output_stream_t io;
  conn_t c;
  addr_t to = loopback(0, (uint16_t)atoi(port_text));
  const uint64_t total = 2097152;
  uint64_t n = 0;
  char line[64];
  c.sock = tcp_new(0);
  /* little room in the kernel, so that most of the write stays behind */
  must(tcp_method_tcp_socket_set_send_buffer_size(T(c.sock), 65536, &e), e, "set");
  must(tcp_method_tcp_socket_start_connect(T(c.sock), NET, &to, &e), e, "start-connect");
  must(connect_wait(c.sock, &io, &e), e, "finish-connect");
  c.in = io.f0;
  c.out = io.f1;
  do {
    wait_out(&c);
    must(streams_method_output_stream_check_write(OUT(c), &n, &se), 0, "check-write");
  } while (!n);
  if (n < total) {
    printf("a permit of %llu\n", (unsigned long long)n);
    exit(1);
  }
  uint8_t *buf = malloc(total);
  for (uint64_t i = 0; i < total; i++) buf[i] = (uint8_t)(i % 251);
  wasip2_list_u8_t all = { buf, total };
  must(streams_method_output_stream_write(OUT(c), &all, &se), 0, "write");
  must(streams_method_output_stream_check_write(OUT(c), &n, &se), 0, "check-write");
  /* the write is with the host, and the peer has read none of it: it
     reads now, and says so when it has it all -- on standard input, which
     is all this program waits for */
  printf("wrote %llu, and may write %llu more now\n", (unsigned long long)total,
         (unsigned long long)n);
  if (dropping) {
    /* ... or the program is done with the connection: the stream's going
       waits for the bytes it was given to be gone, and the peer has them
       all before it sees the end */
    conn_drop(&c);
    printf("dropped\n");
    return;
  }
  if (shutting) {
    /* ... or done with sending: the end the peer sees comes after the
       bytes the host still holds, not before them */
    printf("shutdown send: ");
    say(tcp_method_tcp_socket_shutdown(T(c.sock), TCP_SHUTDOWN_TYPE_SEND, &e), e);
    printf("\n");
  }
  if (!fgets(line, sizeof line, stdin)) strcpy(line, "nothing\n");
  printf("the peer has: %s", line);
  /* and the other way: what the peer sends, to the end */
  uint64_t got = 0;
  bool right = true;
  for (;;) {
    wasip2_list_u8_t l = { 0, 0 };
    if (!streams_method_input_stream_blocking_read(IN(c), 1 << 20, &l, &se)) {
      printf("read %llu, the right ones: %d, then ", (unsigned long long)got, right);
      say_stream(false, &se);
      printf("\n");
      break;
    }
    for (size_t i = 0; i < l.len; i++) right &= l.ptr[i] == (uint8_t)((got + i) % 253);
    got += l.len;
    if (l.len) free(l.ptr);
  }
  free(buf);
  conn_drop(&c);
}

/* ---- what traps */

static int trap(const char *what) {
  streams_stream_error_t se;
  tcp_error_code_t e = 0;
  uint64_t n = 0;
  conn_t c, a;
  dgram_t d;
  udp_outgoing_datagram_t one;
  bool tcp = !strncmp(what, "tcp-", 4), dg = !strncmp(what, "udp-", 4);
  if (tcp) {
    listener_make(0);
    /* for the write that is to be under way: buffers that cannot take it */
    must(tcp_method_tcp_socket_set_receive_buffer_size(T(lst[0]), 65536, &e), e,
         "set-receive-buffer-size");
    pair_make(0, &c, &a);
    must(tcp_method_tcp_socket_set_send_buffer_size(T(c.sock), 65536, &e), e,
         "set-send-buffer-size");
  }
  if (dg) {
    dgram_bind(0, &d);
    must(dgram_stream(&d, NULL, &e), e, "stream");
    one = dgram("x", 1, &d.at);
  }
  wasip2_list_u8_t x = { (uint8_t *)"x", 1 };
  printf("before %s\n", what);
  fflush(stdout);
  if (!strcmp(what, "tcp-drop-with-streams")) {
    tcp_tcp_socket_drop_own(c.sock);
  } else if (!strcmp(what, "tcp-drop-with-one-stream")) {
    streams_input_stream_drop_own(c.in);
    tcp_tcp_socket_drop_own(c.sock);
  } else if (!strcmp(what, "tcp-drop-with-pollable")) {
    tcp_t s = tcp_new(0);
    tcp_method_tcp_socket_subscribe(T(s));
    tcp_tcp_socket_drop_own(s);
  } else if (!strcmp(what, "tcp-drop-stream-with-pollable")) {
    streams_method_input_stream_subscribe(IN(c));
    streams_input_stream_drop_own(c.in);
  } else if (!strcmp(what, "tcp-drop-out-with-pollable")) {
    streams_method_output_stream_subscribe(OUT(c));
    streams_output_stream_drop_own(c.out);
  } else if (!strcmp(what, "tcp-write-unasked")) {
    streams_method_output_stream_write(OUT(c), &x, &se);
  } else if (!strcmp(what, "tcp-write-twice")) {
    streams_method_output_stream_check_write(OUT(c), &n, &se);
    streams_method_output_stream_write(OUT(c), &x, &se);
    printf("after one write\n");
    fflush(stdout);
    streams_method_output_stream_write(OUT(c), &x, &se);
  } else if (!strcmp(what, "tcp-write-too-much")) {
    streams_method_output_stream_check_write(OUT(c), &n, &se);
    wasip2_list_u8_t l = { calloc(1, n + 1), n + 1 };
    streams_method_output_stream_write(OUT(c), &l, &se);
  } else if (!strcmp(what, "tcp-write-while-writing")) {
    /* more than the kernel takes with nobody reading: the write is under
       way, and the next one is not permitted until it is done */
    streams_method_output_stream_check_write(OUT(c), &n, &se);
    wasip2_list_u8_t l = { calloc(1, n), n };
    bool ok = streams_method_output_stream_write(OUT(c), &l, &se);
    bool ok2 = streams_method_output_stream_check_write(OUT(c), &n, &se);
    printf("after one write: %d, check-write %d %llu, ready %d\n", ok, ok2,
           (unsigned long long)n, ready_now(streams_method_output_stream_subscribe(OUT(c))));
    fflush(stdout);
    streams_method_output_stream_write(OUT(c), &x, &se);
  } else if (!strcmp(what, "tcp-write-nothing-while-writing")) {
    /* ... nor is a write of nothing */
    wasip2_list_u8_t none = { (uint8_t *)"", 0 };
    streams_method_output_stream_check_write(OUT(c), &n, &se);
    wasip2_list_u8_t l = { calloc(1, n), n };
    bool ok = streams_method_output_stream_write(OUT(c), &l, &se);
    printf("after one write: %d\n", ok);
    fflush(stdout);
    streams_method_output_stream_write(OUT(c), &none, &se);
  } else if (!strcmp(what, "tcp-write-after-wait")) {
    /* the write is done once the peer has read it all, and the stream is
       ready then -- for a check-write, not for a write */
    streams_method_output_stream_check_write(OUT(c), &n, &se);
    wasip2_list_u8_t l = { calloc(1, n), n };
    bool ok = streams_method_output_stream_write(OUT(c), &l, &se);
    uint64_t got = 0;
    while (got < n) {
      wasip2_list_u8_t r = { 0, 0 };
      if (!streams_method_input_stream_blocking_read(IN(a), 65536, &r, &se)) break;
      got += r.len;
      if (r.len) free(r.ptr);
    }
    wait_out(&c);
    printf("after one write: %d, read by the peer: %d\n", ok, got == n);
    fflush(stdout);
    streams_method_output_stream_write(OUT(c), &x, &se);
  } else if (!strcmp(what, "tcp-write-outside")) {
    wasip2_list_u8_t l = { (uint8_t *)(uintptr_t)0xfffffff0u, 8 };
    streams_method_output_stream_check_write(OUT(c), &n, &se);
    streams_method_output_stream_write(OUT(c), &l, &se);
  } else if (!strcmp(what, "tcp-bind-address-case")) {
    static uint8_t ret[8];
    tcp_t s = tcp_new(0);
    raw_tcp_start_bind(s.__handle, net.__handle, 2, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
                       (int32_t)(intptr_t)ret);
  } else if (!strcmp(what, "tcp-zeroes-too-many")) {
    streams_method_output_stream_check_write(OUT(c), &n, &se);
    streams_method_output_stream_write_zeroes(OUT(c), n + 1, &se);
  } else if (!strcmp(what, "tcp-blocking-write-4097")) {
    wasip2_list_u8_t l = { calloc(1, 4097), 4097 };
    streams_method_output_stream_blocking_write_and_flush(OUT(c), &l, &se);
  } else if (!strcmp(what, "tcp-blocking-zeroes-4097")) {
    streams_method_output_stream_blocking_write_zeroes_and_flush(OUT(c), 4097, &se);
  } else if (!strcmp(what, "tcp-shutdown-type")) {
    tcp_method_tcp_socket_shutdown(T(c.sock), 3, &e);
  } else if (!strcmp(what, "tcp-family")) {
    tcp_t s;
    tcp_create_socket_create_tcp_socket(2, &s, &e);
  } else if (!strcmp(what, "tcp-of-a-udp-socket")) {
    udp_t u = udp_new(0);
    tcp_borrow_tcp_socket_t wrong = { u.__handle };
    tcp_method_tcp_socket_is_listening(wrong);
  } else if (!strcmp(what, "tcp-dropped")) {
    tcp_t s = tcp_new(0);
    tcp_tcp_socket_drop_own(s);
    tcp_method_tcp_socket_is_listening(T(s));
  } else if (!strcmp(what, "udp-family")) {
    udp_t u;
    udp_create_socket_create_udp_socket(2, &u, &e);
  } else if (!strcmp(what, "udp-stream-twice")) {
    udp_tuple2_own_incoming_datagram_stream_own_outgoing_datagram_stream_t io;
    udp_method_udp_socket_stream(U(d.sock), NULL, &io, &e);
  } else if (!strcmp(what, "udp-stream-with-one-left")) {
    udp_tuple2_own_incoming_datagram_stream_own_outgoing_datagram_stream_t io;
    udp_incoming_datagram_stream_drop_own(d.in);
    udp_method_udp_socket_stream(U(d.sock), NULL, &io, &e);
  } else if (!strcmp(what, "udp-send-unasked")) {
    udp_list_outgoing_datagram_t l = { &one, 1 };
    udp_method_outgoing_datagram_stream_send(DOUT(d), &l, &n, &e);
  } else if (!strcmp(what, "udp-send-twice")) {
    udp_list_outgoing_datagram_t l = { &one, 1 };
    udp_method_outgoing_datagram_stream_check_send(DOUT(d), &n, &e);
    udp_method_outgoing_datagram_stream_send(DOUT(d), &l, &n, &e);
    printf("after one send\n");
    fflush(stdout);
    udp_method_outgoing_datagram_stream_send(DOUT(d), &l, &n, &e);
  } else if (!strcmp(what, "udp-stream-option-case")) {
    static uint8_t ret[16];
    dgram_unstream(&d);
    raw_udp_stream(d.sock.__handle, 2, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
                   (int32_t)(intptr_t)ret);
  } else if (!strncmp(what, "udp-send-", 9) &&
             (!strcmp(what + 9, "option-case") || !strcmp(what + 9, "address-case") ||
              !strcmp(what + 9, "list-outside") || !strcmp(what + 9, "data-outside") ||
              !strcmp(what + 9, "list-unaligned"))) {
    /* a list of datagrams that is none: an option or an address of a case
       there is not, a list or a datagram's bytes outside the memory, a list
       that does not lie where its datagrams' alignment has it */
    static uint8_t shifted[sizeof one + 8];
    udp_outgoing_datagram_t bad = one;
    udp_list_outgoing_datagram_t l = { &bad, 1 };
    what += 9;
    if (!strcmp(what, "option-case")) *(uint8_t *)&bad.remote_address.is_some = 2;
    if (!strcmp(what, "address-case")) bad.remote_address.val.tag = 2;
    if (!strcmp(what, "list-outside")) l.ptr = (udp_outgoing_datagram_t *)(uintptr_t)0xfffffff0u;
    if (!strcmp(what, "data-outside")) {
      bad.data.ptr = (uint8_t *)(uintptr_t)0xfffffff0u;
      bad.data.len = 8;
    }
    if (!strcmp(what, "list-unaligned")) {
      memcpy(shifted + 1, &one, sizeof one);
      l.ptr = (udp_outgoing_datagram_t *)(shifted + 1);
    }
    udp_method_outgoing_datagram_stream_check_send(DOUT(d), &n, &e);
    udp_method_outgoing_datagram_stream_send(DOUT(d), &l, &n, &e);
    what -= 9;
  } else if (!strcmp(what, "udp-send-17")) {
    udp_outgoing_datagram_t many[17];
    for (int i = 0; i < 17; i++) many[i] = one;
    udp_list_outgoing_datagram_t l = { many, 17 };
    udp_method_outgoing_datagram_stream_check_send(DOUT(d), &n, &e);
    udp_method_outgoing_datagram_stream_send(DOUT(d), &l, &n, &e);
  } else if (!strcmp(what, "udp-drop-with-streams")) {
    udp_udp_socket_drop_own(d.sock);
  } else if (!strcmp(what, "udp-drop-with-one-stream")) {
    udp_incoming_datagram_stream_drop_own(d.in);
    udp_udp_socket_drop_own(d.sock);
  } else if (!strcmp(what, "udp-drop-with-pollable")) {
    udp_t u = udp_new(0);
    udp_method_udp_socket_subscribe(U(u));
    udp_udp_socket_drop_own(u);
  } else if (!strcmp(what, "udp-drop-in-with-pollable")) {
    udp_method_incoming_datagram_stream_subscribe(DIN(d));
    udp_incoming_datagram_stream_drop_own(d.in);
  } else if (!strcmp(what, "udp-drop-out-with-pollable")) {
    udp_method_outgoing_datagram_stream_subscribe(DOUT(d));
    udp_outgoing_datagram_stream_drop_own(d.out);
  } else if (!strcmp(what, "lookup-drop-with-pollable")) {
    ip_name_lookup_own_resolve_address_stream_t r;
    wasip2_string_t s = { (uint8_t *)"127.0.0.1", 9 };
    if (!ip_name_lookup_resolve_addresses(network_borrow_network(net), &s, &r, &e)) return 1;
    ip_name_lookup_method_resolve_address_stream_subscribe(
        ip_name_lookup_borrow_resolve_address_stream(r));
    ip_name_lookup_resolve_address_stream_drop_own(r);
  } else if (!strcmp(what, "lookup-not-utf8")) {
    ip_name_lookup_own_resolve_address_stream_t r;
    wasip2_string_t s = { (uint8_t *)"\xff", 1 };
    ip_name_lookup_resolve_addresses(network_borrow_network(net), &s, &r, &e);
  } else if (!strcmp(what, "network-dropped")) {
    tcp_t s = tcp_new(0);
    addr_t la = loopback(0, 0);
    network_network_drop_own(net);
    tcp_method_tcp_socket_start_bind(T(s), NET, &la, &e);
  } else if (!strcmp(what, "network-of-a-socket")) {
    tcp_t s = tcp_new(0);
    addr_t la = loopback(0, 0);
    network_borrow_network_t wrong = { s.__handle };
    tcp_method_tcp_socket_start_bind(T(s), wrong, &la, &e);
  } else {
    printf("no such case\n");
    return 0;
  }
  printf("after %s\n", what);
  return 0;
}

/* whether this machine has an IPv6 loopback to bind */
static void probe_v6(void) {
  tcp_t s = { 0 };
  tcp_error_code_t e = 0;
  addr_t a = loopback(1, 0);
  if (!tcp_create_socket_create_tcp_socket(1, &s, &e)) return;
  have_v6 = tcp_method_tcp_socket_start_bind(T(s), NET, &a, &e);
  tcp_tcp_socket_drop_own(s);
}

int main(int argc, char **argv) {
  const char *part = argc > 1 ? argv[1] : "";
  static const struct { const char *name; void (*run)(void); } parts[] = {
    { "states", states }, { "addrs", addrs }, { "options", options }, { "io", io },
    { "udp", udp },
  };
  setvbuf(stdout, 0, _IOLBF, 0);
  net = instance_network_instance_network();
  for (unsigned i = 0; i < sizeof parts / sizeof parts[0]; i++) {
    if (strcmp(part, parts[i].name)) continue;
    probe_v6();
    printf("IPv6 loopback: %s\n", have_v6 ? "yes" : "no");
    parts[i].run();
    return 0;
  }
  if (!strcmp(part, "lookup")) lookup();
  else if (!strcmp(part, "resolve") || !strcmp(part, "order")) {
    in_order = part[0] == 'o';
    for (int i = 2; i < argc; i++) lookup_one(argv[i], strlen(argv[i]));
  }
  else if (!strcmp(part, "denied")) denied();
  else if (!strcmp(part, "args"))
    for (int i = 2; i < argc; i++) printf("%s\n", argv[i]);
  else if (!strncmp(part, "peer:", 5)) peer(part + 5, false, false);
  else if (!strncmp(part, "drop:", 5)) peer(part + 5, true, false);
  else if (!strncmp(part, "shut:", 5)) peer(part + 5, false, true);
  else if (!strncmp(part, "trap:", 5)) return trap(part + 5);
  else { printf("no part %s\n", part); return 2; }
  return 0;
}
