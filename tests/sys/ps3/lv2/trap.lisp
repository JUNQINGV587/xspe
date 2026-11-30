;; the PPU runs an HLE thunk: opcode 1 traps into the HLE function it names
(in-package :sys.ps3.lv2)

(let ((cpu (make-ppu)))
  (loop for c across "hello" for i from 0 do (mem-write 8 (+ #x30000 i) (char-code c)))
  (mem-write 8 #x30005 0)
  (mem-write 32 #x10000 (hle-trap-word (hle-index "sysPrxForUser" "_sys_strlen")))
  (setf (aref (ppu-gpr cpu) 3) #x30000
        (ppu-lr cpu) #x20000
        (ppu-pc cpu) #x10000)
  (ppu-step cpu)
  (format t "strlen ~D pc ~X~%" (aref (ppu-gpr cpu) 3) (ppu-pc cpu)))
