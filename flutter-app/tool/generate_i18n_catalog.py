#!/usr/bin/env python3
"""Generate lib/i18n_strings.dart from the approved Persian->Sorani equivalents.

Inputs (approved translation workspace artifacts):
  - uniq strings:  /tmp/uniq.json  (extracted Persian literals, first-occurrence order)
  - sorani parts:  /home/user/.trans_parts/part*.tsv  (index<TAB>Sorani)
Overrides via env: UNIQ_JSON, TRANS_PARTS_GLOB.
Output: flutter-app/lib/i18n_strings.dart  (kCkbStrings: fa template -> ckb template)

Interpolations ${expr} / $var are converted to positional {0},{1},... in both
sides (order preserved). RegExp-pattern entries are excluded (technical).
"""
import glob, io, json, os, re, sys

TOKEN_RE = re.compile(r'\$\{[^}]*\}|\$[A-Za-z_][A-Za-z0-9_]*(?:\.[A-Za-z_][A-Za-z0-9_]*)*')

EXTRA = {
    'بگ‌زاده‌های بانه': 'بێگزادەکانی بانە',
    'زبان و تقویم': 'زمان و ساڵنامە',
    'زبان برنامه': 'زمانی بەرنامە',
    'تقویم تاریخ‌ها': 'ساڵنامەی ڕێکەوتەکان',
    'شمسی': 'شەمسی',
    'میلادی': 'زایینی',
    'فارسی': 'فارسی',
    'کوردیی ناوەندی': 'کوردیی ناوەندی',
    'پیش‌فرض بر اساس زبان است و می‌توانید جدا تغییر دهید.': 'بنەڕەت بەپێی زمانە و دەتوانیت بە جیا بیگۆڕیت.',
    'تغییر زبان یا تقویم، فوراً روی همهٔ برنامه اعمال می‌شود.': 'گۆڕینی زمان یان ساڵنامە، دەستبەجێ لەسەر هەموو بەرنامە جێبەجێ دەبێت.',
    'بازگشت از تلگرام مستقیم‌تر شد': 'گەڕانەوە لە تێلێگرام ڕاستەوخۆتر بوو',
    'با لمس دکمهٔ ادامه در ربات تلگرام، لینک بازگشت مستقیم برنامه را باز می‌کند و ورود کامل می‌شود.': 'بە کرتانی دوگمەی بەردەوامبوون لە ڕوبۆتی تێلێگرام، لینکی گەڕانەوە ڕاستەوخۆ بەرنامەکە دەکاتەوە و چوونە ژوورەوە تەواو دەبێت.',
    'بررسی عضویت طایفه در ورود با تلگرام با دروازهٔ ورود معمولی برنامه یکسان شد.': 'پشکنینی ئەندامێتیی ھۆز لە چوونە ژووری تێلێگرامدا لەگەڵ دەروازەی ئاسایی بەرنامەکەدا یەکسان کرا.',
    'پیش‌شماره': 'پێش ژمارە',
    'ایران': 'ئێران',
    'عراق': 'عێراق',
    'انتخاب کشور': 'ھەڵبژاردنی وڵات',
    'ارتباط با مدیر برای ثبت شماره': 'پەیوەندی لەگەڵ بەڕێوەبەر بۆ تۆمارکردنی ژمارە',
    'شماره موبایل معتبر نیست.': 'ژمارەی مۆبایل دروست نییە.',
    'ورود با تلگرام کامل‌تر شد': 'چوونە ژوورەوە بە تێلێگرام تەواوتر بوو',
    'شماره را با پیش‌شمارهٔ ایران یا عراق وارد کنید.': 'ژمارەکە بە پێش ژمارەی ئێران یان عێراق بنووسە.',
    'بعدی': 'دواتر',
    'کشور': 'وڵات',
    'پیام خصوصی': 'پەیامی تایبەت',
    'اطلاعیه\u200cها': 'راگەیاندنەکان',
    'فایل فرستاد': 'فایلێکی نارد',
    'شماره تلفن شما': 'ژمارەی تەلەفۆنەکەت',
    'ورود با کد QR': 'چوونەژوورەوە بە کۆدی QR',
    'کشور خود را تأیید کنید و شماره تلفنتان را وارد کنید.': 'وڵاتەکەت دەستنیشان بکە و ژمارەی تەلەفۆنەکەت بنووسە.',
    'برای ورود، این کد را با تلگرام یک گوشی دیگر اسکن کنید.': 'بۆ چوونەژوورەوە، ئەم کۆدە بە تێلێگرامی مۆبایلێکی تر سکان بکە.',
    'باز کردن تلگرام': 'کردنەوەی تێلێگرام',
    'بازگشت و جستجو و اعلان\u200cها بهتر شد': 'گەڕانەوە و گەڕان و ئاگادارکردنەوەکان باشتر بوون',
    'دکمهٔ برگشت حالا در همهٔ بخش\u200cها — از جمله پنل مدیریت — دقیقاً یک گام به صفحهٔ قبلی برمی\u200cگردد، نه اینکه به خانه بپرد.': 'دوگمەی گەڕانەوە ئێستا لە هەموو بەشەکاندا — لەوانە پانێلی بەڕێوەبەرایەتی — دەستبەجێ یەک هەنگاو دەگەڕێتەوە بۆ پەڕەی پێشوو، نەک بۆ ماڵەوە.',
    'در کانال\u200cها و گروه\u200cها نام و عکس فرستنده دیده می\u200cشود؛ با لمس آن مستقیم وارد گفتگوی خصوصی با او می\u200cشوید و از بالای همان گفتگو پروفایلش باز می\u200cشود.': 'لە کەناڵ و گرووپەکاندا ناو و وێنەی نێرەر دەبینرێت؛ بە لمسکردنی دەستبەجێ دەچیتە ناو گفتوگۆی تایبەت لەگەڵیدا و لە سەرەوەی هەمان گفتوگۆ پرۆفایلەکەی دەکرێتەوە.',
    'جستجو حالا نزدیک\u200cترین نتیجه\u200cها را اول نشان می\u200cدهد و متن جستجو بعد از برگشت از پروفایل هم می\u200cماند.': 'گەڕان ئێستا نزیکترین ئەنجامەکان یەکەم دەهێنێت و دەقی گەڕان دوای گەڕانەوە لە پرۆفایل دەمێنێتەوە.',
    'اعلان\u200cها پیام\u200cهای پشت\u200cسرهم هر فرستنده را زیر هم نشان می\u200cدهند و با لمس اعلان مستقیم همان گفتگو باز می\u200cشود.': 'ئاگادارکردنەوەکان نامەکانی نێرەرێک بە دوای یەکتردا لەژێر یەکتر دەهێنن و بە لمسکردنی ئاگادارکردنەوە هەمان گفتوگۆ دەستبەجێ دەکرێتەوە.',
    'نسخهٔ وب پس از نصب، همهٔ فایل\u200cها را یک بار دانلود و نگه می\u200cدارد؛ ورودهای بعدی خیلی سریع\u200cتر و بدون دانلود تکراری\u200cاند و بعد از به\u200cروزرسانی هم به\u200cروز می\u200cشود.': 'وەشانی وێب دوای دامەزراندن، هەموو فایلەکان یەک جار دایده\u200cگرێت و دەیهێڵێتەوە؛ چوونەژوورەوەکانی دواتر زۆر خێراترن و بەبێ داگرتنی دووبارە و دوای نوێکردنەوەش نوێ دەبێتەوە.',
    'صفحهٔ ورود با تلگرام ساده\u200cتر و شبیه تلگرام شد؛ ورود با کد QR هم اضافه شد.': 'پەڕەی چوونەژوورەوە بە تێلێگرام سادەتر و لە شێوەی تێلێگرام بوو؛ چوونەژوورەوە بە کۆدی QRی تێبەدەکرا.',
}

def dart_decode(s):
    out, i = [], 0
    while i < len(s):
        c = s[i]
        if c == '\\' and i + 1 < len(s):
            n = s[i + 1]
            simple = {'n': '\n', 'r': '\r', 't': '\t', '\\': '\\', "'": "'", '"': '"', '$': '$'}
            if n in simple:
                out.append(simple[n]); i += 2; continue
            if n == 'u' and i + 2 < len(s) and s[i + 2] == '{':
                j = s.find('}', i + 3)
                if j > 0:
                    out.append(chr(int(s[i + 3:j], 16))); i = j + 1; continue
            if n == 'u' and i + 5 < len(s):
                try:
                    out.append(chr(int(s[i + 2:i + 6], 16))); i += 6; continue
                except ValueError:
                    pass
            out.append(c); i += 1; continue
        out.append(c); i += 1
    return ''.join(out)

def parametrize(raw):
    # sequential positional replacement
    counter = [0]
    def repl(m):
        k = counter[0]; counter[0] += 1
        return '{%d}' % k
    templ = TOKEN_RE.sub(repl, raw)
    return dart_decode(templ), counter[0]


# HAND-ADDITIONS (merged adjacent-literal keys, keep on regeneration):
#   "نسخهٔ فعلی: {0} — ... کرده‌ایم."  (changelog.dart header)
#   "آخرین انتشار: {0}:{1} — {2}"      (security_settings.dart statusText)

def main():
    uniq_path = os.environ.get('UNIQ_JSON', '/tmp/uniq.json')
    parts_glob = os.environ.get('TRANS_PARTS_GLOB', '/home/user/.trans_parts/part*.tsv')
    u = json.load(io.open(uniq_path, encoding='utf-8'))
    sor = {}
    for p in sorted(glob.glob(parts_glob), key=lambda x: int(re.search(r'\d+', x.split('/')[-1]).group())):
        for ln in io.open(p, encoding='utf-8').read().split('\n'):
            if ln.strip():
                n, rest = ln.split('\t', 1); sor[int(n)] = rest
    assert len(sor) == len(u), (len(sor), len(u))
    catalog, conflicts, skipped = {}, 0, []
    for i, x in enumerate(u, 1):
        if x.get('pattern'):
            skipped.append(i); continue
        fa_t, na = parametrize(x['fa'])
        ck_t, nb = parametrize(sor[i])
        assert na == nb, (i, na, nb, x['fa'][:80])
        if fa_t in catalog and catalog[fa_t] != ck_t:
            conflicts += 1
            print(f'CONFLICT idx={i} fa_template={fa_t[:60]!r}', file=sys.stderr)
            continue
        catalog[fa_t] = ck_t
    for k, v in EXTRA.items():
        if k in catalog and catalog[k] != v:
            print(f'EXTRA differs for {k!r}: catalog={catalog[k]!r} extra={v!r}', file=sys.stderr)
        catalog.setdefault(k, v)
    out_path = os.path.join(os.path.dirname(__file__), '..', 'lib', 'i18n_strings.dart')
    lines = [
        '// GENERATED by tool/generate_i18n_catalog.py — do not edit by hand.',
        '// Persian template -> Kurdish Sorani template. Placeholders are positional: {0}, {1}, ...',
        '// RegExp-pattern strings are intentionally excluded (technical, never translated).',
        'const Map<String, String> kCkbStrings = {',
    ]
    for k in catalog:
        lines.append('  %s: %s,' % (json.dumps(k, ensure_ascii=False), json.dumps(catalog[k], ensure_ascii=False)))
    lines.append('};')
    io.open(out_path, 'w', encoding='utf-8').write('\n'.join(lines) + '\n')
    print(f'entries={len(catalog)} conflicts={conflicts} skipped_patterns={skipped}')
    print(f'present تنظیمات: {"تنظیمات" in catalog} -> {catalog.get("تنظیمات")!r}')
    print(f'present بگ‌زاده‌های بانه: {"بگ‌زاده‌های بانه" in catalog}')
    # sample interpolated
    for k, v in list(catalog.items()):
        if '{0}' in k:
            print('sample interp:', k[:70], '=>', v[:70]); break

if __name__ == '__main__':
    main()
