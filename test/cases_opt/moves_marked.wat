;; References moved while the collector marks (rt.c gc_mark_copied), by loops
;; made one array.copy (opt.c vectorize_one) and by array.copy itself.  A copy
;; takes them as they lie there, unlike a load, which shows the collector what
;; it reads and has it say where that lies by now.  An array made during a
;; mark counts as alive without being looked through, so what goes into one
;; out of an array the collector has yet to come to, and which holds nothing
;; when it does, is found by nobody but the copy.  Without it the boxes are
;; free for the next to be made there; and one the collector has moved is
;; looked for where it was, once nobody knows where to any more.
;;
;; The settings of the flags lines have the collector asleep for a millisecond
;; into each of some hundred marks, and move all there is after each.
;;
;;   handed      n boxes go from array to new array, the one before emptied,
;;               for so many rounds
;;   down        the same from the last to the first
;;   by_itself   the same by array.copy and array.fill
;;   in_place    out of a new array into a part of an old one and back, among
;;               nulls and small numbers, which are no objects
;;   many        as handed, of so many that moving them takes a while, during
;;               which they are copied too: one that has yet to be moved then
;;               is not said to have been
;;   counted     the boxes of many count the rounds: a copy that is made while
;;               they are moved leaves it to the load after it to have a box
;;               moved, or what is written to the box is lost
;;   tables      the same by table.copy, one box after the other, out of the
;;               end of a large table into a small one, and back.  All tables
;;               are looked through, the small one first: what gets into it
;;               behind the collector's back, and is no longer where the
;;               collector then comes, is found by nobody but the copy
;;
;; stats -O2: ref_moves=8
;; flags: WARMC_GC_MARK_STALL=1000 WARMC_GC_MIN_KB=64 -O2
;; flags: WARMC_GC_MARK_STALL=1000 WARMC_GC_MIN_KB=64 WARMC_GC_RELOCATE_ALL=1 -O2
;; flags: WARMC_GC_MARK_STALL=1000 WARMC_GC_MIN_KB=64 WARMC_GC_RELOCATE_ALL=1 WARMC_GC_VERIFY=1 -O2
;;
;; run: handed 40 20000 => i64:780
;; run: down 40 20000 => i64:780
;; run: by_itself 40 20000 => i64:780
;; run: in_place 40 20000 => i64:780
;; run: many 20000 300 => i64:199990000
;; run: counted 20000 300 => i64:6000000
;; run: tables 40 20000 => i64:780
(module
  (type $box (struct (field i32)))
  (type $refs (array (mut (ref null $box))))
  (type $any (array (mut anyref)))
  (type $count (struct (field (mut i32))))
  (type $counts (array (mut (ref null $count))))
  (global $junk (mut (ref null $refs)) (ref.null $refs))
  (table $few 0 (ref null $box))
  (table $large 0 (ref null $box))
  ;; n boxes, 0 to n - 1
  (func $new (param $n i32) (result (ref $refs)) (local $a (ref $refs)) (local $i i32)
    (local.set $a (array.new_default $refs (local.get $n)))
    (loop $l
      (array.set $refs (local.get $a) (local.get $i) (struct.new $box (local.get $i)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.get $a))
  ;; their sum, where each is in its place
  (func $sum (param $a (ref $refs)) (result i64) (local $i i32) (local $s i64)
    (loop $l
      (if (i32.ne (local.get $i) (struct.get $box 0 (array.get $refs (local.get $a) (local.get $i)))) (then (return (i64.const -1))))
      (local.set $s (i64.add (local.get $s) (i64.extend_i32_u (local.get $i))))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (array.len (local.get $a)))))
    (local.get $s))
  (func $handed (param $n i32) (param $rounds i32) (result i64) (local $a (ref $refs)) (local $b (ref $refs)) (local $i i32)
    (local.set $a (call $new (local.get $n)))
    (loop $o
      (local.set $b (array.new_default $refs (local.get $n)))
      (local.set $i (i32.const 0))
      (block $x (loop $l
        (br_if $x (i32.ge_s (local.get $i) (local.get $n)))
        (array.set $refs (local.get $b) (local.get $i) (array.get $refs (local.get $a) (local.get $i)))
        (local.set $i (i32.add (local.get $i) (i32.const 1)))
        (br $l)))
      (local.set $i (i32.const 0))
      (block $x (loop $l
        (br_if $x (i32.ge_s (local.get $i) (local.get $n)))
        (array.set $refs (local.get $a) (local.get $i) (ref.null $box))
        (local.set $i (i32.add (local.get $i) (i32.const 1)))
        (br $l)))
      (local.set $a (local.get $b))
      (global.set $junk (array.new_default $refs (i32.const 60)))
      (br_if $o (local.tee $rounds (i32.sub (local.get $rounds) (i32.const 1)))))
    (call $sum (local.get $a)))
  (func (export "handed") (param $n i32) (param $rounds i32) (result i64)
    (call $handed (local.get $n) (local.get $rounds)))
  (func (export "many") (param $n i32) (param $rounds i32) (result i64)
    (call $handed (local.get $n) (local.get $rounds)))
  (func (export "down") (param $n i32) (param $rounds i32) (result i64) (local $a (ref $refs)) (local $b (ref $refs)) (local $i i32)
    (local.set $a (call $new (local.get $n)))
    (loop $o
      (local.set $b (array.new_default $refs (local.get $n)))
      (local.set $i (i32.sub (local.get $n) (i32.const 1)))
      (block $x (loop $l
        (br_if $x (i32.lt_s (local.get $i) (i32.const 0)))
        (array.set $refs (local.get $b) (local.get $i) (array.get $refs (local.get $a) (local.get $i)))
        (local.set $i (i32.sub (local.get $i) (i32.const 1)))
        (br $l)))
      (local.set $i (i32.sub (local.get $n) (i32.const 1)))
      (block $x (loop $l
        (br_if $x (i32.lt_s (local.get $i) (i32.const 0)))
        (array.set $refs (local.get $a) (local.get $i) (ref.null $box))
        (local.set $i (i32.sub (local.get $i) (i32.const 1)))
        (br $l)))
      (local.set $a (local.get $b))
      (global.set $junk (array.new_default $refs (i32.const 60)))
      (br_if $o (local.tee $rounds (i32.sub (local.get $rounds) (i32.const 1)))))
    (call $sum (local.get $a)))
  (func (export "by_itself") (param $n i32) (param $rounds i32) (result i64) (local $a (ref $refs)) (local $b (ref $refs))
    (local.set $a (call $new (local.get $n)))
    (loop $o
      (local.set $b (array.new_default $refs (local.get $n)))
      (array.copy $refs $refs (local.get $b) (i32.const 0) (local.get $a) (i32.const 0) (local.get $n))
      (array.fill $refs (local.get $a) (i32.const 0) (ref.null $box) (local.get $n))
      (local.set $a (local.get $b))
      (global.set $junk (array.new_default $refs (i32.const 60)))
      (br_if $o (local.tee $rounds (i32.sub (local.get $rounds) (i32.const 1)))))
    (call $sum (local.get $a)))
  (func (export "counted") (param $n i32) (param $rounds i32) (result i64) (local $a (ref $counts)) (local $b (ref $counts)) (local $c (ref null $count)) (local $i i32) (local $s i64)
    (local.set $a (array.new_default $counts (local.get $n)))
    (loop $l
      (array.set $counts (local.get $a) (local.get $i) (struct.new $count (i32.const 0)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (loop $o
      (local.set $b (array.new_default $counts (local.get $n)))
      (array.copy $counts $counts (local.get $b) (i32.const 0) (local.get $a) (i32.const 0) (local.get $n))
      (array.fill $counts (local.get $a) (i32.const 0) (ref.null $count) (local.get $n))
      (local.set $a (local.get $b))
      (local.set $i (i32.const 0))
      (loop $l
        (struct.set $count 0 (local.tee $c (array.get $counts (local.get $a) (local.get $i))) (i32.add (struct.get $count 0 (local.get $c)) (i32.const 1)))
        (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
      (br_if $o (local.tee $rounds (i32.sub (local.get $rounds) (i32.const 1)))))
    (local.set $i (i32.const 0))
    (loop $l
      (local.set $s (i64.add (local.get $s) (i64.extend_i32_u (struct.get $count 0 (array.get $counts (local.get $a) (local.get $i))))))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.get $s))
  (func (export "tables") (param $n i32) (param $rounds i32) (result i64) (local $a (ref $refs)) (local $i i32) (local $end i32)
    (local.set $end (table.grow $large (ref.null $box) (i32.const 1000000)))
    (drop (table.grow $large (ref.null $box) (local.get $n)))
    (drop (table.grow $few (ref.null $box) (local.get $n)))
    (local.set $end (i32.add (local.get $end) (i32.const 1000000)))
    (local.set $a (call $new (local.get $n)))
    (loop $l
      (table.set $large (i32.add (local.get $end) (local.get $i)) (array.get $refs (local.get $a) (local.get $i)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.set $a (array.new_default $refs (local.get $n)))
    (loop $o
      (local.set $i (i32.const 0))
      (loop $l
        (table.copy $few $large (local.get $i) (i32.add (local.get $end) (local.get $i)) (i32.const 1))
        (table.set $large (i32.add (local.get $end) (local.get $i)) (ref.null $box))
        (global.set $junk (array.new_default $refs (i32.const 60)))
        (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
      (local.set $i (i32.const 0))
      (loop $l
        (table.copy $large $few (i32.add (local.get $end) (local.get $i)) (local.get $i) (i32.const 1))
        (table.set $few (local.get $i) (ref.null $box))
        (global.set $junk (array.new_default $refs (i32.const 60)))
        (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
      (br_if $o (local.tee $rounds (i32.sub (local.get $rounds) (i32.const 1)))))
    (local.set $i (i32.const 0))
    (loop $l
      (array.set $refs (local.get $a) (local.get $i) (table.get $large (i32.add (local.get $end) (local.get $i))))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (call $sum (local.get $a)))
  (func (export "in_place") (param $n i32) (param $rounds i32) (result i64)
    (local $a (ref $any)) (local $b (ref $any)) (local $c (ref $refs)) (local $i i32)
    ;; in a: a null, a number, a box, a number ..., from place 10 on
    (local.set $a (array.new_default $any (i32.add (i32.mul (local.get $n) (i32.const 2)) (i32.const 20))))
    (local.set $c (call $new (local.get $n)))
    (loop $l
      (array.set $any (local.get $a) (i32.add (i32.mul (local.get $i) (i32.const 2)) (i32.const 11)) (ref.i31 (i32.sub (i32.const 7) (local.get $i))))
      (array.set $any (local.get $a) (i32.add (i32.mul (local.get $i) (i32.const 2)) (i32.const 12)) (array.get $refs (local.get $c) (local.get $i)))
      (array.set $refs (local.get $c) (local.get $i) (ref.null $box))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (loop $o
      (local.set $b (array.new_default $any (i32.add (i32.mul (local.get $n) (i32.const 2)) (i32.const 3))))
      (array.copy $any $any (local.get $b) (i32.const 1) (local.get $a) (i32.const 10) (i32.add (i32.mul (local.get $n) (i32.const 2)) (i32.const 1)))
      (array.fill $any (local.get $a) (i32.const 0) (ref.null any) (i32.add (i32.mul (local.get $n) (i32.const 2)) (i32.const 20)))
      (global.set $junk (array.new_default $refs (i32.const 60)))
      (array.copy $any $any (local.get $a) (i32.const 10) (local.get $b) (i32.const 1) (i32.add (i32.mul (local.get $n) (i32.const 2)) (i32.const 1)))
      (array.fill $any (local.get $b) (i32.const 0) (ref.null any) (i32.add (i32.mul (local.get $n) (i32.const 2)) (i32.const 3)))
      (br_if $o (local.tee $rounds (i32.sub (local.get $rounds) (i32.const 1)))))
    (local.set $c (array.new_default $refs (local.get $n)))
    (local.set $i (i32.const 0))
    (loop $l
      (if (i32.ne (i31.get_s (ref.cast (ref i31) (array.get $any (local.get $a) (i32.add (i32.mul (local.get $i) (i32.const 2)) (i32.const 11)))))
                  (i32.sub (i32.const 7) (local.get $i))) (then (return (i64.const -2))))
      (array.set $refs (local.get $c) (local.get $i)
        (ref.cast (ref null $box) (array.get $any (local.get $a) (i32.add (i32.mul (local.get $i) (i32.const 2)) (i32.const 12)))))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (call $sum (local.get $c)))
)
