;;;; state.lisp - the state of one USSE invocation (the SGX543's shader unit), in the normalized vocabulary.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The SGX543 of the PS Vita runs vertex and fragment programs on its
;;;; USSE (Universal Scalable Shader Engine): 64-bit instruction words, one
;;;; invocation (a vertex, a pixel) per instance. This file is one
;;;; invocation's state, what every semantics body sees as CPU. Register
;;;; banks are 32-bit words; a vector instruction addresses a 64-bit pair
;;;; of them (its register number doubled) and reads its components in a
;;;; type (F32: a word each; F16: two halves a word; U8, C10: four and three
;;;; a word), as ScarletNX's usse.c and Vita3K's usse_utilities.cpp hold
;;;; them [SCARLETNX] [VITA3K]:
;;;;
;;;;   temp   the temporaries (R)
;;;;   pa     the primary attributes: a vertex's attributes, a fragment's
;;;;          varyings and non-dependent texture reads, written before the
;;;;          program runs (gxp.lisp)
;;;;   sa     the secondary attributes: the uniforms, the literals, what the
;;;;          secondary program computes once per draw
;;;;   out    the outputs (O): a vertex's varyings, a fragment's colour
;;;;          (with NATIVECOLOR)
;;;;   fpi    the internal registers (FPINTERNAL, the GPIs): four of four
;;;;          32-bit words, which VMAD, VDP and VDUAL read and write
;;;;   pred   P0-P3, one bit each, a field of one register
;;;;   idx    the two index registers (not read by any instruction described yet)
;;;;   link   the return address a branch with save_link writes (*(unverified)*)
;;;;
;;;; A bank has +USSE-BANK-WORDS+ (256) words, as ScarletNX's translator has
;;;; (BANK_WORDS); a read or write past it is refused (:unsupported).
;;;;
;;;; The operand decode of the instruction being run (OPS, ops.lisp) is in
;;;; the state too: the repeat increments SMLSI and SMBO set last until the
;;;; next ones, and an instruction's operands are decoded into it before
;;;; its body reads them.

(in-package :isa.usse)

(defisa usse :width 64 :endian :little :state usse
  :doc "The SGX543's USSE (the PS Vita's GPU shaders), from ScarletNX's usse.decode and Sail")

(defconstant +usse-bank-words+ 256)

;;; the operand model's state (ops.lisp): slot 0 the destination, 1-3 the
;;; sources 0-2, 4-11 more (VDUAL's, VPCK's halves); each its bank, register
;;; number, type, swizzle (channel k in bits 4k..4k+3) and modifiers
(defstruct (usse-ops (:conc-name uo-))
  (bank (make-array 12 :element-type '(unsigned-byte 8) :initial-element 0)
   :type (simple-array (unsigned-byte 8) (12)))
  (num (make-array 12 :element-type '(unsigned-byte 16) :initial-element 0)
   :type (simple-array (unsigned-byte 16) (12)))
  (type (make-array 12 :element-type '(unsigned-byte 8) :initial-element 5)
   :type (simple-array (unsigned-byte 8) (12)))
  (swz (make-array 12 :element-type '(unsigned-byte 16) :initial-element #x3210)
   :type (simple-array (unsigned-byte 16) (12)))
  (flags (make-array 12 :element-type '(unsigned-byte 8) :initial-element 0)
   :type (simple-array (unsigned-byte 8) (12)))
  (mask 0 :type (unsigned-byte 8))      ; the components written
  (smask 0 :type (unsigned-byte 8))     ; the components the sources read
  (comp 0 :type (unsigned-byte 8))      ; the one component a scalar source reads (VCOMP)
  (sel (make-array 12 :element-type '(unsigned-byte 8) :initial-element 0) ; each slot's component (USSE-SRCN)
   :type (simple-array (unsigned-byte 8) (12)))
  (count 0 :type (unsigned-byte 8))     ; the repeats after the first
  (mode 4 :type (unsigned-byte 8))      ; the repeat mode (R_EXTERNAL ... R_SLMSI; 4 none)
  ;; SMLSI's and SMBO's increments: operand which (0 src0, 1 src1, 2 src2, 3 dest) at repeat i is
  ;; inc[17 which + i], times mult[which] for a register bank
  (mult (make-array 4 :element-type '(unsigned-byte 8) :initial-element 2)
   :type (simple-array (unsigned-byte 8) (4)))
  (inc (make-array 68 :element-type '(unsigned-byte 32) :initial-element 0)
   :type (simple-array (unsigned-byte 32) (68)))
  (secondary 0 :type (unsigned-byte 1)) ; the secondary program: every register bank is SA
  (why 0 :type (unsigned-byte 8)))      ; the first operand that could not be read or written (ops.lisp)

(defstruct (usse (:conc-name usse-))
  (temp (make-array 256 :element-type '(unsigned-byte 32) :initial-element 0)
   :type (simple-array (unsigned-byte 32) (256)))
  (pa (make-array 256 :element-type '(unsigned-byte 32) :initial-element 0)
   :type (simple-array (unsigned-byte 32) (256)))
  (sa (make-array 256 :element-type '(unsigned-byte 32) :initial-element 0)
   :type (simple-array (unsigned-byte 32) (256)))
  (out (make-array 256 :element-type '(unsigned-byte 32) :initial-element 0)
   :type (simple-array (unsigned-byte 32) (256)))
  (fpi (make-array 16 :element-type '(unsigned-byte 32) :initial-element 0)
   :type (simple-array (unsigned-byte 32) (16)))
  (pred 0 :type (unsigned-byte 4))
  (idx (make-array 2 :element-type '(unsigned-byte 32) :initial-element 0)
   :type (simple-array (unsigned-byte 32) (2)))
  (link 0 :type (unsigned-byte 32))
  (pc 0 :type (unsigned-byte 32))       ; in instructions
  (npc 0 :type (unsigned-byte 32))
  (exc 0 :type (unsigned-byte 8))
  (why 0 :type (unsigned-byte 8))       ; with :unsupported, what (ops.lisp's codes)
  (fragment 0 :type (unsigned-byte 1))
  (killed 0 :type (unsigned-byte 1))
  (depth 0 :type (unsigned-byte 32))    ; DEPTHF's value (f32 bits)
  (depth-written 0 :type (unsigned-byte 1))
  (done 0 :type (unsigned-byte 1))
  (steps 0 :type (unsigned-byte 32))
  ;; the SA registers that hold a dependent sampler: its texture's index + 1, 0 for none (gxp.lisp)
  (dependent (make-array 256 :element-type '(unsigned-byte 8) :initial-element 0)
   :type (simple-array (unsigned-byte 8) (256)))
  (ops (make-usse-ops) :type usse-ops))

(defconstant +exc-none+ 0)
(defconstant +exc-illegal+ 1)           ; no encoding matches (ILLEGAL22 ...), or a reserved field value
(defconstant +exc-unsupported+ 2)       ; an encoding whose meaning no source gives (USSE-WHY says which)

(defregs usse
  (temp :count 256 :width 32 :role :gpr :slot usse-temp :doc "the temporaries")
  (pa :count 256 :width 32 :slot usse-pa :doc "the primary attributes")
  (sa :count 256 :width 32 :slot usse-sa :doc "the secondary attributes")
  (out :count 256 :width 32 :slot usse-out :doc "the outputs")
  (fpi :count 16 :width 32 :slot usse-fpi :doc "the internal registers, four words each")
  (pred :width 4 :slot usse-pred :fields ((p 0 1 :count 4)) :doc "P0-P3")
  (idx :count 2 :width 32 :slot usse-idx :doc "the index registers")
  (link :width 32 :slot usse-link :doc "the link register (unverified)"))

(defexceptions usse :place (usse-exc cpu)
  :kinds ((:illegal +exc-illegal+) (:unsupported +exc-unsupported+)))

;; a branch's offset counts from the branch itself (ScarletNX usse.c: target = pc + offset), in instructions
(defcontrol usse :pc (usse-pc cpu) :npc (usse-npc cpu) :addr-width 32 :insn-bytes 1 :rel-base :pc)

;; the memory the programs, their GXP headers and VLDST read: the guest's (a Vita's programs in its own
;; memory) unless the SGX is the build's GPU host (the gpu-sgx switch): then the SGX's device memory, the
;; reference's own array (dev.lisp, the maintainer's answer B), through the bus SGX-DEV-READ8 ...
(defmacro usse-mem-bus () (if (macroexpand '(build-has :gpu-sgx)) ''sgx-dev nil))

(defmem usse :order :le :addr-width 32 :bus (usse-mem-bus))

;; an access of N bits at A in the USSE's memory, outside a semantics body (the GXP reader, the run)
(defmacro usse-mem (n a) `(with-isa (usse) (mem ,n ,a)))
(defmacro usse-set-mem (n a v) `(with-isa (usse) (set-mem ,n ,a ,v)))

(defun usse-reset (cpu fragment)
  "a fresh invocation: every register 0, no predicate set, the repeat increments reset"
  (declare (type usse cpu) (type (unsigned-byte 1) fragment))
  (dotimes (i 256)
    (setf (aref (usse-temp cpu) i) 0 (aref (usse-pa cpu) i) 0 (aref (usse-sa cpu) i) 0
          (aref (usse-out cpu) i) 0 (aref (usse-dependent cpu) i) 0))
  (dotimes (i 16) (setf (aref (usse-fpi cpu) i) 0))
  (setf (usse-pred cpu) 0 (usse-link cpu) 0 (usse-pc cpu) 0 (usse-npc cpu) 0 (usse-exc cpu) 0 (usse-why cpu) 0
        (usse-fragment cpu) fragment (usse-killed cpu) 0 (usse-depth cpu) 0 (usse-depth-written cpu) 0
        (usse-done cpu) 0 (usse-steps cpu) 0
        (aref (usse-idx cpu) 0) 0 (aref (usse-idx cpu) 1) 0)
  (usse-ops-reset-repeats (usse-ops cpu))
  (setf (uo-secondary (usse-ops cpu)) 0 (uo-why (usse-ops cpu)) 0)
  nil)
