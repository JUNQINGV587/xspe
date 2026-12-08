;; lowering an ISA: decision-tree executor, semantics, compile-time program

(in-package :core)

(defstruct (toy (:conc-name toy-))
  (regs (make-array 4 :element-type '(unsigned-byte 16) :initial-element 0)
   :type (simple-array (unsigned-byte 16) (4)))
  (pc 0 :type (unsigned-byte 16))
  (bad 0 :type (unsigned-byte 16)))

;; not REG: core has it, the register files' accessor (src/core/regs.lisp)
(defmacro toy-reg (n) `(aref (toy-regs cpu) ,n))

(defisa toy :width 16 :endian :big :state toy)
(definsn toy li  "0001 rd:2 imm:10" (setf (toy-reg rd) imm))
(definsn toy add "0010 rd:2 ra:2 rb:2 ......" (setf (toy-reg rd) (wrap 16 (+ (toy-reg ra) (toy-reg rb)))))
(definsn toy sub "0010 rd:2 ra:2 rb:2 000001" (setf (toy-reg rd) (wrap 16 (- (toy-reg ra) (toy-reg rb)))))
(definsn toy neg "0011 rd:2 ra:2 00000000" (setf (toy-reg rd) (wrap 16 (- (toy-reg ra)))))
(definsn toy rol "0011 rd:2 ra:2 01 sh:6" (setf (toy-reg rd) (rotl 16 (toy-reg ra) sh)))
(definsn toy sx8 "0011 rd:2 ra:2 10000000" (setf (toy-reg rd) (wrap 16 (sext 8 (toy-reg ra)))))
(definsn toy bsw "0011 rd:2 ra:2 10000001" (setf (toy-reg rd) (bswap 16 (toy-reg ra))))
(definsn toy bnz "0100 ra:2 off:10" (unless (= (toy-reg ra) 0) (setf (toy-pc cpu) (wrap 16 (- (toy-pc cpu) (1+ off))))))

(defun toy-illegal (cpu insn)
  (declare (type toy cpu) (type (unsigned-byte 16) insn))
  (incf (toy-bad cpu))
  insn)
(define-executor toy-execute toy :illegal toy-illegal)
(define-decoder toy-decode toy)

(defparameter *prog*
  (make-array 11 :element-type '(unsigned-byte 16)
              :initial-contents
              (list (isa-encode 'toy 'li :rd 1 :imm 300)
                    (isa-encode 'toy 'li :rd 2 :imm 1000)
                    (isa-encode 'toy 'sub :rd 3 :ra 1 :rb 2)
                    (isa-encode 'toy 'add :rd 0 :ra 1 :rb 2)
                    (isa-encode 'toy 'rol :rd 1 :ra 3 :sh 4)
                    (isa-encode 'toy 'sx8 :rd 2 :ra 2)
                    (isa-encode 'toy 'bsw :rd 0 :ra 0)
                    (isa-encode 'toy 'neg :rd 3 :ra 3)
                    #xF000
                    (isa-encode 'toy 'li :rd 2 :imm 5)
                    (isa-encode 'toy 'li :rd 2 :imm 0))))
(declaim (type (simple-array (unsigned-byte 16) (11)) *prog*))
(defvar *cpu* (make-toy))
(declaim (type toy *cpu*))

(define-entry main "main" ()
  (let ((cpu *cpu*))
    (loop
      (let ((pc (toy-pc cpu)))
        (when (>= pc 11) (return))
        (let ((w (aref *prog* pc)))
          (host-write-hex w 4)
          (host-write-string " ")
          (host-write-dec (toy-decode w))
          (host-newline)
          (setf (toy-pc cpu) (1+ pc))
          (toy-execute cpu w))))
    (dotimes (i 4)
      (host-write-hex (aref (toy-regs cpu) i) 4)
      (host-write-string " "))
    (host-newline)
    (host-write-string "illegal ")
    (host-write-dec (toy-bad cpu))
    (host-newline)))

#-ctil (main)
