;; the 750's operating environment (gekko, src/isa/ppc/oea.lisp): MSR, the
;; SPR moves, the segment registers, the exceptions delivered to their
;; vectors and rfi back, BAT translation, the time base and the decrementer

(in-package :isa.ppc)

;; step PROGRAM (at *org*, INIT preparing the cpu) to its end, each
;; exception delivered as a machine does (ppc-take-exception) and counted;
;; HANDLERS: (offset program) pairs assembled at their vectors
(defun run-oea (program handlers &optional init (max 400))
  (let ((cpu (make-ppu)) (end (ppu-load-program program *org*)) (n 0) (taken 0))
    (dolist (h handlers) (ppu-load-program (second h) (first h)))
    (setf (ppu-pc cpu) *org* (ppu-msr cpu) #x2000)        ; supervisor, FP on, translation off
    (when init (funcall init cpu))
    (loop
      (when (or (= (ppu-pc cpu) end) (>= n max)) (return))
      (ppu-step cpu)
      (unless (= (ppu-exc cpu) 0)
        (setq taken (+ taken 1))
        (ppc-take-exception cpu))
      (setq n (+ n 1)))
    (unless (= (ppu-pc cpu) end)
      (format t " stopped at ~X after ~D steps~%" (ppu-pc cpu) n))
    (format t " exceptions ~D msr=~8,'0X srr0=~X srr1=~8,'0X~%" taken (ppu-msr cpu)
            (aref (ppu-spr cpu) 26) (aref (ppu-spr cpu) 27))
    cpu))

;; a handler that records SRR0 and SRR1 in r20 and r21, counts in r22, and
;; returns past the instruction that raised (SRR0 + 4)
(defparameter *skip-handler*
  '((mfspr 20 26) (mfspr 21 27) (addi 22 22 1) (addi 23 20 4) (mtspr 26 23) (rfi)))

(format t "sc: SRR0 the next instruction, MSR's bits cleared, rfi back~%")
(let ((cpu (run-oea '((li 3 7) (sc 0) (li 4 8))
                    '((#xC00 ((mfspr 20 26) (mfspr 21 27) (mfmsr 24) (addi 22 22 1) (rfi))))
                    (lambda (cpu) (setf (ppu-msr cpu) #x0001B032)))))   ; ILE EE ME FP IR DR RI
  (show-gprs cpu 3 4 20 21 22 24))

(format t "privileged instructions in user state: program exception, cause #x40000~%")
(let ((cpu (run-oea '((li 3 #x4000) (mtmsr 3)          ; PR on
                      (mfmsr 5)                         ; privileged
                      (mfspr 6 272)                     ; SPRG0, privileged
                      (mfspr 7 8)                       ; LR, a user SPR
                      (rfi))                            ; privileged
                    (list (list #x700 *skip-handler*)))))
  (show-gprs cpu 20 21 22))

(format t "an SPR the 750 does not have: illegal, cause #x80000; a user SPR's write: illegal~%")
(let ((cpu (run-oea '((mfspr 5 256) (mtspr 268 3) (mfspr 6 1023))
                    (list (list #x700 *skip-handler*)))))
  (show-gprs cpu 20 21 22))

(format t "FP unavailable: the instruction again once the handler sets MSR[FP]~%")
(let ((cpu (run-oea '((li 3 0) (mtmsr 3) (fadd 1 2 2) (li 4 1))
                    '((#x800 ((mfspr 20 26) (mfspr 21 27) (addi 22 22 1)
                              (ori 21 21 #x2000) (mtspr 27 21) (rfi))))
                    (lambda (cpu) (setf (aref (ppu-fpr cpu) 2) #x3FF0000000000000)))))
  (show-gprs cpu 4 20 21 22)
  (format t " f1=~X~%" (aref (ppu-fpr cpu) 1)))

(format t "trap: program exception, cause #x20000, SRR0 the trap~%")
(let ((cpu (run-oea '((li 3 5) (twi 4 3 5)) (list (list #x700 *skip-handler*)))))
  (show-gprs cpu 20 21 22))

(format t "MSR[IP]: the vectors at #xFFF00000~%")
(let ((cpu (run-oea '((sc 0)) nil (lambda (cpu) (setf (ppu-msr cpu) #x2040)) 1)))
  (format t " pc=~X msr=~X~%" (ppu-pc cpu) (ppu-msr cpu)))

(format t "an interrupt: delivered only with MSR[EE] set, SRR0 the next instruction~%")
(let ((cpu (make-ppu)))
  (setf (ppu-pc cpu) #x80001234 (ppu-msr cpu) #x2000)
  (format t " EE clear: ~D, pc=~X~%" (ppc-interrupt cpu #x500) (ppu-pc cpu))
  (setf (ppu-msr cpu) #xA032)
  (format t " EE set: ~D, pc=~X srr0=~X srr1=~X msr=~X~%" (ppc-interrupt cpu #x900) (ppu-pc cpu)
          (aref (ppu-spr cpu) 26) (aref (ppu-spr cpu) 27) (ppu-msr cpu)))

(format t "SPR writes: HID1, HID2 and PVR keep their read-only bits~%")
(let ((cpu (run-oea '((li 3 -1) (mtspr 1009 3) (mfspr 4 1009)
                      (lis 5 #x0F00) (mtspr 920 3) (mfspr 6 920)
                      (mtspr 287 3) (mfspr 7 287)
                      (mtspr 912 3) (mfspr 8 912)
                      (mtspr 936 3))                     ; UMMCR0: a user SPR, read-only
                    (list (list #x700 *skip-handler*)))))
  (show-gprs cpu 4 6 7 8 22))

(format t "user mirrors of the performance monitor read the supervisor SPRs~%")
(let ((cpu (run-oea '((li 3 1234) (mtspr 953 3) (li 4 #x4000) (mtmsr 4) (mfspr 5 937)) nil)))
  (show-gprs cpu 5))

(format t "segment registers~%")
(let ((cpu (run-oea '((lis 3 #x1234) (mtsr 5 3) (mfsr 4 5)
                      (lis 6 #xA000) (lis 7 #x8000) (mtsrin 6 7) (mfsrin 8 7) (mfsr 9 8)) nil)))
  (show-gprs cpu 4 8 9))

(format t "mcrxr~%")
(let ((cpu (run-oea '((lis 3 #xE000) (mtxer 3) (mcrxr 3) (mfcr 4) (mfxer 5)) nil)))
  (show-gprs cpu 4 5))

(format t "the time base: mttbl and mttbu move it, mftb reads it~%")
(let ((cpu (run-oea '((li 3 0) (mtspr 284 3) (lis 4 #x0123) (mtspr 285 4) (li 5 #x100) (mtspr 284 5)
                      (mftb 6 268) (mftb 7 269) (mftb 8 268)) nil)))
  (show-gprs cpu 6 7 8))

(format t "the decrementer counts down from the value written~%")
(let ((cpu (run-oea '((li 3 100) (mtspr 22 3) (mfspr 4 22) (mfspr 5 22) (li 6 1) (mtspr 22 6)
                      (mfspr 7 22) (mfspr 8 22) (mfspr 9 22)) nil)))
  (show-gprs cpu 4 5 7 8 9))

(format t "BAT translation~%")
(let ((cpu (make-ppu)))
  ;; DBAT0: #x80000000 -> 0, 256 MiB, Vs and Vp; DBAT1: #xC0000000 -> 0, supervisor only;
  ;; IBAT0 as DBAT0; DBAT2: 128 KiB at #xE0000000 -> #x10000000
  (setf (aref (ppu-spr cpu) 536) #x80001FFF (aref (ppu-spr cpu) 537) #x00000002
        (aref (ppu-spr cpu) 538) #xC0001FFE (aref (ppu-spr cpu) 539) #x0000002A
        (aref (ppu-spr cpu) 528) #x80001FFF (aref (ppu-spr cpu) 529) #x00000002
        (aref (ppu-spr cpu) 540) #xE0000002 (aref (ppu-spr cpu) 541) #x10000002)
  (setf (ppu-msr cpu) 0)
  (format t " real mode: ~X~%" (ppc-translate cpu #x80001234 0))
  (setf (ppu-msr cpu) #x30)
  (format t " supervisor: ~X ~X ~X ~X, a miss: ~X, fetch: ~X ~X~%"
          (ppc-translate cpu #x80001234 0) (ppc-translate cpu #xCC003000 0) (ppc-translate cpu #xE0001F00 0)
          (ppc-translate cpu #x8FFFFFFC 0) (ppc-translate cpu #x90000000 0) (ppc-translate cpu #x80003100 1)
          (ppc-translate cpu #xC0000000 1))
  (setf (ppu-msr cpu) #x4030)
  (format t " user: ~X, Vp clear: ~X~%" (ppc-translate cpu #x80001234 0) (ppc-translate cpu #xC0001234 0)))

(format t "dcbz clears the 750's 32-byte line~%")
(let ((cpu (run-oea '((lis 3 2) (li 4 -1) (li 5 0)
                      loop (stwx 4 3 5) (addi 5 5 4) (cmpwi 5 64) (blt loop)
                      (addi 6 3 40) (dcbz 0 6)
                      (lwz 7 28 3) (lwz 8 32 3) (lwz 9 60 3) (lwz 10 0 3)) nil)))
  (show-gprs cpu 7 8 9 10))

(format t "the 750's instructions~%")
(let ((names (mapcar #'insn-name (isa-insn-list 'ppu))))
  (dolist (i '(mfmsr mtmsr rfi mfsr mtsr mfsrin mtsrin tlbie tlbsync dcbi mcrxr hletrap))
    (format t " ~(~A~) ~A" i (if (member i names) "defined" "absent"))))
(terpri)
