"""Calls through a class initializer's global that do nothing, by where their
callee was read (opt.c pass_once, once_split_loop).  Killed by
test/cases_opt/once.wat's answers, counts and shape."""
O = 'src/opt.c'
def m(old, new): return (O, [(old, new)])
DROP = 'if (in->op == I_CALL_REF && empty[once_read(f, ir_args(f, v)[in->nargs - 1])]) {'
PICK = '      if (r == REF_NONE || !inloop[f->insts[r].block]) continue;\n'
COPY = '        if (rb < nb0 && !inloop[rb]) continue;\n'
M = {
 'at_the_call': m(DROP, 'if (in->op == I_CALL_REF && (cur >> j & 1)) {'),
 'never': m(DROP, 'if (0) {'),
 'reads_full': m('        empty[v] = cur >> j & 1;\n', '        empty[v] = 1;\n'),
 'loop_by_any': m(PICK, '      if (r == REF_NONE) continue;\n'),
 'copy_of_any': m(COPY, ''),
}
EQUIVALENT = {}
SUITES = (('optcases', ['python3', 'test/run_optcases.py', 'once'], {}),)
