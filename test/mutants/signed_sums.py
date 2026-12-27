"""Sums and differences of addresses' offsets taken in 64 unsigned bits:
each made a signed one that does not fit, which is undefined in C and
compiles to the right answer all the same as a rule.  Killed by the
sanitizers' build over far_offsets.wat.

Not mutated: the offset of a load or store itself where one is added
(may_alias, mem_key, fx_scan_direct), which is 0 there: it is in the
address (ir_build.c)."""
from mutate import CFLAGS

O = 'src/opt.c'
def m(old, new): return (O, [(old, new)])
M = {
 'root': m('    o = in->op == I_ADD ? o + c : o - c;\n',
           '    o = (uint64_t)(in->op == I_ADD ? (int64_t)o + (int64_t)c : (int64_t)o - (int64_t)c);\n'),
 'apart': m('  uint64_t d = (uint64_t)a - (uint64_t)b, e = (uint64_t)b - (uint64_t)a;\n  uint64_t wa',
            '  uint64_t d = (uint64_t)(a - b), e = (uint64_t)b - (uint64_t)a;\n  uint64_t wa'),
 'effects_end': m('          if (d > -w || d < -FRAME_SPAN) { frame_only', '          if (d + w > 0 || d < -FRAME_SPAN) { frame_only'),
 'frame_clear': m('clear_of_frame((int64_t)((uint64_t)loff + in->imm - (uint64_t)lf->frame_base),', 'clear_of_frame(loff + (int64_t)in->imm - lf->frame_base,'),
 'rounded': m('            qk &= -m;\n', '            qk = qk >= 0 ? qk / m * m : -((-qk + m - 1) / m) * m;\n'),
 'joined_sum': (O, [('  uint32_t nterm;\n  uint64_t c;\n', '  uint32_t nterm;\n  int64_t c;\n'),
                    ('    s->c += wide ? in->imm : (uint64_t)(int64_t)(int32_t)(uint32_t)in->imm;\n', '    s->c += wide ? (int64_t)in->imm : (int64_t)(int32_t)(uint32_t)in->imm;\n')]),
 'joined_taken_off': m('      s->c -= wide ? r->imm : (uint64_t)(int64_t)(int32_t)(uint32_t)r->imm;\n',
                       '      s->c = (uint64_t)((int64_t)s->c - (int64_t)r->imm);\n'),
 'joined_place': m('(int64_t)(s.c + li->imm + (kconst ? 0 : ai->imm));', '(int64_t)s.c + (int64_t)li->imm + (kconst ? 0 : (int64_t)ai->imm);'),
 'joined_index': m('      uint64_t rel = (uint64_t)lane[k].disp - (uint64_t)d0;\n', '      uint64_t rel = (uint64_t)(lane[k].disp - d0);\n'),
 'joined_apart': m('      if (lane[k].acon - acon_low >= total) bad = true;\n', '      if ((uint64_t)((int64_t)lane[k].acon - (int64_t)acon_low) >= total) bad = true;\n'),
}
TARGETS = ['build/warmc', 'build/warmc-asan']
OWN = ['warmc-asan', '.toolchain']
SUITES = (('asan', ['./test/run_asan.sh'], {'ASAN_ONLY': 'far_offsets', 'CFLAGS': CFLAGS}),)
