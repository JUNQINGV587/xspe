;;;; guest-usse.lisp - the USSE's semantics read as lane maps: what both roles (guest and host) match.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; A USSE operation whose DEFUSSE body writes a lane map of its sources,
;;;;   (usse-vec-write (fmap (a b) (fmul :f32 :rne a b) (usse-src 2) (usse-src 3)))
;;;; is, read here, a lane body (the core vocabulary, LANE-MAP) over lane
;;;; variables, with the operand forms (USSE-SRC, USSE-SRCC, USSE-SRCN,
;;;; VBW-SRC) as its arguments and the result's lane kind: :f32 for a float
;;;; destination (USSE-VEC-WRITE), :u32 for an integer one (USSE-INT-WRITE),
;;;; :any for a move (USSE-ANY-WRITE, the destination's type). One reading
;;;; for both directions:
;;;;
;;;;   guest  the USSE -> SPIR-V pair covers these bodies with SPIR-V's tiles
;;;;          (ussespv.lisp)
;;;;   host   the USSE host layer makes its tiles of them (usse.lisp): another
;;;;          guest's lane maps, or the presenter's, covered by USSE operations
;;;;
;;;; files.cmake loads this file before the pairs whose guest is the USSE and
;;;; before the USSE host layer.

(in-package :isel)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (export '(usse-lane-map usse-lane-kind usse-lane-write usse-lane-leaf-p))

  (dolist (m '("USSE-SRC" "USSE-SRCC" "USSE-SRCN" "VBW-SRC" "USSE-VEC-WRITE" "USSE-INT-WRITE" "USSE-ANY-WRITE"))
    (pushnew m *vocabulary-macros* :test #'string=))

  (defun usse-lane-fmap (form)
    "FMAP forms as the VMAP they are"
    (cond ((atom form) form)
          ((eq (car form) 'quote) form)
          ((eq (car form) 'fmap) (usse-lane-fmap (macroexpand-1 form)))
          (t (mapcar #'usse-lane-fmap form))))

  (defun usse-lane-leaf-p (x)
    "an operand form of the USSE's bodies"
    (and (consp x) (member (symbol-name (car x)) '("USSE-SRC" "USSE-SRCC" "USSE-SRCN" "VBW-SRC") :test #'string=)))

  (defun usse-lane-write (body)
    "the write form of a body, (USSE-VEC-WRITE v), (USSE-INT-WRITE v) or (USSE-ANY-WRITE v), wherever it is in
     BODY, or nil"
    (cond ((atom body) nil)
          ((and (symbolp (car body))
                (member (symbol-name (car body)) '("USSE-VEC-WRITE" "USSE-INT-WRITE" "USSE-ANY-WRITE") :test #'string=))
           body)
          (t (some #'usse-lane-write body))))

  (defun usse-lane-kind (insn)
    "the lane kind of INSN's result: :f32, :u32, :any (a move: the destination's type), or nil when it writes
     no lane map"
    (let ((w (usse-lane-write (insn-body insn))))
      (and w (let ((n (symbol-name (car w))))
               (cond ((string= n "USSE-VEC-WRITE") :f32) ((string= n "USSE-ANY-WRITE") :any) (t :u32))))))

  (defun usse-lane-map (insn)
    "-> lane params, the lane body, the source forms of INSN's write, or nil (LANE-MAP of its write)"
    (let ((w (usse-lane-write (insn-body insn))))
      (when w
        (lane-map (canon (usse-lane-fmap (second w))) (mapcar (lambda (f) (cons (first f) (third f))) (insn-fields insn))
                  :operand-p #'usse-lane-leaf-p)))))
