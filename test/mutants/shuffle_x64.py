"""isel_x64.c xs_plan: an i8x16.shuffle as one x86-64 instruction, or two, or
else pshufb -- what xs_one looks at before it makes a step's result, and which
first steps xs_plan leaves out.  Each of these mutants misses a plan and takes
pshufb or a longer one.  Killed by the x64 lines of test/cases_opt/shuffle.wat
(made by test/gen_shuffle.py)."""
X = 'src/isel_x64.c'
def m(old, new): return (X, [(old, new)])
M = {
 # the byte a step's result starts with
 'first_bcast': m('e < 4 && T[0] == P[0]; e++', 'e < 4 && T[0] == P[1]; e++'),
 'first_unpck': m('if (T[0] != P[op == XS_UNPCKH ? 8 : 0]) continue;', 'if (T[0] != P[0]) continue;'),
 'first_palignr': m('if (T[0] != Q[k]) continue;', 'if (T[0] != P[k]) continue;'),
 'first_blend': m('W >= 2 && (T[0] == P[0] || T[0] == Q[0]); W -= 2', 'W >= 2 && T[1] == P[0]; W -= 2'),
 # which first steps may do, and what the second reads beside their result
 'other_one': m('    if (other & 0xffff && other >> 16) continue;\n', '    if (other) continue;\n'),
 'other_x': m('uint8_t ids[3] = { 2, other >> 16 ? 1 : 0, 1 };', 'uint8_t ids[3] = { 2, 0, 1 };'),
 'other_y': m('uint8_t ids[3] = { 2, other >> 16 ? 1 : 0, 1 };', 'uint8_t ids[3] = { 2, 1, 0 };'),
 'places': m('  for (uint32_t i = 0; i < 16; i++) set |= 1u << m[i];\n', '  for (uint32_t i = 0; i < 8; i++) set |= 1u << m[i];\n'),
 'firsts_y': m('i < (one ? XS_FIRSTS_X : XS_FIRSTS); i++', 'i < XS_FIRSTS_X; i++'),
}
SUITES = (('optcases', ['python3', 'test/run_optcases.py', 'shuffle'], {}),)
