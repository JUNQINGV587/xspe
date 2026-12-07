;; The IA-32 host's MMX register class (src/isel/i386.lisp) on a model with MMX: the MMX forms' tiles (search
;; tiles: the recompiler emits none yet), each register kind's storage from the description's views (an MMX
;; value is held in the x87's ST, src/isa/i386/state.lisp), 64-bit values of the guest's state covered with
;; them, each plan proved, priced by the model's simulated block and listed with the storage it holds
(in-package :isel)

(defun mmx-hundredths (x)
  "X (a number) with two decimals: ctil's FORMAT has no ~F"
  (let ((c (round (* 100 x)))) (format nil "~D.~2,'0D" (floor c 100) (mod c 100))))

(let* ((all (i386-all-tiles)) (rec (i386-tiles))
       (mmx (remove-if-not (lambda (tl) (member :mm64 (i386-tile-kinds tl))) all))
       (*print-pretty* nil))
  (format t "i386 ~(~A~)~{ +~(~A~)~} (cost model ~(~A~)): ~D tiles, ~D the recompiler's, ~D with an MMX register~%"
          (isa.i386::i386-model) isa.i386::*i386-extra-features* *cost-cpu* (length all) (length rec) (length mmx))
  (format t "every MMX tile out of the recompiler's: ~A~%"
          (if (notany (lambda (tl) (member tl rec)) mmx) "yes" "no"))
  (format t "storage: :i64 ~S, :mm64 ~S~%" (i386-kind-storage :i64) (i386-kind-storage :mm64))
  (dolist (op '(isa.i386::paddd.mm.mm/m64 isa.i386::pmaddwd.mm.mm/m64 isa.i386::psllq.mm.imm8
                isa.i386::movd.mm.r/m32 isa.i386::movd.r/m32.mm isa.i386::punpckldq.mm.mm/m32 isa.i386::pand.mm.mm/m64))
    (let ((tl (i386-tile-of op)))
      (format t "~(~A~): ~:[no tile~;~:*~(~S~) ~(~S~) <- ~(~S~)~%  ~S~]~%" op (and tl (getf tl :rkind))
              (and tl (getf tl :okinds)) (and tl (getf tl :params)) (and tl (getf tl :body))))))

;; 64-bit values of two state slots of 64 bits, covered as MMX values; each plan proved equal to its value,
;; its price and the simulated block of the model's machine, the storage its values are held in
(let ((*print-pretty* nil)
      (*uwidth-leaf* (lambda (x) (and (consp x) (eq (car x) :slot) 64))))
  (with-isel-host ((isel-host :i386))
    (let ((*tile-source* #'i386-all-tiles))
      ;; the bitwise ones, a shift of the 64 bits, two lanes of 32 bits added; a NOT has no MMX form (PXOR
      ;; with all ones needs a constant, and no constant is an MMX operand)
      (dolist (e '((logand (:slot a) (:slot b))
                   (logior (:slot a) (:slot b))
                   (logxor (:slot a) (lognot (:slot b)))
                   (wrap 64 (ash (:slot a) 8))
                   (logior (wrap 32 (+ (wrap 32 (:slot a)) (wrap 32 (:slot b))))
                           (ash (wrap 32 (+ (wrap 32 (ash (:slot a) -32)) (wrap 32 (ash (:slot b) -32)))) 32))))
        (multiple-value-bind (cost plan) (cover (simp (width-tidy (simp e))) :mm64 nil (make-hash-table :test 'equal))
          (format t "~S:~%  [~A]~{ ~(~A~)~}~%" e cost (and plan (plan-ssa plan)))
          (when plan
            (format t "  forms~{ ~(~A~)~}; storage ~S; proved ~(~A~)~%" (i386-plan-forms plan :mm64)
                    (i386-plan-storage plan)
                    (car (prove-same e `(wrap 64 ,(host-plan-expr plan (isel-host :i386)))
                                     :slots '((a . 64) (b . 64)) :reg-width 32)))
            (multiple-value-bind (r n) (i386-plan-mca plan :mm64)
              (format t "  block: ~D instructions, ~A cycles, limit ~(~A~)~%" n (mmx-hundredths (first r)) (seventh r)))))))))
