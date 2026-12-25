# ParsDiag برای iOS (نسخه ۱٫۰٫۰)

نسخه‌ی آیفون برنامه‌ی فارسی تشخیص خودرو **ParsDiag** — خواندن داده‌های زنده‌ی OBD-II، کدهای خطا با توضیح فارسی (Stored / Pending / Permanent)، Freeze Frame، وضعیت آمادگی مانیتورها (Readiness)، کامپیوتر سفر، نمودار زنده، لاگ تشخیصی و تنظیمات — با طراحی هم‌خانواده‌ی نسخه‌ی مک (`ParsDiagMac`) و اندروید: پالت سرمه‌ای `#0B3B60` / فیروزه‌ای `#0EA5C6`، فونت وزیرمتن، چیدمان راست‌به‌چپ و ۴ تب پایین (داشبورد، کدهای خطا، لاگ تشخیصی، تنظیمات).

> **وضعیت واقعی ساخت (۲۰۲۶-۱۲-۲۴):** پروژه با **Xcode 15.2** (نصب‌شده در `~/Applications/Xcode.app`، iOS SDK 17.2، ابزار `arm64-apple-ios16.0`) کامپایل شد و IPA بدون امضا ساخته و بازبینی شد:
> - فایل تحویلی: `ParsDiag/ParsDiag-ios-1.0.0-unsigned.ipa` (۹۲۰٬۵۷۵ بایت؛ SHA-256: `cf2adbd3ce79044e7a026510093ef801a44e0f506ef61bb0385cea94b3ec36f1`)؛
> - محتوا: `Payload/ParsDiag.app` با اجرایی `Mach-O 64-bit executable arm64` (حداقل iOS 16.0)، `Info.plist` با شناسهٔ `com.parsdiag.ios`، فونت‌ها و `codes_fa.properties`؛
> - ۱۵ تست `ParsDiagCore` پاس شده‌اند و ۱۸ اسکرین‌شات ۳۹۰×۸۴۴ رندر شده‌اند؛
> - **runtime شبیه‌ساز iOS 17.2 نصب نیست**؛ بنابراین `xcodebuild` با scheme/destination خطای «iOS 17.2 is not installed» می‌دهد. `scripts/build_ios.sh` در این حالت به‌صورت خودکار با `-target ParsDiag` (بدون `actool`/`Assets.xcassets`) بیلد می‌کند و آیکون‌های PNG (۶۰/۱۲۰/۱۸۰) و کلیدهای `CFBundleIcons` را به بسته اضافه می‌کند. روی ماشینی که runtime شبیه‌ساز دارد، مسیر عادی scheme با `Assets.car` اجرا می‌شود؛
> - IPA **بدون امضا** است و مستقیماً روی آیفون نصب نمی‌شود؛ برای نصب باید با Apple ID/تیم شما امضا شود. اجرا روی آیفون واقعی و تست با دانگل واقعی در این محیط انجام نشده است.

---

## محدودیت مهم دانگل‌ها در آیفون

- **بلوتوث کلاسیک (SPP) در iOS در دسترس برنامه‌ها نیست.** دانگل‌های رایج ELM327 که با «بلوتوث کلاسیک / SPP» کار می‌کنند (مثل اکثر مدل‌های ارزان OBDII / Vgate کلاسیک) در آیفون قابل استفاده نیستند، **مگر** مدل‌های دارای گواهی MFi. این محدودیت خود iOS است، نه برنامه.
- **راه‌های اتصال در نسخه‌ی iOS:**
  1. **دانگل ELM327 با بلوتوث کم‌مصرف (BLE)** — از طریق `BluetoothLETransport` (CoreBluetooth)؛ نیازی به جفت‌سازی دستی نیست.
  2. **دانگل ELM327 WiFi** — از طریق `WiFiTransport.swift` (فریم‌ورک `Network`، `NWConnection` روی TCP، پورت پیش‌فرض `35000`). آیفون باید به هات‌اسپات WiFi دانگل وصل باشد (معمولاً `192.168.0.10` و رمز `123456789`).
  3. **حالت نمایشی (Demo)** — خودروی شبیه‌سازی‌شده بدون نیاز به دانگل، برای امتحان همه‌ی امکانات برنامه.
- در صفحه‌ی اتصال iOS یک راهنمای گام‌به‌گام فارسی و کارت هشدار «محدودیت مهم آیفون» درباره‌ی همین موضوع نمایش داده می‌شود.
- دانگل‌های USB/سریال و Bluetooth کلاسیکِ نسخه‌ی مک در iOS وجود ندارند و در کد iOS هم نیستند.

---

## پیش‌نیازها

| مورد | توضیح |
|---|---|
| macOS | ۱۳ یا جدیدتر برای اجرای Xcode |
| Xcode | Xcode 14.3+ (پیشنهاد: Xcode 15+) با iOS SDK؛ `sudo xcode-select -s /Applications/Xcode.app/Contents/Developer` |
| iOS هدف | iOS 16.0 به بالا (iPhone؛ `TARGETED_DEVICE_FAMILY = 1`) |
| XcodeGen | فقط در صورت نیاز به تولید مجدد پروژه: `brew install xcodegen` یا باینری همراه در `Tools/xcodegen/xcodegen/bin/xcodegen` |
| Swift | زبان Swift 5 (`SWIFT_VERSION = 5.0` در پروژه)؛ کد فقط از APIهای iOS 16 استفاده می‌کند |
| GitHub Actions | workflow آماده در `.github/workflows/ios-build.yml` روی `macos-14` |

---

## ساخت با اسکریپت (پیشنهادی)

```bash
cd ParsDiag/ParsDiagIOS

# ساخت IPA بدون امضا (نیازمند Xcode با iOS SDK)
./scripts/build_ios.sh
```

خروجی: `ParsDiagIOS/build/ParsDiag-ios-1.0.0-unsigned.ipa` (کپی نهایی در `ParsDiag/ParsDiag-ios-1.0.0-unsigned.ipa`)

اسکریپت این کارها را انجام می‌دهد:
1. بررسی وجود `xcodebuild` و SDK مربوط به `iphoneos` (و در صورت نبودن `DEVELOPER_DIR`، Xcode در `~/Applications/Xcode.app` را هم پیدا می‌کند).
2. اجرای `xcodebuild` در حالت Release، بدون امضا (`CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" DEVELOPMENT_TEAM=""`).
3. اگر Xcode نصب باشد ولی runtime شبیه‌ساز iOS نباشد (مثل نصب فعلی Xcode 15.2 بدون runtime 17.2)، `actool` خطا می‌دهد؛ اسکریپت خودکار با `-target ParsDiag` و `EXCLUDED_SOURCE_FILE_NAMES=Assets.xcassets` بیلد می‌کند و آیکون‌های PNG (`AppIcon60x60@2x/@3x`) و کلیدهای `CFBundleIcons` را با `sips`/`PlistBuddy` به `ParsDiag.app` اضافه می‌کند.
4. قرار دادن `ParsDiag.app` در `build/ipa/Payload/ParsDiag.app` و فشرده‌سازی با `zip -qry "../ParsDiag-ios-1.0.0-unsigned.ipa" Payload` (یعنی `build/ParsDiag-ios-1.0.0-unsigned.ipa`).

اگر Xcode نصب نباشد، اسکریپت پیام واضح فارسی/انگلیسی چاپ می‌کند، به‌صورت خودکار تست‌های هسته و رندر اسکرین‌شات‌ها را روی مک اجرا می‌کند و با کد غیرصفر خارج می‌شود (برای رد کردن این بررسی‌ها: `SKIP_MAC_CHECKS=1 ./scripts/build_ios.sh`).

---

## دستورهای دقیق Xcode / خط فرمان

### ۱) تولید مجدد پروژه با XcodeGen (اختیاری)

```bash
cd ParsDiag/ParsDiagIOS
xcodegen generate --spec project.yml
# یا با باینری همراه:
./Tools/xcodegen/xcodegen/bin/xcodegen generate --spec project.yml
```

`project.yml` تعریف می‌کند: target از نوع application با نام `ParsDiag`، شناسه `com.parsdiag.ios`، نسخه `1.0.0` (build `1`)، iOS 16.0، امضای Automatic با تیم خالی، منابع (Core، UI، Resources بدون `Info.plist` به‌عنوان منبع) و scheme مشترک `ParsDiag`. فایل `ParsDiag.xcodeproj` از قبل تولید شده و در پوشه موجود است.

### ۲) ساخت بدون امضا از خط فرمان (همان کاری که اسکریپت انجام می‌دهد)

```bash
cd ParsDiag/ParsDiagIOS
xcodebuild \
  -project ParsDiag.xcodeproj \
  -scheme ParsDiag \
  -configuration Release \
  -sdk iphoneos \
  -destination 'generic/platform=iOS' \
  -derivedDataPath build/DerivedData \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGN_IDENTITY="" \
  DEVELOPMENT_TEAM="" \
  clean build
```

### ۳) بسته‌بندی IPA

```bash
cd ParsDiag/ParsDiagIOS
rm -rf build/ipa && mkdir -p build/ipa/Payload
cp -R build/DerivedData/Build/Products/Release-iphoneos/ParsDiag.app build/ipa/Payload/ParsDiag.app
(cd build/ipa && zip -qry ../ParsDiag-ios-1.0.0-unsigned.ipa Payload)
ls -lh build/ParsDiag-ios-1.0.0-unsigned.ipa
```

> IPA بدون امضا روی آیفون قابل نصب مستقیم نیست؛ برای نصب باید با Apple ID / سرتیفیکیت شما امضا شود (مثلاً با Xcode، AltStore، Sideloadly یا ابزارهای مدیریت دستگاه). برای نصب با Xcode: پروژه را باز کنید، در تب Signing & Capabilities تیم خود را انتخاب کنید، در صورت نیاز `Bundle Identifier` را تغییر دهید و روی دستگاه Run بزنید.

### ۴) نصب روی دستگاه از داخل Xcode

```bash
open ParsDiag.xcodeproj
```

سپس `ParsDiag` را در Xcode انتخاب کنید → در Target → Signing & Capabilities تیم خود را ست کنید → دستگاه آیفون (iOS 16+) را انتخاب و Run بزنید. برای دانگل WiFi، iOS در اولین اتصال اجازه‌ی «شبکه محلی» و برای BLE اجازه‌ی «بلوتوث» می‌خواهد؛ هر دو توضیح فارسی در `Info.plist` دارند.

---

## GitHub Actions

workflow آماده: `.github/workflows/ios-build.yml` (نام: **iOS Unsigned IPA**)

- اجرا با `workflow_dispatch` (دستی) و همچنین `push` روی مسیرهای `ParsDiag/ParsDiagIOS/**` و خود فایل workflow.
- runner: `macos-14` (Xcode 15 و iOS SDK).
- مراحل: نمایش نسخه‌ی Xcode → اجرای ۱۵ تست هسته → `scripts/build_ios.sh` → آپلود artifact با نام **`ParsDiag-ios-unsigned-ipa`** (فایل `ParsDiagIOS/build/ParsDiag-ios-1.0.0-unsigned.ipa`).

اجرا با CLI (اگر `gh` نصب و لاگین باشد):

```bash
gh workflow run ios-build.yml --ref main
gh run list --workflow ios-build.yml
gh run watch
# دانلود خروجی:
gh run download -n ParsDiag-ios-unsigned-ipa
```

یا از صفحه‌ی Actions در GitHub → workflow «iOS Unsigned IPA» → *Run workflow*. خروجی این workflow هم **بدون امضا** است و برای نصب روی دستگاه باید امضا شود.

---

## تست‌ها و اسکرین‌شات‌ها (اجرا روی مک، بدون Xcode)

```bash
cd ParsDiag/ParsDiagIOS

# ۱۵ تست هسته‌ی مشترک (پارس پاسخ‌های ELM327، کدها، آمادگی، شبیه‌ساز و ...)
./scripts/run_core_tests.sh

# رندر اسکرین‌شات‌های ۳۹۰×۸۴۴ (۲x) با ImageRenderer روی مک
./scripts/make_snapshots.sh
```

خروجی تست‌ها: `15 passed, 0 failed`. خروجی تصاویر در `screenshots/`:

| فایل | توضیح |
|---|---|
| `01_connect.png` / `01_connect_full.png` | صفحه‌ی اتصال (آخرین اتصال، حالت نمایشی، BLE، WiFi، راهنما) |
| `02_dashboard_top.png` | داشبورد متصل (۴ تب پایین + نوار بالا + گیج‌ها + نمودار) |
| `03_dashboard_seg1.png`، `03_dashboard_seg2.png`، `03_dashboard_bottom.png`، `03_dashboard_full.png` | بخش‌های مختلف داشبورد (وضعیت خودرو، کامپیوتر سفر، دسته‌بندی پارامترها، آمادگی مانیتورها) |
| `04_codes_top.png`، `05_codes_seg1.png`، `05_codes_seg2.png`، `05_codes_bottom.png`، `05_codes_full.png` | صفحه‌ی کدهای خطا، کارت‌های خلاصه، Freeze Frame و Readiness |
| `06_diagnostics.png` | تب لاگ تشخیصی |
| `07_settings.png` | تب تنظیمات (پنجره‌ی نمودار، پروتکل ذخیره‌شده، درباره) |
| `08_connecting.png` / `09_failed.png` | حالت «در حال اتصال» و «اتصال برقرار نشد» |

> در حالت Snapshot، اسکن BLE انجام نمی‌شود (`PARSDIAG_SNAPSHOT=1`) و دستگاه‌های نمونه‌ی ثابت نمایش داده می‌شوند. TextFieldها در رندر آفلاین به‌صورت متن ثابت و ردیف چیپ‌های نمودار در دو خط رسم می‌شوند (ScrollView افقی در ImageRenderer رندر نمی‌شود)؛ روی دستگاه واقعی TextField و اسکرول افقی فعال هستند.

---

## ساختار پروژه

```
ParsDiag/ParsDiagIOS/
├── project.yml                     # تعریف پروژه برای XcodeGen
├── ParsDiag.xcodeproj/              # پروژه‌ی تولیدشده (scheme مشترک ParsDiag)
├── README.md
├── Sources/
│   ├── ParsDiagCore/                # هسته‌ی مشترک (بدون AppKit/UIKit)
│   │   ├── Models.swift
│   │   ├── Transport.swift
│   │   ├── BluetoothLETransport.swift   # CoreBluetooth (BLE) — پیام‌های فارسی iOS/مک
│   │   ├── WiFiTransport.swift          # Network.framework (NWConnection) — پورت پیش‌فرض 35000
│   │   ├── Elm327Protocol.swift
│   │   ├── Elm327Client.swift
│   │   ├── PidCatalog.swift
│   │   ├── Formatters.swift
│   │   ├── DtcBank.swift
│   │   └── SimulatorTransport.swift     # خودروی شبیه‌سازی‌شده (حالت نمایشی)
│   └── ParsDiag/                    # رابط کاربری SwiftUI (iOS)
│       ├── Theme.swift             # پالت، فونت وزیرمتن، AppResources، کارت، چیپ، دکمه‌ها
│       ├── Components.swift        # ArcGauge، MiniSparkline، StatTile، PulsingDot، AnimatedNumber...
│       ├── IOSAppModel.swift       # ObservableObject اصلی: اتصال، کدها، سفر، لاگ، cd_last_device
│       ├── ParsDiagIOSApp.swift     # @main + AppDelegate (ثبت فونت‌ها)
│       ├── IOSConnectView.swift    # اتصال: نمایشی، BLE، WiFi، آخرین اتصال، راهنما
│       ├── IOSRootView.swift       # نوار بالای فشرده + ۴ تب پایین
│       ├── IOSDashboardView.swift  # داشبورد: گیج‌ها، ویتال‌ها، نمودار زنده، وضعیت، سفر، پارامترها، آمادگی
│       ├── IOSCodesView.swift      # خواندن/پاک کردن کدها، خلاصه‌ها، DtcCard، Freeze Frame، Readiness
│       ├── IOSDiagnosticsView.swift # لاگ تشخیصی + کپی/پاک کردن
│       └── IOSSettingsView.swift   # پنجره‌ی نمودار، پروتکل ذخیره‌شده، درباره
├── Resources/
│   ├── Info.plist                  # نام نمایشی ParsDiag، fa، com.parsdiag.ios، iOS 16، مجوزها، فونت‌ها
│   ├── codes_fa.properties         # بانک کدهای خطا با توضیح فارسی (۳۵۸۴ عنوان)
│   ├── vazirmatn_regular.ttf / vazirmatn_medium.ttf / vazirmatn_bold.ttf
│   └── Assets.xcassets/            # AppIcon (۱۰۲۴×۱۰۲۴ بدون آلفا)، AccentColor، LaunchBackground
├── Tests/main.swift                # ۱۵ تست هسته (کپی از ParsDiagMac/Tests)
├── Tools/
│   ├── xcodegen/                   # XcodeGen 2.44.1 (باینری macOS universal + LICENSE)
│   └── Snapshot/main.swift         # ابزار رندر اسکرین‌شات با ImageRenderer
├── scripts/
│   ├── build_ios.sh                # ساخت IPA بدون امضا / fallback تست و اسنپ‌شات
│   ├── run_core_tests.sh
│   └── make_snapshots.sh
├── screenshots/                    # خروجی رندرها
└── build/                          # خروجی‌های موقت (قابل حذف)
```

فایل‌های پروژه‌ی مک (`ParsDiagMac/`)، اندروید (`ParsDiagAndroid/`) و ویندوز (`ParsDiagWindows/`) دست‌نخورده‌اند؛ هسته‌ی iOS از `ParsDiagMac/Sources/ParsDiagCore` کپی و برای iOS تطبیق داده شده (حذف `BluetoothRFCOMMTransport.swift` و `SerialTransport.swift` مک که در iOS وجود ندارند؛ افزودن `WiFiTransport.swift`).

### ویژگی‌های کلیدی iOS (`IOSAppModel`)

- وضعیت‌ها: `idle` / `connecting` / `connected` / `failed(String)` با پیام‌های مرحله‌ای فارسی (`connectingStage`) و شمارنده‌ی ثانیه.
- اتصال: `connectDemo()`، `connectBLE(_:)`، `connectBLE(identifier:name:)`، `connectWiFi(host:port:)`، `connectSaved()`، `cancelConnect()`، `disconnect()`، `retryLastConnection()`.
- ذخیره‌ی آخرین دستگاه در `UserDefaults` با کلید `cd_last_device` به‌صورت JSON (`kind` / `name` / `identifier` / `port` اختیاری) و اتصال سریع از صفحه‌ی اتصال؛ میزبان و پورت WiFi در `cd_wifi_host` / `cd_wifi_port`.
- اتصال WiFi پیش‌فرض: `192.168.0.10` و پورت `35000`؛ اعتبارسنجی ورودی و پیام‌های خطای فارسی قابل‌فهم (پورت بسته، شبکه در دسترس نیست، Timeout).
- پس از اتصال، کدها به‌صورت خودکار و بی‌صدا خوانده می‌شوند (`readCodes(silent: true)`) و Freeze Frame و Readiness هم به‌روزرسانی می‌شوند.
- پنجره‌ی نمودار (`cd_chart_window`، گزینه‌های ۳۰/۶۰/۹۰ نمونه)، پاک کردن پروتکل ذخیره‌شده (`cd_last_protocol`)، کامپیوتر سفر (مسافت، زمان سفر، میانگین سرعت، مصرف L/100km و L/h، سوخت مصرف‌شده) از PIDهای 0x0D / 0x5E / 0x10.
- نمایش «حالت نمایشی» در نوار بالا و تنظیمات؛ در تنظیمات: «نسخه ۱٫۰٫۰ (iOS)»، پشتیبانی دانگل «ELM327 — بلوتوث BLE و WiFi؛ بلوتوث کلاسیک SPP در آیفون پشتیبانی نمی‌شود (مگر MFi)» و اعلان مجوز GPL-3.0.

### `Info.plist`

- `CFBundleDisplayName`: ParsDiag، `CFBundleDevelopmentRegion`: fa، `CFBundleLocalizations`: [fa]
- `CFBundleIdentifier`: `$(PRODUCT_BUNDLE_IDENTIFIER)` → `com.parsdiag.ios`
- `CFBundleShortVersionString`: `$(MARKETING_VERSION)` → `1.0.0`، `CFBundleVersion`: `1`
- `LSRequiresIPhoneOS`: true، `UILaunchScreen` با رنگ `LaunchBackground`
- `UISupportedInterfaceOrientations`: Portrait، LandscapeLeft، LandscapeRight
- `UIAppFonts`: سه فونت وزیرمتن (`vazirmatn_regular.ttf`، `vazirmatn_medium.ttf`، `vazirmatn_bold.ttf`)
- `NSBluetoothAlwaysUsageDescription` و `NSBluetoothPeripheralUsageDescription` و `NSLocalNetworkUsageDescription` با متن فارسی
- `ITSAppUsesNonExemptEncryption`: false

---

## عیب‌یابی

| مشکل | راه‌حل |
|---|---|
| `build_ios.sh` می‌گوید Xcode/iOS SDK پیدا نشد | Xcode را نصب و `sudo xcode-select -s /Applications/Xcode.app/Contents/Developer` را اجرا کنید؛ یا از workflow «iOS Unsigned IPA» در GitHub Actions استفاده کنید. |
| `xcodebuild` با `-destination 'generic/platform=iOS'` خطای «iOS 17.2 is not installed» می‌دهد | runtime شبیه‌ساز iOS 17.2 نصب نیست (Xcode 15.2 به‌صورت جداگانه آن را از Settings → Platforms دانلود می‌کند). `build_ios.sh` خودش fallback را اجرا می‌کند؛ برای ساخت کامل `Assets.car` می‌توانید `xcodebuild -downloadPlatform iOS` را اجرا کنید (حدود ۷٫۳۵GB). |
| خطای Signing در Xcode | در Target → Signing & Capabilities تیم Apple ID خود را انتخاب کنید؛ در صورت تضاد، Bundle Identifier را عوض کنید. |
| IPA ساخته می‌شود ولی روی آیفون نصب نمی‌شود | IPA بدون امضاست؛ با Xcode/AltStore/Sideloadly/ابزارهای امضا امضا و نصب کنید. |
| دانگل بلوتوث کلاسیک در فهرست BLE دیده نمی‌شود | طبیعی است؛ iOS به برنامه‌ها اجازه‌ی SPP نمی‌دهد. از دانگل BLE، دانگل WiFi یا حالت نمایشی استفاده کنید. |
| دانگل BLE پیدا نمی‌شود | بلوتوث روشن باشد، دانگل در پریز OBD-II و سوئیچ باز باشد، «جستجوی مجدد» را بزنید و به تنظیمات iPhone → ParsDiag → Bluetooth اجازه دهید. |
| اتصال WiFi برقرار نمی‌شود | ابتدا در تنظیمات iPhone → Wi‑Fi به هات‌اسپات دانگل وصل شوید (معمولاً `192.168.0.10`، رمز `123456789`)، اجازه‌ی «شبکه محلی» را بدهید و IP/پورت را بررسی کنید (بعضی دانگل‌ها پورت ۳۵۰۰۰ یا ۲۳ دارند). اگر اتصال داده‌ی موبایل مزاحم شد، آن را موقتاً خاموش کنید. |
| «دانگل به ECU پاسخ نداد» (`no_ecu`) | سوئیچ را باز کنید، از محکم بودن دانگل مطمئن شوید، چند ثانیه صبر و دوباره تلاش کنید؛ ناسازگاری خودرو با OBD-II یا خرابی دانگل را هم بررسی کنید. |
| متن فارسی یا فونت درست نمایش داده نمی‌شود | مطمئن شوید `codes_fa.properties` و سه فایل `.ttf` در Resources پروژه هستند و در Build Phases → Copy Bundle Resources قرار دارند (در `project.yml` به‌صورت خودکار اضافه می‌شوند). |
| رندر اسکرین‌شات روی مک کار نمی‌کند | `make_snapshots.sh` فقط روی macOS با `swiftc` کار می‌کند؛ `PARSDIAG_RESOURCES` به پوشه‌ی `Resources` اشاره می‌کند. |
| XcodeGen هنگام تولید پروژه hang می‌کند | در XcodeGen 2.44.1 استفاده از کلید `group:` در منابع این مشکل را ایجاد می‌کرد؛ در `project.yml` حذف شده است. پروژه‌ی آماده‌ی `ParsDiag.xcodeproj` همراه مخزن است. |

---

## تفاوت‌های نسخه‌ی iOS با نسخه‌ی مک (خلاصه)

- مک: دانگل Bluetooth کلاسیک (SPP)، BLE، USB/سریال + نوار کناری و چیدمان عریض. iOS: فقط BLE و WiFi + چهار تب پایین، نوار بالای فشرده با نام دستگاه، نقطه‌ی اتصال و دکمه‌ی «قطع اتصال».
- چیدمان داشبورد iOS تک‌ستونی/فشرده است: گیج‌های RPM و سرعت کنار هم با قطر واکنش‌گرا، دو کاشی ویتال، نمودار زنده با انتخاب‌گر، کارت وضعیت خودرو، کامپیوتر سفر، دسته‌بندی پارامترها (تک‌ستونی) و کارت آمادگی مانیتورها؛ صفحه‌ی کدها با کارت‌های خلاصه‌ی عمودی و همان متن‌های فارسی (از جمله متن تأیید پاک کردن کدها و کارت Freeze Frame).
- در تنظیمات iOS به‌جای «۱٫۰٫۰ (مک)» عبارت «۱٫۰٫۰ (iOS)» و فهرست پشتیبانی دانگل مخصوص iOS نمایش داده می‌شود.

---

## اعتبار و مجوز

**ParsDiag** نرم‌افزار آزاد است و تحت مجوز **GPL-3.0-or-later** منتشر می‌شود؛ اعلان‌های کپی‌رایت اصلی در هدر فایل‌ها و `LICENSE` حفظ شده‌اند. فونت **Vazirmatn** تحت مجوز SIL Open Font License استفاده شده است.
