# Embedding the JIT

Each example uses [libwarmc](../../README.md#the-libwarmc-jit) to compile
and run [guest.wat](guest.wat) in the host process. All ten hosts use the
[WebAssembly C API](../../include/wasm.h) and [warmc extensions](../../include/warm.h).

## Build and run

From the repository root, run `make jit`, then the commands for your language.

- On macOS, use the commands below as written.
- On Linux, replace `libwarmc.dylib` with `libwarmc.so`.
- On Windows, link against `build/libwarmc.dll.a` and add `build/` to `PATH`
  so the host can load `libwarmc.dll`. Only the C and C++ examples have been
  tested on Windows.

| Host | Requirements | How it calls C |
|---|---|---|
| [C](c/host.c) | C compiler | Calls the API directly |
| [C++](cpp/host.cpp) | C++17 | Manages objects with `std::unique_ptr` and uses a lambda for the callback |
| [Java](java/Host.java) | Java 22+ | Uses `java.lang.foreign` and an upcall stub |
| [Kotlin](kotlin/Host.kt) | Kotlin/JVM and Java 22+ | Uses the same foreign function API as Java |
| [Haskell](haskell/Host.hs) | GHC | Wraps the callback with `wrapper` and marks `wasm_func_call` as `safe` to allow re-entry |
| [Go](go/) | Go with cgo | Exposes a Go callback to C with `//export` |
| [Node.js](node/host.mjs) | Node 26+ | Registers a callback with the experimental `node:ffi` module |
| [Bun](bun/host.js) | Bun | Creates a `JSCallback` with `bun:ffi` |
| [Zig](zig/) | Zig 0.16+ | Translates `wasm.h` with `addTranslateC` in `build.zig` |
| [Rust](rust/) | Rust 2024 edition | Declares functions with `extern "C"`, uses `#[repr(C)]` for structs and links libwarmc in `build.rs` |

```sh
# C
clang -Iinclude -o host example/jit/c/host.c -Lbuild -lwarmc -Wl,-rpath,build
./host example/jit/guest.wat

# C++
clang++ -std=c++17 -Iinclude -o host example/jit/cpp/host.cpp -Lbuild -lwarmc -Wl,-rpath,build
./host example/jit/guest.wat

# Java
java --enable-native-access=ALL-UNNAMED example/jit/java/Host.java build/libwarmc.dylib example/jit/guest.wat

# Kotlin
kotlinc example/jit/kotlin/Host.kt -include-runtime -d host.jar
java --enable-native-access=ALL-UNNAMED -jar host.jar build/libwarmc.dylib example/jit/guest.wat

# Haskell
ghc -O -outputdir build/hs -o host example/jit/haskell/Host.hs -Lbuild -lwarmc -optl-Wl,-rpath,build
./host example/jit/guest.wat

# Go
(cd example/jit/go && go build -o host . && ./host ../guest.wat)

# Node.js
node --no-warnings example/jit/node/host.mjs build/libwarmc.dylib example/jit/guest.wat

# Bun
bun example/jit/bun/host.js build/libwarmc.dylib example/jit/guest.wat

# Zig
(cd example/jit/zig && zig build -Doptimize=ReleaseSafe && zig-out/bin/host ../guest.wat)

# Rust
(cd example/jit/rust && cargo run --release -- ../guest.wat)
```

## Expected output

Every host prints the same [six lines](expected.out).

```text
log: Hello from wasm!
fib(90) = 2880067194370816120
div(7, 2) = 3
div(1, 0) trapped: integer divide by zero
peek(16) = 72
peek(65536) trapped: out of bounds memory access
```

`greet` calls `host.log` with the address and length of a string in guest
memory. The host reads and prints the string, then calls `fib` and `div`.
After catching the divide-by-zero trap, it can still call `peek`.

The guest has one 64 KiB page. Offset 16 holds the first byte of the
greeting (`H`, or 72). Offset 65536 is one byte past the end. libwarmc
turns the guard-page fault into a Wasm trap and passes unrelated faults
on to the host's handlers.

Run `python3 test/run_jit_examples.py` to check every example you can
build locally. The [test script](../../test/run_jit_examples.py) also runs
as part of `make check`.
