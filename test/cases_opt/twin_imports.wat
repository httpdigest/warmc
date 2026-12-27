;; Two imports of a module may be bound to one memory or to one global, and
;; then a write through the one is read through the other (opt.c mem_may_be,
;; global_may_be).  The core module here imports each from "a" and from "b", and
;; one global from "c" and "d" too.  For twin-... these are one instance, "b"
;; by way of two that hand on what they import: what is written under one name
;; is not to be missed under another.  For apart-... they are four, as only the
;; component's links say (clink.c plan_imports_apart), and the same functions
;; give what two memories and two globals do; the counts are mostly of what is
;; done for them alone.  mem-... are of a module that has one memory twice in
;; its second instance, and glob-... of one that has a global twice there.
;;
;; Memory: an access of $m, of $n and of $m again, straight on, in a loop, in
;; loops by the vector and in a row that makes one.  Globals: $g and $h of each
;; type; $edge and $late are $g again, the last of the 64 globals a function's
;; effects are kept of by name and the first past them; $far may be $g as far
;; as the types say, and never is.  Imports of two types, one that is never
;; written and what the module has itself cannot be one, and keep-... and
;; lone-..., which touches one name alone, are done in both as if there were no
;; other.  test/gen_twin_imports.py makes the component.
;;
;; stats -O2 -fno-inline: dead_stores=11 gloop=16 gssa=5 licm=82 loads_fwd=54 slp_groups=1 vectorised=7
;; flags: -O2 -fno-inline
;; flags: -O2 -fno-inline -fexact-trap
;; run: twin-fwd 7 => i32:7
;; run: twin-fwd-w 7 => i32:7
;; run: twin-dead 7 => i32:7
;; run: twin-still 3 => i32:105
;; run: twin-first 7 3 => i32:21
;; run: twin-again 7 3 => i32:21
;; run: twin-vec 1024 1028 64 => i32:64
;; run: twin-vec 1028 1024 64 => i32:1
;; run: twin-vec-at 64 => i32:64
;; run: twin-row 0 => i32:1
;; run: twin-keep-w 7 => i32:37
;; run: twin-keep-own 7 => i32:37
;; run: twin-keep-field 7 => i32:79
;; run: twin-late-set 7 => i32:7
;; run: twin-edge-set 7 => i32:7
;; run: twin-set-i32 7 => i32:7
;; run: twin-set-i64 7 => i32:7
;; run: twin-set-f32 7 => i32:7
;; run: twin-set-f64 7 => i32:7
;; run: twin-set-v128 7 => i32:7
;; run: twin-set-ref 7 => i32:0
;; run: twin-read 7 => i32:7
;; run: twin-late-read 7 => i32:7
;; run: twin-same 3 => i32:5
;; run: twin-late-same 3 => i32:5
;; run: twin-called 3 => i32:5
;; run: twin-late-called 3 => i32:5
;; run: twin-count 3 => i32:6
;; run: twin-late-count 3 => i32:6
;; run: twin-called-count 3 => i32:6
;; run: twin-out 3 => trap: unreachable
;; run: twin-late-out 3 => trap: unreachable
;; run: twin-flow 2 => i32:9
;; run: twin-flow 0 => i32:9
;; run: twin-late-flow 2 => i32:9
;; run: twin-late-flow 0 => i32:9
;; run: twin-guard 9 => trap: unreachable
;; run: twin-guard 3 => i32:1
;; run: twin-late-guard 9 => trap: unreachable
;; run: twin-late-guard 3 => i32:1
;; run: twin-frame 2048 3 => i32:6
;; run: twin-keep-frame 2048 3 => i32:3
;; run: twin-far-frame 2048 3 => i32:6
;; run: twin-keep-type 7 => i32:7
;; run: twin-keep-ref 7 => i32:7
;; run: twin-keep-same 3 => i32:0
;; run: twin-keep-called 3 => i32:0
;; run: twin-keep-mine 7 => i32:37
;; run: twin-keep-const 3 => i32:3
;; run: twin-keep-read 7 => i32:7
;; run: twin-lone-count 3 => i32:3
;; run: twin-lone-flow 2 => i32:3
;; run: twin-lone-flow 0 => i32:7
;; run: apart-fwd 7 => i32:1
;; run: apart-fwd-w 7 => i32:1
;; run: apart-dead 7 => i32:100
;; run: apart-still 3 => i32:300
;; run: apart-first 7 3 => i32:105
;; run: apart-again 7 3 => i32:105
;; run: apart-vec 1024 1028 64 => i32:1
;; run: apart-vec 1028 1024 64 => i32:1
;; run: apart-vec-at 64 => i32:1
;; run: apart-row 0 => i32:4
;; run: apart-keep-w 7 => i32:37
;; run: apart-keep-own 7 => i32:37
;; run: apart-keep-field 7 => i32:79
;; run: apart-late-set 7 => i32:1
;; run: apart-edge-set 7 => i32:1
;; run: apart-set-i32 7 => i32:1
;; run: apart-set-i64 7 => i32:1
;; run: apart-set-f32 7 => i32:1
;; run: apart-set-f64 7 => i32:1
;; run: apart-set-v128 7 => i32:1
;; run: apart-set-ref 7 => i32:1
;; run: apart-read 7 => i32:0
;; run: apart-late-read 7 => i32:0
;; run: apart-same 3 => i32:0
;; run: apart-late-same 3 => i32:0
;; run: apart-called 3 => i32:0
;; run: apart-late-called 3 => i32:0
;; run: apart-count 3 => i32:0
;; run: apart-late-count 3 => i32:0
;; run: apart-called-count 3 => i32:0
;; run: apart-out 3 => trap: integer divide by zero
;; run: apart-late-out 3 => trap: integer divide by zero
;; run: apart-flow 2 => i32:3
;; run: apart-flow 0 => i32:7
;; run: apart-late-flow 2 => i32:3
;; run: apart-late-flow 0 => i32:7
;; run: apart-guard 9 => i32:0
;; run: apart-guard 3 => i32:0
;; run: apart-late-guard 9 => i32:0
;; run: apart-late-guard 3 => i32:0
;; run: apart-frame 2048 3 => i32:3
;; run: apart-keep-frame 2048 3 => i32:3
;; run: apart-far-frame 2048 3 => i32:6
;; run: apart-keep-type 7 => i32:7
;; run: apart-keep-ref 7 => i32:7
;; run: apart-keep-same 3 => i32:0
;; run: apart-keep-called 3 => i32:0
;; run: apart-keep-mine 7 => i32:37
;; run: apart-keep-const 3 => i32:3
;; run: apart-keep-read 7 => i32:7
;; run: apart-lone-count 3 => i32:3
;; run: apart-lone-flow 2 => i32:3
;; run: apart-lone-flow 0 => i32:7
;; run: mem-apart-fwd 7 => i32:1
;; run: mem-apart-set-i32 7 => i32:1
;; run: mem-twin-fwd 7 => i32:7
;; run: mem-twin-set-i32 7 => i32:1
;; run: glob-apart-fwd 7 => i32:1
;; run: glob-apart-set-i32 7 => i32:1
;; run: glob-twin-fwd 7 => i32:1
;; run: glob-twin-set-i32 7 => i32:7
(component
  (core module $X
    (memory (export "m") 1)
    (memory (export "w") i64 1)
    (data (memory 0) (i32.const 0) "\01\00\00\00\02\00\00\00\03\00\00\00\04")
    (data (memory 0) (i32.const 64) "\64")
    (global (export "i32") (mut i32) (i32.const 0))
    (global (export "i64") (mut i64) (i64.const 0))
    (global (export "f32") (mut f32) (f32.const 0))
    (global (export "f64") (mut f64) (f64.const 0))
    (global (export "v128") (mut v128) (v128.const i64x2 0 0))
    (global (export "ref") (mut funcref) (ref.null func))
    (global (export "k0") (export "k1") (export "k2") (export "k3") (export "k4") (export "k5") (export "k6") (export "k7") (export "k8") (export "k9") (export "k10") (export "k11") (export "k12") (export "k13") (export "k14") (export "k15") (export "k16") (export "k17") (export "k18") (export "k19") (export "k20") (export "k21") (export "k22") (export "k23") (export "k24") (export "k25") (export "k26") (export "k27") (export "k28") (export "k29") (export "k30") (export "k31") (export "k32") (export "k33") (export "k34") (export "k35") (export "k36") (export "k37") (export "k38") (export "k39") (export "k40") (export "k41") (export "k42") (export "k43") (export "k44") (export "k45") (export "k46") (export "k47") (export "k48") (export "k49") i64 (i64.const 0)))
  (core module $R
    (import "x" "w" (memory $w i64 1)) (import "x" "m" (memory $m 1))
    (export "w" (memory $w)) (export "m" (memory $m))
    (import "x" "ref" (global $ref (mut funcref)))
    (import "x" "v128" (global $v128 (mut v128)))
    (import "x" "f64" (global $f64 (mut f64)))
    (import "x" "f32" (global $f32 (mut f32)))
    (import "x" "i64" (global $i64 (mut i64)))
    (import "x" "i32" (global $i32 (mut i32)))
    (export "i32" (global $i32))
    (export "i64" (global $i64))
    (export "f32" (global $f32))
    (export "f64" (global $f64))
    (export "v128" (global $v128))
    (export "ref" (global $ref))
  )
  (core module $T
    (import "a" "m" (memory $m 1)) (import "a" "w" (memory $m_w i64 1))
    (import "a" "i32" (global $g_i32 (mut i32)))
    (import "a" "i64" (global $g_i64 (mut i64)))
    (import "a" "f32" (global $g_f32 (mut f32)))
    (import "a" "f64" (global $g_f64 (mut f64)))
    (import "a" "v128" (global $g_v128 (mut v128)))
    (import "a" "ref" (global $g_ref (mut funcref)))
    (import "b" "m" (memory $n 1)) (import "b" "w" (memory $n_w i64 1))
    (import "b" "i32" (global $h_i32 (mut i32)))
    (import "b" "i64" (global $h_i64 (mut i64)))
    (import "b" "f32" (global $h_f32 (mut f32)))
    (import "b" "f64" (global $h_f64 (mut f64)))
    (import "b" "v128" (global $h_v128 (mut v128)))
    (import "b" "ref" (global $h_ref (mut funcref)))
    (import "e" "i32" (global $far (mut i32)))
    (import "a" "k0" (global $k i64)) (import "a" "k1" (global i64)) (import "a" "k2" (global i64)) (import "a" "k3" (global i64)) (import "a" "k4" (global i64)) (import "a" "k5" (global i64)) (import "a" "k6" (global i64)) (import "a" "k7" (global i64)) (import "a" "k8" (global i64)) (import "a" "k9" (global i64)) (import "a" "k10" (global i64)) (import "a" "k11" (global i64)) (import "a" "k12" (global i64)) (import "a" "k13" (global i64)) (import "a" "k14" (global i64)) (import "a" "k15" (global i64)) (import "a" "k16" (global i64)) (import "a" "k17" (global i64)) (import "a" "k18" (global i64)) (import "a" "k19" (global i64)) (import "a" "k20" (global i64)) (import "a" "k21" (global i64)) (import "a" "k22" (global i64)) (import "a" "k23" (global i64)) (import "a" "k24" (global i64)) (import "a" "k25" (global i64)) (import "a" "k26" (global i64)) (import "a" "k27" (global i64)) (import "a" "k28" (global i64)) (import "a" "k29" (global i64)) (import "a" "k30" (global i64)) (import "a" "k31" (global i64)) (import "a" "k32" (global i64)) (import "a" "k33" (global i64)) (import "a" "k34" (global i64)) (import "a" "k35" (global i64)) (import "a" "k36" (global i64)) (import "a" "k37" (global i64)) (import "a" "k38" (global i64)) (import "a" "k39" (global i64)) (import "a" "k40" (global i64)) (import "a" "k41" (global i64)) (import "a" "k42" (global i64)) (import "a" "k43" (global i64)) (import "a" "k44" (global i64)) (import "a" "k45" (global i64)) (import "a" "k46" (global i64)) (import "a" "k47" (global i64)) (import "a" "k48" (global i64)) (import "a" "k49" (global i64))
    (import "c" "i32" (global $edge (mut i32))) (import "d" "i32" (global $late (mut i32))) (import "c" "k1" (global i64))
    (memory $own 1)
    (global $mine (mut i32) (i32.const 0))
    (type $box (struct (field (mut i32))))
    (global $held (ref $box) (struct.new $box (i32.const 0)))
    (elem declare func $set_h)
    (func $set_g (param i32) (global.set $g_i32 (local.get 0)))
    (func $set_h (param i32) (global.set $h_i64 (i64.extend_i32_s (local.get 0))))
    (func $get_h (result i32) (i32.wrap_i64 (global.get $h_i64)))
    ;; writes the slot under $g, as a function without a frame does its red zone
    (func $leaf (param i32) (i32.store $m (i32.sub (global.get $g_i32) (i32.const 8)) (local.get 0)))
    (func $far_frame (param $p i32) (param $k i32) (result i32) (local $s i32)
      (global.set $far (i32.add (local.get $p) (i32.const 64)))
      (i32.store $m (i32.add (local.get $p) (i32.const -8)) (i32.const 1))
      (loop $l
        (local.set $s (i32.add (local.get $s) (i32.load $m (i32.add (local.get $p) (i32.const -8)))))
        (call $leaf (local.get $k))
        (br_if $l (local.tee $k (i32.sub (local.get $k) (i32.const 1))))
      )
      (local.get $s))
    (func (export "fwd") (param $x i32) (result i32)
      (i32.store $m (i32.const 64) (i32.const 1)) (i32.store $n (i32.const 64) (local.get $x)) (i32.load $m (i32.const 64)))
    (func (export "fwd-w") (param $x i32) (result i32)
      (i32.store $m_w (i64.const 64) (i32.const 1)) (i32.store $n_w (i64.const 64) (local.get $x)) (i32.load $m_w (i64.const 64)))
    (func (export "dead") (param $x i32) (result i32) (local $s i32)
      (i32.store $m (i32.const 64) (local.get $x)) (local.set $s (i32.load $n (i32.const 64)))
      (i32.store $m (i32.const 64) (i32.const 5)) (local.get $s))
    (func (export "still") (param $k i32) (result i32) (local $s i32)
      (loop $l
        (local.set $s (i32.add (local.get $s) (i32.load $m (i32.const 64))))
        (i32.store $n (i32.const 64) (local.get $k))
        (br_if $l (local.tee $k (i32.sub (local.get $k) (i32.const 1))))
      )
      (local.get $s))
    (func (export "first") (param $x i32) (param $k i32) (result i32) (local $s i32)
      (loop $l
        (i32.store $m (i32.const 64) (local.get $x))
        (local.set $s (i32.add (local.get $s) (i32.load $n (i32.const 64))))
        (i32.store $n (i32.const 64) (local.get $k))
        (br_if $l (local.tee $k (i32.sub (local.get $k) (i32.const 1))))
      )
      (local.get $s))
    (func (export "again") (param $x i32) (param $k i32) (result i32) (local $s i32)
      (i32.store $m (i32.const 64) (local.get $x))
      (loop $l
        (local.set $s (i32.add (local.get $s) (i32.load $n (i32.const 64))))
        (i32.store $n (i32.const 64) (local.get $k))
        (i32.store $m (i32.const 64) (local.get $x))
        (br_if $l (local.tee $k (i32.sub (local.get $k) (i32.const 1))))
      )
      (local.get $s))
    (func (export "vec") (param $p i32) (param $q i32) (param $k i32) (result i32) (local $s i32)
      (loop $l
        (i32.store $n (local.get $q) (local.tee $s (i32.add (i32.load $m (local.get $p)) (i32.const 1))))
        (local.set $p (i32.add (local.get $p) (i32.const 4)))
        (local.set $q (i32.add (local.get $q) (i32.const 4)))
        (br_if $l (local.tee $k (i32.sub (local.get $k) (i32.const 1))))
      )
      (local.get $s))
    (func (export "vec-at") (param $k i32) (result i32) (local $s i32) (local $p i32)
      (loop $l
        (i32.store $n offset=1028 (local.get $p) (local.tee $s (i32.add (i32.load $m offset=1024 (local.get $p)) (i32.const 1))))
        (local.set $p (i32.add (local.get $p) (i32.const 4)))
        (br_if $l (local.tee $k (i32.sub (local.get $k) (i32.const 1))))
      )
      (local.get $s))
    (func (export "row") (param $p i32) (result i32)
      (i32.store $n offset=4 (local.get $p) (i32.load $m offset=0 (local.get $p)))
      (i32.store $n offset=8 (local.get $p) (i32.load $m offset=4 (local.get $p)))
      (i32.store $n offset=12 (local.get $p) (i32.load $m offset=8 (local.get $p)))
      (i32.store $n offset=16 (local.get $p) (i32.load $m offset=12 (local.get $p)))
      (i32.load $n offset=16 (local.get $p)))
    (func (export "keep-w") (param $x i32) (result i32) (local $s i32)
      (i32.store $m_w (i64.const 64) (i32.const 3)) (i32.store $m (i32.const 64) (local.get $x)) (local.set $s (i32.load $m_w (i64.const 64)))
      (i32.store $m_w (i64.const 64) (i32.const 9)) (i32.add (i32.mul (local.get $s) (i32.const 10)) (i32.load $m (i32.const 64))))
    (func (export "keep-own") (param $x i32) (result i32) (local $s i32)
      (i32.store $own (i32.const 64) (i32.const 3)) (i32.store $m (i32.const 64) (local.get $x)) (local.set $s (i32.load $own (i32.const 64)))
      (i32.store $own (i32.const 64) (i32.const 9)) (i32.add (i32.mul (local.get $s) (i32.const 10)) (i32.load $m (i32.const 64))))
    (func (export "keep-field") (param $x i32) (result i32) (local $s i32)
      (struct.set $box 0 (global.get $held) (i32.const 9)) (i32.store $m (i32.const 64) (local.get $x)) (local.set $s (struct.get $box 0 (global.get $held)))
      (struct.set $box 0 (global.get $held) (i32.const 5)) (i32.add (i32.mul (i32.load $m (i32.const 64)) (i32.const 10)) (local.get $s)))
    (func (export "late-set") (param $x i32) (result i32)
      (global.set $g_i32 (i32.const 1)) (global.set $late (local.get $x)) (global.get $g_i32))
    (func (export "edge-set") (param $x i32) (result i32)
      (global.set $edge (i32.const 1)) (global.set $g_i32 (local.get $x)) (global.get $edge))
    (func (export "set-i32") (param $x i32) (result i32)
      (global.set $g_i32 (i32.const 1)) (global.set $h_i32 (local.get $x)) (global.get $g_i32))
    (func (export "set-i64") (param $x i32) (result i32)
      (global.set $g_i64 (i64.extend_i32_s (i32.const 1))) (global.set $h_i64 (i64.extend_i32_s (local.get $x))) (i32.wrap_i64 (global.get $g_i64)))
    (func (export "set-f32") (param $x i32) (result i32)
      (global.set $g_f32 (f32.convert_i32_s (i32.const 1))) (global.set $h_f32 (f32.convert_i32_s (local.get $x))) (i32.trunc_f32_s (global.get $g_f32)))
    (func (export "set-f64") (param $x i32) (result i32)
      (global.set $g_f64 (f64.convert_i32_s (i32.const 1))) (global.set $h_f64 (f64.convert_i32_s (local.get $x))) (i32.trunc_f64_s (global.get $g_f64)))
    (func (export "set-v128") (param $x i32) (result i32)
      (global.set $g_v128 (i32x4.splat (i32.const 1))) (global.set $h_v128 (i32x4.splat (local.get $x))) (i32x4.extract_lane 2 (global.get $g_v128)))
    (func (export "set-ref") (param $x i32) (result i32) (local $s i32)
      (global.set $g_ref (ref.null func)) (global.set $h_ref (ref.func $set_h)) (ref.is_null (global.get $g_ref)))
    (func (export "read") (param $x i32) (result i32) (local $s i32)
      (global.set $g_i32 (local.get $x)) (local.set $s (global.get $h_i32)) (global.set $g_i32 (i32.const 5)) (local.get $s))
    (func (export "late-read") (param $x i32) (result i32) (local $s i32)
      (global.set $g_i32 (local.get $x)) (local.set $s (global.get $late)) (global.set $g_i32 (i32.const 5)) (local.get $s))
    (func (export "same") (param $k i32) (result i32) (local $s i32)
      (loop $l
        (local.set $s (i32.add (local.get $s) (i32.wrap_i64 (global.get $g_i64))))
        (global.set $h_i64 (i64.extend_i32_s (local.get $k)))
        (br_if $l (local.tee $k (i32.sub (local.get $k) (i32.const 1))))
      )
      (local.get $s))
    (func (export "late-same") (param $k i32) (result i32) (local $s i32)
      (loop $l
        (local.set $s (i32.add (local.get $s) (global.get $late)))
        (global.set $g_i32 (local.get $k))
        (br_if $l (local.tee $k (i32.sub (local.get $k) (i32.const 1))))
      )
      (local.get $s))
    (func (export "called") (param $k i32) (result i32) (local $s i32)
      (loop $l
        (local.set $s (i32.add (local.get $s) (i32.wrap_i64 (global.get $g_i64))))
        (call $set_h (local.get $k))
        (br_if $l (local.tee $k (i32.sub (local.get $k) (i32.const 1))))
      )
      (local.get $s))
    (func (export "late-called") (param $k i32) (result i32) (local $s i32)
      (loop $l
        (local.set $s (i32.add (local.get $s) (global.get $late)))
        (call $set_g (local.get $k))
        (br_if $l (local.tee $k (i32.sub (local.get $k) (i32.const 1))))
      )
      (local.get $s))
    (func (export "count") (param $k i32) (result i32) (local $s i32)
      (loop $l
        (global.set $g_i64 (i64.add (global.get $g_i64) (i64.const 1)))
        (local.set $s (i32.add (local.get $s) (i32.wrap_i64 (global.get $h_i64))))
        (br_if $l (local.tee $k (i32.sub (local.get $k) (i32.const 1))))
      )
      (local.get $s))
    (func (export "late-count") (param $k i32) (result i32) (local $s i32)
      (loop $l
        (global.set $g_i32 (i32.add (global.get $g_i32) (i32.const 1)))
        (local.set $s (i32.add (local.get $s) (global.get $late)))
        (br_if $l (local.tee $k (i32.sub (local.get $k) (i32.const 1))))
      )
      (local.get $s))
    (func (export "called-count") (param $k i32) (result i32) (local $s i32)
      (loop $l
        (global.set $g_i64 (i64.add (global.get $g_i64) (i64.const 1)))
        (local.set $s (i32.add (local.get $s) (call $get_h)))
        (br_if $l (local.tee $k (i32.sub (local.get $k) (i32.const 1))))
      )
      (local.get $s))
    (func (export "out") (param $k i32) (result i32)
      (loop $l
        (global.set $g_i32 (i32.add (global.get $g_i32) (i32.const 1)))
        (br_if $l (local.tee $k (i32.sub (local.get $k) (i32.const 1)))))
      (drop (i32.div_u (i32.const 1) (global.get $h_i32))) (unreachable))
    (func (export "late-out") (param $k i32) (result i32)
      (loop $l
        (global.set $g_i32 (i32.add (global.get $g_i32) (i32.const 1)))
        (br_if $l (local.tee $k (i32.sub (local.get $k) (i32.const 1)))))
      (drop (i32.div_u (i32.const 1) (global.get $late))) (unreachable))
    (func (export "flow") (param $x i32) (result i32)
      (if (local.get $x) (then (global.set $g_i32 (i32.add (global.get $g_i32) (i32.const 1)))) (else (global.set $g_i32 (i32.const 7))))
      (global.set $h_i32 (i32.add (global.get $h_i32) (i32.const 2)))
      (if (i32.gt_u (local.get $x) (i32.const 1)) (then (global.set $g_i32 (i32.mul (global.get $g_i32) (i32.const 3)))))
      (global.get $g_i32))
    (func (export "late-flow") (param $x i32) (result i32)
      (if (local.get $x) (then (global.set $g_i32 (i32.add (global.get $g_i32) (i32.const 1)))) (else (global.set $g_i32 (i32.const 7))))
      (global.set $late (i32.add (global.get $late) (i32.const 2)))
      (if (i32.gt_u (local.get $x) (i32.const 1)) (then (global.set $g_i32 (i32.mul (global.get $g_i32) (i32.const 3)))))
      (global.get $g_i32))
    (func (export "guard") (param $k i32) (result i32)
      (loop $l
        (if (i32.gt_u (global.get $g_i32) (i32.const 5)) (then (unreachable)))
        (global.set $h_i32 (local.get $k))
        (br_if $l (local.tee $k (i32.sub (local.get $k) (i32.const 1)))))
      (global.get $g_i32))
    (func (export "late-guard") (param $k i32) (result i32)
      (loop $l
        (if (i32.gt_u (global.get $g_i32) (i32.const 5)) (then (unreachable)))
        (global.set $late (local.get $k))
        (br_if $l (local.tee $k (i32.sub (local.get $k) (i32.const 1)))))
      (global.get $g_i32))
    (func (export "frame") (param $p i32) (param $k i32) (result i32) (local $s i32)
      (global.set $g_i32 (local.get $p)) (global.set $h_i32 (i32.add (local.get $p) (i32.const 64)))
      (i32.store $m (i32.add (local.get $p) (i32.const 56)) (i32.const 1))
      (loop $l
        (local.set $s (i32.add (local.get $s) (i32.load $m (i32.add (local.get $p) (i32.const 56)))))
        (call $leaf (local.get $k))
        (br_if $l (local.tee $k (i32.sub (local.get $k) (i32.const 1))))
      )
      (local.get $s))
    (func (export "keep-frame") (param $p i32) (param $k i32) (result i32) (local $s i32)
      (global.set $g_i32 (local.get $p)) (global.set $g_i64 (i64.extend_i32_u (i32.add (local.get $p) (i32.const 64))))
      (i32.store $m (i32.add (local.get $p) (i32.const 56)) (i32.const 1))
      (loop $l
        (local.set $s (i32.add (local.get $s) (i32.load $m (i32.add (local.get $p) (i32.const 56)))))
        (call $leaf (local.get $k))
        (br_if $l (local.tee $k (i32.sub (local.get $k) (i32.const 1))))
      )
      (local.get $s))
    (func (export "far-frame") (param $p i32) (param $k i32) (result i32) (local $s i32)
      (call $set_g (local.get $p)) (call $far_frame (local.get $p) (local.get $k)))
    (func (export "keep-type") (param $x i32) (result i32)
      (global.set $g_i32 (local.get $x)) (global.set $g_i64 (i64.const 9)) (global.get $g_i32))
    (func (export "keep-ref") (param $x i32) (result i32)
      (global.set $g_i32 (local.get $x)) (global.set $g_ref (ref.null func)) (global.get $g_i32))
    (func (export "keep-same") (param $k i32) (result i32) (local $s i32)
      (loop $l
        (local.set $s (i32.add (local.get $s) (global.get $g_i32)))
        (global.set $g_i64 (i64.extend_i32_s (local.get $k)))
        (br_if $l (local.tee $k (i32.sub (local.get $k) (i32.const 1))))
      )
      (local.get $s))
    (func (export "keep-called") (param $k i32) (result i32) (local $s i32)
      (loop $l
        (local.set $s (i32.add (local.get $s) (global.get $g_i32)))
        (call $set_h (local.get $k))
        (br_if $l (local.tee $k (i32.sub (local.get $k) (i32.const 1))))
      )
      (local.get $s))
    (func (export "keep-mine") (param $x i32) (result i32) (local $s i32)
      (global.set $mine (i32.const 3)) (global.set $g_i32 (local.get $x)) (local.set $s (global.get $mine))
      (global.set $mine (i32.const 9)) (i32.add (i32.mul (local.get $s) (i32.const 10)) (global.get $g_i32)))
    (func (export "keep-const") (param $k i32) (result i32) (local $s i32)
      (loop $l
        (global.set $g_i64 (i64.add (global.get $g_i64) (i64.const 1)))
        (local.set $s (i32.add (local.get $s) (i32.wrap_i64 (global.get $k))))
        (br_if $l (local.tee $k (i32.sub (local.get $k) (i32.const 1))))
      )
      (local.get $s) (i32.add (i32.wrap_i64 (global.get $g_i64))))
    (func (export "keep-read") (param $x i32) (result i32) (local $s i32)
      (local.set $s (i32.wrap_i64 (global.get $k))) (global.set $g_i64 (i64.extend_i32_s (local.get $x)))
      (i32.add (i32.add (local.get $s) (i32.wrap_i64 (global.get $k))) (i32.wrap_i64 (global.get $g_i64))))
    (func (export "lone-count") (param $k i32) (result i32) (local $s i32)
      (loop $l
        (global.set $g_i32 (i32.add (global.get $g_i32) (i32.const 1)))
        (br_if $l (local.tee $k (i32.sub (local.get $k) (i32.const 1))))
      )
      (local.get $s) (i32.add (global.get $g_i32)))
    (func (export "lone-flow") (param $x i32) (result i32)
      (if (local.get $x) (then (global.set $g_i32 (i32.add (global.get $g_i32) (i32.const 1)))) (else (global.set $g_i32 (i32.const 7))))
      (if (i32.gt_u (local.get $x) (i32.const 1)) (then (global.set $g_i32 (i32.mul (global.get $g_i32) (i32.const 3)))))
      (global.get $g_i32))
  )
  (core module $A
    (import "a" "m" (memory $m 1)) (import "a" "w" (memory $m_w i64 1))
    (import "a" "i32" (global $g_i32 (mut i32)))
    (import "a" "i64" (global $g_i64 (mut i64)))
    (import "a" "f32" (global $g_f32 (mut f32)))
    (import "a" "f64" (global $g_f64 (mut f64)))
    (import "a" "v128" (global $g_v128 (mut v128)))
    (import "a" "ref" (global $g_ref (mut funcref)))
    (import "b" "m" (memory $n 1)) (import "b" "w" (memory $n_w i64 1))
    (import "b" "i32" (global $h_i32 (mut i32)))
    (import "b" "i64" (global $h_i64 (mut i64)))
    (import "b" "f32" (global $h_f32 (mut f32)))
    (import "b" "f64" (global $h_f64 (mut f64)))
    (import "b" "v128" (global $h_v128 (mut v128)))
    (import "b" "ref" (global $h_ref (mut funcref)))
    (import "e" "i32" (global $far (mut i32)))
    (import "a" "k0" (global $k i64)) (import "a" "k1" (global i64)) (import "a" "k2" (global i64)) (import "a" "k3" (global i64)) (import "a" "k4" (global i64)) (import "a" "k5" (global i64)) (import "a" "k6" (global i64)) (import "a" "k7" (global i64)) (import "a" "k8" (global i64)) (import "a" "k9" (global i64)) (import "a" "k10" (global i64)) (import "a" "k11" (global i64)) (import "a" "k12" (global i64)) (import "a" "k13" (global i64)) (import "a" "k14" (global i64)) (import "a" "k15" (global i64)) (import "a" "k16" (global i64)) (import "a" "k17" (global i64)) (import "a" "k18" (global i64)) (import "a" "k19" (global i64)) (import "a" "k20" (global i64)) (import "a" "k21" (global i64)) (import "a" "k22" (global i64)) (import "a" "k23" (global i64)) (import "a" "k24" (global i64)) (import "a" "k25" (global i64)) (import "a" "k26" (global i64)) (import "a" "k27" (global i64)) (import "a" "k28" (global i64)) (import "a" "k29" (global i64)) (import "a" "k30" (global i64)) (import "a" "k31" (global i64)) (import "a" "k32" (global i64)) (import "a" "k33" (global i64)) (import "a" "k34" (global i64)) (import "a" "k35" (global i64)) (import "a" "k36" (global i64)) (import "a" "k37" (global i64)) (import "a" "k38" (global i64)) (import "a" "k39" (global i64)) (import "a" "k40" (global i64)) (import "a" "k41" (global i64)) (import "a" "k42" (global i64)) (import "a" "k43" (global i64)) (import "a" "k44" (global i64)) (import "a" "k45" (global i64)) (import "a" "k46" (global i64)) (import "a" "k47" (global i64)) (import "a" "k48" (global i64)) (import "a" "k49" (global i64))
    (import "c" "i32" (global $edge (mut i32))) (import "d" "i32" (global $late (mut i32))) (import "c" "k1" (global i64))
    (memory $own 1)
    (global $mine (mut i32) (i32.const 0))
    (type $box (struct (field (mut i32))))
    (global $held (ref $box) (struct.new $box (i32.const 0)))
    (elem declare func $set_h)
    (func $set_g (param i32) (global.set $g_i32 (local.get 0)))
    (func $set_h (param i32) (global.set $h_i64 (i64.extend_i32_s (local.get 0))))
    (func $get_h (result i32) (i32.wrap_i64 (global.get $h_i64)))
    ;; writes the slot under $g, as a function without a frame does its red zone
    (func $leaf (param i32) (i32.store $m (i32.sub (global.get $g_i32) (i32.const 8)) (local.get 0)))
    (func $far_frame (param $p i32) (param $k i32) (result i32) (local $s i32)
      (global.set $far (i32.add (local.get $p) (i32.const 64)))
      (i32.store $m (i32.add (local.get $p) (i32.const -8)) (i32.const 1))
      (loop $l
        (local.set $s (i32.add (local.get $s) (i32.load $m (i32.add (local.get $p) (i32.const -8)))))
        (call $leaf (local.get $k))
        (br_if $l (local.tee $k (i32.sub (local.get $k) (i32.const 1))))
      )
      (local.get $s))
    (func (export "fwd") (param $x i32) (result i32)
      (i32.store $m (i32.const 64) (i32.const 1)) (i32.store $n (i32.const 64) (local.get $x)) (i32.load $m (i32.const 64)))
    (func (export "fwd-w") (param $x i32) (result i32)
      (i32.store $m_w (i64.const 64) (i32.const 1)) (i32.store $n_w (i64.const 64) (local.get $x)) (i32.load $m_w (i64.const 64)))
    (func (export "dead") (param $x i32) (result i32) (local $s i32)
      (i32.store $m (i32.const 64) (local.get $x)) (local.set $s (i32.load $n (i32.const 64)))
      (i32.store $m (i32.const 64) (i32.const 5)) (local.get $s))
    (func (export "still") (param $k i32) (result i32) (local $s i32)
      (loop $l
        (local.set $s (i32.add (local.get $s) (i32.load $m (i32.const 64))))
        (i32.store $n (i32.const 64) (local.get $k))
        (br_if $l (local.tee $k (i32.sub (local.get $k) (i32.const 1))))
      )
      (local.get $s))
    (func (export "first") (param $x i32) (param $k i32) (result i32) (local $s i32)
      (loop $l
        (i32.store $m (i32.const 64) (local.get $x))
        (local.set $s (i32.add (local.get $s) (i32.load $n (i32.const 64))))
        (i32.store $n (i32.const 64) (local.get $k))
        (br_if $l (local.tee $k (i32.sub (local.get $k) (i32.const 1))))
      )
      (local.get $s))
    (func (export "again") (param $x i32) (param $k i32) (result i32) (local $s i32)
      (i32.store $m (i32.const 64) (local.get $x))
      (loop $l
        (local.set $s (i32.add (local.get $s) (i32.load $n (i32.const 64))))
        (i32.store $n (i32.const 64) (local.get $k))
        (i32.store $m (i32.const 64) (local.get $x))
        (br_if $l (local.tee $k (i32.sub (local.get $k) (i32.const 1))))
      )
      (local.get $s))
    (func (export "vec") (param $p i32) (param $q i32) (param $k i32) (result i32) (local $s i32)
      (loop $l
        (i32.store $n (local.get $q) (local.tee $s (i32.add (i32.load $m (local.get $p)) (i32.const 1))))
        (local.set $p (i32.add (local.get $p) (i32.const 4)))
        (local.set $q (i32.add (local.get $q) (i32.const 4)))
        (br_if $l (local.tee $k (i32.sub (local.get $k) (i32.const 1))))
      )
      (local.get $s))
    (func (export "vec-at") (param $k i32) (result i32) (local $s i32) (local $p i32)
      (loop $l
        (i32.store $n offset=1028 (local.get $p) (local.tee $s (i32.add (i32.load $m offset=1024 (local.get $p)) (i32.const 1))))
        (local.set $p (i32.add (local.get $p) (i32.const 4)))
        (br_if $l (local.tee $k (i32.sub (local.get $k) (i32.const 1))))
      )
      (local.get $s))
    (func (export "row") (param $p i32) (result i32)
      (i32.store $n offset=4 (local.get $p) (i32.load $m offset=0 (local.get $p)))
      (i32.store $n offset=8 (local.get $p) (i32.load $m offset=4 (local.get $p)))
      (i32.store $n offset=12 (local.get $p) (i32.load $m offset=8 (local.get $p)))
      (i32.store $n offset=16 (local.get $p) (i32.load $m offset=12 (local.get $p)))
      (i32.load $n offset=16 (local.get $p)))
    (func (export "keep-w") (param $x i32) (result i32) (local $s i32)
      (i32.store $m_w (i64.const 64) (i32.const 3)) (i32.store $m (i32.const 64) (local.get $x)) (local.set $s (i32.load $m_w (i64.const 64)))
      (i32.store $m_w (i64.const 64) (i32.const 9)) (i32.add (i32.mul (local.get $s) (i32.const 10)) (i32.load $m (i32.const 64))))
    (func (export "keep-own") (param $x i32) (result i32) (local $s i32)
      (i32.store $own (i32.const 64) (i32.const 3)) (i32.store $m (i32.const 64) (local.get $x)) (local.set $s (i32.load $own (i32.const 64)))
      (i32.store $own (i32.const 64) (i32.const 9)) (i32.add (i32.mul (local.get $s) (i32.const 10)) (i32.load $m (i32.const 64))))
    (func (export "keep-field") (param $x i32) (result i32) (local $s i32)
      (struct.set $box 0 (global.get $held) (i32.const 9)) (i32.store $m (i32.const 64) (local.get $x)) (local.set $s (struct.get $box 0 (global.get $held)))
      (struct.set $box 0 (global.get $held) (i32.const 5)) (i32.add (i32.mul (i32.load $m (i32.const 64)) (i32.const 10)) (local.get $s)))
    (func (export "late-set") (param $x i32) (result i32)
      (global.set $g_i32 (i32.const 1)) (global.set $late (local.get $x)) (global.get $g_i32))
    (func (export "edge-set") (param $x i32) (result i32)
      (global.set $edge (i32.const 1)) (global.set $g_i32 (local.get $x)) (global.get $edge))
    (func (export "set-i32") (param $x i32) (result i32)
      (global.set $g_i32 (i32.const 1)) (global.set $h_i32 (local.get $x)) (global.get $g_i32))
    (func (export "set-i64") (param $x i32) (result i32)
      (global.set $g_i64 (i64.extend_i32_s (i32.const 1))) (global.set $h_i64 (i64.extend_i32_s (local.get $x))) (i32.wrap_i64 (global.get $g_i64)))
    (func (export "set-f32") (param $x i32) (result i32)
      (global.set $g_f32 (f32.convert_i32_s (i32.const 1))) (global.set $h_f32 (f32.convert_i32_s (local.get $x))) (i32.trunc_f32_s (global.get $g_f32)))
    (func (export "set-f64") (param $x i32) (result i32)
      (global.set $g_f64 (f64.convert_i32_s (i32.const 1))) (global.set $h_f64 (f64.convert_i32_s (local.get $x))) (i32.trunc_f64_s (global.get $g_f64)))
    (func (export "set-v128") (param $x i32) (result i32)
      (global.set $g_v128 (i32x4.splat (i32.const 1))) (global.set $h_v128 (i32x4.splat (local.get $x))) (i32x4.extract_lane 2 (global.get $g_v128)))
    (func (export "set-ref") (param $x i32) (result i32) (local $s i32)
      (global.set $g_ref (ref.null func)) (global.set $h_ref (ref.func $set_h)) (ref.is_null (global.get $g_ref)))
    (func (export "read") (param $x i32) (result i32) (local $s i32)
      (global.set $g_i32 (local.get $x)) (local.set $s (global.get $h_i32)) (global.set $g_i32 (i32.const 5)) (local.get $s))
    (func (export "late-read") (param $x i32) (result i32) (local $s i32)
      (global.set $g_i32 (local.get $x)) (local.set $s (global.get $late)) (global.set $g_i32 (i32.const 5)) (local.get $s))
    (func (export "same") (param $k i32) (result i32) (local $s i32)
      (loop $l
        (local.set $s (i32.add (local.get $s) (i32.wrap_i64 (global.get $g_i64))))
        (global.set $h_i64 (i64.extend_i32_s (local.get $k)))
        (br_if $l (local.tee $k (i32.sub (local.get $k) (i32.const 1))))
      )
      (local.get $s))
    (func (export "late-same") (param $k i32) (result i32) (local $s i32)
      (loop $l
        (local.set $s (i32.add (local.get $s) (global.get $late)))
        (global.set $g_i32 (local.get $k))
        (br_if $l (local.tee $k (i32.sub (local.get $k) (i32.const 1))))
      )
      (local.get $s))
    (func (export "called") (param $k i32) (result i32) (local $s i32)
      (loop $l
        (local.set $s (i32.add (local.get $s) (i32.wrap_i64 (global.get $g_i64))))
        (call $set_h (local.get $k))
        (br_if $l (local.tee $k (i32.sub (local.get $k) (i32.const 1))))
      )
      (local.get $s))
    (func (export "late-called") (param $k i32) (result i32) (local $s i32)
      (loop $l
        (local.set $s (i32.add (local.get $s) (global.get $late)))
        (call $set_g (local.get $k))
        (br_if $l (local.tee $k (i32.sub (local.get $k) (i32.const 1))))
      )
      (local.get $s))
    (func (export "count") (param $k i32) (result i32) (local $s i32)
      (loop $l
        (global.set $g_i64 (i64.add (global.get $g_i64) (i64.const 1)))
        (local.set $s (i32.add (local.get $s) (i32.wrap_i64 (global.get $h_i64))))
        (br_if $l (local.tee $k (i32.sub (local.get $k) (i32.const 1))))
      )
      (local.get $s))
    (func (export "late-count") (param $k i32) (result i32) (local $s i32)
      (loop $l
        (global.set $g_i32 (i32.add (global.get $g_i32) (i32.const 1)))
        (local.set $s (i32.add (local.get $s) (global.get $late)))
        (br_if $l (local.tee $k (i32.sub (local.get $k) (i32.const 1))))
      )
      (local.get $s))
    (func (export "called-count") (param $k i32) (result i32) (local $s i32)
      (loop $l
        (global.set $g_i64 (i64.add (global.get $g_i64) (i64.const 1)))
        (local.set $s (i32.add (local.get $s) (call $get_h)))
        (br_if $l (local.tee $k (i32.sub (local.get $k) (i32.const 1))))
      )
      (local.get $s))
    (func (export "out") (param $k i32) (result i32)
      (loop $l
        (global.set $g_i32 (i32.add (global.get $g_i32) (i32.const 1)))
        (br_if $l (local.tee $k (i32.sub (local.get $k) (i32.const 1)))))
      (drop (i32.div_u (i32.const 1) (global.get $h_i32))) (unreachable))
    (func (export "late-out") (param $k i32) (result i32)
      (loop $l
        (global.set $g_i32 (i32.add (global.get $g_i32) (i32.const 1)))
        (br_if $l (local.tee $k (i32.sub (local.get $k) (i32.const 1)))))
      (drop (i32.div_u (i32.const 1) (global.get $late))) (unreachable))
    (func (export "flow") (param $x i32) (result i32)
      (if (local.get $x) (then (global.set $g_i32 (i32.add (global.get $g_i32) (i32.const 1)))) (else (global.set $g_i32 (i32.const 7))))
      (global.set $h_i32 (i32.add (global.get $h_i32) (i32.const 2)))
      (if (i32.gt_u (local.get $x) (i32.const 1)) (then (global.set $g_i32 (i32.mul (global.get $g_i32) (i32.const 3)))))
      (global.get $g_i32))
    (func (export "late-flow") (param $x i32) (result i32)
      (if (local.get $x) (then (global.set $g_i32 (i32.add (global.get $g_i32) (i32.const 1)))) (else (global.set $g_i32 (i32.const 7))))
      (global.set $late (i32.add (global.get $late) (i32.const 2)))
      (if (i32.gt_u (local.get $x) (i32.const 1)) (then (global.set $g_i32 (i32.mul (global.get $g_i32) (i32.const 3)))))
      (global.get $g_i32))
    (func (export "guard") (param $k i32) (result i32)
      (loop $l
        (if (i32.gt_u (global.get $g_i32) (i32.const 5)) (then (unreachable)))
        (global.set $h_i32 (local.get $k))
        (br_if $l (local.tee $k (i32.sub (local.get $k) (i32.const 1)))))
      (global.get $g_i32))
    (func (export "late-guard") (param $k i32) (result i32)
      (loop $l
        (if (i32.gt_u (global.get $g_i32) (i32.const 5)) (then (unreachable)))
        (global.set $late (local.get $k))
        (br_if $l (local.tee $k (i32.sub (local.get $k) (i32.const 1)))))
      (global.get $g_i32))
    (func (export "frame") (param $p i32) (param $k i32) (result i32) (local $s i32)
      (global.set $g_i32 (local.get $p)) (global.set $h_i32 (i32.add (local.get $p) (i32.const 64)))
      (i32.store $m (i32.add (local.get $p) (i32.const 56)) (i32.const 1))
      (loop $l
        (local.set $s (i32.add (local.get $s) (i32.load $m (i32.add (local.get $p) (i32.const 56)))))
        (call $leaf (local.get $k))
        (br_if $l (local.tee $k (i32.sub (local.get $k) (i32.const 1))))
      )
      (local.get $s))
    (func (export "keep-frame") (param $p i32) (param $k i32) (result i32) (local $s i32)
      (global.set $g_i32 (local.get $p)) (global.set $g_i64 (i64.extend_i32_u (i32.add (local.get $p) (i32.const 64))))
      (i32.store $m (i32.add (local.get $p) (i32.const 56)) (i32.const 1))
      (loop $l
        (local.set $s (i32.add (local.get $s) (i32.load $m (i32.add (local.get $p) (i32.const 56)))))
        (call $leaf (local.get $k))
        (br_if $l (local.tee $k (i32.sub (local.get $k) (i32.const 1))))
      )
      (local.get $s))
    (func (export "far-frame") (param $p i32) (param $k i32) (result i32) (local $s i32)
      (call $set_g (local.get $p)) (call $far_frame (local.get $p) (local.get $k)))
    (func (export "keep-type") (param $x i32) (result i32)
      (global.set $g_i32 (local.get $x)) (global.set $g_i64 (i64.const 9)) (global.get $g_i32))
    (func (export "keep-ref") (param $x i32) (result i32)
      (global.set $g_i32 (local.get $x)) (global.set $g_ref (ref.null func)) (global.get $g_i32))
    (func (export "keep-same") (param $k i32) (result i32) (local $s i32)
      (loop $l
        (local.set $s (i32.add (local.get $s) (global.get $g_i32)))
        (global.set $g_i64 (i64.extend_i32_s (local.get $k)))
        (br_if $l (local.tee $k (i32.sub (local.get $k) (i32.const 1))))
      )
      (local.get $s))
    (func (export "keep-called") (param $k i32) (result i32) (local $s i32)
      (loop $l
        (local.set $s (i32.add (local.get $s) (global.get $g_i32)))
        (call $set_h (local.get $k))
        (br_if $l (local.tee $k (i32.sub (local.get $k) (i32.const 1))))
      )
      (local.get $s))
    (func (export "keep-mine") (param $x i32) (result i32) (local $s i32)
      (global.set $mine (i32.const 3)) (global.set $g_i32 (local.get $x)) (local.set $s (global.get $mine))
      (global.set $mine (i32.const 9)) (i32.add (i32.mul (local.get $s) (i32.const 10)) (global.get $g_i32)))
    (func (export "keep-const") (param $k i32) (result i32) (local $s i32)
      (loop $l
        (global.set $g_i64 (i64.add (global.get $g_i64) (i64.const 1)))
        (local.set $s (i32.add (local.get $s) (i32.wrap_i64 (global.get $k))))
        (br_if $l (local.tee $k (i32.sub (local.get $k) (i32.const 1))))
      )
      (local.get $s) (i32.add (i32.wrap_i64 (global.get $g_i64))))
    (func (export "keep-read") (param $x i32) (result i32) (local $s i32)
      (local.set $s (i32.wrap_i64 (global.get $k))) (global.set $g_i64 (i64.extend_i32_s (local.get $x)))
      (i32.add (i32.add (local.get $s) (i32.wrap_i64 (global.get $k))) (i32.wrap_i64 (global.get $g_i64))))
    (func (export "lone-count") (param $k i32) (result i32) (local $s i32)
      (loop $l
        (global.set $g_i32 (i32.add (global.get $g_i32) (i32.const 1)))
        (br_if $l (local.tee $k (i32.sub (local.get $k) (i32.const 1))))
      )
      (local.get $s) (i32.add (global.get $g_i32)))
    (func (export "lone-flow") (param $x i32) (result i32)
      (if (local.get $x) (then (global.set $g_i32 (i32.add (global.get $g_i32) (i32.const 1)))) (else (global.set $g_i32 (i32.const 7))))
      (if (i32.gt_u (local.get $x) (i32.const 1)) (then (global.set $g_i32 (i32.mul (global.get $g_i32) (i32.const 3)))))
      (global.get $g_i32))
  )
  (core module $M
    (import "a" "m" (memory $m 1)) (import "a" "i32" (global $g_i32 (mut i32)))
    (import "b" "m" (memory $n 1)) (import "b" "i32" (global $h_i32 (mut i32)))
    (func (export "fwd") (param $x i32) (result i32)
      (i32.store $m (i32.const 64) (i32.const 1)) (i32.store $n (i32.const 64) (local.get $x)) (i32.load $m (i32.const 64)))
    (func (export "set-i32") (param $x i32) (result i32)
      (global.set $g_i32 (i32.const 1)) (global.set $h_i32 (local.get $x)) (global.get $g_i32))
  )
  (core module $G
    (import "a" "m" (memory $m 1)) (import "a" "i32" (global $g_i32 (mut i32)))
    (import "b" "m" (memory $n 1)) (import "b" "i32" (global $h_i32 (mut i32)))
    (func (export "fwd") (param $x i32) (result i32)
      (i32.store $m (i32.const 64) (i32.const 1)) (i32.store $n (i32.const 64) (local.get $x)) (i32.load $m (i32.const 64)))
    (func (export "set-i32") (param $x i32) (result i32)
      (global.set $g_i32 (i32.const 1)) (global.set $h_i32 (local.get $x)) (global.get $g_i32))
  )
  (core instance $one (instantiate $X))
  (core instance $two (instantiate $X))
  (core instance $three (instantiate $X))
  (core instance $four (instantiate $X))
  (core instance $five (instantiate $X))
  (core instance $once (instantiate $R (with "x" (instance $one))))
  (core instance $again (instantiate $R (with "x" (instance $once))))
  (core instance $mem (export "m" (memory $again "m")) (export "i32" (global $two "i32")))
  (core instance $glob (export "m" (memory $two "m")) (export "i32" (global $again "i32")))
  (core instance $twin (instantiate $T (with "a" (instance $one)) (with "b" (instance $again)) (with "c" (instance $one)) (with "d" (instance $one)) (with "e" (instance $two))))
  (func (export "twin-fwd") (param "x" s32) (result s32) (canon lift (core func $twin "fwd")))
  (func (export "twin-fwd-w") (param "x" s32) (result s32) (canon lift (core func $twin "fwd-w")))
  (func (export "twin-dead") (param "x" s32) (result s32) (canon lift (core func $twin "dead")))
  (func (export "twin-still") (param "k" s32) (result s32) (canon lift (core func $twin "still")))
  (func (export "twin-first") (param "x" s32) (param "k" s32) (result s32) (canon lift (core func $twin "first")))
  (func (export "twin-again") (param "x" s32) (param "k" s32) (result s32) (canon lift (core func $twin "again")))
  (func (export "twin-vec") (param "p" s32) (param "q" s32) (param "k" s32) (result s32) (canon lift (core func $twin "vec")))
  (func (export "twin-vec-at") (param "k" s32) (result s32) (canon lift (core func $twin "vec-at")))
  (func (export "twin-row") (param "p" s32) (result s32) (canon lift (core func $twin "row")))
  (func (export "twin-keep-w") (param "x" s32) (result s32) (canon lift (core func $twin "keep-w")))
  (func (export "twin-keep-own") (param "x" s32) (result s32) (canon lift (core func $twin "keep-own")))
  (func (export "twin-keep-field") (param "x" s32) (result s32) (canon lift (core func $twin "keep-field")))
  (func (export "twin-late-set") (param "x" s32) (result s32) (canon lift (core func $twin "late-set")))
  (func (export "twin-edge-set") (param "x" s32) (result s32) (canon lift (core func $twin "edge-set")))
  (func (export "twin-set-i32") (param "x" s32) (result s32) (canon lift (core func $twin "set-i32")))
  (func (export "twin-set-i64") (param "x" s32) (result s32) (canon lift (core func $twin "set-i64")))
  (func (export "twin-set-f32") (param "x" s32) (result s32) (canon lift (core func $twin "set-f32")))
  (func (export "twin-set-f64") (param "x" s32) (result s32) (canon lift (core func $twin "set-f64")))
  (func (export "twin-set-v128") (param "x" s32) (result s32) (canon lift (core func $twin "set-v128")))
  (func (export "twin-set-ref") (param "x" s32) (result s32) (canon lift (core func $twin "set-ref")))
  (func (export "twin-read") (param "x" s32) (result s32) (canon lift (core func $twin "read")))
  (func (export "twin-late-read") (param "x" s32) (result s32) (canon lift (core func $twin "late-read")))
  (func (export "twin-same") (param "k" s32) (result s32) (canon lift (core func $twin "same")))
  (func (export "twin-late-same") (param "k" s32) (result s32) (canon lift (core func $twin "late-same")))
  (func (export "twin-called") (param "k" s32) (result s32) (canon lift (core func $twin "called")))
  (func (export "twin-late-called") (param "k" s32) (result s32) (canon lift (core func $twin "late-called")))
  (func (export "twin-count") (param "k" s32) (result s32) (canon lift (core func $twin "count")))
  (func (export "twin-late-count") (param "k" s32) (result s32) (canon lift (core func $twin "late-count")))
  (func (export "twin-called-count") (param "k" s32) (result s32) (canon lift (core func $twin "called-count")))
  (func (export "twin-out") (param "k" s32) (result s32) (canon lift (core func $twin "out")))
  (func (export "twin-late-out") (param "k" s32) (result s32) (canon lift (core func $twin "late-out")))
  (func (export "twin-flow") (param "x" s32) (result s32) (canon lift (core func $twin "flow")))
  (func (export "twin-late-flow") (param "x" s32) (result s32) (canon lift (core func $twin "late-flow")))
  (func (export "twin-guard") (param "k" s32) (result s32) (canon lift (core func $twin "guard")))
  (func (export "twin-late-guard") (param "k" s32) (result s32) (canon lift (core func $twin "late-guard")))
  (func (export "twin-frame") (param "p" s32) (param "k" s32) (result s32) (canon lift (core func $twin "frame")))
  (func (export "twin-keep-frame") (param "p" s32) (param "k" s32) (result s32) (canon lift (core func $twin "keep-frame")))
  (func (export "twin-far-frame") (param "p" s32) (param "k" s32) (result s32) (canon lift (core func $twin "far-frame")))
  (func (export "twin-keep-type") (param "x" s32) (result s32) (canon lift (core func $twin "keep-type")))
  (func (export "twin-keep-ref") (param "x" s32) (result s32) (canon lift (core func $twin "keep-ref")))
  (func (export "twin-keep-same") (param "k" s32) (result s32) (canon lift (core func $twin "keep-same")))
  (func (export "twin-keep-called") (param "k" s32) (result s32) (canon lift (core func $twin "keep-called")))
  (func (export "twin-keep-mine") (param "x" s32) (result s32) (canon lift (core func $twin "keep-mine")))
  (func (export "twin-keep-const") (param "k" s32) (result s32) (canon lift (core func $twin "keep-const")))
  (func (export "twin-keep-read") (param "x" s32) (result s32) (canon lift (core func $twin "keep-read")))
  (func (export "twin-lone-count") (param "k" s32) (result s32) (canon lift (core func $twin "lone-count")))
  (func (export "twin-lone-flow") (param "x" s32) (result s32) (canon lift (core func $twin "lone-flow")))
  (core instance $apart (instantiate $A (with "a" (instance $one)) (with "b" (instance $two)) (with "c" (instance $three)) (with "d" (instance $four)) (with "e" (instance $five))))
  (func (export "apart-fwd") (param "x" s32) (result s32) (canon lift (core func $apart "fwd")))
  (func (export "apart-fwd-w") (param "x" s32) (result s32) (canon lift (core func $apart "fwd-w")))
  (func (export "apart-dead") (param "x" s32) (result s32) (canon lift (core func $apart "dead")))
  (func (export "apart-still") (param "k" s32) (result s32) (canon lift (core func $apart "still")))
  (func (export "apart-first") (param "x" s32) (param "k" s32) (result s32) (canon lift (core func $apart "first")))
  (func (export "apart-again") (param "x" s32) (param "k" s32) (result s32) (canon lift (core func $apart "again")))
  (func (export "apart-vec") (param "p" s32) (param "q" s32) (param "k" s32) (result s32) (canon lift (core func $apart "vec")))
  (func (export "apart-vec-at") (param "k" s32) (result s32) (canon lift (core func $apart "vec-at")))
  (func (export "apart-row") (param "p" s32) (result s32) (canon lift (core func $apart "row")))
  (func (export "apart-keep-w") (param "x" s32) (result s32) (canon lift (core func $apart "keep-w")))
  (func (export "apart-keep-own") (param "x" s32) (result s32) (canon lift (core func $apart "keep-own")))
  (func (export "apart-keep-field") (param "x" s32) (result s32) (canon lift (core func $apart "keep-field")))
  (func (export "apart-late-set") (param "x" s32) (result s32) (canon lift (core func $apart "late-set")))
  (func (export "apart-edge-set") (param "x" s32) (result s32) (canon lift (core func $apart "edge-set")))
  (func (export "apart-set-i32") (param "x" s32) (result s32) (canon lift (core func $apart "set-i32")))
  (func (export "apart-set-i64") (param "x" s32) (result s32) (canon lift (core func $apart "set-i64")))
  (func (export "apart-set-f32") (param "x" s32) (result s32) (canon lift (core func $apart "set-f32")))
  (func (export "apart-set-f64") (param "x" s32) (result s32) (canon lift (core func $apart "set-f64")))
  (func (export "apart-set-v128") (param "x" s32) (result s32) (canon lift (core func $apart "set-v128")))
  (func (export "apart-set-ref") (param "x" s32) (result s32) (canon lift (core func $apart "set-ref")))
  (func (export "apart-read") (param "x" s32) (result s32) (canon lift (core func $apart "read")))
  (func (export "apart-late-read") (param "x" s32) (result s32) (canon lift (core func $apart "late-read")))
  (func (export "apart-same") (param "k" s32) (result s32) (canon lift (core func $apart "same")))
  (func (export "apart-late-same") (param "k" s32) (result s32) (canon lift (core func $apart "late-same")))
  (func (export "apart-called") (param "k" s32) (result s32) (canon lift (core func $apart "called")))
  (func (export "apart-late-called") (param "k" s32) (result s32) (canon lift (core func $apart "late-called")))
  (func (export "apart-count") (param "k" s32) (result s32) (canon lift (core func $apart "count")))
  (func (export "apart-late-count") (param "k" s32) (result s32) (canon lift (core func $apart "late-count")))
  (func (export "apart-called-count") (param "k" s32) (result s32) (canon lift (core func $apart "called-count")))
  (func (export "apart-out") (param "k" s32) (result s32) (canon lift (core func $apart "out")))
  (func (export "apart-late-out") (param "k" s32) (result s32) (canon lift (core func $apart "late-out")))
  (func (export "apart-flow") (param "x" s32) (result s32) (canon lift (core func $apart "flow")))
  (func (export "apart-late-flow") (param "x" s32) (result s32) (canon lift (core func $apart "late-flow")))
  (func (export "apart-guard") (param "k" s32) (result s32) (canon lift (core func $apart "guard")))
  (func (export "apart-late-guard") (param "k" s32) (result s32) (canon lift (core func $apart "late-guard")))
  (func (export "apart-frame") (param "p" s32) (param "k" s32) (result s32) (canon lift (core func $apart "frame")))
  (func (export "apart-keep-frame") (param "p" s32) (param "k" s32) (result s32) (canon lift (core func $apart "keep-frame")))
  (func (export "apart-far-frame") (param "p" s32) (param "k" s32) (result s32) (canon lift (core func $apart "far-frame")))
  (func (export "apart-keep-type") (param "x" s32) (result s32) (canon lift (core func $apart "keep-type")))
  (func (export "apart-keep-ref") (param "x" s32) (result s32) (canon lift (core func $apart "keep-ref")))
  (func (export "apart-keep-same") (param "k" s32) (result s32) (canon lift (core func $apart "keep-same")))
  (func (export "apart-keep-called") (param "k" s32) (result s32) (canon lift (core func $apart "keep-called")))
  (func (export "apart-keep-mine") (param "x" s32) (result s32) (canon lift (core func $apart "keep-mine")))
  (func (export "apart-keep-const") (param "k" s32) (result s32) (canon lift (core func $apart "keep-const")))
  (func (export "apart-keep-read") (param "x" s32) (result s32) (canon lift (core func $apart "keep-read")))
  (func (export "apart-lone-count") (param "k" s32) (result s32) (canon lift (core func $apart "lone-count")))
  (func (export "apart-lone-flow") (param "x" s32) (result s32) (canon lift (core func $apart "lone-flow")))
  (core instance $mem-apart (instantiate $M (with "a" (instance $one)) (with "b" (instance $two))))
  (func (export "mem-apart-fwd") (param "x" s32) (result s32) (canon lift (core func $mem-apart "fwd")))
  (func (export "mem-apart-set-i32") (param "x" s32) (result s32) (canon lift (core func $mem-apart "set-i32")))
  (core instance $mem-twin (instantiate $M (with "a" (instance $one)) (with "b" (instance $mem))))
  (func (export "mem-twin-fwd") (param "x" s32) (result s32) (canon lift (core func $mem-twin "fwd")))
  (func (export "mem-twin-set-i32") (param "x" s32) (result s32) (canon lift (core func $mem-twin "set-i32")))
  (core instance $glob-apart (instantiate $G (with "a" (instance $one)) (with "b" (instance $two))))
  (func (export "glob-apart-fwd") (param "x" s32) (result s32) (canon lift (core func $glob-apart "fwd")))
  (func (export "glob-apart-set-i32") (param "x" s32) (result s32) (canon lift (core func $glob-apart "set-i32")))
  (core instance $glob-twin (instantiate $G (with "a" (instance $one)) (with "b" (instance $glob))))
  (func (export "glob-twin-fwd") (param "x" s32) (result s32) (canon lift (core func $glob-twin "fwd")))
  (func (export "glob-twin-set-i32") (param "x" s32) (result s32) (canon lift (core func $glob-twin "set-i32")))
)
