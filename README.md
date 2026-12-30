# Face Unlock for gta4l (KernelSU Next modules)

Software face unlock for the Samsung SM-T505 (`gta4l`) running the custom
LineageOS-based Android 17 build. The implementation is ParanoidSense: a
software face sensor inside `system_server` that uses the front camera and
the Megvii face engine. It does not require a biometrics.face hardware HAL
and registers as a WEAK (Class 2) biometric.

This repository produces a **unified OTA-safe KernelSU module**
(`faceunlock-gta4l.zip`, id `faceunlock_gta4l`) that installs the full
ParanoidSense stack and patches `services.jar` dynamically on the device:

| Artifact | Module ID | Content |
| --- | --- | --- |
| `faceunlock-gta4l.zip` | `faceunlock_gta4l` | `com.android.faceunlock` priv-app, Settings RRO overlay, permission XMLs, `ro.face.sense_service=true`, `sense-classes.dex`, and on-device `dexlib2` patcher (`patcher.dex`) |

On install and on every boot (`post-fs-data.sh`), the module checks the
SHA-256 of the stock `/system/framework/services.jar`. After a ROM/OTA
update, it automatically re-patches the new `services.jar` (appending
`sense-classes.dex` as the next `classesN.dex`), caches it, and
bind-mounts it in `post-mount.sh` above any metamodule overlay. If a
future ROM changes a required method signature, patching aborts safely
and leaves the stock `services.jar` untouched (no bootloop). It also
enforces non-root `umount_modules=false` KernelSU profiles for
`com.android.settings` and `com.android.faceunlock`.

Legacy split modules (`faceunlock_app` / `faceunlock-m1.zip` and
`faceunlock_services` / `faceunlock-m2.zip`) remain in the repo for
reference and are automatically disabled if present when installing the
unified module.

## Verified target

| Property | Value |
| --- | --- |
| Device | Samsung SM-T505 (`gta4lxx` / `gta4l`) |
| `ro.build.fingerprint` | `samsung/gta4leea/gta4l:12/SP1A.210812.016/T505XXS8CXG1:user/release-keys` |
| `ro.build.display.id` | `CP2A.260605.016` |
| Android | 17 (SDK 37), arm64-v8a |
| Root | KernelSU Next, `ksud` userspace |

The four base image inputs (`framework.jar`, `services.jar`,
`framework-res.apk`, `com.android.art.capex`) are distributed as a
GitHub Release asset of this private repository. Their SHA-256 checksums are
recorded in `inputs/SHA256SUMS.baseimage`.

> **Status:** bring-up in progress — see [docs/PROGRESS.md](docs/PROGRESS.md)
> for the full debugging log and the current blocker.

## Building

All compilation runs in GitHub Actions. No build tools are required locally.

1. Push to `main` or run the workflows manually (`workflow_dispatch`).
2. `M1 app` produces the `faceunlock-m1` artifact; `M2 services.jar`
   produces the `faceunlock-m2` artifact.
3. Download the artifacts from the workflow run summary.

Any failure in dex verification, permission patching, APK signing or
zipalign checks stops the build and no module zip is produced.

## Installing

Install `faceunlock-m1.zip` first, then `faceunlock-m2.zip`, through the
KernelSU manager. Reboot after each install.

After boot:

```sh
adb shell getprop ro.face.sense_service     # true
adb shell dumpsys face                      # must list a SenseProvider sensor
adb shell cmd overlay list | grep -i face   # FaceUnlockSettingsOverlay enabled
```

Then enroll a face in Settings > Security > Face Unlock, lock the screen
and unlock at least ten times in a row, including once after a few minutes
of standby.

## Manual recovery

The modules ship with two independent protection layers: an install-time
fingerprint check and a runtime guard that disables the module when
`system_server` restarts three times before `sys.boot_completed`.

If the device still fails to boot:

1. KernelSU Safe Mode: after the first boot animation, press the Volume
   Down key more than three times (press-release, not hold). All modules
   are disabled; uninstall the offending module from the manager and
   reboot. Note: the Safe Mode volume-key listener is part of the kernel
   integration; confirm it works on this build before relying on it.
2. ADB recovery: if `adb` still responds during the failed boot, run
   `adb shell`, then `touch /data/adb/modules/faceunlock_services/disable`
   (and the same for `faceunlock_app`), then `adb reboot`.
3. Recovery/ksud: boot to a custom recovery, mount `data`, and run
   `/data/adb/ksud module disable faceunlock_services` (same for
   `faceunlock_app`), then reboot. Deleting `/data/adb/ksud` prevents all
   module loading entirely.
4. Last resort: reflash the ROM image. The modules are runtime mounts only
   and do not modify any partition, so reflashing restores the stock state.

## Limitations

- WEAK (Class 2) face recognition. It MUST NOT be used to authorize
  payments or banking applications.
- Recognition uses the front camera only; there is no IR or depth sensor.
- Recognition quality depends on lighting; low-light performance is
  limited compared to dedicated hardware.
- Face templates are stored in the app's private data. Clearing the app
  data deletes all enrolled faces.

## License and third-party notices

Module scripts and source adaptations are Apache-2.0. The Megvii face
engine libraries and model files are proprietary and are redistributed as
provided by the ParanoidSense upstream projects; see
`docs/THIRD_PARTY_NOTICES.md`.
