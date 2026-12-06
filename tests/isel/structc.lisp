;;;; structc.lisp - the structurizer (src/isel/struct.lisp) on named graphs, lowered to C (lower_struct) and evaluated (isel_struct).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Each graph is written as its blocks, (term s0 s1) or (:switch target...),
;;;; and printed with its tokens: Bn a block's code, R the program ended,
;;;; {n a block scope opens, Ln a loop scope, }n one closes, IF ELSE ENDIF,
;;;; Kn a break out of scope n (Kn=m: storing m as the pending exit), Cn a
;;;; continue of loop n, E control runs off the end, SW (CASE i Bt) DEF
;;;; ENDSW; then each scope that tests the pending exit, with arrive and
;;;; beyond. The shapes are those of a compiler's code: ifs, a loop with a
;;;; break, two loops left at once, a switch, and the graphs that must be
;;;; refused (an edge into a loop's middle; a successor that is no block).

(in-package :isel)

(defvar *structc* (make-scfg))
(declaim (type scfg *structc*))

(defun structc-token (g k)
  (declare (type scfg g) (type u32 k))
  (let ((kind (aref (scfg-tok-kind g) k)) (a (aref (scfg-tok-a g) k)) (b (aref (scfg-tok-b g) k)))
    (declare (type u8 kind) (type u32 a b))
    (cond ((= kind +sct-body+) (host-write-string " B") (host-write-dec a))
          ((= kind +sct-returned+) (host-write-string " R"))
          ((= kind +sct-open-block+) (host-write-string " {") (host-write-dec a))
          ((= kind +sct-open-loop+) (host-write-string " L") (host-write-dec a))
          ((= kind +sct-close+) (host-write-string " }") (host-write-dec a))
          ((= kind +sct-if+) (host-write-string " IF"))
          ((= kind +sct-else+) (host-write-string " ELSE"))
          ((= kind +sct-endif+) (host-write-string " ENDIF"))
          ((= kind +sct-break+)
           (host-write-string " K") (host-write-dec a)
           (unless (= b 0) (host-write-string "=") (host-write-dec b)))
          ((= kind +sct-continue+) (host-write-string " C") (host-write-dec a))
          ((= kind +sct-end+) (host-write-string " E"))
          ((= kind +sct-switch+) (host-write-string " SW"))
          ((= kind +sct-case+) (host-write-string " CASE") (host-write-dec a) (host-write-string ":B")
           (host-write-dec b))
          ((= kind +sct-default+) (host-write-string " DEF"))
          (t (host-write-string " ENDSW")))
    nil))

(defun structc-report (name)
  "the structure of the graph in *STRUCTC*, printed"
  (let ((g *structc*))
    (host-write-string name)
    (host-write-string ":")
    (if (= (scfg-structure g) 0)
        (progn (host-write-string " refused, why ") (host-write-dec (scfg-why g)))
        (progn
          (dotimes (k (scfg-ntokens g)) (structc-token g k))
          (host-write-string " |")
          (dotimes (s (scfg-nscopes g))
            (when (= (aref (scfg-sc-check g) s) 1)
              (host-write-string " check") (host-write-dec s)
              (when (= (aref (scfg-sc-arrive g) s) 1) (host-write-string "a"))
              (when (= (aref (scfg-sc-beyond g) s) 1) (host-write-string "b"))))))
    (host-newline)
    nil))

(defmacro structc-graph (name &rest blocks)
  "the graph of BLOCKS ((term s0 s1) or (:switch target ...)), structured and printed"
  `(progn
     (scfg-begin *structc* ,(length blocks))
     ,@(loop for b in blocks for i from 0
             append (if (eq (car b) :switch)
                        (cons `(scfg-block *structc* ,i +scfg-switch+ 0 0)
                              (mapcar (lambda (tg) `(scfg-case *structc* ,i ,tg)) (cdr b)))
                        (list `(scfg-block *structc* ,i
                                           ,(ecase (car b)
                                              (:fall '+scfg-fall+) (:goto '+scfg-goto+) (:cond '+scfg-cond+)
                                              (:exit '+scfg-exit+) (:end '+scfg-end+))
                                           ,(or (second b) 0) ,(or (third b) 0)))))
     (structc-report ,name)))

(define-entry main "main" ()
  ;; straight code, then an if, an if with an else, and an if whose arms both end the program
  (structc-graph "straight" (:fall 1) (:exit))
  (structc-graph "if" (:cond 1 2) (:fall 2) (:exit))
  (structc-graph "if-else" (:cond 1 2) (:goto 3) (:fall 3) (:exit))
  (structc-graph "if-exits" (:cond 1 2) (:exit) (:exit))
  ;; a loop tested at its end (do-while), one tested at its start (while), one with a break
  (structc-graph "do-while" (:fall 1) (:cond 1 2) (:exit))
  (structc-graph "while" (:cond 1 3) (:fall 2) (:goto 0) (:exit))
  (structc-graph "loop-break" (:fall 1) (:cond 4 2) (:cond 1 3) (:fall 4) (:exit))
  ;; two loops, the inner one left to the end of both at once: the pending exit
  (structc-graph "two-out" (:fall 1) (:cond 4 2) (:cond 1 3) (:cond 0 4) (:exit))
  ;; an if inside a loop, joined before the latch; an EXIT inside a loop
  (structc-graph "loop-if" (:cond 1 2) (:fall 2) (:cond 0 3) (:exit))
  (structc-graph "loop-exit" (:cond 2 1) (:cond 0 3) (:exit) (:exit))
  ;; a switch of three cases that join; a switch whose case is the block after it
  (structc-graph "switch" (:switch 1 2 3) (:goto 4) (:goto 4) (:fall 4) (:exit))
  (structc-graph "switch-next" (:switch 1 2) (:fall 2) (:exit))
  ;; control runs off the program's end
  (structc-graph "end" (:cond 1 2) (:fall 2) (:end))
  ;; refused: two entries into a loop (irreducible); a successor that is no block
  (structc-graph "irreducible" (:cond 1 2) (:fall 2) (:cond 1 3) (:exit))
  (structc-graph "no-block" (:goto 5) (:exit)))
