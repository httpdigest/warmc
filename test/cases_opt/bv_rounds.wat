;; Nests whose outer loop is copied behind tests that a loop which is right
;; fails (opt.c bv_loop's rare): they ask for the greatest and the least index
;; of every access, and some rounds alone come to that one, by a test of the
;; counter -- the next element where there is one, the one before where i > 0
;; -- or the loop leaves by a test of its own where there is no more.  Over the
;; whole of an array the original runs, each time, and the loop inside it has a
;; copy without checks as the one inside the copy has: three loops copied of
;; each such function, next to own_next -- and of next_top a fourth, its loop
;; for m <= 0, with none inside.  Two of each of the others, whose
;; original runs where it traps and is left as it is: every round asks for as
;; much, or what passes the access by is no test of the counter.  Called with
;; the length of a, n, the length of d, m and k; wasmtime answered.
;; stats -O2 -fno-inline: bce_versioned=40
;; run: next 9 9 20 20 4 => i32:13065
;; run: next 12 9 20 19 0 => i32:11841
;; run: next 9 9 20 21 4 => trap: out of bounds array access
;; run: next 9 10 20 5 11 => trap: out of bounds array access
;; run: next 1 1 17 17 1 => i32:1006
;; run: next 9 9 0 0 3 => i32:555
;; run: next_top 9 9 20 20 4 => i32:13065
;; run: next_top 12 9 20 19 0 => i32:11841
;; run: next_top 9 9 20 21 4 => trap: out of bounds array access
;; run: next_top 9 10 20 5 11 => trap: out of bounds array access
;; run: next_top 1 1 17 17 1 => i32:1006
;; run: next_top 9 9 0 0 3 => i32:555
;; run: prev 9 9 20 20 4 => i32:13009
;; run: prev 12 9 20 19 0 => i32:11785
;; run: prev 9 9 20 21 4 => trap: out of bounds array access
;; run: prev 9 10 20 5 11 => trap: out of bounds array access
;; run: prev 1 1 17 17 1 => i32:1006
;; run: prev 9 9 0 0 3 => i32:499
;; run: value 9 9 20 20 4 => i32:13009
;; run: value 12 9 20 19 0 => i32:11785
;; run: value 9 9 20 21 4 => trap: out of bounds array access
;; run: value 9 10 20 5 11 => trap: out of bounds array access
;; run: value 1 1 17 17 1 => i32:1006
;; run: value 9 9 0 0 3 => i32:499
;; run: both 9 9 20 20 4 => i32:13065
;; run: both 12 9 20 19 0 => i32:11565
;; run: both 9 9 20 21 4 => trap: out of bounds array access
;; run: both 9 10 20 5 11 => trap: out of bounds array access
;; run: both 1 1 17 17 1 => i32:1006
;; run: both 9 9 0 0 3 => i32:555
;; run: either 9 9 20 20 4 => i32:13065
;; run: either 12 9 20 19 0 => i32:11565
;; run: either 9 9 20 21 4 => trap: out of bounds array access
;; run: either 9 10 20 5 11 => trap: out of bounds array access
;; run: either 1 1 17 17 1 => i32:1006
;; run: either 9 9 0 0 3 => i32:555
;; run: apart 9 9 20 20 4 => i32:13014
;; run: apart 12 9 20 19 0 => i32:11844
;; run: apart 9 9 20 21 4 => trap: out of bounds array access
;; run: apart 9 10 20 5 11 => trap: out of bounds array access
;; run: apart 1 1 17 17 1 => i32:1006
;; run: apart 9 9 0 0 3 => i32:528
;; run: leaves 9 9 20 20 4 => i32:11675
;; run: leaves 12 9 20 19 0 => i32:11907
;; run: leaves 9 9 20 21 4 => trap: out of bounds array access
;; run: leaves 9 10 20 5 11 => i32:1235
;; run: leaves 1 1 17 17 1 => i32:3
;; run: leaves 9 9 0 0 3 => i32:555
;; run: own_next 9 9 20 20 4 => i32:13065
;; run: own_next 12 9 20 19 0 => i32:11841
;; run: own_next 9 9 20 21 4 => trap: out of bounds array access
;; run: own_next 9 10 20 5 11 => trap: unreachable executed
;; run: own_next 1 1 17 17 1 => i32:1006
;; run: own_next 9 9 0 0 3 => i32:555
;; run: plain 9 9 20 20 4 => i32:12789
;; run: plain 12 9 20 19 0 => i32:11565
;; run: plain 9 9 20 21 4 => trap: out of bounds array access
;; run: plain 9 10 20 5 11 => trap: out of bounds array access
;; run: plain 1 1 17 17 1 => i32:1006
;; run: plain 9 9 0 0 3 => i32:279
;; run: own 9 9 20 20 4 => i32:12789
;; run: own 12 9 20 19 0 => i32:11565
;; run: own 9 9 20 21 4 => trap: out of bounds array access
;; run: own 9 10 20 5 11 => trap: unreachable executed
;; run: own 1 1 17 17 1 => i32:1006
;; run: own 9 9 0 0 3 => i32:279
;; run: by_data 9 9 20 20 4 => trap: out of bounds array access
;; run: by_data 12 9 20 19 0 => i32:11755
;; run: by_data 9 9 20 21 4 => trap: out of bounds array access
;; run: by_data 9 10 20 5 11 => trap: out of bounds array access
;; run: by_data 1 1 17 17 1 => trap: out of bounds array access
;; run: by_data 9 9 0 0 3 => trap: out of bounds array access
;; run: by_data_top 9 9 20 20 4 => trap: out of bounds array access
;; run: by_data_top 12 9 20 19 0 => i32:11755
;; run: by_data_top 9 9 20 21 4 => trap: out of bounds array access
;; run: by_data_top 9 10 20 5 11 => trap: out of bounds array access
;; run: by_data_top 1 1 17 17 1 => trap: out of bounds array access
;; run: by_data_top 9 9 0 0 3 => trap: out of bounds array access
;; run: no_more 9 9 20 20 4 => i32:12789
;; run: no_more 12 9 20 19 0 => i32:11565
;; run: no_more 9 9 20 21 4 => trap: out of bounds array access
;; run: no_more 9 10 20 5 11 => trap: out of bounds array access
;; run: no_more 1 1 17 17 1 => i32:1006
;; run: no_more 9 9 0 0 3 => i32:279
;; run: way_out 9 9 20 20 4 => i32:5614
;; run: way_out 12 9 20 19 0 => i32:0
;; run: way_out 9 9 20 21 4 => trap: out of bounds array access
;; run: way_out 9 10 20 5 11 => trap: out of bounds array access
;; run: way_out 1 1 17 17 1 => i32:1006
;; run: way_out 9 9 0 0 3 => i32:30
(module
  (type $i (array (mut i32)))
  (global $last (mut i32) (i32.const 0))
  (func $told (param $x i32) (global.set $last (local.get $x)))
  (func $mk (param $n i32) (result (ref $i)) (local $a (ref $i)) (local $i i32)
    (local.set $a (array.new_default $i (local.get $n)))
    (block $x (loop $l
      (br_if $x (i32.ge_u (local.get $i) (local.get $n)))
      (array.set $i (local.get $a) (local.get $i) (i32.add (i32.mul (local.get $i) (i32.const 7)) (i32.const 3)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (local.get $a))

  ;; next: a[i + 1] where i + 1 < n
  (func $next (param $a (ref null $i)) (param $d (ref null $i)) (param $n i32) (param $m i32) (param $k i32) (result i32)
    (local $s i32) (local $c i32) (local $i i32) (local $j i32) (local $x i32)
    (block $out (loop $l
      (local.set $c (local.get $i))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (local.set $x (array.get $i (local.get $a) (local.get $c))) (local.set $s (i32.add (local.get $s) (local.get $x)))
      (if (i32.lt_s (i32.add (local.get $c) (i32.const 1)) (local.get $n))
        (then (local.set $s (i32.add (local.get $s) (array.get $i (local.get $a) (i32.add (local.get $c) (i32.const 1)))))))
      (local.set $j (i32.const 0))
      (block $e (loop $in
        (br_if $e (i32.ge_s (local.get $j) (local.get $m)))
        (local.set $s (i32.add (local.get $s) (array.get $i (local.get $d) (local.get $j))))
        (local.set $j (i32.add (local.get $j) (i32.const 1)))
        (br $in)))
      (br_if $l (i32.ne (local.get $c) (i32.sub (local.get $n) (i32.const 1))))))
    (local.get $s))
  (func (export "next") (param $la i32) (param $n i32) (param $ld i32) (param $m i32) (param $k i32) (result i32)
    (call $next (call $mk (local.get $la)) (call $mk (local.get $ld)) (local.get $n) (local.get $m) (local.get $k)))

  ;; next_top: the same, while (i < n)
  (func $next_top (param $a (ref null $i)) (param $d (ref null $i)) (param $n i32) (param $m i32) (param $k i32) (result i32)
    (local $s i32) (local $c i32) (local $i i32) (local $j i32) (local $x i32)
    (block $out (loop $l
      (br_if $out (i32.ge_s (local.get $c) (local.get $n)))
      (local.set $x (array.get $i (local.get $a) (local.get $c))) (local.set $s (i32.add (local.get $s) (local.get $x)))
      (if (i32.lt_s (i32.add (local.get $c) (i32.const 1)) (local.get $n))
        (then (local.set $s (i32.add (local.get $s) (array.get $i (local.get $a) (i32.add (local.get $c) (i32.const 1)))))))
      (local.set $j (i32.const 0))
      (block $e (loop $in
        (br_if $e (i32.ge_s (local.get $j) (local.get $m)))
        (local.set $s (i32.add (local.get $s) (array.get $i (local.get $d) (local.get $j))))
        (local.set $j (i32.add (local.get $j) (i32.const 1)))
        (br $in)))
      (local.set $c (i32.add (local.get $c) (i32.const 1)))
      (br $l)))
    (local.get $s))
  (func (export "next_top") (param $la i32) (param $n i32) (param $ld i32) (param $m i32) (param $k i32) (result i32)
    (call $next_top (call $mk (local.get $la)) (call $mk (local.get $ld)) (local.get $n) (local.get $m) (local.get $k)))

  ;; prev: a[i - 1] where i > 0, stepping down
  (func $prev (param $a (ref null $i)) (param $d (ref null $i)) (param $n i32) (param $m i32) (param $k i32) (result i32)
    (local $s i32) (local $c i32) (local $i i32) (local $j i32) (local $x i32)
    (block $out (local.set $c (i32.sub (local.get $n) (i32.const 1)))
    (loop $l
      (if (i32.gt_s (local.get $c) (i32.const 0))
        (then (local.set $s (i32.add (local.get $s) (array.get $i (local.get $a) (i32.sub (local.get $c) (i32.const 1)))))))
      (local.set $x (array.get $i (local.get $a) (local.get $c))) (local.set $s (i32.add (local.get $s) (local.get $x)))
      (local.set $j (i32.const 0))
      (block $e (loop $in
        (br_if $e (i32.ge_s (local.get $j) (local.get $m)))
        (local.set $s (i32.add (local.get $s) (array.get $i (local.get $d) (local.get $j))))
        (local.set $j (i32.add (local.get $j) (i32.const 1)))
        (br $in)))
      (local.set $c (i32.sub (local.get $c) (i32.const 1)))
      (br_if $l (i32.ne (local.get $c) (i32.const -1)))))
    (local.get $s))
  (func (export "prev") (param $la i32) (param $n i32) (param $ld i32) (param $m i32) (param $k i32) (result i32)
    (call $prev (call $mk (local.get $la)) (call $mk (local.get $ld)) (local.get $n) (local.get $m) (local.get $k)))

  ;; value: where i is not 0, by its value
  (func $value (param $a (ref null $i)) (param $d (ref null $i)) (param $n i32) (param $m i32) (param $k i32) (result i32)
    (local $s i32) (local $c i32) (local $i i32) (local $j i32) (local $x i32)
    (block $out (local.set $c (i32.sub (local.get $n) (i32.const 1)))
    (loop $l
      (if (local.get $c)
        (then (local.set $s (i32.add (local.get $s) (array.get $i (local.get $a) (i32.sub (local.get $c) (i32.const 1)))))))
      (local.set $x (array.get $i (local.get $a) (local.get $c))) (local.set $s (i32.add (local.get $s) (local.get $x)))
      (local.set $j (i32.const 0))
      (block $e (loop $in
        (br_if $e (i32.ge_s (local.get $j) (local.get $m)))
        (local.set $s (i32.add (local.get $s) (array.get $i (local.get $d) (local.get $j))))
        (local.set $j (i32.add (local.get $j) (i32.const 1)))
        (br $in)))
      (local.set $c (i32.sub (local.get $c) (i32.const 1)))
      (br_if $l (i32.ne (local.get $c) (i32.const -1)))))
    (local.get $s))
  (func (export "value") (param $la i32) (param $n i32) (param $ld i32) (param $m i32) (param $k i32) (result i32)
    (call $value (call $mk (local.get $la)) (call $mk (local.get $ld)) (local.get $n) (local.get $m) (local.get $k)))

  ;; both: a[i + 1] where i + 1 < n and k is not 0, one test
  (func $both (param $a (ref null $i)) (param $d (ref null $i)) (param $n i32) (param $m i32) (param $k i32) (result i32)
    (local $s i32) (local $c i32) (local $i i32) (local $j i32) (local $x i32)
    (block $out (loop $l
      (local.set $c (local.get $i))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (local.set $x (array.get $i (local.get $a) (local.get $c))) (local.set $s (i32.add (local.get $s) (local.get $x)))
      (if (i32.and (i32.lt_s (i32.add (local.get $c) (i32.const 1)) (local.get $n)) (i32.ne (local.get $k) (i32.const 0)))
        (then (local.set $s (i32.add (local.get $s) (array.get $i (local.get $a) (i32.add (local.get $c) (i32.const 1)))))))
      (local.set $j (i32.const 0))
      (block $e (loop $in
        (br_if $e (i32.ge_s (local.get $j) (local.get $m)))
        (local.set $s (i32.add (local.get $s) (array.get $i (local.get $d) (local.get $j))))
        (local.set $j (i32.add (local.get $j) (i32.const 1)))
        (br $in)))
      (br_if $l (i32.ne (local.get $c) (i32.sub (local.get $n) (i32.const 1))))))
    (local.get $s))
  (func (export "both") (param $la i32) (param $n i32) (param $ld i32) (param $m i32) (param $k i32) (result i32)
    (call $both (call $mk (local.get $la)) (call $mk (local.get $ld)) (local.get $n) (local.get $m) (local.get $k)))

  ;; either: a[i + 1] but where i + 1 >= n or k is 0, one test
  (func $either (param $a (ref null $i)) (param $d (ref null $i)) (param $n i32) (param $m i32) (param $k i32) (result i32)
    (local $s i32) (local $c i32) (local $i i32) (local $j i32) (local $x i32)
    (block $out (loop $l
      (local.set $c (local.get $i))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (local.set $x (array.get $i (local.get $a) (local.get $c))) (local.set $s (i32.add (local.get $s) (local.get $x)))
      (if (i32.or (i32.ge_s (i32.add (local.get $c) (i32.const 1)) (local.get $n)) (i32.eqz (local.get $k))) (then) (else (local.set $s (i32.add (local.get $s) (array.get $i (local.get $a) (i32.add (local.get $c) (i32.const 1)))))))
      (local.set $j (i32.const 0))
      (block $e (loop $in
        (br_if $e (i32.ge_s (local.get $j) (local.get $m)))
        (local.set $s (i32.add (local.get $s) (array.get $i (local.get $d) (local.get $j))))
        (local.set $j (i32.add (local.get $j) (i32.const 1)))
        (br $in)))
      (br_if $l (i32.ne (local.get $c) (i32.sub (local.get $n) (i32.const 1))))))
    (local.get $s))
  (func (export "either") (param $la i32) (param $n i32) (param $ld i32) (param $m i32) (param $k i32) (result i32)
    (call $either (call $mk (local.get $la)) (call $mk (local.get $ld)) (local.get $n) (local.get $m) (local.get $k)))

  ;; apart: a[i + k] where i + k < n, while (i < n)
  (func $apart (param $a (ref null $i)) (param $d (ref null $i)) (param $n i32) (param $m i32) (param $k i32) (result i32)
    (local $s i32) (local $c i32) (local $i i32) (local $j i32) (local $x i32)
    (block $out (loop $l
      (br_if $out (i32.ge_s (local.get $c) (local.get $n)))
      (local.set $x (array.get $i (local.get $a) (local.get $c))) (local.set $s (i32.add (local.get $s) (local.get $x)))
      (if (i32.lt_s (i32.add (local.get $c) (local.get $k)) (local.get $n))
        (then (local.set $s (i32.add (local.get $s) (array.get $i (local.get $a) (i32.add (local.get $c) (local.get $k)))))))
      (local.set $j (i32.const 0))
      (block $e (loop $in
        (br_if $e (i32.ge_s (local.get $j) (local.get $m)))
        (local.set $s (i32.add (local.get $s) (array.get $i (local.get $d) (local.get $j))))
        (local.set $j (i32.add (local.get $j) (i32.const 1)))
        (br $in)))
      (local.set $c (i32.add (local.get $c) (i32.const 1)))
      (br $l)))
    (local.get $s))
  (func (export "apart") (param $la i32) (param $n i32) (param $ld i32) (param $m i32) (param $k i32) (result i32)
    (call $apart (call $mk (local.get $la)) (call $mk (local.get $ld)) (local.get $n) (local.get $m) (local.get $k)))

  ;; leaves: leaves where i + 1 is the length
  (func $leaves (param $a (ref null $i)) (param $d (ref null $i)) (param $n i32) (param $m i32) (param $k i32) (result i32)
    (local $s i32) (local $c i32) (local $i i32) (local $j i32) (local $x i32)
    (block $out (loop $l
      (local.set $c (local.get $i))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (local.set $x (array.get $i (local.get $a) (local.get $c))) (local.set $s (i32.add (local.get $s) (local.get $x)))
      (br_if $out (i32.ge_s (i32.add (local.get $c) (i32.const 1)) (array.len (local.get $a))))
      (local.set $s (i32.add (local.get $s) (array.get $i (local.get $a) (i32.add (local.get $c) (i32.const 1)))))
      (local.set $j (i32.const 0))
      (block $e (loop $in
        (br_if $e (i32.ge_s (local.get $j) (local.get $m)))
        (local.set $s (i32.add (local.get $s) (array.get $i (local.get $d) (local.get $j))))
        (local.set $j (i32.add (local.get $j) (i32.const 1)))
        (br $in)))
      (br_if $l (i32.ne (local.get $c) (i32.sub (local.get $n) (i32.const 1))))))
    (local.get $s))
  (func (export "leaves") (param $la i32) (param $n i32) (param $ld i32) (param $m i32) (param $k i32) (result i32)
    (call $leaves (call $mk (local.get $la)) (call $mk (local.get $ld)) (local.get $n) (local.get $m) (local.get $k)))

  ;; own_next: a[i + 1] where i + 1 < n, behind a trap of its own
  (func $own_next (param $a (ref null $i)) (param $d (ref null $i)) (param $n i32) (param $m i32) (param $k i32) (result i32)
    (local $s i32) (local $c i32) (local $i i32) (local $j i32) (local $x i32)
    (block $out (loop $l
      (local.set $c (local.get $i))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (local.set $x (array.get $i (local.get $a) (local.get $c))) (local.set $s (i32.add (local.get $s) (local.get $x)))
      (if (i32.lt_s (i32.add (local.get $c) (i32.const 1)) (local.get $n))
        (then (if (i32.ge_u (i32.add (local.get $c) (i32.const 1)) (array.len (local.get $a))) (then (unreachable))) (local.set $s (i32.add (local.get $s) (array.get $i (local.get $a) (i32.add (local.get $c) (i32.const 1)))))))
      (local.set $j (i32.const 0))
      (block $e (loop $in
        (br_if $e (i32.ge_s (local.get $j) (local.get $m)))
        (local.set $s (i32.add (local.get $s) (array.get $i (local.get $d) (local.get $j))))
        (local.set $j (i32.add (local.get $j) (i32.const 1)))
        (br $in)))
      (br_if $l (i32.ne (local.get $c) (i32.sub (local.get $n) (i32.const 1))))))
    (local.get $s))
  (func (export "own_next") (param $la i32) (param $n i32) (param $ld i32) (param $m i32) (param $k i32) (result i32)
    (call $own_next (call $mk (local.get $la)) (call $mk (local.get $ld)) (local.get $n) (local.get $m) (local.get $k)))

  ;; plain: a[i] alone
  (func $plain (param $a (ref null $i)) (param $d (ref null $i)) (param $n i32) (param $m i32) (param $k i32) (result i32)
    (local $s i32) (local $c i32) (local $i i32) (local $j i32) (local $x i32)
    (block $out (loop $l
      (local.set $c (local.get $i))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (local.set $x (array.get $i (local.get $a) (local.get $c))) (local.set $s (i32.add (local.get $s) (local.get $x)))
      (local.set $j (i32.const 0))
      (block $e (loop $in
        (br_if $e (i32.ge_s (local.get $j) (local.get $m)))
        (local.set $s (i32.add (local.get $s) (array.get $i (local.get $d) (local.get $j))))
        (local.set $j (i32.add (local.get $j) (i32.const 1)))
        (br $in)))
      (br_if $l (i32.ne (local.get $c) (i32.sub (local.get $n) (i32.const 1))))))
    (local.get $s))
  (func (export "plain") (param $la i32) (param $n i32) (param $ld i32) (param $m i32) (param $k i32) (result i32)
    (call $plain (call $mk (local.get $la)) (call $mk (local.get $ld)) (local.get $n) (local.get $m) (local.get $k)))

  ;; own: a[i] behind a trap of its own
  (func $own (param $a (ref null $i)) (param $d (ref null $i)) (param $n i32) (param $m i32) (param $k i32) (result i32)
    (local $s i32) (local $c i32) (local $i i32) (local $j i32) (local $x i32)
    (block $out (loop $l
      (local.set $c (local.get $i))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (if (i32.ge_u (local.get $c) (array.len (local.get $a))) (then (unreachable)))
      (local.set $x (array.get $i (local.get $a) (local.get $c))) (local.set $s (i32.add (local.get $s) (local.get $x)))
      (local.set $j (i32.const 0))
      (block $e (loop $in
        (br_if $e (i32.ge_s (local.get $j) (local.get $m)))
        (local.set $s (i32.add (local.get $s) (array.get $i (local.get $d) (local.get $j))))
        (local.set $j (i32.add (local.get $j) (i32.const 1)))
        (br $in)))
      (br_if $l (i32.ne (local.get $c) (i32.sub (local.get $n) (i32.const 1))))))
    (local.get $s))
  (func (export "own") (param $la i32) (param $n i32) (param $ld i32) (param $m i32) (param $k i32) (result i32)
    (call $own (call $mk (local.get $la)) (call $mk (local.get $ld)) (local.get $n) (local.get $m) (local.get $k)))

  ;; by_data: a[i + 1] where a[i] is odd
  (func $by_data (param $a (ref null $i)) (param $d (ref null $i)) (param $n i32) (param $m i32) (param $k i32) (result i32)
    (local $s i32) (local $c i32) (local $i i32) (local $j i32) (local $x i32)
    (block $out (loop $l
      (local.set $c (local.get $i))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (local.set $x (array.get $i (local.get $a) (local.get $c))) (local.set $s (i32.add (local.get $s) (local.get $x)))
      (if (i32.and (local.get $x) (i32.const 1))
        (then (local.set $s (i32.add (local.get $s) (array.get $i (local.get $a) (i32.add (local.get $c) (i32.const 1)))))))
      (local.set $j (i32.const 0))
      (block $e (loop $in
        (br_if $e (i32.ge_s (local.get $j) (local.get $m)))
        (local.set $s (i32.add (local.get $s) (array.get $i (local.get $d) (local.get $j))))
        (local.set $j (i32.add (local.get $j) (i32.const 1)))
        (br $in)))
      (br_if $l (i32.ne (local.get $c) (i32.sub (local.get $n) (i32.const 1))))))
    (local.get $s))
  (func (export "by_data") (param $la i32) (param $n i32) (param $ld i32) (param $m i32) (param $k i32) (result i32)
    (call $by_data (call $mk (local.get $la)) (call $mk (local.get $ld)) (local.get $n) (local.get $m) (local.get $k)))

  ;; by_data_top: the same, while (i < n), the test ahead for the call's sake
  (func $by_data_top (param $a (ref null $i)) (param $d (ref null $i)) (param $n i32) (param $m i32) (param $k i32) (result i32)
    (local $s i32) (local $c i32) (local $i i32) (local $j i32) (local $x i32)
    (block $out (loop $l
      (br_if $out (i32.ge_s (local.get $c) (local.get $n)))
      (local.set $x (array.get $i (local.get $a) (local.get $c))) (local.set $s (i32.add (local.get $s) (local.get $x)))
      (if (i32.and (local.get $x) (i32.const 1))
        (then (local.set $s (i32.add (local.get $s) (array.get $i (local.get $a) (i32.add (local.get $c) (i32.const 1)))))))
      (call $told (local.get $s))
      (local.set $j (i32.const 0))
      (block $e (loop $in
        (br_if $e (i32.ge_s (local.get $j) (local.get $m)))
        (local.set $s (i32.add (local.get $s) (array.get $i (local.get $d) (local.get $j))))
        (local.set $j (i32.add (local.get $j) (i32.const 1)))
        (br $in)))
      (local.set $c (i32.add (local.get $c) (i32.const 1)))
      (br $l)))
    (local.get $s))
  (func (export "by_data_top") (param $la i32) (param $n i32) (param $ld i32) (param $m i32) (param $k i32) (result i32)
    (call $by_data_top (call $mk (local.get $la)) (call $mk (local.get $ld)) (local.get $n) (local.get $m) (local.get $k)))

  ;; no_more: a[i] = i where i > k, no more than every round reads
  (func $no_more (param $a (ref null $i)) (param $d (ref null $i)) (param $n i32) (param $m i32) (param $k i32) (result i32)
    (local $s i32) (local $c i32) (local $i i32) (local $j i32) (local $x i32)
    (block $out (loop $l
      (local.set $c (local.get $i))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (local.set $x (array.get $i (local.get $a) (local.get $c))) (local.set $s (i32.add (local.get $s) (local.get $x)))
      (if (i32.gt_s (local.get $c) (local.get $k))
        (then (array.set $i (local.get $a) (local.get $c) (local.get $c))))
      (local.set $j (i32.const 0))
      (block $e (loop $in
        (br_if $e (i32.ge_s (local.get $j) (local.get $m)))
        (local.set $s (i32.add (local.get $s) (array.get $i (local.get $d) (local.get $j))))
        (local.set $j (i32.add (local.get $j) (i32.const 1)))
        (br $in)))
      (br_if $l (i32.ne (local.get $c) (i32.sub (local.get $n) (i32.const 1))))))
    (local.get $s))
  (func (export "no_more") (param $la i32) (param $n i32) (param $ld i32) (param $m i32) (param $k i32) (result i32)
    (call $no_more (call $mk (local.get $la)) (call $mk (local.get $ld)) (local.get $n) (local.get $m) (local.get $k)))

  ;; way_out: a[i], past a way out where i is k
  (func $way_out (param $a (ref null $i)) (param $d (ref null $i)) (param $n i32) (param $m i32) (param $k i32) (result i32)
    (local $s i32) (local $c i32) (local $i i32) (local $j i32) (local $x i32)
    (block $out (loop $l
      (local.set $c (local.get $i))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $out (i32.eq (local.get $c) (local.get $k)))
      (local.set $x (array.get $i (local.get $a) (local.get $c))) (local.set $s (i32.add (local.get $s) (local.get $x)))
      (local.set $j (i32.const 0))
      (block $e (loop $in
        (br_if $e (i32.ge_s (local.get $j) (local.get $m)))
        (local.set $s (i32.add (local.get $s) (array.get $i (local.get $d) (local.get $j))))
        (local.set $j (i32.add (local.get $j) (i32.const 1)))
        (br $in)))
      (br_if $l (i32.ne (local.get $c) (i32.sub (local.get $n) (i32.const 1))))))
    (local.get $s))
  (func (export "way_out") (param $la i32) (param $n i32) (param $ld i32) (param $m i32) (param $k i32) (result i32)
    (call $way_out (call $mk (local.get $la)) (call $mk (local.get $ld)) (local.get $n) (local.get $m) (local.get $k)))
)
