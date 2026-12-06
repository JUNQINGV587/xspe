;;;; struct.lisp - the structurizer (src/isel/struct.lisp) held to the graphs it structures: random graphs walked both ways (isel_struct).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; First the named graphs of structc.lisp (MAIN). Then random graphs of
;;;; blocks that run into the next, branch, branch on a condition, switch,
;;;; end the program or run off its end. Each is structured, and:
;;;;
;;;; - it is structured exactly when it is reducible, by a test that does
;;;;   not share the structurizer's method: the T1 and T2 reductions of
;;;;   Hecht and Ullman (a self loop removed; a block with one predecessor
;;;;   merged into it) collapse its reachable part to one block;
;;;; - each one structured is walked 20 times with random outcomes, once
;;;;   through the graph and once through the tokens, read as an emitter
;;;;   writes them (scopes as loop constructs, a block scope run once, the
;;;;   pending exit tested at each merge that may see it; ScarletNX's
;;;;   tests/shader_structure.c reads its tokens the same way). Both walks
;;;;   must visit the same blocks in the same order and end the same way.
;;;;
;;;; Prints the counts; a difference is printed and counted as a failure.

(in-package :isel)

(main)

(defvar *st-seed* 12345)
(defun st-rnd (n)
  (setq *st-seed* (mod (+ (* *st-seed* 1103515245) 12345) 4294967296))
  (mod (ash *st-seed* -8) n))

(defconstant +st-steps+ 2000)

(defun st-make (nb)
  "a random graph of NB blocks: ((term s0 s1) or (:switch t...)) each"
  (loop for b below nb
        collect (let ((r (st-rnd 20)))
                  (cond ((and (< r 6) (< (+ b 1) nb)) (list :fall (+ b 1) 0))
                        ((< r 9) (list :goto (st-rnd nb) 0))
                        ((< r 15) (list :cond (st-rnd nb) (st-rnd nb)))
                        ((< r 16) (cons :switch (loop repeat (+ 2 (st-rnd 3)) collect (st-rnd nb))))
                        ((< r 19) (list :exit 0 0))
                        (t (list :end 0 0))))))

(defun st-load (g blocks)
  (scfg-begin g (length blocks))
  (loop for b in blocks for i from 0
        do (if (eq (car b) :switch)
               (progn (scfg-block g i +scfg-switch+ 0 0)
                      (dolist (tg (cdr b)) (scfg-case g i tg)))
               (scfg-block g i (ecase (car b) (:fall +scfg-fall+) (:goto +scfg-goto+) (:cond +scfg-cond+)
                                 (:exit +scfg-exit+) (:end +scfg-end+))
                           (second b) (third b)))))

(defun st-succs (b)
  (case (car b)
    ((:fall :goto) (list (second b)))
    (:cond (list (second b) (third b)))
    (:switch (remove-duplicates (cdr b) :from-end t))
    (t nil)))

(defun st-reducible-p (blocks)
  "T1 and T2 collapse the reachable part of BLOCKS to one node"
  (let* ((n (length blocks)) (reach (make-array n :initial-element nil)) (work (list 0)))
    (setf (aref reach 0) t)
    (loop while work
          do (let ((b (pop work)))
               (dolist (s (st-succs (nth b blocks)))
                 (unless (aref reach s) (setf (aref reach s) t) (push s work)))))
    ;; the edges among the reached blocks, as a set of (a . b)
    (let ((edges nil) (nodes (loop for b below n when (aref reach b) collect b)))
      (dolist (a nodes)
        (dolist (s (st-succs (nth a blocks))) (pushnew (cons a s) edges :test #'equal)))
      (loop
        (setq edges (remove-if (lambda (e) (= (car e) (cdr e))) edges)) ; T1
        (let ((m (find-if (lambda (v)
                            (and (/= v 0)
                                 (= 1 (length (remove-duplicates
                                               (mapcar #'car (remove-if-not (lambda (e) (= (cdr e) v)) edges)))))))
                          nodes)))
          (if (null m)
              (return (= (length nodes) 1))
              ;; T2: M merged into its one predecessor P
              (let ((p (car (find-if (lambda (e) (= (cdr e) m)) edges))))
                (setq edges (remove-duplicates
                             (loop for e in edges
                                   unless (= (cdr e) m)
                                     collect (cons (if (= (car e) m) p (car e)) (cdr e)))
                             :test #'equal)
                      nodes (remove m nodes)))))))))

(defun st-walk-graph (blocks seed)
  "the blocks a walk with random outcomes visits, and how it ended (:returned, :end, :steps)"
  (setq *st-seed* seed)
  (let ((b 0) (out nil) (n 0))
    (loop
      (when (>= n +st-steps+) (return (values (reverse out) :steps)))
      (push b out) (incf n)
      (let ((blk (nth b blocks)))
        (case (car blk)
          ((:fall :goto) (setq b (second blk)))
          (:cond (setq b (if (= (st-rnd 2) 1) (second blk) (third blk))))
          (:switch (let ((cases (remove-duplicates (cdr blk) :from-end t)))
                     (setq b (nth (st-rnd (length cases)) cases))))
          (:exit (return (values (reverse out) :returned)))
          (t (return (values (reverse out) :end))))))))

(defun st-walk-tokens (g seed)
  "the blocks the tokens of G visit, read as an emitter writes them, with the same outcomes"
  (setq *st-seed* seed)
  (let* ((n (scfg-ntokens g))
         (kind (lambda (k) (aref (scfg-tok-kind g) k)))
         (ta (lambda (k) (aref (scfg-tok-a g) k)))
         (tb (lambda (k) (aref (scfg-tok-b g) k)))
         (open-of (make-hash-table)) (close-of (make-hash-table))
         (else-of (make-hash-table)) (endif-of (make-hash-table)) (end-of-switch (make-hash-table))
         (case-at (make-hash-table :test 'equal))
         (stack nil) (out nil) (steps 0) (k 0) (flag 0))
    ;; where each scope opens and closes, each IF's ELSE and ENDIF, each switch's cases and end
    (dotimes (i n)
      (let ((kd (funcall kind i)))
        (cond ((or (= kd +sct-open-block+) (= kd +sct-open-loop+)) (setf (gethash (funcall ta i) open-of) i))
              ((= kd +sct-close+) (setf (gethash (funcall ta i) close-of) i))
              ((= kd +sct-if+) (push (cons :if i) stack))
              ((= kd +sct-else+) (setf (gethash (cdr (first stack)) else-of) i))
              ((= kd +sct-endif+) (let ((f (cdr (pop stack))))
                                    (setf (gethash f endif-of) i)
                                    (let ((e (gethash f else-of))) (when e (setf (gethash e endif-of) i)))))
              ((= kd +sct-switch+) (push (cons :switch i) stack))
              ((= kd +sct-case+) (setf (gethash (list (cdr (first stack)) (funcall ta i)) case-at) i
                                       (gethash i end-of-switch) (cdr (first stack))))
              ((= kd +sct-default+) (setf (gethash i end-of-switch) (cdr (first stack))))
              ((= kd +sct-endswitch+) (let ((s (cdr (pop stack))))
                                        (setf (gethash s endif-of) i))))))
    (flet ((leave (s)
             ;; at scope S's merge: the pending exit, if S tests it -> the next token
             (let ((at (+ (gethash s close-of) 1)))
               (if (and (= (aref (scfg-sc-check g) s) 1) (/= flag 0))
                   (let ((parent (- (aref (scfg-sc-parent g) s) 1))
                         (arrive (= (aref (scfg-sc-arrive g) s) 1)) (beyond (= (aref (scfg-sc-beyond g) s) 1)))
                     (cond ((= (aref (scfg-sc-loop g) parent) 0)
                            (cond ((and arrive beyond) (when (= flag (+ parent 1)) (setq flag 0)))
                                  (arrive (setq flag 0)))
                            (list :leave parent))
                           ((and arrive (or (not beyond) (= flag (+ parent 1))))
                            (setq flag 0)
                            (+ (gethash parent open-of) 1))
                           (t (list :leave parent))))
                   at))))
      (loop
        (when (>= steps +st-steps+) (return (values (reverse out) :steps)))
        (when (>= k n) (return (values (reverse out) :fell)))
        (let ((kd (funcall kind k)) (next (+ k 1)))
          (cond ((= kd +sct-body+) (push (funcall ta k) out) (incf steps))
                ((= kd +sct-returned+) (return (values (reverse out) :returned)))
                ((= kd +sct-end+) (return (values (reverse out) :end)))
                ((= kd +sct-if+) (setq next (if (= (st-rnd 2) 1) (+ k 1) (+ (gethash k else-of) 1))))
                ((= kd +sct-else+) (setq next (+ (gethash k endif-of) 1)))
                ((= kd +sct-switch+)
                 (setq next (+ (gethash (list k (st-rnd (funcall ta k))) case-at) 1)))
                ((or (= kd +sct-case+) (= kd +sct-default+))
                 ;; a case runs off into the next: out of the switch
                 (setq next (+ (gethash (gethash k end-of-switch) endif-of) 1)))
                ((= kd +sct-continue+) (setq next (+ (gethash (funcall ta k) open-of) 1)))
                ((= kd +sct-break+)
                 (unless (= (funcall tb k) 0) (setq flag (funcall tb k)))
                 (setq next (leave (funcall ta k))))
                ((= kd +sct-close+) (setq next (leave (funcall ta k)))))
          ;; leaving a scope through its parent's merge goes on from there
          (loop while (consp next) do (setq next (leave (second next))))
          (setq k next))))))

(let ((g (make-scfg)) (tried 0) (structured 0) (reducible 0) (failures 0) (walks 0)
      (why (make-array 5 :initial-element 0)))
  (dotimes (round 400)
    (let* ((nb (+ 2 (st-rnd (if (< round 200) 8 24)))) (blocks (st-make nb)) (saved *st-seed*)
           (red (st-reducible-p blocks)))
      (incf tried)
      (when red (incf reducible))
      (st-load g blocks)
      (let ((ok (= (scfg-structure g) 1)))
        (unless ok (incf (aref why (scfg-why g))))
        (unless (eq ok red)
          (incf failures)
          (format t "round ~D: structured ~A, reducible ~A: ~S~%" round ok red blocks))
        (when ok
          (incf structured)
          (dotimes (w 20)
            (let ((seed (+ (* round 977) (* w 31) 7)))
              (incf walks)
              (multiple-value-bind (a ea) (st-walk-graph blocks seed)
                (multiple-value-bind (b eb) (st-walk-tokens g seed)
                  (unless (and (equal a b) (eq ea eb))
                    (incf failures)
                    (format t "round ~D walk ~D: graph ~D blocks ~S, tokens ~D blocks ~S: ~S~%"
                            round w (length a) ea (length b) eb blocks)
                    (return))))))))
      (setq *st-seed* saved)))
  (format t "~D random graphs: ~D reducible, ~D structured, ~D walks; refused: ~D irreducible, ~D other~%"
          tried reducible structured walks (aref why +scfg-why-irreducible+)
          (- (- tried structured) (aref why +scfg-why-irreducible+)))
  (format t "~D failures~%" failures))
