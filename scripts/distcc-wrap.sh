#!/bin/bash
# CC_WRAPPER for distcc. Workers get preprocessed source, so clang no longer knows which code
# came from system headers and fails on warnings the normal build ignores (-Wregister).
# The extra flags only change diagnostics, not the object file. No PATH tools here: Soong
# runs this inside its PATH sandbox.
exec /usr/bin/distcc "$@" -Wno-error -Wno-register -Wno-parentheses-equality
