#!/usr/bin/env bash
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
root=$(realpath "$1")
out="$root/out"
mkdir -p "$out"
python3 "$here/audit.py" "$root"
cd "$root/kernel_xiaomi_sm8250"
export ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- CROSS_COMPILE_ARM32=arm-linux-gnueabi-
export CLANG_TRIPLE=aarch64-linux-gnu- LLVM=1
cfg=arch/arm64/configs/vendor
bash scripts/kconfig/merge_config.sh -m -O "$out" "$cfg/kona-perf_defconfig" \
  "$cfg/xiaomi/sm8250-common.config" "$cfg/xiaomi/lmi.config" "$here/ubuntu.config"
make O="$out" olddefconfig
python3 "$here/audit.py" "$root" --config "$out/.config" | tee "$out/audit.json"
targets=(init/main.o drivers/android/binder.o kernel/pid_namespace.o security/apparmor/lsm.o)
make -j"$(nproc)" O="$out" "${targets[@]}"
cd "$out"
for obj in "${targets[@]}"; do
    readelf -h "$obj" | grep -E 'Machine:.*AArch64'
done
sha256sum .config "${targets[@]}" | tee SHA256SUMS
