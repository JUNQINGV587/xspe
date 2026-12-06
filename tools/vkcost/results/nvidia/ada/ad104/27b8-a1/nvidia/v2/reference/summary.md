
## Sync

| command | variant | pipeline | GPU/cmd (N max) | p5..p95 | GPU at N=1 | slope | CPU record |
|---|---|---|---|---|---|---|---|
| vkCmdPipelineBarrier2 | image 1024 rgba8 color-attachment<->shader-read, sync2 |  | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -32 ns | - | 227 ns |
| vkCmdPipelineBarrier | image 4096 rgba8 transfer-dst<->transfer-src, sync1 |  | -0.0 ns (N=4096) | -0.1 ns..0.0 ns | -32 ns | - | 268 ns |
| vkCmdPipelineBarrier | image 1024 rgba8 undefined->color-attachment (discard), sync1 |  | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -16 ns | -0.0 ns | 269 ns |
| vkCmdPipelineBarrier2 | memory transfer->fragment, sync2 |  | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -32 ns | - | 279 ns |
| vkCmdSetEvent2/vkCmdWaitEvents2 | reset, transfer->transfer, sync2 |  | 987 ns (N=4096) | 946 ns..1134 ns | 864 ns | 1004 ns | 94 ns |
| vkCmdSetEvent2/vkCmdWaitEvents2 | set+wait, transfer->transfer, sync2 |  | 1840 ns (N=4096) | 1836 ns..1889 ns | 896 ns | 1772 ns | 633 ns |
| vkCmdPipelineBarrier2 | 8 buffer barriers 256B transfer->transfer in one call, sync2 |  | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -32 ns | - | 601 ns |
| vkCmdPipelineBarrier | image 4096 rgba8 transfer-dst<->general, sync1 |  | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -24 ns | - | 270 ns |
| vkCmdPipelineBarrier2 | 1 buffer barriers 256B transfer->transfer in one call, sync2 |  | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -32 ns | - | 280 ns |
| vkCmdPipelineBarrier | image 1024 d32 depth-attachment<->shader-read, sync1 |  | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -32 ns | - | 271 ns |
| vkCmdPipelineBarrier2 | image 1024 rgba8 undefined->color-attachment (discard), sync2 |  | -0.0 ns (N=4096) | -0.1 ns..0.0 ns | -32 ns | -0.0 ns | 223 ns |
| vkCmdSetEvent/vkCmdWaitEvents | set, transfer->transfer, sync1 |  | 947 ns (N=4096) | 944 ns..974 ns | 888 ns | 937 ns | 78 ns |
| vkCmdPipelineBarrier2 | 1 image barriers 1024 rgba8 color-attachment<->shader-read in one call, sync2 |  | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -16 ns | 0.0 ns | 224 ns |
| vkCmdSetEvent/vkCmdWaitEvents | reset, transfer->transfer, sync1 |  | 948 ns (N=4096) | 944 ns..1018 ns | 864 ns | 953 ns | 77 ns |
| vkCmdPipelineBarrier | memory color-attachment->fragment, sync1 |  | -0.0 ns (N=4096) | -0.1 ns..0.0 ns | -32 ns | - | 307 ns |
| vkCmdPipelineBarrier2 | image 4096 rgba8 transfer-dst<->general, sync2 |  | -0.0 ns (N=4096) | -0.1 ns..0.0 ns | -16 ns | -0.0 ns | 225 ns |
| vkCmdPipelineBarrier2 | 2 image barriers 1024 rgba8 color-attachment<->shader-read in one call, sync2 |  | -0.0 ns (N=4096) | -0.0 ns..0.1 ns | -16 ns | - | 298 ns |
| vkCmdPipelineBarrier | buffer 256B transfer->transfer, sync1 |  | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -24 ns | - | 312 ns |
| vkCmdPipelineBarrier2 | 4 image barriers 1024 rgba8 color-attachment<->shader-read in one call, sync2 |  | -0.0 ns (N=4096) | -0.0 ns..0.1 ns | -32 ns | - | 450 ns |
| vkCmdSetEvent2/vkCmdWaitEvents2 | set+wait+reset, transfer->transfer, sync2 |  | 2780 ns (N=4096) | 2773 ns..2934 ns | 9152 ns | 2786 ns | 760 ns |
| vkCmdPipelineBarrier | buffer 64MiB transfer->transfer, sync1 |  | -0.0 ns (N=4096) | -0.1 ns..0.0 ns | -32 ns | - | 311 ns |
| vkCmdPipelineBarrier2 | 4 buffer barriers 256B transfer->transfer in one call, sync2 |  | -0.0 ns (N=4096) | -0.1 ns..0.1 ns | -24 ns | -0.0 ns | 432 ns |
| vkCmdPipelineBarrier | memory all->all, sync1 |  | 1906 ns (N=4096) | 1883 ns..1976 ns | 2256 ns | 1922 ns | 417 ns |
| vkCmdPipelineBarrier2 | image 1024 d32 depth-attachment<->shader-read, sync2 |  | -0.0 ns (N=4096) | -0.1 ns..0.0 ns | -24 ns | - | 226 ns |
| vkCmdPipelineBarrier2 | image 4096 rgba8 transfer-dst<->transfer-src, sync2 |  | -0.0 ns (N=4096) | -0.1 ns..0.0 ns | -32 ns | - | 223 ns |
| vkCmdPipelineBarrier2 | buffer 64MiB transfer->transfer, sync2 |  | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -32 ns | - | 282 ns |
| vkCmdPipelineBarrier | execution only all->all, sync1 |  | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -16 ns | -0.0 ns | 310 ns |
| vkCmdPipelineBarrier | memory compute->compute (same stage), sync1 |  | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -24 ns | - | 306 ns |
| vkCmdPipelineBarrier2 | 16 buffer barriers 256B transfer->transfer in one call, sync2 |  | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -32 ns | - | 953 ns |
| vkCmdPipelineBarrier2 | execution only all->all, sync2 |  | -0.0 ns (N=4096) | -0.1 ns..0.0 ns | -32 ns | - | 283 ns |
| vkCmdPipelineBarrier2 | memory compute->indirect+vertex-input, sync2 |  | 1677 ns (N=4096) | 1623 ns..1794 ns | 1984 ns | 1682 ns | 317 ns |
| vkCmdPipelineBarrier2 | memory color-attachment->fragment, sync2 |  | -0.0 ns (N=4096) | -0.1 ns..0.0 ns | -32 ns | - | 280 ns |
| vkCmdPipelineBarrier2 | 2 buffer barriers 256B transfer->transfer in one call, sync2 |  | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -32 ns | - | 326 ns |
| vkCmdPipelineBarrier | buffer 64MiB transfer->compute, sync1 |  | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -32 ns | - | 310 ns |
| vkCmdPipelineBarrier2 | memory transfer->transfer (same stage), sync2 |  | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -32 ns | - | 282 ns |
| vkCmdPipelineBarrier | memory transfer->fragment, sync1 |  | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -32 ns | - | 307 ns |
| vkCmdSetEvent/vkCmdWaitEvents | set+wait+reset, transfer->transfer, sync1 |  | 2692 ns (N=4096) | 2688 ns..2799 ns | 9344 ns | 2672 ns | 701 ns |
| vkCmdPipelineBarrier2 | buffer 256B transfer->transfer, sync2 |  | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -32 ns | - | 282 ns |
| vkCmdPipelineBarrier2 | memory compute->compute (same stage), sync2 |  | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -32 ns | - | 279 ns |
| vkCmdSetEvent/vkCmdWaitEvents | set+wait, transfer->transfer, sync1 |  | 1869 ns (N=4096) | 1843 ns..1993 ns | 896 ns | 1874 ns | 612 ns |
| vkCmdPipelineBarrier | memory transfer->transfer (same stage), sync1 |  | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -32 ns | - | 308 ns |
| vkCmdPipelineBarrier2 | buffer 64MiB transfer->compute, sync2 |  | -0.0 ns (N=4096) | -0.1 ns..0.0 ns | -32 ns | - | 282 ns |
| vkCmdPipelineBarrier | image 1024 rgba8 color-attachment<->shader-read, sync1 |  | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -32 ns | - | 270 ns |
| vkCmdSetEvent2/vkCmdWaitEvents2 | set, transfer->transfer, sync2 |  | 967 ns (N=4096) | 943 ns..978 ns | 848 ns | 979 ns | 101 ns |
| vkCmdPipelineBarrier2 | memory all->all, sync2 |  | 1921 ns (N=4096) | 1875 ns..1964 ns | 2208 ns | 1938 ns | 391 ns |
| vkCmdPipelineBarrier | memory compute->indirect+vertex-input, sync1 |  | 1627 ns (N=4096) | 1621 ns..1723 ns | 2048 ns | 1623 ns | 340 ns |

## Copies

| command | variant | pipeline | GPU/cmd (N max) | p5..p95 | GPU at N=1 | slope | CPU record |
|---|---|---|---|---|---|---|---|
| vkCmdCopyBufferToImage | buffer->image rgba8 1024x1024 (4MiB), src host-visible |  | 275.2 us (N=256) | 274.2 us..305.9 us | 341.1 us | 275.1 us | 352 ns |
| vkCmdCopyBuffer | buffer->buffer 16KiB, src host-visible |  | 338 ns (N=4096) | 337 ns..338 ns | 2752 ns | 337 ns | 130 ns |
| vkCmdCopyBuffer | buffer->buffer 4MiB, src host-visible |  | 10.7 us (N=4096) | 10.7 us..10.7 us | 343.8 us | 10.6 us | 447 ns |
| vkCmdCopyBuffer | buffer->buffer 64B, src device-local |  | 12 ns (N=4096) | 11 ns..12 ns | 112 ns | 12 ns | 128 ns |
| vkCmdCopyBuffer | buffer->buffer 64B, src host-visible |  | 14 ns (N=4096) | 12 ns..14 ns | 1040 ns | 14 ns | 126 ns |
| vkCmdCopyBuffer | buffer->buffer 4MiB, src device-local |  | 10.6 us (N=4096) | 10.6 us..10.6 us | 12.9 us | 10.6 us | 448 ns |
| vkCmdCopyBufferToImage | buffer->image rgba8 256x256 (256KiB), src host-visible |  | 5394 ns (N=4096) | 5394 ns..5394 ns | 22.6 us | 5390 ns | 328 ns |
| vkCmdCopyBuffer | buffer->buffer 256KiB, src host-visible |  | 995 ns (N=4096) | 994 ns..1003 ns | 26.3 us | 974 ns | 428 ns |
| vkCmdCopyBuffer | buffer->buffer 16KiB, src device-local |  | 337 ns (N=4096) | 337 ns..337 ns | 480 ns | 337 ns | 131 ns |
| vkCmdCopyBufferToImage | buffer->image rgba8 4096x4096 (64MiB), src device-local |  | 1.38 ms (N=64) | 1.38 ms..1.38 ms | 1.38 ms | 1.38 ms | 413 ns |
| vkCmdCopyBufferToImage | buffer->image rgba8 16x16 (1KiB), src device-local |  | 29 ns (N=4096) | 29 ns..29 ns | 128 ns | 29 ns | 321 ns |
| vkCmdCopyBufferToImage | buffer->image rgba8 16x16 (1KiB), src host-visible |  | 29 ns (N=4096) | 29 ns..29 ns | 1008 ns | 29 ns | 322 ns |
| vkCmdCopyBuffer | buffer->buffer 256KiB, src device-local |  | 988 ns (N=4096) | 987 ns..988 ns | 3152 ns | 986 ns | 435 ns |
| vkCmdCopyBufferToImage | buffer->image rgba8 1024x1024 (4MiB), src device-local |  | 86.2 us (N=1024) | 86.2 us..86.2 us | 93.8 us | 86.2 us | 339 ns |
| vkCmdCopyBufferToImage | buffer->image rgba8 4096x4096 (64MiB), src host-visible |  | 5.46 ms (N=16) | 5.43 ms..6.02 ms | 5.44 ms | 5.47 ms | 663 ns |
| vkCmdCopyBufferToImage | buffer->image rgba8 64x64 (16KiB), src device-local |  | 337 ns (N=4096) | 337 ns..337 ns | 480 ns | 337 ns | 324 ns |
| vkCmdCopyBuffer | buffer->buffer 64MiB, src host-visible |  | 5.44 ms (N=16) | 5.43 ms..5.90 ms | 5.62 ms | 5.44 ms | 746 ns |
| vkCmdCopyBuffer | buffer->buffer 1KiB, src host-visible |  | 27 ns (N=4096) | 27 ns..27 ns | 1000 ns | 26 ns | 127 ns |
| vkCmdCopyBuffer | buffer->buffer 1KiB, src device-local |  | 28 ns (N=4096) | 27 ns..28 ns | 160 ns | 28 ns | 129 ns |
| vkCmdCopyBufferToImage | buffer->image rgba8 4x4 (64B), src host-visible |  | 24 ns (N=4096) | 24 ns..24 ns | 960 ns | 24 ns | 324 ns |
| vkCmdCopyBuffer | buffer->buffer 64MiB, src device-local |  | 563.3 us (N=256) | 563.1 us..563.7 us | 569.5 us | 563.3 us | 484 ns |
| vkCmdCopyBufferToImage | buffer->image rgba8 256x256 (256KiB), src device-local |  | 5390 ns (N=4096) | 5390 ns..5390 ns | 5536 ns | 5390 ns | 331 ns |
| vkCmdCopyBufferToImage | buffer->image rgba8 64x64 (16KiB), src host-visible |  | 338 ns (N=4096) | 337 ns..338 ns | 2592 ns | 337 ns | 327 ns |
| vkCmdCopyBufferToImage | buffer->image rgba8 4x4 (64B), src device-local |  | 25 ns (N=4096) | 24 ns..26 ns | 144 ns | 23 ns | 324 ns |

## Clears and blits

| command | variant | pipeline | GPU/cmd (N max) | p5..p95 | GPU at N=1 | slope | CPU record |
|---|---|---|---|---|---|---|---|
| vkCmdClearColorImage | color rgba16f 1024x1024 |  | 29.2 us (N=4096) | 28.0 us..30.2 us | 25.3 us | 28.6 us | 594 ns |
| vkCmdClearColorImage | color rgba8 256x256 |  | 203 ns (N=4096) | 203 ns..203 ns | 1704 ns | 203 ns | 591 ns |
| vkCmdBlitImage | rgba8 1024->512 (scaled), nearest |  | 4590 ns (N=4096) | 4587 ns..4592 ns | 6368 ns | 4588 ns | 840 ns |
| vkCmdBlitImage | rgba32f 1024->512 (scaled), linear |  | 12.8 us (N=4096) | 12.8 us..12.8 us | 14.7 us | 12.8 us | 891 ns |
| vkCmdBlitImage | rgba8 1024->512 (scaled), linear |  | 4599 ns (N=4096) | 4597 ns..4601 ns | 6248 ns | 4598 ns | 880 ns |
| vkCmdClearColorImage | color rgba8 4096x4096 |  | 254.4 us (N=1024) | 254.4 us..254.4 us | 248.6 us | 254.4 us | 627 ns |
| vkCmdBlitImage | rgba8->rgba16f 1024->1024 (format conversion), linear |  | 15.6 us (N=4096) | 15.6 us..15.6 us | 17.5 us | 15.6 us | 896 ns |
| vkCmdClearColorImage | color rgba8 1024x1024 |  | 5342 ns (N=4096) | 5121 ns..5530 ns | 7128 ns | 2657 ns | 601 ns |
| vkCmdClearAttachments | depth d32, full 1024x1024, in pass |  | 1424 ns (N=4096) | 1419 ns..1424 ns | 0.0 ns | 1424 ns | 281 ns |
| vkCmdClearDepthStencilImage | depth d32 1024x1024 |  | 1419 ns (N=4096) | 1419 ns..1420 ns | 3344 ns | 1412 ns | 613 ns |
| vkCmdClearAttachments | color rgba8, full 1024x1024, in pass |  | 456 ns (N=4096) | 456 ns..460 ns | 0.0 ns | 454 ns | 230 ns |
| vkCmdClearColorImage | color rgba32f 1024x1024 |  | 63.8 us (N=4096) | 63.8 us..63.8 us | 57.9 us | 63.8 us | 605 ns |
| vkCmdBlitImage | rgba32f 1024->1024 (unscaled), linear |  | 29.2 us (N=4096) | 29.2 us..29.2 us | 31.3 us | 29.2 us | 897 ns |
| vkCmdBlitImage | rgba16f 1024->1024 (unscaled), linear |  | 15.7 us (N=4096) | 15.7 us..15.7 us | 17.6 us | 15.7 us | 893 ns |
| vkCmdBlitImage | rgba16f 1024->512 (scaled), linear |  | 7348 ns (N=4096) | 7346 ns..7350 ns | 9120 ns | 7347 ns | 878 ns |
| vkCmdClearAttachments | color rgba8, 64x64 rect, in pass |  | 16 ns (N=4096) | 15 ns..16 ns | 0.0 ns | 16 ns | 228 ns |
| vkCmdBlitImage | rgba8 1024->1024 (unscaled), linear |  | 9551 ns (N=4096) | 9518 ns..9553 ns | 11.4 us | 9561 ns | 891 ns |

## Binds and dynamic state (alone, and with a 3-vertex draw in one pixel)

| command | variant | pipeline | GPU/cmd (N max) | p5..p95 | GPU at N=1 | slope | CPU record |
|---|---|---|---|---|---|---|---|
| vkCmdBindDescriptorSets | 3 set(s), alternate two groups | trivial | 11 ns (N=4096) | 10 ns..12 ns | 0.0 ns | 12 ns | 53 ns |
| vkCmdBindDescriptorSets | compute, 1 set, alternate, +dispatch(1) | trivial | 130 ns (N=4096) | 129 ns..130 ns | 2048 ns | 128 ns | 358 ns |
| vkCmdBindDescriptorSets | 4 set(s), alternate two groups, +draw(3, 1px) | trivial | 17 ns (N=4096) | 17 ns..18 ns | 0.0 ns | 18 ns | 102 ns |
| vkCmdSetDepthCompareOp | alternate values, +draw(3, 1px) | trivial dynamic | 3.5 ns (N=4096) | 3.2 ns..3.6 ns | 0.0 ns | 4.2 ns | 68 ns |
| vkCmdSetColorWriteMaskEXT | alternate values | trivial dynamic | 0.0 ns (N=4096) | -0.2 ns..0.1 ns | 0.0 ns | 0.0 ns | 22 ns |
| vkCmdBindDescriptorSets | 2 set(s), alternate two groups, +draw(3, 1px) | trivial | 9.8 ns (N=4096) | 9.5 ns..9.8 ns | 0.0 ns | 11 ns | 78 ns |
| vkCmdDraw | 3 vertices, 1px, alone (the +draw baseline) | trivial | 3.1 ns (N=4096) | 2.9 ns..3.6 ns | 0.0 ns | 3.8 ns | 41 ns |
| vkCmdPushConstants | 16 B | trivial | 1.2 ns (N=4096) | 1.2 ns..1.5 ns | 0.0 ns | 1.7 ns | 55 ns |
| vkCmdSetDepthBias | alternate values, +draw(3, 1px) | trivial dynamic | 5.0 ns (N=4096) | 5.0 ns..5.5 ns | 0.0 ns | 5.7 ns | 62 ns |
| vkCmdBindDescriptorSets | 3 set(s), alternate two groups, +draw(3, 1px) | trivial | 14 ns (N=4096) | 13 ns..20 ns | 0.0 ns | 14 ns | 90 ns |
| vkCmdBindVertexBuffers | 1 binding, alternate buffers, +draw(3, 1px) | trivial | 8.1 ns (N=4096) | 7.9 ns..8.6 ns | 0.0 ns | 8.8 ns | 61 ns |
| vkCmdSetDepthTestEnable | alternate values | trivial dynamic | 0.2 ns (N=4096) | 0.2 ns..0.6 ns | 0.0 ns | 0.3 ns | 30 ns |
| vkCmdSetDepthWriteEnable | alternate values | trivial dynamic | 0.0 ns (N=4096) | -0.2 ns..0.2 ns | 0.0 ns | 0.0 ns | 15 ns |
| vkCmdPushConstants | 4 B | trivial | 0.9 ns (N=4096) | 0.8 ns..1.2 ns | 0.0 ns | 1.2 ns | 57 ns |
| vkCmdSetScissor | alternate values | trivial dynamic | 0.0 ns (N=4096) | -0.2 ns..0.0 ns | 0.0 ns | 0.0 ns | 24 ns |
| vkCmdSetColorBlendEnableEXT | alternate values | trivial dynamic | 0.2 ns (N=4096) | 0.2 ns..0.5 ns | 0.0 ns | 0.3 ns | 38 ns |
| vkCmdBindVertexBuffers | 1 binding, alternate buffers | trivial | 6.2 ns (N=4096) | 6.0 ns..6.5 ns | 0.0 ns | 7.0 ns | 22 ns |
| vkCmdBindDescriptorSets | 4 set(s), alternate two groups | trivial | 16 ns (N=4096) | 15 ns..16 ns | 0.0 ns | 17 ns | 65 ns |
| vkCmdBindPipeline | graphics, switch state depth off<->on, +draw(3, 1px) | trivial | 98 ns (N=4096) | 97 ns..98 ns | 0.0 ns | 98 ns | 396 ns |
| vkCmdSetFrontFace | alternate values | trivial dynamic | 0.0 ns (N=4096) | -0.2 ns..0.1 ns | 0.0 ns | 0.0 ns | 18 ns |
| vkCmdSetDepthCompareOp | alternate values | trivial dynamic | 0.2 ns (N=4096) | -0.1 ns..0.6 ns | 0.0 ns | 0.3 ns | 30 ns |
| vkCmdPushConstants | 64 B | trivial | 5.2 ns (N=4096) | 5.0 ns..5.7 ns | 0.0 ns | 6.3 ns | 67 ns |
| vkCmdPushConstants | 128 B | trivial | 10 ns (N=4096) | 10 ns..10 ns | 0.0 ns | 11 ns | 67 ns |
| vkCmdBindPipeline | compute, switch trivial<->medium, +dispatch(1) | trivial|medium | 129 ns (N=4096) | 129 ns..131 ns | 2248 ns | 127 ns | 396 ns |
| vkCmdSetDepthTestEnable | alternate values, +draw(3, 1px) | trivial dynamic | 7.5 ns (N=4096) | 7.4 ns..7.8 ns | 0.0 ns | 8.0 ns | 73 ns |
| vkCmdBindPipeline | graphics, switch state blend off<->on | trivial | 96 ns (N=4096) | 95 ns..98 ns | 0.0 ns | 94 ns | 346 ns |
| vkCmdBindDescriptorSets | 1 set(s), alternate two groups | trivial | 2.6 ns (N=4096) | 2.5 ns..2.8 ns | 0.0 ns | 3.5 ns | 32 ns |
| vkCmdBindPipeline | graphics, switch state depth off<->on | trivial | 96 ns (N=4096) | 94 ns..100 ns | 0.0 ns | 92 ns | 348 ns |
| vkCmdSetBlendConstants | alternate values | trivial dynamic | 0.6 ns (N=4096) | 0.5 ns..0.8 ns | 0.0 ns | 0.8 ns | 19 ns |
| vkCmdBindPipeline | graphics, same pipeline again, +draw(3, 1px) | trivial | 3.0 ns (N=4096) | 2.8 ns..6.8 ns | 0.0 ns | 3.8 ns | 75 ns |
| vkCmdBindPipeline | compute, same pipeline again, +dispatch(1) | trivial | 128 ns (N=4096) | 128 ns..129 ns | 2048 ns | 128 ns | 391 ns |
| vkCmdSetDescriptorBufferOffsetsEXT | offsets only, alternate, +draw(3, 1px) | trivial | 5.8 ns (N=4096) | 5.5 ns..7.5 ns | 0.0 ns | 6.6 ns | 71 ns |
| vkCmdPushConstants | 128 B, +draw(3, 1px) | trivial | 14 ns (N=4096) | 14 ns..15 ns | 0.0 ns | 15 ns | 111 ns |
| vkCmdSetViewport | alternate values | trivial dynamic | 3.0 ns (N=4096) | 2.7 ns..3.2 ns | 0.0 ns | 4.0 ns | 136 ns |
| vkCmdBindPipeline | graphics, same pipeline again | trivial | 0.0 ns (N=4096) | -0.2 ns..0.1 ns | 0.0 ns | 0.0 ns | 35 ns |
| vkCmdSetCullMode | alternate values | trivial dynamic | 0.0 ns (N=4096) | -0.2 ns..0.2 ns | 0.0 ns | 0.0 ns | 15 ns |
| vkCmdDispatch | 1 group, alone (the +dispatch baseline) | trivial | 128 ns (N=4096) | 128 ns..129 ns | 2048 ns | 128 ns | 308 ns |
| vkCmdBindDescriptorBuffersEXT+Offsets | bind buffers + set offsets | trivial | 4.2 ns (N=4096) | 4.2 ns..4.5 ns | 0.0 ns | 5.0 ns | 35 ns |
| vkCmdBindIndexBuffer | uint32, alternate offsets, +draw(3, 1px) | trivial | 4.8 ns (N=4096) | 4.5 ns..4.8 ns | 0.0 ns | 5.3 ns | 56 ns |
| vkCmdSetStencilReference | alternate values, +draw(3, 1px) | trivial dynamic | 4.1 ns (N=4096) | 4.0 ns..4.6 ns | 0.0 ns | 4.8 ns | 70 ns |
| vkCmdBindPipeline | compute, switch trivial<->medium | trivial|medium | 0.0 ns (N=4096) | -0.2 ns..0.1 ns | 0.0 ns | 0.0 ns | 65 ns |
| vkCmdSetColorBlendEnableEXT | alternate values, +draw(3, 1px) | trivial dynamic | 4.2 ns (N=4096) | 4.0 ns..6.1 ns | 0.0 ns | 4.9 ns | 79 ns |
| vkCmdSetColorWriteMaskEXT | alternate values, +draw(3, 1px) | trivial dynamic | 6.9 ns (N=4096) | 6.8 ns..7.0 ns | 0.0 ns | 7.5 ns | 65 ns |
| vkCmdBindPipeline | graphics, switch state blend off<->on, +draw(3, 1px) | trivial | 99 ns (N=4096) | 99 ns..101 ns | 0.0 ns | 100 ns | 393 ns |
| vkCmdPushDescriptorSetKHR | 1 UBO, alternate offsets, +draw(3, 1px) | trivial | 4.9 ns (N=4096) | 4.7 ns..5.2 ns | 0.0 ns | 5.5 ns | 79 ns |
| vkCmdSetDepthWriteEnable | alternate values, +draw(3, 1px) | trivial dynamic | 4.0 ns (N=4096) | 3.7 ns..4.4 ns | 0.0 ns | 4.8 ns | 57 ns |
| vkCmdPushDescriptorSetKHR | 1 UBO, alternate offsets | trivial | 0.8 ns (N=4096) | 0.5 ns..0.8 ns | 0.0 ns | 1.0 ns | 39 ns |
| vkCmdBindIndexBuffer | uint32, alternate offsets | trivial | 1.0 ns (N=4096) | 0.9 ns..1.0 ns | 0.0 ns | 1.3 ns | 17 ns |
| vkCmdSetDescriptorBufferOffsetsEXT | offsets only, alternate | trivial | 5.7 ns (N=4096) | 5.1 ns..6.8 ns | 0.0 ns | 6.6 ns | 34 ns |
| vkCmdPushConstants | 64 B, +draw(3, 1px) | trivial | 8.8 ns (N=4096) | 8.8 ns..9.1 ns | 0.0 ns | 9.7 ns | 106 ns |
| vkCmdDraw | 3 vertices, 1px, alone (the +draw baseline) | trivial dynamic | 3.0 ns (N=4096) | 2.8 ns..3.0 ns | 0.0 ns | 4.0 ns | 41 ns |
| vkCmdBindDescriptorSets | 1 set(s), alternate two groups, +draw(3, 1px) | trivial | 6.9 ns (N=4096) | 6.6 ns..7.8 ns | 0.0 ns | 7.8 ns | 72 ns |
| vkCmdSetBlendConstants | alternate values, +draw(3, 1px) | trivial dynamic | 4.4 ns (N=4096) | 4.2 ns..4.5 ns | 0.0 ns | 5.2 ns | 60 ns |
| vkCmdBindDescriptorBuffersEXT+Offsets | bind buffers + set offsets, +draw(3, 1px) | trivial | 5.8 ns (N=4096) | 5.5 ns..5.8 ns | 0.0 ns | 6.4 ns | 72 ns |
| vkCmdSetDepthBias | alternate values | trivial dynamic | 1.2 ns (N=4096) | 1.2 ns..1.4 ns | 0.0 ns | 1.7 ns | 24 ns |
| vkCmdBindDescriptorSets | 1 set, one dynamic UBO offset, alternate offsets, +draw(3, 1px) | trivial | 5.5 ns (N=4096) | 5.4 ns..5.8 ns | 0.0 ns | 6.3 ns | 69 ns |
| vkCmdSetStencilReference | alternate values | trivial dynamic | 1.2 ns (N=4096) | 1.0 ns..1.2 ns | 0.0 ns | 1.7 ns | 30 ns |
| vkCmdPushConstants | 16 B, +draw(3, 1px) | trivial | 4.9 ns (N=4096) | 4.8 ns..5.1 ns | 0.0 ns | 5.9 ns | 96 ns |
| vkCmdSetScissor | alternate values, +draw(3, 1px) | trivial dynamic | 3.8 ns (N=4096) | 3.5 ns..3.8 ns | 0.0 ns | 4.7 ns | 64 ns |
| vkCmdBindDescriptorSets | compute, 1 set, alternate | trivial | 0.0 ns (N=4096) | -0.1 ns..0.2 ns | 0.0 ns | 0.0 ns | 44 ns |
| vkCmdSetViewport | alternate values, +draw(3, 1px) | trivial dynamic | 7.5 ns (N=4096) | 7.1 ns..8.0 ns | 0.0 ns | 8.4 ns | 179 ns |
| vkCmdBindPipeline | compute, same pipeline again | trivial | 0.0 ns (N=4096) | -0.2 ns..0.2 ns | 0.0 ns | 0.0 ns | 66 ns |
| vkCmdBindPipeline | graphics, switch shaders trivial<->medium, +draw(3, 1px) | trivial|medium | 105 ns (N=4096) | 104 ns..105 ns | 0.0 ns | 106 ns | 393 ns |
| vkCmdBindPipeline | graphics, switch shaders trivial<->medium | trivial|medium | 102 ns (N=4096) | 102 ns..102 ns | 0.0 ns | 103 ns | 344 ns |
| vkCmdBindDescriptorSets | 1 set, one dynamic UBO offset, alternate offsets | trivial | 4.2 ns (N=4096) | 4.2 ns..4.6 ns | 0.0 ns | 5.0 ns | 32 ns |
| vkCmdSetCullMode | alternate values, +draw(3, 1px) | trivial dynamic | 3.2 ns (N=4096) | 3.1 ns..3.2 ns | 0.0 ns | 4.0 ns | 56 ns |
| vkCmdSetFrontFace | alternate values, +draw(3, 1px) | trivial dynamic | 3.5 ns (N=4096) | 3.2 ns..3.8 ns | 0.0 ns | 4.3 ns | 57 ns |
| vkCmdBindDescriptorSets | 2 set(s), alternate two groups | trivial | 7.0 ns (N=4096) | 6.6 ns..7.4 ns | 0.0 ns | 8.2 ns | 44 ns |

## Rendering begin and end

| command | variant | pipeline | GPU/cmd (N max) | p5..p95 | GPU at N=1 | slope | CPU record |
|---|---|---|---|---|---|---|---|
| vkCmdBeginRenderPass+End | 4 color rgba8 1024, dontcare/store, render pass object |  | 33 ns (N=4096) | 33 ns..44 ns | 1424 ns | 33 ns | 1362 ns |
| vkCmdBeginRendering+End | 4 color rgba8 1024, clear/dontcare |  | 3960 ns (N=4096) | 3925 ns..4014 ns | 6688 ns | 3967 ns | 2393 ns |
| vkCmdBeginRendering+End | 3 color rgba8 1024, clear/dontcare |  | 2900 ns (N=4096) | 2897 ns..2903 ns | 5208 ns | 2890 ns | 2017 ns |
| vkCmdBeginRendering+End | only depth d32 1024, load/store |  | 27 ns (N=4096) | 27 ns..31 ns | 2600 ns | 26 ns | 896 ns |
| vkCmdBeginRenderPass+End | 4 color rgba8 1024, clear/dontcare, render pass object |  | 3957 ns (N=4096) | 3925 ns..4002 ns | 6768 ns | 3963 ns | 2068 ns |
| vkCmdBeginRenderPass+End | 1 color rgba8 1024, dontcare/store, render pass object |  | 27 ns (N=4096) | 26 ns..28 ns | 1432 ns | 26 ns | 753 ns |
| vkCmdBeginRendering+End | 1 color rgba8 1024, load/store |  | 26 ns (N=4096) | 26 ns..27 ns | 1992 ns | 25 ns | 950 ns |
| vkCmdBeginRendering+End | 2 color rgba8 1024, dontcare/dontcare |  | 1545 ns (N=4096) | 1543 ns..1546 ns | 3048 ns | 1544 ns | 1209 ns |
| vkCmdBeginRendering+End | 1 color rgba8 1024, clear/dontcare |  | 1014 ns (N=4096) | 1013 ns..1014 ns | 3200 ns | 1012 ns | 1221 ns |
| vkCmdBeginRenderPass+End | 1 color rgba8 1024, load/store, render pass object |  | 26 ns (N=4096) | 26 ns..27 ns | 1768 ns | 25 ns | 759 ns |
| vkCmdBeginRendering+End | 4 color rgba8 1024, load/dontcare |  | 3112 ns (N=4096) | 3110 ns..3114 ns | 4600 ns | 3108 ns | 1698 ns |
| vkCmdBeginRenderPass+End | 4 color rgba8 1024, clear/store, render pass object |  | 1816 ns (N=4096) | 1816 ns..1823 ns | 3344 ns | 1813 ns | 2031 ns |
| vkCmdBeginRendering+End | 4 color rgba8 1024, load/store |  | 35 ns (N=4096) | 33 ns..36 ns | 1536 ns | 34 ns | 1639 ns |
| vkCmdBeginRendering+End | 1 color rgba8 1024, dontcare/store |  | 26 ns (N=4096) | 26 ns..27 ns | 1584 ns | 25 ns | 941 ns |
| vkCmdBeginRenderPass+End | 4 color rgba8 1024, load/dontcare, render pass object |  | 3106 ns (N=4096) | 3104 ns..3107 ns | 5016 ns | 3102 ns | 1389 ns |
| vkCmdBeginRendering+End | 3 color rgba8 1024, load/store |  | 31 ns (N=4096) | 30 ns..33 ns | 1560 ns | 31 ns | 1413 ns |
| vkCmdBeginRendering+End | 4 color rgba8 1024, clear/store |  | 1816 ns (N=4096) | 1816 ns..1817 ns | 3208 ns | 1816 ns | 2327 ns |
| vkCmdBeginRenderPass+End | 4 color rgba8 1024, load/store, render pass object |  | 34 ns (N=4096) | 33 ns..38 ns | 1640 ns | 33 ns | 1353 ns |
| vkCmdBeginRenderPass+End | 1 color rgba8 1024, load/dontcare, render pass object |  | 792 ns (N=4096) | 788 ns..793 ns | 2448 ns | 792 ns | 770 ns |
| vkCmdBeginRenderPass+End | 4 color rgba8 1024, dontcare/dontcare, render pass object |  | 3103 ns (N=4096) | 3102 ns..3104 ns | 4744 ns | 3099 ns | 1387 ns |
| vkCmdBeginRendering+End | 3 color rgba8 1024, dontcare/store |  | 31 ns (N=4096) | 30 ns..34 ns | 1568 ns | 30 ns | 1409 ns |
| vkCmdBeginRendering+End | 2 color rgba8 1024, load/store |  | 28 ns (N=4096) | 28 ns..29 ns | 1752 ns | 27 ns | 1184 ns |
| vkCmdBeginRendering+End | 2 color rgba8 1024, load/dontcare |  | 1545 ns (N=4096) | 1543 ns..1547 ns | 3088 ns | 1544 ns | 1208 ns |
| vkCmdBeginRendering+End | 1 color rgba8 + depth d32 1024, load/store |  | 30 ns (N=4096) | 29 ns..32 ns | 2608 ns | 30 ns | 1175 ns |
| vkCmdBeginRendering+End | 1 color rgba8 1024, load/dontcare |  | 792 ns (N=4096) | 788 ns..794 ns | 2368 ns | 792 ns | 960 ns |
| vkCmdBeginRendering+End | 3 color rgba8 1024, clear/store |  | 1365 ns (N=4096) | 1365 ns..1365 ns | 2824 ns | 1364 ns | 1977 ns |
| vkCmdBeginRendering+End | only depth d32 1024, clear/store |  | 427 ns (N=4096) | 426 ns..428 ns | 3224 ns | 426 ns | 1159 ns |
| vkCmdBeginRendering+End | 1 color rgba8 1024, clear/store |  | 456 ns (N=4096) | 456 ns..456 ns | 2208 ns | 454 ns | 1213 ns |
| vkCmdBeginRendering+End | 4 color rgba8 1024, dontcare/store |  | 33 ns (N=4096) | 33 ns..35 ns | 1664 ns | 33 ns | 1627 ns |
| vkCmdBeginRendering+End | 3 color rgba8 1024, load/dontcare |  | 2314 ns (N=4096) | 2312 ns..2315 ns | 3928 ns | 2314 ns | 1468 ns |
| vkCmdBeginRenderPass+End | 1 color rgba8 1024, clear/dontcare, render pass object |  | 1012 ns (N=4096) | 1012 ns..1013 ns | 2880 ns | 1011 ns | 975 ns |
| vkCmdBeginRendering+End | 2 color rgba8 1024, clear/dontcare |  | 1937 ns (N=4096) | 1936 ns..1938 ns | 3920 ns | 1929 ns | 1639 ns |
| vkCmdBeginRendering+End | 1 color rgba8 + depth, clear/store, +draw(3, half the target) | trivial | 4298 ns (N=4096) | 4298 ns..4298 ns | 4096 ns | 4298 ns | 1758 ns |
| vkCmdBeginRendering+End | 4 color rgba8 1024, dontcare/dontcare |  | 3105 ns (N=4096) | 3103 ns..3107 ns | 4608 ns | 3101 ns | 1692 ns |
| vkCmdBeginRendering+End | 2 color rgba8 1024, dontcare/store |  | 30 ns (N=4096) | 29 ns..33 ns | 1680 ns | 29 ns | 1177 ns |
| vkCmdBeginRenderPass+End | 1 color rgba8 1024, dontcare/dontcare, render pass object |  | 792 ns (N=4096) | 788 ns..794 ns | 2424 ns | 792 ns | 776 ns |
| vkCmdBeginRendering+End | 3 color rgba8 1024, dontcare/dontcare |  | 2316 ns (N=4096) | 2314 ns..2318 ns | 4008 ns | 2316 ns | 1450 ns |
| vkCmdBeginRendering+End | 2 color rgba8 1024, clear/store |  | 912 ns (N=4096) | 908 ns..912 ns | 2480 ns | 911 ns | 1595 ns |
| vkCmdBeginRendering+End | 1 color rgba8 1024, dontcare/dontcare |  | 790 ns (N=4096) | 788 ns..791 ns | 2408 ns | 791 ns | 953 ns |
| vkCmdBeginRendering+End | 1 color rgba8 + depth d32 1024, clear/store |  | 945 ns (N=4096) | 944 ns..946 ns | 3520 ns | 944 ns | 1691 ns |
| vkCmdBeginRendering+End | 1 color rgba8 + depth, dontcare/store, +draw(3, half the target) | trivial | 3676 ns (N=4096) | 3676 ns..3696 ns | 3584 ns | 3667 ns | 1254 ns |
| vkCmdBeginRenderPass+End | 1 color rgba8 1024, clear/store, render pass object |  | 455 ns (N=4096) | 455 ns..455 ns | 1984 ns | 455 ns | 975 ns |
| vkCmdBeginRendering+End | 1 color rgba8 + depth, load/store, +draw(3, half the target) | trivial | 3676 ns (N=4096) | 3676 ns..3690 ns | 3840 ns | 3672 ns | 1250 ns |

## Other draws and dispatches

| command | variant | pipeline | GPU/cmd (N max) | p5..p95 | GPU at N=1 | slope | CPU record |
|---|---|---|---|---|---|---|---|
| vkCmdDrawIndirect | drawCount 16, 3 vertices each, 1px | trivial, blend off, depth off | 36 ns (N=4096) | 36 ns..39 ns | 0.0 ns | 37 ns | 66 ns |
| vkCmdDrawIndirect | drawCount 16, 3 vertices each, half the target | trivial, blend off, depth off | 58.8 us (N=4096) | 58.8 us..58.8 us | 59.9 us | 58.8 us | 79 ns |
| vkCmdDrawIndirect | drawCount 64, 3 vertices each, half the target | trivial, blend off, depth off | 235.3 us (N=1024) | 235.3 us..235.3 us | 233.5 us | 235.3 us | 84 ns |
| vkCmdDrawIndexed | 3 vertices, 1px | trivial, blend off, depth off | 3.2 ns (N=4096) | 3.1 ns..3.3 ns | 0.0 ns | 4.0 ns | 42 ns |
| vkCmdDrawIndexedIndirect | drawCount 16, 3 vertices each, 1px | trivial, blend off, depth off | 55 ns (N=4096) | 55 ns..55 ns | 0.0 ns | 56 ns | 67 ns |
| vkCmdDrawIndexedIndirect | drawCount 4, 3 vertices each, 1px | trivial, blend off, depth off | 30 ns (N=4096) | 30 ns..34 ns | 0.0 ns | 35 ns | 67 ns |
| vkCmdDrawIndirect | drawCount 4, 3 vertices each, 1px | trivial, blend off, depth off | 29 ns (N=4096) | 28 ns..33 ns | 0.0 ns | 35 ns | 66 ns |
| vkCmdDrawIndexedIndirect | drawCount 16, 3 vertices each, half the target | trivial, blend off, depth off | 58.8 us (N=4096) | 58.8 us..58.8 us | 65.5 us | 58.8 us | 81 ns |
| vkCmdDispatchIndirect | 64 groups of 64 | trivial | 258 ns (N=4096) | 257 ns..259 ns | 2048 ns | 258 ns | 357 ns |
| vkCmdDrawIndirect | drawCount 1, 3 vertices each, 1px | trivial, blend off, depth off | 28 ns (N=4096) | 27 ns..32 ns | 0.0 ns | 34 ns | 66 ns |
| vkCmdDrawIndexedIndirect | drawCount 64, 3 vertices each, half the target | trivial, blend off, depth off | 235.3 us (N=1024) | 235.3 us..235.6 us | 234.0 us | 235.2 us | 85 ns |
| vkCmdDrawIndexed | 98304 vertices, half the target | trivial, blend off, depth off | 11.9 us (N=4096) | 11.7 us..12.2 us | 11.3 us | 12.0 us | 44 ns |
| vkCmdDrawIndirect | drawCount 1, 3 vertices each, half the target | trivial, blend off, depth off | 3680 ns (N=4096) | 3680 ns..3697 ns | 2048 ns | 3672 ns | 71 ns |
| vkCmdDrawIndexedIndirect | drawCount 1, 3 vertices each, half the target | trivial, blend off, depth off | 3686 ns (N=4096) | 3685 ns..3686 ns | 2048 ns | 3686 ns | 73 ns |
| vkCmdDrawIndexedIndirect | drawCount 64, 3 vertices each, 1px | trivial, blend off, depth off | 195 ns (N=4096) | 195 ns..197 ns | 0.0 ns | 196 ns | 67 ns |
| vkCmdDrawIndexedIndirect | drawCount 4, 3 vertices each, half the target | trivial, blend off, depth off | 14.7 us (N=4096) | 14.7 us..14.7 us | 13.3 us | 14.7 us | 80 ns |
| vkCmdDrawIndirect | drawCount 64, 3 vertices each, 1px | trivial, blend off, depth off | 120 ns (N=4096) | 120 ns..138 ns | 0.0 ns | 121 ns | 67 ns |
| vkCmdDrawIndexedIndirect | drawCount 1, 3 vertices each, 1px | trivial, blend off, depth off | 28 ns (N=4096) | 27 ns..34 ns | 0.0 ns | 35 ns | 67 ns |
| vkCmdDrawIndirect | drawCount 4, 3 vertices each, half the target | trivial, blend off, depth off | 14.7 us (N=4096) | 14.7 us..14.7 us | 13.3 us | 14.7 us | 79 ns |

## Compound: a draw with the pipeline it runs (GPU ns per draw, at the largest N)

| pipeline | 3 vertices, 1px (vertex-bound) | 3 vertices, half the 1024x1024 target | 3072 vertices, 1px (vertex-bound) | 3072 vertices, half the 1024x1024 target | 98304 vertices, 1px (vertex-bound) | 98304 vertices, half the 1024x1024 target | 1048575 vertices, 1px (vertex-bound) | 1048575 vertices, half the 1024x1024 target |
|---|---|---|---|---|---|---|---|---|
| trivial, blend off, depth off | 3.0 ns | 3678 ns | 144 ns | 4148 ns | 4449 ns | 12.2 us | 47.4 us | 68.8 us |
| trivial, blend off, depth on | 3.0 ns | 3679 ns | 139 ns | 4148 ns | 4448 ns | 16.0 us | 47.4 us | 71.0 us |
| trivial, blend on, depth off | 3.4 ns | 3678 ns | 139 ns | 4150 ns | 4449 ns | 12.7 us | 47.4 us | 69.2 us |
| trivial, blend on, depth on | 3.2 ns | 3684 ns | 139 ns | 4153 ns | 4448 ns | 17.6 us | 47.4 us | 97.7 us |
| medium, blend off, depth off | 3.0 ns | 7949 ns | 139 ns | 9988 ns | 4448 ns | 20.5 us | 47.4 us | 84.7 us |
| medium, blend off, depth on | 3.0 ns | 8015 ns | 140 ns | 10.2 us | 4448 ns | 23.3 us | 47.4 us | 126.3 us |
| medium, blend on, depth off | 3.4 ns | 8248 ns | 139 ns | 10.3 us | 4448 ns | 24.0 us | 47.4 us | 85.8 us |
| medium, blend on, depth on | 3.2 ns | 8280 ns | 139 ns | 10.5 us | 4448 ns | 24.5 us | 47.4 us | 110.9 us |
| heavy, blend off, depth off | 2.9 ns | 140.9 us | 139 ns | 156.6 us | 4449 ns | 263.0 us | 47.5 us | 537.4 us |
| heavy, blend off, depth on | 3.0 ns | 140.9 us | 139 ns | 156.4 us | 4449 ns | 259.3 us | 47.4 us | 533.5 us |
| heavy, blend on, depth off | 3.0 ns | 140.7 us | 153 ns | 155.6 us | 4448 ns | 263.1 us | 47.4 us | 541.2 us |
| heavy, blend on, depth on | 3.4 ns | 140.7 us | 140 ns | 156.7 us | 4449 ns | 260.8 us | 47.4 us | 541.6 us |
| **median** | 3.0 ns | 8132 ns | 139 ns | 10.2 us | 4448 ns | 23.7 us | 47.4 us | 104.3 us |

Median over every draw case: 9134 ns.

## Compound: a dispatch with its pipeline (GPU ns per dispatch)

| pipeline | 1 groups of 64 | 64 groups of 64 | 1024 groups of 64 | 16384 groups of 64 |
|---|---|---|---|---|
| trivial | 129 ns | 236 ns | 1029 ns | 10.2 us |
| medium | 128 ns | 260 ns | 991 ns | 10.5 us |
| heavy | 128 ns | 850 ns | 14.5 us | 230.8 us |
| **median** | 128 ns | 260 ns | 1029 ns | 10.5 us |

Median over every dispatch case: 921 ns.

## Pairs, merges and reorders

| command | variant | pipeline | GPU/cmd (N max) | p5..p95 | GPU at N=1 | slope | CPU record |
|---|---|---|---|---|---|---|---|
| pair copy+copy | copy 64B; copy 64B (one call, two regions) |  | 22 ns (N=4096) | 22 ns..22 ns | 120 ns | 22 ns | 184 ns |
| pair barrier+copy | copy 256KiB; barrier transfer->transfer |  | 2291 ns (N=4096) | 2279 ns..2326 ns | 3544 ns | 2290 ns | 702 ns |
| pair clear+draw | pass(load) + draw | trivial | 3676 ns (N=4096) | 3676 ns..3690 ns | 3328 ns | 3668 ns | 1242 ns |
| pair barrier+copy | copy 4KiB; barrier transfer->transfer |  | 1040 ns (N=4096) | 1039 ns..1070 ns | 336 ns | 1045 ns | 358 ns |
| pair barrier+barrier | copy 256KiB; one barrier with both (merged) |  | 2293 ns (N=4096) | 2273 ns..2305 ns | 3584 ns | 2291 ns | 827 ns |
| pair copy+copy | copy 4MiB; copy 4MiB (two calls, disjoint) |  | 21.3 us (N=4096) | 21.3 us..21.3 us | 24.9 us | 21.3 us | 861 ns |
| reorder copies | copy A 4KiB; barrier; copy B 4KiB; barrier |  | 1287 ns (N=4096) | 1286 ns..1294 ns | 352 ns | 1298 ns | 629 ns |
| pair dispatch+barrier | dispatch 1 groups of 64; barrier compute->compute | medium | 1376 ns (N=4096) | 1366 ns..1383 ns | 2200 ns | 1377 ns | 807 ns |
| pair clear+draw | pass(load op clear), no draw | trivial | 455 ns (N=4096) | 455 ns..455 ns | 0.0 ns | 456 ns | 1449 ns |
| pair copy+copy | copy 256KiB; copy 256KiB (one call, two regions) |  | 2040 ns (N=4096) | 2040 ns..2041 ns | 4560 ns | 2039 ns | 794 ns |
| pair copy+copy | copy 4KiB; copy 4KiB (two calls, disjoint) |  | 172 ns (N=4096) | 169 ns..191 ns | 416 ns | 164 ns | 217 ns |
| reorder copies | copy A 4MiB; copy B 4MiB; barrier |  | 22.4 us (N=4096) | 22.4 us..22.4 us | 23.5 us | 22.4 us | 1157 ns |
| reorder copies | copy A 256KiB; copy B 256KiB; barrier |  | 3369 ns (N=4096) | 3342 ns..3398 ns | 4528 ns | 3367 ns | 1131 ns |
| pair copy+copy | copy 256KiB; copy 256KiB (two calls, disjoint) |  | 2046 ns (N=4096) | 2040 ns..2046 ns | 4728 ns | 2044 ns | 827 ns |
| pair dispatch+barrier | dispatch 16 groups of 64; barrier compute->compute | medium | 1376 ns (N=4096) | 1360 ns..1397 ns | 2048 ns | 1376 ns | 818 ns |
| pair barrier+barrier | copy 64B; barrier t->t; barrier color->fragment (two calls) |  | 1026 ns (N=4096) | 944 ns..1093 ns | 144 ns | 1067 ns | 500 ns |
| pair barrier+barrier | copy 64B; one barrier with both (merged) |  | 944 ns (N=4096) | 940 ns..954 ns | 208 ns | 953 ns | 489 ns |
| reorder copies | copy A 4KiB; copy B 4KiB; barrier |  | 1294 ns (N=4096) | 1287 ns..1301 ns | 336 ns | 1310 ns | 475 ns |
| reorder copies | copy A 4MiB; barrier; copy B 4MiB; barrier |  | 22.4 us (N=4096) | 22.4 us..22.4 us | 23.6 us | 22.4 us | 1311 ns |
| pair barrier+barrier | copy 256KiB; barrier t->t; barrier color->fragment (two calls) |  | 2300 ns (N=4096) | 2293 ns..2344 ns | 3376 ns | 2302 ns | 838 ns |
| pair clear+draw | pass(dontcare) + draw | trivial | 3676 ns (N=4096) | 3676 ns..3677 ns | 3072 ns | 3672 ns | 1248 ns |
| pair barrier+barrier | copy 4KiB; one barrier with both (merged) |  | 1040 ns (N=4096) | 1039 ns..1073 ns | 248 ns | 1054 ns | 488 ns |
| pair clear+draw | pass(load op clear) + draw | trivial | 4126 ns (N=4096) | 4126 ns..4141 ns | 3584 ns | 4121 ns | 1516 ns |
| reorder copies | copy A 64B; copy B 64B; barrier |  | 1101 ns (N=4096) | 1101 ns..1102 ns | 160 ns | 1114 ns | 474 ns |
| pair clear+draw | clear-image + barriers + pass(load) + draw | trivial | 6503 ns (N=4096) | 6502 ns..6504 ns | 8192 ns | 6496 ns | 2636 ns |
| pair copy+copy | copy 4MiB; copy 4MiB (one call, two regions) |  | 21.3 us (N=4096) | 21.3 us..21.3 us | 23.5 us | 21.3 us | 836 ns |
| pair dispatch+barrier | dispatch 64 groups of 64; barrier compute->compute | medium | 1428 ns (N=4096) | 1388 ns..1456 ns | 2048 ns | 1427 ns | 817 ns |
| pair clear+draw | pass(load) + vkCmdClearAttachments + draw | trivial | 4127 ns (N=4096) | 4126 ns..4141 ns | 3584 ns | 4122 ns | 1532 ns |
| pair barrier+barrier | copy 4MiB; barrier t->t; barrier color->fragment (two calls) |  | 11.8 us (N=4096) | 11.8 us..11.8 us | 12.8 us | 11.8 us | 849 ns |
| pair copy+copy | copy 64B; copy 64B (two calls, disjoint) |  | 22 ns (N=4096) | 22 ns..23 ns | 104 ns | 22 ns | 213 ns |
| pair dispatch+barrier | dispatch 1024 groups of 64; barrier compute->compute | medium | 2129 ns (N=4096) | 2121 ns..2285 ns | 3072 ns | 2090 ns | 824 ns |
| pair barrier+barrier | idle: barrier t->t; barrier color->fragment (two calls) |  | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -32 ns | - | 562 ns |
| pair barrier+copy | copy 64B; barrier transfer->transfer |  | 947 ns (N=4096) | 941 ns..967 ns | 160 ns | 962 ns | 362 ns |
| reorder copies | copy A 256KiB; barrier; copy B 256KiB; barrier |  | 3382 ns (N=4096) | 3372 ns..3392 ns | 4640 ns | 3382 ns | 1273 ns |
| pair barrier+copy | copy 4MiB; barrier transfer->transfer |  | 11.8 us (N=4096) | 11.7 us..11.8 us | 12.9 us | 11.8 us | 708 ns |
| pair barrier+barrier | copy 4MiB; one barrier with both (merged) |  | 11.8 us (N=4096) | 11.8 us..11.8 us | 12.7 us | 11.8 us | 841 ns |
| pair barrier+barrier | idle: one barrier with both (merged) |  | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -32 ns | - | 409 ns |
| reorder copies | copy A 64B; barrier; copy B 64B; barrier |  | 1101 ns (N=4096) | 1101 ns..1177 ns | 160 ns | 1088 ns | 626 ns |
| pair barrier+barrier | copy 4KiB; barrier t->t; barrier color->fragment (two calls) |  | 1041 ns (N=4096) | 1039 ns..1062 ns | 240 ns | 1053 ns | 502 ns |
| pair copy+copy | copy 4KiB; copy 4KiB (one call, two regions) |  | 168 ns (N=4096) | 168 ns..169 ns | 288 ns | 168 ns | 188 ns |

## CPU time (no GPU timestamps)

| call | variant | n | median | p5..p95 |
|---|---|---|---|---|
| vkQueueSubmit | 1 command buffers empty | 1 | 3195 ns | 2920 ns..4232 ns |
| vkQueueSubmit | 2 command buffers empty | 2 | 3296 ns | 3156 ns..3987 ns |
| vkQueueSubmit | 4 command buffers empty | 4 | 3404 ns | 3306 ns..3695 ns |
| vkQueueSubmit | 8 command buffers empty | 8 | 3840 ns | 3126 ns..4655 ns |
| vkQueueSubmit | 16 command buffers empty | 16 | 4091 ns | 3897 ns..4680 ns |
| vkQueueSubmit | 32 command buffers empty | 32 | 5530 ns | 5360 ns..7073 ns |
| vkQueueSubmit | 64 command buffers empty | 64 | 8994 ns | 8512 ns..10.1 us |
| vkQueueSubmit | 1 command buffers fill64 | 1 | 2636 ns | 2529 ns..3389 ns |
| vkQueueSubmit | 2 command buffers fill64 | 2 | 2746 ns | 2630 ns..3209 ns |
| vkQueueSubmit | 4 command buffers fill64 | 4 | 2972 ns | 2819 ns..3524 ns |
| vkQueueSubmit | 8 command buffers fill64 | 8 | 3269 ns | 3082 ns..3829 ns |
| vkQueueSubmit | 16 command buffers fill64 | 16 | 4062 ns | 3898 ns..4620 ns |
| vkQueueSubmit | 32 command buffers fill64 | 32 | 5554 ns | 5315 ns..6798 ns |
| vkQueueSubmit | 64 command buffers fill64 | 64 | 8709 ns | 8385 ns..9743 ns |
| vkQueueSubmit2 | 1 command buffers empty | 1 | 2504 ns | 2402 ns..3261 ns |
| vkQueueSubmit2 | 2 command buffers empty | 2 | 2607 ns | 2490 ns..3100 ns |
| vkQueueSubmit2 | 4 command buffers empty | 4 | 2814 ns | 2694 ns..3936 ns |
| vkQueueSubmit2 | 8 command buffers empty | 8 | 3164 ns | 3074 ns..3601 ns |
| vkQueueSubmit2 | 16 command buffers empty | 16 | 3939 ns | 3772 ns..4525 ns |
| vkQueueSubmit2 | 32 command buffers empty | 32 | 5401 ns | 5188 ns..5969 ns |
| vkQueueSubmit2 | 64 command buffers empty | 64 | 8398 ns | 7953 ns..9833 ns |
| vkQueueSubmit2 | 1 command buffers fill64 | 1 | 2533 ns | 2444 ns..2949 ns |
| vkQueueSubmit2 | 2 command buffers fill64 | 2 | 2690 ns | 2540 ns..4072 ns |
| vkQueueSubmit2 | 4 command buffers fill64 | 4 | 2885 ns | 2752 ns..3200 ns |
| vkQueueSubmit2 | 8 command buffers fill64 | 8 | 3272 ns | 3123 ns..4037 ns |
| vkQueueSubmit2 | 16 command buffers fill64 | 16 | 4101 ns | 3865 ns..4877 ns |
| vkQueueSubmit2 | 32 command buffers fill64 | 32 | 5542 ns | 5313 ns..6323 ns |
| vkQueueSubmit2 | 64 command buffers fill64 | 64 | 8382 ns | 7980 ns..9306 ns |
| vkQueueSubmit2 | 1 command buffer empty, timeline signal | 1 | 2543 ns | 2395 ns..3787 ns |
| vkWaitForFences | signaled fence | 1 | 116 ns | 114 ns..127 ns |
| vkGetFenceStatus | signaled fence | 1 | 43 ns | 42 ns..46 ns |
| vkResetFences | unsignaled fence | 1 | 13 ns | 12 ns..14 ns |
| vkGetSemaphoreCounterValue | timeline | 1 | 11 ns | 11 ns..11 ns |
| vkWaitSemaphores | value reached | 1 | 82 ns | 79 ns..91 ns |
| vkSignalSemaphore | host signal | 1 | 3562 ns | 3535 ns..3675 ns |
| vkWaitForFences | submit+wait round trip | 1 | 31.6 us | 31.1 us..32.4 us |
| vkWaitSemaphores | submit+wait round trip | 1 | 31.4 us | 30.9 us..32.5 us |
| vkQueueWaitIdle | submit+wait round trip | 1 | 31.9 us | 31.4 us..33.3 us |
