;;;; mesa.lisp - the Adreno tables judged by Mesa's own decoders: its reference decodes of real command streams.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Mesa's src/freedreno/tests/reference/*.log ([MESAFD]) are cffdump's decodes of command streams
;;;; recorded on real GPUs (a630 and a640 for the a6xx, a840 for the a8xx), with its ir3 disassembler's
;;;; text for every shader word. tests/isa/adreno/mesalog.c turns them into the forms below; for each:
;;;;   mesa-ir3    our decoder names the word's instruction, and the disassembler's mnemonic is that
;;;;               instruction's: its name or a mnemonic its display templates print (gen/ir3.lisp's
;;;;               :mnemonics: mov-gpr prints mov, cov, mova or mova1), with a .suffix or none (cmps.s
;;;;               prints cmps.s.eq); read in the override cases it is in (their expressions evaluated),
;;;;               its fields and asserts write it back
;;;;   mesa-write  the register database names the offset as cffdump did, on the model's chip (an offset
;;;;               the chip has no register at: cffdump prints it in hex)
;;;;   mesa-op     the opcode's name on the chip is cffdump's
;;;;   mesa-pkt4/7 the header is a valid packet of that register or opcode, and re-encodes to itself
;;;;   mesa-pkt4-regs  each value a PKT4 wrote reads, through the database's fields, as the text cffdump
;;;;               printed for it (ADRENO-FORMAT-REG: rnndec's rules)
;;;; mesa-end.lisp prints the counts; every disagreement is printed where it is found.

(in-package :isa.adreno)

(defvar *mesa* (list :ir3 0 :ir3-bad 0 :ir3-two 0 :write 0 :write-bad 0 :op 0 :op-bad 0 :pkt 0 :pkt-bad 0
                     :val 0 :val-bad 0))
(defvar *mesa-log* "")
(defmacro mesa-count (key) `(incf (getf *mesa* ,key)))

(defun mesa-log (name) (setq *mesa-log* name))

(defun mesa-mnemonic (text)
  "the disassembler's mnemonic: TEXT without its leading (flag) groups, up to a space"
  (let ((i (or (position-if-not (lambda (c) (member c '(#\Space #\Tab))) text) 0)) (n (length text)))
    (loop while (and (< i n) (char= (char text i) #\())
          do (let ((close (position #\) text :start i)))
               (setq i (if close (1+ close) n))
               (loop while (and (< i n) (char= (char text i) #\Space)) do (incf i))))
    ;; "; brax: no display template": Mesa has no template for the leaf, and names it
    (if (and (< (1+ i) n) (char= (char text i) #\;) (search ": no display template" text))
        (subseq text (+ i 2) (position #\: text :start (+ i 2)))
        (subseq text i (or (position #\Space text :start i) n)))))

(defun mesa-name-agrees (leaf token)
  "is TOKEN what LEAF's display templates print: its name or a mnemonic of them, then nothing or a .suffix"
  (flet ((prefix-p (p s) (and (<= (length p) (length s)) (string= p s :end2 (length p))
                              (or (= (length p) (length s)) (char= (char s (length p)) #\.)))))
    (some (lambda (m) (prefix-p m token)) (cons (ir3-leaf-name leaf) (ir3-leaf-prop leaf :mnemonics)))))

(defun mesa-ir3 (hi lo text)
  (let* ((w (logior lo (ash hi 32))) (i (ir3-decode lo hi)) (token (mesa-mnemonic text)))
    (mesa-count :ir3)
    (cond ((= i -2) (mesa-count :ir3-two)
           (format t "~A: ~8,'0X_~8,'0X matches two leaves, Mesa printed: ~A~%" *mesa-log* hi lo text))
          ((< i 0) (mesa-count :ir3-bad)
           (format t "~A: ~8,'0X_~8,'0X no leaf, Mesa printed: ~A~%" *mesa-log* hi lo text))
          (t (let* ((leaf (nth i (ir3-leaves))) (name (ir3-leaf-name leaf)))
               (unless (and (mesa-name-agrees leaf token)
                            ;; read in the cases it is in and written back; a word that breaks an assert
                            ;; keeps its bits there, and Mesa printed its warning
                            (= (ir3-reencode leaf w (search "WARNING: unexpected bits" text))
                               (logandc2 w (or (ir3-leaf-prop leaf :dontcare) 0))))
                 (mesa-count :ir3-bad)
                 (format t "~A: ~8,'0X_~8,'0X is ~A here, Mesa printed: ~A~%" *mesa-log* hi lo name text)))))))

(defun mesa-reg-agrees (off name)
  "is NAME cffdump's name for OFF: the database's, or the offset in hex (0x9990) where the chip has none"
  (let ((ours (adreno-reg-name-at off)))
    (if ours (equal ours name) (equal name (format nil "0x~(~X~)" off)))))

(defun mesa-write (off name)
  (let ((ours (adreno-reg-name-at off)))
    (mesa-count :write)
    (unless (mesa-reg-agrees off name)
      (mesa-count :write-bad)
      (format t "~A: register ~4,'0Xh is ~A here, cffdump: ~A~%" *mesa-log* off ours name))))

(defun mesa-op (op name ndwords)
  (declare (ignore ndwords))
  (let ((ours (adreno-op-name op)))
    (mesa-count :op)
    (unless (equal ours name)
      (mesa-count :op-bad)
      (format t "~A: opcode ~2,'0Xh is ~A here, cffdump: ~A~%" *mesa-log* op ours name))))

(defun mesa-pkt7 (w name)
  (mesa-count :pkt)
  (unless (and (= (adreno-pkt-valid w) 1) (= (adreno-pkt-type w) 7)
               (equal (adreno-op-name (adreno-pkt7-op w)) name)
               (= (adreno-pkt7 (adreno-pkt7-op w) (adreno-pkt7-count w)) w))
    (mesa-count :pkt-bad)
    (format t "~A: header ~8,'0X (~A) is not read back here~%" *mesa-log* w name)))

(defun mesa-pkt4 (w name)
  (mesa-count :pkt)
  (unless (and (= (adreno-pkt-valid w) 1) (= (adreno-pkt-type w) 4)
               (mesa-reg-agrees (adreno-pkt4-reg w) name)
               (= (adreno-pkt4 (adreno-pkt4-reg w) (adreno-pkt4-count w)) w))
    (mesa-count :pkt-bad)
    (format t "~A: header ~8,'0X (~A) is not read back here~%" *mesa-log* w name)))

(defun mesa-pkt4-regs (w vals decodes)
  "each register a PKT4 wrote (from its offset, a 64-bit one taking two dwords), as cffdump decoded its value"
  (let ((off (adreno-pkt4-reg w)) (i 0))
    (dolist (d decodes)
      ;; cffdump appends what it knows of an address after a tab (base=..., offset=..., size=...): its decode
      ;; is what comes before
      (let ((spec (adreno-reg-spec-at off))
            (d (list (first d) (subseq (second d) 0 (or (position #\Tab (second d)) (length (second d)))))))
        (mesa-count :val)
        (cond ((not (mesa-reg-agrees off (first d)))
               (mesa-count :val-bad)
               (format t "~A: the value at ~4,'0Xh is ~A's here, cffdump's ~A~%" *mesa-log* off (adreno-reg-name-at off)
                       (first d))
               (return))
              ((null spec)
               ;; a dword no register form starts at (none there, or an array element's dword no member
               ;; covers): cffdump has no type for it and prints the value as %08x
               (let ((ours (format nil "~(~8,'0X~)" (nth i vals))))
                 (unless (equal (second d) ours)
                   (mesa-count :val-bad)
                   (format t "~A: ~A = ~A here, cffdump: ~A~%" *mesa-log* (first d) ours (second d))))
               (incf off) (incf i))
              (t
               (let* ((n (floor (fourth spec) 32))
                      (v (if (= n 2) (logior (nth i vals) (ash (or (nth (1+ i) vals) 0) 32)) (nth i vals)))
                      (ours (adreno-format-reg spec v)))
                 (unless (equal ours (second d))
                   (mesa-count :val-bad)
                   (format t "~A: ~A (~X) = ~A here, cffdump: ~A~%" *mesa-log* (first d) v ours (second d)))
                 (incf off n) (incf i n))))))))
