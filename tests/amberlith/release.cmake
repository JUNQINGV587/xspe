# SPDX-License-Identifier: GPL-3.0-or-later
# The Amberlith releases the amberlith_* tests boot (tests/amberlith/tests.cmake). The disc tests:
# scarletnx/amberlith's prerelease nightly-2026-12-03-e72f522, version 1.2.0 at commit e72f522, which carries each image with
# its .sha256. Each test holds the image it is given to these, a file's name then its sha256; the PS1's
# release file is a zip of its CUE and its BIN, which the test takes unpacked.
set(XSPE_AMBERLITH_RELEASE "https://github.com/scarletnx/amberlith/releases/tag/nightly-2026-12-03-e72f522")
# amberlith-ps1-disc-1.2.0-e72f522.zip, 61af6fed1c267f248c527f08777cfec50ff250e79731b4dd61063f2e7cbced23
set(XSPE_AMBERLITH_PS1 "amberlith.cue=2addde44bee6857e768af3817500b27a5d247359c8a86cb1a15c68541833fd33"
    "amberlith.bin=c6d914eb1c0913c2ee57124e37697e66d5bd6d214587fa6646b0d7757baa99d2")
set(XSPE_AMBERLITH_PS2 "amberlith-ps2-1.2.0-e72f522.iso=9b6e37f4f721741dff447a2c903ae64d7a6bde97f424a4d1431850a628ba87c3")
set(XSPE_AMBERLITH_PS3 "amberlith-ps3-1.2.0-e72f522.iso=8a2fc704ad7f98a881901975956e53188ac6b0475b5b04f41fadf66afe875149")
# Where amberlith_ps3_disc cuts the PS3's run: its 720th case, "wimsy: level 2 as asked passes near and far,
# ...", one of the judge's Wimsy references, ends after 40 and before 50 billion instructions, and the 721st
# is still running at 100 billion: at 60 billion, about three minutes, the run has reported the first 720.
set(XSPE_AMBERLITH_PS3_INSNS 60000000000)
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
