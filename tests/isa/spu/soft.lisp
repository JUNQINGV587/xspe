;; the exact float engine on its own (no instruction set loaded)

(in-package :lps3.spu)

(dolist (c '((#x3F800000 #x40000000) (#x3DCCCCCD #x40400000) (#x7F800000 #x7F800000)
             (#x00800000 #x3F000000) (#xBF800000 #x3F800000) (#x00400000 #x3F800000)
             (#x4B800000 #xB3800000) (#x7F7FFFFF #x00800000)))
  (destructuring-bind (a b) c
    (format t "~8,'0X ~8,'0X  fa ~8,'0X fs ~8,'0X fm ~8,'0X fma ~8,'0X rcp ~8,'0X~%" a b
            (spu-fa a b) (spu-fs a b) (spu-fm a b) (spu-fma a b a) (spu-frest b))))
(dolist (rm '(0 1 2 3))
  (format t "rm ~D: ~16,'0X ~16,'0X ~16,'0X ~16,'0X ~16,'0X~%" rm
          (spu-dfa #x3FF0000000000000 #x3C90000000000000 rm)    ; 1 + 2^-54
          (spu-dfa #xBFF0000000000000 #xBC90000000000001 rm)
          (spu-dfm #x7FEFFFFFFFFFFFFF #x4000000000000000 rm)    ; overflow
          (spu-dfm #x0010000000000000 #x3FE0000000000001 rm)    ; denormal result
          (spu-dfa #x3FF0000000000000 #xBFF0000000000000 rm)))  ; zero sign
(format t "fma ~16,'0X~%" (spu-dfma #x3FF0000000000001 #x3FF0000000000001 #xBFF0000000000002 0))
(format t "nan ~16,'0X ~16,'0X~%" (spu-dfa #x7FF0000000000000 #xFFF0000000000000 0)
        (spu-dfm #x7FF0000000000000 0 0))
