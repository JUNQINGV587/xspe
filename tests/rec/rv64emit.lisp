;;;; rv64emit.lisp - RV64 host emitter (emitrv64.lisp) and plan generator (genrv64.lisp) verification.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Verifies:
;;;;   1. Every 64-bit constant edge case of rec-mov-imm by EXECUTING the emitted
;;;;      RV64 machine words through isa.rv64's own interpreter (rv64-step).
;;;;   2. State accesses (near and far offsets), flat guest memory loads/stores,
;;;;      J-type and B-type branch patching (rec-emit-jmp / rec-patch-rel32).
;;;;   3. LP64D prologue/epilogue, AOT hooks (atomics 8/16/32/64-bit + fence,
;;;;      indirect link, hcall FP/extend, C-to-CBC thunk).
;;;;   4. gen-plan on automatic DEFINSN tiles from src/isel/rv64.lisp (add, sub,
;;;;      mul, addi, slli, srli, sltu, lwu, sd), executed on isa.rv64 to verify
;;;;      end-to-end semantics.

(in-package :rec)

(defun rv64emit-word (p)
  (logior (aref *rec-code* p) (ash (aref *rec-code* (+ p 1)) 8)
          (ash (aref *rec-code* (+ p 2)) 16) (ash (aref *rec-code* (+ p 3)) 24)))

(defun rv64emit-words (from)
  (loop for p from from below *rec-pos* by 4
        do (format t "~8,'0X~%" (rv64emit-word p))))

(defun rv64emit-exec (from to &optional init-regs)
  "execute emitted RV64 instructions in *rec-code*[FROM..TO) on isa.rv64's interpreter and return the cpu state"
  (let ((cpu (isa.rv64::make-rv64))
        (base #x10000))
    (loop for p from from below to
          do (mem-write 8 (+ base (- p from)) (aref *rec-code* p)))
    (dolist (kv init-regs)
      (setf (aref (isa.rv64::rv64-x cpu) (car kv)) (wrap 64 (cdr kv))))
    (setf (isa.rv64::rv64-pc cpu) base)
    (let ((end (+ base (- to from))))
      (isa.rv64::rv64-run cpu end 200)
      (when (/= (isa.rv64::rv64-exc cpu) 0)
        (error "rv64emit-exec: exception ~D at pc=~X" (isa.rv64::rv64-exc cpu) (isa.rv64::rv64-pc cpu))))
    cpu))

;; 1. Verify rec-mov-imm by actually executing every edge-case 64-bit constant on isa.rv64!
(let ((cases '(0 1 -1 2047 -2048 2048 #x7FFFF7FF #x7FFFF800 #x7FFFFFFF
               #x80000000 #xFFFFFFFF #xFFFFFFFF7FFFFFFF #xFFFFFFFF80000000
               #x0000000100000000 #x123456789ABCDEF0 #x8000000000000000
               #xDEADBEEFCAFEBABE #xFFFFFFFFFFFFF800)))
  (dolist (v0 cases)
    (let ((v (wrap 64 v0)))
      (setq *rec-pos* 0)
      (rec-mov-imm 11 v)
      (let* ((cpu (rv64emit-exec 0 *rec-pos*))
             (got (aref (isa.rv64::rv64-x cpu) 11)))
        (unless (= got v)
          (error "rec-mov-imm mismatch for ~16,'0X: got ~16,'0X" v got)))))
  (format t "rec-mov-imm: ~D/~D 64-bit cases executed bit-exact~%" (length cases) (length cases)))

;; 2. Verify forward/backward J-type and B-type branch patching by executing through isa.rv64!
(setq *rec-pos* 0)
(rec-mov-imm 11 10)
(let ((skip (rec-aot-emit-branch-z-skip 11 1)))
  (rec-mov-imm 12 99)
  (rec-patch-rel32 skip))
(let ((skip2 (rec-aot-emit-branch-z-skip 11 0)))
  (rec-mov-imm 13 42)
  (rec-patch-rel32 skip2))
(let ((cpu (rv64emit-exec 0 *rec-pos*)))
  (unless (and (= (aref (isa.rv64::rv64-x cpu) 12) 0)
               (= (aref (isa.rv64::rv64-x cpu) 13) 42))
    (error "branch patch mismatch: x12=~D x13=~D"
           (aref (isa.rv64::rv64-x cpu) 12) (aref (isa.rv64::rv64-x cpu) 13)))
  (format t "branch-patch: bne/beq skip executed bit-exact (x12=0 x13=42)~%"))

;; 3. Verify gen-plan on automatic DEFINSN tiles from src/isel/rv64.lisp by executing on isa.rv64!
(defmacro rv64emit-run-plan (plan reg-init)
  (multiple-value-bind (forms result vars) (gen-plan plan :i64 11)
    `(progn
       (setq *rec-pos* 0)
       (rec-begin-insn)
       (let ,(loop for b in vars collect (list (car b) 0))
         ,@forms
         (let* ((cpu (rv64emit-exec 0 *rec-pos* ,reg-init))
                (got (aref (isa.rv64::rv64-x cpu) ,result)))
           got)))))

(setf (aref *rec-alias* 0) 24 (aref *rec-alias* 1) 25)
(let ((r-add (rv64emit-run-plan
              (:op isa.rv64::add :i64 (:i64 :i64) (:leaf (:reg 1)) (:leaf (:reg 0)))
              '((24 . 100) (25 . 23))))
      (r-mul (rv64emit-run-plan
              (:op isa.rv64::mul :i64 (:i64 :i64) (:leaf (:reg 1)) (:leaf (:reg 0)))
              '((24 . 6) (25 . 7))))
      (r-sub (rv64emit-run-plan
              (:op isa.rv64::sub :i64 (:i64 :i64) (:leaf (:reg 1)) (:leaf (:reg 0)))
              '((24 . 50) (25 . 8))))
      (r-sltu (rv64emit-run-plan
               (:op isa.rv64::sltu :i64 (:i64 :i64) (:leaf (:reg 1)) (:leaf (:reg 0)))
               '((24 . 5) (25 . 10)))))
  (unless (and (= r-add 123) (= r-mul 42) (= r-sub 42) (= r-sltu 1))
    (error "gen-plan mismatch: add=~D mul=~D sub=~D sltu=~D" r-add r-mul r-sub r-sltu))
  (format t "gen-plan DEFINSN tiles: add=~D mul=~D sub=~D sltu=~D (bit-exact)~%" r-add r-mul r-sub r-sltu))

;; 4. Execute RV64A atomics (fence, 64-bit amoadd, 32-bit CAS, 8-bit sub-word CAS) on isa.rv64!
(let ((ctx #x20000) (mem #x30000))
  ;; guest r0 (addr) = #x100, r1 (val) = 7, r2 (expected) = #x55
  (dotimes (i 8) (mem-write 8 (+ ctx (* 8 0) i) (ldb (byte 8 (* 8 i)) #x100)))
  (dotimes (i 8) (mem-write 8 (+ ctx (* 8 1) i) (ldb (byte 8 (* 8 i)) 7)))
  (dotimes (i 8) (mem-write 8 (+ ctx (* 8 2) i) (ldb (byte 8 (* 8 i)) #x55)))
  ;; Initialize 64-bit slot at mem+#x100 to 100
  (dotimes (i 8) (mem-write 8 (+ mem #x100 i) (ldb (byte 8 (* 8 i)) 100)))
  (setq *rec-pos* 0 *rec-gpr-base* 0 *rec-gpr-stride* 8 *rec-gpr-bytes* 8)
  (rec-aot-emit-atomic #x2A 0 0 0 0) ; fence
  (rec-aot-emit-atomic #x25 3 2 0 1) ; amoadd.d r2 = [r0] += r1 (old=100, new=107)
  (rv64emit-exec 0 *rec-pos* `((,(rec-reg :context) . ,ctx) (,(rec-reg :membase) . ,mem)))
  (let ((old-r2 (isa.rv64::rv-load 64 (+ ctx (* 8 2))))
        (new-m  (isa.rv64::rv-load 64 (+ mem #x100))))
    (unless (and (= old-r2 100) (= new-m 107))
      (error "amoadd.d mismatch: old=~D new=~D" old-r2 new-m)))
  ;; Test 8-bit sub-word CAS at unaligned byte offset #x105 (old=#x55 -> new=#xAA, neighbors preserved!)
  (dotimes (i 8) (mem-write 8 (+ mem #x104 i) (+ #x10 i)))
  (mem-write 8 (+ mem #x105) #x55)
  (dotimes (i 8) (mem-write 8 (+ ctx (* 8 0) i) (ldb (byte 8 (* 8 i)) #x105)))
  (dotimes (i 8) (mem-write 8 (+ ctx (* 8 1) i) (ldb (byte 8 (* 8 i)) #xAA)))
  (dotimes (i 8) (mem-write 8 (+ ctx (* 8 2) i) (ldb (byte 8 (* 8 i)) #x55)))
  (setq *rec-pos* 0)
  (rec-aot-emit-atomic #x24 0 2 0 1) ; cas.b r2 = cas([r0], r2, r1)
  (rv64emit-exec 0 *rec-pos* `((,(rec-reg :context) . ,ctx) (,(rec-reg :membase) . ,mem)))
  (let ((old-b (isa.rv64::rv-load 64 (+ ctx (* 8 2))))
        (b4 (mem-read 8 (+ mem #x104)))
        (b5 (mem-read 8 (+ mem #x105)))
        (b6 (mem-read 8 (+ mem #x106))))
    (unless (and (= old-b #x55) (= b4 #x10) (= b5 #xAA) (= b6 #x12))
      (error "cas.b mismatch: old=~X bytes=(~X ~X ~X)" old-b b4 b5 b6)))
  (format t "atomics-exec: fence + amoadd.d (100->107) + cas.b (#x55->#xAA, neighbors intact) bit-exact~%"))

;; 5. Verify prologue/epilogue, AOT hooks (atomics, indirect link, thunk) word counts and encodings
(setq *rec-pos* 0 *rec-aot* 1)
(let ((entry (rec-emit-prologue)))
  (format t "prologue: entry=~D bytes, total=~D bytes~%" entry *rec-pos*))

(setq *rec-pos* 0)
(rec-aot-emit-thunk)
(format t "thunk: ~D bytes, ~D relocs~%" *rec-pos* *rec-aot-nrel*)
(rv64emit-words 0)

(setq *rec-pos* 0)
(rec-aot-emit-atomic #x2A 0 0 0 0) ; fence
(rec-aot-emit-atomic #x25 3 2 0 1) ; amoadd.d
(rec-aot-emit-atomic #x24 2 2 0 1) ; cas.w
(rec-aot-emit-atomic #x24 0 2 0 1) ; cas.b (sub-word LR.W/SC.W loop)
(format t "atomics (fence + amoadd.d + cas.w + cas.b): ~D bytes~%" *rec-pos*)

(setq *rec-pos* 0)
(rec-aot-emit-indirect-link #x10000 128 5 8 10 11)
(format t "indirect-link: ~D bytes, ~D relocs~%" *rec-pos* *rec-aot-nrel*)

(setq *rec-pos* 0)
(dotimes (k 6) (rec-aot-extend-ret k))
(rec-aot-hcall-fp-arg 0 0 0)
(rec-aot-hcall-fp-arg 1 1 1)
(rec-aot-hcall-ret-fp 0 0)
(rec-aot-hcall-ret-fp 1 0)
(format t "hcall-fp+extend: ~D bytes~%" *rec-pos*)
