;;;; vldst.lisp - A64 loads and stores of the SIMD and FP registers: LDR, STR, LDP, STP in every addressing form, LD1-LD4, ST1-ST4, LD1R-LD4R.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; As ldst.lisp: the Sail of gen/stubs.lisp ([SCARLETNX]'s a64.sail, from
;;;; [SAILARM]: execute_aarch64_instrs_memory_single_simdfp_*,
;;;; _pair_simdfp_*, _literal_simdfp, _vector_multiple_*, _vector_single_*)
;;;; in the normalized vocabulary, with nx.sail's fixups (little-endian
;;;; data, no alignment fault, a CONSTRAINED UNPREDICTABLE encoding run as
;;;; it is written). A register of B, H, S, D or Q (8 to 128 bits) is written
;;;; whole: the bits above the access are cleared (set-v).
;;;;
;;;; A single register's size is opc<1>:size (bit 23 and bits 31-30): B H S
;;;; D for opc<1> 0 and size 0 to 3, Q for opc<1> 1 and size 0 (else
;;;; undefined); bit 23 is fixed per instruction (DEFA64X): -BHSD and -Q. A
;;;; pair's opc is S, D or Q (11 undefined), as the literal's.
;;;;
;;;; LD1-LD4 and ST1-ST4 (multiple structures): opcode (bits 15-12) gives
;;;; the registers (rpt) and the structure's elements (selem); element e of
;;;; register t + s (modulo 32) of each structure is at offs = ((r * elements
;;;; + e) * selem + s) * ebytes. A load writes each register at the
;;;; datasize (Q: 64 or 128 bits). The single structure forms (opcode<2:1>,
;;;; bits 15-14: B, H, S or D by size) read or write one lane and keep the
;;;; rest of each register; LDxR (load and replicate) fills every lane. The
;;;; post-indexed forms add Xm, or for Rm 31 the bytes moved.

(in-package :isa.a64)

;; an access of BITS (8 to 128) bits of a V register: LOAD into Vt, else store
(defmacro vxfer (load bits reg addr)
  (if load `(set-v ,reg ,bits (mem ,bits ,addr)) `(set-mem ,bits ,addr (vget ,reg ,bits))))

;; the address, the access, the write-back: as ldst.lisp's LDST1
(defmacro vldst1 (load bits offset mode)
  `(let* ((base (xreg-sp rn 64))
          (off ,offset)
          (addr ,(if (eq mode :post) 'base '(wrap 64 (+ base off)))))
     (vxfer ,load ,bits rt addr)
     ,@(ecase mode
         (:offset nil)
         (:pre '((set-x-sp rn 64 addr)))
         (:post '((set-x-sp rn 64 (wrap 64 (+ addr off))))))))

;; (by-vsize body...): opc<1> 0: BODY for size 0 to 3, VBITS 8 << size and
;; VSCALE size in it
(defmacro by-vsize (&body body)
  `(case size
     ,@(loop for s below 4 collect `(,s ,@(sublis (list (cons 'vbits (ash 8 s)) (cons 'vscale s)) body)))))
;; opc<1> 1: Q, size 0, else undefined
(defmacro by-qsize (&body body)
  `(if (/= size 0) (raise :illegal) (progn ,@(sublis '((vbits . 128) (vscale . 4)) body))))

;;; ---- one register: post-, pre-indexed, unsigned offset, unscaled, register offset ------
;;; (defvldst name base load) defines NAME-BHSD-POST ... NAME-Q-REG on the
;;; encodings BASE-IMM-FPSIMD (post), BASE-IMM-FPSIMD-PRE-IDX,
;;; BASE-IMM-FPSIMD-IMMEDIATE-UNSIGNED, UNSCALED and REG
(defmacro defvldst (name &key base unscaled reg load)
  (flet ((nm (k suffix) (intern (format nil "~A-~A~A" (symbol-name name) k suffix) :isa.a64))
         (enc (s) (intern (format nil "~A~A" (symbol-name base) s) :isa.a64)))
    `(progn
       ,@(loop for (k bit23 by) in '(("BHSD" 0 by-vsize) ("Q" 1 by-qsize))
               append
               `((defa64x ,(nm k "-POST") ,(enc "") ((23 ,bit23)) (:doc ,(format nil "~(~A ~A~), post-indexed" name k))
                   (,by (vldst1 ,load vbits (sext 9 imm9) :post)))
                 (defa64x ,(nm k "-PRE") ,(enc "-PRE-IDX") ((23 ,bit23)) (:doc ,(format nil "~(~A ~A~), pre-indexed" name k))
                   (,by (vldst1 ,load vbits (sext 9 imm9) :pre)))
                 (defa64x ,(nm k "-UIMM") ,(enc "-IMMEDIATE-UNSIGNED") ((23 ,bit23))
                   (:doc ,(format nil "~(~A ~A~), unsigned offset" name k))
                   (,by (vldst1 ,load vbits (ash imm12 vscale) :offset)))
                 (defa64x ,(nm k "-UNSCALED") ,unscaled ((23 ,bit23)) (:doc ,(format nil "~(~A ~A~), unscaled" name k))
                   (,by (vldst1 ,load vbits (sext 9 imm9) :offset)))
                 (defa64x ,(nm k "-REG") ,reg ((23 ,bit23)) (:doc ,(format nil "~(~A ~A~), register offset" name k))
                   (,by (unless-reg-option (vldst1 ,load vbits (reg-offset vscale) :offset)))))))))

;; [a64.sail] execute_aarch64_instrs_memory_single_simdfp_immediate_signed_post_idx,
;; _pre_idx, _immediate_unsigned, _immediate_signed_offset_normal, _register
(defvldst ldr-v :base ldr-imm-fpsimd :unscaled ldur-fpsimd :reg ldr-reg-fpsimd :load t)
(defvldst str-v :base str-imm-fpsimd :unscaled stur-fpsimd :reg str-reg-fpsimd :load nil)

;;; ---- pairs ---------------------------------------------------------------------------------
;; [a64.sail] execute_aarch64_instrs_memory_pair_simdfp_*: opc 00 S, 01 D,
;; 10 Q, 11 undefined; Vt at the address, Vt2 after it; the offset imm7
;; scaled by the size. LDNP and STNP are the offset form (no hint is kept)
(defmacro vldst2 (load mode)
  `(case opc
     ,@(loop for o below 3
             collect
             (let ((bits (ash 32 o)) (bytes (ash 4 o)))
               `(,o (let* ((base (xreg-sp rn 64))
                           (off (ash (sext 7 imm7) ,(+ 2 o)))
                           (addr ,(if (eq mode :post) 'base '(wrap 64 (+ base off)))))
                      ,(if load
                           `(let ((data1 (mem ,bits addr)) (data2 (mem ,bits (wrap 64 (+ addr ,bytes)))))
                              (set-v rt ,bits data1)
                              (set-v rt2 ,bits data2))
                           `(let ((data1 (vget rt ,bits)) (data2 (vget rt2 ,bits)))
                              (set-mem ,bits addr data1)
                              (set-mem ,bits (wrap 64 (+ addr ,bytes)) data2)))
                      ,@(ecase mode
                          (:offset nil)
                          (:pre '((set-x-sp rn 64 addr)))
                          (:post '((set-x-sp rn 64 (wrap 64 (+ addr off))))))))))
     (t (raise :illegal))))
(defa64 ldp-fpsimd (:doc "ldp (simd&fp), post-indexed") (vldst2 t :post))
(defa64 ldp-fpsimd-pre-idx (:doc "ldp (simd&fp), pre-indexed") (vldst2 t :pre))
(defa64 ldp-fpsimd-simdfp-offset (:doc "ldp (simd&fp), signed offset") (vldst2 t :offset))
(defa64 ldnp-fpsimd (:doc "ldnp (simd&fp)") (vldst2 t :offset))
(defa64 stp-fpsimd (:doc "stp (simd&fp), post-indexed") (vldst2 nil :post))
(defa64 stp-fpsimd-pre-idx (:doc "stp (simd&fp), pre-indexed") (vldst2 nil :pre))
(defa64 stp-fpsimd-simdfp-offset (:doc "stp (simd&fp), signed offset") (vldst2 nil :offset))
(defa64 stnp-fpsimd (:doc "stnp (simd&fp)") (vldst2 nil :offset))

;;; ---- literal ---------------------------------------------------------------------------------
;; [a64.sail] execute_aarch64_instrs_memory_literal_simdfp: opc 00 S, 01 D, 10 Q
(defa64 ldr-lit-fpsimd (:doc "ldr (literal, simd&fp)")
  (let ((addr (pc-rel (sext 21 (ash imm19 2)))))
    (case opc
      (0 (set-v rt 32 (mem 32 addr)))
      (1 (set-v rt 64 (mem 64 addr)))
      (2 (set-v rt 128 (mem 128 addr)))
      (t (raise :illegal)))))

;;; ---- LD1-LD4, ST1-ST4 (multiple structures) -------------------------------------------------
;; [a64.sail] execute_aarch64_instrs_memory_vector_multiple_no_wb, _post_inc:
;; RPT registers of SELEM-element structures; size 11 with Q 0 is undefined
;; but for LD1 and ST1. A register of a load is written at the datasize
;; first (its other lanes are all written after), then lane by lane
(defmacro vmult (load rpt selem post)
  `(if ,(if (= selem 1) nil '(and (= size 3) (= q 0)))
       (raise :illegal)
       (case size
         ,@(loop for s below 4
                 collect
                 (let ((esize (ash 8 s)) (ebytes (ash 1 s)))
                   `(,s (let* ((address (xreg-sp rn 64))
                               (elements (if (= q 1) ,(floor 16 ebytes) ,(floor 8 ebytes))))
                          ,@(when load
                              `((dotimes (k ,(* rpt selem))
                                  (let ((tt (logand (+ rt k) 31))) (set-reg vreg tt (if (= q 1) (vreg tt) 0))))))
                          (dotimes (r ,rpt)
                            (dotimes (e elements)
                              (dotimes (sel ,selem)
                                (let ((tt (logand (+ rt (* r ,selem) sel) 31))
                                      (addr (wrap 64 (+ address (* (+ (* (+ (* r elements) e) ,selem) sel) ,ebytes)))))
                                  ,(if load
                                       `(set-reg vreg tt (set-lane-le ,esize (vreg tt) e (mem ,esize addr)))
                                       `(set-mem ,esize addr (lane-le ,esize (vreg tt) e)))))))
                          ,@(when post
                              `((set-x-sp rn 64 (wrap 64 (+ address (if (= rm 31)
                                                                        (* elements ,(* rpt selem ebytes))
                                                                        (xreg rm 64))))))))))))))

;; opcode (bits 15-12): LD1/ST1 0111 one register, 1010 two, 0110 three,
;; 0010 four (bits 15, 14 and 12 fixed per instruction); LD2 1000, LD3
;; 0100, LD4 0000
(defmacro defvmult (load)
  (let ((ld (if load "LD" "ST")))
    (flet ((nm (s) (intern (format nil "~A~A" ld s) :isa.a64)))
      `(progn
         ,@(loop for (regs b15 b14 b12) in '((1 0 1 1) (2 1 0 0) (3 0 1 0) (4 0 0 0))
                 append
                 `((defa64x ,(nm (format nil "1-MULT~D" regs)) ,(nm "1-ADVSIMD-MULT") ((15 ,b15) (14 ,b14) (12 ,b12))
                     (:doc ,(format nil "~(~A~)1 (~D registers)" ld regs))
                     (vmult ,load ,regs 1 nil))
                   (defa64x ,(nm (format nil "1-MULT~D-POST" regs)) ,(nm "1-ADVSIMD-MULT-POST-INC")
                     ((15 ,b15) (14 ,b14) (12 ,b12))
                     (:doc ,(format nil "~(~A~)1 (~D registers), post-indexed" ld regs))
                     (vmult ,load ,regs 1 t))))
         ,@(loop for n from 2 to 4
                 append
                 `((defa64 ,(nm (format nil "~D-ADVSIMD-MULT" n)) (:doc ,(format nil "~(~A~)~D (multiple)" ld n))
                     (vmult ,load 1 ,n nil))
                   (defa64 ,(nm (format nil "~D-ADVSIMD-MULT-POST-INC" n))
                     (:doc ,(format nil "~(~A~)~D (multiple), post-indexed" ld n))
                     (vmult ,load 1 ,n t))))))))
(defvmult t)
(defvmult nil)

;;; ---- LD1-LD4, ST1-ST4 (single structure) and LD1R-LD4R --------------------------------------
;; [a64.sail] execute_aarch64_instrs_memory_vector_single_no_wb, _post_inc:
;; SELEM registers from Vt, lane INDEX of ESIZE bits each, the lanes
;; consecutive in memory; the rest of each register kept
(defmacro vsingle (load selem esize index post)
  (let ((ebytes (floor esize 8)))
    `(let ((address (xreg-sp rn 64)) (index ,index))
       (dotimes (sel ,selem)
         (let ((tt (logand (+ rt sel) 31)) (addr (wrap 64 (+ address (* sel ,ebytes)))))
           ,(if load
                `(set-reg vreg tt (set-lane-le ,esize (vreg tt) index (mem ,esize addr)))
                `(set-mem ,esize addr (lane-le ,esize (vreg tt) index)))))
       ,@(when post
           `((set-x-sp rn 64 (wrap 64 (+ address (if (= rm 31) ,(* selem ebytes) (xreg rm 64))))))))))

;; by opcode<2:1>: 00 B, index Q:S:size; 01 H, size<0> 1 undefined, index
;; Q:S:size<1>; 10 S (size 00, index Q:S) or D (size 01, S 0, index Q;
;; size 1x undefined)
(defmacro vsingle-by-scale (scale load selem post)
  (ecase scale
    (0 `(vsingle ,load ,selem 8 (logior (ash q 3) (ash s 2) size) ,post))
    (1 `(if (= (bit-at size 0) 1) (raise :illegal)
            (vsingle ,load ,selem 16 (logior (ash q 2) (ash s 1) (bit-at size 1)) ,post)))
    (2 `(cond ((= size 0) (vsingle ,load ,selem 32 (logior (ash q 1) s) ,post))
              ((and (= size 1) (= s 0)) (vsingle ,load ,selem 64 q ,post))
              (t (raise :illegal))))))

(defmacro defvsingle (load)
  (let ((ld (if load "LD" "ST")))
    (flet ((nm (s) (intern (format nil "~A~A" ld s) :isa.a64)))
      `(progn
         ,@(loop for n from 1 to 4
                 append
                 (loop for (scale b15 b14 k) in '((0 0 0 "B") (1 0 1 "H") (2 1 0 "S"))
                       append
                       `((defa64x ,(nm (format nil "~D-SNGL-~A" n k)) ,(nm (format nil "~D-ADVSIMD-SNGL" n))
                           ((15 ,b15) (14 ,b14))
                           (:doc ,(format nil "~(~A~)~D (single structure, ~A)" ld n k))
                           (vsingle-by-scale ,scale ,load ,n nil))
                         (defa64x ,(nm (format nil "~D-SNGL-~A-POST" n k)) ,(nm (format nil "~D-ADVSIMD-SNGL-POST-INC" n))
                           ((15 ,b15) (14 ,b14))
                           (:doc ,(format nil "~(~A~)~D (single structure, ~A), post-indexed" ld n k))
                           (vsingle-by-scale ,scale ,load ,n t)))))))))
(defvsingle t)
(defvsingle nil)

;; LD1R-LD4R: SELEM elements of 8 << size bits, each in every lane of a
;; register at the datasize
(defmacro vreplicate (selem post)
  `(let ((address (xreg-sp rn 64)))
     (case size
       ,@(loop for sz below 4
               collect
               (let* ((esize (ash 8 sz)) (ebytes (ash 1 sz)))
                 `(,sz (dotimes (sel ,selem)
                         (let* ((tt (logand (+ rt sel) 31))
                                (elem (mem ,esize (wrap 64 (+ address (* sel ,ebytes))))))
                           (set-reg vreg tt (if (= q 1) (replicate 128 elem ,esize) (replicate 64 elem ,esize)))))
                       ,@(when post
                           `((set-x-sp rn 64 (wrap 64 (+ address (if (= rm 31) ,(* selem ebytes) (xreg rm 64)))))))))))))
(defa64 ld1r-advsimd (:doc "ld1r") (vreplicate 1 nil))
(defa64 ld1r-advsimd-post-inc (:doc "ld1r, post-indexed") (vreplicate 1 t))
(defa64 ld2r-advsimd (:doc "ld2r") (vreplicate 2 nil))
(defa64 ld2r-advsimd-post-inc (:doc "ld2r, post-indexed") (vreplicate 2 t))
(defa64 ld3r-advsimd (:doc "ld3r") (vreplicate 3 nil))
(defa64 ld3r-advsimd-post-inc (:doc "ld3r, post-indexed") (vreplicate 3 t))
(defa64 ld4r-advsimd (:doc "ld4r") (vreplicate 4 nil))
(defa64 ld4r-advsimd-post-inc (:doc "ld4r, post-indexed") (vreplicate 4 t))
