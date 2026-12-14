# warmc

**warmc** compiles WebAssembly to native code, ahead of time or as a JIT.
Ahead of time it turns a module into a standalone executable, or into a
shared library that other languages call, which needs no JIT, interpreter or
VM process at run time. As a library, libwarmc, it is a JIT behind the
standard WebAssembly C API (`wasm.h`): a host program compiles modules in its
own process and calls them, optionally tiered, `-O0` code first and the
optimised code once it is ready.

You give the compiler a `.wasm` or `.wat` file and it produces a Linux, macOS
or Windows binary. That binary is linked against a small freestanding
runtime, which provides traps, a concurrent garbage collector for Wasm GC and
exception handling. With `--wasi` it also links a sandboxed WASI preview 1
host, or a WASI 0.2 one for a component (on Linux and macOS). The JIT
library carries the same runtime and the preview 1 host, and runs on macOS,
Linux and Windows hosts.

warmc is written in C11 with no LLVM or other compiler-library dependency.
Everything between the WebAssembly bytes and the finished executable is
written from scratch: the text-format assembler, the validator, an SSA
optimiser, instruction selectors and register allocators for AArch64 and
x86-64, ELF, Mach-O and COFF object writers, a linker, and the JIT's loader,
which places the same code in the running process.

```console
$ build/warmc --target macos --rt build/warmrt-macos.a --wasi -o hello example/tinygo/main.wasm
$ ./hello --dir=.
Hello world!
```

---

## Features

- **Native output for three platforms**

  | `--target` | Output | ISA |
  |---|---|---|
  | `linux` (default) | static ELF executable, no libc | AArch64 |
  | `macos` | Mach-O PIE, ad-hoc code-signed, linked to libSystem | arm64 |
  | `windows` | PE32+ console executable | x86-64-v3 (AVX2, BMI2, FMA) |

  Cross-compiling works out of the box: any host can produce any of the
  three, using the runtime archives that `make` builds for every target
  (WASI 0.2 programs only for Linux and macOS).
  With `--shared`, each target gets a shared library instead: a `.so`, a
  `.dylib` or a `.dll`.
- **A JIT behind the WebAssembly C API.** libwarmc implements `wasm.h`
  (wasm-c-api, byte for byte) on macOS and Linux (AArch64) and Windows
  (x86-64), with `include/warm.h` for what the standard has no word for. It
  compiles a whole module at once to the code `-c` makes, in less memory
  than wasmtime takes, or tiered: ready to run at `-O0` in a fraction of a
  full compile's time (Go's `net/http` server in 195 ms, where wasmtime
  takes 256), the optimised code sent in once a thread of the library's has
  made it. Each store is apart from the others, its GC heap and collector
  its own, and threads run in different stores at once: a server calls into
  a store for each request on every thread it serves from. See [A
  JIT](#a-jit-libwarmc-and-the-c-api).

- **Self-contained toolchain.** warmc links executables and shared libraries
  itself. It reads `.a` archives and ELF, Mach-O and COFF objects,
  dead-strips unused sections, and resolves Windows DLL imports from a
  built-in table. It needs no `ld`, SDK import libraries or `lld` for normal
  use.
- **WebAssembly 3.0.** This covers the 1.0 and 2.0 core (2.0 brings
  multi-value, bulk memory, reference types and **SIMD**) plus typed function
  references, **GC** (structs, arrays, i31, casts), **relaxed SIMD**, **tail
  calls**, **exception handling** (`try_table` / `exnref`), **memory64** and
  table64, **multi-memory**, and extended constant expressions. See
  [WebAssembly feature support](#webassembly-feature-support).
- **Stack switching.** The stack-switching proposal's continuations
  (`cont.new`, `cont.bind`, `suspend`, `resume`, `resume_throw`,
  `resume_throw_ref`, `switch`) are on by default, ahead of time and in the
  JIT, on every target. Each continuation runs on a stack of its own, and a
  switch jumps straight from one fiber's compiled code to the other's: a
  suspension and its resume take 21 ns together on an Apple M-series core
  (a generator's ten million values in 0.21 s). `--wasm=3.0` refuses what
  Wasm 3.0 does not have.
- **Passes the official spec testsuite.** The 259 core `.wast` files of the
  pinned upstream testsuite (its top level, compiled with `--wasm=3.0`), the
  four of its `proposals/` directories for the compact import section and
  the extended name section, and the stack-switching proposal's own tests
  and seventeen example programs (schedulers, actors, pipes, generators,
  async/await; from its repository, pinned by commit) pass with zero
  failures: 7,285 validation and 61,125 execution checks, counting each
  module that must compile and each instantiation as well as the
  assertions, at `-O0`, `-O1`, `-O2`, `-O2 --profile=deterministic` and in
  the JIT. The testsuite's other proposals' directories are of proposals
  warmc does not implement, and `legacy/` and the top `custom/` are not
  run. The text format is checked through warmc's own text front end: the
  quoted modules, malformed ones among them, go to it directly, and the
  5,453 modules the files write as text are assembled by it to the bytes
  wasm-tools makes of them.
- **Optimising compiler.** It optimises over SSA with block parameters. Passes
  include:
  - inlining and devirtualisation, repeated as each exposes more: a call on
    an object whose class is known resolves through its constant vtable, and
    a throw inlined beside its catch becomes a jump
  - dominator-based CSE, LICM, loop rotation and unrolling
  - an auto-vectoriser, with runtime alias checks
  - bounds-check elimination and guard-page memory
  - escape analysis for GC allocations, partial too: an object that escapes
    on some paths is allocated only on those, and one merged with null
    becomes its fields and a flag
  - store-to-load forwarding
  - magic-number division, and 128-bit multiplies written in 32-bit halves
    turned back into `mul` and `umulh`/`smulh`
  - a linear-scan register allocator that runs under several spill rules and
    keeps the cheapest, with rematerialisation, a second-chance pass and
    live-range splitting at loop boundaries; a loop parameter shares its
    register with the value its back edge hands it wherever the two are never
    live at once, though a value read on an exit laid out after the loop
    makes their intervals overlap, and however long either lives beside the
    other, so the back edge carries no move and a scanner's place in its
    input is one register through every loop that steps it -- but
    not a `bfi` that inserts the parameter's own field, `hw << 8 & 0xff00
    | c`, which in the parameter's register would be made through a
    scratch register and copies on the chain the loop carries
    (`cbench/strings`' two-byte `strstr` takes 0.85 the time apart)
  - rewrites of what particular producers emit: GHC's trampoline becomes tail
    calls, and Go's stack pointer travels in registers
  - at `-O3`, also fused multiply-adds, the removal of stores into C
    frames that nothing reads again, small recursions that accumulate
    their calls' results made loops, float sums and products taken in
    vector lanes, and address adds taken as if they did not wrap, which
    wasm's semantics do not allow

  Functions compile in parallel and are laid out in a deterministic order.
- **Fast code.** Across 364 benchmark kernels compiled from Go, TinyGo, Rust,
  Zig, AssemblyScript, Kotlin, Java, C, C++ and Haskell, warmc's steady-state
  code -- ahead of time and in the JIT alike, whose code is the same --
  takes 0.45× wasmtime's time (geometric mean), with much lower peak
  memory. Against the same programs compiled natively (at `-O2` or the
  nearest level each toolchain has), over the 300 kernels with a native
  ratio, it takes 1.02× the time. See [Performance](#performance).
- **Runtime for modern languages:**
  - a concurrent, compacting, ZGC-style collector with coloured pointers,
    precise stack maps and load barriers
  - table-driven exception unwinding through its own unwind tables
  - guard-page trapping and stack-overflow detection
- **WASI preview 1.** All 46 `wasi_snapshot_preview1` functions are bound. The
  sandbox is capability-based: preopened directories, no `..` escapes,
  symlinks resolved by hand, and an opt-in environment and TCP listener.
- **WASI 0.2 and the Component Model.** warmc runs `wasi:cli` command
  components, such as TinyGo or Rust `wasm32-wasip2` output, against built-in
  `wasi:cli`, `wasi:clocks`, `wasi:filesystem`, `wasi:io`, `wasi:random` and
  `wasi:sockets` hosts. It also links multi-module components together,
  generating canonical-ABI adapters between them.
- **Inspection tools.** You can dump a component's structure, its
  canonical-ABI layout, the generated adapter code, the resolved instance
  graph, the WIT it implies, or any WIT package.
- **Runs exports directly.** Built without `--wasi`, a program is a harness
  that calls any export by name from the command line, which is handy for
  testing and timing a module.
- **Embeddable.** Compile with `-c` to get a relocatable object that exposes
  one module descriptor. A small C API instantiates modules, wires them
  together, binds host functions and calls exports.
- **Shared libraries.** With `--shared`, each exported function whose
  parameters and results are `i32`, `i64`, `f32` or `f64` becomes a C
  function, declared in a generated header. C, C++, Python's `ctypes`, Java's
  foreign function API or any other C FFI can call it.
- **Custom sections.** The module's custom sections go into the output, in a
  section of their own that tools can read, and the runtime hands them out by
  name.

---

## Building

### Prerequisites

| Tool | Why |
|---|---|
| **clang** with the AArch64 and X86 backends (a recent LLVM; Homebrew's works) | builds `warmc` and cross-compiles the three runtimes |
| **llvm-ar** | archives the runtimes (Linux archives fall back to `ar`; the macOS and Windows ones need `llvm-ar`, which Xcode does not have) |
| **lld** | links the ThinLTO build, whose objects GNU ld cannot read (the Makefile asks for it on Linux; MSYS2's CLANG64 clang uses it by default) |
| GNU **make** | the build |

Homebrew's LLVM is keg-only: put `$(brew --prefix llvm)/bin` on `PATH`, or
set `CC` and `XCC` to its `clang`.

Supported build hosts, the three CI builds and tests on:
- macOS on Apple silicon
- Linux on AArch64
- Windows x86-64 under an MSYS2 shell (CI uses CLANG64)

The Makefile tunes the compiler for a particular CPU: `-mcpu=apple-m4` on
macOS and `-march=x86-64-v3` (AVX2, BMI2) on Windows. On an older Mac, or a
Windows machine without AVX2, build it with `make HOST_TUNE=`. On other
hosts, such as Linux x86-64, warmc builds and cross-compiles, but CI does
not cover them; the test suite then runs AArch64 output under
`qemu-aarch64`. An Intel Mac takes the Linux path of the Makefile and is not
supported.

### Build

```sh
make -j
```

This builds everything into `build/`:

| Artefact | Purpose |
|---|---|
| `build/warmc` | the compiler |
| `build/warmrt.a`, `warmrt-macos.a`, `warmrt-windows.a` | the runtime for the Linux, macOS and Windows targets |
| `build/warmwasi.a`, `warmwasi-macos.a`, `warmwasi-windows.a` | WASI preview 1 hosts |
| `build/warmwasip2.a`, `warmwasip2-macos.a` | WASI 0.2 hosts (there is none for Windows) |
| `build/warmgcth*.a` | the runtime plus GC thread self-tests, used by the test suite |
| `build/a64_test` | the AArch64 encoder's self-test (`make check-encoder` runs it with the x86-64 one) |

`make jit` builds the JIT on top of that: `build/libwarmc.dylib` on macOS,
`build/libwarmc.so` on Linux, `build/libwarmc.dll` with its import library
`build/libwarmc.dll.a` on Windows, and `build/warmrun`, which runs a module
through it.

`BUILD=DIR` builds into another directory. `make clean` removes `build/`,
including the pinned dependencies cached there (the spec testsuite,
`wasm-tools`, wasi-sdk, TeaVM and the Kotlin stdlib), which the targets that
need them fetch again. `make asan` and `make tsan` build sanitiser versions of the
compiler, `build/warmc-asan` and `build/warmc-tsan`; `make asan` also builds
`build/dns_test`, the Linux WASI 0.2 host's resolver under the sanitizers.

---

## Quick start

```sh
make -j

# Linking needs a runtime archive for the target: pass --rt, or set WARMC_RT once.
export WARMC_RT=$PWD/build/warmrt-macos.a

# A WASI program (here, a hand-written one from the test suite)
build/warmc --target macos --wasi -o hello test/wasi/hello.wat
./hello
```

On Linux, set `WARMC_RT=$PWD/build/warmrt.a` and leave out `--target macos`.

> **Note:** the default target is `linux`, even on a macOS host. Pass
> `--target macos` to get a binary you can run on the Mac.

The `example/` directory has two real-world inputs, each with its pre-built
`.wasm` and a macOS binary, and `example/jit/`, hosts of the JIT in ten
languages (see [A JIT](#a-jit-libwarmc-and-the-c-api)).

```sh
# TinyGo: prints, then writes ./helloworld.txt, so it needs a preopened directory
build/warmc --target macos --wasi -o tinygo-hello example/tinygo/main.wasm
./tinygo-hello --dir=.

# Kotlin/Wasm (uses Wasm GC)
build/warmc --target macos --wasi -o kt-hello example/kotlin/out/hello.wasm
./kt-hello                # points = 5, sum = 70
```

The same programs through the JIT, compiled in the process that runs them:

```sh
make jit
build/warmrun test/wasi/hello.wat
build/warmrun --dir=. example/tinygo/main.wasm
build/warmrun --tiered example/kotlin/out/hello.wasm    # -O0 first, -O2 behind it
```

---

## Usage

```
warmc [options] input.wasm|input.wat
```

A file named `*.wat` is read as text and one named `*.wasm` as binary. For
any other name, warmc decides from the contents: binary if they begin with
the `\0asm` magic number, text otherwise.

### Choosing a target

| Target | Flags | Default output |
|---|---|---|
| Linux / AArch64 | `--rt build/warmrt.a` | `a.out` |
| macOS / arm64 | `--target macos --rt build/warmrt-macos.a` | `a.out` |
| Windows / x86-64 | `--target windows --rt build/warmrt-windows.a` | `a.exe` |

The runtime archive has to be the one for the target: warmc does not pick it
from `--target`, and linking another fails (`link: wasi.o is not a 64-bit
Mach-O object`). `WARMC_RT` sets it once.

`-o FILE` names the output. `-c` stops after writing a relocatable object
(`out.o` unless you pass `-o`). `--shared` builds a shared library, by default
`libNAME.so`, `libNAME.dylib` or `NAME.dll` for an input named `NAME.wasm` or
`NAME.wat` (see [Shared libraries](#shared-libraries)).

When you pass `--wasi`, warmc finds the matching host archive next to the
runtime by name: `warmrt-macos.a` becomes `warmwasi-macos.a` for a core module
and `warmwasip2-macos.a` for a component. A runtime whose name does not start
with `warmrt` gives nothing to derive it from. Use `--wasi=PATH`, or
`WARMC_WASI`, to choose a different host archive. There is no WASI 0.2 host
for Windows.

### Running exports directly: the CLI harness

If you compile a module **without** `--wasi`, the executable becomes a small
harness that calls any export by name. (A module that imports
`wasi_snapshot_preview1` needs `--wasi`, or `-c` to link a host of your own;
warmc refuses to build it as a harness.)

```wat
;; fib.wat
(module
  (func $fib (export "fib") (param $n i32) (result i64)
    (if (result i64) (i32.lt_u (local.get $n) (i32.const 2))
      (then (i64.extend_i32_u (local.get $n)))
      (else (i64.add (call $fib (i32.sub (local.get $n) (i32.const 1)))
                     (call $fib (i32.sub (local.get $n) (i32.const 2)))))))
  (func (export "div") (param i32 i32) (result i32)
    (i32.div_s (local.get 0) (local.get 1))))
```

```console
$ build/warmc --target macos --rt build/warmrt-macos.a -o fib fib.wat
$ ./fib                       # no _start or main export, so it lists the exports
exports:
  fib (i32) -> i64
  div (i32, i32) -> i32
$ ./fib fib 40
i64:102334155
$ ./fib div 1 0
trap: integer divide by zero
$ echo $?
1
```

The harness accepts:

```
PROG [--catch] [--bench N] EXPORT ARGS... [-- EXPORT ARGS...]...
```

- With **no arguments**, the harness runs `_start`, or `main` if there is no
  `_start`, and prints its result; the exit status is 0 whatever it returns.
  If the module has neither, it lists the exports.
- **Integer arguments** are decimal or `0x` hex, with an optional sign.
  **Float arguments are raw IEEE-754 bit patterns**. For example, 3.0 as an
  `f64` is `0x4008000000000000`.
- **Results** print as `type:value`. Integers are signed decimal
  (`i32:-1`). Floats and `v128` values print as hex bit patterns
  (`f64:0x4014000000000000`), and references as `ref:` and 16 hex digits.
  Multiple results share one line; a call with no results prints an empty
  one.
- You can chain several calls with `--`. `--catch` reports a trap and carries
  on with the next call; the exit status is still 1 if any call trapped.
- `--bench N` times the export. It warms up first (at least 3 calls and
  100 ms), then takes up to N samples, at most 512, each a batch of calls
  lasting about 3 ms. It stops early once it has 5 samples and has spent
  40 ms. It prints `bench: NAME n=… min_ns=… med_ns=… max_ns=… mean_ns=…`,
  per call, to stderr. The result still goes to stdout. In a `--` chain, the
  later calls warm up for 2 ms only. `--catch` does not apply to timed calls:
  a trap under `--bench` ends the program.
- **Exit codes:**
  - `0` success
  - `1` trap, printed to stderr as `trap: <spec message>`, or one of the
    runtime's own fatal errors, printed as `warmc-rt: …`
  - `2` unknown export, too few arguments (extra ones are ignored), a `v128`
    parameter, or more than 60 parameters past the registers (3 integer
    and 4 float on x64, 7 and 8 on arm64)
  - `4` unresolved import (the harness provides no imports), or an instance
    the runtime refuses to make, such as one with a memory or table past its
    limits, printed as `warmc-rt: cannot instantiate: …`
  - `139` a fault outside linear memory

`--no-export-names` removes the export-name table from the binary, except for
`_start` and `main`. The harness still runs those with no arguments, but it
cannot call an export by name or list the exports.

### Several modules in one program

Given several core modules, warmc makes one program holding them all. Each
module is compiled exactly as it would be alone: the code is the same, the
symbols take a prefix of the module's own, and a function's name in the
symbol table is `MODULE.FUNCTION`. The program is asked for a module by its
file's name, without the directory and the last extension. The harness takes
that name as its first argument; with `--wasi`, the host takes
`--module NAME`, an option that exists only in a program of several modules.
Only the module named becomes an instance.

```console
$ build/warmc --target macos --rt build/warmrt-macos.a -o both fib.wat sum.wat
$ ./both                      # lists the modules
modules:
  fib
  sum
$ ./both fib fib 40
i64:102334155
$ build/warmc --target macos --rt build/warmrt-macos.a --wasi -o tools a.wasm b.wasm
$ ./tools --module b ARGS...
```

The test suites use this to link hundreds of modules into a few programs:
macOS checks a new program on its first run, which costs about 150 ms.

### WASI preview 1 programs

Most toolchains that target `wasm32-wasi` / `wasip1` produce modules that
warmc compiles directly:

| Language | Producing the module |
|---|---|
| TinyGo | `tinygo build -target=wasip1 -o app.wasm .` |
| Go | `GOOS=wasip1 GOARCH=wasm go build -o app.wasm .` |
| Rust | `rustc --target wasm32-wasip1 -C opt-level=3 -o app.wasm main.rs`, or `cargo build --target wasm32-wasip1` |
| Zig | `zig build-exe -target wasm32-wasi -O ReleaseFast main.zig` |
| AssemblyScript | `asc main.ts -O3 --exportStart _start --use abort= -o app.wasm` (with a WASI shim; see `test/asbench/wasi.ts`) |
| Kotlin/Wasm | `kotlinc-wasm -Xwasm-target=wasm-wasi …` (two steps, klib then module; see `build_kotlin` in `test/gobench.py`) |
| C | `clang -O3 main.c -o app.wasm` with [wasi-sdk](https://github.com/WebAssembly/wasi-sdk)'s clang (`make wasi-sdk` fetches the pinned release); add `-mllvm -wasm-enable-sjlj -mllvm -wasm-use-legacy-eh=false -lsetjmp` for `setjmp`/`longjmp` |
| C++ | `clang++ -O3 -fwasm-exceptions -mllvm -wasm-use-legacy-eh=false main.cpp -lunwind -o app.wasm` (wasi-sdk), or without the exception flags for code that never throws |
| Haskell | `wasm32-wasi-ghc -O2 Main.hs -o app.wasm`, with GHC's wasm backend from [ghc-wasm-meta](https://gitlab.haskell.org/haskell-wasm/ghc-wasm-meta) |
| Java | [TeaVM](https://teavm.org)'s `wasm-gc` target, then `test/teavm/wasi.py` (see [Java through TeaVM](#java-through-teavm)) |

Then compile it:

```sh
build/warmc --target macos --rt build/warmrt-macos.a --wasi -o app app.wasm
```

The resulting program reads its own sandbox flags anywhere before a `--`. Every
other argument, an unknown flag included, becomes the guest's `argv`:

| Flag | Effect |
|---|---|
| `--dir=HOST[::GUEST]` | preopen a host directory, under the guest path `GUEST`, or `HOST` as written |
| `--env NAME=VALUE` | pass one environment variable |
| `--inherit-env` | pass the whole host environment instead, ignoring every `--env` (nothing is inherited by default) |
| `--module NAME` | in a program of several modules, the one to run (see [Several modules in one program](#several-modules-in-one-program)); a program of one passes it to the guest |
| `--tcplisten=[ADDR:]PORT` | hand the guest a listening socket, at a dotted IPv4 address (default 127.0.0.1), non-blocking. Its descriptor comes after the preopened directories': 3 when there are none. Without it, the guest has no network access. Not on Windows. |

Each flag also takes its value after a space or an `=`: `--dir HOST`,
`--env=NAME=VALUE`, `--tcplisten PORT`.

```sh
./app --dir=./data::/data --env MODE=fast input.txt
```

Sandbox behaviour:
- Paths are resolved one component at a time.
- Absolute paths, and `..` that climbs above a preopen, are refused.
- Symlinks are followed by hand: at most 40 in one lookup, those on the way
  and the one a name ends in counted together (`ELOOP` past them), and never
  to an absolute target. A link to an absolute target is not made either
  (`EPERM`), as under wasmtime.
- A name is a UTF-8 string of at most 4095 bytes. One that is not UTF-8 is
  refused (`EILSEQ`), and what the host has that is not -- a directory
  entry's name, a link's text -- is not handed out (`EILSEQ`). The empty
  name names nothing (`ENOENT`).
- `path_open` takes what wasmtime's takes: a directory asked for together
  with `O_CREAT`, `O_EXCL` or `O_TRUNC` is `EINVAL`; `O_CREAT` with `O_EXCL`
  makes the name itself and never follows a link it ends in; `O_CREAT` of a
  name that is a directory is `EISDIR`; a link asked for as a directory but
  not to be followed is `ELOOP`.
- A file's time from before 1970 reads as 0, and one past what 64 bits of
  nanoseconds hold (the year 2554) is `EOVERFLOW`.
- A path that ends in a slash names a directory, as under wasmtime: making a
  directory, removing one or renaming by it acts on the entry itself, which
  must be one -- a link to a directory is not removed by it; creating a file
  by it is refused, with the host's errno (`EISDIR` on Linux and Windows,
  `EINVAL` on macOS); anything else acts on what the name leads into. On
  Linux a rename's slash goes to the kernel with the name, so which of a
  rename's refusals comes first is the kernel's to say, as under wasmtime:
  a file moved onto `d/`, the directory it lies in, is `ENOTDIR` from one
  kernel and `ENOTEMPTY` from another.
- A name is taken as it is spelled: on Windows too, `x.` and `x ` are names of
  their own and not `x`, and paths of any length up to 4095 bytes reach
  Win32 whole (by its `\\?\` prefix).
- On Windows the host gives Linux's answers, where wasmtime's Windows host has
  rules of its own for a path that ends in a slash (a symlink to nothing
  refused).
- A pointer that is outside the memory, where the call has to dereference
  it, or that is not aligned as what it points to is, traps, as preview 1's
  witx says and as under wasmtime: no call answers `EFAULT`. A call that
  fails before it comes to a pointer does not look at it -- a descriptor is
  looked at first, and a result is written once the call has succeeded --
  and nothing is dereferenced for a buffer of no bytes. This is the host's
  own check, made whether or not the memory has a guard region behind it.
- An enumeration's value that is none, and a flag that is none of its
  kind's, is `EINVAL`, and what the call was asked is not done. (wasmtime
  traps on both.)
- `fd_advise` hands the advice to the host where it has a call for it, as
  under wasmtime, and answers what the host says of the range:
  `posix_fadvise` on Linux, and on macOS a read-ahead request for
  `willneed` alone, which is `EFBIG` from past the file's end. A directory
  is not advised about, and answers 0 (wasmtime: `EBADF`).
- `fd_readdir` from cookie 0 lists the directory as it is then, also through
  a descriptor that has listed it before.
- `fd_pwrite` through a descriptor that appends writes at the file's end,
  whatever its offset, on every host (Linux's `pwrite`, as under wasmtime),
  and leaves the descriptor's own offset where it was.
- The standard streams have no offset: `fd_seek`, `fd_tell`, `fd_pread` and
  `fd_pwrite` on them are `ESPIPE`, as on a socket. Their `fd_filestat_get`
  says what their `fd_fdstat_get` does -- a terminal's type, or none -- and
  nothing of the parent's files behind them.
- Rights are enforced per descriptor (`ENOTCAPABLE`). wasmtime has none, so
  it answers `EBADF` there, or carries the call out: it reads a file opened
  for neither reading nor writing. Other answers that are warmc's own, where
  wasmtime's are its implementation's: a path call on a descriptor that is a
  file is `ENOTDIR` (wasmtime: `EBADF`), a read or a write of no bytes
  returns 0 as POSIX's does (wasmtime's read: `EINTR`), `fd_allocate`
  extends the file and the sync flags are honoured (wasmtime: `ENOTSUP` for
  both), `poll_oneoff` answers a descriptor that is none in its event
  (wasmtime fails the call), and the clocks of the process's and the
  thread's CPU time are there. `path_link` does not follow a link it is
  asked to (`EINVAL`), as under wasmtime.
- The flags a guest sets on stdin, stdout and stderr (`fd_fdstat_set_flags`)
  are its own. The host carries out non-blocking and append itself rather
  than setting them on the files, which are the parent's too and keep their
  flags after the program: Go's runtime makes all three non-blocking as it
  starts, and a terminal would stay so. A sync flag is refused on them
  (`ENOTSUP`).

The exit status is the guest's `proc_exit` code. A code of 126 or more, which
the system would cut to 8 bits or a shell takes for its own, is a trap, as
under wasmtime. The host reserves a few codes of its own:

| Code | Meaning |
|---|---|
| 70 | the host's own import stub failed to instantiate |
| 71 | the module failed to link or to instantiate, a trap in its start function or segment initialisation included |
| 72 | no `_start` |
| 73 | a trap in `_start`, printed to stderr, a `proc_exit` code of 126 or more included |
| 74 | a `--dir` that cannot be opened, a `--tcplisten` that cannot listen, or no memory for the flags |

#### An HTTP server in Go

wasip1 has no call that opens a socket, so a server takes the one
`--tcplisten` hands it: the first descriptor from 3 up that is a stream
socket. Go's runtime waits for connections, and for each one's reads and
writes, in `poll_oneoff`, so one thread serves them all:

```go
package main

import (
	"errors"
	"fmt"
	"net"
	"net/http"
	"os"
	"syscall"
)

// listener is the socket --tcplisten hands the program
func listener() (net.Listener, error) {
	var st syscall.Stat_t
	for fd := 3; syscall.Fstat(fd, &st) == nil; fd++ {
		if st.Filetype == syscall.FILETYPE_SOCKET_STREAM {
			return net.FileListener(os.NewFile(uintptr(fd), "listener"))
		}
	}
	return nil, errors.New("no listening socket: run with --tcplisten")
}

func main() {
	l, err := listener()
	if err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
	http.HandleFunc("/", func(w http.ResponseWriter, r *http.Request) {
		fmt.Fprintf(w, "hello from %s\n", r.URL.Path)
	})
	http.Serve(l, nil)
}
```

```sh
GOOS=wasip1 GOARCH=wasm go build -o server.wasm .
build/warmc --target macos --rt build/warmrt-macos.a --wasi -o server server.wasm
./server --tcplisten=8080 --dir=./static::/static
```

`net.Listen` and `http.ListenAndServe` build for wasip1 too, but Go
implements them there with a network inside the program, which nothing
outside it can connect to. Nor can the program connect out (`http.Get`).
preview1 has no call that tells the program its listener's address or a
connection's peer, so `Addr()` and `RemoteAddr` do not say them.
`test/gohttp/main.go` is a fuller server, and `test/run_gohttp.py` what is
checked of it.

#### Linux

On Linux a WASI program is a static executable with no libc, like every
other Linux output: `rt/linuxposix.c` answers the WASI hosts' POSIX calls
over raw system calls. It does so under names of its own (`warmc_lx_*`), so
an embedder can still link the `-c` object into a C program that uses glibc:
`gcc -nostartfiles -no-pie -u warmc_driver_hook app.o build/warmwasi.a
build/warmrt.a`, as `test/run_gowasi_linux.sh` does.

### Java through TeaVM

TeaVM 0.16 compiles JVM bytecode to Wasm GC, but has no WASI target: its
`wasm-gc` module is written for TeaVM's JavaScript loader, which supplies the
module's memory, `System.out` a UTF-16 code unit at a time, the clock,
`Math`'s transcendental functions, and the JS strings and objects its JSO
layer makes at start-up to export `main`. `test/teavm/wasi.py` defines every
one of those inside the module, over WASI, and adds a `_start` that runs
`main` with no arguments. TeaVM's own code stays as TeaVM wrote it: the
adapter replaces the module's import lines with functions of the same names
and reassembles it, so every index keeps referring to what it did. Of the
exports it keeps `_start`, `memory` and the program's own: TeaVM's exports
for its loader -- strings and exceptions handed to JavaScript, the `main`
function object -- take and return references, and with none crossing the
module's boundary warmc decides its casts inline (`-fsealed`).
`make teavm` fetches the pinned compiler and applies `test/teavm/patches`
(below), and `test/teavm/TeaVMBuild.java` drives it, as TeaVM publishes no
command-line jar for this release:

```sh
make teavm
T=build/tools/teavm-0.17.1
javac --release 17 -cp "$T/*" -d build/teavm-driver test/teavm/TeaVMBuild.java
# src/ holds Main.java; TeaVM writes out/main.wasm
java -cp "$T/patched:$T/*:build/teavm-driver" warmc.teavm.TeaVMBuild --teavm $T \
  --support test/teavm/FdLibm.java src=out
python3 test/teavm/wasi.py out/main.wasm app.wasm
build/warmc --target macos --rt build/warmrt-macos.a --wasi -o app app.wasm
```

- `Math.sin`, `cos`, `tan`, `asin`, `acos`, `atan`, `atan2`, `exp`, `log` and
  `pow` call `test/teavm/FdLibm.java`, a port of fdlibm (what `StrictMath`
  computes) that `--support` has TeaVM compile into the module; `sqrt`,
  `floor`, `ceil` and `abs` are single instructions.
- Output is written a line at a time, as `console.log` writes it, in UTF-8,
  with a lone surrogate as U+FFFD.
- A direct `ByteBuffer` stays allocated: TeaVM frees one through
  JavaScript's `FinalizationRegistry` once it is garbage, and the registry
  the adapter gives the class library never calls back.
- An exception `main` lets out prints `Uncaught Java exception: MESSAGE` and
  exits 1. A host call with no meaning outside JavaScript (JSO, the DOM,
  timers) prints its name and exits 69.
- TeaVM's semantics are TeaVM's: without `--strict` (the driver's flag), a
  null dereference, an index out of bounds or an integer division by zero is
  a wasm trap rather than a Java exception; with it, the exception. A
  negative array size, an `ArrayStoreException` and a stack overflow are
  traps either way, and the class library has no `System.exit`.

`test/teavm/patches` fix bugs of TeaVM 0.17.1, each a unified diff of the
sources of the artifact it names. `test/teavm/patch.py` applies them, refusing
a hunk whose context is not exactly where it says, and compiles the patched
files into `$T/patched`, which goes ahead of the jars on the JVM's class path
and on the one TeaVM reads a program's class library from (the driver checks
both):
- `name-section-order`: each map of the name section in index order, which
  is not the order TeaVM keeps functions and globals in, as imported ones
  come first. Out of order, a map is not one as the name section's appendix
  has it: wasm-tools names nothing from its first entry out of order, and
  warmc ignores the section.
- `integer-division`: without `--strict`, `MIN_VALUE / -1` is `MIN_VALUE`,
  where `div_s` traps; with it, where TeaVM checks `/` and `%` itself, a zero
  divisor of `divideUnsigned` or `remainderUnsigned` throws
  `ArithmeticException` too, which TeaVM's dependency analysis is told, and
  the exception's message is Java's, `/ by zero`.
- `array-simple-name`: `getSimpleName` and `getName` of an array class, which
  need the names of its item type.
- `byte-order`: `ByteOrder.nativeOrder()` is little-endian, as linear memory
  is, without asking JavaScript.

### LWJGL 3 programs on macOS

`lwjgl/` builds LWJGL 3 programs into native macOS executables through TeaVM
and warmc, on LWJGL's own jars -- `lwjgl`, `lwjgl-glfw` and `lwjgl-opengl`
3.4.3 -- with GLFW and OpenGL called directly and no JNI:

```sh
make all teavm glfw lwjgl
python3 lwjgl/build.py --main HelloWorld lwjgl/demo/hello -o hello
./hello
```

`lwjgl/demo/hello/HelloWorld.java` is LWJGL's own HelloWorld, a window
cleared to blue. `lwjgl/build.py` compiles the program against LWJGL's jars
(`make lwjgl` fetches them from Maven Central), has TeaVM make a module of it,
LWJGL's classes and `lwjgl/platform`, the TeaVM adapter a WASI command of
that, and warmc a native executable, linked with GLFW (`make glfw` fetches the
3.5.1 release's static library), the system's libffi and the frameworks GLFW
and OpenGL need. `--c FILE.c` compiles and links C of the program's own.

LWJGL's classes are its jars' own but for the few that `lwjgl/platform`
replaces, and a TeaVM class transformer, `lwjgl/teavm/LwjglTransformer.java`,
changes them as TeaVM reads them:

- Each OpenGL function LWJGL declares native (`GL11C.glClear`,
  `GL15C.nglBufferData`) is an import of module `lwjgl` named after the
  function, which `build.py` passes to warmc as a `--native-module` (see
  [Calling C functions](#calling-c-functions)): a direct call into macOS's
  OpenGL framework, its arguments where C's convention puts them. So is each
  C library function (`LibCStdlib.nmalloc`), and each other native is a C
  function of `lwjgl/native/lwjgl.c`'s, `lwjgl_CLASS_METHOD`.
- LWJGL calls GLFW's functions, and OpenGL's overloads that take Java
  arrays, through `org.lwjgl.system.JNI` at an address it looked up by name,
  `JNI.invokeV(GLFW.Functions.PollEvents)`. `build.py` generates `JNI`, each
  of LWJGL's 1779 methods a call of the function at the address
  (`warmc_call`), and the transformer makes a call whose address is a
  `GLCapabilities` field, which is named after the function, or a `Functions`
  field, whose initializer names it, a direct call of the function:
  `bl _glfwPollEvents`. A `Functions` field's read goes with the address, and
  the `Functions` class, which looks up every function by name, is not
  initialized for it. A call through any other address is an indirect call
  of it: one a program makes through `JNI` itself, `GL.createCapabilities`'s
  start-up queries, `glfwFreeCallbacks`'s loop, and an optional function's,
  whose address LWJGL checks before the call.
- A Java array handed to C is copied onto the thread's `MemoryStack` and back
  after the call.
- `MemoryUtil`'s backend and allocator are `lwjgl/platform`'s. An address is a
  native one, as in LWJGL, and C takes it as it is. What Java allocates --
  `MemoryStack`, `memAlloc`, `BufferUtils` -- is in the module's linear
  memory, at `warmc_memory_base()` plus its offset there, and Java reads and
  writes it with wasm's own loads and stores. C's memory (a string GLFW hands
  back, a `GLFWVidMode`, a callback's arguments) is read and written through
  `memcpy`.
- A callback is a closure of the system's libffi whose handler calls the
  module's export `lwjgl_upcall`, which calls the Java callback. An exception
  the callback throws is kept and thrown when the `JNI` method whose call ran
  the callback returns, as JNI throws it.
- A library is the program itself: LWJGL's `SharedLibrary` finds a function
  with `dlsym` among the program's symbols, all of GLFW's among them.
- `GLCapabilities` looks up only the OpenGL functions macOS's framework
  exports, as the SDK's stub of it lists them, which are all `dlsym` can
  find there. The transformer folds a check of a version or extension the
  framework has none of to `false` (OpenGL 4.2 and later, most extensions:
  1037 of LWJGL's 2267 functions), and with it the check's arrays of names,
  its flags and, when nothing else is left of it, the check itself, which
  takes 0.7 MB off a program. The capabilities are the same, field for field;
  `--every-gl-function` looks each function up as LWJGL does.
- Of what TeaVM lacks, `MethodHandles.lookup()`, which a callback's
  descriptor keeps only for LWJGL's FFM backend, is null; `System::load` is
  not called; and `Runtime.addShutdownHook`'s hooks run when `main` returns.

What differs from LWJGL on the JVM:

- An OpenGL function the program can reach that macOS's framework lacks
  (OpenGL 4.2 and later) is a link error, not a capability it checks for.
- With `Configuration.DEBUG_FUNCTIONS` or `DEBUG`, LWJGL reports no OpenGL
  function the framework lacks as missing, as it never looks one up.
- GLFW is the 3.5.1 release, which has none of the IME functions LWJGL binds
  as optional: calling one throws LWJGL's `NullPointerException`, as on the
  JVM with that GLFW.
- A buffer over C's memory (`memByteBuffer` of an address C owns) is refused
  with `UnsupportedOperationException`; `memGetInt`, `memCopy` and the rest
  work on that memory.
- An exception a callback run from an OpenGL function throws, as a debug
  message callback's, comes out of the next `JNI` call rather than that
  function's.
- What `BufferUtils` allocates is never freed (see the direct buffers above).
- The bindings are LWJGL's core, GLFW and OpenGL's alone, on Apple silicon.

### WASI 0.2 command components

If the input is a component that exports `wasi:cli/run@0.2.x#run`, `--wasi`
links the WASI 0.2 host:

```sh
tinygo build -target=wasip2 -o app.wasm main.go     # or: cargo build --target wasm32-wasip2
                                                    # or: clang --target=wasm32-wasip2 -O2 main.c -o app.wasm (wasi-sdk)
build/warmc --target macos --rt build/warmrt-macos.a --wasi -o app app.wasm
./app --dir=. --env FOO=bar arg1 arg2
```

The host implements the whole of `wasi:cli` (environment, exit, stdio,
terminal), `wasi:clocks`, `wasi:filesystem` (types and preopens), `wasi:io`
(error, poll and streams), `wasi:random` (random, insecure and
insecure-seed) and `wasi:sockets` (network, instance-network, tcp, udp,
their create-socket interfaces and ip-name-lookup, without the unstable
`network-error-code`): 137 functions, which `rt/wasip2.c` lists. It accepts
any `@0.2.x` interface version.

- One read or write moves at most what wasmtime's does, 2 MiB of a file and
  64 KiB of a standard stream, so a guest that does not loop over a short
  count sees the same one. `splice` moves what one read of its source gives,
  and no more than its destination's `check-write` permits.
- `read`, `skip` and `splice` wait for bytes as their `blocking-` forms do.
- A call that breaks its interface's contract traps, as under wasmtime: a
  `write` or `write-zeroes` of more than `check-write` permits, a
  `blocking-write-and-flush` or `blocking-write-zeroes-and-flush` of more
  than 4096 bytes, more than 64 MiB of random bytes in one call, an
  enumeration's or a variant's case that is none, a list or a string that is
  not in the memory, a string that is not UTF-8, a result's pointer that is
  outside the memory or not aligned for the result, a handle that names no
  resource of its kind. A call's arguments are lifted before it answers
  anything: a name that is no string traps also where its descriptor is a
  file's.
- A handle is the number of an entry in the program's table, from 1, the
  entry of the handle dropped last being the next one's, and the table holds
  what the program was given and nothing else: the preopens are given, as
  new handles, each time `get-directories` is asked for them. The host's
  kinds of resource are apart from the ones a component defines, so a handle
  of a component's own resource is never taken for one of the host's, nor
  the other way round.
- A name is looked up as a preview 1 one is: the same sandbox rules, limits
  (4095 bytes, 40 links) and `open-at` rules, with wasmtime's error-codes. A
  name under a descriptor that is not a directory's is `not-directory`. A
  host's name or link text that is not UTF-8 is `illegal-byte-sequence`.
- `open-at` opens for writing what it is asked to create or truncate, and for
  reading what is asked for neither. The descriptor flags that synchronise
  are honoured (wasmtime refuses them: `unsupported`), and `link-at` follows
  a link where its path flags say so (wasmtime: `invalid`).
- A `read` or `write` of no bytes is still made: it answers for the
  descriptor and the offset, and a read of nothing is the file's end. A
  `write` is one write of the host's, and answers what that took. A
  stream made by `append-via-stream` writes at the file's end, wherever
  other writes have moved it.
- A file's time from before 1970 is none in a `descriptor-stat`.
- A stream's error is a `wasi:filesystem` error-code, which
  `filesystem-error-code` returns and `to-debug-string` names.
- A time is set to the nanosecond; a datetime's nanoseconds past a second
  are carried into its seconds, and one whose seconds no time of the host
  holds is `overflow`. `advise` reaches the host's `posix_fadvise` on Linux
  and, for `will-need`, its read-ahead request on macOS; a directory is not
  advised about (`bad-descriptor`).
- The monotonic clock's `resolution` is that of the clock the host reads
  (`CLOCK_UPTIME_RAW` on macOS), the wall clock's the system's.
- The insecure random numbers are the system's generator's too, and
  `insecure-seed` is one value for the life of the program.
- A socket is wasmtime's where a program can tell: the states it goes
  through and what each call answers in each, the order a call's checks are
  made in, the addresses that are refused before the host is asked, the
  names of the host's errors, and what traps. The host has the guest's
  thread and no other, so a connect that is under way, a write the kernel
  did not take whole and a datagram it did not take at all are kept with the
  socket and pushed on whenever the guest calls in, and while it waits in a
  poll.
- `resolve-addresses` reads a name as a URL's host is read, as wasmtime
  does: an IPv6 address, in brackets or bare, an IPv4 address in any form a
  URL may write one in (`0x7f.1`), or a domain's name, which is looked up
  then and there: the stream that comes back is ready, with every address
  or with the failure. A name with a character outside ASCII is
  `invalid-argument` (wasmtime writes it as IDNA does and looks that up).
- On macOS the system's resolver looks a domain's name up. A Linux program
  from warmc links no libc, so there the host has a resolver of its own,
  which does what glibc's does for such a lookup:
  - `/etc/hosts` is read first, and a name it has is not asked about; it
    may have one longer than any a server can be asked about.
  - `/etc/resolv.conf` is read as glibc reads it: up to three `nameserver`
    lines (127.0.0.1 with none), each an IPv4 address as `inet_aton` reads
    one or an IPv6 one, which may have a zone; the list of the last `search`
    line or the one domain of a `domain` line, and with neither the domain
    of the machine's own name; and of the `options` `ndots`, `timeout`,
    `attempts`, `no-aaaa`, `use-vc` and `no-tld-query`.
  - A name with fewer dots than `ndots` is asked about under each search
    domain before it is asked about as it is, any other name after, and a
    name that ends in a dot only as it is. The search goes on past a domain
    the name is not in or whose servers say they failed, and ends at one
    they refuse to answer about or say nothing about.
  - Each server is asked for the A and the AAAA records over UDP, and over
    TCP where the answer did not fit; one that does not answer in `timeout`
    seconds, or says it cannot, is passed over for the next, `attempts`
    times round.
  - The addresses that can be reached from the machine come before the
    others, and among them IPv6 before IPv4.

  It does not read `/etc/nsswitch.conf`, `/etc/gai.conf` or the variables
  `RES_OPTIONS` and `LOCALDOMAIN`, the first server is always the first
  asked (there is no `rotate`), and each question is waited `timeout`
  seconds for, whichever server it went to. Where glibc gives a server up at
  a datagram that is no whole answer, this resolver waits for the answer
  that may follow, and it takes no address from a record that is not of the
  class IN.

The program takes `--dir`, `--env` and `--inherit-env` as a preview 1 one
does, but not `--tcplisten`, which goes to the guest's arguments. The
network is given by wasmtime's `-S` switches, written as arguments:
`--inherit-network` gives TCP, UDP and every address, `--tcp` and `--udp`
the one kind of socket, and `--allow-ip-name-lookup` the lookup of names.
Each may end in `=y` or `=n`, so `--inherit-network --udp=n` is the network
without UDP. Without `--inherit-network` no address is allowed: a socket
that `--tcp` alone gives can be made, and binding or connecting it is
`access-denied`. An argument that is not one of these to the letter is the
program's own. There is no WASI 0.2 host for Windows. warmc refuses to build
a command component without `--wasi` (or `-c`).

The exit status is `0` or `1`, from `run`'s result, unless the component
calls `wasi:cli/exit`'s `exit-with-code` with another (Rust's
`std::process::exit` does). As for preview 1, the host exits with 71 when a
core instance fails to link or to instantiate (a trap in its start function
included), 72 when there is no `run` export, 73 on a trap in `run`, and 74
for a `--dir` that cannot be opened or no memory for the flags. If the
component calls a
`wasi:*` function this host does not implement, the program traps when the
call happens and names the function. It is not refused at link time.

### A JIT: libwarmc and the C API

`make jit` builds warmc as a library that compiles modules in the process
that uses them: `build/libwarmc.dylib` on macOS, `build/libwarmc.so` on
Linux, and `build/libwarmc.dll` with its import library
`build/libwarmc.dll.a` on Windows. It implements the standard WebAssembly C
API, `include/wasm.h` (wasm-c-api at commit 9d6b937, byte for byte), and
adds `include/warm.h`. That header covers what `wasm.h` has no word for: the
optimisation level and `-f` flags, how many threads compile, why a module
does not compile or an instance does not link, a module's custom sections,
calls with `v128` values, a WASI program's exit status, and WASI preview 1.

`wasm_module_new` compiles the whole module at once, at `-O2` unless the
config says otherwise, on as many threads as the machine has. The code is
byte for byte what `warmc -c` makes for the host, placed within branch range
of the runtime inside the library. A compile gives back its working memory
when it ends; a module's code and data are kept for as long as a module
handle or an instance of it lives. `wasm_module_serialize` writes the
compiled code, which `wasm_module_deserialize` loads without compiling
again, in a build of libwarmc made from the same sources.

With `warm_config_tiered_set(config, true)` compiling is **tiered**:
`wasm_module_new` compiles the module at `-O0`, with what makes its code and
its instances fit the optimised code's (Go's and GHC's rewritten signatures,
guard pages), and returns. A thread of the library's compiles the module
again at the configured level, one module at a time, and places that code
beside the first. The first instruction of every `-O0` function, a nop put
there for it, then becomes a branch to the function's optimised code. Every
way into a function goes through that entry: calls from `-O0` code,
exports, tables, references, other modules' imports of it. So the calls
after the tier-up run optimised code, also those of instances made before
it, while every code address the C API and the instances hold stays what it
was. Instances and their objects (memories, tables, globals, GC objects)
are shared by both tiers. A call already running when the optimised code
arrives runs on in the `-O0` code until it returns, so a loop in a function
that has started stays unoptimised. A program that spends most of its time
in one call, as a WASI command does, is better compiled untiered; tiering
suits a module whose exports are called again and again, or one that must
start soon. `warm_module_optimized` says whether a module's optimised code
is in place, waiting for it if asked. A tiered module serialises its
optimised code. How long a compile takes, untiered and tiered, and the
memory it takes, against wasmtime: [Compiling in the
JIT](#compiling-in-the-jit).

```c
/* host.c */
#include <stdio.h>
#include "wasm.h"
#include "warm.h"

int main(void) {
  const char text[] = "(module (func (export \"add\") (param i32 i32) (result i32)"
                      "  (i32.add (local.get 0) (local.get 1))))";
  wasm_engine_t *engine = wasm_engine_new();
  wasm_store_t *store = wasm_store_new(engine);
  wasm_byte_vec_t bin;
  warm_wat2wasm(text, sizeof text - 1, &bin, NULL);
  wasm_module_t *module = wasm_module_new(store, &bin);
  wasm_extern_vec_t imports = WASM_EMPTY_VEC, exports;
  wasm_instance_t *instance = wasm_instance_new(store, module, &imports, NULL);
  wasm_instance_exports(instance, &exports);
  wasm_val_t args[2] = { WASM_I32_VAL(40), WASM_I32_VAL(2) }, results[1];
  wasm_val_vec_t av = WASM_ARRAY_VEC(args), rv = WASM_ARRAY_VEC(results);
  wasm_func_call(wasm_extern_as_func(exports.data[0]), &av, &rv);
  printf("%d\n", results[0].of.i32);   /* 42 */
  wasm_extern_vec_delete(&exports);
  wasm_instance_delete(instance);
  wasm_module_delete(module);
  wasm_byte_vec_delete(&bin);
  wasm_store_delete(store);
  wasm_engine_delete(engine);
}
```

```sh
clang -Iinclude -o host host.c -Lbuild -lwarmc -Wl,-rpath,build   # macOS, Linux
clang -Iinclude -o host.exe host.c build/libwarmc.dll.a           # Windows, with build/ on PATH
```

Each `wasm_store_t` is a store of the runtime's own: its instances, the
heap of its GC objects and that heap's collector, its WASI state, the trap a
call into it is catching. Threads run wasm in different stores at the same
time, and a module compiled once runs in every store that obtains it
(`wasm_module_share` and `wasm_module_obtain`), so a server makes a store
for each request, or for each thread it serves from, and calls into all of
them at once. One store runs on one thread at a time: a call into it takes
the store's lock, which a host function that calls back into it already
holds. A host function may call into another store, and its thread comes
back to its own store as it returns. What one store's wasm can reach is that
store's alone: an import, or a function reference put in a table or passed
as an argument, of another store's is refused. A host function is called
with the arguments wasm passed; its trap ends the wasm call that made it.
`warm_wasi_imports` binds a module's `wasi_snapshot_preview1` imports for a
store from a `warm_wasi_config_t`: arguments, environment, preopened
directories and TCP listeners, as `warmc --wasi` takes them -- what one
store's program sees, beside every other store's.

```c
/* a thread of a server: a store of its own, the module compiled once */
void *serve(void *shared) {
  wasm_store_t *store = wasm_store_new(engine);
  wasm_module_t *module = wasm_module_obtain(store, shared);
  wasm_extern_vec_t imports = WASM_EMPTY_VEC, exports;
  wasm_instance_t *instance = wasm_instance_new(store, module, &imports, NULL);
  wasm_instance_exports(instance, &exports);
  /* ... wasm_func_call on its exports, beside every other thread ... */
  wasm_extern_vec_delete(&exports);
  wasm_instance_delete(instance);
  wasm_module_delete(module);
  wasm_store_delete(store);
  return NULL;
}
```

A call of a one-instruction export takes 37 ns on one thread; twelve
threads, each in a store of its own, make 198 million of them a second,
twelve times one thread's, and a call of 200 µs of arithmetic takes each of
them as long as it takes one (on the author's 16-core Apple silicon
machine, twelve of its cores the fast ones).

`example/jit/` has a host of the library in each of C, C++, Java, Kotlin,
Haskell, Go, Node.js, Bun, Zig and Rust, each through its language's own
way of calling C: C++'s RAII over `wasm.h`, the JVM's foreign function API,
GHC's FFI, cgo, `node:ffi`, `bun:ffi`, Zig's translation of `wasm.h`, Rust's
`extern "C"`. Each compiles one module, gives it a host function written in
its language, calls it, reads its memory and catches its traps
([example/jit/README.md](example/jit/README.md)).

`build/warmrun` runs a module through the library, written against the C
API alone. A WASI command runs as with `warmc --wasi`, its arguments after
the module; any other module runs as the CLI harness runs it, each export
followed by its arguments. It takes `-O<n>`, `-f[no-]<pass>` and `-j<n>`
(the compile's threads), `--tiered`, and `--serialize=FILE` and
`--precompiled` to write a compiled module and run one.

```sh
build/warmrun test/wasi/hello.wat
build/warmrun module.wasm add 40 2 -- sub 7 1
```

### Embedding compiled modules in C

For a core module, `-c` produces an object that exports a single symbol, the
module descriptor `warmc_module`. With `--symbol-prefix=P`, the descriptor is
named `P_module`, so several modules can live in one program. Given several
core modules, `-c --symbol-prefix=P` makes one object of them, the i-th
(counting from 1) as it would be alone with `--symbol-prefix=Pi`, with no
table of modules. A component's
object instead exports a descriptor for each of its core modules plus
`warmc_component`, `warmc_modules`, `warmc_module_names` and
`warmc_nmodules`; `--symbol-prefix` does not apply to it.

The runtime owns the process entry point. To take control, replace the CLI
harness by defining `warmc_driver_hook`.

```c
/* host.c */
#include "warm_rt.h"

extern const ModuleDesc guest_module;    /* warmc -c --symbol-prefix=guest */
const ModuleDesc warmc_module = { 0 };   /* the default harness still refers to this */

/* A host import: it receives its binding's inst (NULL below; warmc_bind_import
   can pass the guest instead), then the wasm arguments as u64. */
static u64 print_i64(WarmInstance *self, u64 v) { /* ... */ return 0; }

static int drive(int argc, char **argv) {
  /* One binding per import, in import order. */
  WarmBinding binds[] = { { 0, "print_i64", (void *)print_i64 } };
  WarmInstance *g = warmc_instantiate_bound(&guest_module, binds);

  const ExportDesc *e = warmc_find_export(g, "fib");
  FuncRef fr = warmc_export_func(g, e);   /* call through fr.instance, not g */
  u64 iargs[8] = { 30 }, fargs[WARMC_FARGS_WORDS] = { 0 };
  u64 ret[WARMC_RETBUF_WORDS] = { 0 };
  u32 trap = warmc_invoke_catching(fr.code, (WarmInstance *)fr.instance,
                                   iargs, fargs, ret);
  if (trap) { /* warmc_trap_name(trap) */ }
  /* the i64 result is in ret[WARMC_RET_X0] */
  return 0;
}
int (*warmc_driver_hook)(int, char **) = drive;
```

Here `guest.wat` imports one function, which `binds` gives `print_i64`, and
exports `fib`. The value `drive` returns is the program's exit status.

Build it on macOS like this. Host code is compiled freestanding, like the
runtime, and uses `warmc_rt_write` and friends for I/O.

```sh
build/warmc --target macos -c --symbol-prefix=guest -o guest.o guest.wat
clang --target=arm64-apple-macos11 -DWARMC_DARWIN=1 -O2 -ffreestanding \
      -fno-stack-protector -fno-builtin -nostdlib -I rt -c -o host.o host.c
ld -arch arm64 -platform_version macos 11.0 11.0 -o app host.o guest.o \
   build/warmrt-macos.a -lSystem -L"$(xcrun --show-sdk-path)/usr/lib"
```

On Linux, build the guest with `--target linux`, compile the host with
`--target=aarch64-linux-gnu` and link with
`ld.lld -static -e _start -o app host.o guest.o build/warmrt.a`. The Windows
recipe is in `test/hostbuild.py`.

The rest of the API, in [`rt/warm_rt.h`](rt/warm_rt.h):

| Call | Purpose |
|---|---|
| `warmc_instantiate(md)`, `warmc_instantiate_catching(md, &err)` | instantiate a module, its imports resolved from the registered instances, and run its start function; instead of exiting, the `_catching` form returns NULL and stores the trap code in `err` |
| `warmc_instantiate_bound(md, binds)`, `warmc_instantiate_bound_catching(md, binds, &err)` | the same with one `WarmBinding { inst, name, code }` per import, of every kind, in import order: a non-NULL `code` binds a host function, which receives `inst` first; a NULL one imports export `name` of instance `inst`. The registry is not consulted. |
| `warmc_register(name, inst)`, `warmc_register_n(name, len, inst)` | make an instance's exports importable under module `name`, so modules can import one another. Imported memories, tables, globals and tags all work. |
| `warmc_find_export(inst, name)`, `warmc_find_export_n(inst, name, len)`, `warmc_export_func(inst, e)` | look an export up, and get the function an export names |
| `warmc_bind_import(inst, module, name, fn, self)` | rebind an already-linked function import to a host function, which then receives `self` first (`test/tinygo/driver.c` passes the guest, to reach its memory); returns how many imports it rebound |
| `warmc_invoke(...)`, `warmc_invoke_catching(...)` | call an export. Integer and reference args go in `iargs`: up to 7 on arm64 and 3 on x64; an `i32` is its slot's low half, the high half whatever it holds, so an `int32_t` may go in sign-extended. Floats go in `fargs[2*i]`: up to 8 on arm64 and 4 on x64, a `v128` in `fargs[2*i]` and `fargs[2*i+1]`. Results come back in `ret[WARMC_RET_X0]` (integer), `ret[WARMC_RET_V0]` (float; a `v128` in it and the next word) or `ret[WARMC_RET_MULTI(i)]` (multi-value). |
| `warmc_invoke_s`, `warmc_invoke_catching_s` | for functions with more parameters than the registers above carry, which take the rest from an image of their stack slots, in parameter order: on x64 8 bytes per scalar and an aligned 16 per `v128`, at most `WARMC_X64_STACK_BYTES`; on arm64 16 bytes per parameter (`WARMC_A64_STACK_SLOT`), a scalar in the low 8, any number of them. |
| `warmc_global_cell(inst, idx)`, `inst->mem_base` / `mem_size` | access globals and linear memory 0 |
| `warmc_gc_collect()`, `warmc_gc_hold()` / `warmc_gc_release()` | drive the collector; register C-side roots |
| `warmc_custom_section(md, name, index, &data, &size)` | the module's custom sections named `name`: how many there are, and the `index`-th one's payload (see [Custom sections](#custom-sections)) |

After a trap that `warmc_invoke_catching` returns, the instance can be called
again. What its memory, tables and globals then hold is the module's own
only with `-fexact-trap` (see
[What a trap leaves behind](#what-a-trap-leaves-behind)).

An `externref` the host hands in is any 64-bit value with its low two bits
clear -- a pointer to a C object is one -- or 0 for null. A module that
turns it into an `anyref` (`any.convert_extern`) sees it as no object and no
`i31` of its own, and gets it back unchanged from `extern.convert_any`.

Limits: at most 4096 instances per process, and instances are never freed.
Every 32-bit memory that a module compiled with guard pages (`-O2` and `-O3`)
defines takes one of 1024 guarded address-space reservations, as does the
process's first 32-bit memory whatever the level, so at most 1024 such
memories can be made. A 64-bit memory takes none.

`test/link/driver.c` (multi-module linking) and `test/tinygo/driver.c`
(hand-written WASI imports) are complete examples.

### Calling C functions

`--native-module NAME` makes every function import of module `NAME` a call
of the C function of the import's name: no host binding, no thunk, the
arguments in the registers and stack slots the platform's C convention has
them in (Apple's packed stack arguments on macOS), and the C function found
by the system linker, which `--link` gives what it needs:

```sh
clang -O2 -c -o gl.o mygl.c
build/warmc --target macos --rt build/warmrt-macos.a --wasi \
  --native-module c --link "gl.o -framework OpenGL" -o app app.wasm
```

- A native import takes and returns `i32`, `i64`, `f32` and `f64`, at most
  one result, and takes byte arrays too: an `(array i8)` or `(array (mut i8))`
  parameter is two of C's arguments, `uint8_t *bytes, size_t count`, the
  array's own bytes, which C reads and writes in place while the call runs
  (a collection waits for it; the array may be elsewhere at the next call),
  and a null traps. It can only be called: one exported, in a table, taken
  by `ref.func` or used as the start function is refused. A tail call of one
  is a call and a return.
- The JIT makes the same calls: `warm_config_native_module_add` names a
  native module and `warm_config_native_function_add` the C function of
  each name (include/warm.h). Such an import is none of the C API's: no
  instantiation binds it. A call costs what a C call does, 0.7 ns, where a
  `wasm_func_new` host function's costs 11.
- A pointer is an `i64` native address. `warmc_memory_base`, of type
  `() -> i64` in a native module, is not a C function but memory 0's base,
  the native address of offset 0, read from the register warmc keeps it in;
  a 32-bit memory's base does not move, as warmc reserves all it can grow to.
- `warmc_call`, or `warmc_call.` followed by anything, so that a module can
  import it at several types, is not a C function either: it calls the C
  function at the address its last argument, an `i64`, holds, the others
  that function's arguments, with a `blr` of the register the address is in.
- C calls back into the program through `warmc_wasi_instance`, the instance
  `--wasi`'s host made of it, with `warmc_find_export` and `warmc_invoke`. A
  collection waits while such a call runs, as it does in every nested call.
- Native imports leave the wasm sandbox: C reads and writes what it is
  handed, wherever it points. They are AArch64's alone, on Linux and macOS,
  link with the system linker, which they imply, and not into a `--shared`
  library.

### Shared libraries

`--shared` builds a library that programs in other languages load and call
through their C foreign function interface: a `.dylib` for macOS, a `.so` for
Linux and a `.dll` for Windows. Each exported function whose parameters and
results are `i32`, `i64`, `f32` or `f64` becomes a C function of the export's
name, and warmc writes a header that declares them.

```wat
;; calc.wat
(module
  (import "env" "scale" (func $scale (param i64) (result i64)))
  (memory (export "memory") 1)
  (func (export "add") (param i32 i32) (result i32)
    (i32.add (local.get 0) (local.get 1)))
  (func (export "divmod") (param i32 i32) (result i32 i32)
    (i32.div_s (local.get 0) (local.get 1))
    (i32.rem_s (local.get 0) (local.get 1)))
  (func (export "scaled") (param i64) (result i64)
    (call $scale (local.get 0))))
```

```console
$ build/warmc --target macos --rt build/warmrt-macos.a --shared -o libcalc.dylib calc.wat
$ ls
calc.h  calc.wat  libcalc.dylib
```

`calc.h` declares the exports, a type for each import, and five functions of
the library's own, named after it:

```c
int32_t add(int32_t p0, int32_t p1);
void divmod(int32_t p0, int32_t p1, int32_t *r0, int32_t *r1);
int64_t scaled(int64_t p0);

typedef int64_t (*calc_import_env_scale)(void *ctx, int64_t p0);

uint32_t calc_last_trap(void);
const char *calc_trap_name(uint32_t trap);
uint8_t *calc_memory(size_t *size);
int calc_bind_import(const char *module, const char *name, void *fn, void *ctx);
size_t calc_custom_section(const char *name, size_t index, const uint8_t **data, size_t *size);
```

```c
/* main.c */
#include <stdio.h>
#include "calc.h"

static int64_t scale(void *ctx, int64_t v) { return v * *(int *)ctx; }

int main(void) {
  static int factor = 10;
  calc_bind_import("env", "scale", (void *)scale, &factor);  /* before the first call */

  int32_t q, r;
  divmod(17, 5, &q, &r);
  printf("%d %d %d %lld\n", add(2, 3), q, r, (long long)scaled(4));

  divmod(1, 0, &q, &r);                     /* traps, and returns */
  printf("%s\n", calc_trap_name(calc_last_trap()));
}
```

```console
$ cc -o main main.c -L. -lcalc -Wl,-rpath,@executable_path
$ ./main
5 3 2 40
integer divide by zero
```

How a library behaves:
- **The instance** is made by the first call, with the imports bound by then.
  Bind every import before that call with
  `calc_bind_import(module, name, fn, ctx)`; the host function receives `ctx`
  first, then the wasm arguments. If an import is still unbound, the first
  call names it on stderr, and every call then fails with trap 100 (`link
  failure, or an internal error above`). A trap while the instance is made,
  in the module's start function say, likewise fails every call with that
  trap. `calc_bind_import` returns 0, 1 for an import the module does not
  have, or 2 once the first call has been made.
- **Threads.** Any thread may call; the calls take turns on the one instance.
  An import may call back into the library.
- **Traps** do not unwind into the caller. The call returns 0, results
  returned through pointers are left as they were, and `calc_last_trap()`
  gives the calling thread's trap code (0 after a call that returned).
  `calc_trap_name` names it. A wasm exception that leaves the export is trap
  13, `uncaught exception`. The instance stays usable.
- **Several results** come back through pointers after the parameters.
- **Memory.** `calc_memory(&size)` returns linear memory 0 and its size, or
  NULL and 0 when the module has none or the instance could not be made. It
  makes the instance if no call has, so it counts as the first call. A call
  that grows the memory may move it.
- **Stack.** Recursion is limited by the calling thread's own stack. Running
  out traps as `call stack exhausted`.
- **Faults.** The first call installs the runtime's fault handlers (SIGSEGV
  and SIGBUS, or a vectored exception handler on Windows). Faults outside
  wasm code go on to the handler that was there before, so a JVM's handler, or
  the program's own, keeps working.
- **Options.** The first call reads the runtime's `WARMC_GC_*` variables from
  the environment, as a program does when it starts.
- **Custom sections.** `calc_custom_section(name, index, &data, &size)`
  returns how many of the module's custom sections are named `name`, as
  `WebAssembly.Module.customSections` does, and gives the `index`-th one's
  payload, or NULL and 0 when there is none. It needs no instance, and the
  payload lives as long as the library. Which sections there are is
  `--custom-sections`'s (see [Custom sections](#custom-sections)).

Names:
- `--symbol-prefix=P` sets the prefix of the library's own functions.
  Without it, the prefix is the output's name without a leading `lib` and
  without everything from its first `.`, made a C identifier: `my-calc.v2.wat`
  gives `my_calc`. `--header PATH` writes the header somewhere other than
  `PREFIX.h` beside the library.
- An export whose name is not a C identifier gets one, with `_` for each
  other character and before a leading digit: `add-one` becomes `add_one`,
  `1x` becomes `_1x`.
- A name that C or the runtime already uses (a C keyword, `main`, `_start`,
  or one starting `warmc_` or `__warmc`) gets the prefix: `int` becomes
  `calc_int`. The header gives the original name of every renamed export.
- Two exports that become the same C name, or an export named like one of
  the library's own functions, stop the build.
- An export that C cannot call gets no symbol, and warmc warns about it. That
  covers `v128` and reference types, more than 16 results, and more than 60
  parameters past the registers.

warmc refuses to build a library that imports a memory, table, global or tag,
or a function that C cannot stand in for: one returning more than one
result, or with a parameter or result C cannot call with, as for exports
above. On Windows an imported function may take at most three parameters.
`--shared` cannot be combined with `--wasi`, `--no-export-names`,
`--system-ld` or a component. `--shared -c` writes the object and the header
(and the `.def` on Windows) without linking.

| Target | Default output | Linking a program against it |
|---|---|---|
| macOS | `libNAME.dylib`, install name `@rpath/` and the output's file name | `-L DIR -lNAME -Wl,-rpath,DIR` |
| Linux | `libNAME.so`, with no dependencies (the runtime needs no libc), and the output's file name as its SONAME | `-L DIR -lNAME -Wl,-rpath,DIR` |
| Windows | `NAME.dll`, plus `PREFIX.def` beside it | an import library made from the `.def`: `llvm-dlltool -m i386:x86-64 -d PREFIX.def -l libNAME.dll.a`, or MSVC's `lib /def:PREFIX.def /machine:x64` |

`NAME` is the input's name without everything from its first `.`, and
`PREFIX` the library's prefix (above). A Windows DLL needs an
x86-64-v3 CPU, like a Windows program. On an older CPU its first call says so,
and every call fails with trap 100.

Other languages load the same library through their own FFI. Python's
`ctypes`:

```python
import ctypes

calc = ctypes.CDLL("./libcalc.dylib")
scale = ctypes.CFUNCTYPE(ctypes.c_int64, ctypes.c_void_p, ctypes.c_int64)(
    lambda ctx, v: 10 * v)                      # keep it alive while calc may call it
calc.calc_bind_import(b"env", b"scale", scale, None)

calc.add.argtypes = [ctypes.c_int32, ctypes.c_int32]
calc.add.restype = ctypes.c_int32
calc.scaled.argtypes = [ctypes.c_int64]
calc.scaled.restype = ctypes.c_int64
print(calc.add(2, 3), calc.scaled(4))           # 5 40
```

Java's foreign function and memory API (Java 22 or newer), run with
`java --enable-native-access=ALL-UNNAMED Calc.java`:

```java
import java.lang.foreign.*;
import java.lang.invoke.*;
import java.nio.file.Path;
import static java.lang.foreign.ValueLayout.*;

public class Calc {
  static long scale(MemorySegment ctx, long v) { return 10 * v; }

  public static void main(String[] args) throws Throwable {
    Linker linker = Linker.nativeLinker();
    Arena arena = Arena.global();
    SymbolLookup calc = SymbolLookup.libraryLookup(Path.of("./libcalc.dylib"), arena);

    MethodHandle bind = linker.downcallHandle(calc.find("calc_bind_import").orElseThrow(),
        FunctionDescriptor.of(JAVA_INT, ADDRESS, ADDRESS, ADDRESS, ADDRESS));
    MemorySegment scale = linker.upcallStub(
        MethodHandles.lookup().findStatic(Calc.class, "scale",
            MethodType.methodType(long.class, MemorySegment.class, long.class)),
        FunctionDescriptor.of(JAVA_LONG, ADDRESS, JAVA_LONG), arena);
    int rc = (int) bind.invokeExact(arena.allocateFrom("env"), arena.allocateFrom("scale"),
                                    scale, MemorySegment.NULL);

    MethodHandle add = linker.downcallHandle(calc.find("add").orElseThrow(),
        FunctionDescriptor.of(JAVA_INT, JAVA_INT, JAVA_INT));
    System.out.println((int) add.invokeExact(2, 3));                    // 5
  }
}
```

`test/shared/` has a fuller C program and the Python and Java tests;
`test/run_shared.sh` runs them all, and builds a C++ use of the header too.

### Custom sections

What warmc compiles carries the module's custom sections, in a read-only
section of their own: `.wasm.custom` in ELF, `__TEXT,__wasm_custom` in
Mach-O, `.wcustom` in COFF and PE. A tool finds them there
(`otool -s __TEXT __wasm_custom`, `llvm-objcopy --dump-section`), and the
runtime hands them out by name: `warmc_custom_section` for an embedder, and
`PREFIX_custom_section` from a library. By default every one is kept but the
debug information: the name section, whose function names the symbols
carry already, and DWARF's `.debug_*` sections. `--custom-sections=all`
keeps those too, and `--custom-sections=none` keeps none, so the output then
has no such section. For a component, the sections carried are its core
modules'; the component's own custom sections are not.

The section holds a table per module (a component has several), each
8-aligned and little-endian:

| Bytes | |
|---|---|
| 8 | `wcustom\0` |
| 4 | the table's size, these 16 bytes included |
| 4 | how many custom sections it lists, `n` |
| 16 × `n` | for each, in the module's order: the offset and length of its name, then of its payload, from the table's start |
| | the names and the payloads |

The module descriptor's `custom` field points at the module's table, or is
NULL when it carries none.

### Components and WIT

warmc parses almost any Component Model binary. It compiles a component to
native code when the whole instance graph can be resolved at compile time. In
practice that means one of two cases:

- **WASI 0.2 command components.** Every import is a `wasi:*@0.2.*` instance,
  and the component exports `wasi:cli/run@0.2.x#run`.
- **Self-contained components whose exports take and return only `s32`, `u32`,
  `s64` and `u64`.** These run under the CLI harness, like a core module.

Inside such a component, warmc handles:
- several core modules and instances, and nested components
- outer aliases and exported instances (named `iface#fn`)
- resources (`new`, `drop` and `rep`, with destructors), represented by an
  `i32` or, with the 64-bit feature (cm64), an `i64`
- lift-to-lower calls between component instances. warmc generates *fused
  adapter* modules that copy UTF-8 strings, lists, records, tuples, variants,
  enums, flags, options and results between memories.

Anything else is refused with a reason when you compile it. `--dump-link`
shows the resolved instance graph, and its `blocked:` lines name the bindings
that could not be resolved; the other reasons, such as an export that needs
conversion code, are given only when you compile.

Components are binary only: warmc's WAT assembler accepts core modules only.
Assemble component text with
[`wasm-tools`](https://github.com/bytecodealliance/wasm-tools), using
`wasm-tools parse x.wat -o x.wasm`.

| Flag | Prints |
|---|---|
| `--dump-component` | one line per definition, with nested components indented |
| `--dump-canon` | canonical-ABI size, alignment and flattening for each type of the outermost component, plus its canon definitions (nested components are not shown) |
| `--dump-adapter` | the canonical-ABI conversion code, as wasm text |
| `--dump-link` | the resolved instance graph: modules, instances, import bindings, lifts and lowers, exports, and why it is blocked, if it is |
| `--dump-component-wit` | the component's interfaces rendered back as WIT |
| `--dump-wit PATH` | what a `.wit` file, or a package directory with `deps/`, declares |

```console
$ build/warmc --dump-link composed.wasm
module 0: cm0, 2 funcs, 0 imports, 3 exports
module 1: cm1, 1 funcs, 0 imports, 2 exports
module 2: cm2, 2 funcs, 2 imports, 1 exports
module 3: ad1, 7 funcs, 5 imports, 1 exports
...
instance 2: module 3, 5 imports
  bind "caller" "mem" <- instance 1 "mem" [memory]
  bind "callee" "mem" <- instance 0 "mem" [memory]
  ...
canon 0: lift instance 0 "make" [func], core (i32) -> (i32), memory=yes
```

The WIT parser handles packages and versions, nested `package { }` blocks,
`use` across packages, worlds, resources, every type, `%` escapes and `deps/`
directories. `include` is recorded but not expanded. Feature-gate annotations
are parsed but not enforced.

### Other tools

| Flag | Effect |
|---|---|
| `--validate-only` | parse and validate, then stop. Exit codes: `0` valid, `2` malformed, `3` invalid. A `.wit` file, or a directory as the input with or without it, is read and checked as WIT. Given several inputs, each one gets a verdict, a line on stdout apiece: the path, a tab, then `0 ok` or the exit code and message it would have given alone. The exit code is then `0`. |
| `--emit-wasm` | assemble a `.wat` to binary (`-o`, default `out.wasm`) and stop. Given several inputs, each is written next to itself, its last extension replaced by `.wasm`, and gets a verdict line as with `--validate-only`; `-o` is refused then |
| `--print-ir` | dump each function's IR, before and after optimisation, to stderr |
| `--stats` | print optimisation counters: folds, inlined calls, spills, `ldp`/`stp` pairs, vectorised loops, and so on |
| `--profile` | instrument the code to count executed instructions; prints `icount: N` at exit |
| `WARMC_TIME=1` | print per-phase compile and link timings, the peak memory reached by each compile phase, and the slowest functions to compile |

---

## Optimisation

| Level | What it does |
|---|---|
| `-O3` | everything `-O2` does, and the passes that change what a program can see: `fma`, `dead-frames`, `acc-tail`, `float-reassoc` and `addr-nowrap` (below). Every optimisation warmc has, for code that does not depend on wasm's exact float rounding and order, on reading stack memory it never wrote, on a recursion that never ends running out of stack, or on an address that wraps round the top of its memory |
| `-O2` (default) | the full pipeline: what `-O1` does, plus inlining, devirtualisation, unrolling, `gcpure`, and guard-page memory (which also enables the vectoriser, native-pointer caching and load combining) |
| `-O1` | the optimising pipeline without guard pages, inlining, devirtualisation, unrolling or `gcpure` |
| `-O0` | skips the IR optimiser. Register allocation, module reachability (`reach`), `prune`, `merge`, the `call_indirect` code tables (`ictab`) and constant pools (`cpool`) still run. |

You can switch individual passes with `-fPASS` / `-fno-PASS`. Flags apply in
command-line order, so put them **after** `-O`; each `-O` sets everything a
level decides, so the last one given is the level. Some passes need others
to run: `edge-tests` needs `vectorize`, `guard-pages` and `branch`;
`nodesplit` needs `thread`; `reinline` needs `inline`; `vectorize`, `memptr`
and `ldcomb` need `guard-pages`; `small-loop-align` needs `align`; and
`mulwide`, like the constant multiplies and divisions of `strength`, lives in
`fold`. The instruction names below are arm64's.

| Pass | What it does |
|---|---|
| `fold` | constant folding and algebraic simplification, including a constant reinterpreted between integer and float and two xor-shifts that cancel, an `eq` or `ne` against a constant with a bit the value cannot have, a test of an `Ordering` -- Rust's `(a > b) - (a < b)`, alone or masked to its byte -- as the compare of `a` and `b` it stands for, a branch on the high half of a call's i64 result, Go's unwind flag once `go-sp` packs it, as a `tst` of the result, and an i64 put back together from its halves, `x & 0xffffffff00000000` or'd with `x`'s low half extended, as `x`; `x*c + y*c` as `(x + y)*c`, and `x*c - y*c` as `(x - y)*c`, an integer's or lane by lane, where each product is read there alone; a sign extension from 8, 16 or 32 bits of a value that is one already, as many of its top bits copies of its sign -- a signed load, an extension from as few bits, a widened i32 and its own copies beyond, a constant in range, zeros known from there up, a right shift by enough, a wrap of a value with 32 more, an and, or, xor or select of two such, a sum or difference of two with one copy more each, a product of two with half as many again, a block parameter every edge hands one, a loop's too -- as that value, as Go's int32 kept in an i64 and extended again at each use is; the value a loop hands its parameter `x` on a back edge, `x op c1 op c2 ...` with each `c` a constant and `op` an add, multiply, and, or or xor, as `x op c`, the constants folded into one, also where the links are read elsewhere, which keep them, so that the next iteration waits on one instruction, not on each link -- a loop unrolled four times, each copy its counter plus one -- though not where nothing else reads `x`, which would then be live to the chain's end; a reinterpret undone, a store of reinterpreted bits, and an integer load read only as float bits, as the C ABI copies a struct's doubles, move the bits in the float registers. Also from `fold`: a test of one bit, `(1 << n) & v` read only as a truth value (a branch, a select's condition, an `eqz`, an `eq` or `ne` of 0), is `(v >> n) & 1`, an `lsr` and a `tbnz` of the constant set Rust's `char::is_whitespace` tests against (`WARMC_NO_BIT_TESTS=1` turns it off); and an integer instruction whose operand the ways into its block bound is that operand or a constant -- an and that clears no bit the operand can have set, or all of them, an or that sets none it can have clear, a compare or `eqz` the values decide, a sign extension of a value already its own, a shift past every bit, and with one value left (a `br_table`'s case, an `x == k`) whatever the instruction is worked out -- where the operand can be what its shape leaves it (a signed byte's two ranges, `ir_value_max`) and what every branch on every way in says, jump threading's facts through merges, also of a value made again the same way: a signed byte found not negative is the byte without its mask (`WARMC_NO_WAY_FOLDS=1`, `WARMC_NO_WAY_ONE=1` for the one-value case); and a select whose condition the ways into its block decide is what they pick -- the one operand where they agree, a block's one way in among them, and where each picks its own a parameter of the block, handed the one operand or the other on each edge, for operands made above the block or constants -- or made in the block for the select alone, an add, subtract, and, or, xor or shift of values from above and constants, which is then made on each way that picks it and no other (ahead of the call that ends a way, where a handler stands behind the call): Go's search of a Unicode range table picks `lo = mid + 1` or `lo` by a test the branch before it has just made, a `cset`, a compare and a `csinc` on the chain from one probe to the next (`gobench/unicode` takes 0.82 the time; `WARMC_NO_WAY_SELECT_MADE=1`, `--stats` counts `way_select_made`); musl's `strstr` leaves its loop two ways, at the string's end and at a match, into `*h ? h - 1 : 0`, and the byte each way has tested is read no more, so the loop builds its next key in the byte's own register (`cbench/strings` takes 0.87 the cycles; `WARMC_NO_WAY_SELECTS=1` turns it off, `--stats` counts `way_selects`). And two pairs compared by their first members and, where those are equal, by their second -- `a.m == b.m ? a.n < b.n : a.m < b.m`, a select of two compares on a third, each read there alone -- are one compare of two keys, each the first member above the second: a value whose low bits are the first member and all the rest the second, rotated by the first's width; one whose high bits are the first, as it is; two constants, one constant; and any other pair put together with a shift and an or, which is done only beside a key of one of those kinds, each of its members known to fit its place. The seconds compare unsigned, or signed where neither can be negative; the firsts either way, a signed first being the key's top bits and as wide as its type; and the keys' compare is as strict as the seconds'. `branch` does the same for the test written as three branches. Zig's `std.PriorityQueue` of a `struct { dist: u32, node: u32 }`, which LLVM keeps in an i64, compared two entries with ten instructions where it picks the lesser child and with two compares and two branches where it sifts one down: `ror`, `ror`, `cmp` and a `csel` or a branch, the sifted entry's own key rotated once ahead of the loop (`zigbench/prioq` runs 0.89 the instructions and takes 0.89 the time, 0.94 of what wasm2c and clang make of the same module; `WARMC_NO_LEX_CMP=1` turns it off, `--stats` counts `lex_cmps`, the selects, and `lex_brs`, the branches) |
| `dce` | dead-code elimination |
| `cse` | common-subexpression elimination over dominators; an instruction's operands are taken to the twins found before it, so a chain of twins -- the copies of a computation LICM puts in one preheader from a loop's arms -- goes in one walk |
| `licm` | loop-invariant code motion, including hoisting invariant stores and trap guards; a value is taken out of the innermost loop that reads it and no further, a native address stays by the access it serves, which folds it, and nothing comes out of a cold block, nor -- but for a loop the unswitcher may take, which splits on a value made before the loop -- of one only rare ways reach (by the layout's rules below, less its guess at a value's tag), which would run what only a slow path reads on every way into the loop (`WARMC_LICM_COLD=1` takes it out too) |
| `unswitch` | after LICM, an innermost loop of up to 600 instructions with a branch on a value made before it is copied, the original taking the branch's first way every time round and the copy its second, a test ahead of them choosing: an inline cache's guard and its slow way, a table's kind tested at every access. A branch with a cold way (a branch hint's) first; one with none only in a loop of up to 200; at most 3000 instructions copied a function; then LICM again. luawasm's awfy_sieve 22% and spectralnorm 9% fewer cycles. `WARMC_NO_UNSWITCH` turns it off. A copied block keeps its cold flag and its edges' hints (a copy without them took its slow paths for hot ones and spilled round their calls), and no copy merges an address made of `mem_ptr`'s base, which only an access may read |
| `branch` | branch folding: a `br_if` or `br_table` on a constant, a `br_if` whose two edges go to one place, and edges through empty blocks that only jump on; and a block that jumps to one whose only way in it is becomes one block with it, the other's parameters the values the jump handed them -- a dispatch reached through a block that only hands its label on, LLVM's way round an irreducible loop (`cbench/lexer`), is then a switch on a parameter of its own, which `thread` takes each edge's constant label through, and the rest of the passes see one block where there were two (`ktbench/sum` takes 0.47 the time, `gobench/utf8scan` 0.63, `stdgo/mix` 0.75; `rsbench/wide128` 1.09, `asbench/mapint` 1.06, code placement and allocation; `WARMC_NO_BLOCK_MERGE=1` turns it off); and `fold`'s two pairs compared as three branches -- a block that branches on whether the firsts are equal to two blocks that do nothing but compare, the seconds in the one and the firsts in the other, and branch on to the same two places with the same values -- which is one branch on the keys' compare, past the two blocks, which stay only for what else enters them (a value such a way in hands one of them, a parameter of the block, being for this branch what its own block handed it), unless a key would be put together of two members each time round the loop the test is in beside one that takes an instruction too, more than the first compare and its branch were |
| `edge-tests` | in loops, fold a test or branch that a dominating branch on the same value has already decided, such as an inlined bounds check behind a loop's own exit test |
| `fma` | off below `-O3`: a float multiply whose one reader is an add or a subtract becomes one fused multiply-add (`fmadd`, `fmla`; `vfmadd` on x86-64), rounded once. Not where the add is what a loop carries round and the multiply is not, as in a dot product, which runs a third slower fused, nor for a vector `a*b - c`. wasm rounds the multiply and the add each, so a result can differ in its last bit; `-ffma` is for code that does not depend on that, as native C compilers assume by default |
| `fp_elems` | a float kept as bits in an array of i64s, which a reinterpret gives, is loaded into a float register and stored from one: luawasm's payload array holds a float that way, and each element read was an i64 load and an `fmov`, each write an `fmov` and a store (`WARMC_NO_FPELEM=1` turns it off) |
| `dead-frames` | off below `-O3`: assumes C's stack, where nothing reads a function's frame once it returns, and while it runs only the function and the callees it passes pointers into it; a store into the frame that nothing can read before the function returns, or before the frame an inlined callee took is popped, is removed, such as the copies the C ABI makes of struct arguments and results once inlining has forwarded them (`cbench/structval` takes 0.54× its `-O2` time at `-O3`). wasm keeps those stores, so a program that reads stack memory it never wrote can see other bytes. A module whose stack is not C's -- Go's, an asyncify one, or one where a function reads above the stack pointer it was entered with -- is left as it is, and a call that may reach a function scanning its callers' frames, as a collector does, reads the whole frame |
| `acc-tail` | off below `-O3`: a function of at most 64 instructions whose result is, one way, its own call's result added, multiplied, and'ed, or'ed or xor'ed with something else, with nothing but pure work after the call, loops with an accumulator, as LLVM's tail-call elimination does: a tree walk's `walk(left) + walk(right)` makes one call a level, a sum or a factorial none (`ktbench/bintree` takes 0.93× its time without it). A recursion that never ends then loops for ever, where wasm runs out of stack and traps -- the spec's `fac.wast` asserts that trap, and Java's `StackOverflowError` is one programs catch -- so it is not at `-O2`, and `-fexact-trap` turns it off |
| `float-reassoc` | off below `-O3`: a float sum or product a loop carries round is taken in another order than wasm's -- in vector lanes, each a partial result from -0 (a product's from 1), the lanes added (multiplied) onto the value the loop came in with at its end; several such accumulators where the vectoriser makes copies of the body -- and float add and multiply chains are rebalanced as integer ones are, the carried value added last. Each step is still rounded, but in another order, so a result can differ in its last bits. At `-O3` against `-O3` without it, the 51 kernels whose code it changes take 0.92× the time: `vecbench/f32red` 0.10×, `gobench/dot` 0.28×, `cppbench/crtp` 0.83×, `zigbench/matrix` 0.91×, `stdgo/generics` 0.91×, `asbench/mathf` 0.93×; `cbench/nbody` 1.02×, a value more spilled where its velocity sums, unrolled, became two terms' sum and then the carried add |
| `addr-nowrap` | off below `-O3`: an access at `x + c`, `x` the C stack pointer or an address made from it, `c` a positive constant whose sum with the access's offset is under 64 KiB, is the access at `x` with `c` in its offset, the add taken in 64 bits where wasm's wraps in 32; and to the memory pass any `x + c` at offset `k` is `x` at offset `k + c`, with no access at `x` before to show that the add did not wrap. An out-param an inlined callee writes through the pointer its caller handed it, `sp + 16`, is then the slot the caller reads at `sp` offset 16, forwarded and dropped: at `-O3` against `-O3` without it, the 193 kernels whose code it changes take 0.996× the time, `rsbench/wide128` 0.76×, `cbench/int128` 0.81×, `cbench/structval` 0.89×, `gobench/arrays` 0.89×. Where wasm's address would wrap round to the bottom of memory, a frame's access runs past the top, into the guard region or past an explicit check's bound, and traps, never below the memory's base or past its guard; and a load can read what a store to the wrapped address wrote where wasm's load traps. The stack pointer is the global `dead-frames`' scan finds frames taken from. Other addresses keep their adds, which the vectoriser and the unroller read them by: taken apart, an array's or a loop's make `vecbench/search` 2.8× as slow |
| `mulwide` | a 64-by-64 multiply that wasm spells in 32-bit halves -- `__multi3` from Rust, C and Zig, Go's `bits.Mul64` -- becomes one `mul` for the low half and `umulh`, or `smulh` for sign-extended operands, for the high |
| `ifconv` | if-conversion: a diamond or triangle whose arms are cheap and cannot trap becomes selects (`csel`), as do the leaves of the compare tree a small `br_table` becomes, unless a select would wait on its condition much longer than on the values it picks, as a guessed branch would not -- except, in a loop, a test of one bit of a value the loop computes, which a branch guesses wrong half the time when the bits are hashed (hsbench/bits); and, in a loop, a test of the loop's counter alone -- `(i & 15) != 0` -- that picks a value the loop carries round keeps its branch, which guesses a test that repeats with the count, where the select would add its latency to every time round (`ktbench/exn` 1.4× its time as two selects; `WARMC_IFC_COUNTER_SEL=1` takes them). (That tree, its default dropped where the index is provably in range, is made from `-O1` whatever the flags.) |
| `thread` | jump threading through a block that only switches on a parameter, such as the dispatch Go's compiler puts around every function, or only compares one with a constant, when an edge passes that parameter a constant; and through a block that only tests a value against constants -- a branch on it, on its compare with one, or on the value plus or minus one, or a `br_table` on it -- when the branches an edge took on its way there, up through blocks each entered from one edge, have decided the test: equal or not, unsigned and signed ranges, a `br_table`'s case or default, also for a parameter the edge passes a compare the way decides, and through a block that only passes its parameters on. Not into a loop's header. A parameter every edge passes one compare -- itself, or a constant its way shows it to be -- is that compare, made again. TinyGo's switch on strings (`gobench/strswitch`) tests in every case a length an earlier case's test has already fixed, and keeps those tests in the locals LLVM's wasm back end adds when it lays control flow out as nested blocks. The way's facts are taken through merges too, as what every way into one says, back to where the value is made, from branches on the value itself and on the same test made again; a test of a reference's being null is decided by the value each edge passes -- a null constant, a type without null, or a way that tested it -- as luawasm's access after a store tests again the array view the store kept on some ways and dropped on others. A block of up to 8 instructions whose test an edge's values decide (constants folded, an and of two tests, a compare of a value the way bounds) is copied for that edge, and so is a way of two such blocks, what they make and is read past them put back into SSA form; not the arms of an if that if-conversion makes selects of, whose select the range prover reads. A branch on a test that the branch into its block decided -- or the branch into a block above it that every way to it enters by that edge -- goes the one way, whatever else its block does (`WARMC_NO_DECIDED_BR=1`; `--stats` counts `branch_decided`). `WARMC_NO_TEVAL`, `WARMC_NO_TPATH`, `WARMC_NO_TNULL`, `WARMC_NO_KT_MERGE` turn the parts off; `WARMC_THREAD_VERIFY=1` with `WARMC_VERIFY_SSA=1` checks the IR after each threading. Between threadings the function is ordered for reachability, predecessors and dominators alone -- no loop depths, and not the order the layout takes. Where the graph is reducible and no block the threading took edges from or copied heads a loop, that ordering is made from the one before it and what the threading did: each fresh block goes into the order right after the block it copies, the edges sent to fresh blocks leave their old targets' predecessor lists, and one walk from the first block that lost an edge finds what is still in reach and each block's dominator, a block with no way in from before it going out of the order and out of its successors' lists. Elsewhere -- a Go function's dispatch, which heads its loop, and what is threaded once that left the function's cycles a second way in -- one search of the function makes it, and a second, in the order `ir_order`'s scores give, for which edges go back, keeping the first one's dominators and loops (`--stats` counts `thread_orders` and `thread_orders_whole`; `WARMC_NO_ORDER_INC=1` makes every one by the search, `WARMC_NO_ORDER_LIGHT=1` orders the function whole each time) |
| `nodesplit` | copy the part of a loop that a switch outside it enters in the middle, so that the loop has one way in again and the loop passes can take it |
| `key-split` | below an edge along whose way the branches taken fix a value to one constant -- a test of it, a case of a switch on it -- the code that tests that value again is copied, and in the copy the value, the value plus a constant and its compares made above are constants: every test of it there is decided, and so is every flag a merge hands on that such a test made, which `thread`, one block past one merge at a time, cannot see through. The copy is what a walk from the edge reaches taking each test's one way, into no loop and past no call, up to the blocks that test nothing more, where it rejoins the original; it is made where it decides two tests or more and keeps at most 1024 instructions, for a value four branches or more test, never for a switch's target that three or more of its cases share, and while the function, its copies folded, is at most twice the size it was. TinyGo's switch on strings tests the length once to pick each length's first case, and every case whose bytes differ goes on to tests of a length that test fixed: each length's copy keeps that length's cases (`gobench/strswitch` 0.66 its time without it, now 1.03 LLVM's; `javabench/recur` 0.92; the 95 kernels whose code it changes 0.995) |
| `mem` | store-to-load forwarding, also of bytes stored as one type and loaded as another, and dead-store removal, also of a store of the value the slot already holds and of a `global.set` a later one in the block overwrites, using per-function effect summaries |
| `bce` | bounds-check elimination by value range and dominating checks, of memory accesses and GC array accesses; also of a constant index below a bound at most the array's length that a dominating test puts at least that high -- luawasm's min of a table's border and its array's length, tested before `bj[3]` (`WARMC_NO_BCE_COVLO=1` turns it off) |
| `strength` | strength reduction: induction variables, shifts, magic-number division; unsigned division by a loop-invariant divisor (32-bit, or 64-bit of operands that fit in 32 bits) through a reciprocal made before the loop; the remainder of a division just made as a multiply-subtract; a post-decrement loop test on the new count; and a loop's counters that step together, parameters of its header that every way round hands their own value plus one constant, the same for all of them: one that the loop reads nothing of is taken out where it starts a constant from one that stays, on every way in -- two constants, one value, each of those plus constants, or the parameters of a block whose ways in all hand it values that far apart -- and what read it after the loop reads the one that stays plus that constant, an edge leaving the loop in a block of the edge's own, a reader past the loop, in no other loop, where it reads; a counter that stays, read past its step by nothing but the ways out below the step and what comes after the loop below it, is read there as its stepped value less the step, so that the step is made in the counter's own register and no way round moves it; and `(x + i) + 1`, made after the step `i + 1`, is `x + (i + 1)`. LLVM leaves wasm a scan with a pointer, an index and a length each stepping by one, an add and a move back for each on every character (`cbench/lexer` runs 0.93 the instructions, `cbench/strings` 0.98; `WARMC_NO_LOCKSTEP=1` turns it off, `--stats` counts `lockstep`, the counters taken out, `lockstep_exits`, the readers handed a stepped value, and `lockstep_addrs`). Two that start a difference apart that has to be worked out where the loop is entered both stay: a subtraction there and an addition on each way out, against one addition a time round, leaves the benchmarks' instructions where they are. Last of all, a cheap value of one other and a constant -- an add, a subtract, an and, or, xor or shift -- is made in the block that is above all its readers, ahead of the first of them, when that is not the block it was made in, nor in a deeper loop, and its operand is read there too, as itself or as the parameter the block's one way in hands it on as: the operand lives that far anyway, and the value no longer lives from the one block to the other, across a call in between or round a loop that only what comes after it reads it from. Go's `fib` made `n - 2` at the top of the loop its second call becomes and read it where the loop goes round, in a third callee-saved register that every call saved and restored (`gobench/recurse` runs 0.97 the instructions, `ktbench/matrix` 0.96; `WARMC_NO_SINK=1` turns it off, `--stats` counts `sunk`) |
| `inline` | call-site-scored inlining (on from `-O2`); in the copy of a callee it takes in, each tail call is a call and a return, which the caps on a callee's calls then count as any other (`WARMC_INLINE_NO_TAIL=1` takes no callee that makes one, as before). A callee refused whole -- it calls, loops or is too big -- whose start returns early may be taken in partially: the blocks from its entry that reach a return without a call or a loop, at most 32 instructions (`WARMC_PARTIAL_INLINE_MAX`), each way out of them into the rest a call of the callee itself with the site's arguments. That call runs the start again, so on its way to one the start may read, compare and trap, and make a class initializer's call, but not write -- but for a field's write the call makes again with the same value: nothing ahead of it in the start reads the field, and what it writes is of values the start does not change (`WARMC_NO_PINL_IDEM=1`); another write goes past the test, onto the way that returns. Where the callee has tests with rare ways by the layout's rules below, its start is all the likely ways reach that goes on by likely ways to a return, up to 160 instructions (`WARMC_PARTIAL_INLINE_HOT`), found on the callee as its own compile's cleanup and `tails` leave it (a callee of up to 4,000 instructions, `WARMC_PARTIAL_INLINE_PREP`; `WARMC_NO_PINL_HOT=1`), and such starts have a share of their own of a caller's growth, 4,000 instructions (`WARMC_PARTIAL_INLINE_GROWTH`; `--stats` counts `inl_hot_starts`): luawasm's reads and writes of a table's element are such callees, and with their starts in its callers and the allocator's rare calls (below) `awfy_towers` takes 0.77 the instructions, `fib` 0.92, `closures` 0.96. A callee taken in gives its caller a block for each block its entry reaches and for no other (`inl_blocks`; `WARMC_SPLICE_ALL=1` one for every block it has). TeaVM's `ArrayList.ensureCapacity`, which returns when the array is big enough, and `Integer.ensureIntegerCache`, when the cache is made, then cost a few loads and a compare where they cost a call, a frame and the registers it saved: against warmc before it, `ktbench/strbuild` 0.85× the time, `cbench/hashtab` 0.86×, `javabench/generic` 0.89×, `cbench/printf` 0.90×, `javabench/maphash` 0.90×, the 375 kernels 0.998× (`WARMC_NO_PARTIAL_INLINE=1` turns it off) |
| `reassoc` | rebalance associative integer chains for latency, also through a wrap to 32 bits, and add the value a loop carries round last in its chain, so that an iteration waits on one op of it, in v128 lanes too -- and after it the terms that read it themselves, which wait on it as the chain does: `h * 33 + c`, which LLVM leaves as `(h << 5) + h + c`, is `(c + h) + (h << 5)`, two adds that each take in an extension or a shift, where the shift added to `c` first was an instruction of its own (`WARMC_NO_CARRIED_DEP=1` leaves such terms among the others); the products such a chain then adds among themselves, by one factor, are one product of their sum (`fold`'s rule): Zig's unrolled sum of four vector products by a splat, one multiply |
| `rotate` | loop rotation, of call-free loops, whose latch ends in an unconditional jump and whose header is at most 8 pure instructions |
| `unroll` | unrolling by up to 4: a constant trip count by its largest divisor up to that, a run-time one behind a guard, the original loop kept for the rest; complete unrolling of short loops, and of a nest, at a depth of 2 or more and at most 1200 instructions, whose outer loop runs at most 8 times; a loop that runs once loses its back edge |
| `vectorize` | auto-vectoriser: contiguous accesses, loads interleaved two, three or four ways (`ld3` and `ld4` on arm64) and stores two, if-converted bodies, bytes and halfwords computed in lanes twice as wide where their values need it (widening multiply-adds, a rounding shift as an add-high-narrow), integer, widening and float min/max reductions, argmin and argmax (an index kept beside a min or max), search loops, saturating arithmetic -- also as LLVM writes it out for bytes and halfwords, which wasm has no types for: a sum held under the lane's top or between its bounds by selects (`uqadd`, `sqadd`), a difference kept where it did not wrap (`uqsub`), a product made in 64 bits of a value moved to the top of an i32 and held to the i32 (the widening multiply of the lanes narrowed with saturation: `smull`, `smull2`, `sqxtn`, `sqxtn2`), by a constant, lane by lane, or by a value the loop does not change, whose range is tested once before the loop with the alias checks, and on arm64 a shift undone and compared, all ones taken where it lost a bit (`uqshl`) --, high-half multiplies, byte reversal and int/float conversions; what a lane narrower than its value's type holds is asked of the value's known bits and of its sign's copies, so that a compare, a min or max, a shift down, an extension or a wrap of such values is the lane's own wherever those say so -- unsigned values comparing unsigned whatever the relation, signed ones as written; several copies of the body per iteration, each with its own accumulator; a loop a producer unrolled by three, unrolled again until it spans whole vectors; a counter's values in its lanes, as a vector stepped a copy at a time; a loop that touches no memory for what it carries round, one element an iteration (gobench/bigstruct's sum over its counter, four lanes and four copies); fewer copies where their loads together are more vectors than the registers hold; with runtime alias checks and a scalar fallback. `zigbench/saturate`, whose three loops are all of the saturating forms, takes 0.09 the time it took as scalar code |
| `slp` | straight-line vectors: a block's stores to adjacent addresses, as many as fill a vector, whose values are alike lane by lane -- one integer or float operation of operands themselves alike, loads of adjacent addresses, one value in every lane or constants -- as one vector computation and one vector store, where that is fewer instructions and no load or store moves past what it may touch: C++'s `w *= k; h *= k` as one `fmul.2d`, four words copied as one `ldr q` and `str q`, a matrix product's row two entries at a time; addresses adjacent through offsets and through 32-bit adds alike (an add that wraps between two lanes leaves the first within 12 bytes of 2^32, past any memory); lanes loaded in a block before the stores' are loaded as a vector there, before the loop where the scalars were; a block's groups share their splats; not lanes loaded just after a call that was handed their address, which wrote them a lane at a time, stores a vector load cannot take forwarded; with guard pages, not under `-fexact-trap` |
| `addroff`, `memptr` | fold address arithmetic into displacements; compute a native pointer once per base, and for constant addresses too large for a displacement one per block, to the 4 KiB page below them where that reaches them (one add to the memory base), also for an access alone in its block |
| `ldcomb` | merge byte-assembling loads into one wide load |
| `selftail` | turn self `return_call` into a loop. With `inline`, a function whose `return_call` is of a function that tail-calls it back takes that function's body in at the call, its tail calls kept, where it is of at most 96 instructions and neither has a handler: the call back is then a tail call of itself, and the pair one loop in each of the two (`zigbench/tailrec`'s `even` and `odd`, a dozen instructions and a jump each, are seven instructions a pair and take 0.67 the cycles; `WARMC_NO_TAIL_PAIRS=1` turns it off, `--stats` counts `tail_pairs`) |
| `gloop`, `gssa` | keep globals in registers across loops; promote a global to SSA where that does fewer memory operations on it, such as a shadow stack pointer moved in a loop, or Go's where `go-sp` does not pass it (`-fgssa-all` promotes every one, which costs more than it saves) |
| `loopclose` | loop-closed SSA for values used after a loop |
| `escape` | remove GC objects that never escape and forward their fields |
| `partial-escape` | allocate a GC object that escapes on some paths only where it escapes |
| `devirt`, `closed-world` | turn `call_ref` and `call_indirect` into direct calls, also through vtables in immutable globals; with a closed world, use vtable slots too, and let `reach` drop what only a struct field of a global's initialiser names that no `struct.get` reads (on at every level, off for a component) |
| `trampoline` | a module whose functions each return the table index of the next to run, to one loop that calls through the table until one returns 0, as GHC's code returns to its runtime's `StgRun`, has them tail-call the next themselves, directly when the index is a constant, with up to three globals they alone use, the most used, passed as arguments and written back when the loop ends, and stored before and loaded after a call that can run the loop again -- the loop's function, what calls it, an import other than WASI's when an export can run it -- or stored before every call in a module that catches exceptions; made only where nothing else can tell: the module has one table, the loop's is the module's one call of that type and alone in a loop that calls again with what it returns until that is 0, as `StgRun`'s is, nothing calls or takes a reference to those functions any other way, and a call through another type that reached one still traps |
| `go-sp` | a module Go's compiler made (a `go:buildid` section) has each function of Go's one type take the stack pointer as an argument and return it beside its result, in place of reading and writing global 0 at every call; arguments, results and frames stay in Go's stack memory for its collector and stack growth, the global is stored before a call into a function of another type that can reach it -- the write barrier, the resume loop, an import the host could call back through, by an export or a reference it could be handed -- and loaded after, and a goroutine's switch to another stack goes through the resume loop, which hands each function the pointer it resumes on; made only where nothing else can tell: no function of Go's type exported or taken by `ref.func`, none imported into a table or taken by `ref.func`, no table or stack pointer imported or exported, and no tail call, `call_ref`, `table.get`, `array.new_elem`, `array.init_elem`, function type with a supertype, or exception handling in the module |
| `go-resume` | in a module of Go's whose table 0 nothing writes, a function's resume dispatch -- the `br_table` on its first parameter that Go's compiler starts it with -- keeps only the cases something can resume it at: 0 and 1, the blocks after its calls, named by the return addresses it stores, and the jumps back it makes; every other case traps, and 0 and 1, a call's way in, are tested ahead of the rest, which only a resume reaches and which is laid out after the function's code: a call falls through to the entry, and the return of each call made to the code after it. A function that calls `runtime.deferreturn`, whose recovered panics resume at an offset Go's function data holds, is left alone |
| `go-noret` | in a module of Go's, a function of Go's type whose returns can only be reached past calls of functions that never return normally -- `runtime.sigpanic`, the bounds checks' panics, `morestack`, and what only returns through them, the greatest such set -- never returns normally either, and the test after a call of one is taken as unwinding: the way on past a nil or bounds check no longer joins the hot path, nor the stack pointer it returned the one the code goes on with |
| `wrap-params` | on arm64, an i32 block parameter every reader of which takes its low half only, and that an edge passes the wrap of an i64 read on after the wrap, takes the i64s, wrapped once at the block's head: Go's stack pointer after a call, the low half of the call's result, stays in the result's register on both ways on, to the code after the call and to the unwinding return |
| `tails` | the hot way's blocks copied for the rare ways back into it: where a test's rare way (by the layout's rules below, a branch hint's or a cold block's) comes back into the blocks the likely ways reach -- the block after an `if` whose arm is a slow path -- that block and the hot blocks after it, up to the next loop header, get a copy the rare way goes to, so nothing joins the hot way between a loop header and the next, and CSE, load forwarding, the decided tests and the bounds checks keep to its end what it knew at its start: luawasm writes every table access and method call as a fast way with ways round it, and five in six of `awfy_permute`'s blocks never run. A loop no likely way leaves is left by its rare ways; a header the copies enter gets a block ahead of it that every way in enters, so the loop passes still take the loop; a constant a copied block makes is made again where it is read. A bare null test's rare way counts only where the blocks behind it call or are cold, if the copies would otherwise be more than twice the function's rare blocks -- the missing child a tree's code tests for is no rare way (`javabench/treemap`) -- and a function with no test the rules name is left alone. In instructions luawasm's `awfy_permute` takes 0.71, `towers` 0.83, `bounce` 0.86, `queens` 0.87, its 32 kernels 0.970; `ktbench/sealed` takes 0.95 the time (`WARMC_TAILS_ANY=1` takes every rare way, `WARMC_TAILS_DEBUG=1` prints what it took of each function) |
| `cmp-sink` | last of all, a branch on a compare made in another block gets a copy of the compare, one `cmp` and one `b.cond` where the compare was a `cset`, a register or a stack slot held to the branch, and a test of it again -- what LICM leaves ahead of a loop of each test of values from before it, and what a copied block (`tails`) reads of the hot way's tests; an `eqz`, `and` or `or` of tests takes its operands along, and a type test, a dozen instructions as a value, comes only as its one reader's and no deeper in loops. A test's value handed on along an edge where a branch has decided it -- the test's own, or the branch into a block that dominates the edge's and has that one way in -- is the constant 0 or 1. `asbench/fntable`, `zigbench/wordfreq` and `cbench/printf` take 0.94 to 0.98 the time, luawasm's `towers` 0.97 |
| `test-chain` | after `cmp-sink`, a branch on an and or an or that it alone reads, one side of it a type test, is two branches: the first side's, and in a block of its own the second's, made there with what it alone reads, both going the one way out where they fail (an and) or pass (an or). A type test is a branch where a branch reads it alone, eight instructions that go straight to the way it fails by, and a dozen as a value, a 0 or a 1 made on either way out of the same tests: luawasm guards every call it knows the callee of with `(ref.test f) & (ref.test x)`, two values, an `and` and a test of that. An and only of two values that are 0 or 1 -- a type test is one, and `(and x 1)` of one is the test -- and not of two compares, a `cmp`, a `ccmp` and one branch as they are; a null test that is a side of such an and is laid out as the and was, not as a bare null test. luawasm's `awfy_towers` takes 0.975 the instructions, `awfy_bounce` 0.92 with the casts the and's sides decide (`gcpure`) (`WARMC_TC_DEBUG=1` prints each branch taken apart) |
| `way-split` | `key-split`'s copies once more, after `tails`, on the hot way alone and by other limits: in a function some test of which has a rare way by a rule, the walk keeps to the blocks the likely ways reach, a value two branches test is one to split on -- a branch on the value itself is a test of it, but for whether a reference is null: a tree's missing child is as likely as not, and the copies below such tests cost `javabench/treemap` 8% -- one test decided is enough, and what a copy defines again may be a reference. What the copy is for is the way it takes out of a merge: luawasm reads `t[i]` one of three ways, by the kind of `t`'s array part, the three meet, and the store to `t[i]` after tests the kind again; with the two typed kinds' ways gone to copies of their own up to that test, the way of the third is the one way in, and what it read of the table -- its arrays, their lengths, the element -- the store does not read again. `awfy_permute` takes 0.90 the instructions, `awfy_towers` 0.89 with the element's read taken from the read before (`gcpure`), `binarytrees` 0.95 (`WARMC_KEYSPLIT_DEBUG=1` prints each copy of either pass) |
| `arr-bias` | an array's element whose index is a value less the elements the array's header is long is at the array's address plus the value times its size: one `ldr x, [array, w_value, uxtw #3]`, where the index takes an `add` to the element's address and the load at its offset of 8. Lua's `t[i]` is the element at `i - 1`, and luawasm's arrays have 8 bytes ahead of elements of 8. The access keeps its index, which the check of its bound reads, and is given the value as one operand more: the allocator sees the value read there and prices its register by that read, and the selection takes the value's register where one has it when the access is made, and the index and the `add` where none has. Integer elements alone: a reference's store made this way has its address late for the load that reads the element back -- a push and the pop after it, luawasm's `awfy_towers`, 27% longer -- and a float's load ran one of `spectralnorm`'s loops 18% longer. arm64 alone: an x86-64 address has a base, a scaled index and an offset. luawasm's `awfy_permute`, whose swaps are four such accesses, takes 0.93 the time, `awfy_sieve` 0.97, `fannkuch` 0.98 (`WARMC_NO_ARR_BIAS=1`; `--stats` counts `arr_bias_args`, the accesses given the operand, and `arr_biased`, those made by it) |
| `ictab` | a `call_indirect` through table 0, when nothing writes it, it holds no imported function and it is not table64, loads its target from a code table per type, whose slots that fail the call's checks hold trap stubs, so the call needs no signature, null or instance check |
| `reinline` | after the cleanup passes, inline again what devirtualisation made direct and the calls an allocation leaves by |
| `throw-jump` | a `throw` caught in its own function, without the exnref, becomes a jump to the catch |
| `gcpure` | treat immutable GC fields -- and, in a sealed module, a field no `struct.set` of the module writes, as TeaVM's arrays' data (`WARMC_NO_FIELD_WRITES=1`) -- and `array.len` as pure; drop redundant null and bounds checks, and casts and type tests that a dominating `ref.test` or cast already decides -- a branch on an and of tests that held, or an or that did not, decides each of its sides (`WARMC_NO_AND_FACTS=1`); and take a mutable field's or an array element's read from the read or write of it before, with no write between that could be to it: for a field any write at its offset, for an element a write of an element of its size and kind (a reference or not) to any array, an `array.copy` or `fill`, and for either a call (`WARMC_NO_GCRLE=1`, `WARMC_NO_RLE_ELEM=1` the elements alone; `--stats` counts `gc_loads_reused` and `gc_elems_reused`) |
| `sealed` | in a module no reference crosses the boundary of, either way, every object the code meets is the module's own, so a cast or type test of one of its types whose passing types are one run of its numbering -- a type and the subtypes numbered after it -- compares the object's type slot inline and never asks the runtime; a cast that lets null through, whose object an access then checks for null, traps on null itself, so the object is checked once. Another module's objects carry type ids outside the module's range, so a module wrongly taken for sealed could only fail a cast that should pass, never pass one that should fail (on at every level) |
| `once` | TeaVM initializes a class lazily: a global holds the class's initializer until it runs, which first stores an empty function there, and every static access calls whatever the global holds. A call through such a global goes where the global holds the empty function on every way there -- after another call through it, a call of the initializer or a store of the empty function -- and wherever the initializer only disarms globals of the pattern nothing reads but to call them; a loop that makes such a call is copied, and the copy, without the call, entered once the global holds the empty function, also from the end of a round of the original; the call's effects are the initializer's; and the inliner takes a callee in a loop whose only call is one of these |
| `labcache`, `barelide` | keep the GC allocation buffer open in a one-block loop of small allocations and calls that cannot let anything escape; hoist the load-barrier mask out of a safepoint-free loop, and drop a repeated barrier on the same slot between safepoints |
| `reach`, `prune`, `merge` | module-wide reachability, whose unreachable bodies are not compiled; a body the optimised code no longer calls becomes a stub that traps; share byte-identical functions |
| `split` | live-range splitting at loop boundaries in loops that make no call, so a value the loop carries keeps a register inside it although it is spilled outside |
| `align`, `small-loop-align` | code alignment; a loop small enough for one 64-byte fetch block is placed inside one, and a loop or a function of at most 256 bytes inside one 4 KB page (arm64) |
| `cpool`, `regalloc`, `guard-pages` | constant pools; the real register allocator (off: every value lives in a stack slot); guard-page bounds checking |
| `compress-data` | write the active data segments of a memory the module defines, when every one has a constant offset in bounds, as one compressed image of what they make of it, which instantiation decodes into the memory (see [Runtime](#how-it-works)); off, each segment's bytes as they are. On at every level |

`-fno-loadbar` stops emitting GC load barriers. That is unsound for a module
with GC references, because relocation heals them through the barrier; it
exists so that `test/run_nobar.sh` can show that a module without GC
references compiles to the same bytes either way.

`-j N` (or `WARMC_JOBS`) caps the number of compile threads. By default warmc
picks a count from the module size and the number of processors the process
may use: those online, fewer where its affinity mask allows fewer, and on
Linux fewer again where its cgroup v2 hierarchy's CPU quota does -- a
container's `--cpus=1.5` is two. Functions are
placed in index order whatever the scheduling, so the output does not depend
on the count (`test/run_jobs.sh` checks it); `-j1` also makes the count
exact, as a module with fewer functions than threads uses fewer.

### How memory is protected

With guard pages (`-O2` and `-O3`, or `-fguard-pages`), each 32-bit linear
memory reserves 4 GiB plus a 32 MiB guard region of address space. An access
whose static offset is within the guard needs no explicit check: a fault
there becomes the `out of bounds memory access` trap.
Without guard pages, and always for memory64, accesses are checked explicitly,
and the `bce` pass removes the checks it can prove redundant. A 64-bit memory
has no guard region and reserves what it may grow to: its declared maximum, up
to 4 TiB, or 64 GiB when it declares none, and less, halving, where the
address space runs short. Its pages cost nothing until written, except on
Windows, which commits them when the memory is made or grows. Stack overflow
is detected by a prologue check in every function that makes calls. It traps
as `call stack exhausted` rather than crashing.

### What a trap leaves behind

A trap is the same at every level and with every flag. What memory, tables
and globals hold afterwards is unspecified unless the module is compiled with
`-fexact-trap`, which no level turns on. That matters only to an embedder that
calls an instance again after a trap, or reads its memory. Without the flag:
- `mem` removes a store that a later one overwrites, even where a trap can
  come between the two;
- `gloop` and `gssa` keep a global in a register until a loop or the function
  ends;
- `trampoline` and `go-sp` keep globals in arguments;
- `dead-frames` removes stores into a frame;
- `licm` moves a load that can trap above a store that stays in its loop;
- the vectoriser leaves a range that runs past the end of memory to the
  guard page, which faults a whole vector before the scalar iterations ahead
  of it have run;
- on AArch64, a store that crosses the end of memory into the guard page may
  have written its bytes before the page when it faults. Apple's cores write
  none. The same holds for a short constant-length `memory.fill` or
  `memory.copy`, and for two stores made one `stp`.

With `-fexact-trap`, everything written before the trapping instruction is
there, and nothing after it:
- `mem` keeps a store when a trap can come before the one that overwrites it;
- `gssa` stores a global it keeps in a register before whatever can trap,
  calls included;
- `gloop` leaves alone a loop that can trap, and writes the global back at
  every way out;
- `licm` moves no load above a store or bulk write that stays in the loop;
- the vectoriser checks every range against the memory's size, and runs the
  scalar loop for one past it;
- on AArch64, a store wider than a byte and a constant-length bulk operation
  are bounds-checked before they are made;
- `trampoline`, `go-sp` and `dead-frames` are off, whatever their own flags
  say and in whatever order.

Where the stack runs out, and where an allocation fails, can still move:
inlining checks a callee's frame at its caller's entry, and partial escape
allocates an object only where it escapes. wasm leaves both to the
implementation. `test/run_trapstate.py` checks each of these rules (see
[Testing](#testing)).

The cost, as the geometric mean of `-O2 -fexact-trap`'s speed over `-O2`'s
on each corpus (Apple M-series):
- 0.94 to 0.99 for C, C++, Rust, Zig, Kotlin, TinyGo and the vector kernels;
- 0.82 for Go, whose stack pointer `go-sp` then leaves in memory;
- 0.79 for AssemblyScript, whose shadow-stack stores must stay ahead of every
  bounds check that can trap;
- 0.65 for Haskell, without the trampoline.

---

## Command-line reference

| Option | Meaning |
|---|---|
| `-o FILE` | output path (default `a.out`, `a.exe` on Windows, `out.o` with `-c`, `out.wasm` with `--emit-wasm`, `libNAME.so`/`libNAME.dylib`/`NAME.dll` with `--shared`) |
| `-c` | write a relocatable object and stop |
| `--shared` | build a shared library (see [Shared libraries](#shared-libraries)) |
| `--header PATH` | where `--shared` writes the header (default `PREFIX.h` beside the library) |
| `--target linux\|macos\|windows` | output format and ISA (default `linux`; `darwin` means `macos`) |
| `--rt PATH` | runtime archive to link (default `$WARMC_RT`) |
| `--wasi[=PATH]` | link a WASI host and run `_start` (core module) or `wasi:cli/run` (component) |
| `-O0` `-O1` `-O2` `-O3` | optimisation level (default `-O2`) |
| `-fPASS`, `-fno-PASS` | toggle one pass (see [Optimisation](#optimisation)) |
| `-fexact-trap`, `-fno-exact-trap` | leave memory, tables and globals after a trap as wasm defines them (see [What a trap leaves behind](#what-a-trap-leaves-behind)); off at every level |
| `-j N`, `-jN` | maximum number of compile threads |
| `--profile=full\|deterministic` | the WebAssembly profile. `deterministic` makes relaxed-SIMD and NaN results platform-independent. |
| `--symbol-prefix=P` | name the module descriptor `P_module`; with `-c` and several modules, the i-th is named `Pi_module`; with `--shared`, the prefix of the library's own functions instead; ignored for a component |
| `--custom-sections=default\|all\|none` | which of the module's custom sections the output carries (see [Custom sections](#custom-sections)); `default` leaves out the name section and `.debug_*` |
| `--no-export-names` | drop the export-name table, keeping only `_start` and `main`; not for a component or with `--shared` |
| `--wasm=3.0` | refuse what is past Wasm 3.0: stack switching (its types, instructions and tags with results) and the compact import section (both forms) |
| `--no-function-names` | name every function's symbol `wasm_func_N`, by its index, rather than as the name section does |
| `--no-dead-strip` | keep unreferenced sections in the link |
| `-s`, `--strip` | leave the names of the module's and the runtime's functions out of the executable's symbol table (Linux and macOS), which only debuggers and profilers read |
| `--system-ld`, `--ld PATH` | link with an external linker instead (Linux and macOS only, not with `--shared`) |
| `--native-module NAME` | call the C function of each function import of module `NAME` (see [Calling C functions](#calling-c-functions)); implies `--system-ld` |
| `--link ARGS` | more for the system linker: objects, archives, `-framework` and `-l` options, in its shell syntax; repeatable |
| `--keep-obj` | keep the intermediate object |
| `-v` | print the external link command |
| `--validate-only`, `--emit-wasm`, `--dump-*`, `--print-ir`, `--stats`, `--profile`, `-fno-loadbar` | see above |
| `--magic=D[:64]` | print the multiply, add and shift that divide by `D` (unsigned; 32-bit, or 64-bit with `:64`) and stop; several divisors, comma-separated, get a line each |
| `-h`, `--help` | print the option summary |

`--target`, `--rt`, `--ld` and `--header` also take their value after an `=`,
as in `--target=macos`.

### Environment variables

| Variable | Read by | Effect |
|---|---|---|
| `WARMC_RT`, `WARMC_WASI` | compiler | defaults for `--rt` and `--wasi=` |
| `WARMC_LD` | compiler | the external linker `--system-ld` runs (unlike `--ld`, it does not turn `--system-ld` on) |
| `WARMC_SYSTEM_LD` | compiler | the same as `--system-ld`, whatever its value |
| `WARMC_MACOS_LIBDIR` | compiler | directory holding `libSystem.tbd` for `--system-ld` on macOS (otherwise found with `xcrun`) |
| `WARMC_JOBS` | compiler | same as `-j` |
| `WARMC_CACHE` | compiler | a directory that keeps what each compile did, under a digest of warmc itself, every argument (the output by its file name only), every file an argument names, every archive next to the runtime, and every `WARMC_` setting except the ones only a program reads: its exit status, what it printed, and its output. A compile whose digest is already there makes its output a hard link to the kept copy, prints what it printed then and exits as it did -- a refusal and the verdicts of `--validate-only` and `--dump-*` included. Not used with `--shared`, `--header`, `--keep-obj`, `--emit-wasm`, `--print-ir` or an external linker, nor for a compile that crashed. `make check` and the test scripts set it to `build/warmc-cache` |
| `WARMC_TIME` | compiler | print phase timings, peak memory and the slowest functions |
| `WARMC_PRINT_FN` | compiler | the IR of the function of that name (or `wasm_func_N` symbol) after each optimisation pass that changed it, on stderr |
| `WARMC_LISTING` | compiler | for the functions of those names, symbols or indexes (separated by commas), on arm64: the final IR, then each instruction's offset in the code with the value it made and where that value and its operands live (`rN` a register, `sN` a slot), on stderr -- to put a profile's addresses beside the IR |
| `WARMC_BBC` | compiler | for up to 8 functions of those names, symbols or indexes (separated by commas), on arm64: each block starts by adding 1 to its own 8-byte counter, at `warmc_bbc` + 8 × (65536 × the function's place in the list + the block's index), read back with a debugger at exit -- with `WARMC_LISTING`, how many times each instruction ran |
| `WARMC_TAILS_DEBUG` | compiler | for each function the `tails` pass looks at, on stderr: its blocks, those the likely ways reach, the blocks rare ways come back into, and the blocks and instructions copied (or `not taken`, past the budget) |
| `WARMC_RA2`, `WARMC_RA2_ASSIGN` | compiler | a second register allocator, on AArch64, off by default: `WARMC_RA2` spills on the SSA form, bringing every point down to the registers there are by next use and each block's estimated frequency; with `WARMC_RA2_ASSIGN` too, its own colouring, with coalescing, a register plan and recolouring, assigns the registers in place of the linear scan |
| `WARMC_GC_HEAP_KB` | program | GC heap reservation (default 1 GiB, or on Linux half a cgroup's memory limit where that is less): each store's, in the JIT |
| `WARMC_GC_MIN_KB`, `WARMC_GC_GROWTH` | program | collection trigger: minimum size (default 16384, or a quarter of the heap if that is less), and growth as a percentage of live data (default 200) |
| `WARMC_GC_CONC` | program | `0` disables the background collector thread |
| `WARMC_GC_STATS` | program | print a GC report at exit |
| `WARMC_GC_STOP_WAIT_MS` | program | how long an exit waits for the collector's thread to stop (default 50) |
| `WARMC_GC_VERIFY`, `WARMC_GC_STRESS` | program | heap verification after each cycle; collect on every allocation |
| `WARMC_CONT_STACK_KB` | program, libwarmc | the stack of each stack-switching fiber (default 1024 KiB, rounded up to 64 KiB) |
| `WARMC_GC_RELEASE` | program | return a freed run of at least this many bytes to the system (`madvise`); 0, the default, keeps them |
| `WARMC_RANDOM_SEED` | program | make WASI preview 1 `random_get` deterministic |
| `WARMC_LIMITS_DEBUG` | compiler, program, libwarmc | print the processors found (online, affinity, cgroup quota) and, on Linux, the heap a cgroup's memory limit gave |
| `WARMC_CGROUP_ROOT` | compiler, program, libwarmc | a directory put in front of `/proc/self/cgroup`, `/proc/self/mountinfo` and the cgroup files: a tree laid out by hand, as `test/run_limits.sh` lays them out |
| `WARMC_TIERED` | libwarmc | `1` makes every engine tiered; `wait`, also each module's compile waits for its optimised code; `host`, the first call out to the host (a host function's, or WASI's `fd_write`) waits for every module's |
| `WARMC_TIER_DEFER` | libwarmc | a tiered module's optimised code goes in place only once something waits for it (`warm_module_optimized`, `WARMC_TIERED=host`) |
| `WARMC_TIER_DEBUG` | libwarmc | print each tier-up: how many functions it sent on, and when |
| `WARMC_JIT_VENEERS` | libwarmc | every call of the runtime from a module's code through a veneer, as code placed out of a branch's reach makes it (AArch64) |

Many more `WARMC_*` variables exist for debugging individual passes, the
register allocator, the linker and the collector. Search for `getenv` in
`src/` and for `rt_getenv` in `rt/`. A shared library reads the runtime's
variables, `WARMC_GC_*` among them, at its first call.

---

## WebAssembly feature support

What follows holds for compiling ahead of time and in the JIT alike.

| Feature | Status |
|---|---|
| Core 1.0 / 2.0: multi-value, bulk memory, reference types, saturating conversions, sign extension | ✅ |
| Compact import section (a module's imports grouped under one module name) | ✅ both forms: `0x7f`, and `0x7e`, whose imports share one type as well; in the text format, `(import "m" (item "n" ...) ...)` and `(import "m" (item "n") ... (func ...))` |
| SIMD (`v128`) and relaxed SIMD | ✅ (NEON on AArch64, AVX2 on x86-64) |
| Tail calls | ✅ |
| Typed function references | ✅ |
| GC: struct, array, i31, recursive types and subtyping, casts | ✅ |
| Exception handling: `try_table`, `throw`, `throw_ref`, `exnref` | ✅ |
| Exception handling: legacy `try` / `catch` / `delegate` | ❌ |
| Stack switching: continuation types, `cont.new`, `cont.bind`, `suspend`, `resume`, `resume_throw`, `resume_throw_ref`, `switch`, tags with results | ✅ on by default; `--wasm=3.0` refuses it (see [How it works](#how-it-works)) |
| memory64 and table64 | ✅ (a 64-bit memory up to 2^26 pages, 4 TiB, or 2^20, 64 GiB, when it declares no maximum; a 32-bit memory up to 65535 pages) |
| Multi-memory | ✅ |
| Extended constant expressions | ✅ |
| Deterministic profile | ✅ `--profile=deterministic` |
| Custom annotations: `(@custom ...)` | ✅ (and wasm-tools' `(@producers ...)` and `(@dylink.0 ...)`) |
| Name section and name annotations | ✅ functions' names become their symbols' (see [How it works](#how-it-works)); the text assembler writes them from `$id`s and `(@name ...)` on functions. Module, local, type and field names are not used. |
| Threads, shared memory, atomics | ❌ a shared memory is rejected when parsing, atomic instructions when validating |
| Stringref, wide arithmetic, custom page sizes, custom descriptors | ❌ |
| Component Model | partial, see [Components and WIT](#components-and-wit) |

---

## How it works

```
 .wat ──► WAT assembler ──┐
                          ├─► parser ─► validator ─► SSA IR builder ─► optimiser ─► instruction selection ─► register allocation
 .wasm ───────────────────┘                                                         (AArch64 or x86-64)       (linear scan)
                                                                                                                   │
          executable ◄── built-in linker ◄── runtime archive (+ WASI host) ◄── ELF / Mach-O / COFF object ◄────────┘
```

**Front end** (`src/parse.c`, `validate.c`, `wat.c`, `component.c`, `wit.c`).
These decode, assemble and validate core modules, components and WIT. A core
module is decoded whole, every body too, before a verdict of invalid is given,
so one that is invalid in one place and malformed in a later one is malformed,
as the spec has it. The text assembler handles both flat and folded syntax,
names in every index space, inline imports, exports and segments, GC type
definitions, and custom sections: `(@custom ...)` where it says,
`(@producers ...)` last and `(@dylink.0 ...)` first. It writes a name section
of the functions' names: each one's `(@name "...")` annotation, or else its
`$id`. It reads the 3.0 text grammar as written, down to its tokens: a run like
`data"a"` is one reserved token and refused, and so is source that is not
UTF-8.

**Middle end** (`src/ir*.c`, `opt.c`, `inline.c`, `tramp.c`, `gosp.c`). Functions become SSA with
block parameters instead of phi nodes. SSA is built directly from wasm locals,
and exception edges lead to landing-pad blocks. The optimiser runs the pass
pipeline described above, using module-wide effect summaries, reachability and
devirtualisation.

**Back end** (`src/isel*.c`, `regalloc.inc`, `a64.c`, `x64.c`, `codegen.c`).
Instruction selection fuses compares into branches and selects, folds shifts,
bitfield extracts, multiply-adds and addressing modes, and pairs loads and
stores into `ldp`/`stp`. A vector product added into a value, or taken from
one, is an `mla` or `mls` into it, in lanes of 8, 16 or 32 bits, but not
into a value a loop carries round, where the multiply would join the chain
each iteration waits on. A float splat only vector multiplies in its block
read is no `dup`: each multiply reads the scalar's register by lane, `fmul`
by element. An `i8x16.shuffle` is the cheapest sequence found for its
lanes: on arm64 one permute (`dup`, `rev`, `ext`, `zip`, `uzp`, `trn`), a
base with up to four lanes put in by `ins`, or two permutes, else a table
lookup (`tbl` of one register or two); on x86-64 one or two of `pshufd`,
`pshuflw`/`pshufhw`, `shufps`, `unpck`, `palignr`, `pblendw`/`pblendd` and
`insertps`, else `pshufb` -- and an index vector only a lookup would read is
not made. A limb of a multi-word add as GMP's generic C writes it, `s = u +
v`, `r = s + cin`, carry out `(s < u) | (r < s)`, is one `adcs` on arm64,
and a subtract's one `sbcs`; the next limb finds its carry in the flag
still, so a chain of limbs is a chain of `adcs`, a cycle each, with a
`cset` beside each for the carry's register (hsbench/integer). On arm64 a
64-bit multiply of two 32-bit values extended alike is a `umull` or an
`smull`, which read `w` registers and extend them themselves: an extension
only the multiply reads is no instruction. The other operand
is another such, the same one -- a square -- or any value that is its low
half extended that way already: zeros known above bit 31, or its top 33 bits
its sign's, as a narrow load, a masked or shifted value, an extension read
elsewhere too or made before the loop, and a constant in range are. A sum
with the product, or a difference from it, is a `umaddl`, `smaddl`, `umsubl`
or `smsubl`: a hash's `(u64)x * K`, a big number's limb times limb
(`WARMC_NO_WIDE_MUL=1` turns it off; `--stats` counts `mull_folds`). On
arm64 an and or or of compares that a select or branch tests, up to four compares, is
a `cmp` and a `ccmp` (or `ccmn`) for each compare after the first, its
flags read by the `csel` or `b.cond` where `cset`s, an `and` and a test of
it would each take a cycle: musl's `strtod` carries its first limb round a
loop by `k == a && !x[k]` (`cbench/strtod` takes 0.85 the time). A
`ref.is_null` is such a compare too, of the pointer with zero: luawasm's
test for nil, a null reference and a zero payload, is a `cmp` and a `ccmp`
where it was six instructions (`WARMC_NO_NULLCCMP=1` turns it off). Two
pairs in order that `fold` left a select of two compares on a third --
`a.m == b.m ? a.n < b.n : a.m < b.m` of four separate values, which no one
compare of two keys is: a sort's comparator on a key and a tie-break, two
128-bit numbers in halves -- are on arm64 a `cmp` of the seconds and an
`sbcs` of the firsts, whose flags are the whole difference's: its borrow,
`lo`, for an unsigned less and `lt` for a signed one, and for a less or
equal the pairs the other way round and `hs` or `ge`; each compare in its
own width, a constant second member the `cmp`'s or `cmn`'s immediate. It is
a chain like the and of compares -- read as flags by the selects and the
branch that test it, the first side of an and or an or with another compare
-- where three compares, two `cset`s and a `csel` made a 0 or 1 to test
again; each of the three compares is read by the select alone, in its
block (`cppbench/dijkstra` runs 0.89 the instructions, `cppbench/sort`
0.92, `rsbench/sortkey` and `rsbench/dijkstra` 0.94, `cbench/int128` 0.95;
`WARMC_NO_LEX_SBC=1` turns it off, `--stats` counts `lex_sbcs`). A
branch on a null test alone is a `cbz` of the reference, and on the `eqz`
of one -- `br_on_non_null`, luawasm's `if x` -- a `cbnz`, where a `cmp` and
a `cset` made a 0 or 1 for a `cbz` to test again (on x86-64 a `test` and a
`jz` or `jnz`; `WARMC_NO_NULLBR=1` turns it off). The
selects on a compare read its flags, not a `cset` of them, when only
instructions that leave the flags as they are come between, and so does a
branch on a compare whose 0 or 1 other blocks read as well -- a `b.hs`, not
a `cbnz` that waits on the `cset` (`WARMC_NO_BR_FLAGS=1` turns it off). An
`eq` or `ne` of a value with its width's least integer -- luawasm's mark of a
field that holds no number, `0x8000000000000000` -- is `cmp x, #1`, whose
subtraction overflows there and nowhere else, and `vs` or `vc`, its constant
no register (`WARMC_NO_MIN_CMP=1` makes it one). An add of a
compare's 0 or 1 -- for an i64, of its zero extension -- is the compare and
a `cinc` of the other operand, where a `cset` made the 0 or 1 and an `add`
added it: a branchless count such as Rust's partition, whose count gives
the next element's address (`hsbench/integer` takes 0.97 the time,
`rsbench/tokenize` 0.98). A branch on one
bit of a value is a `tbz` or `tbnz`, its mask in no register -- made again
as a `tst` and a `b.cond` in a function where one does not reach its target,
32 KB -- and a select or branch on a wider mask is a `tst` the `csel` or
`b.ne` reads. So is a branch on a sign, `x < 0`, `x <= -1`, `x >= 0`,
`x > -1` and the unsigned compares with 2^31 or 2^63 that say the same, a
`tbnz` of the sign bit where `cmp` and `b.lt` were two (`WARMC_NO_SIGNBR=1`
turns it off), and the bit either tests is followed back through the shifts
by a constant, rotates, sign and zero extensions, wraps and bitfield extracts
made for the test alone, each then no instruction: `(y >> 5) & 1` is
`tbnz y, #5`, `extend8_s(y) < 0` is `tbnz y, #7`, and a value of one bit
(`y >> 31`, a one-bit field) is a test of that bit (`WARMC_NO_TBIT_CHAIN=1`
turns that off). An add or sub of a constant shifted by 12 bits is an
immediate; a compare of one is not, as Apple's cores fuse only the
unshifted compare with the branch after it. A constant of two or more
instructions that a loop reads is read there from a copy made over the
loop, which can have a register where the loop has one free, where the
constant itself, live across a whole function too big to hold it in one,
was made again at each read (zigbench/wordfreq takes 0.97 the time).
From `-O1` a `br_table` of at most eight distinct
edges becomes a tree of compares, and any other a jump table, whose entries
on arm64 are halfwords, each its target's distance in instructions; a
function too large for that reach, 128 KB, is made again with its tables of
words. On arm64, a
function whose entry block tests only what it is passed and what it loads
from memory, and may return at once -- a destructor called on a null
pointer -- makes that test, and that return with the block's stores, ahead
of its prologue; and a function that calls but whose start may return
without -- TeaVM's `ArrayList.ensureCapacity` when its array is big enough,
a tree walk's base case -- is shrink-wrapped: that start, the blocks on the
ways to a return of at most 24 instructions with no call, loop or
allocation, is a leaf of its own at the function's symbol, with no frame,
saved register or stack check, and each way out of it into the rest jumps to
the whole function, placed after it at `<sym>$full` and run from its start
again, so the start may read and trap on the way to such a jump but not
write -- a write it makes on the way to the branch that ends its last
block, with nothing but arithmetic after it, it makes on the side of that
branch that returns instead, where only that branch enters (luawasm's
`self.count = self.count + 1` ahead of permute's `if n ~= 0`;
`WARMC_NO_SW_SINK=1` turns that off); where what it would run twice, by the
longest way that no branch hint calls rare, is more than the prologue and
epilogue the short way saves, the function is left whole (`ktbench/fpmath`
takes 0.79 the time, `ktbench/bintree` 0.82, luawasm's `awfy_permute` 0.94;
`WARMC_NO_SHRINK_WRAP=1` turns it off); a function with a loop small enough for one 64-byte fetch
block starts at the offset in its block that lets such loops fit with the
least padding run on their entry, the rest of the block left ahead of it,
where nothing runs; code that runs over a 4 KB boundary takes a cycle more
to fetch each time it does -- on an Apple M4 a loop of five instructions is
one cycle a trip inside a page and two across a boundary, one of a dozen
1.5 and two, a leaf called in a loop three cycles a call and four, a
recursion of nine instructions half as long again, where the same code at
any offset in a 64-byte line, or across a boundary of any size under 4 KB,
runs as it did -- so a loop of at most 256 bytes and a function of at most
256 bytes lie inside one page: where one would not, its function starts
later, by bytes ahead of it that nothing runs, the text section aligned to
4096 so that an offset in it is an address but for whole pages; the linker
places the runtime's functions by the same rule, their loops read off
their code, a backward branch and its target (arm64;
`WARMC_NO_PAGE_FIT=1` turns both off, `--stats` counts `page_fits` and
`page_fit_bytes`, and `WARMC_PAGE_FIT_DEBUG=1` prints each function and
each of the runtime's as it is placed); a loop's one latch, the jump or test back to its
header, is laid out above the header where no block falls into it or three
or more reach it, so that a way round which branched to the latch falls
from it into the header, one taken branch where it took two
(`rsbench/utf8scan` takes 0.66 the time, `rsbench/chunks` 0.75); a block
that two ways out of one loop reach -- the test that ends the loop and a
block after another way out -- comes after that block, which falls into
it, where it came after all the code the loop's other way reaches, a rare
block in line between, in the layout alone, the order the passes and the
allocator take as it was; and a branch with register moves both ways, one
of them into the next block and at least as likely as the other, puts the
other's moves out of line, where that way branched over them: a B-tree's
search of a node goes down a level with one taken branch, not two
(`rsbench/btreemap` takes 0.88 the time; `WARMC_NO_EXIT_DEFER=1` and
`WARMC_NO_STUB_OUT=1` turn them off); the blocks only rare ways reach -- a
branch hint's cold ones, and those only the rare way of a test reaches by
what luawasm's code was counted to do: a type test and an equality of two
references hold, a null test, Lua's nil test (a null test and a zero
payload) and an index at or past a length read from a GC object fail --
but for an index's test ahead of a store of that element, which is how a
Lua table grows and goes either way (`WARMC_NO_STORE_GUARD=1`) -- an
`and` is as rare as either side, an `or` as likely as either -- come after
the rest of the function, but for the blocks behind a null test and nothing
else, null being as often the way things are (a table with no hash part;
`WARMC_NULL_LATE=1` moves those too), in order of how many rare ways lead
to them, so that the arms off a rare way's own code come after it and it
runs on without jumping over them (`WARMC_NO_LATE_TIERS=1` emits them in
one run), and the same rules choose which way of a test falls through, in
the layout alone (the allocator's order without them spilled more): luawasm's `awfy_permute` takes 0.61 the time, `queens` 0.79,
`towers` 0.87, the other corpora the same (`WARMC_NO_COLD_LATE=1`,
`WARMC_NO_UNLIKELY_LATE=1`, `WARMC_NO_GC_BIAS=1`); in a loop, an arm that
only a conditional branch reaches and that calls on its way to where the
branch's other way goes comes after the rest too -- a vector's growth out
of the way of the pushes round it -- but not where the call is as likely
as not: an arm taken where the branch's value, no comparison, is not zero,
a pointer there to walk or to free, a bit that is set, or one that calls
the function itself, a recursion's own call, stays in line, a branch over
it where it is not taken and none where it is (`gobench/recurse` takes
0.68 the time, `gobench/bintree` 0.92, `gobench/alloc` 0.96;
`WARMC_CALL_ARM_ALL=1` moves every such arm); a constant handed to a
rare way is made on that way's edge, no web with the parameter it is
handed to, which made it where it is defined, on the way that runs
(`WARMC_NO_RARE_CONST_EDGE=1`); a latch's moves made ahead of its branch
write no register lent to a value another loop holds in it
(`WARMC_NO_LATCH_PIECES=1`); a wrap whose readers take the low half only -- an indirect
call's table index among them, and an array's index, compared and scaled
as a w register (luawasm's `i - 1`; `WARMC_NO_ARR_LOW32=1`) -- is no instruction, they read the i64's
register; and an i32 extended to i64 where a w-register write made it, its
high half zero already, is no instruction either, as in the return of every
Go function. On arm64 the instance and memory 0's base stay in `x19` and
`x20`: a function is entered with them there and leaves them there, so it
neither loads nor saves them, and a call of the module's own code passes
nothing for them. In an object (`-c`) or a component, where another instance
may call in, a function it can reach -- exported, or named by a segment or an
initialiser, which is how a reference to one is made -- starts with a compare
of the caller's instance against `x19`, and a call from another instance goes
on to a runtime trampoline (`warmc_xenter`) that sets the two for the callee,
copies its stack arguments, and puts the caller's back after; an executable's
or a shared library's module is the only instance, which the host enters
with the two set, and has no such compare. On arm64 a `memory.copy` or
`memory.fill` of memory 0 is no call to the register allocator either, so
the values live across one stay in the registers they have: a constant
length of up to 96 bytes is made inline in `v26`-`v31`, its bounds tested,
where it tests them, against a branch to the trap, so a function with no
other call needs no frame; a length up to 16 bytes is made inline as well;
and any other is a call of `warmc_memmove_r` or `warmc_memset_r`
(`rt/start.S`), which check both ranges and move the bytes in registers the
allocator never hands out, and on macOS hand a long one to libSystem with
every register it may touch saved. The register allocator is a linear scan over SSA webs with
lifetime holes. It rematerialises constants -- on arm64 a zero takes no
register at all, its readers reading the zero register, two stores of zeros
one `stp xzr, xzr`; a null reference is such a zero, and a field's or an
element's store of either reads the zero register -- and prices a constant's register by what it saves at
each read, as the selection makes that read: nothing where the constant is
an immediate, nor where it is made in place of a move from a register -- a
call's or an allocation's argument, an edge's, a returned value
(`mov w2, #1` for `mov w2, w22`) -- and its sequence of moves elsewhere; a
constant takes no callee-saved register the function saves for nothing
else, which every call would save and restore, unless its reads save more
than that (luawasm's constants 0, 1, 3 and 4 held five of the seven
callee-saved registers over `awfy_queens`' hot loop, and a float 1.0 read on
a cold way `d8` over `awfy_permute`'s recursion; `WARMC_RA_CUSE_ALL=1` and
`WARMC_RA_CS_ANY=1` turn these off), and one whose register would save
nothing at any read -- an immediate everywhere, or made in place: a tag
handed on the edges of rare ways -- takes no register at all, not one that
happens to be free, which cost a move where the constant is defined each
time that ran (`WARMC_RA_CNONE_OFF=1`; `--stats` counts `ra_cnone`). It recomputes a spilled frame address or other cheap
operation from registers instead of reloading it, holds a spilled value that
a loop reads in a register that is free across the loop, and chooses between
callee-saved registers and caller-saved registers with save and restore
around calls, whichever is cheaper -- a GC reference too where every call it
lives across is on a cold way, its save slot then the call's root
(`WARMC_NO_CSA_REFS=1` keeps references out of it, `WARMC_CSA_REFS=1` lets
them cross any call). A call in a block only rare ways reach, by the
layout's rules, is a call on a cold way for all of this: a value that
crosses no other call takes a caller-saved register and is saved around
those (`--stats` counts `rare_csa`), a constant handed on from such a block
makes no web with what it is handed to, and where a function's rare blocks
are known a call on a likely way counts whole in the choice of callee-saved
registers, not by its path's share of an even split
(`WARMC_NO_RARE_BLOCKS=1`, `WARMC_NO_RARE_CSA=1`). A value live across a call in a loop
takes the callee-saved registers from the other end than the rest do, so
that a callee's save and restore of the few it uses rarely puts a loop's
counter through memory on every call; a constant does not, as the callee's
restore of one is off any chain the loop waits on. On arm64, in a function
that calls, a value read from its slot or just stored to it stays in one of
two registers kept for that, x29 and x30, for the reads that follow -- on
into a block whose only way in is the end of the block laid out before it,
past a bounds check, say (`WARMC_NO_RC_CARRY=1` stops it at each block). A
vector select is made in whichever operand's register the allocator gave
its result: the mask's (`bsl`), the false value's (`bit`) or the true
value's (`bif`), so one carried round a loop moves nothing. On arm64 a
result takes the register it is hinted to -- an argument's, the returned
value's -- from an operand that dies where it is made, an instruction
reading its operands before it writes: a call's argument is made in its
register out of the parameter that came in it (`add x1, x1, #3`, where
`add x0, x1, #3` and a `mov` were), a call's result stays in `x0` though
an argument was made there, and what a function returns is made in `x0`
out of what was there -- a third of a program's returns had a `mov` to
`x0` before them. Not from the one operand read after the result is
written, a `bfi`'s field or a barriered load's mask; and a `bfi` writes
into its other operand in place where that dies there. Over the 375
kernels this is 0.998 the instructions, `javabench/lambda` 0.93,
`cppbench/function` 0.94 (`WARMC_NO_DIE_TIE=1` turns it off; `--stats`
counts `die_ties`).
Functions compile in parallel and are laid out deterministically.

**Linker** (`src/link.c`, `pe.c`, `elf.c`, `macho.c`, `coff.c`):
- Linux: a static, non-PIE ELF with no libc.
- macOS: a PIE that imports libSystem through a GOT and is signed ad hoc
  in-process.
- Windows: a PE32+ whose DLL imports come from a curated table, so no SDK is
  needed.
- With `--shared`: an ELF shared object with its own dynamic symbol table,
  hash table and relative relocations, and no `DT_NEEDED` -- what the runtime
  takes from the process where it is there (the thread library's stack
  bounds) is a weak import the loader binds or leaves null; a Mach-O dylib with an export trie; or
  a DLL with an export directory and base relocations. `src/shlib.c` adds a
  stub per export that enters the runtime through `rt/lib.c`, which reads the
  platform's C calling convention and makes the instance on the first call.
- On Linux and macOS the executable keeps its function names, local ones
  included, so `perf`, Instruments, `sample` and debuggers can name the code
  they land in, and demangle a C++ or Rust name: each compiled wasm function
  is named as the module's name section names it, next to the runtime's own
  functions, and `wasm_func_N`, its index, where the section gives it no name
  a symbol can carry, or under `--no-function-names`. Nothing refers to a
  function by that name, which is in the symbol table alone, so it may be
  anything -- a runtime function's, or another function's too. A name
  section that is not as the spec's appendix has it gives no names at all,
  and the module is valid all the same. `--print-ir` and `WARMC_TIME` give
  the names too. `-s` leaves them out. Windows output has no symbol table; a
  COFF object (`-c`) carries the names.

**JIT** (`src/jit.c`, `capi.c`, `rt/jit.c`). The library compiles a module
as `-c` would and keeps its object as an image: its sections and the
relocations still to make, which name either a place in its own sections or
one of the runtime's symbols. Loading places the text within branch range of
the runtime the library carries -- 128 MiB on AArch64, 2 GiB on x86-64 --
from address space reserved beside it as the library is loaded, so that its
calls of the runtime are the instructions a linked program has, and the data
within reach of the text; the relocations are made against where everything
landed, and the code is then byte for byte the object's. On AArch64, in a
process whose own runtime had the room around the library before it was
loaded -- Node's, which loads it late -- the text goes where the system has
room, and a call of the runtime out of a branch's reach goes through a
veneer at the end of the module's text: a load of the runtime function's
address into `x16` and a branch to it, which leaves the stack and the return
address as the call made them, `x16` being a register the compiler keeps no
value in at a call. The runtime instantiates the module's
descriptor as it does a linked program's, and finds its frames by the
descriptor's tables. What belongs to the instances that run together --
their slots, the heap of their GC objects and its collector's thread, the
trap a call is catching, their WASI state -- the runtime keeps in a store
(`rt/store.h`), as the core spec has one. A linked program has one, at an
address the runtime reads as it would a global; the library has one for
each `wasm_store_t`, and a thread-local pointer to the one its thread runs,
set as the thread enters a store and put back as it leaves. Compiled code
reaches its store through the instance's header, where the barrier's stub
and the allocation trampolines read it, so a module's code is the same in
every store. What every store shares -- the modules' descriptors, the guard
pages, the lazily committed mappings -- is under locks of its own, and the
fault handler, which may take none, reads a slot again when it changed
under it. A tiered module is compiled at `-O0` first, with an
entry each function's optimised code can be sent through -- a nop the
tier-up makes a branch -- and again at the configured level on a thread of
the library's, whose code is placed beside the first and given to the
runtime as a second descriptor of the module. A compile takes the
compiler's global settings, so one runs at a time, and gives back its
working memory when it ends.

**Runtime** (`rt/`):
- **Platforms.** On Linux the runtime makes raw syscalls, on macOS it uses
  libSystem, and on Windows it uses Win32. The WASI hosts are written against
  POSIX: `rt/linuxposix.c` provides it over Linux system calls, and
  `rt/winposix.c` over Win32.
- **Traps.** Signal or vectored exception handlers turn guard-page faults into
  wasm traps.
- **Garbage collector.** It is concurrent and compacting:
  - Pointers are coloured. AArch64 top-byte-ignore lets compiled code
    dereference tagged references directly, and x64 masks the tag off.
  - Marking and evacuation of sparse pages run on a background thread.
  - Evacuation has room kept for it: the program's allocations leave a
    thirty-second of the heap free, at least 1 MB and at most an eighth of
    it. An allocation that finds no room waits for up to two cycles, then
    takes that room, before it fails; the page it found too full is let
    go first, so that those cycles may free it.
  - A page of one granule goes into the shortest hole too short for a
    medium page that there is, and only then into the first free granule,
    so that the runs of eight granules a medium object needs stay whole.
  - In the JIT, each store has a heap and a collector of its own. As many
    stores' collectors run on threads at once as the process may use
    processors (as compile threads count them); a store past them collects
    on its own thread until one stops.
  - A heap reserves a gibibyte. On Linux, in a cgroup v2 hierarchy whose
    memory is limited (a container's `--memory`), it reserves half the
    least of `memory.max` and `memory.high` from the process's cgroup up,
    if that is less, and 4 MiB at least: a heap that fills traps,
    allocation failed, before the system stops the process for its memory.
  - The program stops only for short handshake rounds.
  - Roots come from precise per-call-site stack maps.
  - A load barrier in compiled code heals stale references. On AArch64 one
    that needs only the current colour, and while a mark is on its object
    shaded, is handled in a few instructions with six registers saved; a
    reference to an object that may have moved, or one being born, goes to
    the runtime. A cycle that relocates nothing leaves the mark's colour
    current, so the program's next loads take no barrier at all. The mask a
    barrier tests is read once between safepoints: a block whose ways in all
    bring the same one starts with it, and the register allocator reads it
    again from the instance rather than keep a slot for it
    (`WARMC_NO_MASKFLOW=1`, `WARMC_NO_MASKREMAT=1`).
  - A cast inside the arm of a branch on the same `ref.test` -- `if
    (ref.test $T x) (then (ref.cast $T x))`, the two sharing the test's
    result -- has no trap left to make (`WARMC_NO_PASSEDCAST=1`; luawasm's
    `nbody` takes 0.9 the time).
  - A block param that no way in brings a null to -- each way's value of a
    type that takes none, or one its block already knows is none -- is
    none, so reads of it check none: luawasm's casts of one object, a way
    a test of each kind, meet at one (`opt.c` `gc_nonnull_params`,
    `WARMC_NO_NULL_PARAMS=1`; `--stats` counts `gc_nonnull_params`).  In a
    sealed module a type test of a reference known to be no null -- past a
    branch on its null test, a test null fails or a non-nullable one
    passed, an access of it or a `ref.as_non_null`, or such a param -- makes
    no null test of its own: luawasm tests each value for nil before it
    tests its kind, two or three kinds in a row (`codegen.c` `seal_tests`,
    `WARMC_NO_SLOT_NONNULL=1`; `--stats` counts `slot_nonnull`).  A
    `ref.as_non_null` of what its type or the way to it says is no null
    makes no trap: luawasm's of a metatable it has just tested for nil, to
    the type a call takes, and of `self` (`WARMC_NO_NULLTRAP_DROP=1`;
    `--stats` counts `gc_nulltraps`).  With the
    null branches' `cbz` and the constant indices, luawasm's kernels take
    0.99 the time (`awfy_queens` 0.96, `awfy_richards` 0.97).
  - An array access needs no bounds check where its index is proved in
    `[0, length)` without an unsigned compare against the length: no array
    is 2^31 elements long or longer (the runtime refuses one), so a signed
    `i < a.length` -- Java's and Kotlin's -- is enough once `i` cannot be
    negative, which a loop counting up from 0 gives where no way round
    wraps.  The prover (`opt.c` `rp_inbounds`) takes the facts of the
    branches over the access, the accesses made on the way and every
    allocation's length, and the shape of the index: sums with constants,
    masks, remainders, shifts, wraps of an i64, selects, and block params
    on every way in, round a loop assuming what it proves.  A loop counting
    down to `i >= 0`, `a[i - 1]` past `i >= 1`, `a[i + 1]` past
    `i < n - 1`, `h & (n - 1)` once `n != 0`, `h % n`, a do-while's
    `i != last` and a sieve's `i <= n` into an array of `n + 1` lose their
    checks: of the accesses that kept one, a quarter in `ktbench` (5549 to
    4107) and a fifth in `javabench` (13021 to 10117) no longer do
    (`WARMC_NO_BCE_RANGE=1` turns it off; `--stats` counts `bce_ranges`).
    An unsigned compare with a constant is a lower bound where the value is
    not negative, so reads of items 0 to 3 past `n >u 3` need no check
    either (luawasm's `n > 3` ahead of its reads of items 0 to 2).
    A fact on `i + c` is one on `i`, unsigned ones too, so `i + 4 <=u n`
    and `i + 3 <u n` put `a[i]` .. `a[i + 3]` in bounds
    (`WARMC_NO_BCE_UBASE=1`); and of two multiples of `2^s` the lesser is
    at least `2^s` below the other, so `i <u n & -4`, of an `i` that counts
    up by 4 from 0, does too -- a value is such a multiple by its known
    bits, its shape, and round a loop by what every way in hands it
    (`rp_aligned`, `WARMC_NO_BCE_ALIGN=1`).
  - A run of reads of one array at `base + c`, with nothing between them
    that writes, calls or traps otherwise than they would, keeps the checks
    of its greatest and least alone: those two are read first, and the
    others are in bounds by what they leave known -- the least's check
    goes too where `base` cannot be negative.  A read has no effect but
    its trap, which then comes a few reads earlier, the same trap
    (`opt.c` `gc_smear`, `WARMC_NO_BCE_SMEAR=1`; `--stats` counts
    `bce_smeared`).  A store between reads ends a run, as the store must
    be made before a later read traps.  `WARMC_BCE_REPORT=1` lists, on
    stderr, every array access whose check is left, by function, loop depth
    and the shape of its index and array.
  - A check no proof removes compares with its array's length where that is
    known without a load at the check (`opt.c` `pass_bound_lens`,
    `WARMC_NO_BOUND_LENS=1`; `--stats` counts `bound_lens` and
    `bound_lens_hoisted`): a constant, as the compare's immediate, for an
    array of the length its allocation or an immutable global's initialiser
    says (Kotlin's pool of string literals); an `array.len` made over the
    access; or, of an array not null that the loops around the access do
    not change, one `array.len` in the block over it in the fewest loops, a
    register through them -- javabench/enumvm's interpreter, `op[pc]`,
    `a[pc]` and `r[a[pc]]` of an `r` of 8, 5% fewer cycles.
  - An access at a constant index takes the element's offset, its array's
    header and the elements before it, as its load's or store's immediate
    -- AArch64's scaled 12 bits, x86-64's 32 -- and a bounds check compares
    the length with the index, `cmp len, #k` and a `b.ls` to the trap,
    where the index made in a register and an add of it took two more:
    luawasm's reads of its table of globals (`WARMC_NO_ARR_KIDX=1`).
  - A loop whose counter, stepping up from `start`, is tested `i + c0 < m`
    (or `<=`, signed or unsigned, at its top or its end) against an `m`
    the loop does not change, and that reads or writes arrays the loop
    does not change at `i + c`, is copied (`opt.c` `pass_bce_version`):
    tests ahead of it -- each array no null, `m <= len - (cmax - c0)`,
    `start + cmin >= 0`, and start passing the test of one at the end --
    enter the copy, whose accesses the ranges then prove, and where one
    fails the original, which keeps its checks and traps where it would
    have, marked cold and not unrolled.  A counter stepping down, tested
    `i + c0 >= m` (or `>`), is copied behind `start + cmax < len` and
    `m >= c0 - cmin` (one less for `>`), the second left out where `m` is a
    constant that says it -- Java's `for (i = n - 1; i >= 0; i--)`.  Java's
    and Kotlin's `for (i = 0; i < count; i++) dst[i] = src[i]`, whose
    `count` is a field no length is known to bound, and luawasm's i64 counters indexing at
    their wrap: a signed compare of a widening that keeps its value -- a
    sign extension, a zero extension of what is not negative -- says the
    same of what it widens (`rp_unext`, `WARMC_NO_BCE_UNEXT=1`).  A counter
    that each way round steps up by a constant or not at all, through the
    loop's arms, is one too where it is tested at the loop's top
    (`bv_mono`, `WARMC_NO_BV_MONO=1`), and a loop of several counters is
    copied once, behind every counter's tests -- Java's merge,
    `while (i < mid && j < hi)`.  An array the loop reads anew each time
    round that is an immutable field of an object the loop does not change
    -- a Java array's data, read past the loop's tests, which its object's
    null check keeps LICM from taking out -- is read once ahead of the
    tests, past a test of the object's null.  An access at the counter plus
    a value the loop does not change, or at a second counter that steps
    with it -- `StringBuilder.insert`'s `value[i + n] = value[i]`, a copy's
    `dst[k++] = src[i++]` -- loses its check in the copy by the counter's
    range, which tests ahead put in bounds in 64 bits: the least index not
    negative, the greatest below the length, the counter's last step not
    past 2^31 - 1 (an i32 counter stepping up, tested `i < m` or `i <= m`;
    `WARMC_NO_BV_SYM=1`; `--stats` counts `bce_version_sym`).  A loop inside
    a copy is versioned in turn, but not one inside the cold original --
    the columns' loop in the rows' copy of a matrix multiply
    (javabench/matrix, 0.79 the cycles).  Of loops of at most 400
    instructions with no landing pad, at most 16 a function, at `-O2`
    (`WARMC_NO_BCE_VERSION=1` copies none; `WARMC_BV_DEBUG=1` says why a
    loop is left; `--stats` counts `bce_versioned`): javabench's accesses
    with a check go from 9860 to 5848, 1051 loops copied.
  - Objects, and arrays of a constant length, are bumped inline from the
    program's allocation buffer, zeroed when their page was opened; on
    AArch64 so are arrays of a computed length.
- **Exceptions.** They are unwound by walking warmc's own compact unwind
  tables, with no DWARF and no libunwind. The collector walks the same
  tables for its roots, and nothing else does: a program's only module with
  no tag, no type of the collector's and no continuation type has none.
- **Stack switching** (`rt/cont.inc`). A continuation is a chain of fibers,
  each with a stack of its own (1 MiB, `WARMC_CONT_STACK_KB`, mapped with
  a guard and kept in a pool of 64 once its fiber ends); what wasm holds is
  a handle on the collector's heap naming the chain, which a `resume`,
  `switch` or `cont.bind` empties, so that a second use traps. Each
  instruction is a call of the runtime with its operands in an area of the
  caller's frame: it keeps the frame's callee-saved registers, stack pointer
  and return address, as an allocation does, and a switch leaves the fiber
  waiting with nothing of the runtime's on its stack -- the runtime writes
  what the other fiber is given into that one's area and jumps to where its
  compiled code waits. A suspension's handler is looked for on the resumes
  above it in the same call into wasm, never past a host function. A handle
  comes from the program's allocation buffer when it has room. The
  collector walks a suspended chain's frames when it marks its handle, and
  frees a chain nothing reached at the mark's end; the program heals a
  chain's references as it takes it up, for the cycle it missed, and
  counts each stack it makes towards the next cycle. An exception a fiber
  does not catch goes on from the resume in its parent; one thrown into a
  suspended continuation is unwound from where it waits; a trap ends the
  fibers up to the call that catches it. The instances' stack limit is the
  running fiber's, and on Windows so are the thread's stack bounds in its
  TEB.
- **Data segments.** A memory the module defines, whose every active segment
  has a constant offset that fits its initial size, gets the image those
  segments make of it, compressed at compile time (`src/datapack.c`, LZ77 in
  LZ4's tokens, a run of zeros skipped) and decoded into the new memory as
  it is instantiated (`rt/lzunpack.inc`). Any other memory's active segments
  are each its own bytes, applied in order; only the passive segments the
  code reads are kept by index, for `memory.init` and `array.new_data`. A Go
  `net/http` server's 90688 segments, 2.5 MB of bytes and 1.45 MB of their
  descriptors, are a 1.1 MB image, which takes 0.3 ms more to start.
- **Function references.** Each function's is eight bytes in the module's
  descriptor -- where its code is in the module's text, and which of the
  types its functions have it is -- made into the instance's at
  instantiation; an element segment's item that is a plain `ref.func` is the
  function's index in its entry.

---

## Performance

`test/baseline.json` records warmc against two references on the author's
Apple silicon machine: wasmtime 50.0.0 running the same wasm, and the same
source compiled natively. warmc runs at `-O2`. Each figure is the geometric
mean of warmc's time divided by the reference's, so below 1 means warmc is
faster. Each program's empty-program time is subtracted first, so the ratios
compare steady-state code rather than start-up or compile time. All three
are timed interleaved, round by round, each kernel's figure the best of five
rounds (`make bench-record`); `make bench-record-warmc` re-times warmc's
column alone, best of seven, against the recorded wasmtime and native times,
as the `stdgo` row is. The `-O3` columns are each kernel's recorded ratio times its `-O3`
time over its `-O2` time, the two timed interleaved, warmc alone, each the
best of five rounds (`make bench-record-o3`), so that they differ from the
`-O2` columns by what `-O3` changes and not by how either was timed.

The wasm comes from each language's usual producer: TinyGo 0.43 at
`-opt=2`, Go 1.27.3, rustc nightly 1.101 at `opt-level=3` with LTO, Zig 0.17
`ReleaseFast`, AssemblyScript 0.28.20 at `-O3`, Kotlin 2.4.21, TeaVM 0.16.0
at its `FULL` level, wasi-sdk 34 (clang 23.1) at `-O3`, and GHC 9.14 at
`-O2`. Only the Zig and AssemblyScript
corpora are built with wasm SIMD; the Haskell modules carry some too, in the
runtime system, libc and gmp that GHC's wasm toolchain ships prebuilt. The
native builds use the same language's own
compiler at `-O2`, or its nearest equivalent: clang 23.1 `-O2`, rustc
`opt-level=2`, Zig `ReleaseFast`, TinyGo `-opt=2`, `go build`, GHC `-O2`
(with `-with-rtsopts=-V0`, see below), and for Java the same classes run by
Temurin 25.0.5's JVM (see below).
AssemblyScript and Kotlin/Wasm have no native compiler to compare with, and
the native columns cover 42 of `vecbench`'s kernels and 27 of `hsbench`'s
(see below).

| Corpus | Source language | Kernels | warmc / wasmtime | Range | `-O3` / wasmtime | warmc / native | Range | `-O3` / native | Median peak RSS, MiB (warmc / wasmtime / native) |
|---|---|---:|---:|---|---:|---:|---|---:|---|
| `gobench` | TinyGo | 39 | 0.59 | 0.06 – 1.01 | 0.59 | 0.88 | 0.13 – 3.09 | 0.87 | 2.0 / 8.9 / 1.9 |
| `stdgo` | Go | 49 | 0.53 | 0.03 – 1.12 | 0.53 | 1.44 | 0.08 – 9.45 | 1.44 | 7.3 / 27.4 / 4.7 |
| `vecbench` | TinyGo (vectorisable loops) | 43 | 0.18 | 0.03 – 0.96 | 0.18 | 0.72 | 0.11 – 1.19 | 0.71 | 2.0 / 8.9 / 1.9 |
| `asbench` | AssemblyScript | 37 | 0.59 | 0.16 – 0.98 | 0.58 | – | – | – | 1.9 / 8.7 / – |
| `rsbench` | Rust | 39 | 0.63 | 0.13 – 1.00 | 0.61 | 1.04 | 0.63 – 2.64 | 1.02 | 2.0 / 9.1 / 1.9 |
| `zigbench` | Zig | 22 | 0.72 | 0.17 – 1.00 | 0.72 | 0.97 | 0.21 – 1.77 | 0.97 | 2.0 / 8.8 / 1.9 |
| `ktbench` | Kotlin (Wasm GC) | 25 | 0.10 | 0.004 – 0.72 | 0.11 | – | – | – | 3.5 / 21.0 / – |
| `cbench` | C | 27 | 0.75 | 0.26 – 1.01 | 0.73 | 1.03 | 0.008 – 4.29 | 1.00 | 2.0 / 9.0 / 1.8 |
| `cppbench` | C++ | 26 | 0.69 | 0.22 – 1.04 | 0.69 | 0.90 | 0.03 – 1.58 | 0.89 | 2.4 / 9.5 / 2.1 |
| `hsbench` | Haskell | 28 | 0.44 | 0.20 – 0.97 | 0.44 | 1.32 | 0.61 – 6.42 | 1.32 | 10.1 / 32.4 / 12.8 |
| `javabench` | Java (TeaVM, Wasm GC) | 29 | 0.42 | 0.02 – 1.01 | 0.42 | 1.01 | 0.26 – 9.40 | 1.01 | 8.3 / 10.2 / 58.8 |

### Against wasmtime

Over all 364 kernels, warmc's code takes **0.45×** wasmtime's time, and
0.44× without `stdgo`. Seven kernels are slower than wasmtime. Five of them
are within 1.5%, inside the spread between runs: `gobench/strswitch` (1.01),
`cbench/malloc` (1.01), `javabench/alloc` (1.01), `cppbench/bitset` (1.004)
and `zigbench/optional` (1.001). The other two:

| Kernel | warmc / wasmtime | What is known |
|---|---:|---|
| `stdgo/memcpy` | 1.12 | the platform's memmove under both engines, whose ratio spreads by more than 10% between runs |
| `cppbench/algorithms` | 1.04 | code placement: the same instructions laid out with no loop header aligned run 6% faster, below wasmtime |

TinyGo's `-opt=2` unrolls loops that its size-first default leaves alone,
which hides them from some of warmc's loop passes. LLVM's unrolled byte search
is vectorised as the rolled one is (`vecbench/search`, 0.40×), and a
callee whose loop LLVM unrolled into several calls through a closure is
inlined where the closure is a constant, so the calls inline too
(`gobench/closures`, 0.15×). A loop LLVM unrolled by three, whose stride
neither divides a vector nor is a whole number of them, is unrolled again
until it spans three vectors and vectorised: `vecbench/neighbour` runs at
0.21×, and `cbench/matmul`, whose inner loop is the same shape in `f64`, at
0.42×.

`stdgo` is Go built by Go's own compiler, which is not LLVM. It compiles
every function to a loop around a `br_table` over the function's resume
points, so that a goroutine switch can unwind the wasm stack and re-enter the
function where it left off, and it sends each jump inside the function -- a
loop's back edge among them -- through that dispatch with a constant index.
warmc threads those jumps to their targets (`thread`), gives the dispatch a
cold copy of the loops it can enter in the middle so that the originals have
one way in again (`nodesplit`), and passes Go's stack pointer to each
function and back in registers instead of through its global, a store and a
load on the path of every call (`go-sp`), which takes 11% off `stdgo`'s
cycles. With the loops back, the vectoriser takes Go's
64-bit address arithmetic too: `stdgo/strsum` runs at 0.03× and `stdgo/sum`
at 0.04×.

### Against other engines

`test/baseline.json` also records three engines beside wasmtime, each in its
ahead-of-time mode: WAMR 2.4.5 (`wamrc`), WasmEdge 0.18.1
(`wasmedge compile`) and Wasmer 7.5.0 (`wasmer compile --llvm`), which all
compile with LLVM. Each compiles a kernel's module once with its own
compiler, at its own defaults as wasmtime runs at its, and what is timed is
the engine loading and running what it made, less its time for the corpus's
empty program. `make engines` fetches the three; `make bench-record-engines`
times them with warmc, interleaved, and records each engine's time as its
ratio to warmc's in that run says of the recorded warmc time, so that the
columns differ by what the engines do and not by when each was timed. An
engine times the kernels it compiles and that print under it what warmc's
program prints: WAMR's compiler loads no module with an exception tag --
C++ with exceptions, `setjmp`, Kotlin, Java -- and Wasmer none with a GC
type. A ratio is taken from an engine's time of 5 ms or more, as from a
native one.

| Corpus | Kernels | warmc / WAMR | Kernels it runs | Range | warmc / WasmEdge | Kernels it runs | Range | warmc / Wasmer | Kernels it runs | Range |
|---|---:|---:|---:|---|---:|---:|---|---:|---:|---|
| `gobench` | 39 | 0.53 | 39 | 0.05 – 1.09 | 0.55 | 39 | 0.05 – 1.06 | 0.56 | 39 | 0.03 – 1.08 |
| `stdgo` | 49 | 0.47 | 49 | 0.07 – 1.07 | 0.51 | 49 | 0.12 – 0.98 | 0.49 | 49 | 0.04 – 0.98 |
| `vecbench` | 43 | 0.18 | 43 | 0.008 – 1.01 | 0.19 | 43 | 0.007 – 1.04 | 0.17 | 43 | 0.02 – 1.03 |
| `asbench` | 37 | 0.42 | 37 | 0.06 – 1.15 | 0.46 | 37 | 0.05 – 0.97 | 0.70 | 37 | 0.13 – 1.06 |
| `rsbench` | 39 | 0.72 | 39 | 0.29 – 1.07 | 0.69 | 39 | 0.16 – 1.03 | 0.69 | 39 | 0.16 – 1.08 |
| `zigbench` | 22 | 0.78 | 22 | 0.21 – 1.14 | 0.70 | 22 | 0.09 – 1.08 | 0.65 | 22 | 0.07 – 1.00 |
| `ktbench` | 25 | – | 0 | – | 0.05 | 24 | 0.001 – 0.96 | – | 0 | – |
| `cbench` | 27 | 0.82 | 26 | 0.31 – 1.19 | 0.85 | 27 | 0.48 – 1.17 | 0.66 | 27 | 0.003 – 1.03 |
| `cppbench` | 26 | 0.98 | 1 | 0.98 – 0.98 | 0.86 | 26 | 0.40 – 1.21 | 0.72 | 26 | 0.002 – 1.20 |
| `hsbench` | 28 | 0.52 | 28 | 0.31 – 1.07 | 0.45 | 28 | 0.25 – 1.03 | 0.59 | 28 | 0.35 – 1.05 |
| `javabench` | 29 | – | 0 | – | 0.13 | 29 | 0.03 – 1.07 | – | 0 | – |

Over the kernels each one runs, warmc's code takes **0.48×** WAMR's time
(284 kernels), **0.39×** WasmEdge's (363 of its 364, one being under 5 ms)
and **0.51×** Wasmer's (310); over the 284 that all three run, 0.48×, 0.49×
and 0.51×, and 0.44× wasmtime's.
Its median peak resident set is 2.2 MiB, where wasmtime's is 9.2, WAMR's
18.3, WasmEdge's 23.9 and Wasmer's 36.5. wasmtime's own ahead-of-time mode
(`wasmtime compile`, then `wasmtime run --allow-precompiled`) runs the code
its default run makes and keeps in its cache: timed side by side in one
interleaved run over the 364 kernels, warmc took 0.391× the time of the one
and 0.394× of the other.

warmc is slower than WAMR on 25 kernels, 3 of them by more than 10%; slower
than WasmEdge on 27, 4 by more than 10%; slower than Wasmer on 18, 2 by more
than 10%. Those slower than one of the three by 9% or more:

| Kernel | warmc / WAMR | warmc / WasmEdge | warmc / Wasmer | |
|---|---:|---:|---:|---|
| `ktbench/sum` | – | – | – | a sum of the loop's counter, 200 million times: WasmEdge's run takes the empty program's time and half a millisecond, warmc's vector loop 21 ms. Under 5 ms, so it is in no ratio above |
| `cppbench/coroutine` | – | 1.21 | 1.20 | one program, two times: a run takes 139M cycles or 167M, and the recorded time is nearer the second |
| `cbench/strings` | 1.19 | 1.11 | 0.90 | |
| `cbench/setjmp` | – | 1.17 | 0.003 | `longjmp` as a throw of the exception-handling proposal |
| `asbench/switchtab` | 1.15 | 0.89 | 0.85 | |
| `zigbench/dfa` | 1.14 | 0.94 | 0.94 | |
| `cppbench/bitset` | – | 1.00 | 1.13 | |
| `cbench/lexer` | 0.99 | 1.12 | 0.90 | |
| `gobench/recurse` | 1.09 | 0.73 | 0.89 | |

Three things about running these engines, each of which gave a wrong figure
before it was known (`test/gobench.py` has them): WasmEdge runs its
interpreter unless told `--run-mode aot`, the compiled code beside the
module or not, a hundred times the time; WAMR's compiler has to be told
that `x18` is the platform's on macOS (`+reserve-x18`), or its code hangs
or sums wrong; and an engine's stack for compiled code is a fraction of a
thread's, so each is given 8 MiB. WAMR publishes no arm64 macOS binaries:
its runtime is built from the release's source, and its compiler is the
x86-64 release, which compiles for any target, run under Rosetta.

### Against native code

Over the 300 kernels with a native ratio, warmc's code takes **1.02×** the
native time (median 1.05), and 0.99× without Haskell. wasmtime's code takes
2.08× the native time on the same kernels. 119 kernels run faster under warmc
than natively, and another 50 are within 10% of the native build.

The native builds start ahead of the wasm in a few ways that have nothing to
do with warmc's compiler:
- **SIMD.** LLVM's native auto-vectoriser uses NEON, while the TinyGo, C, C++
  and Rust corpora are built without wasm SIMD. The vector code they get is
  what warmc's own vectoriser makes of scalar loops. It takes saturating
  arithmetic, high-half multiplies, byte reversals and int/float conversions,
  and runs several copies of a loop's body per iteration with an accumulator
  each: `satadd`, `mulhi16` and `bswap` run at 0.66×, 0.75× and 0.92×
  native, and `vecbench/neighbour`, a loop LLVM unrolled by three, at 0.98×.
  `vecbench/rgbgrey` reads pixels three bytes apart, loads them with one
  `ld3` and computes in 16-bit lanes as the native build does, at 1.00×.
- **Hand-written assembly.** `stdgo/sha256` is 9× because native Go computes
  SHA-256 with the ARMv8 SHA-256 instructions, where the wasm build runs the
  portable Go code.
- **The producer's wasm back end.** Go's wasm port keeps nearly everything
  64-bit and dispatches through resume points (see above). GHC's wasm backend
  returns every function to a trampoline in the runtime and keeps its virtual
  registers in globals, where its native code generator jumps directly with
  them in machine registers. warmc turns those returns into tail calls and
  passes the three registers the functions use most as arguments
  (`trampoline`), which takes 29% off `hsbench`'s cycles.
- **Java's class library.** The Java native is the JDK's: the same classes
  run by the JVM against its own library, where the wasm carries TeaVM's.
  `javabench/list` runs at 9.4× the JVM's time because TeaVM's `ArrayList`
  has no `removeIf` of its own and takes `Collection`'s, whose
  `iterator.remove()` shifts the rest of the array for each element it
  removes, where the JDK's compacts the array in one pass.

The native build is slower where the platform's own mechanism costs more
than wasm's:
- `cbench/setjmp` runs at 0.008× native: macOS's `setjmp` and `longjmp` save
  and restore the signal mask, a system call each, where wasi-sdk's clang
  lowers them onto wasm exceptions, which warmc unwinds through its own
  tables.
- `cppbench/exceptions` runs at 0.03×: a native C++ throw goes through the
  platform's two-phase unwinder, and warmc unwinds through its own compact
  tables.
- `stdgo/atomics` runs at 0.08×: native Go's atomics are real atomic
  instructions with barriers, while Go on wasm is single-threaded and its
  atomics are plain loads and stores.

45 kernels print a different result natively, though they do the same work.
TinyGo's `int`, Rust's `usize`, C's `long` and Haskell's `Int` are 32 bits on
wasm32 and 64 natively. Native floating-point code is also not always rounded
as wasm's is: clang fuses multiply-adds natively, for one, which warmc does
only with `-ffma` or at `-O3`. Without those 45 kernels the geometric mean
is 1.03×. The Haskell natives are built with `-with-rtsopts=-V0`: without it
the runtime's exit would wait out its 10 ms ticker, which would make the
empty program's time mostly that wait and leave every kernel's native time
10 ms short. The Java natives are Temurin 25.0.5's JVM as it comes, running
the classes javac compiled, and the floor subtracted from them is the JVM
running an empty `main`. What remains of a kernel's time includes the
interpreter and the JIT compiling it, which at the tens of milliseconds a
kernel runs for is part of what the JVM costs. The three kernels where
warmc's code is fastest against it are the three whose JVM peaks at
520–650 MiB resident: `javabench/exn` at 0.26×, `complex` at 0.33× and
`alloc` at 0.35×. 302 kernels have a native build, but two native times are
too short to time reliably, under 5 ms: `vecbench/rowsum` and
`hsbench/fib`, which have no native ratio (their memory figures still
count).

### At `-O3`

At `-O3` warmc's code takes **0.44×** wasmtime's time (0.443) and **1.01×**
the native time, 0.991 of its time at `-O2`, over the same 364 and 300
kernels. The gains are where the passes `-O3` adds have something to do:
- `dead-frames` removes the stores into C frames that nothing reads again:
  `cbench/structval` takes 0.54× its `-O2` time.
- `fma` fuses float multiplies into the adds that read them:
  `vecbench/horner` takes 0.63×, `rsbench/f32ops` 0.66×, `asbench/mathfn`
  0.77×, `asbench/stencil` 0.78×, `javabench/alloc` 0.80× and `cbench/nbody`
  0.84×.
- `acc-tail`, `float-reassoc` and `addr-nowrap`, which these figures
  predate: an accumulating recursion a loop (`ktbench/bintree` takes 0.93×
  its time without it, `asbench/recurse` 0.96×), float reductions in vector
  lanes (`vecbench/f32red` 0.10×, `gobench/dot` 0.28×), and out-params read
  back from the frame forwarded (`rsbench/wide128` 0.76×, `cbench/int128`
  0.81×).

167 of the 364 kernels compile to the same code at both levels, most of
`gobench`, `vecbench`, `rsbench`, `zigbench`, `ktbench` and `javabench`.
Their `-O3` figures differ from `-O2`'s only by the spread between runs:
between 0.93 and 1.11 for single kernels, 1.004 on average. That spread is
all that moves `ktbench` from 0.10 to 0.11 (0.104 and 0.105 unrounded). The
197 kernels whose code changes take 0.981 of their `-O2` time. Three of them came out
more than 3% slower than at `-O2`: timed again, `stdgo/recurse` ran at 0.98
of its `-O2` time and `asbench/utf8enc` at 1.00, and `hsbench/fib` is too
short to time.

Re-run the comparison on your own machine before relying on these numbers:

```sh
python3 test/gobench.py --corpus rsbench --rounds 5     # one corpus, against wasmtime
python3 test/gobench.py --corpus rsbench --native       # and against the native build
make bench-compare                                      # all corpora vs the recorded baseline
make bench-record                                       # re-record it, native column included
make bench-record-warmc                                 # re-time warmc's column alone against it
make bench-record-o3                                    # warmc at -O3 beside -O2, for the -O3 columns
python3 test/gobench.py --corpus rsbench --engines      # and against WAMR, WasmEdge and Wasmer (make engines)
make bench-record-engines                               # record those three's columns beside what is recorded
make bench-ab BASE=origin/main                          # this tree's warmc against BASE's, kernel by kernel (test/ab.py)
make bench-llvm                                         # warmc against wasm2c and clang -O2 on the same wasm (test/llvm_compare.py)
```

`make bench-llvm` sets warmc beside LLVM rather than beside the source's own
native build: each kernel's wasm through WABT's `wasm2c` and `clang -O2`
(SIMDe for its SIMD, `make simde`), so that what it finds is what warmc's
code generation leaves behind, not what the source's compiler put in the
wasm; it lists each kernel warmc takes more than 5% longer on.

### Compiling in the JIT

The JIT's code is the code above; what it adds is the compile, in the
process that runs the module. One harness through `wasm.h`, built against
libwarmc and against wasmtime 50.0.1's library (Cranelift), compiles a
module in a fresh process on the author's 16-core Apple silicon machine:
the best time of several compiles, and the most memory the process took
during its first above what it held before (`phys_footprint`). warmc
compiles at `-O2`, every function to the end; tiered, a module is ready to
run once its `-O0` code is, and its optimised code is in place the column
after.

| Module | warmc | tiered: ready | tiered: optimised | wasmtime | warmc peak | wasmtime peak |
|---|---:|---:|---:|---:|---:|---:|
| Go's `net/http` server | 488 ms | 195 ms | 684 ms | 256 ms | 103 MiB | 266 MiB |
| Go, `text/template` | 285 ms | 117 ms | 403 ms | 144 ms | 91 MiB | 183 MiB |
| Zig, `divmod` | 467 ms | 175 ms | 643 ms | 99 ms | 86 MiB | 478 MiB |
| Haskell, `containers` | 174 ms | 115 ms | 289 ms | 165 ms | 70 MiB | 271 MiB |
| C++, `random` | 92 ms | 14.7 ms | 106 ms | 27 ms | 37 MiB | 61 MiB |
| Kotlin, `extensions` | 65 ms | 16.7 ms | 82 ms | 259 ms | 43 MiB | 235 MiB |
| Rust, `vecops` | 52 ms | 9.3 ms | 61 ms | 11 ms | 22 MiB | 34 MiB |
| C, `mathlib` | 41 ms | 5.6 ms | 47 ms | 6.3 ms | 11 MiB | 16 MiB |

A compile at `-O2` takes more time than Cranelift's on most modules -- its
optimiser runs inlining and cleanup rounds over each function until they
stop finding work, and its jump threading works every small test out for
each way into it -- and less memory on every one, a fifth to a half of
wasmtime's on the large ones: the functions in flight are bounded by their
size (twice the largest, and no less than 16 KB of bodies a worker), and
each compile's working memory comes from a heap of its own that is given
back when it ends. Tiered, warmc is ready to run before wasmtime on all but
`divmod`, a module of a few very large functions.

---

## Testing

```sh
make check          # the full test suite: rows run in parallel, logs in build/checklogs
make smoke          # a few of its rows that reach most of warmc in under 30 CPU-seconds; CI runs it on pushes to main and on pull requests
make check-encoder  # the AArch64 encoder against GNU as, llvm-mc or clang; the x64 one against llvm-mc
make check-spec     # the official WebAssembly testsuite, at -O1, -O2 and -O2 --profile=deterministic
make conformance    # write CONFORMANCE.md: spec results grouped by proposal
make fuzz           # random modules vs wasm-interp (FUZZ_SEED, FUZZ_COUNT)
make check-combos   # the cases, traps and GC tests with every triple of passes turned off and on in all combinations, the language corpora with every pair
make gc-jitter      # GC schedule sweep with randomised collector delays (gc-jitter-full: every mode under every seed)
make check-linux    # run the GC tests, the WASI hosts' sockets, stdio flags, renames and resolver (test/run_wasi_linux.sh, in containers with no network, the renames against the container's own kernel, the resolver against name servers of the test's own), and on a macOS host with tinygo the TinyGo WASI corpus, as real Linux binaries in a pinned Debian (podman/docker arm64; `test/linux_image.sh` pins it)
make check-tools    # fetch the pinned tools make check uses, alone
make check-mutants  # every mutant of the transforms under test/mutants killed by the tests (test/mutate.py)
```

Before its rows, `make check` runs `check-encoder` and, except on Windows,
builds the sanitiser compilers; on Windows it checks that the Win32 offsets
the runtime hard-codes match `windows.h` instead. CI runs the whole of it
nightly. `CHECK_BENCH=0` leaves out the benchmark corpora, as CI does,
`CHECK_SKIP_CASES="vector ..."` the cases it names from the case rows and
the sanitiser's, and `CHECK_TIMING=1` lists each row's wall and CPU time at
the end. A compile's limit, `WARMC_TIMEOUT`, is CPU time: a compile that has
not had that much CPU yet is waiting its turn rather than wedged, and goes on
until it has, or until the clock reaches ten times the limit. The builds and
runs of the embedding examples (`test/run_jit_examples.py`) have theirs the
same way, counted over the command and everything it starts.

`make check` keeps what it can, each thing under exactly what it depends
on. warmc's compiles go to `WARMC_CACHE=build/warmc-cache`.
`test/testcache.py` keeps the suites' own results in `build/testcache`:
- wasmtime's answers, under wasmtime's version, its arguments, the bytes of
  every file they name, and its stdin (`test/shims/wasmtime`, first on
  `make check`'s `PATH`; a run with a preopened directory, a network, or a
  stdin that may not end goes to wasmtime every time);
- a program's output, under the program's bytes, its arguments and its
  settings;
- the corpora's modules, under their sources, the flags and the toolchain's
  version; TeaVM's builds and the JVM's answers, under the Java sources,
  TeaVM's patches, TeaVM itself and the JDK; and `tinygo build`, `go build`
  and `rustc` with an `-o`, under the tool's version, the arguments and the
  sources (`test/shims/buildcache.py`);
- the host objects `test/hostbuild.py` compiles with clang, under clang's
  version, the command, the source, the names in each directory it includes
  from, and the contents of every file the compile read the time before
  (clang's `-MD`);
- what wasm-tools and wabt make of a file for `test/run_wat.py`, under the
  tool's version, its command and the file's bytes;
- a suite's whole result, where none of its programs, its scripts or its
  settings changed since a run that passed;
- and each row's whole answer (`test/row.py`), under warmc and its sanitiser
  builds, the runtimes, the pinned tools, the spec suite's corpus as checked
  out, every file of the tree outside `src/`, the toolchains on `PATH` the
  suites call, and the row's own command and settings: a `make check` with
  nothing changed answers from it, and one after a change to warmc runs
  every row, through the caches above.

After the rows, each cache that is over its size limit is cut to 90% of
it, least recently used first: 20 GB for warmc's (`WARMC_CACHE_MB`) and
2 GB for the suites' (`WARMC_TESTCACHE_MB`). This runs on its own once
`make check` has ended, so no run waits for the deleting. A later run that
reads an entry meanwhile holds all of its files open before using any of
them, so it reads the entry whole or not at all. An entry never changes once
it is in place, so a ledger (`.sizes`) keeps each directory's sizes. A
directory is listed again only when its own time says an entry came or went.

The shims run through wrappers that `make check` writes to `build/shims`,
one for each of these tools that is installed. Each wrapper names python3,
the shim and the tool by absolute path, so a suite that runs wasmtime under
`env -i` still reaches it. `make check` stops at once if wasmtime answers
differently there.

Each suite links its modules into a few programs of several modules, not a
program per test. The suites of many small modules (spec's corpus, the text
front end's fixtures, the mutated components) hand warmc many inputs per
process for `--validate-only`, `--emit-wasm` and `-c`. `WARMC_NO_TESTCACHE=1`
runs everything.

Most of the suite is **differential**. warmc's output is compared with:
- wabt's `wasm-interp`, for the hand-written cases compiled by the JIT
  (`WARMC_JIT=1`, through `build/warmrun`); the testsuite's assertions,
  against what the JIT compiles of each module (`test/spec/jitdriver.c`);
  and wasm-c-api's thirteen examples, against their output, with
  `test/capi/api.c`'s checks of every function `wasm.h` and `warm.h`
  declare (`test/capi/run.py`), and two hundred threads in stores of their
  own at once (`test/capi/stores.c`): every thread inside wasm at the same
  moment, each store's heap collecting beside the others', traps, an
  exception thrown out of wasm, a host function calling into a second store
  and a trap back in the first, WASI arguments per store, stores made and
  deleted while the rest run, one store every thread takes turns in, and
  imports and references of another store refused; and stack switching on
  many threads at once (`test/capi/cont.c`): a generator's continuation kept
  in a global between calls while the store's heap collects, a trap in
  another fiber, a host function on a fiber's stack calling back into the
  store, where a suspension stops at the host, and stores deleted with
  fibers waiting. Tiered, the cases run on the `-O0` code
  alone and on the optimised code entered through the `-O0` entries, and
  programs of every producer run with the tier-up under their frames
  (`test/run_tiers.py`), against the same programs untiered. The cases also
  run with every call of the runtime through a veneer, as code placed out of
  a branch's reach makes them, and `example/jit/`'s hosts, each run as it
  is and with veneers, must print `example/jit/expected.out`
  (`test/run_jit_examples.py`)
- wabt's `wasm-interp`, for the hand-written cases in `test/cases`: at `-O0`,
  `-O1` and `-O2`; with the register allocator and SSA verified; with
  `-fgssa-all`, with `-fdead-frames`, with `-fexact-trap`, and with far
  branches forced; and at nine settings that turn every pair of passes off
  and on in all four combinations, so that each pass is off beside every
  other both on and off (`test/run_combos.py`, which runs the trap and GC
  tests and the C workload at them too). wasmtime runs the cases as a second
  engine.
- wabt's `wasm-interp`, for C, SIMD, control-flow and addressing workloads
  at each level (`test/run_workload.sh`), whose addressing variants must also
  compute what the 32-bit one does
- wasmtime, for WASI preview 1 and 0.2 programs (stdout, stderr, exit code and
  the resulting directory tree), and for linked components (`test/run_clink.py`)
- wasmtime again, for `wasi:sockets` (`test/wasip2/sockets.c`): every call
  in every state of a socket, the addresses, the options, the streams, the
  datagrams, the names, what a program not given the network is told and
  what traps, line for line. Every peer is on the loopback: the program's
  own, and one of the suite's (`test/wasip2/sockpeer.py`) that reads only
  when the program has gone on to wait, to drop the connection or to shut
  it down, for the bytes a write left with the host. On macOS the runs are
  made in a sandbox that has the loopback and nothing else
  (`test/wasip2/loopback.sb`)
- what glibc's resolver does, for the Linux host's own, in a Linux
  container with no network (`test/wasip2/fakedns.sh`, part of `make
  check-linux`): `/etc/hosts` and `/etc/resolv.conf` written line by line,
  and name servers of the test's own (`test/wasip2/fakedns.py`) that answer
  as they should and as they should not, and say afterwards what they were
  asked, over which transport and how often. The row holds the host to
  `test/wasip2/fakedns.expect`; given a wasmtime for Linux and the
  component, the script asks glibc behind it the same and prints the lines
  where the two differ
- wasmtime, for the benchmark corpora in Go, Rust, Zig, AssemblyScript,
  Kotlin, Java, C, C++ and Haskell; four of them also with `-fdead-frames`,
  and four with `-fexact-trap`
- wasmtime, at `-O0`, `-O1`, `-O2` and `-O2 -fdead-frames`, for 332 test
  programs that are not benchmarks: `test/ctests` (C, 36), `cpptests` (C++,
  40), `rstests` (Rust, 34), `gotests` (TinyGo, 36), `stdgotests` (Go, 44),
  `astests` (AssemblyScript, 40), `kttests` (Kotlin, 22), `javatests` (Java,
  22, built with TeaVM's `--strict`), `zigtests` (Zig, 35) and `hstests`
  (Haskell, 23). Each one covers a single language area:
  integer and float edge cases, strings, collections, closures, exceptions,
  generics, the GC and the runtime library. Each prints only results that
  wasm fixes exactly; for example, it prints no arithmetic NaN bits.
- `wasm-tools`, for component, WIT and WAT handling
- wasmtime again, for the TeaVM adapter (`test/run_teavm.py`): modules shaped
  as TeaVM writes them, each host call the adapter defines called and printed,
  the string builtins' traps, the calls it stops at and an exception `main`
  lets out, against what each must print and its exit status; the JVM's
  `StrictMath`, which `test/teavm/FdLibm.java` must match bit for bit; and
  the JVM again for TeaVM's patches, a program for each in `test/teavm/fixes`
  built with the patched TeaVM, with and without `--strict`, each run's
  output the JVM's for the same classes
- clang, for `--native-module` (`test/run_native.py`): C functions
  (`test/native/natives.c`) that answer with where each argument arrived,
  called at every level with up to twenty arguments of each kind, across
  calls that write every caller-saved register, from a tail call, back into
  the module from C, on linear memory at `warmc_memory_base`'s address, and
  through `warmc_call` at an address, of each result type; the arguments
  loaded into C's registers rather than moved there, and the address called
  in the register it is in; and each use of a native import warmc refuses
- the JVM with LWJGL's own natives, GLFW and macOS's OpenGL, for `lwjgl/`
  (`test/run_lwjgl.py`, run by hand -- `make teavm glfw lwjgl` and a display
  first -- and not by `make check`): LWJGL's HelloWorld built; LWJGL's off-heap memory,
  in the program's and in C's, printing what the JVM does; calls through
  `JNI` of C of the program's own, with results narrower than a register,
  arrays of each type, 23 arguments, floating point and callbacks, an
  exception one throws coming out of the call that ran it; `GLCapabilities`
  field for field the same, for a legacy and a 4.1 core context, whether it
  looks up only what macOS's framework exports or everything, and checks of
  each shape folded or left as they must be; and a program that makes a
  window, reports a GLFW error through the error callback, has
  a callback's exception come out of the GLFW call that ran it, and reads
  back pixels cleared to blue, its module calling each GLFW and OpenGL
  function by an import of its own
- the Component Model's reference `definitions.py`, for canonical-ABI layout
  and for what the generated adapter code computes (`test/run_adapter.py`)
- wabt's `wasm-interp` again, for random expressions of the optimiser's folds
  and their near misses (`test/gen_folds.py`): ladders of field swaps, whole,
  rotated, cut short or with a mask, a shift or a step changed; float
  computations of converted integers truncated, saturating or compared with
  a constant; and TinyGo's select tree round a truncation, a bound or its
  NaN test now and then changed
- wabt's `wasm-interp` again, for random data segments (`test/gen_datapack.py`)
  in one or two memories, 32- or 64-bit, laid out as Go's linker lays them
  or at random, overlapping, empty, at the memory's end, across a block of
  the compressed image, some with an offset that is an expression and some
  passive, compiled with the image's blocks 64 bytes long and with no
  compression too; and what the binary keeps of the passive ones
- wabt's `wasm-interp` again, for random modules in Go's shape whose stack
  pointer `go-sp` passes as an argument (`test/gen_gosp.py`), and for small
  ones with one thing each that rules the rewrite out (`test/run_gosp.py`;
  those with imports or subtypes are only compiled, for the rewrite's
  absence)
- `-O0`, which makes no `trampoline` rewrite, and results worked out by
  hand, for small modules in GHC's shape with one thing each that rules the
  rewrite out or needs more of it -- a trampoline run inside another, an
  exception caught after it went through the loop (`test/run_tramp.py`); a
  library whose import runs one inside another (`test/shared/tramp.wat`)
  and a trampoline beside a global imported from another module
  (`test/link/tramp_b.wat`) check the host's part
- results worked out by hand, at `-O0`, `-O1`, `-O2` and `-O3`, for small
  modules each of which some pass once compiled wrong or is to transform
  (`test/run_optcases.py`, `test/cases_opt`); a module also says what
  `--stats` counts for it at each level, and how many of a function's AArch64
  instructions at `-O2` match a pattern, in the whole function, after its
  `ret`, where the blocks emitted after the rest go, or in its loops, from
  where a branch back goes to the branch, for what changes the code
  and not what it computes, and what other flags it is compiled with besides,
  alone, every call checked again (`;; flags:`);
  `test/cases_opt/trunc_exact.wat` is made by `test/gen_fexact.py`,
  `addchain.wat` by `test/gen_addchain.py`, `slp.wat` by `test/gen_slp.py`,
  `vec_iv.wat` by `test/gen_veciv.py`, `arr_bias.wat` by
  `test/gen_arr_bias.py`, `tail_pairs.wat` by `test/gen_tail_pairs.py`,
  `wide_mul.wat` by `test/gen_wide_mul.py`, `sign_bits.wat` by
  `test/gen_sign_bits.py`, `die_tie.wat` by `test/gen_die_tie.py`,
  `way_select.wat` by `test/gen_way_select.py`, `vec_sat.wat`,
  `vec_sat_nofold.wat` and `vec_narrow.wat` by `test/gen_vec_sat.py`,
  `lockstep.wat` and `lockstep_nodce.wat` by `test/gen_lockstep.py`,
  `carried_dep.wat` by `test/gen_carried_dep.py`, `sink_use.wat` by
  `test/gen_sink.py`, `lex_cmp.wat` by `test/gen_lex_cmp.py` and
  `lex_sbc.wat` by `test/gen_lex_sbc.py`, which also say what `--stats`
  counts for each of their functions compiled alone (`--each`)
- mutants of a transform -- a test it makes dropped or loosened, a bound
  moved, an operand swapped -- each of which some test must tell from the
  transform, or the spec names it equivalent and why (`make
  check-mutants`: `test/mutate.py`, one spec per transform in
  `test/mutants`); each mutant builds only warmc, in a worker's own copy of
  `src/` under `build/mut`, and runs the suites its spec names until one
  fails -- of a transform with cases of its own, those modules
  alone (`test/run_optcases.py MODULE ...`)
- exact arithmetic, for every division's magic numbers (`test/magic.py`)
- the module itself, for the custom sections each linked image carries, read
  back from Mach-O, ELF and PE (`test/check_macho.py`, `check_elf.py`,
  `check_pe.py`) and asked for by name from a library (`test/run_customs.py`),
  and for the names its functions' symbols take in Mach-O and ELF

The other rows check what has no second engine to compare with:
- the data image's compressor and decoder on their own
  (`test/datapack_test.c`): every block decoding to what was compressed
  into memory that starts zero, nothing written outside it, streams that
  ask for more than the block or a match from before it trapping; and data
  segments into an imported memory that is not zero (`test/link/dpmem_*`)
- `br_table`'s jump tables past the reach of arm64's halfword entries, of
  70000 entries, against answers worked out by hand (`test/run_bigtable.py`)
- the pools of constant expressions and of root lists: an array of 100,000
  constants made twice kept once, compiled in the CPU time any compile has,
  and the root lists of 80 references sharing their tails, with every
  collection moving every object (`test/run_pools.py`)
- the slower ways kept behind a switch -- the orderings between jump
  threadings made whole, or each by a search of the function, every tail
  of a root list looked up, every gate's skipped work done and compared --
  giving the same object for every module of the cases
  (`test/run_same.py`)
- code inside its 4 KB page: a module of 780 loops and 1,400 small functions,
  some placed as a start and a full body, each placed where the rule,
  worked out again from the compiler's list of them, says, none of them
  over a boundary in the disassembly, where without the rule dozens are;
  and the runtime's functions behind ten programs of as many sizes, each
  where the rule puts it for the branches the disassembly has
  (`test/run_pagefit.py`); the rule by itself on stretches and code made to
  measure, a loop behind each kind of branch at and over a page's edge
  (`test/pagefit_test.c`)
- `WARMC_LISTING`'s offsets: each multiplication it lists, of an exported
  function and of one placed as a start and a full body, is one in the
  object's disassembly at that offset (`test/run_listing.py`)
- the other engines' figures in the baseline, on figures made up for it:
  what a run with them records, what recording them alone moves and what a
  later record of warmc alone keeps (`test/run_benchrec.py`)
- a Go `net/http` server (`test/gohttp`, `test/run_gohttp.py`), built by
  Go's own compiler and run at `-O0`, `-O1` and `-O2` with a listener and a
  directory preopened: many requests on one connection and many connections
  at once, large bodies both ways, clients that go away, a socket's reader
  and stdout's that are slow, while stdin is waited on throughout and the
  pipes' own flags stay as they were. wasmtime has no listener for preview 1
  to compare with.
- the trap tests (`test/cases_traps`), against the trap each export must
  raise, listed in `test/run_traps.sh`, at each level, at `-O3`, with
  `-fexact-trap`, without guard pages, without the register allocator and
  with far branches forced
- what a trap leaves in memory and globals with `-fexact-trap`, read by the
  calls after it on one instance (`test/run_trapstate.py`,
  `test/cases_trapstate`, with `test/link/statedriver.c`), at each level,
  against results worked out by hand. For what Apple's cores cannot show, a
  store left half-made by a fault, it asks `--stats` whether the checks were
  made.
- the GC suite (`test/cases_gc`), whose exports check their own answers, at
  each level, at `-O3`, with `-fexact-trap`, without the register
  allocator, without each of several passes, in every collector mode (`run_gc_modes.sh`) and with the
  collector thread under load, and where a page of one granule goes in a
  heap laid out by hand (`run_gcthread.sh`); relaxed SIMD and `-ffma`
  (`test/cases_relaxed`, `cases_fma`) check their own answers too
- stack switching beyond the proposal's tests (`test/run_cont.sh`, at every
  level): references in suspended frames, bound to a continuation and on
  their way through a suspension across collections -- under every
  collector test mode -- fibers dropped and freed, exceptions into, out of
  and through fibers, every trap, a fiber's own stack running out, a chain
  of a hundred fibers, `switch`, and twenty-two arguments and eighteen
  results through every way a value goes; its runtime's rules are
  mutation-tested (`test/mutants/cont.py`)
- what a cgroup v2 hierarchy limits the process to, in trees laid out by
  hand -- nested limits, a mount whose root is the process's cgroup, an
  escaped mount point, cgroup v1 alone, limits of "max" -- for the
  compiler's processors and, in a Linux container, a program's heap, and
  with a container's real `--cpus` and `--memory` (`test/run_limits.sh`)
- that every spelling of an `-O` level compiles to the same bytes
  (`test/run_levels.sh`) and the thread count never reaches the output
  (`test/run_jobs.sh`)
- linking, shared libraries, register pressure, rejected modules, binary
  cases, calls between two instances with memories of their own by each
  route one takes into the other -- an import, a table, a reference, each
  also as a tail call -- with stack arguments, more results than registers
  and exceptions caught across them (`test/link/pin_a.wat`, `pin_b.wat`),
  another module's object cast in a module it reached each way a
  reference can cross a boundary (`test/gen_link_seal.py`), which `sealed`
  must not take the module for, a global of the class-initializer pattern
  the embedder sets (`test/link/once_x.wat`), which `once` must not take
  for one, function symbols named from the name section (`test/run_names.py`),
  the WAT assembler against other assemblers (`test/run_wat.py`), and
  a module without GC references compiling to the same bytes with and
  without load barriers (`test/run_nobar.sh`)
- the compiler under AddressSanitizer and ThreadSanitizer (`run_asan.sh`,
  `run_tsan.sh`)
- the Linux host's resolver under AddressSanitizer, built for the machine
  the tests run on and put before files, a clock and name servers made up
  for it (`test/dns_test.c`, `test/run_dns.py`): every answer of a list cut
  at every length, bytes changed at random, and what no real server shows --
  the longest wait, a server that is not there, a name longer than a
  question holds. No read past an answer's end, nothing left open or not
  freed, no question that is none

Five phases run last, each alone, because they need a quiet machine or would
load it for the others: the collector's pause check; the Go- and GHC-shaped
rewrites' modules and random programs on a 64-bit memory past 4 GiB
(`test/gen_mem64.py`, against `-O0` and wasmtime), with the Mach-O row; the
corpora with `-fexact-trap`; the official testsuite at the levels
`make check-spec` runs; and the pass combinations.

`test/run_shared.sh` builds a shared library and calls it from C, C++,
Python's `ctypes` and Java's foreign function API. The Java part needs Java 22
or newer, and skips itself otherwise.

Tools outside `make check`: `test/smith.py` (wasm-smith's modules against
wasmtime), `test/gen_gosp.py --seed N --count N` (more Go-shaped modules),
`test/refbytes.py` (objects byte for byte against a recorded manifest),
`test/bench.py` (warmc across levels and passes), `test/engines.py` (warmc
against other wasm engines), `test/sizes.py` (output sizes) and
`test/scale.py` (whether compile time grows linearly).

Requirements:
- `make check` needs `python3` (3.10 or later: the canonical ABI rows run the
  specification's own Python, which needs it, and fail on an older one),
  `perl` and wabt (`wat2wasm`, `wasm-interp`). It also needs clang's `wasm32`
  target with `wasm-ld`.
- Five dependencies are pinned in the Makefile and cached under `build/`:
  `wasm-tools` (built with `cargo` by `make wasm-tools`), the spec testsuite
  (`make testsuite`), wasi-sdk, the clang and sysroot the C and C++ corpora
  and the WASI 0.2 row's C cases are built with (`make wasi-sdk`), TeaVM,
  the compiler and class library
  the Java corpora are built with (`make teavm`, which needs a JDK, and
  applies `test/teavm/patches`), and the Kotlin/Wasm stdlib of the Kotlin the
  corpora are built with (`make kotlin-stdlib`, which refuses a `kotlinc` of
  another version). Every file the Makefile downloads goes through
  `test/fetch.sh`, which checks it against the SHA-256 `test/fetch.sha256`
  records for its URL, and each cached copy is stamped with its version, so
  bumping a pin fetches it again. `make check` brings all five up to date by
  itself, and `make check-spec` the testsuite. A sixth, Temurin, the JDK the
  Java corpus's native column runs (`make temurin`; Temurin 27 has no build
  for x64 macOS), only `make bench-record` fetches, and the other engines
  the benchmarks are timed against -- WasmEdge, Wasmer and WAMR, for arm64
  macOS, WAMR's runtime built with `cmake` and its compiler run under
  Rosetta -- only `make engines` and `make bench-record-engines`. The canonical ABI rows
  fetch the component model's reference implementation at a pinned commit,
  checked against its SHA-256, and skip themselves only without a network.
- Rows that need wasmtime, TinyGo, Go, Rust (`wasm32-wasip1` / `wasm32-wasip2`),
  Zig, `asc`, `kotlinc-wasm`, `wasm32-wasi-ghc` or a JDK (`javac` 21 or later,
  for the Java corpora) skip themselves when the tool is missing. GHC's wasm backend is not fetched by the Makefile: install it
  with ghc-wasm-meta's `bootstrap.sh` (the `hsbench` corpus is recorded with
  `FLAVOUR=9.14`), which puts it in `~/.ghc-wasm`, where `test/gobench.py`
  finds it without `~/.ghc-wasm/env` being sourced.

---

## Repository layout

```
src/            the compiler
  main.c          command line
  util.c          allocation, diagnostics, byte buffers, object symbol tables, the worker pool and the environment
  *.h             warmc.h (the module and object model) and each part's interface
  parse.c validate.c wat.c opcodes.c      front end
  component.c canon.c clink.c wit.c witgen.c   Component Model and WIT
  ir.c ir_build.c opt.c inline.c          SSA IR and optimiser
  tramp.c                                 a GHC-style trampoline rewritten as tail calls
  gosp.c                                  Go's stack pointer passed as an argument
  isel*.c isel_*.inc regalloc.inc         instruction selection and register allocation
  a64.c x64.c                             machine-code encoders
  codegen.c compile.c module_data.c       per-function emission, parallel driver, module descriptor
  limits.c                                the processors the process may use: affinity, a cgroup's quota
  elf.c macho.c coff.c pe.c link.c        object writers and linker
  shlib.c                                 --shared: the C entry points, header and .def
  jit.c capi.c                            the JIT: compiling and placing a module, and the C API over it
  warmrun.c                               a module run through the JIT
include/        wasm.h (the WebAssembly C API) and warm.h (libwarmc's additions)
rt/             the runtime linked into every program and shared library
  rt.c            instantiation, traps, GC, exceptions, CLI harness
  store.h                                 a store: what the runtime keeps for the instances that run together
  cgroup.inc                              the CPU and memory limits a cgroup v2 hierarchy sets, for the runtime and the compiler
  start.S start_x64.S                     entry, invoke, throw and GC trampolines
  lib.c                                   a shared library's face: the C calls, its lock and its traps
  hook.c gcthook.c                        defaults that a driver, or the GC thread tests, replace
  jit.c                                   what the JIT's runtime has in place of a program's modules
  gcthtest.c                              the GC thread tests' replacement
  modules.c component.c                   the descriptor tables of a program that is not a component
  wasi.c wasi.wat                         WASI preview 1 host
  wasifs.c wasifs.h                       the filesystem of both WASI hosts
  wasip2.c                                WASI 0.2 host
  wasip2sock.inc wasip2name.inc           its wasi:sockets, and what a name is to them
  wasip2dns.inc                           the resolver of the Linux one
  linuxposix.c                            the WASI hosts' POSIX calls over Linux syscalls
  win.inc winposix.c                      Windows platform layer
  warm_rt.h                               the embedding API
  const_ops.inc                           the constant-expression opcodes, shared with the compiler
test/           test drivers (run_all.sh is make check), cases, benchmark and test corpora, the spec harness (spec/), TeaVM's driver and WASI adapter (teavm/), the suites' cache (testcache.py, row.py) and the caching wasmtime, tinygo, go and rustc make check runs (shims/)
lwjgl/          LWJGL 3 programs through TeaVM and warmc: the platform layer (platform/), the TeaVM transformer (teavm/), the C glue (native/), the build driver and a demo
example/        TinyGo and Kotlin sample programs (source, .wasm and a macOS build), and jit/: hosts of the JIT in ten languages
Makefile        the build, the pinned dependencies and the test targets
.github/        CI: make smoke on pushes to main and on pull requests, make check nightly
```

---

## Limitations

- **x86-64 is supported for Windows only.** Linux and macOS output is AArch64.
- **Native imports are AArch64's alone,** and `lwjgl/` is macOS's alone and
  has LWJGL's core, GLFW and OpenGL bindings alone.
- **No wasm threads.** Shared memories and atomics are rejected. (The
  runtime itself has a collector thread, the JIT runs its stores on several
  threads at once, and a library takes calls from several threads.)
- **No WASI 0.2 on Windows.** On Windows, the preview 1 host has no
  sockets, so `--tcplisten` fails there.
- **WASI 0.2** has no `wasi:http` (see [WASI 0.2 command
  components](#wasi-02-command-components)); a call of a `wasi:*` function
  the host does not have traps.
- **Components** compile only when every import is WASI 0.2 and every
  non-`run` export uses only 32-bit and 64-bit integers. The canonical ABI is
  32-bit only. The async, threading and error-context built-ins are refused,
  as is an adapter between two sides with different string encodings. A
  component cannot be built `--shared`, and component text must be assembled
  with `wasm-tools`.
- **Tables** hold at most 2^20 entries, without a maximum as with one.
- **Memories:** a 32-bit one holds at most 65535 pages, one short of 4 GiB, a
  64-bit one 2^26 pages (4 TiB), or 2^20 (64 GiB) when it declares no maximum.
- **A function's frame** is at most 1 MiB on AArch64 and 128 MiB on x86-64.
- **Tail calls:** a module that makes one is refused if any of its function
  types takes more than 512 bytes of stack arguments -- more than 32
  parameters past the registers on AArch64, or 64 on x86-64 -- as a function
  the host calls has room for no more.
- **Guarded memories:** at most 1024 per process, 4096 in the JIT's (see
  [Embedding compiled modules in C](#embedding-compiled-modules-in-c)).
- **`--system-ld`** does not link Windows output.
- **Windows executables** carry no symbol table, so there the name section's
  names reach only a COFF object (`-c`).
- **Exceptions** do not propagate through host (C) frames.
- **Stack switching:** a suspension finds no handler past a host function's
  frames -- a handler of an outer call into wasm is never taken -- and
  traps, unhandled tag. On Windows a fiber's stack is committed whole when
  it first runs (1 MiB by default, `WARMC_CONT_STACK_KB`), where macOS and
  Linux commit its pages as they are touched, so the system's commit limit
  bounds how many fibers live at once; and a fiber switch is not
  compatible with CET shadow stacks, which warmc's output does not ask for.
- **The collector** does not run while wasm is re-entered from a host call.
- **Instances** of a linked program are never freed, and it holds at most
  4096 of them; the JIT frees an instance once nothing holds it, and holds
  at most 65,536 at a time in a store.
- **The JIT** runs one thread's wasm at a time in a store: a call into a
  store takes that store's lock, so two threads whose host functions call
  into each other's stores at the same moment wait for each other for good,
  as any two locks taken in opposite orders do. A store reaches nothing of
  another's -- an import or a reference of another store's is refused, and
  a GC object made in one is never another's. A tiered module's calls that are running when
  its optimised code arrives stay in the `-O0` code until they return (no
  on-stack replacement), and the library makes one module's optimised code
  at a time, which another compile waits behind.
- **Resource limits** come from a Linux cgroup v2 hierarchy and the
  affinity mask alone: cgroup v1's quotas, a Windows job object's and
  macOS's are not read. A memory limit sizes a GC heap; a linear memory may
  grow past it, until the system stops the process.
- **A shared library** holds one instance. Calls from several threads take
  turns on it, and its imports cannot be rebound once it has been made. It
  imports only functions, each of which C must be able to stand in for; on
  Windows an imported function takes at most three parameters.
