"""opt.c, after pass_vectorize: the twins it leaves -- the mask of one
condition, made for each value the condition is about -- are one.  Killed by
test/cases_opt/vec_twins.wat."""
M = {
 'twins': ('src/opt.c', [("""    if (o->branch) pass_branch(f);
    if (o->cse) pass_cse(f, o);
    if (o->dce) pass_dce(f);
    ir_order(f);
    ir_verify(f, "post-vectorize");
""", """    if (o->branch) pass_branch(f);
    if (o->dce) pass_dce(f);
    ir_order(f);
    ir_verify(f, "post-vectorize");
""")]),
}
SUITES = (('optcases', ['python3', 'test/run_optcases.py', 'vec_twins'], {}),)
