
## Sync

| command | variant | pipeline | GPU/cmd (N max) | p5..p95 | GPU at N=1 | slope | CPU record |
|---|---|---|---|---|---|---|---|
| vkCmdPipelineBarrier2 | memory transfer->fragment, sync2 |  | 0.6 ns (N=4096) | 0.6 ns..0.6 ns | 1120 ns | 0.0 ns | 54 ns |
| vkCmdPipelineBarrier | image 1024 rgba8 undefined->color-attachment (discard), sync1 |  | 5884 ns (N=4096) | 5239 ns..6294 ns | 16.6 us | 5346 ns | 4154 ns |
| vkCmdPipelineBarrier | image 4096 rgba8 transfer-dst<->transfer-src, sync1 |  | 0.6 ns (N=4096) | 0.5 ns..0.6 ns | 1360 ns | 0.0 ns | 382 ns |
| vkCmdPipelineBarrier | image 4096 rgba8 transfer-dst<->general, sync1 |  | 0.6 ns (N=4096) | 0.6 ns..0.6 ns | 1120 ns | 0.0 ns | 477 ns |
| vkCmdPipelineBarrier | image 1024 d32 depth-attachment<->shader-read, sync1 |  | 0.5 ns (N=4096) | 0.5 ns..0.5 ns | 1280 ns | 0.0 ns | 150 ns |
| vkCmdSetEvent/vkCmdWaitEvents | set+wait+reset, transfer->transfer, sync1 |  | 5018 ns (N=4096) | 5014 ns..5019 ns | 6160 ns | 5016 ns | 444 ns |
| vkCmdPipelineBarrier | buffer 256B transfer->transfer, sync1 |  | 0.6 ns (N=4096) | 0.5 ns..0.6 ns | 1920 ns | 0.0 ns | 108 ns |
| vkCmdSetEvent/vkCmdWaitEvents | set+wait, transfer->transfer, sync1 |  | 2993 ns (N=4096) | 2664 ns..3387 ns | 2640 ns | 2756 ns | 373 ns |
| vkCmdPipelineBarrier2 | image 1024 rgba8 color-attachment<->shader-read, sync2 |  | 3206 ns (N=4096) | 3159 ns..3265 ns | 5880 ns | 3182 ns | 4041 ns |
| vkCmdPipelineBarrier2 | image 1024 d32 depth-attachment<->shader-read, sync2 |  | 0.5 ns (N=4096) | 0.5 ns..0.5 ns | 1120 ns | 0.0 ns | 78 ns |
| vkCmdPipelineBarrier | memory compute->compute (same stage), sync1 |  | 0.6 ns (N=4096) | 0.6 ns..0.6 ns | 2560 ns | 0.0 ns | 98 ns |
| vkCmdPipelineBarrier2 | execution only all->all, sync2 |  | 0.0 ns (N=4096) | 0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 39 ns |
| vkCmdSetEvent2/vkCmdWaitEvents2 | reset, transfer->transfer, sync2 |  | 1320 ns (N=4096) | 1317 ns..1320 ns | 1120 ns | 1317 ns | 64 ns |
| vkCmdSetEvent2/vkCmdWaitEvents2 | set+wait+reset, transfer->transfer, sync2 |  | 5016 ns (N=4096) | 5012 ns..5018 ns | 2640 ns | 5013 ns | 295 ns |
| vkCmdSetEvent2/vkCmdWaitEvents2 | set, transfer->transfer, sync2 |  | 1320 ns (N=4096) | 1318 ns..1320 ns | 1600 ns | 1317 ns | 74 ns |
| vkCmdPipelineBarrier | memory transfer->fragment, sync1 |  | 0.6 ns (N=4096) | 0.6 ns..0.6 ns | 1120 ns | 0.0 ns | 100 ns |
| vkCmdPipelineBarrier2 | image 4096 rgba8 transfer-dst<->general, sync2 |  | 0.6 ns (N=4096) | 0.6 ns..0.7 ns | 1280 ns | 0.0 ns | 377 ns |
| vkCmdPipelineBarrier2 | 2 buffer barriers 256B transfer->transfer in one call, sync2 |  | 0.6 ns (N=4096) | 0.5 ns..0.6 ns | 1120 ns | 0.3 ns | 61 ns |
| vkCmdPipelineBarrier2 | 4 buffer barriers 256B transfer->transfer in one call, sync2 |  | 0.6 ns (N=4096) | 0.6 ns..0.7 ns | 1120 ns | 0.0 ns | 64 ns |
| vkCmdPipelineBarrier2 | 16 buffer barriers 256B transfer->transfer in one call, sync2 |  | 0.6 ns (N=4096) | 0.6 ns..0.6 ns | 1120 ns | 0.0 ns | 78 ns |
| vkCmdPipelineBarrier | buffer 64MiB transfer->compute, sync1 |  | 0.6 ns (N=4096) | 0.5 ns..0.6 ns | 2240 ns | 0.0 ns | 104 ns |
| vkCmdPipelineBarrier2 | 1 image barriers 1024 rgba8 color-attachment<->shader-read in one call, sync2 |  | 3222 ns (N=4096) | 3168 ns..3252 ns | 5840 ns | 3202 ns | 3986 ns |
| vkCmdSetEvent2/vkCmdWaitEvents2 | set+wait, transfer->transfer, sync2 |  | 2789 ns (N=4096) | 2655 ns..2794 ns | 2160 ns | 2482 ns | 231 ns |
| vkCmdPipelineBarrier | memory all->all, sync1 |  | 0.7 ns (N=4096) | 0.7 ns..0.7 ns | 1120 ns | 0.0 ns | 106 ns |
| vkCmdPipelineBarrier | execution only all->all, sync1 |  | 0.0 ns (N=4096) | 0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 85 ns |
| vkCmdPipelineBarrier2 | image 1024 rgba8 undefined->color-attachment (discard), sync2 |  | 5888 ns (N=4096) | 4205 ns..6376 ns | 8560 ns | 5351 ns | 4129 ns |
| vkCmdPipelineBarrier2 | 2 image barriers 1024 rgba8 color-attachment<->shader-read in one call, sync2 |  | 5208 ns (N=4096) | 4689 ns..5753 ns | 22.1 us | 4757 ns | 6086 ns |
| vkCmdPipelineBarrier2 | image 4096 rgba8 transfer-dst<->transfer-src, sync2 |  | 0.6 ns (N=4096) | 0.5 ns..0.6 ns | 1120 ns | 0.0 ns | 307 ns |
| vkCmdPipelineBarrier2 | buffer 64MiB transfer->transfer, sync2 |  | 0.6 ns (N=4096) | 0.6 ns..0.6 ns | 2240 ns | 0.0 ns | 53 ns |
| vkCmdPipelineBarrier | memory color-attachment->fragment, sync1 |  | 0.5 ns (N=4096) | 0.5 ns..0.5 ns | 1040 ns | 0.0 ns | 102 ns |
| vkCmdPipelineBarrier2 | 8 buffer barriers 256B transfer->transfer in one call, sync2 |  | 0.6 ns (N=4096) | 0.6 ns..0.7 ns | 1040 ns | 0.0 ns | 69 ns |
| vkCmdPipelineBarrier2 | memory compute->indirect+vertex-input, sync2 |  | 0.6 ns (N=4096) | 0.6 ns..0.6 ns | 1120 ns | 0.0 ns | 66 ns |
| vkCmdPipelineBarrier2 | memory color-attachment->fragment, sync2 |  | 0.5 ns (N=4096) | 0.5 ns..0.5 ns | 1120 ns | 0.0 ns | 55 ns |
| vkCmdPipelineBarrier2 | 1 buffer barriers 256B transfer->transfer in one call, sync2 |  | 0.6 ns (N=4096) | 0.6 ns..0.6 ns | 1120 ns | 0.0 ns | 58 ns |
| vkCmdPipelineBarrier | buffer 64MiB transfer->transfer, sync1 |  | 0.6 ns (N=4096) | 0.5 ns..0.6 ns | 1040 ns | 0.3 ns | 108 ns |
| vkCmdPipelineBarrier2 | memory transfer->transfer (same stage), sync2 |  | 0.6 ns (N=4096) | 0.6 ns..0.6 ns | 1520 ns | 0.0 ns | 65 ns |
| vkCmdSetEvent/vkCmdWaitEvents | reset, transfer->transfer, sync1 |  | 1320 ns (N=4096) | 1318 ns..1320 ns | 1760 ns | 1317 ns | 60 ns |
| vkCmdPipelineBarrier2 | buffer 256B transfer->transfer, sync2 |  | 0.6 ns (N=4096) | 0.5 ns..0.6 ns | 1280 ns | 0.0 ns | 65 ns |
| vkCmdPipelineBarrier2 | memory compute->compute (same stage), sync2 |  | 0.6 ns (N=4096) | 0.4 ns..0.6 ns | 1120 ns | 0.0 ns | 56 ns |
| vkCmdSetEvent/vkCmdWaitEvents | set, transfer->transfer, sync1 |  | 1320 ns (N=4096) | 1317 ns..1320 ns | 2400 ns | 1317 ns | 87 ns |
| vkCmdPipelineBarrier | memory transfer->transfer (same stage), sync1 |  | 0.6 ns (N=4096) | 0.6 ns..0.6 ns | 1120 ns | 0.0 ns | 102 ns |
| vkCmdPipelineBarrier2 | buffer 64MiB transfer->compute, sync2 |  | 0.6 ns (N=4096) | 0.6 ns..0.6 ns | 1120 ns | 0.0 ns | 54 ns |
| vkCmdPipelineBarrier | image 1024 rgba8 color-attachment<->shader-read, sync1 |  | 3187 ns (N=4096) | 3164 ns..3262 ns | 15.2 us | 3157 ns | 4040 ns |
| vkCmdPipelineBarrier2 | 4 image barriers 1024 rgba8 color-attachment<->shader-read in one call, sync2 |  | 6562 ns (N=4096) | 6158 ns..6627 ns | 36.4 us | 4477 ns | 8832 ns |
| vkCmdPipelineBarrier2 | memory all->all, sync2 |  | 0.7 ns (N=4096) | 0.7 ns..0.7 ns | 1120 ns | 0.0 ns | 64 ns |
| vkCmdPipelineBarrier | memory compute->indirect+vertex-input, sync1 |  | 0.6 ns (N=4096) | 0.6 ns..0.6 ns | 1120 ns | 0.0 ns | 106 ns |

## Copies

| command | variant | pipeline | GPU/cmd (N max) | p5..p95 | GPU at N=1 | slope | CPU record |
|---|---|---|---|---|---|---|---|
| vkCmdCopyBufferToImage | buffer->image rgba8 16x16 (1KiB), src host-visible |  | 4398 ns (N=4096) | 3989 ns..4535 ns | 7280 ns | 4318 ns | 5065 ns |
| vkCmdCopyBufferToImage | buffer->image rgba8 256x256 (256KiB), src host-visible |  | 14.1 us (N=4096) | 13.8 us..14.4 us | 47.2 us | 12.9 us | 5252 ns |
| vkCmdCopyBufferToImage | buffer->image rgba8 64x64 (16KiB), src device-local |  | 5967 ns (N=4096) | 5558 ns..6281 ns | 19.7 us | 5403 ns | 5244 ns |
| vkCmdCopyBufferToImage | buffer->image rgba8 64x64 (16KiB), src host-visible |  | 5960 ns (N=4096) | 4357 ns..6251 ns | 19.7 us | 5408 ns | 5248 ns |
| vkCmdCopyBuffer | buffer->buffer 1KiB, src device-local |  | 4802 ns (N=4096) | 4583 ns..4857 ns | 18.1 us | 4744 ns | 4744 ns |
| vkCmdCopyBuffer | buffer->buffer 256KiB, src host-visible |  | 62.3 us (N=4096) | 61.7 us..62.6 us | 180.4 us | 62.7 us | 4757 ns |
| vkCmdCopyBufferToImage | buffer->image rgba8 4096x4096 (64MiB), src host-visible |  | 14.83 ms (N=16) | 14.83 ms..14.90 ms | 14.86 ms | 14.83 ms | 7282 ns |
| vkCmdCopyBuffer | buffer->buffer 4MiB, src device-local |  | 1.00 ms (N=256) | 1.00 ms..1.03 ms | 1.06 ms | 1.00 ms | 5480 ns |
| vkCmdCopyBufferToImage | buffer->image rgba8 4096x4096 (64MiB), src device-local |  | 14.68 ms (N=16) | 14.66 ms..14.79 ms | 14.68 ms | 14.68 ms | 7293 ns |
| vkCmdCopyBuffer | buffer->buffer 64MiB, src device-local |  | 18.64 ms (N=4) | 18.61 ms..19.04 ms | 19.05 ms | 18.64 ms | 19.9 us |
| vkCmdCopyBuffer | buffer->buffer 64MiB, src host-visible |  | 17.39 ms (N=16) | 17.38 ms..18.97 ms | 17.46 ms | 17.39 ms | 15.6 us |
| vkCmdCopyBuffer | buffer->buffer 1KiB, src host-visible |  | 4774 ns (N=4096) | 4341 ns..4857 ns | 7360 ns | 4698 ns | 4744 ns |
| vkCmdCopyBuffer | buffer->buffer 16KiB, src device-local |  | 7213 ns (N=4096) | 5919 ns..7500 ns | 26.4 us | 4809 ns | 4707 ns |
| vkCmdCopyBufferToImage | buffer->image rgba8 256x256 (256KiB), src device-local |  | 14.1 us (N=4096) | 13.4 us..14.4 us | 45.0 us | 13.0 us | 5250 ns |
| vkCmdCopyBuffer | buffer->buffer 4MiB, src host-visible |  | 970.3 us (N=256) | 969.3 us..1.01 ms | 1.08 ms | 970.2 us | 5518 ns |
| vkCmdCopyBufferToImage | buffer->image rgba8 16x16 (1KiB), src device-local |  | 4406 ns (N=4096) | 4030 ns..4531 ns | 7200 ns | 4324 ns | 5187 ns |
| vkCmdCopyBufferToImage | buffer->image rgba8 1024x1024 (4MiB), src host-visible |  | 831.1 us (N=256) | 830.5 us..874.9 us | 939.2 us | 831.1 us | 5413 ns |
| vkCmdCopyBufferToImage | buffer->image rgba8 4x4 (64B), src host-visible |  | 4003 ns (N=4096) | 3587 ns..4061 ns | 17.6 us | 3957 ns | 4655 ns |
| vkCmdCopyBufferToImage | buffer->image rgba8 4x4 (64B), src device-local |  | 3981 ns (N=4096) | 3576 ns..4084 ns | 6960 ns | 3927 ns | 4625 ns |
| vkCmdCopyBuffer | buffer->buffer 64B, src host-visible |  | 4005 ns (N=4096) | 3590 ns..4088 ns | 7040 ns | 3968 ns | 4654 ns |
| vkCmdCopyBufferToImage | buffer->image rgba8 1024x1024 (4MiB), src device-local |  | 791.9 us (N=256) | 791.5 us..792.8 us | 848.8 us | 791.6 us | 5440 ns |
| vkCmdCopyBuffer | buffer->buffer 256KiB, src device-local |  | 61.9 us (N=4096) | 61.1 us..62.3 us | 180.6 us | 62.3 us | 4773 ns |
| vkCmdCopyBuffer | buffer->buffer 16KiB, src host-visible |  | 7214 ns (N=4096) | 5894 ns..7512 ns | 10.4 us | 4816 ns | 4752 ns |
| vkCmdCopyBuffer | buffer->buffer 64B, src device-local |  | 4003 ns (N=4096) | 3575 ns..4085 ns | 6800 ns | 3964 ns | 4735 ns |

## Clears and blits

| command | variant | pipeline | GPU/cmd (N max) | p5..p95 | GPU at N=1 | slope | CPU record |
|---|---|---|---|---|---|---|---|
| vkCmdClearAttachments | color rgba8, 64x64 rect, in pass |  | 5006 ns (N=4096) | 4884 ns..5589 ns | 5800 ns | 4587 ns | 2332 ns |
| vkCmdClearAttachments | color rgba8, full 1024x1024, in pass |  | 278.6 us (N=256) | 278.1 us..279.6 us | 337.2 us | 278.5 us | 2337 ns |
| vkCmdClearColorImage | color rgba8 256x256 |  | 12.9 us (N=4096) | 11.7 us..13.3 us | 30.7 us | 12.8 us | 2779 ns |
| vkCmdBlitImage | rgba32f 1024->1024 (unscaled), linear |  | 3.43 ms (N=64) | 3.43 ms..3.45 ms | 3.49 ms | 3.43 ms | 4309 ns |
| vkCmdClearColorImage | color rgba16f 1024x1024 |  | 645.4 us (N=256) | 645.0 us..665.4 us | 694.8 us | 645.3 us | 2819 ns |
| vkCmdBlitImage | rgba16f 1024->512 (scaled), linear |  | 875.7 us (N=256) | 875.4 us..883.6 us | 943.4 us | 875.7 us | 4008 ns |
| vkCmdClearColorImage | color rgba8 4096x4096 |  | 5.77 ms (N=16) | 5.76 ms..5.80 ms | 5.79 ms | 5.77 ms | 3870 ns |
| vkCmdBlitImage | rgba32f 1024->512 (scaled), linear |  | 1.86 ms (N=64) | 1.86 ms..1.86 ms | 1.94 ms | 1.86 ms | 4249 ns |
| vkCmdClearColorImage | color rgba32f 1024x1024 |  | 1.40 ms (N=64) | 1.40 ms..1.43 ms | 1.83 ms | 1.40 ms | 3009 ns |
| vkCmdClearColorImage | color rgba8 1024x1024 |  | 275.2 us (N=256) | 274.9 us..275.9 us | 331.7 us | 275.1 us | 2800 ns |
| vkCmdBlitImage | rgba8 1024->512 (scaled), nearest |  | 385.4 us (N=256) | 385.2 us..391.8 us | 450.3 us | 385.2 us | 3989 ns |
| vkCmdBlitImage | rgba16f 1024->1024 (unscaled), linear |  | 1.60 ms (N=64) | 1.60 ms..1.60 ms | 1.66 ms | 1.60 ms | 4183 ns |
| vkCmdBlitImage | rgba8 1024->1024 (unscaled), linear |  | 732.6 us (N=256) | 732.3 us..739.8 us | 823.4 us | 732.6 us | 4002 ns |
| vkCmdBlitImage | rgba8 1024->512 (scaled), linear |  | 385.3 us (N=256) | 385.2 us..387.8 us | 426.9 us | 385.2 us | 3979 ns |
| vkCmdClearDepthStencilImage | depth d32 1024x1024 |  | 275.3 us (N=256) | 275.0 us..277.2 us | 458.6 us | 275.1 us | 2093 ns |
| vkCmdClearAttachments | depth d32, full 1024x1024, in pass |  | 275.4 us (N=1024) | 275.3 us..280.9 us | 330.1 us | 275.4 us | 2033 ns |
| vkCmdBlitImage | rgba8->rgba16f 1024->1024 (format conversion), linear |  | 1.21 ms (N=64) | 1.21 ms..1.24 ms | 1.26 ms | 1.21 ms | 4220 ns |

## Binds and dynamic state (alone, and with a 3-vertex draw in one pixel)

| command | variant | pipeline | GPU/cmd (N max) | p5..p95 | GPU at N=1 | slope | CPU record |
|---|---|---|---|---|---|---|---|
| vkCmdBindIndexBuffer | uint32, alternate offsets | trivial | -0.1 ns (N=4096) | -0.1 ns..-0.1 ns | -160 ns | - | 30 ns |
| vkCmdDispatch | 1 group, alone (the +dispatch baseline) | trivial | 759 ns (N=4096) | 757 ns..759 ns | 5200 ns | 754 ns | 136 ns |
| vkCmdBindDescriptorSets | 1 set(s), alternate two groups | trivial | -0.1 ns (N=4096) | -0.1 ns..-0.1 ns | -160 ns | - | 61 ns |
| vkCmdDraw | 3 vertices, 1px, alone (the +draw baseline) | trivial dynamic | 161 ns (N=4096) | 160 ns..162 ns | 14.8 us | 158 ns | 202 ns |
| vkCmdBindPipeline | graphics, switch shaders trivial<->medium, +draw(3, 1px) | trivial|medium | 1921 ns (N=4096) | 1883 ns..1925 ns | 14.8 us | 1922 ns | 1997 ns |
| vkCmdBindPipeline | graphics, switch state blend off<->on | trivial | -0.1 ns (N=4096) | -0.1 ns..-0.1 ns | -320 ns | - | 549 ns |
| vkCmdSetScissor | alternate values | trivial dynamic | -0.1 ns (N=4096) | -0.1 ns..-0.1 ns | -160 ns | - | 68 ns |
| vkCmdSetDepthBias | alternate values | trivial dynamic | -0.1 ns (N=4096) | -0.1 ns..-0.1 ns | -160 ns | - | 46 ns |
| vkCmdSetCullMode | alternate values | trivial dynamic | -0.1 ns (N=4096) | -0.1 ns..-0.1 ns | -400 ns | - | 24 ns |
| vkCmdSetViewport | alternate values, +draw(3, 1px) | trivial dynamic | 593 ns (N=4096) | 592 ns..595 ns | 14.8 us | 590 ns | 535 ns |
| vkCmdSetStencilReference | alternate values | trivial dynamic | -0.1 ns (N=4096) | -0.1 ns..-0.1 ns | -160 ns | - | 32 ns |
| vkCmdSetFrontFace | alternate values, +draw(3, 1px) | trivial dynamic | 209 ns (N=4096) | 207 ns..209 ns | 14.6 us | 206 ns | 261 ns |
| vkCmdPushDescriptorSetKHR | 1 UBO, alternate offsets | trivial | -0.1 ns (N=4096) | -0.1 ns..-0.1 ns | -400 ns | - | 360 ns |
| vkCmdBindPipeline | graphics, switch shaders trivial<->medium | trivial|medium | -0.1 ns (N=4096) | -0.1 ns..-0.1 ns | -160 ns | - | 553 ns |
| vkCmdBindDescriptorSets | 3 set(s), alternate two groups, +draw(3, 1px) | trivial | 543 ns (N=4096) | 542 ns..545 ns | 14.8 us | 539 ns | 930 ns |
| vkCmdDraw | 3 vertices, 1px, alone (the +draw baseline) | trivial | 162 ns (N=4096) | 160 ns..162 ns | 14.8 us | 158 ns | 203 ns |
| vkCmdSetDepthCompareOp | alternate values | trivial dynamic | -0.1 ns (N=4096) | -0.1 ns..-0.1 ns | -400 ns | - | 25 ns |
| vkCmdBindDescriptorSets | 1 set, one dynamic UBO offset, alternate offsets | trivial | -0.1 ns (N=4096) | -0.1 ns..-0.1 ns | -160 ns | - | 68 ns |
| vkCmdPushConstants | 4 B | trivial | -0.1 ns (N=4096) | -0.1 ns..-0.1 ns | -160 ns | - | 57 ns |
| vkCmdBindDescriptorSets | 4 set(s), alternate two groups, +draw(3, 1px) | trivial | 544 ns (N=4096) | 542 ns..545 ns | 5840 ns | 540 ns | 941 ns |
| vkCmdSetDepthTestEnable | alternate values, +draw(3, 1px) | trivial dynamic | 239 ns (N=4096) | 237 ns..239 ns | 5720 ns | 235 ns | 305 ns |
| vkCmdSetViewport | alternate values | trivial dynamic | -0.1 ns (N=4096) | -0.1 ns..-0.1 ns | -160 ns | - | 70 ns |
| vkCmdBindDescriptorSets | 2 set(s), alternate two groups | trivial | -0.1 ns (N=4096) | -0.1 ns..-0.1 ns | -400 ns | - | 77 ns |
| vkCmdBindDescriptorSets | 4 set(s), alternate two groups | trivial | -0.1 ns (N=4096) | -0.1 ns..-0.1 ns | -160 ns | - | 110 ns |
| vkCmdBindPipeline | compute, same pipeline again | trivial | 0.0 ns (N=4096) | 0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 24 ns |
| vkCmdSetDepthTestEnable | alternate values | trivial dynamic | -0.1 ns (N=4096) | -0.1 ns..-0.1 ns | -160 ns | - | 25 ns |
| vkCmdBindPipeline | graphics, same pipeline again | trivial | -0.1 ns (N=4096) | -0.1 ns..-0.1 ns | -240 ns | - | 540 ns |
| vkCmdBindVertexBuffers | 1 binding, alternate buffers, +draw(3, 1px) | trivial | 161 ns (N=4096) | 160 ns..163 ns | 14.7 us | 157 ns | 226 ns |
| vkCmdSetDepthWriteEnable | alternate values | trivial dynamic | -0.1 ns (N=4096) | -0.1 ns..-0.1 ns | -160 ns | - | 25 ns |
| vkCmdBindDescriptorSets | compute, 1 set, alternate | trivial | 0.0 ns (N=4096) | 0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 60 ns |
| vkCmdPushConstants | 64 B | trivial | -0.1 ns (N=4096) | -0.1 ns..-0.1 ns | -160 ns | - | 61 ns |
| vkCmdSetScissor | alternate values, +draw(3, 1px) | trivial dynamic | 594 ns (N=4096) | 592 ns..597 ns | 14.7 us | 590 ns | 525 ns |
| vkCmdSetStencilReference | alternate values, +draw(3, 1px) | trivial dynamic | 474 ns (N=4096) | 472 ns..475 ns | 5840 ns | 470 ns | 256 ns |
| vkCmdBindDescriptorSets | 1 set(s), alternate two groups, +draw(3, 1px) | trivial | 543 ns (N=4096) | 542 ns..546 ns | 5800 ns | 540 ns | 888 ns |
| vkCmdBindDescriptorSets | compute, 1 set, alternate, +dispatch(1) | trivial | 1086 ns (N=4096) | 1081 ns..1090 ns | 13.0 us | 1083 ns | 589 ns |
| vkCmdBindPipeline | graphics, switch state blend off<->on, +draw(3, 1px) | trivial | 1837 ns (N=4096) | 1804 ns..1841 ns | 14.8 us | 1836 ns | 1703 ns |
| vkCmdPushDescriptorSetKHR | 1 UBO, alternate offsets, +draw(3, 1px) | trivial | 544 ns (N=4096) | 542 ns..546 ns | 5760 ns | 541 ns | 1230 ns |
| vkCmdSetCullMode | alternate values, +draw(3, 1px) | trivial dynamic | 209 ns (N=4096) | 207 ns..209 ns | 12.7 us | 206 ns | 261 ns |
| vkCmdPushConstants | 16 B | trivial | -0.1 ns (N=4096) | -0.1 ns..-0.1 ns | -160 ns | - | 54 ns |
| vkCmdBindPipeline | compute, same pipeline again, +dispatch(1) | trivial | 759 ns (N=4096) | 757 ns..759 ns | 5200 ns | 754 ns | 142 ns |
| vkCmdBindVertexBuffers | 1 binding, alternate buffers | trivial | -0.1 ns (N=4096) | -0.1 ns..-0.1 ns | -240 ns | - | 44 ns |
| vkCmdBindDescriptorSets | 1 set, one dynamic UBO offset, alternate offsets, +draw(3, 1px) | trivial | 544 ns (N=4096) | 542 ns..546 ns | 14.7 us | 540 ns | 887 ns |
| vkCmdPushConstants | 128 B | trivial | -0.1 ns (N=4096) | -0.1 ns..-0.1 ns | -160 ns | - | 68 ns |
| vkCmdPushConstants | 128 B, +draw(3, 1px) | trivial | 543 ns (N=4096) | 540 ns..545 ns | 14.8 us | 539 ns | 737 ns |
| vkCmdBindDescriptorSets | 2 set(s), alternate two groups, +draw(3, 1px) | trivial | 544 ns (N=4096) | 542 ns..546 ns | 14.7 us | 541 ns | 907 ns |
| vkCmdBindPipeline | compute, switch trivial<->medium, +dispatch(1) | trivial|medium | 3789 ns (N=4096) | 3786 ns..3796 ns | 13.0 us | 3788 ns | 710 ns |
| vkCmdBindIndexBuffer | uint32, alternate offsets, +draw(3, 1px) | trivial | 205 ns (N=4096) | 204 ns..206 ns | 7680 ns | 202 ns | 288 ns |
| vkCmdSetBlendConstants | alternate values | trivial dynamic | -0.1 ns (N=4096) | -0.1 ns..-0.1 ns | -160 ns | - | 45 ns |
| vkCmdPushConstants | 16 B, +draw(3, 1px) | trivial | 542 ns (N=4096) | 540 ns..544 ns | 5840 ns | 539 ns | 724 ns |
| vkCmdSetFrontFace | alternate values | trivial dynamic | -0.1 ns (N=4096) | -0.1 ns..-0.1 ns | -160 ns | - | 24 ns |
| vkCmdPushConstants | 64 B, +draw(3, 1px) | trivial | 543 ns (N=4096) | 540 ns..544 ns | 14.7 us | 540 ns | 732 ns |
| vkCmdSetDepthCompareOp | alternate values, +draw(3, 1px) | trivial dynamic | 202 ns (N=4096) | 200 ns..202 ns | 5760 ns | 199 ns | 304 ns |
| vkCmdBindPipeline | graphics, same pipeline again, +draw(3, 1px) | trivial | 160 ns (N=4096) | 160 ns..162 ns | 5760 ns | 157 ns | 807 ns |
| vkCmdSetDepthWriteEnable | alternate values, +draw(3, 1px) | trivial dynamic | 202 ns (N=4096) | 200 ns..202 ns | 5680 ns | 199 ns | 304 ns |
| vkCmdBindPipeline | compute, switch trivial<->medium | trivial|medium | 0.0 ns (N=4096) | 0.0 ns..0.0 ns | 0.0 ns | 0.0 ns | 31 ns |
| vkCmdBindPipeline | graphics, switch state depth off<->on, +draw(3, 1px) | trivial | 1877 ns (N=4096) | 1875 ns..1879 ns | 5680 ns | 1877 ns | 1694 ns |
| vkCmdBindDescriptorSets | 3 set(s), alternate two groups | trivial | -0.1 ns (N=4096) | -0.1 ns..-0.1 ns | -400 ns | - | 94 ns |
| vkCmdSetBlendConstants | alternate values, +draw(3, 1px) | trivial dynamic | 474 ns (N=4096) | 472 ns..475 ns | 5760 ns | 470 ns | 253 ns |
| vkCmdSetDepthBias | alternate values, +draw(3, 1px) | trivial dynamic | 209 ns (N=4096) | 207 ns..209 ns | 14.8 us | 205 ns | 295 ns |
| vkCmdBindPipeline | graphics, switch state depth off<->on | trivial | -0.1 ns (N=4096) | -0.1 ns..-0.1 ns | -160 ns | - | 595 ns |

## Rendering begin and end

| command | variant | pipeline | GPU/cmd (N max) | p5..p95 | GPU at N=1 | slope | CPU record |
|---|---|---|---|---|---|---|---|
| vkCmdBeginRendering+End | 4 color rgba8 1024, clear/dontcare |  | 1.41 ms (N=64) | 1.40 ms..1.41 ms | 1.47 ms | 1.41 ms | 15.8 us |
| vkCmdBeginRenderPass+End | 1 color rgba8 1024, dontcare/dontcare, render pass object |  | 115 ns (N=4096) | 115 ns..117 ns | 1200 ns | 114 ns | 1043 ns |
| vkCmdBeginRendering+End | 2 color rgba8 1024, dontcare/dontcare |  | 115 ns (N=4096) | 115 ns..117 ns | 1200 ns | 114 ns | 1013 ns |
| vkCmdBeginRendering+End | 1 color rgba8 + depth d32 1024, clear/store |  | 650.8 us (N=256) | 650.3 us..670.5 us | 949.9 us | 650.7 us | 6640 ns |
| vkCmdBeginRendering+End | 2 color rgba8 1024, clear/dontcare |  | 650.5 us (N=256) | 650.0 us..660.9 us | 689.6 us | 650.5 us | 8137 ns |
| vkCmdBeginRenderPass+End | 4 color rgba8 1024, clear/dontcare, render pass object |  | 1.41 ms (N=64) | 1.40 ms..1.41 ms | 1.45 ms | 1.41 ms | 17.8 us |
| vkCmdBeginRenderPass+End | 4 color rgba8 1024, dontcare/store, render pass object |  | 117 ns (N=4096) | 115 ns..119 ns | 3040 ns | 116 ns | 1686 ns |
| vkCmdBeginRendering+End | 1 color rgba8 1024, clear/dontcare |  | 279.0 us (N=1024) | 278.6 us..292.2 us | 484.0 us | 279.0 us | 4144 ns |
| vkCmdBeginRendering+End | 1 color rgba8 + depth d32 1024, load/store |  | 398 ns (N=4096) | 396 ns..399 ns | 1520 ns | 397 ns | 1104 ns |
| vkCmdBeginRenderPass+End | 1 color rgba8 1024, clear/store, render pass object |  | 278.5 us (N=256) | 277.9 us..289.5 us | 468.2 us | 278.4 us | 4831 ns |
| vkCmdBeginRendering+End | 4 color rgba8 1024, load/store |  | 1556 ns (N=4096) | 1533 ns..1560 ns | 4200 ns | 1553 ns | 2865 ns |
| vkCmdBeginRenderPass+End | 4 color rgba8 1024, dontcare/dontcare, render pass object |  | 117 ns (N=4096) | 115 ns..120 ns | 3040 ns | 117 ns | 1640 ns |
| vkCmdBeginRendering+End | 4 color rgba8 1024, dontcare/store |  | 115 ns (N=4096) | 115 ns..117 ns | 1440 ns | 114 ns | 1382 ns |
| vkCmdBeginRendering+End | 3 color rgba8 1024, dontcare/dontcare |  | 115 ns (N=4096) | 115 ns..117 ns | 3040 ns | 114 ns | 1286 ns |
| vkCmdBeginRendering+End | 1 color rgba8 + depth, clear/store, +draw(3, half the target) | trivial | 784.4 us (N=256) | 783.5 us..801.4 us | 841.0 us | 784.7 us | 8680 ns |
| vkCmdBeginRenderPass+End | 4 color rgba8 1024, clear/store, render pass object |  | 1.41 ms (N=64) | 1.40 ms..1.45 ms | 1.91 ms | 1.41 ms | 17.8 us |
| vkCmdBeginRendering+End | 4 color rgba8 1024, clear/store |  | 1.41 ms (N=64) | 1.40 ms..1.43 ms | 1.92 ms | 1.41 ms | 15.8 us |
| vkCmdBeginRenderPass+End | 4 color rgba8 1024, load/store, render pass object |  | 1556 ns (N=4096) | 1501 ns..1560 ns | 3200 ns | 1553 ns | 3145 ns |
| vkCmdBeginRendering+End | 4 color rgba8 1024, load/dontcare |  | 1557 ns (N=4096) | 1532 ns..1560 ns | 3040 ns | 1555 ns | 2960 ns |
| vkCmdBeginRenderPass+End | 1 color rgba8 1024, load/dontcare, render pass object |  | 398 ns (N=4096) | 396 ns..399 ns | 1840 ns | 394 ns | 1366 ns |
| vkCmdBeginRendering+End | 2 color rgba8 1024, dontcare/store |  | 115 ns (N=4096) | 115 ns..117 ns | 1200 ns | 114 ns | 1078 ns |
| vkCmdBeginRendering+End | 1 color rgba8 1024, dontcare/store |  | 115 ns (N=4096) | 115 ns..117 ns | 1120 ns | 114 ns | 828 ns |
| vkCmdBeginRendering+End | 2 color rgba8 1024, load/store |  | 784 ns (N=4096) | 781 ns..786 ns | 2240 ns | 780 ns | 1769 ns |
| vkCmdBeginRendering+End | 3 color rgba8 1024, clear/dontcare |  | 1.03 ms (N=256) | 1.03 ms..1.05 ms | 1.13 ms | 1.03 ms | 11.9 us |
| vkCmdBeginRendering+End | 2 color rgba8 1024, load/dontcare |  | 784 ns (N=4096) | 782 ns..787 ns | 2320 ns | 781 ns | 1770 ns |
| vkCmdBeginRendering+End | 1 color rgba8 1024, load/store |  | 397 ns (N=4096) | 396 ns..400 ns | 1520 ns | 395 ns | 1017 ns |
| vkCmdBeginRendering+End | only depth d32 1024, clear/store |  | 276.1 us (N=1024) | 276.0 us..280.8 us | 327.5 us | 276.2 us | 2630 ns |
| vkCmdBeginRendering+End | 1 color rgba8 1024, clear/store |  | 278.4 us (N=256) | 278.1 us..299.5 us | 483.8 us | 278.4 us | 4165 ns |
| vkCmdBeginRenderPass+End | 1 color rgba8 1024, load/store, render pass object |  | 396 ns (N=4096) | 396 ns..399 ns | 3600 ns | 395 ns | 1533 ns |
| vkCmdBeginRendering+End | 1 color rgba8 + depth, load/store, +draw(3, half the target) | trivial | 121.8 us (N=1024) | 121.0 us..123.6 us | 163.5 us | 121.9 us | 2514 ns |
| vkCmdBeginRenderPass+End | 1 color rgba8 1024, clear/dontcare, render pass object |  | 278.4 us (N=256) | 278.0 us..280.2 us | 327.3 us | 278.1 us | 4808 ns |
| vkCmdBeginRendering+End | 4 color rgba8 1024, dontcare/dontcare |  | 115 ns (N=4096) | 115 ns..117 ns | 2160 ns | 114 ns | 1359 ns |
| vkCmdBeginRendering+End | 3 color rgba8 1024, dontcare/store |  | 115 ns (N=4096) | 115 ns..117 ns | 1440 ns | 114 ns | 1204 ns |
| vkCmdBeginRendering+End | 1 color rgba8 1024, dontcare/dontcare |  | 115 ns (N=4096) | 115 ns..117 ns | 1200 ns | 114 ns | 826 ns |
| vkCmdBeginRendering+End | 3 color rgba8 1024, load/dontcare |  | 1168 ns (N=4096) | 1159 ns..1171 ns | 2640 ns | 1164 ns | 2250 ns |
| vkCmdBeginRendering+End | only depth d32 1024, load/store |  | 115 ns (N=4096) | 115 ns..117 ns | 3040 ns | 114 ns | 390 ns |
| vkCmdBeginRendering+End | 1 color rgba8 + depth, dontcare/store, +draw(3, half the target) | trivial | 121.5 us (N=1024) | 120.3 us..127.5 us | 190.8 us | 121.5 us | 2296 ns |
| vkCmdBeginRendering+End | 3 color rgba8 1024, clear/store |  | 1.03 ms (N=256) | 1.03 ms..1.04 ms | 1.44 ms | 1.03 ms | 11.9 us |
| vkCmdBeginRenderPass+End | 4 color rgba8 1024, load/dontcare, render pass object |  | 1555 ns (N=4096) | 1489 ns..1558 ns | 3200 ns | 1552 ns | 3085 ns |
| vkCmdBeginRendering+End | 1 color rgba8 1024, load/dontcare |  | 397 ns (N=4096) | 396 ns..399 ns | 1520 ns | 394 ns | 1017 ns |
| vkCmdBeginRendering+End | 3 color rgba8 1024, load/store |  | 1169 ns (N=4096) | 1146 ns..1172 ns | 5840 ns | 1164 ns | 2471 ns |
| vkCmdBeginRendering+End | 2 color rgba8 1024, clear/store |  | 650.4 us (N=256) | 649.9 us..656.7 us | 723.0 us | 650.4 us | 8155 ns |
| vkCmdBeginRenderPass+End | 1 color rgba8 1024, dontcare/store, render pass object |  | 115 ns (N=4096) | 115 ns..117 ns | 1200 ns | 114 ns | 1089 ns |

## Other draws and dispatches

| command | variant | pipeline | GPU/cmd (N max) | p5..p95 | GPU at N=1 | slope | CPU record |
|---|---|---|---|---|---|---|---|
| vkCmdDrawIndexedIndirect | drawCount 1, 3 vertices each, half the target | trivial, blend off, depth off | 120.1 us (N=1024) | 119.1 us..122.3 us | 200.3 us | 120.1 us | 795 ns |
| vkCmdDrawIndirect | drawCount 16, 3 vertices each, 1px | trivial, blend off, depth off | 9726 ns (N=4096) | 8445 ns..9818 ns | 33.8 us | 6610 ns | 8207 ns |
| vkCmdDrawIndirect | drawCount 1, 3 vertices each, 1px | trivial, blend off, depth off | 1308 ns (N=4096) | 1306 ns..1314 ns | 6560 ns | 1303 ns | 756 ns |
| vkCmdDrawIndexedIndirect | drawCount 1, 3 vertices each, 1px | trivial, blend off, depth off | 1669 ns (N=4096) | 1667 ns..1670 ns | 17.0 us | 1664 ns | 785 ns |
| vkCmdDrawIndexedIndirect | drawCount 16, 3 vertices each, 1px | trivial, blend off, depth off | 11.7 us (N=4096) | 10.7 us..12.1 us | 25.7 us | 8537 ns | 8870 ns |
| vkCmdDrawIndexedIndirect | drawCount 64, 3 vertices each, 1px | trivial, blend off, depth off | 42.8 us (N=4096) | 42.8 us..42.9 us | 67.2 us | 41.7 us | 18.0 us |
| vkCmdDrawIndexedIndirect | drawCount 64, 3 vertices each, half the target | trivial, blend off, depth off | 7.70 ms (N=16) | 7.64 ms..9.40 ms | 7.72 ms | 7.69 ms | 43.7 us |
| vkCmdDrawIndexed | 3 vertices, 1px | trivial, blend off, depth off | 352 ns (N=4096) | 350 ns..352 ns | 15.3 us | 348 ns | 197 ns |
| vkCmdDrawIndirect | drawCount 4, 3 vertices each, 1px | trivial, blend off, depth off | 4778 ns (N=4096) | 4100 ns..4946 ns | 9320 ns | 4613 ns | 2698 ns |
| vkCmdDrawIndexed | 98304 vertices, half the target | trivial, blend off, depth off | 878.3 us (N=256) | 878.0 us..925.1 us | 938.5 us | 878.0 us | 244 ns |
| vkCmdDrawIndirect | drawCount 1, 3 vertices each, half the target | trivial, blend off, depth off | 120.0 us (N=1024) | 119.6 us..128.5 us | 323.0 us | 119.9 us | 759 ns |
| vkCmdDispatchIndirect | 64 groups of 64 | trivial | 5251 ns (N=4096) | 5243 ns..5261 ns | 6880 ns | 5246 ns | 461 ns |
| vkCmdDrawIndirect | drawCount 4, 3 vertices each, half the target | trivial, blend off, depth off | 481.2 us (N=256) | 478.3 us..493.8 us | 548.6 us | 481.1 us | 2720 ns |
| vkCmdDrawIndexedIndirect | drawCount 4, 3 vertices each, half the target | trivial, blend off, depth off | 478.6 us (N=256) | 477.5 us..495.6 us | 601.2 us | 478.7 us | 2880 ns |
| vkCmdDrawIndexedIndirect | drawCount 16, 3 vertices each, half the target | trivial, blend off, depth off | 1.92 ms (N=64) | 1.92 ms..1.95 ms | 2.00 ms | 1.92 ms | 11.0 us |
| vkCmdDrawIndirect | drawCount 64, 3 vertices each, 1px | trivial, blend off, depth off | 33.7 us (N=4096) | 32.7 us..34.1 us | 98.4 us | 31.9 us | 17.7 us |
| vkCmdDrawIndirect | drawCount 16, 3 vertices each, half the target | trivial, blend off, depth off | 1.92 ms (N=64) | 1.91 ms..1.95 ms | 2.13 ms | 1.92 ms | 10.3 us |
| vkCmdDrawIndexedIndirect | drawCount 4, 3 vertices each, 1px | trivial, blend off, depth off | 5316 ns (N=4096) | 4237 ns..5849 ns | 8320 ns | 4855 ns | 2880 ns |
| vkCmdDrawIndirect | drawCount 64, 3 vertices each, half the target | trivial, blend off, depth off | 7.67 ms (N=16) | 7.63 ms..7.93 ms | 7.69 ms | 7.67 ms | 40.6 us |

## Compound: a draw with the pipeline it runs (GPU ns per draw, at the largest N)

| pipeline | 3 vertices, 1px (vertex-bound) | 3 vertices, half the 1024x1024 target | 3072 vertices, 1px (vertex-bound) | 3072 vertices, half the 1024x1024 target | 98304 vertices, 1px (vertex-bound) | 98304 vertices, half the 1024x1024 target | 1048575 vertices, 1px (vertex-bound) | 1048575 vertices, half the 1024x1024 target |
|---|---|---|---|---|---|---|---|---|
| trivial, blend off, depth off | 162 ns | 120.3 us | 3827 ns | 258.6 us | 122.4 us | 852.4 us | 1.31 ms | 1.31 ms |
| trivial, blend off, depth on | 162 ns | 601.2 us | 3828 ns | 825.3 us | 122.4 us | 1.79 ms | 1.31 ms | 1.74 ms |
| trivial, blend on, depth off | 162 ns | 365.8 us | 3828 ns | 478.4 us | 122.4 us | 834.4 us | 1.31 ms | 1.32 ms |
| trivial, blend on, depth on | 162 ns | 836.5 us | 3827 ns | 965.7 us | 122.4 us | 1.70 ms | 1.31 ms | 1.86 ms |
| medium, blend off, depth off | 162 ns | 391.7 us | 3827 ns | 649.9 us | 122.4 us | 1.24 ms | 1.31 ms | 2.70 ms |
| medium, blend off, depth on | 162 ns | 854.4 us | 3827 ns | 1.19 ms | 122.4 us | 2.12 ms | 1.31 ms | 2.87 ms |
| medium, blend on, depth off | 160 ns | 594.6 us | 3827 ns | 869.5 us | 122.4 us | 1.21 ms | 1.31 ms | 2.73 ms |
| medium, blend on, depth on | 162 ns | 1.05 ms | 3827 ns | 1.38 ms | 122.4 us | 2.08 ms | 1.31 ms | 2.97 ms |
| heavy, blend off, depth off | 162 ns | 5.69 ms | 3831 ns | 6.05 ms | 122.4 us | 12.27 ms | 1.31 ms | 34.99 ms |
| heavy, blend off, depth on | 162 ns | 5.69 ms | 3831 ns | 6.05 ms | 122.4 us | 12.27 ms | 1.31 ms | 35.00 ms |
| heavy, blend on, depth off | 162 ns | 5.69 ms | 3830 ns | 6.05 ms | 122.4 us | 12.27 ms | 1.31 ms | 34.99 ms |
| heavy, blend on, depth on | 162 ns | 5.69 ms | 3831 ns | 6.05 ms | 122.4 us | 12.27 ms | 1.31 ms | 35.00 ms |
| **median** | 162 ns | 845.5 us | 3828 ns | 1.08 ms | 122.4 us | 1.93 ms | 1.31 ms | 2.80 ms |

Median over every draw case: 853.4 us.

## Compound: a dispatch with its pipeline (GPU ns per dispatch)

| pipeline | 1 groups of 64 | 64 groups of 64 | 1024 groups of 64 | 16384 groups of 64 |
|---|---|---|---|---|
| trivial | 759 ns | 2237 ns | 20.8 us | 330.6 us |
| medium | 759 ns | 2325 ns | 26.7 us | 428.2 us |
| heavy | 1723 ns | 38.7 us | 619.0 us | 9.90 ms |
| **median** | 759 ns | 2325 ns | 26.7 us | 428.2 us |

Median over every dispatch case: 23.7 us.

## Pairs, merges and reorders

| command | variant | pipeline | GPU/cmd (N max) | p5..p95 | GPU at N=1 | slope | CPU record |
|---|---|---|---|---|---|---|---|
| pair copy+copy | copy 4MiB; copy 4MiB (two calls, disjoint) |  | 2.22 ms (N=64) | 2.21 ms..2.22 ms | 2.26 ms | 2.22 ms | 11.2 us |
| pair barrier+barrier | copy 64B; one barrier with both (merged) |  | 6617 ns (N=4096) | 4870 ns..6755 ns | 7920 ns | 5844 ns | 4902 ns |
| reorder copies | copy A 4MiB; copy B 4MiB; barrier |  | 2.21 ms (N=64) | 2.21 ms..2.23 ms | 2.39 ms | 2.21 ms | 11.6 us |
| pair copy+copy | copy 256KiB; copy 256KiB (one call, two regions) |  | 129.7 us (N=1024) | 128.7 us..135.0 us | 356.7 us | 130.3 us | 9454 ns |
| pair clear+draw | pass(load op clear), no draw | trivial | 278.7 us (N=256) | 278.3 us..280.1 us | 378.6 us | 278.6 us | 4286 ns |
| pair barrier+copy | copy 4KiB; barrier transfer->transfer |  | 5953 ns (N=4096) | 5092 ns..7862 ns | 8640 ns | 4201 ns | 4868 ns |
| pair clear+draw | pass(load) + draw | trivial | 121.0 us (N=1024) | 120.5 us..127.0 us | 166.9 us | 120.8 us | 2504 ns |
| pair barrier+barrier | copy 4MiB; barrier t->t; barrier color->fragment (two calls) |  | 1.00 ms (N=256) | 1.00 ms..1.03 ms | 1.05 ms | 1.00 ms | 5788 ns |
| reorder copies | copy A 64B; copy B 64B; barrier |  | 6747 ns (N=4096) | 6484 ns..6894 ns | 9200 ns | 4697 ns | 7227 ns |
| pair barrier+copy | copy 4MiB; barrier transfer->transfer |  | 1.00 ms (N=256) | 1.00 ms..1.03 ms | 1.05 ms | 1.00 ms | 5739 ns |
| pair barrier+barrier | copy 256KiB; barrier t->t; barrier color->fragment (two calls) |  | 63.8 us (N=4096) | 63.1 us..64.0 us | 105.4 us | 64.3 us | 4950 ns |
| pair barrier+barrier | copy 4KiB; one barrier with both (merged) |  | 5956 ns (N=4096) | 5566 ns..7773 ns | 8720 ns | 4200 ns | 4912 ns |
| pair clear+draw | pass(load) + vkCmdClearAttachments + draw | trivial | 409.1 us (N=256) | 408.3 us..411.3 us | 928.0 us | 409.3 us | 5476 ns |
| pair copy+copy | copy 4MiB; copy 4MiB (one call, two regions) |  | 2.22 ms (N=64) | 2.21 ms..2.22 ms | 3.04 ms | 2.21 ms | 11.2 us |
| pair copy+copy | copy 256KiB; copy 256KiB (two calls, disjoint) |  | 129.0 us (N=1024) | 128.6 us..135.1 us | 173.8 us | 129.7 us | 9454 ns |
| reorder copies | copy A 256KiB; copy B 256KiB; barrier |  | 125.7 us (N=1024) | 124.8 us..131.5 us | 163.0 us | 126.1 us | 9814 ns |
| pair barrier+copy | copy 256KiB; barrier transfer->transfer |  | 63.9 us (N=4096) | 62.9 us..64.0 us | 97.2 us | 64.4 us | 4894 ns |
| pair barrier+barrier | copy 64B; barrier t->t; barrier color->fragment (two calls) |  | 6606 ns (N=4096) | 4873 ns..6759 ns | 7600 ns | 5820 ns | 4929 ns |
| pair clear+draw | pass(dontcare) + draw | trivial | 121.0 us (N=1024) | 120.5 us..132.8 us | 324.2 us | 120.9 us | 2281 ns |
| pair dispatch+barrier | dispatch 16 groups of 64; barrier compute->compute | medium | 3056 ns (N=4096) | 2924 ns..4908 ns | 7680 ns | 1924 ns | 304 ns |
| reorder copies | copy A 4KiB; barrier; copy B 4KiB; barrier |  | 10.3 us (N=4096) | 8966 ns..10.4 us | 13.0 us | 7522 ns | 8661 ns |
| pair barrier+barrier | idle: one barrier with both (merged) |  | 0.6 ns (N=4096) | 0.5 ns..0.6 ns | 1120 ns | 0.0 ns | 80 ns |
| pair dispatch+barrier | dispatch 1 groups of 64; barrier compute->compute | medium | 3178 ns (N=4096) | 2829 ns..5639 ns | 7360 ns | 2353 ns | 303 ns |
| reorder copies | copy A 4MiB; barrier; copy B 4MiB; barrier |  | 2.22 ms (N=64) | 2.21 ms..2.22 ms | 3.03 ms | 2.22 ms | 11.5 us |
| pair copy+copy | copy 64B; copy 64B (one call, two regions) |  | 6419 ns (N=4096) | 6342 ns..6496 ns | 8800 ns | 5785 ns | 7246 ns |
| pair barrier+barrier | copy 256KiB; one barrier with both (merged) |  | 63.8 us (N=4096) | 62.9 us..64.1 us | 108.9 us | 64.3 us | 4924 ns |
| pair clear+draw | pass(load op clear) + draw | trivial | 405.7 us (N=256) | 405.2 us..416.7 us | 535.1 us | 405.7 us | 6317 ns |
| pair clear+draw | clear-image + barriers + pass(load) + draw | trivial | 409.7 us (N=256) | 409.1 us..417.2 us | 797.1 us | 410.1 us | 14.7 us |
| pair dispatch+barrier | dispatch 64 groups of 64; barrier compute->compute | medium | 4030 ns (N=4096) | 4028 ns..4135 ns | 9280 ns | 2752 ns | 304 ns |
| pair copy+copy | copy 4KiB; copy 4KiB (two calls, disjoint) |  | 6660 ns (N=4096) | 5348 ns..6830 ns | 10.4 us | 4604 ns | 6900 ns |
| pair copy+copy | copy 64B; copy 64B (two calls, disjoint) |  | 6400 ns (N=4096) | 6137 ns..6487 ns | 11.4 us | 5752 ns | 6863 ns |
| pair dispatch+barrier | dispatch 1024 groups of 64; barrier compute->compute | medium | 37.3 us (N=4096) | 37.3 us..37.3 us | 51.8 us | 37.3 us | 305 ns |
| reorder copies | copy A 4KiB; copy B 4KiB; barrier |  | 8424 ns (N=4096) | 7277 ns..8616 ns | 10.9 us | 5697 ns | 7796 ns |
| pair barrier+barrier | idle: barrier t->t; barrier color->fragment (two calls) |  | 0.6 ns (N=4096) | 0.5 ns..0.6 ns | 1120 ns | 0.0 ns | 99 ns |
| pair barrier+copy | copy 64B; barrier transfer->transfer |  | 6605 ns (N=4096) | 4871 ns..6881 ns | 7840 ns | 5823 ns | 4880 ns |
| reorder copies | copy A 256KiB; barrier; copy B 256KiB; barrier |  | 128.3 us (N=1024) | 126.6 us..133.5 us | 364.2 us | 129.0 us | 9809 ns |
| pair barrier+barrier | copy 4MiB; one barrier with both (merged) |  | 1.00 ms (N=256) | 1.00 ms..1.04 ms | 1.07 ms | 1.00 ms | 5733 ns |
| reorder copies | copy A 64B; barrier; copy B 64B; barrier |  | 8609 ns (N=4096) | 7357 ns..8792 ns | 27.8 us | 6192 ns | 7822 ns |
| pair barrier+barrier | copy 4KiB; barrier t->t; barrier color->fragment (two calls) |  | 5958 ns (N=4096) | 4754 ns..7893 ns | 16.2 us | 4198 ns | 4931 ns |
| pair copy+copy | copy 4KiB; copy 4KiB (one call, two regions) |  | 6674 ns (N=4096) | 6289 ns..6804 ns | 26.4 us | 4599 ns | 7509 ns |

## CPU time (no GPU timestamps)

| call | variant | n | median | p5..p95 |
|---|---|---|---|---|
| vkQueueSubmit | 1 command buffers empty | 1 | 73.1 us | 72.1 us..75.2 us |
| vkQueueSubmit | 2 command buffers empty | 2 | 74.1 us | 73.7 us..75.8 us |
| vkQueueSubmit | 4 command buffers empty | 4 | 85.7 us | 84.9 us..88.5 us |
| vkQueueSubmit | 8 command buffers empty | 8 | 95.2 us | 94.1 us..104.8 us |
| vkQueueSubmit | 16 command buffers empty | 16 | 110.4 us | 108.4 us..112.7 us |
| vkQueueSubmit | 32 command buffers empty | 32 | 159.6 us | 158.9 us..167.4 us |
| vkQueueSubmit | 64 command buffers empty | 64 | 236.9 us | 231.7 us..243.7 us |
| vkQueueSubmit | 1 command buffers fill64 | 1 | 91.3 us | 89.5 us..100.5 us |
| vkQueueSubmit | 2 command buffers fill64 | 2 | 104.1 us | 102.8 us..107.7 us |
| vkQueueSubmit | 4 command buffers fill64 | 4 | 110.9 us | 109.7 us..113.4 us |
| vkQueueSubmit | 8 command buffers fill64 | 8 | 120.7 us | 119.2 us..124.0 us |
| vkQueueSubmit | 16 command buffers fill64 | 16 | 139.2 us | 129.3 us..143.5 us |
| vkQueueSubmit | 32 command buffers fill64 | 32 | 187.5 us | 183.6 us..191.3 us |
| vkQueueSubmit | 64 command buffers fill64 | 64 | 266.0 us | 259.1 us..270.6 us |
| vkQueueSubmit2 | 1 command buffers empty | 1 | 90.4 us | 89.2 us..100.2 us |
| vkQueueSubmit2 | 2 command buffers empty | 2 | 100.6 us | 99.8 us..101.8 us |
| vkQueueSubmit2 | 4 command buffers empty | 4 | 97.2 us | 95.6 us..108.5 us |
| vkQueueSubmit2 | 8 command buffers empty | 8 | 108.2 us | 106.0 us..112.3 us |
| vkQueueSubmit2 | 16 command buffers empty | 16 | 135.6 us | 132.1 us..138.8 us |
| vkQueueSubmit2 | 32 command buffers empty | 32 | 165.0 us | 163.0 us..168.7 us |
| vkQueueSubmit2 | 64 command buffers empty | 64 | 235.0 us | 231.3 us..240.6 us |
| vkQueueSubmit2 | 1 command buffers fill64 | 1 | 91.5 us | 90.5 us..93.6 us |
| vkQueueSubmit2 | 2 command buffers fill64 | 2 | 97.7 us | 94.4 us..107.7 us |
| vkQueueSubmit2 | 4 command buffers fill64 | 4 | 110.3 us | 71.7 us..112.7 us |
| vkQueueSubmit2 | 8 command buffers fill64 | 8 | 91.6 us | 88.7 us..114.8 us |
| vkQueueSubmit2 | 16 command buffers fill64 | 16 | 107.4 us | 102.1 us..128.4 us |
| vkQueueSubmit2 | 32 command buffers fill64 | 32 | 187.4 us | 182.3 us..192.8 us |
| vkQueueSubmit2 | 64 command buffers fill64 | 64 | 263.6 us | 259.5 us..270.3 us |
| vkQueueSubmit2 | 1 command buffer empty, timeline signal | 1 | 98.2 us | 94.0 us..102.4 us |
| vkWaitForFences | signaled fence | 1 | 3182 ns | 2635 ns..6251 ns |
| vkGetFenceStatus | signaled fence | 1 | 1443 ns | 1440 ns..1466 ns |
| vkResetFences | unsignaled fence | 1 | 1277 ns | 1274 ns..1302 ns |
| vkGetSemaphoreCounterValue | timeline | 1 | 1397 ns | 1395 ns..1404 ns |
| vkWaitSemaphores | value reached | 1 | 2718 ns | 2710 ns..2743 ns |
| vkSignalSemaphore | host signal | 1 | 1848 ns | 1824 ns..1887 ns |
| vkWaitForFences | submit+wait round trip | 1 | 145.7 us | 119.9 us..166.7 us |
| vkWaitSemaphores | submit+wait round trip | 1 | 155.3 us | 142.7 us..166.7 us |
| vkQueueWaitIdle | submit+wait round trip | 1 | 114.0 us | 113.3 us..117.7 us |
