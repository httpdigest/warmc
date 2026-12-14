"""What the two WASI hosts share of the file system (rt/wasifs.c): the walk
-- the empty name, a link the name ends in, how many links are followed and
how deep a tree goes -- the open's rules of what may be asked for together
and where a file is made, a rename or a hard link by two names, and what
UTF-8 is -- mutated.  Killed by test/run_wasi.sh and test/run_wasip2.sh:
the two sweeps (test/wasi/sweep.c, test/wasip2/sweep.c) against wasmtime,
with what the rest of the two rows hold.  Runs on macOS: the runtimes it
builds are macOS's.  Preview 1's own rules are test/mutants/wasip1.py's.

Not here, because macOS compiles or reaches none of it, and held by the
same two rows where they run on Linux: what Linux says of a name that ends
in a slash or in the directory itself (the #else of WARMC_DARWIN), and a
link that the host says is no directory when it is asked for as one (macOS
says it is a loop)."""
F = 'rt/wasifs.c'
H = 'rt/wasifs.h'
def m(path, old, new): return (path, [(old, new)])
M = {
 # ---- the walk
 # the empty name the directory's own
 'empty': m(F, '  if (!path[0]) return 44;\n', ''),
 # a link the name ends in: never followed, always followed
 'leaf_never': m(F, '      if (!follow || fstatat(cur, c, st, H_AT_NOFOLLOW) < 0 ||',
                    '      if (1 || fstatat(cur, c, st, H_AT_NOFOLLOW) < 0 ||'),
 'leaf_always': m(F, '      if (!follow || fstatat(cur, c, st, H_AT_NOFOLLOW) < 0 ||',
                     '      if (fstatat(cur, c, st, H_AT_NOFOLLOW) < 0 ||'),
 # forty links: thirty-nine, forty-one
 'links_less': m(F, '      if (++links > MAXLINKS) { rc = 32; goto done; }',
                    '      if (++links >= MAXLINKS) { rc = 32; goto done; }'),
 'links_more': m(H, '#define MAXLINKS 40', '#define MAXLINKS 41'),
 # a link's text from the root walked as if from the directory
 'link_root': m(F, "      if (link[0] == '/') { rc = 63; goto done; }\n", ''),
 # a tree no deeper than a thousand directories
 'depth': m(H, '#define MAXDEPTH PATHMAX', '#define MAXDEPTH 1024'),
 # ---- UTF-8
 # a byte that starts nothing taken for a character
 'utf8_lead': m(F, '    else return 0;\n    if (n - i <= more) return 0;',
                   '    else { i++; continue; }\n    if (n - i <= more) return 0;'),
 # a character cut short read on past the string's end
 'utf8_short': m(F, '    if (n - i <= more) return 0;\n', ''),
 'utf8_short_off': m(F, '    if (n - i <= more) return 0;', '    if (n - i < more) return 0;'),
 # a byte that does not continue its character
 'utf8_cont': m(F, '      if ((s[i + k] & 0xc0) != 0x80) return 0;\n', ''),
 # a form longer than the shortest, of each length
 'utf8_overlong': m(F, '    if (cp < min || cp > 0x10ffff ||', '    if (cp > 0x10ffff ||'),
 'utf8_min2': m(F, 'more = 1; min = 0x80; cp', 'more = 1; min = 0x7f; cp'),
 'utf8_min2_up': m(F, 'more = 1; min = 0x80; cp', 'more = 1; min = 0x81; cp'),
 'utf8_min3': m(F, 'more = 2; min = 0x800; cp', 'more = 2; min = 0x7ff; cp'),
 'utf8_min3_up': m(F, 'more = 2; min = 0x800; cp', 'more = 2; min = 0x801; cp'),
 'utf8_min4': m(F, 'more = 3; min = 0x10000; cp', 'more = 3; min = 0xffff; cp'),
 'utf8_min4_up': m(F, 'more = 3; min = 0x10000; cp', 'more = 3; min = 0x10001; cp'),
 # a code point past the last, and the last itself
 'utf8_last': m(F, '    if (cp < min || cp > 0x10ffff ||', '    if (cp < min ||'),
 'utf8_last_off': m(F, '    if (cp < min || cp > 0x10ffff ||', '    if (cp < min || cp >= 0x10ffff ||'),
 # the surrogates, and either side of them
 'utf8_surrogate': m(F, ' || (cp >= 0xd800 && cp < 0xe000)) return 0;', ') return 0;'),
 'utf8_surr_first': m(F, '(cp >= 0xd800 && cp < 0xe000)', '(cp > 0xd800 && cp < 0xe000)'),
 'utf8_surr_before': m(F, '(cp >= 0xd800 && cp < 0xe000)', '(cp >= 0xd7ff && cp < 0xe000)'),
 'utf8_surr_last': m(F, '(cp >= 0xd800 && cp < 0xe000)', '(cp >= 0xd800 && cp < 0xdfff)'),
 'utf8_surr_after': m(F, '(cp >= 0xd800 && cp < 0xe000)', '(cp >= 0xd800 && cp <= 0xe000)'),
 # ---- a rename or a hard link
 # a name that ends in a slash not taken for the entry itself
 'two_trim_old': m(F, '    trailed |= wasifs_trim_slash(sa);\n', ''),
 'two_trim_new': m(F, '    trailed |= wasifs_trim_slash(sb);\n', ''),
 # ... nor for one that must be a directory
 'two_dir': m(F, '    else if (wasifs_filetype(st) != FT_DIR) rc = 54;\n', ''),
 # ... and a hard link's taken so
 'two_link_trim': m(F, '  if (!link) {\n    trailed |= wasifs_trim_slash(sa);', '  if (1) {\n    trailed |= wasifs_trim_slash(sa);'),
 # a link linked to as what it leads to, unasked; and not, asked
 'two_follow_always': m(F, '  u32 rc = walk_path(ra, sa, &da, la, link && follow);', '  u32 rc = walk_path(ra, sa, &da, la, link);'),
 'two_follow_never': m(F, '  u32 rc = walk_path(ra, sa, &da, la, link && follow);', '  u32 rc = walk_path(ra, sa, &da, la, 0);'),
 # ... or gone through again by the host
 'two_host_follows': m(F, '  int r = link ? linkat(da, la, db, lb, 0) : renameat(da, la, db, lb);',
                          '  int r = link ? linkat(da, la, db, lb, H_AT_SYMLINK_FOLLOW) : renameat(da, la, db, lb);'),
 # the new name followed where it is a link
 'two_new_follows': m(F, '  rc = walk_path(rb, sb, &db, lb, 0);\n  if (rc) { wasifs_walk_done(ra, da); return rc; }',
                         '  rc = walk_path(rb, sb, &db, lb, 1);\n  if (rc) { wasifs_walk_done(ra, da); return rc; }'),
 # ---- the open
 # a directory asked for with what makes, makes anew or cuts short
 'open_dir_with': m(F, '  if ((oflags & WASIFS_O_DIRECTORY) &&\n'
                       '      (oflags & (WASIFS_O_CREAT | WASIFS_O_EXCL | WASIFS_O_TRUNC)))\n    return 28;\n', ''),
 'open_dir_creat': m(F, '      (oflags & (WASIFS_O_CREAT | WASIFS_O_EXCL | WASIFS_O_TRUNC)))\n    return 28;',
                        '      (oflags & (WASIFS_O_EXCL | WASIFS_O_TRUNC)))\n    return 28;'),
 'open_dir_excl': m(F, '      (oflags & (WASIFS_O_CREAT | WASIFS_O_EXCL | WASIFS_O_TRUNC)))\n    return 28;',
                       '      (oflags & (WASIFS_O_CREAT | WASIFS_O_TRUNC)))\n    return 28;'),
 'open_dir_trunc': m(F, '      (oflags & (WASIFS_O_CREAT | WASIFS_O_EXCL | WASIFS_O_TRUNC)))\n    return 28;',
                        '      (oflags & (WASIFS_O_CREAT | WASIFS_O_EXCL)))\n    return 28;'),
 # a file made by a name that ends in a slash: the rule gone, its errno
 # another, and the way to the name not looked at first
 'open_slash': m(F, '    if (trimmed[0] && wasifs_trim_slash(trimmed)) {', '    if (0 && wasifs_trim_slash(trimmed)) {'),
 'open_slash_errno': m(F, '#if defined(WARMC_DARWIN)\n      return 28;\n#else\n      return 31;\n#endif',
                          '#if defined(WARMC_DARWIN)\n      return 31;\n#else\n      return 31;\n#endif'),
 'open_slash_way': m(F, '      u32 rc = walk_path(root, trimmed, &dir, leaf, 0);\n      if (rc) return rc;\n'
                        '      wasifs_walk_done(root, dir);\n', ''),
 # a file made anew where a link of the name leads
 'open_anew': m(F, '  u32 rc = walk_path(root, path, &dir, leaf, follow && !anew);',
                   '  u32 rc = walk_path(root, path, &dir, leaf, follow);'),
 'open_anew_excl': m(F, '  int anew = (oflags & (WASIFS_O_CREAT | WASIFS_O_EXCL)) ==\n'
                        '             (WASIFS_O_CREAT | WASIFS_O_EXCL);',
                        '  int anew = (oflags & WASIFS_O_EXCL) == WASIFS_O_EXCL;'),
 # the directory itself made anew: left to the host, which says it exists
 'open_dot': m(F, "  if (anew && leaf[0] == '.' && !leaf[1]) {\n    wasifs_walk_done(root, dir);\n    return 31;\n  }\n", ''),
 # a link opened through by the host
 'open_nofollow': m(F, '  int fd = openat(dir, leaf, hf | H_NOFOLLOW, 0666);', '  int fd = openat(dir, leaf, hf, 0666);'),
 # each of the four flags not passed on
 'open_creat': m(F, '  if (oflags & WASIFS_O_CREAT) hf |= H_CREAT;\n', ''),
 'open_directory': m(F, '  if (oflags & WASIFS_O_DIRECTORY) hf |= H_DIRECTORY;\n', ''),
 'open_excl': m(F, '  if (oflags & WASIFS_O_EXCL) hf |= H_EXCL;\n', ''),
 'open_trunc': m(F, '  if (oflags & WASIFS_O_TRUNC) hf |= H_TRUNC;\n', ''),
 # a directory that is there handed out by an open that makes
 'open_made_dir': m(F, '    if (fstat(fd, st) == 0 && wasifs_filetype(st) == FT_DIR) {\n      close(fd);\n      return 31;\n    }\n', ''),
}
EQUIVALENT = {
}
TARGETS = ['build/warmc', 'build/warmwasi-macos.a', 'build/warmwasip2-macos.a']
SOURCES = ['src', 'rt']
OWN = ['rt', 'warmwasi-macos.a', 'warmwasip2-macos.a', 'wasirun-default', 'wasip2run']
SUITES = (
    ('wasi', ['./test/run_wasi.sh'], {}),
    ('wasip2', ['./test/run_wasip2.sh'], {}),
)
