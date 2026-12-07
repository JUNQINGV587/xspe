;;;; encerr.lisp - RDNA's encoder refuses a value its field cannot hold, naming both (rdna_encode_refuse).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
(in-package :isa.rdna)
(format t "~A~%" (rdna-encode 'v_add_nc_u32 :vdst 5 :src0 (rdna-vgpr-operand 1) :vsrc1 2))
(rdna-encode 'v_add_nc_u32 :vdst 256 :src0 (rdna-vgpr-operand 1) :vsrc1 2)
