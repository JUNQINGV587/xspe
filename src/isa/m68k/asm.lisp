;;;; asm.lisp - a 680x0 assembler at compile time, from the encodings and their binutils operand strings.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; (m68k-assemble model forms org) -> the program's 16-bit words. FORMS
;;;; are labels (symbols) and instructions (mnemonic operand ...), the
;;;; mnemonic binutils' with its size letter (addl, moveq, bras, dbf). The
;;;; instruction is the first encoding of the model's table (gen/) with that
;;;; mnemonic whose operand string (:args) takes the operands: each pair
;;;; of the string is a kind and a place (include/opcode/m68k.h). An
;;;; operand is
;;;;
;;;;   (d n) (a n)                 Dn, An
;;;;   (ai n) (pi n) (pd n)        (An), (An)+, -(An)
;;;;   (di disp n)                 (d16,An)
;;;;   (ix d8 n (d|a k :w|:l scale))  (d8,An,Xk.size*scale), the brief word
;;;;   (absw x) (absl x)           absolute short and long
;;;;   (pcd target) (pcx target (d|a k size scale))  PC-relative, TARGET a
;;;;                               label or an address
;;;;   (imm v) or an integer       #data (and the counts of ADDQ, MOVEQ, TRAP)
;;;;   label or integer            a branch target
;;;;   (list (d 0) (a 1) ...)      MOVEM's register list
;;;;   :ccr :sr :usp               the special registers
;;;;   :vbr :cacr ... (MOVEC's), :dc :ic :bc (the caches)
;;;;
;;;; A bit field operand pair (offset width) follows its effective address,
;;;; each an integer or (d n): (bfextu (d 0) 4 8 (d 1)). The extension
;;;; words go in the order of the operands, MOVEM's list first. Not taken:
;;;; the full extension word (memory indirect), CAS2's (Rn) pairs and the
;;;; FPU's and MMU's operands; such an instruction is refused with an error
;;;; that names it.

(in-package :isa.m68k)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defparameter *m68k-cregs*
    '((:sfc . #x000) (:dfc . #x001) (:cacr . #x002) (:tc . #x003) (:itt0 . #x004) (:itt1 . #x005)
      (:dtt0 . #x006) (:dtt1 . #x007) (:buscr . #x008) (:usp . #x800) (:vbr . #x801) (:caar . #x802)
      (:msp . #x803) (:isp . #x804) (:mmusr . #x805) (:urp . #x806) (:srp . #x807) (:pcr . #x808))
    "MOVEC's control register numbers [M68000PM] \"MOVEC\"")

  (defun m68k-mnemonic (name)
    (let ((s (string-downcase (symbol-name name)))) (subseq s 0 (or (position #\. s) (length s)))))

  (defun m68k-enc-fields (enc)
    "the fields of encoding ENC: ((name pos width) ...), and the fixed bits (value mask) over 32 bits"
    (let ((pos 32) (fields nil) (val 0) (mask 0))
      (dolist (tok (split-tokens enc))
        (let ((colon (position #\: tok)))
          (if colon
              (let ((w (parse-integer tok :start (1+ colon))))
                (decf pos w)
                (push (list (string-downcase (subseq tok 0 colon)) pos w) fields))
              (loop for ch across tok
                    do (decf pos)
                       (case ch
                         (#\0 (setq mask (logior mask (ash 1 pos))))
                         (#\1 (setq mask (logior mask (ash 1 pos)) val (logior val (ash 1 pos)))))))))
      (values fields val mask)))

  (defun split-tokens (s)
    (let ((out nil) (cur nil))
      (loop for ch across s
            do (if (or (char= ch #\Space) (char= ch #\|))
                   (when cur (push (coerce (nreverse cur) 'string) out) (setq cur nil))
                   (push ch cur)))
      (when cur (push (coerce (nreverse cur) 'string) out))
      (nreverse out)))

  (defun m68k-field-name (kind place)
    "the field of an operand of KIND at PLACE (tools/m68kgen's names)"
    (let ((suffix (case place (#\s "y") (#\d "x") (t (string place)))))
      (case kind
        ((#\+ #\- #\a #\d) (concatenate 'string "a" suffix))
        (#\Q "q") (#\J "creg") (#\c "cache")
        (t (concatenate 'string (string (char-downcase kind)) suffix)))))

  (defun asm-reg (op kind)
    "the register number of OP, a (d n) for KIND d, (a n) for a, either for r (An as 8 + n)"
    (when (consp op)
      (let ((k (first op)) (n (second op)))
        (cond ((and (eq kind :d) (string= (symbol-name k) "D")) n)
              ((and (eq kind :a) (string= (symbol-name k) "A")) n)
              ((eq kind :r) (cond ((string= (symbol-name k) "D") n) ((string= (symbol-name k) "A") (+ 8 n))))))))

  (defun asm-op-is (op tag) (and (consp op) (symbolp (first op)) (string= (symbol-name (first op)) tag)))

  (defun asm-index-word (xspec d8)
    "the brief extension word of (d|a k size scale) and D8"
    (destructuring-bind (kind k &optional (size :w) (scale 1)) xspec
      (logior (if (string= (symbol-name kind) "A") #x8000 0) (ash k 12) (if (eq size :l) #x800 0)
              (ash (ecase scale (1 0) (2 1) (4 2) (8 3)) 9) (logand d8 #xFF))))

  (defun asm-ea (op size at labels)
    "OP as an effective address of SIZE bytes, its extension words from AT: (values mode reg words) or nil"
    (flet ((target (x) (if (symbolp x) (or (cdr (assoc x labels)) (+ at 4)) x)))
      (cond ((asm-reg op :d) (values 0 (asm-reg op :d) nil))
            ((asm-reg op :a) (values 1 (asm-reg op :a) nil))
            ((asm-op-is op "AI") (values 2 (second op) nil))
            ((asm-op-is op "PI") (values 3 (second op) nil))
            ((asm-op-is op "PD") (values 4 (second op) nil))
            ((asm-op-is op "DI") (values 5 (third op) (list (logand (second op) #xFFFF))))
            ((asm-op-is op "IX") (values 6 (third op) (list (asm-index-word (fourth op) (second op)))))
            ((asm-op-is op "ABSW") (values 7 0 (list (logand (second op) #xFFFF))))
            ((asm-op-is op "ABSL") (values 7 1 (list (ldb (byte 16 16) (second op)) (ldb (byte 16 0) (second op)))))
            ((asm-op-is op "PCD") (values 7 2 (list (logand (- (target (second op)) at) #xFFFF))))
            ((asm-op-is op "PCX") (values 7 3 (list (asm-index-word (third op) (- (target (second op)) at)))))
            ((or (integerp op) (asm-op-is op "IMM"))
             (let ((v (if (integerp op) op (second op))))
               (values 7 4 (ecase size
                             ((1 2) (list (logand v #xFFFF)))
                             (4 (list (ldb (byte 16 16) v) (ldb (byte 16 0) v)))))))
            (t nil))))

  (defun asm-size (c name)
    "the operand size in bytes of a size letter C (or the mnemonic's)"
    (case c (#\b 1) (#\w 2) (#\l 4)
      (t (let ((mn (m68k-mnemonic name)))
           (case (char mn (1- (length mn))) (#\b 1) (#\l 4) (t 2))))))

  (defun asm-try (entry ops at labels)
    "the words of ENTRY with the operands OPS at address AT, or nil"
    (destructuring-bind (name enc models args words) entry
      (declare (ignore models))
      (let* ((args (if (and (> (length args) 0) (char= (char args 0) #\.)) (subseq args 1) args))
             (pairs (loop for i from 0 below (1- (length args)) by 2
                          collect (cons (char args i) (char args (1+ i)))))
             (vals nil) (pre nil) (ext nil)
             (ext-at (+ at (* 2 words))))
        (block try
          (flet ((field (n v) (push (cons n v) vals))
                 (fail () (return-from try nil))
                 (more (ws) (setq ext (append ext ws)) (incf ext-at (* 2 (length ws)))))
            ;; a bit field's offset and width follow its EA in OPS but are pairs O2 O3
            (dolist (p pairs)
              (let ((kind (car p)) (place (cdr p)))
                (when (null ops) (fail))
                (let ((op (pop ops)))
                  (cond
                    ((ea-category-p kind)
                     (multiple-value-bind (mode reg ws) (asm-ea op (asm-size place name) ext-at labels)
                       (unless mode (fail))
                       (unless (logbitp (+ (* 8 mode) reg) (ea-category-mask kind)) (fail))
                       (if (char= place #\d)
                           (progn (field "dm" mode) (field "dr" reg))
                           (field "ea" (+ (* 8 mode) reg)))
                       (more ws)))
                    ((char= kind #\D)
                     (unless (asm-reg op :d) (fail))
                     (if (char= place #\D)
                         (progn (field "d1" (asm-reg op :d)) (field "d3" (asm-reg op :d)))
                         (field (m68k-field-name kind place) (asm-reg op :d))))
                    ((char= kind #\A) (unless (asm-reg op :a) (fail)) (field (m68k-field-name kind place) (asm-reg op :a)))
                    ((char= kind #\R) (unless (asm-reg op :r) (fail)) (field (m68k-field-name kind place) (asm-reg op :r)))
                    ((member kind '(#\+ #\- #\a))
                     (unless (asm-op-is op (case kind (#\+ "PI") (#\- "PD") (t "AI"))) (fail))
                     (field (m68k-field-name kind place) (second op)))
                    ((char= kind #\d)
                     (unless (asm-op-is op "DI") (fail))
                     (field (m68k-field-name kind place) (third op))
                     (more (list (logand (second op) #xFFFF))))
                    ((char= kind #\Q)
                     (unless (and (integerp op) (<= 1 op 8)) (fail))
                     (field "q" (logand op 7)))
                    ((char= kind #\M)
                     (unless (and (integerp op) (<= -128 op 127)) (fail))
                     (field "my" (logand op #xFF)))
                    ((member kind '(#\T #\t)) (unless (integerp op) (fail)) (field "ty" op))
                    ((char= kind #\#)
                     (let ((v (if (asm-op-is op "IMM") (second op) op)))
                       (unless (integerp v) (fail))
                       (more (if (char= place #\l)
                                 (list (ldb (byte 16 16) v) (ldb (byte 16 0) v))
                                 (list (logand v #xFFFF))))))
                    ((char= kind #\B)
                     (unless (or (integerp op) (symbolp op)) (fail))
                     (let* ((to (if (symbolp op) (or (cdr (assoc op labels)) (+ at 4)) op))
                            (disp (- to (+ at 2))))
                       (ecase place
                         (#\B (unless (and (<= -128 disp 127) (/= disp 0) (/= disp -1)) (fail))
                              (field "disp" (logand disp #xFF)))
                         ((#\W #\w) (more (list (logand disp #xFFFF))))
                         (#\L (more (list (ldb (byte 16 16) disp) (ldb (byte 16 0) disp)))))))
                    ((member kind '(#\L #\l))
                     (unless (asm-op-is op "LIST") (fail))
                     (let ((m 0))
                       (dolist (r (rest op))
                         (let ((i (or (asm-reg r :r) (fail))))
                           (setq m (logior m (ash 1 (if (char= kind #\l) (- 15 i) i))))))
                       (push m pre)))
                    ((char= kind #\C) (unless (eq op :ccr) (fail)))
                    ((char= kind #\S) (unless (eq op :sr) (fail)))
                    ((char= kind #\U) (unless (eq op :usp) (fail)))
                    ((char= kind #\J)
                     (let ((c (cdr (assoc op *m68k-cregs*)))) (unless c (fail)) (field "creg" c)))
                    ((char= kind #\O)
                     (field (m68k-field-name kind place)
                            (cond ((asm-reg op :d) (logior #x20 (asm-reg op :d)))
                                  ((and (integerp op) (<= 0 op 32)) (logand op 31))
                                  (t (fail)))))
                    ((char= kind #\c)
                     (field "cache" (or (cdr (assoc op '((:dc . 1) (:ic . 2) (:bc . 3)))) (fail))))
                    ((char= kind #\_)
                     (unless (integerp op) (fail))
                     (more (list (ldb (byte 16 16) op) (ldb (byte 16 0) op))))
                    (t (error "m68k-assemble: ~(~A~): its operand kind ~C~C is not taken (asm.lisp)"
                              name kind place))))))
            (when ops (fail))
            ;; the opcode words: the fixed bits, then the fields
            (multiple-value-bind (fields val) (m68k-enc-fields enc)
              (let ((w val))
                (dolist (v vals)
                  (let ((f (find (car v) fields :key #'first :test #'string=)))
                    (unless f (error "m68k-assemble: ~(~A~) has no field ~A" name (car v)))
                    (unless (< (cdr v) (ash 1 (third f))) (fail))
                    (setq w (logior w (ash (cdr v) (second f))))))
                (append (list (ldb (byte 16 16) w))
                        (when (= words 2) (list (ldb (byte 16 0) w)))
                        (reverse pre) ext))))))))

  (defun m68k-assemble-1 (m form at labels)
    (let* ((mn (string-downcase (symbol-name (first form))))
           (cands (remove-if-not (lambda (e) (string= (m68k-mnemonic (first e)) mn)) (m68k-encodings m))))
      (unless cands (error "m68k-assemble: no instruction ~A in ~(~A~)" mn m))
      (or (some (lambda (e) (asm-try e (rest form) at labels)) cands)
          (error "m68k-assemble: ~S: no encoding of ~(~A~) takes these operands" form m))))

  (defun m68k-assemble (m forms org)
    "FORMS (labels and instructions) as model M's words at ORG (header)"
    (let ((labels nil))
      (dotimes (pass 2)
        (let ((at org) (out nil) (new nil))
          (dolist (f forms)
            (if (symbolp f)
                (push (cons f at) new)
                (let ((ws (m68k-assemble-1 m f at labels)))
                  (setq out (append out ws))
                  (incf at (* 2 (length ws))))))
          (setq labels new)
          (when (= pass 1) (return-from m68k-assemble out)))))))
