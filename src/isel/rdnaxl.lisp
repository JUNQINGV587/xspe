;;;; rdnaxl.lisp - the ROCm host's translator: a shader ISA's straight-line code onto RDNA dwords, from the plans.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The first slice of the ROCm host's translator, evaluated (ctil --eval),
;;;; not yet generated and lowered as spvxl.lisp's: a guest whose invocation
;;;; is one lane (SM53) is translated, word by word, with the plans the
;;;; generic front and the cover give on the :rdna-scalar table (rdna.lisp,
;;;; GUEST-SEARCH: searched fresh, proved by isel_sm53rdna), and every
;;;; instruction is written as RDNA dwords by ISA.RDNA's encoder
;;;; (src/isa/rdna/encode.lisp). No assembler is in the path.
;;;;
;;;;   (make-rdnaxl-for 'isa.sm53::sm53 names :decode #'isa.sm53::sm53-decode :guard-true fn :skip fn
;;;;                    :gprs 126 :zero 255 :slots (("PR" . 126) ("CC" . 127)) :ends (isa.sm53::exit))
;;;;   (rdnaxl-translate x words) -> the kernel's dwords, or nil (RDNAXL-WHY, -FAIL-PC, -FAIL-OP say why)
;;;;
;;;; The kernel (the harness of tests/isel/hsarun.c, as spvxl.lisp's
;;;; HARNESS 1 is gpurun.c's): its arguments are the pointers to the storage
;;;; buffer and the banks 0 and 1 (s[0:1] points at them; s2 is the
;;;; workgroup, v0 the invocation in it, 64 a workgroup). Invocation g's 256
;;;; words: words 0 .. 127 are loaded into v1 .. v128 (the guest's registers
;;;; 0 .. GPRS - 1, then its slots at the words SLOTS names), the program
;;;; runs, and v1 .. v128 are stored at words 128 .. 255.
;;;;
;;;; One instruction: its word decoded (DECODE: the index of its
;;;; instruction); its guard must hold whatever the state (GUARD-TRUE, a
;;;; function of the word: SM53's PT) - a guard read at run time is refused
;;;; (+RDNAXL-WHY-GUARD+), it needs EXEC masking; the first variant whose
;;;; field tests hold is taken; each write's plan is emitted from its root
;;;; on demand, a form once, a static choice's branch by the fields, into temporaries (VGPRs from
;;;; v129, a compare's mask in SGPRs from s24), every write's value before
;;;; any is stored. Leaves: an integer or a form of fields (evaluated) is an
;;;; inline constant or a v_mov_b32 of a literal; (:reg F) is the register F
;;;; names (ZERO reads 0, a write of it is dropped); (:slot S) its slot's
;;;; VGPR; a word of a bank, (aref array index), an s_load_dword from bank 0
;;;; or 1. Every VALU operation is written in its VOP3 form (any source in
;;;; any operand); the constant bus's two scalar values go to a mask first,
;;;; then to a 32-bit SGPR, and another such source is moved to a VGPR. An instruction of ENDS (EXIT) ends the program.
;;;; The reasons it refuses: +RDNAXL-WHY-ENCODING+ no instruction decodes;
;;;; -PLAN no plan, or none for these fields; -GUARD a guard read at run
;;;; time; -LEAF a leaf or a target it cannot place (a store, another
;;;; register file, a bank past 1); -ROOM the temporaries run out; -OPEN the
;;;; code runs past its end with no instruction of ENDS.

(in-package :isel)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (export '(rdnaxl make-rdnaxl-for rdnaxl-translate rdnaxl-why rdnaxl-fail-pc rdnaxl-fail-op rdnaxl-vgprs
            rdnaxl-sgprs +rdnaxl-why-encoding+ +rdnaxl-why-plan+ +rdnaxl-why-guard+ +rdnaxl-why-leaf+
            +rdnaxl-why-room+ +rdnaxl-why-open+)))

(defconstant +rdnaxl-why-encoding+ 1)
(defconstant +rdnaxl-why-plan+ 2)
(defconstant +rdnaxl-why-guard+ 3)
(defconstant +rdnaxl-why-leaf+ 4)
(defconstant +rdnaxl-why-room+ 5)
(defconstant +rdnaxl-why-open+ 6)

(defconstant +rdnaxl-vtemp0+ 129 "the first temporary VGPR (v1 .. v128 hold the guest's words)")
(defconstant +rdnaxl-stemp0+ 24 "the first temporary SGPR (s0 .. s23: the kernel's arguments and pointers)")

(defstruct (rdnaxl (:constructor %make-rdnaxl))
  isa tilings decode guard-true skip gprs zero slots ends
  (why 0) (fail-pc 0) (fail-op nil)
  (vgprs 0) (sgprs 0)
  ;; one translation's state
  (out nil) (vnext +rdnaxl-vtemp0+) (snext +rdnaxl-stemp0+))

(defun make-rdnaxl-for (isa names &key decode guard-true skip gprs zero slots ends)
  "a translator of ISA's instructions NAMES onto RDNA (header): their plans searched on :rdna-scalar"
  (%make-rdnaxl :isa isa :tilings (guest-search isa (isel-host :rdna-scalar) :names names)
                :decode decode :guard-true guard-true :skip skip :gprs gprs :zero zero :slots slots :ends ends))

(defun rdnaxl-emit (x word n)
  "append an instruction's N dwords (WORD, the first in its low 32 bits)"
  (dotimes (i n) (push (ldb (byte 32 (* 32 i)) word) (rdnaxl-out x))))

(defun rdnaxl-fail (x why)
  (setf (rdnaxl-why x) why)
  (throw 'rdnaxl-fail nil))

(defun rdnaxl-vtemp (x)
  (let ((v (rdnaxl-vnext x)))
    (when (> v 255) (rdnaxl-fail x +rdnaxl-why-room+))
    (setf (rdnaxl-vnext x) (1+ v) (rdnaxl-vgprs x) (max (rdnaxl-vgprs x) (1+ v)))
    v))

(defun rdnaxl-stemp (x)
  (let ((s (rdnaxl-snext x)))
    (when (> s 105) (rdnaxl-fail x +rdnaxl-why-room+))
    (setf (rdnaxl-snext x) (1+ s) (rdnaxl-sgprs x) (max (rdnaxl-sgprs x) (1+ s)))
    s))

(defun rdnaxl-static (form fields)
  "FORM of the instruction's fields ((name . value) ...) -> its value"
  (eval (sublis fields form)))

;; ---- operands: (:v n) a VGPR, (:s n) an SGPR, (:k value) a 32-bit constant -----------------------------

(defun rdnaxl-mov-literal (x value)
  "a VGPR holding VALUE: v_mov_b32 of its inline constant, or of a literal"
  (let ((v (rdnaxl-vtemp x)) (inline (isa.rdna::rdna-inline-operand value)))
    (if inline
        (multiple-value-bind (w n) (isa.rdna::rdna-encode 'isa.rdna::v_mov_b32 :vdst v :src0 inline) (rdnaxl-emit x w n))
        (multiple-value-bind (w n) (isa.rdna::rdna-encode 'isa.rdna::v_mov_b32 :vdst v :src0 isa.rdna::+src-literal+)
          (rdnaxl-emit x (logior w (ash value 32)) (1+ n))))
    (list :v v)))

(defun rdnaxl-mov-source (x src)
  "a new VGPR holding the 9-bit source SRC (an SGPR, a VGPR): v_mov_b32"
  (let ((v (rdnaxl-vtemp x)))
    (multiple-value-bind (w n) (isa.rdna::rdna-encode 'isa.rdna::v_mov_b32 :vdst v :src0 src) (rdnaxl-emit x w n))
    (list :v v)))

(defun rdnaxl-mask (x value)
  "an SGPR holding the lane mask of the :bool constant VALUE (0 or 1): s_mov_b32 of 0 or -1"
  (let ((s (rdnaxl-stemp x)))
    (multiple-value-bind (w n) (isa.rdna::rdna-encode 'isa.rdna::s_mov_b32 :sdst s
                                                      :ssrc0 (isa.rdna::rdna-inline-operand (if (= value 0) 0 #xFFFFFFFF)))
      (rdnaxl-emit x w n))
    (list :s s)))

(defun rdnaxl-leaf (x leaf fields)
  "LEAF as an operand"
  (cond ((integerp leaf) (list :k (ldb (byte 32 0) leaf)))
        ((and (consp leaf) (eq (car leaf) :reg))
         (let ((r (rdnaxl-static (second leaf) fields)))
           (cond ((= r (rdnaxl-zero x)) (list :k 0))
                 ((< r (rdnaxl-gprs x)) (list :v (1+ r)))
                 (t (rdnaxl-fail x +rdnaxl-why-leaf+)))))
        ((and (consp leaf) (eq (car leaf) :slot))
         (let ((w (cdr (assoc (symbol-name (second leaf)) (rdnaxl-slots x) :test #'string-equal))))
           (unless w (rdnaxl-fail x +rdnaxl-why-leaf+))
           (list :v (1+ w))))
        ((and (consp leaf) (symbolp (car leaf)) (string= (symbol-name (car leaf)) "AREF") (= (length leaf) 3))
         ;; a bank's word: s_load_dword from bank 0 (s[6:7]) or 1 (s[8:9]), its byte offset in the bank
         (let* ((index (rdnaxl-static (third leaf) fields)) (bank (floor index 16384)) (s (rdnaxl-stemp x)))
           (unless (<= 0 bank 1) (rdnaxl-fail x +rdnaxl-why-leaf+))
           (multiple-value-bind (w n) (isa.rdna::rdna-encode 'isa.rdna::s_load_dword :sdata s :sbase (+ 3 bank)
                                                             :offset (* 4 (mod index 16384))
                                                             :soffset isa.rdna::+src-null+)
             (rdnaxl-emit x w n))
           (multiple-value-bind (w n) (isa.rdna::rdna-encode 'isa.rdna::s_waitcnt :simm16 0) (rdnaxl-emit x w n))
           (list :s s)))
        ((and (consp leaf) (keywordp (car leaf))) (rdnaxl-fail x +rdnaxl-why-leaf+))   ; (:rf ...), a store
        ((or (symbolp leaf) (consp leaf)) (list :k (ldb (byte 32 0) (rdnaxl-static leaf fields))))
        (t (rdnaxl-fail x +rdnaxl-why-leaf+))))

(defun rdnaxl-source (op)
  "operand OP's 9-bit source code: a VGPR, an SGPR, or an inline constant"
  (ecase (first op)
    (:v (isa.rdna::rdna-vgpr-operand (second op)))
    (:s (second op))
    (:k (or (isa.rdna::rdna-inline-operand (second op)) (error "rdnaxl: ~X is no inline constant" (second op))))))

(defun rdnaxl-step (x op args kinds rkind)
  "emit tile OP on operands ARGS (of lane KINDS) -> the result operand"
  ;; a :bool operand is a mask in an SGPR; a constant that is no inline one a VGPR; the constant bus takes
  ;; two scalar values: the masks first (they must be SGPRs), then a 32-bit SGPR while there is room, the
  ;; others moved to VGPRs
  (setq args (loop for a in args for k in kinds
                   collect (cond ((eq k :bool) (if (eq (first a) :k) (rdnaxl-mask x (second a)) a))
                                 ((and (eq (first a) :k) (null (isa.rdna::rdna-inline-operand (second a))))
                                  (rdnaxl-mov-literal x (second a)))
                                 (t a))))
  (let ((scalars (count :bool kinds)))
    (when (> scalars 2) (rdnaxl-fail x +rdnaxl-why-room+))
    (setq args (loop for a in args for k in kinds
                     collect (if (and (eq (first a) :s) (not (eq k :bool)))
                                 (if (< scalars 2) (progn (incf scalars) a) (rdnaxl-mov-source x (second a)))
                                 a)))
    (let ((d (if (eq rkind :bool) (list :s (rdnaxl-stemp x)) (list :v (rdnaxl-vtemp x))))
          (keys (loop for a in args for k in '(:src0 :src1 :src2) append (list k (rdnaxl-source a)))))
      (multiple-value-bind (w n) (apply #'isa.rdna::rdna-encode-vop3 (intern (string-upcase op) :isa.rdna)
                                        :vdst (second d) keys)
        (rdnaxl-emit x w n))
      d)))

(defun rdnaxl-plan (x p fields memo)
  "the operand of plan P (a cover's: (:leaf x), (:static test a b), or a tile's form, its operands from its
   fifth element), its forms emitted once each (MEMO), a static choice's branch by the fields"
  (cond ((null p) (rdnaxl-fail x +rdnaxl-why-plan+))
        ((eq (car p) :leaf) (rdnaxl-leaf x (second p) fields))
        ((eq (car p) :static)
         (rdnaxl-plan x (if (rdnaxl-static (second p) fields) (third p) (fourth p)) fields memo))
        ((gethash p memo))
        (t (let ((tile (find (second p) (rdna-tiles) :key (lambda (tl) (getf tl :op)) :test #'equal)))
             (unless tile (rdnaxl-fail x +rdnaxl-why-plan+))
             (setf (gethash p memo)
                   (rdnaxl-step x (second p) (mapcar (lambda (a) (rdnaxl-plan x a fields memo)) (cddddr p))
                                (getf tile :okinds) (getf tile :rkind)))))))

(defun rdnaxl-insn (x word)
  "emit the instruction WORD -> :end for an instruction of ENDS, else t"
  (let* ((index (funcall (rdnaxl-decode x) word))
         (insn (and (>= index 0) (nth index (isa-insn-list (rdnaxl-isa x))))))
    (unless insn (rdnaxl-fail x +rdnaxl-why-encoding+))
    (setf (rdnaxl-fail-op x) (insn-name insn))
    (unless (funcall (rdnaxl-guard-true x) word) (rdnaxl-fail x +rdnaxl-why-guard+))
    (when (member (insn-name insn) (rdnaxl-ends x)) (return-from rdnaxl-insn :end))
    (let* ((fields (mapcar (lambda (f) (cons (first f) (ldb (byte (third f) (second f)) word))) (insn-fields insn)))
           (variant (find-if (lambda (v)
                               (and (not (some #'seed-guard-p (second v)))
                                    (every (lambda (g) (rdnaxl-static g fields)) (second v))))
                             (cdr (assoc (insn-name insn) (rdnaxl-tilings x))))))
      (unless variant (rdnaxl-fail x +rdnaxl-why-plan+))
      (setf (rdnaxl-vnext x) +rdnaxl-vtemp0+ (rdnaxl-snext x) +rdnaxl-stemp0+)
      (progn
        (let* ((writes (third variant)) (memo (make-hash-table :test 'equal))
               (values (loop for w in writes
                             collect (let ((v (rdnaxl-plan x (cdr w) fields memo)))
                                       ;; a value in one of the guest's registers is copied first, so no
                                       ;; write of this instruction changes what another stores
                                       (if (and (eq (first v) :v) (< (second v) +rdnaxl-vtemp0+))
                                           (rdnaxl-mov-source x (isa.rdna::rdna-vgpr-operand (second v)))
                                           v)))))
          (loop for w in writes for v in values
                do (let* ((target (car w))
                          (dst (cond ((eq (car target) :gpr)
                                      (let ((r (rdnaxl-static (second target) fields)))
                                        (cond ((= r (rdnaxl-zero x)) nil)
                                              ((< r (rdnaxl-gprs x)) (1+ r))
                                              (t (rdnaxl-fail x +rdnaxl-why-leaf+)))))
                                     ((eq (car target) :slot)
                                      (let ((s (cdr (assoc (symbol-name (second target)) (rdnaxl-slots x)
                                                           :test #'string-equal))))
                                        (unless s (rdnaxl-fail x +rdnaxl-why-leaf+))
                                        (1+ s)))
                                     (t (rdnaxl-fail x +rdnaxl-why-leaf+)))))
                     ;; a write's value is 32 bits (its kind is :u32): a VGPR, a constant, or a bank's word in an
                     ;; SGPR, which v_mov_b32 takes as its source
                     (when dst
                       (multiple-value-bind (w n)
                           (isa.rdna::rdna-encode 'isa.rdna::v_mov_b32 :vdst dst
                                                  :src0 (if (eq (first v) :k)
                                                            (or (isa.rdna::rdna-inline-operand (second v))
                                                                isa.rdna::+src-literal+)
                                                            (rdnaxl-source v)))
                         (if (and (eq (first v) :k) (null (isa.rdna::rdna-inline-operand (second v))))
                             (rdnaxl-emit x (logior w (ash (second v) 32)) (1+ n))
                             (rdnaxl-emit x w n)))))))))
    t))

(defun rdnaxl-harness-begin (x)
  "the kernel's start: the pointers, v0 the invocation's byte offset, words 0 .. 127 into v1 .. v128"
  (macrolet ((e (name &rest args) `(multiple-value-bind (w n) (isa.rdna::rdna-encode ',name ,@args) (rdnaxl-emit x w n))))
    (e isa.rdna::s_load_dwordx4 :sdata 4 :sbase 0 :offset 0 :soffset isa.rdna::+src-null+)
    (e isa.rdna::s_load_dwordx2 :sdata 8 :sbase 0 :offset 16 :soffset isa.rdna::+src-null+)
    (e isa.rdna::s_lshl_b32 :sdst 10 :ssrc0 2 :ssrc1 (isa.rdna::rdna-inline-operand 6))
    (e isa.rdna::v_add_nc_u32 :vdst 1 :src0 10 :vsrc1 0)
    (e isa.rdna::v_lshlrev_b32 :vdst 0 :src0 (isa.rdna::rdna-inline-operand 10) :vsrc1 1)
    (e isa.rdna::s_waitcnt :simm16 0)
    (dotimes (r 128) (e isa.rdna::global_load_dword :vdst (1+ r) :addr 0 :saddr 4 :offset (* 4 r)))
    (e isa.rdna::s_waitcnt :simm16 0)))

(defun rdnaxl-harness-end (x)
  "the kernel's end: v1 .. v128 stored at words 128 .. 255, s_endpgm"
  (macrolet ((e (name &rest args) `(multiple-value-bind (w n) (isa.rdna::rdna-encode ',name ,@args) (rdnaxl-emit x w n))))
    (dotimes (r 128) (e isa.rdna::global_store_dword :addr 0 :data (1+ r) :saddr 4 :offset (+ 512 (* 4 r))))
    (e isa.rdna::s_endpgm)))

(defun rdnaxl-translate (x words)
  "WORDS, the program from its word 0, as the harness kernel's dwords; nil when refused (header)"
  (setf (rdnaxl-out x) nil (rdnaxl-why x) 0 (rdnaxl-fail-pc x) 0 (rdnaxl-fail-op x) nil
        (rdnaxl-vgprs x) 129 (rdnaxl-sgprs x) +rdnaxl-stemp0+)
  (catch 'rdnaxl-fail
    (rdnaxl-harness-begin x)
    (loop for word in words for pc from 0
          do (setf (rdnaxl-fail-pc x) pc)
             (unless (funcall (rdnaxl-skip x) pc)
               (when (eq (rdnaxl-insn x word) :end)
                 (rdnaxl-harness-end x)
                 (return-from rdnaxl-translate (reverse (rdnaxl-out x))))))
    (rdnaxl-fail x +rdnaxl-why-open+)))
