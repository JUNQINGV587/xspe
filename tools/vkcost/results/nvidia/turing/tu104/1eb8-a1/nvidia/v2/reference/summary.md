
## Sync

| command | variant | pipeline | GPU/cmd (N max) | p5..p95 | GPU at N=1 | slope | CPU record |
|---|---|---|---|---|---|---|---|
| vkCmdPipelineBarrier2 | image 1024 rgba8 color-attachment<->shader-read, sync2 |  | -0.0 ns (N=4096) | -0.1 ns..0.0 ns | -88 ns | - | 249 ns |
| vkCmdPipelineBarrier | image 4096 rgba8 transfer-dst<->transfer-src, sync1 |  | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -80 ns | - | 295 ns |
| vkCmdPipelineBarrier | image 1024 rgba8 undefined->color-attachment (discard), sync1 |  | -0.0 ns (N=4096) | -0.1 ns..0.0 ns | -64 ns | - | 292 ns |
| vkCmdPipelineBarrier2 | memory transfer->fragment, sync2 |  | -0.0 ns (N=4096) | -0.1 ns..0.0 ns | -80 ns | - | 294 ns |
| vkCmdSetEvent2/vkCmdWaitEvents2 | reset, transfer->transfer, sync2 |  | 1037 ns (N=4096) | 1026 ns..1249 ns | 872 ns | 1042 ns | 101 ns |
| vkCmdSetEvent2/vkCmdWaitEvents2 | set+wait, transfer->transfer, sync2 |  | 2063 ns (N=4096) | 2013 ns..2322 ns | 928 ns | 2073 ns | 688 ns |
| vkCmdPipelineBarrier2 | 8 buffer barriers 256B transfer->transfer in one call, sync2 |  | -0.0 ns (N=4096) | -0.1 ns..0.0 ns | -80 ns | - | 629 ns |
| vkCmdPipelineBarrier | image 4096 rgba8 transfer-dst<->general, sync1 |  | -0.0 ns (N=4096) | -0.1 ns..0.1 ns | -64 ns | - | 289 ns |
| vkCmdPipelineBarrier2 | 1 buffer barriers 256B transfer->transfer in one call, sync2 |  | -0.0 ns (N=4096) | -0.1 ns..-0.0 ns | -64 ns | - | 303 ns |
| vkCmdPipelineBarrier | image 1024 d32 depth-attachment<->shader-read, sync1 |  | -0.0 ns (N=4096) | -0.1 ns..0.0 ns | -88 ns | - | 289 ns |
| vkCmdPipelineBarrier2 | image 1024 rgba8 undefined->color-attachment (discard), sync2 |  | -0.0 ns (N=4096) | -0.1 ns..0.0 ns | -72 ns | - | 232 ns |
| vkCmdSetEvent/vkCmdWaitEvents | set, transfer->transfer, sync1 |  | 1117 ns (N=4096) | 1029 ns..1446 ns | 1128 ns | 1135 ns | 86 ns |
| vkCmdPipelineBarrier2 | 1 image barriers 1024 rgba8 color-attachment<->shader-read in one call, sync2 |  | -0.0 ns (N=4096) | -0.1 ns..0.1 ns | -56 ns | - | 232 ns |
| vkCmdSetEvent/vkCmdWaitEvents | reset, transfer->transfer, sync1 |  | 1046 ns (N=4096) | 1022 ns..1170 ns | 864 ns | 1055 ns | 87 ns |
| vkCmdPipelineBarrier | memory color-attachment->fragment, sync1 |  | -0.0 ns (N=4096) | -0.1 ns..0.0 ns | -96 ns | - | 336 ns |
| vkCmdPipelineBarrier2 | image 4096 rgba8 transfer-dst<->general, sync2 |  | -0.0 ns (N=4096) | -0.1 ns..-0.0 ns | -80 ns | - | 240 ns |
| vkCmdPipelineBarrier2 | 2 image barriers 1024 rgba8 color-attachment<->shader-read in one call, sync2 |  | -0.0 ns (N=4096) | -0.1 ns..-0.0 ns | -96 ns | - | 321 ns |
| vkCmdPipelineBarrier | buffer 256B transfer->transfer, sync1 |  | -0.0 ns (N=4096) | -0.1 ns..0.0 ns | -72 ns | - | 331 ns |
| vkCmdPipelineBarrier2 | 4 image barriers 1024 rgba8 color-attachment<->shader-read in one call, sync2 |  | -0.0 ns (N=4096) | -0.1 ns..0.2 ns | -80 ns | - | 471 ns |
| vkCmdSetEvent2/vkCmdWaitEvents2 | set+wait+reset, transfer->transfer, sync2 |  | 3157 ns (N=4096) | 3040 ns..3756 ns | 10.2 us | 3191 ns | 820 ns |
| vkCmdPipelineBarrier | buffer 64MiB transfer->transfer, sync1 |  | -0.0 ns (N=4096) | -0.1 ns..0.0 ns | -80 ns | - | 332 ns |
| vkCmdPipelineBarrier2 | 4 buffer barriers 256B transfer->transfer in one call, sync2 |  | -0.0 ns (N=4096) | -0.1 ns..0.0 ns | -80 ns | - | 458 ns |
| vkCmdPipelineBarrier | memory all->all, sync1 |  | 2323 ns (N=4096) | 2266 ns..2647 ns | 2656 ns | 2374 ns | 453 ns |
| vkCmdPipelineBarrier2 | image 1024 d32 depth-attachment<->shader-read, sync2 |  | -0.0 ns (N=4096) | -0.1 ns..0.0 ns | -64 ns | - | 245 ns |
| vkCmdPipelineBarrier2 | image 4096 rgba8 transfer-dst<->transfer-src, sync2 |  | -0.0 ns (N=4096) | -0.1 ns..0.1 ns | -96 ns | - | 240 ns |
| vkCmdPipelineBarrier2 | buffer 64MiB transfer->transfer, sync2 |  | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -88 ns | - | 298 ns |
| vkCmdPipelineBarrier | execution only all->all, sync1 |  | -0.0 ns (N=4096) | -0.1 ns..0.1 ns | -64 ns | - | 324 ns |
| vkCmdPipelineBarrier | memory compute->compute (same stage), sync1 |  | -0.0 ns (N=4096) | -0.1 ns..0.1 ns | -96 ns | - | 331 ns |
| vkCmdPipelineBarrier2 | 16 buffer barriers 256B transfer->transfer in one call, sync2 |  | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -64 ns | - | 1006 ns |
| vkCmdPipelineBarrier2 | execution only all->all, sync2 |  | -0.0 ns (N=4096) | -0.1 ns..0.0 ns | -80 ns | - | 300 ns |
| vkCmdPipelineBarrier2 | memory compute->indirect+vertex-input, sync2 |  | 1974 ns (N=4096) | 1939 ns..2168 ns | 2288 ns | 2000 ns | 338 ns |
| vkCmdPipelineBarrier2 | memory color-attachment->fragment, sync2 |  | -0.0 ns (N=4096) | -0.1 ns..0.0 ns | -64 ns | - | 294 ns |
| vkCmdPipelineBarrier2 | 2 buffer barriers 256B transfer->transfer in one call, sync2 |  | -0.0 ns (N=4096) | -0.1 ns..0.0 ns | -80 ns | - | 351 ns |
| vkCmdPipelineBarrier | buffer 64MiB transfer->compute, sync1 |  | -0.0 ns (N=4096) | -0.1 ns..0.0 ns | -80 ns | - | 333 ns |
| vkCmdPipelineBarrier2 | memory transfer->transfer (same stage), sync2 |  | -0.0 ns (N=4096) | -0.1 ns..0.0 ns | -80 ns | - | 305 ns |
| vkCmdPipelineBarrier | memory transfer->fragment, sync1 |  | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -96 ns | - | 324 ns |
| vkCmdSetEvent/vkCmdWaitEvents | set+wait+reset, transfer->transfer, sync1 |  | 3055 ns (N=4096) | 3031 ns..3425 ns | 10.5 us | 3054 ns | 761 ns |
| vkCmdPipelineBarrier2 | buffer 256B transfer->transfer, sync2 |  | -0.0 ns (N=4096) | -0.1 ns..0.1 ns | -96 ns | - | 298 ns |
| vkCmdPipelineBarrier2 | memory compute->compute (same stage), sync2 |  | -0.0 ns (N=4096) | -0.1 ns..0.0 ns | -96 ns | - | 296 ns |
| vkCmdSetEvent/vkCmdWaitEvents | set+wait, transfer->transfer, sync1 |  | 2040 ns (N=4096) | 2014 ns..2206 ns | 928 ns | 2048 ns | 658 ns |
| vkCmdPipelineBarrier | memory transfer->transfer (same stage), sync1 |  | -0.0 ns (N=4096) | -0.1 ns..0.0 ns | -80 ns | - | 333 ns |
| vkCmdPipelineBarrier2 | buffer 64MiB transfer->compute, sync2 |  | -0.0 ns (N=4096) | -0.1 ns..0.0 ns | -96 ns | - | 299 ns |
| vkCmdPipelineBarrier | image 1024 rgba8 color-attachment<->shader-read, sync1 |  | -0.0 ns (N=4096) | -0.1 ns..-0.0 ns | -80 ns | - | 292 ns |
| vkCmdSetEvent2/vkCmdWaitEvents2 | set, transfer->transfer, sync2 |  | 1078 ns (N=4096) | 1071 ns..1187 ns | 928 ns | 1078 ns | 116 ns |
| vkCmdPipelineBarrier2 | memory all->all, sync2 |  | 2304 ns (N=4096) | 2266 ns..2604 ns | 2536 ns | 2354 ns | 427 ns |
| vkCmdPipelineBarrier | memory compute->indirect+vertex-input, sync1 |  | 1949 ns (N=4096) | 1932 ns..2639 ns | 2584 ns | 1952 ns | 362 ns |

## Copies

| command | variant | pipeline | GPU/cmd (N max) | p5..p95 | GPU at N=1 | slope | CPU record |
|---|---|---|---|---|---|---|---|
| vkCmdCopyBufferToImage | buffer->image rgba8 1024x1024 (4MiB), src host-visible |  | 437.9 us (N=256) | 424.6 us..457.5 us | 464.4 us | 437.1 us | 493 ns |
| vkCmdCopyBuffer | buffer->buffer 16KiB, src host-visible |  | 403 ns (N=4096) | 403 ns..404 ns | 2896 ns | 403 ns | 143 ns |
| vkCmdCopyBuffer | buffer->buffer 4MiB, src host-visible |  | 403.0 us (N=256) | 379.4 us..418.7 us | 422.1 us | 403.6 us | 496 ns |
| vkCmdCopyBuffer | buffer->buffer 64B, src device-local |  | 13 ns (N=4096) | 13 ns..15 ns | 88 ns | 13 ns | 142 ns |
| vkCmdCopyBuffer | buffer->buffer 64B, src host-visible |  | 15 ns (N=4096) | 14 ns..16 ns | 1344 ns | 15 ns | 140 ns |
| vkCmdCopyBuffer | buffer->buffer 4MiB, src device-local |  | 34.3 us (N=4096) | 34.3 us..34.3 us | 38.0 us | 34.3 us | 488 ns |
| vkCmdCopyBufferToImage | buffer->image rgba8 256x256 (256KiB), src host-visible |  | 6446 ns (N=4096) | 6446 ns..6450 ns | 26.7 us | 6439 ns | 352 ns |
| vkCmdCopyBuffer | buffer->buffer 256KiB, src host-visible |  | 1253 ns (N=4096) | 1245 ns..1263 ns | 28.4 us | 1225 ns | 458 ns |
| vkCmdCopyBuffer | buffer->buffer 16KiB, src device-local |  | 403 ns (N=4096) | 402 ns..403 ns | 448 ns | 403 ns | 144 ns |
| vkCmdCopyBufferToImage | buffer->image rgba8 4096x4096 (64MiB), src device-local |  | 1.65 ms (N=64) | 1.65 ms..1.65 ms | 1.65 ms | 1.65 ms | 454 ns |
| vkCmdCopyBufferToImage | buffer->image rgba8 16x16 (1KiB), src device-local |  | 30 ns (N=4096) | 30 ns..32 ns | 64 ns | 30 ns | 338 ns |
| vkCmdCopyBufferToImage | buffer->image rgba8 16x16 (1KiB), src host-visible |  | 37 ns (N=4096) | 37 ns..41 ns | 1296 ns | 37 ns | 348 ns |
| vkCmdCopyBuffer | buffer->buffer 256KiB, src device-local |  | 1244 ns (N=4096) | 1242 ns..1246 ns | 4128 ns | 1237 ns | 462 ns |
| vkCmdCopyBufferToImage | buffer->image rgba8 1024x1024 (4MiB), src device-local |  | 103.0 us (N=1024) | 103.0 us..103.0 us | 119.6 us | 103.0 us | 369 ns |
| vkCmdCopyBufferToImage | buffer->image rgba8 4096x4096 (64MiB), src host-visible |  | 6.26 ms (N=16) | 5.96 ms..6.87 ms | 6.30 ms | 6.28 ms | 778 ns |
| vkCmdCopyBufferToImage | buffer->image rgba8 64x64 (16KiB), src device-local |  | 403 ns (N=4096) | 402 ns..403 ns | 456 ns | 402 ns | 346 ns |
| vkCmdCopyBuffer | buffer->buffer 64MiB, src host-visible |  | 6.31 ms (N=16) | 5.95 ms..6.76 ms | 6.46 ms | 6.34 ms | 930 ns |
| vkCmdCopyBuffer | buffer->buffer 1KiB, src host-visible |  | 29 ns (N=4096) | 29 ns..30 ns | 1408 ns | 28 ns | 139 ns |
| vkCmdCopyBuffer | buffer->buffer 1KiB, src device-local |  | 36 ns (N=4096) | 36 ns..41 ns | 160 ns | 34 ns | 139 ns |
| vkCmdCopyBufferToImage | buffer->image rgba8 4x4 (64B), src host-visible |  | 27 ns (N=4096) | 26 ns..28 ns | 1280 ns | 26 ns | 336 ns |
| vkCmdCopyBuffer | buffer->buffer 64MiB, src device-local |  | 547.5 us (N=256) | 547.3 us..547.7 us | 553.8 us | 547.4 us | 495 ns |
| vkCmdCopyBufferToImage | buffer->image rgba8 256x256 (256KiB), src device-local |  | 6440 ns (N=4096) | 6440 ns..6440 ns | 6432 ns | 6440 ns | 352 ns |
| vkCmdCopyBufferToImage | buffer->image rgba8 64x64 (16KiB), src host-visible |  | 403 ns (N=4096) | 403 ns..404 ns | 2784 ns | 403 ns | 342 ns |
| vkCmdCopyBufferToImage | buffer->image rgba8 4x4 (64B), src device-local |  | 30 ns (N=4096) | 28 ns..35 ns | 128 ns | 27 ns | 340 ns |

## Clears and blits

| command | variant | pipeline | GPU/cmd (N max) | p5..p95 | GPU at N=1 | slope | CPU record |
|---|---|---|---|---|---|---|---|
| vkCmdClearColorImage | color rgba16f 1024x1024 |  | 33.3 us (N=4096) | 33.3 us..33.4 us | 26.6 us | 33.7 us | 762 ns |
| vkCmdClearColorImage | color rgba8 256x256 |  | 171 ns (N=4096) | 171 ns..172 ns | 2488 ns | 170 ns | 609 ns |
| vkCmdBlitImage | rgba8 1024->512 (scaled), nearest |  | 26.0 us (N=4096) | 26.0 us..26.0 us | 29.1 us | 26.0 us | 933 ns |
| vkCmdBlitImage | rgba32f 1024->512 (scaled), linear |  | 101.5 us (N=1024) | 101.5 us..101.5 us | 104.7 us | 101.5 us | 1001 ns |
| vkCmdBlitImage | rgba8 1024->512 (scaled), linear |  | 26.0 us (N=4096) | 26.0 us..26.0 us | 29.0 us | 26.0 us | 950 ns |
| vkCmdClearColorImage | color rgba8 4096x4096 |  | 258.5 us (N=1024) | 258.5 us..258.8 us | 256.4 us | 258.6 us | 652 ns |
| vkCmdBlitImage | rgba8->rgba16f 1024->1024 (format conversion), linear |  | 86.9 us (N=1024) | 86.9 us..87.0 us | 89.8 us | 86.9 us | 999 ns |
| vkCmdClearColorImage | color rgba8 1024x1024 |  | 16.6 us (N=4096) | 16.6 us..16.6 us | 10.2 us | 16.8 us | 640 ns |
| vkCmdClearAttachments | depth d32, full 1024x1024, in pass |  | 2934 ns (N=4096) | 2827 ns..3035 ns | -48 ns | 3019 ns | 313 ns |
| vkCmdClearDepthStencilImage | depth d32 1024x1024 |  | 2909 ns (N=4096) | 2773 ns..2994 ns | 4840 ns | 3026 ns | 646 ns |
| vkCmdClearAttachments | color rgba8, full 1024x1024, in pass |  | 617 ns (N=4096) | 614 ns..621 ns | 0.0 ns | 615 ns | 237 ns |
| vkCmdClearColorImage | color rgba32f 1024x1024 |  | 64.4 us (N=4096) | 64.3 us..64.7 us | 58.9 us | 64.4 us | 630 ns |
| vkCmdBlitImage | rgba32f 1024->1024 (unscaled), linear |  | 201.0 us (N=1024) | 201.0 us..201.1 us | 204.2 us | 201.0 us | 1022 ns |
| vkCmdBlitImage | rgba16f 1024->1024 (unscaled), linear |  | 101.5 us (N=1024) | 101.5 us..101.5 us | 104.4 us | 101.5 us | 998 ns |
| vkCmdBlitImage | rgba16f 1024->512 (scaled), linear |  | 51.6 us (N=4096) | 51.6 us..51.7 us | 54.6 us | 51.6 us | 959 ns |
| vkCmdClearAttachments | color rgba8, 64x64 rect, in pass |  | 22 ns (N=4096) | 21 ns..26 ns | -48 ns | 22 ns | 226 ns |
| vkCmdBlitImage | rgba8 1024->1024 (unscaled), linear |  | 52.3 us (N=4096) | 52.3 us..52.3 us | 55.7 us | 52.3 us | 971 ns |

## Binds and dynamic state (alone, and with a 3-vertex draw in one pixel)

| command | variant | pipeline | GPU/cmd (N max) | p5..p95 | GPU at N=1 | slope | CPU record |
|---|---|---|---|---|---|---|---|
| vkCmdBindDescriptorSets | 3 set(s), alternate two groups | trivial | 16 ns (N=4096) | 15 ns..17 ns | -32 ns | 18 ns | 61 ns |
| vkCmdBindDescriptorSets | compute, 1 set, alternate, +dispatch(1) | trivial | 183 ns (N=4096) | 178 ns..194 ns | 2328 ns | 184 ns | 382 ns |
| vkCmdBindDescriptorSets | 4 set(s), alternate two groups, +draw(3, 1px) | trivial | 28 ns (N=4096) | 26 ns..46 ns | -48 ns | 30 ns | 116 ns |
| vkCmdSetDepthCompareOp | alternate values, +draw(3, 1px) | trivial dynamic | 5.1 ns (N=4096) | 4.5 ns..8.1 ns | -32 ns | 5.9 ns | 73 ns |
| vkCmdSetColorWriteMaskEXT | alternate values | trivial dynamic | -0.0 ns (N=4096) | -0.3 ns..0.2 ns | -32 ns | - | 26 ns |
| vkCmdBindDescriptorSets | 2 set(s), alternate two groups, +draw(3, 1px) | trivial | 15 ns (N=4096) | 14 ns..27 ns | -144 ns | 16 ns | 87 ns |
| vkCmdDraw | 3 vertices, 1px, alone (the +draw baseline) | trivial | 5.2 ns (N=4096) | 4.4 ns..8.0 ns | -32 ns | 6.3 ns | 43 ns |
| vkCmdPushConstants | 16 B | trivial | 2.4 ns (N=4096) | 1.8 ns..3.5 ns | 8.0 ns | - | 59 ns |
| vkCmdSetDepthBias | alternate values, +draw(3, 1px) | trivial dynamic | 8.0 ns (N=4096) | 7.3 ns..12 ns | -32 ns | 9.0 ns | 66 ns |
| vkCmdBindDescriptorSets | 3 set(s), alternate two groups, +draw(3, 1px) | trivial | 22 ns (N=4096) | 20 ns..30 ns | -32 ns | 23 ns | 95 ns |
| vkCmdBindVertexBuffers | 1 binding, alternate buffers, +draw(3, 1px) | trivial | 9.1 ns (N=4096) | 8.7 ns..14 ns | -48 ns | 9.8 ns | 65 ns |
| vkCmdSetDepthTestEnable | alternate values | trivial dynamic | 4.3 ns (N=4096) | 3.9 ns..4.5 ns | -48 ns | 4.9 ns | 30 ns |
| vkCmdSetDepthWriteEnable | alternate values | trivial dynamic | -0.0 ns (N=4096) | -0.3 ns..0.2 ns | -48 ns | - | 16 ns |
| vkCmdPushConstants | 4 B | trivial | 1.0 ns (N=4096) | 0.7 ns..1.3 ns | -48 ns | - | 60 ns |
| vkCmdSetScissor | alternate values | trivial dynamic | 0.2 ns (N=4096) | -0.2 ns..0.5 ns | 80 ns | - | 27 ns |
| vkCmdSetColorBlendEnableEXT | alternate values | trivial dynamic | 4.1 ns (N=4096) | 3.1 ns..4.3 ns | -48 ns | 4.8 ns | 40 ns |
| vkCmdBindVertexBuffers | 1 binding, alternate buffers | trivial | 6.6 ns (N=4096) | 5.8 ns..7.1 ns | -56 ns | 7.5 ns | 23 ns |
| vkCmdBindDescriptorSets | 4 set(s), alternate two groups | trivial | 21 ns (N=4096) | 20 ns..34 ns | -48 ns | 23 ns | 72 ns |
| vkCmdBindPipeline | graphics, switch state depth off<->on, +draw(3, 1px) | trivial | 145 ns (N=4096) | 142 ns..166 ns | 48 ns | 143 ns | 424 ns |
| vkCmdSetFrontFace | alternate values | trivial dynamic | -0.0 ns (N=4096) | -0.1 ns..0.0 ns | -48 ns | - | 16 ns |
| vkCmdSetDepthCompareOp | alternate values | trivial dynamic | 4.3 ns (N=4096) | 3.9 ns..4.5 ns | -16 ns | 4.8 ns | 29 ns |
| vkCmdPushConstants | 64 B | trivial | 12 ns (N=4096) | 7.7 ns..14 ns | -32 ns | 14 ns | 72 ns |
| vkCmdPushConstants | 128 B | trivial | 20 ns (N=4096) | 14 ns..26 ns | -40 ns | 23 ns | 74 ns |
| vkCmdBindPipeline | compute, switch trivial<->medium, +dispatch(1) | trivial|medium | 185 ns (N=4096) | 182 ns..193 ns | 2456 ns | 175 ns | 417 ns |
| vkCmdSetDepthTestEnable | alternate values, +draw(3, 1px) | trivial dynamic | 8.4 ns (N=4096) | 7.9 ns..10 ns | -32 ns | 9.1 ns | 78 ns |
| vkCmdBindPipeline | graphics, switch state blend off<->on | trivial | 128 ns (N=4096) | 126 ns..143 ns | 32 ns | 128 ns | 368 ns |
| vkCmdBindDescriptorSets | 1 set(s), alternate two groups | trivial | 4.4 ns (N=4096) | 3.8 ns..5.8 ns | -80 ns | 5.6 ns | 34 ns |
| vkCmdBindPipeline | graphics, switch state depth off<->on | trivial | 136 ns (N=4096) | 128 ns..156 ns | -120 ns | 128 ns | 369 ns |
| vkCmdSetBlendConstants | alternate values | trivial dynamic | 5.5 ns (N=4096) | 4.9 ns..5.8 ns | 24 ns | 6.3 ns | 20 ns |
| vkCmdBindPipeline | graphics, same pipeline again, +draw(3, 1px) | trivial | 4.7 ns (N=4096) | 4.1 ns..6.9 ns | -32 ns | 5.7 ns | 81 ns |
| vkCmdBindPipeline | compute, same pipeline again, +dispatch(1) | trivial | 180 ns (N=4096) | 178 ns..181 ns | 1768 ns | 184 ns | 411 ns |
| vkCmdSetDescriptorBufferOffsetsEXT | offsets only, alternate, +draw(3, 1px) | trivial | 9.1 ns (N=4096) | 8.3 ns..17 ns | -40 ns | 10 ns | 77 ns |
| vkCmdPushConstants | 128 B, +draw(3, 1px) | trivial | 22 ns (N=4096) | 21 ns..29 ns | -48 ns | 23 ns | 117 ns |
| vkCmdSetViewport | alternate values | trivial dynamic | 4.8 ns (N=4096) | 4.3 ns..8.6 ns | 112 ns | 6.2 ns | 141 ns |
| vkCmdBindPipeline | graphics, same pipeline again | trivial | -0.0 ns (N=4096) | -0.1 ns..0.2 ns | -48 ns | - | 37 ns |
| vkCmdSetCullMode | alternate values | trivial dynamic | -0.0 ns (N=4096) | -0.1 ns..0.0 ns | -48 ns | - | 19 ns |
| vkCmdDispatch | 1 group, alone (the +dispatch baseline) | trivial | 179 ns (N=4096) | 177 ns..181 ns | 1912 ns | 184 ns | 322 ns |
| vkCmdBindDescriptorBuffersEXT+Offsets | bind buffers + set offsets | trivial | 4.7 ns (N=4096) | 4.3 ns..5.6 ns | -32 ns | 5.7 ns | 38 ns |
| vkCmdBindIndexBuffer | uint32, alternate offsets, +draw(3, 1px) | trivial | 7.6 ns (N=4096) | 6.6 ns..8.6 ns | -32 ns | 8.5 ns | 60 ns |
| vkCmdSetStencilReference | alternate values, +draw(3, 1px) | trivial dynamic | 9.6 ns (N=4096) | 9.1 ns..10 ns | -32 ns | 10 ns | 77 ns |
| vkCmdBindPipeline | compute, switch trivial<->medium | trivial|medium | -0.0 ns (N=4096) | -0.1 ns..0.2 ns | -64 ns | - | 72 ns |
| vkCmdSetColorBlendEnableEXT | alternate values, +draw(3, 1px) | trivial dynamic | 7.0 ns (N=4096) | 6.0 ns..13 ns | -40 ns | 8.0 ns | 86 ns |
| vkCmdSetColorWriteMaskEXT | alternate values, +draw(3, 1px) | trivial dynamic | 8.9 ns (N=4096) | 8.4 ns..11 ns | -40 ns | 9.5 ns | 68 ns |
| vkCmdBindPipeline | graphics, switch state blend off<->on, +draw(3, 1px) | trivial | 143 ns (N=4096) | 142 ns..147 ns | -48 ns | 144 ns | 427 ns |
| vkCmdPushDescriptorSetKHR | 1 UBO, alternate offsets, +draw(3, 1px) | trivial | 7.4 ns (N=4096) | 6.8 ns..8.4 ns | 32 ns | 8.6 ns | 84 ns |
| vkCmdSetDepthWriteEnable | alternate values, +draw(3, 1px) | trivial dynamic | 5.2 ns (N=4096) | 4.6 ns..6.8 ns | -32 ns | 6.3 ns | 61 ns |
| vkCmdPushDescriptorSetKHR | 1 UBO, alternate offsets | trivial | 1.2 ns (N=4096) | 1.0 ns..1.8 ns | -40 ns | - | 38 ns |
| vkCmdBindIndexBuffer | uint32, alternate offsets | trivial | 1.8 ns (N=4096) | 1.4 ns..2.3 ns | -48 ns | - | 19 ns |
| vkCmdSetDescriptorBufferOffsetsEXT | offsets only, alternate | trivial | 9.6 ns (N=4096) | 8.7 ns..11 ns | 296 ns | 11 ns | 35 ns |
| vkCmdPushConstants | 64 B, +draw(3, 1px) | trivial | 14 ns (N=4096) | 13 ns..27 ns | -32 ns | 15 ns | 112 ns |
| vkCmdDraw | 3 vertices, 1px, alone (the +draw baseline) | trivial dynamic | 4.8 ns (N=4096) | 4.0 ns..6.1 ns | -32 ns | 5.9 ns | 44 ns |
| vkCmdBindDescriptorSets | 1 set(s), alternate two groups, +draw(3, 1px) | trivial | 10 ns (N=4096) | 9.3 ns..14 ns | -64 ns | 11 ns | 77 ns |
| vkCmdSetBlendConstants | alternate values, +draw(3, 1px) | trivial dynamic | 9.7 ns (N=4096) | 6.5 ns..14 ns | 56 ns | 11 ns | 65 ns |
| vkCmdBindDescriptorBuffersEXT+Offsets | bind buffers + set offsets, +draw(3, 1px) | trivial | 9.1 ns (N=4096) | 8.1 ns..11 ns | -32 ns | 10 ns | 77 ns |
| vkCmdSetDepthBias | alternate values | trivial dynamic | 2.1 ns (N=4096) | 1.8 ns..3.1 ns | -8.0 ns | 2.8 ns | 24 ns |
| vkCmdBindDescriptorSets | 1 set, one dynamic UBO offset, alternate offsets, +draw(3, 1px) | trivial | 9.2 ns (N=4096) | 7.9 ns..16 ns | 16 ns | 11 ns | 76 ns |
| vkCmdSetStencilReference | alternate values | trivial dynamic | 9.3 ns (N=4096) | 8.9 ns..9.7 ns | -40 ns | 10 ns | 33 ns |
| vkCmdPushConstants | 16 B, +draw(3, 1px) | trivial | 7.5 ns (N=4096) | 6.9 ns..12 ns | -32 ns | 8.5 ns | 103 ns |
| vkCmdSetScissor | alternate values, +draw(3, 1px) | trivial dynamic | 6.3 ns (N=4096) | 5.5 ns..11 ns | -32 ns | 7.2 ns | 71 ns |
| vkCmdBindDescriptorSets | compute, 1 set, alternate | trivial | 0.0 ns (N=4096) | -0.2 ns..0.1 ns | 24 ns | 0.0 ns | 45 ns |
| vkCmdSetViewport | alternate values, +draw(3, 1px) | trivial dynamic | 11 ns (N=4096) | 9.5 ns..13 ns | -48 ns | 12 ns | 182 ns |
| vkCmdBindPipeline | compute, same pipeline again | trivial | 0.0 ns (N=4096) | -0.2 ns..0.2 ns | 8.0 ns | 0.0 ns | 74 ns |
| vkCmdBindPipeline | graphics, switch shaders trivial<->medium, +draw(3, 1px) | trivial|medium | 152 ns (N=4096) | 149 ns..173 ns | -40 ns | 151 ns | 416 ns |
| vkCmdBindPipeline | graphics, switch shaders trivial<->medium | trivial|medium | 135 ns (N=4096) | 132 ns..142 ns | -40 ns | 135 ns | 365 ns |
| vkCmdBindDescriptorSets | 1 set, one dynamic UBO offset, alternate offsets | trivial | 4.7 ns (N=4096) | 4.2 ns..5.0 ns | -32 ns | 5.7 ns | 34 ns |
| vkCmdSetCullMode | alternate values, +draw(3, 1px) | trivial dynamic | 5.3 ns (N=4096) | 4.6 ns..8.1 ns | -40 ns | 6.3 ns | 60 ns |
| vkCmdSetFrontFace | alternate values, +draw(3, 1px) | trivial dynamic | 5.3 ns (N=4096) | 4.5 ns..9.7 ns | -32 ns | 6.4 ns | 59 ns |
| vkCmdBindDescriptorSets | 2 set(s), alternate two groups | trivial | 11 ns (N=4096) | 9.0 ns..18 ns | -48 ns | 12 ns | 49 ns |

## Rendering begin and end

| command | variant | pipeline | GPU/cmd (N max) | p5..p95 | GPU at N=1 | slope | CPU record |
|---|---|---|---|---|---|---|---|
| vkCmdBeginRenderPass+End | 4 color rgba8 1024, dontcare/store, render pass object |  | 52 ns (N=4096) | 51 ns..84 ns | 2464 ns | 51 ns | 1926 ns |
| vkCmdBeginRendering+End | 4 color rgba8 1024, clear/dontcare |  | 5129 ns (N=4096) | 5129 ns..5130 ns | 8768 ns | 5124 ns | 2402 ns |
| vkCmdBeginRendering+End | 3 color rgba8 1024, clear/dontcare |  | 3853 ns (N=4096) | 3853 ns..3853 ns | 6736 ns | 3848 ns | 2067 ns |
| vkCmdBeginRendering+End | only depth d32 1024, load/store |  | 41 ns (N=4096) | 41 ns..56 ns | 3536 ns | 39 ns | 962 ns |
| vkCmdBeginRenderPass+End | 4 color rgba8 1024, clear/dontcare, render pass object |  | 5129 ns (N=4096) | 5129 ns..5129 ns | 9472 ns | 5120 ns | 2029 ns |
| vkCmdBeginRenderPass+End | 1 color rgba8 1024, dontcare/store, render pass object |  | 40 ns (N=4096) | 40 ns..47 ns | 2384 ns | 39 ns | 810 ns |
| vkCmdBeginRendering+End | 1 color rgba8 1024, load/store |  | 40 ns (N=4096) | 40 ns..58 ns | 3136 ns | 37 ns | 1041 ns |
| vkCmdBeginRendering+End | 2 color rgba8 1024, dontcare/dontcare |  | 1423 ns (N=4096) | 1417 ns..1427 ns | 3672 ns | 1420 ns | 1315 ns |
| vkCmdBeginRendering+End | 1 color rgba8 1024, clear/dontcare |  | 1141 ns (N=4096) | 1139 ns..1148 ns | 4720 ns | 1134 ns | 1273 ns |
| vkCmdBeginRenderPass+End | 1 color rgba8 1024, load/store, render pass object |  | 41 ns (N=4096) | 40 ns..46 ns | 3056 ns | 38 ns | 814 ns |
| vkCmdBeginRendering+End | 4 color rgba8 1024, load/dontcare |  | 3093 ns (N=4096) | 3079 ns..3112 ns | 5560 ns | 3077 ns | 1787 ns |
| vkCmdBeginRenderPass+End | 4 color rgba8 1024, clear/store, render pass object |  | 2571 ns (N=4096) | 2570 ns..2577 ns | 5016 ns | 2559 ns | 2003 ns |
| vkCmdBeginRendering+End | 4 color rgba8 1024, load/store |  | 52 ns (N=4096) | 51 ns..71 ns | 2416 ns | 52 ns | 1735 ns |
| vkCmdBeginRendering+End | 1 color rgba8 1024, dontcare/store |  | 40 ns (N=4096) | 40 ns..43 ns | 2696 ns | 38 ns | 1022 ns |
| vkCmdBeginRenderPass+End | 4 color rgba8 1024, load/dontcare, render pass object |  | 2816 ns (N=4096) | 2813 ns..2838 ns | 6048 ns | 2799 ns | 1483 ns |
| vkCmdBeginRendering+End | 3 color rgba8 1024, load/store |  | 47 ns (N=4096) | 46 ns..56 ns | 2672 ns | 46 ns | 1510 ns |
| vkCmdBeginRendering+End | 4 color rgba8 1024, clear/store |  | 2571 ns (N=4096) | 2570 ns..2571 ns | 5272 ns | 2570 ns | 2382 ns |
| vkCmdBeginRenderPass+End | 4 color rgba8 1024, load/store, render pass object |  | 52 ns (N=4096) | 51 ns..76 ns | 2368 ns | 52 ns | 1494 ns |
| vkCmdBeginRenderPass+End | 1 color rgba8 1024, load/dontcare, render pass object |  | 735 ns (N=4096) | 732 ns..736 ns | 3168 ns | 739 ns | 847 ns |
| vkCmdBeginRenderPass+End | 4 color rgba8 1024, dontcare/dontcare, render pass object |  | 3010 ns (N=4096) | 3001 ns..3015 ns | 5536 ns | 2994 ns | 1472 ns |
| vkCmdBeginRendering+End | 3 color rgba8 1024, dontcare/store |  | 48 ns (N=4096) | 46 ns..63 ns | 2560 ns | 47 ns | 1519 ns |
| vkCmdBeginRendering+End | 2 color rgba8 1024, load/store |  | 56 ns (N=4096) | 55 ns..67 ns | 3272 ns | 54 ns | 1292 ns |
| vkCmdBeginRendering+End | 2 color rgba8 1024, load/dontcare |  | 1439 ns (N=4096) | 1434 ns..1445 ns | 3680 ns | 1437 ns | 1307 ns |
| vkCmdBeginRendering+End | 1 color rgba8 + depth d32 1024, load/store |  | 45 ns (N=4096) | 44 ns..61 ns | 3560 ns | 43 ns | 1264 ns |
| vkCmdBeginRendering+End | 1 color rgba8 1024, load/dontcare |  | 704 ns (N=4096) | 704 ns..705 ns | 3104 ns | 703 ns | 1057 ns |
| vkCmdBeginRendering+End | 3 color rgba8 1024, clear/store |  | 1930 ns (N=4096) | 1929 ns..1930 ns | 4288 ns | 1929 ns | 2043 ns |
| vkCmdBeginRendering+End | only depth d32 1024, clear/store |  | 1024 ns (N=4096) | 1023 ns..1025 ns | 4160 ns | 1022 ns | 1260 ns |
| vkCmdBeginRendering+End | 1 color rgba8 1024, clear/store |  | 573 ns (N=4096) | 573 ns..577 ns | 3248 ns | 569 ns | 1242 ns |
| vkCmdBeginRendering+End | 4 color rgba8 1024, dontcare/store |  | 52 ns (N=4096) | 50 ns..56 ns | 2416 ns | 51 ns | 1686 ns |
| vkCmdBeginRendering+End | 3 color rgba8 1024, load/dontcare |  | 2219 ns (N=4096) | 2207 ns..2225 ns | 4632 ns | 2213 ns | 1541 ns |
| vkCmdBeginRenderPass+End | 1 color rgba8 1024, clear/dontcare, render pass object |  | 1139 ns (N=4096) | 1139 ns..1140 ns | 3584 ns | 1138 ns | 1020 ns |
| vkCmdBeginRendering+End | 2 color rgba8 1024, clear/dontcare |  | 2371 ns (N=4096) | 2371 ns..2372 ns | 4784 ns | 2370 ns | 1689 ns |
| vkCmdBeginRendering+End | 1 color rgba8 + depth, clear/store, +draw(3, half the target) | trivial | 6031 ns (N=4096) | 6024 ns..6045 ns | 5944 ns | 6028 ns | 1837 ns |
| vkCmdBeginRendering+End | 4 color rgba8 1024, dontcare/dontcare |  | 3126 ns (N=4096) | 3115 ns..3142 ns | 5448 ns | 3120 ns | 1781 ns |
| vkCmdBeginRendering+End | 2 color rgba8 1024, dontcare/store |  | 53 ns (N=4096) | 53 ns..63 ns | 3528 ns | 51 ns | 1245 ns |
| vkCmdBeginRenderPass+End | 1 color rgba8 1024, dontcare/dontcare, render pass object |  | 778 ns (N=4096) | 775 ns..779 ns | 3120 ns | 777 ns | 829 ns |
| vkCmdBeginRendering+End | 3 color rgba8 1024, dontcare/dontcare |  | 2350 ns (N=4096) | 2325 ns..2362 ns | 4800 ns | 2337 ns | 1547 ns |
| vkCmdBeginRendering+End | 2 color rgba8 1024, clear/store |  | 1189 ns (N=4096) | 1189 ns..1192 ns | 3568 ns | 1185 ns | 1616 ns |
| vkCmdBeginRendering+End | 1 color rgba8 1024, dontcare/dontcare |  | 714 ns (N=4096) | 713 ns..715 ns | 3064 ns | 714 ns | 1015 ns |
| vkCmdBeginRendering+End | 1 color rgba8 + depth d32 1024, clear/store |  | 1581 ns (N=4096) | 1575 ns..1584 ns | 4712 ns | 1581 ns | 1728 ns |
| vkCmdBeginRendering+End | 1 color rgba8 + depth, dontcare/store, +draw(3, half the target) | trivial | 5550 ns (N=4096) | 5548 ns..5552 ns | 6176 ns | 5545 ns | 1372 ns |
| vkCmdBeginRenderPass+End | 1 color rgba8 1024, clear/store, render pass object |  | 574 ns (N=4096) | 573 ns..577 ns | 3056 ns | 570 ns | 999 ns |
| vkCmdBeginRendering+End | 1 color rgba8 + depth, load/store, +draw(3, half the target) | trivial | 5551 ns (N=4096) | 5550 ns..5554 ns | 7520 ns | 5548 ns | 1312 ns |

## Other draws and dispatches

| command | variant | pipeline | GPU/cmd (N max) | p5..p95 | GPU at N=1 | slope | CPU record |
|---|---|---|---|---|---|---|---|
| vkCmdDrawIndirect | drawCount 16, 3 vertices each, 1px | trivial, blend off, depth off | 44 ns (N=4096) | 43 ns..61 ns | -32 ns | 46 ns | 69 ns |
| vkCmdDrawIndirect | drawCount 16, 3 vertices each, half the target | trivial, blend off, depth off | 88.3 us (N=1024) | 88.2 us..88.3 us | 103.0 us | 88.3 us | 88 ns |
| vkCmdDrawIndirect | drawCount 64, 3 vertices each, half the target | trivial, blend off, depth off | 353.0 us (N=256) | 353.0 us..353.0 us | 352.4 us | 353.0 us | 98 ns |
| vkCmdDrawIndexed | 3 vertices, 1px | trivial, blend off, depth off | 5.4 ns (N=4096) | 4.6 ns..8.2 ns | -32 ns | 6.4 ns | 47 ns |
| vkCmdDrawIndexedIndirect | drawCount 16, 3 vertices each, 1px | trivial, blend off, depth off | 73 ns (N=4096) | 60 ns..78 ns | -48 ns | 77 ns | 75 ns |
| vkCmdDrawIndexedIndirect | drawCount 4, 3 vertices each, 1px | trivial, blend off, depth off | 33 ns (N=4096) | 31 ns..41 ns | -32 ns | 37 ns | 72 ns |
| vkCmdDrawIndirect | drawCount 4, 3 vertices each, 1px | trivial, blend off, depth off | 32 ns (N=4096) | 29 ns..38 ns | -32 ns | 36 ns | 68 ns |
| vkCmdDrawIndexedIndirect | drawCount 16, 3 vertices each, half the target | trivial, blend off, depth off | 88.3 us (N=1024) | 88.3 us..88.3 us | 100.8 us | 88.3 us | 90 ns |
| vkCmdDispatchIndirect | 64 groups of 64 | trivial | 274 ns (N=4096) | 272 ns..278 ns | 2104 ns | 274 ns | 372 ns |
| vkCmdDrawIndirect | drawCount 1, 3 vertices each, 1px | trivial, blend off, depth off | 34 ns (N=4096) | 28 ns..40 ns | 120 ns | 39 ns | 71 ns |
| vkCmdDrawIndexedIndirect | drawCount 64, 3 vertices each, half the target | trivial, blend off, depth off | 353.0 us (N=256) | 353.0 us..353.0 us | 352.7 us | 353.0 us | 102 ns |
| vkCmdDrawIndexed | 98304 vertices, half the target | trivial, blend off, depth off | 28.8 us (N=4096) | 28.7 us..29.0 us | 26.1 us | 28.8 us | 48 ns |
| vkCmdDrawIndirect | drawCount 1, 3 vertices each, half the target | trivial, blend off, depth off | 5523 ns (N=4096) | 5522 ns..5524 ns | 6048 ns | 5139 ns | 79 ns |
| vkCmdDrawIndexedIndirect | drawCount 1, 3 vertices each, half the target | trivial, blend off, depth off | 5543 ns (N=4096) | 5542 ns..5545 ns | 3824 ns | 5545 ns | 86 ns |
| vkCmdDrawIndexedIndirect | drawCount 64, 3 vertices each, 1px | trivial, blend off, depth off | 222 ns (N=4096) | 216 ns..247 ns | 96 ns | 217 ns | 72 ns |
| vkCmdDrawIndexedIndirect | drawCount 4, 3 vertices each, half the target | trivial, blend off, depth off | 22.1 us (N=4096) | 22.1 us..22.1 us | 20.4 us | 22.1 us | 88 ns |
| vkCmdDrawIndirect | drawCount 64, 3 vertices each, 1px | trivial, blend off, depth off | 134 ns (N=4096) | 131 ns..160 ns | -32 ns | 135 ns | 70 ns |
| vkCmdDrawIndexedIndirect | drawCount 1, 3 vertices each, 1px | trivial, blend off, depth off | 31 ns (N=4096) | 28 ns..38 ns | -200 ns | 37 ns | 73 ns |
| vkCmdDrawIndirect | drawCount 4, 3 vertices each, half the target | trivial, blend off, depth off | 22.2 us (N=4096) | 22.2 us..22.2 us | 20.4 us | 22.2 us | 86 ns |

## Compound: a draw with the pipeline it runs (GPU ns per draw, at the largest N)

| pipeline | 3 vertices, 1px (vertex-bound) | 3 vertices, half the 1024x1024 target | 3072 vertices, 1px (vertex-bound) | 3072 vertices, half the 1024x1024 target | 98304 vertices, 1px (vertex-bound) | 98304 vertices, half the 1024x1024 target | 1048575 vertices, 1px (vertex-bound) | 1048575 vertices, half the 1024x1024 target |
|---|---|---|---|---|---|---|---|---|
| trivial, blend off, depth off | 4.6 ns | 5557 ns | 259 ns | 6483 ns | 7904 ns | 28.4 us | 84.3 us | 115.0 us |
| trivial, blend off, depth on | 4.5 ns | 5565 ns | 246 ns | 7701 ns | 7901 ns | 40.8 us | 84.3 us | 148.0 us |
| trivial, blend on, depth off | 5.0 ns | 5563 ns | 246 ns | 6587 ns | 7903 ns | 23.8 us | 84.3 us | 110.0 us |
| trivial, blend on, depth on | 4.8 ns | 5590 ns | 246 ns | 7278 ns | 7905 ns | 36.9 us | 84.3 us | 156.9 us |
| medium, blend off, depth off | 4.6 ns | 15.2 us | 248 ns | 31.6 us | 7905 ns | 60.4 us | 84.3 us | 154.6 us |
| medium, blend off, depth on | 4.7 ns | 14.9 us | 296 ns | 32.7 us | 7903 ns | 66.7 us | 84.2 us | 227.4 us |
| medium, blend on, depth off | 4.9 ns | 15.2 us | 246 ns | 33.6 us | 7906 ns | 61.2 us | 84.3 us | 151.6 us |
| medium, blend on, depth on | 4.8 ns | 15.2 us | 246 ns | 34.9 us | 7902 ns | 68.1 us | 84.3 us | 200.4 us |
| heavy, blend off, depth off | 4.8 ns | 257.1 us | 247 ns | 330.0 us | 7904 ns | 528.6 us | 84.3 us | 1.01 ms |
| heavy, blend off, depth on | 4.7 ns | 260.6 us | 247 ns | 339.8 us | 7907 ns | 533.9 us | 84.3 us | 1.01 ms |
| heavy, blend on, depth off | 4.6 ns | 259.7 us | 287 ns | 321.4 us | 7906 ns | 520.6 us | 84.3 us | 1.02 ms |
| heavy, blend on, depth on | 6.0 ns | 261.9 us | 249 ns | 333.6 us | 7903 ns | 522.2 us | 84.3 us | 1.03 ms |
| **median** | 4.7 ns | 15.2 us | 247 ns | 33.1 us | 7904 ns | 63.9 us | 84.3 us | 178.6 us |

Median over every draw case: 19.5 us.

## Compound: a dispatch with its pipeline (GPU ns per dispatch)

| pipeline | 1 groups of 64 | 64 groups of 64 | 1024 groups of 64 | 16384 groups of 64 |
|---|---|---|---|---|
| trivial | 179 ns | 246 ns | 1174 ns | 18.2 us |
| medium | 179 ns | 226 ns | 1230 ns | 20.2 us |
| heavy | 182 ns | 1709 ns | 28.4 us | 449.4 us |
| **median** | 179 ns | 246 ns | 1230 ns | 20.2 us |

Median over every dispatch case: 1202 ns.

## Pairs, merges and reorders

| command | variant | pipeline | GPU/cmd (N max) | p5..p95 | GPU at N=1 | slope | CPU record |
|---|---|---|---|---|---|---|---|
| pair copy+copy | copy 64B; copy 64B (one call, two regions) |  | 24 ns (N=4096) | 24 ns..26 ns | 56 ns | 24 ns | 199 ns |
| pair barrier+copy | copy 256KiB; barrier transfer->transfer |  | 2414 ns (N=4096) | 2403 ns..2436 ns | 4456 ns | 2388 ns | 756 ns |
| pair clear+draw | pass(load) + draw | trivial | 5551 ns (N=4096) | 5550 ns..5555 ns | 4760 ns | 5550 ns | 1337 ns |
| pair barrier+copy | copy 4KiB; barrier transfer->transfer |  | 1193 ns (N=4096) | 1150 ns..1525 ns | 336 ns | 1184 ns | 394 ns |
| pair barrier+barrier | copy 256KiB; one barrier with both (merged) |  | 2458 ns (N=4096) | 2448 ns..2468 ns | 4608 ns | 2437 ns | 899 ns |
| pair copy+copy | copy 4MiB; copy 4MiB (two calls, disjoint) |  | 68.6 us (N=4096) | 68.6 us..68.6 us | 72.2 us | 68.6 us | 915 ns |
| reorder copies | copy A 4KiB; barrier; copy B 4KiB; barrier |  | 1402 ns (N=4096) | 1393 ns..1553 ns | 320 ns | 1411 ns | 673 ns |
| pair dispatch+barrier | dispatch 1 groups of 64; barrier compute->compute | medium | 1354 ns (N=4096) | 1337 ns..1389 ns | 2080 ns | 1346 ns | 896 ns |
| pair clear+draw | pass(load op clear), no draw | trivial | 598 ns (N=4096) | 597 ns..599 ns | -32 ns | 597 ns | 1508 ns |
| pair copy+copy | copy 256KiB; copy 256KiB (one call, two regions) |  | 2522 ns (N=4096) | 2520 ns..2523 ns | 5296 ns | 2515 ns | 876 ns |
| pair copy+copy | copy 4KiB; copy 4KiB (two calls, disjoint) |  | 246 ns (N=4096) | 245 ns..249 ns | 464 ns | 228 ns | 246 ns |
| reorder copies | copy A 4MiB; copy B 4MiB; barrier |  | 70.1 us (N=4096) | 70.1 us..70.2 us | 72.4 us | 70.1 us | 1216 ns |
| reorder copies | copy A 256KiB; copy B 256KiB; barrier |  | 3626 ns (N=4096) | 3605 ns..3640 ns | 5560 ns | 3571 ns | 1232 ns |
| pair copy+copy | copy 256KiB; copy 256KiB (two calls, disjoint) |  | 2527 ns (N=4096) | 2521 ns..2757 ns | 7120 ns | 2261 ns | 891 ns |
| pair dispatch+barrier | dispatch 16 groups of 64; barrier compute->compute | medium | 1358 ns (N=4096) | 1350 ns..1385 ns | 2048 ns | 1342 ns | 906 ns |
| pair barrier+barrier | copy 64B; barrier t->t; barrier color->fragment (two calls) |  | 1031 ns (N=4096) | 1016 ns..1274 ns | 80 ns | 1041 ns | 550 ns |
| pair barrier+barrier | copy 64B; one barrier with both (merged) |  | 1207 ns (N=4096) | 1091 ns..1516 ns | 176 ns | 1246 ns | 543 ns |
| reorder copies | copy A 4KiB; copy B 4KiB; barrier |  | 1442 ns (N=4096) | 1396 ns..1670 ns | 304 ns | 1427 ns | 502 ns |
| reorder copies | copy A 4MiB; barrier; copy B 4MiB; barrier |  | 70.1 us (N=4096) | 70.1 us..70.1 us | 72.2 us | 70.1 us | 1405 ns |
| pair barrier+barrier | copy 256KiB; barrier t->t; barrier color->fragment (two calls) |  | 2465 ns (N=4096) | 2444 ns..2483 ns | 4272 ns | 2432 ns | 902 ns |
| pair clear+draw | pass(dontcare) + draw | trivial | 5550 ns (N=4096) | 5548 ns..5552 ns | 5200 ns | 5549 ns | 1336 ns |
| pair barrier+barrier | copy 4KiB; one barrier with both (merged) |  | 1168 ns (N=4096) | 1145 ns..1543 ns | 208 ns | 1167 ns | 534 ns |
| pair clear+draw | pass(load op clear) + draw | trivial | 6025 ns (N=4096) | 6025 ns..6035 ns | 5568 ns | 6022 ns | 1586 ns |
| reorder copies | copy A 64B; copy B 64B; barrier |  | 1322 ns (N=4096) | 1192 ns..1527 ns | 128 ns | 1368 ns | 513 ns |
| pair clear+draw | clear-image + barriers + pass(load) + draw | trivial | 8544 ns (N=4096) | 8542 ns..8545 ns | 11.6 us | 8542 ns | 2802 ns |
| pair copy+copy | copy 4MiB; copy 4MiB (one call, two regions) |  | 68.6 us (N=4096) | 68.5 us..68.6 us | 72.1 us | 68.6 us | 880 ns |
| pair dispatch+barrier | dispatch 64 groups of 64; barrier compute->compute | medium | 1487 ns (N=4096) | 1442 ns..1523 ns | 2032 ns | 1483 ns | 870 ns |
| pair clear+draw | pass(load) + vkCmdClearAttachments + draw | trivial | 6142 ns (N=4096) | 6140 ns..6143 ns | 5912 ns | 6139 ns | 1598 ns |
| pair barrier+barrier | copy 4MiB; barrier t->t; barrier color->fragment (two calls) |  | 36.0 us (N=4096) | 36.0 us..36.0 us | 38.2 us | 36.0 us | 905 ns |
| pair copy+copy | copy 64B; copy 64B (two calls, disjoint) |  | 24 ns (N=4096) | 24 ns..26 ns | 48 ns | 24 ns | 233 ns |
| pair dispatch+barrier | dispatch 1024 groups of 64; barrier compute->compute | medium | 2292 ns (N=4096) | 2244 ns..2378 ns | 4784 ns | 2076 ns | 904 ns |
| pair barrier+barrier | idle: barrier t->t; barrier color->fragment (two calls) |  | -0.0 ns (N=4096) | -0.1 ns..0.0 ns | -80 ns | - | 583 ns |
| pair barrier+copy | copy 64B; barrier transfer->transfer |  | 1024 ns (N=4096) | 1012 ns..1321 ns | 96 ns | 972 ns | 389 ns |
| reorder copies | copy A 256KiB; barrier; copy B 256KiB; barrier |  | 3612 ns (N=4096) | 3576 ns..3638 ns | 5464 ns | 3555 ns | 1330 ns |
| pair barrier+copy | copy 4MiB; barrier transfer->transfer |  | 36.0 us (N=4096) | 36.0 us..36.0 us | 38.1 us | 36.0 us | 753 ns |
| pair barrier+barrier | copy 4MiB; one barrier with both (merged) |  | 36.0 us (N=4096) | 36.0 us..36.0 us | 38.1 us | 36.0 us | 893 ns |
| pair barrier+barrier | idle: one barrier with both (merged) |  | -0.0 ns (N=4096) | -0.1 ns..0.1 ns | -80 ns | - | 430 ns |
| reorder copies | copy A 64B; barrier; copy B 64B; barrier |  | 1199 ns (N=4096) | 1190 ns..1429 ns | 96 ns | 1209 ns | 667 ns |
| pair barrier+barrier | copy 4KiB; barrier t->t; barrier color->fragment (two calls) |  | 1187 ns (N=4096) | 1147 ns..1278 ns | 208 ns | 1204 ns | 540 ns |
| pair copy+copy | copy 4KiB; copy 4KiB (one call, two regions) |  | 201 ns (N=4096) | 201 ns..201 ns | 256 ns | 201 ns | 203 ns |

## CPU time (no GPU timestamps)

| call | variant | n | median | p5..p95 |
|---|---|---|---|---|
| vkQueueSubmit | 1 command buffers empty | 1 | 4417 ns | 4086 ns..7280 ns |
| vkQueueSubmit | 2 command buffers empty | 2 | 4519 ns | 4276 ns..5261 ns |
| vkQueueSubmit | 4 command buffers empty | 4 | 4976 ns | 4581 ns..6726 ns |
| vkQueueSubmit | 8 command buffers empty | 8 | 5512 ns | 5050 ns..6477 ns |
| vkQueueSubmit | 16 command buffers empty | 16 | 6691 ns | 6439 ns..8021 ns |
| vkQueueSubmit | 32 command buffers empty | 32 | 9247 ns | 8474 ns..10.7 us |
| vkQueueSubmit | 64 command buffers empty | 64 | 15.4 us | 14.5 us..17.7 us |
| vkQueueSubmit | 1 command buffers fill64 | 1 | 4343 ns | 4095 ns..5201 ns |
| vkQueueSubmit | 2 command buffers fill64 | 2 | 4409 ns | 4158 ns..7333 ns |
| vkQueueSubmit | 4 command buffers fill64 | 4 | 4687 ns | 4525 ns..6815 ns |
| vkQueueSubmit | 8 command buffers fill64 | 8 | 5341 ns | 5151 ns..6034 ns |
| vkQueueSubmit | 16 command buffers fill64 | 16 | 6696 ns | 6283 ns..7656 ns |
| vkQueueSubmit | 32 command buffers fill64 | 32 | 9759 ns | 9406 ns..10.7 us |
| vkQueueSubmit | 64 command buffers fill64 | 64 | 15.0 us | 14.2 us..16.4 us |
| vkQueueSubmit2 | 1 command buffers empty | 1 | 4383 ns | 4132 ns..5568 ns |
| vkQueueSubmit2 | 2 command buffers empty | 2 | 3471 ns | 3020 ns..6273 ns |
| vkQueueSubmit2 | 4 command buffers empty | 4 | 3300 ns | 3194 ns..3878 ns |
| vkQueueSubmit2 | 8 command buffers empty | 8 | 4019 ns | 3654 ns..6455 ns |
| vkQueueSubmit2 | 16 command buffers empty | 16 | 4528 ns | 4372 ns..5246 ns |
| vkQueueSubmit2 | 32 command buffers empty | 32 | 5985 ns | 5771 ns..7854 ns |
| vkQueueSubmit2 | 64 command buffers empty | 64 | 9037 ns | 8664 ns..10.1 us |
| vkQueueSubmit2 | 1 command buffers fill64 | 1 | 3044 ns | 2928 ns..4471 ns |
| vkQueueSubmit2 | 2 command buffers fill64 | 2 | 3198 ns | 3053 ns..4450 ns |
| vkQueueSubmit2 | 4 command buffers fill64 | 4 | 3444 ns | 3301 ns..3956 ns |
| vkQueueSubmit2 | 8 command buffers fill64 | 8 | 3895 ns | 3683 ns..4864 ns |
| vkQueueSubmit2 | 16 command buffers fill64 | 16 | 4674 ns | 4410 ns..8408 ns |
| vkQueueSubmit2 | 32 command buffers fill64 | 32 | 6344 ns | 5880 ns..7605 ns |
| vkQueueSubmit2 | 64 command buffers fill64 | 64 | 9618 ns | 8754 ns..12.3 us |
| vkQueueSubmit2 | 1 command buffer empty, timeline signal | 1 | 3070 ns | 2892 ns..4233 ns |
| vkWaitForFences | signaled fence | 1 | 127 ns | 121 ns..149 ns |
| vkGetFenceStatus | signaled fence | 1 | 45 ns | 43 ns..61 ns |
| vkResetFences | unsignaled fence | 1 | 13 ns | 13 ns..15 ns |
| vkGetSemaphoreCounterValue | timeline | 1 | 10 ns | 10 ns..10 ns |
| vkWaitSemaphores | value reached | 1 | 75 ns | 72 ns..87 ns |
| vkSignalSemaphore | host signal | 1 | 5757 ns | 5579 ns..6028 ns |
| vkWaitForFences | submit+wait round trip | 1 | 35.5 us | 33.4 us..42.5 us |
| vkWaitSemaphores | submit+wait round trip | 1 | 35.7 us | 33.5 us..39.5 us |
| vkQueueWaitIdle | submit+wait round trip | 1 | 35.7 us | 34.1 us..39.9 us |
