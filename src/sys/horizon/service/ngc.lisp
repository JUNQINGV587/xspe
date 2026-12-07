;;;; ngc.lisp - ngc:u and ngct:u: the profanity filters, with no word list.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;; Copyright 2026 the ScarletNX contributors
;;;; Ported from ScarletNX's src/nx/hle/services/misc.c ([SCARLETNX]; as
;;;; commit b1f75bf5 has it, before ScarletNX answered nn::ngc natively),
;;;; which is ported from Eden (src/core/hle/service/ngc/ngc.cpp):
;;;; SPDX-FileCopyrightText: Copyright 2026 Eden Emulator Project
;;;; SPDX-FileCopyrightText: Copyright 2023 yuzu Emulator Project (GPL-2.0-or-later)
;;;;
;;;; The interfaces are ngc.swipc's (a copy of ScarletNX's, here;
;;;; src/sys/horizon/ipc/gen/ifaces.lisp).
;;;;
;;;;   * The system has no word list (no NG word data archive is read), so
;;;;     no text has a word to filter.
;;;;   * ngc:u: GetContentVersion is 1. Check and Check2 find nothing (0).
;;;;     Mask and Mask2 mask nothing (a count of 0) and give the text back,
;;;;     as many bytes as the text and the output buffer both hold.
;;;;   * ngct:u: Match matches nothing. Filter gives the text back the same
;;;;     way.

(in-package :sys.horizon.service)

(defconstant ngc-content-version 1)

(defun ngc-copy (from from-size to to-size)
  "the text at FROM back to TO, as many bytes as both hold"
  (declare (type (unsigned-byte 64) from from-size to to-size))
  (when (and (/= from 0) (/= to 0))
    (dotimes (i (min from-size to-size))
      (ww8 (+ to i) (wr8 (+ from i)))))
  rc-ok)

(defservice ngc "nn::ngc::detail::IService"
  (get-content-version (setq version ngc-content-version) rc-ok)
  (check (setq found 0) rc-ok)
  (check2 (setq found 0) rc-ok)
  (mask (setq count 0) (ngc-copy text text-size masked masked-size))
  (mask2 (setq count 0) (ngc-copy text text-size masked masked-size))
  (reload rc-ok))

(defservice ngct "nn::ngct::detail::IService"
  (match (setq matched 0) rc-ok)
  (filter (ngc-copy text text-size filtered filtered-size)))
