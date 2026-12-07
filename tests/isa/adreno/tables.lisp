;;;; tables.lisp - the Adreno tables (gen/regs.lisp, gen/ir3.lisp) as the model loaded reads them.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; 1. The register database: how many forms, and the registers, arrays, fields and enum values a
;;;;    command stream writes, on the model's chip. The offsets agree with Qualcomm's KGSL a6xx_reg.h
;;;;    and gen8_reg.h ([QCKGSL], read for facts: A6XX_CP_RB_BASE 0x800, A6XX_CP_RB_CNTL 0x802,
;;;;    A6XX_RBBM_STATUS 0x210; GEN8_CP_RB_BASE_LO_GC 0x800) and with cffdump's names in Mesa's
;;;;    reference decodes (tests/reference/*.log: GRAS_SU_CNTL 8090 on a640, RB_MRT[0].BUF_INFO 8822).
;;;; 2. ir3: the model's instructions and every root's leaves, the pairs of leaves one word matches
;;;;    both (Mesa's XML has some: README.md, "Errata"), and a few instructions encoded and read back.

(in-package :isa.adreno)

(format t "model ~(~A~): chip A~DXX, ir3 generation ~D~%" (adreno-model) (adreno-chip) (ir3-gen))
(format t "~D enums, ~D bitsets, ~D domains, ~D registers, ~D arrays~%" (length *adreno-enums*)
        (length *adreno-bitsets*) (length *adreno-domains*) (length *adreno-regs*) (length *adreno-arrays*))
(format t "on this chip: ~D registers of domain A6XX, ~D arrays~%"
        (count-if (lambda (r) (and (string= (first r) "A6XX") (adreno-on-chip-p (nthcdr 4 r) (adreno-chip))))
                  *adreno-regs*)
        (count-if (lambda (a) (and (string= (first a) "A6XX") (adreno-on-chip-p (nthcdr 5 a) (adreno-chip))))
                  *adreno-arrays*))

(dolist (r '("CP_RB_BASE" "CP_RB_CNTL" "RBBM_STATUS" "GRAS_SU_CNTL" "RB_DEPTH_CNTL" "SP_VS_CONFIG"))
  (if (adreno-reg-exists-p r)
      (let ((s (adreno-reg-spec r)))
        (format t "~A: ~4,'0Xh, ~D bits, fields ~{~A~^ ~}~%" r (third s) (fourth s)
                (mapcar #'first (adreno-reg-fields s))))
      (format t "~A: not on this chip~%" r)))
(dolist (a '(("RB_MRT" "BUF_INFO") ("GRAS_CL_VIEWPORT" "XOFFSET") ("GRAS_SC_SCREEN_SCISSOR" "TL")))
  (let ((as (adreno-array-spec (first a))) (m (adreno-member-spec (first a) (second a))))
    (format t "~A[i].~A: ~4,'0Xh + ~D i + ~D, ~D elements~%" (first a) (second a) (third as) (fourth as) (third m)
            (fifth as))))
(dolist (at '(#x8090 #x8822 #x882a #x8010 #x80b0 #x800 #x8209))
  (format t "the name at ~4,'0Xh: ~A~%" at (or (adreno-reg-name-at at) "none on this chip")))
(let ((f (adreno-field-spec (adreno-reg-spec "GRAS_SU_CNTL") "CULL_BACK")))
  (format t "GRAS_SU_CNTL.CULL_BACK: bits ~D..~D, ~A~%" (second f) (third f) (fourth f)))
(format t "DI_PT_TRILIST ~D, CP_DRAW_INDX_OFFSET ~2,'0Xh, CP_LOAD_STATE6_FRAG ~2,'0Xh, the opcode 46h is ~A~%"
        (adreno-enum-value-of "pc_di_primtype" "DI_PT_TRILIST")
        (adreno-enum-value-of "adreno_pm4_type3_packets" "CP_DRAW_INDX_OFFSET")
        (adreno-enum-value-of "adreno_pm4_type3_packets" "CP_LOAD_STATE6_FRAG")
        (adreno-enum-name-of "adreno_pm4_type3_packets" #x46))
(format t "GRAS_SU_CNTL with CULL_BACK and FRONT_CW: ~8,'0X~%" (adreno-reg-value "GRAS_SU_CNTL" :cull_back 1 :front_cw 1))
(let ((n 0) (pairs nil))
  (dolist (root (reverse *ir3-roots*))
    (when (ir3-type-exists-p (first root))
      (incf n (length (ir3-type-leaves (first root))))
      (setq pairs (append pairs (ir3-overlaps (first root))))))
  (format t "ir3 on generation ~D: ~D instructions, ~D leaves of every root~%" (ir3-gen) (length (ir3-leaves)) n)
  (format t "~D pairs of leaves one word matches both (refused by the decoder, as isaspec does):~%" (length pairs))
  (dolist (p pairs)
    (format t "  ~A and ~A: ~16,'0X~%" (ir3-leaf-name (first p)) (ir3-leaf-name (second p))
            (logior (ir3-leaf-prop (first p) :match) (ir3-leaf-prop (second p) :match)))))
(dolist (e '(("nop") ("add.f" :dst 4 :repeat 1) ("mov-gpr" :dst 1) ("end") ("bary.f" :dst 2) ("alias")))
  (if (not (ir3-leaf-exists-p (first e)))
      (format t "~A: not on this generation~%" (first e))
      (let ((leaf (ir3-leaf (first e))) (w (apply #'ir3-encode-ct (first e) (rest e))))
        (format t "~A: ~8,'0X_~8,'0X, fields ~{~{~A=~D~}~^ ~}~%" (first e) (ldb (byte 32 32) w) (ldb (byte 32 0) w)
                (remove-if (lambda (f) (= (second f) 0)) (ir3-fields-ct leaf w))))))
