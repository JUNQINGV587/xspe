;; How the emitter computes a variant's plans (src/rec/gen.lisp), on plans made here with the PPU's map:
;; which repeated subplans it computes once.
(in-package :rec)

(defun op-node (op &rest children)
  (let ((tile (or (isel::x86-tile-of op) (error "no x86 tile ~S" op))))
    (list* :op op (getf tile :rkind) (getf tile :okinds) children)))

(defun form-heads (forms head)
  "the second element of every (HEAD x ...) in FORMS, in order"
  (let ((out nil))
    (labels ((walk (f) (when (consp f)
                         (if (eq (car f) head) (push (second f) out) (mapc #'walk f)))))
      (walk forms))
    (nreverse out)))

(let ((*print-pretty* nil) (isel::*prove-isa* 'isa.ppc::ppu))
  ;; 1. a rotate in the two branches of a static choice: the emitter writes one branch, so nothing repeats and
  ;;    nothing is held for the other; the same rotate before the choice and in a branch is computed once
  (let* ((rol (op-node 'isa.x86::rol.r/m64.imm8 '(:leaf (:reg isa.ppc::rs)) '(:leaf 3)))
         (exclusive (list :static '(= isa.ppc::mb 0)
                          (op-node 'isa.x86::and.r/m64.r64 rol '(:leaf 255))
                          (op-node 'isa.x86::and.r/m64.r64 rol '(:leaf 65535))))
         (on-a-path (op-node 'isa.x86::or.r/m64.r64 rol
                             (list :static '(= isa.ppc::mb 0) (op-node 'isa.x86::and.r/m64.r64 rol '(:leaf 255)) '(:leaf 0)))))
    (dolist (c (list (cons "the rotate in each branch of a static choice" exclusive)
                     (cons "the rotate before the choice and in a branch" on-a-path)))
      (let ((writes (list (cons '(:gpr isa.ppc::ra) (cdr c)))))
        (format t "~A: shared ~A, pins ~D~%" (car c)
                (if (variant-share-need writes) "yes" "no")
                (length (form-heads (gen-variant writes) 'rec-pin)))))))
