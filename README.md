# ParsDiag — برنامهٔ فارسی تشخیص خودرو (OBD-II)

**ParsDiag** یک مجموعهٔ شخصی، کاملاً فارسی و راست‌به‌چپ برای تشخیص خودرو از طریق دانگل‌های استاندارد **ELM327** است؛ برای **Android**، **iOS**، **macOS** و **Windows**. همهٔ متن‌ها فارسی، اعداد با ارقام فارسی، فونت وزیرمتن و پالت سرمه‌ای `#0B3B60` / فیروزه‌ای `#0EA5C6` هستند. هیچ داده‌ای به اینترنت ارسال نمی‌شود؛ ارتباط شبکه‌ای فقط برای دانگل WiFi محلی است.

## صفحهٔ معرفی و وب‌اپ

- 🌐 **صفحهٔ اصلی (لندینگ):** <https://hamedhosseini1.github.io/ParsDiag/>
- ▶️ **وب‌اپ ParsDiag (بدون نصب):** <https://hamedhosseini1.github.io/ParsDiag/app/>

وب‌اپ همان رابط فارسی را در مرورگر اجرا می‌کند: **حالت نمایشی کامل** (داشبورد زنده، کدهای خطا با توضیح فارسی، Freeze Frame، آمادگی مانیتورها، لاگ تشخیصی و تنظیمات) بدون نیاز به دانگل، و در **Chrome/Edge دسکتاپ** امکان اتصال با **Web Bluetooth** (دانگل BLE) و **Web Serial** (پورت USB/سریال) را دارد. اتصال مستقیم TCP به دانگل WiFi در مرورگر ممکن نیست؛ برای WiFi از نسخه‌های نصب‌شده استفاده کنید. تنظیمات در همان مرورگر ذخیره می‌شود و هیچ داده‌ای به اینترنت فرستاده نمی‌شود. سورس صفحه و وب‌اپ در پوشهٔ [`docs/`](docs/) است و با GitHub Pages منتشر می‌شود.

## دانلود و نصب

همهٔ فایل‌های نصب در بخش **Releases** قرار دارند:

**<https://github.com/hamedhosseini1/ParsDiag/releases/latest>**

| پلتفرم | فایل | دانلود مستقیم | نصب |
|---|---|---|---|
| Android (۶٫۰+) | `ParsDiag-debug.apk` | [دانلود APK](https://github.com/hamedhosseini1/ParsDiag/releases/latest/download/ParsDiag-debug.apk) | APK را باز کنید و اجازهٔ نصب از منبع ناشناخته را بدهید؛ نیازمند اندروید ۶٫۰+ |
| iPhone (iOS 16+) | `ParsDiag-ios-1.0.0-unsigned.ipa` | [دانلود IPA](https://github.com/hamedhosseini1/ParsDiag/releases/latest/download/ParsDiag-ios-1.0.0-unsigned.ipa) | **بدون امضا**؛ با Apple ID خودتان (Sideloadly / AltStore / Xcode) امضا و نصب کنید |
| macOS (۱۳+) | `ParsDiag-mac-1.0.0.dmg` | [دانلود DMG](https://github.com/hamedhosseini1/ParsDiag/releases/latest/download/ParsDiag-mac-1.0.0.dmg) | DMG را باز کنید و `ParsDiag` را به Applications بکشید؛ در صورت هشدار Gatekeeper راست‌کلیک → Open |
| macOS (جایگزین) | `ParsDiag-mac-1.0.0.zip` | [دانلود ZIP مک](https://github.com/hamedhosseini1/ParsDiag/releases/latest/download/ParsDiag-mac-1.0.0.zip) | از حالت فشرده خارج و برنامه را به Applications منتقل کنید |
| Windows (10/11 x64) | `ParsDiag-win-x64-1.0.0.zip` | [دانلود ZIP ویندوز](https://github.com/hamedhosseini1/ParsDiag/releases/latest/download/ParsDiag-win-x64-1.0.0.zip) | ZIP را کامل Extract کنید و `ParsDiag.exe` را اجرا کنید؛ اگر SmartScreen پیام داد: More info → Run anyway |

> راهنمای کامل نصب، اتصال دانگل و نکات امنیتی هر پلتفرم در فایل [`INSTALL.md`](INSTALL.md) آمده است.
>
> ⚠️ **آیفون:** فایل IPA بدون امضاست و مستقیماً روی iPhone نصب نمی‌شود؛ باید با Apple ID/تیم خودتان امضا شود. بلوتوث کلاسیک SPP در iOS در دسترس برنامه‌های معمولی نیست؛ برای آیفون از دانگل **BLE**، **WiFi** یا **حالت نمایشی** استفاده کنید.

هر چهار نسخه **حالت نمایشی** دارند تا بدون دانگل و خودرو همهٔ امکانات را ببینید: داشبورد زنده، کدهای خطا با توضیح فارسی، Freeze Frame، آمادگی مانیتورها، لاگ تشخیصی و تنظیمات.

## ساختار مخزن

```
ParsDiag/
├─ ParsDiagAndroid/ + library/ + plugin/   # برنامه اندروید V3.0.6 و هستهٔ ELM327/OBD-II
├─ ParsDiagMac/                            # نسخه macOS 1.0.0 (SwiftUI)
├─ ParsDiagWindows/                        # نسخه Windows 1.0.0 (Electron)
├─ ParsDiagIOS/                            # نسخه iOS 1.0.0 (SwiftUI)
├─ README.md / INSTALL.md                 # معرفی و راهنمای دانلود/نصب
├─ docs/                                  # صفحهٔ معرفی + وب‌اپ (GitHub Pages)
├─ LICENSE                                # GPL-3.0-or-later
└─ خروجی‌های آمادهٔ نصب (در Releases و ریشهٔ مخزن):
   ParsDiag-debug.apk
   ParsDiag-ios-1.0.0-unsigned.ipa
   ParsDiag-mac-1.0.0.dmg / ParsDiag-mac-1.0.0.zip
   ParsDiag-win-x64-1.0.0.zip
```

مستندات هر پلتفرم: [Android](README.md) · [iOS](ParsDiagIOS/README.md) · [macOS](ParsDiagMac/README.md) · [Windows](ParsDiagWindows/README.md)

---

## نسخهٔ اندروید (V3.0.6)

برنامهٔ تشخیصی OBD-II فارسی برای اندروید با دانگل‌های استاندارد **ELM327** (بلوتوث کلاسیک/SPP و BLE).

- بستهٔ برنامه `com.parsdiag.obd` است؛ بنابراین می‌تواند کنار نسخه‌های دیگر نصب شود.
- نیازمند اندروید ۶٫۰ (API 23) یا بالاتر.
- پس از نصب، برنامه با راهنمای گام‌به‌گام (اتصال → شناسایی خودکار ECU → داشبورد → کدهای خطا → لاگ تشخیصی → تنظیمات) کار می‌کند.
- برای دانگل `ELM327 v2.1` کلاسیک: دانگل را در تنظیمات بلوتوث گوشی جفت کنید (رمز معمول `1234` یا `0000`) و در برنامه از فهرست دستگاه‌ها انتخاب کنید.
- در صورت نبود دانگل، «حالت نمایشی» داده‌های شبیه‌سازی‌شدهٔ خودرو را نشان می‌دهد.

### امکانات

- اتصال هدایت‌شده به دانگل و شناسایی خودکار پروتکل OBD-II و ECU
- داشبورد زنده با گیج دور موتور/سرعت/دمای آب/ولتاژ باتری و کارت‌های پارامتری
- خواندن کدهای خطای ذخیره‌شده، در انتظار و دائمی با توضیح فارسی از بانک ۳۵۸۴ کدی
- نمایش Freeze Frame، وضعیت آمادگی مانیتورها و چراغ چک، و پاک کردن کدها با تأیید
- کامپیوتر سفر، نمودار زنده، لاگ کامل فرمان‌ها/پاسخ‌ها و تنظیمات
- بدون ارسال داده به اینترنت؛ ارتباط شبکه‌ای فقط برای دانگل WiFi محلی است

### ساخت از سورس

نیازمندی‌ها: JDK 17، Android SDK (با `local.properties` شامل `sdk.dir`) و Gradle wrapper پروژه.

```bash
cd ParsDiag
./gradlew :ParsDiagAndroid:testDebugUnitTest      # تست‌های واحد اندروید + Robolectric
./gradlew :ParsDiagAndroid:assembleDebug          # ساخت APK دیباگ
cp ParsDiagAndroid/build/outputs/apk/debug/ParsDiagAndroid-debug.apk ParsDiag-debug.apk
```

- ماژول‌های Gradle: `:ParsDiagAndroid` (برنامه)، `:library` (هستهٔ پروتکل OBD-II)، `:plugin` (چارچوب افزونه).
- کد اصلی برنامه در `ParsDiagAndroid/src/main/java/com/parsdiag/obd/` است؛ `ParsDiagActivity.java` رابط اصلی، `Elm327Client.java` کلاینت ELM327 و `GaugeView.java`/`SparklineView.java` ویوهای سفارشی‌اند.
- تست‌های رابط با Robolectric و اسکرین‌شات‌ها در `screenshots/` هستند.
- کلاس‌های پکیج `com.parsdiag.obd` به‌صورت serialized ذخیره می‌شوند؛ در `proguard-rules.pro` نام پکیج‌ها حفظ شده است.

## مجوز

این برنامه نرم‌افزار آزاد است و تحت مجوز **GPL-3.0-or-later** منتشر می‌شود. متن مجوز در `LICENSE` است و اعلان‌های کپی‌رایت اصلی در هدر فایل‌های منبع حفظ شده‌اند. هیچ ضمانتی برای این برنامه وجود ندارد؛ مسئولیت هرگونه تغییر در خودرو یا حافظهٔ ECU با کاربر است.
