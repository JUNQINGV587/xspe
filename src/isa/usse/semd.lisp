;;;; semd.lisp - the USSE's moves: VMOV, VPCK, LIMM, the repeat increments SMLSI and SMBO, PHAS, NOP, SPEC.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; From ScarletNX's usse_data.sail (Vita3K's data.cpp and special.cpp)
;;;; [SCARLETNX] [VITA3K]. SPEC (a special instruction of a category no
;;;; source describes) does nothing, as in ScarletNX *(unverified)*.

(in-package :isa.usse)

;;; ---- VMOV -----------------------------------------------------------------------------------------

(defun usse-zero-test (x compare float signed)
  "VMOV's test of X against zero: COMPARE 0 =, 1 /=, 2 <, 3 <= (a float's ordered: false for a NaN)"
  (declare (type (unsigned-byte 32) x) (type (unsigned-byte 2) compare) (type (unsigned-byte 1) float signed))
  (cond ((= float 1)
         (case compare (0 (feq :f32 x 0)) (1 (if (fnan-p :f32 x) 0 (logxor 1 (feq :f32 x 0))))
           (2 (flt :f32 x 0)) (otherwise (fle :f32 x 0))))
        ((= compare 0) (b2i (= x 0)))
        ((= compare 1) (b2i (/= x 0)))
        ((= signed 0) (if (= compare 2) 0 (b2i (= x 0))))
        ((= compare 2) (b2i (logbitp 31 x)))
        (t (b2i (or (logbitp 31 x) (= x 0))))))

(defun ops-vmov (cpu insn)
  "-> 1 when the move type is known"
  (declare (type usse cpu) (type (unsigned-byte 64) insn))
  (let* ((o (usse-ops cpu)) (move (fld 46 2)) (type (fld 40 3))
         (doubled (if (or (= type +t-c10+) (= type +t-f16+) (= type +t-f32+)) 1 0)) (bits (if (= doubled 1) 7 6)))
    (usse-dest o 0 (fld 18 6) (fld 32 2) (bit1 51) doubled bits)
    (usse-src12 o 2 (fld 6 6) (fld 30 2) (bit1 49) doubled bits)
    (usse-ops-begin o (cond ((or (= type +t-f16+) (= type +t-f32+))
                             (usse-write-mask (aref (uo-bank o) 0) (fld 24 4) (if (= type +t-f16+) 1 0)))
                            ((= doubled 0) 1)
                            (t (fld 24 4))))
    (set-swz o 2 (if (= doubled 1) (usse-vec34-swizzle (fld 35 4) 0 2) +swz-xyzw+))
    (set-type o 2 type)
    (set-type o 0 type)
    (when (/= move 0)
      (usse-src0 o 1 (fld 12 6) (bit1 34) (bit1 50) doubled bits)
      (set-type o 1 (if (= move 2) +t-u8+ type))
      (usse-src12 o 3 (fld 0 6) (fld 28 2) (bit1 48) doubled bits)
      (set-type o 3 type)
      (when (= (bit1 53) 1) (set-swz o 1 (aref (uo-swz o) 2)))
      (set-swz o 3 (aref (uo-swz o) 2)))
    (if (and (= doubled 1) (or (= type +t-f16+) (= type +t-f32+))) (usse-set-mult o 2 2 2 2) (usse-set-mult o 1 1 1 1))
    (setf (uo-count o) (fld 44 2) (uo-mode o) +r-slmsi+)
    (if (= move 3) (progn (setf (usse-why cpu) +why-encoding+) (usse-unsupported cpu +why-encoding+) 0) 1)))

;; the plain move (move type 0) is its own encoding, a lane map; VMOVC the conditional ones
(defusse vmov "00111 pred:3 skipinv:1 test2:1 comp-sel:1 syncstart:1 dest-ext:1 src0-ext:1 src1-ext:1 src2-ext:1 00 repeat-count:2 nosched:1 data-type:3 test1:1 src0-swiz:4 src0-bank:1 dest-bank:2 src1-bank:2 src2-bank:2 mask:4 dest-n:6 src0-n:6 src1-n:6 src2-n:6"
  (:doc "src1 into the destination, in its type")
  (when (= (ops-vmov cpu insn) 1)
    (usse-any-write (vmap 32 (lambda (a) a) (usse-src 2)))))

(defusse vmovc "00111 pred:3 skipinv:1 test2:1 comp-sel:1 syncstart:1 dest-ext:1 src0-ext:1 src1-ext:1 src2-ext:1 move-type:2 repeat-count:2 nosched:1 data-type:3 test1:1 src0-swiz:4 src0-bank:1 dest-bank:2 src1-bank:2 src2-bank:2 mask:4 dest-n:6 src0-n:6 src1-n:6 src2-n:6"
  (:doc "src1 into the destination; with a move type, each component where src0's tests against zero, else src2's")
  (when (= (ops-vmov cpu insn) 1)
    (let* ((o (usse-ops cpu)) (type (aref (uo-type o) 0)) (float (if (usse-float-type-p type) 1 0))
           (tfloat (if (usse-float-type-p (aref (uo-type o) 1)) 1 0))
           (tsigned (if (usse-signed-type-p (aref (uo-type o) 1)) 1 0))
           (compare (logior (ash test2 1) test1)))
      (dotimes (%r (+ 1 (uo-count o)))
        (when (= (usse-exc cpu) 0)
          (let ((a (usse-src 2)))
            (usse-store cpu 0
                        (if (= move-type 0)
                            a
                            (let ((tv (usse-src 1)) (b (usse-src 3)))
                              (vlanes 32 (c) (if (= (usse-zero-test (lane 32 tv c) compare tfloat tsigned) 1)
                                                 (lane 32 a c) (lane 32 b c)))))
                        (uo-mask o) (rep-of 0) float)))))))

;;; ---- VPCK: packs and conversions --------------------------------------------------------------------

(defun pack-type (f)
  (declare (type (unsigned-byte 3) f))
  (case f (0 +t-u8+) (1 +t-i8+) (2 +t-o8+) (3 +t-u16+) (4 +t-i16+) (5 +t-f16+) (6 +t-f32+) (otherwise +t-c10+)))

(defun ops-vpck (o insn)
  "-> 1 when src1's x and y and src2's are one range of four (an F32 source the selectors or registers split)"
  (declare (type usse-ops o) (type (unsigned-byte 64) insn))
  (let* ((dt (pack-type (fld 38 3))) (st (pack-type (fld 41 3))) (mask (fld 34 4)) (scale (bit1 18))
         (src2-n (fld 1 6)) (fs (usse-float-type-p st)) (fd (usse-float-type-p dt))
         (src1-n (if fs (fld 8 6) (+ (bit1 7) (* 2 (fld 8 6)))))
         (sel0 (+ (bit1 0) (* 2 (if (= st +t-f32+) (bit1 7) (mod src2-n 2)))))
         (sel1 (fld 16 2)) (sel2 (fld 14 2)) (sel3 (fld 19 2)))
    (usse-dest o 0 (fld 21 7) (fld 32 2) (bit1 51) 0 7)
    (usse-src12 o 2 src1-n (fld 30 2) (bit1 49) (if fs 1 0) 7)
    (usse-src12 o 3 src2-n (fld 28 2) (bit1 48) 1 7)
    (usse-ops-begin o mask)
    (set-type o 0 dt)
    (set-type o 2 st)
    (set-swz o 2 (logior sel0 (ash sel1 4) (ash sel2 8) (ash sel3 12)))
    (unless (or (and fs fd) (and (= scale 1) (or (= st +t-u8+) (= dt +t-u8+))))
      (let* ((two (and (or (= st +t-u8+) (= dt +t-u8+)) (= mask 15)))
             (m1 (ldb (byte 1 1) mask)) (m2 (ldb (byte 1 2) mask)) (m3 (ldb (byte 1 3) mask))
             (n1 (ldb (byte 1 0) mask)) (n2 (+ n1 m1)) (n3 (+ n2 m2)))
        (set-swz o 2 (logior sel0
                             (ash (cond (two sel1) ((= m1 1) (if (= n1 0) sel0 sel1)) (t sel1)) 4)
                             (ash (cond (two sel0) ((= m2 1) (case n2 (0 sel0) (1 sel1) (otherwise sel2))) (t sel2)) 8)
                             (ash (cond (two sel1) ((= m3 1) (case n3 (0 sel0) (1 sel1) (2 sel2) (otherwise sel3)))
                                        (t sel3))
                                  12)))))
    (usse-set-mult o 1 (if fs 2 1) (if fs 2 1) 1)
    (setf (uo-count o) (fld 44 4) (uo-mode o) +r-slmsi+)
    (if (and (= st +t-f32+) (/= (aref (uo-bank o) 3) +b-imm+))
        (let ((same (and (= (aref (uo-num o) 2) (aref (uo-num o) 3)) (= (aref (uo-bank o) 2) (aref (uo-bank o) 3))))
              (contiguous (or (= mask 1) (= mask 3) (= mask 7) (= mask 15)))
              (n (logcount mask)) (s (aref (uo-swz o) 2)))
          (if (and same contiguous (or (< n 1) (= (ldb (byte 4 0) s) 0)) (or (< n 2) (= (ldb (byte 4 4) s) 1))
                   (or (< n 3) (= (ldb (byte 4 8) s) 2)) (or (< n 4) (= (ldb (byte 4 12) s) 3)))
              0 1))
        0)))

(defun usse-convert (v from to scale)
  "the vec4 V of type FROM as type TO: floats from integers and integers from floats (scaled to the range
   with SCALE), integers kept (convert_to_float, convert_to_int)"
  (declare (type (unsigned-byte 128) v) (type (unsigned-byte 8) from to) (type (unsigned-byte 1) scale))
  (let ((ff (usse-float-type-p from)) (ft (usse-float-type-p to)))
    (cond ((and ft (not ff))
           (vlanes 32 (c) (usse-to-float1 (lane 32 v c) from (if (usse-signed-type-p from) 1 0) scale)))
          ((and ff (not ft)) (vlanes 32 (c) (usse-to-int1 (lane 32 v c) to scale)))
          (t v))))

(defusse vpck "01000 pred:3 skipinv:1 nosched:1 unknown:1 syncstart:1 dest-ext:1 end:1 src1-ext:1 src2-ext:1 repeat-count:4 src-fmt:3 dest-fmt:3 mask:4 dest-bank:2 src1-bank:2 src2-bank:2 dest-n:7 sel3:2 scale:1 sel1:2 sel2:2 src1-n:6 sel0-bit1:1 src2-n:6 sel0-bit0:1"
  (:doc "src1's components (the selectors its swizzle) converted from the source format to the destination's")
  (let* ((o (usse-ops cpu)) (use-src2 (ops-vpck o insn))
         (st (aref (uo-type o) 2)) (dt (aref (uo-type o) 0)))
    (dotimes (%r (+ 1 (uo-count o)))
      (when (= (usse-exc cpu) 0)
        (let ((v (if (= use-src2 1)
                     ;; src1's x y then src2's x y as one range of four: slots 4 and 5 copies of them, xyzw
                     (let ((s (aref (uo-swz o) 2)))
                       (setf (aref (uo-bank o) 4) (aref (uo-bank o) 2) (aref (uo-num o) 4) (aref (uo-num o) 2)
                             (aref (uo-type o) 4) st (aref (uo-swz o) 4) +swz-xyzw+ (aref (uo-flags o) 4) 0
                             (aref (uo-bank o) 5) (aref (uo-bank o) 3) (aref (uo-num o) 5) (aref (uo-num o) 3)
                             (aref (uo-type o) 5) st (aref (uo-swz o) 5) +swz-xyzw+ (aref (uo-flags o) 5) 0)
                       (let ((lo (usse-load cpu 4 3 (usse-rep o 2 %r 1 (uo-mode o))))
                             (hi (usse-load cpu 5 3 (usse-rep o 3 %r 2 (uo-mode o)))))
                         (vlanes 32 (c) (let ((ch (ldb (byte 4 (* 4 c)) s)))
                                          (case ch (0 (lane 32 lo 0)) (1 (lane 32 lo 1)) (2 (lane 32 hi 0))
                                            (3 (lane 32 hi 1)) (otherwise (usse-swizzle-constant ch 1)))))))
                     (usse-load cpu 2 (uo-mask o) (usse-rep o 2 %r 1 (uo-mode o))))))
          (usse-store cpu 0 (usse-convert v st dt scale) (uo-mask o) (rep-of 0) (if (usse-float-type-p dt) 1 0)))))))

;;; ---- LIMM -----------------------------------------------------------------------------------------

(defusse limm "11111100 skipinv:1 nosched:1 10 dest-ext:1 end:1 imm-hi:6 pred:3 imm-mid:5 .. dest-bank:2 .... dest-n:7 imm-lo:21"
  (:doc "the 32-bit immediate into the destination")
  (let ((o (usse-ops cpu)))
    (usse-dest o 0 dest-n dest-bank dest-ext 0 7)
    (usse-ops-begin o 1)
    (set-type o 0 +t-u32+)
    (usse-store cpu 0 (vec4-splat (logior (ash imm-hi 26) (ash imm-mid 21) imm-lo)) 1 0 0)))

;;; ---- SMLSI, SMBO: the repeats' increments -------------------------------------------------------------

(defusse smlsi "11111010..01. nosched:1 .. temp-limit:4 pa-limit:4 sa-limit:4 dest-mode:1 src0-mode:1 src1-mode:1 src2-mode:1 dest-inc:8 src0-inc:8 src1-inc:8 src2-inc:8"
  (:doc "each operand's increments: with its mode, the four two-bit ones of its byte, else i times the signed byte")
  (let ((o (usse-ops cpu)))
    (dotimes (k 4)
      (let ((at (if (= k 3) 24 (- 16 (* 8 k)))) (mode (if (= k 3) (bit1 35) (ldb (byte 1 (- 34 k)) insn))))
        (if (= mode 1)
            (dotimes (i 4) (setf (aref (uo-inc o) (+ (* 17 k) i)) (ldb (byte 2 (+ at (* 2 i))) insn)))
            (dotimes (i 17) (setf (aref (uo-inc o) (+ (* 17 k) i)) (wrap 32 (* i (sext 8 (ldb (byte 8 at) insn)))))))))))

(defusse smbo "11111011..01. nosched:1 .. dest-offset:12 src0-offset:12 src1-offset:12 src2-offset:12"
  (:doc "each operand's base offset: repeat i at i plus it")
  (let ((o (usse-ops cpu)))
    (dotimes (k 4)
      (let ((at (if (= k 3) 36 (- 24 (* 12 k)))))
        (dotimes (i 17) (setf (aref (uo-inc o) (+ (* 17 k) i)) (+ i (ldb (byte 12 at) insn))))))))

;;; ---- what does nothing to the state of one invocation ---------------------------------------------------

(defusse phas "11111010 sprvv:1 100 end:1 imm:1 src1-ext:1 src2-ext:1 .. mode:1 rate-hi:1 rate-lo-or-nosched:1 wait-cond:3 temp-count:8 src1-bank:2 src2-bank:2 ........ exe-addr-high:6 src1-n-or-exe-addr-mid:7 src2-n-or-exe-addr-low:7"
  (:doc "a phase change (the scheduler's): nothing for one invocation"))
(defusse nop "11111....000...........101......................................" (:doc "no operation"))
(defusse spec "11111.... special:1 category:2 ...................................................."
  (:doc "a special instruction of a category no source describes: nothing, as ScarletNX (unverified)"))
