#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#include <stdint.h>
#include <stdio.h>

static int is_f32_nan(uint32_t u) {
    return (u & 0x7fffffffu) > 0x7f800000u;
}

static id<MTLComputePipelineState> load_pso(id<MTLDevice> dev, NSString *path, NSString *name) {
    NSError *err = nil;
    NSData *data = [NSData dataWithContentsOfFile:path];
    if (!data) { fprintf(stderr, "missing %s\n", path.UTF8String); return nil; }
    dispatch_data_t d = dispatch_data_create(data.bytes, data.length, NULL, DISPATCH_DATA_DESTRUCTOR_DEFAULT);
    id<MTLLibrary> lib = [dev newLibraryWithData:d error:&err];
    dispatch_release(d);
    if (!lib) { fprintf(stderr, "load %s failed: %s\n", path.UTF8String, err.localizedDescription.UTF8String); return nil; }
    id<MTLFunction> fn = [lib newFunctionWithName:name];
    id<MTLComputePipelineState> pso = fn ? [dev newComputePipelineStateWithFunction:fn error:&err] : nil;
    if (!pso) fprintf(stderr, "pso %s failed: %s\n", name.UTF8String, err.localizedDescription.UTF8String);
    [fn release]; [lib release];
    return pso;
}

int main(int argc, const char **argv) {
    if (argc < 2) return 2;
    NSString *dir = [NSString stringWithUTF8String:argv[1]];
    id<MTLDevice> dev = MTLCreateSystemDefaultDevice();
    if (!dev) return 1;

    id<MTLComputePipelineState> p32 = load_pso(dev, [dir stringByAppendingPathComponent:@"strict_f32.metallib"], @"k_f32");
    id<MTLComputePipelineState> p16 = load_pso(dev, [dir stringByAppendingPathComponent:@"strict_f16.metallib"], @"k_f16");
    if (!p32 || !p16) { [p32 release]; [p16 release]; [dev release]; return 1; }

    // 6 test lanes for k_f32:
    // 0: signed zero (-0.0, -0.0, 0.0)
    // 1: signed zero (+0.0, -0.0, 0.0)
    // 2: +Inf (+1.0, +0.0, 0.0)
    // 3: -Inf (+1.0, -0.0, 0.0)
    // 4: NaN (0.0, 0.0, 1.0) -> div gives NaN, (0*0)+1=1, fcmp uno=1
    // 5: non-contracted (1+2^-23, 1+2^-23, -(1+2^-22)) -> (a*b)+c = 0x00000000
    // 6: f32 subnormal FTZ (0x00000001, 0x00000002, 0.0) -> 0x00000000
    // 7: NaN propagation (0x7fc00000, 1.0, 2.0) -> add/sub/mul/div/nc all NaN, fcmp uno=1 ueq=1
    enum { N = 8 };
    id<MTLBuffer> b0 = [dev newBufferWithLength:N * 4 options:MTLResourceStorageModeShared];
    id<MTLBuffer> b1 = [dev newBufferWithLength:N * 4 options:MTLResourceStorageModeShared];
    id<MTLBuffer> b2 = [dev newBufferWithLength:N * 4 options:MTLResourceStorageModeShared];
    id<MTLBuffer> bout = [dev newBufferWithLength:N * 8 * 4 options:MTLResourceStorageModeShared];
    id<MTLBuffer> bcmp = [dev newBufferWithLength:N * 4 options:MTLResourceStorageModeShared];

    uint32_t *u0 = (uint32_t *)b0.contents;
    uint32_t *u1 = (uint32_t *)b1.contents;
    uint32_t *u2 = (uint32_t *)b2.contents;
    uint32_t *uo = (uint32_t *)bout.contents;
    uint32_t *uc = (uint32_t *)bcmp.contents;

    u0[0] = 0x80000000u; u1[0] = 0x80000000u; u2[0] = 0x00000000u;
    u0[1] = 0x00000000u; u1[1] = 0x80000000u; u2[1] = 0x00000000u;
    u0[2] = 0x3f800000u; u1[2] = 0x00000000u; u2[2] = 0x00000000u;
    u0[3] = 0x3f800000u; u1[3] = 0x80000000u; u2[3] = 0x00000000u;
    u0[4] = 0x00000000u; u1[4] = 0x00000000u; u2[4] = 0x3f800000u;
    u0[5] = 0x3f800001u; u1[5] = 0x3f800001u; u2[5] = 0xbf800002u;
    u0[6] = 0x00000001u; u1[6] = 0x00000002u; u2[6] = 0x00000000u;
    u0[7] = 0x7fc00000u; u1[7] = 0x3f800000u; u2[7] = 0x40000000u;

    // f16 subnormal preservation: 0x0001 + 0x0002 = 0x0003
    id<MTLBuffer> h0 = [dev newBufferWithLength:4 options:MTLResourceStorageModeShared];
    id<MTLBuffer> h1 = [dev newBufferWithLength:4 options:MTLResourceStorageModeShared];
    id<MTLBuffer> ho = [dev newBufferWithLength:4 options:MTLResourceStorageModeShared];
    ((uint16_t *)h0.contents)[0] = 0x0001u;
    ((uint16_t *)h1.contents)[0] = 0x0002u;
    ((uint16_t *)ho.contents)[0] = 0xffffu;

    id<MTLCommandQueue> q = [dev newCommandQueue];
    id<MTLCommandBuffer> cb = [q commandBuffer];
    id<MTLComputeCommandEncoder> e32 = [cb computeCommandEncoder];
    [e32 setComputePipelineState:p32];
    [e32 setBuffer:b0 offset:0 atIndex:0];
    [e32 setBuffer:b1 offset:0 atIndex:1];
    [e32 setBuffer:b2 offset:0 atIndex:2];
    [e32 setBuffer:bout offset:0 atIndex:3];
    [e32 setBuffer:bcmp offset:0 atIndex:4];
    [e32 dispatchThreads:MTLSizeMake(N, 1, 1) threadsPerThreadgroup:MTLSizeMake(N, 1, 1)];
    [e32 endEncoding];

    id<MTLComputeCommandEncoder> e16 = [cb computeCommandEncoder];
    [e16 setComputePipelineState:p16];
    [e16 setBuffer:h0 offset:0 atIndex:0];
    [e16 setBuffer:h1 offset:0 atIndex:1];
    [e16 setBuffer:ho offset:0 atIndex:2];
    [e16 dispatchThreads:MTLSizeMake(1, 1, 1) threadsPerThreadgroup:MTLSizeMake(1, 1, 1)];
    [e16 endEncoding];

    [cb commit];
    [cb waitUntilCompleted];

    int fail = 0;
#define CHK(cond, msg, ...) do { if (!(cond)) { fprintf(stderr, msg "\n", ##__VA_ARGS__); fail = 1; } } while (0)
    // Lane 0: -0.0 + -0.0 = -0.0; -(-0.0) = +0.0; -0.0 == -0.0 -> oeq=1, ueq=1 -> 0b1010 = 10
    CHK(uo[0*8 + 0] == 0x80000000u, "lane0 add got 0x%08x", uo[0*8 + 0]);
    CHK(uo[0*8 + 4] == 0x00000000u, "lane0 neg got 0x%08x", uo[0*8 + 4]);
    CHK(uc[0] == 10u, "lane0 cmp got %u", uc[0]);

    // Lane 1: +0.0 + -0.0 = +0.0; +0.0 - -0.0 = +0.0; +0.0 == -0.0 -> oeq=1, ueq=1 -> 10
    CHK(uo[1*8 + 0] == 0x00000000u, "lane1 add got 0x%08x", uo[1*8 + 0]);
    CHK(uo[1*8 + 1] == 0x00000000u, "lane1 sub got 0x%08x", uo[1*8 + 1]);
    CHK(uc[1] == 10u, "lane1 cmp got %u", uc[1]);

    // Lane 2: 1.0 / +0.0 = +Inf; 1.0 > 0.0 -> all cmp 0
    CHK(uo[2*8 + 3] == 0x7f800000u, "lane2 +Inf got 0x%08x", uo[2*8 + 3]);
    CHK(uc[2] == 0u, "lane2 cmp got %u", uc[2]);

    // Lane 3: 1.0 / -0.0 = -Inf
    CHK(uo[3*8 + 3] == 0xff800000u, "lane3 -Inf got 0x%08x", uo[3*8 + 3]);

    // Lane 4: 0.0 / 0.0 = NaN
    CHK(is_f32_nan(uo[4*8 + 3]), "lane4 NaN got 0x%08x", uo[4*8 + 3]);

    // Lane 5: non-contracted (a*b)+c = 0x00000000 (FMF=0, -ffp-contract=off)
    CHK(uo[5*8 + 5] == 0x00000000u, "lane5 contract got 0x%08x (FMA contracted unexpectedly!)", uo[5*8 + 5]);

    // Lane 6: f32 subnormals flushed to zero on Apple GPU
    CHK(uo[6*8 + 0] == 0x00000000u, "lane6 f32 FTZ got 0x%08x", uo[6*8 + 0]);

    // Lane 7: NaN propagation + fcmp uno=1(4), ueq=1(8) -> 12
    CHK(is_f32_nan(uo[7*8 + 0]), "lane7 nan+1 got 0x%08x", uo[7*8 + 0]);
    CHK(is_f32_nan(uo[7*8 + 5]), "lane7 nc got 0x%08x", uo[7*8 + 5]);
    CHK(uc[7] == 12u, "lane7 cmp got %u", uc[7]);

    // f16 subnormal preservation: 0x0001 + 0x0002 = 0x0003
    uint16_t r16 = ((uint16_t *)ho.contents)[0];
    CHK(r16 == 0x0003u, "f16 denorm got 0x%04x", r16);
#undef CHK

    [q release];
    [h0 release]; [h1 release]; [ho release];
    [b0 release]; [b1 release]; [b2 release]; [bout release]; [bcmp release];
    [p32 release]; [p16 release]; [dev release];

    if (!fail) {
        printf("air_math_strict ok\n");
        return 0;
    }
    return 1;
}
