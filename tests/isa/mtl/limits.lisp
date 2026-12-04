;; gen/limits.lisp and build mtllimits.lisp load, and every limit/feature has a
;; valid value of its kind (ctil --eval; tests/isa/mtl/limits.cmake).
(in-package :isa.mtl)

(let ((limits 0) (features 0) (bad 0))
  (maphash
   (lambda (name e)
     (let ((v (if (eq (mtll-kind e) :feature)
                  (macroexpand-1 `(mtl-feature ,name))
                  (mtl-limit-value name))))
       (flet ((fail (why)
                (setq bad (+ bad 1))
                (format t "FAIL ~(~A~) (~A): ~A ~S~%" name (mtll-prop e) why v)))
         (cond ((eq (mtll-kind e) :feature)
                (setq features (+ features 1))
                (unless (member v '(t nil)) (fail "a feature is t or nil")))
               (t
                (setq limits (+ limits 1))
                (unless (member (mtll-kind e) '(:min :max))
                  (fail "unknown kind"))
                (cond ((null v)
                       (when (eq (mtll-kind e) :min)
                         (fail "a :min limit always has a value")))
                      ((> (mtll-count e) 1)
                       (unless (and (listp v) (= (length v) (mtll-count e)))
                         (fail "an array limit has one value per element")))
                      (t
                       (unless (and (integerp v) (>= v 0))
                         (fail "limit must be a non-negative integer")))))))))
   *mtl-limits*)
  (format t "source ~(~S~) family ~A~%" *mtl-limits-source* *mtl-limits-family*)
  (format t "~D limits, ~D features~%" limits features)
  (format t "~A~%" (if (= bad 0) "mtl_limits ok" "mtl_limits FAILED")))
