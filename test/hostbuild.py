"""Building and linking host objects against the warmc runtime.

Both harnesses that link several compiled modules into one program -- the spec
suite and the case suite -- need the same two steps, and they need them to
match what the runtime archive was built with.  One copy, so they cannot drift.
"""
import os
import platform
import re
import signal
import subprocess
import time

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DARWIN = platform.system() == "Darwin"
WINDOWS = os.name == "nt" or "NT" in platform.system()

# For subprocess.run of a program that is started thousands of times: told
# not to close descriptors (Python opens none that a child would inherit),
# macOS's subprocess spawns it, where it forks the whole of Python otherwise,
# five times as slow with the output of a big disassembly in memory.
SPAWN = {"close_fds": False} if DARWIN else {}


def sh(cmd):
    return subprocess.run(cmd, capture_output=True, text=True)

def cc_host(src, obj, includes=()):
    """Compile a host object for the same target the runtime is built for.

    Kept in test/testcache.py under what it is made of, as ccache's direct
    mode keeps one: the compiler as it reports itself, the command, the
    source and the names in each directory it includes from find the files
    the compile read last time (clang's -MD), and their contents the object.
    The spec suite's generated tables, 750 compiles a run, are the same run
    after run."""
    if DARWIN:
        cmd = ["clang", "--target=arm64-apple-macos11", "-DWARMC_DARWIN=1"]
    elif WINDOWS:
        cmd = ["clang", "--target=x86_64-pc-windows-gnu", "-DWARMC_WINDOWS=1"]
    else:
        cmd = ["clang", "--target=aarch64-linux-gnu"]
    dirs = [os.path.join(ROOT, "rt")] + list(includes)
    cmd += ["-O1", "-ffreestanding", "-fno-stack-protector", "-fno-builtin",
            "-nostdlib", "-Wall"]
    for inc in dirs:
        cmd += ["-I", inc]
    cmd += ["-c", "-o", obj, src]
    try:
        import testcache
    except ImportError:
        return sh(cmd)
    names = []
    for d in [os.path.dirname(os.path.abspath(src))] + dirs:
        try:
            names.append(sorted(os.listdir(d)))
        except OSError:
            names.append("missing")
    k = testcache.key("host object", testcache.version(["clang", "--version"]),
                      [c for c in cmd if c != obj], testcache.File(src), names,
                      [os.environ.get(v, "") for v in ("CPATH", "C_INCLUDE_PATH", "SDKROOT")])

    def made_of(deps):
        try:
            return testcache.key(k, [[d, testcache.File(d)] for d in deps])
        except OSError:
            return None

    deps = testcache.get("host deps", k)
    if deps is not None:
        k2 = made_of(deps)
        said = testcache.get("host said", k2) if k2 else None
        if said is not None and testcache.get_file("host object", k2, obj):
            return subprocess.CompletedProcess(cmd, 0, said[0], said[1])
    depfile = obj + ".d"
    r = sh(cmd[:-4] + ["-MD", "-MF", depfile] + cmd[-4:])
    try:
        with open(depfile) as f:
            text = f.read().replace("\\\n", " ")
        os.remove(depfile)
    except OSError:
        return r
    if r.returncode == 0:
        # what follows the target, the source among it
        deps = sorted({os.path.abspath(d) for d in text.split(": ", 1)[1].split()}
                      - {os.path.abspath(src)})
        k2 = made_of(deps)
        if k2:
            testcache.put_file("host object", k2, obj)
            testcache.put("host said", k2, [r.stdout, r.stderr])
            testcache.put("host deps", k, deps)
    return r

def link(objs, out, build):
    """Link host objects and compiled modules against the runtime archive."""
    if DARWIN:
        libdir = os.environ.get("WARMC_MACOS_LIBDIR", "")
        if not libdir:
            sdk = sh(["xcrun", "--show-sdk-path"]).stdout.strip()
            libdir = os.path.join(sdk, "usr", "lib") if sdk else ""
        cmd = ["/usr/bin/ld", "-arch", "arm64", "-platform_version", "macos",
               "11.0", "11.0", "-o", out] + list(objs) + \
              [os.path.join(build, "warmrt-macos.a"), "-lSystem"]
        if libdir:
            cmd += ["-L" + libdir]
    elif WINDOWS:
        # Must match warmc's internal PE contract: the warmc_win_entry
        # entry point and a fully COMMITTED stack (the generated code
        # never emits stack probes).  The object list goes through a
        # response file: the spec corpus links hundreds of objects and
        # Windows caps a command line at 32K characters.  MSYS2 converts
        # /c/-style paths only on a command line, so the file's contents
        # must already be Windows-shaped.
        rsp = out + ".rsp"
        with open(rsp, "w") as f:
            f.write("\n".join('"%s"' % winpath(o) for o in objs))
        cmd = ["ld.lld", "-m", "i386pep", "--entry", "warmc_win_entry",
               "--subsystem", "console", "--stack", "8388608,8388608",
               "-o", out + ".exe", "@" + rsp,
               os.path.join(build, "warmrt-windows.a"),
               "-L", "/clang64/lib",
               "-lkernel32", "-lsynchronization", "-lbcryptprimitives"]
    else:
        cmd = ["ld.lld", "-static", "-e", "_start", "-o", out] + list(objs) + \
              [os.path.join(build, "warmrt.a")]
    return sh(cmd)

def host_flags(build):
    """warmc's flags for a program that runs on this host, linked against
    build's runtime"""
    if DARWIN:
        return ["--target=macos", "--rt", os.path.join(build, "warmrt-macos.a")]
    if WINDOWS:
        return ["--target=windows", "--rt", os.path.join(build, "warmrt-windows.a")]
    return ["--rt", os.path.join(build, "warmrt.a")]

def winpath(p):
    """p as a native Windows program reads it, D:/a/x for MSYS2's /d/a/x:
    MSYS2 converts such paths on a command line, but not inside a file, nor
    one with a wildcard in it -- javac's -cp DIR/* went as it was, and a
    Windows JVM read it as D:/d/a/....  Elsewhere p as it is."""
    if not WINDOWS:
        return p
    p = p.replace("\\", "/")
    m = re.match(r"^/([A-Za-z])/(.*)$", p)
    return m.group(1) + ":/" + m.group(2) if m else p


def classpath(*parts):
    """a Java class path of parts, as the JVM on this host reads one"""
    if WINDOWS:
        return ";".join(winpath(p) for p in parts)
    return os.pathsep.join(parts)


def find_libwarmc(build):
    """Where a program linked against libwarmc finds it: beside itself on
    Windows only when it is there, so build/, the DLL's, goes first on the
    PATH every program run from here inherits.  Elsewhere the program's
    rpath names build/."""
    if WINDOWS:
        os.environ["PATH"] = os.path.abspath(build) + os.pathsep + os.environ.get("PATH", "")

def exe(path):
    """The on-disk name link() actually produced for `path`."""
    return path + ".exe" if WINDOWS else path

def wabt_bigstack(build):
    """A PATH entry with big-stack copies of the wabt tools, or None.

    wabt parses and validates by recursion, and the MSYS2 binaries carry
    the 1 MiB default Windows stack -- 4095 nested blocks (cases/brtable)
    overflow it.  Rewriting SizeOfStackReserve in a copy is the same fix
    the warmc host build applies to itself with -Wl,--stack.
    """
    if not WINDOWS:
        return None
    import shutil, struct
    outdir = os.path.join(build, "wabt-bigstack")
    os.makedirs(outdir, exist_ok=True)
    for tool in ("wat2wasm", "wasm-interp"):
        src = shutil.which(tool)
        if not src:
            continue
        dst = os.path.join(outdir, tool + ".exe")
        if os.path.exists(dst) and \
           os.path.getmtime(dst) >= os.path.getmtime(src):
            continue
        with open(src, "rb") as f:
            data = bytearray(f.read())
        pe = struct.unpack_from("<I", data, 0x3C)[0]
        magic = struct.unpack_from("<H", data, pe + 24)[0]
        assert magic == 0x20B, "not PE32+"
        struct.pack_into("<Q", data, pe + 24 + 0x48, 64 << 20)  # reserve
        with open(dst, "wb") as f:
            f.write(data)
    return outdir

# The proposals every harness asks wabt for.  wabt 1.0.42 turned most of them
# on by default and removed their --enable flags, which it now rejects, so
# only the ones the installed wat2wasm still lists are passed.  test/hostenv.sh
# makes the same choice for the shell runners.
WABT_FEATURES = ("exceptions", "function-references", "tail-call", "gc",
                 "memory64", "multi-memory", "extended-const", "relaxed-simd",
                 "annotations")

_wabt_flags = None

def wabt_flags():
    """The --enable flags for WABT_FEATURES that this wabt accepts."""
    global _wabt_flags
    if _wabt_flags is None:
        import re
        try:
            known = set(re.findall(r"--enable-[\w-]+", sh(["wat2wasm", "--help"]).stdout))
        except OSError:
            known = set()
        _wabt_flags = [f for f in ("--enable-" + x for x in WABT_FEATURES)
                       if f in known]
    return list(_wabt_flags)

# A command line over the same two steps, for the shell runners.  They used to
# carry their own `case $(uname -s)` with a Darwin arm and an aarch64-Linux
# fallback, which made every one of them wrong on a third target; going through
# here means a new target is added once.
if __name__ == "__main__":
    import sys
    usage = ("usage: hostbuild.py cc SRC OBJ [INCLUDE...]\n"
             "       hostbuild.py link OUT OBJ...\n"
             "       hostbuild.py exe PATH")
    if len(sys.argv) < 3:
        sys.exit(usage)
    what = sys.argv[1]
    if what == "cc":
        r = cc_host(sys.argv[2], sys.argv[3], sys.argv[4:])
    elif what == "link":
        r = link(sys.argv[3:], sys.argv[2],
                 os.environ.get("BUILD", os.path.join(ROOT, "build")))
    elif what == "exe":
        print(exe(sys.argv[2]))
        sys.exit(0)
    else:
        sys.exit(usage)
    if r.returncode != 0:
        sys.stderr.write(r.stdout + r.stderr)
    sys.exit(r.returncode)


# How many times its limit a process that has not used up its CPU may still
# take on the clock, in communicate_limited.
WALL_FACTOR = 10

def wall_limit(limit):
    """The clock's limit, in communicate_limited, of a process given LIMIT
    seconds of CPU: WALL_FACTOR times LIMIT or the suite's compile limit
    (WARMC_TIMEOUT, test/hostenv.sh), whichever is longer.  A caller's LIMIT
    may be what its compile should cost -- test/run_pools.py's six seconds,
    where hashing every tail from its start took forty -- but the clock is
    there for a process that blocks, and one that only waits its turn waits
    as long as any of the suite's compiles may: CI raises WARMC_TIMEOUT to
    120 s, so 1200 s of the clock, where the pools' compile of a twentieth of
    a second was stopped after 60 s and 0.4 s of CPU in the heaviest minutes
    of a macOS nightly (2026-12-08)."""
    try:
        suite = float(os.environ.get("WARMC_TIMEOUT") or 0)
    except ValueError:
        suite = 0.0
    return WALL_FACTOR * max(limit, suite)

def cpu_seconds(pid):
    """The CPU time a running process has had, from ps, or None where there is
    no reading it: a Windows program, which MSYS2's ps does not see, or one
    that has just exited."""
    if WINDOWS:
        return None
    try:
        r = subprocess.run(["ps", "-o", "time=", "-p", str(pid)],
                           capture_output=True, text=True, timeout=30)
    except (OSError, subprocess.TimeoutExpired):
        return None
    t = r.stdout.strip()
    if r.returncode != 0 or not t:
        return None
    return ps_time(t)

def ps_time(t):
    """The seconds of ps's `time` column, [[dd-]hh:]mm:ss[.cc]: macOS prints
    0:01.23, Linux 00:00:01."""
    days, _, t = t.rpartition("-")
    secs = 0.0
    for part in t.split(":"):
        secs = secs * 60 + float(part)
    return secs + (int(days) * 86400 if days else 0)

def communicate_limited(p, limit):
    """p.communicate(), with LIMIT seconds of CPU rather than of the clock.

    A compile that wedges spends CPU; one that only waits its turn, on a
    machine running every row of make check at once, does not -- on CI's
    three macOS cores a compile of half a second of CPU (test/cases/vector.wat)
    waited past two minutes in nine rows at once.  So when LIMIT is up and
    the process has had less CPU than that, it is let go on, until it has
    had LIMIT or the clock reaches wall_limit(LIMIT).  Where the CPU time
    cannot be read (Windows) the clock alone decides, at LIMIT.  Raises
    subprocess.TimeoutExpired as communicate does, with the process running
    still; its `cpu` attribute is the CPU time it had, or None.

    Elsewhere no reading is no verdict: ps finds nothing of a process that
    ended while ps was started -- which, on a machine where a compile of 30
    ms waited out its limit, is the likely end of it -- and may not answer
    at all.  The next communicate has the first's answer at once, and the
    clock still ends the second."""
    start = time.monotonic()
    wall = wall_limit(limit)
    while True:
        try:
            return p.communicate(timeout=limit)
        except subprocess.TimeoutExpired as e:
            cpu = cpu_seconds(p.pid)
            e.cpu = cpu
            late = time.monotonic() - start >= wall
            if cpu is None and not WINDOWS and not late:
                continue
            if cpu is None or cpu >= limit or late:
                raise

def run_program(cmd, limit, **more):
    """subprocess.run(cmd, capture_output=True, text=True, **more) of a
    compiled test, with communicate_limited's LIMIT: half a second of work
    ran past 30 s of the clock beside a dozen other builds and test runs."""
    opts = dict(SPAWN, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
    opts.update(more)
    with subprocess.Popen(cmd, **opts) as p:
        try:
            out, err = communicate_limited(p, limit)
        except BaseException:
            p.kill()
            raise
    return subprocess.CompletedProcess(cmd, p.returncode, out, err)

def group_cpu_seconds(pgid, seen):
    """The CPU time the processes of the group PGID have had, as far as it
    was looked at, or None where there is no reading it.  SEEN keeps each
    one's last reading by its pid, so that one that has ended -- the compiler
    a build started, and waited for -- counts with what it was last seen to
    have had: ps shows a process its own time only, not its children's."""
    if WINDOWS:
        return None
    try:
        r = subprocess.run(["ps", "-A", "-o", "pid=,pgid=,time="],
                           capture_output=True, text=True, timeout=30)
    except (OSError, subprocess.TimeoutExpired):
        return None
    if r.returncode != 0:
        return None
    for line in r.stdout.splitlines():
        f = line.split()
        if len(f) == 3 and f[1] == str(pgid):
            try:
                seen[f[0]] = ps_time(f[2])
            except ValueError:
                pass
    return sum(seen.values())

def run_limited(cmd, limit, cwd=None, env=None):
    """subprocess.run(cmd, capture_output=True, text=True) of a command that
    starts others -- a build, whose compilers are its children -- with LIMIT
    seconds of CPU for all of them together, rather than of the clock.

    It is communicate_limited's rule for a process tree.  The command leads
    a process group of its own, whose CPU time is read as it runs
    (group_cpu_seconds); when LIMIT of the clock is up and the group has had
    less CPU than that, it is let go on, until it has had LIMIT or the clock
    reaches wall_limit(LIMIT).  A build beside every other row of the check
    only waits its turn: on CI's three macOS cores `zig build` of
    example/jit/zig, 67 s of CPU with nothing of Zig's cached, was not done
    after 2400 s (2026-12-10).  Then the whole group is killed -- the
    command alone would leave its compiler running -- and
    subprocess.TimeoutExpired raised, its `cpu` the CPU time read, or None,
    and its `clock` the time it took.  Where no CPU time is read (Windows)
    the clock alone decides, at LIMIT."""
    if WINDOWS:
        try:
            return subprocess.run(cmd, capture_output=True, text=True, timeout=limit,
                                  cwd=cwd, env=env)
        except subprocess.TimeoutExpired as e:
            e.cpu, e.clock = None, limit
            raise
    p = subprocess.Popen(cmd, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True,
                         cwd=cwd, env=env, start_new_session=True)
    start = time.monotonic()
    wall = wall_limit(limit)
    # often enough that a compiler of a few seconds is seen before it ends
    step = min(5.0, max(0.05, limit / 4.0))
    seen, cpu = {}, None
    while True:
        try:
            out, err = p.communicate(timeout=step)
            return subprocess.CompletedProcess(cmd, p.returncode, out, err)
        except subprocess.TimeoutExpired:
            now = group_cpu_seconds(p.pid, seen)
            if now is not None:
                cpu = now
            clock = time.monotonic() - start
            if clock < limit or (clock < wall and (cpu is None or cpu < limit)):
                continue
        try:
            os.killpg(p.pid, signal.SIGKILL)
        except OSError:
            pass
        try:
            out, err = p.communicate(timeout=30)
        except subprocess.TimeoutExpired:
            out = err = None   # something of it left the group with the pipes
        e = subprocess.TimeoutExpired(cmd, limit, output=out, stderr=err)
        e.cpu, e.clock = cpu, clock
        raise e

def stack_of(pid, path):
    """Where a process past its time is, as macOS's sample sees it for a
    second: its call graph's first lines, the rest in PATH, or why there is
    none.  Under make check's load, twice a compile that takes a
    tenth of a second (test/cases/vector.wat) ran past thirty in two rows at
    once, and neither did again alone."""
    # an earlier timeout's file must not stand in for this one's when sample
    # writes none
    try:
        os.remove(path)
    except OSError:
        pass
    try:
        r = subprocess.run(["sample", str(pid), "1", "-mayDie", "-file", path],
                           capture_output=True, text=True, timeout=30)
    except subprocess.TimeoutExpired:
        return "\n    (sample itself took more than 30 s)"
    except OSError as e:
        return "\n    (no sample: %s)" % e
    try:
        with open(path) as f:
            lines = f.read().splitlines()
    except OSError:
        lines = []
    at = next((i for i, l in enumerate(lines) if l.startswith("Call graph:")), None)
    if at is None:
        return "\n    (sample gave no call graph: %s)" % (r.stderr.strip()[:300] or "nothing said")
    return "\n    " + "\n    ".join(lines[at:at + 30]) + "\n    (all of it: %s)" % path
