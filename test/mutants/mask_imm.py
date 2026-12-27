"""isel.c analyse_immediates: the folds that swap the operands of an and, or,
xor or add leave a constant that is an immediate where it is one, for its
other readers find it an immediate only then when the function is emitted
again.  Killed by test/cases_opt/mask_imm.wat, by its answers and by the masks
its shapes count."""
S = 'src/isel.c'
KEEP = '        if (slot == 0 && f->insts[a[1]].op == I_CONST && s->imm_fold[a[1]]) continue;\n'
MASK = KEEP + '        Ref sel = a[slot];\n'
NOT = KEEP + '        Ref cand = a[slot];\n        if (uses[cand] != 1 || blocked[cand] || s->folded[cand]) continue;\n'
SHIFT = KEEP + '\n        if (s->folded[a[0]] || s->folded[a[1]]) break;\n'
def without(at): return (S, [(at, at.replace(KEEP, ''))])
M = {
 'mask': without(MASK),
 'inverted': without(NOT),
 'shifted': without(SHIFT),
 # a mask that is operand 0 made whatever the other operand is
 'first_never': (S, [(MASK, MASK.replace('slot == 0 && f->insts[a[1]].op == I_CONST && s->imm_fold[a[1]]', 'slot == 0'))]),
 # or whatever constant, one in a register too
 'any_const': (S, [(MASK, MASK.replace(' && s->imm_fold[a[1]]', ''))]),
}
EQUIVALENT = {}
SUITES = (('optcases', ['python3', 'test/run_optcases.py', 'mask_imm'], {}),)
