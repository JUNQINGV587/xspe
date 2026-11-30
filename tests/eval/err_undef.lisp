;; SPDX-License-Identifier: GPL-3.0-or-later
;; an undefined function: what ran before it printed, then the error
(format t "before~%")
(no-such-function 1)
(format t "never~%")
