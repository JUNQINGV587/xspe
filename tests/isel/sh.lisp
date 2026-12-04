;; SuperH -> SuperH: the SH-2 as its own host (the identity) and the SH-1
;; on the SH-2; the SH-4 as its own; every covering checked against the
;; guest instruction on random inputs (src/isel/shsh.lisp)
(in-package :isel)
(print-sh-sh 'isa.sh::sh2 'isa.sh::sh2 50)
(print-sh-sh 'isa.sh::sh1 'isa.sh::sh2 50)
(print-sh-sh 'isa.sh::sh4 'isa.sh::sh4 50)
