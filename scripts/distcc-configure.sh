#!/usr/bin/env bash
# Validate the peer list with one real remote compile, then expose the pool to Soong.
set -euo pipefail
source "$(dirname "$0")/env.sh"
peer_dir="$1"
hosts=()
total_slots=0
while IFS= read -r -d '' file; do
  read -r ip slots < "$file" || true
  [[ "${ip:-}" =~ ^100\.[0-9]+\.[0-9]+\.[0-9]+$ ]] || continue
  [[ "${slots:-}" =~ ^[1-6]$ ]] || continue
  hosts+=("$ip/$slots,lzo")
  total_slots=$((total_slots + slots))
done < <(find "$peer_dir" -maxdepth 1 -type f -name 'distcc-peer-*.env' -print0 2>/dev/null)

if (( ${#hosts[@]} == 0 )); then
  echo "::warning::[distcc] worker metadata was empty; building without distcc"
  exit 0
fi
export DISTCC_HOSTS="${hosts[*]}"
compiler=""
for candidate in "$SRC"/prebuilts/clang/host/linux-x86/clang-r*/bin/clang \
                 "$SRC"/prebuilts/clang/host/linux-x86/clang-stable/bin/clang; do
  if [[ -x "$candidate" ]]; then compiler="$candidate"; break; fi
done
if [[ -z "$compiler" ]]; then
  echo "::warning::[distcc] no executable Clang compiler found; building without distcc"
  exit 0
fi

probe_dir="$RUNNER_TEMP/distcc-probe"
mkdir -p "$probe_dir"
printf 'int distcc_probe(void) { return 0; }\n' > "$probe_dir/probe.c"
compiler_rel="${compiler#"$SRC"/}"
if ! (cd "$SRC" && DISTCC_FALLBACK=0 timeout 60 distcc "$compiler_rel" -c "$probe_dir/probe.c" -o "$probe_dir/probe.o"); then
  echo "::warning::[distcc] remote compile probe failed; building without distcc"
  exit 0
fi
[[ -s "$probe_dir/probe.o" ]] || { echo "::warning::[distcc] remote compile produced no object"; exit 0; }

# The C probe above is too simple: also try a real C++ file with Soong's flags. If it builds
# here but not on a worker, print the worker's error and do not use the pool.
wrapper="$(cd "$(dirname "$0")" && pwd)/distcc-wrap.sh"
cxx_probe=external/protobuf/src/google/protobuf/any_lite.cc
if [[ -f "$SRC/$cxx_probe" ]]; then
  sysroot=prebuilts/gcc/linux-x86/host/x86_64-linux-glibc2.17-4.8
  cxx=("${compiler_rel}++" -c -target x86_64-linux-gnu -m64 -fPIC -O3 -g -gz=zstd
    --gcc-toolchain="$sysroot" --sysroot "$sysroot/sysroot" -std=gnu++20 -nostdinc++
    -fno-exceptions -Wall -Werror -Wextra -Wno-unused -Wno-unused-parameter -Wno-sign-compare
    -Wno-deprecated -Wno-unused-command-line-argument -DHAVE_ZLIB=1 -Iexternal/protobuf/src
    -Iexternal/protobuf/android -Iexternal/protobuf/config -Iexternal/libcxx/include
    -Iexternal/libcxxabi/include -Iexternal/zlib "$cxx_probe")
  if (cd "$SRC" && "${cxx[@]}" -o "$probe_dir/local.o" >/dev/null 2>&1); then
    if ! (cd "$SRC" && DISTCC_FALLBACK=0 timeout 300 "$wrapper" "${cxx[@]}" -o "$probe_dir/remote.o" 2>"$probe_dir/cxx.log"); then
      echo "::warning::[distcc] C++ compile works here but fails on a worker; building without distcc"
      tail -n 40 "$probe_dir/cxx.log"
      exit 0
    fi
    echo "[distcc] C++ remote compile probe passed"
  else
    echo "[distcc] C++ probe does not build locally; skipping it"
  fi
fi

# No localhost slots: the main runner is busy preprocessing and with Java and Rust.
DISTCC_HOSTS="$DISTCC_HOSTS --randomize --localslots_cpp=$(( $(nproc) * 2 ))"
# Soong drops DISTCC_HOSTS from the ninja environment; the hosts file survives.
mkdir -p "$HOME/.distcc"
printf '%s\n' "$DISTCC_HOSTS" > "$HOME/.distcc/hosts"
printf 'DISTCC_HOSTS=%s\n' "$DISTCC_HOSTS" >> "$GITHUB_ENV"
max_jobs="${DISTCC_MAX_JOBS:-80}"
jobs=$((total_slots + 2))
(( jobs > max_jobs )) && jobs="$max_jobs"
printf 'BUILD_JOBS=%s\n' "$jobs" >> "$GITHUB_ENV"
# Full path: Soong's PATH sandbox refuses bare names.
printf 'CC_WRAPPER=%s\nCXX_WRAPPER=%s\n' "$wrapper" "$wrapper" >> "$GITHUB_ENV"
printf 'DISTCC_ACTIVE=1\n' >> "$GITHUB_ENV"
echo "[distcc] enabled with ${#hosts[@]} worker nodes, $jobs concurrent C/C++ jobs and local fallback"
