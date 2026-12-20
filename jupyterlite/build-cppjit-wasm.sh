#!/usr/bin/env bash
# Build the cppjit runtime bundle for emscripten-wasm32 and lay it out the way
# the JupyterLite site mounts it.
#
# cppjit is not on emscripten-forge, so the browser build is made from source.
# The result is a directory tree (and a tarball of it) with two roots:
#
#   site-packages/cppjit   the Python package, libcppjit.so, and the CppInterOp
#                          runtime under cppjit/interop -- the wheel layout, so
#                          cppinterop_paths() resolves everything relative to
#                          libcppjit.so and the tree can be mounted anywhere
#   sysroot/include        the emscripten sysroot headers, which the
#                          in-browser clang parses against
#   include/python3.13     the wasm CPython headers, at the path the kernel's
#                          own sysconfig reports
#   usr-include            Boost's odeint headers, mounted at /usr/include so
#                          the notebook's add_include_path("/usr/include")
#                          means the same thing in the browser as natively
#
# jupyter_lite_config.json mounts these at /lib/python3.13/site-packages/cppjit,
# /wasm-sysroot/include, /include/python3.13 and /usr/include. The interpreter
# is told where the headers are by CppInterOp's
# CPPINTEROP_BAKED_INTERPRETER_ARGS, set below: the in-wasm clang cannot probe
# for a toolchain.
#
# Two things about that argument are load-bearing:
#
#   -isystem <sysroot>/include/compat is not optional. libc++'s
#   locale_base_api.h includes <xlocale.h> under __EMSCRIPTEN__, and emscripten
#   keeps xlocale.h only in sysroot/include/compat, so without it every
#   #include <string> fails.
#
#   The sysroot must NOT be "/". cppjit's _setup_include_paths() adds
#   <prefix>/include as a -I path, which for a package at
#   /lib/python3.13/site-packages/cppjit means /include. A -I path is searched
#   before every system path, so if the sysroot headers also live at /include
#   then #include_next can never reach them: libc++'s <cfloat> fails to find
#   libc's <float.h>, and <bits/alltypes.h> gets included twice under two
#   spellings and redefines its typedefs. Keeping the sysroot at
#   /wasm-sysroot leaves /include holding nothing but python3.13, which is
#   harmless to put on -I.
#
# Prerequisites, each created once (see jupyterlite/patches/README.md):
#   emsdk 4.0.9, matching the emscripten-abi of the emscripten-forge packages
#   micromamba create -y -n scipy26-wasm-spike-wasm32 --platform=emscripten-wasm32 \
#     -c https://prefix.dev/emscripten-forge-4x -c conda-forge \
#     llvm=22.1.8 python=3.13 xeus-python numpy
#   a native LLVM/Clang build for cppinterop-tblgen (a cross build cannot run
#   the wasm one)
#
# Usage, from the repository root:
#   EMSDK_DIR=... NATIVE_LLVM_BUILD=... ./jupyterlite/build-cppjit-wasm.sh
set -euo pipefail

REPO_ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
W=${BUILD_DIR:-$REPO_ROOT/wasm-build}

# CppInterOp: the commit cppjit's CMakeLists.txt pins.
CPPINTEROP_COMMIT=${CPPINTEROP_COMMIT:-a893a842d1cda9663793d4032f12dc8026cfaf88}
CPPINTEROP_REPO=${CPPINTEROP_REPO:-https://github.com/compiler-research/CppInterOp.git}
# The wasm toolchain and the emscripten-wasm32 prefix to link against.
EMSDK_DIR=${EMSDK_DIR:?set EMSDK_DIR to an emsdk 4.0.9 checkout}
WP=${WASM_PREFIX:-$HOME/.local/share/mamba/envs/scipy26-wasm-spike-wasm32}
# A native LLVM+Clang build tree or install prefix, for cppinterop-tblgen only.
NATIVE_LLVM_BUILD=${NATIVE_LLVM_BUILD:?set NATIVE_LLVM_BUILD to a native LLVM build tree}
# The clang major of the wasm LLVM; names its resource directory.
CLANG_MAJOR=${CLANG_MAJOR:-22}
PY=${PYTHON_VERSION:-3.13}
# Where jupyter_lite_config.json mounts site-packages/cppjit. It has to be
# baked in: emscripten's dladdr() is a stub, so libcppjit.so cannot find out
# where it was loaded from and the relative coordinates below need an anchor.
MOUNT_PREFIX=${MOUNT_PREFIX:-/lib/python$PY/site-packages/cppjit}
# Where the emscripten sysroot is mounted in the browser. Deliberately not "/";
# see the note at the top of this file.
WASM_SYSROOT=${WASM_SYSROOT:-/wasm-sysroot}

source "$EMSDK_DIR/emsdk_env.sh" >/dev/null 2>&1
mkdir -p "$W"

# 1. source: CppInterOp at the pin, with the two wasm patches that are not
#    upstream yet (see patches/README.md).
if [ ! -d "$W/src/CppInterOp" ]; then
    mkdir -p "$W/src"
    git clone -q --no-checkout "$CPPINTEROP_REPO" "$W/src/CppInterOp"
    git -C "$W/src/CppInterOp" checkout -q "$CPPINTEROP_COMMIT"
    git -C "$W/src/CppInterOp" apply "$REPO_ROOT/jupyterlite/patches/cppinterop-wasm-003-004.patch"
fi

# 2. cppinterop-tblgen, natively: it turns the .td API description into .inc,
#    and a wasm binary cannot run on the build host.
cmake -S "$W/src/CppInterOp" -B "$W/build-host" -G Ninja -DCMAKE_BUILD_TYPE=Release \
    -DLLVM_DIR="$NATIVE_LLVM_BUILD/lib/cmake/llvm" \
    -DClang_DIR="$NATIVE_LLVM_BUILD/lib/cmake/clang" \
    -DCPPINTEROP_ENABLE_TESTING=OFF
cmake --build "$W/build-host" --target cppinterop-tblgen -j"$(nproc)"

# 3. CppInterOp for wasm: a ~72 MB SIDE_MODULE carrying clang and LLVM.
#    force-shared.cmake makes CMake emit side modules instead of silently
#    turning every SHARED target into a static archive; versioning off keeps
#    the library a single unversioned file, since the browser gets no symlinks.
emcmake cmake -S "$W/src/CppInterOp" -B "$W/build-wasm" -G Ninja -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_PROJECT_INCLUDE_BEFORE="$REPO_ROOT/jupyterlite/patches/force-shared.cmake" \
    -DLLVM_DIR="$WP/lib/cmake/llvm" -DClang_DIR="$WP/lib/cmake/clang" -DLLD_DIR="$WP/lib/cmake/lld" \
    -DBUILD_SHARED_LIBS=ON -DCPPINTEROP_ENABLE_TESTING=OFF \
    -DCPPINTEROP_SHARED_LIBRARY_VERSIONING=OFF \
    -DCPPINTEROP_BAKED_INTERPRETER_ARGS="--sysroot=$WASM_SYSROOT -isystem $WASM_SYSROOT/include/compat" \
    -DCPPINTEROP_TABLEGEN_EXE="$W/build-host/bin/cppinterop-tblgen"
EMCC_CORES=$(nproc) cmake --build "$W/build-wasm" -j"$(nproc)"
rm -rf "$W/stage/interop"
cmake --install "$W/build-wasm" --prefix "$W/stage/interop"

# 4. cppjit for wasm: libcppjit.so, a side module that leaves its libpython and
#    CppInterOp symbols undefined for the kernel to resolve. CppInterOp is
#    consumed as an external package, which would bake these build-host paths
#    into the library; the CPPJIT_RUNTIME_* overrides replace them with the
#    mount point and coordinates relative to it.
emcmake cmake -S "$REPO_ROOT/cppjit" -B "$W/build-cppjit" -G Ninja -DCMAKE_BUILD_TYPE=Release \
    -DCppInterOp_DIR="$W/stage/interop/lib/cmake/CppInterOp" \
    -DCPPJIT_WASM_PYTHON_INCLUDE_DIR="$WP/include/python$PY" -DCMAKE_PREFIX_PATH="$WP" \
    -DCPPJIT_RUNTIME_PREFIX="$MOUNT_PREFIX" \
    -DCPPJIT_RUNTIME_CPPINTEROP_LIBRARY="interop/lib/libclangCppInterOp.so" \
    -DCPPJIT_RUNTIME_INCLUDE_DIR="interop/include" \
    -DCPPJIT_RUNTIME_CLANG_DIR="interop/lib/clang/$CLANG_MAJOR"
EMCC_CORES=$(nproc) cmake --build "$W/build-cppjit" -j"$(nproc)"

# 5. lay out the mount tree.
rm -rf "$W/mount"
mkdir -p "$W/mount/site-packages" "$W/mount/include" "$W/mount/sysroot/include"
cmake --install "$W/build-cppjit" --prefix "$W/mount/site-packages"
find "$W/mount/site-packages" -name '__pycache__' -prune -exec rm -rf {} +
mkdir -p "$W/mount/site-packages/cppjit/interop"
cp -a "$W/stage/interop/lib" "$W/stage/interop/include" "$W/mount/site-packages/cppjit/interop/"
# CMake package files are build-host paths and are of no use in a browser.
rm -rf "$W/mount/site-packages/cppjit/interop/lib/cmake"
# clang's builtin headers, as a headers-only resource dir.
mkdir -p "$W/mount/site-packages/cppjit/interop/lib/clang/$CLANG_MAJOR"
cp -a "$WP/lib/clang/$CLANG_MAJOR/include" \
      "$W/mount/site-packages/cppjit/interop/lib/clang/$CLANG_MAJOR/"
# the headers the interpreter parses against, at the paths baked in above.
mkdir -p "$W/mount/sysroot/include"
cp -a "$EMSDK/upstream/emscripten/cache/sysroot/include/." "$W/mount/sysroot/include/"
cp -a "$WP/include/python$PY" "$W/mount/include/"

# 5b. Boost, for the talk's odeint cells. The notebook says
#     add_include_path("/usr/include") and includes boost/numeric/odeint.hpp,
#     so the headers are mounted at /usr/include/boost and the notebook needs
#     no browser-specific edit. Boost is 185 MB of headers and the audience
#     pays for every byte, so only odeint's own closure ships: em++ -M names
#     exactly the headers a wasm clang reaches (~1400 files, 12 MB). boost's
#     config and predef trees are copied whole regardless -- they are small,
#     and they are where the preprocessor branches on platform and compiler,
#     which is where a closure computed here would differ from the one the
#     in-browser clang takes.
BOOST_INCLUDE_DIR=${BOOST_INCLUDE_DIR:-/usr/include}
if [ -f "$BOOST_INCLUDE_DIR/boost/numeric/odeint.hpp" ]; then
    probe=$(mktemp -d); trap 'rm -rf "$probe"' EXIT
    echo '#include <boost/numeric/odeint.hpp>' > "$probe/odeint.cxx"
    # -MG so a header the host cannot resolve is reported rather than fatal.
    em++ -std=c++17 -I"$BOOST_INCLUDE_DIR" -M -MG "$probe/odeint.cxx" 2>/dev/null \
        | tr ' ' '\n' | grep "^$BOOST_INCLUDE_DIR/boost/" | sort -u > "$probe/deps"
    deps=$(wc -l < "$probe/deps")
    [ "$deps" -gt 500 ] || { echo "only $deps boost headers found -- is $BOOST_INCLUDE_DIR/boost complete?" >&2; exit 1; }
    mkdir -p "$W/mount/usr-include"
    sed "s#^$BOOST_INCLUDE_DIR/##" "$probe/deps" > "$probe/rel"
    tar c -C "$BOOST_INCLUDE_DIR" -T "$probe/rel" boost/config boost/predef \
        | tar x -C "$W/mount/usr-include"
    echo "boost: $deps headers + config/predef -> $W/mount/usr-include/boost"
else
    echo "no boost at $BOOST_INCLUDE_DIR/boost -- the odeint cells will not run" >&2
fi

# 6. the tarball the site build fetches (see fetch-cppjit-wasm.sh).
mkdir -p "$W/artifacts"
tar czf "$W/artifacts/cppjit-wasm-bundle.tar.gz" -C "$W/mount" \
    site-packages sysroot include usr-include
sha256sum "$W/artifacts/cppjit-wasm-bundle.tar.gz"
echo "bundle: $W/artifacts/cppjit-wasm-bundle.tar.gz"
echo "mount tree: $W/mount"
