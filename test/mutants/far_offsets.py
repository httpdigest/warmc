"""How far two accesses from one root are apart (opt.c places_apart), and a
load from the frame of a function its loop calls (inst_hoistable): every
comparison, the widths in them, and the way round the 32-bit space.  Killed
by test/cases_opt/far_offsets.wat's answers, and by its counts for what no
longer goes as far as it may.  That the sums themselves are not signed ones
is test/mutants/signed_sums.py's."""
O = 'src/opt.c'
def m(old, new): return (O, [(old, new)])
APART = '  if (d < wb || e < wa) return false;\n  return (d < e ? d : e) + (wa > wb ? wa : wb) <= 0x100000000ull;\n'
def a(old, new):
    assert APART.count(old) == 1
    return m(APART, APART.replace(old, new))
FRAME = '      if (!clear_of_frame((int64_t)((uint64_t)loff + in->imm - (uint64_t)lf->frame_base),\n'
M = {
 'above': a('d < wb || ', ''),
 'above_width': a('d < wb', 'd < wa'),
 'above_strict': a('d < wb', 'd <= wb'),
 'below': a(' || e < wa', ''),
 'below_width': a('e < wa', 'e < wb'),
 'below_strict': a('e < wa', 'e <= wa'),
 'round': a('return (d < e ? d : e) + (wa > wb ? wa : wb) <= 0x100000000ull', 'return true'),
 'round_width': a('(wa > wb ? wa : wb)', '(wa < wb ? wa : wb)'),
 'round_strict': a('<= 0x100000000ull', '< 0x100000000ull'),
 'round_far': a('(d < e ? d : e)', '(d < e ? e : d)'),
 'frame_base': m(FRAME, '      if (!clear_of_frame((int64_t)((uint64_t)loff + in->imm),\n'),
 'frame_any': m(FRAME + '                          1u << lsz, lf->lo, lf->hi))\n        return false;\n', ''),
}
EQUIVALENT = {}
SUITES = (('optcases', ['python3', 'test/run_optcases.py', 'far_offsets'], {}),)
