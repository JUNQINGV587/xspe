;;;; state.lisp - one PICA200 shader unit: its uploaded program and uniforms, and one run's registers.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The PICA200 (the 3DS's GPU) runs its vertex shader, and its geometry
;;;; shader, on shader units: 32-bit instruction words over vec4 registers
;;;; of floats. The state of one unit is what every semantics body sees as
;;;; CPU, as ScarletNX holds it (src/3ds/gpu/pica.h, SnxCtrShaderSetup and
;;;; SnxCtrShaderUnit, its port of Azahar's shader_setup.h and
;;;; shader_unit.h) [SCARLETNX] [AZAHAR]:
;;;;
;;;;   code     the program memory: 4096 words (the vertex units take 512
;;;;            of them, the command processor's upload says how many)
;;;;   opdesc   the operand descriptors ("swizzle patterns"): the
;;;;            destination mask and, for each source, its swizzle and
;;;;            its negation (ops.lisp)
;;;;   unif     96 float uniforms (c0-c95), vec4s of f32 bits
;;;;   bools    16 bool uniforms (b0-b15), a bit each
;;;;   ints     4 int uniforms (i0-i3), byte k of word i is component k:
;;;;            x the loop count less one, y aL's start, z its increment
;;;;   input    16 input registers (v0-v15): a vertex's attributes
;;;;   temp     16 temporaries (r0-r15)
;;;;   out      16 output registers (o0-o15), in two banks: a geometry
;;;;            shader's EMIT gives one and goes on in the other
;;;;   addr     a0.x, a0.y and aL, signed integers
;;;;   cc       the conditional codes x (bit 0) and y (bit 1)
;;;;
;;;; A register is four u32 words, component x first (src/core/shade.lisp's
;;;; layout); as a value it is core's VEC4 (x in lane 0).
;;;;
;;;; The flow control has three stacks with the sizes of Azahar's
;;;; interpreter: IF (8), CALL (4) and LOOP (4) [AZAHAR] *(unverified on
;;;; hardware)*. A push onto a full stack drops its oldest entry (Azahar
;;;; keeps them in a boost::circular_buffer).
;;;;
;;;; The values are f32: Azahar computes with host floats and ScarletNX
;;;; does the same (pica.h). The hardware computes with float24 (1 sign
;;;; bit, 7 exponent bits, 16 mantissa bits) [3DBREW] *(unverified)*; its
;;;; inputs are converted from float24 (float.lisp), and PICA's multiply
;;;; rule (0 * inf = 0, float.lisp) is applied, but no result is rounded to
;;;; float24. The maintainer can change that choice: README.md.

(in-package :isa.pica)

(defisa pica :width 32 :endian :little :state pica
  :doc "The PICA200's shader units (the 3DS's vertex and geometry shaders), from ScarletNX's pica.decode")

(defconstant +pica-code-words+ 4096)
(defconstant +pica-opdescs+ 128)        ; a 7-bit descriptor field (5 bits in MAD) *(unverified: the count)*
(defconstant +pica-uniforms+ 96)

(defstruct (pica (:conc-name pica-))
  ;; the uploaded state (the command processor writes it: cmd.lisp)
  (code (make-array 4096 :element-type '(unsigned-byte 32) :initial-element 0)
   :type (simple-array (unsigned-byte 32) (4096)))
  (opdesc (make-array 128 :element-type '(unsigned-byte 32) :initial-element 0)
   :type (simple-array (unsigned-byte 32) (128)))
  (unif (make-array 384 :element-type '(unsigned-byte 32) :initial-element 0)
   :type (simple-array (unsigned-byte 32) (384)))
  (bools 0 :type (unsigned-byte 16))
  (ints (make-array 4 :element-type '(unsigned-byte 32) :initial-element 0)
   :type (simple-array (unsigned-byte 32) (4)))
  ;; the registers of a run
  (input (make-array 64 :element-type '(unsigned-byte 32) :initial-element 0)
   :type (simple-array (unsigned-byte 32) (64)))
  (temp (make-array 64 :element-type '(unsigned-byte 32) :initial-element 0)
   :type (simple-array (unsigned-byte 32) (64)))
  (out (make-array 128 :element-type '(unsigned-byte 32) :initial-element 0)
   :type (simple-array (unsigned-byte 32) (128)))
  (bank 0 :type (unsigned-byte 1))
  (addr (make-array 3 :element-type '(unsigned-byte 32) :initial-element 0)
   :type (simple-array (unsigned-byte 32) (3)))
  (cc 0 :type (unsigned-byte 2))
  ;; control
  (pc 0 :type (unsigned-byte 32))       ; in words
  (npc 0 :type (unsigned-byte 32))
  (brk 0 :type (unsigned-byte 1))       ; BREAK or a taken BREAKC in this step
  (if-else (make-array 8 :element-type '(unsigned-byte 32) :initial-element 0)
   :type (simple-array (unsigned-byte 32) (8)))
  (if-end (make-array 8 :element-type '(unsigned-byte 32) :initial-element 0)
   :type (simple-array (unsigned-byte 32) (8)))
  (ifs 0 :type (unsigned-byte 8))
  (call-end (make-array 4 :element-type '(unsigned-byte 32) :initial-element 0)
   :type (simple-array (unsigned-byte 32) (4)))
  (call-ret (make-array 4 :element-type '(unsigned-byte 32) :initial-element 0)
   :type (simple-array (unsigned-byte 32) (4)))
  (calls 0 :type (unsigned-byte 8))
  (loop-entry (make-array 4 :element-type '(unsigned-byte 32) :initial-element 0)
   :type (simple-array (unsigned-byte 32) (4)))
  (loop-end (make-array 4 :element-type '(unsigned-byte 32) :initial-element 0)
   :type (simple-array (unsigned-byte 32) (4)))
  (loop-down (make-array 4 :element-type '(unsigned-byte 8) :initial-element 0)
   :type (simple-array (unsigned-byte 8) (4)))
  (loop-inc (make-array 4 :element-type '(unsigned-byte 8) :initial-element 0)
   :type (simple-array (unsigned-byte 8) (4)))
  (loop-prev (make-array 4 :element-type '(unsigned-byte 8) :initial-element 0)
   :type (simple-array (unsigned-byte 8) (4)))
  (loops 0 :type (unsigned-byte 8))
  (exc 0 :type (unsigned-byte 8))
  (why 0 :type (unsigned-byte 8))       ; with :unsupported, which instruction (+why-...+)
  (done 0 :type (unsigned-byte 1))      ; END ran
  (steps 0 :type (unsigned-byte 32))
  (unknown 0 :type (unsigned-byte 32))  ; words that matched no encoding (each did nothing)
  ;; the geometry shader's emitter (EMIT, SETEMIT); GEOMETRY 0: a vertex shader, where both do nothing
  (geometry 0 :type (unsigned-byte 1))
  (emit-vertex 0 :type (unsigned-byte 2))
  (emit-prim 0 :type (unsigned-byte 1))
  (emit-winding 0 :type (unsigned-byte 1))
  (emits 0 :type (unsigned-byte 32)))

(defconstant +exc-none+ 0)
(defconstant +exc-illegal+ 1)           ; not raised: a word no encoding matches does nothing (exec.lisp)
(defconstant +exc-unsupported+ 2)       ; an instruction whose meaning no source gives (PICA-WHY says which)

(defconstant +why-none+ 0)
(defconstant +why-dst+ 1)               ; DST, DSTI: Azahar and ScarletNX do not implement them
(defconstant +why-litp+ 2)              ; LITP: the same

(defregs pica
  (input :count 64 :width 32 :slot pica-input :doc "the input registers v0-v15, four words each")
  (temp :count 64 :width 32 :role :gpr :slot pica-temp :doc "the temporaries r0-r15, four words each")
  (out :count 128 :width 32 :slot pica-out :doc "the output registers o0-o15 of the two banks")
  (unif :count 384 :width 32 :slot pica-unif :doc "the float uniforms c0-c95")
  (addr :count 3 :width 32 :slot pica-addr :doc "a0.x, a0.y, aL")
  (cc :width 2 :slot pica-cc :fields ((c 0 1 :count 2)) :doc "the conditional codes x and y"))

(defexceptions pica :place (pica-exc cpu)
  :kinds ((:illegal +exc-illegal+) (:unsupported +exc-unsupported+)))

;; a target is a word index in the program memory
(defcontrol pica :pc (pica-pc cpu) :npc (pica-npc cpu) :addr-width 32 :insn-bytes 1 :rel-base :pc)

(defmem pica :order :le :addr-width 32)

;;; ---- registers as vec4s -----------------------------------------------------------------------------

(defmacro define-pica-bank (name slot)
  (let ((get (intern (format nil "PICA-~A-REF" name) :isa.pica))
        (set (intern (format nil "PICA-SET-~A" name) :isa.pica)))
    `(progn
       (defun ,get (cpu i)
         ,(format nil "~(~A~) register I as a vec4" name)
         (declare (type pica cpu) (type u32 i))
         (let ((a (,slot cpu)) (b (* 4 i)))
           (vec4-bits (aref a b) (aref a (+ b 1)) (aref a (+ b 2)) (aref a (+ b 3)))))
       (defun ,set (cpu i v)
         ,(format nil "~(~A~) register I := V" name)
         (declare (type pica cpu) (type u32 i) (type vec4 v))
         (let ((a (,slot cpu)) (b (* 4 i)))
           (setf (aref a b) (lane 32 v 0) (aref a (+ b 1)) (lane 32 v 1)
                 (aref a (+ b 2)) (lane 32 v 2) (aref a (+ b 3)) (lane 32 v 3)))
         nil))))

(define-pica-bank input pica-input)
(define-pica-bank temp pica-temp)
(define-pica-bank unif pica-unif)

(defun pica-out-ref (cpu i)
  "output register I of the bank in use, as a vec4"
  (declare (type pica cpu) (type u32 i))
  (let ((a (pica-out cpu)) (b (+ (* 64 (pica-bank cpu)) (* 4 i))))
    (vec4-bits (aref a b) (aref a (+ b 1)) (aref a (+ b 2)) (aref a (+ b 3)))))

(defun pica-set-out (cpu i v)
  "output register I of the bank in use := V"
  (declare (type pica cpu) (type u32 i) (type vec4 v))
  (let ((a (pica-out cpu)) (b (+ (* 64 (pica-bank cpu)) (* 4 i))))
    (setf (aref a b) (lane 32 v 0) (aref a (+ b 1)) (lane 32 v 1)
          (aref a (+ b 2)) (lane 32 v 2) (aref a (+ b 3)) (lane 32 v 3)))
  nil)

(defun pica-int-ref (cpu i k)
  "component K (0 x, 1 y, 2 z, 3 w) of int uniform I, an unsigned byte"
  (declare (type pica cpu) (type (unsigned-byte 2) i k))
  (ldb (byte 8 (* 8 k)) (aref (pica-ints cpu) i)))

(defun pica-reset-registers (cpu)
  "a fresh run's control state: no scope open, the pc 0, END not run, the counters 0. The registers and the
   uniforms stay: a batch keeps one unit for all its vertices, so temporaries carry over between them, as on
   Azahar's software path [SCARLETNX]"
  (declare (type pica cpu))
  (setf (pica-pc cpu) 0 (pica-npc cpu) 0 (pica-brk cpu) 0 (pica-ifs cpu) 0 (pica-calls cpu) 0 (pica-loops cpu) 0
        (pica-exc cpu) 0 (pica-why cpu) 0 (pica-done cpu) 0 (pica-steps cpu) 0)
  nil)

(defun pica-reset (cpu)
  "a fresh unit: every register, uniform and program word 0"
  (declare (type pica cpu))
  (dotimes (i 4096) (setf (aref (pica-code cpu) i) 0))
  (dotimes (i 128) (setf (aref (pica-opdesc cpu) i) 0 (aref (pica-out cpu) i) 0))
  (dotimes (i 384) (setf (aref (pica-unif cpu) i) 0))
  (dotimes (i 64) (setf (aref (pica-input cpu) i) 0 (aref (pica-temp cpu) i) 0))
  (dotimes (i 4) (setf (aref (pica-ints cpu) i) 0))
  (dotimes (i 3) (setf (aref (pica-addr cpu) i) 0))
  (setf (pica-bools cpu) 0 (pica-bank cpu) 0 (pica-cc cpu) 0 (pica-unknown cpu) 0 (pica-geometry cpu) 0
        (pica-emit-vertex cpu) 0 (pica-emit-prim cpu) 0 (pica-emit-winding cpu) 0 (pica-emits cpu) 0)
  (pica-reset-registers cpu))
