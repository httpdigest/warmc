"""The moves both ways out of a branch make, made once ahead of it
(isel_core.inc same_move, take_shared_moves).  Killed by
test/cases_opt/edge_moves.wat's answers, count and shape."""
C = 'src/isel_core.inc'
SAME = '''  return a->src == b->src && a->dst == b->dst && a->fp == b->fp &&
         a->wide == b->wide && a->vec == b->vec;
'''
M = {
 'same_src': (C, [(SAME, SAME.replace('a->src == b->src && ', ''))]),
 'same_dst': (C, [(SAME, SAME.replace('a->dst == b->dst && ', ''))]),
 'same_fp': (C, [(SAME, SAME.replace('a->fp == b->fp &&\n', '\n'))]),
 'same_wide': (C, [(SAME, SAME.replace('a->wide == b->wide && ', ''))]),
 'same_vec': (C, [(SAME, SAME.replace(' && a->vec == b->vec', ''))]),
 'remat': (C, [('      if (!tm[i].remat && !em[j].remat && same_move(&tm[i], &em[j])) {',
                '      if (same_move(&tm[i], &em[j])) {'),
               ('        shared = !way[w][j].remat && same_move(&way[w][j], &hm[i]);\n',
                '        shared = same_move(&way[w][j], &hm[i]);\n')]),
 'tested_reg': (C, [('    if (same_place(hm[i].dst, move_bank(&hm[i]), zreg, false)) return 0;\n', '')]),
 'tested_bank': (C, [('    if (same_place(hm[i].dst, move_bank(&hm[i]), zreg, false)) return 0;\n',
                      '    if (hm[i].dst == zreg) return 0;\n')]),
 'read_after': (C, [('        if (!m->remat && same_place(m->src, move_bank(m), hm[i].dst, move_bank(&hm[i]))) return 0;\n', '')]),
 'read_bank': (C, [('        if (!m->remat && same_place(m->src, move_bank(m), hm[i].dst, move_bank(&hm[i]))) return 0;\n',
                    '        if (!m->remat && m->src == hm[i].dst) return 0;\n')]),
 'kept_on_edges': (C, [('      if (!shared) way[w][k++] = way[w][j];\n', '      way[w][k++] = way[w][j];\n')]),
 'never': (C, [('  int n = 0;\n  for (int i = 0; i < *tn; i++)\n    for (int j = 0; j < *en; j++)\n      if (!tm[i].remat',
                '  int n = 0;\n  for (int i = 0; i < 0; i++)\n    for (int j = 0; j < *en; j++)\n      if (!tm[i].remat')]),
}
EQUIVALENT = {
 'same_wide': 'a register or slot holds one value where the branch is, and a value has one width',
 'same_vec': 'the same: a register of the vectors\' bank holds one value, a vector or a float',
}
SUITES = (('optcases', ['python3', 'test/run_optcases.py', 'edge_moves'], {}),
          ('cases', ['./test/run_tests.sh'], {'WARMC_FLAGS': '-O2'}))
