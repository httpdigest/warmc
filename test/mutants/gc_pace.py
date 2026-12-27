"""What a collection waits for and which thread runs it (rt/rt.c gc_pace,
gc_look, gc_collect_here, gc_hand_over): the trigger by the time a cycle
takes and its bounds, the marking a cycle may do on the program's thread
before the collector's goes on with it, the looks at the heap before the
first cycle, what the program waits for that made too much meanwhile, and
what keeps two threads from beginning a cycle at once -- mutated.  Killed by
run_gc.sh's checks of the runtime's statistics (cases_gc/pace.wat), by the
rows of run_gc_modes.sh that make such cycles by the hundred and verify the
heap after each, by capi/stores.c, whose stores go with a cycle left over,
and by run_cont.sh.  Runs on macOS: the runtimes it builds are macOS's.

Not mutated: that a cycle costs what the cheapest of three did, which evens
out what the clock says while other programs run; that the program waits for
a late cycle no sooner than after 16 MB; and that the thread it has just
started counts as started (gc_conc_on), a window of a few instructions."""
R = 'rt/rt.c'
def m(old, new): return (R, [(old, new)])
def mm(*edits): return (R, list(edits))
M = {
 # ---- what the next cycle waits for
 'pace_off': m('  if (gc_opt_pace) {\n    u64 ran', '  if (0) {\n    u64 ran'),
 'growth': m('  return most < t ? t : most;', '  return t;'),
 'share': m('    if (share > 1u << 20) share = 1u << 20;\n', '    share = 1024;\n'),
 'heals': m(' + ST->gc_healed * GC_HEAL_NS * 1024) /', ') /'),
 'heals_all': m('  ST->gc_healed = heals - ST->gc_heals;', '  ST->gc_healed = heals;'),
 'heals_fast': m('ST->gc_mut.barrier_slow + ST->gc_fast.healed;\n  ST->gc_healed', 'ST->gc_mut.barrier_slow;\n  ST->gc_healed'),
 'after': m('static u64 gc_after(u64 t) { return t + t / 256; }', 'static u64 gc_after(u64 t) { return t; }'),
 'after_look': m('  most = gc_after(most);\n', ''),
 'step': m('    if (step < most) most = step;\n', '    if (t < ST->gc_least) t = ST->gc_least;\n    if (t < most) most = t;\n'),
 'step_least': m('  ST->gc_least *= 2;\n', ''),
 'cost': m(' * share * 100 / gc_opt_cost;', ' * share * 100;'),
 'least': m('    u64 step = ST->gc_least;\n', '    u64 step = 1024;\n'),
 'most': mm(('    while (step < t && step < most) step *= 2;\n', '    while (step < t) step *= 2;\n'),
            ('    if (step < most) most = step;\n', '    most = step;\n')),
 'falls_at_once': m('    if (t < half) t = half;\n', ''),
 'looks_forgotten': m('  ST->gc_made = ST->gc_mut.alloc_since + ST->gc_looked;', '  ST->gc_made = ST->gc_mut.alloc_since;'),
 # ---- what the clock says
 'clock_ran': m('    u64 ran = ST->gc_ran, worked', '    u64 ran = 0, worked'),
 'clock_worked': m(', worked = ST->gc_worked;', ', worked = 0;'),
 'clock_looks': m('  u64 ran = gc_now(ST->gc_mut.alloc_since) - ST->gc_t_on;\n', '  u64 ran = 0;\n'),
 'clock_on': m('  if (!look || ST->gc_ncycles) ST->gc_t_on = gc_now(0);\n', ''),
 'clock_on_look': m('  if (!look || ST->gc_ncycles) ST->gc_t_on = gc_now(0);\n', '  ST->gc_t_on = gc_now(0);\n'),
 'clock_made': m('  ST->gc_t_began = gc_now(ST->gc_mut.alloc_since);\n', '  ST->gc_t_began = gc_now(0);\n'),
 'clock_moved': m('    ST->gc_worked = gc_now(0) - ST->gc_t_began;\n', '    ST->gc_worked = 0;\n'),
 'clock_never': m('  if (!gc_opt_clock) return sys_nanos();\n', '  if (!gc_opt_clock) return 0;\n'),
 'next_never': m('gc_opt_own_work && ST->gc_col.work > gc_opt_own_work,', '0,'),
 'next_always': m('gc_opt_own_work && ST->gc_col.work > gc_opt_own_work,', '1,'),
 # ---- the work of a cycle
 'work_objects': m('  ST->gc_col.work += GC_WORK_OBJ;\n', ''),
 'work_array': m('    ST->gc_col.work += n;\n', ''),
 'work_table': m("""    gc_add_roots(gc_visit_tables(gc_mark_slot_shared));
    gc_mark_conc();""", """    gc_visit_tables(gc_mark_slot_shared);
    gc_mark_conc();"""),
 'work_stack': ('rt/cont.inc', [('      gc_add_roots(cont_stack_words(f));\n', '')]),
 'roots_live': m('(ST->gc_live + ST->gc_col.roots * 8) * gc_opt_growth', 'ST->gc_live * gc_opt_growth'),
 'waited': m('    u64 half = ST->gc_waited / 2;', '    u64 half = ST->gc_trigger / 2;'),
 # ---- a cycle on the program's thread, up to its limit
 'limit_table': m('!limit || gc_visit_tables(0) <= limit;', '1;'),
 'table_lost': m('    if (!tabs) gc_add_roots(gc_visit_tables(gc_mark_slot_shared));\n', ''),
 'limit': m('    if (ST->gc_col.work >= limit) return 0;\n', ''),
 'limit_array': m('    if (h->len > limit - ST->gc_col.work && gc_typeinfo(h->w)->elem_is_ref) return 0;\n', ''),
 'limit_drops': mm(('    u8 *p = ST->gc_grey[ST->gc_col.ngrey - 1];', '    u8 *p = ST->gc_grey[--ST->gc_col.ngrey];'),
                   ('    ST->gc_col.ngrey--;\n    gc_scan_object(p);', '    gc_scan_object(p);')),
 'keeps_mark': m('    if (!done && gc_hand_over(GCH_MARK)) break;\n', ''),
 'keeps_reloc': m(' && gc_hand_over(GCH_RELOC)) break;', ' && 0) break;'),
 'left_wrong': m('gc_hand_over(GCH_MARK)', 'gc_hand_over(GCH_RELOC)'),
 'reloc_wrong': m('gc_hand_over(GCH_RELOC)', 'gc_hand_over(GCH_MARK)'),
 # ---- two threads that begin one
 'two_starts': m('        if (__atomic_load_n(&ST->gc_handed, __ATOMIC_RELAXED)) break;\n', ''),
 'two_takes': m('    from = gc_take_handed();\n    if (from == GCH_NONE) ST->gc_worked = 0;', '    ST->gc_worked = 0;'),
 'on_left': m('  return __atomic_load_n(&ST->gc_handed, __ATOMIC_ACQUIRE) ||\n         __atomic', '  return __atomic'),
 'on_running': m('  return __atomic_load_n(&ST->gc_handed, __ATOMIC_ACQUIRE) ||\n         __atomic_load_n(&ST->gc_cycle_running, __ATOMIC_ACQUIRE);',
                 '  return __atomic_load_n(&ST->gc_handed, __ATOMIC_ACQUIRE);'),
 # ---- a cycle left over by a store that goes
 'left_over': m("""    __atomic_store_n(&ST->gc_handed, (u32)GCH_NONE, __ATOMIC_RELEASE);
""", ''),
 # ---- the program waits
 'wait_never': m('static u64 gc_opt_assist = 150;', 'static u64 gc_opt_assist = 0;'),
 'wait_next': m('  __atomic_store_n(&ST->gc_trigger, gc_most(), __ATOMIC_RELAXED);\n', ''),
 # ---- the looks before the first cycle
 'look_never': m('  if (ST->gc_ncycles || !gc_opt_own_work || gc_opt_stress || all >= most) return 0;',
                 '  if (1 || all >= most) return 0;'),
 'look_again': m('all < most - all ? all : most - all, __ATOMIC_RELAXED);', 'gc_first_trigger, __ATOMIC_RELAXED);'),
 'look_rest': m('all < most - all ? all : most - all, __ATOMIC_RELAXED);', 'all, __ATOMIC_RELAXED);'),
 'look_share': m('  u64 limit = ran / 100 * gc_opt_cost;', '  u64 limit = ~0ull;'),
 'look_cap': m('  if (limit > gc_opt_own_work) limit = gc_opt_own_work;\n', ''),
 'look_flips': m('  if (!look) {\n    ST->gc_mark_epoch', '  if (1) {\n    ST->gc_mark_epoch'),
 'look_colour': mm(('  w->gc_good = GC_C_M0;\n  w->gc_fast.good = GC_C_M0;\n  w->gc_badmask = GC_C_M1 | GC_C_R;',
                    '  w->gc_good = GC_C_R;\n  w->gc_fast.good = GC_C_R;\n  w->gc_badmask = GC_C_M0 | GC_C_M1;')),
 'look_marking': m('    if (!done && look) {\n      ST->gc_fast.marking = 0;\n', '    if (!done && look) {\n'),
 'look_phase': m('      __atomic_store_n(&ST->gc_phase, GCPH_IDLE, __ATOMIC_RELEASE);\n      ST->gc_nlooks++;', '      ST->gc_nlooks++;'),
 # ---- the table of what moved, in the last one's memory
 'table_zero': m('    gc_zero((u8 *)t, slots * 16);\n', ''),
 'table_small': m('  if (t && ST->gc_fwd_dead_slots >= slots &&', '  if (t &&'),
 # ---- the settings
 'min_paces': m('  if (rt_getenv("WARMC_GC_MIN_KB")) gc_opt_pace = 0;\n', ''),
 'cost_none': m('  if (!gc_opt_cost) gc_opt_pace = 0;\n', '  if (!gc_opt_cost) gc_opt_cost = 1;\n'),
 'first_wraps': m('(first_kb < 1u << 30 ? first_kb : 1u << 30) * 1024ull;', 'first_kb * 1024;'),
}
EQUIVALENT = {
 'look_marking': 'before the first cycle every reference wears the good colour, and only the barrier of one '
                 'that does not asks whether a mark is on',
 'look_phase': 'the same; and what else a mark changes for the program, an object born marked, the next '
               "mark's start undoes",
}
TARGETS = ['build/warmc', 'jit', 'build/warmrt-macos.a']
SOURCES = ['src', 'rt']
OWN = ['rt', 'warmrt-macos.a', 'testrun']
SUITES = (
    ('gc', ['./test/run_gc.sh'], {'WARMC_FLAGS': '-O2', 'GC_PAUSE_CHECK': '0'}),
    ('modes', ['./test/run_gc_modes.sh'],
     {'GC_MODES_JOBS': '3', 'GC_MODES_ONLY': 'paced left left-O0 left-reloc left-midway left-jitter looks'}),
    ('capi', ['python3', 'test/capi/run.py'], {}),
    ('cont', ['./test/run_cont.sh'], {}),
)
