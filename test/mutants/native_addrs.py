"""opt.c copy_mergeable: no pass that copies blocks merges a native address
with its copy; and ir.c ir_verify_addrs, which stops a compile where a load or
a store is left with one the back ends do not tell, or with an offset of its
own that they do not read, and which knows what the spiller made to hold a
mem_base.  Killed by test/cases_opt/native_addrs.wat."""
O = 'src/opt.c'
REFUSED = '  if (in->op == I_MEM_ADDR || in->op == I_MEM_BASE || in->op == I_MEM_PTR) return false;\n  return refs ?'
M = {
 'ptr': (O, [(REFUSED, REFUSED.replace(' || in->op == I_MEM_PTR', ''))]),
 'sum': (O, [(REFUSED, REFUSED.replace('in->op == I_MEM_ADDR || ', ''))]),
 # the access left at its mem_addr, which has the offset as well: the code is
 # right, and only the verifier sees it
 'own_offset': (O, [('        in->imm = ei->imm;\n        ir_args(f, u)[0] = p;\n', '        in->imm = ei->imm;\n')]),
 # a param or a copy that holds a mem_base taken for any other value
 'held': ('src/ir.c', [('  if (f->ra2_of && x < f->ra2_nof && f->ra2_of[x] != REF_NONE) x = f->ra2_of[x];\n', '')]),
 # verified before it is known which those are
 'held_later': ('src/ra_spill.inc', [('  f->ra2_done = true;\n  ra2_versions(f);\n  ir_verify(f, "ra2");\n',
                                      '  f->ra2_done = true;\n  ir_verify(f, "ra2");\n  ra2_versions(f);\n')]),
}
EQUIVALENT = {}
SUITES = (('optcases', ['python3', 'test/run_optcases.py', 'native_addrs'], {}),)
