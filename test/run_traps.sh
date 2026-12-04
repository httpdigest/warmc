#!/usr/bin/env bash

set -uo pipefail
cd "$(dirname "$0")/.."
BUILD=${BUILD:-build}
export PATH="$PATH:$HOME/.npm-global/bin"
. test/hostenv.sh
WORK="$BUILD/testrun"
mkdir -p "$WORK"

# each made anew when its text or the assembler is newer than it
W2W=$(command -v wat2wasm)
for t in traps ictraps tramptraps gosptraps mem64big exnsole; do
  if [ ! -s "$WORK/$t.wasm" ] || [ test/cases_traps/$t.wat -nt "$WORK/$t.wasm" ] ||
     [ "$W2W" -nt "$WORK/$t.wasm" ]; then
    wat2wasm $WABT_FLAGS test/cases_traps/$t.wat -o "$WORK/$t.wasm.$$" || exit 1
    mv -f "$WORK/$t.wasm.$$" "$WORK/$t.wasm"
  fi
done

[ "${1:-}" = --prepare ] && exit 0

FTAG=$(wftag)
# Every module the row's flags compile is in one program (warmc given
# several), asked for one by name -- a program each was six that macOS checks
# on their first run, each row.  What a check runs is the program and which
# module: BIN.
ALL="$WORK/trapsall$FTAG"
WARMC_TIMEOUT=$((WARMC_TIMEOUT * 5)) wbuild "$ALL" ./$BUILD/warmc ${WARMC_FLAGS:-} \
  $WARMC_TARGET_FLAGS "$WORK/traps.wasm" "$WORK/exnsole.wasm" \
  "$WORK/ictraps.wasm" "$WORK/tramptraps.wasm" "$WORK/gosptraps.wasm" \
  "$WORK/mem64big.wasm" || exit 1
BIN=("$ALL" traps)

# What the row answers depends on that program, warmc and the runtimes (the
# checks below compile more), this script and the settings: where none
# changed since a run that passed, it is that run's answer again
# (test/testcache.py; WARMC_NO_TESTCACHE=1 runs it anyway).
archives=()
for a in "$BUILD"/*.a; do archives+=(--file "$a"); done
ROWKEY=$(python3 test/testcache.py key --file test/run_traps.sh --file test/hostenv.sh \
  --file "./$BUILD/warmc" "${archives[@]}" --file "$ALL" --env WARMC_ --str "$(uname -s)")
if python3 test/testcache.py get row "$ROWKEY"; then exit 0; fi

pass=0; fail=0
# Windows commits a memory's pages when it is made (rt/rt.c), so a run with
# mem64big's 4 GiB memory cannot start while the rows beside it hold the
# commit charge for that moment: CI's runner refused big_past so after the
# group's first eleven had run.  With COMMIT_RETRY set such a start is tried
# again, a few seconds later, up to five times -- what is checked is the
# trap, not how much Windows has left to commit.
COMMIT_RETRY=0
expect() {
  local name="$1" want="$2"
  local out rc try=0
  while :; do
    out=$(wruntimeout $WARMC_RUN "${BIN[@]}" "$name" 2>&1); rc=$?
    [ "$COMMIT_RETRY" = 1 ] && [ "$try" -lt 5 ] &&
      [[ "$out" == *"cannot commit initial linear memory"* ]] || break
    try=$((try + 1))
    sleep 3
  done
  if [ "$want" = "OK" ]; then
    if [ "$rc" -eq 0 ]; then pass=$((pass+1)); else
      echo "FAIL[traps] $name: expected success, got rc=$rc: $out"; fail=$((fail+1)); fi
    return
  fi
  if [ "$rc" -ne 1 ] || [[ "$out" != *"$want"* ]]; then
    echo "FAIL[traps] $name: expected trap '$want', got rc=$rc: $out"
    fail=$((fail+1))
  else
    pass=$((pass+1))
  fi
}

expect ok                "OK"
expect mem1_high_ok      "OK"
expect mem1_oob          "out of bounds memory access"
expect mem0_oob_vs_mem1  "out of bounds memory access"
expect mem1_store_oob    "out of bounds memory access"
expect mem1_fill_oob     "out of bounds memory access"
expect mem1_copy_oob     "out of bounds memory access"
expect mem1_oob_dyn      "out of bounds memory access"
expect m64_ok            "OK"
expect m64_oob_small     "out of bounds memory access"
expect m64_oob_2p32      "out of bounds memory access"
expect m64_oob_high      "out of bounds memory access"
expect m64_oob_top       "out of bounds memory access"
expect m64_oob_neg       "out of bounds memory access"
expect m64_off_wrap      "out of bounds memory access"
expect m64_store_oob     "out of bounds memory access"
expect m64_oob_dyn       "out of bounds memory access"
expect m64_clamp_signed_oob "out of bounds memory access"
expect m64_clamp_mirror_oob "out of bounds memory access"
expect m64_clamp_edge_oob   "out of bounds memory access"
expect m64_clamp_edge_ok    "OK"
expect m64_clamp_else_oob   "out of bounds memory access"
expect m64_clamp_else_ok    "OK"
expect m64_clamp_mirror_ok  "OK"
expect m64_clamp64_oob      "out of bounds memory access"
expect m64_clamp64_ok       "OK"
expect m64_iv_entry_oob     "out of bounds memory access"
expect m64_iv_span_oob      "out of bounds memory access"
expect m64_iv_ok            "OK"
expect m64_fill_oob      "out of bounds memory access"
expect m64_copy_oob      "out of bounds memory access"
expect t64_oob           "undefined element"
expect t64_oob_high      "undefined element"
expect t64_get_oob       "out of bounds table access"
expect unreachable       "unreachable executed"
expect ldcomb_last_ok    "OK"
expect ldcomb_oob        "out of bounds memory access"
expect ldcomb_wrap       "out of bounds memory access"
expect ldcomb_mixed      "out of bounds memory access"
expect fwd_wrap_witness       "out of bounds memory access"
expect fwd_wrap_no_witness    "out of bounds memory access"
expect fwd_wrap_other_witness "out of bounds memory access"
expect ifc_div0_taken         "integer divide by zero"
expect ifc_divovf_taken       "integer overflow"
expect ifc_load_oob_taken     "out of bounds memory access"
expect ifc_trunc_taken        "invalid conversion to integer"
expect ifc_untaken_ok         "OK"
expect load_oob          "out of bounds memory access"
expect load_oob_dyn      "out of bounds memory access"
expect store_oob         "out of bounds memory access"
expect load_oob_off      "out of bounds memory access"
expect v128_load_oob     "out of bounds memory access"
expect v128_store_oob    "out of bounds memory access"
expect v128_load_last_ok "OK"
expect v128_splat_oob    "out of bounds memory access"
expect v128_splat_last_ok "OK"
expect v128_lane_oob     "out of bounds memory access"
expect v128_bce_oob      "out of bounds memory access"
expect div0              "integer divide by zero"
expect div0_u            "integer divide by zero"
expect rem0              "integer divide by zero"
expect div_ovf           "integer overflow"
expect div0_64           "integer divide by zero"
expect div_ovf64         "integer overflow"
expect div_ovf_var       "integer overflow"
expect div_ovf64_var     "integer overflow"
expect rem_m1_min_ok     "OK"
expect div0_dyn          "integer divide by zero"
expect div0_masked       "integer divide by zero"
expect div0_loop_u       "integer divide by zero"
expect rem0_loop_u       "integer divide by zero"
expect fuel_loop         "unreachable executed"
expect fuel_loop_ok      "OK"
expect fuel_loop_call    "unreachable executed"
expect fuel_tail         "unreachable executed"
expect divrem_ovf        "integer overflow"
expect rem0_masked       "integer divide by zero"
expect div0_wrap         "integer divide by zero"
expect bce_and_edge      "out of bounds memory access"
expect bce_and_edge_ok   "OK"
expect guard_under_ok    "OK"
expect guard_over_ok     "OK"
expect guard_under_oob   "out of bounds memory access"
expect guard_over_oob    "out of bounds memory access"
expect guard_far_addr    "out of bounds memory access"
expect guard_far_addr_store "out of bounds memory access"
expect guard_far_v128    "out of bounds memory access"
expect guard_far_dyn     "out of bounds memory access"
expect bce_shl           "out of bounds memory access"
expect bce_rem_ok        "OK"
expect div0_shl          "integer divide by zero"
expect div0_shl64        "integer divide by zero"
expect shl_in_range_ok   "OK"
expect trunc_nan         "invalid conversion to integer"
expect trunc_big         "invalid conversion to integer"
expect trunc_neg         "invalid conversion to integer"
expect trunc_inf         "invalid conversion to integer"
expect trunc_big64       "invalid conversion to integer"
expect ind_oob           "undefined element"
expect ind_null          "uninitialized element"
expect ind_type          "indirect call type mismatch"
expect ind_param_type    "indirect call type mismatch"
expect ind_param_null    "uninitialized element"
expect ind_param_oob     "undefined element"
expect cold_call_returns "unreachable executed"
expect early_load_oob    "out of bounds memory access"
expect hoist_past_call   "unreachable executed"
expect hoist_past_div    "integer divide by zero"

expect guard_past_fault  "out of bounds memory access"
expect stack_overflow    "call stack exhausted"
# A memory past the runtime's limit of 65535 pages for a 32-bit one is
# refused at instantiation, saying so, not trapped as an access.
# Every traps row shares $WORK, so the files are this row's own.
BIG="$WORK/bigmem$FTAG"
printf '(module (memory 65536) (func (export "f")))\n' > "$BIG.wat"
if wtimeout ./$BUILD/warmc $WARMC_TARGET_FLAGS -o "$BIG" "$BIG.wat" 2>"$BIG.err"; then
  out=$(wruntimeout $WARMC_RUN "$BIG" f 2>&1); rc=$?
  if [ "$rc" -ne 4 ] || [[ "$out" != *"cannot instantiate: a 32-bit memory of more than 65535 pages"* ]]; then
    echo "FAIL[traps] a memory of 65536 pages: expected the refusal, exit 4, got rc=$rc: $out"
    fail=$((fail+1))
  else
    pass=$((pass+1))
  fi
else
  echo "FAIL[traps] a memory of 65536 pages does not compile: $(head -1 "$BIG.err")"
  fail=$((fail+1))
fi
# and a 64-bit one past 2^26 pages, 4 TiB -- a program of its own name:
# Windows can hold the one just run open a while after it exits, and then
# no link may write over it
BIG="$WORK/bigmem64$FTAG"
printf '(module (memory i64 67108865) (func (export "f")))\n' > "$BIG.wat"
if wtimeout ./$BUILD/warmc $WARMC_TARGET_FLAGS -o "$BIG" "$BIG.wat" 2>"$BIG.err"; then
  out=$(wruntimeout $WARMC_RUN "$BIG" f 2>&1); rc=$?
  if [ "$rc" -ne 4 ] || [[ "$out" != *"cannot instantiate: a 64-bit memory of more than 2^26 pages (4 TiB)"* ]]; then
    echo "FAIL[traps] a 64-bit memory of 2^26 + 1 pages: expected the refusal, exit 4, got rc=$rc: $out"
    fail=$((fail+1))
  else
    pass=$((pass+1))
  fi
else
  echo "FAIL[traps] a 64-bit memory of 2^26 + 1 pages does not compile: $(head -1 "$BIG.err")"
  fail=$((fail+1))
fi

# A stack smaller than the 6 MB the program may otherwise take: the limit is
# where the thread's own stack ends, short of the runtime's margin, so the
# recursion still traps rather than dying on the guard page (SIGSEGV).
# Windows has no RLIMIT_STACK for ulimit to set, so there this repeats the
# case above.
out=$( (ulimit -s 2048 2>/dev/null; wruntimeout $WARMC_RUN "${BIN[@]}" stack_overflow) 2>&1 ); rc=$?
if [ "$rc" -ne 1 ] || [[ "$out" != *"call stack exhausted"* ]]; then
  echo "FAIL[traps] stack_overflow under a 2 MB stack: expected 'call stack exhausted', got rc=$rc: $out"
  fail=$((fail+1))
else
  pass=$((pass+1))
fi

expect mem_far_offset      "out of bounds memory access"
expect mem_far_offset_v128 "out of bounds memory access"
expect mem_far_store       "out of bounds memory access"
expect mem_far_store_v128  "out of bounds memory access"

expect exn_uncaught              "uncaught exception"
expect exn_uncaught_past_handler "uncaught exception"
expect exn_trap_not_caught       "unreachable executed"
expect exn_trap_not_caught_deep  "integer divide by zero"
expect exn_throw_null            "null reference"
expect exn_throw_null_global     "null reference"
expect exn_throw_null_table      "null reference"
expect exn_uncaught_deep         "uncaught exception"
expect exn_uncaught_indirect     "uncaught exception"
expect exn_uncaught_before_region "uncaught exception"
expect exn_uncaught_before_region_direct "uncaught exception"
expect exn_uncaught_from_handler "uncaught exception"
expect exn_stale_rethrow         "uncaught exception"
expect exn_tail_out_uncaught     "uncaught exception"
expect exn_uncaught_in_loop      "uncaught exception"
expect exn_uncaught_nested_regions "uncaught exception"
expect exn_uncaught_other_tag    "uncaught exception"
expect exn_uncaught_deep_pads    "uncaught exception"
expect exn_uncaught_tail_chain   "uncaught exception"
expect exn_throw_null_select     "null reference"
expect exn_trap_in_handler       "out of bounds memory access"

expect exn_trap_oob_in_region      "out of bounds memory access"
expect exn_trap_ind_type_in_region "indirect call type mismatch"
expect exn_trap_ind_null_in_region "uninitialized element"
expect exn_trap_conv_in_region     "invalid conversion to integer"
expect exn_trap_overflow_in_region "call stack exhausted"
expect exn_trap_after_catch        "integer divide by zero"

expect exn_caught_deep_ok        "OK"
expect exn_caught_past_pads_ok   "OK"

# A program's only module with a tag and nothing of the collector's keeps the
# unwind records an exception walks; one with no tag keeps none.
BIN=("$ALL" exnsole)
expect caught_across "OK"
expect uncaught      "uncaught exception"
BIN=("$ALL" traps)
printf '(module (func $f (export "f") (param i32) (result i32)\n  (if (result i32) (i32.eqz (local.get 0)) (then (i32.const 1))\n    (else (i32.add (call $f (i32.sub (local.get 0) (i32.const 1))) (i32.const 1))))))\n' \
  > "$WORK/notag$FTAG.wat"
recs=$(WARMC_TABLE_STATS=1 wtimeout ./$BUILD/warmc ${WARMC_FLAGS:-} $WARMC_TARGET_FLAGS \
         -o "$WORK/notag$FTAG" "$WORK/notag$FTAG.wat" 2>&1 | sed -n 's/^tables: \([0-9]*\)\/.*/\1/p')
if [ "$recs" = 0 ]; then pass=$((pass+1)); else
  echo "FAIL[traps] a module with no tag kept $recs unwind records, where nothing walks them"
  fail=$((fail+1)); fi
expect tail_into_catcher_ok      "OK"
expect dead_table_get            "out of bounds table access"

# call_indirect through the code tables of a table nothing writes: every
# slot a stub stands in must say what the full lookup says
BIN=("$ALL" ictraps)
expect ict_ok                "OK"
expect ict_x_null            "uninitialized element"
expect ict_x_type            "indirect call type mismatch"
expect ict_x_oob_pad         "undefined element"
expect ict_x_oob_end         "undefined element"
expect ict_x_oob             "undefined element"
expect ict_x_oob_top         "undefined element"
expect ict_x_tail_null       "uninitialized element"
expect ict_x_tail_oob        "undefined element"
expect ict_y_null_below      "uninitialized element"
expect ict_y_type_below      "indirect call type mismatch"
expect ict_y_null_in         "uninitialized element"
expect ict_y_type_in         "indirect call type mismatch"
expect ict_y_type_in_end     "indirect call type mismatch"
expect ict_y_oob_pad         "undefined element"
expect ict_y_oob_past        "undefined element"
expect ict_y_oob_far         "undefined element"
expect ict_y_oob_2p31        "undefined element"
expect ict_y_oob_wrap        "undefined element"
expect ict_y_tail_type_below "indirect call type mismatch"
expect ict_y_tail_null_in    "uninitialized element"
expect ict_z_type            "indirect call type mismatch"
expect ict_z_null            "uninitialized element"
expect ict_z_oob             "undefined element"
expect ict_loop_type         "indirect call type mismatch"

# a trampoline in GHC's shape, which tramp.c turns into tail calls: each call
# its loop would have made traps as it did, and so does one through the
# type its functions now have the shape of
BIN=("$ALL" tramptraps)
expect tramp_ok              "OK"
expect tramp_x_type          "indirect call type mismatch"
expect tramp_x_null          "uninitialized element"
expect tramp_x_oob           "undefined element"
expect tramp_x_far           "undefined element"
expect tramp_c_on_stg        "indirect call type mismatch"

# a module in Go's shape, whose stack pointer gosp.c passes to its functions:
# each call through Go's type traps as it did, from an export or from a Go
# function, so does one through the type its functions now have the shape
# of, and a Go function's own trap is the one reported
BIN=("$ALL" gosptraps)
expect gosp_ok               "OK"
expect gosp_x_type           "indirect call type mismatch"
expect gosp_x_null           "uninitialized element"
expect gosp_x_oob            "undefined element"
expect gosp_go_x_type        "indirect call type mismatch"
expect gosp_go_x_null        "uninitialized element"
expect gosp_go_x_oob         "undefined element"
expect gosp_c2_on_go         "indirect call type mismatch"
expect gosp_c2_ok            "OK"
expect gosp_trap             "unreachable"

# a 64-bit memory past 4 GiB: each width, an offset past 2^32, a segment,
# growth, bulk operations and a loop across the 4 GiB line check their own
# answers, and an access a byte past the end traps, however it is reached.
# Windows commits a memory's pages when it is made, 4 GiB of commit charge a
# run, more than the rows running side by side have between them, so there
# only the -O2 row runs it (test/gen_mem64.py runs every level, one at a time).
mem64big=1
case "$(uname -s)" in
  MINGW*|CLANG*|MSYS*)
    case "${WARMC_FLAGS:--O2}" in -O2) [ -z "${WARMC_FAR_BRANCH:-}" ] || mem64big=0 ;;
                                  *) mem64big=0 ;; esac ;;
esac
if [ "$mem64big" = 1 ]; then
  case "$(uname -s)" in MINGW*|CLANG*|MSYS*) COMMIT_RETRY=1 ;; esac
  BIN=("$ALL" mem64big)
  for e in big_size big_widths big_offset big_active big_last big_grow big_grow_cap \
           big_fill big_copy big_init big_loop; do
    expect "$e" "OK"
  done
  for e in big_past big_past_offset big_past_dyn big_fill_past big_copy_past \
           big_loop_past; do
    expect "$e" "out of bounds memory access"
  done
  COMMIT_RETRY=0
fi

echo "traps: $pass passed, $fail failed"
[ "$fail" -eq 0 ] || exit 1
echo "traps: $pass passed, $fail failed (as when nothing it depends on was as now)" |
  python3 test/testcache.py put row "$ROWKEY"
