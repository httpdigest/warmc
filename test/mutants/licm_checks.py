"""What LICM (opt.c pass_licm) takes a load from behind: a check that leaves the
loop with it, never one that stays.  And the reads of objects it takes with a
check of their own: those whose checks hold ahead of the loop.  Killed by
test/cases_opt/licm_checks.wat and licm_guarded.wat, by what is left after a
trap in cases_trapstate/licm_read_stays.wat, and by the older cases of reads
behind casts."""
P = 'src/opt.c'
STAYS = 'if (stops_with_other_code(in) || in->op == I_BOUNDS_CHECK) reach_mem = false;\n'
LEFT = '''        g_stats.licm_hoisted++;
        changed = true;
      }
      b->ninsts = k;
'''
M = {
 'above_check': (P, [(STAYS, STAYS.replace(' || in->op == I_BOUNDS_CHECK', ''))]),
 'above_access': (P, [(STAYS, STAYS.replace('stops_with_other_code(in)', 'stops_block(in)'))]),
 'check_that_left': (P, [(LEFT, LEFT.replace('changed = true;\n',
                                             'changed = true;\n        if (in->op == I_BOUNDS_CHECK) reach_mem = false;\n'))]),
 'guarded_never': (P, [('    return gc_checks_hold_at(f, v, preheader);\n',
                        '    return !gc_op_traps(in) && gc_checks_hold_at(f, v, preheader);\n')]),
 'guarded_always': (P, [('    return gc_checks_hold_at(f, v, preheader);\n', '    return true;\n')]),
 'guarded_field': (P, [('(lf->gc_field_set_mask & gc_off_bit(in->imm)))\n      return false;', '0)\n      return false;')]),
 'guarded_elem': (P, [('        lf->gc_array_clobber)\n      return false;', '        0)\n      return false;')]),
 'guarded_operand': (P, [('      if (inloop[f->insts[ir_args(f, v)[j]].block]) return false;\n    return gc_checks',
                          '      (void)j;\n    return gc_checks')]),
}
EQUIVALENT = {
 'guarded_operand': 'the hoister looks at every operand itself, afterwards; this one spares the climb to the '
                    'checks of a read that stays for an operand anyway',
}
OWN = ['trapstate']
SUITES = (('optcases', ['python3', 'test/run_optcases.py', 'licm_checks', 'licm_guarded', 'licm_cast_arraylen',
                        'licm_brcast_arraylen', 'licm_cast_structget'], {}),
          ('trapstate', ['python3', 'test/run_trapstate.py'], {}))
