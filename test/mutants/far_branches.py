"""isel.c produce_body: a jump to the next instruction is left out, but not
the one a conditional branch goes over, which the back end notes as that
branch (isel_core.inc BrFix, is19).  Killed by test/cases_opt/far_branches.wat,
by its answers with far branches and by its counts of the jumps left out."""
I = 'src/isel_ops.inc'
OUT = '          if ((*pp)->is19 == 0 && (*pp)->target == bi) jp = pp;'
def far(at): return (I, [(at, at.replace(', 1, ', ', !s->far_br, '))])
M = {
 'noted_jump': far('        add_fix(s, bsite, 1, t->target);'),
 'noted_jump_else': far('        add_fix(s, bsite, 1, e->target);'),
 'noted_jump_table': far('      if (!default_moves) add_fix(s, to_default, 1, de->target);'),
 'any_branch': ('src/isel.c', [(OUT, OUT.replace('is19 == 0', 'is19 <= 1'))]),
 'none': ('src/isel.c', [(OUT, '')]),
 'none_far': ('src/isel.c', [(OUT, OUT.replace('if (', 'if (!s->far_br && '))]),
}
EQUIVALENT = {
 'noted_jump_else': 'the moves of the way past follow this branch, and make code: its jump is never the last instruction',
 'noted_jump_table': 'the table follows this branch',
}
SUITES = (('optcases', ['python3', 'test/run_optcases.py', 'far_branches'], {}),)
