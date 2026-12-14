"""Drives test/wasi-driven/renames.c on Linux: what a rename by a name that
ends in a slash answers is what the kernel answers.

    python3 test/wasi-driven/renames.py EXE

A name that ends in a slash names the entry itself, which then has to be a
directory.  Linux says so itself, and where among its other checks it says
so is the kernel's own: one refuses a file moved onto `d/`, the directory it
lies in, as no directory, another as a directory that is not empty.  The
host hands the slash on with the name (rt/wasifs.c, wasifs_two), so what it
answers is the kernel's answer whichever kernel it is -- as wasmtime's is,
which test/run_wasi.sh and test/run_wasip2.sh hold it to on a Linux
machine.

Here every pair of the names below is renamed twice, each time in a tree of
its own: once by this script, which is the kernel's answer, and once by
EXE.  The answers have to be the same pair by pair, and so do the trees
left behind.  Only on Linux; it says nothing where all is as it should be.
"""
import errno
import os
import shutil
import subprocess
import sys
import tempfile

# the kernel's errno, and preview 1's number for it
WASI = {0: 0, errno.ENOENT: 44, errno.ENOTDIR: 54, errno.EISDIR: 31, errno.EINVAL: 28,
        errno.ENOTEMPTY: 55, errno.EEXIST: 20, errno.EBUSY: 10, errno.ELOOP: 32}

# a file, a directory with a file and a directory in it, an empty directory,
# a link to each kind, a name nothing has, a name below the directory -- and
# each with a slash behind it, two slashes, or the directory's own name
NAMES = ["f", "d", "d/in", "d/sub", "e", "ld", "lf", "nope", "d/sub/x", "d/nope"]
NAMES = NAMES + [n + "/" for n in NAMES] + ["e//", "d/.", "d/./", "d/sub/.", "d/sub/./"]


def tree(at):
    os.makedirs(os.path.join(at, "d", "sub"))
    os.mkdir(os.path.join(at, "e"))
    for name in ("f", "d/in"):
        with open(os.path.join(at, name), "w") as f:
            f.write(name + "\n")
    os.symlink("d", os.path.join(at, "ld"))
    os.symlink("f", os.path.join(at, "lf"))


def left(at):
    out = []
    for where, dirs, files in os.walk(at):
        for name in dirs + files:
            path = os.path.join(where, name)
            kind = "l" if os.path.islink(path) else "d" if os.path.isdir(path) else "f"
            out.append(kind + " " + os.path.relpath(path, at))
    return sorted(out)


def main():
    exe = sys.argv[1]
    pairs = [(a, b) for a in NAMES for b in NAMES]
    top = tempfile.mkdtemp(prefix="renames.")
    try:
        kernel, host = os.path.join(top, "kernel"), os.path.join(top, "host")
        want, args = [], []
        for n, (a, b) in enumerate(pairs):
            tree(os.path.join(kernel, str(n)))
            tree(os.path.join(host, str(n)))
            try:
                os.rename(os.path.join(kernel, str(n), a), os.path.join(kernel, str(n), b))
                e = 0
            except OSError as err:
                e = err.errno
            if e not in WASI:
                print("renames: the kernel answers %s to %s -> %s, which has no number here"
                      % (errno.errorcode.get(e, e), a, b))
                return 1
            want.append(WASI[e])
            args += [a, b]
        run = subprocess.run([exe, "--dir=" + host + "::/d", "--"] + args,
                             stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                             stderr=subprocess.PIPE, timeout=120, env={})
        got = run.stdout.decode().split()
        bad = 0
        if run.returncode != 0 or run.stderr or len(got) != len(pairs):
            print("renames: exit %d, %d answers to %d pairs: %s"
                  % (run.returncode, len(got), len(pairs), run.stderr.decode()[:200]))
            return 1
        for (a, b), w, g in zip(pairs, want, got):
            if str(w) != g:
                bad += 1
                if bad <= 10:
                    print("renames: %s -> %s: errno %s, and the kernel's is %d" % (a, b, g, w))
        if left(kernel) != left(host):
            bad += 1
            mine, theirs = set(left(host)), set(left(kernel))
            print("renames: the trees left differ: %s"
                  % sorted(mine ^ theirs)[:6])
        # what the pairs have to have shown, or agreeing says nothing: a
        # file by a name with a slash is no directory, a directory by one
        # moves, and a file onto the directory it lies in is refused
        said = dict(zip(pairs, want))
        for pair, errnos in ((("f/", "nope"), (54,)), (("f", "nope/"), (54,)),
                             (("e/", "nope/"), (0,)), (("ld/", "nope"), (54,)),
                             (("d/in", "d/"), (54, 55)), (("d/", "d/sub/x"), (28,))):
            if said[pair] not in errnos:
                bad += 1
                print("renames: the kernel answers %d to %s -> %s" % (said[pair], *pair))
        if bad:
            print("renames: %d of %d pairs are not answered as the kernel answers them"
                  % (bad, len(pairs)))
            return 1
        return 0
    finally:
        shutil.rmtree(top, ignore_errors=True)


if __name__ == "__main__":
    sys.exit(main())
