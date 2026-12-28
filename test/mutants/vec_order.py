"""ir.c order_spliced: the ordering after a loop was vectorised, made from
the one before it and the blocks put ahead of the loop (opt.c
vectorize_one).  Killed by how many are made so in test/cases_opt/
vec_order.wat, or under WARMC_VERIFY_GATES=1, which makes a whole ordering
after each and compares every block's place, dominator, predecessors and
loop.

Not mutated: what the vectoriser makes sure of and order_spliced asks all
the same, falling back to a whole ordering -- one jump ahead of the loop,
one latch, which the loop is left from, the new blocks' ways out, a loop of
blocks that lie together in the order; the orderings that say they are not
whole (order_whole), as a pass ends with one that is; and the signature's
invalidation, which a graph that changed fails anyway."""
I, O = 'src/ir.c', 'src/opt.c'
def m(old, new): return (I, [(old, new)])
PRED = '      if (b->preds[p] < nb0 && b->preds[p] != pre) b->preds[m++] = b->preds[p];'
GONE = '    if (seen[f->order[at + i]]) continue;\n    b->reachable = false;\n'
OUT = '        if ((xb != UINT32_MAX && xb != t) || f->blocks[t].rpo < at) return false;'
BACK = '        f->nblocks = nb0; f->ninsts = ni0;\n        xfree(rd.v); xfree(past); xfree(ctx.memo);\n'
DONE = '  dom_intervals(f, ord_tmp(f));\n  f->ord_nblocks = nb;\n  f->order_sig_valid = false;'
M = {
 # when
 'off': m('  if (!g_order_light || !order_spliced(f, nb0, pre, loop, nl)) { ir_order(f); return; }', '  if (1) { ir_order(f); return; }'),
 'backward': m(OUT, OUT.replace(' || f->blocks[t].rpo < at', '')),
 'second_way': m(OUT, OUT.replace('(xb != UINT32_MAX && xb != t) || ', '')),
 'one_way_only': m(OUT, OUT.replace(' && xb != t', '')),
 # a loop that has lost blocks
 'as_many': m('  while (at + was < n && f->loop_head[f->order[at + was]] == hb) was++;\n', '  was = nl;\n'),
 'stay_there': m(GONE, GONE.replace('seen[f->order[at + i]]', 'true')),
 'ways_as_were': m('      if (t != hb && t != xb) OS_PRED(t, own[i]);\n', '      if (false) OS_PRED(t, own[i]);\n'),
 'ways_twice': m('    if (loop[i] != hb) f->blocks[loop[i]].npreds = 0;\n', ''),
 'ways_by_number': m('    for (; k && own[k - 1] > loop[i]; k--) own[k] = own[k - 1];\n', ''),
 # a loop refused when its body was made (vectorize_one)
 'refused_left': (O, [(BACK + '        VREJ_OP2(', BACK.split('\n', 1)[1] + '        VREJ_OP2(')]),
 'refused_store_left': (O, [(BACK + '        VREJ("conditional store");', BACK.split('\n', 1)[1] + '        VREJ("conditional store");')]),
 # what the new blocks are given
 'depth_self': m('    b->loop_depth = pb->loop_depth + self;', '    b->loop_depth = pb->loop_depth;'),
 'depth_around': m('    b->loop_depth = pb->loop_depth + self;', '    b->loop_depth = self;'),
 'head_self': m('    f->loop_head[z] = self ? z : f->loop_head[pre];', '    f->loop_head[z] = f->loop_head[pre];'),
 'head_around': m('    f->loop_head[z] = self ? z : f->loop_head[pre];', '    f->loop_head[z] = z;'),
 'diverges': m('    b->diverges = f->blocks[hb].diverges;', '    b->diverges = false;'),
 # the order
 'as_made': m('f->order[at + i] = post[nr - 1 - i];', 'f->order[at + i] = post[i];'),
 'behind': m('  memmove(&f->order[at + nr], &f->order[at + was], (size_t)(n - at - was) * sizeof(uint32_t));\n', ''),
 'numbers': m('  for (uint32_t i = at; i < n; i++) f->blocks[f->order[i]].rpo = i;', '  for (uint32_t i = at; i < at + nr; i++) f->blocks[f->order[i]].rpo = i;'),
 # the predecessors
 'pre_stays': m(PRED, PRED.replace(' && b->preds[p] != pre', '')),
 'new_twice': m(PRED, PRED.replace('b->preds[p] < nb0 && ', '')),
 'exit_preds': m('    Block *b = &f->blocks[k ? xb : hb];', '    Block *b = &f->blocks[hb];'),
 'first_pred': m('  OS_PRED(pb->succs[0].target, pre);\n', ''),
 # the dominators
 'exit_dom': m('  for (uint32_t i = 0; i <= nr; i++) {\n    uint32_t bi = i < nr ?', '  for (uint32_t i = 0; i < nr; i++) {\n    uint32_t bi = i < nr ?'),
 'back_counts': m('      if (f->blocks[x].rpo >= b->rpo) continue;\n      if (d == REF_NONE)', '      if (d == REF_NONE)'),
 'intervals': m(DONE, DONE.replace('  dom_intervals(f, ord_tmp(f));\n', '')),
 # for the next one
 'blocks_not_noted': m(DONE, DONE.replace('  f->ord_nblocks = nb;\n', '')),
}
CASES = ['python3', 'test/run_optcases.py', 'vec_order']
SUITES = (('optcases', CASES, {}),
          ('gates', CASES, {'WARMC_VERIFY_GATES': '1'}))
