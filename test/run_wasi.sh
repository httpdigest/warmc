#!/usr/bin/env bash

set -uo pipefail
cd "$(dirname "$0")/.."

BUILD=${BUILD:-build}
. ./test/hostenv.sh

if ! command -v wasmtime >/dev/null 2>&1; then
  echo "wasi: wasmtime not installed, skipping"
  exit 0
fi

WASMTIME=$(command -v wasmtime)

case "${WARMC_TARGET_FLAGS:-}" in
  *--target=windows*) WIN=1;;
  *) WIN=0;;
esac

FTAG=$(printf '%s' "${WARMC_FLAGS:-default}" | tr -c 'A-Za-z0-9' '_')
WORK="$BUILD/wasirun-$FTAG"
rm -rf "$WORK"; mkdir -p "$WORK"

fail=0
pass=0

printf 'ping\n' > "$WORK/stdin.txt"
ARGS=(alpha beta)

run_case() {
  local name="$1"; shift
  local src="test/wasi/$name.wat"
  local wasm="$WORK/$name.wasm"
  local exe="$WORK/$name"

  if ! ./$BUILD/warmc --emit-wasm -o "$wasm" "$src" 2>"$WORK/$name.asm.err"; then
    echo "FAIL[wasi/$name]: warmc could not assemble it"
    sed 's/^/    /' "$WORK/$name.asm.err"
    fail=1; return
  fi

  if ! ./$BUILD/warmc --wasi $WARMC_TARGET_FLAGS ${WARMC_FLAGS:-} \
        -o "$exe" "$wasm" 2>"$WORK/$name.link.err"; then
    echo "FAIL[wasi/$name]: warmc could not build it"
    sed 's/^/    /' "$WORK/$name.link.err"
    fail=1; return
  fi

  local dw="$WORK/$name.dir.warmc" dr="$WORK/$name.dir.ref"
  rm -rf "$dw" "$dr"; mkdir -p "$dw" "$dr"

  printf 'seed\n' > "$dw/seed.txt"; printf 'seed\n' > "$dr/seed.txt"
  printf 'secret\n' > "$WORK/$name.secret"

  env -i WARMC_WASI_PROBE=secret "$exe" --dir="$dw::/d" "${ARGS[@]}" \
    >"$WORK/$name.warmc.out" 2>"$WORK/$name.warmc.err" <"$WORK/stdin.txt"
  local rc_warmc=$?
  env -i WARMC_WASI_PROBE=secret "$WASMTIME" --dir "$dr::/d" "$wasm" "${ARGS[@]}" \
    >"$WORK/$name.ref.out" 2>"$WORK/$name.ref.err" <"$WORK/stdin.txt"
  local rc_ref=$?
  # nap times the host's timers, wasmtime's as much as warmc's.  `ok` is
  # proof: a host that rounds nap's 100us up to a millisecond cannot say it.
  # `slow` is none.  On CI's macOS arm64 machine every nap of a run was late
  # now and then, of wasmtime's run once and of warmc's once, each with the
  # other engine's run beside it on time; and wasmtime sleeps in whole
  # Windows timer ticks, so there it says `slow` always.  So a `slow` of
  # warmc's is asked about again, four times at most and each a little
  # later, and its first `ok` stands, whatever wasmtime says; on Windows it
  # is held to `ok`.  Elsewhere both saying `slow` to the end is a machine
  # too busy to wake either on time.
  if [ "$name" = nap ]; then
    local again
    for again in 1 2 3 4; do
      grep -qx ok "$WORK/$name.warmc.out" && break
      sleep "$again"
      env -i WARMC_WASI_PROBE=secret "$exe" --dir="$dw::/d" "${ARGS[@]}" \
        >"$WORK/$name.warmc.out" 2>"$WORK/$name.warmc.err" <"$WORK/stdin.txt"
      rc_warmc=$?
    done
    if [ "$WIN" = 1 ] || grep -qx ok "$WORK/$name.warmc.out"; then
      printf 'ok\n' > "$WORK/$name.ref.out"
    fi
  fi
  # wasmtime on Windows answers paths that end in a slash by rules of its own:
  # EACCES for every directory removed or unlinked through one, readlink
  # through one reading the link, a link to nothing refused with ENOENT, and
  # a create through one that fails ENOTDIR yet leaves the file behind.
  # rt/winposix.c gives the Linux host's answers throughout, so a module whose
  # $name.linux.out is recorded beside it -- what wasmtime prints on Linux, and
  # $name.linux.tree the directory it leaves -- is held to those there.
  local tree_ref="$WORK/$name.tree.ref"
  if [ "$WIN" = 1 ] && [ -f "test/wasi/$name.linux.out" ]; then
    cp "test/wasi/$name.linux.out" "$WORK/$name.ref.out"
    tree_ref="test/wasi/$name.linux.tree"
  fi

  local bad=0
  if ! cmp -s "$WORK/$name.warmc.out" "$WORK/$name.ref.out"; then
    echo "FAIL[wasi/$name]: stdout differs from wasmtime"
    echo "  warmc:    $(head -c 200 "$WORK/$name.warmc.out" | tr '\n' '|')"
    echo "  wasmtime: $(head -c 200 "$WORK/$name.ref.out" | tr '\n' '|')"
    bad=1
  fi

  if [ "$rc_warmc" = 0 ] && [ "$rc_ref" = 0 ] &&
     ! cmp -s "$WORK/$name.warmc.err" "$WORK/$name.ref.err"; then
    echo "FAIL[wasi/$name]: stderr differs from wasmtime"
    echo "  warmc:    $(head -c 200 "$WORK/$name.warmc.err" | tr '\n' '|')"
    echo "  wasmtime: $(head -c 200 "$WORK/$name.ref.err" | tr '\n' '|')"
    bad=1
  fi
  if [ "$rc_warmc" != "$rc_ref" ]; then
    echo "FAIL[wasi/$name]: exit $rc_warmc, wasmtime exit $rc_ref"
    bad=1
  fi

  ( cd "$dw" && find . | LC_ALL=C sort && echo -- && find . -type f -exec cat {} + ) \
    > "$WORK/$name.tree.warmc" 2>/dev/null
  ( cd "$dr" && find . | LC_ALL=C sort && echo -- && find . -type f -exec cat {} + ) \
    > "$WORK/$name.tree.ref" 2>/dev/null
  if ! cmp -s "$WORK/$name.tree.warmc" "$tree_ref"; then
    echo "FAIL[wasi/$name]: the directory each engine left differs"
    diff "$tree_ref" "$WORK/$name.tree.warmc" | head -12 | sed 's/^/    /'
    bad=1
  fi
  # the listings say what was there; deeptree's paths of 4000 bytes, past
  # macOS's PATH_MAX, would break du and the like in the build tree
  rm -rf "$dw" "$dr"
  if [ "$bad" = 0 ]; then pass=$((pass + 1)); else fail=1; fi
}

for src in test/wasi/*.wat; do
  run_case "$(basename "$src" .wat)"
done

# The cases that are C, built by wasi-sdk's clang (`make wasi-sdk`).  They are
# not run on Windows: wasmtime there answers names by rules of its own
# (above), which rt/winposix.c does not take, and the directories they are
# given hold links.
WASI_CC="$BUILD/tools/wasi-sdk/bin/clang"

# build_c NAME: test/wasi/NAME.c into $WORK/NAME.wasm and $WORK/NAME
build_c() {
  local name="$1"
  if [ "$WIN" = 1 ]; then
    echo "wasi/$name: SKIPPED (wasmtime on Windows answers names by its own rules)"
    return 1
  fi
  if [ ! -x "$WASI_CC" ]; then
    echo "wasi/$name: SKIPPED (no $WASI_CC: run \`make wasi-sdk\`)"
    return 1
  fi
  if ! "$WASI_CC" --target=wasm32-wasip1 -O2 -w -o "$WORK/$name.wasm" "test/wasi/$name.c" \
         2>"$WORK/$name.cc.err"; then
    echo "FAIL[wasi/$name]: wasi-sdk's clang could not build it"
    sed 's/^/    /' "$WORK/$name.cc.err"
    fail=1; return 1
  fi
  if ! ./$BUILD/warmc --wasi $WARMC_TARGET_FLAGS ${WARMC_FLAGS:-} \
         -o "$WORK/$name" "$WORK/$name.wasm" 2>"$WORK/$name.link.err"; then
    echo "FAIL[wasi/$name]: warmc could not build it"
    sed 's/^/    /' "$WORK/$name.link.err"
    fail=1; return 1
  fi
}

# seed_c DIR: what the C cases find in /d.  old.txt is from before 1970, a
# time preview 1 has no number for; inside is a link to seed.txt.
seed_c() {
  local d="$1"
  rm -rf "$d"; mkdir -p "$d/sub"
  printf 'seed\n' > "$d/seed.txt"
  printf 'nested\n' > "$d/sub/inner.txt"
  printf 'old\n' > "$d/old.txt"
  touch -t 196001010000 "$d/old.txt"
  ln -s seed.txt "$d/inside"
  # names that are not UTF-8, where the host has such names: macOS has none
  mkdir "$d/odd" && : > "$d/odd/plain" &&
    { : > "$d/odd/$(printf 'b\377d')"; } 2>/dev/null
  ln -s "$(printf 't\377')" "$d/badlink" 2>/dev/null
}

# table NAME MIN LINE...: a program that prints a table, on both hosts at
# once, each in a directory of its own: the tables and the directories left
# must be the same, and wasmtime's of MIN lines or more with each LINE in it
# -- or it is not the table, and agreeing with it says nothing.
table() {
  local name="$1" min="$2"; shift 2
  build_c "$name" || return
  local dw="$WORK/$name.dir.warmc" dr="$WORK/$name.dir.ref"
  seed_c "$dw"; seed_c "$dr"
  env -i "$WORK/$name" --dir="$dw::/d" >"$WORK/$name.warmc.out" 2>"$WORK/$name.warmc.err" \
    </dev/null &
  env -i "$WASMTIME" --dir "$dr::/d" "$WORK/$name.wasm" \
    >"$WORK/$name.ref.out" 2>"$WORK/$name.ref.err" </dev/null
  local rc_ref=$?
  wait $!
  local rc_warmc=$?
  ( cd "$dw" && find . | LC_ALL=C sort ) > "$WORK/$name.tree.warmc" 2>/dev/null
  ( cd "$dr" && find . | LC_ALL=C sort ) > "$WORK/$name.tree.ref" 2>/dev/null
  local bad=0 line
  [ "$rc_ref" = 0 ] && [ "$(grep -c . "$WORK/$name.ref.out")" -ge "$min" ] || bad=1
  for line in "$@"; do
    grep -qxF -- "$line" "$WORK/$name.ref.out" || bad=1
  done
  if [ "$bad" = 1 ]; then
    echo "FAIL[wasi/$name]: wasmtime (exit $rc_ref) does not print the table, or not" \
         "what the host is held to in it"
    head -3 "$WORK/$name.ref.err" | sed 's/^/    /'
  fi
  if [ "$rc_warmc" != "$rc_ref" ]; then
    echo "FAIL[wasi/$name]: exit $rc_warmc, wasmtime exit $rc_ref"
    head -3 "$WORK/$name.warmc.err" | sed 's/^/    /'
    bad=1
  fi
  if ! cmp -s "$WORK/$name.warmc.out" "$WORK/$name.ref.out"; then
    echo "FAIL[wasi/$name]: stdout differs from wasmtime in" \
         "$(diff "$WORK/$name.ref.out" "$WORK/$name.warmc.out" | grep -c '^>') line(s):"
    diff "$WORK/$name.ref.out" "$WORK/$name.warmc.out" | head -12 | cut -c1-200 | sed 's/^/    /'
    bad=1
  fi
  if ! cmp -s "$WORK/$name.tree.warmc" "$WORK/$name.tree.ref"; then
    echo "FAIL[wasi/$name]: the directory each engine left differs"
    diff "$WORK/$name.tree.ref" "$WORK/$name.tree.warmc" | head -12 | cut -c1-200 | sed 's/^/    /'
    bad=1
  fi
  rm -rf "$dw" "$dr"
  if [ "$bad" = 0 ]; then pass=$((pass + 1)); else fail=1; fi
}

# Preview 1 by the table (test/wasi/sweep.c): every name of a list through
# every call that takes a name, with every setting of its flags, and what the
# directory holds afterwards -- some fourteen thousand lines.
table sweep 13000 \
  "a file from before 1970: modified at 0" \
  "1970's first second and 1: modified at 1" \
  "39 links on the way and 1 at the end: errno 0" \
  "a chain of links is followed up to 40 long; 41 long is errno 32"

# ... and the calls that take a descriptor (test/wasi/fds.c): listings into
# every size of buffer and from every cookie, sizes, flags, numbers, vectors,
# polls, clocks.
table fds 220 \
  "after a change, 8: . .. a a-name-that-is-longer-than-the-others ccc dd ll zz" \
  "a write at 0 that appends: errno 0" \
  "    fs: size 14, \"0AB3456789ABAB\"" \
  "tell 1: 70" \
  "filestat 1: type 0, size 0, 0 link(s), inode 0, modified at 0" \
  "times 5, 6 by 1: errno 0, accessed 5, modified as before"

# A pointer outside the memory, or not aligned (test/wasi/ptrs.c): one case a
# run, since the call traps where it has to dereference the pointer.  Each
# case ends on both hosts the same way -- the line it prints, or a trap of
# the same kind -- and leaves the same directory.  wasmtime must trap in
# most, or agreeing with it says nothing.
ptr_case() {
  local c="$1" dw="$WORK/ptrs.$1.dir.warmc" dr="$WORK/ptrs.$1.dir.ref"
  seed_c "$dw"; seed_c "$dr"
  env -i "$WORK/ptrs" --dir="$dw::/d" --env A=b "$c" \
    >"$WORK/ptrs.$c.warmc.out" 2>"$WORK/ptrs.$c.warmc.err" </dev/null
  echo $? > "$WORK/ptrs.$c.warmc.rc"
  env -i "$WASMTIME" --dir "$dr::/d" --env A=b "$WORK/ptrs.wasm" "$c" \
    >"$WORK/ptrs.$c.ref.out" 2>"$WORK/ptrs.$c.ref.err" </dev/null
  echo $? > "$WORK/ptrs.$c.ref.rc"
  ( cd "$dw" && find . | LC_ALL=C sort ) > "$WORK/ptrs.$c.tree.warmc" 2>/dev/null
  ( cd "$dr" && find . | LC_ALL=C sort ) > "$WORK/ptrs.$c.tree.ref" 2>/dev/null
  rm -rf "$dw" "$dr"
}
if build_c ptrs; then
  cases=$(env -i "$WORK/ptrs" list)
  n=0
  for c in $cases; do
    ptr_case "$c" &
    n=$((n + 1))
    [ $((n % 16)) = 0 ] && wait
  done
  wait
  bad=0; traps=0
  for c in $cases; do
    rc_warmc=$(cat "$WORK/ptrs.$c.warmc.rc"); rc_ref=$(cat "$WORK/ptrs.$c.ref.rc")
    kind=
    if [ "$rc_ref" != 0 ] && [ ! -s "$WORK/ptrs.$c.ref.out" ]; then
      if grep -q 'Pointer not aligned' "$WORK/ptrs.$c.ref.err"; then
        kind='warmc-wasi: a pointer that is not aligned'
      elif grep -qE 'Pointer out of bounds|Pointer overflow' "$WORK/ptrs.$c.ref.err"; then
        kind='warmc-wasi: trap: out of bounds memory access'
      fi
    fi
    if [ -n "$kind" ]; then
      traps=$((traps + 1))
      if [ "$rc_warmc" != 73 ] || [ -s "$WORK/ptrs.$c.warmc.out" ] ||
         ! grep -qxF "$kind" "$WORK/ptrs.$c.warmc.err"; then
        echo "FAIL[wasi/ptrs $c]: wasmtime traps; exit $rc_warmc, and no" \
             "\`$kind\`: $(head -c 120 "$WORK/ptrs.$c.warmc.out" "$WORK/ptrs.$c.warmc.err" | tr '\n' '|')"
        bad=1
      fi
    elif [ "$rc_ref" != 0 ] || [ "$rc_warmc" != 0 ] ||
         ! cmp -s "$WORK/ptrs.$c.warmc.out" "$WORK/ptrs.$c.ref.out"; then
      echo "FAIL[wasi/ptrs $c]: exit $rc_warmc, \`$(head -c 80 "$WORK/ptrs.$c.warmc.out")\`;" \
           "wasmtime exit $rc_ref, \`$(head -c 80 "$WORK/ptrs.$c.ref.out")\`"
      bad=1
    fi
    if ! cmp -s "$WORK/ptrs.$c.tree.warmc" "$WORK/ptrs.$c.tree.ref"; then
      echo "FAIL[wasi/ptrs $c]: the directory each engine left differs"
      bad=1
    fi
  done
  if [ "$n" -lt 120 ] || [ "$traps" -lt 80 ]; then
    echo "FAIL[wasi/ptrs]: $n cases, of which wasmtime traps in $traps: not the cases," \
         "or not the wasmtime the host is held to"
    bad=1
  fi
  if [ "$bad" = 0 ]; then pass=$((pass + 1)); else fail=1; fi
fi

# The cases under test/wasi-driven need something the loop above cannot do:
# a reader on the other end of a pipe, a peer on a socket, or an answer
# wasmtime does not have.  Each brings its own driver.
build_driven() {
  local name="$1"
  local src="test/wasi-driven/$name.wat"
  DRIVEN_WASM="$WORK/$name.wasm"
  DRIVEN_EXE="$WORK/$name"
  if ! ./$BUILD/warmc --emit-wasm -o "$DRIVEN_WASM" "$src" 2>"$WORK/$name.asm.err"; then
    echo "FAIL[wasi/$name]: warmc could not assemble it"
    sed 's/^/    /' "$WORK/$name.asm.err"
    return 1
  fi
  if ! ./$BUILD/warmc --wasi $WARMC_TARGET_FLAGS ${WARMC_FLAGS:-} \
        -o "$DRIVEN_EXE" "$DRIVEN_WASM" 2>"$WORK/$name.link.err"; then
    echo "FAIL[wasi/$name]: warmc could not build it"
    sed 's/^/    /' "$WORK/$name.link.err"
    return 1
  fi
  return 0
}

# A write to a pipe whose reader has gone has to surface as EPIPE rather than
# as a full write that never happened.  It cannot be run with stdout on a file.
#
# The kernel says EPIPE (Win32 says ERROR_NO_DATA, which is EPIPE too) -- 64,
# the exit this module documents as the healthy one.  wasmtime 47 reported
# EIO for it on Windows, and since 49 its preview1 layer reports EIO on every
# host, so the status is asserted rather than diffed; that both engines fail
# the write at all is still differential.
if build_driven brokenpipe; then
  "$DRIVEN_EXE" 2>/dev/null | head -1 >/dev/null
  rc_warmc=${PIPESTATUS[0]}
  "$WASMTIME" "$DRIVEN_WASM" 2>/dev/null | head -1 >/dev/null
  rc_ref=${PIPESTATUS[0]}
  if [ "$rc_warmc" != 64 ] || [ "$rc_ref" = 0 ]; then
    echo "FAIL[wasi/brokenpipe]: exit $rc_warmc (want 64)," \
         "wasmtime exit $rc_ref (want non-zero)"
    fail=1
  else
    pass=$((pass + 1))
  fi
else
  fail=1
fi

# An exit status the process cannot exit with as it is traps, as under
# wasmtime, rather than leave the low 8 bits -- proc_exit(256) as 0, success.
if build_driven exitwide; then
  "$DRIVEN_EXE" 2>"$WORK/exitwide.err"; rc_wide=$?
  "$DRIVEN_EXE" one 2>/dev/null; rc_126=$?
  "$DRIVEN_EXE" one two 2>/dev/null; rc_125=$?
  "$WASMTIME" "$DRIVEN_WASM" 2>/dev/null; rc_ref=$?
  if [ "$rc_wide" != 73 ] || [ "$rc_126" != 73 ] || [ "$rc_125" != 125 ] || [ "$rc_ref" = 0 ] ||
     ! grep -q 'outside \[0, 126)' "$WORK/exitwide.err"; then
    echo "FAIL[wasi/exitwide]: proc_exit(256) exit $rc_wide, (126) $rc_126, (125) $rc_125" \
         "(want 73, 73, 125, and the status named); wasmtime exit $rc_ref (want non-zero)"
    fail=1
  else
    pass=$((pass + 1))
  fi
else
  fail=1
fi

# A subscription that cannot be polled is an event at once, which ends the
# wait: not the five seconds of the clock beside it.
if build_driven pollbad; then
  t0=$SECONDS
  "$DRIVEN_EXE" 2>/dev/null; rc=$?
  took=$((SECONDS - t0))
  if [ "$rc" != 18 ] || [ "$took" -ge 3 ]; then
    echo "FAIL[wasi/pollbad]: exit $rc after ${took}s (want 18, the EBADF event alone, at once)"
    fail=1
  else
    pass=$((pass + 1))
  fi
else
  fail=1
fi

# The host's errno as WASI's, against this host's own <errno.h>: every name
# WASI has, through rt/wasifs.c's table, compiled for this host alone and
# with the rest of that file dropped.  Windows answers in Linux's numbers
# through rt/winposix.c, which its own errno.h does not name.
if [ "$WIN" = 0 ]; then
  case "$(uname -s)" in
    Darwin) eflags=(-DWARMC_DARWIN=1 -Wl,-dead_strip) ;;
    *)      eflags=(-Wl,--gc-sections) ;;
  esac
  if ! cc -O1 -ffunction-sections -fdata-sections -Irt "${eflags[@]}" -o "$WORK/errno_test" \
         test/errno_test.c rt/wasifs.c 2>"$WORK/errno_test.err"; then
    echo "FAIL[wasi/errno]: the table test does not build"
    sed 's/^/    /' "$WORK/errno_test.err"
    fail=1
  elif "$WORK/errno_test" >"$WORK/errno_test.out"; then
    pass=$((pass + 1))
  else
    cat "$WORK/errno_test.out"
    fail=1
  fi
fi

# iovecs that add up to more than the 32-bit count can say: it says 2^32 - 1.
if build_driven bigiov; then
  "$DRIVEN_EXE" >/dev/null 2>"$WORK/bigiov.err"; rc=$?
  if [ "$rc" != 0 ]; then
    echo "FAIL[wasi/bigiov]: exit $rc (1: the count was not 2^32 - 1, 2: the write failed)"
    fail=1
  else
    pass=$((pass + 1))
  fi
else
  fail=1
fi

# A directory that may be searched but not read is walked through.  Not on
# Windows, whose directories have no such mode, nor as root, whom no mode
# keeps out.
if [ "$WIN" = 0 ] && [ "$(id -u)" != 0 ] && build_driven searchonly; then
  d="$WORK/searchonly.dir"; rm -rf "$d"; mkdir -p "$d/sx"; printf 'f\n' > "$d/sx/f"
  chmod 0111 "$d/sx"
  env -i "$DRIVEN_EXE" --dir="$d::/d" 2>/dev/null; rc=$?
  chmod 0755 "$d/sx"
  if [ "$rc" != 0 ]; then
    echo "FAIL[wasi/searchonly]: exit $rc (an errno: the walk could not go through sx; 100: read wrong)"
    fail=1
  else
    pass=$((pass + 1))
  fi
elif [ "$WIN" = 0 ] && [ "$(id -u)" != 0 ]; then
  fail=1
fi

# test/wasi/poll.wat reads stdin's event flags, which the corpus gives a
# file that never hangs up: here stdin is a pipe whose writer has gone, so
# the hangup flag is set where WASI puts it, the last line.  wasmtime
# reports no hangup on it, so this is asserted rather than diffed.  Not on
# Windows, where an anonymous pipe has no hangup to poll for.
if [ "$WIN" = 1 ]; then
  :
elif ./$BUILD/warmc --wasi $WARMC_TARGET_FLAGS ${WARMC_FLAGS:-} -o "$WORK/pollhup" \
     test/wasi/poll.wat 2>"$WORK/pollhup.err"; then
  got=$(: | "$WORK/pollhup" 2>/dev/null | tail -1)
  if [ "$got" != 1 ]; then
    echo "FAIL[wasi/pollhup]: the hangup flag of a closed pipe is [$got], not 1"
    fail=1
  else
    pass=$((pass + 1))
  fi
else
  echo "FAIL[wasi/pollhup]: warmc could not build test/wasi/poll.wat"
  fail=1
fi

# All four preview1 clocks answer.  wasmtime returns EBADF for ids 2 and 3, so
# the expected output is written out here rather than diffed against it.
if build_driven cpuclock; then
  got=$("$DRIVEN_EXE" 2>/dev/null | tr '\n' ' ')
  want="0 0 0 0 0 0 0 0 1 "
  if [ "$got" != "$want" ]; then
    echo "FAIL[wasi/cpuclock]: got [$got], want [$want]"
    echo "    (eight rcs for res/time over clocks 0..3, then whether"
    echo "     process_cputime_id advanced across a spin)"
    fail=1
  else
    pass=$((pass + 1))
  fi
else
  fail=1
fi

# environ_get, which needs an environment: the plain runner gives none, on
# purpose, because counts.wat is there to say that a variable set in the
# process does not reach a guest that did not ask for it.  Still differential
# -- both engines are handed the same two variables and the same arguments.
if build_driven environ; then
  env -i "$DRIVEN_EXE" --env ONE=first --env TWO=second -- alpha beta \
    >"$WORK/environ.out" 2>/dev/null
  env -i "$WASMTIME" --env ONE=first --env TWO=second "$DRIVEN_WASM" alpha beta \
    >"$WORK/environ.ref" 2>/dev/null
  if ! cmp -s "$WORK/environ.out" "$WORK/environ.ref"; then
    echo "FAIL[wasi/environ]: what the guest was handed differs from wasmtime"
    diff "$WORK/environ.ref" "$WORK/environ.out" | head -12 | sed 's/^/    /'
    fail=1
  else
    pass=$((pass + 1))
  fi
else
  fail=1
fi

# fd_allocate, fd_renumber and an advice outside the enum: preview1 defines
# all three and wasmtime 47 serves none of them, so what is expected is written
# out here rather than diffed against it.  The header on the module says why
# for each.
if build_driven fdextra; then
  d="$WORK/fdextra.dir"; rm -rf "$d"; mkdir -p "$d"
  got=$(env -i "$DRIVEN_EXE" --dir="$d::/d" 2>/dev/null)
  want="0 0 32 28 0 8 0 0 4 48 8 8 0 "
  if [ "$got" != "$want" ]; then
    echo "FAIL[wasi/fdextra]: got [$got], want [$want]"
    echo "    (allocate, filestat_get, the size it left, advise with a seventh"
    echo "     value, a directory advised, renumber onto a number not open,"
    echo "     renumber onto an open one,"
    echo "     a read through the new number, its length, the byte it read, tell"
    echo "     on the old number, renumber past the ceiling, close)"
    fail=1
  else
    pass=$((pass + 1))
  fi
else
  fail=1
fi

# A flag that preview 1 does not define is EINVAL, and what the call was asked
# is not done.  wasmtime traps on one, so what is expected is written out here.
# The header on the module says what each number is of.
if build_driven flagbits; then
  d="$WORK/flagbits.dir"; rm -rf "$d"; mkdir -p "$d"
  got=$(env -i "$DRIVEN_EXE" --dir="$d::/d" 2>/dev/null)
  want="0 28 0 28 28 28 28 8 28 0 28 0 28 0 28 28 0 28 28 0 0 44 "
  if [ "$got" != "$want" ]; then
    echo "FAIL[wasi/flagbits]: got [$got], want [$want]"
    echo "    (path_open: creating, lookupflags 2 and 1, oflags 16 and 17,"
    echo "     fdflags 32 and 0x10000, a number not open; fd_fdstat_set_flags 32"
    echo "     and 1; path_filestat_get lookupflags 2 and 1; fd_filestat_set_times"
    echo "     16 and 0; path_filestat_set_times lookupflags 2, fstflags 16,"
    echo "     neither; path_link flags 2, 1 and 0; the link opened, and the"
    echo "     file oflags 17 would have made)"
    fail=1
  elif [ "$(ls "$d" | tr '\n' ' ')" != "f g " ]; then
    echo "FAIL[wasi/flagbits]: the directory holds [$(ls "$d" | tr '\n' ' ')], want [f g ]"
    fail=1
  else
    pass=$((pass + 1))
  fi
else
  fail=1
fi

# A path component that is a separator to Win32 and a filename character
# everywhere else.  What warmc answers is the same on every host, so it is
# written out rather than diffed -- see the header on the module.
if build_driven backslash; then
  d="$WORK/backslash.dir"; rm -rf "$d"; mkdir -p "$d"
  printf 'outside
' > "$WORK/backslash.secret"
  got=$(env -i "$DRIVEN_EXE" --dir="$d::/d" 2>/dev/null)
  want="44 63 "
  if [ "$got" != "$want" ]; then
    echo "FAIL[wasi/backslash]: got [$got], want [$want]"
    echo "    (a leaf carrying a backslash is not there; the same escape"
    echo "     spelled with a slash is refused by the sandbox)"
    fail=1
  else
    pass=$((pass + 1))
  fi
else
  fail=1
fi

# A preopened listening socket, which is the only way a guest can ever reach
# the four sock_* calls.  The driver writes the replies out: wasmtime 47
# refuses -S tcplisten for wasip1.
if [ "$WIN" = 1 ]; then
  echo "wasi/echoserver: SKIPPED (sockets are not part of the Windows WASI"
  echo "    host -- rt/winposix.c answers the socket calls ENOSYS, so"
  echo "    --tcplisten has nothing to preopen; Winsock is a follow-up)"
elif build_driven echoserver; then
  if ./test/wasi-driven/echoserver.sh "$DRIVEN_EXE" "$WORK"; then
    pass=$((pass + 1))
  else
    fail=1
  fi
else
  fail=1
fi

# stdin and stdout non-blocking to the guest alone: the host files are the
# parent's too, and keep their flags after the program.  The driver holds the
# other ends of the pipes and checks their flags; wasmtime refuses
# fd_fdstat_set_flags on all three, so nothing is diffed.  Not on Windows,
# whose host keeps its flags per process already.
if [ "$WIN" = 1 ]; then
  :
elif build_driven stdioflags; then
  if python3 test/wasi-driven/stdioflags.py "$DRIVEN_EXE"; then
    pass=$((pass + 1))
  else
    fail=1
  fi
else
  fail=1
fi

declared=$(grep -oE '"[a-z0-9_]+"' rt/wasi.wat | tr -d '"' | LC_ALL=C sort -u)
bound=$(grep -oE '\{ "[a-z0-9_]+"' rt/wasi.c | sed 's/{ "//' | tr -d '"' | LC_ALL=C sort -u)
missing=$(comm -23 <(echo "$declared") <(echo "$bound"))
if [ -n "$missing" ]; then
  echo "FAIL[wasi/surface]: declared in rt/wasi.wat but bound nowhere:"
  echo "$missing" | sed 's/^/    /'
  fail=1
else
  pass=$((pass + 1))
fi

# And the other direction: a function the host binds that no module asks for
# is host code no test reaches.  A trace of every call across both preview1
# suites enters all 46; this is the part of that a suite can check by itself.
#
# These eight are reached only through the Go programs in run_gowasi.sh, which
# builds its own modules in its own directory -- so they are named here rather
# than left to make the check pass by being absent from it.
GOWASI_ONLY="fd_filestat_set_size fd_pread fd_pwrite fd_sync
             path_link path_readlink path_remove_directory path_rename"
asked=$( (grep -ho '"wasi_snapshot_preview1" "[a-z0-9_]*"' \
            test/wasi/*.wat test/wasi-driven/*.wat |
            sed -E 's/.*" "([a-z0-9_]*)"/\1/'
          echo $GOWASI_ONLY | tr ' ' '\n') | LC_ALL=C sort -u)
unasked=$(comm -23 <(echo "$bound") <(echo "$asked"))
if [ -n "$unasked" ]; then
  echo "FAIL[wasi/reach]: rt/wasi.c binds these and no module asks for them:"
  echo "$unasked" | sed 's/^/    /'
  fail=1
else
  pass=$((pass + 1))
fi

if [ "$fail" = 0 ]; then
  echo "wasi: $pass case(s) pass, most of them by agreeing with wasmtime on" \
       "stdout, stderr and exit status"
else
  echo "wasi: failures above"
fi
exit $fail
