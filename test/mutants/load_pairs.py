"""isel_ops.inc pair_reads, what keeps two loads of neighbouring places
apart: an instruction between them that reads the second one's register.
Killed by test/cases_opt/load_pairs.wat's answers, and by its count of the
pairs that are still made where a mutant keeps more loads apart."""
S = 'src/isel_ops.inc'
def m(old, new): return (S, [(old, new)])

DIRECT = '    if (s->loc[x] == reg && pair_is_fpr(f, x) == fp) return true;\n'
THROUGH = ('    if (((s->folded && s->folded[x]) || (s->walias && s->walias[x]) ||\n'
           '         (s->recomp && s->recomp[x])) && depth < 8 &&\n'
           '        pair_reads(s, x, reg, fp, depth + 1))')

M = {
 'no_direct': m(DIRECT, ''),
 'any_read': m(DIRECT, '    if (s->loc[x] != LOC_NONE) return true;\n'),
 'no_folded': m(THROUGH, THROUGH.replace('(s->folded && s->folded[x]) || ', '')),
 'no_recomp': m(THROUGH, THROUGH.replace(' ||\n         (s->recomp && s->recomp[x])', '')),
 'any_recomp': m(THROUGH, '    if (s->recomp && s->recomp[x]) return true;\n' + THROUGH),
 # a recomputed value under a folded one
 'one_deep': m(THROUGH, THROUGH.replace('depth < 8', 'depth < 1')),
}

SUITES = (('optcases', ['python3', 'test/run_optcases.py', 'load_pairs'], {}),)
