"""What a reference's type claims of the value -- that it is no null, that it
is a $Q -- is true wherever the value is made: the conversions, selects and
externrefs LICM moves (opt.c gc_claim_holds_at, inst_hoistable; ir.h
ir_op_retypes), the null facts a cast's check gives (gc_nonnull_in) and a
type (gc_typed_nonnull), the fields of an object that may be none and what an
exception edge hands on (pass_escape); and that a conversion takes no
instruction (codegen.c free_converts).  Killed by the answers of
test/cases_opt/claims.wat and eh_objects.wat, by claims' shapes, and by the
program that tests what was taken for granted (run_optcases.py's checked
one)."""
F = 'src/opt.c'
def m(old, new): return (F, [(old, new)])
HOIST = '  if (ir_op_retypes(in->op)) return gc_claim_holds_at(f, v, preheader);'
NULLS = ('  for (uint32_t k = 0; k < of && !vt_nullable(to); k++)\n'
         '    if (!gc_nonnull_at(f, ir_resolve(f, ir_args(f, v)[k]), target, f->blocks[target].ninsts))\n'
         '      return false;\n')
CAST = ('          if ((ti->op == I_REF_TEST || ti->op == I_REF_SLOT) && ti->nargs == 1 &&\n'
        '              !(RTEST_KIND(ti->imm) & RTK_NULLABLE) && gc_ref_root(f, ir_args(f, t)[0]) == r)\n'
        '            return true;\n')
M = {
 # a conversion out of a loop
 'claim_off': m(HOIST, '  if (ir_op_retypes(in->op)) return true;'),
 'claim_never': m(HOIST, '  if (in->op == I_REF_CONVERT) return false;'),
 'claim_select': m(HOIST, HOIST.replace('(ir_op_retypes(in->op))', '(ir_op_retypes(in->op) && in->op != I_SELECT)')),
 'claim_select_never': m(HOIST, '  if (in->op == I_SELECT && vt_is_ref((ValType)in->type)) return false;\n' + HOIST),
 'claim_extern': m(HOIST, HOIST.replace('(ir_op_retypes(in->op))',
                                        '(in->op == I_REF_CONVERT || in->op == I_SELECT)')),
 'claim_extern_never': m(HOIST, '  if (in->op == I_ANY_OF_EXTERN || in->op == I_EXTERN_OF_ANY) return false;\n' + HOIST),
 'claim_second': m('  uint32_t of = f->insts[v].op == I_SELECT ? 2 : 1;', '  uint32_t of = 1;'),
 'claim_null': m(NULLS, ''),
 'claim_nullable': m(NULLS, NULLS.replace('!vt_nullable(to)', 'vt_nullable(to)')),
 'claim_top': m(NULLS, NULLS.replace('f->blocks[target].ninsts))', '0))')),
 'claim_type': m('  return f->insts[v].op != I_REF_CONVERT || gc_convert_holds_at(f, v, target);\n}', '  return true;\n}'),
 # what a type says of null
 'typed_off': m('    if (vt_is_ref(t) && !vt_nullable(t)) return true;\n    if (hop == 8',
                '    if (hop == 8'),
 'typed_null': m('    if (vt_is_ref(t) && !vt_nullable(t)) return true;\n    if (hop == 8',
                 '    if (vt_is_ref(t)) return true;\n    if (hop == 8'),
 'typed_root': m('    if (hop == 8 || in->op != I_REF_CONVERT || in->nargs != 1) return false;\n'
                 '    r = ir_resolve(f, ir_args(f, r)[0]);\n  }\n}',
                 '    if (hop == 8 || in->op != I_REF_CONVERT || in->nargs != 1) return false;\n'
                 '    return false;\n  }\n}'),
 'typed_access': m('            bool known = gc_typed_nonnull(f, ir_args(f, v)[0]);\n'
                   '            for (uint32_t k = 0; k < counts[bi] && !known; k++)\n'
                   '              known = sets[bi][k] == obj;\n            if (known) {\n',
                   '            bool known = false;\n'
                   '            for (uint32_t k = 0; k < counts[bi] && !known; k++)\n'
                   '              known = sets[bi][k] == obj;\n            if (known) {\n'),
 'typed_trap': m('            bool known = gc_typed_nonnull(f, ir_args(f, v)[0]);\n'
                 '            for (uint32_t k = 0; k < counts[bi] && !known; k++)\n'
                 '              known = sets[bi][k] == obj;\n            if (known && nt_on) {\n',
                 '            bool known = false;\n'
                 '            for (uint32_t k = 0; k < counts[bi] && !known; k++)\n'
                 '              known = sets[bi][k] == obj;\n            if (known && nt_on) {\n'),
 'typed_hoist': m('  if (idx == REF_NONE && gc_typed_nonnull(f, ir_args(f, v)[0])) return true;\n', ''),
 'typed_elem': m('  if (idx == REF_NONE && gc_typed_nonnull(f, ir_args(f, v)[0])) return true;\n',
                 '  if (gc_typed_nonnull(f, ir_args(f, v)[0])) return true;\n'),
 # what a cast's check says of null
 'cast_off': m(CAST, ''),
 'cast_nullable': m(CAST, CAST.replace('!(RTEST_KIND(ti->imm) & RTK_NULLABLE) && ', '')),
 'cast_other': m(CAST, CAST.replace(' && gc_ref_root(f, ir_args(f, t)[0]) == r)', ')')),
 # and the converted reference is the one it was made of
 'free_off': ('src/codegen.c', [('  if (opt->regalloc) free_converts(f);\n', '')]),
 # an object that may be none
 'field_type': m('          if (obj[c].nullable && vt_is_ref(t)) t = vt_ref(true, vt_heap(t));\n', ''),
 'field_read': m('            if (vt_is_ref(rt) && !vt_nullable(rt) && vt_is_ref(vt) && vt_nullable(vt)) {',
                 '            if (0) {'),
 # one an exception edge hands on
 'pad_foreign': m('              if (!forg[P]) { forg[P] = 1; again = true; }\n              continue;\n',
                  '              continue;\n'),
 'pad_escapes': m('          if (c >= 0) es_escape(&obj[c], ESW_PAD);\n        }\n        continue;',
                  '          (void)c;\n        }\n        continue;'),
}
EQUIVALENT = {}
SUITES = (('optcases', ['python3', 'test/run_optcases.py', 'claims', 'eh_objects'], {}),)
