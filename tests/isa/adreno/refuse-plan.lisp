;;;; refuse-plan.lisp - a state no values of a group's registers give is refused, naming the registers and the state.
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(in-package :isa.adreno)

(format t "a colour target's pitch of 100 bytes (PITCH holds the pitch >> 6: a multiple of 64):~%")
(isel::a6xx-solve-group 'attachment (list (cons '(attachment 0 pitch) 100)))
