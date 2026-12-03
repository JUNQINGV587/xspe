;;;; trophy.lisp - SceNpTrophy: the game's trophies, the console's own (no network), kept below ux0:.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; A context is a game's trophy set, named by its communication ID
;;;; (NPWR01234_00) [VITAHEADERS psp2/np/trophy.h; SCARLETNX
;;;; src/vita/hle/trophy.c]. Its trophies come from the trophy pack the game
;;;; ships, app0:sce_sys/trophy/<ID>/TROPHY.TRP (the update's over it): a
;;;; big-endian header (the magic #xDCA24D00, the entry count at 16, the
;;;; entry size at 20), then from #x40 its entries (a name of 32 bytes, the
;;;; offset and size as 64 bits), one of them TROPCONF.SFM, whose <trophy
;;;; id="N" ttype="P|G|S|B"> elements list the trophies and their grades.
;;;; What the player unlocked is kept on the memory card,
;;;; ux0:user/00/trophy/<ID>/unlocked.bin (the 128 trophies' bits, 16 bytes).
;;;; Unlocking the last trophy but the platinum unlocks the platinum too,
;;;; which the game is told; each unlock is said once (--log 1). Handles (for
;;;; the console's asynchronous calls, which finish at once here) are numbers.

(in-package :sys.vita)

(defconstant +tro-err-not-init+ #x80551601)
(defconstant +tro-err-already-init+ #x80551602)
(defconstant +tro-err-arg+ #x80551604)
(defconstant +tro-err-max+ #x80551606)
(defconstant +tro-err-handle+ #x80551608)
(defconstant +tro-err-context+ #x80551609)
(defconstant +tro-err-commid+ #x8055160A)
(defconstant +tro-err-id+ #x8055160E)
(defconstant +tro-err-unlocked+ #x8055160F)
(defconstant +tro-err-platinum+ #x80551610)
(defconstant +tro-err-exists+ #x80551616)
(defconstant +tro-err-no-trp+ #x80551619)
(defconstant +tro-err-trp-format+ #x8055161A)
(defconstant +tro-contexts+ 4)
(defconstant +tro-handles+ 16)
(defconstant +tro-names+ (+ +kdata-base+ #x100000))   ; each context's communication ID, 16 bytes

(declaim (type u32 *tro-init*) (type (simple-array u32 (4)) *tro-used* *tro-count* *tro-platinum*)
         (type (simple-array u8 (512)) *tro-grade*) (type (simple-array u32 (16)) *tro-unlocked* *tro-handle*))
(defparameter *tro-init* 0)
(defparameter *tro-used* (make-array 4 :element-type 'u32 :initial-element 0))
(defparameter *tro-count* (make-array 4 :element-type 'u32 :initial-element 0))
(defparameter *tro-platinum* (make-array 4 :element-type 'u32 :initial-element 0))
(defparameter *tro-grade* (make-array 512 :element-type 'u8 :initial-element 0))     ; 1 P, 2 G, 3 S, 4 B; 0 none
(defparameter *tro-unlocked* (make-array 16 :element-type 'u32 :initial-element 0))  ; 4 words a context
(defparameter *tro-handle* (make-array 16 :element-type 'u32 :initial-element 0))

(defun tro-name (c) (declare (type u32 c)) (+ +tro-names+ (* 16 c)))

;;; ---- the trophy pack ----------------------------------------------------------------------------

(defun attr-value (at end name-ea name-len)
  "the decimal value of the attribute NAME (NAME-LEN bytes at NAME-EA) in the element [AT, END), or its
   first byte when it is not a digit (shifted up 16); #xFFFFFFFF when it has none"
  (declare (type u32 at end name-ea name-len))
  (let ((r #xFFFFFFFF))
    (declare (type u32 r))
    (loop for q from at below (- end name-len 2)
          do (when (and (= r #xFFFFFFFF) (= (mem-read 8 (- q 1)) 32)
                        (= (str-cmp q name-ea name-len 0) 0)
                        (= (mem-read 8 (+ q name-len)) 61) (= (mem-read 8 (+ q name-len 1)) 34))
               (let ((v (+ q name-len 2)) (n 0))
                 (declare (type u32 n))
                 (if (and (>= (mem-read 8 v) 48) (<= (mem-read 8 v) 57))
                     (progn (loop while (and (>= (mem-read 8 v) 48) (<= (mem-read 8 v) 57) (< n 100000))
                                  do (setq n (+ (* n 10) (- (mem-read 8 v) 48)) v (+ v 1)))
                            (setq r n))
                     (setq r (ash (mem-read 8 v) 16))))))
    r))

(defun tro-conf (c x len)
  "context C's trophies from the TROPCONF.SFM of LEN bytes at X -> 0 or an error"
  (declare (type u32 c x len))
  (let* ((top *stage-top*) (names (stage-alloc 16)) (end (+ x len)))
    (put-literal names "id")
    (put-literal (+ names 4) "ttype")
    (setf (aref *tro-platinum* c) #xFFFFFFFF (aref *tro-count* c) 0)
    (let ((q x))
      (declare (type u32 q))
      (loop while (< (+ q 8) end) do
        (if (bytes= q "<trophy ")
            (let ((close q))
              (declare (type u32 close))
              (loop while (and (< close end) (/= (mem-read 8 close) 62)) do (setq close (+ close 1)))
              (let ((id (attr-value (+ q 7) close names 2)) (ty (attr-value (+ q 7) close (+ names 4) 5)))
                (when (and (< id 128) (/= ty #xFFFFFFFF) (= (aref *tro-grade* (+ (* c 128) id)) 0))
                  (let ((g (case (ash ty -16) (80 1) (71 2) (83 3) (t 4))))
                    (setf (aref *tro-grade* (+ (* c 128) id)) g (aref *tro-count* c) (+ (aref *tro-count* c) 1))
                    (when (= g 1) (setf (aref *tro-platinum* c) id)))))
              (setq q close))
            (setq q (+ q 1)))))
    (setq *stage-top* top)
    (if (= (aref *tro-count* c) 0) +tro-err-trp-format+ 0)))

(defun tro-pack (c)
  "context C's trophies from its TROPHY.TRP -> 0 or an error"
  (declare (type u32 c))
  (let* ((top *stage-top*) (rel (stage-alloc 64)) (n (put-literal rel "sce_sys/trophy/")) (r +tro-err-no-trp+))
    (declare (type u32 r))
    (guest-move (+ rel n) (tro-name c) 12)
    (put-literal (+ rel n 12) "/TROPHY.TRP")
    (let* ((p (game-file rel (+ n 23))) (h (host-file-open p *game-path-len*)))
      (when (>= h 0)
        (let ((hd (stage-alloc #x40)) (size (max 0 (host-file-size h))))
          (setq r +tro-err-trp-format+)
          (when (and (= (host-file-read h 0 hd #x40) #x40) (= (mem-read 32 hd :be) #xDCA24D00))
            (let ((entries (mem-read 32 (+ hd 16) :be)) (esize (mem-read 32 (+ hd 20) :be)) (e (stage-alloc 64)))
              (when (and (>= esize 48) (<= entries 4096))
                (dotimes (i entries)
                  (when (and (= r +tro-err-trp-format+)
                             (= (host-file-read h (+ #x40 (* i esize)) e 48) 48) (bytes= e "TROPCONF.SFM"))
                    (let ((at (mem-read 64 (+ e 32) :be)) (len (mem-read 64 (+ e 40) :be)))
                      (when (and (< len #x100000) (<= (+ at len) size))
                        (let ((x (stage-alloc (wrap 32 len))))
                          (when (= (host-file-read h at x (wrap 32 len)) len)
                            (setq r (tro-conf c x (wrap 32 len))))))))))))
          (host-file-close h))))
    (setq *stage-top* top)
    r))

;;; ---- what the player unlocked -----------------------------------------------------------------------

(defmacro with-record-path ((c) &body body)
  `(with-guest-path (g) ("ux0:user/00/trophy/" (:guest (tro-name ,c)) "/unlocked.bin")
     (let ((g (io-path g))) ,@body)))

(defun tro-record (c save)
  "context C's unlocked trophies from (SAVE 0) or to (1) the memory card"
  (declare (type u32 c save))
  (let* ((top *stage-top*) (b (stage-alloc 16)))
    (if (= save 1)
        (progn (dotimes (i 4) (mem-write 32 (+ b (* 4 i)) (aref *tro-unlocked* (+ (* c 4) i)) :le))
               (with-record-path (c) (fs-write-at g *io-len* b 16 0 1)))
        (with-record-path (c)
          (when (= (fs-read-at g *io-len* b 16 0) 16)
            (dotimes (i 4) (setf (aref *tro-unlocked* (+ (* c 4) i)) (mem-read 32 (+ b (* 4 i)) :le))))))
    (setq *stage-top* top)
    nil))

(defun tro-unlocked-p (c id)
  (declare (type u32 c id))
  (logbitp (logand id 31) (aref *tro-unlocked* (+ (* c 4) (ash id -5)))))
(defun tro-unlock (c id)
  (declare (type u32 c id))
  (let ((w (+ (* c 4) (ash id -5))))
    (setf (aref *tro-unlocked* w) (logior (aref *tro-unlocked* w) (ash 1 (logand id 31)))))
  (host-write-string "vita: trophy ") (host-write-udec id) (host-write-string " of ")
  (host-write-bytes (tro-name c) 12)
  (say 1 " unlocked")
  nil)

;;; ---- the calls -----------------------------------------------------------------------------------------

(defvhle "sceNpTrophyInit" ()
  (if (= *tro-init* 1) +tro-err-already-init+ (progn (setq *tro-init* 1) 0)))
(defvhle "sceNpTrophyTerm" ()
  (if (= *tro-init* 0)
      +tro-err-not-init+
      (progn (setq *tro-init* 0)
             (dotimes (i 4) (setf (aref *tro-used* i) 0))
             (dotimes (i 16) (setf (aref *tro-handle* i) 0))
             0)))

(defun context-of (h) (declare (type u32 h)) (if (and (>= h 1) (<= h 4) (= (aref *tro-used* (- h 1)) 1)) (- h 1) 4))

;; sceNpTrophyCreateContext(context*, SceNpCommunicationId* (9 characters, a NUL, the number), sign, options)
(defvhle "sceNpTrophyCreateContext" (out commid)
  (cond ((= *tro-init* 0) +tro-err-not-init+)
        ((or (= out 0) (= commid 0)) +tro-err-arg+)
        ((or (> (mem-read 8 (+ commid 10)) 99) (/= (cstr-len commid 9) 9)) +tro-err-commid+)
        (t
         (let ((c 4) (dup 0) (top *stage-top*) (nm (stage-alloc 16)))
           (declare (type u32 c dup))
           (guest-move nm commid 9)
           (mem-write 8 (+ nm 9) 95)
           (mem-write 8 (+ nm 10) (+ 48 (floor (mem-read 8 (+ commid 10)) 10)))
           (mem-write 8 (+ nm 11) (+ 48 (mod (mem-read 8 (+ commid 10)) 10)))
           (mem-write 8 (+ nm 12) 0)
           (dotimes (i 4)
             (if (= (aref *tro-used* i) 1)
                 (when (= (str-cmp (tro-name i) nm 12 0) 0) (setq dup 1))
                 (when (= c 4) (setq c i))))
           (let ((r (cond ((= dup 1) +tro-err-exists+)
                          ((= c 4) +tro-err-max+)
                          (t (guest-move (tro-name c) nm 13)
                             (dotimes (i 128) (setf (aref *tro-grade* (+ (* c 128) i)) 0))
                             (dotimes (i 4) (setf (aref *tro-unlocked* (+ (* c 4) i)) 0))
                             (let ((e (tro-pack c)))
                               (when (= e 0)
                                 (tro-record c 0)
                                 (setf (aref *tro-used* c) 1)
                                 (mem-write 32 out (+ c 1) :le))
                               e)))))
             (setq *stage-top* top)
             r)))))

(defvhle "sceNpTrophyDestroyContext" (h)
  (let ((c (context-of h))) (if (= c 4) +tro-err-context+ (progn (setf (aref *tro-used* c) 0) 0))))

(defvhle "sceNpTrophyCreateHandle" (out)
  (cond ((= *tro-init* 0) +tro-err-not-init+)
        ((= out 0) +tro-err-arg+)
        (t (let ((h 16))
             (declare (type u32 h))
             (dotimes (i 16) (when (and (= h 16) (= (aref *tro-handle* i) 0)) (setq h i)))
             (if (= h 16)
                 +tro-err-max+
                 (progn (setf (aref *tro-handle* h) 1) (mem-write 32 out (+ h 1) :le) 0))))))
(defvhle "sceNpTrophyDestroyHandle" (h)
  (if (or (< h 1) (> h 16) (= (aref *tro-handle* (- h 1)) 0))
      +tro-err-handle+
      (progn (setf (aref *tro-handle* (- h 1)) 0) 0)))
(defvhle "sceNpTrophyAbortHandle" (h) (if (or (< h 1) (> h 16)) +tro-err-handle+ 0))

;; sceNpTrophyGetTrophyUnlockState(context, handle, SceNpTrophyFlagArray* (128 bits), count*)
(defvhle "sceNpTrophyGetTrophyUnlockState" (h handle flags count)
  (let ((c (context-of h)))
    (cond ((= *tro-init* 0) +tro-err-not-init+)
          ((or (= flags 0) (= count 0)) +tro-err-arg+)
          ((= c 4) +tro-err-context+)
          (t (dotimes (i 4) (mem-write 32 (+ flags (* 4 i)) (aref *tro-unlocked* (+ (* c 4) i)) :le))
             (mem-write 32 count (aref *tro-count* c) :le)
             0))))

;; sceNpTrophyUnlockTrophy(context, handle, trophy, platinum*)
(defvhle "sceNpTrophyUnlockTrophy" (h handle id out)
  (let ((c (context-of h)))
    (cond ((= *tro-init* 0) +tro-err-not-init+)
          ((>= id 128) +tro-err-id+)
          ((= c 4) +tro-err-context+)
          ((= (aref *tro-grade* (+ (* c 128) id)) 0) +tro-err-id+)
          ((= (aref *tro-grade* (+ (* c 128) id)) 1) +tro-err-platinum+)
          ((tro-unlocked-p c id) +tro-err-unlocked+)
          (t
           (tro-unlock c id)
           (let ((plat #xFFFFFFFF) (p (aref *tro-platinum* c)) (all 1))
             (declare (type u32 plat all))
             (when (and (/= p #xFFFFFFFF) (not (tro-unlocked-p c p)))
               (dotimes (i 128)
                 (when (and (/= (aref *tro-grade* (+ (* c 128) i)) 0) (/= i p) (not (tro-unlocked-p c i))) (setq all 0)))
               (when (= all 1) (tro-unlock c p) (setq plat p)))
             (unless (= out 0) (mem-write 32 out plat :le))
             (tro-record c 1)
             0)))))
