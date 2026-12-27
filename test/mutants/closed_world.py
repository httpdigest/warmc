"""What is taken of a module whose objects no other makes or reads
(compile.c module_is_closed): of which modules it is, and at whose word.
Killed by test/cases_link/closed.wast, two modules that hand each other
objects, and by the counters of test/cases_opt/closed_world.wat and
closed_sealed.wat."""
C = 'src/compile.c'
def m(old, new, path=C): return (path, [(old, new)])
RULE = '  return o->closed_world && (o->closed_told || o->sole_instance || sealed);\n'
M = {
 'always': m(RULE, '  (void)sealed;\n  return o->closed_world;\n'),
 'never': m(RULE, '  (void)o; (void)sealed;\n  return false;\n'),
 'not_told': m('o->closed_told || o->sole_instance', 'o->sole_instance'),
 'not_a_program': m('o->closed_told || o->sole_instance', 'o->closed_told'),
 'not_sealed': m('  return o->closed_world && (o->closed_told || o->sole_instance || sealed);\n',
                 '  (void)sealed;\n  return o->closed_world && (o->closed_told || o->sole_instance);\n'),
 'off_unheard': m('return o->closed_world && (o->closed_told', 'return (o->closed_told'),
 'word_unheard': m('o->closed_world = o->closed_told = on;', 'o->closed_world = on;'),
 'sealed_by_flag': m('  bool sealed = module_gc_sealed(m);\n', '  bool sealed = opts->sealed && module_gc_sealed(m);\n'),
 'reach_anyway': m('module_reach(m, m->closed)', 'module_reach(m, opts->closed_world)'),
 'reach_never': m('module_reach(m, m->closed)', 'module_reach(m, false)'),
 'jit_sole': m('  opt.sole_instance = false;\n', '  opt.sole_instance = true;\n', 'src/jit.c'),
 'slots_anyway': m('f->m->closed && !fx_vt_poisoned', '!fx_vt_poisoned', 'src/opt.c'),
}
EQUIVALENT = {}
TARGETS = ['build/warmc', 'jit']
# the runner's working files, a worker's own
OWN = ['spec-cases_link']
SUITES = (('optcases', ['python3', 'test/run_optcases.py', 'closed_world', 'closed_sealed'], {}),
          ('linked', ['python3', 'test/spec/run.py', '--levels=-O0,-O2,jit -O2'], {'WASM_TESTSUITE': 'test/cases_link'}))
