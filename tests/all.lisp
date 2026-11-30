;; the whole description loads together: every area in its own package
(in-package :cl-user)
(dolist (isa '(isa.ppc::ppu isa.spu::spu))
  (format t "~A ~D instructions~%" isa (length (core::isa-insn-list isa))))
(format t "hle ~A~%" (sys.ps3.lv2:nid "sys_initialize_tls"))
(format t "packages ~{~A~^ ~}~%"
        (sort (remove-if-not (lambda (n) (or (member n '("CORE" "LIB" "PRESENT" "ISEL" "REC") :test #'string=)
                                            (eql 0 (search "ISA." n)) (eql 0 (search "SYS." n))))
                             (mapcar #'package-name (list-all-packages)))
              #'string<))
