;;;; rsxrdnalow.lisp - RSX -> RDNA 2 translator lowered to C99 (local test, no GPU needed).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Translates a vertex program (VP) and a structured fragment program (FP) to
;;;; RDNA 2 wave32 dwords at run time, wraps each in an AMDGPU code object via
;;;; RDNA-CO-WRITE (gfx1033), and prints dword counts, VGPR/SGPR counts, and FNV-1a hashes.

(in-package :isel)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun low-vp-insns ()
    (list
     ;; o[0] = M * in[0] (4x DP4), o[1] = fma(in[1], c[4], in[2]), o[2].x = rsq(dp3(in[1],in[1]))
     (isa.rsx::vp-assemble :vec 'isa.rsx::vdp4 :vres t :dst 0 :vmask "x"
                           :src0 (isa.rsx::vp-src-bits :input 0) :src1 (isa.rsx::vp-src-bits :const 0) :isrc 0 :csrc 0)
     (isa.rsx::vp-assemble :vec 'isa.rsx::vdp4 :vres t :dst 0 :vmask "y"
                           :src0 (isa.rsx::vp-src-bits :input 0) :src1 (isa.rsx::vp-src-bits :const 0) :isrc 0 :csrc 1)
     (isa.rsx::vp-assemble :vec 'isa.rsx::vdp4 :vres t :dst 0 :vmask "z"
                           :src0 (isa.rsx::vp-src-bits :input 0) :src1 (isa.rsx::vp-src-bits :const 0) :isrc 0 :csrc 2)
     (isa.rsx::vp-assemble :vec 'isa.rsx::vdp4 :vres t :dst 0 :vmask "w"
                           :src0 (isa.rsx::vp-src-bits :input 0) :src1 (isa.rsx::vp-src-bits :const 0) :isrc 0 :csrc 3)
     (isa.rsx::vp-assemble :vec 'isa.rsx::vmad :dtmp 0 :vres t :dst 1 :sat t
                           :src0 (isa.rsx::vp-src-bits :input 0) :src1 (isa.rsx::vp-src-bits :const 0)
                           :src2 (isa.rsx::vp-src-bits :input 0 :swz "wzyx") :isrc 1 :csrc 4)
     (isa.rsx::vp-assemble :vec 'isa.rsx::vdp3 :dtmp 1 :sca 'isa.rsx::srsq :stmp 2
                           :src0 (isa.rsx::vp-src-bits :temp 0) :src1 (isa.rsx::vp-src-bits :temp 0)
                           :src2 (isa.rsx::vp-src-bits :temp 1 :swz "xxxx"))
     (isa.rsx::vp-assemble :vec 'isa.rsx::vmul :vres t :dst 2 :sca 'isa.rsx::ssin :stmp 3
                           :src0 (isa.rsx::vp-src-bits :temp 0) :src1 (isa.rsx::vp-src-bits :temp 2)
                           :src2 (isa.rsx::vp-src-bits :temp 0 :swz "xxxx") :end t)))

  (defun low-vp-words ()
    (let ((w (make-list 2176 :initial-element 0)))
      (loop for insn in (low-vp-insns) for s from 0 do
        (dotimes (k 4) (setf (nth (+ (* 4 s) k) w) (ldb (byte 32 (* 32 (- 3 k))) insn))))
      w))

  (defun low-fp-slots ()
    (list
     (isa.rsx::fp-assemble 'isa.rsx::loop :count 3 :start 0 :step 1 :endo 6)
     (isa.rsx::fp-assemble 'isa.rsx::add :dst 0 :src0 (isa.rsx::fp-src-bits :temp 0)
                           :src1 (isa.rsx::fp-src-bits :input 0) :idx t :areg 0)
     (isa.rsx::fp-assemble 'isa.rsx::mov :nodst t :setcc t :src0 (isa.rsx::fp-src-bits :temp 0 :swz "x"))
     (isa.rsx::fp-assemble 'isa.rsx::brk :cond "gt" :csw "x")
     (isa.rsx::fp-assemble 'isa.rsx::ife :cond "lt" :csw "y" :else 5 :endo 6)
     (isa.rsx::fp-assemble 'isa.rsx::mul :dst 2 :src0 (isa.rsx::fp-src-bits :temp 0) :src1 (isa.rsx::fp-src-bits :temp 0))
     (isa.rsx::fp-assemble 'isa.rsx::mov :nodst t :setcc t :src0 (isa.rsx::fp-src-bits :input 0 :swz "w") :attr 1)
     (isa.rsx::fp-assemble 'isa.rsx::kil :cond "lt" :csw "x")
     (isa.rsx::fp-assemble 'isa.rsx::ife :cond "gt" :csw "z" :else 10 :endo 12)
     (isa.rsx::fp-assemble 'isa.rsx::ret :cond "gt" :csw "y")
     (isa.rsx::fp-assemble 'isa.rsx::mov :dst 3 :src0 (isa.rsx::fp-src-bits :input 0) :attr 2)
     (isa.rsx::fp-assemble 'isa.rsx::mov :dst 4 :src0 (isa.rsx::fp-src-bits :input 0 :neg t) :attr 3)
     (isa.rsx::fp-assemble 'isa.rsx::add :dst 0 :src0 (isa.rsx::fp-src-bits :temp 0) :src1 (isa.rsx::fp-src-bits :temp 2)
                           :end t)))

  (defun low-fp-mem () (isa.rsx::fp-memory-words (low-fp-slots))))

(defmacro low-vp-arr () `(make-array 2176 :element-type '(unsigned-byte 32) :initial-contents ',(low-vp-words)))
(defmacro low-fp-arr ()
  (let ((w (low-fp-mem)))
    `(make-array ,(length w) :element-type '(unsigned-byte 32) :initial-contents ',w)))
(defmacro low-fp-len () (length (low-fp-mem)))

(defparameter *low-vp* (low-vp-arr))
(defparameter *low-fp* (low-fp-arr))
(defvar *low-rx* (make-rsx-rdna))
(defvar *low-co* (isa.rdna::make-rdna-co))
(declaim (type (simple-array (unsigned-byte 32) (2176)) *low-vp*)
         (type rsx-rdna *low-rx*) (type isa.rdna::rdna-co *low-co*))
(defmacro low-fp-declaim ()
  `(declaim (type (simple-array (unsigned-byte 32) (,(length (low-fp-mem)))) *low-fp*)))
(low-fp-declaim)

(defun low-fnv (a n)
  (declare (type (simple-array (unsigned-byte 32) (16384)) a) (type u32 n))
  (let ((h #x811C9DC5))
    (declare (type u32 h))
    (dotimes (i n h)
      (setq h (wrap 32 (* (logxor h (aref a i)) #x01000193))))))

(define-entry main "main" ()
  (isa.rdna::rdna-co-set-name *low-co* "xspe_main")
  (let* ((mach (isa.rdna::rdna-elf-mach-of #x1033))
         (nv (rsxrdna-vp-translate *low-rx* *low-vp* 0))
         (hv (low-fnv (rx-out *low-rx*) nv))
         (bv (isa.rdna::rdna-co-write *low-co* (rx-out *low-rx*) nv mach 3 (rx-vgprs *low-rx*) (rx-sgprs *low-rx*) 64)))
    (declare (type u32 mach nv hv bv))
    (host-write-string "vp: dwords=") (host-write-dec nv)
    (host-write-string " vgprs=") (host-write-dec (rx-vgprs *low-rx*))
    (host-write-string " sgprs=") (host-write-dec (rx-sgprs *low-rx*))
    (host-write-string " hash=") (host-write-hex hv 8)
    (host-write-string " elf_bytes=") (host-write-dec bv) (host-newline))
  (dotimes (i (low-fp-len))
    (mem-write 32 (+ #x30000 (* 4 i)) (aref *low-fp* i)))
  (let* ((mach (isa.rdna::rdna-elf-mach-of #x1033))
         (nf (rsxrdna-fp-translate *low-rx* #x30000))
         (hf (low-fnv (rx-out *low-rx*) nf))
         (bf (isa.rdna::rdna-co-write *low-co* (rx-out *low-rx*) nf mach 3 (rx-vgprs *low-rx*) (rx-sgprs *low-rx*) 64)))
    (declare (type u32 mach nf hf bf))
    (host-write-string "fp: dwords=") (host-write-dec nf)
    (host-write-string " vgprs=") (host-write-dec (rx-vgprs *low-rx*))
    (host-write-string " sgprs=") (host-write-dec (rx-sgprs *low-rx*))
    (host-write-string " hash=") (host-write-hex hf 8)
    (host-write-string " elf_bytes=") (host-write-dec bf) (host-newline)))

#-ctil (main)
