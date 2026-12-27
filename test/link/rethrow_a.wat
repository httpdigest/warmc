;; Throws what test/link/rethrow_b.wat, which has no tag, throws on
(module
  (tag $t (export "t") (param i32))
  (func (export "thrower") (param i32) (throw $t (local.get 0))))
