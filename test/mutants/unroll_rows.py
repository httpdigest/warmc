"""What code behind an unrolled loop reads (opt.c unroll_reads, and the map
unroll_one makes for it).  Killed by test/cases_opt/unroll_rows.wat."""
O = 'src/opt.c'
def m(old, new): return (O, [(old, new)])
STEP = "    if (c == cid) break;\n    r = fixmap[r];\n    cid = c;\n"
SEED = "      if (hparam[p] < ninsts0) fixmap[hparam[p]] = lastseed[p];"
M = {
 # one loop's map alone: a value of another unrolled loop as its first copy had it
 'one_step': m(STEP, STEP + "    break;\n"),
 # on through values of the same loop: the round after the last
 'same_loop': m(STEP, STEP + "    if (r < ninsts0 && fixmap[r] != REF_NONE && cycleid[f->insts[r].block] == c) r = fixmap[r];\n"),
 # inside the loop itself too
 'inside': m("  while (r < ninsts0 && fixmap[r] != REF_NONE) {\n    uint32_t c = cycleid[f->insts[r].block];\n" + STEP,
             "  uint32_t at = 0xffffffffu;\n  (void)cid;\n  while (r < ninsts0 && fixmap[r] != REF_NONE) {\n"
             "    uint32_t c = cycleid[f->insts[r].block];\n    if (c == at) break;\n    r = fixmap[r];\n    at = c;\n"),
 # the map itself
 'params_unmapped': m(SEED, "      (void)lastseed;"),
 'params_next': m(SEED, SEED.replace("lastseed[p]", "cur[p]")),
 'made_unmapped': m("      if (r < ninsts0) fixmap[r] = vmap[r];", "      (void)r;"),
}
EQUIVALENT = {}
SUITES = (('optcases', ['python3', 'test/run_optcases.py', 'unroll_rows'], {}),)
