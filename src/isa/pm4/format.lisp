;;;; format.lisp - Liverpool's colour target and texture formats as the core's texel formats (docs/texfmt.md).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; GCN's formats are a data format (bits per channel) and a number format
;;;; (unorm, snorm, float ...); CB_COLOR*_INFO's FORMAT and NUMBER_TYPE and
;;;; COMP_SWAP, a T#'s DATA_FORMAT and NUM_FORMAT [AMDCI] 8.2, Mesa's sid.h.
;;;; Codes #x14000 and up. Done so far: 8_8_8_8 unorm, the standard swap
;;;; (R in the lowest byte); the others are to come (derive.lisp gives 0).

(in-package :isa.pm4)

(deftexfmt gcn-8-8-8-8-unorm (:code #x14000 :usage (:color :texture))
  (32 (a 8 unorm) (b 8 unorm) (g 8 unorm) (r 8 unorm)))
