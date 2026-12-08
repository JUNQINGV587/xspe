;;;; dis.lisp - the x86-64 disassembler of the kit's --explore: X86-DECODE's form, printed from its declaration.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;;   (x86-dis buf pos)   write the instruction at POS of BUF (a block the
;;;;                       recompiler wrote) as text -> its length in bytes,
;;;;                       or 0 when no form has its encoding (nothing written)
;;;;
;;;; Nothing here knows an instruction: X86-DECODE (enc.lisp) finds the form
;;;; and its operands' fields, and the form's own declaration (defx86.lisp)
;;;; gives the rest. The mnemonic is the form's name up to its first dot
;;;; (add.r/m64.r64 -> add); the operands are the form's, in its order (the
;;;; SDM's: the destination first), each by its role and class:
;;;;
;;;;   :reg :rm :vvvv :opreg :is4   a register of its class and width (gpr: rax
;;;;                                eax ax al, vec: xmm ymm zmm, sreg); a memory
;;;;                                r/m as SIZE ptr [base + index*scale + disp]
;;;;   :imm                         the immediate, in hex, its width's bits (sign
;;;;                                extended where the form says :sext)
;;;;   :imm rel                     the target as an offset in BUF
;;;;   :fixed                       the register the form names (shl's cl), or 1
;;;;
;;;; Intel's operand order and register names, lower case, as objdump -M intel
;;;; writes them [SDM] Vol. 2A, 3.1.1. The tables are made at build time from
;;;; the forms (DEFINE-X86-DIS-TABLES), so this file is loaded only in a build
;;;; that disassembles: a kit with the explore switch (cmake/switch.cmake).

(in-package :isa.x86)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defparameter *x86-dis-roles* '(:reg 1 :rm 2 :vvvv 3 :imm 4 :opreg 6 :fixed 7 :is4 8)
    "an operand's role as the tables keep it (5: an :imm of class rel)")
  (defparameter *x86-dis-classes* '(gpr 0 vec 1 mem 2 imm 3 rel 4 sreg 5 one 6))

  (defun x86-dis-mnemonic (f)
    "form F's mnemonic: its name up to the first dot, lower case"
    (let ((s (string-downcase (symbol-name (x86f-name f)))))
      (subseq s 0 (or (position #\. s) (position #\~ s) (length s)))))

  (defun x86-dis-operand (o &optional address)
    "operand O of a form (defx86.lisp: (name role class width access ...)) packed: role (4 bits), class (3), width
     (10), memory width (10), fixed register (4), sign extended (1); ADDRESS: the form reads no memory (lea), so its
     memory operand has no size"
    (destructuring-bind (name role class width &rest more) o
      (declare (ignore name))
      (let* ((r (if (and (eq role :imm) (eq class 'rel)) 5 (or (getf *x86-dis-roles* role) 0)))
             (c (or (getf *x86-dis-classes* (intern (symbol-name class) :isa.x86)) 0))
             (memw (if address 0 (or (getf (rest more) :mem) 0)))
             (fixed (or (getf (rest more) :fixed) 0))
             (sext (if (getf (rest more) :sext) 1 0)))
        (unless (and (integerp width) (< width 1024) (integerp memw) (< memw 1024) (integerp fixed) (< fixed 16))
          (error "x86-dis: operand ~S does not fit the table" o))
        (logior r (ash c 4) (ash width 7) (ash memw 17) (ash fixed 27) (ash sext 31))))))

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defvar *x86-dis-loaded* t "the kit has X86-DIS (src/run/explore.lisp asks)"))

(defconstant +x86-dis-ops+ 5 "the operands a form has at most, as the tables keep them")

(defmacro define-x86-dis-tables ()
  (let* ((forms (x86-form-list)) (chars nil) (nchars 0) (seen (make-hash-table :test 'equal))
         (mn nil) (ops nil))
    (dolist (f forms)
      (let* ((m (x86-dis-mnemonic f)) (at (gethash m seen)))
        (unless at
          (setq at nchars)
          (setf (gethash m seen) at)
          (loop for c across m do (push (char-code c) chars))
          (incf nchars (length m)))
        (when (>= (length m) 32) (error "x86-dis: mnemonic ~A is 32 characters or more" m))
        (push (logior (ash at 5) (length m)) mn)
        (let ((os (x86f-operands f)))
          (when (> (length os) +x86-dis-ops+)
            (error "x86-dis: ~S has ~D operands, the tables ~D" (x86f-name f) (length os) +x86-dis-ops+))
          (dotimes (k +x86-dis-ops+)
            (push (if (< k (length os)) (x86-dis-operand (nth k os) (string= m "lea")) 0) ops)))))
    `(progn
       (declaim (type (simple-array (unsigned-byte 8) (,nchars)) *x86-dis-chars*)
                (type (simple-array (unsigned-byte 32) (,(length forms))) *x86-dis-mn*)
                (type (simple-array (unsigned-byte 32) (,(* +x86-dis-ops+ (length forms)))) *x86-dis-ops*))
       (defparameter *x86-dis-chars*
         (make-array ,nchars :element-type '(unsigned-byte 8) :initial-contents ',(nreverse chars))
         "the mnemonics' characters")
       (defparameter *x86-dis-mn*
         (make-array ,(length forms) :element-type '(unsigned-byte 32) :initial-contents ',(nreverse mn))
         "each form's mnemonic: its start in *X86-DIS-CHARS* * 32 + its length")
       (defparameter *x86-dis-ops*
         (make-array ,(* +x86-dis-ops+ (length forms)) :element-type '(unsigned-byte 32)
                                                      :initial-contents ',(nreverse ops))
         "each form's operands, packed (X86-DIS-OPERAND), 0 after its last"))))

(define-x86-dis-tables)

(defparameter *x86-dis-insn* (make-x86-insn) "the instruction X86-DIS decodes")

(defmacro x86-dis-names (n &rest names)
  "write the name N indexes in NAMES"
  `(case ,n
     ,@(loop for s in names for k from 0 collect `(,k (host-write-string ,s)))
     (t (host-write-string "?"))))

(defun x86-dis-gpr (n width)
  "general register N of WIDTH bits"
  (declare (type u8 n) (type u32 width))
  (case width
    (64 (x86-dis-names n "rax" "rcx" "rdx" "rbx" "rsp" "rbp" "rsi" "rdi"
                       "r8" "r9" "r10" "r11" "r12" "r13" "r14" "r15"))
    (32 (x86-dis-names n "eax" "ecx" "edx" "ebx" "esp" "ebp" "esi" "edi"
                       "r8d" "r9d" "r10d" "r11d" "r12d" "r13d" "r14d" "r15d"))
    (16 (x86-dis-names n "ax" "cx" "dx" "bx" "sp" "bp" "si" "di"
                       "r8w" "r9w" "r10w" "r11w" "r12w" "r13w" "r14w" "r15w"))
    (t (x86-dis-names n "al" "cl" "dl" "bl" "spl" "bpl" "sil" "dil"
                      "r8b" "r9b" "r10b" "r11b" "r12b" "r13b" "r14b" "r15b")))
  nil)

(defun x86-dis-reg (class width n)
  "register N of CLASS (*x86-dis-classes*) and WIDTH"
  (declare (type u8 class n) (type u32 width))
  (case class
    (1 (case width (512 (host-write-string "zmm")) (256 (host-write-string "ymm")) (t (host-write-string "xmm")))
       (host-write-udec n))
    (5 (x86-dis-names n "es" "cs" "ss" "ds" "fs" "gs"))
    (t (x86-dis-gpr n (if (= width 0) 64 width))))
  nil)

(defun x86-dis-bits (v width)
  "the low WIDTH bits of V (8, 16, 32; else all 64)"
  (declare (type u64 v) (type u32 width))
  (case width (8 (wrap 8 v)) (16 (wrap 16 v)) (32 (wrap 32 v)) (t v)))

(defun x86-dis-sext (v width)
  "the low WIDTH bits of V (8, 16, 32; else all 64), sign extended"
  (declare (type u64 v) (type u32 width))
  (case width (8 (sext 8 (wrap 8 v))) (16 (sext 16 (wrap 16 v))) (32 (sext 32 (wrap 32 v))) (t (sext 64 v))))

(defun x86-dis-signed (v)
  "V, a signed number, in hex: 0x10, -0x8"
  (declare (type (signed-byte 64) v))
  (if (< v 0)
      (progn (host-write-string "-0x") (host-write-hex (wrap 64 (- 0 v)) 1))
      (progn (host-write-string "0x") (host-write-hex v 1)))
  nil)

(defun x86-dis-mem (memw)
  "the decoded memory operand, its size MEMW bits"
  (declare (type u32 memw))
  (let ((i *x86-dis-insn*))
    (case memw
      (8 (host-write-string "byte ptr "))
      (16 (host-write-string "word ptr "))
      (32 (host-write-string "dword ptr "))
      (64 (host-write-string "qword ptr "))
      (80 (host-write-string "tbyte ptr "))
      (128 (host-write-string "xmmword ptr "))
      (256 (host-write-string "ymmword ptr "))
      (512 (host-write-string "zmmword ptr "))
      (t nil))
    (host-write-string "[")
    (if (= (x86i-base i) 16)
        (host-write-string "rip")
        (x86-dis-gpr (x86i-base i) 64))
    (unless (= (x86i-index i) 16)
      (host-write-string " + ")
      (x86-dis-gpr (x86i-index i) 64)
      (host-write-string "*")
      (host-write-udec (x86i-scale i)))
    (unless (= (x86i-disp i) 0)
      (if (< (x86i-disp i) 0)
          (progn (host-write-string " - 0x") (host-write-hex (- 0 (x86i-disp i)) 1))
          (progn (host-write-string " + 0x") (host-write-hex (x86i-disp i) 1))))
    (host-write-string "]"))
  nil)

(defun x86-dis-operand-write (o pos)
  "operand O (packed) of the decoded instruction at POS"
  (declare (type u32 o pos))
  (let ((i *x86-dis-insn*) (role (ldb (byte 4 0) o)) (class (ldb (byte 3 4) o)) (width (ldb (byte 10 7) o))
        (memw (ldb (byte 10 17) o)) (fixed (ldb (byte 4 27) o)) (sext (ldb (byte 1 31) o)))
    (declare (type u8 role class) (type u32 width memw))
    (case role
      (1 (x86-dis-reg class width (x86i-reg i)))
      (3 (x86-dis-reg class width (x86i-vvvv i)))
      (6 (x86-dis-reg class width (x86i-rm i)))
      (8 (x86-dis-reg class width (ldb (byte 4 4) (x86i-imm i))))
      (2 (if (= (x86i-mem i) 1)
             (x86-dis-mem (if (or (> memw 0) (= class 2)) memw width))
             (x86-dis-reg class width (x86i-rm i))))
      (4 (if (= sext 1)
             (x86-dis-signed (x86-dis-sext (x86i-imm i) width))
             (progn (host-write-string "0x")
                    (host-write-hex (x86-dis-bits (x86i-imm i) width) 1))))
      (5 (host-write-string "0x")
         (host-write-hex (wrap 32 (+ pos (x86i-len i) (x86-dis-sext (x86i-imm i) width))) 4))
      (7 (if (= class 6) (host-write-string "1") (x86-dis-reg class width fixed)))
      (t (host-write-string "?"))))
  nil)

(defun x86-dis (buf pos)
  "the instruction at POS of BUF as text -> its length, 0 when no form has its encoding"
  (declare (type u32 pos))
  (let ((form (x86-decode buf pos *x86-dis-insn*)))
    (declare (type (signed-byte 32) form))
    (if (< form 0)
        0
        (let* ((m (aref *x86-dis-mn* form)) (at (ash m -5)) (n (logand m 31)) (first 1))
          (declare (type u32 m at n) (type u8 first))
          (dotimes (k n) (host-write-char (aref *x86-dis-chars* (+ at k))))
          (dotimes (k +x86-dis-ops+)
            (let ((o (aref *x86-dis-ops* (+ (* +x86-dis-ops+ form) k))))
              (declare (type u32 o))
              (unless (= o 0)
                (if (= first 1) (host-write-string " ") (host-write-string ", "))
                (setq first 0)
                (x86-dis-operand-write o pos))))
          (x86i-len *x86-dis-insn*)))))
