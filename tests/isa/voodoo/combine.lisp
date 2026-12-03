;;;; combine.lisp - guest combinations found on the Voodoo's colour combine unit, by proof.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Each guest combination is one channel's expression (src/isel/vd.lisp's inputs TX TA SH SA
;;;; KC KA). PS1-style ([PSXSPX] "GPU Render Polygon Commands": raw texture, the shade, and
;;;; modulation Ct * Cf / 128, saturated, i.e. 2x brightness at 255); N64-style (A - B) * C + D
;;;; combinations, written with the ideal product x * y / 255 rounded to nearest, as [BLINN95]'s
;;;; exact identity (i = x y + 128, (i + (i >> 8)) >> 8), since the N64's own rounding is not
;;;; described in this repository yet (*unverified*). The search's answer for
;;;; each: exact (proved for all 2^48 inputs), within e (the bound proved), or none.

(in-package :isel)

(defparameter *vd-guest-combos*
  '(("ps1 raw texture" tx)
    ("ps1 flat shade" sh)
    ("ps1 modulate" (min 255 (ash (* tx sh) -7)))
    ("ps1 modulate, shade below 128" (min 255 (ash (* tx (min sh 127)) -7)))
    ("n64 texel0 + shade" (min 255 (+ tx sh)))
    ("n64 texel0 * shade" (let ((i (+ (* tx sh) 128))) (ash (+ i (ash i -8)) -8)))
    ("n64 texel0 * texel0-alpha" (let ((i (+ (* tx ta) 128))) (ash (+ i (ash i -8)) -8)))
    ("n64 lerp(shade, texel0, texel0-alpha)" (+ sh (let ((i (+ (* (- tx sh) ta) 128))) (ash (+ i (ash i -8)) -8))))
    ("n64 lerp(env, shade, texel0)" (+ kc (let ((i (+ (* (- sh kc) tx) 128))) (ash (+ i (ash i -8)) -8))))
    ("n64 1 - texel0" (- 255 tx))
    ("n64 texel0 - shade, clamped" (max 0 (- tx sh)))
    ("n64 env" kc)))

(dolist (g *vd-guest-combos*)
  (let ((r (vd-combine-match (second g))))
    (format t "~A: ~(~S~)~%" (first g) r)))
