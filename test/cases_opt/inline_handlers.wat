;; Functions with a call that can raise and a branch right behind it,
;; inlined where a handler stands (inline.c split_at_raising_sites).  Each
;; such call has to end a block of its own, which goes on past the call and
;; to the handler: behind a call that shared its block with the branch, the
;; handler was one more way of the branch.
;;
;;   table   a br_table on what the call returned: its default is the last
;;           way there is, which was the handler
;;   masked  a br_table on an index known to be one of the cases ahead of the
;;           call: made a tree of compares, which left the last way out
;;   branch  a br_if on what the call returned
;;   pair    one compare of (a, b) and (c, d), put at the end of the block,
;;           behind the call
;;   ends    a call nothing runs on from, and a throw behind another
;;   behind  a call with more behind it in a block that goes on in one way
;;
;; $may throws p where that is 1000 or more and returns it otherwise.  It is
;; called through a table, at an index read from memory, so that no level
;; knows; the handler hands back what was thrown.
;;
;; stats -O2: inl_spliced=6
;;
;; run: table 0 => i32:10
;; run: table 1 => i32:20
;; run: table 2 => i32:40
;; run: table 3 => i32:40
;; run: table 4 => i32:40
;; run: table -1 => i32:40
;; run: table 1000 => i32:1000
;; run: masked 0 => i32:10
;; run: masked 5 => i32:20
;; run: masked 2 => i32:30
;; run: masked 7 => i32:40
;; run: masked 1000 => i32:1000
;; run: masked 1003 => i32:1003
;; run: branch 0 => i32:7
;; run: branch 5 => i32:15
;; run: branch 1000 => i32:1000
;; run: pair 2 4294967301 8589934597 => i32:1
;; run: pair 2 8589934597 4294967301 => i32:0
;; run: pair 2 4294967301 4294967301 => i32:0
;; run: pair 2 8589934596 4294967301 => i32:1
;; run: pair 1000 4294967301 8589934597 => i32:1000
;; run: ends 1 => trap: unreachable
;; run: ends 0 => i32:5
;; run: ends 1000 => i32:1000
;; run: behind 5 => i32:6
;; run: behind 1000 => i32:1000
(module
  (type $t (func (param i32) (result i32)))
  (tag $e (param i32))
  (table $tab 2 2 funcref)
  (elem (i32.const 0) func $may $other)
  (memory 1)
  (global $g (mut i32) (i32.const 0))
  (func $may (type $t)
    (if (i32.ge_s (local.get 0) (i32.const 1000)) (then (throw $e (local.get 0))))
    (local.get 0))
  (func $other (type $t) (global.set $g (local.get 0)) (i32.const 2))

  (func $table (param $p i32) (result i32)
    (block $d (block $b (block $a
      (br_table $a $b $d $d
        (call_indirect $tab (type $t) (local.get $p) (i32.load (i32.const 40)))))
      (return (i32.const 10)))
      (return (i32.const 20)))
    (i32.const 40))
  (func $masked (param $p i32) (result i32) (local $m i32)
    (local.set $m (i32.and (local.get $p) (i32.const 3)))
    (drop (call_indirect $tab (type $t) (local.get $p) (i32.load (i32.const 40))))
    (block $d (block $c (block $b (block $a
      (br_table $a $b $c $d (local.get $m)))
      (global.set $g (i32.const 1))
      (return (i32.const 10)))
      (global.set $g (i32.const 2))
      (return (i32.const 20)))
      (global.set $g (i32.const 3))
      (return (i32.const 30)))
    (i32.const 40))
  (func $branch (param $p i32) (result i32)
    (if (call_indirect $tab (type $t) (local.get $p) (i32.load (i32.const 40)))
      (then (global.set $g (i32.const 4)) (return (i32.const 15))))
    (global.set $g (i32.const 5))
    (i32.const 7))
  ;; whether the firsts are equal, tested ahead of the call
  (func $pair (param $p i32) (param $k i64) (param $l i64) (result i32)
    (local $c i32) (local $a i32) (local $b i32) (local $x i32) (local $y i32)
    (local.set $a (i32.wrap_i64 (local.get $k)))
    (local.set $x (i32.wrap_i64 (i64.shr_u (local.get $k) (i64.const 32))))
    (local.set $b (i32.wrap_i64 (local.get $l)))
    (local.set $y (i32.wrap_i64 (i64.shr_u (local.get $l) (i64.const 32))))
    (local.set $c (i32.eq (local.get $a) (local.get $b)))
    (drop (call_indirect $tab (type $t) (local.get $p) (i32.load (i32.const 40))))
    (block $no
      (block $yes
        (if (local.get $c)
          (then (br_if $yes (i32.lt_u (local.get $x) (local.get $y))) (br $no))
          (else (br_if $yes (i32.lt_u (local.get $a) (local.get $b))) (br $no))))
      (global.set $g (i32.const 6))
      (return (i32.const 1)))
    (global.set $g (i32.const 7))
    (i32.const 0))
  (func $ends (param $p i32) (result i32)
    (if (local.get $p)
      (then
        (drop (call_indirect $tab (type $t) (local.get $p) (i32.load (i32.const 40))))
        (unreachable)))
    (throw $e (i32.add (i32.const 5)
      (call_indirect $tab (type $t) (local.get $p) (i32.load (i32.const 40))))))
  (func $behind (param $p i32) (result i32) (local $r i32)
    (local.set $r (call_indirect $tab (type $t) (local.get $p) (i32.load (i32.const 40))))
    (global.set $g (local.get $r))
    (i32.add (local.get $r) (i32.const 1)))
  (func (export "table") (param $p i32) (result i32)
    (block $h (result i32)
      (try_table (catch $e $h) (return (call $table (local.get $p))))
      (unreachable)))
  (func (export "masked") (param $p i32) (result i32)
    (block $h (result i32)
      (try_table (catch $e $h) (return (call $masked (local.get $p))))
      (unreachable)))
  (func (export "branch") (param $p i32) (result i32)
    (block $h (result i32)
      (try_table (catch $e $h) (return (call $branch (local.get $p))))
      (unreachable)))
  (func (export "pair") (param $p i32) (param $k i64) (param $l i64) (result i32)
    (block $h (result i32)
      (try_table (catch $e $h) (return (call $pair (local.get $p) (local.get $k) (local.get $l))))
      (unreachable)))
  (func (export "ends") (param $p i32) (result i32)
    (block $h (result i32)
      (try_table (catch $e $h) (return (call $ends (local.get $p))))
      (unreachable)))
  (func (export "behind") (param $p i32) (result i32)
    (block $h (result i32)
      (try_table (catch $e $h) (return (call $behind (local.get $p))))
      (unreachable)))
)
