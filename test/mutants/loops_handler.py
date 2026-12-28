"""Loops in functions that have a handler, none in the loop (opt.c
pass_bce_version, pass_unswitch, pass_unroll_nest): each of the three takes
them as it does any other.  Killed by test/cases_opt/loops_handler.wat's
counts and shape.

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
}
SUITES = (('optcases', ['python3', 'test/run_optcases.py', 'loops_handler'], {}),)
