;; vk-limit, vk-feature and vk-extension are constants: lowered, the program
;; holds their values and no trace of the tables (tests/isa/vk/limits.cmake).
;; The same lines come from ctil --eval (limrun.lisp calls the entry), from
;; the C and from vklimits.h (limitsh.c).
(in-package :isa.vk)

(defun lim-fits-push (n)
  (declare (type (unsigned-byte 32) n))
  (if (<= n (vk-limit max-push-constants-size)) 1 0))

(defun lim-ubo-align (n)
  "N rounded up to the uniform buffer offset alignment"
  (declare (type (unsigned-byte 32) n))
  (let ((a (vk-limit min-uniform-buffer-offset-alignment)))
    (* a (floor (+ n (- a 1)) a))))

(defun lim-say (label x)
  (declare (type (signed-byte 64) x))
  (host-write-string label)
  (host-write-dec x)
  (host-newline))

(define-entry lim-main "main" ()
  (lim-say "push " (vk-limit max-push-constants-size))
  (lim-say "fits-push-200 " (lim-fits-push 200))
  (lim-say "ubo-align " (vk-limit min-uniform-buffer-offset-alignment))
  (lim-say "ubo-align-300 " (lim-ubo-align 300))
  (lim-say "image2d " (vk-limit max-image-dimension2d))
  (lim-say "workgroup-z " (vk-limit max-compute-work-group-size 2))
  (lim-say "anisotropy " (if (vk-feature sampler-anisotropy) 1 0))
  (lim-say "bc " (if (vk-feature texture-compression-bc) 1 0))
  (lim-say "push-descriptor " (if (vk-extension "VK_KHR_push_descriptor") 1 0)))
