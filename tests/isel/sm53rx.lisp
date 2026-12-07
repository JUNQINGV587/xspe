;;;; sm53rx.lisp - SM53's run-time translator onto RDNA dwords for ROCm, made for the tests (lower_sm53rdna, isel_sm53rdna_gpu).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; DEFINE-RDNA-TRANSLATOR (src/isel/rdnaxl.lisp) on SM53 and the ROCm
;;;; host's tiles (:rdna-scalar), with the integer instructions that host
;;;; covers and EXIT; the ISA gives its decoder, its guard (SM53-GUARD: PT,
;;;; or a predicate of PR, which this translator refuses), its scheduling
;;;; words and its constant banks, as it gives them to SM53XL
;;;; (tests/isel/sm53xl.lisp). RX-PROGRAMS are the tests' programs: the
;;;; ones the translator must take (RX-MUST), one under a predicate, and
;;;; one for each other reason it can refuse.

(in-package :isel)

(define-rdna-translator sm53rx :isa isa.sm53::sm53
  :decode isa.sm53::sm53-decode :guard isa.sm53::sm53-guard :skip isa.sm53::sm53-sched-p
  :ends (isa.sm53::exit)
  :arrays ((isa.sm53::*sm53-cb* :bank-words 16384))
  :names (isa.sm53::exit isa.sm53::mov-r isa.sm53::mov-c isa.sm53::mov32i isa.sm53::iadd-r isa.sm53::iadd-c
          isa.sm53::iadd32i isa.sm53::iadd3-r isa.sm53::lop32i isa.sm53::sel-r isa.sm53::sel-c isa.sm53::imnmx-r
          isa.sm53::shl-i isa.sm53::shr-i isa.sm53::imul-r isa.sm53::imad-r isa.sm53::icmp-r isa.sm53::pset))

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun rx-program (items)
    "ITEMS ((name field value ...) ...) laid out from word 0, a scheduling word before each three
     (SM53-PROGRAM) -> the words"
    (coerce (isa.sm53::sm53-program (mapcar (lambda (it) (cons (intern (symbol-name (car it)) :isa.sm53) (cdr it))) items))
            'list))

  (defun rx-programs ()
    "(name . items): straight-line integer programs"
    '(("rdna-alu"
       (mov32i :rd 3 :imm32 #x12345678)
       (iadd-r :rd 4 :ra 1 :rb 2)
       (iadd32i :rd 5 :ra 4 :imm32 #xFFFFFF00)
       (iadd-r :rd 6 :ra 1 :rb 2 :avg 1)
       (iadd3-r :rd 7 :ra 1 :rb 2 :rc 3)
       (lop32i :rd 9 :ra 2 :imm32 #x00FF00FF :op 0)
       (mov-r :rd 11 :rb 10 :mask 15)
       (shl-i :rd 12 :ra 1 :imm 40 :w 0)
       (shl-i :rd 13 :ra 1 :imm 7 :w 1)
       (shr-i :rd 14 :ra 2 :imm 9 :w 1)
       (shr-i :rd 15 :ra 2 :imm 9 :w 0 :signed 1)
       (shr-i :rd 16 :ra 2 :imm 29 :w 0)
       (imul-r :rd 22 :ra 1 :rb 2)
       (imad-r :rd 23 :ra 1 :rb 2 :rc 3)
       (icmp-r :rd 27 :ra 1 :rb 2 :rc 3 :cmp 2)
       (imnmx-r :rd 28 :ra 1 :rb 2 :signed 1 :pred-s 7)
       (imnmx-r :rd 29 :ra 1 :rb 2 :signed 0 :pred-s 7)
       (iadd32i :rd 255 :ra 1 :imm32 5)
       (exit))
      ;; each write reads what the one before wrote; the last instruction's value is another's register
      ("rdna-chain"
       (iadd-r :rd 1 :ra 1 :rb 2)
       (imul-r :rd 2 :ra 1 :rb 1)
       (iadd3-r :rd 3 :ra 1 :rb 2 :rc 3)
       (imad-r :rd 1 :ra 2 :rb 3 :rc 1)
       (mov-r :rd 4 :rb 1 :mask 15)
       (exit))
      ("rdna-cbuf"
       (mov-c :rd 3 :cbuf-bank 0 :cbuf-offset 0 :mask 15)
       (mov-c :rd 4 :cbuf-bank 0 :cbuf-offset 100 :mask 15)
       (iadd-c :rd 5 :ra 1 :cbuf-bank 1 :cbuf-offset 8)
       (sel-c :rd 7 :ra 2 :cbuf-bank 1 :cbuf-offset 16 :pred-s 7)
       (exit))
      ;; selects on a predicate of PR and a PSET, under PT
      ("rdna-sel"
       (sel-r :rd 6 :ra 1 :rb 2 :pred-s 7)
       (sel-r :rd 7 :ra 1 :rb 2 :pred-s 7 :pred-s-not 1)
       (pset :rd 11 :pred-a 0 :pred-b 1 :bop-ab 0 :pred-c 7 :bop 0 :bf 0)
       (exit))
      ;; refused: an instruction under a predicate of PR (guard), no EXIT (open), a bank past 1 (range), an
      ;; instruction that is not one of the translator's (plan), an arithmetic SHR that wraps its count,
      ;; which the host has no plan for (plan, at its word)
      ("guard" (iadd-r :rd 4 :ra 1 :rb 2 :pred 0) (exit))
      ("open" (mov32i :rd 1 :imm32 1) (iadd-r :rd 2 :ra 1 :rb 1))
      ("range" (mov-c :rd 1 :cbuf-bank 2 :cbuf-offset 0 :mask 15) (exit))
      ("plan" (imul-r :rd 1 :ra 2 :rb 3) (lop-r :rd 8 :ra 1 :rb 2 :op 1) (exit))
      ("plan-fields" (shr-i :rd 14 :ra 2 :imm 9 :w 1 :signed 1) (exit))))

  (defun rx-must () '("rdna-alu" "rdna-chain" "rdna-cbuf" "rdna-sel")))
