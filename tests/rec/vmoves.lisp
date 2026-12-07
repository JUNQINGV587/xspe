;; Every 128-bit move REC-VMOVE-FORM may pick, on each kind of host, is a form
;; the x86 description has: a name only the AVX-512VL hosts read stopped their
;; kit's build while every other host built.
(in-package :rec)

(dolist (tier *rec-vmove-forms*)
  (dolist (k (cdr tier))
    (format t "~(~A ~A~) ~(~A~): ~A~%" (car tier) (car k) (cdr k)
            (if (gethash (cdr k) (isa.x86::x86-mode-forms (isa.x86::x86-mode))) "a form" "NO SUCH FORM"))))
