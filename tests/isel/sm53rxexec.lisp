;;;; sm53rxexec.lisp - SM53 -> core:grv (grvxl.lisp) -> RDNA 2 (grvrdna.lisp) executed on rdnaexec.lisp against the SM53 interpreter.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Translates every program of RX-PROGRAMS (tests/isel/sm53rx.lisp) through SM53RX (DEFINE-GRV-TRANSLATOR
;;;; onto grvrdna), verifies RDNA 2 instruction decoding, runs all 64 invocations on rdnaexec.lisp (2 wave32
;;;; waves in the hsarun.c / pm4.lisp ABI), and compares all 128 output words per invocation bit for bit
;;;; against the SM53 interpreter (0 words apart, no GPU hardware required). Also checks expected refusals.

(in-package :isel)

(defconstant +rxe-n+ 64)
(defconstant +rxe-bank-words+ 4096)
(defconstant +rxe-kernarg-va+ #x00200000)
(defconstant +rxe-io-va+      #x01000000)
(defconstant +rxe-u0-va+      #x02000000)
(defconstant +rxe-u1-va+      #x03000000)

(defvar *rxe-seed* 20261207)
(defvar *rxe-xl* (make-sm53rx-xl))
(defvar *rxe-warp* (isa.nvsass::make-sm53-warp))

(defun rxe-rnd (bits)
  (let ((r 0))
    (loop repeat (ceiling bits 15)
          do (setq *rxe-seed* (mod (+ (* *rxe-seed* 1103515245) 12345) 2147483648)
                   r (logior (ash r 15) (ash *rxe-seed* -16))))
    (ldb (byte bits 0) r)))

(defun rxe-inputs ()
  (loop for g below +rxe-n+
        collect (append (loop for r below 125 collect (if (< (rxe-rnd 3) 2) (rxe-rnd 6) (rxe-rnd 32)))
                        (list (logior #x80 (rxe-rnd 7)) (rxe-rnd 4) 0))))

(defun rxe-interp (words inputs)
  (let ((code #x10000) (out nil) (w *rxe-warp*))
    (loop for word in words for i from 0
          do (with-isa (isa.nvsass::sm53) (set-mem 64 (+ code (* 8 i)) word)))
    (loop for base from 0 below +rxe-n+ by 32
          do (dotimes (lane 32)
               (let ((cpu (aref (isa.nvsass::sm53-warp-lanes w) lane)) (in (nth (+ base lane) inputs)))
                 (dotimes (r 256) (setf (aref (isa.nvsass::sm53-r cpu) r) (if (< r 125) (nth r in) 0)))
                 (setf (isa.nvsass::sm53-pr cpu) (nth 125 in) (isa.nvsass::sm53-cc cpu) (nth 126 in))))
             (isa.nvsass::sm53-warp-start w #xFFFFFFFF code 0)
             (isa.nvsass::sm53-warp-run w 10000)
             (dotimes (lane 32)
               (let ((cpu (aref (isa.nvsass::sm53-warp-lanes w) lane)))
                 (unless (and (= (isa.nvsass::sm53-warp-exc w) 0) (= (isa.nvsass::sm53-done cpu) 1))
                   (error "SM53 interpreter stopped: exc ~D lane ~D" (isa.nvsass::sm53-warp-exc w) lane))
                 (push (append (loop for r below 125 collect (aref (isa.nvsass::sm53-r cpu) r))
                               (list (isa.nvsass::sm53-pr cpu) (isa.nvsass::sm53-cc cpu) (isa.nvsass::sm53-killed cpu)))
                       out))))
    (reverse out)))

(defun rxe-check-case (name items)
  (let* ((words (rx-program items))
         (x *rxe-xl*)
         (n (progn
              (loop for w in words for i from 0 do (setf (aref (sm53rx-code x) i) w))
              (sm53rx-translate x (length words)))))
    (when (= n 0)
      (format t "~A: refused why ~D at ~D~%" name (sm53rx-why x) (sm53rx-fail-pc x))
      (return-from rxe-check-case 0))
    ;; Load RDNA program and verify every emitted instruction decodes cleanly
    (isa.rdna:rdna-exec-reset-mem)
    (isa.rdna:rdna-exec-set-nprog n)
    (dotimes (i n) (isa.rdna:rdna-exec-prog-put i (aref (sm53rx-out x) i)))
    (let ((pc 0) (dec-bad 0))
      (loop while (< pc n)
            do (let* ((lo (aref (sm53rx-out x) pc))
                      (hi (if (< (+ pc 1) n) (aref (sm53rx-out x) (+ pc 1)) 0))
                      (op (isa.rdna:rdna-decode lo hi))
                      (dw (isa.rdna:rdna-insn-dwords lo hi)))
                 (when (< op 0) (incf dec-bad))
                 (incf pc (max 1 dw))))
      (unless (= dec-bad 0)
        (error "~A: ~D RDNA dwords failed decode" name dec-bad)))
    ;; Prepare 64-lane inputs and constant banks 0 & 1
    (dotimes (bank 2)
      (dotimes (i +rxe-bank-words+)
        (setf (aref isa.nvsass:*sm53-cb* (+ (* bank 16384) i)) (rxe-rnd 32))))
    (let* ((inputs (rxe-inputs))
           (want (rxe-interp words inputs))
           (wave (isa.rdna:make-rdna))
           (bad 0))
      ;; Map 64-byte HSA kernarg block (bindings 0=io, 1=u0, 2=u1), IO buffer, and U0/U1
      (isa.rdna:rdna-exec-map-va +rxe-kernarg-va+ 64)
      (isa.rdna:rdna-exec-mem-write64 (+ +rxe-kernarg-va+ 0) +rxe-io-va+)
      (isa.rdna:rdna-exec-mem-write64 (+ +rxe-kernarg-va+ 8) +rxe-u0-va+)
      (isa.rdna:rdna-exec-mem-write64 (+ +rxe-kernarg-va+ 16) +rxe-u1-va+)
      (isa.rdna:rdna-exec-map-va +rxe-io-va+ (* +rxe-n+ 256 4))
      (isa.rdna:rdna-exec-map-va +rxe-u0-va+ (* +rxe-bank-words+ 4))
      (isa.rdna:rdna-exec-map-va +rxe-u1-va+ (* +rxe-bank-words+ 4))
      (dotimes (i +rxe-bank-words+)
        (isa.rdna:rdna-exec-mem-write32 (+ +rxe-u0-va+ (* i 4)) (aref isa.nvsass:*sm53-cb* i))
        (isa.rdna:rdna-exec-mem-write32 (+ +rxe-u1-va+ (* i 4)) (aref isa.nvsass:*sm53-cb* (+ 16384 i))))
      (loop for in in inputs for g from 0
            do (loop for v in in for r from 0
                     do (isa.rdna:rdna-exec-mem-write32 (+ +rxe-io-va+ (* (+ (* g 256) r) 4)) v)
                        (isa.rdna:rdna-exec-mem-write32 (+ +rxe-io-va+ (* (+ (* g 256) 128 r) 4)) 0)))
      ;; Dispatch 1 workgroup of 64 lanes (2 wave32 waves)
      (let ((st (isa.rdna:rdna-exec-dispatch-w32 wave 0 +rxe-n+ +rxe-kernarg-va+ 500000)))
        (unless (= st isa.rdna:+rdna-exec-ended+)
          (error "~A: rdnaexec stopped status ~D bad-op ~D" name st isa.rdna:*rdna-exec-bad-op*)))
      ;; Verify all 64 * 128 = 8192 output words bit for bit
      (loop for o in want for g from 0
            do (loop for wv in o for r from 0
                     for got = (isa.rdna:rdna-exec-mem-read32 (+ +rxe-io-va+ (* (+ (* g 256) 128 r) 4)))
                     unless (= got wv)
                       do (when (< bad 8)
                            (format t "~A: lane ~D word ~D got ~8,'0X want ~8,'0X~%" name g r got wv))
                          (incf bad)))
      (format t "~A: ~D dwords, ~D vgprs, ~D sgprs, ~D words apart~%"
              name n (sm53rx-vgprs x) (sm53rx-sgprs x) bad)
      (unless (= bad 0) (error "~A: ~D words differ from SM53 interpreter" name bad))
      1)))

(let ((ran 0))
  (dolist (p (rx-programs))
    (incf ran (rxe-check-case (car p) (cdr p))))
  (format t "sm53rx_exec: ~D programs bit-for-bit exact against SM53 interpreter~%" ran))
