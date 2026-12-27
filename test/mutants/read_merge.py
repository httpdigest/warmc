"""A field read at a merge, made on the slow ways in too: what may stand
ahead of it there (opt.c rle_pre).  Killed by test/cases_opt/read_merge.wat's
traps and its count of the reads made, and by the state its namesake in
test/cases_trapstate finds after a trap."""
O = 'src/opt.c'
def m(old, new): return (O, [(old, new)])
FIRST = '  for (uint32_t k = 0; k < i && first; k++) first = !stops_block(&f->insts[b->insts[k]]);\n'
KNOWN = '    if (!first && !gc_nonnull_at(f, obj, pb, P->ninsts)) return REF_NONE;\n'
M = {
 'always': m(KNOWN, ''),
 'traps_only': m(FIRST, FIRST.replace('stops_block(', 'gc_op_traps(')),
 'last_only': m(FIRST, FIRST.replace('uint32_t k = 0;', 'uint32_t k = i ? i - 1 : 0;')),
 'never_past': m(KNOWN, KNOWN.replace(' && !gc_nonnull_at(f, obj, pb, P->ninsts)', '')),
 'at_the_start': m(KNOWN, KNOWN.replace('P->ninsts', '0')),
 'at_the_merge': m(KNOWN, KNOWN.replace('pb, P->ninsts', 'bi, i')),
}
EQUIVALENT = {}
OWN = ['trapstate']
SUITES = (('optcases', ['python3', 'test/run_optcases.py', 'read_merge'], {}),
          ('trapstate', ['python3', 'test/run_trapstate.py'], {}))
