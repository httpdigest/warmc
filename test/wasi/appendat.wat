;; A write at an offset through a descriptor that appends is at the file's
;; end.
;;
;; fd_pwrite is modelled on Linux's pwrite, which ignores its offset on a
;; descriptor opened to append; macOS's and Windows's write where the offset
;; says.  The host passed the call to its own, so one program left different
;; files on different machines.  wasmtime gives every host Linux's answer,
;; and so does this host: the write lands at the end and the descriptor's
;; own offset stays where it was.
;;
;; What is printed is each call's errno and where the descriptor stands;
;; what the file holds is compared with the directory the program leaves.

(module
  (import "wasi_snapshot_preview1" "path_open"
    (func $open (param i32 i32 i32 i32 i32 i64 i64 i32 i32) (result i32)))
  (import "wasi_snapshot_preview1" "fd_write"
    (func $write (param i32 i32 i32 i32) (result i32)))
  (import "wasi_snapshot_preview1" "fd_pwrite"
    (func $pwrite (param i32 i32 i32 i64 i32) (result i32)))
  (import "wasi_snapshot_preview1" "fd_tell"
    (func $tell (param i32 i32) (result i32)))
  (import "wasi_snapshot_preview1" "fd_fdstat_set_flags"
    (func $setflags (param i32 i32) (result i32)))
  (import "wasi_snapshot_preview1" "fd_close"
    (func $close (param i32) (result i32)))
  (import "wasi_snapshot_preview1" "proc_exit" (func $exit (param i32)))
  (memory (export "memory") 1)

  (data (i32.const 0x100) "a.txt")
  (data (i32.const 0x110) "0123456789")
  (data (i32.const 0x120) "AB")
  (data (i32.const 0x124) "CD")
  (data (i32.const 0x128) "xy")

  (func $puts (param $p i32) (param $n i32)
    (i32.store (i32.const 0x200) (local.get $p))
    (i32.store (i32.const 0x204) (local.get $n))
    (drop (call $write (i32.const 1) (i32.const 0x200) (i32.const 1)
                       (i32.const 0x20c))))

  (func $putn (param $v i32)
    (local $p i32)
    (local.set $p (i32.const 0x260))
    (i32.store8 (local.get $p) (i32.const 10))
    (loop $d
      (local.set $p (i32.sub (local.get $p) (i32.const 1)))
      (i32.store8 (local.get $p)
        (i32.add (i32.const 48) (i32.rem_u (local.get $v) (i32.const 10))))
      (local.set $v (i32.div_u (local.get $v) (i32.const 10)))
      (br_if $d (local.get $v)))
    (call $puts (local.get $p)
                (i32.sub (i32.const 0x261) (local.get $p))))

  (func $die (param $code i32) (call $exit (local.get $code)) (unreachable))

  ;; a.txt opened: made and cut short with $oflags 9, to append with $fdflags 1
  (func $opened (param $oflags i32) (param $fdflags i32) (result i32)
    (if (call $open (i32.const 3) (i32.const 0) (i32.const 0x100) (i32.const 5)
              (local.get $oflags) (i64.const 0x3fffffff) (i64.const 0x3fffffff)
              (local.get $fdflags) (i32.const 0x304))
      (then (call $die (i32.const 20))))
    (i32.load (i32.const 0x304)))

  ;; $n bytes at $p written to $fd where it stands: the errno
  (func $put (param $fd i32) (param $p i32) (param $n i32) (result i32)
    (i32.store (i32.const 0x310) (local.get $p))
    (i32.store (i32.const 0x314) (local.get $n))
    (call $write (local.get $fd) (i32.const 0x310) (i32.const 1) (i32.const 0x318)))

  ;; ... and at offset $at
  (func $putat (param $fd i32) (param $p i32) (param $n i32) (param $at i64)
               (result i32)
    (i32.store (i32.const 0x310) (local.get $p))
    (i32.store (i32.const 0x314) (local.get $n))
    (call $pwrite (local.get $fd) (i32.const 0x310) (i32.const 1) (local.get $at)
                  (i32.const 0x318)))

  (func $where (param $fd i32)
    (i64.store (i32.const 0x320) (i64.const 99))
    (call $putn (call $tell (local.get $fd) (i32.const 0x320)))
    (call $putn (i32.wrap_i64 (i64.load (i32.const 0x320)))))

  (func (export "_start")
    (local $fd i32)
    (local.set $fd (call $opened (i32.const 9) (i32.const 0)))
    (call $putn (call $put (local.get $fd) (i32.const 0x110) (i32.const 10)))
    (drop (call $close (local.get $fd)))

    ;; opened to append: a write at 0 lands at the end, and the descriptor
    ;; stays at its start
    (local.set $fd (call $opened (i32.const 0) (i32.const 1)))
    (call $putn (call $putat (local.get $fd) (i32.const 0x120) (i32.const 2)
                             (i64.const 0)))
    (call $putn (i32.load (i32.const 0x318)))
    (call $where (local.get $fd))
    ;; a write where it stands lands at the end too, and leaves it there
    (call $putn (call $put (local.get $fd) (i32.const 0x124) (i32.const 2)))
    (call $where (local.get $fd))
    ;; a write at an offset once more, from the end
    (call $putn (call $putat (local.get $fd) (i32.const 0x120) (i32.const 2)
                             (i64.const 3)))
    (call $where (local.get $fd))
    ;; no longer to append: a write at 1 lands at 1
    (call $putn (call $setflags (local.get $fd) (i32.const 0)))
    (call $putn (call $putat (local.get $fd) (i32.const 0x128) (i32.const 2)
                             (i64.const 1)))
    (call $where (local.get $fd))
    ;; and to append again, by its flags
    (call $putn (call $setflags (local.get $fd) (i32.const 1)))
    (call $putn (call $putat (local.get $fd) (i32.const 0x128) (i32.const 2)
                             (i64.const 0)))
    (call $where (local.get $fd))
    (drop (call $close (local.get $fd)))))
