;; boot a real disc in the compiled program (disc.cmake) and run it as
;; tests/loader/disc.lisp does with ldr-run (HLE thunks and system calls
;; dispatched by the loop, stopping at what is missing), the other
;; instructions interpreted ("interp") or in recompiled blocks ("rec").
;; Arguments: the image, the mode, and the level to go on at: 0 stops at the
;; first HLE function without a body, 1 goes past those (stubs), 2 also past
;; unknown imports and system calls. disc.cmake runs both modes and
;; requires the same end.
(in-package :lps3.loader)

(declaim (type ppu *cpu*))
(defvar *cpu* (make-ppu))

(defun arg-char (i)
  "the first character of command-line argument I (after the image), or 0"
  (declare (type u32 i))
  (if (> (host-arg i #xFFFFF000 1) 0) (mem-read 8 #xFFFFF000) 0))

(defun go-on-p (stop level)
  (declare (type u8 stop level))
  (or (and (>= level 1) (or (= stop run-hle-todo) (= stop run-syscall-todo)))
      (and (>= level 2) (or (= stop run-hle-unknown) (= stop run-syscall-unknown)))))

(defun run-disc (cpu max rec level)
  "ldr-run's loop, the ordinary instructions by the interpreter or (REC) in
   blocks; going on past what LEVEL allows"
  (declare (type ppu cpu) (type u64 max) (type u8 level))
  (setq *run-stop* run-max-steps *run-steps* 0)
  (loop
    (when (>= *run-steps* max) (return))
    (let* ((pc (ppu-pc cpu)) (insn (mem-read 32 pc)) (k (hle-trap-index insn)) (stop 0))
      (declare (type u8 stop))
      (setq *run-insn* insn)
      (cond
        ((>= k 0)
         (setf (ppu-npc cpu) (wrap 64 (+ pc 4)))
         (let ((r (hle-call-index cpu k)))
           (setf (ppu-pc cpu) (ppu-npc cpu))
           (setq *run-steps* (+ *run-steps* 1))
           (cond ((= r 1) (setq stop run-hle-todo))
                 ((= r 2) (setq stop run-hle-unknown)))))
        ((= (logand insn #xFC000002) #x44000002)
         (setf (ppu-npc cpu) (wrap 64 (+ pc 4)))
         (let ((r (lv2-syscall cpu)))
           (setf (ppu-pc cpu) (ppu-npc cpu))
           (setq *run-steps* (+ *run-steps* 1))
           (cond ((= r 1) (setq stop run-syscall-todo))
                 ((= r 2) (setq stop run-syscall-unknown)))))
        (rec
         (setq *run-steps* (+ *run-steps* (lps3.rec:rec-run-one cpu #xFFFFFFFFFFFFFFFF
                                                              (min #xFFFFFFFF (- max *run-steps*)))))
         (when (/= (ppu-exc cpu) 0) (setq stop run-exception)))
        (t
         (ppu-step cpu)
         (setq *run-steps* (+ *run-steps* 1))
         (when (/= (ppu-exc cpu) 0) (setq stop run-exception))))
      (when (and (/= stop 0) (not (go-on-p stop level)))
        (setq *run-stop* stop)
        (return)))
    (when (/= *hle-stop* 0) (setq *run-stop* run-exit) (return)))
  *run-steps*)

(defun mix (h x)
  (declare (type u64 h x))
  (wrap 64 (+ (* h 31) (logxor x (ash h -17)))))

(defun state-hash (cpu)
  (declare (type ppu cpu))
  (let ((h 0))
    (declare (type u64 h))
    (dotimes (i 32)
      (setq h (mix h (aref (ppu-gpr cpu) i)))
      (setq h (mix h (aref (ppu-fpr cpu) i))))
    (setq h (mix h (ppu-cr cpu)))
    (setq h (mix h (ppu-xer cpu)))
    (setq h (mix h (ppu-ctr cpu)))
    (mix h (ppu-lr cpu))))

(define-entry main "lps3_main" ()
  (let* ((rec (= (arg-char 1) 114))         ; "rec"
         (level (let ((c (arg-char 2))) (if (and (>= c 48) (<= c 50)) (- c 48) 0)))   ; "0" .. "2"
         (r (ldr-boot-arg *cpu* 0)))
    (host-write-string "boot ") (host-write-dec r) (host-newline)
    (when (= r 0)
      (let* ((t0 (lps3.ppu::host-timebase))
             (n (run-disc *cpu* (if (= level 0) 10000000 400000000) rec level))
             (t1 (lps3.ppu::host-timebase)))
        (host-write-string "ran ") (host-write-udec n)
        (host-write-string " instructions, stop ") (host-write-dec *run-stop*)
        (host-write-string " at pc ") (host-write-hex (ppu-pc *cpu*) 8)
        (host-write-string " lr ") (host-write-hex (ppu-lr *cpu*) 8)
        (host-write-string " state ") (host-write-hex (state-hash *cpu*) 16)
        (host-newline)
        (host-write-string "time ") (host-write-udec (floor (* (- t1 t0) 1000) 79800000))
        (host-write-string " ms") (host-newline)
        (when rec
          (host-write-string "blocks ") (host-write-udec lps3.rec:*rec-blocks*)
          (host-write-string ", run ") (host-write-udec lps3.rec:*rec-entered*)
          (host-write-string "; instructions native ") (host-write-udec lps3.rec:*rec-native*)
          (host-write-string ", interpreted ") (host-write-udec lps3.rec:*rec-fallback*)
          (host-newline))))))
