"""The limits the rows give what they start (test/hostbuild.py, and
wruntimeout of test/hostenv.sh, which wtimeout is too), tested.

communicate_limited gives one process a limit of CPU time, run_limited a
command and everything it starts: a row's compile or build that waits its
turn beside every other row of the check is not stopped for that, one that
spends its limit is, and one that blocks is stopped by the clock, at
wall_limit of its limit.  What is checked here is which of the three a
process meets, never how long the clock took: a busy machine makes each of
them slower and none of them different.

    python3 test/run_hostlimits.py
"""
import os
import signal
import subprocess
import sys
import tempfile
import time

try:
    import resource
except ImportError:   # Windows, where the clock alone is a limit
    resource = None

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)

import hostbuild  # noqa: E402

# CPU seconds burnt, then the end; with a path, the burner's pid left there
BURN = ("import os, sys, time\n"
        "if len(sys.argv) > 2:\n"
        "    open(sys.argv[2], 'w').write(str(os.getpid()))\n"
        "t = time.process_time()\n"
        "while time.process_time() - t < float(sys.argv[1]):\n"
        "    pass\n")

fails = []


def fail(what):
    fails.append("FAIL[hostlimits]: %s" % what)


def burn(seconds, *more):
    return [sys.executable, "-c", BURN, str(seconds)] + list(more)


def quoted(cmd):
    return " ".join("'%s'" % a.replace("'", "'\\''") for a in cmd)


def suite_limit(seconds):
    """The suite's compile limit, which wall_limit reads: the clock's limit
    is ten times the longer of it and the limit asked for"""
    os.environ["WARMC_TIMEOUT"] = str(seconds)


def gone(pid):
    """Whether the process is no more, given a few seconds to be"""
    for _ in range(100):
        try:
            os.kill(pid, 0)
        except ProcessLookupError:
            return True
        except PermissionError:
            return False
        time.sleep(0.05)
    return False


def stopped(e, limit, what, for_cpu=False):
    """What every stop must be: not before LIMIT of the clock, and for the
    CPU time or the clock's limit, never for neither.  FOR_CPU: this one for
    its CPU time, which a busy machine gives it long before the clock's
    limit."""
    wall = hostbuild.wall_limit(limit)
    if e.clock < limit:
        fail("%s: stopped after %.2f s of the clock, before its %g" % (what, e.clock, limit))
    if not ((e.cpu is not None and e.cpu >= limit) or e.clock >= wall):
        fail("%s: stopped with %s s of CPU of %g, after %.2f s of the clock's %g"
             % (what, e.cpu, limit, e.clock, wall))
    if for_cpu and (e.cpu is None or e.cpu < limit or e.clock >= wall):
        fail("%s: stopped with %s s of CPU after %.2f s, not for %g s of CPU before the "
             "clock's %g" % (what, e.cpu, e.clock, limit, wall))


def one_process():
    """communicate_limited"""
    def start(cmd):
        return subprocess.Popen(cmd, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)

    def end(p):
        p.kill()
        p.communicate()

    suite_limit(60)
    p = start(burn(1000))
    t = time.monotonic()
    try:
        hostbuild.communicate_limited(p, 1.5)
        fail("a process spending CPU without end was not stopped at 1.5 s of it")
    except subprocess.TimeoutExpired as e:
        if e.cpu is None or e.cpu < 1.5:
            fail("a process spending CPU was stopped with %s s of it, not 1.5" % e.cpu)
        if time.monotonic() - t >= hostbuild.wall_limit(1.5):
            fail("a process spending CPU was stopped by the clock, not for its CPU time")
    end(p)

    p = start([sys.executable, "-c", "import time; time.sleep(2); print('slept')"])
    try:
        out, _ = hostbuild.communicate_limited(p, 0.5)
        if out != "slept\n":
            fail("a process that slept past its limit printed %r" % out)
    except subprocess.TimeoutExpired as e:
        fail("a process that slept for 2 s, on no CPU, was stopped at a limit of 0.5 s "
             "(%s s of CPU)" % e.cpu)
    end(p)

    suite_limit(0.2)
    p = start([sys.executable, "-c", "import time; time.sleep(600)"])
    t = time.monotonic()
    try:
        hostbuild.communicate_limited(p, 0.3)
        fail("a process that blocks ended by itself")
    except subprocess.TimeoutExpired as e:
        clock = time.monotonic() - t
        if e.cpu is None or e.cpu >= 0.3:
            fail("a process that blocks was stopped with %s s of CPU" % e.cpu)
        if clock < hostbuild.wall_limit(0.3):
            fail("a process that blocks was stopped after %.2f s, before the clock's %g"
                 % (clock, hostbuild.wall_limit(0.3)))
    end(p)


def program():
    """run_program"""
    suite_limit(60)
    r = hostbuild.run_program(["sh", "-c", "echo out; echo err >&2; exit 7"], 30)
    if (r.returncode, r.stdout, r.stderr) != (7, "out\n", "err\n"):
        fail("a program's status and output: %r %r %r" % (r.returncode, r.stdout, r.stderr))
    t = time.monotonic()
    try:
        hostbuild.run_program(burn(1000), 1)
        fail("a program spending CPU without end was not stopped at 1 s of it")
    except subprocess.TimeoutExpired as e:
        if e.cpu is None or e.cpu < 1 or time.monotonic() - t >= hostbuild.wall_limit(1):
            fail("a program spending CPU was stopped with %s s of it, not 1" % e.cpu)


def shell(cmd):
    """CMD under the shell suites' wruntimeout, with a limit of 1 s"""
    return subprocess.Popen(["bash", "-c", '. test/hostenv.sh; wruntimeout "$@"', "_"] + cmd,
                            stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True,
                            cwd=hostbuild.ROOT, env=dict(os.environ, WARMC_RUN_TIMEOUT="1"))


def in_shell(blocked):
    """wruntimeout, a process that BLOCKED under it since before"""
    p = shell(["sh", "-c", "sleep 2; echo slept; exit 7"])
    out, err = p.communicate()
    if p.returncode != 7 or out != "slept\n":
        fail("a program that slept past its limit in a shell suite gave %r %r %r"
             % (p.returncode, out, err))
    # (on a busy machine it may meet the clock before it has had its second)
    had = resource.getrusage(resource.RUSAGE_CHILDREN)
    p = shell(burn(1000))
    p.communicate()
    has = resource.getrusage(resource.RUSAGE_CHILDREN)
    cpu = has.ru_utime + has.ru_stime - had.ru_utime - had.ru_stime
    if p.returncode not in (128 + signal.SIGXCPU, 128 + signal.SIGKILL) and (
            p.returncode != 128 + signal.SIGALRM or cpu > 3):
        fail("a program spending CPU in a shell suite ended with %d after %.2f s of it, not 1"
             % (p.returncode, cpu))
    blocked.communicate()
    if blocked.returncode != 128 + signal.SIGALRM:
        fail("a program that blocks in a shell suite ended with %d, not by the clock"
             % blocked.returncode)


def tree(tmp):
    """run_limited"""
    suite_limit(60)
    env = dict(os.environ, HOSTLIMITS="said")
    r = hostbuild.run_limited(["sh", "-c", "pwd; echo $HOSTLIMITS; echo err >&2; exit 7"],
                              30, cwd=tmp, env=env)
    lines = r.stdout.splitlines()
    if (r.returncode != 7 or len(lines) != 2 or lines[1] != "said" or r.stderr != "err\n"
            or not os.path.samefile(lines[0], tmp)):
        fail("a command's status, output, directory and environment: %r %r %r"
             % (r.returncode, r.stdout, r.stderr))

    # a child spends the CPU, the command itself none
    pidfile = os.path.join(tmp, "burner.pid")
    try:
        hostbuild.run_limited(["sh", "-c", quoted(burn(1000, pidfile)) + " & wait"], 1.5)
        fail("a command whose child spends CPU without end was not stopped")
    except subprocess.TimeoutExpired as e:
        stopped(e, 1.5, "a child spending CPU", for_cpu=True)
        try:
            with open(pidfile) as f:
                pid = int(f.read())
        except (OSError, ValueError):
            fail("the child spending CPU left no pid")
        else:
            if not gone(pid):
                fail("the child of a stopped command runs on (pid %d)" % pid)
                os.kill(pid, 9)

    # children one after the other, each under the limit, together over it:
    # the ones that have ended count
    try:
        hostbuild.run_limited(["sh", "-c", "; ".join([quoted(burn(2))] * 5)], 3)
        fail("a command whose five children spent 2 s of CPU each, one after the other, "
             "was not stopped at 3 s")
    except subprocess.TimeoutExpired as e:
        stopped(e, 3, "children one after the other", for_cpu=True)

    # children side by side: with cores free they have the limit's CPU
    # before its clock is up, and that is no stop
    try:
        hostbuild.run_limited(["sh", "-c", " & ".join([quoted(burn(1))] * 4) + " & wait"], 2)
    except subprocess.TimeoutExpired as e:
        stopped(e, 2, "children side by side")

    try:
        r = hostbuild.run_limited(["sh", "-c", "sleep 2 & wait; echo slept"], 0.5)
        if r.stdout != "slept\n":
            fail("a command whose child slept past its limit printed %r" % r.stdout)
    except subprocess.TimeoutExpired as e:
        fail("a command whose child slept for 2 s, on no CPU, was stopped at a limit of "
             "0.5 s (%s s of CPU)" % e.cpu)

    suite_limit(0.2)
    pidfile = os.path.join(tmp, "sleeper.pid")
    try:
        hostbuild.run_limited(
            ["sh", "-c", "sleep 600 & echo $! > '%s'; wait" % pidfile], 0.3)
        fail("a command that blocks ended by itself")
    except subprocess.TimeoutExpired as e:
        stopped(e, 0.3, "a command that blocks")
        if e.cpu is None or e.cpu >= 0.3:
            fail("a command that blocks was stopped with %s s of CPU" % e.cpu)
        with open(pidfile) as f:
            pid = int(f.read())
        if not gone(pid):
            fail("the child of a command stopped by the clock runs on (pid %d)" % pid)
            os.kill(pid, 9)


def clock_alone(tmp):
    """Where no CPU time is read, the limit is the clock's"""
    r = hostbuild.run_limited(["sh", "-c", "echo out; exit 7"], 30, cwd=tmp)
    if r.returncode != 7 or r.stdout.replace("\r\n", "\n") != "out\n":
        fail("a command's status and output: %r %r" % (r.returncode, r.stdout))
    try:
        hostbuild.run_limited([sys.executable, "-c", "import time; time.sleep(600)"], 2)
        fail("a command that blocks ended by itself")
    except subprocess.TimeoutExpired as e:
        if e.cpu is not None or e.clock != 2:
            fail("a stop by the clock alone has %r s of CPU and %r s of the clock"
                 % (e.cpu, e.clock))


def main():
    with tempfile.TemporaryDirectory() as tmp:
        if hostbuild.WINDOWS:
            clock_alone(tmp)
        else:
            blocked = shell(["sleep", "600"])
            one_process()
            program()
            tree(tmp)
            in_shell(blocked)
    for f in fails:
        print(f)
    print("hostlimits: %s" % ("%d failure(s)" % len(fails) if fails else
                              "the clock alone, where no CPU time is read" if hostbuild.WINDOWS
                              else "a process and a command with its children are stopped "
                                   "for their CPU time or the clock's limit, and for no less"))
    return 1 if fails else 0


if __name__ == "__main__":
    sys.exit(main())
