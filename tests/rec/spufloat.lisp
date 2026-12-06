;; rec_spuvecf: isel's SPU tilings are the single-precision instructions
;; alone, so that rec_spuvec's glue makes their emitters and no others.
;; Their search goes through PAIR-SEARCH, as the whole table's does: kept
;; in the build's search cache, where the fixture rec_spuvecf_search puts it.
(in-package :isel)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (setq *spu-x86-tilings*
        (pair-search "SPU -> x86-64, the single-precision instructions"
                     (lambda ()
                       (spu-x86-search (list 'isa.spu::fm 'isa.spu::fa 'isa.spu::fs 'isa.spu::fma 'isa.spu::fms
                                             'isa.spu::fnms))))))
