;;;; segs.lisp - the store's memories and tables (src/sys/wasm/link.lisp): their bytes, the segments, memory.grow.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; seg (wmods.lisp) is instantiated: its table's elements 0 and 1 are its function (the passive segment between
;;;; writes nothing), its memory holds "hi!" at 16 (the passive "xx" nowhere). Its memory grows a page (it had 1),
;;;; not a second (its maximum 2), the new page zero. part, linked to it as "s", writes its own function at the
;;;; table's 0 and "ok" at the memory's 0, then traps on a data segment past the memory: the instantiation fails,
;;;; and what it wrote stays, its function in the store. With *WL-MEM-CAP* 3, a memory of at least 5 pages fails
;;;; before anything is allocated (the store and the region as before), and one of 1 page with no maximum grows to
;;;; 3, not past. A module whose global reads a global it does not have fails after its memory was allocated: the
;;;; store and the region as before. After WASM-STORE-RESET seg is instantiated again on the same bytes: what part
;;;; wrote there and a byte left in the page it grew into read zero again.

(in-package :sys.wasm)

(defconstant +name-s+ #x0F0000)

(defun sg-say (what v)
  (declare (type u64 v))
  (host-write-string what) (host-write-dec v))

(defmacro sg-load (table size m ix)
  `(progn (put-table ,m ,table 0 ,size) (wasm-instantiate ,m ,size ,ix #x4000)))

(defun main ()
  (wasm-store-reset)
  (let* ((s (sg-load *wm-seg* +wm-seg-size+ #x100000 #x110000))
         (tab (wasm-table-addr s 0)) (mem (wasm-mem-addr s 0)) (base (aref *wl-m-base* mem)))
    (declare (type u64 base))
    (sg-say "seg: instance " s) (sg-say " why " *wl-why*)
    (sg-say " table size " (aref *wl-t-size* tab))
    (sg-say " element 0 its function " (if (= (aref *wl-elems* (aref *wl-t-base* tab)) (wasm-func-addr s 0)) 1 0))
    (sg-say " element 1 its function " (if (= (aref *wl-elems* (+ (aref *wl-t-base* tab) 1)) (wasm-func-addr s 0)) 1 0))
    (host-newline)
    (sg-say "memory pages " (aref *wl-m-pages* mem)) (sg-say " room " (aref *wl-m-room* mem))
    (host-write-string " at 16 ") (host-write-bytes (+ base 16) 3)
    (sg-say " xx nowhere " (if (= (mem-read 16 base) 0) 1 0))
    (host-newline)
    (sg-say "grow 1: " (wasm-mem-grow mem 1)) (sg-say " grow 1: " (wasm-mem-grow mem 1))
    (sg-say " pages " (aref *wl-m-pages* mem))
    (sg-say " the new page zero " (if (and (= (mem-read 64 (+ base +wl-page+)) 0)
                                           (= (mem-read 64 (+ base (* 2 +wl-page+) -8)) 0))
                                      1 0))
    (host-newline)
    (dotimes (k 1) (mem-write 8 (+ +name-s+ k) (char-code #\s)))
    (wasm-register +name-s+ 1 s)
    (let* ((funcs *wl-nfunc*) (p (sg-load *wm-part* +wm-part-size+ #x120000 #x130000)))
      (sg-say "part: instance " p) (sg-say " why " *wl-why*) (sg-say " segment " *wl-arg*)
      (host-write-string " memory at 0 ") (host-write-bytes base 2)
      (sg-say " functions kept " (- *wl-nfunc* funcs))
      (sg-say " element 0 its function " (if (= (aref *wl-elems* (aref *wl-t-base* tab)) *wl-nfunc*) 1 0))
      (host-newline))
    ;; a byte left in the page grown into
    (mem-write 8 (+ base +wl-page+ 5) 7))
  (setq *wl-mem-cap* 3)
  (let* ((nmem *wl-nmem*) (next *wl-mem-next*) (c (sg-load *wm-capm* +wm-capm-size+ #x140000 #x150000)))
    (declare (type u64 next))
    (sg-say "capm: instance " c) (sg-say " why " *wl-why*) (sg-say " memory " *wl-arg*)
    (sg-say " store and region as before " (if (and (= *wl-nmem* nmem) (= *wl-mem-next* next)) 1 0))
    (host-newline))
  (let* ((nmem *wl-nmem*) (next *wl-mem-next*) (b (sg-load *wm-badg* +wm-badg-size+ #x140000 #x150000)))
    (declare (type u64 next))
    (sg-say "badg: instance " b) (sg-say " why " *wl-why*)
    (sg-say " store and region as before " (if (and (= *wl-nmem* nmem) (= *wl-mem-next* next)) 1 0))
    (host-newline))
  (let* ((n (sg-load *wm-nocap* +wm-nocap-size+ #x140000 #x150000)) (mem (wasm-mem-addr n 0)))
    (sg-say "nocap: why " *wl-why*) (sg-say " room " (aref *wl-m-room* mem))
    (sg-say " grow 2: " (wasm-mem-grow mem 2)) (sg-say " grow 1: " (wasm-mem-grow mem 1))
    (sg-say " pages " (aref *wl-m-pages* mem))
    (host-newline))
  (wasm-store-reset)
  (setq *wl-mem-cap* 1024)
  (let* ((s (sg-load *wm-seg* +wm-seg-size+ #x100000 #x110000)) (mem (wasm-mem-addr s 0)) (base (aref *wl-m-base* mem)))
    (declare (type u64 base))
    (sg-say "reset: seg instance " s) (sg-say " the same bytes " (if (= base *wl-mem-region*) 1 0))
    (host-write-string " at 16 ") (host-write-bytes (+ base 16) 3)
    (sg-say " at 0 zero " (if (= (mem-read 16 base) 0) 1 0))
    (sg-say " grow 1: " (wasm-mem-grow mem 1))
    (sg-say " the grown page zero " (if (= (mem-read 8 (+ base +wl-page+ 5)) 0) 1 0))
    (host-newline))
  0)
