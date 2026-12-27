"""What opt.c pass_memopt keeps of the globals when its sweeps run out before
they settle: nothing, and where they settle everything.  Killed by
test/cases_opt/global_nests.wat."""
P = 'src/opt.c'
GIVE_UP = '    if (apply && moved)\n      for (uint32_t i = 0; i < f->nblocks; i++) st[i].gok = 0;\n'
M = {
 'unsettled': (P, [(GIVE_UP, '')]),
 'settled': (P, [(GIVE_UP, GIVE_UP.replace('apply && moved', 'apply'))]),
}
EQUIVALENT = {}
SUITES = (('optcases', ['python3', 'test/run_optcases.py', 'global_nests'], {}),)
