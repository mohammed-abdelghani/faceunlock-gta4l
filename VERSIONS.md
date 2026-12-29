# Pinned versions

All inputs and tools are pinned so builds are reproducible.

## Source repositories

| Repository | Commit / tag | Used for |
| --- | --- | --- |
| `CharlesGool/tb321fu-faceunlock-patch` | `49bda5d64bf9e5b90dce927a98f29815a742762b` (`tangorpro_cp3a.260905.009`) | Sense framework sources (`src/services/java`), `apply_hooks.py`, `check_dex.py`, `build_dex.sh`, app sources (`src/app`), overlay sources (`src/overlay`), permission XMLs (`src/app-files`) |
| `CharlesGool/paranoidsense-gsi-port` | `e5d3f3118306ee0daf303989d8f3a2ec8e541a77` | Module script design, bootloop protection pattern, services.jar assembly logic |
| `PixelOS-AOSP/packages_apps_ParanoidSense` | `a500478bbb0e2933276d57796d9b410f0f8e90f8` | Fetched at build time by `scripts/fetch_upstream.sh`: Megvii arm64 libraries, `vendorImplPrebuilt.jar`, face model, Settings education assets |

## Build tools (installed by `scripts/setup_tools.sh`)

| Tool | Version | Source |
| --- | --- | --- |
| JDK | 17 (Temurin, via `actions/setup-java`) | GitHub Actions |
| dex2jar | 2.4.38 (`dex-tools-2.4.38.zip`) | `github.com/ThexXTURBOXx/dex2jar` release `2.4.38`, sha256 `5d88e269bd120852fec68de268f6900f5466601e06ca8c16611f4377c6254e5c` |
| R8 / D8 | 8.5.35 (`r8-8.5.35.jar`) | `dl.google.com/android/maven2/com/android/tools/r8/8.5.35/` |
| Apktool | 2.12.1 (`apktool_2.12.1.jar`) | `github.com/iBotPeaches/Apktool` release `v2.12.1`, sha256 `66cf4524a4a45a7f56567d08b2c9b6ec237bcdd78cee69fd4a59c8a0243aeafa` |
| Android build-tools | 35 (`build-tools_r35_linux.zip`) | `dl.google.com/android/repository/` |
| Kotlin compiler | 2.0.21 (`kotlin-compiler-2.0.21.zip`) | `github.com/JetBrains/kotlin` release `v2.0.21` |
| e2fsprogs | distribution package (debugfs) | Ubuntu 24.04 runner |

## Base image inputs

Stored as Release asset `baseimage-system.tar.gz` on tag `baseimage-v1`.
Checksums: `inputs/SHA256SUMS.baseimage`.

## Signing

`FaceUnlock.apk` and `FaceUnlockSettingsOverlay.apk` are signed with a
PKCS12 keystore (alias `faceunlock`) supplied through the
`FACEUNLOCK_KEYSTORE_BASE64` repository secret. The keystore is not stored
in this repository.
