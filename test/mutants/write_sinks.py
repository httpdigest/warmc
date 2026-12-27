"""What a start may move a write past, and make twice (codegen.c sw_sink_past,
sw_rerun_ok; inline.c pinl_sink_past).  Killed by
test/cases_opt/write_sinks.wat's answers and counts."""
C, I = 'src/codegen.c', 'src/inline.c'
SW = 'static bool sw_sink_past(const Inst *in) { return ir_is_pure(in); }\n'
PI = 'static bool pinl_sink_past(const Inst *in) { return ir_is_pure(in); }\n'
M = {
 'own_reads': (C, [(SW, SW.replace('ir_is_pure(in)', 'true'))]),
 'own_vector': (C, [(SW, SW.replace('ir_is_pure(in)', 'ir_is_pure(in) || in->op == I_VLOAD'))]),
 'own_none': (C, [(SW, SW.replace('ir_is_pure(in)', 'false'))]),
 'own_twice': (C, [('    case I_LOAD: case I_VLOAD: case I_VLDN: case I_MEM_SIZE: case I_REF_SLOT:\n',
                    '    case I_LOAD: case I_MEM_SIZE: case I_REF_SLOT:\n')]),
 'inlined_reads': (I, [(PI, PI.replace('ir_is_pure(in)', 'true'))]),
 'inlined_none': (I, [(PI, PI.replace('ir_is_pure(in)', 'false'))]),
}
EQUIVALENT = {}
SUITES = (('optcases', ['python3', 'test/run_optcases.py', 'write_sinks'], {}),)
