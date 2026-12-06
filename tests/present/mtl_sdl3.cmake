# SPDX-License-Identifier: GPL-3.0-or-later
# Compiles the Metal 4 resolute (metal.m, present.m) and sdl3.c together with
# Metal + SDL3 windowing (CTIL_HAVE_SDL3, CTIL_SDL3_NO_VULKAN, CTIL_SDL3_METAL)
# and links a test binary on Apple platforms.
include(${CMAKE_CURRENT_LIST_DIR}/../prefix.cmake)
file(MAKE_DIRECTORY ${OUT})

foreach(src metal.m present.m)
    get_filename_component(name ${src} NAME_WE)
    execute_process(COMMAND ${CC} -x objective-c -fno-objc-arc -Wall -Wextra -Werror
            -DCTIL_HAVE_SDL3 -DCTIL_SDL3_METAL ${cc_prefix}
            -c ${RT}/metal/${src} -I${RT}/common -I${RT}/metal -I${RT}/sdl3 -I${SDLINC}
            -o ${OUT}/${name}_mtl_sdl3.o
        ERROR_VARIABLE err RESULT_VARIABLE rc)
    if(NOT rc EQUAL 0)
        message(FATAL_ERROR "${src} with SDL3: ${err}")
    endif()
endforeach()

execute_process(COMMAND ${CC} -std=c99 -ffp-contract=off -Wall -Wextra -Werror
        -DCTIL_HAVE_SDL3 -DCTIL_SDL3_NO_VULKAN -DCTIL_SDL3_METAL ${cc_prefix}
        -c ${RT}/sdl3/sdl3.c -I${RT}/common -I${RT}/sdl3 -I${SDLINC}
        -o ${OUT}/sdl3_mtl.o
    ERROR_VARIABLE err RESULT_VARIABLE rc)
if(NOT rc EQUAL 0)
    message(FATAL_ERROR "sdl3.c with Metal: ${err}")
endif()

file(WRITE ${OUT}/mtl_sdl3_test.c
"#include <stdio.h>
#include \"metal.h\"
#include \"sdl3.h\"

int main(void)
{
	int (*open_fn)(uint32_t, uint32_t, uint32_t) = CTIL_N(sdl3_open_metal);
	void (*fit_fn)(uint32_t, uint32_t) = CTIL_N(sdl3_fit);
	void (*ps_fn)(uint32_t *, uint32_t *) = CTIL_N(sdl3_pixel_size);
	void (*title_fn)(const char *) = CTIL_N(sdl3_title);
	if (!open_fn || !fit_fn || !ps_fn || !title_fn)
		return 1;
	(void)CTIL_N(sdl3_available)();
	if (CTIL_N(sdl3_metal_layer)() != NULL)
		return 2;
	if (CTIL_N(host_mtlp_open)(32, 32, 2) != 0)
		return 3;
	CTIL_N(host_mtlp_close)();
	printf(\"present_mtl_sdl3 ok\\n\");
	return 0;
}
")

execute_process(COMMAND ${CC} -std=c99 -ffp-contract=off -Wall -Wextra -Werror
        -DCTIL_HAVE_SDL3 -DCTIL_SDL3_NO_VULKAN -DCTIL_SDL3_METAL ${cc_prefix}
        ${OUT}/mtl_sdl3_test.c ${OUT}/metal_mtl_sdl3.o ${OUT}/present_mtl_sdl3.o ${OUT}/sdl3_mtl.o
        -I${RT}/common -I${RT}/metal -I${RT}/sdl3 -I${SDLINC}
        -framework Metal -framework QuartzCore -framework Foundation
        -L${SDLLIB} -lSDL3 -lm -Wl,-rpath,${SDLLIB}
        -o ${OUT}/mtl_sdl3_test
    ERROR_VARIABLE err RESULT_VARIABLE rc)
if(NOT rc EQUAL 0)
    message(FATAL_ERROR "mtl_sdl3_test link failed: ${err}")
endif()

execute_process(COMMAND ${OUT}/mtl_sdl3_test
    OUTPUT_VARIABLE out ERROR_VARIABLE err RESULT_VARIABLE rc)
if(NOT rc EQUAL 0 OR NOT out MATCHES "present_mtl_sdl3 ok")
    message(FATAL_ERROR "mtl_sdl3_test (${rc}): ${out} ${err}")
endif()
