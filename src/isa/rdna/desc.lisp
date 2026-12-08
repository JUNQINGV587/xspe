;;;; desc.lisp - RDNA's resource descriptors: the unified FORMAT of a V# and a T# in GCN's terms.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; gfx10 replaces GCN's two descriptor fields, DATA_FORMAT and NUM_FORMAT
;;;; (the Sea Islands guide [AMDCI] 8.1.5, 8.2.5), by one FORMAT (a V#'s
;;;; word 3 [18:12], a T#'s word 1 [28:20], MTBUF's [25:19]), numbered as
;;;; Mesa's GFX10_FORMAT enumeration (src/amd/registers/gfx10-rsrc.json
;;;; [MESARSRC]): for each layout its number formats in the order UNORM SNORM
;;;; USCALED SSCALED UINT SINT, then FLOAT where it has one (the 32-bit ones
;;;; UINT SINT FLOAT), from 1 (8_UNORM) to 77 (32_32_32_32_FLOAT); the sRGB
;;;; ones at 128 (8), 129 (8_8), 130 (8_8_8_8); BC1..BC7 from 169, UNORM
;;;; then SRGB (BC4, BC5: SNORM; BC6: UFLOAT, SFLOAT). RDNA-DESC-FORMAT
;;;; gives GCN's pair for it, so that what reads GCN's (the translator's
;;;; buffer loads, isa.pm4's texture formats) reads RDNA's.

(in-package :isa.rdna)

(defmacro rdna-desc-format-runs (f &rest runs)
  "a COND over RUNS, each (first dfmt n): N formats from FIRST of DATA_FORMAT DFMT; 6 UNORM .. SINT, 7 and
   FLOAT, 3 UINT SINT FLOAT"
  `(cond ,@(loop for (first dfmt n) in runs
                 collect `((and (>= ,f ,first) (< ,f ,(+ first n)))
                           (logior ,dfmt (ash ,(if (= n 3)
                                                    `(case (- ,f ,first) (0 4) (1 5) (otherwise 7))
                                                    `(if (= (- ,f ,first) 6) 7 (- ,f ,first)))
                                              8))))
         ;; sRGB (GCN's NUM_FORMAT 9): 8, 8_8, 8_8_8_8
         ((= ,f 128) (logior 1 (ash 9 8))) ((= ,f 129) (logior 3 (ash 9 8))) ((= ,f 130) (logior 10 (ash 9 8)))
         ;; BC1..BC7 (GCN's DATA_FORMAT 35..41): UNORM 0, sRGB 9; BC4, BC5 SNORM 1; BC6 UFLOAT 0, SFLOAT 1
         ((and (>= ,f 169) (<= ,f 182))
          (let ((k (- ,f 169)))
            (cond ((< k 6) (logior (+ 35 (floor k 2)) (ash (if (= (logand k 1) 1) 9 0) 8)))
                  (t (logior (+ 38 (floor (- k 6) 2))
                             (ash (if (= (logand k 1) 1) (if (>= k 12) 9 1) 0) 8))))))
         (t 0)))

(defun rdna-desc-format (f)
  "the descriptor FORMAT F as GCN's DATA_FORMAT | NUM_FORMAT << 8 ([AMDCI] 8.1.5, 8.2.5: DATA_FORMAT 1 8, 2 16,
   3 8_8, 4 32, 5 16_16, 6 10_11_11, 7 11_11_10, 8 10_10_10_2, 9 2_10_10_10, 10 8_8_8_8, 11 32_32,
   12 16_16_16_16, 13 32_32_32, 14 32_32_32_32, 35..41 BC1..BC7; NUM_FORMAT 0 UNORM 1 SNORM 2 USCALED
   3 SSCALED 4 UINT 5 SINT 7 FLOAT 9 SRGB); 0 for an invalid or other one"
  (declare (type u32 f))
  (rdna-desc-format-runs f (1 1 6) (7 2 7) (14 3 6) (20 4 3) (23 5 7) (30 6 7) (37 7 7) (44 8 6) (50 9 6)
                         (56 10 6) (62 11 3) (65 12 7) (72 13 3) (75 14 3)))
