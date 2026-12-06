;; A container that passes half the room the last collection left it brings the next collection forward,
;; to the next call's return: three times CTIL_MAX_CHARS characters (2^20) made one call at a time, each
;; dropped at once, fill no container; CTIL_PHASE_OBJECTS (2^24) alone would come too late. Codes from 256
;; on, as the characters below 256 are one object each.

(let ((n 0) (c nil))
  (dotimes (i 3145728)
    (setq c (code-char (+ 256 (mod i 4096))))
    (setq n (+ n 1)))
  (format t "~D characters, the last ~D~%" n (char-code c)))
