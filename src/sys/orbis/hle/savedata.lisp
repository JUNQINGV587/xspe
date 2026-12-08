;;;; savedata.lisp - save data (libSceSaveData) and its dialog (libSceSaveDataDialog).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; A game's save data is a set of directories it names (a dirName of at
;;;; most 32 bytes), each mounted at "/savedataN" while the game reads and
;;;; writes its files there with the kernel's file calls. Here a save data
;;;; directory is the host directory ps4/savedata/1/<TITLE_ID>/<dirName> of
;;;; the platform's file system root (KIT_FS_ROOT, default ./kit-fs; the
;;;; title id from the game's sce_sys/param.sfo, or the game directory's
;;;; name when it has none), made when the game mounts
;;;; it with a create mode; kernel.lisp's "/savedataN" descriptors read and
;;;; write it in place. Blocks and free space are not counted (a mount never
;;;; runs out of room), the save data parameters (title, detail, icon) are
;;;; kept nowhere, and nothing is ever corrupted or backed up.
;;;;
;;;; The dialog has no picture: it is answered at once. A list, message or
;;;; error dialog finishes at its first status update after it opens, with
;;;; its first button (OK or YES) pressed and the first save data listed
;;;; chosen; a progress bar runs until the game closes it.
;;;;
;;;; Structures, mount modes, statuses, results and error codes as shadPS4's
;;;; src/core/libraries/save_data (savedata.cpp, savedata.h,
;;;; savedata_error.h, dialog/savedatadialog.cpp, dialog/savedatadialog_ui.h)
;;;; and src/core/libraries/system/commondialog.h declare them [SHADPS4];
;;;; param.sfo's layout (PSF: a key table and a data table) as the PS3's
;;;; (src/sys/ps3/loader/psf.lisp).

(in-package :sys.orbis)

(defconstant +sd-error-parameter+ #x809F0000)
(defconstant +sd-error-busy+ #x809F0003)
(defconstant +sd-error-not-mounted+ #x809F0004)
(defconstant +sd-error-exists+ #x809F0007)
(defconstant +sd-error-not-found+ #x809F0008)
(defconstant +sd-error-mount-full+ #x809F0009)
(defconstant +sd-mode-create+ 4)
(defconstant +sd-mode-create2+ #x20)

;;; ---- the title id ------------------------------------------------------------------------------

(declaim (type (simple-array u8 (16)) *title-id*) (type u32 *title-id-len*))
(defparameter *title-id* (make-array 16 :element-type 'u8 :initial-element 0))
(defparameter *title-id-len* 0)

(defun title-id-load ()
  "*TITLE-ID* from /app0/sce_sys/param.sfo's TITLE_ID, once; without one, the game directory's name"
  (when (= *title-id-len* 0)
    (let* ((top *stage-top*) (name (stage-alloc 64)) (buf (stage-alloc #x10000)))
      (mem-write 8 (+ name (put-literal name "/app0/sce_sys/param.sfo")) 0)
      (let ((fd (file-open name 0)))
        (when (>= fd 0)
          (let ((n (file-read fd buf #x10000 0)))
            (fd-close fd)
            (when (and (>= n 20) (= (mem-read 32 buf :le) #x46535000))
              (let ((keys (+ buf (mem-read 32 (+ buf 8) :le))) (data (+ buf (mem-read 32 (+ buf 12) :le)))
                    (count (min 256 (mem-read 32 (+ buf 16) :le))))
                (dotimes (i count)
                  (let ((e (+ buf 20 (* 16 i))))
                    (when (bytes= (+ keys (mem-read 16 e :le)) "TITLE_ID")
                      (let ((v (+ data (mem-read 32 (+ e 12) :le))))
                        (setq *title-id-len* (min 16 (cstr-len (wrap 32 v) 16)))
                        (dotimes (k *title-id-len*) (setf (aref *title-id* k) (mem-read 8 (+ v k)))))))))))))
      ;; without one, the game directory's name (its first 16 bytes)
      (when (= *title-id-len* 0)
        (let ((s 0))
          (declare (type u32 s))
          (dotimes (i *game-dir-len*) (when (= (mem-read 8 (+ *game-dir* i)) 47) (setq s (+ i 1))))
          (setq *title-id-len* (min 16 (- *game-dir-len* s)))
          (dotimes (k *title-id-len*) (setf (aref *title-id* k) (mem-read 8 (+ *game-dir* s k))))))
      (setq *stage-top* top)))
  nil)

(defun sd-root (buf)
  "\"/ps4/savedata/1/<title id>\" at BUF, each directory made -> its length"
  (declare (type u64 buf))
  (title-id-load)
  (let ((n (put-literal buf "/ps4")))
    (host-fs-mkdir (wrap 32 buf) n)
    (setq n (+ n (put-literal (+ buf n) "/savedata")))
    (host-fs-mkdir (wrap 32 buf) n)
    (setq n (+ n (put-literal (+ buf n) "/1/")))
    (host-fs-mkdir (wrap 32 buf) (- n 1))
    (dotimes (k *title-id-len*) (mem-write 8 (+ buf n k) (aref *title-id* k)))
    (setq n (+ n *title-id-len*))
    (host-fs-mkdir (wrap 32 buf) n)
    n))

(defun sd-dir-path (buf dirname)
  "the host-fs path of save data DIRNAME (a guest SceSaveDataDirName) at BUF -> its length"
  (declare (type u64 buf dirname))
  (let* ((n (sd-root buf)) (k (cstr-len (wrap 32 dirname) 32)))
    (mem-write 8 (+ buf n) 47)
    (guest-move (+ buf n 1) (wrap 32 dirname) k)
    (+ n 1 k)))

;;; ---- mounts ---------------------------------------------------------------------------------------

(defun sd-mount-name (out n)
  "\"/savedataN\" (SceSaveDataMountPoint, 16 bytes) at OUT"
  (declare (type u64 out) (type u32 n))
  (guest-zero (wrap 32 out) 16)
  (let ((k (put-literal out "/savedata")))
    (if (>= n 10)
        (progn (mem-write 8 (+ out k) (+ 48 (floor n 10))) (mem-write 8 (+ out k 1) (+ 48 (mod n 10))))
        (mem-write 8 (+ out k) (+ 48 n))))
  nil)

;; SceSaveDataMount2: userId (s32) at 0, dirName* at 8, blocks (u64) at 16, mountMode (u32) at 24.
;; SceSaveDataMountResult: mountPoint[16] at 0, requiredBlocks (u64) at 16, mountStatus (u32: 1
;; created) at 28
(defhle "libSceSaveData" "sceSaveDataMount2" (mount result)
  (let* ((dirname (if (= mount 0) 0 (mem-read 64 (+ mount 8) :le)))
         (mode (if (= mount 0) 0 (mem-read 32 (+ mount 24) :le)))
         (top *stage-top*) (buf (stage-alloc 512)) (slot -1) (busy 0) (r 0))
    (declare (type (signed-byte 32) slot) (type u32 busy) (type u64 r))
    (if (or (= dirname 0) (= result 0))
        (setq r +sd-error-parameter+)
        (let* ((len (sd-dir-path buf dirname)) (s (host-fs-stat (wrap 32 buf) len))
               (exists (= s +host-fs-isdir+)))
          ;; the first free mount, and whether this directory is mounted already
          (dotimes (i +max-mounts+)
            (if (= (aref *mount-len* i) 0)
                (when (< slot 0) (setq slot i))
                (when (and (= (aref *mount-len* i) len)
                           (let ((same 1))
                             (declare (type u32 same))
                             (dotimes (k len)
                               (when (/= (aref *mount-path* (+ (* 256 i) k)) (mem-read 8 (+ buf k))) (setq same 0)))
                             (= same 1)))
                  (setq busy 1))))
          (cond ((= busy 1) (setq r +sd-error-busy+))
                ((< slot 0) (setq r +sd-error-mount-full+))
                ((and exists (logbitp 2 mode)) (setq r +sd-error-exists+))
                ((and (not exists) (= (logand mode (logior +sd-mode-create+ +sd-mode-create2+)) 0))
                 (setq r +sd-error-not-found+))
                (t
                 (unless exists (host-fs-mkdir (wrap 32 buf) len))
                 (mount-set (wrap 32 slot) buf len)
                 (guest-zero (wrap 32 result) 64)
                 (sd-mount-name result (wrap 32 slot))
                 (when (and (not exists) (logbitp 5 mode)) (mem-write 32 (+ result 28) 1 :le))
                 (say 2 "savedata: mount " (text (wrap 32 buf) len) " at /savedata" (udec slot))
                 (setq r 0)))))
    (setq *stage-top* top)
    r))

(defun sd-umount (mp)
  "unmount the mount point named at MP (a SceSaveDataMountPoint) -> 0 or an error"
  (declare (type u64 mp))
  (let ((n (if (= mp 0) -1 (mount-of mp))))
    (if (or (< n 0) (= n +data-mount+))
        (if (= mp 0) +sd-error-parameter+ +sd-error-not-mounted+)
        (progn (setf (aref *mount-len* n) 0) 0))))
(defhle "libSceSaveData" "sceSaveDataUmount" (mp) (sd-umount mp))
(defhle "libSceSaveData" "sceSaveDataUmount2" (mode mp) (sd-umount mp))
(defhle "libSceSaveData" "sceSaveDataUmountWithBackup" (mp) (sd-umount mp))

(defhle "libSceSaveData" "sceSaveDataInitialize" (param) 0)
(defhle "libSceSaveData" "sceSaveDataInitialize2" (param) 0)
(defhle "libSceSaveData" "sceSaveDataInitialize3" (param) 0)
(defhle "libSceSaveData" "sceSaveDataTerminate" () 0)
;; the parameters and the icon are kept nowhere
(defhle "libSceSaveData" "sceSaveDataSetParam" (mp type buf size) 0)
(defhle "libSceSaveData" "sceSaveDataSaveIcon" (mp icon) 0)

;;; ---- searching ------------------------------------------------------------------------------------
;;; The names (at most 64) of the title's save data directories, matched against the condition's
;;; pattern ('%' any characters, '_' one; no case), sorted by name, ascending or descending.

(declaim (type (simple-array u8 (2048)) *sd-names*) (type (simple-array u32 (64)) *sd-name-len*))
(defparameter *sd-names* (make-array 2048 :element-type 'u8 :initial-element 0))
(defparameter *sd-name-len* (make-array 64 :element-type 'u32 :initial-element 0))

(defun lower (c) (declare (type u32 c)) (if (and (>= c 65) (<= c 90)) (+ c 32) c))

(defun sd-match (i pat plen)
  "whether name I of *SD-NAMES* matches the PLEN-byte pattern at guest PAT (a glob with a star's
   backtracking)"
  (declare (type u32 i plen) (type u64 pat))
  (let ((s 0) (p 0) (star -1) (mark 0) (n (aref *sd-name-len* i)) (ok 1) (done 0))
    (declare (type u32 s p mark n ok done) (type (signed-byte 32) star))
    (loop while (and (= done 0) (< s n))
          do (let ((pc (if (< p plen) (lower (mem-read 8 (+ pat p))) 0))
                   (sc (lower (aref *sd-names* (+ (* 32 i) s)))))
               (cond ((and (< p plen) (= pc 37)) (setq star p mark s p (+ p 1)))
                     ((and (< p plen) (or (= pc 95) (= pc sc))) (setq s (+ s 1) p (+ p 1)))
                     ((>= star 0) (setq p (+ star 1) mark (+ mark 1) s mark))
                     (t (setq ok 0 done 1)))))
    (loop while (and (= ok 1) (< p plen) (= (mem-read 8 (+ pat p)) 37)) do (setq p (+ p 1)))
    (and (= ok 1) (= p plen))))

(defun sd-name-less (a b)
  (declare (type u32 a b))
  (let ((r 0) (done 0) (la (aref *sd-name-len* a)) (lb (aref *sd-name-len* b)))
    (declare (type u32 r done la lb))
    (dotimes (k (min la lb))
      (when (= done 0)
        (let ((x (aref *sd-names* (+ (* 32 a) k))) (y (aref *sd-names* (+ (* 32 b) k))))
          (when (/= x y) (setq done 1 r (if (< x y) 1 0))))))
    (if (= done 1) (= r 1) (< la lb))))

(defun sd-swap (a b)
  (declare (type u32 a b))
  (dotimes (k 32)
    (let ((x (aref *sd-names* (+ (* 32 a) k))))
      (setf (aref *sd-names* (+ (* 32 a) k)) (aref *sd-names* (+ (* 32 b) k))
            (aref *sd-names* (+ (* 32 b) k)) x)))
  (let ((l (aref *sd-name-len* a)))
    (setf (aref *sd-name-len* a) (aref *sd-name-len* b) (aref *sd-name-len* b) l))
  nil)

;; SceSaveDataDirNameSearchCond: userId at 0, titleId* at 8, dirName* (the pattern) at 16, key (u32)
;; at 24, order (u32: 0 ascending) at 28. SceSaveDataDirNameSearchResult: hitNum (u32) at 0,
;; dirNames* at 8, dirNamesNum (u32) at 16, setNum (u32) at 20, params* at 24 (1328 bytes each),
;; infos* at 32 (48 bytes each)
(defhle "libSceSaveData" "sceSaveDataDirNameSearch" (cnd result)
  (if (or (= cnd 0) (= result 0))
      +sd-error-parameter+
      (let* ((top *stage-top*) (buf (stage-alloc 512)) (len (sd-root buf)) (name (stage-alloc 64))
             (pat (mem-read 64 (+ cnd 16) :le)) (plen (if (= pat 0) 0 (cstr-len (wrap 32 pat) 32)))
             (count 0) (stop 0))
        (declare (type u32 count stop plen))
        (loop for i from 0 below 1024
              while (and (= stop 0) (< count 64))
              do (let ((e (host-fs-dirent (wrap 32 buf) len i (wrap 32 name) 32)))
                   (if (< e 0)
                       (setq stop 1)
                       (when (/= (logand e +host-fs-dirent-dir+) 0)
                         (let ((k (logand e #xFFFF)))
                           (dotimes (j k) (setf (aref *sd-names* (+ (* 32 count) j)) (mem-read 8 (+ name j))))
                           (setf (aref *sd-name-len* count) k)
                           (when (or (= plen 0) (sd-match count pat plen)) (setq count (+ count 1))))))))
        ;; sorted by name (insertion), then reversed for a descending order
        (loop for i from 1 below count
              do (let ((j i))
                   (declare (type u32 j))
                   (loop while (and (> j 0) (sd-name-less j (- j 1)))
                         do (sd-swap j (- j 1)) (setq j (- j 1)))))
        (when (= (mem-read 32 (+ cnd 28) :le) 1)
          (dotimes (i (floor count 2)) (sd-swap i (- count 1 i))))
        (let* ((names (mem-read 64 (+ result 8) :le)) (room (mem-read 32 (+ result 16) :le))
               (params (mem-read 64 (+ result 24) :le)) (infos (mem-read 64 (+ result 32) :le))
               (nset (if (= names 0) 0 (min count room))))
          (mem-write 32 result count :le)
          (mem-write 32 (+ result 20) nset :le)
          (dotimes (i nset)
            (guest-zero (wrap 32 (+ names (* 32 i))) 32)
            (dotimes (j (min 31 (aref *sd-name-len* i)))
              (mem-write 8 (+ names (* 32 i) j) (aref *sd-names* (+ (* 32 i) j))))
            (when (/= params 0) (guest-zero (wrap 32 (+ params (* 1328 i))) 1328))
            (when (/= infos 0) (guest-zero (wrap 32 (+ infos (* 48 i))) 48))))
        (setq *stage-top* top)
        0)))

;;; ---- the dialog -----------------------------------------------------------------------------------
;;; Statuses (CommonDialog's): 0 none, 1 initialized, 2 running, 3 finished. Modes: 1 list, 2 user
;;; message, 3 system message, 4 error code, 5 progress bar. SceSaveDataDialogParam: the common base
;;; (48 bytes), size (s32) at 48, mode at 52, dispType at 56, items* at 72 (SceSaveDataDialogItems:
;;; userId at 0, titleId* at 8, dirName* at 16 (an array), dirNameNum (u32) at 24), userData* at 112.
;;; SceSaveDataDialogResult: mode at 0, result (s32: 0 OK) at 4, buttonId (u32: 1 OK/YES) at 8,
;;; dirName* at 16, param* at 24, userData* at 32

(defconstant +cdlg-error-not-initialized+ #x80B80003)
(defconstant +cdlg-error-already-initialized+ #x80B80004)
(defconstant +cdlg-error-not-finished+ #x80B80005)
(defconstant +cdlg-error-invalid-state+ #x80B80006)
(defconstant +cdlg-error-not-running+ #x80B8000B)
(defconstant +cdlg-error-arg-null+ #x80B8000D)

(declaim (type u32 *sdd-status* *sdd-mode*) (type u64 *sdd-dirname* *sdd-userdata*))
(defparameter *sdd-status* 0)
(defparameter *sdd-mode* 0)
(defparameter *sdd-dirname* 0)                 ; the dirName chosen (the guest's), 0 for none
(defparameter *sdd-userdata* 0)

(defhle "libSceSaveDataDialog" "sceSaveDataDialogInitialize" ()
  (if (/= *sdd-status* 0) +cdlg-error-already-initialized+ (progn (setq *sdd-status* 1) 0)))
(defhle "libSceSaveDataDialog" "sceSaveDataDialogTerminate" ()
  (if (= *sdd-status* 0) +cdlg-error-not-initialized+ (progn (setq *sdd-status* 0) 0)))
(defhle "libSceSaveDataDialog" "sceSaveDataDialogOpen" (param)
  (cond ((and (/= *sdd-status* 1) (/= *sdd-status* 3)) +cdlg-error-invalid-state+)
        ((= param 0) +cdlg-error-arg-null+)
        (t (let ((items (mem-read 64 (+ param 72) :le)))
             (setq *sdd-mode* (mem-read 32 (+ param 52) :le)
                   *sdd-userdata* (mem-read 64 (+ param 112) :le)
                   *sdd-dirname* (if (and (/= items 0) (/= (mem-read 32 (+ items 24) :le) 0))
                                     (mem-read 64 (+ items 16) :le)
                                     0)
                   *sdd-status* 2)
             (say 2 "savedata: dialog mode " (udec *sdd-mode*) " type " (udec (mem-read 32 (+ param 56) :le)))
             0))))
;; a running dialog other than a progress bar is answered here: it finishes
(defun sdd-update ()
  (when (and (= *sdd-status* 2) (/= *sdd-mode* 5)) (setq *sdd-status* 3))
  *sdd-status*)
(defhle "libSceSaveDataDialog" "sceSaveDataDialogUpdateStatus" () (sdd-update))
(defhle "libSceSaveDataDialog" "sceSaveDataDialogGetStatus" () *sdd-status*)
(defhle "libSceSaveDataDialog" "sceSaveDataDialogIsReadyToDisplay" () 1)
(defhle "libSceSaveDataDialog" "sceSaveDataDialogClose" ()
  (if (/= *sdd-status* 2) +cdlg-error-not-running+ (progn (setq *sdd-status* 3) 0)))
(defhle "libSceSaveDataDialog" "sceSaveDataDialogGetResult" (out)
  (cond ((/= *sdd-status* 3) +cdlg-error-not-finished+)
        ((= out 0) +cdlg-error-arg-null+)
        (t (mem-write 32 out *sdd-mode* :le)
           (mem-write 32 (+ out 4) 0 :le)
           (mem-write 32 (+ out 8) 1 :le)
           (let ((dn (mem-read 64 (+ out 16) :le)))
             (when (and (/= dn 0) (/= *sdd-dirname* 0)) (guest-move (wrap 32 dn) (wrap 32 *sdd-dirname*) 32)))
           (mem-write 64 (+ out 32) *sdd-userdata* :le)
           0)))
(defhle "libSceSaveDataDialog" "sceSaveDataDialogProgressBarInc" (target delta)
  (if (/= *sdd-status* 2) +cdlg-error-not-running+ 0))
(defhle "libSceSaveDataDialog" "sceSaveDataDialogProgressBarSetValue" (target rate)
  (if (/= *sdd-status* 2) +cdlg-error-not-running+ 0))
