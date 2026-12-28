"""When opt.c pass_memopt takes a store for dead that a later one writes over:
where that one traps if it does, and with -fexact-trap only then, and where
nothing between can trap another way (traps_otherwise) or it is at a constant
address in bounds (pend_in_bounds).  Killed by
test/cases_opt/dead_stores.wat's answers and counts, and by what
test/cases_trapstate/memopt_store_before_trap.wat finds after a trap."""
P = 'src/opt.c'
BACK = '''              !same_access_after(f, a[0], in->imm, size, mem, p->addr, p->off, p->size,
                                 p->mem, &alone) ||
'''
EXACT = '''              (o->exact_trap &&
               !same_access_after(f, p->addr, p->off, p->size, p->mem, a[0], in->imm, size,
                                  mem, &ran)))
'''
PAST = 'if (npend && (o->exact_trap ? in->op != I_STORE && lh_can_trap(f, v) : traps_otherwise(in))) {\n'
KEPT = '        for (uint32_t k = 0; k < npend && !o->exact_trap; k++)\n'
INB = '          if (pend_in_bounds(f, &pend[k])) pend[n++] = pend[k];\n'
IN = ('  return a->op == I_CONST && p->off <= have && w <= have - p->off &&\n'
      '         a->imm <= have - p->off - w;\n')
CALL = '            ent[kept++] = ent[k];\n        nent = kept;\n        npend = 0;\n'
QUIET = '    case I_GLOBAL_SET: case I_DATA_DROP: case I_ELEM_DROP: return false;\n'
SETS = '    case I_FIELD_SET: case I_ARRAY_SET: return gc_op_traps(in);\n'
REST = '    default: return stops_with_other_code(in);\n'
M = {
 'place_from_first': (P, [(BACK, BACK.replace('a[0], in->imm, size, mem, p->addr, p->off, p->size,\n'
                                              '                                 p->mem',
                                              'p->addr, p->off, p->size, p->mem,\n'
                                              '                                 a[0], in->imm, size, mem'))]),
 'place_vouched': (P, [(BACK, BACK.replace('&alone', '&ran'))]),
 'place_one': (P, [(BACK, BACK.replace('same_access_after', 'same_access').replace('p->mem, &alone', 'p->mem'))]),
 'exact_one_way': (P, [(EXACT, EXACT.replace('o->exact_trap &&', 'false &&'))]),
 'exact_unvouched': (P, [(EXACT, EXACT.replace('&ran', '&alone'))]),
 'exact_always': (P, [(EXACT, EXACT.replace('o->exact_trap &&', 'true &&'))]),
 'kind_any': (P, [(PAST, PAST.replace('traps_otherwise(in)', 'false'))]),
 'kind_none': (P, [(PAST, PAST.replace('traps_otherwise(in)', 'lh_can_trap(f, v)'))]),
 'exact_kind': (P, [(PAST, PAST.replace('o->exact_trap ? in->op != I_STORE && lh_can_trap(f, v) : ', ''))]),
 'global_set': (P, [(QUIET, QUIET.replace('case I_GLOBAL_SET: ', ''))]),
 'data_drop': (P, [(QUIET, QUIET.replace('case I_DATA_DROP: ', ''))]),
 'elem_drop': (P, [(QUIET, QUIET.replace('case I_ELEM_DROP: ', ''))]),
 'gc_set_never': (P, [(SETS, SETS.replace('gc_op_traps(in)', 'false'))]),
 'gc_set_always': (P, [(SETS, SETS.replace('gc_op_traps(in)', 'true'))]),
 'const_never': (P, [(INB, '          if (false) pend[n++] = pend[k];\n')]),
 'const_any': (P, [(INB, '          if (f->insts[pend[k].addr].op == I_CONST) pend[n++] = pend[k];\n')]),
 'const_exact': (P, [(KEPT, KEPT.replace(' && !o->exact_trap', ''))]),
 'const_op': (P, [(IN, IN.replace('a->op == I_CONST && ', ''))]),
 'const_width': (P, [(IN, IN.replace(' - w;', ';'))]),
 'const_last': (P, [(IN, IN.replace('a->imm <= have', 'a->imm < have'))]),
 'const_call': (P, [(CALL, CALL.replace('        npend = 0;\n', ''))]),
 'accesses': (P, [(REST, REST.replace('stops_with_other_code', 'stops_block'))]),
}
EQUIVALENT = {}
OWN = ['trapstate']
SUITES = (('optcases', ['python3', 'test/run_optcases.py', 'dead_stores'], {}),
          ('trapstate', ['python3', 'test/run_trapstate.py'], {}))
