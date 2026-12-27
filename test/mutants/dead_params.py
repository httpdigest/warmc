"""What a loop carries round for no one is dropped: params that feed only
themselves or one another, and what computes only them (opt.c
pass_dead_params, dce_stays).  Killed by test/cases_opt/dead_params.wat's
answers, counts and shape."""
F = 'src/opt.c'
def m(old, new): return (F, [(old, new)])
ENTRY = '      if (bi == f->entry) MARK(b->params[p]);\n    }\n    for (uint32_t i = 0; i < b->ninsts; i++)\n'
STAYS = ('      if (dce_stays(&f->insts[b->insts[i]])) MARK(b->insts[i]);\n'
         '    if (b->term == T_BRIF || b->term == T_BRTABLE) MARK(b->term_arg);\n'
         '    for (uint32_t i = 0; i < b->nret; i++) MARK(b->ret_args[i]);\n  }\n')
ARG = '        if (sb->reachable && pos[v] < e->nargs) MARK(e->args[pos[v]]);\n'
KEEP = '        if (live[t->params[j]]) e->args[k++] = e->args[j];\n'
M = {
 'off': m('static bool pass_dead_params(IrFunc *f) {\n', 'static bool pass_dead_params(IrFunc *f) {\n  if (f) return false;\n'),
 'cleanup_off': m('    if (!changed && o->dce && RUN(16, "dead_params", pass_dead_params(f))) changed = true;\n', ''),
 'no_dce': m('    if (!changed && o->dce && RUN(16, "dead_params", pass_dead_params(f))) changed = true;\n',
             '    if (!changed && RUN(16, "dead_params", pass_dead_params(f))) changed = true;\n'),
 'loops_only': m('      loop = t->rpo <= b->rpo && t->nparams;', '      loop = t->rpo < b->rpo && t->nparams;'),
 # the last look for what made the first value of a param that is gone
 'values_left': m("""     four, seven instructions, ahead of it */
  if (o->dce) pass_dce(f);
""", """     four, seven instructions, ahead of it */
"""),
 # what is read
 'entry': m(ENTRY, ENTRY.replace('      if (bi == f->entry) MARK(b->params[p]);\n', '')),
 'effects': m(STAYS, STAYS.replace('if (dce_stays(&f->insts[b->insts[i]])) MARK(b->insts[i]);', ';')),
 'branch': m(STAYS, STAYS.replace('    if (b->term == T_BRIF || b->term == T_BRTABLE) MARK(b->term_arg);\n', '')),
 'returned': m(STAYS, STAYS.replace('    for (uint32_t i = 0; i < b->nret; i++) MARK(b->ret_args[i]);\n', '')),
 'args': m(ARG, ''),
 'arg_first': m(ARG, ARG.replace('MARK(e->args[pos[v]])', 'MARK(e->args[0])')),
 # what goes
 'arg_kept': m(KEEP, '        e->args[k++] = e->args[j];\n'),
 'count': m('  g_stats.dead_params += dead;\n', ''),
}
EQUIVALENT = {}
SUITES = (('optcases', ['python3', 'test/run_optcases.py', 'dead_params'], {}),
          ('cases', ['./test/run_tests.sh'], {'WARMC_FLAGS': '-O2'}))
