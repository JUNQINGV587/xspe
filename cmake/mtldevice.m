/* SPDX-License-Identifier: GPL-3.0-or-later */
/* mtldevice.m: configure-time Metal GPU capability probe (Objective-C MRC).
 * Compile with: -x objective-c -fno-objc-arc -Wall -Wextra -Werror
 *               -framework Metal -framework Foundation
 * Outputs JSON for GPU argv[1] (default 0) so cmake/mtldevice.cmake can
 * validate Metal 4 / Apple7+ requirements at configure time [MTLSDK]. */
#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#include <stdio.h>
#include <stdlib.h>

static void print_json_str(const char *s)
{
    putchar('"');
    for (; *s; s++) {
        unsigned char c = (unsigned char)*s;
        if (c == '"' || c == '\\') {
            putchar('\\');
            putchar((char)c);
        } else if (c < 0x20) {
            printf("\\u%04x", c);
        } else {
            putchar((char)c);
        }
    }
    putchar('"');
}

static const char *highest_apple_family(id<MTLDevice> dev)
{
    if ([dev supportsFamily:MTLGPUFamilyApple11]) return "apple11";
    if ([dev supportsFamily:MTLGPUFamilyApple10]) return "apple10";
    if ([dev supportsFamily:MTLGPUFamilyApple9])  return "apple9";
    if ([dev supportsFamily:MTLGPUFamilyApple8])  return "apple8";
    if ([dev supportsFamily:MTLGPUFamilyApple7])  return "apple7";
    return "none";
}

int main(int argc, char **argv)
{
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    unsigned long gpu_index = 0;
    if (argc > 1) {
        char *end = NULL;
        gpu_index = strtoul(argv[1], &end, 10);
        if (!argv[1][0] || (end && *end)) {
            fprintf(stderr, "mtldevice: invalid GPU index: %s\n", argv[1]);
            [pool drain];
            return 2;
        }
    }

    NSArray<id<MTLDevice>> *devices = MTLCopyAllDevices();
    id<MTLDevice> dev = nil;
    if (devices && gpu_index < [devices count]) {
        dev = [[devices objectAtIndex:(NSUInteger)gpu_index] retain];
    } else if ((!devices || [devices count] == 0) && gpu_index == 0) {
        dev = MTLCreateSystemDefaultDevice();
    }
    if (devices) {
        [devices release];
    }
    if (!dev) {
        fprintf(stderr, "mtldevice: no Metal GPU at index %lu\n", gpu_index);
        [pool drain];
        return 1;
    }

    const char *name = [[dev name] UTF8String];
    if (!name) name = "unknown";
    const char *family = highest_apple_family(dev);
    BOOL supports_metal4 = NO;
    if (@available(macOS 26.0, *)) {
        supports_metal4 = [dev supportsFamily:MTLGPUFamilyMetal4];
    }
    BOOL supports_placement_sparse = NO;
    if ([dev respondsToSelector:@selector(supportsPlacementSparse)]) {
        if (@available(macOS 26.4, *)) {
            supports_placement_sparse = [dev supportsPlacementSparse];
        }
    }
    unsigned int sample_mask = 0;
    if ([dev supportsTextureSampleCount:1]) sample_mask |= 1u;
    if ([dev supportsTextureSampleCount:2]) sample_mask |= 2u;
    if ([dev supportsTextureSampleCount:4]) sample_mask |= 4u;
    if ([dev supportsTextureSampleCount:8]) sample_mask |= 8u;
    unsigned int max_sample = (sample_mask & 8u) ? 8u :
                              (sample_mask & 4u) ? 4u :
                              (sample_mask & 2u) ? 2u : 1u;

    MTLSize tpg = [dev maxThreadsPerThreadgroup];
    NSUInteger max_tpg = tpg.width;
    if (tpg.height > max_tpg) max_tpg = tpg.height;
    if (tpg.depth > max_tpg) max_tpg = tpg.depth;

    printf("{\n");
    printf("  \"gpuIndex\": %lu,\n", gpu_index);
    printf("  \"name\": ");
    print_json_str(name);
    printf(",\n");
    printf("  \"registryID\": %llu,\n", (unsigned long long)[dev registryID]);
    printf("  \"highestAppleFamily\": \"%s\",\n", family);
    printf("  \"supportsMetal4\": %s,\n", supports_metal4 ? "true" : "false");
    printf("  \"hasUnifiedMemory\": %s,\n", [dev hasUnifiedMemory] ? "true" : "false");
    printf("  \"recommendedMaxWorkingSetSize\": %llu,\n", (unsigned long long)[dev recommendedMaxWorkingSetSize]);
    printf("  \"maxBufferLength\": %llu,\n", (unsigned long long)[dev maxBufferLength]);
    printf("  \"maxThreadgroupMemoryLength\": %llu,\n", (unsigned long long)[dev maxThreadgroupMemoryLength]);
    printf("  \"maxThreadsPerThreadgroup\": [%llu, %llu, %llu],\n",
           (unsigned long long)tpg.width, (unsigned long long)tpg.height, (unsigned long long)tpg.depth);
    printf("  \"maxThreadsPerThreadgroupScalar\": %llu,\n", (unsigned long long)max_tpg);
    printf("  \"argumentBuffersSupport\": %lu,\n", (unsigned long)[dev argumentBuffersSupport]);
    printf("  \"supports32BitFloatFiltering\": %s,\n", [dev supports32BitFloatFiltering] ? "true" : "false");
    printf("  \"supportsBCTextureCompression\": %s,\n", [dev supportsBCTextureCompression] ? "true" : "false");
    printf("  \"supportsQueryTextureLOD\": %s,\n", [dev supportsQueryTextureLOD] ? "true" : "false");
    printf("  \"supportsPullModelInterpolation\": %s,\n", [dev supportsPullModelInterpolation] ? "true" : "false");
    printf("  \"supportsShaderBarycentricCoordinates\": %s,\n", [dev supportsShaderBarycentricCoordinates] ? "true" : "false");
    printf("  \"supportsDynamicLibraries\": %s,\n", [dev supportsDynamicLibraries] ? "true" : "false");
    printf("  \"supportsRaytracing\": %s,\n", [dev supportsRaytracing] ? "true" : "false");
    printf("  \"supportsPlacementSparse\": %s,\n", supports_placement_sparse ? "true" : "false");
    printf("  \"counterSamplingStageBoundary\": %s,\n",
           [dev supportsCounterSampling:MTLCounterSamplingPointAtStageBoundary] ? "true" : "false");
    printf("  \"counterSamplingDrawBoundary\": %s,\n",
           [dev supportsCounterSampling:MTLCounterSamplingPointAtDrawBoundary] ? "true" : "false");
    printf("  \"sampleCounts\": %u,\n", sample_mask);
    printf("  \"maxSampleCount\": %u\n", max_sample);
    printf("}\n");

    [dev release];
    [pool drain];
    return 0;
}
