"""A lane's shifts and rotates by one number (opt.c v_build): the amount
taken mod the word's width, a shift or a rotate by nothing the word itself,
and a rotate the two shifts that make up the width.  Killed by
test/cases_opt/vec_shifts.wat's answers and count."""
O = 'src/opt.c'
def m(old, new): return (O, [(old, new)])
MASK = '    sh &= (uint64_t)(vt_is_64(t) ? 63u : 31u);'
SHIFT0 = '    if (sh == 0) { out = x; goto done; }\n    IrOp o ='
MOD = '    sh %= (uint64_t)bits;'
ROT0 = '    if (sh == 0) { out = x; goto done; }\n\n'
L = '    uint64_t l = (op0 == I_ROTL) ? sh : (uint64_t)bits - sh;'
M = {
 'shift_whole': m(MASK, ''),
 'shift_31': m(MASK, '    sh &= 31u;'),
 'shift_0': m(SHIFT0, '    IrOp o ='),
 'rot_whole': m(MOD, ''),
 'rot_0': m(ROT0, ''),
 'rot_all_left': m(L, '    uint64_t l = sh;'),
 'rot_all_right': m(L, '    uint64_t l = (uint64_t)bits - sh;'),
}
EQUIVALENT = {}
SUITES = (('optcases', ['python3', 'test/run_optcases.py', 'vec_shifts'], {}),)
