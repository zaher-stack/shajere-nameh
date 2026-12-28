# تنظیمات اتصال فریز‌شده — مرجع نسخهٔ 1.17.15

> این فایل **قرارداد اتصال** سیستم است. تنظیمات زیر روی گوشی واقعی،
> مرورگرهای PC و شبکه‌های مختلف با موفقیت تست شده‌اند و **نباید بدون
> دلیل، تست کامل و به‌روزرسانی همین سند تغییر کنند**.
> چک خودکار این قرارداد: `scripts/check-connection-config.py`
> (workflow ‏«Connection Config Guard» روی هر تغییر این فایل‌ها اجرا می‌شود).

## زنجیرهٔ اتصال (نحوهٔ کار فعلی)

1. برنامه/وب هنگام بالا آمدن، هر سه میزبان را **هم‌زمان** با `GET /health`
   ‏(timeout چهار ثانیه) پروب می‌کند (Happy Eyeballs)؛ **اولین پاسخ موفق**
   برنده است و بقیهٔ پروب‌ها رها می‌شوند (`raceProbeWinner` در
   `lib/net_resilience.dart` — race دستی با completer، چون `Future.any`
   خام نالِ سریعِ یک میزبان قطع را برنده می‌کند) و میزبان مقدم‌تر تا
   اختلاف ۲۵۰ms ترجیح دارد (`pickProbeWinner`) و در
   ‏`api_host_chosen_v1` ذخیره می‌شود. کش پروب هوشمند است: پس از موفقیت
   ۳۰۰ ثانیه، پس از ناکامی کامل ۵ ثانیه. تلاش مجدد WebSocket بک‌آف
   نمایی با jitter دارد (۲ تا سقف ۲۰ ثانیه، `reconnectBackoff`).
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
   پروب موازی Happy Eyeballs با timeout چهار ثانیه و race اولین موفقیت
   (`raceProbeWinner` در `net_resilience.dart`، پنجرهٔ grace ‏۲۵۰ms و
   قاعدهٔ `pickProbeWinner`)؛ کش پروب پس از موفقیت ۳۰۰ ثانیه و پس از
   ناکامی کامل ۵ ثانیه. بک‌آف تلاش مجدد WebSocket نمایی با jitter و سقف
   ۲۰ ثانیه (`reconnectBackoff`)؛ ریست شمارندهٔ بک‌آف فقط پس از ۳۰ ثانیه
   اتصال پایدار با فریم واقعی انجام می‌شود تا اتصالِ مدام قطع‌وصلی حلقه نزند.
   کلاینت HTTP در همهٔ صفحه‌ها `Net.client`
   مشترک است (`net_client.dart`) — ساخت `http.Client` تازه ممنوع.
   سرویس پس‌زمینهٔ اندروید (`keepalive_io.dart`) از میزبان برندهٔ ذخیره‌شده
   در `api_host_chosen_v1` پول می‌کند، نه از دامنهٔ ثابت.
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

9. **دانلود مقاوم دارایی‌های وب در برابر stall/چکهٔ تونل**: در
   `flutter-app/web/sw.js` تمام fetchهای دارایی (`fetchAssetSmart`) اول
   دانلود تکه‌ای با Range می‌کنند (تکه‌های ۱۲۸KB، هر تکه حداکثر ۴ تلاش با
   timeout جداگانه و درخواست `Accept-Encoding: identity`)؛ اگر سرور Range
   ندهد یا بایت‌ها فشرده (gzip/zstd/br/deflate) باشند و مرورگر نتواند بازشان
   کند (`canDecodeFormat`)، تکه‌ای همان تکهٔ اول قطع و دانلود جریانیِ
   پایش‌دار اجرا می‌شود (قطع پس از
   ۱۰ ثانیه بی‌بایتی یا چکهٔ کندتر از ۲۴KB/s، حداکثر ۳ تلاش، سقف تلاش
   ۹۰ ثانیه). precache از `install` حذف شده است: بوت وب (`web/index.html`)
   تا `controlling` شدن SW صبر می‌کند (با fallback ‏۴ ثانیه‌ای) و لود اول
   هم از مسیر تکه‌ای fetch handler می‌گذرد؛ هر دارایی دقیقاً یک بار
   دانلود و در کش runtime ذخیره می‌شود (دانلود دوبارهٔ باندل/موتور در
   precache روی تونل بد هم حجم اضافه بود هم با بوت رقابت می‌کرد).

10. **مسدودیت ورود با پروفایل افراد فوت‌شده**: سرور (`chat-server/server.js`)
   با دادهٔ شجرهٔ پارس‌شدهٔ خودش (`treeParsed`، فیلد `z==='1'`) در هر سه
   دروازهٔ ورود — صدور کد دعوت (`/api/invites/issue`)، مصرف کد
   (`/api/invites/redeem`) و صدور نشست احراز پله‌به‌پله
   (`/api/auth/session`) — شخص فوت‌شده را با `403 person_deceased` رد
   می‌کند و کد مربوط را باطل می‌کند؛ وقتی درخت لود شده باشد شخص ناشناس
   در شجره هم `person_not_found` می‌گیرد. `validateUserSession` نشست‌های
   موجودِ فوت‌شده‌ها را هم نامعتبر می‌کند. گاردهای کلاینت
   (`identity/wizard/gate/sheet`) فقط دفاع زودهنگام و تجربهٔ کاربری‌اند و
   مرجع، سرور است. علت: مسیر پله‌به‌پله قبلاً فقط سمت کلاینت تأیید
   می‌شد و `/api/auth/session` بدون احراز برای هر uid ـی از جمله
   فوت‌شده نشست صادر می‌کرد. علت: روی Lantern کامپیوتر وسط دانلود موتور چند مگابایتی
   جریان می‌ایستد یا به چکهٔ چند KB/s می‌افتد و صفحه دقیقه‌ها روی اسپلش
   می‌ماند (مشاهدهٔ زندهٔ ۲۷ دسامبر: دانلود `main.dart.js` ‏۳۱۹ ثانیه؛
   ۲۸ دسامبر: چکه‌ٔ ~۳KB/s و timeout روی هر سه میزبان)، درحالی‌که
   درخواست‌های کوچک روی همان تونل سالم‌اند (`/health` ‏۰٫۶ ثانیه) — پس
   تکه‌های کوچک راه عبورند. حذف این لایه یعنی برگشت آن هنگ‌ها.


11. **دیپلوی بدون قطعی** (سرور): دیپلوی خودکار فقط وقتی اجرا می‌شود که
    `server.js`/`package.json`/`schema.sql`/`Dockerfile` (بازسازی chat با
    graceful shutdown و `stop_grace_period: 8s` در compose، هندلر
    SIGTERM/SIGINT در `server.js` با بستن WSها با کد 1001)، یا
    `Caddyfile` (فقط `caddy reload`، هرگز recreate) یا
    `docker-compose.yml` (تنها مورد مجاز recreate کدی، برای volumeها)
    عوض شده باشد. `--force-recreate caddy` و `docker compose restart chat`
    در workflow دیپلوی **ممنوع**‌اند (هر deploy قبلاً سه بار همهٔ
    کاربران آنلاین را قطع می‌کرد). فایل‌های وب PWA روی volume بنام `pwa`
    در compose سوارند (`/srv/pwa`) تا recreate کدی وب را پاک نکند.
    علت: لاگ واقعی ۲۸ دسامبر — ۱۱ درخواست 502 پشت‌سرهم برای کاربر آنلاین
    وسط دیپلوی؛ سرور به SIGTERM جواب نمی‌داد و dockerd با force می‌کشتش.

12. **همگام‌سازی کم‌درخواست و CORS کش‌شونده**: وضعیت خوانده‌شدن وقتی WS
   وصل است فقط از `read_sync` روی WS می‌آید؛ کلاینت REST ‏`/api/read-state`
   را فقط وقتی WS قطع است و با کف ۱۲۰ ثانیه می‌فرستد (`Unread.syncFromServer`
   در `notif.dart`). سرور روی ‏`/api/tree/config` اگر بدنهٔ کانفیگ با قبلی
   یکسان باشد (`sameCfg` در `server.js`) درخت را refresh نمی‌کند و کلاینت
   `pushConfig` را فقط با تغییر اثر انگشت (`fe_cfg_hash` در
   `family_echo.dart`) می‌فرستد. preflightهای CORS با
   ‏`Access-Control-Max-Age: 86400` کش می‌شوند و پاسخ ‏`/api/tree/delta`
   سرور ‏`Cache-Control: no-store` دارد، پس URL ـهای delta ثابت‌اند و
   cache-buster روی آن‌ها ممنوع است (کش preflight مرورگر را بی‌اثر می‌کرد).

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

## انتشار اتمیک نسخه‌دار وب (افزوده‌شده در بازطراحی معماری)

- Caddy فقط از `/srv/pwa/current` سرو می‌دهد؛ `current` لینک نمادین به
  `releases/<version>` است و هنگام انتشار با یک `mv -Tf` (rename اتمیک)
  جابه‌جا می‌شود — دیگر کپی فایل‌به‌فایل داخل مسیر زنده وجود ندارد و
  کاربر هرگز `index.html` یک نسخه با `main.dart.js` نسخهٔ دیگر نمی‌گیرد.
- انتشار شامل: ساخت کامل نسخه → `SHA256SUMS.txt` و راستی‌آزمایی → لینک
  `canvaskit`/`icons`/`manifest` مشترک → فعال‌سازی → smoke test روی هر دو
  دامنه (`version.json` + وضعیت ۲۰۰ برای `main.dart.js` و `index.html`).
  شکست smoke یعنی بازگشت خودکار symlink به انتشار قبلی و fail شدن CI.
- سه انتشار اخیر نگه داشته می‌شوند؛ فایل‌های تخت قدیمی ریشهٔ حجم عمداً
  دست‌نخورده می‌مانند تا بازگشت اضطراری با برگرداندن `root` در Caddyfile
  به `/srv/pwa` همیشه ممکن باشد.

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
