/* the values of limfold.lisp from the C header vklimits.h (tests/isa/vk/limits.cmake):
 * VKL(x) is <PREFIX>_VK_x */
#include <stdio.h>
#include "vklimits.h"

/* compile-time constants: usable in a constant expression */
typedef char vkl_push_is_constant[VKL(MAX_PUSH_CONSTANTS_SIZE) >= 128u ? 1 : -1];

int main(void)
{
	printf("push %u\n", (unsigned)VKL(MAX_PUSH_CONSTANTS_SIZE));
	printf("fits-push-200 %d\n", 200u <= VKL(MAX_PUSH_CONSTANTS_SIZE));
	printf("ubo-align %llu\n", (unsigned long long)VKL(MIN_UNIFORM_BUFFER_OFFSET_ALIGNMENT));
	printf("ubo-align-300 %llu\n", (unsigned long long)((300u + VKL(MIN_UNIFORM_BUFFER_OFFSET_ALIGNMENT) - 1)
		/ VKL(MIN_UNIFORM_BUFFER_OFFSET_ALIGNMENT) * VKL(MIN_UNIFORM_BUFFER_OFFSET_ALIGNMENT)));
	printf("image2d %u\n", (unsigned)VKL(MAX_IMAGE_DIMENSION2D));
	printf("workgroup-z %u\n", (unsigned)VKL(MAX_COMPUTE_WORK_GROUP_SIZE_2));
	printf("anisotropy %d\n", VKL(FEATURE_SAMPLER_ANISOTROPY));
	printf("bc %d\n", VKL(FEATURE_TEXTURE_COMPRESSION_BC));
#if VKL(EXTENSION_KHR_PUSH_DESCRIPTOR)
	printf("push-descriptor 1\n");
#else
	printf("push-descriptor 0\n");
#endif
	return 0;
}
