;;;; movie.lisp - SceMp4 and SceVideodec: no movie plays yet; each refusal is said once.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; A game plays its movies with SceMp4 (the MP4 file's H.264 and AAC units)
;;;; and SceVideodec's AVC decoder [SCARLETNX src/vita/hle/mp4.c,
;;;; videodec.c]. The media layer decodes H.264 and AAC (lib/media.lisp:
;;;; media-h264, media-aac), but no MP4 demuxer is in the kit yet (the
;;;; options are in the handoff). So SceMp4 refuses to open a file
;;;; (SCE_ERROR_ERRNO_ENOTSUP, #x80010086 (unverified)) and the game goes on
;;;; without the movie; the AVC decoder can't be made (out of memory, the
;;;; console's answer when it can't). Each is said once.

(in-package :sys.vita)

(declaim (type u32 *movie-said* *avc-said*))
(defparameter *movie-said* 0)
(defparameter *avc-said* 0)

(defvhle "sceMp4OpenFile" (path)
  (when (= *movie-said* 0)
    (setq *movie-said* 1)
    (say 0 "mp4: the movie " (text path (cstr-len path 200)) " does not play: no MP4 demuxer yet"))
  #x80010086)
(defvhle "sceMp4CloseFile" () #x80010086)
(defvhle "sceMp4StartFileStreaming" () #x80010086)
(defvhle "sceMp4GetStreamInfo" () #x80010086)
(defvhle "sceMp4EnableStream" () #x80010086)
(defvhle "sceMp4GetNextUnit" () #x80010086)
(defvhle "sceMp4GetNextUnitData" () #x80010086)
(defvhle "sceMp4Reset" () #x80010086)
(defvhle "sceMp4JumpPTS" () #x80010086)
(defvhle "sceMp4ReleaseBuffer" () 0)

;; SCE_AVCDEC_ERROR_OUT_OF_MEMORY #x80620003, INVALID_PARAM #x80620002
(defvhle "sceVideodecInitLibraryWithUnmapMem" () 0)
(defvhle "sceVideodecTermLibrary" () 0)
(defvhle "sceVideodecQueryMemSize" (type query out) (if (= out 0) #x80620002 (progn (mem-write 32 out #x100000 :le) 0)))
(defvhle "sceAvcdecQueryDecoderMemSize" (type query out) (if (= out 0) #x80620002 (progn (mem-write 32 out #x100000 :le) 0)))
(defvhle "sceAvcdecCreateDecoder" ()
  (when (= *avc-said* 0) (setq *avc-said* 1) (say 0 "avcdec: no H.264 decoder is made yet (no movie plays)"))
  #x80620003)
(defvhle "sceAvcdecDeleteDecoder" () #x80620002)
(defvhle "sceAvcdecDecodeAvailableSize" () #x80620002)
(defvhle "sceAvcdecDecode" () #x80620002)
(defvhle "sceAvcdecDecodeStop" () #x80620002)
(defvhle "sceAvcdecDecodeFlush" () #x80620002)
;; the second NID ScarletNX's spec names sceMp4GetStreamInfo, and the nine LittleBigPlanet imports that no
;; table names: refused the same way
(defvhle-nid #x8BE0E3D3 "sceMp4GetStreamInfoNamed" () #x80010086)
(defmacro defvhle-mp4-unnamed (&rest nids)
  `(progn ,@(mapcar (lambda (n) `(defvhle-nid ,n ,(format nil "SceMp4_~8,'0X" n) () #x80010086)) nids)))
(defvhle-mp4-unnamed #x32A15788 #x40C64DC0 #x6B69F900 #x94E1305D #xA7C09746 #xA870587F #xCB91CEBC #xD2871F1C
  #xEFE299C9)
