"""What a name is to wasi:sockets' ip-name-lookup of the WASI 0.2 host -- an
address, a domain's, or neither (rt/wasip2name.inc) -- and the resolver of
the Linux host (rt/wasip2dns.inc), which is glibc's as far as a lookup goes:
which lines of the hosts file name a host, what a line of resolv.conf is and
what its words are, a name server as inet_aton reads one and an IPv6 one
with its zone, the options and their numbers as atoi reads them, the search
list and where it comes from, when a name is asked about as it is, what a
question holds, what makes a message an answer to it and when its records
are the name's, what a server's answers to the two questions come to, when
the search goes on and when it ends, and the order of the addresses --
mutated.

Killed by the sockets cases of test/run_wasip2.sh (WASIP2_ONLY), in a
sandbox that has the loopback and nothing else, for what a name is; and by
the resolver's cases of test/run_wasi_linux.sh (WASI_LINUX_ONLY), in
containers with no network, for the rest: test/wasip2/fakedns.sh, whose
name servers are the test's own and say afterwards what they were asked.
Both suites hold the host to what wasmtime says -- on Linux with glibc's
resolver behind it -- line for line.

What no answer of a real server shows is killed by the resolver built
with the sanitizers and put before servers and a clock made up for it
(test/run_dns.py): a record or a name read past its message's end, a name
too long for the room it is written to, memory, a socket or a file not
given back, the upper bound of `timeout`, a server that is not there
waited for, an interface's name as long as one may be.

Not mutated: the reading of a file and of a stream's bytes in parts, an
interrupted system call, a send that the kernel takes in parts -- the
made-up host does all of them to every lookup, and none changes an answer."""
N = 'rt/wasip2name.inc'
S = 'rt/wasip2sock.inc'
D = 'rt/wasip2dns.inc'
def m(old, new): return (N, [(old, new)])
def k(old, new): return (S, [(old, new)])
def d(old, new): return (D, [(old, new)])
PASSED = '  return rcode == DNS_NO_ANSWER || rcode == 2 || rcode == 4 || rcode == 5;'
CODE = '      int code = dns_passed(a) ? b : (a || dns_passed(b)) ? a : b;'
LAST = "    if (found != DNS_FOUND && !as_is_first && !root && (dots || !searched || !c->no_tld))"
M = {
 # ---- what a name is
 'name_brackets': m("  if (n >= 2 && s[0] == '[' && s[n - 1] == ']' && text_ip6(s + 1, n - 2, ip->ip)) {",
                    "  if (0 && text_ip6(s + 1, n - 2, ip->ip)) {"),
 'name_brackets_open': m("  if (n >= 2 && s[0] == '[' && s[n - 1] == ']' &&", "  if (n >= 2 && s[n - 1] == ']' &&"),
 'name_brackets_close': m("  if (n >= 2 && s[0] == '[' && s[n - 1] == ']' &&", "  if (n >= 2 && s[0] == '[' &&"),
 'name_empty': m('  if (!n) kind = NAME_NONE;\n', ''),
 'name_percent': m("    if (c == '%' && i + 2 < n && hex_digit(s[i + 1]) >= 0 && hex_digit(s[i + 2]) >= 0) {",
                   "    if (0) {"),
 'name_percent_end': m("    if (c == '%' && i + 2 < n && hex_digit", "    if (c == '%' && i + 2 <= n && hex_digit"),
 'name_percent_first': m("    if (c == '%' && i + 2 < n && hex_digit(s[i + 1]) >= 0 && hex_digit(s[i + 2]) >= 0) {",
                         "    if (c == '%' && i + 2 < n && hex_digit(s[i + 2]) >= 0) {"),
 'name_percent_second': m("    if (c == '%' && i + 2 < n && hex_digit(s[i + 1]) >= 0 && hex_digit(s[i + 2]) >= 0) {",
                          "    if (c == '%' && i + 2 < n && hex_digit(s[i + 1]) >= 0) {"),
 'name_percent_nibbles': m("      c = (u8)((hex_digit(s[i + 1]) << 4) | hex_digit(s[i + 2]));",
                           "      c = (u8)((hex_digit(s[i + 2]) << 4) | hex_digit(s[i + 1]));"),
 'name_space': m("    if (c <= 0x20 || c >= 0x7f ||", "    if (c < 0x20 || c >= 0x7f ||"),
 'name_control': m("    if (c <= 0x20 || c >= 0x7f ||", "    if (c == 0x20 || c >= 0x7f ||"),
 'name_del': m("    if (c <= 0x20 || c >= 0x7f ||", "    if (c <= 0x20 || c > 0x7f ||"),
 'name_capitals': m("      dom[dn++] = (char)(c >= 'A' && c <= 'Z' ? c + 32 : c);", "      dom[dn++] = (char)c;"),
 # an IPv6 address written bare
 'name_bare': m("    if (!text_ip6(s, n, ip->ip)) return NAME_NONE;\n    ip->v6 = 1;\n    return NAME_IP;",
                "    return NAME_NONE;"),
 # a name whose last label is a number is an address or nothing
 'name_number': m("    if (!url_ip4((const u8 *)dom, dn, ip->ip)) return NAME_NONE;\n", "    if (!url_ip4((const u8 *)dom, dn, ip->ip)) return NAME_DOMAIN;\n"),
 'name_denied': k('  if (!g_net_lookup) { net_result(vm, ret, 4, NE_PERM_RESOLVER); return 0; }\n', ''),
 'name_none': k('  if (kind == NAME_NONE) {\n    free(dom);\n    free(r);\n    net_result(vm, ret, 4, NE_INVAL);\n    return 0;\n  }\n', ''),
 # a URL's IPv4 numbers
 'number_empty': m('  u32 base = 10, i = 0;\n  if (!n) return 0;\n', '  u32 base = 10, i = 0;\n'),
 'number_hex': m("  if (n >= 2 && s[0] == '0' && s[1] == 'x') { base = 16; i = 2; }\n  else if",
                 "  if (0) { base = 16; i = 2; }\n  else if"),
 'number_octal': m("  else if (s[0] == '0') { base = 8; i = 1; }\n", ''),
 'number_digit': m('    if (d < 0 || (u32)d >= base) return 0;\n    v = v * base + (u32)d;\n    if (v > 0xffffffffffull)',
                   '    if (d < 0) return 0;\n    v = v * base + (u32)d;\n    if (v > 0xffffffffffull)'),
 'number_digit_off': m('    if (d < 0 || (u32)d >= base) return 0;\n    v = v * base + (u32)d;\n    if (v > 0xffffffffffull)',
                       '    if (d < 0 || (u32)d > base) return 0;\n    v = v * base + (u32)d;\n    if (v > 0xffffffffffull)'),
 'number_wide': m('    if (v > 0xffffffffffull) v = 0xffffffffffull;\n', ''),
 'ends_dot': m("  if (n && s[n - 1] == '.') n--;\n  u32 from = n;", "  u32 from = n;"),
 'ends_label': m('  if (from == n) return 0;\n  u32 digits = 0;', '  u32 digits = 0;'),
 'ends_digits': m('  return digits == n - from || url_ip4_number(s + from, n - from, &v);',
                  '  return url_ip4_number(s + from, n - from, &v);'),
 'ends_number': m('  return digits == n - from || url_ip4_number(s + from, n - from, &v);',
                  '  return digits == n - from;'),
 'ip4_dot': m("  u32 parts = 0, from = 0;\n  if (n && s[n - 1] == '.') n--;\n", "  u32 parts = 0, from = 0;\n"),
 'ip4_last': m('  if (last > (0xffffffffull >> (8 * (parts - 1)))) return 0;\n', ''),
 'ip4_last_off': m('  if (last > (0xffffffffull >> (8 * (parts - 1)))) return 0;',
                   '  if (last >= (0xffffffffull >> (8 * (parts - 1)))) return 0;'),
 'ip4_byte': m('    if (v[i] > 255) return 0;\n', ''),
 'ip4_byte_off': m('    if (v[i] > 255) return 0;', '    if (v[i] >= 255) return 0;'),
 'ip4_place': m('    last += v[i] << (8 * (3 - i));', '    last += v[i] << (8 * (2 - i));'),
 # a.b.c.d inside an IPv6 address
 'strict_none': m("    if (!digits || v > 255 || (digits > 1 && s[i - digits] == '0')) return 0;",
                  "    if (v > 255 || (digits > 1 && s[i - digits] == '0')) return 0;"),
 'strict_byte': m("    if (!digits || v > 255 || (digits > 1 && s[i - digits] == '0')) return 0;",
                  "    if (!digits || (digits > 1 && s[i - digits] == '0')) return 0;"),
 'strict_nought': m("    if (!digits || v > 255 || (digits > 1 && s[i - digits] == '0')) return 0;",
                    "    if (!digits || v > 255) return 0;"),
 'strict_dot': m("      if (i >= n || s[i] != '.') return 0;", "      if (i >= n) return 0;"),
 'strict_end': m("    }\n  }\n  return i == n;", "    }\n  }\n  return 1;"),
 # an IPv6 address in text
 'ip6_group_digits': m("j - i < 4 && hex_digit(s[j]) >= 0)", "j - i < 5 && hex_digit(s[j]) >= 0)"),
 'ip6_ip4_strict': m("      if (cnt[0] + cnt[1] > 6 || !strict_ip4(s + i, n - i, q)) return 0;",
                     "      if (cnt[0] + cnt[1] > 6 || (strict_ip4(s + i, n - i, q), 0)) return 0;"),
 'ip6_group_none': m("    if (j == i || cnt[0] + cnt[1] == 8) return 0;", "    if (cnt[0] + cnt[1] == 8) return 0;"),
 'ip6_colon': m("    if (s[i] != ':' || i + 1 == n) return 0;", "    if (i + 1 == n) return 0;"),
 'ip6_colon_last': m("    if (s[i] != ':' || i + 1 == n) return 0;", "    if (s[i] != ':') return 0;"),
 'ip6_gap_twice': m("      if (part) return 0;\n      part = 1;", "      part = 1;"),
 'ip6_gap_none': m("  if (part ? cnt[0] + cnt[1] > 7 : cnt[0] != 8) return 0;", "  if (part ? cnt[0] + cnt[1] > 8 : cnt[0] != 8) return 0;"),
 'ip6_short': m("  if (part ? cnt[0] + cnt[1] > 7 : cnt[0] != 8) return 0;", "  if (part ? cnt[0] + cnt[1] > 7 : cnt[0] > 8) return 0;"),
 'ip6_gap_first': m("  if (n >= 2 && s[0] == ':' && s[1] == ':') { part = 1; i = 2; }\n", ''),
 'ip6_after_gap': m("    u32 at = 8 - cnt[1] + k;", "    u32 at = cnt[0] + k;"),
 # an address found as IPv6 that says IPv4 inside is the IPv4 address
 'found_mapped': m('  if (v6 && ip6_mapped(ip)) { v6 = 0; ip += 12; }\n', ''),
 'lookup_children': k('  if (live->children) contract("a lookup dropped while a pollable of it is alive");\n', ''),
 'next_error': k('  if (r->err) { net_result(vm, ret, 2, r->err); return 0; }\n', ''),
 'next_end': k('  if (r->next == r->n) { put8(vm, ret + 2, 0); return 0; }\n', '  if (r->next == r->n) r->next = 0;\n'),

 # ---- the hosts file
 'hosts_cr': d("(hosts && (c == '\\r' || c == '\\v' || c == '\\f'))", "(hosts && (c == '\\v' || c == '\\f'))"),
 'hosts_vt': d("(hosts && (c == '\\r' || c == '\\v' || c == '\\f'))", "(hosts && (c == '\\r' || c == '\\f'))"),
 'hosts_ff': d("(hosts && (c == '\\r' || c == '\\v' || c == '\\f'))", "(hosts && (c == '\\r' || c == '\\v'))"),
 'hosts_comment': d("      if (*c == '#') { end = c; break; }", "      if (0) { end = c; break; }"),
 'hosts_ip4_strict': (D, [('/* An address as the hosts file writes one: a.b.c.d',
                           'static int dns_aton(const char *w, usz n, u8 *ip);\n'
                           '/* An address as the hosts file writes one: a.b.c.d'),
                          ('  if (strict_ip4((const u8 *)w, (u32)n, a.ip)) { *out = a; return 1; }',
                           '  if (dns_aton(w, n, a.ip)) { *out = a; return 1; }')]),
 'hosts_ip6': d('  if (!text_ip6((const u8 *)w, (u32)n, a.ip)) return 0;\n  a.v6 = 1;\n  *out = a;\n  return 1;\n}\n\n/* An IPv4 address as inet_aton',
                '  return 0;\n}\n\n/* An IPv4 address as inet_aton'),
 'hosts_zone': d('    if (!n || !dns_addr(w, n, &a)) continue;',
                 "    for (usz z = 0; z < n; z++) if (w[z] == '%') n = z;\n    if (!n || !dns_addr(w, n, &a)) continue;"),
 'hosts_every_name': d('    while ((n = dns_word(end, &at, &w, 1)) != 0)\n      if (dns_same_name',
                       '    if ((n = dns_word(end, &at, &w, 1)) != 0)\n      if (dns_same_name'),
 'hosts_case': d("    if (x >= 'A' && x <= 'Z') x += 32;\n    if (x != name[i]) return 0;", "    if (x != name[i]) return 0;"),
 'hosts_length': d('  if (an != n) return 0;\n', ''),
 'hosts_first': d('  if (!r->n && n <= NAME_MAX + 1) {', '  if (n <= NAME_MAX + 1) {'),

 # ---- a line of resolv.conf
 'conf_cr': d("(hosts && (c == '\\r' || c == '\\v' || c == '\\f'))", "(c == '\\r' || (hosts && (c == '\\v' || c == '\\f')))"),
 'key_column': d("  for (; *what; what++, p++)\n    if (p == end || *p != *what) return 0;\n  return p < end && dns_blank(*p, 0) ? p : 0;",
                 "  while (p < end && dns_blank(*p, 0)) p++;\n  for (; *what; what++, p++)\n    if (p == end || *p != *what) return 0;\n  return p < end && dns_blank(*p, 0) ? p : 0;"),
 'key_blank': d('  return p < end && dns_blank(*p, 0) ? p : 0;', '  return p;'),

 # ---- the name servers
 'server_three': d('#define DNS_SERVERS    3', '#define DNS_SERVERS    2'),
 'server_fourth': d('#define DNS_SERVERS    3', '#define DNS_SERVERS    4'),
 'server_default': d('    c->ns[0].ip[3] = 1;\n    c->nns = 1;', '    c->ns[0].ip[3] = 1;\n    c->nns = 0;'),
 'server_default_which': d('    c->ns[0].ip[3] = 1;', '    c->ns[0].ip[3] = 2;'),
 'aton_start': d("    if (i == n || w[i] < '0' || w[i] > '9') return 0;", "    if (i == n) return 0;"),
 'aton_hex': d("    if (w[i] == '0' && i + 2 < n && (w[i + 1] | 0x20) == 'x' && hex_digit((u8)w[i + 2]) >= 0) {",
               "    if (0) {"),
 'aton_hex_capital': d("(w[i + 1] | 0x20) == 'x' && hex_digit((u8)w[i + 2]) >= 0", "w[i + 1] == 'x' && hex_digit((u8)w[i + 2]) >= 0"),
 'aton_hex_digit': d("    if (w[i] == '0' && i + 2 < n && (w[i + 1] | 0x20) == 'x' && hex_digit((u8)w[i + 2]) >= 0) {",
                     "    if (w[i] == '0' && i + 1 < n && (w[i + 1] | 0x20) == 'x') {"),
 'aton_octal': d("    } else if (w[i] == '0') {\n      base = 8;\n    }", "    }"),
 'aton_digit': d('      if (d < 0 || (u32)d >= base) break;', '      if (d < 0) break;'),
 'aton_wide': d('      if (v > 0xffffffffull) return 0;\n', ''),
 'aton_byte': d('      if (parts == 3 || v > 255) return 0;', '      if (parts == 3) return 0;'),
 'aton_four': d('      if (parts == 3 || v > 255) return 0;', '      if (parts == 4 || v > 255) return 0;'),
 'aton_place': d('      word |= (u32)v << (24 - 8 * parts);', '      word |= (u32)v << (16 - 8 * parts);'),
 'aton_whole': d('    if (i != n || v > (0xffffffffull >> (8 * parts))) return 0;', '    if (v > (0xffffffffull >> (8 * parts))) return 0;'),
 'aton_last': d('    if (i != n || v > (0xffffffffull >> (8 * parts))) return 0;', '    if (i != n) return 0;'),
 'aton_last_off': d('    if (i != n || v > (0xffffffffull >> (8 * parts))) return 0;',
                    '    if (i != n || v > (0xffffffffull >> (8 * parts)) + 1) return 0;'),
 'server_ip4': d('  if (dns_aton(w, n, a.ip)) { *out = a; return 1; }', '  if (strict_ip4((const u8 *)w, (u32)n, a.ip)) { *out = a; return 1; }'),
 'server_zone_cut': d("    if (w[i] == '%') { z = w + i + 1; zn = n - i - 1; n = i; break; }", "    if (0) { z = w + i + 1; zn = n - i - 1; n = i; break; }"),
 'server_zone_first': d("    if (w[i] == '%') { z = w + i + 1; zn = n - i - 1; n = i; break; }", "    if (w[i] == '%') { z = w + i + 1; zn = n - i - 1; n = i; }"),
 'server_mapped': d('  if (ip6_mapped(a.ip)) {\n    for (int i = 0; i < 4; i++) { a.ip[i]', '  if (0) {\n    for (int i = 0; i < 4; i++) { a.ip[i]'),
 'zone_link': d('  int local = a.ip[0] == 0xfe && (a.ip[1] & 0xc0) == 0x80;', '  int local = 0;'),
 'zone_any': d('  if (local && zn && zn < 16) {', '  if (zn && zn < 16) {'),
 'zone_name': d('    *zone = if_nametoindex(ifname);\n', '    *zone = 0;\n'),
 # an interface's name is of 15 letters at most, and there is room for one
 'zone_name_15': d('  if (local && zn && zn < 16) {', '  if (local && zn && zn < 15) {'),
 'zone_name_16': d('  if (local && zn && zn < 16) {', '  if (local && zn && zn < 17) {'),
 'zone_number': d('  if (zn && digits == zn && v <= 0xffffffffull) *zone = (u32)v;\n', ''),
 'zone_number_whole': d('  if (zn && digits == zn && v <= 0xffffffffull) *zone = (u32)v;', '  if (zn && digits && v <= 0xffffffffull) *zone = (u32)v;'),
 'zone_number_fits': d('  if (zn && digits == zn && v <= 0xffffffffull) *zone = (u32)v;', '  if (zn && digits == zn) *zone = (u32)v;'),
 'zone_number_wide': d("z[digits] <= '9' && v <= 0xffffffffull)\n", "z[digits] <= '9')\n"),

 # ---- the options
 'opt_ndots': d('        if (dns_starts(w, at, "ndots:")) ndots = dns_atoi(w + 6, end);\n        else if', '        if (0) ;\n        else if'),
 'opt_timeout': d('        else if (dns_starts(w, at, "timeout:")) timeout = dns_atoi(w + 8, end);\n', ''),
 'opt_attempts': d('        else if (dns_starts(w, at, "attempts:")) attempts = dns_atoi(w + 9, end);\n', ''),
 'opt_no_aaaa': d('        else if (dns_starts(w, at, "no-aaaa")) c->no_aaaa = 1;\n', ''),
 'opt_use_vc': d('        else if (dns_starts(w, at, "use-vc")) c->tcp = 1;\n', ''),
 'opt_no_tld': d('dns_starts(w, at, "no-tld-query") || dns_starts(w, at, "no_tld_query"))\n          c->no_tld = 1;',
                 'dns_starts(w, at, "no-tld-query") || dns_starts(w, at, "no_tld_query"))\n          c->no_tld = 0;'),
 'opt_no_tld_dashes': d('        else if (dns_starts(w, at, "no-tld-query") || dns_starts(w, at, "no_tld_query"))',
                        '        else if (dns_starts(w, at, "no_tld_query"))'),
 'opt_no_tld_underscores': d('        else if (dns_starts(w, at, "no-tld-query") || dns_starts(w, at, "no_tld_query"))',
                             '        else if (dns_starts(w, at, "no-tld-query"))'),
 'opt_starts': d('    if (w == end || *w != *what) return 0;\n  return 1;', '    if (w == end || *w != *what) return 0;\n  return w == end;'),
 'opt_number_to_the_end': d('ndots = dns_atoi(w + 6, end);', 'ndots = dns_atoi(w + 6, at);'),
 'ndots_default': d('  i32 ndots = 1, timeout = 5, attempts = 2;', '  i32 ndots = 0, timeout = 5, attempts = 2;'),
 'ndots_default_two': d('  i32 ndots = 1, timeout = 5, attempts = 2;', '  i32 ndots = 2, timeout = 5, attempts = 2;'),
 'attempts_default': d('  i32 ndots = 1, timeout = 5, attempts = 2;', '  i32 ndots = 1, timeout = 5, attempts = 1;'),
 'attempts_default_three': d('  i32 ndots = 1, timeout = 5, attempts = 2;', '  i32 ndots = 1, timeout = 5, attempts = 3;'),
 'ndots_max': d('  c->ndots = (u32)(ndots > 15 ? 15 : ndots) & 15;', '  c->ndots = (u32)ndots & 15;'),
 'ndots_bits': d('  c->ndots = (u32)(ndots > 15 ? 15 : ndots) & 15;', '  c->ndots = (u32)(ndots > 15 ? 15 : ndots);'),
 'timeout_default': d('  i32 ndots = 1, timeout = 5, attempts = 2;', '  i32 ndots = 1, timeout = 4, attempts = 2;'),
 'timeout_max': d('  c->timeout = timeout > 30 ? 30 :', '  c->timeout = timeout > 30 ? 31 :'),
 'timeout_max_off': d('  c->timeout = timeout > 30 ? 30 :', '  c->timeout = timeout > 31 ? 30 :'),
 'timeout_none': d('timeout <= 0 ? 1 : (u32)timeout;', 'timeout <= 0 ? 0 : (u32)timeout;'),
 'timeout_nought': d('timeout <= 0 ? 1 : (u32)timeout;', 'timeout < 0 ? 1 : (u32)timeout;'),
 'attempts_max': d('  c->attempts = attempts > 5 ? 5 :', '  c->attempts = attempts > 5 ? 9 :'),
 'attempts_max_off': d('  c->attempts = attempts > 5 ? 5 :', '  c->attempts = attempts > 4 ? 4 :'),
 'attempts_below': d('attempts < 0 ? 0 : (u32)attempts;', 'attempts < 0 ? 1 : (u32)attempts;'),
 'attempts_nought': d('attempts < 0 ? 0 : (u32)attempts;', 'attempts <= 0 ? 1 : (u32)attempts;'),
 # a number as atoi reads one
 'atoi_blank': d('  while (p < end && dns_blank(*p, 1)) p++;\n  if (p < end && (*p ==', '  if (p < end && (*p =='),
 'atoi_minus': d("neg = *p++ == '-';", "neg = 0, p++;"),
 'atoi_plus': d("  if (p < end && (*p == '-' || *p == '+')) neg", "  if (p < end && *p == '-') neg"),
 'atoi_over': d('  if (over) return neg ? 0 : -1;\n', ''),
 'atoi_over_below': d('  if (over) return neg ? 0 : -1;', '  if (over) return -1;'),
 'atoi_over_above': d('  if (over) return neg ? 0 : -1;', '  if (over) return 0;'),
 'atoi_over_when': d("    if (v > (0x7fffffffffffffffull - (u64)(*p - '0')) / 10) over = 1;", "    if (v > 0x7fffffffffffffffull / 10) over = 1;"),
 'atoi_low_bits': d('  return (i32)(u32)(neg ? 0 - v : v);', '  return v > 0x7fffffff ? (neg ? -0x7fffffff - 1 : 0x7fffffff) : (i32)(neg ? 0 - v : v);'),

 # ---- the search list
 'search_last': d('      if (dns_word(end, &at, &w, 0)) { c->search = from; c->search_end = end; }',
                  '      if (!c->search && dns_word(end, &at, &w, 0)) { c->search = from; c->search_end = end; }'),
 'search_empty': d('      if (dns_word(end, &at, &w, 0)) { c->search = from; c->search_end = end; }',
                   '      { c->search = from; c->search_end = end; }'),
 'domain_one': d('      if (dns_word(end, &at, &w, 0)) { c->search = w; c->search_end = at; }',
                 '      if (dns_word(end, &at, &w, 0)) { c->search = w; c->search_end = end; }'),
 'domain_empty': d('      if (dns_word(end, &at, &w, 0)) { c->search = w; c->search_end = at; }',
                   '      { dns_word(end, &at, &w, 0); c->search = w; c->search_end = at; }'),
 'domain_last': d('      if (dns_word(end, &at, &w, 0)) { c->search = w; c->search_end = at; }',
                  '      if (!c->search && dns_word(end, &at, &w, 0)) { c->search = w; c->search_end = at; }'),
 'own_name': d('  if (!c->search && gethostname(c->own, sizeof c->own) == 0) {', '  if (0 && gethostname(c->own, sizeof c->own) == 0) {'),
 'own_name_over_a_list': d('  if (!c->search && gethostname(c->own, sizeof c->own) == 0) {', '  if (gethostname(c->own, sizeof c->own) == 0) {'),
 'own_name_whole': d("    while (*dot && *dot != '.') dot++;\n    if (dot[0] && dot[1]) {\n      c->search = dot + 1;",
                     "    while (*dot && *dot != '.') dot++;\n    if (dot[0] && dot[1]) {\n      c->search = c->own;"),
 'own_name_field': ('rt/linuxposix.c', [('  for (; i + 1 < n && u[65 + i]; i++) buf[i] = u[65 + i];', '  for (; i + 1 < n && u[i]; i++) buf[i] = u[i];')]),

 # ---- a question
 'q_rooted': d("  usz n = cstrlen(name), at = 12;\n  if (n && name[n - 1] == '.') n--;\n", "  usz n = cstrlen(name), at = 12;\n"),
 'q_name_max': d('  if (n > NAME_MAX) return 0;\n  for (int i = 0; i < 12; i++) q[i] = 0;', '  if (n > NAME_MAX + 1) return 0;\n  for (int i = 0; i < 12; i++) q[i] = 0;'),
 'q_name_max_off': d('  if (n > NAME_MAX) return 0;\n  for (int i = 0; i < 12; i++) q[i] = 0;', '  if (n >= NAME_MAX) return 0;\n  for (int i = 0; i < 12; i++) q[i] = 0;'),
 'q_recursion': d('  q[2] = 1;   /* recursion desired */', '  q[2] = 0;'),
 'q_one': d('  q[5] = 1;   /* one question */', '  q[5] = 2;'),
 'q_label_none': d('    if (to == from || to - from > 63) return 0;', '    if (to - from > 63) return 0;'),
 'q_label_max': d('    if (to == from || to - from > 63) return 0;', '    if (to == from || to - from > 64) return 0;'),
 'q_label_max_off': d('    if (to == from || to - from > 63) return 0;', '    if (to == from || to - from > 62) return 0;'),
 'q_type': d('  q[at++] = (u8)type;\n  q[at++] = 0;\n  q[at++] = 1;', '  q[at++] = 1;\n  q[at++] = 0;\n  q[at++] = 1;'),
 'q_class': d('  q[at++] = (u8)type;\n  q[at++] = 0;\n  q[at++] = 1;', '  q[at++] = (u8)type;\n  q[at++] = 0;\n  q[at++] = 3;'),
 'q_id': d('  warmc_rt_random(&id, sizeof id);\n', ''),

 # ---- an answer to it
 'ans_id_high': d('  if (!dns_asked(m, n, q, qn) || m[0] != q[0] || m[1] != q[1] || !(m[2] & 0x80))',
                  '  if (!dns_asked(m, n, q, qn) || m[1] != q[1] || !(m[2] & 0x80))'),
 'ans_id_low': d('  if (!dns_asked(m, n, q, qn) || m[0] != q[0] || m[1] != q[1] || !(m[2] & 0x80))',
                 '  if (!dns_asked(m, n, q, qn) || m[0] != q[0] || !(m[2] & 0x80))'),
 'ans_response': d('  if (!dns_asked(m, n, q, qn) || m[0] != q[0] || m[1] != q[1] || !(m[2] & 0x80))',
                   '  if (!dns_asked(m, n, q, qn) || m[0] != q[0] || m[1] != q[1])'),
 'ans_asked': d('  if (!dns_asked(m, n, q, qn) || m[0] != q[0] || m[1] != q[1] || !(m[2] & 0x80))',
                '  if (n < qn || m[0] != q[0] || m[1] != q[1] || !(m[2] & 0x80))'),
 'asked_count_high': d('  if (n < qn || m[4] != 0 || m[5] != 1) return 0;', '  if (n < qn || m[5] != 1) return 0;'),
 'asked_count_low': d('  if (n < qn || m[4] != 0 || m[5] != 1) return 0;', '  if (n < qn || m[4] != 0) return 0;'),
 'asked_case_theirs': d("    if (x >= 'A' && x <= 'Z') x += 32;\n    if (y >= 'A'", "    if (y >= 'A'"),
 'asked_case_ours': d("    if (y >= 'A' && y <= 'Z') y += 32;\n", ''),
 'ans_cut': d('  if (m[2] & 2) *cut = 1;\n', ''),
 'ans_code': d('  int rcode = m[3] & 15;', '  int rcode = m[3];'),
 'ans_twice': d('  for (int take = 0; take < 2; take++) {', '  for (int take = 1; take < 2; take++) {'),
 'ans_record_whole': d('      if (at + len > n) return DNS_BROKEN;\n', ''),
 'ans_class': d('      if (take && rclass == 1 && rtype == type &&', '      if (take && rtype == type &&'),
 'ans_type': d('      if (take && rclass == 1 && rtype == type &&', '      if (take && rclass == 1 &&'),
 'ans_length': d(' && len == (type == DNS_TYPE_A ? 4u : 16u))', ')'),
 'ans_failed_records': d('    if (rcode) break;\n  }\n  return !rcode && answers', '  }\n  return !rcode && answers'),
 'ans_records': d('  return !rcode && answers ? DNS_RECORDS : rcode;', '  return rcode;'),
 'ans_records_none': d('  return !rcode && answers ? DNS_RECORDS : rcode;', '  return !rcode ? DNS_RECORDS : rcode;'),
 'name_label_kind': d('    if (c & 0xc0) return 0;\n', ''),
 'name_pointer': d('    if ((c & 0xc0) == 0xc0) return at + 2;', '    if ((c & 0xc0) == 0xc0) return at + 1;'),
 'name_pointer_more': d('    if ((c & 0xc0) == 0xc0) return at + 2;', '    if ((c & 0xc0) == 0xc0) return at + 3;'),
 # nothing of an answer is read past its end: a name, a record's ten
 # bytes, what the record says it holds, the question it says it answers
 'name_end': d('    if (at >= n) return 0;\n    u8 c = m[at];', '    u8 c = m[at];'),
 'name_end_off': d('    if (at >= n) return 0;\n    u8 c = m[at];', '    if (at > n) return 0;\n    u8 c = m[at];'),
 'ans_record_head': d('      if (!at || at + 10 > n) return DNS_BROKEN;', '      if (!at) return DNS_BROKEN;'),
 'ans_record_head_off': d('      if (!at || at + 10 > n) return DNS_BROKEN;', '      if (!at || at + 9 > n) return DNS_BROKEN;'),
 'ans_record_whole_off': d('      if (at + len > n) return DNS_BROKEN;', '      if (at + len > n + 1) return DNS_BROKEN;'),
 'asked_length': d('  if (n < qn || m[4] != 0 || m[5] != 1) return 0;', '  if (m[4] != 0 || m[5] != 1) return 0;'),
 'asked_length_off': d('  if (n < qn || m[4] != 0 || m[5] != 1) return 0;', '  if (n + 1 < qn || m[4] != 0 || m[5] != 1) return 0;'),
 'tcp_room': d('  u8 *m = malloc(n ? n : 1);', '  u8 *m = malloc(n ? n - 1 : 1);'),
 # over which transport
 'udp_long': d('      int cut = (usz)n > DNS_PACKET;', '      int cut = 0;'),
 'udp_broken': d('      if (got == DNS_NO_ANSWER || (got == DNS_BROKEN && !cut)) continue;', '      if (got == DNS_NO_ANSWER) continue;'),
 'udp_cut_broken': d('      if (got == DNS_NO_ANSWER || (got == DNS_BROKEN && !cut)) continue;', '      if (got == DNS_NO_ANSWER || got == DNS_BROKEN) continue;'),
 'udp_cut_again': d('      if (cut) {\n        r->n = before;\n        rcode = dns_ask_tcp', '      if (0) {\n        r->n = before;\n        rcode = dns_ask_tcp'),
 'udp_cut_forgotten': d('      if (cut) {\n        r->n = before;\n', '      if (cut) {\n'),
 'tcp_length_out': d('  out[0] = (u8)(qn >> 8);\n  out[1] = (u8)qn;', '  out[0] = (u8)qn;\n  out[1] = (u8)(qn >> 8);'),
 'tcp_length_in': d('  usz n = (usz)(len[0] << 8 | len[1]);', '  usz n = (usz)(len[1] << 8 | len[0]);'),
 'tcp_cut_is_whole': d('    if (got != DNS_BROKEN) rcode = got;', '    if (got != DNS_BROKEN && !cut) rcode = got;'),
 # a server that is not there is not waited for
 'udp_gone': d('        break;   /* nobody at the port: the server is not there */', '        continue;'),
 'tcp_broken': d('    if (got != DNS_BROKEN) rcode = got;', '    rcode = got == DNS_BROKEN ? 0 : got;'),

 # ---- what a server's answers come to
 'ask_no_name': d('      if (a == 3) return DNS_NONE;\n', ''),
 'ask_silent_other': d('      int b = a == DNS_NO_ANSWER || c->no_aaaa ? DNS_NO_ANSWER :', '      int b = c->no_aaaa ? DNS_NO_ANSWER :'),
 'passed_silent': d(PASSED, '  return rcode == 2 || rcode == 4 || rcode == 5;'),
 'passed_failed': d(PASSED, '  return rcode == DNS_NO_ANSWER || rcode == 4 || rcode == 5;'),
 'passed_not_there': d(PASSED, '  return rcode == DNS_NO_ANSWER || rcode == 2 || rcode == 5;'),
 'passed_refused': d(PASSED, '  return rcode == DNS_NO_ANSWER || rcode == 2 || rcode == 4;'),
 'passed_malformed': d(PASSED, '  return rcode == DNS_NO_ANSWER || rcode == 1 || rcode == 2 || rcode == 4 || rcode == 5;'),
 'passed_both': d('      if (dns_passed(a) && dns_passed(b)) {', '      if (dns_passed(a)) {'),
 'found_first': d('      if (a == DNS_RECORDS || b == DNS_RECORDS) return DNS_FOUND;', '      if (a == DNS_RECORDS) return DNS_FOUND;'),
 'found_second': d('      if (a == DNS_RECORDS || b == DNS_RECORDS) return DNS_FOUND;', '      if (b == DNS_RECORDS) return DNS_FOUND;'),
 'code_first': d(CODE, '      int code = a;'),
 'code_second': d(CODE, '      int code = dns_passed(b) ? a : b;'),
 'code_first_said': d(CODE, '      int code = dns_passed(a) ? b : a;'),
 'code_no_name': d('      return code == 0 || code == 3 ? DNS_NONE : DNS_FAILED;', '      return code == 0 ? DNS_NONE : DNS_FAILED;'),
 'code_nothing': d('      return code == 0 || code == 3 ? DNS_NONE : DNS_FAILED;', '      return code == 3 ? DNS_NONE : DNS_FAILED;'),
 'code_any': d('      return code == 0 || code == 3 ? DNS_NONE : DNS_FAILED;', '      return DNS_NONE;'),
 'last_said': d('        if (a != DNS_NO_ANSWER) last = a;', '        last = a;'),
 'last_none': d('        if (a != DNS_NO_ANSWER) last = a;\n', ''),
 'again_failed': d('  return last == 2 ? DNS_AGAIN : DNS_FAILED;', '  return DNS_FAILED;'),
 'again_any': d('  return last == 2 ? DNS_AGAIN : DNS_FAILED;', '  return last != DNS_NO_ANSWER ? DNS_AGAIN : DNS_FAILED;'),
 'rounds': d('  for (u32 round = 0; round < c->attempts; round++) {', '  for (u32 round = 0; round <= c->attempts; round++) {'),

 # ---- as it is, and under the search list
 'first_dots': d('    int as_is_first = rooted || dots >= c->ndots;', '    int as_is_first = rooted || dots > c->ndots;'),
 'first_rooted': d('    int as_is_first = rooted || dots >= c->ndots;', '    int as_is_first = dots >= c->ndots;'),
 'search_found': d('    while (found != DNS_FOUND && at &&', '    while (at &&'),
 'search_searched': d('      searched = 1;\n', ''),
 'search_dot_before': d("      if (w[0] == '.') { w++; wn--; }\n", ''),
 'search_root': d('      if (!wn) root = 1;\n', ''),
 'search_long_domain': d('      if (wn > NAME_MAX) break;', '      if (wn > NAME_MAX) continue;'),
 'search_long_domain_any': d('      if (wn > NAME_MAX) break;\n', ''),
 'search_long_domain_off': d('      if (wn > NAME_MAX) break;', '      if (wn > NAME_MAX + 1) break;'),
 'search_room': d('      char full[2 * NAME_MAX + 3];', '      char full[2 * NAME_MAX + 2];'),
 # a name longer than a question holds: the hosts file's to have, nobody's to be asked
 'long_hosts': d('  dns_hosts(name, r);\n  /* A name longer', '  if (n <= NAME_MAX + 1) dns_hosts(name, r);\n  /* A name longer'),
 'long_asked': d('  if (!r->n && n <= NAME_MAX + 1) {', '  if (!r->n) {'),
 'long_asked_off': d('  if (!r->n && n <= NAME_MAX + 1) {', '  if (!r->n && n <= NAME_MAX + 2) {'),
 'search_ends': d('      if (found == DNS_FAILED) break;\n', ''),
 'search_ends_again': d('      if (found == DNS_FAILED) break;', '      if (found == DNS_FAILED || found == DNS_AGAIN) break;'),
 'search_ends_none': d('      if (found == DNS_FAILED) break;', '      if (found != DNS_AGAIN) break;'),
 'last_twice': d(LAST, "    if (found != DNS_FOUND && !root && (dots || !searched || !c->no_tld))"),
 'last_found': d(LAST, "    if (!as_is_first && !root && (dots || !searched || !c->no_tld))"),
 'last_root': d(LAST, "    if (found != DNS_FOUND && !as_is_first && (dots || !searched || !c->no_tld))"),
 'last_tld_dots': d(LAST, "    if (found != DNS_FOUND && !as_is_first && !root && (!searched || !c->no_tld))"),
 'last_tld_searched': d(LAST, "    if (found != DNS_FOUND && !as_is_first && !root && (dots || !c->no_tld))"),
 'last_tld': d(LAST, "    if (found != DNS_FOUND && !as_is_first && !root)"),
 'none_found': d('  if (!r->n) { r->err = NE_UNRESOLVABLE; return; }\n  dns_order(r);', '  dns_order(r);'),

 # ---- what a lookup takes is given back
 'back_file': d('    n += (usz)r;\n  }\n  close(fd);', '    n += (usz)r;\n  }'),
 'back_hosts': d('  free(text);\n}\n\ntypedef struct {', '}\n\ntypedef struct {'),
 'back_conf_text': d('    free(c->text);\n', ''),
 'back_conf': d('    free(c->text);\n    free(c);', '    free(c->text);'),
 'back_tcp_message': d('  free(m);\ndone:', 'done:'),
 'back_tcp_socket': d('done:\n  close(fd);\n', 'done:\n'),
 'back_udp_socket': d('    }\n  }\n  close(fd);\n  return rcode;', '    }\n  }\n  return rcode;'),
 'back_reach_socket': d('  int ok = connect(fd, h.b, h.len) == 0;\n  close(fd);', '  int ok = connect(fd, h.b, h.len) == 0;'),
 'back_rank': d('  free(rank);\n', ''),

 # ---- the order of the addresses
 'order_none': d('  if (!r->n) { r->err = NE_UNRESOLVABLE; return; }\n  dns_order(r);', '  if (!r->n) { r->err = NE_UNRESOLVABLE; return; }'),
 'order_reachable': d('    rank[i] = (u8)((dns_reachable(a) ? 0 : 2) + (a->v6 ? 0 : 1));', '    rank[i] = (u8)(a->v6 ? 0 : 1);'),
 'order_family': d('    rank[i] = (u8)((dns_reachable(a) ? 0 : 2) + (a->v6 ? 0 : 1));', '    rank[i] = (u8)(dns_reachable(a) ? 0 : 2);'),
 'order_ip4_first': d('    rank[i] = (u8)((dns_reachable(a) ? 0 : 2) + (a->v6 ? 0 : 1));', '    rank[i] = (u8)((dns_reachable(a) ? 0 : 2) + (a->v6 ? 1 : 0));'),
 'order_family_over_reach': d('    rank[i] = (u8)((dns_reachable(a) ? 0 : 2) + (a->v6 ? 0 : 1));', '    rank[i] = (u8)((dns_reachable(a) ? 0 : 1) + (a->v6 ? 0 : 2));'),
 'order_stable': d('    for (; j && rank[j - 1] > k; j--) {', '    for (; j && rank[j - 1] >= k; j--) {'),
}
EQUIVALENT = {
 'name_percent_second': 'a % before a digit of sixteen and something that is none: the byte made of the '
                        'two is 0xff, and such a byte is no part of a name either',
 'zone_any': "a name server that is no link's own with a zone that is an interface's name: the kernel "
             'has no use for the zone of such an address, and the questions go where they went',
 'server_zone_first': 'the address ends at its first %, and with the address the walk that looks for one',
}
TARGETS = ['build/warmc', 'build/warmwasip2-macos.a', 'build/warmwasip2.a', 'build/dns_test']
SOURCES = ['src', 'rt']
OWN = ['rt', 'warmwasip2-macos.a', 'warmwasip2.a', 'wasip2run', 'wasilinux', 'dns_test',
       'dns_test.dSYM']
SUITES = (
    ('sockets', ['./test/run_wasip2.sh'], {'WASIP2_ONLY': 'sockets', 'WASIP2_SANDBOX': 'must'}),
    ('resolver', ['./test/run_wasi_linux.sh'], {'WASI_LINUX_ONLY': 'resolver'}),
    ('made-up', ['python3', 'test/run_dns.py'], {}),
)
