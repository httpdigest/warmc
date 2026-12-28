"""What a trap is called where two reasons meet: a conversion's stub, which
tells a NaN from a number out of range by the flags it is entered with
(isel.c and isel_x64.c emit_trap), and an array made from a segment, whose
slice is looked at before there is an array (rt/rt.c data_slice, elem_slice,
warmc_array_new_data_w, warmc_array_new_elem_w) -- mutated.  Killed by
run_optcases.py's trunc_kinds and segment_arrays, the x86-64 stub's mutants by
the lines of the first that look at that code; memory.init's and table.init's
use of the slices by the spec's files of the two."""
I, X, R = 'src/isel.c', 'src/isel_x64.c', 'rt/rt.c'
def m(path, *edits): return (path, list(edits))
M = {
 'conv_one': m(I, ('  if (code == TRAP_BAD_CONVERSION) {', '  if (0) {')),
 'conv_turned': m(I, ('R0, R0, TMP0, CC_VS);', 'R0, R0, TMP0, CC_VC);')),
 'conv_code': m(I, ('SF32, TMP0, TRAP_DIV_OVERFLOW);', 'SF32, TMP0, TRAP_DIV_ZERO);')),
 'conv_zero_flag': m(I, ('R0, R0, TMP0, CC_VS);', 'R0, R0, TMP0, CC_LT);')),
 'x64_one': m(X, ('  if (code == TRAP_BAD_CONVERSION) {', '  if (0) {')),
 'x64_turned': m(X, ('B, 0, XCC_NP, X_RCX, TMP1);', 'B, 0, XCC_P, X_RCX, TMP1);')),
 'x64_code': m(X, ('B, 0, TMP1, TRAP_DIV_OVERFLOW);', 'B, 0, TMP1, TRAP_DIV_ZERO);')),
 'data_late': m(R, ("""  const u8 *from = data_slice(INST_OF(vm), seg, so, bytes);
  void *a = gc_alloc(id, ti, bytes, n);
""", """  void *a = gc_alloc(id, ti, bytes, n);
  const u8 *from = data_slice(INST_OF(vm), seg, so, bytes);
""")),
 'data_wraps': m(R, ('data_slice(INST_OF(vm), seg, so, bytes);', 'data_slice(INST_OF(vm), seg, so, (u32)bytes);')),
 'data_len': m(R, ('data_slice(INST_OF(vm), seg, so, bytes);', 'data_slice(INST_OF(vm), seg, so, n);')),
 'data_from': m(R, ('in->md->data_blob + d->blob_off + src : 0;', 'in->md->data_blob + d->blob_off : 0;')),
 'data_first': m(R, ('in->md->data_blob + d->blob_off + src : 0;', 'in->md->data_blob + src : 0;')),
 'data_dropped': m(R, ('!d || in->data_dropped[seg] ? 0 : d->len', '!d ? 0 : d->len')),
 'elem_late': m(R, ("""  u32 from = elem_slice(INST_OF(vm), seg, so, n);
  void *a = gc_alloc(id, ti, (u64)n * ti->body_size, n);
""", """  void *a = gc_alloc(id, ti, (u64)n * ti->body_size, n);
  u32 from = elem_slice(INST_OF(vm), seg, so, n);
""")),
 'elem_from': m(R, ('  return (u32)(e->first + src);', '  return (u32)e->first;')),
 'elem_first': m(R, ('  return (u32)(e->first + src);', '  return (u32)src;')),
 'elem_dropped': m(R, ('in->elem_dropped[seg] ? 0 : e->n, TRAP_TABLE_OOB', 'e->n, TRAP_TABLE_OOB')),
 'elem_trap': m(R, ('in->elem_dropped[seg] ? 0 : e->n, TRAP_TABLE_OOB', 'in->elem_dropped[seg] ? 0 : e->n, TRAP_MEM_OOB')),
 'data_trap': m(R, ('!d || in->data_dropped[seg] ? 0 : d->len, TRAP_MEM_OOB', '!d || in->data_dropped[seg] ? 0 : d->len, TRAP_TABLE_OOB')),
 'init_order': m(R, ("""  arr_range(a, di, n);
  const u8 *from = data_slice(INST_OF(vm), seg, so, n * w);
""", """  const u8 *from = data_slice(INST_OF(vm), seg, so, n * w);
  arr_range(a, di, n);
""")),
 'init_place': m(R, ('mem_move(arr_data(ti, a) + di * w, from, n * w);', 'mem_move(arr_data(ti, a), from, n * w);')),
 'init_width': m(R, ('mem_move(arr_data(ti, a) + di * w, from, n * w);', 'mem_move(arr_data(ti, a) + di * w, from, n);')),
 'put_place': m(R, ('  void **to = (void **)arr_data(ti, a) + di;', '  void **to = (void **)arr_data(ti, a);')),
 'put_from': m(R, ('to[i] = elem_item(in, from + i);', 'to[i] = elem_item(in, from);')),
 'mem_from': m(R, ('  if (n) mem_move(M->base + dst, from, n);', '  if (n) mem_move(M->base + dst, from + 1, n);')),
 'mem_unread': m(R, ('  bounds(dst, n, M ? M->size : 0, TRAP_MEM_OOB);\n  if (n) mem_move(M->base', '  if (n) mem_move(M->base')),
 'table_from': m(R, ('elem_item(in, (u32)(from + i));', 'elem_item(in, from);')),
}
TARGETS = ['build/warmc', 'build/warmrt-macos.a']
SOURCES = ['src', 'rt']
OWN = ['rt', 'warmrt-macos.a', 'testrun', 'spec']
SUITES = (
    ('optcases', ['python3', 'test/run_optcases.py', 'trunc_kinds', 'segment_arrays'], {}),
    ('spec', ['python3', 'test/spec/run.py', '--levels=-O2', '--jobs=1', 'memory_init', 'table_init'], {}),
)
