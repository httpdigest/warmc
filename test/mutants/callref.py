"""What a call through a function reference can do (opt.c ref_effects), and
the ways a reference crosses a module's boundary (compile.c
module_gc_sealed), any of which lets another module's function be the one
called.  Killed by test/cases_link/callref.wast, a pair of modules for each
way, and by the counters of test/cases_opt/callref_keeps.wat, which none
crosses."""
C = 'src/compile.c'
def m(old, new, path=C): return (path, [(old, new)])
KNOWN = '  if (!module_gc_sealed(m)) return &fx_ref;\n'
def way(cond, ret=' return false;'): return m('    ' + cond + ret + '\n', '')
M = {
 'known': m(KNOWN, '', 'src/opt.c'),
 'unknown': m(KNOWN, '  return &fx_ref;\n', 'src/opt.c'),
 'params': m('    if (vt_is_ref(t->params[j])) return true;\n  for (uint32_t j = 0; j < t->nresults; j++)\n    if (vt_is_ref(t->results[j])) return true;\n  return false;\n}\n\n/* Whether no object or function',
             '    ;\n  for (uint32_t j = 0; j < t->nresults; j++)\n    if (vt_is_ref(t->results[j])) return true;\n  return false;\n}\n\n/* Whether no object or function'),
 'results': m('  for (uint32_t j = 0; j < t->nresults; j++)\n    if (vt_is_ref(t->results[j])) return true;\n  return false;\n}\n\n/* Whether no object or function',
              '  return false;\n}\n\n/* Whether no object or function'),
 'import_func': m('if (m->funcs[i].imported && sig_has_ref(', 'if (0 && sig_has_ref('),
 'import_global': m('if (m->globals[i].imported && vt_is_ref(m->globals[i].type)) return false;', ';'),
 'import_table': m('if (m->tables[i].imported) return false;', ';'),
 'import_tag': m('if (m->tags[i].imported && sig_has_ref(', 'if (0 && sig_has_ref('),
 'export_func': m('if (sig_has_ref(m, m->funcs[e->index].type_index)) return false;', ''),
 'export_table': m('      case EK_TABLE: return false;\n', '      case EK_TABLE: break;\n'),
 'export_global': m('if (vt_is_ref(m->globals[e->index].type)) return false;', ''),
 'export_tag': m('if (sig_has_ref(m, m->tags[e->index].type_index)) return false;', ''),
}
EQUIVALENT = {}
# the runner's working files, a worker's own
OWN = ['spec-cases_link']
SUITES = (('optcases', ['python3', 'test/run_optcases.py', 'callref_keeps', 'callref_effects'], {}),
          ('linked', ['python3', 'test/spec/run.py', '--levels=-O2', 'callref'], {'WASM_TESTSUITE': 'test/cases_link'}))
