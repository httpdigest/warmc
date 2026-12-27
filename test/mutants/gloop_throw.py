"""A global kept in a register over a loop that a throw leaves (opt.c
pass_global_loop, gl_exit_reads): what catches it reads the global.  Killed
by test/cases_opt/gloop_throw.wat's answers and count."""
O = 'src/opt.c'
def m(old, new, path=O): return (path, [(old, new)])
SEES = '    if (is_call_op(in->op) || in->op == I_THROW || in->op == I_THROW_REF) return true;'
M = {
 'throw_unseen': m(SEES, '    if (is_call_op(in->op) || in->op == I_THROW_REF) return true;'),
 'throw_ref_unseen': m(SEES, '    if (is_call_op(in->op) || in->op == I_THROW) return true;'),
 # a trap nothing catches needs no write
 'traps_read': m('  if (b->term != T_TRAP) return true;\n  for (uint32_t i = 0; i < b->ninsts; i++) {\n    Inst *in = &f->insts[b->insts[i]];\n'
                 '    if (is_call_op(in->op) || in->op == I_THROW',
                 '  return true;\n  for (uint32_t i = 0; i < b->ninsts; i++) {\n    Inst *in = &f->insts[b->insts[i]];\n'
                 '    if (is_call_op(in->op) || in->op == I_THROW'),
}
EQUIVALENT = {}
SUITES = (('optcases', ['python3', 'test/run_optcases.py'], {}),)
