"""Functions held only in fields nothing reads (compile.c module_reach's
field_read), by the types that read a field.  Killed by
test/cases_opt/unread_fields.wat's answers and its count of functions left
out."""
C = 'src/compile.c'
def m(old, new): return (C, [(old, new)])
READ = '    if (R->fld[R->fldbase[R->canon[ti]] + k]) return true;\n'
M = {
 'read_by_index': m(READ, READ.replace('R->canon[ti]', 'ti')),
 'marked_by_index': m('rs_push(s, RS_FLD, j->R->fldbase[j->R->canon[ti]] + fk);', 'rs_push(s, RS_FLD, j->R->fldbase[ti] + fk);'),
 'own_type_only': m('    if (!R->m->types[ti].has_super) return false;\n    ti = R->m->types[ti].super;\n', '    return false;\n'),
 'any_field': m(READ, '    for (uint32_t j = 0; j < R->m->types[ti].nfields; j++)\n      if (R->fld[R->fldbase[R->canon[ti]] + j]) return true;\n'),
 'always_read': m('  if (!R->fld) return true;\n', '  return true;\n'),
}
EQUIVALENT = {}
SUITES = (('optcases', ['python3', 'test/run_optcases.py', 'unread_fields'], {}),)
