"""Calls through a class initializer's global that do nothing, by where their
callee was read (opt.c pass_once, once_split_loop), and such a call in a start
that runs again (inline.c pinl_once_ok, opt.c opt_once_keeps).  Killed by
test/cases_opt/once.wat's and once_starts.wat's answers, counts and shape."""
O = 'src/opt.c'
def m(old, new): return (O, [(old, new)])
def i(old, new): return ('src/inline.c', [(old, new)])
DROP = 'if (in->op == I_CALL_REF && empty[once_read(f, ir_args(f, v)[in->nargs - 1])]) {'
PICK = '      if (r == REF_NONE || !inloop[f->insts[r].block]) continue;\n'
COPY = '        if (rb < nb0 && !inloop[rb]) continue;\n'
AHEAD = '''    uint32_t end = x == bi ? at : B->ninsts;
    for (uint32_t i = 0; i < end; i++)
      if (!opt_once_keeps'''
REGION = '    if (!ret[x] || B->rpo > g->blocks[bi].rpo) continue;\n' + AHEAD
GLOBAL = '      return !fx->gany && (in->imm >= FX_GBITS || !(fx->gmask >> in->imm & 1));\n'
FIXED = '      if (gc_field_immutable(g, v)) return true;\n      /* fall through */\n    case I_FIELD_SET:\n'
FIELD = '      return !(fx->gc_field_mask & gc_off_bit(in->imm));\n'
MEMORY = '    case I_LOAD: case I_VLOAD: case I_VLDN: case I_MEM_SIZE:\n      return !fx->writes_mem;\n'
TABLE = '    case I_TABLE_GET: case I_TABLE_SIZE:\n      return false;\n'
M = {
 'at_the_call': m(DROP, 'if (in->op == I_CALL_REF && (cur >> j & 1)) {'),
 'never': m(DROP, 'if (0) {'),
 'reads_full': m('        empty[v] = cur >> j & 1;\n', '        empty[v] = 1;\n'),
 'loop_by_any': m(PICK, '      if (r == REF_NONE) continue;\n'),
 'copy_of_any': m(COPY, ''),
 'start_any': i('      return pinl_once_ok(g, o, ret, bi, at);\n', '      return opt_once_call(g, g->blocks[bi].insts[at]);\n'),
 'start_never': i('      return pinl_once_ok(g, o, ret, bi, at);\n', '      return false;\n'),
 'start_block': i(AHEAD, AHEAD.replace('B->ninsts', '0')),
 'start_past': i(AHEAD, AHEAD.replace('x == bi ? at : B->ninsts', 'B->ninsts')),
 'start_after': i(REGION, REGION.replace(' || B->rpo > g->blocks[bi].rpo', '')),
 'start_aside': i(REGION, REGION.replace('!ret[x] || ', '')),
 'same_const': m('      if (!g->m->globals[in->imm].mutable_) return true;\n      if (v == ir_args', '      if (v == ir_args'),
 'same_callee': m('        return sole;\n', '        return true;\n'),
 'same_callee_twice': m('bool sole = uses[v] == 1;', 'bool sole = uses[v] <= 2;'),
 'same_any': m(GLOBAL, GLOBAL.replace('!fx->gany && ', '')),
 'same_high': m(GLOBAL, GLOBAL.replace('in->imm >= FX_GBITS || ', 'in->imm < FX_GBITS && ')),
 'same_global': m(GLOBAL, '      return !fx->gany;\n'),
 'same_fixed': m(FIXED, FIXED.replace('      if (gc_field_immutable(g, v)) return true;\n', '')),
 'same_read': m(FIXED, FIXED.replace('      /* fall through */\n', '      return true;\n')),
 'same_write': m(FIXED, FIXED.replace('    case I_FIELD_SET:\n', '')),
 'same_field': m(FIELD, '      return false;\n'),
 'same_elem': m('      return !fx->gc_array_write;\n', '      return true;\n'),
 'same_no_elem': m('      return !fx->gc_array_write;\n', '      return false;\n'),
 'same_mem': m(MEMORY, MEMORY.replace('!fx->writes_mem', 'true')),
 'same_no_mem': m(MEMORY, MEMORY.replace('!fx->writes_mem', 'false')),
 'same_size': m(MEMORY, MEMORY.replace(' case I_MEM_SIZE:', '')),
 'same_table': m(TABLE, TABLE.replace('case I_TABLE_GET: ', '')),
 'same_table_size': m(TABLE, TABLE.replace(' case I_TABLE_SIZE:', '')),
}
EQUIVALENT = {}
SUITES = (('optcases', ['python3', 'test/run_optcases.py', 'once', 'once_starts'], {}),)
