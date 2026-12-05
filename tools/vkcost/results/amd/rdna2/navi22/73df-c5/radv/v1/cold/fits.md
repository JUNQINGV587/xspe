| metric | command | group | A | per category | points | worst residual |
|---|---|---|---|---|---|---|
| gpu | vkCmdDraw | medium, blend off, depth off | 56.31 ± 26.7 | vertices: 0.03243 ± 0.0092; pixels: 0.01275 ± 0.00372 | 8 | 80% |
| cpu_record | vkCmdDraw | medium, blend off, depth off | 16.7 ± 0.933 | vertices: 4.486e-06 ± 1.64e-06; pixels: 6.147e-06 ± 2.5e-06 | 8 | 14% |
| gpu | vkCmdBindDescriptorSets | alone | -0.002991 ± 0.00744 | sets: -0.007477 ± 0.00411 | 4 | 55% |
| cpu_record | vkCmdBindDescriptorSets | alone | 6.477 ± 0.0298 | sets: 3.124 ± 0.0135 | 4 | 0% |
| gpu | vkCmdDraw | trivial, blend on, depth on | 19.3 ± 8.22 | vertices: 0.03807 ± 0.00936; pixels: 0.0161 ± 0.00446 | 8 | 76% |
| cpu_record | vkCmdDraw | trivial, blend on, depth on | 16.57 ± 0.962 | vertices: 4.595e-06 ± 1.71e-06; pixels: 6.411e-06 ± 2.59e-06 | 8 | 14% |
| gpu | vkCmdDraw | trivial, blend off, depth on | 30.61 ± 16.1 | vertices: 0.03168 ± 0.00927; pixels: 0.00699 ± 0.00231 | 8 | 82% |
| cpu_record | vkCmdDraw | trivial, blend off, depth on | 16.7 ± 0.956 | vertices: 4.566e-06 ± 1.69e-06; pixels: 6.056e-06 ± 2.56e-06 | 8 | 13% |
| gpu | vkCmdDraw | medium, blend off, depth on | 13.94 ± 6.01 | vertices: 0.03696 ± 0.00883; pixels: 0.01283 ± 0.00358 | 8 | 78% |
| cpu_record | vkCmdDraw | medium, blend off, depth on | 16.67 ± 0.954 | vertices: 4.561e-06 ± 1.69e-06; pixels: 6.24e-06 ± 2.56e-06 | 8 | 14% |
| gpu | vkCmdPipelineBarrier2 | memory transfer->fragment, sync2 | 0.28 ± 0.455 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | memory transfer->fragment, sync2 | 25.2 ± 0 | | 1 | |
| gpu | vkCmdBeginRendering+End | clear/dontcare | 1015 ± 290 | color attachments: 1983 ± 153 | 4 | 5% |
| cpu_record | vkCmdBeginRendering+End | clear/dontcare | 310.6 ± 6.41 | color attachments: 801 ± 3.48 | 4 | 0% |
| gpu | vkCmdDraw | trivial, blend on, depth off | 13.93 ± 6.21 | vertices: 0.0383 ± 0.00966; pixels: 0.01445 ± 0.00419 | 8 | 76% |
| cpu_record | vkCmdDraw | trivial, blend on, depth off | 16.64 ± 0.937 | vertices: 4.548e-06 ± 1.66e-06; pixels: 6.342e-06 ± 2.52e-06 | 8 | 13% |
| gpu | vkCmdBeginRendering+End | load/dontcare | -17.65 ± 21.6 | color attachments: 169 ± 13.4 | 4 | 10% |
| cpu_record | vkCmdBeginRendering+End | load/dontcare | 203.4 ± 12.7 | color attachments: 44.98 ± 5.27 | 4 | 4% |
| gpu | vkCmdPipelineBarrier | memory transfer->fragment, sync1 | 1.01 ± 0.449 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | memory transfer->fragment, sync1 | 29.21 ± 0.112 | | 1 | |
| gpu | vkCmdDraw | medium, blend on, depth off | 19.8 ± 8.26 | vertices: 0.03795 ± 0.00914; pixels: 0.01563 ± 0.00425 | 8 | 76% |
| cpu_record | vkCmdDraw | medium, blend on, depth off | 16.6 ± 0.961 | vertices: 4.844e-06 ± 1.72e-06; pixels: 6.324e-06 ± 2.58e-06 | 8 | 14% |
| gpu | pair copy+copy | two calls, disjoint | 125.8 ± 29.5 | bytes: 0.001433 ± 0.000355 | 4 | 29% |
| cpu_record | pair copy+copy | two calls, disjoint | 49.8 ± 36 | bytes: 4.49e-05 ± 4.16e-05 | 4 | 88% |
| gpu | vkCmdBeginRendering+End | dontcare/store | 73.17 ± 64.6 | color attachments: 123.6 ± 33.3 | 4 | 21% |
| cpu_record | vkCmdBeginRendering+End | dontcare/store | 198.5 ± 15.9 | color attachments: 48.08 ± 6.69 | 4 | 5% |
| gpu | vkCmdSetBlendConstants | alternate values, +draw(3, 1px) [trivial dynamic] | 186 ± 26.7 | | 1 | |
| cpu_record | vkCmdSetBlendConstants | alternate values, +draw(3, 1px) [trivial dynamic] | 23.5 ± 0.301 | | 1 | |
| gpu | vkCmdDrawIndexedIndirect | half the target | -52.74 ± 18.6 | draws: 3252 ± 9.73 | 4 | 0% |
| cpu_record | vkCmdDrawIndexedIndirect | half the target | 22.73 ± 0.62 | draws: 0.154 ± 0.0239 | 4 | 5% |
| gpu | vkCmdBeginRenderPass+End | load/dontcare | 88.01 | color attachments: 133.7 | 2 | 0% |
| cpu_record | vkCmdBeginRenderPass+End | load/dontcare | 222.8 | color attachments: 77.56 | 2 | 0% |
| gpu | vkCmdDraw | heavy, blend off, depth on | 29.34 ± 9.79 | vertices: 0.02973 ± 0.00611; pixels: 0.3 ± 0.0523 | 8 | 57% |
| cpu_record | vkCmdDraw | heavy, blend off, depth on | 16.48 ± 2.26 | vertices: 5.443e-06 ± 4.49e-06; pixels: 2.648e-05 ± 7.88e-06 | 8 | 44% |
| gpu | vkCmdPipelineBarrier | image 1024 d32 depth-attachment<->shader-read, sync1 | 0.27 ± 0.39 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | image 1024 d32 depth-attachment<->shader-read, sync1 | 40.62 ± 0.177 | | 1 | |
| gpu | vkCmdBindPipeline | graphics, switch shaders trivial<->medium [trivial|medium] | -0.02 ± 0.0236 | | 1 | |
| cpu_record | vkCmdBindPipeline | graphics, switch shaders trivial<->medium [trivial|medium] | 52.96 ± 0.632 | | 1 | |
| gpu | vkCmdDraw | medium, blend on, depth on | 69.76 ± 27.9 | vertices: 0.0345 ± 0.00876; pixels: 0.0153 ± 0.00404 | 8 | 78% |
| cpu_record | vkCmdDraw | medium, blend on, depth on | 16.67 ± 0.951 | vertices: 4.463e-06 ± 1.68e-06; pixels: 6.403e-06 ± 2.56e-06 | 8 | 13% |
| gpu | vkCmdPipelineBarrier | image 4096 rgba8 transfer-dst<->transfer-src, sync1 | 0.21 ± 0.254 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | image 4096 rgba8 transfer-dst<->transfer-src, sync1 | 38.47 ± 0.112 | | 1 | |
| gpu | pair barrier+barrier | copy 256KiB; barrier t->t; barrier color->fragment (two calls) | 1761 ± 4.75 | | 1 | |
| cpu_record | pair barrier+barrier | copy 256KiB; barrier t->t; barrier color->fragment (two calls) | 273.2 ± 0.413 | | 1 | |
| gpu | vkCmdClearAttachments | color, in pass | 512.9 | pixels: 0.002341 | 2 | 0% |
| cpu_record | vkCmdClearAttachments | color, in pass | 566.3 | pixels: 0.0001994 | 2 | 0% |
| gpu | vkCmdSetEvent/vkCmdWaitEvents | set+wait+reset, transfer->transfer, sync1 | 2294 ± 1.09 | | 1 | |
| cpu_record | vkCmdSetEvent/vkCmdWaitEvents | set+wait+reset, transfer->transfer, sync1 | 94.44 ± 1.75 | | 1 | |
| gpu | vkCmdBindDescriptorSets | compute, 1 set, alternate, +dispatch(1) [trivial] | 11.1 ± 2.46 | | 1 | |
| cpu_record | vkCmdBindDescriptorSets | compute, 1 set, alternate, +dispatch(1) [trivial] | 27.41 ± 0.502 | | 1 | |
| gpu | pair barrier+barrier | idle: barrier t->t; barrier color->fragment (two calls) | 0.3 ± 0.0591 | | 1 | |
| cpu_record | pair barrier+barrier | idle: barrier t->t; barrier color->fragment (two calls) | 49.25 ± 0.224 | | 1 | |
| gpu | vkCmdBindIndexBuffer | uint32, alternate offsets, +draw(3, 1px) [trivial] | 72.82 ± 35 | | 1 | |
| cpu_record | vkCmdBindIndexBuffer | uint32, alternate offsets, +draw(3, 1px) [trivial] | 19.9 ± 0.065 | | 1 | |
| gpu | pair barrier+barrier | copy 64B; barrier t->t; barrier color->fragment (two calls) | 1406 ± 1.48 | | 1 | |
| cpu_record | pair barrier+barrier | copy 64B; barrier t->t; barrier color->fragment (two calls) | 93.76 ± 0.419 | | 1 | |
| gpu | vkCmdBeginRendering+End | 1 color rgba8 + depth, load/store, +draw(3, half the target) | 3209 ± 47.1 | | 1 | |
| cpu_record | vkCmdBeginRendering+End | 1 color rgba8 + depth, load/store, +draw(3, half the target) | 426.1 ± 2.21 | | 1 | |
| gpu | vkCmdDraw | 3 vertices, 1px, alone (the +draw baseline) [trivial] | 20.43 ± 34.8 | | 1 | |
| cpu_record | vkCmdDraw | 3 vertices, 1px, alone (the +draw baseline) [trivial] | 16.58 ± 0.165 | | 1 | |
| gpu | vkCmdPipelineBarrier | image 4096 rgba8 transfer-dst<->general, sync1 | 0.19 ± 0.236 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | image 4096 rgba8 transfer-dst<->general, sync1 | 39.72 ± 0.236 | | 1 | |
| gpu | vkCmdDraw | heavy, blend off, depth off | 17.52 ± 5.17 | vertices: 0.03497 ± 0.00625; pixels: 0.3088 ± 0.0503 | 8 | 54% |
| cpu_record | vkCmdDraw | heavy, blend off, depth off | 16.45 ± 2.23 | vertices: 5.676e-06 ± 4.47e-06; pixels: 2.697e-05 ± 7.83e-06 | 8 | 44% |
| gpu | vkCmdDraw | trivial, blend off, depth off | 19.79 ± 9.8 | vertices: 0.03288 ± 0.00893; pixels: 0.006996 ± 0.00224 | 8 | 81% |
| cpu_record | vkCmdDraw | trivial, blend off, depth off | 16.69 ± 0.919 | vertices: 4.397e-06 ± 1.62e-06; pixels: 6.148e-06 ± 2.46e-06 | 8 | 13% |
| gpu | vkCmdPushDescriptorSetKHR | 1 UBO, alternate offsets [trivial] | -0.01 ± 0 | | 1 | |
| cpu_record | vkCmdPushDescriptorSetKHR | 1 UBO, alternate offsets [trivial] | 20.72 ± 0.0532 | | 1 | |
| gpu | vkCmdCopyBufferToImage | rgba8, src host-visible | 664.1 ± 250 | bytes: 0.008505 ± 0.00465 | 6 | 77% |
| cpu_record | vkCmdCopyBufferToImage | rgba8, src host-visible | 1217 ± 12.6 | bytes: 6.245e-06 ± 5.93e-07 | 6 | 4% |
| gpu | vkCmdDraw | heavy, blend on, depth off | 18.59 ± 5.52 | vertices: 0.03498 ± 0.00632; pixels: 0.309 ± 0.0508 | 8 | 55% |
| cpu_record | vkCmdDraw | heavy, blend on, depth off | 16.45 ± 2.24 | vertices: 5.488e-06 ± 4.46e-06; pixels: 2.658e-05 ± 7.82e-06 | 8 | 44% |
| gpu | vkCmdDraw | heavy, blend on, depth on | 13.97 ± 4.28 | vertices: 0.03352 ± 0.00607; pixels: 0.2928 ± 0.049 | 8 | 57% |
| cpu_record | vkCmdDraw | heavy, blend on, depth on | 16.52 ± 2.23 | vertices: 5.432e-06 ± 4.44e-06; pixels: 2.641e-05 ± 7.78e-06 | 8 | 44% |
| gpu | pair barrier+copy | copy 4KiB; barrier transfer->transfer | 1211 ± 11.6 | | 1 | |
| cpu_record | pair barrier+copy | copy 4KiB; barrier transfer->transfer | 216.3 ± 0.408 | | 1 | |
| gpu | vkCmdBindPipeline | graphics, switch state blend off<->on [trivial] | -0.04 ± 0.0177 | | 1 | |
| cpu_record | vkCmdBindPipeline | graphics, switch state blend off<->on [trivial] | 52.2 ± 0.597 | | 1 | |
| gpu | pair barrier+barrier | copy 4KiB; one barrier with both (merged) | 1306 ± 0.171 | | 1 | |
| cpu_record | pair barrier+barrier | copy 4KiB; one barrier with both (merged) | 248.8 ± 2.18 | | 1 | |
| gpu | vkCmdBeginRendering+End | 1 color rgba8 + depth, clear/store, +draw(3, half the target) | 8682 ± 137 | | 1 | |
| cpu_record | vkCmdBeginRendering+End | 1 color rgba8 + depth, clear/store, +draw(3, half the target) | 1669 ± 9.86 | | 1 | |
| gpu | pair clear+draw | pass(load op clear), no draw [trivial] | 3107 ± 57.5 | | 1 | |
| cpu_record | pair clear+draw | pass(load op clear), no draw [trivial] | 1178 ± 14 | | 1 | |
| gpu | vkCmdDispatch | medium | 10.66 ± 3.86 | groups of 64: 0.6436 ± 0.147 | 4 | 49% |
| cpu_record | vkCmdDispatch | medium | 13.96 ± 0.0269 | groups of 64: 2.651e-05 ± 3.35e-06 | 4 | 0% |
| gpu | pair barrier+copy | copy 4MiB; barrier transfer->transfer | 9943 ± 3.4 | | 1 | |
| cpu_record | pair barrier+copy | copy 4MiB; barrier transfer->transfer | 216.6 ± 0.313 | | 1 | |
| gpu | vkCmdPipelineBarrier | image 1024 rgba8 undefined->color-attachment (discard), sync1 | 1003 ± 15.6 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | image 1024 rgba8 undefined->color-attachment (discard), sync1 | 266.1 ± 1.62 | | 1 | |
| gpu | pair copy+copy | one call, two regions | 122.2 ± 23.5 | bytes: 0.001532 ± 0.000307 | 4 | 24% |
| cpu_record | pair copy+copy | one call, two regions | 33.94 ± 26.5 | bytes: 4.519e-05 ± 4.15e-05 | 4 | 91% |
| gpu | vkCmdPipelineBarrier2 | buffer barriers | 0.653 ± 0.219 | buffer barriers: -0.02547 ± 0.0195 | 5 | 55% |
| cpu_record | vkCmdPipelineBarrier2 | buffer barriers | 17.89 ± 0.516 | buffer barriers: 6.905 ± 0.148 | 5 | 3% |
| gpu | vkCmdBindPipeline | compute, same pipeline again [trivial] | -0.02 ± 0.00591 | | 1 | |
| cpu_record | vkCmdBindPipeline | compute, same pipeline again [trivial] | 3.82 ± 0.337 | | 1 | |
| gpu | vkCmdPipelineBarrier | buffer 256B transfer->transfer, sync1 | 0.89 ± 0.396 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | buffer 256B transfer->transfer, sync1 | 28.64 ± 0.224 | | 1 | |
| gpu | vkCmdDispatch | heavy | 61.54 ± 3.02 | groups of 64: 14.4 ± 0.337 | 4 | 5% |
| cpu_record | vkCmdDispatch | heavy | 14.13 ± 0.111 | groups of 64: 6.331e-05 ± 1.43e-05 | 4 | 1% |
| gpu | vkCmdCopyBuffer | src host-visible | 64.61 ± 27.1 | bytes: 0.01588 ± 0.00467 | 6 | 54% |
| cpu_record | vkCmdCopyBuffer | src host-visible | 21.8 ± 0.174 | bytes: 3.701e-07 ± 1.25e-08 | 6 | 3% |
| gpu | vkCmdBeginRendering+End | load/store | 0.9148 ± 19 | color attachments: 162.8 ± 11.4 | 4 | 8% |
| cpu_record | vkCmdBeginRendering+End | load/store | 199.3 ± 12.6 | color attachments: 47.43 ± 5.26 | 4 | 4% |
| gpu | vkCmdPipelineBarrier2 | image 1024 rgba8 color-attachment<->shader-read, sync2 | 0.27 ± 0.396 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | image 1024 rgba8 color-attachment<->shader-read, sync2 | 43.06 ± 0.0236 | | 1 | |
| gpu | vkCmdSetStencilReference | alternate values, +draw(3, 1px) [trivial dynamic] | 20.4 ± 7.12 | | 1 | |
| cpu_record | vkCmdSetStencilReference | alternate values, +draw(3, 1px) [trivial dynamic] | 17.65 ± 0.331 | | 1 | |
| gpu | vkCmdPushConstants | alone | -0.008864 ± 0.0018 | bytes: -5.337e-05 ± 3.53e-05 | 4 | 23% |
| cpu_record | vkCmdPushConstants | alone | 5.416 ± 0.364 | bytes: 0.01582 ± 0.00586 | 4 | 10% |
| gpu | vkCmdDrawIndirect | half the target | -23.61 ± 21 | draws: 3242 ± 10.9 | 4 | 1% |
| cpu_record | vkCmdDrawIndirect | half the target | 23.66 ± 0.677 | draws: 0.1589 ± 0.026 | 4 | 5% |
| gpu | vkCmdBeginRenderPass+End | dontcare/dontcare | 88.11 | color attachments: 133.6 | 2 | 0% |
| cpu_record | vkCmdBeginRenderPass+End | dontcare/dontcare | 223.7 | color attachments: 76.76 | 2 | 0% |
| gpu | vkCmdBeginRendering+End | dontcare/dontcare | 26.86 ± 14.5 | color attachments: 154.1 ± 8.27 | 4 | 6% |
| cpu_record | vkCmdBeginRendering+End | dontcare/dontcare | 200.8 ± 13.1 | color attachments: 46.42 ± 5.47 | 4 | 4% |
| gpu | vkCmdSetColorBlendEnableEXT | alternate values [trivial dynamic] | -0.04 ± 0.0177 | | 1 | |
| cpu_record | vkCmdSetColorBlendEnableEXT | alternate values [trivial dynamic] | 3.82 ± 0 | | 1 | |
| gpu | vkCmdSetDepthTestEnable | alternate values [trivial dynamic] | -0.01 ± 0.0177 | | 1 | |
| cpu_record | vkCmdSetDepthTestEnable | alternate values [trivial dynamic] | 3.63 ± 0.904 | | 1 | |
| gpu | vkCmdDrawIndexedIndirect | 1px | 1.101 ± 10.8 | draws: 24.31 ± 5.76 | 4 | 49% |
| cpu_record | vkCmdDrawIndexedIndirect | 1px | 20.56 ± 0.35 | draws: 0.05398 ± 0.0117 | 4 | 3% |
| gpu | vkCmdBindPipeline | graphics, same pipeline again, +draw(3, 1px) [trivial] | 15.34 ± 20.4 | | 1 | |
| cpu_record | vkCmdBindPipeline | graphics, same pipeline again, +draw(3, 1px) [trivial] | 54.13 ± 0.437 | | 1 | |
| gpu | reorder copies | copy A 4MiB; copy B 4MiB; barrier | 1.904e+04 ± 6.21 | | 1 | |
| cpu_record | reorder copies | copy A 4MiB; copy B 4MiB; barrier | 425.8 ± 1.12 | | 1 | |
| gpu | pair barrier+barrier | copy 256KiB; one barrier with both (merged) | 1749 ± 10.7 | | 1 | |
| cpu_record | pair barrier+barrier | copy 256KiB; one barrier with both (merged) | 249 ± 2.01 | | 1 | |
| gpu | vkCmdCopyBuffer | src device-local | 43.18 ± 16.6 | bytes: 0.001609 ± 0.000581 | 6 | 74% |
| cpu_record | vkCmdCopyBuffer | src device-local | 25.06 ± 11.5 | bytes: 3.24e-06 ± 2.54e-06 | 6 | 88% |
| gpu | vkCmdBeginRendering+End | clear/store | 1820 ± 540 | color attachments: 1690 ± 264 | 4 | 10% |
| cpu_record | vkCmdBeginRendering+End | clear/store | 304 ± 6.07 | color attachments: 803 ± 3.3 | 4 | 0% |
| gpu | pair barrier+barrier | copy 64B; one barrier with both (merged) | 1402 ± 4.52 | | 1 | |
| cpu_record | pair barrier+barrier | copy 64B; one barrier with both (merged) | 74.05 ± 0.591 | | 1 | |
| gpu | vkCmdBeginRenderPass+End | load/store | 87.97 | color attachments: 133.7 | 2 | 0% |
| cpu_record | vkCmdBeginRenderPass+End | load/store | 222.8 | color attachments: 77.2 | 2 | 0% |
| gpu | vkCmdDrawIndirect | 1px | 14.83 ± 1.86 | draws: 19.98 ± 0.663 | 4 | 6% |
| cpu_record | vkCmdDrawIndirect | 1px | 21.28 ± 0.218 | draws: 0.05592 ± 0.00729 | 4 | 2% |
| gpu | vkCmdBindDescriptorSets | 1 set, one dynamic UBO offset, alternate offsets [trivial] | -0.04 ± 0.0177 | | 1 | |
| cpu_record | vkCmdBindDescriptorSets | 1 set, one dynamic UBO offset, alternate offsets [trivial] | 13.54 ± 0.0827 | | 1 | |
| gpu | vkCmdSetEvent2/vkCmdWaitEvents2 | reset, transfer->transfer, sync2 | 564.8 ± 0.254 | | 1 | |
| cpu_record | vkCmdSetEvent2/vkCmdWaitEvents2 | reset, transfer->transfer, sync2 | 11.58 ± 0.118 | | 1 | |
| gpu | vkCmdSetEvent2/vkCmdWaitEvents2 | set+wait+reset, transfer->transfer, sync2 | 2290 ± 0.945 | | 1 | |
| cpu_record | vkCmdSetEvent2/vkCmdWaitEvents2 | set+wait+reset, transfer->transfer, sync2 | 62.35 ± 0.0532 | | 1 | |
| gpu | vkCmdSetDescriptorBufferOffsetsEXT | offsets only, alternate, +draw(3, 1px) [trivial] | 72.11 ± 24.4 | | 1 | |
| cpu_record | vkCmdSetDescriptorBufferOffsetsEXT | offsets only, alternate, +draw(3, 1px) [trivial] | 27.28 ± 0.224 | | 1 | |
| gpu | vkCmdSetEvent2/vkCmdWaitEvents2 | set, transfer->transfer, sync2 | 564.8 ± 0.496 | | 1 | |
| cpu_record | vkCmdSetEvent2/vkCmdWaitEvents2 | set, transfer->transfer, sync2 | 13.46 ± 0.307 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | image 1024 d32 depth-attachment<->shader-read, sync2 | 0.26 ± 0.0118 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | image 1024 d32 depth-attachment<->shader-read, sync2 | 36.57 ± 0.112 | | 1 | |
| gpu | vkCmdSetDepthBias | alternate values, +draw(3, 1px) [trivial dynamic] | 124.5 ± 22.3 | | 1 | |
| cpu_record | vkCmdSetDepthBias | alternate values, +draw(3, 1px) [trivial dynamic] | 26.39 ± 5.2 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | image 4096 rgba8 transfer-dst<->general, sync2 | 0.14 ± 0.0473 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | image 4096 rgba8 transfer-dst<->general, sync2 | 34.81 ± 0.549 | | 1 | |
| gpu | vkCmdSetColorWriteMaskEXT | alternate values, +draw(3, 1px) [trivial dynamic] | 109.7 ± 54.5 | | 1 | |
| cpu_record | vkCmdSetColorWriteMaskEXT | alternate values, +draw(3, 1px) [trivial dynamic] | 102.3 ± 0.673 | | 1 | |
| gpu | vkCmdClearColorImage | color | 1644 ± 205 | bytes: 0.001395 ± 8.13e-05 | 5 | 12% |
| cpu_record | vkCmdClearColorImage | color | 1201 ± 2.97 | bytes: -5.088e-07 ± 9.33e-08 | 5 | 1% |
| gpu | vkCmdSetEvent/vkCmdWaitEvents | set+wait, transfer->transfer, sync1 | 1949 ± 0.0354 | | 1 | |
| cpu_record | vkCmdSetEvent/vkCmdWaitEvents | set+wait, transfer->transfer, sync1 | 82.81 ± 0.703 | | 1 | |
| gpu | vkCmdBindPipeline | graphics, switch state blend off<->on, +draw(3, 1px) [trivial] | 245.1 ± 28.6 | | 1 | |
| cpu_record | vkCmdBindPipeline | graphics, switch state blend off<->on, +draw(3, 1px) [trivial] | 241.3 ± 11.7 | | 1 | |
| gpu | vkCmdBindIndexBuffer | uint32, alternate offsets [trivial] | -0.01 ± 0.0236 | | 1 | |
| cpu_record | vkCmdBindIndexBuffer | uint32, alternate offsets [trivial] | 4.59 ± 0.26 | | 1 | |
| gpu | vkCmdBindDescriptorSets | 1 set, one dynamic UBO offset, alternate offsets, +draw(3, 1px) [trivial] | 105.1 ± 49.3 | | 1 | |
| cpu_record | vkCmdBindDescriptorSets | 1 set, one dynamic UBO offset, alternate offsets, +draw(3, 1px) [trivial] | 42.9 ± 1.25 | | 1 | |
| gpu | vkCmdBindVertexBuffers | 1 binding, alternate buffers [trivial] | -0.02 ± 0.0236 | | 1 | |
| cpu_record | vkCmdBindVertexBuffers | 1 binding, alternate buffers [trivial] | 7.83 ± 0.112 | | 1 | |
| gpu | vkCmdBindDescriptorBuffersEXT+Offsets | bind buffers + set offsets [trivial] | -0.01 ± 0.0177 | | 1 | |
| cpu_record | vkCmdBindDescriptorBuffersEXT+Offsets | bind buffers + set offsets [trivial] | 7.45 ± 0.337 | | 1 | |
| gpu | pair clear+draw | clear-image + barriers + pass(load) + draw [trivial] | 7816 ± 10.5 | | 1 | |
| cpu_record | pair clear+draw | clear-image + barriers + pass(load) + draw [trivial] | 1665 ± 7.98 | | 1 | |
| gpu | pair barrier+copy | copy 256KiB; barrier transfer->transfer | 1667 ± 4.55 | | 1 | |
| cpu_record | pair barrier+copy | copy 256KiB; barrier transfer->transfer | 216.2 ± 0.768 | | 1 | |
| gpu | vkCmdCopyBufferToImage | rgba8, src device-local | 752.2 ± 161 | bytes: 0.002364 ± 0.000702 | 6 | 60% |
| cpu_record | vkCmdCopyBufferToImage | rgba8, src device-local | 1234 ± 2.26 | bytes: 9.57e-07 ± 8.59e-08 | 6 | 1% |
| gpu | vkCmdSetStencilReference | alternate values [trivial dynamic] | -0.04 ± 0.0177 | | 1 | |
| cpu_record | vkCmdSetStencilReference | alternate values [trivial dynamic] | 3.25 ± 0.337 | | 1 | |
| gpu | vkCmdPipelineBarrier | buffer 64MiB transfer->compute, sync1 | 0.47 ± 0.431 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | buffer 64MiB transfer->compute, sync1 | 29.02 ± 0.224 | | 1 | |
| gpu | pair barrier+barrier | copy 4MiB; barrier t->t; barrier color->fragment (two calls) | 1.003e+04 ± 7.89 | | 1 | |
| cpu_record | pair barrier+barrier | copy 4MiB; barrier t->t; barrier color->fragment (two calls) | 274.1 ± 2.32 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | image barriers | 0.2353 ± 0.00323 | image barriers: 0.02341 ± 0.00134 | 3 | 1% |
| cpu_record | vkCmdPipelineBarrier2 | image barriers | 16.74 ± 0.0137 | image barriers: 26.04 ± 0.00792 | 3 | 0% |
| gpu | vkCmdBeginRendering+End | only depth d32 1024, clear/store | 1469 ± 143 | | 1 | |
| cpu_record | vkCmdBeginRendering+End | only depth d32 1024, clear/store | 529 ± 3.74 | | 1 | |
| gpu | vkCmdSetEvent2/vkCmdWaitEvents2 | set+wait, transfer->transfer, sync2 | 1949 ± 0.065 | | 1 | |
| cpu_record | vkCmdSetEvent2/vkCmdWaitEvents2 | set+wait, transfer->transfer, sync2 | 51.73 ± 0.295 | | 1 | |
| gpu | vkCmdPipelineBarrier | memory all->all, sync1 | 0.28 ± 0.0413 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | memory all->all, sync1 | 39.9 ± 0.224 | | 1 | |
| gpu | reorder copies | copy A 4KiB; barrier; copy B 4KiB; barrier | 2428 ± 2.3 | | 1 | |
| cpu_record | reorder copies | copy A 4KiB; barrier; copy B 4KiB; barrier | 470.1 ± 2.41 | | 1 | |
| gpu | vkCmdBindPipeline | graphics, switch state depth off<->on, +draw(3, 1px) [trivial] | 219.7 ± 111 | | 1 | |
| cpu_record | vkCmdBindPipeline | graphics, switch state depth off<->on, +draw(3, 1px) [trivial] | 231.9 ± 8.74 | | 1 | |
| gpu | pair barrier+barrier | idle: one barrier with both (merged) | 0.29 ± 0.337 | | 1 | |
| cpu_record | pair barrier+barrier | idle: one barrier with both (merged) | 33.03 ± 0 | | 1 | |
| gpu | vkCmdBlitImage | rgba16f, linear | 4776 | dst pixels: 0.01066 | 2 | 0% |
| cpu_record | vkCmdBlitImage | rgba16f, linear | 1288 | dst pixels: -4.959e-06 | 2 | 0% |
| gpu | vkCmdPushDescriptorSetKHR | 1 UBO, alternate offsets, +draw(3, 1px) [trivial] | 15.31 ± 5.07 | | 1 | |
| cpu_record | vkCmdPushDescriptorSetKHR | 1 UBO, alternate offsets, +draw(3, 1px) [trivial] | 43.76 ± 0.532 | | 1 | |
| gpu | reorder copies | copy A 4MiB; barrier; copy B 4MiB; barrier | 2.008e+04 ± 3.99 | | 1 | |
| cpu_record | reorder copies | copy A 4MiB; barrier; copy B 4MiB; barrier | 474.3 ± 1.71 | | 1 | |
| gpu | vkCmdBeginRenderPass+End | clear/dontcare | 877.8 | color attachments: 2107 | 2 | 0% |
| cpu_record | vkCmdBeginRenderPass+End | clear/dontcare | 384 | color attachments: 840.7 | 2 | 0% |
| gpu | vkCmdBlitImage | rgba8, nearest | 3714 ± 7.5 | | 1 | |
| cpu_record | vkCmdBlitImage | rgba8, nearest | 1283 ± 12.6 | | 1 | |
| gpu | vkCmdBindPipeline | graphics, same pipeline again [trivial] | -0.02 ± 0.0177 | | 1 | |
| cpu_record | vkCmdBindPipeline | graphics, same pipeline again [trivial] | 27.39 ± 0.396 | | 1 | |
| gpu | vkCmdSetViewport | alternate values [trivial dynamic] | -0.01 ± 0 | | 1 | |
| cpu_record | vkCmdSetViewport | alternate values [trivial dynamic] | 7.64 ± 0.00591 | | 1 | |
| gpu | reorder copies | copy A 4KiB; copy B 4KiB; barrier | 1224 ± 134 | | 1 | |
| cpu_record | reorder copies | copy A 4KiB; copy B 4KiB; barrier | 423.4 ± 1.14 | | 1 | |
| gpu | vkCmdPipelineBarrier | execution only all->all, sync1 | 0.03 ± 0.0236 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | execution only all->all, sync1 | 28.27 ± 0.112 | | 1 | |
| gpu | vkCmdSetDepthWriteEnable | alternate values [trivial dynamic] | -0.01 ± 0.0177 | | 1 | |
| cpu_record | vkCmdSetDepthWriteEnable | alternate values [trivial dynamic] | 2.86 ± 0.343 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | image 1024 rgba8 undefined->color-attachment (discard), sync2 | 980.1 ± 14.5 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | image 1024 rgba8 undefined->color-attachment (discard), sync2 | 252.6 ± 3.6 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | image 4096 rgba8 transfer-dst<->transfer-src, sync2 | 0.13 ± 0.0827 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | image 4096 rgba8 transfer-dst<->transfer-src, sync2 | 34.71 ± 0.366 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | buffer 64MiB transfer->transfer, sync2 | 0.27 ± 0.372 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | buffer 64MiB transfer->transfer, sync2 | 25.2 ± 0.455 | | 1 | |
| gpu | pair clear+draw | pass(load) + vkCmdClearAttachments + draw [trivial] | 7952 ± 340 | | 1 | |
| cpu_record | pair clear+draw | pass(load) + vkCmdClearAttachments + draw [trivial] | 1363 ± 8.77 | | 1 | |
| gpu | pair clear+draw | pass(load op clear) + draw [trivial] | 7968 ± 354 | | 1 | |
| cpu_record | pair clear+draw | pass(load op clear) + draw [trivial] | 1363 ± 6.02 | | 1 | |
| gpu | vkCmdClearAttachments | depth, in pass | 1755 ± 12.8 | | 1 | |
| cpu_record | vkCmdClearAttachments | depth, in pass | 475.4 ± 25.9 | | 1 | |
| gpu | vkCmdPushConstants | +draw | 95.37 ± 0.189 | bytes: -0.3922 ± 0.00181 | 3 | 0% |
| cpu_record | vkCmdPushConstants | +draw | 35.93 ± 0.244 | bytes: 0.00272 ± 0.00294 | 3 | 1% |
| gpu | vkCmdBeginRenderPass+End | clear/store | 981.4 | color attachments: 2089 | 2 | 0% |
| cpu_record | vkCmdBeginRenderPass+End | clear/store | 389.3 | color attachments: 838.2 | 2 | 0% |
| gpu | vkCmdPipelineBarrier | memory color-attachment->fragment, sync1 | 0.26 ± 0.0118 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | memory color-attachment->fragment, sync1 | 28.26 ± 0 | | 1 | |
| gpu | vkCmdBindPipeline | compute, switch trivial<->medium, +dispatch(1) [trivial|medium] | 56.11 ± 29.5 | | 1 | |
| cpu_record | vkCmdBindPipeline | compute, switch trivial<->medium, +dispatch(1) [trivial|medium] | 34.7 ± 0.159 | | 1 | |
| gpu | vkCmdBlitImage | rgba32f, linear | 1.037e+04 | dst pixels: 0.02112 | 2 | 0% |
| cpu_record | vkCmdBlitImage | rgba32f, linear | 1282 | dst pixels: 7.629e-07 | 2 | 0% |
| gpu | vkCmdSetScissor | alternate values [trivial dynamic] | -0.01 ± 0 | | 1 | |
| cpu_record | vkCmdSetScissor | alternate values [trivial dynamic] | 5.35 ± 0.00591 | | 1 | |
| gpu | vkCmdSetColorBlendEnableEXT | alternate values, +draw(3, 1px) [trivial dynamic] | 145.1 ± 57.4 | | 1 | |
| cpu_record | vkCmdSetColorBlendEnableEXT | alternate values, +draw(3, 1px) [trivial dynamic] | 89.68 ± 0.402 | | 1 | |
| gpu | vkCmdDraw | 3 vertices, 1px, alone (the +draw baseline) [trivial dynamic] | 13.87 ± 6.8 | | 1 | |
| cpu_record | vkCmdDraw | 3 vertices, 1px, alone (the +draw baseline) [trivial dynamic] | 16.49 ± 0.0177 | | 1 | |
| gpu | vkCmdDispatch | trivial | 6.756 ± 1.35 | groups of 64: 0.6221 ± 0.0717 | 4 | 24% |
| cpu_record | vkCmdDispatch | trivial | 14.03 ± 0.059 | groups of 64: 2.509e-05 ± 7.35e-06 | 4 | 1% |
| gpu | vkCmdPipelineBarrier | memory compute->compute (same stage), sync1 | -0.06 ± 0.0236 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | memory compute->compute (same stage), sync1 | 27.88 ± 0 | | 1 | |
| gpu | vkCmdSetViewport | alternate values, +draw(3, 1px) [trivial dynamic] | 200.7 ± 35.5 | | 1 | |
| cpu_record | vkCmdSetViewport | alternate values, +draw(3, 1px) [trivial dynamic] | 52.22 ± 0.443 | | 1 | |
| gpu | vkCmdSetDepthTestEnable | alternate values, +draw(3, 1px) [trivial dynamic] | 171.5 ± 37.4 | | 1 | |
| cpu_record | vkCmdSetDepthTestEnable | alternate values, +draw(3, 1px) [trivial dynamic] | 31.67 ± 0.721 | | 1 | |
| gpu | vkCmdDispatch | 1 group, alone (the +dispatch baseline) [trivial] | 7.19 ± 0.319 | | 1 | |
| cpu_record | vkCmdDispatch | 1 group, alone (the +dispatch baseline) [trivial] | 14.07 ± 0.0886 | | 1 | |
| gpu | reorder copies | copy A 64B; copy B 64B; barrier | 1360 ± 1.48 | | 1 | |
| cpu_record | reorder copies | copy A 64B; copy B 64B; barrier | 87.37 ± 0.644 | | 1 | |
| gpu | vkCmdSetCullMode | alternate values [trivial dynamic] | -0.01 ± 0 | | 1 | |
| cpu_record | vkCmdSetCullMode | alternate values [trivial dynamic] | 2.86 ± 0.904 | | 1 | |
| gpu | vkCmdSetBlendConstants | alternate values [trivial dynamic] | -0.01 ± 0.0177 | | 1 | |
| cpu_record | vkCmdSetBlendConstants | alternate values [trivial dynamic] | 4.97 ± 0 | | 1 | |
| gpu | vkCmdBindDescriptorSets | compute, 1 set, alternate [trivial] | -0.02 ± 0.0177 | | 1 | |
| cpu_record | vkCmdBindDescriptorSets | compute, 1 set, alternate [trivial] | 9.11 ± 0.0591 | | 1 | |
| gpu | vkCmdSetCullMode | alternate values, +draw(3, 1px) [trivial dynamic] | 167.3 ± 56 | | 1 | |
| cpu_record | vkCmdSetCullMode | alternate values, +draw(3, 1px) [trivial dynamic] | 30.65 ± 0.313 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | memory compute->indirect+vertex-input, sync2 | -0.06 ± 0.0177 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | memory compute->indirect+vertex-input, sync2 | 24.06 ± 0.224 | | 1 | |
| gpu | vkCmdSetFrontFace | alternate values, +draw(3, 1px) [trivial dynamic] | 108 ± 68.8 | | 1 | |
| cpu_record | vkCmdSetFrontFace | alternate values, +draw(3, 1px) [trivial dynamic] | 30.97 ± 0.868 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | memory color-attachment->fragment, sync2 | 0.28 ± 0.449 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | memory color-attachment->fragment, sync2 | 24.44 ± 0 | | 1 | |
| gpu | vkCmdBindDescriptorSets | +draw | 51.99 ± 19.7 | sets: -8.954 ± 5.58 | 4 | 65% |
| cpu_record | vkCmdBindDescriptorSets | +draw | 27.99 ± 0.276 | sets: 3.49 ± 0.11 | 4 | 1% |
| gpu | vkCmdDrawIndexed | 3 vertices, 1px [trivial, blend off, depth off] | 8.62 ± 9.13 | | 1 | |
| cpu_record | vkCmdDrawIndexed | 3 vertices, 1px [trivial, blend off, depth off] | 17.03 ± 0.0827 | | 1 | |
| gpu | vkCmdBindVertexBuffers | 1 binding, alternate buffers, +draw(3, 1px) [trivial] | 72.77 ± 34.9 | | 1 | |
| cpu_record | vkCmdBindVertexBuffers | 1 binding, alternate buffers, +draw(3, 1px) [trivial] | 24.19 ± 0.0354 | | 1 | |
| gpu | vkCmdPipelineBarrier | buffer 64MiB transfer->transfer, sync1 | 0.24 ± 0.0177 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | buffer 64MiB transfer->transfer, sync1 | 28.64 ± 0 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | memory transfer->transfer (same stage), sync2 | 0.29 ± 0.0354 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | memory transfer->transfer (same stage), sync2 | 24.82 ± 0 | | 1 | |
| gpu | vkCmdBlitImage | rgba8, linear | 2281 | dst pixels: 0.005466 | 2 | 0% |
| cpu_record | vkCmdBlitImage | rgba8, linear | 1290 | dst pixels: -6.485e-07 | 2 | 0% |
| gpu | pair clear+draw | pass(dontcare) + draw [trivial] | 3204 ± 8.25 | | 1 | |
| cpu_record | pair clear+draw | pass(dontcare) + draw [trivial] | 422.2 ± 1.28 | | 1 | |
| gpu | vkCmdBeginRenderPass+End | dontcare/store | 87.9 | color attachments: 133.8 | 2 | 0% |
| cpu_record | vkCmdBeginRenderPass+End | dontcare/store | 225.4 | color attachments: 76.52 | 2 | 0% |
| gpu | vkCmdPipelineBarrier2 | execution only all->all, sync2 | 0.02 ± 0.0295 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | execution only all->all, sync2 | 24.82 ± 0.337 | | 1 | |
| gpu | vkCmdSetDescriptorBufferOffsetsEXT | offsets only, alternate [trivial] | -0.04 ± 0.0177 | | 1 | |
| cpu_record | vkCmdSetDescriptorBufferOffsetsEXT | offsets only, alternate [trivial] | 5.65 ± 0.443 | | 1 | |
| gpu | vkCmdDispatchIndirect | 64 groups of 64 [trivial] | 49.77 ± 14.1 | | 1 | |
| cpu_record | vkCmdDispatchIndirect | 64 groups of 64 [trivial] | 13.39 ± 0.171 | | 1 | |
| gpu | pair clear+draw | pass(load) + draw [trivial] | 3253 ± 22.2 | | 1 | |
| cpu_record | pair clear+draw | pass(load) + draw [trivial] | 421.8 ± 1.02 | | 1 | |
| gpu | vkCmdSetEvent/vkCmdWaitEvents | reset, transfer->transfer, sync1 | 565.1 ± 0.201 | | 1 | |
| cpu_record | vkCmdSetEvent/vkCmdWaitEvents | reset, transfer->transfer, sync1 | 11.56 ± 0.112 | | 1 | |
| gpu | vkCmdBindPipeline | compute, same pipeline again, +dispatch(1) [trivial] | 11.48 ± 3.26 | | 1 | |
| cpu_record | vkCmdBindPipeline | compute, same pipeline again, +dispatch(1) [trivial] | 21.7 ± 0.0827 | | 1 | |
| gpu | vkCmdBindPipeline | graphics, switch shaders trivial<->medium, +draw(3, 1px) [trivial|medium] | 309.3 ± 83.2 | | 1 | |
| cpu_record | vkCmdBindPipeline | graphics, switch shaders trivial<->medium, +draw(3, 1px) [trivial|medium] | 217.3 ± 10.7 | | 1 | |
| gpu | vkCmdSetDepthCompareOp | alternate values, +draw(3, 1px) [trivial dynamic] | 14.29 ± 34.6 | | 1 | |
| cpu_record | vkCmdSetDepthCompareOp | alternate values, +draw(3, 1px) [trivial dynamic] | 31.4 ± 0.183 | | 1 | |
| gpu | pair barrier+copy | copy 64B; barrier transfer->transfer | 1292 ± 0.721 | | 1 | |
| cpu_record | pair barrier+copy | copy 64B; barrier transfer->transfer | 65.25 ± 0.159 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | buffer 256B transfer->transfer, sync2 | 0.25 ± 0.0413 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | buffer 256B transfer->transfer, sync2 | 24.63 ± 0.337 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | memory compute->compute (same stage), sync2 | -0.06 ± 0.0295 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | memory compute->compute (same stage), sync2 | 24.06 ± 0.224 | | 1 | |
| gpu | vkCmdDrawIndexed | 98304 vertices, half the target [trivial, blend off, depth off] | 1.899e+04 ± 35.7 | | 1 | |
| cpu_record | vkCmdDrawIndexed | 98304 vertices, half the target [trivial, blend off, depth off] | 20.1 ± 0.148 | | 1 | |
| gpu | reorder copies | copy A 256KiB; barrier; copy B 256KiB; barrier | 3237 ± 17.8 | | 1 | |
| cpu_record | reorder copies | copy A 256KiB; barrier; copy B 256KiB; barrier | 474.1 ± 1.16 | | 1 | |
| gpu | vkCmdBeginRendering+End | 1 color rgba8 + depth d32 1024, clear/store | 3253 ± 72.6 | | 1 | |
| cpu_record | vkCmdBeginRendering+End | 1 color rgba8 + depth d32 1024, clear/store | 1466 ± 3.99 | | 1 | |
| gpu | reorder copies | copy A 256KiB; copy B 256KiB; barrier | 2224 ± 8.95 | | 1 | |
| cpu_record | reorder copies | copy A 256KiB; copy B 256KiB; barrier | 423.4 ± 2.26 | | 1 | |
| gpu | vkCmdSetEvent/vkCmdWaitEvents | set, transfer->transfer, sync1 | 564.8 ± 0.00591 | | 1 | |
| cpu_record | vkCmdSetEvent/vkCmdWaitEvents | set, transfer->transfer, sync1 | 14.45 ± 0.0886 | | 1 | |
| gpu | vkCmdSetFrontFace | alternate values [trivial dynamic] | -0.01 ± 0 | | 1 | |
| cpu_record | vkCmdSetFrontFace | alternate values [trivial dynamic] | 3.06 ± 0.343 | | 1 | |
| gpu | vkCmdPipelineBarrier | memory transfer->transfer (same stage), sync1 | 0.26 ± 0.0354 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | memory transfer->transfer (same stage), sync1 | 28.64 ± 0.112 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | buffer 64MiB transfer->compute, sync2 | 1.04 ± 0.0236 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | buffer 64MiB transfer->compute, sync2 | 25.59 ± 0.343 | | 1 | |
| gpu | vkCmdClearDepthStencilImage | depth d32 1024x1024 | 621.5 ± 0.183 | | 1 | |
| cpu_record | vkCmdClearDepthStencilImage | depth d32 1024x1024 | 355.2 ± 2.3 | | 1 | |
| gpu | pair barrier+barrier | copy 4MiB; one barrier with both (merged) | 1.004e+04 ± 4.46 | | 1 | |
| cpu_record | pair barrier+barrier | copy 4MiB; one barrier with both (merged) | 247.7 ± 0.951 | | 1 | |
| gpu | vkCmdSetDepthCompareOp | alternate values [trivial dynamic] | -0.01 ± 0.00591 | | 1 | |
| cpu_record | vkCmdSetDepthCompareOp | alternate values [trivial dynamic] | 3.05 ± 0.0886 | | 1 | |
| gpu | vkCmdBeginRendering+End | 1 color rgba8 + depth, dontcare/store, +draw(3, half the target) | 3202 ± 34.1 | | 1 | |
| cpu_record | vkCmdBeginRendering+End | 1 color rgba8 + depth, dontcare/store, +draw(3, half the target) | 426.8 ± 3.02 | | 1 | |
| gpu | reorder copies | copy A 64B; barrier; copy B 64B; barrier | 2590 ± 25.4 | | 1 | |
| cpu_record | reorder copies | copy A 64B; barrier; copy B 64B; barrier | 175.8 ± 2.39 | | 1 | |
| gpu | pair barrier+barrier | copy 4KiB; barrier t->t; barrier color->fragment (two calls) | 1306 ± 1.11 | | 1 | |
| cpu_record | pair barrier+barrier | copy 4KiB; barrier t->t; barrier color->fragment (two calls) | 272.9 ± 0.685 | | 1 | |
| gpu | vkCmdSetColorWriteMaskEXT | alternate values [trivial dynamic] | -0.01 ± 0.0177 | | 1 | |
| cpu_record | vkCmdSetColorWriteMaskEXT | alternate values [trivial dynamic] | 4.01 ± 0.224 | | 1 | |
| gpu | vkCmdBindDescriptorBuffersEXT+Offsets | bind buffers + set offsets, +draw(3, 1px) [trivial] | 14.07 ± 0.171 | | 1 | |
| cpu_record | vkCmdBindDescriptorBuffersEXT+Offsets | bind buffers + set offsets, +draw(3, 1px) [trivial] | 28.43 ± 0.1 | | 1 | |
| gpu | vkCmdSetDepthBias | alternate values [trivial dynamic] | -0.01 ± 0.00591 | | 1 | |
| cpu_record | vkCmdSetDepthBias | alternate values [trivial dynamic] | 4.39 ± 0.904 | | 1 | |
| gpu | vkCmdPipelineBarrier | image 1024 rgba8 color-attachment<->shader-read, sync1 | 0.38 ± 0.39 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | image 1024 rgba8 color-attachment<->shader-read, sync1 | 47.23 ± 0.0354 | | 1 | |
| gpu | vkCmdBeginRendering+End | 1 color rgba8 + depth d32 1024, load/store | 383.6 ± 80.8 | | 1 | |
| cpu_record | vkCmdBeginRendering+End | 1 color rgba8 + depth d32 1024, load/store | 291.9 ± 3.27 | | 1 | |
| gpu | vkCmdBindPipeline | compute, switch trivial<->medium [trivial|medium] | -0.04 ± 0.0177 | | 1 | |
| cpu_record | vkCmdBindPipeline | compute, switch trivial<->medium [trivial|medium] | 8.02 ± 0.673 | | 1 | |
| gpu | vkCmdBlitImage | rgba8->rgba16f, linear | 1.382e+04 ± 14.7 | | 1 | |
| cpu_record | vkCmdBlitImage | rgba8->rgba16f, linear | 1281 ± 15 | | 1 | |
| gpu | vkCmdPipelineBarrier2 | memory all->all, sync2 | 0.29 ± 0.0886 | | 1 | |
| cpu_record | vkCmdPipelineBarrier2 | memory all->all, sync2 | 34.61 ± 0.0177 | | 1 | |
| gpu | vkCmdSetScissor | alternate values, +draw(3, 1px) [trivial dynamic] | 112 ± 61 | | 1 | |
| cpu_record | vkCmdSetScissor | alternate values, +draw(3, 1px) [trivial dynamic] | 28.02 ± 0.608 | | 1 | |
| gpu | vkCmdPipelineBarrier | memory compute->indirect+vertex-input, sync1 | -0.06 ± 0.0236 | | 1 | |
| cpu_record | vkCmdPipelineBarrier | memory compute->indirect+vertex-input, sync1 | 27.5 ± 0 | | 1 | |
| gpu | vkCmdBeginRendering+End | only depth d32 1024, load/store | 113.1 ± 14.2 | | 1 | |
| cpu_record | vkCmdBeginRendering+End | only depth d32 1024, load/store | 231.8 ± 0.36 | | 1 | |
| gpu | vkCmdSetDepthWriteEnable | alternate values, +draw(3, 1px) [trivial dynamic] | 19.64 ± 34.2 | | 1 | |
| cpu_record | vkCmdSetDepthWriteEnable | alternate values, +draw(3, 1px) [trivial dynamic] | 31.45 ± 0.272 | | 1 | |
| gpu | vkCmdBindPipeline | graphics, switch state depth off<->on [trivial] | -0.04 ± 0.0177 | | 1 | |
| cpu_record | vkCmdBindPipeline | graphics, switch state depth off<->on [trivial] | 52.39 ± 0.673 | | 1 | |
| cpu | vkQueueSubmit | empty | 5566 ± 122 | command buffers: 794.5 ± 16.2 | 7 | 4% |
| cpu | vkQueueSubmit | fill64 | 5586 ± 94.1 | command buffers: 806.7 ± 12.6 | 7 | 3% |
| cpu | vkQueueSubmit2 | empty | 5552 ± 103 | command buffers: 798.2 ± 13.8 | 7 | 3% |
| cpu | vkQueueSubmit2 | fill64 | 5528 ± 91.9 | command buffers: 806.7 ± 12.4 | 7 | 3% |
| cpu | vkQueueSubmit2 | 1 command buffer empty, timeline signal | 6910 ± 253 | | 1 | |
| cpu | vkWaitForFences | signaled fence | 856.8 ± 3.24 | | 1 | |
| cpu | vkGetFenceStatus | signaled fence | 814 ± 5.75 | | 1 | |
| cpu | vkResetFences | unsignaled fence | 727.2 ± 22.1 | | 1 | |
| cpu | vkGetSemaphoreCounterValue | timeline | 753.9 ± 16.5 | | 1 | |
| cpu | vkWaitSemaphores | value reached | 904.1 ± 12.6 | | 1 | |
| cpu | vkSignalSemaphore | host signal | 1026 ± 17.6 | | 1 | |
| cpu | vkWaitForFences | submit+wait round trip | 6.041e+04 ± 234 | | 1 | |
| cpu | vkWaitSemaphores | submit+wait round trip | 6.201e+04 ± 307 | | 1 | |
| cpu | vkQueueWaitIdle | submit+wait round trip | 6.125e+04 ± 649 | | 1 | |
