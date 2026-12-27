;; Functions that box an integer and keep some of the boxes (src/boxfn.c), as
;; Kotlin's getOrBoxInt and its like do; a call of one is an I_BOX, the number
;; as an object, until inlining is over.
;;
;; Twelve that are box functions:
;;   box   an i32: -128..127 from a cache, any other number fresh; its fields
;;         a constant object, a hash others write, the number, a 7, a null
;;   boxl  an i64 the same way, its element by the number wrapped
;;   boxc  a u16: above 127 fresh, below 0 out of the cache's bounds
;;   boxb  an i8: no test, so all but -128..127 is out of bounds
;;   boxt  true and false, made together, for not 0 and for 0
;;   boxz  one global keeps 0's box, any other number has a fresh one
;;   boxh  -100..99 cached, below fresh, above out of bounds
;;   boxr  an i64 of -3..2^33 always fresh but for 5, or it is unreachable
;;   boxw  a field some other function writes, which is read for real
;;   boxu  true and false, whose field others write starts as 3 or 4, and a
;;         call, which can trap, between the one's store and the other's:
;;         with what its globals hold after a trap promised (-fexact-trap),
;;         it is none, nor is boxt, which makes one there
;;   boxf boxg   each hands the other a thousand numbers, which the other
;;         does not hand back: taken in, each body holds a call of the other,
;;         and that comes to an end
;;
;; What a box answers without being made:
;;   sum, read, readl, readc, readb, readt, readh, readr   its number, signed
;;         and unsigned where it is packed, or the function's trap
;;   dropb   the trap of a box no one reads
;;   keepread   the number of one that is made, and stored: no read of it,
;;         and the function's body is inlined
;;   keeptest   whether one that is stored is of a type below its own
;;   pick, maybe, mustbe, carried   two boxes merged, one or null, one a trip
;;         round a loop
;;   dispatch   a method of its class, from the constant vtable
;;   two, dispatch2   the boxes of two functions merged, which are made
;; Which box it is:
;;   same, samel, samet, samez, sameu   one box where it is kept, two where
;;         not
;;   merged  the boxes of two functions of one type merged, and stored on
;;         one way only: each its own
;;   twice   one box stored twice is one
;;   handed  one of boxf's, or of boxg's by way of it, which is stored
;;   hash, hashkeep, hashu   a write to a kept box is seen by who has it already
;;   written   the field another function writes
;;   partly  made on one way only
;;   tail    called by return_call; called: by call_ref besides
;;   caught  in a try whose other call throws
;;   kept    400 of them stored, under collections
;;   deep    handed to a function that recurs
;;
;; And what is no box function, each wrong where it is taken for one:
;;   store      writes memory, an i64 at an i64's address
;;   store32    writes memory and reads none
;;   load       reads memory where there may be none
;;   div        divides by a number that may be zero
;;   count      counts its calls in a global
;;   leak       puts its array in the box, where another function finds it and writes it
;;   leaknew    the same with the array it has just made
;;   reset      another function empties its cache
;;   peek       another function reads its cache
;;   clash      two numbers have one element
;;   next       it writes one element and reads the other
;;   first      one global keeps the first number's box for all
;;   preset     its global has a box to begin with
;;   over       it puts a new box in its global at every call for 1, and gives 0 the one there
;;   none       it has no box for 0
;;   late       it keeps none the first time
;;   other      it keeps one box and gives another
;;   seed       a field is a global's that changes
;;   isone      true for 1 alone, not for every number but 0
;;   half       it makes one of its two boxes, then the other when asked for that
;;   mixed      objects of two types
;;   twotraps   it traps one way below its numbers and another above
;;   gap        it traps between two numbers it has boxes for
;;   fills      it fills the whole cache at its first call
;;   helper     a function it calls for its number empties the cache
;;   calls      it calls an import's like, a function of two numbers
;;   given      its global has another's box to begin with, by one instruction
;;   leakold    puts its array in the box only where it had one before
;;   anew       a new true at every call for 1, the one there for any other number but 0
;;   onlyone    a fresh false as long as only its true is there
;;   further    it reads its number's element and writes the one after
;;   renews     it gives the box it has and keeps a new one
;;   spare      for a number below 10 it does not keep the array it makes
;;   absent     it makes its true for 1 alone, and gives any other number but 0 what is there
;;   twotrue    one true for 1 and another for any other number but 0
;;   plusone    its one number is x + 1
;;   around     it traps for x + 100 from 50 up, which the numbers past the largest are not
;;   wrapped    an i64's element is by its low half, which others share
;;   loses      true or false by one field, and the number itself in one that others write
;;   loseslate  the same, but 1 once the box for 0 is there
;;   losesfirst and 1 as long as it is not there
;;   sides      its trues, a new one each time, start as 2 above 0 and as 1 below
;;   signs      its one true starts as 2 for a number above 0, as 1 for one below
;;   inner      true or false, and in a field that others write a box of the number itself
;;   unmade     a field that others write starts as whether 0 has its box yet
;;   after      the same by the way it takes: 1 where 0 has none, 0 where it has
;;   counted    one starts as a global's that changes, and the box is made on one way only
;;   holds      one starts as the box it keeps, the first number's
;;   held       one starts as what the global it keeps 0's box in holds
;;   nought     true or false, and 0's box starts as whether the true one is there yet
;;   itself     it calls itself for a number whose way makes the cache
;;   byway      another function does, which it calls
;;   again      it makes the cache and calls itself again
;;
;; Answers worked out by the model that made the module (test/gen_boxes.py).
;;
;; stats -O2: box_fns=12
;; stats -O1: box_fns=12
;; stats -O2 -fno-boxes: box_fns=0 box_calls=0
;; stats -O2 -fno-escape: box_fns=0 box_calls=0
;; stats -O2 -fexact-trap: box_fns=10
;;
;; shape: sum \sblr?\s=0
;; shape: read \sblr?\s=0
;; shape: readl \sblr?\s=0
;; shape: readt \sblr?\s=0
;; shape: pick \sblr?\s=0
;; shape: maybe \sblr?\s=0
;; shape: carried \sblr?\s=0
;; shape: dispatch \sblr?\s=0
;; shape: readc \sblr?\s=1
;; shape: readb \sblr?\s=1
;; shape: dropb \sblr?\s=1
;; shape: readh \sblr?\s=1
;; shape: readr \sblr?\s=1
;; shape: mustbe \sblr?\s=1
;; shape: keepread boxes\.box>=0
;; shape: keepread ldr\sw\d+,\s\[x\d+,\s#0x14\]=0
;; shape: keepread mov\sw0,\s#0x10\s=0
;; shape: keeptest sub\sw14,\sw14,\sw15=0
;;
;; run: sum 0 => i32:0
;; run: sum 3 => i32:-3
;; run: sum 300 => i32:-300
;; run: read 0 => i32:7
;; run: read 5 => i32:22
;; run: read -128 => i32:-377
;; run: read 127 => i32:388
;; run: read -129 => i32:-380
;; run: read 128 => i32:391
;; run: read 2147483647 => i32:-2147483644
;; run: read -2147483648 => i32:-2147483641
;; run: readl 0 => i64:0
;; run: readl 5 => i64:15
;; run: readl -128 => i64:-384
;; run: readl 127 => i64:381
;; run: readl -129 => i64:-387
;; run: readl 128 => i64:384
;; run: readl 2147483647 => i64:6442450941
;; run: readl -2147483648 => i64:-6442450944
;; run: readl 4294967296 => i64:12884901888
;; run: readl 4294967301 => i64:12884901903
;; run: readl 9223372036854775807 => i64:9223372036854775805
;; run: readl -9223372036854775808 => i64:-9223372036854775808
;; run: readc 0 => i32:0
;; run: readc 65 => i32:195
;; run: readc 127 => i32:381
;; run: readc 128 => i32:384
;; run: readc 32768 => i32:32768
;; run: readc 65535 => i32:131069
;; run: readc 65536 => i32:0
;; run: readc 70000 => i32:13392
;; run: readc -1 => trap: out of bounds array access
;; run: readc -2147483648 => trap: out of bounds array access
;; run: readb 0 => i32:0
;; run: readb 5 => i32:5005
;; run: readb -5 => i32:250995
;; run: readb 127 => i32:127127
;; run: readb -128 => i32:127872
;; run: readb 128 => trap: out of bounds array access
;; run: readb -129 => trap: out of bounds array access
;; run: readb 2147483647 => trap: out of bounds array access
;; run: readb -2147483648 => trap: out of bounds array access
;; run: dropb 127 => i32:1
;; run: dropb 128 => trap: out of bounds array access
;; run: dropb -128 => i32:1
;; run: dropb -129 => trap: out of bounds array access
;; run: readt 0 => i32:0
;; run: readt 1 => i32:1
;; run: readt 2 => i32:1
;; run: readt -1 => i32:1
;; run: readt -2147483648 => i32:1
;; run: readh -101 => i32:-101
;; run: readh -100 => i32:-100
;; run: readh 99 => i32:99
;; run: readh 100 => trap: out of bounds array access
;; run: readh -2147483648 => i32:-2147483648
;; run: readh 2147483647 => trap: out of bounds array access
;; run: readr -4 => trap: unreachable
;; run: readr -3 => i64:-3
;; run: readr 0 => i64:0
;; run: readr 8589934592 => i64:8589934592
;; run: readr 8589934593 => trap: unreachable
;; run: readr -9223372036854775808 => trap: unreachable
;; run: readr 9223372036854775807 => trap: unreachable
;; run: pick 1 5 6 => i32:5
;; run: pick 0 5 6 => i32:6
;; run: pick 1 500 600 => i32:500
;; run: pick 0 500 600 => i32:600
;; run: maybe 1 5 => i32:5
;; run: mustbe 1 5 => i32:5
;; run: maybe 0 5 => i32:-1
;; run: mustbe 0 5 => trap: null reference
;; run: maybe 1 500 => i32:500
;; run: mustbe 1 500 => i32:500
;; run: carried 0 => i32:0
;; run: carried 1 => i32:1
;; run: carried 15 => i32:120
;; run: carried 100 => i32:5050
;; run: two 1 5 => i32:10005
;; run: dispatch2 1 5 => i32:156
;; run: two 0 5 => i32:20005
;; run: dispatch2 0 5 => i32:1231
;; run: two 1 500 => i32:10500
;; run: dispatch2 1 500 => i32:15501
;; run: two 0 500 => i32:20500
;; run: dispatch2 0 500 => i32:1231
;; run: dispatch2 0 0 => i32:1237
;; run: dispatch 5 => i32:156
;; run: dispatch -1 => i32:-30
;; run: dispatch 1000 => i32:31001
;; run: same 5 5 => i32:1
;; run: samel 5 5 => i32:1
;; run: hash 5 5 => i32:808
;; run: same 5 6 => i32:0
;; run: samel 5 6 => i32:0
;; run: hash 5 6 => i32:701
;; run: same -128 -128 => i32:1
;; run: samel -128 -128 => i32:1
;; run: hash -128 -128 => i32:808
;; run: same 127 127 => i32:1
;; run: samel 127 127 => i32:1
;; run: hash 127 127 => i32:808
;; run: same 128 128 => i32:0
;; run: samel 128 128 => i32:0
;; run: hash 128 128 => i32:701
;; run: same -129 -129 => i32:0
;; run: samel -129 -129 => i32:0
;; run: hash -129 -129 => i32:701
;; run: same 1000 1000 => i32:0
;; run: samel 1000 1000 => i32:0
;; run: hash 1000 1000 => i32:701
;; run: samel 4294967301 5 => i32:0
;; run: samet 1 1 => i32:1
;; run: samet 1 2 => i32:1
;; run: samet 2 -7 => i32:1
;; run: samet 0 0 => i32:1
;; run: samet 0 3 => i32:0
;; run: samet 3 0 => i32:0
;; run: samez 0 0 => i32:1
;; run: samez 0 1 => i32:0
;; run: samez 1 1 => i32:0
;; run: twice 5 => i32:1
;; run: hashkeep 5 => i32:51
;; run: tail 5 => i32:1005
;; run: called 5 => i32:1005
;; run: twice 128 => i32:1
;; run: hashkeep 128 => i32:0
;; run: tail 128 => i32:128
;; run: called 128 => i32:128
;; run: handed 0 => i32:1
;; run: handed 5 => i32:50
;; run: handed 2000 => i32:20000
;; run: handed 2999 => i32:29990
;; run: handed 5000 => i32:50000
;; run: handed 5999 => i32:59990
;; run: written 5 => i32:50005
;; run: written 63 => i32:50063
;; run: written 64 => trap: out of bounds array access
;; run: partly 5 0 => i32:50
;; run: partly 5 1 => i32:51
;; run: partly 500 0 => i32:5000
;; run: partly 500 1 => i32:5001
;; run: caught 3 => i32:3
;; run: caught 4 => i32:104
;; run: caught 1000 => i32:1100
;; run: kept 10 => i32:-2539
;; run: kept 400 => i32:200
;; run: deep 5 3 => i32:11
;; run: deep 500 3 => i32:506
;; run: sameu 0 0 => i32:10
;; run: sameu 0 1 => i32:0
;; run: sameu 1 7 => i32:11
;; run: sameu -3 0 => i32:1
;; run: hashu 0 => i32:4
;; run: hashu 1 => i32:3
;; run: hashu -7 => i32:3
;; run: merged 0 0 0 => i32:0
;; run: merged 0 0 1 => i32:0
;; run: merged 1 0 0 => i32:0
;; run: merged 1 0 1 => i32:1000
;; run: merged 0 5 0 => i32:5
;; run: merged 0 5 1 => i32:5
;; run: merged 1 5 0 => i32:5
;; run: merged 1 5 1 => i32:1005
;; run: merged 1 500 0 => i32:500
;; run: merged 1 500 1 => i32:500
;; run: keepread 5 => i32:5
;; run: keepread 500 => i32:500
;; run: keeptest 5 => i32:0
;; run: keeptest 64 => trap: out of bounds array access
;; run: store  => i64:2
;; run: store32  => i64:9
;; run: load 0 => i32:1
;; run: load 1 => trap: out of bounds memory access
;; run: div 2 => i32:1
;; run: div 3 => trap: integer divide by zero
;; run: count  => i32:2
;; run: leak  => i32:77
;; run: leaknew  => i32:77
;; run: reset  => i32:0
;; run: peek  => i32:0
;; run: clash  => i32:1
;; run: next  => i32:5
;; run: first  => i32:3
;; run: preset 0 => i32:100
;; run: preset 1 => i32:1
;; run: over  => i32:1
;; run: none 0 => i32:1
;; run: none 1 => i32:0
;; run: late  => i32:1
;; run: other  => i32:1
;; run: seed 0 => i32:11
;; run: seed 4 => i32:19
;; run: isone 0 => i32:0
;; run: isone 1 => i32:1
;; run: isone 2 => i32:0
;; run: half  => i32:1
;; run: mixed 0 => i32:0
;; run: mixed 1 => i32:1
;; run: twotraps 5 => i32:1
;; run: twotraps -1 => trap: unreachable
;; run: twotraps 256 => trap: out of bounds array access
;; run: gap 9 => i32:1
;; run: gap 10 => trap: unreachable
;; run: gap 14 => trap: unreachable
;; run: gap 15 => i32:1
;; run: fills 5 => i32:5
;; run: fills 256 => trap: out of bounds array access
;; run: helper  => trap: null reference
;; run: calls 5 => i32:6
;; run: given 0 => i32:100
;; run: given 1 => i32:1
;; run: leakold  => i32:77
;; run: anew  => i32:0
;; run: onlyone  => i32:0
;; run: further  => i32:5
;; run: renews  => i32:0
;; run: spare  => i32:1
;; run: absent 2 => i32:1
;; run: absent 1 => i32:0
;; run: twotrue 1 2 => i32:0
;; run: twotrue 2 3 => i32:1
;; run: twotrue 1 1 => i32:1
;; run: plusone 5 => i32:6
;; run: around 0 => trap: unreachable
;; run: around -60 => i32:1
;; run: around -51 => i32:1
;; run: around -50 => trap: unreachable
;; run: around 2147483647 => i32:1
;; run: around 2147483547 => trap: unreachable
;; run: wrapped  => i64:5
;; run: loses 9 => i32:9
;; run: loses 0 => i32:0
;; run: loseslate 9 => i32:9
;; run: losesfirst 9 => i32:9
;; run: sides -5 => i32:1
;; run: sides 5 => i32:2
;; run: signs -5 => i32:1
;; run: signs 5 => i32:2
;; run: inner 9 => i32:9
;; run: inner 0 => trap: null reference
;; run: unmade 9 => i32:0
;; run: after 9 => i32:0
;; run: counted 5 1 => i32:1
;; run: counted 5 0 => i32:7
;; run: holds  => i32:1
;; run: held 9 => i32:0
;; run: nought  => i32:0
;; run: itself 5 => i32:1
;; run: byway 5 => i32:1
;; run: again 5 => i32:1
(module
  ;; an object's class: its vtable, and a hash anyone may write
  (rec
    (type $any (sub (struct (field $vt (ref null $vtab)) (field $hash (mut i32)))))
    (type $hashf (func (param (ref null $any)) (result i32)))
    (type $vtab (struct (field $hashcode (ref null $hashf)))))
  (type $int (sub final $any (struct (field $vt (ref null $vtab)) (field $hash (mut i32))
    (field $v (mut i32)) (field $k i32) (field $n anyref))))
  (type $long (sub final $any (struct (field $vt (ref null $vtab)) (field $hash (mut i32)) (field $v i64))))
  (type $char (sub final $any (struct (field $vt (ref null $vtab)) (field $hash (mut i32)) (field $v i16))))
  (type $byte (sub final $any (struct (field $vt (ref null $vtab)) (field $hash (mut i32)) (field $v i8))))
  (type $bool (sub final $any (struct (field $vt (ref null $vtab)) (field $hash (mut i32)) (field $v i32))))
  (type $cache (array (mut (ref null $any))))

  (func $hint (type $hashf) (param $o (ref null $any)) (result i32)
    (i32.add (i32.mul (struct.get $int $v (ref.cast (ref $int) (local.get $o))) (i32.const 31)) (i32.const 1)))
  (func $hlong (type $hashf) (param $o (ref null $any)) (result i32) (i32.const 3))
  (func $hbool (type $hashf) (param $o (ref null $any)) (result i32)
    (select (i32.const 1231) (i32.const 1237) (struct.get $bool $v (ref.cast (ref $bool) (local.get $o)))))
  (global $vint (ref $vtab) (struct.new $vtab (ref.func $hint)))
  (global $vlong (ref $vtab) (struct.new $vtab (ref.func $hlong)))
  (global $vbool (ref $vtab) (struct.new $vtab (ref.func $hbool)))
  (elem declare func $box)
  (tag $t)

  (global $Cbox (mut (ref null $cache)) (ref.null $cache))
  (func $box (param $x i32) (result (ref null $any)) (local $b (ref null $any)) (local $i i32)
    (if (i32.eqz (i32.and (i32.ge_s (local.get $x) (i32.const -128)) (i32.le_s (local.get $x) (i32.const 127)))) (then (return (struct.new $int (global.get $vint) (i32.const 0) (local.get $x) (i32.const 7) (ref.null any)))))
    (if (ref.is_null (global.get $Cbox))
      (then (global.set $Cbox (array.new_default $cache (i32.const 256)))))
    (local.set $i (i32.add (local.get $x) (i32.const 128)))
    (local.set $b (array.get $cache (global.get $Cbox) (local.get $i)))
    (if (ref.is_null (local.get $b)) (then
      (local.set $b (struct.new $int (global.get $vint) (i32.const 0) (local.get $x) (i32.const 7) (ref.null any)))
      (array.set $cache (global.get $Cbox) (local.get $i) (local.get $b))))
    (local.get $b))
  (global $Cboxl (mut (ref null $cache)) (ref.null $cache))
  (func $boxl (param $x i64) (result (ref null $any)) (local $b (ref null $any)) (local $i i32)
    (if (i32.or (i64.lt_s (local.get $x) (i64.const -128)) (i64.gt_s (local.get $x) (i64.const 127))) (then (return (struct.new $long (global.get $vlong) (i32.const 0) (local.get $x)))))
    (if (ref.is_null (global.get $Cboxl))
      (then (global.set $Cboxl (array.new_default $cache (i32.const 256)))))
    (local.set $i (i32.add (i32.wrap_i64 (local.get $x)) (i32.const 128)))
    (local.set $b (array.get $cache (global.get $Cboxl) (local.get $i)))
    (if (ref.is_null (local.get $b)) (then
      (local.set $b (struct.new $long (global.get $vlong) (i32.const 0) (local.get $x)))
      (array.set $cache (global.get $Cboxl) (local.get $i) (local.get $b))))
    (local.get $b))
  (global $Cboxc (mut (ref null $cache)) (ref.null $cache))
  (func $boxc (param $x i32) (result (ref null $any)) (local $b (ref null $any)) (local $i i32)
    (if (i32.gt_s (local.get $x) (i32.const 127)) (then (return (struct.new $char (global.get $vlong) (i32.const 0) (local.get $x)))))
    (if (ref.is_null (global.get $Cboxc))
      (then (global.set $Cboxc (array.new_default $cache (i32.const 128)))))
    (local.set $i (local.get $x))
    (local.set $b (array.get $cache (global.get $Cboxc) (local.get $i)))
    (if (ref.is_null (local.get $b)) (then
      (local.set $b (struct.new $char (global.get $vlong) (i32.const 0) (local.get $x)))
      (array.set $cache (global.get $Cboxc) (local.get $i) (local.get $b))))
    (local.get $b))
  (global $Cboxb (mut (ref null $cache)) (ref.null $cache))
  (func $boxb (param $x i32) (result (ref null $any)) (local $b (ref null $any)) (local $i i32)
    
    (if (ref.is_null (global.get $Cboxb))
      (then (global.set $Cboxb (array.new_default $cache (i32.const 256)))))
    (local.set $i (i32.add (local.get $x) (i32.const 128)))
    (local.set $b (array.get $cache (global.get $Cboxb) (local.get $i)))
    (if (ref.is_null (local.get $b)) (then
      (local.set $b (struct.new $byte (global.get $vlong) (i32.const 0) (local.get $x)))
      (array.set $cache (global.get $Cboxb) (local.get $i) (local.get $b))))
    (local.get $b))
  (global $TRUE (mut (ref null $any)) (ref.null $any))
  (global $FALSE (mut (ref null $any)) (ref.null $any))
  (func $boxt (param $x i32) (result (ref null $any))
    (if (ref.is_null (global.get $TRUE)) (then
      (global.set $TRUE (struct.new $bool (global.get $vbool) (i32.const 0) (i32.const 1)))
      (global.set $FALSE (struct.new $bool (global.get $vbool) (i32.const 0) (i32.const 0)))))
    (if (result (ref null $any)) (local.get $x) (then (global.get $TRUE)) (else (global.get $FALSE))))
  (global $ZERO (mut (ref null $any)) (ref.null $any))
  (func $boxz (param $x i32) (result (ref null $any))
    (if (local.get $x) (then (return (struct.new $int (global.get $vint) (i32.const 0) (local.get $x) (i32.const 7) (ref.null any)))))
    (if (ref.is_null (global.get $ZERO)) (then (global.set $ZERO (struct.new $int (global.get $vint) (i32.const 0) (local.get $x) (i32.const 7) (ref.null any)))))
    (global.get $ZERO))
  (global $Cboxh (mut (ref null $cache)) (ref.null $cache))
  (func $boxh (param $x i32) (result (ref null $any)) (local $b (ref null $any)) (local $i i32)
    (if (i32.lt_s (local.get $x) (i32.const -100)) (then (return (struct.new $int (global.get $vint) (i32.const 0) (local.get $x) (i32.const 7) (ref.null any)))))
    (if (ref.is_null (global.get $Cboxh))
      (then (global.set $Cboxh (array.new_default $cache (i32.const 200)))))
    (local.set $i (i32.add (local.get $x) (i32.const 100)))
    (local.set $b (array.get $cache (global.get $Cboxh) (local.get $i)))
    (if (ref.is_null (local.get $b)) (then
      (local.set $b (struct.new $int (global.get $vint) (i32.const 0) (local.get $x) (i32.const 7) (ref.null any)))
      (array.set $cache (global.get $Cboxh) (local.get $i) (local.get $b))))
    (local.get $b))
  (global $FIVE (mut (ref null $any)) (ref.null $any))
  (func $boxr (param $x i64) (result (ref null $any))
    (if (i32.or (i64.lt_s (local.get $x) (i64.const -3)) (i64.gt_s (local.get $x) (i64.const 8589934592)))
      (then (unreachable)))
    (if (i64.ne (local.get $x) (i64.const 5)) (then (return (struct.new $long (global.get $vlong) (i32.const 0) (local.get $x)))))
    (if (ref.is_null (global.get $FIVE)) (then (global.set $FIVE (struct.new $long (global.get $vlong) (i32.const 0) (local.get $x)))))
    (global.get $FIVE))
  (global $YES (mut (ref null $any)) (ref.null $any))
  (global $NO (mut (ref null $any)) (ref.null $any))
  (func $asis (param $x i32) (result i32) (local.get $x))
  (func $boxu (param $x i32) (result (ref null $any)) (local $y (ref null $any)) (local $n (ref null $any))
    (if (ref.is_null (global.get $YES)) (then
      (local.set $y (struct.new $bool (global.get $vbool) (i32.const 3) (i32.const 1)))
      (local.set $n (struct.new $bool (global.get $vbool) (i32.const 4) (i32.const 0)))
      (global.set $YES (local.get $y))
      (drop (call $asis (local.get $x)))
      (global.set $NO (local.get $n))))
    (if (result (ref null $any)) (local.get $x) (then (global.get $YES)) (else (global.get $NO))))
  (type $wr (sub (struct (field $v (mut i32)) (field $w i32) (field $n (mut (ref null $any))) (field $t (mut (ref null $vtab))))))
  (type $wr2 (sub $wr (struct (field $v (mut i32)) (field $w i32) (field $n (mut (ref null $any))) (field $t (mut (ref null $vtab)))
    (field $z i32))))
  (type $wrs (array (mut (ref null $wr))))
  (global $CW (mut (ref null $wrs)) (ref.null $wrs))
  (func $boxw (param $x i32) (result (ref null $wr)) (local $b (ref null $wr))
    (if (ref.is_null (global.get $CW)) (then (global.set $CW (array.new_default $wrs (i32.const 64)))))
    (local.set $b (array.get $wrs (global.get $CW) (local.get $x)))
    (if (ref.is_null (local.get $b)) (then
      (local.set $b (struct.new $wr (local.get $x) (local.get $x) (ref.null $any) (global.get $vint)))
      (array.set $wrs (global.get $CW) (local.get $x) (local.get $b))))
    (local.get $b))
  (global $FZERO (mut (ref null $any)) (ref.null $any))
  (global $GZERO (mut (ref null $any)) (ref.null $any))
  (func $boxf (param $x i32) (result (ref null $any))
    (if (i32.eqz (local.get $x)) (then
      (if (ref.is_null (global.get $FZERO)) (then (global.set $FZERO (struct.new $int (global.get $vint) (i32.const 0) (local.get $x) (i32.const 7) (ref.null any)))))
      (return (global.get $FZERO))))
    (if (i64.lt_u (i64.sub (i64.extend_i32_s (local.get $x)) (i64.const 2000)) (i64.const 1000))
      (then (return (call $boxg (local.get $x)))))
    (struct.new $int (global.get $vint) (i32.const 0) (local.get $x) (i32.const 7) (ref.null any)))
  (func $boxg (param $x i32) (result (ref null $any))
    (if (i32.eqz (local.get $x)) (then
      (if (ref.is_null (global.get $GZERO)) (then (global.set $GZERO (struct.new $int (global.get $vint) (i32.const 0) (local.get $x) (i32.const 7) (ref.null any)))))
      (return (global.get $GZERO))))
    (if (i32.lt_u (i32.sub (local.get $x) (i32.const 5000)) (i32.const 1000))
      (then (return (call $boxf (local.get $x)))))
    (struct.new $int (global.get $vint) (i32.const 0) (local.get $x) (i32.const 7) (ref.null any)))

  (global $keep (mut (ref null $any)) (ref.null $any))
  (global $keep2 (mut (ref null $any)) (ref.null $any))
  (global $keepw (mut (ref null $wr)) (ref.null $wr))
  (func $iv (param $o (ref null $any)) (result i32) (struct.get $int $v (ref.cast (ref $int) (local.get $o))))
  (func $hashcode (param $o (ref null $any)) (result i32)
    (call_ref $hashf (local.get $o) (struct.get $vtab $hashcode (struct.get $any $vt (local.get $o)))))

  (func $sum (export "sum") (param $n i32) (result i32) (local $i i32) (local $s i32)
    (local.set $i (i32.sub (i32.const 0) (local.get $n)))
    (block $out (loop $l
      (br_if $out (i32.ge_s (local.get $i) (local.get $n)))
      (local.set $s (i32.add (local.get $s) (call $iv (call $box (local.get $i)))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (local.get $s))
  (func $read (export "read") (param $x i32) (result i32) (local $b (ref null $any))
    (local.set $b (call $box (local.get $x)))
    (if (i32.eqz (ref.is_null (struct.get $int $n (ref.cast (ref $int) (local.get $b))))) (then (unreachable)))
    (i32.add (i32.mul (call $iv (local.get $b)) (i32.const 3))
      (struct.get $int $k (ref.cast (ref $int) (local.get $b)))))
  (func $readl (export "readl") (param $x i64) (result i64)
    (i64.mul (struct.get $long $v (ref.cast (ref $long) (call $boxl (local.get $x)))) (i64.const 3)))
  (func $readc (export "readc") (param $x i32) (result i32) (local $b (ref null $char))
    (local.set $b (ref.cast (ref $char) (call $boxc (local.get $x))))
    (i32.add (i32.mul (struct.get_u $char $v (local.get $b)) (i32.const 2)) (struct.get_s $char $v (local.get $b))))
  (func $readb (export "readb") (param $x i32) (result i32) (local $b (ref null $byte))
    (local.set $b (ref.cast (ref $byte) (call $boxb (local.get $x))))
    (i32.add (i32.mul (struct.get_u $byte $v (local.get $b)) (i32.const 1000)) (struct.get_s $byte $v (local.get $b))))
  (func $dropb (export "dropb") (param $x i32) (result i32) (drop (call $boxb (local.get $x))) (i32.const 1))
  (func $readt (export "readt") (param $x i32) (result i32)
    (struct.get $bool $v (ref.cast (ref $bool) (call $boxt (local.get $x)))))
  (func $readh (export "readh") (param $x i32) (result i32) (call $iv (call $boxh (local.get $x))))
  (func $readr (export "readr") (param $x i64) (result i64)
    (struct.get $long $v (ref.cast (ref $long) (call $boxr (local.get $x)))))
  (func $pick (export "pick") (param $c i32) (param $a i32) (param $b i32) (result i32)
    (call $iv (if (result (ref null $any)) (local.get $c)
      (then (call $box (local.get $a))) (else (call $box (local.get $b))))))
  (func $maybe (export "maybe") (param $c i32) (param $a i32) (result i32) (local $b (ref null $any))
    (if (local.get $c) (then (local.set $b (call $box (local.get $a)))))
    (if (result i32) (ref.is_null (local.get $b)) (then (i32.const -1)) (else (call $iv (local.get $b)))))
  (func $mustbe (export "mustbe") (param $c i32) (param $a i32) (result i32) (local $b (ref null $int))
    (if (local.get $c) (then (local.set $b (ref.cast (ref null $int) (call $box (local.get $a))))))
    (struct.get $int $v (local.get $b)))
  (func $carried (export "carried") (param $n i32) (result i32) (local $b (ref null $any)) (local $i i32)
    (local.set $b (call $box (i32.const 0)))
    (block $out (loop $l
      (br_if $out (i32.ge_s (local.get $i) (local.get $n)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (local.set $b (call $box (i32.add (call $iv (local.get $b)) (local.get $i))))
      (br $l)))
    (call $iv (local.get $b)))
  (func $two (export "two") (param $c i32) (param $x i32) (result i32) (local $b (ref null $any))
    (local.set $b (if (result (ref null $any)) (local.get $c)
      (then (call $box (local.get $x))) (else (call $boxl (i64.extend_i32_s (local.get $x))))))
    (if (result i32) (ref.test (ref $int) (local.get $b))
      (then (i32.add (call $iv (local.get $b)) (i32.const 10000)))
      (else (i32.add (i32.wrap_i64 (struct.get $long $v (ref.cast (ref $long) (local.get $b)))) (i32.const 20000)))))
  (func $dispatch (export "dispatch") (param $x i32) (result i32) (call $hashcode (call $box (local.get $x))))
  (func $dispatch2 (export "dispatch2") (param $c i32) (param $x i32) (result i32)
    (call $hashcode (if (result (ref null $any)) (local.get $c)
      (then (call $box (local.get $x))) (else (call $boxt (local.get $x))))))

  (func $same (export "same") (param $x i32) (param $y i32) (result i32)
    (ref.eq (call $box (local.get $x)) (call $box (local.get $y))))
  (func $samel (export "samel") (param $x i64) (param $y i64) (result i32)
    (ref.eq (call $boxl (local.get $x)) (call $boxl (local.get $y))))
  (func $samet (export "samet") (param $x i32) (param $y i32) (result i32)
    (ref.eq (call $boxt (local.get $x)) (call $boxt (local.get $y))))
  (func $samez (export "samez") (param $x i32) (param $y i32) (result i32)
    (ref.eq (call $boxz (local.get $x)) (call $boxz (local.get $y))))
  (func $sameu (export "sameu") (param $x i32) (param $y i32) (result i32)
    (i32.add (i32.mul (ref.eq (call $boxu (local.get $x)) (call $boxu (local.get $y))) (i32.const 10))
      (struct.get $bool $v (ref.cast (ref $bool) (call $boxu (local.get $x))))))
  (func $hashu (export "hashu") (param $x i32) (result i32) (struct.get $any $hash (call $boxu (local.get $x))))
  (func $merged (export "merged") (param $c i32) (param $x i32) (param $k i32) (result i32)
    (local $b (ref null $any)) (local $s i32)
    (local.set $b (if (result (ref null $any)) (local.get $c)
      (then (call $box (local.get $x))) (else (call $boxz (local.get $x)))))
    (local.set $s (call $iv (local.get $b)))
    (if (local.get $k) (then (global.set $keep (local.get $b))))
    (i32.add (local.get $s) (i32.mul (call $iskept (local.get $x) (i32.const 3)) (i32.const 1000))))
  (func $iskept (param $x i32) (param $d i32) (result i32)
    (if (result i32) (local.get $d)
      (then (i32.xor (call $iskept (local.get $x) (i32.sub (local.get $d) (i32.const 1))) (i32.const 0)))
      (else (ref.eq (global.get $keep) (call $box (local.get $x))))))
  (func $keeptest (export "keeptest") (param $x i32) (result i32) (local $b (ref null $wr))
    (local.set $b (call $boxw (local.get $x)))
    (global.set $keepw (local.get $b))
    (ref.test (ref $wr2) (local.get $b)))
  (func (export "deeper_one") (result i32)
    (global.set $keepw (struct.new $wr2 (i32.const 1) (i32.const 2) (ref.null $any) (ref.null $vtab) (i32.const 3)))
    (struct.set $wr $n (global.get $keepw) (global.get $keep))
    (struct.set $wr $t (global.get $keepw) (global.get $vlong))
    (ref.test (ref $wr2) (global.get $keepw)))
  (func $keepread (export "keepread") (param $x i32) (result i32) (local $b (ref null $any))
    (local.set $b (call $box (local.get $x)))
    (global.set $keep (local.get $b))
    (call $iv (local.get $b)))
  (func $twice (export "twice") (param $x i32) (result i32) (local $b (ref null $any))
    (local.set $b (call $box (local.get $x)))
    (global.set $keep (local.get $b)) (global.set $keep2 (local.get $b))
    (ref.eq (global.get $keep) (global.get $keep2)))
  (func $handed (export "handed") (param $x i32) (result i32)
    (global.set $keep (call $boxf (local.get $x)))
    (i32.add (i32.mul (call $iv (global.get $keep)) (i32.const 10))
      (ref.eq (global.get $keep) (call $boxf (local.get $x)))))
  (func $hash (export "hash") (param $x i32) (param $y i32) (result i32) (local $a (ref null $any)) (local $b (ref null $any))
    (local.set $a (call $box (local.get $x)))
    (struct.set $any $hash (local.get $a) (i32.const 7))
    (local.set $b (call $box (local.get $y)))
    (struct.set $any $hash (local.get $b) (i32.add (struct.get $any $hash (local.get $b)) (i32.const 1)))
    (i32.add (i32.mul (struct.get $any $hash (local.get $a)) (i32.const 100)) (struct.get $any $hash (local.get $b))))
  (func $hashkeep (export "hashkeep") (param $x i32) (result i32) (local $b (ref null $any))
    (global.set $keep (call $box (local.get $x)))
    (local.set $b (call $box (local.get $x)))
    (struct.set $any $hash (global.get $keep) (i32.const 5))
    (i32.add (i32.mul (struct.get $any $hash (local.get $b)) (i32.const 10)) (ref.eq (local.get $b) (global.get $keep))))
  (func $written (export "written") (param $x i32) (result i32) (local $b (ref null $wr))
    (struct.set $wr $v (call $boxw (local.get $x)) (i32.const 50))
    (local.set $b (call $boxw (local.get $x)))
    (i32.add (i32.mul (struct.get $wr $v (local.get $b)) (i32.const 1000)) (struct.get $wr $w (local.get $b))))
  (func $partly (export "partly") (param $x i32) (param $c i32) (result i32) (local $b (ref null $any))
    (local.set $b (call $box (local.get $x)))
    (if (local.get $c) (then (global.set $keep (local.get $b))))
    (i32.add (i32.mul (call $iv (local.get $b)) (i32.const 10))
      (if (result i32) (local.get $c) (then (ref.eq (local.get $b) (global.get $keep))) (else (i32.const 0)))))
  (func $rc (param $x i32) (result (ref null $any)) (return_call $box (local.get $x)))
  (func $tail (export "tail") (param $x i32) (result i32)
    (i32.add (i32.mul (ref.eq (call $rc (local.get $x)) (call $box (local.get $x))) (i32.const 1000))
      (call $iv (call $rc (local.get $x)))))
  (type $boxf (func (param i32) (result (ref null $any))))
  (func $called (export "called") (param $x i32) (result i32) (local $f (ref null $boxf))
    (local.set $f (ref.func $box))
    (i32.add (i32.mul (ref.eq (call_ref $boxf (local.get $x) (local.get $f)) (call $box (local.get $x))) (i32.const 1000))
      (call $iv (call_ref $boxf (local.get $x) (local.get $f)))))
  (func $throws (param $x i32) (if (i32.gt_s (local.get $x) (i32.const 3)) (then (throw $t))))
  (func $caught (export "caught") (param $x i32) (result i32) (local $b (ref null $any))
    (block $done (result i32)
      (block $h
        (try_table (catch $t $h)
          (local.set $b (call $box (local.get $x)))
          (call $throws (local.get $x)))
        (br $done (call $iv (local.get $b))))
      (i32.add (call $iv (local.get $b)) (i32.const 100))))
  (func $kept (export "kept") (param $n i32) (result i32)
    (local $a (ref null $cache)) (local $i i32) (local $j i32) (local $s i32)
    (local.set $a (array.new_default $cache (local.get $n)))
    (block $out (loop $l
      (br_if $out (i32.ge_s (local.get $i) (local.get $n)))
      (array.set $cache (local.get $a) (local.get $i) (call $box (i32.sub (local.get $i) (i32.const 200))))
      (local.set $j (i32.const 0))
      ;; 1000 boxes of 64 fresh numbers each trip, stored: work for the collector
      (loop $m
        (global.set $keep (call $box (i32.add (local.get $j) (i32.const 1000))))
        (br_if $m (i32.lt_s (local.tee $j (i32.add (local.get $j) (i32.const 1))) (i32.const 1000))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (local.set $i (i32.const 0))
    (block $end (loop $k
      (br_if $end (i32.ge_s (local.get $i) (local.get $n)))
      (local.set $s (i32.add (local.get $s) (i32.mul (call $iv (array.get $cache (local.get $a) (local.get $i)))
        (i32.and (local.get $i) (i32.const 3)))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $k)))
    (local.get $s))
  (func $deeper (param $o (ref null $any)) (param $d i32) (result i32)
    (if (result i32) (local.get $d)
      (then (i32.add (call $deeper (local.get $o) (i32.sub (local.get $d) (i32.const 1))) (i32.const 1)))
      (else (call $iv (local.get $o)))))
  (func $deep (export "deep") (param $x i32) (param $d i32) (result i32)
    (call $deeper (call $box (i32.add (local.get $x) (local.get $d))) (local.get $d)))

  ;; ---- no box functions
  (memory 1)
  (type $bx (struct (field $v i32) (field $h (mut i32)) (field $l (mut anyref))))
  (type $bxs (sub (struct (field $v i32) (field $h (mut i32)))))
  (type $arr (array (mut (ref null $bx))))
  (global $keepbx (mut (ref null $bx)) (ref.null $bx))

  (global $c_store (mut (ref null $arr)) (ref.null $arr))
  (func $f_store (param $x i32) (result (ref null $bx)) (local $b (ref null $bx))
    (i64.store (i32.const 64) (i64.add (i64.load (i32.const 64)) (i64.const 1)))
    (if (ref.is_null (global.get $c_store))
      (then (global.set $c_store (array.new_default $arr (i32.const 256)))))
    (local.set $b (array.get $arr (global.get $c_store) (local.get $x)))
    (if (ref.is_null (local.get $b)) (then
      (local.set $b (struct.new $bx (local.get $x) (i32.const 0) (ref.null any)))
      (array.set $arr (global.get $c_store) (local.get $x) (local.get $b))
      ))
    (local.get $b))
  (func (export "store") (result i64)
    (drop (call $f_store (i32.const 1))) (drop (call $f_store (i32.const 2))) (i64.load (i32.const 64)))
  (global $c_store32 (mut (ref null $arr)) (ref.null $arr))
  (func $f_store32 (param $x i32) (result (ref null $bx)) (local $b (ref null $bx))
    (i64.store (i32.const 72) (i64.extend_i32_s (local.get $x)))
    (if (ref.is_null (global.get $c_store32))
      (then (global.set $c_store32 (array.new_default $arr (i32.const 256)))))
    (local.set $b (array.get $arr (global.get $c_store32) (local.get $x)))
    (if (ref.is_null (local.get $b)) (then
      (local.set $b (struct.new $bx (local.get $x) (i32.const 0) (ref.null any)))
      (array.set $arr (global.get $c_store32) (local.get $x) (local.get $b))
      ))
    (local.get $b))
  (func (export "store32") (result i64)
    (drop (call $f_store32 (i32.const 9))) (i64.load (i32.const 72)))
  (global $c_load (mut (ref null $arr)) (ref.null $arr))
  (func $f_load (param $x i32) (result (ref null $bx)) (local $b (ref null $bx))
    (drop (i32.load (i32.mul (local.get $x) (i32.const 65536))))
    (if (ref.is_null (global.get $c_load))
      (then (global.set $c_load (array.new_default $arr (i32.const 256)))))
    (local.set $b (array.get $arr (global.get $c_load) (local.get $x)))
    (if (ref.is_null (local.get $b)) (then
      (local.set $b (struct.new $bx (local.get $x) (i32.const 0) (ref.null any)))
      (array.set $arr (global.get $c_load) (local.get $x) (local.get $b))
      ))
    (local.get $b))
  (func (export "load") (param i32) (result i32)
    (drop (call $f_load (local.get 0))) (i32.const 1))
  (global $c_div (mut (ref null $arr)) (ref.null $arr))
  (func $f_div (param $x i32) (result (ref null $bx)) (local $b (ref null $bx))
    (drop (i32.div_u (i32.const 7) (i32.sub (local.get $x) (i32.const 3))))
    (if (ref.is_null (global.get $c_div))
      (then (global.set $c_div (array.new_default $arr (i32.const 256)))))
    (local.set $b (array.get $arr (global.get $c_div) (local.get $x)))
    (if (ref.is_null (local.get $b)) (then
      (local.set $b (struct.new $bx (local.get $x) (i32.const 0) (ref.null any)))
      (array.set $arr (global.get $c_div) (local.get $x) (local.get $b))
      ))
    (local.get $b))
  (func (export "div") (param i32) (result i32)
    (drop (call $f_div (local.get 0))) (i32.const 1))
  (global $n (mut i32) (i32.const 0))
  (global $c_count (mut (ref null $arr)) (ref.null $arr))
  (func $f_count (param $x i32) (result (ref null $bx)) (local $b (ref null $bx))
    (global.set $n (i32.add (global.get $n) (i32.const 1)))
    (if (ref.is_null (global.get $c_count))
      (then (global.set $c_count (array.new_default $arr (i32.const 256)))))
    (local.set $b (array.get $arr (global.get $c_count) (local.get $x)))
    (if (ref.is_null (local.get $b)) (then
      (local.set $b (struct.new $bx (local.get $x) (i32.const 0) (ref.null any)))
      (array.set $arr (global.get $c_count) (local.get $x) (local.get $b))
      ))
    (local.get $b))
  (func (export "count") (result i32)
    (drop (call $f_count (i32.const 1))) (drop (call $f_count (i32.const 1))) (global.get $n))
  (global $c_leak (mut (ref null $arr)) (ref.null $arr))
  (func $f_leak (param $x i32) (result (ref null $bx)) (local $b (ref null $bx))
    
    (if (ref.is_null (global.get $c_leak))
      (then (global.set $c_leak (array.new_default $arr (i32.const 256)))))
    (local.set $b (array.get $arr (global.get $c_leak) (local.get $x)))
    (if (ref.is_null (local.get $b)) (then
      (local.set $b (struct.new $bx (local.get $x) (i32.const 0) (global.get $c_leak)))
      (array.set $arr (global.get $c_leak) (local.get $x) (local.get $b))
      ))
    (local.get $b))
  (func (export "leak") (result i32)
    
    (array.set $arr (ref.cast (ref $arr) (struct.get $bx $l (call $f_leak (i32.const 6)))) (i32.const 5)
      (struct.new $bx (i32.const 77) (i32.const 0) (ref.null any)))
    (struct.set $bx $l (call $f_leak (i32.const 6)) (ref.null any))
    (struct.get $bx $v (call $f_leak (i32.const 5))))
  (global $c_leaknew (mut (ref null $arr)) (ref.null $arr))
  (func $f_leaknew (param $x i32) (result (ref null $bx)) (local $b (ref null $bx)) (local $a (ref null $arr))
    (if (ref.is_null (global.get $c_leaknew))
      (then (local.set $a (array.new_default $arr (i32.const 256))) (global.set $c_leaknew (local.get $a))))
    (local.set $b (array.get $arr (global.get $c_leaknew) (local.get $x)))
    (if (ref.is_null (local.get $b)) (then
      (local.set $b (struct.new $bx (local.get $x) (i32.const 0) (local.get $a)))
      (array.set $arr (global.get $c_leaknew) (local.get $x) (local.get $b))))
    (local.get $b))
  (func (export "leaknew") (result i32)
    
    (array.set $arr (ref.cast (ref $arr) (struct.get $bx $l (call $f_leaknew (i32.const 6)))) (i32.const 5)
      (struct.new $bx (i32.const 77) (i32.const 0) (ref.null any)))
    (struct.set $bx $l (call $f_leaknew (i32.const 6)) (ref.null any))
    (struct.get $bx $v (call $f_leaknew (i32.const 5))))
  (global $c_reset (mut (ref null $arr)) (ref.null $arr))
  (func $f_reset (param $x i32) (result (ref null $bx)) (local $b (ref null $bx))
    
    (if (ref.is_null (global.get $c_reset))
      (then (global.set $c_reset (array.new_default $arr (i32.const 256)))))
    (local.set $b (array.get $arr (global.get $c_reset) (local.get $x)))
    (if (ref.is_null (local.get $b)) (then
      (local.set $b (struct.new $bx (local.get $x) (i32.const 0) (ref.null any)))
      (array.set $arr (global.get $c_reset) (local.get $x) (local.get $b))
      ))
    (local.get $b))
  (func (export "reset") (result i32) (local $a (ref null $bx)) (local $b (ref null $bx))
    
    (local.set $a (call $f_reset (i32.const 5))) (global.set $c_reset (ref.null $arr)) (local.set $b (call $f_reset (i32.const 5)))
    (ref.eq (local.get $a) (local.get $b)))
  (global $c_peek (mut (ref null $arr)) (ref.null $arr))
  (func $f_peek (param $x i32) (result (ref null $bx)) (local $b (ref null $bx))
    
    (if (ref.is_null (global.get $c_peek))
      (then (global.set $c_peek (array.new_default $arr (i32.const 256)))))
    (local.set $b (array.get $arr (global.get $c_peek) (local.get $x)))
    (if (ref.is_null (local.get $b)) (then
      (local.set $b (struct.new $bx (local.get $x) (i32.const 0) (ref.null any)))
      (array.set $arr (global.get $c_peek) (local.get $x) (local.get $b))
      ))
    (local.get $b))
  (func (export "peek") (result i32)
    (drop (call $f_peek (i32.const 5))) (ref.is_null (global.get $c_peek)))
  (global $c_clash (mut (ref null $arr)) (ref.null $arr))
  (func $f_clash (param $x i32) (result (ref null $bx)) (local $b (ref null $bx))
    
    (if (ref.is_null (global.get $c_clash))
      (then (global.set $c_clash (array.new_default $arr (i32.const 256)))))
    (local.set $b (array.get $arr (global.get $c_clash) (i32.and (local.get $x) (i32.const 7))))
    (if (ref.is_null (local.get $b)) (then
      (local.set $b (struct.new $bx (local.get $x) (i32.const 0) (ref.null any)))
      (array.set $arr (global.get $c_clash) (i32.and (local.get $x) (i32.const 7)) (local.get $b))
      ))
    (local.get $b))
  (func (export "clash") (result i32)
    (drop (call $f_clash (i32.const 1))) (struct.get $bx $v (call $f_clash (i32.const 9))))
  (global $c_next (mut (ref null $arr)) (ref.null $arr))
  (func $f_next (param $x i32) (result (ref null $bx)) (local $b (ref null $bx))
    
    (if (ref.is_null (global.get $c_next))
      (then (global.set $c_next (array.new_default $arr (i32.const 256)))))
    (local.set $b (array.get $arr (global.get $c_next) (local.get $x)))
    (if (ref.is_null (local.get $b)) (then
      (local.set $b (struct.new $bx (local.get $x) (i32.const 0) (ref.null any)))
      (array.set $arr (global.get $c_next) (i32.add (local.get $x) (i32.const 1)) (local.get $b))
      ))
    (local.get $b))
  (func (export "next") (result i32)
    (drop (call $f_next (i32.const 5))) (struct.get $bx $v (call $f_next (i32.const 6))))
  (global $c_first (mut (ref null $bx)) (ref.null $bx))
  (func $f_first (param $x i32) (result (ref null $bx))
    (if (ref.is_null (global.get $c_first))
      (then (global.set $c_first (struct.new $bx (local.get $x) (i32.const 0) (ref.null any)))))
    (global.get $c_first))
  (func (export "first") (result i32)
    (drop (call $f_first (i32.const 3))) (struct.get $bx $v (call $f_first (i32.const 4))))
  (global $c_preset (mut (ref null $bx)) (struct.new $bx (i32.const 100) (i32.const 0) (ref.null any)))
  (func $f_preset (param $x i32) (result (ref null $bx))
    (if (i32.eqz (local.get $x)) (then
      (if (ref.is_null (global.get $c_preset))
        (then (global.set $c_preset (struct.new $bx (i32.const 0) (i32.const 0) (ref.null any)))))
      (return (global.get $c_preset))))
    (struct.new $bx (local.get $x) (i32.const 0) (ref.null any)))
  (func (export "preset") (param i32) (result i32)
    (struct.get $bx $v (call $f_preset (local.get 0))))
  (global $c_over (mut (ref null $bx)) (ref.null $bx))
  (func $f_over (param $x i32) (result (ref null $bx))
    (if (i32.eq (local.get $x) (i32.const 1)) (then
      (global.set $c_over (struct.new $bx (i32.const 1) (i32.const 0) (ref.null any)))
      (return (global.get $c_over))))
    (if (i32.eqz (local.get $x)) (then
      (if (ref.is_null (global.get $c_over))
        (then (global.set $c_over (struct.new $bx (i32.const 0) (i32.const 0) (ref.null any)))))
      (return (global.get $c_over))))
    (struct.new $bx (local.get $x) (i32.const 0) (ref.null any)))
  (func (export "over") (result i32)
    (drop (call $f_over (i32.const 1))) (struct.get $bx $v (call $f_over (i32.const 0))))
  (global $c_none (mut (ref null $arr)) (ref.null $arr))
  (func $f_none (param $x i32) (result (ref null $bx)) (local $b (ref null $bx))
    (if (i32.eqz (local.get $x)) (then (return (ref.null $bx))))
    (if (ref.is_null (global.get $c_none))
      (then (global.set $c_none (array.new_default $arr (i32.const 256)))))
    (local.set $b (array.get $arr (global.get $c_none) (local.get $x)))
    (if (ref.is_null (local.get $b)) (then
      (local.set $b (struct.new $bx (local.get $x) (i32.const 0) (ref.null any)))
      (array.set $arr (global.get $c_none) (local.get $x) (local.get $b))
      ))
    (local.get $b))
  (func (export "none") (param i32) (result i32)
    (ref.is_null (call $f_none (local.get 0))))
  (global $c_late (mut (ref null $arr)) (ref.null $arr))
  (func $f_late (param $x i32) (result (ref null $bx)) (local $b (ref null $bx))
    (if (ref.is_null (global.get $c_late)) (then
      (global.set $c_late (array.new_default $arr (i32.const 256)))
      (return (struct.new $bx (local.get $x) (i32.const 0) (ref.null any)))))
    (local.set $b (array.get $arr (global.get $c_late) (local.get $x)))
    (if (ref.is_null (local.get $b)) (then
      (local.set $b (struct.new $bx (local.get $x) (i32.const 0) (ref.null any)))
      (array.set $arr (global.get $c_late) (local.get $x) (local.get $b))))
    (local.get $b))
  (func (export "late") (result i32)
    (drop (call $f_late (i32.const 5))) (ref.eq (call $f_late (i32.const 5)) (call $f_late (i32.const 5))))
  (global $c_other (mut (ref null $arr)) (ref.null $arr))
  (func $f_other (param $x i32) (result (ref null $bx)) (local $b (ref null $bx))
    
    (if (ref.is_null (global.get $c_other))
      (then (global.set $c_other (array.new_default $arr (i32.const 256)))))
    (local.set $b (array.get $arr (global.get $c_other) (local.get $x)))
    (if (ref.is_null (local.get $b)) (then
      (local.set $b (struct.new $bx (local.get $x) (i32.const 0) (ref.null any)))
      (array.set $arr (global.get $c_other) (local.get $x) (local.get $b))
      (return (struct.new $bx (local.get $x) (i32.const 0) (ref.null any)))))
    (local.get $b))
  (func (export "other") (result i32)
    (drop (call $f_other (i32.const 5))) (ref.eq (call $f_other (i32.const 5)) (call $f_other (i32.const 5))))
  (global $s (mut i32) (i32.const 1))
  (type $bs (struct (field $v i32) (field $s i32)))
  (global $c_seed (mut (ref null $bs)) (ref.null $bs))
  (func $f_seed (param $x i32) (result (ref null $bs))
    (if (i32.eqz (local.get $x)) (then
      (if (ref.is_null (global.get $c_seed))
        (then (global.set $c_seed (struct.new $bs (i32.const 0) (global.get $s)))))
      (return (global.get $c_seed))))
    (struct.new $bs (local.get $x) (global.get $s)))
  (func (export "seed") (param i32) (result i32) (local $a (ref null $bs))
    
    (local.set $a (call $f_seed (local.get 0))) (global.set $s (i32.const 9))
    (i32.add (i32.mul (struct.get $bs $s (local.get $a)) (i32.const 10)) (struct.get $bs $s (call $f_seed (local.get 0)))))
  (type $bo (struct (field $v i32)))
  (global $c_true (mut (ref null $bo)) (ref.null $bo)) (global $c_false (mut (ref null $bo)) (ref.null $bo))
  (func $f_isone (param $x i32) (result (ref null $bo))
    (if (ref.is_null (global.get $c_true)) (then
      (global.set $c_true (struct.new $bo (i32.const 1))) (global.set $c_false (struct.new $bo (i32.const 0)))))
    (if (i32.eq (local.get $x) (i32.const 1)) (then (return (global.get $c_true))))
    (global.get $c_false))
  (func (export "isone") (param i32) (result i32)
    (struct.get $bo $v (call $f_isone (local.get 0))))
  (type $bq (struct (field $v i32)))
  (global $c_yes (mut (ref null $bq)) (ref.null $bq)) (global $c_no (mut (ref null $bq)) (ref.null $bq))
  (func $f_half (param $x i32) (result (ref null $bq))
    (if (local.get $x) (then
      (if (ref.is_null (global.get $c_yes)) (then (global.set $c_yes (struct.new $bq (i32.const 1)))))
      (return (global.get $c_yes))))
    (if (ref.is_null (global.get $c_yes)) (then (return (struct.new $bq (i32.const 0)))))
    (if (ref.is_null (global.get $c_no)) (then (global.set $c_no (struct.new $bq (i32.const 0)))))
    (global.get $c_no))
  (func (export "half") (result i32) (local $a (ref null $bq))
    
    (local.set $a (call $f_half (i32.const 0))) (drop (call $f_half (i32.const 1))) (drop (call $f_half (i32.const 0)))
    (ref.eq (call $f_half (i32.const 0)) (call $f_half (i32.const 0))))
  (type $bm (sub final $bxs (struct (field $v i32) (field $h (mut i32)) (field $m i32))))
  (global $c_mixed (mut (ref null $bxs)) (ref.null $bxs))
  (func $f_mixed (param $x i32) (result (ref null $bxs))
    (if (i32.eqz (local.get $x)) (then
      (if (ref.is_null (global.get $c_mixed)) (then (global.set $c_mixed (struct.new $bxs (i32.const 0) (i32.const 0)))))
      (return (global.get $c_mixed))))
    (struct.new $bm (local.get $x) (i32.const 0) (i32.const 3)))
  (func (export "mixed") (param i32) (result i32)
    (ref.test (ref $bm) (call $f_mixed (local.get 0))))
  (global $c_twotraps (mut (ref null $arr)) (ref.null $arr))
  (func $f_twotraps (param $x i32) (result (ref null $bx)) (local $b (ref null $bx))
    (if (i32.lt_s (local.get $x) (i32.const 0)) (then (unreachable)))
    (if (ref.is_null (global.get $c_twotraps))
      (then (global.set $c_twotraps (array.new_default $arr (i32.const 256)))))
    (local.set $b (array.get $arr (global.get $c_twotraps) (local.get $x)))
    (if (ref.is_null (local.get $b)) (then
      (local.set $b (struct.new $bx (local.get $x) (i32.const 0) (ref.null any)))
      (array.set $arr (global.get $c_twotraps) (local.get $x) (local.get $b))
      ))
    (local.get $b))
  (func (export "twotraps") (param i32) (result i32)
    (drop (call $f_twotraps (local.get 0))) (i32.const 1))
  (global $c_gap (mut (ref null $arr)) (ref.null $arr))
  (func $f_gap (param $x i32) (result (ref null $bx)) (local $b (ref null $bx))
    (if (i32.lt_u (i32.sub (local.get $x) (i32.const 10)) (i32.const 5)) (then (unreachable)))(if (i32.gt_u (local.get $x) (i32.const 255)) (then (return (struct.new $bx (local.get $x) (i32.const 0) (ref.null any)))))
    (if (ref.is_null (global.get $c_gap))
      (then (global.set $c_gap (array.new_default $arr (i32.const 256)))))
    (local.set $b (array.get $arr (global.get $c_gap) (local.get $x)))
    (if (ref.is_null (local.get $b)) (then
      (local.set $b (struct.new $bx (local.get $x) (i32.const 0) (ref.null any)))
      (array.set $arr (global.get $c_gap) (local.get $x) (local.get $b))
      ))
    (local.get $b))
  (func (export "gap") (param i32) (result i32)
    (drop (call $f_gap (local.get 0))) (i32.const 1))
  (global $c_fills (mut (ref null $arr)) (ref.null $arr))
  (func $f_fills (param $x i32) (result (ref null $bx)) (local $i i32)
    (if (ref.is_null (global.get $c_fills)) (then
      (global.set $c_fills (array.new_default $arr (i32.const 256)))
      (loop $l
        (array.set $arr (global.get $c_fills) (local.get $i)
          (struct.new $bx (local.get $i) (i32.const 0) (ref.null any)))
        (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (i32.const 256))))))
    (array.get $arr (global.get $c_fills) (local.get $x)))
  (func (export "fills") (param i32) (result i32)
    (struct.get $bx $v (call $f_fills (local.get 0))))
  (func $empty (param $x i32) (result i32) (global.set $c_helper (ref.null $arr)) (local.get $x))
  (global $c_helper (mut (ref null $arr)) (ref.null $arr))
  (func $f_helper (param $x i32) (result (ref null $bx)) (local $b (ref null $bx))
    
    (if (ref.is_null (global.get $c_helper))
      (then (global.set $c_helper (array.new_default $arr (i32.const 256)))))
    (local.set $b (array.get $arr (global.get $c_helper) (local.get $x)))
    (if (ref.is_null (local.get $b)) (then
      (local.set $b (struct.new $bx (call $empty (local.get $x)) (i32.const 0) (ref.null any)))
      (array.set $arr (global.get $c_helper) (local.get $x) (local.get $b))
      ))
    (local.get $b))
  (func (export "helper") (result i32)
    (drop (call $f_helper (i32.const 5))) (i32.const 1))
  (func $plus (param $x i32) (param $y i32) (result i32) (i32.add (local.get $x) (local.get $y)))
  (global $c_calls (mut (ref null $arr)) (ref.null $arr))
  (func $f_calls (param $x i32) (result (ref null $bx)) (local $b (ref null $bx))
    
    (if (ref.is_null (global.get $c_calls))
      (then (global.set $c_calls (array.new_default $arr (i32.const 256)))))
    (local.set $b (array.get $arr (global.get $c_calls) (local.get $x)))
    (if (ref.is_null (local.get $b)) (then
      (local.set $b (struct.new $bx (call $plus (local.get $x) (i32.const 1)) (i32.const 0) (ref.null any)))
      (array.set $arr (global.get $c_calls) (local.get $x) (local.get $b))
      ))
    (local.get $b))
  (func (export "calls") (param i32) (result i32)
    (struct.get $bx $v (call $f_calls (local.get 0))))
  (global $k_given (ref $bx) (struct.new $bx (i32.const 100) (i32.const 0) (ref.null any)))
  (global $c_given (mut (ref null $bx)) (global.get $k_given))
  (func $f_given (param $x i32) (result (ref null $bx))
    (if (i32.eqz (local.get $x)) (then
      (if (ref.is_null (global.get $c_given))
        (then (global.set $c_given (struct.new $bx (i32.const 0) (i32.const 0) (ref.null any)))))
      (return (global.get $c_given))))
    (struct.new $bx (local.get $x) (i32.const 0) (ref.null any)))
  (func (export "given") (param i32) (result i32)
    (struct.get $bx $v (call $f_given (local.get 0))))
  (global $c_leakold (mut (ref null $arr)) (ref.null $arr))
  (func $f_leakold (param $x i32) (result (ref null $bx)) (local $b (ref null $bx)) (local $a (ref null $arr))
    (local.set $a (global.get $c_leakold))
    (if (ref.is_null (local.get $a))
      (then (global.set $c_leakold (array.new_default $arr (i32.const 256)))))
    (local.set $b (array.get $arr (global.get $c_leakold) (local.get $x)))
    (if (ref.is_null (local.get $b)) (then
      (local.set $b (struct.new $bx (local.get $x) (i32.const 0) (local.get $a)))
      (array.set $arr (global.get $c_leakold) (local.get $x) (local.get $b))))
    (local.get $b))
  (func (export "leakold") (result i32)
    
    (drop (call $f_leakold (i32.const 6)))
    (array.set $arr (ref.cast (ref $arr) (struct.get $bx $l (call $f_leakold (i32.const 7)))) (i32.const 5)
      (struct.new $bx (i32.const 77) (i32.const 0) (ref.null any)))
    (struct.get $bx $v (call $f_leakold (i32.const 5))))
  (type $b1 (struct (field $v i32)))
  (global $c_anew (mut (ref null $b1)) (ref.null $b1))
  (func $f_anew (param $x i32) (result (ref null $b1)) 
    (if (i32.eqz (local.get $x)) (then (return (struct.new $b1 (i32.const 0)))))
    (if (i32.eq (local.get $x) (i32.const 1)) (then (global.set $c_anew (struct.new $b1 (i32.const 1))) (return (global.get $c_anew))))
    (if (ref.is_null (global.get $c_anew)) (then (global.set $c_anew (struct.new $b1 (i32.const 1)))))
    (global.get $c_anew))
  (func (export "anew") (result i32) (local $a (ref null $b1))
    (local.set $a (call $f_anew (i32.const 2))) (drop (call $f_anew (i32.const 1))) (ref.eq (local.get $a) (call $f_anew (i32.const 2))))
  (type $b2 (struct (field $v i32)))
  (global $y_onlyone (mut (ref null $b2)) (ref.null $b2))
  (global $n_onlyone (mut (ref null $b2)) (ref.null $b2))
  (func $f_onlyone (param $x i32) (result (ref null $b2)) 
    (if (local.get $x) (then (if (ref.is_null (global.get $y_onlyone)) (then (global.set $y_onlyone (struct.new $b2 (i32.const 1))))) (return (global.get $y_onlyone))))
    (if (i32.and (i32.eqz (ref.is_null (global.get $y_onlyone))) (ref.is_null (global.get $n_onlyone))) (then (return (struct.new $b2 (i32.const 0)))))
    (if (ref.is_null (global.get $n_onlyone)) (then (global.set $n_onlyone (struct.new $b2 (i32.const 0)))))
    (global.get $n_onlyone))
  (func (export "onlyone") (result i32)
    (drop (call $f_onlyone (i32.const 1))) (ref.eq (call $f_onlyone (i32.const 0)) (call $f_onlyone (i32.const 0))))
  (global $c_further (mut (ref null $arr)) (ref.null $arr))
  (func $f_further (param $x i32) (result (ref null $bx)) (local $b (ref null $bx))
    (if (i32.gt_s (local.get $x) (i32.const 100)) (then (return (struct.new $bx (local.get $x) (i32.const 0) (ref.null any)))))
    (if (ref.is_null (global.get $c_further))
      (then (global.set $c_further (array.new_default $arr (i32.const 256)))))
    (local.set $b (array.get $arr (global.get $c_further) (local.get $x)))
    (if (ref.is_null (local.get $b)) (then
      (local.set $b (struct.new $bx (local.get $x) (i32.const 0) (ref.null any)))
      (array.set $arr (global.get $c_further) (i32.add (local.get $x) (i32.const 1)) (local.get $b))
      ))
    (local.get $b))
  (func (export "further") (result i32)
    (drop (call $f_further (i32.const 5))) (struct.get $bx $v (call $f_further (i32.const 6))))
  (global $c_renews (mut (ref null $arr)) (ref.null $arr))
  (func $f_renews (param $x i32) (result (ref null $bx)) (local $b (ref null $bx)) (local $n (ref null $bx))
    (if (i32.gt_s (local.get $x) (i32.const 100)) (then (return (struct.new $bx (local.get $x) (i32.const 0) (ref.null any)))))
    (if (ref.is_null (global.get $c_renews))
      (then (global.set $c_renews (array.new_default $arr (i32.const 256)))))
    (local.set $b (array.get $arr (global.get $c_renews) (local.get $x)))
    (local.set $n (struct.new $bx (local.get $x) (i32.const 0) (ref.null any)))
    (if (ref.is_null (local.get $b)) (then (local.set $b (local.get $n))))
    (array.set $arr (global.get $c_renews) (local.get $x) (local.get $n))
    (local.get $b))
  (func (export "renews") (result i32)
    (drop (call $f_renews (i32.const 5))) (ref.eq (call $f_renews (i32.const 5)) (call $f_renews (i32.const 5))))
  (global $c_spare (mut (ref null $arr)) (ref.null $arr))
  (func $f_spare (param $x i32) (result (ref null $bx)) (local $b (ref null $bx)) (local $a (ref null $arr))
    (if (i32.gt_s (local.get $x) (i32.const 100)) (then (return (struct.new $bx (local.get $x) (i32.const 0) (ref.null any)))))
    (local.set $a (global.get $c_spare))
    (if (ref.is_null (local.get $a)) (then
      (local.set $a (array.new_default $arr (i32.const 256)))
      (if (i32.ge_s (local.get $x) (i32.const 10)) (then (global.set $c_spare (local.get $a))))))
    (local.set $b (array.get $arr (local.get $a) (local.get $x)))
    (if (ref.is_null (local.get $b)) (then
      (local.set $b (struct.new $bx (local.get $x) (i32.const 0) (ref.null any)))
      (array.set $arr (local.get $a) (local.get $x) (local.get $b))))
    (local.get $b))
  (func (export "spare") (result i32)
    (drop (call $f_spare (i32.const 50))) (ref.eq (call $f_spare (i32.const 5)) (call $f_spare (i32.const 5))))
  (type $b3 (struct (field $v i32)))
  (global $c_absent (mut (ref null $b3)) (ref.null $b3))
  (func $f_absent (param $x i32) (result (ref null $b3)) 
    (if (i32.eqz (local.get $x)) (then (return (struct.new $b3 (i32.const 0)))))
    (if (i32.and (i32.eq (local.get $x) (i32.const 1)) (ref.is_null (global.get $c_absent))) (then (global.set $c_absent (struct.new $b3 (i32.const 1)))))
    (global.get $c_absent))
  (func (export "absent") (param i32) (result i32)
    (ref.is_null (call $f_absent (local.get 0))))
  (type $b4 (struct (field $v i32)))
  (global $a_twotrue (mut (ref null $b4)) (ref.null $b4))
  (global $b_twotrue (mut (ref null $b4)) (ref.null $b4))
  (global $n_twotrue (mut (ref null $b4)) (ref.null $b4))
  (func $f_twotrue (param $x i32) (result (ref null $b4)) 
    (if (ref.is_null (global.get $a_twotrue)) (then (global.set $a_twotrue (struct.new $b4 (i32.const 1))) (global.set $b_twotrue (struct.new $b4 (i32.const 1))) (global.set $n_twotrue (struct.new $b4 (i32.const 0)))))
    (if (i32.eqz (local.get $x)) (then (return (global.get $n_twotrue))))
    (if (i32.eq (local.get $x) (i32.const 1)) (then (return (global.get $a_twotrue))))
    (global.get $b_twotrue))
  (func (export "twotrue") (param i32 i32) (result i32)
    (ref.eq (call $f_twotrue (local.get 0)) (call $f_twotrue (local.get 1))))
  (global $c_plusone (mut (ref null $arr)) (ref.null $arr))
  (func $f_plusone (param $x i32) (result (ref null $bx)) (local $b (ref null $bx))
    
    (if (ref.is_null (global.get $c_plusone))
      (then (global.set $c_plusone (array.new_default $arr (i32.const 256)))))
    (local.set $b (array.get $arr (global.get $c_plusone) (local.get $x)))
    (if (ref.is_null (local.get $b)) (then
      (local.set $b (struct.new $bx (i32.add (local.get $x) (i32.const 1)) (i32.const 0) (ref.null any)))
      (array.set $arr (global.get $c_plusone) (local.get $x) (local.get $b))
      ))
    (local.get $b))
  (func (export "plusone") (param i32) (result i32)
    (struct.get $bx $v (call $f_plusone (local.get 0))))
  (global $c_around (mut (ref null $bx)) (ref.null $bx))
  (func $f_around (param $x i32) (result (ref null $bx))
    (if (i32.ge_s (i32.add (local.get $x) (i32.const 100)) (i32.const 50)) (then (unreachable)))
    (if (i32.ne (local.get $x) (i32.const -60)) (then
      (return (struct.new $bx (local.get $x) (i32.const 0) (ref.null any)))))
    (if (ref.is_null (global.get $c_around)) (then
      (global.set $c_around (struct.new $bx (local.get $x) (i32.const 0) (ref.null any)))))
    (global.get $c_around))
  (func (export "around") (param i32) (result i32)
    (drop (call $f_around (local.get 0))) (i32.const 1))
  (type $bl (struct (field $v i64)))
  (type $arrl (array (mut (ref null $bl))))
  (global $c_wrapped (mut (ref null $arrl)) (ref.null $arrl))
  (func $f_wrapped (param $x i64) (result (ref null $bl)) (local $b (ref null $bl))
    (if (i64.lt_s (local.get $x) (i64.const 0)) (then (return (struct.new $bl (local.get $x)))))
    (if (ref.is_null (global.get $c_wrapped))
      (then (global.set $c_wrapped (array.new_default $arrl (i32.const 256)))))
    (local.set $b (array.get $arrl (global.get $c_wrapped) (i32.wrap_i64 (local.get $x))))
    (if (ref.is_null (local.get $b)) (then
      (local.set $b (struct.new $bl (local.get $x)))
      (array.set $arrl (global.get $c_wrapped) (i32.wrap_i64 (local.get $x)) (local.get $b))))
    (local.get $b))
  (func (export "wrapped") (result i64)
    (drop (call $f_wrapped (i64.const 5))) (struct.get $bl $v (call $f_wrapped (i64.const 4294967301))))
  (type $b5 (struct (field $v i32) (field $w (mut i32))))
  (global $c_loses (mut (ref null $b5)) (ref.null $b5))
  (func $f_loses (param $x i32) (result (ref null $b5)) 
    (if (local.get $x) (then (return (struct.new $b5 (i32.const 1) (local.get $x)))))
    (if (ref.is_null (global.get $c_loses)) (then (global.set $c_loses (struct.new $b5 (i32.const 0) (i32.const 0)))))
    (global.get $c_loses))
  (func (export "w_b5") (struct.set $b5 $w (struct.new $b5 (i32.const 0) (i32.const 0)) (i32.const 3)))
  (func (export "loses") (param i32) (result i32)
    (struct.get $b5 $w (call $f_loses (local.get 0))))
  (type $b6 (struct (field $v i32) (field $w (mut i32))))
  (global $c_loseslate (mut (ref null $b6)) (ref.null $b6))
  (func $f_loseslate (param $x i32) (result (ref null $b6)) 
    (if (local.get $x) (then (return (struct.new $b6 (i32.const 1) (select (local.get $x) (i32.const 1) (ref.is_null (global.get $c_loseslate)))))))
    (if (ref.is_null (global.get $c_loseslate)) (then (global.set $c_loseslate (struct.new $b6 (i32.const 0) (i32.const 0)))))
    (global.get $c_loseslate))
  (func (export "w_b6") (struct.set $b6 $w (struct.new $b6 (i32.const 0) (i32.const 0)) (i32.const 3)))
  (func (export "loseslate") (param i32) (result i32)
    (struct.get $b6 $w (call $f_loseslate (local.get 0))))
  (type $b9 (struct (field $v i32) (field $w (mut i32))))
  (global $c_losesfirst (mut (ref null $b9)) (ref.null $b9))
  (func $f_losesfirst (param $x i32) (result (ref null $b9)) 
    (if (local.get $x) (then (return (struct.new $b9 (i32.const 1) (select (i32.const 1) (local.get $x) (ref.is_null (global.get $c_losesfirst)))))))
    (if (ref.is_null (global.get $c_losesfirst)) (then (global.set $c_losesfirst (struct.new $b9 (i32.const 0) (i32.const 0)))))
    (global.get $c_losesfirst))
  (func (export "w_b9") (struct.set $b9 $w (struct.new $b9 (i32.const 0) (i32.const 0)) (i32.const 3)))
  (func (export "losesfirst") (param i32) (result i32)
    (drop (call $f_losesfirst (i32.const 0))) (struct.get $b9 $w (call $f_losesfirst (local.get 0))))
  (type $ba (struct (field $v i32) (field $w (mut i32))))
  (global $c_sides (mut (ref null $ba)) (ref.null $ba))
  (func $f_sides (param $x i32) (result (ref null $ba)) 
    (if (local.get $x) (then (return (struct.new $ba (i32.const 1) (select (i32.const 1) (i32.const 2) (i32.lt_s (local.get $x) (i32.const 0)))))))
    (if (ref.is_null (global.get $c_sides)) (then (global.set $c_sides (struct.new $ba (i32.const 0) (i32.const 0)))))
    (global.get $c_sides))
  (func (export "w_ba") (struct.set $ba $w (struct.new $ba (i32.const 0) (i32.const 0)) (i32.const 3)))
  (func (export "sides") (param i32) (result i32)
    (struct.get $ba $w (call $f_sides (local.get 0))))
  (type $b7 (struct (field $v i32) (field $w (mut i32))))
  (global $y_signs (mut (ref null $b7)) (ref.null $b7))
  (func $f_signs (param $x i32) (result (ref null $b7)) 
    (if (local.get $x) (then (if (ref.is_null (global.get $y_signs)) (then (global.set $y_signs (struct.new $b7 (i32.const 1) (select (i32.const 1) (i32.const 2) (i32.lt_s (local.get $x) (i32.const 0))))))) (return (global.get $y_signs))))
    (return (struct.new $b7 (i32.const 0) (i32.const 0))))
  (func (export "w_b7") (struct.set $b7 $w (struct.new $b7 (i32.const 0) (i32.const 0)) (i32.const 3)))
  (func (export "signs") (param i32) (result i32)
    (struct.get $b7 $w (call $f_signs (local.get 0))))
  (rec (type $b8 (struct (field $v i32) (field $w (mut (ref null $b8))))))
  (global $c_inner (mut (ref null $b8)) (ref.null $b8))
  (func $f_inner (param $x i32) (result (ref null $b8)) 
    (if (local.get $x) (then (return (struct.new $b8 (i32.const 1) (struct.new $b8 (local.get $x) (ref.null $b8))))))
    (if (ref.is_null (global.get $c_inner)) (then (global.set $c_inner (struct.new $b8 (i32.const 0) (ref.null $b8)))))
    (global.get $c_inner))
  (func (export "w_b8") (struct.set $b8 $w (struct.new $b8 (i32.const 0) (ref.null $b8)) (ref.null $b8)))
  (func (export "inner") (param i32) (result i32)
    (struct.get $b8 $v (struct.get $b8 $w (call $f_inner (local.get 0)))))
  (type $bb (struct (field $v i32) (field $w (mut i32))))
  (global $c_unmade (mut (ref null $bb)) (ref.null $bb))
  (func $f_unmade (param $x i32) (result (ref null $bb)) 
    (if (i32.eqz (local.get $x)) (then (if (ref.is_null (global.get $c_unmade)) (then (global.set $c_unmade (struct.new $bb (i32.const 0) (i32.const 0))))) (return (global.get $c_unmade))))
    (struct.new $bb (local.get $x) (ref.is_null (global.get $c_unmade))))
  (func (export "w_bb") (struct.set $bb $w (struct.new $bb (i32.const 0) (i32.const 0)) (i32.const 3)))
  (func (export "unmade") (param i32) (result i32)
    (drop (call $f_unmade (i32.const 0))) (struct.get $bb $w (call $f_unmade (local.get 0))))
  (type $bc (struct (field $v i32) (field $w (mut i32))))
  (global $c_after (mut (ref null $bc)) (ref.null $bc))
  (func $f_after (param $x i32) (result (ref null $bc)) 
    (if (i32.eqz (local.get $x)) (then (if (ref.is_null (global.get $c_after)) (then (global.set $c_after (struct.new $bc (i32.const 0) (i32.const 0))))) (return (global.get $c_after))))
    (if (ref.is_null (global.get $c_after)) (then (return (struct.new $bc (local.get $x) (i32.const 1)))))
    (struct.new $bc (local.get $x) (i32.const 0)))
  (func (export "w_bc") (struct.set $bc $w (struct.new $bc (i32.const 0) (i32.const 0)) (i32.const 3)))
  (func (export "after") (param i32) (result i32)
    (drop (call $f_after (i32.const 0))) (struct.get $bc $w (call $f_after (local.get 0))))
  (type $bd (struct (field $v i32) (field $w (mut i32))))
  (global $c_counted (mut (ref null $bd)) (ref.null $bd))
  (func $f_counted (param $x i32) (result (ref null $bd)) 
    (if (i32.eqz (local.get $x)) (then (if (ref.is_null (global.get $c_counted)) (then (global.set $c_counted (struct.new $bd (i32.const 0) (i32.const 0))))) (return (global.get $c_counted))))
    (struct.new $bd (local.get $x) (global.get $n_counted)))
  (func (export "w_bd") (struct.set $bd $w (struct.new $bd (i32.const 0) (i32.const 0)) (i32.const 3)))
  (global $n_counted (mut i32) (i32.const 0))
  (func (export "counted") (param i32 i32) (result i32) (local $b (ref null $bd))
    
    (global.set $n_counted (i32.const 1)) (local.set $b (call $f_counted (local.get 0))) (global.set $n_counted (i32.const 2))
    (if (local.get 1) (then (return (struct.get $bd $w (local.get $b)))))
    (i32.const 7))
  (rec (type $be (struct (field $v i32) (field $w (mut (ref null $be))))))
  (global $c_holds (mut (ref null $be)) (ref.null $be))
  (func $f_holds (param $x i32) (result (ref null $be)) 
    (if (ref.is_null (global.get $c_holds)) (then (global.set $c_holds (struct.new $be (local.get $x) (ref.null $be)))))
    (struct.new $be (local.get $x) (global.get $c_holds)))
  (func (export "w_be") (struct.set $be $w (struct.new $be (i32.const 0) (ref.null $be)) (ref.null $be)))
  (func (export "holds") (result i32)
    (drop (call $f_holds (i32.const 1))) (struct.get $be $v (struct.get $be $w (call $f_holds (i32.const 2)))))
  (rec (type $bv (struct (field $v i32) (field $w (mut (ref null $bv))))))
  (global $c_held (mut (ref null $bv)) (ref.null $bv))
  (func $f_held (param $x i32) (result (ref null $bv)) 
    (if (i32.eqz (local.get $x)) (then (if (ref.is_null (global.get $c_held)) (then (global.set $c_held (struct.new $bv (i32.const 0) (ref.null $bv))))) (return (global.get $c_held))))
    (struct.new $bv (local.get $x) (global.get $c_held)))
  (func (export "w_bv") (struct.set $bv $w (struct.new $bv (i32.const 0) (ref.null $bv)) (ref.null $bv)))
  (func (export "held") (param i32) (result i32)
    (drop (call $f_held (i32.const 0))) (ref.is_null (struct.get $bv $w (call $f_held (local.get 0)))))
  (type $bw (struct (field $v i32) (field $w (mut i32))))
  (global $c_nought (mut (ref null $bw)) (ref.null $bw))
  (func $f_nought (param $x i32) (result (ref null $bw)) 
    (if (local.get $x) (then (if (ref.is_null (global.get $c_nought)) (then (global.set $c_nought (struct.new $bw (i32.const 1) (i32.const 0))))) (return (global.get $c_nought))))
    (struct.new $bw (i32.const 0) (ref.is_null (global.get $c_nought))))
  (func (export "w_bw") (struct.set $bw $w (struct.new $bw (i32.const 0) (i32.const 0)) (i32.const 3)))
  (func (export "nought") (result i32)
    (drop (call $f_nought (i32.const 7))) (struct.get $bw $w (call $f_nought (i32.const 0))))
  (global $c_itself (mut (ref null $arr)) (ref.null $arr))
  (func $f_itself (param $x i32) (result (ref null $bx)) (local $b (ref null $bx))
    (if (i32.gt_u (local.get $x) (i32.const 63)) (then (if (ref.is_null (global.get $c_itself)) (then (global.set $c_itself (array.new_default $arr (i32.const 64))))) (return (struct.new $bx (local.get $x) (i32.const 0) (ref.null any)))))
    (if (ref.is_null (global.get $c_itself)) (then (drop (call $f_itself (i32.const 100)))))
    (local.set $b (array.get $arr (global.get $c_itself) (local.get $x)))
    (if (ref.is_null (local.get $b)) (then
      (local.set $b (struct.new $bx (local.get $x) (i32.const 0) (ref.null any)))
      (array.set $arr (global.get $c_itself) (local.get $x) (local.get $b))))
    (local.get $b))
  (func (export "itself") (param i32) (result i32)
    (global.set $keepbx (call $f_itself (local.get 0))) (ref.eq (global.get $keepbx) (call $f_itself (local.get 0))))
  (global $c_byway (mut (ref null $arr)) (ref.null $arr))
  (func $byway (param i32) (result i32) (drop (call $f_byway (i32.const 100))) (local.get 0))
  (func $f_byway (param $x i32) (result (ref null $bx)) (local $b (ref null $bx))
    (if (i32.gt_u (local.get $x) (i32.const 63)) (then (if (ref.is_null (global.get $c_byway)) (then (global.set $c_byway (array.new_default $arr (i32.const 64))))) (return (struct.new $bx (local.get $x) (i32.const 0) (ref.null any)))))
    (if (ref.is_null (global.get $c_byway)) (then (drop (call $byway (local.get $x)))))
    (local.set $b (array.get $arr (global.get $c_byway) (local.get $x)))
    (if (ref.is_null (local.get $b)) (then
      (local.set $b (struct.new $bx (local.get $x) (i32.const 0) (ref.null any)))
      (array.set $arr (global.get $c_byway) (local.get $x) (local.get $b))))
    (local.get $b))
  (func (export "byway") (param i32) (result i32)
    (global.set $keepbx (call $f_byway (local.get 0))) (ref.eq (global.get $keepbx) (call $f_byway (local.get 0))))
  (global $c_again (mut (ref null $arr)) (ref.null $arr))
  (func $f_again (param $x i32) (result (ref null $bx)) (local $b (ref null $bx))
    (if (i32.gt_u (local.get $x) (i32.const 63)) (then  (return (struct.new $bx (local.get $x) (i32.const 0) (ref.null any)))))
    (if (ref.is_null (global.get $c_again)) (then (global.set $c_again (array.new_default $arr (i32.const 64))) (return (call $f_again (local.get $x)))))
    (local.set $b (array.get $arr (global.get $c_again) (local.get $x)))
    (if (ref.is_null (local.get $b)) (then
      (local.set $b (struct.new $bx (local.get $x) (i32.const 0) (ref.null any)))
      (array.set $arr (global.get $c_again) (local.get $x) (local.get $b))))
    (local.get $b))
  (func (export "again") (param i32) (result i32)
    (global.set $keepbx (call $f_again (local.get 0))) (ref.eq (global.get $keepbx) (call $f_again (local.get 0)))))
