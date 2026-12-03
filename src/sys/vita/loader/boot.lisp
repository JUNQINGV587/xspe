;;;; boot.lisp - a game: its eboot.bin, the modules it ships, linked; app0: over the game and its update.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; (vita-load-game app app-len patch patch-len): APP (APP-LEN bytes, a host
;;;; path in guest memory) is a game's folder as the console keeps it
;;;; (ux0:app/<title ID>: eboot.bin, sce_module/, sce_sys/), PATCH (PATCH-LEN,
;;;; 0 for none) its update's (ux0:patch/<title ID>), whose files app0: shows
;;;; over the game's: the update's eboot.bin and sce_module/ are the ones
;;;; loaded when it has them [SCARLETNX docs/platforms/vita/README.md]. With
;;;; no PATCH given and APP of the form .../app/<title ID>, the update is
;;;; looked for at .../patch/<title ID>. Nothing is copied: the files are read
;;;; in place, one at a time, into lib's staging area.
;;;;
;;;; The eboot is module 0; the modules the game ships that the console loads
;;;; with it, its C library and its file and thread libraries (sce_module/
;;;; libc.suprx, libfios2.suprx, libult.suprx, libsmart.suprx), follow, each in
;;;; its slot from +MODULE-BASE+ [SCARLETNX src/vita/runtime/main.c, play];
;;;; then every import is bound (link.lisp) and the loader says what it found:
;;;;
;;;;   vita: module 0 LBP2_Final at 81000000-81BDE0C7 start 81006E8D
;;;;   vita: 4 modules, 2190 exports; imports: 150 from modules, 480 HLE, 300 unknown (290 functions); ...
;;;;
;;;; -> FMT-OK or an error.

(in-package :sys.vita)

;; the game's folders, kept in the kernel's data for app0: (hle/io.lisp): the game's, its update's (length
;; 0: none), and its title ID (from the update's sce_sys/param.sfo, else the game's, else the folder's name)
(defconstant +game-app+ (+ +kdata-base+ #x1000))
(defconstant +game-patch+ (+ +kdata-base+ #x1800))
(defconstant +game-title+ (+ +kdata-base+ #x2000))
(declaim (type u32 *game-app-len* *game-patch-len* *game-title-len*))
(defparameter *game-app-len* 0)
(defparameter *game-patch-len* 0)
(defparameter *game-title-len* 0)

(defun path-with (dir len name name-len)
  "DIR (LEN bytes) / the NAME-LEN bytes at NAME, in the staging area -> its address"
  (declare (type u32 dir len name name-len))
  (let ((p (stage-alloc (+ len name-len 2))))
    (guest-move p dir len)
    (mem-write 8 (+ p len) 47)
    (guest-move (+ p len 1) name name-len)
    p))

(defun host-file-p (path len)
  "1 when the host file named by the LEN bytes at PATH can be opened"
  (declare (type u32 path len))
  (let ((h (host-file-open path len)))
    (if (< h 0) 0 (progn (host-file-close h) 1))))

(declaim (type u32 *game-path-len*))
(defparameter *game-path-len* 0)

(defun game-file (name name-len)
  "the host path of the game's NAME (NAME-LEN bytes at NAME): the update's when it has it -> its
   address in the staging area (length: *GAME-PATH-LEN*)"
  (declare (type u32 name name-len))
  (let ((p (if (= *game-patch-len* 0) 0 (path-with +game-patch+ *game-patch-len* name name-len))))
    (declare (type u32 p))
    (if (and (/= p 0) (= (host-file-p p (+ *game-patch-len* name-len 1)) 1))
        (progn (setq *game-path-len* (+ *game-patch-len* name-len 1)) p)
        (progn (setq *game-path-len* (+ *game-app-len* name-len 1))
               (path-with +game-app+ *game-app-len* name name-len)))))

(defun module-say (m)
  (declare (type u32 m))
  (say 1 "vita: module " (udec m) " " (text (aref *mod-name* m) (cstr-len (aref *mod-name* m) 27))
       " at " (hex (aref *mod-base* m) 8) "-" (hex (aref *mod-end* m) 8) " start " (hex (aref *mod-start* m) 8)
       " type " (hex (aref *mod-type* m) 4) " exports " (udec (aref *mod-exp-count* m))
       " tls " (hex (aref *mod-tls-memsz* m) 1)))

(defun load-shipped (slot name name-len)
  "the game's sce_module/<NAME> when it ships it, at its slot"
  (declare (type u32 slot name name-len))
  (let* ((rel (stage-alloc (+ name-len 16))) (n (put-literal rel "sce_module/")))
    (guest-move (+ rel n) name name-len)
    (let ((p (game-file rel (+ n name-len))))
      (when (= (host-file-p p *game-path-len*) 1)
        (let ((m (module-load p *game-path-len* (+ +module-base+ (* slot +module-slot+)))))
          (if (>= m 0)
              (module-say (wrap 32 m))
              (progn (host-write-string "vita: ") (host-write-bytes p *game-path-len*)
                     (say 0 " can't be loaded (" (dec m) ")"))))))
    nil))

(defun module-load-late (path len)
  "load the module in the host file named by the LEN bytes at PATH after the start, at the first free
   slot, and bind it (link-late) -> its index, or a negative FMT-E- code"
  (declare (type u32 path len))
  (let ((slot 15))
    (declare (type u32 slot))
    (dotimes (k 15)
      (let ((s (- 14 k)) (free 1))
        (declare (type u32 s free))
        (dotimes (m *mod-count*)
          (let ((b (aref *mod-base* m)))
            (when (and (>= b (+ +module-base+ (* s +module-slot+))) (< b (+ +module-base+ (* (+ s 1) +module-slot+))))
              (setq free 0))))
        (when (= free 1) (setq slot s))))
    (if (= slot 15)
        fmt-e-space
        (let ((m (module-load path len (+ +module-base+ (* slot +module-slot+)))))
          (when (>= m 0)
            (module-say (wrap 32 m))
            (when (/= (link-late (wrap 32 m)) fmt-ok) (setq m fmt-e-format)))
          m))))

(defun update-guess (app len)
  "with no update given: .../patch/<title ID> beside a game at .../app/<title ID>, when it has an
   eboot.bin -> sets *GAME-PATCH-LEN*"
  (declare (type u32 app len))
  (let ((at 0))
    (declare (type u32 at))
    ;; the last "/app/" in the path
    (dotimes (i len)
      (when (and (<= (+ i 5) len) (bytes= (+ app i) "/app/")) (setq at (+ i 1))))
    (when (/= at 0)
      (guest-move +game-patch+ app at)
      (put-literal (+ +game-patch+ at) "patch")
      (guest-move (+ +game-patch+ at 5) (+ app at 3) (- len at 3))
      (let* ((plen (+ len 2)) (name (stage-alloc 16)) (k (put-literal name "eboot.bin")))
        (when (= (host-file-p (path-with +game-patch+ plen name k) (+ plen k 1)) 1)
          (setq *game-patch-len* plen))))
    nil))

(defun sfo-title (path len)
  "the TITLE_ID of the param.sfo at PATH -> 1 with it at +GAME-TITLE+, 0 when there is none. An SFO:
   \"\\0PSF\", its key table's offset at 8, data table's at 12, the count at 16, then 16 bytes an entry
   (key offset, format, length, room, data offset) [VITADEVWIKI \"System File Object (SFO) (PSF)\"]"
  (declare (type u32 path len))
  (let ((f (file-read-stage path len)) (r 0))
    (declare (type u32 r))
    (when (and (/= f 0) (>= *img-size* 20) (= (mem-read 32 f :be) #x00505346))
      (let ((keys (+ f (mem-read 32 (+ f 8) :le))) (data (+ f (mem-read 32 (+ f 12) :le))))
        (dotimes (i (mem-read 32 (+ f 16) :le))
          (let ((e (+ f 20 (* 16 i))))
            (when (and (= r 0) (bytes= (+ keys (mem-read 16 e :le)) "TITLE_ID"))
              (let ((v (+ data (mem-read 32 (+ e 12) :le))))
                (setq *game-title-len* (min 15 (cstr-len v 15)))
                (guest-move +game-title+ v *game-title-len*)
                (mem-write 8 (+ +game-title+ *game-title-len*) 0)
                (setq r 1)))))))
    r))

(defun title-id ()
  "the game's title ID (+GAME-TITLE+): its param.sfo's, else its folder's name"
  (let* ((rel (stage-alloc 32)) (n (put-literal rel "sce_sys/param.sfo")) (p (game-file rel n)))
    (when (= (sfo-title p *game-path-len*) 0)
      (let ((at 0))
        (declare (type u32 at))
        (dotimes (i *game-app-len*) (when (= (mem-read 8 (+ +game-app+ i)) 47) (setq at (+ i 1))))
        (setq *game-title-len* (min 15 (- *game-app-len* at)))
        (guest-move +game-title+ (+ +game-app+ at) *game-title-len*)
        (mem-write 8 (+ +game-title+ *game-title-len*) 0))))
  nil)

(defun vita-load-game (app app-len patch patch-len)
  (declare (type u32 app app-len patch patch-len))
  (module-reset)
  ;; the folders, without a trailing slash
  (loop while (and (> app-len 1) (= (mem-read 8 (+ app (- app-len 1))) 47)) do (setq app-len (- app-len 1)))
  (loop while (and (> patch-len 1) (= (mem-read 8 (+ patch (- patch-len 1))) 47)) do (setq patch-len (- patch-len 1)))
  (setq *game-app-len* (min app-len 2000) *game-patch-len* 0)
  (guest-move +game-app+ app *game-app-len*)
  (if (/= patch-len 0)
      (progn (setq *game-patch-len* (min patch-len 2000)) (guest-move +game-patch+ patch *game-patch-len*))
      (update-guess app *game-app-len*))
  (title-id)
  (host-write-string "vita: game ") (host-write-bytes +game-title+ *game-title-len*)
  (host-write-string " at ") (host-write-bytes +game-app+ *game-app-len*)
  (when (/= *game-patch-len* 0)
    (host-write-string ", update at ") (host-write-bytes +game-patch+ *game-patch-len*))
  (host-newline)
  (let* ((rel (stage-alloc 16)) (n (put-literal rel "eboot.bin")) (p (game-file rel n))
         (r (module-load p *game-path-len* +eboot-base+)))
    (declare (type (signed-byte 32) r))
    (if (< r 0)
        (progn (say 0 "vita: eboot.bin can't be loaded (" (dec r) ")") r)
        (let ((name (stage-alloc 32)))
          (module-say 0)
          (load-shipped 0 name (put-literal name "libc.suprx"))
          (load-shipped 1 name (put-literal name "libfios2.suprx"))
          (load-shipped 2 name (put-literal name "libult.suprx"))
          (load-shipped 3 name (put-literal name "libsmart.suprx"))
          (let ((l (link-all)))
            (say 1 "vita: " (udec *mod-count*) " modules, " (udec *exp-count*) " exports, " (udec *rel-count*)
                 " relocations; imports: " (udec *link-lle*) " from modules, " (udec *link-hle*) " HLE, "
                 (udec *link-unknown*) " unknown (" (udec *unk-count*) " functions); variables: " (udec *var-lle*)
                 " from modules, " (udec *var-hle*) " HLE, " (udec *var-unknown*) " unknown; image hash "
                 (hex *load-hash* 8))
            l)))))
