# WebAssembly modules as a machine runs them

`SYS.WASM` is the area of #2032: the store of WebAssembly instances around the instructions of `ISA.WASM`
(`src/isa/wasm`). It has no machine yet (no `machine.cmake`, no run interface); its tests load its files
(`tests/isa/wasm/tests.cmake`).

- `link.lisp`: the store ([WASM3] 4.2.3) as arrays, index 0 none: functions, tables, memories and globals, each
  owned by the instance that defined it. An instance keeps one index space a kind as a run of `*WL-SPACE*`, so
  every index of its code resolves as its base plus the index. `WASM-REGISTER` names an instance for the imports;
  `WASM-INSTANTIATE` reads a module (`src/lib/wasmmod.lisp`), resolves each import by its module and field names
  among the registered instances' exports, matches its kind and its type, allocates the module's own items and
  its globals' values, and on any failure takes back everything it allocated, saying why in `*WL-WHY*` and
  `*WL-ARG*`. Then its active element segments write their tables and its active data segments their memories;
  one past its table's or memory's size fails the instantiation but takes nothing back, as [WASM3] 4.5.4 has it.
- A memory's bytes are a run of guest memory in the memories' region (`*WL-MEM-REGION*`, `*WL-MEM-REGION-END*`),
  its room reserved whole: its maximum, or `*WL-MEM-CAP*` pages (1024, 64 MiB) when it has none or a larger one.
  `WASM-MEM-GROW` grows it in place up to that room (#2223). Guest memory starts zero, so only the region's bytes
  a memory had before (below `*WL-MEM-HIGH*`) are zeroed again when given out, eight a write. A table's elements
  are a run of `*WL-ELEMS*`, its room `*WL-TABLE-CAP*` the same way.

Not done yet: a validator before instantiation, the start function, the passive segments' instructions
(`memory.init`, `table.init`, `data.drop`, `elem.drop`), and running anything.

| Test | |
|---|---|
| `wasm_modread` | the module reader on our own modules (`tests/isa/wasm/wmods.lisp`) and on broken copies |
| `wasm_link` | one module linked to another by name, and each failing import rolled back |
| `wasm_segs` | segments writing own and imported tables and memories, a trap after allocation, `WASM-MEM-GROW` |
