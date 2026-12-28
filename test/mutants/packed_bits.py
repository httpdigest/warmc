"""ir.c -- what is known of the bits of an i8 or i16 read of a struct or an
array and of an array's length: the most it can be (ir_value_max), which bits
can be set (kb_compute) and how many are copies of its sign (sign_ge).  Killed
by test/cases_opt/packed_bits.wat: each function's masks, extensions and
compares, and the answers."""
P = 'src/ir.c'
def m(old, new): return (P, [(old, new)])
READ = 'case I_LOAD: case I_FIELD_GET: case I_ARRAY_GET: {\n'
MAX = '''      uint32_t size = (uint32_t)MEMF_SIZE(in->imm2);
      if (in->imm2 & MEMF_SIGNED) return all;
'''
KB = '''      uint32_t size = (uint32_t)MEMF_SIZE(in->imm2);
      if ((in->imm2 & MEMF_SIGNED) || size >= 3) return all;
'''
SG = '''      uint32_t bits = 8u << MEMF_SIZE(in->imm2);
'''
LEN = '    case I_ARRAY_LEN: return ARRAY_MAX_LEN;\n'
M = {}
for n, body in ('max', MAX), ('bits', KB), ('sign', SG):
    M[n + '_field'] = m(READ + body, READ.replace(' case I_FIELD_GET:', '') + body)
    M[n + '_elem'] = m(READ + body, READ.replace(' case I_ARRAY_GET:', '') + body)
M.update({
 'max_signed': m(READ + MAX, READ + MAX.replace('in->imm2 & MEMF_SIGNED', '0')),
 'bits_signed': m(READ + KB, READ + KB.replace('(in->imm2 & MEMF_SIGNED) || ', '')),
 'sign_unsigned': m('      return (in->imm2 & MEMF_SIGNED) && n <= w - bits + 1;', '      return n <= w - bits + 1;'),
 'sign_more': m('MEMF_SIGNED) && n <= w - bits + 1;', 'MEMF_SIGNED) && n <= w - bits + 9;'),
 'max_len': m(LEN + '\n', '\n'),
 'bits_len': m(LEN + '    case I_EXTENDU: case I_WRAP:', '    case I_EXTENDU: case I_WRAP:'),
 'len_less': ('src/ir.h', [('#define ARRAY_MAX_LEN 0x7fffffffu', '#define ARRAY_MAX_LEN 0x7ffffffeu')]),
})
SUITES = (('optcases', ['python3', 'test/run_optcases.py', 'packed_bits'], {}),)
