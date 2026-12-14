#!/bin/bash
# The WASI host's sockets and its flags on stdin and stdout, on Linux, where
# rt/linuxposix.c answers fcntl, poll, accept and the rest over raw system
# calls, and where a connection does not take its listener's O_NONBLOCK as on
# macOS: test/wasi-driven/echoserver and stdioflags, and the Go HTTP server
# (test/gohttp, with go 1.22 or later on PATH), linked by warmc for Linux and
# driven by the same drivers as on macOS, inside a Debian container.
#
# And the WASI 0.2 host's name resolver for Linux (rt/wasip2dns.inc), which
# only a container can be asked in: test/wasip2/fakedns.sh gives it a hosts
# file, a resolv.conf and name servers of the test's own, and what it says
# and asks is held to test/wasip2/fakedns.expect -- and, in a second
# container whose own name has a domain, to fakedns.own.expect.  With it
# the connection to a peer outside the program (test/wasip2/sockpeer.py),
# which says the same on every system.  Both are test/wasip2/sockets.c, built by the wasi-sdk
# that `make check` fetches.  WASI_LINUX_ONLY=resolver runs the resolver's
# case alone: what a mutant of it is tried on (test/mutants/wasip2dns.py).
#
# And what a rename by a name that ends in a slash answers, which on Linux
# is the kernel's to say and not the same from every kernel: every pair of
# test/wasi-driven/renames.py's names, renamed by the host and by the
# container's kernel itself, pair by pair the same.  WASI_LINUX_ONLY=renames
# runs that case alone (test/mutants/wasifs_linux.py).

set -u
BUILD=${BUILD:-build}
WORK="$BUILD/wasilinux"
. "$(dirname "$0")/linux_image.sh"
IMAGE=localhost/warmc-wasi-linux:$LINUX_TAG

skip() { echo "wasi-linux: SKIPPED ($1)"; exit 0; }

[ "$(uname -s)" = Darwin ] || skip "it links on macOS for a Linux container"
PODMAN=$(command -v podman || command -v docker) || skip "no podman or docker"
arch=$("$PODMAN" info --format '{{.Version.OsArch}}' 2>/dev/null) ||
  skip "$(basename "$PODMAN") is installed but not running"
[ "$arch" = linux/arm64 ] ||
  skip "the container runs $arch, and warmc emits aarch64"

rm -rf "$WORK"; mkdir -p "$WORK"

if ! "$PODMAN" image exists "$IMAGE" 2>/dev/null; then
  linux_dockerfile python3 > "$WORK/Dockerfile"
  "$PODMAN" build -q -t "$IMAGE" -f "$WORK/Dockerfile" "$WORK" \
    >"$WORK/image.log" 2>&1 || skip "cannot build the $IMAGE image; see $WORK/image.log"
fi

link() {   # name wasm level
  ./$BUILD/warmc --wasi "$3" --target=linux --rt "$BUILD/warmrt.a" \
      -o "$WORK/$1" "$2" 2>"$WORK/$1.err" || {
    echo "FAIL[wasi-linux/$1]: warmc could not link it for Linux"
    sed 's/^/    /' "$WORK/$1.err"; exit 1; }
}

ONLY=${WASI_LINUX_ONLY:-}
for name in echoserver stdioflags; do
  [ -z "$ONLY" ] || continue
  ./$BUILD/warmc --emit-wasm -o "$WORK/$name.wasm" "test/wasi-driven/$name.wat" \
    2>"$WORK/$name.err" || {
    echo "FAIL[wasi-linux/$name]: warmc could not assemble it"
    sed 's/^/    /' "$WORK/$name.err"; exit 1; }
  link "$name" "$WORK/$name.wasm" -O2
done

gohttp=0
if [ -n "$ONLY" ]; then
  :
elif command -v go >/dev/null 2>&1 &&
   go env GOVERSION | awk -F'[go.]' '{ exit !($3 > 1 || ($3 == 1 && $4 >= 22)) }'; then
  GOOS=wasip1 GOARCH=wasm go build -o "$WORK/gohttp.wasm" test/gohttp/main.go \
    2>"$WORK/gohttp.go.err" || {
    echo "FAIL[wasi-linux/gohttp]: go build failed"
    sed 's/^/    /' "$WORK/gohttp.go.err"; exit 1; }
  link gohttp-O2 "$WORK/gohttp.wasm" -O2
  gohttp=1
else
  echo "wasi-linux/gohttp: SKIPPED (no go 1.22 or later on PATH)"
fi

sockets=0
renames=0
WASI_CC="$BUILD/tools/wasi-sdk/bin/clang"
if [ "$ONLY" = resolver ]; then
  :
elif [ -x "$WASI_CC" ]; then
  "$WASI_CC" --target=wasm32-wasip1 -O2 -o "$WORK/renames.wasm" \
    test/wasi-driven/renames.c 2>"$WORK/renames.cc.err" || {
    echo "FAIL[wasi-linux/renames]: wasi-sdk's clang could not build it"
    sed 's/^/    /' "$WORK/renames.cc.err"; exit 1; }
  link renames "$WORK/renames.wasm" -O2
  renames=1
else
  echo "wasi-linux/renames: SKIPPED (no $WASI_CC: run \`make wasi-sdk\`)"
fi
if [ "$ONLY" = renames ]; then
  :
elif [ -x "$WASI_CC" ]; then
  # (the version of the interfaces is for the calls that trap, which this
  # row does not make)
  "$WASI_CC" --target=wasm32-wasip2 -O2 '-DWASI_AT="@0.2.0"' -o "$WORK/sockets.wasm" \
    test/wasip2/sockets.c 2>"$WORK/sockets.cc.err" || {
    echo "FAIL[wasi-linux/sockets]: wasi-sdk's clang could not build it"
    sed 's/^/    /' "$WORK/sockets.cc.err"; exit 1; }
  link sockets "$WORK/sockets.wasm" -O2
  sockets=1
else
  echo "wasi-linux/sockets: SKIPPED (no $WASI_CC: run \`make wasi-sdk\`)"
fi

cat > "$WORK/inside.sh" <<EOF
rc=0
# (the machine's own name has a domain in the second container, where the
# resolver alone is asked, and fakedns.sh's parts are that machine's)
case \$(uname -n) in *.*) own=.own ;; *) own= ;; esac
if [ -z "$ONLY" ] && [ -z "\$own" ]; then
  /t/wasi-driven/echoserver.sh /w/echoserver /w && echo "PASS echoserver" || rc=1
  python3 /t/wasi-driven/stdioflags.py /w/stdioflags && echo "PASS stdioflags" || rc=1
fi
if [ $gohttp = 1 ] && [ -z "\$own" ]; then
  python3 /t/run_gohttp.py --exe /w/gohttp-O2 && echo "PASS gohttp" || rc=1
fi
if [ $renames = 1 ] && [ -z "\$own" ]; then
  python3 /t/wasi-driven/renames.py /w/renames && echo "PASS renames" || rc=1
fi
if [ $sockets = 1 ]; then
  bash /t/wasip2/fakedns.sh /w/sockets >/w/fakedns\$own.out 2>&1
  if cmp -s /w/fakedns\$own.out /t/wasip2/fakedns\$own.expect; then echo "PASS resolver\$own"
  else
    echo "FAIL[wasi-linux/resolver\$own]: not test/wasip2/fakedns\$own.expect:"
    diff /t/wasip2/fakedns\$own.expect /w/fakedns\$own.out | head -20 | cut -c1-200
    rc=1
  fi
  [ -z "\$own" ] || exit \$rc
  for mode in peer drop shut; do
    [ -z "$ONLY" ] || continue
    python3 /t/wasip2/sockpeer.py /w/sockets --inherit-network -- \$mode:@PORT@ >/w/\$mode.out 2>&1
    if [ \$? = 0 ] && cmp -s /w/\$mode.out /t/wasip2/sock\$mode.expect; then echo "PASS \$mode"
    else
      echo "FAIL[wasi-linux/\$mode]: not test/wasip2/sock\$mode.expect:"
      diff /t/wasip2/sock\$mode.expect /w/\$mode.out | head -10
      rc=1
    fi
  done
fi
exit \$rc
EOF
# No network in the container but its loopback: nothing these programs send
# can leave it.  CAP_NET_ADMIN, in that network of its own, is for the
# address the name servers give the loopback (test/wasip2/fakedns.py).
"$PODMAN" run --rm --network none --cap-add NET_ADMIN \
  -v "$PWD/test:/t:ro,Z" -v "$PWD/$WORK:/w:Z" "$IMAGE" \
  bash /w/inside.sh >"$WORK/run.log" 2>&1
rc=$?
if [ $sockets = 1 ]; then
  "$PODMAN" run --rm --network none --cap-add NET_ADMIN --hostname wasi.own.test \
    -v "$PWD/test:/t:ro,Z" -v "$PWD/$WORK:/w:Z" "$IMAGE" \
    bash /w/inside.sh >>"$WORK/run.log" 2>&1 || rc=1
fi
grep -v '^PASS' "$WORK/run.log" | sed 's/^/    /'
if [ "$rc" != 0 ]; then
  echo "FAIL[wasi-linux]: see above"
  exit 1
fi
echo "wasi-linux: $(grep -c '^PASS' "$WORK/run.log") case(s) pass in a Linux container"
exit 0
