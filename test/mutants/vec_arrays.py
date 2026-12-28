"""Vector loops over arrays and loops that only move references (opt.c
v_plain_elem, v_elem_index, v_goes_with, v_loads_lead, vectorize_one's guard;
the effects a vector store to an array has; I_ELEM_PTR), and the rotation of
a loop whose header reads a length (rotate_one): which accesses go in one
group, which element each starts at, what may overlap and when that is no
harm, what a condition's array has to hold, and when a loop is one array.copy
or array.fill, with the runtime's own loops for these (rt.c arr_fill,
ref_move).  Killed by the answers and counts of test/cases_opt/vec_arrays.wat,
ref_moves.wat and rot_shared.wat.

Not mutated: that I_ELEM_PTR takes a reference's colour off, which arm64 looks
past in every access and two references of a loop have alike; and
VEC_LEAST_REFS, which only says from when a call is worth it."""
O, R, A = 'src/opt.c', 'rt/rt.c', 'src/isel_ops.inc'
def m(old, new): return (O, [(old, new)])
def r(old, new): return (R, [(old, new)])
GOES = '''  return a->store == G->store && a->arr == G->arr && a->base == G->base &&
         a->mem == G->mem && a->ivx == G->ivx && a->coeff == G->coeff;
'''
OWNER = 'if (Q->arr == G->arr && Q->base == G->base && Q->ivx == G->ivx &&\n          Q->coeff == G->coeff && Q->disp == G->disp &&'
LEAD = '((d < asign) != backward) == Bg->store &&'
FILLS = '''    bool fills = nacc == 1 && sv != REF_NONE &&
                 (!inloop[f->insts[sv].block] || gc_is_null_const(f, sv));
'''
APART = 'ok = v_both(f, vguard, ok, vemit(f, vguard, I_OR, VT_I32, apart, lead, 0, 0));\n      continue;'
M = {
 # ---- the element's address
 'elem_scale': (A, [('      a64_add_uxtw(B, d, TMP0, i, (int)in->imm2);\n      a64_add_imm(B, SF64, d, d, (uint32_t)in->imm, 0);\n',
                     '      a64_add_uxtw(B, d, TMP0, i, 2);\n      a64_add_imm(B, SF64, d, d, (uint32_t)in->imm, 0);\n')]),
 'elem_head': (A, [('      a64_add_uxtw(B, d, TMP0, i, (int)in->imm2);\n      a64_add_imm(B, SF64, d, d, (uint32_t)in->imm, 0);\n',
                    '      a64_add_uxtw(B, d, TMP0, i, (int)in->imm2);\n')]),
 # ---- which accesses
 'plain_bound': m('  return (in->imm2 & GCF_NOBOUND) &&\n         !(in->imm2 & (GCF_LENARG', '  return !(in->imm2 & (GCF_LENARG'),
 'index_far': m('most = (int64_t)1 << 26;', 'most = (int64_t)1 << 40;'),
 'index_step': m('''  a->stride = (uint64_t)(c * step * (int64_t)a->width) & 0xffffffffu;
''', '''  a->stride = (uint64_t)(c * (int64_t)a->width) & 0xffffffffu;
'''),
 'member_array': m(GOES, GOES.replace(' && a->arr == G->arr', '')),
 'member_base': m(GOES, GOES.replace(' && a->base == G->base', '')),
 'same_load': m('  return x->arr == y->arr && x->base == y->base && x->ivx == y->ivx &&\n', '  return x->base == y->base && x->ivx == y->ivx &&\n'),
 # ---- where a group starts
 'first_coeff': m('elems ? G->ecoeff : G->coeff, iventry[G->ivx], G->base,', 'G->coeff, iventry[G->ivx], G->base,'),
 'first_off': m('                     elems ? G->eoff : G->off);\n', '                     G->off);\n'),
 'off_other': m('    G->eoff = acc[pick[0]].eoff;\n', '    G->eoff = acc[i].eoff;\n'),
 'owner': m(OWNER, OWNER.replace('Q->arr == G->arr && ', '')),
 'down_first': m('        G->ptr = v_add64(f, vguard, p, one - (uint64_t)W * G->m);\n', '        G->ptr = v_add64(f, vguard, p, one - (uint64_t)W);\n'),
 'down_end': m('        G->hi = v_add64(f, vguard, p, one);\n', '        G->hi = p;\n'),
 # ---- what overlaps
 'types': m('v_acc_type(f, A->member[0]) != v_acc_type(f, Bg->member[0])) continue;', 'v_acc_type(f, A->member[0]) == v_acc_type(f, Bg->member[0])) continue;'),
 'one_always': m('      bool one = A->arr == Bg->arr;\n', '      bool one = true;\n'),
 'one_never': m('        if (!harm) continue;\n', '        if (!harm && one) continue;\n'),
 'two_unread': m('        if (one) VREJ(harm);\n', '        if (one) VREJ(harm);\n        continue;\n'),
 'two_far': m('} else if (refs || !one || dist < W * A->m) {', '} else if (refs || dist < W * A->m) {'),
 'lead_other_way': m(LEAD, '((d < asign) == backward) == Bg->store &&'),
 'lead_down': m(LEAD, '(d < asign) == Bg->store &&'),
 'lead_part': m('  if (d % width) return false;\n  for (uint32_t i = 0; i < nacc; i++) {\n    if (acc[i].store ||', '  for (uint32_t i = 0; i < nacc; i++) {\n    if (acc[i].store ||'),
 'lead_order': m('''acc[j].disp == acc[i].disp &&
          acc[j].pos < acc[i].pos)
        return false;''', '''acc[j].disp == acc[i].disp &&
          acc[j].pos < acc[i].pos)
        continue;'''),
 # ---- arrays that may be none
 'null_groups': m('      a = ctx.grp[i].arr;\n', '      a = REF_NONE;\n'),
 # ---- an array only a condition uses
 'cond_end': m('ok = v_both(f, vguard, ok, vemit(f, vguard, I_LEU, VT_I32, end, len, 0, 0));\n      }', 'ok = v_both(f, vguard, ok, vemit(f, vguard, I_LEU, VT_I32, low, len, 0, 0));\n      }'),
 'cond_down': m('          ok = v_both(f, vguard, ok, vemit(f, vguard, I_LEU, VT_I32, n, end, 0, 0));\n', '          (void)n;\n'),
 # ---- what a vector store to an array does
 'effect_loop': m('          if (f->insts[v].imm2 & VMEM_ELEMS) { lf->gc_array_clobber = true; break; }\n', '          if (f->insts[v].imm2 & VMEM_ELEMS) break;\n'),
 'effect_reads': m('  return in->op == I_ARRAY_OP || (in->op == I_VSTORE && (in->imm2 & VMEM_ELEMS));\n', '  return in->op == I_ARRAY_OP;\n'),
 # ---- a header that reads a length or a field
 'rot_length': m('    bool reads = in->op == I_ARRAY_LEN || in->op == I_FIELD_GET;\n', '    bool reads = in->op == I_FIELD_GET;\n'),
 'rot_field': m('    bool reads = in->op == I_ARRAY_LEN || in->op == I_FIELD_GET;\n', '    bool reads = in->op == I_ARRAY_LEN;\n'),
 # ---- references moved
 'refs_more': m('    if ((!copies && !fills) || acc[0].spec || Q->spec || niv != np)\n', '    if ((!copies && !fills) || acc[0].spec || Q->spec)\n'),
 'refs_cond': m('    if ((!copies && !fills) || acc[0].spec || Q->spec || niv != np)\n', '    if ((!copies && !fills) || niv != np)\n'),
 'refs_value': m(FILLS, FILLS.replace('''                 (!inloop[f->insts[sv].block] || gc_is_null_const(f, sv));
''', '                 sv < f->ninsts;\n')),
 'refs_null': m(FILLS, FILLS.replace(' || gc_is_null_const(f, sv)', '')),
 'refs_slot': m('    if (gctype_slot(f->m, (uint32_t)f->insts[Q->inst].imm) == UINT32_MAX)\n', '    if (0)\n'),
 'refs_types': m('if (A->arr != REF_NONE && !refs &&', 'if (A->arr != REF_NONE &&'),
 'refs_overlap': m(APART, APART.replace('vemit(f, vguard, I_OR, VT_I32, apart, lead, 0, 0)', 'vemit(f, vguard, I_OR, VT_I32, apart, apart, 0, 0)')),
 'refs_any': m('      ' + APART, '      (void)apart; (void)lead;\n      continue;'),
 'refs_lead': m('vemit(f, vguard, backward ? I_LEU : I_GEU, VT_I32, L->first, Q->first, 0, 0);', 'vemit(f, vguard, I_GEU, VT_I32, L->first, Q->first, 0, 0);'),
 'refs_lowest': m('#define V_LOWEST(G) (backward ?', '#define V_LOWEST(G) (0 ?'),
 'refs_last': m('             : vemit(f, vbody, I_SUB, VT_I32, cnt32, ir_emit(f, vbody, I_CONST, VT_I32, NULL, 0, 1, 0), 0, 0);\n', '             : cnt32;\n'),
 'refs_null_made': m('      if (gc_is_null_const(f, v))\n        v = ir_emit(f, vbody,', '      if (0)\n        v = ir_emit(f, vbody,'),
 # ---- the runtime's own loops
 'move_up': r('  if (d < s) {\n    for (; n >= 8; d += 8, s += 8, n -= 8)', '  if (d > s) {\n    for (; n >= 8; d += 8, s += 8, n -= 8)'),
 'move_apart': r('    while (n >= 8) { n -= 8; REF8(RD, s + n); REF8(WR, d + n); }\n', '    while (n >= 8) { n -= 8; REF4(RD, s + n); REF4(WR, d + n); REF4(RD, s + n + 4); REF4(WR, d + n + 4); }\n'),
 'move_rest': r('  if (n >= 4) {\n    REF4(RD, s);', '  if (0) {\n    REF4(RD, s);'),
 'move_seven': r('RD(c, s + n - 4); RD(e, s + n - 2);\n', 'RD(c, s + 2); RD(e, s + 2);\n'),
 'move_three': r('    RD(a, s); RD(b, s + n - 2);\n', '    RD(a, s); RD(b, s);\n'),
 'move_one': r('  } else if (n) {\n    __atomic_store_n(d, *s, __ATOMIC_RELAXED);\n', '  } else if (0) {\n    __atomic_store_n(d, *s, __ATOMIC_RELAXED);\n'),
 'move_seen': r('    ref_move(dw, sw, n);\n    gc_mark_copied(dw, n);\n', '    ref_move(dw, sw, n);\n'),
 'fill_8': r('  if (width == 1) w[0] = (u8)lo * 0x0101010101010101ull;\n', ''),
 'fill_16': r('  if (width == 2) w[0] = (u16)lo * 0x0001000100010001ull;\n', ''),
 'fill_32': r('  if (width == 4) w[0] = (u32)lo * 0x0000000100000001ull;\n', ''),
 'fill_both': r('  if (width < 16) w[1] = w[0];\n', ''),
 'fill_wide': r('  if (width < 16) w[1] = w[0];\n', '  w[1] = w[0];\n'),
 'fill_rest': r('  for (; left; at += width, left -= width) arr_store(at, width, lo, hi);\n', ''),
 'fill_from': r('  arr_fill(arr_data(ti, a) + (u64)idx * ti->body_size, ti->body_size, n, lo, hi);\n', '  arr_fill(arr_data(ti, a), ti->body_size, n, lo, hi);\n'),
}
EQUIVALENT = {
 'null_groups': 'where an index needs no check, the length of the array has been read, in the loop or ahead of it, or the array made there',
 'one_never': 'a test at run time that need not be made',
 'two_far': 'fewer copies of the body in place of that test',
 'cond_down': 'no condition on a counter that goes down is made in lanes, and under any other the array holds them all',
 'effect_loop': 'what moves loads out of loops has run before there are vectors',
}
TARGETS = ['build/warmc', 'build/warmrt-macos.a']
SOURCES = ['src', 'rt']
OWN = ['rt', 'warmrt-macos.a', 'testrun']
SUITES = (('optcases', ['python3', 'test/run_optcases.py', 'vec_arrays', 'ref_moves', 'rot_shared'], {}),
          ('gc', ['./test/run_gc.sh'], {'WARMC_FLAGS': '-O2', 'GC_PAUSE_CHECK': '0'}))
