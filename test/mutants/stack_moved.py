"""What opt.c df_scan takes for granted of a function whose addresses do not
settle in its rounds: nothing.  Killed by test/cases_opt/stack_moved.wat."""
P = 'src/opt.c'
SPOIL = '  if (!settled) { d->esc = 0xff; d->uncertain = ~0ull; }\n'
BAL = '  for (uint64_t gm = settled ? d->setg : 0; gm; gm &= gm - 1) {\n'
M = {
 'params_unsettled': (P, [(SPOIL, SPOIL.replace('d->esc = 0xff; ', ''))]),
 'entry_unsettled': (P, [(SPOIL, SPOIL.replace(' d->uncertain = ~0ull;', ''))]),
 'balanced_unsettled': (P, [(BAL, BAL.replace('settled ? d->setg : 0', 'd->setg'))]),
 'balanced_never': (P, [(BAL, BAL.replace('settled ? d->setg : 0', '0'))]),
}
EQUIVALENT = {}
SUITES = (('optcases', ['python3', 'test/run_optcases.py', 'stack_moved'], {}),)
