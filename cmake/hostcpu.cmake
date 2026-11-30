# SPDX-License-Identifier: GPL-3.0-or-later
# The building CPU (README, "Builds are specific to the building system"):
# its x86-64 features are build-time facts, like the Vulkan limits
# (vklimits.cmake). Resolved at configure time; constants of the generated
# code (docs/cost.md, "The build CPU").
#
#   LPS3_X86_FEATURES  native: the features cmake/hostcpu.c reads with CPUID
#                      on the building CPU (the default); or a list of the
#                      x86 forms' :cpuid keywords (sse2;avx;avx2;fma;...);
#                      all: every feature (no CPU can run every form chosen)
#
# Writes <build>/gen/hostcpu.lisp (LPS3_HOST_CPU_LISP: (defhostcpu ...),
# loaded by src/isa/x86/files.cmake; instruction selection uses only forms
# whose :cpuid features it lists) and <build>/gen/hostcpu.h (the same as C
# #defines, LPS3_GEN_DIR). Sets LPS3_HOST_COST_CPU: the cost model of
# src/isa/x86/cost that matches the building CPU's core, for
# LPS3_COST_CPU=auto (src/isa/x86/files.cmake).
include_guard(GLOBAL)
set(LPS3_X86_FEATURES native CACHE STRING
    "x86-64 features instruction selection may use: native (CPUID of the building CPU), all, or a list")

set(lps3_hc_vendor unknown)
set(lps3_hc_family 0)
set(lps3_hc_model 0)
set(lps3_hc_features)
if(LPS3_X86_FEATURES STREQUAL "native")
    set(lps3_hc_bin ${PROJECT_BINARY_DIR}/CMakeFiles/hostcpu)
    execute_process(COMMAND ${CMAKE_C_COMPILER} -O1 -o ${lps3_hc_bin} ${CMAKE_CURRENT_LIST_DIR}/hostcpu.c
        RESULT_VARIABLE rc ERROR_VARIABLE err)
    if(NOT rc EQUAL 0)
        message(FATAL_ERROR "hostcpu: cannot compile cmake/hostcpu.c: ${err}")
    endif()
    execute_process(COMMAND ${lps3_hc_bin} OUTPUT_VARIABLE out RESULT_VARIABLE rc)
    if(NOT rc EQUAL 0)
        message(FATAL_ERROR "hostcpu: the probe failed")
    endif()
    string(REPLACE "\n" ";" lines "${out}")
    foreach(l ${lines})
        if(l MATCHES "^vendor (.*)$")
            set(lps3_hc_vendor ${CMAKE_MATCH_1})
        elseif(l MATCHES "^family ([0-9]+)$")
            set(lps3_hc_family ${CMAKE_MATCH_1})
        elseif(l MATCHES "^model ([0-9]+)$")
            set(lps3_hc_model ${CMAKE_MATCH_1})
        elseif(l MATCHES "^feature (.*)$")
            list(APPEND lps3_hc_features ${CMAKE_MATCH_1})
        endif()
    endforeach()
elseif(LPS3_X86_FEATURES STREQUAL "all")
    set(lps3_hc_features all)
else()
    set(lps3_hc_features ${LPS3_X86_FEATURES})
endif()

# The core the C compiler resolves -march=native to (clang: -target-cpu of
# -###; gcc: -march= of -Q --help=target), for the cost model.
set(lps3_hc_march "")
execute_process(COMMAND ${CMAKE_C_COMPILER} -march=native "-###" -x c -c /dev/null
    OUTPUT_VARIABLE o1 ERROR_VARIABLE o2 RESULT_VARIABLE rc)
if("${o1}${o2}" MATCHES "\"-target-cpu\" \"([^\"]+)\"")
    set(lps3_hc_march ${CMAKE_MATCH_1})
else()
    execute_process(COMMAND ${CMAKE_C_COMPILER} -march=native -Q --help=target
        OUTPUT_VARIABLE o1 ERROR_QUIET RESULT_VARIABLE rc)
    if(o1 MATCHES "-march=[ \t]+([a-z0-9_.-]+)")
        set(lps3_hc_march ${CMAKE_MATCH_1})
    endif()
endif()

# that core's cost model (src/isa/x86/cost/<model>.lisp): the closest
# microarchitecture a model of the same core exists for; znver4 when none
set(lps3_hc_cost "")
if(lps3_hc_march MATCHES "^(skylake|kabylake|coffeelake|cometlake|whiskeylake|amberlake)$")
    set(lps3_hc_cost skl)
elseif(lps3_hc_march MATCHES "^(skylake-avx512|cascadelake|cooperlake)$")
    set(lps3_hc_cost skx)
elseif(lps3_hc_march MATCHES "^(alderlake|sapphirerapids|emeraldrapids|goldencove)$")
    set(lps3_hc_cost glc)
elseif(lps3_hc_march MATCHES "^(raptorlake|meteorlake)$")
    set(lps3_hc_cost rpl)
elseif(lps3_hc_march MATCHES "^znver([1-4])$")
    set(lps3_hc_cost znver${CMAKE_MATCH_1})
elseif(lps3_hc_march MATCHES "^znver[5-9]$")
    set(lps3_hc_cost znver4)
endif()
set(LPS3_HOST_MARCH "${lps3_hc_march}")
if(lps3_hc_cost)
    set(LPS3_HOST_COST_CPU ${lps3_hc_cost})
else()
    set(LPS3_HOST_COST_CPU znver4)
endif()

# ---- the files: rewritten only when they change ----
set(LPS3_HOST_CPU_LISP ${LPS3_GEN_DIR}/hostcpu.lisp)
file(MAKE_DIRECTORY ${LPS3_GEN_DIR})
if(lps3_hc_features STREQUAL "all")
    set(feat_lisp ":all")
else()
    list(TRANSFORM lps3_hc_features PREPEND ":" OUTPUT_VARIABLE kw)
    list(JOIN kw " " feat_lisp)
    set(feat_lisp "(${feat_lisp})")
endif()
set(lisp ";;;; hostcpu.lisp - the building CPU (cmake/hostcpu.cmake). GENERATED at configure time.
(in-package :isa.x86)
(defhostcpu :vendor \"${lps3_hc_vendor}\" :family ${lps3_hc_family} :model ${lps3_hc_model}
  :march \"${lps3_hc_march}\" :source \"${LPS3_X86_FEATURES}\"
  :features ${feat_lisp})
")
string(TOUPPER "${LPS3_PREFIX}_X86_" cpre)
set(h "/* hostcpu.h - the building CPU's x86-64 features (cmake/hostcpu.cmake). GENERATED. */\n")
string(APPEND h "#ifndef ${cpre}HOSTCPU_H\n#define ${cpre}HOSTCPU_H\n")
foreach(f ${lps3_hc_features})
    string(TOUPPER "${f}" F)
    string(REPLACE "-" "_" F "${F}")
    string(APPEND h "#define ${cpre}HAS_${F} 1\n")
endforeach()
string(APPEND h "#endif\n")
foreach(pair "hostcpu.lisp;lisp" "hostcpu.h;h")
    list(GET pair 0 name)
    list(GET pair 1 var)
    set(old "")
    if(EXISTS ${LPS3_GEN_DIR}/${name})
        file(READ ${LPS3_GEN_DIR}/${name} old)
    endif()
    if(NOT old STREQUAL "${${var}}")
        file(WRITE ${LPS3_GEN_DIR}/${name} "${${var}}")
    endif()
endforeach()
list(LENGTH lps3_hc_features nfeat)
message(STATUS "Build CPU: ${lps3_hc_vendor} family ${lps3_hc_family} model ${lps3_hc_model}, -march=native is "
    "'${lps3_hc_march}', ${nfeat} x86 features (LPS3_X86_FEATURES=${LPS3_X86_FEATURES}), cost model ${LPS3_HOST_COST_CPU}")
