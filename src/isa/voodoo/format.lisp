;;;; format.lisp - the Voodoo's texture and frame buffer formats, as core formats.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; textureMode's formats ([SST1] 5.50's table) as DEFTEXFMTs, code #x14000 + the format
;;;; number; the frame buffer's 565 pixel ([SST1] 3.3, 5.20 format 0). YIQ (1, 9) and the
;;;; palette formats (5, 14) look up nccTable: not described yet (VD-REFUSE texture-format).

(in-package :isa.voodoo)

(deftexfmt vd-rgb332 (:code #x14000 :usage (:texture)) (8 (r 3 unorm) (g 3 unorm) (b 2 unorm)))
(deftexfmt vd-a8 (:code #x14002 :usage (:texture) :channels (a a a a)) (8 (a 8 unorm)))
(deftexfmt vd-i8 (:code #x14003 :usage (:texture) :channels (i i i 1)) (8 (i 8 unorm)))
(deftexfmt vd-ai44 (:code #x14004 :usage (:texture) :channels (i i i a)) (8 (a 4 unorm) (i 4 unorm)))
(deftexfmt vd-argb8332 (:code #x14008 :usage (:texture)) (16 (a 8 unorm) (r 3 unorm) (g 3 unorm) (b 2 unorm)))
(deftexfmt vd-rgb565 (:code #x1400A :usage (:texture :raster)) (16 (r 5 unorm) (g 6 unorm) (b 5 unorm)))
(deftexfmt vd-argb1555 (:code #x1400B :usage (:texture)) (16 (a 1 unorm) (r 5 unorm) (g 5 unorm) (b 5 unorm)))
(deftexfmt vd-argb4444 (:code #x1400C :usage (:texture)) (16 (a 4 unorm) (r 4 unorm) (g 4 unorm) (b 4 unorm)))
(deftexfmt vd-ai88 (:code #x1400D :usage (:texture) :channels (i i i a)) (16 (a 8 unorm) (i 8 unorm)))

(defconstant +vd-format-base+ #x14000)
