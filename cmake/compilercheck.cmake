# SPDX-License-Identifier: GPL-3.0-or-later
# Compilers the build refuses, and why. xspe_compiler_check(ERROR WARNING ID VERSION PATH ALLOW) sets ERROR to the
# text that stops the configure, or WARNING to the one said when ALLOW lets a refused compiler through; both empty
# for a compiler that is taken. tests/core/compilercheck.cmake holds it to its cases.

# LLVM 22's x86 code generator miscompiles vector shifts on AVX-512 targets (x86-64-v4, znver4, skylake-avx512,
# icelake) at -O2 and above, in its machine scheduler: a lane shifted by 0 next to one shifted by -128 comes out
# shifted right by 1. -O0 and the targets without AVX-512 are right, and LLVM 23.1.6 is right on all of them.
# XSPE_NATIVE_CFLAGS builds for the building CPU, which is such a target on any AVX-512 machine.
function(xspe_compiler_check error warning id version path allow)
    set(e "")
    set(w "")
    if(id STREQUAL "Clang" AND version VERSION_GREATER_EQUAL 22 AND version VERSION_LESS 23)
        string(CONCAT bug "LLVM 22's x86 code generator miscompiles vector shifts when the target has AVX-512 "
               "(x86-64-v4, znver4, skylake-avx512, icelake), which a build for an AVX-512 CPU is "
               "(XSPE_NATIVE_CFLAGS), at -O2 and above: in its machine scheduler, a lane shifted by 0 next to one "
               "shifted by -128 comes out shifted right by 1. LLVM 23.1.6 compiles it right.")
        if(allow)
            string(CONCAT w "Building with Clang ${version} (${path}) because XSPE_ALLOW_LLVM22=ON: ${bug}")
        else()
            string(CONCAT e "Clang ${version} (${path}) is refused: ${bug} Configure a new build folder with Clang "
                   "23 or later (-DCMAKE_C_COMPILER=...), or pass -DXSPE_ALLOW_LLVM22=ON to build with Clang "
                   "${version} anyway.")
        endif()
    endif()
    set(${error} "${e}" PARENT_SCOPE)
    set(${warning} "${w}" PARENT_SCOPE)
endfunction()
