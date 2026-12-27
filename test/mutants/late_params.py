"""The prologue's check whether its parameters' moves may be made one after
another (isel.c and isel_x64.c emit_prologue).  Killed by
test/cases_opt/late_params.wat: on AArch64 by the answers, on x86-64 by the
move a ring of vector registers takes through the scratch register."""

A64 = "src/isel.c"
X64 = "src/isel_x64.c"

LOOP = """    int dst[16], nd = 0, src_of[16];
    for (uint32_t i = 0; i < f->sig->nparams; i++) {"""
FIRST64 = """    int dst[64], nd = 0, src_of[64];
    for (uint32_t i = 0; i < f->sig->nparams && i < 64; i++) {"""
CLASH = "        if (dst[x] == src_of[y]) { clash = true; break; }"

M = {
    # the first 64 parameters alone
    "first": (A64, [(LOOP, FIRST64)]),
    "first_x64": (X64, [(LOOP, FIRST64)]),
    # no move writes what a later one reads
    "clash": (A64, [(CLASH, "        if (dst[x] == src_of[y]) break;")]),
    "clash_x64": (X64, [(CLASH, "        if (dst[x] == src_of[y]) break;")]),
    # one bank of registers left out
    "floats": (A64, [("      if (fp) { if (nf < 8) src = nf++; }\n", "      if (fp) continue;\n")]),
    "ints": (A64, [("      else    { if (ni <= 7) src = ni++; }\n", "")]),
    "floats_x64": (X64, [("      if (fp) { if (nf < 4) src = nf++; }\n", "      if (fp) continue;\n")]),
}

EQUIVALENT = {}

SUITES = (
    ("optcases", ["python3", "test/run_optcases.py", "late_params"], {}),
)
