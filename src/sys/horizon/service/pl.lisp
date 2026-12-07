;;;; pl.lisp - pl:u and pl:s: the shared fonts, six TrueType fonts in one shared memory, each behind its header.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;; Copyright 2026 the ScarletNX contributors
;;;; Ported from ScarletNX's src/nx/hle/services/pl.c at 9d371eb8^ ([SCARLETNX]: the
;;;; service before ScarletNX answered nn::pl natively), which is ported from Eden
;;;; (src/core/hle/service/ns/platform_service_manager.cpp):
;;;; SPDX-FileCopyrightText: Copyright 2026 Eden Emulator Project
;;;; SPDX-FileCopyrightText: Copyright 2018 yuzu Emulator Project (GPL-2.0-or-later)
;;;;
;;;; The interface is pl.swipc's (a copy of ScarletNX's, here;
;;;; src/sys/horizon/ipc/gen/ifaces.lisp).
;;;;
;;;; The shared memory is the console's size, 0x1100000 bytes, which the SDK
;;;; maps whole: the kernel's large slot (src/sys/horizon/kernel/shmem.lisp;
;;;; the maintainer's answer B of #609). It is made at pl's first command,
;;;; read only for the program. The fonts are not the console's but the
;;;; stand-ins ScarletNX compiles in, which the build compiles into the
;;;; binary (cmake/plfont.cmake, tools/plfont: Noto Sans JP, SC, TC and KR
;;;; subsets and yuzu's button glyphs, each cmap given the console fonts'
;;;; private-use characters; docs/refs.md [NXFONTS]); HOST-PL-FONT-SIZE and
;;;; HOST-PL-FONT-COPY give them. The six types in order, each behind an 8
;;;; byte header that the SDK reads the size from: the word 0x7F9A0218 (a
;;;; .bfttf's first word, 0x36F81A1E, decrypted), then the font's size padded
;;;; to words, XORed with the key 0x49621806 (the two words XORed), both
;;;; big-endian; the font, then zeros to the next word. Type 2 (extended
;;;; simplified Chinese) is the same font as type 1. A font that does not fit
;;;; is left out, and said.
;;;;
;;;;   * RequestLoad: success; GetLoadState: loaded (1), every font from the
;;;;     start.
;;;;   * GetSize and GetSharedMemoryAddressOffset: the font's size and the
;;;;     offset of its bytes (past the header); 0 for a type with no font or
;;;;     past the six.
;;;;   * GetSharedMemoryNativeHandle: a copy handle of the memory.
;;;;   * GetSharedFontInOrderOfPriority and ...ForSystem: every type in
;;;;     order, whatever the language, as Eden does: its code, offset and
;;;;     size into the three buffers, as many as the smallest holds (6 at
;;;;     most); loaded 1 and that count.
;;;;   * GetBuiltInFontSharedMemory (2000): the memory's size and a handle.
;;;;   * GetBuiltInFontData (2010): a type with a font: found 1, and the 12
;;;;     bytes 1, 0, 0, 0, the offset, the size (the first byte the value a
;;;;     game ran with: what it means is not known); else found 0.
;;;;
;;;; A build with no font file has none (cmake/plfont.cmake): its types give
;;;; a size of 0, said once.
;;;;
;;;; Not done yet: a game folder's own fonts (ScarletNX reads fonts/<Name>.bfttf,
;;;; decrypted, or fonts/<Name>.ttf before its stand-ins).

(in-package :sys.horizon.service)

(defconstant +pl-shm-size+ #x1100000)     ; what the SDK maps ([SCARLETNX] pl.c, PL_SHM_SIZE)
(defconstant +pl-decrypted+ #x7F9A0218)   ; a .bfttf's first word decrypted, the header's first word
(defconstant +pl-key+ #x49621806)         ; 0x36F81A1E (a .bfttf's first word) XOR +pl-decrypted+
(defconstant +pl-fonts+ 6)                ; nn::pl::SharedFontType: Standard, ChineseSimplified,
                                          ; ExtendedChineseSimplified, ChineseTraditional, Korean, NintendoExtended
(defconstant +pl-loaded+ 1)               ; nn::pl::LoadState

;; the stand-in of shared font TYPE (0 to 5) that the build compiled in: its bytes -> their count, 0 for none.
;; The reference has a small one of each type: 10 + TYPE bytes, a TrueType file's first word then TYPE
(defhost host-pl-font-size ((type u32)) u32
  (if (< type 6) (+ 10 type) 0))
;; its bytes at TO in the wide space
(defhost host-pl-font-copy ((type u32) (to u64)) nil
  (dotimes (i (host-pl-font-size type))
    (host-wmem-write8 (+ to i) (case i (1 1) ((0 2 3) 0) (t type))))
  nil)

(declaim (type (simple-array (unsigned-byte 32) (6)) *pl-off* *pl-size*)
         (type (unsigned-byte 32) *pl-shm* *pl-made*))
(defparameter *pl-off* (make-array 6 :element-type '(unsigned-byte 32) :initial-element 0))
(defparameter *pl-size* (make-array 6 :element-type '(unsigned-byte 32) :initial-element 0))
(defparameter *pl-shm* 0)                 ; the shared memory's slot, SHM-MAX for none
(defparameter *pl-made* 0)                ; 1 once the first command made it (or found no slot)

;; pl's part of SERVICES-RESET (hooks.lisp): nothing made yet
(defun pl-reset ()
  (setq *pl-shm* shm-max *pl-made* 0)
  (dotimes (i +pl-fonts+) (setf (aref *pl-off* i) 0 (aref *pl-size* i) 0))
  nil)

(defun pl-place (at type size)
  "font TYPE's SIZE bytes at AT of the shared memory, behind its header -> where the next font goes, AT when it does
   not fit"
  (declare (type (unsigned-byte 32) at type size))
  (let ((padded (logand (+ size 3) (lognot 3))) (p (+ (shm-at *pl-shm*) at)))
    (declare (type (unsigned-byte 64) padded p))
    (if (> (+ padded 8) (- +pl-shm-size+ at))
        at
        (progn
          (ww32 p (bswap 32 +pl-decrypted+))
          (ww32 (+ p 4) (bswap 32 (logxor padded +pl-key+)))
          (host-pl-font-copy type (+ p 8))
          (setf (aref *pl-off* type) (+ at 8) (aref *pl-size* type) size)
          (+ at 8 padded)))))

(defun pl-make ()
  "the shared memory and its fonts, at pl's first command -> 1, or 0 when no slot was free"
  (when (= *pl-made* 0)
    (setq *pl-made* 1 *pl-shm* (shm-new +pl-shm-size+ 1))
    (if (= *pl-shm* shm-max)
        (ipc-say 0 "pl: no shared memory is free for the shared fonts")
        (let ((at 0) (missing 0))
          (declare (type (unsigned-byte 32) at missing))
          (dotimes (type +pl-fonts+)
            (if (and (= type 2) (/= (aref *pl-size* 1) 0))
                (setf (aref *pl-off* 2) (aref *pl-off* 1) (aref *pl-size* 2) (aref *pl-size* 1))
                (let ((size (host-pl-font-size type)))
                  (declare (type (unsigned-byte 32) size))
                  (if (= size 0)
                      (setq missing (+ missing 1))
                      (let ((next (pl-place at type size)))
                        (declare (type (unsigned-byte 32) next))
                        (if (= next at)
                            (ipc-say 0 "pl: shared font " (udec type) " (" (udec size)
                                     " bytes) does not fit in the shared memory: it has none")
                            (setq at next)))))))
          (when (> missing 0)
            (ipc-say 0 "pl: the build has no stand-in for " (udec missing) " of the six shared fonts "
                     "(cmake/plfont.cmake, XSPE_PL_FONT_DIR): they have a size of 0")))))
  (if (= *pl-shm* shm-max) 0 1))

(defun pl-handle ()
  "a handle of the shared memory, made first -> the handle, or 0"
  (if (= (pl-make) 0) 0 (shm-new-handle *pl-shm*)))

(defun pl-font-size (type)
  (declare (type (unsigned-byte 32) type))
  (pl-make)
  (if (< type +pl-fonts+) (aref *pl-size* type) 0))

(defun pl-font-off (type)
  (declare (type (unsigned-byte 32) type))
  (pl-make)
  (if (< type +pl-fonts+) (aref *pl-off* type) 0))

(defun pl-in-order (codes codes-size offsets offsets-size sizes sizes-size)
  "every type in order into the three buffers, as many as the smallest holds -> their count"
  (declare (type (unsigned-byte 64) codes codes-size offsets offsets-size sizes sizes-size))
  (pl-make)
  (let ((n (min +pl-fonts+ (ash codes-size -2) (ash offsets-size -2) (ash sizes-size -2))))
    (declare (type (unsigned-byte 64) n))
    (dotimes (i n)
      (ww32 (+ codes (* 4 i)) i)
      (ww32 (+ offsets (* 4 i)) (aref *pl-off* i))
      (ww32 (+ sizes (* 4 i)) (aref *pl-size* i)))
    n))

(defservice pl "nn::pl::detail::IPlatformServiceManager"
  (request-load rc-ok)
  (get-load-state (setq state +pl-loaded+) rc-ok)
  (get-size (setq size (pl-font-size font-type)) rc-ok)
  (get-shared-memory-address-offset (setq offset (pl-font-off font-type)) rc-ok)
  (get-shared-memory-native-handle
   (setq shared-memory (pl-handle))
   (if (= shared-memory 0) rc-out-of-handles rc-ok))
  (get-shared-font-in-order-of-priority
   (setq count (pl-in-order font-codes font-codes-size offsets offsets-size sizes sizes-size) loaded 1)
   rc-ok)
  (get-shared-font-in-order-of-priority-for-system
   (setq count (pl-in-order font-codes font-codes-size offsets offsets-size sizes sizes-size) loaded 1)
   rc-ok)
  (get-built-in-font-shared-memory
   (setq size +pl-shm-size+ shared-memory (pl-handle))
   (if (= shared-memory 0) rc-out-of-handles rc-ok))
  (get-built-in-font-data
   (when (/= (pl-font-size font-type) 0)
     (setq found 1)
     (out-put data 1 1)
     (out-put (+ data 4) 4 (pl-font-off font-type))
     (out-put (+ data 8) 4 (pl-font-size font-type)))
   rc-ok))
