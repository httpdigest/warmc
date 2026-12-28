UNAME_S := $(shell uname -s)
UNAME_M := $(shell uname -m)

# Host personality: MINGW64_NT / CLANG64_NT / MSYS_NT come from MSYS2-family
# shells on Windows; the host build must be static there because the test
# harness spawns warmc with a scrubbed PATH (no DLL resolution).
ifneq (,$(findstring NT,$(UNAME_S)))
  HOST_OS     := windows
  EXE         := .exe
  HOST_TUNE   := -march=x86-64-v3
  # 16 MiB stack: mingw's 2 MiB default overflows on parser recursion that
  # the 8 MiB POSIX default absorbs; thread stacks inherit the same reserve.
  HOST_LDLIBS := -lpthread -static -Wl,--stack,16777216
else ifeq ($(UNAME_S)/$(UNAME_M),Darwin/arm64)
  HOST_OS     := macos
  EXE         :=
  HOST_TUNE   := -mcpu=apple-m4
  HOST_LDLIBS :=
else
  HOST_OS     := linux
  EXE         :=
  HOST_TUNE   :=
  # glibc keeps POSIX and BSD declarations -- clock_gettime, MAP_ANONYMOUS --
  # from a strict -std=c11 build unless it is asked for them.
  HOST_DEFS   := -D_GNU_SOURCE
  # -flto=thin objects are LLVM bitcode, which GNU ld, the usual default
  # linker, cannot read.
  HOST_LDLIBS := -lpthread -fuse-ld=lld
endif

# make predefines CC as cc, which `?=` leaves alone -- on Linux that is gcc,
# which knows neither -flto=thin nor the cross targets -- so replace only
# that built-in default, and keep a CC from the command line or environment.
ifeq ($(origin CC),default)
  CC := clang
endif
CFLAGS  ?= -std=c11 -O3 $(HOST_TUNE) $(HOST_DEFS) -flto=thin -fvisibility=hidden -fvisibility-inlines-hidden -fno-exceptions -fno-rtti -g -Wall -Wextra -Wno-unused-parameter
BUILD   ?= build
comma   := ,

# What every object is built by and with, which no .d file names (-MMD leaves
# the system's headers out): see TOOLCHAIN_ID below.
TOOLCHAIN_STAMP := $(BUILD)/.toolchain

XCC     ?= clang

# Appended to every link of a host program, for flags a build wants without
# replacing HOST_LDLIBS -- CI's ThinLTO cache directory, for one.
EXTRA_LDFLAGS ?=

RT_TUNE ?=

XFLAGS  ?= --target=aarch64-linux-gnu -O2 $(RT_TUNE) -ffreestanding -fno-stack-protector \
           -fno-builtin -nostdlib -mno-outline-atomics \
           -ffunction-sections -fdata-sections \
           -Wall -Wextra -Wno-unused-parameter
LD      ?= ld.lld

WARMC_SRC := src/main.c src/util.c src/a64.c src/x64.c src/parse.c src/opcodes.c \
             src/validate.c src/component.c src/wit.c src/wat.c \
             src/module_data.c src/elf.c src/macho.c src/coff.c src/pe.c src/ir.c src/ir_build.c \
             src/opt.c src/isel.c src/isel_x64.c src/codegen.c src/inline.c src/compile.c src/link.c src/canon.c src/witgen.c \
             src/clink.c src/shlib.c src/tramp.c src/gosp.c src/datapack.c src/limits.c \
             src/pagefit.c src/boxfn.c
RT_OBJS   := $(BUILD)/rt/rt.o $(BUILD)/rt/start.o $(BUILD)/rt/hook.o \
             $(BUILD)/rt/gcthook.o \
             $(BUILD)/rt/modules.o $(BUILD)/rt/component.o $(BUILD)/rt/lib.o

WARMC_HDRS := $(wildcard src/*.h src/*.inc) rt/const_ops.inc
RT_HDRS    := $(wildcard rt/*.h rt/*.inc)

# One object per source, so an edit recompiles that file alone.  Header
# dependencies come from the .d files clang writes with -MMD -MP, included
# at the foot of this file -- WARMC_HDRS is no longer a prerequisite of
# every object, which is what made one header touch rebuild all of src.
# The compile of the 22 sources is parallel work: build with `make -j`.
WARMC_OBJS := $(patsubst src/%.c,$(BUILD)/obj/%.o,$(WARMC_SRC))
ASAN_OBJS  := $(patsubst src/%.c,$(BUILD)/obj-asan/%.o,$(WARMC_SRC))
TSAN_OBJS  := $(patsubst src/%.c,$(BUILD)/obj-tsan/%.o,$(WARMC_SRC))
WARMC_DEPS := $(WARMC_OBJS:.o=.d) $(ASAN_OBJS:.o=.d) $(TSAN_OBJS:.o=.d)

DEPFLAGS   := -MMD -MP

MAC_OBJS  := $(BUILD)/rt/rt-macos.o $(BUILD)/rt/start-macos.o \
             $(BUILD)/rt/hook-macos.o $(BUILD)/rt/gcthook-macos.o \
             $(BUILD)/rt/modules-macos.o \
             $(BUILD)/rt/component-macos.o $(BUILD)/rt/lib-macos.o
MACFLAGS  ?= --target=arm64-apple-macos11 -DWARMC_DARWIN=1 -O2 $(RT_TUNE) -ffreestanding \
             -fno-stack-protector -fno-builtin -nostdlib -mno-outline-atomics \
             -Wall -Wextra -Wno-unused-parameter

# Windows x64 target runtime.
WIN_OBJS  := $(BUILD)/rt/rt-windows.o $(BUILD)/rt/start-windows.o \
             $(BUILD)/rt/hook-windows.o $(BUILD)/rt/gcthook-windows.o \
             $(BUILD)/rt/modules-windows.o \
             $(BUILD)/rt/component-windows.o $(BUILD)/rt/lib-windows.o
WINFLAGS  ?= --target=x86_64-pc-windows-gnu -DWARMC_WINDOWS=1 -O2 $(RT_TUNE) -ffreestanding \
             -fno-stack-protector -fno-builtin -nostdlib \
             -ffunction-sections -fdata-sections \
             -Wall -Wextra -Wno-unused-parameter

all: $(BUILD)/warmc$(EXE) $(BUILD)/warmrt.a $(BUILD)/warmrt-macos.a \
     $(BUILD)/warmrt-windows.a \
     $(BUILD)/warmgcth.a $(BUILD)/warmgcth-macos.a \
     $(BUILD)/warmgcth-windows.a \
     $(BUILD)/warmwasi.a $(BUILD)/warmwasi-macos.a \
     $(BUILD)/warmwasi-windows.a \
     $(BUILD)/warmwasip2.a $(BUILD)/warmwasip2-macos.a $(BUILD)/a64_test$(EXE) \
     $(BUILD)/datapack_test$(EXE) $(BUILD)/pagefit_test$(EXE)

$(BUILD)/obj/%.o: src/%.c $(TOOLCHAIN_STAMP)
	@mkdir -p $(BUILD)/obj
	$(CC) $(CFLAGS) $(DEPFLAGS) -c -o $@ $<

$(BUILD)/warmc$(EXE): $(WARMC_OBJS) $(TOOLCHAIN_STAMP)
	@mkdir -p $(BUILD)
	$(CC) $(CFLAGS) -o $@ $(WARMC_OBJS) $(HOST_LDLIBS) $(EXTRA_LDFLAGS)

# One pattern per runtime flavor; make picks the pattern with the shortest
# stem, so the suffixed ones win for suffixed objects.  start*.o (assembly)
# and wasi-stub*.o (built by warmc itself) keep explicit rules below.
$(BUILD)/rt/%.o: rt/%.c $(RT_HDRS) $(TOOLCHAIN_STAMP)
	@mkdir -p $(BUILD)/rt
	$(XCC) $(XFLAGS) -c -o $@ $<

$(BUILD)/rt/%-macos.o: rt/%.c $(RT_HDRS) $(TOOLCHAIN_STAMP)
	@mkdir -p $(BUILD)/rt
	$(XCC) $(MACFLAGS) -c -o $@ $<

$(BUILD)/rt/%-windows.o: rt/%.c $(RT_HDRS) $(TOOLCHAIN_STAMP)
	@mkdir -p $(BUILD)/rt
	$(XCC) $(WINFLAGS) -c -o $@ $<

$(BUILD)/rt/start.o: rt/start.S $(TOOLCHAIN_STAMP)
	@mkdir -p $(BUILD)/rt
	$(XCC) --target=aarch64-linux-gnu -c -o $@ rt/start.S

$(BUILD)/rt/start-macos.o: rt/start.S $(TOOLCHAIN_STAMP)
	@mkdir -p $(BUILD)/rt
	$(XCC) --target=arm64-apple-macos11 -DWARMC_DARWIN=1 -c -o $@ rt/start.S

$(BUILD)/rt/start-windows.o: rt/start_x64.S $(TOOLCHAIN_STAMP)
	@mkdir -p $(BUILD)/rt
	$(XCC) --target=x86_64-pc-windows-gnu -DWARMC_WINDOWS=1 -c -o $@ rt/start_x64.S

$(BUILD)/warmrt.a: $(RT_OBJS)
	@rm -f $@
	llvm-ar rcs $@ $(RT_OBJS) 2>/dev/null || ar rcs $@ $(RT_OBJS)

$(BUILD)/warmrt-windows.a: $(WIN_OBJS)
	@mkdir -p $(BUILD)
	llvm-ar rcs $@ $(WIN_OBJS)

$(BUILD)/warmrt-macos.a: $(MAC_OBJS)
	@rm -f $@
	llvm-ar rcs $@ $(MAC_OBJS)

$(BUILD)/warmgcth.a: $(BUILD)/rt/gcthtest.o $(RT_OBJS)
	@rm -f $@
	llvm-ar rcs $@ $(BUILD)/rt/gcthtest.o $(RT_OBJS) 2>/dev/null || \
	  ar rcs $@ $(BUILD)/rt/gcthtest.o $(RT_OBJS)

$(BUILD)/warmgcth-macos.a: $(BUILD)/rt/gcthtest-macos.o $(MAC_OBJS)
	@rm -f $@
	llvm-ar rcs $@ $(BUILD)/rt/gcthtest-macos.o $(MAC_OBJS)

$(BUILD)/warmgcth-windows.a: $(BUILD)/rt/gcthtest-windows.o $(WIN_OBJS)
	@rm -f $@
	llvm-ar rcs $@ $(BUILD)/rt/gcthtest-windows.o $(WIN_OBJS)

$(BUILD)/rt/wasi-stub.o: rt/wasi.wat $(BUILD)/warmc$(EXE)
	@mkdir -p $(BUILD)/rt
	$(BUILD)/warmc$(EXE) -O2 -c --symbol-prefix=warmc_wasi_stub -o $@ rt/wasi.wat

$(BUILD)/rt/wasi-stub-macos.o: rt/wasi.wat $(BUILD)/warmc$(EXE)
	@mkdir -p $(BUILD)/rt
	$(BUILD)/warmc$(EXE) -O2 -c --target=macos --symbol-prefix=warmc_wasi_stub \
	  -o $@ rt/wasi.wat

$(BUILD)/rt/wasi-stub-windows.o: rt/wasi.wat $(BUILD)/warmc$(EXE)
	@mkdir -p $(BUILD)/rt
	$(BUILD)/warmc$(EXE) -O2 -c --target=windows --symbol-prefix=warmc_wasi_stub \
	  -o $@ rt/wasi.wat

# A Linux program links no libc, so the Linux hosts carry rt/linuxposix.c:
# the POSIX surface rt/wasi.c and rt/wasifs.c call, over raw system calls.
WASI_OBJS := $(BUILD)/rt/wasi.o $(BUILD)/rt/wasifs.o $(BUILD)/rt/linuxposix.o \
             $(BUILD)/rt/wasi-stub.o
WASI_MOBJS := $(BUILD)/rt/wasi-macos.o $(BUILD)/rt/wasifs-macos.o \
              $(BUILD)/rt/wasi-stub-macos.o
# Windows has no libc behind the POSIX names rt/wasi.c and rt/wasifs.c call,
# so the archive carries rt/winposix.c, which is that whole surface over Win32.
WASI_WOBJS := $(BUILD)/rt/wasi-windows.o $(BUILD)/rt/wasifs-windows.o \
              $(BUILD)/rt/winposix-windows.o $(BUILD)/rt/wasi-stub-windows.o

$(BUILD)/warmwasi.a: $(WASI_OBJS)
	@rm -f $@
	llvm-ar rcs $@ $(WASI_OBJS) 2>/dev/null || ar rcs $@ $(WASI_OBJS)

$(BUILD)/warmwasi-macos.a: $(WASI_MOBJS)
	@rm -f $@
	llvm-ar rcs $@ $(WASI_MOBJS)

$(BUILD)/warmwasi-windows.a: $(WASI_WOBJS)
	@rm -f $@
	llvm-ar rcs $@ $(WASI_WOBJS)

P2_OBJS := $(BUILD)/rt/wasip2.o $(BUILD)/rt/wasifs.o $(BUILD)/rt/linuxposix.o
P2_MOBJS := $(BUILD)/rt/wasip2-macos.o $(BUILD)/rt/wasifs-macos.o

$(BUILD)/warmwasip2.a: $(P2_OBJS)
	@rm -f $@
	llvm-ar rcs $@ $(P2_OBJS) 2>/dev/null || ar rcs $@ $(P2_OBJS)

$(BUILD)/warmwasip2-macos.a: $(P2_MOBJS)
	@rm -f $@
	llvm-ar rcs $@ $(P2_MOBJS)

# libwarmc: warmc as a JIT behind the WebAssembly C API (include/wasm.h and
# include/warm.h), for the host alone -- the compiler, the runtime built to
# live in its host's process (WARMC_JIT: no entry point of its own), and
# src/jit.c, which places what the compiler makes where the runtime's calls
# reach.  build/jit/rtsyms.c is the runtime's symbols by name, which a
# module's relocations name, generated from its objects.  WASI is the
# runtime's own, over the system's POSIX surface: libSystem's on macOS,
# rt/linuxposix.c's system calls on Linux and rt/winposix.c's Win32 on
# Windows, as a program warmc links has it.
LIBWARMC_SRC  := src/jit.c src/capi.c
JIT_RT_SRC    := rt/rt.c rt/gcthook.c rt/jit.c rt/wasi.c rt/wasifs.c
ifeq ($(HOST_OS),macos)
  JIT_RTFLAGS := $(MACFLAGS) -DWARMC_JIT=1
  JIT_ASFLAGS := --target=arm64-apple-macos11 -DWARMC_DARWIN=1 -DWARMC_JIT=1
  JIT_START   := rt/start.S
  LIBWARMC    := $(BUILD)/libwarmc.dylib
  LIBWARMC_LD := -dynamiclib -install_name @rpath/libwarmc.dylib \
                 -Wl,-exported_symbols_list,src/libwarmc.exports -Wl,-dead_strip
  LIBWARMC_LIBS :=
  JIT_SYM_US  := _
  LIBOBJ      := $(BUILD)/obj
else ifeq ($(HOST_OS),windows)
  JIT_RT_SRC  += rt/winposix.c
  JIT_RTFLAGS := $(WINFLAGS) -DWARMC_JIT=1
  JIT_ASFLAGS := --target=x86_64-pc-windows-gnu -DWARMC_WINDOWS=1 -DWARMC_JIT=1
  JIT_START   := rt/start_x64.S
  LIBWARMC    := $(BUILD)/libwarmc.dll
  # what the runtime's Win32 calls are in, beside kernel32: WaitOnAddress
  # and ProcessPrng; the API's functions are the DLL's only
  # exports, wasm.h's WASM_API_EXTERN made dllexport where src/capi.c
  # defines them
  LIBWARMC_LD := -shared -Wl,--out-implib,$(BUILD)/libwarmc.dll.a
  LIBWARMC_LIBS := -lsynchronization -lbcryptprimitives
  JIT_SYM_US  :=
  LIBOBJ      := $(BUILD)/obj
else
  JIT_RT_SRC  += rt/linuxposix.c
  JIT_RTFLAGS := $(XFLAGS) -DWARMC_JIT=1 -fPIC
  JIT_ASFLAGS := --target=aarch64-linux-gnu -DWARMC_JIT=1 -fPIC
  JIT_START   := rt/start.S
  LIBWARMC    := $(BUILD)/libwarmc.so
  LIBWARMC_LD := -shared -Wl,--version-script=src/libwarmc.map -Wl,--gc-sections \
                 -Wl,-z,noexecstack
  LIBWARMC_LIBS :=
  JIT_SYM_US  :=
  # a shared object's code is position-independent and reaches its
  # thread-locals through the dynamic linker, which the program warmc's
  # objects are built for may not: the library has its own of them
  LIBOBJ      := $(BUILD)/obj-pic
endif
JIT_RT_OBJS   := $(patsubst rt/%.c,$(BUILD)/jit/rt-%.o,$(JIT_RT_SRC)) $(BUILD)/jit/rt-start.o
LIBWARMC_OBJS := $(patsubst src/%.c,$(LIBOBJ)/%.o,$(filter-out src/main.c,$(WARMC_SRC)) \
                   $(LIBWARMC_SRC))

$(BUILD)/obj-pic/%.o: src/%.c $(TOOLCHAIN_STAMP)
	@mkdir -p $(BUILD)/obj-pic
	$(CC) $(CFLAGS) -fPIC $(DEPFLAGS) -c -o $@ $<

$(BUILD)/jit/rt-%.o: rt/%.c $(RT_HDRS) $(TOOLCHAIN_STAMP)
	@mkdir -p $(BUILD)/jit
	$(XCC) $(JIT_RTFLAGS) -c -o $@ $<

$(BUILD)/jit/rt-start.o: $(JIT_START) $(TOOLCHAIN_STAMP)
	@mkdir -p $(BUILD)/jit
	$(XCC) $(JIT_ASFLAGS) -c -o $@ $<

# The table is every call the JIT's code may make of the runtime: one that
# came out empty -- llvm-nm missing, as CI's trimmed LLVM once had it --
# would place modules nowhere near the runtime, so the build stops there.
LLVM_NM ?= llvm-nm
$(BUILD)/jit/rtsyms.c: $(JIT_RT_OBJS)
	@$(LLVM_NM) --defined-only -g -j $(JIT_RT_OBJS) > $@.all
	@grep -E '^$(JIT_SYM_US)warmc_' $@.all | sed 's/^$(JIT_SYM_US)//' | \
	  LC_ALL=C sort -u > $@.names; rm -f $@.all
	@test -s $@.names || { echo "$@: $(LLVM_NM) found no warmc_ symbols in the runtime" >&2; \
	  rm -f $@.names; exit 1; }
	@{ echo '/* generated by the Makefile from the runtime'"'"'s objects */'; \
	   echo '#include "jit.h"'; \
	   awk '{ print "extern char " $$0 "[];" }' $@.names; \
	   echo 'const JitRtSym warmc_jit_rtsyms[] = {'; \
	   awk '{ print "  { \"" $$0 "\", " $$0 " }," }' $@.names; \
	   echo '};'; \
	   echo "const unsigned warmc_jit_nrtsyms = $$(wc -l < $@.names | tr -d ' ');"; } > $@.tmp
	@mv $@.tmp $@ && rm -f $@.names

$(BUILD)/jit/rtsyms.o: $(BUILD)/jit/rtsyms.c src/jit.h
	$(CC) $(CFLAGS) -fPIC -Isrc -c -o $@ $<

# rt/wasi.wat as a string: the types preview1 gives its functions, which
# warm_wasi_imports binds an import at only
$(BUILD)/jit/wasiwat.c: rt/wasi.wat
	@mkdir -p $(BUILD)/jit
	@{ echo '/* generated by the Makefile from rt/wasi.wat */'; \
	   echo 'const char warmc_jit_wasi_wat[] ='; \
	   sed -e 's/\\/\\\\/g' -e 's/"/\\"/g' -e 's/^/  "/' -e 's/$$/\\n"/' rt/wasi.wat; \
	   echo ';'; } > $@.tmp && mv $@.tmp $@

$(BUILD)/jit/wasiwat.o: $(BUILD)/jit/wasiwat.c
	$(CC) $(CFLAGS) -fPIC -c -o $@ $<

# What a serialised module must have been compiled by: this build's sources
# and toolchain, which wasm_module_deserialize checks for.
JIT_TAG_INPUTS := $(sort $(WARMC_SRC) $(LIBWARMC_SRC) $(JIT_RT_SRC) $(JIT_START) \
                  $(wildcard src/*.h src/*.inc rt/*.h rt/*.inc)) $(TOOLCHAIN_STAMP)
$(BUILD)/jit/buildtag.h: $(JIT_TAG_INPUTS)
	@mkdir -p $(BUILD)/jit
	@t=$$(cat $(JIT_TAG_INPUTS) | { sha256sum 2>/dev/null || shasum -a 256; } | cut -c1-16); \
	  echo "#define WARMC_JIT_BUILD_TAG 0x$${t}ull" > $@.tmp
	@cmp -s $@.tmp $@ && rm -f $@.tmp || mv $@.tmp $@

$(LIBOBJ)/jit.o: override CFLAGS += -include $(BUILD)/jit/buildtag.h
$(LIBOBJ)/jit.o: $(BUILD)/jit/buildtag.h
# override: a CFLAGS from make's command line (test/mutate.py's, a profiling
# build's) replaces a target's own += of it otherwise
$(LIBOBJ)/capi.o: override CFLAGS += -Iinclude -Irt

$(LIBWARMC): $(LIBWARMC_OBJS) $(BUILD)/jit/rtsyms.o $(BUILD)/jit/wasiwat.o $(JIT_RT_OBJS) \
             src/libwarmc.exports src/libwarmc.map
	$(CC) $(CFLAGS) $(LIBWARMC_LD) -o $@ $(filter %.o,$^) \
	  $(filter-out -Wl$(comma)--stack$(comma)%,$(if $(filter linux,$(HOST_OS)),$(filter-out -static,$(HOST_LDLIBS)),$(HOST_LDLIBS))) \
	  $(LIBWARMC_LIBS) $(EXTRA_LDFLAGS)

libwarmc: $(LIBWARMC)

# warmrun: a module run through the library, as `warmc --wasi` or the CLI
# harness would run it, written against the C API alone.  On Windows it
# links the DLL's import library, and finds the DLL beside itself.
ifeq ($(HOST_OS),macos)
  LIBWARMC_RPATH := -Wl,-rpath,@loader_path
else ifeq ($(HOST_OS),windows)
  LIBWARMC_RPATH :=
else
  LIBWARMC_RPATH := -Wl,-rpath,'$$ORIGIN'
endif
# the import library by name on Windows, where -static has -l look for
# static archives alone
ifeq ($(HOST_OS),windows)
  LIBWARMC_LINK := $(BUILD)/libwarmc.dll.a
else
  LIBWARMC_LINK := -L$(BUILD) -lwarmc $(LIBWARMC_RPATH)
endif

$(BUILD)/warmrun$(EXE): src/warmrun.c include/wasm.h include/warm.h $(LIBWARMC)
	$(CC) $(CFLAGS) -Iinclude -o $@ src/warmrun.c $(LIBWARMC_LINK) \
	  $(filter-out -Wl$(comma)--stack$(comma)%,$(HOST_LDLIBS)) $(EXTRA_LDFLAGS)

jit: $(LIBWARMC) $(BUILD)/warmrun$(EXE)

ASAN_CC ?= $(shell test -x /opt/homebrew/opt/llvm/bin/clang && \
                   echo /opt/homebrew/opt/llvm/bin/clang || echo $(CC))

ASAN_FLAGS ?= -fsanitize=address,undefined -fno-omit-frame-pointer \
              -fno-sanitize-recover=all
TSAN_FLAGS ?= -fsanitize=thread -fno-omit-frame-pointer

# The compilers, their flags, the link's and macOS's SDK, which build every
# object and program here and which no .d file names.  The stamp is written
# only when they change, and every object and program depends on it, so a new
# compiler or SDK, or a flag changed, rebuilds them all rather than linking
# old objects with new: after an SDK update ThinLTO warned of objects from two
# SDKs in one warmc.
TOOLCHAIN_ID := $(shell { $(CC) --version; $(XCC) --version; $(ASAN_CC) --version; \
                          xcrun --show-sdk-version; } 2>/dev/null | cksum | cut -d' ' -f1)-$(shell \
                printf '%s' '$(CFLAGS)|$(XFLAGS)|$(MACFLAGS)|$(WINFLAGS)|$(ASAN_FLAGS)|$(TSAN_FLAGS)|$(HOST_LDLIBS)|$(EXTRA_LDFLAGS)' | \
                cksum | cut -d' ' -f1)
$(shell mkdir -p $(BUILD) && { [ "$$(cat $(TOOLCHAIN_STAMP) 2>/dev/null)" = "$(TOOLCHAIN_ID)" ] || \
        echo "$(TOOLCHAIN_ID)" > $(TOOLCHAIN_STAMP); })

$(BUILD)/obj-asan/%.o: src/%.c $(TOOLCHAIN_STAMP)
	@mkdir -p $(BUILD)/obj-asan
	$(ASAN_CC) $(CFLAGS) $(ASAN_FLAGS) $(DEPFLAGS) -c -o $@ $<

$(BUILD)/warmc-asan$(EXE): $(ASAN_OBJS) $(TOOLCHAIN_STAMP)
	@mkdir -p $(BUILD)
	$(ASAN_CC) $(CFLAGS) $(ASAN_FLAGS) -o $@ $(ASAN_OBJS) $(HOST_LDLIBS) $(EXTRA_LDFLAGS)

# The Linux WASI 0.2 host's resolver, built for this machine with the
# sanitizers and put before name servers made up for it (test/run_dns.py).
$(BUILD)/dns_test$(EXE): test/dns_test.c rt/wasip2name.inc rt/wasip2dns.inc $(TOOLCHAIN_STAMP)
	@mkdir -p $(BUILD)
	$(ASAN_CC) -std=c11 -O1 -g -Wall -Wextra -Wno-unused-parameter -Wno-unused-function \
	  $(ASAN_FLAGS) -Irt -o $@ test/dns_test.c

asan: $(BUILD)/warmc-asan$(EXE) $(BUILD)/dns_test$(EXE)

$(BUILD)/obj-tsan/%.o: src/%.c $(TOOLCHAIN_STAMP)
	@mkdir -p $(BUILD)/obj-tsan
	$(ASAN_CC) $(CFLAGS) $(TSAN_FLAGS) $(DEPFLAGS) -c -o $@ $<

$(BUILD)/warmc-tsan$(EXE): $(TSAN_OBJS) $(TOOLCHAIN_STAMP)
	@mkdir -p $(BUILD)
	$(ASAN_CC) $(CFLAGS) $(TSAN_FLAGS) -o $@ $(TSAN_OBJS) $(HOST_LDLIBS) $(EXTRA_LDFLAGS)

tsan: $(BUILD)/warmc-tsan$(EXE)

$(BUILD)/a64_test$(EXE): test/a64_test.c $(WARMC_HDRS) \
                   $(BUILD)/obj/a64.o $(BUILD)/obj/util.o
	@mkdir -p $(BUILD)
	$(CC) $(CFLAGS) -o $@ test/a64_test.c $(BUILD)/obj/a64.o $(BUILD)/obj/util.o $(HOST_LDLIBS) $(EXTRA_LDFLAGS)

$(BUILD)/datapack_test$(EXE): test/datapack_test.c rt/lzunpack.inc $(WARMC_HDRS) \
                   $(BUILD)/obj/datapack.o $(BUILD)/obj/util.o
	@mkdir -p $(BUILD)
	$(CC) $(CFLAGS) -Wno-unused-function -o $@ test/datapack_test.c $(BUILD)/obj/datapack.o \
	  $(BUILD)/obj/util.o $(HOST_LDLIBS) $(EXTRA_LDFLAGS)

$(BUILD)/pagefit_test$(EXE): test/pagefit_test.c src/pagefit.h $(BUILD)/obj/pagefit.o
	@mkdir -p $(BUILD)
	$(CC) $(CFLAGS) -o $@ test/pagefit_test.c $(BUILD)/obj/pagefit.o $(HOST_LDLIBS) $(EXTRA_LDFLAGS)

$(BUILD)/x64_test$(EXE): test/x64_test.c $(WARMC_HDRS) \
                   $(BUILD)/obj/x64.o $(BUILD)/obj/util.o
	@mkdir -p $(BUILD)
	$(CC) $(CFLAGS) -o $@ test/x64_test.c $(BUILD)/obj/x64.o $(BUILD)/obj/util.o $(HOST_LDLIBS) $(EXTRA_LDFLAGS)

check-encoder: $(BUILD)/a64_test$(EXE) $(BUILD)/x64_test$(EXE)
	@./test/run_a64_test.sh $(BUILD)
	@./test/run_x64_test.sh $(BUILD)

# The testsuite checkout, wasm-tools and the Kotlin stdlib are cached under
# $(BUILD), and a cached copy is only good while it is the pinned version.
# Each rule leaves a stamp naming the version it fetched, so bumping a pin
# fetches again instead of testing against whatever an older pin left behind.
# Every file downloaded here goes through test/fetch.sh, which checks it
# against the SHA-256 test/fetch.sha256 records for its URL.
TESTSUITE_COMMIT := 8e2554a5363cfc97c12b99604cde12bd04c4e11c
TESTSUITE_STAMP  := $(BUILD)/testsuite/.commit-$(TESTSUITE_COMMIT)

$(TESTSUITE_STAMP):
	@mkdir -p $(BUILD)
	@test -d $(BUILD)/testsuite/.git || \
	  git clone -q https://github.com/WebAssembly/testsuite.git $(BUILD)/testsuite
	@cd $(BUILD)/testsuite && { git checkout -q $(TESTSUITE_COMMIT) 2>/dev/null || \
	  { git fetch -q origin && git checkout -q $(TESTSUITE_COMMIT); }; }
	@rm -f $(BUILD)/testsuite/.commit-*
	@touch $@

# The stack-switching proposal's tests, which its own repository keeps
# (test/core/stack-switching), pinned likewise
STACK_SWITCHING_COMMIT := f0b43efd4952e6520592e4d601f2c271ea6cd659
STACK_SWITCHING_STAMP  := $(BUILD)/stack-switching/.commit-$(STACK_SWITCHING_COMMIT)

$(STACK_SWITCHING_STAMP):
	@mkdir -p $(BUILD)
	@test -d $(BUILD)/stack-switching/.git || \
	  git clone -q https://github.com/WebAssembly/stack-switching.git $(BUILD)/stack-switching
	@cd $(BUILD)/stack-switching && { git checkout -q $(STACK_SWITCHING_COMMIT) 2>/dev/null || \
	  { git fetch -q origin && git checkout -q $(STACK_SWITCHING_COMMIT); }; }
	@rm -f $(BUILD)/stack-switching/.commit-*
	@touch $@

testsuite: $(TESTSUITE_STAMP) $(STACK_SWITCHING_STAMP)

# test/spec/run.py reads this line to know which version to insist on.
WASM_TOOLS_VERSION := 1.264.0
WASM_TOOLS_STAMP   := $(BUILD)/tools/.wasm-tools-$(WASM_TOOLS_VERSION)

$(WASM_TOOLS_STAMP):
	@command -v cargo >/dev/null 2>&1 || { \
	  echo "make wasm-tools: cargo not found; it is what builds the .wast converter"; \
	  exit 1; }
	cargo install --root $(BUILD)/tools --locked --force \
	  --version $(WASM_TOOLS_VERSION) wasm-tools
	@rm -f $(BUILD)/tools/.wasm-tools-*
	@touch $@

wasm-tools: $(WASM_TOOLS_STAMP)

# The Kotlin the corpora are built with, which CI installs too
# (.github/scripts/install-language-tools.sh, whose KOTLIN_VERSION must match):
# the klib is the compiler's own stdlib, so a kotlinc of another version is
# refused rather than given this one's.  What kotlinc says its version is, as
# JAVAC_VERSION below, is asked where it is read and not each time this file
# is: either starts a JVM, together four seconds of processor time.
KOTLIN_VERSION   := 2.5.0
KOTLINC_VERSION   = $(shell kotlinc -version 2>&1 | sed -n 's/.*kotlinc-jvm \([0-9.]*\).*/\1/p')
KOTLIN_WASI_KLIB := $(BUILD)/tools/kotlin-stdlib-wasm-wasi.klib
# test/gobench.py looks for this stamp to tell a stale klib from a missing one.
KOTLIN_STAMP     := $(BUILD)/tools/.kotlin-stdlib-$(KOTLIN_VERSION)

$(KOTLIN_STAMP):
	@command -v kotlinc-wasm >/dev/null 2>&1 || { \
	  echo "make kotlin-stdlib: kotlinc-wasm not found (brew install kotlin)"; \
	  exit 1; }
	@test "$(KOTLINC_VERSION)" = "$(KOTLIN_VERSION)" || { \
	  echo "make kotlin-stdlib: kotlinc is $(or $(KOTLINC_VERSION),of no version it says), the pin is $(KOTLIN_VERSION)"; \
	  exit 1; }
	@mkdir -p $(BUILD)/tools
	test/fetch.sh \
	  "https://repo1.maven.org/maven2/org/jetbrains/kotlin/kotlin-stdlib-wasm-wasi/$(KOTLIN_VERSION)/kotlin-stdlib-wasm-wasi-$(KOTLIN_VERSION).klib" \
	  $(KOTLIN_WASI_KLIB)
	@rm -f $(BUILD)/tools/.kotlin-stdlib-*
	@touch $@

kotlin-stdlib: $(KOTLIN_STAMP)

# TeaVM, Java to wasm GC, for test/javabench and test/javatests: its compiler
# and class library, and what they load, from Maven Central.  TeaVM publishes
# no command-line jar for this release, so test/teavm/TeaVMBuild.java drives
# its tooling API.  The JDK is the machine's (javac 21 or later), and the
# corpora skip themselves without one.  test/teavm/patches fix bugs of this
# release in the sources of the artifacts they name, which are fetched too,
# and are compiled into $(TEAVM_DIR)/patched, ahead of the jars.
TEAVM_VERSION := 0.17.1
# What teavm-classlib loads, at their newest releases (its pom names joda-time
# 2.12.2).  The stamp names them, so that raising one fetches again.
JODA_TIME_VERSION := 2.15.2
JZLIB_VERSION     := 1.1.3
TEAVM_DIR     := $(BUILD)/tools/teavm-$(TEAVM_VERSION)
TEAVM_STAMP   := $(TEAVM_DIR)/.complete-joda-$(JODA_TIME_VERSION)-jzlib-$(JZLIB_VERSION)
TEAVM_JARS := \
  $(foreach a,tooling core classlib interop platform jso jso-apis jso-impl \
      metaprogramming-api metaprogramming-impl extension-apis extension-spi \
      extension-spi-util relocated-libs-asm relocated-libs-asm-analysis \
      relocated-libs-asm-commons relocated-libs-asm-tree relocated-libs-asm-util \
      relocated-libs-hppc relocated-libs-rhino,\
    org/teavm/teavm-$(a)/$(TEAVM_VERSION)/teavm-$(a)-$(TEAVM_VERSION).jar) \
  joda-time/joda-time/$(JODA_TIME_VERSION)/joda-time-$(JODA_TIME_VERSION).jar \
  com/jcraft/jzlib/$(JZLIB_VERSION)/jzlib-$(JZLIB_VERSION).jar
TEAVM_SOURCES := core classlib
TEAVM_SOURCES_STAMP := $(TEAVM_DIR)/sources/.complete
TEAVM_PATCHED := $(TEAVM_DIR)/patched/.complete
JAVAC_VERSION  = $(shell javac -version 2>&1 | sed -n 's/^javac \([0-9][0-9]*\).*/\1/p')

$(TEAVM_STAMP):
	@test -n "$(JAVAC_VERSION)" || { \
	  echo "make teavm: javac not found (TeaVM runs on a JDK, 21 or later)"; exit 1; }
	@rm -rf $(BUILD)/tools/teavm-*
	@mkdir -p $(TEAVM_DIR)
	@for j in $(TEAVM_JARS); do \
	  test/fetch.sh "https://repo1.maven.org/maven2/$$j" $(TEAVM_DIR)/$$(basename $$j) || \
	    { echo "make teavm: cannot fetch $$j"; exit 1; }; \
	done
	@touch $@

# A stamp of their own, so that a TeaVM fetched before they were is completed.
$(TEAVM_SOURCES_STAMP): $(TEAVM_STAMP)
	@rm -rf $(TEAVM_DIR)/sources
	@mkdir -p $(TEAVM_DIR)/sources
	@for a in $(TEAVM_SOURCES); do \
	  j=org/teavm/teavm-$$a/$(TEAVM_VERSION)/teavm-$$a-$(TEAVM_VERSION)-sources.jar; \
	  test/fetch.sh "https://repo1.maven.org/maven2/$$j" $(TEAVM_DIR)/sources/$$(basename $$j) || \
	    { echo "make teavm: cannot fetch $$j"; exit 1; }; \
	done
	@touch $@

# The directory too, so that removing a patch rebuilds them.
$(TEAVM_PATCHED): $(TEAVM_SOURCES_STAMP) test/teavm/patch.py test/teavm/patches \
                  $(wildcard test/teavm/patches/*.patch)
	@python3 test/teavm/patch.py $(TEAVM_DIR)

teavm: $(TEAVM_PATCHED)

# Temurin, the JDK the Java corpora's native column runs: the same classes
# TeaVM compiles, on the JVM and its JIT.  Only a native record needs it
# (`make bench-record`, `gobench.py --native`), so `make check` does not fetch
# it.  Adoptium's newest release, versioned like TeaVM's directory; Temurin
# 27 has no build for x64 macOS.
TEMURIN_VERSION := 27.0.1.1+4
TEMURIN_HOST    := $(strip \
  $(if $(filter Darwin-arm64,$(UNAME_S)-$(UNAME_M)),aarch64_mac) \
  $(if $(filter Linux-aarch64 Linux-arm64,$(UNAME_S)-$(UNAME_M)),aarch64_linux) \
  $(if $(filter Linux-x86_64,$(UNAME_S)-$(UNAME_M)),x64_linux))
TEMURIN_DIR     := $(BUILD)/tools/temurin-$(TEMURIN_VERSION)
TEMURIN_STAMP   := $(TEMURIN_DIR)/.complete
TEMURIN_FEATURE := $(firstword $(subst ., ,$(TEMURIN_VERSION)))

$(TEMURIN_STAMP):
	@test -n "$(TEMURIN_HOST)" || { \
	  echo "make temurin: Adoptium publishes no Temurin tarball for this host"; exit 1; }
	@rm -rf $(BUILD)/tools/temurin-*
	@mkdir -p $(TEMURIN_DIR)
	test/fetch.sh \
	  "https://github.com/adoptium/temurin$(TEMURIN_FEATURE)-binaries/releases/download/jdk-$(subst +,%2B,$(TEMURIN_VERSION))/OpenJDK$(TEMURIN_FEATURE)U-jdk_$(TEMURIN_HOST)_hotspot_$(subst +,_,$(TEMURIN_VERSION)).tar.gz" \
	  $(TEMURIN_DIR).tar.gz
	@tar xzf $(TEMURIN_DIR).tar.gz -C $(TEMURIN_DIR) --strip-components=1
	@rm -f $(TEMURIN_DIR).tar.gz
	@touch $@

temurin: $(TEMURIN_STAMP)

# The other engines test/gobench.py times warmc against, each in its
# ahead-of-time mode (--engines): WasmEdge and Wasmer as released, and WAMR.
# On arm64 macOS alone, where the baseline is recorded.  WAMR publishes no
# arm64 macOS binaries: its runtime, iwasm, is built here from the release's
# source, and its compiler, wamrc, is the x86-64 release run under Rosetta --
# it compiles for whatever target it is told -- beside a zstd built for
# x86-64, which it loads from a path of Homebrew's.
WASMEDGE_VERSION := 0.19.0
WASMER_VERSION   := 7.6.0
WAMR_VERSION     := 2.4.6
ZSTD_VERSION     := 1.6.0
ENGINES_DIR      := $(BUILD)/tools/engines
ENGINES_STAMP    := $(ENGINES_DIR)/.wasmedge-$(WASMEDGE_VERSION)-wasmer-$(WASMER_VERSION)-wamr-$(WAMR_VERSION)

$(ENGINES_STAMP):
	@test "$(UNAME_S)-$(UNAME_M)" = Darwin-arm64 || { \
	  echo "make engines: the engines are fetched for arm64 macOS alone so far"; exit 1; }
	@command -v cmake >/dev/null 2>&1 || { echo "make engines: cmake not found (WAMR's runtime is built with it)"; exit 1; }
	@arch -x86_64 /usr/bin/true 2>/dev/null || { \
	  echo "make engines: WAMR's compiler is an x86-64 program: install Rosetta (softwareupdate --install-rosetta)"; exit 1; }
	@rm -rf $(ENGINES_DIR)
	@mkdir -p $(ENGINES_DIR)/wasmedge $(ENGINES_DIR)/wasmer $(ENGINES_DIR)/wamr $(ENGINES_DIR)/wamrc $(ENGINES_DIR)/zstd
	test/fetch.sh \
	  "https://github.com/WasmEdge/WasmEdge/releases/download/$(WASMEDGE_VERSION)/WasmEdge-$(WASMEDGE_VERSION)-darwin_arm64.tar.gz" \
	  $(ENGINES_DIR)/wasmedge.tar.gz
	test/fetch.sh \
	  "https://github.com/wasmerio/wasmer/releases/download/v$(WASMER_VERSION)/wasmer-darwin-arm64.tar.gz" \
	  $(ENGINES_DIR)/wasmer.tar.gz
	test/fetch.sh \
	  "https://github.com/bytecodealliance/wasm-micro-runtime/archive/refs/tags/WAMR-$(WAMR_VERSION).tar.gz" \
	  $(ENGINES_DIR)/wamr.tar.gz
	test/fetch.sh \
	  "https://github.com/bytecodealliance/wasm-micro-runtime/releases/download/WAMR-$(WAMR_VERSION)/wamrc-$(WAMR_VERSION)-x86_64-macos-15-intel.tar.gz" \
	  $(ENGINES_DIR)/wamrc.tar.gz
	test/fetch.sh \
	  "https://github.com/facebook/zstd/releases/download/v$(ZSTD_VERSION)/zstd-$(ZSTD_VERSION).tar.gz" \
	  $(ENGINES_DIR)/zstd.tar.gz
	@tar xzf $(ENGINES_DIR)/wasmedge.tar.gz -C $(ENGINES_DIR)/wasmedge
	@tar xzf $(ENGINES_DIR)/wasmer.tar.gz -C $(ENGINES_DIR)/wasmer
	@tar xzf $(ENGINES_DIR)/wamr.tar.gz -C $(ENGINES_DIR)/wamr --strip-components=1
	@tar xzf $(ENGINES_DIR)/wamrc.tar.gz -C $(ENGINES_DIR)/wamrc
	@tar xzf $(ENGINES_DIR)/zstd.tar.gz -C $(ENGINES_DIR)/zstd --strip-components=1
	@rm -f $(ENGINES_DIR)/*.tar.gz
	@xattr -dr com.apple.quarantine $(ENGINES_DIR) 2>/dev/null || true
	@# the library wamrc asks for, for the machine it was built for, and its
	@# path in wamrc's own
	$(MAKE) -C $(ENGINES_DIR)/zstd/lib libzstd CC="clang -arch x86_64" >$(ENGINES_DIR)/zstd.log 2>&1 || { \
	  tail -20 $(ENGINES_DIR)/zstd.log; exit 1; }
	@install_name_tool -change /usr/local/opt/zstd/lib/libzstd.1.dylib \
	  $(abspath $(ENGINES_DIR))/zstd/lib/libzstd.1.dylib $(ENGINES_DIR)/wamrc/wamrc
	@# iwasm: the runtime that loads what wamrc makes
	@mkdir -p $(ENGINES_DIR)/iwasm
	cd $(ENGINES_DIR)/iwasm && cmake ../wamr/product-mini/platforms/darwin -DCMAKE_BUILD_TYPE=Release \
	  -DWAMR_BUILD_TARGET=AARCH64 -DWAMR_BUILD_AOT=1 -DWAMR_BUILD_INTERP=1 -DWAMR_BUILD_FAST_INTERP=1 \
	  -DWAMR_BUILD_JIT=0 -DWAMR_BUILD_LIBC_WASI=1 -DWAMR_BUILD_LIBC_BUILTIN=1 -DWAMR_BUILD_SIMD=1 \
	  -DWAMR_BUILD_REF_TYPES=1 -DWAMR_BUILD_BULK_MEMORY=1 -DWAMR_BUILD_TAIL_CALL=1 >cmake.log 2>&1 && \
	  $(MAKE) >make.log 2>&1 || { tail -20 $(abspath $(ENGINES_DIR))/iwasm/make.log; exit 1; }
	@$(ENGINES_DIR)/wasmedge/bin/wasmedge --version | head -1
	@$(ENGINES_DIR)/wasmer/bin/wasmer --version
	@$(ENGINES_DIR)/wamrc/wamrc --version
	@$(ENGINES_DIR)/iwasm/iwasm --version | head -1
	@touch $@

engines: $(ENGINES_STAMP)

# GLFW, for lwjgl/: the release's macOS binaries, its static library and
# headers, which lwjgl/build.py links a program against.
GLFW_VERSION := 3.5.1
GLFW_DIR     := $(BUILD)/tools/glfw-$(GLFW_VERSION)
GLFW_STAMP   := $(GLFW_DIR)/.complete

$(GLFW_STAMP):
	@test "$(UNAME_S)" = Darwin || { echo "make glfw: lwjgl/ is macOS's alone so far"; exit 1; }
	@rm -rf $(BUILD)/tools/glfw-*
	@mkdir -p $(BUILD)/tools
	test/fetch.sh \
	  "https://github.com/glfw/glfw/releases/download/$(GLFW_VERSION)/glfw-$(GLFW_VERSION).bin.MACOS.zip" \
	  $(GLFW_DIR).zip
	@cd $(BUILD)/tools && unzip -q glfw-$(GLFW_VERSION).zip && mv glfw-$(GLFW_VERSION).bin.MACOS glfw-$(GLFW_VERSION)
	@rm -f $(GLFW_DIR).zip
	@touch $@

glfw: $(GLFW_STAMP)

# LWJGL 3, for lwjgl/: the jars of its core, GLFW and OpenGL bindings, which
# lwjgl/build.py compiles a program against and hands TeaVM.
LWJGL_VERSION   := 3.4.3
LWJGL_DIR       := $(BUILD)/tools/lwjgl-$(LWJGL_VERSION)
LWJGL_STAMP     := $(LWJGL_DIR)/.complete
LWJGL_ARTIFACTS := lwjgl lwjgl-glfw lwjgl-opengl

$(LWJGL_STAMP):
	@rm -rf $(BUILD)/tools/lwjgl-*
	@mkdir -p $(LWJGL_DIR)
	@for a in $(LWJGL_ARTIFACTS); do \
	  j=org/lwjgl/$$a/$(LWJGL_VERSION)/$$a-$(LWJGL_VERSION).jar; \
	  test/fetch.sh "https://repo1.maven.org/maven2/$$j" $(LWJGL_DIR)/$$(basename $$j) || \
	    { echo "make lwjgl: cannot fetch $$j"; exit 1; }; \
	done
	@touch $@

lwjgl: $(LWJGL_STAMP)

# clang, wasm-ld and a WASI sysroot for test/cbench and test/cppbench.  The
# release, not a distribution's packages: its C++ library comes built both with
# and without exceptions, and the kernels that throw need the former.
WASI_SDK_VERSION := 35
WASI_SDK_HOST    := $(strip \
  $(if $(filter Darwin-arm64,$(UNAME_S)-$(UNAME_M)),arm64-macos) \
  $(if $(filter Darwin-x86_64,$(UNAME_S)-$(UNAME_M)),x86_64-macos) \
  $(if $(filter Linux-aarch64 Linux-arm64,$(UNAME_S)-$(UNAME_M)),arm64-linux) \
  $(if $(filter Linux-x86_64,$(UNAME_S)-$(UNAME_M)),x86_64-linux))
# Versioned, so raising WASI_SDK_VERSION replaces the old release.
WASI_SDK_STAMP   := $(BUILD)/tools/.wasi-sdk-$(WASI_SDK_VERSION)

$(WASI_SDK_STAMP):
	@test -n "$(WASI_SDK_HOST)" || { \
	  echo "make wasi-sdk: wasi-sdk publishes no release for this host"; exit 1; }
	@mkdir -p $(BUILD)/tools
	@rm -rf $(BUILD)/tools/wasi-sdk
	test/fetch.sh \
	  "https://github.com/WebAssembly/wasi-sdk/releases/download/wasi-sdk-$(WASI_SDK_VERSION)/wasi-sdk-$(WASI_SDK_VERSION).0-$(WASI_SDK_HOST).tar.gz" \
	  $(BUILD)/tools/wasi-sdk.tar.gz
	@mkdir -p $(BUILD)/tools/wasi-sdk
	@tar xzf $(BUILD)/tools/wasi-sdk.tar.gz -C $(BUILD)/tools/wasi-sdk --strip-components=1
	@rm -f $(BUILD)/tools/wasi-sdk.tar.gz $(BUILD)/tools/.wasi-sdk-*
	@touch $@

wasi-sdk: $(WASI_SDK_STAMP)

# SIMDe, the portable SIMD headers wasm2c's C for SIMD kernels needs, for
# test/llvm_compare.py
SIMDE_VERSION := 0.8.4
SIMDE_STAMP   := $(BUILD)/tools/simde-$(SIMDE_VERSION)/.fetched

$(SIMDE_STAMP):
	@mkdir -p $(BUILD)/tools
	@rm -rf $(BUILD)/tools/simde-*
	test/fetch.sh \
	  "https://github.com/simd-everywhere/simde/archive/refs/tags/v$(SIMDE_VERSION).tar.gz" \
	  $(BUILD)/tools/simde.tar.gz
	@mkdir -p $(BUILD)/tools/simde-$(SIMDE_VERSION)
	@tar xzf $(BUILD)/tools/simde.tar.gz -C $(BUILD)/tools/simde-$(SIMDE_VERSION) --strip-components=1
	@rm -f $(BUILD)/tools/simde.tar.gz
	@touch $@

simde: $(SIMDE_STAMP)

# `make check` brings the pinned tools up to date first, and the official
# testsuite its spec row runs; ktbench skips itself without a Kotlin
# compiler, so the stdlib is only fetched when there is one, TeaVM only with
# a JDK to run it, and wasi-sdk only where it publishes a release.
# hsbench's GHC is not fetched: ghc-wasm-meta installs it, and the corpus
# skips itself without.
CHECK_TOOLS  = wasm-tools testsuite $(if $(KOTLINC_VERSION),kotlin-stdlib) \
               $(if $(JAVAC_VERSION),teavm) $(if $(WASI_SDK_HOST),wasi-sdk)

SPEC_LEVELS ?= -O1,-O2,-O2 --profile=deterministic

check-spec: $(BUILD)/warmc$(EXE) $(BUILD)/warmrt.a $(BUILD)/warmrt-macos.a \
            $(TESTSUITE_STAMP) $(WASM_TOOLS_STAMP)
	@python3 test/spec/run.py "--levels=$(SPEC_LEVELS)"

conformance: $(BUILD)/warmc$(EXE) $(BUILD)/warmrt.a $(BUILD)/warmrt-macos.a \
             $(TESTSUITE_STAMP) $(WASM_TOOLS_STAMP)
	@{ \
	  echo '# Conformance'; \
	  echo; \
	  echo 'Generated by `make conformance`. Do not edit.'; \
	  echo; \
	  echo 'The upstream WebAssembly testsuite, pinned, grouped by proposal'; \
	  echo '(see `test/spec/proposals.py` for how a file is assigned to one).'; \
	  echo; \
	  python3 test/spec/run.py --by-proposal; \
	} > CONFORMANCE.md
	@echo "wrote CONFORMANCE.md"

# TSan does not exist on Windows; ASan on mingw is tried separately.  The
# fixture is the other way round: it needs the real windows.h, so it is the
# one check that only a Windows host can run.
ifeq ($(HOST_OS),windows)
SAN_TARGETS :=
WIN_CHECKS  := check-win-fixture
else
SAN_TARGETS := asan tsan
WIN_CHECKS  :=
endif

# Compiling it is the test: it asserts every Win32 structure offset that
# rt/win.inc and rt/winposix.c hard-code against the SDK headers.
check-win-fixture:
	@mkdir -p $(BUILD)
	@$(CC) -o $(BUILD)/win_fixture$(EXE) test/win_fixture.c
	@echo "win-fixture: OK (the Win32 offsets the runtime hard-codes match windows.h)"

check: all jit $(SAN_TARGETS) $(WIN_CHECKS) check-encoder check-tools
	@./test/run_all.sh

# A few rows of `make check` that reach most of warmc in a minute of a small
# machine (SMOKE_ROWS in test/run_all.sh), without the sanitizer builds or
# the language corpora: what CI runs on every push.
smoke: all jit $(WIN_CHECKS) check-encoder wasm-tools
	@CHECK_SMOKE=1 ./test/run_all.sh

# The pinned tools `make check` fetches, alone: CI fetches them before the
# tests so that its cache of them is saved whatever the tests find.  Which
# they are is found out here, in the recipe, and so by this goal alone.
check-tools:
	@$(MAKE) -s $(CHECK_TOOLS)

check-linux: all
	@rc=0; ./test/run_gowasi_linux.sh || rc=1; ./test/run_gc_linux.sh || rc=1; \
	  ./test/run_wasi_linux.sh || rc=1; exit $$rc

BENCH_CORPORA = gobench stdgo vecbench asbench rsbench ktbench zigbench cbench cppbench \
                hsbench javabench

bench-compare: all
	@rc=0; t=$$(mktemp); for c in $(BENCH_CORPORA); do \
	  python3 test/gobench.py --corpus $$c --rounds 5 --compare > $$t || rc=1; \
	  tail -n +2 $$t; \
	done; rm -f $$t; exit $$rc

bench-record: all $(if $(TEMURIN_HOST),$(TEMURIN_STAMP))
	@for c in $(BENCH_CORPORA); do \
	  python3 test/gobench.py --corpus $$c --rounds 5 --record --native | tail -1; \
	done

# warmc at -O3 beside -O2, warmc alone: the recorded ratios times -O3's time
# over -O2's in one interleaved run (ratio_O3, native_ratio_O3)
bench-record-o3: all
	@for c in $(BENCH_CORPORA); do \
	  python3 test/gobench.py --corpus $$c --rounds 5 --reuse-baseline \
	    --variant -O2 --variant -O3 --record-variant O3 | tail -1; \
	done

# the other engines' columns (make engines), timed with warmc and recorded
# beside what is there: each engine's time as its ratio to warmc's in this
# run says of the recorded warmc time
bench-record-engines: all engines
	@for c in $(BENCH_CORPORA); do \
	  python3 test/gobench.py --corpus $$c --rounds 5 --record-engines | tail -1; \
	done

# warmc's column only, against the wasmtime and native times already recorded
bench-record-warmc: all
	@for c in $(BENCH_CORPORA); do \
	  python3 test/gobench.py --corpus $$c --record --reuse-baseline | tail -1; \
	done

# this tree's warmc against BASE's, kernel by kernel, in cycles (test/ab.py;
# macOS)
BASE ?= HEAD
bench-ab: all
	@python3 test/ab.py --base $(BASE)

# warmc against wasm2c and clang -O2 on the same wasm, kernel by kernel, in
# cycles (test/llvm_compare.py; macOS)
bench-llvm: all simde
	@python3 test/llvm_compare.py

# every mutant of every transform under test/mutants killed by the tests, or
# one its spec names equivalent (test/mutate.py); MUTANTS picks specs
MUTANTS     ?= $(wildcard test/mutants/*.py)
MUTATE_JOBS ?= 6
check-mutants: all
	@rc=0; t=$$(mktemp); for s in $(MUTANTS); do \
	  echo "--- $$s"; python3 test/mutate.py $$s -j $(MUTATE_JOBS) > $$t || rc=1; \
	  tail -n +2 $$t | grep -v ':KILL'; \
	done; rm -f $$t; exit $$rc

# every triple of passes off and on over the cases, traps and collector, and
# every pair over the language test corpora (test/run_combos.py)
check-combos: all
	@python3 test/run_combos.py --strength 3 --suites cases,traps,gc && \
	  python3 test/run_combos.py --suites corpora

FUZZ_SEED  ?= 1
FUZZ_COUNT ?= 300

fuzz: $(BUILD)/warmc$(EXE) $(BUILD)/warmrt.a $(BUILD)/warmrt-macos.a
	@python3 test/fuzz.py --seed $(FUZZ_SEED) --count $(FUZZ_COUNT)

# random programs over GC objects and exceptions, -O0 against the levels
# (test/fuzz_gc.py)
fuzz-gc: all wasm-tools
	@python3 test/fuzz_gc.py --seed $(FUZZ_SEED) --count $(FUZZ_COUNT) --build $(BUILD)

# random loops over memory and arrays, likewise (test/fuzz_loops.py)
fuzz-loops: all
	@python3 test/fuzz_loops.py --seed $(FUZZ_SEED) --count $(FUZZ_COUNT) --build $(BUILD)

# random loops by their ways in and out, among handlers and continuations
# (test/fuzz_ways.py)
fuzz-ways: all
	@python3 test/fuzz_ways.py --seed $(FUZZ_SEED) --count $(FUZZ_COUNT) --build $(BUILD)

# random loops that tests in their bodies leave, likewise (test/fuzz_exits.py)
fuzz-exits: all
	@python3 test/fuzz_exits.py --seed $(FUZZ_SEED) --count $(FUZZ_COUNT) --build $(BUILD)

# the case modules with a few instructions changed, likewise
# (test/fuzz_cases.py)
fuzz-cases: all wasm-tools
	@python3 test/fuzz_cases.py --seed $(FUZZ_SEED) --count $(FUZZ_COUNT) --build $(BUILD)

JITTER_SEEDS ?= 64
JITTER_RATE  ?= 8

GC_JITTER_JOBS ?= 6

gc-jitter: all wasm-tools
	@JITTER_SEEDS=$(JITTER_SEEDS) JITTER_RATE=$(JITTER_RATE) \
	  GC_JITTER_JOBS=$(GC_JITTER_JOBS) ./test/run_gc_jitter.sh

gc-jitter-full: all wasm-tools
	@JITTER_FULL=1 JITTER_SEEDS=$(JITTER_SEEDS) JITTER_RATE=$(JITTER_RATE) \
	  GC_JITTER_JOBS=$(GC_JITTER_JOBS) ./test/run_gc_jitter.sh

clean:
	rm -rf $(BUILD)

.PHONY: all jit libwarmc asan tsan check smoke check-tools check-linux check-encoder check-spec conformance testsuite wasm-tools \
        kotlin-stdlib teavm temurin glfw lwjgl wasi-sdk fuzz fuzz-gc fuzz-loops fuzz-ways fuzz-exits fuzz-cases check-combos clean engines bench-compare bench-record bench-record-o3 bench-record-warmc bench-record-engines bench-ab bench-llvm simde check-mutants gc-jitter gc-jitter-full

-include $(WARMC_DEPS) $(wildcard $(BUILD)/obj-pic/*.d)
