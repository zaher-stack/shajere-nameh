# تنظیمات اتصال فریز‌شده — مرجع نسخهٔ 1.17.11

> این فایل **قرارداد اتصال** سیستم است. تنظیمات زیر روی گوشی واقعی،
> مرورگرهای PC و شبکه‌های مختلف با موفقیت تست شده‌اند و **نباید بدون
> دلیل، تست کامل و به‌روزرسانی همین سند تغییر کنند**.
> چک خودکار این قرارداد: `scripts/check-connection-config.py`
> (workflow ‏«Connection Config Guard» روی هر تغییر این فایل‌ها اجرا می‌شود).

## زنجیرهٔ اتصال (نحوهٔ کار فعلی)

1. برنامه/وب هنگام بالا آمدن، میزبان‌ها را **به‌ترتیب** با `GET /health`
   ‏(timeout سه ثانیه) پروب می‌کند؛ اولین میزبان سالم برنده است و در
   ‏`api_host_chosen_v1` ذخیره می‌شود (کش پروب: ۴۵ ثانیه).
   - روی وب: میزبانی که صفحه از آن باز شده اولویت دارد.
   - هنگام قطع‌وصلی WebSocket، ‏`refreshReachable()` پروب را از نو اجرا می‌کند.
2. API روی `https://<host>/api` و چت لحظه‌ای روی `wss://<host>/ws` همان میزبان است.
3. سرور: Caddy (روی شبکهٔ هاست) درخواست‌های `/api/*`، ‏`/ws`، ‏`/health`،
   ‏`/call` و `/appmeta/*` را به چت روی `127.0.0.1:8080` پروکسی می‌کند و
   بقیه را از `/srv/pwa` سرو می‌کند. Postgres فقط داخل شبکهٔ Docker است.

## اینواریانت‌های فریز‌شده (مطابق شماره، در گارد چک می‌شوند)

1. **میزبان‌ها و ترتیب آن‌ها** (`flutter-app/lib/chat_transport.dart`):
   `shajare.payeshschool.ir` ← `bagzadeh.payeshschool.ir` ← `85.133.145.228`
   (IP همیشه **آخر** است؛ مسیر بدون دامنه و بدون وابستگی DNS/SNI دامنه).
2. **گواهی‌ها** (`chat-server/Caddyfile`): هر سه نام در یک site block با
   issuer عمومی Let's Encrypt ‏(`dir https://acme-v02.api.letsencrypt.org/directory`)
   و پروفایل **`shortlived`** (بدون خط تیره!). گواهی IP شش‌روزه است و
   CertMagic آن را خودکار تمدید می‌کند.
3. **شبکهٔ Caddy**: ‏`network_mode: host` در `docker-compose.yml`.
   علت: مرورگرها برای IP literal هدر SNI نمی‌فرستند؛ CertMagic در نبود
   SNI از IP مقصد (LocalAddr) گواهی را پیدا می‌کند و NAT در حالت bridge
   این IP را پنهان می‌کرد و handshake قطع می‌شد.
4. **آپ‌استریم چت**: در Caddyfile فقط `reverse_proxy 127.0.0.1:8080`
   (پنج handle)؛ هرگز `chat:8080` (در host mode، DNS اسم سرویس نیست).
   در compose چت فقط روی loopback منتشر می‌شود: `"127.0.0.1:8080:8080"`.
5. **ایمیج Caddy پین‌شده**: ‏`caddy:2.11.9-alpine` (تست‌شده با صدور
   گواهی IP از LE) — تگ شناور `2-alpine` ممنوع.
6. **بررسی نسخه از IP**: ‏`kIpVersionUrl` در `flutter-app/lib/updater.dart`
   باید `https://85.133.145.228/appmeta/version.json` باشد.
7. **دانلود موازی شجره** (`flutter-app/lib/family_echo.dart`): تکه‌های
   ۳۲KB با پنجرهٔ ۴تایی هم‌زمان (`Future.wait`) و append ترتیبی؛
   resume و کنترل نسخه روی سرور حفظ می‌شود. برگشت به دانلود ترتیبی ممنوع.

8. **لایهٔ کوکی نشست (ماندگاری ورود روی وب/آیفون)**: سرور روی لاگین موفق و
   بررسی موفق نشست (`/api/auth/session`، ‏`/api/invites/redeem`،
   ‏`/api/auth/session/check`) کوکی `bzb_session` با مقدار `uid:token`، عمر
   ۹۰ روز، ‏`SameSite=Lax; Secure` ست می‌کند (روی زیردامنه‌ها با
   ‏`Domain=.payeshschool.ir`)، هنگام خروج آن را پاک می‌کند و
   `extractSessionToken` در نبود هدر از کوکی می‌خواند. کلاینت وب در
   `session.dart` همین کوکی را آینه می‌کند، هنگام `load()` از آن بازیابی
   می‌کند و با `navigator.storage.persist()` ذخیرهٔ پایدار می‌خواهد
   (`session_cookie*.dart`). حذف هر بخشی از این لایه یعنی برگشت «خروج از
   پروفایل روی آیفون» (جدایی حافظهٔ PWA از سافاری + پاک‌سازی هفت‌روزهٔ
   ITP در تب سافاری + پاک‌سازی فشار حافظه).

## هشدارهای تاریخی (این‌ها را دوباره خراب نکنید)

- نام پروفایل در متادیتای ACME ‏Let's Encrypt مقدار `shortlived` است؛
  نوشتن `short-lived` خطای «unknown profile» می‌دهد و نوشتن هیچ
  پروفایلی خطای `rejectedIdentifier` برای IP می‌دهد.
- گواهی پیش‌فرض Caddy برای IP از CA داخلی خودش است و هیچ مرورگر/گوشی‌ای
  قبولش نمی‌کند؛ issuer باید صریحاً ACME عمومی باشد (بند ۲).
- حذف IP از `candidateHosts` یعنی برگشت مشکل گوشی واقعی با Lantern
  (reset شدن هر دو دامنه در مسیر VPN گوشی) — روی شبکهٔ مستقیم شاید
  دیده نشود، پس تست فقط روی شبکهٔ مستقیم کافی نیست.
- روی PC توسعه/تست، Lantern را خاموش نکنید (bridge اتصال ابزار قطع می‌شود).

## اگر «Connection Config Guard» قرمز شد

یعنی یکی از بندهای بالا تغییر کرده است. یا تغییر را برگردانید، یا اگر
تغییر عمدی و تست‌شده است: این سند + اسکریپت گارد را در همان کامیت
به‌روز کنید — وگرنه تغییر merge/deploy نشود.

## تست زندهٔ سریع (بعد از هر دیپلوی سرور)

```bash
# از هر شبکه‌ای (گواهی باید معتبر باشد، بدون -k):
curl -s https://85.133.145.228/health
curl -s https://shajare.payeshschool.ir/health
curl -s https://bagzadeh.payeshschool.ir/health
```
و روی خود هاست سرور، handshake بدون SNI (شبیه‌سازی مرورگر):
```bash
echo | openssl s_client -connect 85.133.145.228:443 -brief   # باید ESTABLISHED و Verification: OK باشد
```
