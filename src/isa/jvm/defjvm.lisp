;;;; defjvm.lisp - DEFJVM: an instruction's body over the stack effect of its opcode table row, per model.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; A stack instruction's meaning is a function of the values it pops,
;;;; whose result it pushes ([JVMS21] 2.11: "Many instructions ... take
;;;; operands from the operand stack, operate on them, and return results to
;;;; the operand stack"). DEFJVM writes it so: the row of the opcode table
;;;; (optab.lisp) gives what is popped and pushed, and the body gives only the
;;;; meaning,
;;;;
;;;;   (defjvm iadd (a b) (wrap 32 (+ a b)))
;;;;   (defjvm idiv (a b) (:trap ((= b 0) :divide-error)) (idiv32 a b))
;;;;   (defjvm iload () (:wide) (local index))
;;;;
;;;; (a b) name the popped values, the deepest first, as the row lists them;
;;;; each is the value of its slots: a u32 for a category-1 value, a u64
;;;; (low slot, high slot) for a long or a double. The body's value is
;;;; the pushed value when the row pushes one (a u32 or a u64 by its kind);
;;;; a row of several pushed slots (dup, swap) ends its body with
;;;; (push-slots x y ...), the slots from the deepest. A row of :var pops or
;;;; pushes (invoke, the field accesses, the returns) writes its own stack
;;;; in the body (object.lisp, flow.lisp).
;;;;
;;;; The expansion reads the operands at fixed offsets from sp, runs the
;;;; body, writes the results at fixed offsets and moves sp by the row's
;;;; effect: at a verified instruction sp is a constant of the pc ([JVMS21]
;;;; 4.10.2.2), so each read and write is of a register that the matcher can
;;;; name. Options, before the body:
;;;;
;;;;   (:trap (test kind [:address x]) ...)  the run-time exceptions, in
;;;;          the order of the instruction's "Run-time Exceptions": the
;;;;          first TEST that holds raises KIND, and nothing else is
;;;;          written (docs/norm.md topic 3: (if TEST (raise ...) BODY))
;;;;   (:wide)    the same body is the wide form's too ([JVMS21] 6.5.wide):
;;;;          its fields have the same names, wider
;;;;   (:feature f ...)  only in the models with every feature F
;;;; A MNEMONIC written (iinc :wide) defines the wide form alone, when its
;;;; body differs (a wider signed field).
;;;;
;;;; The fields of the row's operands are bound by name in the body, as
;;;; DEFINSN binds them (unsigned: (sext 16 offset) where the row says
;;;; signed). DEFJVM-N defines a family whose bodies differ by a constant
;;;; (iload_0 .. iload_3).

(in-package :isa.jvm)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defvar *jvm-defined* nil "the (mnemonic . wide) of every row a DEFJVM has defined")

  (defun jvm-kind-slots (k) (if (member k '(:l :d)) 2 1))

  (defun jvm-encoding (o)
    "the DEFINSN encoding of row O in the 48-bit instruction word"
    (let ((parts (list (format nil "~8,'0B" (if (jvm-op-wide o) #xc4 (jvm-op-opcode o)))))
          (bits (if (jvm-op-wide o) 16 8)))
      (when (jvm-op-wide o) (push (format nil "~8,'0B" (jvm-op-opcode o)) parts))
      (dolist (f (jvm-op-operands o))
        (destructuring-bind (name w kind) f
          (push (if (eq kind :zero) (make-string w :initial-element #\-) (format nil "~(~A~):~D" name w)) parts)
          (incf bits w)))
      (when (< bits 48) (push (make-string (- 48 bits) :initial-element #\-) parts))
      (format nil "~{~A~^ ~}" (reverse parts))))

  (defun jvm-entry-models (features)
    (remove-if-not (lambda (m) (every (lambda (f) (jvm-model-has m f)) features)) (jvm-models)))

  ;; the operands' reads: ((name form) ...) for POPS, the deepest first
  (defun jvm-pop-bindings (names pops)
    (unless (= (length names) (length pops))
      (error "DEFJVM: ~D names for the pops ~S" (length names) pops))
    (let ((at (- (jvm-slot-count pops))) (b nil))
      (loop for n in names for k in pops
            do (push (list n (if (= (jvm-kind-slots k) 2) `(stack-u64 ,at) `(stack-u32 ,at))) b)
               (incf at (jvm-kind-slots k)))
      (nreverse b)))

  ;; the effects: BODY's value written as PUSHES over the popped slots, sp moved
  (defun jvm-push-form (pops pushes body)
    (let* ((p (jvm-slot-count pops)) (last-form (car (last body))))
      (cond
        ((null pushes) `(progn ,@body (move-sp ,(- p))))
        ((and (consp last-form) (eq (car last-form) 'push-slots))
         (let ((vals (cdr last-form)) (gs nil))
           (unless (= (length vals) (jvm-slot-count pushes))
             (error "DEFJVM: push-slots of ~D slots for the pushes ~S" (length vals) pushes))
           (setq gs (loop for v in vals collect (gensym "S")))
           `(progn ,@(butlast body)
                   (let ,(mapcar #'list gs vals)
                     ,@(loop for g in gs for i from (- p) collect `(set-stack-u32 ,i ,g))
                     (move-sp ,(- (length vals) p))))))
        ((= (length pushes) 1)
         (let ((r (gensym "R")) (k (first pushes)))
           `(let ((,r (progn ,@body)))
              ,(if (= (jvm-kind-slots k) 2) `(set-stack-u64 ,(- p) ,r) `(set-stack-u32 ,(- p) ,r))
              (move-sp ,(- (jvm-kind-slots k) p)))))
        (t (error "DEFJVM: the pushes ~S need push-slots" pushes)))))

  (defun jvm-trap-form (traps effects)
    (if (null traps) effects
        (destructuring-bind (test kind &rest args) (first traps)
          `(if ,test (raise ,kind ,@args) ,(jvm-trap-form (rest traps) effects)))))

  (defun jvm-body-form (o names traps body)
    (let ((pops (jvm-op-pops o)) (pushes (jvm-op-pushes o)))
      (cond
        ((eq pops :var)
         (when names (error "DEFJVM ~A: a :var row names no pops" (jvm-op-mnemonic o)))
         (jvm-trap-form traps `(progn ,@body)))
        ;; pops known, pushes :var: the operands bound, the body moves sp itself
        ((eq pushes :var)
         `(let* ,(jvm-pop-bindings names pops)
            (declare (ignorable ,@names))
            ,(jvm-trap-form traps `(progn ,@body))))
        (t
          `(let* ,(jvm-pop-bindings names pops)
             (declare (ignorable ,@names))
             ,(jvm-trap-form traps (jvm-push-form pops pushes body))))))))

;;; the operand stack, at an offset from sp (-1: the top slot)
(defmacro stack-u32 (k) `(reg slot (wrap 16 (+ (reg sp) ,k))))
(defmacro stack-u64 (k)
  `(logior (reg slot (wrap 16 (+ (reg sp) ,k))) (ash (reg slot (wrap 16 (+ (reg sp) ,(+ k 1)))) 32)))
(defmacro set-stack-u32 (k v) `(set-reg slot (wrap 16 (+ (reg sp) ,k)) ,v))
(defmacro set-stack-u64 (k v)
  (let ((g (gensym "V")))
    `(let ((,g ,v))
       (set-reg slot (wrap 16 (+ (reg sp) ,k)) (wrap 32 ,g))
       (set-reg slot (wrap 16 (+ (reg sp) ,(+ k 1))) (ldb (byte 32 32) ,g)))))
(defmacro move-sp (d) (if (eql d 0) nil `(set-reg sp (wrap 16 (+ (reg sp) ,d)))))

;;; the local variables of the current frame [JVMS21] 2.6.1
(defmacro local (n) `(reg slot (wrap 16 (+ (reg lp) ,n))))
(defmacro local-u64 (n)
  `(logior (reg slot (wrap 16 (+ (reg lp) ,n))) (ash (reg slot (wrap 16 (+ (reg lp) ,n 1))) 32)))
(defmacro set-local (n v) `(set-reg slot (wrap 16 (+ (reg lp) ,n)) ,v))
(defmacro set-local-u64 (n v)
  (let ((g (gensym "V")))
    `(let ((,g ,v))
       (set-reg slot (wrap 16 (+ (reg lp) ,n)) (wrap 32 ,g))
       (set-reg slot (wrap 16 (+ (reg lp) ,n 1)) (ldb (byte 32 32) ,g)))))

(defmacro defjvm (mnemonic names &rest options-and-body)
  (let ((traps nil) (wide nil) (features nil) (body options-and-body) (forms nil)
        (only-wide (and (consp mnemonic) (eq (second mnemonic) :wide))))
    (when only-wide (setq mnemonic (first mnemonic)))
    (loop while (and (consp (car body)) (keywordp (caar body)))
          do (let ((opt (pop body)))
               (ecase (car opt)
                 (:trap (setq traps (append traps (cdr opt))))
                 (:wide (setq wide t))
                 (:feature (setq features (append features (cdr opt)))))))
    (dolist (o (if only-wide
                   (list (jvm-op mnemonic t))
                   (cons (jvm-op mnemonic) (and wide (list (jvm-op mnemonic t))))))
      (pushnew (cons (jvm-op-mnemonic o) (jvm-op-wide o)) *jvm-defined* :test #'equal)
      (dolist (m (jvm-entry-models features))
        (push `(definsn ,(jvm-model-isa m) ,(jvm-op-name o) ,(jvm-encoding o)
                 (:asm ,(string-downcase (symbol-name (jvm-op-mnemonic o)))
                       ,@(mapcar #'first (remove :zero (jvm-op-operands o) :key #'third)))
                 (:doc ,(format nil "~(~:[~;wide ~]~A~) [JVMS21] 6.5" (jvm-op-wide o) (jvm-op-mnemonic o)))
                 ,(jvm-body-form o names traps body))
              forms)))
    `(progn
       (eval-when (:compile-toplevel :load-toplevel :execute)
         ,@(mapcar (lambda (w) `(pushnew '(,(jvm-op-mnemonic (jvm-op mnemonic w)) . ,w) *jvm-defined* :test #'equal))
                   (cond (only-wide '(t)) (wide '(nil t)) (t '(nil)))))
       ,@(nreverse forms)
       ',mnemonic)))

;; a family: (defjvm-n "ILOAD_~D" (0 1 2 3) n () (local n)) is DEFJVM of
;; ILOAD_0 .. ILOAD_3, N replaced by 0 .. 3 in each body
(defmacro defjvm-n (pattern values var names &rest options-and-body)
  `(progn
     ,@(loop for v in values
             collect `(defjvm ,(intern (format nil pattern v) :isa.jvm) ,names
                        ,@(subst v var options-and-body)))))

;; the bytes before a switch's first 4-byte operand: 0 to 3, so that it
;; is "a multiple of four bytes from the start of the current method"
;; [JVMS21] 6.5.tableswitch
(defmacro switch-pad () `(wrap 2 (- 3 (wrap 32 (- (insn-pc) (reg cb))))))
