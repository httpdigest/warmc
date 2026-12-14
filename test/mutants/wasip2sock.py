"""wasi:sockets of the WASI 0.2 host (rt/wasip2sock.inc, and what
rt/wasip2.c has of it: a socket's pollables, its streams' error resource,
the waits that push a write on): how the host's errors are named, how an
address is carried to the host and back and which addresses a socket of a
family takes, the options' bounds, what each call of a TCP socket answers
in each state and in which order its checks are made, when a connect is
asked of the host and when it is found done, what a shutdown and a drop
tell the peer, what an output stream permits and what a write that goes
beyond it does, the datagram streams' rules -- one pair at a time, sixteen
datagrams, the peer's alone -- what a program not given the network is
told, and the switches that give it -- mutated.

Killed by the sockets cases of test/run_wasip2.sh alone (WASIP2_ONLY), which
hold the host to wasmtime line for line: test/wasip2/sockets.c a part a
run, what traps, and test/wasip2/sockpeer.py for the bytes a write left
with the host.  The runs are in a sandbox that has the loopback and nothing
else (WASIP2_SANDBOX=must): a host that reads an address wrong, or takes
for a domain's a name that is none, reaches nobody.

Not mutated, because no run on one machine's loopback gets there: the names
of the errors a network gives and a loopback does not (unreachable, timed
out, aborted, out of memory, access denied by the host itself); a datagram
the kernel has no room for, which is kept and sent later; a write that
fails while it is under way behind the program's back; a list that is
outside a memory with a guard region behind it, where the read faults as
the host's own check would have trapped; a stream's error by its code,
which a program sees in the words of to-debug-string alone, and those are
each host's own; an address's flow, which goes to the kernel and does not
come back; the bounds a kernel's own repeat -- the listen queue's length,
the times of a keep-alive, the hops of an IPv6 socket.  Nor what only
Linux shows: the half of a buffer's size, accept's errors, the sending
side's end at a drop, the route of a datagram socket's peer before, the
look at a connect that is not done, a peer's address before there is one.

What a name is -- an address, a domain's, or neither -- and the resolver
of the Linux host are test/mutants/wasip2dns.py's."""
S = 'rt/wasip2sock.inc'
H = 'rt/wasip2.c'
def m(old, new): return (S, [(old, new)])
def h(old, new): return (H, [(old, new)])
def n(old, new): return ('rt/wasip2name.inc', [(old, new)])
INVAL = '{ net_result(vm, ret, 1, NE_INVAL); return 0; }'
M = {
 # ---- the host's errors by name
 'ec_in_use': m('case E_ADDRINUSE: return NE_IN_USE;', 'case E_ADDRINUSE: return NE_UNKNOWN;'),
 'ec_not_bindable': m('case E_ADDRNOTAVAIL: return NE_NOT_BINDABLE;',
                      'case E_ADDRNOTAVAIL: return NE_UNKNOWN;'),
 'ec_refused': m('case E_CONNREFUSED: return NE_REFUSED;', 'case E_CONNREFUSED: return NE_UNKNOWN;'),
 'ec_too_large': m('case E_MSGSIZE: return NE_TOO_LARGE;', 'case E_MSGSIZE: return NE_UNKNOWN;'),
 # ---- an address to the host and from it
 'host_port': m('  h->b[2] = (u8)(a->port >> 8);\n  h->b[3] = (u8)a->port;',
                '  h->b[3] = (u8)(a->port >> 8);\n  h->b[2] = (u8)a->port;'),
 'host_scope': m('  __builtin_memcpy(h->b + 24, &a->scope, 4);\n', ''),
 'of_host_port': m('a->port = (u16)((h->b[2] << 8) | h->b[3]);', 'a->port = (u16)((h->b[3] << 8) | h->b[2]);'),
 'of_host_scope': m('  __builtin_memcpy(&a->scope, h->b + 24, 4);\n', ''),
 # two addresses the same though their ports are not, their hosts, their flows
 'same_port': m('  if (a->v6 != b->v6 || a->port != b->port) return 0;', '  if (a->v6 != b->v6) return 0;'),
 'same_ip': m('    if (a->ip[i] != b->ip[i]) return 0;\n', '    if (a->ip[i] != b->ip[i]) break;\n'),
 'same_flow': m('  return !a->v6 || (a->flow == b->flow && a->scope == b->scope);',
                '  return !a->v6 || a->scope == b->scope;'),
 'same_scope': m('  return !a->v6 || (a->flow == b->flow && a->scope == b->scope);',
                 '  return !a->v6 || a->flow == b->flow;'),
 # ---- which addresses a socket of a family takes
 'mapped': m('(!ip6_mapped(a->ip) && !ip6_compatible(a->ip))', '(!ip6_compatible(a->ip))'),
 'mapped_ffff': n("  return ip[10] == 0xff && ip[11] == 0xff;", "  return ip[10] == 0xff;"),
 'mapped_zeroes': n('  for (int i = 0; i < 10; i++) if (ip[i]) return 0;\n  return ip[10]',
                    '  for (int i = 1; i < 10; i++) if (ip[i]) return 0;\n  return ip[10]'),
 'compatible': m('(!ip6_mapped(a->ip) && !ip6_compatible(a->ip))', '(!ip6_mapped(a->ip))'),
 # ::1 one of them, and ::
 'compatible_one': m('ip[14] || ip[15] > 1;', 'ip[14] || ip[15] > 0;'),
 'compatible_none': m('ip[14] || ip[15] > 1;', 'ip[14] || 1;'),
 'compatible_zeroes': m('  for (int i = 0; i < 12; i++) if (ip[i]) return 0;\n  return ip[12]',
                        '  for (int i = 0; i < 10; i++) if (ip[i]) return 0;\n  return ip[12]'),
 'family': m('  if (a->v6 != (u8)v6) return 0;\n', ''),
 'unicast_v6': m('  if (a->v6) return ip[0] != 0xff;', '  if (a->v6) return 1;'),
 'unicast_group': m('  if ((ip[0] & 0xf0) == 0xe0) return 0;\n', ''),
 'unicast_group_all': m('  if ((ip[0] & 0xf0) == 0xe0) return 0;', '  if (ip[0] == 0xe0) return 0;'),
 'unicast_everybody': m('  return !(ip[0] == 255 && ip[1] == 255 && ip[2] == 255 && ip[3] == 255);',
                        '  return 1;'),
 'unicast_everybody_all': m('  return !(ip[0] == 255 && ip[1] == 255 && ip[2] == 255 && ip[3] == 255);',
                            '  return !(ip[0] == 255 && ip[1] == 255 && ip[2] == 255);'),
 'remote_port': m('  return any && a->port;', '  return any;'),
 'remote_any': m('  return any && a->port;', '  return a->port;'),
 # ---- an address as a call carries it, and as the memory holds it
 'lift_case': m('  if ((u32)tag > 1) contract("an ip-socket-address that is of neither family");\n', ''),
 'lift_port': m('  a->port = (u16)v[0];\n  if (!a->v6) {\n    for (int i = 0; i < 4; i++) a->ip[i] = (u8)v[1 + i];',
                '  a->port = (u16)v[1];\n  if (!a->v6) {\n    for (int i = 0; i < 4; i++) a->ip[i] = (u8)v[1 + i];'),
 'lift_ip4': m('a->ip[i] = (u8)v[1 + i];', 'a->ip[i] = (u8)v[4 - i];'),
 'lift_ip6': m('    a->ip[2 * i] = (u8)(v[2 + i] >> 8);\n    a->ip[2 * i + 1] = (u8)v[2 + i];',
               '    a->ip[2 * i + 1] = (u8)(v[2 + i] >> 8);\n    a->ip[2 * i] = (u8)v[2 + i];'),
 'lift_scope': m('  a->scope = (u32)v[10];\n', ''),
 'lower_family': m('  put8(vm, at, a->v6);\n  put16(vm, at + 4, a->port);', '  put8(vm, at, 0);\n  put16(vm, at + 4, a->port);'),
 'lower_port': m('  put16(vm, at + 4, a->port);', '  put16(vm, at + 4, (u16)(a->port >> 8 | a->port << 8));'),
 'lower_ip4': m('put8(vm, at + 6 + (u64)i, a->ip[i]);', 'put8(vm, at + 6 + (u64)i, a->ip[3 - i]);'),
 'lower_flow': m('  put32(vm, at + 8, a->flow);', '  put32(vm, at + 8, a->flow + 1);'),
 'lower_ip6': m('put16(vm, at + 12 + 2 * (u64)i, (u16)((a->ip[2 * i] << 8) | a->ip[2 * i + 1]));',
                'put16(vm, at + 12 + 2 * (u64)i, (u16)((a->ip[2 * i + 1] << 8) | a->ip[2 * i]));'),
 'lower_scope': m('  put32(vm, at + 28, a->scope);', '  put32(vm, at + 28, a->scope + 1);'),
 'mem_family': m('  a->v6 = m[0];\n', '  a->v6 = 0;\n'),
 'mem_port': m('  a->port = (u16)(m[4] | (m[5] << 8));', '  a->port = (u16)(m[5] | (m[4] << 8));'),
 'mem_ip4': m('a->ip[i] = m[6 + i];', 'a->ip[i] = m[9 - i];'),
 'mem_flow': m('  __builtin_memcpy(&a->flow, m + 8, 4);\n', ''),
 'mem_ip6': m('    a->ip[2 * i] = m[13 + 2 * i];\n    a->ip[2 * i + 1] = m[12 + 2 * i];',
              '    a->ip[2 * i] = m[12 + 2 * i];\n    a->ip[2 * i + 1] = m[13 + 2 * i];'),
 'mem_scope': m('  __builtin_memcpy(&a->scope, m + 28, 4);\n', ''),
 # ---- a new socket
 # an IPv6 socket that speaks IPv4 too
 'v6only': m('      (v6 && setsockopt(fd, N_IPPROTO_IPV6, N_IPV6_V6ONLY, &one, sizeof one) < 0)) {',
             '      (0 && setsockopt(fd, N_IPPROTO_IPV6, N_IPV6_V6ONLY, &one, sizeof one) < 0)) {'),
 'tcp_family_case': m('  if ((u32)family > 1) contract("an ip-address-family that is none");\n'
                      '  if (!g_net_tcp)', '  if (!g_net_tcp)'),
 'tcp_denied': m('  if (!g_net_tcp) { net_result(vm, ret, 4, NE_ACCESS); return 0; }\n', ''),
 'udp_family_case': m('  if ((u32)family > 1) contract("an ip-address-family that is none");\n'
                      '  if (!g_net_udp)', '  if (!g_net_udp)'),
 'udp_denied': m('  if (!g_net_udp) { net_result(vm, ret, 4, NE_ACCESS); return 0; }\n', ''),
 # ---- the options
 'hops_zero': m('  if (!v) ' + INVAL + '\n', ''),
 'hops_get': m('  put8(vm, ret, 0);\n  put8(vm, ret + 1, (u8)v);', '  put8(vm, ret, 0);\n  put8(vm, ret + 1, (u8)(v + 1));'),
 'buf_cut': m('  if (value > 0x7fffffffull) value = 0x7fffffffull;\n  int v = (int)value;', '  int v = (int)value;'),
 # a size the host cannot grant an error
 'buf_wish': m(' < 0 && h_errno != E_NOBUFS) {', ' < 0) {'),
 'time_unit': m('(u64)(unsigned)v * 1000000000ull);', '(u64)(unsigned)v * 1000000ull);'),
 'time_zero': m('  if (!value) ' + INVAL + '\n  if (!tcp_opt(vm, t, ret, 1)) return 0;\n  if (value > 32767 * second)',
                '  if (!tcp_opt(vm, t, ret, 1)) return 0;\n  if (value > 32767 * second)'),
 # the socket's state before the value
 'time_order': m('  if (!value) ' + INVAL + '\n  if (!tcp_opt(vm, t, ret, 1)) return 0;\n  if (value > 32767 * second)',
                 '  if (!tcp_opt(vm, t, ret, 1)) return 0;\n  if (!value) ' + INVAL + '\n  if (value > 32767 * second)'),
 'time_most': m('  if (value > 32767 * second) value = 32767 * second;\n', ''),
 'time_most_off': m('  if (value > 32767 * second) value = 32767 * second;',
                    '  if (value > 32767 * second) value = 32766 * second;'),
 # a part of a second no second
 'time_part': m('  int v = (int)((value + second - 1) / second);', '  int v = (int)(value / second);'),
 'count_zero': m('  if (!n) ' + INVAL + '\n  if (n > 127) n = 127;', '  if (n > 127) n = 127;'),
 'count_most': m('  if (n > 127) n = 127;\n', ''),
 'count_most_off': m('  if (n > 127) n = 127;', '  if (n > 126) n = 126;'),
 'count_order': m('  if (!n) ' + INVAL + '\n  if (n > 127) n = 127;\n  int v = (int)n;\n  if (!tcp_opt(vm, t, ret, 1)) return 0;',
                  '  if (!tcp_opt(vm, t, ret, 1)) return 0;\n  if (!n) ' + INVAL + '\n  if (n > 127) n = 127;\n  int v = (int)n;'),
 'backlog_zero': m('  if (!value) ' + INVAL + '\n  if (value > 0x7fffffffull) value = 0x7fffffffull;\n  if (t->state == TS_CLOSED)',
                   '  if (value > 0x7fffffffull) value = 0x7fffffffull;\n  if (t->state == TS_CLOSED)'),
 'backlog_closed': m('  if (t->state == TS_CLOSED) { net_result(vm, ret, 1, t->err); return 0; }\n'
                     '  if (t->state == TS_CONNECTING || t->state == TS_CONNECTED) {',
                     '  if (t->state == TS_CONNECTING || t->state == TS_CONNECTED) {'),
 'backlog_connecting': m('  if (t->state == TS_CONNECTING || t->state == TS_CONNECTED) {',
                         '  if (t->state == TS_CONNECTED) {'),
 'backlog_connected': m('  if (t->state == TS_CONNECTING || t->state == TS_CONNECTED) {',
                        '  if (t->state == TS_CONNECTING) {'),
 # no option of a socket that is connecting, and a closed one's error
 'opt_connecting': m('  if (t->state == TS_CONNECTING) { net_result(vm, ret, at, NE_STATE); return 0; }\n', ''),
 'opt_closed': m('  if (t->state == TS_CLOSED) { net_result(vm, ret, at, t->err); return 0; }\n  return 1;', '  return 1;'),
 # what macOS does not hand on to the sockets a listener accepts
 'kept_rcvbuf': m('  if (set) t->opt_rcvbuf = set;\n', ''),
 'kept_sndbuf': m('  if (set) t->opt_sndbuf = set;\n', ''),
 'kept_hops': m('  if (set) t->opt_hops = (u32)set;\n', ''),
 'kept_idle': m('  if (set) t->opt_idle = set;\n', ''),
 # ---- a TCP socket's calls, state by state
 'bind_conflict': m('  if (t->op != OP_NONE) ec = NE_CONFLICT;\n  else if (t->bound || t->state != TS_DEFAULT) ec = NE_STATE;',
                    '  if (t->bound || t->state != TS_DEFAULT) ec = NE_STATE;'),
 'bind_bound': m('  else if (t->bound || t->state != TS_DEFAULT) ec = NE_STATE;',
                 '  else if (t->state != TS_DEFAULT) ec = NE_STATE;'),
 'bind_state': m('  else if (t->bound || t->state != TS_DEFAULT) ec = NE_STATE;', '  else if (t->bound) ec = NE_STATE;'),
 # the address before the state
 'bind_order': m('  else if (t->bound || t->state != TS_DEFAULT) ec = NE_STATE;\n'
                 '  else if (!addr_unicast(&a) || !addr_family_ok(&a, t->v6)) ec = NE_INVAL;',
                 '  else if (!addr_unicast(&a) || !addr_family_ok(&a, t->v6)) ec = NE_INVAL;\n'
                 '  else if (t->bound || t->state != TS_DEFAULT) ec = NE_STATE;'),
 'bind_unicast': m('  else if (!addr_unicast(&a) || !addr_family_ok(&a, t->v6)) ec = NE_INVAL;\n  else if (!g_net_addrs)',
                   '  else if (!addr_family_ok(&a, t->v6)) ec = NE_INVAL;\n  else if (!g_net_addrs)'),
 'bind_family': m('  else if (!addr_unicast(&a) || !addr_family_ok(&a, t->v6)) ec = NE_INVAL;\n  else if (!g_net_addrs)',
                  '  else if (!addr_unicast(&a)) ec = NE_INVAL;\n  else if (!g_net_addrs)'),
 'bind_denied': m('!addr_family_ok(&a, t->v6)) ec = NE_INVAL;\n  else if (!g_net_addrs) ec = NE_ACCESS;\n',
                  '!addr_family_ok(&a, t->v6)) ec = NE_INVAL;\n'),
 # an address no socket takes not said where the network is not given
 'bind_denied_order': m('  else if (!addr_unicast(&a) || !addr_family_ok(&a, t->v6)) ec = NE_INVAL;\n'
                        '  else if (!g_net_addrs) ec = NE_ACCESS;',
                        '  else if (!g_net_addrs) ec = NE_ACCESS;\n'
                        '  else if (!addr_unicast(&a) || !addr_family_ok(&a, t->v6)) ec = NE_INVAL;'),
 # a port a server has just left not taken again
 'bind_reuse': m('  setsockopt(t->fd, N_SOL_SOCKET, N_SO_REUSEADDR, &one, sizeof one);\n', ''),
 'bind_bound_mark': m('  t->bound = 1;\n  t->op = OP_BIND;', '  t->op = OP_BIND;'),
 'bind_op': m('  t->bound = 1;\n  t->op = OP_BIND;', '  t->bound = 1;'),
 'finish_none': m('  if (t->op != op) { net_result(vm, ret, 1, NE_NOT_IN_PROGRESS); return 0; }\n', ''),
 'finish_twice': m('  if (t->op != op) { net_result(vm, ret, 1, NE_NOT_IN_PROGRESS); return 0; }\n  t->op = OP_NONE;',
                   '  if (t->op != op) { net_result(vm, ret, 1, NE_NOT_IN_PROGRESS); return 0; }'),
 'connect_conflict': m('  if (t->op != OP_NONE) ec = NE_CONFLICT;\n  else if (t->state != TS_DEFAULT) ec = NE_STATE;\n  else if (!addr_unicast(&a) ||',
                       '  if (t->state != TS_DEFAULT) ec = NE_STATE;\n  else if (!addr_unicast(&a) ||'),
 'connect_state': m('  else if (t->state != TS_DEFAULT) ec = NE_STATE;\n  else if (!addr_unicast(&a) || !addr_remote_ok(&a)',
                    '  else if (!addr_unicast(&a) || !addr_remote_ok(&a)'),
 'connect_order': m('  else if (t->state != TS_DEFAULT) ec = NE_STATE;\n'
                    '  else if (!addr_unicast(&a) || !addr_remote_ok(&a) || !addr_family_ok(&a, t->v6))\n'
                    '    ec = NE_INVAL;',
                    '  else if (!addr_unicast(&a) || !addr_remote_ok(&a) || !addr_family_ok(&a, t->v6))\n'
                    '    ec = NE_INVAL;\n'
                    '  else if (t->state != TS_DEFAULT) ec = NE_STATE;'),
 'connect_unicast': m('  else if (!addr_unicast(&a) || !addr_remote_ok(&a) || !addr_family_ok(&a, t->v6))',
                      '  else if (!addr_remote_ok(&a) || !addr_family_ok(&a, t->v6))'),
 'connect_remote': m('  else if (!addr_unicast(&a) || !addr_remote_ok(&a) || !addr_family_ok(&a, t->v6))',
                     '  else if (!addr_unicast(&a) || !addr_family_ok(&a, t->v6))'),
 'connect_family': m('  else if (!addr_unicast(&a) || !addr_remote_ok(&a) || !addr_family_ok(&a, t->v6))',
                     '  else if (!addr_unicast(&a) || !addr_remote_ok(&a))'),
 'connect_op': m('  t->conn = CN_NEW;\n  t->op = OP_CONNECT;', '  t->conn = CN_NEW;'),
 # a connect to anywhere by a program that was not given the addresses
 'connect_denied': m('    if (!g_net_addrs) { tcp_fail(t, NE_ACCESS); return; }\n', ''),
 # a connect that failed a connection
 'connect_error': m('  if (e) { tcp_fail(t, net_ec(e)); return; }\n  t->state = TS_CONNECTED;', '  t->state = TS_CONNECTED;'),
 'finish_connect_none': m('  if (t->op != OP_CONNECT) { net_result(vm, ret, 4, NE_NOT_IN_PROGRESS); return 0; }\n', ''),
 'finish_connect_twice': m('  t->op = OP_NONE;\n  if (t->state == TS_CLOSED) { net_result(vm, ret, 4, t->err); return 0; }',
                           '  if (t->state == TS_CLOSED) { net_result(vm, ret, 4, t->err); return 0; }'),
 'finish_connect_closed': m('  if (t->state == TS_CLOSED) { net_result(vm, ret, 4, t->err); return 0; }\n  t->streams = 1;',
                            '  t->streams = 1;'),
 'connect_streams': m('  t->streams = 1;\n  put8(vm, ret, 0);', '  put8(vm, ret, 0);'),
 # the socket closed by an error is closed with the error's name
 'fail_error': m('  t->state = TS_CLOSED;\n  t->err = ec;', '  t->state = TS_CLOSED;\n  t->err = NE_UNKNOWN;'),
 'listen_conflict': m('  if (t->op != OP_NONE) ec = NE_CONFLICT;\n  else if (t->state != TS_DEFAULT || !t->bound) ec = NE_STATE;',
                      '  if (t->state != TS_DEFAULT || !t->bound) ec = NE_STATE;'),
 'listen_state': m('  else if (t->state != TS_DEFAULT || !t->bound) ec = NE_STATE;', '  else if (!t->bound) ec = NE_STATE;'),
 'listen_unbound': m('  else if (t->state != TS_DEFAULT || !t->bound) ec = NE_STATE;',
                     '  else if (t->state != TS_DEFAULT) ec = NE_STATE;'),
 'listen_listening': m('  t->state = TS_LISTENING;\n  t->listener = 1;', '  t->listener = 1;'),
 'listen_listener': m('  t->state = TS_LISTENING;\n  t->listener = 1;', '  t->state = TS_LISTENING;'),
 'listen_op': m('  t->listener = 1;\n  t->op = OP_LISTEN;', '  t->listener = 1;'),
 'accept_state': m('  if (!t->listener) { net_result(vm, ret, 4, NE_STATE); return 0; }\n', ''),
 'accept_none': m('e == E_AGAIN ? NE_WOULD_BLOCK : accept_ec(e)', 'accept_ec(e)'),
 'accept_family': m('  TcpSock *c = tcp_make(fd, t->v6);', '  TcpSock *c = tcp_make(fd, 0);'),
 'accept_connected': m('  c->state = TS_CONNECTED;\n  c->streams = 1;', '  c->streams = 1;'),
 'accept_streams': m('  c->state = TS_CONNECTED;\n  c->streams = 1;', '  c->state = TS_CONNECTED;'),
 'accept_peer': m('  c->have_peer = (u8)addr_of_host(&h, &c->peer);', '  c->have_peer = 0;'),
 'local_new': m('  if ((t->state == TS_DEFAULT && !t->bound) || t->state == TS_CONNECTING)',
                '  if (t->state == TS_CONNECTING)'),
 'local_connecting': m('  if ((t->state == TS_DEFAULT && !t->bound) || t->state == TS_CONNECTING)',
                       '  if (t->state == TS_DEFAULT && !t->bound)'),
 'local_closed': m('  else if (t->state == TS_CLOSED) net_result(vm, ret, 4, t->err);\n', ''),
 'remote_closed': m('  if (t->state == TS_CLOSED) { net_result(vm, ret, 4, t->err); return 0; }\n'
                    '  if (t->state != TS_CONNECTED)', '  if (t->state != TS_CONNECTED)'),
 'remote_once': m('    if (sock_peer(t->fd, &t->peer) < 0) { net_result(vm, ret, 4, net_ec(h_errno)); return 0; }\n'
                  '    t->have_peer = 1;',
                  '    if (sock_peer(t->fd, &t->peer) < 0) { net_result(vm, ret, 4, net_ec(h_errno)); return 0; }'),
 'is_listening': m("  return tcp_of(self)->state == TS_LISTENING;", "  return tcp_of(self)->state != TS_DEFAULT;"),
 'tcp_family': m('  return tcp_of(self)->v6;', '  return 0;'),
 # a socket's own pollable: a listener's ready with nobody to accept
 'poll_listener': h('      if (t->op != OP_NONE || !t->listener) return 1;\n', '      return 1;\n'),
 # ---- shutdown, and the drop
 'shutdown_case': m('  if ((u32)how > 2) contract("a shutdown-type that is none");\n', ''),
 'shutdown_streams': m('  if (!t->streams) { net_result(vm, ret, 1, NE_STATE); return 0; }\n', ''),
 'shutdown_receive': m('  if (how != 1) tcp_rd_close(t);\n', ''),
 'shutdown_receive_send': m('  if (how != 1) tcp_rd_close(t);', '  tcp_rd_close(t);'),
 'shutdown_both_receive': m('  if (how != 1) tcp_rd_close(t);', '  if (how == 0) tcp_rd_close(t);'),
 'shutdown_send_receive': m('  if (how != 0) {\n    if (t->wr == WR_READY) {', '  {\n    if (t->wr == WR_READY) {'),
 'shutdown_both_send': m('  if (how != 0) {\n    if (t->wr == WR_READY) {', '  if (how == 1) {\n    if (t->wr == WR_READY) {'),
 # the stream open after it
 'shutdown_closed': m('    if (t->wr == WR_READY) {\n      t->wr = WR_CLOSED;\n      shutdown(t->fd, 1 /* SHUT_WR */);',
                      '    if (t->wr == WR_READY) {\n      shutdown(t->fd, 1 /* SHUT_WR */);'),
 # the bytes a write left behind cut off by it
 'shutdown_writing': m('      t->wr = WR_CLOSING;\n      if (t->task == TASK_DONE) shutdown(t->fd, 1);',
                       '      t->wr = WR_CLOSED;\n      shutdown(t->fd, 1);'),
 'drop_children': m('  if (live->children) contract("a socket dropped while a stream or a pollable of it is alive");\n'
                    '  u32 owned = 0;\n  TcpSock *t', '  u32 owned = 0;\n  TcpSock *t'),
 # a connection closed, and not ended first: the peer is reset
 'drop_receive': m('      tcp_rd_close(t);\n      if (t->wr != WR_CLOSED) shutdown(t->fd, 1 /* SHUT_WR */);',
                   '      if (t->wr != WR_CLOSED) shutdown(t->fd, 1 /* SHUT_WR */);'),
 # ---- what an output stream permits
 'check_closed': m('  if (t->wr == WR_CLOSED) return tcp_wr_closed(t, ec);\n  if (t->wr != WR_READY) return SK_OK;',
                   '  if (t->wr != WR_READY) return SK_OK;'),
 'check_permit': m('  if (fd_now(t->fd, 4)) t->permit = IO_FILE_MAX;', '  if (fd_now(t->fd, 4)) t->permit = IO_FILE_MAX - 1;'),
 # a write found done only by a pollable
 'check_observe': m('  net_pump();\n  tcp_observe(t);\n  *permit = 0;', '  net_pump();\n  *permit = 0;'),
 'write_closed': m('  if (t->wr == WR_CLOSED) return tcp_wr_closed(t, ec);\n  if (t->wr != WR_READY || n > t->permit)',
                   '  if (t->wr != WR_READY || n > t->permit)'),
 # nothing, written while a write is under way
 'write_state': m('  if (t->wr != WR_READY || n > t->permit) contract(', '  if (n > t->permit) contract('),
 'write_permit': m('  if (t->wr != WR_READY || n > t->permit) contract(', '  if (t->wr != WR_READY) contract('),
 'write_permit_off': m('  if (t->wr != WR_READY || n > t->permit) contract(', '  if (t->wr != WR_READY || n >= t->permit) contract('),
 # the permit spent by a write of nothing, and kept by a write
 'write_nothing': m('  if (!n) return SK_OK;\n  u64 done = 0;', '  u64 done = 0;'),
 'write_spends': m('  t->permit = 0;\n  if (done == n) return SK_OK;', '  if (done == n) return SK_OK;'),
 # a peer that is gone an operation that failed
 'write_pipe': m('    t->wr = WR_CLOSED;\n    t->wr_failed = e != E_PIPE;', '    t->wr = WR_CLOSED;\n    t->wr_failed = 1;'),
 'write_failed': m('  if (!t->wr_failed) return SK_CLOSED;\n', ''),
 'flush_closed': m('  return t->wr == WR_CLOSED ? tcp_wr_closed(t, ec) : SK_OK;', '  return SK_OK;'),
 # the stream gone before the bytes it was given
 'out_dropped': m('  while ((t->wr == WR_WRITING || t->wr == WR_CLOSING) && t->task == TASK_RUNNING)\n'
                  '    sock_wait(POLL_TCP_OUT, t);\n', ''),
 # the shutdown a write was in the way of never made
 'pump_shutdown': m('  if (t->wr == WR_CLOSING) shutdown(t->fd, 1 /* SHUT_WR */);\n}', '}'),
 # bytes a write left behind waited for only where the program waits for the socket
 'wait_busy': h('    for (TcpSock *t = g_busy; t; t = t->next_busy) {\n', '    for (TcpSock *t = 0; t; t = t->next_busy) {\n'),
 'wait_read': m('  if (g_busy) wait_for(POLL_READ, fd, 0);', '  (void)fd;'),
 # ---- reading
 'read_closed': m('  net_pump();\n  if (t->rd_closed) return SK_CLOSED;', '  net_pump();'),
 'read_most': m('  if (len > IO_FILE_MAX) len = IO_FILE_MAX;\n  char *buf = malloc((usz)len);', '  char *buf = malloc((usz)len);'),
 'read_error_kind': m('    *ec = ERR_NET | net_ec(e);', '    *ec = net_ec(e);'),
 # a socket's error taken for a file's
 'error_of_a_socket': h('  if (ec & ERR_NET) { put8(vm, ret, 0); return 0; }\n', ''),
 # ---- datagrams
 'udp_bind_conflict': m('  if (u->op != OP_NONE) ec = NE_CONFLICT;\n  else if (u->bound) ec = NE_STATE;',
                        '  if (u->bound) ec = NE_STATE;'),
 'udp_bind_bound': m('  else if (u->bound) ec = NE_STATE;\n', ''),
 'udp_bind_family': m('  else if (!addr_family_ok(&a, u->v6)) ec = NE_INVAL;\n  else if (!g_net_addrs)', '  else if (!g_net_addrs)'),
 'udp_bind_denied': m('  else if (!addr_family_ok(&a, u->v6)) ec = NE_INVAL;\n  else if (!g_net_addrs) ec = NE_ACCESS;\n',
                      '  else if (!addr_family_ok(&a, u->v6)) ec = NE_INVAL;\n'),
 'udp_bind_bound_mark': m('  u->bound = 1;\n  u->op = OP_BIND;', '  u->op = OP_BIND;'),
 'udp_bind_op': m('  u->bound = 1;\n  u->op = OP_BIND;', '  u->bound = 1;'),
 'udp_finish_none': m('  if (u->op != OP_BIND) { net_result(vm, ret, 1, NE_NOT_IN_PROGRESS); return 0; }\n', ''),
 'udp_finish_twice': m('  if (u->op != OP_BIND) { net_result(vm, ret, 1, NE_NOT_IN_PROGRESS); return 0; }\n  u->op = OP_NONE;',
                       '  if (u->op != OP_BIND) { net_result(vm, ret, 1, NE_NOT_IN_PROGRESS); return 0; }'),
 # macOS's answer to forgetting the peer an error
 'udp_forget_inval': m('  if (r < 0 && (h_errno == E_INVAL || h_errno == E_AFNOSUPPORT)) r = 0;',
                       '  if (r < 0 && h_errno == E_AFNOSUPPORT) r = 0;'),
 'stream_option_case': m('  if ((u32)some > 1) contract("an option that is neither some nor none");\n', ''),
 'stream_twice': m('  if (u->streams) contract("a socket\'s streams asked for while its last are alive");\n', ''),
 'stream_unbound': m('  if (!u->bound) { net_result(vm, ret, 4, NE_STATE); return 0; }\n  if (some) {', '  if (some) {'),
 # the state after the address
 'stream_order': m('  if (!u->bound) { net_result(vm, ret, 4, NE_STATE); return 0; }\n'
                   '  if (some) {\n'
                   '    if (!addr_family_ok(&a, u->v6) || !addr_remote_ok(&a)) {\n'
                   '      net_result(vm, ret, 4, NE_INVAL);\n      return 0;\n    }\n',
                   '  if (some) {\n'
                   '    if (!addr_family_ok(&a, u->v6) || !addr_remote_ok(&a)) {\n'
                   '      net_result(vm, ret, 4, NE_INVAL);\n      return 0;\n    }\n'
                   '  }\n'
                   '  if (!u->bound) { net_result(vm, ret, 4, NE_STATE); return 0; }\n'
                   '  if (some) {\n'),
 'stream_family': m('    if (!addr_family_ok(&a, u->v6) || !addr_remote_ok(&a)) {', '    if (!addr_remote_ok(&a)) {'),
 'stream_remote': m('    if (!addr_family_ok(&a, u->v6) || !addr_remote_ok(&a)) {', '    if (!addr_family_ok(&a, u->v6)) {'),
 # the peer kept by a pair of streams to anybody
 'stream_forget': m('  } else if (u->connected) {\n    int r = udp_disconnect(u)', '  } else if (0) {\n    int r = udp_disconnect(u)'),
 'stream_filter': m('  in->filtered = u->connected;', '  in->filtered = 0;'),
 'stream_count': m('  u->streams = 2;\n', ''),
 'udp_local_unbound': m('  if (!u->bound) net_result(vm, ret, 4, NE_STATE);\n  else if (sock_local(u->fd, &a) < 0)',
                        '  if (sock_local(u->fd, &a) < 0)'),
 'udp_remote_none': m('  if (!u->connected) { net_result(vm, ret, 4, NE_STATE); return 0; }\n', ''),
 'udp_family': m('  return udp_of(self)->v6;', '  return 0;'),
 'udp_drop_children': m('  if (live->children || live->streams)\n', '  if (live->streams)\n'),
 'udp_drop_streams': m('  if (live->children || live->streams)\n', '  if (live->children)\n'),
 # more datagrams at once than sixteen; one not from the peer
 'receive_most': m('  if (max > UDP_DATAGRAMS) max = UDP_DATAGRAMS;', '  if (max > UDP_DATAGRAMS - 1) max = UDP_DATAGRAMS - 1;'),
 'receive_filter': m('    if (in->filtered && !addr_same(&in->from, &from)) continue;\n', ''),
 'udp_in_children': m('  if (live->children) contract("a datagram stream dropped while a pollable of it is alive");\n'
                      '  u32 owned = 0;\n  UdpIn *in', '  u32 owned = 0;\n  UdpIn *in'),
 'udp_in_count': m('  in->s->streams--;\n', ''),
 'udp_out_children': m('  if (live->children) contract("a datagram stream dropped while a pollable of it is alive");\n'
                       '  u32 owned = 0;\n  UdpOut *o', '  u32 owned = 0;\n  UdpOut *o'),
 'udp_out_count': m('  o->s->streams--;\n', ''),
 'check_send': m('  o->permit = o->pending ? 0 : UDP_DATAGRAMS;', '  o->permit = o->pending ? 0 : UDP_DATAGRAMS + 1;'),
 'send_unaligned': m('  if (len && (ptr & 3)) contract("a list\'s pointer that is not aligned");\n', ''),
 'send_option_case': m('    if (m[8] > 1) contract("an option that is neither some nor none");\n', ''),
 'send_address_case': m('    if (m[8] && m[12] > 1) contract("an ip-socket-address that is of neither family");\n', ''),
 # a send of nothing spends the permit
 'send_nothing': m('  if (!len) { put8(vm, ret, 0); put64(vm, ret + 8, 0); return 0; }\n', ''),
 'send_permit': m('  if (len > o->permit) contract("more datagrams than check-send permits");\n', ''),
 'send_permit_off': m('  if (len > o->permit) contract(', '  if (len >= o->permit) contract('),
 'send_spends': m('  o->permit = 0;\n\n  UdpSock *u = o->s;', '\n  UdpSock *u = o->s;'),
 'send_remote': m('        if (!addr_remote_ok(&to) || !addr_family_ok(&to, u->v6) ||',
                  '        if (!addr_family_ok(&to, u->v6) ||'),
 'send_family': m('        if (!addr_remote_ok(&to) || !addr_family_ok(&to, u->v6) ||',
                  '        if (!addr_remote_ok(&to) ||'),
 # to somebody else than the peer
 'send_other': m('            (u->connected && !addr_same(&u->peer, &to))) {', '            0) {'),
 # to nobody, by a socket that has no peer
 'send_nobody': m('      } else if (!u->connected) {\n        ec = NE_INVAL;\n        bad = 1;\n      }', '      }'),
 # the peer named to the host, which then says the socket has one
 'send_to_peer': m('        to_peer = u->connected && addr_same(&u->peer, &to);', '        to_peer = 0;'),
 # an error though datagrams went before it
 'send_some': m('      if (count) break;\n      net_result(vm, ret, 8, ec);', '      net_result(vm, ret, 8, ec);'),
 'send_count': m('    count++;\n  }\n  put8(vm, ret, 0);\n  put64(vm, ret + 8, count);', '    count++;\n  }\n  put8(vm, ret, 0);\n  put64(vm, ret + 8, len);'),

 # ---- the switches that give the network, all of it or in part
 'flag_tcp_alone': h('  g_net_tcp = (u8)(tcp < 0 ? net : tcp);', '  g_net_tcp = (u8)net;'),
 'flag_tcp_with_net': h('  g_net_tcp = (u8)(tcp < 0 ? net : tcp);', '  g_net_tcp = (u8)(tcp < 0 ? 0 : tcp);'),
 'flag_udp_alone': h('  g_net_udp = (u8)(udp < 0 ? net : udp);', '  g_net_udp = (u8)net;'),
 'flag_udp_with_net': h('  g_net_udp = (u8)(udp < 0 ? net : udp);', '  g_net_udp = (u8)(udp < 0 ? 0 : udp);'),
 'flag_addrs_by_kind': h('  g_net_addrs = (u8)net;', '  g_net_addrs = (u8)(net || tcp > 0 || udp > 0);'),
 'flag_lookup_value': h('      g_net_lookup = (u8)yn;', '      g_net_lookup = 1;'),
 'flag_lookup_with_net': h('  g_net_addrs = (u8)net;', '  g_net_addrs = (u8)net;\n  if (net) g_net_lookup = 1;'),
 'flag_name_whole': h('  if (name[i]) return -1;\n  if (!a[i]) return 1;\n  if (a[i] != \'=\'', '  if (name[i]) return -1;\n  if (a[i] != \'=\') return 1;\n  if (a[i] != \'=\''),
 'flag_value_none': h("  if (a[i] != '=' || !a[i + 1] || a[i + 2]) return -1;", "  if (a[i] != '=' || a[i + 2]) return -1;"),
 'flag_value_long': h("  if (a[i] != '=' || !a[i + 1] || a[i + 2]) return -1;", "  if (a[i] != '=' || !a[i + 1]) return -1;"),
 'flag_value_y': h("  return a[i + 1] == 'y' ? 1 : a[i + 1] == 'n' ? 0 : -1;", "  return a[i + 1] != 'n' ? 1 : 0;"),
 'flag_value_n': h("  return a[i + 1] == 'y' ? 1 : a[i + 1] == 'n' ? 0 : -1;", "  return a[i + 1] == 'y' ? 1 : 0;"),
 'flag_value_swapped': h("  return a[i + 1] == 'y' ? 1 : a[i + 1] == 'n' ? 0 : -1;", "  return a[i + 1] == 'y' ? 0 : a[i + 1] == 'n' ? 1 : -1;"),
}
EQUIVALENT = {
 'flag_value_none': 'a switch that ends at its = is no switch either way: the test keeps the byte '
                    "after the argument's end, which is not the argument's, from being looked at",
}
TARGETS = ['build/warmc', 'build/warmwasip2-macos.a']
SOURCES = ['src', 'rt']
OWN = ['rt', 'warmwasip2-macos.a', 'wasip2run']
SUITES = (
    ('sockets', ['./test/run_wasip2.sh'], {'WASIP2_ONLY': 'sockets', 'WASIP2_SANDBOX': 'must'}),
)
