;;;; defop.lisp - DEFOP: one operation, its opcodes and addressing modes, instantiated per model; the opcode table.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The 6502's instruction is an opcode byte and up to two operand bytes,
;;;; little-endian [MCS6500] 3.4; its meaning is an operation applied to an
;;;; operand that an addressing mode reaches ([MCS6500] chapter 5). So one
;;;; DEFOP is one operation with the opcodes of its modes:
;;;;
;;;;   (defop lda "Load Accumulator with Memory" :read
;;;;       ((:imm #xA9) (:zp #xA5) (:zpx #xB5) (:abs #xAD) (:absx #xBD) (:absy #xB9)
;;;;        (:indx #xA1) (:indy #xB1) (:zpi #xB2 :cmos))
;;;;     (load-r +ra+ v))
;;;;
;;;; An entry is (mode opcode feature...): the models whose features include
;;;; all of FEATURES (after the DEFOP's own, (defop (lax :undoc) ...)) have it;
;;;; a feature (not F) asks for the models without F.
;;;; For each loaded model (model.lisp) and each of its entries DEFOP is a
;;;; DEFINSN of the model's ISA named MNEMONIC-MODE (LDA-ABSX; an opcode
;;;; suffix, NOP-IMP-1A, where a name is taken), whose encoding is the
;;;; model's instruction word: the operand bytes (fields, MODES below) above
;;;; the opcode, the bytes the instruction does not have undecoded. Its body
;;;; is the addressing mode's cycles, the access's, and BODY:
;;;;
;;;;   :read   BODY with V the operand (the immediate byte, or the byte read
;;;;           at the effective address EA)
;;;;   :write  BODY's value written at EA
;;;;   :rmw    V read at EA, the dummy cycle, BODY's value written at EA; in
;;;;           mode :acc V is A and BODY's value goes to A
;;;;   :rmws   as :rmw; on the 65C02 its absolute,X form fixes the high byte
;;;;           only on a page crossing (the shifts and rotates, [W65C02S]
;;;;           table 5-7 note 6)
;;;;   :imp    the implied mode's dummy read of the next byte, then BODY
;;;;   :none   BODY does every cycle after the opcode's itself (branches,
;;;;           jumps, the stack, BRK)
;;;;
;;;; In BODY the symbol THIS-MODE is the entry's mode (a keyword), for a
;;;; macro that differs by mode when it expands (alu.lisp DECIMAL-CYCLE).
;;;;
;;;; The cycles are [64DOC]'s for the NMOS core and [W65C02S]'s for the
;;;; 65C02 (cycle.lisp), checked against [SST65X02]. The table of every
;;;; operation (M6502-OPS) is what the decoder's lengths, the assembler, the
;;;; encoders and the facts of cycles (cycles.lisp) read: nothing is written
;;;; twice.

(in-package :isa.m6502)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defstruct (m6502-op (:conc-name m6502-op-))
    name mnemonic opcode mode access features models doc)

  (defvar *m6502-ops* nil "every DEFOP entry, the last defined first")

  ;; mode  bytes  the operand fields above the opcode, MSB first  the assembler's operands
  (defparameter *m6502-modes*
    '((:imp   1 ""            ())
      (:acc   1 ""            ())
      (:imm   2 "imm:8"       (imm))
      (:zp    2 "zp:8"        (zp))
      (:zpx   2 "zp:8"        (zp))
      (:zpy   2 "zp:8"        (zp))
      (:indx  2 "zp:8"        (zp))
      (:indy  2 "zp:8"        (zp))
      (:zpi   2 "zp:8"        (zp))
      (:rel   2 "rel:8"       (rel))
      (:abs   3 "addr:16"     (addr))
      (:absx  3 "addr:16"     (addr))
      (:absy  3 "addr:16"     (addr))
      (:ind   3 "addr:16"     (addr))
      (:absxi 3 "addr:16"     (addr))
      (:zprel 3 "rel:8 zp:8"  (zp rel))))

  (defun m6502-mode (mode)
    (or (assoc mode *m6502-modes*) (error "no 6502 addressing mode ~S" mode)))

  (defun m6502-mode-length (mode)
    "the bytes of an instruction in MODE, its opcode included"
    (second (m6502-mode mode)))

  (defun m6502-mode-operands (mode)
    "the fields the assembler takes for MODE, in order"
    (fourth (m6502-mode mode)))

  (defun m6502-encoding (mode opcode bits)
    "the DEFINSN encoding of OPCODE in MODE in a BITS-bit instruction word"
    (let ((pad (- bits (* 8 (m6502-mode-length mode)))))
      (format nil "~A ~A ~8,'0B" (make-string pad :initial-element #\-) (third (m6502-mode mode)) opcode)))

  (defun m6502-ops ()
    "every operation entry, in definition order"
    (reverse *m6502-ops*))

  (defun m6502-op (model opcode)
    "the entry of OPCODE in MODEL (a keyword), or nil"
    (find-if (lambda (o) (and (= (m6502-op-opcode o) opcode) (member model (m6502-op-models o))))
             *m6502-ops*))

  (defun m6502-model-opcodes (model)
    "MODEL's entries, by opcode"
    (sort (remove-if-not (lambda (o) (member model (m6502-op-models o))) (m6502-ops))
          #'< :key #'m6502-op-opcode))

  (defun m6502-op-name-for (mnemonic mode opcode)
    "the instruction's name: MNEMONIC-MODE, or with the opcode when another
     opcode has that name already"
    (let ((base (intern (format nil "~A-~A" (symbol-name mnemonic) (symbol-name mode)) :isa.m6502)))
      (if (find-if (lambda (o) (and (eq (m6502-op-name o) base) (/= (m6502-op-opcode o) opcode))) *m6502-ops*)
          (intern (format nil "~A-~2,'0X" (symbol-name base) opcode) :isa.m6502)
          base)))

  (defun m6502-entry-models (features)
    "the build's models whose features include FEATURES; a feature (not F)
     takes the models without F"
    (remove-if-not (lambda (m)
                     (every (lambda (f) (if (consp f)
                                            (not (m6502-model-has m (second f)))
                                            (m6502-model-has m f)))
                            features))
                   (m6502-models)))

  ;; on a machine's bus (bus.lisp) the operand fields are the bytes the fetch cycles read, not the instruction word
  ;; the step read ahead (exec.lisp): each (fetch K) of FORM becomes its read cycle, whose byte goes into the field
  ;; that byte K holds in MODE (addr's low byte, then its high one; imm, zp or rel; BBR's zp, then rel). So a byte
  ;; that changes between the read ahead and its cycle is the one taken: JSR's high byte read after its pushes, an
  ;; instruction run from an I/O register or from a data bus a DMA changed [ACCURACYCOIN "JSR Edge Cases", "APU
  ;; Register Activation"]. Without a bus FORM stays as it is: the fields are the word's
  (defun m6502-fetch-fields (mode form)
    (let ((byte1 (case mode
                   (:imm 'imm) ((:zp :zpx :zpy :indx :indy :zpi :zprel) 'zp) (:rel 'rel)
                   ((:abs :absx :absy :ind :absxi) 'addr) (t nil))))
      (labels ((read-into (k)
                 (let ((b `(bus-rd (+ (insn-pc) ,k))))
                   (cond ((and (= k 1) (eq byte1 'addr)) `(progn (setq addr (logior (logand addr #xFF00) ,b)) nil))
                         ((and (= k 2) (eq byte1 'addr)) `(progn (setq addr (logior (logand addr #xFF) (ash ,b 8))) nil))
                         ((and (= k 1) byte1) `(progn (setq ,byte1 ,b) nil))
                         ((and (= k 2) (eq mode :zprel)) `(progn (setq rel ,b) nil))
                         (t `(fetch ,k)))))
               (walk (f)
                 (cond ((and (consp f) (eq (car f) 'fetch) (integerp (second f)) (null (cddr f)))
                        (read-into (second f)))
                       ((consp f) (cons (walk (car f)) (walk (cdr f))))
                       (t f))))
        (if *m6502-bus* (walk form) form))))

  ;; the body of an entry: the mode's cycles and the access's around BODY
  (defun m6502-operand-form (mode access body)
    (flet ((with-ea (ea-form)
             (ecase access
               (:read `(let* ((ea ,ea-form) (v (bus-rd ea))) (declare (ignorable ea)) ,@body))
               (:write `(let ((ea ,ea-form)) (bus-wr ea (progn ,@body))))
               ((:rmw :rmws) `(let* ((ea ,ea-form) (v (bus-rd ea)))
                                (rmw-dummy ea v)
                                (bus-wr ea (progn ,@body)))))))
      (if (eq access :none)
       `(progn ,@body)
       (ecase mode
        (:imp (ecase access
                (:imp `(progn (fetch 1) ,@body))))
        (:acc (ecase access
                ((:rmw :rmws) `(progn (fetch 1) (let ((v (reg-a))) (set-r8 +ra+ (progn ,@body)))))))
        (:imm (ecase access
                (:read `(progn (fetch 1) (let ((v imm) (ea (wrap 16 (+ (insn-pc) 1))))
                                           (declare (ignorable ea)) ,@body)))))
        (:zp `(progn (fetch 1) ,(with-ea '(zpa zp))))
        (:zpx `(progn (fetch 1) (zp-index-dummy) ,(with-ea '(zpa (+ zp (reg-x))))))
        (:zpy `(progn (fetch 1) (zp-index-dummy) ,(with-ea '(zpa (+ zp (reg-y))))))
        (:abs `(progn (fetch 1) (fetch 2) ,(with-ea 'addr)))
        ((:absx :absy)
         `(progn (fetch 1) (fetch 2)
                 ,(with-ea `(indexed addr ,(if (eq mode :absx) '(reg-x) '(reg-y)) ,access 2))))
        (:indx `(progn (fetch 1) (zp-index-dummy) ,(with-ea '(zp-word (+ zp (reg-x))))))
        (:indy `(progn (fetch 1) ,(with-ea `(indexed (zp-word zp) (reg-y) ,access 1))))
        (:zpi `(progn (fetch 1) ,(with-ea '(zp-word zp))))
        ((:rel :ind :absxi :zprel)
         (error "DEFOP: the mode ~S takes the access :none" mode)))))))

;; the cycle between a zero-page indexed address's base and its sum: a
;; read of the base [64DOC] "Zero page indexed addressing", on the 65C02
;; too [SST65X02]
(defmacro zp-index-dummy ()
  `(bus-rd (zpa zp)))

;; an indexed address: BASE plus INDEX, its fix cycle as ACCESS spends it
;; (cycle.lisp INDEX-FIX); LAST: the instruction's last byte, which the
;; 65C02's fix cycle reads
(defmacro indexed (base index access last)
  (let ((b (gensym "BASE")) (e (gensym "EA")))
    `(let* ((,b ,base) (,e (wrap 16 (+ ,b ,index))))
       ,(ecase access
          (:read `(when (crossed ,b ,e) (index-fix ,b ,e ,last)))
          (:rmws `(feature-case (:nmos (index-fix ,b ,e ,last))
                                (t (when (crossed ,b ,e) (index-fix ,b ,e ,last)))))
          ((:write :rmw :none) `(index-fix ,b ,e ,last)))
       ,e)))

;; the cycle of a read-modify-write between its read and its write: the
;; NMOS core writes the old value back [64DOC] "Read-Modify-Write
;; instructions"; the 65C02 reads the address again [W65C02S] table 5-7
(defmacro rmw-dummy (ea v)
  `(feature-case
     (:nmos (bus-wr ,ea ,v))
     (t (bus-rd ,ea))))

(defmacro defop (name doc access entries &body body)
  (let* ((mnemonic (if (consp name) (car name) name))
         (base-features (if (consp name) (cdr name) nil))
         (forms nil))
    (dolist (e entries)
      (destructuring-bind (mode opcode &rest features) e
        (let* ((features (append base-features features))
               (models (m6502-entry-models features))
               (iname (m6502-op-name-for mnemonic mode opcode))
               (op (make-m6502-op :name iname :mnemonic mnemonic :opcode opcode :mode mode :access access
                                  :features features :models models :doc doc)))
          (dolist (m models)
            (let ((other (m6502-op m opcode)))
              (when (and other (not (eq (m6502-op-name other) iname)))
                (error "DEFOP ~A: the opcode ~2,'0X of ~(~A~) is ~A already" mnemonic opcode m (m6502-op-name other)))))
          (setq *m6502-ops* (cons op (remove-if (lambda (o) (and (eq (m6502-op-name o) iname)
                                                                  (= (m6502-op-opcode o) opcode)
                                                                  (equal (m6502-op-features o) features)))
                                                *m6502-ops*)))
          (dolist (m models)
            (push `(definsn ,(m6502-model-isa m) ,iname
                     ,(m6502-encoding mode opcode (m6502-model-prop m :insn-bits))
                     (:asm ,(string-downcase (symbol-name mnemonic)) ,mode ,@(m6502-mode-operands mode))
                     (:doc ,doc)
                     ,(m6502-fetch-fields mode (m6502-operand-form mode access (subst mode 'this-mode body))))
                  forms)))))
    `(progn
       (eval-when (:compile-toplevel :load-toplevel :execute)
         ,@(mapcar (lambda (e)
                     (destructuring-bind (mode opcode &rest features) e
                       `(m6502-register-op ',mnemonic ',mode ,opcode ',access
                                           ',(append base-features features) ,doc)))
                   entries))
       ,@(nreverse forms)
       ',mnemonic)))

;; the table entry of a DEFOP at load time (ECL loads the expansion; the
;; macro registered it while expanding)
(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun m6502-register-op (mnemonic mode opcode access features doc)
    (unless (find-if (lambda (o) (and (= (m6502-op-opcode o) opcode) (eq (m6502-op-mode o) mode)
                                      (eq (m6502-op-mnemonic o) mnemonic) (equal (m6502-op-features o) features)))
                     *m6502-ops*)
      (push (make-m6502-op :name (m6502-op-name-for mnemonic mode opcode) :mnemonic mnemonic :opcode opcode
                           :mode mode :access access :features features
                           :models (m6502-entry-models features) :doc doc)
            *m6502-ops*))))
