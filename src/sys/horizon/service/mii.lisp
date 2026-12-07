;;;; mii.lisp - mii:e and mii:u: a fixed database of eleven Miis and the console's six default Miis.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;; Copyright 2026 the ScarletNX contributors
;;;; Ported from ScarletNX's src/nx/hle/services/misc.c (mii) and
;;;; src/common/utilities/mii_db.c ([SCARLETNX]), which are ported from Eden
;;;; (src/core/hle/service/mii/mii.cpp, mii_manager.cpp, mii_result.h,
;;;; types/char_info.h, types/raw_data.cpp: the six default Miis):
;;;; SPDX-FileCopyrightText: Copyright 2026 Eden Emulator Project
;;;; SPDX-FileCopyrightText: Copyright 2023 yuzu Emulator Project (GPL-2.0-or-later)
;;;;
;;;; The interfaces are misc.swipc's (a copy of ScarletNX's, here;
;;;; src/sys/horizon/ipc/gen/ifaces.lisp).
;;;;
;;;;   * GetDatabaseService: a database for each key code.
;;;;   * Source Database (flag 1): ScarletNX's eleven Miis, pre-baked and never
;;;;     changed, so IsUpdated and IsFullDatabase answer 0 (their stubs). The
;;;;     user's Mii comes first: ScarletNX's users.ini names it, and the kit's
;;;;     one user has the first (Baguette), so the order is the table's.
;;;;   * Source Default (flag 2): the six default Miis after them, each with a
;;;;     new create id (a version 4 UUID, its first byte never 0, from the
;;;;     services' sequence, rand.lisp) and the name "no name".
;;;;   * GetCount: the Miis of the sources asked. Get and Get1: each, in that
;;;;     order, as a CharInfo (0x58 bytes), Get's after it its source (0
;;;;     Database, 1 Default); a buffer with no room for the next one is
;;;;     BufferTooSmall, after the ones that fit.
;;;;   * BuildDefault: a default Mii by its index; past the sixth, Invalid.
;;;;   * UpdateLatest and GetIndex: a database Mii found by its create id
;;;;     (NotFound otherwise, or for another type); UpdateLatest answers
;;;;     NotUpdated when the program's copy is the database's.
;;;;
;;;; Not ported: BuildRandom (Eden's random tables, mii_random.inc), Get2
;;;; and Get3 (StoreData with its CRC-16s): answered with success and zeros,
;;;; counted and said once (*IPC-TODO*).
;;;;
;;;; Results: Switchbrew "Error codes", module 126.

(in-package :sys.horizon.service)

(defconstant rc-mii-invalid #x27E)                 ; 126-1 Invalid
(defconstant rc-mii-buffer-too-small #x47E)        ; 126-2 BufferTooSmall
(defconstant rc-mii-not-updated #x67E)             ; 126-3 NotUpdated
(defconstant rc-mii-not-found #x87E)               ; 126-4 NotFound

(defconstant mii-source-database 1)
(defconstant mii-source-default 2)
(defconstant mii-fields 49)
(defconstant mii-db-count 11)
(defconstant mii-db-own 3)                         ; the first three: ScarletNX's own, in the Switch's colours
(defconstant mii-defaults 6)
(defconstant mii-charinfo 88)                      ; nn::mii::CharInfo's bytes
(defconstant mii-name 16)                          ; CharInfo's nickname, UTF-16, after the create id
(defconstant mii-type 43)                          ; CharInfo's type: a special Mii's differs
(defconstant mii-element 92)                       ; CharInfoElement: the CharInfo and its source

;; the fields of a Mii, as mii_db.c lists them (colours in the 3DS's numbering): face type, color, wrinkle,
;; makeup; hair type, color, flip; eye type, color, scale, aspect, rotate, x, y; eyebrow type, color, scale,
;; aspect, rotate, x, y; nose type, scale, y; mouth type, color, scale, aspect, y; mustache type, beard type,
;; beard color, mustache scale, mustache y; glasses type, color, scale, y; mole type, scale, x, y; height,
;; weight, gender, favorite color, region move, font region, type. The tables below are generated from
;; mii_db.c: each field's place in CharInfo, the kind of its colour (1 face, 2 hair, 3 eye, 4 mouth, 5
;; glasses), the defaults, and the database's create ids, names and fields.
(declaim (type (simple-array (unsigned-byte 8) (294)) *mii-defaults*)
         (type (simple-array (unsigned-byte 8) (176)) *mii-db-ids*)
         (type (simple-array (unsigned-byte 8) (121)) *mii-db-names*)
         (type (simple-array (unsigned-byte 8) (539)) *mii-db-fields*)
         (type (simple-array (unsigned-byte 8) (49)) *mii-char-offset* *mii-color-kind*)
         (type (simple-array (unsigned-byte 8) (88)) *mii-ci*)
         (type (simple-array (unsigned-byte 8) (16)) *mii-id*))
;; the six default Miis' fields, 49 each, in the order of mii-db.c's comment (MII-FIELDS)
(defparameter *mii-defaults*
  (make-array 294 :element-type '(unsigned-byte 8) :initial-contents
   '(0 4 0 0 68 0 0 2 0 4 3 4 2 12 6 0 4 3 6 2 10 1 4 9 23 0 4 3 13 0 0 0 4 10 0 0 4 10 0 4 2 20 64 64 0 4 0 0 0
     0 0 0 0 55 6 0 2 4 4 3 4 2 12 6 6 4 3 6 2 10 1 4 9 23 0 4 3 13 0 0 0 4 10 0 0 4 10 0 4 2 20 64 64 0 5 0 0 0
     0 1 0 0 33 1 0 2 0 4 3 4 2 12 6 1 4 3 6 2 10 1 4 9 23 0 4 3 13 0 0 0 4 10 0 0 4 10 0 4 2 20 64 64 0 0 0 0 0
     0 2 0 0 24 0 0 4 0 4 3 3 2 12 0 0 4 3 6 2 10 1 4 9 23 0 4 3 13 0 0 0 4 10 0 0 4 10 0 4 2 20 64 64 1 2 0 0 0
     0 0 0 0 14 7 0 4 5 4 3 3 2 12 0 7 4 3 6 2 10 1 4 9 23 0 4 3 13 0 0 0 4 10 0 0 4 10 0 4 2 20 64 64 1 6 0 0 0
     0 0 0 0 12 1 0 4 0 4 3 3 2 12 0 1 4 3 6 2 10 1 4 9 23 0 4 3 13 0 0 0 4 10 0 0 4 10 0 4 2 20 64 64 1 7 0 0 0)))
(defparameter *mii-db-ids*
  (make-array 176 :element-type '(unsigned-byte 8) :initial-contents
   '(169 54 154 52 217 197 78 36 160 230 231 74 119 246 205 89
     46 28 82 173 10 217 74 50 149 47 200 245 180 98 191 10
     4 67 225 112 119 8 69 35 146 203 105 226 242 221 158 88
     93 184 230 137 243 173 74 184 166 75 164 146 206 184 247 237
     216 176 128 30 234 193 69 208 179 217 79 178 54 34 200 229
     246 112 66 24 14 239 65 42 158 193 173 235 180 147 162 196
     142 11 25 29 179 203 76 117 184 225 54 238 229 83 110 173
     252 181 208 200 228 46 66 86 164 183 126 82 44 79 42 47
     25 35 235 179 241 165 74 112 172 64 220 193 85 86 48 210
     192 44 116 25 190 210 67 158 157 81 212 49 232 41 224 48
     175 98 39 181 203 102 70 26 146 52 88 136 58 14 22 224)))
;; the names, 11 bytes each, NUL-padded: Baguette, Leek Girl, Phone Girl, Alex, Sam, Kai, Robin, Jamie, Taylor, Morgan, Riley
(defparameter *mii-db-names*
  (make-array 121 :element-type '(unsigned-byte 8) :initial-contents
   '(66 97 103 117 101 116 116 101 0 0 0
     76 101 101 107 32 71 105 114 108 0 0
     80 104 111 110 101 32 71 105 114 108 0
     65 108 101 120 0 0 0 0 0 0 0
     83 97 109 0 0 0 0 0 0 0 0
     75 97 105 0 0 0 0 0 0 0 0
     82 111 98 105 110 0 0 0 0 0 0
     74 97 109 105 101 0 0 0 0 0 0
     84 97 121 108 111 114 0 0 0 0 0
     77 111 114 103 97 110 0 0 0 0 0
     82 105 108 101 121 0 0 0 0 0 0)))
(defparameter *mii-db-fields*
  (make-array 539 :element-type '(unsigned-byte 8) :initial-contents
   '(0 0 0 0 112 34 0 28 29 4 3 4 2 12 1 34 4 3 6 2 10 1 4 9 22 21 4 3 13 0 0 34 4 10 0 8 4 10 0 4 2 20 50 64 1 0 0 0 0
     0 0 0 0 126 61 0 35 60 4 3 4 2 12 0 61 4 3 6 2 10 1 4 9 19 21 4 3 13 0 0 61 4 10 0 8 4 10 0 4 2 20 70 50 1 6 0 0 0
     0 0 0 0 84 85 0 59 90 4 3 4 2 12 19 85 4 3 6 2 10 1 4 9 20 21 4 3 13 0 0 85 4 10 0 8 4 10 0 4 2 20 62 56 1 2 0 0 0
     1 1 0 0 33 1 0 2 4 4 3 4 2 12 6 1 4 3 6 2 10 1 4 9 23 0 4 3 13 0 0 1 4 10 0 0 4 10 0 4 2 20 72 60 0 0 0 0 0
     0 0 0 0 12 6 1 4 5 4 3 3 2 12 0 6 4 3 6 2 10 1 4 9 23 1 4 3 13 0 0 6 4 10 0 0 4 10 0 4 2 20 58 56 1 6 0 0 0
     2 2 0 0 7 0 0 0 0 4 3 4 2 12 3 0 4 3 6 2 10 5 4 9 11 0 4 3 13 1 2 0 4 10 0 0 4 10 0 4 2 20 80 76 0 8 0 0 0
     3 3 0 0 90 4 0 13 1 4 3 3 2 12 10 4 4 3 6 2 10 2 4 9 1 2 4 3 13 0 0 4 4 10 1 1 4 10 0 4 2 20 50 64 1 10 0 0 0
     4 5 0 0 112 3 1 19 2 4 3 4 2 12 15 3 4 3 6 2 10 8 4 9 6 0 4 3 13 0 0 3 4 10 0 0 4 10 0 4 2 20 96 40 0 3 0 0 0
     5 4 0 0 45 2 0 27 3 4 3 3 2 12 20 2 4 3 6 2 10 3 4 9 30 3 4 3 13 0 0 2 4 10 0 0 4 10 0 4 2 20 64 64 1 1 0 0 0
     6 0 0 0 128 7 0 40 5 4 3 4 2 12 22 7 4 3 6 2 10 12 4 9 17 0 4 3 13 2 0 7 4 10 5 3 4 10 0 4 2 20 40 88 0 5 0 0 0
     8 1 0 0 77 5 1 50 2 4 3 3 2 12 12 5 4 3 6 2 10 6 4 9 34 4 4 3 13 0 0 5 4 10 0 0 4 10 0 4 2 20 70 52 1 9 0 0 0)))
(defparameter *mii-char-offset*
  (make-array 49 :element-type '(unsigned-byte 8) :initial-contents
   '(45 46 47 48 49 50 51 52 53 54 55 56 57 58 59 60 61 62 63 64 65 66 67 68 69 70 71 72 73 76 75 74 77 78 79 80 81 82 83 84 85 86 41 42 40 39 44 38 43)))
(defparameter *mii-color-kind*
  (make-array 49 :element-type '(unsigned-byte 8) :initial-contents
   '(0 1 0 0 0 2 0 0 3 0 0 0 0 0 0 2 0 0 0 0 0 0 0 0 0 4 0 0 0 0 0 2 0 0 0 5 0 0 0 0 0 0 0 0 0 0 0 0 0)))
(defparameter *mii-ci* (make-array 88 :element-type '(unsigned-byte 8) :initial-element 0))
(defparameter *mii-id* (make-array 16 :element-type '(unsigned-byte 8) :initial-element 0))

(defun mii-color (kind v)
  "a 3DS colour V of KIND as the Switch numbers it (0: none)"
  (declare (type (unsigned-byte 8) kind v))
  (case kind
    (1 (if (< v 6) v 0))                                       ; face: the same six
    (2 (cond ((= v 0) 8) ((< v 8) v) (t 0)))                   ; hair: black is 8
    (3 (if (< v 6) (+ v 8) 0))                                 ; eye: 8 to 13
    (4 (if (< v 5) (+ v 19) 0))                                ; mouth: 19 to 23
    (5 (cond ((= v 0) 8) ((< v 6) (+ v 13)) (t 0)))            ; glasses: 8, then 14 to 18, then 0
    (t v)))

;; "no name", the name of a Mii that has none, in ASCII
(declaim (type (simple-array (unsigned-byte 8) (7)) *mii-no-name*))
(defparameter *mii-no-name*
  (make-array 7 :element-type '(unsigned-byte 8) :initial-contents '(110 111 32 110 97 109 101)))

(defun mii-build (fields at name names common)
  "*MII-CI*: the CharInfo of the fields at AT of FIELDS (*MII-DEFAULTS* 0, *MII-DB-FIELDS* 1), the create id
   *MII-ID*, the name at NAME of NAMES (1: *MII-DB-NAMES*, 0: \"no name\"), the colours as given when COMMON"
  (declare (type (unsigned-byte 32) fields at name names common))
  (dotimes (i mii-charinfo) (setf (aref *mii-ci* i) 0))
  (dotimes (i 16) (setf (aref *mii-ci* i) (aref *mii-id* i)))
  (if (= names 1)
      (dotimes (i 11) (setf (aref *mii-ci* (+ mii-name (* 2 i))) (aref *mii-db-names* (+ name i))))
      (dotimes (i 7) (setf (aref *mii-ci* (+ mii-name (* 2 i))) (aref *mii-no-name* i))))
  (dotimes (i mii-fields)
    (let ((v (if (= fields 0) (aref *mii-defaults* (+ at i)) (aref *mii-db-fields* (+ at i)))))
      (declare (type (unsigned-byte 8) v))
      (setf (aref *mii-ci* (aref *mii-char-offset* i))
            (if (= common 1) v (mii-color (aref *mii-color-kind* i) v)))))
  nil)

(defun mii-default (index)
  "*MII-CI*: default Mii INDEX (below 6) with a new create id"
  (declare (type (unsigned-byte 32) index))
  (let ((a (rand64)) (b (rand64)))
    (declare (type (unsigned-byte 64) a b))
    (dotimes (i 8)
      (setf (aref *mii-id* i) (ldb (byte 8 (* 8 i)) a) (aref *mii-id* (+ i 8)) (ldb (byte 8 (* 8 i)) b))))
  (when (= (aref *mii-id* 0) 0) (setf (aref *mii-id* 0) 1))
  (setf (aref *mii-id* 6) (logior #x40 (logand (aref *mii-id* 6) #x0F))
        (aref *mii-id* 8) (logior #x80 (logand (aref *mii-id* 8) #x3F)))
  (mii-build 0 (* index mii-fields) 0 0 0))

(defun mii-database (listed)
  "*MII-CI*: the database Mii at the place LISTED (the user's Mii, the first, is first)"
  (declare (type (unsigned-byte 32) listed))
  (dotimes (i 16) (setf (aref *mii-id* i) (aref *mii-db-ids* (+ (* listed 16) i))))
  (mii-build 1 (* listed mii-fields) (* listed 11) 1 (if (< listed mii-db-own) 1 0)))

(defun mii-find (a)
  "the place of the database Mii whose create id is the CharInfo's at A, or MII-DB-COUNT"
  (declare (type (unsigned-byte 64) a))
  (dotimes (d mii-db-count mii-db-count)
    (let ((same t))
      (dotimes (i 16) (when (/= (wr8 (+ a i)) (aref *mii-db-ids* (+ (* d 16) i))) (setq same nil)))
      (when same (return d)))))

(defun mii-give (flag a size element)
  "Get (ELEMENT 1) or Get1 of the sources FLAG into SIZE bytes at A -> (count << 32) | result"
  (declare (type (signed-byte 32) flag) (type (unsigned-byte 64) a size) (type (unsigned-byte 32) element))
  (let ((n 0) (r rc-ok) (stride (if (= element 1) mii-element mii-charinfo)))
    (declare (type (unsigned-byte 32) n r stride))
    (dotimes (i (+ mii-db-count mii-defaults))
      (let ((default (if (>= i mii-db-count) 1 0)))
        (declare (type (unsigned-byte 32) default))
        (when (and (= r rc-ok) (/= (logand flag (if (= default 1) mii-source-default mii-source-database)) 0))
          (if (< size (* (+ n 1) stride))
              (setq r rc-mii-buffer-too-small)
              (let ((at (+ a (* n stride))))
                (declare (type (unsigned-byte 64) at))
                (if (= default 1) (mii-default (- i mii-db-count)) (mii-database i))
                (dotimes (k mii-charinfo) (ww8 (+ at k) (aref *mii-ci* k)))
                (when (= element 1) (ww32 (+ at mii-charinfo) default))
                (setq n (+ n 1)))))))
    (logior (ash n 32) r)))

(defun mii-out (off)
  "*MII-CI* into the reply's raw data at OFF"
  (declare (type (unsigned-byte 32) off))
  (dotimes (k mii-charinfo) (out-put (+ off k) 1 (aref *mii-ci* k)))
  nil)

(defservice miistatic "nn::mii::detail::IStaticService"
  (get-database-service
   (let ((o (obj-new (iface-of "nn::mii::detail::IDatabaseService") (aref *obj-name* self))))
     (declare (type (unsigned-byte 32) o))
     (if (= o obj-max) rc-out-of-handles (progn (setq database (+ o 1)) rc-ok)))))

(defservice miidb "nn::mii::detail::IDatabaseService"
  (get-count
   (setq count (+ (if (/= (logand source-flag mii-source-database) 0) mii-db-count 0)
                  (if (/= (logand source-flag mii-source-default) 0) mii-defaults 0)))
   rc-ok)
  (get
   (let ((v (mii-give source-flag elements elements-size 1)))
     (declare (type (unsigned-byte 64) v))
     (setq count (ldb (byte 32 32) v))
     (ldb (byte 32 0) v)))
  (get1
   (let ((v (mii-give source-flag infos infos-size 0)))
     (declare (type (unsigned-byte 64) v))
     (setq count (ldb (byte 32 32) v))
     (ldb (byte 32 0) v)))
  (build-default
   (if (>= index mii-defaults)
       rc-mii-invalid
       (progn (mii-default index) (mii-out info) rc-ok)))
  (update-latest
   (let ((d (mii-find info)))
     (declare (type (unsigned-byte 32) d))
     (if (or (= (logand source-flag mii-source-database) 0) (= d mii-db-count))
         rc-mii-not-found
         (progn
           (mii-database d)
           (cond ((/= (aref *mii-ci* mii-type) (wr8 (+ info mii-type))) rc-mii-not-found)
                 ((let ((same t))
                    (dotimes (k mii-charinfo) (when (/= (aref *mii-ci* k) (wr8 (+ info k))) (setq same nil)))
                    same)
                  rc-mii-not-updated)
                 (t (mii-out latest) rc-ok))))))
  (get-index
   (let ((d (mii-find info)))
     (declare (type (unsigned-byte 32) d))
     (if (= d mii-db-count)
         (progn (setq index -1) rc-mii-not-found)
         (progn (setq index d) rc-ok)))))
