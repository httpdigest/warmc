"""Vector loops over elements two by two, a[2i] and a[2i + 1] (opt.c
vectorize_one): every way's load comes before its store, or the loop stays
scalar, and where a pair is stored on a condition each way keeps its own old
elements.  Killed by test/cases_opt/vec_ways.wat's answers and count."""
O = 'src/opt.c'
ORDER = '''          for (uint32_t t = 1; t < A->n; t++)
            if ((A->pos[t] < Bg->pos[t]) != a_first) harm = "order differs by lane";
'''
M = {
 'order_round': (O, [(ORDER, ORDER.replace('t < A->n', 't < k'))]),
 'order_first': (O, [(ORDER, '')]),
 'order_never': (O, [(ORDER, '          if (A->m > 1) harm = "order differs by lane";\n')]),
 'old_mixed': (O, [('        if (G->m > 1) {\n          Ref o0 = old[0], o1 = old[1];\n',
                    '        if (0) {\n          Ref o0 = old[0], o1 = old[1];\n')]),
 'old_pulled': (O, [('        if (G->m > 1) {\n          Ref o0 = old[0], o1 = old[1];\n',
                     '        if (G->nv > 1) {\n          Ref o0 = old[0], o1 = old[1];\n')]),
 'old_first': (O, [('          old[1] = vemit(f, vb, I_VUZP2, VT_V128, o0, o1, gran, lane);\n',
                    '          old[1] = vemit(f, vb, I_VUZP1, VT_V128, o0, o1, gran, lane);\n')]),
 'old_turned': (O, [('          old[0] = vemit(f, vb, I_VUZP1, VT_V128, o0, o1, gran, lane);\n          old[1] = vemit(f, vb, I_VUZP2,',
                     '          old[0] = vemit(f, vb, I_VUZP2, VT_V128, o0, o1, gran, lane);\n          old[1] = vemit(f, vb, I_VUZP1,')]),
 'old_backwards': (O, [('          old[1] = vemit(f, vb, I_VUZP2, VT_V128, o0, o1, gran, lane);\n',
                        '          old[1] = vemit(f, vb, I_VUZP2, VT_V128, o1, o0, gran, lane);\n')]),
 'old_copy': (O, [('          old[v] = vemit(f, vb, I_VLOAD, VT_V128, B->pptr[g], REF_NONE,\n                         (c * G->nv + v) * VEC_BYTES, lane | (G->arr != REF_NONE ? VMEM_ELEMS : 0));\n',
                   '          old[v] = vemit(f, vb, I_VLOAD, VT_V128, B->pptr[g], REF_NONE,\n                         v * VEC_BYTES, lane | (G->arr != REF_NONE ? VMEM_ELEMS : 0));\n')]),
 'old_way': (O, [('keep_new ? old[v] : stored[g][c][v], 0, lane);', 'keep_new ? old[0] : stored[g][c][v], 0, lane);')]),
 'arms': (O, [('          bool keep_new = G->pol != swap_arms;\n', '          bool keep_new = !swap_arms;\n')]),
 'order_stores': (O, [('          if ((a_first ? A : Bg)->store) harm = "store read back in the same iteration";\n', '')]),
}
EQUIVALENT = {}
SUITES = (('optcases', ['python3', 'test/run_optcases.py', 'vec_ways'], {}),)
