;;;; splan.lisp - the PICA200's registers planned from wanted abstract state, by inverting PICA-DERIVE.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The PICA as a GPU host: a presenter or a pair says what abstract state
;;;; it wants (gfx places and values); the planner finds register values
;;;; whose meaning (derive.lisp, PICA-DERIVE: the guest role's own
;;;; description) gives it. Nothing maps a gfx field to a register by hand:
;;;;
;;;;   1. the registers: those of the derivation's range (#x040-#x1FF) whose
;;;;      bits change the wanted place, found by running PICA-DERIVE on a
;;;;      scratch PICA with the register's bits flipped (PICA-PROBE); kept
;;;;      per place
;;;;   2. each register's fields: the runs of its bits that change the
;;;;      places wanted of it (core's GFX-BIT-FIELDS)
;;;;   3. the values: core's GFX-SOLVE-WORD, the generic inversion the
;;;;      Voodoo shares (src/core/gfx.lisp): enumerated, affine, or by
;;;;      bisection (the float24 viewport and depth registers)
;;;;      a want no register gives alone: its registers solved as one word,
;;;;      from a pseudo-random base where the fields that count only together
;;;;      (the scissor's mode and corners) show
;;;;   4. the result checked: the registers written on a scratch PICA, every
;;;;      want derived again
;;;;
;;;;   (pica-state-plan g '(((depth test) 1) ((viewport 0 width) 400.0)))
;;;;     -> ((#x107 . #x1) (#x41 . #x439000)) and the wants refused, each with its reason
;;;;
;;;; A want no register of the range gives (the fog and lighting tables,
;;;; written through their data ports) is refused by name. The planner runs
;;;; in the evaluator, where a presenter is built (src/present/pc*.lisp).

(in-package :isa.pica)

(defconstant +pica-plan-first+ #x040)
(defconstant +pica-plan-end+ #x200)

(defvar *pica-scratch* nil)
(defvar *pica-plan-regs* nil "place -> the registers whose bits change it (a cache)")
(defvar *pica-plan-regs-2* (make-hash-table :test #'equal) "the places whose second-order registers are in the cache")

(defun pica-probe-many (g ids x)
  "the abstract state PICA-DERIVE gives with the registers IDS of G's registers set to the 32-bit words of
   X, the first the lowest"
  (unless *pica-scratch* (setq *pica-scratch* (make-pica-gpu)))
  (let ((s *pica-scratch*))
    (replace (pg-regs s) (pg-regs g))
    (replace (pg-lut-fog s) (pg-lut-fog g))
    (loop for id in ids for k from 0 do (setf (pg-reg s id) (ldb (byte 32 (* 32 k)) x)))
    (setf (pg-gfx s) (make-gfx))
    (pica-derive s)
    (pg-gfx s)))

(defun pica-probe (g id v)
  "the abstract state PICA-DERIVE gives with register ID of G's registers set to V"
  (pica-probe-many g (list id) v))

(defun pica-words (g ids)
  "the registers IDS of G as one integer, the first the lowest word"
  (loop for id in ids for k from 0 sum (ash (pg-reg g id) (* 32 k))))

(defvar *pica-random* nil "a register file of pseudo-random words (a 32-bit LCG): a second base to probe from")

(defun pica-random-base ()
  (unless *pica-random*
    (setq *pica-random* (make-pica-gpu))
    (let ((x 20261205))
      (loop for id from +pica-plan-first+ below +pica-plan-end+
            do (setq x (logand (+ (* x 1103515245) 12345) #xFFFFFFFF))
               (setf (pg-reg *pica-random* id) (logxor x (ash x -16))))))
  *pica-random*)

(defun pica-find-regs (g places)
  "for PLACES not yet in the cache: the registers of the derivation's range whose bits change each (flipped
   all, or half of them), from G's registers and from a pseudo-random base (a field that counts only when
   another register's is set: the scissor's corners and its mode); one derivation a probe for all"
  (unless *pica-plan-regs* (setq *pica-plan-regs* (make-hash-table :test #'equal)))
  (let ((new (remove-duplicates (remove-if (lambda (p) (nth-value 1 (gethash p *pica-plan-regs*))) places)
                                :test #'equal)))
    (when new
      (let ((found (mapcar (lambda (p) (declare (ignore p)) nil) new)))
        (dolist (base (list g (pica-random-base)))
          (let ((at (let ((x (pica-probe base 0 (pg-reg base 0)))) (mapcar (lambda (p) (gfx-place-get x p)) new))))
            (loop for id from +pica-plan-first+ below +pica-plan-end+
                  do (let ((v (pg-reg base id)))
                       (dolist (m '(#xFFFFFFFF #x55555555 #xAAAAAAAA))
                         (let ((x (pica-probe base id (logxor v m))))
                           (setq found (loop for p in new for a in at for f in found
                                             collect (if (and (not (member id f)) (not (gfx-same a (gfx-place-get x p))))
                                                         (cons id f) f)))))))))
        (loop for p in new for f in found do (setf (gethash p *pica-plan-regs*) (sort f #'<))))))
  nil)

(defun pica-find-regs-2 (g place)
  "the registers whose bits change PLACE once one of those PICA-FIND-REGS found is flipped (a field that
   counts only when another register's is set: the scissor's corners need its mode); added to the cache"
  (when (getf (gethash place *pica-plan-regs-2*) :done)
    (return-from pica-find-regs-2 (gethash place *pica-plan-regs*)))
  (setf (gethash place *pica-plan-regs-2*) (list :done t))
  (let ((out (copy-list (gethash place *pica-plan-regs*))))
    (dolist (r (gethash place *pica-plan-regs*))
      (dolist (base (list g (pica-random-base)))
        (let ((b2 (make-pica-gpu)))
          (replace (pg-regs b2) (pg-regs base))
          (setf (pg-reg b2 r) (logxor (pg-reg b2 r) #xFFFFFFFF))
          (let ((at (gfx-place-get (pica-probe b2 0 (pg-reg b2 0)) place)))
            (loop for id from +pica-plan-first+ below +pica-plan-end+
                  do (let ((v (pg-reg b2 id)))
                       (when (and (not (member id out))
                                  (some (lambda (m) (not (gfx-same at (gfx-place-get (pica-probe b2 id (logxor v m)) place))))
                                        '(#xFFFFFFFF #x55555555 #xAAAAAAAA)))
                         (push id out))))))))
    (setf (gethash place *pica-plan-regs*) (sort out #'<))))

(defun pica-place-regs (g place)
  "the registers whose bits change PLACE (PICA-FIND-REGS)"
  (pica-find-regs g (list place))
  (gethash place *pica-plan-regs*))

(defun pica-solve-joint (s place target ids)
  "TARGET at PLACE by the registers IDS of S solved as one word: the fields that change the place found
   from the pseudo-random base, started there, the other bits S's -> the refusal, or nil when solved (S's
   registers set)"
  (let* ((rnd (pica-words (pica-random-base) ids))
         (rprobe (lambda (x) (pica-probe-many (pica-random-base) ids x)))
         (fields (gfx-bit-fields rprobe rnd (* 32 (length ids)) (list place)))
         (start (pica-words s ids)))
    (dolist (f fields)
      (setq start (dpb (ldb (byte (cdr f) (car f)) rnd) (byte (cdr f) (car f)) start)))
    ;; a gate no single bit opens (a field read only when another register's field is nonzero, as the
    ;; colour write mask is read only when FB_COLOR_WRITE's four bits are not all 0): when no field
    ;; counts from the start, one register's whole word from the pseudo-random base, the first that opens
    ;; it; the derivation's check after the plan finds a want that word undid
    (when (null (gfx-deps (lambda (x) (pica-probe-many s ids x)) start fields place))
      (let ((open (loop for k below (length ids)
                        for x = (dpb (ldb (byte 32 (* 32 k)) rnd) (byte 32 (* 32 k)) start)
                        when (gfx-deps (lambda (y) (pica-probe-many s ids y)) x fields place) return x)))
        (when open (setq start open))))
    (multiple-value-bind (v r)
        (gfx-solve-word (lambda (x) (pica-probe-many s ids x)) start fields (list (list place target))
                        :name (format nil "registers ~{#x~3,'0X~^ ~}" ids))
      (unless r
        (loop for id in ids for k from 0 do (setf (pg-reg s id) (ldb (byte 32 (* 32 k)) v))))
      (first r))))

(defun pica-state-plan (g wants &key all)
  "the register writes giving WANTS ((place value) ...) from G's registers -> (values ((id . value) ...)
   refused), REFUSED ((place value why) ...). ALL: every register a want's place reads, written or not (a
   GPU whose registers are not known to be G's)"
  (let ((s (make-pica-gpu)) (touched nil) (refused nil) (groups nil))
    (replace (pg-regs s) (pg-regs g))
    (replace (pg-lut-fog s) (pg-lut-fog g))
    (pica-find-regs g (mapcar #'first wants))
    ;; the wants by their first register
    (dolist (w wants)
      (let ((regs (pica-place-regs g (first w))))
        (if regs
            (let ((e (assoc (first regs) groups))) (if e (nconc e (list w)) (push (list (first regs) w) groups)))
            (push (list (first w) (second w) "no PICA register of #x040-#x1FF writes it") refused))))
    (setq groups (sort groups #'< :key #'car))
    (flet ((solve (id ws)
             (let ((probe (lambda (x) (pica-probe s id x))))
               (multiple-value-bind (v r)
                   (gfx-solve-word probe (pg-reg s id) (gfx-bit-fields probe (pg-reg s id) 32 (mapcar #'first ws)) ws
                                   :name (format nil "register #x~3,'0X" id))
                 (setf (pg-reg s id) v)
                 (pushnew id touched)
                 r))))
      (let ((failed nil))
        (dolist (e groups)
          (setq failed (append failed (solve (car e) (cdr e)))))
        ;; what its first register cannot give: the place's registers with the second-order ones (a field
        ;; that counts only when another register's is set), each alone, then together; again while one
        ;; more is solved, as a want solved may set what another needs (the scissor's mode)
        (loop
          (let ((progress nil) (left nil))
            (dolist (r failed)
              (let* ((regs (pica-find-regs-2 g (first r))) (ok nil) (why r))
                (dolist (id regs)
                  (unless ok
                    (when (null (solve id (list (list (first r) (second r)))))
                      (setq ok t))))
                (when (and (not ok) (<= 2 (length regs) 4))
                  (let ((j (pica-solve-joint s (first r) (second r) regs)))
                    (if j (setq why j) (progn (setq ok t) (dolist (id regs) (pushnew id touched))))))
                (if ok (setq progress t) (push why left))))
            (setq failed (nreverse left))
            (when (or (not progress) (null failed)) (return))))
        (setq refused (append refused failed))
        ;; a want a later solve undid (the scissor's width, solved before its x moved the corner): solved
        ;; again with the others in place, while that changes something, four rounds at most
        ;; a register's solution kept only when it undoes no want that held, or when more wants hold after it
        (flet ((held ()
                 (let ((d (pica-probe s +pica-plan-first+ (pg-reg s +pica-plan-first+))))
                   (remove-if-not (lambda (w) (and (not (find (first w) refused :key #'first :test #'equal))
                                                   (gfx-same (gfx-place-get d (first w)) (second w))))
                                  wants))))
          (loop repeat 4
                do (let ((undone (set-difference (remove-if (lambda (w) (find (first w) refused :key #'first :test #'equal))
                                                            wants)
                                                 (held))))
                     (when (null undone) (return))
                     (dolist (w undone)
                       (let ((regs (union (pica-place-regs g (first w)) (pica-find-regs-2 g (first w)))) (ok nil))
                         (dolist (id regs)
                           (unless ok
                             (let ((before (held)) (old (pg-reg s id)))
                               (if (and (null (solve id (list w)))
                                        (or (subsetp before (held)) (> (length (held)) (length before))))
                                   (setq ok t)
                                   (setf (pg-reg s id) old)))))
                         (when (and (not ok) (<= 2 (length regs) 4))
                           (let ((before (held)) (old (mapcar (lambda (id) (pg-reg s id)) regs)))
                             (if (and (null (pica-solve-joint s (first w) (second w) regs))
                                      (or (subsetp before (held)) (> (length (held)) (length before))))
                                 (dolist (id regs) (pushnew id touched))
                                 (loop for id in regs for v in old do (setf (pg-reg s id) v))))))))))))
    ;; the bits no want reads put back to G's: each bit of a written register that differs from G's,
    ;; flipped back when every want still derives the same (the joint solve's whole words)
    (dolist (id touched)
      (dotimes (b 32)
        (unless (= (ldb (byte 1 b) (pg-reg s id)) (ldb (byte 1 b) (pg-reg g id)))
          (let* ((x (logxor (pg-reg s id) (ash 1 b))) (d (pica-probe s id x)))
            (when (every (lambda (w) (gfx-same (gfx-place-get d (first w))
                                               (gfx-place-get (pica-probe s id (pg-reg s id)) (first w))))
                         wants)
              (setf (pg-reg s id) x))))))
    ;; checked: every want derived again from the registers
    (setf (pg-gfx s) (make-gfx))
    (pica-derive s)
    (dolist (w wants)
      (unless (or (eql (gfx-place-get (pg-gfx s) (first w)) (second w))
                  (find (first w) refused :key #'first :test #'equal))
        (push (list (first w) (second w) "a later write undid it") refused)))
    (when all
      (dolist (w wants)
        (dolist (id (union (pica-place-regs g (first w)) (pica-find-regs-2 g (first w)))) (pushnew id touched))))
    (values (loop for id in (sort touched #'<)
                  when (or all (/= (pg-reg s id) (pg-reg g id))) collect (cons id (pg-reg s id)))
            (nreverse refused))))
