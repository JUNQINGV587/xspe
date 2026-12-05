| metric | command | group | A | per category | points | worst residual |
|---|---|---|---|---|---|---|
| gpu | vkCmdDraw | medium, blend off, depth off | 374.6 ± 262 | vertices: 0.06732 ± 0.0498; pixels: 0.02119 ± 0.0108 | 8 | 97% |
| cpu_record | vkCmdDraw | medium, blend off, depth off | 609.6 ± 107 | vertices: 0.0008874 ± 0.000337; pixels: 0.0007617 ± 0.000365 | 8 | 42% |
| gpu | vkCmdBindDescriptorSets | alone | 0 ± 0 | sets: 0 ± 0 | 4 | 0% |
| cpu_record | vkCmdBindDescriptorSets | alone | 108.2 ± 38.2 | sets: -2.06 ± 13.4 | 4 | 38% |
| gpu | vkCmdDraw | trivial, blend on, depth on | 323.3 ± 233 | vertices: 0.02836 ± 0.019; pixels: 0.002253 ± 0.00166 | 8 | 99% |
| cpu_record | vkCmdDraw | trivial, blend on, depth on | 603.9 ± 99 | vertices: 0.0009038 ± 0.000308; pixels: 0.0001188 ± 0.000263 | 8 | 52% |
| gpu | vkCmdDraw | trivial, blend off, depth on | 374.9 ± 268 | vertices: 0.02853 ± 0.0191; pixels: 0.002164 ± 0.00168 | 8 | 99% |
| cpu_record | vkCmdDraw | trivial, blend off, depth on | 597.1 ± 97.6 | vertices: 0.0009095 ± 0.000306; pixels: 0.0001297 ± 0.000261 | 8 | 52% |
| gpu | vkCmdDraw | medium, blend off, depth on | 355.9 ± 250 | vertices: 0.06735 ± 0.0499; pixels: 0.02125 ± 0.0108 | 8 | 97% |
| cpu_record | vkCmdDraw | medium, blend off, depth on | 602.1 ± 106 | vertices: 0.0008967 ± 0.000337; pixels: 0.000769 ± 0.000364 | 8 | 42% |
| gpu | vkCmdPipelineBarrier2 | memory transfer->fragment, sync2 | 0 ± 0.0043 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | memory transfer->fragment, sync2 | 237.2 ± 34.9 | | 1 | |
| gpu | vkCmdBeginRendering+End | clear/dontcare | 772.6 ± 77.6 | color attachments: 1.759e+05 ± 46.2 | 4 | 0% |
| cpu_record | vkCmdBeginRendering+End | clear/dontcare | 2.303e+04 ± 191 | color attachments: 6440 ± 81.4 | 4 | 0% |
| gpu | vkCmdDraw | trivial, blend on, depth off | 356.1 ± 255 | vertices: 0.02807 ± 0.0189; pixels: 0.002182 ± 0.00167 | 8 | 99% |
| cpu_record | vkCmdDraw | trivial, blend on, depth off | 603.3 ± 97.9 | vertices: 0.0009277 ± 0.000308; pixels: 0.0001211 ± 0.000261 | 8 | 51% |
| gpu | vkCmdBeginRendering+End | load/dontcare | 2807 ± 73.2 | color attachments: 4.294 ± 26.8 | 4 | 2% |
| cpu_record | vkCmdBeginRendering+End | load/dontcare | 9387 ± 2.76e+03 | color attachments: 571.6 ± 1.06e+03 | 4 | 17% |
| gpu | vkCmdPipelineBarrier | memory transfer->fragment, sync1 | 0 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | memory transfer->fragment, sync1 | 285.6 ± 37.8 | | 1 | |
| gpu | vkCmdDraw | medium, blend on, depth off | 393.4 ± 274 | vertices: 0.06729 ± 0.0497; pixels: 0.02115 ± 0.0108 | 8 | 97% |
| cpu_record | vkCmdDraw | medium, blend on, depth off | 610.5 ± 107 | vertices: 0.0008871 ± 0.000334; pixels: 0.0007685 ± 0.000363 | 8 | 42% |
| gpu | pair copy+copy | two calls, disjoint | 300.4 ± 13 | bytes: 0.1267 ± 0.00335 | 4 | 5% |
| cpu_record | pair copy+copy | two calls, disjoint | 2164 ± 321 | bytes: 0.002463 ± 0.000558 | 4 | 22% |
| gpu | vkCmdBeginRendering+End | dontcare/store | 2863 ± 16 | color attachments: -46.7 ± 5.77 | 4 | 1% |
| cpu_record | vkCmdBeginRendering+End | dontcare/store | 1.181e+04 ± 1.19e+03 | color attachments: -514.1 ± 421 | 4 | 7% |
| gpu | vkCmdSetBlendConstants | alternate values, +draw(3, 1px) [trivial dynamic] | 901.2 ± 248 | | 1 | |
| cpu_record | vkCmdSetBlendConstants | alternate values, +draw(3, 1px) [trivial dynamic] | 1725 ± 229 | | 1 | |
| gpu | vkCmdDrawIndexedIndirect | half the target | -0.1108 ± 0.0979 | draws: 1508 ± 0.0506 | 4 | 0% |
| cpu_record | vkCmdDrawIndexedIndirect | half the target | 493 ± 0.536 | draws: 42.4 ± 0.055 | 4 | 0% |
| gpu | vkCmdBeginRenderPass+End | load/dontcare | 2737 | color attachments: -39.16 | 2 | 0% |
| cpu_record | vkCmdBeginRenderPass+End | load/dontcare | 8552 | color attachments: -30.17 | 2 | 0% |
| gpu | vkCmdDraw | heavy, blend off, depth on | 335 ± 133 | vertices: 2.152 ± 0.493; pixels: 39.18 ± 8.55 | 8 | 76% |
| cpu_record | vkCmdDraw | heavy, blend off, depth on | 625 ± 124 | vertices: 0.0006789 ± 0.000419; pixels: 0.0223 ± 0.00409 | 8 | 70% |
| gpu | vkCmdPipelineBarrier | image 1024 d32 depth-attachment<->shader-read, sync1 | 0 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | image 1024 d32 depth-attachment<->shader-read, sync1 | 282.9 ± 62.9 | | 1 | |
| gpu | vkCmdBindPipeline | graphics, switch shaders trivial<->medium [trivial|medium] | 0 ± 0 | | 1 | |
| cpu_record | vkCmdBindPipeline | graphics, switch shaders trivial<->medium [trivial|medium] | 1227 ± 49 | | 1 | |
| gpu | vkCmdDraw | medium, blend on, depth on | 494.3 ± 339 | vertices: 0.06719 ± 0.0495; pixels: 0.02099 ± 0.0107 | 8 | 97% |
| cpu_record | vkCmdDraw | medium, blend on, depth on | 607.2 ± 106 | vertices: 0.0008828 ± 0.000333; pixels: 0.000775 ± 0.000363 | 8 | 42% |
| gpu | vkCmdPipelineBarrier | image 4096 rgba8 transfer-dst<->transfer-src, sync1 | 0 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | image 4096 rgba8 transfer-dst<->transfer-src, sync1 | 290.3 ± 52.6 | | 1 | |
| gpu | pair barrier+barrier | copy 256KiB; barrier t->t; barrier color->fragment (two calls) | 3.264e+04 ± 633 | | 1 | |
| cpu_record | pair barrier+barrier | copy 256KiB; barrier t->t; barrier color->fragment (two calls) | 3935 ± 31.4 | | 1 | |
| gpu | vkCmdClearAttachments | color, in pass | 1694 | pixels: 0.1659 | 2 | 0% |
| cpu_record | vkCmdClearAttachments | color, in pass | 8388 | pixels: 0.001031 | 2 | 0% |
| gpu | vkCmdSetEvent/vkCmdWaitEvents | set+wait+reset, transfer->transfer, sync1 | 2695 ± 944 | | 1 | |
| cpu_record | vkCmdSetEvent/vkCmdWaitEvents | set+wait+reset, transfer->transfer, sync1 | 2467 ± 75.2 | | 1 | |
| gpu | vkCmdBindDescriptorSets | compute, 1 set, alternate, +dispatch(1) [trivial] | 617.4 ± 283 | | 1 | |
| cpu_record | vkCmdBindDescriptorSets | compute, 1 set, alternate, +dispatch(1) [trivial] | 1584 ± 321 | | 1 | |
| gpu | pair barrier+barrier | idle: barrier t->t; barrier color->fragment (two calls) | 0 ± 0 | | 1 | |
| cpu_record | pair barrier+barrier | idle: barrier t->t; barrier color->fragment (two calls) | 424.2 ± 43 | | 1 | |
| gpu | vkCmdBindIndexBuffer | uint32, alternate offsets, +draw(3, 1px) [trivial] | 868.7 ± 241 | | 1 | |
| cpu_record | vkCmdBindIndexBuffer | uint32, alternate offsets, +draw(3, 1px) [trivial] | 752.8 ± 175 | | 1 | |
| gpu | pair barrier+barrier | copy 64B; barrier t->t; barrier color->fragment (two calls) | 1031 ± 242 | | 1 | |
| cpu_record | pair barrier+barrier | copy 64B; barrier t->t; barrier color->fragment (two calls) | 2779 ± 563 | | 1 | |
| gpu | vkCmdBeginRendering+End | 1 color rgba8 + depth, load/store, +draw(3, half the target) | 9.169e+04 ± 148 | | 1 | |
| cpu_record | vkCmdBeginRendering+End | 1 color rgba8 + depth, load/store, +draw(3, half the target) | 2.603e+04 ± 2.88e+03 | | 1 | |
| gpu | vkCmdDraw | 3 vertices, 1px, alone (the +draw baseline) [trivial] | 868.7 ± 241 | | 1 | |
| cpu_record | vkCmdDraw | 3 vertices, 1px, alone (the +draw baseline) [trivial] | 625.5 ± 144 | | 1 | |
| gpu | vkCmdPipelineBarrier | image 4096 rgba8 transfer-dst<->general, sync1 | 0 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | image 4096 rgba8 transfer-dst<->general, sync1 | 259.6 ± 57.8 | | 1 | |
| gpu | vkCmdDraw | heavy, blend off, depth off | 304.6 ± 121 | vertices: 2.154 ± 0.493; pixels: 39.18 ± 8.56 | 8 | 76% |
| cpu_record | vkCmdDraw | heavy, blend off, depth off | 629.5 ± 174 | vertices: 0.0006804 ± 0.000585; pixels: 0.02484 ± 0.00678 | 8 | 69% |
| gpu | vkCmdDraw | trivial, blend off, depth off | 356.1 ± 255 | vertices: 0.02816 ± 0.0189; pixels: 0.002137 ± 0.00164 | 8 | 99% |
| cpu_record | vkCmdDraw | trivial, blend off, depth off | 601 ± 97 | vertices: 0.0009259 ± 0.000305; pixels: 0.0001279 ± 0.000259 | 8 | 51% |
| gpu | vkCmdPushDescriptorSetKHR | 1 UBO, alternate offsets [trivial] | 0 ± 0 | | 1 | |
| cpu_record | vkCmdPushDescriptorSetKHR | 1 UBO, alternate offsets [trivial] | 189.1 ± 12.7 | | 1 | |
| gpu | vkCmdCopyBufferToImage | rgba8, src host-visible | 156.8 ± 90.6 | bytes: 0.09761 ± 0.0239 | 6 | 74% |
| cpu_record | vkCmdCopyBufferToImage | rgba8, src host-visible | 2269 ± 522 | bytes: 6.277e-05 ± 4.33e-05 | 6 | 53% |
| gpu | vkCmdDraw | heavy, blend on, depth off | 304.6 ± 121 | vertices: 2.154 ± 0.493; pixels: 39.17 ± 8.56 | 8 | 76% |
| cpu_record | vkCmdDraw | heavy, blend on, depth off | 625 ± 124 | vertices: 0.000682 ± 0.000419; pixels: 0.02244 ± 0.00411 | 8 | 70% |
| gpu | vkCmdDraw | heavy, blend on, depth on | 873.3 ± 335 | vertices: 2.112 ± 0.488; pixels: 39.17 ± 8.45 | 8 | 76% |
| cpu_record | vkCmdDraw | heavy, blend on, depth on | 633.2 ± 126 | vertices: 0.0006644 ± 0.000418; pixels: 0.02229 ± 0.00409 | 8 | 71% |
| gpu | pair barrier+copy | copy 4KiB; barrier transfer->transfer | 2585 ± 345 | | 1 | |
| cpu_record | pair barrier+copy | copy 4KiB; barrier transfer->transfer | 3200 ± 93.4 | | 1 | |
| gpu | vkCmdBindPipeline | graphics, switch state blend off<->on [trivial] | 0 ± 0.0043 | | 1 | |
| cpu_record | vkCmdBindPipeline | graphics, switch state blend off<->on [trivial] | 1198 ± 27.8 | | 1 | |
| gpu | pair barrier+barrier | copy 4KiB; one barrier with both (merged) | 1848 ± 130 | | 1 | |
| cpu_record | pair barrier+barrier | copy 4KiB; one barrier with both (merged) | 3601 ± 88.3 | | 1 | |
| gpu | vkCmdBeginRendering+End | 1 color rgba8 + depth, clear/store, +draw(3, half the target) | 9.825e+05 ± 785 | | 1 | |
| cpu_record | vkCmdBeginRendering+End | 1 color rgba8 + depth, clear/store, +draw(3, half the target) | 4.866e+04 ± 700 | | 1 | |
| gpu | pair clear+draw | pass(load op clear), no draw [trivial] | 1.767e+05 ± 148 | | 1 | |
| cpu_record | pair clear+draw | pass(load op clear), no draw [trivial] | 3.464e+04 ± 339 | | 1 | |
| gpu | vkCmdDispatch | medium | 358.4 ± 52 | groups of 64: 50.92 ± 3.94 | 4 | 16% |
| cpu_record | vkCmdDispatch | medium | 1434 ± 67.5 | groups of 64: 0.02132 ± 0.00968 | 4 | 8% |
| gpu | pair barrier+copy | copy 4MiB; barrier transfer->transfer | 5.259e+05 ± 6.34e+03 | | 1 | |
| cpu_record | pair barrier+copy | copy 4MiB; barrier transfer->transfer | 1.24e+04 ± 148 | | 1 | |
| gpu | vkCmdPipelineBarrier | image 1024 rgba8 undefined->color-attachment (discard), sync1 | 0 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | image 1024 rgba8 undefined->color-attachment (discard), sync1 | 309.2 ± 45.5 | | 1 | |
| gpu | pair copy+copy | one call, two regions | 117.9 ± 15.8 | bytes: 0.1317 ± 0.00937 | 4 | 15% |
| cpu_record | pair copy+copy | one call, two regions | 1444 ± 524 | bytes: 0.002657 ± 0.00122 | 4 | 60% |
| gpu | vkCmdPipelineBarrier2 | buffer barriers | 0 ± 0 | buffer barriers: 0 ± 0 | 5 | 0% |
| cpu_record | vkCmdPipelineBarrier2 | buffer barriers | 226.6 ± 25.9 | buffer barriers: 64.13 ± 6.73 | 5 | 13% |
| gpu | vkCmdBindPipeline | compute, same pipeline again [trivial] | 70.09 ± 58.1 | | 1 | |
| cpu_record | vkCmdBindPipeline | compute, same pipeline again [trivial] | 127.8 ± 1.87 | | 1 | |
| gpu | vkCmdPipelineBarrier | buffer 256B transfer->transfer, sync1 | 0 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | buffer 256B transfer->transfer, sync1 | 294.2 ± 11.9 | | 1 | |
| gpu | vkCmdDispatch | heavy | 4803 ± 109 | groups of 64: 1450 ± 14.8 | 4 | 2% |
| cpu_record | vkCmdDispatch | heavy | 1350 ± 214 | groups of 64: 0.8373 ± 0.212 | 4 | 24% |
| gpu | vkCmdCopyBuffer | src host-visible | 60.68 ± 12.2 | bytes: 0.1366 ± 0.0125 | 6 | 29% |
| cpu_record | vkCmdCopyBuffer | src host-visible | 1124 ± 152 | bytes: 0.002413 ± 0.000414 | 6 | 41% |
| gpu | vkCmdBeginRendering+End | load/store | 2763 ± 118 | color attachments: 19.7 ± 43.3 | 4 | 4% |
| cpu_record | vkCmdBeginRendering+End | load/store | 9594 ± 3.28e+03 | color attachments: 498 ± 1.26e+03 | 4 | 20% |
| gpu | vkCmdPipelineBarrier2 | image 1024 rgba8 color-attachment<->shader-read, sync2 | 0 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | image 1024 rgba8 color-attachment<->shader-read, sync2 | 233.3 ± 56.8 | | 1 | |
| gpu | vkCmdSetStencilReference | alternate values, +draw(3, 1px) [trivial dynamic] | 435.3 ± 252 | | 1 | |
| cpu_record | vkCmdSetStencilReference | alternate values, +draw(3, 1px) [trivial dynamic] | 1396 ± 262 | | 1 | |
| gpu | vkCmdPushConstants | alone | 0 ± 0 | bytes: 0 ± 0 | 4 | 0% |
| cpu_record | vkCmdPushConstants | alone | 43.9 ± 2.86 | bytes: 0.3214 ± 0.0554 | 4 | 10% |
| gpu | vkCmdDrawIndirect | half the target | -0.04766 ± 0.0688 | draws: 1508 ± 0.0355 | 4 | 0% |
| cpu_record | vkCmdDrawIndirect | half the target | 495.1 ± 0.97 | draws: 42.95 ± 0.1 | 4 | 0% |
| gpu | vkCmdBeginRenderPass+End | dontcare/dontcare | 2647 | color attachments: -33.02 | 2 | 0% |
| cpu_record | vkCmdBeginRenderPass+End | dontcare/dontcare | 7345 | color attachments: 119 | 2 | 0% |
| gpu | vkCmdBeginRendering+End | dontcare/dontcare | 2821 ± 52.3 | color attachments: -25.79 ± 19 | 4 | 2% |
| cpu_record | vkCmdBeginRendering+End | dontcare/dontcare | 1.295e+04 ± 1.44e+03 | color attachments: -778.6 ± 499 | 4 | 10% |
| gpu | vkCmdSetColorBlendEnableEXT | alternate values [trivial dynamic] | 0 ± 0 | | 1 | |
| cpu_record | vkCmdSetColorBlendEnableEXT | alternate values [trivial dynamic] | 51.77 ± 20.2 | | 1 | |
| gpu | vkCmdSetDepthTestEnable | alternate values [trivial dynamic] | 0 ± 0.0043 | | 1 | |
| cpu_record | vkCmdSetDepthTestEnable | alternate values [trivial dynamic] | 36.23 ± 12 | | 1 | |
| gpu | vkCmdDrawIndexedIndirect | 1px | 40.22 ± 187 | draws: 322.7 ± 96.6 | 4 | 62% |
| cpu_record | vkCmdDrawIndexedIndirect | 1px | 516.5 ± 10.5 | draws: -0.1819 ± 0.313 | 4 | 4% |
| gpu | vkCmdBindPipeline | graphics, same pipeline again, +draw(3, 1px) [trivial] | 3039 ± 42.2 | | 1 | |
| cpu_record | vkCmdBindPipeline | graphics, same pipeline again, +draw(3, 1px) [trivial] | 8832 ± 502 | | 1 | |
| gpu | reorder copies | copy A 4MiB; copy B 4MiB; barrier | 1.059e+06 ± 1.5e+04 | | 1 | |
| cpu_record | reorder copies | copy A 4MiB; copy B 4MiB; barrier | 2.374e+04 ± 297 | | 1 | |
| gpu | pair barrier+barrier | copy 256KiB; one barrier with both (merged) | 3.262e+04 ± 732 | | 1 | |
| cpu_record | pair barrier+barrier | copy 256KiB; one barrier with both (merged) | 3612 ± 97.4 | | 1 | |
| gpu | vkCmdCopyBuffer | src device-local | 35.09 ± 21.6 | bytes: 0.1084 ± 0.0221 | 6 | 53% |
| cpu_record | vkCmdCopyBuffer | src device-local | 928.7 ± 163 | bytes: 0.002498 ± 0.000528 | 6 | 52% |
| gpu | vkCmdBeginRendering+End | clear/store | 797.4 ± 66.2 | color attachments: 1.759e+05 ± 39.4 | 4 | 0% |
| cpu_record | vkCmdBeginRendering+End | clear/store | 2.318e+04 ± 261 | color attachments: 6522 ± 111 | 4 | 1% |
| gpu | pair barrier+barrier | copy 64B; one barrier with both (merged) | 1025 ± 181 | | 1 | |
| cpu_record | pair barrier+barrier | copy 64B; one barrier with both (merged) | 3530 ± 527 | | 1 | |
| gpu | vkCmdBeginRenderPass+End | load/store | 2720 | color attachments: -33.22 | 2 | 0% |
| cpu_record | vkCmdBeginRenderPass+End | load/store | 7950 | color attachments: 131.8 | 2 | 0% |
| gpu | vkCmdDrawIndirect | 1px | 56.32 ± 101 | draws: 321.9 ± 49.2 | 4 | 31% |
| cpu_record | vkCmdDrawIndirect | 1px | 507.6 ± 0.867 | draws: 0.1251 ± 0.0265 | 4 | 0% |
| gpu | vkCmdBindDescriptorSets | 1 set, one dynamic UBO offset, alternate offsets [trivial] | 0 ± 0 | | 1 | |
| cpu_record | vkCmdBindDescriptorSets | 1 set, one dynamic UBO offset, alternate offsets [trivial] | 235.7 ± 49.2 | | 1 | |
| gpu | vkCmdSetEvent2/vkCmdWaitEvents2 | reset, transfer->transfer, sync2 | 216.8 ± 62.9 | | 1 | |
| cpu_record | vkCmdSetEvent2/vkCmdWaitEvents2 | reset, transfer->transfer, sync2 | 240.7 ± 67.8 | | 1 | |
| gpu | vkCmdSetEvent2/vkCmdWaitEvents2 | set+wait+reset, transfer->transfer, sync2 | 732.6 ± 396 | | 1 | |
| cpu_record | vkCmdSetEvent2/vkCmdWaitEvents2 | set+wait+reset, transfer->transfer, sync2 | 1364 ± 294 | | 1 | |
| gpu | vkCmdSetDescriptorBufferOffsetsEXT | offsets only, alternate, +draw(3, 1px) [trivial] | 487.3 ± 236 | | 1 | |
| cpu_record | vkCmdSetDescriptorBufferOffsetsEXT | offsets only, alternate, +draw(3, 1px) [trivial] | 1996 ± 276 | | 1 | |
| gpu | vkCmdSetEvent2/vkCmdWaitEvents2 | set, transfer->transfer, sync2 | 258.6 ± 201 | | 1 | |
| cpu_record | vkCmdSetEvent2/vkCmdWaitEvents2 | set, transfer->transfer, sync2 | 649.2 ± 295 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | image 1024 d32 depth-attachment<->shader-read, sync2 | 0 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | image 1024 d32 depth-attachment<->shader-read, sync2 | 270.5 ± 47.3 | | 1 | |
| gpu | vkCmdSetDepthBias | alternate values, +draw(3, 1px) [trivial dynamic] | 967.3 ± 192 | | 1 | |
| cpu_record | vkCmdSetDepthBias | alternate values, +draw(3, 1px) [trivial dynamic] | 1903 ± 241 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | image 4096 rgba8 transfer-dst<->general, sync2 | 0 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | image 4096 rgba8 transfer-dst<->general, sync2 | 234.8 ± 31.1 | | 1 | |
| gpu | vkCmdSetColorWriteMaskEXT | alternate values, +draw(3, 1px) [trivial dynamic] | 1020 ± 190 | | 1 | |
| cpu_record | vkCmdSetColorWriteMaskEXT | alternate values, +draw(3, 1px) [trivial dynamic] | 3136 ± 457 | | 1 | |
| gpu | vkCmdClearColorImage | color | 4.055 ± 0.0403 | bytes: 0.04183 ± 6.89e-08 | 5 | 0% |
| cpu_record | vkCmdClearColorImage | color | 4431 ± 101 | bytes: 6.162e-06 ± 3.45e-06 | 5 | 5% |
| gpu | vkCmdSetEvent/vkCmdWaitEvents | set+wait, transfer->transfer, sync1 | 882.2 ± 347 | | 1 | |
| cpu_record | vkCmdSetEvent/vkCmdWaitEvents | set+wait, transfer->transfer, sync1 | 2282 ± 86.1 | | 1 | |
| gpu | vkCmdBindPipeline | graphics, switch state blend off<->on, +draw(3, 1px) [trivial] | 3558 ± 47.9 | | 1 | |
| cpu_record | vkCmdBindPipeline | graphics, switch state blend off<->on, +draw(3, 1px) [trivial] | 9068 ± 1.25e+03 | | 1 | |
| gpu | vkCmdBindIndexBuffer | uint32, alternate offsets [trivial] | 0 ± 0 | | 1 | |
| cpu_record | vkCmdBindIndexBuffer | uint32, alternate offsets [trivial] | 40.05 ± 7.94 | | 1 | |
| gpu | vkCmdBindDescriptorSets | 1 set, one dynamic UBO offset, alternate offsets, +draw(3, 1px) [trivial] | 535.8 ± 217 | | 1 | |
| cpu_record | vkCmdBindDescriptorSets | 1 set, one dynamic UBO offset, alternate offsets, +draw(3, 1px) [trivial] | 1922 ± 322 | | 1 | |
| gpu | vkCmdBindVertexBuffers | 1 binding, alternate buffers [trivial] | 0 ± 0 | | 1 | |
| cpu_record | vkCmdBindVertexBuffers | 1 binding, alternate buffers [trivial] | 156.5 ± 55.4 | | 1 | |
| gpu | vkCmdBindDescriptorBuffersEXT+Offsets | bind buffers + set offsets [trivial] | 0 ± 0 | | 1 | |
| cpu_record | vkCmdBindDescriptorBuffersEXT+Offsets | bind buffers + set offsets [trivial] | 81.89 ± 27.5 | | 1 | |
| gpu | pair clear+draw | clear-image + barriers + pass(load) + draw [trivial] | 2.689e+05 ± 323 | | 1 | |
| cpu_record | pair clear+draw | clear-image + barriers + pass(load) + draw [trivial] | 4.927e+04 ± 376 | | 1 | |
| gpu | pair barrier+copy | copy 256KiB; barrier transfer->transfer | 3.268e+04 ± 688 | | 1 | |
| cpu_record | pair barrier+copy | copy 256KiB; barrier transfer->transfer | 3177 ± 86.8 | | 1 | |
| gpu | vkCmdCopyBufferToImage | rgba8, src device-local | 158.9 ± 91.5 | bytes: 0.0887 ± 0.0223 | 6 | 74% |
| cpu_record | vkCmdCopyBufferToImage | rgba8, src device-local | 2643 ± 392 | bytes: 0.000148 ± 5.47e-05 | 6 | 39% |
| gpu | vkCmdSetStencilReference | alternate values [trivial dynamic] | 0 ± 0 | | 1 | |
| cpu_record | vkCmdSetStencilReference | alternate values [trivial dynamic] | 25.87 ± 11.6 | | 1 | |
| gpu | vkCmdPipelineBarrier | buffer 64MiB transfer->compute, sync1 | 0 ± 0.0043 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | buffer 64MiB transfer->compute, sync1 | 279.3 ± 49.2 | | 1 | |
| gpu | pair barrier+barrier | copy 4MiB; barrier t->t; barrier color->fragment (two calls) | 5.238e+05 ± 4.26e+03 | | 1 | |
| cpu_record | pair barrier+barrier | copy 4MiB; barrier t->t; barrier color->fragment (two calls) | 1.318e+04 ± 56.5 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | image barriers | 0 ± 0 | image barriers: 0 ± 0 | 3 | 0% |
| cpu_record | vkCmdPipelineBarrier2 | image barriers | 164.3 ± 3.98 | image barriers: 64.52 ± 1.92 | 3 | 1% |
| gpu | vkCmdBeginRendering+End | only depth d32 1024, clear/store | 7.151e+05 ± 65.4 | | 1 | |
| cpu_record | vkCmdBeginRendering+End | only depth d32 1024, clear/store | 2.996e+04 ± 198 | | 1 | |
| gpu | vkCmdSetEvent2/vkCmdWaitEvents2 | set+wait, transfer->transfer, sync2 | 1383 ± 366 | | 1 | |
| cpu_record | vkCmdSetEvent2/vkCmdWaitEvents2 | set+wait, transfer->transfer, sync2 | 1209 ± 89.5 | | 1 | |
| gpu | vkCmdPipelineBarrier | memory all->all, sync1 | 0 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | memory all->all, sync1 | 292.3 ± 21.1 | | 1 | |
| gpu | reorder copies | copy A 4KiB; barrier; copy B 4KiB; barrier | 5222 ± 44.3 | | 1 | |
| cpu_record | reorder copies | copy A 4KiB; barrier; copy B 4KiB; barrier | 6182 ± 192 | | 1 | |
| gpu | vkCmdBindPipeline | graphics, switch state depth off<->on, +draw(3, 1px) [trivial] | 3518 ± 27 | | 1 | |
| cpu_record | vkCmdBindPipeline | graphics, switch state depth off<->on, +draw(3, 1px) [trivial] | 9117 ± 232 | | 1 | |
| gpu | pair barrier+barrier | idle: one barrier with both (merged) | 0 ± 0 | | 1 | |
| cpu_record | pair barrier+barrier | idle: one barrier with both (merged) | 348.3 ± 76.4 | | 1 | |
| gpu | vkCmdBlitImage | rgba16f, linear | 1.269e+05 | dst pixels: 0.2138 | 2 | 0% |
| cpu_record | vkCmdBlitImage | rgba16f, linear | 6275 | dst pixels: -9.004e-05 | 2 | 0% |
| gpu | vkCmdPushDescriptorSetKHR | 1 UBO, alternate offsets, +draw(3, 1px) [trivial] | 569.4 ± 102 | | 1 | |
| cpu_record | vkCmdPushDescriptorSetKHR | 1 UBO, alternate offsets, +draw(3, 1px) [trivial] | 1929 ± 570 | | 1 | |
| gpu | reorder copies | copy A 4MiB; barrier; copy B 4MiB; barrier | 1.054e+06 ± 7.95e+04 | | 1 | |
| cpu_record | reorder copies | copy A 4MiB; barrier; copy B 4MiB; barrier | 2.47e+04 ± 7.17e+03 | | 1 | |
| gpu | vkCmdBeginRenderPass+End | clear/dontcare | 128.5 | color attachments: 1.76e+05 | 2 | 0% |
| cpu_record | vkCmdBeginRenderPass+End | clear/dontcare | 1.369e+04 | color attachments: 4244 | 2 | 0% |
| gpu | vkCmdBlitImage | rgba8, nearest | 9.224e+04 ± 293 | | 1 | |
| cpu_record | vkCmdBlitImage | rgba8, nearest | 6135 ± 83.6 | | 1 | |
| gpu | vkCmdBindPipeline | graphics, same pipeline again [trivial] | 0 ± 0 | | 1 | |
| cpu_record | vkCmdBindPipeline | graphics, same pipeline again [trivial] | 1212 ± 42 | | 1 | |
| gpu | vkCmdSetViewport | alternate values [trivial dynamic] | 0 ± 0 | | 1 | |
| cpu_record | vkCmdSetViewport | alternate values [trivial dynamic] | 50.15 ± 15.5 | | 1 | |
| gpu | reorder copies | copy A 4KiB; copy B 4KiB; barrier | 3472 ± 651 | | 1 | |
| cpu_record | reorder copies | copy A 4KiB; copy B 4KiB; barrier | 4641 ± 856 | | 1 | |
| gpu | vkCmdPipelineBarrier | execution only all->all, sync1 | 0 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | execution only all->all, sync1 | 279.2 ± 59.1 | | 1 | |
| gpu | vkCmdSetDepthWriteEnable | alternate values [trivial dynamic] | 0 ± 0 | | 1 | |
| cpu_record | vkCmdSetDepthWriteEnable | alternate values [trivial dynamic] | 29.23 ± 9.15 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | image 1024 rgba8 undefined->color-attachment (discard), sync2 | 0 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | image 1024 rgba8 undefined->color-attachment (discard), sync2 | 289.9 ± 36.9 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | image 4096 rgba8 transfer-dst<->transfer-src, sync2 | 0 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | image 4096 rgba8 transfer-dst<->transfer-src, sync2 | 231.1 ± 27.8 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | buffer 64MiB transfer->transfer, sync2 | 0 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | buffer 64MiB transfer->transfer, sync2 | 239.2 ± 25.5 | | 1 | |
| gpu | pair clear+draw | pass(load) + vkCmdClearAttachments + draw [trivial] | 2.656e+05 ± 128 | | 1 | |
| cpu_record | pair clear+draw | pass(load) + vkCmdClearAttachments + draw [trivial] | 5.49e+04 ± 227 | | 1 | |
| gpu | pair clear+draw | pass(load op clear) + draw [trivial] | 2.679e+05 ± 45 | | 1 | |
| cpu_record | pair clear+draw | pass(load op clear) + draw [trivial] | 4.286e+04 ± 209 | | 1 | |
| gpu | vkCmdClearAttachments | depth, in pass | 1.758e+05 ± 143 | | 1 | |
| cpu_record | vkCmdClearAttachments | depth, in pass | 9001 ± 82.7 | | 1 | |
| gpu | vkCmdPushConstants | +draw | 1406 ± 2.56 | bytes: 0.02207 ± 0.0309 | 3 | 0% |
| cpu_record | vkCmdPushConstants | +draw | 2450 ± 26.6 | bytes: 0.2346 ± 0.322 | 3 | 1% |
| gpu | vkCmdBeginRenderPass+End | clear/store | 123.1 | color attachments: 1.76e+05 | 2 | 0% |
| cpu_record | vkCmdBeginRenderPass+End | clear/store | 1.366e+04 | color attachments: 4457 | 2 | 0% |
| gpu | vkCmdPipelineBarrier | memory color-attachment->fragment, sync1 | 0 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | memory color-attachment->fragment, sync1 | 283 ± 58.7 | | 1 | |
| gpu | vkCmdBindPipeline | compute, switch trivial<->medium, +dispatch(1) [trivial|medium] | 361.3 ± 232 | | 1 | |
| cpu_record | vkCmdBindPipeline | compute, switch trivial<->medium, +dispatch(1) [trivial|medium] | 1718 ± 223 | | 1 | |
| gpu | vkCmdBlitImage | rgba32f, linear | 7.017e+05 | dst pixels: 1.2e-05 | 2 | 0% |
| cpu_record | vkCmdBlitImage | rgba32f, linear | 6115 | dst pixels: 1.63e-05 | 2 | 0% |
| gpu | vkCmdSetScissor | alternate values [trivial dynamic] | 0 ± 0 | | 1 | |
| cpu_record | vkCmdSetScissor | alternate values [trivial dynamic] | 79.93 ± 12.8 | | 1 | |
| gpu | vkCmdSetColorBlendEnableEXT | alternate values, +draw(3, 1px) [trivial dynamic] | 1045 ± 29.3 | | 1 | |
| cpu_record | vkCmdSetColorBlendEnableEXT | alternate values, +draw(3, 1px) [trivial dynamic] | 3488 ± 310 | | 1 | |
| gpu | vkCmdDraw | 3 vertices, 1px, alone (the +draw baseline) [trivial dynamic] | 868.7 ± 228 | | 1 | |
| cpu_record | vkCmdDraw | 3 vertices, 1px, alone (the +draw baseline) [trivial dynamic] | 622.9 ± 134 | | 1 | |
| gpu | vkCmdDispatch | trivial | 238 ± 38 | groups of 64: 51.07 ± 4.01 | 4 | 17% |
| cpu_record | vkCmdDispatch | trivial | 1294 ± 157 | groups of 64: 0.03088 ± 0.0242 | 4 | 20% |
| gpu | vkCmdPipelineBarrier | memory compute->compute (same stage), sync1 | 0 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | memory compute->compute (same stage), sync1 | 284.8 ± 56.6 | | 1 | |
| gpu | vkCmdSetViewport | alternate values, +draw(3, 1px) [trivial dynamic] | 572.5 ± 237 | | 1 | |
| cpu_record | vkCmdSetViewport | alternate values, +draw(3, 1px) [trivial dynamic] | 2605 ± 610 | | 1 | |
| gpu | vkCmdSetDepthTestEnable | alternate values, +draw(3, 1px) [trivial dynamic] | 1022 ± 220 | | 1 | |
| cpu_record | vkCmdSetDepthTestEnable | alternate values, +draw(3, 1px) [trivial dynamic] | 2410 ± 547 | | 1 | |
| gpu | vkCmdDispatch | 1 group, alone (the +dispatch baseline) [trivial] | 274.3 ± 214 | | 1 | |
| cpu_record | vkCmdDispatch | 1 group, alone (the +dispatch baseline) [trivial] | 1099 ± 203 | | 1 | |
| gpu | reorder copies | copy A 64B; copy B 64B; barrier | 1384 ± 187 | | 1 | |
| cpu_record | reorder copies | copy A 64B; copy B 64B; barrier | 3695 ± 136 | | 1 | |
| gpu | vkCmdSetCullMode | alternate values [trivial dynamic] | 0 ± 0 | | 1 | |
| cpu_record | vkCmdSetCullMode | alternate values [trivial dynamic] | 40.88 ± 4.89 | | 1 | |
| gpu | vkCmdSetBlendConstants | alternate values [trivial dynamic] | 0 ± 0 | | 1 | |
| cpu_record | vkCmdSetBlendConstants | alternate values [trivial dynamic] | 35.36 ± 14 | | 1 | |
| gpu | vkCmdBindDescriptorSets | compute, 1 set, alternate [trivial] | 0 ± 0 | | 1 | |
| cpu_record | vkCmdBindDescriptorSets | compute, 1 set, alternate [trivial] | 116.1 ± 21.7 | | 1 | |
| gpu | vkCmdSetCullMode | alternate values, +draw(3, 1px) [trivial dynamic] | 640.3 ± 185 | | 1 | |
| cpu_record | vkCmdSetCullMode | alternate values, +draw(3, 1px) [trivial dynamic] | 2039 ± 256 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | memory compute->indirect+vertex-input, sync2 | 0 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | memory compute->indirect+vertex-input, sync2 | 231.1 ± 20.4 | | 1 | |
| gpu | vkCmdSetFrontFace | alternate values, +draw(3, 1px) [trivial dynamic] | 441.7 ± 256 | | 1 | |
| cpu_record | vkCmdSetFrontFace | alternate values, +draw(3, 1px) [trivial dynamic] | 1442 ± 255 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | memory color-attachment->fragment, sync2 | 0 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | memory color-attachment->fragment, sync2 | 229.1 ± 40.8 | | 1 | |
| gpu | vkCmdBindDescriptorSets | +draw | 718.1 ± 292 | sets: -33.59 ± 98.1 | 4 | 36% |
| cpu_record | vkCmdBindDescriptorSets | +draw | 1519 ± 303 | sets: 87.37 ± 115 | 4 | 19% |
| gpu | vkCmdDrawIndexed | 3 vertices, 1px [trivial, blend off, depth off] | 324.1 ± 241 | | 1 | |
| cpu_record | vkCmdDrawIndexed | 3 vertices, 1px [trivial, blend off, depth off] | 484.1 ± 104 | | 1 | |
| gpu | vkCmdBindVertexBuffers | 1 binding, alternate buffers, +draw(3, 1px) [trivial] | 888 ± 235 | | 1 | |
| cpu_record | vkCmdBindVertexBuffers | 1 binding, alternate buffers, +draw(3, 1px) [trivial] | 1483 ± 328 | | 1 | |
| gpu | vkCmdPipelineBarrier | buffer 64MiB transfer->transfer, sync1 | 0 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | buffer 64MiB transfer->transfer, sync1 | 315.4 ± 58.6 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | memory transfer->transfer (same stage), sync2 | 0 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | memory transfer->transfer (same stage), sync2 | 259.5 ± 32 | | 1 | |
| gpu | vkCmdBlitImage | rgba8, linear | 6.342e+04 | dst pixels: 0.1076 | 2 | 0% |
| cpu_record | vkCmdBlitImage | rgba8, linear | 6163 | dst pixels: -1.218e-05 | 2 | 0% |
| gpu | pair clear+draw | pass(dontcare) + draw [trivial] | 9.171e+04 ± 89.6 | | 1 | |
| cpu_record | pair clear+draw | pass(dontcare) + draw [trivial] | 2.187e+04 ± 3.7e+03 | | 1 | |
| gpu | vkCmdBeginRenderPass+End | dontcare/store | 2626 | color attachments: 6.84 | 2 | 0% |
| cpu_record | vkCmdBeginRenderPass+End | dontcare/store | 7451 | color attachments: 110.1 | 2 | 0% |
| gpu | vkCmdPipelineBarrier2 | execution only all->all, sync2 | 0 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | execution only all->all, sync2 | 261.3 ± 25.8 | | 1 | |
| gpu | vkCmdSetDescriptorBufferOffsetsEXT | offsets only, alternate [trivial] | 0 ± 0 | | 1 | |
| cpu_record | vkCmdSetDescriptorBufferOffsetsEXT | offsets only, alternate [trivial] | 57.08 ± 24.7 | | 1 | |
| gpu | vkCmdDispatchIndirect | 64 groups of 64 [trivial] | 4199 ± 311 | | 1 | |
| cpu_record | vkCmdDispatchIndirect | 64 groups of 64 [trivial] | 1465 ± 5.62 | | 1 | |
| gpu | pair clear+draw | pass(load) + draw [trivial] | 9.169e+04 ± 1.13e+04 | | 1 | |
| cpu_record | pair clear+draw | pass(load) + draw [trivial] | 3.479e+04 ± 182 | | 1 | |
| gpu | vkCmdSetEvent/vkCmdWaitEvents | reset, transfer->transfer, sync1 | 70.43 ± 59.7 | | 1 | |
| cpu_record | vkCmdSetEvent/vkCmdWaitEvents | reset, transfer->transfer, sync1 | 180.2 ± 47.3 | | 1 | |
| gpu | vkCmdBindPipeline | compute, same pipeline again, +dispatch(1) [trivial] | 359.4 ± 220 | | 1 | |
| cpu_record | vkCmdBindPipeline | compute, same pipeline again, +dispatch(1) [trivial] | 1315 ± 258 | | 1 | |
| gpu | vkCmdBindPipeline | graphics, switch shaders trivial<->medium, +draw(3, 1px) [trivial|medium] | 3651 ± 17.5 | | 1 | |
| cpu_record | vkCmdBindPipeline | graphics, switch shaders trivial<->medium, +draw(3, 1px) [trivial|medium] | 9174 ± 183 | | 1 | |
| gpu | vkCmdSetDepthCompareOp | alternate values, +draw(3, 1px) [trivial dynamic] | 510.2 ± 234 | | 1 | |
| cpu_record | vkCmdSetDepthCompareOp | alternate values, +draw(3, 1px) [trivial dynamic] | 1987 ± 471 | | 1 | |
| gpu | pair barrier+copy | copy 64B; barrier transfer->transfer | 941 ± 243 | | 1 | |
| cpu_record | pair barrier+copy | copy 64B; barrier transfer->transfer | 2426 ± 467 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | buffer 256B transfer->transfer, sync2 | 0 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | buffer 256B transfer->transfer, sync2 | 290.1 ± 14.4 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | memory compute->compute (same stage), sync2 | 0 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | memory compute->compute (same stage), sync2 | 300.4 ± 52.3 | | 1 | |
| gpu | vkCmdDrawIndexed | 98304 vertices, half the target [trivial, blend off, depth off] | 3692 ± 4.51 | | 1 | |
| cpu_record | vkCmdDrawIndexed | 98304 vertices, half the target [trivial, blend off, depth off] | 645.2 ± 2.93 | | 1 | |
| gpu | reorder copies | copy A 256KiB; barrier; copy B 256KiB; barrier | 6.454e+04 ± 1.01e+03 | | 1 | |
| cpu_record | reorder copies | copy A 256KiB; barrier; copy B 256KiB; barrier | 6424 ± 192 | | 1 | |
| gpu | vkCmdBeginRendering+End | 1 color rgba8 + depth d32 1024, clear/store | 8.911e+05 ± 74.1 | | 1 | |
| cpu_record | vkCmdBeginRendering+End | 1 color rgba8 + depth d32 1024, clear/store | 4.015e+04 ± 217 | | 1 | |
| gpu | reorder copies | copy A 256KiB; copy B 256KiB; barrier | 6.402e+04 ± 1e+03 | | 1 | |
| cpu_record | reorder copies | copy A 256KiB; copy B 256KiB; barrier | 5273 ± 105 | | 1 | |
| gpu | vkCmdSetEvent/vkCmdWaitEvents | set, transfer->transfer, sync1 | 70.41 ± 62.9 | | 1 | |
| cpu_record | vkCmdSetEvent/vkCmdWaitEvents | set, transfer->transfer, sync1 | 528.8 ± 316 | | 1 | |
| gpu | vkCmdSetFrontFace | alternate values [trivial dynamic] | 0 ± 0 | | 1 | |
| cpu_record | vkCmdSetFrontFace | alternate values [trivial dynamic] | 33.09 ± 6.92 | | 1 | |
| gpu | vkCmdPipelineBarrier | memory transfer->transfer (same stage), sync1 | 0 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | memory transfer->transfer (same stage), sync1 | 287.8 ± 39.4 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | buffer 64MiB transfer->compute, sync2 | 0 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | buffer 64MiB transfer->compute, sync2 | 227.2 ± 32.7 | | 1 | |
| gpu | vkCmdClearDepthStencilImage | depth d32 1024x1024 | 7.017e+05 ± 0 | | 1 | |
| cpu_record | vkCmdClearDepthStencilImage | depth d32 1024x1024 | 3852 ± 14.7 | | 1 | |
| gpu | pair barrier+barrier | copy 4MiB; one barrier with both (merged) | 5.239e+05 ± 5.67e+03 | | 1 | |
| cpu_record | pair barrier+barrier | copy 4MiB; one barrier with both (merged) | 1.282e+04 ± 111 | | 1 | |
| gpu | vkCmdSetDepthCompareOp | alternate values [trivial dynamic] | 0 ± 0 | | 1 | |
| cpu_record | vkCmdSetDepthCompareOp | alternate values [trivial dynamic] | 29.59 ± 16.1 | | 1 | |
| gpu | vkCmdBeginRendering+End | 1 color rgba8 + depth, dontcare/store, +draw(3, half the target) | 9.136e+04 ± 76.9 | | 1 | |
| cpu_record | vkCmdBeginRendering+End | 1 color rgba8 + depth, dontcare/store, +draw(3, half the target) | 2.605e+04 ± 130 | | 1 | |
| gpu | reorder copies | copy A 64B; barrier; copy B 64B; barrier | 2664 ± 178 | | 1 | |
| cpu_record | reorder copies | copy A 64B; barrier; copy B 64B; barrier | 5491 ± 156 | | 1 | |
| gpu | pair barrier+barrier | copy 4KiB; barrier t->t; barrier color->fragment (two calls) | 1872 ± 342 | | 1 | |
| cpu_record | pair barrier+barrier | copy 4KiB; barrier t->t; barrier color->fragment (two calls) | 3917 ± 140 | | 1 | |
| gpu | vkCmdSetColorWriteMaskEXT | alternate values [trivial dynamic] | 0 ± 0 | | 1 | |
| cpu_record | vkCmdSetColorWriteMaskEXT | alternate values [trivial dynamic] | 57.46 ± 43 | | 1 | |
| gpu | vkCmdBindDescriptorBuffersEXT+Offsets | bind buffers + set offsets, +draw(3, 1px) [trivial] | 625.1 ± 247 | | 1 | |
| cpu_record | vkCmdBindDescriptorBuffersEXT+Offsets | bind buffers + set offsets, +draw(3, 1px) [trivial] | 1440 ± 351 | | 1 | |
| gpu | vkCmdSetDepthBias | alternate values [trivial dynamic] | 0 ± 0 | | 1 | |
| cpu_record | vkCmdSetDepthBias | alternate values [trivial dynamic] | 46.7 ± 9.01 | | 1 | |
| gpu | vkCmdPipelineBarrier | image 1024 rgba8 color-attachment<->shader-read, sync1 | 0 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | image 1024 rgba8 color-attachment<->shader-read, sync1 | 283.5 ± 64.9 | | 1 | |
| gpu | vkCmdBeginRendering+End | 1 color rgba8 + depth d32 1024, load/store | 2743 ± 82.6 | | 1 | |
| cpu_record | vkCmdBeginRendering+End | 1 color rgba8 + depth d32 1024, load/store | 8794 ± 1.13e+03 | | 1 | |
| gpu | vkCmdBindPipeline | compute, switch trivial<->medium [trivial|medium] | 218.9 ± 62.4 | | 1 | |
| cpu_record | vkCmdBindPipeline | compute, switch trivial<->medium [trivial|medium] | 139.6 ± 38 | | 1 | |
| gpu | vkCmdBlitImage | rgba8->rgba16f, linear | 3.509e+05 ± 177 | | 1 | |
| cpu_record | vkCmdBlitImage | rgba8->rgba16f, linear | 6184 ± 85.8 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | memory all->all, sync2 | 0 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | memory all->all, sync2 | 275.4 ± 48.3 | | 1 | |
| gpu | vkCmdSetScissor | alternate values, +draw(3, 1px) [trivial dynamic] | 616.7 ± 194 | | 1 | |
| cpu_record | vkCmdSetScissor | alternate values, +draw(3, 1px) [trivial dynamic] | 2319 ± 330 | | 1 | |
| gpu | vkCmdPipelineBarrier | memory compute->indirect+vertex-input, sync1 | 0 ± 0 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | memory compute->indirect+vertex-input, sync1 | 285 ± 52.4 | | 1 | |
| gpu | vkCmdBeginRendering+End | only depth d32 1024, load/store | 2958 ± 108 | | 1 | |
| cpu_record | vkCmdBeginRendering+End | only depth d32 1024, load/store | 1.222e+04 ± 2.38e+03 | | 1 | |
| gpu | vkCmdSetDepthWriteEnable | alternate values, +draw(3, 1px) [trivial dynamic] | 1022 ± 234 | | 1 | |
| cpu_record | vkCmdSetDepthWriteEnable | alternate values, +draw(3, 1px) [trivial dynamic] | 2109 ± 347 | | 1 | |
| gpu | vkCmdBindPipeline | graphics, switch state depth off<->on [trivial] | 0 ± 0 | | 1 | |
| cpu_record | vkCmdBindPipeline | graphics, switch state depth off<->on [trivial] | 1207 ± 21.3 | | 1 | |
| cpu | vkQueueSubmit | empty | 3.942e+04 ± 9.36e+03 | command buffers: 5941 ± 1.27e+03 | 7 | 33% |
| cpu | vkQueueSubmit | fill64 | 8.305e+04 ± 9.68e+03 | command buffers: 8437 ± 1.1e+03 | 7 | 28% |
| cpu | vkQueueSubmit2 | empty | 7.593e+04 ± 8.29e+03 | command buffers: 7862 ± 951 | 7 | 22% |
| cpu | vkQueueSubmit2 | fill64 | 7.922e+04 ± 9.07e+03 | command buffers: 8315 ± 1.05e+03 | 7 | 30% |
| cpu | vkQueueSubmit2 | 1 command buffer empty, timeline signal | 7.97e+04 ± 1.09e+04 | | 1 | |
| cpu | vkWaitForFences | signaled fence | 1942 ± 310 | | 1 | |
| cpu | vkGetFenceStatus | signaled fence | 30.52 ± 1.72 | | 1 | |
| cpu | vkResetFences | unsignaled fence | 15.57 ± 0.873 | | 1 | |
| cpu | vkGetSemaphoreCounterValue | timeline | 76.25 ± 4.59 | | 1 | |
| cpu | vkWaitSemaphores | value reached | 1258 ± 116 | | 1 | |
| cpu | vkSignalSemaphore | host signal | 108.8 ± 3.61 | | 1 | |
| cpu | vkWaitForFences | submit+wait round trip | 1.786e+05 ± 2.16e+04 | | 1 | |
| cpu | vkWaitSemaphores | submit+wait round trip | 2.16e+05 ± 2.06e+04 | | 1 | |
| cpu | vkQueueWaitIdle | submit+wait round trip | 2.156e+05 ± 5.08e+04 | | 1 | |
