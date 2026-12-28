;; Loops in functions that have a handler, none in the loop: they get what any
;; other gets (opt.c pass_bce_version, pass_unswitch, pass_unroll_nest), and what
;; their copies count and add up reaches the handler as well as what lies behind.
;;
;;   behind    a call behind the loop throws, past a copy without bounds checks
;;   around    one ahead of it and one behind, to one handler
;;   either    a test of a value from outside the loop: a loop for either way
;;   nest      three rounds of a loop of up to 15 in every round of a third: the
;;             three laid out one after the other
;;   inside    the call in the loop: that one stays as it is
;;   walk      either's, over a list, whose object the handler reads past an
;;             allocation
;;   again     behind's in every round of another loop, which the handler goes
;;             on with
;;   alone     around's, whose handler alone reads what the loop leaves; the
;;             calls go through a table, so that they stay calls
;;   close     the call right ahead of the loop, both of a function without the
;;             handler taken in where one is: 1077, stored in the loop and read past
;;             it, is made ahead of the call, which stays its block's last
;;   thrown    a call behind the loop that stays one, to a handler that reads what
;;             the loop has come to and that nothing else leads to
;;
;; stats -O2: bce_versioned=4 unswitched=2 vectorised=12
;; flags: WARMC_GC_STRESS=1 -O2
;; shape: nest \smadd\s=15
;; run: behind 0 9 0 => i64:1000006000009000
;; run: behind 0 9 1 => i64:7000042000063
;; run: behind 0 9 -7 => i64:7000042000063
;; run: behind 1 9 1 => i64:1001127515373537
;; run: behind 1 9 2 => i64:7121551364591
;; run: behind 1 9 -7 => i64:7121551364591
;; run: behind 9 9 9 => i64:1011557750664157
;; run: behind 9 9 10 => i64:9551738655139
;; run: behind 9 9 -7 => i64:9551738655139
;; run: behind 70 90 70 => i64:1176327113970825
;; run: behind 70 90 71 => i64:113320735961258
;; run: behind 70 90 -7 => i64:113320735961258
;; run: behind 90 90 90 => i64:1263157384460875
;; run: behind 90 90 91 => i64:180150886451128
;; run: behind 90 90 -7 => i64:180150886451128
;; run: behind 91 90 91 => trap: out of bounds array access
;; run: behind 91 90 92 => trap: out of bounds array access
;; run: behind 91 90 -7 => trap: out of bounds array access
;; run: behind 5 -1 5 => trap: null reference
;; run: behind 5 -1 6 => trap: null reference
;; run: behind 5 -1 -7 => trap: null reference
;; run: behind 0 -1 0 => i64:1000006000009000
;; run: behind 0 -1 1 => i64:7000042000063
;; run: behind 0 -1 -7 => i64:7000042000063
;; run: behind 20 3 20 => trap: out of bounds array access
;; run: behind 20 3 21 => trap: out of bounds array access
;; run: behind 20 3 -7 => trap: out of bounds array access
;; run: around 0 9 0 => i64:1000006005009015
;; run: around 0 9 1 => i64:1001168018495045
;; run: around 0 9 -7 => i64:7000050000087
;; run: around 1 9 1 => i64:1001006011009024
;; run: around 1 9 2 => i64:1002168024495055
;; run: around 1 9 -7 => i64:7000050000088
;; run: around 9 9 9 => i64:1009006059009096
;; run: around 9 9 10 => i64:1010168078495153
;; run: around 9 9 -7 => i64:7000050000096
;; run: around 70 90 70 => i64:1070006425009645
;; run: around 70 90 71 => i64:1071168444495763
;; run: around 70 90 -7 => i64:7000050000157
;; run: around 90 90 90 => i64:1090006545009825
;; run: around 90 90 91 => i64:1091168564495963
;; run: around 90 90 -7 => i64:7000050000177
;; run: around 91 90 91 => i64:1091006551009834
;; run: around 91 90 92 => trap: out of bounds array access
;; run: around 91 90 -7 => trap: out of bounds array access
;; run: around 5 -1 5 => i64:1005006035009060
;; run: around 5 -1 6 => trap: null reference
;; run: around 5 -1 -7 => trap: null reference
;; run: around 0 -1 0 => i64:1000006005009015
;; run: around 0 -1 1 => trap: null reference
;; run: around 0 -1 -7 => trap: null reference
;; run: around 20 3 20 => i64:1020006125009195
;; run: around 20 3 21 => trap: out of bounds array access
;; run: around 20 3 -7 => trap: out of bounds array access
;; run: either 1 0 1 => i64:1001006006009010
;; run: either 1 0 -7 => i64:7000042000064
;; run: either 1 1 1 => i64:1001006006009010
;; run: either 1 1 -7 => i64:7000042000064
;; run: either 2 0 2 => i64:1002006012009020
;; run: either 2 0 -7 => i64:7000042000065
;; run: either 2 1 2 => i64:1002006013009023
;; run: either 2 1 -7 => i64:7000043000068
;; run: either 9 0 9 => i64:1009006054009090
;; run: either 9 0 -7 => i64:7000042000072
;; run: either 9 1 9 => i64:1015059516169422
;; run: either 9 1 -7 => i64:13053504160404
;; run: either 70 0 70 => i64:1070006420009700
;; run: either 70 0 -7 => i64:7000042000133
;; run: either 70 1 70 => i64:1298464528381969
;; run: either 70 1 -7 => i64:235458150372402
;; run: nest 1 1 => i64:1001006970011902
;; run: nest 1 -7 => i64:7001006002956
;; run: nest 2 2 => i64:4817344815991094
;; run: nest 2 -7 => i64:3822338845982139
;; run: nest 13 13 => i64:3232868683576968
;; run: nest 13 -7 => i64:2226862647567914
;; run: nest 16 16 => i64:1868260044763321
;; run: nest 16 -7 => i64:859253990754240
;; run: inside 9 9 0 => i64:1000127509373527
;; run: inside 9 9 5 => i64:1006342633018847
;; run: inside 9 9 69 => i64:9551738655139
;; run: inside 9 9 -7 => i64:9551738655139
;; run: inside 70 90 0 => i64:1000127509373527
;; run: inside 70 90 5 => i64:1006342633018847
;; run: inside 70 90 69 => i64:1175327107970815
;; run: inside 70 90 -7 => i64:113320735961258
;; run: inside 91 90 0 => i64:1000127509373527
;; run: inside 91 90 5 => i64:1006342633018847
;; run: inside 91 90 69 => i64:1175327107970815
;; run: inside 91 90 -7 => trap: out of bounds array access
;; run: inside 5 -1 0 => trap: null reference
;; run: inside 5 -1 5 => trap: null reference
;; run: inside 5 -1 69 => trap: null reference
;; run: inside 5 -1 -7 => trap: null reference
;; run: walk 1 0 1 => i64:1001006007009017
;; run: walk 1 0 -7 => i64:7000043000071
;; run: walk 1 1 1 => i64:1001006006009014
;; run: walk 1 1 -7 => i64:7000042000068
;; run: walk 2 0 2 => i64:1002006017009039
;; run: walk 2 1 -7 => i64:7000043000072
;; run: walk 9 0 9 => i64:1009020811053365
;; run: walk 9 0 -7 => i64:7014799044347
;; run: walk 9 1 9 => i64:1015059516169426
;; run: walk 9 1 -7 => i64:13053504160408
;; run: walk 70 0 70 => i64:3140829847461349
;; run: walk 70 1 -7 => i64:235458150372406
;; run: again 0 9 0 => i64:892071352407028607
;; run: again 0 9 3 => i64:4456362738059107037
;; run: again 0 9 -7 => i64:891071346407019607
;; run: again 5 9 0 => i64:-8238921827043681739
;; run: again 5 9 2 => i64:3912055078489676397
;; run: again 5 9 -7 => i64:6156492938799408132
;; run: again 6 9 3 => i64:1585604726108206557
;; run: again 7 9 3 => trap: out of bounds array access
;; run: again 7 9 -7 => trap: out of bounds array access
;; run: again 70 90 1 => i64:-4136221772910991547
;; run: again 70 73 3 => i64:2324212696106088157
;; run: again 70 72 3 => trap: out of bounds array access
;; run: alone 0 0 => i64:1000006005009015
;; run: alone 0 -1 => i64:999005999009006
;; run: alone 1 1 => i64:1001006051009145
;; run: alone 1 0 => i64:1000006005009015
;; run: alone 9 9 => i64:2942310962906417
;; run: alone 9 8 => i64:1008006053009087
;; run: alone 9 7 => i64:7
;; run: alone 70 70 => i64:5364602811760224
;; run: alone 70 69 => i64:1069006419009636
;; run: alone -3 -3 => i64:997005987008988
;; run: alone -3 -4 => i64:996005981008979
;; run: close 1 99 0 => i64:7001119003294
;; run: close 1 99 1 => i64:1001006006009009
;; run: close 1 0 0 => i64:7000042000063
;; run: close 4 99 0 => i64:7004350012987
;; run: close 5 99 0 => i64:7005427016218
;; run: close 9 99 0 => i64:7009735029142
;; run: close 9 99 9 => i64:1009006054009081
;; run: close 9 4 0 => i64:7004350012987
;; run: close 9 0 0 => i64:7000042000063
;; run: close 64 99 0 => i64:7070047210078
;; run: close 64 99 64 => i64:1064006384009576
;; run: close 64 63 0 => i64:7068970206847
;; run: close 64 64 -7 => i64:7070047210078
;; run: close 67 66 0 => i64:7072201216540
;; run: close 67 30 0 => i64:7033429100224
;; run: close 67 30 67 => i64:1067006402009603
;; run: close 11 10 5 => i64:7011889035604
;; run: thrown 70 99 70 => i64:1176327113970825
;; run: thrown 70 99 3 => i64:4
;; run: thrown 64 64 64 => i64:1153437276301512
;; run: thrown 64 99 64 => i64:1153437276301512
;; run: thrown 70 40 70 => i64:12345
;; run: thrown 71 99 71 => i64:1180283847840992
;; run: thrown 96 99 96 => i64:1292365709085592
;; run: thrown 1 1 1 => i64:1001127515373537
;; run: thrown 5 0 5 => i64:12345
(module
  (type $ints (array (mut i32)))
  (type $n (struct (field $v i32) (field $next (ref null $n))))
  (type $may (func (param i32 i32)))
  (tag $out (param i32))
  (memory 1)
  ;; what an exported table holds may change: the call through it stays one
  (table $calls (export "calls") 1 1 funcref)
  (elem (table $calls) (i32.const 0) func $may)
  (func $ints (param $n i32) (result (ref null $ints)) (local $a (ref null $ints)) (local $i i32)
    (if (i32.eq (local.get $n) (i32.const -1)) (then (return (ref.null $ints))))
    (local.set $a (array.new_default $ints (local.get $n)))
    (block $x (loop $l
      (br_if $x (i32.ge_u (local.get $i) (local.get $n)))
      (array.set $ints (local.get $a) (local.get $i) (i32.mul (i32.add (local.get $i) (i32.const 3)) (i32.const 40503)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (local.get $a))
  (func $may (type $may) (param $x i32) (param $k i32)
    (if (i32.eq (local.get $x) (local.get $k)) (then (throw $out (i32.add (local.get $x) (i32.const 1000))))))
  (func $two (param $a i32) (param $b i32) (param $c i32) (result i64)
    (i64.add (i64.mul (i64.add (i64.mul (i64.extend_i32_u (local.get $a)) (i64.const 1000003)) (i64.extend_i32_u (local.get $b))) (i64.const 1000003)) (i64.extend_i32_u (local.get $c))))

  (func $behind (param $a (ref null $ints)) (param $n i32) (param $k i32) (result i64) (local $i i32) (local $s i32)
    (call $two (block $h (result i32) (try_table (catch $out $h)
        (block $x (loop $l
          (br_if $x (i32.ge_s (local.get $i) (local.get $n)))
          (local.set $s (i32.add (local.get $s) (array.get $ints (local.get $a) (local.get $i))))
          (local.set $i (i32.add (local.get $i) (i32.const 1)))
          (br $l)))
        (call $may (local.get $n) (local.get $k)))
      (i32.const 7)) (local.get $s) (local.get $i)))
  (func (export "behind") (param $n i32) (param $la i32) (param $k i32) (result i64)
    (call $behind (call $ints (local.get $la)) (local.get $n) (local.get $k)))

  (func $around (param $a (ref null $ints)) (param $n i32) (param $k i32) (result i64) (local $i i32) (local $s i32)
    (local.set $s (i32.const 5))
    (call $two (block $h (result i32) (try_table (catch $out $h)
        (call $may (local.get $n) (local.get $k))
        (local.set $s (i32.const 6))
        (block $x (loop $l
          (br_if $x (i32.ge_s (local.get $i) (local.get $n)))
          (array.set $ints (local.get $a) (local.get $i) (i32.add (array.get $ints (local.get $a) (local.get $i)) (local.get $s)))
          (local.set $i (i32.add (local.get $i) (i32.const 1)))
          (br $l)))
        (local.set $s (array.get $ints (local.get $a) (i32.const 1)))
        (call $may (i32.add (local.get $n) (i32.const 1)) (local.get $k))
        (local.set $s (i32.const 8)))
      (i32.const 7)) (local.get $s) (local.get $i)))
  (func (export "around") (param $n i32) (param $la i32) (param $k i32) (result i64)
    (call $around (call $ints (local.get $la)) (local.get $n) (local.get $k)))

  (func (export "either") (param $n i32) (param $z i32) (param $k i32) (result i64) (local $i i32) (local $s i32)
    (call $two (block $h (result i32) (try_table (catch $out $h)
        (loop $l
          (if (local.get $z)
            (then (local.set $s (i32.add (i32.mul (local.get $s) (i32.const 9)) (local.get $i))))
            (else (local.set $s (i32.xor (i32.mul (local.get $s) (i32.const 5)) (i32.load (i32.shl (local.get $i) (i32.const 2)))))
                  (i32.store offset=4 (i32.shl (local.get $i) (i32.const 2)) (local.get $s))))
          (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
        (call $may (local.get $n) (local.get $k)))
      (i32.const 7)) (local.get $s) (local.get $i)))

  (func $nest (export "nest") (param $n i32) (param $k i32) (result i64) (local $i i32) (local $j i32) (local $s i32) (local $r i32)
    (call $two (block $h (result i32) (try_table (catch $out $h)
       (loop $r
        (local.set $i (i32.const 0))
        (loop $o
          (local.set $j (i32.const 0))
          (loop $l
            (local.set $s (i32.add (i32.mul (local.get $s) (i32.const 31)) (i32.xor (local.get $n) (i32.add (local.get $i) (local.get $j)))))
            (br_if $l (i32.lt_u (local.tee $j (i32.add (local.get $j) (i32.const 1))) (i32.and (local.get $n) (i32.const 15)))))
          (br_if $o (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (i32.const 3))))
        (br_if $r (i32.lt_u (local.tee $r (i32.add (local.get $r) (i32.const 1))) (local.get $n))))
        (call $may (local.get $n) (local.get $k)))
      (i32.const 7)) (local.get $s) (local.get $j)))

  (func $inside (param $a (ref null $ints)) (param $n i32) (param $k i32) (result i64) (local $i i32) (local $s i32)
    (call $two (block $h (result i32) (try_table (catch $out $h)
        (block $x (loop $l
          (br_if $x (i32.ge_s (local.get $i) (local.get $n)))
          (local.set $s (i32.add (local.get $s) (array.get $ints (local.get $a) (local.get $i))))
          (call $may (local.get $i) (local.get $k))
          (local.set $i (i32.add (local.get $i) (i32.const 1)))
          (br $l))))
      (i32.const 7)) (local.get $s) (local.get $i)))
  (func (export "inside") (param $n i32) (param $la i32) (param $k i32) (result i64)
    (call $inside (call $ints (local.get $la)) (local.get $n) (local.get $k)))

  (func $list (param $k i32) (result (ref null $n)) (local $o (ref null $n))
    (loop $l
      (local.set $o (struct.new $n (local.get $k) (local.get $o)))
      (br_if $l (i32.gt_s (local.tee $k (i32.sub (local.get $k) (i32.const 1))) (i32.const 0))))
    (local.get $o))
  (func $walk (param $o (ref null $n)) (param $n i32) (param $z i32) (param $k i32) (result i64) (local $i i32) (local $s i32)
    (call $two (block $h (result i32) (try_table (catch $out $h)
        (loop $l
          (if (local.get $z)
            (then (local.set $s (i32.add (i32.mul (local.get $s) (i32.const 9)) (local.get $i))))
            (else (local.set $s (i32.add (i32.mul (local.get $s) (i32.const 3)) (struct.get $n $v (local.get $o))))))
          (local.set $o (struct.get $n $next (local.get $o)))
          (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
        (call $may (local.get $n) (local.get $k)))
      (i32.const 7)) (local.get $s)
      (i32.add (array.len (call $ints (i32.const 3))) (struct.get $n $v (local.get $o)))))
  (func (export "walk") (param $n i32) (param $z i32) (param $k i32) (result i64)
    (call $walk (call $list (i32.add (local.get $n) (i32.const 1))) (local.get $n) (local.get $z) (local.get $k)))

  (func $again (param $a (ref null $ints)) (param $n i32) (param $k i32) (result i64) (local $i i32) (local $j i32) (local $s i32)
    (loop $next
      (block $done
        (block $h (result i32)
          (try_table (catch $out $h)
            (local.set $i (i32.const 0))
            (block $x (loop $l
              (br_if $x (i32.ge_s (local.get $i) (i32.add (local.get $n) (local.get $j))))
              (local.set $s (i32.add (local.get $s) (array.get $ints (local.get $a) (local.get $i))))
              (local.set $i (i32.add (local.get $i) (i32.const 1)))
              (br $l)))
            (call $may (local.get $j) (local.get $k)))
          (br $done))
        (local.set $s (i32.add (i32.add (i32.mul (local.get $s) (i32.const 5)) (local.get $i))))
        )
      (br_if $next (i32.lt_s (local.tee $j (i32.add (local.get $j) (i32.const 1))) (i32.const 4))))
    (call $two (local.get $s) (local.get $i) (local.get $j)))
  (func (export "again") (param $n i32) (param $la i32) (param $k i32) (result i64)
    (call $again (call $ints (local.get $la)) (local.get $n) (local.get $k)))

  (func (export "alone") (param $n i32) (param $k i32) (result i64) (local $i i32) (local $s i32)
    (local.set $s (i32.const 5))
    (call $two (block $h (result i32) (try_table (catch $out $h)
        (call_indirect $calls (type $may) (i32.sub (local.get $n) (i32.const 1)) (local.get $k) (i32.const 0))
        (block $x (loop $l
          (br_if $x (i32.ge_s (local.get $i) (local.get $n)))
          (local.set $s (i32.xor (i32.mul (local.get $s) (i32.const 9)) (local.get $i)))
          (local.set $i (i32.add (local.get $i) (i32.const 1)))
          (br $l)))
        (call_indirect $calls (type $may) (local.get $n) (local.get $k) (i32.const 0)))
      (return (i64.const 7))) (local.get $s) (local.get $i)))
  (func $fill (param $n i32) (param $k i32) (param $m i32) (result i32) (local $i i32)
    (call_indirect (type $may) (local.get $n) (local.get $k) (i32.const 0))
    (block $x (loop $l
      (i32.store (i32.shl (local.get $i) (i32.const 2)) (i32.const 1077))
      (br_if $x (i32.ge_u (local.get $i) (local.get $m)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.ne (local.get $i) (local.get $n)))))
    (i32.add (i32.mul (local.get $i) (i32.const 1077)) (i32.load (i32.const 40))))
  (func (export "close") (param $n i32) (param $m i32) (param $k i32) (result i64) (local $s i32)
    (call $two (block $h (result i32) (try_table (catch $out $h)
        (local.set $s (call $fill (local.get $n) (local.get $k) (local.get $m))))
      (i32.const 7)) (local.get $s) (i32.load (i32.shl (local.get $n) (i32.const 2)))))

  (func $thrown (param $n i32) (param $m i32) (param $k i32) (result i64) (local $i i32) (local $s i32)
    (block $side
      (return (call $two
        (block $h (result i32) (try_table (catch $out $h)
            (loop $l
              (br_if $side (i32.ge_u (local.get $i) (local.get $m)))
              (local.set $s (i32.add (local.get $s) (i32.load (i32.shl (local.get $i) (i32.const 2)))))
              (br_if $l (i32.ne (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
            (call_indirect (type $may) (local.get $n) (local.get $k) (i32.const 0)))
          (return (i64.const 4)))
        (local.get $s) (local.get $i))))
    (i64.const 12345))
  (func (export "thrown") (param $n i32) (param $m i32) (param $k i32) (result i64) (local $j i32)
    (loop $l
      (i32.store (i32.shl (local.get $j) (i32.const 2)) (i32.mul (i32.add (local.get $j) (i32.const 3)) (i32.const 40503)))
      (br_if $l (i32.ne (local.tee $j (i32.add (local.get $j) (i32.const 1))) (i32.const 100))))
    (call $thrown (local.get $n) (local.get $m) (local.get $k)))
)
