"""Two imports that may be one memory or one global (opt.c mem_may_be,
global_may_be, global_twins): in every pass that keeps what it knows of
either, and only where the component's links do not tell them apart (clink.c
plan_imports_apart).  Killed by test/cases_opt/twin_imports.wat, whose calls
of the twin instance are wrong where a pass misses a write through the other
name, and whose counts fall where two that are apart are taken for one."""
P, L, R, H = 'src/opt.c', 'src/clink.c', 'src/parse.c', 'src/warmc.h'
MEM = '''  return a == b || (!m->imports_apart && a < m->nmemories && b < m->nmemories &&
                    m->memories[a].imported && m->memories[b].imported &&
                    m->memories[a].index64 == m->memories[b].index64);
'''
SHARED = '  return !m->imports_apart && m->globals[g].imported && m->globals[g].mutable_;\n'
GLOB = '''  return a == b || (global_shared(m, a) && global_shared(m, b) &&
                    global_sort(m->globals[a].type) == global_sort(m->globals[b].type));
'''
TWINS = '  return m->mut_imports[global_sort(m->globals[g].type)] & ~(g < 64 ? (uint64_t)1 << g : 0);\n'
MARK = '''  *mask |= global_twins(m, g);
  if (global_shared(m, g) && m->mut_imports_past[global_sort(m->globals[g].type)]) *any = true;
'''
VALUE = '''    if (si->site_glob[k] != SP_ANY_GLOBAL && !global_may_be(f->m, si->site_glob[k], g)) continue;
'''
KNOWN = '    if (si->site_glob[k] != g) return REF_NONE;\n'
LOOP = '''        if (in->op != I_GLOBAL_GET && in->op != I_GLOBAL_SET) continue;
        uint32_t g = (uint32_t)in->imm;
        /* what it may be besides is touched here as by a call */
        callmask |= global_twins(f->m, g);
'''
HOIST = '''          for (uint32_t g = 0; g < f->m->nimported_globals; g++)
            if (global_may_be(f->m, (uint32_t)gi->imm, g)) gsetbuf[g] = 1;
'''
MASK = '''      if (mut && m->nimported_globals < 64)
        m->mut_imports[global_sort(vt)] |= (uint64_t)1 << m->nimported_globals;
      else if (mut)
        m->mut_imports_past[global_sort(vt)] = true;
'''
SORT = 'static inline uint32_t global_sort(ValType t) { return vt_is_ref(t) ? 5u : VT_I32 - t; }\n'
CHASE = '    while (k < m->nimports && (m->imports[k].kind != d->sort || before--)) k++;\n'
HOME = '      return (uint64_t)d->inst << 32 | index << 1 | (d->sort == EK_GLOBAL);\n'
EACH = '''  for (uint32_t i = 0; i < p->ninsts && apart; i++) {
    if (p->insts[i].module != mi) continue;
'''
KINDS = '      if (sort == EK_MEM || (sort == EK_GLOBAL && m->globals[g++].mutable_))\n'
QSORT = '    qsort(home, n, sizeof *home, cmp_u64);\n'
APART = '    p->modules[i].m->imports_apart = plan_imports_apart(p, i);\n'
M = {
 'mem_never': (P, [(MEM, '  (void)m;\n  return a == b;\n')]),
 'mem_apart': (P, [(MEM, MEM.replace('!m->imports_apart && ', ''))]),
 'mem_own_a': (P, [(MEM, MEM.replace('m->memories[a].imported && ', ''))]),
 'mem_own_b': (P, [(MEM, MEM.replace('m->memories[b].imported &&', ''))]),
 'mem_index64': (P, [(MEM, MEM.replace('m->memories[a].index64 == m->memories[b].index64', 'true'))]),
 'mem_field_a': (P, [(MEM, MEM.replace('a < m->nmemories && ', ''))]),
 'mem_field_b': (P, [(MEM, MEM.replace('b < m->nmemories &&', ''))]),
 'may_alias': (P, [('  if (!mem_may_be(f->m, mem_a, mem_b)) return false;\n', '  if (mem_a != mem_b) return false;\n')]),
 'key_may_alias': (P, [('  if (!mem_may_be(m, mem, mem_b)) return false;\n', '  if (mem != mem_b) return false;\n')]),
 'vec_groups': (P, [('      if (!mem_may_be(f->m, A->mem, Bg->mem)) continue;\n', '      if (A->mem != Bg->mem) continue;\n')]),
 'glob_apart': (P, [(SHARED, SHARED.replace('!m->imports_apart && ', ''))]),
 'glob_own': (P, [(SHARED, SHARED.replace('m->globals[g].imported && ', ''))]),
 'glob_const': (P, [(SHARED, SHARED.replace(' && m->globals[g].mutable_', ''))]),
 'glob_never': (P, [(GLOB, '  return a == b;\n')]),
 'glob_types': (P, [(GLOB, GLOB.replace('global_sort(m->globals[a].type) == global_sort(m->globals[b].type)', 'true'))]),
 'twins_never': (P, [(TWINS, '  return 0;\n')]),
 'twins_itself': (P, [(TWINS, TWINS.replace(' & ~(g < 64 ? (uint64_t)1 << g : 0)', ''))]),
 'mark_mask': (P, [(MARK, MARK.replace('  *mask |= global_twins(m, g);\n', ''))]),
 'mark_past': (P, [(MARK, MARK.replace('  if (global_shared', '  if (false && global_shared'))]),
 'mark_past_own': (P, [(MARK, MARK.replace('global_shared(m, g) && ', ''))]),
 'mark_past_type': (P, [(MARK, MARK.replace(' && m->mut_imports_past[global_sort(m->globals[g].type)]', ''))]),
 'value_other': (P, [(VALUE, VALUE.replace('!global_may_be(f->m, si->site_glob[k], g)', 'si->site_glob[k] != g'))]),
 'value_of_other': (P, [(KNOWN, '    if (si->site_val[k] == REF_NONE) return REF_NONE;\n')]),
 'dse_read': (P, [('        live &= ~global_twins(f->m, g);\n', '')]),
 'memopt_set': (P, [('        gok &= ~global_twins(f->m, g);\n', '')]),
 'gssa_twins': (P, [('  uint64_t want = reads & writes & ~twins;\n', '  uint64_t want = reads & writes;\n')]),
 'gloop_none': (P, [(LOOP, LOOP.replace('        callmask |= global_twins(f->m, g);\n', ''))]),
 'gloop_sets': (P, [(LOOP, LOOP.replace('in->op != I_GLOBAL_GET && ', ''))]),
 'gloop_exit': (P, [('    if (in->op == I_GLOBAL_GET && global_may_be(f->m, (uint32_t)in->imm, gidx)) return true;\n',
                     '    if (in->op == I_GLOBAL_GET && (uint32_t)in->imm == gidx) return true;\n')]),
 'hoist_set': (P, [(HOIST, '')]),
 'parse_mask': (R, [(MASK, MASK.replace('|= (uint64_t)1 << m->nimported_globals', '|= 0'))]),
 'parse_edge': (R, [(MASK, MASK.replace('< 64', '< 63'))]),
 'parse_past': (R, [(MASK, MASK.replace('= true', '= false'))]),
 'parse_const': (R, [(MASK, MASK.replace('mut && ', ''))]),
 'parse_past_const': (R, [(MASK, MASK.replace('else if (mut)', 'else'))]),
 'sort_all': (H, [(SORT, SORT.replace('vt_is_ref(t) ? 5u : VT_I32 - t', '(void)t, 0'))]),
 'sort_refs': (H, [(SORT, SORT.replace('vt_is_ref(t) ? 5u : VT_I32 - t', 'vt_is_ref(t) ? 0u : VT_I32 - t'))]),
 'links_never': (L, [(APART, '')]),
 'links_always': (L, [(APART, APART.replace('plan_imports_apart(p, i)', 'true'))]),
 'links_first': (L, [(EACH, EACH + '    if (i && p->insts[i - 1].module == mi) continue;\n')]),
 'links_mems': (L, [(KINDS, KINDS.replace('sort == EK_MEM || ', ''))]),
 'links_globals': (L, [(KINDS, KINDS.replace('sort == EK_MEM || (sort == EK_GLOBAL && m->globals[g++].mutable_)', 'g += 0, sort == EK_MEM'))]),
 'links_const': (L, [(KINDS, KINDS.replace('m->globals[g++].mutable_', 'm->globals[g++].type'))]),
 'links_near': (L, [(QSORT, '')]),
 'home_kind': (L, [(HOME, HOME.replace(' | (d->sort == EK_GLOBAL)', ''))]),
 'home_index': (L, [(HOME, HOME.replace(' | index << 1', ''))]),
 'home_inst': (L, [(HOME, HOME.replace('(uint64_t)d->inst << 32', '0'))]),
 'home_first': (L, [(CHASE, CHASE.replace(' || before--', ''))]),
 'home_none': (L, [(CHASE, '    k = m->nimports;\n    (void)before;\n')]),
 'home_once': (L, [('    d = &in->binds[k];\n  }\n', '    d = &in->binds[k];\n    return (uint64_t)d->inst << 32 | m->exports[0].index;\n  }\n')]),
}
EQUIVALENT = {}
SUITES = (('optcases', ['python3', 'test/run_optcases.py', 'twin_imports'], {}),)
