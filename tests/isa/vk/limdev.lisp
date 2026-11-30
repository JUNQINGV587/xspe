;; a device build: every value of the device meets the spec's requirement at
;; the build's core version (ctil --eval; the same check as configure's
;; cmake/vkdevice.cmake, written again here)
(in-package :isa.vk)

(defun lim-ge (a b)
  "A at least B: numbers, or t over nil"
  (cond ((and (numberp a) (numberp b)) (>= a b))
        ((eq b nil) t)
        (t (eq a t))))

(let ((checked 0) (bad 0))
  (maphash
   (lambda (name e)
     (multiple-value-bind (req applies) (vk-spec-requirement e)
       (when applies
         (setq checked (+ checked 1))
         (let ((dv (vkl-device e)) (ok nil))
           (cond ((not (vkl-device-p e))
                  (setq ok (and (eq (vkl-kind e) :feature) (null req))))
                 ((eq (vkl-kind e) :feature)
                  (setq ok (or (null req) (eq dv t))))
                 ((eq (vkl-kind e) :subset)
                  (setq ok (= (logand dv req) req)))
                 ((eq (vkl-kind e) :range)
                  (setq ok (and (<= (first dv) (first req)) (>= (second dv) (second req)))))
                 (t
                  (let ((ds (if (consp dv) dv (list dv))) (rs (if (consp req) req (list req))))
                    (setq ok (and (= (length ds) (length rs))
                                  (every (if (eq (vkl-kind e) :min)
                                             #'lim-ge
                                             (lambda (a b) (lim-ge b a)))
                                         ds rs))))))
           (unless ok
             (setq bad (+ bad 1))
             (format t "FAIL ~(~A~) (~A ~(~S~)): device ~S, spec ~S~%"
                     name (vkl-member e) (vkl-kind e) dv req))))))
   *vk-limits*)
  (unless (eq *vk-limits-source* :device)
    (setq bad (+ bad 1))
    (format t "FAIL not a device build~%"))
  (format t "~D requirements of Vulkan ~A checked~%" checked *vk-limits-api*)
  (format t "~A~%" (if (= bad 0) "vk_limits_device ok" "vk_limits_device FAILED")))
