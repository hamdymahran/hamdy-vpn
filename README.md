# HAMDY MAHRAN VPN — دليل التشغيل

تطبيق VPN مجاني باسم **HAMDY MAHRAN**. التطبيق نفسه (APK واحد) يشتغل على **جوال أندرويد** وعلى **Android TV**، والتلفزيون يسجّل دخوله برمز QR من الجوال.

```
hamdy-vpn/
├── server/            ← السيرفر: WireGuard + API (Python)
├── app/               ← تطبيق Flutter (جوال + تلفزيون)
├── .github/workflows/ ← بناء APK تلقائياً على GitHub
├── website/vpn.html   ← صفحة التحميل لموقعك
└── signing/           ← مفتاح توقيع التطبيق (لا ترفعه على GitHub)
```

---

## الخطوة 1: السيرفر الرئيسي

1. استأجر VPS بنظام **Ubuntu 22.04 أو 24.04** (ذاكرة 1GB تكفي في البداية).
2. انسخ مجلد `server` للسيرفر، من PowerShell في ويندوز:
   ```powershell
   scp -r .\server root@SERVER_IP:/root/
   ```
3. ادخل السيرفر ونفّذ:
   ```bash
   ssh root@SERVER_IP
   cd /root/server
   sudo bash install.sh main "السعودية" SA
   ```
   - غيّر `"السعودية" SA` لاسم ودولة السيرفر الفعلي.
   - **يُفضّل** أن يكون عندك دومين (مثل `api.yourdomain.com`) موجّه لـ IP السيرفر، وتضيفه في آخر الأمر:
     `sudo bash install.sh main "السعودية" SA api.yourdomain.com`
     فيشتغل HTTPS تلقائياً وتصير كلمات المرور مشفرة. بدون دومين يشتغل على `http://IP:8000`.
4. في آخر التثبيت يطبع لك **رابط الـ API**، احفظه.

## الخطوة 2: إضافة سيرفر مصر (أو أي دولة)

1. استأجر VPS **موقعه الفعلي في مصر** (لازم يكون السيرفر نفسه في مصر حتى يظهر IP مصري).
2. انسخ مجلد `server` له بنفس الطريقة، ثم نفّذ:
   ```bash
   sudo bash install.sh node IP_السيرفر_الرئيسي
   ```
3. في النهاية يطبع لك أمراً جاهزاً. انسخه ونفّذه **على السيرفر الرئيسي**:
   ```bash
   hmvpn add-server --name "مصر" --country EG --url http://EGYPT_IP:8443 --secret XXXXX
   ```
4. يظهر «مصر 🇪🇬» مباشرة في قائمة الدول داخل التطبيق.

كرّر نفس الخطوات لأي دولة ثانية.

### أوامر الإدارة (على السيرفر الرئيسي)
| الأمر | الوظيفة |
|---|---|
| `hmvpn list-servers` | عرض السيرفرات |
| `hmvpn disable-server 2` | إيقاف سيرفر مؤقتاً |
| `hmvpn list-users` | عرض المستخدمين |
| `hmvpn disable-user ahmed` | إيقاف مستخدم |
| `hmvpn add-user ahmed 123456` | إضافة مستخدم يدوياً |

لو تبي **تقفل التسجيل** (فقط أنت تضيف المستخدمين): عدّل `ALLOW_REGISTER=0` في `/opt/hmvpn/env` ثم نفّذ `systemctl restart hmvpn-api`.

---

## الخطوة 3: بناء التطبيق (APK) على GitHub بدون تثبيت أي شيء

1. أنشئ مستودعاً جديداً على GitHub باسم **`hamdy-vpn`** تحت حسابك `hamdymahran`، **عاماً (Public)** حتى يشتغل رابط التحميل.
2. ارفع كل الملفات **ما عدا مجلد `signing`**.
3. في المستودع: **Settings → Secrets and variables → Actions**:
   - تبويب **Variables** → New variable:
     الاسم `API_BASE`، والقيمة رابط الـ API من الخطوة 1 (مثال: `https://api.yourdomain.com` أو `http://1.2.3.4:8000`).
   - تبويب **Secrets** → New secret:
     الاسم `SIGNING_KEYSTORE`، والقيمة **محتوى** الملف `signing/SIGNING_KEYSTORE_base64.txt`.
     (هذا يخلي كل التحديثات بنفس التوقيع، فتنزل فوق النسخة القديمة بدون حذف.)
4. لإصدار نسخة، من PowerShell داخل مجلد المشروع:
   ```powershell
   git tag v1.0.0
   git push origin v1.0.0
   ```
   بعد حوالي 10 دقائق يظهر الملف `hamdy-vpn.apk` في **Releases**.
   (وتقدر تبني بدون إصدار من تبويب **Actions → Build APK → Run workflow**.)

> ⚠️ احتفظ بمجلد `signing` في مكان آمن. لو ضاع المفتاح، المستخدمون يضطرون يحذفون التطبيق ويثبتونه من جديد.

## الخطوة 4: صفحة التحميل في موقعك

انسخ `website/vpn.html` إلى مستودع موقعك `hamdymahran.github.io` وارفعه. تصير الصفحة على:
**https://hamdymahran.github.io/vpn**

زر التحميل فيها يجيب دائماً آخر إصدار من GitHub Releases تلقائياً.

---

## ملاحظات مهمة

- **الآيفون:** ما يقبل التثبيت من المواقع، يحتاج App Store وحساب Apple Developer. هذا المشروع لأندرويد والتلفزيون فقط.
- **التكلفة:** كل سيرفر عليه إيجار شهري، وكل المستخدمين يستهلكون من باقة السيرفر. راقب الاستهلاك قبل ما تنشر التطبيق للعامة.
- **النظام:** تقديم خدمة VPN للعامة في السعودية قد يحتاج ترخيصاً من هيئة الاتصالات والفضاء والتقنية (CST). تأكد قبل النشر العام.
- **تغيير الاسم أو الشعار:** الاسم في `app/lib/api.dart` (`appName`) وفي `android_overlay/.../AndroidManifest.xml` (`android:label`). الأيقونات موجودة في `android_overlay/app/src/main/res/`.
