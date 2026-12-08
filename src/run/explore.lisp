;;;; explore.lisp - --explore FILE: the main CPU's assembly through the kit's recompiler, the host code written.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The kit as a Compiler Explorer (tools/gui's Explore tab; docs/run.md,
;;;; "Explore"). In a build with the explore switch and a recompiler
;;;; (src/files.cmake loads this file after the machine's main.lisp), it
;;;; defines EXPLORE-MAIN again (machine.lisp's refuses):
;;;;
;;;;   1. FILE is read (host-arg-file-read) and assembled in two passes, its
;;;;      labels first: a line is [label:] [mnemonic operand, ...] or
;;;;      [label:] .word V, ... (.long, .inst, .4byte) or .org ADDRESS (before
;;;;      the first word; 0x10000 without one). A comment starts at ; or //,
;;;;      or at # first on a line. A mnemonic is the guest's assembler's
;;;;      (src/rec/explore.lisp: the tables of its ISA's asm.lisp); an operand
;;;;      is a number (decimal, 0x hex, - for a negative one), a register as
;;;;      letters then its number (r3, f1, cr7: the number is the field's), or
;;;;      a label. Parentheses separate operands as commas do: lwz r5, 8(r3).
;;;;   2. The words go through the guest's own translator, block after block
;;;;      (REC-EXPLORE-TRANSLATE: the same as a game's, its words the file's).
;;;;   3. Each block is written: its parts (the exit sequence, the entry, each
;;;;      guest instruction's code, the end, its constants), each host
;;;;      instruction as OFFSET: BYTES  TEXT (isa.x86's X86-DIS), the guest's as
;;;;      ; ADDRESS: WORD  SOURCE  [name in the description, native or interpreted].
;;;;
;;;; An error is one line on stderr, FILE:LINE: words, and the status is 1;
;;;; nothing is written on stdout then. Status 0 after the blocks.

(in-package :run)

;; the file named by command-line argument I (0 = the first after the program name) read into BUF, at most MAX
;; bytes -> its length; -1 when it cannot be read, -2 when it is longer than MAX
(defhost host-arg-file-read ((i u32) (buf (simple-array (unsigned-byte 8) (65536))) (max u32)) s32
  (let ((path (nth i lib:*ref-host-args*)))
    (if (and path (probe-file path))
        (with-open-file (s path :element-type '(unsigned-byte 8))
          (let ((n (file-length s)))
            (if (> n max)
                -2
                (progn (read-sequence buf s :end n) n))))
        -1)))

(defmacro define-explore (&body body)
  "BODY in a build whose main CPU's recompiler has the explorer (src/rec/explore.lisp's DEFINE-REC-EXPLORE ran in
   its guest's glue), else nothing: machine.lisp's EXPLORE-MAIN refuses"
  (let ((s (find-symbol "*REC-EXPLORE-GUEST*" :rec)))
    (when (and s (boundp s) (symbol-value s))
      `(progn ,@body))))

(defmacro explore-say (control)
  "write CONTROL (a FORMAT string) with the explored guest's ISA, lower case, for its ~A"
  `(host-write-string ,(format nil control (string-downcase (symbol-name (symbol-value (find-symbol "*REC-EXPLORE-ISA*" :rec)))))))

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun explore-host-dis-p ()
    "does the kit disassemble its host's code (isa.x86's X86-DIS, src/isa/x86/dis.lisp, on an x86-64 host)?"
    (let ((loaded (find-symbol "*X86-DIS-LOADED*" :isa.x86)) (i386 (find-symbol "REC-I386-P" :rec)))
      (and loaded (boundp loaded) (symbol-value loaded) (not (and i386 (fboundp i386) (funcall i386))) t))))

(defmacro xdirective-p (k end name)
  "is the text at K (to END) the directive NAME (a string literal of at most 5 bytes)?"
  (let ((cs (map 'list #'char-code name)))
    `(xword-is ,k ,end ,(length cs) ,@(loop for i below 5 collect (or (nth i cs) 0)))))

(defmacro xerror (&rest body)
  "the error of the line being read: kit: FILE:LINE: BODY's words (no LINE for the file), one line on stderr"
  `(progn
     (host-console-error 1)
     (host-write-string "kit: ")
     (say-arg *xarg*)
     (when (> *xlno* 0)
       (host-write-string ":")
       (host-write-udec *xlno*))
     (host-write-string ": ")
     ,@body
     (host-newline)
     (host-console-error 0)
     nil))

(defmacro xdis-len (pos)
  "the length of the host instruction at POS of the block, 0 when the kit has no disassembler or it decodes none"
  (if (explore-host-dis-p)
      `(let ((form (isa.x86::x86-decode rec::*rec-code* ,pos isa.x86::*x86-dis-insn*)))
         (declare (type (signed-byte 32) form))
         (if (< form 0) 0 (isa.x86::x86i-len isa.x86::*x86-dis-insn*)))
      0))

(defmacro xdis-text (pos)
  "the host instruction at POS of the block as text"
  (if (explore-host-dis-p) `(isa.x86::x86-dis rec::*rec-code* ,pos) nil))

(define-explore

(defconstant +xt-max+ 65536)
(defconstant +xlabels-max+ 256)
(defconstant +xops-max+ 8)

(declaim (type (simple-array u8 (65536)) *xt*)
         (type u32 *xt-len* *xarg* *xlno* *xnlabels* *xnops* *xwords*)
         (type (simple-array u32 (256)) *xlab-at* *xlab-len*)
         (type (simple-array u64 (256)) *xlab-addr*)
         (type (simple-array u32 (4096)) *xword-line* *xword-lno*)
         (type (simple-array u8 (4096)) *xword-raw*)
         (type (simple-array u64 (8)) *xop-v*)
         (type (simple-array u8 (8)) *xop-label*)
         (type u64 *xnum* *xorg*))
(defparameter *xt* (make-array 65536 :element-type '(unsigned-byte 8) :initial-element 0) "FILE's text")
(defparameter *xt-len* 0)
(defparameter *xarg* 0 "FILE's argument, for the errors")
(defparameter *xlno* 0 "the line being read, from 1")
(defparameter *xnlabels* 0)
(defparameter *xlab-at* (make-array 256 :element-type '(unsigned-byte 32) :initial-element 0) "each label's name in the text")
(defparameter *xlab-len* (make-array 256 :element-type '(unsigned-byte 32) :initial-element 0))
(defparameter *xlab-addr* (make-array 256 :element-type '(unsigned-byte 64) :initial-element 0) "its address")
(defparameter *xwords* 0 "the words assembled so far")
(defparameter *xword-line* (make-array 4096 :element-type '(unsigned-byte 32) :initial-element 0)
  "each word's source: where its line's statement starts in the text")
(defparameter *xword-lno* (make-array 4096 :element-type '(unsigned-byte 32) :initial-element 0) "its line")
(defparameter *xword-raw* (make-array 4096 :element-type '(unsigned-byte 8) :initial-element 0) "1: a .word's")
(defparameter *xnops* 0)
(defparameter *xop-v* (make-array 8 :element-type '(unsigned-byte 64) :initial-element 0) "an instruction's operands")
(defparameter *xop-label* (make-array 8 :element-type '(unsigned-byte 8) :initial-element 0) "1: the operand is a label's address")
(defparameter *xnum* 0 "XNUMBER's value")
(defparameter *xorg* #x10000 "the first word's address")

;;; ---- characters --------------------------------------------------------------------------------

(defun xc (k)
  "the text's byte at K, 10 (a newline) past its end"
  (declare (type u32 k))
  (if (< k *xt-len*) (aref *xt* k) 10))

(defun xblank-p (c) (declare (type u32 c)) (or (= c 32) (= c 9) (= c 13)))
(defun xdigit-p (c) (declare (type u32 c)) (and (>= c 48) (<= c 57)))
(defun xletter-p (c) (declare (type u32 c)) (or (and (>= c 97) (<= c 122)) (and (>= c 65) (<= c 90))))
(defun xlower (c) (declare (type u32 c)) (if (and (>= c 65) (<= c 90)) (+ c 32) c))
(defun xname-char-p (c) (declare (type u32 c)) (or (xletter-p c) (xdigit-p c) (= c 95) (= c 46) (= c 36)))
(defun xsep-p (c) (declare (type u32 c)) (or (xblank-p c) (= c 44) (= c 40) (= c 41)))

(defun xskip (k end)
  "past the blanks from K"
  (declare (type u32 k end))
  (loop (when (or (>= k end) (not (xblank-p (xc k)))) (return k)) (setq k (+ k 1))))

(defun xline-next (k)
  "the start of the line after the one at K"
  (declare (type u32 k))
  (loop (when (>= k *xt-len*) (return *xt-len*))
        (when (= (aref *xt* k) 10) (return (+ k 1)))
        (setq k (+ k 1))))

(defun xline-end (k)
  "where the line at K ends, its comment cut: at ; or //, or at # first on the line; blanks before it too"
  (declare (type u32 k))
  (let ((e k) (first (xskip k *xt-len*)))
    (declare (type u32 e first))
    (if (and (< first *xt-len*) (= (aref *xt* first) 35))
        first
        (progn
          (loop (let ((c (xc e)))
                  (when (or (= c 10) (= c 59) (and (= c 47) (= (xc (+ e 1)) 47))) (return))
                  (setq e (+ e 1))))
          (loop (when (or (<= e k) (not (xblank-p (xc (- e 1))))) (return)) (setq e (- e 1)))
          e))))

(defun xname-end (k end)
  "the end of the name at K"
  (declare (type u32 k end))
  (loop (when (or (>= k end) (not (xname-char-p (xc k)))) (return k)) (setq k (+ k 1))))

(defun xsame-p (a alen b blen)
  "are the text's names at A and B (of ALEN and BLEN bytes) the same?"
  (declare (type u32 a alen b blen))
  (and (= alen blen)
       (let ((k 0))
         (declare (type u32 k))
         (loop (when (>= k alen) (return t))
               (unless (= (xc (+ a k)) (xc (+ b k))) (return nil))
               (setq k (+ k 1))))))

(defun xword-is (k end literal-len c0 c1 c2 c3 c4)
  "is the text at K (to END) the directive of LITERAL-LEN bytes C0... (lower case)?"
  (declare (type u32 k end literal-len c0 c1 c2 c3 c4))
  (and (= (- end k) literal-len)
       (= (xlower (xc k)) c0) (or (< literal-len 2) (= (xlower (xc (+ k 1))) c1))
       (or (< literal-len 3) (= (xlower (xc (+ k 2))) c2)) (or (< literal-len 4) (= (xlower (xc (+ k 3))) c3))
       (or (< literal-len 5) (= (xlower (xc (+ k 4))) c4))))


;;; ---- errors ------------------------------------------------------------------------------------

(defun xsay-text (a b)
  "the text from A to B"
  (declare (type u32 a b))
  (loop (when (>= a b) (return)) (host-write-char (xc a)) (setq a (+ a 1)))
  nil)

;;; ---- numbers, operands -------------------------------------------------------------------------

(defun xnumber (a b)
  "the text from A to B as a number (decimal, 0x hex, - first for a negative one) into *XNUM* -> T, or NIL"
  (declare (type u32 a b))
  (let ((neg 0) (base 10) (v 0) (digits 0))
    (declare (type u8 neg base) (type u64 v) (type u32 digits))
    (when (and (< a b) (= (xc a) 45)) (setq neg 1 a (+ a 1)))
    (when (and (< (+ a 1) b) (= (xc a) 48) (= (xlower (xc (+ a 1))) 120)) (setq base 16 a (+ a 2)))
    (loop (when (>= a b) (return))
          (let* ((c (xlower (xc a)))
                 (d (cond ((xdigit-p c) (- c 48)) ((and (>= c 97) (<= c 102)) (- c 87)) (t 255))))
            (declare (type u32 c d))
            (when (>= d base) (return-from xnumber nil))
            (setq v (wrap 64 (+ (* v base) d)) digits (+ digits 1) a (+ a 1))))
    (when (= digits 0) (return-from xnumber nil))
    (setq *xnum* (if (= neg 1) (wrap 64 (- 0 v)) v))
    t))

(defun xlabel (a b)
  "the label named by the text from A to B -> its index, or #xFFFFFFFF"
  (declare (type u32 a b))
  (let ((k 0))
    (declare (type u32 k))
    (loop (when (>= k *xnlabels*) (return #xFFFFFFFF))
          (when (xsame-p (aref *xlab-at* k) (aref *xlab-len* k) a (- b a)) (return k))
          (setq k (+ k 1)))))

(defun xoperand (a b)
  "the operand from A to B into the next of *XOP-V* -> T, or NIL after the error"
  (declare (type u32 a b))
  (when (>= *xnops* +xops-max+)
    (xerror (host-write-string "more than 8 operands"))
    (return-from xoperand nil))
  (let ((s (if (or (= (xc a) 37) (= (xc a) 36)) (+ a 1) a))   ; % or $ before a register
        (lab (xlabel a b)))
    (declare (type u32 s lab))
    (setf (aref *xop-label* *xnops*) 0)
    (cond ((/= lab #xFFFFFFFF)
           (setf (aref *xop-v* *xnops*) (aref *xlab-addr* lab) (aref *xop-label* *xnops*) 1))
          ((xnumber s b) (setf (aref *xop-v* *xnops*) *xnum*))
          ;; a register: letters, then its number
          ((and (< s b) (xletter-p (xc s))
                (let ((k s)) (declare (type u32 k))
                  (loop (when (or (>= k b) (not (xletter-p (xc k)))) (return)) (setq k (+ k 1)))
                  (and (< k b) (xdigit-p (xc k)) (xnumber k b))))
           (setf (aref *xop-v* *xnops*) *xnum*))
          (t (xerror (host-write-string "'") (xsay-text a b)
                     (host-write-string "' is no number, register or label"))
             (return-from xoperand nil)))
    (setq *xnops* (+ *xnops* 1))
    t))

;;; ---- the assembler: the guest's tables (src/rec/explore.lisp) ----------------------------------

(defun xmnemonic-is (e a b)
  "is the text from A to B (any case) mnemonic E of the tables?"
  (declare (type u32 e a b))
  (let ((m (aref rec::*rec-xasm-off* e)) (mend (aref rec::*rec-xasm-off* (+ e 1))))
    (declare (type u32 m mend))
    (and (= (- mend m) (- b a))
         (loop (when (>= a b) (return t))
               (unless (= (xlower (xc a)) (aref rec::*rec-xasm-chars* m)) (return nil))
               (setq a (+ a 1) m (+ m 1))))))

(defun xencode (e pc a b)
  "mnemonic E of the tables with *XOP-V*'s operands at PC (its text from A to B) -> the word, or #xFFFFFFFF00000000
   after the error"
  (declare (type u32 e a b) (type u64 pc))
  (let ((w (aref rec::*rec-xasm-base* e)) (k 0))
    (declare (type u64 w) (type u32 k))
    (loop
      (when (>= k *xnops*) (return w))
      (let* ((d (aref rec::*rec-xasm-ops* (+ (* rec::+rec-xasm-ops+ e) k)))
             (rel (ldb (byte 1 0) d)) (align (ldb (byte 2 1) d)) (nbits (ldb (byte 6 3) d))
             (v (if (and (= rel 1) (= (aref *xop-label* k) 1))
                    (wrap 64 (- (aref *xop-v* k) pc))
                    (aref *xop-v* k))))
        (declare (type u64 d v) (type u8 rel align nbits))
        (unless (= (logand v (- (ash 1 align) 1)) 0)
          (xerror (host-write-string "operand ") (host-write-udec (+ k 1)) (host-write-string " of ")
                  (xsay-text a b) (host-write-string " must be a multiple of ") (host-write-udec (ash 1 align)))
          (return #xFFFFFFFF00000000))
        ;; its value as it is or as a negative number in NBITS bits: nothing beyond is dropped
        (unless (or (= (ash v (- 0 nbits)) 0) (= (ash (sext 64 v) (- 1 nbits)) -1))
          (xerror (host-write-string "operand ") (host-write-udec (+ k 1)) (host-write-string " of ")
                  (xsay-text a b) (host-write-string " does not fit its ") (host-write-udec nbits)
                  (host-write-string " bits"))
          (return #xFFFFFFFF00000000))
        (dotimes (p 3)
          (let* ((piece (ldb (byte 18 0) (ash d (- 0 (+ 9 (* 18 p))))))
                 (src (ldb (byte 6 0) piece)) (width (ldb (byte 6 6) piece)) (dst (ldb (byte 6 12) piece)))
            (declare (type u32 piece src width dst))
            (unless (= width 0)
              (setq w (logior w (ash (logand (ash v (- 0 src)) (- (ash 1 width) 1)) dst))))))
        (setq k (+ k 1))))))

(defun xassemble (a b pc)
  "the instruction from A to B at PC -> its word, or #xFFFFFFFF00000000 after the error"
  (declare (type u32 a b) (type u64 pc))
  (let* ((me (let ((k a)) (declare (type u32 k))
               (loop (when (or (>= k b) (xblank-p (xc k))) (return k)) (setq k (+ k 1)))))
         (k (xskip me b)))
    (declare (type u32 me k))
    (when (= rec::+rec-xasm-given+ 0)
      (xerror (explore-say "the ~A guest has no assembler in this kit (its glue gives none): write its words with .word"))
      (return-from xassemble #xFFFFFFFF00000000))
    ;; the operands
    (setq *xnops* 0)
    (loop
      (loop (when (or (>= k b) (not (xsep-p (xc k)))) (return)) (setq k (+ k 1)))
      (when (>= k b) (return))
      (let ((s k))
        (declare (type u32 s))
        (loop (when (or (>= k b) (xsep-p (xc k))) (return)) (setq k (+ k 1)))
        (unless (xoperand s k) (return-from xassemble #xFFFFFFFF00000000))))
    ;; the mnemonic with as many operands
    (let ((e 0) (named 0))
      (declare (type u32 e) (type u8 named))
      (loop
        (when (>= e rec::+rec-xasm-n+)
          (if (= named 1)
              (xerror (xsay-text a me) (host-write-string " does not take ") (host-write-udec *xnops*)
                      (host-write-string " operands"))
              (xerror (host-write-string "unknown mnemonic ") (xsay-text a me)))
          (return #xFFFFFFFF00000000))
        (when (xmnemonic-is e a me)
          (setq named 1)
          (when (= (aref rec::*rec-xasm-count* e) *xnops*)
            (return (xencode e pc a b))))
        (setq e (+ e 1))))))

;;; ---- the file, in two passes -------------------------------------------------------------------

(defun xpass (emit)
  "the text's lines: with EMIT 0 its labels and its words counted, with 1 the words assembled into the
   recompiler's *REC-XWORDS* -> T, or NIL after the error"
  (declare (type u8 emit))
  (let ((ls 0) (count 0))
    (declare (type u32 ls count))
    (setq *xlno* 0)
    (loop
      (when (>= ls *xt-len*) (return t))
      (setq *xlno* (+ *xlno* 1))
      (let* ((le (xline-end ls)) (k (xskip ls le)))
        (declare (type u32 le k))
        ;; a label: a name and a colon
        (let ((ne (xname-end k le)))
          (declare (type u32 ne))
          (when (and (> ne k) (< ne le) (= (xc ne) 58) (not (xdigit-p (xc k))))
            (when (= emit 0)
              (when (/= (xlabel k ne) #xFFFFFFFF)
                (xerror (host-write-string "the label ") (xsay-text k ne) (host-write-string " is defined twice"))
                (return nil))
              (when (>= *xnlabels* +xlabels-max+)
                (xerror (host-write-string "more than 256 labels"))
                (return nil))
              (setf (aref *xlab-at* *xnlabels*) k (aref *xlab-len* *xnlabels*) (- ne k)
                    (aref *xlab-addr* *xnlabels*) (wrap 64 (+ *xorg* (* 4 count))))
              (setq *xnlabels* (+ *xnlabels* 1)))
            (setq k (xskip (+ ne 1) le))))
        (when (< k le)
          (let ((de (let ((j k)) (declare (type u32 j))
                      (loop (when (or (>= j le) (xblank-p (xc j))) (return j)) (setq j (+ j 1))))))
            (declare (type u32 de))
            (cond
              ((xdirective-p k de ".org")
               (when (= emit 0)
                 (unless (and (= count 0) (xnumber (xskip de le) le))
                   (xerror (host-write-string ".org takes one number, before the first word"))
                   (return nil))
                 (setq *xorg* *xnum*)))
              ((or (xdirective-p k de ".word") (xdirective-p k de ".long") (xdirective-p k de ".inst")
                   (xdirective-p k de ".4byt"))
               (let ((j de))
                 (declare (type u32 j))
                 (loop
                   (loop (when (or (>= j le) (not (xsep-p (xc j)))) (return)) (setq j (+ j 1)))
                   (when (>= j le) (return))
                   (let ((s j))
                     (declare (type u32 s))
                     (loop (when (or (>= j le) (xsep-p (xc j))) (return)) (setq j (+ j 1)))
                     (unless (and (xnumber s j) (or (= (ash *xnum* -32) 0) (= (ash (sext 64 *xnum*) -31) -1)))
                       (xerror (host-write-string "'") (xsay-text s j) (host-write-string "' is no 32-bit word"))
                       (return-from xpass nil))
                     (when (>= count rec::+rec-xwords-max+)
                       (xerror (host-write-string "more than 4096 words"))
                       (return-from xpass nil))
                     (when (= emit 1)
                       (setf (aref rec::*rec-xwords* count) (wrap 32 *xnum*)
                             (aref *xword-line* count) k (aref *xword-lno* count) *xlno*
                             (aref *xword-raw* count) 1))
                     (setq count (+ count 1))))))
              ((= (xc k) 46)
               (xerror (host-write-string "unknown directive ") (xsay-text k de))
               (return nil))
              (t
               (when (>= count rec::+rec-xwords-max+)
                 (xerror (host-write-string "more than 4096 words"))
                 (return nil))
               (when (= emit 1)
                 (let ((w (xassemble k le (wrap 64 (+ *xorg* (* 4 count))))))
                   (declare (type u64 w))
                   (when (= w #xFFFFFFFF00000000) (return nil))
                   (setf (aref rec::*rec-xwords* count) (wrap 32 w)
                         (aref *xword-line* count) k (aref *xword-lno* count) *xlno*
                         (aref *xword-raw* count) 0)))
               (setq count (+ count 1))))))
        (setq *xwords* count)
        (setq ls (xline-next ls))))))

;;; ---- the blocks --------------------------------------------------------------------------------

(defun xhost-line (pos)
  "the host instruction at POS of the block: OFFSET: BYTES  TEXT -> its length"
  (declare (type u32 pos))
  (let ((len (xdis-len pos)))
    (declare (type u32 len))
    (host-write-hex pos 4)
    (host-write-string ": ")
    (dotimes (b (if (= len 0) 1 len))
      (host-write-hex (aref rec::*rec-code* (+ pos b)) 2)
      (host-write-string " "))
    (dotimes (b (if (< len 10) (- 10 (if (= len 0) 1 len)) 0))
      (host-write-string "   "))
    (host-write-string " ")
    (if (= len 0)
        (progn (host-write-string ".byte 0x") (host-write-hex (aref rec::*rec-code* pos) 2))
        (xdis-text pos))
    (host-newline)
    (if (= len 0) 1 len)))

(defun xhost-range (a b)
  "the block's host instructions from A to B"
  (declare (type u32 a b))
  (loop (when (>= a b) (return)) (setq a (+ a (xhost-line a))))
  nil)

(defun xguest-line (i pc)
  "the comment line of word I at PC: ; ADDRESS: WORD  SOURCE  [name, native or interpreted]"
  (declare (type u32 i) (type u64 pc))
  (let ((w (aref rec::*rec-xwords* i)))
    (declare (type u32 w))
    (host-write-string "; ")
    (host-write-hex pc 8)
    (host-write-string ": ")
    (host-write-hex w 8)
    (host-write-string "  ")
    (when (= (aref *xword-raw* i) 0)
      (xsay-text (aref *xword-line* i) (xline-end (aref *xword-line* i)))
      (host-write-string "  "))
    (host-write-string "[")
    (rec::rec-explore-name w)
    nil))

(defun xblock (pc first)
  "the block at PC (word FIRST), translated -> its instructions"
  (declare (type u64 pc) (type u32 first))
  (let* ((n (rec::rec-explore-translate pc))
         (mask rec::*rec-xnative*)
         (native (logcount (if (>= n 64) mask (logand mask (- (ash 1 n) 1)))))
         (marks rec::*rec-xmark*)
         (pool rec::*rec-xpool*)
         (end rec::*rec-pos*))
    (declare (type u32 n native pool end) (type u64 mask))
    (host-write-string "; block at 0x")
    (host-write-hex pc 8)
    (host-write-string ": ")
    (host-write-udec n)
    (if (= n 1) (host-write-string " instruction, ") (host-write-string " instructions, "))
    (host-write-udec native)
    (host-write-string " native, ")
    (host-write-udec (- n native))
    (host-write-string " interpreted; ")
    (host-write-udec end)
    (host-write-string " bytes")
    (host-newline)
    (host-write-string "; the exit (the block leaves through it)")
    (host-newline)
    (xhost-range 0 rec::*rec-xentry*)
    (host-write-string "; the entry")
    (host-newline)
    (xhost-range rec::*rec-xentry* (aref marks 0))
    (dotimes (i n)
      (xguest-line (+ first i) (wrap 64 (+ pc (* 4 i))))
      (if (logbitp i mask) (host-write-string ", native]") (host-write-string ", interpreted]"))
      (host-newline)
      (xhost-range (aref marks i) (aref marks (+ i 1))))
    (host-write-string "; the end: the guest's pc and the count stored, the next block")
    (host-newline)
    (xhost-range (aref marks n) pool)
    (when (< pool end)
      (host-write-string "; the constants, ")
      (host-write-udec (- end pool))
      (host-write-string " bytes")
      (host-newline)
      (let ((a pool))
        (declare (type u32 a))
        (loop (when (>= a end) (return))
              (host-write-hex a 4)
              (host-write-string ": .quad 0x")
              (let ((v 0))
                (declare (type u64 v))
                (dotimes (b 8) (setq v (logior v (ash (aref rec::*rec-code* (+ a b)) (* 8 b)))))
                (host-write-hex v 16))
              (host-newline)
              (setq a (+ a 8)))))
    n))

(defun explore-main (arg)
  "--explore FILE: FILE assembled, its blocks translated and written -> 0, or 1 after the error"
  (declare (type u32 arg))
  (setq *xarg* arg *xlno* 0)
  (let ((n (host-arg-file-read arg *xt* +xt-max+)))
    (declare (type (signed-byte 32) n))
    (when (< n 0)
      (xerror (if (= n -2) (host-write-string "longer than 65536 bytes") (host-write-string "cannot be read")))
      (return-from explore-main 1))
    (setq *xt-len* n))
  (setq *xnlabels* 0 *xorg* #x10000)
  (unless (xpass 0) (return-from explore-main 1))
  (unless (xpass 1) (return-from explore-main 1))
  (when (= *xwords* 0)
    (setq *xlno* 1)
    (xerror (host-write-string "no instruction"))
    (return-from explore-main 1))
  (setq rec::*rec-xn* *xwords* rec::*rec-xorg* *xorg*)
  (explore-say "; ~A on x86-64: ")
  (host-write-udec *xwords*)
  (host-write-string " guest instructions from 0x")
  (host-write-hex *xorg* 8)
  (host-write-string ", through the kit's recompiler")
  (host-newline)
  (let ((done 0))
    (declare (type u32 done))
    (loop
      (when (>= done *xwords*) (return))
      (let ((n (xblock (wrap 64 (+ *xorg* (* 4 done))) done)))
        (declare (type u32 n))
        (when (= n 0) (return))
        (setq done (+ done n)))))
  0)

)
