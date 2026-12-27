"""isel_x64.c commit_rax, what makes an i32 that a call returns one of this
code's.  Killed by test/cases_opt/i32_results.wat's x64 lines, how its
functions take a result out of rax; by the answers, and by those of
test/link/hostret.wat, only where x86-64 code runs."""
S = "src/isel_x64.c"


def m(old, new):
    return (S, [(old, new)])


HOME = """    d = wr(s, v, X_RAX);
    x64_mov_rr(B, 0, d, X_RAX);
"""

M = {
    # all of rax taken home
    "whole": m(HOME, HOME.replace("B, 0, d", "B, 1, d")),
    # a slot of the frame given all of it
    "slot": m(HOME, "    if (!IS_SLOT(s->loc[v])) {\n" + HOME + "    }\n"),
    # an i64 and a reference cut to their low halves
    "any_type": m("  if ((ValType)s->f->insts[v].type == VT_I32) {\n" + HOME, "  {\n" + HOME),
    # the results of calls, and those of the runtime's functions, left out
    "calls": m("  else commit_rax(s, call);\n", "  else commit(s, call, X_RAX);\n"),
    "runtime": m("""  helper_imm_at(s, 1 + (int)nargs, imm);
  emit_call_sym(s, name);
  note_safepoint(s, s->cur_inst);
  s->mem_valid = false;
  if (has_result) commit_rax(s, result);
""", """  helper_imm_at(s, 1 + (int)nargs, imm);
  emit_call_sym(s, name);
  note_safepoint(s, s->cur_inst);
  s->mem_valid = false;
  if (has_result) commit(s, result, X_RAX);
"""),
}

EQUIVALENT = {}

SUITES = (
    ("optcases", ["python3", "test/run_optcases.py", "i32_results"], {}),
)
