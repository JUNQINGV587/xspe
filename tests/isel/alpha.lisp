;; Alpha -> Alpha: the EV67 as its own host (the identity) and as the
;; EV4's and the EV56's; the EV5 as its own; every covering checked against
;; the guest instruction on random inputs (src/isel/alphaalpha.lisp)
(in-package :isel)
(print-alpha-alpha 'isa.alpha::ev67 'isa.alpha::ev67 50)
(print-alpha-alpha 'isa.alpha::ev4 'isa.alpha::ev67 50)
(print-alpha-alpha 'isa.alpha::ev56 'isa.alpha::ev67 50)
(print-alpha-alpha 'isa.alpha::ev5 'isa.alpha::ev5 50)
