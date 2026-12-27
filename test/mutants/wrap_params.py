"""i32 parameters widened to the i64s whose wraps they are passed (opt.c
pass_wrap_params): the constants and wraps on their edges.  Killed by
test/cases_opt/wrap_params.wat's answers and count."""
O = 'src/opt.c'
def m(old, new, path=O): return (path, [(old, new)])
M = {
 # behind a call with a handler, which has to end its block
 'const_behind': m('else if (ai->op == I_CONST) w = ir_emit_at_end(f, pbi, I_CONST, VT_I64, NULL, 0, ai->imm & 0xffffffffu, 0);',
                   'else if (ai->op == I_CONST) w = ir_const(f, pbi, VT_I64, ai->imm & 0xffffffffu);'),
 'const_refused': m('          } else if (a->op != I_CONST && !pb->outline) {', '          } else if (!pb->outline) {'),
 # an i64 nothing else reads: no register saved
 'lone_wrap': m('            if (nuse[ir_args(f, e->args[pi])[0]] > 1) gain = true;', '            gain = true;'),
}
EQUIVALENT = {}
SUITES = (('optcases', ['python3', 'test/run_optcases.py'], {}),)
