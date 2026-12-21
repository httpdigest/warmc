#!/usr/bin/env bash

# The parts of the wasip2 surface the shared Go programs do not reach.
#
# test/gowasi/*.go is built for both preview1 and preview2, so it can take
# neither arguments nor an environment: wasi:cli/environment, the exit status
# a run returns, and stdin as a wasi:io stream were all uncovered.  These
# three cases are wasip2-only for that reason, and each is still differential --
# wasmtime answers all of them.
#
# The cases in C are built by wasi-sdk's clang (`make wasi-sdk`): its C
# library reaches the host by calls TinyGo's and Rust's never make, and its
# bindings (<wasi/wasip2.h>) make the rest of them by name.

set -uo pipefail
cd "$(dirname "$0")/.."

BUILD=${BUILD:-build}
. ./test/hostenv.sh

case "${WARMC_TARGET_FLAGS:-}" in
  *--target=windows*)
    echo "wasip2: SKIPPED (there is no warmwasip2-windows.a -- the preview2"
    echo "    host on Windows is a follow-up to the preview1 one in"
    echo "    rt/winposix.c)"
    exit 0;;
esac
if ! command -v tinygo >/dev/null 2>&1; then
  echo "wasip2: SKIPPED (tinygo not on PATH)"
  exit 0
fi
if ! command -v wasmtime >/dev/null 2>&1; then
  echo "wasip2: SKIPPED (wasmtime not on PATH)"
  exit 0
fi

WASMTIME=$(command -v wasmtime)
WASM_TOOLS="$BUILD/tools/bin/wasm-tools"
WASI_CC="$BUILD/tools/wasi-sdk/bin/clang"

WORK="$BUILD/wasip2run"
rm -rf "$WORK"; mkdir -p "$WORK"

printf 'one\ntwo\nthree\n' > "$WORK/stdin.txt"
# iomax measures how much of a standard input one read is given, so its own is
# longer than any host gives at once
head -c 200000 /dev/zero | tr '\0' 'z' > "$WORK/stdin-long.txt"
ARGS=(alpha beta)
ENVS=(--env PROBE=secret --env OTHER=2)

fail=0
pass=0

# The links the sandbox cases have to walk are made out here, where both
# engines see the same tree: one of them has an absolute target, which no
# guest can make -- neither host makes such a link (test/gowasi/meta.go).
seed_dir() {
  rm -rf "$1"; mkdir -p "$1"
  printf 'seed\n' > "$1/seed.txt"
  mkdir -p "$1/sub"
  printf 'nested\n' > "$1/sub/inner.txt"
  ln -s seed.txt          "$1/inside"
  ln -s /etc/hosts        "$1/abs-link"
  ln -s ../../../../etc/hosts "$1/rel-link"
  ln -s ../..             "$1/up"
  ln -s absent            "$1/dangling"
  ln -s sub               "$1/subdir-link"
}
snapshot() {
  ( cd "$1" && find . | LC_ALL=C sort && echo -- &&
    find . -type f | LC_ALL=C sort | while read -r f; do
      echo "== $f"; cat "$f"
    done ) 2>/dev/null
}

# A case's component and warmc's program of it: by TinyGo, or by wasi-sdk's
# clang with the flags that follow the source.
build_case() {
  local name="$1" src="$2"; shift 2
  local wasm="$WORK/$name.wasm"
  case "$src" in
    *.c)
      if [ ! -x "$WASI_CC" ]; then
        echo "FAIL[wasip2/$name]: $WASI_CC not found (run \`make wasi-sdk\`)"
        return 1
      fi
      if ! "$WASI_CC" --target=wasm32-wasip2 -O2 "$@" -o "$wasm" "$src" \
           2>"$WORK/$name.cc.err"; then
        echo "FAIL[wasip2/$name]: wasi-sdk's clang could not build it"
        sed 's/^/    /' "$WORK/$name.cc.err"
        return 1
      fi ;;
    *)
      if ! tinygo build -o "$wasm" -target=wasip2 "$src" \
           2>"$WORK/$name.tinygo.err"; then
        echo "FAIL[wasip2/$name]: tinygo could not build it"
        sed 's/^/    /' "$WORK/$name.tinygo.err"
        return 1
      fi ;;
  esac
  if ! ./$BUILD/warmc --wasi $WARMC_TARGET_FLAGS ${WARMC_FLAGS:-} \
        -o "$WORK/$name" "$wasm" 2>"$WORK/$name.link.err"; then
    echo "FAIL[wasip2/$name]: warmc could not build it"
    sed 's/^/    /' "$WORK/$name.link.err"
    return 1
  fi
}

# Two directories that are the roots of two file systems and have one inode
# number, where this host has such a pair: what two descriptors of one
# object are told apart from by their devices alone.  direct.c is given
# them as /v1 and /v2, and only looks at them.
TWINS=()
while read -r d; do TWINS+=("$d"); done < <(python3 - <<'PY'
import glob
import os
# the mounted file systems: Linux lists them, macOS has its volumes here
roots = ["/"] + sorted(glob.glob("/System/Volumes/*"))
try:
    with open("/proc/self/mounts") as f:
        roots += [line.split()[1] for line in f if line.startswith(("proc ", "sysfs ", "tmpfs "))]
except OSError:
    pass
seen = {}
for d in roots:
    try:
        st = os.stat(d)
        os.listdir(d)
    except (OSError, ValueError):
        continue
    for dev, other in seen.get(st.st_ino, []):
        if dev != st.st_dev:
            print(other)
            print(d)
            raise SystemExit
    seen.setdefault(st.st_ino, []).append((st.st_dev, d))
PY
)
if [ "${#TWINS[@]}" != 2 ]; then
  echo "wasip2: no two file systems' roots of one inode number on this host:" \
       "is-same-object is not asked about two devices"
fi

run_case() {
  local src="$1"
  local name; name=$(basename "${src%.*}")
  local wasm="$WORK/$name.wasm"
  local exe="$WORK/$name"

  build_case "$name" "$src" || { fail=1; return; }

  local dw="$WORK/$name.dir" dr="$WORK/$name.dir.ref"
  local stdin="$WORK/stdin.txt"
  [ "$name" = iomax ] && stdin="$WORK/stdin-long.txt"
  local more=() more_ref=()
  if [ "$name" = direct ] && [ "${#TWINS[@]}" = 2 ]; then
    more=(--dir="${TWINS[0]}::/v1" --dir="${TWINS[1]}::/v2")
    more_ref=(--dir "${TWINS[0]}::/v1" --dir "${TWINS[1]}::/v2")
  fi
  seed_dir "$dw"; seed_dir "$dr"
  if [ "$name" = sweep ]; then
    # a file from before 1970, and names that are not UTF-8 where the host
    # has such names: macOS has none
    local d
    for d in "$dw" "$dr"; do
      printf 'old\n' > "$d/old.txt"
      touch -t 196001010000 "$d/old.txt"
      mkdir "$d/odd" && : > "$d/odd/plain" &&
        { : > "$d/odd/$(printf 'b\377d')"; } 2>/dev/null
      ln -s "$(printf 't\377')" "$d/badlink" 2>/dev/null
    done
  fi
  env -i "$exe" --dir="$dw::/d" ${more[@]+"${more[@]}"} "${ENVS[@]}" -- "${ARGS[@]}" \
    >"$WORK/$name.out" 2>"$WORK/$name.err" <"$stdin"
  local rc=$?
  env -i "$WASMTIME" run --dir "$dr::/d" ${more_ref[@]+"${more_ref[@]}"} "${ENVS[@]}" \
    "$wasm" "${ARGS[@]}" >"$WORK/$name.ref.out" 2>"$WORK/$name.ref.err" <"$stdin"
  local rc_ref=$?
  snapshot "$dw" > "$WORK/$name.tree"
  snapshot "$dr" > "$WORK/$name.ref.tree"

  local bad=0
  if ! cmp -s "$WORK/$name.tree" "$WORK/$name.ref.tree"; then
    echo "FAIL[wasip2/$name]: the directory it left differs from wasmtime's"
    diff "$WORK/$name.ref.tree" "$WORK/$name.tree" | head -12 | sed 's/^/    /'
    bad=1
  fi
  if [ "$rc" != "$rc_ref" ]; then
    echo "FAIL[wasip2/$name]: exit $rc, wasmtime exits $rc_ref"
    bad=1
  fi
  if ! cmp -s "$WORK/$name.out" "$WORK/$name.ref.out"; then
    echo "FAIL[wasip2/$name]: stdout differs from wasmtime"
    diff "$WORK/$name.ref.out" "$WORK/$name.out" | head -10 | sed 's/^/    /'
    bad=1
  fi
  if ! cmp -s "$WORK/$name.err" "$WORK/$name.ref.err"; then
    echo "FAIL[wasip2/$name]: stderr differs from wasmtime"
    diff "$WORK/$name.ref.err" "$WORK/$name.err" | head -10 | sed 's/^/    /'
    bad=1
  fi
  # What iomax is there to measure, said by wasmtime: were these other
  # numbers, the host's two bounds (rt/wasip2.c's IO_FILE_MAX and
  # IO_STDIO_MAX) would be held to them all the same, and unseen
  if [ "$name" = iomax ]; then
    local line
    for line in "file write: 2097152 <nil>" "file read: 2097152 <nil> true" \
                "file read at: 2097152 <nil> true" \
                "stdout write: 65536 <nil>" "stdin read: 65536 <nil> "; do
      if ! grep -qF "$line" "$WORK/$name.ref.err"; then
        echo "FAIL[wasip2/$name]: wasmtime does not say \"$line\""
        sed 's/^/    /' "$WORK/$name.ref.err"
        bad=1
      fi
    done
  fi
  # What direct.c is there to ask, asked: a pass in which a section did not
  # run, or the two roots were not found by their names, is none
  if [ "$name" = direct ]; then
    local line
    for line in "a pollable, the first handle of all: 1" \
                "is-same-object a file opened twice: 1" \
                "set-times carried: ok" "blocking-skip 3: 3" \
                "blocking-splice 4: 4" "write-zeroes 5: ok" \
                "a read from past any offset: failed, error-code 12, described: 1" \
                "a write to a file opened to read: failed, error-code 3, described: 1" \
                "get-random-bytes of 64 MiB: 67108864 bytes, the last of them random: 1" \
                "insecure-seed, twice, is one seed: 1, and not nought: 1"; do
      if ! grep -qxF "$line" "$WORK/$name.ref.out"; then
        echo "FAIL[wasip2/$name]: wasmtime does not say \"$line\""
        bad=1
      fi
    done
    if [ "${#TWINS[@]}" = 2 ] &&
       ! grep -qxF "is-same-object two file systems' roots: 0" "$WORK/$name.ref.out"; then
      echo "FAIL[wasip2/$name]: wasmtime does not tell ${TWINS[0]} from ${TWINS[1]}"
      bad=1
    fi
    # What is the host's own to say, and not wasmtime's: an error's text,
    # which here is the error-code's name, and the resolution of the clock
    # this host reads, which is none of the clocks wasmtime reads on macOS
    seed_dir "$dw"
    env -i "$exe" --dir="$dw::/d" -- describe >"$WORK/$name.described" 2>/dev/null </dev/null
    local said
    said=$(sed -n 's/^  described as //p' "$WORK/$name.described" | LC_ALL=C sort -u |
           tr '\n' ' ')
    if [ "$said" != "[bad-descriptor] [invalid] " ]; then
      echo "FAIL[wasip2/$name]: the errors are described as $said"
      bad=1
    fi
    if ! grep -qxF "  monotonic resolution borne out by the clock's steps: 1" \
           "$WORK/$name.described"; then
      echo "FAIL[wasip2/$name]: the monotonic clock steps by less than its resolution"
      bad=1
    fi
  fi
  # What sweep.c does that this host does and wasmtime refuses, held to
  # what it is to say (test/wasip2/sweep.own): descriptors that synchronise,
  # a hard link to what a link leads to, the one bound on a name's length
  if [ "$name" = sweep ]; then
    if [ "$(grep -c . "$WORK/$name.ref.out")" -lt 19000 ] ||
       ! grep -qx "39 links on the way and 1 at the end: type 6" "$WORK/$name.ref.out" ||
       ! grep -qx "41 links at the end: error-code 15" "$WORK/$name.ref.out"; then
      echo "FAIL[wasip2/$name]: wasmtime does not print the table, or follows" \
           "other than forty links"
      bad=1
    fi
    seed_dir "$dw"
    env -i "$exe" --dir="$dw::/d" -- own >"$WORK/$name.own" 2>&1 </dev/null
    if ! cmp -s "$WORK/$name.own" test/wasip2/sweep.own; then
      echo "FAIL[wasip2/$name]: what the host does of its own is not test/wasip2/sweep.own:"
      diff test/wasip2/sweep.own "$WORK/$name.own" | head -10 | sed 's/^/    /'
      bad=1
    fi
  fi
  if [ "$bad" = 0 ]; then pass=$((pass + 1)); else fail=1; fi
}

# wasi:sockets (test/wasip2/sockets.c), a part a run: every call of a TCP
# socket in every state, the addresses, the options, bytes through
# connections, datagrams, names -- each run given the network the way the
# part needs it, under both hosts, and each agreeing with wasmtime line for
# line.  A run that takes longer than twenty seconds is one that waits for
# what will not come.
#
# Nothing these runs send leaves the machine.  Every peer is the program's
# own, on the loopback, and no name it asks about is one a name server would
# be asked for; on macOS the runs are also made where nothing else can be
# reached (test/wasip2/loopback.sb), under either host -- so that a host
# which takes a name for a domain's or reads an address wrong, as the hosts
# of test/mutants/wasip2sock.py do on purpose, reaches nobody either.  The
# system makes no such place inside another of its sandboxes: the runs are
# then made as they are, and WASIP2_SANDBOX=must makes that a failure.  (On
# Linux it is test/run_wasi_linux.sh's container that has no network.)
limited() { perl -e 'alarm shift; exec @ARGV' "$@"; }
JAIL=()
sockets_jail() {
  JAIL=()
  [ "$(uname -s)" = Darwin ] || return 0
  if sandbox-exec -f "$PWD/test/wasip2/loopback.sb" /usr/bin/true 2>/dev/null; then
    JAIL=(sandbox-exec -f "$PWD/test/wasip2/loopback.sb")
  elif [ "${WASIP2_SANDBOX:-}" = must ]; then
    echo "FAIL[wasip2/sockets]: sandbox-exec makes no sandbox here, and WASIP2_SANDBOX=must"
    fail=1
    return 1
  else
    echo "wasip2/sockets: sandbox-exec makes no sandbox here; the runs are made without one"
  fi
}
sock_part() {   # part, what a pass has to have said, then the hosts' switches
  local part="$1" must="$2"; shift 2
  local sw=("$@") sw_ref=() s
  for s in ${sw[@]+"${sw[@]}"}; do sw_ref+=(-S "${s#--}"); done
  local tag="$part${sw:+ ${sw[*]}}" o="$WORK/sockets.$part"
  limited 20 ${JAIL[@]+"${JAIL[@]}"} env -i "$WORK/sockets" ${sw[@]+"${sw[@]}"} -- "$part" \
    >"$o.out" 2>"$o.err" </dev/null
  local rcw=$?
  limited 20 ${JAIL[@]+"${JAIL[@]}"} env -i "$WASMTIME" run ${sw_ref[@]+"${sw_ref[@]}"} \
    "$WORK/sockets.wasm" "$part" \
    >"$o.ref.out" 2>"$o.ref.err" </dev/null
  local rcr=$?
  if [ "$rcr" != 0 ] || [ -s "$o.ref.err" ]; then
    echo "FAIL[wasip2/sockets/$tag]: wasmtime does not run it through (exit $rcr):"
    tail -3 "$o.ref.out" | sed 's/^/    /'
    tail -20 "$o.ref.err" | sed 's/^/    /'
    fail=1
  elif [ "$rcw" != 0 ] || [ -s "$o.err" ] || ! cmp -s "$o.out" "$o.ref.out"; then
    echo "FAIL[wasip2/sockets/$tag]: exit $rcw, and of what wasmtime prints:"
    diff "$o.ref.out" "$o.out" | head -10 | cut -c1-240 | sed 's/^/    /'
    head -3 "$o.err" | sed 's/^/    /'
    fail=1
  elif ! grep -qF -- "$must" "$o.out"; then
    echo "FAIL[wasip2/sockets/$tag]: both hosts agree, and neither says \"$must\""
    fail=1
  else
    pass=$((pass + 1))
  fi
}
sockets_cases() {
  local what o rcw rcr at
  # the version the C library imports the interfaces at, for the calls the
  # program makes by hand: read off the least program there is
  at=
  if [ -x "$WASI_CC" ] && [ -x "$WASM_TOOLS" ] &&
     echo 'int main(void) { return 0; }' |
       "$WASI_CC" --target=wasm32-wasip2 -O2 -x c - -o "$WORK/least.wasm" 2>/dev/null; then
    at=$("$WASM_TOOLS" component wit "$WORK/least.wasm" 2>/dev/null |
         sed -n 's/^ *export wasi:cli\/run\(@[0-9.]*\);.*/\1/p' | head -1)
  fi
  rm -f "$WORK/least.wasm"
  if [ -z "$at" ]; then
    echo "FAIL[wasip2/sockets]: no version of the interfaces from a program of $WASI_CC" \
         "(or no $WASM_TOOLS: run \`make wasm-tools\`)"
    fail=1
  elif ! sockets_jail; then
    :
  elif build_case sockets test/wasip2/sockets.c "-DWASI_AT=\"$at\""; then
    sock_part states  'v4 connected: accept: invalid-state | local 127.0.0.1:* remote 127.0.0.1:*' \
              --inherit-network
    sock_part addrs   'v4 tcp 224.0.0.1: start-bind invalid-argument' --inherit-network
    sock_part options 'keep-alive-idle-time 1500000000: ok, is 2000000000' --inherit-network
    sock_part io      'transfer of 5000000: sent 5000000, received 5000000, the same bytes: 1' \
              --inherit-network
    sock_part udp     'b, two: receive 2: [1 "x" from a] [0 "" from a] 2 in all' --inherit-network
    sock_part lookup  '"0x7f.1": 127.0.0.1 .' --allow-ip-name-lookup
    # the network not given, and given in part
    sock_part denied  'v4 create-tcp-socket: access-denied'
    sock_part denied  'finish-connect: access-denied' --tcp
    sock_part denied  'v4 create-tcp-socket: access-denied' --udp
    sock_part denied  'v4 create-tcp-socket: access-denied' --inherit-network --tcp=n
    sock_part denied  'v4 create-udp-socket: access-denied' --inherit-network --udp=n
    sock_part denied  '"localhost": 127.0.0.1' --allow-ip-name-lookup
    sock_part denied  '"127.0.0.1": permanent-resolver-failure' --inherit-network \
              --allow-ip-name-lookup=n --tcp=y --udp=y
    sock_part denied  'start-bind: access-denied' --inherit-network=n --tcp
    # a switch is one to the letter, with =y or =n or nothing after it;
    # what only looks like one is the program's own argument -- warmc's
    # alone to say, since wasmtime's switches are not the program's line
    o="$WORK/sockets.args"
    limited 20 ${JAIL[@]+"${JAIL[@]}"} env -i "$WORK/sockets" args --tcp=yes --udp= --tcpy \
      --inherit-network=x --tcp=n --allow-ip-name-lookup=Y -x >"$o.out" 2>"$o.err" </dev/null
    rcw=$?
    if [ "$rcw" != 0 ] || [ -s "$o.err" ] || [ "$(tr '\n' ' ' <"$o.out")" != \
         "--tcp=yes --udp= --tcpy --inherit-network=x --allow-ip-name-lookup=Y -x " ]; then
      echo "FAIL[wasip2/sockets/args]: exit $rcw, and the program's arguments are:"
      head -8 "$o.out" | sed 's/^/    /'
      head -3 "$o.err" | sed 's/^/    /'
      fail=1
    else
      pass=$((pass + 1))
    fi

    # what traps, one a run: on both hosts the call does not come back
    for what in tcp-drop-with-streams tcp-drop-with-one-stream tcp-drop-with-pollable \
                tcp-drop-stream-with-pollable tcp-drop-out-with-pollable tcp-write-unasked \
                tcp-write-twice tcp-write-too-much tcp-write-while-writing \
                tcp-write-nothing-while-writing tcp-write-after-wait tcp-write-outside \
                tcp-bind-address-case tcp-zeroes-too-many \
                tcp-blocking-write-4097 tcp-blocking-zeroes-4097 tcp-shutdown-type tcp-family \
                tcp-of-a-udp-socket tcp-dropped udp-family udp-stream-twice \
                udp-stream-with-one-left udp-stream-option-case udp-send-unasked \
                udp-send-twice udp-send-17 udp-send-option-case udp-send-address-case \
                udp-send-list-outside udp-send-data-outside udp-send-list-unaligned \
                udp-drop-with-streams udp-drop-with-one-stream udp-drop-with-pollable \
                udp-drop-in-with-pollable udp-drop-out-with-pollable lookup-drop-with-pollable \
                lookup-not-utf8 network-dropped network-of-a-socket; do
      o="$WORK/sockets.trap"
      limited 20 ${JAIL[@]+"${JAIL[@]}"} env -i "$WORK/sockets" --inherit-network \
        --allow-ip-name-lookup -- "trap:$what" >"$o.out" 2>"$o.err" </dev/null
      rcw=$?
      limited 20 ${JAIL[@]+"${JAIL[@]}"} env -i "$WASMTIME" run -S inherit-network \
        -S allow-ip-name-lookup \
        "$WORK/sockets.wasm" "trap:$what" >"$o.ref.out" 2>"$o.ref.err" </dev/null
      rcr=$?
      if [ "$(head -1 "$o.ref.out")" != "before $what" ] || [ "$rcr" = 0 ] || [ "$rcr" -gt 128 ] ||
         grep -q "^after $what" "$o.ref.out"; then
        echo "FAIL[wasip2/sockets/trap/$what]: wasmtime does not trap (exit $rcr):"
        head -3 "$o.ref.out" | sed 's/^/    /'
        fail=1
      elif ! cmp -s "$o.out" "$o.ref.out" || [ "$rcw" != 73 ] ||
           ! grep -q '^warmc-wasip2: trap: ' "$o.err"; then
        echo "FAIL[wasip2/sockets/trap/$what]: warmc does not trap where wasmtime does" \
             "(exit $rcw):"
        diff "$o.ref.out" "$o.out" | head -4 | sed 's/^/    /'
        head -3 "$o.err" | sed 's/^/    /'
        fail=1
      else
        pass=$((pass + 1))
      fi
    done
    # and a run that does none of them comes back, on both
    limited 20 ${JAIL[@]+"${JAIL[@]}"} env -i "$WORK/sockets" --inherit-network -- trap:none \
      >"$o.out" 2>"$o.err" </dev/null
    rcw=$?
    limited 20 ${JAIL[@]+"${JAIL[@]}"} env -i "$WASMTIME" run -S inherit-network \
      "$WORK/sockets.wasm" trap:none >"$o.ref.out" 2>"$o.ref.err" </dev/null
    rcr=$?
    if [ "$rcw$rcr" != 00 ] || ! cmp -s "$o.out" "$o.ref.out" || ! grep -qx "no such case" "$o.out"; then
      echo "FAIL[wasip2/sockets/trap/none]: a run that makes no call does not come back" \
           "(exit $rcw, wasmtime $rcr)"
      fail=1
    else
      pass=$((pass + 1))
    fi

    # A peer outside the program (test/wasip2/sockpeer.py), which reads only
    # when the program has gone on -- to wait for something else (peer), to
    # drop the connection (drop), or to shut its sending side down and wait
    # (shut): the bytes a write left with the host go on meanwhile, and the
    # end comes after them, as under wasmtime.
    for what in peer drop shut; do
      o="$WORK/sockets.$what"
      python3 test/wasip2/sockpeer.py ${JAIL[@]+"${JAIL[@]}"} env -i "$WORK/sockets" \
        --inherit-network -- "$what:@PORT@" >"$o.out" 2>"$o.err"
      rcw=$?
      python3 test/wasip2/sockpeer.py ${JAIL[@]+"${JAIL[@]}"} env -i "$WASMTIME" run \
        -S inherit-network "$WORK/sockets.wasm" "$what:@PORT@" >"$o.ref.out" 2>"$o.ref.err"
      rcr=$?
      if [ "$rcr" != 0 ] || ! cmp -s "$o.ref.out" "test/wasip2/sock$what.expect"; then
        echo "FAIL[wasip2/sockets/$what]: wasmtime (exit $rcr) says"
        sed 's/^/    /' "$o.ref.out" "$o.ref.err"
        fail=1
      elif [ "$rcw" != 0 ] || ! cmp -s "$o.out" "$o.ref.out"; then
        echo "FAIL[wasip2/sockets/$what]: exit $rcw, and of what wasmtime prints:"
        diff "$o.ref.out" "$o.out" | head -6 | sed 's/^/    /'
        head -3 "$o.err" | sed 's/^/    /'
        fail=1
      else
        pass=$((pass + 1))
      fi
    done
  else
    fail=1
  fi
}

# WASIP2_ONLY=sockets runs those cases alone: what a mutant of the sockets
# is tried on (test/mutants/wasip2sock.py).
if [ "${WASIP2_ONLY:-}" = sockets ]; then
  sockets_cases
  if [ "$fail" = 0 ]; then echo "wasip2: $pass sockets case(s) pass by agreeing with wasmtime"
  else echo "wasip2: failures above"; fi
  exit $fail
fi

for src in test/wasip2/*.go test/wasip2/*.c; do
  case "$src" in
    test/wasip2/traps.c|test/wasip2/closed.c|test/wasip2/sockets.c) ;;   # run below, their own way
    *) run_case "$src" ;;
  esac
done

# An argument, or a variable given by --env, that is not UTF-8 is no string a
# component could be given: the run is refused, with the usage's exit status.
# One the host's own environment holds is left out, and the rest inherited.
if [ -x "$WORK/args" ]; then
  bad=0
  env -i "$WORK/args" -- "$(printf 'b\377d')" >"$WORK/args.bad.out" 2>"$WORK/args.bad.err" </dev/null
  rc=$?
  if [ "$rc" != 74 ] || [ -s "$WORK/args.bad.out" ] ||
     ! grep -qx "warmc-wasip2: an argument that is not UTF-8" "$WORK/args.bad.err"; then
    echo "FAIL[wasip2/args]: an argument that is not UTF-8 is not refused (exit $rc)"
    bad=1
  fi
  env -i "$WORK/args" --env "$(printf 'B=\300\257')" -- x \
    >"$WORK/args.bad.out" 2>"$WORK/args.bad.err" </dev/null
  rc=$?
  if [ "$rc" != 74 ] || [ -s "$WORK/args.bad.out" ] ||
     ! grep -qx "warmc-wasip2: an --env that is not UTF-8" "$WORK/args.bad.err"; then
    echo "FAIL[wasip2/args]: an --env that is not UTF-8 is not refused (exit $rc)"
    bad=1
  fi
  env -i "$(printf 'BAD=\355\240\200')" GOOD=yes "$(printf 'FINE=\303\251')" \
    "$WORK/args" --inherit-env -- x >"$WORK/args.inh.out" 2>"$WORK/args.inh.err" </dev/null
  rc=$?
  if [ "$rc" != 0 ] ||
     ! grep -qx "$(printf 'env \\[FINE=\303\251 GOOD=yes\\]')" "$WORK/args.inh.out"; then
    echo "FAIL[wasip2/args]: of an inherited environment, the variable that is not" \
         "UTF-8 is to be left out and the others passed on (exit $rc):"
    head -5 "$WORK/args.inh.out" "$WORK/args.inh.err" | sed 's/^/    /'
    bad=1
  fi
  if [ "$bad" = 0 ]; then pass=$((pass + 1)); else fail=1; fi
fi

# A standard output whose reader is gone (test/wasip2/closed.c): every write
# to it says the stream is closed, on both hosts, and the program goes on.
# Zeroes are warmc's to answer alone -- wasmtime buffers bytes that end no
# line and calls the write done.
broken_pipe() {
  python3 -c 'import os, subprocess, sys
r, w = os.pipe()
os.close(r)
sys.exit(subprocess.call(sys.argv[1:], stdout=w, env={}))' "$@"
}
if build_case closed test/wasip2/closed.c; then
  broken_pipe "$WORK/closed" 2>"$WORK/closed.err" </dev/null
  rcw=$?
  broken_pipe "$WASMTIME" run "$WORK/closed.wasm" 2>"$WORK/closed.ref.err" </dev/null
  rcr=$?
  broken_pipe "$WORK/closed" -- zeroes 2>"$WORK/closed.zeroes.err" </dev/null
  rcz=$?
  want='blocking-write-and-flush: closed|write: closed|blocking-write-and-flush again: closed|'
  if [ "$rcr" != 0 ] || [ "$(tr '\n' '|' < "$WORK/closed.ref.err")" != "${want}done|" ]; then
    echo "FAIL[wasip2/closed]: wasmtime (exit $rcr) says"
    sed 's/^/    /' "$WORK/closed.ref.err"
    fail=1
  elif [ "$rcw" != 0 ] || ! cmp -s "$WORK/closed.err" "$WORK/closed.ref.err"; then
    echo "FAIL[wasip2/closed]: exit $rcw, and stderr differs from wasmtime"
    diff "$WORK/closed.ref.err" "$WORK/closed.err" | head -10 | sed 's/^/    /'
    fail=1
  elif [ "$rcz" != 0 ] || [ "$(tr '\n' '|' < "$WORK/closed.zeroes.err")" != \
       "${want}write-zeroes: closed|blocking-write-zeroes-and-flush: closed|done|" ]; then
    echo "FAIL[wasip2/closed]: zeroes to a closed stream (exit $rcz):"
    sed 's/^/    /' "$WORK/closed.zeroes.err"
    fail=1
  else
    pass=$((pass + 1))
  fi
else
  fail=1
fi

# The calls that trap, one a run (test/wasip2/traps.c): on both hosts the
# program says what it is about to do and is not heard from again.  The
# calls it makes by hand name the interfaces at the version the C library
# imports them at, which is read off a case built above.
WASI_AT=
[ -f "$WORK/direct.wasm" ] && [ -x "$WASM_TOOLS" ] &&
  WASI_AT=$("$WASM_TOOLS" component wit "$WORK/direct.wasm" 2>/dev/null |
            sed -n 's/^ *import wasi:filesystem\/types\(@[0-9.]*\);.*/\1/p' | head -1)
if [ -z "$WASI_AT" ]; then
  echo "FAIL[wasip2/traps]: no wasi:filesystem/types among direct.c's imports" \
       "(or no $WASM_TOOLS: run \`make wasm-tools\`)"
  fail=1
elif build_case traps test/wasip2/traps.c "-DWASI_AT=\"$WASI_AT\""; then
  for what in blocking-write-and-flush blocking-write-zeroes-and-flush \
              write write-stdout write-zeroes write-zeroes-stdout list \
              get-random-bytes get-insecure-random-bytes advice \
              new-timestamp new-timestamp-first new-timestamp-at \
              new-timestamp-at-first \
              result-outside result-outside-list result-across-the-end \
              result-across-the-end-error result-unaligned \
              result-unaligned-error result-unaligned-datetime \
              string-outside string-not-utf8 string-cut-short \
              string-surrogate string-overlong string-past-the-last \
              string-continuation string-no-continuation \
              name-at-a-file-stat-at name-at-a-file-open-at \
              name-at-a-file-metadata-hash-at \
              name-at-a-file-create-directory-at name-at-a-file-readlink-at \
              name-at-a-file-symlink-at-text name-at-a-file-symlink-at \
              name-at-a-file-rename-at-old name-at-a-file-rename-at-new \
              name-at-a-file-set-times-at \
              name-with-flags-that-are-none name-after-a-name-that-is-none \
              name-after-a-text-from-the-root new-timestamp-after-one-too-late \
              new-timestamp-at-a-file write-list poll-list poll-list-unaligned \
              poll-nothing exit-status handle-none handle-dropped \
              handle-dropped-twice handle-of-another-kind \
              stream-with-a-pollable; do
    dw="$WORK/traps.dir"; dr="$WORK/traps.dir.ref"
    seed_dir "$dw"; seed_dir "$dr"
    env -i "$WORK/traps" --dir="$dw::/d" -- "$what" \
      >"$WORK/traps.out" 2>"$WORK/traps.err" </dev/null
    rcw=$?
    env -i "$WASMTIME" run --dir "$dr::/d" "$WORK/traps.wasm" "$what" \
      >"$WORK/traps.ref.out" 2>"$WORK/traps.ref.err" </dev/null
    rcr=$?
    if [ "$(cat "$WORK/traps.ref.out")" != "before $what" ] || [ "$rcr" = 0 ]; then
      echo "FAIL[wasip2/traps/$what]: wasmtime does not trap (exit $rcr):"
      head -3 "$WORK/traps.ref.out" | sed 's/^/    /'
      fail=1
    elif [ "$(cat "$WORK/traps.out")" != "before $what" ] || [ "$rcw" != 73 ] ||
         ! grep -q '^warmc-wasip2: trap: ' "$WORK/traps.err"; then
      echo "FAIL[wasip2/traps/$what]: warmc does not trap (exit $rcw):"
      head -3 "$WORK/traps.out" | sed 's/^/    /'
      head -3 "$WORK/traps.err" | sed 's/^/    /'
      fail=1
    else
      pass=$((pass + 1))
    fi
  done
  # the calls whose last arguments go on the stack, which do not trap: both
  # hosts say the same of them, and that is that each did what it was asked
  seed_dir "$WORK/traps.dir"; seed_dir "$WORK/traps.dir.ref"
  env -i "$WORK/traps" --dir="$WORK/traps.dir::/d" -- stack \
    >"$WORK/traps.out" 2>"$WORK/traps.err" </dev/null
  rcw=$?
  env -i "$WASMTIME" run --dir "$WORK/traps.dir.ref::/d" "$WORK/traps.wasm" stack \
    >"$WORK/traps.ref.out" 2>"$WORK/traps.ref.err" </dev/null
  rcr=$?
  want='before stack|link-at: result 0|set-times: result 0|'
  want="${want}set-times: accessed 100.000000005, modified 200.000000006|"
  want="${want}set-times-at: result 0|"
  want="${want}set-times-at: accessed 300.000000007, modified 400.000000008|after stack|"
  if [ "$rcr" != 0 ] || [ "$(tr '\n' '|' < "$WORK/traps.ref.out")" != "$want" ]; then
    echo "FAIL[wasip2/traps/stack]: wasmtime (exit $rcr) says"
    sed 's/^/    /' "$WORK/traps.ref.out"
    fail=1
  elif [ "$rcw" != 0 ] || ! cmp -s "$WORK/traps.out" "$WORK/traps.ref.out" ||
       ! cmp -s "$WORK/traps.dir/seed.txt" "$WORK/traps.dir/hard.txt"; then
    echo "FAIL[wasip2/traps/stack]: exit $rcw, and of the arguments on the stack:"
    diff "$WORK/traps.ref.out" "$WORK/traps.out" | head -8 | sed 's/^/    /'
    head -3 "$WORK/traps.err" | sed 's/^/    /'
    fail=1
  else
    pass=$((pass + 1))
  fi
  # and a run that does none of them comes back, on both: what the cases
  # above would look like if they did not trap
  env -i "$WORK/traps" --dir="$WORK/traps.dir::/d" -- none \
    >"$WORK/traps.out" 2>"$WORK/traps.err" </dev/null
  rcw=$?
  env -i "$WASMTIME" run --dir "$WORK/traps.dir.ref::/d" "$WORK/traps.wasm" none \
    >"$WORK/traps.ref.out" 2>"$WORK/traps.ref.err" </dev/null
  rcr=$?
  if [ "$rcw$rcr" != 00 ] || ! cmp -s "$WORK/traps.out" "$WORK/traps.ref.out" ||
     ! grep -qx "no such case" "$WORK/traps.out"; then
    echo "FAIL[wasip2/traps/none]: a run that makes no call does not come back" \
         "(exit $rcw, wasmtime $rcr)"
    fail=1
  else
    pass=$((pass + 1))
  fi
else
  fail=1
fi

# A pointer past the end of a memory that has no guard region behind it:
# test/wasip2/unguarded.wat, a component written out by hand, whose second
# memory -- the one its calls are lowered with -- is such a one when the
# component is compiled below -O2, which it is here whatever WARMC_FLAGS
# says.  The host's own look at a result's, a list's and a string's pointer
# is then all there is, and each of the three traps, out of bounds, as under
# wasmtime; the run that hands every call a pointer inside comes back.
if [ ! -x "$WASM_TOOLS" ]; then
  echo "FAIL[wasip2/unguarded]: no $WASM_TOOLS (run \`make wasm-tools\`)"
  fail=1
elif ! "$WASM_TOOLS" parse test/wasip2/unguarded.wat -o "$WORK/unguarded.wasm" \
       2>"$WORK/unguarded.parse.err" ||
     ! ./$BUILD/warmc --wasi $WARMC_TARGET_FLAGS ${WARMC_FLAGS:-} -O1 \
       -o "$WORK/unguarded" "$WORK/unguarded.wasm" 2>"$WORK/unguarded.link.err"; then
  echo "FAIL[wasip2/unguarded]: the component could not be built"
  sed 's/^/    /' "$WORK/unguarded.parse.err" "$WORK/unguarded.link.err" 2>/dev/null
  fail=1
else
  for what in none result list string; do
    dw="$WORK/unguarded.dir"; dr="$WORK/unguarded.dir.ref"
    seed_dir "$dw"; seed_dir "$dr"
    env -i "$WORK/unguarded" --dir="$dw::/d" -- "$what" \
      >"$WORK/unguarded.out" 2>"$WORK/unguarded.err" </dev/null
    rcw=$?
    env -i "$WASMTIME" run --dir "$dr::/d" "$WORK/unguarded.wasm" "$what" \
      >"$WORK/unguarded.ref.out" 2>"$WORK/unguarded.ref.err" </dev/null
    rcr=$?
    if [ -s "$WORK/unguarded.out" ] || [ -s "$WORK/unguarded.ref.out" ]; then
      echo "FAIL[wasip2/unguarded/$what]: the component prints nothing, and something was"
      fail=1
    elif [ "$what" = none ]; then
      if [ "$rcw$rcr" != 00 ]; then
        echo "FAIL[wasip2/unguarded/none]: the run with every pointer inside does not" \
             "come back (exit $rcw, wasmtime $rcr)"
        head -3 "$WORK/unguarded.err" | sed 's/^/    /'
        fail=1
      else
        pass=$((pass + 1))
      fi
    elif [ "$rcr" = 0 ] || ! grep -q 'out of bounds' "$WORK/unguarded.ref.err"; then
      echo "FAIL[wasip2/unguarded/$what]: wasmtime does not trap out of bounds (exit $rcr)"
      fail=1
    elif [ "$rcw" != 73 ] ||
         [ "$(cat "$WORK/unguarded.err")" != "warmc-wasip2: trap: out of bounds memory access" ]; then
      echo "FAIL[wasip2/unguarded/$what]: warmc does not trap out of bounds (exit $rcw):"
      head -3 "$WORK/unguarded.err" | sed 's/^/    /'
      fail=1
    else
      pass=$((pass + 1))
    fi
  done
fi

# A handle of one kind of resource where a call takes one of another, the
# host's kinds and a component's own among them: test/wasip2/ownres.wat,
# written out by hand, since no binding would send one.  Each of the five
# traps, as under wasmtime -- a host that took a component's own resource
# for one of its kinds would read through the number the component gave it
# -- and the run that uses each as what it is comes back.
if [ ! -x "$WASM_TOOLS" ]; then
  echo "FAIL[wasip2/ownres]: no $WASM_TOOLS (run \`make wasm-tools\`)"
  fail=1
elif ! "$WASM_TOOLS" parse test/wasip2/ownres.wat -o "$WORK/ownres.wasm" \
       2>"$WORK/ownres.parse.err" ||
     ! ./$BUILD/warmc --wasi $WARMC_TARGET_FLAGS ${WARMC_FLAGS:-} \
       -o "$WORK/ownres" "$WORK/ownres.wasm" 2>"$WORK/ownres.link.err"; then
  echo "FAIL[wasip2/ownres]: the component could not be built"
  sed 's/^/    /' "$WORK/ownres.parse.err" "$WORK/ownres.link.err" 2>/dev/null
  fail=1
else
  for what in none host-call host-drop rep drop another; do
    env -i "$WORK/ownres" "$what" >"$WORK/ownres.out" 2>"$WORK/ownres.err" </dev/null
    rcw=$?
    env -i "$WASMTIME" run "$WORK/ownres.wasm" "$what" \
      >"$WORK/ownres.ref.out" 2>"$WORK/ownres.ref.err" </dev/null
    rcr=$?
    if [ -s "$WORK/ownres.out" ] || [ -s "$WORK/ownres.ref.out" ]; then
      echo "FAIL[wasip2/ownres/$what]: the component prints nothing, and something was"
      fail=1
    elif [ "$what" = none ]; then
      if [ "$rcw$rcr" != 00 ]; then
        echo "FAIL[wasip2/ownres/none]: the run that uses each handle as what it is does" \
             "not come back (exit $rcw, wasmtime $rcr)"
        head -3 "$WORK/ownres.err" | sed 's/^/    /'
        fail=1
      else
        pass=$((pass + 1))
      fi
    elif [ "$rcr" = 0 ] || ! grep -q 'used with the wrong type' "$WORK/ownres.ref.err"; then
      echo "FAIL[wasip2/ownres/$what]: wasmtime does not trap on the handle (exit $rcr)"
      fail=1
    elif [ "$rcw" != 73 ] ||
         [ "$(cat "$WORK/ownres.err")" != "warmc-wasip2: trap: unreachable executed" ]; then
      echo "FAIL[wasip2/ownres/$what]: warmc does not trap on the handle (exit $rcw):"
      head -3 "$WORK/ownres.err" | sed 's/^/    /'
      fail=1
    else
      pass=$((pass + 1))
    fi
  done
fi

# What the host asks of a component's cabi_realloc and holds its answer to:
# test/wasip2/realloc.wat, written out by hand around an allocator that
# answers a request for no bytes four ways.  A list of nothing is asked of
# the allocator all the same, once, and is where the allocator says; a
# pointer that is not aligned, or lies past the memory, traps -- each as
# under wasmtime.
if [ ! -x "$WASM_TOOLS" ]; then
  echo "FAIL[wasip2/realloc]: no $WASM_TOOLS (run \`make wasm-tools\`)"
  fail=1
elif ! "$WASM_TOOLS" parse test/wasip2/realloc.wat -o "$WORK/realloc.wasm" \
       2>"$WORK/realloc.parse.err" ||
     ! ./$BUILD/warmc --wasi $WARMC_TARGET_FLAGS ${WARMC_FLAGS:-} \
       -o "$WORK/realloc" "$WORK/realloc.wasm" 2>"$WORK/realloc.link.err"; then
  echo "FAIL[wasip2/realloc]: the component could not be built"
  sed 's/^/    /' "$WORK/realloc.parse.err" "$WORK/realloc.link.err" 2>/dev/null
  fail=1
else
  for what in empty zend misaligned outside; do
    env -i "$WORK/realloc" "$what" >"$WORK/realloc.out" 2>"$WORK/realloc.err" </dev/null
    rcw=$?
    env -i "$WASMTIME" run "$WORK/realloc.wasm" "$what" \
      >"$WORK/realloc.ref.out" 2>"$WORK/realloc.ref.err" </dev/null
    rcr=$?
    case "$what" in
      empty|zend)   say_ref=;                          say='' ;;
      misaligned)   say_ref='result not aligned'
                    say='warmc-wasi: an allocation that cabi_realloc did not align' ;;
      outside)      say_ref='beyond end of memory'
                    say='warmc-wasip2: trap: out of bounds memory access' ;;
    esac
    if [ -s "$WORK/realloc.out" ] || [ -s "$WORK/realloc.ref.out" ]; then
      echo "FAIL[wasip2/realloc/$what]: the component prints nothing, and something was"
      fail=1
    elif [ -z "$say_ref" ]; then
      if [ "$rcw$rcr" != 00 ]; then
        echo "FAIL[wasip2/realloc/$what]: a list of nothing is not where the allocator" \
             "put it, asked once (exit $rcw, wasmtime $rcr)"
        head -3 "$WORK/realloc.err" | sed 's/^/    /'
        fail=1
      else
        pass=$((pass + 1))
      fi
    elif [ "$rcr" = 0 ] || ! grep -q "$say_ref" "$WORK/realloc.ref.err"; then
      echo "FAIL[wasip2/realloc/$what]: wasmtime does not trap on the pointer (exit $rcr)"
      fail=1
    elif [ "$rcw" != 73 ] || [ "$(head -1 "$WORK/realloc.err")" != "$say" ]; then
      echo "FAIL[wasip2/realloc/$what]: warmc does not trap on the pointer (exit $rcw):"
      head -3 "$WORK/realloc.err" | sed 's/^/    /'
      fail=1
    else
      pass=$((pass + 1))
    fi
  done
fi

sockets_cases

# The hand-written probe.  warmc's text format assembles core wasm and not
# component text, so this goes through the pinned wasm-tools the same way
# test/components/calc does -- embedded against the WIT tree tinygo itself
# builds against, which is wasi-libc's, so the two are asking for the same
# interfaces.  They are asked for at that tree's version: core.wat names them
# at 0.2.0, and the version the tree's wasi:cli has is written in its place.
# A tinygo that keeps its WIT elsewhere is a failure and not a probe left
# out: the probe is the only case that makes the calls it makes.
WIT_DIR="$(tinygo env TINYGOROOT 2>/dev/null)/lib/wasi-libc/wasi/p2/wit"
WIT_VERSION=
for dep in "$WIT_DIR"/deps/wasi-cli-*; do
  [ -d "$dep" ] && WIT_VERSION=${dep##*/wasi-cli-}
done
if [ ! -x "$WASM_TOOLS" ]; then
  echo "wasip2: $WASM_TOOLS not found (run \`make wasm-tools\`)"
  fail=1
elif [ -z "$WIT_VERSION" ]; then
  echo "FAIL[wasip2/probe]: no wasi:cli WIT beside tinygo under $WIT_DIR/deps"
  fail=1
else
  P="$WORK/probe"
  sed "s/@0\\.2\\.0\\([\"#]\\)/@$WIT_VERSION\\1/" test/wasip2/probe/core.wat \
    > "$P.core.wat"
  if ! "$WASM_TOOLS" parse "$P.core.wat" -o "$P.core.wasm" \
         2>"$P.err" ||
     ! "$WASM_TOOLS" component embed --world wasi:cli/command "$WIT_DIR" \
         "$P.core.wasm" -o "$P.emb.wasm" 2>>"$P.err" ||
     ! "$WASM_TOOLS" component new "$P.emb.wasm" -o "$P.wasm" 2>>"$P.err"; then
    echo "FAIL[wasip2/probe]: wasm-tools could not build the component"
    sed 's/^/    /' "$P.err"
    fail=1
  elif ! ./$BUILD/warmc --wasi $WARMC_TARGET_FLAGS -o "$P.exe" "$P.wasm" \
          2>"$P.link.err"; then
    echo "FAIL[wasip2/probe]: warmc could not build it"
    sed 's/^/    /' "$P.link.err"
    fail=1
  else
    dw="$WORK/probe.dir"; dr="$WORK/probe.dir.ref"
    rm -rf "$dw" "$dr"; mkdir -p "$dw" "$dr"
    env -i "$P.exe" --dir="$dw::/d" <"$WORK/stdin.txt" >"$P.out" 2>"$P.stderr"
    rcw=$?
    env -i "$WASMTIME" run --dir "$dr::/d" "$P.wasm" <"$WORK/stdin.txt" \
      >"$P.ref.out" 2>"$P.ref.stderr"
    rcr=$?
    want=$(printf '1%.0s' $(seq 1 32))
    got=$(tr -d '\n' < "$P.out")
    if [ "$rcw" != "$rcr" ] || ! cmp -s "$P.out" "$P.ref.out"; then
      echo "FAIL[wasip2/probe]: exit $rcw/$rcr, warmc [$got]," \
           "wasmtime [$(tr -d '\n' < "$P.ref.out")]"
      sed 's/^/    /' "$P.stderr"
      fail=1
    elif [ "$got" != "$want" ]; then
      echo "FAIL[wasip2/probe]: both engines answer [$got], want [$want]"
      echo "    (one digit per check, in the order core.wat makes them)"
      fail=1
    else
      pass=$((pass + 1))
    fi
  fi
fi

# A core module is not a component and has no wasi:cli/run to call, so --wasi
# has to reach the preview1 host for it and the preview2 host for a component.
# Getting that backwards links a program against a host that cannot start it.
probe="$WORK/hello.wat"
cat > "$probe" <<'WAT'
(module
  (import "wasi_snapshot_preview1" "proc_exit" (func $exit (param i32)))
  (memory (export "memory") 1)
  (func (export "_start") (call $exit (i32.const 0))))
WAT
if ./$BUILD/warmc --emit-wasm -o "$WORK/hello.wasm" "$probe" 2>/dev/null &&
   ./$BUILD/warmc --wasi $WARMC_TARGET_FLAGS -o "$WORK/hello" "$WORK/hello.wasm" \
     2>"$WORK/hello.err" && "$WORK/hello"; then
  pass=$((pass + 1))
else
  echo "FAIL[wasip2/hosts]: --wasi no longer builds a preview1 core module"
  sed 's/^/    /' "$WORK/hello.err"
  fail=1
fi

# The two ways of asking for the wrong host.  Both have to be refused before
# anything is written, and to name the flag: a command linked without --wasi
# would build a program whose every wasi call traps, and --wasi on a component
# with no run has nothing to start.
refuses() {
  local what="$1" want="$2"; shift 2
  rm -f "$WORK/refused" "$WORK/refused.o"
  if "$@" -o "$WORK/refused" 2>"$WORK/refused.err"; then
    echo "FAIL[wasip2/$what]: warmc built it instead of refusing"
    fail=1
  elif ! grep -q "$want" "$WORK/refused.err"; then
    echo "FAIL[wasip2/$what]: refused without saying \"$want\":"
    sed 's/^/    /' "$WORK/refused.err"
    fail=1
  elif [ -e "$WORK/refused" ] || [ -e "$WORK/refused.o" ]; then
    echo "FAIL[wasip2/$what]: refused and left $WORK/refused or its object behind"
    fail=1
  else
    pass=$((pass + 1))
  fi
}

if [ -f "$WORK/probe.wasm" ]; then
  refuses "command-needs-wasi" "pass --wasi" \
    ./$BUILD/warmc $WARMC_TARGET_FLAGS "$WORK/probe.wasm"
fi
if [ -f "$BUILD/components/restable.wasm" ]; then
  refuses "wasi-needs-command" "does not export" \
    ./$BUILD/warmc --wasi $WARMC_TARGET_FLAGS "$BUILD/components/restable.wasm"
fi
# make builds no WASI 0.2 host for Windows, which a runtime of any name says
if [ -f "$WORK/probe.wasm" ]; then
  refuses "no-windows-host" "no WASI 0.2 host for Windows" \
    ./$BUILD/warmc --wasi --target=windows --rt "$BUILD/warmrt.a" "$WORK/probe.wasm"
fi

# Preopens named by their host path (--dir=DIR, no ::GUEST), one and two of
# them: the guest reaches each through that name, as under wasmtime.
if tinygo build -o "$WORK/preopen.wasm" -target=wasip2 test/wasip2/preopen.go \
     2>"$WORK/preopen.err" &&
   ./$BUILD/warmc --wasi $WARMC_TARGET_FLAGS -o "$WORK/preopen" "$WORK/preopen.wasm" \
     2>>"$WORK/preopen.err"; then
  p1="$PWD/$WORK/pre1" p2="$PWD/$WORK/pre2"
  mkdir -p "$p1" "$p2"; printf 'one\n' > "$p1/seed.txt"; printf 'two\n' > "$p2/seed.txt"
  for dirs in "$p1" "$p1 $p2"; do
    flags=(); for d in $dirs; do flags+=(--dir="$d"); done
    wflags=(); for d in $dirs; do wflags+=(--dir "$d"); done
    env -i "$WORK/preopen" "${flags[@]}" -- $dirs >"$WORK/preopen.out" 2>&1
    env -i "$WASMTIME" run "${wflags[@]}" "$WORK/preopen.wasm" $dirs >"$WORK/preopen.ref" 2>&1
    if cmp -s "$WORK/preopen.out" "$WORK/preopen.ref"; then
      pass=$((pass + 1))
    else
      echo "FAIL[wasip2/preopen]: --dir by host path ($dirs) differs from wasmtime"
      echo "  warmc:    $(tr '\n' '|' < "$WORK/preopen.out")"
      echo "  wasmtime: $(tr '\n' '|' < "$WORK/preopen.ref")"
      fail=1
    fi
  done
else
  echo "FAIL[wasip2/preopen]: it does not build"
  sed 's/^/    /' "$WORK/preopen.err"
  fail=1
fi

# A core instance that fails to instantiate -- here its start function traps
# -- ends the program with 71 and says why, as the preview1 host does.
cat > "$WORK/starttrap.wat" <<'WAT'
(component
  (core module $m
    (func $boom unreachable)
    (start $boom)
    (func (export "run") (result i32) (i32.const 0)))
  (core instance $i (instantiate $m))
  (type $res (result))
  (func $run (result $res) (canon lift (core func $i "run")))
  (instance $cli (export "run" (func $run)))
  (export "wasi:cli/run@0.2.0" (instance $cli)))
WAT
if "$BUILD/tools/bin/wasm-tools" parse "$WORK/starttrap.wat" -o "$WORK/starttrap.wasm" \
     2>"$WORK/starttrap.err" &&
   ./$BUILD/warmc --wasi $WARMC_TARGET_FLAGS -o "$WORK/starttrap" "$WORK/starttrap.wasm" \
     2>>"$WORK/starttrap.err"; then
  "$WORK/starttrap" >/dev/null 2>"$WORK/starttrap.out"
  rc=$?
  if [ "$rc" = 71 ] &&
     grep -q "failed to instantiate or link: unreachable executed" "$WORK/starttrap.out"; then
    pass=$((pass + 1))
  else
    echo "FAIL[wasip2/start-trap]: exit $rc, not 71 with the trap named:"
    sed 's/^/    /' "$WORK/starttrap.out"
    fail=1
  fi
else
  echo "FAIL[wasip2/start-trap]: the component does not build"
  sed 's/^/    /' "$WORK/starttrap.err"
  fail=1
fi

# Coverage, in the direction the gowasip2 surface check does not go: every
# wasi:* function rt/wasip2.c binds has to be one some component here asks
# for, or it is host code no test reaches.
#
# Asked for is not the same as entered.  A trace of every host call across the
# three wasip2 suites -- rt/wasip2.c built with -finstrument-functions and a
# hook that names the binding entered -- enters all but three, and those need
# something a suite cannot arrange:
#
#   [resource-drop]error            an `error` resource exists only after a
#                                   stream operation fails with
#                                   last-operation-failed, and every failure a
#                                   test can arrange portably -- a closed
#                                   pipe, a read past the end -- is
#                                   stream-error::closed, which carries none.
#   [resource-drop]terminal-input   a terminal handle exists only when the
#   [resource-drop]terminal-output  descriptor is a tty, and the harness
#                                   redirects all three to files so that its
#                                   output can be compared at all.
#
# What a guest's library imports it need not call: wasi-libc, which the
# guests here are built on, imports the wall clock for clock_gettime and a
# descriptor's flags for fcntl and access(), and no program of the suites
# calls them.  The probe does, as it calls the rest that no program reaches.
bound=$(sed -nE 's/.*\{ "(wasi:[^"]+)".*/\1/p' rt/wasip2.c | LC_ALL=C sort -u)
imported=$(for w in "$WORK"/*.wasm; do
             [ -f "$w" ] || continue
             ./$BUILD/warmc --dump-link "$w" 2>/dev/null |
               sed -nE 's/^canon [0-9]+: lower host "([^"]+)" "([^"]+)".*/\1#\2/p'
           done | sed -E 's/@[0-9.]+#/#/' | LC_ALL=C sort -u)
unasked=$(comm -23 <(echo "$bound") <(echo "$imported"))
if [ -n "$unasked" ]; then
  echo "FAIL[wasip2/coverage]: rt/wasip2.c binds these and no case asks for them:"
  echo "$unasked" | sed 's/^/    /'
  fail=1
else
  pass=$((pass + 1))
fi

# The bindings against the interfaces' WIT, read off the source
# (test/wasip2_layout.py): how many arguments each takes, which of them are
# on the stack, and the size and alignment of every result returned through
# a pointer.  The WIT is the one TinyGo's C library is built from.
WIT_DIR="$(tinygo env TINYGOROOT 2>/dev/null)/lib/wasi-libc/wasi/p2/wit"
if [ ! -x "$WASM_TOOLS" ] ||
   ! "$WASM_TOOLS" component wit "$WIT_DIR" --json >"$WORK/wit.json" 2>"$WORK/wit.err"; then
  echo "FAIL[wasip2/layout]: no WIT of the interfaces from $WIT_DIR" \
       "(or no $WASM_TOOLS: run \`make wasm-tools\`)"
  head -3 "$WORK/wit.err" | sed 's/^/    /'
  fail=1
elif python3 test/wasip2_layout.py "$WORK/wit.json" rt/wasip2.c rt/wasip2sock.inc \
       >"$WORK/layout.out" 2>&1; then
  pass=$((pass + 1))
else
  cat "$WORK/layout.out"
  fail=1
fi

if [ "$fail" = 0 ]; then
  echo "wasip2: $pass case(s) pass by agreeing with wasmtime on stdout," \
       "stderr and exit status"
else
  echo "wasip2: failures above"
fi
exit $fail
