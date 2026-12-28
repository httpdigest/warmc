"""An interpreter of wasm text for the generators of test/cases_opt: what a
generated module answers is worked out here, by nothing warmc has a part in.

It knows what the generators write and no more: folded instructions, one result
at most, arrays, tags, globals, one memory of 32-bit addresses.  An integer is
held as the unsigned number its bits are, a reference as a Python list or None.
A run finds the memory and the globals as the start function left them, and an
array a global holds as the run before did.

  m = Module(text)
  m.answer("name", 1, -2)       "i64:17", as a run line has it, or "trap: ..."
"""
import math
import re
import struct

M32, M64 = (1 << 32) - 1, (1 << 64) - 1
PAGE = 65536


class Trap(Exception):
    pass


class Thrown(Exception):
    def __init__(self, tag, vals):
        self.tag, self.vals = tag, vals


class Br(Exception):
    def __init__(self, lab, val):
        self.lab, self.val = lab, val


class Ret(Exception):
    def __init__(self, val):
        self.val = val


def signed(v, bits):
    return v - (1 << bits) if v >> (bits - 1) else v


def f32(v):
    try:
        return struct.unpack("<f", struct.pack("<f", v))[0]
    except OverflowError:
        return math.copysign(math.inf, v)


def cast(fr, to, v):
    return struct.unpack(to, struct.pack(fr, v))[0]


OPS = {}


def _ops():
    for t, m, n in (("i32", M32, 32), ("i64", M64, 64)):
        s = lambda v, n=n: signed(v, n)

        def rem_u(a, b):
            if not b:
                raise Trap("integer divide by zero")
            return a % b

        def rem_s(a, b, m=m, s=s):
            if not b:
                raise Trap("integer divide by zero")
            r = abs(s(a)) % abs(s(b))
            return (-r if s(a) < 0 else r) & m
        for name, fn in {
                "add": lambda a, b, m=m: a + b & m, "sub": lambda a, b, m=m: a - b & m,
                "mul": lambda a, b, m=m: a * b & m, "and": lambda a, b: a & b, "or": lambda a, b: a | b,
                "xor": lambda a, b: a ^ b, "shl": lambda a, b, m=m, n=n: a << (b & n - 1) & m,
                "shr_u": lambda a, b, n=n: a >> (b & n - 1),
                "shr_s": lambda a, b, m=m, n=n, s=s: s(a) >> (b & n - 1) & m, "rem_u": rem_u, "rem_s": rem_s,
                "eqz": lambda a: int(not a), "eq": lambda a, b: int(a == b), "ne": lambda a, b: int(a != b),
                "lt_u": lambda a, b: int(a < b), "gt_u": lambda a, b: int(a > b),
                "le_u": lambda a, b: int(a <= b), "ge_u": lambda a, b: int(a >= b),
                "lt_s": lambda a, b, s=s: int(s(a) < s(b)), "gt_s": lambda a, b, s=s: int(s(a) > s(b)),
                "le_s": lambda a, b, s=s: int(s(a) <= s(b)), "ge_s": lambda a, b, s=s: int(s(a) >= s(b))}.items():
            OPS[t + "." + name] = fn
    for t, r in (("f32", f32), ("f64", float)):
        for name, fn in {"add": lambda a, b, r=r: r(a + b), "sub": lambda a, b, r=r: r(a - b),
                         "mul": lambda a, b, r=r: r(a * b), "neg": lambda a: -a,
                         "eq": lambda a, b: int(a == b), "ne": lambda a, b: int(a != b),
                         "lt": lambda a, b: int(a < b), "gt": lambda a, b: int(a > b),
                         "le": lambda a, b: int(a <= b), "ge": lambda a, b: int(a >= b)}.items():
            OPS[t + "." + name] = fn
    OPS.update({
        "i32.wrap_i64": lambda a: a & M32, "i64.extend_i32_u": lambda a: a,
        "i64.extend_i32_s": lambda a: signed(a, 32) & M64,
        "i32.reinterpret_f32": lambda a: cast("<f", "<I", a), "i64.reinterpret_f64": lambda a: cast("<d", "<Q", a),
        "f64.convert_i32_s": lambda a: float(signed(a, 32)), "f64.convert_i32_u": float,
        "f32.convert_i32_s": lambda a: f32(signed(a, 32)),
        "f64.convert_i64_s": lambda a: float(signed(a, 64)), "f32.convert_i64_s": lambda a: f32(signed(a, 64)),
        "ref.is_null": lambda a: int(a is None),
        "ref.eq": lambda a, b: int(a is b or (isinstance(a, tuple) and a == b)),
        "ref.i31": lambda a: ("i31", a & 0x7fffffff)})


_ops()
CONST = {"i32.const": lambda s: int(s, 0) & M32, "i64.const": lambda s: int(s, 0) & M64,
         "f32.const": lambda s: f32(float(s)), "f64.const": float,
         "v128.const": lambda shape, a, b: int(a, 0) & M64 | (int(b, 0) & M64) << 64}    # i64x2


def parse(text):
    text = re.sub(r";;[^\n]*", "", text)
    stack = [[]]
    for tok in re.findall(r'"[^"]*"|[()]|[^\s()]+', text):
        if tok == "(":
            stack.append([])
        elif tok == ")":
            x = stack.pop()
            stack[-1].append(x)
        else:
            stack[-1].append(tok)
    assert len(stack) == 1, "unbalanced"
    return stack[0]


class Func:
    pass


class Module:
    """a module's functions, and its memory as they left it"""

    def __init__(self, text):
        (mod,) = [x for x in parse(text) if x[0] == "module"]
        self.types, self.tags, self.funcs, self.exports = {}, {}, {}, {}
        self.mem, self.start, self.globals = bytearray(), None, {}
        fs, gs = [], []
        for x in mod[1:]:
            if x[0] == "type":
                self.types[x[1]] = self.storage(x[2])
            elif x[0] == "tag":
                self.tags[x[1]] = x[1]
            elif x[0] == "memory":
                self.mem = bytearray(PAGE * int([w for w in x if isinstance(w, str) and w.isdigit()][0]))
            elif x[0] == "start":
                self.start = x[1]
            elif x[0] == "global":
                gs.append(x)
            elif x[0] == "func":
                fs.append(x)
        for i, x in enumerate(fs):
            fn, rest = Func(), x[1:]
            fn.name = rest.pop(0) if rest and isinstance(rest[0], str) else "#%d" % i
            fn.params, fn.locals, fn.names, fn.result = [], [], {}, None
            while rest and isinstance(rest[0], list) and rest[0][0] in ("export", "param", "result", "local"):
                d = rest.pop(0)
                if d[0] == "export":
                    self.exports[d[1].strip('"')] = fn
                elif d[0] == "result":
                    fn.result = d[1]
                else:
                    named = isinstance(d[1], str) and d[1][0] == "$"
                    for t in d[2:] if named else d[1:]:
                        if named:
                            fn.names[d[1]] = len(fn.params) + len(fn.locals)
                        (fn.params if d[0] == "param" else fn.locals).append(t)
            fn.src, fn.run = rest, None
            self.funcs[fn.name] = fn
        for x in gs:
            self.globals[x[1]] = self.ins(x[-1], None, ())([])
        if self.start:
            self.call(self.funcs[self.start], ())
        self.first, self.gfirst = bytes(self.mem), dict(self.globals)

    @staticmethod
    def storage(t):
        while t[0] in ("sub", "array", "field") or t[0] == "mut":
            t = [x for x in t[1:] if isinstance(x, list) or x[0] != "$"][-1]
            if isinstance(t, str):
                return t
        return "ref"

    @staticmethod
    def zero(t):
        return None if isinstance(t, list) or t in ("ref", "anyref", "eqref") else 0.0 if t[0] == "f" else 0

    def call(self, fn, args):
        if fn.run is None:
            fn.run = self.seq(fn.src, fn, ())
        L = list(args) + [self.zero(t) for t in fn.locals]
        try:
            return fn.run(L)
        except Ret as r:
            return r.val

    def answer(self, name, *args):
        """what a program that calls one export and no other answers"""
        self.mem[:] = self.first
        self.globals.update(self.gfirst)
        fn = self.exports[name]
        vals = [float(a) if t[0] == "f" else a & (M32 if t == "i32" else M64) for a, t in zip(args, fn.params)]
        try:
            v = self.call(fn, vals)
        except Trap as t:
            return "trap: " + str(t)
        if fn.result is None:
            return "ok"
        return "%s:%s" % (fn.result, signed(v, 32 if fn.result == "i32" else 64) if fn.result[0] == "i" else repr(v))

    # ---- each instruction becomes a function of the locals ----------------
    def seq(self, xs, fn, labs):
        code = [self.ins(x, fn, labs) for x in xs]
        if len(code) == 1:
            return code[0]
        if len(code) == 2:
            a, b = code

            def two(L):
                a(L)
                return b(L)
            return two

        def run(L):
            v = None
            for c in code:
                v = c(L)
            return v
        return run

    def target(self, name, labs):
        for n, lab in reversed(labs):
            if n == name:
                return lab
        raise KeyError(name)

    def split(self, x):
        """a block's name, and what is in it past its type"""
        rest, name = x[1:], None
        if rest and isinstance(rest[0], str):
            name = rest.pop(0)
        while rest and isinstance(rest[0], list) and rest[0][0] in ("result", "param", "type"):
            rest.pop(0)
        return name, rest

    def ins(self, x, fn, labs):
        op = x[0]
        go = lambda y: self.ins(y, fn, labs)
        if op in CONST:
            v = CONST[op](*x[1:])
            return lambda L: v
        if op == "i64x2.extract_lane":
            shift, v = 64 * int(x[1]), go(x[2])
            return lambda L: v(L) >> shift & M64
        if op in OPS:
            f, args = OPS[op], [go(y) for y in x[1:]]
            if len(args) == 1:
                a, = args
                return lambda L: f(a(L))
            a, b = args
            return lambda L: f(a(L), b(L))
        if op == "local.get":
            i = fn.names[x[1]]
            return lambda L: L[i]
        if op in ("local.set", "local.tee"):
            i, v = fn.names[x[1]], go(x[2])

            def put(L):
                L[i] = r = v(L)
                return r
            return put
        if op == "drop":
            return go(x[1])
        if op == "nop":
            return lambda L: None
        if op == "unreachable":
            def dead(L):
                raise Trap("unreachable")
            return dead
        if op == "select":
            a, b, c = [go(y) for y in x[1:] if y[0] != "result"]

            def sel(L):
                p, q = a(L), b(L)
                return p if c(L) else q
            return sel
        if op == "if":
            name, rest = self.split(x)
            lab = object()
            inner = labs + ((name, lab),)
            conds = [go(y) for y in rest if y[0] not in ("then", "else")]
            arms = {y[0]: self.seq(y[1:], fn, inner) for y in rest if y[0] in ("then", "else") and y[1:]}
            c, t, e = conds[0], arms.get("then", lambda L: None), arms.get("else", lambda L: None)
            if name is None:
                return lambda L: t(L) if c(L) else e(L)

            def cond(L):
                try:
                    return t(L) if c(L) else e(L)
                except Br as b:
                    if b.lab is lab:
                        return b.val
                    raise
            return cond
        if op == "block":
            name, rest = self.split(x)
            lab = object()
            body = self.seq(rest, fn, labs + ((name, lab),))

            def block(L):
                try:
                    return body(L)
                except Br as b:
                    if b.lab is lab:
                        return b.val
                    raise
            return block
        if op == "loop":
            name, rest = self.split(x)
            lab = object()
            body = self.seq(rest, fn, labs + ((name, lab),))

            def loop(L):
                while True:
                    try:
                        return body(L)
                    except Br as b:
                        if b.lab is not lab:
                            raise
            return loop
        if op == "br":
            lab, v = self.target(x[1], labs), go(x[2]) if len(x) > 2 else None

            def br(L):
                raise Br(lab, v(L) if v else None)
            return br
        if op == "br_if":
            lab, c = self.target(x[1], labs), go(x[2])

            def br_if(L):
                if c(L):
                    raise Br(lab, None)
            return br_if
        if op == "return":
            v = go(x[1]) if len(x) > 1 else None

            def ret(L):
                raise Ret(v(L) if v else None)
            return ret
        if op == "call":
            to, args = self.funcs[x[1]], [go(y) for y in x[2:]]
            return lambda L: self.call(to, [a(L) for a in args])
        if op == "throw":
            tag, args = self.tags[x[1]], [go(y) for y in x[2:]]

            def throw(L):
                raise Thrown(tag, [a(L) for a in args])
            return throw
        if op == "try_table":
            rest = [y for y in x[1:] if y[0] != "result"]
            catch = [(y[1], self.target(y[2], labs)) for y in rest if y[0] == "catch"]
            body = self.seq([y for y in rest if y[0] != "catch"], fn, labs)

            def attempt(L):
                try:
                    return body(L)
                except Thrown as t:
                    for tag, lab in catch:
                        if t.tag == tag:
                            raise Br(lab, t.vals[0] if t.vals else None)
                    raise
            return attempt
        if op == "global.get":
            G, g = self.globals, x[1]
            return lambda L: G[g]
        if op == "global.set":
            G, g, v = self.globals, x[1], go(x[2])
            return lambda L: G.__setitem__(g, v(L))
        if op.startswith("array."):
            return self.array(op, x, go)
        if op == "ref.null":
            return lambda L: None
        if op == "i31.get_u":
            r = go(x[1])
            return lambda L: r(L)[1]
        if op == "ref.cast":            # (one that holds: a reference here has no type)
            return go(x[2])
        if op == "ref.as_non_null":
            v = go(x[1])

            def nn(L):
                r = v(L)
                if r is None:
                    raise Trap("null reference")
                return r
            return nn
        m = re.fullmatch(r"([if]\d\d)\.(load|store)(\d*)(?:_([su]))?", op)
        if m:
            return self.access(m, x, go)
        raise NotImplementedError(op)

    def access(self, m, x, go):
        t, kind, w, sg = m.groups()
        n = int(w or t[1:]) // 8
        off = sum(int(y[7:], 0) for y in x[1:] if isinstance(y, str) and y.startswith("offset="))
        args = [go(y) for y in x[1:] if isinstance(y, list)]
        mem, fmt = self.mem, {"f32": "<f", "f64": "<d"}.get(t)

        def place(a):
            if a + off + n > len(mem):
                raise Trap("out of bounds memory access")
            return a + off
        if kind == "load":
            at, = args

            def load(L):
                p = place(at(L))
                if fmt:
                    return struct.unpack_from(fmt, mem, p)[0]
                v = int.from_bytes(mem[p:p + n], "little")
                return signed(v, 8 * n) & (M32 if t == "i32" else M64) if sg == "s" else v
            return load
        at, val = args

        def store(L):
            a, v = at(L), val(L)
            p = place(a)
            if fmt:
                struct.pack_into(fmt, mem, p, v)
            else:
                mem[p:p + n] = (v & (1 << 8 * n) - 1).to_bytes(n, "little")
        return store

    def array(self, op, x, go):
        def some(a):
            if a is None:
                raise Trap("null reference")
            return a
        if op == "array.len":
            a = go(x[1])
            return lambda L: len(some(a(L)))
        st, args = self.types[x[1]], [go(y) for y in x[2:] if isinstance(y, list)]
        bits = {"i8": 8, "i16": 16}.get(st)
        cut = (lambda v: v & (1 << bits) - 1) if bits else (lambda v: v)
        if op == "array.new_default":
            return lambda L: [self.zero(st)] * args[0](L)
        if op == "array.new":
            return lambda L: [cut(args[0](L))] * args[1](L)

        def place(a, i):
            some(a)
            if i >= len(a):
                raise Trap("out of bounds array access")
            return i
        if op == "array.set":
            def put(L):
                a, i, v = args[0](L), args[1](L), args[2](L)
                a[place(a, i)] = cut(v)
            return put
        if op == "array.fill":
            def fill(L):
                a, i, v, n = [y(L) for y in args]
                if i + n > len(some(a)):
                    raise Trap("out of bounds array access")
                a[i:i + n] = [cut(v)] * n
            return fill
        if op == "array.copy":
            def copy(L):
                a, i, b, j, n = [y(L) for y in args]
                if i + n > len(some(a)) or j + n > len(some(b)):
                    raise Trap("out of bounds array access")
                a[i:i + n] = b[j:j + n]
            return copy
        if op in ("array.get", "array.get_u", "array.get_s"):
            def get(L):
                a, i = args[0](L), args[1](L)
                v = a[place(a, i)]
                return signed(v, bits) & M32 if op == "array.get_s" else v
            return get
        raise NotImplementedError(op)
