;;;; wasmmod.lisp - WebAssembly modules: the types, imports, functions, tables, memories, globals, exports and code.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; A binary module ([WASM3] 5.5) in guest memory. (wasm-mod-parse m size ix room) reads the SIZE bytes at M and
;;;; writes an index of them at IX (ROOM bytes there), every reference a byte offset into the module:
;;;;
;;;;   index    the words of WMOD-IX-... below: each section's count and its table's address, the start function
;;;;            (its index + 1, 0: none), the element and data sections' offsets and counts (not read here), and
;;;;            the imports by kind
;;;;   type     16 bytes: the parameters' count and the offset of their value types (one byte each), the results'
;;;;   import   32 bytes: the module name's offset and length, the field name's, the kind (0 function, 1 table,
;;;;            2 memory, 3 global) and its description: a function's type index; a table's reference type,
;;;;            minimum and maximum; a memory's minimum, maximum and limits flags; a global's value type and
;;;;            mutability (a maximum WMOD-NO-MAX when there is none)
;;;;   func     4 bytes: the defined function's type index
;;;;   table    12 bytes: the reference type, the minimum, the maximum
;;;;   memory   12 bytes: the minimum and maximum in pages, the limits flags
;;;;   global   16 bytes: the value type, the mutability, the offset and length of its initializer
;;;;   export   16 bytes: the name's offset and length, the kind, the index
;;;;   code     8 bytes: the body's offset (its locals first) and size
;;;;
;;;; and leaves the first free byte after the tables in *WMOD-END*. Every item read lies inside its section and the
;;;; section inside the module. A wrong magic, a short module, a section out of order, a LEB longer than its type
;;;; allows, a function count other than the code's, or bytes left in a section are FMT-E-FORMAT; a version other
;;;; than 1, a value type of more than one byte (the GC proposal's), a type other than a function's, the tag
;;;; section, a 64-bit memory and an initializer beyond the constants, global.get, ref.null and ref.func
;;;; FMT-E-UNSUPPORTED; tables that do not fit ROOM FMT-E-SPACE. Nothing is validated beyond the format ([WASM3]
;;;; 3: the validator is #525's): a type index, an import's names and an initializer's types are taken as they
;;;; are.

(in-package :lib)

(defconstant wmod-magic #x6D736100)           ; \0asm, little-endian
(defconstant wmod-no-max #xFFFFFFFF)

;;; the index's words
(defconstant wmod-ix-version 0)
(defconstant wmod-ix-ntypes 4)
(defconstant wmod-ix-types 8)
(defconstant wmod-ix-nimports 12)
(defconstant wmod-ix-imports 16)
(defconstant wmod-ix-nfuncs 20)
(defconstant wmod-ix-funcs 24)
(defconstant wmod-ix-ntables 28)
(defconstant wmod-ix-tables 32)
(defconstant wmod-ix-nmems 36)
(defconstant wmod-ix-mems 40)
(defconstant wmod-ix-nglobals 44)
(defconstant wmod-ix-globals 48)
(defconstant wmod-ix-nexports 52)
(defconstant wmod-ix-exports 56)
(defconstant wmod-ix-start 60)
(defconstant wmod-ix-nelems 64)
(defconstant wmod-ix-elems 68)
(defconstant wmod-ix-ncode 72)
(defconstant wmod-ix-code 76)
(defconstant wmod-ix-ndata 80)
(defconstant wmod-ix-data 84)
(defconstant wmod-ix-ifuncs 88)               ; the imports of each kind
(defconstant wmod-ix-itables 92)
(defconstant wmod-ix-imems 96)
(defconstant wmod-ix-iglobals 100)
(defconstant wmod-ix-size 104)
;;; the tables' entries
(defconstant wmod-type-size 16)
(defconstant wmod-import-size 32)
(defconstant wmod-i-module 0)
(defconstant wmod-i-module-len 4)
(defconstant wmod-i-name 8)
(defconstant wmod-i-name-len 12)
(defconstant wmod-i-kind 16)
(defconstant wmod-i-d0 20)
(defconstant wmod-i-d1 24)
(defconstant wmod-i-d2 28)
(defconstant wmod-table-size 12)
(defconstant wmod-mem-size 12)
(defconstant wmod-global-size 16)
(defconstant wmod-export-size 16)
(defconstant wmod-code-size 8)
;;; the kinds of an import and an export
(defconstant wmod-func 0)
(defconstant wmod-table 1)
(defconstant wmod-mem 2)
(defconstant wmod-global 3)

(declaim (type u64 *wmod-p* *wmod-end*) (type u32 *wmod-bad*))
(defparameter *wmod-p* 0 "the reader's next byte, an offset into the module")
(defparameter *wmod-end* 0 "after WASM-MOD-PARSE: the first free byte after the index's tables")
(defparameter *wmod-bad* 0 "1 once a read ran past its section or a LEB ran too long")

(defun wmod-u8 (m end)
  "the byte at the reader's position, the position after it; past END: 0, *WMOD-BAD* 1"
  (declare (type u32 m) (type u64 end))
  (if (>= *wmod-p* end)
      (progn (setq *wmod-bad* 1) 0)
      (let ((b (mem-read 8 (+ m *wmod-p*))))
        (setq *wmod-p* (+ *wmod-p* 1))
        b)))

(defun wmod-le (a bytes)
  "the BYTES bytes at guest A as a little-endian number, the module's order ([WASM3] 5.2.3)"
  (declare (type u32 a bytes))
  (let ((v 0))
    (declare (type u64 v))
    (dotimes (k bytes) (setq v (logior v (wrap 64 (ash (mem-read 8 (+ a k)) (* 8 k))))))
    v))

(defun wmod-leb (m end bits signed)
  "an LEB128 of at most BITS bits (SIGNED 1: sign-extended to 64) at the reader's position -> its 64 bits; one
   longer than BITS allows: *WMOD-BAD* 1"
  (declare (type u32 m bits signed) (type u64 end))
  (let ((v 0) (shift 0) (n 0) (most (floor (+ bits 6) 7)))
    (declare (type u64 v) (type u32 shift n most))
    (loop
      (let ((b (wmod-u8 m end)))
        (declare (type u32 b))
        (when (= *wmod-bad* 1) (return 0))
        (setq v (logior v (wrap 64 (ash (logand b 127) shift))) n (+ n 1) shift (+ shift 7))
        (when (< b 128)
          (when (and (= signed 1) (< shift 64) (logbitp 6 b))
            (setq v (logior v (wrap 64 (lognot (- (ash 1 shift) 1))))))
          (return v))
        (when (>= n most) (setq *wmod-bad* 1) (return 0))))))

(defun wmod-bytes= (a alen b blen)
  "1 when the ALEN bytes at guest A are the BLEN bytes at guest B (a name and a name)"
  (declare (type u32 a alen b blen))
  (if (/= alen blen)
      0
      (let ((same 1))
        (declare (type u32 same))
        (dotimes (k alen) (unless (= (mem-read 8 (+ a k)) (mem-read 8 (+ b k))) (setq same 0)))
        same)))

(defun wasm-mod-parse (m size ix room)
  "read the module of SIZE bytes at M into the index at IX (ROOM bytes): FMT-OK or a failure"
  (declare (type u32 m size ix room))
  (setq *wmod-bad* 0 *wmod-p* 0)
  (block parse
    (let ((top (+ ix wmod-ix-size)) (last 0) (end 0))
      (declare (type u64 top end) (type u32 last))
      (macrolet ((bad () `(return-from parse fmt-e-format))
                 (rd8 () `(let ((b (wmod-u8 m end))) (when (= *wmod-bad* 1) (bad)) b))
                 (rd32 () `(let ((v (wmod-leb m end 32 0))) (when (= *wmod-bad* 1) (bad)) (wrap 32 v)))
                 (table (bytes) `(let ((at top))
                                   (setq top (+ top ,bytes))
                                   (when (> top (+ ix room)) (return-from parse fmt-e-space))
                                   at))
                 (put (a v) `(mem-write 32 ,a ,v))
                 (name (a) `(let ((len (rd32)))
                              (put ,a *wmod-p*) (put (+ ,a 4) len)
                              (when (> (+ *wmod-p* len) end) (bad))
                              (setq *wmod-p* (+ *wmod-p* len))))
                 ;; a value type of one byte: a number, the vector, funcref, externref
                 (valtype () `(let ((t0 (rd8)))
                                (case t0
                                  ((#x7F #x7E #x7D #x7C #x7B #x70 #x6F) t0)
                                  (t (return-from parse fmt-e-unsupported)))))
                 (limits (a) `(let ((flags (rd8)))
                                (when (> flags 3) (return-from parse fmt-e-unsupported))
                                (put ,a (rd32))
                                (put (+ ,a 4) (if (logbitp 0 flags) (rd32) wmod-no-max))
                                flags))
                 ;; a constant expression ([WASM3] 3.4.13): its instructions up to its end, offset and length
                 (const-expr (a) `(let ((at *wmod-p*))
                                    (loop
                                      (let ((op (rd8)))
                                        (case op
                                          (#x0B (return))
                                          (#x41 (wmod-leb m end 32 1))
                                          (#x42 (wmod-leb m end 64 1))
                                          (#x43 (dotimes (k 4) (rd8)))
                                          (#x44 (dotimes (k 8) (rd8)))
                                          ((#x23 #xD2) (rd32))
                                          (#xD0 (rd8))
                                          (t (return-from parse fmt-e-unsupported)))
                                        (when (= *wmod-bad* 1) (bad))))
                                    (put ,a at) (put (+ ,a 4) (- *wmod-p* at)))))
        (when (> (+ ix wmod-ix-size) (+ ix room)) (return-from parse fmt-e-space))
        (dotimes (w (floor wmod-ix-size 4)) (put (+ ix (* 4 w)) 0))
        (when (< size 8) (bad))
        (unless (= (wmod-le m 4) wmod-magic) (bad))
        (put (+ ix wmod-ix-version) (wmod-le (+ m 4) 4))
        (unless (= (wmod-le (+ m 4) 4) 1) (return-from parse fmt-e-unsupported))
        (setq *wmod-p* 8)
        (loop
          (when (>= *wmod-p* size) (return))
          (setq end size)
          (let* ((id (rd8)) (len (rd32)) (from *wmod-p*))
            (declare (type u32 id len) (type u64 from))
            (setq end (+ from len))
            (when (> end size) (bad))
            ;; the known sections once each, in their order ([WASM3] 5.5.2: the data count between the elements
            ;; and the code); the custom ones anywhere, skipped; the tag section's exceptions not read
            (unless (= id 0)
              (when (= id 13) (return-from parse fmt-e-unsupported))
              (let ((rank (if (= id 12) 95 (* id 10))))
                (declare (type u32 rank))
                (when (or (> id 12) (<= rank last)) (bad))
                (setq last rank)))
            (case id
              (0 (setq *wmod-p* end))
              (1 (let* ((n (rd32)) (tt (table (* wmod-type-size n))))
                   (put (+ ix wmod-ix-ntypes) n) (put (+ ix wmod-ix-types) tt)
                   (dotimes (k n)
                     (let ((e (+ tt (* wmod-type-size k))))
                       (unless (= (rd8) #x60) (return-from parse fmt-e-unsupported))
                       (let ((np (rd32)))
                         (put e np) (put (+ e 4) *wmod-p*)
                         (dotimes (j np) (valtype)))
                       (let ((nr (rd32)))
                         (put (+ e 8) nr) (put (+ e 12) *wmod-p*)
                         (dotimes (j nr) (valtype)))))))
              (2 (let* ((n (rd32)) (it (table (* wmod-import-size n))) (nf 0) (nt 0) (nm 0) (ng 0))
                   (declare (type u32 nf nt nm ng))
                   (put (+ ix wmod-ix-nimports) n) (put (+ ix wmod-ix-imports) it)
                   (dotimes (k n)
                     (let ((e (+ it (* wmod-import-size k))))
                       (name (+ e wmod-i-module))
                       (name (+ e wmod-i-name))
                       (let ((kind (rd8)))
                         (put (+ e wmod-i-kind) kind)
                         (put (+ e wmod-i-d0) 0) (put (+ e wmod-i-d1) 0) (put (+ e wmod-i-d2) 0)
                         (case kind
                           (0 (put (+ e wmod-i-d0) (rd32)) (setq nf (+ nf 1)))
                           (1 (put (+ e wmod-i-d0) (valtype)) (limits (+ e wmod-i-d1)) (setq nt (+ nt 1)))
                           (2 (put (+ e wmod-i-d2) (limits (+ e wmod-i-d0))) (setq nm (+ nm 1)))
                           (3 (put (+ e wmod-i-d0) (valtype))
                            (let ((mut (rd8))) (when (> mut 1) (bad)) (put (+ e wmod-i-d1) mut))
                            (setq ng (+ ng 1)))
                           (4 (return-from parse fmt-e-unsupported))
                           (t (bad))))))
                   (put (+ ix wmod-ix-ifuncs) nf) (put (+ ix wmod-ix-itables) nt)
                   (put (+ ix wmod-ix-imems) nm) (put (+ ix wmod-ix-iglobals) ng)))
              (3 (let* ((n (rd32)) (ft (table (* 4 n))))
                   (put (+ ix wmod-ix-nfuncs) n) (put (+ ix wmod-ix-funcs) ft)
                   (dotimes (k n) (put (+ ft (* 4 k)) (rd32)))))
              (4 (let* ((n (rd32)) (tt (table (* wmod-table-size n))))
                   (put (+ ix wmod-ix-ntables) n) (put (+ ix wmod-ix-tables) tt)
                   (dotimes (k n)
                     (let ((e (+ tt (* wmod-table-size k))))
                       (put e (valtype))
                       (limits (+ e 4))))))
              (5 (let* ((n (rd32)) (mt (table (* wmod-mem-size n))))
                   (put (+ ix wmod-ix-nmems) n) (put (+ ix wmod-ix-mems) mt)
                   (dotimes (k n)
                     (let ((e (+ mt (* wmod-mem-size k))))
                       (put (+ e 8) (limits e))))))
              (6 (let* ((n (rd32)) (gt (table (* wmod-global-size n))))
                   (put (+ ix wmod-ix-nglobals) n) (put (+ ix wmod-ix-globals) gt)
                   (dotimes (k n)
                     (let ((e (+ gt (* wmod-global-size k))))
                       (put e (valtype))
                       (let ((mut (rd8))) (when (> mut 1) (bad)) (put (+ e 4) mut))
                       (const-expr (+ e 8))))))
              (7 (let* ((n (rd32)) (et (table (* wmod-export-size n))))
                   (put (+ ix wmod-ix-nexports) n) (put (+ ix wmod-ix-exports) et)
                   (dotimes (k n)
                     (let ((e (+ et (* wmod-export-size k))))
                       (name e)
                       (let ((kind (rd8))) (when (> kind 3) (if (= kind 4) (return-from parse fmt-e-unsupported) (bad)))
                         (put (+ e 8) kind))
                       (put (+ e 12) (rd32))))))
              (8 (put (+ ix wmod-ix-start) (+ (rd32) 1)))
              (9 (put (+ ix wmod-ix-nelems) (rd32)) (put (+ ix wmod-ix-elems) from) (setq *wmod-p* end))
              (10 (let* ((n (rd32)) (ct (table (* wmod-code-size n))))
                    (put (+ ix wmod-ix-ncode) n) (put (+ ix wmod-ix-code) ct)
                    (dotimes (k n)
                      (let* ((len (rd32)) (at *wmod-p*))
                        (when (> (+ at len) end) (bad))
                        (put (+ ct (* wmod-code-size k)) at)
                        (put (+ ct (* wmod-code-size k) 4) len)
                        (setq *wmod-p* (+ at len))))))
              (11 (put (+ ix wmod-ix-ndata) (rd32)) (put (+ ix wmod-ix-data) from) (setq *wmod-p* end))
              (12 (rd32))
              (t (bad)))
            (unless (= *wmod-p* end) (bad))))
        (unless (= (mem-read 32 (+ ix wmod-ix-nfuncs)) (mem-read 32 (+ ix wmod-ix-ncode))) (bad))
        (setq *wmod-end* top)
        fmt-ok))))
