"""A rename by a name that ends in a slash, on Linux (rt/wasifs.c,
wasifs_two): the slash goes to the kernel with the name, and what such a
rename answers, and which of its checks comes first, is then the kernel's
to say -- mutated.  Killed by the renames case of test/run_wasi_linux.sh
(test/wasi-driven/renames.py) in a Linux container: every pair of its names
renamed by the host and by the container's kernel itself, and held to be
the same pair by pair.

Runs on macOS, with podman or docker: the runtime it builds is Linux's.
The other rules of the two names are test/mutants/wasifs.py's."""
F = 'rt/wasifs.c'
def m(old, new): return (F, [(old, new)])
M = {
 # the slash of the old name not handed on; of the new
 'slash_old': m('  if (ta) leaf_slash(la);\n', ''),
 'slash_new': m('  if (tb) leaf_slash(lb);\n', ''),
 # each handed on with the other's name
 'slash_swapped': m('  if (ta) leaf_slash(la);\n  if (tb) leaf_slash(lb);\n',
                    '  if (tb) leaf_slash(la);\n  if (ta) leaf_slash(lb);\n'),
 # a slash handed on with a name that had none
 'slash_old_always': m('  if (ta) leaf_slash(la);\n', '  leaf_slash(la);\n'),
 'slash_new_always': m('  if (tb) leaf_slash(lb);\n', '  leaf_slash(lb);\n'),
 # the slash put where it ends nothing
 'slash_cut': m("  leaf[n] = '/';\n  leaf[n + 1] = 0;", "  leaf[n] = '/';\n  leaf[n] = 0;"),
 # the host looks at what is renamed as well, before the kernel does: a
 # name that ends in the directory itself is then no longer refused first
 'host_looks': m('  if (tb) leaf_slash(lb);\n  trailed = 0;\n', '  if (tb) leaf_slash(lb);\n'),
}
EQUIVALENT = {
 'slash_swapped': 'the kernel asks whether either name ends in a slash where what is renamed is no '
                  'directory, and does not tell the two apart: each slash stays with its own name '
                  'here because that is what the program wrote',
}
TARGETS = ['build/warmc', 'build/warmwasi.a']
SOURCES = ['src', 'rt']
OWN = ['rt', 'warmwasi.a', 'wasilinux']
SUITES = (
    ('renames', ['./test/run_wasi_linux.sh'], {'WASI_LINUX_ONLY': 'renames'}),
)
