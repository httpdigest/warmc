"""A tree of selects that is a saturating truncation of the float its
conditions compare (opt.c select_trunc_sat): the points the constants cut
the float's values at, the stretches between them, and what the tree and
the truncation are on each.  Killed by test/cases_opt/trunc_sat_select.wat's
answers and shapes."""
O = 'src/opt.c'
def m(old, new): return (O, [(old, new)])
NEXT = '  return f32 ? ts_stepf((float)p, up) : ts_step(p, up);'
FROM = '      x = c ? ts_next(T.f32, T.pts[c / 2 - 1], true) : -__builtin_inf();'
TO = '      x2 = c / 2 < T.npts ? ts_next(T.f32, T.pts[c / 2], false) : __builtin_inf();'
ATINF = ' || (__builtin_isinf(p) && (p > 0) == up)'
STEP = 'static float ts_stepf(float p, bool up) {\n  if (p != p' + ATINF + ') return p;'
STEPD = 'static double ts_step(double p, bool up) {\n  if (p != p' + ATINF + ') return p;'
M = {
 'off': m('  if (!ts_walk(f, v, &T, 0)) return REF_NONE;', '  return REF_NONE;'),
 # the next value
 'next_none': m(NEXT, '  return p;'),
 'next_up': m(NEXT, '  return f32 ? ts_stepf((float)p, true) : ts_step(p, true);'),
 'next_double': m(NEXT, '  return ts_step(p, up);'),
 'next_float': m(NEXT, '  return ts_stepf((float)p, up);'),
 'past_inf': m(STEP, STEP.replace(ATINF, '')),
 'past_inf_double': m(STEPD, STEPD.replace(ATINF, '')),
 'inf_stays': m(STEP, STEP.replace(ATINF, ' || __builtin_isinf(p)')),
 # the classes of x
 'from_point': m(FROM, '      x = c ? T.pts[c / 2 - 1] : -__builtin_inf();'),
 'to_point': m(TO, '      x2 = c / 2 < T.npts ? T.pts[c / 2] : __builtin_inf();'),
 'no_ends': m('  for (uint32_t c = 0; c <= 2 * T.npts + 1; c++) {', '  for (uint32_t c = 1; c < 2 * T.npts; c++) {'),
 'no_nan': m('  for (uint32_t c = 0; c <= 2 * T.npts + 1; c++) {', '  for (uint32_t c = 0; c <= 2 * T.npts; c++) {'),
 'no_points': m('      x = x2 = T.pts[c / 2];', '      continue;'),
 'empty': m('      if (x > x2) continue;', ''),
 'one_end': m('    if (ts_value(&T, rt, x) != ts_value(&T, rt, x2) ||\n        (got', '    if ((got'),
}
EQUIVALENT = {}
SUITES = (('optcases', ['python3', 'test/run_optcases.py', 'trunc_sat_select'], {}),)
