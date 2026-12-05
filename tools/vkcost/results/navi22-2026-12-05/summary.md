
## Sync

| command | variant | pipeline | GPU/cmd (N max) | p5..p95 | GPU at N=1 | slope | CPU record |
|---|---|---|---|---|---|---|---|
| vkCmdPipelineBarrier2 | memory transfer->fragment, sync2 |  | 0.4 ns (N=4096) | 0.4 ns..0.5 ns | 1360 ns | 0.0 ns | 25 ns |
| vkCmdPipelineBarrier | memory transfer->fragment, sync1 |  | 1.0 ns (N=4096) | 1.0 ns..1.0 ns | 3160 ns | 0.0 ns | 29 ns |
| vkCmdPipelineBarrier | image 1024 d32 depth-attachment<->shader-read, sync1 |  | 0.3 ns (N=4096) | 0.2 ns..0.3 ns | 1040 ns | 0.0 ns | 41 ns |
| vkCmdPipelineBarrier | image 4096 rgba8 transfer-dst<->transfer-src, sync1 |  | 0.6 ns (N=4096) | 0.6 ns..0.6 ns | 2280 ns | 0.0 ns | 38 ns |
| vkCmdSetEvent/vkCmdWaitEvents | set+wait+reset, transfer->transfer, sync1 |  | 2315 ns (N=4096) | 2295 ns..2335 ns | 3320 ns | 2315 ns | 96 ns |
| vkCmdPipelineBarrier | image 4096 rgba8 transfer-dst<->general, sync1 |  | 0.2 ns (N=4096) | 0.2 ns..0.2 ns | 600 ns | 0.0 ns | 40 ns |
| vkCmdPipelineBarrier | image 1024 rgba8 undefined->color-attachment (discard), sync1 |  | 1002 ns (N=4096) | 1002 ns..1004 ns | 2940 ns | 932 ns | 267 ns |
| vkCmdPipelineBarrier2 | 8 buffer barriers 256B transfer->transfer in one call, sync2 |  | 0.9 ns (N=4096) | 0.9 ns..0.9 ns | 3560 ns | 0.0 ns | 71 ns |
| vkCmdPipelineBarrier | buffer 256B transfer->transfer, sync1 |  | 0.9 ns (N=4096) | 0.9 ns..0.9 ns | 2220 ns | 0.0 ns | 29 ns |
| vkCmdPipelineBarrier2 | image 1024 rgba8 color-attachment<->shader-read, sync2 |  | 0.3 ns (N=4096) | 0.3 ns..0.3 ns | 1080 ns | 0.0 ns | 43 ns |
| vkCmdSetEvent2/vkCmdWaitEvents2 | reset, transfer->transfer, sync2 |  | 565 ns (N=4096) | 565 ns..568 ns | 480 ns | 564 ns | 12 ns |
| vkCmdSetEvent2/vkCmdWaitEvents2 | set+wait+reset, transfer->transfer, sync2 |  | 2310 ns (N=4096) | 2291 ns..2336 ns | 3580 ns | 2310 ns | 62 ns |
| vkCmdSetEvent2/vkCmdWaitEvents2 | set, transfer->transfer, sync2 |  | 565 ns (N=4096) | 565 ns..568 ns | 480 ns | 565 ns | 14 ns |
| vkCmdPipelineBarrier2 | image 1024 d32 depth-attachment<->shader-read, sync2 |  | 0.2 ns (N=4096) | 0.2 ns..0.3 ns | 1040 ns | 0.0 ns | 37 ns |
| vkCmdPipelineBarrier2 | image 4096 rgba8 transfer-dst<->general, sync2 |  | 0.1 ns (N=4096) | 0.1 ns..0.1 ns | 520 ns | 0.0 ns | 34 ns |
| vkCmdPipelineBarrier2 | 2 buffer barriers 256B transfer->transfer in one call, sync2 |  | 0.3 ns (N=4096) | 0.3 ns..0.4 ns | 1200 ns | 0.0 ns | 32 ns |
| vkCmdSetEvent/vkCmdWaitEvents | set+wait, transfer->transfer, sync1 |  | 1949 ns (N=4096) | 1949 ns..1957 ns | 4880 ns | 1949 ns | 85 ns |
| vkCmdPipelineBarrier2 | 16 buffer barriers 256B transfer->transfer in one call, sync2 |  | 0.3 ns (N=4096) | 0.3 ns..0.6 ns | 1040 ns | 0.1 ns | 130 ns |
| vkCmdPipelineBarrier | buffer 64MiB transfer->compute, sync1 |  | 0.5 ns (N=4096) | 0.4 ns..0.5 ns | 1400 ns | 0.0 ns | 29 ns |
| vkCmdPipelineBarrier2 | 1 image barriers 1024 rgba8 color-attachment<->shader-read in one call, sync2 |  | 0.3 ns (N=4096) | 0.2 ns..0.3 ns | 1040 ns | 0.1 ns | 43 ns |
| vkCmdSetEvent2/vkCmdWaitEvents2 | set+wait, transfer->transfer, sync2 |  | 1949 ns (N=4096) | 1949 ns..1957 ns | 5080 ns | 1949 ns | 51 ns |
| vkCmdPipelineBarrier | memory all->all, sync1 |  | 0.3 ns (N=4096) | 0.3 ns..0.4 ns | 1160 ns | 0.0 ns | 40 ns |
| vkCmdPipelineBarrier | execution only all->all, sync1 |  | 0.0 ns (N=4096) | 0.0 ns..0.0 ns | 80 ns | 0.0 ns | 28 ns |
| vkCmdPipelineBarrier2 | image 1024 rgba8 undefined->color-attachment (discard), sync2 |  | 980 ns (N=4096) | 979 ns..981 ns | 2120 ns | 975 ns | 250 ns |
| vkCmdPipelineBarrier2 | 2 image barriers 1024 rgba8 color-attachment<->shader-read in one call, sync2 |  | 0.3 ns (N=4096) | 0.3 ns..0.3 ns | 1040 ns | 0.0 ns | 69 ns |
| vkCmdPipelineBarrier2 | image 4096 rgba8 transfer-dst<->transfer-src, sync2 |  | 0.1 ns (N=4096) | 0.1 ns..0.1 ns | 520 ns | 0.0 ns | 34 ns |
| vkCmdPipelineBarrier2 | buffer 64MiB transfer->transfer, sync2 |  | 0.3 ns (N=4096) | 0.3 ns..0.3 ns | 1120 ns | 0.0 ns | 25 ns |
| vkCmdPipelineBarrier | memory color-attachment->fragment, sync1 |  | 0.3 ns (N=4096) | 0.3 ns..0.3 ns | 1040 ns | 0.0 ns | 28 ns |
| vkCmdPipelineBarrier | memory compute->compute (same stage), sync1 |  | -0.1 ns (N=4096) | -0.1 ns..-0.0 ns | -200 ns | - | 28 ns |
| vkCmdPipelineBarrier2 | 4 buffer barriers 256B transfer->transfer in one call, sync2 |  | 0.9 ns (N=4096) | 0.7 ns..0.9 ns | 1900 ns | 0.1 ns | 45 ns |
| vkCmdPipelineBarrier2 | memory compute->indirect+vertex-input, sync2 |  | -0.1 ns (N=4096) | -0.1 ns..-0.1 ns | -280 ns | - | 24 ns |
| vkCmdPipelineBarrier2 | memory color-attachment->fragment, sync2 |  | 0.3 ns (N=4096) | 0.3 ns..0.3 ns | 1160 ns | 0.0 ns | 24 ns |
| vkCmdPipelineBarrier2 | 1 buffer barriers 256B transfer->transfer in one call, sync2 |  | 0.3 ns (N=4096) | 0.3 ns..0.3 ns | 1040 ns | 0.0 ns | 25 ns |
| vkCmdPipelineBarrier | buffer 64MiB transfer->transfer, sync1 |  | 0.2 ns (N=4096) | 0.2 ns..0.3 ns | 980 ns | 0.0 ns | 29 ns |
| vkCmdPipelineBarrier2 | memory transfer->transfer (same stage), sync2 |  | 0.3 ns (N=4096) | 0.3 ns..0.3 ns | 1040 ns | 0.0 ns | 25 ns |
| vkCmdPipelineBarrier2 | execution only all->all, sync2 |  | 0.0 ns (N=4096) | 0.0 ns..0.0 ns | 40 ns | 0.0 ns | 25 ns |
| vkCmdSetEvent/vkCmdWaitEvents | reset, transfer->transfer, sync1 |  | 565 ns (N=4096) | 565 ns..572 ns | 480 ns | 565 ns | 12 ns |
| vkCmdPipelineBarrier2 | buffer 256B transfer->transfer, sync2 |  | 0.2 ns (N=4096) | 0.2 ns..0.3 ns | 1000 ns | 0.0 ns | 25 ns |
| vkCmdPipelineBarrier2 | memory compute->compute (same stage), sync2 |  | -0.1 ns (N=4096) | -0.1 ns..-0.1 ns | -240 ns | - | 24 ns |
| vkCmdSetEvent/vkCmdWaitEvents | set, transfer->transfer, sync1 |  | 565 ns (N=4096) | 565 ns..568 ns | 480 ns | 565 ns | 15 ns |
| vkCmdPipelineBarrier | memory transfer->transfer (same stage), sync1 |  | 0.3 ns (N=4096) | 0.3 ns..0.3 ns | 1040 ns | 0.0 ns | 29 ns |
| vkCmdPipelineBarrier2 | buffer 64MiB transfer->compute, sync2 |  | 1.0 ns (N=4096) | 1.0 ns..1.0 ns | 3160 ns | 0.0 ns | 25 ns |
| vkCmdPipelineBarrier | image 1024 rgba8 color-attachment<->shader-read, sync1 |  | 0.4 ns (N=4096) | 0.3 ns..0.5 ns | 1160 ns | 0.1 ns | 47 ns |
| vkCmdPipelineBarrier2 | 4 image barriers 1024 rgba8 color-attachment<->shader-read in one call, sync2 |  | 0.3 ns (N=4096) | 0.3 ns..0.4 ns | 1040 ns | 0.1 ns | 121 ns |
| vkCmdPipelineBarrier2 | memory all->all, sync2 |  | 0.3 ns (N=4096) | 0.3 ns..0.3 ns | 1160 ns | 0.0 ns | 35 ns |
| vkCmdPipelineBarrier | memory compute->indirect+vertex-input, sync1 |  | -0.0 ns (N=4096) | -0.1 ns..-0.0 ns | -160 ns | - | 28 ns |

## Copies

| command | variant | pipeline | GPU/cmd (N max) | p5..p95 | GPU at N=1 | slope | CPU record |
|---|---|---|---|---|---|---|---|
| vkCmdCopyBufferToImage | buffer->image rgba8 4096x4096 (64MiB), src host-visible |  | 2.50 ms (N=64) | 2.50 ms..2.53 ms | 2.51 ms | 2.50 ms | 1655 ns |
| vkCmdCopyBufferToImage | buffer->image rgba8 4x4 (64B), src host-visible |  | 728 ns (N=4096) | 727 ns..729 ns | 2520 ns | 727 ns | 1219 ns |
| vkCmdCopyBufferToImage | buffer->image rgba8 256x256 (256KiB), src host-visible |  | 2174 ns (N=4096) | 2156 ns..2183 ns | 12.1 us | 2188 ns | 1225 ns |
| vkCmdCopyBufferToImage | buffer->image rgba8 16x16 (1KiB), src host-visible |  | 739 ns (N=4096) | 738 ns..746 ns | 4880 ns | 738 ns | 1218 ns |
| vkCmdCopyBuffer | buffer->buffer 256KiB, src host-visible |  | 3221 ns (N=4096) | 3221 ns..3221 ns | -40 ns | 3226 ns | 22 ns |
| vkCmdCopyBuffer | buffer->buffer 1KiB, src device-local |  | 67 ns (N=4096) | 67 ns..68 ns | -40 ns | 68 ns | 22 ns |
| vkCmdCopyBufferToImage | buffer->image rgba8 64x64 (16KiB), src host-visible |  | 755 ns (N=4096) | 754 ns..756 ns | 2480 ns | 754 ns | 1218 ns |
| vkCmdCopyBufferToImage | buffer->image rgba8 1024x1024 (4MiB), src host-visible |  | 157.0 us (N=1024) | 156.5 us..160.2 us | 168.0 us | 156.6 us | 1193 ns |
| vkCmdCopyBufferToImage | buffer->image rgba8 1024x1024 (4MiB), src device-local |  | 8297 ns (N=4096) | 8281 ns..8315 ns | 16.4 us | 8276 ns | 1243 ns |
| vkCmdCopyBufferToImage | buffer->image rgba8 4x4 (64B), src device-local |  | 727 ns (N=4096) | 726 ns..735 ns | 1200 ns | 726 ns | 1221 ns |
| vkCmdCopyBuffer | buffer->buffer 64MiB, src device-local |  | 409.7 us (N=256) | 409.5 us..409.9 us | 405.9 us | 409.7 us | 227 ns |
| vkCmdCopyBuffer | buffer->buffer 64MiB, src host-visible |  | 2.30 ms (N=64) | 2.30 ms..2.32 ms | -40 ns | 2.33 ms | 37 ns |
| vkCmdCopyBufferToImage | buffer->image rgba8 4096x4096 (64MiB), src device-local |  | 400.0 us (N=256) | 399.7 us..400.3 us | 403.7 us | 399.8 us | 1283 ns |
| vkCmdCopyBuffer | buffer->buffer 1KiB, src host-visible |  | 84 ns (N=4096) | 82 ns..84 ns | -40 ns | 84 ns | 22 ns |
| vkCmdCopyBuffer | buffer->buffer 16KiB, src device-local |  | 109 ns (N=4096) | 51 ns..109 ns | 280 ns | 110 ns | 203 ns |
| vkCmdCopyBufferToImage | buffer->image rgba8 256x256 (256KiB), src device-local |  | 2170 ns (N=4096) | 2153 ns..2179 ns | 2140 ns | 2340 ns | 1223 ns |
| vkCmdCopyBufferToImage | buffer->image rgba8 64x64 (16KiB), src device-local |  | 754 ns (N=4096) | 754 ns..762 ns | 1360 ns | 754 ns | 1218 ns |
| vkCmdCopyBufferToImage | buffer->image rgba8 16x16 (1KiB), src device-local |  | 738 ns (N=4096) | 737 ns..746 ns | 1560 ns | 737 ns | 1218 ns |
| vkCmdCopyBuffer | buffer->buffer 4MiB, src host-visible |  | 145.4 us (N=1024) | 145.3 us..146.6 us | -40 ns | 145.8 us | 23 ns |
| vkCmdCopyBuffer | buffer->buffer 64B, src host-visible |  | 68 ns (N=4096) | 66 ns..69 ns | -40 ns | 69 ns | 22 ns |
| vkCmdCopyBuffer | buffer->buffer 4MiB, src device-local |  | 8542 ns (N=4096) | 8527 ns..8555 ns | 12.1 us | 8527 ns | 204 ns |
| vkCmdCopyBuffer | buffer->buffer 256KiB, src device-local |  | 395 ns (N=4096) | 354 ns..529 ns | 1400 ns | 291 ns | 203 ns |
| vkCmdCopyBuffer | buffer->buffer 16KiB, src host-visible |  | 254 ns (N=4096) | 254 ns..292 ns | -40 ns | 254 ns | 22 ns |
| vkCmdCopyBuffer | buffer->buffer 64B, src device-local |  | 56 ns (N=4096) | 56 ns..57 ns | -40 ns | 56 ns | 23 ns |

## Clears and blits

| command | variant | pipeline | GPU/cmd (N max) | p5..p95 | GPU at N=1 | slope | CPU record |
|---|---|---|---|---|---|---|---|
| vkCmdClearAttachments | color rgba8, full 1024x1024, in pass |  | 3106 ns (N=4096) | 3097 ns..3110 ns | 4960 ns | 3076 ns | 772 ns |
| vkCmdClearColorImage | color rgba8 256x256 |  | 2081 ns (N=4096) | 2067 ns..2085 ns | 2920 ns | 2089 ns | 1191 ns |
| vkCmdBlitImage | rgba16f 1024->512 (scaled), linear |  | 7572 ns (N=4096) | 7555 ns..7598 ns | 11.6 us | 7544 ns | 1278 ns |
| vkCmdBlitImage | rgba8 1024->512 (scaled), nearest |  | 3701 ns (N=4096) | 3682 ns..3727 ns | 7980 ns | 3656 ns | 1297 ns |
| vkCmdClearAttachments | depth d32, full 1024x1024, in pass |  | 1744 ns (N=4096) | 1735 ns..1751 ns | 4840 ns | 1725 ns | 468 ns |
| vkCmdClearColorImage | color rgba8 4096x4096 |  | 105.6 us (N=1024) | 105.6 us..105.7 us | 113.7 us | 105.5 us | 1155 ns |
| vkCmdBlitImage | rgba32f 1024->1024 (unscaled), linear |  | 32.5 us (N=4096) | 32.5 us..32.5 us | 35.9 us | 32.5 us | 1277 ns |
| vkCmdClearColorImage | color rgba32f 1024x1024 |  | 26.1 us (N=4096) | 26.1 us..26.1 us | 39.3 us | 26.1 us | 1201 ns |
| vkCmdClearColorImage | color rgba16f 1024x1024 |  | 13.1 us (N=4096) | 13.1 us..13.1 us | 17.6 us | 13.1 us | 1201 ns |
| vkCmdClearColorImage | color rgba8 1024x1024 |  | 6674 ns (N=4096) | 6654 ns..6684 ns | 8380 ns | 6645 ns | 1207 ns |
| vkCmdBlitImage | rgba32f 1024->512 (scaled), linear |  | 15.9 us (N=4096) | 15.9 us..15.9 us | 17.8 us | 15.9 us | 1280 ns |
| vkCmdBlitImage | rgba16f 1024->1024 (unscaled), linear |  | 15.9 us (N=4096) | 15.9 us..16.0 us | 22.7 us | 15.9 us | 1291 ns |
| vkCmdBlitImage | rgba8 1024->1024 (unscaled), linear |  | 8002 ns (N=4096) | 7995 ns..8017 ns | 12.5 us | 7966 ns | 1280 ns |
| vkCmdBlitImage | rgba8 1024->512 (scaled), linear |  | 3719 ns (N=4096) | 3699 ns..3730 ns | 10.0 us | 3659 ns | 1275 ns |
| vkCmdClearDepthStencilImage | depth d32 1024x1024 |  | 621 ns (N=4096) | 621 ns..621 ns | 440 ns | 621 ns | 355 ns |
| vkCmdClearAttachments | color rgba8, 64x64 rect, in pass |  | 522 ns (N=4096) | 516 ns..522 ns | 1040 ns | 521 ns | 567 ns |
| vkCmdBlitImage | rgba8->rgba16f 1024->1024 (format conversion), linear |  | 13.8 us (N=4096) | 13.8 us..13.9 us | 20.8 us | 13.8 us | 1289 ns |

## Binds and dynamic state (alone, and with a 3-vertex draw in one pixel)

| command | variant | pipeline | GPU/cmd (N max) | p5..p95 | GPU at N=1 | slope | CPU record |
|---|---|---|---|---|---|---|---|
| vkCmdBindDescriptorSets | 1 set(s), alternate two groups | trivial | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -40 ns | - | 9.6 ns |
| vkCmdSetBlendConstants | alternate values, +draw(3, 1px) | trivial dynamic | 193 ns (N=4096) | 155 ns..289 ns | 2800 ns | 117 ns | 23 ns |
| vkCmdBindPipeline | graphics, switch shaders trivial<->medium | trivial|medium | -0.0 ns (N=4096) | -0.0 ns..-0.0 ns | -40 ns | - | 53 ns |
| vkCmdBindDescriptorSets | compute, 1 set, alternate, +dispatch(1) | trivial | 12 ns (N=4096) | 11 ns..12 ns | 120 ns | 12 ns | 28 ns |
| vkCmdBindIndexBuffer | uint32, alternate offsets, +draw(3, 1px) | trivial | 72 ns (N=4096) | 72 ns..72 ns | 1160 ns | 72 ns | 20 ns |
| vkCmdDraw | 3 vertices, 1px, alone (the +draw baseline) | trivial | 73 ns (N=4096) | 73 ns..73 ns | 2740 ns | 73 ns | 17 ns |
| vkCmdPushDescriptorSetKHR | 1 UBO, alternate offsets | trivial | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -40 ns | - | 21 ns |
| vkCmdBindPipeline | graphics, switch state blend off<->on | trivial | -0.0 ns (N=4096) | -0.1 ns..-0.0 ns | -160 ns | - | 52 ns |
| vkCmdBindPipeline | compute, same pipeline again | trivial | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -40 ns | - | 4.4 ns |
| vkCmdSetStencilReference | alternate values, +draw(3, 1px) | trivial dynamic | 21 ns (N=4096) | 19 ns..22 ns | 680 ns | 22 ns | 18 ns |
| vkCmdPushConstants | 128 B | trivial | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -40 ns | - | 7.0 ns |
| vkCmdSetColorBlendEnableEXT | alternate values | trivial dynamic | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -40 ns | - | 3.2 ns |
| vkCmdSetDepthTestEnable | alternate values | trivial dynamic | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -40 ns | - | 3.6 ns |
| vkCmdBindPipeline | graphics, same pipeline again, +draw(3, 1px) | trivial | 15 ns (N=4096) | 14 ns..17 ns | 620 ns | 16 ns | 55 ns |
| vkCmdBindDescriptorSets | 4 set(s), alternate two groups | trivial | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -40 ns | - | 19 ns |
| vkCmdBindDescriptorSets | 1 set, one dynamic UBO offset, alternate offsets | trivial | -0.0 ns (N=4096) | -0.1 ns..-0.0 ns | -160 ns | - | 14 ns |
| vkCmdSetDescriptorBufferOffsetsEXT | offsets only, alternate, +draw(3, 1px) | trivial | 52 ns (N=4096) | 45 ns..60 ns | 1480 ns | 55 ns | 28 ns |
| vkCmdSetDepthBias | alternate values, +draw(3, 1px) | trivial dynamic | 192 ns (N=4096) | 156 ns..239 ns | 680 ns | 138 ns | 27 ns |
| vkCmdSetColorWriteMaskEXT | alternate values, +draw(3, 1px) | trivial dynamic | 190 ns (N=4096) | 180 ns..191 ns | 680 ns | 178 ns | 103 ns |
| vkCmdBindPipeline | graphics, switch state blend off<->on, +draw(3, 1px) | trivial | 289 ns (N=4096) | 158 ns..563 ns | 600 ns | 343 ns | 240 ns |
| vkCmdBindIndexBuffer | uint32, alternate offsets | trivial | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -40 ns | - | 5.0 ns |
| vkCmdBindDescriptorSets | 1 set, one dynamic UBO offset, alternate offsets, +draw(3, 1px) | trivial | 38 ns (N=4096) | 25 ns..91 ns | 700 ns | 44 ns | 43 ns |
| vkCmdBindVertexBuffers | 1 binding, alternate buffers | trivial | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -40 ns | - | 7.6 ns |
| vkCmdBindDescriptorBuffersEXT+Offsets | bind buffers + set offsets | trivial | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -40 ns | - | 7.3 ns |
| vkCmdBindDescriptorSets | 3 set(s), alternate two groups | trivial | -0.0 ns (N=4096) | -0.0 ns..-0.0 ns | -80 ns | - | 16 ns |
| vkCmdSetStencilReference | alternate values | trivial dynamic | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -40 ns | - | 3.2 ns |
| vkCmdPushConstants | 4 B | trivial | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -40 ns | - | 5.5 ns |
| vkCmdBindPipeline | graphics, switch state depth off<->on, +draw(3, 1px) | trivial | 587 ns (N=4096) | 352 ns..591 ns | 600 ns | 665 ns | 233 ns |
| vkCmdPushDescriptorSetKHR | 1 UBO, alternate offsets, +draw(3, 1px) | trivial | 15 ns (N=4096) | 14 ns..17 ns | 560 ns | 16 ns | 45 ns |
| vkCmdBindPipeline | graphics, same pipeline again | trivial | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -40 ns | - | 27 ns |
| vkCmdSetViewport | alternate values | trivial dynamic | -0.0 ns (N=4096) | -0.0 ns..-0.0 ns | -40 ns | - | 7.7 ns |
| vkCmdSetDepthWriteEnable | alternate values | trivial dynamic | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -40 ns | - | 2.9 ns |
| vkCmdPushConstants | 16 B, +draw(3, 1px) | trivial | 28 ns (N=4096) | 25 ns..32 ns | 640 ns | 30 ns | 36 ns |
| vkCmdBindPipeline | compute, switch trivial<->medium, +dispatch(1) | trivial|medium | 79 ns (N=4096) | 68 ns..89 ns | 80 ns | 86 ns | 35 ns |
| vkCmdSetScissor | alternate values | trivial dynamic | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -40 ns | - | 5.3 ns |
| vkCmdSetColorBlendEnableEXT | alternate values, +draw(3, 1px) | trivial dynamic | 146 ns (N=4096) | 134 ns..148 ns | 600 ns | 156 ns | 90 ns |
| vkCmdDraw | 3 vertices, 1px, alone (the +draw baseline) | trivial dynamic | 17 ns (N=4096) | 16 ns..19 ns | 600 ns | 17 ns | 17 ns |
| vkCmdPushConstants | 128 B, +draw(3, 1px) | trivial | 48 ns (N=4096) | 39 ns..61 ns | 1080 ns | 53 ns | 37 ns |
| vkCmdSetViewport | alternate values, +draw(3, 1px) | trivial dynamic | 142 ns (N=4096) | 135 ns..145 ns | 680 ns | 131 ns | 52 ns |
| vkCmdSetDepthTestEnable | alternate values, +draw(3, 1px) | trivial dynamic | 201 ns (N=4096) | 163 ns..299 ns | 1380 ns | 128 ns | 33 ns |
| vkCmdDispatch | 1 group, alone (the +dispatch baseline) | trivial | 7.2 ns (N=4096) | 6.8 ns..7.3 ns | 160 ns | 7.2 ns | 14 ns |
| vkCmdSetCullMode | alternate values | trivial dynamic | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -40 ns | - | 2.9 ns |
| vkCmdSetBlendConstants | alternate values | trivial dynamic | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -40 ns | - | 5.0 ns |
| vkCmdBindDescriptorSets | compute, 1 set, alternate | trivial | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -40 ns | - | 9.1 ns |
| vkCmdSetCullMode | alternate values, +draw(3, 1px) | trivial dynamic | 155 ns (N=4096) | 143 ns..160 ns | 720 ns | 160 ns | 31 ns |
| vkCmdSetFrontFace | alternate values, +draw(3, 1px) | trivial dynamic | 80 ns (N=4096) | 78 ns..81 ns | 600 ns | 80 ns | 30 ns |
| vkCmdBindDescriptorSets | 4 set(s), alternate two groups, +draw(3, 1px) | trivial | 15 ns (N=4096) | 14 ns..17 ns | 600 ns | 16 ns | 42 ns |
| vkCmdBindVertexBuffers | 1 binding, alternate buffers, +draw(3, 1px) | trivial | 73 ns (N=4096) | 73 ns..73 ns | 2760 ns | 73 ns | 24 ns |
| vkCmdPushConstants | 16 B | trivial | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -40 ns | - | 5.2 ns |
| vkCmdSetDescriptorBufferOffsetsEXT | offsets only, alternate | trivial | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -40 ns | - | 5.7 ns |
| vkCmdPushConstants | 64 B | trivial | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -40 ns | - | 7.2 ns |
| vkCmdBindDescriptorSets | 3 set(s), alternate two groups, +draw(3, 1px) | trivial | 25 ns (N=4096) | 21 ns..32 ns | 600 ns | 28 ns | 39 ns |
| vkCmdBindPipeline | compute, same pipeline again, +dispatch(1) | trivial | 11 ns (N=4096) | 11 ns..12 ns | 160 ns | 12 ns | 22 ns |
| vkCmdBindPipeline | graphics, switch shaders trivial<->medium, +draw(3, 1px) | trivial|medium | 258 ns (N=4096) | 178 ns..371 ns | 600 ns | 295 ns | 217 ns |
| vkCmdSetDepthCompareOp | alternate values, +draw(3, 1px) | trivial dynamic | 14 ns (N=4096) | 14 ns..15 ns | 600 ns | 15 ns | 32 ns |
| vkCmdPushConstants | 64 B, +draw(3, 1px) | trivial | 37 ns (N=4096) | 31 ns..45 ns | 720 ns | 40 ns | 37 ns |
| vkCmdSetFrontFace | alternate values | trivial dynamic | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -40 ns | - | 3.0 ns |
| vkCmdBindDescriptorSets | 1 set(s), alternate two groups, +draw(3, 1px) | trivial | 15 ns (N=4096) | 14 ns..16 ns | 560 ns | 15 ns | 32 ns |
| vkCmdSetDepthCompareOp | alternate values | trivial dynamic | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -40 ns | - | 3.0 ns |
| vkCmdBindDescriptorSets | 2 set(s), alternate two groups, +draw(3, 1px) | trivial | 72 ns (N=4096) | 72 ns..72 ns | 2720 ns | 72 ns | 37 ns |
| vkCmdSetColorWriteMaskEXT | alternate values | trivial dynamic | -0.0 ns (N=4096) | -0.0 ns..-0.0 ns | -40 ns | - | 4.0 ns |
| vkCmdBindDescriptorBuffersEXT+Offsets | bind buffers + set offsets, +draw(3, 1px) | trivial | 14 ns (N=4096) | 14 ns..15 ns | 600 ns | 14 ns | 29 ns |
| vkCmdSetDepthBias | alternate values | trivial dynamic | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -40 ns | - | 5.0 ns |
| vkCmdBindPipeline | compute, switch trivial<->medium | trivial|medium | -0.0 ns (N=4096) | -0.1 ns..-0.0 ns | -160 ns | - | 7.6 ns |
| vkCmdBindDescriptorSets | 2 set(s), alternate two groups | trivial | -0.0 ns (N=4096) | -0.1 ns..-0.0 ns | -180 ns | - | 13 ns |
| vkCmdSetScissor | alternate values, +draw(3, 1px) | trivial dynamic | 119 ns (N=4096) | 118 ns..120 ns | 680 ns | 116 ns | 29 ns |
| vkCmdSetDepthWriteEnable | alternate values, +draw(3, 1px) | trivial dynamic | 72 ns (N=4096) | 72 ns..72 ns | 2800 ns | 72 ns | 32 ns |
| vkCmdBindPipeline | graphics, switch state depth off<->on | trivial | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -40 ns | - | 52 ns |

## Rendering begin and end

| command | variant | pipeline | GPU/cmd (N max) | p5..p95 | GPU at N=1 | slope | CPU record |
|---|---|---|---|---|---|---|---|
| vkCmdBeginRendering+End | 2 color rgba8 1024, clear/dontcare |  | 4722 ns (N=4096) | 4711 ns..4779 ns | 23.4 us | 4730 ns | 1900 ns |
| vkCmdBeginRendering+End | 3 color rgba8 1024, load/dontcare |  | 484 ns (N=4096) | 187 ns..489 ns | -40 ns | 586 ns | 327 ns |
| vkCmdBeginRendering+End | 3 color rgba8 1024, clear/dontcare |  | 6888 ns (N=4096) | 6775 ns..7187 ns | 28.1 us | 6934 ns | 2694 ns |
| vkCmdBeginRendering+End | 1 color rgba8 1024, dontcare/store |  | 222 ns (N=4096) | 221 ns..222 ns | -40 ns | 222 ns | 242 ns |
| vkCmdBeginRenderPass+End | 1 color rgba8 1024, load/dontcare, render pass object |  | 222 ns (N=4096) | 84 ns..222 ns | -40 ns | 269 ns | 301 ns |
| vkCmdBeginRendering+End | 1 color rgba8 + depth, load/store, +draw(3, half the target) | trivial | 3217 ns (N=4096) | 3212 ns..3225 ns | 8880 ns | 3222 ns | 420 ns |
| vkCmdBeginRendering+End | 3 color rgba8 1024, dontcare/store |  | 485 ns (N=4096) | 306 ns..489 ns | -40 ns | 581 ns | 326 ns |
| vkCmdBeginRendering+End | 4 color rgba8 1024, clear/dontcare |  | 9347 ns (N=4096) | 9275 ns..9401 ns | 16.1 us | 9343 ns | 3496 ns |
| vkCmdBeginRendering+End | 1 color rgba8 + depth, clear/store, +draw(3, half the target) | trivial | 8597 ns (N=4096) | 8590 ns..8649 ns | 12.4 us | 8600 ns | 1658 ns |
| vkCmdBeginRendering+End | 1 color rgba8 1024, load/dontcare |  | 133 ns (N=4096) | 83 ns..222 ns | -40 ns | 151 ns | 242 ns |
| vkCmdBeginRendering+End | 4 color rgba8 1024, load/store |  | 616 ns (N=4096) | 250 ns..623 ns | -40 ns | 745 ns | 396 ns |
| vkCmdBeginRenderPass+End | 4 color rgba8 1024, dontcare/dontcare, render pass object |  | 622 ns (N=4096) | 621 ns..627 ns | -40 ns | 739 ns | 537 ns |
| vkCmdBeginRendering+End | 3 color rgba8 1024, dontcare/dontcare |  | 470 ns (N=4096) | 191 ns..489 ns | -40 ns | 556 ns | 329 ns |
| vkCmdBeginRendering+End | 3 color rgba8 1024, clear/store |  | 6824 ns (N=4096) | 6671 ns..6967 ns | 28.0 us | 6935 ns | 2692 ns |
| vkCmdBeginRenderPass+End | 4 color rgba8 1024, load/store, render pass object |  | 622 ns (N=4096) | 275 ns..627 ns | -40 ns | 753 ns | 536 ns |
| vkCmdBeginRendering+End | 2 color rgba8 1024, dontcare/store |  | 352 ns (N=4096) | 134 ns..356 ns | -40 ns | 356 ns | 304 ns |
| vkCmdBeginRendering+End | 2 color rgba8 1024, clear/store |  | 4757 ns (N=4096) | 4717 ns..4927 ns | 31.4 us | 4708 ns | 1903 ns |
| vkCmdBeginRendering+End | 2 color rgba8 1024, dontcare/dontcare |  | 356 ns (N=4096) | 148 ns..356 ns | -40 ns | 426 ns | 303 ns |
| vkCmdBeginRendering+End | 4 color rgba8 1024, dontcare/store |  | 622 ns (N=4096) | 246 ns..623 ns | -40 ns | 754 ns | 398 ns |
| vkCmdBeginRendering+End | only depth d32 1024, clear/store |  | 1390 ns (N=4096) | 1388 ns..1392 ns | 3640 ns | 1342 ns | 528 ns |
| vkCmdBeginRenderPass+End | 4 color rgba8 1024, load/dontcare, render pass object |  | 622 ns (N=4096) | 622 ns..623 ns | -120 ns | 623 ns | 536 ns |
| vkCmdBeginRenderPass+End | 1 color rgba8 1024, clear/dontcare, render pass object |  | 3086 ns (N=4096) | 3078 ns..3139 ns | 4520 ns | 3057 ns | 1230 ns |
| vkCmdBeginRendering+End | 2 color rgba8 1024, load/store |  | 352 ns (N=4096) | 136 ns..356 ns | -40 ns | 392 ns | 305 ns |
| vkCmdBeginRendering+End | 1 color rgba8 1024, clear/store |  | 2996 ns (N=4096) | 2980 ns..3009 ns | 14.3 us | 2939 ns | 1099 ns |
| vkCmdBeginRenderPass+End | 4 color rgba8 1024, clear/store, render pass object |  | 9318 ns (N=4096) | 9266 ns..9397 ns | 15.8 us | 9508 ns | 3769 ns |
| vkCmdBeginRenderPass+End | 4 color rgba8 1024, clear/dontcare, render pass object |  | 9298 ns (N=4096) | 9263 ns..9439 ns | 10.3 us | 9504 ns | 3766 ns |
| vkCmdBeginRendering+End | 4 color rgba8 1024, load/dontcare |  | 622 ns (N=4096) | 478 ns..622 ns | -40 ns | 740 ns | 400 ns |
| vkCmdBeginRendering+End | 2 color rgba8 1024, load/dontcare |  | 352 ns (N=4096) | 142 ns..356 ns | -40 ns | 425 ns | 304 ns |
| vkCmdBeginRendering+End | 1 color rgba8 1024, dontcare/dontcare |  | 219 ns (N=4096) | 219 ns..222 ns | -120 ns | 219 ns | 242 ns |
| vkCmdBeginRendering+End | 1 color rgba8 1024, load/store |  | 221 ns (N=4096) | 121 ns..222 ns | -40 ns | 231 ns | 243 ns |
| vkCmdBeginRendering+End | 4 color rgba8 1024, clear/store |  | 9193 ns (N=4096) | 9163 ns..9428 ns | 15.3 us | 9367 ns | 3506 ns |
| vkCmdBeginRenderPass+End | 4 color rgba8 1024, dontcare/store, render pass object |  | 622 ns (N=4096) | 356 ns..623 ns | -40 ns | 753 ns | 536 ns |
| vkCmdBeginRenderPass+End | 1 color rgba8 1024, dontcare/dontcare, render pass object |  | 222 ns (N=4096) | 221 ns..222 ns | -40 ns | 254 ns | 301 ns |
| vkCmdBeginRendering+End | 1 color rgba8 1024, clear/dontcare |  | 2987 ns (N=4096) | 2978 ns..3023 ns | 16.5 us | 2960 ns | 1099 ns |
| vkCmdBeginRendering+End | 3 color rgba8 1024, load/store |  | 488 ns (N=4096) | 191 ns..489 ns | -40 ns | 516 ns | 327 ns |
| vkCmdBeginRendering+End | 1 color rgba8 + depth d32 1024, clear/store |  | 3323 ns (N=4096) | 3198 ns..3547 ns | 7320 ns | 3353 ns | 1455 ns |
| vkCmdBeginRendering+End | 1 color rgba8 + depth, dontcare/store, +draw(3, half the target) | trivial | 3253 ns (N=4096) | 3246 ns..3254 ns | 4600 ns | 3257 ns | 416 ns |
| vkCmdBeginRenderPass+End | 1 color rgba8 1024, dontcare/store, render pass object |  | 222 ns (N=4096) | 93 ns..222 ns | -40 ns | 269 ns | 302 ns |
| vkCmdBeginRenderPass+End | 1 color rgba8 1024, clear/store, render pass object |  | 3007 ns (N=4096) | 2984 ns..3019 ns | 5840 ns | 2961 ns | 1223 ns |
| vkCmdBeginRendering+End | 4 color rgba8 1024, dontcare/dontcare |  | 622 ns (N=4096) | 253 ns..627 ns | -40 ns | 752 ns | 400 ns |
| vkCmdBeginRendering+End | 1 color rgba8 + depth d32 1024, load/store |  | 279 ns (N=4096) | 128 ns..388 ns | 40 ns | 344 ns | 289 ns |
| vkCmdBeginRenderPass+End | 1 color rgba8 1024, load/store, render pass object |  | 222 ns (N=4096) | 85 ns..222 ns | -40 ns | 269 ns | 301 ns |
| vkCmdBeginRendering+End | only depth d32 1024, load/store |  | 139 ns (N=4096) | 79 ns..268 ns | 40 ns | 166 ns | 232 ns |

## Other draws and dispatches

| command | variant | pipeline | GPU/cmd (N max) | p5..p95 | GPU at N=1 | slope | CPU record |
|---|---|---|---|---|---|---|---|
| vkCmdDrawIndexedIndirect | drawCount 4, 3 vertices each, half the target | trivial, blend off, depth off | 13.0 us (N=4096) | 13.0 us..13.0 us | 14.0 us | 13.0 us | 24 ns |
| vkCmdDrawIndirect | drawCount 64, 3 vertices each, half the target | trivial, blend off, depth off | 206.9 us (N=1024) | 206.8 us..207.0 us | 205.7 us | 206.9 us | 35 ns |
| vkCmdDrawIndexedIndirect | drawCount 4, 3 vertices each, 1px | trivial, blend off, depth off | 193 ns (N=4096) | 155 ns..291 ns | 3360 ns | 113 ns | 21 ns |
| vkCmdDrawIndirect | drawCount 64, 3 vertices each, 1px | trivial, blend off, depth off | 1333 ns (N=4096) | 1332 ns..1340 ns | 1720 ns | 1333 ns | 23 ns |
| vkCmdDrawIndirect | drawCount 4, 3 vertices each, 1px | trivial, blend off, depth off | 91 ns (N=4096) | 91 ns..91 ns | 660 ns | 91 ns | 22 ns |
| vkCmdDrawIndexedIndirect | drawCount 64, 3 vertices each, 1px | trivial, blend off, depth off | 1428 ns (N=4096) | 1428 ns..1436 ns | 1800 ns | 1429 ns | 22 ns |
| vkCmdDrawIndexedIndirect | drawCount 1, 3 vertices each, 1px | trivial, blend off, depth off | 40 ns (N=4096) | 38 ns..43 ns | 760 ns | 41 ns | 20 ns |
| vkCmdDrawIndexedIndirect | drawCount 1, 3 vertices each, half the target | trivial, blend off, depth off | 3251 ns (N=4096) | 3249 ns..3252 ns | 4560 ns | 3256 ns | 23 ns |
| vkCmdDrawIndirect | drawCount 16, 3 vertices each, 1px | trivial, blend off, depth off | 339 ns (N=4096) | 339 ns..340 ns | 880 ns | 339 ns | 22 ns |
| vkCmdDrawIndirect | drawCount 16, 3 vertices each, half the target | trivial, blend off, depth off | 52.0 us (N=4096) | 52.0 us..52.0 us | 52.9 us | 52.0 us | 25 ns |
| vkCmdDrawIndexedIndirect | drawCount 16, 3 vertices each, 1px | trivial, blend off, depth off | 360 ns (N=4096) | 360 ns..367 ns | 920 ns | 344 ns | 21 ns |
| vkCmdDrawIndexed | 3 vertices, 1px | trivial, blend off, depth off | 4.2 ns (N=4096) | 4.1 ns..8.6 ns | 600 ns | 4.1 ns | 17 ns |
| vkCmdDrawIndirect | drawCount 1, 3 vertices each, half the target | trivial, blend off, depth off | 3229 ns (N=4096) | 3221 ns..3236 ns | 4260 ns | 3234 ns | 24 ns |
| vkCmdDispatchIndirect | 64 groups of 64 | trivial | 50 ns (N=4096) | 49 ns..50 ns | 360 ns | 51 ns | 14 ns |
| vkCmdDrawIndexedIndirect | drawCount 16, 3 vertices each, half the target | trivial, blend off, depth off | 51.9 us (N=4096) | 51.9 us..52.0 us | 57.7 us | 51.9 us | 24 ns |
| vkCmdDrawIndirect | drawCount 4, 3 vertices each, half the target | trivial, blend off, depth off | 12.9 us (N=4096) | 12.9 us..13.0 us | 16.7 us | 13.0 us | 25 ns |
| vkCmdDrawIndexed | 98304 vertices, half the target | trivial, blend off, depth off | 19.0 us (N=4096) | 19.0 us..19.0 us | 22.9 us | 19.0 us | 20 ns |
| vkCmdDrawIndirect | drawCount 1, 3 vertices each, 1px | trivial, blend off, depth off | 35 ns (N=4096) | 35 ns..36 ns | 600 ns | 35 ns | 21 ns |
| vkCmdDrawIndexedIndirect | drawCount 64, 3 vertices each, half the target | trivial, blend off, depth off | 207.9 us (N=1024) | 207.8 us..208.0 us | 207.6 us | 208.1 us | 34 ns |

## Compound: a draw with the pipeline it runs (GPU ns per draw, at the largest N)

| pipeline | 3 vertices, 1px (vertex-bound) | 3 vertices, half the 1024x1024 target | 3072 vertices, 1px (vertex-bound) | 3072 vertices, half the 1024x1024 target | 98304 vertices, 1px (vertex-bound) | 98304 vertices, half the 1024x1024 target | 1048575 vertices, 1px (vertex-bound) | 1048575 vertices, half the 1024x1024 target |
|---|---|---|---|---|---|---|---|---|
| trivial, blend off, depth off | 21 ns | 3209 ns | 124 ns | 3938 ns | 3195 ns | 19.0 us | 34.2 us | 201.9 us |
| trivial, blend off, depth on | 34 ns | 3213 ns | 99 ns | 3949 ns | 3195 ns | 19.1 us | 34.1 us | 202.0 us |
| trivial, blend on, depth off | 14 ns | 6406 ns | 118 ns | 7918 ns | 3196 ns | 22.2 us | 34.2 us | 202.6 us |
| trivial, blend on, depth on | 18 ns | 8643 ns | 122 ns | 7918 ns | 3194 ns | 22.3 us | 34.2 us | 203.1 us |
| medium, blend off, depth off | 14 ns | 5701 ns | 129 ns | 7039 ns | 3195 ns | 20.3 us | 34.2 us | 202.7 us |
| medium, blend off, depth on | 14 ns | 5708 ns | 137 ns | 7090 ns | 3196 ns | 20.7 us | 34.2 us | 202.9 us |
| medium, blend on, depth off | 18 ns | 6980 ns | 122 ns | 8486 ns | 3191 ns | 19.7 us | 34.2 us | 204.0 us |
| medium, blend on, depth on | 72 ns | 6769 ns | 140 ns | 8467 ns | 3195 ns | 19.9 us | 34.1 us | 204.0 us |
| heavy, blend off, depth off | 17 ns | 135.9 us | 151 ns | 143.0 us | 3191 ns | 216.1 us | 34.1 us | 435.0 us |
| heavy, blend off, depth on | 20 ns | 133.4 us | 100 ns | 135.3 us | 3195 ns | 216.7 us | 34.1 us | 434.8 us |
| heavy, blend on, depth off | 22 ns | 135.8 us | 100 ns | 142.8 us | 3196 ns | 217.7 us | 34.1 us | 438.0 us |
| heavy, blend on, depth on | 14 ns | 127.8 us | 100 ns | 135.3 us | 3195 ns | 217.6 us | 34.2 us | 438.1 us |
| **median** | 18 ns | 6874 ns | 122 ns | 8192 ns | 3195 ns | 21.4 us | 34.2 us | 203.5 us |

Median over every draw case: 7918 ns.

## Compound: a dispatch with its pipeline (GPU ns per dispatch)

| pipeline | 1 groups of 64 | 64 groups of 64 | 1024 groups of 64 | 16384 groups of 64 |
|---|---|---|---|---|
| trivial | 7.2 ns | 60 ns | 602 ns | 9493 ns |
| medium | 11 ns | 99 ns | 613 ns | 9683 ns |
| heavy | 78 ns | 942 ns | 15.2 us | 241.4 us |
| **median** | 11 ns | 99 ns | 613 ns | 9683 ns |

Median over every dispatch case: 608 ns.

## Pairs, merges and reorders

| command | variant | pipeline | GPU/cmd (N max) | p5..p95 | GPU at N=1 | slope | CPU record |
|---|---|---|---|---|---|---|---|
| pair copy+copy | copy 4MiB; copy 4MiB (two calls, disjoint) |  | 17.1 us (N=4096) | 17.1 us..17.1 us | 20.3 us | 17.1 us | 405 ns |
| pair barrier+barrier | copy 256KiB; barrier t->t; barrier color->fragment (two calls) |  | 1757 ns (N=4096) | 1750 ns..1763 ns | 8120 ns | 1749 ns | 272 ns |
| pair barrier+barrier | idle: barrier t->t; barrier color->fragment (two calls) |  | 0.3 ns (N=4096) | 0.3 ns..0.3 ns | 1160 ns | 0.0 ns | 50 ns |
| pair barrier+barrier | copy 64B; barrier t->t; barrier color->fragment (two calls) |  | 1406 ns (N=4096) | 1403 ns..1414 ns | 1400 ns | 1406 ns | 94 ns |
| pair barrier+copy | copy 4KiB; barrier transfer->transfer |  | 1212 ns (N=4096) | 1212 ns..1220 ns | 5320 ns | 1183 ns | 215 ns |
| pair barrier+barrier | copy 4KiB; one barrier with both (merged) |  | 1306 ns (N=4096) | 1305 ns..1313 ns | 1840 ns | 1305 ns | 245 ns |
| pair clear+draw | pass(load op clear), no draw | trivial | 3017 ns (N=4096) | 3005 ns..3034 ns | 5880 ns | 2957 ns | 1174 ns |
| pair barrier+copy | copy 4MiB; barrier transfer->transfer |  | 9939 ns (N=4096) | 9929 ns..9953 ns | 14.8 us | 9919 ns | 217 ns |
| pair copy+copy | copy 64B; copy 64B (one call, two regions) |  | 141 ns (N=4096) | 135 ns..144 ns | -40 ns | 125 ns | 30 ns |
| reorder copies | copy A 4MiB; copy B 4MiB; barrier |  | 19.0 us (N=4096) | 19.0 us..19.0 us | 23.0 us | 19.0 us | 423 ns |
| pair barrier+barrier | copy 256KiB; one barrier with both (merged) |  | 1752 ns (N=4096) | 1747 ns..1758 ns | 6760 ns | 1750 ns | 248 ns |
| pair barrier+barrier | copy 64B; one barrier with both (merged) |  | 1403 ns (N=4096) | 1400 ns..1411 ns | 1440 ns | 1400 ns | 74 ns |
| pair copy+copy | copy 256KiB; copy 256KiB (one call, two regions) |  | 773 ns (N=4096) | 628 ns..882 ns | 1320 ns | 779 ns | 389 ns |
| pair clear+draw | clear-image + barriers + pass(load) + draw | trivial | 7847 ns (N=4096) | 7828 ns..7874 ns | 11.3 us | 7856 ns | 1665 ns |
| pair barrier+copy | copy 256KiB; barrier transfer->transfer |  | 1673 ns (N=4096) | 1665 ns..1679 ns | 3040 ns | 1682 ns | 215 ns |
| pair barrier+barrier | copy 4MiB; barrier t->t; barrier color->fragment (two calls) |  | 10.0 us (N=4096) | 10.0 us..10.0 us | 16.8 us | 10.0 us | 274 ns |
| reorder copies | copy A 4KiB; barrier; copy B 4KiB; barrier |  | 2425 ns (N=4096) | 2424 ns..2434 ns | 3120 ns | 2427 ns | 466 ns |
| pair barrier+barrier | idle: one barrier with both (merged) |  | 0.3 ns (N=4096) | 0.3 ns..0.3 ns | 1160 ns | 0.0 ns | 33 ns |
| reorder copies | copy A 4MiB; barrier; copy B 4MiB; barrier |  | 20.1 us (N=4096) | 20.1 us..20.1 us | 25.8 us | 20.1 us | 472 ns |
| reorder copies | copy A 4KiB; copy B 4KiB; barrier |  | 1224 ns (N=4096) | 1223 ns..1231 ns | 1440 ns | 1223 ns | 422 ns |
| pair copy+copy | copy 4MiB; copy 4MiB (one call, two regions) |  | 17.1 us (N=4096) | 17.1 us..17.1 us | 20.6 us | 17.1 us | 390 ns |
| pair clear+draw | pass(load) + vkCmdClearAttachments + draw | trivial | 7979 ns (N=4096) | 7970 ns..7986 ns | 12.6 us | 7943 ns | 1359 ns |
| pair clear+draw | pass(load op clear) + draw | trivial | 7973 ns (N=4096) | 7965 ns..8013 ns | 10.6 us | 7949 ns | 1356 ns |
| pair copy+copy | copy 64B; copy 64B (two calls, disjoint) |  | 160 ns (N=4096) | 149 ns..168 ns | -40 ns | 127 ns | 43 ns |
| reorder copies | copy A 64B; copy B 64B; barrier |  | 1360 ns (N=4096) | 1355 ns..1366 ns | 1400 ns | 1357 ns | 87 ns |
| pair copy+copy | copy 4KiB; copy 4KiB (two calls, disjoint) |  | 121 ns (N=4096) | 58 ns..121 ns | 400 ns | 144 ns | 403 ns |
| pair clear+draw | pass(dontcare) + draw | trivial | 3206 ns (N=4096) | 3203 ns..3210 ns | 4600 ns | 3211 ns | 417 ns |
| pair clear+draw | pass(load) + draw | trivial | 3225 ns (N=4096) | 3223 ns..3232 ns | 6580 ns | 3230 ns | 419 ns |
| pair barrier+copy | copy 64B; barrier transfer->transfer |  | 1293 ns (N=4096) | 1290 ns..1300 ns | 1280 ns | 1291 ns | 65 ns |
| reorder copies | copy A 256KiB; barrier; copy B 256KiB; barrier |  | 3220 ns (N=4096) | 3214 ns..3228 ns | 8620 ns | 3206 ns | 470 ns |
| reorder copies | copy A 256KiB; copy B 256KiB; barrier |  | 2241 ns (N=4096) | 2233 ns..2247 ns | 5080 ns | 2231 ns | 423 ns |
| pair barrier+barrier | copy 4MiB; one barrier with both (merged) |  | 10.0 us (N=4096) | 10.0 us..10.0 us | 14.7 us | 10.0 us | 247 ns |
| reorder copies | copy A 64B; barrier; copy B 64B; barrier |  | 2587 ns (N=4096) | 2581 ns..2596 ns | 5600 ns | 2590 ns | 176 ns |
| pair barrier+barrier | copy 4KiB; barrier t->t; barrier color->fragment (two calls) |  | 1305 ns (N=4096) | 1305 ns..1314 ns | 1800 ns | 1305 ns | 272 ns |
| pair copy+copy | copy 256KiB; copy 256KiB (two calls, disjoint) |  | 883 ns (N=4096) | 703 ns..963 ns | 1480 ns | 935 ns | 403 ns |
| pair copy+copy | copy 4KiB; copy 4KiB (one call, two regions) |  | 121 ns (N=4096) | 63 ns..121 ns | 400 ns | 145 ns | 387 ns |

## CPU time (no GPU timestamps)

| call | variant | n | median | p5..p95 |
|---|---|---|---|---|
| vkQueueSubmit | 1 command buffers empty | 1 | 6565 ns | 6373 ns..6826 ns |
| vkQueueSubmit | 2 command buffers empty | 2 | 7381 ns | 7252 ns..7615 ns |
| vkQueueSubmit | 4 command buffers empty | 4 | 8894 ns | 8755 ns..9218 ns |
| vkQueueSubmit | 8 command buffers empty | 8 | 11.8 us | 11.7 us..12.1 us |
| vkQueueSubmit | 16 command buffers empty | 16 | 18.1 us | 17.8 us..18.9 us |
| vkQueueSubmit | 32 command buffers empty | 32 | 30.9 us | 30.8 us..31.3 us |
| vkQueueSubmit | 64 command buffers empty | 64 | 58.6 us | 58.4 us..62.8 us |
| vkQueueSubmit | 1 command buffers fill64 | 1 | 6677 ns | 6464 ns..7051 ns |
| vkQueueSubmit | 2 command buffers fill64 | 2 | 7373 ns | 7236 ns..7742 ns |
| vkQueueSubmit | 4 command buffers fill64 | 4 | 8893 ns | 8728 ns..9281 ns |
| vkQueueSubmit | 8 command buffers fill64 | 8 | 11.8 us | 11.7 us..12.0 us |
| vkQueueSubmit | 16 command buffers fill64 | 16 | 18.4 us | 18.2 us..19.1 us |
| vkQueueSubmit | 32 command buffers fill64 | 32 | 31.4 us | 31.3 us..32.3 us |
| vkQueueSubmit | 64 command buffers fill64 | 64 | 59.5 us | 59.1 us..62.1 us |
| vkQueueSubmit2 | 1 command buffers empty | 1 | 6969 ns | 6595 ns..7388 ns |
| vkQueueSubmit2 | 2 command buffers empty | 2 | 7646 ns | 7195 ns..7909 ns |
| vkQueueSubmit2 | 4 command buffers empty | 4 | 8934 ns | 8703 ns..9433 ns |
| vkQueueSubmit2 | 8 command buffers empty | 8 | 11.8 us | 11.6 us..12.1 us |
| vkQueueSubmit2 | 16 command buffers empty | 16 | 17.9 us | 17.7 us..18.8 us |
| vkQueueSubmit2 | 32 command buffers empty | 32 | 30.8 us | 30.7 us..31.8 us |
| vkQueueSubmit2 | 64 command buffers empty | 64 | 58.5 us | 58.2 us..60.9 us |
| vkQueueSubmit2 | 1 command buffers fill64 | 1 | 6667 ns | 6380 ns..6926 ns |
| vkQueueSubmit2 | 2 command buffers fill64 | 2 | 7328 ns | 7072 ns..7653 ns |
| vkQueueSubmit2 | 4 command buffers fill64 | 4 | 8912 ns | 8727 ns..9707 ns |
| vkQueueSubmit2 | 8 command buffers fill64 | 8 | 11.8 us | 11.6 us..12.5 us |
| vkQueueSubmit2 | 16 command buffers fill64 | 16 | 18.4 us | 18.2 us..18.7 us |
| vkQueueSubmit2 | 32 command buffers fill64 | 32 | 31.5 us | 31.2 us..32.4 us |
| vkQueueSubmit2 | 64 command buffers fill64 | 64 | 59.1 us | 58.8 us..61.0 us |
| vkQueueSubmit2 | 1 command buffer empty, timeline signal | 1 | 6778 ns | 6607 ns..7157 ns |
| vkWaitForFences | signaled fence | 1 | 860 ns | 850 ns..872 ns |
| vkGetFenceStatus | signaled fence | 1 | 814 ns | 811 ns..821 ns |
| vkResetFences | unsignaled fence | 1 | 722 ns | 717 ns..729 ns |
| vkGetSemaphoreCounterValue | timeline | 1 | 754 ns | 747 ns..759 ns |
| vkWaitSemaphores | value reached | 1 | 907 ns | 901 ns..916 ns |
| vkSignalSemaphore | host signal | 1 | 1024 ns | 1017 ns..1073 ns |
| vkWaitForFences | submit+wait round trip | 1 | 60.8 us | 60.5 us..61.6 us |
| vkWaitSemaphores | submit+wait round trip | 1 | 61.4 us | 61.2 us..63.7 us |
| vkQueueWaitIdle | submit+wait round trip | 1 | 61.4 us | 61.1 us..63.1 us |
