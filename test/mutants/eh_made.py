"""Where an object that leaves its fields' stand-ins is made (opt.c
pass_escape, es_edge_alone): at the end of a block that goes one way, or on
the way that needs it.  Killed by test/cases_opt/eh_made.wat's answers and
counts."""
O = 'src/opt.c'
def m(old, new, path=O): return (path, [(old, new)])
ALONE = 'static bool es_edge_alone(const Block *b) { return b->nsuccs > 1; }'
M = {
 # a call with a handler goes past it alone: made behind the call
 'handler_no_way': m(ALONE, 'static bool es_edge_alone(const Block *b) { return b->nsuccs > 1 && !b->succs[1].eh; }'),
 'never_alone': m(ALONE, 'static bool es_edge_alone(const Block *b) { (void)b; return false; }'),
 'always_alone': m(ALONE, 'static bool es_edge_alone(const Block *b) { (void)b; return true; }'),
}
EQUIVALENT = {}
SUITES = (('optcases', ['python3', 'test/run_optcases.py'], {}),)
