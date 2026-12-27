"""The references a landing pad takes are roots of the call that raises to it
(isel_core.inc note_safepoint).  Killed by run_gc.sh's runs of
test/cases_gc/padroots.wat that collect at every allocation.

Not mutated: that only the references among a pad's params are listed.  A
number that is none names no object: the collector passes it by."""
C = 'src/isel_core.inc'
def m(old, new): return (C, [(old, new)])
M = {
 'pads_off': m('  if (s->at_eh_site) {\n    Block *b = &f->blocks[s->cur_block];\n    for (uint32_t i = 0; i < b->nsuccs; i++) {\n      if (!b->succs[i].eh) continue;\n      Block *pad',
               '  if (0) {\n    Block *b = &f->blocks[s->cur_block];\n    for (uint32_t i = 0; i < b->nsuccs; i++) {\n      if (!b->succs[i].eh) continue;\n      Block *pad'),
 'pads_alone': m('  if (!s->sp_n) return;\n  IrFunc *f = s->f;\n', '  if (!s->sp_n || !s->sp_n[v]) return;\n  IrFunc *f = s->f;\n'),
 'pads_first': m('        add_gcroot(s, first, GCROOT_SLOT(slot_off(s, SLOT_OF(l))));\n      }\n    }\n',
                 '        add_gcroot(s, first, GCROOT_SLOT(slot_off(s, SLOT_OF(l))));\n      }\n      break;\n    }\n'),
 'pads_one': m('        add_gcroot(s, first, GCROOT_SLOT(slot_off(s, SLOT_OF(l))));\n      }\n    }\n',
               '        add_gcroot(s, first, GCROOT_SLOT(slot_off(s, SLOT_OF(l))));\n        break;\n      }\n    }\n'),
}
EQUIVALENT = {
 'pads_alone':
  "what an edge hands its handler counts as live across the call, so a call whose pad takes an object has a root of its own",
}
SUITES = (
    ('gc-O2', ['./test/run_gc.sh'], {'WARMC_FLAGS': '-O2', 'GC_PAUSE_CHECK': '0'}),
    ('gc-O0', ['./test/run_gc.sh'], {'WARMC_FLAGS': '-O0', 'GC_PAUSE_CHECK': '0'}),
)
