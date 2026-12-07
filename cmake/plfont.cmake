# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright 2026 the ScarletNX contributors
# Horizon's shared fonts (pl:u, src/sys/horizon/service/pl.lisp): no console's, but the stand-ins ScarletNX compiles
# in (docs/refs.md [NXFONTS]): NotoSansJP-Subset.ttf, NotoSansSC-Subset.ttf, NotoSansTC-Subset.ttf,
# NotoSansKR-Subset.ttf and yuzu's font_nintendo_extended.cpp. The build reads them from the folder
# XSPE_PL_FONT_DIR, or from ScarletNX's package cache (<XSPE_SCARLETNX_DIR>/.cache/cpm) when that option is empty;
# a file is taken from the folder itself or from two levels below it (CPM's <package>/<version>/). tools/plfont
# gives each cmap the console fonts' private-use characters and writes the bytes as <build>/gen/xspe_plfont.c,
# which the binary compiles with CTIL_PL_FONTS (the unix resolute's host_pl_font_size and host_pl_font_copy,
# unix.h). Neither the files nor their bytes go into git.
#
# A file that is not there is a warning, and the configure goes on: pl:u gives the types of that file no font, and
# says so once. With none of them, the binary has no font at all. The dos platform and lle have none.
set(XSPE_PL_FONT_DIR "" CACHE PATH
    "the folder of Horizon's shared font stand-ins (NotoSans{JP,SC,TC,KR}-Subset.ttf, font_nintendo_extended.cpp); empty: <XSPE_SCARLETNX_DIR>/.cache/cpm")
set(XSPE_PL_FONTS_C "")
if((XSPE_MACHINE STREQUAL "nx" OR XSPE_MACHINE STREQUAL "ounce") AND NOT XSPE_MODE STREQUAL "lle"
        AND NOT XSPE_PLATFORM STREQUAL "dos")
    set(pl_font_dir "${XSPE_PL_FONT_DIR}")
    if(pl_font_dir STREQUAL "" AND XSPE_SCARLETNX_DIR)
        set(pl_font_dir "${XSPE_SCARLETNX_DIR}/.cache/cpm")
    endif()
    set(pl_font_args "")
    set(pl_font_deps "")
    set(pl_font_missing "")
    foreach(pl_font_name NotoSansJP-Subset.ttf NotoSansSC-Subset.ttf NotoSansTC-Subset.ttf NotoSansKR-Subset.ttf
            font_nintendo_extended.cpp)
        set(pl_font_file "")
        if(NOT pl_font_dir STREQUAL "")
            file(GLOB pl_font_hits LIST_DIRECTORIES false "${pl_font_dir}/${pl_font_name}"
                "${pl_font_dir}/*/*/${pl_font_name}")
            if(pl_font_hits)
                list(SORT pl_font_hits)
                list(GET pl_font_hits 0 pl_font_file)
            endif()
        endif()
        if(pl_font_file STREQUAL "")
            list(APPEND pl_font_args -)
            list(APPEND pl_font_missing ${pl_font_name})
        else()
            list(APPEND pl_font_args ${pl_font_file})
            list(APPEND pl_font_deps ${pl_font_file})
        endif()
    endforeach()
    if(pl_font_missing)
        if(pl_font_dir STREQUAL "")
            set(pl_font_where "no folder is set (XSPE_PL_FONT_DIR, XSPE_SCARLETNX_DIR)")
        else()
            set(pl_font_where "not in ${pl_font_dir}")
        endif()
        list(JOIN pl_font_missing ", " pl_font_missing)
        message(WARNING "Horizon's shared font stand-ins ${pl_font_missing}: ${pl_font_where}. pl:u will give "
            "the fonts of those files none.")
    endif()
    if(pl_font_deps)
        add_executable(plfont ${PROJECT_SOURCE_DIR}/tools/plfont/plfont.c)
        set(XSPE_PL_FONTS_C ${XSPE_GEN_DIR}/xspe_plfont.c)
        add_custom_command(OUTPUT ${XSPE_PL_FONTS_C}
            COMMAND plfont ${XSPE_PL_FONTS_C} ${pl_font_args}
            DEPENDS plfont ${pl_font_deps}
            COMMENT "plfont: Horizon's shared font stand-ins"
            VERBATIM)
    endif()
endif()
