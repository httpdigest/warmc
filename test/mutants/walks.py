"""What bounds the walks over the ways into a block: one entry of a table's
block among the predecessors taken for all of them (kb_compute, sign_ge,
ir_value_max, bv_mono, kw_in), an end where no way can add more (kb_compute,
kw_in), a parameter asked once, and so many of them (bv_mono).  And what
keeps a pass from going through a function with thousands of one thing for
each of them (M's second half), with what each finds there where it has
rules of its own (array_: rp_facts, rp_index).  Killed by
test/run_walks.py, whose modules take the compiler far more than its time
without them, and by test/cases_opt/merge_walks.wat, which has what the
walks are to find for all that; what rp_facts and rp_index find, by
bound_facts.wat and gc_range_bounds.wat."""
I, O = 'src/ir.c', 'src/opt.c'
def m(old, new, path=I): return (path, [(old, new)])
ONCE = '        if (pi && b->preds[pi] == b->preds[pi - 1]) continue;\n'
EDGES = ('        Block *pb = &f->blocks[b->preds[pi]];\n        bool seen = false;\n'
         '        for (uint32_t si = 0; si < pb->nsuccs; si++) {\n'
         '          if (pb->succs[si].target != bi) continue;\n'
         '          if (k >= pb->succs[si].nargs) return all;\n')
M = {
 # known bits
 'bits_each': m(ONCE + EDGES + '          r |=', EDGES + '          r |='),
 'bits_all': m('      for (uint32_t pi = 0; pi < b->npreds && r != all; pi++) {', '      for (uint32_t pi = 0; pi < b->npreds; pi++) {'),
 # the sign's copies
 'sign_each': m('        if (pk && b->preds[pk] == b->preds[pk - 1]) continue;\n', ''),
 # the greatest value
 'most_each': m(ONCE + EDGES + '          Ref inv', EDGES + '          Ref inv'),
 # the counter that steps up
 'step_each': m('    if (q && pb == B->preds[q - 1]) continue;\n', '', O),
 'step_again': m('  for (uint32_t i = 0; i < M->n; i++) if (M->x[i] == x) return true;\n', '', O),
 'step_few': m('#define BV_MONO_PARAMS 16\n', '#define BV_MONO_PARAMS 15\n', O),
 'step_many': m('#define BV_MONO_PARAMS 16\n', '#define BV_MONO_PARAMS 17\n', O),
 'step_any': m('          !bv_mono(f, e->args[k], p, hb, inloop, nb0, M))\n        return false;',
               '          !bv_mono(f, e->args[k], p, hb, inloop, nb0, M))\n        return M->n > 2;', O),
 # what each way says
 'facts_each': m('    while (pk + 1 < yb->npreds && yb->preds[pk + 1] == q) pk++;\n', '', O),
 'facts_all': m('      if (acc.hi[0] - acc.lo[0] == w->mask) break;\n', '', O),
 # thousands of one thing
 'array_in_turn': m('    uint32_t mid = lo + (hi - lo) / 2;\n    const RFact *q', '    uint32_t mid = lo;\n    const RFact *q', O),
 'array_later': m('    if (qin < din || (qin == din && q->pos <= c->pos)) lo = mid + 1;', '    if (qin <= din) lo = mid + 1;', O),
 'array_over': m('  while (i >= 0 && !dominates(f, p->fs[i].blk, c->blk)) i = p->fs[i].next;\n', '', O),
 'array_over_once': m('  while (i >= 0 && !dominates(f, p->fs[i].blk, c->blk)) i = p->fs[i].next;\n',
                      '  if (i >= 0 && !dominates(f, p->fs[i].blk, c->blk)) i = p->fs[i].next;\n', O),
 'array_up': m('      while (up >= 0 && !dominates(f, p->fs[up].blk, q->blk)) up = p->fs[up].next;\n', '', O),
 'array_up_once': m('      while (up >= 0 && !dominates(f, p->fs[up].blk, q->blk)) up = p->fs[up].next;\n',
                    '      if (up >= 0 && !dominates(f, p->fs[up].blk, q->blk)) up = p->fs[up].next;\n', O),
 'array_start': m('  return q->blk == f->entry && q->pos == 0;\n', '  return false;\n', O),
 'arrays_site': m('  s->gcroot_site++;\n', '', 'src/isel_core.inc'),
 'arrays_sort': m('  if (n > 32) { qsort(a, n, sizeof *a, root_cmp); return; }\n', '', 'src/module_data.c'),
 'tests_room': m('  for (uint32_t bi = 0, n = f->nblocks; bi < n && f->nblocks - n < room; bi++)',
                 '  for (uint32_t bi = 0, n = f->nblocks; bi < n; bi++)', O),
 'loops_lists': m('  if (!R->noted) {\n    R->n = 0;', '  if (true) {\n    R->n = 0;', O),
 'loops_order': m('  if (!g_order_light || !order_spliced(f, nb0, pre, loop, nl)) { ir_order(f); return; }', '  if (1) { ir_order(f); return; }'),
 'states_unreached': m('      if (d->rd) readers_put(f, d->rd, undef, x);\n    }\n', '    }\n    if (d->rd) readers_note(f, d->rd, x);\n', O),
 'bytes_first': m('      if (m[t->a][at[j]] != want[0]) continue;\n', '', 'src/isel.c'),
}
EQUIVALENT = {}
SUITES = (('walks', ['python3', 'test/run_walks.py'], {}),
          ('optcases', ['python3', 'test/run_optcases.py', 'merge_walks', 'bound_facts', 'gc_range_bounds'], {}))
