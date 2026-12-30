# المعمارية — Face Unlock for gta4l

**English:** [ARCHITECTURE.md](ARCHITECTURE.md)

توصف هذه الوثيقة بنية موديول KernelSU الموحّد وكيفية تفاعل مكوّناته
وقت التثبيت ووقت الإقلاع.

## المكونات

يحتوي الموديول `faceunlock_gta4l` (الملف `faceunlock-gta4l.zip`) على
الأجزاء التالية:

| المكوّن | الموقع داخل الموديول | الوظيفة |
| --- | --- | --- |
| تطبيق FaceUnlock المميز | `system/priv-app/FaceUnlock/FaceUnlock.apk` | `com.android.faceunlock`: التقاط الكاميرا، محرك وجوه Megvii، واجهات التسجيل والمصادقة |
| Settings overlay | `product/overlay/FaceUnlockSettingsOverlay.apk` | RRO يوجّه `config_face_enroll` إلى `EnrollActivity` الخاص |
| ملفات XML للصلاحيات | `system/etc/permissions/` | صلاحيات priv-app وإعلانات features وقائمة hidden API البيضاء |
| خاصية النظام | `system.prop` | `ro.face.sense_service=true`، يقرأها الـ framework المعدّل |
| الـ patcher على الجهاز | `patch/patcher.dex` | أداة إعادة كتابة مبنية على dexlib2 تنتج `services.jar` معدّلاً |
| كلاسات Sense | `patch/sense-classes.dex` | كلاسات `com.android.server.biometrics.sensors.face.sense` التي تُلحق بـ `services.jar` كـ `classesN.dex` جديد |
| سكريبتات الإقلاع | `post-fs-data.sh` و`post-mount.sh` و`service.sh` و`common.sh` و`customize.sh` | منطق التثبيت والـ patching والـ mounting والحماية |

## التصميم أثناء التشغيل

### لماذا يتم الـ patching على الجهاز

خط البناء لا يوزّع `services.jar` معدّلاً مسبقاً. قد يعمل كل جهاز على
نسخة مختلفة من `services.jar`، وتحديثات OTA الروم تستبدله. لذلك
يشحن الموديول الـ patcher وكلاسات Sense، وينفّذ إعادة كتابة
`services.jar` محلياً على الجهاز. ملف `/system/framework/services.jar`
الأصلي لا يُعدّل أبداً.

### تسلسل الإقلاع

1. **`customize.sh` (وقت التثبيت)**
   - يعطّل الموديولات القديمة المنقسمة (`faceunlock_app` و
     `faceunlock_services`) إذا كانت موجودة.
   - ينسخ التطبيق والـ overlay وملفات الصلاحيات وdex الـ patcher
     والسكريبتات إلى مجلد الموديول بالأذونات الصحيحة.

2. **`post-fs-data.sh` (كل إقلاع، قبل تركيب overlays الموديول)**
   - يقرأ `services.jar` الأصلي بينما هو ما زال ملف الروم النظيف.
   - يحسب SHA-256 ويتحقق من حالة الـ patch في `state/patch.env`.
   - مسارات سريعة: يخرج مبكراً إذا كان الملف هو النسخة المعدّلة، أو
     إذا كانت النسخة المخزنة لنفس الـ hash سليمة.
   - وإلا يشغّل `dalvikvm` مع `patcher.dex` لإعادة كتابة
     `services.jar`. عند النجاح يُخزّن الناتج تحت
     `cache/<stock-sha>/services.jar`؛ عند الفشل يبقى الملف الأصلي
     ويعرض الموديول الخطأ في `module.prop`.

3. **`post-mount.sh` (كل إقلاع، بعد overlays الـ metamodule)**
   - إذا نجح الـ patching، يعمل bind-mount للنسخة المخزنة فوق
     `/system/framework/services.jar`، فيصبح فوق أي overlay من
     metamodule قبل بدء zygote.
   - إذا فشل الـ patching أو كان غير نشط، يبقى الملف الأصلي في مكانه.

4. **`service.sh` (أواخر الإقلاع)**
   - حارس bootloop: إذا أعاد `system_server` التشغيل ثلاث مرات قبل
     `sys.boot_completed`، يعطّل الموديول نفسه ويعيد التشغيل.
   - يمنح صلاحية `CAMERA` لـ `com.android.faceunlock` بعد جاهزية
     package manager.
   - يضمن وجود ملفات KernelSU غير الجذرية مع `umount_modules=false`
     لـ `com.android.settings` و`com.android.faceunlock`، حتى تبقى
     mounts الموديول مرئية لهما.
   - يحدّث وصف الموديول في `module.prop` بحالة الـ patch الحالية.

### ما الذي يغيّره الـ patcher

يعيد `ServicesPatcher` كتابة مدخل الـ dex الذي يحتوي
`FaceService$FaceServiceWrapper` داخل `services.jar`:

- `AuthService.registerFaceSensors` — يسجّل Sense face provider.
- `FaceServiceWrapper.getProviders` و`registerAuthenticators` —
  يعرض Sense provider لإطار العمل الحيوي.
- `Utils.hasInternalPermission` وفحوصات `_enforcePermission` —
  يسمح لـ Sense provider باستخدام `USE_BIOMETRIC_INTERNAL` دون
  توقيع المنصة.
- فحوصات `USE_BIOMETRIC_INTERNAL` المباشرة في كلاسات framework
  محددة.

يُلحق `sense-classes.dex` كمدخل `classesN.dex` التالي. يحافظ الـ jar
الناتج على جميع المداخل الأخرى ويستخدم مداخل dex بصيغة STORED محاذاة
على 4 بايت.

### التحقق وسلوك الأمان عند الفشل

يرفض الـ patcher إنتاج أي ناتج ما لم تتطابق جميع الـ hooks المطلوبة:
إذا غاب أي class أو توقيع method مستهدف (مثلاً بعد تحديث روم غير
متوافق)، يرمي استثناء ويبقى `services.jar` الأصلي دون تعديل. يتحقق
خط البناء إضافياً بتشغيل الـ patcher على `services.jar` صورة النظام
المثبتة ويفحص الناتج بـ `check_dex.py` قبل تجهيز الموديول.

## متطلبات KernelSU

- KernelSU Next مع مساحة `ksud`.
- metamodule يوفر mounts لملفات النظام (`meta-overlayfs` أو ما
  يعادلها)؛ الموديول الموحّد يعتمد على module mounts لتطبيق priv-app
  والـ overlay في `/product`.
- يجب ألا تزيل ميزة `kernel_umount` mounts الموديول من
  `com.android.settings` أو `com.android.faceunlock`؛ يفرض
  `service.sh` ملفات `umount_modules=false` غير جذرية لكلا الحزمتين.

## خصائص الأمان

- لا يتم تعديل أي partition أبداً؛ جميع التغييرات mounts أثناء
  التشغيل تحت `/data/adb/modules`.
- يبقى `services.jar` الأصلي سليماً على القرص في جميع الأوقات.
- الـ patching idempotent: يتم اكتشاف jar يحتوي `SenseHooks` مسبقاً
  وتخطّيه.
- جميع المخرجات قابلة للتكرار: commits السورس وإصدارات الأدوات
  وبصمات صورة النظام مثبتة (راجع `VERSIONS.md`).
- الناتج قياس حيوي **WEAK (Class 2)** ويجب ألا يُستخدم للمدفوعات أو
  التطبيقات البنكية.
