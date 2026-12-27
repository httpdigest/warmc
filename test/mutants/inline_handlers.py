"""A callee's calls and throws where the call of it has a handler (inline.c
split_at_raising_sites): each ends a block that goes on in one way.  Killed
by test/cases_opt/inline_handlers.wat's answers, and by the modules the
verifier refuses (ir.c ir_verify)."""
I = 'src/inline.c'
def m(old, new, path=I): return (path, [(old, new)])
BRANCHES = 'branches = b->term == T_BRIF || b->term == T_BRTABLE;'
M = {
 # a call right ahead of a branch
 'branch_unseen': m(BRANCHES, 'branches = false;'),
 'br_if_alone': m(BRANCHES, 'branches = b->term == T_BRIF;'),
 'br_table_alone': m(BRANCHES, 'branches = b->term == T_BRTABLE;'),
 # one that something follows, in a block that goes on in one way
 'last_alone': m('    for (uint32_t i = 0; i + !branches < b->ninsts; i++)\n      if (raises(',
                 '    for (uint32_t i = 0; i + !branches < b->ninsts; i++)\n      if (branches && raises('),
 'branch_passes': m('      if (b->term == T_BRIF || b->term == T_BRTABLE)\n        warmc_fatal("ir_verify(%s): b%u in %s reaches a landing pad and branches",',
                    '      if (false)\n        warmc_fatal("ir_verify(%s): b%u in %s reaches a landing pad and branches",', 'src/ir.c'),
}
EQUIVALENT = {
 'branch_passes': 'the refusal of a block no pass makes: it is there for one that would',
}
SUITES = (('optcases', ['python3', 'test/run_optcases.py'], {}),)
