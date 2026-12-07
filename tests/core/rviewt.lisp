;; register views (docs/norm.md, topic 1: DEFREGS :alias, :join) on the test ISA of rview.lisp: what a view's
;; read and write expand to, the table, and a program that writes through views and reads through their
;; files (and back), its state printed by both

(in-package :core)

(defun rvw-tidy (x)
  "X with its uninterned symbols named #:G1 #:G2 ... in order of appearance"
  (let ((seen nil))
    (labels ((walk (y)
               (cond ((and (symbolp y) y (null (symbol-package y)))
                      (or (cdr (assoc y seen))
                          (let ((g (make-symbol (format nil "G~D" (1+ (length seen))))))
                            (push (cons y g) seen)
                            g)))
                     ((consp y) (cons (walk (car y)) (walk (cdr y))))
                     (t y))))
      (walk x))))

(defun rvw-show (form)
  (let ((*isa-context* 'rvw))
    (format t "~S~%  => ~S~%" form (rvw-tidy (macroexpand-1 form)))))

(format t "files ~S views ~S~%" (regs-files 'rvw) (mapcar #'rf-name (regs-views 'rvw)))
(dolist (name '(mm se v vmid acch))
  (let ((f (regs-file 'rvw name)))
    (format t "~(~A~): alias ~S join ~S, its storage ~S~%" name (rf-alias f) (rf-join f)
            (mapcar (lambda (b) (list (rf-name (first b)) :lsb (second b) :width (third b) :at (fourth b)))
                    (rf-storage-bits 'rvw f)))))
(rvw-show '(reg mm n))
(rvw-show '(reg se n))
(rvw-show '(set-reg mm n v))
(rvw-show '(set-reg mm (+ n 1) (logior a b)))
(rvw-show '(reg v n))
(rvw-show '(set-reg v n x))
(rvw-show '(reg vmid n))
(rvw-show '(set-reg vmid n x))
(rvw-show '(reg acch))
(rvw-show '(set-reg acch x))
(rvw-show '(reg0 mm n))
(rvw-show '(set-reg-ext mm n 32 x :keep))
(rvw-show '(set-reg-ext mm n 32 x :zero))

(defun rvw-dump (cpu)
  (format t "gpr ~{~8,'0X~^ ~} acc ~8,'0X~%" (coerce (rvw-gpr cpu) 'list) (rvw-acc cpu))
  (format t "st ~{~20,'0X~^ ~}~%" (coerce (rvw-st cpu) 'list))
  (format t "vl ~{~16,'0X~^ ~} vh ~{~16,'0X~^ ~}~%" (coerce (rvw-vl cpu) 'list) (coerce (rvw-vh cpu) 'list))
  ;; the same state through the views
  (with-isa (rvw)
    (format t "mm ~{~16,'0X~^ ~} se ~{~4,'0X~^ ~}~%" (loop for n below 4 collect (reg mm n))
            (loop for n below 4 collect (reg se n)))
    (format t "v ~{~32,'0X~^ ~} vmid ~{~16,'0X~^ ~} acch ~4,'0X~%" (loop for n below 2 collect (reg v n))
            (loop for n below 2 collect (reg vmid n)) (reg acch))))

(let ((cpu (make-rvw)))
  (loop for v in '(#x00000000 #x11111111 #x2222ABCD #x33333333 #x44444444 #x55555555 #x66666666 #x77777777)
        for n from 0
        do (setf (aref (rvw-gpr cpu) n) v))
  (dolist (word *rvw-prog*) (rvw-execute cpu word))
  (rvw-dump cpu))
