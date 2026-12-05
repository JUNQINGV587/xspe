;;;; gpuvk.lisp - the Switch's GPU drawn through the presenter: the 3D engine's events bound to src/present.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The 3D engine (src/isa/maxwell/draw.lisp) derives the abstract graphics
;;;; state (src/core/gfx.lisp) at each draw and clear, and calls
;;;; (MX-EVENT CH KIND). On the Switch the presenter is its consumer, so
;;;; this file defines MX-EVENT again over the presenter's entry points, as
;;;; the PS3's src/sys/ps3/present.lisp does for the RSX. There is no pair
;;;; file between the Maxwell GPU and Vulkan: the state that reaches the
;;;; presenter is the abstract one, and the presenter's own code does the
;;;; rest, as for every GPU.
;;;;
;;;;   clear    PRESENT-CLEAR of the state: the rendering to its targets (one
;;;;            image for each address, size and format; the formats are
;;;;            src/isa/maxwell/fmtgfx.lisp's DEFTEXFMTs, their Vulkan formats
;;;;            the build's plans), then vkCmdClearAttachments, or a draw of
;;;;            the rectangle for a clear of some colour channels only
;;;;   draw     not drawn: the GPU's programs are SM53 code, and their
;;;;            translation to SPIR-V is step 9. The fixed shaders of the
;;;;            presenter do not fit a draw of a programmable GPU (their vertex
;;;;            input is the placeholder's arrays 0 and 3), so the draw is
;;;;            refused: counted in *MX-VK-UNSHADED* and in the presenter's
;;;;            skipped draws (reason 0, the programs), and said once
;;;;   launch   a compute launch is not run (counted by compute.lisp)
;;;;
;;;; The GPU engines' writes to memory (MX-WROTE, puller.lisp) go to the
;;;; presenter's texture cache (src/present/texcache.lisp) by GPU address,
;;;; the address a texture header names: a texture they write over is
;;;; uploaded again at its next use. The CPU's stores are not sent yet.
;;;;
;;;; A draw's vertex buffers and constant buffers are named by GPU address
;;;; in the abstract state; the presenter's generic input (src/present/
;;;; input.lisp) stages their bytes through PRESENT-GUEST-PUT, which this
;;;; file defines over the GPU's address space: page by page through the
;;;; GMMU (the pages of a buffer need not be adjacent in guest memory), a
;;;; page not mapped read as zeros (counted by the puller's MX-UNMAPPED).
;;;; The bytes go a word at a time through HOST-VKP-PUT32 (TODO: one copy
;;;; of a page from the wide space, a host of the device layer, when the
;;;; open changes to src/present/hosts.lisp are in).
;;;;
;;;; A block linear texture is laid out in rows on the GPU by the detile
;;;; shader that src/present/detile.lisp writes from MX-BL-OFFSET itself
;;;; (MX-BL-DETILE, below): its four words are the row's bytes, the rows,
;;;; and the block's height and depth (log2 GOBs).
;;;;
;;;; The guest memory behind a target is not read or written, as for the RSX
;;;; (src/present/README.md, "Images"): a target the CPU draws or reads
;;;; shows the presenter's image only. Nothing shows a target yet: the
;;;; display (vi) is step 10.

(in-package :isa.maxwell)

(declaim (type (unsigned-byte 64) *mx-vk-unshaded*))
(defparameter *mx-vk-unshaded* 0)        ; draws not drawn: no translated program (step 9)

(defun mx-vk-unshaded (p)
  "a draw with no translated program: refused, counted, said once"
  (declare (type present:present p))
  (setq *mx-vk-unshaded* (+ *mx-vk-unshaded* 1))
  (present:present-skip p 0)
  (when (mx-say-once 46)
    (say 0 "maxwell: a draw is not drawn: its programs are not translated to SPIR-V yet (counted)"))
  nil)

;; the upload space at AT := BYTES from GPU address GVA, a page at a time (the upload buffer zeroed where no page is)
(defun present::present-guest-put (at gva bytes)
  (declare (type (unsigned-byte 32) at bytes) (type (unsigned-byte 64) gva))
  (let ((done 0))
    (declare (type (unsigned-byte 32) done))
    (loop while (< done bytes)
          do (let* ((va (+ gva done)) (n (min (- bytes done) (- 4096 (logand va 4095)))) (cpu (gmmu-translate va)))
               (declare (type (unsigned-byte 64) va cpu) (type (unsigned-byte 32) n))
               (if (= cpu 0)
                   (progn (mx-unmapped va) (dotimes (k n) (present:host-vkp-put8 (+ at done k) 0)))
                   (let ((a (ldb (byte 39 0) cpu)) (k 0))
                     (declare (type (unsigned-byte 64) a) (type (unsigned-byte 32) k))
                     ;; words, then the bytes past the last whole word
                     (loop while (<= (+ k 4) n)
                           do (present:host-vkp-put32 (+ at done k) (wmem-read 32 (+ a k))) (setq k (+ k 4)))
                     (loop while (< k n)
                           do (present:host-vkp-put8 (+ at done k) (wmem-read 8 (+ a k))) (setq k (+ k 1)))))
               (setq done (+ done n)))))
  1)

;; the block linear layout's detile shader: (x y z) and the layout's words WB H BH BD
(present::define-detile mx-bl-detile mx-bl-offset 4)

(defun mx-wrote (gva bytes)
  "an engine's write: the textures over it are invalid"
  (declare (type (unsigned-byte 64) gva bytes))
  (present::texcache-wrote gva bytes)
  nil)

(defun mx-event (ch kind)
  "the 3D engine's events while the presenter is open: a clear is recorded into the frame, a draw is refused"
  (declare (type (unsigned-byte 32) ch) (type (unsigned-byte 8) kind) (ignorable ch))
  (let ((p present:*present*))
    (when (= (present:pr-open p) 1)
      (cond ((= kind +mx-event-clear+) (present:present-clear p *mx-gfx*))
            ((= kind +mx-event-draw+) (mx-vk-unshaded p)))))
  nil)
