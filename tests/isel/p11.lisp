;; PDP-11 -> PDP-11: the J-11 as its own host and as the LSI-11's, the
;; 11/70 as its own; every covering checked against the guest instruction
;; on random inputs (src/isel/p11p11.lisp)
(in-package :isel)
(print-p11-p11 'isa.pdp11::j11 'isa.pdp11::j11 50)
(print-p11-p11 'isa.pdp11::lsi11 'isa.pdp11::j11 50)
(print-p11-p11 'isa.pdp11::pdp1170 'isa.pdp11::pdp1170 50)
