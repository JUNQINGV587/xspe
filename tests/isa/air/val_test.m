#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#include <math.h>
#include <stdint.h>
#include <stdio.h>

static id<MTLLibrary> load_lib(id<MTLDevice> dev, NSString *path) {
    NSError *err = nil;
    NSData *data = [NSData dataWithContentsOfFile:path];
    if (!data) {
        fprintf(stderr, "missing file: %s\n", path.UTF8String);
        return nil;
    }
    dispatch_data_t d = dispatch_data_create(data.bytes, data.length, NULL, DISPATCH_DATA_DESTRUCTOR_DEFAULT);
    id<MTLLibrary> lib = [dev newLibraryWithData:d error:&err];
    dispatch_release(d);
    if (!lib) {
        fprintf(stderr, "newLibraryWithData failed for %s: %s\n",
                path.UTF8String, err.localizedDescription.UTF8String);
        return nil;
    }
    return lib;
}

int main(int argc, const char **argv) {
    if (argc < 2) {
        fprintf(stderr, "usage: val_test <out_dir>\n");
        return 2;
    }
    NSString *dir = [NSString stringWithUTF8String:argv[1]];
    id<MTLDevice> dev = MTLCreateSystemDefaultDevice();
    if (!dev) {
        fprintf(stderr, "no Metal device\n");
        return 1;
    }
    id<MTLLibrary> vs_lib = load_lib(dev, [dir stringByAppendingPathComponent:@"vs.metallib"]);
    id<MTLLibrary> fs_lib = load_lib(dev, [dir stringByAppendingPathComponent:@"fs.metallib"]);
    id<MTLLibrary> cs_lib = load_lib(dev, [dir stringByAppendingPathComponent:@"cs.metallib"]);
    if (!vs_lib || !fs_lib || !cs_lib) {
        [vs_lib release]; [fs_lib release]; [cs_lib release]; [dev release];
        return 1;
    }

    id<MTLFunction> vs_fn = [vs_lib newFunctionWithName:@"vs_main"];
    id<MTLFunction> fs_fn = [fs_lib newFunctionWithName:@"fs_main"];
    id<MTLFunction> cs_fn = [cs_lib newFunctionWithName:@"cs_main"];
    if (!vs_fn || !fs_fn || !cs_fn ||
        vs_fn.functionType != MTLFunctionTypeVertex ||
        fs_fn.functionType != MTLFunctionTypeFragment ||
        cs_fn.functionType != MTLFunctionTypeKernel) {
        fprintf(stderr, "unexpected function lookup or type\n");
        [vs_fn release]; [fs_fn release]; [cs_fn release];
        [vs_lib release]; [fs_lib release]; [cs_lib release]; [dev release];
        return 1;
    }

    NSError *err = nil;
    id<MTLComputePipelineState> cpso = [dev newComputePipelineStateWithFunction:cs_fn error:&err];
    if (!cpso) {
        fprintf(stderr, "compute PSO failed: %s\n", err.localizedDescription.UTF8String);
        [vs_fn release]; [fs_fn release]; [cs_fn release];
        [vs_lib release]; [fs_lib release]; [cs_lib release]; [dev release];
        return 1;
    }

    MTLVertexDescriptor *vd = [[MTLVertexDescriptor alloc] init];
    vd.attributes[0].format = MTLVertexFormatFloat4;
    vd.attributes[0].offset = 0;
    vd.attributes[0].bufferIndex = 0;
    vd.attributes[1].format = MTLVertexFormatFloat4;
    vd.attributes[1].offset = 16;
    vd.attributes[1].bufferIndex = 0;
    vd.layouts[0].stride = 32;
    vd.layouts[0].stepFunction = MTLVertexStepFunctionPerVertex;

    MTLRenderPipelineDescriptor *rdesc = [[MTLRenderPipelineDescriptor alloc] init];
    rdesc.vertexFunction = vs_fn;
    rdesc.fragmentFunction = fs_fn;
    rdesc.vertexDescriptor = vd;
    rdesc.colorAttachments[0].pixelFormat = MTLPixelFormatRGBA32Float;
    id<MTLRenderPipelineState> rpso = [dev newRenderPipelineStateWithDescriptor:rdesc error:&err];
    [rdesc release];
    [vd release];
    if (!rpso) {
        fprintf(stderr, "render PSO failed: %s\n", err.localizedDescription.UTF8String);
        [cpso release]; [vs_fn release]; [fs_fn release]; [cs_fn release];
        [vs_lib release]; [fs_lib release]; [cs_lib release]; [dev release];
        return 1;
    }

    // Execute compute shader: out[0] = a[0] + b[0]
    id<MTLBuffer> ba = [dev newBufferWithLength:16 options:MTLResourceStorageModeShared];
    id<MTLBuffer> bb = [dev newBufferWithLength:16 options:MTLResourceStorageModeShared];
    id<MTLBuffer> bo = [dev newBufferWithLength:16 options:MTLResourceStorageModeShared];
    float *pa = (float *)ba.contents;
    float *pb = (float *)bb.contents;
    float *po = (float *)bo.contents;
    pa[0] = 1.5f; pa[1] = 2.5f; pa[2] = 3.5f; pa[3] = 4.5f;
    pb[0] = 10.0f; pb[1] = 20.0f; pb[2] = 30.0f; pb[3] = 40.0f;
    po[0] = po[1] = po[2] = po[3] = 0.0f;

    id<MTLCommandQueue> q = [dev newCommandQueue];
    id<MTLCommandBuffer> cb = [q commandBuffer];
    id<MTLComputeCommandEncoder> cenc = [cb computeCommandEncoder];
    [cenc setComputePipelineState:cpso];
    [cenc setBuffer:ba offset:0 atIndex:0];
    [cenc setBuffer:bb offset:0 atIndex:1];
    [cenc setBuffer:bo offset:0 atIndex:2];
    [cenc dispatchThreads:MTLSizeMake(1, 1, 1) threadsPerThreadgroup:MTLSizeMake(1, 1, 1)];
    [cenc endEncoding];

    // Execute render pass verifying vs_main + fs_main programmable blending ([[color(0)]])
    MTLTextureDescriptor *td = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatRGBA32Float
                                                                                  width:4 height:4 mipmapped:NO];
    td.storageMode = MTLStorageModeShared;
    td.usage = MTLTextureUsageRenderTarget | MTLTextureUsageShaderRead;
    id<MTLTexture> rt = [dev newTextureWithDescriptor:td];

    // Fullscreen triangle: (pos, col=(0.5, 0.25, 0.125, 1.0))
    const float verts[3 * 8] = {
        -1.0f, -1.0f, 0.0f, 1.0f,  0.5f, 0.25f, 0.125f, 1.0f,
         3.0f, -1.0f, 0.0f, 1.0f,  0.5f, 0.25f, 0.125f, 1.0f,
        -1.0f,  3.0f, 0.0f, 1.0f,  0.5f, 0.25f, 0.125f, 1.0f,
    };
    id<MTLBuffer> vbuf = [dev newBufferWithBytes:verts length:sizeof(verts) options:MTLResourceStorageModeShared];

    MTLRenderPassDescriptor *rp = [MTLRenderPassDescriptor renderPassDescriptor];
    rp.colorAttachments[0].texture = rt;
    rp.colorAttachments[0].loadAction = MTLLoadActionClear;
    rp.colorAttachments[0].clearColor = MTLClearColorMake(0.25, 0.5, 0.75, 0.0);
    rp.colorAttachments[0].storeAction = MTLStoreActionStore;

    id<MTLRenderCommandEncoder> renc = [cb renderCommandEncoderWithDescriptor:rp];
    [renc setRenderPipelineState:rpso];
    [renc setVertexBuffer:vbuf offset:0 atIndex:0];
    [renc drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:3];
    [renc endEncoding];

    [cb commit];
    [cb waitUntilCompleted];

    int ok = 1;
    if (po[0] != 11.5f || po[1] != 22.5f || po[2] != 33.5f || po[3] != 44.5f) {
        fprintf(stderr, "compute mismatch: %f %f %f %f\n", po[0], po[1], po[2], po[3]);
        ok = 0;
    }

    float px[4] = {0};
    [rt getBytes:px bytesPerRow:4 * 16 fromRegion:MTLRegionMake2D(1, 1, 1, 1) mipmapLevel:0];
    if (fabsf(px[0] - 0.75f) > 1e-5f || fabsf(px[1] - 0.75f) > 1e-5f ||
        fabsf(px[2] - 0.875f) > 1e-5f || fabsf(px[3] - 1.0f) > 1e-5f) {
        fprintf(stderr, "render programmable-blend mismatch: %f %f %f %f\n",
                px[0], px[1], px[2], px[3]);
        ok = 0;
    }

    [vbuf release]; [rt release]; [q release];
    [ba release]; [bb release]; [bo release];
    [rpso release]; [cpso release];
    [vs_fn release]; [fs_fn release]; [cs_fn release];
    [vs_lib release]; [fs_lib release]; [cs_lib release];
    [dev release];

    if (ok) {
        printf("air_val ok\n");
        return 0;
    }
    return 1;
}
