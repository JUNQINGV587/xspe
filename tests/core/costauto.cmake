# SPDX-License-Identifier: GPL-3.0-or-later
# XSPE_COST_CPU=auto and XSPE_COST_GPU=auto (cmake/costauto.cmake): what each
# CPU core and GPU maps to. cmake -DSRC=<source tree> -P costauto.cmake
cmake_minimum_required(VERSION 3.28)
include(${SRC}/cmake/costauto.cmake)
set(failed "")
foreach(c "skylake;skl" "coffeelake;skl" "cascadelake;skx" "sapphirerapids;glc" "alderlake;glc"
          "raptorlake;rpl" "znver1;znver1" "znver2;znver2" "znver3;znver3" "znver4;znver4"
          "znver5;znver4" "x86-64;generic" "haswell;generic" "icelake-client;generic"
          "bdver4;generic" "btver2;generic" ";generic")
    list(GET c 0 march)
    list(GET c 1 want)
    xspe_cost_cpu_for(got "${march}")
    message(STATUS "cpu '${march}' -> ${got}")
    if(NOT got STREQUAL want)
        string(APPEND failed "\n  cpu '${march}': ${got}, not ${want}")
    endif()
endforeach()
# vendorID (decimal), deviceName, the model
set(gpus
    4318 "NVIDIA GeForce GT 1030" gt1030
    4318 "NVIDIA GeForce RTX 3060 Ti" ga104
    4318 "NVIDIA GeForce RTX 4090" rtx4090
    4318 "NVIDIA GeForce RTX 4090 Laptop GPU" generic
    4318 "NVIDIA GeForce RTX 3060" generic
    4318 "NVIDIA GeForce GTX 1050 Ti" generic
    4098 "AMD Custom GPU 0405 (RADV VANGOGH)" vangogh
    4098 "AMD Custom GPU 0932 (RADV VANGOGH)" vangogh
    4098 "AMD Custom GPU 0932" vangogh
    4098 "AMD Radeon RX 6800 XT (RADV NAVI21)" generic
    4203 "Apple M5" apple-m5
    4203 "Apple M1" generic
    32902 "Intel(R) UHD Graphics 630 (CFL GT2)" generic
    65541 "llvmpipe (LLVM 19.1.7, 256 bits)" generic
    0 "NVIDIA GeForce GT 1030" generic
    "" "" generic)
list(LENGTH gpus n)
set(i 0)
while(i LESS n)
    math(EXPR j "${i} + 1")
    math(EXPR k "${i} + 2")
    list(GET gpus ${i} vendor)
    list(GET gpus ${j} name)
    list(GET gpus ${k} want)
    xspe_cost_gpu_for(got "${vendor}" "${name}" ${SRC})
    message(STATUS "gpu ${vendor} '${name}' -> ${got}")
    if(NOT got STREQUAL want)
        string(APPEND failed "\n  gpu ${vendor} '${name}': ${got}, not ${want}")
    endif()
    math(EXPR i "${i} + 3")
endwhile()
if(failed)
    message(FATAL_ERROR "cost auto mapping:${failed}")
endif()
