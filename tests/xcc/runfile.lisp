;;;; runfile.lisp - a C program lowered by tools/xcc, its image in a file, run by the C bitcode's interpreter.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The words come from the file xcc --image wrote, read into guest memory
;;;; at run time through the host's files (src/lib/hosts.lisp; the unix
;;;; resolute): ctil lowers an image held as a Lisp constant ever more slowly
;;;; as it grows. check(k) is called for each k below ncheck as tools/xcc's
;;;; convention has it: the argument in r0, the return address in r254 (a
;;;; halt), the stack in r255 (at 8 MiB, above any image so far), the result
;;;; in r0. tests/xcc/driver.c prints the same lines from the program built by
;;;; the C compiler of the build.
(in-package :isa.cbc)

(defconstant +stack+ #x800000)
(defconstant +stop+ #x8000)
(defconstant +path+ #x1000)

(defvar *cpu* (make-cbc))
(declaim (type cbc *cpu*))

(define-entry main "main" ()
  (let* ((cpu *cpu*)
         (h (lib::host-file-open +path+ (cc-store-image-path +path+))))
    (if (< h 0)
        (progn (host-write-string "runfile: the image file does not open: ") (host-write-dec h) (host-newline))
        (let ((got (lib::host-file-read h 0 +cc-base+ (* 8 +cc-words+))))
          (lib::host-file-close h)
          (if (/= got (* 8 +cc-words+))
              (progn (host-write-string "runfile: the image file holds ") (host-write-dec got)
                     (host-write-string " bytes, not ") (host-write-dec (* 8 +cc-words+)) (host-newline))
              (progn
                (cbc-store 64 +stop+ #x3F00000000000000)
                (dotimes (k (cbc-load 32 +cc-ncheck+))
                  (setf (aref (cbc-r cpu) 0) k
                        (aref (cbc-r cpu) 254) +stop+
                        (aref (cbc-r cpu) 255) +stack+
                        (cbc-exc cpu) 0
                        (cbc-pc cpu) +cc-check+)
                  (cbc-run cpu 100000000)
                  (host-write-string "check ")
                  (host-write-dec k)
                  (host-write-string " ")
                  (host-write-hex (aref (cbc-r cpu) 0) 16)
                  (unless (and (= (cbc-pc cpu) +stop+) (= (aref (cbc-r cpu) 255) +stack+))
                    (host-write-string " did not return: exc ")
                    (host-write-dec (cbc-exc cpu))
                    (host-write-string " pc ")
                    (host-write-hex (cbc-pc cpu) 8))
                  (host-newline))))))))

(main)
