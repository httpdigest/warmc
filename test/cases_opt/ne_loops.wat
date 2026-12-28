;; Loops over arrays that go on while a counter is not its bound, stepping by
;; one (opt.c bv_loop), from test/gen_ne_loops.py; test/wateval.py works out
;; every answer.  Behind tests that the array is long enough and the start on
;; the near side of the bound runs a copy that goes on while the next value
;; lies there: it has no bounds check, and is vectorised.  From the bound or
;; from past it the loop as it was goes on until it traps.
;;
;; NAME n i m is one loop over an array of n (-1: none) from i to m; NAME_all
;; is many of 1 to 40 rounds.  The sum of what is read, a[i], the counter past
;; the loop, and what was written make the answer.
;;   incl excl       while i != m, of the i before the step and behind it; the
;;                   same in i64, and downto and down
;;   leave           it leaves by i == m ahead of the step (down_leave)
;;   before          while i++ < m (down_before: i-- > m)
;;   plus3           while i + 3 != m
;;   round           with its test at the top
;;   while postdec   a[i - 1] while --i, and a[i] while i--
;;   ahead64         a[i + 1], in i64
;;   window write found pair shift
;;                   a[i - 1] + a[i] + a[i + 1]; b[i] = a[i] ^ 5; left early for
;;                   the sum; b[k++] = a[i]; b[i + k] = a[i]
;;   both            it leaves by i == m, steps, and goes on while i is not 0,
;;                   which comes before m from 4 to -4
;;   early           it leaves by the sum, steps, and goes on while i is not 0
;;   either64        a[(int) (i + 1) + 1], in i64
;;   last over least zero
;;                   to the greatest number, on past it to the least, down to
;;                   the least, and from -3 to above 0
;; and loops with no such copy:
;;   step2           by two, past its bound and on
;;   below less3     while i++ < m unsigned, from -1; while i + 3 < m where that
;;                   passes the greatest number
;;   reads           leaves by i == m, and reads b behind the step
;;   some            looks for the end in some rounds alone, writes b[i] in the others
;;   moves           a bound that is another in every round
;;   calls           with its test at the top, and a call
;; to_99 to_100 at_99 from_101 are loops of an array of 100 whose tests the
;; compiler decides: the shapes count the checks of the one loop that stays.
;; from_len goes down from the length of n, as the copy may, to m.
;; stats -O2 -fno-inline: bce_versioned=34 vectorised=28 bce_version_sym=2
;; shape: to_99 b\.hs=0
;; shape: to_100 b\.hs=1
;; shape: at_99 b\.hs=0
;; shape: from_101 b\.hs=1
;; run: incl_all => i64:7600723212152824553
;; run: incl 9 0 8 => i64:3498808068159579090
;; run: incl 9 0 9 => trap: out of bounds array access
;; run: incl 9 3 3 => i64:1809489697637015538
;; run: incl 9 4 3 => trap: out of bounds array access
;; run: incl 9 -1 5 => trap: out of bounds array access
;; run: incl -1 0 3 => trap: null reference
;; run: excl_all => i64:7600723212152824553
;; run: excl 9 0 9 => i64:3498808068159579090
;; run: excl 9 0 10 => trap: out of bounds array access
;; run: excl 9 3 3 => trap: out of bounds array access
;; run: excl 9 4 3 => trap: out of bounds array access
;; run: excl 9 -1 5 => trap: out of bounds array access
;; run: excl -1 0 3 => trap: null reference
;; run: leave_all => i64:3956612820792494449
;; run: leave 9 0 8 => i64:-4535583012574664734
;; run: leave 9 0 9 => trap: out of bounds array access
;; run: leave 9 3 3 => i64:8435673686705021406
;; run: leave 9 4 3 => trap: out of bounds array access
;; run: before_all => i64:-7924167439824923866
;; run: before 9 0 8 => i64:8163703292171555341
;; run: before 9 0 9 => trap: out of bounds array access
;; run: before 9 3 3 => i64:7494589663046058211
;; run: before 9 4 3 => i64:8727880498227576143
;; run: before 9 -1 5 => trap: out of bounds array access
;; run: before -1 0 3 => trap: null reference
;; run: plus3 9 0 12 => i64:3498808068159579090
;; run: plus3 9 0 13 => trap: out of bounds array access
;; run: plus3 9 3 6 => trap: out of bounds array access
;; run: plus3 9 3 7 => i64:1809489697637015538
;; run: round_all => i64:7600723212152824553
;; run: round 9 0 9 => i64:3498808068159579090
;; run: round 9 0 10 => trap: out of bounds array access
;; run: round 9 3 3 => i64:-3155498121848733741
;; run: round 9 4 3 => trap: out of bounds array access
;; run: downto_all => i64:3503490064482177695
;; run: downto 9 8 0 => i64:3366554047307396544
;; run: downto 9 9 0 => trap: out of bounds array access
;; run: downto 9 3 3 => i64:2544480544848076488
;; run: downto 9 3 4 => trap: out of bounds array access
;; run: downto 9 5 -1 => trap: out of bounds array access
;; run: downto -1 3 0 => trap: null reference
;; run: down_all => i64:3503490064482177695
;; run: down 9 8 -1 => i64:3366554047307396544
;; run: down 9 9 -1 => trap: out of bounds array access
;; run: down 9 3 3 => trap: out of bounds array access
;; run: down 9 3 4 => trap: out of bounds array access
;; run: down 9 5 -2 => trap: out of bounds array access
;; run: down -1 3 0 => trap: null reference
;; run: down_leave_all => i64:-7684918057005702511
;; run: down_leave 9 8 0 => i64:3862974485540662440
;; run: down_leave 9 9 0 => trap: out of bounds array access
;; run: down_leave 9 3 3 => i64:8435673686705021406
;; run: down_leave 9 3 4 => trap: out of bounds array access
;; run: down_before_all => i64:3503490064482177695
;; run: down_before 9 8 0 => i64:3366554047307396544
;; run: down_before 9 9 0 => trap: out of bounds array access
;; run: down_before 9 3 3 => i64:2544480544848076488
;; run: down_before 9 3 4 => i64:2544480544848076488
;; run: down_before 9 5 -1 => trap: out of bounds array access
;; run: while 9 9 5 => i64:3862974485540662440
;; run: while 9 10 5 => trap: out of bounds array access
;; run: while 9 0 5 => trap: out of bounds array access
;; run: while 9 -1 5 => trap: out of bounds array access
;; run: postdec 9 8 5 => i64:3366554047307396544
;; run: postdec 9 9 5 => trap: out of bounds array access
;; run: postdec 9 0 5 => i64:-5864762128395162952
;; run: postdec 9 -1 5 => trap: out of bounds array access
;; run: incl64_all => i64:7600723212152824553
;; run: incl64 9 0 8 => i64:3498808068159579090
;; run: incl64 9 0 9 => trap: out of bounds array access
;; run: incl64 9 3 3 => i64:1809489697637015538
;; run: incl64 9 4 3 => trap: out of bounds array access
;; run: excl64_all => i64:7600723212152824553
;; run: excl64 9 0 9 => i64:3498808068159579090
;; run: excl64 9 0 10 => trap: out of bounds array access
;; run: excl64 9 3 3 => trap: out of bounds array access
;; run: excl64 9 4 3 => trap: out of bounds array access
;; run: downto64_all => i64:4541181604915315117
;; run: downto64 9 8 0 => i64:3366554047307396544
;; run: downto64 9 9 0 => trap: out of bounds array access
;; run: downto64 9 3 3 => i64:-8060691544304765501
;; run: downto64 9 3 4 => trap: out of bounds array access
;; run: ahead64 9 0 8 => i64:5298830750625974923
;; run: ahead64 9 0 9 => trap: out of bounds array access
;; run: ahead64 9 3 3 => trap: out of bounds array access
;; run: ahead64 9 -2 3 => trap: out of bounds array access
;; run: while64 9 9 5 => i64:3862974485540662440
;; run: while64 9 10 5 => trap: out of bounds array access
;; run: while64 9 0 5 => trap: out of bounds array access
;; run: window 9 1 7 => i64:6183460148262446381
;; run: window 9 1 8 => trap: out of bounds array access
;; run: window 9 0 5 => trap: out of bounds array access
;; run: window 9 3 2 => trap: out of bounds array access
;; run: write_all => i64:1147565894380724109
;; run: write 9 0 8 => i64:-8010426930980339740
;; run: write 9 0 9 => trap: out of bounds array access
;; run: write 9 3 3 => i64:-4650269307227541509
;; run: write 9 4 3 => trap: out of bounds array access
;; run: found_all => i64:3956612820792494449
;; run: found 9 0 8 => i64:-4535583012574664734
;; run: found 9 0 9 => trap: out of bounds array access
;; run: found 9 3 3 => i64:8435673686705021406
;; run: found 9 4 3 => trap: out of bounds array access
;; run: found 47 0 40 => i64:-2518208990656787193
;; run: pair 9 0 8 => trap: out of bounds array access
;; run: pair 9 0 9 => trap: out of bounds array access
;; run: pair 9 3 3 => i64:-2846193099580660005
;; run: pair 9 4 3 => trap: out of bounds array access
;; run: shift 9 0 4 => i64:8451031841118596882
;; run: shift 9 0 5 => trap: out of bounds array access
;; run: shift 9 3 3 => i64:1078428852959295981
;; run: shift 9 4 3 => trap: out of bounds array access
;; run: shift 9 -1 3 => trap: out of bounds array access
;; run: both 9 4 1 => i64:-1639336181184033965
;; run: both 9 4 0 => i64:6709269210844533156
;; run: both 9 4 -4 => i64:6709269210844533156
;; run: both 9 1 2 => i64:5210452879295851660
;; run: both 9 5 1 => trap: out of bounds array access
;; run: both 9 0 3 => trap: out of bounds array access
;; run: early 9 8 0 => i64:7978513364655223544
;; run: early 9 9 0 => trap: out of bounds array access
;; run: early 9 1 0 => i64:9133547863621609410
;; run: early 9 0 0 => trap: out of bounds array access
;; run: either64 9 0 6 => i64:-339722650789170142
;; run: either64 9 0 7 => trap: out of bounds array access
;; run: either64 9 3 3 => i64:-6421888087358601704
;; run: either64 9 -3 3 => trap: out of bounds array access
;; run: last 9 2147483645 2147483647 => i64:-2534561183504627026
;; run: last 9 2147483645 2147483646 => i64:-281485046833182753
;; run: last 9 2147483647 2147483647 => i64:-152549425210534142
;; run: last 9 2147483645 -2147483647 => i64:4867120105383731207
;; run: last 9 2147483645 -2147483642 => trap: out of bounds array access
;; run: over 9 2147483645 -2147483645 => i64:6680234040492876128
;; run: over 9 2147483645 -2147483642 => i64:559499950894060558
;; run: over 9 2147483645 -2147483641 => trap: out of bounds array access
;; run: over 9 2147483645 -2147483648 => i64:-2534561183504627026
;; run: least 9 -2147483643 -2147483648 => i64:5323856580793266772
;; run: least 9 -2147483648 -2147483648 => i64:2622828667785603602
;; run: least 9 -2147483640 -2147483646 => i64:3288338739117174798
;; run: least 9 -2147483639 -2147483648 => trap: out of bounds array access
;; run: zero 9 -3 6 => i64:3234869005119846605
;; run: zero 9 -3 7 => trap: out of bounds array access
;; run: zero 9 -3 -3 => trap: out of bounds array access
;; run: zero 9 -4 2 => trap: out of bounds array access
;; run: step2 9 0 8 => i64:5268843527119117875
;; run: step2 9 0 7 => trap: out of bounds array access
;; run: step2 9 1 7 => i64:4320184741582257248
;; run: below 9 -1 5 => i64:2934043686050918570
;; run: below 9 0 5 => i64:-5826741774728803376
;; run: below 9 -1 0 => i64:2934043686050918570
;; run: below 9 0 8 => trap: out of bounds array access
;; run: less3 9 2147483643 -2147483646 => i64:-4936041776087156811
;; run: less3 9 2147483643 -2147483642 => i64:-4936041776087156811
;; run: reads_all => i64:7767085575091587525
;; run: reads 9 0 8 => i64:8766194227444233233
;; run: reads 9 0 9 => trap: out of bounds array access
;; run: reads 9 3 3 => i64:8435673686705021406
;; run: reads 9 4 3 => trap: out of bounds array access
;; run: some 9 0 8 => i64:-821419969357475622
;; run: some 9 0 7 => trap: out of bounds array access
;; run: some 9 0 6 => trap: out of bounds array access
;; run: some 9 0 5 => i64:-6331598835530899497
;; run: some 9 3 3 => trap: out of bounds array access
;; run: some 9 4 4 => i64:-5953891702947991975
;; run: moves 9 0 8 => trap: out of bounds array access
;; run: moves 9 0 9 => i64:3498808068159579090
;; run: moves 9 3 3 => i64:1809489697637015538
;; run: moves 9 4 3 => trap: out of bounds array access
;; run: calls 9 0 9 => i64:7167743420964329948
;; run: calls 9 0 10 => trap: out of bounds array access
;; run: calls 9 3 3 => i64:-3155498121848733741
;; run: calls 9 4 3 => trap: out of bounds array access
;; run: to_99 => i32:7
;; run: to_100 => trap: out of bounds array access
;; run: at_99 => i32:7
;; run: from_101 => trap: out of bounds array access
;; run: from_len 120 5 => i32:7
;; run: from_len 100 0 => i32:7
;; run: from_len 100 -1 => trap: out of bounds array access
;; run: from_len 100 100 => trap: out of bounds array access
(module
  (type $i32 (array (mut i32)))
  (func $mix (param $h i64) (param $v i64) (result i64)
    (local.set $h (i64.mul (i64.xor (local.get $h) (local.get $v)) (i64.const 1099511628211)))
    (i64.xor (local.get $h) (i64.shr_u (local.get $h) (i64.const 29))))
  (func $ints (param $n i32) (param $k i32) (result (ref null $i32)) (local $a (ref $i32)) (local $i i32)
    (if (i32.eq (local.get $n) (i32.const -1)) (then (return (ref.null $i32))))
    (local.set $a (array.new_default $i32 (local.get $n)))
    (block $x (loop $l
      (br_if $x (i32.ge_u (local.get $i) (local.get $n)))
      (array.set $i32 (local.get $a) (local.get $i) (i32.mul (i32.add (local.get $i) (local.get $k)) (i32.const 0x9E3779B1)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (local.get $a))
  (func $held (param $a (ref null $i32)) (param $h i64) (result i64) (local $i i32)
    (if (ref.is_null (local.get $a)) (then (return (local.get $h))))
    (block $x (loop $l
      (br_if $x (i32.ge_u (local.get $i) (array.len (local.get $a))))
      (local.set $h (call $mix (local.get $h) (i64.extend_i32_u (array.get $i32 (local.get $a) (local.get $i)))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (local.get $h))
  (func $incl (param $a (ref null $i32)) (param $b (ref null $i32)) (param $i i32) (param $m i32) (result i64)
    (local $s i32) (local $c i32) (local $k i32)
    (loop $l
      (local.set $c (local.get $i))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (local.set $s (i32.add (local.get $s) (array.get $i32 (local.get $a) (local.get $c))))
      (br_if $l (i32.ne (local.get $c) (local.get $m))))
    (i64.xor (i64.extend_i32_u (i32.add (local.get $s) (local.get $k))) (i64.mul (i64.extend_i32_s (local.get $i)) (i64.const 0x100000001B3))))
  (func (export "incl") (param $n i32) (param $i i32) (param $m i32) (result i64) (local $b (ref null $i32)) (local $r i64)
    (local.set $b (call $ints (local.get $n) (i32.const 5000)))
    (local.set $r (call $incl (call $ints (local.get $n) (i32.const 77)) (local.get $b) (local.get $i) (local.get $m)))
    (call $held (local.get $b) (local.get $r)))
  (func (export "incl_all") (result i64) (local $a (ref null $i32)) (local $b (ref null $i32)) (local $lo i32) (local $n i32) (local $h i64)
    (loop $o
      (local.set $n (i32.const 1))
      (local.set $a (call $ints (i32.const 47) (i32.const 77)))
      (local.set $b (call $ints (i32.const 47) (i32.const 5000)))
      (loop $l
        (local.set $h (call $mix (local.get $h) (call $incl (local.get $a) (local.get $b) (local.get $lo) (i32.sub (i32.add (local.get $lo) (local.get $n)) (i32.const 1)))))
        (br_if $l (i32.le_s (local.tee $n (i32.add (local.get $n) (i32.const 1))) (i32.const 40))))
      (local.set $h (call $held (local.get $b) (local.get $h)))
      (br_if $o (i32.le_s (local.tee $lo (i32.add (i32.mul (local.get $lo) (i32.const 6)) (i32.const 1))) (i32.const 7))))
    (local.get $h))
  (func $excl (param $a (ref null $i32)) (param $b (ref null $i32)) (param $i i32) (param $m i32) (result i64)
    (local $s i32) (local $c i32) (local $k i32)
    (loop $l
      (local.set $s (i32.add (local.get $s) (array.get $i32 (local.get $a) (local.get $i))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.ne (local.get $i) (local.get $m))))
    (i64.xor (i64.extend_i32_u (i32.add (local.get $s) (local.get $k))) (i64.mul (i64.extend_i32_s (local.get $i)) (i64.const 0x100000001B3))))
  (func (export "excl") (param $n i32) (param $i i32) (param $m i32) (result i64) (local $b (ref null $i32)) (local $r i64)
    (local.set $b (call $ints (local.get $n) (i32.const 5000)))
    (local.set $r (call $excl (call $ints (local.get $n) (i32.const 77)) (local.get $b) (local.get $i) (local.get $m)))
    (call $held (local.get $b) (local.get $r)))
  (func (export "excl_all") (result i64) (local $a (ref null $i32)) (local $b (ref null $i32)) (local $lo i32) (local $n i32) (local $h i64)
    (loop $o
      (local.set $n (i32.const 1))
      (local.set $a (call $ints (i32.const 47) (i32.const 77)))
      (local.set $b (call $ints (i32.const 47) (i32.const 5000)))
      (loop $l
        (local.set $h (call $mix (local.get $h) (call $excl (local.get $a) (local.get $b) (local.get $lo) (i32.add (i32.sub (i32.add (local.get $lo) (local.get $n)) (i32.const 1)) (i32.const 1)))))
        (br_if $l (i32.le_s (local.tee $n (i32.add (local.get $n) (i32.const 1))) (i32.const 40))))
      (local.set $h (call $held (local.get $b) (local.get $h)))
      (br_if $o (i32.le_s (local.tee $lo (i32.add (i32.mul (local.get $lo) (i32.const 6)) (i32.const 1))) (i32.const 7))))
    (local.get $h))
  (func $leave (param $a (ref null $i32)) (param $b (ref null $i32)) (param $i i32) (param $m i32) (result i64)
    (local $s i32) (local $c i32) (local $k i32)
    (block $x (loop $l
      (local.set $s (i32.add (local.get $s) (array.get $i32 (local.get $a) (local.get $i))))
      (br_if $x (i32.eqz (i32.ne (local.get $i) (local.get $m))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (i32.add (local.get $s) (local.get $k))) (i64.mul (i64.add (i64.extend_i32_s (local.get $i)) (i64.mul (i64.extend_i32_s (local.get $c)) (i64.const 1000003))) (i64.const 0x100000001B3))))
  (func (export "leave") (param $n i32) (param $i i32) (param $m i32) (result i64) (local $b (ref null $i32)) (local $r i64)
    (local.set $b (call $ints (local.get $n) (i32.const 5000)))
    (local.set $r (call $leave (call $ints (local.get $n) (i32.const 77)) (local.get $b) (local.get $i) (local.get $m)))
    (call $held (local.get $b) (local.get $r)))
  (func (export "leave_all") (result i64) (local $a (ref null $i32)) (local $b (ref null $i32)) (local $lo i32) (local $n i32) (local $h i64)
    (loop $o
      (local.set $n (i32.const 1))
      (local.set $a (call $ints (i32.const 47) (i32.const 77)))
      (local.set $b (call $ints (i32.const 47) (i32.const 5000)))
      (loop $l
        (local.set $h (call $mix (local.get $h) (call $leave (local.get $a) (local.get $b) (local.get $lo) (i32.sub (i32.add (local.get $lo) (local.get $n)) (i32.const 1)))))
        (br_if $l (i32.le_s (local.tee $n (i32.add (local.get $n) (i32.const 1))) (i32.const 40))))
      (local.set $h (call $held (local.get $b) (local.get $h)))
      (br_if $o (i32.le_s (local.tee $lo (i32.add (i32.mul (local.get $lo) (i32.const 6)) (i32.const 1))) (i32.const 7))))
    (local.get $h))
  (func $before (param $a (ref null $i32)) (param $b (ref null $i32)) (param $i i32) (param $m i32) (result i64)
    (local $s i32) (local $c i32) (local $k i32)
    (loop $l
      (local.set $c (local.get $i))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (local.set $s (i32.add (local.get $s) (array.get $i32 (local.get $a) (local.get $c))))
      (br_if $l (i32.lt_s (local.get $c) (local.get $m))))
    (i64.xor (i64.extend_i32_u (i32.add (local.get $s) (local.get $k))) (i64.mul (i64.add (i64.extend_i32_s (local.get $i)) (i64.mul (i64.extend_i32_s (local.get $c)) (i64.const 1000003))) (i64.const 0x100000001B3))))
  (func (export "before") (param $n i32) (param $i i32) (param $m i32) (result i64) (local $b (ref null $i32)) (local $r i64)
    (local.set $b (call $ints (local.get $n) (i32.const 5000)))
    (local.set $r (call $before (call $ints (local.get $n) (i32.const 77)) (local.get $b) (local.get $i) (local.get $m)))
    (call $held (local.get $b) (local.get $r)))
  (func (export "before_all") (result i64) (local $a (ref null $i32)) (local $b (ref null $i32)) (local $lo i32) (local $n i32) (local $h i64)
    (loop $o
      (local.set $n (i32.const 1))
      (local.set $a (call $ints (i32.const 47) (i32.const 77)))
      (local.set $b (call $ints (i32.const 47) (i32.const 5000)))
      (loop $l
        (local.set $h (call $mix (local.get $h) (call $before (local.get $a) (local.get $b) (local.get $lo) (i32.sub (i32.add (local.get $lo) (local.get $n)) (i32.const 1)))))
        (br_if $l (i32.le_s (local.tee $n (i32.add (local.get $n) (i32.const 1))) (i32.const 40))))
      (local.set $h (call $held (local.get $b) (local.get $h)))
      (br_if $o (i32.le_s (local.tee $lo (i32.add (i32.mul (local.get $lo) (i32.const 6)) (i32.const 1))) (i32.const 7))))
    (local.get $h))
  (func $plus3 (param $a (ref null $i32)) (param $b (ref null $i32)) (param $i i32) (param $m i32) (result i64)
    (local $s i32) (local $c i32) (local $k i32)
    (loop $l
      (local.set $s (i32.add (local.get $s) (array.get $i32 (local.get $a) (local.get $i))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.ne (i32.add (local.get $i) (i32.const 3)) (local.get $m))))
    (i64.xor (i64.extend_i32_u (i32.add (local.get $s) (local.get $k))) (i64.mul (i64.extend_i32_s (local.get $i)) (i64.const 0x100000001B3))))
  (func (export "plus3") (param $n i32) (param $i i32) (param $m i32) (result i64) (local $b (ref null $i32)) (local $r i64)
    (local.set $b (call $ints (local.get $n) (i32.const 5000)))
    (local.set $r (call $plus3 (call $ints (local.get $n) (i32.const 77)) (local.get $b) (local.get $i) (local.get $m)))
    (call $held (local.get $b) (local.get $r)))
  (func $round (param $a (ref null $i32)) (param $b (ref null $i32)) (param $i i32) (param $m i32) (result i64)
    (local $s i32) (local $c i32) (local $k i32)
    (block $x (loop $l
      (br_if $x (i32.eqz (i32.ne (local.get $i) (local.get $m))))
      (local.set $s (i32.add (local.get $s) (array.get $i32 (local.get $a) (local.get $i))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (i32.add (local.get $s) (local.get $k))) (i64.mul (i64.extend_i32_s (local.get $i)) (i64.const 0x100000001B3))))
  (func (export "round") (param $n i32) (param $i i32) (param $m i32) (result i64) (local $b (ref null $i32)) (local $r i64)
    (local.set $b (call $ints (local.get $n) (i32.const 5000)))
    (local.set $r (call $round (call $ints (local.get $n) (i32.const 77)) (local.get $b) (local.get $i) (local.get $m)))
    (call $held (local.get $b) (local.get $r)))
  (func (export "round_all") (result i64) (local $a (ref null $i32)) (local $b (ref null $i32)) (local $lo i32) (local $n i32) (local $h i64)
    (loop $o
      (local.set $n (i32.const 1))
      (local.set $a (call $ints (i32.const 47) (i32.const 77)))
      (local.set $b (call $ints (i32.const 47) (i32.const 5000)))
      (loop $l
        (local.set $h (call $mix (local.get $h) (call $round (local.get $a) (local.get $b) (local.get $lo) (i32.add (i32.sub (i32.add (local.get $lo) (local.get $n)) (i32.const 1)) (i32.const 1)))))
        (br_if $l (i32.le_s (local.tee $n (i32.add (local.get $n) (i32.const 1))) (i32.const 40))))
      (local.set $h (call $held (local.get $b) (local.get $h)))
      (br_if $o (i32.le_s (local.tee $lo (i32.add (i32.mul (local.get $lo) (i32.const 6)) (i32.const 1))) (i32.const 7))))
    (local.get $h))
  (func $downto (param $a (ref null $i32)) (param $b (ref null $i32)) (param $i i32) (param $m i32) (result i64)
    (local $s i32) (local $c i32) (local $k i32)
    (loop $l
      (local.set $c (local.get $i))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (local.set $s (i32.add (local.get $s) (array.get $i32 (local.get $a) (local.get $c))))
      (br_if $l (i32.ne (local.get $c) (local.get $m))))
    (i64.xor (i64.extend_i32_u (i32.add (local.get $s) (local.get $k))) (i64.mul (i64.extend_i32_s (local.get $i)) (i64.const 0x100000001B3))))
  (func (export "downto") (param $n i32) (param $i i32) (param $m i32) (result i64) (local $b (ref null $i32)) (local $r i64)
    (local.set $b (call $ints (local.get $n) (i32.const 5000)))
    (local.set $r (call $downto (call $ints (local.get $n) (i32.const 77)) (local.get $b) (local.get $i) (local.get $m)))
    (call $held (local.get $b) (local.get $r)))
  (func (export "downto_all") (result i64) (local $a (ref null $i32)) (local $b (ref null $i32)) (local $lo i32) (local $n i32) (local $h i64)
    (loop $o
      (local.set $n (i32.const 1))
      (local.set $a (call $ints (i32.const 47) (i32.const 77)))
      (local.set $b (call $ints (i32.const 47) (i32.const 5000)))
      (loop $l
        (local.set $h (call $mix (local.get $h) (call $downto (local.get $a) (local.get $b) (i32.sub (i32.add (local.get $lo) (local.get $n)) (i32.const 1)) (local.get $lo))))
        (br_if $l (i32.le_s (local.tee $n (i32.add (local.get $n) (i32.const 1))) (i32.const 40))))
      (local.set $h (call $held (local.get $b) (local.get $h)))
      (br_if $o (i32.le_s (local.tee $lo (i32.add (i32.mul (local.get $lo) (i32.const 6)) (i32.const 1))) (i32.const 7))))
    (local.get $h))
  (func $down (param $a (ref null $i32)) (param $b (ref null $i32)) (param $i i32) (param $m i32) (result i64)
    (local $s i32) (local $c i32) (local $k i32)
    (loop $l
      (local.set $s (i32.add (local.get $s) (array.get $i32 (local.get $a) (local.get $i))))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br_if $l (i32.ne (local.get $i) (local.get $m))))
    (i64.xor (i64.extend_i32_u (i32.add (local.get $s) (local.get $k))) (i64.mul (i64.extend_i32_s (local.get $i)) (i64.const 0x100000001B3))))
  (func (export "down") (param $n i32) (param $i i32) (param $m i32) (result i64) (local $b (ref null $i32)) (local $r i64)
    (local.set $b (call $ints (local.get $n) (i32.const 5000)))
    (local.set $r (call $down (call $ints (local.get $n) (i32.const 77)) (local.get $b) (local.get $i) (local.get $m)))
    (call $held (local.get $b) (local.get $r)))
  (func (export "down_all") (result i64) (local $a (ref null $i32)) (local $b (ref null $i32)) (local $lo i32) (local $n i32) (local $h i64)
    (loop $o
      (local.set $n (i32.const 1))
      (local.set $a (call $ints (i32.const 47) (i32.const 77)))
      (local.set $b (call $ints (i32.const 47) (i32.const 5000)))
      (loop $l
        (local.set $h (call $mix (local.get $h) (call $down (local.get $a) (local.get $b) (i32.sub (i32.add (local.get $lo) (local.get $n)) (i32.const 1)) (i32.sub (local.get $lo) (i32.const 1)))))
        (br_if $l (i32.le_s (local.tee $n (i32.add (local.get $n) (i32.const 1))) (i32.const 40))))
      (local.set $h (call $held (local.get $b) (local.get $h)))
      (br_if $o (i32.le_s (local.tee $lo (i32.add (i32.mul (local.get $lo) (i32.const 6)) (i32.const 1))) (i32.const 7))))
    (local.get $h))
  (func $down_leave (param $a (ref null $i32)) (param $b (ref null $i32)) (param $i i32) (param $m i32) (result i64)
    (local $s i32) (local $c i32) (local $k i32)
    (block $x (loop $l
      (local.set $s (i32.add (local.get $s) (array.get $i32 (local.get $a) (local.get $i))))
      (br_if $x (i32.eqz (i32.ne (local.get $i) (local.get $m))))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (i32.add (local.get $s) (local.get $k))) (i64.mul (i64.extend_i32_s (local.get $i)) (i64.const 0x100000001B3))))
  (func (export "down_leave") (param $n i32) (param $i i32) (param $m i32) (result i64) (local $b (ref null $i32)) (local $r i64)
    (local.set $b (call $ints (local.get $n) (i32.const 5000)))
    (local.set $r (call $down_leave (call $ints (local.get $n) (i32.const 77)) (local.get $b) (local.get $i) (local.get $m)))
    (call $held (local.get $b) (local.get $r)))
  (func (export "down_leave_all") (result i64) (local $a (ref null $i32)) (local $b (ref null $i32)) (local $lo i32) (local $n i32) (local $h i64)
    (loop $o
      (local.set $n (i32.const 1))
      (local.set $a (call $ints (i32.const 47) (i32.const 77)))
      (local.set $b (call $ints (i32.const 47) (i32.const 5000)))
      (loop $l
        (local.set $h (call $mix (local.get $h) (call $down_leave (local.get $a) (local.get $b) (i32.sub (i32.add (local.get $lo) (local.get $n)) (i32.const 1)) (local.get $lo))))
        (br_if $l (i32.le_s (local.tee $n (i32.add (local.get $n) (i32.const 1))) (i32.const 40))))
      (local.set $h (call $held (local.get $b) (local.get $h)))
      (br_if $o (i32.le_s (local.tee $lo (i32.add (i32.mul (local.get $lo) (i32.const 6)) (i32.const 1))) (i32.const 7))))
    (local.get $h))
  (func $down_before (param $a (ref null $i32)) (param $b (ref null $i32)) (param $i i32) (param $m i32) (result i64)
    (local $s i32) (local $c i32) (local $k i32)
    (loop $l
      (local.set $c (local.get $i))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (local.set $s (i32.add (local.get $s) (array.get $i32 (local.get $a) (local.get $c))))
      (br_if $l (i32.gt_s (local.get $c) (local.get $m))))
    (i64.xor (i64.extend_i32_u (i32.add (local.get $s) (local.get $k))) (i64.mul (i64.extend_i32_s (local.get $i)) (i64.const 0x100000001B3))))
  (func (export "down_before") (param $n i32) (param $i i32) (param $m i32) (result i64) (local $b (ref null $i32)) (local $r i64)
    (local.set $b (call $ints (local.get $n) (i32.const 5000)))
    (local.set $r (call $down_before (call $ints (local.get $n) (i32.const 77)) (local.get $b) (local.get $i) (local.get $m)))
    (call $held (local.get $b) (local.get $r)))
  (func (export "down_before_all") (result i64) (local $a (ref null $i32)) (local $b (ref null $i32)) (local $lo i32) (local $n i32) (local $h i64)
    (loop $o
      (local.set $n (i32.const 1))
      (local.set $a (call $ints (i32.const 47) (i32.const 77)))
      (local.set $b (call $ints (i32.const 47) (i32.const 5000)))
      (loop $l
        (local.set $h (call $mix (local.get $h) (call $down_before (local.get $a) (local.get $b) (i32.sub (i32.add (local.get $lo) (local.get $n)) (i32.const 1)) (local.get $lo))))
        (br_if $l (i32.le_s (local.tee $n (i32.add (local.get $n) (i32.const 1))) (i32.const 40))))
      (local.set $h (call $held (local.get $b) (local.get $h)))
      (br_if $o (i32.le_s (local.tee $lo (i32.add (i32.mul (local.get $lo) (i32.const 6)) (i32.const 1))) (i32.const 7))))
    (local.get $h))
  (func $while (param $a (ref null $i32)) (param $b (ref null $i32)) (param $i i32) (param $m i32) (result i64)
    (local $s i32) (local $c i32) (local $k i32)
    (loop $l
      (local.set $s (i32.add (local.get $s) (array.get $i32 (local.get $a) (i32.add (local.get $i) (i32.const -1)))))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br_if $l (local.get $i)))
    (i64.xor (i64.extend_i32_u (i32.add (local.get $s) (local.get $k))) (i64.mul (i64.extend_i32_s (local.get $i)) (i64.const 0x100000001B3))))
  (func (export "while") (param $n i32) (param $i i32) (param $m i32) (result i64) (local $b (ref null $i32)) (local $r i64)
    (local.set $b (call $ints (local.get $n) (i32.const 5000)))
    (local.set $r (call $while (call $ints (local.get $n) (i32.const 77)) (local.get $b) (local.get $i) (local.get $m)))
    (call $held (local.get $b) (local.get $r)))
  (func $postdec (param $a (ref null $i32)) (param $b (ref null $i32)) (param $i i32) (param $m i32) (result i64)
    (local $s i32) (local $c i32) (local $k i32)
    (loop $l
      (local.set $c (local.get $i))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (local.set $s (i32.add (local.get $s) (array.get $i32 (local.get $a) (local.get $c))))
      (br_if $l (local.get $c)))
    (i64.xor (i64.extend_i32_u (i32.add (local.get $s) (local.get $k))) (i64.mul (i64.extend_i32_s (local.get $i)) (i64.const 0x100000001B3))))
  (func (export "postdec") (param $n i32) (param $i i32) (param $m i32) (result i64) (local $b (ref null $i32)) (local $r i64)
    (local.set $b (call $ints (local.get $n) (i32.const 5000)))
    (local.set $r (call $postdec (call $ints (local.get $n) (i32.const 77)) (local.get $b) (local.get $i) (local.get $m)))
    (call $held (local.get $b) (local.get $r)))
  (func $incl64 (param $a (ref null $i32)) (param $b (ref null $i32)) (param $i i64) (param $m i64) (result i64)
    (local $s i32) (local $c i64) (local $k i32)
    (loop $l
      (local.set $c (local.get $i))
      (local.set $i (i64.add (local.get $i) (i64.const 1)))
      (local.set $s (i32.add (local.get $s) (array.get $i32 (local.get $a) (i32.wrap_i64 (local.get $c)))))
      (br_if $l (i64.ne (local.get $c) (local.get $m))))
    (i64.xor (i64.extend_i32_u (i32.add (local.get $s) (local.get $k))) (i64.mul (local.get $i) (i64.const 0x100000001B3))))
  (func (export "incl64") (param $n i32) (param $i i64) (param $m i64) (result i64) (local $b (ref null $i32)) (local $r i64)
    (local.set $b (call $ints (local.get $n) (i32.const 5000)))
    (local.set $r (call $incl64 (call $ints (local.get $n) (i32.const 77)) (local.get $b) (local.get $i) (local.get $m)))
    (call $held (local.get $b) (local.get $r)))
  (func (export "incl64_all") (result i64) (local $a (ref null $i32)) (local $b (ref null $i32)) (local $lo i32) (local $n i32) (local $h i64)
    (loop $o
      (local.set $n (i32.const 1))
      (local.set $a (call $ints (i32.const 47) (i32.const 77)))
      (local.set $b (call $ints (i32.const 47) (i32.const 5000)))
      (loop $l
        (local.set $h (call $mix (local.get $h) (call $incl64 (local.get $a) (local.get $b) (i64.extend_i32_s (local.get $lo)) (i64.extend_i32_s (i32.sub (i32.add (local.get $lo) (local.get $n)) (i32.const 1))))))
        (br_if $l (i32.le_s (local.tee $n (i32.add (local.get $n) (i32.const 1))) (i32.const 40))))
      (local.set $h (call $held (local.get $b) (local.get $h)))
      (br_if $o (i32.le_s (local.tee $lo (i32.add (i32.mul (local.get $lo) (i32.const 6)) (i32.const 1))) (i32.const 7))))
    (local.get $h))
  (func $excl64 (param $a (ref null $i32)) (param $b (ref null $i32)) (param $i i64) (param $m i64) (result i64)
    (local $s i32) (local $c i64) (local $k i32)
    (loop $l
      (local.set $s (i32.add (local.get $s) (array.get $i32 (local.get $a) (i32.wrap_i64 (local.get $i)))))
      (local.set $i (i64.add (local.get $i) (i64.const 1)))
      (br_if $l (i64.ne (local.get $i) (local.get $m))))
    (i64.xor (i64.extend_i32_u (i32.add (local.get $s) (local.get $k))) (i64.mul (local.get $i) (i64.const 0x100000001B3))))
  (func (export "excl64") (param $n i32) (param $i i64) (param $m i64) (result i64) (local $b (ref null $i32)) (local $r i64)
    (local.set $b (call $ints (local.get $n) (i32.const 5000)))
    (local.set $r (call $excl64 (call $ints (local.get $n) (i32.const 77)) (local.get $b) (local.get $i) (local.get $m)))
    (call $held (local.get $b) (local.get $r)))
  (func (export "excl64_all") (result i64) (local $a (ref null $i32)) (local $b (ref null $i32)) (local $lo i32) (local $n i32) (local $h i64)
    (loop $o
      (local.set $n (i32.const 1))
      (local.set $a (call $ints (i32.const 47) (i32.const 77)))
      (local.set $b (call $ints (i32.const 47) (i32.const 5000)))
      (loop $l
        (local.set $h (call $mix (local.get $h) (call $excl64 (local.get $a) (local.get $b) (i64.extend_i32_s (local.get $lo)) (i64.extend_i32_s (i32.add (i32.sub (i32.add (local.get $lo) (local.get $n)) (i32.const 1)) (i32.const 1))))))
        (br_if $l (i32.le_s (local.tee $n (i32.add (local.get $n) (i32.const 1))) (i32.const 40))))
      (local.set $h (call $held (local.get $b) (local.get $h)))
      (br_if $o (i32.le_s (local.tee $lo (i32.add (i32.mul (local.get $lo) (i32.const 6)) (i32.const 1))) (i32.const 7))))
    (local.get $h))
  (func $downto64 (param $a (ref null $i32)) (param $b (ref null $i32)) (param $i i64) (param $m i64) (result i64)
    (local $s i32) (local $c i64) (local $k i32)
    (loop $l
      (local.set $c (local.get $i))
      (local.set $i (i64.sub (local.get $i) (i64.const 1)))
      (local.set $s (i32.add (local.get $s) (array.get $i32 (local.get $a) (i32.wrap_i64 (local.get $c)))))
      (br_if $l (i64.ne (local.get $c) (local.get $m))))
    (i64.xor (i64.extend_i32_u (i32.add (local.get $s) (local.get $k))) (i64.mul (i64.add (local.get $i) (i64.mul (local.get $c) (i64.const 1000003))) (i64.const 0x100000001B3))))
  (func (export "downto64") (param $n i32) (param $i i64) (param $m i64) (result i64) (local $b (ref null $i32)) (local $r i64)
    (local.set $b (call $ints (local.get $n) (i32.const 5000)))
    (local.set $r (call $downto64 (call $ints (local.get $n) (i32.const 77)) (local.get $b) (local.get $i) (local.get $m)))
    (call $held (local.get $b) (local.get $r)))
  (func (export "downto64_all") (result i64) (local $a (ref null $i32)) (local $b (ref null $i32)) (local $lo i32) (local $n i32) (local $h i64)
    (loop $o
      (local.set $n (i32.const 1))
      (local.set $a (call $ints (i32.const 47) (i32.const 77)))
      (local.set $b (call $ints (i32.const 47) (i32.const 5000)))
      (loop $l
        (local.set $h (call $mix (local.get $h) (call $downto64 (local.get $a) (local.get $b) (i64.extend_i32_s (i32.sub (i32.add (local.get $lo) (local.get $n)) (i32.const 1))) (i64.extend_i32_s (local.get $lo)))))
        (br_if $l (i32.le_s (local.tee $n (i32.add (local.get $n) (i32.const 1))) (i32.const 40))))
      (local.set $h (call $held (local.get $b) (local.get $h)))
      (br_if $o (i32.le_s (local.tee $lo (i32.add (i32.mul (local.get $lo) (i32.const 6)) (i32.const 1))) (i32.const 7))))
    (local.get $h))
  (func $ahead64 (param $a (ref null $i32)) (param $b (ref null $i32)) (param $i i64) (param $m i64) (result i64)
    (local $s i32) (local $c i64) (local $k i32)
    (loop $l
      (local.set $s (i32.add (local.get $s) (array.get $i32 (local.get $a) (i32.wrap_i64 (i64.add (local.get $i) (i64.const 1))))))
      (local.set $i (i64.add (local.get $i) (i64.const 1)))
      (br_if $l (i64.ne (local.get $i) (local.get $m))))
    (i64.xor (i64.extend_i32_u (i32.add (local.get $s) (local.get $k))) (i64.mul (local.get $i) (i64.const 0x100000001B3))))
  (func (export "ahead64") (param $n i32) (param $i i64) (param $m i64) (result i64) (local $b (ref null $i32)) (local $r i64)
    (local.set $b (call $ints (local.get $n) (i32.const 5000)))
    (local.set $r (call $ahead64 (call $ints (local.get $n) (i32.const 77)) (local.get $b) (local.get $i) (local.get $m)))
    (call $held (local.get $b) (local.get $r)))
  (func $while64 (param $a (ref null $i32)) (param $b (ref null $i32)) (param $i i64) (param $m i64) (result i64)
    (local $s i32) (local $c i64) (local $k i32)
    (loop $l
      (local.set $s (i32.add (local.get $s) (array.get $i32 (local.get $a) (i32.wrap_i64 (i64.add (local.get $i) (i64.const -1))))))
      (local.set $i (i64.sub (local.get $i) (i64.const 1)))
      (br_if $l (i32.eqz (i64.eqz (local.get $i)))))
    (i64.xor (i64.extend_i32_u (i32.add (local.get $s) (local.get $k))) (i64.mul (local.get $i) (i64.const 0x100000001B3))))
  (func (export "while64") (param $n i32) (param $i i64) (param $m i64) (result i64) (local $b (ref null $i32)) (local $r i64)
    (local.set $b (call $ints (local.get $n) (i32.const 5000)))
    (local.set $r (call $while64 (call $ints (local.get $n) (i32.const 77)) (local.get $b) (local.get $i) (local.get $m)))
    (call $held (local.get $b) (local.get $r)))
  (func $window (param $a (ref null $i32)) (param $b (ref null $i32)) (param $i i32) (param $m i32) (result i64)
    (local $s i32) (local $c i32) (local $k i32)
    (loop $l
      (local.set $c (local.get $i))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (local.set $s (i32.add (local.get $s) (array.get $i32 (local.get $a) (i32.sub (local.get $c) (i32.const 1))))) (local.set $s (i32.add (local.get $s) (array.get $i32 (local.get $a) (local.get $c)))) (local.set $s (i32.add (local.get $s) (array.get $i32 (local.get $a) (i32.add (local.get $c) (i32.const 1)))))
      (br_if $l (i32.ne (local.get $m) (local.get $c))))
    (i64.xor (i64.extend_i32_u (i32.add (local.get $s) (local.get $k))) (i64.mul (i64.extend_i32_s (local.get $i)) (i64.const 0x100000001B3))))
  (func (export "window") (param $n i32) (param $i i32) (param $m i32) (result i64) (local $b (ref null $i32)) (local $r i64)
    (local.set $b (call $ints (local.get $n) (i32.const 5000)))
    (local.set $r (call $window (call $ints (local.get $n) (i32.const 77)) (local.get $b) (local.get $i) (local.get $m)))
    (call $held (local.get $b) (local.get $r)))
  (func $write (param $a (ref null $i32)) (param $b (ref null $i32)) (param $i i32) (param $m i32) (result i64)
    (local $s i32) (local $c i32) (local $k i32)
    (loop $l
      (local.set $c (local.get $i))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (array.set $i32 (local.get $b) (local.get $c) (i32.xor (array.get $i32 (local.get $a) (local.get $c)) (i32.const 5)))
      (br_if $l (i32.ne (local.get $c) (local.get $m))))
    (i64.xor (i64.extend_i32_u (i32.add (local.get $s) (local.get $k))) (i64.mul (i64.extend_i32_s (local.get $i)) (i64.const 0x100000001B3))))
  (func (export "write") (param $n i32) (param $i i32) (param $m i32) (result i64) (local $b (ref null $i32)) (local $r i64)
    (local.set $b (call $ints (local.get $n) (i32.const 5000)))
    (local.set $r (call $write (call $ints (local.get $n) (i32.const 77)) (local.get $b) (local.get $i) (local.get $m)))
    (call $held (local.get $b) (local.get $r)))
  (func (export "write_all") (result i64) (local $a (ref null $i32)) (local $b (ref null $i32)) (local $lo i32) (local $n i32) (local $h i64)
    (loop $o
      (local.set $n (i32.const 1))
      (local.set $a (call $ints (i32.const 47) (i32.const 77)))
      (local.set $b (call $ints (i32.const 47) (i32.const 5000)))
      (loop $l
        (local.set $h (call $mix (local.get $h) (call $write (local.get $a) (local.get $b) (local.get $lo) (i32.sub (i32.add (local.get $lo) (local.get $n)) (i32.const 1)))))
        (br_if $l (i32.le_s (local.tee $n (i32.add (local.get $n) (i32.const 1))) (i32.const 40))))
      (local.set $h (call $held (local.get $b) (local.get $h)))
      (br_if $o (i32.le_s (local.tee $lo (i32.add (i32.mul (local.get $lo) (i32.const 6)) (i32.const 1))) (i32.const 7))))
    (local.get $h))
  (func $found (param $a (ref null $i32)) (param $b (ref null $i32)) (param $i i32) (param $m i32) (result i64)
    (local $s i32) (local $c i32) (local $k i32)
    (block $x (loop $l
      (local.set $s (i32.add (local.get $s) (array.get $i32 (local.get $a) (local.get $i))))
      (br_if $x (i32.eq (local.get $s) (i32.const 2494358641)))
      (br_if $x (i32.eqz (i32.ne (local.get $i) (local.get $m))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (i32.add (local.get $s) (local.get $k))) (i64.mul (i64.extend_i32_s (local.get $i)) (i64.const 0x100000001B3))))
  (func (export "found") (param $n i32) (param $i i32) (param $m i32) (result i64) (local $b (ref null $i32)) (local $r i64)
    (local.set $b (call $ints (local.get $n) (i32.const 5000)))
    (local.set $r (call $found (call $ints (local.get $n) (i32.const 77)) (local.get $b) (local.get $i) (local.get $m)))
    (call $held (local.get $b) (local.get $r)))
  (func (export "found_all") (result i64) (local $a (ref null $i32)) (local $b (ref null $i32)) (local $lo i32) (local $n i32) (local $h i64)
    (loop $o
      (local.set $n (i32.const 1))
      (local.set $a (call $ints (i32.const 47) (i32.const 77)))
      (local.set $b (call $ints (i32.const 47) (i32.const 5000)))
      (loop $l
        (local.set $h (call $mix (local.get $h) (call $found (local.get $a) (local.get $b) (local.get $lo) (i32.sub (i32.add (local.get $lo) (local.get $n)) (i32.const 1)))))
        (br_if $l (i32.le_s (local.tee $n (i32.add (local.get $n) (i32.const 1))) (i32.const 40))))
      (local.set $h (call $held (local.get $b) (local.get $h)))
      (br_if $o (i32.le_s (local.tee $lo (i32.add (i32.mul (local.get $lo) (i32.const 6)) (i32.const 1))) (i32.const 7))))
    (local.get $h))
  (func $pair (param $a (ref null $i32)) (param $b (ref null $i32)) (param $i i32) (param $m i32) (result i64)
    (local $s i32) (local $c i32) (local $k i32)
    (local.set $k (i32.const 2))
      (loop $l
      (local.set $c (local.get $i))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (array.set $i32 (local.get $b) (local.get $k) (array.get $i32 (local.get $a) (local.get $c))) (local.set $k (i32.add (local.get $k) (i32.const 1)))
      (br_if $l (i32.ne (local.get $c) (local.get $m))))
    (i64.xor (i64.extend_i32_u (i32.add (local.get $s) (local.get $k))) (i64.mul (i64.extend_i32_s (local.get $i)) (i64.const 0x100000001B3))))
  (func (export "pair") (param $n i32) (param $i i32) (param $m i32) (result i64) (local $b (ref null $i32)) (local $r i64)
    (local.set $b (call $ints (local.get $n) (i32.const 5000)))
    (local.set $r (call $pair (call $ints (local.get $n) (i32.const 77)) (local.get $b) (local.get $i) (local.get $m)))
    (call $held (local.get $b) (local.get $r)))
  (func $shift (param $a (ref null $i32)) (param $b (ref null $i32)) (param $i i32) (param $m i32) (result i64)
    (local $s i32) (local $c i32) (local $k i32)
    (local.set $k (i32.shr_u (array.len (local.get $a)) (i32.const 1)))
      (loop $l
      (local.set $c (local.get $i))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (array.set $i32 (local.get $b) (i32.add (local.get $c) (local.get $k)) (array.get $i32 (local.get $a) (local.get $c)))
      (br_if $l (i32.ne (local.get $c) (local.get $m))))
    (i64.xor (i64.extend_i32_u (i32.add (local.get $s) (local.get $k))) (i64.mul (i64.extend_i32_s (local.get $i)) (i64.const 0x100000001B3))))
  (func (export "shift") (param $n i32) (param $i i32) (param $m i32) (result i64) (local $b (ref null $i32)) (local $r i64)
    (local.set $b (call $ints (local.get $n) (i32.const 5000)))
    (local.set $r (call $shift (call $ints (local.get $n) (i32.const 77)) (local.get $b) (local.get $i) (local.get $m)))
    (call $held (local.get $b) (local.get $r)))
  (func $both (param $a (ref null $i32)) (param $b (ref null $i32)) (param $i i32) (param $m i32) (result i64)
    (local $s i32) (local $c i32) (local $k i32)
    (block $x (loop $l
      (local.set $s (i32.add (local.get $s) (array.get $i32 (local.get $a) (i32.add (local.get $i) (i32.const 4)))))
      (br_if $x (i32.eqz (i32.ne (local.get $i) (local.get $m))))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br_if $x (i32.eqz (local.get $i)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (i32.add (local.get $s) (local.get $k))) (i64.mul (i64.extend_i32_s (local.get $i)) (i64.const 0x100000001B3))))
  (func (export "both") (param $n i32) (param $i i32) (param $m i32) (result i64) (local $b (ref null $i32)) (local $r i64)
    (local.set $b (call $ints (local.get $n) (i32.const 5000)))
    (local.set $r (call $both (call $ints (local.get $n) (i32.const 77)) (local.get $b) (local.get $i) (local.get $m)))
    (call $held (local.get $b) (local.get $r)))
  (func $early (param $a (ref null $i32)) (param $b (ref null $i32)) (param $i i32) (param $m i32) (result i64)
    (local $s i32) (local $c i32) (local $k i32)
    (block $x (loop $l
      (local.set $s (i32.add (local.get $s) (array.get $i32 (local.get $a) (local.get $i))))
      (br_if $x (i32.eqz (i32.ne (local.get $s) (i32.const 7))))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br_if $l (local.get $i)) (br $x)
      (br $l)))
    (i64.xor (i64.extend_i32_u (i32.add (local.get $s) (local.get $k))) (i64.mul (i64.extend_i32_s (local.get $i)) (i64.const 0x100000001B3))))
  (func (export "early") (param $n i32) (param $i i32) (param $m i32) (result i64) (local $b (ref null $i32)) (local $r i64)
    (local.set $b (call $ints (local.get $n) (i32.const 5000)))
    (local.set $r (call $early (call $ints (local.get $n) (i32.const 77)) (local.get $b) (local.get $i) (local.get $m)))
    (call $held (local.get $b) (local.get $r)))
  (func $either64 (param $a (ref null $i32)) (param $b (ref null $i32)) (param $i i64) (param $m i64) (result i64)
    (local $s i32) (local $c i64) (local $k i32)
    (loop $l
      (local.set $c (local.get $i))
      (local.set $i (i64.add (local.get $i) (i64.const 1)))
      (local.set $s (i32.add (local.get $s) (array.get $i32 (local.get $a) (i32.add (i32.wrap_i64 (local.get $i)) (i32.const 1)))))
      (br_if $l (i64.ne (local.get $c) (local.get $m))))
    (i64.xor (i64.extend_i32_u (i32.add (local.get $s) (local.get $k))) (i64.mul (local.get $i) (i64.const 0x100000001B3))))
  (func (export "either64") (param $n i32) (param $i i64) (param $m i64) (result i64) (local $b (ref null $i32)) (local $r i64)
    (local.set $b (call $ints (local.get $n) (i32.const 5000)))
    (local.set $r (call $either64 (call $ints (local.get $n) (i32.const 77)) (local.get $b) (local.get $i) (local.get $m)))
    (call $held (local.get $b) (local.get $r)))
  (func $last (param $a (ref null $i32)) (param $b (ref null $i32)) (param $i i32) (param $m i32) (result i64)
    (local $s i32) (local $c i32) (local $k i32)
    (loop $l
      (local.set $c (local.get $i))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (local.set $s (i32.add (local.get $s) (array.get $i32 (local.get $a) (i32.add (local.get $c) (i32.const -2147483645)))))
      (br_if $l (i32.ne (local.get $c) (local.get $m))))
    (i64.xor (i64.extend_i32_u (i32.add (local.get $s) (local.get $k))) (i64.mul (i64.extend_i32_s (local.get $i)) (i64.const 0x100000001B3))))
  (func (export "last") (param $n i32) (param $i i32) (param $m i32) (result i64) (local $b (ref null $i32)) (local $r i64)
    (local.set $b (call $ints (local.get $n) (i32.const 5000)))
    (local.set $r (call $last (call $ints (local.get $n) (i32.const 77)) (local.get $b) (local.get $i) (local.get $m)))
    (call $held (local.get $b) (local.get $r)))
  (func $over (param $a (ref null $i32)) (param $b (ref null $i32)) (param $i i32) (param $m i32) (result i64)
    (local $s i32) (local $c i32) (local $k i32)
    (loop $l
      (local.set $s (i32.add (local.get $s) (array.get $i32 (local.get $a) (i32.add (local.get $i) (i32.const -2147483645)))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.ne (local.get $i) (local.get $m))))
    (i64.xor (i64.extend_i32_u (i32.add (local.get $s) (local.get $k))) (i64.mul (i64.extend_i32_s (local.get $i)) (i64.const 0x100000001B3))))
  (func (export "over") (param $n i32) (param $i i32) (param $m i32) (result i64) (local $b (ref null $i32)) (local $r i64)
    (local.set $b (call $ints (local.get $n) (i32.const 5000)))
    (local.set $r (call $over (call $ints (local.get $n) (i32.const 77)) (local.get $b) (local.get $i) (local.get $m)))
    (call $held (local.get $b) (local.get $r)))
  (func $least (param $a (ref null $i32)) (param $b (ref null $i32)) (param $i i32) (param $m i32) (result i64)
    (local $s i32) (local $c i32) (local $k i32)
    (loop $l
      (local.set $c (local.get $i))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (local.set $s (i32.add (local.get $s) (array.get $i32 (local.get $a) (i32.add (local.get $c) (i32.const -2147483648)))))
      (br_if $l (i32.ne (local.get $c) (local.get $m))))
    (i64.xor (i64.extend_i32_u (i32.add (local.get $s) (local.get $k))) (i64.mul (i64.extend_i32_s (local.get $i)) (i64.const 0x100000001B3))))
  (func (export "least") (param $n i32) (param $i i32) (param $m i32) (result i64) (local $b (ref null $i32)) (local $r i64)
    (local.set $b (call $ints (local.get $n) (i32.const 5000)))
    (local.set $r (call $least (call $ints (local.get $n) (i32.const 77)) (local.get $b) (local.get $i) (local.get $m)))
    (call $held (local.get $b) (local.get $r)))
  (func $zero (param $a (ref null $i32)) (param $b (ref null $i32)) (param $i i32) (param $m i32) (result i64)
    (local $s i32) (local $c i32) (local $k i32)
    (loop $l
      (local.set $s (i32.add (local.get $s) (array.get $i32 (local.get $a) (i32.add (local.get $i) (i32.const 3)))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.ne (local.get $i) (local.get $m))))
    (i64.xor (i64.extend_i32_u (i32.add (local.get $s) (local.get $k))) (i64.mul (i64.extend_i32_s (local.get $i)) (i64.const 0x100000001B3))))
  (func (export "zero") (param $n i32) (param $i i32) (param $m i32) (result i64) (local $b (ref null $i32)) (local $r i64)
    (local.set $b (call $ints (local.get $n) (i32.const 5000)))
    (local.set $r (call $zero (call $ints (local.get $n) (i32.const 77)) (local.get $b) (local.get $i) (local.get $m)))
    (call $held (local.get $b) (local.get $r)))
  (func $step2 (param $a (ref null $i32)) (param $b (ref null $i32)) (param $i i32) (param $m i32) (result i64)
    (local $s i32) (local $c i32) (local $k i32)
    (loop $l
      (local.set $c (local.get $i))
      (local.set $i (i32.add (local.get $i) (i32.const 2)))
      (local.set $s (i32.add (local.get $s) (array.get $i32 (local.get $a) (local.get $c))))
      (br_if $l (i32.ne (local.get $c) (local.get $m))))
    (i64.xor (i64.extend_i32_u (i32.add (local.get $s) (local.get $k))) (i64.mul (i64.extend_i32_s (local.get $i)) (i64.const 0x100000001B3))))
  (func (export "step2") (param $n i32) (param $i i32) (param $m i32) (result i64) (local $b (ref null $i32)) (local $r i64)
    (local.set $b (call $ints (local.get $n) (i32.const 5000)))
    (local.set $r (call $step2 (call $ints (local.get $n) (i32.const 77)) (local.get $b) (local.get $i) (local.get $m)))
    (call $held (local.get $b) (local.get $r)))
  (func $below (param $a (ref null $i32)) (param $b (ref null $i32)) (param $i i32) (param $m i32) (result i64)
    (local $s i32) (local $c i32) (local $k i32)
    (loop $l
      (local.set $c (local.get $i))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (local.set $s (i32.add (local.get $s) (array.get $i32 (local.get $a) (i32.add (local.get $c) (i32.const 1)))))
      (br_if $l (i32.lt_u (local.get $c) (local.get $m))))
    (i64.xor (i64.extend_i32_u (i32.add (local.get $s) (local.get $k))) (i64.mul (i64.extend_i32_s (local.get $i)) (i64.const 0x100000001B3))))
  (func (export "below") (param $n i32) (param $i i32) (param $m i32) (result i64) (local $b (ref null $i32)) (local $r i64)
    (local.set $b (call $ints (local.get $n) (i32.const 5000)))
    (local.set $r (call $below (call $ints (local.get $n) (i32.const 77)) (local.get $b) (local.get $i) (local.get $m)))
    (call $held (local.get $b) (local.get $r)))
  (func $less3 (param $a (ref null $i32)) (param $b (ref null $i32)) (param $i i32) (param $m i32) (result i64)
    (local $s i32) (local $c i32) (local $k i32)
    (local.set $k (i32.add (array.len (local.get $a)) (i32.const 2147483644)))
      (loop $l
      (local.set $s (i32.add (local.get $s) (array.get $i32 (local.get $a) (i32.add (local.get $i) (local.get $k)))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_s (i32.add (local.get $i) (i32.const 3)) (local.get $m))))
    (i64.xor (i64.extend_i32_u (i32.add (local.get $s) (local.get $k))) (i64.mul (i64.extend_i32_s (local.get $i)) (i64.const 0x100000001B3))))
  (func (export "less3") (param $n i32) (param $i i32) (param $m i32) (result i64) (local $b (ref null $i32)) (local $r i64)
    (local.set $b (call $ints (local.get $n) (i32.const 5000)))
    (local.set $r (call $less3 (call $ints (local.get $n) (i32.const 77)) (local.get $b) (local.get $i) (local.get $m)))
    (call $held (local.get $b) (local.get $r)))
  (func $reads (param $a (ref null $i32)) (param $b (ref null $i32)) (param $i i32) (param $m i32) (result i64)
    (local $s i32) (local $c i32) (local $k i32)
    (block $x (loop $l
      (local.set $s (i32.add (local.get $s) (array.get $i32 (local.get $a) (local.get $i))))
      (br_if $x (i32.eqz (i32.ne (local.get $i) (local.get $m))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (local.set $s (i32.add (local.get $s) (array.get $i32 (local.get $b) (local.get $i))))
      (br $l)))
    (i64.xor (i64.extend_i32_u (i32.add (local.get $s) (local.get $k))) (i64.mul (i64.extend_i32_s (local.get $i)) (i64.const 0x100000001B3))))
  (func (export "reads") (param $n i32) (param $i i32) (param $m i32) (result i64) (local $b (ref null $i32)) (local $r i64)
    (local.set $b (call $ints (local.get $n) (i32.const 5000)))
    (local.set $r (call $reads (call $ints (local.get $n) (i32.const 77)) (local.get $b) (local.get $i) (local.get $m)))
    (call $held (local.get $b) (local.get $r)))
  (func (export "reads_all") (result i64) (local $a (ref null $i32)) (local $b (ref null $i32)) (local $lo i32) (local $n i32) (local $h i64)
    (loop $o
      (local.set $n (i32.const 1))
      (local.set $a (call $ints (i32.const 47) (i32.const 77)))
      (local.set $b (call $ints (i32.const 47) (i32.const 5000)))
      (loop $l
        (local.set $h (call $mix (local.get $h) (call $reads (local.get $a) (local.get $b) (local.get $lo) (i32.sub (i32.add (local.get $lo) (local.get $n)) (i32.const 1)))))
        (br_if $l (i32.le_s (local.tee $n (i32.add (local.get $n) (i32.const 1))) (i32.const 40))))
      (local.set $h (call $held (local.get $b) (local.get $h)))
      (br_if $o (i32.le_s (local.tee $lo (i32.add (i32.mul (local.get $lo) (i32.const 6)) (i32.const 1))) (i32.const 7))))
    (local.get $h))
  (func $some (param $a (ref null $i32)) (param $b (ref null $i32)) (param $i i32) (param $m i32) (result i64)
    (local $s i32) (local $c i32) (local $k i32)
    (block $x (loop $l
      (local.set $s (i32.add (local.get $s) (array.get $i32 (local.get $a) (local.get $i))))
      (if (i32.and (local.get $s) (i32.const 1)) (then (br_if $x (i32.eq (local.get $i) (local.get $m)))) (else (array.set $i32 (local.get $b) (local.get $i) (i32.const 3))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (i32.add (local.get $s) (local.get $k))) (i64.mul (i64.extend_i32_s (local.get $i)) (i64.const 0x100000001B3))))
  (func (export "some") (param $n i32) (param $i i32) (param $m i32) (result i64) (local $b (ref null $i32)) (local $r i64)
    (local.set $b (call $ints (local.get $n) (i32.const 5000)))
    (local.set $r (call $some (call $ints (local.get $n) (i32.const 77)) (local.get $b) (local.get $i) (local.get $m)))
    (call $held (local.get $b) (local.get $r)))
  (func $moves (param $a (ref null $i32)) (param $b (ref null $i32)) (param $i i32) (param $m i32) (result i64)
    (local $s i32) (local $c i32) (local $k i32)
    (loop $l
      (local.set $c (local.get $i))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (local.set $s (i32.add (local.get $s) (array.get $i32 (local.get $a) (local.get $c))))
      (br_if $l (i32.ne (local.get $c) (i32.sub (local.get $m) (i32.and (local.get $s) (i32.const 1))))))
    (i64.xor (i64.extend_i32_u (i32.add (local.get $s) (local.get $k))) (i64.mul (i64.extend_i32_s (local.get $i)) (i64.const 0x100000001B3))))
  (func (export "moves") (param $n i32) (param $i i32) (param $m i32) (result i64) (local $b (ref null $i32)) (local $r i64)
    (local.set $b (call $ints (local.get $n) (i32.const 5000)))
    (local.set $r (call $moves (call $ints (local.get $n) (i32.const 77)) (local.get $b) (local.get $i) (local.get $m)))
    (call $held (local.get $b) (local.get $r)))
  (func $calls (param $a (ref null $i32)) (param $b (ref null $i32)) (param $i i32) (param $m i32) (result i64)
    (local $s i32) (local $c i32) (local $k i32)
    (block $x (loop $l
      (br_if $x (i32.eqz (i32.ne (local.get $i) (local.get $m))))
      (local.set $s (i32.add (local.get $s) (array.get $i32 (local.get $a) (local.get $i))))
      (local.set $s (i32.xor (local.get $s) (i32.wrap_i64 (call $held (local.get $b) (i64.extend_i32_u (local.get $s))))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (i32.add (local.get $s) (local.get $k))) (i64.mul (i64.extend_i32_s (local.get $i)) (i64.const 0x100000001B3))))
  (func (export "calls") (param $n i32) (param $i i32) (param $m i32) (result i64) (local $b (ref null $i32)) (local $r i64)
    (local.set $b (call $ints (local.get $n) (i32.const 5000)))
    (local.set $r (call $calls (call $ints (local.get $n) (i32.const 77)) (local.get $b) (local.get $i) (local.get $m)))
    (call $held (local.get $b) (local.get $r)))
  (func $to_99 (export "to_99") (result i32) (local $a (ref $i32)) (local $i i32) (local $c i32) (local $s i32)
    (local.set $a (array.new_default $i32 (i32.const 100)))
    (array.set $i32 (local.get $a) (i32.const 99) (i32.const 7))
    (local.set $i (i32.const 0))
    (loop $l
      (local.set $c (local.get $i))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (local.set $s (i32.add (local.get $s) (array.get $i32 (local.get $a) (local.get $c))))
      (br_if $l (i32.ne (local.get $c) (i32.const 99))))
    (local.get $s))
  (func $to_100 (export "to_100") (result i32) (local $a (ref $i32)) (local $i i32) (local $c i32) (local $s i32)
    (local.set $a (array.new_default $i32 (i32.const 100)))
    (array.set $i32 (local.get $a) (i32.const 99) (i32.const 7))
    (local.set $i (i32.const 0))
    (loop $l
      (local.set $c (local.get $i))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (local.set $s (i32.add (local.get $s) (array.get $i32 (local.get $a) (local.get $c))))
      (br_if $l (i32.ne (local.get $c) (i32.const 100))))
    (local.get $s))
  (func $at_99 (export "at_99") (result i32) (local $a (ref $i32)) (local $i i32) (local $c i32) (local $s i32)
    (local.set $a (array.new_default $i32 (i32.const 100)))
    (array.set $i32 (local.get $a) (i32.const 99) (i32.const 7))
    (local.set $i (i32.const 99))
    (loop $l
      (local.set $c (local.get $i))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (local.set $s (i32.add (local.get $s) (array.get $i32 (local.get $a) (local.get $c))))
      (br_if $l (i32.ne (local.get $c) (i32.const 99))))
    (local.get $s))
  (func $from_101 (export "from_101") (result i32) (local $a (ref $i32)) (local $i i32) (local $c i32) (local $s i32)
    (local.set $a (array.new_default $i32 (i32.const 100)))
    (array.set $i32 (local.get $a) (i32.const 99) (i32.const 7))
    (local.set $i (i32.const 101))
    (loop $l
      (local.set $c (local.get $i))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (local.set $s (i32.add (local.get $s) (array.get $i32 (local.get $a) (local.get $i))))
      (br_if $l (i32.ne (local.get $i) (i32.const 5))))
    (local.get $s))
  (func $from_len (export "from_len") (param $n i32) (param $m i32) (result i32) (local $a (ref $i32)) (local $i i32) (local $c i32) (local $s i32)
    (local.set $a (array.new_default $i32 (local.get $n)))
    (array.set $i32 (local.get $a) (i32.const 99) (i32.const 7))
    (local.set $i (array.len (local.get $a)))
    (loop $l
      (local.set $c (local.get $i))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (local.set $s (i32.add (local.get $s) (array.get $i32 (local.get $a) (local.get $i))))
      (br_if $l (i32.ne (local.get $i) (local.get $m))))
    (local.get $s)))
