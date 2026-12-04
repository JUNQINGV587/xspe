bkpt #3
move.w %ccr,%d0
movec %vbr,%d0
movec %d1,%sfc
moves.l (%a0),%d0
moves.w %d1,(%a0)
rtd #8
