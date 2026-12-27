"""Functions that box an integer and keep some of the boxes (src/boxfn.c),
the op a call of one is (I_BOX: ir_build.c box_site), what escape analysis
and folding answer from the number (opt.c pass_escape, fold_box_read,
box_field), and the calls made of those left (opt.c box_expand, inline.c
pass_inline_boxes).  Killed by test/cases_opt/boxes.wat and boxes_open.wat
-- answers, the count of functions taken, shapes -- and by test/capi/api.c's
test_boxes, which calls in after a trap between two boxes."""
B, O, L, I = 'src/boxfn.c', 'src/opt.c', 'src/ir_build.c', 'src/inline.c'
def m(old, new, path=B): return (path, [(old, new)])
def no(why): return '    bx_no(x, "%s");' % why
M = {
 # ---- what F may do besides
 'effects': m('  if (r.k == V_ANY && x->end == X_ON && !ir_is_pure(in)) return bx_no(x, ir_op_name(in->op));\n', ''),
 'own_touch': m('      if (touch[in->imm] != x->fi || exported[in->imm]', '      if (exported[in->imm]'),
 'own_export': m('      if (touch[in->imm] != x->fi || exported[in->imm]', '      if (touch[in->imm] != x->fi'),
 'own_null': m('          G->init.n != 1 || G->init.ins[0].op != IOP_REF_NULL)', '          G->init.n != 1)'),
 'calls_itself': m('  if (in->imm == x->fi) return bx_no(x, "a call of itself");\n', ''),
 # ---- what a field others write starts as
 'starts': m('      else all = bx_starts_known(x, r, n, j) && (!truth || bx_of_truth(x, r, n, j));\n',
             '      else if (truth) all = bx_of_truth(x, r, n, j);\n'),
 'starts_int': m('    if (was != V_INT && was != V_ARG &&', '    if (was != V_ARG &&'),
 'starts_arg': m('    if (was != V_INT && was != V_ARG &&', '    if (was != V_INT &&'),
 'starts_null': m(' && was != V_NULL && was != V_GLOBAL) return false;', ' && was != V_GLOBAL) return false;'),
 'starts_global': m(' && was != V_NULL && was != V_GLOBAL) return false;', ' && was != V_NULL) return false;'),
 'starts_any': m(' && was != V_NULL && was != V_GLOBAL) return false;',
                   ' && was != V_NULL && was != V_GLOBAL && was != V_ANY) return false;'),
 'starts_new': m(' && was != V_NULL && was != V_GLOBAL) return false;',
                   ' && was != V_NULL && was != V_GLOBAL && was != V_NEW) return false;'),
 'starts_kept': m(' && was != V_NULL && was != V_GLOBAL) return false;',
                    ' && was != V_NULL && was != V_GLOBAL && was != V_KEPT) return false;'),
 'starts_elem': m(' && was != V_NULL && was != V_GLOBAL) return false;',
                    ' && was != V_NULL && was != V_GLOBAL && was != V_ELEM) return false;'),
 'starts_trap': m('    if (r[k].cls == C_TRAP) continue;\n    uint8_t was =', '    uint8_t was ='),
 # ---- what it keeps
 'global_over': m('  if (s->set || (s->arr ? s->was : x->boxwas) != NUL) { bx_no(x, "a global written over"); return; }\n', ''),
 'some_of_two': m('  if (n && n < x->nboxes) bx_no(x, "one box kept of several");\n', ''),
 'elem_two': m('  if (s->placed && s->c != c) { bx_no(x, "two elements for one number"); return NULL; }\n', ''),
 'elem_bounds': m('  if (!in.bits) { bx_trap(x, TRAP_ARRAY_OOB); return NULL; }\n', ''),
 'elem_over': m('      if (s->eset || (A(0).k != V_NEW && s->ewas != NUL)) return bx_no(x, "an element written over");\n', ''),
 'array_kept': m('      bx_no(x, "a box in an array it does not keep");', '      ;'),
 # ---- one box a number, whatever it finds
 'same_class': m('      (x->r.cls != cls || x->r.kept != kept || (cls == C_TRAP && x->r.code != x->code)))',
                 '      (cls == C_TRAP && x->r.code != x->code))'),
 'null_box': m('    if (bx_nonnull(x, ret) == 0) bx_no(x, "a null box");\n', ''),
 'both_ways': m('    x->way[x->nway - 1] = 1;\n', '    return true;\n'),
 'field_known': m('    x->known[j] = !x->t->fields[j].mutable_ || module_field_unwritten(m, x->ti, j);', '    x->known[j] = true;'),
 'field_unwritten': m('    x->known[j] = !x->t->fields[j].mutable_ || module_field_unwritten(m, x->ti, j);',
                      '    x->known[j] = !x->t->fields[j].mutable_;'),
 'note_first': m('    if (!x->r.has || !bx_same(x->r.fld[j], b->fld[j]))\n', '    if (!x->r.has)\n'),
 'note_last': m('      x->r.fld[j] = x->r.has ? (Val){ .k = V_ANY } : b->fld[j];', '      x->r.fld[j] = b->fld[j];'),
 'global_first': m('one && (!s->has || bx_same(s->box[j], f)) ? f : (Val){ .k = V_ANY };',
                   'one && (!s->has || bx_same(s->box[j], f)) ? f : s->has ? s->box[j] : (Val){ .k = V_ANY };'),
 'global_last': m('one && (!s->has || bx_same(s->box[j], f)) ? f : (Val){ .k = V_ANY };', 'one ? f : (Val){ .k = V_ANY };'),
 'global_many': m('    bool one = f.k == V_INT || f.k == V_NULL || f.k == V_GLOBAL;\n    s->box', '    bool one = true;\n    s->box'),
 # ---- over all numbers
 'one_trap': m('      if (b->trap && b->trap != r[k].code) return "two kinds of trap";\n', ''),
 'one_piece': m('  if (!nbox || hi - lo + 1 != nbox) return "traps between two boxes";\n', ''),
 'truth_unknown': m(' && (!truth || bx_of_truth(x, r, n, j));', ';'),
 'truth_starts': m('      else all = bx_starts_known(x, r, n, j) && (!truth || bx_of_truth(x, r, n, j));\n',
                   '      else all = truth ? bx_of_truth(x, r, n, j) : bx_starts_known(x, r, n, j);\n'),
 'truth_made': m('    if (f.k != V_INT && f.k != V_NULL && f.k != V_GLOBAL) return false;\n', ''),
 'truth_differs': m('    if (was.k != V_ANY && !bx_same(was, f)) return false;\n', ''),
 'truth_strict': m('    if (r[k].lo <= 0 && r[k].hi >= 0) continue;\n    Val f', '    Val f'),
 'truth_kept': m('        ok = r[k].cls != C_ELEM && r[k].cls == t->cls && r[k].kept == t->kept;', '        ok = true;'),
 'truth_value': m('    uint64_t want = truth ? r[k].lo != 0 || !one : (uint64_t)r[k].lo;', '    uint64_t want = (uint64_t)r[k].lo;'),
 'arg_offset': m("    if (f.k == V_ARG && !one && !truth) arg = arg && f.c == 0 && f.t == x->at;",
                 "    if (f.k == V_ARG && !one && !truth) arg = arg && f.t == x->at;"),
 # ---- ranges of the number
 'cut_wrap': m('  if (x->r.hi + c > top) return bx_cut(x, top + 1 - c);\n', ''),
 'cut_unsigned': m('      x->r.lo + a.c < 0 && x->r.hi + a.c >= 0)\n    return bx_cut(x, -a.c);',
                   '      0)\n    return bx_cut(x, -a.c);'),
 'cut_equal': m('    return bx_cut(x, at == x->r.lo ? at + 1 : at);', '    return bx_int(VT_I32, op == I_NE);'),
 'low_bits': m('    if (w.k == V_INT && w.bits && !(w.bits & (w.bits + 1)) && bx_signed(t, w.bits) > 0) {\n'
               '      int in = bx_within(x, v, 0, (Wide)w.bits);',
               '    if (w.k == V_INT && w.bits && !(w.bits & (w.bits + 1)) && bx_signed(t, w.bits) > 0) {\n      int in = 1;'),
 'wrap_in': m('      case I_WRAP: case I_EXT32S: in = bx_within(x, a, INT32_MIN, INT32_MAX); break;',
              '      case I_WRAP: case I_EXT32S: in = 1; break;'),
 # ---- a trap between two boxes
 'torn_exact': m('  if (x->o->exact_trap) bx_no(x, "a trap could leave one box of several");\n  return x->o->exact_trap;',
                 '  return false;'),
 'torn_check': m('      if (bx->torn) {', '      if (0 && bx->torn) {', O),
 'torn_call': m('  if (bx_may_trap(x)) return (Val){ .k = V_ANY };\n  return bx_run(', '  return bx_run('),
 # ---- a call of one
 'site_off': m('  if (bx->trap && (low || high)) {', '  if (0 && bx->trap && (low || high)) {', L),
 'site_low': m('    IrOp op = low ? I_GES : I_LES;', '    IrOp op = I_LES;', L),
 'site_high': m('    IrOp op = low ? I_GES : I_LES;', '    IrOp op = I_GES;', L),
 'site_both': m('      op = I_LEU;', '      op = I_LTU;', L),
 'site_truth': m('  if (bx->truth) {', '  if (0 && bx->truth) {', L),
 # ---- its fields
 'read_signed': m('  if (sgn) return emit_before(f, bi, idx, bits == 8 ? I_EXT8S : I_EXT16S, VT_I32, &x, 1, 0);\n', '', O),
 'read_narrow': m('  if (!bits) return x;\n  if (sgn)', '  return x;\n  if (sgn)', O),
 'read_unknown': m('  return j != UINT32_MAX && b->fld[j].kind != BOXF_UNKNOWN ? j : UINT32_MAX;', '  return j;', O),
 # ---- which box it is
 'eq_local': m('    case I_EQ: case I_NE: return in->nargs == 2 && !o->nullable && !o->box;',
               '    case I_EQ: case I_NE: return in->nargs == 2 && !o->nullable;', O),
 'write_local': m('        return in->op == I_FIELD_GET && box_field_at(m, o->box, in->imm) != UINT32_MAX;',
                  '        return in->op == I_FIELD_SET || box_field_at(m, o->box, in->imm) != UINT32_MAX;', O),
 'merge_other': m('             obj[c].box != o.box || obj[c].dead_only)) {', '             obj[c].dead_only)) {', O),
 # ---- that they go
 'escape_off': m('  if (round_lacks(f, 11, allocs, 3)) return false;', '  if (round_lacks(f, 11, allocs, 2)) return false;', O),
 'fold_off': m('((in->op == I_FIELD_GET && fold_box_read(f, bi, &i, v)) || gc_fold_known(f, v))', '(gc_fold_known(f, v))', O),
 'class_off': m('    if (in->op == I_BOX) {\n      *ti = module_box(m, in->imm)->ti;\n      return true;\n    }\n', '', O),
 # ---- F's own body beside the boxes (not mutated: inline.c inl_box_early,
 # which keeps a devirtualized call of F out of the way until every I_BOX is
 # a call.  Without it the passes would follow what F's globals hold through
 # an I_BOX, which writes them; no case was found where that goes wrong)
 'inline_off': m('    if (!o->inl || round >= BOX_ROUNDS || !pass_inline_boxes(f, o)) continue;', '    continue;', O),
 # (without an end the compile of boxf and boxg has none)
 'rounds_open': m('    if (!o->inl || round >= BOX_ROUNDS || ', '    if (!o->inl || ', O),
}
EQUIVALENT = {
 'starts_new': 'only a fresh box can hold another of its own path, and no pass makes a fresh box twice or answers a '
               'read of a field that others write: refused since nothing needs it',
 'starts_elem': 'an element a path holds without having found a box there is null: only F writes it, for that number',
}
SUITES = (('optcases', ['python3', 'test/run_optcases.py', 'boxes', 'boxes_open'], {}),
          ('capi', ['python3', 'test/capi/run.py'], {}))
TARGETS = ['build/warmc', 'jit']
