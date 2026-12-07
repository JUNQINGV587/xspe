;; cellRec: the memory the recorder asks for, by video format and quality, and with the options
;; that change it (src/sys/ps3/lv2/rec.lisp)

(in-package :sys.ps3.lv2)

(hle-reset)
(defparameter *m* #x00400000)

(defun rec-mem (fmt &rest opts)
  "cellRecQueryMemSize of video format FMT with OPTS, each (kind value) -> the bytes, in MiB"
  (let ((cpu (make-cpu)) (p *m*) (o (+ *m* #x40)))
    (guest-fill p #x200 0)
    (mem-write 32 p fmt)
    (mem-write 32 (+ p 8) (length opts))
    (mem-write 32 (+ p 12) o)
    (loop for (kind value) in opts for i from 0
          do (mem-write 32 (+ o (* 16 i)) kind) (mem-write 32 (+ o (* 16 i) 8) value))
    (call cpu (hle-module "cellRec") (nid "cellRecQueryMemSize") p)
    (/ (r3 cpu) #x100000)))

(let ((cpu (make-cpu)))
  (call cpu (hle-module "cellRec") (nid "cellRecQueryMemSize") 0)
  (check "no parameters: 9 MiB" (r3 cpu) #x900000))
(check "MPEG4, qualities 0 to 4: the video's 6, 7, 8, 6, 9 MiB and 1 for the sound"
       (mapcar #'rec-mem '(#x0000 #x0100 #x0200 #x0300 #x0400)) '(7 8 9 7 10))
(check "AVC main and base profiles: 8 or 9, and 1"
       (mapcar #'rec-mem '(#x1000 #x1100 #x2300 #x2200)) '(9 10 9 10))
(check "MPEG4 HD: 6, 7 or 16, and 1" (mapcar #'rec-mem '(#x4000 #x4100 #x4200 #x4600)) '(7 7 8 17))
(check "MJPEG: 3, 4, 7 or 13, no sound of its own" (mapcar #'rec-mem '(#x3000 #x3100 #x3600 #x3700)) '(3 4 7 13))
(check "the host's audio input mixed in: 1 more for MJPEG and MPEG4 HD below HD720"
       (list (rec-mem #x3000 (list cell_rec_option_audio_input 1)) (rec-mem #x3000 (list cell_rec_option_audio_input 0))
             (rec-mem #x4100 (list cell_rec_option_audio_input_mix_vol 0)) (rec-mem #x4600 (list cell_rec_option_video_input 1))
             (rec-mem #x0000 (list cell_rec_option_audio_input 1)))
       '(4 3 8 17 7))
(check "the memory reduced: 2 for MPEG4 HD middle and large, else 3; 0 when it is all of it"
       (list (rec-mem #x4100 (list cell_rec_option_reduce_memsize 1)) (rec-mem #x0200 (list cell_rec_option_reduce_memsize 1))
             (rec-mem #x0200 (list cell_rec_option_reduce_memsize 0)) (rec-mem #x3000 (list cell_rec_option_reduce_memsize 1)))
       '(5 6 9 0))
(let ((cpu (make-cpu)))
  (guest-fill *m* 16 0)
  (mem-write 32 (+ *m* 8) #xFFFFFFFF)
  (call cpu (hle-module "cellRec") (nid "cellRecQueryMemSize") *m*)
  (check "a negative count of options: none read" (r3 cpu) #x700000))
