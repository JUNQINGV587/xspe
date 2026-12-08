;; A64 on the x86-64 table through the generic front (src/isel/front.lisp,
;; a64x86.lisp): its accesses in the wide space (DEFMEM :space 39), register
;; 31 as variants, NZCV written lazily. A sample of the instructions the tiles
;; cover today, each checked on samples and proved by SAT.
(in-package :isel)

(defun show (what r)
  (let ((*print-pretty* nil))
    (format t "~A: ~(~A~)~%" what (car r))))

;; 1. The wide space: the guest's address taken to the space's 39 bits, the
;;    host's access at the space's base; its bytes are not the flat memory's.
(show "a load in the wide space is the host's at the masked address"
      (prove-same '(wmem-read 64 (ldb (byte 39 0) (+ (:reg a) 8)))
                  '(x86-smem 64 (logand (wrap 64 (+ (:reg a) 8)) #x7FFFFFFFFF) :wide)))
(show "the same without the mask (false)"
      (prove-same '(wmem-read 64 (ldb (byte 39 0) (:reg a))) '(x86-smem 64 (wrap 64 (:reg a)) :wide)))
(show "the wide space is not the flat memory (false)"
      (prove-same '(wmem-read 8 (wrap 32 (:reg a))) '(le-mem 8 (wrap 32 (:reg a)))))
(show "a store in the wide space"
      (prove-store-same '(wmem-write 32 (ldb (byte 39 0) (:reg a)) (:reg b))
                        '(x86-sstore 32 (wrap 39 (:reg a)) (wrap 32 (:reg b)) :wide)))

;; 2. The plans the recompiler takes (*A64-X86-GROUPS*, src/rec/a64x86.lisp):
;;    loads and stores through the space, register 31 as its own variants (the
;;    zero register: no write, or a zero operand), branches as writes of npc; 8
;;    samples each, then every write proved. The search is kept in the build's
;;    search cache (PAIR-SEARCH).
(setq *a64-x86-tilings*
      (pair-search "A64 -> x86-64, isel_a64x86's instructions" (lambda () (a64-x86-search (a64-x86-names)))))
(print-a64-x86 8)
;; the 64-bit shifted-register sums' general variant (a static choice of the shift over a shift amount
;; that is a field) is unknown at the prover's budget and proved at 20 times it
(let ((*prove-budget* (* 20 *prove-budget*)))
  (print-a64-x86-proofs))
;; a plan proved against effects that are not the instruction's fails its samples, which run the
;; semantics: every variant the recompiler takes holds on each of 32
(let ((n 0) (bad 0))
  (dolist (x *a64-x86-tilings*)
    (dolist (v (cdr x))
      (incf n)
      (multiple-value-bind (ok k) (verify-a64-x86 (car x) v 32)
        (unless (= ok k)
          (incf bad)
          (format t "~(~A~) fails ~D of ~D samples~%" (car x) (- k ok) k)))))
  (format t "a64 -> x86-64: ~D variants, ~D fail a sample~%" n bad))

;; 3. NZCV stays lazy: a variant with its flags dead keeps only its other
;;    writes, and a block's liveness says where they are dead.
(let ((isa 'isa.a64::a64) (host (isel-host :x86)) (*print-pretty* nil))
  (dolist (v (cdr (assoc 'isa.a64::ands-log-shift-64 *a64-x86-tilings*)))
    (let ((dead (variant-for-live-flags isa host v nil)))
      (format t "ands when~{ ~S~}: cost ~D with NZCV live, ~D dead (writes left:~{ ~S~})~%"
              (subseq (second v) 0 (min 3 (length (second v)))) (first v) (first dead) (mapcar #'car (third dead)))))
  (let ((block (mapcar (lambda (n) (find-insn isa n))
                       '(isa.a64::ands-log-shift-64 isa.a64::orr-log-shift-64 isa.a64::ands-log-shift-64 isa.a64::b-cond))))
    (multiple-value-bind (reads writes clobbers) (guest-insn-flag-info isa (first block))
      (format t "ands: reads ~S, writes ~S, overwrites ~S~%" reads writes clobbers))
    (multiple-value-bind (reads writes clobbers) (guest-insn-flag-info isa (fourth block))
      (format t "b.cond: reads ~S, writes ~S, overwrites ~S~%" reads writes clobbers))
    (format t "ands orr ands b.cond, flags live after each: ~S~%" (block-live-flags isa block :exit-live nil))))

;; 4. Mutants: one instruction's plan against another's meaning must be refuted.
(dolist (m '((isa.a64::ldr-64-uimm . isa.a64::ldrsw-uimm) (isa.a64::str-64-uimm . isa.a64::str-32-uimm)
             (isa.a64::cbz-64 . isa.a64::cbnz-64) (isa.a64::movz-64 . isa.a64::movk-64)
             (isa.a64::add-advsimd-single-simd . isa.a64::sub-advsimd-single-simd)
             (isa.a64::cmgt-advsimd-reg-int-simd . isa.a64::cmhi-advsimd-int-simd)))
  (let ((v (second (assoc (car m) *a64-x86-tilings*))))
    (format t "~(~A~)'s plan as ~(~A~): ~(~A~)~%" (car m) (cdr m) (car (prove-a64-variant (cdr m) v)))))

;; 5. Two stores (STP): one store's place hid the other's, so a plan of the second store alone was proved;
;;    the front refuses such an instruction, and it runs in the interpreter
(format t "stp-64-off: ~D variants~%" (length (cdr (first (a64-x86-search '(isa.a64::stp-64-off))))))

;; 6. The 64-bit arrangements (src/isel/match.lisp, VLANES-LE): a map of fewer lanes than the 128-bit
;;    register it is written to holds is the low bits of the whole register's map, which the lane tiles
;;    take; one written to a 64-bit register stays as written, and so does one whose body writes.
(let ((*isa-context* 'isa.a64::a64) (*print-pretty* nil)
      (lanes '(vlanes-le 16 4 (i) (logxor (lane-le 16 (reg isa.a64::vreg isa.a64::rn) i) 1))))
  (format t "four halfwords into a V register: ~S~%" (canon `(set-reg isa.a64::vreg isa.a64::rd ,lanes)))
  (format t "the same into an X register: ~S~%" (canon `(set-reg isa.a64::gpr isa.a64::rd ,lanes)))
  ;; (its operator alone: the write of QC binds a variable CANON names anew at each reading)
  (format t "four that set FPSR.QC, into a V register: ~S~%"
          (first (third (canon '(set-reg isa.a64::vreg isa.a64::rd
                                 (vlanes-le 16 4 (i) (progn (set-reg-field isa.a64::fpsr isa.a64::qc 1) i))))))))

;; 7. The lane alternatives of MAX, MIN, ABS and the negation (src/isel/x86vec.lisp, X86-LANE-ALTERNATIVES),
;;    each an identity of a lane's bits, here at 8 bits; and one that is not.
(show "a lane's signed maximum is the operand its comparison takes"
      (prove-same '(wrap 8 (max (sext 8 (:reg a)) (sext 8 (:reg b))))
                  '(wrap 8 (if (> (sext 8 (:reg a)) (sext 8 (:reg b))) (:reg a) (:reg b)))))
(show "an unsigned minimum likewise"
      (prove-same '(wrap 8 (min (wrap 8 (:reg a)) (wrap 8 (:reg b))))
                  '(wrap 8 (if (< (wrap 8 (:reg a)) (wrap 8 (:reg b))) (:reg a) (:reg b)))))
(show "a lane's absolute value is the greater of the lane and its negation, compared as lanes"
      (prove-same '(wrap 8 (abs (sext 8 (:reg a))))
                  '(wrap 8 (if (> (sext 8 (:reg a)) (sext 8 (wrap 8 (- 0 (:reg a))))) (:reg a) (- 0 (:reg a))))))
(show "a signed absolute difference is the maximum less the minimum"
      (prove-same '(wrap 8 (abs (- (sext 8 (:reg a)) (sext 8 (:reg b)))))
                  '(wrap 8 (- (if (> (sext 8 (:reg a)) (sext 8 (:reg b))) (:reg a) (:reg b))
                              (if (< (sext 8 (:reg a)) (sext 8 (:reg b))) (:reg a) (:reg b))))))
(show "the negation of a sign-extended lane is 0 less the lane"
      (prove-same '(wrap 8 (- (sext 8 (:reg a)))) '(wrap 8 (- 0 (:reg a)))))
(show "the absolute value is not the lane where it is negative (false)"
      (prove-same '(wrap 8 (abs (sext 8 (:reg a)))) '(wrap 8 (:reg a))))
