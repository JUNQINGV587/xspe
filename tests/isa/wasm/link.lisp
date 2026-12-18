;;;; link.lisp - the store (src/sys/wasm/link.lisp): module a instantiated and registered as "a", module b linked to it, and imports that fail rolled back.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Each module (wmods.lisp) in guest memory at its own place, its index beside it. a is instance 1 and
;;;; registered under "a"; b, instance 2, takes a's function, memory and global for its imports (their store
;;;; addresses a's), and its own function and global after them (its global's value a's 42, by global.get).
;;;; Then each failing import: why (2 no module, 3 no export, 4 another kind, 5 another type) and which import,
;;;; and the store as it was before it (the instances, functions, memories, globals and index spaces).

(in-package :sys.wasm)

(defconstant +name-a+ #x0F0000)

(defun ln-sizes ()
  "the store's sizes as one number: instances, functions, memories, globals, index spaces"
  (+ *wl-ninst* (* 100 *wl-nfunc*) (* 10000 *wl-nmem*) (* 1000000 *wl-nglobal*) (* 100000000 *wl-nspace*)))

(defun ln-say (what v)
  (declare (type u64 v))
  (host-write-string what) (host-write-dec v))

(defmacro ln-load (table size m ix)
  `(progn (put-table ,m ,table 0 ,size) (wasm-instantiate ,m ,size ,ix #x4000)))

(defmacro ln-fail (what table size m ix)
  `(let ((before (ln-sizes)) (inst (ln-load ,table ,size ,m ,ix)))
     (host-write-string ,what)
     (ln-say " instance " inst) (ln-say " why " *wl-why*) (ln-say " import " *wl-arg*)
     (ln-say " store as before " (if (= (ln-sizes) before) 1 0))
     (host-newline)))

(defun main ()
  (wasm-store-reset)
  (let ((a (ln-load *wm-a* +wm-a-size+ #x100000 #x110000)))
    (ln-say "a: instance " a) (ln-say " why " *wl-why*)
    (ln-say " functions " *wl-nfunc*) (ln-say " memories " *wl-nmem*) (ln-say " globals " *wl-nglobal*)
    (ln-say " global 0 " (aref *wl-g-val* (wasm-global-addr a 0)))
    (host-newline)
    (mem-write 8 +name-a+ (char-code #\a))
    (ln-say "registered " (wasm-register +name-a+ 1 a))
    (host-newline)
    (let ((b (ln-load *wm-b* +wm-b-size+ #x120000 #x130000)))
      (ln-say "b: instance " b) (ln-say " why " *wl-why*)
      (ln-say " function 0 a's " (if (= (wasm-func-addr b 0) (wasm-func-addr a 0)) 1 0))
      (ln-say " function 1 owner " (aref *wl-f-inst* (wasm-func-addr b 1)))
      (ln-say " memory 0 a's " (if (= (wasm-mem-addr b 0) (wasm-mem-addr a 0)) 1 0))
      (ln-say " global 0 a's " (if (= (wasm-global-addr b 0) (wasm-global-addr a 0)) 1 0))
      (ln-say " global 1 " (aref *wl-g-val* (wasm-global-addr b 1)))
      (host-newline)
      (mem-write 8 +name-a+ (char-code #\f))
      (ln-say "b exports f as function " (wasm-export-index b +name-a+ 1 wmod-func))
      (host-newline)
      (mem-write 8 +name-a+ (char-code #\a))))
  (ln-fail "nope:" *wm-nope* +wm-nope-size+ #x140000 #x150000)
  (ln-fail "zz:" *wm-zz* +wm-zz-size+ #x140000 #x150000)
  (ln-fail "kind:" *wm-kind* +wm-kind-size+ #x140000 #x150000)
  (ln-fail "i64:" *wm-i64* +wm-i64-size+ #x140000 #x150000)
  (ln-fail "big:" *wm-big* +wm-big-size+ #x140000 #x150000)
  0)
