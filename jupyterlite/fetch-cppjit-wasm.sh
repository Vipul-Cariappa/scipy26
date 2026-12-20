#!/usr/bin/env bash
# Put the cppjit wasm runtime bundle where jupyter_lite_config.json mounts it
# from: jupyterlite/cppjit-wasm/{site-packages,sysroot,include,usr-include}.
#
# cppjit is not on emscripten-forge and building it takes a wasm LLVM, an emsdk
# and a native LLVM for tblgen -- far more than a site build should carry. So
# build-cppjit-wasm.sh produces a tarball once, it is published as a release
# asset, and this script fetches it. A local build already laid out under
# wasm-build/mount is used as is.
#
#   ./jupyterlite/fetch-cppjit-wasm.sh          # fetch (or reuse) the bundle
#   CPPJIT_WASM_BUNDLE_URL=... ./jupyterlite/fetch-cppjit-wasm.sh
#   FORCE=1 ./jupyterlite/fetch-cppjit-wasm.sh  # re-fetch over an existing tree
set -euo pipefail

REPO_ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
DEST=${DEST:-$REPO_ROOT/jupyterlite/cppjit-wasm}

# Bump the tag (and the checksum) when build-cppjit-wasm.sh is rerun and the
# new bundle is published.
BUNDLE_TAG=${CPPJIT_WASM_BUNDLE_TAG:-cppjit-wasm-v1}
BUNDLE_URL=${CPPJIT_WASM_BUNDLE_URL:-https://github.com/Vipul-Cariappa/scipy26/releases/download/$BUNDLE_TAG/cppjit-wasm-bundle.tar.gz}
# sha256 of the published tarball; empty disables the check.
BUNDLE_SHA256=${CPPJIT_WASM_BUNDLE_SHA256:-c6eb280f0e52644b42dd05292678c1d54cc39f4973e575bcbc3cc5225ce99529}

if [ -d "$DEST/site-packages/cppjit" ] && [ -d "$DEST/sysroot" ] && [ -z "${FORCE:-}" ]; then
    echo "cppjit wasm bundle already present at $DEST"
    exit 0
fi

# A tree built locally by build-cppjit-wasm.sh wins over the published one.
LOCAL=${BUILD_DIR:-$REPO_ROOT/wasm-build}/mount
if [ -d "$LOCAL/site-packages/cppjit" ] && [ -d "$LOCAL/sysroot" ]; then
    echo "using the local build at $LOCAL"
    rm -rf "$DEST"
    mkdir -p "$(dirname "$DEST")"
    ln -sfn "$LOCAL" "$DEST"
    exit 0
fi

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
echo "fetching $BUNDLE_URL"
curl -fL --retry 3 -o "$tmp/bundle.tar.gz" "$BUNDLE_URL"

if [ -n "$BUNDLE_SHA256" ]; then
    echo "$BUNDLE_SHA256  $tmp/bundle.tar.gz" | sha256sum -c -
fi

# Extract into a staging directory first, so a failed unpack cannot leave a
# half-written tree that the "already present" check above would accept.
mkdir -p "$tmp/out"
tar xzf "$tmp/bundle.tar.gz" -C "$tmp/out"
for d in site-packages sysroot include usr-include; do
    [ -d "$tmp/out/$d" ] || { echo "bundle has no $d/ -- wrong artifact?" >&2; exit 1; }
done
rm -rf "$DEST"
mkdir -p "$(dirname "$DEST")"
mv "$tmp/out" "$DEST"
echo "unpacked the cppjit wasm bundle into $DEST"
