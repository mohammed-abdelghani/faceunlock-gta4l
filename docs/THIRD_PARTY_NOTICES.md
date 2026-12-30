# Third-party notices

**العربية:** [THIRD_PARTY_NOTICES.ar.md](THIRD_PARTY_NOTICES.ar.md)

This project builds on work by other authors. The following components are
used:

## ParanoidSense / Face Unlock

- ParanoidSense, originally developed by the Paranoid Android (AOSPA)
  team. The Sense framework provider sources, the `com.android.faceunlock`
  application sources and the Settings overlay derive from it.
- Adaptations for non platform-signed devices follow the work published in
  `CharlesGool/paranoidsense-gsi-port` and
  `CharlesGool/tb321fu-faceunlock-patch`.
- Module scripts and bootloop protection follow the design published in
  the same repositories.

## Megvii face engine

- The face detection and matching libraries (`libmegface.so`,
  `libMegviiUnlock.so`, `libMegviiUnlock-jni-1.2.so`, `libFaceDetectCA.so`),
  `vendorImplPrebuilt.jar` and the face model files are proprietary Megvii
  (Face++) components, redistributed unmodified from the ParanoidSense
  upstream projects (`PixelOS-AOSP/packages_apps_ParanoidSense`, pinned
  commit `a500478bbb0e2933276d57796d9b410f0f8e90f8`). They are arm64 only.
- The Settings education page assets (`face_education_lottie.json`,
  `face_settings.mp4`) originate from the same upstream.

## AOSP

- `services.jar` and `framework.jar` modifications target the AOSP
  biometric service framework (`com.android.server.biometrics`).

## Licenses

- Code authored for this repository: Apache License 2.0.
- Vendored source adaptations: Apache License 2.0 as published upstream.
- Megvii libraries and model files: proprietary; their redistribution
  terms are those of the upstream projects they were obtained from.
  Confirm the applicable terms before redistributing any built module.

Face unlock produced by this project is a WEAK (Class 2) biometric and
MUST NOT be used to protect payments or banking applications.
