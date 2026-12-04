;;;; ldm.lisp - AArch32 loads and stores of several registers: the Sail's execute functions, and A32's encodings of them.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; As int.lisp. The registers of the list go to (or come from) ascending
;;;; words from the start address, the lowest register at the lowest
;;;; address: Rn (IA), Rn + 4 (IB), Rn - 4n + 4 (DA), Rn - 4n (DB), n the
;;;; count. The Sail's loop over the list is unrolled when the body expands.
;;;; MemS: a start address not word-aligned raises :alignment (Arm ARM
;;;; G2.4.2, the multiple transfers), before anything is written. A load of
;;;; the pc is LoadWritePC; a write-back to a register the list loads is
;;;; UNKNOWN, (undefined 32); a store of the base after the list's lowest
;;;; register with write-back stores an UNKNOWN value.

(in-package :isa.a32)

(defmacro list-start (base count mode)
  (ecase mode
    (:ia base)
    (:ib `(wrap 32 (+ ,base 4)))
    (:da `(wrap 32 (+ (- ,base (* 4 ,count)) 4)))
    (:db `(wrap 32 (- ,base (* 4 ,count))))))
(defmacro list-wback (base count mode)
  (if (member mode '(:ia :ib)) `(wrap 32 (+ ,base (* 4 ,count))) `(wrap 32 (- ,base (* 4 ,count)))))

;; the address of a list's first word as the access uses it: ARMv5 and
;; ARMv6 with SCTLR.U 0 ignore bits 1-0 ([ARMARM5] A4.1.20: Memory[address
;; AND 0xFFFFFFFC]); the privileged models' (the a9's and a57's lists raise
;; :alignment instead, LDM-OP)
(defmacro list-address (start) `(logand ,start #xFFFFFFFC))

;; (list-aligned (addr) body...): BODY with ADDR a list's first address as
;; the access uses it: ARMv7 raises :alignment for one not word-aligned
;; (MemS); before ARMv7 its bits 1-0 are ignored (LIST-ADDRESS)
(defmacro list-aligned ((addr) &body body)
  (cond ((a32-has :armv7) `(if (/= (logand ,addr 3) 0) (raise :alignment) (progn ,@body)))
        ;; the arm11: SCTLR.U or A 1, :alignment (cp15.lisp)
        ((v6-align-p)
         `(if (and (/= (logand ,addr 3) 0) (= (logior (sctlr-u) (sctlr-a)) 1))
              (raise :alignment)
              (progn (setq ,addr (list-address ,addr)) ,@body)))
        (t `(progn (setq ,addr (list-address ,addr)) ,@body))))

;; (with-list-address (addr start) body...): BODY with ADDR the list's
;; first address, as LIST-ALIGNED gives it (SRS, RFE, LDM and STM (user
;; registers): priv.lisp)
(defmacro with-list-address ((addr start) &body body)
  (if (v6-align-p)
      `(let ((,addr ,start)) (list-aligned (,addr) ,@body))
      `(let ((,addr (list-address ,start))) ,@body)))

;; before ARMv7, LDM's write-back of a base the list loads: ARMv4 keeps the
;; loaded value; ARMv5 and ARMv6 write back where the base is the list's
;; only register or not its last ([SCARLETNX] src/nds/cpu/cpu.c for the
;; ARM9; the ARM7TDMI's from GBATEK *(unverified)*). A store of the base
;; that is not the list's lowest stores the written-back value *(unverified)*
(defmacro legacy-ldm-wback-p (list n)
  (if (a32-has :armv5t)
      `(or (= (bit-at ,list ,n) 0) (= ,list (ash 1 ,n)) (>= ,list (ash 2 ,n)))
      `(= (bit-at ,list ,n) 0)))

;;; ---- the execute functions ---------------------------------------------------------

;; LDM, LDMIB, LDMDA, LDMDB ([instrs32] LDM_Op_A ...): R0-R14 of the list,
;; then the pc; the write-back of Rn + or - 4n
(defmacro ldm-op (n registers wback mode)
  (let ((base (gensym "BASE")) (count (gensym "COUNT")) (addr (gensym "ADDR")) (list (gensym "LIST")))
    `(let* ((,list ,registers) (,base (r ,n)) (,count (popcnt 16 ,list)) (,addr (list-start ,base ,count ,mode)))
       (list-aligned (,addr)
         ,@(loop for i below 15
                 collect `(when (= (bit-at ,list ,i) 1)
                            (set-r ,i (mem 32 ,addr))
                            (setq ,addr (wrap 32 (+ ,addr 4)))))
         (when ,wback
           ,(if (a32-has :armv7)
                `(set-r ,n (if (= (bit-at ,list ,n) 0) (list-wback ,base ,count ,mode) (undefined 32)))
                `(when (legacy-ldm-wback-p ,list ,n) (set-r ,n (list-wback ,base ,count ,mode)))))
         (when (= (bit-at ,list 15) 1) (load-write-pc (mem 32 ,addr)))))))

;; STM, STMIB, STMDA, STMDB ([instrs32] STM_Op_A ...): R0-R14 of the list,
;; then the pc (PCStoreValue); the write-back of Rn + or - 4n
(defmacro stm-op (n registers wback mode)
  (let ((base (gensym "BASE")) (count (gensym "COUNT")) (addr (gensym "ADDR")) (list (gensym "LIST")))
    `(let* ((,list ,registers) (,base (r ,n)) (,count (popcnt 16 ,list)) (,addr (list-start ,base ,count ,mode)))
       (list-aligned (,addr)
         ,@(loop for i below 15
                 collect `(when (= (bit-at ,list ,i) 1)
                            (set-mem 32 ,addr (if (and (= ,i ,n) ,wback (/= ,i (ctz 16 ,list)))
                                                  ,(if (a32-has :armv7) '(undefined 32) `(list-wback ,base ,count ,mode))
                                                  (r ,i)))
                            (setq ,addr (wrap 32 (+ ,addr 4)))))
         (when (= (bit-at ,list 15) 1) (set-mem 32 ,addr (pc-store-value)))
         (when ,wback (set-r ,n (list-wback ,base ,count ,mode)))))))

;;; ---- A32 ------------------------------------------------------------------------------
;; Rn 15 and an empty list are UNPREDICTABLE, and so is a load with
;; write-back to a register of the list (before ARMv7, LEGACY-LDM-WBACK-P)
(defmacro ldm-a32 (mode)
  `(if (or (= rn 15) (= register-list 0)
           ,@(when (a32-has :armv7) '((and (= w 1) (= (bit-at register-list rn) 1)))))
       (raise :unpredictable)
       (ldm-op rn register-list (= w 1) ,mode)))
(defmacro stm-a32 (mode)
  `(if (or (= rn 15) (= register-list 0))
       (raise :unpredictable)
       (stm-op rn register-list (= w 1) ,mode)))
(defa32 ldm-a1 (ldm-a32 :ia))
(defa32 ldmib-a1 (ldm-a32 :ib))
(defa32 ldmda-a1 (ldm-a32 :da))
(defa32 ldmdb-a1 (ldm-a32 :db))
(defa32 stm-a1 (stm-a32 :ia))
(defa32 stmib-a1 (stm-a32 :ib))
(defa32 stmda-a1 (stm-a32 :da))
(defa32 stmdb-a1 (stm-a32 :db))
