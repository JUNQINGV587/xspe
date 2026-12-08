;; The C bitcode's atomics (src/isa/cbc/atomic.lisp) on sample values: each instruction run once through
;; the executor at every width, the register it writes and the memory it leaves checked (the old value
;; zero-extended into rd, the low W bits stored); cas when it holds the expected value and when it does
;; not; the memory order each declares
(in-package :isa.cbc)

(defvar *fails* 0)
(defconstant +at+ #x2000)

(defun run1 (cpu name &rest fields)
  "run instruction NAME with FIELDS (a plist) on CPU at pc #x1000"
  (setf (cbc-pc cpu) #x1000 (cbc-npc cpu) #x1008 (cbc-exc cpu) 0)
  (cbc-execute cpu (apply #'isa-encode 'cbc name fields))
  cpu)

(defun want (what got expected)
  (format t "~34A ~16,'0X~:[  WRONG, want ~16,'0X~;~]~%" what got (= got expected) expected)
  (unless (= got expected) (incf *fails*)))

(defun wname (base w) (intern (format nil "~A~D" base w) :isa.cbc))

(let ((cpu (make-cbc)))
  (flet ((r (n) (aref (cbc-r cpu) n))
         (setr (n v) (setf (aref (cbc-r cpu) n) v))
         (m () (cbc-load 64 +at+))
         (setm (v) (cbc-store 64 +at+ v)))
    (dolist (w '(8 16 32 64))
      (let ((mask (1- (ash 1 w))) (old #xF0E1D2C3B4A59687) (v #x0123456789ABCDEF))
        (flet ((low (x) (logand x mask))
               (merged (x) (logior (logand old (lognot mask) #xFFFFFFFFFFFFFFFF) (logand x mask))))
          (setr 1 +at+) (setr 2 v)
          (setm old) (run1 cpu (wname "LDA" w) :rd 3 :ra 1)
          (want (format nil "lda~D" w) (r 3) (low old))
          (setm old) (run1 cpu (wname "STL" w) :ra 1 :rb 2)
          (want (format nil "stl~D memory" w) (m) (merged v))
          ;; cas: equal stores, unequal leaves the memory; rd the old bits either way
          (setm old) (setr 3 (low old)) (run1 cpu (wname "CAS" w) :rd 3 :ra 1 :rb 2)
          (want (format nil "cas~D equal: rd" w) (r 3) (low old))
          (want (format nil "cas~D equal: memory" w) (m) (merged v))
          (setm old) (setr 3 (low (1+ old))) (run1 cpu (wname "CAS" w) :rd 3 :ra 1 :rb 2)
          (want (format nil "cas~D unequal: rd" w) (r 3) (low old))
          (want (format nil "cas~D unequal: memory" w) (m) old)
          (dolist (op '(("AMOADD" . +) ("AMOAND" . logand) ("AMOOR" . logior) ("AMOXOR" . logxor)
                        ("AMOXCHG" . nil)))
            (setm old) (setr 3 0) (run1 cpu (wname (car op) w) :rd 3 :ra 1 :rb 2)
            (want (format nil "~(~A~)~D: rd" (car op) w) (r 3) (low old))
            (want (format nil "~(~A~)~D: memory" (car op) w) (m)
                  (merged (if (cdr op) (funcall (cdr op) (low old) (low v)) v)))))))
    (run1 cpu 'fence) (want "fence: no exception" (cbc-exc cpu) 0)
    (format t "orders: ~{~(~A~) ~A~^, ~}~%" (loop for (n . o) in +cbc-orders+ append (list n o)))
    (format t "~D failed~%" *fails*)))
