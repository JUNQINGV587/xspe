;;;; encrefuse.lisp - what the x86-64 emitter refuses (src/isa/x86/encfit.lisp, X86-UNFIT-P): every value a form's
;;;; encoding cannot hold, said with the value, the field and the form; the values at the edges it takes; then
;;;; one refusal through x86-emit itself, which stops the run.
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(in-package :isa.x86)

(defvar *buf* (make-array 32 :element-type '(unsigned-byte 8) :initial-element 0))
(defvar *refused* 0)
(defvar *taken* 0)
(defvar *wrong* 0)

;; (refuses who form reg rm vvvv imm base index scale): said, the form's name after
(defmacro refuses (who form reg rm vvvv imm &optional (base 0) (index 16) (scale 1))
  `(let ((i (x86-form-index ,form)))
     (if (x86-unfit-p ,who (aref *x86-enc* i) ,reg ,rm ,vvvv ,imm ,base ,index ,scale)
         (progn (x86-say-name *x86-names* *x86-name-at* i) (host-newline) (setq *refused* (+ *refused* 1)))
         (progn (format t "NOT REFUSED: ~(~A~)~%" ',form) (setq *wrong* (+ *wrong* 1))))))

;; (takes who form ...): emitted, nothing said
(defmacro takes (who form reg rm vvvv imm &optional (base 0) (index 16) (scale 1))
  `(let ((i (x86-form-index ,form)))
     (if (x86-unfit-p ,who (aref *x86-enc* i) ,reg ,rm ,vvvv ,imm ,base ,index ,scale)
         (progn (format t "~(~A~) REFUSED, which it holds~%" ',form) (setq *wrong* (+ *wrong* 1)))
         (progn (if (= ,who 0)
                    (x86-emit *buf* 0 i ,reg ,rm ,vvvv ,imm)
                    (x86-emit-mem *buf* 0 i ,reg ,base ,index ,scale 0 ,vvvv ,imm))
                (setq *taken* (+ *taken* 1))))))

;; registers past their field: VEX's 4 bits, legacy's, EVEX's 5, a GPR's, an opmask's, x87's, a segment's
(refuses 0 vpcmpeqd.xmm.xmm.xmm/m128 17 1 2 0)
(refuses 0 vpcmpeqd.xmm.xmm.xmm/m128 1 19 2 0)
(refuses 0 vpcmpeqd.xmm.xmm.xmm/m128 1 2 18 0)
(refuses 0 vpaddd.ymm.ymm.ymm/m256 16 2 1 0)
(refuses 0 paddb.xmm.xmm/m128 16 2 0 0)
(refuses 0 vpaddd.xmm.xmm.xmm/m128~2 32 19 18 0)
(refuses 0 add.r/m64.r64 16 0 0 0)
(refuses 0 bswap.r64 0 16 0 0)
(refuses 0 kmovw.k.k/m16 8 2 0 0)
(refuses 0 fadd.st0.sti 0 8 0 0)
(refuses 0 mov.sreg.r/m64 6 0 0 0)
;; a register for a role the form has not: vvvv of a VEX form without one, ModRM.reg of a /digit form, an r/m
(refuses 0 vmovdqu.xmm.xmm/m128 1 2 3 0)
(refuses 0 paddb.xmm.xmm/m128 1 2 3 0)
(refuses 0 add.r/m64.imm8 5 3 0 1)
(refuses 0 ret 0 1 0 0)
;; immediates: wider than their bytes, signed or not; one the form has not; the second of ENTER's; an is4 register
(refuses 0 add.r/m64.imm8 0 3 0 #x1FF)
(refuses 0 add.r/m64.imm8 0 3 0 #xFFFFFFFFFFFFFF7F)
(refuses 0 mov.r/m64.imm32 0 3 0 #x100000000)
(refuses 0 add.r/m64.r64 1 0 0 1)
(refuses 0 enter.imm16.imm8 0 0 0 #x10000000010)
(refuses 0 enter.imm16.imm8 0 0 0 #x10000)
(refuses 0 vpblendvb.xmm.xmm.xmm/m128.xmm 0 2 1 #x100)
;; memory: a base, an index or a scale SIB cannot name; memory for a register-only r/m or a form with none
(refuses 1 add.r/m64.r64 1 0 0 0 17 16 1)
(refuses 1 add.r/m64.r64 1 0 0 0 0 4 2)
(refuses 1 add.r/m64.r64 1 0 0 0 0 17 2)
(refuses 1 add.r/m64.r64 1 0 0 0 0 3 3)
(refuses 1 movhlps.xmm.xmm 1 0 0 0 0 16 1)
(refuses 1 ret 0 0 0 0 0 16 1)
(refuses 0 lea.r64.m 1 2 0 0)
;; 32-bit mode's emitter (WHO 2) given a VEX form
(refuses 2 vpcmpeqd.xmm.xmm.xmm/m128 1 2 0 0 0 8 1)

;; what each field holds, at its edges
(takes 0 vpcmpeqd.xmm.xmm.xmm/m128 15 14 13 0)
(takes 0 vpaddd.xmm.xmm.xmm/m128~2 31 30 29 0)
(takes 0 add.r/m64.r64 15 14 0 0)
(takes 0 kmovw.k.k/m16 7 6 0 0)
(takes 0 add.r/m64.imm8 0 3 0 #xFF)
(takes 0 add.r/m64.imm8 0 3 0 #xFFFFFFFFFFFFFF80)
(takes 0 add.r/m64.imm8 0 3 0 #xFFFFFF80)
(takes 0 mov.r/m64.imm32 0 3 0 #xFFFFFFFF)
(takes 0 mov.r/m64.imm32 0 3 0 #xFFFFFFFF80000000)
(takes 0 mov.r64.imm64 0 8 0 #xFFFFFFFFFFFFFFFF)
(takes 0 enter.imm16.imm8 0 0 0 #xFF0000FFFF)
(takes 0 vpblendvb.xmm.xmm.xmm/m128.xmm 0 2 1 #xF0)
(takes 1 add.r/m64.r64 1 16 0 0 16 16 1)
(takes 1 add.r/m64.r64 1 12 0 0 12 12 8)
(format t "refused ~D, taken ~D, wrong ~D~%" *refused* *taken* *wrong*)

;; through x86-emit: said, then the run stops
(x86-emit *buf* 0 (x86-form-index vpcmpeqd.xmm.xmm.xmm/m128) 17 1 2 0)
(format t "NOT STOPPED~%")
