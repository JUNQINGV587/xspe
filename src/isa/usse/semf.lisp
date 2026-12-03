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
;; a NaN is the value not equal to itself
(defvcomp vcomp-exp 3 "2^x, 1.0 for a NaN" (fmap (a) (if (= (feq :f32 a a) 1) (fexp2 :f32 a) (one)) (usse-srcc 2)))

;;; ---- VDUAL: two operations that share their register reads --------------------------------------------
;;; ScarletNX's execute_VDUAL and its back end's dual_op1_layout,
;;; dual_op2_layout, dual_source and dual_swizzle (usse_float_spirv.h, from
;;; Vita3K's alu.cpp). Operation codes: 0 and 8 a * b + c, 1 a . b, 2 a . a,
;;; 3 and 10 a * b, 4 and 9 a + b, 5 a, 6 RSQ, 7 RCP, 8 MAD, 11 FRC (a -
;;; floor(b)), 12 EXP (1.0 for a NaN), 13 LOG; op1 into the unified store or
;;; the internal register (prim_ustore), op2 into the other, both written
;;; after both are computed. Slots: 0 the unified destination, 1 the
;;; internal one, 2-4 op1's sources, 5-7 op2's.

(defun dual-sources (code) (declare (type (unsigned-byte 4) code))
  (case code ((0 8) 3) ((1 3 4 9 10 11) 2) (otherwise 1)))
(defun dual-vector-load (code) (declare (type (unsigned-byte 4) code)) (<= code 5))
(defun dual-vector-store (code) (declare (type (unsigned-byte 4) code)) (or (= code 0) (= code 3) (= code 4) (= code 5)))

(defun dual-swizzle (s extended vec4)
  "dual_swizzle: the vec3 and vec4 tables, standard and extended"
  (declare (type (unsigned-byte 4) s) (type (unsigned-byte 1) extended vec4))
  (cond ((and (= vec4 1) (= extended 0))
         (case s (0 (swz 0 0 0 0)) (1 (swz 1 1 1 1)) (2 (swz 2 2 2 2)) (3 (swz 3 3 3 3)) (4 (swz 0 1 2 3))
           (5 (swz 1 2 3 3)) (6 (swz 0 1 2 2)) (7 (swz 0 0 1 2)) (8 (swz 0 1 0 1)) (9 (swz 0 1 3 2))
           (10 (swz 2 0 1 3)) (11 (swz 2 3 2 3)) (12 (swz 4 4 4 4)) (13 (swz 7 7 7 7)) (14 (swz 5 5 5 5))
           (otherwise (swz 6 6 6 6))))
        ((= vec4 1)
         (case s (0 (swz 1 2 0 3)) (1 (swz 2 3 0 1)) (2 (swz 0 2 3 1)) (3 (swz 1 1 3 3)) (4 (swz 3 1 2 3))
           (5 (swz 3 2 3 2)) (6 (swz 0 1 2 0)) (7 (swz 2 2 3 3)) (8 (swz 0 3 2 0)) (9 (swz 1 1 1 0))
           (10 (swz 1 1 1 2)) (11 (swz 2 3 2 3)) (12 (swz 1 2 0 2)) (13 (swz 0 0 1 1)) (14 (swz 0 2 3 3))
           (otherwise (swz 0 1 2 5))))
        ((= extended 0)
         (case s (0 (swz 0 0 0 0)) (1 (swz 1 1 1 0)) (2 (swz 2 2 2 0)) (3 (swz 3 3 3 0)) (4 (swz 0 1 2 0))
           (5 (swz 1 2 3 0)) (6 (swz 0 0 1 0)) (7 (swz 0 1 0 0)) (8 (swz 1 1 0 0)) (9 (swz 1 1 2 0))
           (10 (swz 2 0 1 0)) (11 (swz 0 2 1 0)) (12 (swz 4 4 4 0)) (13 (swz 7 7 7 0)) (14 (swz 5 5 5 0))
           (otherwise (swz 6 6 6 0))))
        (t (case s (0 (swz 0 1 1 0)) (1 (swz 1 0 1 0)) (2 (swz 0 0 2 0)) (3 (swz 1 0 0 0)) (4 (swz 0 1 4 0))
             (5 (swz 0 5 4 0)) (6 (swz 0 2 1 0)) (7 (swz 1 2 0 0)) (8 (swz 2 1 0 0)) (9 (swz 2 2 1 0))
             (10 (swz 0 1 5 0)) (otherwise (swz 8 8 8 8))))))

;; the source layouts: 0-2 the internal registers 0-2, 3 the unified store, 4 none; three a byte each
(defun dual-op1-layout (count config)
  "-> the three sources of op1 (a byte each, the first lowest), #x040404 for none"
  (declare (type (unsigned-byte 2) count config))
  (case count
    (1 (case config (0 #x040403) (1 #x040400) (2 #x040401) (otherwise #x040402)))
    (2 (case config (0 #x040103) (1 #x040300) (2 #x040100) (otherwise #x040404)))
    (3 (case config (0 #x020103) (1 #x020300) (2 #x030100) (otherwise #x020100)))
    (otherwise #x040404)))

(defun dual-op2-layout (first count config)
  (declare (type (unsigned-byte 2) first count config))
  (cond ((= first 1)
         (case count
           (1 (if (= config 0) #x040400 #x040403))
           (2 (case config (0 #x040100) (1 #x040103) (2 #x040300) (otherwise #x040301)))
           (otherwise (case config (0 #x020100) (1 #x020103) (2 #x020300) (otherwise #x010300)))))
        ((= first 2)
         (cond ((and (= count 1) (< config 3)) (case config (0 #x040400) (1 #x040401) (otherwise #x040403)))
               ((and (= count 2) (< config 3)) (case config (0 #x040200) (1 #x040201) (otherwise #x040302)))
               (t #x040404)))
        ((and (= first 3) (= count 1)) (case config (0 #x040400) (1 #x040401) (2 #x040402) (otherwise #x040403)))
        (t #x040404)))

(defun dual-source (o insn k id first type vector)
  "slot K := the VDUAL source ID (dual_source)"
  (declare (type usse-ops o) (type (unsigned-byte 64) insn) (type (unsigned-byte 4) k) (type (unsigned-byte 8) id type)
           (type (unsigned-byte 2) first) (type (unsigned-byte 1) vector))
  (let ((cct (bit1 59)))
    (case id
      (3 (usse-src12 o k (fld 0 7) (fld 30 2) 0 vector (if (= vector 1) 8 7))
         (set-swz o k (dual-swizzle (fld 48 4) (if (and (< first 2) (= (bit1 15) 1)) 1 0) cct))
         (when (and (< first 2) (= (bit1 14) 1)) (add-flags o k +f-abs+))
         (when (= (bit1 47) 1) (add-flags o k +f-neg+)))
      (0 (usse-slot o k (fld 10 2) +b-internal+) (set-swz o k (dual-swizzle (fld 38 4) 0 cct)))
      (1 (usse-slot o k (fld 12 2) +b-internal+) (set-swz o k (dual-swizzle (fld 34 4) (bit1 52) cct))
         (when (= (bit1 58) 1) (add-flags o k +f-neg+)))
      (otherwise (usse-slot o k (if (>= first 2) (logior (ash (bit1 15) 1) (bit1 14)) 2) +b-internal+)))
    (set-type o k type))
  nil)

(defun dual-mask (bank vector cct f16)
  (declare (type (unsigned-byte 8) bank) (type (unsigned-byte 1) cct f16))
  (cond ((= bank +b-internal+) (if (= cct 1) 15 7)) (vector (if (= f16 1) 15 3)) (t (if (= f16 1) 3 1))))

(defun dual-alu (cpu code base count wmask cct)
  "VDUAL operation CODE of the sources in slots BASE.. -> a vec4"
  (declare (type usse cpu) (type (unsigned-byte 4) code base count wmask) (type (unsigned-byte 1) cct))
  (let* ((dot (or (= code 1) (= code 2)))
         (smask (if (dual-vector-load code) (if dot (if (= cct 1) 15 7) wmask) 1))
         (a (usse-load cpu base smask 0))
         (b (if (> count 1) (usse-load cpu (+ base 1) smask 0) 0))
         (c (if (> count 2) (usse-load cpu (+ base 2) smask 0) 0)))
    (case code
      (1 (vec4-splat (vec4-dot (if (= cct 1) 4 3) a b)))
      (2 (vec4-splat (vec4-dot (if (= cct 1) 4 3) a a)))
      (5 a)
      ((0 8) (fmap (x y z) (fadd :f32 :rne (fmul :f32 :rne x y) z) a b c))
      ((3 10) (fmap (x y) (fmul :f32 :rne x y) a b))
      ((4 9) (fmap (x y) (fadd :f32 :rne x y) a b))
      (11 (fmap (x y) (fsub :f32 :rne x (fround-int :f32 :rdn y)) a b))
      (6 (vec4-splat (fdiv :f32 :rne (one) (fsqrt :f32 :rne (lane 32 a 0)))))
      (7 (vec4-splat (fdiv :f32 :rne (one) (lane 32 a 0))))
      (12 (vec4-splat (let ((e (fexp2 :f32 (lane 32 a 0)))) (if (fnan-p :f32 e) (one) e))))
      (otherwise (vec4-splat (flog2 :f32 (lane 32 a 0)))))))

(defusse vdual "0010 comp-count-type:1 gpi1-neg:1 sv-pred:2 skipinv:1 op1-ext:1 type-f16:1 gpi1-swiz-ext:1 unified-store-swiz:4 unified-store-neg:1 op1:3 op2-ext:1 prim-ustore:1 gpi0-swiz:4 gpi1-swiz:4 prim-dest-bank:2 unified-store-slot-bank:2 prim-dest-num-gpi:2 prim-dest-num:7 op2:3 src-config:2 gpi2-slot-num-bit-1:1 gpi2-slot-num-bit-0:1 gpi1-slot-num:2 gpi0-slot-num:2 write-mask-non-gpi:3 unified-store-slot-num:7"
  (:doc "two operations on shared sources, one into the unified store, one into an internal register")
  (let* ((o (usse-ops cpu)) (cct comp-count-type) (ustore (= prim-ustore 1))
         (c1 (+ (if (and (= cct 0) (= op1-ext 1)) 8 0) op1)) (c2 (+ (* 8 op2-ext) op2))
         (type (if (= type-f16 1) +t-f16+ +t-f32+)))
    (if (or (>= c1 14) (= c2 0) (>= c2 14))
        (usse-unsupported cpu +why-encoding+)
        (let* ((n1 (dual-sources c1)) (n2 (dual-sources c2))
               (l1 (dual-op1-layout n1 src-config)) (l2 (dual-op2-layout n1 n2 src-config))
               (uvec (if ustore (dual-vector-store c1) (dual-vector-store c2))))
          (usse-internal o 1 prim-dest-num-gpi 0 type)
          (usse-dest o 0 prim-dest-num prim-dest-bank 0 (if uvec 1 0) (if uvec 8 7))
          (set-type o 0 type)
          (if (or (= (ldb (byte 8 0) l1) 4) (= (ldb (byte 8 0) l2) 4)
                  (and (> n1 1) (= (ldb (byte 8 8) l1) 4)) (and (> n1 2) (= (ldb (byte 8 16) l1) 4))
                  (and (> n2 1) (= (ldb (byte 8 8) l2) 4)) (and (> n2 2) (= (ldb (byte 8 16) l2) 4)))
              (usse-unsupported cpu +why-encoding+)
              (let* ((fixed (+ write-mask-non-gpi (if (and (= cct 1) (= op1-ext 1)) 8 0)))
                     (m1 (if ustore (dual-mask (aref (uo-bank o) 0) (dual-vector-store c1) cct type-f16) fixed))
                     (m2 (if ustore fixed (dual-mask (aref (uo-bank o) 0) (dual-vector-store c2) cct type-f16))))
                (dotimes (i n1) (dual-source o insn (+ 2 i) (ldb (byte 8 (* 8 i)) l1) n1 type (if (dual-vector-load c1) 1 0)))
                (dotimes (i n2) (dual-source o insn (+ 5 i) (ldb (byte 8 (* 8 i)) l2) n1 type (if (dual-vector-load c2) 1 0)))
                (let ((r1 (dual-alu cpu c1 2 n1 m1 cct)) (r2 (dual-alu cpu c2 5 n2 m2 cct)))
                  (when (= (usse-exc cpu) 0)
                    (usse-store cpu (if ustore 0 1) r1 m1 0 1)
                    (usse-store cpu (if ustore 1 0) r2 m2 0 1)))))))))
