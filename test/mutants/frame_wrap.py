"""How far an address is from the stack pointer or a parameter it is made
from (opt.c df_derive), known modulo 2^32: the sums, and where one that has
come round is told from one that has not -- what a function reads off its
own stack pointer, what a callee reads through an address handed to it.
Killed by the answers of test/cases_opt/frame_wrap.wat and frame_wrap64.wat,
and by their counts."""
O = 'src/opt.c'
def m(old, new): return (O, [(old, new)])
SUM = '  return df_known(o) ? (int32_t)((uint32_t)o + (uint32_t)c) : o;\n'
ADD = '      case I_ADD: r = yc ? df_add(o, c) : df_vague(o); break;\n'
TAKE = '      case I_SUB: r = j == 0 && yc ? df_add(o, 0 - c) : DF_UNK; break;\n'
SAME = '      case I_WRAP: case I_EXTENDU: case I_EXTENDS: r = o; break;\n'
OFFSET = '      case I_MEM_ADDR: case I_MEM_PTR: r = j == 0 ? df_add(o, in->imm) : DF_UNK; break;\n'
BELOW = 'static bool df_below(int64_t lo, int64_t hi) { return lo >= -FRAME_SPAN && hi <= 0; }\n'
ROUND = '                if (ent && dv.off[x] + hi <= INT32_MAX) DF_READ('
M = {
 'sum_whole': m(SUM, '  return df_known(o) ? (int64_t)((uint64_t)o + c) : o;\n'),
 'sum_unsigned': m(SUM, '  return df_known(o) ? (int64_t)((uint32_t)o + (uint32_t)c) : o;\n'),
 'sum_unknown': m(SUM, '  return (int32_t)((uint32_t)o + (uint32_t)c);\n'),
 'add_sign': m(ADD, ADD.replace('df_add(o, c)', 'df_add(o, 0 - c)')),
 'add_same': m(ADD, ADD.replace('df_add(o, c)', 'o')),
 'sub_sign': m(TAKE, TAKE.replace('0 - c', 'c')),
 'sub_same': m(TAKE, TAKE.replace('df_add(o, 0 - c)', 'o')),
 'offset_same': m(OFFSET, OFFSET.replace('df_add(o, in->imm)', 'o')),
 'wrap_unknown': m(SAME, SAME.replace('case I_WRAP: ', '')),
 'extendu_unknown': m(SAME, SAME.replace('case I_EXTENDU: ', '')),
 'extends_unknown': m(SAME, SAME.replace(' case I_EXTENDS:', '')),
 'below_any': m(BELOW, BELOW.replace('lo >= -FRAME_SPAN && ', '')),
 'below_above': m(BELOW, BELOW.replace(' && hi <= 0', '')),
 'own_far': m('    else if (!df_known(at) || !df_below(at, at + w)) d->uncertain', '    else if (!df_known(at)) d->uncertain'),
 'callee_far': m('               !df_below(x->off + df_func[c].lo[x->arg], x->off + df_func[c].hi[x->arg]))\n',
                 '               x->off + df_func[c].hi[x->arg] > 0)\n'),
 'handed_high': m(ROUND, ROUND.replace(' && dv.off[x] + hi <= INT32_MAX', '')),
 'handed_none': m(ROUND, '                if (false) DF_READ('),
}
EQUIVALENT = {}
SUITES = (('optcases', ['python3', 'test/run_optcases.py', 'frame_wrap', 'frame_wrap64'], {}),)
