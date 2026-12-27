"""The stack arguments of a module's tail calls, which every caller leaves
room for (module_data.c tail_scan_one): the callee of a return_call by its
number since the functions nothing reaches were left out, the type of the
others by the one it always had.  Killed by the answers of
test/cases_opt/tail_area.wat and tail_area_types.wat."""
D = 'src/module_data.c'
LINE = '      if (op == 0x12 && m->func_map) x = m->func_map[x];\n'
M = {
 'unmapped': (D, [(LINE, '')]),
 'types_mapped': (D, [(LINE, LINE.replace('op == 0x12 && ', ''))]),
}
SUITES = (('optcases', ['python3', 'test/run_optcases.py', 'tail_area', 'tail_area_types'], {}),)
