;;;; xdvdfs.lisp - the XDVDFS reader (src/lib/xdvdfs.lisp) on an image the test makes.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; A 42-sector XISO: the volume at sector 32; the root at 34, a tree of
;;;; four entries (DEFAULT.XBE the root node, Audio its left child, media its
;;;; right, z media's right); Audio a directory of two sectors (35, 36) whose
;;;; second entry is in the second sector; media an empty directory; the
;;;; files' bytes in 37 on. The checks: the lookups by name, by path in both
;;;; separators and in any case, the refusals, the preorder walk, the reads
;;;; across a sector and at the end of a file, and an image that is not one.

(in-package :lib)

(defun check (label got want)
  (if (equal got want)
      (format t "ok ~A~%" label)
      (error "FAIL ~A: got ~S, want ~S" label got want)))

(defparameter *img* (make-array (* 42 2048) :element-type '(unsigned-byte 8) :initial-element 0))

(defun put8 (off v) (setf (aref *img* off) (logand v #xFF)))
(defun put16 (off v) (put8 off v) (put8 (+ off 1) (ash v -8)))
(defun put32 (off v) (put16 off (logand v #xFFFF)) (put16 (+ off 2) (ash v -16)))
(defun put-str (off s) (dotimes (i (length s)) (put8 (+ off i) (char-code (char s i)))))

(defun put-entry (sector off left right lba size attr name)
  "an entry at byte OFF of SECTOR: its children's offsets (bytes, 0 none), the file, its name"
  (let ((at (+ (* sector 2048) off)))
    (put16 at (floor left 4)) (put16 (+ at 2) (floor right 4))
    (put32 (+ at 4) lba) (put32 (+ at 8) size) (put8 (+ at 12) attr) (put8 (+ at 13) (length name))
    (put-str (+ at 14) name)))

(defun pad-ff (sector from)
  (loop for i from (+ (* sector 2048) from) below (* (+ sector 1) 2048) do (put8 i #xFF)))

;; the volume
(put-str (* 32 2048) "MICROSOFT*XBOX*MEDIA")
(put32 (+ (* 32 2048) #x14) 34)
(put32 (+ (* 32 2048) #x18) 2048)
(put-str (+ (* 32 2048) #x7EC) "MICROSOFT*XBOX*MEDIA")
;; the root: DEFAULT.XBE at 0 (28 bytes), Audio at 28, media at 48, z at 68
(put-entry 34 0 28 48 37 5000 #x20 "default.xbe")
(put-entry 34 28 0 0 35 4096 #x10 "Audio")
(put-entry 34 48 0 68 0 0 #x10 "media")
(put-entry 34 68 0 0 0 0 #x20 "z")
(pad-ff 34 84)
;; Audio: music.wav, and track2.wav in its second sector
(put-entry 35 0 0 2048 40 10 #x20 "music.wav")
(pad-ff 35 24)
(put-entry 36 0 0 0 41 3 #x20 "track2.wav")
(pad-ff 36 24)
;; the files' bytes: DEFAULT.XBE's are their offsets' low bytes
(dotimes (i 5000) (put8 (+ (* 37 2048) i) i))
(put-str (* 40 2048) "0123456789")
(put-str (* 41 2048) "abc")
(ref-host-file-put "/t/game.iso" *img*)
(ref-host-file-put "/t/not.iso" (make-array 70000 :element-type '(unsigned-byte 8) :initial-element 0))

(defparameter *path* #x20000)
(defun put-path (s) (dotimes (i (length s)) (mem-write 8 (+ *path* i) (char-code (char s i)))) (length s))
(defun open-image (s) (put-path s) (host-file-open *path* (length s)))
(defun look (s) (list (xdvd-lookup *path* (put-path s)) *xdvd-file-lba* *xdvd-file-size* *xdvd-file-attr*))
(defun name-now () (coerce (loop for i below *xdvd-name-len* collect (code-char (mem-read 8 (+ *xdvd-name* i)))) 'string))

(stage-reset)
(check "not an XISO" (xdvd-attach (open-image "/t/not.iso")) fmt-e-format)
(check "attach" (xdvd-attach (open-image "/t/game.iso")) 0)
(check "root" (list *xdvd-root-lba* *xdvd-root-size*) '(34 2048))
(check "root node" (look "default.xbe") (list 0 37 5000 #x20))
(check "any case" (look "DEFAULT.XBE") (list 0 37 5000 #x20))
(check "left child" (look "AUDIO") (list 0 35 4096 #x10))
(check "right right" (look "Z") (list 0 0 0 #x20))
(check "backslashes, leading" (look "\\Audio\\TRACK2.WAV") (list 0 41 3 #x20))
(check "slashes" (look "audio/music.wav") (list 0 40 10 #x20))
(check "the root itself" (look "\\") (list 0 34 2048 #x10))
(check "missing" (car (look "nope")) fmt-e-notfound)
(check "missing, between" (car (look "CAT")) fmt-e-notfound)
(check "a prefix" (car (look "defaul")) fmt-e-notfound)
(check "a file as a directory" (car (look "default.xbe\\x")) fmt-e-notfound)
(check "empty directory" (look "media") (list 0 0 0 #x10))
(check "in an empty directory" (car (look "media\\x")) fmt-e-notfound)
(check "preorder" (loop for i from 0
                        while (= (xdvd-entry 34 2048 i) 0)
                        collect (name-now))
       '("default.xbe" "Audio" "media" "z"))
(check "preorder, two sectors" (loop for i from 0 while (= (xdvd-entry 35 4096 i) 0) collect (name-now))
       '("music.wav" "track2.wav"))
(check "an empty directory's entries" (xdvd-entry 0 0 0) fmt-e-notfound)
(check "read across a sector" (list (xdvd-read 37 5000 2046 4 #x21000)
                                    (loop for i below 4 collect (mem-read 8 (+ #x21000 i))))
       (list 4 (list 254 255 0 1)))
(check "read at the end" (list (xdvd-read 37 5000 4998 10 #x21000) (mem-read 8 #x21001)) (list 2 (logand 4999 255)))
(check "read past the end" (xdvd-read 40 10 10 4 #x21000) 0)
(check "read a file" (progn (xdvd-read 41 3 0 3 #x21000) (loop for i below 3 collect (mem-read 8 (+ #x21000 i))))
       (list 97 98 99))
