"""WASI preview 1's own rules (rt/wasi.c): a pointer that is outside the
memory or not aligned traps where the call dereferences it, and is not
looked at where the call fails first or there are no bytes; a name is
UTF-8, and so is what is handed out of the host's; a time before 1970 is
0; a listing from the start is of the directory as it is now; a write at
an offset through a descriptor that appends is at the end; the standard
streams have no offset, and their filestat is their type alone; a flag
that is none is EINVAL; advice goes to the host, a directory's to no one;
a wait for a clock alone lasts as long as it asked for (nap.wat) --
mutated.

Killed by test/run_wasi.sh: the tables (test/wasi/sweep.c, fds.c) and the
pointer cases (ptrs.c) against wasmtime, with rereaddir.wat, appendat.wat
and stdioseek.wat, and the cases whose answers are this host's own
(test/wasi-driven/flagbits.wat, fdextra.wat, echoserver.wat).  And by the
C API's row (test/capi/api.c, test_wasi_unguarded), which runs first, being
the shorter: a program's one memory has a guard region behind it, where a
read or write past the end faults and traps as the host's own check would
have, so a check of bytes taken away shows only where a memory has none --
a second memory of a module compiled below -O2, which an embedder of the
library can have.  Runs on macOS: the runtime it builds is macOS's.

Not here, because macOS reaches none of it, and held by the row where it
runs on Linux: a directory's entry that is not UTF-8 and a time past the
year 2554, of which macOS's file system keeps neither.  Nor a socket's
pointers and offset, which take a peer the row's driven cases have and
these do not, nor the checks before a whole record is written field by
field (a filestat, an fdstat, a prestat), whose fields are checked again
as they are put: without the first the call traps all the same.  Nor
the type of a standard stream that is a terminal: the row's streams are
files."""
W = 'rt/wasi.c'
def m(path, old, new): return (path, [(old, new)])
M = {
 # ---- a pointer
 # outside the memory, and read or written all the same
 'ptr_oob': m(W, '  if (!ok(vm, addr, len)) warmc_trap(TRAP_MEM_OOB);\n  if (addr & (align - 1)) contract',
                 '  if (addr & (align - 1)) contract'),
 # the memory's last byte outside it
 'ptr_last': m(W, '  return off + len <= vm->mem_size;', '  return off + len < vm->mem_size;'),
 # not aligned
 'ptr_align': m(W, '  if (addr & (align - 1)) contract("a pointer that is not aligned");\n', ''),
 # ... a result of four bytes, of eight, and a word read
 'ptr_align_put32': m(W, '  need(vm, addr, 4, 4);\n  __builtin_memcpy(vm->mem_base + addr, &v, 4);',
                         '  need(vm, addr, 4, 2);\n  __builtin_memcpy(vm->mem_base + addr, &v, 4);'),
 'ptr_align_put64': m(W, '  need(vm, addr, 8, 8);', '  need(vm, addr, 8, 4);'),
 'ptr_align_get32': m(W, '  need(vm, addr, 4, 4);\n  __builtin_memcpy(&v, vm->mem_base + addr, 4);',
                         '  need(vm, addr, 4, 2);\n  __builtin_memcpy(&v, vm->mem_base + addr, 4);'),
 # bytes are aligned as they come
 'ptr_align_bytes': m(W, '  if (len) need(vm, addr, len, 1);', '  if (len) need(vm, addr, len, 2);'),
 # no bytes dereferenced
 'ptr_none': m(W, '  if (len) need(vm, addr, len, 1);', '  need(vm, addr, len, 1);'),
 # the subscriptions and the events: outside, and not aligned
 'ptr_poll_in': m(W, '  need(vm, in, (u64)n * SUB_SIZE, 8);\n', ''),
 'ptr_poll_in_align': m(W, '  need(vm, in, (u64)n * SUB_SIZE, 8);', '  need(vm, in, (u64)n * SUB_SIZE, 4);'),
 'ptr_poll_out': m(W, '  need(vm, out, (u64)n * EV_SIZE, 8);\n', ''),
 'ptr_poll_out_align': m(W, '  need(vm, out, (u64)n * EV_SIZE, 8);', '  need(vm, out, (u64)n * EV_SIZE, 4);'),
 # a poll that failed writing its count
 'ptr_poll_count': m(W, '  if (counted) put32(vm, (u32)pn_, nout);', '  put32(vm, (u32)pn_, nout);'),
 # a listing's buffer looked at whole, before anything is written to it
 'ptr_readdir_whole': m(W, '    need_bytes(vm, (u64)buf + written,\n'
                           '               cut ? (u64)buflen - written : (u64)namlen + 24);',
                           '    need_bytes(vm, buf, buflen);'),
 # ... or not at all
 'ptr_readdir': m(W, '    need_bytes(vm, (u64)buf + written,\n'
                     '               cut ? (u64)buflen - written : (u64)namlen + 24);\n', ''),
 # a standard stream's filestat written where there is no memory
 'ptr_filestat_stream': m(W, '    u32 buf = (u32)buf_;\n    need(vm, buf, 64, 8);\n', '    u32 buf = (u32)buf_;\n'),
 'ptr_filestat_stream_align': m(W, '    u32 buf = (u32)buf_;\n    need(vm, buf, 64, 8);', '    u32 buf = (u32)buf_;\n    need(vm, buf, 64, 4);'),
 # each kind of buffer of bytes not looked at
 'ptr_vector_piece': m(W, '    u32 buf = get32(vm, rec), len = get32(vm, rec + 4);\n    need_bytes(vm, buf, len);\n    if (!len) continue;\n'
                          '    /* the count comes back in 32 bits: no more than they can say moves */\n'
                          '    if (len > IOV_MAX_TOTAL - total) len = (u32)(IOV_MAX_TOTAL - total);\n    if (!len) break;\n'
                          '    long r = writing ? host_write',
                          '    u32 buf = get32(vm, rec), len = get32(vm, rec + 4);\n    if (!len) continue;\n'
                          '    /* the count comes back in 32 bits: no more than they can say moves */\n'
                          '    if (len > IOV_MAX_TOTAL - total) len = (u32)(IOV_MAX_TOTAL - total);\n    if (!len) break;\n'
                          '    long r = writing ? host_write'),
 'ptr_vector_piece_at': m(W, '    u32 buf = get32(vm, rec), len = get32(vm, rec + 4);\n    need_bytes(vm, buf, len);\n    if (!len) continue;\n'
                             '    /* the count comes back in 32 bits: no more than they can say moves */\n'
                             '    if (len > IOV_MAX_TOTAL - total) len = (u32)(IOV_MAX_TOTAL - total);\n    if (!len) break;\n'
                             '    long r = writing ? pwrite',
                             '    u32 buf = get32(vm, rec), len = get32(vm, rec + 4);\n    if (!len) continue;\n'
                             '    /* the count comes back in 32 bits: no more than they can say moves */\n'
                             '    if (len > IOV_MAX_TOTAL - total) len = (u32)(IOV_MAX_TOTAL - total);\n    if (!len) break;\n'
                             '    long r = writing ? pwrite'),
 'ptr_random': m(W, '  need_bytes(vm, buf, len);\n  if (WS->g_seed_fixed) {', '  if (WS->g_seed_fixed) {'),
 'ptr_args': m(W, '    need_bytes(vm, at, len);\n', ''),
 'ptr_name': m(W, '  need_bytes(vm, p, len);\n  /* a string is UTF-8', '  /* a string is UTF-8'),
 'ptr_prestat_name': m(W, '  if (n < len) return 37 /* ENAMETOOLONG */;\n  need_bytes(vm, p, len);\n',
                          '  if (n < len) return 37 /* ENAMETOOLONG */;\n'),
 'ptr_readlink': m(W, '  need_bytes(vm, buf, take);\n', ''),
 # ---- a wait for a clock alone (test/wasi/nap.wat)
 # rounded up to the millisecond a poll(2) would take; not waited for at all
 'nap_ms': m(W, '    ts.tv_nsec = (long)(min_rel % 1000000000ull);',
                '    ts.tv_nsec = (long)((min_rel % 1000000000ull + 999999) / 1000000 * 1000000);'),
 'nap_none': m(W, '  } else if (have_rel && min_rel) {', '  } else if (0) {'),
 # ---- a listing from the start: the stream's old one
 'readdir_restart': m(W, '  } else if (!cookie_ || cookie_ < f->dir_cookie) {', '  } else if (cookie_ < f->dir_cookie) {'),
 # ---- at an offset, through a descriptor that appends
 # the write where the offset says
 'pwrite_append': m(W, '  if (writing && (f->fdflags & FDFLAG_APPEND)) {\n    long long keep',
                       '  if (0 && (f->fdflags & FDFLAG_APPEND)) {\n    long long keep'),
 # a read at the end too
 'pread_append': m(W, '  if (writing && (f->fdflags & FDFLAG_APPEND)) {\n    long long keep',
                      '  if (f->fdflags & FDFLAG_APPEND) {\n    long long keep'),
 # the descriptor left at the end
 'pwrite_append_keep': m(W, '    if (keep >= 0) lseek(f->host, keep, 0);\n', ''),
 # ---- the standard streams
 # an offset asked after, moved, read at and written at: a right that is lacking
 'stream_tell': m(W, '  if (unseekable(f)) return WASI_ESPIPE;\n  if (!(f->rights & R_FD_TELL))', '  if (!(f->rights & R_FD_TELL))'),
 'stream_seek': m(W, '  if (w > 2) return 28 ;\n  if (unseekable(f)) return WASI_ESPIPE;\n', '  if (w > 2) return 28 ;\n'),
 'stream_at': m(W, '  if (unseekable(f)) return WASI_ESPIPE;\n  if (!(f->rights & R_FD_SEEK)) return WASI_ENOTCAPABLE;\n  if (f->type == FT_DIR)',
                   '  if (!(f->rights & R_FD_SEEK)) return WASI_ENOTCAPABLE;\n  if (f->type == FT_DIR)'),
 'stream_unseekable': m(W, '  return f->keep_host || f->type == FT_SOCK_STREAM', '  return f->type == FT_SOCK_STREAM'),
 # the parent's file's stat handed out
 'stream_filestat': m(W, '  if (f->keep_host) {\n    u32 buf = (u32)buf_;', '  if (0) {\n    u32 buf = (u32)buf_;'),
 # ---- names and times
 # a name that is no string looked up
 'name_utf8': m(W, '  if (!wasifs_utf8_ok(vm->mem_base + p, len)) return WASI_EILSEQ;\n', ''),
 # a link's text that is no string handed out
 'readlink_utf8': m(W, '  if (!wasifs_utf8_ok((const u8 *)link, (usz)r)) return WASI_EILSEQ;\n', ''),
 # a time before 1970 as the bits it wraps to
 'time_old': m(W, '  if (sec < 0) return 1;\n', ''),
 'time_old_off': m(W, '  if (sec < 0) return 1;', '  if (sec <= 0) return 1;'),
 # the three times: each from another's place
 'time_a': m(W, '  put64(vm, buf + 40, atime);', '  put64(vm, buf + 40, mtime);'),
 'time_m': m(W, '  put64(vm, buf + 48, mtime);', '  put64(vm, buf + 48, atime);'),
 # the open's follow flag dropped, and its flags cut to none
 'open_follow': m(W, '  rc = wasifs_open(d->host, path, ((u32)dirflags_ & 1) != 0, oflags, hf, &hostfd);',
                        '  rc = wasifs_open(d->host, path, 0, oflags, hf, &hostfd);'),
 # a hard link asked to follow, followed: preview 1's is refused
 'link_follow': m(W, '  if ((u32)flags) return WASI_EINVAL;', '  if ((u32)flags & ~1u) return WASI_EINVAL;'),
 # ---- a flag that is none
 'flag_open': m(W, '  if (((u32)dirflags_ & ~LOOKUP_ALL) || ((u32)oflags_ & ~OFLAG_ALL) ||\n'
                   '      ((u32)fdflags_ & ~FDFLAG_ALL))\n    return WASI_EINVAL;\n', ''),
 'flag_open_lookup': m(W, '  if (((u32)dirflags_ & ~LOOKUP_ALL) || ((u32)oflags_ & ~OFLAG_ALL) ||',
                          '  if (((u32)oflags_ & ~OFLAG_ALL) ||'),
 'flag_open_oflags': m(W, '  if (((u32)dirflags_ & ~LOOKUP_ALL) || ((u32)oflags_ & ~OFLAG_ALL) ||',
                          '  if (((u32)dirflags_ & ~LOOKUP_ALL) ||'),
 'flag_open_fdflags': m(W, ' ||\n      ((u32)fdflags_ & ~FDFLAG_ALL))\n    return WASI_EINVAL;', ')\n    return WASI_EINVAL;'),
 # ... of the sixteen bits a kind's type has, and not of the i32 it comes in
 'flag_open_fdflags_wide': m(W, ' ||\n      ((u32)fdflags_ & ~FDFLAG_ALL))\n    return WASI_EINVAL;',
                                ' ||\n      ((u16)fdflags_ & ~FDFLAG_ALL))\n    return WASI_EINVAL;'),
 'flag_lookup_all': m(W, '#define LOOKUP_ALL      1u', '#define LOOKUP_ALL      3u'),
 'flag_oflag_all': m(W, '#define OFLAG_ALL       15u', '#define OFLAG_ALL       31u'),
 'flag_fst_all': m(W, '#define FSTFLAG_ALL     15u', '#define FSTFLAG_ALL     31u'),
 'flag_fdflag_all': m(W, '#define FDFLAG_ALL      0x1fu', '#define FDFLAG_ALL      0x3fu'),
 'flag_set': m(W, '  if ((u32)flags_ & ~FDFLAG_ALL) return WASI_EINVAL;\n  u16 want', '  u16 want'),
 'flag_stat': m(W, '  if ((u32)flags_ & ~LOOKUP_ALL) return WASI_EINVAL;\n', ''),
 'flag_times': m(W, '  if ((u32)flags_ & ~FSTFLAG_ALL) return WASI_EINVAL;\n', ''),
 'flag_times_at': m(W, '  if (((u32)lf_ & ~LOOKUP_ALL) || ((u32)flags_ & ~FSTFLAG_ALL)) return WASI_EINVAL;\n', ''),
 'flag_times_at_lookup': m(W, '  if (((u32)lf_ & ~LOOKUP_ALL) || ((u32)flags_ & ~FSTFLAG_ALL)) return WASI_EINVAL;',
                              '  if ((u32)flags_ & ~FSTFLAG_ALL) return WASI_EINVAL;'),
 'flag_times_at_fst': m(W, '  if (((u32)lf_ & ~LOOKUP_ALL) || ((u32)flags_ & ~FSTFLAG_ALL)) return WASI_EINVAL;',
                           '  if ((u32)lf_ & ~LOOKUP_ALL) return WASI_EINVAL;'),
 # a link asked to follow alone refused
 'flag_link': m(W, '  if ((u32)flags) return WASI_EINVAL;', '  if ((u32)flags & 1) return WASI_EINVAL;'),
 # a connection taken by an accept whose flags are none
 'flag_accept': m(W, '  if (!f) return err;\n  if ((u32)flags_ & ~FDFLAG_ALL) return WASI_EINVAL;\n', '  if (!f) return err;\n'),
 # ---- advice: not passed on to the host
 'advise_host': m(W, '  if (wasifs_advise(f->host, off, len, (u32)adv) < 0) return to_wasi_errno(h_errno);\n', ''),
 # a directory's descriptor handed to the host's call
 'advise_dir': m(W, '  if (f->type == FT_DIR) return WASI_ESUCCESS;\n  if (wasifs_advise', '  if (wasifs_advise'),
}
EQUIVALENT = {
}
TARGETS = ['build/warmc', 'build/warmwasi-macos.a', 'jit']
SOURCES = ['src', 'rt']
OWN = ['rt', 'warmwasi-macos.a', 'wasirun-default']
SUITES = (
    ('capi', ['python3', 'test/capi/run.py'], {}),
    ('wasi', ['./test/run_wasi.sh'], {}),
)
