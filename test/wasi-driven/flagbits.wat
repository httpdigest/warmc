;; A flag that preview 1 does not define.
;;
;; Each kind of flags has a few bits and the calls take them in an i32:
;; lookupflags one, oflags and fstflags four, fdflags five.  A bit that is
;; none of the kind's is EINVAL(28) here, as an enumeration's value that is
;; none is ([[fdextra]]'s seventh advice), and what the call was asked is
;; not done.  wasmtime traps while converting the argument, so this is golden:
;; a guest that sends such a bit is broken either way, and an errno lets it
;; find out.
;;
;; The descriptor is looked at first, as everywhere: a call on a number that
;; is not open is EBADF(8) whatever its flags.
;;
;; What is printed, in order, each an errno:
;;   path_open        creating f (0); lookupflags 2; lookupflags 1 (0);
;;                    oflags 16; oflags 17; fdflags 32; fdflags 0x10000;
;;                    lookupflags 2 on a number not open (8)
;;   fd_fdstat_set_flags   32; 1 (0)
;;   path_filestat_get     lookupflags 2; 1 (0)
;;   fd_filestat_set_times fstflags 16; 0 (0)
;;   path_filestat_set_times  lookupflags 2; fstflags 16; neither (0)
;;   path_link        flags 2; 1 (a link followed: refused); 0 (0)
;;   path_open        of g, which only the last link made (0), and of h,
;;                    which the one with oflags 17 would have made (44)
(module
  (import "wasi_snapshot_preview1" "path_open"
          (func $open (param i32 i32 i32 i32 i32 i64 i64 i32 i32) (result i32)))
  (import "wasi_snapshot_preview1" "fd_close" (func $close (param i32) (result i32)))
  (import "wasi_snapshot_preview1" "fd_write" (func $write (param i32 i32 i32 i32) (result i32)))
  (import "wasi_snapshot_preview1" "fd_fdstat_set_flags" (func $setflags (param i32 i32) (result i32)))
  (import "wasi_snapshot_preview1" "path_filestat_get"
          (func $stat (param i32 i32 i32 i32 i32) (result i32)))
  (import "wasi_snapshot_preview1" "fd_filestat_set_times"
          (func $times (param i32 i64 i64 i32) (result i32)))
  (import "wasi_snapshot_preview1" "path_filestat_set_times"
          (func $timesat (param i32 i32 i32 i32 i64 i64 i32) (result i32)))
  (import "wasi_snapshot_preview1" "path_link"
          (func $link (param i32 i32 i32 i32 i32 i32 i32) (result i32)))
  (memory (export "memory") 1)

  (data (i32.const 0x100) "f")
  (data (i32.const 0x108) "g")
  (data (i32.const 0x110) "h")

  (global $out (mut i32) (i32.const 0x800))

  (func $emit (param $v i32)
    (local $p i32)
    (local.set $p (i32.const 0x7f0))
    (loop $d
      (local.set $p (i32.sub (local.get $p) (i32.const 1)))
      (i32.store8 (local.get $p)
        (i32.add (i32.const 48) (i32.rem_u (local.get $v) (i32.const 10))))
      (local.set $v (i32.div_u (local.get $v) (i32.const 10)))
      (br_if $d (local.get $v)))
    (loop $c
      (i32.store8 (global.get $out) (i32.load8_u (local.get $p)))
      (global.set $out (i32.add (global.get $out) (i32.const 1)))
      (local.set $p (i32.add (local.get $p) (i32.const 1)))
      (br_if $c (i32.lt_u (local.get $p) (i32.const 0x7f0))))
    (i32.store8 (global.get $out) (i32.const 32))
    (global.set $out (i32.add (global.get $out) (i32.const 1))))

  ;; path_open of the one-letter name at $name under the directory $dir,
  ;; with these flags; what it opened is closed again
  (func $try (param $dir i32) (param $lookup i32) (param $name i32) (param $o i32)
             (param $fdflags i32) (result i32)
    (local $e i32)
    (i32.store (i32.const 0x300) (i32.const -1))
    (local.set $e
      (call $open (local.get $dir) (local.get $lookup) (local.get $name) (i32.const 1)
                  (local.get $o) (i64.const 0x1fffffff) (i64.const 0x1fffffff)
                  (local.get $fdflags) (i32.const 0x300)))
    (if (i32.eqz (local.get $e))
      (then (drop (call $close (i32.load (i32.const 0x300))))))
    (local.get $e))

  (func (export "_start")
    (local $fd i32)

    (call $emit (call $open (i32.const 3) (i32.const 0) (i32.const 0x100) (i32.const 1)
                            (i32.const 1) (i64.const 0x1fffffff) (i64.const 0x1fffffff)
                            (i32.const 0) (i32.const 0x304)))
    (local.set $fd (i32.load (i32.const 0x304)))

    (call $emit (call $try (i32.const 3) (i32.const 2) (i32.const 0x100) (i32.const 0) (i32.const 0)))
    (call $emit (call $try (i32.const 3) (i32.const 1) (i32.const 0x100) (i32.const 0) (i32.const 0)))
    (call $emit (call $try (i32.const 3) (i32.const 0) (i32.const 0x100) (i32.const 16) (i32.const 0)))
    (call $emit (call $try (i32.const 3) (i32.const 0) (i32.const 0x110) (i32.const 17) (i32.const 0)))
    (call $emit (call $try (i32.const 3) (i32.const 0) (i32.const 0x100) (i32.const 0) (i32.const 32)))
    (call $emit (call $try (i32.const 3) (i32.const 0) (i32.const 0x100) (i32.const 0) (i32.const 0x10000)))
    (call $emit (call $try (i32.const 999) (i32.const 2) (i32.const 0x100) (i32.const 0) (i32.const 0)))

    (call $emit (call $setflags (local.get $fd) (i32.const 32)))
    (call $emit (call $setflags (local.get $fd) (i32.const 1)))

    (call $emit (call $stat (i32.const 3) (i32.const 2) (i32.const 0x100) (i32.const 1) (i32.const 0x400)))
    (call $emit (call $stat (i32.const 3) (i32.const 1) (i32.const 0x100) (i32.const 1) (i32.const 0x400)))

    (call $emit (call $times (local.get $fd) (i64.const 0) (i64.const 0) (i32.const 16)))
    (call $emit (call $times (local.get $fd) (i64.const 0) (i64.const 0) (i32.const 0)))

    (call $emit (call $timesat (i32.const 3) (i32.const 2) (i32.const 0x100) (i32.const 1)
                               (i64.const 0) (i64.const 0) (i32.const 0)))
    (call $emit (call $timesat (i32.const 3) (i32.const 0) (i32.const 0x100) (i32.const 1)
                               (i64.const 0) (i64.const 0) (i32.const 16)))
    (call $emit (call $timesat (i32.const 3) (i32.const 0) (i32.const 0x100) (i32.const 1)
                               (i64.const 0) (i64.const 0) (i32.const 0)))

    (call $emit (call $link (i32.const 3) (i32.const 2) (i32.const 0x100) (i32.const 1)
                            (i32.const 3) (i32.const 0x108) (i32.const 1)))
    (call $emit (call $link (i32.const 3) (i32.const 1) (i32.const 0x100) (i32.const 1)
                            (i32.const 3) (i32.const 0x108) (i32.const 1)))
    (call $emit (call $link (i32.const 3) (i32.const 0) (i32.const 0x100) (i32.const 1)
                            (i32.const 3) (i32.const 0x108) (i32.const 1)))

    (call $emit (call $try (i32.const 3) (i32.const 0) (i32.const 0x108) (i32.const 0) (i32.const 0)))
    (call $emit (call $try (i32.const 3) (i32.const 0) (i32.const 0x110) (i32.const 0) (i32.const 0)))
    (drop (call $close (local.get $fd)))

    (i32.store8 (global.get $out) (i32.const 10))
    (i32.store (i32.const 0x200) (i32.const 0x800))
    (i32.store (i32.const 0x204)
               (i32.sub (i32.add (global.get $out) (i32.const 1))
                        (i32.const 0x800)))
    (drop (call $write (i32.const 1) (i32.const 0x200) (i32.const 1)
                       (i32.const 0x20c)))))
