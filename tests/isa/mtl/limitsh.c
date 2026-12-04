/* Values of limfold.lisp from <build>/gen/mtllimits.h (tests/isa/mtl/limits.cmake):
 * MTLL(x) is <PREFIX>_MTL_x */
#include <stdio.h>
#include "mtllimits.h"

/* Compile-time constants: usable in constant expressions */
typedef char mtl_vtx_is_constant[MTLL(MAX_VERTEX_ATTRIBUTES) >= 31u ? 1 : -1];
typedef char mtl_metal4_is_constant[MTLL(FEATURE_METAL4) == 1 ? 1 : -1];

int main(void)
{
	printf("vtx-attrs %u\n", (unsigned)MTLL(MAX_VERTEX_ATTRIBUTES));
	printf("setbytes %u\n", (unsigned)MTLL(MAX_SET_BYTES_LENGTH));
	printf("fits-setbytes-2048 %d\n", 2048u <= MTLL(MAX_SET_BYTES_LENGTH));
	printf("cbo-align %u\n", (unsigned)MTLL(MIN_CONSTANT_BUFFER_OFFSET_ALIGNMENT));
	printf("cbo-align-10 %u\n", (unsigned)((10u + MTLL(MIN_CONSTANT_BUFFER_OFFSET_ALIGNMENT) - 1u)
		/ MTLL(MIN_CONSTANT_BUFFER_OFFSET_ALIGNMENT) * MTLL(MIN_CONSTANT_BUFFER_OFFSET_ALIGNMENT)));
	printf("tex2d %u\n", (unsigned)MTLL(MAX_TEXTURE_DIMENSION2D));
	printf("tile4x-h %u\n", (unsigned)MTLL(MAX_TILE_SIZE_4X_1));
	printf("arg-samplers %u\n", (unsigned)MTLL(MAX_ARGUMENT_BUFFER_SAMPLERS));
	printf("metal4 %d\n", MTLL(FEATURE_METAL4));
	printf("depth24-s8 %d\n", MTLL(FEATURE_DEPTH24_STENCIL8));
	printf("bc %d\n", MTLL(FEATURE_BC_PIXEL_FORMATS));
	printf("fp32-denormals %d\n", MTLL(FEATURE_FP32_DENORMALS));
#if MTLL(FAMILY_NUM) >= 9
	printf("apple9+ 1\n");
#else
	printf("apple9+ 0\n");
#endif
	return 0;
}
