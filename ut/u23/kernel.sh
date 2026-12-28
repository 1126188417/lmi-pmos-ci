#!/usr/bin/env bash
set -euo pipefail
root=$(realpath "$1")
out="$root/out"
dest="$root/kernel-report"
mkdir -p "$dest"
bash ut/u1/build.sh "$root"
cp "$out/audit.json" "$dest"
cp "$out/.config" "$dest/resolved.config"
cd "$root/kernel_xiaomi_sm8250"
export ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- CROSS_COMPILE_ARM32=arm-linux-gnueabi-
export CLANG_TRIPLE=aarch64-linux-gnu- LLVM=1
for task in dtbs Image modules; do
    log="$root/$task.log"
    if ! make -j"$(nproc)" O="$out" "$task" >"$log" 2>&1; then
        grep -Ei 'error:|error [0-9]|undefined reference|No rule|not found' "$log" | head -35 || true
        tail -30 "$log"
        exit 1
    fi
    tail -3 "$log"
    if [[ "$task" == dtbs ]]; then
        dt="$out/arch/arm64/boot/dts/vendor/qcom"
        for f in kona.dtb kona-v2.dtb kona-v2.1.dtb lmi-sm8250-overlay.dtbo; do
            fdtget "$dt/$f" / model
            cp "$dt/$f" "$dest/"
        done
        fdtget "$dest/lmi-sm8250-overlay.dtbo" / model | grep -i lmi
    fi
done
cp "$out/arch/arm64/boot/Image" "$dest"
readelf -h "$out/vmlinux" | grep -E 'Machine:.*AArch64'
find "$out" -name '*.ko' -printf '%P\n' | sort >"$dest/modules.list"
cd "$dest"
sha256sum * >SHA256SUMS
cat SHA256SUMS
