;;;; mipsi386.lisp - 32-bit MIPS (the R3000A) and the VR4300 on IA-32: each model's coverings, verified and proved.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The pair of a 32-bit MIPS guest with the IA-32 host (i386.lisp): for
;;;; each guest instruction with one GPR result, or a store and nothing
;;;; else (guest-mips.lisp), the guest side gives the expression to cover in
;;;; the host's terms, the generic matcher covers it with the tiles of the
;;;; build's i386 model, priced by its cost model, and
;;;;
;;;;  - VERIFY-MIPS-I386 runs the guest instruction (its interpreter
;;;;    function) and the plan (the tiles' bodies) on random registers,
;;;;    fields and memory, and compares, the trap conditions too;
;;;;  - PROVE-MIPS-I386 proves the plan equal to what the instruction writes
;;;;    as symexec finds it (prove.lisp: SAT), for every value of its
;;;;    registers, fields and memory.
;;;;
;;;; The host's terms. A guest register is a host register holding its low
;;;; 32 bits: the R3000A's registers are 32 bits [R3000A] (its state's slot
;;;; is wider, the R5900 sharing the struct). A guest read of register r is
;;;; (wrap 32 (:reg r)), (:reg r) then a 32-bit leaf; a result is written as
;;;; (wrap 32 v). The proof checks this view: it compares the plan, its
;;;; registers read as (wrap 32 x), with the guest's own expression, which
;;;; reads the whole slot. Memory: the guest's accesses as the host's
;;;; (HOST-MEMORY-MODEL), at the offsets of the build's host map, which the
;;;; guest's semantics already hold (i386.lisp's header).
;;;;
;;;; Loads, the load delay and traps are as on the R5900 host
;;;; (mipsmips.lisp's header): the plan is the value the load delivers, a
;;;; translator places it after the next instruction; a trap condition is
;;;; part of the plan, tested before it.

(in-package :isel)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (export '(mips-i386-tilings verify-mips-i386 prove-mips-i386 print-mips-i386))

  (defun mips-i386-host (e insn)
    "E, a value or a store of R3000A instruction INSN, in the host's terms
     (header)"
    (let* ((regs (loop for f in (insn-fields insn)
                       collect (cons (list :reg (first f)) `(wrap 32 (:reg ,(first f))))))
           (x (host-memory-model (sublis regs e :test #'equal) (isel-host :i386) (insn-isa insn))))
      (if (and (consp x) (eq (car x) 'le-store))
          (list (first x) (second x) (mips-normal (third x) insn 32)
                (mips-normal `(wrap ,(second x) ,(fourth x)) insn 32))
          (mips-normal `(wrap 32 ,x) insn 32))))

  (defun mips-i386-result (insn)
    "-> the register field written (nil for a store), the value and the trap
     conditions in the host's terms; nil when INSN has no such result"
    (multiple-value-bind (dest e traps ok) (mips-guest-raw insn)
      (when ok
        (values dest (mips-i386-host e insn)
                (mapcar (lambda (tr) (mips-normal (sublis (loop for f in (insn-fields insn)
                                                                     collect (cons (list :reg (first f))
                                                                                   `(wrap 32 (:reg ,(first f)))))
                                                               `(b2i ,tr) :test #'equal)
                                                       insn 32))
                        traps)))))

  (defun mips-i386-tilings (guest)
    "for each instruction of the 32-bit MIPS model GUEST with one GPR result,
     or a store and nothing else: (name cost plan dest guards traps), cost
     and plan nil when the build model's tiles cover none"
    (insn-pair-tilings guest (isel-host :i386) :result #'mips-i386-result
                       :uwidth (lambda (insn) (mips-uwidth insn 32)) :static-fields t))

  (defun verify-mips-i386 (guest name plan dest traps samples)
    "VERIFY-INSN-PAIR of GUEST instruction NAME's PLAN, a guest register held
     as its low 32 bits"
    (verify-insn-pair guest (isel-host :i386) name plan dest traps samples
                      :image (lambda (v) (ldb (byte 32 0) v))))

  (defun prove-mips-i386 (guest tilings)
    "((name status microseconds) ...): each plan of TILINGS proved equal to
     the value GUEST's instruction writes (its load's value in flight; the
     trap conditions apart) as symexec finds it"
    (loop for (name cost plan dest) in tilings
          when plan
            collect (multiple-value-bind (r us)
                        (timed
                          (let ((insn (find-insn guest name)))
                            (prove-write (if dest (list :gpr dest) '(:store))
                                         (nth-value 1 (mips-guest-raw insn))
                                         plan :host (isel-host :i386)
                                         :fields (mips-field-widths insn)
                                         :isa guest)))
                      (list name r us))))

  (defun print-mips-i386 (guest &optional (samples 0))
    "every plan of GUEST on the build's i386 model, verified on SAMPLES random
     inputs, then proved; the forms the plans hold, each checked against the
     model"
    (let ((ts (mips-i386-tilings guest)) (*print-pretty* nil) (forms nil))
      (format t "~(~A~) -> i386 (~(~A~), cost model ~(~A~)): ~D tiles~%"
              guest (isa.i386::i386-model) *cost-cpu* (length (i386-tiles)))
      (dolist (x ts)
        (when (second x)
          (dolist (f (i386-plan-forms (third x))) (pushnew f forms))
          (format t "~(~A~) [~D]~{ ~(~A~)~}~@[ unless~{ ~(~A~)~}~]~@[ verified ~A~]~%"
                  (first x) (second x) (plan-ssa (third x))
                  (mapcar (lambda (tr) (if (and (consp tr) (eq (car tr) 'b2i)) (second tr) tr)) (sixth x))
                  (and (> samples 0)
                       (format nil "~D/~D" (verify-mips-i386 guest (first x) (third x) (fourth x) (sixth x) samples)
                               samples)))))
      (format t "~(~A~): ~D instructions with one GPR result or a store, ~D covered~%"
              guest (length ts) (count-if #'second ts))
      (format t "not covered:~{ ~(~A~)~}~%" (mapcar #'first (remove-if #'second ts)))
      (prove-report (format nil "~(~A~) -> i386 (~(~A~))" guest (isa.i386::i386-model)) (prove-mips-i386 guest ts))
      (setq forms (sort forms #'string< :key #'symbol-name))
      (format t "forms of the plans:~{ ~(~A~)~}~%" forms)
      (format t "forms the model ~(~A~) has not:~{ ~(~A~)~}~%" (isa.i386::i386-model)
              (remove-if (lambda (f) (isa.i386::i386-form-in-model-p (isa.i386::i386-form f))) forms))))

  ;; ---- the VR4300: 64-bit registers in two halves ------------------------------------
  ;; A VR4300 GPR is 64 bits [VR4300] and the host's registers 32: guest
  ;; register g is two places of 32 bits, (:reg g) its low half and (:reg
  ;; (+ 32 g)) its high half (the recompiler's GPR numbers 0-63, its state's
  ;; two words of the slot). The guest's (:reg f) is, in the host's terms,
  ;;
  ;;   (logior (wrap 32 (:reg f)) (ash (wrap 32 (:reg (+ 32 f))) 32))
  ;;
  ;; and what an instruction writes, V (64 bits), is two writes: the low
  ;; half (wrap 32 V) to (:gpr rd), the high half (wrap 32 (ash V -32)) to
  ;; (:gpr (+ 32 rd)). Every plan runs before any write (src/rec/gen.lisp),
  ;; so the two halves read the registers as the instruction found them.
  ;;
  ;; The fact "high = the sign of low". Most VR4300 instructions are 32-bit
  ;; ones, which write (sext 32 x): their high half is the low half's bit 31
  ;; repeated. Where the prover shows that (for every value of the
  ;; registers and fields, VR4300-SEXT-P), the high half is written after
  ;; the low one, from it: a write to (:gpr-then (+ 32 rd)), its plan the
  ;; cover of (wrap 32 (ash (sext 32 (wrap 32 (:reg rd))) -31)), one SAR
  ;; r32, 31 of the new low half. The proof of that plan puts the guest's
  ;; low half in place of (:reg rd).

  (defun vr4300-halves (insn)
    "((guest (:reg f)) . f's value from its halves) for each register field
     of INSN: the proof's view of a guest register"
    (loop for f in (insn-fields insn)
          collect (cons (list :reg (first f))
                        `(logior (wrap 32 (:reg ,(first f))) (ash (wrap 32 (:reg (+ 32 ,(first f)))) 32)))))

  (defun vr4300-sext-p (insn e)
    "is the high half of E, a value VR4300 instruction INSN writes, its low
     half's sign, for every value of the registers and fields (proved)?"
    (eq (car (prove-same `(wrap 32 (ash (wrap 64 ,e) -32)) `(wrap 32 (ash (sext 32 (wrap 32 ,e)) -32))
                         :fields (mips-field-widths insn)
                         :isa (insn-isa insn)))
        :proved))

  ;; The halves of a 64-bit value: exact identities of two's complement
  ;; arithmetic on (hi * 2^32 + lo), the carry of a sum the unsigned
  ;; compare of the low sum with an addend [HACKER] 2-16; a shift by a
  ;; static amount K a static choice on K < 32 (the cover decides it when
  ;; the instruction is translated). The prover checks each plan against
  ;; the guest's own expression, so a wrong identity here is refuted, not
  ;; emitted.

  (defun vr4300-split (x)
    "-> the low and high halves (expressions of 32-bit values, not wrapped)
     of X, a 64-bit value of the guest's terms whose registers are (:reg
     f); nil when X has a form this does not split"
    (labels ((z (e)
               ;; E with the zeros the identities leave dropped: x | 0, x ^ 0
               ;; are x, x & 0 and a shift of 0 are 0
               (cond ((atom e) e)
                     ((eq (car e) 'quote) e)
                     (t (let ((e (cons (car e) (mapcar #'z (cdr e)))))
                          (cond ((and (member (car e) '(logior logxor)) (member 0 (cdr e)))
                                 (let ((rest (remove 0 (cdr e))))
                                   (cond ((null rest) 0) ((null (cdr rest)) (car rest)) (t (cons (car e) rest)))))
                                ((and (eq (car e) 'logand) (member 0 (cdr e))) 0)
                                ((and (member (car e) '(ash wrap)) (eql (if (eq (car e) 'ash) (second e) (third e)) 0)) 0)
                                (t e))))))
             (w (e) (z `(wrap 32 ,e)))
             (cmp (c)
               ;; a comparison of 64-bit values as one of their halves: = and
               ;; /= half by half; > <= >= as < with the operands swapped or
               ;; the result inverted
               (cond
                 ((and (consp c) (member (car c) '(= /=)) (= (length c) 3))
                  (let ((sa (split (second c))) (sb (split (third c))))
                    (when (and sa sb)
                      (if (eq (car c) '=)
                          `(logand (b2i (= ,(w (first sa)) ,(w (first sb)))) (b2i (= ,(w (second sa)) ,(w (second sb)))))
                          `(logior (b2i (/= ,(w (first sa)) ,(w (first sb)))) (b2i (/= ,(w (second sa)) ,(w (second sb)))))))))
                 ((and (consp c) (eq (car c) '>) (= (length c) 3)) (cmp `(< ,(third c) ,(second c))))
                 ((and (consp c) (eq (car c) '<=) (= (length c) 3))
                  (let ((x (cmp `(< ,(third c) ,(second c))))) (and x `(logxor ,x 1))))
                 ((and (consp c) (eq (car c) '>=) (= (length c) 3))
                  (let ((x (cmp `(< ,(second c) ,(third c))))) (and x `(logxor ,x 1))))
                 (t (lt c))))
             (lt (c)
               (when (and (consp c) (eq (car c) '<) (= (length c) 3))
                 (let* ((a (second c)) (b (third c))
                        (signed (or (and (consp a) (eq (car a) 'sext) (eql (second a) 64))
                                    (and (consp b) (eq (car b) 'sext) (eql (second b) 64))))
                        (sa (split a)) (sb (split b)))
                   (when (and sa sb)
                     (destructuring-bind (al ah) sa
                       (destructuring-bind (bl bh) sb
                         ;; as a value: (b2i (or p (and q r))) is (logior (b2i p) (logand (b2i q) (b2i r)))
                         `(logior (b2i ,(if signed `(< (sext 32 ,(w ah)) (sext 32 ,(w bh))) `(< ,(w ah) ,(w bh))))
                                  ;; no 32-bit value is below 0 unsigned
                                  (logand (b2i (= ,(w ah) ,(w bh)))
                                          ,(if (eql (w bl) 0) 0 `(b2i (< ,(w al) ,(w bl))))))))))))
             (split (x)
               (cond
                 ((and (consp x) (eq (car x) :reg))
                  (list `(wrap 32 ,x) `(wrap 32 (:reg (+ 32 ,(second x))))))
                 ((static-p x)
                  (multiple-value-bind (lo hi) (const-range x)
                    (list (w x) (cond ((and lo (>= lo 0) (< hi (ash 1 32))) 0)
                                      ((and lo (>= lo (- (ash 1 31))) (< hi 0)) #xFFFFFFFF)
                                      ;; within 32 bits signed: the high half is the low one's sign
                                      ((and lo (>= lo (- (ash 1 31))) (< hi (ash 1 31)))
                                       (w `(ash (sext 32 ,(w x)) -31)))
                                      (t (w `(ash ,x -32)))))))
                 ((atom x) nil)
                 ((and (eq (car x) 'wrap) (eql (second x) 64)) (split (third x)))
                 ((and (eq (car x) 'sext) (eql (second x) 64)) (split (third x)))
                 ((and (eq (car x) 'wrap) (integerp (second x)) (<= (second x) 32))
                  (let ((a (split (third x)))) (and a (list `(wrap ,(second x) ,(first a)) 0))))
                 ;; a narrower sign extension: the low half's, the high half its sign
                 ((and (eq (car x) 'sext) (integerp (second x)) (< (second x) 32))
                  (let ((a (split (third x))))
                    (and a (let ((lo (w `(sext ,(second x) ,(first a)))))
                             (list lo (w `(ash (sext 32 ,lo) -31)))))))
                 ((and (eq (car x) 'sext) (eql (second x) 32))
                  (let ((a (split (third x))))
                    (and a (list (w (first a)) (w `(ash (sext 32 ,(w (first a))) -32))))))
                 ((member (car x) '(logand logior logxor))
                  (let ((parts (mapcar #'split (cdr x))))
                    (and (every #'identity parts)
                         (list (cons (car x) (mapcar #'first parts)) (cons (car x) (mapcar #'second parts))))))
                 ((eq (car x) 'lognot)
                  (let ((a (split (second x)))) (and a (list (w `(lognot ,(first a))) (w `(lognot ,(second a)))))))
                 ((and (eq (car x) '+) (= (length x) 3))
                  (let ((a (split (second x))) (b (split (third x))))
                    (when (and a b)
                      (let ((lo (w `(+ ,(w (first a)) ,(w (first b))))))
                        (list lo (w `(+ ,(w (second a)) ,(w (second b)) (b2i (< ,lo ,(w (first a)))))))))))
                 ((and (eq (car x) '-) (= (length x) 3))
                  (let ((a (split (second x))) (b (split (third x))))
                    (when (and a b)
                      (list (w `(- ,(w (first a)) ,(w (first b))))
                            (w `(- ,(w (second a)) ,(w (second b)) (b2i (< ,(w (first a)) ,(w (first b))))))))))
                 ((and (eq (car x) 'ash) (static-p (third x)))
                  (let* ((k (third x)) (y (second x))
                         (signed (and (consp y) (eq (car y) 'sext) (eql (second y) 64)))
                         (a (split y)))
                    (when a
                      (destructuring-bind (al ah) (list (w (first a)) (w (second a)))
                        (let ((h (if signed `(sext 32 ,ah) ah)))
                          ;; the four cases of K, a static choice unless K's
                          ;; range (its fields') is within one of them
                          (flet ((case4 (left-lt left-ge right-gt right-le)
                                   (multiple-value-bind (lo hi)
                                       (if (and (consp k) (eq (car k) '-) (= (length k) 2))
                                           (multiple-value-bind (l h) (const-range (second k))
                                             (and l (values (- h) (- l))))
                                           (const-range k))
                                     ;; K = 0 is either shift's: both give the halves as they are
                                     (cond ((and lo (>= lo 0) (< hi 32)) left-lt)
                                           ((and lo (>= lo 32)) left-ge)
                                           ((and lo (> lo -32) (<= hi 0)) right-gt)
                                           ((and lo (<= hi -32)) right-le)
                                           (t `(if (>= ,k 0)
                                                   (if (< ,k 32) ,left-lt ,left-ge)
                                                   (if (> ,k -32) ,right-gt ,right-le)))))))
                            (list (case4 (w `(ash ,al ,k)) 0
                                         (w `(logior (ash ,al ,k) (ash ,ah (+ 32 ,k)))) (w `(ash ,h (+ 32 ,k))))
                                  (case4 (w `(logior (ash ,ah ,k) (ash ,al (- ,k 32)))) (w `(ash ,al (- ,k 32)))
                                         (w `(ash ,h ,k)) (w `(ash ,h -32))))))))))
                 ((eq (car x) 'b2i)
                  (let ((c (cmp (second x)))) (and c (list c 0))))
                 (t nil))))
      (let ((h (split x))) (and h (mapcar #'z h)))))

  ;; The VR4300's terms on IA-32 (DEFINE-MIPS-REC-HOST, guest-mips.lisp): a
  ;; value written as its halves (VR4300-SPLIT), the high one from the new
  ;; low one where the prover shows it is its sign; a branch's condition and
  ;; a trap's, 0 or 1, as the low half's; a load's address as its low half
  ;; and the base's guard (below), the loaded word as two registers, (:reg
  ;; +LOADED-REG+) its low half and (:reg +LOADED-HIGH-REG+) its high half (a
  ;; doubleword's).
  (defun vr4300-i386-value (insn dest e)
    "the writes of E, the 64-bit value INSN writes to GPR field DEST, as
     its halves; nil when VR4300-SPLIT does not split it"
    (let ((halves (vr4300-split e)))
      (when halves
        (list (cons (list :gpr dest) (mips-normal `(wrap 32 ,(first halves)) insn 32))
              (if (vr4300-sext-p insn e)
                  (cons (list :gpr-then `(+ 32 ,dest))
                        (mips-normal `(wrap 32 (ash (sext 32 (wrap 32 (:reg ,dest))) -31)) insn 32))
                  (cons (list :gpr `(+ 32 ,dest)) (mips-normal `(wrap 32 ,(second halves)) insn 32)))))))

  (defun vr4300-base-guard (f)
    "1 when register F is a negative sign-extended 32-bit value (its high
     half all ones, its low half's bit 31 set): then an address F + a
     16-bit offset whose low half has bit 31 set (a KSEG0 or KSEG1 one) has
     the high half all ones, a sign-extended 32-bit address (the :check
     below proves it); 0 sends the access the interpreter's way"
    `(b2i (= (wrap 32 (logand (:reg (+ 32 ,f)) (wrap 32 (ash (sext 32 (wrap 32 (:reg ,f))) -31)))) #xFFFFFFFF)))

  (define-mips-rec-host :i386 :vr4300
    :title (lambda () (format nil "i386 (~(~A~))" (isa.i386::i386-model)))
    :note "registers as 32-bit halves"
    :bits 32
    :value #'vr4300-i386-value
    :cond (lambda (insn c)
            (let ((s (vr4300-split `(b2i ,c))))
              (and s (mips-normal `(wrap 32 ,(first s)) insn 32))))
    :address (lambda (insn va base)
               (let ((s (vr4300-split va)))
                 (when s
                   (list (cons '(:keep 0) (mips-normal `(wrap 32 ,(first s)) insn 32))
                         (cons '(:keep 1) (mips-normal (vr4300-base-guard base) insn 32))))))
    :view (lambda (insn loaded)
            (append (vr4300-halves insn)
                    (and loaded `(((:reg ,+loaded-reg+)
                                   . (logior (wrap 32 (:reg ,+loaded-reg+)) (ash (wrap 32 (:reg ,+loaded-high-reg+)) 32)))))))
    ;; (:keep 1), the guard as it is; the check, what it gives
    :want (lambda (target base view)
            (if (equal target '(:keep 1))
                (sublis view (vr4300-base-guard base) :test #'equal)
                (error "the VR4300's loads on IA-32 write no address ~S" target)))
    ;; the guard and a KSEG address give a sign-extended one
    :check (lambda (insn va base view)
             (let ((r (prove-same `(logand ,(sublis view (vr4300-base-guard base) :test #'equal)
                                           (b2i (>= (wrap 32 ,va) #x80000000))
                                           (b2i (/= (wrap 32 (ash (wrap 64 ,va) -32)) #xFFFFFFFF)))
                                  0 :fields (mips-field-widths insn) :isa (insn-isa insn))))
               (and (not (eq (car r) :proved)) r)))))
