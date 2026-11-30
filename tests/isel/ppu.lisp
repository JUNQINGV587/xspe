;; PPU -> x86-64: covering each single-result PPU instruction with x86-64 forms,
;; cheapest first (znver4 by default), each covering checked against the PPU
(in-package :lps3.isel)
(print-ppu-x86 8)
