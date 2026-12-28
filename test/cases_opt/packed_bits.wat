;; An i8 or i16 field or element has no more bits than its width once read
;; unsigned, and is its own sign's extension once read signed, as a narrow load
;; is; an array's length has 31 (ir.c kb_compute, ir_value_max, sign_ge).  So
;; the mask, the extension and the bounds check that say no more go:
;;
;;   mask         x.b & 0xff, read unsigned      sign       read signed, extended
;;   mask_half    & 0x7f: stays                  sign_of_u  read unsigned: stays
;;   mask_signed  read signed, a bit more than its width: stays
;;   shorter      extended from 8 bits, of 16: stays
;;   in           t[x.b], t of 256 elements      past       of 255: stays
;;   in_signed    t[x.b] read signed: stays
;;
;; $all writes a number to a field and an element of either width, and calls
;; every function that never traps through a table that others may write to, so
;; that each reads what it knows nothing of; its answer is a hash of theirs.
;; $one does so for one of those that may trap.
;;
;; shape: field_b_mask \sand\s=0
;; shape: field_b_mask_half \sand\s=1
;; shape: field_b_sign \ssxt[bh]\s=0
;; shape: field_b_in \scmp\s=1
;; shape: field_b_past \scmp\s=2
;; shape: field_b_in_signed \scmp\s=2
;; shape: field_h_mask \sand\s=0
;; shape: field_h_mask_half \sand\s=1
;; shape: field_h_sign \ssxt[bh]\s=0
;; shape: field_h_in \scmp\s=1
;; shape: field_h_past \scmp\s=2
;; shape: field_h_in_signed \scmp\s=2
;; shape: elem_b_mask \sand\s=0
;; shape: elem_b_mask_half \sand\s=1
;; shape: elem_b_sign \ssxt[bh]\s=0
;; shape: elem_b_in \scmp\s=2
;; shape: elem_b_past \scmp\s=3
;; shape: elem_b_in_signed \scmp\s=3
;; shape: elem_h_mask \sand\s=0
;; shape: elem_h_mask_half \sand\s=1
;; shape: elem_h_sign \ssxt[bh]\s=0
;; shape: elem_h_in \scmp\s=2
;; shape: elem_h_past \scmp\s=3
;; shape: elem_h_in_signed \scmp\s=3
;; shape: field_shorter \ssxtb\s=1
;; shape: elem_shorter \ssxtb\s=1
;; shape: len_mask \sand\s=0
;; shape: len_mask_less \sand\s=1
;; shape: len_in \scmp\s=1
;; shape: len_past \scmp\s=2
;;
;; run: all 0 => i64:-8696332871668571618
;; run: one 40 0 => i32:0
;; run: one 41 0 => i32:0
;; run: one 42 0 => i32:0
;; run: one 43 0 => i32:0
;; run: one 44 0 => i32:0
;; run: one 45 0 => i32:0
;; run: one 46 0 => i32:0
;; run: one 47 0 => i32:0
;; run: all 1 => i64:8943910161784896790
;; run: one 40 1 => i32:1
;; run: one 41 1 => i32:1
;; run: one 42 1 => i32:1
;; run: one 43 1 => i32:1
;; run: one 44 1 => i32:1
;; run: one 45 1 => i32:1
;; run: one 46 1 => i32:1
;; run: one 47 1 => i32:1
;; run: all 127 => i64:-441500541933829338
;; run: one 40 127 => i32:127
;; run: one 41 127 => i32:127
;; run: one 42 127 => i32:127
;; run: one 43 127 => i32:127
;; run: one 44 127 => i32:127
;; run: one 45 127 => i32:127
;; run: one 46 127 => i32:127
;; run: one 47 127 => i32:127
;; run: all 128 => i64:-654459768690373858
;; run: one 40 128 => i32:128
;; run: one 41 128 => trap: out of bounds array access
;; run: one 42 128 => i32:128
;; run: one 43 128 => i32:128
;; run: one 44 128 => i32:128
;; run: one 45 128 => trap: out of bounds array access
;; run: one 46 128 => i32:128
;; run: one 47 128 => i32:128
;; run: all 255 => i64:-4992866535039641388
;; run: one 40 255 => trap: out of bounds array access
;; run: one 41 255 => trap: out of bounds array access
;; run: one 42 255 => i32:255
;; run: one 43 255 => i32:255
;; run: one 44 255 => trap: out of bounds array access
;; run: one 45 255 => trap: out of bounds array access
;; run: one 46 255 => i32:255
;; run: one 47 255 => i32:255
;; run: all 4660 => i64:8602598619235803262
;; run: one 40 4660 => i32:4660
;; run: one 41 4660 => i32:4660
;; run: one 42 4660 => i32:4660
;; run: one 43 4660 => i32:4660
;; run: one 44 4660 => i32:4660
;; run: one 45 4660 => i32:4660
;; run: one 46 4660 => i32:4660
;; run: one 47 4660 => i32:4660
;; run: all 32767 => i64:-3119584575597910316
;; run: one 40 32767 => trap: out of bounds array access
;; run: one 41 32767 => trap: out of bounds array access
;; run: one 42 32767 => i32:32767
;; run: one 43 32767 => i32:32767
;; run: one 44 32767 => trap: out of bounds array access
;; run: one 45 32767 => trap: out of bounds array access
;; run: one 46 32767 => i32:32767
;; run: one 47 32767 => i32:32767
;; run: all 32768 => i64:3367804227200377374
;; run: one 40 32768 => i32:32768
;; run: one 41 32768 => i32:32768
;; run: one 42 32768 => i32:32768
;; run: one 43 32768 => trap: out of bounds array access
;; run: one 44 32768 => i32:32768
;; run: one 45 32768 => i32:32768
;; run: one 46 32768 => i32:32768
;; run: one 47 32768 => trap: out of bounds array access
;; run: all 33008 => i64:-5131462883664537698
;; run: one 40 33008 => i32:33008
;; run: one 41 33008 => trap: out of bounds array access
;; run: one 42 33008 => i32:33008
;; run: one 43 33008 => trap: out of bounds array access
;; run: one 44 33008 => i32:33008
;; run: one 45 33008 => trap: out of bounds array access
;; run: one 46 33008 => i32:33008
;; run: one 47 33008 => trap: out of bounds array access
;; run: all 65535 => i64:-1925385995958900286
;; run: one 40 65535 => trap: out of bounds array access
;; run: one 41 65535 => trap: out of bounds array access
;; run: one 42 65535 => trap: out of bounds array access
;; run: one 43 65535 => trap: out of bounds array access
;; run: one 44 65535 => trap: out of bounds array access
;; run: one 45 65535 => trap: out of bounds array access
;; run: one 46 65535 => trap: out of bounds array access
;; run: one 47 65535 => trap: out of bounds array access
(module
  (type $s (struct (field $b (mut i8)) (field $h (mut i16))))
  (type $b (array (mut i8))) (type $h (array (mut i16)))
  (type $short (func (result i32))) (type $long (func (result i64)))
  (table (export "calls") funcref (elem $field_b_mask $field_b_mask_half $field_b_mask_signed $field_b_sign $field_b_sign_of_u $field_b_below $field_b_below_most $field_b_in $field_h_mask $field_h_mask_half $field_h_mask_signed $field_h_sign $field_h_sign_of_u $field_h_below $field_h_below_most $field_h_in $elem_b_mask $elem_b_mask_half $elem_b_mask_signed $elem_b_sign $elem_b_sign_of_u $elem_b_below $elem_b_below_most $elem_b_in $elem_h_mask $elem_h_mask_half $elem_h_mask_signed $elem_h_sign $elem_h_sign_of_u $elem_h_below $elem_h_below_most $elem_h_in $field_shorter $elem_shorter $len_mask $len_mask_less $len_below $len_below_most $len_in $len_past $field_b_past $field_b_in_signed $field_h_past $field_h_in_signed $elem_b_past $elem_b_in_signed $elem_h_past $elem_h_in_signed $field_b_long $field_b_long_signed $field_h_long $field_h_long_signed $elem_b_long $elem_b_long_signed $elem_h_long $elem_h_long_signed $len_long))
  (global $o (mut (ref null $s)) (ref.null $s))
  (global $ab (mut (ref null $b)) (ref.null $b)) (global $ah (mut (ref null $h)) (ref.null $h))
  (global $t (mut (ref null $h)) (ref.null $h))
  (global $i (export "i") (mut i32) (i32.const 3)) (global $v (mut i32) (i32.const 0))
  (func $field_b_mask (export "field_b_mask") (type $short) (i32.and (struct.get_u $s $b (global.get $o)) (i32.const 255)))
  (func $field_b_mask_half (export "field_b_mask_half") (type $short) (i32.and (struct.get_u $s $b (global.get $o)) (i32.const 127)))
  (func $field_b_mask_signed (export "field_b_mask_signed") (type $short) (i32.and (struct.get_s $s $b (global.get $o)) (i32.const 511)))
  (func $field_b_sign (export "field_b_sign") (type $short) (i32.extend8_s (struct.get_s $s $b (global.get $o))))
  (func $field_b_sign_of_u (export "field_b_sign_of_u") (type $short) (i32.extend8_s (struct.get_u $s $b (global.get $o))))
  (func $field_b_below (export "field_b_below") (type $short) (i32.lt_u (struct.get_u $s $b (global.get $o)) (i32.const 256)))
  (func $field_b_below_most (export "field_b_below_most") (type $short) (i32.lt_u (struct.get_u $s $b (global.get $o)) (i32.const 255)))
  (func $field_b_in (export "field_b_in") (type $short) (local $t (ref null $h)) (global.set $t (local.tee $t (array.new $h (global.get $v) (i32.const 256))))
    (array.get_u $h (local.get $t) (struct.get_u $s $b (global.get $o))))
  (func $field_h_mask (export "field_h_mask") (type $short) (i32.and (struct.get_u $s $h (global.get $o)) (i32.const 65535)))
  (func $field_h_mask_half (export "field_h_mask_half") (type $short) (i32.and (struct.get_u $s $h (global.get $o)) (i32.const 32767)))
  (func $field_h_mask_signed (export "field_h_mask_signed") (type $short) (i32.and (struct.get_s $s $h (global.get $o)) (i32.const 131071)))
  (func $field_h_sign (export "field_h_sign") (type $short) (i32.extend16_s (struct.get_s $s $h (global.get $o))))
  (func $field_h_sign_of_u (export "field_h_sign_of_u") (type $short) (i32.extend16_s (struct.get_u $s $h (global.get $o))))
  (func $field_h_below (export "field_h_below") (type $short) (i32.lt_u (struct.get_u $s $h (global.get $o)) (i32.const 65536)))
  (func $field_h_below_most (export "field_h_below_most") (type $short) (i32.lt_u (struct.get_u $s $h (global.get $o)) (i32.const 65535)))
  (func $field_h_in (export "field_h_in") (type $short) (local $t (ref null $h)) (global.set $t (local.tee $t (array.new $h (global.get $v) (i32.const 65536))))
    (array.get_u $h (local.get $t) (struct.get_u $s $h (global.get $o))))
  (func $elem_b_mask (export "elem_b_mask") (type $short) (i32.and (array.get_u $b (global.get $ab) (global.get $i)) (i32.const 255)))
  (func $elem_b_mask_half (export "elem_b_mask_half") (type $short) (i32.and (array.get_u $b (global.get $ab) (global.get $i)) (i32.const 127)))
  (func $elem_b_mask_signed (export "elem_b_mask_signed") (type $short) (i32.and (array.get_s $b (global.get $ab) (global.get $i)) (i32.const 511)))
  (func $elem_b_sign (export "elem_b_sign") (type $short) (i32.extend8_s (array.get_s $b (global.get $ab) (global.get $i))))
  (func $elem_b_sign_of_u (export "elem_b_sign_of_u") (type $short) (i32.extend8_s (array.get_u $b (global.get $ab) (global.get $i))))
  (func $elem_b_below (export "elem_b_below") (type $short) (i32.lt_u (array.get_u $b (global.get $ab) (global.get $i)) (i32.const 256)))
  (func $elem_b_below_most (export "elem_b_below_most") (type $short) (i32.lt_u (array.get_u $b (global.get $ab) (global.get $i)) (i32.const 255)))
  (func $elem_b_in (export "elem_b_in") (type $short) (local $t (ref null $h)) (global.set $t (local.tee $t (array.new $h (global.get $v) (i32.const 256))))
    (array.get_u $h (local.get $t) (array.get_u $b (global.get $ab) (global.get $i))))
  (func $elem_h_mask (export "elem_h_mask") (type $short) (i32.and (array.get_u $h (global.get $ah) (global.get $i)) (i32.const 65535)))
  (func $elem_h_mask_half (export "elem_h_mask_half") (type $short) (i32.and (array.get_u $h (global.get $ah) (global.get $i)) (i32.const 32767)))
  (func $elem_h_mask_signed (export "elem_h_mask_signed") (type $short) (i32.and (array.get_s $h (global.get $ah) (global.get $i)) (i32.const 131071)))
  (func $elem_h_sign (export "elem_h_sign") (type $short) (i32.extend16_s (array.get_s $h (global.get $ah) (global.get $i))))
  (func $elem_h_sign_of_u (export "elem_h_sign_of_u") (type $short) (i32.extend16_s (array.get_u $h (global.get $ah) (global.get $i))))
  (func $elem_h_below (export "elem_h_below") (type $short) (i32.lt_u (array.get_u $h (global.get $ah) (global.get $i)) (i32.const 65536)))
  (func $elem_h_below_most (export "elem_h_below_most") (type $short) (i32.lt_u (array.get_u $h (global.get $ah) (global.get $i)) (i32.const 65535)))
  (func $elem_h_in (export "elem_h_in") (type $short) (local $t (ref null $h)) (global.set $t (local.tee $t (array.new $h (global.get $v) (i32.const 65536))))
    (array.get_u $h (local.get $t) (array.get_u $h (global.get $ah) (global.get $i))))
  (func $field_shorter (export "field_shorter") (type $short) (i32.extend8_s (struct.get_s $s $h (global.get $o))))
  (func $elem_shorter (export "elem_shorter") (type $short) (i32.extend8_s (array.get_s $h (global.get $ah) (global.get $i))))
  (func $len_mask (export "len_mask") (type $short) (i32.and (array.len (global.get $ah)) (i32.const 0x7fffffff)))
  (func $len_mask_less (export "len_mask_less") (type $short) (i32.and (array.len (global.get $ah)) (i32.const 0x7ffffffe)))
  (func $len_below (export "len_below") (type $short) (i32.lt_s (array.len (global.get $ah)) (i32.const 0)))
  (func $len_below_most (export "len_below_most") (type $short) (i32.ge_u (array.len (global.get $ah)) (i32.const 0x7fffffff)))
  (func $len_in (export "len_in") (type $short) (local $t (ref null $h)) (global.set $t (local.tee $t (array.new $h (global.get $v) (i32.const 128))))
    (array.get_u $h (local.get $t) (i32.shr_u (array.len (global.get $ah)) (i32.const 24))))
  (func $len_past (export "len_past") (type $short) (local $t (ref null $h)) (global.set $t (local.tee $t (array.new $h (global.get $v) (i32.const 127))))
    (array.get_u $h (local.get $t) (i32.shr_u (array.len (global.get $ah)) (i32.const 24))))
  (func $field_b_past (export "field_b_past") (type $short) (local $t (ref null $h)) (global.set $t (local.tee $t (array.new $h (global.get $v) (i32.const 255))))
    (array.get_u $h (local.get $t) (struct.get_u $s $b (global.get $o))))
  (func $field_b_in_signed (export "field_b_in_signed") (type $short) (local $t (ref null $h)) (global.set $t (local.tee $t (array.new $h (global.get $v) (i32.const 256))))
    (array.get_u $h (local.get $t) (struct.get_s $s $b (global.get $o))))
  (func $field_h_past (export "field_h_past") (type $short) (local $t (ref null $h)) (global.set $t (local.tee $t (array.new $h (global.get $v) (i32.const 65535))))
    (array.get_u $h (local.get $t) (struct.get_u $s $h (global.get $o))))
  (func $field_h_in_signed (export "field_h_in_signed") (type $short) (local $t (ref null $h)) (global.set $t (local.tee $t (array.new $h (global.get $v) (i32.const 65536))))
    (array.get_u $h (local.get $t) (struct.get_s $s $h (global.get $o))))
  (func $elem_b_past (export "elem_b_past") (type $short) (local $t (ref null $h)) (global.set $t (local.tee $t (array.new $h (global.get $v) (i32.const 255))))
    (array.get_u $h (local.get $t) (array.get_u $b (global.get $ab) (global.get $i))))
  (func $elem_b_in_signed (export "elem_b_in_signed") (type $short) (local $t (ref null $h)) (global.set $t (local.tee $t (array.new $h (global.get $v) (i32.const 256))))
    (array.get_u $h (local.get $t) (array.get_s $b (global.get $ab) (global.get $i))))
  (func $elem_h_past (export "elem_h_past") (type $short) (local $t (ref null $h)) (global.set $t (local.tee $t (array.new $h (global.get $v) (i32.const 65535))))
    (array.get_u $h (local.get $t) (array.get_u $h (global.get $ah) (global.get $i))))
  (func $elem_h_in_signed (export "elem_h_in_signed") (type $short) (local $t (ref null $h)) (global.set $t (local.tee $t (array.new $h (global.get $v) (i32.const 65536))))
    (array.get_u $h (local.get $t) (array.get_s $h (global.get $ah) (global.get $i))))
  (func $field_b_long (export "field_b_long") (type $long) (i64.extend_i32_s (struct.get_u $s $b (global.get $o))))
  (func $field_b_long_signed (export "field_b_long_signed") (type $long) (i64.extend_i32_u (struct.get_s $s $b (global.get $o))))
  (func $field_h_long (export "field_h_long") (type $long) (i64.extend_i32_s (struct.get_u $s $h (global.get $o))))
  (func $field_h_long_signed (export "field_h_long_signed") (type $long) (i64.extend_i32_u (struct.get_s $s $h (global.get $o))))
  (func $elem_b_long (export "elem_b_long") (type $long) (i64.extend_i32_s (array.get_u $b (global.get $ab) (global.get $i))))
  (func $elem_b_long_signed (export "elem_b_long_signed") (type $long) (i64.extend_i32_u (array.get_s $b (global.get $ab) (global.get $i))))
  (func $elem_h_long (export "elem_h_long") (type $long) (i64.extend_i32_s (array.get_u $h (global.get $ah) (global.get $i))))
  (func $elem_h_long_signed (export "elem_h_long_signed") (type $long) (i64.extend_i32_u (array.get_s $h (global.get $ah) (global.get $i))))
  (func $len_long (export "len_long") (type $long) (i64.extend_i32_s (array.len (global.get $ah))))
  (func $set (param $v i32)
    (global.set $v (local.get $v))
    (global.set $o (struct.new $s (local.get $v) (local.get $v)))
    (global.set $ab (array.new $b (local.get $v) (i32.const 5)))
    (global.set $ah (array.new $h (local.get $v) (i32.const 5))))
  (func (export "one") (param $k i32) (param $v i32) (result i32)
    (call $set (local.get $v))
    (call_indirect (type $short) (local.get $k)))
  (func (export "all") (param $v i32) (result i64) (local $k i32) (local $h i64)
    (call $set (local.get $v))
    (local.set $k (i32.const 0))
    (loop $l
      (local.set $h (i64.add (i64.mul (local.get $h) (i64.const 0x100000001b3)) (i64.extend_i32_u (call_indirect (type $short) (local.get $k)))))
      (br_if $l (i32.lt_u (local.tee $k (i32.add (local.get $k) (i32.const 1))) (i32.const 40))))
    (local.set $k (i32.const 48))
    (loop $l
      (local.set $h (i64.add (i64.mul (local.get $h) (i64.const 0x100000001b3)) (call_indirect (type $long) (local.get $k))))
      (br_if $l (i32.lt_u (local.tee $k (i32.add (local.get $k) (i32.const 1))) (i32.const 57))))
    (local.get $h)))
