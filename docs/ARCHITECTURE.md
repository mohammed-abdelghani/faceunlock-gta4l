# Architecture — Face Unlock for gta4l

**العربية:** [ARCHITECTURE.ar.md](ARCHITECTURE.ar.md)

This document describes how the unified KernelSU module is structured and
how its components interact at install time and at boot time.

## Components

The module `faceunlock_gta4l` (artifact `faceunlock-gta4l.zip`) contains the
following parts:

| Component | Location in module | Purpose |
| --- | --- | --- |
| FaceUnlock priv-app | `system/priv-app/FaceUnlock/FaceUnlock.apk` | `com.android.faceunlock`: camera capture, Megvii face engine, enrollment and authentication UI |
| Settings overlay | `product/overlay/FaceUnlockSettingsOverlay.apk` | RRO that points `config_face_enroll` to the vendor `EnrollActivity` |
| Permission XMLs | `system/etc/permissions/` | Priv-app permissions, feature declarations, hidden API whitelist |
| System property | `system.prop` | `ro.face.sense_service=true`, consumed by the patched framework |
| On-device patcher | `patch/patcher.dex` | dexlib2-based rewriter that produces a patched `services.jar` |
| Sense classes | `patch/sense-classes.dex` | `com.android.server.biometrics.sensors.face.sense` classes appended into `services.jar` as a new `classesN.dex` |
| Boot scripts | `post-fs-data.sh`, `post-mount.sh`, `service.sh`, `common.sh`, `customize.sh` | Install, patching, mounting, and protection logic |

## Runtime design

### Why patching happens on the device

The build pipeline does not ship a pre-patched `services.jar`. Each device
may run a different `services.jar` revision, and ROM/OTA updates replace it.
The module therefore ships the patcher and the Sense classes, and performs
the `services.jar` rewrite locally on the device. The stock
`/system/framework/services.jar` is never modified.

### Boot sequence

1. **`customize.sh` (install time)**
   - Disables legacy split modules (`faceunlock_app`, `faceunlock_services`)
     if present.
   - Copies app, overlay, permission files, patcher dex, and scripts into
     the module directory with correct permissions.

2. **`post-fs-data.sh` (every boot, before module overlays mount)**
   - Reads the stock `services.jar` while it is still the clean ROM file.
   - Computes its SHA-256 and checks the patch state in
     `state/patch.env`.
   - Fast paths: exits early if the jar is already the patched one, or if
     the cached patched jar for the same stock hash is intact.
   - Otherwise runs `dalvikvm` with `patcher.dex` to rewrite
     `services.jar`. On success the result is stored under
     `cache/<stock-sha>/services.jar`; on failure the stock jar is kept
     and the module reports the error in `module.prop`.

3. **`post-mount.sh` (every boot, after metamodule overlays)**
   - If patching succeeded, bind-mounts the cached patched jar over
     `/system/framework/services.jar`, placing it above any metamodule
     overlay before zygote starts.
   - If patching failed or is inactive, the stock jar remains in place.

4. **`service.sh` (late boot)**
   - Bootloop guard: if `system_server` restarts three times before
     `sys.boot_completed`, the module disables itself and reboots.
   - Grants `CAMERA` to `com.android.faceunlock` once the package manager
     is ready.
   - Ensures non-root KernelSU profiles with `umount_modules=false` exist
     for `com.android.settings` and `com.android.faceunlock`, so module
     mounts remain visible to them.
   - Updates the module description in `module.prop` with live patch status.

### What the patcher changes

`ServicesPatcher` rewrites the dex entry containing
`FaceService$FaceServiceWrapper` inside `services.jar`:

- `AuthService.registerFaceSensors` — registers the Sense face provider.
- `FaceServiceWrapper.getProviders` / `registerAuthenticators` — exposes
  the Sense provider to the biometric framework.
- `Utils.hasInternalPermission` and `_enforcePermission` checks — allows
  the Sense provider to use `USE_BIOMETRIC_INTERNAL` without platform
  signature.
- `USE_BIOMETRIC_INTERNAL` direct checks in selected framework classes.

`sense-classes.dex` is appended as the next `classesN.dex` entry. The
output jar preserves all other entries and uses 4-byte aligned STORED dex
entries.

### Verification and fail-safe behavior

The patcher refuses to produce output unless every required hook matched:
if any target class or method signature is absent (for example after an
incompatible ROM update), it throws and the stock `services.jar` is left
untouched. The build pipeline additionally runs the patcher against the
pinned base image `services.jar` and validates the result with
`check_dex.py` before packaging the module.

## KernelSU requirements

- KernelSU Next with `ksud` userspace.
- A metamodule providing system file mounts (`meta-overlayfs` or
  equivalent); the unified module relies on module mounts for the priv-app
  and the `/product` overlay.
- `kernel_umount` must not strip module mounts from `com.android.settings`
  or `com.android.faceunlock`; `service.sh` enforces
  `umount_modules=false` non-root profiles for both packages.

## Security properties

- No partition is ever modified; all changes are runtime mounts under
  `/data/adb/modules`.
- The stock `services.jar` remains intact on disk at all times.
- Patching is idempotent: a jar already containing `SenseHooks` is
  detected and skipped.
- All artifacts are reproducible: source commits, tool versions, and base
  image checksums are pinned (see `VERSIONS.md`).
- The result is a WEAK (Class 2) biometric and must not be used for
  payments or banking.
