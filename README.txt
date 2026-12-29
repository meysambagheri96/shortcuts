میانبرهای ویندوز برای macOS
==========================

راهنمای انگلیسی در README.md است. فایل Settings/karabiner/shortcuts.json قواعد قابل انتقال را دارد.

با Alt + Tab بین پنجره‌ها جابه‌جا شوید، با Win و کلیدهای جهت پنجره‌ها را بچینید و با Ctrl فرمان‌های رایج ویرایش را اجرا کنید. دو برنامهٔ Swift مدیریت پنجره‌ها و کارهای دسکتاپ را انجام می‌دهند. Karabiner-Elements کلیدهای فیزیکی را به فرمان‌های مک تبدیل می‌کند.

روی کیبورد ویندوز، Win همان Command (⌘) و Alt همان Option (⌥) در مک است. روی کیبورد اپل از Command و Option استفاده کنید. در مثال‌های زیر نام کلیدهای ویندوز آمده است.

WindowSwitcher
==============

سورس برنامه در Source/WindowSwitcher/main.swift، منطق تغییر اندازه در WindowSnap.swift و قواعد تغییر حالت در SnapTransitions.swift قرار دارد.

Alt + Tab
---------

تصویر نمونهٔ پنل با چهار پنجره و انتخاب پنجرهٔ قبلی در docs/images/window-switcher.png است. پنل واقعی تصویر کوچک پنجره‌های باز را نمایش می‌دهد.

Alt + Tab را بزنید تا پنجرهٔ قبلی انتخاب شود. برای باز ماندن پنل، Alt را نگه دارید. پنجره‌ها به ترتیب آخرین بازدید نمایش داده می‌شوند. مثلاً دو پنجرهٔ Chrome دو کارت جدا دارند. تب‌های یک پنجره یک کارت مشترک دارند.

- با نگه داشتن Alt، کلید Tab پنجرهٔ بعدی و Shift + Tab پنجرهٔ قبلی را انتخاب می‌کند.
- با رها کردن Alt، پنل فوراً بسته می‌شود و پنجرهٔ انتخابی فعال می‌شود.
- با زدن Esc در حالی که Alt را نگه داشته‌اید، پنل بسته می‌شود و پنجرهٔ هایلایت‌شده فعال نمی‌شود.
- با کلیک چپ روی کارت، همان پنجره فوراً فعال می‌شود.
- با کلیک بیرون از پنل، پنل بسته می‌شود و پنجرهٔ هایلایت‌شده فعال نمی‌شود. کلیک به همان جایی که زده‌اید می‌رسد.
- با کلیک وسط روی کارت، برنامه درخواست بستن عادی همان پنجره را دریافت می‌کند و می‌تواند دربارهٔ تغییرات ذخیره‌نشده سؤال کند.

بعد از لغو با Esc یا کلیک بیرون، رها کردن Alt پنجرهٔ هایلایت‌شده را فعال نمی‌کند.

WindowSwitcher تصاویر را از قبل آماده می‌کند و پیش‌نمایش پنجرهٔ فعال را تقریباً هر ۱٫۵ ثانیه به‌روز می‌کند. برای تصویر از ScreenCaptureKit و برای انتخاب، بازیابی و بستن از Accessibility استفاده می‌کند. اگر گرفتن تصویر ممکن نباشد، کارت ممکن است بدون تصویر نمایش داده شود. پنل پیش از پایان انیمیشن بازگشت پنجره از Dock بسته می‌شود.

Win Snap
--------

در تصویر docs/images/window-snap.png بخش آبی جای پنجره را نشان می‌دهد. Win را نگه دارید و جهت‌ها را به‌ترتیب بزنید.

WindowSwitcher اندازهٔ پنجرهٔ فعال را در محدودهٔ قابل استفادهٔ مانیتور فعلی تغییر می‌دهد. هرجا ممکن باشد از انیمیشن بومی macOS استفاده می‌کند. Maximize پنجره را به اندازهٔ فضای کار بزرگ می‌کند و وارد فضای تمام‌صفحه نمی‌شود. هر فشار کلید بلافاصله اثر دارد.

- Win + ← یا → پنجره را به نیمهٔ چپ یا راست می‌برد.
- Win + ↑ پنجره را بزرگ می‌کند یا آخرین پنجرهٔ کوچک‌شده با Win + ↓ را برمی‌گرداند.
- Win + ↓ پنجره را حتی از حالت بزرگ‌شده به Dock می‌برد.
- Win + ↑ و سپس ← یا → پنجره را به ربع بالا چپ یا بالا راست می‌برد.
- Win + ↓ و سپس ← یا → پنجره را به ربع پایین چپ یا پایین راست می‌برد.
- Ctrl + Win + ← یا → با Mission Control بین دسکتاپ‌ها جابه‌جا می‌شود.
- Win + D دسکتاپ را نشان می‌دهد و با فشار دوباره پنجره‌ها را برمی‌گرداند.

در طول یک ترکیب Win را نگه دارید. جای فعلی پنجره مرحلهٔ بعد را تعیین می‌کند.

- راست، پایین، بالا، بالا به‌ترتیب نیمهٔ راست، ربع پایین راست، نیمهٔ راست و حالت بزرگ‌شده را ایجاد می‌کند.
- راست، بالا، پایین، پایین، بالا به‌ترتیب نیمهٔ راست، ربع بالا راست، ربع پایین راست، کوچک‌سازی و بازگشت به ربع پایین راست را ایجاد می‌کند.
- در یک ربع، جهت افقی مخالف پنجره را به ربع مقابل با همان ارتفاع می‌برد. جهت افقی همان سمت، پنجره را به نیمهٔ کامل آن سمت می‌برد.
- با رها کردن Win ترکیب تازه‌ای شروع می‌شود. اگر بعد از کوچک‌سازی پنجرهٔ دیگری را انتخاب کنید، Win + ↑ روی پنجرهٔ جدید عمل می‌کند.

FinderShortcutMini
==================

سورس برنامه در Source/FinderShortcutMini/main.swift، منطق ویرایش و موس در EditingShortcuts.swift و اسکرول در AutoScroll.swift است.

- Win + E پوشهٔ Home را در Finder باز می‌کند.
- Ctrl + Shift + L در Finder نشانی file:// فایل‌ها و پوشه‌های انتخاب‌شده را بدون تغییر انتخاب، هرکدام در یک خط، کپی می‌کند.
- Win + V تاریخچهٔ کلیپ‌بورد Spotlight را باز می‌کند. ابتدا Clipboard History را در Spotlight فعال کنید.
- Ctrl + V متن را می‌چسباند و در Terminal اپل هم کار می‌کند.
- Ctrl + Backspace یا Delete کلمهٔ قبلی یا بعدی را حذف می‌کند.
- Ctrl + Home و Ctrl + End به ابتدا و انتهای سند می‌روند.
- با فشردن و رها کردن Ctrl و Shift هم‌سمت چپ یا راست، جهت پاراگراف در ویرایشگرهای سازگار چپ‌به‌راست یا راست‌به‌چپ می‌شود.
- Ctrl و چرخ موس در Chrome بزرگ‌نمایی را تغییر می‌دهد.
- راست‌کلیک روی متن انتخاب‌شده در Terminal اپل آن را کپی می‌کند. بدون انتخاب، منوی زمینه باز می‌شود.
- کلیک روی آیکون برنامهٔ فعال در Dock پنجره را کوچک می‌کند و کلیک دوباره آن را با اندازهٔ قبلی برمی‌گرداند.
- Win + Tab بین برنامه‌ها جابه‌جا می‌شود و در صورت نیاز پنجرهٔ کوچک‌شده را بازیابی می‌کند.

تغییر جهت متن در TextEdit پشتیبانی می‌شود و ممکن است Chrome و Codex آن را نادیده بگیرند.

اسکرول خودکار

روی محتوای قابل اسکرول کلیک وسط کنید، چرخ را رها کنید و موس را حرکت دهید. هرچه از علامت شروع دورتر شوید، سرعت اسکرول افقی یا عمودی بیشتر می‌شود. برای مکث به علامت برگردید. برای توقف دوباره کلیک کنید، Esc بزنید یا چرخ را بچرخانید. اگر هنگام حرکت چرخ را نگه دارید، با رها کردن آن اسکرول تمام می‌شود. برنامه از Accessibility برای تشخیص محتوا استفاده می‌کند و کلیک روی لینک‌ها، دکمه‌ها و نوار ابزار را به خود برنامه می‌سپارد. پشتیبانی بسته به برنامه فرق دارد.

میانبرهای بازتعریف‌شده
=====================

قواعد Karabiner در Settings/karabiner/shortcuts.json و میانبرهای بومی در Settings/preferences/custom-native-hotkeys.plist هستند.

قواعد Karabiner که به Ctrl نیاز دارند با Caps Lock روشن هم فعال می‌شوند. Karabiner کلید فیزیکی Ctrl را به فرمان متناظر مک تبدیل می‌کند. میانبرهای معمول Command به‌جز موارد مشخص‌شده همچنان کار می‌کنند. قواعد عمومی برای ترمینال‌ها، Rider و VS Code استثنا دارند تا کی‌مپ خودشان عمل کند.

- Ctrl + A / C / X / V برای انتخاب همه، کپی، برش و چسباندن
- Ctrl + B / I برای ضخیم و ایتالیک کردن
- Ctrl + F / N / S برای جست‌وجو، ایجاد مورد جدید و ذخیره
- Ctrl + Z / Y برای واگرد و بازانجام. بازانجام Cmd + Shift + Z را می‌فرستد.
- Ctrl + T / W برای تب جدید و بستن
- Ctrl + L برای رفتن به نوار آدرس در مرورگرهای پشتیبانی‌شده
- Ctrl + ← / → برای حرکت به کلمهٔ قبلی یا بعدی در متن قابل ویرایش در سراسر macOS
- Ctrl + Shift + ← / → برای انتخاب کلمه‌به‌کلمه
- Home / End برای حرکت به ابتدا یا انتهای سطر
- Shift + Home / End برای انتخاب تا ابتدا یا انتهای سطر
- Ctrl + Shift + Home / End برای انتخاب تا ابتدا یا انتهای سند
- Alt + F4 برای خروج عادی از برنامه با Cmd + Q
- Win + L برای قفل صفحه با Ctrl + Cmd + Q

برای Home و End، کارابینر به‌ترتیب Cmd + F19 و Cmd + F20 را می‌فرستد. WindowSwitcher آن‌ها را پیش از پردازش Win Snap به Cmd + ← و Cmd + → تبدیل می‌کند. Win + جهت‌ها برای تغییر اندازهٔ پنجره است. محدودیت فعلی این است که در سطرهای فارسی، Home و End ممکن است برعکس عمل کنند چون جهت پیکان‌ها ثابت است. خارج از متن ممکن است برنامه صفحه را جابه‌جا کند یا اسکرول کند. در Terminal اپل از Ctrl + A/E و در Rider و VS Code از کی‌مپ خود برنامه استفاده می‌شود. هنگام به‌روزرسانی، گروه قدیمی Selection and word navigation را جایگزین کنید.

در برنامه‌های عمومی، Karabiner برای Ctrl + ←/→ فرمان Option + ←/→ را می‌فرستد. Terminal از فرمان‌های شِل و Rider و VS Code از کی‌مپ خودشان استفاده می‌کنند.

کلید فیزیکی Win + V با Caps Lock روشن یا خاموش از طریق ترکیب اختصاصی F18 به FinderShortcutMini می‌رسد. بنابراین Cmd + V تولیدشده با Ctrl + V برای Paste در دسترس است. Mini اجرای Ctrl + Shift + Z را به برنامه واگذار می‌کند.

macOS
-----

کلیدهای F1 تا F12 استاندارد هستند. برای عملکردهای سیستمی مثل دیکته با F5، کلید Fn را نگه دارید. اسکریپت نصب این گزینه را برای حساب فعلی فعال می‌کند.

- Win + 1 نمایش Apps
- Esc در Apps یا تاریخچهٔ کلیپ‌بورد، کل پنل Spotlight را با یک فشار می‌بندد.
- Win + 3 انتخاب محدوده و کپی تصویر
- Win + Shift + 3 انتخاب محدوده، کپی فوری، ذخیره در ~/Pictures/Screenshots و نمایش پیش‌نمایش قابل کلیک برای ویرایش
- Print Screen کپی کل صفحه
- Win + Print Screen ذخیرهٔ کل صفحه در ~/Pictures/Screenshots
- Win + Space باز کردن Spotlight
- Win + G باز کردن ابزار بومی عکس و ضبط صفحه
- Win + Shift + G باز کردن OBS Studio یا آوردن آن به جلو. ضبط با دکمهٔ Start Recording شروع می‌شود.

برای ضبط تصویر همراه با صدای خروجی سیستم، قاعدهٔ اختیاری Settings/reference/obs-launch.json را در Karabiner وارد کنید و بالاتر از گروه Chrome قرار دهید. در تنظیمات Privacy & Security → Screen & System Audio Recording مجوز OBS را فعال کنید. در OBS، منبع macOS Screen Capture را اضافه کنید و در حالت Display Capture نمایشگر را انتخاب کنید. این منبع تصویر و صدای سیستم را از همان ضبط می‌گیرد. اگر فقط صدای سیستم را می‌خواهید، میکروفون را غیرفعال بگذارید.

روی مک مبدأ، پروفایل Screen and System Audio فایل‌های Hybrid MP4 با کیفیت 1080p و ۳۰ فریم بر ثانیه را در ~/Movies/Screen Recordings ذخیره می‌کند. در Finder برای Go to Folder از F4 استفاده کنید.

کلیدهای عملکردی
---------------

Karabiner کلیدهای زیر را هنگام فشردن بدون کلید کمکی تبدیل می‌کند. در Rider، VS Code، VS Code Insiders، Xcode و Cursor، کلیدهای F10 و F11 در اختیار خود برنامه هستند.

| کلید | برنامه | عملکرد | کلید ارسالی |
| --- | --- | --- | --- |
| F2 | Finder | تغییر نام مورد انتخاب‌شده | Return |
| F3 | Finder | جست‌وجوی فایل | Win + F |
| F4 | Finder | باز کردن Go to Folder برای وارد کردن مسیر | Win + Shift + G |
| F3 | Chrome و Safari | رفتن به نتیجهٔ بعدی جست‌وجو | Win + G |
| F5 | Safari | بارگذاری مجدد صفحه | Win + R |
| F6 | Chrome | جابه‌جایی فوکوس بین نوار ابزار و پنجره‌های گفت‌وگو | Win + Alt + ↓ |
| F10 | macOS | انتقال فوکوس به نوار منو | Ctrl + F2 |
| F11 | برنامه‌های سازگار | ورود و خروج از تمام‌صفحه | Ctrl + Win + F |
| F12 | Chrome | باز و بسته کردن ابزار توسعه | Win + Alt + I |

کروم از میانبر منو برای F5 و از F7 برای حرکت با نشانگر متنی استفاده می‌کند. عملکرد F1، F7، F8 و F9 به برنامه بستگی دارد.

Finder
------

| میانبر | عملکرد |
| --- | --- |
| Delete | انتقال فایل‌ها و پوشه‌های انتخاب‌شده به سطل زباله با Cmd + Backspace |
| Ctrl + Shift + L | کپی نشانی file:// فایل‌ها و پوشه‌های انتخاب‌شده بدون تغییر انتخاب |
| Ctrl + Shift + T | باز کردن Terminal در پوشهٔ انتخاب‌شده با سرویس macOS |
| Win + E | باز کردن پوشهٔ Home در Finder |

اگر با Win + Shift + 3 محدوده را انتخاب می‌کنید ولی تصویر ساخته نمی‌شود، مجوز FinderShortcutMini را در System Settings → Privacy & Security → Screen & System Audio Recording بررسی کنید. پس از ساخت نسخهٔ جدید، ورودی قبلی را حذف و فایل نصب‌شده در مسیر زیر را دوباره اضافه کنید. اگر Quit & Reopen ظاهر شد آن را بزنید. مجوز Accessibility به‌تنهایی برای ثبت تصویر کافی نیست.

~/Library/Application Support/Codex/FinderShortcutMini/FinderShortcutMini

Google Chrome
-------------

گروه مخصوص Chrome در Karabiner کلیدهای فیزیکی Ctrl را به فرمان‌های مرورگر تبدیل می‌کند و ترکیب‌های فیزیکی Win متناظر را می‌بندد. برای کلیک روی لینک، موس باید در Karabiner فعال باشد. برای بوکمارک، Karabiner به منوی Chrome کلید F16 یا F17 را می‌فرستد تا Win + D همچنان دسکتاپ را نمایش دهد. بعد از نصب تنظیمات منو Chrome را دوباره باز کنید. فایل Settings/preferences/chrome-menu-shortcuts.plist میانبرهای دانلود، بارگذاری مجدد، پنجرهٔ ناشناس و بازیابی تب را تعیین می‌کند. بزرگ‌نمایی با FinderShortcutMini و جابه‌جایی بین تب‌ها با خود Chrome انجام می‌شود.

| میانبر | عملکرد |
| --- | --- |
| Ctrl + T | باز کردن تب جدید |
| Ctrl + W | بستن تب فعلی |
| Ctrl + N | باز کردن پنجرهٔ جدید |
| Ctrl + F | جست‌وجو در صفحه |
| Ctrl + L | رفتن به نوار آدرس |
| Ctrl + J | باز کردن دانلودها |
| Ctrl + R | بارگذاری مجدد عادی |
| Ctrl + Shift + R یا Shift + F5 | بارگذاری مجدد بدون کش |
| Ctrl + D / Ctrl + Shift + D | بوکمارک تب فعلی یا همهٔ تب‌ها |
| Ctrl + Shift + B / Ctrl + Shift + O | نمایش نوار بوکمارک یا مدیریت بوکمارک‌ها |
| Ctrl + H | تاریخچهٔ مرور |
| Ctrl + 1 تا 8 / Ctrl + 9 | رفتن به تب شماره‌دار یا آخرین تب |
| Ctrl + Shift + W | بستن پنجرهٔ فعلی |
| Ctrl + P / Ctrl + O | چاپ یا باز کردن فایل |
| Ctrl + U | مشاهدهٔ سورس صفحه |
| Ctrl + G / Ctrl + Shift + G | نتیجهٔ بعدی یا قبلی جست‌وجو |
| Ctrl + Shift + I / Ctrl + Shift + J | ابزارهای توسعه یا کنسول جاوااسکریپت |
| Ctrl + Shift + Delete | باز کردن پنجرهٔ پاک کردن داده‌های مرور |
| Ctrl + + / Ctrl + − / Ctrl + 0 | بزرگ‌نمایی، کوچک‌نمایی یا بازگشت به ۱۰۰٪ |
| Ctrl + کلیک / Ctrl + Shift + کلیک | باز کردن لینک در تب پس‌زمینه یا رفتن به تب جدید |
| F5 | بارگذاری مجدد عادی |
| Ctrl + Shift + N | باز کردن پنجرهٔ ناشناس |
| Ctrl + Shift + T | باز کردن آخرین تب یا پنجرهٔ بسته‌شده |
| Ctrl + چرخ موس | بزرگ‌نمایی یا کوچک‌نمایی |
| Alt + ← / → | صفحهٔ قبلی یا بعدی در همان تب با Cmd + [ و Cmd + ] |
| Ctrl + ← / → | حرکت کلمه‌به‌کلمه در متن قابل ویرایش |
| Ctrl + Tab | تب بعدی |
| Ctrl + Shift + Tab | تب قبلی |

Apple Terminal
--------------

Karabiner حرکت در خط فرمان را تنظیم می‌کند. FinderShortcutMini چسباندن و کپی با راست‌کلیک را انجام می‌دهد. Ctrl + C عملکرد اصلی خود را در شِل حفظ می‌کند.

| میانبر | عملکرد |
| --- | --- |
| Home / End | رفتن به ابتدا یا انتهای خط فرمان |
| Ctrl + ← / → | حرکت کلمه‌به‌کلمه در zsh با Escape و سپس B یا F |
| Ctrl + V | چسباندن |
| راست‌کلیک | کپی متن انتخاب‌شده. بدون انتخاب، منوی زمینه باز می‌شود |
| Ctrl + C | قطع اجرای فرمان |

Visual Studio Code
------------------

این جدول میانبرهای پرکاربرد کی‌مپ ویندوز نسخهٔ 1.151.1 را نشان می‌دهد. فهرست کامل در Settings/vscode/keybindings.json است. تنظیمات Settings/vscode/terminal-settings.json فرمان چسباندن را در ترمینال داخلی به VS Code می‌سپارد.

| میانبر | عملکرد |
| --- | --- |
| Ctrl + T | جست‌وجوی نمادها در فضای کاری |
| Ctrl + Space | باز کردن فهرست IntelliSense در محل نشانگر |
| Ctrl + P | باز کردن فایل با جست‌وجوی نام |
| Ctrl + Shift + P | باز کردن فهرست فرمان‌ها |
| Ctrl + W | بستن تب فعال |
| Ctrl + Shift + T | باز کردن تب بسته‌شده |
| Ctrl + N | ساخت فایل جدید |
| Ctrl + O | باز کردن فایل |
| Ctrl + S | ذخیرهٔ فایل فعلی |
| Ctrl + B | نمایش یا مخفی کردن نوار کناری |
| Ctrl + I | نمایش پیشنهادها در ادیتور |
| Ctrl + F | جست‌وجو در ادیتور |
| Ctrl + Shift + F | جست‌وجو در فایل‌ها |
| Ctrl + / | تغییر وضعیت کامنت خط |
| Ctrl + K → Ctrl + D | فرمت کل فایل |
| Ctrl + K → Ctrl + C | کامنت کردن خطوط |
| Ctrl + D | تکثیر خط یا خطوط انتخاب‌شده در پایین |
| Ctrl + ↑ / ↓ | اسکرول یک خط بدون حرکت نشانگر |
| Ctrl + ← | حرکت یک کلمه به چپ |
| Ctrl + → | حرکت یک کلمه به راست |
| F12 | رفتن به تعریف |
| Ctrl + کلیک | رفتن به تعریف با موس خارجی A4Tech FB10C |
| Ctrl + چرخ موس | تغییر اندازهٔ متن ادیتور |
| Ctrl + Shift + B | بیلد ‎.NET‎ در Terminal مک با تسک سفارشی کاربر |
| F5 در ادیتور SQL | اجرای متن انتخاب‌شده با MSSQL. اگر چیزی انتخاب نشده باشد، کل اسکریپت اجرا می‌شود. |
| F5 خارج از SQL | شروع یا ادامهٔ دیباگ |
| Shift + F5 | پایان دیباگ |
| F9 | فعال یا غیرفعال کردن نقطهٔ توقف |
| Ctrl + ` | نمایش یا مخفی کردن ترمینال داخلی |
| Ctrl + Shift + ` | ساخت ترمینال جدید |
| Ctrl + V | چسباندن در ترمینال داخلی |
| Ctrl + Shift + C | کپی متن انتخاب‌شده در ترمینال داخلی |

تنظیمات محلی VS Code

با نصب C# و C# Dev Kit و MSSQL، این گزینه‌ها را در settings.json کاربر ادغام کنید.

{
  "editor.multiCursorModifier": "alt",
  "editor.mouseWheelZoom": true,
  "dotnet.automaticallySyncWithActiveItem": true,
  "csharp.debug.console": "externalTerminal",
  "terminal.external.osxExec": "Terminal.app"
}

Solution Explorer فایل فعال در سولوشن باز را دنبال می‌کند. در Karabiner گزینهٔ Modify events را برای موس خارجی فعال کنید و برای ترک‌پد داخلی خاموش بگذارید. فقط در VS Code با شناسهٔ com.microsoft.VSCode، قاعده را به موس با شناسهٔ سازندهٔ 2522 و محصول 41040 محدود کنید و ترکیب Control + button1 را به Command + button1 تبدیل کنید. با Alt + کلیک نشانگر دیگری اضافه می‌شود.

کی‌مپ مخزن این ورودی SQL را دارد. هنگام ادغام دستی، آن را بعد از میانبرهای دیباگ در keybindings.json قرار دهید تا فقط هنگام تمرکز روی ادیتور SQL اولویت داشته باشد.

{
  "key": "f5",
  "command": "mssql.runQuery",
  "when": "editorTextFocus && editorLangId == 'sql' && !notebookEditorFocused"
}

ترمینال جداگانهٔ ‎.NET‎ در macOS

برای نصب افزونهٔ محلی External .NET Terminal، از ریشهٔ مخزن این فرمان‌ها را اجرا کنید. پنجرهٔ VS Code را دوباره بارگذاری کنید و اگر مک درخواست کرد، اجازهٔ کنترل Terminal را به VS Code بدهید.

mkdir -p "$HOME/.vscode/extensions/local.dotnet-terminal-focus-1.0.0"
cp Source/ExternalDotnetTerminal/{package.json,extension.js} "$HOME/.vscode/extensions/local.dotnet-terminal-focus-1.0.0/"

در اجرای coreclr با گزینهٔ "console": "externalTerminal"، خود VS Code برنامه را اجرا می‌کند. افزونه تا ۱۵ ثانیه دنبال پنجره‌ای می‌گردد که نام فایل برنامه در عنوانش باشد. پنجره را یک‌بار به جلو می‌آورد و هر ۷۰۰ میلی‌ثانیه وضعیت نشست را از macOS می‌خواند. با بستن پنجره و تأیید Terminate، پس از پایان نشست، افزونه دستور توقف همان دیباگر را می‌فرستد. گزارش‌ها در Output → External .NET Terminal هستند.

برای API وب، فایل‌های نمونهٔ Settings/vscode/coreclr-example/ را در تنظیمات پوشهٔ .vscode پروژه ادغام کنید. نام MyApp، نسخهٔ net10.0 و نام پروفایل اجرا را با مقادیر پروژه جایگزین کنید. متغیرهای اختصاصی پروژه را در پروفایل محلی نگه دارید. تسک پیش از اجرا در صورت نیاز Terminal را بدون پنجرهٔ شِل راه‌اندازی می‌کند و سپس API را بیلد می‌کند. پیکربندی جدید را در Run and Debug انتخاب کنید و F5 را بزنید. بررسی کنید پس از بستن پنجرهٔ API پنجرهٔ خالی باقی نماند.

برای Ctrl + Shift + B، فایل Settings/vscode/dotnet-terminal-build.sh را در پوشهٔ User برنامه کپی کنید و تسک Settings/vscode/tasks.json را در tasks.json کاربر ادغام کنید. این تسک یک سولوشن در ریشه یا در نبود آن یک پروژه را بیلد می‌کند و خطاها را در Problems نشان می‌دهد. تسک پیش‌فرض فضای کاری ممکن است اولویت داشته باشد. برای اجرای مستقیم، از Tasks: Run Task گزینهٔ Build .NET in macOS Terminal را انتخاب کنید.

JetBrains Rider
---------------

کی‌مپ Visual Studio 2026 Shortcuts از Visual Studio 2022 ارث می‌برد. جدول همهٔ میانبرهای ثبت‌شده در فایل Settings/rider/keymaps/Visual Studio 2026 Shortcuts.xml را نشان می‌دهد. برای ترکیبی مثل Ctrl + K → W ابتدا Ctrl + K را بزنید و رها کنید، سپس W را بزنید.

| میانبر | عملکرد | Action ID |
| --- | --- | --- |
| Ctrl + Shift + B | ساخت کل سولوشن | BuildWholeSolutionAction |
| Ctrl + B | ساخت پروژهٔ فعلی | BuildCurrentProject |
| Ctrl + Pause, Ctrl + Break, Ctrl + Alt + Shift + F7 | لغو بیلد | CancelBuildAction |
| F5 | شروع دیباگ | Debug |
| F5 | ادامهٔ دیباگ پس از توقف موقت | Resume |
| Ctrl + F5 | اجرا بدون دیباگ | Run |
| Shift + F5 | پایان دیباگ | Stop |
| Ctrl + Shift + F5 | اجرای مجدد پیکربندی فعال | Rerun |
| Ctrl + Alt + Break | توقف موقت دیباگ | Pause |
| F10 | اجرای خط بدون ورود به تابع | StepOver |
| F11 | ورود به تابع | StepInto |
| Shift + F11 | خروج از تابع | StepOut |
| Ctrl + F10 | اجرا تا مکان نشانگر | RunToCursor |
| F9 | فعال یا غیرفعال کردن نقطهٔ توقف روی خط | ToggleLineBreakpoint |
| Ctrl + Alt + B | نمایش نقاط توقف | ViewBreakpoints |
| Shift + F9, Ctrl + Alt + Q | ارزیابی عبارت | EvaluateExpression |
| Ctrl + Alt + P | اتصال دیباگر به فرایند | XDebugger.AttachToProcess |
| Ctrl + → | رفتن به کلمهٔ بعدی | EditorNextWord |
| Ctrl + /, Ctrl + Alt + /, Ctrl + Alt + Num /, Ctrl + K → C, Ctrl + K → Ctrl + C, Ctrl + K → Ctrl + /, Ctrl + K → Ctrl + U | تغییر وضعیت کامنت خط | CommentByLineComment |
| Ctrl + K → W, Ctrl + K → Ctrl + W | باز کردن پنل نشانک‌ها | ActivateBookmarksToolWindow |

برای لغو بیلد، وقتی Rider برنامهٔ فعال است Ctrl + Pause را بزنید. Karabiner فقط در Rider ترکیب‌های Ctrl + Pause، Ctrl + Break و Ctrl + F15 را به Ctrl + Alt + Shift + F7 تبدیل می‌کند. مک ممکن است Pause را به‌صورت F15 دریافت کند. این تبدیل از تداخل با BetterDisplay جلوگیری می‌کند.

میانبر Ctrl + Shift + P از فرمان Pause آزاد شده است. کی‌مپ محلی میانبرهای ارثی BuildProject و RunAnything را حذف می‌کند.

میانبرهای ارث‌رسیده از Visual Studio 2022

| میانبر | عملکرد |
| --- | --- |
| F12 | رفتن به تعریف |
| Ctrl + T | جست‌وجوی سراسری |
| Ctrl + Q | جست‌وجوی فرمان |
| Ctrl + P | چاپ |

تغییر زبان کیبورد
----------------

Alt + Shift را بدون کلید سوم فشار دهید و رها کنید تا بین ABC و Persian–ISIRI 2901 جابه‌جا شوید. اگر کلید دیگری مثل F بزنید، میانبر Alt + Shift + F به کار خودش ادامه می‌دهد. بعد از افزودن هر دو زبان و فعال‌کردن قاعده در Karabiner، در System Settings → Keyboard → Keyboard Shortcuts → Input Sources تیک Select the previous input source را بردارید تا Ctrl + Space آزاد شود. گزینهٔ Select next source in Input menu را طبق تنظیم فعلی نگه دارید.

کیبورد فارسی
------------

در چیدمان Persian–ISIRI 2901 از کلیدهای فیزیکی زیر استفاده کنید. Karabiner تغییر ویرگول و گیومه را فقط برای این چیدمان اعمال می‌کند.

- Shift + T یا Shift + 7 برای ویرگول فارسی «،»
- Shift + ' کنار Enter برای گیومهٔ انگلیسی "
- Shift + S برای «ئ» مثل ریکوئست
- Shift + M برای «ء»
- Shift + N برای همزهٔ ترکیبی «ٔ»
- Shift + Space برای نیم‌فاصله

نصب
===

این مجموعه روی macOS 26 با پردازندهٔ Apple silicon استفاده شده است. WindowSwitcher به macOS 15 یا جدیدتر نیاز دارد. از حساب عادی خودتان استفاده کنید. اسکریپت برنامه‌ها را از سورس Swift می‌سازد و محلی امضا می‌کند.

۱. اگر لازم است ابزارهای خط فرمان Xcode را با xcode-select --install نصب کنید. نسخهٔ پایتون را با python3 --version بررسی کنید. Karabiner-Elements را از https://karabiner-elements.pqrs.org/ نصب و کیبورد خود را فعال کنید.

۲. ریپو را دریافت کنید و ساخت، امضا و فایل‌های LaunchAgent را بدون نصب بررسی کنید.

git clone https://github.com/meysambagheri96/shortcuts.git "$HOME/Documents/Shortcuts"
cd "$HOME/Documents/Shortcuts"
python3 install.py

۳. کارها را ذخیره کنید و Chrome، Rider و نسخه‌های در حال اجرای برنامه‌های کمکی را ببندید. در پوشهٔ ریپو اجرا کنید.

python3 install.py --apply

اسکریپت از فایل‌ها و تنظیمات مقصد در Backups/YYYY-MM-DD_HH-MM-SS بکاپ می‌گیرد، WindowSwitcher و FinderShortcutMini را نصب و هر دو LaunchAgent را ثبت می‌کند. تنظیمات بومی macOS، Chrome و پروفایل موجود Rider را هم اعمال می‌کند. اگر چند پروفایل Rider دارید، مسیر کامل پروفایل موردنظر را با --rider مشخص کنید. FinderShortcut قدیمی برای بازیابی نگهداری می‌شود و باید غیرفعال بماند.

۴. در System Settings → Privacy & Security برای هر دو برنامه مجوزهای Accessibility و Screen & System Audio Recording را فعال کنید. در صورت درخواست، دسترسی Automation به Finder را برای Mini بدهید. اگر مک خواست برنامه‌ها را دوباره اجرا کنید. هر دو هنگام ورود به حساب خودکار اجرا می‌شوند. اگر نسخهٔ تازه مجوز را از دست داد، ورودی قدیمی را حذف و فایل نصب‌شده را دوباره اضافه کنید.

۵. قواعد Karabiner را جداگانه نصب کنید. از ~/.config/karabiner/karabiner.json بکاپ بگیرید و فایل قابل انتقال را به پوشهٔ ورود قواعد کپی کنید.

mkdir -p "$HOME/.config/karabiner/assets/complex_modifications"
cp Settings/karabiner/shortcuts.json "$HOME/.config/karabiner/assets/complex_modifications/shortcuts.json"

در Karabiner-Elements → Complex Modifications → Add predefined rule هر دوازده گروه را یک بار در پروفایل فعال روشن کنید. قواعد تکراری متداخل را حذف کنید. فایل کامل Settings/karabiner/karabiner.json نمونهٔ تنظیمات وابسته به دستگاه مبدأ است.

۶. VS Code را جداگانه تنظیم کنید. اگر فایل‌های keybindings.json و settings.json در ~/Library/Application Support/Code/User/ وجود دارند، از آن‌ها بکاپ بگیرید. فایل Settings/vscode/keybindings.json را به همان پوشه کپی کنید و میانبرهای شخصی را در صورت نیاز ادغام کنید. گزینه‌های Settings/vscode/terminal-settings.json و Settings/vscode/editor-settings.json را در settings.json موجود ادغام کنید. Chrome و Rider را دوباره باز کنید. نام منوهای Chrome در تنظیمات ارائه‌شده انگلیسی است. برای Ctrl + Space هم کی‌مپ VS Code و هم قاعدهٔ آن در Karabiner را فعال کنید. در ادیتور C#، بعد از Console. فهرست را با Esc ببندید و Ctrl + Space را بزنید. باید همان فهرست اعضا دوباره باز شود.

بررسی و بازیابی
---------------

Alt + Tab را با دو پنجره، Win + → و سپس ↓، چسباندن با Ctrl + V و تاریخچه با Win + V را امتحان کنید. فایل‌های نصب‌شده در ~/Library/Application Support/Codex/ قرار دارند. مسیر دو برنامه WindowSwitcher/WindowSwitcher.app و FinderShortcutMini/FinderShortcutMini است. در هر پوشه فایل registration.log وجود دارد.

برای بازگرداندن تنظیمات، ابتدا بکاپ Karabiner مک مقصد را برگردانید. سپس برنامه‌ها را متوقف و اجرای خودکارشان را غیرفعال کنید.

for job in finder-shortcut-mini window-switcher; do
  label="gui/$(id -u)/com.local.codex.$job"
  launchctl disable "$label"
  launchctl bootout "$label"
done
osascript -e 'tell application id "com.local.codex.window-switcher" to quit'

بکاپ‌های محلی در Backups/YYYY-MM-DD_HH-MM-SS به وقت محلی مک مرتب می‌شوند. README.txt هر پوشه تغییر مربوط را توضیح می‌دهد. اگر دو بکاپ در یک ثانیه ایجاد شوند، به نام دوم میکروثانیه اضافه می‌شود. راهنمای نگهداری قواعد در Settings/README.md است. تنظیمات و فایل‌های ویرایشگر را از بکاپ‌های خودتان بازیابی کنید. Backups/2026-12-27_16-04-20/Mac-Shortcuts-Backup.zip نسخه‌های قبلی مک مبدأ را دارد. Mac-Shortcuts.md راهنمای فنی فارسی و تاریخچهٔ تنظیمات است. برای نصب با کمک ایجنت از PROMPT.md استفاده کنید.
