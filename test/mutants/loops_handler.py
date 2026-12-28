"""Loops in functions that have a handler, none in the loop (opt.c
pass_bce_version, pass_unswitch, pass_unroll_nest): each of the three takes
them as it does any other; what one turned round (rotate_one) leaves to the
handler; and a handler that reads what a loop's values have come to (v_past).
Killed by test/cases_opt/loops_handler.wat's counts, shape and answers, and by
its module not compiling.

Not mutated: that a loop with a handler's way in it stays as it is, which is
a choice."""
O = 'src/opt.c'
def m(old, new): return (O, [(old, new)])
M = {
 'bounds_not': m('  if (warmc_getenv("WARMC_NO_BCE_VERSION")) return false;\n',
                 '  if (f->npads) return false;\n'),
 'unswitch_not': m('  if (warmc_getenv("WARMC_NO_UNSWITCH")) return false;\n',
                   '  if (f->npads) return false;\n'),
 'nest_not': m('  if (warmc_getenv("WARMC_NO_UNROLL_NEST")) return false;\n',
               '  if (f->npads) return false;\n'),
 # (what a turned loop leaves reaches the handler by the way of a call that throws)
 'turned_unasked': m('    READS_EACH(b, ROT_ESCAPE);\n',
                      '    Block seen = *b;\n    while (seen.nsuccs && seen.succs[seen.nsuccs - 1].eh) seen.nsuccs--;\n    READS_EACH(&seen, ROT_ESCAPE);\n'),
 'turned_unread': m('          if (b->succs[s2].args[j] == esc[e]) b->succs[s2].args[j] = np;\n',
                    '          if (b->succs[s2].args[j] == esc[e] && !b->succs[s2].eh) b->succs[s2].args[j] = np;\n'),
 'past_eh': m('      if (inloop[t] || (past[t] & bit)) continue;\n', '      if (b->succs[s].eh || inloop[t] || (past[t] & bit)) continue;\n'),
}
SUITES = (('optcases', ['python3', 'test/run_optcases.py', 'loops_handler'], {}),)
