;; shared helpers for the SPU tests: assemble, run, print registers

(in-package :lps3.spu)

(defun run-spu (program &key (limit 10000) (cpu (make-spu)))
  "assemble PROGRAM at 0, run it, report how it ended; returns the cpu"
  (spu-load-program cpu program 0)
  (spu-start cpu 0)
  (let ((n (spu-run cpu limit)))
    (format t "ran ~D status ~X stop ~X pc ~5,'0X~%" n (spu-status cpu) (spu-stop-code cpu) (spu-pc cpu)))
  cpu)

(defun show-regs (cpu &rest regs)
  (dolist (r regs)
    (format t "r~D ~32,'0X~%" r (aref (spu-gpr cpu) r))))
