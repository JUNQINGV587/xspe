;;;; desc.lisp - RDNA's descriptor FORMAT in GCN's terms (src/isa/rdna/desc.lisp) on sample values.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Each FORMAT by its name in Mesa's GFX10_FORMAT [MESARSRC], against GCN's
;;;; DATA_FORMAT | NUM_FORMAT << 8 for that name ([AMDCI] 8.1.5, 8.2.5),
;;;; worked out by hand: the first and last of a run, a FLOAT after the six,
;;;; the 32-bit runs of three, sRGB, the BC formats, and two that are none.

(in-package :isa.rdna)

(defmacro check (f want name)
  `(let ((got (rdna-desc-format ,f)))
     (format t "~3D ~A -> ~3,'0X~A~%" ,f ,name got (if (= got ,want) "" " WRONG"))))

(check 1 #x001 "8_UNORM")
(check 6 #x501 "8_SINT")
(check 7 #x002 "16_UNORM")
(check 13 #x702 "16_FLOAT")
(check 14 #x003 "8_8_UNORM")
(check 20 #x404 "32_UINT")
(check 22 #x704 "32_FLOAT")
(check 56 #x00A "8_8_8_8_UNORM")
(check 61 #x50A "8_8_8_8_SINT")
(check 62 #x40B "32_32_UINT")
(check 71 #x70C "16_16_16_16_FLOAT")
(check 77 #x70E "32_32_32_32_FLOAT")
(check 130 #x90A "8_8_8_8_SRGB")
(check 169 #x023 "BC1_UNORM")
(check 170 #x923 "BC1_SRGB")
(check 175 #x026 "BC4_UNORM")
(check 176 #x126 "BC4_SNORM")
(check 179 #x028 "BC6_UFLOAT")
(check 180 #x128 "BC6_SFLOAT")
(check 182 #x929 "BC7_SRGB")
(check 0 #x000 "INVALID")
(check 78 #x000 "(none)")
