"""regalloc.inc mark_recompute: what a value is made of must be live where a
read makes it again.  Killed by test/cases_opt/recompute_live.wat's answers and
counts."""
RA = 'src/regalloc.inc'
COVERS = '''\
      c_ = G_->lo <= (p) && ((strict) ? (p) < G_->hi : (p) <= G_->hi);          \\
    }                                                                           \\
'''
BOTH = '''\
      if (!RC_COVERS(x_, (p), strict) ||                                        \\
          (y_ != REF_NONE && !RC_COVERS(y_, (p), strict)) ||                    \\
'''
M = {
 # without ranges, wherever the span goes
 'span': (RA, [(COVERS, COVERS + '''\
    if (!I_->rcount) c_ = I_->start <= (p) && (p) < I_->end;                    \\
''')]),
 # a range that ends too early, or that begins too late
 'behind': (RA, [('c_ = G_->lo <= (p) && ((strict) ? (p) < G_->hi : (p) <= G_->hi);          ',
                  'c_ = G_->lo <= (p) + 0 * (strict);                                        ')]),
 'ahead': (RA, [('c_ = G_->lo <= (p) && ((strict) ? (p) < G_->hi : (p) <= G_->hi);          ',
                 'c_ = ((strict) ? (p) < G_->hi : (p) <= G_->hi);                           ')]),
 # one register's life asked for only
 'second_only': (RA, [(BOTH, '''\
      if ((y_ != REF_NONE && !RC_COVERS(y_, (p), strict)) ||                    \\
''')]),
 'first_only': (RA, [(BOTH, '''\
      if (!RC_COVERS(x_, (p), strict) ||                                        \\
''')]),
 # none made again, or none where its register is live
 'never': (RA, [('    bool c_ = false;                                                            \\\n    for (uint32_t y_ = 0; y_ < I_->rcount && !c_; y_++) {',
                 '    bool c_ = false;                                                            \\\n    for (uint32_t y_ = 1; y_ < I_->rcount && !c_; y_++) {')]),
}
EQUIVALENT = {}
SUITES = (('optcases', ['python3', 'test/run_optcases.py', 'recompute_live'], {}),)
