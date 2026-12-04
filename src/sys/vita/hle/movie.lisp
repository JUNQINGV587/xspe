;;;; movie.lisp - SceMp4 and SceVideodec: each movie is at its end when it starts; said once.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; A game plays its movies with SceMp4 (the MP4 file's H.264 and AAC units)
;;;; and SceVideodec's AVC decoder, through the SDK's SceAvPlayer linked into
;;;; the game [SCARLETNX src/vita/hle/mp4.c, videodec.c]. The media layer
;;;; decodes H.264 and AAC (lib/media.lisp: media-h264, media-aac), but the
;;;; kit has no MP4 demuxer yet (an open item: src/sys/vita/README.md). So
;;;; each movie is at its end when it starts:
;;;;
;;;; - sceMp4OpenFile gives handle 1 (ScarletNX's handles are 1 to 4, 0 when
;;;;   the file does not open); the game's file callbacks are not called.
;;;; - The movie has two streams, as the library asks for them: an AVC video
;;;;   stream and an AAC audio stream, in the layout of ScarletNX's
;;;;   vita_mp4_get_stream_info. Their values (960 x 544, profile 100, level
;;;;   41, 48 kHz stereo) are what a Vita movie can be, not read from a file
;;;;   *(unverified)*. The length is 0.
;;;; - sceMp4GetNextUnit says the end at once (above 0).
;;;; - The AVC decoder is made (handle 1 in its control word, as ScarletNX's),
;;;;   and gives no picture: each decode and stop gives numOfOutput 0.
;;;;
;;;; With no stream (count 0) LittleBigPlanet waited after
;;;; sceMp4StartFileStreaming. With a refused open (#x80010086) or a refused
;;;; decoder it waited for the movie too. With the movie above, its player's
;;;; demuxer thread ends and the game goes on.

(in-package :sys.vita)

(declaim (type u32 *movie-said*))
(defparameter *movie-said* 0)

(defconstant +mp4-handle+ 1)

(defun mp4-handle-p (h) (= h +mp4-handle+))

(defvhle "sceMp4OpenFile" (path)
  (when (= *movie-said* 0)
    (setq *movie-said* 1)
    (say 0 "mp4: the movie " (text path (cstr-len path 200)) " is at its end at once: no MP4 demuxer yet"))
  +mp4-handle+)
(defvhle "sceMp4CloseFile" (h) (if (mp4-handle-p h) 0 #x80000000))
;; sceMp4StartFileStreaming(handle, int* streams, u64* duration): two streams, no length
(defvhle "sceMp4StartFileStreaming" (h streams duration)
  (cond ((not (mp4-handle-p h)) #x80000000)
        (t (unless (= streams 0) (mem-write 32 streams 2 :le))
           (unless (= duration 0) (mem-write 32 duration 0 :le) (mem-write 32 (+ duration 4) 0 :le))
           0)))
;; sceMp4GetStreamInfo(handle, index, info): 0x140 bytes; stream 0 the video (type 0, codec 1 AVC, width,
;; height, profile, level, references, frames held, the largest unit, the aspect ratio times 10^6), stream 1 the
;; audio (type 1, codec 2 AAC, rate, channels) [SCARLETNX src/vita/hle/mp4.c, vita_mp4_get_stream_info]
(defun mp4-stream-info (h index info)
  (declare (type u32 h index info))
  (cond ((or (not (mp4-handle-p h)) (> index 1) (= info 0)) #x80000000)
        (t (guest-zero info #x140)
           (if (= index 0)
               (progn (mem-write 32 info 0 :le) (mem-write 32 (+ info 4) 1 :le)
                      (mem-write 32 (+ info 8) 960 :le) (mem-write 32 (+ info 12) 544 :le)
                      (mem-write 8 (+ info #x10) 100) (mem-write 8 (+ info #x14) 41)
                      (mem-write 8 (+ info #x18) 4) (mem-write 8 (+ info #x1C) 4)
                      (mem-write 32 (+ info #x20) #x40000 :le)
                      (mem-write 32 (+ info #x30) 1764706 :le))
               (progn (mem-write 32 info 1 :le) (mem-write 32 (+ info 4) 2 :le)
                      (mem-write 32 (+ info 8) 48000 :le) (mem-write 8 (+ info #x1C) 2)))
           0)))
(defvhle "sceMp4GetStreamInfo" (h index info) (mp4-stream-info h index info))
(defvhle "sceMp4EnableStream" (h stream) (if (and (mp4-handle-p h) (< stream 2)) 0 #x80000000))
(defvhle "sceMp4GetNextUnit" (h) (if (mp4-handle-p h) 1 #x80000000))
(defvhle "sceMp4GetNextUnitData" () #x80000000)
(defvhle "sceMp4Reset" (h) (if (mp4-handle-p h) 0 #x80000000))
(defvhle "sceMp4JumpPTS" (h) (if (mp4-handle-p h) 0 #x80000000))
(defvhle "sceMp4ReleaseBuffer" () 0)

;; SCE_AVCDEC_ERROR_OUT_OF_MEMORY #x80620003, INVALID_PARAM #x80620002
(defvhle "sceVideodecInitLibraryWithUnmapMem" () 0)
(defvhle "sceVideodecTermLibrary" () 0)
(defvhle "sceVideodecQueryMemSize" (type query out) (if (= out 0) #x80620002 (progn (mem-write 32 out #x100000 :le) 0)))
(defvhle "sceAvcdecQueryDecoderMemSize" (type query out) (if (= out 0) #x80620002 (progn (mem-write 32 out #x100000 :le) 0)))
;; sceAvcdecCreateDecoder(type, ctrl, query): the decoder's handle in the control block's first word
(defvhle "sceAvcdecCreateDecoder" (type ctrl query)
  (if (or (= ctrl 0) (= query 0)) #x80620002 (progn (mem-write 32 ctrl 1 :le) 0)))
(defun avcdec-ok (ctrl) (declare (type u32 ctrl)) (and (/= ctrl 0) (= (mem-read 32 ctrl :le) 1)))
(defvhle "sceAvcdecDeleteDecoder" (ctrl) (if (avcdec-ok ctrl) 0 #x80620002))
(defvhle "sceAvcdecDecodeAvailableSize" (ctrl) (if (avcdec-ok ctrl) #x100000 #x80620002))
(defvhle "sceAvcdecDecode" (ctrl au array)
  (cond ((not (avcdec-ok ctrl)) #x80620002) ((= array 0) #x80620002) (t (mem-write 32 array 0 :le) 0)))
(defvhle "sceAvcdecDecodeStop" (ctrl array)
  (cond ((not (avcdec-ok ctrl)) #x80620002) ((= array 0) #x80620002) (t (mem-write 32 array 0 :le) 0)))
(defvhle "sceAvcdecDecodeFlush" (ctrl) (if (avcdec-ok ctrl) 0 #x80620002))
;; the second NID ScarletNX's spec names sceMp4GetStreamInfo (it takes the same handle, index and buffer by
;; ScarletNX's account), and the nine LittleBigPlanet imports that no table names: refused
(defvhle-nid #x8BE0E3D3 "sceMp4GetStreamInfoNamed" (h index info) (mp4-stream-info h index info))
(defmacro defvhle-mp4-unnamed (&rest nids)
  `(progn ,@(mapcar (lambda (n) `(defvhle-nid ,n ,(format nil "SceMp4_~8,'0X" n) () #x80010086)) nids)))
(defvhle-mp4-unnamed #x32A15788 #x40C64DC0 #x6B69F900 #x94E1305D #xA7C09746 #xA870587F #xCB91CEBC #xD2871F1C
  #xEFE299C9)
