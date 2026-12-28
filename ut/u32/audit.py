"""Offline source and resolved-config checks. Never reads any device."""
import argparse
import json
import re
from pathlib import Path

HERE = Path(__file__).resolve().parent
PINS = json.loads((HERE / 'sources.json').read_text())
FRAGMENTS = ['kona-perf_defconfig', 'debugfs.config', 'xiaomi/sm8250-common.config', 'xiaomi/lmi.config']


def settings(data):
    result = {}
    for line in data.splitlines():
        if line.startswith('CONFIG_') and '=' in line:
            key, value = line.split('=', 1)
            result[key] = value
        elif re.fullmatch(r'# CONFIG_\w+ is not set', line):
            result[line.split()[1]] = 'n'
    return result


def check(root, resolved=None):
    device, common, kernel = [root / s for s in
        ('device_xiaomi_lmi', 'device_xiaomi_sm8250-common', 'kernel_xiaomi_sm8250')]
    expected = {
        device/'BoardConfig.mk': ['TARGET_OTA_ASSERT_DEVICE := lmi',
                                  'TARGET_KERNEL_CONFIG += vendor/xiaomi/lmi.config'],
        device/'lineage_lmi.mk': ['PRODUCT_DEVICE := lmi'],
        common/'BoardConfigCommon.mk': ['TARGET_KERNEL_SOURCE := kernel/xiaomi/sm8250',
            'TARGET_KERNEL_CONFIG := vendor/kona-perf_defconfig vendor/debugfs.config vendor/xiaomi/sm8250-common.config',
            'BOARD_KERNEL_IMAGE_NAME := Image', 'BOARD_KERNEL_PAGESIZE := 4096'],
        kernel/'Makefile': ['VERSION = 4', 'PATCHLEVEL = 19', 'SUBLEVEL = 325'],
        kernel/'arch/arm64/boot/dts/vendor/qcom/Makefile': [
            'lmi-sm8250-overlay.dtbo-base := kona.dtb kona-v2.dtb kona-v2.1.dtb'],
    }
    for path, lines in expected.items():
        missing = set(lines) - {' '.join(row.split()) for row in path.read_text().replace(chr(92)+chr(10),' ').splitlines()}
        if missing:
            raise ValueError(f'{path}: {missing}')
    cfg = kernel/'arch/arm64/configs/vendor'
    base = settings('\n'.join((cfg/f).read_text() for f in FRAGMENTS))
    needs = settings((HERE/'ubuntu.config').read_text())
    needs.update(CONFIG_MACH_XIAOMI_LMI='y', CONFIG_ARCH_KONA='y',
                 CONFIG_BUILD_ARM64_DT_OVERLAY='y', CONFIG_TOUCHSCREEN_FTS_MI='y')
    if base.get('CONFIG_MACH_XIAOMI_LMI') != 'y':
        raise ValueError('missing lmi board')
    report = dict(pins=PINS, kernel='4.19.325', target='lmi',
                  raw_pid_ns=base.get('CONFIG_PID_NS'), resolved=False,
                  hardware_tested=False, boot_image=False, halium_verified=False)
    if resolved:
        actual = settings(resolved.read_text())
        diff = {k: [actual.get(k), v] for k, v in needs.items() if actual.get(k) != v}
        if diff:
            raise ValueError(f'Kconfig mismatches [actual, required]: {diff}')
        report.update(resolved=True, checked=needs)
    return report


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('root', type=Path)
    parser.add_argument('--config', type=Path)
    args = parser.parse_args()
    print(json.dumps(check(args.root, args.config), indent=2))
