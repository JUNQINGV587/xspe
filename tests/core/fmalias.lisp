;;;; fmalias.lisp - two views of the same pages of the flat memory, evaluated and lowered.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; HOST-FMEM-SHARE, HOST-FMEM-ALIAS and HOST-FMEM-UNALIAS (src/core/mem.lisp):
;;;; evaluated (core_fmalias, the reference's shared page vectors) and lowered
;;;; to C on the unix resolute (lower_fmalias, a memory with no file behind it
;;;; mapped at both places). Both print the same.
(in-package :core)

(defun show (what v)
  (declare (type (unsigned-byte 32) v))
  (host-write-string what)
  (host-write-string " ")
  (host-write-hex v 8)
  (host-newline))

(define-entry main "main" ()
  ;; the bytes at FROM before the alias stay, and TO shows them; TO's own go
  (mem-write 32 #x20000010 #xCAFEF00D :le)
  (mem-write 32 #x00100010 #x11111111 :le)
  (host-fmem-alias #x00100000 #x20000000 #x2000)
  (show "to shows from's word" (mem-read 32 #x00100010 :le))
  ;; a write at either shows at both, on each page
  (mem-write 32 #x00101FFC #x12345678 :le)
  (show "from shows to's write" (mem-read 32 #x20001FFC :le))
  (mem-write 32 #x20000020 #xABCD1234 :le)
  (show "to shows from's write" (mem-read 32 #x00100020 :le))
  ;; the page past the range is TO's own
  (mem-write 32 #x00102000 #x55555555 :le)
  (show "from's page past the range" (mem-read 32 #x20002000 :le))
  ;; the alias goes: TO reads zero, FROM keeps its bytes
  (host-fmem-unalias #x00100000 #x2000)
  (show "to after the unalias" (mem-read 32 #x00100010 :le))
  (show "from after the unalias" (mem-read 32 #x20001FFC :le))
  (mem-write 32 #x00100020 #x99999999 :le)
  (show "from after a write at the old to" (mem-read 32 #x20000020 :le))
  ;; a second alias of the same pages at another place, of a larger range: the first pages keep their bytes
  (host-fmem-alias #x00200000 #x20000000 #x3000)
  (show "a second alias of more pages" (mem-read 32 #x00200010 :le))
  (mem-write 32 #x00202004 #x77777777 :le)
  (show "its third page" (mem-read 32 #x20002004 :le))
  (host-fmem-unalias #x00200000 #x3000)
  ;; a shared range: its bytes stay, and an alias of a part of it shows that part
  (mem-write 32 #x30003008 #x5A5A5A5A :le)
  (host-fmem-share #x30000000 #x10000)
  (show "a shared range keeps its bytes" (mem-read 32 #x30003008 :le))
  (host-fmem-alias #x00400000 #x30003000 #x1000)
  (show "an alias of a part" (mem-read 32 #x00400008 :le))
  ;; two aliases of parts that overlap: a write at one shows at the other and at FROM
  (host-fmem-alias #x00500000 #x30003000 #x2000)
  (mem-write 32 #x00500100 #x13579BDF :le)
  (show "one part at the other" (mem-read 32 #x00400100 :le))
  (mem-write 32 #x00501000 #x2468ACE0 :le)
  (show "the second page at from" (mem-read 32 #x30004000 :le))
  ;; a page zeroed at TO is zero at FROM and at the other alias
  (host-mem-zero #x00400000 #x1000)
  (show "a zero at to, at from" (mem-read 32 #x30003008 :le))
  (show "a zero at to, at the other" (mem-read 32 #x00500100 :le))
  (show "the page after it" (mem-read 32 #x00501000 :le))
  ;; a size of 0 does nothing
  (host-fmem-alias #x00600000 #x30000000 0)
  (host-fmem-unalias #x00500000 0)
  (show "after a size of 0" (mem-read 32 #x00501000 :le))
  (host-fmem-unalias #x00400000 #x1000)
  (host-fmem-unalias #x00500000 #x2000)
  (show "from after both unaliases" (mem-read 32 #x30004000 :le)))

#-ctil (main)
