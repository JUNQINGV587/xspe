# SPDX-License-Identifier: GPL-3.0-or-later
# The device layer built with the window (LPS3_HAVE_SDL3) and the sdl3 resolute compile.
file(MAKE_DIRECTORY ${OUT})
foreach(src vulkan/present.c sdl3/sdl3.c)
    get_filename_component(name ${src} NAME_WE)
    execute_process(COMMAND ${CC} -std=c99 -Wall -Wextra -Werror -DLPS3_HAVE_SDL3 -c ${RT}/${src}
            -I${RT}/vulkan -I${RT}/sdl3 -I${VKINC} -I${SDLINC} -o ${OUT}/${name}_sdl3.o
        ERROR_VARIABLE err RESULT_VARIABLE rc)
    if(NOT rc EQUAL 0)
        message(FATAL_ERROR "${src} with SDL3: ${err}")
    endif()
endforeach()
