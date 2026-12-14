/* The lookup of a domain's name where there is no system resolver to ask:
   a Linux program from warmc links no libc, so this is the resolver --
   what glibc's does for a program that asks getaddrinfo for a name's
   addresses of either family, in as much as a lookup needs:

   - /etc/hosts first: the address of every line that names the host, to
     the letter but for the case of letters -- `host.` is not `host` there
     -- and however long the name is.  An address with a zone is none a
     hosts file can hold.  A name found there is not asked about.
   - /etc/resolv.conf for the rest, read as glibc reads it: a line is one
     whose first word, at the line's first column, is `nameserver`,
     `search`, `domain` or `options`, and any other line says nothing --
     there is no comment but such a line, and nothing but spaces and tabs
     parts the words.  Up to three `nameserver`s (127.0.0.1 where there is
     none): an IPv4 address as inet_aton reads one, or an IPv6 one, with
     its zone where it has one.  The `search` list of the last such line
     that has a domain, however many, or the one domain of a `domain`
     line; with neither, what follows the first dot of the machine's own
     name.  Of the `options` ndots, timeout, attempts, no-aaaa, use-vc and
     no-tld-query, each a word that starts so, its number read as atoi
     reads one.
   - A name with fewer dots than ndots is tried under each search domain
     before it is tried as it is, any other name after; a name that ends
     in a dot is tried as it is and no other way.  The search goes on past
     a domain whose servers say they failed; it ends at the first that no
     server answers about, or that the name is too long under to be asked
     about.
   - The A and the AAAA records, asked of each nameserver in turn over UDP,
     and over TCP where the answer did not fit; a server that does not
     answer in `timeout` seconds, or that says it cannot, is passed over for
     the next, `attempts` times round -- which may be none.  A server's
     "there is no such name" is an answer, and so is one with records but
     no address: the name is found, and has none.
   - The addresses a destination can be reached at before the others -- an
     IPv6 address on a machine with no IPv6 route is of no use first -- and
     among those IPv6 before IPv4: RFC 6724, as far as it matters to a list
     of a name's own addresses.

   Every byte of an answer is somebody else's: nothing is read past what
   was received, a name is skipped and never followed, and an answer that
   is not one to the question asked is no answer. */

extern int openat(int, const char *, int, ...);
extern long pread(int, void *, usz, long long);
extern unsigned int if_nametoindex(const char *);
extern int gethostname(char *, usz);

#define DNS_FILE_MAX   (256 * 1024)
#define DNS_SERVERS    3
#define DNS_PACKET     512
#define DNS_TYPE_A     1
#define DNS_TYPE_AAAA  28

/* a small file whole, with a NUL after it; none where it cannot be read */
static char *dns_file(const char *path) {
  int fd = openat(-100 /* AT_FDCWD */, path, 0 /* O_RDONLY */);
  if (fd < 0) return 0;
  char *buf = malloc(DNS_FILE_MAX + 1);
  if (!buf) { close(fd); return 0; }
  usz n = 0;
  while (n < DNS_FILE_MAX) {
    long r = pread(fd, buf + n, DNS_FILE_MAX - n, (long long)n);
    if (r <= 0) break;
    n += (usz)r;
  }
  close(fd);
  buf[n] = 0;
  return buf;
}

/* What parts the words of a line: a space and a tab, and in the hosts
   file the rest of what isspace says of. */
static int dns_blank(char c, int hosts) {
  return c == ' ' || c == '\t' || (hosts && (c == '\r' || c == '\v' || c == '\f'));
}

/* The next word of a line that ends at `end`, from *at on: where it
   starts, and its length -- 0 when there is none. */
static usz dns_word(const char *end, const char **at, const char **word, int hosts) {
  const char *p = *at;
  while (p < end && dns_blank(*p, hosts)) p++;
  *word = p;
  while (p < end && !dns_blank(*p, hosts)) p++;
  *at = p;
  return (usz)(p - *word);
}

/* the line that starts at p: its end, and the next's start */
static const char *dns_line(const char *p, const char **next) {
  const char *end = p;
  while (*end && *end != '\n') end++;
  *next = *end ? end + 1 : end;
  return end;
}

/* An address as the hosts file writes one: a.b.c.d, or an IPv6 address
   with no zone.  Nothing is written where the word is neither. */
static int dns_addr(const char *w, usz n, IpAddr *out) {
  IpAddr a;
  for (u32 i = 0; i < sizeof a; i++) ((u8 *)&a)[i] = 0;
  if (strict_ip4((const u8 *)w, (u32)n, a.ip)) { *out = a; return 1; }
  if (!text_ip6((const u8 *)w, (u32)n, a.ip)) return 0;
  a.v6 = 1;
  *out = a;
  return 1;
}

/* An IPv4 address as inet_aton reads one, and as nothing else does: one to
   four numbers, each decimal, octal after a 0 or hexadecimal after 0x, the
   last of which fills what the others leave of the four bytes. */
static int dns_aton(const char *w, usz n, u8 *ip) {
  u32 parts = 0, word = 0;
  usz i = 0;
  for (;;) {
    if (i == n || w[i] < '0' || w[i] > '9') return 0;
    u32 base = 10;
    u64 v = 0;
    if (w[i] == '0' && i + 2 < n && (w[i + 1] | 0x20) == 'x' && hex_digit((u8)w[i + 2]) >= 0) {
      base = 16;
      i += 2;
    } else if (w[i] == '0') {
      base = 8;
    }
    for (; i < n; i++) {
      int d = hex_digit((u8)w[i]);
      if (d < 0 || (u32)d >= base) break;
      v = v * base + (u32)d;
      if (v > 0xffffffffull) return 0;
    }
    if (i < n && w[i] == '.') {
      if (parts == 3 || v > 255) return 0;
      word |= (u32)v << (24 - 8 * parts);
      parts++;
      i++;
      continue;
    }
    if (i != n || v > (0xffffffffull >> (8 * parts))) return 0;
    word |= (u32)v;
    break;
  }
  for (int k = 0; k < 4; k++) ip[k] = (u8)(word >> (24 - 8 * k));
  return 1;
}

/* A name server as resolv.conf writes one: an IPv4 address, or an IPv6
   one, which may have a zone after a % -- the name of an interface where
   the address is a link's own, or a number; a zone that is neither is
   none, and the address is taken without one.  An IPv6 address that says
   IPv4 inside is the IPv4 address. */
static int dns_server(const char *w, usz n, IpAddr *out, u32 *zone) {
  usz zn = 0;
  const char *z = 0;
  IpAddr a;
  for (u32 i = 0; i < sizeof a; i++) ((u8 *)&a)[i] = 0;
  *zone = 0;
  if (dns_aton(w, n, a.ip)) { *out = a; return 1; }
  for (usz i = 0; i < n; i++)
    if (w[i] == '%') { z = w + i + 1; zn = n - i - 1; n = i; break; }
  if (!text_ip6((const u8 *)w, (u32)n, a.ip)) return 0;
  if (ip6_mapped(a.ip)) {
    for (int i = 0; i < 4; i++) { a.ip[i] = a.ip[12 + i]; a.ip[12 + i] = 0; }
    a.ip[10] = a.ip[11] = 0;
    *out = a;
    return 1;
  }
  a.v6 = 1;
  *out = a;
  int local = a.ip[0] == 0xfe && (a.ip[1] & 0xc0) == 0x80;        /* fe80::/10 */
  if (local && zn && zn < 16) {
    char ifname[16];
    for (usz i = 0; i < zn; i++) ifname[i] = z[i];
    ifname[zn] = 0;
    *zone = if_nametoindex(ifname);
    if (*zone) return 1;
  }
  u64 v = 0;
  usz digits = 0;
  while (digits < zn && z[digits] >= '0' && z[digits] <= '9' && v <= 0xffffffffull)
    v = v * 10 + (u32)(z[digits++] - '0');
  if (zn && digits == zn && v <= 0xffffffffull) *zone = (u32)v;
  return 1;
}

/* whether a word of the hosts file is the name, whose letters are small */
static int dns_same_name(const char *a, usz an, const char *name, usz n) {
  if (an != n) return 0;
  for (usz i = 0; i < an; i++) {
    char x = a[i];
    if (x >= 'A' && x <= 'Z') x += 32;
    if (x != name[i]) return 0;
  }
  return 1;
}

static void dns_hosts(const char *name, Resolve *r) {
  char *text = dns_file("/etc/hosts");
  if (!text) return;
  usz nlen = cstrlen(name);
  const char *next;
  for (const char *p = text; *p; p = next) {
    const char *end = dns_line(p, &next), *at = p, *w;
    IpAddr a;
    /* what follows a # is nobody's */
    for (const char *c = p; c < end; c++)
      if (*c == '#') { end = c; break; }
    usz n = dns_word(end, &at, &w, 1);
    if (!n || !dns_addr(w, n, &a)) continue;
    while ((n = dns_word(end, &at, &w, 1)) != 0)
      if (dns_same_name(w, n, name, nlen)) { resolve_add(r, &a); break; }
  }
  free(text);
}

typedef struct {
  IpAddr ns[DNS_SERVERS];
  u32 zone[DNS_SERVERS];
  u32 nns;
  char *text;                        /* the file, which the search list is words of */
  const char *search, *search_end;   /* ... as many as its line has; or none */
  char own[NAME_MAX + 2];            /* the machine's name, where the list is of it */
  u32 ndots, timeout, attempts;
  u8 no_aaaa, tcp, no_tld;
} DnsConf;

/* What follows the word `what` at the start of a line of resolv.conf, with
   a space or a tab after it -- at the line's first column, or the line is
   another; 0 where it does not start so. */
static const char *dns_key(const char *p, const char *end, const char *what) {
  for (; *what; what++, p++)
    if (p == end || *p != *what) return 0;
  return p < end && dns_blank(*p, 0) ? p : 0;
}

/* whether the option at w, which ends before `end`, starts with `what` */
static int dns_starts(const char *w, const char *end, const char *what) {
  for (; *what; what++, w++)
    if (w == end || *w != *what) return 0;
  return 1;
}

/* A number as atoi reads one, from p on and no further than `end`: what
   isspace says of is skipped, a sign is read, then digits, and what
   follows them is not the number's.  One too large for a long is -1 there,
   one too small 0; one too large for an int is what its low bits say. */
static i32 dns_atoi(const char *p, const char *end) {
  u64 v = 0;
  int neg = 0, over = 0;
  while (p < end && dns_blank(*p, 1)) p++;
  if (p < end && (*p == '-' || *p == '+')) neg = *p++ == '-';
  for (; p < end && *p >= '0' && *p <= '9'; p++) {
    if (v > (0x7fffffffffffffffull - (u64)(*p - '0')) / 10) over = 1;
    v = v * 10 + (u64)(*p - '0');
  }
  if (over) return neg ? 0 : -1;
  return (i32)(u32)(neg ? 0 - v : v);
}

static void dns_conf(DnsConf *c) {
  for (u32 i = 0; i < sizeof *c; i++) ((u8 *)c)[i] = 0;
  i32 ndots = 1, timeout = 5, attempts = 2;
  char *text = c->text = dns_file("/etc/resolv.conf");
  const char *next;
  for (const char *p = text; p && *p; p = next) {
    const char *end = dns_line(p, &next), *at, *w;
    usz n;
    if ((at = dns_key(p, end, "nameserver")) != 0) {
      n = dns_word(end, &at, &w, 0);
      if (c->nns < DNS_SERVERS && dns_server(w, n, &c->ns[c->nns], &c->zone[c->nns])) c->nns++;
    } else if ((at = dns_key(p, end, "search")) != 0) {
      /* the last of these lines that has a domain is the list */
      const char *from = at;
      if (dns_word(end, &at, &w, 0)) { c->search = from; c->search_end = end; }
    } else if ((at = dns_key(p, end, "domain")) != 0) {
      /* ... or the one domain of such a line */
      if (dns_word(end, &at, &w, 0)) { c->search = w; c->search_end = at; }
    } else if ((at = dns_key(p, end, "options")) != 0) {
      while (dns_word(end, &at, &w, 0)) {
        /* (the number is read to the line's end, as atoi reads it: a space
           after the colon is passed over) */
        if (dns_starts(w, at, "ndots:")) ndots = dns_atoi(w + 6, end);
        else if (dns_starts(w, at, "timeout:")) timeout = dns_atoi(w + 8, end);
        else if (dns_starts(w, at, "attempts:")) attempts = dns_atoi(w + 9, end);
        else if (dns_starts(w, at, "no-aaaa")) c->no_aaaa = 1;
        else if (dns_starts(w, at, "use-vc")) c->tcp = 1;
        else if (dns_starts(w, at, "no-tld-query") || dns_starts(w, at, "no_tld_query"))
          c->no_tld = 1;
      }
    }
  }
  if (!c->nns) {
    c->ns[0].ip[0] = 127;
    c->ns[0].ip[3] = 1;
    c->nns = 1;
  }
  if (!c->search && gethostname(c->own, sizeof c->own) == 0) {
    /* no list: what follows the first dot of the machine's own name */
    const char *dot = c->own;
    while (*dot && *dot != '.') dot++;
    if (dot[0] && dot[1]) {
      c->search = dot + 1;
      c->search_end = dot + 1 + cstrlen(dot + 1);
    }
  }
  /* the bounds are upper ones: a number below nought stays -- of dots it is
     what four bits hold of it, of seconds one, and of attempts none */
  c->ndots = (u32)(ndots > 15 ? 15 : ndots) & 15;
  c->timeout = timeout > 30 ? 30 : timeout <= 0 ? 1 : (u32)timeout;
  c->attempts = attempts > 5 ? 5 : attempts < 0 ? 0 : (u32)attempts;
}

/* The question for a name's records of one type: the twelve bytes of a
   query that wants recursion, the name by its labels, the type, the class
   IN.  Its length, or 0 where the name is none a question can hold. */
static usz dns_question(const char *name, u16 id, u16 type, u8 *q) {
  usz n = cstrlen(name), at = 12;
  if (n && name[n - 1] == '.') n--;
  if (n > NAME_MAX) return 0;
  for (int i = 0; i < 12; i++) q[i] = 0;
  q[0] = (u8)(id >> 8);
  q[1] = (u8)id;
  q[2] = 1;   /* recursion desired */
  q[5] = 1;   /* one question */
  for (usz from = 0; from <= n;) {
    usz to = from;
    while (to < n && name[to] != '.') to++;
    if (to == from || to - from > 63) return 0;
    q[at++] = (u8)(to - from);
    for (usz i = from; i < to; i++) q[at++] = (u8)name[i];
    from = to + 1;
  }
  q[at++] = 0;
  q[at++] = (u8)(type >> 8);
  q[at++] = (u8)type;
  q[at++] = 0;
  q[at++] = 1;
  return at;
}

/* Past the name at `at` of a message of n bytes, or 0: a pointer ends a
   name and is not followed.  What comes back may be past the message by
   one, where a pointer's second byte is not there: what follows a name is
   the caller's to look for. */
static usz dns_skip_name(const u8 *m, usz n, usz at) {
  for (;;) {
    if (at >= n) return 0;
    u8 c = m[at];
    if (!c) return at + 1;
    if ((c & 0xc0) == 0xc0) return at + 2;
    if (c & 0xc0) return 0;
    at += 1 + (usz)c;
  }
}

#define DNS_NO_ANSWER (-1)   /* no answer to the question */
#define DNS_BROKEN    (-2)   /* an answer to it whose records do not hold together */
#define DNS_RECORDS   16     /* the response code 0, of an answer that has records */

/* whether a message's one question is the one asked, q's of qn bytes, its
   letters in either case: an answer to another question is none to this */
static int dns_asked(const u8 *m, usz n, const u8 *q, usz qn) {
  if (n < qn || m[4] != 0 || m[5] != 1) return 0;
  for (usz i = 12; i < qn; i++) {
    u8 x = m[i], y = q[i];
    if (x >= 'A' && x <= 'Z') x += 32;
    if (y >= 'A' && y <= 'Z') y += 32;
    if (x != y) return 0;
  }
  return 1;
}

/* An answer to the question q, read: its response code, and where that is
   0 the addresses of the type asked for added to r, and DNS_RECORDS the
   code where the answer has a record of any kind -- or DNS_NO_ANSWER
   where the message is no answer to the question, and DNS_BROKEN where it
   is one that ends before its records do.  *cut is set where the server
   says it had more than fitted.  The message is gone through once to see
   that it holds together before any address is taken from it; the records
   of the type in the answer section are the name's, whatever names they
   go by, since those are the names the server says it goes by. */
static int dns_answer(const u8 *m, usz n, const u8 *q, usz qn, u16 type, Resolve *r,
                      int *cut) {
  if (!dns_asked(m, n, q, qn) || m[0] != q[0] || m[1] != q[1] || !(m[2] & 0x80))
    return DNS_NO_ANSWER;
  if (m[2] & 2) *cut = 1;
  int rcode = m[3] & 15;
  u32 answers = (u32)(m[6] << 8 | m[7]);
  for (int take = 0; take < 2; take++) {
    usz at = qn;
    for (u32 i = 0; i < answers; i++) {
      at = dns_skip_name(m, n, at);
      /* a message cut short may end in the middle of a record: what came
         before it is not the answer either */
      if (!at || at + 10 > n) return DNS_BROKEN;
      u32 rtype = (u32)(m[at] << 8 | m[at + 1]), rclass = (u32)(m[at + 2] << 8 | m[at + 3]);
      usz len = (usz)(m[at + 8] << 8 | m[at + 9]);
      at += 10;
      if (at + len > n) return DNS_BROKEN;
      if (take && rclass == 1 && rtype == type && len == (type == DNS_TYPE_A ? 4u : 16u))
        resolve_found(r, type == DNS_TYPE_AAAA, m + at);
      at += len;
    }
    /* a server that says the name is none, or that it cannot say, has
       said nothing of the name's addresses */
    if (rcode) break;
  }
  return !rcode && answers ? DNS_RECORDS : rcode;
}

static int dns_until(int fd, short ev, u64 deadline) {
  for (;;) {
    u64 now = warmc_rt_nanos(0);
    if (now >= deadline) return 0;
    HPollFd f;
    f.fd = fd;
    f.ev = ev;
    f.rev = 0;
    int r = poll(&f, 1, (int)((deadline - now + 999999) / 1000000));
    if (r > 0) return 1;
    if (r < 0 && h_errno != E_INTR) return 0;
  }
}

static int dns_socket(const IpAddr *ns, u32 zone, int kind) {
  Addr a;
  HostAddr h;
  u8 ec = 0;
  for (u32 i = 0; i < sizeof a; i++) ((u8 *)&a)[i] = 0;
  a.v6 = ns->v6;
  a.port = 53;
  a.scope = zone;
  for (int i = 0; i < 16; i++) a.ip[i] = ns->ip[i];
  int fd = sock_new(a.v6, kind, &ec);
  if (fd < 0) return -1;
  host_addr(&a, &h);
  if (connect(fd, h.b, h.len) < 0 && h_errno != E_INPROGRESS) { close(fd); return -1; }
  return fd;
}

/* n bytes from a stream, all of them or none in time */
static int dns_read_all(int fd, u8 *buf, usz n, u64 deadline) {
  usz got = 0;
  while (got < n) {
    if (!dns_until(fd, 1, deadline)) return 0;
    long r = recv(fd, buf + got, n - got, N_MSG_DONTWAIT);
    if (!r) return 0;
    if (r < 0) {
      if (h_errno == E_AGAIN || h_errno == E_INTR) continue;
      return 0;
    }
    got += (usz)r;
  }
  return 1;
}

/* the same question over TCP, where the whole answer comes, its length
   before it -- and is the answer, whatever it says of having been cut */
static int dns_ask_tcp(const IpAddr *ns, u32 zone, const u8 *q, usz qn, u16 type,
                       u64 deadline, Resolve *r) {
  int fd = dns_socket(ns, zone, N_SOCK_STREAM), rcode = DNS_NO_ANSWER, cut = 0;
  if (fd < 0) return DNS_NO_ANSWER;
  u8 out[2 + DNS_PACKET], len[2];
  out[0] = (u8)(qn >> 8);
  out[1] = (u8)qn;
  for (usz i = 0; i < qn; i++) out[2 + i] = q[i];
  usz sent = 0;
  int err = 0;
  u32 en = sizeof err;
  if (!dns_until(fd, 4, deadline) ||
      getsockopt(fd, N_SOL_SOCKET, N_SO_ERROR, &err, &en) < 0 || err)
    goto done;
  while (sent < qn + 2) {
    long w = send(fd, out + sent, qn + 2 - sent, N_MSG_DONTWAIT);
    if (w < 0 && h_errno != E_AGAIN && h_errno != E_INTR) goto done;
    if (w > 0) sent += (usz)w;
    else if (!dns_until(fd, 4, deadline)) goto done;
  }
  if (!dns_read_all(fd, len, 2, deadline)) goto done;
  usz n = (usz)(len[0] << 8 | len[1]);
  u8 *m = malloc(n ? n : 1);
  if (!m) goto done;
  if (dns_read_all(fd, m, n, deadline)) {
    int got = dns_answer(m, n, q, qn, type, r, &cut);
    if (got != DNS_BROKEN) rcode = got;
  }
  free(m);
done:
  close(fd);
  return rcode;
}

/* One question to one server: its response code, or DNS_NO_ANSWER where
   it gave none in time.  What comes that is no answer to the question --
   another's, or one that does not hold together -- is passed over, and the
   wait goes on.  An answer that was cut is asked for again over TCP, whole
   or not; a datagram longer than any may be is one that was cut. */
static int dns_ask(const IpAddr *ns, u32 zone, const char *name, u16 type, u32 seconds,
                   int tcp, Resolve *r) {
  u8 q[DNS_PACKET], m[DNS_PACKET + 1];
  u16 id = 0;
  u32 before = r->n;
  warmc_rt_random(&id, sizeof id);
  usz qn = dns_question(name, id, type, q);
  if (!qn) return DNS_NO_ANSWER;
  u64 deadline = warmc_rt_nanos(0) + (u64)seconds * 1000000000ull;
  if (tcp) return dns_ask_tcp(ns, zone, q, qn, type, deadline, r);
  int fd = dns_socket(ns, zone, N_SOCK_DGRAM), rcode = DNS_NO_ANSWER;
  if (fd < 0) return DNS_NO_ANSWER;
  if (send(fd, q, qn, N_MSG_DONTWAIT) == (long)qn) {
    while (dns_until(fd, 1, deadline)) {
      long n = recv(fd, m, sizeof m, N_MSG_DONTWAIT);
      if (n < 0) {
        if (h_errno == E_AGAIN || h_errno == E_INTR) continue;
        break;   /* nobody at the port: the server is not there */
      }
      int cut = (usz)n > DNS_PACKET;
      int got = dns_answer(m, cut ? DNS_PACKET : (usz)n, q, qn, type, r, &cut);
      if (got == DNS_NO_ANSWER || (got == DNS_BROKEN && !cut)) continue;
      rcode = got;
      if (cut) {
        r->n = before;
        rcode = dns_ask_tcp(ns, zone, q, qn, type, deadline, r);
      }
      break;
    }
  }
  close(fd);
  return rcode;
}

#define DNS_FOUND  1   /* the name has records: its addresses, if any, are in r */
#define DNS_NONE   0   /* a server answered: no such name, or nothing of these types */
#define DNS_AGAIN  3   /* no server answered, and the last to say so said it failed */
#define DNS_FAILED 2   /* no server answered, or one gave an answer that is none */

/* One name asked of the servers, each in turn and all of them `attempts`
   times.  A server that says nothing to a question, or that it cannot
   answer it -- that it failed, has no such question, or refuses -- has not
   answered it, and one that answers neither question is passed over.  The
   first that answers one has answered: the name is found where either
   answer has records, whatever they are. */
static int dns_passed(int rcode) {
  return rcode == DNS_NO_ANSWER || rcode == 2 || rcode == 4 || rcode == 5;
}

static int dns_name(const DnsConf *c, const char *name, Resolve *r) {
  int last = DNS_NO_ANSWER;
  for (u32 round = 0; round < c->attempts; round++) {
    for (u32 i = 0; i < c->nns; i++) {
      int a = dns_ask(&c->ns[i], c->zone[i], name, DNS_TYPE_A, c->timeout, c->tcp, r);
      /* no such name is no name of either type */
      if (a == 3) return DNS_NONE;
      /* a server that is not there for the one question is not asked the other */
      int b = a == DNS_NO_ANSWER || c->no_aaaa ? DNS_NO_ANSWER :
              dns_ask(&c->ns[i], c->zone[i], name, DNS_TYPE_AAAA, c->timeout, c->tcp, r);
      if (dns_passed(a) && dns_passed(b)) {
        if (a != DNS_NO_ANSWER) last = a;
        continue;
      }
      if (a == DNS_RECORDS || b == DNS_RECORDS) return DNS_FOUND;
      /* nothing of either type: what the first answer says, and where
         that is nothing wrong, the second */
      int code = dns_passed(a) ? b : (a || dns_passed(b)) ? a : b;
      return code == 0 || code == 3 ? DNS_NONE : DNS_FAILED;
    }
  }
  return last == 2 ? DNS_AGAIN : DNS_FAILED;
}

/* Whether anything could be sent to the address from here: asked of the
   routing table, by a datagram socket's connect, which sends nothing. */
static int dns_reachable(const IpAddr *ip) {
  Addr a;
  HostAddr h;
  u8 ec = 0;
  for (u32 i = 0; i < sizeof a; i++) ((u8 *)&a)[i] = 0;
  a.v6 = ip->v6;
  a.port = 53;
  for (int i = 0; i < 16; i++) a.ip[i] = ip->ip[i];
  int fd = sock_new(a.v6, N_SOCK_DGRAM, &ec);
  if (fd < 0) return 0;
  host_addr(&a, &h);
  int ok = connect(fd, h.b, h.len) == 0;
  close(fd);
  return ok;
}

/* the order a name's addresses are given in: see the head of the file */
static void dns_order(Resolve *r) {
  u8 *rank = malloc(r->n ? r->n : 1);
  if (!rank) warmc_trap(TRAP_HEAP_OOM);
  for (u32 i = 0; i < r->n; i++) {
    const IpAddr *a = &r->a[i];
    rank[i] = (u8)((dns_reachable(a) ? 0 : 2) + (a->v6 ? 0 : 1));
  }
  for (u32 i = 1; i < r->n; i++) {
    IpAddr a = r->a[i];
    u8 k = rank[i];
    u32 j = i;
    for (; j && rank[j - 1] > k; j--) {
      r->a[j] = r->a[j - 1];
      rank[j] = rank[j - 1];
    }
    r->a[j] = a;
    rank[j] = k;
  }
  free(rank);
}

static void lookup_host(const char *name, Resolve *r) {
  usz n = cstrlen(name);
  dns_hosts(name, r);
  /* A name longer than a question holds, a dot after it or none, is one
     the hosts file may have and no server is asked about, under a domain
     or as it is. */
  if (!r->n && n <= NAME_MAX + 1) {
    DnsConf *c = malloc(sizeof *c);
    if (!c) warmc_trap(TRAP_HEAP_OOM);
    dns_conf(c);
    u32 dots = 0;
    for (usz i = 0; i + 1 < n; i++) dots += name[i] == '.';
    int rooted = n && name[n - 1] == '.';
    /* as it is before the search list, or after it; under no domain is a
       name with a dot after it one that can be asked about */
    int as_is_first = rooted || dots >= c->ndots;
    int found = DNS_NONE, searched = 0, root = 0;
    if (as_is_first) found = dns_name(c, name, r);
    const char *at = c->search, *w;
    usz wn;
    /* The search goes on past a domain the name is not in, and past one
       whose servers failed; it ends where nobody answered. */
    while (found != DNS_FOUND && at && (wn = dns_word(c->search_end, &at, &w, 0)) != 0) {
      char full[2 * NAME_MAX + 3];   /* the name, a dot, the domain, a NUL */
      usz k = 0;
      searched = 1;
      /* a domain is written with a dot before it or without, and the
         root's is the name as it is */
      if (w[0] == '.') { w++; wn--; }
      if (!wn) root = 1;
      if (wn > NAME_MAX) break;
      for (usz i = 0; i < n; i++) full[k++] = name[i];
      full[k++] = '.';
      for (usz i = 0; i < wn; i++) full[k++] = w[i];
      full[k] = 0;
      found = dns_name(c, full, r);
      if (found == DNS_FAILED) break;
    }
    /* as it is at last, where that was not asked: not a name of one label
       that was searched for where the file says no-tld-query */
    if (found != DNS_FOUND && !as_is_first && !root && (dots || !searched || !c->no_tld))
      dns_name(c, name, r);
    free(c->text);
    free(c);
  }
  if (!r->n) { r->err = NE_UNRESOLVABLE; return; }
  dns_order(r);
}
