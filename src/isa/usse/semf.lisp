;;;; semf.lisp - the USSE's vector float instructions: VMAD, VMAD2, V32NMAD, V16NMAD, VDP, VCOMP, VDUAL.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; From ScarletNX's usse_float.sail (execute_VMAD2 ... execute_VDUAL), the
;;;; Vita3K alu.cpp port [SCARLETNX] [VITA3K]. The operand decode of each is
;;;; its OPS- function; the body is the arithmetic on the IEEE primitives.
;;;;
;;;; Choices (*(unverified)* on hardware, the maintainer's to confirm):
;;;;  - a multiply-add rounds twice (FMUL then FADD), as GLSL's Fma is allowed
;;;;    to and as the RSX's MAD is written; ScarletNX's Sail writes FFma, and
;;;;    its SPIR-V is GLSL Fma, which Vulkan lets round either way.
;;;;  - MIN and MAX are "b < a ? b : a" and "a < b ? b : a" (GLSL FMin and
;;;;    FMax but defined on a NaN: the first operand).
;;;;  - a dot product sums in order x y z w, each step rounded.
;;;;  - VCOMP's and VDUAL's EXP of a NaN is 1.0 (ScarletNX: "as a game needs").

(in-package :isa.usse)

;;; ---- VMAD2 ----------------------------------------------------------------------------------------

(defun vmad2-swizzle (which s)
  "VMAD2's swizzles of src0, src1, src2 (Vmad2Swizzle)"
  (declare (type (unsigned-byte 2) which) (type (unsigned-byte 3) s))
  (cond ((<= s 3) (* s #x1111))
        ((= s 4) +swz-xyzw+)
        ((= which 0) (case s (5 (swz 1 2 0 3)) (6 (swz 0 1 3 3)) (otherwise (swz 2 3 0 1))))
        ((= which 1) (case s (5 (swz 0 1 1 2)) (6 (swz 1 1 3 3)) (otherwise (swz 3 1 2 3))))
        (t (case s (5 (swz 0 2 3 3)) (6 (swz 0 0 1 2)) (otherwise (swz 0 1 2 2))))))

(defun ops-vmad2 (o insn)
  (declare (type usse-ops o) (type (unsigned-byte 64) insn))
  (let* ((f16 (bit1 58)) (type (if (= f16 1) +t-f16+ +t-f32+)))
    (usse-dest o 0 (fld 22 6) (fld 32 2) 0 1 7)
    (usse-src0 o 1 (fld 12 6) (bit1 34) 0 1 7)
    (usse-src12 o 2 (fld 6 6) (fld 30 2) (bit1 49) 1 7)
    (usse-src12 o 3 (fld 0 6) (fld 28 2) (bit1 48) 1 7)
    (usse-ops-begin o (usse-write-mask (aref (uo-bank o) 0) (fld 39 4) f16))
    (dotimes (k 4) (set-type o k type))
    (set-swz o 1 (vmad2-swizzle 0 (+ (fld 18 2) (* 4 (bit1 53)))))
    (set-swz o 2 (vmad2-swizzle 1 (+ (fld 20 2) (* 4 (bit1 44)))))
    (set-swz o 3 (vmad2-swizzle 2 (fld 45 3)))
    (when (= (bit1 50) 1) (add-flags o 1 +f-abs+))
    (set-flags o 2 (usse-modifier (fld 37 2)))
    (set-flags o 3 (usse-modifier (fld 35 2))))
  nil)

(defusse vmad2 "00000 dat-fmt:1 pred:2 skipinv:1 . src0-swiz2:1 syncstart:1 . src0-abs:1 src1-ext:1 src2-ext:1 src2-swiz:3 src1-swiz2:1 nosched:1 mask:4 src1-mod:2 src2-mod:2 src0-bank:1 dest-bank:2 src1-bank:2 src2-bank:2 dest-n:6 src1-swiz01:2 src0-swiz01:2 src0-n:6 src1-n:6 src2-n:6"
  (:doc "src0 * src1 + src2 of the components the mask enables")
  (ops-vmad2 (usse-ops cpu) insn)
  (usse-vec-write (fmap (a b c) (fadd :f32 :rne (fmul :f32 :rne a b) c) (usse-src 1) (usse-src 2) (usse-src 3))))

;;; ---- VMAD: GPI0 * src1 + GPI1, repeated ------------------------------------------------------------

(defun ops-vmad (o insn)
  (declare (type usse-ops o) (type (unsigned-byte 64) insn))
  (let ((type (if (= (bit1 52) 1) 2 1)))
    (usse-src12 o 2 (fld 0 6) (fld 30 2) (bit1 49) 1 7)
    (usse-dest o 0 (fld 22 6) (fld 32 2) (bit1 51) 1 7)
    (usse-internal o 1 (fld 28 2) +f-gpi+ +t-f32+)
    (usse-internal o 3 (fld 12 2) +f-gpi+ +t-f32+)
    (usse-ops-begin o (fld 39 4))
    (set-swz o 2 (usse-vec34-swizzle (fld 6 4) (bit1 10) type))
    (set-swz o 1 (usse-vec34-swizzle (fld 18 4) (bit1 34) type))
    (set-swz o 3 (usse-vec34-swizzle (fld 14 4) (bit1 54) type))
    (add-flags o 2 (logior (* +f-abs+ (bit1 37)) (* +f-neg+ (bit1 38))))
    (add-flags o 1 (logior (* +f-abs+ (bit1 46)) (* +f-neg+ (bit1 11))))
    (add-flags o 3 (logior (* +f-abs+ (bit1 35)) (* +f-neg+ (bit1 36))))
    (usse-set-mult o 2 2 2 4)
    (setf (uo-mode o) (fld 47 2) (uo-count o) (fld 44 2)))
  nil)

(defusse vmad "00011 pred:3 skipinv:1 gpi1-swiz-ext:1 1 opcode2:1 dest-ext:1 end:1 src1-ext:1 repeat-mode:2 gpi0-abs:1 repeat-count:2 nosched:1 mask:4 src1-neg:1 src1-abs:1 gpi1-neg:1 gpi1-abs:1 gpi0-swiz-ext:1 dest-bank:2 src1-bank:2 gpi0-n:2 dest-n:6 gpi0-swiz:4 gpi1-swiz:4 gpi1-n:2 gpi0-neg:1 src1-swiz-ext:1 src1-swiz:4 src1-n:6"
  (:doc "GPI0 * src1 + GPI1, of three components (four with vec4), repeated")
  (ops-vmad (usse-ops cpu) insn)
  (usse-vec-write (fmap (a b c) (fadd :f32 :rne (fmul :f32 :rne a b) c) (usse-src 1) (usse-src 2) (usse-src 3))))

;;; ---- V32NMAD, V16NMAD: one ALU operation of src1 and src2 ---------------------------------------------

(defun ops-nmad (o insn type)
  (declare (type usse-ops o) (type (unsigned-byte 64) insn) (type (unsigned-byte 8) type))
  (usse-dest o 0 (fld 22 6) (fld 32 2) (bit1 51) 1 7)
  (usse-src12 o 2 (fld 6 6) (fld 30 2) (bit1 49) 1 7)
  (usse-src12 o 3 (fld 0 6) (fld 28 2) (bit1 48) 1 7)
  (usse-ops-begin o (fld 39 4))
  (when (= (fld 12 3) 7) (setf (uo-smask o) 15))
  (set-flags o 2 (usse-modifier (fld 37 2)))
  (when (= (bit1 36) 1) (set-flags o 3 +f-abs+))
  (dotimes (k 4) (set-type o k type))
  (set-swz o 2 (usse-swizzle4 (logior (ash (fld 53 2) 10) (ash (bit1 50) 9) (ash (fld 34 2) 7) (fld 15 7))))
  (set-swz o 3 (usse-vec34-swizzle (fld 44 4) 0 2))
  nil)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun nmad-encoding (opcode alu)
    (format nil "~5,'0B pred:3 skipinv:1 swz-a:2 syncstart:1 dest-ext:1 swz-b:1 src1-ext:1 src2-ext:1 src2-swiz:4 nosched:1 mask:4 src1-mod:2 src2-mod:1 swz-c:2 dest-bank:2 src1-bank:2 src2-bank:2 dest-n:6 swz-d:7 ~3,'0B src1-n:6 src2-n:6"
            opcode alu)))

;; (defnmad name alu doc lane-body): V32NMAD and V16NMAD of one ALU operation, its lane body of a b
(defmacro defnmad (name alu doc body)
  (let ((n32 (intern (format nil "V32NMAD-~A" name))) (n16 (intern (format nil "V16NMAD-~A" name))))
    `(progn
       (defusse ,n32 ,(nmad-encoding 1 alu) (:doc ,doc)
         (ops-nmad (usse-ops cpu) insn +t-f32+)
         (usse-vec-write ,body))
       (defusse ,n16 ,(nmad-encoding 2 alu) (:doc ,doc)
         (ops-nmad (usse-ops cpu) insn +t-f16+)
         (usse-vec-write ,body)))))

(defnmad mul 0 "src1 * src2" (fmap (a b) (fmul :f32 :rne a b) (usse-src 2) (usse-src 3)))
(defnmad add 1 "src1 + src2" (fmap (a b) (fadd :f32 :rne a b) (usse-src 2) (usse-src 3)))
(defnmad frc 2 "src1 - floor(src2)" (fmap (a b) (fsub :f32 :rne a (fround-int :f32 :rdn b)) (usse-src 2) (usse-src 3)))
(defnmad dsx 3 "the derivative of src1 along x" (usse-derivative cpu (usse-src 2) 0))
(defnmad dsy 4 "the derivative of src1 along y" (usse-derivative cpu (usse-src 2) 1))
(defnmad min 5 "src2 if src2 < src1, else src1" (fmap (a b) (if (= (flt :f32 b a) 1) b a) (usse-src 2) (usse-src 3)))
(defnmad max 6 "src2 if src1 < src2, else src1" (fmap (a b) (if (= (flt :f32 a b) 1) b a) (usse-src 2) (usse-src 3)))
(defnmad dot 7 "the four-component dot product of src1 and src2, in each component the mask enables"
  (vec4-splat (vec4-dot 4 (usse-src 2) (usse-src 3))))

;;; ---- VDP: src1 . GPI0 into one component, which turns each repeat -------------------------------------

(defun ops-vdp (o insn)
  (declare (type usse-ops o) (type (unsigned-byte 64) insn))
  (let ((type (if (= (bit1 52) 1) 2 1)))
    (usse-src12 o 2 (fld 0 6) (fld 30 2) (bit1 49) 1 7)
    (usse-dest o 0 (fld 22 6) (fld 32 2) (bit1 51) 1 7)
    (usse-internal o 3 (fld 28 2) +f-gpi+ +t-f32+)
    (usse-ops-begin o (fld 39 4))
    (setf (uo-smask o) (if (= (bit1 52) 1) 15 7) (uo-mode o) (fld 47 2) (uo-count o) (fld 44 2))
    (set-swz o 3 (usse-vec34-swizzle (fld 18 4) 0 type))
    (set-swz o 2 (logior (fld 6 3) (ash (fld 9 3) 4) (ash (fld 12 3) 8) (ash (fld 15 3) 12)))
    (add-flags o 2 (logior (* +f-neg+ (bit1 38)) (* +f-abs+ (bit1 37))))
    (when (= (bit1 46) 1) (add-flags o 3 +f-abs+)))
  nil)

(defusse vdp "00011 pred:3 skipinv:1 clip-plane-enable:1 0 opcode2:1 dest-ext:1 end:1 src1-ext:1 repeat-mode:2 gpi0-abs:1 repeat-count:2 nosched:1 mask:4 src1-neg:1 src1-abs:1 clip-plane-n:3 dest-bank:2 src1-bank:2 gpi0-n:2 dest-n:6 gpi0-swiz:4 src1-swiz-w:3 src1-swiz-z:3 src1-swiz-y:3 src1-swiz-x:3 src1-n:6"
  (:doc "the dot product of src1 and GPI0 (three components, four with vec4) into the component the mask names,
         the mask turned left each repeat; the destination at offset 0 (ScarletNX)")
  (ops-vdp (usse-ops cpu) insn)
  (let ((o (usse-ops cpu)))
    (dotimes (%r (+ 1 (uo-count o)))
      (when (= (usse-exc cpu) 0)
        (let* ((n (if (= (uo-smask o) 15) 4 3))
               (dot (vec4-dot n (usse-src 2) (usse-src 3))))
          (usse-store cpu 0 (vec4-splat dot) (uo-mask o) 0 1)
          (setf (uo-mask o) (logand (logior (ash (uo-mask o) 1) (ash (uo-mask o) -3)) 15)))))))

;;; ---- VCOMP: the complex unit's RCP, RSQ, LOG, EXP of one component ---------------------------------

(defun vcomp-type (t2)
  (declare (type (unsigned-byte 2) t2))
  (case t2 (0 +t-f32+) (1 +t-f16+) (2 +t-c10+) (otherwise +t-unk+)))

(defun ops-vcomp (cpu insn)
  "-> 1 when the types are known"
  (declare (type usse cpu) (type (unsigned-byte 64) insn))
  (let ((o (usse-ops cpu)) (dt (vcomp-type (fld 53 2))) (st (vcomp-type (fld 39 2))))
    (usse-dest o 0 (fld 21 7) (fld 32 2) (bit1 51) 1 8)
    (usse-src12 o 2 (fld 7 7) (fld 30 2) (bit1 49) 1 8)
    (usse-ops-begin o (fld 0 4))
    (set-flags o 2 (usse-modifier (fld 37 2)))
    (set-type o 2 st)
    (set-type o 0 dt)
    (setf (uo-comp o) (fld 35 2) (uo-count o) (fld 44 4) (uo-mode o) +r-slmsi+)
    (if (or (= dt +t-unk+) (= st +t-unk+))
        (progn (usse-unsupported cpu +why-type+) 0)
        1)))

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun vcomp-encoding (op)
    (format nil "00110 pred:3 skipinv:1 dest-type:2 syncstart:1 dest-ext:1 end:1 src1-ext:1 . repeat-count:4 nosched:1 ~2,'0B src-type:2 src1-mod:2 src-comp:2 . dest-bank:2 src1-bank:2 .. dest-n:7 ....... src1-n:7 ... mask:4" op)))

(defmacro defvcomp (name op doc body)
  `(defusse ,name ,(vcomp-encoding op) (:doc ,doc)
     (when (= (ops-vcomp cpu insn) 1)
       (usse-vec-write ,body))))

(defvcomp vcomp-rcp 0 "1 / x" (fmap (a) (fdiv :f32 :rne (one) a) (usse-srcc 2)))
(defvcomp vcomp-rsq 1 "1 / sqrt(x)" (fmap (a) (fdiv :f32 :rne (one) (fsqrt :f32 :rne a)) (usse-srcc 2)))
(defvcomp vcomp-log 2 "log2(x)" (fmap (a) (flog2 :f32 a) (usse-srcc 2)))
(defvcomp vcomp-exp 3 "2^x, 1.0 for a NaN" (fmap (a) (if (fnan-p :f32 a) (one) (fexp2 :f32 a)) (usse-srcc 2)))
