"""opt.c -- what the most a value can be decides: compares (fold_cmp_most),
that a division or remainder has no sign (pass_div_sign) and that an i32 is
widened without one (pass_ext_sign); and regalloc.inc's w_written, by which
arm64 widens one without a sign for nothing.  Killed by test/cases_opt/
known_most.wat and packed_bits.wat: the answers, the compares that are left,
and what divides and widens."""
O = 'src/opt.c'
def m(old, new, path=O): return (path, [(old, new)])
M = {
 # ---- compares
 'cmp_eq_group': m('in->op == I_EQ ? fold_cmp_never(f, v) : fold_cmp_most(f, v)', 'in->op == I_EQ && fold_cmp_never(f, v)'),
 'cmp_ne_group': m('in->op == I_NE ? fold_cmp_never(f, v) : fold_cmp_most(f, v)', 'in->op == I_NE && fold_cmp_never(f, v)'),
 'cmp_width': m('  const uint64_t all = t == VT_I32 ? 0xffffffffu : ~0ull, sign = (all >> 1) + 1;\n  uint64_t lo = 0, hi =',
                '  const uint64_t all = 0xffffffffu, sign = (all >> 1) + 1;\n  uint64_t lo = 0, hi ='),
 'cmp_sign': m('    if (hi >= sign) { lo = sign; hi = sign - 1; }\n', ''),
 'cmp_order': m('    lo ^= sign; hi ^= sign; c ^= sign;\n', ''),
 # ---- divisions
 'div_off': m('  if (o->strength) TP("div_sign", pass_div_sign(f));\n', ''),
 'div_dividend': m('|| !rp_not_negative(&rp, bi, i, n)) continue;', ') continue;'),
 'div_divisor': m('if (!rp_not_negative(&rp, bi, i, d) || ', 'if ('),
 'div_op': m('in->op = in->op == I_DIVS ? I_DIVU : I_REMU;', 'in->op = I_DIVU;'),
 # ---- widening
 'ext_off': m('  if (o->fold) TP("ext_sign", pass_ext_sign(f));\n', ''),
 'ext_any': m('KB_DEPTH) > 0x7fffffffu)\n        continue;\n      in->op = I_EXTENDU;', 'KB_DEPTH) > 0xffffffffu)\n        continue;\n      in->op = I_EXTENDU;'),
}
# each side of each compare: taken for more, and for less, than it is
for ops, is_, not_ in (('LTU: case I_LTS', 'hi < c', 'lo >= c'), ('LEU: case I_LES', 'hi <= c', 'lo > c'),
                       ('GTU: case I_GTS', 'lo > c', 'hi <= c'), ('GEU: case I_GES', 'lo >= c', 'hi < c')):
    line = '    case I_%s: is = %s; not = %s; break;\n' % (ops, is_, not_)
    other = {'<': '<=', '<=': '<', '>': '>=', '>=': '>'}
    for n, side in (('is', is_), ('not', not_)):
        a, op, b = side.split()
        M['cmp_%s_%s' % (ops[:2].lower(), n)] = m(line, line.replace('%s = %s;' % (n, side), '%s = %s %s %s;' % (n, a, other[op], b)))
WRITES = 'case I_LOAD: case I_FIELD_GET: case I_ARRAY_GET: case I_ARRAY_LEN: case I_CONST:\n      return true;'
for op in 'FIELD_GET', 'ARRAY_GET', 'ARRAY_LEN':
    M['written_' + op.lower()] = m(WRITES, WRITES.replace(' case I_%s:' % op, ''), 'src/regalloc.inc')
SUITES = (('optcases', ['python3', 'test/run_optcases.py', 'known_most', 'packed_bits'], {}),)
