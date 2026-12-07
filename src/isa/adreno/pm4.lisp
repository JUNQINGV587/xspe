;;;; pm4.lisp - the a5xx-and-later command processor's packets: PKT4 (register writes) and PKT7 (opcodes), headers both ways.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; A command stream is 32-bit little-endian dwords. A packet is a header dword and its payload: from
;;;; a5xx on, the command processor takes two kinds ([MESAFD] src/freedreno/common/freedreno_pm4.h,
;;;; pm4_pkt4_hdr and pm4_pkt7_hdr; the same layout in Qualcomm's KGSL adreno_pm4types.h, cp_type4_packet
;;;; and cp_type7_packet [QCKGSL], read for facts):
;;;;
;;;;   PKT4  31..28 = 4 (CP_TYPE4_PKT), 27 the odd parity of the register, 26..8 the first register's
;;;;         offset (an encoder writes 18 bits: both sources mask it with 3FFFFh; KGSL's decoder reads
;;;;         19), 7 the odd parity of the count, 6..0 the count: COUNT payload dwords to registers REG,
;;;;         REG+1 ... (at most 127; KGSL's PM4_TYPE4_PKT_SIZE_MAX is 128, the field holds 127)
;;;;   PKT7  31..28 = 7 (CP_TYPE7_PKT), 27..24 0 (KGSL's pkt_is_type7 requires it), 23 the odd parity of
;;;;         the opcode, 22..16 the opcode (adreno_pm4_type3_packets), 15 the odd parity of the count,
;;;;         13..0 the count of payload dwords
;;;;
;;;; The odd parity bit of V makes V's 32 bits and the bit odd together: 1 when V has an even number
;;;; of ones (pm4_odd_parity_bit's ~0x6996 table; KGSL's 0x9669). A header whose parity bits are wrong
;;;; is no packet (pkt_is_type4/7 in both): ADRENO-PKT-VALID says so.
;;;;
;;;; At compile time, (adreno-op "CP_DRAW_INDX_OFFSET") is the opcode the model's chip gives the name
;;;; (adreno_pm4_type3_packets reuses numbers across generations: 2Fh is CP_SET_BIN_DATA up to a4xx,
;;;; CP_SET_BIN_DATA5 from a5xx), (adreno-op-name #x38) the name of a number.

(in-package :isa.adreno)

(defun adreno-odd-parity (v)
  "1 when V (32 bits) has an even number of ones: the bit that makes the count odd"
  (declare (type u32 v))
  (logxor 1 (logand (popcnt 32 v) 1)))

(defun adreno-pkt4 (reg count)
  "the PKT4 header writing COUNT dwords from register REG (REG below 40000h, COUNT below 128)"
  (declare (type u32 reg count))
  (logior #x40000000 (ash (adreno-odd-parity reg) 27) (ash (logand reg #x3FFFF) 8)
          (ash (adreno-odd-parity count) 7) (logand count #x7F)))

(defun adreno-pkt7 (op count)
  "the PKT7 header of opcode OP with COUNT payload dwords (OP below 80h, COUNT below 4000h)"
  (declare (type u32 op count))
  (logior #x70000000 (ash (adreno-odd-parity op) 23) (ash (logand op #x7F) 16)
          (ash (adreno-odd-parity count) 15) (logand count #x3FFF)))

(defun adreno-pkt-type (w)
  "4 or 7 for a PKT4 or PKT7 header (bits 31..28), else the nibble: 0-3 the older generations' types"
  (declare (type u32 w))
  (bit-field w 28 4))

(defun adreno-pkt4-reg (w) (declare (type u32 w)) (bit-field w 8 19))
(defun adreno-pkt4-count (w) (declare (type u32 w)) (bit-field w 0 7))
(defun adreno-pkt7-op (w) (declare (type u32 w)) (bit-field w 16 7))
(defun adreno-pkt7-count (w) (declare (type u32 w)) (bit-field w 0 14))

(defun adreno-pkt-valid (w)
  "1 when W is a PKT4 or PKT7 header with its parity bits right (and a PKT7's bits 27..24 zero), else 0"
  (declare (type u32 w))
  (case (adreno-pkt-type w)
    (4 (if (and (= (bit-field w 27 1) (adreno-odd-parity (adreno-pkt4-reg w)))
                (= (bit-field w 7 1) (adreno-odd-parity (adreno-pkt4-count w))))
           1 0))
    (7 (if (and (= (bit-field w 24 4) 0)
                (= (bit-field w 23 1) (adreno-odd-parity (adreno-pkt7-op w)))
                (= (bit-field w 15 1) (adreno-odd-parity (adreno-pkt7-count w))))
           1 0))
    (otherwise 0)))

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun adreno-op-of (name &optional (chip (adreno-chip)))
    (adreno-enum-value-of "adreno_pm4_type3_packets" name chip))

  (defun adreno-op-name (op &optional (chip (adreno-chip)))
    "the name the chip gives opcode OP, or nil"
    (adreno-enum-name-of "adreno_pm4_type3_packets" op chip)))

(defmacro adreno-op (name)
  "the opcode of packet NAME on the model's chip"
  (adreno-op-of name))
