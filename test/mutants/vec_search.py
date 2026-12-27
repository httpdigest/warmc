"""Searches sixteen bytes at a time (opt.c vs_match, vs_match_unrolled,
vs_emit): the guard compares the start and the bound as the loop's own test
does, and a vector is looked at only where all of it lies before the bound.
Killed by test/cases_opt/vec_search.wat's answers and count."""
O = 'src/opt.c'
SIGNED = 'S->sgn_latch = li->op == I_LTS || li->op == I_GTS;\n'
ONE, UNROLLED = '\n  ' + SIGNED, '\n    ' + SIGNED
LE = 'S->sgn_latch ? I_LES : I_LEU'
M = {
 'one_unsigned': (O, [(ONE, '\n')]),
 'one_lt': (O, [(ONE, ONE.replace(' || li->op == I_GTS', ''))]),
 'unrolled_unsigned': (O, [(UNROLLED, '\n')]),
 'unrolled_lt': (O, [(UNROLLED, UNROLLED.replace(' || li->op == I_GTS', ''))]),
 'guard_unsigned': (O, [(LE, 'I_LEU')]),
 'guard_signed': (O, [(LE, 'I_LES')]),
 'guard_swapped': (O, [(LE, 'S->sgn_latch ? I_LEU : I_LES')]),
 'guard_none': (O, [('Ref le = S->ne_latch ? REF_NONE', 'Ref le = 1 ? REF_NONE'),
                    ('Ref ok = S->ne_latch ? fits', 'Ref ok = 1 ? fits')]),
 'guard_room': (O, [('  Ref fits = vemit(f, vguard, I_GTU, VT_I32, room, vfc, 0, 0);\n',
                     '  Ref fits = vemit(f, vguard, I_GEU, VT_I32, room, vfc, 0, 0);\n')]),
 'next_room': (O, [('  Ref more = vemit(f, vnext, I_GTU, VT_I32, room2, vfc2, 0, 0);\n',
                    '  Ref more = vemit(f, vnext, I_GEU, VT_I32, room2, vfc2, 0, 0);\n')]),
}
EQUIVALENT = {}
SUITES = (('optcases', ['python3', 'test/run_optcases.py', 'vec_search'], {}),)
