;;;; semgpu.lisp - RDNA's integer VALU semantics against the GPU (rdna_sem_gpu).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Every 32-bit integer VALU opcode of the semantics (src/isa/rdna/sem.lisp:
;;;; gen/sem-rdna2.lisp, read from the RDNA 2 guide's pseudo-code, and the
;;;; hand-written remainder) whose body reads only its sources and VCC and
;;;; writes only D: one kernel runs them all on the device (its dwords by
;;;; src/isa/rdna/encode.lisp, each opcode in its VOP3 form, in a code object
;;;; by src/isa/rdna/elf.lisp for the agent's processor; tests/isel/hsarun.c
;;;; runs it through ROCm), and each result is compared, bit for bit, with the
;;;; body evaluated here on the same inputs. A compare's D is its lane's bit
;;;; of the destination mask, read back by v_cndmask_b32 as 0 or 1.
;;;;
;;;; Invocation g's words: S0, S1, S2 in words 0-2 (edge values, small ones
;;;; and random ones, as a shift count or a field reads them), VCC's bit in word
;;;; 3; opcode k's result in word 128 + k. The opcodes, in the order of their
;;;; words, are printed with the count.

(in-package :isa.rdna)

(defvar *sg-dir* (symbol-value (find-symbol "*ROCMGPU-DIR*" :cl-user)))
(defconstant +sg-n+ 1024)
(defvar *sg-seed* 20261207)

(defun sg-rnd (bits)
  "BITS random bits from the high 15 of each step of the generator (its low bits repeat with short periods)"
  (let ((r 0))
    (loop repeat (ceiling bits 15)
          do (setq *sg-seed* (mod (+ (* *sg-seed* 1103515245) 12345) 2147483648)
                   r (logior (ash r 15) (ash *sg-seed* -16))))
    (ldb (byte bits 0) r)))

(defparameter *sg-edges*
  '(0 1 2 3 7 8 15 16 23 24 31 32 33 63 #x7F #x80 #xFF #xFFFF #x8000 #x7FFFFF #x800000 #xFFFFFF #x1000000
    #x7FFFFFFF #x80000000 #x80000001 #xFFFFFFFE #xFFFFFFFF))

(defun sg-value ()
  "an operand: an edge value, a small one or a random one"
  (case (sg-rnd 2)
    (0 (nth (mod (sg-rnd 8) (length *sg-edges*)) *sg-edges*))
    (1 (sg-rnd 6))
    (t (sg-rnd 32))))

(defun sg-select ()
  "-> ((name nsrc compare-p value-form) ...): the opcodes this test runs (header), RDNA-INT-VALU's"
  (let ((out nil))
    (dolist (s (rdna-sem-list))
      (multiple-value-bind (value n cmp) (rdna-int-valu s)
        (when value
          (push (list (string-downcase (string (rdnas-name s))) n cmp value) out))))
    (nreverse out)))

(defun sg-eval (value s0 s1 s2 vcc)
  (eval (sublis (list (cons '(rdna-s 0) s0) (cons '(rdna-s 1) s1) (cons '(rdna-s 2) s2) (cons '(rdna-vcc) vcc))
                value :test #'equal)))

(defun sg-kernel (ops)
  "the kernel's dwords (tests/isa/rdna/hsasmoke.lisp's harness ABI): the inputs into v1-v4, VCC from word 3,
   opcode k's result into word 128 + k"
  (let ((out nil))
    (macrolet ((e (enc &rest args)
                 `(multiple-value-bind (w n) (,enc ,@args) (dotimes (i n) (push (ldb (byte 32 (* 32 i)) w) out)))))
      (e rdna-encode 's_load_dwordx2 :sdata 4 :sbase 0 :offset 0 :soffset +src-null+)
      (e rdna-encode 's_lshl_b32 :sdst 10 :ssrc0 2 :ssrc1 (rdna-inline-operand 6))
      (e rdna-encode 'v_add_nc_u32 :vdst 1 :src0 10 :vsrc1 0)
      (e rdna-encode 'v_lshlrev_b32 :vdst 0 :src0 (rdna-inline-operand 10) :vsrc1 1)
      (e rdna-encode 's_waitcnt :simm16 0)
      (dotimes (i 4) (e rdna-encode 'global_load_dword :vdst (1+ i) :addr 0 :saddr 4 :offset (* 4 i)))
      (e rdna-encode 's_waitcnt :simm16 0)
      (e rdna-encode 'v_cmp_ne_u32 :src0 (rdna-inline-operand 0) :vsrc1 4)          ; VCC = word 3 /= 0
      (loop for op in ops for k from 0
            do (destructuring-bind (name n cmp value) op
                 (declare (ignore value))
                 (cond (cmp                                                         ; the mask in s20, read back as 0 or 1
                        (e rdna-encode-vop3 name :vdst 20 :src0 (rdna-vgpr-operand 1) :src1 (rdna-vgpr-operand 2))
                        (e rdna-encode-vop3 'v_cndmask_b32 :vdst 5 :src0 (rdna-inline-operand 0)
                           :src1 (rdna-inline-operand 1) :src2 20))
                       ((string= name "v_cndmask_b32")                              ; its one-dword form reads VCC
                        (e rdna-encode 'v_cndmask_b32 :vdst 5 :src0 (rdna-vgpr-operand 1) :vsrc1 2))
                       (t (e apply #'rdna-encode-vop3 name :vdst 5
                             (loop for i from 1 to n for key in '(:src0 :src1 :src2)
                                   append (list key (rdna-vgpr-operand i))))))
                 (e rdna-encode 'global_store_dword :addr 0 :data 5 :saddr 4 :offset (+ 512 (* 4 k)))))
      (e rdna-encode 's_endpgm))
    (reverse out)))

(defun sg-write (name ext words)
  (with-open-file (f (format nil "~A/~A.~A" *sg-dir* name ext) :direction :output
                                                               :element-type '(unsigned-byte 8) :if-exists :supersede)
    (map nil (lambda (w) (dotimes (b 4) (write-byte (ldb (byte 8 (* 8 b)) w) f))) words)))

(let ((ops (sg-select)) (in nil) (want nil))
  (when (> (length ops) 128) (error "~D opcodes: more than the 128 result words" (length ops)))
  (dotimes (g +sg-n+)
    (let ((s0 (sg-value)) (s1 (sg-value)) (s2 (sg-value)) (vcc (sg-rnd 1)))
      (let ((words (append (list s0 s1 s2 vcc) (make-list 124 :initial-element 0))))
        (push words in)
        (push (append words
                      (loop for op in ops collect (sg-eval (fourth op) s0 s1 s2 vcc))
                      (make-list (- 128 (length ops)) :initial-element 0))
              want))))
  (sg-write "semgpu" "in" (loop for w in (reverse in) append w append (make-list 128 :initial-element 0)))
  (sg-write "semgpu" "want" (apply #'append (reverse want)))
  (with-open-file (f (format nil "~A/semgpu.co" *sg-dir*) :direction :output :element-type '(unsigned-byte 8)
                                                         :if-exists :supersede)
    (dolist (b (rdna-code-object (sg-kernel ops) :processor (symbol-value (find-symbol "*ROCMGPU-ISA*" :cl-user))
                                 :vgprs 6 :sgprs 21))
      (write-byte b f)))
  (with-open-file (f (format nil "~A/cases" *sg-dir*) :direction :output :if-exists :supersede)
    (format f "semgpu ~D FFFFFFFF -1 0~%" +sg-n+))
  (format t "~D opcodes on ~D invocations:~{ ~A~}~%" (length ops) +sg-n+ (mapcar #'first ops)))
