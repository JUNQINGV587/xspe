;;;; host.lisp - an a6xx as an abstract graphics host: register writes as effects on the graphics state, the command processor, the planner.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; As src/isa/vk describes a Vulkan command by what it does to the abstract graphics state
;;;; (src/core/gfx.lisp, docs/gfx.md), here a register's value does it: the command processor's PKT4
;;;; writes are the host's instructions, and a draw packet reads what they left. One description serves
;;;; both ways:
;;;;
;;;;   (defa6xx "GRAS_SU_CNTL" (CULL_FRONT CULL_BACK FRONT_CW)
;;;;     (setf (gs raster cull-mode) (logior cull_front (ash cull_back 1)) ...))
;;;;
;;;; names the register's fields the body reads (each checked against the database on the model's chip)
;;;; and writes the state GFX from them. It defines A6XX/<NAME> (gfx value), which the reference command
;;;; processor below calls on each write (A6XX-APPLY dispatches on the offset), and records the fields
;;;; for A6XX-PLAN, the other way: the value of a register whose effects give the state a plan wants,
;;;; found by trying its fields' values (the search, not a second description; docs/isel.md).
;;;;
;;;;   (a6xx-cp-run m code n)  runs N dwords of CODE on M (an A6XX: 64 Ki registers, the state GFX,
;;;;                           counters): PKT4 writes, CP_DRAW_INDX_OFFSET (the topology and the index
;;;;                           count of a draw), CP_NOP; any other packet is counted in A6XX-UNKNOWN and
;;;;                           skipped by its count; a header that is no packet, a write past the
;;;;                           registers or a packet past the code counts in A6XX-BAD and stops the run
;;;;   (a6xx-plan "RB_DEPTH_CNTL" '(((depth test) . 1) ((depth compare) . 4)))   a value, at compile time
;;;;
;;;; Done here: cull mode and front face, depth test, write and compare, stencil test and both faces'
;;;; operations and compare, scissor 0, the draw's topology. The rest is the next PR's
;;;; (README.md, "Next"): viewports (floats), blend, the render targets and their formats, the
;;;; vertex input, the shader programs (ir3 from the guest's, SP_*_OBJ_START, CP_LOAD_STATE6), GMEM
;;;; and its bins, the events that flush the caches, and the host role's cost model.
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

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defvar *a6xx-sems* nil "((offset name fields fn) ...): the registers DEFA6XX describes, the last first; a field (name low width)")

  (defun a6xx-sem-name (name)
    "A6XX/GRAS-SU-CNTL, A6XX/GRAS-SC-SCREEN-SCISSOR-0-TL"
    (intern (concatenate 'string "A6XX/" (substitute-if #\- (lambda (c) (find c "_.[")) (remove #\] name)))
            :isa.adreno)))

(defmacro defa6xx (reg fields &body body)
  "REG: \"NAME\", or (\"ARRAY\" index \"MEMBER\") for an element. FIELDS: the register's fields BODY reads,
   bound by name to their values; BODY writes the state GFX"
  (let* ((spec (if (consp reg) (adreno-member-spec (first reg) (third reg)) (adreno-reg-spec reg)))
         (offset (if (consp reg) (+ (third (adreno-array-spec (first reg))) (* (second reg) (fourth (adreno-array-spec (first reg))))
                                    (third spec))
                     (third spec)))
         (name (if (consp reg) (format nil "~A[~D].~A" (first reg) (second reg) (third reg)) reg))
         (fs (mapcar (lambda (f) (let ((d (adreno-field-spec spec (symbol-name f))))
                                   (list (symbol-name f) (second d) (1+ (- (third d) (second d))))))
                     fields))
         (fn (a6xx-sem-name name)))
    `(progn
       (eval-when (:compile-toplevel :load-toplevel :execute)
         (setq *a6xx-sems* (cons (list ,offset ,name ',fs ',fn) (remove ,offset *a6xx-sems* :key #'first))))
       (defun ,fn (gfx value)
         (declare (type gfx gfx) (type (unsigned-byte 32) value) (ignorable gfx value))
         (let ,(mapcar (lambda (f d) `(,f (bit-field value ,(second d) ,(third d)))) fields fs)
           (declare (ignorable ,@fields))
           ,@body)
         nil))))

(defmacro adreno-set-code (place code)
  "PLACE <- CODE, a canonical code; CODE -1 (no name in the abstract state) leaves PLACE and is counted"
  `(let ((c ,code)) (if (< c 0) (incf *a6xx-unknown-values*) (setf ,place c))))

(defvar *a6xx-unknown-values* 0 "database values a register wrote that the abstract state has no name for")
(declaim (type (unsigned-byte 32) *a6xx-unknown-values*))

(defa6xx "GRAS_SU_CNTL" (cull_front cull_back front_cw)
  ;; cull-mode is bit 0 front, bit 1 back (gfx.lisp)
  (setf (gs raster cull-mode) (logior cull_front (ash cull_back 1))
        (gs raster front-face) (if (= front_cw 1) (gfx-code front-face clockwise) (gfx-code front-face counter-clockwise))))

(defa6xx "RB_DEPTH_CNTL" (z_test_enable z_write_enable zfunc)
  (setf (gs depth test) z_test_enable
        (gs depth write) z_write_enable)
  (adreno-set-code (gs depth compare) (adreno->gfx compare-op zfunc)))

(defa6xx "RB_STENCIL_CNTL" (stencil_enable stencil_enable_bf func fail zpass zfail func_bf fail_bf zpass_bf zfail_bf)
  ;; one test for both faces in the abstract state; STENCIL_ENABLE_BF gives the back face its own
  ;; operations, else it takes the front's
  (setf (gs stencil test) stencil_enable)
  (adreno-set-code (gs stencil-face 0 compare) (adreno->gfx compare-op func))
  (adreno-set-code (gs stencil-face 0 fail-op) (adreno->gfx stencil-op fail))
  (adreno-set-code (gs stencil-face 0 pass-op) (adreno->gfx stencil-op zpass))
  (adreno-set-code (gs stencil-face 0 depth-fail-op) (adreno->gfx stencil-op zfail))
  (let ((bf (= stencil_enable_bf 1)))
    (adreno-set-code (gs stencil-face 1 compare) (adreno->gfx compare-op (if bf func_bf func)))
    (adreno-set-code (gs stencil-face 1 fail-op) (adreno->gfx stencil-op (if bf fail_bf fail)))
    (adreno-set-code (gs stencil-face 1 pass-op) (adreno->gfx stencil-op (if bf zpass_bf zpass)))
    (adreno-set-code (gs stencil-face 1 depth-fail-op) (adreno->gfx stencil-op (if bf zfail_bf zfail)))))

;; scissor 0: TL the first pixel in, BR the last (inclusive, as Mesa's tu6_emit_scissor writes them)
(defa6xx ("GRAS_SC_SCREEN_SCISSOR" 0 "TL") (x y)
  (setf (gs scissor 0 x) x (gs scissor 0 y) y))

(defa6xx ("GRAS_SC_SCREEN_SCISSOR" 0 "BR") (x y)
  (setf (gs scissor 0 width) (wrap 32 (- (+ x 1) (gs scissor 0 x)))
        (gs scissor 0 height) (wrap 32 (- (+ y 1) (gs scissor 0 y)))))

(defmacro define-a6xx-apply ()
  `(defun a6xx-apply (gfx reg value)
     "the effects of writing VALUE to register REG on the state GFX (none for a register not described)"
     (declare (type gfx gfx) (type (unsigned-byte 32) reg value) (ignorable gfx value))
     (case reg
       ,@(mapcar (lambda (s) `(,(first s) (,(fourth s) gfx value))) (reverse *a6xx-sems*))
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

;;; ---- the planner: a register value for a wanted state ----------------------------------------------

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun a6xx-state-value (gfx place)
    "the value at PLACE, (group [index] field), of the state GFX"
    (let* ((group (first place)) (field (car (last place))) (index (if (cddr place) (second place)))
           (v (funcall (symbol-function (gfx-sym 'gfx (gfx-sym group field))) gfx)))
      (if index (aref v index) v)))

  (defun a6xx-plan (reg targets)
    "the value of register REG (its name as DEFA6XX gave it) whose effects put the state's places at TARGETS,
     ((place . value) ...): its fields' values tried in counting order, the first that gives every target"
    (let* ((s (or (find reg *a6xx-sems* :key #'second :test #'string=)
                  (error "no DEFA6XX describes the register ~A (those that do: ~{~A~^ ~})" reg
                         (mapcar #'second (reverse *a6xx-sems*)))))
           (fields (third s))
           (bits (reduce #'+ (mapcar #'third fields))))
      (when (> bits 16)
        (error "planning ~A means trying 2^~D values of its fields ~{~A~^ ~}: more than 2^16" reg bits
               (mapcar #'first fields)))
      (dotimes (k (ash 1 bits)
                  (error "no value of ~A's fields ~{~A~^ ~} gives ~{~S~^, ~}" reg (mapcar #'first fields) targets))
        (let ((value 0) (at 0) (gfx (make-gfx)))
          (dolist (f fields)
            (setq value (dpb (ldb (byte (third f) at) k) (byte (third f) (second f)) value))
            (incf at (third f)))
          (funcall (fourth s) gfx value)
          (when (every (lambda (tg) (eql (a6xx-state-value gfx (car tg)) (cdr tg))) targets)
            (return value)))))))
