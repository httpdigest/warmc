"""An array through a block's parameter: which one it is, and how many ways
in the question may look at (opt.c gc_phi_root, gc_len_covers_param).  Killed
by test/cases_opt/prev_array.wat's traps and shapes, and by its compile, which
has to end."""
O = 'src/opt.c'
def m(old, new): return (O, [(old, new)])
ONE = '  return one == REF_NONE || dominates(f, oi->block, f->insts[one].block) ? obj : one;\n'
ROOT = ('  for (uint32_t p = 0; p < B->npreds; p++) {\n'
        '    if (p && B->preds[p] == B->preds[p - 1]) continue;\n')
LEN = ('  for (uint32_t p = 0; p < B->npreds && ok; p++) {\n'
       '    if (p && B->preds[p] == B->preds[p - 1]) continue;\n')
M = {
 'one_below': m(ONE, '  return one == REF_NONE ? obj : one;\n'),
 'one_above': m(ONE, '  return one == REF_NONE || !dominates(f, f->insts[one].block, oi->block) ? obj : one;\n'),
 'one_beside': m(ONE, ONE.replace('|| dominates(', '|| (oi->block != f->insts[one].block && dominates(').replace('block) ?', 'block)) ?')),
 'root_ways': m('(uint32_t)k >= e->nargs || --*ways < 0) return obj;', '(uint32_t)k >= e->nargs) return obj;'),
 'root_listed': m(ROOT, ROOT.replace('    if (p && B->preds[p] == B->preds[p - 1]) continue;\n', '')),
 'len_ways': m(' ||\n          --cv->ways < 0) { ok = false; break; }', ') { ok = false; break; }'),
 'len_listed': m(LEN, LEN.replace('    if (p && B->preds[p] == B->preds[p - 1]) continue;\n', '')),
}
EQUIVALENT = {}
SUITES = (('ends', ['perl', '-e', 'alarm 20; exec @ARGV', 'build/warmc', '-O2', '-c', '-o', '/dev/null',
                    'test/cases_opt/prev_array.wat'], {}),
          ('optcases', ['python3', 'test/run_optcases.py', 'prev_array'], {}))
