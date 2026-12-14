;; A directory listed again from the start is the directory as it is now.
;;
;; fd_readdir with cookie 0 starts over, and a program that lists a
;; directory, changes it and lists it again through the same descriptor --
;; rewinddir and readdir, with wasi-libc -- must see the change.  The host
;; keeps one stream per descriptor between the calls, and a stream holds what
;; it read: macOS's keeps it when it is sought back to its first entry, which
;; is where a call leaves it that could not fit even one entry into its
;; buffer, and Windows's was the whole directory, read once when the stream
;; was opened.  So the listings after each change here were the old ones.
;;
;; What is printed is how many bytes each listing takes, names and all, since
;; two engines reading two directories need not agree on the order.

(module
  (import "wasi_snapshot_preview1" "path_open"
    (func $open (param i32 i32 i32 i32 i32 i64 i64 i32 i32) (result i32)))
  (import "wasi_snapshot_preview1" "path_unlink_file"
    (func $unlink (param i32 i32 i32) (result i32)))
  (import "wasi_snapshot_preview1" "fd_readdir"
    (func $readdir (param i32 i32 i32 i64 i32) (result i32)))
  (import "wasi_snapshot_preview1" "fd_write"
    (func $write (param i32 i32 i32 i32) (result i32)))
  (import "wasi_snapshot_preview1" "fd_close"
    (func $close (param i32) (result i32)))
  (import "wasi_snapshot_preview1" "proc_exit" (func $exit (param i32)))
  (memory (export "memory") 1)

  (data (i32.const 0x100) "added.txt")
  (data (i32.const 0x110) "seed.txt")
  (data (i32.const 0x120) "more")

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

  ;; the bytes a listing from the start takes in a buffer of $len
  (func $list (param $len i32) (result i32)
    (if (call $readdir (i32.const 3) (i32.const 0x800) (local.get $len)
              (i64.const 0) (i32.const 0x300))
      (then (call $die (i32.const 21))))
    (i32.load (i32.const 0x300)))

  (func $make (param $name i32) (param $len i32)
    (if (call $open (i32.const 3) (i32.const 0) (local.get $name)
              (local.get $len) (i32.const 1)
              (i64.const 0x2000042) (i64.const 0x2000042)
              (i32.const 0) (i32.const 0x304))
      (then (call $die (i32.const 20))))
    (drop (call $close (i32.load (i32.const 0x304)))))

  (func (export "_start")
    ;; as it came: ".", ".." and seed.txt
    (call $putn (call $list (i32.const 4096)))
    ;; a buffer that holds no entry whole leaves the stream at its start
    (call $putn (call $list (i32.const 10)))
    ;; a name more: 24 and 9 bytes
    (call $make (i32.const 0x100) (i32.const 9))
    (call $putn (call $list (i32.const 4096)))
    ;; a name less: 24 and 8 bytes
    (if (call $unlink (i32.const 3) (i32.const 0x110) (i32.const 8))
      (then (call $die (i32.const 22))))
    (call $putn (call $list (i32.const 4096)))
    ;; and after a listing that was read to its end
    (call $make (i32.const 0x120) (i32.const 4))
    (call $putn (call $list (i32.const 4096)))
    ;; cut within the second entry, then all of it
    (call $putn (call $list (i32.const 30)))
    (if (call $unlink (i32.const 3) (i32.const 0x120) (i32.const 4))
      (then (call $die (i32.const 23))))
    (call $putn (call $list (i32.const 4096)))))
