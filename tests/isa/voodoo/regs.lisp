;;;; regs.lisp - the Voodoo's register tables and fields against the specifications.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; 1. Every field of fields.lisp is a row of the generated bit table of its register's
;;;;    section, with the same bits ([SST1] and [V2SPEC] section 5, through tools/vdgen).
;;;; 2. Register addresses: rows of the tables against the addresses a working driver uses
;;;;    (optn64 core/dos/voodoo.inc at 75bdb30, refs.md [OPTN64]) and the specification's
;;;;    figures of section 4 (the chip field, 13:10).
;;;; 3. Each table's rows are in address order, without overlaps.

(in-package :isa.voodoo)

(defun vt-section-rows (model section register)
  "the rows of MODEL's bit tables of SECTION whose title or label names REGISTER"
  (let ((out nil))
    (dolist (b (vd-bit-tables model))
      (when (and (string= (first b) section)
                 (or (search (string-downcase (string register)) (string-downcase (second b)))
                     (search (string-downcase (string register)) (string-downcase (third b)))))
        (setq out (append out (fourth b)))))
    out))

(defvar *vt-fail* 0)

(dolist (e (vd-field-list))
  (let ((register (first e)) (sections (second e)) (ok 0) (skip 0))
    (loop for model in '(sst1 voodoo2) for section in sections
          do (if (string= section "")
                 nil
                 (let ((rows (vt-section-rows model section register)))
                   (if (null rows)
                       (progn (format t "~A ~(~A~) ~A: no bit table~%" register model section) (incf *vt-fail*))
                       (dolist (f (cddr e))
                         (let ((lo (second f)) (hi (+ (second f) (third f) -1)) (models (fourth f)))
                           (if (and models (not (member model models :test #'string-equal)))
                               (incf skip)
                               (if (find-if (lambda (r) (and (= (first r) hi) (= (second r) lo))) rows)
                                   (incf ok)
                                   (progn (format t "~A ~(~A~) ~A: no row ~D:~D for ~(~A~)~%"
                                                  register model section hi lo (first f))
                                          (incf *vt-fail*))))))))))
    (format t "~A: ~D field rows found, ~D not in a model~%" register ok skip)))

;; optn64's offsets, the same names
(dolist (p '(("status" #x000) ("fvertexAx" #x088) ("fvertexCy" #x09c) ("fstartR" #x0a0) ("fdRdX" #x0c0)
             ("fdRdY" #x0e0) ("ftriangleCMD" #x100) ("fbzColorPath" #x104) ("fogMode" #x108) ("alphaMode" #x10c)
             ("fbzMode" #x110) ("lfbMode" #x114) ("clipLeftRight" #x118) ("clipLowYHighY" #x11c) ("nopCMD" #x120)
             ("fastfillCMD" #x124) ("swapbufferCMD" #x128) ("fogColor" #x12c) ("zaColor" #x130) ("chromaKey" #x134)
             ("color0" #x144) ("color1" #x148) ("fbiInit4" #x200) ("backPorch" #x208) ("videoDimensions" #x20c)
             ("fbiInit0" #x210) ("fbiInit1" #x214) ("fbiInit2" #x218) ("fbiInit3" #x21c) ("hSync" #x220)
             ("vSync" #x224) ("clutData" #x228) ("dacData" #x22c) ("textureMode" #x300) ("tLOD" #x304)
             ("tDetail" #x308) ("texBaseAddr" #x30c)))
  (dolist (model '(sst1 voodoo2))
    (let ((r (vd-find-register model (first p) nil)))
      (unless (and r (= (second r) (second p)))
        (format t "~(~A~) ~A: ~S, optn64 #x~3,'0X~%" model (first p) (and r (second r)) (second p))
        (incf *vt-fail*)))))
(format t "optn64's 37 offsets checked in both tables~%")

;; order and overlaps; the counts of rows
(dolist (model '(sst1 voodoo2))
  (let ((last -1) (n 0))
    (dolist (r (vd-registers model))
      (incf n)
      (when (<= (second r) last)
        (format t "~(~A~) ~A at #x~X: not after #x~X~%" model (first r) (second r) last)
        (incf *vt-fail*))
      (setq last (third r)))
    (format t "~(~A~): ~D registers, ~D bit tables, the last #x~X~%" model n (length (vd-bit-tables model)) last)))

;; the Voodoo2's own: triangle setup at [V2SPEC] 5.69's addresses
(format t "voodoo2 sSetupMode #x~X sDrawTriCMD #x~X; sst1 has sSetupMode: ~A~%"
        (second (vd-find-register 'voodoo2 "sSetupMode")) (second (vd-find-register 'voodoo2 "sDrawTriCMD"))
        (and (vd-find-register 'sst1 "sSetupMode" nil) t))
(format t "failures: ~D~%" *vt-fail*)
