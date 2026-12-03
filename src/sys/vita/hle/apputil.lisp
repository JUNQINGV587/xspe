;;;; apputil.lisp - SceAppUtil's save data, safe memory and add-on content; SceRegMgr; SceSysmodule.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Save data [VITAHEADERS psp2/apputil.h; SCARLETNX src/vita/hle/misc.c].
;;;; The game's files are its own in savedata0: (io.lisp: below the platform's
;;;; root, vita/ux0/user/00/savedata/<title ID>). A slot is the game's
;;;; description of a save (SceAppUtilSaveDataSlotParam, #x34C bytes: the
;;;; status, title, subtitle, detail, icon path, a user word, and the time it
;;;; changed at #x30C), kept in savedata0:sce_sys/slot<ID>.bin, apart from the
;;;; game's files, as ScarletNX keeps it; slots 0 to 255. DataSave writes
;;;; each SceAppUtilSaveDataFile (#x40 bytes: its path, buffer, size, offset
;;;; as 64 bits at #x10, mode at #x18: 0 a file's bytes, 1 the file cut after
;;;; them, 2 a directory), then the slot's parameters (the given ones, else
;;;; its own) with the time of the save. DataRemove removes each item (#x2C
;;;; bytes: the path, the mode at 4) and the slot unless the first item's mode
;;;; is 1 (keep it). A path without a device is below savedata0:. The quota is
;;;; a memory card's worth (64 MiB), none of it used. The safe memory (64 KiB
;;;; that a game keeps apart from its saves) is savedata0:sce_sys/safemem.bin;
;;;; a load of what was never saved gives zeros. Times are the RTC's (the
;;;; guest's clock, kernel.lisp).
;;;;
;;;; Add-on content is a folder ux0:addcont/<title ID>/<its 16-byte ID>: one
;;;; that is not there is not owned (sceAppUtilDrmOpen: ENOENT), as an online
;;;; pass is not on a console that never bought it.
;;;;
;;;; SceRegMgr: the system's registry, which a game reads for settings: every
;;;; key reads as 0 or empty, every write is taken and kept nowhere.
;;;; SceSysmodule: every system module is the HLE's, loaded when asked; its
;;;; state is kept for IsLoaded (SCE_SYSMODULE_ERROR_UNLOADED #x805A1001).

(in-package :sys.vita)

(defconstant +au-err-param+ #x80100600)
(defconstant +au-err-not-mounted+ #x80100604)
(defconstant +au-err-slot-exists+ #x80100640)
(defconstant +au-err-slot-not-found+ #x80100641)
(defconstant +au-err-no-space+ #x80100643)
(defconstant +slot-param-size+ #x34C)
(defconstant +save-slots+ 256)
(defconstant +safemem-size+ #x10000)

;;; ---- paths ---------------------------------------------------------------------------------------

(defun put-udec (ea x)
  "the decimal digits of X at EA -> how many"
  (declare (type u32 ea x))
  (let ((n 1) (v x))
    (declare (type u32 n v))
    (loop while (>= v 10) do (setq v (floor v 10) n (+ n 1)))
    (let ((v2 x))
      (declare (type u32 v2))
      (dotimes (i n)
        (mem-write 8 (+ ea (- n i 1)) (+ 48 (mod v2 10)))
        (setq v2 (floor v2 10))))
    n))

;; (with-guest-path (p) (part...) body): the guest path made of the parts (a string literal, (:guest EA) a
;; guest string, (:udec X)) in the staging area, as P; then its host path (io-path: *IO-LEN*, *IO-DEV*)
;; for BODY; the staging area as it was after
(defmacro with-guest-path ((g) parts &body body)
  (let ((top (gensym "TOP")) (n (gensym "N")))
    `(let* ((,top *stage-top*) (,g (stage-alloc 1024)) (,n 0))
       (declare (type u32 ,n))
       ,@(mapcar (lambda (part)
                   (cond ((stringp part) `(setq ,n (+ ,n (put-literal (+ ,g ,n) ,part))))
                         ((eq (first part) :guest)
                          `(let* ((s ,(second part)) (l (min (cstr-len s 900) (- 1000 ,n))))
                             (guest-move (+ ,g ,n) s l) (setq ,n (+ ,n l))))
                         ((eq (first part) :udec) `(setq ,n (+ ,n (put-udec (+ ,g ,n) ,(second part)))))
                         (t (error "with-guest-path: ~S" part))))
                 parts)
       (mem-write 8 (+ ,g ,n) 0)
       (let ((r (progn ,@body)))
         (setq *stage-top* ,top)
         r))))

(defun has-device-p (s)
  "1 when the guest path S names a device (a colon before any slash)"
  (declare (type u32 s))
  (let ((r 0) (i 0))
    (declare (type u32 r i))
    (loop (let ((c (mem-read 8 (+ s i))))
            (when (or (= c 0) (= c 47) (>= i 64)) (return))
            (when (= c 58) (setq r 1) (return))
            (setq i (+ i 1))))
    r))

(defun fs-write-at (hp n data size off truncate)
  "SIZE bytes at DATA into the host-fs file HP (N bytes) at OFF, made with its folders when missing,
   cut after them when TRUNCATE -> 1, or 0 when it can't be written"
  (declare (type u32 hp n data size truncate) (type u64 off))
  (fs-mkdirs hp n)
  (let ((h (host-fs-open hp n (if (= truncate 1) #o1102 #o102))))
    (if (< h 0)
        0
        (progn
          (host-fs-seek h (wrap 64 off) 0)
          (let ((w (if (= size 0) 0 (host-fs-write h data size))))
            (host-fs-close h)
            (if (= w size) 1 0))))))

(defun fs-read-at (hp n data size off)
  "SIZE bytes of the host-fs file HP at OFF into DATA, zeros past its end -> the bytes read, or -1 when
   there is no file"
  (declare (type u32 hp n data size) (type u64 off))
  (guest-zero data size)
  (let ((h (host-fs-open hp n 0)))
    (if (< h 0)
        -1
        (progn
          (host-fs-seek h (wrap 64 off) 0)
          (let ((r (host-fs-read h data size)))
            (host-fs-close h)
            (max 0 r))))))

;;; ---- slots -----------------------------------------------------------------------------------------

(defmacro with-slot-path ((id) &body body)
  `(with-guest-path (g) ("savedata0:sce_sys/slot" (:udec ,id) ".bin")
     (let ((g (io-path g))) (declare (ignorable g)) ,@body)))

(defun slot-read (id param)
  "slot ID's parameters into PARAM -> 1, or 0 when the game has not made it"
  (declare (type u32 id param))
  (if (>= id +save-slots+)
      0
      (let* ((top *stage-top*) (b (stage-alloc +slot-param-size+))
             (r (with-slot-path (id) (if (= (fs-read-at g *io-len* b +slot-param-size+ 0) +slot-param-size+) 1 0))))
        (when (= r 1) (guest-move param b +slot-param-size+))
        (setq *stage-top* top)
        r)))

(defun slot-write (id param)
  "slot ID's parameters from PARAM, with now as their time -> 1, or 0"
  (declare (type u32 id param))
  (rtc-write-date (+ param #x30C) (rtc-tick))
  (with-slot-path (id) (fs-write-at g *io-len* param +slot-param-size+ 0 1)))

(defun slot-exists-p (id)
  "1 when the game made slot ID (the save data dialog's isExist)"
  (declare (type u32 id))
  (let* ((top *stage-top*) (b (stage-alloc +slot-param-size+)) (r (slot-read id b)))
    (setq *stage-top* top)
    r))

(defvhle "sceAppUtilSaveDataSlotCreate" (id param)
  (cond ((or (>= id +save-slots+) (= param 0)) +au-err-param+)
        ((= (slot-exists-p id) 1) +au-err-slot-exists+)
        (t (let* ((top *stage-top*) (b (stage-alloc +slot-param-size+)))
             (guest-move b param +slot-param-size+)
             (let ((r (slot-write id b))) (setq *stage-top* top) (if (= r 1) 0 +au-err-no-space+))))))

(defvhle "sceAppUtilSaveDataSlotDelete" (id)
  (cond ((>= id +save-slots+) +au-err-param+)
        ((= (slot-exists-p id) 0) +au-err-slot-not-found+)
        (t (with-slot-path (id) (host-fs-unlink g *io-len*)) 0)))

(defvhle "sceAppUtilSaveDataSlotGetParam" (id param)
  (cond ((or (>= id +save-slots+) (= param 0)) +au-err-param+)
        ((= (slot-read id param) 0) +au-err-slot-not-found+)
        (t (mem-write 32 param 0 :le) 0)))                  ; the status: the slot is fine

(defvhle "sceAppUtilSaveDataSlotSetParam" (id param)
  (cond ((or (>= id +save-slots+) (= param 0)) +au-err-param+)
        ((= (slot-exists-p id) 0) +au-err-slot-not-found+)
        (t (let* ((top *stage-top*) (b (stage-alloc +slot-param-size+)))
             (guest-move b param +slot-param-size+)
             (let ((r (slot-write id b))) (setq *stage-top* top) (if (= r 1) 0 +au-err-no-space+))))))

;;; ---- the data ------------------------------------------------------------------------------------

;; the file's host path made from PATH (below savedata0: unless it names a device), as G
(defmacro with-save-path ((path) &body body)
  `(if (= (has-device-p ,path) 1)
       (with-guest-path (g) ((:guest ,path)) (let ((g (io-path g))) ,@body))
       (with-guest-path (g) ("savedata0:" (:guest ,path)) (let ((g (io-path g))) ,@body))))

(defun save-file (f)
  "one SceAppUtilSaveDataFile at F -> 1 when written"
  (declare (type u32 f))
  (let ((path (mem-read 32 f :le)) (buf (mem-read 32 (+ f 4) :le)) (size (mem-read 32 (+ f 8) :le))
        (off (mem-read 64 (+ f #x10) :le)) (mode (mem-read 32 (+ f #x18) :le)))
    (if (= path 0)
        0
        (with-save-path (path)
          (cond ((= *io-dev* 0) 0)                                  ; not into app0:
                ((= mode 2) (fs-mkdirs g *io-len*) (host-fs-mkdir g *io-len*) 1)
                (t (fs-write-at g *io-len* buf (if (= buf 0) 0 size) off (if (= mode 1) 1 0))))))))

(defvhle "sceAppUtilSaveDataDataSave" (slot files count point required)
  (let ((id (if (= slot 0) 0 (mem-read 32 slot :le))) (given (if (= slot 0) 0 (mem-read 32 (+ slot 4) :le)))
        (ok 1))
    (declare (type u32 ok))
    (if (or (>= id +save-slots+) (> count 1024))
        +au-err-param+
        (progn
          (unless (= required 0) (mem-write 32 required 0 :le))
          (dotimes (i count) (when (= ok 1) (setq ok (save-file (+ files (* i #x40))))))
          (cond ((= ok 0) +au-err-no-space+)
                ((= slot 0) 0)
                (t (let* ((top *stage-top*) (b (stage-alloc +slot-param-size+))
                          (have (if (= given 0) (slot-read id b) (progn (guest-move b given +slot-param-size+) 1)))
                          (r (if (= have 1) (slot-write id b) 1)))
                     (setq *stage-top* top)
                     (if (= r 1) 0 +au-err-no-space+))))))))

(defvhle "sceAppUtilSaveDataDataRemove" (slot items count)
  (if (or (and (/= slot 0) (>= (mem-read 32 slot :le) +save-slots+)) (> count 1024))
      +au-err-param+
      (progn
        (dotimes (i count)
          (let ((path (mem-read 32 (+ items (* i #x2C)) :le)))
            (unless (= path 0) (with-save-path (path) (if (= *io-dev* 0) 0 (host-fs-unlink g *io-len*))))))
        (when (and (/= slot 0) (or (= count 0) (/= (mem-read 32 (+ items 4) :le) 1)))
          (with-slot-path ((mem-read 32 slot :le)) (host-fs-unlink g *io-len*)))
        0)))

(defvhle "sceAppUtilSaveDataGetQuota" (quota used)
  (if (and (= quota 0) (= used 0))
      +au-err-param+
      (progn (unless (= quota 0) (mem-write 32 quota #x10000 :le))
             (unless (= used 0) (mem-write 32 used 0 :le))
             0)))
(defvhle "sceAppUtilSaveDataMount" () 0)
(defvhle "sceAppUtilSaveDataUmount" () 0)

(defun safemem (buf size off save)
  (declare (type u32 buf size save) (type u64 off))
  (if (or (= buf 0) (> off +safemem-size+) (> size (- +safemem-size+ off)))
      +au-err-param+
      (with-guest-path (g) ("savedata0:sce_sys/safemem.bin")
        (let ((g (io-path g)))
          (if (= save 1)
              (if (= (fs-write-at g *io-len* buf size off 0) 1) size +au-err-no-space+)
              (progn (fs-read-at g *io-len* buf size off) size))))))
(defvhle "sceAppUtilSaveSafeMemory" (buf size off) (safemem buf size off 1))
(defvhle "sceAppUtilLoadSafeMemory" (buf size off) (safemem buf size off 0))

;;; ---- add-on content ------------------------------------------------------------------------------

(defun addcont-p (id)
  "1 when the add-on of the guest ID string is installed: ux0:addcont/<title ID>/<ID> is a folder"
  (declare (type u32 id))
  (if (or (= id 0) (= (cstr-len id 17) 0) (= (cstr-len id 17) 17))
      0
      (let ((bad 0))
        (declare (type u32 bad))
        (dotimes (i (cstr-len id 16))
          (let ((c (mem-read 8 (+ id i)))) (when (or (= c 47) (= c 92) (= c 46) (= c 58)) (setq bad 1))))
        (if (= bad 1)
            0
            (with-guest-path (g) ("ux0:addcont/" (:guest +game-title+) "/" (:guest id))
              (let ((g (io-path g))) (if (= (host-fs-stat g *io-len*) +host-fs-isdir+) 1 0)))))))

(defvhle "sceAppUtilDrmOpen" (id)
  (cond ((= id 0) +au-err-param+) ((= (addcont-p id) 1) 0) (t (io-error 2))))
(defvhle "sceAppUtilDrmClose" (id)
  (cond ((= id 0) +au-err-param+) ((= (addcont-p id) 1) 0) (t +au-err-not-mounted+)))
(defvhle "sceAppUtilAddcontMount" (id)
  (cond ((= id 0) +au-err-param+) ((= (addcont-p id) 1) 0) (t (io-error 2))))
(defvhle "sceAppUtilAddcontUmount" () 0)

;; no application event came (sceAppUtilReceiveAppEvent says none): there is nothing to parse
(defvhle "sceAppUtilAppEventParseLiveArea" () +au-err-param+)
(defvhle "sceAppUtilAppEventParseNpBasicJoinablePresence" () +au-err-param+)
(defvhle "sceAppUtilAppEventParseNpAppDataMessage" () +au-err-param+)
(defvhle "sceAppUtilAppEventParseNearGift" () +au-err-param+)
(defvhle "sceAppUtilAppEventParseNpInviteMessage" () +au-err-param+)
(defvhle "sceAppUtilAppEventParseSessionInvitation" () +au-err-param+)
(defvhle "sceAppUtilAppEventParseGameCustomData" () +au-err-param+)
;; the store and the web browser are the system's applications, which this console does not have
(defvhle "sceAppUtilStoreBrowse" () +au-err-param+)
(defvhle "sceAppUtilLaunchWebBrowser" () +au-err-param+)
;; background downloads: none (SceAppUtilBgdlStatus zeroed)
(defvhle "sceAppUtilBgdlGetStatus" (out) (unless (= out 0) (guest-zero out 16)) 0)

;;; ---- SceRegMgr: every key reads as 0 or empty -------------------------------------------------------

(defvhle "sceRegMgrGetKeyInt" (category name out) (unless (= out 0) (mem-write 32 out 0 :le)) 0)
(defvhle "sceRegMgrGetKeyStr" (category name out size) (unless (or (= out 0) (= size 0)) (guest-zero out size)) 0)
(defvhle "sceRegMgrGetKeyBin" (category name out size) (unless (or (= out 0) (= size 0)) (guest-zero out size)) 0)
(defvhle "sceRegMgrSetKeyInt" () 0)
(defvhle "sceRegMgrSetKeyStr" () 0)
(defvhle "sceRegMgrSetKeyBin" () 0)
(defvhle "sceRegMgrGetRegVersion" (out) (unless (= out 0) (guest-zero out 4)) 0)
