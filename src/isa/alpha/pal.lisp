;;;; pal.lisp - CALL_PAL as an exception into the machine's PAL hook, and the opcodes reserved for PALcode.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The PALcode (privileged architecture library) is the software of a
;;;; machine's firmware or operating system that runs in PAL mode with the
;;;; chip's own instructions (HW_MFPR, HW_LD, HW_REI ...) and internal
;;;; processor registers [AAH] 6 *(unverified)*. Its interface differs by
;;;; operating system: OpenVMS, Tru64 UNIX and Linux, Windows NT [AARM].
;;;; The description hard-wires none: PALcode is the machine's.
;;;;
;;;; CALL_PAL fn [AAH] 6.? *(unverified)*: a function of 0-#x3F
;;;; (privileged) or #x80-#xBF (unprivileged) enters the PALcode; any other
;;;; function is an OPCDEC. Whether the processor mode allows a privileged
;;;; function is the PALcode's own state, so the PAL hook's. The body
;;;; records fn in palfn and raises :call-pal, which leaves pc at the
;;;; CALL_PAL. The step then (exec.lisp):
;;;;
;;;;   hle build  moves pc past the CALL_PAL (the PALcode returns to the
;;;;              next instruction) and calls (alpha-pal-hook cpu), which a
;;;;              machine's HLE layer defines again: its PALcode
;;;;              functions on the state (src/sys/<machine>). The hook may
;;;;              raise again or stop the CPU (alpha-stop).
;;;;   lle build  leaves the exception pending, as every other exception:
;;;;              the machine enters its PALcode. The chips' PAL mode, their
;;;;              PAL entry offsets and the HW_ instructions are not
;;;;              described yet (README.md, "Not described").
;;;;
;;;; Without a machine, the hook below refuses (+refused-no-pal+): never a
;;;; silent CALL_PAL.
;;;;
;;;; The opcodes #x19 #x1B #x1D #x1E #x1F are reserved for PALcode (the
;;;; HW_ instructions of each chip). Outside PAL mode each is an OPCDEC
;;;; [AAH] 6.? *(unverified)*. The description runs no PAL mode, so they
;;;; always are.

(in-package :isa.alpha)

(defalpha call_pal (:doc "Call Privileged Architecture Library") (:shadow-end t)
  (if (or (< palfn #x40) (and (>= palfn #x80) (< palfn #xC0)))
      (progn (setf (alpha-palfn cpu) palfn)
             (raise :call-pal))
      (raise :illegal)))

(defalpha pal19 (:doc "reserved for PALcode (HW_MFPR)") (raise :illegal))
(defalpha pal1b (:doc "reserved for PALcode (HW_LD)") (raise :illegal))
(defalpha pal1d (:doc "reserved for PALcode (HW_MTPR)") (raise :illegal))
(defalpha pal1e (:doc "reserved for PALcode (HW_REI)") (raise :illegal))
(defalpha pal1f (:doc "reserved for PALcode (HW_ST)") (raise :illegal))

;; the machine's PAL hook (header): defined again by a machine's HLE layer
(declaim (notinline alpha-pal-hook))
(defun alpha-pal-hook (cpu)
  "the PALcode function (alpha-palfn cpu) on CPU; this one, without a machine, refuses"
  (declare (type alpha cpu))
  (setf (alpha-refused cpu) +refused-no-pal+
        (alpha-stop cpu) 3)
  0)
