"""Vector loops over elements two by two, a[2i] and a[2i + 1] (opt.c
vectorize_one): every way's load comes before its store, or the loop stays
scalar.  Killed by test/cases_opt/vec_ways.wat's answers and count."""
O = 'src/opt.c'
ORDER = '''        for (uint32_t t = 1; t < A->n; t++)
          if ((A->pos[t] < Bg->pos[t]) != a_first) VREJ("order differs by lane");
'''
M = {
 'order_round': (O, [(ORDER, ORDER.replace('t < A->n', 't < k'))]),
 'order_first': (O, [(ORDER, '')]),
 'order_never': (O, [(ORDER, '        if (A->m > 1) VREJ("order differs by lane");\n')]),
 'order_stores': (O, [('        if ((a_first ? A : Bg)->store) VREJ("store read back in the same iteration");\n', '')]),
}
EQUIVALENT = {}
SUITES = (('optcases', ['python3', 'test/run_optcases.py', 'vec_ways'], {}),)
