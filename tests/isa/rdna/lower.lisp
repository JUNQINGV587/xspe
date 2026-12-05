;;;; lower.lisp - the RDNA decoder lowered to C: rdna-decode, rdna-insn-dwords, rdna-say-op on llvm-mc's words.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The words are some of tests/isa/rdna/decode.lisp's, from LLVM 19.1.7
;;;; `llvm-mc --triple=amdgcn -mcpu=gfx1030 -show-encoding` [LLVMMC-AMDGPU],
;;;; as dwords: one program of shader code after another, each instruction's
;;;; length taken from the decoder, so a wrong length shows as wrong names.

(in-package :isa.rdna)

(defparameter *code*
  (coerce
   (list #x8000FF01 #x12345678              ; s_add_u32 s0, s1, 0x12345678
         #xBA80F801 #x00000005              ; s_setreg_imm32_b32 hwreg(HW_REG_MODE), 5
         #x58000501 #x40490FDB              ; v_fmamk_f32 v0, v1, 0x40490fdb, v2
         #x7E0002FA #xFF00B101              ; v_mov_b32_dpp v0, v1 quad_perm:[1,0,3,2]
         #x7E0002E9 #x05397701              ; v_mov_b32_dpp v0, v1 dpp8:[7,6,5,4,3,2,1,0]
         #x060004F9 #x06000501              ; v_add_f32_sdwa v0, v1, v2 dst_sel:WORD_1
         #xD54B0000 #x0409FF01 #x40490FDB   ; v_fma_f32 v0, v1, 0x40490fdb, v2
         #xD5810000 #x00000101              ; v_mov_b32_e64 v0, v1
         #xF0800F12 #x00400004 #x00000806   ; image_sample v[0:3], [v4, v6, v8], s[0:7], s[8:11] dim:3D
         #xF800180F #x03020100              ; exp mrt0 v0, v1, v2, v3 done vm
         #xDC308000 #x007D0002              ; global_load_dword v0, v[2:3], off
         #xBF810000)                        ; s_endpgm
   '(simple-array (unsigned-byte 32) (*))))
(declaim (type (simple-array (unsigned-byte 32) (25)) *code*))

(define-entry main "main" ()
  (let ((pc 0) (n (length *code*)))
    (declare (type (signed-byte 32) pc n))
    (loop while (< pc n)
          do (let* ((lo (aref *code* pc))
                    (hi (if (< (+ pc 1) n) (aref *code* (+ pc 1)) 0))
                    (i (rdna-decode lo hi))
                    (d (rdna-insn-dwords lo hi)))
               (host-write-dec pc)
               (host-write-string ": ")
               (rdna-say-op i)
               (host-write-string " ")
               (host-write-dec d)
               (host-newline)
               (setq pc (+ pc d))))))

#-ctil (main)
