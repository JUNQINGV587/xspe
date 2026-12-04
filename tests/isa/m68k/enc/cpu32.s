bgnd
lpstop #0x2000
tblu.b (%a0),%d0
tbls.w %d1:%d2,%d0
tblun.l (%a0),%d0
tblsn.b %d1:%d2,%d0
