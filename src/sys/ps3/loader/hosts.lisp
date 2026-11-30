;;;; hosts.lisp - the host interfaces of the loader: host files, arguments, keys.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The loader reads the user's disc images and executables, which live on
;;;; the host, not in the guest's file system: these are host paths, given
;;;; as LEN guest bytes at EA (the loader stages every string it handles in
;;;; guest memory). Files are read straight into guest memory. Handles are
;;;; host numbers >= 0; a negative result is one of the HOST-FILE- codes.
;;;;
;;;; The references below keep files in memory (tests register them with
;;;; REF-HOST-FILE-PUT); a resolute opens real files (unix: unix.c).

(in-package :sys.ps3.loader)

(defconstant host-file-enoent -1)
(defconstant host-file-ebadf -4)
(defconstant host-file-eio -5)
(defconstant host-file-emfile -6)

;;; ---- the reference store -------------------------------------------------------

(defvar *ref-host-files* (make-hash-table :test 'equal)
  "Reference only: host path -> octet vector")
(defvar *ref-host-handles* (make-array 16 :initial-element nil))
(defvar *ref-host-args* nil "Reference only: the command line, a list of strings")
(defvar *ref-disc-key* nil "Reference only: the disc key, 16 octets, or NIL")
(defvar *ref-licenses* (make-hash-table :test 'equal)
  "Reference only: content id -> (kind . 16 octets), kind 1 a .rap, 2 a klicensee")

(defun ref-octets (seq)
  (let ((v (make-array (length seq) :element-type '(unsigned-byte 8))))
    (if (listp seq)
        (loop for b in seq for i from 0 do (setf (aref v i) b))
        (dotimes (i (length seq)) (setf (aref v i) (aref seq i))))
    v))

(defun ref-host-file-put (path octets)
  "Reference only (tests): the host file PATH holds OCTETS (a sequence)."
  (setf (gethash path *ref-host-files*) (ref-octets octets)))

(defun ref-host-file-slurp (path)
  "Reference only (tests): register the real host file PATH (a small one)."
  (with-open-file (s path :element-type '(unsigned-byte 8))
    (let ((bytes nil))
      (loop for b = (read-byte s nil nil) while b do (push b bytes))
      (ref-host-file-put path (nreverse bytes)))))

(defun ref-host-string (ea len)
  (let ((s (make-string len)))
    (dotimes (i len s) (setf (char s i) (code-char (mem-read 8 (+ ea i)))))))

(defun ref-host-file (h)
  (and (< h (length *ref-host-handles*)) (aref *ref-host-handles* h)))

;;; ---- files ---------------------------------------------------------------------

;; open the host file named by the LEN bytes at EA for reading -> a handle
(defhost host-file-open ((path u32) (len u32)) s32
  (let ((data (gethash (ref-host-string path len) *ref-host-files*))
        (h (position nil *ref-host-handles*)))
    (cond ((null data) host-file-enoent)
          ((null h) host-file-emfile)
          (t (setf (aref *ref-host-handles* h) data) h))))

;; -> the size of the open file H in bytes
(defhost host-file-size ((h u32)) s64
  (let ((data (ref-host-file h)))
    (if data (length data) host-file-ebadf)))

;; read N bytes at byte offset OFF of file H into guest memory at EA
;; -> the bytes read (fewer at the end of the file)
(defhost host-file-read ((h u32) (off u64) (ea u32) (n u32)) s64
  (let ((data (ref-host-file h)))
    (if (null data)
        host-file-ebadf
        (let ((k (max 0 (min n (- (length data) off)))))
          (dotimes (i k) (mem-write 8 (+ ea i) (aref data (+ off i))))
          k))))

(defhost host-file-close ((h u32)) s32
  (cond ((ref-host-file h) (setf (aref *ref-host-handles* h) nil) 0)
        (t host-file-ebadf)))

;;; ---- console -----------------------------------------------------------------------

;; write the LEN guest bytes at EA to the console as text (a title, a path)
(defhost host-write-bytes ((ea u32) (len u32)) nil
  (dotimes (i len) (write-char (code-char (mem-read 8 (+ ea i)))))
  nil)

;;; ---- command line ------------------------------------------------------------------

;; copy command-line argument I (0 = the first after the program name) to
;; guest memory at EA, at most MAX bytes, no NUL -> its length, or -1
(defhost host-arg ((i u32) (ea u32) (max u32)) s32
  (let ((a (nth i *ref-host-args*)))
    (if (null a)
        -1
        (let ((n (min max (length a))))
          (dotimes (k n) (mem-write 8 (+ ea k) (char-code (char a k))))
          n))))

;;; ---- keys the user supplies ------------------------------------------------------------

;; the 16-byte disc key of the image being booted (a Redump .dkey, say) at
;; EA -> 0, or -1 when the user gave none
(defhost host-disc-key ((ea u32)) s32
  (if (null *ref-disc-key*)
      -1
      (progn (dotimes (i 16) (mem-write 8 (+ ea i) (elt *ref-disc-key* i))) 0)))

;; the user's license of NPDRM content: CID is the 0x30-byte content id
;; (NUL padded); the 16 key bytes go to EA -> 1 for the contents of the
;; .rap file, 2 for a klicensee the host derived itself (from act.dat and
;; the console's IDPS, say), -1 when there is no license
(defhost host-npdrm-license ((cid u32) (ea u32)) s32
  (let* ((name (string-right-trim (list (code-char 0)) (ref-host-string cid 48)))
         (lic (gethash name *ref-licenses*)))
    (if (null lic)
        -1
        (progn (dotimes (i 16) (mem-write 8 (+ ea i) (elt (cdr lic) i)))
               (car lic)))))
