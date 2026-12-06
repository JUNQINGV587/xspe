;;;; defusse.lisp - DEFUSSE, an instruction's encoding and semantics, and the forms every body shares.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;;   (defusse vmad2 "00000 dat-fmt:1 pred:2 ..." (:doc "...")
;;;;     (ops-vmad2 (usse-ops cpu) insn)
;;;;     (usse-vec-write (fmap (a b c) (fadd :f32 :rne (fmul :f32 :rne a b) c)
;;;;                           (usse-src 1) (usse-src 2) (usse-src 3))))
;;;;
;;;; An encoding is the 64-bit word MSB first, as ScarletNX's usse.decode
;;;; gives it (Vita3K's patterns, usse_translator_entry.cpp) [SCARLETNX]
;;;; [VITA3K]; where one pattern holds operations that the hardware selects
;;;; by a field (NMAD's ALU operation, VCOMP's, VBW's), each value is an
;;;; encoding of its own, so that each body is one operation. A body has two
;;;; parts: the operands decoded into the slots of USSE-OPS by an OPS-<name>
;;;; function of the word (ScarletNX's Sail, the decode half of each
;;;; execute_ function), then what it computes, in the core vocabulary and
;;;; these forms:
;;;;
;;;;   (usse-src k)       slot K (1-3: sources 0-2) as a vec4: the components the source mask
;;;;                      enables, at this repeat's offset
;;;;   (usse-srcc k)      slot K's one component COMP (VCOMP's) in every lane
;;;;   (usse-srcn k)      slot K's component SEL[k] in every lane (the integer multiply-adds')
;;;;   (usse-vec-write v) the vec4 V into the destination (slot 0), its float components, the
;;;;                      write mask's, once per repeat (V is computed again each repeat)
;;;;   (usse-int-write v) the same for an integer destination
;;;;   (usse-any-write v) the same for a move, float or integer as the destination's type
;;;;   (usse-pred-write n c v)  lane C of V (a test's 0 or 1 lanes) into predicate register N
;;;;
;;;; The guard predicate is the step's (exec.lisp, USSE-PREDICATE), not the body's.

(in-package :isa.usse)

(defmacro defusse (name encoding &rest options-and-body)
  `(definsn usse ,name ,encoding ,@options-and-body))

;; a field of the word: LO its lowest bit (the Sail's Field and Bit)
(defmacro fld (lo n) `(ldb (byte ,n ,lo) insn))
(defmacro bit1 (lo) `(ldb (byte 1 ,lo) insn))

(defun usse-ops-begin (o mask)
  "an instruction's operands start: the write and source masks MASK, no repeat, the multipliers 2"
  (declare (type usse-ops o) (type (unsigned-byte 8) mask))
  (setf (uo-mask o) mask (uo-smask o) mask (uo-count o) 0 (uo-mode o) +r-none+ (uo-comp o) 0)
  (dotimes (k 12) (setf (aref (uo-sel o) k) 0))
  (usse-set-mult o 2 2 2 2)
  nil)

(defmacro set-type (o k type) `(setf (aref (uo-type ,o) ,k) ,type))
(defmacro set-flags (o k flags) `(setf (aref (uo-flags ,o) ,k) ,flags))
(defmacro add-flags (o k flags) `(setf (aref (uo-flags ,o) ,k) (logior (aref (uo-flags ,o) ,k) ,flags)))
(defmacro set-swz (o k swz) `(setf (aref (uo-swz ,o) ,k) ,swz))

;; the repeat offset of slot K at repeat %R (which: 0 src0, 1 src1, 2 src2, 3 dest)
(defmacro rep-of (k)
  `(usse-rep (usse-ops cpu) ,k %r ,(if (= k 0) 3 (- k 1)) (uo-mode (usse-ops cpu))))

(defmacro usse-src (k)
  `(usse-load cpu ,k (uo-smask (usse-ops cpu)) (rep-of ,k)))

(defmacro usse-srcc (k)
  (let ((c (gensym "C")))
    `(let ((,c (ldb (byte 2 0) (uo-comp (usse-ops cpu)))))
       (vec4-splat (lane 32 (usse-load cpu ,k (ash 1 ,c) (rep-of ,k)) ,c)))))

;; slot K's component (uo-sel k) in every lane (the integer multiply-adds' halves and bytes)
(defmacro usse-srcn (k)
  (let ((c (gensym "C")))
    `(let ((,c (ldb (byte 2 0) (aref (uo-sel (usse-ops cpu)) ,k))))
       (vec4-splat (lane 32 (usse-load cpu ,k (ash 1 ,c) (rep-of ,k)) ,c)))))

(defmacro usse-write-repeats (v float)
  `(dotimes (%r (+ 1 (uo-count (usse-ops cpu))))
     (when (= (usse-exc cpu) 0)
       (usse-store cpu 0 ,v (uo-mask (usse-ops cpu)) (rep-of 0) ,float))))

(defmacro usse-vec-write (v) `(usse-write-repeats ,v 1))
(defmacro usse-int-write (v) `(usse-write-repeats ,v 0))
;; a move: the destination's type says float or integer
(defmacro usse-any-write (v)
  `(usse-write-repeats ,v (if (usse-float-type-p (aref (uo-type (usse-ops cpu)) 0)) 1 0)))

;; a test's lanes (0 or 1 each): lane C of V into predicate register N (VTST), once
(defmacro usse-pred-write (n c v)
  `(let ((%r 0))
     (let ((%v ,v))
       (when (= (usse-exc cpu) 0)
         (set-reg-field pred (p ,n) (logand (lane 32 %v (logand ,c 3)) 1))))))

;; hooks a harness defines again: a texture read and a derivative (here 0: one invocation has no
;; neighbours and no texture)
(declaim (notinline usse-sample usse-derivative))

(defun usse-sample (cpu unit dim coords lod-kind lod dx dy)
  "texture UNIT (a shade-dim DIM) read at COORDS (a vec4) with LOD-KIND (shade-lod), LOD (f32 bits) or the
   gradients DX DY -> a vec4 of floats. Here: 0"
  (declare (type usse cpu) (type (unsigned-byte 8) unit dim lod-kind) (type (unsigned-byte 128) coords dx dy)
           (type (unsigned-byte 32) lod) (ignorable cpu unit dim coords lod-kind lod dx dy))
  0)

(defun usse-derivative (cpu v axis)
  "the screen-space derivative of the vec4 V along AXIS (0 x, 1 y). Here 0"
  (declare (type usse cpu) (type (unsigned-byte 128) v) (type (unsigned-byte 1) axis) (ignorable cpu v axis))
  0)
