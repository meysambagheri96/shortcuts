# میانبرهای مک

- [پرامپت انتقال به مک دیگر](PROMPT.md)
- [فهرست میانبرها و راهنمای فنی](Mac-Shortcuts.md)
- [سورس FinderShortcutMini](Source/FinderShortcutMini/main.swift) و [سورس WindowSwitcher](Source/WindowSwitcher/main.swift) همراه با فایل‌های Swift دیگر و Info.plist
- [برنامه‌های امضاشده](Apps/) و [فایل‌های اجرای خودکار در ورود به حساب](LaunchAgents/)
- [تنظیمات](Settings/) شامل macOS، Chrome، Rider، وضعیت افزونهٔ VS Code و نمونهٔ کیبورد XPG
- [بکاپ جامع](Backups/Mac-Shortcuts-Backup.zip) شامل تنظیمات اولیه، نسخه‌های قبلی و راهنمای بازیابی برای مک مبدأ

## انتقال

تمام پوشه را به Documents مک مقصد کپی کنید. در همان حساب کاربری و بدون sudo، با ابزارهای خط فرمان Xcode و Python 3 اجرا کنید.

```bash
cd "$HOME/Documents/Shortcuts"
python3 install.py
```

این دستور WindowSwitcher و FinderShortcutMini را از سورس در پوشهٔ موقت می‌سازد و امضا و فایل‌های LaunchAgent را بررسی می‌کند. پس از بررسی، Chrome و Rider و نسخه‌های قبلی دو برنامه را ببندید و روی مک مقصد اجرا کنید.

```bash
python3 install.py --apply
```

اگر چند پروفایل Rider وجود دارد، مسیر یکی را با `--rider` مشخص کنید. اسکریپت پیش از اعمال تغییرات، تنظیمات و فایل‌های موجود مقصد را در Backups/before-* ذخیره می‌کند. این بکاپ ممکن است شامل تنظیمات شخصی مقصد باشد. فایل‌های کامل تنظیمات مبدأ و اسکریپت بازیابی قدیمی فقط برای مراجعه هستند.

WindowSwitcher و FinderShortcutMini در ~/Library/Application Support/Codex نصب می‌شود. مجوزهای Accessibility و Screen & System Audio Recording را برای هر دو فعال کنید. FinderShortcut فقط برای بازیابی نگهداری شده و غیرفعال است.

Win + V برای تاریخچهٔ کلیپ‌بورد و Ctrl + V برای Paste است. در Finder، Ctrl + Shift + T پوشهٔ انتخاب‌شده را در Terminal باز می‌کند.

افزونهٔ VS Code با شناسهٔ ms-vscode.vs-keybindings جداگانه نصب می‌شود. در Rider وجود کی‌مپ پایهٔ Visual Studio 2022 را بررسی کنید. جهت‌دهی با Ctrl و Shift هم‌سمت در TextEdit تأیید شده است. پشتیبانی از آن در Chrome، Codex و Teams تأیید نشده است.

برای میانبرهای Karabiner-Elements، بخش ۲۶ راهنمای فنی را دنبال کنید. این مرحله جدا از install.py انجام می‌شود.

برای میانبرهای VS Code و Terminal بخش ۲۳ راهنمای فنی را ببینید. تنظیمات VS Code جدا از install.py اعمال می‌شود.
