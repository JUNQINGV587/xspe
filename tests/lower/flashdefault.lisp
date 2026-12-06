;; the firmware's flash on the unix resolute without --flash: /dev_flash is FS-ROOT/dev_flash, the
;; setting's default, when that is a directory, and the kit says so the first time the guest looks
;; at the flash. tests/CMakeLists.txt makes that directory, with one file, before the run.
(in-package :sys.ps3.lv2)

(defvar *cpu* (make-ppu))
(declaim (type ppu *cpu*))

(defconstant mem #x00100000)

(defmacro say (label value)
  `(progn (host-write-string ,label)
          (host-write-string " ")
          (host-write-hex ,value 8)
          (host-newline)))

;; the guest string literal S at EA -> EA
(defmacro lit (ea s) `(progn (guest-write-literal ,ea ,s) ,ea))

(define-entry main "main" ()
  (hle-reset)
  (let ((cpu *cpu*) (p (+ mem #x100)) (fd (+ mem #x900)) (n (+ mem #x910)) (sb (+ mem #x980)) (buf (+ mem #xA00)))
    (say "stat the flash" (call-hle "sys_fs" "cellFsStat" cpu (lit p "/dev_flash") sb))
    (say "mode" (mem-read 32 sb))
    (say "open" (call-hle "sys_fs" "cellFsOpen" cpu (lit p "/dev_flash/data/a.txt") 0 fd 0 0))
    (say "read" (call-hle "sys_fs" "cellFsRead" cpu (mem-read 32 fd) buf 100 n))
    (host-tty-write 0 buf (wrap 32 (mem-read 64 n)))
    (host-newline)
    (say "close" (call-hle "sys_fs" "cellFsClose" cpu (mem-read 32 fd)))
    (say "open for writing" (call-hle "sys_fs" "cellFsOpen" cpu p 1 fd 0 0)))
  (host-process-exit 0))
