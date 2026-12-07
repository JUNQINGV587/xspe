;;;; pl.lisp - nn::pl's built-in fonts of the Switch 2's SDK: none from the hooks yet.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;; Copyright 2026 the ScarletNX contributors
;;;; After ScarletNX's src/nx/nn/pl.c, nnpl_get_built_in_font_data and
;;;; nnpl_get_built_in_font_data_set, and its pl.hook ([SCARLETNX]).
;;;;
;;;; The Switch 2's SDK has built-in fonts (GetBuiltInFontData and its set),
;;;; which are the shared fonts. ScarletNX fills the caller's
;;;; BuiltInFontDataOunce (0x18 bytes) from them: flags at 0 (1 and 0), the
;;;; font's address at 8 and its size at 0x10; a type with no font leaves
;;;; the entry and answers false, and the set gives the count of the fonts
;;;; given and answers true. pl:u has the shared fonts
;;;; (src/sys/horizon/service/pl.lisp), but these hooks do not map its memory
;;;; into the process yet, so every type has none here: GetBuiltInFontData
;;;; answers false and GetBuiltInFontDataSet gives a count of 0, said once
;;;; each. The other
;;;; functions of pl.hook (the shared fonts of the Switch's types) have no
;;;; body here: their own code runs, counted (*HOOK-UNDESCRIBED*).

(in-package :sys.horizon.nn)

(declaim (type (unsigned-byte 8) *pl-said*))
(defparameter *pl-said* 0)                         ; bit 0: the single function said, bit 1: the set

(defun pl-say-none (bit)
  (declare (type (unsigned-byte 8) bit))
  (unless (logbitp bit *pl-said*)
    (setq *pl-said* (logior *pl-said* (ash 1 bit)))
    (if (= bit 0)
        (say 1 "hooks: nn::pl's GetBuiltInFontData: the hooks do not map pl:u's shared fonts yet, so it gives none")
        (say 1 "hooks: nn::pl's GetBuiltInFontDataSet: the hooks do not map pl:u's shared fonts yet, so it gives none")))
  nil)

(defhook nnpl-get-built-in-font-data (font kind flag)
  (pl-say-none 0)
  0)

(defhook nnpl-get-built-in-font-data-set (count fonts types n language flag)
  (pl-say-none 1)
  (ww32 count 0)
  1)
