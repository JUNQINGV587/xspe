;; 680x0 -> 680x0: the 68020 as its own host (the identity) and as the
;; 68000's; the 68060 as its own; every covering checked against the guest
;; instruction on random inputs (src/isel/m68km68k.lisp)
(in-package :isel)
(print-m68k-m68k 'isa.m68k::m68020 'isa.m68k::m68020 50)
(print-m68k-m68k 'isa.m68k::m68000 'isa.m68k::m68020 50)
(print-m68k-m68k 'isa.m68k::m68060 'isa.m68k::m68060 50)
