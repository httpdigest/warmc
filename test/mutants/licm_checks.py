"""What LICM (opt.c pass_licm) takes a load from behind: a check that leaves the
loop with it, never one that stays.  Killed by test/cases_opt/licm_checks.wat."""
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
}
EQUIVALENT = {}
SUITES = (('optcases', ['python3', 'test/run_optcases.py', 'licm_checks'], {}),)
