#!/bin/sh
# Source this file before Xcode/command-line builds to keep development caches external.
export SHIORI_LAB="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")/../.." && pwd)"
export TMPDIR="$SHIORI_LAB/Temp"
export CLANG_MODULE_CACHE_PATH="$SHIORI_LAB/Cache/Clang"
export SWIFT_MODULECACHE_PATH="$SHIORI_LAB/Cache/Swift"
export PYTHONPYCACHEPREFIX="$SHIORI_LAB/Cache/Python"
export XDG_CACHE_HOME="$SHIORI_LAB/Cache"
