;; the Orbis HLE's writable files lowered to C with the unix resolute: "/data", the user's folder a homebrew
;; program writes, is the host directory ps4/data below $KIT_FS_ROOT, made on its first use; a folder made, a file
;; written there, read back, its size, the host's own path of it, the file removed; a name that only begins with
;; "/data" is no mount, and the save data's unmount refuses "/data". The test removes an earlier run's file first;
;; its folder stays, so the mkdir says made or there (EEXIST, #x80020011) alike.
(in-package :sys.orbis)

(defconstant +t-mem+ #x00100000)

(defmacro t-say (label value)
  `(progn (host-write-string ,label) (host-write-string " ") (host-write-hex (wrap 64 ,value) 1) (host-newline)))

;; the guest string literal S, NUL-terminated, at EA -> EA
(defmacro t-lit (ea s) `(progn (mem-write 8 (+ ,ea (put-literal ,ea ,s)) 0) ,ea))

(define-entry main "main" ()
  (stage-reset)
  (let ((dir (+ +t-mem+ #x100)) (file (+ +t-mem+ #x200)) (host (+ +t-mem+ #x300)) (buf (+ +t-mem+ #x400))
        (st (+ +t-mem+ #x500)) (other (+ +t-mem+ #x600)))
    (t-lit dir "/data/orbisfs")
    (t-lit file "/data/orbisfs/f.txt")
    ;; an earlier run's leftovers
    (path-unlink file)
    (t-say "mount of /data/orbisfs" (mount-of dir))
    (t-say "mount of /data" (mount-of (t-lit other "/data")))
    (t-say "mount of /datax" (mount-of (t-lit other "/datax/y")))
    (let ((r (path-mkdir dir)))
      (t-say "mkdir, made or there" (if (= r (kerr -17)) 0 r)))
    (let ((fd (file-open file (logior 1 #x200 #x400))))
      (t-say "open for writing" fd)
      (t-say "write" (fd-write (wrap 64 fd) (t-lit buf "hello") 5))
      (t-say "close" (fd-close (wrap 64 fd))))
    (t-say "stat" (path-stat file st))
    (t-say "size" (mem-read 64 (+ st 72) :le))
    (t-say "the host's ps4/data/orbisfs/f.txt"
           (host-fs-stat (wrap 32 host) (put-literal host "/ps4/data/orbisfs/f.txt")))
    (let ((fd (file-open file 0)))
      (guest-zero (wrap 32 buf) 16)
      (t-say "read" (fd-read-at (wrap 64 fd) buf 16))
      (host-write-bytes (wrap 32 buf) 5)
      (host-newline)
      (fd-close (wrap 64 fd)))
    (t-say "unmount /data" (sd-umount (t-lit other "/data")))
    (t-say "unlink" (path-unlink file))
    (t-say "stat after" (path-stat file st)))
  nil)
#-ctil (main)
