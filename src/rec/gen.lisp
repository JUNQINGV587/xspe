;;;; gen.lisp - emitters made from the isel plans, at build time.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Nobody writes a PPU -> x86-64 translation here. (ppu-x86-tilings)
;;;; (src/isel/x86sel.lisp) finds, for each PPU instruction it can cover, the
;;;; cheapest plan of x86-64 forms with the same meaning, checked against the
;;;; PPU semantics, and the field tests (guards) under which it holds.
;;;; DEFINE-PPU-EMITTERS turns each plan into a run-time function
;;;;
;;;;   (rec-native/NAME insn emit) -> t, or nil when a guard fails
;;;;
;;;; which, with EMIT, writes the plan's forms for the decoded instruction
;;;; (emit.lisp places the guest registers), and without it counts the guest
;;;; registers the instruction would use (to choose the hot ones). A plan is
;;;; a tree: (:op form kind operand-kinds child...) or (:leaf x); its children
;;;; are the form's operands in the order of the tile's parameters, and the
;;;; form's operand list says which encoding role (reg, rm, vvvv, imm) each
;;;; one has. The generated code is post-order:
;;;;
;;;;   leaf, register      (rec-gpr-in ra)          its alias, or loaded
;;;;   leaf, 64-bit const  (rec-const-in value)     MOV r64, imm64
;;;;   leaf, immediate     the value, as the form's imm
;;;;   form                (rec-dest want rwin o1 o2), then x86-emit
;;;;                       (255: no register)
;;;;
;;;; and the root's register becomes the guest destination (rec-gpr-out).
;;;; An instruction with no plan, or whose guards fail, is not native: the
;;;; translator calls the interpreter for it (rec-emit-fallback).

(in-package :lps3.rec)

(eval-when (:compile-toplevel :load-toplevel :execute)

  (defun tile-of (op)
    (or (find op (lps3.isel::x86-tiles) :key (lambda (x) (getf x :op)) :test #'equal)
        (error "no x86 tile ~S" op)))

  (defun gen-plan (plan want)
    "-> the forms emitting PLAN, the variable holding its result register,
     and the variables to bind (name . type); WANT: the preferred result
     register (a form)"
    (let ((forms nil) (vars nil) (n 0))
      (labels ((new-var (type)
                 (let ((v (intern (format nil "V~D" (incf n)) :lps3.rec)))
                   (push (cons v type) vars)
                   v))
               (leaf (x kind)
                 (cond ((and (consp x) (eq (car x) :reg))
                        (let ((v (new-var 'u8)))
                          (push `(setq ,v (rec-gpr-in ,(second x))) forms)
                          v))
                       ((eq kind :i64)
                        (let ((v (new-var 'u8)))
                          (push `(setq ,v (rec-const-in (wrap 64 ,x))) forms)
                          v))
                       (t
                        (let ((v (new-var 'u64)))
                          (push `(setq ,v (wrap 64 ,x)) forms)
                          v))))
               (node (p kind want)
                 (if (eq (car p) :leaf)
                     (leaf (second p) kind)
                     (destructuring-bind (op rkind okinds &rest children) (cdr p)
                       (declare (ignore rkind))
                       (let* ((tile (tile-of op))
                              (name (if (consp op) (second op) op))
                              (params (getf tile :params))
                              (args (loop for c in children for k in okinds
                                          collect (node c k 255)))
                              (form (find-x86-form name))
                              (ops (x86f-operands form))
                              (mem (getf tile :mem))
                              (addr (and mem (nth (position 'lps3.isel::addr params) args)))
                              (dest (find-if (lambda (o) (member (fifth o) '(:w :rw))) ops))
                              (store (and mem (eq mem (first dest))))
                              (regargs (loop for a in args for k in okinds for pn in params
                                             when (and (eq k :i64) (not (eq pn (first dest))))
                                               collect a))
                              (rwin (let ((i (position (first dest) params)))
                                      (if i (nth i args) 255)))
                              (r (if store nil (new-var 'u8))))
                         (when (> (length regargs) 2)
                           (error "~S: more than two register inputs" op))
                         (unless store
                           (push `(setq ,r (rec-dest ,want ,rwin ,(or (first regargs) 255)
                                                     ,(or (second regargs) 255)))
                                 forms))
                         (flet ((role (role)
                                  (let ((o (find role ops :key #'second)))
                                    (cond ((null o) 0)
                                          ((eq o dest) (or r 0))
                                          (t (let ((i (position (first o) params)))
                                               (if i (nth i args) 0)))))))
                           (push (if mem
                                     ;; the r/m is the memory operand [membase + addr]
                                     `(rec-x86-mem (x86-form-index ,name) ,(role :reg) ,addr
                                                   ,(role :vvvv) ,(role :imm))
                                     `(rec-x86 (x86-form-index ,name) ,(role :reg) ,(role :rm)
                                               ,(role :vvvv) ,(role :imm)))
                                 forms))
                         r)))))
        (let ((root (node plan :i64 want)))
          (values (nreverse forms) root (nreverse vars))))))

  (defun plan-gprs (plan)
    "the register fields a plan reads"
    (cond ((eq (car plan) :leaf)
           (let ((x (second plan))) (and (consp x) (eq (car x) :reg) (list (second x)))))
          (t (remove-duplicates (mapcan #'plan-gprs (cddddr plan))))))

  (defun plan-size (plan)
    "the most scratch registers PLAN may take: one per form and leaf"
    (if (eq (car plan) :leaf) 1 (+ 1 (reduce #'+ (mapcar #'plan-size (cddddr plan))))))

  (defun gen-emitter (fn insn plan dest guards)
    (multiple-value-bind (forms root vars) (gen-plan plan (if dest `(rec-gpr-want ,dest) 255))
      (let ((fields (insn-fields insn)))
        `(defun ,fn (insn emit)
           (declare (type u32 insn) (ignorable insn))
           (let ,(mapcar (lambda (f) `(,(first f) (ldb (byte ,(third f) ,(second f)) insn))) fields)
             (declare (ignorable ,@(mapcar #'first fields)))
             (if (and ,@guards)
                 (progn
                   (if emit
                       (let ,(mapcar (lambda (v) `(,(car v) 0)) vars)
                         (declare ,@(mapcar (lambda (v) `(type ,(cdr v) ,(car v))) vars))
                         (rec-begin-insn)
                         ,@forms
                         ,@(and dest `((rec-gpr-out ,dest ,root))))
                       (progn
                         (rec-need-temps ,(plan-size plan))
                         ,@(mapcar (lambda (g) `(rec-count ,g))
                                   (remove-duplicates (if dest (cons dest (plan-gprs plan)) (plan-gprs plan))))))
                   t)
                 nil))))))

  (defun ppu-hook-p (insn)
    "does INSN call the HLE's hooks (sc, an HLE thunk)? Those come only first
     in a block: a run loop that dispatches them itself (the loader's) then
     sees each one before it runs a block"
    (let ((hooks (list (find-symbol "LV2-SYSCALL" :lps3.ppu) (find-symbol "HLE-TRAP" :lps3.ppu))))
      (some (lambda (w)
              (let ((k (car w)))
                (and (consp k) (eq (car k) :effect) (member (second k) hooks))))
            (ppu-writes insn))))

  (defun ppu-ends-block-p (insn)
    "does INSN (may) change the flow of control: write npc, or call the HLE?
     Ending blocks there only avoids translating dead code: any instruction
     that branches leaves the block at run time"
    (or (ppu-hook-p insn)
        (some (lambda (w)
                (let ((k (car w)))
                  (and (consp k) (eq (car k) :place) (consp (second k)) (eq (car (second k)) 'ppu-npc))))
              (ppu-writes insn)))))

(defmacro define-ppu-emitters ()
  (let ((defs nil) (cases nil) (names nil))
    (dolist (x (ppu-x86-tilings))
      (destructuring-bind (name cost plan dest guards) x
        (declare (ignore cost))
        (when plan
          (let ((insn (find-insn 'ppu name))
                (fn (intern (format nil "REC-NATIVE/~A" (symbol-name name)) :lps3.rec)))
            (push (gen-emitter fn insn plan dest guards) defs)
            (push `(,(insn-index insn) (,fn insn emit)) cases)
            (push name names)))))
    (let ((enders (loop for i in (isa-insn-list 'ppu) when (ppu-ends-block-p i) collect (insn-index i)))
          (hooks (loop for i in (isa-insn-list 'ppu) when (ppu-hook-p i) collect (insn-index i))))
      `(progn
         ,@(nreverse defs)
         (defun rec-native (insn emit)
           "INSN's native emitter (EMIT: write its code, else count its
            registers) -> t, or nil: no plan or a guard fails"
           (declare (type u32 insn))
           (case (ppu-decode insn)
             ,@(sort cases #'< :key #'car)
             (t nil)))
         (defun rec-ends-block-p (insn)
           (declare (type u32 insn))
           (case (ppu-decode insn) (,enders t) (t nil)))
         (defun rec-hook-p (insn)
           (declare (type u32 insn))
           (case (ppu-decode insn) (,hooks t) (t nil)))
         (eval-when (:compile-toplevel :load-toplevel :execute)
           (defun rec-covered-names () ',(reverse names)))))))

(define-ppu-emitters)
