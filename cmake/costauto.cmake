# SPDX-License-Identifier: GPL-3.0-or-later
# XSPE_COST_CPU=auto and XSPE_COST_GPU=auto: the committed cost model of the
# building system's CPU core and GPU (docs/cost.md). Functions only, used by
# cmake/hostcpu.cmake, cmake/hostgpu.cmake and the test cost_auto
# (tests/core/costauto.cmake).

# OUT: the x86-64 model (src/isa/x86/cost/<model>.lisp) of the core
# -march=native resolves to (MARCH: clang's -target-cpu, gcc's -march=): the
# closest microarchitecture a model of the same core exists for; generic (core's
# generic-cpu) for any other, or none
function(xspe_cost_cpu_for out march)
    set(m generic)
    if(march MATCHES "^(skylake|kabylake|coffeelake|cometlake|whiskeylake|amberlake)$")
        set(m skl)
    elseif(march MATCHES "^(skylake-avx512|cascadelake|cooperlake)$")
        set(m skx)
    elseif(march MATCHES "^(alderlake|sapphirerapids|emeraldrapids|goldencove)$")
        set(m glc)
    elseif(march MATCHES "^(raptorlake|meteorlake)$")
        set(m rpl)
    elseif(march MATCHES "^znver([1-4])$")
        set(m znver${CMAKE_MATCH_1})
    elseif(march MATCHES "^znver[5-9]$")
        set(m znver4)
    endif()
    set(${out} ${m} PARENT_SCOPE)
endfunction()

# OUT: the SPIR-V model (src/isa/spirv/cost/<model>.lisp, under SRC, the source
# tree) measured on the GPU vulkaninfo reports as VENDOR (vendorID, decimal) and
# NAME (deviceName), the card ucas measured by the name its driver gives it;
# generic (the median of the measured cards) for any other. NVIDIA 0x10de
# (4318): the GT 1030 (GP108), the RTX 3060 Ti (GA104), the RTX 4090 (AD102;
# not the 4090 Laptop GPU, an AD103). AMD 0x1002 (4098): the Steam Deck's
# VanGogh, "AMD Custom GPU 0405" or "0932", "(RADV VANGOGH)" under RADV.
# Apple 0x106b (4203): the Apple M5 (applegpu_g17g), "Apple M5".
function(xspe_cost_gpu_for out vendor name src)
    # vendorID, deviceName regex, model
    set(map
        4318 "^NVIDIA GeForce GT 1030$" gt1030
        4318 "^NVIDIA GeForce RTX 3060 Ti$" ga104
        4318 "^NVIDIA GeForce RTX 4090$" rtx4090
        4098 "VANGOGH" vangogh
        4098 "^AMD Custom GPU 0(405|932)" vangogh
        4203 "^Apple M5$" apple-m5)
    set(m generic)
    list(LENGTH map n)
    set(i 0)
    while(i LESS n)
        math(EXPR j "${i} + 1")
        math(EXPR k "${i} + 2")
        list(GET map ${i} v)
        list(GET map ${j} re)
        list(GET map ${k} model)
        if(vendor STREQUAL v AND name MATCHES "${re}" AND EXISTS ${src}/src/isa/spirv/cost/${model}.lisp)
            set(m ${model})
            break()
        endif()
        math(EXPR i "${i} + 3")
    endwhile()
    set(${out} ${m} PARENT_SCOPE)
endfunction()
