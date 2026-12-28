"""opt.c Readers: the lists of the blocks that read each value, which jump
threading, the loop rotation and the loop vectoriser keep while they run in
place of going through the function for each thing they do -- each place
that tells them of a block's new reads, or that they no longer hold; and
what else those passes ask of the few blocks concerned and not of all
(rot_owner by the dominators' intervals, vs_loop's marks).  Killed under
WARMC_VERIFY_GATES=1, which compares the lists with the function whenever
they are asked, or by the cases' counts and answers.

Not mutated: the order the readers come in, by number, which only the
numbers of what is made for them shows; the first question of a pass, which
lists every block; and the note of a block nothing reaches (td_repair's
last), whose reads nobody looks at."""
O = 'src/opt.c'
def m(old, new): return (O, [(old, new)])
READ = '    if (d->rd) readers_put(f, d->rd, c, x);\n'
MERGE = '        if (d->rd) readers_put(f, d->rd, c != REF_NONE ? c : undef, x);\n'
M = {
 # who is told
 'new_blocks': m('  for (uint32_t b = R->noted; b < f->nblocks; b++) readers_note(f, R, b);\n', ''),
 'threaded_edges': m('  for (uint32_t k = 0; k < f->nthr_edges; k += 3) readers_note(f, R, f->thr_edges[k]);\n', ''),
 'repaired_read': m(READ, ''),
 'repaired_merge': m(MERGE, ''),
 'rotated': m('  for (uint32_t k = 0; k < rw.n; k++) readers_note(f, R, rw.v[k]);\n', ''),
 'rotated_other_way': m('      td_push(&rw, q);\n', ''),
 'vectorised': m('  for (uint32_t i = 0; i < rd.n; i++) readers_note(f, rx, rd.v[i]);\n', ''),
 'ahead': m('  readers_note(f, rx, pre);\n', ''),
 'shaped': m('  for (uint32_t i = 0; i < S.nblk; i++) readers_note(f, rd, S.blk[i].b);\n', ''),
 'shape_back': m('  for (uint32_t i = 0; i < S.nblk && !got; i++) readers_note(f, rd, S.blk[i].b);\n', ''),
 'unrolled': m('      readers_forget(&rd);\n', ''),
 # what is asked
 'params': m('    for (uint32_t i = 0; i < b->nparams + b->ninsts; i++) {\n      Ref v = i < b->nparams',
             '    for (uint32_t i = b->nparams; i < b->nparams + b->ninsts; i++) {\n      Ref v = i < b->nparams'),
 'insts': m('    for (uint32_t i = 0; i < b->nparams + b->ninsts; i++) {\n      Ref v = i < b->nparams',
            '    for (uint32_t i = 0; i < b->nparams; i++) {\n      Ref v = i < b->nparams'),
 'first_block': m('  for (uint32_t k = 0; k < nd; k++) {\n    const Block *b = &f->blocks[def[k]];', '  for (uint32_t k = 0; k < 1; k++) {\n    const Block *b = &f->blocks[def[k]];'),
 # which way out of a header a block lies behind
 'owner_header_nearer': m(' || (under && dominates(f, t, hb))) continue;', ') continue;'),
 'owner_nearest': m('    if (best == ROT_NO_OWNER || (t != h->succs[best].target && dominates(f, h->succs[best].target, t)))\n      best = s;',
                    '    if (best == ROT_NO_OWNER)\n      best = s;'),
 'owner_self': m('  if (b == hb || !f->blocks[b].reachable) return ROT_NO_OWNER;', '  if (!f->blocks[b].reachable) return ROT_NO_OWNER;'),
 # the search's marks
 'marks_stay': m('  for (uint32_t i = 0; i < n; i++) inloop[o[i]] = 0;\n', ''),
 'marks_short': m('  *n = f->blocks[S->latch].rpo - h->rpo + 1;', '  *n = f->blocks[S->latch].rpo - h->rpo;'),
 'second_way_in': m('  for (uint32_t i = 1; i < *n; i++)\n    for (uint32_t p = 0;', '  for (uint32_t i = 1; i < 1; i++)\n    for (uint32_t p = 0;'),
}
CASES = ['python3', 'test/run_optcases.py', 'thread_order', 'thread_known', 'thread_eval', 'rot_shared', 'vec_order',
         'vec_ways', 'vec_search', 'loops_handler', 'vec_iv']
SUITES = (('gates', CASES, {'WARMC_VERIFY_GATES': '1'}),
          ('optcases', CASES, {}))
