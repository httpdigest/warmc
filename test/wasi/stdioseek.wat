;; The standard streams have no offset, and their filestat says nothing of
;; the parent's files.
;;
;; A program asks a stream for its offset to learn whether it has one, and
;; the answer for one that has none is ESPIPE.  The host gave ENOTCAPABLE --
;; the streams' descriptors lack the right to seek, which is what makes
;; wasi-libc's isatty work -- for stdin, stdout and stderr alike, whatever
;; the files behind them; and fd_filestat_get handed out the host's stat of
;; those files, the parent's, with their sizes, inodes and times, where
;; fd_fdstat_get says no more than whether the stream is a terminal.  Both
;; are wasmtime's answers now: ESPIPE, and a filestat of the type alone.
;;
;; The suite gives stdin, stdout and stderr files, so no stream here is a
;; terminal.

(module
  (import "wasi_snapshot_preview1" "fd_write"
    (func $write (param i32 i32 i32 i32) (result i32)))
  (import "wasi_snapshot_preview1" "fd_pwrite"
    (func $pwrite (param i32 i32 i32 i64 i32) (result i32)))
  (import "wasi_snapshot_preview1" "fd_pread"
    (func $pread (param i32 i32 i32 i64 i32) (result i32)))
  (import "wasi_snapshot_preview1" "fd_seek"
    (func $seek (param i32 i64 i32 i32) (result i32)))
  (import "wasi_snapshot_preview1" "fd_tell"
    (func $tell (param i32 i32) (result i32)))
  (import "wasi_snapshot_preview1" "fd_filestat_get"
    (func $filestat (param i32 i32) (result i32)))
  (memory (export "memory") 1)

  (data (i32.const 0x110) "x")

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

  (func (export "_start")
    (local $fd i32) (local $i i32) (local $sum i32)
    (i32.store (i32.const 0x310) (i32.const 0x110))
    (i32.store (i32.const 0x314) (i32.const 1))
    (loop $each
      ;; where it stands, a seek that moves nothing, and one to the start
      (call $putn (call $tell (local.get $fd) (i32.const 0x320)))
      (call $putn (call $seek (local.get $fd) (i64.const 0) (i32.const 1)
                              (i32.const 0x320)))
      (call $putn (call $seek (local.get $fd) (i64.const 0) (i32.const 0)
                              (i32.const 0x320)))
      ;; its filestat: the errno, the type, and the sum of every other
      ;; field's bytes (the seven after the type are padding)
      (memory.fill (i32.const 0x400) (i32.const 0xee) (i32.const 64))
      (call $putn (call $filestat (local.get $fd) (i32.const 0x400)))
      (call $putn (i32.load8_u (i32.const 0x410)))
      (i64.store (i32.const 0x410) (i64.const 0))
      (local.set $sum (i32.const 0))
      (local.set $i (i32.const 0))
      (loop $add
        (local.set $sum
          (i32.add (local.get $sum)
                   (i32.load8_u (i32.add (i32.const 0x400) (local.get $i)))))
        (local.set $i (i32.add (local.get $i) (i32.const 1)))
        (br_if $add (i32.lt_u (local.get $i) (i32.const 64))))
      (call $putn (local.get $sum))
      (local.set $fd (i32.add (local.get $fd) (i32.const 1)))
      (br_if $each (i32.lt_u (local.get $fd) (i32.const 3))))
    ;; at an offset: stdin read, stdout and stderr written
    (call $putn (call $pread (i32.const 0) (i32.const 0x310) (i32.const 1)
                             (i64.const 0) (i32.const 0x318)))
    (call $putn (call $pwrite (i32.const 1) (i32.const 0x310) (i32.const 1)
                              (i64.const 0) (i32.const 0x318)))
    (call $putn (call $pwrite (i32.const 2) (i32.const 0x310) (i32.const 1)
                              (i64.const 0) (i32.const 0x318)))))
