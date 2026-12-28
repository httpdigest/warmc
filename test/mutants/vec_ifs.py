"""Vectorised loops that keep a value with an if (opt.c v_shape, its vsh_*),
and the reductions and conditions that vectorize_one knows for them: sums of
several terms, differences, values narrower and wider than the elements,
conditions made of others, compares in a lane narrower than their type
(v_mask, v_range_test, v_guard_fits).  Killed by test/cases_opt/vec_ifs.wat's
answers, its count of vectorised loops and the instructions of a few, by
those of ifc_bits.wat, whose loops keep their outermost ifs, and by
vec_ifs_undo.wat, whose loops get their own shape back.

What v_loop tells of the blocks changed is checked by WARMC_VERIFY_GATES
(test/run_same.py), not here."""
O = 'src/opt.c'
def m(old, new): return (O, [(old, new)])
RANGE = '  return by > -2 * all && by < 2 * all && lo + by >= (int64_t)m - all && hi + by < all;\n'
SETS = 'while (s < sets && (got[s * k + (uint32_t)l] || (held[s] && redless[nred][s] != tless[t]))) s++;'
LIVE = '  bool skip = v_exit_live(f, inloop, latch, xsucc, back_args, np, past, &rd, xneed);\n'
UNDO_INSTS = '''  if (undo) {
    for (uint32_t i = S->nins; i-- > 0;) f->insts[S->ins[i].v] = S->ins[i].was;
    for (uint32_t i = 0; i < S->nmade; i++) ir_make_nop(&f->insts[S->made[i]]);
  }
'''
M = {
 # ---- a condition, and what is made of its mask
 'mask_not': m('in->op != I_VNOT && in->op != I_VAND && in->op != I_VOR &&', 'in->op != I_VAND && in->op != I_VOR &&'),
 'mask_and': m('in->op != I_VNOT && in->op != I_VAND && in->op != I_VOR &&', 'in->op != I_VNOT && in->op != I_VOR &&'),
 'mask_one_side': m('    if (!v_is_mask(f, ir_args(f, v)[j], depth - 1)) return false;\n  return true;', '    if (v_is_mask(f, ir_args(f, v)[j], depth - 1)) return true;\n  return false;'),
 'truth_any': m("  if (depth <= 0 || (in->op != I_AND && in->op != I_OR) || in->nargs != 2) return false;\n  const Ref *a = ir_args(f, v);\n  return v_truth(",
                "  if (depth <= 0 || in->nargs != 2) return false;\n  const Ref *a = ir_args(f, v);\n  return v_truth("),
 'truth_one': m('  return v_truth(f, a[0], depth - 1) && v_truth(f, a[1], depth - 1);\n', '  return v_truth(f, a[0], depth - 1) || v_truth(f, a[1], depth - 1);\n'),
 'choose_zero': m('  if (yi->op == I_VSPLAT && is_const(f, ir_args(f, y)[0], &k) && !k)\n', '  if (yi->op == I_VSPLAT && is_const(f, ir_args(f, y)[0], &k))\n'),
 'choose_zero_not': m('  if (xi->op == I_VSPLAT && is_const(f, ir_args(f, x)[0], &k) && !k)\n', '  if (xi->op == I_VSPLAT && is_const(f, ir_args(f, x)[0], &k))\n'),
 'choose_and': m('    return vemit(f, c->vbody, I_VAND, VT_V128, mask, x, 0, c->lane);\n  if (xi', '    return vemit3(f, c->vbody, I_VSEL, VT_V128, mask, x, y, 0, c->lane);\n  if (xi'),
 'choose_bic': m('    return vemit(f, c->vbody, I_VANDNOT, VT_V128, y, mask, 0, c->lane);\n', '    return vemit3(f, c->vbody, I_VSEL, VT_V128, mask, x, y, 0, c->lane);\n'),
 'made_other': m('    made = ij->op == op0 && depth > 0;\n', '    made = depth > 0;\n'),
 'made_values': m('      made = v_truth(f, ir_args(f, tuple[j])[s], VEC_DEPTH);\n', '      made = true;\n'),
 'or_as_and': m('      if (op0 != I_AND) no[s] = !no[s];\n', ''),
 'or_swap': m('    *swap_arms = (no[0] && no[1]) != (op0 == I_OR);\n', '    *swap_arms = no[0] && no[1];\n'),
 'and_swap': m('    *swap_arms = (no[0] && no[1]) != (op0 == I_OR);\n', '    *swap_arms = op0 == I_OR;\n'),
 'both_not': m('vemit(f, c->vbody, no[0] ? I_VOR : I_VAND, VT_V128, m[0], m[1], 0, c->lane);', 'vemit(f, c->vbody, I_VAND, VT_V128, m[0], m[1], 0, c->lane);'),
 'one_not': m('m[no[0] ? 1 : 0], m[no[0] ? 0 : 1], 0, c->lane);', 'm[0], m[1], 0, c->lane);'),
 'eqz_as_is': m('    if (op0 == I_EQZ) { *swap_arms = no[0]; return m[0]; }\n', '    if (op0 == I_EQZ) { *swap_arms = !no[0]; return m[0]; }\n'),
 'zero_holds': m('    *swap_arms = op0 != I_EQZ;\n', '    *swap_arms = op0 == I_EQZ;\n'),
 'zero_mixed': m('    if (zero ? (ij->op == I_EQZ) != (op0 == I_EQZ)\n', '    if (zero ? false\n'),
 # ---- each value and each mask built once for all that read it
 'made_mask': m('  if (m) { *swap_arms = m->swap; return m->val; }\n', ''),
 'made_mask_swap': m('  if (m) { *swap_arms = m->swap; return m->val; }\n', '  if (m) { *swap_arms = false; return m->val; }\n'),
 'made_mask_number': m('    if (m->n == k && m->st == st && m->kind == kind &&\n', '    if (m->n == k && m->st == st &&\n'),
 'made_low': m('  const VMemo *made = v_made(c, tuple, k, 1, VMADE_LOW);\n  if (made) return made->val;\n', ''),
 'made_low_values': m('  if (out != REF_NONE) v_make(c, tuple, k, 1, out, VMADE_LOW, false);\n', '  if (out != REF_NONE) v_make(c, tuple, k, 1, out, VMADE_VALUES, false);\n'),
 'made_width': m('        (m->half == c->half ||\n', '        (true ||\n'),
 'made_width_still': m('k * c->width <= VEC_BYTES &&\n          c->f->insts[m->val].block == c->vguard)) &&\n', 'k * c->width <= VEC_BYTES)) &&\n'),
 'made_many': m('  if (c->nmemo == c->cap_memo) {\n', '  if (c->nmemo == 128) return;\n  if (c->nmemo == c->cap_memo) {\n'),
 # ---- a compare in a lane narrower than its type
 'range_opposite': m('in->op != I_LTU && in->op != I_GEU && in->op != I_LEU && in->op != I_GTU) return false;\n  uint64_t m, c;',
                     'in->op != I_LTU && in->op != I_GEU) return false;\n  uint64_t m, c;'),
 'range_signed': m('in->op != I_LTU && in->op != I_GEU && in->op != I_LEU && in->op != I_GTU) return false;\n  uint64_t m, c;',
                   'in->op != I_LTU && in->op != I_GEU && in->op != I_LEU && in->op != I_GTU && in->op != I_LTS) return false;\n  uint64_t m, c;'),
 'range_minus': m('  if (s->op == I_SUB) c = 0 - c;\n', ''),
 'range_less': m('  if (in->op == I_LEU || in->op == I_GTU) m++;\n', ''),
 'range_value': m('  if (!u && !v_fits_lane_signed(f, x, lane)) return false;\n', ''),
 'range_low': m(RANGE, RANGE.replace('lo + by >= (int64_t)m - all', 'lo + by >= (int64_t)m - all - 1')),
 'range_low_near': m(RANGE, RANGE.replace('lo + by >= (int64_t)m - all', 'lo + by > (int64_t)m - all')),
 'range_high': m(RANGE, RANGE.replace(' && hi + by < all', '')),
 'range_high_near': m(RANGE, RANGE.replace('hi + by < all', 'hi + by < all - 1')),
 'range_whole': m('  if (m >= (uint64_t)all) return false;\n', '  if (m > (uint64_t)all) return false;\n'),
 'range_most': m('  if (m >= (uint64_t)all) return false;\n', '  if (m + 1 >= (uint64_t)all) return false;\n'),
 'range_from': m('  const int64_t lo = u ? 0 : -all / 2,', '  const int64_t lo = 0,'),
 'range_asked': m('      if (!range && !us && !sg) {\n', '      if (!us && !sg) {\n'),
 'limit_unasked': m('''              !(sg ? v_fits_lane_signed(f, lim[s], ml) : v_fits_lane(f, lim[s], ml)))
            v_guard_fits(''', '''              !(sg ? v_fits_lane_signed(f, lim[s], ml) : v_fits_lane(f, lim[s], ml)) && 0)
            v_guard_fits('''),
 'limit_lane': m('if (c->fit[i].v == v && c->fit[i].lane == lane && c->fit[i].sg == sg) return;', 'if (c->fit[i].v == v && c->fit[i].sg == sg) return;'),
 'limit_kind': m('        sg = sgg;\n', '        sg = !ug;\n'),
 'limit_changes': m('          if (o != all || c->inloop[f->insts[o].block] || f->insts[o].op == I_CONST) all = REF_NONE;\n',
                    '          if (o != all || f->insts[o].op == I_CONST) all = REF_NONE;\n'),
 'limit_again': m('    if (c->fit[i].v == v && c->fit[i].lane == lane && c->fit[i].sg == sg) return;\n', '    if (c->fit[i].lane == lane && c->fit[i].sg == sg) return;\n'),
 'limit_lane': m('    if (c->fit[i].v == v && c->fit[i].lane == lane && c->fit[i].sg == sg) return;\n', '    if (c->fit[i].v == v && c->fit[i].sg == sg) return;\n'),
 'limit_signs': m('  if (sg)\n    v = vemit(f, c->vguard, I_ADD, t, v,', '  if (0)\n    v = vemit(f, c->vguard, I_ADD, t, v,'),
 'limit_top': m('ir_emit(f, c->vguard, I_CONST, t, NULL, 0, 1ull << bits, 0), 0, 0));\n}', 'ir_emit(f, c->vguard, I_CONST, t, NULL, 0, 2ull << bits, 0), 0, 0));\n}'),
 # ---- values that differ from lane to lane
 'halves_alike': m('    const bool part = c->half >= 0 && k > lanes;\n', '    const bool part = false;\n'),
 'halves_shared': m('(m->half >= 0 && c->half >= 0 && k * c->width <= VEC_BYTES &&\n', '(m->half >= 0 && c->half >= 0 &&\n'),
 'still_order': m('    for (uint32_t j = 0; j * 2 < k; j++) sub[j] = tuple[j * 2 + p];\n    half[p] = v_still(', '    for (uint32_t j = 0; j * 2 < k; j++) sub[j] = tuple[j * 2 + 1 - p];\n    half[p] = v_still('),
 'still_bits': m('    bits[l * c->width / 8] |= v << (l * c->width % 8 * 8);\n', '    bits[l * c->width / 8] |= v;\n'),
 'still_over': m('    if (!(all = is_const(f, tuple[l % k], &v))) break;\n', '    if (!(all = is_const(f, tuple[l < k ? l : 0], &v))) break;\n'),
 'lane_of_merge': m('  const VSel *sv = in->op == I_PARAM ? v_sel_of(c, v) : NULL;\n  if (sv) {\n    const Ref of[3]', '  const VSel *sv = NULL;\n  if (sv) {\n    const Ref of[3]'),
 # ---- a term's sign in a wider sum
 'sign_first': m('    if (x >= 0 && y >= 0) return x == 2 ? y : y == 2 || x == y ? x : -1;\n', '    if (x >= 0 && y >= 0) return x;\n'),
 'sign_disagree': m('        else if (s_ != 2 && s_ != sg) VREJ("widening terms disagree about sign"); } while (0)', '        } while (0)'),
 'sign_own': m('            if (own == 1 && !ext) VREJ("widening extend disagrees with its value");\n', ''),
 'sign_word': m('            V_SIGN(ir_known_bits(f, nx, KB_DEPTH) >> 31 ? ext : 2);\n', '            V_SIGN(2);\n'),
 'sign_load': m('    return (in->imm2 & MEMF_SIGNED) != 0;\n  const VSel *sv', '    return 0;\n  const VSel *sv'),
 # ---- reductions
 'idle_any': m('        if (a[j] == par && !v_idle(f, bl, nbl, body[i], VEC_DEPTH)) seen++;\n', '        if (a[j] == par) seen++;\n'),
 'idle_never': m('  if (v_is_store(f->insts[v].op) || depth <= 0) return false;\n  bool idle = true;\n', '  return true;\n  bool idle = true;\n'),
 'combine_least': m('  return vemit3(f, b, I_VSEL, VT_V128, m, mn ? x : y, mn ? y : x, 0, lane);\n', '  return vemit3(f, b, I_VSEL, VT_V128, m, y, x, 0, lane);\n'),
 'combine_signed': m('vemit(f, b, I_VCMP, VT_V128, y, x, sg ? I_GTS : I_GTU, lane);\n', 'vemit(f, b, I_VCMP, VT_V128, y, x, I_GTS, lane);\n'),
 'less_as_more': m('                  acc = vemit(f, vb, less ? I_VADD : I_VSUB, VT_V128, acc, cm, 0, redlane[r]);\n'.replace('                  acc', '              acc'), '              acc = vemit(f, vb, I_VSUB, VT_V128, acc, cm, 0, redlane[r]);\n'),
 'less_added': m('acc = v_combine(f, vb, less ? I_VSUB : vop, acc,', 'acc = v_combine(f, vb, vop, acc,'),
 'less_wide_added': m('acc = vemit(f, vb, less ? I_VSUB : I_VADD, VT_V128, acc, cur, 0,', 'acc = vemit(f, vb, I_VADD, VT_V128, acc, cur, 0,'),
 'less_from_term': m('      else if (reach[y] && !less) { next = y; term = x; }\n', '      else if (reach[y]) { next = y; term = x; }\n'),
 'sets_mixed': m(SETS, SETS.replace(' || (held[s] && redless[nred][s] != tless[t])', '')),
 'narrow_unsigned': m('                    ? !rednarrow[r] || redsigned[r] ? redop[r]\n', '                    ? 1 ? redop[r]\n'),
 'narrow_from': m('      idv = redvop[r] == I_VSMAX ? top : redvop[r] == I_VSMIN ? top - 1\n', '      idv = redvop[r] == I_VSMAX ? 0 : redvop[r] == I_VSMIN ? top - 1\n'),
 'narrow_from_least': m('redvop[r] == I_VSMIN ? top - 1\n', 'redvop[r] == I_VSMIN ? 0\n'),
 'narrow_from_unsigned': m('          : redvop[r] == I_VUMIN ? 2 * top - 1 : 0;\n', '          : redvop[r] == I_VUMIN ? top - 1 : 0;\n'),
 'narrow_sign': m('        if (redsigned[ri] && width < 4)\n', '        if (0)\n'),
 'narrow_wide': m('vemit(f, vexit, redsigned[ri] ? I_EXTENDS : I_EXTENDU, VT_I64, red,', 'vemit(f, vexit, I_EXTENDU, VT_I64, red,'),
 'place_best_order': m('        const bool inorder = sets == 1 && (uint32_t)l == k - 1 - t;\n', '        const bool inorder = sets == 1;\n'),
 'place_order': m('      if (hl != nt - 1 - t) VREJ("index reduction order");\n', ''),
 'narrow_place': m('        if (!v_is_minmax_op(redop[rr]) || rednarrow[rr]) continue;\n', '        if (!v_is_minmax_op(redop[rr])) continue;\n'),
 'best_one_lane': m('      for (uint32_t l = 0; l < 2; l++)\n        best = v_scalar_minmax(', '      for (uint32_t l = 0; l < 1; l++)\n        best = v_scalar_minmax('),
 'low_not': m('      if (not) m = vemit(f, c->vbody, I_VNOT, VT_V128, m, REF_NONE, 0, VLANE_I64);\n', ''),
 'low_sides': m('v_build_low(c, side[not ? 1 - s : s], k, depth - 1);', 'v_build_low(c, side[s], k, depth - 1);'),
 # ---- the loop said without its ifs
 'way_long': m('#define VSH_CHAIN 4 ', '#define VSH_CHAIN 2 '),
 'link_from_term': m('  if (r0 == r1 || (*neg && !r0)) return REF_NONE;\n', '  if (r0 == r1) return REF_NONE;\n'),
 'link_both': m('  if (r0 == r1 || (*neg && !r0)) return REF_NONE;\n', '  if ((!r0 && !r1) || (*neg && !r0)) return REF_NONE;\n'),
 'way_ops': m('    if (next == REF_NONE || (w->op != I_NOP && op != w->op)) return;\n', '    if (next == REF_NONE) return;\n'),
 'way_if': m('      if (vsh_merge(S, at) != REF_NONE) next = vsh_link(', '      if (0) next = vsh_link('),
 'way_asked_again': m(' && S->reach[at] != VSH_VAIN) {\n', ') {\n'),
 'terms_sign': m('    if (turn && w->neg[i])\n', '    if (0)\n'),
 'terms_last': m('    s = s == REF_NONE ? x : vsh_make(S, b, at, op, t, s, x, REF_NONE, 0);\n', '    s = x;\n'),
 'none_and': m('  uint64_t id = op == I_AND ? (w32 ? 0xffffffffu : ~0ull)\n', '  uint64_t id = 0 ? 0\n'),
 'holds_not': m('  if (!not) return c;\n  if (op == I_NOP) return REF_NONE;\n', '  return c;\n'),
 'holds_opposite': m('case I_LTS: op = I_GES; break;   case I_GES: op = I_LTS; break;\n    case I_LEU:', 'case I_LTS: op = I_GTS; break;   case I_GES: op = I_LTS; break;\n    case I_LEU:'),
 'merge_ops': m('  if (nx && ny && wx.op != wy.op) return REF_NONE;\n', ''),
 'merge_one_y': m('  bool y1 = ny == 1 && !nx && is_const(f, wy.term[0], &one) && one == 1;\n', '  bool y1 = 0;\n'),
 'merge_one_of': m('  bool x1 = nx == 1 && !ny && is_const(', '  bool x1 = nx == 1 && is_const('),
 'merge_count_op': m('  Ref m = op == I_ADD && (x1 || y1) ? vsh_holds(', '  Ref m = (x1 || y1) ? vsh_holds('),
 'merge_less': m('  for (uint32_t i = 0; i < ny; i++) less = less && wy.neg[i];\n', ''),
 'merge_ext': m('      if (ext) {\n        x = x0 ?', '      ext = 0;\n      if (ext) {\n        x = x0 ?'),
 'merge_ext_sign': m('(xe && (y0 || (ye && oy == ox)))', '(xe && (y0 || ye))'),
 'merge_param_kept': m('      J->nparams--; ex->nargs--; ey->nargs--;\n', ''),
 'select_effects': m('      if (!ir_is_pure(&f->insts[W->insts[i]])) return false;\n', '      ;\n'),
 'select_outer': m('(x != y && ir_dom_range(f, b, latch))) return false;\n', '0) return false;\n'),
 'select_join': m('  if (J->term != T_JUMP || !S->inloop[on] || on == S->hb) return true;\n', '  if (1) return true;\n'),
 'select_first': m('  for (uint32_t i = S->n; i-- > 0;) vsh_select(S, S->set[i], latch);\n', '  for (uint32_t i = 0; i < S->n; i++) vsh_select(S, S->set[i], latch);\n'),
 'undone': m('  vsh_done(&S, shaped && !got);\n', '  vsh_done(&S, false);\n'),
 'moved_early': m(LIVE, LIVE + '  v_hoist_out_consts(f, inloop, &rd, pre);\n'),
 # (the instructions as they were behind the blocks, which say where each is)
 'undone_where': (O, [(UNDO_INSTS, ''), ('    xfree(K->kept);\n  }\n', '    xfree(K->kept);\n  }\n' + UNDO_INSTS)]),
 'undone_block': m('      for (uint32_t j = 0; j < K->ninsts; j++) f->insts[B->insts[j]].block = K->b;\n', ''),
 'undone_blocks': m('  return S->nblk != 0;\n', '  return S->nins != 0;\n'),
 # ---- what it costs a function of many loops
 'limits_asked_once': m('  if (S->nmade + 6 * VSH_CHAIN > VSH_INSTS || S->nins == VSH_INSTS) return REF_NONE;\n  IrOp op = nx', '  IrOp op = nx'),
}
TWICE = 'what is made twice is one again behind the vectoriser (pass_cse): the same code, in more time'
EQUIVALENT = {
 'made_mask': TWICE, 'made_low': TWICE, 'made_low_values': TWICE, 'made_many': TWICE,
 'limit_kind': 'where the other side is the lane\'s value signed and unsigned, a limit that is either does',
 'link_both': 'a sum of the carried value and itself is no reduction to vectorize_one, and the loop gets its own shape back',
}
SUITES = (('optcases', ['python3', 'test/run_optcases.py', 'vec_ifs', 'vec_ifs_undo', 'ifc_bits'], {}),)
