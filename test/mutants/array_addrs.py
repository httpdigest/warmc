"""An address in an array is read before the next safepoint, where the
collector may move the array: opt.c es_use_local lets no array be made real
where its address is taken, which would be an allocation behind the addresses
taken before it; and ir.c ir_no_safepoint_since stops a compile that has one
between an address and what reads it.  Killed by test/native/bytes.wat, whose
calls take two byte arrays, and test/cases_opt/vec_arrays.wat's made, a vector
loop over two arrays."""
O, I = 'src/opt.c', 'src/ir.c'
TAKEN = '    case I_ARRAY_DATA: case I_ELEM_PTR: *elem = true; return true;\n'
PARAM = '    if (at == 0 && !(f->insts[x].op == I_PARAM && f->insts[x].block == bi))\n'
M = {
 'data': (O, [(TAKEN, TAKEN.replace('case I_ARRAY_DATA: ', ''))]),
 'elem': (O, [(TAKEN, TAKEN.replace(' case I_ELEM_PTR:', ''))]),
 # the check looks past where the address was made
 'past_made': (I, [('at > 0 && b->insts[at - 1] != x; at--)', 'at > 0; at--)')]),
 'past_param': (I, [(PARAM, '    if (at == 0)\n')]),
}
EQUIVALENT = {}
SUITES = (('optcases', ['python3', 'test/run_optcases.py', 'vec_arrays'], {}),
          ('native', ['python3', 'test/run_native.py'], {}))
