# warmc

**warmc** compiles WebAssembly to native code for Linux, macOS and Windows.
Use `warmc` to build a standalone executable, a shared library or an object
file. To compile and run modules inside your application, use **libwarmc**,
the JIT library.

The command-line tool and the JIT share a C11 compiler and runtime.
warmc has its own WAT assembler, validator, optimiser, code generator and
linker, so it doesn't depend on LLVM libraries. Compiled programs run
without a separate WebAssembly engine.

[Quick start](#quick-start) · [Building](#building) · [Usage](#usage) ·
[JIT](#the-libwarmc-jit) · [C API for compiled modules](#embedding-compiled-modules-in-c) ·
[Shared libraries](#shared-libraries) · [Options](#command-line-reference) ·
[Performance](#performance) · [Testing](#testing) · [Limitations](#limitations)

## Quick start

Install the [build tools](#prerequisites), then build warmc and try the
bundled Kotlin example. Run these commands from the repository root on
an Apple silicon Mac.

```console
$ make -j
$ build/warmc --target macos --rt build/warmrt-macos.a --wasi -o hello example/kotlin/out/hello.wasm
$ ./hello
points = 5, sum = 70
```

**Linux is the default target on every host.** For Linux on AArch64, omit
`--target macos` and use `--rt build/warmrt.a`. For Windows on x86-64, use
`--target windows --rt build/warmrt-windows.a -o hello.exe`.

If you usually build for the same target, set `WARMC_RT` once. This macOS
example compiles a small WASI test that writes `out` to stdout and `err` to
stderr. The TinyGo example needs `--dir=.` to write `helloworld.txt` in the
current directory.

```sh
export WARMC_RT="$PWD/build/warmrt-macos.a"
build/warmc --target macos --wasi -o hello-wasi test/wasi/hello.wat
./hello-wasi

build/warmc --target macos --wasi -o tinygo-hello example/tinygo/main.wasm
./tinygo-hello --dir=.
```

To try the same programs with the JIT, build `warmrun`. It compiles each
module in memory for the current machine.

```sh
make jit
build/warmrun test/wasi/hello.wat
build/warmrun --dir=. example/tinygo/main.wasm
build/warmrun --tiered example/kotlin/out/hello.wasm    # Start at -O0 and optimise in the background
```

## Features

- **Cross-compilation.** Each supported host can build for all three targets.
  The built-in linker reads archives and ELF, Mach-O and COFF objects,
  removes unused sections and resolves Windows DLL imports without an SDK.
- **[WebAssembly 3.0](#webassembly-feature-support).** Both modes support
  Wasm GC, SIMD and relaxed SIMD, exceptions, tail calls, memory64 and
  multiple memories. Stack switching and compact imports are also enabled
  by default.
- **[WASI preview 1](#wasi-preview-1-programs)** runs on all three targets.
  Linux and macOS also support [WASI 0.2 command components](#wasi-02-command-components).
  You choose which directories, environment variables and sockets each
  program can access.
- **Embedding.** [libwarmc](#the-libwarmc-jit) implements the WebAssembly C
  API, with optional tiered compilation and independent stores for parallel
  execution. [Shared libraries](#shared-libraries) expose numeric exports as
  C functions and come with a generated header.
- **[Optimisation](#optimisation).** The compiler inlines calls, vectorises
  loops and eliminates redundant bounds checks and allocations. It compiles
  functions in parallel and lays them out in a fixed order.
- **[Runtime](#how-it-works).** A concurrent, compacting garbage collector
  manages Wasm GC objects. The runtime also handles exceptions, memory
  traps, stack overflow and continuations.

## Building

### Prerequisites

You'll need GNU Make, a recent Clang with the AArch64 and X86 backends,
and `llvm-ar`. Linux also needs `lld` for ThinLTO. MSYS2's CLANG64 toolchain
uses `lld` by default.

On macOS, Xcode lacks `llvm-ar`. If you use Homebrew's LLVM, add its tools
to your path before building.

```sh
export PATH="$(brew --prefix llvm)/bin:$PATH"
```

CI builds and tests warmc on Apple silicon, Linux on AArch64 and Windows
on x86-64 under MSYS2 CLANG64. You can also cross-compile from x86-64 Linux
and run AArch64 tests under `qemu-aarch64`. Intel Macs are unsupported.

### Build

```sh
make -j        # Compiler, runtime archives and self-tests
make jit       # Optional JIT library and warmrun
```

The Makefile targets the Apple M4 on macOS and x86-64-v3 on Windows.
Use `make HOST_TUNE=` to build the compiler for an older CPU. Windows
**output** still requires x86-64-v3. Set `CC` and `XCC` to choose Clang for
the host and target builds.

| Files in `build/` | Purpose |
|---|---|
| `warmc` | Command-line compiler |
| `warmrt.a`, `warmrt-macos.a`, `warmrt-windows.a` | Linux, macOS and Windows runtimes |
| `warmwasi.a`, `warmwasi-macos.a`, `warmwasi-windows.a` | WASI preview 1 hosts |
| `warmwasip2.a`, `warmwasip2-macos.a` | WASI 0.2 hosts |
| `warmgcth*.a` | Runtimes with GC thread tests |
| `a64_test`, `datapack_test`, `pagefit_test` | Encoder, compression and code layout tests |
| `libwarmc.dylib`, `libwarmc.so` or `libwarmc.dll` | JIT library for the build host. Windows also gets `libwarmc.dll.a`. |
| `warmrun` | Command-line runner for the JIT |

Set `BUILD=DIR` to use a different build directory. `make clean` removes
that directory, including cached dependencies. The targets that need them
download them again.

`make asan` and `make tsan` build `warmc-asan` and `warmc-tsan`.
`make asan` also builds `dns_test` for the Linux WASI 0.2 resolver.

## Usage

```text
warmc [options] input.wasm|input.wat ...
```

warmc reads `.wat` files as text and `.wasm` files as binary. For other file
names it checks the first four bytes. A file starting with `\0asm` is binary.
Anything else is text.

### Choosing a target

Pass both the target and its runtime archive. `--target` selects the output
format and instruction set. Use `--rt` or `WARMC_RT` to tell the linker
where to find the runtime.

| Target | Flags | Default output |
|---|---|---|
| Linux AArch64 | `--rt build/warmrt.a` | `a.out`, static ELF without libc |
| macOS arm64 | `--target macos --rt build/warmrt-macos.a` | `a.out`, ad hoc signed Mach-O PIE linked to libSystem |
| Windows x86-64-v3 (AVX2, BMI2, FMA) | `--target windows --rt build/warmrt-windows.a` | `a.exe`, PE32+ console executable |

Use `-o FILE` to name the output, `-c` to write a relocatable object
(default `out.o`), or `--shared` to build a [shared library](#shared-libraries).

With `--wasi`, warmc looks for the host archive beside the runtime. For
example, `warmrt-macos.a` selects `warmwasi-macos.a` for a core module and
`warmwasip2-macos.a` for a component. If the runtime file name doesn't start
with `warmrt`, specify the host archive with `--wasi=PATH` or `WARMC_WASI`.

### Running exports directly

Omit `--wasi` to call exported functions by name from the command line.
This is useful for testing a module without writing a host. Modules that
import `wasi_snapshot_preview1` need `--wasi` or a host you link with `-c`.

Save this module as `fib.wat`.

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

Compile it and run `fib` with no arguments to list the exports. The two
calls below show a successful result and a trap.

```console
$ build/warmc --target macos --rt build/warmrt-macos.a -o fib fib.wat
$ ./fib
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

The command-line harness accepts multiple calls in one process.

```text
PROG [--catch] [--bench N] EXPORT ARGS... [-- EXPORT ARGS...]...
```

- With no arguments, the harness runs `_start` or, if absent, `main`.
  It prints the result and exits with status 0 on success. If neither
  export exists, it lists the available functions.
- Pass integers in decimal or `0x` hexadecimal, with an optional sign.
  **Pass floats as raw IEEE 754 bits.** For example, use
  `0x4008000000000000` for the `f64` value 3.0.
- Results print as `type:value`. Integers use signed decimal, floats and
  `v128` use hexadecimal, and references use `ref:` followed by 16 hex
  digits. Each call prints one line, even if it returns no values.
- Separate calls with `--`. Use `--catch` to continue after a trap. The
  harness still exits with status 1 if any call traps.
- `--bench N` reports per-call timings to stderr and writes the result to
  stdout. A trap ends the benchmark even with `--catch`.
- `--no-export-names` keeps only `_start` and `main`. You can still run the
  default entry point, but you can't list exports or call them by name.

<details>
<summary>Timing and exit codes</summary>

The first benchmark warms up for at least 3 calls and 100 ms. Later calls
in a chain warm up for 2 ms. Each sample covers about 3 ms of calls. The
harness takes up to `N` samples (at most 512) and stops early once it has
at least 5 samples and 40 ms of measurements. It reports
`bench: NAME n=… min_ns=… med_ns=… max_ns=… mean_ns=…`.

| Code | Meaning |
|---|---|
| 0 | Success |
| 1 | Trap (`trap: …`) or fatal runtime error (`warmc-rt: …`) |
| 2 | Unknown export, too few arguments, a `v128` parameter or more than 60 stack parameters. Extra arguments are ignored. |
| 4 | Unresolved import or failure to instantiate, for example if a memory or table exceeds its limit |
| 139 | Fault outside linear memory |

The harness supplies no imports. The first 3 integer and 4 floating-point
arguments on x86-64, or 7 and 8 on AArch64, fit in registers.

</details>

### Several modules in one program

Pass several core modules to build a single executable. At run time, select
one by its file name without the directory or final extension. Only that
module is instantiated.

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

The harness takes the module name first. A WASI executable accepts
`--module NAME` only when it contains multiple modules. Each module has
its own symbol prefix, so profilers show functions as `MODULE.FUNCTION`.

### WASI preview 1 programs

Use `--wasi` for a core module built for `wasm32-wasi` or `wasip1`. The
host implements all 46 `wasi_snapshot_preview1` functions and runs `_start`.

<details>
<summary>Build a Wasm module from source</summary>

| Language | Command or build instructions |
|---|---|
| TinyGo | `tinygo build -target=wasip1 -o app.wasm .` |
| Go | `GOOS=wasip1 GOARCH=wasm go build -o app.wasm .` |
| Rust | `rustc --target wasm32-wasip1 -C opt-level=3 -o app.wasm main.rs` or `cargo build --target wasm32-wasip1` |
| Zig | `zig build-exe -target wasm32-wasi -O ReleaseFast main.zig` |
| AssemblyScript | `asc main.ts -O3 --exportStart _start --use abort= -o app.wasm` with a [WASI shim](test/asbench/wasi.ts) |
| Kotlin/Wasm | `kotlinc-wasm -Xwasm-target=wasm-wasi …`. Build the klib first, then the module. See `build_kotlin` in [test/gobench.py](test/gobench.py). |
| C | `clang -O3 main.c -o app.wasm` with [wasi-sdk](https://github.com/WebAssembly/wasi-sdk). For `setjmp` and `longjmp`, add `-mllvm -wasm-enable-sjlj -mllvm -wasm-use-legacy-eh=false -lsetjmp`. |
| C++ | `clang++ -O3 -fwasm-exceptions -mllvm -wasm-use-legacy-eh=false main.cpp -lunwind -o app.wasm` with wasi-sdk. Omit the exception flags if the code never throws. |
| Haskell | `wasm32-wasi-ghc -O2 Main.hs -o app.wasm` with [GHC's Wasm backend](https://gitlab.haskell.org/haskell-wasm/ghc-wasm-meta) |
| Java | Build with [TeaVM](https://teavm.org) and run the [WASI adapter](#java-through-teavm). |

`make wasi-sdk` downloads the pinned C and C++ toolchain.

</details>

For example, to give `app.wasm` access to `./data` as `/data` and set
`MODE=fast`, compile and run it like this on macOS.

```sh
build/warmc --target macos --rt build/warmrt-macos.a --wasi -o app app.wasm
./app --dir=./data::/data --env MODE=fast input.txt
```

By default the guest gets the standard streams, an empty environment and
no directory or network access. The executable handles the following flags
anywhere before `--`. It passes everything else to the guest, including
unknown flags and all arguments after `--`.

| Runtime flag | Effect |
|---|---|
| `--dir=HOST[::GUEST]` | Open `HOST` as `GUEST`. If you omit `GUEST`, the guest sees `HOST` as written. |
| `--env NAME=VALUE` | Set one environment variable. |
| `--inherit-env` | Pass the entire host environment and ignore individual `--env` flags. |
| `--module NAME` | Select a module in a [multi-module executable](#several-modules-in-one-program). Single-module executables pass this flag to the guest. |
| `--tcplisten=[ADDR:]PORT` | Provide a non-blocking TCP listener on Linux or macOS. Use a dotted IPv4 address or omit it for `127.0.0.1`. |

Flags that take a value accept either a space or `=`. The host assigns file
descriptors starting at 3, first to directories and then to listeners.

The program returns the guest's `proc_exit` status. Codes of 126 or higher
trap. The host uses the following codes for its own errors.

| Code | Meaning |
|---|---|
| 70 | The host couldn't instantiate its import stub. |
| 71 | Linking or instantiation failed, including a trap during segment initialisation or in the start function. |
| 72 | The module has no `_start` export. |
| 73 | `_start` trapped, including a call to `proc_exit` with a code of 126 or higher. |
| 74 | The host couldn't set up a directory or listener, select a module or allocate memory for the flags. |

<details>
<summary>Path resolution, file operations and errors</summary>

**Paths.** The host resolves paths one component at a time, starting from
a preopened directory. It rejects absolute paths and any `..` that would
leave that directory. You can create a relative symlink that points outside
the directory, but following it returns `EPERM`. Creating or following a
symlink with an absolute target also returns `EPERM`. A lookup can follow
up to 40 symlinks, including the final one. The 41st returns `ELOOP`.

Names can be up to 4,095 bytes long. Empty paths and empty symlink targets
return `ENOENT`. Invalid UTF-8 in a path, directory entry or symlink target
returns `EILSEQ`.

A trailing slash requires a directory. Creating, removing or renaming a
directory operates on the entry itself, so removing `link/` won't remove a
symlink to a directory. Creating a file with a trailing slash returns
`EISDIR` on Linux and Windows or `EINVAL` on macOS. On Linux the kernel
decides which error to report when a rename fails for several reasons.
Windows follows the Linux path rules and preserves trailing dots and spaces
with the Win32 `\\?\` prefix.

**Opening files.** With `path_open`, requesting a directory together with
`O_CREAT`, `O_EXCL` or `O_TRUNC` returns `EINVAL`. `O_CREAT` on a directory
returns `EISDIR`. `O_CREAT` with `O_EXCL` never follows a final symlink.
Opening a symlink as a directory without following it returns `ELOOP`.
`path_link` rejects requests to follow symlinks (`EINVAL`).

**Descriptors and I/O.**

- The host checks rights per descriptor (`ENOTCAPABLE`). A path operation
  on a file returns `ENOTDIR`. `poll_oneoff` reports a bad descriptor in
  the event. Invalid flags and enum values return `EINVAL`.
- Zero-byte reads and writes return 0. `fd_allocate` extends a file, and
  file sync flags work. On an append descriptor, `fd_pwrite` writes at
  the end of the file and leaves the descriptor offset unchanged.
- `fd_readdir` with cookie 0 reads the current directory contents afresh.
  `fd_advise` uses `posix_fadvise` on Linux. On macOS only `willneed`
  requests read-ahead, which can return `EFBIG` past the end of the file.
  Advice on a directory succeeds without doing anything.
- On standard streams, `fd_seek`, `fd_tell`, `fd_pread` and `fd_pwrite`
  return `ESPIPE`. File metadata reports the terminal type, if any.
  The host emulates append and non-blocking I/O so that the parent's
  descriptors keep their original flags. Sync flags return `ENOTSUP`.
- File timestamps before 1970 read as zero. Values beyond the range of
  unsigned 64-bit nanoseconds return `EOVERFLOW`. Process and thread CPU
  clocks are available.

**Guest memory.** Dereferencing a misaligned or out-of-bounds pointer
traps, even without guard pages. The host checks descriptors first, reads
no bytes from empty buffers and writes results only on success. A call
that fails before it needs a pointer can return an error without checking
that pointer.

</details>

#### An HTTP server in Go

WASI preview 1 programs can't open their own listening sockets. Pass
`--tcplisten` to the executable and let Go find the listener among the
open file descriptors. Go uses `poll_oneoff` to serve multiple connections
on one thread.

Save this example as `server.go`.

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

// Find the listener supplied by --tcplisten.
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
GOOS=wasip1 GOARCH=wasm go build -o server.wasm server.go
build/warmc --target macos --rt build/warmrt-macos.a --wasi -o server server.wasm
./server --tcplisten=8080
```

In another terminal, run `curl http://127.0.0.1:8080/test`. The server
should reply with `hello from /test`.

Go's `net.Listen` and `http.ListenAndServe` use an in-process network on
this target, so outside clients can't reach them. Outbound connections
such as `http.Get` are unavailable. WASI preview 1 also lacks the address
information for `Addr()` and `RemoteAddr`.

See the [full server](test/gohttp/main.go) and its [integration tests](test/run_gohttp.py).

#### Linux

Linux executables are static. [rt/linuxposix.c](rt/linuxposix.c) implements
the POSIX calls used by WASI with raw system calls. The `warmc_lx_` prefix
keeps those symbols separate from glibc, so you can also link a `-c` object
into a program that uses glibc.

```sh
gcc -nostartfiles -no-pie -u warmc_driver_hook app.o build/warmwasi.a build/warmrt.a
```

### Java through TeaVM

TeaVM's `wasm-gc` target expects a JavaScript loader. The
[WASI adapter](test/teavm/wasi.py) replaces the loader's imports with Wasm
and WASI implementations and adds a `_start` that calls `main` with an empty
argument array. The generated Java code stays intact.

Use a JDK 21 or newer and put `Main.java` in `src/`. The
[build driver](test/teavm/TeaVMBuild.java) writes `out/main.wasm`.

```sh
make teavm wasm-tools
T=build/tools/teavm-0.17.1
javac --release 17 -cp "$T/*" -d build/teavm-driver test/teavm/TeaVMBuild.java
java -cp "$T/patched:$T/*:build/teavm-driver" warmc.teavm.TeaVMBuild --teavm $T \
  --support test/teavm/FdLibm.java src=out
python3 test/teavm/wasi.py out/main.wasm app.wasm
build/warmc --target macos --rt build/warmrt-macos.a --wasi -o app app.wasm
```

The adapter writes UTF-8 output one line at a time and replaces unpaired
surrogates with U+FFFD. Transcendental functions use
[FdLibm.java](test/teavm/FdLibm.java). `sqrt`, `floor`, `ceil` and `abs`
compile to single Wasm instructions.

- Add `--strict` to the build driver to get Java exceptions for null
  dereferences, out-of-bounds indices and integer division by zero.
  Otherwise these operations trap. Negative array sizes, invalid array
  stores and stack overflow trap in either mode.
- An uncaught exception prints `Uncaught Java exception: MESSAGE` and exits
  with status 1. Unsupported JavaScript calls, including DOM and timer
  operations, print the call name and exit with status 69.
- The class library lacks `System.exit`. Direct `ByteBuffer` allocations
  stay live because the adapter never runs JavaScript finalisers.

`make teavm` downloads TeaVM 0.17.1 and applies [four patches](test/teavm/patches/)
for name section ordering, integer division, array class names and
`ByteOrder.nativeOrder()`. Keep `$T/patched` first on the class path.
The driver checks both the JVM and TeaVM class paths.

### LWJGL 3 programs on macOS

On Apple silicon, [lwjgl/build.py](lwjgl/build.py) compiles Java against
LWJGL 3.4.3, runs TeaVM and the WASI adapter, then links a native
executable with GLFW 3.5.1, libffi and the macOS frameworks. The
[HelloWorld demo](lwjgl/demo/hello/HelloWorld.java) opens a blue window.

```sh
make all teavm wasm-tools glfw lwjgl
python3 lwjgl/build.py --main HelloWorld lwjgl/demo/hello -o hello
./hello
```

Use `--c FILE.c` to include your own C code. The bindings cover LWJGL
core, GLFW and OpenGL.

<details>
<summary>How the bindings work and where they differ from the JVM</summary>

The [TeaVM transformer](lwjgl/teavm/LwjglTransformer.java) converts native
methods and calls through known function pointers to
[direct C imports](#calling-c-functions). Other calls use `warmc_call`.
`SharedLibrary` looks up symbols in the executable with `dlsym`. The
[platform classes](lwjgl/platform/) and [C glue](lwjgl/native/lwjgl.c)
supply the remaining methods.

- Java allocations live in linear memory. C receives native addresses.
  The bindings copy Java arrays to `MemoryStack` before a call and copy
  them back afterwards. Use `memGetInt`, `memCopy` and similar functions
  for C memory. Wrapping it with `memByteBuffer` throws
  `UnsupportedOperationException`. `BufferUtils` allocations stay live.
- libffi callbacks enter Java through `lwjgl_upcall`. The enclosing `JNI`
  call rethrows callback exceptions on return. For an OpenGL callback,
  the next `JNI` call throws the exception.
- `GLCapabilities` looks up only functions exported by macOS. Checks for
  unsupported versions and extensions fold to `false`, so `DEBUG_FUNCTIONS`
  and `DEBUG` won't report skipped symbols. Use `--every-gl-function` for
  the full lookup. A direct call to a missing symbol, including an OpenGL
  4.2 function, fails at link time.
- GLFW 3.5.1 lacks the optional IME functions. Calling one throws
  `NullPointerException`.
- `MethodHandles.lookup()` returns null for callback descriptors. The
  adapter skips `System.load` and runs shutdown hooks when `main` returns.

</details>

### WASI 0.2 command components

On Linux and macOS, use `--wasi` for components that export
`wasi:cli/run@0.2.x#run`. To produce an object for your own host, use `-c`.

```sh
tinygo build -target=wasip2 -o app.wasm main.go
build/warmc --target macos --rt build/warmrt-macos.a --wasi -o app app.wasm
./app --dir=. --env FOO=bar arg1 arg2
```

You can also build a component with `cargo build --target wasm32-wasip2`
or wasi-sdk's `clang --target=wasm32-wasip2 -O2 main.c -o app.wasm`.

The host accepts any `@0.2.x` version of `wasi:cli`, `wasi:clocks`,
`wasi:filesystem`, `wasi:io`, `wasi:random` and `wasi:sockets`.
[rt/wasip2.c](rt/wasip2.c) lists all 137 functions. Calling an unsupported
function, such as one from `wasi:http`, traps and prints its name. The
unstable `network-error-code` function is unavailable.

**Network access is off by default.** Directory and environment flags work
as in [preview 1](#wasi-preview-1-programs). The host passes `--tcplisten`
through to the guest. Use these flags to control sockets and name resolution.

| Runtime flag | Effect |
|---|---|
| `--inherit-network` | Allow TCP, UDP and access to all addresses. |
| `--tcp`, `--udp` | Enable or disable each protocol independently. Without `--inherit-network`, you can create a socket but binding or connecting returns `access-denied`. |
| `--allow-ip-name-lookup` | Allow name resolution. |

Each flag accepts `=y` or `=n`. For example, `--inherit-network --udp=n`
allows TCP only. Add `--allow-ip-name-lookup` if the program needs DNS.

The result of `run` sets the exit status to 0 or 1. A component can choose
another status with `wasi:cli/exit`'s `exit-with-code`. As in preview 1, the
host returns 71 for a link or instantiation failure, 72 for a missing `run`,
73 for a trap in `run` and 74 for setup errors.

<details>
<summary>Streams, files and resources</summary>

- A single stream operation transfers at most 2 MiB for a file or 64 KiB
  for a standard stream. Check the byte count and loop on short transfers.
  `splice` performs one read, limited by the destination's `check-write`.
  File and standard stream reads, skips and splices can block.
- Writing more than `check-write` permits traps. The blocking write-and-flush
  operations allow up to 4,096 bytes. A single random request is limited to
  64 MiB. Both random interfaces use the system generator. `insecure-seed`
  stays constant for the life of the program.
- The host validates arguments before the operation. Invalid handles, enum
  values, variant cases, UTF-8, memory ranges and result alignment trap.
  Handles start at 1. The host reuses the most recently freed slot first.
  `get-directories` returns fresh handles each time. Host and component
  resources have distinct types.
- Paths follow preview 1's sandbox rules, including the 4,095-byte and
  40-symlink limits. Looking up a path under a file returns `not-directory`.
  Invalid UTF-8 in a host name or link target returns `illegal-byte-sequence`.
- `open-at` grants write access for creation or truncation and defaults to
  read access if neither read nor write was requested. Sync flags work.
  `link-at` follows symlinks when the path flags request it.
- Even zero-byte file operations check the descriptor and offset. A read
  that returns no bytes signals EOF. A file write reports the count from
  one host write. `append-via-stream` always writes at the current end.
  Use `filesystem-error-code` or `to-debug-string` to inspect stream errors.
- `descriptor-stat` omits timestamps before 1970. Setting a timestamp
  preserves nanoseconds and carries excess nanoseconds into seconds.
  Unrepresentable times return `overflow`. Clock resolution matches the
  underlying clock (`CLOCK_UPTIME_RAW` for monotonic time on macOS).
- `advise` uses `posix_fadvise` on Linux and read-ahead for `will-need` on
  macOS. A directory returns `bad-descriptor`.

</details>

<details>
<summary>Sockets and DNS</summary>

The host runs on the guest thread. It retries pending connections, partial
writes and queued datagrams when the guest calls the host or waits in a
poll. A zero-byte write to an open TCP stream succeeds even if a previous
write is still pending.

`resolve-addresses` completes the lookup before returning a stream.
It accepts bare or bracketed IPv6, URL-style IPv4 such as `0x7f.1` and ASCII
domain names. Non-ASCII names return `invalid-argument`.

macOS uses the system resolver. Static Linux programs use
[warmc's resolver](rt/wasip2dns.inc), which checks `/etc/hosts` first.
It reads up to three nameservers from `/etc/resolv.conf` (default
`127.0.0.1`), the search list or domain, and the `ndots`, `timeout`,
`attempts`, `no-aaaa`, `use-vc` and `no-tld-query` options.

Names with fewer dots than `ndots` try the search list first. Other names
try the literal name first, and a trailing dot skips the search list.
The resolver queries A and AAAA records over UDP by default and retries
truncated answers over TCP. Reachable addresses come first, with IPv6
preferred over IPv4. Each query gets the configured timeout.

The resolver always starts with the first server. It ignores `rotate`,
`/etc/nsswitch.conf`, `/etc/gai.conf`, `RES_OPTIONS` and `LOCALDOMAIN`.

</details>

### The libwarmc JIT

Run `make jit` to build libwarmc and `build/warmrun`. The library implements
the standard [WebAssembly C API](include/wasm.h) (wasm-c-api commit
`9d6b937`). [include/warm.h](include/warm.h) adds compiler options, diagnostic
messages, WAT assembly, custom sections, `v128` calls and WASI preview 1.

Start with the [examples in ten languages](example/jit/README.md) or save
this C program as `host.c`. It compiles a module from text and calls its
`add` export.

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

#### When to use tiered compilation

By default, `wasm_module_new` compiles the entire module at `-O2` before
returning. It generates the same machine code as `warmc -c` for the host.
The compiler releases its working memory when it finishes. Code and data
stay live while a module handle or instance refers to them.

For a faster start, call `warm_config_tiered_set(config, true)`. The module
can run as soon as the `-O0` build finishes. A background thread compiles
the optimised version and redirects future calls to it, including calls
from existing instances. Both versions share memory, tables, globals and
GC objects. Use `warm_module_optimized(module, false)` to check progress or
pass `true` to wait.

Tiering works well for repeated calls. A call already running at `-O0`
stays at that level until it returns, so a WASI command that spends most of
its time in one call usually benefits from compiling up front. See the
[JIT benchmarks](#compiling-in-the-jit).

#### Sharing modules across threads

Use one `wasm_store_t` per thread or request. Each store has its own
instances, GC heap, collector, WASI settings and trap state. Stores can
run concurrently. Compile a module once, share it with `wasm_module_share`
and call `wasm_module_obtain` in each store.

```c
/* Each worker gets a shared module and creates its own store. */
void *serve(void *shared) {
  wasm_store_t *store = wasm_store_new(engine);
  wasm_module_t *module = wasm_module_obtain(store, shared);
  wasm_extern_vec_t imports = WASM_EMPTY_VEC, exports;
  wasm_instance_t *instance = wasm_instance_new(store, module, &imports, NULL);
  wasm_instance_exports(instance, &exports);
  /* Call the exports with wasm_func_call. */
  wasm_extern_vec_delete(&exports);
  wasm_instance_delete(instance);
  wasm_module_delete(module);
  wasm_store_delete(store);
  return NULL;
}
```

A store permits one thread at a time. Host functions can call back into
the same store or enter another store. Avoid circular calls between stores
on different threads, which can deadlock. You can't pass imports or
function references between stores.

To run a WASI module, pass a `warm_wasi_config_t` to `warm_wasi_imports`.
It binds `wasi_snapshot_preview1` imports for that store and configures
arguments, environment variables, directories and TCP listeners. Use
`warm_trap_exit_status` to distinguish `proc_exit` from other traps.

#### Running and saving compiled modules

`warmrun` accepts `-O<n>`, `-f[no-]<pass>`, `-j<n>` and `--tiered`.
Put runner options before the module and guest arguments after it. For
modules without WASI imports, specify exports and arguments as in the
[command-line harness](#running-exports-directly).

```sh
build/warmrun test/wasi/hello.wat
build/warmrun fib.wat fib 10 -- div 7 2
build/warmrun --serialize=fib.bin fib.wat fib 10
build/warmrun --precompiled fib.bin fib 10
```

The C equivalents are `wasm_module_serialize` and `wasm_module_deserialize`.
Use the same libwarmc build to reload the code. Tiered modules save the
optimised version. Modules with [native imports](#calling-c-functions)
can't be serialised.

### Embedding compiled modules in C

Use `-c` to compile a module ahead of time and link the object into a C
program. The object exports one descriptor, `warmc_module`. To link several
objects, give each a unique `--symbol-prefix=P`. Its descriptor becomes
`P_module`.

For several inputs, `-c --symbol-prefix=P` writes one object with descriptors
`P1_module`, `P2_module` and so on, without a module table. A component
exports a descriptor per core module plus `warmc_component`, `warmc_modules`,
`warmc_module_names` and `warmc_nmodules`. It ignores `--symbol-prefix`.

The runtime supplies the process entry point. Define `warmc_driver_hook`
to run your own code. In this example, `guest.wat` imports `print_i64` and
exports `fib`. The return value of `drive` sets the process exit status.

```c
/* host.c */
#include "warm_rt.h"

extern const ModuleDesc guest_module;    /* warmc -c --symbol-prefix=guest */
const ModuleDesc warmc_module = { 0 };   /* the default harness still refers to this */

/* The first argument is the binding context, NULL in this example. */
static u64 print_i64(WarmInstance *self, u64 v) { /* ... */ return 0; }

static int drive(int argc, char **argv) {
  /* One binding per import, in import order. */
  WarmBinding binds[] = { { 0, "print_i64", (void *)print_i64 } };
  WarmInstance *g = warmc_instantiate_bound(&guest_module, binds);

  const ExportDesc *e = warmc_find_export(g, "fib");
  FuncRef fr = warmc_export_func(g, e);   /* Use the instance that owns the function. */
  u64 iargs[8] = { 30 }, fargs[WARMC_FARGS_WORDS] = { 0 };
  u64 ret[WARMC_RETBUF_WORDS] = { 0 };
  u32 trap = warmc_invoke_catching(fr.code, (WarmInstance *)fr.instance,
                                   iargs, fargs, ret);
  if (trap) { /* warmc_trap_name(trap) */ }
  /* Read the i64 result from ret[WARMC_RET_X0]. */
  return 0;
}
int (*warmc_driver_hook)(int, char **) = drive;
```

On macOS, compile the host as freestanding code. Use `warmc_rt_write` for I/O.

```sh
build/warmc --target macos -c --symbol-prefix=guest -o guest.o guest.wat
clang --target=arm64-apple-macos11 -DWARMC_DARWIN=1 -O2 -ffreestanding \
      -fno-stack-protector -fno-builtin -nostdlib -I rt -c -o host.o host.c
ld -arch arm64 -platform_version macos 11.0 11.0 -o app host.o guest.o \
   build/warmrt-macos.a -lSystem -L"$(xcrun --show-sdk-path)/usr/lib"
```

On Linux use `--target linux` for the guest and `--target=aarch64-linux-gnu`
for the host. Omit `-DWARMC_DARWIN=1` and link with
`ld.lld -static -e _start -o app host.o guest.o build/warmrt.a`.
See [test/hostbuild.py](test/hostbuild.py) for Windows.

[rt/warm_rt.h](rt/warm_rt.h) declares the full API.
[test/link/driver.c](test/link/driver.c) links multiple modules, and
[test/tinygo/driver.c](test/tinygo/driver.c) supplies WASI imports.

<details>
<summary>Instance management and calling conventions</summary>

| Function | Purpose |
|---|---|
| `warmc_instantiate(md)` | Resolve imports from registered instances, create an instance and run its start function. |
| `warmc_instantiate_bound(md, binds)` | Supply one `WarmBinding` per import in declaration order. Set `code` for a host function or `inst` and `name` for an exported value. A zeroed binding uses the registry. |
| `warmc_instantiate_catching`, `warmc_instantiate_bound_catching` | On failure, return `NULL` and write the trap code to the final `&err` argument. |
| `warmc_register`, `warmc_register_n` | Register an instance under a module name. Other modules can import its functions, memories, tables, globals and tags. |
| `warmc_find_export`, `warmc_find_export_n`, `warmc_export_func` | Look up an export and retrieve its function and owning instance. |
| `warmc_bind_import(inst, module, name, fn, self)` | Rebind a function import and return the number of matches. The host function receives `self` first. |
| `warmc_invoke`, `warmc_invoke_catching` | Call a function. The catching form returns a trap code, or zero on success. |
| `warmc_global_cell(inst, idx)`, `inst->mem_base`, `inst->mem_size` | Access globals and linear memory 0. |
| `warmc_gc_collect`, `warmc_gc_hold`, `warmc_gc_release` | Run the collector or register and release roots held by C. |
| `warmc_custom_section` | Count and retrieve [custom sections](#custom-sections) by name. |

A bound host function receives `inst` first. Set the binding's `self` field
to pass the guest instance instead.

- Put integers and references in `iargs` (7 registers on AArch64, 3 on
  x86-64). Only the low 32 bits of an `i32` slot matter.
- Put floats in `fargs[2*i]` (8 registers on AArch64, 4 on x86-64).
  A `v128` also uses `fargs[2*i+1]`.
- For extra arguments use `warmc_invoke_s` or `warmc_invoke_catching_s`.
  Supply the stack slots in parameter order. AArch64 uses 16 bytes per
  slot (`WARMC_A64_STACK_SLOT`), with scalars in the low 8 bytes. x86-64
  uses 8 bytes per scalar and 16 aligned bytes per `v128`, up to
  `WARMC_X64_STACK_BYTES` in total.
- Read a single result at `ret[WARMC_RET_X0]` for integers or
  `ret[WARMC_RET_V0]` for floats and vectors. A vector spans two words.
  For multiple results use `ret[WARMC_RET_MULTI(i)]`.
- Pass an `externref` as a 64-bit value with its low two bits clear, such
  as an aligned pointer. Zero represents null. Converting to `anyref` and
  back preserves the value. Wasm can't treat it as a GC object or `i31`.

</details>

You can call an instance again after catching a trap. If you need its
memory, tables and globals to reflect all writes up to the trap, compile
with [`-fexact-trap`](#what-a-trap-leaves-behind). Linked programs retain
instances until exit. See [Limitations](#limitations) for resource limits.

### Calling C functions

Use `--native-module NAME` to call C functions directly from Wasm. Each
function import from `NAME` resolves to a C symbol with the same name.
Pass objects, libraries and frameworks to the system linker with `--link`.

```sh
clang -O2 -c -o gl.o mygl.c
build/warmc --target macos --rt build/warmrt-macos.a --wasi \
  --native-module c --link "gl.o -framework OpenGL" -o app app.wasm
```

**Native imports bypass the Wasm sandbox.** C can access any address the
guest passes in. This feature requires AArch64 on Linux or macOS and is
incompatible with `--shared`.

- Functions follow the platform C calling convention. They accept `i32`,
  `i64`, `f32` and `f64` and return at most one such value.
- An `(array i8)` or `(array (mut i8))` argument becomes
  `uint8_t *bytes, size_t count`. C can read and write the bytes in place.
  Null traps. The collector waits for the call to return, so keep the
  pointer only for the duration of the call.
- A native import can only be called. It can't be exported, stored in a
  table, referenced with `ref.func` or used as a start function. A tail
  call compiles to a call followed by a return.
- Use `i64` for native addresses. Import `warmc_memory_base` with signature
  `() -> i64` to get the base of memory 0. For a 32-bit memory the base
  stays fixed as the memory grows.
- Import `warmc_call` or `warmc_call.SUFFIX` to call a function pointer.
  The final `i64` argument holds the address. The other arguments go to
  the C function. Suffixes allow multiple signatures.
- To call back into a WASI program, use `warmc_wasi_instance` with
  `warmc_find_export` and `warmc_invoke`.

In libwarmc, register the module with `warm_config_native_module_add` and
each C function with `warm_config_native_function_add`. Native imports
don't appear in `wasm_module_imports` and need no binding at instantiation.

### Shared libraries

`--shared` generates a library and a C header. Each exported function
with a supported numeric signature becomes a C function. Any language
with a C foreign function interface can call it.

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

The generated `calc.h` declares the exports, a callback type for the
`env.scale` import and five helper functions.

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

Bind imports before calling any exports. Here `scale` receives the
`factor` pointer as its first argument. `divmod` returns two values through
output pointers.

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

  divmod(1, 0, &q, &r);                     /* Returns after a trap. */
  printf("%s\n", calc_trap_name(calc_last_trap()));
}
```

```console
$ cc -o main main.c -L. -lcalc -Wl,-rpath,@executable_path
$ ./main
5 3 2 40
integer divide by zero
```

#### Initialisation and traps

The first export call or `calc_memory` creates the instance, reads
`WARMC_GC_*` settings and installs fault handlers. All threads share one
instance. Calls run one at a time, and an import can call back into the
library.

- `calc_bind_import` returns 0 on success, 1 for an unknown import or 2
  once initialisation has started. A missing binding prints the import
  name to stderr and causes every call to fail with trap 100. A trap in
  the start function also persists across calls.
- If an export traps, it returns zero for a scalar result and leaves
  output pointers untouched. `calc_last_trap()` returns the calling
  thread's trap code, or 0 after a successful call. Use `calc_trap_name`
  to get the message. An uncaught Wasm exception is trap 13. The instance
  remains usable after an export traps.
- `calc_memory(&size)` returns the base and size of memory 0, or `NULL`
  and 0 if the memory is absent or initialisation failed. Ask again
  after a call that might grow memory.
- Recursion uses the calling thread's stack. Exhaustion traps as
  `call stack exhausted`. The runtime forwards faults outside Wasm code
  to the previous handler.
- `calc_custom_section` needs no instance. Its results remain valid
  while the library is loaded. See [Custom sections](#custom-sections).

#### Names and linking

| Target | Default output | How to link a client |
|---|---|---|
| macOS | `libNAME.dylib` with install name `@rpath/` plus the file name | `-L DIR -lNAME -Wl,-rpath,DIR` |
| Linux | `libNAME.so` with the file name as its SONAME and no runtime dependencies | `-L DIR -lNAME -Wl,-rpath,DIR` |
| Windows | `NAME.dll` and `PREFIX.def` | Create an import library with `llvm-dlltool -m i386:x86-64 -d PREFIX.def -l libNAME.dll.a` or `lib /def:PREFIX.def /machine:x64`. |

`NAME` is the input file name up to the first dot. The helper prefix comes
from the output file name, with the leading `lib` and everything from the
first dot removed. warmc converts it to a C identifier. Use
`--symbol-prefix=P` to override it or `--header PATH` to move `PREFIX.h`
from its default location beside the library.

- warmc replaces invalid identifier characters with `_` and prefixes a
  leading digit with `_`. For example, `add-one` becomes `add_one` and
  `1x` becomes `_1x`.
- C keywords, `main`, `_start` and names beginning with `warmc_` or
  `__warmc` get the library prefix. The header records the original names.
  A collision with another export or a helper stops the build.
- Exports may use `i32`, `i64`, `f32` and `f64`, with at most 16 results
  and 60 parameters beyond the argument registers. warmc warns and skips
  unsupported exports. Imports must be functions with supported types and
  at most one result. On Windows they take at most three parameters.
- `--shared` is incompatible with `--wasi`, `--no-export-names`,
  `--system-ld` and components. `--shared -c` writes the object, header
  and Windows `.def` file without linking.
- A Windows DLL requires x86-64-v3. On an older CPU the first call reports
  the problem and all calls fail with trap 100.

<details>
<summary>Calling the library from Python</summary>

Keep the callback alive for as long as the library can call it.

```python
import ctypes

calc = ctypes.CDLL("./libcalc.dylib")
scale = ctypes.CFUNCTYPE(ctypes.c_int64, ctypes.c_void_p, ctypes.c_int64)(
    lambda ctx, v: 10 * v)
calc.calc_bind_import(b"env", b"scale", scale, None)

calc.add.argtypes = [ctypes.c_int32, ctypes.c_int32]
calc.add.restype = ctypes.c_int32
calc.scaled.argtypes = [ctypes.c_int64]
calc.scaled.restype = ctypes.c_int64
print(calc.add(2, 3), calc.scaled(4))           # 5 40
```

</details>

<details>
<summary>Calling the library from Java 22 or later</summary>

Save this example as `Calc.java` and run
`java --enable-native-access=ALL-UNNAMED Calc.java`.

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

</details>

See [test/shared/](test/shared/) for complete examples. Run
`test/run_shared.sh` to test the library from C, C++, Python and Java.

### Custom sections

By default warmc keeps all core module custom sections except `name` and
DWARF `.debug_*` sections. The symbol table already includes function
names. Use `--custom-sections=all` to keep the debug sections too, or
`--custom-sections=none` to omit all custom sections. For components,
warmc preserves only the sections from their core modules.

Call `warmc_custom_section(md, name, index, &data, &size)` or the library's
`PREFIX_custom_section(name, index, &data, &size)` to count the sections
with that name. The call also returns the payload at `index`, or `NULL`
and 0 if the index is out of range.

<details>
<summary>Object file layout</summary>

The read-only section is `.wasm.custom` in ELF, `__TEXT,__wasm_custom` in
Mach-O and `.wcustom` in COFF or PE. Inspect it with
`otool -s __TEXT __wasm_custom` or `llvm-objcopy --dump-section`.
Each module has an 8-byte-aligned, little-endian table. The descriptor's
`custom` field points to it or is `NULL` if the module has no sections.

| Bytes | Contents |
|---|---|
| 8 | `wcustom\0` |
| 4 | Total table size, including the 16-byte header |
| 4 | Number of custom sections, `n` |
| 16 × `n` | Name offset, name length, payload offset and payload length in module order. Offsets are relative to the table start. |
| Remaining bytes | Names and payloads |

</details>

### Components and WIT

warmc can inspect a component even if it can't compile it. To generate
native code, it must resolve the entire instance graph at compile time.
It supports two kinds of component.

- [WASI 0.2 commands](#wasi-02-command-components) import only
  `wasi:*@0.2.x` instances and export `wasi:cli/run@0.2.x#run`.
- Self-contained components run under the command-line harness. Exported
  functions can take and return `s32`, `u32`, `s64` and `u64`.

Components can contain several core modules, nested components, outer
aliases and exported instances (`iface#fn`). Resources support `new`,
`drop`, `rep` and destructors, with `i32` or cm64 `i64` representations.
warmc generates adapters for calls between instances. These copy UTF-8
strings, lists, records, tuples, variants, enums, flags, options and
results between memories.

The WAT assembler handles core modules only. For component text, use
[wasm-tools](https://github.com/bytecodealliance/wasm-tools) to create a
binary with `wasm-tools parse x.wat -o x.wasm`.

| Flag | Output |
|---|---|
| `--dump-component` | One line per definition, with nested components indented |
| `--dump-canon` | Canonical ABI sizes, alignment, flattened types and definitions for the outermost component |
| `--dump-adapter` | Generated adapter code in Wasm text format |
| `--dump-link` | Modules, instances, bindings, lifts, lowers and exports. Look for `blocked:` lines to find unresolved bindings. |
| `--dump-component-wit` | The component's interfaces as WIT |
| `--dump-wit PATH` | Declarations from a `.wit` file or package directory, including `deps/` |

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

Compilation reports other problems, such as an export that needs a type
conversion. The WIT parser supports versioned and nested packages,
cross-package `use`, worlds, resources, types and `%` escapes. It records
`include` declarations without expanding them and parses feature gates
without enforcing them.

### Other tools

| Option | Effect |
|---|---|
| `--validate-only` | Validate a module, component, `.wit` file or WIT package directory. Exit with 0 for valid input, 2 for malformed input or 3 for invalid input. |
| `--emit-wasm` | Assemble a core `.wat` module to binary. The default output is `out.wasm`. |
| `--print-ir` | Write each function's intermediate representation (IR) to stderr before and after optimisation. |
| `--stats` | Report optimisation counts, including inlined calls, spills and vectorised loops. |
| `--profile` | Count executed instructions and print `icount: N` at exit. |
| `WARMC_TIME=1` | Report compile and link times, peak memory per compile phase and the slowest functions to compile. |

For multiple inputs, `--validate-only` and `--emit-wasm` print one line per
file with its path, a tab and either `0 ok` or an error code and message.
Check those lines for failures. The batch exits with status 0.
`--emit-wasm` replaces each input's final extension with `.wasm` and
rejects `-o` in batch mode.

## Optimisation

Start with the default, `-O2`. Use `-O0` for a shorter compile or `-O1`
to optimise without guard pages. **`-O3` can change program behaviour.**

| Level | What runs |
|---|---|
| `-O0` | Skip the IR optimiser. Keep register allocation, reachability analysis, pruning, function merging, indirect call tables and constant pools. |
| `-O1` | Optimise the IR, including control flow, loops and memory operations. |
| `-O2` | Add inlining, devirtualisation, loop unrolling, `gcpure` and guard pages. Guard pages enable vectorisation, pointer caching and load combining. |
| `-O3` | Add the five passes below. |

| Extra pass at `-O3` | What can change |
|---|---|
| `fma` | A fused multiply-add rounds once, which can change the last bits of the result. |
| `float-reassoc` | Reordering floating-point sums and products, which vector reductions need, can change rounding. |
| `dead-frames` | Removing unread stores to C stack frames can change what code sees when it reads uninitialised stack memory, and leave out the trap of a store past the end of the stack. |
| `acc-tail` | Turning small recursive functions into loops can make unbounded recursion loop forever without a stack overflow trap. |
| `addr-nowrap` | Assuming that 32-bit address arithmetic won't wrap can change the value loaded or whether an access traps. |

Use `-fPASS` or `-fno-PASS` **after** the optimisation level, for example
`-O2 -fno-inline`. Options apply in order, and each `-O` resets the passes
that level controls.

<details>
<summary>Optimisation pass reference</summary>

### Arithmetic and control flow

| Pass | Effect |
|---|---|
| `fold` | Fold constants and simplify expressions using known bits, value ranges and earlier branch conditions. |
| `dce`, `cse` | Remove dead code and reuse common expressions in dominated blocks. |
| `strength` | Simplify induction variables, combine counters that advance together and replace division by constants with multiplies and shifts. Divide without a sign where neither number can be negative. |
| `mulwide` | Recognise 64-bit multiplication written in 32-bit halves and emit the low and high products directly. Requires `fold`. |
| `reassoc` | Rebalance integer expressions to shorten dependency chains, including those between loop iterations. |
| `branch` | Fold constant branches, bypass empty blocks and merge blocks with a single predecessor. |
| `thread`, `nodesplit` | Redirect jumps past tests with known outcomes. `nodesplit` uses `thread` to restore single-entry loops. |
| `key-split`, `way-split` | Specialise blocks for known values to avoid repeated tests. `way-split` focuses on hot paths. |
| `ifconv` | Replace cheap branches that can't trap with conditional selects. |
| `tails` | Duplicate blocks where a cold path rejoins a hot path so the optimiser can keep using facts from the hot path. |
| `cmp-sink`, `test-chain` | Move comparisons closer to their branches and split compound type tests into short-circuit branches. |

### Loops and memory

| Pass | Effect |
|---|---|
| `licm`, `rotate`, `unroll` | Move invariant work out of loops, rotate small loop headers and unroll loops. Small loops can unroll completely. |
| `loopclose` | Build loop-closed SSA for values used after a loop. |
| `edge-tests` | Eliminate tests settled by earlier loop branches. Requires `vectorize`, `guard-pages` and `branch`. |
| `vectorize` | Vectorise loops over memory and GC arrays with contiguous or interleaved access, searches, reductions and tests that leave the loop early. A reduction may stand under an `if`, as a count of the elements that match or the greatest one so far does. Turn loops that only move references into one bulk copy or fill. Use runtime alias checks and a scalar fallback. |
| `mem` | Forward stores to loads and remove redundant stores using per-function effect summaries. |
| `bce` | Prove memory and GC array accesses in bounds using value ranges and dominating checks. Copy loops over GC arrays that count to a bound, while `i < n` or `i != n`, behind a test of the whole range. The copy has no bounds checks and, going on while `i != n`, none of the program's own index tests, as Kotlin's arrays have them. |
| `addroff`, `memptr`, `ldcomb` | Fold offsets into addressing modes, reuse native pointers and combine narrow loads. The latter two require `guard-pages`. |
| `gloop`, `gssa` | Keep globals in registers in loops or promote them to SSA values. `-fgssa-all` promotes every eligible global. |
| `arr-bias` | On AArch64, fold the array header into a scaled index for integer elements where possible. |

The optimiser also moves invariant branches outside loops (`unswitch`),
combines adjacent scalar operations into vectors (`slp`) and keeps floats
stored as integer bits in floating-point registers (`fp_elems`). These
are internal transformations. `slp` requires vectorisation and guard pages
and is disabled by `-fexact-trap`.

### Calls and objects

| Pass | Effect |
|---|---|
| `inline`, `reinline` | Inline whole functions or common early returns. `reinline` revisits calls after cleanup and devirtualisation. |
| `selftail` | Turn self tail calls into loops. With `inline`, this also works for small mutually recursive pairs. |
| `devirt`, `closed-world` | Resolve indirect calls and function references, including calls through constant vtables. Closed-world analysis is limited to single-module programs and modules whose boundary no reference crosses, unless `-fclosed-world` promises that no linked module creates or reads this module's objects; components disable it. |
| `ictab` | Use per-signature code tables with trap stubs for eligible indirect calls through read-only table 0. |
| `throw-jump` | Jump directly to a local catch that doesn't need an exception reference. |
| `escape`, `partial-escape` | Replace local objects with their fields or allocate them only on paths where they escape. |
| `boxes` | Treat calls of functions that box an integer and cache some of the boxes, such as Kotlin's `getOrBoxInt`, as the integer until an object is needed. Requires `escape`. |
| `gcpure` | Reuse field and element loads and eliminate redundant null checks, bounds checks, casts and type tests. |
| `sealed` | Inline type tests and casts when no references cross the module boundary. |
| `once` | Eliminate redundant calls to TeaVM class initialisers. |
| `labcache`, `barelide` | Reuse the GC allocation buffer in small loops and avoid redundant load barriers between safepoints. |
| `trampoline` | Replace GHC's dispatch loop with tail calls and pass up to three frequently used globals in registers. |
| `go-sp`, `go-resume`, `go-noret` | Pass Go's stack pointer in registers, simplify resume dispatch and identify functions that only unwind. |
| `wrap-params` | On AArch64, defer narrowing of block arguments until the destination block. |

### Code generation

| Pass | Effect |
|---|---|
| `reach`, `prune`, `merge` | Skip unreachable code, replace unused bodies with trap stubs and share identical functions. |
| `regalloc`, `split` | Allocate registers and split live ranges at loop boundaries. Without `regalloc`, values live in stack slots. |
| `align`, `small-loop-align` | Align code and fit small AArch64 loops into 64-byte fetch blocks. `small-loop-align` requires `align`. |
| `cpool`, `guard-pages` | Use constant pools and guard pages for memory bounds checks. |
| `compress-data` | Compress active data segments with known in-bounds offsets into one image per defined memory. Enabled at all levels. |

Leave GC load barriers enabled. `-fno-loadbar` is a test option and is
unsafe for modules with GC references. The collector relies on barriers to
update references when objects move.

</details>

To limit parallel compilation, use `-j N` or `WARMC_JOBS`. By default the
compiler considers module size, available processors, CPU affinity and
Linux cgroup v2 quotas. A quota of 1.5 CPUs counts as two. A small module
may use fewer workers. `-j1` forces serial compilation. The output is
independent of the worker count.

### How memory is protected

With guard pages, each 32-bit linear memory reserves 4 GiB of address
space plus a 32 MiB guard region. For accesses with small enough static
offsets, a fault in that region raises `out of bounds memory access`.
Other accesses use explicit bounds checks. Without guard pages, and
always for memory64, the compiler emits explicit checks unless it can
prove the access is safe.

A 64-bit memory reserves its declared maximum up to 4 TiB, or 64 GiB
without a maximum. If the reservation fails, the runtime retries with half
the size. Linux and macOS commit pages on demand. Windows commits them
when the memory is created or grows.

Functions that make calls check the stack on entry. Stack overflow traps
with `call stack exhausted`.

### What a trap leaves behind

If you inspect or reuse an instance after a trap, compile with
`-fexact-trap`. **No optimisation level enables it by default.** Without
it, the contents of memory, tables and globals after a trap are unspecified.
For example, the optimiser can remove a store that a later store would
overwrite, even if a trap could prevent the second store from running.

With `-fexact-trap`, the instance reflects every write before the trapping
instruction and none after it. The compiler preserves pending stores,
flushes globals before possible traps and checks vector ranges before
using them. On AArch64 it also checks wide stores and short bulk writes
before they start. The flag disables `trampoline`, `go-sp`, `dead-frames`
and `acc-tail` regardless of option order.

Inlining and escape analysis can still change when the stack or heap
runs out. On Apple silicon, `-O2 -fexact-trap` retained 94–99% of `-O2`
throughput for most benchmark suites, 82% for Go, 79% for AssemblyScript
and 65% for Haskell.

## Command-line reference

| Option | Meaning |
|---|---|
| `-o FILE` | Set the output path. See [Choosing a target](#choosing-a-target) for defaults. |
| `-c` | Write a relocatable object and stop. |
| `--shared` | Build a [shared library](#shared-libraries). |
| `--header PATH` | Write the shared library header here. The default is `PREFIX.h` beside the library. |
| `--target linux\|macos\|windows` | Select the target. Linux is the default. `darwin` is an alias for `macos`. |
| `--rt PATH` | Link this runtime archive or object. Defaults to `$WARMC_RT`. |
| `--wasi[=PATH]` | Link the WASI host and run `_start` for a core module or `wasi:cli/run` for a command component. |
| `-O0`, `-O1`, `-O2`, `-O3` | Choose the [optimisation level](#optimisation). The default is `-O2`. |
| `-fPASS`, `-fno-PASS` | Enable or disable a pass. |
| `-fexact-trap`, `-fno-exact-trap` | Control [instance state after a trap](#what-a-trap-leaves-behind). Off by default. |
| `-j N`, `-jN` | Limit the number of compiler threads. |
| `--profile=full\|deterministic` | Choose the Wasm profile. `deterministic` makes relaxed SIMD and NaN results platform-independent. The default is `full`. |
| `--profile` | Count instructions at run time. |
| `--symbol-prefix=P` | Set the prefix for [module descriptors](#embedding-compiled-modules-in-c) or shared library helpers. |
| `--custom-sections=default\|all\|none` | Select the [custom sections](#custom-sections) to keep. |
| `--no-export-names` | Keep only `_start` and `main` in the export table. Incompatible with components and `--shared`. |
| `--wasm=3.0` | Reject stack switching and both compact import formats. |
| `--no-function-names` | Use `wasm_func_N` symbols even when the name section provides function names. |
| `--no-dead-strip` | Keep unreferenced sections. |
| `-s`, `--strip` | Omit module and runtime function names from Linux and macOS executables. |
| `--system-ld`, `--ld PATH` | Use an external linker on Linux or macOS. `--ld` selects the linker and implies `--system-ld`. |
| `--native-module NAME` | Resolve a module's imports as [direct C calls](#calling-c-functions). Implies `--system-ld`. |
| `--link ARGS` | Pass shell-quoted objects, archives, `-framework` or `-l` options to the system linker. Repeat as needed. |
| `--keep-obj` | Keep the intermediate object file. |
| `-v` | Print the external link command. |
| `--validate-only`, `--emit-wasm`, `--print-ir`, `--stats` | [Validate, assemble or inspect code](#other-tools). |
| `--dump-*` | Inspect [components and WIT](#components-and-wit). |
| `--magic=D[:64]` | Print multiply, add and shift constants for unsigned division by `D`. Use `:64` for 64-bit division or commas for several divisors. |
| `-h`, `--help` | Print the option summary. |

`--target`, `--rt`, `--ld` and `--header` also accept `=`, as in `--target=macos`.

### Environment variables

| Compiler setting | Effect |
|---|---|
| `WARMC_RT`, `WARMC_WASI` | Default paths for `--rt` and `--wasi=`. |
| `WARMC_LD` | Select the external linker when `--system-ld` is active. |
| `WARMC_SYSTEM_LD` | Enable `--system-ld` if set to any value. |
| `WARMC_MACOS_LIBDIR` | Directory containing `libSystem.tbd` for external linking. The default comes from `xcrun`. |
| `WARMC_JOBS` | Default for `-j`. |
| `WARMC_CACHE` | Directory for cached compiler results. `make check` uses `build/warmc-cache`. |
| `WARMC_TIME` | Report phase timings, peak memory and slow functions. |
| `WARMC_PRINT_FN` | Print IR after each pass that changes the named function or `wasm_func_N` symbol. |
| `WARMC_LISTING` | Print final AArch64 IR, instruction offsets and register or stack assignments for comma-separated names, symbols or indices. |
| `WARMC_BBC` | Count basic block executions for up to eight AArch64 functions. Read the counters at `warmc_bbc` in a debugger. |
| `WARMC_TAILS_DEBUG` | Report which blocks `tails` copied or skipped. |
| `WARMC_CHECK_TYPES` | Compile in tests of the reference types and removed checks that the optimiser relied on. A wrong one traps. |
| `WARMC_RA2`, `WARMC_RA2_ASSIGN` | Enable experimental AArch64 SSA spilling. Set both to also use the alternative register allocator. |

The compiler cache keys on the compiler, arguments, input files, nearby
runtime archives and compiler settings. A hit restores the exit status,
stdout and stderr and hard-links the cached output. Validation errors and
inspection results can be cached. Crashes, external links and builds with
`--shared`, `--header`, `--keep-obj`, `--emit-wasm` or `--print-ir` bypass it.

| Runtime setting | Effect |
|---|---|
| `WARMC_GC_HEAP_KB` | Reserve space per heap. The default is 1 GiB, subject to Linux cgroup limits. |
| `WARMC_GC_COST` | Target share of run time for garbage collection, in percent. Defaults to 2. The collector waits for 2 MiB to 16 MiB of allocation, or a quarter of the heap if that is smaller, depending on what a cycle costs. `0` always waits for the upper limit. |
| `WARMC_GC_GROWTH` | Raise that upper limit to this percentage of the live data if it is larger. Defaults to 200. Live data includes table slots and the stacks of suspended continuations. |
| `WARMC_GC_ASSIST` | Let a program allocate this percentage of what the collector waits for, and at least 16 MiB, while a cycle runs before it waits for the marking to end. Defaults to 150. `0` never waits. |
| `WARMC_GC_MIN_KB` | Always wait for this much allocation (at most a quarter of the heap), or `WARMC_GC_GROWTH` if that is more, whatever a cycle costs. |
| `WARMC_GC_CONC` | Set to `0` to disable the background collector. |
| `WARMC_GC_STATS` | Print a GC report at exit. `2` also logs each cycle. |
| `WARMC_GC_STOP_WAIT_MS` | Wait up to this many milliseconds for the collector at exit. Defaults to 50. |
| `WARMC_GC_VERIFY`, `WARMC_GC_STRESS` | Verify the heap after each cycle or collect on every allocation, respectively. |
| `WARMC_GC_RELEASE` | Return free runs of at least this many bytes to the OS. The default of 0 keeps them. |
| `WARMC_CONT_STACK_KB` | Stack size per fibre in KiB. Defaults to 1,024 and rounds up to a multiple of 64. |
| `WARMC_RANDOM_SEED` | Make preview 1 `random_get` deterministic. |

| JIT setting | Effect |
|---|---|
| `WARMC_TIERED` | `1` enables tiering. `wait` also waits for each module to finish optimising. `host` waits for all modules on the first host call or WASI `fd_write`. |
| `WARMC_TIER_DEFER` | Install optimised code only when a caller waits for it. |
| `WARMC_TIER_DEBUG` | Log when each module switches tiers and how many functions change. |
| `WARMC_JIT_VENEERS` | Route AArch64 runtime calls through branch veneers. |

The compiler, runtime and JIT all read `WARMC_LIMITS_DEBUG` to report CPU
and heap limits. `WARMC_CGROUP_ROOT` redirects cgroup and `/proc` lookups
to a test tree. See [test/run_limits.sh](test/run_limits.sh) for an example.
For pass-specific diagnostics, search for `getenv` in `src/` and `rt_getenv`
in `rt/`.

## WebAssembly feature support

The same core features work ahead of time and in the JIT.

| Feature | Support |
|---|---|
| WebAssembly 1.0 and 2.0 | Multi-value, bulk memory, reference types, saturating conversions and sign extension |
| SIMD and relaxed SIMD | `v128` using NEON on AArch64 and AVX2 on x86-64 |
| Functions and GC | Tail calls, typed function references, structs, arrays, i31, recursive types, subtyping and casts |
| Exceptions | `try_table`, `throw`, `throw_ref` and `exnref`. Legacy `try`, `catch` and `delegate` are unsupported. |
| Memories and tables | memory64, table64, multi-memory and extended constant expressions |
| Compact imports | Both forms, `0x7f` for grouped imports and `0x7e` for imports that also share a type |
| Stack switching | Continuations, `cont.new`, `cont.bind`, `suspend`, `resume`, `resume_throw`, `resume_throw_ref`, `switch` and tags with results |
| Deterministic profile | `--profile=deterministic` |
| Text annotations | `(@custom ...)`, `(@producers ...)`, `(@dylink.0 ...)` and function names from `(@name ...)` or `$id` |
| Component Model | [Partial support](#components-and-wit) |

Shared memory, atomics, Wasm threads, stringref, wide arithmetic, custom
page sizes and custom descriptors are unsupported.

## How it works

The compiler uses the same pipeline for ahead-of-time and JIT compilation.

```text
.wat → assembler ─┐
                  ├→ parser → validator → SSA optimiser → native code
.wasm ────────────┘                                         │
                              ┌─────────────────────────────┤
                              ↓                             ↓
                     object file → linker              JIT loader
                                   ↓                        ↓
                         executable or library         host process
```

**Front end.** The assembler reads flat and folded WAT, inline imports and
exports, segments, GC types and annotations. The parser decodes the whole
module before validation. That way, a malformed function body still takes
precedence over an earlier validation error.

**Optimiser.** The compiler builds static single assignment (SSA) form
directly from Wasm locals. Blocks take parameters, and exception edges
lead to landing pads. The [optimisation passes](#optimisation) use
module-wide information about reachability, side effects and call targets.

**Machine code.** The AArch64 and x86-64 backends combine comparisons
with branches, fold address calculations into loads and stores, and use
vector instructions where possible. A linear-scan allocator tries several
spill strategies and keeps the cheapest. It can split live ranges around
loops and recompute cheap values instead of reloading them.

**Linker.** The built-in linker writes static ELF executables, signs
Mach-O binaries ad hoc and resolves PE imports from a built-in DLL table.
Linux and macOS keep local function names for profilers and debuggers.
Missing or unusable names fall back to `wasm_func_N`. Invalid name sections
are ignored. On Windows only the COFF object retains symbols.

**JIT loader.** The loader places code within branch range of the runtime
when possible (128 MiB on AArch64, 2 GiB on x86-64) and applies relocations.
An out-of-range AArch64 call goes through a short branch stub. For tiered
modules the loader replaces a reserved instruction at each function entry
with a branch to the optimised code. Existing function pointers stay valid.

**Runtime.** Linux uses raw system calls, macOS uses libSystem and
Windows uses Win32. The runtime initialises memories from data segments
and decompresses eligible segments at instantiation. It uses compact
unwind tables for both exceptions and GC stack walks.

- The collector finds roots using precise stack maps. It marks live objects
  and moves them off sparsely occupied pages. Coloured pointers and load
  barriers let compiled code follow relocated objects. A cycle starts on
  the program's thread, where a small heap takes a few microseconds. After
  about 0.1 ms of marking, a background thread takes over while the program
  runs. Cheap cycles run more often, so programs with little live data keep
  a heap of a few megabytes. A program that allocates faster than the thread
  marks waits for it. Each JIT store owns a heap. When all available
  collector threads are busy, additional stores collect on the calling
  thread.
- Each continuation owns a chain of fibres with guarded stacks. Resuming,
  switching or binding consumes the handle. Reusing it traps. A switch
  saves the current registers and stack pointer and jumps directly into
  compiled code on the other stack. The collector traces suspended frames
  through their handles and frees unreachable chains.

## Performance

On the Apple silicon machine used for the [recorded benchmarks](test/baseline.json),
warmc at `-O2` took **0.45× Wasmtime's time** across 364 kernels and
**1.02× native time** across the 300 with a comparable native result.

The benchmark divides warmc's run time by the reference time for each
kernel and reports the geometric mean. Lower is faster. Subtracting the
time for an empty program removes most startup costs. The
[JIT measurements](#compiling-in-the-jit) cover compilation separately.

### Against Wasmtime

The baseline uses Wasmtime 50.0.0. Seven kernels took longer under warmc.
Five were within 1.5%. The other two were `stdgo/memcpy` (1.12×), which
varied by more than 10% between runs, and `cppbench/algorithms` (1.04×),
which was sensitive to loop alignment.

<details>
<summary>Results by language, peak memory and benchmark settings</summary>

| Corpus | Source language | Kernels | warmc / Wasmtime | Range | `-O3` / Wasmtime | warmc / native | Range | `-O3` / native | Median peak RSS, MiB (warmc / Wasmtime / native) |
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

The original runs used TinyGo 0.43 (`-opt=2`), Go 1.27.3, Rust nightly
1.101 (`opt-level=3` with LTO), Zig 0.17 (`ReleaseFast`), AssemblyScript
0.28.20 (`-O3`), Kotlin 2.4.21, TeaVM 0.16.0 (`FULL`), wasi-sdk 34
(Clang 23.1 at `-O3`) and GHC 9.14 (`-O2`). Only Zig and AssemblyScript
explicitly enabled Wasm SIMD. GHC also ships some SIMD in its runtime and
libraries.

`make bench-record` interleaves warmc, Wasmtime and native runs and takes
the best of five rounds per kernel. `make bench-record-warmc` updates
only warmc's times using the best of seven rounds. The `stdgo` row used
that method. The `-O3` columns scale the recorded ratios by the time
ratio from five interleaved rounds of `-O3` and `-O2`.

</details>

### Against other engines

The same baseline includes three LLVM-based ahead-of-time compilers.
Each engine compiles a module once. The benchmark times loading and
execution, subtracts the empty-program time and includes only runs that
match warmc's output and take at least 5 ms.

| Engine | Kernels compared | warmc / engine | Median engine peak RSS |
|---|---:|---:|---:|
| Wasmtime 50.0.0 | 364 | 0.45 | 9.2 MiB |
| WAMR 2.4.5 | 284 | 0.48 | 18.3 MiB |
| WasmEdge 0.18.1 | 363 | 0.39 | 23.9 MiB |
| Wasmer 7.5.0 | 310 | 0.51 | 36.5 MiB |

warmc's median peak RSS was 2.2 MiB. On the 284 kernels common to all
engines, the ratios were 0.44 for Wasmtime, 0.48 for WAMR, 0.49 for
WasmEdge and 0.51 for Wasmer.

<details>
<summary>Per-engine results and coverage</summary>

| Corpus | Kernels | warmc / WAMR | Count | Range | warmc / WasmEdge | Count | Range | warmc / Wasmer | Count | Range |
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

WAMR skipped modules with exception tags and Wasmer skipped GC types.
WasmEdge ran all 364 kernels, but `ktbench/sum` took less than 5 ms.
warmc was slower on 25 kernels against WAMR, 27 against WasmEdge and
18 against Wasmer. The gaps exceeded 10% on 3, 4 and 2 kernels respectively.

The [benchmark driver](test/gobench.py) gives each engine an 8 MiB stack,
selects `--run-mode aot` for WasmEdge and reserves `x18` for macOS in WAMR.
On Apple silicon, WAMR's runtime builds from source and its x86-64 compiler
runs under Rosetta.

</details>

### Against native code

The native builds use `-O2` or the closest equivalent for each language.
Of the 300 timed kernels, 119 ran faster under warmc and another 50 were
within 10% of native. Wasmtime took 2.08× native time on the same set.

Some differences come from the toolchains and libraries. For example,
native Go uses hardware instructions for SHA-256, while its Wasm build
uses portable Go. Conversely, wasi-sdk implements `setjmp` and `longjmp`
with Wasm exceptions, avoiding macOS system calls to save and restore
signal masks.

Keep these caveats in mind when reading the native column.

- The baseline has no native comparison for AssemblyScript or Kotlin/Wasm.
  Native `vecbench/rowsum` and `hsbench/fib` ran in under 5 ms, so only
  their memory figures count.
- Integer widths and floating-point rounding differ on 45 kernels.
  Excluding those results gives a ratio of 1.03×.
- The Java comparison runs the same classes on Temurin 25.0.5. It
  subtracts an empty `main` but still includes interpretation and JIT
  compilation. TeaVM and the JDK also use different class libraries.
- Native Haskell uses `-with-rtsopts=-V0` to avoid a 10 ms wait at exit
  that would distort the empty-program measurement.

### At `-O3`

The recorded `-O3` build took 0.44× Wasmtime's time, 1.01× native time
and 0.991× the `-O2` time. Of the 364 kernels, 167 produced identical code
at both levels. The other 197 took 0.981× their `-O2` time. Individual
gains were larger for `cbench/structval` (0.54×) and `vecbench/horner`
(0.63×).

These measurements predate `acc-tail`, `float-reassoc` and `addr-nowrap`.
Review the [semantic changes at `-O3`](#optimisation) and rerun the
benchmarks on your hardware before choosing a level.

```sh
python3 test/gobench.py --corpus rsbench --rounds 5   # Compare with Wasmtime
python3 test/gobench.py --corpus rsbench --native     # Include native code
make engines                                         # Install the other engines
python3 test/gobench.py --corpus rsbench --engines
make bench-compare                                   # Compare with the baseline
make bench-ab BASE=origin/main                       # Compare two revisions
make bench-llvm                                      # Compare with wasm2c and Clang -O2
```

`make bench-record` replaces the baseline. Use `make bench-record-warmc`,
`make bench-record-o3` or `make bench-record-engines` to refresh just those
columns. `make bench-llvm` uses WABT's `wasm2c` and Clang on the same Wasm
input, with SIMDe for SIMD (`make simde`). It lists kernels where warmc
takes more than 5% longer.

### Compiling in the JIT

The same C API harness measured libwarmc and Wasmtime 50.0.1 (Cranelift)
on a 16-core Apple silicon machine. Times are the best of several builds
in a fresh process. Peak memory is the increase in `phys_footprint` during
the first compile. The tiered columns show elapsed time until the module
can run and until optimised code is installed.

| Module | warmc `-O2` | Ready at `-O0` | Tiered, optimised | Wasmtime | warmc peak | Wasmtime peak |
|---|---:|---:|---:|---:|---:|---:|
| Go's `net/http` server | 488 ms | 195 ms | 684 ms | 256 ms | 103 MiB | 266 MiB |
| Go, `text/template` | 285 ms | 117 ms | 403 ms | 144 ms | 91 MiB | 183 MiB |
| Zig, `divmod` | 467 ms | 175 ms | 643 ms | 99 ms | 86 MiB | 478 MiB |
| Haskell, `containers` | 174 ms | 115 ms | 289 ms | 165 ms | 70 MiB | 271 MiB |
| C++, `random` | 92 ms | 14.7 ms | 106 ms | 27 ms | 37 MiB | 61 MiB |
| Kotlin, `extensions` | 65 ms | 16.7 ms | 82 ms | 259 ms | 43 MiB | 235 MiB |
| Rust, `vecops` | 52 ms | 9.3 ms | 61 ms | 11 ms | 22 MiB | 34 MiB |
| C, `mathlib` | 41 ms | 5.6 ms | 47 ms | 6.3 ms | 11 MiB | 16 MiB |

Full `-O2` compilation took longer than Cranelift on most modules and
used less memory on all eight. With tiering, warmc could start sooner on
seven of the eight modules. Zig's `divmod` was the exception.

## Testing

Run `make smoke` for a quick check or `make check` for the full suite.
CI runs the smoke tests on pushes to `main` and pull requests, then the
full suite nightly with the benchmark corpora disabled. Test logs go to
`build/checklogs/`.

```sh
make smoke
make check
make check-encoder  # Compare encoder output with external assemblers
make check-spec     # Run the pinned WebAssembly specification tests
make conformance    # Write CONFORMANCE.md with results by proposal
make fuzz           # Compare random modules with wasm-interp
make fuzz-gc        # Compare optimisation levels on random GC modules
make fuzz-loops     # Compare them on random loops over memory and arrays
make fuzz-ways      # Compare them on random loops with exits, handlers and continuations
make fuzz-exits     # Compare them on random loops that tests in the body leave
make fuzz-cases     # Compare them on the test cases with random changes
make check-combos   # Test combinations of optimisation passes
make gc-jitter      # Vary collector scheduling
make check-linux    # Run Linux binaries in an arm64 Debian container
make check-tools    # Fetch test dependencies without running the suite
make check-mutants  # Check that the tests catch changes to compiler transforms
```

### Test requirements

Install Python 3.10+, Perl, WABT (`wat2wasm` and `wasm-interp`), Cargo and
Clang with the `wasm32` target and `wasm-ld`. Linux container tests use
Podman or Docker. The Java tests need a JDK 21 or newer. The Java shared
library and JIT examples require Java 22 or newer.

The [Makefile](Makefile) pins the WebAssembly tests, `wasm-tools`,
wasi-sdk, TeaVM and the Kotlin/Wasm standard library. `make check` fetches
the dependencies it needs and caches them under `build/`. Downloads go
through [test/fetch.sh](test/fetch.sh), which verifies them against
[test/fetch.sha256](test/fetch.sha256). The canonical ABI tests use a
pinned Component Model reference implementation and skip offline.

Language suites skip missing toolchains. For full coverage install
Wasmtime, TinyGo, Go, Rust with `wasm32-wasip1` and `wasm32-wasip2`, Zig,
`asc`, `kotlinc-wasm`, a JDK and `wasm32-wasi-ghc`.

Use the [same Wasmtime release as CI](.github/scripts/install-tools.sh).
The WASI tests compare results directly, and older releases handle empty
symlink targets and zero-byte TCP writes differently. Match `kotlinc` to
`KOTLIN_VERSION` in the Makefile. For Haskell, run `bootstrap.sh` from
[ghc-wasm-meta](https://gitlab.haskell.org/haskell-wasm/ghc-wasm-meta).
The benchmark driver finds the installation in `~/.ghc-wasm`.

### Test coverage

The pinned specification suite passed 7,285 validation checks and 61,125
execution checks per configuration, including module compilation and
instantiation. The recorded runs cover `-O0`, `-O1`, `-O2`,
`-O2 --profile=deterministic` and the JIT. `make check-spec` runs the
middle three configurations by default.

This covers 259 core files, compact imports, extended names and the stack
switching proposal's tests and 17 examples. It excludes `legacy/`,
top-level `custom/` and other proposals. warmc also assembled 5,453 text
modules byte for byte like `wasm-tools`.

<details>
<summary>What the other tests compare</summary>

- [Handwritten cases](test/cases/) and generated workloads run against
  WABT's `wasm-interp` and Wasmtime. The suite varies optimisation levels,
  pass combinations, register allocation and branch distances.
- WASI and component tests compare output, exit status, filesystem changes
  and socket behaviour with Wasmtime. Linux DNS tests use local name
  servers in an isolated container. The Go HTTP server tests cover
  concurrent clients, backpressure and disconnects.
- Language tests cover the benchmark suites and 332 smaller programs.
  TeaVM tests also compare patches and `StrictMath` results with the JVM.
  Run `python3 test/run_lwjgl.py` separately on a Mac with a display
  after building the [LWJGL dependencies](#lwjgl-3-programs-on-macos).
- [JIT tests](test/capi/) cover the C API, concurrent stores, callbacks,
  traps and suspended fibres. [Tiering tests](test/run_tiers.py) compare
  results before, during and after optimisation. The
  [embedding examples](example/jit/README.md) run with and without veneers.
- [Optimisation cases](test/cases_opt/) check results, instruction patterns
  and pass counters. [Mutation tests](test/mutants/) check whether changing
  a transformation breaks at least one test.
- Runtime tests cover [traps](test/cases_traps/), [state after a trap](test/run_trapstate.py),
  [GC](test/cases_gc/), [stack switching](test/run_cont.sh), memory64 and
  cgroup limits. Other checks cover [linked modules](test/cases_link/),
  object layout, symbols, custom sections and deterministic output across
  thread counts.
- On Linux and macOS the suite runs AddressSanitizer and ThreadSanitizer
  builds. Windows checks runtime structure offsets against `windows.h`.

</details>

### Test settings and caches

| Setting | Effect |
|---|---|
| `CHECK_BENCH=0` | Skip benchmark corpora. |
| `CHECK_ROWS=N` | Run at most `N` test groups at a time. All start at once by default. |
| `CHECK_SKIP_CASES="vector ..."` | Skip named cases in the regular and sanitiser runs. |
| `CHECK_TIMING=1` | Report wall and CPU time per test group. |
| `WARMC_TIMEOUT`, `WARMC_RUN_TIMEOUT` | Set the CPU time limit per compile and per test program. The wall time limit is ten times as long. |
| `FUZZ_SEED`, `FUZZ_COUNT` | Choose a seed and number of random modules. |
| `WARMC_NO_TESTCACHE=1` | Rerun tests without cached results. |
| `WARMC_CACHE_MB`, `WARMC_TESTCACHE_MB` | Limit the compiler and test caches. Defaults are 20 GB and 2 GB. |

`make check` caches compiler output in `build/warmc-cache` and test
results in `build/testcache`. Cache keys include inputs, tool versions,
commands and settings. After the run, caches over their limits shrink to
90% of the limit, starting with the least recently used entries.

## Repository layout

| Path | Contents |
|---|---|
| [src/](src/) | Parser, validator, WAT and WIT front ends, optimiser, code generators, linker, JIT and command-line tools |
| [include/](include/) | WebAssembly C API and libwarmc extensions |
| [rt/](rt/) | Runtime, embedding API, collector, stack switching, platform code and WASI hosts |
| [test/](test/) | Test drivers, fixtures, language suites, benchmarks, dependency checksums and TeaVM adapter |
| [example/](example/) | TinyGo and Kotlin programs and JIT hosts in ten languages |
| [lwjgl/](lwjgl/) | LWJGL build driver, TeaVM transformer, platform bindings and demo |
| [Makefile](Makefile) | Build, dependency pins, tests and benchmark targets |
| [.github/](.github/) | CI workflows and toolchain setup |

## Limitations

- Linux and macOS output requires AArch64. Windows output requires
  x86-64-v3. Windows supports WASI preview 1 without sockets. Native
  imports and `--system-ld` require Linux or macOS.
- Wasm threads, shared memories and atomics are unsupported. Hosts can
  still run separate JIT stores on different threads. Calls to one store
  or a single shared library instance run serially.
- [Components](#components-and-wit) require a statically resolvable graph,
  WASI 0.2 imports only and integer signatures for non-`run` exports.
  The canonical ABI is 32-bit. Async, threading, error contexts, adapters
  between different string encodings and `--shared` are unsupported.
- Exceptions and suspensions can't cross host frames. An unhandled
  suspension traps. Collection pauses while a host callback re-enters
  Wasm. On Windows, fibre stacks commit in full on first use and stack
  switching is incompatible with CET shadow stacks.
- A JIT store rejects imports and references from other stores. Only
  one module compiles at a time, though its functions compile in parallel.
  Active calls stay in their original tier until they return.
- Resource detection uses CPU affinity and Linux cgroup v2 limits.
  It ignores cgroup v1 and Windows job quotas. A Linux memory limit sizes
  each GC heap but doesn't cap linear memory or total process memory.

| Resource | Limit |
|---|---|
| Table | 2²⁰ entries |
| 32-bit memory | 65,535 pages, one page short of 4 GiB |
| 64-bit memory | 2²⁶ pages (4 TiB), or 2²⁰ pages (64 GiB) without a declared maximum |
| Guarded memories | 1,024 per process for linked programs, 4,096 for the JIT. The first 32-bit memory uses a reservation at any optimisation level. |
| Function frame | 1 MiB on AArch64, 128 MiB on x86-64 |
| Tail calls | If a module uses tail calls, every function type must fit its stack arguments in 512 bytes. |
| Instances | Linked programs retain up to 4,096 instances until exit. A JIT store supports 65,536 live instances and releases them when no references remain. |
