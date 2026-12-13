#!/usr/bin/env bash
# Reproduce the cppjit-under-xeus-python-wasm spike end to end.
# Everything lives under this directory; nothing touches the scipy26 repo.
set -euo pipefail
S="$(cd "$(dirname "$0")" && pwd)"
WP=/home/vipul-cariappa/.local/share/mamba/envs/scipy26-wasm-spike-wasm32

# 0. prerequisites (already done once):
#   micromamba create -y -n scipy26-wasm-spike-wasm32 --platform=emscripten-wasm32 \
#     -c https://prefix.dev/emscripten-forge-4x -c conda-forge \
#     llvm=22.1.8 python=3.13 xeus-python numpy
#   git clone https://github.com/emscripten-core/emsdk "$S/emsdk"
#   (cd "$S/emsdk" && ./emsdk install 4.0.9 && ./emsdk activate 4.0.9)
#   git clone https://github.com/compiler-research/CppInterOp "$S/src/CppInterOp"
#   (cd "$S/src/CppInterOp" && git checkout a893a842d1cda9663793d4032f12dc8026cfaf88 \
#       && git apply "$S/dl/CppInterOp-003.patch" "$S/dl/CppInterOp-004.patch")
#   git -C <scipy26>/cppjit archive HEAD | tar -x -C "$S/src/cppjit"
#   (cd "$S/src/cppjit" && git apply "$S/cppjit-emscripten.patch")

source "$S/emsdk/emsdk_env.sh" >/dev/null 2>&1

# 1. host cppinterop-tblgen (cross build cannot run the wasm one)
cmake -S "$S/src/CppInterOp" -B "$S/build-host" -G Ninja -DCMAKE_BUILD_TYPE=Release \
  -DLLVM_DIR=/home/vipul-cariappa/Documents/Workspace/cpp-py/llvm-project/build/lib/cmake/llvm \
  -DClang_DIR=/home/vipul-cariappa/Documents/Workspace/cpp-py/llvm-project/build/lib/cmake/clang \
  -DCPPINTEROP_ENABLE_TESTING=OFF
cmake --build "$S/build-host" --target cppinterop-tblgen -j"$(nproc)"

# 2. CppInterOp for wasm -> 72 MB SIDE_MODULE libclangCppInterOp.so
emcmake cmake -S "$S/src/CppInterOp" -B "$S/build-wasm" -G Ninja -DCMAKE_BUILD_TYPE=Release \
  -DCMAKE_PROJECT_INCLUDE_BEFORE="$S/cmakeinc/force-shared.cmake" \
  -DLLVM_DIR=$WP/lib/cmake/llvm -DClang_DIR=$WP/lib/cmake/clang -DLLD_DIR=$WP/lib/cmake/lld \
  -DBUILD_SHARED_LIBS=ON -DCPPINTEROP_ENABLE_TESTING=OFF \
  -DCPPINTEROP_TABLEGEN_EXE="$S/build-host/bin/cppinterop-tblgen"
EMCC_CORES=$(nproc) cmake --build "$S/build-wasm" -j"$(nproc)"
cmake --install "$S/build-wasm" --prefix "$S/stage/interop"

# 3. cppjit for wasm -> 0.9 MB SIDE_MODULE libcppjit.so
emcmake cmake -S "$S/src/cppjit" -B "$S/build-cppjit" -G Ninja -DCMAKE_BUILD_TYPE=Release \
  -DCppInterOp_DIR="$S/stage/interop/lib/cmake/CppInterOp" \
  -DCPPJIT_WASM_PYTHON_INCLUDE_DIR=$WP/include/python3.13 -DCMAKE_PREFIX_PATH=$WP
EMCC_CORES=$(nproc) cmake --build "$S/build-cppjit" -j"$(nproc)"

# 4. run it inside the real xeus-python wasm kernel binary under node
cd "$S/work"
EXTRA="$S/build-cppjit/python/cppjit=/site/cppjit"
EXTRA="$EXTRA:$S/stage/interop/lib=$S/stage/interop/lib"
EXTRA="$EXTRA:$S/stage/interop/include=$S/stage/interop/include"
EXTRA="$EXTRA:$S/emsdk/upstream/emscripten/cache/sysroot/include=/emsdk-sysroot/include"
EXTRA="$EXTRA:$WP/lib/clang/22=/clangres"
WASM_PREFIX=$WP EXTRA_COPY="$EXTRA" NODE_OPTIONS=--max-old-space-size=8192 \
  node harness.js t6.py
