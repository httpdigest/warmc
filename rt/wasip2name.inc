/* What a name is to wasi:sockets' ip-name-lookup, and the addresses one
   comes to.  rt/wasip2sock.inc includes this, and so does the program that
   puts the Linux host's resolver before servers of its own making
   (test/wasip2/dnsfuzz.c).

   A name is read as wasmtime reads one, which is as a URL's host is read:
   an IPv6 address in brackets, or -- %xx taken for the byte it writes and
   capitals for their small letters -- an IPv4 address in any of the ways a
   URL may write one (0x7f.1 is 127.0.0.1), or a domain's name; and what is
   none of these may still be an IPv6 address written bare. */

/* ::ffff:a.b.c.d, an IPv4 address in IPv6's clothes */
static int ip6_mapped(const u8 *ip) {
  for (int i = 0; i < 10; i++) if (ip[i]) return 0;
  return ip[10] == 0xff && ip[11] == 0xff;
}

typedef struct { u8 v6; u8 ip[16]; } IpAddr;

typedef struct {
  u8 err;         /* what resolve-next-address answers every time, or 0 */
  u32 n, next;
  u32 children;
  IpAddr *a;
} Resolve;

#define NAME_MAX 253

static int hex_digit(u8 c) {
  if (c >= '0' && c <= '9') return c - '0';
  c |= 0x20;
  return c >= 'a' && c <= 'f' ? c - 'a' + 10 : -1;
}

/* One of a URL's IPv4 numbers, its letters small: decimal, hexadecimal
   after 0x (which alone is nought), octal after 0.  0 where it is none. */
static int url_ip4_number(const u8 *s, u32 n, u64 *out) {
  u32 base = 10, i = 0;
  if (!n) return 0;
  if (n >= 2 && s[0] == '0' && s[1] == 'x') { base = 16; i = 2; }
  else if (s[0] == '0') { base = 8; i = 1; }
  u64 v = 0;
  for (; i < n; i++) {
    int d = hex_digit(s[i]);
    if (d < 0 || (u32)d >= base) return 0;
    v = v * base + (u32)d;
    if (v > 0xffffffffffull) v = 0xffffffffffull;
  }
  *out = v;
  return 1;
}

/* whether a host's last label is a number, which makes the host an IPv4
   address or nothing */
static int url_ends_in_number(const u8 *s, u32 n) {
  if (n && s[n - 1] == '.') n--;
  u32 from = n;
  while (from && s[from - 1] != '.') from--;
  if (from == n) return 0;
  u32 digits = 0;
  for (u32 i = from; i < n; i++) digits += s[i] >= '0' && s[i] <= '9';
  u64 v;
  return digits == n - from || url_ip4_number(s + from, n - from, &v);
}

/* A URL's IPv4 address: up to four numbers, the last of which fills what
   the others leave of the four bytes. */
static int url_ip4(const u8 *s, u32 n, u8 *ip) {
  u64 v[4];
  u32 parts = 0, from = 0;
  if (n && s[n - 1] == '.') n--;
  for (u32 i = 0; i <= n; i++) {
    if (i < n && s[i] != '.') continue;
    if (parts == 4 || !url_ip4_number(s + from, i - from, &v[parts])) return 0;
    parts++;
    from = i + 1;
  }
  u64 last = v[parts - 1];
  if (last > (0xffffffffull >> (8 * (parts - 1)))) return 0;
  for (u32 i = 0; i + 1 < parts; i++) {
    if (v[i] > 255) return 0;
    last += v[i] << (8 * (3 - i));
  }
  for (int i = 0; i < 4; i++) ip[i] = (u8)(last >> (8 * (3 - i)));
  return 1;
}

/* a.b.c.d and nothing else: four decimal numbers that fit a byte, none
   with a nought before it */
static int strict_ip4(const u8 *s, u32 n, u8 *ip) {
  u32 i = 0;
  for (int k = 0; k < 4; k++) {
    u32 v = 0, digits = 0;
    while (i < n && s[i] >= '0' && s[i] <= '9' && digits < 3) {
      v = v * 10 + (u32)(s[i] - '0');
      digits++;
      i++;
    }
    if (!digits || v > 255 || (digits > 1 && s[i - digits] == '0')) return 0;
    ip[k] = (u8)v;
    if (k < 3) {
      if (i >= n || s[i] != '.') return 0;
      i++;
    }
  }
  return i == n;
}

/* An IPv6 address in text: groups of up to four hexadecimal digits, one ::
   for a run of noughts that is at least one group, the last two groups an
   IPv4 address if they like; no zone. */
static int text_ip6(const u8 *s, u32 n, u8 *ip) {
  u16 g[2][8];
  u32 cnt[2] = { 0, 0 };
  int part = 0;
  u32 i = 0;
  if (n >= 2 && s[0] == ':' && s[1] == ':') { part = 1; i = 2; }
  while (i < n) {
    u32 j = i, v = 0;
    while (j < n && j - i < 4 && hex_digit(s[j]) >= 0) v = v * 16 + (u32)hex_digit(s[j++]);
    if (j < n && s[j] == '.') {
      u8 q[4];
      if (cnt[0] + cnt[1] > 6 || !strict_ip4(s + i, n - i, q)) return 0;
      g[part][cnt[part]++] = (u16)((q[0] << 8) | q[1]);
      g[part][cnt[part]++] = (u16)((q[2] << 8) | q[3]);
      i = n;
      break;
    }
    if (j == i || cnt[0] + cnt[1] == 8) return 0;
    g[part][cnt[part]++] = (u16)v;
    i = j;
    if (i == n) break;
    if (s[i] != ':' || i + 1 == n) return 0;
    i++;
    if (s[i] == ':') {
      if (part) return 0;
      part = 1;
      i++;
    }
  }
  if (part ? cnt[0] + cnt[1] > 7 : cnt[0] != 8) return 0;
  for (int k = 0; k < 16; k++) ip[k] = 0;
  for (u32 k = 0; k < cnt[0]; k++) {
    ip[2 * k] = (u8)(g[0][k] >> 8);
    ip[2 * k + 1] = (u8)g[0][k];
  }
  for (u32 k = 0; k < cnt[1]; k++) {
    u32 at = 8 - cnt[1] + k;
    ip[2 * at] = (u8)(g[1][k] >> 8);
    ip[2 * at + 1] = (u8)g[1][k];
  }
  return 1;
}

#define NAME_NONE   0   /* nothing a host could be called */
#define NAME_IP     1
#define NAME_DOMAIN 2

/* What a name is.  A domain's comes back in dom, which has room for the
   name and one byte more: in small letters, a NUL after it, and its length
   in *dom_len -- which may be more than any domain's name has, the name
   being read whole before it is said what it is.  A name with a character
   outside ASCII is none here, where wasmtime would write it as IDNA does
   and look that up. */
static int name_class(const u8 *s, u32 n, IpAddr *ip, char *dom, u32 *dom_len) {
  if (n >= 2 && s[0] == '[' && s[n - 1] == ']' && text_ip6(s + 1, n - 2, ip->ip)) {
    ip->v6 = 1;
    return NAME_IP;
  }
  int kind = NAME_DOMAIN;
  u32 dn = 0;
  if (!n) kind = NAME_NONE;
  for (u32 i = 0; i < n && kind != NAME_NONE; i++) {
    u8 c = s[i];
    if (c == '%' && i + 2 < n && hex_digit(s[i + 1]) >= 0 && hex_digit(s[i + 2]) >= 0) {
      c = (u8)((hex_digit(s[i + 1]) << 4) | hex_digit(s[i + 2]));
      i += 2;
    }
    if (c <= 0x20 || c >= 0x7f || c == '#' || c == '/' || c == ':' || c == '<' || c == '>' ||
        c == '?' || c == '@' || c == '[' || c == '\\' || c == ']' || c == '^' || c == '|' ||
        c == '%') {
      kind = NAME_NONE;
    } else {
      dom[dn++] = (char)(c >= 'A' && c <= 'Z' ? c + 32 : c);
    }
  }
  if (kind == NAME_NONE) {
    if (!text_ip6(s, n, ip->ip)) return NAME_NONE;
    ip->v6 = 1;
    return NAME_IP;
  }
  dom[dn] = 0;
  *dom_len = dn;
  if (url_ends_in_number((const u8 *)dom, dn)) {
    if (!url_ip4((const u8 *)dom, dn, ip->ip)) return NAME_NONE;
    ip->v6 = 0;
    return NAME_IP;
  }
  return NAME_DOMAIN;
}

static void resolve_add(Resolve *r, const IpAddr *a) {
  if (!(r->n & (r->n + 1)) || !r->a) {
    /* room for 1, 3, 7, ... */
    u32 cap = r->n * 2 + 1;
    IpAddr *na = malloc(sizeof *na * cap);
    if (!na) warmc_trap(TRAP_HEAP_OOM);
    for (u32 i = 0; i < r->n; i++) na[i] = r->a[i];
    free(r->a);
    r->a = na;
  }
  r->a[r->n++] = *a;
}

/* an address a lookup found, an IPv4 one as IPv4 however it was written */
static void resolve_found(Resolve *r, int v6, const u8 *ip) {
  IpAddr a;
  for (u32 i = 0; i < sizeof a; i++) ((u8 *)&a)[i] = 0;
  if (v6 && ip6_mapped(ip)) { v6 = 0; ip += 12; }
  a.v6 = (u8)v6;
  for (int i = 0; i < (v6 ? 16 : 4); i++) a.ip[i] = ip[i];
  resolve_add(r, &a);
}
