;;;; state.lisp - RV64's architected state and the accessors every semantics body uses.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [RVUNPRIV] chapter 2.1 and 4: 32 integer registers x0-x31 of XLEN = 64
;;;; bits, "x0 is hardwired with all bits equal to 0", and the pc. The
;;;; state is the same whichever role the build gives RV64: a guest's
;;;; interpreter runs on it, and as a host each instruction's semantics is
;;;; still a function of it, which the tests run on sample values and isel
;;;; reads (docs/isa.md).
;;;;
;;;; x0: writes go through SET-GPR, which drops a write to x0, so that
;;;; (aref (rv64-x cpu) 0) stays 0 and a read of x0 is a plain read. Reads
;;;; and writes are spelled (gpr n) and (set-gpr n v): isel (CANON,
;;;; src/isel/match.lisp) reads (gpr n) as the register operand (:reg n).
;;;;
;;;; Memory: RISC-V is little-endian ([RVUNPRIV] 1.4, 2.6); the core's
;;;; guest memory (src/core/mem.lisp) is big-endian, so a little-endian
;;;; access is the byte swap of the core's (RV-LOAD, RV-STORE). Addresses
;;;; are taken modulo 2^32, the core's flat guest memory (a full 64-bit
;;;; address space is a machine's concern, not done yet). Instructions are
;;;; 32-bit little-endian words (RV64-FETCH, exec.lisp).

(in-package :isa.rv64)

(defisa rv64 :width 32 :endian :little :state rv64
  :doc "RISC-V RV64 (RV64I so far): the skeleton of a new ISA, docs/isa.md")

(defstruct (rv64 (:conc-name rv64-))
  (x (make-array 32 :element-type '(unsigned-byte 64) :initial-element 0)
   :type (simple-array (unsigned-byte 64) (32)))
  (pc 0 :type (unsigned-byte 64))       ; the instruction being executed
  (npc 0 :type (unsigned-byte 64))      ; the next one (a taken branch writes it)
  (exc 0 :type (unsigned-byte 8)))      ; a pending exception, polled by the run loop

;;; pending exceptions (rv64-exc)
(defconstant +exc-none+ 0)
(defconstant +exc-illegal+ 1)           ; no instruction of the description has this encoding

;;; registers: (gpr n) reads x[n]; (set-gpr n v) writes it unless n is 0
(defmacro gpr (n) `(aref (rv64-x cpu) ,n))
(defmacro set-gpr (n v) `(unless (= ,n 0) (setf (gpr ,n) ,v)))

;;; memory: N-bit little-endian accesses at address A (modulo 2^32)
(defmacro rv-load (n a) `(bswap ,n (mem-read ,n ,a)))
(defmacro rv-store (n a v) `(mem-write ,n ,a (bswap ,n (wrap ,n ,v))))

;;; immediates ([RVUNPRIV] 2.3, "Immediate Encoding Variants"): each is
;;; spelled from the encoding's fields, as riscv-opcodes names them
;; I-type: imm[11:0] in imm12
(defmacro i-imm () `(sext 12 imm12))
;; S-type: imm[11:5] in imm12hi, imm[4:0] in imm12lo
(defmacro s-imm () `(sext 12 (logior (ash imm12hi 5) imm12lo)))
;; B-type: imm[12|10:5] in bimm12hi, imm[4:1|11] in bimm12lo; imm[0] = 0
(defmacro b-imm ()
  `(sext 13 (logior (ash (bit-at bimm12hi 6) 12) (ash (bit-at bimm12lo 0) 11)
                    (ash (bit-field bimm12hi 0 6) 5) (ash (bit-field bimm12lo 1 4) 1))))

;;; control flow: the next instruction is at TARGET
(defmacro branch-to (target) `(setf (rv64-npc cpu) (wrap 64 ,target)))
