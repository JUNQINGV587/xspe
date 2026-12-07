;;;; lower.lisp - ir3's decoder and the packet headers lowered to C, on words of a real a640 command stream.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The words are from Mesa's reference decode of a Vulkan draw on an a640 ([MESAFD],
;;;; src/freedreno/tests/reference/dEQP-VK.draw.indirect_draw.indexed.indirect_draw_count.triangle_list.log),
;;;; where its ir3 disassembler and cffdump name them: the comments say what they printed.

(in-package :isa.adreno)

(defparameter *shader*
  (coerce
   (list #x00080009 #x42bc080b              ; (nop3) cmps.s.eq r2.w, r2.y, r2.x
         #x10040004 #x64858008              ; sel.b32 r2.x, r1.x, r2.w, c1.x
         #x00002000 #x47300002              ; bary.f r0.z, 0, r0.x
         #x00002003 #x47308005              ; bary.f (ei)r1.y, 3, r0.x
         #x00000000 #x03000000)             ; end
   '(simple-array (unsigned-byte 32) (*))))
(declaim (type (simple-array (unsigned-byte 32) (10)) *shader*))

(defparameter *headers*
  (coerce
   (list #x70460001                         ; CP_EVENT_WRITE (46), 2 dwords
         #x40bb0801                         ; write SP_UPDATE_CNTL (bb08)
         #x70268000                         ; CP_WAIT_FOR_IDLE (26), 1 dword
         #x48ae0401                         ; write SP_NC_MODE_CNTL_2 (ae04)
         #x70320007                         ; CP_LOAD_STATE6_GEOM (32), 8 dwords
         #x70468001)                        ; CP_EVENT_WRITE's with its count's parity bit wrong: no packet
   '(simple-array (unsigned-byte 32) (*))))
(declaim (type (simple-array (unsigned-byte 32) (6)) *headers*))

(define-entry main "main" ()
  (dotimes (k 5)
    (let ((i (ir3-decode (aref *shader* (* 2 k)) (aref *shader* (+ (* 2 k) 1)))))
      (host-write-dec k)
      (host-write-string ": ")
      (ir3-say-op i)
      (host-newline)))
  (dotimes (k 6)
    (let ((w (aref *headers* k)))
      (host-write-hex w 8)
      (if (= (adreno-pkt-type w) 7)
          (progn (host-write-string " PKT7 opcode ")
                 (host-write-hex (adreno-pkt7-op w) 2)
                 (host-write-string " count ")
                 (host-write-dec (adreno-pkt7-count w))
                 (host-write-string (if (= (adreno-pkt7 (adreno-pkt7-op w) (adreno-pkt7-count w)) w) " re-encodes" " differs")))
          (progn (host-write-string " PKT4 register ")
                 (host-write-hex (adreno-pkt4-reg w) 4)
                 (host-write-string " count ")
                 (host-write-dec (adreno-pkt4-count w))
                 (host-write-string (if (= (adreno-pkt4 (adreno-pkt4-reg w) (adreno-pkt4-count w)) w) " re-encodes" " differs"))))
      (host-write-string (if (= (adreno-pkt-valid w) 1) ", valid" ", not a packet"))
      (host-newline))))

#-ctil (main)
