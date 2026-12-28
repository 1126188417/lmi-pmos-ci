# Redmi K30 Pro (lmi) Ubuntu Touch U2+U3

**Components only. No device image. Do not flash.** The top-level B19 instructions are for Nura and do not apply to Ubuntu Touch.

| Check | Evidence | Result |
|---|---|---|
| Kernel | [52251655719](https://github.com/1126188417/lmi-pmos-ci/actions/runs/52251655719) | Linux 4.19.312, ARM64 Image, three Kona DTBs and lmi DTBO. 11 modules compiled. The artifact retains their names only. |
| OS | [52251914270](https://github.com/1126188417/lmi-pmos-ci/actions/runs/52251914270) | Ubuntu 24.04.5 LTS, ARM64, Lomiri. Only the common rootfs was read. No FP4 or surya boot or device images used. Archive digest matched two UBports HTTPS indices. Detached signature not verified. Report only. |
| Independent inspection | [52254537737](https://github.com/1126188417/lmi-pmos-ci/actions/runs/52254537737) | Pinned artifact digests matched. Image 46,596,112 bytes. All three offline overlay merges passed. Six synthetic LP tests passed. |

Use the corrected runs above. The first joint run used a superseded kernel config and a mismatched rootfs filename filter. Workflows are split for incremental builds. The verification workflow is bound to the two recorded artifact IDs and digests. Refresh these together after rebuilding or artifact expiry.

* Kernel Image SHA256 `02a9dda1d0af5bb83951a1c0f31dbe4a1f65addfc8956128b1fc51d954bf9208`
* Generic rootfs SHA256 `78c2886e373f30d4e71acba7265d14a7e1bea9987628220f32604d2b32e8b4db`

## Open requirements

1. Run probe.py locally on B19. The probe checks only primary LP metadata slot 0, selected partition names and sizes, the current boot header and a vendor filesystem hint. It cannot confirm Android version or vendor compatibility.
2. Verify the matching lmi firmware/vendor build, original boot parameters, partition strategy, device-specific recovery path and backups. The B19 boot header is not a stock reference.
3. Confirm Halium userspace and initramfs compatibility, AppArmor patches and policy, binder devices, firmware and module requirements. Rebuild and stage required modules. Authenticate the OS archive before packaging.
4. Only then finalize deviceinfo.in, init and mounts, and validate assembled images offline. No phone writes are authorized by this audit.
