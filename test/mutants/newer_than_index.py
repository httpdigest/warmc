"""An index a pass makes of the function when it starts -- the uses of each
value, which blocks are in a loop -- asked about what the pass itself has
made since, which is past its end: a link of a carried chain made again
(opt.c rc_path), a block given to a way out of a loop (pass_iv_lockstep).
What is read there is whatever lies behind the index, which hardly ever
changes the code; killed by the sanitizers' build over the two passes'
cases, each of whose blocks ends where it was asked to (EXACT_BLOCKS)."""
from mutate import CFLAGS

O = 'src/opt.c'
def m(old, new): return (O, [(old, new)])
M = {
 'chain_link': m('        a[k] >= nuses || uses[a[k]] != 1 ||', '        uses[a[k]] != 1 ||'),
 'loop_block': m('        if (q >= nb0 || inloop[q]) continue;', '        if (inloop[q]) continue;'),
}
TARGETS = ['build/warmc', 'build/warmc-asan']
OWN = ['warmc-asan', '.toolchain']
SUITES = (('asan', ['./test/run_asan.sh'], {'ASAN_ONLY': 'carried_dep lockstep', 'CFLAGS': CFLAGS}),)
