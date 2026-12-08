;; The C bitcode's sys call (src/isa/cbc/sys.lisp) in the evaluator, answered by
;; HOST-CBC-SYS's reference: write to fd 1, map, a call the reference does not
;; answer (-ENOSYS, said), and exit, which ends the program in the bitcode itself
(in-package :isa.cbc)

(defun run-sys (cpu k)
  "run sys K on CPU at pc #x1000"
  (setf (cbc-pc cpu) #x1000 (cbc-npc cpu) #x1008 (cbc-exc cpu) 0)
  (cbc-execute cpu (isa-encode 'cbc 'sys :imm k))
  cpu)

(let ((cpu (make-cbc)) (text "written by sys"))
  (dotimes (i (length text))
    (cbc-store 8 (+ #x2000 i) (char-code (char text i))))
  (cbc-store 8 (+ #x2000 (length text)) 10)
  (setf (aref (cbc-r cpu) 0) 1 (aref (cbc-r cpu) 1) #x2000 (aref (cbc-r cpu) 2) (+ (length text) 1))
  (run-sys cpu 2)
  (format t "write -> ~D~%" (aref (cbc-r cpu) 0))
  (setf (aref (cbc-r cpu) 0) 100000)
  (run-sys cpu 10)
  (format t "map 100000 -> ~X~%" (aref (cbc-r cpu) 0))
  (setf (aref (cbc-r cpu) 0) 1)
  (run-sys cpu 10)
  (format t "map 1 -> ~X~%" (aref (cbc-r cpu) 0))
  (run-sys cpu 3)
  (format t "open in the reference -> ~D~%" (sext 64 (aref (cbc-r cpu) 0)))
  (setf (aref (cbc-r cpu) 0) 7)
  (run-sys cpu 0)
  (format t "exit 7: exception ~D, r0 ~D, pc ~X~%" (cbc-exc cpu) (aref (cbc-r cpu) 0) (cbc-pc cpu))
  ;; hcall: no host function in the reference, said, -ENOSYS in r0, the block left
  (setf (cbc-exc cpu) 0 (cbc-pc cpu) #x1000 (cbc-npc cpu) #x1008)
  (cbc-execute cpu (isa-encode 'cbc 'hcall :imm 3))
  (format t "hcall 3 -> ~D, exception ~D~%" (sext 64 (aref (cbc-r cpu) 0)) (cbc-exc cpu)))
