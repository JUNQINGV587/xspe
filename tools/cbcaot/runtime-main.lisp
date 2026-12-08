;;;; runtime-main.lisp - an image ahead of time as a program: from its entry, on the main thread's state.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The binary's main (the resolute's main calls this entry) for an image with
;;;; an entry (xcc's __xcc_start): the main thread's state (its slot, which a
;;;; callback on that thread runs on too), from the entry until an exception. Exit and halt end the
;;;; program, r0's low 8 bits its status, as src/sys/cbc's kit ends; any other
;;;; exception is said with the pc. The program's argument 0 is the binary's
;;;; name, the rest its command line's. An image without an entry is a host
;;;; program's to enter through its functions (cbc_aot_call): refused here.
;;;; A library of the runtime for such a host leaves this file out.

(in-package :cbcaot)

(defun aot-main ()
  "the process's status: the program's own, or 2 or 3 after saying why"
  (when (/= (host-aot-load) 0)
    (return-from aot-main 2))
  (when (= (host-aot-desc 1) 0)
    (host-write-string "cbcaot: the image has no entry (xcc --native --exe without __xcc_start): a host program ")
    (host-write-string "enters it through its functions' thunks, linked with libcbcaot_lib.a")
    (host-newline)
    (return-from aot-main 2))
  (let ((slot (host-aot-slot)))
    (declare (type u32 slot))
    (when (or (>= slot +aot-threads+) (= (aot-thread slot) 0))
      (return-from aot-main 2))
    (let ((cpu (aref *aot-cpus* slot)))
      (setf (aref (cbc-r cpu) +reg-lr+) (aref *aot-halt* slot)
            (aref (cbc-r cpu) +reg-sp+) (aref *aot-top* slot)
            (aref *aot-depth* slot) 1
            (cbc-exc cpu) +exc-none+
            (cbc-pc cpu) (host-aot-desc 1))
      (aot-loop cpu (aref *aot-halt* slot))
      (if (= (cbc-exc cpu) +exc-halt+)
          (logand (aref (cbc-r cpu) 0) #xFF)
          (progn (aot-say-exception cpu 0) 3)))))

(define-entry main "main" ()
  ;; what the runtime says goes to stderr: the program writes its own stdout
  (run:host-console-error 1)
  (setq *aot-console-error* 1 *cbc-arg-name* +cbc-arg-self+ *cbc-arg-rest* 0)
  (run:host-exit-status (aot-main)))
