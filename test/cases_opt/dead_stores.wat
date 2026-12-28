;; A store that a later one writes over is dead (opt.c pass_memopt) where the
;; later one traps if it does, and with the same trap.
;;
;; Two addresses of one place may not be one for every q: q[8] is past any
;; memory where q + 8 wraps, and (q + 8)[0] is not.  toN stores N bits first
;; through the offset and then through the add, which leaves both; fromN the
;; other way round, where the first is dead.  Through q - 64, and with some of
;; it in each, first and second; chain has two dead.  With -fexact-trap the
;; later must not trap alone either: only an access of q itself before them
;; shows that q + 8 did not wrap (vouched).
;;
;; With what may trap another way between the two the first would trap ahead
;; of that, and is not dead: the functions from divu on store at q, do what
;; may trap for d, and store at q again.  From divc on what is between cannot
;; trap, or only as an access does, and the first store is dead still.
;;
;; At a constant address inside the memory's smallest size the first store has
;; no trap, and is dead whatever is between: the functions from first on, a
;; division between, are of such places, up to the last one (last..), and of
;; the next to it (past..), which are not.  Nor is one past the smallest size
;; that the memory was grown for (grown), nor one a call reads (peeked).
;; (far_long's address is past 2^64: it traps ahead of its store, which could
;; go for all that.)
;; test/gen_dead_stores.py makes the module and works out the answers.
;;
;; stats -O2: dead_stores=30
;; stats -O2 -fexact-trap a64: dead_stores=6
;; flags: -O2 -fexact-trap
;; flags: -O2 -fno-guard-pages
;; run: to8 0 => i32:2
;; run: to8 -4 => trap: out of bounds memory access
;; run -O3: to8 -4 => i32:2
;; run: to16 0 => i32:2
;; run: to16 -4 => trap: out of bounds memory access
;; run -O3: to16 -4 => i32:2
;; run: to32 0 => i32:2
;; run: to32 65524 => i32:2
;; run: to32 65525 => trap: out of bounds memory access
;; run: to32 -4 => trap: out of bounds memory access
;; run -O3: to32 -4 => i32:2
;; run: to32 -8 => trap: out of bounds memory access
;; run -O3: to32 -8 => i32:2
;; run: to32 -9 => trap: out of bounds memory access
;; run: to64 0 => i32:2
;; run: to64 -4 => trap: out of bounds memory access
;; run -O3: to64 -4 => i32:2
;; run: to128 0 => i32:2
;; run: to128 -4 => trap: out of bounds memory access
;; run -O3: to128 -4 => i32:2
;; run: from8 0 => i32:2
;; run: from8 -4 => trap: out of bounds memory access
;; run: from16 0 => i32:2
;; run: from16 -4 => trap: out of bounds memory access
;; run: from32 0 => i32:2
;; run: from32 65525 => trap: out of bounds memory access
;; run: from32 -4 => trap: out of bounds memory access
;; run: from32 -8 => trap: out of bounds memory access
;; run: from32 -9 => trap: out of bounds memory access
;; run: from64 0 => i32:2
;; run: from64 -4 => trap: out of bounds memory access
;; run: from128 0 => i32:2
;; run: from128 -4 => trap: out of bounds memory access
;; run: down 0 => trap: out of bounds memory access
;; run: down 8 => trap: out of bounds memory access
;; run: down 63 => trap: out of bounds memory access
;; run: down 64 => i32:2
;; run: down -8 => trap: out of bounds memory access
;; run: up 8 => trap: out of bounds memory access
;; run: up 64 => i32:2
;; run: up 0 => trap: out of bounds memory access
;; run: half 0 => i32:2
;; run: half -4 => i32:2
;; run: half -5 => trap: out of bounds memory access
;; run -O3: half -5 => i32:2
;; run: half -8 => trap: out of bounds memory access
;; run -O3: half -8 => i32:2
;; run: half -9 => trap: out of bounds memory access
;; run: whole 0 => i32:2
;; run: whole -4 => i32:2
;; run: whole -5 => trap: out of bounds memory access
;; run: same 0 => i32:2
;; run: same -8 => i32:2
;; run: same -9 => trap: out of bounds memory access
;; run: same 65520 => i32:2
;; run: same 65521 => trap: out of bounds memory access
;; run: vouched 0 => i32:3
;; run: vouched -4 => trap: out of bounds memory access
;; run: vouched -8 => trap: out of bounds memory access
;; run: chain 0 => i32:3
;; run: chain -4 => trap: out of bounds memory access
;; run: chain -8 => trap: out of bounds memory access
;; run: unchained 0 => i32:3
;; run: unchained -4 => trap: out of bounds memory access
;; run -O3: unchained -4 => i32:3
;; run: unchained -5 => trap: out of bounds memory access
;; run: unchained -8 => trap: out of bounds memory access
;; run: divu 32 0 => trap: integer divide by zero
;; run: divu 32 7 => i32:114
;; run: divu 65533 0 => trap: out of bounds memory access
;; run: divu 65533 7 => trap: out of bounds memory access
;; run: divs 32 -1 => trap: integer overflow
;; run: divs 32 0 => trap: integer divide by zero
;; run: divs 32 2 => i32:-1073741724
;; run: divs 65533 -1 => trap: out of bounds memory access
;; run: divs 65533 0 => trap: out of bounds memory access
;; run: divs 65533 2 => trap: out of bounds memory access
;; run: remu 32 0 => trap: integer divide by zero
;; run: remu 32 7 => i32:102
;; run: remu 65533 0 => trap: out of bounds memory access
;; run: remu 65533 7 => trap: out of bounds memory access
;; run: div64 32 0 => trap: integer divide by zero
;; run: div64 32 7 => i32:114
;; run: div64 65533 0 => trap: out of bounds memory access
;; run: div64 65533 7 => trap: out of bounds memory access
;; run: trunc 32 2143289344 => trap: invalid conversion to integer
;; run: trunc 32 1090519040 => i32:108
;; run: trunc 65533 2143289344 => trap: out of bounds memory access
;; run: trunc 65533 1090519040 => trap: out of bounds memory access
;; run: fieldget 32 0 => trap: null reference
;; run: fieldget 32 1 => i32:103
;; run: fieldget 65533 0 => trap: out of bounds memory access
;; run: fieldget 65533 1 => trap: out of bounds memory access
;; run: fieldset 32 0 => trap: null reference
;; run: fieldset 32 1 => i32:109
;; run: fieldset 65533 0 => trap: out of bounds memory access
;; run: fieldset 65533 1 => trap: out of bounds memory access
;; run: arrlen 32 0 => trap: null reference
;; run: arrlen 32 1 => i32:104
;; run: arrlen 65533 0 => trap: out of bounds memory access
;; run: arrlen 65533 1 => trap: out of bounds memory access
;; run: elemget 32 4 => trap: out of bounds array access
;; run: elemget 32 3 => i32:106
;; run: elemget 65533 4 => trap: out of bounds memory access
;; run: elemget 65533 3 => trap: out of bounds memory access
;; run: elemset 32 4 => trap: out of bounds array access
;; run: elemset 32 3 => i32:109
;; run: elemset 65533 4 => trap: out of bounds memory access
;; run: elemset 65533 3 => trap: out of bounds memory access
;; run: i31get 32 0 => trap: null reference
;; run: i31get 32 1 => i32:105
;; run: i31get 65533 0 => trap: out of bounds memory access
;; run: i31get 65533 1 => trap: out of bounds memory access
;; run: nonnull 32 0 => trap: null reference
;; run: nonnull 32 1 => i32:100
;; run: nonnull 65533 0 => trap: out of bounds memory access
;; run: nonnull 65533 1 => trap: out of bounds memory access
;; run: cast 32 0 => trap: cast failure
;; run: cast 32 1 => i32:100
;; run: cast 65533 0 => trap: out of bounds memory access
;; run: cast 65533 1 => trap: out of bounds memory access
;; run: tableget 32 4 => trap: out of bounds table access
;; run: tableget 32 3 => i32:101
;; run: tableget 65533 4 => trap: out of bounds memory access
;; run: tableget 65533 3 => trap: out of bounds memory access
;; run: tableset 32 4 => trap: out of bounds table access
;; run: tableset 32 3 => i32:109
;; run: tableset 65533 4 => trap: out of bounds memory access
;; run: tableset 65533 3 => trap: out of bounds memory access
;; run: divc 32 70 => i32:110
;; run: divc 65533 70 => trap: out of bounds memory access
;; run: truncsat 32 2143289344 => i32:100
;; run: truncsat 65533 2143289344 => trap: out of bounds memory access
;; run: fieldgiven 32 0 => i32:103
;; run: fieldgiven 65533 0 => trap: out of bounds memory access
;; run: fieldput 32 0 => i32:109
;; run: fieldput 65533 0 => trap: out of bounds memory access
;; run: elemput 32 6 => i32:109
;; run: elemput 65533 6 => trap: out of bounds memory access
;; run: global 32 0 => i32:109
;; run: global 65533 0 => trap: out of bounds memory access
;; run: elemdrop 32 0 => i32:109
;; run: elemdrop 65533 0 => trap: out of bounds memory access
;; run: datadrop 32 0 => i32:109
;; run: datadrop 65533 0 => trap: out of bounds memory access
;; run: loaded 32 0 => i32:100
;; run: loaded 65533 0 => trap: out of bounds memory access
;; run: stored 32 8 => i32:109
;; run: stored 65533 8 => trap: out of bounds memory access
;; run: first 0 => trap: integer divide by zero
;; run: first 7 => i32:16
;; run: last 0 => trap: integer divide by zero
;; run: last 7 => i32:16
;; run: past 0 => trap: out of bounds memory access
;; run: past 7 => trap: out of bounds memory access
;; run: last_off 0 => trap: integer divide by zero
;; run: last_off 7 => i32:16
;; run: past_off 0 => trap: out of bounds memory access
;; run: past_off 7 => trap: out of bounds memory access
;; run: far_off 0 => trap: out of bounds memory access
;; run: far_off 7 => trap: out of bounds memory access
;; run: last8 0 => trap: integer divide by zero
;; run: last8 7 => i32:16
;; run: past8 0 => trap: out of bounds memory access
;; run: past8 7 => trap: out of bounds memory access
;; run: last64 0 => trap: integer divide by zero
;; run: last64 7 => i32:16
;; run: past64 0 => trap: out of bounds memory access
;; run: past64 7 => trap: out of bounds memory access
;; run: last128 0 => trap: integer divide by zero
;; run: last128 7 => i32:16
;; run: past128 0 => trap: out of bounds memory access
;; run: past128 7 => trap: out of bounds memory access
;; run: last_long 0 => trap: integer divide by zero
;; run: last_long 7 => i32:16
;; run: past_long 0 => trap: out of bounds memory access
;; run: past_long 7 => trap: out of bounds memory access
;; run: far_long 0 => trap: out of bounds memory access
;; run: far_long 7 => trap: out of bounds memory access
;; run: grown 0 => trap: integer divide by zero
;; run: grown 7 => i32:16
;; run: peeked 0 => trap: integer divide by zero
;; run: peeked 7 => i32:17
(module
  (memory 1)
  (memory i64 1)
  (memory 1 2)
  (type $s (struct (field (mut i32)) (field (mut i32))))
  (type $v (array (mut i32)))
  (table $t 4 funcref)
  (elem $dropped func)
  (data $dropped "x")
  (global $g (mut i32) (i32.const 0))
  (global $one (ref $s) (struct.new $s (i32.const 3) (i32.const 0)))
  (global $arr (ref $v) (array.new $v (i32.const 6) (i32.const 4)))
  (type $p (func (param i32) (result i32)))
  (table $f (export "calls") funcref (elem $peek))
  (func $peek (type $p) (i32.load (local.get 0)))
  (func (export "to8") (param $q i32) (result i32)
    (i32.store8 offset=8 (local.get $q) (i32.const 1))
    (i32.store8 offset=0 (i32.add (local.get $q) (i32.const 8)) (i32.const 2))
    (i32.load8_u offset=0 (i32.add (local.get $q) (i32.const 8))))
  (func (export "to16") (param $q i32) (result i32)
    (i32.store16 offset=8 (local.get $q) (i32.const 1))
    (i32.store16 offset=0 (i32.add (local.get $q) (i32.const 8)) (i32.const 2))
    (i32.load16_u offset=0 (i32.add (local.get $q) (i32.const 8))))
  (func (export "to32") (param $q i32) (result i32)
    (i32.store offset=8 (local.get $q) (i32.const 1))
    (i32.store offset=0 (i32.add (local.get $q) (i32.const 8)) (i32.const 2))
    (i32.load offset=0 (i32.add (local.get $q) (i32.const 8))))
  (func (export "to64") (param $q i32) (result i32)
    (i64.store offset=8 (local.get $q) (i64.const 1))
    (i64.store offset=0 (i32.add (local.get $q) (i32.const 8)) (i64.const 2))
    (i32.wrap_i64 (i64.load offset=0 (i32.add (local.get $q) (i32.const 8)))))
  (func (export "to128") (param $q i32) (result i32)
    (v128.store offset=8 (local.get $q) (i32x4.splat (i32.const 1)))
    (v128.store offset=0 (i32.add (local.get $q) (i32.const 8)) (i32x4.splat (i32.const 2)))
    (i32x4.extract_lane 0 (v128.load offset=0 (i32.add (local.get $q) (i32.const 8)))))
  (func (export "from8") (param $q i32) (result i32)
    (i32.store8 offset=0 (i32.add (local.get $q) (i32.const 8)) (i32.const 1))
    (i32.store8 offset=8 (local.get $q) (i32.const 2))
    (i32.load8_u offset=8 (local.get $q)))
  (func (export "from16") (param $q i32) (result i32)
    (i32.store16 offset=0 (i32.add (local.get $q) (i32.const 8)) (i32.const 1))
    (i32.store16 offset=8 (local.get $q) (i32.const 2))
    (i32.load16_u offset=8 (local.get $q)))
  (func (export "from32") (param $q i32) (result i32)
    (i32.store offset=0 (i32.add (local.get $q) (i32.const 8)) (i32.const 1))
    (i32.store offset=8 (local.get $q) (i32.const 2))
    (i32.load offset=8 (local.get $q)))
  (func (export "from64") (param $q i32) (result i32)
    (i64.store offset=0 (i32.add (local.get $q) (i32.const 8)) (i64.const 1))
    (i64.store offset=8 (local.get $q) (i64.const 2))
    (i32.wrap_i64 (i64.load offset=8 (local.get $q))))
  (func (export "from128") (param $q i32) (result i32)
    (v128.store offset=0 (i32.add (local.get $q) (i32.const 8)) (i32x4.splat (i32.const 1)))
    (v128.store offset=8 (local.get $q) (i32x4.splat (i32.const 2)))
    (i32x4.extract_lane 0 (v128.load offset=8 (local.get $q))))
  (func (export "down") (param $q i32) (result i32)
    (i32.store offset=72 (i32.add (local.get $q) (i32.const -64)) (i32.const 1))
    (i32.store offset=0 (i32.add (local.get $q) (i32.const 8)) (i32.const 2))
    (i32.load offset=0 (i32.add (local.get $q) (i32.const 8))))
  (func (export "up") (param $q i32) (result i32)
    (i32.store offset=0 (i32.add (local.get $q) (i32.const 8)) (i32.const 1))
    (i32.store offset=72 (i32.add (local.get $q) (i32.const -64)) (i32.const 2))
    (i32.load offset=72 (i32.add (local.get $q) (i32.const -64))))
  (func (export "half") (param $q i32) (result i32)
    (i32.store offset=4 (i32.add (local.get $q) (i32.const 4)) (i32.const 1))
    (i32.store offset=0 (i32.add (local.get $q) (i32.const 8)) (i32.const 2))
    (i32.load offset=0 (i32.add (local.get $q) (i32.const 8))))
  (func (export "whole") (param $q i32) (result i32)
    (i32.store offset=0 (i32.add (local.get $q) (i32.const 8)) (i32.const 1))
    (i32.store offset=4 (i32.add (local.get $q) (i32.const 4)) (i32.const 2))
    (i32.load offset=4 (i32.add (local.get $q) (i32.const 4))))
  (func (export "same") (param $q i32) (result i32)
    (i32.store offset=4 (i32.add (local.get $q) (i32.const 8)) (i32.const 1))
    (i32.store offset=4 (i32.add (local.get $q) (i32.const 8)) (i32.const 2))
    (i32.load offset=4 (i32.add (local.get $q) (i32.const 8))))
  (func (export "vouched") (param $q i32) (result i32)
    (i32.store8 offset=0 (local.get $q) (i32.const 1))
    (i32.store8 offset=0 (i32.add (local.get $q) (i32.const 8)) (i32.const 2))
    (i32.store8 offset=8 (local.get $q) (i32.const 3))
    (i32.load8_u offset=8 (local.get $q)))
  (func (export "chain") (param $q i32) (result i32)
    (i32.store offset=8 (local.get $q) (i32.const 1))
    (i32.store offset=0 (i32.add (local.get $q) (i32.const 8)) (i32.const 2))
    (i32.store offset=8 (local.get $q) (i32.const 3))
    (i32.load offset=8 (local.get $q)))
  (func (export "unchained") (param $q i32) (result i32)
    (i32.store offset=8 (local.get $q) (i32.const 1))
    (i32.store offset=0 (i32.add (local.get $q) (i32.const 8)) (i32.const 2))
    (i32.store offset=4 (i32.add (local.get $q) (i32.const 4)) (i32.const 3))
    (i32.load offset=4 (i32.add (local.get $q) (i32.const 4))))
  (func (export "divu") (param $q i32) (param $d i32) (result i32) (local $x i32)
    (i32.store (local.get $q) (i32.const 1))
    (local.set $x (i32.div_u (i32.const 100) (local.get $d)))
    (i32.store (local.get $q) (local.get $x))
    (i32.add (i32.load (local.get $q)) (i32.const 100)))
  (func (export "divs") (param $q i32) (param $d i32) (result i32) (local $x i32)
    (i32.store (local.get $q) (i32.const 1))
    (local.set $x (i32.div_s (i32.const -2147483648) (local.get $d)))
    (i32.store (local.get $q) (local.get $x))
    (i32.add (i32.load (local.get $q)) (i32.const 100)))
  (func (export "remu") (param $q i32) (param $d i32) (result i32) (local $x i32)
    (i32.store (local.get $q) (i32.const 1))
    (local.set $x (i32.rem_u (i32.const 100) (local.get $d)))
    (i32.store (local.get $q) (local.get $x))
    (i32.add (i32.load (local.get $q)) (i32.const 100)))
  (func (export "div64") (param $q i32) (param $d i32) (result i32) (local $x i32)
    (i32.store (local.get $q) (i32.const 1))
    (local.set $x (i32.wrap_i64 (i64.div_u (i64.const 100) (i64.extend_i32_u (local.get $d)))))
    (i32.store (local.get $q) (local.get $x))
    (i32.add (i32.load (local.get $q)) (i32.const 100)))
  (func (export "trunc") (param $q i32) (param $d i32) (result i32) (local $x i32)
    (i32.store (local.get $q) (i32.const 1))
    (local.set $x (i32.trunc_f32_s (f32.reinterpret_i32 (local.get $d))))
    (i32.store (local.get $q) (local.get $x))
    (i32.add (i32.load (local.get $q)) (i32.const 100)))
  (func (export "fieldget") (param $q i32) (param $d i32) (result i32) (local $x i32) (local $o (ref null $s)) (local.set $o (select (result (ref null $s)) (global.get $one) (ref.null $s) (local.get $d)))
    (i32.store (local.get $q) (i32.const 1))
    (local.set $x (struct.get $s 0 (local.get $o)))
    (i32.store (local.get $q) (local.get $x))
    (i32.add (i32.load (local.get $q)) (i32.const 100)))
  (func (export "fieldset") (param $q i32) (param $d i32) (result i32) (local $x i32) (local $o (ref null $s)) (local.set $o (select (result (ref null $s)) (global.get $one) (ref.null $s) (local.get $d)))
    (i32.store (local.get $q) (i32.const 1))
    (local.set $x (block (result i32) (struct.set $s 1 (local.get $o) (i32.const 4)) (i32.const 9)))
    (i32.store (local.get $q) (local.get $x))
    (i32.add (i32.load (local.get $q)) (i32.const 100)))
  (func (export "arrlen") (param $q i32) (param $d i32) (result i32) (local $x i32) (local $a (ref null $v)) (local.set $a (select (result (ref null $v)) (global.get $arr) (ref.null $v) (local.get $d)))
    (i32.store (local.get $q) (i32.const 1))
    (local.set $x (array.len (local.get $a)))
    (i32.store (local.get $q) (local.get $x))
    (i32.add (i32.load (local.get $q)) (i32.const 100)))
  (func (export "elemget") (param $q i32) (param $d i32) (result i32) (local $x i32)
    (i32.store (local.get $q) (i32.const 1))
    (local.set $x (array.get $v (global.get $arr) (local.get $d)))
    (i32.store (local.get $q) (local.get $x))
    (i32.add (i32.load (local.get $q)) (i32.const 100)))
  (func (export "elemset") (param $q i32) (param $d i32) (result i32) (local $x i32)
    (i32.store (local.get $q) (i32.const 1))
    (local.set $x (block (result i32) (array.set $v (global.get $arr) (local.get $d) (i32.const 6)) (i32.const 9)))
    (i32.store (local.get $q) (local.get $x))
    (i32.add (i32.load (local.get $q)) (i32.const 100)))
  (func (export "i31get") (param $q i32) (param $d i32) (result i32) (local $x i32) (local $i i31ref) (local.set $i (select (result i31ref) (ref.i31 (i32.const 5)) (ref.null i31) (local.get $d)))
    (i32.store (local.get $q) (i32.const 1))
    (local.set $x (i31.get_s (local.get $i)))
    (i32.store (local.get $q) (local.get $x))
    (i32.add (i32.load (local.get $q)) (i32.const 100)))
  (func (export "nonnull") (param $q i32) (param $d i32) (result i32) (local $x i32) (local $o (ref null $s)) (local.set $o (select (result (ref null $s)) (global.get $one) (ref.null $s) (local.get $d)))
    (i32.store (local.get $q) (i32.const 1))
    (local.set $x (ref.is_null (ref.as_non_null (local.get $o))))
    (i32.store (local.get $q) (local.get $x))
    (i32.add (i32.load (local.get $q)) (i32.const 100)))
  (func (export "cast") (param $q i32) (param $d i32) (result i32) (local $x i32) (local $e eqref) (local.set $e (select (result eqref) (global.get $one) (ref.i31 (i32.const 5)) (local.get $d)))
    (i32.store (local.get $q) (i32.const 1))
    (local.set $x (ref.is_null (ref.cast (ref $s) (local.get $e))))
    (i32.store (local.get $q) (local.get $x))
    (i32.add (i32.load (local.get $q)) (i32.const 100)))
  (func (export "tableget") (param $q i32) (param $d i32) (result i32) (local $x i32)
    (i32.store (local.get $q) (i32.const 1))
    (local.set $x (ref.is_null (table.get $t (local.get $d))))
    (i32.store (local.get $q) (local.get $x))
    (i32.add (i32.load (local.get $q)) (i32.const 100)))
  (func (export "tableset") (param $q i32) (param $d i32) (result i32) (local $x i32)
    (i32.store (local.get $q) (i32.const 1))
    (local.set $x (block (result i32) (table.set $t (local.get $d) (ref.null func)) (i32.const 9)))
    (i32.store (local.get $q) (local.get $x))
    (i32.add (i32.load (local.get $q)) (i32.const 100)))
  (func (export "divc") (param $q i32) (param $d i32) (result i32) (local $x i32)
    (i32.store (local.get $q) (i32.const 1))
    (local.set $x (i32.div_u (local.get $d) (i32.const 7)))
    (i32.store (local.get $q) (local.get $x))
    (i32.add (i32.load (local.get $q)) (i32.const 100)))
  (func (export "truncsat") (param $q i32) (param $d i32) (result i32) (local $x i32)
    (i32.store (local.get $q) (i32.const 1))
    (local.set $x (i32.trunc_sat_f32_s (f32.reinterpret_i32 (local.get $d))))
    (i32.store (local.get $q) (local.get $x))
    (i32.add (i32.load (local.get $q)) (i32.const 100)))
  (func (export "fieldgiven") (param $q i32) (param $d i32) (result i32) (local $x i32)
    (i32.store (local.get $q) (i32.const 1))
    (local.set $x (struct.get $s 0 (global.get $one)))
    (i32.store (local.get $q) (local.get $x))
    (i32.add (i32.load (local.get $q)) (i32.const 100)))
  (func (export "fieldput") (param $q i32) (param $d i32) (result i32) (local $x i32)
    (i32.store (local.get $q) (i32.const 1))
    (local.set $x (block (result i32) (struct.set $s 1 (global.get $one) (local.get $d)) (i32.const 9)))
    (i32.store (local.get $q) (local.get $x))
    (i32.add (i32.load (local.get $q)) (i32.const 100)))
  (func (export "elemput") (param $q i32) (param $d i32) (result i32) (local $x i32)
    (i32.store (local.get $q) (i32.const 1))
    (local.set $x (block (result i32) (array.set $v (global.get $arr) (i32.const 1) (local.get $d)) (i32.const 9)))
    (i32.store (local.get $q) (local.get $x))
    (i32.add (i32.load (local.get $q)) (i32.const 100)))
  (func (export "global") (param $q i32) (param $d i32) (result i32) (local $x i32)
    (i32.store (local.get $q) (i32.const 1))
    (local.set $x (block (result i32) (global.set $g (local.get $d)) (i32.const 9)))
    (i32.store (local.get $q) (local.get $x))
    (i32.add (i32.load (local.get $q)) (i32.const 100)))
  (func (export "elemdrop") (param $q i32) (param $d i32) (result i32) (local $x i32)
    (i32.store (local.get $q) (i32.const 1))
    (local.set $x (block (result i32) (elem.drop $dropped) (i32.const 9)))
    (i32.store (local.get $q) (local.get $x))
    (i32.add (i32.load (local.get $q)) (i32.const 100)))
  (func (export "datadrop") (param $q i32) (param $d i32) (result i32) (local $x i32)
    (i32.store (local.get $q) (i32.const 1))
    (local.set $x (block (result i32) (data.drop $dropped) (i32.const 9)))
    (i32.store (local.get $q) (local.get $x))
    (i32.add (i32.load (local.get $q)) (i32.const 100)))
  (func (export "loaded") (param $q i32) (param $d i32) (result i32) (local $x i32)
    (i32.store (local.get $q) (i32.const 1))
    (local.set $x (i32.load offset=4 (local.get $q)))
    (i32.store (local.get $q) (local.get $x))
    (i32.add (i32.load (local.get $q)) (i32.const 100)))
  (func (export "stored") (param $q i32) (param $d i32) (result i32) (local $x i32)
    (i32.store (local.get $q) (i32.const 1))
    (local.set $x (block (result i32) (i32.store offset=4 (local.get $q) (local.get $d)) (i32.const 9)))
    (i32.store (local.get $q) (local.get $x))
    (i32.add (i32.load (local.get $q)) (i32.const 100)))
  (func (export "first") (param $d i32) (result i32) (local $x i32)
    (i32.store 0 offset=0 (i32.const 0) (i32.const 1))
    (local.set $x (i32.div_u (i32.const 100) (local.get $d)))
    (i32.store 0 offset=0 (i32.const 0) (i32.const 2))
    (i32.add (local.get $x) (i32.load 0 offset=0 (i32.const 0))))
  (func (export "last") (param $d i32) (result i32) (local $x i32)
    (i32.store 0 offset=0 (i32.const 65532) (i32.const 1))
    (local.set $x (i32.div_u (i32.const 100) (local.get $d)))
    (i32.store 0 offset=0 (i32.const 65532) (i32.const 2))
    (i32.add (local.get $x) (i32.load 0 offset=0 (i32.const 65532))))
  (func (export "past") (param $d i32) (result i32) (local $x i32)
    (i32.store 0 offset=0 (i32.const 65533) (i32.const 1))
    (local.set $x (i32.div_u (i32.const 100) (local.get $d)))
    (i32.store 0 offset=0 (i32.const 65533) (i32.const 2))
    (i32.add (local.get $x) (i32.load 0 offset=0 (i32.const 65533))))
  (func (export "last_off") (param $d i32) (result i32) (local $x i32)
    (i32.store 0 offset=65516 (i32.const 16) (i32.const 1))
    (local.set $x (i32.div_u (i32.const 100) (local.get $d)))
    (i32.store 0 offset=65516 (i32.const 16) (i32.const 2))
    (i32.add (local.get $x) (i32.load 0 offset=65516 (i32.const 16))))
  (func (export "past_off") (param $d i32) (result i32) (local $x i32)
    (i32.store 0 offset=65517 (i32.const 16) (i32.const 1))
    (local.set $x (i32.div_u (i32.const 100) (local.get $d)))
    (i32.store 0 offset=65517 (i32.const 16) (i32.const 2))
    (i32.add (local.get $x) (i32.load 0 offset=65517 (i32.const 16))))
  (func (export "far_off") (param $d i32) (result i32) (local $x i32)
    (i32.store 0 offset=4294967292 (i32.const 8) (i32.const 1))
    (local.set $x (i32.div_u (i32.const 100) (local.get $d)))
    (i32.store 0 offset=4294967292 (i32.const 8) (i32.const 2))
    (i32.add (local.get $x) (i32.load 0 offset=4294967292 (i32.const 8))))
  (func (export "last8") (param $d i32) (result i32) (local $x i32)
    (i32.store8 0 offset=0 (i32.const 65535) (i32.const 1))
    (local.set $x (i32.div_u (i32.const 100) (local.get $d)))
    (i32.store8 0 offset=0 (i32.const 65535) (i32.const 2))
    (i32.add (local.get $x) (i32.load8_u 0 offset=0 (i32.const 65535))))
  (func (export "past8") (param $d i32) (result i32) (local $x i32)
    (i32.store8 0 offset=0 (i32.const 65536) (i32.const 1))
    (local.set $x (i32.div_u (i32.const 100) (local.get $d)))
    (i32.store8 0 offset=0 (i32.const 65536) (i32.const 2))
    (i32.add (local.get $x) (i32.load8_u 0 offset=0 (i32.const 65536))))
  (func (export "last64") (param $d i32) (result i32) (local $x i32)
    (i64.store 0 offset=0 (i32.const 65528) (i64.const 1))
    (local.set $x (i32.div_u (i32.const 100) (local.get $d)))
    (i64.store 0 offset=0 (i32.const 65528) (i64.const 2))
    (i32.add (local.get $x) (i32.wrap_i64 (i64.load 0 offset=0 (i32.const 65528)))))
  (func (export "past64") (param $d i32) (result i32) (local $x i32)
    (i64.store 0 offset=0 (i32.const 65529) (i64.const 1))
    (local.set $x (i32.div_u (i32.const 100) (local.get $d)))
    (i64.store 0 offset=0 (i32.const 65529) (i64.const 2))
    (i32.add (local.get $x) (i32.wrap_i64 (i64.load 0 offset=0 (i32.const 65529)))))
  (func (export "last128") (param $d i32) (result i32) (local $x i32)
    (v128.store 0 offset=0 (i32.const 65520) (i32x4.splat (i32.const 1)))
    (local.set $x (i32.div_u (i32.const 100) (local.get $d)))
    (v128.store 0 offset=0 (i32.const 65520) (i32x4.splat (i32.const 2)))
    (i32.add (local.get $x) (i32x4.extract_lane 0 (v128.load 0 offset=0 (i32.const 65520)))))
  (func (export "past128") (param $d i32) (result i32) (local $x i32)
    (v128.store 0 offset=0 (i32.const 65521) (i32x4.splat (i32.const 1)))
    (local.set $x (i32.div_u (i32.const 100) (local.get $d)))
    (v128.store 0 offset=0 (i32.const 65521) (i32x4.splat (i32.const 2)))
    (i32.add (local.get $x) (i32x4.extract_lane 0 (v128.load 0 offset=0 (i32.const 65521)))))
  (func (export "last_long") (param $d i32) (result i32) (local $x i32)
    (i32.store 1 offset=65516 (i64.const 16) (i32.const 1))
    (local.set $x (i32.div_u (i32.const 100) (local.get $d)))
    (i32.store 1 offset=65516 (i64.const 16) (i32.const 2))
    (i32.add (local.get $x) (i32.load 1 offset=65516 (i64.const 16))))
  (func (export "past_long") (param $d i32) (result i32) (local $x i32)
    (i32.store 1 offset=65517 (i64.const 16) (i32.const 1))
    (local.set $x (i32.div_u (i32.const 100) (local.get $d)))
    (i32.store 1 offset=65517 (i64.const 16) (i32.const 2))
    (i32.add (local.get $x) (i32.load 1 offset=65517 (i64.const 16))))
  (func (export "far_long") (param $d i32) (result i32) (local $x i32)
    (i32.store 1 offset=18446744073709551612 (i64.const 8) (i32.const 1))
    (local.set $x (i32.div_u (i32.const 100) (local.get $d)))
    (i32.store 1 offset=18446744073709551612 (i64.const 8) (i32.const 2))
    (i32.add (local.get $x) (i32.load 1 offset=18446744073709551612 (i64.const 8))))
  (func (export "grown") (param $d i32) (result i32) (local $x i32) (drop (memory.grow 2 (i32.const 1)))
    (i32.store 2 offset=0 (i32.const 65536) (i32.const 1))
    (local.set $x (i32.div_u (i32.const 100) (local.get $d)))
    (i32.store 2 offset=0 (i32.const 65536) (i32.const 2))
    (i32.add (local.get $x) (i32.load 2 offset=0 (i32.const 65536))))
  (func (export "peeked") (param $d i32) (result i32) (local $x i32)
    (i32.store 0 offset=0 (i32.const 64) (i32.const 1))
    (local.set $x (i32.add (i32.div_u (i32.const 100) (local.get $d)) (call_indirect $f (type $p) (i32.const 64) (i32.const 0))))
    (i32.store 0 offset=0 (i32.const 64) (i32.const 2))
    (i32.add (local.get $x) (i32.load 0 offset=0 (i32.const 64))))
)
