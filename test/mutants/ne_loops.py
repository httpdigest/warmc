"""Loops over arrays that go on while a counter is not its bound, stepping by
one (opt.c bv_loop): the copy without bounds checks has a test of its own,
that the next value is still on the near side of the bound (BvJob's next,
moff), which says the same from the starts it is entered with alone; the
steps of a latch behind the test go ahead of it (tail).  Killed by
test/cases_opt/ne_loops.wat's answers, its counts of loops copied and
vectorised, and its shapes."""
O = 'src/opt.c'
def m(old, new): return (O, [(old, new)])
NE = '      if (bottom && (step == 1 || step == -1) && (rel == I_NE || (rel == before && c0 == 0))) {\n'
TAIL = '  uint32_t tail = lb->term == T_JUMP && lb->npreds == 1 && !lb->nparams ? lb->preds[0] : latch;\n'
START = '''    if (bottom) {
      /* start passes the test'''
M = {
 # ---- which loops
 'not_ne': m(NE, NE.replace('(rel == I_NE || (rel == before && c0 == 0))', 'rel == before && c0 == 0')),
 'not_before': m(NE, NE.replace('(rel == I_NE || (rel == before && c0 == 0))', 'rel == I_NE')),
 'before_any': m(NE, NE.replace('(rel == before && c0 == 0)', 'rel == before')),
 'after_too': m(NE, NE.replace('rel == before && c0 == 0', 'rel != I_EQ && c0 == 0')),
 'unsigned_too': m(NE, NE.replace('rel == before && c0 == 0', '(rel == before || (!down && rel == I_LTU)) && c0 == 0')),
 'step_any': m(NE, NE.replace(' && (step == 1 || step == -1)', '')),
 'top_too': m(NE, NE.replace('bottom && ', '')),
 'not_zero': m('        rel = I_NE;\n      }\n      if (!cont_true)', '        continue;\n      }\n      if (!cont_true)'),
 'eq_as_ne': m('    case I_EQ:  return I_NE;  case I_NE:  return I_EQ;\n', '    case I_EQ:  return I_EQ;  case I_NE:  return I_NE;\n'),
 'not_mirrored': m('    case I_EQ: case I_NE: return op;\n    default: return I_NOP;\n  }\n}\n\n/* x, the value a way',
                   '    default: return I_NOP;\n  }\n}\n\n/* x, the value a way'),
 'bound_in_loop': m('(f->insts[m].op != I_CONST &&\n                            f->insts[m].block < nb0 && inloop[f->insts[m].block])', '0'),
 'const_in_loop': m('(f->insts[m].op != I_CONST &&\n                            f->insts[m].block < nb0', '(f->insts[m].block < nb0'),
 'wrap_first': m('  *c = (int64_t)((uint64_t)*c + (uint64_t)cw);\n  return true;\n', '  if (*c) return false;\n  *c = cw;\n  return true;\n'),
 'wrap_behind': m('  *c = (int64_t)((uint64_t)*c + (uint64_t)cw);\n', '  *c = cw;\n'),
 # ---- the copy's test
 'bound_moved_not': m('        moff = step - c0;\n', '        moff = 0;\n'),
 'bound_moved_one': m('        moff = step - c0;\n', '        moff = step;\n'),
 'bound_moved_back': m('        moff = step - c0;\n', '        moff = c0 - step;\n'),
 'side': m('ir_emit(f, t2, on0 ? J->rel : bv_negate(J->rel), VT_I32, ca, 2, 0, 0);', 'ir_emit(f, t2, J->rel, VT_I32, ca, 2, 0, 0);'),
 'test_kept': m('    if (J->next == REF_NONE) continue;\n', '    continue;\n'),
 'start_any': m(START, START.replace('if (bottom)', 'if (bottom && J->next == REF_NONE)')),
 'start_at': m('      IrOp srel = down ? rel :', '      IrOp srel = J->next != REF_NONE ? (down ? I_GES : I_LES) : down ? rel :'),
 # ---- steps behind the test
 'steps_stay': m(TAIL, '  uint32_t tail = latch;\n'),
 'steps_and_test': m(TAIL, TAIL.replace('lb->term == T_JUMP && ', '')),
 'steps_shared': m(TAIL, TAIL.replace('lb->npreds == 1 && ', '')),
 'steps_handed': m(TAIL, TAIL.replace(' && !lb->nparams', '')),
 'steps_any': m('    if (op != I_CONST && op != I_ADD && op != I_SUB) tail = latch;\n', '    (void)op;\n'),
 # ---- from the length down
 'down_from_len': m('      bool lt = down && K >= 0;\n', '      bool lt = down;\n'),
 'down_past_len': m('      bool lt = down && K >= 0;\n', '      bool lt = false;\n'),
}
EQUIVALENT = {
 'steps_handed': 'a block with one way in has no parameters left when the pass runs (prune_params)',
}
SUITES = (('optcases', ['python3', 'test/run_optcases.py', 'ne_loops', 'bce_version'], {}),)
