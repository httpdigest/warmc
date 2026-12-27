"""When opt.c df_resolve leaves a module's frames alone because it may have
the stack pointer under a second name: where an import may be the global the
pointer is in, and no cell of the global offset table.  Killed by
test/cases_opt/twin_stack.wat's answers and counts."""
P = 'src/opt.c'
RULE = '    if (g != sp && global_may_be(m, g, sp) && strncmp(m->imports[i].module, "GOT.", 4)) return;\n'
EACH = '''    if (m->imports[i].kind != EK_GLOBAL) continue;
''' + RULE
M = {
 'never': (P, [(RULE, '')]),
 'itself': (P, [(RULE, RULE.replace('g != sp && ', ''))]),
 'any_import': (P, [(RULE, RULE.replace('global_may_be(m, g, sp) && ', ''))]),
 'got_too': (P, [(RULE, RULE.replace(' && strncmp(m->imports[i].module, "GOT.", 4)', ''))]),
 'got_alone': (P, [(RULE, RULE.replace('&& strncmp', '&& !strncmp'))]),
 'index': (P, [(EACH, RULE)]),
}
EQUIVALENT = {}
SUITES = (('optcases', ['python3', 'test/run_optcases.py', 'twin_stack'], {}),)
