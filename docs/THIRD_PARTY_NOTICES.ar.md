# إشعارات الطرف الثالث

**English:** [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)

يعتمد هذا المشروع على أعمال لمؤلفين آخرين. تُستخدم المكونات التالية:

## ParanoidSense / Face Unlock

- ParanoidSense، الذي طوّره في الأصل فريق Paranoid Android (AOSPA).
  تُشتق سورسات Sense framework provider وتطبيق
  `com.android.faceunlock` وSettings overlay منه.
- التكييفات للأجهزة غير الموقعة بمنصة Android تتبع العمل المنشور في
  `CharlesGool/paranoidsense-gsi-port` و
  `CharlesGool/tb321fu-faceunlock-patch`.
- سكريبتات الموديول وحماية bootloop تتبع التصميم المنشور في نفس
  الريبوين.

## محرك وجوه Megvii

- مكتبات كشف ومطابقة الوجوه (`libmegface.so` و
  `libMegviiUnlock.so` و `libMegviiUnlock-jni-1.2.so` و
  `libFaceDetectCA.so`) و`vendorImplPrebuilt.jar` وملفات نماذج الوجوه
  هي مكونات Megvii (Face++) مملوكة، تُعاد توزيعها دون تعديل من مشاريع
  ParanoidSense upstream
  (`PixelOS-AOSP/packages_apps_ParanoidSense`، الـ commit المثبت
  `a500478bbb0e2933276d57796d9b410f0f8e90f8`). وهي مخصصة لمعمارية
  arm64 فقط.
- أصول صفحة تعليم Face Unlock في Settings (`face_education_lottie.json`
  و`face_settings.mp4`) مصدرها نفس الـ upstream.

## AOSP

- تعديلات `services.jar` و`framework.jar` تستهدف إطار عمل خدمة القياس
  الحيوي في AOSP (`com.android.server.biometrics`).

## التراخيص

- الكود المؤلف لهذا الريبو: Apache License 2.0.
- تعديلات السورس المضمّنة (vendored): Apache License 2.0 كما نُشرت
  upstream.
- مكتبات ونماذج Megvii: مملوكة؛ شروط إعادة توزيعها هي شروط مشاريع
  الـ upstream التي حُصلت منها. تحقق من الشروط المطبقة قبل إعادة
  توزيع أي موديول مبني.

فتح الوجه الناتج عن هذا المشروع قياس حيوي **WEAK (Class 2)** ويجب
ألا يُستخدم لحماية المدفوعات أو التطبيقات البنكية.
