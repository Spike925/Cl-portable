#!/bin/bash
# CC_WRAPPER for distcc. No PATH tools here: Soong runs this inside its PATH sandbox.
# Compiles that read local side files would fail on a worker and put it into backoff.
case " $* " in
  *" -fsanitize-ignorelist="*|*" -fsanitize-blacklist="*|*" -fprofile-list="*| \
  *" -fprofile-use="*|*" -fprofile-instr-use="*|*" -fprofile-sample-use="*| \
  *" -fpass-plugin="*|*" -fsanitize-coverage-allowlist="*|*" -fsanitize-coverage-ignorelist="*| \
  *" -Xclang -load "*|*" @"*) exec "$@" ;;
esac
# Retry a worker 5 s after a failure (default 60 s).
export DISTCC_BACKOFF_PERIOD=5
# Workers get preprocessed source, so clang no longer knows which code came from system
# headers. These flags only change diagnostics, not the object file.
exec /usr/bin/distcc "$@" -Wno-error -Wno-register -Wno-parentheses-equality -Wno-gnu-line-marker
