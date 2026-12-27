"""Globals kept in registers where no exception can start in the module
(opt.c module_throws, asked by pass_global_ssa and pass_global_loop): one
with no tag throws on with throw_ref what another module threw.  Killed by
the rethrowing pair of test/run_link.sh, and by the counts of
test/cases_opt/global_regs.wat, a module where both passes are right."""
O = 'src/opt.c'
def m(old, new, path=O): return (path, [(old, new)])
THROWS = '{ return m->ntags || m->rethrows; }'
M = {
 'tags_alone': m(THROWS, '{ return m->ntags != 0; }'),
 'not_marked': m('        atomic_store_explicit(&v->m->rethrows, true, memory_order_relaxed);\n', '', 'src/validate.c'),
 'always': m(THROWS, '{ return m->ntags || m->rethrows || true; }'),
 'function_unasked': m('  if (!f->m->nglobals || module_throws(f->m) || f->npads) return false;',
                       '  if (!f->m->nglobals || f->m->ntags || f->npads) return false;'),
 'loop_unasked': m('  bool no_throw = !module_throws(f->m);', '  bool no_throw = f->m->ntags == 0;'),
}
EQUIVALENT = {}
# (what the link suite writes under build/ is each worker's own)
OWN = ['linkrun']
SUITES = (('optcases', ['python3', 'test/run_optcases.py'], {}),
          ('link', ['./test/run_link.sh'], {}))
