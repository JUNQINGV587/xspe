
## Sync

| command | variant | pipeline | GPU/cmd (N max) | p5..p95 | GPU at N=1 | slope | CPU record |
|---|---|---|---|---|---|---|---|
| vkCmdPipelineBarrier2 | memory transfer->fragment, sync2 |  | 0.3 ns (N=4096) | 0.3 ns..0.3 ns | 1160 ns | 0.0 ns | 25 ns |
| vkCmdPipelineBarrier | memory transfer->fragment, sync1 |  | 1.0 ns (N=4096) | 1.0 ns..1.0 ns | 4120 ns | 0.0 ns | 29 ns |
| vkCmdPipelineBarrier | image 1024 d32 depth-attachment<->shader-read, sync1 |  | 0.3 ns (N=4096) | 0.3 ns..0.3 ns | 1080 ns | 0.0 ns | 41 ns |
| vkCmdPipelineBarrier | image 4096 rgba8 transfer-dst<->transfer-src, sync1 |  | 0.2 ns (N=4096) | 0.2 ns..0.2 ns | 560 ns | 0.0 ns | 38 ns |
| vkCmdSetEvent/vkCmdWaitEvents | set+wait+reset, transfer->transfer, sync1 |  | 2294 ns (N=4096) | 2272 ns..2312 ns | 3160 ns | 2294 ns | 94 ns |
| vkCmdPipelineBarrier | image 4096 rgba8 transfer-dst<->general, sync1 |  | 0.2 ns (N=4096) | 0.2 ns..0.2 ns | 600 ns | 0.0 ns | 40 ns |
| vkCmdPipelineBarrier | image 1024 rgba8 undefined->color-attachment (discard), sync1 |  | 1003 ns (N=4096) | 1003 ns..1005 ns | 2440 ns | 967 ns | 266 ns |
| vkCmdPipelineBarrier2 | 8 buffer barriers 256B transfer->transfer in one call, sync2 |  | 0.3 ns (N=4096) | 0.3 ns..0.3 ns | 1080 ns | 0.0 ns | 72 ns |
| vkCmdPipelineBarrier | buffer 256B transfer->transfer, sync1 |  | 0.9 ns (N=4096) | 0.9 ns..0.9 ns | 2200 ns | 0.0 ns | 29 ns |
| vkCmdPipelineBarrier2 | image 1024 rgba8 color-attachment<->shader-read, sync2 |  | 0.3 ns (N=4096) | 0.3 ns..0.3 ns | 1080 ns | 0.0 ns | 43 ns |
| vkCmdSetEvent2/vkCmdWaitEvents2 | reset, transfer->transfer, sync2 |  | 565 ns (N=4096) | 565 ns..565 ns | 480 ns | 564 ns | 12 ns |
| vkCmdSetEvent2/vkCmdWaitEvents2 | set+wait+reset, transfer->transfer, sync2 |  | 2290 ns (N=4096) | 2270 ns..2307 ns | 3540 ns | 2287 ns | 62 ns |
| vkCmdSetEvent2/vkCmdWaitEvents2 | set, transfer->transfer, sync2 |  | 565 ns (N=4096) | 565 ns..574 ns | 520 ns | 556 ns | 13 ns |
| vkCmdPipelineBarrier2 | image 1024 d32 depth-attachment<->shader-read, sync2 |  | 0.3 ns (N=4096) | 0.2 ns..0.3 ns | 1040 ns | 0.0 ns | 37 ns |
| vkCmdPipelineBarrier2 | image 4096 rgba8 transfer-dst<->general, sync2 |  | 0.1 ns (N=4096) | 0.1 ns..0.1 ns | 520 ns | 0.0 ns | 35 ns |
| vkCmdPipelineBarrier2 | 2 buffer barriers 256B transfer->transfer in one call, sync2 |  | 0.9 ns (N=4096) | 0.9 ns..0.9 ns | 2360 ns | 0.0 ns | 33 ns |
| vkCmdSetEvent/vkCmdWaitEvents | set+wait, transfer->transfer, sync1 |  | 1949 ns (N=4096) | 1949 ns..1957 ns | 4880 ns | 1949 ns | 83 ns |
| vkCmdPipelineBarrier2 | 16 buffer barriers 256B transfer->transfer in one call, sync2 |  | 0.3 ns (N=4096) | 0.3 ns..0.5 ns | 1080 ns | 0.1 ns | 130 ns |
| vkCmdPipelineBarrier | buffer 64MiB transfer->compute, sync1 |  | 0.5 ns (N=4096) | 0.4 ns..0.5 ns | 1400 ns | 0.0 ns | 29 ns |
| vkCmdPipelineBarrier2 | 1 image barriers 1024 rgba8 color-attachment<->shader-read in one call, sync2 |  | 0.3 ns (N=4096) | 0.2 ns..0.3 ns | 980 ns | 0.1 ns | 43 ns |
| vkCmdSetEvent2/vkCmdWaitEvents2 | set+wait, transfer->transfer, sync2 |  | 1949 ns (N=4096) | 1949 ns..1957 ns | 2040 ns | 1949 ns | 52 ns |
| vkCmdPipelineBarrier | memory all->all, sync1 |  | 0.3 ns (N=4096) | 0.3 ns..0.3 ns | 1120 ns | 0.0 ns | 40 ns |
| vkCmdPipelineBarrier | execution only all->all, sync1 |  | 0.0 ns (N=4096) | 0.0 ns..0.0 ns | 40 ns | 0.0 ns | 28 ns |
| vkCmdPipelineBarrier2 | image 1024 rgba8 undefined->color-attachment (discard), sync2 |  | 980 ns (N=4096) | 980 ns..981 ns | 1960 ns | 971 ns | 253 ns |
| vkCmdPipelineBarrier2 | 2 image barriers 1024 rgba8 color-attachment<->shader-read in one call, sync2 |  | 0.3 ns (N=4096) | 0.3 ns..0.3 ns | 1040 ns | 0.0 ns | 69 ns |
| vkCmdPipelineBarrier2 | image 4096 rgba8 transfer-dst<->transfer-src, sync2 |  | 0.1 ns (N=4096) | 0.1 ns..0.1 ns | 520 ns | 0.0 ns | 35 ns |
| vkCmdPipelineBarrier2 | buffer 64MiB transfer->transfer, sync2 |  | 0.3 ns (N=4096) | 0.3 ns..0.3 ns | 1080 ns | 0.0 ns | 25 ns |
| vkCmdPipelineBarrier | memory color-attachment->fragment, sync1 |  | 0.3 ns (N=4096) | 0.2 ns..0.3 ns | 1000 ns | 0.0 ns | 28 ns |
| vkCmdPipelineBarrier | memory compute->compute (same stage), sync1 |  | -0.1 ns (N=4096) | -0.1 ns..-0.1 ns | -240 ns | - | 28 ns |
| vkCmdPipelineBarrier2 | 4 buffer barriers 256B transfer->transfer in one call, sync2 |  | 0.8 ns (N=4096) | 0.6 ns..0.9 ns | 1720 ns | 0.1 ns | 45 ns |
| vkCmdPipelineBarrier2 | memory compute->indirect+vertex-input, sync2 |  | -0.1 ns (N=4096) | -0.1 ns..-0.1 ns | -280 ns | - | 24 ns |
| vkCmdPipelineBarrier2 | memory color-attachment->fragment, sync2 |  | 0.3 ns (N=4096) | 0.3 ns..0.3 ns | 1160 ns | 0.0 ns | 24 ns |
| vkCmdPipelineBarrier2 | 1 buffer barriers 256B transfer->transfer in one call, sync2 |  | 0.9 ns (N=4096) | 0.9 ns..0.9 ns | 3640 ns | 0.0 ns | 24 ns |
| vkCmdPipelineBarrier | buffer 64MiB transfer->transfer, sync1 |  | 0.2 ns (N=4096) | 0.2 ns..0.3 ns | 920 ns | 0.0 ns | 29 ns |
| vkCmdPipelineBarrier2 | memory transfer->transfer (same stage), sync2 |  | 0.3 ns (N=4096) | 0.3 ns..0.3 ns | 1080 ns | 0.0 ns | 25 ns |
| vkCmdPipelineBarrier2 | execution only all->all, sync2 |  | 0.0 ns (N=4096) | 0.0 ns..0.0 ns | 40 ns | 0.0 ns | 25 ns |
| vkCmdSetEvent/vkCmdWaitEvents | reset, transfer->transfer, sync1 |  | 565 ns (N=4096) | 565 ns..577 ns | 600 ns | 553 ns | 12 ns |
| vkCmdPipelineBarrier2 | buffer 256B transfer->transfer, sync2 |  | 0.2 ns (N=4096) | 0.2 ns..0.3 ns | 1040 ns | 0.0 ns | 25 ns |
| vkCmdPipelineBarrier2 | memory compute->compute (same stage), sync2 |  | -0.1 ns (N=4096) | -0.1 ns..-0.0 ns | -240 ns | - | 24 ns |
| vkCmdSetEvent/vkCmdWaitEvents | set, transfer->transfer, sync1 |  | 565 ns (N=4096) | 565 ns..565 ns | 480 ns | 565 ns | 14 ns |
| vkCmdPipelineBarrier | memory transfer->transfer (same stage), sync1 |  | 0.3 ns (N=4096) | 0.2 ns..0.3 ns | 1040 ns | 0.0 ns | 29 ns |
| vkCmdPipelineBarrier2 | buffer 64MiB transfer->compute, sync2 |  | 1.0 ns (N=4096) | 1.0 ns..1.1 ns | 4280 ns | 0.0 ns | 26 ns |
| vkCmdPipelineBarrier | image 1024 rgba8 color-attachment<->shader-read, sync1 |  | 0.4 ns (N=4096) | 0.3 ns..0.4 ns | 1160 ns | 0.1 ns | 47 ns |
| vkCmdPipelineBarrier2 | 4 image barriers 1024 rgba8 color-attachment<->shader-read in one call, sync2 |  | 0.3 ns (N=4096) | 0.3 ns..0.5 ns | 920 ns | 0.1 ns | 121 ns |
| vkCmdPipelineBarrier2 | memory all->all, sync2 |  | 0.3 ns (N=4096) | 0.3 ns..0.3 ns | 1160 ns | 0.0 ns | 35 ns |
| vkCmdPipelineBarrier | memory compute->indirect+vertex-input, sync1 |  | -0.1 ns (N=4096) | -0.1 ns..-0.0 ns | -200 ns | - | 28 ns |

## Copies

| command | variant | pipeline | GPU/cmd (N max) | p5..p95 | GPU at N=1 | slope | CPU record |
|---|---|---|---|---|---|---|---|
| vkCmdCopyBufferToImage | buffer->image rgba8 4096x4096 (64MiB), src host-visible |  | 2.50 ms (N=64) | 2.50 ms..2.50 ms | 2.51 ms | 2.50 ms | 1642 ns |
| vkCmdCopyBufferToImage | buffer->image rgba8 4x4 (64B), src host-visible |  | 728 ns (N=4096) | 727 ns..729 ns | 2960 ns | 727 ns | 1229 ns |
| vkCmdCopyBufferToImage | buffer->image rgba8 256x256 (256KiB), src host-visible |  | 2172 ns (N=4096) | 2159 ns..2181 ns | 11.9 us | 2511 ns | 1232 ns |
| vkCmdCopyBufferToImage | buffer->image rgba8 16x16 (1KiB), src host-visible |  | 733 ns (N=4096) | 732 ns..740 ns | 4880 ns | 732 ns | 1229 ns |
| vkCmdCopyBuffer | buffer->buffer 256KiB, src host-visible |  | 3220 ns (N=4096) | 3216 ns..3221 ns | -200 ns | 3225 ns | 22 ns |
| vkCmdCopyBuffer | buffer->buffer 1KiB, src device-local |  | 68 ns (N=4096) | 67 ns..68 ns | -40 ns | 68 ns | 22 ns |
| vkCmdCopyBufferToImage | buffer->image rgba8 64x64 (16KiB), src host-visible |  | 755 ns (N=4096) | 755 ns..757 ns | 2480 ns | 755 ns | 1230 ns |
| vkCmdCopyBufferToImage | buffer->image rgba8 1024x1024 (4MiB), src host-visible |  | 155.9 us (N=1024) | 155.9 us..156.0 us | 167.4 us | 156.2 us | 1195 ns |
| vkCmdCopyBufferToImage | buffer->image rgba8 1024x1024 (4MiB), src device-local |  | 8297 ns (N=4096) | 8284 ns..8316 ns | 19.7 us | 8285 ns | 1246 ns |
| vkCmdCopyBufferToImage | buffer->image rgba8 4x4 (64B), src device-local |  | 728 ns (N=4096) | 727 ns..733 ns | 1200 ns | 728 ns | 1230 ns |
| vkCmdCopyBuffer | buffer->buffer 64MiB, src device-local |  | 409.8 us (N=256) | 409.7 us..410.0 us | 406.2 us | 409.8 us | 229 ns |
| vkCmdCopyBuffer | buffer->buffer 64MiB, src host-visible |  | 2.29 ms (N=64) | 2.29 ms..2.30 ms | -40 ns | 2.33 ms | 47 ns |
| vkCmdCopyBufferToImage | buffer->image rgba8 4096x4096 (64MiB), src device-local |  | 399.9 us (N=256) | 399.5 us..400.3 us | 403.7 us | 399.6 us | 1297 ns |
| vkCmdCopyBuffer | buffer->buffer 1KiB, src host-visible |  | 172 ns (N=4096) | 137 ns..262 ns | -160 ns | 115 ns | 22 ns |
| vkCmdCopyBuffer | buffer->buffer 16KiB, src device-local |  | 49 ns (N=4096) | 28 ns..109 ns | 440 ns | 57 ns | 202 ns |
| vkCmdCopyBufferToImage | buffer->image rgba8 256x256 (256KiB), src device-local |  | 2168 ns (N=4096) | 2150 ns..2176 ns | 2460 ns | 2410 ns | 1235 ns |
| vkCmdCopyBufferToImage | buffer->image rgba8 64x64 (16KiB), src device-local |  | 755 ns (N=4096) | 755 ns..756 ns | 1400 ns | 755 ns | 1231 ns |
| vkCmdCopyBufferToImage | buffer->image rgba8 16x16 (1KiB), src device-local |  | 739 ns (N=4096) | 738 ns..740 ns | 1560 ns | 739 ns | 1231 ns |
| vkCmdCopyBuffer | buffer->buffer 4MiB, src host-visible |  | 145.2 us (N=1024) | 145.1 us..145.2 us | -40 ns | 145.6 us | 23 ns |
| vkCmdCopyBuffer | buffer->buffer 64B, src host-visible |  | 58 ns (N=4096) | 56 ns..58 ns | -40 ns | 58 ns | 22 ns |
| vkCmdCopyBuffer | buffer->buffer 4MiB, src device-local |  | 8541 ns (N=4096) | 8530 ns..8559 ns | 13.7 us | 8521 ns | 204 ns |
| vkCmdCopyBuffer | buffer->buffer 256KiB, src device-local |  | 412 ns (N=4096) | 362 ns..520 ns | 1320 ns | 311 ns | 202 ns |
| vkCmdCopyBuffer | buffer->buffer 16KiB, src host-visible |  | 282 ns (N=4096) | 254 ns..406 ns | -160 ns | 172 ns | 22 ns |
| vkCmdCopyBuffer | buffer->buffer 64B, src device-local |  | 56 ns (N=4096) | 56 ns..57 ns | -40 ns | 57 ns | 22 ns |

## Clears and blits

| command | variant | pipeline | GPU/cmd (N max) | p5..p95 | GPU at N=1 | slope | CPU record |
|---|---|---|---|---|---|---|---|
| vkCmdClearAttachments | color rgba8, full 1024x1024, in pass |  | 2967 ns (N=4096) | 2956 ns..2977 ns | 4400 ns | 2944 ns | 775 ns |
| vkCmdClearColorImage | color rgba8 256x256 |  | 2088 ns (N=4096) | 2068 ns..2091 ns | 2920 ns | 2093 ns | 1195 ns |
| vkCmdBlitImage | rgba16f 1024->512 (scaled), linear |  | 7569 ns (N=4096) | 7552 ns..7587 ns | 15.4 us | 7536 ns | 1286 ns |
| vkCmdBlitImage | rgba8 1024->512 (scaled), nearest |  | 3714 ns (N=4096) | 3693 ns..3731 ns | 7540 ns | 3659 ns | 1283 ns |
| vkCmdClearAttachments | depth d32, full 1024x1024, in pass |  | 1755 ns (N=4096) | 1746 ns..1763 ns | 3400 ns | 1747 ns | 475 ns |
| vkCmdClearColorImage | color rgba8 4096x4096 |  | 105.6 us (N=1024) | 105.5 us..105.6 us | 141.8 us | 105.5 us | 1165 ns |
| vkCmdBlitImage | rgba32f 1024->1024 (unscaled), linear |  | 32.5 us (N=4096) | 32.5 us..32.5 us | 37.7 us | 32.5 us | 1283 ns |
| vkCmdClearColorImage | color rgba32f 1024x1024 |  | 26.1 us (N=4096) | 26.0 us..26.1 us | 119.6 us | 26.0 us | 1198 ns |
| vkCmdClearColorImage | color rgba16f 1024x1024 |  | 13.1 us (N=4096) | 13.0 us..13.1 us | 15.6 us | 13.1 us | 1199 ns |
| vkCmdClearColorImage | color rgba8 1024x1024 |  | 6665 ns (N=4096) | 6644 ns..6672 ns | 12.2 us | 6637 ns | 1197 ns |
| vkCmdBlitImage | rgba32f 1024->512 (scaled), linear |  | 15.9 us (N=4096) | 15.9 us..15.9 us | 18.1 us | 15.9 us | 1282 ns |
| vkCmdBlitImage | rgba16f 1024->1024 (unscaled), linear |  | 15.9 us (N=4096) | 15.9 us..16.0 us | 24.0 us | 15.9 us | 1283 ns |
| vkCmdBlitImage | rgba8 1024->1024 (unscaled), linear |  | 8012 ns (N=4096) | 8001 ns..8021 ns | 12.6 us | 7976 ns | 1290 ns |
| vkCmdBlitImage | rgba8 1024->512 (scaled), linear |  | 3713 ns (N=4096) | 3699 ns..3734 ns | 7800 ns | 3646 ns | 1290 ns |
| vkCmdClearDepthStencilImage | depth d32 1024x1024 |  | 622 ns (N=4096) | 621 ns..624 ns | 440 ns | 622 ns | 355 ns |
| vkCmdClearAttachments | color rgba8, 64x64 rect, in pass |  | 522 ns (N=4096) | 521 ns..526 ns | 800 ns | 645 ns | 567 ns |
| vkCmdBlitImage | rgba8->rgba16f 1024->1024 (format conversion), linear |  | 13.8 us (N=4096) | 13.8 us..13.8 us | 22.6 us | 13.8 us | 1281 ns |

## Binds and dynamic state (alone, and with a 3-vertex draw in one pixel)

| command | variant | pipeline | GPU/cmd (N max) | p5..p95 | GPU at N=1 | slope | CPU record |
|---|---|---|---|---|---|---|---|
| vkCmdBindDescriptorSets | 1 set(s), alternate two groups | trivial | -0.0 ns (N=4096) | -0.0 ns..-0.0 ns | -40 ns | - | 9.6 ns |
| vkCmdSetBlendConstants | alternate values, +draw(3, 1px) | trivial dynamic | 186 ns (N=4096) | 153 ns..262 ns | 2560 ns | 132 ns | 24 ns |
| vkCmdBindPipeline | graphics, switch shaders trivial<->medium | trivial|medium | -0.0 ns (N=4096) | -0.0 ns..-0.0 ns | -40 ns | - | 53 ns |
| vkCmdBindDescriptorSets | compute, 1 set, alternate, +dispatch(1) | trivial | 11 ns (N=4096) | 10 ns..12 ns | 140 ns | 12 ns | 27 ns |
| vkCmdBindIndexBuffer | uint32, alternate offsets, +draw(3, 1px) | trivial | 73 ns (N=4096) | 73 ns..73 ns | 1200 ns | 73 ns | 20 ns |
| vkCmdDraw | 3 vertices, 1px, alone (the +draw baseline) | trivial | 20 ns (N=4096) | 19 ns..22 ns | 640 ns | 21 ns | 17 ns |
| vkCmdPushDescriptorSetKHR | 1 UBO, alternate offsets | trivial | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -40 ns | - | 21 ns |
| vkCmdBindPipeline | graphics, switch state blend off<->on | trivial | -0.0 ns (N=4096) | -0.1 ns..-0.0 ns | -160 ns | - | 52 ns |
| vkCmdBindPipeline | compute, same pipeline again | trivial | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -40 ns | - | 3.8 ns |
| vkCmdSetStencilReference | alternate values, +draw(3, 1px) | trivial dynamic | 20 ns (N=4096) | 19 ns..22 ns | 660 ns | 21 ns | 18 ns |
| vkCmdPushConstants | 128 B | trivial | -0.0 ns (N=4096) | -0.0 ns..-0.0 ns | -60 ns | - | 7.1 ns |
| vkCmdSetColorBlendEnableEXT | alternate values | trivial dynamic | -0.0 ns (N=4096) | -0.1 ns..-0.0 ns | -160 ns | - | 3.8 ns |
| vkCmdSetDepthTestEnable | alternate values | trivial dynamic | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -40 ns | - | 3.6 ns |
| vkCmdBindPipeline | graphics, same pipeline again, +draw(3, 1px) | trivial | 15 ns (N=4096) | 14 ns..17 ns | 560 ns | 16 ns | 54 ns |
| vkCmdBindDescriptorSets | 4 set(s), alternate two groups | trivial | -0.0 ns (N=4096) | -0.1 ns..-0.0 ns | -160 ns | - | 19 ns |
| vkCmdBindDescriptorSets | 1 set, one dynamic UBO offset, alternate offsets | trivial | -0.0 ns (N=4096) | -0.1 ns..-0.0 ns | -160 ns | - | 14 ns |
| vkCmdSetDescriptorBufferOffsetsEXT | offsets only, alternate, +draw(3, 1px) | trivial | 72 ns (N=4096) | 72 ns..72 ns | 2720 ns | 72 ns | 27 ns |
| vkCmdSetDepthBias | alternate values, +draw(3, 1px) | trivial dynamic | 124 ns (N=4096) | 121 ns..126 ns | 680 ns | 126 ns | 26 ns |
| vkCmdSetColorWriteMaskEXT | alternate values, +draw(3, 1px) | trivial dynamic | 110 ns (N=4096) | 100 ns..116 ns | 600 ns | 115 ns | 102 ns |
| vkCmdBindPipeline | graphics, switch state blend off<->on, +draw(3, 1px) | trivial | 245 ns (N=4096) | 159 ns..544 ns | 600 ns | 283 ns | 241 ns |
| vkCmdBindIndexBuffer | uint32, alternate offsets | trivial | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -40 ns | - | 4.6 ns |
| vkCmdBindDescriptorSets | 1 set, one dynamic UBO offset, alternate offsets, +draw(3, 1px) | trivial | 105 ns (N=4096) | 105 ns..105 ns | 1600 ns | 105 ns | 43 ns |
| vkCmdBindVertexBuffers | 1 binding, alternate buffers | trivial | -0.0 ns (N=4096) | -0.0 ns..-0.0 ns | -40 ns | - | 7.8 ns |
| vkCmdBindDescriptorBuffersEXT+Offsets | bind buffers + set offsets | trivial | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -40 ns | - | 7.5 ns |
| vkCmdBindDescriptorSets | 3 set(s), alternate two groups | trivial | -0.0 ns (N=4096) | -0.0 ns..-0.0 ns | -80 ns | - | 16 ns |
| vkCmdSetStencilReference | alternate values | trivial dynamic | -0.0 ns (N=4096) | -0.1 ns..-0.0 ns | -160 ns | - | 3.2 ns |
| vkCmdPushConstants | 4 B | trivial | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -40 ns | - | 5.5 ns |
| vkCmdBindPipeline | graphics, switch state depth off<->on, +draw(3, 1px) | trivial | 220 ns (N=4096) | 147 ns..337 ns | 600 ns | 253 ns | 232 ns |
| vkCmdPushDescriptorSetKHR | 1 UBO, alternate offsets, +draw(3, 1px) | trivial | 15 ns (N=4096) | 14 ns..17 ns | 600 ns | 16 ns | 44 ns |
| vkCmdBindPipeline | graphics, same pipeline again | trivial | -0.0 ns (N=4096) | -0.0 ns..-0.0 ns | -80 ns | - | 27 ns |
| vkCmdSetViewport | alternate values | trivial dynamic | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -40 ns | - | 7.6 ns |
| vkCmdSetDepthWriteEnable | alternate values | trivial dynamic | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -40 ns | - | 2.9 ns |
| vkCmdPushConstants | 16 B, +draw(3, 1px) | trivial | 89 ns (N=4096) | 89 ns..89 ns | 2760 ns | 89 ns | 36 ns |
| vkCmdBindPipeline | compute, switch trivial<->medium, +dispatch(1) | trivial|medium | 56 ns (N=4096) | 49 ns..63 ns | 120 ns | 60 ns | 35 ns |
| vkCmdSetScissor | alternate values | trivial dynamic | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -40 ns | - | 5.3 ns |
| vkCmdSetColorBlendEnableEXT | alternate values, +draw(3, 1px) | trivial dynamic | 145 ns (N=4096) | 129 ns..147 ns | 560 ns | 155 ns | 90 ns |
| vkCmdDraw | 3 vertices, 1px, alone (the +draw baseline) | trivial dynamic | 14 ns (N=4096) | 14 ns..14 ns | 600 ns | 14 ns | 16 ns |
| vkCmdPushConstants | 128 B, +draw(3, 1px) | trivial | 45 ns (N=4096) | 40 ns..53 ns | 1080 ns | 48 ns | 36 ns |
| vkCmdSetViewport | alternate values, +draw(3, 1px) | trivial dynamic | 201 ns (N=4096) | 164 ns..302 ns | 1320 ns | 133 ns | 52 ns |
| vkCmdSetDepthTestEnable | alternate values, +draw(3, 1px) | trivial dynamic | 171 ns (N=4096) | 151 ns..193 ns | 1080 ns | 140 ns | 32 ns |
| vkCmdDispatch | 1 group, alone (the +dispatch baseline) | trivial | 7.2 ns (N=4096) | 6.8 ns..7.4 ns | 160 ns | 7.3 ns | 14 ns |
| vkCmdSetCullMode | alternate values | trivial dynamic | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -40 ns | - | 2.9 ns |
| vkCmdSetBlendConstants | alternate values | trivial dynamic | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -40 ns | - | 5.0 ns |
| vkCmdBindDescriptorSets | compute, 1 set, alternate | trivial | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -40 ns | - | 9.1 ns |
| vkCmdSetCullMode | alternate values, +draw(3, 1px) | trivial dynamic | 167 ns (N=4096) | 146 ns..182 ns | 960 ns | 165 ns | 31 ns |
| vkCmdSetFrontFace | alternate values, +draw(3, 1px) | trivial dynamic | 108 ns (N=4096) | 102 ns..109 ns | 600 ns | 112 ns | 31 ns |
| vkCmdBindDescriptorSets | 4 set(s), alternate two groups, +draw(3, 1px) | trivial | 15 ns (N=4096) | 14 ns..16 ns | 600 ns | 15 ns | 42 ns |
| vkCmdBindVertexBuffers | 1 binding, alternate buffers, +draw(3, 1px) | trivial | 73 ns (N=4096) | 73 ns..73 ns | 2720 ns | 73 ns | 24 ns |
| vkCmdPushConstants | 16 B | trivial | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -40 ns | - | 5.4 ns |
| vkCmdSetDescriptorBufferOffsetsEXT | offsets only, alternate | trivial | -0.0 ns (N=4096) | -0.1 ns..-0.0 ns | -160 ns | - | 5.7 ns |
| vkCmdPushConstants | 64 B | trivial | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -40 ns | - | 7.2 ns |
| vkCmdBindDescriptorSets | 3 set(s), alternate two groups, +draw(3, 1px) | trivial | 73 ns (N=4096) | 73 ns..73 ns | 2740 ns | 73 ns | 39 ns |
| vkCmdBindPipeline | compute, same pipeline again, +dispatch(1) | trivial | 11 ns (N=4096) | 11 ns..12 ns | 160 ns | 11 ns | 22 ns |
| vkCmdBindPipeline | graphics, switch shaders trivial<->medium, +draw(3, 1px) | trivial|medium | 309 ns (N=4096) | 217 ns..433 ns | 600 ns | 355 ns | 217 ns |
| vkCmdSetDepthCompareOp | alternate values, +draw(3, 1px) | trivial dynamic | 14 ns (N=4096) | 14 ns..15 ns | 600 ns | 15 ns | 31 ns |
| vkCmdPushConstants | 64 B, +draw(3, 1px) | trivial | 70 ns (N=4096) | 53 ns..88 ns | 940 ns | 79 ns | 36 ns |
| vkCmdSetFrontFace | alternate values | trivial dynamic | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -40 ns | - | 3.1 ns |
| vkCmdBindDescriptorSets | 1 set(s), alternate two groups, +draw(3, 1px) | trivial | 39 ns (N=4096) | 32 ns..48 ns | 800 ns | 43 ns | 31 ns |
| vkCmdSetDepthCompareOp | alternate values | trivial dynamic | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -40 ns | - | 3.0 ns |
| vkCmdBindDescriptorSets | 2 set(s), alternate two groups, +draw(3, 1px) | trivial | 34 ns (N=4096) | 29 ns..39 ns | 960 ns | 36 ns | 35 ns |
| vkCmdSetColorWriteMaskEXT | alternate values | trivial dynamic | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -40 ns | - | 4.0 ns |
| vkCmdBindDescriptorBuffersEXT+Offsets | bind buffers + set offsets, +draw(3, 1px) | trivial | 14 ns (N=4096) | 14 ns..15 ns | 600 ns | 14 ns | 28 ns |
| vkCmdSetDepthBias | alternate values | trivial dynamic | -0.0 ns (N=4096) | -0.0 ns..0.0 ns | -40 ns | - | 4.4 ns |
| vkCmdBindPipeline | compute, switch trivial<->medium | trivial|medium | -0.0 ns (N=4096) | -0.1 ns..-0.0 ns | -160 ns | - | 8.0 ns |
| vkCmdBindDescriptorSets | 2 set(s), alternate two groups | trivial | -0.0 ns (N=4096) | -0.1 ns..-0.0 ns | -160 ns | - | 13 ns |
| vkCmdSetScissor | alternate values, +draw(3, 1px) | trivial dynamic | 112 ns (N=4096) | 110 ns..112 ns | 680 ns | 113 ns | 28 ns |
| vkCmdSetDepthWriteEnable | alternate values, +draw(3, 1px) | trivial dynamic | 20 ns (N=4096) | 18 ns..22 ns | 640 ns | 20 ns | 31 ns |
| vkCmdBindPipeline | graphics, switch state depth off<->on | trivial | -0.0 ns (N=4096) | -0.1 ns..-0.0 ns | -160 ns | - | 52 ns |

## Rendering begin and end

| command | variant | pipeline | GPU/cmd (N max) | p5..p95 | GPU at N=1 | slope | CPU record |
|---|---|---|---|---|---|---|---|
| vkCmdBeginRendering+End | 2 color rgba8 1024, clear/dontcare |  | 4724 ns (N=4096) | 4703 ns..4813 ns | 8660 ns | 4709 ns | 1912 ns |
| vkCmdBeginRendering+End | 3 color rgba8 1024, load/dontcare |  | 489 ns (N=4096) | 185 ns..489 ns | -40 ns | 586 ns | 329 ns |
| vkCmdBeginRendering+End | 3 color rgba8 1024, clear/dontcare |  | 6830 ns (N=4096) | 6748 ns..6889 ns | 11.5 us | 6947 ns | 2704 ns |
| vkCmdBeginRendering+End | 1 color rgba8 1024, dontcare/store |  | 219 ns (N=4096) | 219 ns..222 ns | -80 ns | 220 ns | 244 ns |
| vkCmdBeginRenderPass+End | 1 color rgba8 1024, load/dontcare, render pass object |  | 222 ns (N=4096) | 84 ns..222 ns | -40 ns | 270 ns | 300 ns |
| vkCmdBeginRendering+End | 1 color rgba8 + depth, load/store, +draw(3, half the target) | trivial | 3209 ns (N=4096) | 3204 ns..3212 ns | 4600 ns | 3214 ns | 426 ns |
| vkCmdBeginRendering+End | 3 color rgba8 1024, dontcare/store |  | 489 ns (N=4096) | 310 ns..489 ns | -40 ns | 586 ns | 327 ns |
| vkCmdBeginRendering+End | 4 color rgba8 1024, clear/dontcare |  | 9465 ns (N=4096) | 9441 ns..9517 ns | 16.1 us | 9643 ns | 3527 ns |
| vkCmdBeginRendering+End | 1 color rgba8 + depth, clear/store, +draw(3, half the target) | trivial | 8682 ns (N=4096) | 8671 ns..8696 ns | 12.4 us | 8688 ns | 1669 ns |
| vkCmdBeginRendering+End | 1 color rgba8 1024, load/dontcare |  | 147 ns (N=4096) | 83 ns..222 ns | -40 ns | 170 ns | 244 ns |
| vkCmdBeginRendering+End | 4 color rgba8 1024, load/store |  | 623 ns (N=4096) | 337 ns..627 ns | -40 ns | 623 ns | 392 ns |
| vkCmdBeginRenderPass+End | 4 color rgba8 1024, dontcare/dontcare, render pass object |  | 623 ns (N=4096) | 262 ns..623 ns | -40 ns | 753 ns | 531 ns |
| vkCmdBeginRendering+End | 3 color rgba8 1024, dontcare/dontcare |  | 489 ns (N=4096) | 198 ns..489 ns | -40 ns | 490 ns | 330 ns |
| vkCmdBeginRendering+End | 3 color rgba8 1024, clear/store |  | 6832 ns (N=4096) | 6724 ns..6872 ns | 27.7 us | 6906 ns | 2703 ns |
| vkCmdBeginRenderPass+End | 4 color rgba8 1024, load/store, render pass object |  | 623 ns (N=4096) | 260 ns..631 ns | -40 ns | 744 ns | 532 ns |
| vkCmdBeginRendering+End | 2 color rgba8 1024, dontcare/store |  | 265 ns (N=4096) | 134 ns..356 ns | -40 ns | 310 ns | 307 ns |
| vkCmdBeginRendering+End | 2 color rgba8 1024, clear/store |  | 4720 ns (N=4096) | 4706 ns..4754 ns | 23.3 us | 4743 ns | 1911 ns |
| vkCmdBeginRendering+End | 2 color rgba8 1024, dontcare/dontcare |  | 356 ns (N=4096) | 137 ns..356 ns | -40 ns | 408 ns | 307 ns |
| vkCmdBeginRendering+End | 4 color rgba8 1024, dontcare/store |  | 622 ns (N=4096) | 241 ns..623 ns | -40 ns | 753 ns | 399 ns |
| vkCmdBeginRendering+End | only depth d32 1024, clear/store |  | 1469 ns (N=4096) | 1390 ns..1483 ns | 3640 ns | 1378 ns | 529 ns |
| vkCmdBeginRenderPass+End | 4 color rgba8 1024, load/dontcare, render pass object |  | 623 ns (N=4096) | 622 ns..627 ns | -200 ns | 623 ns | 533 ns |
| vkCmdBeginRenderPass+End | 1 color rgba8 1024, clear/dontcare, render pass object |  | 2985 ns (N=4096) | 2975 ns..3005 ns | 5360 ns | 2948 ns | 1225 ns |
| vkCmdBeginRendering+End | 2 color rgba8 1024, load/store |  | 356 ns (N=4096) | 135 ns..356 ns | -40 ns | 432 ns | 306 ns |
| vkCmdBeginRendering+End | 1 color rgba8 1024, clear/store |  | 3713 ns (N=4096) | 3709 ns..3719 ns | 8000 ns | 3710 ns | 1107 ns |
| vkCmdBeginRenderPass+End | 4 color rgba8 1024, clear/store, render pass object |  | 9339 ns (N=4096) | 9275 ns..9439 ns | 16.1 us | 9519 ns | 3742 ns |
| vkCmdBeginRenderPass+End | 4 color rgba8 1024, clear/dontcare, render pass object |  | 9306 ns (N=4096) | 9246 ns..9378 ns | 17.6 us | 9531 ns | 3747 ns |
| vkCmdBeginRendering+End | 4 color rgba8 1024, load/dontcare |  | 623 ns (N=4096) | 453 ns..623 ns | -40 ns | 748 ns | 384 ns |
| vkCmdBeginRendering+End | 2 color rgba8 1024, load/dontcare |  | 356 ns (N=4096) | 142 ns..356 ns | -40 ns | 430 ns | 307 ns |
| vkCmdBeginRendering+End | 1 color rgba8 1024, dontcare/dontcare |  | 178 ns (N=4096) | 60 ns..222 ns | -40 ns | 222 ns | 244 ns |
| vkCmdBeginRendering+End | 1 color rgba8 1024, load/store |  | 160 ns (N=4096) | 82 ns..222 ns | -40 ns | 198 ns | 244 ns |
| vkCmdBeginRendering+End | 4 color rgba8 1024, clear/store |  | 9263 ns (N=4096) | 9219 ns..9305 ns | 12.8 us | 9336 ns | 3526 ns |
| vkCmdBeginRenderPass+End | 4 color rgba8 1024, dontcare/store, render pass object |  | 623 ns (N=4096) | 622 ns..623 ns | -200 ns | 624 ns | 531 ns |
| vkCmdBeginRenderPass+End | 1 color rgba8 1024, dontcare/dontcare, render pass object |  | 222 ns (N=4096) | 222 ns..222 ns | -40 ns | 251 ns | 300 ns |
| vkCmdBeginRendering+End | 1 color rgba8 1024, clear/dontcare |  | 3081 ns (N=4096) | 3076 ns..3103 ns | 17.9 us | 3034 ns | 1112 ns |
| vkCmdBeginRendering+End | 3 color rgba8 1024, load/store |  | 489 ns (N=4096) | 189 ns..489 ns | -40 ns | 618 ns | 331 ns |
| vkCmdBeginRendering+End | 1 color rgba8 + depth d32 1024, clear/store |  | 3253 ns (N=4096) | 3189 ns..3307 ns | 7280 ns | 3249 ns | 1466 ns |
| vkCmdBeginRendering+End | 1 color rgba8 + depth, dontcare/store, +draw(3, half the target) | trivial | 3202 ns (N=4096) | 3197 ns..3203 ns | 4400 ns | 3207 ns | 427 ns |
| vkCmdBeginRenderPass+End | 1 color rgba8 1024, dontcare/store, render pass object |  | 222 ns (N=4096) | 91 ns..222 ns | -40 ns | 268 ns | 302 ns |
| vkCmdBeginRenderPass+End | 1 color rgba8 1024, clear/store, render pass object |  | 3071 ns (N=4096) | 2975 ns..3318 ns | 5540 ns | 3072 ns | 1228 ns |
| vkCmdBeginRendering+End | 4 color rgba8 1024, dontcare/dontcare |  | 622 ns (N=4096) | 244 ns..626 ns | -40 ns | 753 ns | 389 ns |
| vkCmdBeginRendering+End | 1 color rgba8 + depth d32 1024, load/store |  | 384 ns (N=4096) | 129 ns..384 ns | 40 ns | 388 ns | 292 ns |
| vkCmdBeginRenderPass+End | 1 color rgba8 1024, load/store, render pass object |  | 222 ns (N=4096) | 85 ns..222 ns | -40 ns | 269 ns | 300 ns |
| vkCmdBeginRendering+End | only depth d32 1024, load/store |  | 113 ns (N=4096) | 79 ns..268 ns | 40 ns | 125 ns | 232 ns |

## Other draws and dispatches

| command | variant | pipeline | GPU/cmd (N max) | p5..p95 | GPU at N=1 | slope | CPU record |
|---|---|---|---|---|---|---|---|
| vkCmdDrawIndexedIndirect | drawCount 4, 3 vertices each, half the target | trivial, blend off, depth off | 13.0 us (N=4096) | 12.9 us..13.0 us | 14.1 us | 13.0 us | 24 ns |
| vkCmdDrawIndirect | drawCount 64, 3 vertices each, half the target | trivial, blend off, depth off | 206.9 us (N=1024) | 206.8 us..207.1 us | 208.3 us | 206.9 us | 34 ns |
| vkCmdDrawIndexedIndirect | drawCount 4, 3 vertices each, 1px | trivial, blend off, depth off | 193 ns (N=4096) | 155 ns..291 ns | 3400 ns | 113 ns | 21 ns |
| vkCmdDrawIndirect | drawCount 64, 3 vertices each, 1px | trivial, blend off, depth off | 1331 ns (N=4096) | 1330 ns..1339 ns | 1720 ns | 1331 ns | 25 ns |
| vkCmdDrawIndirect | drawCount 4, 3 vertices each, 1px | trivial, blend off, depth off | 90 ns (N=4096) | 90 ns..91 ns | 640 ns | 90 ns | 22 ns |
| vkCmdDrawIndexedIndirect | drawCount 64, 3 vertices each, 1px | trivial, blend off, depth off | 1426 ns (N=4096) | 1426 ns..1434 ns | 1920 ns | 1427 ns | 24 ns |
| vkCmdDrawIndexedIndirect | drawCount 1, 3 vertices each, 1px | trivial, blend off, depth off | 24 ns (N=4096) | 24 ns..25 ns | 640 ns | 24 ns | 20 ns |
| vkCmdDrawIndexedIndirect | drawCount 1, 3 vertices each, half the target | trivial, blend off, depth off | 3200 ns (N=4096) | 3195 ns..3202 ns | 4560 ns | 3204 ns | 23 ns |
| vkCmdDrawIndirect | drawCount 16, 3 vertices each, 1px | trivial, blend off, depth off | 339 ns (N=4096) | 338 ns..339 ns | 880 ns | 339 ns | 22 ns |
| vkCmdDrawIndirect | drawCount 16, 3 vertices each, half the target | trivial, blend off, depth off | 51.7 us (N=4096) | 51.7 us..51.7 us | 52.9 us | 51.7 us | 25 ns |
| vkCmdDrawIndexedIndirect | drawCount 16, 3 vertices each, 1px | trivial, blend off, depth off | 359 ns (N=4096) | 358 ns..364 ns | 920 ns | 360 ns | 21 ns |
| vkCmdDrawIndexed | 3 vertices, 1px | trivial, blend off, depth off | 8.6 ns (N=4096) | 8.6 ns..8.7 ns | 600 ns | 8.7 ns | 17 ns |
| vkCmdDrawIndirect | drawCount 1, 3 vertices each, half the target | trivial, blend off, depth off | 3214 ns (N=4096) | 3209 ns..3220 ns | 4720 ns | 3219 ns | 24 ns |
| vkCmdDispatchIndirect | 64 groups of 64 | trivial | 50 ns (N=4096) | 49 ns..50 ns | 360 ns | 50 ns | 13 ns |
| vkCmdDrawIndexedIndirect | drawCount 16, 3 vertices each, half the target | trivial, blend off, depth off | 51.7 us (N=4096) | 51.7 us..51.8 us | 57.7 us | 51.7 us | 24 ns |
| vkCmdDrawIndirect | drawCount 4, 3 vertices each, half the target | trivial, blend off, depth off | 13.0 us (N=4096) | 13.0 us..13.0 us | 17.0 us | 13.0 us | 25 ns |
| vkCmdDrawIndexed | 98304 vertices, half the target | trivial, blend off, depth off | 19.0 us (N=4096) | 19.0 us..19.0 us | 23.3 us | 19.0 us | 20 ns |
| vkCmdDrawIndirect | drawCount 1, 3 vertices each, 1px | trivial, blend off, depth off | 36 ns (N=4096) | 35 ns..37 ns | 600 ns | 36 ns | 21 ns |
| vkCmdDrawIndexedIndirect | drawCount 64, 3 vertices each, half the target | trivial, blend off, depth off | 209.0 us (N=1024) | 208.9 us..209.1 us | 246.3 us | 209.0 us | 33 ns |

## Compound: a draw with the pipeline it runs (GPU ns per draw, at the largest N)

| pipeline | 3 vertices, 1px (vertex-bound) | 3 vertices, half the 1024x1024 target | 3072 vertices, 1px (vertex-bound) | 3072 vertices, half the 1024x1024 target | 98304 vertices, 1px (vertex-bound) | 98304 vertices, half the 1024x1024 target | 1048575 vertices, 1px (vertex-bound) | 1048575 vertices, half the 1024x1024 target |
|---|---|---|---|---|---|---|---|---|
| trivial, blend off, depth off | 21 ns | 3204 ns | 99 ns | 3942 ns | 3191 ns | 19.0 us | 34.2 us | 201.5 us |
| trivial, blend off, depth on | 34 ns | 3208 ns | 99 ns | 3947 ns | 3191 ns | 19.0 us | 34.1 us | 201.6 us |
| trivial, blend on, depth off | 14 ns | 6406 ns | 191 ns | 7907 ns | 3191 ns | 22.2 us | 34.1 us | 202.6 us |
| trivial, blend on, depth on | 19 ns | 7673 ns | 194 ns | 7915 ns | 3196 ns | 22.3 us | 34.2 us | 203.3 us |
| medium, blend off, depth off | 65 ns | 5676 ns | 125 ns | 7034 ns | 3191 ns | 20.3 us | 34.1 us | 202.5 us |
| medium, blend off, depth on | 14 ns | 5690 ns | 142 ns | 7082 ns | 3191 ns | 20.7 us | 34.1 us | 202.5 us |
| medium, blend on, depth off | 19 ns | 6969 ns | 191 ns | 8472 ns | 3191 ns | 19.7 us | 34.1 us | 203.6 us |
| medium, blend on, depth on | 73 ns | 6756 ns | 162 ns | 8501 ns | 3191 ns | 19.9 us | 34.1 us | 203.7 us |
| heavy, blend off, depth off | 17 ns | 135.7 us | 150 ns | 142.8 us | 3192 ns | 215.8 us | 34.1 us | 434.5 us |
| heavy, blend off, depth on | 32 ns | 133.5 us | 100 ns | 135.5 us | 3191 ns | 216.9 us | 34.2 us | 434.5 us |
| heavy, blend on, depth off | 18 ns | 135.8 us | 153 ns | 142.8 us | 3191 ns | 217.4 us | 34.1 us | 437.5 us |
| heavy, blend on, depth on | 14 ns | 127.7 us | 120 ns | 135.1 us | 3192 ns | 217.4 us | 34.1 us | 437.5 us |
| **median** | 19 ns | 6863 ns | 146 ns | 8193 ns | 3191 ns | 21.4 us | 34.1 us | 203.5 us |

Median over every draw case: 7790 ns.

## Compound: a dispatch with its pipeline (GPU ns per dispatch)

| pipeline | 1 groups of 64 | 64 groups of 64 | 1024 groups of 64 | 16384 groups of 64 |
|---|---|---|---|---|
| trivial | 7.2 ns | 62 ns | 602 ns | 9480 ns |
| medium | 11 ns | 102 ns | 615 ns | 9670 ns |
| heavy | 76 ns | 941 ns | 15.2 us | 241.1 us |
| **median** | 11 ns | 102 ns | 615 ns | 9670 ns |

Median over every dispatch case: 608 ns.

## Pairs, merges and reorders

| command | variant | pipeline | GPU/cmd (N max) | p5..p95 | GPU at N=1 | slope | CPU record |
|---|---|---|---|---|---|---|---|
| pair copy+copy | copy 4MiB; copy 4MiB (two calls, disjoint) |  | 17.1 us (N=4096) | 17.1 us..17.1 us | 20.3 us | 17.1 us | 405 ns |
| pair barrier+barrier | copy 256KiB; barrier t->t; barrier color->fragment (two calls) |  | 1761 ns (N=4096) | 1756 ns..1767 ns | 7880 ns | 1750 ns | 273 ns |
| pair barrier+barrier | idle: barrier t->t; barrier color->fragment (two calls) |  | 0.3 ns (N=4096) | 0.3 ns..0.3 ns | 1160 ns | 0.0 ns | 49 ns |
| pair barrier+barrier | copy 64B; barrier t->t; barrier color->fragment (two calls) |  | 1406 ns (N=4096) | 1403 ns..1415 ns | 1440 ns | 1403 ns | 94 ns |
| pair barrier+copy | copy 4KiB; barrier transfer->transfer |  | 1211 ns (N=4096) | 1211 ns..1220 ns | 5000 ns | 1184 ns | 216 ns |
| pair barrier+barrier | copy 4KiB; one barrier with both (merged) |  | 1306 ns (N=4096) | 1305 ns..1313 ns | 1840 ns | 1305 ns | 249 ns |
| pair clear+draw | pass(load op clear), no draw | trivial | 3107 ns (N=4096) | 3046 ns..3187 ns | 5920 ns | 3082 ns | 1178 ns |
| pair barrier+copy | copy 4MiB; barrier transfer->transfer |  | 9943 ns (N=4096) | 9934 ns..9950 ns | 11.8 us | 9922 ns | 217 ns |
| pair copy+copy | copy 64B; copy 64B (one call, two regions) |  | 146 ns (N=4096) | 139 ns..148 ns | -40 ns | 123 ns | 30 ns |
| reorder copies | copy A 4MiB; copy B 4MiB; barrier |  | 19.0 us (N=4096) | 19.0 us..19.0 us | 18.6 us | 19.0 us | 426 ns |
| pair barrier+barrier | copy 256KiB; one barrier with both (merged) |  | 1749 ns (N=4096) | 1744 ns..1755 ns | 4160 ns | 1754 ns | 249 ns |
| pair barrier+barrier | copy 64B; one barrier with both (merged) |  | 1402 ns (N=4096) | 1399 ns..1411 ns | 1400 ns | 1402 ns | 74 ns |
| pair copy+copy | copy 256KiB; copy 256KiB (one call, two regions) |  | 793 ns (N=4096) | 668 ns..878 ns | 1400 ns | 878 ns | 389 ns |
| pair clear+draw | clear-image + barriers + pass(load) + draw | trivial | 7816 ns (N=4096) | 7789 ns..7871 ns | 11.4 us | 7813 ns | 1665 ns |
| pair barrier+copy | copy 256KiB; barrier transfer->transfer |  | 1667 ns (N=4096) | 1661 ns..1680 ns | 4320 ns | 1672 ns | 216 ns |
| pair barrier+barrier | copy 4MiB; barrier t->t; barrier color->fragment (two calls) |  | 10.0 us (N=4096) | 10.0 us..10.0 us | 16.6 us | 10.0 us | 274 ns |
| reorder copies | copy A 4KiB; barrier; copy B 4KiB; barrier |  | 2428 ns (N=4096) | 2426 ns..2437 ns | 3120 ns | 2430 ns | 470 ns |
| pair barrier+barrier | idle: one barrier with both (merged) |  | 0.3 ns (N=4096) | 0.3 ns..0.3 ns | 1140 ns | 0.0 ns | 33 ns |
| reorder copies | copy A 4MiB; barrier; copy B 4MiB; barrier |  | 20.1 us (N=4096) | 20.1 us..20.1 us | 26.5 us | 20.1 us | 474 ns |
| reorder copies | copy A 4KiB; copy B 4KiB; barrier |  | 1224 ns (N=4096) | 1223 ns..1232 ns | 1600 ns | 1224 ns | 423 ns |
| pair copy+copy | copy 4MiB; copy 4MiB (one call, two regions) |  | 17.1 us (N=4096) | 17.1 us..17.1 us | 20.8 us | 17.1 us | 392 ns |
| pair clear+draw | pass(load) + vkCmdClearAttachments + draw | trivial | 7952 ns (N=4096) | 7944 ns..7962 ns | 12.2 us | 7917 ns | 1363 ns |
| pair clear+draw | pass(load op clear) + draw | trivial | 7968 ns (N=4096) | 7958 ns..7977 ns | 10.6 us | 7946 ns | 1363 ns |
| pair copy+copy | copy 64B; copy 64B (two calls, disjoint) |  | 160 ns (N=4096) | 149 ns..167 ns | -80 ns | 126 ns | 42 ns |
| reorder copies | copy A 64B; copy B 64B; barrier |  | 1360 ns (N=4096) | 1356 ns..1368 ns | 1240 ns | 1359 ns | 87 ns |
| pair copy+copy | copy 4KiB; copy 4KiB (two calls, disjoint) |  | 121 ns (N=4096) | 56 ns..121 ns | 400 ns | 145 ns | 402 ns |
| pair clear+draw | pass(dontcare) + draw | trivial | 3204 ns (N=4096) | 3198 ns..3205 ns | 4500 ns | 3208 ns | 422 ns |
| pair clear+draw | pass(load) + draw | trivial | 3253 ns (N=4096) | 3248 ns..3254 ns | 22.2 us | 3257 ns | 422 ns |
| pair barrier+copy | copy 64B; barrier transfer->transfer |  | 1292 ns (N=4096) | 1289 ns..1299 ns | 1360 ns | 1291 ns | 65 ns |
| reorder copies | copy A 256KiB; barrier; copy B 256KiB; barrier |  | 3237 ns (N=4096) | 3225 ns..3244 ns | 8060 ns | 3223 ns | 474 ns |
| reorder copies | copy A 256KiB; copy B 256KiB; barrier |  | 2224 ns (N=4096) | 2218 ns..2239 ns | 3800 ns | 2214 ns | 423 ns |
| pair barrier+barrier | copy 4MiB; one barrier with both (merged) |  | 10.0 us (N=4096) | 10.0 us..10.0 us | 18.7 us | 10.0 us | 248 ns |
| reorder copies | copy A 64B; barrier; copy B 64B; barrier |  | 2590 ns (N=4096) | 2585 ns..2601 ns | 3320 ns | 2589 ns | 176 ns |
| pair barrier+barrier | copy 4KiB; barrier t->t; barrier color->fragment (two calls) |  | 1306 ns (N=4096) | 1305 ns..1314 ns | 1840 ns | 1305 ns | 273 ns |
| pair copy+copy | copy 256KiB; copy 256KiB (two calls, disjoint) |  | 739 ns (N=4096) | 676 ns..779 ns | 1800 ns | 744 ns | 404 ns |
| pair copy+copy | copy 4KiB; copy 4KiB (one call, two regions) |  | 121 ns (N=4096) | 56 ns..121 ns | 400 ns | 143 ns | 388 ns |

## CPU time (no GPU timestamps)

| call | variant | n | median | p5..p95 |
|---|---|---|---|---|
| vkQueueSubmit | 1 command buffers empty | 1 | 6443 ns | 6302 ns..6610 ns |
| vkQueueSubmit | 2 command buffers empty | 2 | 7263 ns | 7118 ns..7532 ns |
| vkQueueSubmit | 4 command buffers empty | 4 | 8697 ns | 8648 ns..8945 ns |
| vkQueueSubmit | 8 command buffers empty | 8 | 11.6 us | 11.5 us..11.8 us |
| vkQueueSubmit | 16 command buffers empty | 16 | 17.8 us | 17.6 us..18.3 us |
| vkQueueSubmit | 32 command buffers empty | 32 | 30.9 us | 30.7 us..31.6 us |
| vkQueueSubmit | 64 command buffers empty | 64 | 58.8 us | 58.3 us..59.5 us |
| vkQueueSubmit | 1 command buffers fill64 | 1 | 6500 ns | 6386 ns..6748 ns |
| vkQueueSubmit | 2 command buffers fill64 | 2 | 7222 ns | 7132 ns..7429 ns |
| vkQueueSubmit | 4 command buffers fill64 | 4 | 8794 ns | 8681 ns..9632 ns |
| vkQueueSubmit | 8 command buffers fill64 | 8 | 11.7 us | 11.6 us..12.0 us |
| vkQueueSubmit | 16 command buffers fill64 | 16 | 18.3 us | 18.1 us..18.6 us |
| vkQueueSubmit | 32 command buffers fill64 | 32 | 31.3 us | 31.0 us..32.6 us |
| vkQueueSubmit | 64 command buffers fill64 | 64 | 58.9 us | 58.5 us..61.8 us |
| vkQueueSubmit2 | 1 command buffers empty | 1 | 6450 ns | 6342 ns..6678 ns |
| vkQueueSubmit2 | 2 command buffers empty | 2 | 7208 ns | 7119 ns..7599 ns |
| vkQueueSubmit2 | 4 command buffers empty | 4 | 8719 ns | 8661 ns..8902 ns |
| vkQueueSubmit2 | 8 command buffers empty | 8 | 11.6 us | 11.5 us..11.7 us |
| vkQueueSubmit2 | 16 command buffers empty | 16 | 18.0 us | 17.6 us..18.8 us |
| vkQueueSubmit2 | 32 command buffers empty | 32 | 31.2 us | 30.9 us..32.7 us |
| vkQueueSubmit2 | 64 command buffers empty | 64 | 58.4 us | 58.0 us..60.2 us |
| vkQueueSubmit2 | 1 command buffers fill64 | 1 | 6391 ns | 6337 ns..6607 ns |
| vkQueueSubmit2 | 2 command buffers fill64 | 2 | 7192 ns | 7106 ns..7707 ns |
| vkQueueSubmit2 | 4 command buffers fill64 | 4 | 8807 ns | 8689 ns..9386 ns |
| vkQueueSubmit2 | 8 command buffers fill64 | 8 | 11.6 us | 11.5 us..11.8 us |
| vkQueueSubmit2 | 16 command buffers fill64 | 16 | 18.2 us | 18.1 us..18.5 us |
| vkQueueSubmit2 | 32 command buffers fill64 | 32 | 31.2 us | 31.1 us..31.5 us |
| vkQueueSubmit2 | 64 command buffers fill64 | 64 | 58.7 us | 58.5 us..60.1 us |
| vkQueueSubmit2 | 1 command buffer empty, timeline signal | 1 | 6910 ns | 6500 ns..7087 ns |
| vkWaitForFences | signaled fence | 1 | 857 ns | 853 ns..874 ns |
| vkGetFenceStatus | signaled fence | 1 | 814 ns | 810 ns..836 ns |
| vkResetFences | unsignaled fence | 1 | 727 ns | 720 ns..730 ns |
| vkGetSemaphoreCounterValue | timeline | 1 | 754 ns | 752 ns..756 ns |
| vkWaitSemaphores | value reached | 1 | 904 ns | 901 ns..929 ns |
| vkSignalSemaphore | host signal | 1 | 1026 ns | 1018 ns..1076 ns |
| vkWaitForFences | submit+wait round trip | 1 | 60.4 us | 60.0 us..61.1 us |
| vkWaitSemaphores | submit+wait round trip | 1 | 62.0 us | 61.4 us..62.7 us |
| vkQueueWaitIdle | submit+wait round trip | 1 | 61.2 us | 60.8 us..63.8 us |
