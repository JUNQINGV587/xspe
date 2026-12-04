;;;; ops.lisp - the PICA200 shader's operands: registers, operand descriptors, swizzles, the address registers.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;;   (defpica add "000000 dest:5 addr:2 src1:7 src2:5 desc:7" (:doc "...")
;;;;     (pica-write dest (fmap (a b) (fadd :f32 :rne a b) (pica-src 1 src1 addr) (pica-src 2 src2 0))))
;;;;
;;;; An encoding is the 32-bit word MSB first, as ScarletNX's pica.decode
;;;; gives it (nihstro's shader_bytecode.h formats) [SCARLETNX] [NIHSTRO].
;;;; The fields of a body are the word's; its forms:
;;;;
;;;;   (pica-src n reg addr)  source N (1-3) of the operand descriptor DESC:
;;;;                          register REG, a uniform offset by address
;;;;                          register ADDR (0 none, 1 a0.x, 2 a0.y, 3 aL),
;;;;                          swizzled, negated
;;;;   (pica-write dest v)    the vec4 V into the components of register
;;;;                          DEST that DESC's mask enables
;;;;
;;;; A source register (SourceRegister) is 0x00-0x0F an input, 0x10-0x1F a
;;;; temporary, 0x20-0x7F a float uniform; a 5-bit source field reaches the
;;;; inputs and temporaries only. A uniform through an address register:
;;;; an offset outside -128..127 counts as 0, the index wraps at 128, and an
;;;; index past the 96 uniforms reads (1, 1, 1, 1) [SCARLETNX] (shader.c
;;;; source(), Azahar's get_offset_register) *(unverified on hardware)*.
;;;; A destination (DestRegister) is 0x00-0x0F an output, 0x10-0x1F a
;;;; temporary.
;;;;
;;;; An operand descriptor (a "swizzle pattern", 32 bits) [NIHSTRO]: the
;;;; destination mask at bits 0-3 (bit 3 x, bit 0 w); for source n = 1, 2, 3
;;;; its negation at bit 4, 13, 22 and its four selectors at bits 5, 14, 23
;;;; (eight bits: x's selector the highest two, w's the lowest two).

(in-package :isa.pica)

(defmacro defpica (name encoding &rest options-and-body)
  `(definsn pica ,name ,encoding ,@options-and-body))

(defun pica-pattern-sel (pattern n)
  "core's swizzle selector (component k from bits 2k) of source N (1-3) of the operand descriptor PATTERN"
  (declare (type u32 pattern) (type (unsigned-byte 2) n))
  (let ((base (case n (1 5) (2 14) (otherwise 23))))
    (logior (ldb (byte 2 (+ base 6)) pattern) (ash (ldb (byte 2 (+ base 4)) pattern) 2)
            (ash (ldb (byte 2 (+ base 2)) pattern) 4) (ash (ldb (byte 2 base) pattern) 6))))

(defun pica-pattern-neg (pattern n)
  "1 when source N (1-3) of PATTERN is negated"
  (declare (type u32 pattern) (type (unsigned-byte 2) n))
  (ldb (byte 1 (case n (1 4) (2 13) (otherwise 22))) pattern))

(defun pica-pattern-mask (pattern)
  "the destination mask of PATTERN as core's mask: bit k = component k (x is the pattern's bit 3)"
  (declare (type u32 pattern))
  (logior (ldb (byte 1 3) pattern) (ash (ldb (byte 1 2) pattern) 1) (ash (ldb (byte 1 1) pattern) 2)
          (ash (ldb (byte 1 0) pattern) 3)))

(defvec pica-operand-value ((raw vec4) (sel (unsigned-byte 8)) (neg (unsigned-byte 1)))
  "a source's register RAW swizzled by SEL, negated (NEG)"
  (fmap (x) (if (= neg 1) (fneg :f32 x) x) (vec4-swizzle raw sel)))

(defun pica-register (cpu reg addr)
  "the value of source register REG (7 bits), a uniform offset by address register ADDR (0 none)"
  (declare (type pica cpu) (type (unsigned-byte 7) reg) (type (unsigned-byte 2) addr))
  (cond ((< reg #x10) (pica-input-ref cpu reg))
        ((< reg #x20) (pica-temp-ref cpu (- reg #x10)))
        ((= addr 0) (pica-unif-ref cpu (- reg #x20)))
        (t (let* ((o (sext 32 (aref (pica-addr cpu) (- addr 1))))
                  (offset (if (or (< o -128) (> o 127)) 0 o))
                  (index (ldb (byte 7 0) (+ (- reg #x20) offset))))
             (declare (type (signed-byte 32) o offset))
             (if (>= index +pica-uniforms+)
                 (vec4-splat (fconst :f32 1.0))
                 (pica-unif-ref cpu index))))))

(defun pica-source (cpu reg addr desc n)
  "source N (1-3) of operand descriptor DESC: register REG through address register ADDR, swizzled, negated"
  (declare (type pica cpu) (type (unsigned-byte 7) reg desc) (type (unsigned-byte 2) addr n))
  (let ((pattern (aref (pica-opdesc cpu) desc)))
    (pica-operand-value (pica-register cpu reg addr) (pica-pattern-sel pattern n) (pica-pattern-neg pattern n))))

(defun pica-store (cpu dest desc v)
  "the components of V that DESC's mask enables into destination register DEST"
  (declare (type pica cpu) (type (unsigned-byte 5) dest) (type (unsigned-byte 7) desc) (type vec4 v))
  (let ((mask (pica-pattern-mask (aref (pica-opdesc cpu) desc))))
    (if (< dest #x10)
        (pica-set-out cpu dest (vec4-merge (pica-out-ref cpu dest) v mask))
        (pica-set-temp cpu (- dest #x10) (vec4-merge (pica-temp-ref cpu (- dest #x10)) v mask))))
  nil)

(defmacro pica-src (n reg addr) `(pica-source cpu ,reg ,addr desc ,n))
(defmacro pica-write (dest v) `(pica-store cpu ,dest desc ,v))
;; a source's x in every component (RCP, RSQ, EX2, LG2: a scalar result written to each enabled component)
(defmacro pica-srcx (n reg addr) `(vec4-swizzle (pica-src ,n ,reg ,addr) 0))

;;; ---- conditions ----------------------------------------------------------------------------------

(defun pica-condition (cpu refx refy cond)
  "format 2's condition: the conditional codes against REFX and REFY; COND 0 either, 1 both, 2 x only, 3 y only"
  (declare (type pica cpu) (type (unsigned-byte 1) refx refy) (type (unsigned-byte 2) cond))
  (let ((x (if (= (ldb (byte 1 0) (pica-cc cpu)) refx) 1 0))
        (y (if (= (ldb (byte 1 1) (pica-cc cpu)) refy) 1 0)))
    (case cond (0 (logior x y)) (1 (logand x y)) (2 x) (otherwise y))))

(defun pica-bool (cpu id)
  "bool uniform ID"
  (declare (type pica cpu) (type (unsigned-byte 4) id))
  (ldb (byte 1 id) (pica-bools cpu)))

(defun pica-compare (op a b old)
  "CMP's comparison OP (0 ==, 1 !=, 2 <, 3 <=, 4 >, 5 >=) of the floats A and B; 6 and 7 keep OLD [SCARLETNX].
   != is true on a NaN (C's), the others false"
  (declare (type (unsigned-byte 3) op) (type u32 a b) (type (unsigned-byte 1) old))
  (case op
    (0 (feq :f32 a b))
    (1 (- 1 (feq :f32 a b)))
    (2 (flt :f32 a b))
    (3 (fle :f32 a b))
    (4 (flt :f32 b a))
    (5 (fle :f32 b a))
    (otherwise old)))
