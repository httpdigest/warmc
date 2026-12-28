"""opt.c rotate_one where the way out of the loop goes where other ways do,
and where the header reads a length or a field: which tests are of the
loop's counters (rot_counter, rot_counted), which ways into the block past
the loop it takes, and the values handed on from each (esc, escs).  Killed
by the answers of test/cases_opt/rot_shared.wat and rot_counted.wat, their
counts of loops turned round and the IR verified as SSA.

Not mutated: how deep a test may be, 6, and how many values are handed on,
16, which are choices."""
O = 'src/opt.c'
def m(old, new): return (O, [(old, new)])
NEXT = '''      if (next != p && !((in->op == I_ADD || in->op == I_SUB) && ir_args(f, next)[0] == p &&
                         is_const(f, ir_args(f, next)[1], &c)))
        return false;
    }
'''
BEFORE = '  if (in->block != hb && owner[in->block] == ROT_NO_OWNER) return true;\n  if (in->op == I_PARAM) return in->block == hb && rot_counter'
PARAM = '  if (in->op == I_PARAM) return in->block == hb && rot_counter(f, hb, v);\n'
READS = '    bool reads = in->op == I_ARRAY_LEN || in->op == I_FIELD_GET;\n'
WAY = '''      if (owner[q] == NO_OWNER || f->blocks[q].term != T_BRIF ||
          !rot_counted(f, hb, owner, f->blocks[q].term_arg, 6) ||
          !rot_counted(f, hb, owner, h->term_arg, 6)) {
'''
HAVE = 'have |= esc[i] == esc[e] && escs[i] == owner[q];\n'
ADDED = '''      esc[nesc] = esc[e];
      escs[nesc++] = owner[q];
'''
PUSH = '        if (f->blocks[q].succs[s].target == tb) edge_push_arg_at(f, q, s, esc[e]);\n'
OPS = '''    case I_EQ: case I_NE: case I_LTU: case I_LTS: case I_GTU: case I_GTS:
    case I_LEU: case I_LES: case I_GEU: case I_GES: case I_EQZ:
    case I_AND: case I_OR: case I_ADD: case I_SUB: case I_MUL: case I_SHL:
    case I_WRAP: case I_EXTENDS: case I_EXTENDU: case I_ARRAY_LEN:
      break;
    default: return false;
'''
M = {
 # ---- a counter
 'counter_entry': m('    if (q->rpo < h->rpo) continue;\n    for (uint32_t s = 0; s < q->nsuccs; s++) {\n      if (q->succs[s].target != hb) continue;\n      Ref next',
                    '    for (uint32_t s = 0; s < q->nsuccs; s++) {\n      if (q->succs[s].target != hb) continue;\n      Ref next'),
 'counter_other_edge': m('      if (q->succs[s].target != hb) continue;\n      Ref next = q->succs[s].args[pi];\n', '      Ref next = q->succs[s].args[pi];\n'),
 'counter_kept': m(NEXT, NEXT.replace('next != p && ', '')),
 'counter_up': m(NEXT, NEXT.replace('(in->op == I_ADD || in->op == I_SUB)', 'in->op == I_SUB')),
 'counter_down': m(NEXT, NEXT.replace('(in->op == I_ADD || in->op == I_SUB)', 'in->op == I_ADD')),
 'counter_other': m(NEXT, NEXT.replace('ir_args(f, next)[0] == p &&\n', '\n')),
 'counter_by_any': m(NEXT, NEXT.replace(' &&\n                         is_const(f, ir_args(f, next)[1], &c)', '').replace('      if (next', '      (void)c;\n      if (next')),
 'counter_first_way': m(NEXT + '  }\n  return true;\n', NEXT + '    return true;\n  }\n  return true;\n'),
 'counter_not_its': m('  if (pi < 0) return false;\n  for (uint32_t k = 0; k < h->npreds; k++) {\n    const Block *q', '  if (pi < 0) return true;\n  for (uint32_t k = 0; k < h->npreds; k++) {\n    const Block *q'),
 # ---- a test of counters
 'const_not': m('  if (in->op == I_CONST) return true;\n' + BEFORE, BEFORE),
 'before_not': m(BEFORE, '  if (in->op == I_PARAM) return in->block == hb && rot_counter'),
 'header_as_before': m(BEFORE, BEFORE.replace('in->block != hb && ', '')),
 'body_as_before': m(BEFORE, BEFORE.replace(' && owner[in->block] == ROT_NO_OWNER', '')),
 'param_any': m(PARAM, '  if (in->op == I_PARAM) return true;\n'),
 'param_header': m(PARAM, '  if (in->op == I_PARAM) return in->block == hb;\n'),
 'param_block': m(PARAM, '  if (in->op == I_PARAM) return rot_counter(f, hb, v);\n'),
 'op_any': m(OPS, OPS.replace('default: return false', 'default: break')),
 'first_arg': m('  for (uint32_t i = 0; i < f->insts[v].nargs; i++)\n    if (!rot_counted(', '  for (uint32_t i = 0; i < 1; i++)\n    if (!rot_counted('),
 # ---- what the header may read
 'length_not': m(READS, READS.replace('in->op == I_ARRAY_LEN || ', '')),
 'field_not': m(READS, READS.replace(' || in->op == I_FIELD_GET', '')),
 # ---- the ways into the block past the loop
 'way_pad': m('    if (t->is_pad) { xfree(owner); RJ("successor is a landing pad"); }\n', ''),
 'way_header': m('      if (q == hb) continue;\n      if (owner[q] == NO_OWNER', '      if (owner[q] == NO_OWNER'),
 'way_unowned': m(WAY, WAY.replace('owner[q] == NO_OWNER || ', '')),
 'way_jump': m(WAY, WAY.replace('f->blocks[q].term != T_BRIF ||\n          !rot_counted(f, hb, owner, f->blocks[q].term_arg, 6)',
                                'f->blocks[q].term == T_BRTABLE ||\n          (f->blocks[q].term == T_BRIF && !rot_counted(f, hb, owner, f->blocks[q].term_arg, 6))')),
 'way_table': m(WAY, WAY.replace('f->blocks[q].term != T_BRIF', '(f->blocks[q].term != T_BRIF && f->blocks[q].term != T_BRTABLE)')),
 'way_search': m(WAY, WAY.replace('          !rot_counted(f, hb, owner, f->blocks[q].term_arg, 6) ||\n', '')),
 'way_from_search': m(WAY, WAY.replace(' ||\n          !rot_counted(f, hb, owner, h->term_arg, 6)', '')),
 # ---- the values handed on
 'have_never': m(HAVE, 'have |= 0;\n'),
 'have_any_side': m(HAVE, 'have |= esc[i] == esc[e];\n'),
 'have_any_value': m(HAVE, 'have |= escs[i] == owner[q];\n'),
 'cap_not': m('      if (nesc == rot_esc_cap()) { xfree(owner); RJ("too many values escape"); }\n', ''),
 'added_not': m(ADDED, ''),
 'added_side': m(ADDED, ADDED.replace('owner[q]', 'escs[e]')),
 'pushed_header': m(PUSH, PUSH.replace('.target == tb)', '.target == tb && q == hb)')),
 'pushed_others': m(PUSH, PUSH.replace('.target == tb)', '.target == tb && q != hb)')),
 'pushed_one_edge': m(PUSH, PUSH.replace(') edge_push_arg_at(f, q, s, esc[e]);', ') { edge_push_arg_at(f, q, s, esc[e]); break; }')),
 'pushed_twice': m('      while (f->blocks[tb].preds[j] != q) j++;\n      if (j < k) continue;\n', '      (void)j;\n'),
 # ---- the header's copy
 'copy_flags': m('    f->insts[vmap[src]].flags = fl;\n', '    (void)fl;\n'),
}
# what a test may be made of, each in its turn left out
for op in ('EQ NE LTU LTS GTU GTS LEU LES GEU GES EQZ AND OR ADD SUB MUL SHL '
           'WRAP EXTENDS EXTENDU ARRAY_LEN').split():
    M['op_' + op.lower()] = m(OPS, OPS.replace('case I_%s:' % op, '', 1))
EQUIVALENT = {
 'param_block': 'rot_counter says no to what is no param of the header',
 'way_pad': "only a call's way out leads to a pad, and a block that ends in one goes on by a jump",
 'copy_flags': "what has a flag is a call, or a vector loop's load, and no header turned round holds either: no loop runs in vectors yet",
}
SUITES = (('optcases', ['python3', 'test/run_optcases.py', 'rot_shared', 'rot_counted'], {}),)
