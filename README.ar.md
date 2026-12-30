# Face Unlock for gta4l

[![Build](https://github.com/mohammed-abdelghani/faceunlock-gta4l/actions/workflows/unified.yml/badge.svg)](https://github.com/mohammed-abdelghani/faceunlock-gta4l/actions/workflows/unified.yml)
[![License](https://img.shields.io/badge/license-Apache--2.0-blue.svg)](LICENSE)

**English:** [README.md](README.md)

فتحة وجه برمجية لجهاز Samsung Galaxy Tab A 8.0 (SM-T505، `gta4l`)
الذي يعمل بنسخة LineageOS مخصصة مبنية على Android 17، معتمدة على
KernelSU Next.

يعتمد التنفيذ على **ParanoidSense**: مستشعر وجه برمجي داخل
`system_server` يلتقط الإطارات من الكاميرا الأمامية ويشغّل محرك وجوه
Megvii. لا يتطلب وجود `biometrics.face` HAL hardware ويسجّل كقياس
حيوي **WEAK (Class 2)**.

---

## المميزات

- حزمة ParanoidSense الكاملة في **موديول KernelSU موحّد** واحد
  (`faceunlock-gta4l.zip`، المعرف `faceunlock_gta4l`).
- **patching آمن عبر تحديثات OTA لـ `services.jar`**: يكتشف الموديول
  تحديثات الروم عن طريق الهاش ويعيد patch الملف الجديد تلقائياً على
  الجهاز.
- **تصميم آمن عند الفشل**: إذا تغيّر الروم بطريقة غير متوافقة، يبقى
  `services.jar` الأصلي دون تعديل — لا يوجد bootloop.
- **حماية من bootloop**: يعطّل الموديول نفسه إذا أعاد `system_server`
  التشغيل عدة مرات قبل اكتمال الإقلاع.
- لا يوجد أي تعديل على الـ partitions؛ جميع التغييرات runtime mounts
  تحت `/data/adb/modules`.

## الجهاز المستهدف والمتحقق منه

| الخاصية | القيمة |
| --- | --- |
| الجهاز | Samsung SM-T505 (`gta4lxx` / `gta4l`) |
| `ro.build.fingerprint` | `samsung/gta4leea/gta4l:12/SP1A.210812.016/T505XXS8CXG1:user/release-keys` |
| `ro.build.display.id` | `CP2A.260605.016` |
| Android | 17 (SDK 37)، معمارية arm64-v8a |
| الروت | KernelSU Next (مساحة `ksud`) + metamodule لعمل mounts النظام |

> **الحالة:** تم التحقق من العمل على `CP2A.260605.016` — تم تسجيل وجه
> ونجحت عملية الفتح على الجهاز.

## محتويات الريبو

| المسار | الوصف |
| --- | --- |
| `src/app` | سورس تطبيق FaceUnlock (`com.android.faceunlock`) |
| `src/services` | كلاسات Sense provider ومنطق patching لـ `services.jar` |
| `src/overlay` | سورس الـ Settings RRO overlay |
| `src/app-files` | ملفات XML للصلاحيات وامتيازات priv-app |
| `module/unified` | سكريبتات وخصائص موديول KernelSU |
| `scripts` | سكريبتات البناء والتجهيز والتحقق |
| `inputs` | بصمات SHA-256 للمدخلات المثبتة لصورة النظام |
| `docs` | وثائق المعمارية وإشعارات الطرف الثالث |

راجع [docs/ARCHITECTURE.ar.md](docs/ARCHITECTURE.ar.md) للتفاصيل حول
تصميم الموديول وسلوك وقت الإقلاع.

## البناء

جميع عمليات الترجمة تتم على **GitHub Actions** — لا حاجة لأي أدوات بناء
على الجهاز المحلي.

1. ارفع تعديلاتك إلى `main`.
2. افتح **Actions ← Unified OTA-safe module ← Run workflow**
   (`workflow_dispatch`). البناء يدوي فقط؛ الـ push لا يشغّل أي build
   تلقائياً.
3. حمّل الـ artifact `faceunlock-gta4l` (ملف `faceunlock-gta4l.zip`)
   من صفحة نتيجة الـ workflow.

مدخلات صورة النظام (`framework.jar` و`services.jar` و
`framework-res.apk` و`com.android.art.capex`) موزعة كـ Release asset
(`baseimage-v1`). بصمات SHA-256 مسجلة في `inputs/SHA256SUMS.baseimage`.

يحتوي ملف الموديول على:

| المكوّن | الوظيفة |
| --- | --- |
| `FaceUnlock.apk` | التطبيق المميز: الكاميرا، محرك Megvii، واجهة التسجيل |
| `FaceUnlockSettingsOverlay.apk` | RRO يوجّه Settings إلى نشاط التسجيل الخاص |
| `sense-classes.dex` | كلاسات Sense provider التي تُحقن في `services.jar` |
| `patcher.dex` | أداة إعادة كتابة `services.jar` على الجهاز (dexlib2) |
| ملفات الصلاحيات + `system.prop` | صلاحيات priv-app و`ro.face.sense_service=true` |

أي فشل في التحقق من dex أو self-check الخاص بـ `ServicesPatcher` أو
توقيع APK أو فحوصات zipalign يوقف البناء — ولا يتم إنتاج ملف الموديول.

## التثبيت

1. ثبّت `faceunlock-gta4l.zip` من خلال مدير KernelSU.
2. أعد تشغيل الجهاز.

بعد الإقلاع، تحقق:

```sh
adb shell getprop ro.face.sense_service      # المتوقع: true
adb shell dumpsys face                       # يجب أن يظهر SenseProvider sensor
adb shell cmd overlay list | grep -i face    # FaceUnlockSettingsOverlay مفعّل
```

ثم سجّل وجهك من **Settings ← Security ← Face Unlock**، أغلق الشاشة،
وافتحها بالوجه عشر مرات متتالية على الأقل — بما في ذلك مرة بعد بقاء
الجهاز في وضع السكون لبضع دقائق.

## تحديثات OTA

الموديول يستمر في العمل عبر تحديثات OTA على نفس الجهاز:

- `post-fs-data.sh` يحسب hash ملف `services.jar` الأصلي في كل إقلاع.
- إذا تغيّر الـ hash (بعد OTA)، يعيد الـ patcher على الجهاز patch
  الملف الجديد ويخزّن الناتج في الكاش.
- `post-mount.sh` يعمل bind-mount للنسخة المعدّلة فوق أي overlay من
  metamodule قبل بدء zygote.

إذا غيّر تحديث مستقبلي اسم class أو توقيع method مطلوب، يتوقف الـ
patching بأمان ويبقى `services.jar` الأصلي في مكانه — الجهاز يقلع
بشكل طبيعي، لكن ميزة فتح الوجه غير متاحة حتى يتم تحديث الـ patcher.

## الاسترداد عند الفشل

يتضمن الموديول طبقتي حماية مستقلتين: إيقاف آمن (يبقي `services.jar`
الأصلي دون تعديل عند عدم تطابق الـ hooks) وحارس runtime يعطّل الموديول
بعد ثلاث إعادات تشغيل لـ `system_server` قبل `sys.boot_completed`.

إذا استمر فشل الإقلاع:

1. **KernelSU Safe Mode** — بعد أول ظهور لرسوم الإقلاع، اضغط زر خفض
   الصوت أكثر من ثلاث مرات (ضغط-رفع، وليس ضغطة مطوّلة). تُعطّل جميع
   الموديولات؛ احذف `faceunlock_gta4l` من المدير وأعد التشغيل. تأكد
   أن مستمع Safe Mode يعمل على هذا البناء قبل الاعتماد عليه.
2. **الاسترداد عبر ADB** — إذا استجاب `adb` أثناء الإقلاع الفاشل:
   ```sh
   adb shell
   touch /data/adb/modules/faceunlock_gta4l/disable
   adb reboot
   ```
3. **الاسترداد / ksud** — اقلع إلى recovery مخصص، وصّل `data`، ثم نفّذ
   `/data/adb/ksud module disable faceunlock_gta4l` وأعد التشغيل.
   حذف `/data/adb/ksud` يمنع تحميل أي موديولات نهائياً.
4. **الملاذ الأخير** — أعد تفليش صورة الروم. الموديول يستخدم runtime
   mounts فقط ولا يعدّل أي partition، لذا التفليش يعيد الحالة الأصلية.

## القيود

- **قياس حيوي WEAK (Class 2).** يجب ألا يُستخدم لتفويض المدفوعات أو
  التطبيقات البنكية.
- الكاميرا الأمامية فقط — لا يوجد مستشعر IR أو عمق.
- جودة التعرف تعتمد على الإضاءة؛ الأداء في الإضاءة المنخفضة محدود
  مقارنة بالمستشعرات المخصصة.
- قوالب الوجه مخزنة في البيانات الخاصة بالتطبيق؛ مسح بيانات التطبيق
  يحذف جميع الوجوه المسجلة.
- مصمم ومتحقق منه للبناء المستهدف أعلاه؛ الأجهزة أو نسخ الروم الأخرى
  غير مدعومة.

## الرخصة وإشعارات الطرف الثالث

سكريبتات الموديول وتعديلات السورس مرخّصة تحت
[Apache-2.0](LICENSE). مكتبات محرك وجوه Megvii وملفات النماذج
مملوكة وتُعاد توزيعها كما يوفرها مشاريع ParanoidSense upstream —
راجع [docs/THIRD_PARTY_NOTICES.ar.md](docs/THIRD_PARTY_NOTICES.ar.md)
قبل إعادة توزيع أي موديول مبني.
