;;;; rspprog.lisp - RSP programs assembled from the description and run to BREAK, evaluated and lowered to C.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The same file is evaluated (mips_rspprog: ctil --eval, run.lisp calls
;;;; main) and lowered (lower_mips_rspprog): both print the same, and the
;;;; values are checked against [AETHER64]'s tests/test_rsp.c, whose
;;;; directed programs these are (test_rsp_jit_loop, test_rsp_jit_branches,
;;;; test_rsp_jit_wrap: the same instructions, the same expected registers
;;;; and pc). A last program runs the vector unit (VMULF, VMACF, VADD,
;;;; VRCP/VRCPH/VRCPL, LQV, SQV, SSV, MFC2, CFC2) over data in DMEM; its
;;;; values are mips_rsp's.

(in-package :isa.mips)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun rsp-prog (program origin)
    "PROGRAM assembled for the RSP at ORIGIN, as (origin . words)"
    (cons origin (mips-assemble :rsp program origin))))

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defvar *progs* nil "((name pair ...) ...): each program's (offset word) pairs, in order")
  (defun add-prog (name parts)
    "assemble PARTS, each (origin program), as program NAME; -> its number"
    (let ((pairs (loop for (origin program) in parts
                       append (let ((p (rsp-prog program origin)))
                                (loop for w in (cdr p) for i from 0
                                      append (list (logand (+ (car p) (* 4 i)) #xFFC) w))))))
      (if (assoc name *progs*)
          (setf (cdr (assoc name *progs*)) pairs)
          (setq *progs* (append *progs* (list (cons name pairs)))))
      (position name *progs* :key #'car))))

(defmacro defprog (name &rest parts)
  "NAME a constant, the number of the program made of PARTS"
  `(defconstant ,name (add-prog ',name ',parts)))

;; test_rsp_jit_loop: "r[2] == 5050, pc == 0x01C"
(defprog +loop+
  (0 ((addi 1 0 100) (addi 2 0 0)
      top (add 2 2 1) (addi 1 1 -1) (bne 1 0 top) (sll 0 0 0)
      (break 0 0))))

;; test_rsp_jit_branches (its comments kept): r1 5, r2 018, r3 3, r4 41,
;; r5 051, r6 04C, r7 7, r8 8, r9 0, r10 068, r11 1, r12 0, r13 084, r14
;; 0A0, r15 0A0, r31 094, pc 0AC
(defprog +branches+
  (0 ((addi 1 0 -5)              ; 000
      (bltz 1 8)                 ; 004  taken, to 010
      (addi 1 1 10)              ; 008  its delay slot changes what it tested
      (addi 9 0 1)               ; 00C  skipped
      (bgezal 1 8)               ; 010  taken, to 01C; r31 = 018
      (addi 2 31 0)              ; 014  the delay slot sees the link
      (addi 9 9 2)               ; 018  skipped
      (jal #x30)                 ; 01C  r31 = 024
      (addi 3 0 3)               ; 020
      (j #x40)                   ; 024  where the call returns to
      (addi 4 4 1)               ; 028
      (break 0 0)                ; 02C
      (jr 31)                    ; 030
      (addi 4 0 40)              ; 034
      (break 0 0)                ; 038
      (break 0 0)                ; 03C
      (ori 5 0 #x50)             ; 040
      (jalr 6 5)                 ; 044  r6 = 04C; to 050
      (addi 5 5 1)               ; 048  after the target was read
      (break 0 0)                ; 04C
      (beq 0 0 4)                ; 050  always, to 058
      (addi 7 0 7)               ; 054
      (bne 0 0 12)               ; 058  never
      (addi 8 0 8)               ; 05C
      (bltzal 7 12)              ; 060  not taken, and links all the same
      (addi 10 31 0)             ; 064
      (blez 0 4)                 ; 068  taken, to 070
      (bgtz 7 8)                 ; 06C  a branch in a delay slot: to 078 after one instruction at 070
      (addi 11 11 1)             ; 070
      (addi 12 12 1)             ; 074  skipped
      (lui 31 #x8000)            ; 078
      (bltzal 31 8)              ; 07C  taken, to 088; r31 = 084
      (addi 13 31 0)             ; 080
      (break 0 0)                ; 084
      (lui 31 #x8000)            ; 088
      (bgezal 31 8)              ; 08C  not taken; r31 = 094
      (sll 0 0 0)                ; 090
      (ori 14 0 #xA4)            ; 094
      (jalr 14 14)               ; 098  to 0A4; r14 = 0A0
      (sll 0 0 0)                ; 09C
      (break 0 0)                ; 0A0
      (addi 15 14 0)             ; 0A4
      (break 0 0))))             ; 0A8

;; test_rsp_jit_wrap: "the program counter wraps from the end of IMEM to its
;; start": r1-r6 = 1-6, pc 004; then r1 11, r2 22, r3 33, pc 018
(defprog +wrap1+
  (#xFF0 ((addi 1 0 1)           ; FF0
          (addi 2 0 2)
          (beq 0 0 12)           ; FF8  to 008
          (addi 3 0 3)           ; FFC
          (break 0 0)            ; 000
          (break 0 0)
          (addi 4 0 4)           ; 008
          (j #xFE0)              ; 00C
          (addi 5 0 5)))
  (#xFE0 ((addi 6 0 6)           ; FE0
          (j #xFFC)              ; FE4  to FFC
          (sll 0 0 0)
          (break 0 0))))

(defprog +wrap2+
  (#xFF8 ((addi 1 0 11)          ; FF8
          (j #x10)               ; FFC  its delay slot is at 000
          (addi 2 0 22)          ; 000
          (break 0 0)
          (break 0 0)
          (break 0 0)
          (addi 3 0 33)          ; 010
          (break 0 0))))

;; the vector unit: DMEM 000-00F and 010-01F hold two vectors (main); v1
;; and v2 loaded with LQV (the second at a misaligned offset across 0FF0h's
;; end), VMULF, VMACF, VADD, a double-precision reciprocal, the results
;; stored with SQV and SSV, read back with MFC2 and CFC2
(defprog +vector+
  (0 ((lqv 1 0 0 0)              ; v1 <- DMEM 000
      (lqv 2 0 1 0)              ; v2 <- DMEM 010
      (vmulf 3 1 2 0)            ; v3 = v1 * v2 (fractions), acc
      (vmacf 4 1 2 8)            ; v4: acc + v1 * v2[0]
      (vadd 5 1 2 0)             ; v5 = v1 + v2 saturated
      (vrcph 6 0 1 1)            ; v6[0] <- DivOut; DivIn = v1[1]
      (vrcpl 6 1 1 2)            ; v6[1] <- the low half of 1 / (v1[1]:v1[2])
      (vrcph 6 2 0 0)            ; v6[2] <- its high half
      (sqv 3 0 2 0)              ; DMEM 020 <- v3
      (sqv 4 0 3 0)              ; DMEM 030 <- v4
      (sqv 5 0 4 0)              ; DMEM 040 <- v5
      (sqv 6 0 5 0)              ; DMEM 050 <- v6
      (addi 7 0 -1)              ; r7 = FFFFFFFFh: an SSV wrapping from DMEM's end
      (ssv 3 2 0 7)              ; DMEM FFF, 000 <- v3's lane 1
      (mfc2 8 4 6)               ; r8 = v4's lane 3, sign-extended
      (vsubc 9 1 2 0)            ; VCO from v1 - v2
      (cfc2 9 0)                 ; r9 = VCO
      (break 0 0))))

(defmacro define-prog-tables ()
  "*WORDS*: every program's (offset word) pairs; *BOUNDS*: program k's
   first pair and last pair + 1 at 2k, 2k + 1"
  (let* ((words (loop for p in *progs* append (cdr p)))
         (bounds (let ((at 0))
                   (loop for p in *progs*
                         append (list at (setq at (+ at (floor (length (cdr p)) 2))))))))
   `(progn
     (declaim (type (simple-array (unsigned-byte 32) (,(length words))) *words*)
              (type (simple-array (unsigned-byte 16) (,(length bounds))) *bounds*))
     (defparameter *words* (coerce ',words '(simple-array (unsigned-byte 32) (*))))
     (defparameter *bounds* (coerce ',bounds '(simple-array (unsigned-byte 16) (*)))))))
(define-prog-tables)

(defvar *cpu* (make-mips))
(declaim (type mips *cpu*))

(defun run-prog (k pc)
  "load program K into IMEM, run it from PC to BREAK, print the registers"
  (declare (type (unsigned-byte 8) k) (type (unsigned-byte 32) pc))
  (loop for i from (aref *bounds* (* 2 k)) below (aref *bounds* (+ (* 2 k) 1))
        do (mem-write 32 (+ +rsp-imem+ (aref *words* (* 2 i))) (aref *words* (+ (* 2 i) 1))))
  (dotimes (r 32) (setf (aref (mips-gpr *cpu*) r) 0))
  (rsp-set-pc *cpu* pc)
  (let ((n (rsp-run *cpu* #xFFFFFFFF 100000)))
    (host-write-string ": ran ")
    (host-write-dec n)
    (host-write-string " exc ")
    (host-write-dec (mips-exc *cpu*))
    (host-write-string " pc ")
    (host-write-hex (mips-pc *cpu*) 3)
    (host-newline)
    (dotimes (r 32)
      (unless (= (aref (mips-gpr *cpu*) r) 0)
        (host-write-string " r")
        (host-write-dec r)
        (host-write-string "=")
        (host-write-hex (aref (mips-gpr *cpu*) r) 8)))
    (host-newline)))

(defun show-dmem (from count)
  (declare (type (unsigned-byte 12) from count))
  (host-write-string " dmem ")
  (host-write-hex from 3)
  (host-write-string ":")
  (dotimes (i count)
    (when (= (logand i 1) 0) (host-write-string " "))
    (host-write-hex (mem-read 8 (+ +rsp-dmem+ (wrap 12 (+ from i)))) 2))
  (host-newline))

(define-entry main "main" ()
  (host-write-string "loop")
  (run-prog +loop+ 0)
  (host-write-string "branches")
  (run-prog +branches+ 0)
  (host-write-string "wrap1")
  (run-prog +wrap1+ #xFF0)
  (host-write-string "wrap2")
  (run-prog +wrap2+ #xFF8)
  ;; the vectors: v1 = 4000 C000 7FFF 8000 0001 FFFF 1234 0000, v2 = 4000 4000
  ;; 7FFF 8000 7FFF 7FFF 0002 FFFF
  (let ((v1 #x4000C0007FFF80000001FFFF12340000) (v2 #x400040007FFF80007FFF7FFF0002FFFF))
    (dotimes (i 16)
      (mem-write 8 (+ +rsp-dmem+ i) (ldb (byte 8 (* 8 (- 15 i))) v1))
      (mem-write 8 (+ +rsp-dmem+ 16 i) (ldb (byte 8 (* 8 (- 15 i))) v2))))
  (host-write-string "vector")
  (run-prog +vector+ 0)
  (show-dmem #x20 16)
  (show-dmem #x30 16)
  (show-dmem #x40 16)
  (show-dmem #x50 16)
  (show-dmem #xFFE 4))

#-ctil (main)
