
## Sync

| command | variant | pipeline | GPU/cmd (N max) | p5..p95 | GPU at N=1 | slope | CPU record |
|---|---|---|---|---|---|---|---|
| vkCmdPipelineBarrier2 | image 1024 rgba8 color-attachment<->shader-read, sync2 |  | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 86 ns |
| vkCmdPipelineBarrier | memory all->all, sync1 |  | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 100 ns |
| vkCmdPipelineBarrier2 | memory transfer->fragment, sync2 |  | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 83 ns |
| vkCmdPipelineBarrier2 | 1 buffer barriers 256B transfer->transfer in one call, sync2 |  | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 135 ns |
| vkCmdSetEvent2/vkCmdWaitEvents2 | set+wait+reset, transfer->transfer, sync2 |  | 4642 ns (N=4096) | 4377 ns..5010 ns | 4635 ns | 3904 ns | 397 ns |
| vkCmdPipelineBarrier | image 1024 d32 depth-attachment<->shader-read, sync1 |  | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 141 ns |
| vkCmdPipelineBarrier | memory color-attachment->fragment, sync1 |  | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 104 ns |
| vkCmdPipelineBarrier | image 4096 rgba8 transfer-dst<->transfer-src, sync1 |  | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 140 ns |
| vkCmdSetEvent2/vkCmdWaitEvents2 | set+wait, transfer->transfer, sync2 |  | 656 ns (N=4096) | 648 ns..805 ns | 781 ns | 667 ns | 302 ns |
| vkCmdPipelineBarrier | image 4096 rgba8 transfer-dst<->general, sync1 |  | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 75 ns |
| vkCmdPipelineBarrier | image 1024 rgba8 undefined->color-attachment (discard), sync1 |  | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 171 ns |
| vkCmdPipelineBarrier2 | image 1024 d32 depth-attachment<->shader-read, sync2 |  | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 51 ns |
| vkCmdSetEvent/vkCmdWaitEvents | reset, transfer->transfer, sync1 |  | 279 ns (N=4096) | 251 ns..352 ns | 469 ns | 288 ns | 95 ns |
| vkCmdPipelineBarrier2 | 16 buffer barriers 256B transfer->transfer in one call, sync2 |  | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 482 ns |
| vkCmdPipelineBarrier2 | execution only all->all, sync2 |  | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 59 ns |
| vkCmdSetEvent/vkCmdWaitEvents | set+wait, transfer->transfer, sync1 |  | 1554 ns (N=4096) | 1538 ns..1601 ns | 1927 ns | 1292 ns | 261 ns |
| vkCmdPipelineBarrier | memory transfer->fragment, sync1 |  | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 48 ns |
| vkCmdPipelineBarrier2 | image 4096 rgba8 transfer-dst<->general, sync2 |  | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 52 ns |
| vkCmdPipelineBarrier2 | 4 buffer barriers 256B transfer->transfer in one call, sync2 |  | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 257 ns |
| vkCmdPipelineBarrier2 | 1 image barriers 1024 rgba8 color-attachment<->shader-read in one call, sync2 |  | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 142 ns |
| vkCmdPipelineBarrier | buffer 256B transfer->transfer, sync1 |  | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 40 ns |
| vkCmdPipelineBarrier2 | 2 image barriers 1024 rgba8 color-attachment<->shader-read in one call, sync2 |  | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 249 ns |
| vkCmdSetEvent2/vkCmdWaitEvents2 | reset, transfer->transfer, sync2 |  | 168 ns (N=4096) | 166 ns..178 ns | 260 ns | 175 ns | 58 ns |
| vkCmdPipelineBarrier2 | image 1024 rgba8 undefined->color-attachment (discard), sync2 |  | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 72 ns |
| vkCmdPipelineBarrier2 | 4 image barriers 1024 rgba8 color-attachment<->shader-read in one call, sync2 |  | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 130 ns |
| vkCmdPipelineBarrier2 | image 4096 rgba8 transfer-dst<->transfer-src, sync2 |  | 0.0 ns (N=4096) | 0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 51 ns |
| vkCmdPipelineBarrier2 | buffer 64MiB transfer->transfer, sync2 |  | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 144 ns |
| vkCmdPipelineBarrier | execution only all->all, sync1 |  | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 135 ns |
| vkCmdPipelineBarrier | memory compute->compute (same stage), sync1 |  | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 84 ns |
| vkCmdPipelineBarrier | buffer 64MiB transfer->compute, sync1 |  | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 78 ns |
| vkCmdPipelineBarrier2 | 8 buffer barriers 256B transfer->transfer in one call, sync2 |  | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 255 ns |
| vkCmdPipelineBarrier2 | memory compute->indirect+vertex-input, sync2 |  | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 147 ns |
| vkCmdPipelineBarrier2 | memory color-attachment->fragment, sync2 |  | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 86 ns |
| vkCmdPipelineBarrier2 | 2 buffer barriers 256B transfer->transfer in one call, sync2 |  | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 97 ns |
| vkCmdPipelineBarrier | buffer 64MiB transfer->transfer, sync1 |  | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 134 ns |
| vkCmdPipelineBarrier2 | memory transfer->transfer (same stage), sync2 |  | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 144 ns |
| vkCmdSetEvent/vkCmdWaitEvents | set+wait+reset, transfer->transfer, sync1 |  | 4450 ns (N=4096) | 4317 ns..5634 ns | 5833 ns | 3760 ns | 349 ns |
| vkCmdPipelineBarrier2 | buffer 256B transfer->transfer, sync2 |  | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 107 ns |
| vkCmdPipelineBarrier2 | memory compute->compute (same stage), sync2 |  | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 115 ns |
| vkCmdSetEvent/vkCmdWaitEvents | set, transfer->transfer, sync1 |  | 488 ns (N=4096) | 488 ns..488 ns | 1094 ns | 487 ns | 100 ns |
| vkCmdPipelineBarrier | memory transfer->transfer (same stage), sync1 |  | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 135 ns |
| vkCmdPipelineBarrier2 | buffer 64MiB transfer->compute, sync2 |  | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 144 ns |
| vkCmdPipelineBarrier | image 1024 rgba8 color-attachment<->shader-read, sync1 |  | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 141 ns |
| vkCmdSetEvent2/vkCmdWaitEvents2 | set, transfer->transfer, sync2 |  | 488 ns (N=4096) | 488 ns..488 ns | 1094 ns | 487 ns | 115 ns |
| vkCmdPipelineBarrier2 | memory all->all, sync2 |  | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 131 ns |
| vkCmdPipelineBarrier | memory compute->indirect+vertex-input, sync1 |  | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 138 ns |

## Copies

| command | variant | pipeline | GPU/cmd (N max) | p5..p95 | GPU at N=1 | slope | CPU record |
|---|---|---|---|---|---|---|---|
| vkCmdCopyBufferToImage | buffer->image rgba8 4096x4096 (64MiB), src host-visible |  | 1.72 ms (N=64) | 1.71 ms..1.78 ms | 1.52 ms | 1.72 ms | 5532 ns |
| vkCmdCopyBufferToImage | buffer->image rgba8 64x64 (16KiB), src host-visible |  | 5031 ns (N=4096) | 3703 ns..5996 ns | 2500 ns | 5684 ns | 3478 ns |
| vkCmdCopyBuffer | buffer->buffer 256KiB, src host-visible |  | 9063 ns (N=4096) | 8308 ns..10.3 us | 9375 ns | 6748 ns | 3557 ns |
| vkCmdCopyBufferToImage | buffer->image rgba8 1024x1024 (4MiB), src host-visible |  | 69.3 us (N=1024) | 68.0 us..73.3 us | 93.5 us | 67.6 us | 4772 ns |
| vkCmdCopyBuffer | buffer->buffer 64MiB, src device-local |  | 2.39 ms (N=64) | 2.33 ms..2.54 ms | 5.18 ms | 2.35 ms | 5375 ns |
| vkCmdCopyBufferToImage | buffer->image rgba8 16x16 (1KiB), src host-visible |  | 3401 ns (N=4096) | 2490 ns..4581 ns | 2135 ns | 3915 ns | 3468 ns |
| vkCmdCopyBufferToImage | buffer->image rgba8 256x256 (256KiB), src host-visible |  | 8290 ns (N=4096) | 7249 ns..9153 ns | 9219 ns | 6904 ns | 3478 ns |
| vkCmdCopyBuffer | buffer->buffer 4MiB, src host-visible |  | 131.9 us (N=1024) | 128.9 us..135.5 us | 189.0 us | 132.1 us | 4844 ns |
| vkCmdCopyBufferToImage | buffer->image rgba8 16x16 (1KiB), src device-local |  | 2662 ns (N=4096) | 1869 ns..3818 ns | 2135 ns | 2953 ns | 3124 ns |
| vkCmdCopyBufferToImage | buffer->image rgba8 4096x4096 (64MiB), src device-local |  | 1.97 ms (N=64) | 1.93 ms..2.03 ms | 2.66 ms | 1.97 ms | 5594 ns |
| vkCmdCopyBuffer | buffer->buffer 1KiB, src device-local |  | 3002 ns (N=4096) | 2209 ns..4266 ns | 2188 ns | 3387 ns | 3580 ns |
| vkCmdCopyBuffer | buffer->buffer 1KiB, src host-visible |  | 4721 ns (N=4096) | 4195 ns..4774 ns | 2188 ns | 4730 ns | 3518 ns |
| vkCmdCopyBufferToImage | buffer->image rgba8 64x64 (16KiB), src device-local |  | 4004 ns (N=4096) | 2908 ns..5153 ns | 2500 ns | 4623 ns | 3890 ns |
| vkCmdCopyBuffer | buffer->buffer 4MiB, src device-local |  | 130.5 us (N=1024) | 124.1 us..134.6 us | 175.2 us | 130.4 us | 4842 ns |
| vkCmdCopyBuffer | buffer->buffer 256KiB, src device-local |  | 9449 ns (N=4096) | 8706 ns..10.5 us | 14.3 us | 5218 ns | 3641 ns |
| vkCmdCopyBuffer | buffer->buffer 16KiB, src device-local |  | 6672 ns (N=4096) | 4645 ns..9307 ns | 9010 ns | 7653 ns | 3256 ns |
| vkCmdCopyBuffer | buffer->buffer 64MiB, src host-visible |  | 2.59 ms (N=64) | 2.49 ms..2.65 ms | 4.84 ms | 2.58 ms | 5490 ns |
| vkCmdCopyBufferToImage | buffer->image rgba8 4x4 (64B), src host-visible |  | 6621 ns (N=4096) | 6545 ns..6819 ns | 3958 ns | 6676 ns | 2887 ns |
| vkCmdCopyBufferToImage | buffer->image rgba8 4x4 (64B), src device-local |  | 3612 ns (N=4096) | 2784 ns..4758 ns | 2188 ns | 4166 ns | 2981 ns |
| vkCmdCopyBuffer | buffer->buffer 64B, src host-visible |  | 2625 ns (N=4096) | 1991 ns..3900 ns | 2031 ns | 2941 ns | 3024 ns |
| vkCmdCopyBufferToImage | buffer->image rgba8 1024x1024 (4MiB), src device-local |  | 78.2 us (N=1024) | 76.5 us..83.0 us | 213.7 us | 74.5 us | 4766 ns |
| vkCmdCopyBufferToImage | buffer->image rgba8 256x256 (256KiB), src device-local |  | 8301 ns (N=4096) | 7201 ns..12.0 us | 8438 ns | 6427 ns | 3370 ns |
| vkCmdCopyBuffer | buffer->buffer 16KiB, src host-visible |  | 8106 ns (N=4096) | 5400 ns..9694 ns | 4010 ns | 9565 ns | 3057 ns |
| vkCmdCopyBuffer | buffer->buffer 64B, src device-local |  | 4105 ns (N=4096) | 4017 ns..5301 ns | 2396 ns | 4424 ns | 3501 ns |

## Clears and blits

| command | variant | pipeline | GPU/cmd (N max) | p5..p95 | GPU at N=1 | slope | CPU record |
|---|---|---|---|---|---|---|---|
| vkCmdClearColorImage | color rgba16f 1024x1024 |  | 42.0 us (N=4096) | 41.5 us..42.5 us | 43.3 us | 42.0 us | 2507 ns |
| vkCmdBlitImage | rgba32f 1024->1024 (unscaled), linear |  | 86.4 us (N=1024) | 86.2 us..87.2 us | 343.6 us | 86.2 us | 3314 ns |
| vkCmdClearColorImage | color rgba8 1024x1024 |  | 21.6 us (N=4096) | 20.6 us..22.5 us | 60.8 us | 20.0 us | 2272 ns |
| vkCmdClearAttachments | color rgba8, 64x64 rect, in pass |  | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 2709 ns |
| vkCmdClearAttachments | depth d32, full 1024x1024, in pass |  | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 2524 ns |
| vkCmdBlitImage | rgba32f 1024->512 (scaled), linear |  | 53.6 us (N=4096) | 53.5 us..53.8 us | 53.7 us | 53.6 us | 2612 ns |
| vkCmdClearColorImage | color rgba8 256x256 |  | 3810 ns (N=4096) | 2716 ns..6054 ns | 2865 ns | 4228 ns | 2518 ns |
| vkCmdClearColorImage | color rgba32f 1024x1024 |  | 80.5 us (N=1024) | 79.4 us..84.2 us | 96.0 us | 79.7 us | 2503 ns |
| vkCmdBlitImage | rgba8 1024->512 (scaled), nearest |  | 15.2 us (N=4096) | 15.0 us..15.4 us | 15.6 us | 12.9 us | 2450 ns |
| vkCmdClearDepthStencilImage | depth d32 1024x1024 |  | 12.0 us (N=4096) | 11.6 us..13.0 us | 23.2 us | 10.6 us | 2073 ns |
| vkCmdClearColorImage | color rgba8 4096x4096 |  | 331.4 us (N=256) | 325.4 us..343.8 us | 853.0 us | 331.4 us | 2643 ns |
| vkCmdBlitImage | rgba8->rgba16f 1024->1024 (format conversion), linear |  | 43.1 us (N=4096) | 43.0 us..43.5 us | 174.2 us | 43.2 us | 3087 ns |
| vkCmdBlitImage | rgba16f 1024->512 (scaled), linear |  | 24.1 us (N=4096) | 24.0 us..24.3 us | 24.5 us | 24.1 us | 2804 ns |
| vkCmdBlitImage | rgba8 1024->512 (scaled), linear |  | 15.2 us (N=4096) | 15.1 us..15.4 us | 21.9 us | 12.8 us | 2642 ns |
| vkCmdBlitImage | rgba16f 1024->1024 (unscaled), linear |  | 45.3 us (N=4096) | 45.1 us..45.6 us | 45.3 us | 45.3 us | 2542 ns |
| vkCmdClearAttachments | color rgba8, full 1024x1024, in pass |  | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 2587 ns |
| vkCmdBlitImage | rgba8 1024->1024 (unscaled), linear |  | 28.4 us (N=4096) | 28.3 us..28.5 us | 35.0 us | 26.2 us | 2515 ns |

## Binds and dynamic state (alone, and with a 3-vertex draw in one pixel)

| command | variant | pipeline | GPU/cmd (N max) | p5..p95 | GPU at N=1 | slope | CPU record |
|---|---|---|---|---|---|---|---|
| vkCmdSetCullMode | alternate values | trivial dynamic | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 10 ns |
| vkCmdBindPipeline | graphics, switch shaders trivial<->medium, +draw(3, 1px) | trivial|medium | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 1572 ns |
| vkCmdDraw | 3 vertices, 1px, alone (the +draw baseline) | trivial dynamic | 0.0 ns (N=4096) | 0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 302 ns |
| vkCmdSetDepthTestEnable | alternate values | trivial dynamic | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 31 ns |
| vkCmdSetDepthCompareOp | alternate values | trivial dynamic | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 28 ns |
| vkCmdBindDescriptorSets | 3 set(s), alternate two groups | trivial | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 117 ns |
| vkCmdSetViewport | alternate values | trivial dynamic | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 24 ns |
| vkCmdSetDescriptorBufferOffsetsEXT | offsets only, alternate, +draw(3, 1px) | trivial | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 708 ns |
| vkCmdBindPipeline | graphics, switch state depth off<->on | trivial | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 29 ns |
| vkCmdSetDepthBias | alternate values | trivial dynamic | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 27 ns |
| vkCmdBindDescriptorSets | 4 set(s), alternate two groups, +draw(3, 1px) | trivial | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 1083 ns |
| vkCmdBindPipeline | graphics, switch state depth off<->on, +draw(3, 1px) | trivial | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 1503 ns |
| vkCmdPushConstants | 64 B | trivial | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 30 ns |
| vkCmdSetFrontFace | alternate values, +draw(3, 1px) | trivial dynamic | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 665 ns |
| vkCmdBindIndexBuffer | uint32, alternate offsets | trivial | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 50 ns |
| vkCmdBindDescriptorSets | 2 set(s), alternate two groups | trivial | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 162 ns |
| vkCmdBindDescriptorSets | 3 set(s), alternate two groups, +draw(3, 1px) | trivial | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 1220 ns |
| vkCmdBindDescriptorBuffersEXT+Offsets | bind buffers + set offsets | trivial | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 180 ns |
| vkCmdSetDepthCompareOp | alternate values, +draw(3, 1px) | trivial dynamic | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 836 ns |
| vkCmdPushConstants | 16 B | trivial | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 34 ns |
| vkCmdDraw | 3 vertices, 1px, alone (the +draw baseline) | trivial | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 298 ns |
| vkCmdBindVertexBuffers | 1 binding, alternate buffers, +draw(3, 1px) | trivial | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 612 ns |
| vkCmdSetDepthTestEnable | alternate values, +draw(3, 1px) | trivial dynamic | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 627 ns |
| vkCmdSetScissor | alternate values | trivial dynamic | 0.0 ns (N=4096) | 0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 38 ns |
| vkCmdSetDescriptorBufferOffsetsEXT | offsets only, alternate | trivial | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 137 ns |
| vkCmdBindDescriptorSets | 1 set, one dynamic UBO offset, alternate offsets | trivial | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 127 ns |
| vkCmdPushConstants | 4 B | trivial | 0.0 ns (N=4096) | 0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 34 ns |
| vkCmdBindDescriptorSets | compute, 1 set, alternate, +dispatch(1) | trivial | 873 ns (N=4096) | 871 ns..874 ns | 2656 ns | 870 ns | 1133 ns |
| vkCmdSetViewport | alternate values, +draw(3, 1px) | trivial dynamic | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 670 ns |
| vkCmdBindPipeline | graphics, switch state blend off<->on | trivial | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 80 ns |
| vkCmdBindPipeline | graphics, switch shaders trivial<->medium | trivial|medium | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 80 ns |
| vkCmdPushConstants | 128 B, +draw(3, 1px) | trivial | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 502 ns |
| vkCmdSetDepthBias | alternate values, +draw(3, 1px) | trivial dynamic | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 606 ns |
| vkCmdDispatch | 1 group, alone (the +dispatch baseline) | trivial | 906 ns (N=4096) | 904 ns..907 ns | 2865 ns | 939 ns | 330 ns |
| vkCmdSetDepthWriteEnable | alternate values | trivial dynamic | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 21 ns |
| vkCmdBindDescriptorSets | compute, 1 set, alternate | trivial | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 92 ns |
| vkCmdBindIndexBuffer | uint32, alternate offsets, +draw(3, 1px) | trivial | 0.0 ns (N=4096) | 0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 321 ns |
| vkCmdSetStencilReference | alternate values | trivial dynamic | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 28 ns |
| vkCmdBindPipeline | compute, switch trivial<->medium | trivial|medium | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 43 ns |
| vkCmdBindDescriptorSets | 1 set(s), alternate two groups, +draw(3, 1px) | trivial | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 959 ns |
| vkCmdBindPipeline | compute, same pipeline again, +dispatch(1) | trivial | 470 ns (N=4096) | 469 ns..511 ns | 1198 ns | 485 ns | 376 ns |
| vkCmdBindPipeline | compute, switch trivial<->medium, +dispatch(1) | trivial|medium | 995 ns (N=4096) | 799 ns..1132 ns | 1667 ns | 1078 ns | 665 ns |
| vkCmdPushDescriptorSetKHR | 1 UBO, alternate offsets, +draw(3, 1px) | trivial | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 882 ns |
| vkCmdSetDepthWriteEnable | alternate values, +draw(3, 1px) | trivial dynamic | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 731 ns |
| vkCmdPushConstants | 128 B | trivial | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 22 ns |
| vkCmdBindVertexBuffers | 1 binding, alternate buffers | trivial | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 79 ns |
| vkCmdPushDescriptorSetKHR | 1 UBO, alternate offsets | trivial | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 100 ns |
| vkCmdPushConstants | 64 B, +draw(3, 1px) | trivial | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 650 ns |
| vkCmdBindDescriptorSets | 2 set(s), alternate two groups, +draw(3, 1px) | trivial | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 1082 ns |
| vkCmdSetBlendConstants | alternate values, +draw(3, 1px) | trivial dynamic | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 628 ns |
| vkCmdBindDescriptorBuffersEXT+Offsets | bind buffers + set offsets, +draw(3, 1px) | trivial | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 1152 ns |
| vkCmdSetBlendConstants | alternate values | trivial dynamic | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 31 ns |
| vkCmdBindDescriptorSets | 1 set, one dynamic UBO offset, alternate offsets, +draw(3, 1px) | trivial | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 921 ns |
| vkCmdSetFrontFace | alternate values | trivial dynamic | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 26 ns |
| vkCmdPushConstants | 16 B, +draw(3, 1px) | trivial | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 503 ns |
| vkCmdBindPipeline | graphics, same pipeline again, +draw(3, 1px) | trivial | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 514 ns |
| vkCmdSetScissor | alternate values, +draw(3, 1px) | trivial dynamic | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 799 ns |
| vkCmdBindPipeline | compute, same pipeline again | trivial | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 21 ns |
| vkCmdBindPipeline | graphics, switch state blend off<->on, +draw(3, 1px) | trivial | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 1531 ns |
| vkCmdBindPipeline | graphics, same pipeline again | trivial | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 14 ns |
| vkCmdBindDescriptorSets | 4 set(s), alternate two groups | trivial | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 80 ns |
| vkCmdSetCullMode | alternate values, +draw(3, 1px) | trivial dynamic | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 635 ns |
| vkCmdSetStencilReference | alternate values, +draw(3, 1px) | trivial dynamic | 0.0 ns (N=4096) | 0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 452 ns |
| vkCmdBindDescriptorSets | 1 set(s), alternate two groups | trivial | 0.0 ns (N=4096) | 0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 122 ns |

## Rendering begin and end

| command | variant | pipeline | GPU/cmd (N max) | p5..p95 | GPU at N=1 | slope | CPU record |
|---|---|---|---|---|---|---|---|
| vkCmdBeginRenderPass+End | 1 color rgba8 1024, clear/store, render pass object |  | 5518 ns (N=4096) | 4200 ns..8528 ns | 25.8 us | 2025 ns | 5407 ns |
| vkCmdBeginRenderPass+End | 4 color rgba8 1024, clear/dontcare, render pass object |  | 68.3 us (N=1024) | 63.5 us..70.5 us | 89.5 us | 54.8 us | 11.6 us |
| vkCmdBeginRenderPass+End | 1 color rgba8 1024, load/store, render pass object |  | 0.9 ns (N=4096) | 0.9 ns..1.0 ns | 1615 ns | -0.1 ns | 1191 ns |
| vkCmdBeginRendering+End | 4 color rgba8 1024, dontcare/store |  | 1.9 ns (N=4096) | 1.8 ns..2.1 ns | 1667 ns | 1.4 ns | 29.2 us |
| vkCmdBeginRendering+End | only depth d32 1024, clear/store |  | 15.4 us (N=4096) | 15.2 us..15.7 us | 8646 ns | 17.7 us | 29.3 us |
| vkCmdBeginRendering+End | 2 color rgba8 1024, clear/dontcare |  | 26.6 us (N=1024) | 24.2 us..45.1 us | 47.6 us | 22.8 us | 31.2 us |
| vkCmdBeginRendering+End | 4 color rgba8 1024, clear/dontcare |  | 69.0 us (N=1024) | 64.6 us..100.2 us | 93.0 us | 41.0 us | 35.5 us |
| vkCmdBeginRendering+End | 4 color rgba8 1024, load/store |  | 1.9 ns (N=4096) | 1.8 ns..2.1 ns | 1823 ns | 1.4 ns | 33.3 us |
| vkCmdBeginRenderPass+End | 4 color rgba8 1024, load/dontcare, render pass object |  | 0.6 ns (N=4096) | 0.6 ns..0.7 ns | 1562 ns | -0.0 ns | 1241 ns |
| vkCmdBeginRendering+End | 1 color rgba8 + depth, load/store, +draw(3, half the target) | trivial | 30.2 us (N=4096) | 29.9 us..30.5 us | 21.5 us | 33.6 us | 30.5 us |
| vkCmdBeginRendering+End | 4 color rgba8 1024, dontcare/dontcare |  | 2.0 ns (N=4096) | 1.9 ns..2.1 ns | 3958 ns | 0.1 ns | 33.3 us |
| vkCmdBeginRenderPass+End | 1 color rgba8 1024, dontcare/store, render pass object |  | 0.6 ns (N=4096) | 0.6 ns..0.7 ns | 1562 ns | -0.0 ns | 1154 ns |
| vkCmdBeginRenderPass+End | 4 color rgba8 1024, clear/store, render pass object |  | 68.3 us (N=1024) | 64.0 us..70.9 us | 259.8 us | 68.1 us | 11.2 us |
| vkCmdBeginRendering+End | 1 color rgba8 1024, clear/store |  | 16.9 us (N=4096) | 16.9 us..16.9 us | 61.0 us | 16.9 us | 30.4 us |
| vkCmdBeginRendering+End | 1 color rgba8 1024, load/dontcare |  | 2.0 ns (N=4096) | 1.9 ns..2.1 ns | 5938 ns | 0.0 ns | 27.6 us |
| vkCmdBeginRendering+End | 4 color rgba8 1024, clear/store |  | 69.0 us (N=1024) | 65.1 us..87.2 us | 83.3 us | 36.4 us | 33.5 us |
| vkCmdBeginRendering+End | 4 color rgba8 1024, load/dontcare |  | 2.0 ns (N=4096) | 1.8 ns..2.1 ns | 1562 ns | 1.8 ns | 33.2 us |
| vkCmdBeginRendering+End | 3 color rgba8 1024, load/dontcare |  | 2.0 ns (N=4096) | 1.9 ns..2.1 ns | 1562 ns | 1.7 ns | 32.1 us |
| vkCmdBeginRenderPass+End | 1 color rgba8 1024, dontcare/dontcare, render pass object |  | 0.6 ns (N=4096) | 0.6 ns..0.7 ns | 1562 ns | -0.1 ns | 1226 ns |
| vkCmdBeginRendering+End | 3 color rgba8 1024, dontcare/dontcare |  | 1.9 ns (N=4096) | 1.8 ns..2.1 ns | 1562 ns | 1.6 ns | 29.4 us |
| vkCmdBeginRendering+End | 3 color rgba8 1024, dontcare/store |  | 2.0 ns (N=4096) | 1.8 ns..2.1 ns | 1562 ns | 1.8 ns | 32.7 us |
| vkCmdBeginRendering+End | 1 color rgba8 1024, dontcare/dontcare |  | 2.0 ns (N=4096) | 1.9 ns..2.1 ns | 1667 ns | 1.5 ns | 27.7 us |
| vkCmdBeginRendering+End | only depth d32 1024, load/store |  | 2.0 ns (N=4096) | 1.9 ns..2.1 ns | 1562 ns | 1.6 ns | 27.2 us |
| vkCmdBeginRendering+End | 2 color rgba8 1024, load/dontcare |  | 1.9 ns (N=4096) | 1.8 ns..2.1 ns | 5938 ns | 1.0 ns | 28.3 us |
| vkCmdBeginRendering+End | 3 color rgba8 1024, clear/store |  | 47.0 us (N=1024) | 44.7 us..79.9 us | 69.1 us | 3956 ns | 31.6 us |
| vkCmdBeginRendering+End | 2 color rgba8 1024, clear/store |  | 25.9 us (N=1024) | 23.9 us..86.5 us | 87.9 us | 8852 ns | 34.3 us |
| vkCmdBeginRendering+End | 1 color rgba8 + depth d32 1024, load/store |  | 2.0 ns (N=4096) | 1.8 ns..2.1 ns | 5885 ns | 0.0 ns | 27.0 us |
| vkCmdBeginRenderPass+End | 1 color rgba8 1024, load/dontcare, render pass object |  | 0.6 ns (N=4096) | 0.6 ns..0.7 ns | 1589 ns | -0.0 ns | 1221 ns |
| vkCmdBeginRendering+End | 1 color rgba8 + depth d32 1024, clear/store |  | 21.8 us (N=4096) | 21.5 us..22.5 us | 105.1 us | 20.6 us | 30.3 us |
| vkCmdBeginRendering+End | 1 color rgba8 1024, clear/dontcare |  | 16.9 us (N=4096) | 16.9 us..16.9 us | 24.1 us | 19.3 us | 27.4 us |
| vkCmdBeginRenderPass+End | 4 color rgba8 1024, dontcare/store, render pass object |  | 0.7 ns (N=4096) | 0.6 ns..0.7 ns | 1562 ns | -0.1 ns | 1341 ns |
| vkCmdBeginRendering+End | 3 color rgba8 1024, clear/dontcare |  | 47.3 us (N=1024) | 44.2 us..54.8 us | 128.2 us | 3881 ns | 30.6 us |
| vkCmdBeginRendering+End | 1 color rgba8 1024, dontcare/store |  | 1.9 ns (N=4096) | 1.8 ns..2.1 ns | 1562 ns | 1.6 ns | 25.1 us |
| vkCmdBeginRendering+End | 2 color rgba8 1024, dontcare/dontcare |  | 1.9 ns (N=4096) | 1.8 ns..2.1 ns | 1562 ns | 1.7 ns | 27.8 us |
| vkCmdBeginRenderPass+End | 4 color rgba8 1024, dontcare/dontcare, render pass object |  | 0.6 ns (N=4096) | 0.6 ns..0.7 ns | 1562 ns | -0.0 ns | 1262 ns |
| vkCmdBeginRendering+End | 3 color rgba8 1024, load/store |  | 2.0 ns (N=4096) | 1.8 ns..2.1 ns | 3125 ns | 0.6 ns | 29.4 us |
| vkCmdBeginRenderPass+End | 4 color rgba8 1024, load/store, render pass object |  | 0.9 ns (N=4096) | 0.9 ns..1.0 ns | 1875 ns | -0.0 ns | 1315 ns |
| vkCmdBeginRendering+End | 1 color rgba8 1024, load/store |  | 1.9 ns (N=4096) | 1.8 ns..2.1 ns | 2292 ns | 1.6 ns | 25.3 us |
| vkCmdBeginRendering+End | 2 color rgba8 1024, dontcare/store |  | 1.9 ns (N=4096) | 1.8 ns..2.1 ns | 1875 ns | 1.5 ns | 28.2 us |
| vkCmdBeginRendering+End | 2 color rgba8 1024, load/store |  | 1.9 ns (N=4096) | 1.8 ns..2.1 ns | 2135 ns | 1.4 ns | 28.5 us |
| vkCmdBeginRendering+End | 1 color rgba8 + depth, clear/store, +draw(3, half the target) | trivial | 20.0 us (N=1024) | 18.5 us..52.5 us | 162.4 us | 8599 ns | 32.1 us |
| vkCmdBeginRenderPass+End | 1 color rgba8 1024, clear/dontcare, render pass object |  | 5660 ns (N=4096) | 4202 ns..11.0 us | 25.4 us | 5380 ns | 3507 ns |
| vkCmdBeginRendering+End | 1 color rgba8 + depth, dontcare/store, +draw(3, half the target) | trivial | 30.2 us (N=4096) | 29.9 us..30.7 us | 35.6 us | 34.1 us | 28.1 us |

## Other draws and dispatches

| command | variant | pipeline | GPU/cmd (N max) | p5..p95 | GPU at N=1 | slope | CPU record |
|---|---|---|---|---|---|---|---|
| vkCmdDrawIndexedIndirect | drawCount 16, 3 vertices each, 1px | trivial, blend off, depth off | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 817 ns |
| vkCmdDrawIndirect | drawCount 64, 3 vertices each, half the target | trivial, blend off, depth off | 0.0 ns (N=256) | -0.2 ns..0.1 ns | 0.0 ns | 0.0 ns | 893 ns |
| vkCmdDrawIndirect | drawCount 4, 3 vertices each, 1px | trivial, blend off, depth off | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 791 ns |
| vkCmdDrawIndexedIndirect | drawCount 4, 3 vertices each, 1px | trivial, blend off, depth off | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 818 ns |
| vkCmdDrawIndirect | drawCount 1, 3 vertices each, 1px | trivial, blend off, depth off | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 612 ns |
| vkCmdDispatchIndirect | 64 groups of 64 | trivial | 997 ns (N=4096) | 996 ns..1077 ns | 1302 ns | 995 ns | 508 ns |
| vkCmdDrawIndexedIndirect | drawCount 64, 3 vertices each, half the target | trivial, blend off, depth off | 0.0 ns (N=256) | -0.1 ns..0.1 ns | 0.0 ns | 0.0 ns | 901 ns |
| vkCmdDrawIndexed | 3 vertices, 1px | trivial, blend off, depth off | 0.0 ns (N=4096) | 0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 630 ns |
| vkCmdDrawIndirect | drawCount 16, 3 vertices each, 1px | trivial, blend off, depth off | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 803 ns |
| vkCmdDrawIndexed | 98304 vertices, half the target | trivial, blend off, depth off | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 654 ns |
| vkCmdDrawIndirect | drawCount 1, 3 vertices each, half the target | trivial, blend off, depth off | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 804 ns |
| vkCmdDrawIndexedIndirect | drawCount 1, 3 vertices each, half the target | trivial, blend off, depth off | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 801 ns |
| vkCmdDrawIndexedIndirect | drawCount 4, 3 vertices each, half the target | trivial, blend off, depth off | 0.0 ns (N=4096) | 0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 817 ns |
| vkCmdDrawIndexedIndirect | drawCount 64, 3 vertices each, 1px | trivial, blend off, depth off | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 816 ns |
| vkCmdDrawIndexedIndirect | drawCount 16, 3 vertices each, half the target | trivial, blend off, depth off | 0.0 ns (N=1024) | -0.1 ns..0.0 ns | 0.0 ns | 0.0 ns | 850 ns |
| vkCmdDrawIndirect | drawCount 64, 3 vertices each, 1px | trivial, blend off, depth off | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 813 ns |
| vkCmdDrawIndirect | drawCount 4, 3 vertices each, half the target | trivial, blend off, depth off | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 802 ns |
| vkCmdDrawIndexedIndirect | drawCount 1, 3 vertices each, 1px | trivial, blend off, depth off | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 585 ns |
| vkCmdDrawIndirect | drawCount 16, 3 vertices each, half the target | trivial, blend off, depth off | 0.0 ns (N=1024) | -0.0 ns..0.1 ns | 0.0 ns | 0.0 ns | 839 ns |

## Compound: a draw with the pipeline it runs (GPU ns per draw, at the largest N)

| pipeline | 3 vertices, 1px (vertex-bound) | 3 vertices, half the 1024x1024 target | 3072 vertices, 1px (vertex-bound) | 3072 vertices, half the 1024x1024 target | 98304 vertices, 1px (vertex-bound) | 98304 vertices, half the 1024x1024 target | 1048575 vertices, 1px (vertex-bound) | 1048575 vertices, half the 1024x1024 target |
|---|---|---|---|---|---|---|---|---|
| trivial, blend off, depth off | 0.0 ns | 0.0 ns | 0.0 ns | 0.0 ns | 0.0 ns | 0.0 ns | 0.0 ns | 0.0 ns |
| trivial, blend off, depth on | 0.0 ns | 0.0 ns | 0.0 ns | 0.0 ns | 0.0 ns | 0.0 ns | 0.0 ns | 0.0 ns |
| trivial, blend on, depth off | 0.0 ns | 0.0 ns | 0.0 ns | 0.0 ns | 0.0 ns | 0.0 ns | 0.0 ns | 0.0 ns |
| trivial, blend on, depth on | 0.0 ns | 0.0 ns | 0.0 ns | 0.0 ns | 0.0 ns | 0.0 ns | 0.0 ns | 0.0 ns |
| medium, blend off, depth off | 0.0 ns | 0.0 ns | 0.0 ns | 0.0 ns | 0.0 ns | 0.0 ns | 0.0 ns | 0.0 ns |
| medium, blend off, depth on | 0.0 ns | 0.0 ns | 0.0 ns | 0.0 ns | 0.0 ns | 0.0 ns | 0.0 ns | 0.0 ns |
| medium, blend on, depth off | 0.0 ns | 0.0 ns | 0.0 ns | 0.0 ns | 0.0 ns | 0.0 ns | 0.0 ns | 0.0 ns |
| medium, blend on, depth on | 0.0 ns | 0.0 ns | 0.0 ns | 0.0 ns | 0.0 ns | 0.0 ns | 0.0 ns | 0.0 ns |
| heavy, blend off, depth off | 0.0 ns | 0.0 ns | 0.0 ns | 0.0 ns | 0.0 ns | 0.0 ns | 0.0 ns | 0.0 ns |
| heavy, blend off, depth on | 0.0 ns | 0.0 ns | 0.0 ns | 0.0 ns | 0.0 ns | 0.0 ns | 0.0 ns | 0.0 ns |
| heavy, blend on, depth off | 0.0 ns | 0.0 ns | 0.0 ns | 0.0 ns | 0.0 ns | 0.0 ns | 0.0 ns | 0.0 ns |
| heavy, blend on, depth on | 0.0 ns | 0.0 ns | 0.0 ns | 0.0 ns | 0.0 ns | 0.0 ns | 0.0 ns | 0.0 ns |
| **median** | 0.0 ns | 0.0 ns | 0.0 ns | 0.0 ns | 0.0 ns | 0.0 ns | 0.0 ns | 0.0 ns |

Median over every draw case: 0.0 ns.

## Compound: a dispatch with its pipeline (GPU ns per dispatch)

| pipeline | 1 groups of 64 | 64 groups of 64 | 1024 groups of 64 | 16384 groups of 64 |
|---|---|---|---|---|
| trivial | 795 ns | 2627 ns | 12.0 us | 192.7 us |
| medium | 419 ns | 4174 ns | 12.0 us | 190.9 us |
| heavy | 968 ns | 6658 ns | 99.5 us | 1.53 ms |
| **median** | 795 ns | 4174 ns | 12.0 us | 192.7 us |

Median over every dispatch case: 9339 ns.

## Pairs, merges and reorders

| command | variant | pipeline | GPU/cmd (N max) | p5..p95 | GPU at N=1 | slope | CPU record |
|---|---|---|---|---|---|---|---|
| reorder copies | copy A 4MiB; copy B 4MiB; barrier |  | 290.5 us (N=1024) | 259.6 us..299.8 us | 282.3 us | 300.2 us | 15.0 us |
| pair dispatch+barrier | dispatch 64 groups of 64; barrier compute->compute | medium | 4761 ns (N=4096) | 4263 ns..5129 ns | 2448 ns | 4248 ns | 593 ns |
| pair dispatch+barrier | dispatch 1 groups of 64; barrier compute->compute | medium | 1158 ns (N=4096) | 1158 ns..1306 ns | 1302 ns | 1157 ns | 588 ns |
| pair barrier+barrier | copy 256KiB; one barrier with both (merged) |  | 9728 ns (N=4096) | 8368 ns..10.6 us | 9792 ns | 9221 ns | 3339 ns |
| pair barrier+copy | copy 4KiB; barrier transfer->transfer |  | 9926 ns (N=4096) | 9520 ns..10.0 us | 3750 ns | 9910 ns | 3724 ns |
| pair barrier+barrier | copy 256KiB; barrier t->t; barrier color->fragment (two calls) |  | 9690 ns (N=4096) | 8541 ns..10.3 us | 15.6 us | 6477 ns | 3279 ns |
| pair barrier+copy | copy 256KiB; barrier transfer->transfer |  | 9679 ns (N=4096) | 8431 ns..10.4 us | 33.1 us | 4816 ns | 3477 ns |
| pair copy+copy | copy 4MiB; copy 4MiB (two calls, disjoint) |  | 277.4 us (N=256) | 274.1 us..290.9 us | 397.2 us | 276.2 us | 9765 ns |
| reorder copies | copy A 64B; copy B 64B; barrier |  | 4450 ns (N=4096) | 4444 ns..4623 ns | 4531 ns | 4556 ns | 6528 ns |
| pair clear+draw | pass(load op clear), no draw | trivial | 17.2 us (N=4096) | 17.2 us..17.2 us | 25.8 us | 17.1 us | 32.4 us |
| reorder copies | copy A 256KiB; copy B 256KiB; barrier |  | 18.6 us (N=4096) | 17.5 us..20.5 us | 44.8 us | 17.5 us | 5562 ns |
| reorder copies | copy A 4KiB; barrier; copy B 4KiB; barrier |  | 5308 ns (N=4096) | 5259 ns..6009 ns | 14.4 us | 235 ns | 6063 ns |
| pair dispatch+barrier | dispatch 16 groups of 64; barrier compute->compute | medium | 2684 ns (N=4096) | 2423 ns..2960 ns | 1719 ns | 2948 ns | 596 ns |
| pair barrier+barrier | copy 64B; barrier t->t; barrier color->fragment (two calls) |  | 3536 ns (N=4096) | 2529 ns..5132 ns | 2031 ns | 4026 ns | 3811 ns |
| reorder copies | copy A 4MiB; barrier; copy B 4MiB; barrier |  | 288.4 us (N=1024) | 261.3 us..301.0 us | 561.0 us | 296.7 us | 11.4 us |
| pair copy+copy | copy 4MiB; copy 4MiB (one call, two regions) |  | 281.8 us (N=256) | 277.7 us..296.7 us | 733.5 us | 283.2 us | 9704 ns |
| pair copy+copy | copy 64B; copy 64B (one call, two regions) |  | 6407 ns (N=4096) | 3276 ns..8561 ns | 3698 ns | 7296 ns | 5143 ns |
| pair barrier+barrier | copy 4KiB; one barrier with both (merged) |  | 4665 ns (N=4096) | 3263 ns..6365 ns | 2708 ns | 5366 ns | 4208 ns |
| pair copy+copy | copy 256KiB; copy 256KiB (one call, two regions) |  | 17.5 us (N=4096) | 16.4 us..18.9 us | 19.3 us | 15.1 us | 5489 ns |
| pair barrier+barrier | copy 64B; one barrier with both (merged) |  | 4190 ns (N=4096) | 2812 ns..5427 ns | 2031 ns | 4843 ns | 3805 ns |
| pair copy+copy | copy 4KiB; copy 4KiB (two calls, disjoint) |  | 6339 ns (N=4096) | 4748 ns..11.5 us | 5104 ns | 6529 ns | 6349 ns |
| pair barrier+barrier | idle: one barrier with both (merged) |  | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 186 ns |
| pair barrier+copy | copy 4MiB; barrier transfer->transfer |  | 136.9 us (N=1024) | 132.0 us..141.6 us | 187.1 us | 137.2 us | 5075 ns |
| pair clear+draw | pass(load op clear) + draw | trivial | 19.3 us (N=1024) | 17.9 us..47.3 us | 39.7 us | 16.9 us | 31.1 us |
| pair clear+draw | clear-image + barriers + pass(load) + draw | trivial | 41.7 us (N=1024) | 38.5 us..77.2 us | 41.5 us | 31.0 us | 29.0 us |
| pair clear+draw | pass(dontcare) + draw | trivial | 30.2 us (N=4096) | 29.8 us..30.5 us | 21.5 us | 33.6 us | 28.3 us |
| pair clear+draw | pass(load) + draw | trivial | 30.2 us (N=4096) | 29.9 us..30.6 us | 41.2 us | 33.6 us | 31.4 us |
| pair barrier+barrier | copy 4MiB; barrier t->t; barrier color->fragment (two calls) |  | 128.5 us (N=1024) | 123.8 us..138.4 us | 125.5 us | 127.6 us | 5173 ns |
| pair copy+copy | copy 64B; copy 64B (two calls, disjoint) |  | 4007 ns (N=4096) | 3275 ns..5310 ns | 3854 ns | 1827 ns | 6183 ns |
| pair dispatch+barrier | dispatch 1024 groups of 64; barrier compute->compute | medium | 16.6 us (N=4096) | 16.6 us..17.4 us | 3099 ns | 16.6 us | 606 ns |
| pair clear+draw | pass(load) + vkCmdClearAttachments + draw | trivial | 37.5 us (N=1024) | 35.3 us..48.5 us | 40.5 us | 23.3 us | 30.3 us |
| reorder copies | copy A 4KiB; copy B 4KiB; barrier |  | 7225 ns (N=4096) | 5161 ns..12.0 us | 5469 ns | 7415 ns | 5197 ns |
| pair barrier+barrier | idle: barrier t->t; barrier color->fragment (two calls) |  | 0.0 ns (N=4096) | -0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 159 ns |
| pair barrier+copy | copy 64B; barrier transfer->transfer |  | 2539 ns (N=4096) | 1880 ns..3664 ns | 2031 ns | 2789 ns | 3432 ns |
| reorder copies | copy A 256KiB; barrier; copy B 256KiB; barrier |  | 18.6 us (N=4096) | 17.5 us..20.5 us | 29.7 us | 15.3 us | 5269 ns |
| pair barrier+barrier | copy 4MiB; one barrier with both (merged) |  | 135.4 us (N=1024) | 131.3 us..141.3 us | 184.9 us | 134.7 us | 5199 ns |
| reorder copies | copy A 64B; barrier; copy B 64B; barrier |  | 4644 ns (N=4096) | 4336 ns..6488 ns | 4635 ns | 2901 ns | 6115 ns |
| pair barrier+barrier | copy 4KiB; barrier t->t; barrier color->fragment (two calls) |  | 4989 ns (N=4096) | 3288 ns..6849 ns | 2708 ns | 5796 ns | 3198 ns |
| pair copy+copy | copy 256KiB; copy 256KiB (two calls, disjoint) |  | 18.1 us (N=4096) | 16.5 us..19.4 us | 33.9 us | 8773 ns | 5528 ns |
| pair copy+copy | copy 4KiB; copy 4KiB (one call, two regions) |  | 4810 ns (N=4096) | 4699 ns..5159 ns | 5521 ns | 467 ns | 6181 ns |

## CPU time (no GPU timestamps)

| call | variant | n | median | p5..p95 |
|---|---|---|---|---|
| vkQueueSubmit | 1 command buffers empty | 1 | 37.7 us | 31.2 us..45.9 us |
| vkQueueSubmit | 2 command buffers empty | 2 | 33.5 us | 22.3 us..47.1 us |
| vkQueueSubmit | 4 command buffers empty | 4 | 39.0 us | 29.1 us..49.7 us |
| vkQueueSubmit | 8 command buffers empty | 8 | 40.9 us | 31.7 us..54.4 us |
| vkQueueSubmit | 16 command buffers empty | 16 | 47.0 us | 17.6 us..60.9 us |
| vkQueueSubmit | 32 command buffers empty | 32 | 65.9 us | 38.5 us..89.6 us |
| vkQueueSubmit | 64 command buffers empty | 64 | 102.1 us | 47.0 us..129.3 us |
| vkQueueSubmit | 1 command buffers fill64 | 1 | 39.5 us | 10.2 us..53.7 us |
| vkQueueSubmit | 2 command buffers fill64 | 2 | 41.0 us | 16.9 us..62.5 us |
| vkQueueSubmit | 4 command buffers fill64 | 4 | 42.4 us | 11.9 us..64.1 us |
| vkQueueSubmit | 8 command buffers fill64 | 8 | 51.8 us | 27.2 us..73.8 us |
| vkQueueSubmit | 16 command buffers fill64 | 16 | 64.5 us | 20.8 us..89.1 us |
| vkQueueSubmit | 32 command buffers fill64 | 32 | 83.2 us | 35.4 us..116.7 us |
| vkQueueSubmit | 64 command buffers fill64 | 64 | 125.3 us | 64.6 us..167.4 us |
| vkQueueSubmit2 | 1 command buffers empty | 1 | 45.4 us | 30.7 us..57.2 us |
| vkQueueSubmit2 | 2 command buffers empty | 2 | 19.6 us | 9723 ns..46.9 us |
| vkQueueSubmit2 | 4 command buffers empty | 4 | 42.1 us | 26.3 us..54.3 us |
| vkQueueSubmit2 | 8 command buffers empty | 8 | 37.8 us | 13.8 us..68.6 us |
| vkQueueSubmit2 | 16 command buffers empty | 16 | 51.6 us | 18.6 us..70.9 us |
| vkQueueSubmit2 | 32 command buffers empty | 32 | 71.0 us | 26.7 us..92.4 us |
| vkQueueSubmit2 | 64 command buffers empty | 64 | 110.9 us | 50.7 us..135.0 us |
| vkQueueSubmit2 | 1 command buffers fill64 | 1 | 23.2 us | 10.7 us..43.2 us |
| vkQueueSubmit2 | 2 command buffers fill64 | 2 | 42.4 us | 20.8 us..56.6 us |
| vkQueueSubmit2 | 4 command buffers fill64 | 4 | 44.5 us | 13.5 us..60.8 us |
| vkQueueSubmit2 | 8 command buffers fill64 | 8 | 54.3 us | 26.1 us..70.0 us |
| vkQueueSubmit2 | 16 command buffers fill64 | 16 | 59.5 us | 23.7 us..73.9 us |
| vkQueueSubmit2 | 32 command buffers fill64 | 32 | 81.4 us | 33.7 us..106.5 us |
| vkQueueSubmit2 | 64 command buffers fill64 | 64 | 124.3 us | 65.1 us..159.0 us |
| vkQueueSubmit2 | 1 command buffer empty, timeline signal | 1 | 31.3 us | 12.2 us..45.8 us |
| vkWaitForFences | signaled fence | 1 | 15 ns | 15 ns..15 ns |
| vkGetFenceStatus | signaled fence | 1 | 8.4 ns | 8.3 ns..8.5 ns |
| vkResetFences | unsignaled fence | 1 | 11 ns | 10 ns..11 ns |
| vkGetSemaphoreCounterValue | timeline | 1 | 587 ns | 513 ns..882 ns |
| vkWaitSemaphores | value reached | 1 | 1464 ns | 1227 ns..2070 ns |
| vkSignalSemaphore | host signal | 1 | 380 ns | 375 ns..403 ns |
| vkWaitForFences | submit+wait round trip | 1 | 346.0 us | 185.6 us..473.4 us |
| vkWaitSemaphores | submit+wait round trip | 1 | 290.0 us | 193.2 us..385.5 us |
| vkQueueWaitIdle | submit+wait round trip | 1 | 279.5 us | 221.7 us..332.8 us |
