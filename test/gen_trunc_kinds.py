"""test/cases_opt/trunc_kinds.wat: which trap a float that no integer type
holds makes.  The module's header says more.

  python3 test/gen_trunc_kinds.py test/cases_opt/trunc_kinds.wat
"""
import math
import struct
import sys

INVALID, OVERFLOW = "invalid conversion to integer", "integer overflow"

HEAD = """
Which trap a float that no integer type holds makes (emit_trunc_checked and
emit_trap of both back ends): a NaN is no number, and any other is an
overflow, past either end of the type's range.  The last floats that convert
stand beside the first that do not.  Answers are worked out from the types'
ranges by test/gen_trunc_kinds.py, which writes this file: a change goes there.
The x64 lines are what x86-64 tells the two by, where nothing here runs it:
4, the overflow, for a compare that found an order.
"""


def bits(ft, x):
    return "0x%x" % (struct.unpack("<I", struct.pack("<f", x))[0] if ft == "f32"
                     else struct.unpack("<Q", struct.pack("<d", x))[0])


def after(ft, x, to):
    """the float next to x toward to"""
    if ft == "f64":
        return math.nextafter(x, to)
    n = struct.unpack("<i", struct.pack("<f", x))[0]
    n = n + 1 if (to > x) == (x > 0) else n - 1
    return struct.unpack("<f", struct.pack("<i", n))[0]


def main(out):
    head, funcs, runs = [], [], []
    for it, w in (("i32", 32), ("i64", 64)):
        for ft, mant in (("f32", 24), ("f64", 53)):
            for s in "su":
                name = "%s_%s_%s" % (it, ft, s)
                funcs.append('  (func $%s (export "%s") (param %s) (result %s) (%s.trunc_%s_%s (local.get 0)))'
                             % (name, name, ft, it, it, ft, s))
                lo, hi = (-(1 << w - 1), (1 << w - 1)) if s == "s" else (0, 1 << w)
                # the numbers past each end: hi itself, and what is cut off to
                # lo - 1 -- where the type tells it from lo, else the next float
                over = float(hi)
                under = float(lo - 1) if abs(lo - 1) < 1 << mant else after(ft, float(lo), -math.inf)
                for x in (over, under, math.inf, -math.inf, 1e30, -1e30):
                    runs.append((name, bits(ft, x), "trap: " + OVERFLOW))
                nan = 0x7fc00000 if ft == "f32" else 0x7ff8000000000000
                sign = 1 << (31 if ft == "f32" else 63)
                for n in (nan, nan | sign, nan >> 1 | nan | 1):
                    runs.append((name, "0x%x" % n, "trap: " + INVALID))
                for x in (after(ft, over, 0.0), after(ft, under, 0.0)):
                    v = math.trunc(x)
                    assert lo <= v < hi, (name, x)
                    # (as the program prints them, signed)
                    runs.append((name, bits(ft, x), "%s:%d" % (it, v - (1 << w) if v >> w - 1 > 0 else v)))
    head = [";; " + l for l in HEAD.strip().split("\n")] + [";;"]
    head += [";; run: %s %s => %s" % r for r in runs]
    for name in sorted({r[0] for r in runs}):
        head += [r";; x64: %s movl\s+\$0x8, %%ecx=1" % name, r";; x64: %s movl\s+\$0x4, %%r10d=1" % name,
                 r";; x64: %s cmovnpl\s+%%r10d, %%ecx=1" % name]
    with open(out, "w") as f:
        f.write("\n".join(head) + "\n(module\n" + "\n".join(funcs) + ")\n")


main(sys.argv[1])
