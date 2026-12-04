;;;; mmu.lisp - VAX memory management: P0, P1 and S0 page tables of 512-byte pages, protection, the accesses of a body.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [VAXARM], "Memory Management" *(unverified: every fact of this file
;;;; is from memory)*. With MAPEN 0 a virtual address is the physical
;;;; address. With MAPEN 1 bits 31-30 choose the region and bits 29-9 are
;;;; the virtual page number (VPN), bits 8-0 the byte in the 512-byte page:
;;;;
;;;;   0 P0  VPN < P0LR, else a length violation; the PTE at the virtual
;;;;         address P0BR + 4 VPN (a system address)
;;;;   1 P1  VPN >= P1LR, else a length violation (P1 grows down); the PTE
;;;;         at P1BR + 4 VPN
;;;;   2 S0  VPN < SLR, else a length violation; the PTE at the physical
;;;;         address SBR + 4 VPN
;;;;   3     reserved: a length violation
;;;;
;;;; A process PTE's system address is translated through the system page
;;;; table as the hardware's own reference (no protection check); a length
;;;; violation or an invalid system PTE there is the fault of the access,
;;;; with the PTE reference bit.
;;;;
;;;; A PTE: V bit 31, PROT bits 30-27, M bit 26, PFN bits 20-0; the
;;;; physical address is PFN * 512 + the byte. The protection code is
;;;; checked first: an access the code does not allow to the mode is an
;;;; access control violation (ACV, SCB #x20), even when V is 0; then V 0 is
;;;; translation not valid (TNV, SCB #x24). A write sets M in the PTE. Both
;;;; faults push the virtual address and the fault parameter: bit 0 a length
;;;; violation, bit 1 a PTE reference, bit 2 a write or modify intent.
;;;;
;;;; The protection codes, the least privileged mode that may read and that
;;;; may write (K 0, E 1, S 2, U 3; - none):
;;;;
;;;;    0 NA -/-   2 KW K/K   3 KR K/-   4 UW U/U   5 EW E/E   6 ERKW E/K
;;;;    7 ER E/-   8 SW S/S   9 SREW S/E  10 SRKW S/K  11 SR S/-
;;;;   12 URSW U/S  13 UREW U/E  14 URKW U/K  15 UR U/-
;;;;
;;;; and code 1 is reserved: UNPREDICTABLE, refused. No translation buffer is
;;;; kept: each access reads the PTEs, which is what a VAX without stale TB
;;;; entries does (TBIA and TBIS have nothing to drop, sys.lisp).

(in-package :isa.vax)

(defconstant +unpred-prot+ 10)             ; protection code 1

;; the least privileged mode + 1 that may read (write) under code PROT, 0 none
(defconstant +prot-read+ #x4444333322241100)
(defconstant +prot-write+ #x0123012301240100)

;; the fault of a translation: BITS the parameter
(defmacro mm-fault (kind va bits)
  `(progn (setf (vax-eparam cpu) ,bits) (raise ,kind :address ,va) 0))

;; a physical access of N bits at PA: cut to the model's physical space
(defmacro phys-rd (n pa &environment env)
  (let ((pb (static-value '(model-value :pa-bits) env)))
    `(mem ,n ,(if (= pb 32) pa `(wrap ,pb ,pa)))))
(defmacro phys-wr (n pa v &environment env)
  (let ((pb (static-value '(model-value :pa-bits) env)))
    `(set-mem ,n ,(if (= pb 32) pa `(wrap ,pb ,pa)) ,v)))

;; the physical address of VA for an access of MODE (0-3), a write when WRT
;; is 1; a fault raises (ACV, TNV)
(defvaxfn translate ((va (unsigned-byte 32)) (mode (unsigned-byte 2)) (wrt (unsigned-byte 1)))
  (if (= (vax-mapen cpu) 0)
      va
      (let* ((region (bit-field va 30 2)) (vpn (bit-field va 9 21))
             (wbit (ash wrt 2)) (pte-pa 0))
        ;; where the PTE is
        (if (= region 2)
            (if (>= vpn (vax-slr cpu))
                (mm-fault :protection va (logior 1 wbit))
                (setq pte-pa (wrap 32 (+ (vax-sbr cpu) (* 4 vpn)))))
            (if (or (= region 3)
                    (if (= region 0) (>= vpn (vax-p0lr cpu)) (< vpn (vax-p1lr cpu))))
                (mm-fault :protection va (logior 1 wbit))
                ;; the process PTE's system address, through the system page table
                (let* ((pva (wrap 32 (+ (if (= region 0) (vax-p0br cpu) (vax-p1br cpu)) (* 4 vpn))))
                       (svpn (bit-field pva 9 21)))
                  (if (or (/= (bit-field pva 30 2) 2) (>= svpn (vax-slr cpu)))
                      (mm-fault :protection va (logior 3 wbit))
                      (let ((spte (phys-rd 32 (wrap 32 (+ (vax-sbr cpu) (* 4 svpn))))))
                        (if (= (bit-at spte 31) 0)
                            (mm-fault :page-fault va (logior 2 wbit))
                            (setq pte-pa (logior (ash (bit-field spte 0 21) 9) (bit-field pva 0 9)))))))))
        ;; the PTE: protection, then validity, then M on a write
        (let* ((pte (phys-rd 32 pte-pa)) (prot (bit-field pte 27 4))
               (lim (bit-field (if (= wrt 1) +prot-write+ +prot-read+) (* 4 prot) 4)))
          (cond ((= prot 1) (unpredictable +unpred-prot+) 0)
                ((> (+ mode 1) lim) (mm-fault :protection va wbit))
                ((= (bit-at pte 31) 0) (mm-fault :page-fault va wbit))
                (t
                 (when (and (= wrt 1) (= (bit-at pte 26) 0))
                   (phys-wr 32 pte-pa (logior pte (ash 1 26))))
                 (logior (ash (bit-field pte 0 21) 9) (bit-field va 0 9))))))))

;;; The accesses: M-READn (va mode) and M-WRITEn (va v mode). An access
;;; whose bytes cross a page boundary with MAPEN 1 is two accesses of half
;;; the width (each half translated); a write translates both halves before
;;; it writes either, so that a fault writes nothing.

(defmacro define-vax-access (n)
  (let ((rd (vax-fn-of "READ" n)) (wr (vax-fn-of "WRITE" n))
        (half (vax-fn-of "READ" (/ n 2))) (whalf (vax-fn-of "WRITE" (/ n 2))) (b (/ n 8)))
    `(progn
       (defvaxfn (,rd (unsigned-byte ,n)) ((va (unsigned-byte 32)) (mode (unsigned-byte 2)))
         ,(if (= n 8)
              `(let ((pa (mcall translate va mode 0)))
                 (exit-if-raised)
                 (phys-rd 8 pa))
              `(if (or (= (vax-mapen cpu) 0) (<= (+ (bit-field va 0 9) ,b) 512))
                   (let ((pa (mcall translate va mode 0)))
                     (exit-if-raised)
                     (phys-rd ,n pa))
                   (let ((lo (mcall ,half va mode)))
                     (exit-if-raised)
                     (let ((hi (mcall ,half (wrap 32 (+ va ,(/ b 2))) mode)))
                       (exit-if-raised)
                       (logior lo (ash hi ,(/ n 2))))))))
       (defvaxfn ,wr ((va (unsigned-byte 32)) (v (unsigned-byte ,n)) (mode (unsigned-byte 2)))
         ,(if (= n 8)
              `(let ((pa (mcall translate va mode 1)))
                 (exit-if-raised)
                 (phys-wr 8 pa v)
                 0)
              `(if (or (= (vax-mapen cpu) 0) (<= (+ (bit-field va 0 9) ,b) 512))
                   (let ((pa (mcall translate va mode 1)))
                     (exit-if-raised)
                     (phys-wr ,n pa v)
                     0)
                   (progn
                     (mcall translate va mode 1)
                     (exit-if-raised)
                     (mcall translate (wrap 32 (+ va ,(- b 1))) mode 1)
                     (exit-if-raised)
                     (mcall ,whalf va (wrap ,(/ n 2) v) mode)
                     (mcall ,whalf (wrap 32 (+ va ,(/ b 2))) (bit-field v ,(/ n 2) ,(/ n 2)) mode)
                     0)))))))

(define-vax-access 8)
(define-vax-access 16)
(define-vax-access 32)
(define-vax-access 64)
(define-vax-access 128)

;; may MODE access the BYTES at VA (WRT 1 a write)? 1 or 0, without a fault:
;; PROBER and PROBEW [VAXARM], "PROBE" *(unverified)*: the protection of the
;; first and last byte; a length violation or an invalid PTE of the
;; process page table is still the access's fault (TNV and the length
;; violation are not what PROBE tests)
(defvaxfn (probe-ok (unsigned-byte 1)) ((va (unsigned-byte 32)) (mode (unsigned-byte 2)) (wrt (unsigned-byte 1)))
  (if (= (vax-mapen cpu) 0)
      1
      (let ((region (bit-field va 30 2)) (vpn (bit-field va 9 21)) (pte-pa 0))
        (if (= region 2)
            (if (>= vpn (vax-slr cpu))
                (mm-fault :protection va (logior 1 (ash wrt 2)))
                (setq pte-pa (wrap 32 (+ (vax-sbr cpu) (* 4 vpn)))))
            (if (or (= region 3) (if (= region 0) (>= vpn (vax-p0lr cpu)) (< vpn (vax-p1lr cpu))))
                (mm-fault :protection va (logior 1 (ash wrt 2)))
                (let* ((pva (wrap 32 (+ (if (= region 0) (vax-p0br cpu) (vax-p1br cpu)) (* 4 vpn))))
                       (svpn (bit-field pva 9 21)))
                  (if (or (/= (bit-field pva 30 2) 2) (>= svpn (vax-slr cpu)))
                      (mm-fault :protection va (logior 3 (ash wrt 2)))
                      (let ((spte (phys-rd 32 (wrap 32 (+ (vax-sbr cpu) (* 4 svpn))))))
                        (if (= (bit-at spte 31) 0)
                            (mm-fault :page-fault va (logior 2 (ash wrt 2)))
                            (setq pte-pa (logior (ash (bit-field spte 0 21) 9) (bit-field pva 0 9)))))))))
        (let* ((prot (bit-field (phys-rd 32 pte-pa) 27 4))
               (lim (bit-field (if (= wrt 1) +prot-write+ +prot-read+) (* 4 prot) 4)))
          (if (= prot 1)
              (progn (unpredictable +unpred-prot+) 0)
              (b2i (<= (+ mode 1) lim)))))))
