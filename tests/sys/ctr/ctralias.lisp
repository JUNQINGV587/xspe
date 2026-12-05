;;;; ctralias.lisp - the 3DS's FCRAM at its linear address and at its mappings, MAP pairs and second mappings.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; src/sys/ctr/mem.lisp on the flat memory's aliases (src/core/mem.lisp,
;;;; HOST-FMEM-ALIAS): evaluated (ctr_alias, the reference's shared page
;;;; vectors) and lowered to C on the unix resolute (lower_ctr_alias, one
;;;; memory with no file behind it). Both print the same.
(in-package :sys.ctr)

(defun show (what v)
  (declare (type u32 v))
  (host-write-string what)
  (host-write-string " ")
  (host-write-hex v 8)
  (host-newline))

(defun linear-of (va)
  "the linear heap's address of the FCRAM page behind VA"
  (declare (type u32 va))
  (+ *linear-base* (- (ctr-vaddr->paddr va) +fcram-phys+)))

(define-entry main "main" ()
  (mem-set-mode 0)
  (mem-set-linear #x220)
  (show "the linear base of a kernel before 2.44" *linear-base*)
  ;; the loader's bytes stay where it wrote them, and their FCRAM page shows them at its linear address
  (wr32 #x00100010 #xE12FFF1E)
  (fc-alloc #x00100000 #x2000 1)
  (ctr-map #x00100000 #x2000 +ms-code+ (logior +perm-r+ +perm-x+))
  (show "the code after its pages" (rd32 #x00100010))
  (show "the code's physical address" (ctr-vaddr->paddr #x00100010))
  (show "the code at its linear address" (rd32 (linear-of #x00100010)))
  ;; a physical address leads to the linear address, where the bytes are too
  (show "the code's physical address leads to" (ctr-paddr->vaddr (ctr-vaddr->paddr #x00100010)))
  (show "the bytes there" (rd32 (ctr-paddr->vaddr (ctr-vaddr->paddr #x00100010))))
  ;; a heap of 3 pages: a write at the heap shows at the linear address, and the other way
  (fc-alloc #x08000000 #x3000 0)
  (ctr-map #x08000000 #x3000 +ms-private+ (logior +perm-r+ +perm-w+))
  (host-mem-zero #x08000000 #x3000)
  (wr32 #x08001004 #x11223344)
  (show "a heap write at its linear address" (rd32 (linear-of #x08001004)))
  (wr32 (linear-of #x08002008) #x55667788)
  (show "a linear write at the heap" (rd32 #x08002008))
  (show "the application's FCRAM in use" (fc-used))
  ;; ControlMemory MAP: the target shows the source's pages; the states say Alias and Aliased
  (show "MAP" (ctr-alias-map #x09000000 #x08001000 #x2000 3))
  (show "the target shows the source" (rd32 #x09000004))
  (wr32 #x09001008 #x99AABBCC)
  (show "the source shows the target's write" (rd32 #x08002008))
  (show "the target's state" (ctr-page-state #x09001000))
  (show "the source's state" (ctr-page-state #x08001000))
  (show "the target's physical address is the source's" (if (= (ctr-vaddr->paddr #x09001000) (ctr-vaddr->paddr #x08002000)) 1 0))
  ;; what MAP refuses: a source outside the heap, ranges that overlap, a source that is not the heap's own, a
  ;; target that is not free
  (show "a source outside the heap" (ctr-alias-map #x09100000 #x00100000 #x1000 3))
  (show "ranges that overlap" (ctr-alias-map #x08000000 #x08000000 #x1000 3))
  (show "a source that is Aliased" (ctr-alias-map #x09200000 #x08001000 #x1000 3))
  (show "a target that is not free" (ctr-alias-map #x08001000 #x08000000 #x1000 3))
  ;; UNMAP: only the pair MAP made; then the target is free and reads zero, and the source is private again
  (show "UNMAP of another pair" (ctr-alias-unmap #x09000000 #x08001000 #x1000 3))
  (show "UNMAP" (ctr-alias-unmap #x09000000 #x08001000 #x2000 3))
  (show "the target after UNMAP" (rd32 #x09000004))
  (show "the target's state after UNMAP" (ctr-page-state #x09000000))
  (show "the source after UNMAP" (rd32 #x08001004))
  (show "the source's state after UNMAP" (ctr-page-state #x08001000))
  ;; 16 pairs at once, and the 17th refused
  (fc-alloc #x08100000 #x11000 0)
  (ctr-map #x08100000 #x11000 +ms-private+ (logior +perm-r+ +perm-w+))
  (host-mem-zero #x08100000 #x11000)
  (let ((r 0))
    (declare (type u32 r))
    (dotimes (i 16) (setq r (logior r (ctr-alias-map (+ #x0A000000 (* i #x1000)) (+ #x08100000 (* i #x1000)) #x1000 3))))
    (show "16 pairs" r))
  (show "the 17th pair" (ctr-alias-map #x0A010000 #x08110000 #x1000 3))
  (wr32 #x0A00F000 #x0F0F0F0F)
  (show "the 16th pair's source" (rd32 #x0810F000))
  ;; a memory block at a second address: its pages at both places, then pages of their own again
  (show "a mirror of the heap" (ctr-mirror #x10000000 #x08000000 #x1000))
  (show "the mirror shows the heap" (rd32 #x10000000))
  (wr32 #x10000ffc #x01020304)
  (show "the heap shows the mirror's write" (rd32 #x08000ffc))
  (show "the mirror's physical address is the heap's" (if (= (ctr-vaddr->paddr #x10000000) (ctr-vaddr->paddr #x08000000)) 1 0))
  (ctr-unmirror #x10000000 #x1000)
  (show "the mirror after it goes" (rd32 #x10000ffc))
  (show "the heap after it goes" (rd32 #x08000ffc))
  (show "a mirror of pages with no FCRAM" (ctr-mirror #x10001000 #x0C000000 #x1000))
  ;; a state load gives memory with no alias: the page table makes them again
  (host-fmem-unalias #x08000000 #x3000)
  (show "the heap with no alias" (rd32 #x08000ffc))
  (mem-realias)
  (show "the heap after MEM-REALIAS" (rd32 #x08000ffc))
  (wr32 #x08000000 #x76543210)
  (show "its linear address after MEM-REALIAS" (rd32 (linear-of #x08000000)))
  ;; FREE: the heap's pages are its own again, zero; the FCRAM pages are free
  (fc-free #x08000000 #x1000)
  (ctr-unmap #x08000000 #x1000)
  (show "the freed page" (rd32 #x08000000))
  (show "the application's FCRAM in use after FREE" (fc-used)))

#-ctil (main)
