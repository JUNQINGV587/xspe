;; The C bitcode's floating point on sample values (src/isa/cbc/float.lisp): each
;; instruction run once through the executor, the bits checked against IEEE 754
;; binary32 and binary64 rounded to nearest, and against what the bitcode fixes
;; where C does not: the NaN a result is (the first NaN source quieted, else the
;; default NaN with its sign set) and a conversion to an integer (toward zero,
;; saturated, a NaN 0)
(in-package :isa.cbc)

(defvar *fails* 0)

(defun run1 (cpu name &rest fields)
  "run instruction NAME with FIELDS (a plist) on CPU at pc #x1000"
  (setf (cbc-pc cpu) #x1000 (cbc-npc cpu) #x1008 (cbc-exc cpu) 0)
  (cbc-execute cpu (apply #'isa-encode 'cbc name fields))
  cpu)

(defun want (what got expected)
  (format t "~34A ~16,'0X~:[  WRONG, want ~16,'0X~;~]~%" what got (= got expected) expected)
  (unless (= got expected) (incf *fails*)))

(let ((cpu (make-cbc)))
  (flet ((r (n) (aref (cbc-r cpu) n))
         (setr (n v) (setf (aref (cbc-r cpu) n) v)))
    (setr 1 #x3FF8000000000000)         ; 1.5
    (setr 2 #x4002000000000000)         ; 2.25
    (setr 3 #x3DCCCCCD)                 ; 0.1f
    (setr 4 #x3E4CCCCD)                 ; 0.2f
    (setr 5 #x7FF8000000000001)         ; a quiet NaN, payload 1
    (setr 6 #x7FF0000000000002)         ; a signaling NaN, payload 2
    (setr 7 #x7FF0000000000000)         ; +inf
    (setr 8 #xBFF0000000000000)         ; -1.0
    (setr 9 0)                          ; +0.0
    (setr 10 #x8000000000000000)        ; -0.0
    (setr 11 #xFFFFFFFF3F800000)        ; 1.0f under high bits that a binary32 ignores
    ;; arithmetic, rounded to nearest
    (run1 cpu 'fadd64 :rd 20 :ra 1 :rb 2) (want "fadd64 1.5 + 2.25" (r 20) #x400E000000000000)
    (run1 cpu 'fadd32 :rd 20 :ra 3 :rb 4) (want "fadd32 0.1f + 0.2f" (r 20) #x3E99999A)
    (run1 cpu 'fsub64 :rd 20 :ra 1 :rb 2) (want "fsub64 1.5 - 2.25" (r 20) #xBFE8000000000000)
    (run1 cpu 'fmul64 :rd 20 :ra 1 :rb 8) (want "fmul64 1.5 * -1" (r 20) #xBFF8000000000000)
    (run1 cpu 'fdiv64 :rd 20 :ra 2 :rb 1) (want "fdiv64 2.25 / 1.5" (r 20) #x3FF8000000000000)
    (run1 cpu 'fadd32 :rd 20 :ra 11 :rb 11) (want "fadd32 reads 32 bits, writes 32" (r 20) #x40000000)
    (setr 12 #x4000000000000000)        ; 2.0
    (run1 cpu 'fsqrt64 :rd 20 :ra 12) (want "fsqrt64 2" (r 20) #x3FF6A09E667F3BCD)
    (setr 13 #x40000000)                ; 2.0f
    (run1 cpu 'fsqrt32 :rd 20 :ra 13) (want "fsqrt32 2" (r 20) #x3FB504F3)
    (run1 cpu 'fadd64 :rd 20 :ra 10 :rb 9) (want "fadd64 -0 + +0" (r 20) 0)
    (run1 cpu 'fdiv64 :rd 20 :ra 8 :rb 10) (want "fdiv64 -1 / -0" (r 20) #x7FF0000000000000)
    ;; NaN results: the first NaN source quieted, else the default NaN with its sign set
    (run1 cpu 'fadd64 :rd 20 :ra 5 :rb 1) (want "fadd64 NaN + 1.5" (r 20) #x7FF8000000000001)
    (run1 cpu 'fadd64 :rd 20 :ra 1 :rb 6) (want "fadd64 1.5 + sNaN: quieted" (r 20) #x7FF8000000000002)
    (run1 cpu 'fmul64 :rd 20 :ra 6 :rb 5) (want "fmul64 sNaN * NaN: the first" (r 20) #x7FF8000000000002)
    (run1 cpu 'fsub64 :rd 20 :ra 7 :rb 7) (want "fsub64 inf - inf" (r 20) #xFFF8000000000000)
    (run1 cpu 'fdiv64 :rd 20 :ra 9 :rb 10) (want "fdiv64 0 / -0" (r 20) #xFFF8000000000000)
    (run1 cpu 'fsqrt64 :rd 20 :ra 8) (want "fsqrt64 -1" (r 20) #xFFF8000000000000)
    (setr 14 #xBF800000)                ; -1.0f
    (run1 cpu 'fsqrt32 :rd 20 :ra 14) (want "fsqrt32 -1" (r 20) #xFFC00000)
    (run1 cpu 'fsqrt64 :rd 20 :ra 10) (want "fsqrt64 -0" (r 20) #x8000000000000000)
    ;; comparisons: a NaN is unordered, -0 equals +0
    (run1 cpu 'feq64 :rd 20 :ra 5 :rb 5) (want "feq64 NaN NaN" (r 20) 0)
    (run1 cpu 'fne64 :rd 20 :ra 5 :rb 5) (want "fne64 NaN NaN" (r 20) 1)
    (run1 cpu 'flt64 :rd 20 :ra 5 :rb 1) (want "flt64 NaN 1.5" (r 20) 0)
    (run1 cpu 'fle64 :rd 20 :ra 1 :rb 5) (want "fle64 1.5 NaN" (r 20) 0)
    (run1 cpu 'feq64 :rd 20 :ra 9 :rb 10) (want "feq64 +0 -0" (r 20) 1)
    (run1 cpu 'flt64 :rd 20 :ra 10 :rb 9) (want "flt64 -0 +0" (r 20) 0)
    (run1 cpu 'flt64 :rd 20 :ra 8 :rb 1) (want "flt64 -1 1.5" (r 20) 1)
    (run1 cpu 'fle32 :rd 20 :ra 3 :rb 3) (want "fle32 0.1f 0.1f" (r 20) 1)
    (run1 cpu 'flt32 :rd 20 :ra 4 :rb 3) (want "flt32 0.2f 0.1f" (r 20) 0)
    ;; between the formats; a NaN keeps its sign and its payload's high bits
    (run1 cpu 'fcvt64 :rd 20 :ra 11) (want "fcvt64 1.0f" (r 20) #x3FF0000000000000)
    (setr 15 #x3FB999999999999A)        ; 0.1
    (run1 cpu 'fcvt32 :rd 20 :ra 15) (want "fcvt32 0.1" (r 20) #x3DCCCCCD)
    (setr 16 #xFFF0000020000000)        ; a signaling NaN, negative, payload bit 29
    (run1 cpu 'fcvt32 :rd 20 :ra 16) (want "fcvt32 -sNaN" (r 20) #xFFC00001)
    (setr 17 #x7FC00001)                ; a binary32 NaN, payload 1
    (run1 cpu 'fcvt64 :rd 20 :ra 17) (want "fcvt64 NaN" (r 20) #x7FF8000020000000)
    ;; from integers, rounded to nearest
    (setr 18 #xFFFFFFFFFFFFFFFF)
    (run1 cpu 'itof64 :rd 20 :ra 18) (want "itof64 -1" (r 20) #xBFF0000000000000)
    (run1 cpu 'utof64 :rd 20 :ra 18) (want "utof64 2^64 - 1" (r 20) #x43F0000000000000)
    (setr 19 #x7FFFFFFFFFFFFFFF)
    (run1 cpu 'itof32 :rd 20 :ra 19) (want "itof32 2^63 - 1" (r 20) #x5F000000)
    ;; to integers: toward zero, saturated, a NaN 0
    (setr 21 #xBFF8000000000000)        ; -1.5
    (run1 cpu 'ftoi64 :rd 20 :ra 21) (want "ftoi64 -1.5" (r 20) #xFFFFFFFFFFFFFFFF)
    (setr 22 #x7E37E43C8800759C)        ; 1e300
    (run1 cpu 'ftoi64 :rd 20 :ra 22) (want "ftoi64 1e300: saturated" (r 20) #x7FFFFFFFFFFFFFFF)
    (setr 23 #xFFF0000000000000)        ; -inf
    (run1 cpu 'ftoi64 :rd 20 :ra 23) (want "ftoi64 -inf: saturated" (r 20) #x8000000000000000)
    (run1 cpu 'ftoi64 :rd 20 :ra 5) (want "ftoi64 NaN" (r 20) 0)
    (run1 cpu 'ftou64 :rd 20 :ra 8) (want "ftou64 -1: saturated" (r 20) 0)
    (setr 24 #x4415AF1D78B58C40)        ; 1e20
    (run1 cpu 'ftou64 :rd 20 :ra 24) (want "ftou64 1e20: saturated" (r 20) #xFFFFFFFFFFFFFFFF)
    (setr 25 #x4079999A)                ; 3.9f
    (run1 cpu 'ftou32 :rd 20 :ra 25) (want "ftou32 3.9f" (r 20) 3)
    ;; width codes 0 and 1 are no instruction
    (setf (cbc-exc cpu) 0)
    (cbc-execute cpu (ash #x40 56))
    (want "fadd of width code 0" (cbc-exc cpu) +exc-illegal+)
    (setf (cbc-exc cpu) 0)
    (cbc-execute cpu (logior (ash #x4F 56) (ash 1 52)))
    (want "ftoi of width code 1" (cbc-exc cpu) +exc-illegal+)))

(format t "~D wrong~%" *fails*)
