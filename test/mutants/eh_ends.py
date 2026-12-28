"""What a pass puts at the end of a block goes ahead of a call that ends it
and has a handler (ir.c ir_emit_at_end), at each place that asks for it
(codegen.c lc_copy, opt.c td_repair, bl_place and v_hoist_out_consts).  Killed
by test/cases_opt/eh_ends.wat, and by loop_consts_calls.wat,
once_dead_ways.wat and bound_lens_calls.wat, each about one of the first
three.

Not mutated: the test in isel_core.inc emit_eh_stores that such a block ends
in a call.  It never fails, and without it the first three here are wrong
answers in place of a module that does not compile."""
def m(f, old, new): return (f, [(old, new)])
O, C, I = 'src/opt.c', 'src/codegen.c', 'src/ir.c'
M = {
 'const_behind': m(C, "m->val[i] = ir_emit_at_end(f, f->blocks[h].idom, I_CONST,", "m->val[i] = ir_emit(f, f->blocks[h].idom, I_CONST,"),
 'undef_behind': m(O, "      if (undef == REF_NONE) undef = ir_emit_at_end(f, f->entry, I_CONST,", "      if (undef == REF_NONE) undef = ir_emit(f, f->entry, I_CONST,"),
 'len_behind': m(O, "          L = ir_emit_at_end(f, place, I_ARRAY_LEN,", "          L = ir_emit(f, place, I_ARRAY_LEN,"),
 'len_early': m(O, "    if (b->loop_depth < depth && !late) {", "    if (b->loop_depth < depth) {"),
 'len_never': m(O, "    if (b->loop_depth < depth && !late) {", "    if (b->loop_depth < depth && !ir_block_has_eh(f, d)) {"),
 'len_any': m(O, "b->insts[b->ninsts - 1] == arr && ir_block_has_eh(f, d);", "b->insts[b->ninsts - 1] == arr;"),
 'const_never': m(C, "  uint64_t k = ((uint64_t)h << 32 | c) + 1;", "  if (ir_block_has_eh(f, f->blocks[h].idom)) return c;\n  uint64_t k = ((uint64_t)h << 32 | c) + 1;"),
 'moved_behind': m(O, "  bool raises = ir_block_has_eh(f, pre);\n#define V_HOIST(x)", "  bool raises = false;\n#define V_HOIST(x)"),
 'end_never': m(I, "  if (n > 1 && ir_block_has_eh(f, block)) {\n    b->insts[n - 1]", "  if (0) {\n    b->insts[n - 1]"),
 'phi_behind': m(O, "          undef = ir_emit_at_end(f, f->entry, I_CONST,", "          undef = ir_emit(f, f->entry, I_CONST,"),
}
EQUIVALENT = {
 'phi_behind': "the first of the two loops that hand an edge the zero comes to a way in the tree does not reach only where the entry has no way on that raises: no case was found",
}
SUITES = (('optcases', ['python3', 'test/run_optcases.py', 'eh_ends', 'loop_consts_calls',
                       'once_dead_ways', 'bound_lens_calls'], {}),)
