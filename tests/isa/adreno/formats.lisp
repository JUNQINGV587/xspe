;;;; formats.lisp - the a6xx's formats (src/isa/adreno/format.lisp) as the model loaded reads them from the names.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; 1. Every a6xx_format value of the chip is described or named as not described, with why, and no value
;;;;    is both: the counts add up to the enum's.
;;;; 2. The layouts read from the names of the common formats under each swap: memory words, fields most
;;;;    significant first, and the channels sampling reads. Mesa's own table judges every pair it uses in
;;;;    REGEN mode (adreno_fmtjudge_<model>, mesafmt.c).
;;;; 3. The codes of a colour target's and a vertex attribute's register fields, as ADRENO-FORMAT and
;;;;    ADRENO-VERTEX-FORMAT compute them at run time, and the -1 of each value no format is.

(in-package :isa.adreno)

(let* ((rows (adreno-format-rows))
       (described (remove-duplicates (mapcar #'second rows)))
       (none (adreno-formats-not-described))
       (all (remove-if-not (lambda (v) (and (second v) (adreno-on-chip-p (cddr v) (adreno-chip))))
                           (cddr (adreno-enum-spec "a6xx_format")))))
  (format t "model ~(~A~): ~D a6xx_format values, ~D described (~D formats with their swaps and readings), ~D not:~%"
          (adreno-model) (length all) (length described) (length rows) (length none))
  (dolist (n none) (format t "  ~A: ~A~%" (car n) (cdr n)))
  (format t "every value described or named: ~:[NO~;yes~]~%"
          (and (= (+ (length described) (length none)) (length all))
               (every (lambda (v) (or (member (second v) described) (assoc (first v) none :test #'string=))) all))))

(format t "swaps: ~{~A~^, ~}~%"
        (mapcar (lambda (v) (format nil "~A ~D -> X Y Z W are ~{~(~A~)~^ ~}" (first v) (second v) (adreno-swap-channels (first v))))
                (cddr (adreno-enum-spec "a3xx_color_swap"))))

(defun fmt-code (name swap) (+ #x1A000 (* 256 (adreno-enum-value-of "a3xx_color_swap" swap)) (adreno-enum-value-of "a6xx_format" name)))

(defun show-format (code)
  (let ((f (texfmt-find code nil)))
    (if f
        (format t "~5X ~A: ~:[~*~S~;codec ~A ~S~], channels ~(~S~)~%" code (tf-name f) (tf-codec f)
                (tf-codec f) (if (tf-codec f) (tf-block f) (tf-words f)) (tf-channels f))
        (format t "~5X: no format~%" code))))

(dolist (f '(("FMT6_8_8_8_8_UNORM" "WZYX") ("FMT6_8_8_8_8_UNORM" "WXYZ") ("FMT6_8_8_8_8_UNORM" "XYZW")
             ("FMT6_8_8_8_8_UNORM" "ZYXW") ("FMT6_5_6_5_UNORM" "WZYX") ("FMT6_5_6_5_UNORM" "WXYZ")
             ("FMT6_5_5_5_1_UNORM" "ZYXW") ("FMT6_4_4_4_4_UNORM" "XYZW") ("FMT6_10_10_10_2_UNORM" "WZYX")
             ("FMT6_10_10_10_2_UNORM_DEST" "WXYZ") ("FMT6_11_11_10_FLOAT" "WZYX") ("FMT6_8_8_8_X8_UNORM" "WZYX")
             ("FMT6_A8_UNORM" "WZYX") ("FMT6_16_FLOAT" "WZYX") ("FMT6_16_16_16_16_FLOAT" "WZYX")
             ("FMT6_32_32_32_UINT" "WZYX") ("FMT6_8_8_SNORM" "WXYZ") ("FMT6_Z24_UNORM_S8_UINT" "WZYX")
             ("FMT6_DXT1" "WZYX") ("FMT6_ASTC_6x6" "WZYX") ("FMT6_9_9_9_E5_FLOAT" "WZYX")
             ("FMT6_RGTC2_SNORM_FAST" "WZYX") ("FMT6_ETC2_RGB8A1" "WZYX")))
  (show-format (fmt-code (first f) (second f))))
;; the vertex readings: 8_8_UINT as integers, and as floats (USCALED)
(show-format (+ #x400 (fmt-code "FMT6_8_8_UINT" "WZYX")))
(show-format (+ #x400 (fmt-code "FMT6_16_16_16_16_SINT" "WXYZ")))

;; the run-time forms, over register fields
(defun colour-code (fmt swap) (adreno-format fmt swap))
(defun vertex-code (fmt swap fl) (adreno-vertex-format fmt swap fl))
(let ((rgba8 (adreno-enum-value-of "a6xx_format" "FMT6_8_8_8_8_UNORM"))
      (r16f (adreno-enum-value-of "a6xx_format" "FMT6_16_FLOAT"))
      (u8x2 (adreno-enum-value-of "a6xx_format" "FMT6_8_8_UINT"))
      (dxt1 (adreno-enum-value-of "a6xx_format" "FMT6_DXT1"))
      (fixed (adreno-enum-value-of "a6xx_format" "FMT6_32_FIXED"))
      (none (adreno-enum-value-of "a6xx_format" "FMT6_NONE")))
  (format t "colour: 8_8_8_8_UNORM WXYZ ~X, 16_FLOAT WZYX ~X, 16_FLOAT WXYZ ~D, DXT1 ~X, DXT1 XYZW ~D, NONE ~D, 7 ~D~%"
          (colour-code rgba8 1) (colour-code r16f 0) (colour-code r16f 1) (colour-code dxt1 0) (colour-code dxt1 3)
          (colour-code none 0) (colour-code 7 0))
  (format t "vertex: 8_8_UINT FLOAT 0 ~X, FLOAT 1 ~X; 8_8_8_8_UNORM FLOAT 1 ~X, FLOAT 0 ~D; 32_FIXED ~D; DXT1 ~D~%"
          (vertex-code u8x2 0 0) (vertex-code u8x2 0 1) (vertex-code rgba8 0 1) (vertex-code rgba8 0 0)
          (vertex-code fixed 0 1) (vertex-code dxt1 0 1)))
