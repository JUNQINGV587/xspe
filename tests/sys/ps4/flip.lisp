;; the PS4's display through the presenter (src/sys/ps4/display.lisp): a tiled
;; (Display2DThin) 256 x 128 A8R8G8B8 buffer cleared by the GPU (a PM4 DMA_DATA
;; fill through src/isa/pm4) and drawn on by the CPU at tiled addresses, then a
;; linear A8B8G8R8 one; each flipped, detiled and shown offscreen on the real
;; device; pixels of the shown frames printed, the first written to flip.ppm.
;; After stub.lisp, display.lisp and gpu.lisp (tests/sys/ps4/tests.cmake).

(in-package :sys.ps4)

(defconstant +fb0+ #x10000000)
(defconstant +fb1+ #x10100000)
(defconstant +cb+ #x10200000)

(defun show (label x)
  (declare (type u32 x))
  (host-write-string label) (host-write-string " ") (host-write-hex x 8) (host-newline))

(defun count-line (label x)
  (declare (type u64 x))
  (host-write-string label) (host-write-string " ") (host-write-udec x) (host-newline))

(defun rect (x0 y0 x1 y1 argb)
  "fill [X0, X1) x [Y0, Y1) of the tiled buffer with ARGB"
  (declare (type u32 x0 y0 x1 y1 argb))
  (loop for y from y0 below y1 do
    (loop for x from x0 below x1 do
      (mem-write 32 (+ +fb0+ (tile-offset 10 32 x y 256 128)) argb :le))))

(define-entry main "main" ()
  ;; the GPU clears buffer 0: DMA_DATA, the data dword to 128 KiB
  (macrolet ((words (&rest ws)
               `(progn ,@(loop for w in ws for i from 0 collect `(mem-write 32 (+ +cb+ ,(* 4 i)) ,w :le)))))
    (words (pm4-header #x50 6) (ash 2 29) #xFF204080 0 +fb0+ 0 (* 256 128 4)))
  (if (/= (present:present-open 256 128 2) 0)
      (progn (host-write-string "SKIP: no Vulkan device") (host-newline))
      (progn
        (display-register 0 +fb0+ #x80000000 0 256 128 256)
        (display-register 1 +fb1+ #x80002200 1 256 128 256)
        (count-line "submit" (gpu-submit +cb+ 7))
        (rect 16 8 48 24 #xFFFF0000)                 ; red
        (rect 128 64 192 128 #xFF00FF00)             ; green
        (rect 250 0 256 2 #xFF0000FF)                ; blue, the top right corner
        (display-flip 0 77)
        (count-line "flips" *dsp-flips*)
        (count-line "shown" *dsp-shown*)
        (show "clear (5,5)" (present:host-vkp-pixel 5 5))
        (show "red (20,10)" (present:host-vkp-pixel 20 10))
        (show "red (47,23)" (present:host-vkp-pixel 47 23))
        (show "clear (48,23)" (present:host-vkp-pixel 48 23))
        (show "green (130,70)" (present:host-vkp-pixel 130 70))
        (show "green (191,127)" (present:host-vkp-pixel 191 127))
        (show "blue (255,0)" (present:host-vkp-pixel 255 0))
        (show "clear (200,100)" (present:host-vkp-pixel 200 100))
        (present:host-vkp-dump "flip.ppm")
        ;; buffer 1: linear, R G B A bytes; a horizontal ramp of red
        (dotimes (y 128)
          (dotimes (x 256)
            (mem-write 32 (+ +fb1+ (* 4 (+ x (* 256 y)))) (logior #xFF000000 (ash y 8) x) :le)))
        (display-flip 1 78)
        (count-line "shown" *dsp-shown*)
        (show "linear (0,0)" (present:host-vkp-pixel 0 0))
        (show "linear (200,100)" (present:host-vkp-pixel 200 100))
        (present:present-close))))
