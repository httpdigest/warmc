"""The WASI 0.2 host's streams, errors, random numbers, clock resolutions,
advice, times and object identity (rt/wasip2.c): each bound a call traps
past, each count a read, skip or splice gives, where a stream ends and
where it fails, what an error resource holds, how a new-timestamp becomes a
time, which link a name's times are set through, what makes two descriptors
one object; and what the canonical ABI has a call trap for -- a result's
pointer, a string, a variant's case, lifted before the call answers --
with the descriptor's own rules: a name is looked up under a directory, a
read or a write of nothing is one, a stream that appends does at the
file's end, a time before 1970 is none, a host's name that is no string
is not handed out -- mutated.  Killed by test/run_wasip2.sh: test/wasip2's
direct.c, sweep.c, times.c, traps.c and closed.c against wasmtime,
realloc.wat for what the component's allocator is asked and held to,
unguarded.wat for a string outside a memory that has no guard region
behind it (behind a program's first memory a read past the end faults and
traps as the host's own check would have), iomax.go for the bound of one
read, and test/wasip2_layout.py for what the source says of the bindings.  Runs on macOS: the runtime it builds is
macOS's, and the two file systems' roots of one inode number are found
there.  The walk and the open the host shares with preview 1's are
test/mutants/wasifs.py's."""
C = 'rt/wasip2.c'
def m(old, new): return (C, [(old, new)])
M = {
 # ---- the bounds a write traps past
 'bwf_max': m('  if (len > BLOCKING_WRITE_MAX)\n'
              '    contract("blocking-write-and-flush of more than 4096 bytes");\n', ''),
 'bwf_max_off': m('  if (len > BLOCKING_WRITE_MAX)\n'
                  '    contract("blocking-write-and-flush of more than 4096 bytes");\n',
                  '  if (len >= BLOCKING_WRITE_MAX)\n'
                  '    contract("blocking-write-and-flush of more than 4096 bytes");\n'),
 'write_permit': m('  if (len > io_max(s)) contract("a write of more than check-write permits");\n', ''),
 'write_permit_off': m('  if (len > io_max(s)) contract("a write of more than check-write permits");',
                       '  if (len >= io_max(s)) contract("a write of more than check-write permits");'),
 'zeroes_permit': m('  if (len > io_max(s)) contract("more zeroes than check-write permits");\n', ''),
 'zeroes_permit_off': m('  if (len > io_max(s)) contract("more zeroes than check-write permits");',
                        '  if (len >= io_max(s)) contract("more zeroes than check-write permits");'),
 'bwz_max': m('  if (len > BLOCKING_WRITE_MAX)\n'
              '    contract("blocking-write-zeroes-and-flush of more than 4096 bytes");\n', ''),
 'bwz_max_off': m('  if (len > BLOCKING_WRITE_MAX)\n'
                  '    contract("blocking-write-zeroes-and-flush of more than 4096 bytes");\n',
                  '  if (len >= BLOCKING_WRITE_MAX)\n'
                  '    contract("blocking-write-zeroes-and-flush of more than 4096 bytes");\n'),
 # a list that is not in the memory written from all the same
 'list_oob': m('  if (!ok(vm, ptr, len)) warmc_trap(TRAP_MEM_OOB);\n', ''),
 # ---- writing
 # zeroes: the first 4096 of them alone
 'zeroes_once': m('  while (len) {\n    u64 n = len < sizeof g_zeroes ? len : sizeof g_zeroes;',
                  '  if (len) {\n    u64 n = len < sizeof g_zeroes ? len : sizeof g_zeroes;'),
 # a write of zeroes that failed said to be done
 'zeroes_err': m('    if (stream_put(s, g_zeroes, n, &ec) < 0) {\n'
                 '      stream_put_failed(vm, ret, 4, ec);\n      return 0;\n    }\n',
                 '    (void)stream_put(s, g_zeroes, n, &ec);\n'),
 # a stream that stays where it was
 'put_pos': m('  s->pos += done;\n  return bad;', '  return bad;'),
 # the error of a write at a position taken from its result
 'put_errno': m('      r = pwrite(s->fd, p + done, (usz)(n - done), (long long)(s->pos + done));\n'
                '      e = h_errno;',
                '      r = pwrite(s->fd, p + done, (usz)(n - done), (long long)(s->pos + done));\n'
                '      e = (int)-r;'),
 # a pipe nobody reads an operation that failed
 'pipe_failed': m('  if (ec == EC_PIPE) stream_closed(vm, ret, at);\n  else stream_failed(vm, ret, at, ec);',
                  '  stream_failed(vm, ret, at, ec);'),
 # ---- reading
 # one read of any length
 'take_clamp': m('  *out = 0;\n  if (len > io_max(s)) len = io_max(s);\n', '  *out = 0;\n'),
 # (a position that stands still reads for ever; one that moves on a byte
 # too far does not)
 'take_pos': m('  s->pos += (u64)r;\n  *out = buf;', '  s->pos += (u64)r + 1;\n  *out = buf;'),
 'take_errno': m('    r = pread(s->fd, buf, (usz)len, (long long)s->pos);\n    e = h_errno;',
                 '    r = pread(s->fd, buf, (usz)len, (long long)s->pos);\n    e = (int)-r;'),
 # ---- one read, as a read, a skip and a splice make it
 # at the end, nothing and no end; nothing asked for, the end; an error, the end
 # (not taken out: a program that reads to a stream's end would read for ever)
 'in_closed': m('  if (!r && len) { free(*out); *out = 0; return SK_CLOSED; }',
                '  if (!r && len) { free(*out); *out = 0; *ec = 0; return SK_FAILED; }'),
 'in_zero': m('  if (!r && len) { free(*out); *out = 0; return SK_CLOSED; }',
              '  if (!r) { free(*out); *out = 0; return SK_CLOSED; }'),
 'in_err': m('  long r = stream_take(s, len, out, ec);\n  if (r < 0) return SK_FAILED;',
             '  long r = stream_take(s, len, out, ec);\n  if (r < 0) return SK_CLOSED;'),
 # what a call on a stream came to, said the other way round
 'end_kind': m('  if (k == SK_CLOSED) stream_closed(vm, ret, at);\n  else stream_failed(vm, ret, at, ec);\n}\n\nstatic u64 p2_exit',
               '  if (k != SK_CLOSED) stream_closed(vm, ret, at);\n  else stream_failed(vm, ret, at, ec);\n}\n\nstatic u64 p2_exit'),
 # ---- skipping
 'skip_end': m('  int k = stream_in(s, len, block, &buf, &n, &ec);\n'
               '  if (k) { stream_end(vm, ret, 8, k, ec); return 0; }\n  free(buf);',
               '  int k = stream_in(s, len, block, &buf, &n, &ec);\n  free(buf);'),
 # the count where a result<_, stream-error> has its error
 'skip_at': m('  free(buf);\n  put8(vm, ret, 0);\n  put64(vm, ret + 8, n);',
              '  free(buf);\n  put8(vm, ret, 0);\n  put64(vm, ret + 4, n);'),
 # ---- splicing
 # more than the destination permits
 'splice_permit': m('  if (len > permit) len = permit;\n', ''),
 # the source's end not the call's
 'splice_closed': m('  if (len) k = stream_in(s, len, block, &buf, &n, &ec);\n'
                    '  if (k) { stream_end(vm, ret, 8, k, ec); return 0; }\n',
                    '  if (len) k = stream_in(s, len, block, &buf, &n, &ec);\n'
                    '  if (k == SK_FAILED) { stream_end(vm, ret, 8, k, ec); return 0; }\n  k = SK_OK;\n'),
 # nothing to move, and the source asked all the same: its end is the call's
 'splice_nothing': m('  if (len) k = stream_in(s, len, block, &buf, &n, &ec);',
                     '  k = stream_in(s, len ? len : 1, block, &buf, &n, &ec);'),
 # a splice whose write failed said to have moved its bytes
 'splice_put_err': m('  } else if (stream_put(d, buf, n, &ec) < 0) {\n    free(buf);\n'
                     '    stream_put_failed(vm, ret, 8, ec);\n    return 0;\n  }',
                     '  } else {\n    (void)stream_put(d, buf, n, &ec);\n  }'),
 # a splice whose read failed the source's end
 'splice_take_err': m('  if (len) k = stream_in(s, len, block, &buf, &n, &ec);\n'
                      '  if (k) { stream_end(vm, ret, 8, k, ec); return 0; }\n',
                      '  if (len) k = stream_in(s, len, block, &buf, &n, &ec);\n'
                      '  if (k) { stream_closed(vm, ret, 8); return 0; }\n'),
 'splice_at': m('  if (k) { stream_end(vm, ret, 8, k, ec); return 0; }\n  put8(vm, ret, 0);\n  put64(vm, ret + 8, n);',
                '  if (k) { stream_end(vm, ret, 8, k, ec); return 0; }\n  put8(vm, ret, 0);\n  put64(vm, ret + 4, n);'),
 # ---- the error resource
 'err_rep': m('warmc_res_lower_own(RT_ERROR, ec));', 'warmc_res_lower_own(RT_ERROR, ec + 1));'),
 'err_none': m('  put8(vm, ret, 1);\n  put8(vm, ret + 1, (u8)ec);', '  put8(vm, ret, 0);\n  put8(vm, ret + 1, (u8)ec);'),
 'err_name': m('NE_NAMES[ec & 0xff] : EC_NAMES[ec];', 'NE_NAMES[ec & 0xff] : EC_NAMES[0];'),
 # ---- what the guest's allocator is asked for, and held to
 # no room asked for where a list has nothing in it
 'alloc_nothing': m('static u64 guest_alloc(WarmInstance *vm, u32 align, u32 size) {\n',
                    'static u64 guest_alloc(WarmInstance *vm, u32 align, u32 size) {\n  if (!size) return align;\n'),
 'alloc_aligned': m('  if (p & (align - 1)) contract("an allocation that cabi_realloc did not align");\n', ''),
 'alloc_inside': m('  if (!ok(vm, p, size)) warmc_trap(TRAP_MEM_OOB);\n  return p;', '  return p;'),
 # ---- random numbers
 'random_max': m('  if (len > RANDOM_MAX) contract("more random bytes than 64 MiB in one call");\n', ''),
 'random_max_off': m('  if (len > RANDOM_MAX) contract(', '  if (len >= RANDOM_MAX) contract('),
 # a megabyte of what was asked for, and the list as long
 'random_short': m('  u64 p = guest_alloc(vm, 1, (u32)len);\n'
                   '  if (len) warmc_rt_random(vm->mem_base + p, (usz)len);',
                   '  if (len > (1u << 20)) len = 1u << 20;\n'
                   '  u64 p = guest_alloc(vm, 1, (u32)len);\n'
                   '  if (len) warmc_rt_random(vm->mem_base + p, (usz)len);'),
 # the list as long as was asked for, and a megabyte of it filled
 'random_unfilled': m('  if (len) warmc_rt_random(vm->mem_base + p, (usz)len);',
                      '  if (len) warmc_rt_random(vm->mem_base + p, (usz)(len > (1u << 20) ? 1u << 20 : len));'),
 # a seed anew each time it is asked for
 'seed_fresh': m('  if (!made) {\n    warmc_rt_random(seed, sizeof seed);',
                 '  {\n    warmc_rt_random(seed, sizeof seed);'),
 # ---- the clocks' resolution
 'res_none': m('  clock_getres(id, ts);\n', ''),
 # the wall clock's resolution the monotonic clock's
 'res_wall_clock': m('  u64 ns = clock_resolution(H_CLOCK_REALTIME);',
                     '  u64 ns = clock_resolution(H_CLOCK_MONOTONIC);'),
 # the monotonic clock's resolution that of a clock that is not read
 'res_mono_clock': m('  return clock_resolution(H_CLOCK_MONOTONIC);',
                     '  return clock_resolution(H_CLOCK_REALTIME);'),
 'res_wall_at': m('  put64(vm, ret, ns / 1000000000ull);\n  put32(vm, ret + 8, (u32)(ns % 1000000000ull));\n'
                  '  return 0;\n}\n\nstatic u64 p2_get_arguments',
                  '  put64(vm, ret, ns / 1000000000ull);\n  put32(vm, ret + 12, (u32)(ns % 1000000000ull));\n'
                  '  return 0;\n}\n\nstatic u64 p2_get_arguments'),
 # ---- a descriptor's type, advice
 'type_unknown': m('  put8(vm, ret + 1, p2_filetype(wasifs_filetype(st)));', '  put8(vm, ret + 1, 0);'),
 # a directory advised about
 'advise_dir': m('  if (wasifs_filetype(st) == FT_DIR) { res_err(vm, ret, 1, EC_BADF); return 0; }\n'
                 '  if (wasifs_advise', '  if (wasifs_advise'),
 'advise_enum': m('  if ((u32)advice > WASIFS_ADVICE_LAST) contract("an advice that is none");\n', ''),
 'advise_enum_off': m('  if ((u32)advice > WASIFS_ADVICE_LAST) contract(', '  if ((u32)advice >= WASIFS_ADVICE_LAST) contract('),
 # every kind of advice a read-ahead request (rt/wasifs.c, which preview 1's
 # advice goes through too)
 'advise_kind': ('rt/wasifs.c', [('  if (advice != WASIFS_ADVICE_WILL_NEED) return 0;\n', '')]),
 # a range past any offset, and one longer than an int, given to the host
 'advise_off': ('rt/wasifs.c', [('  if (off > 0x7fffffffffffffffull || len > 0x7fffffffull) return 0;',
                                 '  if (len > 0x7fffffffull) return 0;')]),
 'advise_len': ('rt/wasifs.c', [('  if (off > 0x7fffffffffffffffull || len > 0x7fffffffull) return 0;',
                                 '  if (off > 0x7fffffffffffffffull) return 0;')]),
 # advice the host refused said to be taken
 'advise_err': m('  if (wasifs_advise(d->fd, off, len, (u32)advice) < 0) {\n'
                 '    res_err(vm, ret, 1, ec_of_host(h_errno));\n    return 0;\n  }\n',
                 '  (void)wasifs_advise(d->fd, off, len, (u32)advice);\n'),
 # ---- times
 'ts_omit': m('  if (kind == 0) { ts[0] = 0; ts[1] = H_UTIME_OMIT; return 0; }',
              '  if (kind == 0) { ts[0] = 0; ts[1] = H_UTIME_NOW; return 0; }'),
 'ts_now': m('  if (kind == 1) { ts[0] = 0; ts[1] = H_UTIME_NOW; return 0; }',
             '  if (kind == 1) { ts[0] = 0; ts[1] = H_UTIME_OMIT; return 0; }'),
 'ts_kind': m('  if (kind > 2) contract("a new-timestamp that is none");\n', ''),
 'ts_kind_off': m('  if (kind > 2) contract("a new-timestamp that is none");',
                  '  if (kind > 3) contract("a new-timestamp that is none");'),
 # nanoseconds past a second dropped, and given to the host as they are
 'ts_carry': m('  ts[0] = (long long)(sec + carry);', '  ts[0] = (long long)sec;'),
 'ts_nsec': m('  ts[1] = (long long)(nsec % 1000000000ull);', '  ts[1] = (long long)nsec;'),
 # seconds no time holds
 'ts_overflow': m('  if (sec > 0x7fffffffffffffffull - carry) return EC_OVERFLOW;\n', ''),
 'ts_overflow_off': m('  if (sec > 0x7fffffffffffffffull - carry) return EC_OVERFLOW;',
                      '  if (sec >= 0x7fffffffffffffffull - carry) return EC_OVERFLOW;'),
 'ts_overflow_carry': m('  if (sec > 0x7fffffffffffffffull - carry) return EC_OVERFLOW;',
                        '  if (sec > 0x7fffffffffffffffull) return EC_OVERFLOW;'),
 # the modification time the access time's
 'times_m': m('  if (!ec) ec = new_timestamp(mk, ms, mn, ts + 2);\n'
              '  if (ec) { res_err(vm, ret, 1, ec); return 0; }\n  if (futimens',
              '  if (!ec) ec = new_timestamp(ak, as, an, ts + 2);\n'
              '  if (ec) { res_err(vm, ret, 1, ec); return 0; }\n  if (futimens'),
 # a name that is none said before a time that is none
 'times_at_order': m('  u32 ec = new_timestamp(ak, as, an, ts);\n'
                     '  if (!ec) ec = new_timestamp(mk, ms, mn, ts + 2);\n'
                     '  if (ec) { res_err(vm, ret, 1, ec); return 0; }\n'
                     '  int dir = -1;\n  char leaf[PATHMAX];\n'
                     '  ec = at_leaf(d, vm, p, n, (int)(flags & 1), &dir, leaf, 0);\n'
                     '  if (ec) { res_err(vm, ret, 1, ec); return 0; }\n',
                     '  int dir = -1;\n  char leaf[PATHMAX];\n'
                     '  u32 ec = at_leaf(d, vm, p, n, (int)(flags & 1), &dir, leaf, 0);\n'
                     '  if (ec) { res_err(vm, ret, 1, ec); return 0; }\n'
                     '  ec = new_timestamp(ak, as, an, ts);\n'
                     '  if (!ec) ec = new_timestamp(mk, ms, mn, ts + 2);\n'
                     '  if (ec) { wasifs_walk_done(d->fd, dir); res_err(vm, ret, 1, ec); return 0; }\n'),
 # a link never gone through, always gone through, and gone through by the
 # host after the walk did not
 'times_at_never': m('  ec = at_leaf(d, vm, p, n, (int)(flags & 1), &dir, leaf, 0);\n'
                     '  if (ec) { res_err(vm, ret, 1, ec); return 0; }\n  /* at_leaf followed what was to be followed: the times',
                     '  ec = at_leaf(d, vm, p, n, 0, &dir, leaf, 0);\n'
                     '  if (ec) { res_err(vm, ret, 1, ec); return 0; }\n  /* at_leaf followed what was to be followed: the times'),
 'times_at_always': m('  ec = at_leaf(d, vm, p, n, (int)(flags & 1), &dir, leaf, 0);\n'
                      '  if (ec) { res_err(vm, ret, 1, ec); return 0; }\n  /* at_leaf followed what was to be followed: the times',
                      '  ec = at_leaf(d, vm, p, n, 1, &dir, leaf, 0);\n'
                      '  if (ec) { res_err(vm, ret, 1, ec); return 0; }\n  /* at_leaf followed what was to be followed: the times'),
 'times_at_host_follows': m('  int r = utimensat(dir, leaf, ts, H_AT_NOFOLLOW);', '  int r = utimensat(dir, leaf, ts, 0);'),
 # times the host refused said to be set
 'times_at_err': m('  int r = utimensat(dir, leaf, ts, H_AT_NOFOLLOW);\n  int e = h_errno;\n'
                   '  wasifs_walk_done(d->fd, dir);\n'
                   '  if (r < 0) { res_err(vm, ret, 1, ec_of_host(e)); return 0; }\n',
                   '  int r = utimensat(dir, leaf, ts, H_AT_NOFOLLOW);\n  int e = h_errno;\n'
                   '  wasifs_walk_done(d->fd, dir);\n  (void)r; (void)e;\n'),
 # arguments past the eighth read from half of their slots
 'wide_args': m('wide_arg mk_w,\n                           wide_arg ms_w, wide_arg mn_w, wide_arg ret_w) {',
                'u64 mk_w,\n                           u64 ms_w, u64 mn_w, u64 ret_w) {'),
 # ---- one object
 # two file systems' inodes of one number one object
 'same_dev': m('  for (int i = 0; i < ST_DEV_SIZE; i++)\n    if (sa[i] != sb[i]) return 0;\n', ''),
 # everything on one device one object
 'same_ino': m('  return wasifs_st_u64(sa, ST_OFF_INO) == wasifs_st_u64(sb, ST_OFF_INO);', '  return 1;'),
 # ---- what the canonical ABI traps for
 # a result's pointer outside the memory, or not aligned as the result is
 'ret_oob': m('  if (!ok(vm, ret, size)) warmc_trap(TRAP_MEM_OOB);\n', ''),
 'ret_align': m("  if (ret & (align - 1)) contract(\"a result's pointer that is not aligned\");\n", ''),
 # a size or an alignment that is not the type's: the source's own check
 'ret_size': m('  ret = result_at(vm, ret, 104, 8);\n  lift_string', '  ret = result_at(vm, ret, 96, 8);\n  lift_string'),
 'ret_size_small': m('  ret = result_at(vm, ret, 16, 4);\n  Desc *d = desc_of(self);\n  if (len > IO_FILE_MAX)',
                     '  ret = result_at(vm, ret, 12, 4);\n  Desc *d = desc_of(self);\n  if (len > IO_FILE_MAX)'),
 'ret_align_less': m('  ret = result_at(vm, ret, 24, 8);\n  lift_string', '  ret = result_at(vm, ret, 24, 4);\n  lift_string'),
 # an i32 on the stack read with what an earlier call left above it
 'arg32': m('static u64 arg32(wide_arg a) { return (u64)a & 0xffffffffu; }',
            'static u64 arg32(wide_arg a) { return (u64)a; }'),
 # the host's kinds of resource numbered among a component's own, whose
 # handle the host would then take for one of its kinds (ownres.wat)
 'res_host': ('rt/warm_rt.h', [('#define WARMC_RES_HOST 0x80000000u', '#define WARMC_RES_HOST 0u')]),
 # a string outside the memory, or one that is not UTF-8
 'str_oob': m('  if (!ok(vm, p, n)) warmc_trap(TRAP_MEM_OOB);\n  if (!utf8_ok((const u8 *)vm->mem_base + p, n))\n',
              '  if (!ok(vm, p, n)) return;\n  if (!utf8_ok((const u8 *)vm->mem_base + p, n))\n'),
 'str_utf8': m('  if (!utf8_ok((const u8 *)vm->mem_base + p, n))\n    contract("a string that is not UTF-8");\n', ''),
 # ... lifted before the call answers of its descriptor: each call's
 'lift_stat_at': m('  ret = result_at(vm, ret, 104, 8);\n  lift_string(vm, p, n);\n', '  ret = result_at(vm, ret, 104, 8);\n'),
 'lift_open_at': m('  ret = result_at(vm, ret, 8, 4);\n  lift_string(vm, p, n);\n', '  ret = result_at(vm, ret, 8, 4);\n'),
 'lift_hash_at': m('  ret = result_at(vm, ret, 24, 8);\n  lift_string(vm, p, n);\n', '  ret = result_at(vm, ret, 24, 8);\n'),
 'lift_path_op': m('int op) {\n  lift_string(vm, p, n);\n', 'int op) {\n'),
 'lift_readlink_at': m('  ret = result_at(vm, ret, 12, 4);\n  lift_string(vm, p, n);\n', '  ret = result_at(vm, ret, 12, 4);\n'),
 'lift_symlink_text': m('  lift_string(vm, op, on);\n', ''),
 'lift_symlink_name': m('  lift_string(vm, np, nn);\n', ''),
 'lift_two_old': m('  lift_string(vm, p1, n1);\n', ''),
 'lift_two_new': m('  lift_string(vm, p2, n2);\n', ''),
 'lift_times_at': m('  lift_string(vm, p, n);\n  lift_new_timestamp(ak);', '  lift_new_timestamp(ak);'),
 # a variant's case that is none, lifted whatever else is wrong
 'lift_ts_a': m('  Desc *d = desc_of(self);\n  lift_new_timestamp(ak);\n', '  Desc *d = desc_of(self);\n'),
 'lift_ts_m': m('  lift_new_timestamp(ak);\n  lift_new_timestamp(mk);\n  long long ts[4];',
                '  lift_new_timestamp(ak);\n  long long ts[4];'),
 'lift_ts_at_a': m('  lift_string(vm, p, n);\n  lift_new_timestamp(ak);\n', '  lift_string(vm, p, n);\n'),
 'lift_ts_at_m': m('  lift_new_timestamp(mk);\n  Desc *d = dir_of(vm, self, ret, 1);', '  Desc *d = dir_of(vm, self, ret, 1);'),
 # an exit status that is neither of the two
 'exit_status': m('  if ((u32)status > 1) contract("an exit status that is neither ok nor error");\n', ''),
 # a list of handles that is not aligned
 'poll_align': m("  if (ptr & 3) contract(\"a list's pointer that is not aligned\");\n", ''),
 # ---- a name is looked up under a directory
 'dir_of': m('  if (d->dir) return d;\n  res_err(vm, ret, payload_off, EC_NOTDIR);\n  return 0;',
             '  return d;'),
 'dir_opened': m('  nd->dir = (u8)is_dir(fd);', '  nd->dir = 1;'),
 # ---- reading and writing at an offset
 # nothing read is the file's end, and of a directory no read
 'read_none_end': m('  put8(vm, ret + 12, (u8)(r == 0));', '  put8(vm, ret + 12, (u8)(r == 0 && len));'),
 'read_dir': m('    res_err(vm, ret, 4, ec == EC_ISDIR ? EC_BADF : ec);', '    res_err(vm, ret, 4, ec);'),
 # a write of nothing not made: nothing said of the descriptor or the offset
 'write_none_host': m('  long r = pwrite(d->fd, vm->mem_base + p, (usz)n, (long long)off);',
                      '  long r = n ? pwrite(d->fd, vm->mem_base + p, (usz)n, (long long)off) : 0;'),
 'write_list_oob': m('  /* a list that is not in the memory is no list: the canonical ABI traps */\n'
                     '  if (!ok(vm, p, n)) warmc_trap(TRAP_MEM_OOB);\n',
                     '  /* a list that is not in the memory is no list: the canonical ABI traps */\n'
                     '  if (!ok(vm, p, n)) { res_err(vm, ret, 8, EC_INVALID); return 0; }\n'),
 # ---- streams
 # a stream that appends writing where it stands
 'append_flag': m('  if (fcntl(fd, 4 /* F_SETFL */, fl | H_APPEND) < 0) return -(long)h_errno;',
                  '  if (fcntl(fd, 4 /* F_SETFL */, fl) < 0) return -(long)h_errno;'),
 'append_stream': m('  s->append = append;', '  s->append = 0;'),
 # a directory's stream: is-directory to read, bad-descriptor to write
 'stream_dir': m('      res_err(vm, ret, 4, input ? EC_ISDIR : EC_BADF);', '      res_err(vm, ret, 4, EC_ISDIR);'),
 # ---- times and names of the host's
 # a time before 1970 handed out as a datetime
 'stat_old': m('    if (sec < 0) { put8(vm, slot, 0); continue; }\n', ''),
 'stat_old_off': m('    if (sec < 0) { put8(vm, slot, 0); continue; }', '    if (sec <= 0) { put8(vm, slot, 0); continue; }'),
 # a link's text that is no string handed out
 'readlink_ilseq': m('  if (!utf8_ok((const u8 *)link, (u64)r)) { res_err(vm, ret, 4, EC_ILSEQ); return 0; }\n', ''),
 # what is made or cut short not opened to be written; what is opened for
 # nothing not opened to be read
 'open_made_writes': m('  if ((dflags & DF_WRITE) || (oflags & (OF_CREATE | OF_TRUNC))) df |= DF_WRITE;',
                       '  if ((dflags & DF_WRITE) || (oflags & OF_TRUNC)) df |= DF_WRITE;'),
 'open_cut_writes': m('  if ((dflags & DF_WRITE) || (oflags & (OF_CREATE | OF_TRUNC))) df |= DF_WRITE;',
                      '  if ((dflags & DF_WRITE) || (oflags & OF_CREATE)) df |= DF_WRITE;'),
 'open_reads': m('  if ((dflags & DF_READ) || !(dflags & DF_WRITE)) df |= DF_READ;',
                 '  if (dflags & DF_READ) df |= DF_READ;'),
 # the flags that synchronise not kept
 'open_syncs': m('  u8 df = (u8)(dflags & DF_SYNCS);', '  u8 df = 0;'),
 # ---- arguments and variables that are no strings
 'arg_utf8': m('    if (!utf8_ok((const u8 *)argv[i], cstrlen(argv[i]))) {\n'
               '      err("warmc-wasip2: an argument that is not UTF-8\\n");',
               '    if (0) {\n'
               '      err("warmc-wasip2: an argument that is not UTF-8\\n");'),
 'env_utf8': m('    if (!utf8_ok((const u8 *)g_env[i], cstrlen(g_env[i]))) {\n'
               '      err("warmc-wasip2: an --env that is not UTF-8\\n");',
               '    if (0) {\n'
               '      err("warmc-wasip2: an --env that is not UTF-8\\n");'),
 'env_inherit_utf8': m('    if (!utf8_ok((const u8 *)e, cstrlen(e))) continue;\n', ''),
}
EQUIVALENT = {
}
TARGETS = ['build/warmc', 'build/warmwasip2-macos.a']
SOURCES = ['src', 'rt']
OWN = ['rt', 'warmwasip2-macos.a', 'wasip2run']
SUITES = (
    ('wasip2', ['./test/run_wasip2.sh'], {}),
)
