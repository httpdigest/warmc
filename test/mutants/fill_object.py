# Escape analysis, opt.c pass_escape: what the elements of an array.new are
# that is filled with an object made just ahead of it, and goes itself.
M = {
 'the_object_before': ('src/opt.c', [("            if (OWN(v) >= 0) obj[OWN(v)].fill = mref[j];\n", "")]),
}
EQUIVALENT = {}
SUITES = [('optcases', ['python3', 'test/run_optcases.py', 'fill_object'], {})]
