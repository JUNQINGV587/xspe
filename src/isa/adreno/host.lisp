;;;; host.lisp - an a6xx as an abstract graphics host: register writes as effects on the graphics state, and the command processor.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; As src/isa/vk describes a Vulkan command by what it does to the abstract graphics state
;;;; (src/core/gfx.lisp, docs/gfx.md), here a register's value does it: the command processor's PKT4
;;;; writes are the host's instructions, and a draw packet reads what they left. One description serves
;;;; both ways (DEFA6XX below):
;;;;
;;;;   (defa6xx "GRAS_SU_CNTL" (cull_front cull_back front_cw)
;;;;     ((raster cull-mode) (logior cull_front (ash cull_back 1))) ...)
;;;;
;;;; names the register's fields the clauses read (each checked against the database on the model's
;;;; chip) and gives each place of the state it writes as an expression over them. Run, it is
;;;; A6XX/<NAME>, which the reference command processor below calls on each write (A6XX-APPLY dispatches
;;;; on the offset); read, it is what isel's search solves (src/isel/adreno.lisp, A6XX-SOLVE-GROUP): the
;;;; values of every register that writes a state group, found together by SAT for the state a plan wants.
;;;;
;;;;   (a6xx-cp-run m code n)  runs N dwords of CODE on M (an A6XX: 64 Ki registers, the state GFX,
;;;;                           counters): PKT4 writes, CP_DRAW_INDX_OFFSET (the topology and the index
;;;;                           count of a draw), CP_NOP; any other packet is counted in A6XX-UNKNOWN and
;;;;                           skipped by its count; a header that is no packet, a write past the
;;;;                           registers or a packet past the code counts in A6XX-BAD and stops the run
;;;;
;;;; Done here: cull mode and front face, depth test, write and compare, stencil test and both faces'
;;;; operations and compare, scissor 0, the draw's topology. The rest is README.md's "Next".
;;;;
;;;; The enums' codes: the database's compare functions and stencil operations are Vulkan's order,
;;;; so the abstract state's; its primitive types map by name (ADRENO->GFX), and a type the abstract
;;;; state has no name for (DI_PT_NONE, DI_PT_POINTLIST_PSIZE, the patches) is counted, not guessed.

(in-package :isa.adreno)

;;; ---- the database's enums as the abstract state's ------------------------------------------------

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defparameter *adreno-gfx-names*
    '((compare-op "adreno_compare_func"
       ("FUNC_NEVER" never) ("FUNC_LESS" less) ("FUNC_EQUAL" equal) ("FUNC_LEQUAL" less-or-equal)
       ("FUNC_GREATER" greater) ("FUNC_NOTEQUAL" not-equal) ("FUNC_GEQUAL" greater-or-equal) ("FUNC_ALWAYS" always))
      (stencil-op "adreno_stencil_op"
       ("STENCIL_KEEP" keep) ("STENCIL_ZERO" zero) ("STENCIL_REPLACE" replace)
       ("STENCIL_INCR_CLAMP" increment-and-clamp) ("STENCIL_DECR_CLAMP" decrement-and-clamp)
       ("STENCIL_INVERT" invert) ("STENCIL_INCR_WRAP" increment-and-wrap) ("STENCIL_DECR_WRAP" decrement-and-wrap))
      (topology "pc_di_primtype"
       ("DI_PT_POINTLIST" point-list) ("DI_PT_LINELIST" line-list) ("DI_PT_LINESTRIP" line-strip)
       ("DI_PT_TRILIST" triangle-list) ("DI_PT_TRIFAN" triangle-fan) ("DI_PT_TRISTRIP" triangle-strip)
       ("DI_PT_LINELOOP" line-loop) ("DI_PT_RECTLIST" rectangle-list)
       ("DI_PT_LINE_ADJ" line-list-with-adjacency) ("DI_PT_LINESTRIP_ADJ" line-strip-with-adjacency)
       ("DI_PT_TRI_ADJ" triangle-list-with-adjacency) ("DI_PT_TRISTRIP_ADJ" triangle-strip-with-adjacency)))
    "(kind enum (value-name canonical-name) ...): which database value is which abstract one")

  (defun adreno-gfx-map (kind)
    "((database value . canonical code) ...) of KIND on the model's chip"
    (let ((e (or (assoc kind *adreno-gfx-names*) (error "no map of ~S to the database's enums" kind))))
      (mapcar (lambda (p) (cons (adreno-enum-value-of (second e) (first p)) (gfx-enum-code kind (symbol-name (second p)))))
              (cddr e)))))

(defmacro adreno->gfx (kind x)
  "the canonical code of the database value X of KIND, -1 when the abstract state has no name for it"
  (let ((m (adreno-gfx-map kind)))
    (if (every (lambda (p) (= (car p) (cdr p))) m)
        (if (= (length m) (ash 1 (integer-length (1- (length m)))))
            x
            `(if (< ,x ,(length m)) ,x -1))
        `(case ,x ,@(mapcar (lambda (p) `(,(car p) ,(cdr p))) m) (otherwise -1)))))

;;; ---- the machine ----------------------------------------------------------------------------------

(defstruct (a6xx (:conc-name a6xx-))
  (regs (make-array 65536 :element-type '(unsigned-byte 32) :initial-element 0)
   :type (simple-array (unsigned-byte 32) (65536)))
  (gfx (make-gfx) :type gfx)
  (draws 0 :type (unsigned-byte 32))      ; draws run
  (indices 0 :type (unsigned-byte 32))    ; the last draw's index count
  (unknown 0 :type (unsigned-byte 32))    ; packets and values this description does not run yet
  (bad 0 :type (unsigned-byte 32)))       ; headers that are no packet, writes past the registers

;;; ---- register semantics ---------------------------------------------------------------------------
;;;
;;; (defa6xx REG (FIELD ...) (PLACE EXPR) ...): what writing REG does, each clause a place of the abstract
;;; state ((group field) or (group index field), as GS takes it) and its new value, an expression over
;;; the FIELDs' values: integers, + - * logand logior logxor ash, wrap, if, =, and, or, (gfx-code kind
;;; name), (adreno->gfx kind x) (the canonical code of a database value, -1 when the state has none) and
;;; (state PLACE), the place's value before the write. Declarative, so one description runs both ways:
;;; A6XX/<REG> applies it (a -1 is counted in *A6XX-UNKNOWN-VALUES*, never stored), and isel's search
;;; (src/isel/adreno.lisp) reads the clauses of every register that writes a state group at once.

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defvar *a6xx-sems* nil "((offset name fields clauses fn) ...): the registers DEFA6XX describes, the last first;
     a field (name low width), a clause (place expr) with its macros expanded")

  (defun a6xx-sem-name (name)
    "A6XX/GRAS-SU-CNTL, A6XX/GRAS-SC-SCREEN-SCISSOR-0-TL"
    (intern (concatenate 'string "A6XX/" (substitute-if #\- (lambda (c) (find c "_.[")) (remove #\] name)))
            :isa.adreno))

  (defun a6xx-expand (x)
    "X with GFX-CODE and ADRENO->GFX expanded (into constants and IFs), so the search reads plain integers"
    (cond ((atom x) x)
          ((eq (car x) 'gfx-code) (gfx-enum-code (second x) (symbol-name (third x))))
          ((eq (car x) 'adreno->gfx)
           (let ((v (a6xx-expand (third x))) (m (adreno-gfx-map (second x))))
             (if (every (lambda (p) (= (car p) (cdr p))) m)
                 (if (= (length m) (ash 1 (integer-length (1- (length m))))) v `(if (< ,v ,(length m)) ,v -1))
                 (reduce (lambda (p rest) `(if (= ,v ,(car p)) ,(cdr p) ,rest)) m :from-end t :initial-value -1))))
          ((eq (car x) 'state) x)
          (t (cons (car x) (mapcar #'a6xx-expand (cdr x))))))

  (defun a6xx-runtime (x)
    "X as run: (state PLACE) is the place in GFX"
    (cond ((atom x) x)
          ((eq (car x) 'state) `(gs ,@(second x)))
          (t (cons (car x) (mapcar #'a6xx-runtime (cdr x)))))))

(defmacro defa6xx (reg fields &body clauses)
  "REG: \"NAME\", or (\"ARRAY\" index \"MEMBER\") for an element; FIELDS: the fields the clauses read"
  (let* ((spec (if (consp reg) (adreno-member-spec (first reg) (third reg)) (adreno-reg-spec reg)))
         (offset (if (consp reg) (+ (third (adreno-array-spec (first reg))) (* (second reg) (fourth (adreno-array-spec (first reg))))
                                    (third spec))
                     (third spec)))
         (name (if (consp reg) (format nil "~A[~D].~A" (first reg) (second reg) (third reg)) reg))
         (fs (mapcar (lambda (f) (let ((d (adreno-field-spec spec (symbol-name f))))
                                   (list (symbol-name f) (second d) (1+ (- (third d) (second d))))))
                     fields))
         (expanded (mapcar (lambda (c) (list (first c) (a6xx-expand (second c)))) clauses))
         (fn (a6xx-sem-name name)))
    `(progn
       (eval-when (:compile-toplevel :load-toplevel :execute)
         (setq *a6xx-sems* (cons (list ,offset ,name ',fs ',expanded ',fn)
                                 (remove ,offset *a6xx-sems* :key #'first))))
       (defun ,fn (gfx value)
         (declare (type gfx gfx) (type (unsigned-byte 32) value) (ignorable gfx value))
         (let ,(mapcar (lambda (f d) `(,f (bit-field value ,(second d) ,(third d)))) fields fs)
           (declare (ignorable ,@fields))
           ;; every clause's value first (a clause reads the state before the write), then the stores
           (let ,(loop for c in expanded for i from 0 collect `(,(a6xx-clause-var i) ,(a6xx-runtime (second c))))
             ,@(loop for c in expanded for i from 0
                     collect `(if (< ,(a6xx-clause-var i) 0)
                                  (incf *a6xx-unknown-values*)
                                  (setf (gs ,@(first c)) ,(a6xx-clause-var i))))))
         nil))))

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun a6xx-clause-var (i) (intern (format nil "A6XX-CLAUSE-~D" i) :isa.adreno)))

(defvar *a6xx-unknown-values* 0 "database values a register wrote that the abstract state has no name for")
(declaim (type (unsigned-byte 32) *a6xx-unknown-values*))

(defun a6xx-sems ()
  "((offset name fields clauses fn) ...): every register DEFA6XX describes, in the order they were described"
  (reverse *a6xx-sems*))

;; cull-mode is bit 0 front, bit 1 back (gfx.lisp)
(defa6xx "GRAS_SU_CNTL" (cull_front cull_back front_cw)
  ((raster cull-mode) (logior cull_front (ash cull_back 1)))
  ((raster front-face) (if (= front_cw 1) (gfx-code front-face clockwise) (gfx-code front-face counter-clockwise))))

(defa6xx "RB_DEPTH_CNTL" (z_test_enable z_write_enable zfunc)
  ((depth test) z_test_enable)
  ((depth write) z_write_enable)
  ((depth compare) (adreno->gfx compare-op zfunc)))

;; one test for both faces in the abstract state; STENCIL_ENABLE_BF gives the back face its own
;; operations, else it takes the front's
(defa6xx "RB_STENCIL_CNTL" (stencil_enable stencil_enable_bf func fail zpass zfail func_bf fail_bf zpass_bf zfail_bf)
  ((stencil test) stencil_enable)
  ((stencil-face 0 compare) (adreno->gfx compare-op func))
  ((stencil-face 0 fail-op) (adreno->gfx stencil-op fail))
  ((stencil-face 0 pass-op) (adreno->gfx stencil-op zpass))
  ((stencil-face 0 depth-fail-op) (adreno->gfx stencil-op zfail))
  ((stencil-face 1 compare) (adreno->gfx compare-op (if (= stencil_enable_bf 1) func_bf func)))
  ((stencil-face 1 fail-op) (adreno->gfx stencil-op (if (= stencil_enable_bf 1) fail_bf fail)))
  ((stencil-face 1 pass-op) (adreno->gfx stencil-op (if (= stencil_enable_bf 1) zpass_bf zpass)))
  ((stencil-face 1 depth-fail-op) (adreno->gfx stencil-op (if (= stencil_enable_bf 1) zfail_bf zfail))))

;; scissor 0: TL the first pixel in, BR the last (inclusive, as Mesa's tu6_emit_scissor writes them); BR's
;; extent reads TL's corner, so the two are searched together
(defa6xx ("GRAS_SC_SCREEN_SCISSOR" 0 "TL") (x y)
  ((scissor 0 x) x)
  ((scissor 0 y) y))

(defa6xx ("GRAS_SC_SCREEN_SCISSOR" 0 "BR") (x y)
  ((scissor 0 width) (wrap 32 (- (+ x 1) (state (scissor 0 x)))))
  ((scissor 0 height) (wrap 32 (- (+ y 1) (state (scissor 0 y))))))

(defmacro define-a6xx-apply ()
  `(defun a6xx-apply (gfx reg value)
     "the effects of writing VALUE to register REG on the state GFX (none for a register not described)"
     (declare (type gfx gfx) (type (unsigned-byte 32) reg value) (ignorable gfx value))
     (case reg
       ,@(mapcar (lambda (s) `(,(first s) (,(fifth s) gfx value))) (a6xx-sems))
       (otherwise nil))))

(define-a6xx-apply)

;;; ---- the command processor --------------------------------------------------------------------------

(defun a6xx-draw (m initiator count)
  "CP_DRAW_INDX_OFFSET's payload: its initiator (dword 0) and NUM_INDICES (dword 2)"
  (declare (type a6xx m) (type (unsigned-byte 32) initiator count))
  (let ((gfx (a6xx-gfx m)) (topo (adreno->gfx topology (adreno-packet-field "CP_DRAW_INDX_OFFSET" "0" "PRIM_TYPE" initiator))))
    (if (< topo 0)
        (incf (a6xx-unknown m))
        (setf (gs primitive topology) topo))
    (setf (a6xx-indices m) count)
    (incf (a6xx-draws m))))

(defun a6xx-cp-run (m code n)
  (declare (type a6xx m) (type (simple-array (unsigned-byte 32) (*)) code) (type (unsigned-byte 32) n))
  (let ((pc 0))
    (declare (type (unsigned-byte 32) pc))
    (loop while (< pc n)
          do (let ((w (aref code pc)))
               (cond ((= (adreno-pkt-valid w) 0)
                      (incf (a6xx-bad m)) (setq pc n))
                     ((= (adreno-pkt-type w) 4)
                      (let ((reg (adreno-pkt4-reg w)) (cnt (adreno-pkt4-count w)))
                        (if (or (> (+ pc 1 cnt) n) (> (+ reg cnt) 65536))
                            (progn (incf (a6xx-bad m)) (setq pc n))
                            (progn
                              (dotimes (i cnt)
                                (let ((v (aref code (+ pc 1 i))))
                                  (setf (aref (a6xx-regs m) (+ reg i)) v)
                                  (a6xx-apply (a6xx-gfx m) (+ reg i) v)))
                              (setq pc (+ pc 1 cnt))))))
                     (t
                      (let ((op (adreno-pkt7-op w)) (cnt (adreno-pkt7-count w)))
                        (if (> (+ pc 1 cnt) n)
                            (progn (incf (a6xx-bad m)) (setq pc n))
                            (progn
                              (cond ((and (= op (adreno-op "CP_DRAW_INDX_OFFSET")) (>= cnt 3))
                                     (a6xx-draw m (aref code (+ pc 1)) (aref code (+ pc 3))))
                                    ((= op (adreno-op "CP_NOP")))
                                    (t (incf (a6xx-unknown m))))
                              (setq pc (+ pc 1 cnt)))))))))))

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun a6xx-state-value (gfx place)
    "the value at PLACE, (group [index] field), of the state GFX"
    (let* ((group (first place)) (field (car (last place))) (index (if (cddr place) (second place)))
           (v (funcall (symbol-function (gfx-sym 'gfx (gfx-sym group field))) gfx)))
      (if index (aref v index) v))))
