"""Where a vector loop's groups lie and what they read (opt.c v_goes_with,
v_group_rise, vectorize_one's guard and steps, IRF_TRAPS): a member keeps its
group's stride, a static offset is added past the wrapping sum, a load nobody
reads still traps, each group's pointer steps by its own ways, two groups are
a fixed distance apart only where their addresses are the same function of the
counter, and an index's shift is taken by its own type's amount.  Killed by
test/cases_opt/vec_addr.wat's answers and count."""
O, I = 'src/opt.c', 'src/ir.c'
GOES = '''  return a->store == G->store && a->arr == G->arr && a->base == G->base &&
         a->mem == G->mem && a->ivx == G->ivx && a->coeff == G->coeff;
'''
LEAST = '''  for (uint32_t t = 1; t < kG; t++)
    if ((acc[pick[t]].off - acc[low].off) & sign) low = pick[t];
'''
SHIFT = '                 ? (1ull << (s & (vt_is_64((ValType)in->type) ? 63u : 31u))) : s;'
APART = 'bool same_root = A->base == Bg->base && A->ivx == Bg->ivx && A->coeff == Bg->coeff;'
M = {
 'member_store': (O, [(GOES, GOES.replace('a->store == G->store && ', ''))]),
 'member_base': (O, [(GOES, GOES.replace('a->base == G->base && ', ''))]),
 'member_mem': (O, [(GOES, GOES.replace('a->mem == G->mem && ', ''))]),
 'member_counter': (O, [(GOES, GOES.replace('a->ivx == G->ivx && ', ''))]),
 'member_stride': (O, [(GOES, GOES.replace(' && a->coeff == G->coeff', ''))]),
 'rise_none': (O, [('    if (t == 0) G->rise = d + a->extra;\n', '    if (t == 0) G->rise = 0;\n')]),
 'rise_wraps': (O, [('    else if (d + a->extra != G->rise + (uint64_t)t * width) return false;\n  }\n  return true;\n',
                     '  }\n  G->off = (G->off + G->rise) & amask;\n  G->rise = 0;\n  return true;\n')]),
 'least_first': (O, [(LEAST, '  (void)sign;\n')]),
 'least_most': (O, [(LEAST, LEAST.replace('(acc[pick[t]].off - acc[low].off) & sign', '!((acc[pick[t]].off - acc[low].off) & sign)'))]),
 'line_up': (O, [('    else if (d + a->extra != G->rise + (uint64_t)t * width) return false;\n', '')]),
 'far_apart': (O, [('    if ((d | a->extra) >> 62) return false;\n', '')]),
 'down_room': (O, [('      Ref room = G->rise ? v_add64(f, vguard, a64, one) : hi;\n', '      Ref room = hi;\n')]),
 'down_first': (O, [('      first = v_add64(f, vguard, a64, G->rise + one - (uint64_t)W * G->m);\n',
                     '      first = v_add64(f, vguard, a64, one - (uint64_t)W * G->m);\n')]),
 'down_end': (O, [('      hi = v_add64(f, vguard, a64, G->rise + one);\n', '      hi = v_add64(f, vguard, a64, one);\n')]),
 'up_first': (O, [('      first = lo = v_add64(f, vguard, a64, G->rise);\n', '      lo = v_add64(f, vguard, a64, G->rise); first = a64;\n')]),
 'up_low': (O, [('      first = lo = v_add64(f, vguard, a64, G->rise);\n', '      first = v_add64(f, vguard, a64, G->rise); lo = a64;\n')]),
 'wrap64': (O, [('    if (idx64 && (backward || G->rise))\n', '    if (0)\n')]),
 'wrap64_down': (O, [('    if (idx64 && (backward || G->rise))\n', '    if (idx64 && !backward && G->rise)\n')]),
 'wrap64_up': (O, [('    if (idx64 && (backward || G->rise))\n', '    if (idx64 && backward)\n')]),
 'step_shared': (O, [('''      if (step[m] == REF_NONE)
        step[m] = ir_emit(f, vb, I_CONST, VT_I64, NULL, 0, (uint64_t)W * m * RC, 0);
      B->nptr[g] = vemit(f, vb, backward ? I_SUB : I_ADD, VT_I64, B->pptr[g], step[m], 0, 0);
''', '''      uint32_t s = m > 1 ? 2 : 1;
      if (step[s] == REF_NONE)
        step[s] = ir_emit(f, vb, I_CONST, VT_I64, NULL, 0, (uint64_t)W * m * RC, 0);
      B->nptr[g] = vemit(f, vb, backward ? I_SUB : I_ADD, VT_I64, B->pptr[g], step[s], 0, 0);
''')]),
 'shift_address': (O, [(SHIFT, '                 ? (1ull << (s & (amask == ~0ull ? 63u : 31u))) : s;')]),
 'shift_64': (O, [(SHIFT, '                 ? (1ull << (s & 63u)) : s;')]),
 'apart_coeff': (O, [(APART, APART.replace('A->coeff == Bg->coeff', 'A->m == Bg->m'))]),
 'apart_counter': (O, [(APART, APART.replace('A->ivx == Bg->ivx && ', ''))]),
 'apart_base': (O, [(APART, APART.replace('A->base == Bg->base && ', ''))]),
 'traps_none': (O, [('      uint8_t traps = memsz[g] == REF_NONE && G->arr == REF_NONE ? IRF_TRAPS : 0;\n', '      uint8_t traps = 0;\n')]),
 'traps_wide': (O, [('          f->insts[raw[c][v]].flags |= traps;\n', '')]),
 'traps_ways': (O, [('            f->insts[G->loaded[c][v]].flags |= traps;\n', '')]),
 'traps_unseen': (I, [('return !(in->flags & IRF_TRAPS);', 'return true;')]),
}
EQUIVALENT = {}
SUITES = (('optcases', ['python3', 'test/run_optcases.py', 'vec_addr'], {}),
          ('cases', ['./test/run_tests.sh'], {'WARMC_FLAGS': '-O2'}))
