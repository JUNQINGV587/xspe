;; Device build: every probed value meets the requested family's requirements
;; (ctil --eval; mirrors cmake/mtldevice.cmake).
(in-package :isa.mtl)

(let ((checked 0) (bad 0))
  (maphash
   (lambda (name e)
     (let ((dv (if (mtll-device-p e) (mtll-device e) :missing))
           (ok nil))
       ;; Compare against apple7 Metal 4 baseline
       (let* ((*mtl-limits-family* (or (getf *mtl-limits-info* :req-family) "apple7"))
              (req (mtl-spec-requirement e)))
         (setq checked (+ checked 1))
         (cond ((eq dv :missing) (setq ok nil))
               ((eq (mtll-kind e) :feature)
                (setq ok (or (null req) (eq dv t))))
               (t
                (let ((ds (if (consp dv) dv (list dv)))
                      (rs (if (consp req) req (list req))))
                  (setq ok (and (= (length ds) (length rs))
                                (every (if (eq (mtll-kind e) :min) #'>= #'<=)
                                       ds rs))))))
         (unless ok
           (setq bad (+ bad 1))
           (format t "FAIL ~(~A~) (~A ~(~S~)): device ~S, spec ~S~%"
                   name (mtll-prop e) (mtll-kind e) dv req)))))
   *mtl-limits*)
  (unless (eq *mtl-limits-source* :device)
    (setq bad (+ bad 1))
    (format t "FAIL not a device build~%"))
  (format t "~D Metal requirements checked for ~A~%" checked *mtl-limits-family*)
  (format t "~A~%" (if (= bad 0) "mtl_limits_device ok" "mtl_limits_device FAILED")))
