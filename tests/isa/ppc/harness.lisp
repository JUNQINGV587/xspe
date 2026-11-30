;; shared helpers of the PPU tests: run assembled programs, print state

;; stub of the HLE's system call entry (src/sys/ps3/lv2 defines the real one)

(in-package :lps3.ppu)

(defun lv2-syscall (cpu)
  (format t "syscall ~D r3=~X~%" (gpr 11) (gpr 3))
  (setf (gpr 3) (wrap 64 (+ (gpr 3) 1000))))

(defvar *org* #x10000)

;; assemble PROGRAM at *org*, let INIT prepare the cpu, run to the end of the
;; program; returns the cpu
(defun run-prog (program &optional init (max 2000))
  (let ((cpu (make-ppu)) (end (ppu-load-program program *org*)))
    (setf (ppu-pc cpu) *org*)
    (when init (funcall init cpu))
    (let ((n (ppu-run cpu end max)))
      (unless (= (ppu-pc cpu) end)
        (format t "stopped at ~X after ~D steps, exc ~D~%" (ppu-pc cpu) n (ppu-exc cpu))))
    cpu))

(defun show-gprs (cpu &rest regs)
  (dolist (r regs) (format t " r~D=~X" r (gpr r)))
  (terpri))

(defun show-cr-xer (cpu)
  (format t " cr=~8,'0X xer=~X~%" (ppu-cr cpu) (ppu-xer cpu)))
