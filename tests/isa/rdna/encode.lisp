;;;; encode.lisp - RDNA's encoder against llvm-mc's assembler (rdna_encode).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Each line is an instruction as LLVM's AMDGPU assembler spells it, a bar,
;;;; and the dwords src/isa/rdna/encode.lisp writes for it (little-endian
;;;; bytes, as llvm-mc -show-encoding prints them); tests/isa/rdna/encode.cmake
;;;; assembles the text with llvm-mc for gfx1030 and requires the same bytes.
;;;; The instructions: every tile of the ROCm host (src/isel/rdna.lisp, the
;;;; integer VALU opcodes of RDNA-INT-VALU) in its VOP3 form on VGPRs, the
;;;; one-dword forms of a few, the inline constants and a literal, and what
;;;; the translator's kernels are built of (scalar loads, global loads and
;;;; stores, waits, s_endpgm).

(in-package :isa.rdna)

(defun en-bytes (word n)
  (format nil "~{~A~^,~}" (loop for i below (* 4 n) collect (format nil "0x~(~2,'0X~)" (ldb (byte 8 (* 8 i)) word)))))

(defun en-line (text word n)
  (format t "~A|[~A]~%" text (en-bytes word n)))

(defmacro en (text enc &rest args)
  `(multiple-value-bind (w n) (,enc ,@args) (en-line ,text w n)))

;; the VOP3 forms of the integer VALU opcodes, sources v1-v3 (a compare's mask in s20, v_cndmask's in s20)
(dolist (s (rdna-sem-list))
  (multiple-value-bind (value n cmp vcc) (rdna-int-valu s)
    (declare (ignore value))
    (when value
      (let* ((name (string-downcase (string (rdnas-name s))))
             (srcs (loop for i below n collect (rdna-vgpr-operand (1+ i))))
             (keys (loop for s in srcs for k in '(:src0 :src1 :src2) append (list k s))))
        ;; a compare names two sources even where its D is a constant (v_cmp_f_i32)
        (cond (cmp (multiple-value-bind (w c) (rdna-encode-vop3 name :vdst 20 :src0 (rdna-vgpr-operand 1)
                                                                :src1 (rdna-vgpr-operand 2))
                     (en-line (format nil "~A_e64 s20, v1, v2" name) w c)))
              (vcc (multiple-value-bind (w c) (rdna-encode-vop3 name :vdst 5 :src0 (rdna-vgpr-operand 1)
                                                                :src1 (rdna-vgpr-operand 2) :src2 20)
                     (en-line (format nil "~A_e64 v5, v1, v2, s20" name) w c)))
              (t (multiple-value-bind (w c) (apply #'rdna-encode-vop3 name :vdst 5 keys)
                   (en-line (format nil "~A~A v5~{, v~D~}" name
                                    (if (string= (string (second (assoc name (rdna-encodings) :test #'string-equal)))
                                                 "VOP3A")
                                        "" "_e64")
                                    (loop for i from 1 to n collect i))
                            w c))))))))

;; one-dword forms, inline constants, a literal
(en "v_add_nc_u32_e32 v5, v1, v2" rdna-encode 'v_add_nc_u32 :vdst 5 :src0 (rdna-vgpr-operand 1) :vsrc1 2)
(en "v_not_b32_e32 v7, v3" rdna-encode 'v_not_b32 :vdst 7 :src0 (rdna-vgpr-operand 3))
(en "v_cmp_ne_u32_e32 vcc_lo, 0, v4" rdna-encode 'v_cmp_ne_u32 :src0 (rdna-inline-operand 0) :vsrc1 4)
(en "v_cndmask_b32_e32 v5, v1, v2, vcc_lo" rdna-encode 'v_cndmask_b32 :vdst 5 :src0 (rdna-vgpr-operand 1) :vsrc1 2)
(en "v_lshlrev_b32_e32 v2, 10, v1" rdna-encode 'v_lshlrev_b32 :vdst 2 :src0 (rdna-inline-operand 10) :vsrc1 1)
(en "v_add_nc_u32_e64 v6, -1, s10" rdna-encode-vop3 'v_add_nc_u32 :vdst 6 :src0 (rdna-inline-operand #xFFFFFFFF) :src1 10)
(en "v_cndmask_b32_e64 v5, 0, 1, s20" rdna-encode-vop3 'v_cndmask_b32 :vdst 5 :src0 (rdna-inline-operand 0)
    :src1 (rdna-inline-operand 1) :src2 20)
(multiple-value-bind (w n) (rdna-encode 'v_mov_b32 :vdst 9 :src0 +src-literal+)
  (en-line "v_mov_b32_e32 v9, 0x12345678" (logior w (ash #x12345678 32)) (1+ n)))
(en "s_mov_b32 s21, -1" rdna-encode 's_mov_b32 :sdst 21 :ssrc0 (rdna-inline-operand #xFFFFFFFF))
(en "s_lshl_b32 s10, s2, 6" rdna-encode 's_lshl_b32 :sdst 10 :ssrc0 2 :ssrc1 (rdna-inline-operand 6))
;; the kernels' memory and control
;; (offset 0 is left out: llvm-mc prints its soffset as null there, the same bytes)
(en "s_load_dwordx2 s[8:9], s[0:1], 0x10" rdna-encode 's_load_dwordx2 :sdata 8 :sbase 0 :offset 16 :soffset +src-null+)
(en "s_load_dwordx4 s[4:7], s[0:1], 0x8" rdna-encode 's_load_dwordx4 :sdata 4 :sbase 0 :offset 8 :soffset +src-null+)
(en "s_load_dword s24, s[6:7], 0x1fc" rdna-encode 's_load_dword :sdata 24 :sbase 3 :offset #x1fc :soffset +src-null+)
(en "global_load_dword v1, v0, s[4:5] offset:4" rdna-encode 'global_load_dword :vdst 1 :addr 0 :saddr 4 :offset 4)
(en "global_store_dword v0, v5, s[4:5] offset:512" rdna-encode 'global_store_dword :addr 0 :data 5 :saddr 4 :offset 512)
(en "s_waitcnt vmcnt(0) expcnt(0) lgkmcnt(0)" rdna-encode 's_waitcnt :simm16 0)
(en "s_endpgm" rdna-encode 's_endpgm)
