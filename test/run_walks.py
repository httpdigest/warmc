"""The time the walks over the ways into a block take.

What is known of a value that a block is handed is what is known of it on
every way in.  Each way hands on a value of the block before, which has ways
in of its own, so a walk that asks again on each of them is one of W to the
power of N questions for N tables of W ways in a row, however deep it may
go.  Every compile here has the CPU time any has (6 s), and its answers are
those of a model of the module:

  sign     7 tables of 13 ways, each swapping two signed bytes or not, one of
           them extended after: its sign's copies (ir.c ir_sign_ge)

Usage: python3 test/run_walks.py [NAME ...]
"""
import os
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import gen_gosp
import hostbuild

ROOT = os.path.dirname(HERE)
BUILD = os.environ.get("BUILD", "build")
WARMC = os.environ.get("WARMC_BIN") or os.path.join(ROOT, BUILD, "warmc")
CPU_LIMIT = 6.0
M32 = 0xffffffff

MEM = bytes((i * i * 37 + i * 91 + 0x85) & 0xff for i in range(96))


def byte(p):
    return MEM[p] if p < len(MEM) else 0


def u16(p):
    return byte(p) | byte(p + 1) << 8


def sx(v, bits):
    v &= (1 << bits) - 1
    return v - (1 << bits) if v >> (bits - 1) else v


def module(funcs):
    return ("(module\n  (memory 1)\n  (data (i32.const 0) \"%s\")\n  (type $A (array (mut i32)))\n%s)\n"
            % ("".join("\\%02x" % b for b in MEM), "".join(funcs)))


def swaps(k, ways, index):
    """a table of so many ways, every second of which swaps $x and $y"""
    return ("    (block $o%d (block $s%d (br_table %s %s))\n"
            "      (local.get $x) (local.set $x (local.get $y)) (local.set $y))\n"
            % (k, k, " ".join("$%s%d" % ("os"[w % 2], k) for w in range(ways)), index))


def swapped(i, ways):
    """whether the way index i takes swaps: past them all, the last does"""
    return min(i, ways - 1) & 1


TWO = "(param $p i32) (result i32) (local $x i32) (local $y i32) (local $s i32)\n"


def sign():
    f = ('  (func (export "sign") ' + TWO +
         "    (local.set $x (i32.load8_s (local.get $p)))\n"
         "    (local.set $y (i32.load8_s offset=1 (local.get $p)))\n" +
         "".join(swaps(k, 13, "(i32.and (i32.load8_u offset=%d (local.get $p)) (i32.const 15))" % (k + 2))
                 for k in range(7)) +
         "    (i32.extend16_s (i32.xor (local.get $x) (i32.const 0x55))))\n")

    def model(p):
        x, y = sx(byte(p), 8), sx(byte(p + 1), 8)
        for k in range(7):
            if swapped(byte(p + k + 2) & 15, 13):
                x, y = y, x
        return sx(x ^ 0x55, 16)
    return [f], [("sign", (p,), model(p)) for p in (0, 1, 5, 20, 33, 70)]


SHAPES = {"sign": sign}


def compile_limited(args):
    """what is wrong with a compile that has CPU_LIMIT seconds of CPU, or None"""
    p = subprocess.Popen(args, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
    try:
        _, err = hostbuild.communicate_limited(p, CPU_LIMIT)
    except subprocess.TimeoutExpired as e:
        p.kill()
        p.communicate()
        cpu = getattr(e, "cpu", None)
        if cpu is not None and cpu < CPU_LIMIT:
            return ("the compile was not done after %g s of the clock, %.1f s of them on a CPU"
                    % (hostbuild.wall_limit(CPU_LIMIT), cpu))
        return "the compile ran past %g s of CPU" % CPU_LIMIT
    return ("warmc: " + err.strip()[:300]) if p.returncode else None


def main():
    names = sys.argv[1:] or list(SHAPES)
    unknown = [n for n in names if n not in SHAPES]
    if unknown:
        print("FAIL[walks] no shape %s" % unknown[0])
        return 1
    flags = gen_gosp.target_flags(BUILD)
    fails, runs = [], 0
    with tempfile.TemporaryDirectory() as tmp:
        for name in names:
            funcs, calls = SHAPES[name]()
            wat = os.path.join(tmp, name + ".wat")
            with open(wat, "w") as f:
                f.write(module(funcs))
            for level in ("-O1", "-O2", "-O3"):
                exe = hostbuild.exe(os.path.join(tmp, name + level))
                bad = compile_limited([WARMC, level] + flags + ["-o", exe, wat])
                if bad:
                    fails.append("%s %s: %s" % (name, level, bad))
                    continue
                for fn, args, want in calls:
                    r = subprocess.run([exe, fn] + [str(a) for a in args], capture_output=True, text=True, timeout=30)
                    got = r.stdout.strip() if r.returncode == 0 else (r.stderr.strip().split("\n") or [""])[-1]
                    runs += 1
                    if want not in got if isinstance(want, str) else got != "i32:%d" % want:
                        fails.append("%s %s: %s%s is %s, not %s" % (name, level, fn, args, got[:80], want))
    for f in fails[:20]:
        print("FAIL[walks] " + f)
    if fails:
        return 1
    print("walks: %d shapes of many ways into a block compile in a compile's time, %d answers right"
          % (len(names), runs))
    return 0


if __name__ == "__main__":
    sys.exit(main())
