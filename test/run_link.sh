#!/usr/bin/env bash

set -uo pipefail
cd "$(dirname "$0")/.."

BUILD=${BUILD:-build}
export PATH="$PATH:$HOME/.npm-global/bin"
. test/hostenv.sh
WORK="$BUILD/linkrun"
mkdir -p "$WORK"

if ! command -v wat2wasm >/dev/null; then
  echo "run_link: wabt not found on PATH" >&2
  exit 2
fi

fail=0

python3 test/gen_link_wide.py "$WORK/c.wat" || exit 1
for m in a b; do
  wat2wasm $WABT_FLAGS "test/link/$m.wat" -o "$WORK/$m.wasm" || exit 1
  wtimeout ./$BUILD/warmc ${WARMC_FLAGS:--O2} $WARMC_TARGET_FLAGS --symbol-prefix=$m \
      -c -o "$WORK/$m.o" "$WORK/$m.wasm" || { echo "FAIL[link]: compiling $m"; exit 1; }
done
wat2wasm $WABT_FLAGS "$WORK/c.wat" -o "$WORK/c.wasm" || exit 1
wtimeout ./$BUILD/warmc ${WARMC_FLAGS:--O2} $WARMC_TARGET_FLAGS --symbol-prefix=c \
    -c -o "$WORK/c.o" "$WORK/c.wasm" || { echo "FAIL[link]: compiling c"; exit 1; }

# Sets LINKED to the program it produced -- on Windows the linker adds .exe.
link_prog() {
  local prog="$1" drv="$2"; shift 2
  python3 test/hostbuild.py cc "$drv" "$WORK/$prog.drv.o" \
    || { echo "FAIL[link]: driver $drv"; return 1; }
  BUILD="$BUILD" python3 test/hostbuild.py link "$WORK/$prog" \
      "$WORK/$prog.drv.o" "$@" \
    || { echo "FAIL[link]: ld $prog"; return 1; }
  LINKED=$(python3 test/hostbuild.py exe "$WORK/$prog")
}

link_prog prog test/link/driver.c "$WORK/a.o" "$WORK/b.o" "$WORK/c.o" || exit 1

got=$(wruntimeout $WARMC_RUN "$LINKED" 2>&1)
want='reexported_secret=4243
a_reads_own_secret=4243
call_import=42
call_indirect_import=40
tail_call_import=22
tail_call_indirect_import=24
tail_secret=4243
read_shared_mem=104
read_answer=42
read_mine=7
read_derived=42
read_at_answer=88
read_counter=100
bump_twice=102
read_counter_after_bump=102
a_sees_set=6
size_before_grow=1
grow=1
size_after_grow=2
still_reads_data=104
wide_call_import=84
wide_tail_import=44
wide_indirect_import=64
wide_imported_global=6
wide_last_global=4242
wide_first_global=1
catch_across=1007
catch_across_deep=2008
catch_across_wrong_tag=4007
catch_own=5007
catch_across_all=6007
catch_across_ref=7007
catch_across_shielded=8007
catch_across_tail=9007
catch_across_alt=11077
mem_twice=7
counter_twice=7'

if [ "$got" = "$want" ]; then
  echo "link: 37 cross-module checks passed"
else
  echo "FAIL[link]: output differs"
  diff <(echo "$want") <(echo "$got") | head -20
  fail=1
fi

# The same three modules as one object (-c, --symbol-prefix=bat, several
# inputs: the i-th as alone under bati), which the spec suite links a .wast's
# modules as; the driver's names for them mapped onto those
wtimeout ./$BUILD/warmc ${WARMC_FLAGS:--O2} $WARMC_TARGET_FLAGS --symbol-prefix=bat \
    -c -o "$WORK/bat.o" "$WORK/a.wasm" "$WORK/b.wasm" "$WORK/c.wasm" ||
  { echo "FAIL[link]: compiling a, b and c as one object"; exit 1; }
# (driver.c found on the include path: an absolute one is MSYS's on Windows,
# which the native clang cannot open)
printf '#define a_module bat1_module\n#define b_module bat2_module\n#define c_module bat3_module\n#include "driver.c"\n' \
  >"$WORK/bat_driver.c"
python3 test/hostbuild.py cc "$WORK/bat_driver.c" "$WORK/bat.drv.o" test/link ||
  { echo "FAIL[link]: driver $WORK/bat_driver.c"; exit 1; }
BUILD="$BUILD" python3 test/hostbuild.py link "$WORK/bat" "$WORK/bat.drv.o" "$WORK/bat.o" ||
  { echo "FAIL[link]: ld bat"; exit 1; }
LINKED=$(python3 test/hostbuild.py exe "$WORK/bat")
got=$(wruntimeout $WARMC_RUN "$LINKED" 2>&1)
if [ "$got" = "$want" ]; then
  echo "link: the same 37 with the three modules in one object"
else
  echo "FAIL[link]: output differs with the three modules in one object"
  diff <(echo "$want") <(echo "$got") | head -20
  fail=1
fi

# The embedder's view: a trap partway through a loop, then a look at the
# memory the loop was writing.  Run at both levels, because the answer must
# not depend on which passes ran.
trapwant='trapped=1
cell_after_trap=42
cell_after_ok=778'

wat2wasm $WABT_FLAGS "test/link/trap.wat" -o "$WORK/t.wasm" || exit 1
for lv in -O0 -O1 -O2; do
  wtimeout ./$BUILD/warmc $lv $WARMC_TARGET_FLAGS --symbol-prefix=t \
      -c -o "$WORK/t.o" "$WORK/t.wasm" \
    || { echo "FAIL[link]: compiling trap.wat at $lv"; exit 1; }
  # a program of its own per level: Windows refuses to write over the image
  # of one that has only just exited
  link_prog "trapprog$lv" test/link/trapdriver.c "$WORK/t.o" || exit 1
  got=$(wruntimeout $WARMC_RUN "$LINKED" 2>&1)
  if [ "$got" = "$trapwant" ]; then continue; fi
  echo "FAIL[link/trap]: $lv output differs"
  diff <(echo "$trapwant") <(echo "$got") | head -10
  fail=1
done
[ "$fail" = 0 ] && echo "link: a trap seen from an embedder, 3 optimisation levels"

# A trampoline tramp.c rewrites beside a global imported from another
# module, which must stay out of the registers it passes: the other module
# reads it while a trampolined function is inside a call to it.
trampwant='peek_saw=5
register=1
global_after=5'
for m in a b; do
  wat2wasm $WABT_FLAGS "test/link/tramp_$m.wat" -o "$WORK/tr$m.wasm" || exit 1
  wtimeout ./$BUILD/warmc ${WARMC_FLAGS:--O2} $WARMC_TARGET_FLAGS --symbol-prefix=tr$m --stats \
      -c -o "$WORK/tr$m.o" "$WORK/tr$m.wasm" 2>"$WORK/tr$m.err" \
    || { echo "FAIL[link]: compiling tramp_$m.wat"; exit 1; }
done
case "${WARMC_FLAGS:--O2}" in
  *-O0*|*-fno-trampoline*) ;;
  *) grep -q '\btramp_funcs=2\b' "$WORK/trb.err" ||
       { echo "FAIL[link/tramp]: tramp.c did not rewrite tramp_b.wat's two functions"; fail=1; } ;;
esac
link_prog trampprog test/link/trampdriver.c "$WORK/tra.o" "$WORK/trb.o" || exit 1
got=$(wruntimeout $WARMC_RUN "$LINKED" 2>&1)
if [ "$got" = "$trampwant" ]; then
  echo "link: a trampoline beside an imported global"
else
  echo "FAIL[link/tramp]: output differs"
  diff <(echo "$trampwant") <(echo "$got") | head -10
  fail=1
fi

# A module in Go's shape whose Go function hands an import a reference to a
# function that reads the stack pointer gosp.c passes, and the import calls
# it: the function sees the Go function's frame.
gospwant='peek_saw=8160'
WTG="$BUILD/tools/bin/wasm-tools"
if [ -x "$WTG" ]; then
  for m in a b; do
    "$WTG" parse "test/link/gosp_$m.wat" -o "$WORK/gs$m.wasm" || exit 1
    wtimeout ./$BUILD/warmc ${WARMC_FLAGS:--O2} $WARMC_TARGET_FLAGS --symbol-prefix=gs$m --stats \
        -c -o "$WORK/gs$m.o" "$WORK/gs$m.wasm" 2>"$WORK/gs$m.err" \
      || { echo "FAIL[link]: compiling gosp_$m.wat"; exit 1; }
  done
  case "${WARMC_FLAGS:--O2}" in
    *-O0*|*-fno-go-sp*) ;;
    *) grep -q '\bgosp_funcs=1\b' "$WORK/gsb.err" ||
         { echo "FAIL[link/gosp]: gosp.c did not rewrite gosp_b.wat's Go function"; fail=1; } ;;
  esac
  link_prog gospprog test/link/gospdriver.c "$WORK/gsa.o" "$WORK/gsb.o" || exit 1
  got=$(wruntimeout $WARMC_RUN "$LINKED" 2>&1)
  if [ "$got" = "$gospwant" ]; then
    echo "link: a Go-shaped module's callback through a reference sees its stack pointer"
  else
    echo "FAIL[link/gosp]: output differs"
    diff <(echo "$gospwant") <(echo "$got") | head -10
    fail=1
  fi
fi

# Calls from one instance into another's code by every route -- import,
# table, reference, each also as a tail call -- with stack arguments, more
# results than registers, and exceptions caught across one crossing or
# partway down a stack that alternates between the two.  Each instance has
# its own memory and global, so a crossing that left either side with the
# other's instance or memory base in x19 or x20 (isel.c's pinned registers)
# changes a sum.  At every level, and with the registers not pinned.
pinwant='call_wide=3415
ind_wide=3415
ref_wide=3415
tail_wide=1395
tail_ind_wide=1395
tail_ref_wide=1395
call_fwide=2700
call_multi=2111
catch_mem=2035
nested=101530
nested_throw=2130
nested_mid=6200
by_global=2031
by_table=3022
given=2050
call_tail_more=2047
call_deep=2030
tail_deep=10
tail_bounce=6120
deep=10'
if [ -x "$BUILD/tools/bin/wasm-tools" ]; then
  for m in a b; do
    "$BUILD/tools/bin/wasm-tools" parse "test/link/pin_$m.wat" -o "$WORK/p$m.wasm" \
      || { echo "FAIL[link]: assembling pin_$m.wat"; exit 1; }
  done
  pinok=1
  for cfg in -O0 -O1 -O2 "-O2 nopin"; do
    lv=${cfg% nopin}
    for m in a b; do
      ( if [ "$cfg" != "$lv" ]; then export WARMC_NO_PIN=1; fi
        wtimeout ./$BUILD/warmc $lv $WARMC_TARGET_FLAGS --symbol-prefix=p$m --stats \
          -c -o "$WORK/p$m.o" "$WORK/p$m.wasm" 2>"$WORK/p$m.err" ) \
        || { echo "FAIL[link]: compiling pin_$m.wat ($cfg)"; exit 1; }
    done
    # An object's functions another instance may call -- A's eight exports,
    # the two its ref.funcs name, the one a global's initialiser names and
    # the one a table's does -- each have the check of the caller's instance
    # ahead of them: cmp x0, x19 and the branch back to the stub that goes on
    # to warmc_xenter.  Pinned on arm64 only.
    if [ "$cfg" = -O2 ] && [ "$(uname -m)" = arm64 -o "$(uname -m)" = aarch64 ] \
       && [ -z "${WARMC_TARGET_FLAGS:-}" ]; then
      grep -q '\bentry_checks=12\b' "$WORK/pa.err" \
        || { echo "FAIL[link/pin]: $(grep -o 'entry_checks=[0-9]*' "$WORK/pa.err"), not entry_checks=12, in pin_a.o"; pinok=0; fail=1; }
      objd=$(command -v llvm-objdump || command -v objdump)
      lead=$("$objd" -d --no-show-raw-insn "$WORK/pa.o" 2>/dev/null \
             | sed -n '/wide\$entry>:/,/^$/p')
      case "$lead" in
        *"cmp	x0, x19"*"b.ne"*) ;;
        *) echo "FAIL[link/pin]: no entry check ahead of pin_a.wat's wide:"; echo "$lead" | head -8
           pinok=0; fail=1 ;;
      esac
    fi
    tag=$(echo "$cfg" | tr -d ' -')
    link_prog "pinprog$tag" test/link/pindriver.c "$WORK/pa.o" "$WORK/pb.o" || exit 1
    got=$(wruntimeout $WARMC_RUN "$LINKED" 2>&1)
    if [ "$got" != "$pinwant" ]; then
      echo "FAIL[link/pin]: $cfg output differs"
      diff <(echo "$pinwant") <(echo "$got") | head -20
      pinok=0; fail=1
    fi
  done
  [ "$pinok" = 1 ] && echo "link: calls between two instances with their own memories, 4 configurations"
fi

# i32s that C returns with something else above them, each used as what reads
# a whole register on x86-64: a float's source, an address, a table's index.
hretwant='conv=7
conv_minus=4294967295
load=42
index=80
table_conv=7
table_load=42
tail_conv=7
tail_load=42
tail_ind_conv=7
kept=70'
wat2wasm $WABT_FLAGS test/link/hostret.wat -o "$WORK/hret.wasm" || exit 1
for lv in -O0 -O2; do
  wtimeout ./$BUILD/warmc $lv $WARMC_TARGET_FLAGS --symbol-prefix=hret \
      -c -o "$WORK/hret.o" "$WORK/hret.wasm" || { echo "FAIL[link]: compiling hostret.wat at $lv"; exit 1; }
  link_prog "hretprog$lv" test/link/hostretdriver.c "$WORK/hret.o" || exit 1
  got=$(wruntimeout $WARMC_RUN "$LINKED" 2>&1)
  if [ "$got" = "$hretwant" ]; then continue; fi
  echo "FAIL[link/hostret]: $lv output differs"
  diff <(echo "$hretwant") <(echo "$got") | head -20
  fail=1
done
[ "$fail" = 0 ] && echo "link: i32s of C's with their upper halves left as they are, 2 optimisation levels"

# An import of a memory is checked against the maximum its module declared,
# not the one the runtime lets it grow to.
for m in a b c; do
  wat2wasm $WABT_FLAGS "test/link/memmax_$m.wat" -o "$WORK/mm$m.wasm" || exit 1
  wtimeout ./$BUILD/warmc ${WARMC_FLAGS:--O2} $WARMC_TARGET_FLAGS --symbol-prefix=mm$m \
      -c -o "$WORK/mm$m.o" "$WORK/mm$m.wasm" || { echo "FAIL[link]: compiling memmax_$m.wat"; exit 1; }
done
link_prog mmprog test/link/memmaxdriver.c "$WORK/mma.o" "$WORK/mmb.o" "$WORK/mmc.o" || exit 1
got=$(wruntimeout $WARMC_RUN "$LINKED" 2>&1)
if [ "$got" = "$(printf 'b=refused\nc=linked')" ]; then
  echo "link: a memory import checked against the maximum its module declared"
else
  echo "FAIL[link/memmax]: [$got], not b=refused and c=linked"
  fail=1
fi

# Data segments into an imported memory, which is not zero: their zeros are
# written and the bytes between them kept (src/datapack.c makes an image only
# of a memory the module defines).
for m in a b; do
  wat2wasm $WABT_FLAGS "test/link/dpmem_$m.wat" -o "$WORK/dp$m.wasm" || exit 1
  wtimeout ./$BUILD/warmc ${WARMC_FLAGS:--O2} $WARMC_TARGET_FLAGS --symbol-prefix=dp$m \
      -c -o "$WORK/dp$m.o" "$WORK/dp$m.wasm" || { echo "FAIL[link]: compiling dpmem_$m.wat"; exit 1; }
done
link_prog dpprog test/link/dpmemdriver.c "$WORK/dpa.o" "$WORK/dpb.o" || exit 1
got=$(wruntimeout $WARMC_RUN "$LINKED" 2>&1)
if [ "$got" = ok ]; then
  echo "link: data segments into an imported memory that is not zero"
else
  echo "FAIL[link/dpmem]: [$got], not ok"
  fail=1
fi

# An exception through a module that has nothing to throw or collect: its
# frames are walked, as another object's, so it keeps its unwind records.
for m in a b c; do
  wat2wasm $WABT_FLAGS "test/link/exnthru_$m.wat" -o "$WORK/ex$m.wasm" || exit 1
  wtimeout ./$BUILD/warmc ${WARMC_FLAGS:--O2} $WARMC_TARGET_FLAGS --symbol-prefix=ex$m \
      -c -o "$WORK/ex$m.o" "$WORK/ex$m.wasm" || { echo "FAIL[link]: compiling exnthru_$m.wat"; exit 1; }
done
link_prog exprog test/link/exnthrudriver.c "$WORK/exa.o" "$WORK/exb.o" "$WORK/exc.o" || exit 1
got=$(wruntimeout $WARMC_RUN "$LINKED" 2>&1)
if [ "$got" = 41 ]; then
  echo "link: an exception through a module with no tag of its own"
else
  echo "FAIL[link/exnthru]: [$got], not 41"
  fail=1
fi

# An exception thrown on by a module that has no tag, out of a function and
# a loop that set a global: its handler reads what they set.  At -O1 too,
# which keeps globals in registers as -O2 does and inlines less.
rethrowwant='straight=1007
straight=1000
loops=1005
loops=1001
loops=-1010'
for m in a b; do
  wat2wasm $WABT_FLAGS "test/link/rethrow_$m.wat" -o "$WORK/rt$m.wasm" || exit 1
done
rethrowok=1
for lv in -O1 "${WARMC_FLAGS:--O2}"; do
  for m in a b; do
    wtimeout ./$BUILD/warmc $lv $WARMC_TARGET_FLAGS --symbol-prefix=rt$m \
        -c -o "$WORK/rt$m.o" "$WORK/rt$m.wasm" || { echo "FAIL[link]: compiling rethrow_$m.wat at $lv"; exit 1; }
  done
  link_prog rtprog test/link/rethrowdriver.c "$WORK/rta.o" "$WORK/rtb.o" || exit 1
  got=$(wruntimeout $WARMC_RUN "$LINKED" 2>&1)
  if [ "$got" != "$rethrowwant" ]; then
    echo "FAIL[link/rethrow]: output differs at $lv"
    diff <(echo "$rethrowwant") <(echo "$got") | head -10
    fail=1; rethrowok=0
  fi
done
[ "$rethrowok" = 1 ] && echo "link: an exception thrown on by a module with no tag, 2 levels"

WT="$BUILD/tools/bin/wasm-tools"
if [ ! -x "$WT" ]; then
  echo "link: $WT not found, skipping the collection pair (run \`make wasm-tools\`)"
  exit $fail
fi
for m in a b; do
  "$WT" parse "test/link/gc_$m.wat" -o "$WORK/gc$m.wasm" \
    || { echo "FAIL[link]: assembling gc_$m.wat"; exit 1; }
  wtimeout ./$BUILD/warmc ${WARMC_FLAGS:--O2} $WARMC_TARGET_FLAGS --symbol-prefix=gc$m \
      -c -o "$WORK/gc$m.o" "$WORK/gc$m.wasm" \
    || { echo "FAIL[link]: compiling gc$m"; exit 1; }
done
link_prog gcprog test/link/gcdriver.c "$WORK/gca.o" "$WORK/gcb.o" || exit 1

gcwant='gclink_small=4330
gclink_large=4330
gclink_cast=111
gclink_lent=5'

gc_run() {
  local label="$1"; shift
  local got
  got=$( for v in "$@"; do export "$v"; done
         wruntimeout $WARMC_RUN "$LINKED" 2>&1 )
  if [ "$got" = "$gcwant" ]; then return 0; fi
  echo "FAIL[link/gc]: $label output differs"
  diff <(echo "$gcwant") <(echo "$got") | head -10
  fail=1
}
gc_run default
gc_run stress WARMC_GC_STRESS=1 WARMC_GC_RELOC=8 WARMC_GC_VERIFY=1

# A round handler that fails while the embedder is catching.  The round is
# consumed before the handler runs, so unless the trap path answers it the
# collector waits for it for ever -- with a cycle still marked running, which
# is the one thing the mutator's allocation assist waits on.  What this asks
# is therefore not that the failure is reported but that the *next* call
# finishes at all.
dieargs='gclink_caught=1
gclink_after=4330'
for cfg in "WARMC_GC_MIN_KB=4" "WARMC_GC_MIN_KB=4 WARMC_GC_RELOC=8"; do
  got=$( for v in $cfg WARMC_GC_DIE_ROUND=1; do export "$v"; done
         wruntimeout $WARMC_RUN "$LINKED" r 2>/dev/null | tail -2 )
  if [ "$got" = "$dieargs" ]; then continue; fi
  echo "FAIL[link/gc]: a failed round wedged the collector ($cfg)"
  diff <(echo "$dieargs") <(echo "$got") | head -6
  fail=1
done
[ "$fail" = 0 ] && echo "link: a round handler that fails does not wedge the collector"

[ "$fail" = 0 ] && echo "link: a collection across the module boundary, 2 configurations"

# A cast is decided inline from the object's type slot only in a module no
# other module's object can reach.  Each of m1 to m11 lets references cross
# its boundary one way, and casts a box of another module's that comes in
# that way, which a module taken for sealed would trap on; m0 lets nothing
# cross, and its casts ask the runtime nothing (test/gen_link_seal.py).
python3 test/gen_link_seal.py "$WORK" || exit 1
sealobjs=()
for m in m0 P m1 m2 m3 m4 m5 m6 m7 m8 m9 m10 m11 R; do
  "$WT" parse "$WORK/seal_$m.wat" -o "$WORK/seal_$m.wasm" \
    || { echo "FAIL[link]: assembling seal_$m.wat"; exit 1; }
  wtimeout ./$BUILD/warmc ${WARMC_FLAGS:--O2} $WARMC_TARGET_FLAGS --symbol-prefix=s$m --stats \
      -c -o "$WORK/s$m.o" "$WORK/seal_$m.wasm" 2>"$WORK/s$m.err" \
    || { echo "FAIL[link]: compiling seal_$m.wat"; exit 1; }
  [ "$m" = m0 ] || sealobjs+=("$WORK/s$m.o")
done
case "${WARMC_FLAGS:-}" in
  *-fno-sealed*) ;;
  *) if ! grep -q '\bslot_tests=[1-9]' "$WORK/sm0.err" || ! grep -q '\bslot_tests=0\b' "$WORK/sm1.err"; then
       echo "FAIL[link/seal]: m0, which lets no reference cross, has no cast decided from its slot, or m1 has"
       fail=1
     fi ;;
esac
wtimeout ./$BUILD/warmc ${WARMC_FLAGS:--O2} $WARMC_TARGET_FLAGS --symbol-prefix=sm0 --stats -fno-sealed \
    -c -o "$WORK/sm0n.o" "$WORK/seal_m0.wasm" 2>"$WORK/sm0n.err" \
  || { echo "FAIL[link]: compiling seal_m0.wat -fno-sealed"; exit 1; }
grep -q '\bslot_tests=0\b' "$WORK/sm0n.err" \
  || { echo "FAIL[link/seal]: -fno-sealed leaves a cast decided from its slot"; fail=1; }
link_prog sealprog test/link/sealdriver.c "${sealobjs[@]}" || exit 1
sealwant='import_result=101
import_argument=102
import_global=103
import_table=104
import_tag=105
export_argument=106
export_result=107
export_global_mut=108
export_global=109
export_table=110
arm=ok
export_tag=111'
got=$(wruntimeout $WARMC_RUN "$LINKED" 2>&1)
if [ "$got" = "$sealwant" ]; then
  echo "link: another module's object cast where it came in, each of 11 ways"
else
  echo "FAIL[link/seal]: output differs"
  diff <(echo "$sealwant") <(echo "$got") | head -14
  fail=1
fi

# A global of TeaVM's class-initializer pattern the embedder sets: every
# call through it runs what it was set to (test/link/once_x.wat).
"$WT" parse test/link/once_x.wat -o "$WORK/ox.wasm" || { echo "FAIL[link]: assembling once_x.wat"; exit 1; }
wtimeout ./$BUILD/warmc ${WARMC_FLAGS:--O2} $WARMC_TARGET_FLAGS --symbol-prefix=ox \
    -c -o "$WORK/ox.o" "$WORK/ox.wasm" || { echo "FAIL[link]: compiling once_x.wat"; exit 1; }
link_prog oxprog test/link/oncedriver.c "$WORK/ox.o" || exit 1
got=$(wruntimeout $WARMC_RUN "$LINKED" 2>&1)
if [ "$got" = "once_x=3" ]; then
  echo "link: an exported global of the class-initializer pattern, set by the embedder"
else
  echo "FAIL[link/once]: [$got], not once_x=3"
  fail=1
fi

# A reference the host makes is no object and no i31 to the module, whatever
# it points at, and comes back as it went; a struct the module made comes
# back a struct (101: eq and struct).
"$WT" parse test/link/extern.wat -o "$WORK/ext.wasm" || { echo "FAIL[link]: assembling extern.wat"; exit 1; }
wtimeout ./$BUILD/warmc ${WARMC_FLAGS:--O2} $WARMC_TARGET_FLAGS --symbol-prefix=ext \
    -c -o "$WORK/ext.o" "$WORK/ext.wasm" || { echo "FAIL[link]: compiling extern.wat"; exit 1; }
link_prog extprog test/link/externdriver.c "$WORK/ext.o" || exit 1
got=$(wruntimeout $WARMC_RUN "$LINKED" 2>&1)
if [ "$got" = "$(printf 'host=0\nhost_back=same\nnull_back=null\nstruct=101')" ]; then
  echo "link: a host's reference is no object to the module and comes back as it went"
else
  echo "FAIL[link/extern]: [$got]"
  fail=1
fi

# A reference the embedder holds across a call that traps is still a root
# after it: the collector moves the struct and heals the embedder's slot.
"$WT" parse test/link/gchold.wat -o "$WORK/gch.wasm" || { echo "FAIL[link]: assembling gchold.wat"; exit 1; }
wtimeout ./$BUILD/warmc ${WARMC_FLAGS:--O2} $WARMC_TARGET_FLAGS --symbol-prefix=gch \
    -c -o "$WORK/gch.o" "$WORK/gch.wasm" || { echo "FAIL[link]: compiling gchold"; exit 1; }
link_prog gchprog test/link/gcholddriver.c "$WORK/gch.o" || exit 1
got=$( export WARMC_GC_STRESS=1 WARMC_GC_RELOCATE_ALL=1 WARMC_GC_VERIFY=1
       wruntimeout $WARMC_RUN "$LINKED" 2>&1 )
if [ "$got" = "$(printf 'trapped\nhold=42')" ]; then
  echo "link: a reference held across a trap stays a root"
else
  echo "FAIL[link/gchold]: [$got], not trapped and hold=42"
  fail=1
fi


# A System V archive stores any member name of sixteen characters or more as
# `/<offset>` into a `//` string table, and warmc's reader skipped every one of
# them: the members were never returned, so their symbols went undefined with
# nothing said about a member being dropped.  Today's runtime objects all have
# short names, which is the only reason it did not show.  Build the same
# archive twice, once with a name over the threshold, and require both to link
# to the same thing.
GNUAR=""
for c in llvm-ar ar gar; do
  if command -v "$c" >/dev/null && "$c" --format=gnu rc "$WORK/probe.a" 2>/dev/null; then
    GNUAR="$c"; rm -f "$WORK/probe.a"; break
  fi
done
if [ -z "$GNUAR" ]; then
  echo "link: no ar that writes System V archives, skipping the long-name check"
else
  AW="$WORK/arname"; rm -rf "$AW"; mkdir -p "$AW"
  printf '(module (func (export "f") (result i32) (i32.const 5)))\n' > "$AW/t.wat"
  cp "$BUILD"/rt/rt.o "$AW/a_sixteen_char.o"
  cp "$BUILD"/rt/rt.o "$AW/short.o"
  others="$BUILD/rt/start.o $BUILD/rt/hook.o $BUILD/rt/gcthook.o \
          $BUILD/rt/modules.o $BUILD/rt/component.o"
  "$GNUAR" --format=gnu rcs "$AW/long.a"  "$AW/a_sixteen_char.o" $others 2>/dev/null
  "$GNUAR" --format=gnu rcs "$AW/short.a" "$AW/short.o" $others 2>/dev/null
  for v in long short; do
    if ! wtimeout ./$BUILD/warmc --target linux --rt "$AW/$v.a" \
           -o "$AW/$v.out" "$AW/t.wat" 2>"$AW/$v.err"; then
      echo "FAIL[link/ar]: $v member name did not link: $(head -1 "$AW/$v.err")"
      fail=1
    fi
  done
  if [ "$fail" = 0 ] && ! cmp -s "$AW/long.out" "$AW/short.out"; then
    echo "FAIL[link/ar]: the two archives linked to different binaries"
    fail=1
  fi
  [ "$fail" = 0 ] && echo "link: a member name past the inline limit is still read"
fi

# Nothing provides wasi_snapshot_preview1 unless --wasi links the host that
# does: the CLI harness registers no module of that name, and instantiation
# resolves every import before _start runs, so the program cannot start however
# little of wasi it goes on to call.  warmc used to build it anyway and leave
# the failure to run time, reading as
# `link error: unknown module "wasi_snapshot_preview1"."sched_yield"` -- which
# names neither the flag that fixes it nor the fact that a flag would.  The
# same module still has to compile to an *object*, because linking a host of
# one's own is what that is for: test/run_tinygo.sh compiles warmc's own stub
# module beside the app exactly this way.
WI="$WORK/wasiimport"; rm -rf "$WI"; mkdir -p "$WI"
cat > "$WI/w.wat" <<'EOF'
(module
  (import "wasi_snapshot_preview1" "sched_yield" (func $y (result i32)))
  (func (export "_start") (drop (call $y))))
EOF
if wtimeout ./$BUILD/warmc $WARMC_TARGET_FLAGS -o "$WI/w" "$WI/w.wat" 2>"$WI/w.err"; then
  echo "FAIL[link/wasi]: built a program with nothing to serve its wasi imports"
  fail=1
elif ! grep -q -- '--wasi' "$WI/w.err"; then
  echo "FAIL[link/wasi]: the refusal never names --wasi: $(head -1 "$WI/w.err")"
  fail=1
elif ! wtimeout ./$BUILD/warmc $WARMC_TARGET_FLAGS -c -o "$WI/w.o" "$WI/w.wat" \
       2>"$WI/wc.err"; then
  echo "FAIL[link/wasi]: -c refused it too: $(head -1 "$WI/wc.err")"
  fail=1
elif ! wtimeout ./$BUILD/warmc --wasi $WARMC_TARGET_FLAGS -o "$WI/w" "$WI/w.wat" \
       2>"$WI/ww.err"; then
  echo "FAIL[link/wasi]: --wasi could not build it: $(head -1 "$WI/ww.err")"
  fail=1
elif ! wruntimeout $WARMC_RUN "$WI/w" >/dev/null 2>"$WI/wr.err"; then
  echo "FAIL[link/wasi]: the --wasi build did not run: $(head -1 "$WI/wr.err")"
  fail=1
else
  echo "link: a wasi import with no host is refused; --wasi and -c still build it"
fi

exit $fail
