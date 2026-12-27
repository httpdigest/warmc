"""A loop's guard moved before the loop where the function catches (opt.c
pass_loop_hoist): the way out a throw that a handler here catches takes
(lh_trap_reads_ok).  Killed by test/cases_opt/lh_handlers.wat's answers and
shapes."""
O = 'src/opt.c'
def m(old, new, path=O): return (path, [(old, new)])
ONLY = '  if (t->npreds != 1 || t->preds[0] != hb || t->nsuccs) return false;'
M = {
 # a throw caught here is no way out
 'caught_is_out': m(ONLY, '  if (t->npreds != 1 || t->preds[0] != hb) return false;'),
 # one caught elsewhere is, with the header's parameters as the loop starts
 'no_way_out': m(ONLY, '  return false;'),
 'param_stays': m('      if (f->insts[a[j]].op == I_PARAM && db == hb) continue;\n      return false;',
                  '      return false;'),
 'param_as_is': m('              if (a[j] == h->params[q]) { a[j] = pe->args[q]; break; }', '              ;'),
}
EQUIVALENT = {}
SUITES = (('optcases', ['python3', 'test/run_optcases.py'], {}),)
