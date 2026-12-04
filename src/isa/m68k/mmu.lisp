;;;; mmu.lisp - the 680x0 memory management units: the accesses of a model with an MMU (68851, 68030, 68040, 68060).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [MC68851UM], [MC68030UM] 9, [MC68040UM] 3, [MC68060UM] 4. A model
;;;; with an MMU makes every access through (M-READn cpu a fc) and
;;;; (M-WRITEn cpu a v fc), which translate the logical address A in the
;;;; address space FC.
;;;;
;;;; Described here: translation disabled (TC's enable bit clear, the reset
;;;; state): the logical address is the physical one. Not described yet:
;;;; the transparent translation registers and the table walks; an access
;;;; with translation enabled is refused (+refused-mmu+), never made
;;;; untranslated.

(in-package :isa.m68k)

;; is translation enabled? TC bit 31 (68851, 68030), bit 15 (68040, 68060)
(defmacro mmu-enabled-p (&environment env)
  (if (member (env-model-prop env :mmu) '(:68851 :68030))
      `(= (bit-at (m68k-tc cpu) 31) 1)
      `(= (bit-at (m68k-tc cpu) 15) 1)))

(defmacro def-mmu-access (n)
  `(progn
     (defm68kfn (,(intern (format nil "READ~D" n) :isa.m68k) (unsigned-byte ,n)) ((a (unsigned-byte 32)) (fc (unsigned-byte 3)))
       (declare (ignorable fc))
       (if (mmu-enabled-p)
           (progn (refuse +refused-mmu+) 0)
           (bus-rd ,n a)))
     (defm68kfn ,(intern (format nil "WRITE~D" n) :isa.m68k) ((a (unsigned-byte 32)) (v (unsigned-byte ,n)) (fc (unsigned-byte 3)))
       (declare (ignorable fc))
       (if (mmu-enabled-p)
           (refuse +refused-mmu+)
           (bus-wr ,n a v))
       0)))

(def-mmu-access 8)
(def-mmu-access 16)
(def-mmu-access 32)
