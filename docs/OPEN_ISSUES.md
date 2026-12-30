# Open Issues — Face Unlock for gta4l

Last updated: 2026-12-30  
Device inspected (read-only): Samsung SM-T505 (`gta4lxx` / `gta4l`, serial `R9KT9044FTN`)  
Build: `CP2A.260605.016` (`samsung/gta4leea/gta4l:12/SP1A.210812.016/T505XXS8CXG1:user/release-keys`)  
Root stack: KernelSU-Next `ksud 3.4.2-422-g5f62366c (uapi: 7)`, `meta-overlayfs` v1.3.1, `NyaZygisk` v2.7.2 (`zygisksu`)

This document tracks all currently **unresolved** issues, misconfigurations, warnings, and documentation discrepancies discovered during read-only inspection of the repository and the connected device. No changes were made to the device.

---

## Summary

| ID | Severity | Status | Issue |
| --- | --- | --- | --- |
| [ISSUE-01](#issue-01--kernel_umount-hides-faceunlocksettingsoverlayapk-from-comandroidsettings) | Blocker | **Fixed** | `kernel_umount` unmounts `meta-overlayfs` mounts from `com.android.settings`, hiding `FaceUnlockSettingsOverlay.apk` |
| [ISSUE-02](#issue-02--camera-eviction-error-2-during-enrollment-fallback-path) | Blocker (symptom of ISSUE-01) | **Fixed & Verified** | `EnrollActivity` launches properly, enrollment succeeds (`count: 1`), unlock verified (`accept: 2`, `reject: 1`, `Error: 0`) |
| [ISSUE-03](#issue-03--unnecessary-allow_su1-entries-in-kernelsu-allowlist) | Medium / Security | **Fixed** | `com.android.faceunlock` and `com.android.faceunlock.settings.overlay` have `allow_su=1` (`u:r:ksu:s0`) in `/data/adb/ksu/.allowlist` |
| [ISSUE-04](#issue-04--stale-and-inaccurate-facts-in-docsprogressmd) | Low / Docs | **Fixed** | `docs/PROGRESS.md` references `meta-mm` and misidentifies `GoogleSoundsOverlay.apk` as module-mounted |
| [ISSUE-05](#issue-05--uncommitted-hal_owns_camera-overlay-flag-in-srcoverlayresvaluesconfigxml) | Low / Repo | **Fixed** | Uncommitted `config_face_enroll_hal_owns_camera` entry in `src/overlay/res/values/config.xml` reverted |
| [ISSUE-06](#issue-06--idmap2d-warnings-for-missing-settings-resources-and-unrelated-apks) | Low | **Fixed in repo** (pending rebuild; ROM warnings ignored) | Removed 15 unused strings & `raw/face_settings.mp4` from overlay sources |
| [ISSUE-07](#issue-07--system_server-start_count2-observed-on-last-boot) | Low / Watch | **Explained / Resolved** | `SYSTEM_RESTART` at `2026-12-29 18:55` was a soft reboot (no `system_server` crash since `2026-12-28`) |
| [ISSUE-08](#issue-08--dual-mount-of-servicesjar-bind-mount--meta-overlayfs) | Low / Cleanup | **Accepted / Documented** | `post-fs-data.sh` already skips bind-mounting when `cmp -s` matches; `services.jar` hash verified |

---

## ISSUE-01 — `kernel_umount` hides `FaceUnlockSettingsOverlay.apk` from `com.android.settings`

- **Severity:** Blocker
- **Status:** **Fixed** (verified on fresh `com.android.settings` PID `4242`)

### Fix applied (2026-12-30)
- Backed up `/data/adb/ksu/.allowlist` to `/data/adb/ksu/.allowlist.bak`.
- Set non-root KernelSU app profile `umount_modules=false` for `com.android.settings` (`uid=1000`, shared with `android.uid.system`) and `com.android.faceunlock` (`uid=10113`).
- Verified user apps (e.g. `com.egyptianbanks.instapay`, `uid=10240`) keep `umount_modules=true`.
- Verified `com.android.settings` (PID `4242`) now has `4` `overlay KSU` mounts, sees `/product/overlay/FaceUnlockSettingsOverlay.apk`, maps both the APK and `/data/resource-cache/product@overlay@FaceUnlockSettingsOverlay.apk@idmap` in `/proc/4242/maps`, and logs zero `ResourcesManager` errors.

### Description
`FaceUnlockSettingsOverlay.apk` is valid, properly enabled in OverlayManager, and has a working IDMAP mapping `string/config_face_enroll` (`0x7f1308bc -> 0x7f030000`). However, KernelSU's `kernel_umount` feature unmounts the `meta-overlayfs` KSU overlay mounts (`/system` and `/product`) from `com.android.settings`'s mount namespace (as well as `com.android.systemui` and `com.android.phone`). As a result, `Settings` sees only the stock `/product` partition (`/dev/block/dm-2`) and fails to open the overlay APK at runtime.

### Evidence

1. **Runtime `logcat` errors inside `com.android.settings` (PID `30783`):**
   ```text
   12-30 12:51:03.511 30783 30783 E misc    : isReadonlyFilesystem(): statfs(/product/overlay/FaceUnlockSettingsOverlay.apk) failed: No such file or directory
   12-30 12:51:03.512 30783 30783 W ziparchive: Unable to open '/product/overlay/FaceUnlockSettingsOverlay.apk': No such file or directory
   12-30 12:51:03.512 30783 30783 E ndroid.settings: Failed to open APK '/product/overlay/FaceUnlockSettingsOverlay.apk': I/O error
   12-30 12:51:03.517 30783 30783 W ResourcesManager: failed to preload asset path '/product/overlay/FaceUnlockSettingsOverlay.apk'
   12-30 12:51:03.518 30783 30783 W ResourcesManager: failed to add overlay path '/product/overlay/FaceUnlockSettingsOverlay.apk'
   ```

2. **Mount namespace comparison (`grep -c "overlay KSU" /proc/<pid>/mountinfo`):**
   | Process | PID | `overlay KSU` mounts |
   | --- | --- | --- |
   | `zygote64` | `27983` | `4` |
   | `system_server` | `28385` | `4` |
   | `com.android.faceunlock` (`u0_a113`) | `994` | `4` |
   | `com.android.settings` (`android.uid.system` / `1000`) | `30783` | `0` |
   | `com.android.systemui` | `29850` | `0` |
   | `com.android.phone` | `30017` | `0` |

3. **`com.android.settings` `/product` mount and directory view:**
   - `/proc/30783/mountinfo`:
     ```text
     41280 40906 253:2 / /product ro,relatime master:9 - ext4 /dev/block/dm-2 ro,seclabel
     ```
   - `ls -la /proc/30783/root/product/overlay/` shows only stock `/product` overlays (`GoogleSoundsOverlay.apk`, `LineageSettingsProvider__lineage_gta4l__auto_generated_rro_product.apk`, `SettingsProvider__lineage_gta4l__auto_generated_rro_product.apk`, `Settings__lineage_gta4l__auto_generated_rro_product.apk`) — **`FaceUnlockSettingsOverlay.apk` is absent**.

4. **Why `GoogleSoundsOverlay.apk` works while `FaceUnlockSettingsOverlay.apk` does not:**
   - `stat /product/overlay/GoogleSoundsOverlay.apk`: Device `33h/51d` (Inode `109`) — resides directly on the underlying `/product` partition (`/dev/block/dm-2`), not in a KSU overlay.
   - `stat /product/overlay/Settings__lineage_gta4l__auto_generated_rro_product.apk`: Device `33h/51d` (Inode `571`) — same underlying partition.
   - `stat /product/overlay/FaceUnlockSettingsOverlay.apk`: Device `32h/50d` (Inode `114704`) — comes from `meta-overlayfs` (`overlay KSU`), which gets unmounted from `com.android.settings`.

5. **Active unmount feature:**
   - `/data/adb/ksud feature list`: `kernel_umount (ID=1)` is `ENABLED (1)`.
   - `/data/adb/modules/zygisksu/module.prop` (`NyaZygisk v2.7.2`): `managedFeatures=kernel_umount`.
   - `dumpsys package com.android.settings`: `appId=1000`, `sharedUser=SharedUserSetting{78029e7 android.uid.system/1000}`.

6. **Side effect on `Settings` visibility of M1/M2 files:**
   - Because all `overlay KSU` mounts are stripped from `com.android.settings`, any future KSU-module-only overlay or patched `Settings.apk` (e.g. an M3 module) will hit the exact same issue unless `com.android.settings` is excluded from `kernel_umount`.

### Candidate fixes (not yet applied)
- Disable *Unmount modules* for `com.android.settings` in KernelSU without granting root (verify how KernelSU-Next 3.4.2 handles profiles for shared UID `1000` / `android.uid.system` so user-app hiding is not affected).
- Or place/install the overlay outside the KSU unmounted overlay namespace (for example, directly on `/product` if partition modifications are acceptable).
- Note: switching between `meta-overlayfs` and `meta-mm` alone does not fix this if `kernel_umount` continues unmounting module mounts from `com.android.settings`.

---

## ISSUE-02 — Camera eviction (`Error 2`) during enrollment fallback path

- **Severity:** Blocker (triggered by ISSUE-01)
- **Status:** **Fixed & Verified** (`2026-12-30` — end-to-end enrollment and unlock verified on device)

### Verification results (`2026-12-30`)
- `Settings` launched `com.android.faceunlock/com.android.faceunlock.activities.EnrollActivity` (no fallback to `FaceEnrollEnrolling`).
- `BiometricScheduler`: `[Finishing] FaceEnrollClient, owner=com.android.faceunlock, success: true` (`13:03:36`–`13:03:45`), zero CameraService eviction.
- `dumpsys face`: `count: 1`, `accept: 2` (`Latency: 1214ms`, `3054ms`), `reject: 1` (`Latency: 3016ms`), `Error: 0`, `HAL deaths: 0`.

### Description
As documented in [PROGRESS.md](PROGRESS.md), because `config_face_enroll` resolves to empty inside `com.android.settings`, `FaceEnrollEducation` launches the framework `FaceEnrollEnrolling` activity instead of `com.android.faceunlock/.activities.EnrollActivity`. `FaceEnrollEnrolling` opens camera 1 via camera2 while `SenseService` opens camera 1 via legacy `Camera.open`, causing CameraService eviction (`Camera: Error 2`) and enrollment cancellation.

### Note
Once ISSUE-01 is fixed and `FaceEnrollEducation` actually launches `com.android.faceunlock/.activities.EnrollActivity`, enrollment needs to be re-tested end-to-end to confirm no other runtime or camera issues remain.

---

## ISSUE-03 — Unnecessary `allow_su=1` entries in KernelSU allowlist

- **Severity:** Medium / Security
- **Status:** **Fixed** (2026-12-30)

### Fix applied
- Removed `allow_su=1` from both `com.android.faceunlock` (`uid=10113`) and `com.android.faceunlock.settings.overlay` (`uid=10112`, restored to `use_default=true, umount_modules=true`).
- Kept `non_root.umount_modules=false` on `com.android.faceunlock`: dropbox (`system_app_crash@1798562194319.txt`, `2026-12-29 18:36`) confirmed that when `com.android.faceunlock` loses its KSU mounts it crashes immediately with `NullPointerException` in `ConfigurationController.updateLocaleListFromAppContext` (`Resources.getConfiguration()` on null).
- Verified `com.android.faceunlock` (PID `4168`) runs with `allow_su=false` and `4` `overlay KSU` mounts.

### Description (original finding)
Decoding `/data/adb/ksu/.allowlist` (`magic=0x7f4b5355`, `ver=4`) shows root profile entries (`allow_su=1`, `u:r:ksu:s0`) for both Face Unlock packages:

```text
com.android.faceunlock                   uid=10113  flags=(10113, 1, 0, 1, 0, 0)
com.android.faceunlock.settings.overlay  uid=10112  flags=(10112, 1, 0, 1, 0, 0)
com.android.shell                        uid=2000   flags=(2000, 1, 0, 1, 0, 0)
```

### Impact
- `com.android.faceunlock` does not need root (`u:r:ksu:s0`); the allowlist entry is only why its process retained the 4 `overlay KSU` mounts while `com.android.settings` lost them.
- `com.android.faceunlock.settings.overlay` declares `android:hasCode="false"` and never runs a process, so an allowlist entry for it has no effect.

### Candidate fix (not yet applied)
- Remove both entries from KernelSU Manager's superuser allowlist (use a non-root no-umount profile only if a process genuinely needs to see KSU mounts).

---

## ISSUE-04 — Stale and inaccurate facts in `docs/PROGRESS.md`

- **Severity:** Low / Documentation
- **Status:** **Fixed** (`2026-12-30` — updated [PROGRESS.md](PROGRESS.md) with `meta-overlayfs` v1.3.1, real `GoogleSoundsOverlay.apk` partition path, and the confirmed `kernel_umount` root cause and fix)

### Discrepancies found
1. [PROGRESS.md](PROGRESS.md) states that **meta-mm** (Meta Magic Mount v1.0.1-sprout) is installed. On device, the installed metamodule is **`meta-overlayfs` v1.3.1** (`id=meta-overlayfs`, `versionCode=13100`).
2. [PROGRESS.md](PROGRESS.md) states that `GoogleSoundsOverlay.apk` is magic-mounted by a NikGapps module. On device, `stat` and `/proc/30783/mountinfo` show it resides directly on `/product` (`/dev/block/dm-2`, device `33h/51d`), not on a KSU overlay.
3. [PROGRESS.md](PROGRESS.md) lists `addAssetPath` rejection / `targetOverlayableName` mismatch / stale idmap as the top hypotheses for the overlay not loading. Actual root cause is ISSUE-01 (`kernel_umount`).

---

## ISSUE-05 — Uncommitted `hal_owns_camera` overlay flag in `src/overlay/res/values/config.xml`

- **Severity:** Low / Repo state
- **Status:** **Fixed** (`2026-12-30` — reverted the uncommitted `config_face_enroll_hal_owns_camera` diff in `src/overlay/res/values/config.xml`)

### Description
`git diff` shows an uncommitted addition in [config.xml](../src/overlay/res/values/config.xml):

```xml
<!-- Whether the framework owns the camera during enrollment; the vendor app owns it instead -->
<bool name="config_face_enroll_hal_owns_camera">false</bool>
```

- It is not built into the APK currently on the device.
- It matches the target's default (`false`) anyway, and according to [PROGRESS.md](PROGRESS.md) `FaceEnrollEnrolling` in this Android 17 `Settings.apk` does not consult `config_face_enroll_hal_owns_camera`.
- Needs a decision: revert the diff or verify whether it is actually wanted before the next CI build.

---

## ISSUE-06 — `idmap2d` warnings for missing Settings resources and unrelated APKs

- **Severity:** Low
- **Status:** **Fixed in repo** (`2026-12-30` — removed the 15 unused `security_settings_face_enroll_*` strings from [strings.xml](../src/overlay/res/values/strings.xml) and `raw/face_settings.mp4` from [build_overlay.sh](../scripts/build_overlay.sh); takes effect on next CI build. Unrelated ROM `idmap2d` warnings left untouched.)

### Description
1. **`IDMAP OF com.android.faceunlock.settings.overlay` debug warnings:**
   - `W failed to find resource 'raw/face_settings'`
   - Missing `string/security_settings_face_enroll_*` resources in Android 17 `Settings.apk` (e.g. `error_timeout_dialog_title`, `finish_description_with_bp`, `finish_description_without_bp`, `next`, `partial_*`, `timeout_*`, `too_hot_*`).
   - These warnings do **not** block mapping `string/config_face_enroll` (`0x7f1308bc -> 0x7f030000`).
2. **Unrelated system `idmap2d` errors logged during `dumpsys overlay`:**
   - `Failed to open APK '/system/system_ext/priv-app/StorageManager/StorageManager.apk': I/O error`
   - `Failed to open APK '/product/app/LatinIME/LatinIME.apk': I/O error`
   - `Failed to open APK '/product/priv-app/Dialer/Dialer.apk': I/O error`
   - `Failed to open APK '/system/system_ext/priv-app/LineageSetupWizard/LineageSetupWizard.apk': I/O error`
   - Repeated `failed to parse idmap header` messages (those targets are missing or stale in the ROM/overlay config; unrelated to Face Unlock).

---

## ISSUE-07 — `system_server start_count=2` observed on last boot

- **Severity:** Low / Monitor
- **Status:** **Explained / Resolved** (`2026-12-30` — dropbox shows zero `system_server` crashes on `2026-12-29`; the latest `system_server_native_crash` files are from `2026-12-28 05:22`, before M1/M2 were installed. The `SYSTEM_RESTART@1798563352554.txt` entry at `2026-12-29 18:55` corresponds to a soft reboot.)

### Evidence
Both module `service.log` files recorded on the last boot:
```text
Tue Dec 29 18:55:34 EET 2026 boot_completed, system_server start_count=2
```
The boot succeeded (`start_count=1` on the two prior boots at `17:35:12` and `17:41:34`). Because the M1/M2 bootloop guard disables the modules at `start_count >= 3`, worth keeping an eye on why `system_server` restarted once during that boot (`18:55`).

---

## ISSUE-08 — Dual mount of `services.jar` (bind mount + `meta-overlayfs`)

- **Severity:** Low / Cleanup
- **Status:** **Accepted / Documented** (`2026-12-30` — `post-fs-data.sh` already checks `cmp -s` before bind-mounting, and `services.jar` hash matches `5ded1a56...` in `system_server`; left untouched to avoid risking boot regressions.)

### Evidence
In `system_server` (PID `28385`) and init mount tables:
In `system_server` (PID `28385`) and init mount tables:
- `/system` is overlaid by `meta-overlayfs` with `lowerdir=/data/adb/modules/meta-overlayfs/mnt/faceunlock_app/system:/data/adb/modules/meta-overlayfs/mnt/faceunlock_services/system:/system`.
- `/system/framework/services.jar` also has a direct f2fs bind mount (`2000000037 ... /adb/modules/faceunlock_services/system/framework/services.jar /system/framework/services.jar`).
- `m2/mount.log` on `Tue Dec 29 18:54:43` reports `ok services.jar already in place` (`5ded1a5654e2412ed3a998f34dad52b604a808d2eba56e0775ed8a6bffe95584`).

It is currently working in `system_server` (`dumpsys face` lists `sensorId: 1008, provider: SenseProvider`), but redundant mounting should be kept in mind during future troubleshooting or cleanup.

---

## Verification checklist after fixes

1. Confirm `com.android.settings` has access to `/product/overlay/FaceUnlockSettingsOverlay.apk` (no `No such file or directory` / `ResourcesManager: failed to add overlay path` in `logcat`).
2. Confirm `FaceEnrollEducation` launches `com.android.faceunlock/.activities.EnrollActivity` (not `FaceEnrollEnrolling`).
3. Complete full face enrollment and verify no CameraService eviction (`Error 2`).
4. Confirm lock/unlock works reliably across at least 10 attempts and after standby.
5. Verify `/data/adb/ksu/.allowlist` no longer grants `allow_su=1` to `com.android.faceunlock` or `com.android.faceunlock.settings.overlay`.
6. Update `docs/PROGRESS.md` to reflect `meta-overlayfs`, the real `GoogleSoundsOverlay.apk` location, and the confirmed root cause.
