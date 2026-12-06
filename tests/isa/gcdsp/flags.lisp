;; The GameCube DSP's flags against the manual's table: each opcode run on sampled states (its fields,
;; second word, registers and sr drawn by a fixed generator, its extended opcode 'NOP), and each of
;; the table's columns (OS LZ TB S32 S AZ O C) seen kept, cleared, set or varying. "-" wants kept,
;; "0" cleared, "1" set, "X" written (not kept). The semantics follow Dolphin's computation where
;; the manual's table says otherwise (src/isa/gcdsp/README.md, "The manual's flags and Dolphin's"):
;; those cells are listed below, and the test wants exactly them.
(in-package :isa.gcdsp)

(defvar *seed* 12345)
(defun rnd (bits)
  (setq *seed* (ldb (byte 48 0) (+ (* *seed* 25214903917) 11)))
  (ldb (byte bits 0) (ash *seed* -16)))

(defparameter *columns* '((os 7) (lz 6) (tb 5) (s32 4) (s 3) (az 2) (o 1) (c 0)))

;; the opcodes that write sr as a whole or by bit number, which the table does not count: RTI and
;; RTIcc restore it, SBSET and SBCLR set and clear bit I + 6 (LZ and OS among them)
(defparameter *sr-writers* '(rti rticc sbset sbclr))

;; the cells where the semantics (Dolphin's) and the manual's table differ: (opcode column table).
;; MOV and TSTPROD: the table clears S32, Dolphin computes it from the value; ORC: the table writes no
;; flag, Dolphin writes them as ANDC and XORC do
(defparameter *expected-differences*
  '((mov s32 #\0) (orc tb #\-) (orc s32 #\-) (orc s #\-) (orc az #\-) (orc o #\-) (orc c #\-)
    (tstprod s32 #\0)))

(defun sample (cpu e)
  "run opcode entry E once on a drawn state; -> (sr-before . sr-after), or nil when it refused"
  (let* ((i (core::find-insn 'gcdsp (first e))) (w (core::insn-match i)) (dest nil))
    (dolist (f (core::insn-fields i))
      (unless (string= (symbol-name (first f)) "EXT")
        (let ((v (rnd (third f))))
          (when (and (string= (symbol-name (first f)) "D") (= (third f) 5)) (setq dest v))
          (setq w (dpb v (byte (third f) (second f)) w)))))
    (dotimes (k 2) (setf (aref (gcdsp-ac cpu) k) (rnd 40) (aref (gcdsp-ax cpu) k) (rnd 32)))
    (dotimes (k 4) (setf (aref (gcdsp-ar cpu) k) (rnd 12) (aref (gcdsp-ix cpu) k) (rnd 16)
                         (aref (gcdsp-wr cpu) k) #xFFFF (aref (gcdsp-st cpu) k) (rnd 16)
                         (aref (gcdsp-sn cpu) k) 2))
    (setf (gcdsp-prodl cpu) (rnd 16) (gcdsp-prodm1 cpu) (rnd 16) (gcdsp-prodh cpu) (rnd 8)
          (gcdsp-prodm2 cpu) (rnd 16) (gcdsp-sr cpu) (logand (rnd 16) (lognot #x100)) (gcdsp-cr cpu) 0
          (gcdsp-exc cpu) 0 (gcdsp-refused cpu) 0 (gcdsp-halt cpu) 0 (gcdsp-ints cpu) 0
          (aref (gcdsp-iram cpu) #x100) w (aref (gcdsp-iram cpu) #x101) (rnd 12) (gcdsp-pc cpu) #x100)
    ;; a word another opcode's narrower encoding takes (RETcc's cc #xB is ASRN), or a move into sr
    ;; (register 19): not this opcode's flags
    (if (or (/= (gcdsp-decode w) (core::insn-index i)) (eql dest 19))
        nil
        (let ((before (gcdsp-sr cpu)))
          (gcdsp-step cpu)
          (if (/= (gcdsp-exc cpu) 0) nil (cons before (gcdsp-sr cpu)))))))

(defun observe (e)
  "each column of opcode entry E: :kept, :zero, :one or :varies"
  (let ((cpu (make-gcdsp)) (runs nil))
    (dotimes (n 96) (let ((r (sample cpu e))) (when r (push r runs))))
    (if (null runs)
        :refused
        (mapcar (lambda (col)
                  (let* ((b (second col))
                         (kept (every (lambda (r) (= (ldb (byte 1 b) (car r)) (ldb (byte 1 b) (cdr r)))) runs))
                         (zero (every (lambda (r) (= (ldb (byte 1 b) (cdr r)) 0)) runs))
                         (one (every (lambda (r) (= (ldb (byte 1 b) (cdr r)) 1)) runs)))
                    (cond (zero :zero) (one :one) (kept :kept) (t :varies))))
                *columns*))))

(defun agrees (column cell seen)
  (case cell
    (#\- (eq seen :kept))
    (#\0 (eq seen :zero))
    (#\1 (eq seen :one))
    ;; OS is sticky: written means set with O, else kept
    (t (if (eq column 'os) (member seen '(:kept :varies)) (not (eq seen :kept))))))

(let ((found nil) (refused nil))
  (format t "opcodes that write sr themselves, not compared: ~{~(~A~)~^ ~}~%" *sr-writers*)
  (dolist (e (remove-if (lambda (e) (member (first e) *sr-writers*)) (gcdsp-encodings)))
    (let ((seen (observe e)))
      (if (eq seen :refused)
          (push (first e) refused)
          (loop for col in *columns* for cell across (sixth e) for s in seen
                unless (agrees (first col) cell s)
                  do (push (list (first e) (first col) cell s) found)))))
  (setq found (nreverse found))
  (format t "opcodes never run without a refusal: ~{~(~A~)~^ ~}~%" (reverse refused))
  (format t "~D cells where the semantics and the manual's table differ:~%" (length found))
  (dolist (f found) (format t "  ~(~A~) ~(~A~): table ~A, seen ~(~A~)~%" (first f) (second f) (third f) (fourth f)))
  (unless (equal (mapcar (lambda (f) (subseq f 0 3)) found) *expected-differences*)
    (error "the flags differ from the manual's table in other cells than README.md lists")))
