"""What is left of a tree of ors and shifts whose loads are joined into one
(opt.c ldc_drop): nothing, for any of it that stayed would name a load that
is gone.  Killed by test/cases_opt/joined_loads.wat, compiled with -fno-dce
and WARMC_VERIFY_SSA."""
O = 'src/opt.c'
def m(old, new): return (O, [(old, new)])
M = {
 'loads_alone': m('    ldc_drop(f, root);\n', '    for (uint32_t k = 0; k < n; k++) ir_make_nop(&f->insts[lane[k].load]);\n'),
 'one_side': m('    if (in->op == I_OR) ldc_drop(f, a[1]);\n', ''),
 'loads_stay': m('    ldc_drop(f, a[0]);\n', '    if (f->insts[a[0]].op != I_LOAD) ldc_drop(f, a[0]);\n'),
}
EQUIVALENT = {}
SUITES = (('optcases', ['python3', 'test/run_optcases.py', 'joined_loads'], {}),)
