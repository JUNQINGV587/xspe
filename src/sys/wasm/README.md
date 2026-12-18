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
  `*WL-ARG*`.

Not done yet: a validator before instantiation, the element and data segments, the start function, the linear
memories' bytes (a memory is its limits), and running anything.

| Test | |
|---|---|
| `wasm_modread` | the module reader on our own modules (`tests/isa/wasm/wmods.lisp`) and on broken copies |
| `wasm_link` | one module linked to another by name, and each failing import rolled back |
