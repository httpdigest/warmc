"""The tests of an index that a program makes itself, in the copies of loops that
go on while a counter is not its bound (opt.c bv_loop's BvTst): Kotlin's
i < 0 and i >= length, answered ahead of the copy.  Killed by
test/cases_opt/index_tests.wat's answers and its counts of loops copied and
vectorised."""
O = 'src/opt.c'
def m(old, new): return (O, [(old, new)])
TEST = '          } else if ((r2 == I_LTS || r2 == I_LTU) && f->insts[m2].op == I_ARRAY_LEN) {\n'
LEN = 'if (!(f->insts[o].block < nb0 && inloop[f->insts[o].block])) {\n              tst[ntst++]'
UP = '''        BV_TEST(g, ir_emit(f, g, I_LTS, VT_I32, ca, 2, 0, 0), 0);
        tests[ntests++] = g;
      }
    }
    if (bottom) {'''
M = {
 # ---- which tests
 'none': m('        if (next != REF_NONE && pt == VT_I32 && bi != tb && ', '        if (false && next != REF_NONE && pt == VT_I32 && bi != tb && '),
 'any_bound': m(TEST, TEST.replace(' && f->insts[m2].op == I_ARRAY_LEN', ' && f->insts[m2].nargs')),
 'any_array': m(LEN, LEN.replace('!(f->insts[o].block < nb0 && inloop[f->insts[o].block])', 'true')),
 'signed_only': m(TEST, TEST.replace('(r2 == I_LTS || r2 == I_LTU)', 'r2 == I_LTS')),
 'unsigned_only': m(TEST, TEST.replace('(r2 == I_LTS || r2 == I_LTU)', 'r2 == I_LTU')),
 'above_any': m('is_const(f, m2, &z) && (uint32_t)z == 0) {', 'is_const(f, m2, &z)) {'),
 'above_not': m('          if (r2 == I_GES && is_const(f, m2, &z)', '          if (false && r2 == I_GES && is_const(f, m2, &z)'),
 'no_reason': m('              if (c2 > ctop) ctop = c2;\n              nacc++;\n', '              if (c2 > ctop) ctop = c2;\n'),
 'far_above': m('        if (tst[k].arr != REF_NONE || tst[k].c <= ctop) J->tst', '        J->tst'),
 'no_top': m('              if (c2 > ctop) ctop = c2;\n', ''),
 'other_way': m('ir_const(f, nb, VT_I32, t0 < nb0 && inloop[t0]);', 'ir_const(f, nb, VT_I32, !(t0 < nb0 && inloop[t0]));'),
 # ---- what the copy is entered by
 'least_last': m('if (J->tst[k].c < least) least = J->tst[k].c;', 'least = J->tst[k].c;'),
 'least_first': m('if (J->tst[k].c < least) least = J->tst[k].c;', ';'),
 'least_side': m('{ down ? M : S, ir_const', '{ down ? S : M, ir_const'),
 'least_down': m('(-least - (down ? 1 : 0))', '(-least - (down ? 2 : 0))'),
 'greatest_side': m('{ down ? S : M, ir_const', '{ down ? M : S, ir_const'),
 'greatest_up': m('(c - (down ? 0 : 1))', '(c - (down ? 0 : 2))'),
 'greatest_down': m('(c - (down ? 0 : 1))', '(c - 1)'),
 'greatest_least': m('(J->tst[e].c > c || ', '(J->tst[e].c < c || '),
 'greatest_one': m('if (J->tst[e].arr == o && ', 'if ('),
 'at_length': m(UP, UP.replace('I_LTS', 'I_LES')),
 'null': m('if (!(vt_is_ref(at) && !vt_nullable(at))) {\n          g = ir_new_block(f);\n          Ref isn = ir_emit(f, g, I_REF_IS_NULL, VT_I32, &o,',
           'if (false) {\n          g = ir_new_block(f);\n          Ref isn = ir_emit(f, g, I_REF_IS_NULL, VT_I32, &o,'),
}
EQUIVALENT = {}
SUITES = (('optcases', ['python3', 'test/run_optcases.py', 'index_tests', 'ne_loops'], {}),)
