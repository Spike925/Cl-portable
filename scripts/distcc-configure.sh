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
  [[ "${slots:-}" =~ ^[1-4]$ ]] || continue
  hosts+=("$ip/$slots")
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

DISTCC_HOSTS="$DISTCC_HOSTS localhost/4"
# Soong drops DISTCC_HOSTS from the ninja environment; the hosts file survives.
mkdir -p "$HOME/.distcc"
printf '%s\n' "$DISTCC_HOSTS" > "$HOME/.distcc/hosts"
printf 'DISTCC_HOSTS=%s\n' "$DISTCC_HOSTS" >> "$GITHUB_ENV"
jobs=$((total_slots + 4))
(( jobs > 48 )) && jobs=48
printf 'BUILD_JOBS=%s\n' "$jobs" >> "$GITHUB_ENV"
# Full path: Soong's PATH sandbox refuses a bare "distcc".
distcc_bin="$(command -v distcc)"
printf 'CC_WRAPPER=%s\nCXX_WRAPPER=%s\n' "$distcc_bin" "$distcc_bin" >> "$GITHUB_ENV"
printf 'DISTCC_ACTIVE=1\n' >> "$GITHUB_ENV"
echo "[distcc] enabled with ${#hosts[@]} worker nodes, $jobs concurrent C/C++ jobs and local fallback"
