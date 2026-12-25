#!/usr/bin/env bash
# Install Rust and the WASI targets used by the tests. CI caches the
# toolchain by version. We verify the SHA-256 of rustup-init, then rustup
# checks each component against the Rust release manifest.

set -euo pipefail

RUST_VERSION=1.101.0
RUSTUP_VERSION=1.29.4

exe=
case "$(uname -s)/$(uname -m)" in
  Darwin/arm64)
    triple=aarch64-apple-darwin
    sha=217d1f3386b158fa54c14e234bf59b060abfb955d511e2603e94ace0467796f8 ;;
  Linux/aarch64)
    triple=aarch64-unknown-linux-gnu
    sha=62688ed6e38d7331725d3d7d6029811188350be85d74f07f6edf22929a8a9125 ;;
  MINGW64_NT*/x86_64|CLANG64_NT*/x86_64|MSYS_NT*/x86_64)
    triple=x86_64-pc-windows-msvc exe=.exe
    sha=0dc87b5146cae6cc2f7dd73ba0c44d5937cdbb50b3937d6a5bb3b9a8f303876b ;;
  *)
    echo "install-rust: no pinned rustup for $(uname -s)/$(uname -m)" >&2
    exit 1 ;;
esac

sha256() {
  if command -v sha256sum >/dev/null 2>&1; then sha256sum "$1" | cut -d' ' -f1
  else shasum -a 256 "$1" | cut -d' ' -f1
  fi
}

# rustup's homes, where the workflows cache them: the Windows user profile
# under MSYS2, whose own $HOME is elsewhere.
if command -v cygpath >/dev/null 2>&1; then
  home=$(cygpath -u "$USERPROFILE")
else
  home=$HOME
fi
export CARGO_HOME="${CARGO_HOME:-$home/.cargo}" RUSTUP_HOME="${RUSTUP_HOME:-$home/.rustup}"
export PATH="$CARGO_HOME/bin:$PATH"
if [ -n "${GITHUB_PATH:-}" ]; then
  if command -v cygpath >/dev/null 2>&1; then cygpath -wa "$CARGO_HOME/bin"
  else echo "$CARGO_HOME/bin"
  fi >> "$GITHUB_PATH"
fi

have=$("$CARGO_HOME/bin/rustup$exe" --version 2>/dev/null | awk '{ print $2; exit }' || true)
if [ "$have" != "$RUSTUP_VERSION" ]; then
  work=$(mktemp -d)
  trap 'rm -rf "$work"' EXIT
  init="$work/rustup-init$exe"
  curl --proto '=https' --tlsv1.2 -fsSL --retry 5 -o "$init" \
    "https://static.rust-lang.org/rustup/archive/$RUSTUP_VERSION/$triple/rustup-init$exe"
  got=$(sha256 "$init")
  if [ "$got" != "$sha" ]; then
    echo "install-rust: rustup-init $RUSTUP_VERSION has SHA-256 $got, expected $sha" >&2
    exit 1
  fi
  chmod +x "$init"
  "$init" -y --profile minimal --default-toolchain none --no-modify-path
fi
rustup set auto-self-update disable
rustup toolchain install "$RUST_VERSION" --profile minimal \
  --target wasm32-wasip1 --target wasm32-wasip2
rustup default "$RUST_VERSION"
rustup --version
rustc --version
