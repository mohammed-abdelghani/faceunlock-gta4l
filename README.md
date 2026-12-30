# Face Unlock for gta4l

**العربية:** [README.ar.md](README.ar.md)

[![Build](https://github.com/mohammed-abdelghani/faceunlock-gta4l/actions/workflows/unified.yml/badge.svg)](https://github.com/mohammed-abdelghani/faceunlock-gta4l/actions/workflows/unified.yml)
[![License](https://img.shields.io/badge/license-Apache--2.0-blue.svg)](LICENSE)

Software face unlock for the Samsung Galaxy Tab A 8.0 (SM-T505, `gta4l`)
running a custom LineageOS-based Android 17 build, powered by KernelSU Next.

The implementation is based on **ParanoidSense**: a software face sensor
inside `system_server` that captures frames from the front camera and runs
the Megvii face engine. It requires no `biometrics.face` hardware HAL and
registers as a **WEAK (Class 2)** biometric.

---

## Features

- Full ParanoidSense stack delivered as a **single unified KernelSU module**
  (`faceunlock-gta4l.zip`, id `faceunlock_gta4l`).
- **OTA-safe `services.jar` patching**: the module detects ROM updates by
  hash and re-patches the new `services.jar` automatically on the device.
- **Fail-safe design**: if the ROM changes in an incompatible way, the
  stock `services.jar` is left untouched — no bootloop.
- **Bootloop protection**: the module disables itself if `system_server`
  restarts repeatedly before boot completes.
- No partition modification; all changes are runtime mounts under
  `/data/adb/modules`.

## Verified target

| Property | Value |
| --- | --- |
| Device | Samsung SM-T505 (`gta4lxx` / `gta4l`) |
| `ro.build.fingerprint` | `samsung/gta4leea/gta4l:12/SP1A.210812.016/T505XXS8CXG1:user/release-keys` |
| `ro.build.display.id` | `CP2A.260605.016` |
| Android | 17 (SDK 37), arm64-v8a |
| Root | KernelSU Next (`ksud` userspace) + metamodule for system mounts |

> **Status:** verified working on `CP2A.260605.016` — face enrolled and
> unlock accepted on device.

## Repository layout

| Path | Description |
| --- | --- |
| `src/app` | FaceUnlock app sources (`com.android.faceunlock`) |
| `src/services` | Sense provider classes and `services.jar` patching logic |
| `src/overlay` | Settings RRO overlay sources |
| `src/app-files` | Priv-app permission and feature XMLs |
| `module/unified` | KernelSU module scripts and properties |
| `scripts` | Build, packaging, and verification scripts |
| `inputs` | SHA-256 checksums of pinned base image inputs |
| `docs` | Architecture and third-party notices |

See [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) for a detailed description
of the module design and boot-time behavior.

## Building

All compilation runs in **GitHub Actions** — no build tools are required
locally.

1. Push your changes to `main`.
2. Open **Actions → Unified OTA-safe module → Run workflow**
   (`workflow_dispatch`). Builds are manual-only; pushes never trigger
   them automatically.
3. Download the `faceunlock-gta4l` artifact (`faceunlock-gta4l.zip`) from
   the workflow run summary.

The base image inputs (`framework.jar`, `services.jar`,
`framework-res.apk`, `com.android.art.capex`) are distributed as a GitHub
Release asset (`baseimage-v1`). Their SHA-256 checksums are recorded in
`inputs/SHA256SUMS.baseimage`.

The module zip contains:

| Component | Purpose |
| --- | --- |
| `FaceUnlock.apk` | Privileged app: camera, Megvii engine, enrollment UI |
| `FaceUnlockSettingsOverlay.apk` | RRO pointing Settings to the vendor enroll activity |
| `sense-classes.dex` | Sense provider classes injected into `services.jar` |
| `patcher.dex` | On-device `services.jar` rewriter (dexlib2) |
| Permission XMLs + `system.prop` | Priv-app permissions, `ro.face.sense_service=true` |

Any failure in dex verification, `ServicesPatcher` self-check, APK
signing, or zipalign checks stops the build — no module zip is produced.

## Installing

1. Install `faceunlock-gta4l.zip` through the KernelSU manager.
2. Reboot the device.

After boot, verify:

```sh
adb shell getprop ro.face.sense_service      # expected: true
adb shell dumpsys face                       # must list a SenseProvider sensor
adb shell cmd overlay list | grep -i face    # FaceUnlockSettingsOverlay enabled
```

Then enroll a face in **Settings → Security → Face Unlock**, lock the
screen, and unlock at least ten times in a row — including once after a
few minutes of standby.

## OTA updates

The module survives ROM/OTA updates on the same device:

- `post-fs-data.sh` hashes the stock `services.jar` on every boot.
- If the hash changed (OTA), the on-device patcher re-patches the new jar
  and caches the result.
- `post-mount.sh` bind-mounts the patched jar above any metamodule
  overlay before zygote starts.

If a future ROM changes a required class or method signature, patching
aborts safely and the stock `services.jar` stays in place — the device
boots normally, only face unlock is unavailable until the patcher is
updated.

## Recovery

The module includes two independent protection layers: safe abort (stock
`services.jar` untouched when hooks do not match) and a runtime guard
that disables the module after three `system_server` restarts before
`sys.boot_completed`.

If the device still fails to boot:

1. **KernelSU Safe Mode** — after the first boot animation, press Volume
   Down more than three times (press-release). All modules are disabled;
   uninstall `faceunlock_gta4l` from the manager and reboot. Confirm the
   Safe Mode listener works on this build before relying on it.
2. **ADB recovery** — if `adb` responds during the failed boot:
   ```sh
   adb shell
   touch /data/adb/modules/faceunlock_gta4l/disable
   adb reboot
   ```
3. **Recovery / ksud** — boot a custom recovery, mount `data`, then run
   `/data/adb/ksud module disable faceunlock_gta4l` and reboot.
   Deleting `/data/adb/ksud` prevents all module loading entirely.
4. **Last resort** — reflash the ROM image. The module uses runtime
   mounts only and modifies no partition, so reflashing restores the
   stock state.

## Limitations

- **WEAK (Class 2) biometric.** It MUST NOT be used to authorize
  payments or banking applications.
- Front camera only — no IR or depth sensor.
- Recognition quality depends on lighting; low-light performance is
  limited compared to dedicated hardware.
- Face templates are stored in the app's private data; clearing app data
  deletes all enrolled faces.
- Designed and verified for the target build above; other devices or ROM
  revisions are unsupported.

## License and third-party notices

Module scripts and source adaptations are licensed under
[Apache-2.0](LICENSE). The Megvii face engine libraries and model files
are proprietary and redistributed as provided by the ParanoidSense
upstream projects — see [docs/THIRD_PARTY_NOTICES.md](docs/THIRD_PARTY_NOTICES.md)
before redistributing any built module.
