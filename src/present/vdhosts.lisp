;;;; vdhosts.lisp - the platform's screen for a picture in memory (the Voodoo's and the SGX's): a window, or offscreen.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; A build whose GPU host is the Voodoo shows on the card when there is one (it drives the
;;;; monitor: src/isa/voodoo/display.lisp). With no card the reference Voodoo draws into memory,
;;;; and the presenter reads its front buffer back through the LFB and gives the picture to the
;;;; platform here, as the vulkan resolute's device layer shows Vulkan's frame: in a window, or
;;;; offscreen, kept for a shot and written as PPMs with <PREFIX>_PRESENT_DUMP. The resolute
;;;; tools/ctil/resolute/screen gives them on unix (its window is the sdl3 resolute's); the dos
;;;; resolute answers "no screen" (the card is the screen there). The reference bodies here are
;;;; offscreen with nothing kept.

(in-package :present)

;; MODE 0 a window when a display is there, else offscreen; 1 a window; 2 offscreen -> 0, -2 no
;; window, -5 a display is there and the build has no window
(defhost host-scr-open ((width u32) (height u32) (mode u32)) s32 (if (= mode 1) -2 0))
;; pixel I of the next picture: R in the low byte, alpha in the top
(defhost host-scr-put ((i u32) (rgba u32)) nil nil)
;; the picture of WIDTH x HEIGHT (rows packed) shown -> 0, or -1
(defhost host-scr-show ((width u32) (height u32)) s32 0)
;; 1 once the window was asked to close
(defhost host-scr-poll () s32 0)
;; the last picture as a PPM file at PATH -> 0, or -1
(defhost host-scr-dump ((path string)) s32 -1)
(defhost host-scr-close () nil nil)

;; the window's title, a character a call (the run layer's names, src/run/machine.lisp, as on Vulkan): the
;; screen resolute sets no title yet (a gap, named here), so these take the characters and drop them
(defun host-vkp-title (c) (declare (type u32 c) (ignore c)) nil)
(defun host-vkp-title-fact (which) (declare (type u32 which) (ignore which)) nil)

;; what the run layer reads of the presenter for the title: open, and the frames shown (the frame files keep it)
(defstruct (present (:conc-name pr-))
  (open 0 :type u1)
  (frames 0 :type u64))
(declaim (type present *present*))
(defvar *present* (make-present))
