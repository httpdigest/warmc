"""Vector loops over arrays and loops that only move references (opt.c
v_plain_elem, v_elem_index, v_goes_with, v_loads_lead, vectorize_one's guard;
the effects a vector store to an array has; I_ELEM_PTR): which accesses go in
one group, which element each starts at, what may overlap and when that is no
harm, what a condition's array has to hold, and when a loop is one array.copy
or array.fill, with the runtime's own loops for these (rt.c arr_fill,
ref_move) and what it shows the collector of the references they move
(gc_mark_copied), the host's among them, which no load changes either
(warmc_gc_load_barrier).  Killed by the answers and counts of
test/cases_opt/vec_arrays.wat, ref_moves.wat, rot_shared.wat, moves_marked.wat
and host_refs.wat, by the code of vec_guards.wat, which is what the tests ahead
of a loop cost where they are not needed, and by ir_verify, which the runner
turns on: an access in vectors says whether its address is an element's or the
memory's (VMEM_ELEMS), and has to have that.

Not mutated: that I_ELEM_PTR takes a reference's colour off, which arm64 looks
past in every access and two references of a loop have alike; and what only
says from when something is worth it or is shorter, a call for VEC_LEAST_REFS,
sixteen bytes made of the elements for arr_fill, and warmc_array_copy's own way
for no elements."""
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
COPIED = '''    u64 v = dst[i];
    if (!(v & ST->gc_badmask)) continue;
    if (!gc_in_heap(v)) continue;
    u64 h = gc_heal_ptr(v);
    dst[i] = h;
    gc_mark_ref(h);
'''
ROOT = '''  if (strong && (v & ST->gc_badmask))
    gc_verify_fail("a root wears a colour compiled code would refuse", v);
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
 # ---- an access says that its address is an element's
 'elems_load': m('(c * G->nv + v) * VEC_BYTES, lane | what);\n          f->insts[raw', '(c * G->nv + v) * VEC_BYTES, lane);\n          f->insts[raw'),
 'elems_ways': m('VLDN_IMM2(lane, v, G->m) | what);', 'VLDN_IMM2(lane, v, G->m));'),
 'elems_store': m('      uint64_t what = lane | (G->arr != REF_NONE ? VMEM_ELEMS : 0);\n', '      uint64_t what = lane;\n'),
 'elems_kept': m('(c * G->nv + v) * VEC_BYTES, lane | (G->arr != REF_NONE ? VMEM_ELEMS : 0));', '(c * G->nv + v) * VEC_BYTES, lane);'),
 # ---- what stays where a condition does not hold
 'kept_again': m('        const bool have = !Q->store && Q->nv == G->nv;\n', '        const bool have = false;\n'),
 'kept_copy': m('          old[v] = have ? Q->loaded[c][v]\n', '          old[v] = have ? Q->loaded[0][v]\n'),
 'kept_ways': m('        if (G->m > 1 && !have) {\n', '        if (G->m > 1) {\n'),
 'elems_trap': m('memsz[g] == REF_NONE && G->arr == REF_NONE ? IRF_TRAPS : 0;', 'memsz[g] == REF_NONE ? IRF_TRAPS : 0;'),
 # ---- arrays that may be none
 'null_never': m('  if (nnul) {\n    vfirst = ir_new_block(f);', '  if (0) {\n    vfirst = ir_new_block(f);'),
 'null_other_way': m('    ir_add_edge(f, vfirst, hb, entry_args, np);\n    ir_add_edge(f, vfirst, vcount, NULL, 0);\n',
                     '    ir_add_edge(f, vfirst, vcount, NULL, 0);\n    ir_add_edge(f, vfirst, hb, entry_args, np);\n'),
 'null_known': m('if (a == REF_NONE || gc_nonnull_at(f, a, pre, f->blocks[pre].ninsts)) continue;', 'if (a == REF_NONE) continue;'),
 'null_twice': m('      if (nul[k] == a) a = REF_NONE;\n', '      (void)k;\n'),
 'null_groups': m('      a = ctx.grp[i].arr;\n', '      a = REF_NONE;\n'),
 # ---- an array only a condition uses
 'cond_end': m('ok = v_both(f, vguard, ok, vemit(f, vguard, I_LEU, VT_I32, end, len, 0, 0));\n      }', 'ok = v_both(f, vguard, ok, vemit(f, vguard, I_LEU, VT_I32, low, len, 0, 0));\n      }'),
 'cond_down': m('          ok = v_both(f, vguard, ok, vemit(f, vguard, I_LEU, VT_I32, n, end, 0, 0));\n', '          (void)n;\n'),
 # ---- what a vector store to an array does
 'effect_loop': m('          if (f->insts[v].imm2 & VMEM_ELEMS) { lf->gc_array_clobber = true; break; }\n', '          if (f->insts[v].imm2 & VMEM_ELEMS) break;\n'),
 'effect_reads': m('  return in->op == I_ARRAY_OP || (in->op == I_VSTORE && (in->imm2 & VMEM_ELEMS));\n', '  return in->op == I_ARRAY_OP;\n'),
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
 'refs_near': m('    f->blocks[vguard].cold = f->blocks[vbody].cold = f->blocks[vexit].cold = true;\n', ''),
 'refs_null_made': m('      if (gc_is_null_const(f, v))\n        v = ir_emit(f, vbody,', '      if (0)\n        v = ir_emit(f, vbody,'),
 # ---- the runtime's own loops
 'move_up': r('  if (d < s) {\n    for (; n >= 8; d += 8, s += 8, n -= 8)', '  if (d > s) {\n    for (; n >= 8; d += 8, s += 8, n -= 8)'),
 'move_apart': r('    while (n >= 8) { n -= 8; REF8(RD, s + n); REF8(WR, d + n); }\n', '    while (n >= 8) { n -= 8; REF4(RD, s + n); REF4(WR, d + n); REF4(RD, s + n + 4); REF4(WR, d + n + 4); }\n'),
 'move_rest': r('  if (n >= 4) {\n    REF4(RD, s);', '  if (0) {\n    REF4(RD, s);'),
 'move_seven': r('RD(c, s + n - 4); RD(e, s + n - 2);\n', 'RD(c, s + 2); RD(e, s + 2);\n'),
 'move_three': r('    RD(a, s); RD(b, s + n - 2);\n', '    RD(a, s); RD(b, s);\n'),
 'move_one': r('  } else if (n) {\n    __atomic_store_n(d, *s, __ATOMIC_RELAXED);\n', '  } else if (0) {\n    __atomic_store_n(d, *s, __ATOMIC_RELAXED);\n'),
 # ---- what the collector is shown of references moved while it marks
 'move_seen': r('    ref_move(dw, sw, n);\n    gc_mark_copied(dw, n);\n', '    ref_move(dw, sw, n);\n'),
 'table_seen': r('gc_mark_copied((u64 *)&D->entries[dst], n);', '(void)n;'),
 'seen_always': r('  if (ST->gc_phase == GCPH_MARK) gc_mark_copied_now(dst, n);\n', '  gc_mark_copied_now(dst, n);\n'),
 'seen_one': r('  for (u64 i = 0; i < n; i++) {\n' + COPIED, '  for (u64 i = 0; i < 1; i++) {\n' + COPIED),
 'seen_all': r(COPIED, COPIED.replace('    if (!(v & ST->gc_badmask)) continue;\n', '')),
 'seen_outside': r(COPIED, COPIED.replace('    if (!gc_in_heap(v)) continue;\n', '')),
 'seen_unhealed': r(COPIED, COPIED.replace('gc_heal_ptr(v)', 'GC_ADDR(v) | ST->gc_good')),
 'seen_not_kept': r(COPIED, COPIED.replace('    dst[i] = h;\n', '')),
 'seen_unmarked': r(COPIED, COPIED.replace('    gc_mark_ref(h);\n', '')),
 # ---- a reference of the host's
 'host_load': r('  if (!gc_in_heap(ref)) return ref;\n', ''),
 'host_root': r('  u64 off = GC_ADDR(v) - (u64)(uptr)ST->gc_base;\n  if (off >= ST->gc_heap_bytes) return;\n' + ROOT, ROOT + '  u64 off = GC_ADDR(v) - (u64)(uptr)ST->gc_base;\n  if (off >= ST->gc_heap_bytes) return;\n'),
 # ---- the runtime's own fill
 'fill_8': r('  if (width == 1) w[0] = (u8)lo * 0x0101010101010101ull;\n', ''),
 'fill_16': r('  if (width == 2) w[0] = (u16)lo * 0x0001000100010001ull;\n', ''),
 'fill_32': r('  if (width == 4) w[0] = (u32)lo * 0x0000000100000001ull;\n', ''),
 'fill_both': r('  if (width < 16) w[1] = w[0];\n', ''),
 'fill_wide': r('  if (width < 16) w[1] = w[0];\n', '  w[1] = w[0];\n'),
 'fill_rest': r('  for (; left; at += width, left -= width) arr_store(at, width, lo, hi);\n', ''),
 'fill_from': r('  arr_fill(arr_data(ti, a) + (u64)idx * ti->body_size, ti->body_size, n, lo, hi);\n', '  arr_fill(arr_data(ti, a), ti->body_size, n, lo, hi);\n'),
}
EQUIVALENT = {
 'null_twice': "one array's test for none said twice is one again behind the vectoriser (pass_cse, x | x): the same code, in other registers at most",
 'effect_loop': 'only vectorize_one makes such a store, which runs behind both pass_licm, and a body is inlined as it was built',
 'seen_all': 'one in the colour of the mark has been shown to the collector or is to an object made since, which it takes for alive: the same work once more',
}
TARGETS = ['build/warmc', 'build/warmrt-macos.a']
SOURCES = ['src', 'rt']
OWN = ['rt', 'warmrt-macos.a', 'testrun']
SUITES = (('optcases', ['python3', 'test/run_optcases.py', 'vec_arrays', 'ref_moves', 'rot_shared', 'vec_guards', 'moves_marked', 'host_refs'], {}),
          ('gc', ['./test/run_gc.sh'], {'WARMC_FLAGS': '-O2', 'GC_PAUSE_CHECK': '0'}))
