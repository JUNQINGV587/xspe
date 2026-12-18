;;;; link.lisp - the store of WebAssembly instances: modules instantiated, their imports resolved by name, rolled back on a failure.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The store ([WASM3] 4.2.3) as arrays, an index 0 none: its functions, tables, memories and globals, each
;;;; owned by the instance that defined it. An instance ([WASM3] 4.2.6) keeps four index spaces, one a kind, as
;;;; runs of *WL-SPACE*: its function index I is the store function (aref *wl-space* (+ base I)), the base its
;;;; own, so every immediate of its code resolves as base + index. The imports come first in each space, then the
;;;; module's own definitions ([WASM3] 2.5.1).
;;;;
;;;; A module is read with the module reader (src/lib/wasmmod.lisp), in guest memory, its index beside it.
;;;; WASM-INSTANTIATE resolves each import by its module name, registered beforehand (WASM-REGISTER: a name, and
;;;; the instance it stands for), and its field name, among that instance's exports, then matches its kind and
;;;; its type ([WASM3] 4.5.4: a function's type the same; a table's reference type the same and its limits
;;;; within the import's; a memory's limits the same way and its sharing the same; a global's value type and
;;;; mutability the same). It then allocates the module's own functions, tables, memories and globals (a global
;;;; its initializer's value: a constant, global.get of a global before it, ref.null, ref.func). A failure takes
;;;; back everything the instantiation allocated (the instances, the store's arrays and the index spaces return
;;;; to their sizes before it) and says why in *WL-WHY* and *WL-ARG*.
;;;;
;;;; Not done here yet (#2032): a validator before instantiation, the element and data segments, the start
;;;; function, the linear memories' bytes (a memory is its limits), and running anything.

(in-package :sys.wasm)

;;; the store's room
(defconstant +wl-instances+ 64)
(defconstant +wl-funcs+ 4096)
(defconstant +wl-tables+ 256)
(defconstant +wl-mems+ 256)
(defconstant +wl-globals+ 1024)
(defconstant +wl-spaces+ 8192)
(defconstant +wl-names+ 64)

;;; why an instantiation failed (*WL-ARG* says which)
(defconstant +wl-ok+ 0)
(defconstant +wl-format+ 1)       ; the module reader's failure: its FMT-E code, as 32 bits
(defconstant +wl-no-module+ 2)    ; no instance registered under an import's module name: the import's index
(defconstant +wl-no-export+ 3)    ; the instance exports no such field: the import's index
(defconstant +wl-kind+ 4)         ; the export is of another kind: the import's index
(defconstant +wl-type+ 5)         ; its type does not match the import's: the import's index
(defconstant +wl-full+ 6)         ; the store is full: 1 instances, 2 functions, 3 tables, 4 memories, 5 globals,
                                  ; 6 index spaces, 7 names

(declaim (type u32 *wl-why* *wl-arg* *wl-ninst* *wl-nfunc* *wl-ntable* *wl-nmem* *wl-nglobal* *wl-nspace* *wl-nnames*))
(defparameter *wl-why* 0)
(defparameter *wl-arg* 0)
(defparameter *wl-ninst* 0 "the instances: 1 .. *WL-NINST*")
(defparameter *wl-nfunc* 0 "the store's functions: 1 .. *WL-NFUNC*")
(defparameter *wl-ntable* 0)
(defparameter *wl-nmem* 0)
(defparameter *wl-nglobal* 0)
(defparameter *wl-nspace* 0 "the words of *WL-SPACE* the instances use")
(defparameter *wl-nnames* 0)

(defmacro define-wl-arrays (&rest specs)
  `(progn
     ,@(loop for (name room type) in specs
             collect `(declaim (type (simple-array ,type (,room)) ,name))
             collect `(defvar ,name (make-array ,room :element-type ',type :initial-element 0)))))

(define-wl-arrays
  ;; an instance: its module and index in guest memory, and its four index spaces (base, count)
  (*wl-i-mod* 65 u32) (*wl-i-ix* 65 u32)
  (*wl-i-fx* 65 u32) (*wl-i-nf* 65 u32) (*wl-i-tx* 65 u32) (*wl-i-nt* 65 u32)
  (*wl-i-mx* 65 u32) (*wl-i-nm* 65 u32) (*wl-i-gx* 65 u32) (*wl-i-ng* 65 u32)
  ;; a function: the instance that defined it, its type index and its code's index there
  (*wl-f-inst* 4097 u32) (*wl-f-type* 4097 u32) (*wl-f-code* 4097 u32)
  ;; a table: its reference type and limits; a memory: its limits and their flags
  (*wl-t-type* 257 u32) (*wl-t-min* 257 u32) (*wl-t-max* 257 u32)
  (*wl-m-min* 257 u32) (*wl-m-max* 257 u32) (*wl-m-flags* 257 u32)
  ;; a global: its value type, its mutability, its value's bits
  (*wl-g-type* 1025 u32) (*wl-g-mut* 1025 u32) (*wl-g-val* 1025 u64)
  ;; the index spaces: store addresses
  (*wl-space* 8192 u32)
  ;; the registry: a name's bytes in guest memory, the instance it stands for
  (*wl-n-addr* 64 u32) (*wl-n-len* 64 u32) (*wl-n-inst* 64 u32)
  ;; an instantiation's imports of each kind so far
  (*wl-cursor* 4 u32))

(defun wasm-store-reset ()
  "an empty store and registry"
  (setq *wl-why* +wl-ok+ *wl-arg* 0 *wl-ninst* 0 *wl-nfunc* 0 *wl-ntable* 0 *wl-nmem* 0 *wl-nglobal* 0
        *wl-nspace* 0 *wl-nnames* 0)
  nil)

(defun wasm-register (addr len inst)
  "the LEN bytes at guest ADDR a module name the imports find instance INST under -> 1, or 0 (full)"
  (declare (type u32 addr len inst))
  (if (>= *wl-nnames* +wl-names+)
      (progn (setq *wl-why* +wl-full+ *wl-arg* 7) 0)
      (progn (setf (aref *wl-n-addr* *wl-nnames*) addr (aref *wl-n-len* *wl-nnames*) len
                   (aref *wl-n-inst* *wl-nnames*) inst)
             (setq *wl-nnames* (+ *wl-nnames* 1))
             1)))

(defun wl-module-named (addr len)
  "the instance registered last under the LEN bytes at guest ADDR, or 0"
  (declare (type u32 addr len))
  (let ((found 0))
    (declare (type u32 found))
    (dotimes (k *wl-nnames*)
      (when (= (wmod-bytes= (aref *wl-n-addr* k) (aref *wl-n-len* k) addr len) 1)
        (setq found (aref *wl-n-inst* k))))
    found))

(defun wl-export (inst addr len)
  "the export entry of instance INST named by the LEN bytes at guest ADDR (its index's table), or 0"
  (declare (type u32 inst addr len))
  (let* ((m (aref *wl-i-mod* inst)) (ix (aref *wl-i-ix* inst))
         (n (mem-read 32 (+ ix wmod-ix-nexports))) (et (mem-read 32 (+ ix wmod-ix-exports))) (found 0))
    (declare (type u32 m ix n et found))
    (dotimes (k n)
      (let ((e (+ et (* wmod-export-size k))))
        (declare (type u32 e))
        (when (and (= found 0)
                   (= (wmod-bytes= (+ m (mem-read 32 e)) (mem-read 32 (+ e 4)) addr len) 1))
          (setq found e))))
    found))

(defun wasm-export-index (inst addr len kind)
  "the index in instance INST's KIND space of its export named by the LEN bytes at guest ADDR, or #xFFFFFFFF"
  (declare (type u32 inst addr len kind))
  (let ((e (wl-export inst addr len)))
    (declare (type u32 e))
    (if (and (/= e 0) (= (mem-read 32 (+ e 8)) kind)) (mem-read 32 (+ e 12)) #xFFFFFFFF)))

(defun wasm-func-addr (inst i)
  "the store function of instance INST's function index I"
  (declare (type u32 inst i))
  (aref *wl-space* (+ (aref *wl-i-fx* inst) i)))
(defun wasm-table-addr (inst i) (declare (type u32 inst i)) (aref *wl-space* (+ (aref *wl-i-tx* inst) i)))
(defun wasm-mem-addr (inst i) (declare (type u32 inst i)) (aref *wl-space* (+ (aref *wl-i-mx* inst) i)))
(defun wasm-global-addr (inst i) (declare (type u32 inst i)) (aref *wl-space* (+ (aref *wl-i-gx* inst) i)))

(defun wl-space-addr (inst kind i)
  "the store address of instance INST's index I of KIND"
  (declare (type u32 inst kind i))
  (case kind
    (0 (wasm-func-addr inst i))
    (1 (wasm-table-addr inst i))
    (2 (wasm-mem-addr inst i))
    (t (wasm-global-addr inst i))))

(defun wl-type= (m1 ix1 t1 m2 ix2 t2)
  "1 when type T1 of the module at M1 (index IX1) is type T2 of the one at M2: the same parameters and results"
  (declare (type u32 m1 ix1 t1 m2 ix2 t2))
  (if (or (>= t1 (mem-read 32 (+ ix1 wmod-ix-ntypes))) (>= t2 (mem-read 32 (+ ix2 wmod-ix-ntypes))))
      0
      (let ((a (+ (mem-read 32 (+ ix1 wmod-ix-types)) (* wmod-type-size t1)))
            (b (+ (mem-read 32 (+ ix2 wmod-ix-types)) (* wmod-type-size t2))))
        (declare (type u32 a b))
        (if (and (= (wmod-bytes= (+ m1 (mem-read 32 (+ a 4))) (mem-read 32 a)
                                 (+ m2 (mem-read 32 (+ b 4))) (mem-read 32 b)) 1)
                 (= (wmod-bytes= (+ m1 (mem-read 32 (+ a 12))) (mem-read 32 (+ a 8))
                                 (+ m2 (mem-read 32 (+ b 12))) (mem-read 32 (+ b 8))) 1))
            1 0))))

(defun wl-limits-in (min max imin imax)
  "1 when limits MIN .. MAX lie within an import's IMIN .. IMAX ([WASM3] 4.5.4: at least its minimum, and a
   maximum within its maximum when it has one)"
  (declare (type u32 min max imin imax))
  (if (and (>= min imin) (or (= imax wmod-no-max) (and (/= max wmod-no-max) (<= max imax)))) 1 0))

(defun wl-import-matches (inst kind addr m ix e)
  "1 when the store's KIND item at ADDR matches the import entry E of the module at M (index IX) that instance
   INST instantiates"
  (declare (type u32 inst kind addr m ix e) (ignorable inst))
  (let ((d0 (mem-read 32 (+ e wmod-i-d0))) (d1 (mem-read 32 (+ e wmod-i-d1))) (d2 (mem-read 32 (+ e wmod-i-d2))))
    (declare (type u32 d0 d1 d2))
    (case kind
      (0 (let ((owner (aref *wl-f-inst* addr)))
           (declare (type u32 owner))
           (wl-type= m ix d0 (aref *wl-i-mod* owner) (aref *wl-i-ix* owner) (aref *wl-f-type* addr))))
      (1 (if (= (aref *wl-t-type* addr) d0) (wl-limits-in (aref *wl-t-min* addr) (aref *wl-t-max* addr) d1 d2) 0))
      (2 (if (= (logand (aref *wl-m-flags* addr) 2) (logand d2 2))
             (wl-limits-in (aref *wl-m-min* addr) (aref *wl-m-max* addr) d0 d1)
             0))
      (t (if (and (= (aref *wl-g-type* addr) d0) (= (aref *wl-g-mut* addr) d1)) 1 0)))))

(defun wl-const (inst m off)
  "the value of the constant expression at offset OFF of the module at M, in instance INST: a constant's bits,
   a global's value (global.get), a function's store address (ref.func), 0 (ref.null)"
  (declare (type u32 inst m off))
  (let ((op (mem-read 8 (+ m off))))
    (declare (type u32 op))
    (setq *wmod-p* (+ off 1))
    (case op
      (#x41 (wrap 32 (wmod-leb m #xFFFFFFFF 32 1)))
      (#x42 (wmod-leb m #xFFFFFFFF 64 1))
      (#x43 (wmod-le (+ m off 1) 4))
      (#x44 (wmod-le (+ m off 1) 8))
      (#x23 (aref *wl-g-val* (wasm-global-addr inst (wrap 32 (wmod-leb m #xFFFFFFFF 32 0)))))
      (#xD2 (wasm-func-addr inst (wrap 32 (wmod-leb m #xFFFFFFFF 32 0))))
      (t 0))))

(defmacro wl-fail (why arg) `(progn (setq *wl-why* ,why *wl-arg* ,arg) (return-from instantiate 0)))

(defun wasm-instantiate (m size ix room)
  "the module of SIZE bytes at guest M, its index at IX (ROOM bytes), instantiated -> its instance, or 0 (why in
   *WL-WHY* and *WL-ARG*, nothing of it kept)"
  (declare (type u32 m size ix room))
  (let ((ninst *wl-ninst*) (nfunc *wl-nfunc*) (ntable *wl-ntable*) (nmem *wl-nmem*) (nglobal *wl-nglobal*)
        (nspace *wl-nspace*) (inst 0))
    (declare (type u32 ninst nfunc ntable nmem nglobal nspace inst))
    (setq *wl-why* +wl-ok+ *wl-arg* 0)
    (setq inst
          (block instantiate
            (let ((r (wasm-mod-parse m size ix room)))
              (unless (= r fmt-ok) (wl-fail +wl-format+ (wrap 32 r))))
            (when (>= *wl-ninst* +wl-instances+) (wl-fail +wl-full+ 1))
            (let* ((i (+ *wl-ninst* 1))
                   (nf (+ (mem-read 32 (+ ix wmod-ix-ifuncs)) (mem-read 32 (+ ix wmod-ix-nfuncs))))
                   (nt (+ (mem-read 32 (+ ix wmod-ix-itables)) (mem-read 32 (+ ix wmod-ix-ntables))))
                   (nm (+ (mem-read 32 (+ ix wmod-ix-imems)) (mem-read 32 (+ ix wmod-ix-nmems))))
                   (ng (+ (mem-read 32 (+ ix wmod-ix-iglobals)) (mem-read 32 (+ ix wmod-ix-nglobals))))
                   (cursor *wl-cursor*))
              (declare (type u32 i nf nt nm ng) (type (simple-array u32 (4)) cursor))
              (dotimes (k 4) (setf (aref cursor k) 0))
              (when (> (+ *wl-nspace* nf nt nm ng) +wl-spaces+) (wl-fail +wl-full+ 6))
              (setq *wl-ninst* i)
              (setf (aref *wl-i-mod* i) m (aref *wl-i-ix* i) ix
                    (aref *wl-i-fx* i) *wl-nspace* (aref *wl-i-nf* i) nf
                    (aref *wl-i-tx* i) (+ *wl-nspace* nf) (aref *wl-i-nt* i) nt
                    (aref *wl-i-mx* i) (+ *wl-nspace* nf nt) (aref *wl-i-nm* i) nm
                    (aref *wl-i-gx* i) (+ *wl-nspace* nf nt nm) (aref *wl-i-ng* i) ng)
              (setq *wl-nspace* (+ *wl-nspace* nf nt nm ng))
              ;; the imports, in their order: each kind's at the front of its space
              (let ((n (mem-read 32 (+ ix wmod-ix-nimports))) (it (mem-read 32 (+ ix wmod-ix-imports))))
                (declare (type u32 n it))
                (dotimes (k n)
                  (let* ((e (+ it (* wmod-import-size k)))
                         (kind (mem-read 32 (+ e wmod-i-kind)))
                         (from (wl-module-named (+ m (mem-read 32 (+ e wmod-i-module)))
                                                (mem-read 32 (+ e wmod-i-module-len)))))
                    (declare (type u32 e kind from))
                    (when (= from 0) (wl-fail +wl-no-module+ k))
                    (let ((x (wl-export from (+ m (mem-read 32 (+ e wmod-i-name))) (mem-read 32 (+ e wmod-i-name-len)))))
                      (declare (type u32 x))
                      (when (= x 0) (wl-fail +wl-no-export+ k))
                      (unless (= (mem-read 32 (+ x 8)) kind) (wl-fail +wl-kind+ k))
                      (let ((addr (wl-space-addr from kind (mem-read 32 (+ x 12)))))
                        (declare (type u32 addr))
                        (unless (= (wl-import-matches i kind addr m ix e) 1) (wl-fail +wl-type+ k))
                        (setf (aref *wl-space* (+ (case kind (0 (aref *wl-i-fx* i)) (1 (aref *wl-i-tx* i))
                                                    (2 (aref *wl-i-mx* i)) (t (aref *wl-i-gx* i)))
                                                  (aref cursor kind)))
                              addr
                              (aref cursor kind) (+ (aref cursor kind) 1)))))))
              ;; the module's own functions, tables, memories and globals, after its imports
              (let ((n (mem-read 32 (+ ix wmod-ix-nfuncs))) (ft (mem-read 32 (+ ix wmod-ix-funcs))))
                (declare (type u32 n ft))
                (dotimes (k n)
                  (when (>= *wl-nfunc* +wl-funcs+) (wl-fail +wl-full+ 2))
                  (setq *wl-nfunc* (+ *wl-nfunc* 1))
                  (setf (aref *wl-f-inst* *wl-nfunc*) i (aref *wl-f-type* *wl-nfunc*) (mem-read 32 (+ ft (* 4 k)))
                        (aref *wl-f-code* *wl-nfunc*) k
                        (aref *wl-space* (+ (aref *wl-i-fx* i) (aref cursor 0) k)) *wl-nfunc*)))
              (let ((n (mem-read 32 (+ ix wmod-ix-ntables))) (tt (mem-read 32 (+ ix wmod-ix-tables))))
                (declare (type u32 n tt))
                (dotimes (k n)
                  (when (>= *wl-ntable* +wl-tables+) (wl-fail +wl-full+ 3))
                  (let ((e (+ tt (* wmod-table-size k))))
                    (declare (type u32 e))
                    (setq *wl-ntable* (+ *wl-ntable* 1))
                    (setf (aref *wl-t-type* *wl-ntable*) (mem-read 32 e) (aref *wl-t-min* *wl-ntable*) (mem-read 32 (+ e 4))
                          (aref *wl-t-max* *wl-ntable*) (mem-read 32 (+ e 8))
                          (aref *wl-space* (+ (aref *wl-i-tx* i) (aref cursor 1) k)) *wl-ntable*))))
              (let ((n (mem-read 32 (+ ix wmod-ix-nmems))) (mt (mem-read 32 (+ ix wmod-ix-mems))))
                (declare (type u32 n mt))
                (dotimes (k n)
                  (when (>= *wl-nmem* +wl-mems+) (wl-fail +wl-full+ 4))
                  (let ((e (+ mt (* wmod-mem-size k))))
                    (declare (type u32 e))
                    (setq *wl-nmem* (+ *wl-nmem* 1))
                    (setf (aref *wl-m-min* *wl-nmem*) (mem-read 32 e) (aref *wl-m-max* *wl-nmem*) (mem-read 32 (+ e 4))
                          (aref *wl-m-flags* *wl-nmem*) (mem-read 32 (+ e 8))
                          (aref *wl-space* (+ (aref *wl-i-mx* i) (aref cursor 2) k)) *wl-nmem*))))
              (let ((n (mem-read 32 (+ ix wmod-ix-nglobals))) (gt (mem-read 32 (+ ix wmod-ix-globals))))
                (declare (type u32 n gt))
                (dotimes (k n)
                  (when (>= *wl-nglobal* +wl-globals+) (wl-fail +wl-full+ 5))
                  (let ((e (+ gt (* wmod-global-size k))))
                    (declare (type u32 e))
                    (setq *wl-nglobal* (+ *wl-nglobal* 1))
                    (setf (aref *wl-g-type* *wl-nglobal*) (mem-read 32 e) (aref *wl-g-mut* *wl-nglobal*) (mem-read 32 (+ e 4))
                          (aref *wl-space* (+ (aref *wl-i-gx* i) (aref cursor 3) k)) *wl-nglobal*)
                    ;; after its space's slot: a global.get reads only the globals before it
                    (setf (aref *wl-g-val* *wl-nglobal*) (wl-const i m (mem-read 32 (+ e 8)))))))
              i)))
    ;; a failure: the instances, the store and the index spaces back to their sizes before
    (when (= inst 0)
      (setq *wl-ninst* ninst *wl-nfunc* nfunc *wl-ntable* ntable *wl-nmem* nmem *wl-nglobal* nglobal
            *wl-nspace* nspace))
    inst))
