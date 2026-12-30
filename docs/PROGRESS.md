# Progress & Debugging Report — Face Unlock for gta4l

Last updated: 2026-12-30
Status: **WORKING — Face Unlock enrolled and unlocking on device (`count: 1`, `accept: 2`, `reject: 1`, `Error: 0`)**

This document records everything done so far, the evidence behind each
conclusion, and the open problem currently being debugged.

---

## 1. Goal

Software face unlock for Samsung SM-T505 (`gta4l`, KernelSU-Next rooted,
custom LineageOS-based Android 17 / SDK 37, arm64-v8a) using the
ParanoidSense stack: a software face sensor inside `system_server`
(`SenseProvider`) talking to a privileged app (`com.android.faceunlock`,
`SenseService`) that runs the Megvii face engine on front-camera frames.

Two KernelSU modules, built exclusively in GitHub Actions:

| Module | Artifact | Content |
| --- | --- | --- |
| `faceunlock_app` | `faceunlock-m1` | priv-app APK, Settings RRO overlay, permission/feature XMLs |
| `faceunlock_services` | `faceunlock-m2` | patched `services.jar` (Sense provider hooks), `ro.face.sense_service=true` |

Private repo: `mohammed-abdelghani/faceunlock-gta4l` (local `~/Projects/facework`).

## 2. What is done

### 2.1 CI / build pipeline (complete, green)

- `inputs/` — pinned base image files with SHA-256 (`inputs/SHA256SUMS.baseimage`):
  `framework.jar`, `services.jar`, `framework-res.apk`, `com.android.art.capex`
  (ART apex is `com.android.art.capex`, not `com.google.android.art`).
- `src/services` — Java sources for the Sense provider/services hooks
  (from `tb321fu-faceunlock-patch` cp3a pins via `scripts/fetch_upstream.sh`).
- `src/app` — FaceUnlock app sources (`paranoidsense-gsi-port`), package
  renamed to `com.android.faceunlock`.
- `src/overlay` — Settings RRO (`config_face_enroll` → vendor
  `EnrollActivity`, lottie/intro flags).
- `scripts/` — `build_services.sh`, `build_dex.sh` (capex-aware),
  `build_app.sh`, `build_overlay.sh`, `apply_hooks`, `check_dex`,
  `pack_m1.sh`, `pack_m2.sh`, `check_permissions.py`, `setup_tools.sh`,
  `fetch_upstream.sh`.
- Workflows `.github/workflows/m1-app.yml`, `m2-services.yml` — both green.
- Signing keystore generated outside the repo (`~/Projects/facework-keys/`),
  alias `faceunlock`, stored as GH secret `FACEUNLOCK_KEYSTORE_BASE64`.
- `check_permissions.py` accepts plain `name=` attributes in
  `/system/etc/permissions` XMLs (not only `android:name=`).

### 2.2 Device state

- M1 installed via `ksud module install`; module id `faceunlock_app`,
  enabled. Files live under `/data/adb/modules/faceunlock_app/system/`.
- **KernelSU-Next 3.4.2 needs a metamodule for system file mounts** — no
  mounts existed at all (all other modules were zygisk-only). Installed
  **`meta-overlayfs` v1.3.1** (`id=meta-overlayfs`, `versionCode=13100`).
  Mounts now work: `/system/priv-app/FaceUnlock/FaceUnlock.apk` and
  `/product/overlay/FaceUnlockSettingsOverlay.apk` are visible.
- Package `com.android.faceunlock` installed; CAMERA permission granted.
- `dumpsys face` lists `sensorId 1008, provider SenseProvider` — the
  patched provider is alive in `system_server`.

### 2.3 Bugs found and fixed during bring-up

1. **`SenseProvider.mIsBinding` stuck `true`** — after the first bind
   attempt where `onServiceConnected` never arrived, every later call
   short-circuited with "Service is binding" forever. Fixed by
   `ksud soft-reboot` (restarts zygote/system_server; KSU mounts persist).
   After reboot the provider answered correctly:
   `Ignoring getFeature, no templates enrolled for user: 0`.

2. **Camera client eviction war** — during enrollment,
   `com.android.settings` (PID of `FaceEnrollEnrolling`'s
   `FaceEnrollPreviewFragment`) opened camera 1 via camera2 at the same
   moment `SenseService` opened camera 1 via legacy `Camera.open`.
   CameraService evicted our client → `Camera: Error 2` →
   `MSG_CAMERA_ERROR` → `saveFeatureStop` → enrollment cancelled.
   `dumpsys media.camera` showed the CONNECT/EVICT/CONNECT cycle
   repeating every attempt.

3. **EnrollActivity direct-launch was a false test** —
   `am start -n com.android.faceunlock/.activities.EnrollActivity`
   does nothing useful: `EnrollActivity.init()` only calls
   `mFaceManager.enroll()` when `mToken` (from
   `EXTRA_KEY_CHALLENGE_TOKEN`) is present. Without the framework flow
   there is no token → camera preview runs → timeout → `TryAgainActivity`.
   The real path is Settings → Face Unlock.

## 3. Enrollment flow as verified on device

Settings flow observed (activity history + START logs):

```
FaceSettingsInternalActivity → FaceEnroll → FaceEnrollIntroduction
  → (consent: "I agree") → FaceEnrollEducation → ("Start")
  → FaceEnrollEnrolling   ← WRONG branch, should be com.android.faceunlock EnrollActivity
```

Key code (verified by decompiling the on-device `Settings.apk` with
baksmali — `FaceEnrollEducation.onNextButtonClick`):

```java
final String flattenedString = getString(R.string.config_face_enroll);
if (!TextUtils.isEmpty(flattenedString)) {
    intent.setComponent(ComponentName.unflattenFromString(flattenedString));
} else {
    intent.setClass(this, FaceEnrollEnrolling.class);
}
```

`FaceEnrollEnrolling` (framework path) always opens a camera2 preview
(`FaceEnrollPreviewFragment.openCamera`) — on this Settings build there is
no `hal_owns_camera` gate in `FaceEnrollEnrolling` (that gate only exists
in lineage-22.2/23.x; the device build has the resource
`config_face_enroll_hal_owns_camera` = false but the enrolling code does
not consult it — needs re-verification which exact Settings revision is
installed; `versionName=17`, `targetSdk=37`).

When the framework path runs, `FaceEnrollSidecar.startEnrollment()` calls
`FaceManager.enroll(...)` → `FaceService` → our `SenseProvider` →
`SenseService.enroll()` → `FacePPImpl.saveFeatureStart` → Megvii
(`mgulk workflow prepare`) → `FaceEnrollController` opens camera 1 →
**conflicts with Settings' camera2 client → Error 2 → cancel**.

So the whole chain works up to the camera; the only blocker is that
Settings goes down the framework path instead of launching our
`EnrollActivity` (which shares the same `FaceEnrollController` singleton
with `SenseService` — a single camera1 client, no conflict).

## 4. Previous blocker (RESOLVED) — `kernel_umount` hid the overlay from `Settings`

Root cause confirmed on 2026-12-30 (see [OPEN_ISSUES.md](OPEN_ISSUES.md)):

- `kernel_umount (ID=1)` (managed by `NyaZygisk v2.7.2`) unmounted `meta-overlayfs`
  KSU overlay mounts from `com.android.settings` (PID `30783`, `uid=1000`),
  leaving it with `0` `overlay KSU` mounts and causing `ResourcesManager` to log
  `statfs(/product/overlay/FaceUnlockSettingsOverlay.apk) failed: No such file or directory`.
- `GoogleSoundsOverlay.apk` worked only because it resides directly on the
  underlying `/product` partition (`/dev/block/dm-2`, device `33h/51d`), not on
  a KSU overlay (`32h/50d`).
- **Fix applied:** Configured non-root KernelSU app profiles with
  `umount_modules=false` for `com.android.settings` (`uid=1000`) and
  `com.android.faceunlock` (`uid=10113`), and removed `allow_su=1` from both
  `com.android.faceunlock` and `com.android.faceunlock.settings.overlay`
  (`uid=10112`). User apps (e.g. `com.egyptianbanks.instapay`) retain
  `umount_modules=true`.
- **Verified:** Fresh `com.android.settings` process (`PID 4242`) now has `4`
  `overlay KSU` mounts and maps both `/product/overlay/FaceUnlockSettingsOverlay.apk`
  and its `idmap` in `/proc/4242/maps` with zero `ResourcesManager` errors.

## 5. Next steps (in order of effort)

1. **Diff our overlay APK vs a working module overlay**
   (`GoogleSoundsOverlay.apk`): `aapt2 dump badging`, `dump xmltree
   AndroidManifest.xml`, compare `resources.arsc` version, signature,
   file permissions/SELinux context on device
   (`ls -lZ /product/overlay/FaceUnlockSettingsOverlay.apk`).
2. Check whether the idmap is actually loaded at runtime:
   look for `/data/resource-cache/product@overlay@FaceUnlockSettingsOverlay.apk@idmap`
   inside `/proc/<settings-pid>/maps` after process start, and try
   `cmd overlay enable/disable` cycle + Settings restart.
3. If RFO delivery can't be fixed quickly, **bypass it**: build an M3
   module that magic-mounts a patched `Settings.apk` with
   `config_face_enroll` (and optionally
   `config_face_enroll_hal_owns_camera=true`) set in
   `resources.arsc` directly. Requires adding Settings.apk (~95 MB) as a
   pinned CI input.
4. Alternative bypass: investigate whether
   `config_face_enroll_hal_owns_camera=true` alone (framework path,
   Settings stops opening camera2, passes preview Surface to
   `FaceManager.enroll`) is enough — our provider ignores the Surface and
   the service opens camera1 alone → no eviction. Still needs overlay
   delivery OR the M3 Settings patch.
5. Re-verify which Settings revision is installed (versionName=17,
   targetSdk=37) to pin the correct upstream source for any patch.

## 6. Useful commands collected

```sh
# module/mount state
adb shell "ksud module list"
adb shell "mount | grep /data/adb"
adb shell "ls -la /product/overlay/ | grep -i face"

# overlay state
adb shell "cmd overlay list | grep -i face"
adb shell "dumpsys overlay | grep -B5 -A25 faceunlock.settings.overlay"
adb shell "dumpsys package com.android.settings | grep -A12 'overlay paths'"

# enrollment flow
adb shell "am start -a android.settings.FACE_ENROLL"
adb shell "am force-stop com.android.settings"

# diagnostics
adb shell "dumpsys face | head -8"
adb shell "dumpsys media.camera | grep -iE 'faceunlock|settings|EVICT'"
adb shell "dumpsys activity services com.android.faceunlock | head -50"
adb shell "logcat -d | grep -E 'SenseProvider|SenseService|FacePP|mgulk|saveFeature' | grep -v 'handle msg'"

# resource check (classes.dex built locally, see /tmp/restest)
adb shell "CLASSPATH=/data/local/tmp/classes.dex app_process /system/bin test.Test"

# soft reboot (keeps KSU mounts)
adb shell "ksud soft-reboot"
```

## 7. Fallbacks

- M2 self-disables at `system_server.start_count >= 3`.
- Safe Mode: Vol Down ×3 at boot.
- Worst case: wipe `/data/adb/ksud` + `/metadata/ksu/modules.rc` in recovery.
- Original `services.jar` backup: `~/Projects/facework-baseimage/`.
