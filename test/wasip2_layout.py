"""The WASI 0.2 host's bindings against the interfaces' WIT, without a run.

  python3 test/wasip2_layout.py WIT.json [rt/wasip2.c rt/wasip2sock.inc]

WIT.json is `wasm-tools component wit --json` of the interfaces' WIT.  Of
every function rt/wasip2.c binds (its BINDINGS table; the functions are
in the sources named), the canonical ABI
says how many core values its parameters lower to, whether its result
comes back as one value or through a pointer, and the size and alignment
of what the pointer must hold.  The host's C function is held to all of it:

  - it is bound to a function the WIT has, and takes as many arguments as
    that function lowers to (and a result's pointer, where there is one);
  - an argument past the seventh is a wide_arg: the eighth register is the
    instance's, so those are passed in the stack's 16-byte slots, and a u64
    there would read another argument's slot;
  - the first thing it does is result_at(vm, pointer, size, alignment),
    with the type's size and alignment, which traps where the pointer is
    not one a result could be stored at;
  - and of the packages the host says it implements whole -- wasi:cli,
    wasi:clocks, wasi:filesystem, wasi:io, wasi:random, wasi:sockets --
    every function
    is bound.

A program run against wasmtime finds none of these unless it happens to
make the one call with the one bad pointer; this reads them off the source.
"""
import json
import re
import sys

WHOLE = ("wasi:cli", "wasi:clocks", "wasi:filesystem", "wasi:io", "wasi:random",
         "wasi:sockets")
# ... but for what a component exports, and the host calls
EXPORTED = ("wasi:cli/run#run",)
PRIM_SIZE = {"bool": 1, "u8": 1, "s8": 1, "u16": 2, "s16": 2, "u32": 4, "s32": 4,
             "u64": 8, "s64": 8, "f32": 4, "f64": 8, "char": 4, "string": 8,
             "error-context": 4}
PRIM_ALIGN = dict(PRIM_SIZE, string=4)
HANDLES = ("handle", "own", "borrow", "future", "stream")


def layouts(w):
    """name -> (flat parameters, (size, alignment) of a result returned
    through a pointer or None, whether there is a result at all)"""
    T = w["types"]

    def kind(t):
        k = T[t]["kind"]
        if isinstance(k, str):
            return k, None
        (kk, v), = k.items()
        return kk, v

    def disc(n):
        return 1 if n <= 256 else 2 if n <= 65536 else 4

    def up(x, a):
        return (x + a - 1) // a * a

    def payloads(kk, v):
        if kk == "variant":
            return len(v["cases"]), [c["type"] for c in v["cases"] if c.get("type") is not None]
        if kk == "option":
            return 2, [v]
        return 2, [x for x in (v.get("ok"), v.get("err")) if x is not None]

    def al(t):
        if isinstance(t, str):
            return PRIM_ALIGN[t]
        kk, v = kind(t)
        if kk == "type":
            return al(v)
        if kk == "resource" or kk in HANDLES or kk == "list":
            return 4
        if kk == "record":
            return max([al(f["type"]) for f in v["fields"]] or [1])
        if kk == "tuple":
            return max([al(x) for x in v["types"]] or [1])
        if kk == "flags":
            n = len(v["flags"])
            return 1 if n <= 8 else 2 if n <= 16 else 4
        if kk == "enum":
            return disc(len(v["cases"]))
        n, ps = payloads(kk, v)
        return max([disc(n)] + [al(x) for x in ps])

    def sz(t):
        if isinstance(t, str):
            return PRIM_SIZE[t]
        kk, v = kind(t)
        if kk == "type":
            return sz(v)
        if kk == "resource" or kk in HANDLES:
            return 4
        if kk == "list":
            return 8
        if kk in ("record", "tuple"):
            ts = [f["type"] for f in v["fields"]] if kk == "record" else v["types"]
            s = 0
            for x in ts:
                s = up(s, al(x)) + sz(x)
            return up(s, max([al(x) for x in ts] or [1]))
        if kk in ("flags", "enum"):
            return al(t)
        n, ps = payloads(kk, v)
        s = up(disc(n), max([al(x) for x in ps] or [1])) + max([sz(x) for x in ps] or [0])
        return up(s, al(t))

    def flat(t):
        if isinstance(t, str):
            return 2 if t == "string" else 1
        kk, v = kind(t)
        if kk == "type":
            return flat(v)
        if kk == "resource" or kk in HANDLES or kk in ("flags", "enum"):
            return 1
        if kk == "list":
            return 2
        if kk == "record":
            return sum(flat(f["type"]) for f in v["fields"])
        if kk == "tuple":
            return sum(flat(x) for x in v["types"])
        n, ps = payloads(kk, v)
        return 1 + max([flat(x) for x in ps] or [0])

    out = {}
    for itf in w["interfaces"]:
        if itf.get("name") is None:
            continue
        package = w["packages"][itf["package"]]["name"].split("@")[0]
        at = "%s/%s#" % (package, itf["name"])
        for fname, f in itf["functions"].items():
            r = f.get("result")
            n = sum(flat(p["type"]) for p in f["params"])
            out[at + fname] = (n, (sz(r), al(r)) if r is not None and flat(r) > 1 else None,
                               r is not None)
        # a resource is dropped by a call of one handle and no result
        for tname, t in itf["types"].items():
            if T[t]["kind"] == "resource":
                out["%s[resource-drop]%s" % (at, tname)] = (1, None, False)
    return out


def host(src):
    """the BINDINGS table, and of every function its parameters after the
    instance and its first result_at"""
    table = src[src.index("static const Binding BINDINGS[] = {"):]
    table = table[:table.index("};")]
    bound = re.findall(r'\{\s*"([^"]+)",\s*\(void \*\)(\w+)\s*\}', table)
    funcs = {}
    # a function of one line, or one that ends at the next `}` in column one
    for m in re.finditer(r"^static u64 (\w+)\(WarmInstance \*vm([^)]*)\)\s*\{"
                         r"(?:([^\n]*)\}$|(.*?)^\})", src, re.M | re.S):
        params = [p.strip() for p in m.group(2).split(",") if p.strip()]
        body = m.group(3) if m.group(3) is not None else m.group(4)
        r = re.search(r"result_at\(vm,\s*(.+?),\s*(\d+),\s*(\d+)\);", body)
        first = body.strip().split(";")[0]
        funcs[m.group(1)] = (params, r and (int(r.group(2)), int(r.group(3))),
                             bool(r) and "result_at(" in first)
    return bound, funcs


def main():
    wit = layouts(json.load(open(sys.argv[1])))
    paths = sys.argv[2:] or ["rt/wasip2.c", "rt/wasip2sock.inc"]
    bound, funcs = host("\n".join(open(path).read() for path in paths))
    bad = []
    names = set()
    for name, fn in bound:
        names.add(name)
        if name not in wit:
            bad.append("%s: bound to %s, and the WIT has no such function" % (name, fn))
            continue
        if fn not in funcs:
            bad.append("%s: %s is no `static u64 %s(WarmInstance *vm, ...)`" % (name, fn, fn))
            continue
        n, through, _ = wit[name]
        params, at, at_first = funcs[fn]
        want = n + (1 if through else 0)
        if len(params) != want:
            bad.append("%s: %s takes %d arguments, and the call lowers to %d%s"
                       % (name, fn, len(params), want,
                          " (a result's pointer among them)" if through else ""))
            continue
        for i, p in enumerate(params):
            wide = p.startswith("wide_arg ")
            if (i >= 7) != wide:
                bad.append("%s: %s's argument %d (`%s`) %s" % (
                    name, fn, i + 1, p,
                    "is on the stack and must be a wide_arg" if i >= 7 else
                    "is in a register and must not be a wide_arg"))
        if through and not at:
            bad.append("%s: %s returns through a pointer and never calls result_at" % (name, fn))
        elif through and not at_first:
            bad.append("%s: %s does something before its result_at" % (name, fn))
        elif through and at != through:
            bad.append("%s: %s says result_at(..., %d, %d), and the result is %d bytes aligned "
                       "to %d" % ((name, fn) + at + through))
        elif not through and at:
            bad.append("%s: %s calls result_at, and the call returns no pointer's worth"
                       % (name, fn))
    for name in sorted(wit):
        if name.split("/")[0] in WHOLE and name not in names and name not in EXPORTED:
            bad.append("%s: not bound" % name)
    if len(names) != len(bound):
        bad.append("a function is bound twice")
    for line in bad:
        print("FAIL[wasip2/layout]: " + line)
    if not bad:
        print("wasip2/layout: %d bindings agree with the WIT" % len(bound))
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
