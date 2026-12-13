# Building cppjit for the browser

cppjit is not on emscripten-forge, so the in-browser build is made from source.
This directory holds the parts that do not live in cppjit itself.

**Status: proven, not yet packaged.** A wasm build of cppjit has been loaded
into the real `xpython.wasm` kernel and used to JIT C++ — `template
twice[int](21) = 42`, C++ exceptions propagating into Python, numpy alongside.
That was under node. What is missing is conda packaging so jupyterlite-xeus and
empack ship it, and a run inside an actual JupyterLite site.

## Pins

| Component | Pin | Why |
| --- | --- | --- |
| CppInterOp | `a893a842d1cda9663793d4032f12dc8026cfaf88` | what cppjit's `CMakeLists.txt` pins |
| LLVM (wasm) | `22.1.8` from emscripten-forge | the version the previous browser build was proven against; 23.1.2 is available and CppInterOp accepts 21.0–23.1.x |
| emsdk | `4.0.9` | must match the `emscripten-abi` of the emscripten-forge packages |
| cppjit | `dev/scipy26` | emscripten support is committed there, no patch needed |

## Patches

- `cppinterop-wasm-003-004.patch` — the two CppInterOp changes still required
  upstream, both hard blockers for wasm:
  - `CppInterOpInterpreter.h`: `getAddressOfGlobal` falls back to
    `getSymbolAddress` by IR name. Without it `MakeFunctionCallable` fails for
    every function, including `int add(int, int)`.
  - `DynamicLibraryManagerSymbol.cpp`: under `__EMSCRIPTEN__` construct the
    dyld with `"WASM"` instead of inspecting a nonexistent executable, which
    otherwise aborts on the first `AddSearchPath`.

  Two further patches from the previous deployment are no longer needed:
  the `dlopen(nullptr)` one is upstream, and the `Declare`-interpreter one is
  only for xeus-cpp sub-interpreters.

- `force-shared.cmake` — makes CMake emit SIDE_MODULEs for the CppInterOp
  build, the same problem the cppjit `CMakeLists.txt` solves inline.

`build-wasm-cppjit.sh` is the end-to-end recipe: host `cppinterop-tblgen`
first (a cross build cannot run the wasm one), then CppInterOp, then cppjit.

## The header plumbing

The in-wasm clang cannot probe for its toolchain, so the interpreter has to be
handed three paths:

```
-resource-dir /clangres --sysroot=/emsdk-sysroot -isystem /emsdk-sysroot/include/compat
```

The `-isystem .../compat` is not optional and is easy to miss: libc++'s
`__locale_dir/locale_base_api.h` includes `<xlocale.h>` under `__EMSCRIPTEN__`,
and emscripten keeps `xlocale.h` only in `sysroot/include/compat`. Without it
every `#include <string>` fails. For a real deployment these belong in
CppInterOp's `CPPINTEROP_BAKED_INTERPRETER_ARGS` rather than in
`CPPINTEROP_EXTRA_INTERPRETER_ARGS` set from a notebook.

## Payload

`libclangCppInterOp.so` is 72 MB (~23 MB gzipped), `libcppjit.so` 0.9 MB, plus
roughly 30 MB of emscripten sysroot and clang builtin headers that must reach
the browser filesystem. The headers are the deployment's real weight. Note
GitHub Pages refuses individual files over 100 MB.

A browser accepts the 72 MB module: a synchronous `new WebAssembly.Module()` on
it inside a Web Worker — which is how emscripten's `dlopen` from `ctypes`
compiles it, and is forbidden on the main thread but allowed in a worker —
succeeds in Chromium.
