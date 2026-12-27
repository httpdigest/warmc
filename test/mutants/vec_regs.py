"""Which callee-saved registers a function saves for the vectors in them, in
both allocators (regalloc.inc's scan, ra2_assign.inc ra2_assign).  Killed by
test/cases_opt/vec_regs.wat: by its answers, and the saves around a call by
--stats, since the slow way of an allocation uses none of these registers
itself."""
SCAN = "src/regalloc.inc"
RA2 = "src/ra2_assign.inc"

SAVED = """    if (cs) {
      if (s->cls[v]) s->used_fpr_cs |= 1u << l;
"""

M = {
    # a vector's register left out of what the function saves
    "scan": (SCAN, [("if (cur->cls) { if (fpr_is_callee_saved(chosen))",
                     "if (cur->cls) { if (fpr_is_callee_saved(chosen) && (ValType)f->insts[cur->value].type != VT_V128)")]),
    "second": (RA2, [(SAVED, SAVED.replace("(cs)", "(cs && !v128)"))]),
    # one taken for kept across a call, high half and all
    "whole": (RA2, [("      if (!v128) continue;\n", "      continue;\n")]),
    # no vector in such a register saved around a call but where the call is
    # one the hints say runs often
    "cold": (RA2, [("    if (!xhot[v] && !xcold[v]) continue;\n", "    if (!xhot[v]) continue;\n")]),
}

EQUIVALENT = {}

SUITES = (
    ("optcases", ["python3", "test/run_optcases.py", "vec_regs"], {}),
)
