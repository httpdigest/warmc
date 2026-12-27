;; An array that reaches its access through a block's parameter, whose bounds
;; check goes where the parameter is one array on every way in that gives it
;; no null, and that array's length proves the index (opt.c gc_phi_root,
;; gc_len_covers_param).  Not where a loop makes the array anew each round and
;; hands it to the next: `prev` is then the array of the round before and
;; `cur` this one's, of another length, though one value in the program names
;; both.  An index tested against the one, or read from it, was read from the
;; other with no check, past its end.
;;
;; Of n rounds, each with a new array of its own number, k long in the first
;; and one shorter (down, two, merge, glob) or longer (up, rows, bound) in
;; each after it, x the index:
;;
;;   down   reads the round before's and then this one's
;;   up     this one's first
;;   rows   of the round before's as many as this one has
;;   bound  the round before's, x tested against this one's length
;;   two    the one of two rounds before, then of one before
;;   merge  as down, handed on through a merge with null, in round m
;;   glob   as down, the array one that a call left in a global
;;
;; No check (one compare the fewer, b.hs) where the array is made
;;
;;   above  ahead of the loop, and null in round m
;;   round  in each round, ahead of the merge with null
;;   arm    in one arm of the merge, its length known ahead of both
;;   inner  ahead of the loop in the loop that hands it on
;;
;; cases and cases_len merge it, and its length with it, over a switch of 60
;; cases of which every other does nothing: one block, as often the merge's
;; predecessor as it has such cases.
;;
;; many merges it over five switches of 240 cases in a row, many_len its length
;; with it over seven of 60: more ways through them all than a compiler can
;; follow, which gives up after GC_WAYS of them.
;;
;; Answers worked out by hand: a read is a digit in those of the first list,
;; and adds its 7 in the others, with what a case adds, 5 or k * k.
;;
;; shape: above \sb\.hs=1
;; shape: round \sb\.hs=1
;; shape: arm \sb\.hs=1
;; shape: inner \sb\.hs=1
;; shape: cases \sb\.hs=2
;; shape: cases_len \sb\.hs=1
;;
;; run: down 1 5 9 => i32:0
;; run: down 2 7 5 => i32:12
;; run: down 3 7 4 => i32:1223
;; run: down 3 7 5 => trap: out of bounds array access
;; run: down 2 7 6 => trap: out of bounds array access
;; run: up 3 5 4 => i32:2132
;; run: up 3 5 5 => trap: out of bounds array access
;; run: up 2 5 6 => trap: out of bounds array access
;; run: rows 1 5 => i32:0
;; run: rows 2 5 => trap: out of bounds array access
;; run: rows 2 0 => trap: out of bounds array access
;; run: bound 3 5 4 => i32:12
;; run: bound 3 5 5 => trap: out of bounds array access
;; run: bound 3 5 7 => i32:0
;; run: two 3 7 5 => i32:12
;; run: two 4 7 4 => i32:1223
;; run: two 4 7 5 => trap: out of bounds array access
;; run: merge 3 7 4 9 => i32:1223
;; run: merge 3 7 5 1 => i32:12
;; run: merge 3 7 5 9 => trap: out of bounds array access
;; run: glob 3 7 4 => i32:1223
;; run: glob 3 7 5 => trap: out of bounds array access
;; run: above 3 7 6 9 => i32:21
;; run: above 3 7 7 1 => i32:0
;; run: above 3 7 6 2 => trap: null reference
;; run: round 3 7 5 9 => i32:14
;; run: round 3 7 6 1 => i32:7
;; run: round 3 7 5 1 => trap: null reference
;; run: arm 3 7 5 9 => i32:14
;; run: arm 3 7 6 1 => i32:7
;; run: arm 3 7 5 0 => trap: null reference
;; run: inner 3 7 5 => i32:28
;; run: inner 2 7 7 => i32:0
;; run: cases 58 7 6 => i32:7
;; run: cases 1 7 6 => i32:12
;; run: cases 60 7 6 => trap: null reference
;; run: cases 60 7 7 => i32:-1
;; run: cases_len 0 7 6 => i32:7
;; run: cases_len 3 7 6 => i32:56
;; run: cases_len 60 7 6 => i32:-1
;; run: cases_len 0 7 7 => i32:-1
;; run: many 0 7 6 => i32:7
;; run: many 0 7 7 => i32:-1
;; run: many 235 7 6 => i32:7
;; run: many 236 7 0 => trap: null reference
;; run: many_len 53 7 6 => i32:7
;; run: many_len 53 7 7 => i32:-1
;; run: many_len 54 7 0 => i32:-1
(module
  (type $a (array (mut i32)))
  (global $g (mut (ref null $a)) (ref.null $a))

  (func $down (export "down") (param $n i32) (param $k i32) (param $x i32) (result i32)
    (local $prev (ref null $a)) (local $cur (ref null $a)) (local $i i32) (local $s i32)
    (loop $l
      (local.set $cur (array.new $a (i32.add (local.get $i) (i32.const 1)) (i32.sub (local.get $k) (local.get $i))))
      (if (i32.eqz (ref.is_null (local.get $prev))) (then
        (local.set $s (i32.add (i32.mul (local.get $s) (i32.const 10)) (array.get $a (local.get $prev) (local.get $x))))
        (local.set $s (i32.add (i32.mul (local.get $s) (i32.const 10)) (array.get $a (local.get $cur) (local.get $x))))))
      (local.set $prev (local.get $cur))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_u (local.get $i) (local.get $n))))
    (local.get $s))

  (func $up (export "up") (param $n i32) (param $k i32) (param $x i32) (result i32)
    (local $prev (ref null $a)) (local $cur (ref null $a)) (local $i i32) (local $s i32)
    (loop $l
      (local.set $cur (array.new $a (i32.add (local.get $i) (i32.const 1)) (i32.add (local.get $k) (local.get $i))))
      (if (i32.eqz (ref.is_null (local.get $prev))) (then
        (local.set $s (i32.add (i32.mul (local.get $s) (i32.const 10)) (array.get $a (local.get $cur) (local.get $x))))
        (local.set $s (i32.add (i32.mul (local.get $s) (i32.const 10)) (array.get $a (local.get $prev) (local.get $x))))))
      (local.set $prev (local.get $cur))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_u (local.get $i) (local.get $n))))
    (local.get $s))

  (func $rows (export "rows") (param $n i32) (param $k i32) (result i32)
    (local $prev (ref null $a)) (local $cur (ref null $a)) (local $i i32) (local $j i32) (local $s i32)
    (loop $l
      (local.set $cur (array.new $a (i32.add (local.get $i) (i32.const 1)) (i32.add (local.get $k) (local.get $i))))
      (if (i32.eqz (ref.is_null (local.get $prev))) (then
        (local.set $j (i32.const 0))
        (block $d (loop $k
          (br_if $d (i32.ge_u (local.get $j) (array.len (local.get $cur))))
          (local.set $s (i32.add (i32.mul (local.get $s) (i32.const 10)) (array.get $a (local.get $prev) (local.get $j))))
          (local.set $j (i32.add (local.get $j) (i32.const 1)))
          (br $k)))))
      (local.set $prev (local.get $cur))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_u (local.get $i) (local.get $n))))
    (local.get $s))

  (func $bound (export "bound") (param $n i32) (param $k i32) (param $x i32) (result i32)
    (local $prev (ref null $a)) (local $cur (ref null $a)) (local $i i32) (local $s i32)
    (loop $l
      (local.set $cur (array.new $a (i32.add (local.get $i) (i32.const 1)) (i32.add (local.get $k) (local.get $i))))
      (if (i32.eqz (ref.is_null (local.get $prev))) (then
        (if (i32.lt_u (local.get $x) (array.len (local.get $cur))) (then
          (local.set $s (i32.add (i32.mul (local.get $s) (i32.const 10)) (array.get $a (local.get $prev) (local.get $x))))))))
      (local.set $prev (local.get $cur))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_u (local.get $i) (local.get $n))))
    (local.get $s))

  (func $two (export "two") (param $n i32) (param $k i32) (param $x i32) (result i32)
    (local $p2 (ref null $a)) (local $p1 (ref null $a)) (local $cur (ref null $a)) (local $i i32) (local $s i32)
    (loop $l
      (local.set $cur (array.new $a (i32.add (local.get $i) (i32.const 1)) (i32.sub (local.get $k) (local.get $i))))
      (if (i32.eqz (ref.is_null (local.get $p2))) (then
        (local.set $s (i32.add (i32.mul (local.get $s) (i32.const 10)) (array.get $a (local.get $p2) (local.get $x))))
        (local.set $s (i32.add (i32.mul (local.get $s) (i32.const 10)) (array.get $a (local.get $p1) (local.get $x))))))
      (local.set $p2 (local.get $p1))
      (local.set $p1 (local.get $cur))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_u (local.get $i) (local.get $n))))
    (local.get $s))

  (func $merge (export "merge") (param $n i32) (param $k i32) (param $x i32) (param $m i32) (result i32)
    (local $prev (ref null $a)) (local $cur (ref null $a)) (local $i i32) (local $s i32)
    (loop $l
      (local.set $cur (array.new $a (i32.add (local.get $i) (i32.const 1)) (i32.sub (local.get $k) (local.get $i))))
      (if (i32.eqz (ref.is_null (local.get $prev))) (then
        (local.set $s (i32.add (i32.mul (local.get $s) (i32.const 10)) (array.get $a (local.get $prev) (local.get $x))))
        (local.set $s (i32.add (i32.mul (local.get $s) (i32.const 10)) (array.get $a (local.get $cur) (local.get $x))))))
      (local.set $prev (local.get $cur))
      (if (i32.eq (local.get $i) (local.get $m))
        (then (local.set $prev (ref.null $a)) (global.set $g (local.get $cur))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_u (local.get $i) (local.get $n))))
    (local.get $s))

  (func $glob (export "glob") (param $n i32) (param $k i32) (param $x i32) (result i32)
    (local $prev (ref null $a)) (local $cur (ref null $a)) (local $i i32) (local $s i32)
    (loop $l
      (call $next (i32.add (local.get $i) (i32.const 1)) (i32.sub (local.get $k) (local.get $i)))
      (local.set $cur (global.get $g))
      (if (i32.eqz (ref.is_null (local.get $prev))) (then
        (local.set $s (i32.add (i32.mul (local.get $s) (i32.const 10)) (array.get $a (local.get $prev) (local.get $x))))
        (local.set $s (i32.add (i32.mul (local.get $s) (i32.const 10)) (array.get $a (local.get $cur) (local.get $x))))))
      (local.set $prev (local.get $cur))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_u (local.get $i) (local.get $n))))
    (local.get $s))
  (func $next (param $v i32) (param $k i32)
    (global.set $g (array.new $a (local.get $v) (local.get $k))))

  (func $above (export "above") (param $n i32) (param $k i32) (param $x i32) (param $m i32) (result i32)
    (local $v (ref null $a)) (local $a (ref null $a)) (local $i i32) (local $s i32)
    (local.set $a (array.new $a (i32.const 7) (local.get $k)))
    (loop $l
      (local.set $v (local.get $a))
      (if (i32.eq (local.get $i) (local.get $m))
        (then (local.set $v (ref.null $a)) (global.set $g (local.get $a))))
      (if (i32.lt_u (local.get $x) (array.len (local.get $a))) (then
        (local.set $s (i32.add (local.get $s) (array.get $a (local.get $v) (local.get $x))))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_u (local.get $i) (local.get $n))))
    (local.get $s))

  (func $round (export "round") (param $n i32) (param $k i32) (param $x i32) (param $m i32) (result i32)
    (local $v (ref null $a)) (local $a (ref null $a)) (local $i i32) (local $s i32)
    (loop $l
      (local.set $a (array.new $a (i32.const 7) (i32.sub (local.get $k) (local.get $i))))
      (local.set $v (local.get $a))
      (if (i32.eq (local.get $i) (local.get $m))
        (then (local.set $v (ref.null $a)) (global.set $g (local.get $a))))
      (if (i32.lt_u (local.get $x) (array.len (local.get $a))) (then
        (local.set $s (i32.add (local.get $s) (array.get $a (local.get $v) (local.get $x))))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_u (local.get $i) (local.get $n))))
    (local.get $s))

  (func $arm (export "arm") (param $n i32) (param $k i32) (param $x i32) (param $m i32) (result i32)
    (local $v (ref null $a)) (local $w i32) (local $i i32) (local $s i32)
    (loop $l
      (local.set $w (i32.sub (local.get $k) (local.get $i)))
      (local.set $v (ref.null $a))
      (if (i32.ne (local.get $i) (local.get $m))
        (then (local.set $v (array.new $a (i32.const 7) (local.get $w))) (global.set $g (local.get $v))))
      (if (i32.lt_u (local.get $x) (local.get $w)) (then
        (local.set $s (i32.add (local.get $s) (array.get $a (local.get $v) (local.get $x))))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_u (local.get $i) (local.get $n))))
    (local.get $s))

  (func $inner (export "inner") (param $n i32) (param $k i32) (param $x i32) (result i32)
    (local $v (ref null $a)) (local $a (ref null $a)) (local $i i32) (local $j i32) (local $s i32)
    (loop $l
      (local.set $a (array.new $a (i32.const 7) (i32.sub (local.get $k) (local.get $i))))
      (local.set $v (ref.null $a))
      (local.set $j (i32.const 0))
      (loop $m
        (if (i32.eqz (ref.is_null (local.get $v))) (then
          (if (i32.lt_u (local.get $x) (array.len (local.get $a))) (then
            (local.set $s (i32.add (local.get $s) (array.get $a (local.get $v) (local.get $x))))))))
        (local.set $v (local.get $a))
        (local.set $j (i32.add (local.get $j) (i32.const 1)))
        (br_if $m (i32.lt_u (local.get $j) (i32.const 3))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_u (local.get $i) (local.get $n))))
    (local.get $s))

  (func $cases (export "cases") (param $p i32) (param $k i32) (param $x i32) (result i32)
    (local $v (ref null $a)) (local $a (ref null $a)) (local $s i32)
    (local.set $a (array.new $a (i32.const 7) (local.get $k)))
    (local.set $v (local.get $a))
    (block $j
      (block $none
        (block $six
          (block $five
            (br_table
              $j $five $j $six $j $five $j $six $j $five $j $six
              $j $five $j $six $j $five $j $six $j $five $j $six
              $j $five $j $six $j $five $j $six $j $five $j $six
              $j $five $j $six $j $five $j $six $j $five $j $six
              $j $five $j $six $j $five $j $six $j $five $j $six
              $none (local.get $p)))
          (local.set $s (i32.add (local.get $s) (i32.const 5)))
          (br $j))
        (local.set $s (i32.mul (local.get $k) (local.get $k)))
        (br $j))
      (local.set $v (ref.null $a)))
    (if (result i32) (i32.lt_u (local.get $x) (array.len (local.get $a)))
      (then (i32.add (local.get $s) (array.get $a (local.get $v) (local.get $x))))
      (else (i32.const -1))))

  (func $cases_len (export "cases_len") (param $p i32) (param $k i32) (param $x i32) (result i32)
    (local $v (ref null $a)) (local $w i32) (local $s i32)
    (call $next (i32.const 7) (local.get $k))
    (local.set $v (global.get $g))
    (local.set $w (array.len (local.get $v)))
    (block $j
      (block $none
        (block $six
          (block $five
            (br_table
              $j $five $j $six $j $five $j $six $j $five $j $six
              $j $five $j $six $j $five $j $six $j $five $j $six
              $j $five $j $six $j $five $j $six $j $five $j $six
              $j $five $j $six $j $five $j $six $j $five $j $six
              $j $five $j $six $j $five $j $six $j $five $j $six
              $none (local.get $p)))
          (local.set $s (i32.add (local.get $s) (i32.const 5)))
          (br $j))
        (local.set $s (i32.mul (local.get $k) (local.get $k)))
        (br $j))
      (local.set $v (ref.null $a))
      (local.set $w (i32.const 0)))
    (if (result i32) (i32.lt_u (local.get $x) (local.get $w))
      (then (i32.add (local.get $s) (array.get $a (local.get $v) (local.get $x))))
      (else (i32.const -1))))

  (func $many (export "many") (param $p i32) (param $k i32) (param $x i32) (result i32)
    (local $v (ref null $a)) (local $a (ref null $a))
    (call $next (i32.const 7) (local.get $k))
    (local.set $a (global.get $g))
    (local.set $v (local.get $a))
    (block (block (br_table
      1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1
      1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1
      1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1
      1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1
      1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1
      1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1
      0 (i32.add (local.get $p) (i32.const 0))))
      (local.set $v (ref.null $a)))
    (block (block (br_table
      1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1
      1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1
      1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1
      1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1
      1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1
      1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1
      0 (i32.add (local.get $p) (i32.const 1))))
      (local.set $v (ref.null $a)))
    (block (block (br_table
      1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1
      1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1
      1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1
      1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1
      1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1
      1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1
      0 (i32.add (local.get $p) (i32.const 2))))
      (local.set $v (ref.null $a)))
    (block (block (br_table
      1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1
      1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1
      1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1
      1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1
      1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1
      1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1
      0 (i32.add (local.get $p) (i32.const 3))))
      (local.set $v (ref.null $a)))
    (block (block (br_table
      1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1
      1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1
      1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1
      1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1
      1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1
      1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1
      0 (i32.add (local.get $p) (i32.const 4))))
      (local.set $v (ref.null $a)))
    (if (result i32) (i32.lt_u (local.get $x) (array.len (local.get $a)))
      (then (array.get $a (local.get $v) (local.get $x)))
      (else (i32.const -1))))

  (func $many_len (export "many_len") (param $p i32) (param $k i32) (param $x i32) (result i32)
    (local $v (ref null $a)) (local $w i32)
    (call $next (i32.const 7) (local.get $k))
    (local.set $v (global.get $g))
    (local.set $w (array.len (local.get $v)))
    (block (block (br_table
      1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1
      1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1
      0 (i32.add (local.get $p) (i32.const 0))))
      (local.set $v (ref.null $a)) (local.set $w (i32.const 0)))
    (block (block (br_table
      1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1
      1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1
      0 (i32.add (local.get $p) (i32.const 1))))
      (local.set $v (ref.null $a)) (local.set $w (i32.const 0)))
    (block (block (br_table
      1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1
      1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1
      0 (i32.add (local.get $p) (i32.const 2))))
      (local.set $v (ref.null $a)) (local.set $w (i32.const 0)))
    (block (block (br_table
      1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1
      1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1
      0 (i32.add (local.get $p) (i32.const 3))))
      (local.set $v (ref.null $a)) (local.set $w (i32.const 0)))
    (block (block (br_table
      1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1
      1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1
      0 (i32.add (local.get $p) (i32.const 4))))
      (local.set $v (ref.null $a)) (local.set $w (i32.const 0)))
    (block (block (br_table
      1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1
      1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1
      0 (i32.add (local.get $p) (i32.const 5))))
      (local.set $v (ref.null $a)) (local.set $w (i32.const 0)))
    (block (block (br_table
      1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1
      1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1
      0 (i32.add (local.get $p) (i32.const 6))))
      (local.set $v (ref.null $a)) (local.set $w (i32.const 0)))
    (if (result i32) (i32.lt_u (local.get $x) (local.get $w))
      (then (array.get $a (local.get $v) (local.get $x)))
      (else (i32.const -1))))
)
