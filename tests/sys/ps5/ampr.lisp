;;;; ampr.lisp - a PS5 game's file reads through libSceAmpr's command buffers and the kernel's APR.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The game's directory is the first argument: a folder the test's CMake makes, holding
;;;; Media/data.bin, "0123456789abcdef". Its id and size resolved (and again: the same id), a missing
;;;; file's error; a command buffer made, two reads written (8 bytes at 4, 4 bytes at 0), submitted
;;;; and waited for; the bytes read, the result buffer. Each line: the call and RAX.

(in-package :sys.orbis)

(defmacro t-call (label f a0 a1 a2 a3 &optional (a4 0) (a5 0) (s0 0))
  "run the HLE function F with RDI .. R9 and the first stack argument; say LABEL and RAX -> RAX"
  `(let ((c *cpu*))
     (setf (gpr 7) ,a0 (gpr 6) ,a1 (gpr 2) ,a2 (gpr 1) ,a3 (gpr 8) ,a4 (gpr 9) ,a5 (gpr 0) #xDEAD)
     (mem-write 64 (+ (gpr 4) 8) ,s0 :le)
     (,f c)
     (say 0 ,label " " (hex (gpr 0) 1))
     (gpr 0)))

(define-entry main "main" ()
  (stage-reset)
  (let* ((dir (stage-alloc 1024)) (m (stage-alloc #x1000)) (list m) (paths (+ m #x40)) (ids (+ m #x100))
         (sizes (+ m #x120)) (err (+ m #x140)) (cb (+ m #x200)) (buf (+ m #x300)) (dst (+ m #x400))
         (res (+ m #x500)) (sid (+ m #x510)))
    (setq *game-dir* dir *game-dir-len* (wrap 32 (max 0 (host-arg 0 dir 1000))))
    (setf (gpr 4) (+ m #xF00))
    (put-literal paths "/app0/Media/data.bin") (mem-write 8 (+ paths 20) 0)
    (put-literal (+ paths #x40) "/app0/Media/none.bin") (mem-write 8 (+ paths #x54) 0)
    (mem-write 64 list paths :le)
    (mem-write 64 (+ list 8) paths :le)
    (t-call "sceKernelAprResolveFilepathsToIdsAndFileSizes 2 paths" hle/scekernelaprresolvefilepathstoidsandfilesizes
            list 2 ids sizes err)
    (say 0 "  ids " (udec (mem-read 32 ids :le)) " " (udec (mem-read 32 (+ ids 4) :le))
         " sizes " (udec (mem-read 64 sizes :le)) " " (udec (mem-read 64 (+ sizes 8) :le)))
    (mem-write 64 (+ list 8) (+ paths #x40) :le)
    (mem-write 32 err 99 :le)
    (t-call "sceKernelAprResolveFilepathsToIds, the second missing" hle/scekernelaprresolvefilepathstoids
            list 2 ids err)
    (say 0 "  error index " (udec (mem-read 32 err :le)) " id " (hex (mem-read 32 (+ ids 4) :le) 1)
         " errno " (udec (mem-read 32 (errno-ea) :le)))
    (t-call "sceAmprCommandBufferConstructor" hle/sceamprcommandbufferconstructor cb 0 0 0)
    (t-call "sceAmprAprCommandBufferConstructor" hle/sceampraprcommandbufferconstructor cb 0 0 0)
    (t-call "sceAmprAprCommandBufferReadFile before a buffer" hle/sceampraprcommandbufferreadfile
            cb (+ cb #x18) (+ cb #x20) 1 dst 8 4)
    (t-call "sceAmprCommandBufferSetBuffer 0x100" hle/sceamprcommandbuffersetbuffer cb buf #x100 0)
    (t-call "sceAmprCommandBufferSetBuffer again" hle/sceamprcommandbuffersetbuffer cb buf #x100 0)
    (t-call "sceAmprAprCommandBufferReadFile 8 at 4" hle/sceampraprcommandbufferreadfile
            cb (+ cb #x18) (+ cb #x20) 1 dst 8 4)
    (t-call "sceAmprAprCommandBufferReadFile 4 at 0" hle/sceampraprcommandbufferreadfile
            cb (+ cb #x18) (+ cb #x20) 1 (+ dst 8) 4 0)
    (say 0 "  offset " (hex (mem-read 32 (+ cb 4) :le) 1) " commands " (udec (mem-read 32 (+ cb 8) :le)))
    (t-call "sceKernelAprSubmitCommandBufferAndGetResult" hle/scekernelaprsubmitcommandbufferandgetresult
            cb 3 res sid)
    (t-call "sceKernelAprWaitCommandBuffer" hle/scekernelaprwaitcommandbuffer (mem-read 32 sid :le) 0 0 0)
    (say 0 "  read '" (text (wrap 32 dst) 12) "' result " (hex (mem-read 32 res :le) 1)
         " submission " (udec (mem-read 32 sid :le)))
    (t-call "sceAmprCommandBufferReset" hle/sceamprcommandbufferreset cb 0 0 0)
    (say 0 "  offset " (hex (mem-read 32 (+ cb 4) :le) 1) " commands " (udec (mem-read 32 (+ cb 8) :le))))
  nil)
#-ctil (main)
