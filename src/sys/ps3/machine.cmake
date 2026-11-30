# SPDX-License-Identifier: GPL-3.0-or-later
# The PlayStation 3: the Cell's PPU (PowerPC, Cell model) and SPUs, the
# RSX; LV2 and the sce libraries as HLE, the loader. src/files.cmake loads
# the guest ISAs, then src/sys/ps3/files.cmake (the machine's glue to the
# presenter), then these areas in order.
set(LPS3_GUESTS ppc spu rsx)
set(LPS3_MACHINE_AREAS sys/ps3/lv2 sys/ps3/loader)
