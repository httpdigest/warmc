"""When the original of a loop copied without bounds checks is a rare way
(opt.c bv_loop's rare, bv_some_rounds): not where the copy's tests ask for
what some rounds alone come to, or for what the loop leaves by.  Killed by
test/cases_opt/bv_rounds.wat's count of the loops copied."""
O = 'src/opt.c'
def m(old, new): return (O, [(old, new)])
OPS = 'op != I_AND && op != I_OR && op != I_ADD)) return false;\n'
BEHIND = '    if (b != tb && f->blocks[b].term == T_BRIF && bv_counted('
WIDER = '        if (cmin[j] < emin[j] || cmax[j] > emax[j]) traps = false;\n'
TEST = 'if (ntst > nt && (f->blocks[out].term != T_TRAP || bv_some_rounds(f, bi, hb, latch, tb, p)))'
M = {
 'always_rare': m('      if (rare) f->blocks[bi].cold = true;\n', '      f->blocks[bi].cold = true;\n'),
 'never_rare': m('      if (rare) f->blocks[bi].cold = true;\n', ''),
 'and_not': m(OPS, OPS.replace('op != I_AND && ', '')),
 'or_not': m(OPS, OPS.replace('op != I_OR && ', '')),
 'sum_not': m(OPS, OPS.replace(' && op != I_ADD', '')),
 'every_round': m('  if (dominates(f, b, latch)) return false;\n  while (b != hb) {', '  (void)latch;\n  while (b != hb) {'),
 'own_test': m(BEHIND, BEHIND.replace('b != tb && ', '')),
 'any_test': m(BEHIND + 'f, f->blocks[b].term_arg, p, 4))', '    if (b != tb && f->blocks[b].term == T_BRIF)'),
 'wider_up': m(WIDER, WIDER.replace('cmin[j] < emin[j] || ', '')),
 'wider_down': m(WIDER, WIDER.replace(' || cmax[j] > emax[j]', '')),
 'sum_wider': m('            if (bv_some_rounds(f, bi, hb, latch, tb, p)) traps = false;\n', ''),
 'leaves_not': m(TEST, TEST.replace('f->blocks[out].term != T_TRAP || ', '')),
 'trap_every_round': m(TEST, TEST.replace(' || bv_some_rounds(f, bi, hb, latch, tb, p)', '')),
 'no_index_test': m(TEST, TEST.replace('ntst > nt && ', '')),
}
SUITES = (('optcases', ['python3', 'test/run_optcases.py', 'bv_rounds'], {}),)
