;;;; explore.lisp - the recompiler's share of the kit's --explore: a guest's words through its own translator.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; A kit with the explore switch (cmake/switch.cmake, XSPE_WITH_EXPLORE)
;;;; takes --explore FILE: the main CPU's code in FILE, assembled, through
;;;; the translator the kit runs a game's code with, and the host code it
;;;; made written disassembled (src/run/explore.lisp, docs/run.md,
;;;; "Explore"). This file is the recompiler's part; it is loaded after
;;;; guest.lisp, before the guests' glue, and only in such a build.
;;;;
;;;; DEFINE-REC-GUEST of the guest of block.lisp's table (the main CPU: the
;;;; PPU, A64) expands DEFINE-REC-EXPLORE, which makes
;;;;
;;;;   (rec-explore-translate pc)  the guest's translator (guest.lisp,
;;;;                               REC-GUEST-TRANSLATOR with EXPLORE): the
;;;;                               block at PC of the explorer's words
;;;;                               (*REC-XWORDS* from *REC-XORG*), each
;;;;                               instruction's start in the block marked,
;;;;                               the block written in *REC-CODE* and not
;;;;                               committed -> its instructions
;;;;   (rec-explore-name insn)     the description's name of the word's
;;;;                               instruction (its decoder's), or "(none)"
;;;;   *rec-xasm-...*              the guest's assembler as tables, when its
;;;;                               glue gives one (:asm): the mnemonics, each
;;;;                               with its base word and its operands
;;;;
;;;; The assembler is the ISA's own (src/isa/<isa>/asm.lisp, compile-time
;;;; Lisp), turned into tables here by probing it, not written again: :asm
;;;; gives (mnemonic base operand...), each operand (REL-P ALIGN FN), FN the
;;;; bits of the word a value of the operand sets, ALIGN the low bits of a
;;;; value that must be 0 (FN is given no other value). Each bit of the value
;;;; above them is put through FN alone (REC-XASM-PROBE): where its word bits
;;;; are, or none (beyond the field). An operand is then up to three runs of
;;;; value bits into word bits, ALIGN and the bits its values have; an operand
;;;; whose bits do not take that shape, or whose FN does not give the same
;;;; word as the runs for sample values, leaves its mnemonic out, said at
;;;; build time. REL-P: a label as that operand is taken relative to the
;;;; instruction's address (a branch's target), else as the label's address.

(in-package :rec)

(defconstant +rec-xwords-max+ 4096 "the words --explore takes")

(declaim (type (simple-array u32 (4096)) *rec-xwords*)
         (type u32 *rec-xn* *rec-xentry* *rec-xpool* *rec-xcount*)
         (type u64 *rec-xorg* *rec-xnative*)
         (type (simple-array u32 (65)) *rec-xmark*))
(defparameter *rec-xwords* (make-array 4096 :element-type '(unsigned-byte 32) :initial-element 0)
  "the explorer's guest words, from *REC-XORG*")
(defparameter *rec-xn* 0 "how many")
(defparameter *rec-xorg* #x10000 "the guest address of the first")
(defparameter *rec-xmark* (make-array 65 :element-type '(unsigned-byte 32) :initial-element 0)
  "the last block's code: where each of its instructions starts in *REC-CODE*, then where its end starts")
(defparameter *rec-xentry* 0 "the last block's entry in *REC-CODE* (its exit sequence before it)")
(defparameter *rec-xpool* 0 "where its constants start (its code's end: *REC-POS* when it has none)")
(defparameter *rec-xnative* 0 "a bit per instruction of it the plans wrote (the others call the interpreter)")
(defparameter *rec-xcount* 0 "its instructions")

(defun rec-explore-fetch (addr)
  "the explorer's word at guest address ADDR (0 past the last)"
  (declare (type u64 addr))
  (let ((k (wrap 64 (ash (wrap 64 (- addr *rec-xorg*)) -2))))
    (if (< k *rec-xn*) (aref *rec-xwords* k) 0)))

(defun rec-explore-stop-p (addr)
  "no block holds an address past the explorer's words"
  (declare (type u64 addr))
  (>= (wrap 64 (- addr *rec-xorg*)) (* 4 *rec-xn*)))

(defun rec-explore-mark (i)
  "instruction I of the block starts here (I its count: its end)"
  (declare (type u32 i))
  (setf (aref *rec-xmark* i) *rec-pos*)
  nil)

(defun rec-explore-block (n entry mask npool)
  "the block is written: N instructions, its entry, the native ones, NPOOL constants after its code -> N"
  (declare (type u32 n entry npool) (type u64 mask))
  (setq *rec-xcount* n *rec-xentry* entry *rec-xnative* mask
        *rec-xpool* (if (= npool 0) *rec-pos* (- *rec-pos* (* 16 npool))))
  n)

;;; ---- the guest's assembler as tables -----------------------------------------------------------

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defvar *rec-explore-guest* nil "the guest DEFINE-REC-EXPLORE made the explorer of (nil: none)")
  (defvar *rec-explore-isa* nil "its ISA")

  (defconstant +rec-xasm-ops+ 6 "the operands a mnemonic of the tables has at most")

  (defun rec-xasm-probe (align fn)
    "operand FN, its values multiples of 2^ALIGN, as (nbits pieces), pieces ((src width dst) ...), or nil when it
     has not that shape. A value bit may go to several word bits (PowerPC's mr: rs in rs and rb): each copy is a
     lane of its own pieces"
    (let ((map (loop for b from 0 below 32
                     collect (if (< b align)
                                 nil
                                 (let ((w (funcall fn (ash 1 b))))
                                   (loop for k from 0 below 32 when (logbitp k w) collect k)))))
          (pieces nil) (top 0) (lanes 0))
      (loop for b from 0 below 32
            when (nth b map) do (setq top (1+ b) lanes (max lanes (length (nth b map)))))
      (when (= top 0) (return-from rec-xasm-probe nil))
      (dotimes (lane lanes)
        (let ((src nil) (width 0) (dst 0))
          (loop for b from align below top
                for d = (nth lane (nth b map))
                do (cond ((/= (length (nth b map)) lanes) (return-from rec-xasm-probe nil)) ; a hole, or fewer copies
                         ((and src (= d (+ dst width)))
                          (setq width (1+ width)))
                         (t (when src (push (list src width dst) pieces))
                            (setq src b width 1 dst d))))
          (push (list src width dst) pieces)))
      (when (> (length pieces) 3) (return-from rec-xasm-probe nil))
      (list top (reverse pieces))))

  (defun rec-xasm-scatter (v pieces)
    (let ((w 0))
      (dolist (p pieces w)
        (destructuring-bind (src width dst) p
          (setq w (logior w (ash (ldb (byte width src) v) dst)))))))

  (defun rec-xasm-pack (rel align nbits pieces)
    "an operand as the tables keep it: rel (1 bit), align (2), nbits (6), then 3 pieces (src 6, width 6, dst 6)"
    (let ((x (logior (if rel 1 0) (ash align 1) (ash nbits 3))))
      (loop for p in pieces for k from 0
            do (destructuring-bind (src width dst) p
                 (setq x (logior x (ash (logior src (ash width 6) (ash dst 12)) (+ 9 (* 18 k)))))))
      x))

  (defun rec-xasm-operand (op)
    "operand OP (REL-P ALIGN FN) packed, or nil when the tables cannot hold it (REC-XASM-PROBE, then sample values)"
    (destructuring-bind (rel align fn) op
      (let ((shape (and (<= align 3) (rec-xasm-probe align fn))))
        (when shape
          (destructuring-bind (nbits pieces) shape
            (when (every (lambda (x)
                           (let ((v (ash (ldb (byte (- nbits align) 0) x) align)))
                             (= (funcall fn v) (rec-xasm-scatter v pieces))))
                         '(#x55555555 #xAAAAAAAA #x12345678 #xFFFFFFFF 1 0))
              (rec-xasm-pack rel align nbits pieces)))))))

  (defun rec-xasm-tables (entries)
    "ENTRIES ((mnemonic base operand...) ...) as the tables' contents: (chars offsets bases counts ops), the
     mnemonics left out said"
    (let ((chars nil) (offs (list 0)) (bases nil) (counts nil) (ops nil) (left nil) (at 0))
      (dolist (e (sort (copy-list entries)
                       (lambda (a b) (or (string< (first a) (first b))
                                         (and (string= (first a) (first b)) (< (length a) (length b)))))))
        (destructuring-bind (mn base &rest operands) e
          (let ((packed (mapcar #'rec-xasm-operand operands)))
            (if (or (member nil packed) (> (length packed) +rec-xasm-ops+))
                (push mn left)
                (progn
                  (loop for c across mn do (push (char-code c) chars))
                  (incf at (length mn))
                  (push at offs)
                  (push (ldb (byte 32 0) base) bases)
                  (push (length packed) counts)
                  (dotimes (k +rec-xasm-ops+) (push (or (nth k packed) 0) ops)))))))
      (when left
        (format t "~&;; --explore's assembler: ~D mnemonics its tables cannot hold, left out: ~{~A~^ ~}~%"
                (length left) (reverse left)))
      (list (nreverse chars) (nreverse offs) (nreverse bases) (nreverse counts) (nreverse ops)))))

(defmacro define-rec-explore (guest &key isa decode asm)
  "GUEST's explorer: REC-EXPLORE-NAME of its ISA's instructions (DECODE's), the assembler tables of ASM (a form
   that gives the entries at build time, nil for a guest with no assembler)"
  (setq *rec-explore-guest* guest *rec-explore-isa* isa)
  (let* ((insns (sort (copy-list (isa-insn-list isa)) #'< :key #'insn-index))
         (tables (rec-xasm-tables (and asm (eval asm))))
         (names (format nil "~{~A~}" (mapcar (lambda (i) (string-downcase (symbol-name (insn-name i)))) insns)))
         (offs (let ((at 0)) (cons 0 (mapcar (lambda (i) (incf at (length (symbol-name (insn-name i))))) insns)))))
    (loop for i in insns for k from 0
          unless (eql (insn-index i) k)
            do (error "define-rec-explore: ~S's instruction ~S has index ~S, not ~D" isa (insn-name i) (insn-index i) k))
    (destructuring-bind (chars xoffs bases counts ops) tables
      (let ((n (length bases)))
        `(progn
           (defconstant +rec-xasm-n+ ,n "the guest assembler's mnemonics (0: the guest has none in the kit)")
           (defconstant +rec-xasm-given+ ,(if asm 1 0) "1 when the guest's glue gives an assembler")
           (declaim (type (simple-array u8 (,(max 1 (length chars)))) *rec-xasm-chars*)
                    (type (simple-array u32 (,(1+ n))) *rec-xasm-off*)
                    (type (simple-array u32 (,(max 1 n))) *rec-xasm-base*)
                    (type (simple-array u8 (,(max 1 n))) *rec-xasm-count*)
                    (type (simple-array u64 (,(max 1 (* +rec-xasm-ops+ n)))) *rec-xasm-ops*)
                    (type (simple-array u8 (,(length names))) *rec-xname-chars*)
                    (type (simple-array u32 (,(length offs))) *rec-xname-off*))
           (defparameter *rec-xasm-chars*
             (make-array ,(max 1 (length chars)) :element-type '(unsigned-byte 8)
                                                 :initial-contents ',(or chars '(0)))
             "the mnemonics' characters, in byte order")
           (defparameter *rec-xasm-off*
             (make-array ,(1+ n) :element-type '(unsigned-byte 32) :initial-contents ',xoffs)
             "where each mnemonic starts in them, then their end")
           (defparameter *rec-xasm-base*
             (make-array ,(max 1 n) :element-type '(unsigned-byte 32) :initial-contents ',(or bases '(0)))
             "each mnemonic's word with its operands 0")
           (defparameter *rec-xasm-count*
             (make-array ,(max 1 n) :element-type '(unsigned-byte 8) :initial-contents ',(or counts '(0)))
             "its operands")
           (defparameter *rec-xasm-ops*
             (make-array ,(max 1 (* +rec-xasm-ops+ n)) :element-type '(unsigned-byte 64)
                                                     :initial-contents ',(or ops '(0)))
             "its operands, packed (REC-XASM-PACK): rel, align, nbits, three runs of bits")
           (defparameter *rec-xname-chars*
             (make-array ,(length names) :element-type '(unsigned-byte 8)
                                         :initial-contents ',(map 'list #'char-code names))
             "the names of the ISA's instructions")
           (defparameter *rec-xname-off*
             (make-array ,(length offs) :element-type '(unsigned-byte 32) :initial-contents ',offs)
             "where each starts in them, by its index, then their end")
           (defun rec-explore-name (insn)
             "the name of INSN's instruction in the description, or (none)"
             (declare (type u32 insn))
             (let ((i (,decode insn)))
               (if (and (>= i 0) (< i ,(length insns)))
                   (let ((k (aref *rec-xname-off* i)) (end (aref *rec-xname-off* (+ i 1))))
                     (declare (type u32 k end))
                     (loop (when (>= k end) (return))
                           (host-write-char (aref *rec-xname-chars* k))
                           (setq k (+ k 1))))
                   (host-write-string "(none)")))
             nil))))))
