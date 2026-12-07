# SPDX-License-Identifier: GPL-3.0-or-later
# The Amberlith releases the amberlith_* tests boot (tests/amberlith/tests.cmake). The disc tests:
# scarletnx/amberlith's v1.22.0, at commit ad29b47, which carries each image with its .sha256, its files
# named by the version alone. Each test holds the image it is given to these, a file's name then its
# sha256; the PS1's release file is a zip of its CUE and its BIN, which the test takes unpacked.
set(XSPE_AMBERLITH_RELEASE "https://github.com/scarletnx/amberlith/releases/tag/v1.22.0")
# amberlith-ps1-disc-1.22.0.zip, d72edd85e5bc3e8960857262928d21aa9f4ab09c14f8fc9e225e044312e7228c
set(XSPE_AMBERLITH_PS1 "amberlith.cue=2addde44bee6857e768af3817500b27a5d247359c8a86cb1a15c68541833fd33"
    "amberlith.bin=f804200e158b79af505ce0cdcdcd4c84838312abd3e95000475ac75eaa595137")
set(XSPE_AMBERLITH_PS2 "amberlith-ps2-1.22.0.iso=cd1952b970d1cf5d6b825ff3a6f769dc26460f799d351b3d0bcd878d35a73885")
set(XSPE_AMBERLITH_PS3 "amberlith-ps3-1.22.0.iso=71a9007bf55d30a77f9a685c0df0a407f2ca6dfeb3c30f49dd73d300fcb35c22")
# The Vita's VPK stays at the release v1.7.0, which carries it with its .sha256.
set(XSPE_AMBERLITH_VITA_RELEASE "https://github.com/scarletnx/amberlith/releases/tag/v1.7.0")
set(XSPE_AMBERLITH_VPK "amberlith-1.7.0.vpk=68ff29241d2ea7a8918f3aa9c3234bebf8fef3cc818a0e1b9204188a28809b2a")
# Where amberlith_ps3_disc cuts the PS3's run: its 720th case, "wimsy: level 2 as asked passes near and far,
# ...", one of the judge's Wimsy references, ends after 40 and before 50 billion instructions, and the 721st
# is still running at 100 billion: at 60 billion, about three minutes, the run has reported the first 720.
set(XSPE_AMBERLITH_PS3_INSNS 60000000000)
# Where amberlith_vita_vpk cuts the Vita's run: at 15 billion instructions it has reported its first 714
# cases, the last "wimsy: sprites cover one another in order, ..."; the judge's Wimsy references after it take
# longer: 717 cases are reported at 20 billion, 719 at 30, 720 at 60. 15 billion is about a minute of CPU
# recompiled, two interpreted.
set(XSPE_AMBERLITH_VITA_INSNS 15000000000)
# The 3DS's build amberlith_ctr_3dsx runs: the release v1.11.0, the first with the 3DS's kernel suite (ctr-svc,
# 1.8.0) in a release, which carries the 3DSX with its .sha256.
set(XSPE_AMBERLITH_CTR_RELEASE "https://github.com/scarletnx/amberlith/releases/tag/v1.11.0")
set(XSPE_AMBERLITH_3DSX "amberlith-1.11.0.3dsx=23bba77362aeedb80dabb34139bfceaacc316809e2854fff1f992bba1684c0ca")
# Where amberlith_ctr_3dsx cuts the 3DS's run: at 20 billion instructions it has reported its first 713 cases,
# the last "wimsy: level 2's world, view and textures are where and what worked out by hand", every 3DS family
# still after the judge's Wimsy references; about 75 s of CPU recompiled, 230 interpreted.
set(XSPE_AMBERLITH_CTR_INSNS 20000000000)
# The families the 3DS's test names in the mode file: all the 3DS frontend has
set(XSPE_AMBERLITH_CTR_MODE "quick libc clocks kernel")
# The Switch's builds the amberlith_nx_nro and amberlith_ounce_exefs tests run: the release v1.7.0, which
# carries each file with its .sha256. The Switch 2's release file is a zip of its ExeFS folder, exefs/main
# and exefs/main.npdm, which the test takes unpacked.
set(XSPE_AMBERLITH_SWITCH_RELEASE "https://github.com/scarletnx/amberlith/releases/tag/v1.7.0")
set(XSPE_AMBERLITH_NRO "amberlith-1.7.0.nro=8c56c6d04c36443e13f502704b6d516225f27fdb202c65175ae6468fdfc0edca")
# amberlith-ounce-1.7.0.zip, 906007a74ea5efd3999afe6d193a457ce0d8c2232fb47d3d70faa2e355aed60a
set(XSPE_AMBERLITH_OUNCE "exefs/main=050d4800fabea67c8a8ac9220c30a94c5a46739e005a4a1dd0e46ceafbbbf11f"
    "exefs/main.npdm=9f62f6ac44877e03984f59f5c107da1666bcccf10cc5da176cefdcb6263c5593")
# The families the Switch's tests name in the mode file: those that need neither NVN nor the hooks mode,
# the processor (cpu), the kernel (its sched and svc suites), the services (service) and the display's
# binder (display: vi, nvdrv's buffers and nvflinger). Amberlith 1.7.0 has no suite of nvdrv's own.
set(XSPE_AMBERLITH_SWITCH_MODE "quick cpu kernel service display")
# Where amberlith_nx_nro and amberlith_ounce_exefs cut the Switch's runs: at 20 billion instructions each
# build has reported its first 720 cases, the last "wimsy: level 2's world, view and textures are where and
# what worked out by hand", every family of the mode file still after the judge's Wimsy references; about
# 95 s of CPU (nx hle, nx mle and ounce mle), 120 s (ounce hle). The whole run reaches the families after about
# 400 billion instructions, half an hour.
set(XSPE_AMBERLITH_SWITCH_INSNS 20000000000)
