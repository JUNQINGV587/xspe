# SPDX-License-Identifier: GPL-3.0-or-later
# The Switch's T210 as a bus (src/sys/nx/soc), in a build with its devices
# (the lle mode): its CCPLEX blocks reached at their physical
# addresses as fusee's SetupCpu and StartCpu reach them, no CPU.
if(XSPE_SOC)
    xspe_eval_test(nx_soc ${XSPE_CORE} ${XSPE_LIB} ${XSPE_A64} ${XSPE_HORIZON} ${XSPE_NX}
        ${XSPE_DEV} ${XSPE_GIC} ${XSPE_I2C} ${XSPE_GPIO} ${XSPE_FB} ${XSPE_SDCARD} ${XSPE_SDHCI} ${XSPE_TEGRA}
        ${XSPE_SOC} ${CMAKE_CURRENT_LIST_DIR}/soc.lisp)
endif()
# The CCPLEX (src/sys/nx/ccplex): the a57 model's cores on that bus, their
# release and warm reset, the exclusive monitors' events.
if(XSPE_CCPLEX)
    xspe_eval_test(nx_ccplex ${XSPE_CORE} ${XSPE_LIB} ${XSPE_A64} ${XSPE_HORIZON} ${XSPE_NX}
        ${XSPE_DEV} ${XSPE_GIC} ${XSPE_I2C} ${XSPE_GPIO} ${XSPE_FB} ${XSPE_SDCARD} ${XSPE_SDHCI} ${XSPE_TEGRA}
        ${XSPE_SOC} ${XSPE_CCPLEX} ${CMAKE_CURRENT_LIST_DIR}/ccplex.lisp)
endif()
