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
;;;; What a draw reads is made ready, though the draw is still refused: at
;;;; each draw the vertex and constant buffers are staged (MX-VK-READY), and
;;;; a texture unit by a handle (MX-VK-TEXTURE: which handles a draw reads
;;;; is its programs' to say, step 9; a caller gives them). A texture goes
;;;; through the presenter's generic cache: when it is new or written over,
;;;; level 0 is put into the upload space page by page, laid out by
;;;; MX-BL-DETILE (block linear) or as it is (pitch, one put a row), and
;;;; copied into its image. Not made yet (the unit off, counted in
;;;; *MX-VK-TEX-REFUSED*, said once): a format whose host bytes are not the
;;;; guest's (a repack: TODO, a compute shader as for the layout), a cube,
;;;; a level past 0 (said, level 0 made), a texture past the detile's 16 MiB,
;;;; a texture with no room in the frame's upload space (a block linear one
;;;; takes a whole 16 MiB window of binding 2: TODO, the window's range
;;;; made the texture's).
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

(declaim (type (unsigned-byte 64) *mx-vk-tex-refused* *mx-vk-tex-made*))
(defparameter *mx-vk-tex-refused* 0)    ; texture units the presenter could not make (the reasons above)
(defparameter *mx-vk-tex-made* 0)       ; images uploaded (new or written over)

(defun mx-vk-tex-refuse (gfx u why)
  "unit U not made: counted, its reason WHY said once (bits 56 to 59 of the puller's) -> 0"
  (declare (type gfx gfx) (type (unsigned-byte 32) u) (type (unsigned-byte 8) why))
  (setf (gs texture u enable) 0)
  (setq *mx-vk-tex-refused* (+ *mx-vk-tex-refused* 1))
  (when (mx-say-once (+ 56 why))
    (case why
      (0 (say 0 "maxwell: a texture whose host format needs a repack is not made yet (counted)"))
      (1 (say 0 "maxwell: a cube texture is not made yet (counted)"))
      (2 (say 0 "maxwell: a texture past 16 MiB of guest bytes, or its image, is not made (counted)"))
      (otherwise (say 0 "maxwell: a texture with no room in the frame's upload space is not made (counted)"))))
  0)

(defun mx-vk-texture (p ch u handle)
  "texture and sampler unit U of *MX-GFX* from HANDLE through channel CH's pools, and its image made or found in
   the texture cache -> the image, or 0 (refused: the unit off)"
  (declare (type present:present p) (type (unsigned-byte 32) ch u handle))
  (present:present-frame p)
  (let ((gfx *mx-gfx*))
    (when (= (mx-derive-texture ch u handle) 0) (return-from mx-vk-texture 0))
    (let* ((code (gs texture u format)) (vkf (isa.vk:vk-format-of code :texture))
           (comps (logand (mx-texfmt-gpu code) #x7F))
           (w (gs texture u width)) (h (gs texture u height)) (d (gs texture u depth))
           (wb (mx-tex-row-bytes comps w)) (rows (mx-tex-block-rows comps h))
           (bl (= (gs texture u layout) (gfx-code texture-layout block-linear)))
           (tile (gs texture u tile-mode)) (bh (logand tile 15)) (bd (ash tile -4))
           (pitch (gs texture u pitch))
           (size (if bl (mx-bl-size wb rows d bh bd) (* pitch rows d))))
      (declare (type (unsigned-byte 32) code vkf comps w h d wb rows tile bh bd pitch) (type (unsigned-byte 64) size))
      (cond ((or (= vkf 0) (/= (isa.vk:vk-format-transform code :texture) 0)) (return-from mx-vk-texture (mx-vk-tex-refuse gfx u 0)))
            ((= (gs texture u kind) (gfx-code texture-kind cube)) (return-from mx-vk-texture (mx-vk-tex-refuse gfx u 1)))
            ((> size (- present::+detile-window+ 64)) (return-from mx-vk-texture (mx-vk-tex-refuse gfx u 2))))
      (when (and (> (gs texture u levels) 1) (mx-say-once 60))
        (say 0 "maxwell: a texture's levels past 0 are not made yet: level 0 only"))
      (let ((i (present::texcache-find (gs texture u address) code w h d (gs texture u levels) (gs texture u layout)
                                      tile pitch size)))
        (declare (type (unsigned-byte 32) i))
        (unless (= present::*texcache-evicted* 0) (present:host-vkp-image-free present::*texcache-evicted*))
        (when (= present::*texcache-fresh* 1)
          (let ((at (if bl
                        (present::detile-reserve p size (* wb rows d))
                        (present::present-upload-block p (* wb rows d))))
                (dst 0) (image (present::texcache-image i)))
            (declare (type (unsigned-byte 32) at dst image))
            (when (= at #xFFFFFFFF) (return-from mx-vk-texture (mx-vk-tex-refuse gfx u 3)))
            (if bl
                (progn
                  (present::present-guest-put (+ at 64) (gs texture u address) size)
                  (setq dst (mx-bl-detile p at wb rows (if (= (logand wb 3) 0) 1 0) wb rows bh bd))
                  (when (= dst #xFFFFFFFF) (return-from mx-vk-texture (mx-vk-tex-refuse gfx u 2))))
                (progn
                  ;; pitch rows: as they are, or packed row by row
                  (setq dst at)
                  (if (= pitch wb)
                      (present::present-guest-put at (gs texture u address) size)
                      (dotimes (r (* rows d))
                        (present::present-guest-put (+ at (* r wb)) (+ (gs texture u address) (* r pitch)) wb)))))
            (when (= image 0)
              (setq image (present:host-vkp-texture w h d 1 1 vkf (if (> d 1) 2 0)))
              (present::texcache-set-image i image))
            (when (= image 0) (return-from mx-vk-texture (mx-vk-tex-refuse gfx u 2)))
            (present:host-vkp-image-use image 3)
            (present:host-vkp-texture-copy image 0 0 w h d dst)
            (present::texcache-uploaded i)
            (setq *mx-vk-tex-made* (+ *mx-vk-tex-made* 1))))
        (present::texcache-image i)))))

(defun mx-vk-ready (p)
  "what a draw of *MX-GFX* reads that is not a texture, made ready: its vertex and constant buffers staged"
  (declare (type present:present p))
  (present:present-frame p)
  (present::present-stage-inputs p *mx-gfx*)
  nil)

(defun mx-event (ch kind)
  "the 3D engine's events while the presenter is open: a clear is recorded into the frame, a draw is refused"
  (declare (type (unsigned-byte 32) ch) (type (unsigned-byte 8) kind) (ignorable ch))
  (let ((p present:*present*))
    (when (= (present:pr-open p) 1)
      (cond ((= kind +mx-event-clear+) (present:present-clear p *mx-gfx*))
            ((= kind +mx-event-draw+) (mx-vk-ready p) (mx-vk-unshaded p)))))
  nil)
