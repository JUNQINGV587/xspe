;;;; elferr.lisp - the code object writer refuses a processor it has no machine flag for, naming it (rdna_elf_refuse).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
(in-package :isa.rdna)
(format t "~D bytes~%" (length (rdna-code-object (list (rdna-encode 's_endpgm)) :vgprs 1 :sgprs 1 :processor "gfx1036")))
(rdna-code-object (list (rdna-encode 's_endpgm)) :vgprs 1 :sgprs 1 :processor "gfx1100")
