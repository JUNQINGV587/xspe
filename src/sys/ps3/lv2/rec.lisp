;;;; rec.lisp - cellRec (libsysutil_rec): a game's own video recorder, here the memory it asks for.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; A game that offers to record itself asks first how much memory the recorder needs, and
;;;; makes a memory container of that size, which LV2 refuses at 0 bytes. The size by video
;;;; format and quality, and the options that change it, are RPCS3's Modules/cellRec.cpp
;;;; ([RPCS3], facts only). The recorder itself captures and encodes the screen and the sound,
;;;; which needs the host: its calls are todo.

(in-package :sys.ps3.lv2)

;; CellRecParam; an option is 16 bytes, its kind then its value 8 bytes in (a union with a u64)
(define-guest-struct cell-rec-param (video-fmt u32) (audio-fmt u32) (num-of-opt u32) (opt u32))
(define-guest-struct cell-rec-option (option u32) (pad u32) (value u32) (pad2 u32))

(defconstant cell_rec_option_video_input 9)
(defconstant cell_rec_option_audio_input 10)
(defconstant cell_rec_option_audio_input_mix_vol 11)
(defconstant cell_rec_option_reduce_memsize 12)

;; the video format's codec (bits 12-15) and quality (bits 8-11)
(defconstant rec-video-mpeg4 #x0000)
(defconstant rec-video-avc-mp #x1000)
(defconstant rec-video-avc-bl #x2000)
(defconstant rec-video-mjpeg #x3000)
(defconstant rec-video-m4hd #x4000)

(defconstant rec-mib #x100000)

(defun rec-video-size (codec quality)
  "the bytes the recorder's video takes for CODEC and QUALITY (0..15)"
  (declare (type (unsigned-byte 32) codec quality))
  (cond ((= codec rec-video-mpeg4)
         (* rec-mib (case quality ((0 3) 6) (1 7) (2 8) (otherwise 9))))
        ((or (= codec rec-video-avc-mp) (= codec rec-video-avc-bl))
         (* rec-mib (case quality ((0 3) 8) (otherwise 9))))
        ((= codec rec-video-m4hd)
         (* rec-mib (case quality ((0 1) 6) (2 7) (otherwise 16))))
        (t (* rec-mib (case quality (0 3) ((1 2) 4) (6 7) (otherwise 13))))))

(defhle "cellRec" "cellRecQueryMemSize" ((param u32))
  (:returns u32)
  (if (= param 0)
      (* 9 rec-mib)
      (let* ((fmt (guest-ref cell-rec-param video-fmt param))
             (codec (logand fmt #xF000)) (quality (ldb (byte 4 8) fmt))
             ;; the host's input mixed in, where the codec takes it
             (mixes (or (= codec rec-video-mjpeg) (and (= codec rec-video-m4hd) (/= quality 6))))
             (n (guest-ref cell-rec-param num-of-opt param)) (opts (guest-ref cell-rec-param opt param))
             (audio (if (or (= codec rec-video-mpeg4) (= codec rec-video-avc-mp) (= codec rec-video-avc-bl)
                            (= codec rec-video-m4hd))
                        rec-mib 0))
             (extra 0) (reduce 0))
        (declare (type (unsigned-byte 32) fmt codec quality n opts audio extra reduce))
        ;; a negative count is no option
        (dotimes (i (if (logbitp 31 n) 0 n))
          (let* ((o (+ opts (* 16 i))) (kind (guest-ref cell-rec-option option o))
                 (value (guest-ref cell-rec-option value o)))
            (declare (type (unsigned-byte 32) o kind value))
            (cond ((= kind cell_rec_option_reduce_memsize)
                   (setq reduce (cond ((= value 0) 0)
                                      ((and (= codec rec-video-m4hd) (or (= quality 1) (= quality 2))) (* 2 rec-mib))
                                      (t (* 3 rec-mib)))))
                  ((or (= kind cell_rec_option_video_input) (= kind cell_rec_option_audio_input))
                   (when (and (/= value 0) mixes) (setq extra rec-mib)))
                  ((= kind cell_rec_option_audio_input_mix_vol)
                   (when mixes (setq extra rec-mib))))))
        (let ((size (+ (rec-video-size codec quality) audio extra)))
          (declare (type (unsigned-byte 32) size))
          (if (> size reduce) (- size reduce) 0)))))

(defhle-todo "cellRec"
  "cellRecOpen" "cellRecClose" "cellRecGetInfo" "cellRecStop" "cellRecStart" "cellRecSetInfo")
