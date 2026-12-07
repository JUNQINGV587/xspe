;;;; hsasmoke.lisp - rdna_hsa's kernel, written by the encoder into a code object of our own (smoke.co).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; For invocation g (tests/isel/hsarun.c --smoke), word 128 of its 256 =
;;;; 3 x + u0[0] + g and word 129 = u1[1] ^ g, x its word 0. The harness ABI
;;;; of every xspe_main: the kernel arguments are the pointers to the
;;;; storage buffer and the banks 0 and 1 (s[0:1] points at them), s2 the
;;;; workgroup, v0 the invocation in it. The dwords are src/isa/rdna/
;;;; encode.lisp's, the file src/isa/rdna/elf.lisp's, for the processor the
;;;; HSA agent names (tests/isel/rocmgpu.cmake's *ROCMGPU-ISA*): nothing of
;;;; LLVM's is in the path.

(in-package :isa.rdna)

(defvar *hs-dwords* nil)
(defmacro hs (enc &rest args)
  `(multiple-value-bind (w n) (,enc ,@args)
     (dotimes (i n) (push (ldb (byte 32 (* 32 i)) w) *hs-dwords*))))

(hs rdna-encode 's_load_dwordx4 :sdata 4 :sbase 0 :offset 0 :soffset +src-null+)   ; s[4:5] the buffer, s[6:7] bank 0
(hs rdna-encode 's_load_dwordx2 :sdata 8 :sbase 0 :offset 16 :soffset +src-null+)  ; s[8:9] bank 1
(hs rdna-encode 's_lshl_b32 :sdst 10 :ssrc0 2 :ssrc1 (rdna-inline-operand 6))
(hs rdna-encode 'v_add_nc_u32 :vdst 1 :src0 10 :vsrc1 0)                           ; v1 = g
(hs rdna-encode 'v_lshlrev_b32 :vdst 2 :src0 (rdna-inline-operand 10) :vsrc1 1)    ; v2 = 1024 g
(hs rdna-encode 's_waitcnt :simm16 0)
(hs rdna-encode 's_load_dword :sdata 11 :sbase 3 :offset 0 :soffset +src-null+)    ; s11 = u0[0]
(hs rdna-encode 's_load_dword :sdata 12 :sbase 4 :offset 4 :soffset +src-null+)    ; s12 = u1[1]
(hs rdna-encode 'global_load_dword :vdst 3 :addr 2 :saddr 4 :offset 0)             ; v3 = x
(hs rdna-encode 's_waitcnt :simm16 0)
(hs rdna-encode-vop3 'v_mul_lo_u32 :vdst 4 :src0 (rdna-vgpr-operand 3) :src1 (rdna-inline-operand 3))
(hs rdna-encode-vop3 'v_add3_u32 :vdst 4 :src0 (rdna-vgpr-operand 4) :src1 11 :src2 (rdna-vgpr-operand 1))
(hs rdna-encode 'v_xor_b32 :vdst 5 :src0 12 :vsrc1 1)
(hs rdna-encode 'global_store_dword :addr 2 :data 4 :saddr 4 :offset 512)
(hs rdna-encode 'global_store_dword :addr 2 :data 5 :saddr 4 :offset 516)
(hs rdna-encode 's_endpgm)

(let ((dir (symbol-value (find-symbol "*ROCMGPU-DIR*" :cl-user)))
      (isa (symbol-value (find-symbol "*ROCMGPU-ISA*" :cl-user)))
      (dwords (reverse *hs-dwords*)))
  (with-open-file (f (format nil "~A/smoke.co" dir) :direction :output :element-type '(unsigned-byte 8)
                                                    :if-exists :supersede)
    (dolist (b (rdna-code-object dwords :processor isa :vgprs 6 :sgprs 13)) (write-byte b f)))
  (format t "smoke.co: ~D dwords for ~A~%" (length dwords) isa))
