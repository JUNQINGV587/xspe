# SPDX-License-Identifier: GPL-3.0-or-later
# vkcost: the GPU and CPU price of Vulkan commands on this machine's GPU, for the
# rows of a GPU cost model (README.md). Built with -DXSPE_BUILD_VKCOST=ON, or on its
# own: cmake -S tools/vkcost -B build-vkcost && cmake --build build-vkcost
cmake_minimum_required(VERSION 3.21)
if(PROJECT_IS_TOP_LEVEL OR NOT DEFINED PROJECT_NAME)
    project(vkcost C)
endif()
find_package(Vulkan REQUIRED COMPONENTS glslc)

set(vkcost_shaders tri.vert trivial.frag medium.frag heavy.frag trivial.comp medium.comp heavy.comp)
set(vkcost_gen ${CMAKE_CURRENT_BINARY_DIR}/vkcost-spv)
set(vkcost_incs)
foreach(s ${vkcost_shaders})
    add_custom_command(OUTPUT ${vkcost_gen}/${s}.inc
        COMMAND ${CMAKE_COMMAND} -E make_directory ${vkcost_gen}
        COMMAND Vulkan::glslc --target-env=vulkan1.3 -O -mfmt=c -o ${vkcost_gen}/${s}.inc
            ${CMAKE_CURRENT_SOURCE_DIR}/${s}
        DEPENDS ${CMAKE_CURRENT_SOURCE_DIR}/${s}
        COMMENT "glslc ${s}")
    list(APPEND vkcost_incs ${vkcost_gen}/${s}.inc)
endforeach()

add_executable(vkcost vkcost.c ${vkcost_incs})
set_target_properties(vkcost PROPERTIES C_STANDARD 99 C_STANDARD_REQUIRED ON C_EXTENSIONS OFF)
target_include_directories(vkcost PRIVATE ${vkcost_gen})
target_compile_options(vkcost PRIVATE -Wall -Wextra -Wno-missing-field-initializers)
target_link_libraries(vkcost PRIVATE Vulkan::Vulkan ${CMAKE_DL_LIBS})
if(WIN32)
    target_link_libraries(vkcost PRIVATE setupapi)
else()
    target_link_libraries(vkcost PRIVATE m)
endif()

# the case set against its version (README.md, "Versions"): vkcost --list fails when they differ
if(PROJECT_IS_TOP_LEVEL)
    enable_testing()
endif()
add_test(NAME vkcost_cases COMMAND vkcost --list)

# vkcost.c's pure parts with no GPU: a Windows PNP id's revision (mocked ids, on every system), the SHA-256
add_executable(vkcost_units test_units.c ${vkcost_incs})
set_target_properties(vkcost_units PROPERTIES C_STANDARD 99 C_STANDARD_REQUIRED ON C_EXTENSIONS OFF)
target_include_directories(vkcost_units PRIVATE ${vkcost_gen} ${CMAKE_CURRENT_SOURCE_DIR})
target_compile_options(vkcost_units PRIVATE -Wall -Wextra -Wno-missing-field-initializers)
target_link_libraries(vkcost_units PRIVATE Vulkan::Vulkan ${CMAKE_DL_LIBS})
if(WIN32)
    target_link_libraries(vkcost_units PRIVATE setupapi)
else()
    target_link_libraries(vkcost_units PRIVATE m)
endif()
add_test(NAME vkcost_units COMMAND vkcost_units ${CMAKE_CURRENT_BINARY_DIR})
# --driver's refusals, and lavapipe through the loader and through --driver where the system has it
if(NOT WIN32)
    add_library(vkcost_notdriver SHARED notdriver.c)
    find_library(VKCOST_LVP NAMES vulkan_lvp)
    find_file(VKCOST_LVP_ICD lvp_icd.${CMAKE_SYSTEM_PROCESSOR}.json PATHS /usr/share/vulkan/icd.d /etc/vulkan/icd.d)
    set(vkcost_lvp)
    if(VKCOST_LVP AND VKCOST_LVP_ICD)
        set(vkcost_lvp -DLVP=${VKCOST_LVP} -DLVP_ICD=${VKCOST_LVP_ICD})
    endif()
    add_test(NAME vkcost_driver COMMAND ${CMAKE_COMMAND} -DVKCOST=$<TARGET_FILE:vkcost>
        -DNOTDRIVER=$<TARGET_FILE:vkcost_notdriver> -DOUT=${CMAKE_CURRENT_BINARY_DIR}/test_driver ${vkcost_lvp}
        -P ${CMAKE_CURRENT_SOURCE_DIR}/test_driver.cmake)
endif()

# --missing-from on folders test_scripts.py makes: each refusal with its values, and with lavapipe another GPU and
# driver refused and a folder of case set 1 completed by exactly the cases it lacks
find_package(Python3 COMPONENTS Interpreter)
if(Python3_Interpreter_FOUND)
    set(vkcost_missing_lvp)
    if(NOT WIN32 AND VKCOST_LVP_ICD)
        set(vkcost_missing_lvp --lvp-icd ${VKCOST_LVP_ICD})
    endif()
    add_test(NAME vkcost_missing COMMAND Python3::Interpreter ${CMAKE_CURRENT_SOURCE_DIR}/test_scripts.py
        --vkcost $<TARGET_FILE:vkcost> ${vkcost_missing_lvp})
endif()
