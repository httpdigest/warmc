"""Calls of Go's that never return normally (opt.c nr_scan): which ways a
block of the function called has.  Killed by test/cases_opt/go_noret.wat's
answers and count."""
O = 'src/opt.c'
def m(old, new, path=O): return (path, [(old, new)])
WAYS = '      case T_JUMP: case T_BRTABLE: case T_BRIF: case T_TRAP: {'
M = {
 # a throw's block ends in a trap: its handlers left out
 'throw_ends': m(WAYS, '      case T_TRAP: break;\n      case T_JUMP: case T_BRTABLE: case T_BRIF: {'),
 # a trap or a throw nothing catches may return
 'trap_returns': m(WAYS, '      case T_JUMP: case T_BRTABLE: case T_BRIF: {'),
 # a tail call's block ends in a trap too, and returns its callee's flag
 'tail_not_seen': m('        nr_ret_edge(&b, bi, UINT32_MAX, (uint32_t)in->imm);\n        tail = true;', '        tail = true;'),
 'edge_param_unseen': m('            if (pi != UINT32_MAX) {\n              nr_ret_edge(&b, bi, ek,', '            if (pi != UINT32_MAX && nr_sum == NULL) {\n              nr_ret_edge(&b, bi, ek,'),
}
EQUIVALENT = {}
SUITES = (('optcases', ['python3', 'test/run_optcases.py'], {}),)
