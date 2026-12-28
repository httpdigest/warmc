"""An address in an array is read before the next safepoint, where the
collector may move the array: opt.c es_use_local lets no array be made real
where its address is taken, which would be an allocation behind the addresses
taken before it; and ir.c ir_no_safepoint_since stops a compile that has one
between an address and what reads it.  Killed by test/native/bytes.wat, whose
calls take two byte arrays."""
O, I = 'src/opt.c', 'src/ir.c'
M = {
 'data': (O, [('    case I_ARRAY_DATA: *elem = true; return true;\n', '')]),
 # the check looks past where the address was made
 'past_made': (I, [('at > 0 && b->insts[at - 1] != x; at--)', 'at > 0; at--)')]),
}
EQUIVALENT = {}
SUITES = (('native', ['python3', 'test/run_native.py'], {}),)
