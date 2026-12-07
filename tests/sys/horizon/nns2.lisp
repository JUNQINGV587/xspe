;; The Switch 2 SDK's hooks of nn::pl and nn::audio's audio ins
;; (src/sys/horizon/nn/pl.lisp, audio.lisp), their bodies called as the
;; trap calls them (the CPU, then the declaration's arguments), with the
;; machine's parameters of the build of the test: ListAudioIns names the
;; built-in "Microphone" on the Switch 2 (ScarletNX's nnaudio_list_ins at
;; 6954af42) and none on the Switch; the opens of an audio in fail with
;; audio's NotFound (153-1); the built-in fonts give none, as the hooks do
;; not map pl:u's shared fonts yet.
(in-package :sys.horizon.nn)

(defconstant +infos+ #x06100000)
(defparameter *cpu* (make-a64))

(dotimes (i #x200) (ww8 (+ +infos+ i) #xAA))
(let ((n (hk/nnaudio-list-ins *cpu* +infos+ 4)))
  (format t "ListAudioIns: ~D~%" n)
  (if (= n 0)
      (format t "  the first entry left: ~2,'0X~%" (wr8 +infos+))
      (format t "  its first entry: ~S~%"
              (map 'string #'code-char (loop for i below 16 for c = (wr8 (+ +infos+ i)) until (= c 0) collect c))))
  (format t "  zero to 0x100: ~A, the next entry left: ~2,'0X~%"
          (if (= n 0) "-" (loop for i from 10 below #x100 always (= (wr8 (+ +infos+ i)) 0)))
          (wr8 (+ +infos+ #x100))))
(format t "ListAudioIns with no room: ~D~%" (hk/nnaudio-list-ins *cpu* +infos+ 0))
(format t "ListAudioIns with no array: ~D~%" (hk/nnaudio-list-ins *cpu* 0 4))
(format t "OpenAudioIn: ~X~%" (hk/nnaudio-open-in *cpu* +infos+ 0 0))
(format t "OpenAudioIn with an event: ~X~%" (hk/nnaudio-open-in-event *cpu* +infos+ 0 0 0))
(format t "OpenDefaultAudioIn: ~X~%" (hk/nnaudio-open-default-in-event *cpu* +infos+ 0 0))
(ww32 +infos+ 7)
(format t "GetBuiltInFontData: ~D~%" (hk/nnpl-get-built-in-font-data *cpu* (+ +infos+ 8) 0 1))
(format t "GetBuiltInFontDataSet: ~D, the count ~D~%"
        (hk/nnpl-get-built-in-font-data-set *cpu* +infos+ (+ +infos+ 8) (+ +infos+ #x40) 1 0 1) (wr32 +infos+))
