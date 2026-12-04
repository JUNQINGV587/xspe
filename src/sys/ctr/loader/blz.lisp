;;;; blz.lisp - BLZ, the backward LZ77 of a compressed ExeFS .code, expanded in place in guest memory.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;; Copyright 2026 the ScarletNX contributors
;;;;
;;;; The algorithm is ScarletNX's src/3ds/loader/blz.c ([SCARLETNX]), whose
;;;; reference is Citra and Azahar's ncch_container.cpp LZSS helpers
;;;; (Copyright 2014-2026 Citra Emulator Project / Azahar Emulator Project,
;;;; GPL-3.0-or-later). A stream of SIZE bytes ends with a footer: at SIZE - 8
;;;; a word whose top byte is the footer's length (TOP) and whose low 24 bits
;;;; are the compressed part's length (BOTTOM), at SIZE - 4 how many bytes the
;;;; expansion adds. The compressed part is read backwards from SIZE - TOP:
;;;; a control byte, then for each of its bits from the top a literal byte
;;;; (0) or a halfword (1) that copies (h >> 12) + 3 bytes from (h & 4095) + 3
;;;; bytes after the place being written. The output is written backwards
;;;; from the end of the expanded size; the bytes before SIZE - BOTTOM are
;;;; stored as they are. Reads stay below the writes, so the expansion runs
;;;; in place: the stream at EA, the output over it.

(in-package :sys.ctr)

(defun blz-expand (ea size expanded)
  "the BLZ stream of SIZE bytes at EA expanded in place to EXPANDED bytes -> 1, or 0 when it is no valid
   stream of that size"
  (declare (type u32 ea size expanded))
  (if (or (< size 8) (< expanded size))
      0
      (let* ((footer (rd32 (+ ea size -8))) (top (ash footer -24)) (bottom (logand footer #xFFFFFF)))
        (declare (type u32 footer top bottom))
        (if (or (< top 8) (> top bottom) (> bottom size) (/= (- expanded size) (rd32 (+ ea size -4))))
            0
            (let ((index (- size top)) (stop (- size bottom)) (out expanded) (bad 0) (done 0))
              (declare (type u32 index stop out bad done))
              (loop while (and (= bad 0) (= done 0) (> index stop) (> out stop))
                    do (setq index (- index 1))
                       (let ((control (rd8 (+ ea index))) (bit 0))
                         (declare (type u32 control bit))
                         (loop while (and (< bit 8) (= bad 0) (= done 0) (> out stop))
                               do (if (logbitp 7 control)
                                      (if (< (- index stop) 2)
                                          (setq bad 1)
                                          (let* ((h (progn (setq index (- index 2)) (rd16 (+ ea index))))
                                                 (count (+ (ash h -12) 3)) (distance (+ (logand h 4095) 3)))
                                            (declare (type u32 h count distance))
                                            (if (> count (- out stop))
                                                (setq bad 1)
                                                (loop while (and (> count 0) (= bad 0))
                                                      do (setq out (- out 1) count (- count 1))
                                                         (if (>= distance (- expanded out))
                                                             (setq bad 1)
                                                             (wr8 (+ ea out) (rd8 (+ ea out distance))))))))
                                      (if (= index stop)
                                          (setq bad 1)
                                          (progn (setq index (- index 1) out (- out 1))
                                                 (wr8 (+ ea out) (rd8 (+ ea index))))))
                                  (setq control (logand (ash control 1) #xFF) bit (+ bit 1))
                                  (when (= index stop) (setq done 1)))))
              (if (and (= bad 0) (= index stop) (= out stop)) 1 0))))))
