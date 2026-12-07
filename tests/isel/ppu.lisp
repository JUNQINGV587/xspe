;; PPU -> x86-64: covering each single-result PPU instruction with x86-64 forms,
;; cheapest first (znver4 by default), each covering checked against the PPU
(in-package :isel)
(print-ppu-x86 8)
;; a form is no tile when its destination is left as it was or it writes a
;; register it does not name: the one-operand IMUL writes RDX:RAX, not its r/m
(format t "one-operand IMUL r/m64 as a tile: ~S~%"
        (and (find 'isa.x86::imul.r/m64 (x86-tiles) :key (lambda (tl) (getf tl :op))) t))
;; the state view reaches a register read in a lane map's LET bindings (vperm's vC), and state the pair names
;; no leaf for is found there too (FPSCR, which it leaves out)
(let ((*print-pretty* nil)
      (body '(vmap 8 (lambda (i) (let ((k (lane-le 8 (:rf isa.ppc::vr isa.ppc::vc) i))) k)) 0))
      (fpscr '(vmap 32 (lambda (x) (let ((rn (:rf isa.ppc::fpscr))) (logand x rn))) (:rf vr isa.ppc::va))))
  (format t "a VR read in a LET binding, viewed: ~S~%"
          (guest-state-view 'isa.ppc::ppu body :slots *ppu-slots* :files '(fpr vr) :fpr-compat t))
  (format t "FPSCR read in a LET binding: unnamed state ~S~%" (and (guest-unnamed-state-p fpscr *ppu-slots* '(fpr vr)) t)))
;; a quadword's bytes reversed and shifted down (the Cell's lvrx): the bytes shifted out of the top read as 0
(format t "a reversed quadword shifted down 3 bytes, as a byte gather: ~S~%"
        (x86-gather-map '(ash (bswap 128 (:rf isa.ppc::vr isa.ppc::va)) -24)))
;; a computed vector's high quadword in a GPR: PEXTRQ, its index bound by the immediate's bit 0 (host-x86.lisp's
;; unify hook)
(with-ppu-x86
  (format t "the high quadword of va xor vb: ~S~%"
          (second (multiple-value-list
                   (cover (simp '(ash (logxor (:rf vr isa.ppc::va) (:rf vr isa.ppc::vb)) -64)) :i64 nil
                          (make-hash-table :test 'equal))))))
