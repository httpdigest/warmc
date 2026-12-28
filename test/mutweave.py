"""Many mutants in one compiler, for test/mutate.py: beside each function a
mutant changes stands a copy with the change, and the function calls the copy
where the program was started with WARMC_MUTANT=that mutant's number."""
import bisect
import re

TOKEN = re.compile(r'//[^\n]*|/\*.*?\*/|"(?:\\.|[^"\\\n])*"|\'(?:\\.|[^\'\\\n])*\''
                   r'|^[ \t]*#(?:\\\n|/\*.*?\*/|[^\n])*|[(){};]', re.S | re.M)
COMMENT = re.compile(r"/\*.*?\*/|//[^\n]*", re.S)
# what a copy, which is a static function of its own, does not take over
STORAGE = re.compile(r"\b(static|inline|extern|_Noreturn|__inline)\b|__attribute__\s*\(\(.*?\)\)")
NO_NAME = {"if", "for", "while", "switch", "return", "sizeof", "else", "do", "__attribute__"}

CHOICE = """
int warmc_mutant;
__attribute__((constructor)) static void warmc_mutant_init(void) {
  const char *e = getenv("WARMC_MUTANT");
  warmc_mutant = e ? atoi(e) : 0;
}
"""


def functions(text):
    """The function definitions of a C text, as offsets: where each starts,
    its name and the end of that, its parameters' ( and ), its { and what
    comes behind its }"""
    out, depth, paren, pos = [], 0, 0, 0
    start = name = close = body = None
    for m in TOKEN.finditer(text):
        t, c = m.group(0), m.group(0)[0]
        gap = text[pos:m.start()]
        if not depth and start is None and gap.strip():
            start = m.start() - len(gap.lstrip())
        pos = m.end()
        if c in "/\"'":
            continue
        if t.lstrip()[0] == "#":
            if not depth:
                start = name = None
            continue
        if depth:
            depth += (c == "{") - (c == "}")
            if not depth:
                if body:
                    out.append(body + (m.end(),))
                    start = None
                body = name = None
        elif c == "(":
            if not paren and name is None and start is not None:
                n = re.search(r"([A-Za-z_]\w*)$", text[start:m.start()].rstrip())
                if n and n.group(1) not in NO_NAME:
                    name, close = (start + n.start(1), start + n.end(1), m.start()), None
            paren += 1
        elif c == ")":
            paren -= 1
            if not paren and name and close is None:
                close = m.start()
        elif c == "{" and not paren:
            depth = 1
            if name and close is not None and not text[close + 1:m.start()].strip():
                body = (start,) + name + (close, m.start())
        elif not paren:
            start = name = None
    return out


def parameters(text):
    """The names in a parameter list, or None where it has what a call cannot
    hand on"""
    parts, depth, cur = [], 0, ""
    for c in COMMENT.sub(" ", text):
        depth += (c in "([") - (c in ")]")
        if c == "," and not depth:
            parts.append(cur)
            cur = ""
        else:
            cur += c
    parts.append(cur)
    if len(parts) == 1 and parts[0].strip() in ("", "void"):
        return []
    names = []
    for p in parts:
        # void (*done)(int), Ref (*rows)[4]; and const Ref *a, Ref a[4]
        m = (re.search(r"\(\s*\*\s*(?:const\s+)?(\w+)\s*(?:\[[^\]]*\]\s*)*\)\s*[(\[]", p)
             or re.match(r"[^()]*[\w*]\W*\b(\w+)\s*(?:\[[^\]]*\]\s*)*$", p.strip()))
        if not m or "..." in p:
            return None
        names.append(m.group(1))
    return names


def weave(text, mutants):
    """text with the mutants of it that lie in functions' bodies, which are
    (number, [(old, new), ...]) with each old once in text: the new text, the
    lines [(first, last, number)] of the copies in it, and the numbers of the
    others, whose change is one no call can choose."""
    fs = functions(text)
    starts = [f[0] for f in fs]
    copies, others = {}, []
    for k, edits in mutants:
        by = {}
        for a, b in edits:
            i = text.index(a)
            j = bisect.bisect_right(starts, i) - 1
            if j < 0 or not fs[j][5] < i or i + len(a) >= fs[j][6] \
                    or parameters(text[fs[j][3] + 1:fs[j][4]]) is None:
                others.append(k)
                break
            by.setdefault(j, []).append((i, a, b))
        else:
            for j, es in by.items():
                copies.setdefault(j, []).append((k, sorted(es)))
    out, lines, n, at = [], [], 1, 0

    def put(s):
        nonlocal n
        out.append(s)
        n += s.count("\n")

    for j in sorted(copies):
        start, n0, n1, p0, p1, brace, end = fs[j]
        args = ", ".join(parameters(text[p0 + 1:p1]))
        ret = STORAGE.sub(" ", text[start:n0]).strip()
        put(text[at:start])
        # a copy may call the function, which calls the copy then
        put("extern int warmc_mutant;\n%s;\n" % text[start:brace].rstrip())
        cases = []
        for k, es in copies[j]:
            copy, p, first = "%s__m%d" % (text[n0:n1], k), brace, n
            put("__attribute__((optnone, noinline, unused)) static %s %s%s" % (ret, copy, text[n1:brace]))
            for i, a, b in es:
                put(text[p:i] + b)
                p = i + len(a)
            put(text[p:end])
            lines.append((first, n, k))
            put("\n")
            cases.append(("case %d: %s(%s); return;" if ret == "void" else "case %d: return %s(%s);")
                         % (k, copy, args))
        put(text[start:brace + 1])
        put(" if (__builtin_expect(warmc_mutant != 0, 0)) switch (warmc_mutant) { %s default: break; }"
            % " ".join(cases))
        at = brace + 1
    put(text[at:])
    return "".join(out), lines, others
