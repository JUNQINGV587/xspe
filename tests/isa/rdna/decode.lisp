;;;; decode.lisp - the RDNA decoder (src/isa/rdna/decode.lisp) on the rdna2 table and on llvm-mc's words.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; 1. Every instruction of the table, encoded from its encoding string with
;;;;    its fields zero, decodes to itself, with its family's dwords (and the
;;;;    literal of the ones that always take one); every VOP3 form of a
;;;;    VOP1, VOP2, VOPC or VINTRP instruction decodes to the instruction.
;;;; 2. Instructions assembled by LLVM 19.1.7 `llvm-mc --triple=amdgcn
;;;;    -mcpu=gfx1030 -show-encoding` [LLVMMC-AMDGPU] (the bytes in the
;;;;    comments): each one's name and length in dwords, with a literal,
;;;;    DPP16, DPP8, SDWA, a VOP3 literal, NSA.

(in-package :isa.rdna)

(defun enc-dwords (name)
  "instruction NAME with its fields zero: (lo hi)"
  (let* ((f (rdna-format (second (assoc name (rdna-encodings) :test #'string=))))
         (match (nth-value 1 (parse-encoding (rdna-encoding name) (second f)))))
    (list (ldb (byte 32 0) match) (ldb (byte 32 32) match))))

(let ((n 0) (bad 0) (forms 0))
  (loop for e in (rdna-encodings) for i from 0
        do (destructuring-bind (lo hi) (enc-dwords (first e))
             (let* ((f (rdna-format (second e)))
                    (want (+ (floor (second f) 32)
                             (if (member (first e) (rdna-tail (second e) :literal-ops) :test #'string=) 1 0))))
               (incf n)
               (unless (and (= (rdna-decode lo hi) i) (= (rdna-insn-dwords lo hi) want))
                 (incf bad)
                 (format t "BAD ~(~A~): ~8,'0X ~8,'0X decodes to ~D, ~D dwords~%" (first e) lo hi
                         (rdna-decode lo hi) (rdna-insn-dwords lo hi))))))
  ;; the VOP3 forms: VOP3A's encoding with opcode N + offset
  (destructuring-bind (lo0 hi0) (enc-dwords 'v_fma_f32)
    (declare (ignore hi0))
    (let ((op (rdna-field-spec 'vop3a 'op)))
      (loop for (fmt off) in (rdna-vop3-forms)
            do (loop for e in (rdna-encodings) for i from 0
                     when (string= (second e) fmt)
                       do (let ((lo (dpb (+ off (third e)) (byte (third op) (second op)) lo0)))
                            (incf forms)
                            (unless (and (= (rdna-decode lo 0) i) (= (rdna-insn-dwords lo 0) 2))
                              (incf bad)
                              (format t "BAD VOP3 form of ~(~A~): ~8,'0X decodes to ~D~%" (first e) lo
                                      (rdna-decode lo 0))))))))
  (format t "~D instructions and ~D VOP3 forms decoded, ~D wrong~%" n forms bad))

;; llvm-mc's words: the bytes as it prints them, little-endian
(defun llvm (text &rest bytes)
  (let* ((w (loop for k from 0 below (length bytes) by 4
                  collect (logior (nth k bytes) (ash (nth (+ k 1) bytes) 8)
                                  (ash (nth (+ k 2) bytes) 16) (ash (nth (+ k 3) bytes) 24))))
         (lo (first w)) (hi (or (second w) 0)) (i (rdna-decode lo hi)))
    (format t "~A: ~(~A~), ~D dwords (llvm-mc: ~D)~%" text (if (< i 0) "?" (first (nth i (rdna-encodings))))
            (rdna-insn-dwords lo hi) (length w))))

(llvm "s_add_u32 s0, s1, 0x12345678" #x01 #xff #x00 #x80 #x78 #x56 #x34 #x12)
(llvm "s_mov_b32 s0, 0x12345678" #xff #x03 #x80 #xbe #x78 #x56 #x34 #x12)
(llvm "s_cmp_eq_u32 s0, 0x12345678" #x00 #xff #x06 #xbf #x78 #x56 #x34 #x12)
(llvm "s_setreg_imm32_b32 hwreg(HW_REG_MODE), 5" #x01 #xf8 #x80 #xba #x05 #x00 #x00 #x00)
(llvm "s_endpgm" #x00 #x00 #x81 #xbf)
(llvm "v_add_f32_e32 v0, 0x40490fdb, v1" #xff #x02 #x00 #x06 #xdb #x0f #x49 #x40)
(llvm "v_fmamk_f32 v0, v1, 0x40490fdb, v2" #x01 #x05 #x00 #x58 #xdb #x0f #x49 #x40)
(llvm "v_mov_b32_dpp v0, v1 quad_perm:[1,0,3,2]" #xfa #x02 #x00 #x7e #x01 #xb1 #x00 #xff)
(llvm "v_mov_b32_dpp v0, v1 dpp8:[7,6,5,4,3,2,1,0]" #xe9 #x02 #x00 #x7e #x01 #x77 #x39 #x05)
(llvm "v_add_f32_sdwa v0, v1, v2 dst_sel:WORD_1" #xf9 #x04 #x00 #x06 #x01 #x05 #x00 #x06)
(llvm "v_fma_f32 v0, v1, 0x40490fdb, v2" #x00 #x00 #x4b #xd5 #x01 #xff #x09 #x04 #xdb #x0f #x49 #x40)
(llvm "v_pk_add_f16 v0, v1, 0x1234" #x00 #x40 #x0f #xcc #x01 #xff #x01 #x18 #x34 #x12 #x00 #x00)
(llvm "v_add_f32_e64 v0, -v1, |v2|" #x00 #x02 #x03 #xd5 #x01 #x05 #x02 #x20)
(llvm "v_mov_b32_e64 v0, v1" #x00 #x00 #x81 #xd5 #x01 #x01 #x00 #x00)
(llvm "v_cmp_lt_f32_e64 s0, v1, v2" #x00 #x00 #x01 #xd4 #x01 #x05 #x02 #x00)
(llvm "v_interp_p1_f32_e64 v0, v1, attr0.x" #x00 #x00 #x00 #xd6 #x00 #x02 #x02 #x00)
(llvm "image_sample v[0:3], [v4, v6, v8], s[0:7], s[8:11] dim:3D" #x12 #x0f #x80 #xf0 #x04 #x00 #x40 #x00
      #x06 #x08 #x00 #x00)
(llvm "image_bvh_intersect_ray v[4:7], v[9:19], s[4:7]" #x01 #x9f #x98 #xf1 #x09 #x04 #x01 #x00)
(llvm "exp mrt0 v0, v1, v2, v3 done vm" #x0f #x18 #x00 #xf8 #x00 #x01 #x02 #x03)
(llvm "global_load_dword v0, v[2:3], off" #x00 #x80 #x30 #xdc #x02 #x00 #x7d #x00)
