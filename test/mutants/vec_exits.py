"""Vector loops with tests in them that leave the loop, a[i]'s bounds check
or a second end (opt.c v_exit_tests, v_first, v_test_rounds,
guard_trip_count's limits, v_past, vectorize_one's guard and leftover), and
the rotation of a loop whose way out goes where other ways do (rotate_one):
which tests can be counted, how many rounds each lets pass, what is read past
the loop, and which arrays may be null; and which loops are turned round for it
(rot_counted).  Killed by test/cases_opt/vec_exits.wat's answers and its count
of vectorised loops, and by rot_shared.wat's of rotated ones."""
O = 'src/opt.c'
def m(old, new): return (O, [(old, new)])
SAME = '''        if (o->rel == T.rel && o->base == T.base && o->cf == T.cf && o->of == T.of &&
            o->ivx == p && o->t == T.t && same_y)
'''
FIRST = '''    *ok = v_both(f, gb, *ok, vemit(f, gb, T->rel, VT_I32, e, y, 0, 0));
'''
ZERO = '''  bool zero = up && is_const(f, e, &ek) && ek == 0 &&
              (T->rel == I_LTU || (T->rel == I_LTS && T->arr != REF_NONE));
'''
M = {
 # ---- which tests are counted
 'eqz_as_is': m('ir_args(f, cond)[0], !stay, depth - 1, ts, n);', 'ir_args(f, cond)[0], stay, depth - 1, ts, n);'),
 'either': m('  if (in->op == (stay ? I_AND : I_OR) && in->nargs == 2)\n    return v_exit_tests(',
             '  if ((in->op == I_AND || in->op == I_OR) && in->nargs == 2)\n    return v_exit_tests('),
 'first_of_two': m('''stay, depth - 1, ts, n) &&
           v_exit_tests(f, inloop, C, ir_args(f, cond)[1], stay, depth - 1, ts, n);''', 'stay, depth - 1, ts, n);'),
 'one_side': m('  for (int side = 0; side < 2; side++) {\n    if (side) { Ref t', '  for (int side = 0; side < 1; side++) {\n    if (side) { Ref t'),
 'not_mirrored': m('Ref t = x; x = y; y = t; rel = v_mirror(rel); }\n    VTest T;', 'Ref t = x; x = y; y = t; }\n    VTest T;'),
 'step_down': m('C->add[p] ? C->step[p] : (uint64_t)0 - C->step[p]);\n      T.d', 'C->step[p]);\n      T.d'),
 'step_any': m('      if (!a || a > (1u << 20) || (a & (a - 1))) return false;\n', '      if (!a || a > (1u << 20)) return false;\n'),
 'same_rel': m(SAME, SAME.replace('o->rel == T.rel && ', '')),
 'same_base': m(SAME, SAME.replace('o->base == T.base && ', '')),
 'same_cf': m(SAME, SAME.replace('o->cf == T.cf && ', '')),
 'same_of': m(SAME, SAME.replace(' && o->of == T.of', '')),
 'same_y': m(SAME, SAME.replace(' && same_y', '')),
 'made_inside': m('''      case I_ARRAY_LEN:
        if (inloop[f->insts[ir_args(f, body[i])[0]].block]) VREJ("array made in the loop");
''', '''      case I_ARRAY_LEN:
'''),
 # ---- a side in the first round
 'first_const': m('    of = (of + cf * p0v) & mask;\n', '    of = (of + p0v) & mask;\n'),
 'first_times': m('    if (cf != 1)\n      a0 = vemit(f, gb, I_MUL,', '    if (0)\n      a0 = vemit(f, gb, I_MUL,'),
 'first_base': m('    a0 = a0 == REF_NONE ? base : vemit(f, gb, I_ADD, t, a0, base, 0, 0);\n', '    a0 = a0 == REF_NONE ? base : a0;\n'),
 'first_off': m('  if (of || a0 == REF_NONE) {\n    Ref dc', '  if (a0 == REF_NONE) {\n    Ref dc'),
 # ---- the rounds a test lets pass
 'first_untested': m('  if (!ne && !zero)\n' + FIRST, '  if (0)\n' + FIRST),
 'zero_down': m(ZERO, ZERO.replace('up && is_const', 'is_const')),
 'zero_not': m(ZERO, ZERO.replace(' && ek == 0', '')),
 'zero_signed': m(ZERO, ZERO.replace('(T->rel == I_LTS && T->arr != REF_NONE)', 'T->rel == I_LTS')),
 'toward_all': m('  bool toward = ne || above != up;', '  bool toward = true;'),
 'walks_all': m('    if (walks && sgn) return REF_NONE;\n', '    if (sgn) return REF_NONE;\n'),
 'end_sign': m('(up ? (sgn ? smin - 1 : ~0ull) : (sgn ? smin : 0)) & mask', '(up ? ~0ull : 0) & mask'),
 'backwards': m('  Ref room = vemit(f, gb, I_SUB, t, up ? y : e, up ? e : y, 0, 0);\n', '  Ref room = vemit(f, gb, I_SUB, t, y, e, 0, 0);\n'),
 'steps_of_one': m('  if (D > 1) room = vemit(f, gb, I_SHRU, t, room, lg, 0, 0);\n', '  (void)lg;\n'),
 # ---- the guard
 'limit_none': m('    lim[nlim++] = n;\n', '    (void)n;\n'),
 'limit_most': m('vemit(f, gb, I_LTU, VT_I32, lim[i], M, 0, 0), 0, 0);\n  Ref ush', 'vemit(f, gb, I_GTU, VT_I32, lim[i], M, 0, 0), 0, 0);\n  Ref ush'),
 'limit_signed': m('      n = vemit(f, vguard, I_EXTENDU, VT_I64, n, REF_NONE, 0, 0);\n    } else if (t->t', '      n = vemit(f, vguard, I_EXTENDS, VT_I64, n, REF_NONE, 0, 0);\n    } else if (t->t'),
 'tests_unread': m('  if (okt != REF_NONE) ok = vemit(f, vguard, I_AND, VT_I32, ok, okt, 0, 0);\n', ''),
 'walks_any': m('    bool walks = t->ivx == tp && t->base == REF_NONE && t->cf == 1 && !t->of && t->t == ct &&\n',
                '    bool walks = t->ivx == tp &&\n'),
 'left_none': m('    if (U == 1 && !nlim) {\n', '    if (U == 1) {\n'),
 'left_few': m('      Ref left = nlim ? vemit(', '      Ref left = 0 ? vemit('),
 # ---- arrays that may be null
 'null_read': m('if (f->insts[r].op == I_ARRAY_LEN) a = ir_args(f, r)[0];', 'if (0) a = ir_args(f, r)[0];'),
 'null_one': m('      any = any == REF_NONE ? z : vemit(f, vfirst, I_OR, VT_I32, any, z, 0, 0);\n', '      any = z;\n'),
 # ---- what is read past the loop
 'past_all': m('p_ < (int)np && both)) ok = false;', 'p_ < (int)np && 0)) ok = false;'),
 'past_others': m('        v_past(f, inloop, f->blocks[bl[i]].succs[s].target, 2, past, work);\n', '        v_past(f, inloop, f->blocks[bl[i]].succs[s].target, 1, past, work);\n'),
 'past_near': m('      past[t] |= bit;\n      work[n++] = t;\n', '      past[t] |= bit;\n'),
 'past_rewrite': m('    if (!inloop[b] && !(past && !(past[b] & 1))) V_EACH_USE', '    if (!inloop[b]) V_EACH_USE'),
 # ---- a loop's blocks and its ways out
 'out_other': m('        xit[nxit++].stay = xin;\n', '        xit[nxit++].stay = !xin;\n'),
 'into_merge': m('        if (f->blocks[cur].nparams || f->blocks[cur].npreds != 1) VREJ("a test leads into a merge");\n', ''),
 # ---- the rotation
 'rot_one_way': m('''      esc[nesc] = esc[e];
      escs[nesc++] = owner[q];
''', ''),
 'rot_first_edge': m('        if (f->blocks[q].succs[s].target == tb) edge_push_arg_at(f, q, s, esc[e]);\n',
                     '        if (f->blocks[q].succs[s].target == tb) { edge_push_arg_at(f, q, s, esc[e]); break; }\n'),
 'rot_twice': m("      if (have) continue;\n      if (nesc == rot_esc_cap()) { xfree(owner);", "      if (nesc == rot_esc_cap()) { xfree(owner);"),
 # (which loops are turned)
 'rot_length': m('    bool reads = in->op == I_ARRAY_LEN || in->op == I_FIELD_GET;\n', '    bool reads = in->op == I_FIELD_GET;\n'),
 'rot_field': m('    bool reads = in->op == I_ARRAY_LEN || in->op == I_FIELD_GET;\n', '    bool reads = in->op == I_ARRAY_LEN;\n'),
 'rot_jump': m('owner[q] == NO_OWNER || f->blocks[q].term != T_BRIF ||', 'owner[q] == NO_OWNER ||'),
 'rot_cap': m('      if (nesc == rot_esc_cap()) { xfree(owner); RJ("too many values escape"); }\n', ''),
 'rot_outside': m('      if (owner[q] == NO_OWNER || f->blocks[q].term != T_BRIF ||', '      if (f->blocks[q].term != T_BRIF ||'),
 'rot_pad': m('    if (t->is_pad) { xfree(owner); RJ("successor is a landing pad"); }\n', ''),
 'rot_flags': m('    f->insts[vmap[src]].flags = fl;\n', '    (void)fl;\n'),
 'rot_search': m("          !rot_counted(f, hb, owner, f->blocks[q].term_arg, 6) ||\n", ''),
 'rot_header': m("          !rot_counted(f, hb, owner, h->term_arg, 6)) {\n", '          0) {\n'),
 'rot_any_param': m('  if (in->op == I_PARAM) return in->block == hb && rot_counter(f, hb, v);\n', '  if (in->op == I_PARAM) return true;\n'),
 'rot_header_param': m('  if (in->op == I_PARAM) return in->block == hb && rot_counter(f, hb, v);\n', '  if (in->op == I_PARAM) return in->block == hb;\n'),
 'rot_any_op': m('    default: return false;\n  }\n  for (uint32_t i = 0; i < f->insts[v].nargs; i++)\n    if (!rot_counted(', '    default: break;\n  }\n  for (uint32_t i = 0; i < f->insts[v].nargs; i++)\n    if (!rot_counted('),
 'rot_first_arg': m('  for (uint32_t i = 0; i < f->insts[v].nargs; i++)\n    if (!rot_counted(', '  for (uint32_t i = 0; i < 1; i++)\n    if (!rot_counted('),
 # ---- a test against a number there and then
 'soon': m('      if (n < (refs ? VEC_LEAST_REFS : (uint64_t)U)) VREJ("a test leaves before a vector is full");\n', ''),
 'soon_all': m('  return incl ? room / D + 1 : room / D + (room % D != 0);\n}', '  return 0;\n}'),
 'soon_first': m('    if (!(above ? a > b : a < b) && !(incl && a == b)) return 0;\n', '    if (!(above ? a > b : a < b)) return 0;\n'),
 'soon_away': m('    if (above == up) return ~0ull;\n', ''),
 # ---- the round count in a block of its own
 'count_unread': m('  f->blocks[vcount].term_arg = okcount;\n', '  f->blocks[vcount].term_arg = ir_emit(f, vcount, I_CONST, VT_I32, NULL, 0, 1, 0);\n'),
}
EQUIVALENT = {
 'limit_signed': 'only a loop of more than 2^31 rounds could tell',
 'rot_outside': 'both of a header\'s ways lead to such a block only round a cycle entered at two places, whose blocks take what it computes as parameters',
 'rot_pad': 'a block that branches two ways has no handler\'s way out, and only such a way leads to a pad',
 'rot_flags': 'only calls and the loads of vectors have flags, and no header that is turned holds one',
 'into_merge': 'what a test goes on to in the loop has other ways in only where a branch went round the test, and no arm holds one',
}
SUITES = (('optcases', ['python3', 'test/run_optcases.py', 'vec_exits', 'rot_shared', 'ref_moves', 'exit_defer', 'bce_version_merge'], {}),
          ('cases', ['./test/run_tests.sh'], {'WARMC_FLAGS': '-O2'}))
