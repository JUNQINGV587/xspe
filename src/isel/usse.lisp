;;;; usse.lisp - the USSE host layer: USSE operations on four 32-bit lanes as tiles, and the words of a cover.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The SGX543's USSE as a host (a build with XSPE_GPU=sgx): a guest's lane
;;;; body, or the presenter's (the meaning of a draw's colour), is covered
;;;; by USSE operations, and the cover becomes USSE words. Nothing here is
;;;; written per operation:
;;;;
;;;;   tiles   each USSE operation whose semantics writes a lane map of its
;;;;           sources (guest-usse.lisp's reading, the one the USSE -> SPIR-V
;;;;           pair matches against too) is a tile: its lane body, its lane
;;;;           variables as the operands, priced by the SGX543's model
;;;;           (src/isa/usse/cost.lisp). A tile whose operand is one component
;;;;           of a source in every lane (VCOMP's USSE-SRCC) is a tile of one
;;;;           lane: it is written once per component (:per-lane).
;;;;   words   each step of the cover's SSA, an operation on registers: the
;;;;           word whose decode gives those operands, found by the ISA's own
;;;;           decode (USSE-ENCODE, src/isa/usse/enc.lisp); a vector of four
;;;;           F32 components that one word cannot write (a 64-bit register
;;;;           holds two) is two words, components x y and z w
;;;;
;;;;   (usse-cover body leaves :f32)      -> cost and plan of the lane BODY over LEAVES
;;;;   (usse-plan-words plan env out)     -> the words: ENV ((leaf bank num) ...), OUT (bank num)
;;;;
;;;; Refused, by name (USSE-HOST-GAPS): integer lanes (VBW's second operand is
;;;; one component, rotated and inverted; the integer multiply-adds read a
;;;; component of each source: tiles of one lane not written yet), a constant
;;;; that no register holds (written by LIMM, a word a component).

(in-package :isel)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (export '(usse-host-tiles usse-host usse-cover usse-plan-words usse-host-gaps usse-lane-words))

  (defparameter usse-host-gaps
    '((:u32 "integer lanes: VBW's second operand and the integer multiply-adds' read one component of a source; their tiles of one lane are not written")
      (:const "a constant: written by LIMM, one word a component, into a temporary"))
    "what the USSE host layer does not cover yet, and why")

  (defun usse-tile-args-kind (args)
    "how a tile's operand forms read their sources: :vector (USSE-SRC: each lane its own), :lane (USSE-SRCC:
     one component in every lane), or nil (others)"
    (cond ((every (lambda (a) (string= (symbol-name (car a)) "USSE-SRC")) args) :vector)
          ((every (lambda (a) (string= (symbol-name (car a)) "USSE-SRCC")) args) :lane)
          (t nil)))

  (defvar *usse-host-tiles* nil)

  (defun usse-host-tiles (&optional (kind :f32))
    "the tiles of lane KIND: each USSE operation whose semantics writes a lane map of KIND (a move: any)"
    (or (cdr (assoc kind *usse-host-tiles*))
        (let ((out nil))
          (dolist (i (isa-insn-list 'isa.usse::usse))
            (let ((k (usse-lane-kind i)))
              (when (or (eq k kind) (eq k :any))
                (multiple-value-bind (params body args) (usse-lane-map i)
                  (let ((how (and params (usse-tile-args-kind args))))
                    ;; a tile of F32 lanes: an encoding whose decode can give F32 in its destination and
                    ;; sources (V16NMAD's are F16: not one)
                    (when (and how (isa.usse::usse-encode (insn-name i)
                                                          :slots (cons '(0 :type 5)
                                                                       (mapcar (lambda (a) (list (second a) :type 5)) args))))
                      (push (list :op (insn-name i) :rkind kind :params params
                                  :okinds (mapcar (constantly kind) params) :body body
                                  :slots (mapcar #'second args) :per-lane (eq how :lane))
                            out)))))))
          (setq out (nreverse out))
          (push (cons kind out) *usse-host-tiles*)
          out)))

  (defun usse-tile-of (op kind)
    (find op (usse-host-tiles kind) :key (lambda (tl) (getf tl :op))))

  (defun usse-tile-cost (op kind)
    "the SGX543's price of tile OP (four times a tile of one lane)"
    (let ((tl (usse-tile-of op kind)))
      (* (if (and tl (getf tl :per-lane)) 4 1) (isa.usse::usse-insn-cost op))))

  (defun usse-leaf-p (expr kind leaves)
    "a free operand: a lane variable, or a constant's bits (written into a temporary)"
    (and (eq kind :f32) (or (member expr leaves) (integerp expr))))

  (defun usse-operand-value (kind x)
    (declare (ignore kind))
    `(wrap 32 ,x))

  (defun usse-host (&optional (kind :f32))
    "the host table of the USSE's tiles of lane KIND"
    (list :tiles (lambda () (usse-host-tiles kind)) :leaf-p #'usse-leaf-p :cost #'usse-tile-cost
          :operand #'usse-operand-value))

  (defun usse-cover (body leaves &optional (kind :f32))
    "-> cost and plan of the cheapest cover of the lane BODY (canonical, float constants as bits) over
     LEAVES by USSE operations, or nil"
    (when (eq kind :u32)
      (error "USSE host: ~A" (second (assoc :u32 usse-host-gaps))))
    (with-isel-host ((usse-host kind))
      (let ((*alternatives* nil) (*uwidth-leaf* nil))
        (cover (explicit-conditions body) kind leaves (make-hash-table :test 'equal)))))

  ;;; ---- the words ------------------------------------------------------------------------------------

  (defun usse-words-of (op dest srcs slots per-lane)
    "the words of operation OP writing DEST (bank num) from SRCS ((bank num) ...) at SLOTS, F32 vec4:
     one word, or two (x y, z w), or four of one component each (PER-LANE)"
    (flet ((enc (mask d ss &rest more)
             (apply #'isa.usse::usse-encode op :mask mask
                    :slots (cons (list 0 :bank (first d) :num (second d) :type isa.usse:+t-f32+)
                                 (mapcar (lambda (s k) (list k :bank (first s) :num (second s) :type isa.usse:+t-f32+
                                                             :swz isa.usse:+swz-xyzw+ :flags 0))
                                         ss slots))
                    more)))
      (if per-lane
          ;; one component a word: the destination's component c, the source's component c
          (loop for c below 4
                collect (or (isa.usse::usse-encode
                             op :mask (ash 1 c)
                             :slots (cons (list 0 :bank (first dest) :num (second dest) :type isa.usse:+t-f32+)
                                          (mapcar (lambda (s k) (list k :bank (first s) :num (second s) :type isa.usse:+t-f32+
                                                                      :flags 0))
                                                  srcs slots))
                             :comp c)
                            (return-from usse-words-of nil)))
          (let ((one (enc 15 dest srcs :smask 15)))
            (if one
                (list one)
                (let ((lo (enc 3 dest srcs))
                      (hi (enc 3 (list (first dest) (+ 2 (second dest)))
                               (mapcar (lambda (s) (list (first s) (+ 2 (second s)))) srcs))))
                  (and lo hi (list lo hi))))))))

  (defun usse-plan-words (plan env out &key (kind :f32) (temp 0))
    "the USSE words computing PLAN (USSE-COVER's) into OUT (bank num, four words), its leaves at ENV
     ((leaf bank num) ...); temporaries from TEMP up, four words each -> the words, or nil and the reason"
    (let ((words nil) (where (copy-list env)) (next temp))
      (flet ((place (x)
               (or (cdr (assoc x where :test #'equal))
                   (if (integerp x)
                       (return-from usse-plan-words (values nil (second (assoc :const usse-host-gaps))))
                       (error "USSE host: no register for ~S" x)))))
        (if (eq (car plan) :leaf)
            ;; the value is a leaf: a move
            (let ((w (usse-words-of 'isa.usse::vmov out (list (place (second plan))) '(2) nil)))
              (if w (values w) (values nil isa.usse::*usse-encode-why*)))
            (let ((ssa (plan-ssa plan)))
              (loop for (step . rest) on ssa
                    do (destructuring-bind (var op &rest args) step
                         (let* ((tl (usse-tile-of op kind))
                                (dest (if rest (prog1 (list isa.usse:+b-temp+ next) (incf next 4)) out))
                                (w (usse-words-of op dest (mapcar #'place args) (getf tl :slots) (getf tl :per-lane))))
                           (unless w
                             (return-from usse-plan-words (values nil isa.usse::*usse-encode-why*)))
                           (setq words (append words w))
                           (push (cons var dest) where))))
              (values words)))))))
