;;;; reloc.lisp - the SCE relocations of a relocatable Vita module: the PT_SCE_RELA streams' ten entry formats.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; A relocatable module (ET_SCE_RELEXEC) moves each loaded segment as a
;;;; whole; its PT_SCE_RELA program headers hold streams of entries that say
;;;; what to patch. An entry's first word's low nibble is its format:
;;;;
;;;;   0  12 bytes: the patched segment, the symbol's segment, two relocation
;;;;      codes and the second's distance (halfwords), the addend, the offset
;;;;   1  8 bytes: the same with one code, a 22-bit offset and addend
;;;;   2-9  deltas on the state the entries before left (the patched segment,
;;;;      offset, symbol segment, addend, codes): a new code and addend (2), a
;;;;      MOVW and MOVT pair, Thumb or A32 (3), the same relocation a step on
;;;;      (4), two such steps (5), and pointers the image holds, relocated to
;;;;      the segment whose link-time range has their value (6 one, 7 8 9 runs
;;;;      of 4, 7 or 14 word steps of 7, 4 or 2 bits)
;;;;
;;;; The relocation codes are ARM ELF's [AAELF32 5.6]: ABS32 and TARGET1
;;;; (ABS32 on the Vita), REL32 and TARGET2, PREL31, the branches (unchanged
;;;; within a segment), MOVW/MOVT in A32 and Thumb, NONE and V4BX. The
;;;; symbol's segment 15 is an absolute value. Formats, codes and their meaning
;;;; as vita-toolchain's sce-elf.h [VITATOOLCHAIN], the Vita developer wiki
;;;; [VITADEVWIKI "SCE ELF"] and ScarletNX's image.c (relocate, relocate_all),
;;;; which follows Vita3K's relocation.cpp [VITA3K] (a reference for facts
;;;; only); written again here.

(in-package :sys.vita)

;; the module being loaded: each program header's load address (0: not loaded), its link-time
;; address and memory size (formats 6 to 9 find the segment a pointer points into by them)
(declaim (type (simple-array u32 (16)) *seg-base* *seg-vaddr* *seg-vsize* *seg-loaded*)
         (type u32 *rel-count* *rel-error*))
(defparameter *seg-base* (make-array 16 :element-type 'u32 :initial-element 0))
(defparameter *seg-vaddr* (make-array 16 :element-type 'u32 :initial-element 0))
(defparameter *seg-vsize* (make-array 16 :element-type 'u32 :initial-element 0))
(defparameter *seg-loaded* (make-array 16 :element-type 'u32 :initial-element 0))
(defparameter *rel-count* 0)      ; relocations applied, every module
(defparameter *rel-error* 0)      ; 1 once one could not be

;; the relocation codes this loader knows [AAELF32]
(defconstant +r-arm-none+ 0)
(defconstant +r-arm-abs32+ 2)
(defconstant +r-arm-rel32+ 3)
(defconstant +r-arm-thm-call+ 10)
(defconstant +r-arm-call+ 28)
(defconstant +r-arm-jump24+ 29)
(defconstant +r-arm-thm-jump24+ 30)
(defconstant +r-arm-target1+ 38)
(defconstant +r-arm-v4bx+ 40)
(defconstant +r-arm-target2+ 41)
(defconstant +r-arm-prel31+ 42)
(defconstant +r-arm-movw-abs-nc+ 43)
(defconstant +r-arm-movt-abs+ 44)
(defconstant +r-arm-thm-movw-abs-nc+ 47)
(defconstant +r-arm-thm-movt-abs+ 48)

(defun rel-fail (code at)
  (declare (type u32 code at))
  (when (= *rel-error* 0)
    (say 0 "vita: relocation type " (udec code) " at " (hex at 8) " can't be applied"))
  (setq *rel-error* 1)
  nil)

(defun relocate-at (code p value same)
  "relocation CODE at guest address P to VALUE (S + A); SAME when the symbol's segment is P's"
  (declare (type u32 code p value) (type u8 same))
  (setq *rel-count* (+ *rel-count* 1))
  (case code
    ((0 40) nil)
    ((2 38) (mem-write 32 p value :le))
    ((3 41) (when (= same 0) (mem-write 32 p (wrap 32 (- value p)) :le)))
    (42 (when (= same 0)
          (mem-write 32 p (logior (logand (mem-read 32 p :le) #x80000000) (logand (wrap 32 (- value p)) #x7FFFFFFF))
                     :le)))
    ((10 28 29 30) (when (= same 0) (rel-fail code p)))
    ((43 44)
     (let ((v (if (= code 44) (ash value -16) (logand value #xFFFF))) (w (mem-read 32 p :le)))
       (mem-write 32 p (logior (logand w #xFFF0F000) (ash (logand v #xF000) 4) (logand v #x0FFF)) :le)))
    ((47 48)
     ;; imm16 = imm4:i:imm3:imm8 over the two halfwords
     (let ((v (if (= code 48) (ash value -16) (logand value #xFFFF)))
           (upper (mem-read 16 p :le)) (lower (mem-read 16 (+ p 2) :le)))
       (mem-write 16 p (logior (logand upper #xFBF0) (ldb (byte 4 12) v) (ash (ldb (byte 1 11) v) 10)) :le)
       (mem-write 16 (+ p 2) (logior (logand lower #x8F00) (ash (ldb (byte 3 8) v) 12) (logand v #xFF)) :le)))
    (t (rel-fail code p)))
  nil)

(defun relocate-one (code symseg datseg offset addend)
  "relocation CODE at OFFSET in segment DATSEG of the symbol at ADDEND in segment SYMSEG (15: absolute)"
  (declare (type u32 code symseg datseg offset addend))
  (if (or (>= datseg 16) (= (aref *seg-loaded* datseg) 0)
          (and (/= symseg 15) (or (>= symseg 16) (= (aref *seg-loaded* symseg) 0))))
      (rel-fail code offset)
      (relocate-at code (wrap 32 (+ (aref *seg-base* datseg) offset))
                   (wrap 32 (+ (if (= symseg 15) 0 (aref *seg-base* symseg)) addend))
                   (if (= symseg datseg) 1 0))))

;; the stream's state (formats 2 to 9 are deltas on it)
(declaim (type u32 *rs-patchseg* *rs-symseg* *rs-code* *rs-code2* *rs-offset* *rs-addend*))
(defparameter *rs-patchseg* 0)
(defparameter *rs-symseg* 0)
(defparameter *rs-code* 0)
(defparameter *rs-code2* 0)
(defparameter *rs-offset* 0)
(defparameter *rs-addend* 0)

(defun rs-apply (dist)
  "the state's relocation, and its second code DIST bytes on when it has one"
  (declare (type u32 dist))
  (relocate-one *rs-code* *rs-symseg* *rs-patchseg* *rs-offset* *rs-addend*)
  (unless (= *rs-code2* 0)
    (relocate-one *rs-code2* *rs-symseg* *rs-patchseg* (wrap 32 (+ *rs-offset* dist)) *rs-addend*))
  nil)

(defun rs-pointer ()
  "formats 6 to 9: the word at the state's offset, relocated as ABS32 to the segment whose
   link-time range holds its value (none: the last symbol segment, the value kept)"
  (let ((ps *rs-patchseg*))
    (if (or (>= ps 16) (= (aref *seg-loaded* ps) 0))
        (rel-fail 2 *rs-offset*)
        (let ((value (mem-read 32 (wrap 32 (+ (aref *seg-base* ps) *rs-offset*)) :le)) (sbase 0))
          (declare (type u32 sbase))
          (dotimes (i 16)
            (when (and (/= (aref *seg-loaded* i) 0) (>= value (aref *seg-vaddr* i))
                       (< (- value (aref *seg-vaddr* i)) (aref *seg-vsize* i)))
              (setq sbase (aref *seg-vaddr* i) *rs-symseg* i)))
          (setq *rs-code* 2 *rs-code2* 0 *rs-addend* (wrap 32 (- value sbase)))
          (relocate-one 2 *rs-symseg* ps *rs-offset* *rs-addend*)))))

(defun relocate-stream (r size)
  "the SIZE bytes of relocation entries at R -> FMT-OK, or FMT-E-FORMAT for an entry this loader
   does not know (said)"
  (declare (type u32 r size))
  (setq *rs-patchseg* 0 *rs-symseg* 0 *rs-code* 0 *rs-code2* 0 *rs-offset* 0 *rs-addend* 0)
  (let ((pos 0))
    (declare (type u32 pos))
    (loop while (and (< pos size) (= *rel-error* 0)) do
      (let* ((first (mem-read 32 (+ r pos) :le)) (format (logand first 15))
             (len (case format (0 12) ((1 2 3) 8) (t 4)))
             (second (if (>= len 8) (mem-read 32 (+ r pos 4) :le) 0)))
        (declare (type u32 first format len second))
        (cond
          ((> format 9)
           (say 0 "vita: relocation entry of format " (udec format) " at " (udec pos))
           (setq *rel-error* 1))
          ((> (+ pos len) size) (setq *rel-error* 1))
          (t
           (case format
             (0 (setq *rs-patchseg* (ldb (byte 4 16) first) *rs-symseg* (ldb (byte 4 4) first)
                      *rs-code* (ldb (byte 8 8) first) *rs-code2* (ldb (byte 8 20) first)
                      *rs-offset* (mem-read 32 (+ r pos 8) :le) *rs-addend* second)
                (rs-apply (* 2 (ldb (byte 4 28) first))))
             (1 (setq *rs-patchseg* (ldb (byte 4 16) first) *rs-symseg* (ldb (byte 4 4) first)
                      *rs-code* (ldb (byte 8 8) first) *rs-code2* 0
                      *rs-offset* (logior (ldb (byte 12 20) first) (ash (logand second #x3FF) 12))
                      *rs-addend* (ash second -10))
                (rs-apply 0))
             (2 (setq *rs-symseg* (ldb (byte 4 4) first) *rs-code* (ldb (byte 8 8) first) *rs-code2* 0
                      *rs-offset* (wrap 32 (+ *rs-offset* (ash first -16))) *rs-addend* second)
                (rs-apply 0))
             (3 (let ((thumb (ldb (byte 1 8) first)))
                  (setq *rs-symseg* (ldb (byte 4 4) first)
                        *rs-code* (if (= thumb 1) +r-arm-thm-movw-abs-nc+ +r-arm-movw-abs-nc+)
                        *rs-code2* (if (= thumb 1) +r-arm-thm-movt-abs+ +r-arm-movt-abs+)
                        *rs-offset* (wrap 32 (+ *rs-offset* (ldb (byte 18 9) first)))
                        *rs-addend* (logand second #x3FFFFF))
                  (rs-apply (ash first -27))))
             (4 (setq *rs-offset* (wrap 32 (+ *rs-offset* (ldb (byte 23 4) first))))
                (rs-apply (ash first -27)))
             (5 (setq *rs-offset* (wrap 32 (+ *rs-offset* (ldb (byte 9 4) first))))
                (rs-apply (ldb (byte 5 13) first))
                (setq *rs-offset* (wrap 32 (+ *rs-offset* (ldb (byte 9 18) first))))
                (rs-apply (ash first -27)))
             (6 (setq *rs-offset* (wrap 32 (+ *rs-offset* (ash first -4))))
                (rs-pointer))
             (t (let* ((bits (case format (7 7) (8 4) (t 2))) (mask (- (ash 1 bits) 1)) (steps (ash first -4)))
                  (declare (type u32 bits mask steps))
                  (loop
                    (setq *rs-offset* (wrap 32 (+ *rs-offset* (* 4 (logand steps mask)))))
                    (rs-pointer)
                    (setq steps (ash steps (- bits)))
                    (when (= steps 0) (return))))))))
        (setq pos (+ pos len))))
    (if (= *rel-error* 0) fmt-ok fmt-e-format)))
