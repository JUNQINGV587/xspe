;; SPU -> x86-64, the quadword bit shifts and rotates on a build CPU with AVX2 and no AVX-512
;; (tests/isel/hostzen3.lisp): where VPSHLD and VPSHRD are not there, VPSLLVQ and VPSRLVQ by the count and
;; 64 less it for the register forms, PSLLQ and PSRLQ by immediates for the others; each covering proved
(in-package :isel)

(let ((six (mapcar (lambda (n) (intern n :isa.spu)) '("ROTQBI" "ROTQBII" "ROTQMBI" "ROTQMBII" "SHLQBI" "SHLQBII"))))
  (print-spu-x86 8 six)
  (print-spu-x86-proofs six))
