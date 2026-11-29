;; the whole description loads together: every area in its own package
(in-package :cl-user)
(dolist (isa '(lps3.ppu::ppu lps3.spu::spu))
  (format t "~A ~D instructions~%" isa (length (lps3::isa-insn-list isa))))
(format t "hle ~A~%" (lps3.hle:nid "sys_initialize_tls"))
(format t "packages ~{~A~^ ~}~%"
        (sort (remove-if-not (lambda (n) (eql 0 (search "LPS3" n)))
                             (mapcar #'package-name (list-all-packages)))
              #'string<))
