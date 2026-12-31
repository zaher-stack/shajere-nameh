import 'package:flutter/material.dart';
import '../theme.dart';
import 'updater.dart';

/// خلاصهٔ تغییرات هر نسخه؛ بعد از هر انتشار اینجا اضافه می‌شود
/// تا کاربر بداند چه چیزی عوض شده و چه پیشرفتی کرده است.
const List<Map<String, dynamic>> kChangelog = [
  {
    'version': '1.17.30',
    'date': '۱۴۰۵/۱۰/۱۱',
    'title': 'رفع تماس، رفع پیام صوتی بی‌صدا، کاهش ترافیک پس‌زمینه',
    'items': [
      'رفع اشکال تماس: دکمه‌های تماس صوتی/تصویری حالا درست صفحهٔ تماس را باز می‌کنند (سرویس‌ورکر دیگر مسیر call را با پوستهٔ برنامه اشتباه نمی‌گیرد) و صفحهٔ تماس به‌روز روی سرور نصب شد.',
      'ترافیک تماس: تماس‌ها اول از STUN/TURN رایگان خارجی می‌گذرد و فقط در صورت اجبار از سرور خودمان رد می‌شود.',
      'رفع پیام صوتی بی‌صدا: ضبط وب روی مسیر پایدار webm/opus انجام می‌شود و اگر میکروفون واقعاً صدا نگیرد، برنامه به‌جای ارسال فایل بی‌صدا هشدار درست نشان می‌دهد.',
      'پیام‌های صوتی بسیار کم‌حجم‌تر شدند (حدود ۲۰kbps) بدون افت محسوس کیفیت صدا — در وب و اندروید.',
      'ترافیک پس‌زمینه: وقتی اتصال لحظه‌ای قطع است، همگام‌سازی دوره‌ای از هر ۱۲ ثانیه به ۶۰ ثانیه محدود شد.',
    ],
  },
  {
    'version': '1.17.29',
    'date': '۱۴۰۵/۱۱/۰۲',
    'title': 'روانی‌سازی، حفظ متن سرچ، شناسایی نسخه و آپدیت خودکار وب',
    'items': [
      'روانی‌سازی برنامه: محاسبه‌های پرهزینه‌ی شجره‌شناسی پروفایل فقط یک بار انجام می‌شود و لایه‌های staking با RepaintBoundary جدا می‌شوند تا لج نخورد.',
      'حفظ متن سرچ: هنگام ورود به پروفایل و برگشتن به صفحه‌ی جستجو، متن و نتایج سرچ قبلی پاک نمی‌شود (فقط هنگام رفتن به تب دیگر پاک می‌شود).',
      'تشخیص نسخه جدید: برنامه از سرور ورژن جدید را بررسی می‌کند و در صورت وجود، بسته آپدیت را از گیت‌هاب دانلود می‌کند.',
      'آپدیت خودکار وب: کش service worker و ریلودِ روان هنگام پیدا کردن نسخه جدید.',
      'نسخه وب و اندروید با 1.17.29 منتشر می‌شود.',
    ],
  },
  {
    'version': '1.17.28',
    'date': '۱۴۰۵/۱۱/۰۱',
    'title': 'رفع باگ صوت ریپلی، گفت‌وگو از منو و آپدیت خودکار وب',
    'items': [
      'رفع باگ پیام صوتی: صدای خود کاربر عندما ریپلی صدا داده می‌شود (bytes ذخیره‌شده مستقیم در وب و محلی بازی می‌شود).',
      'رفع باگ گفت‌وگو از منو: زدن «گفت‌وگو» در منو کاربر مستقیم وارد صفحه گفت‌وگو می‌شود (fallback push اضافه شد).',
      'رفع باگ سیگنال گفت‌وگو: pendingDmUid در initState تصمیم‌گرفته می‌شود و گفت‌وگو باز می‌شود.',
      'رفع باگ آپدیت وب: service worker cache new/correct busting و بررسی ورژن سریع در هر ورود.',
      'نسخه وب و اندروید با 1.17.28 منتشر می‌شود.',
    ],
  },
  {
    'version': '1.17.27',
    'date': '۱۴۰۵/۱۰/۳۰',
    'title': 'ترتیب پروفایل، نقطه اشتراک، اتصال و رفع باگ‌ها',
    'items': [
      'ترتیب پروفایل: اول توضیحات نوشتاری، بعد اعضای خانواده، بعد نقطه اشتراک‌ها، بعد عمو/عمه/خاله/دایی.',
      'نقطه اشتراک با اولویت درجه (نزدیک‌تر أول) و در درجه یک پدری بر مادری ارجح؛ همه نقاط اشتراک همیشه در صفحه دیده می‌شود.',
      'متن «نسل شما تا میرمحمد خان» و رنگ‌آمیزی نسل‌ها در آمار.',
      'عدد «کل افراد دارای نسل» بر اساس نوه‌های میرمحمد خان.',
      'چراغ اتصال در گفت‌وگو: قرمز در قطع، blinking در حال اتصال.',
      '«دیدین پروفایل اون» به جای «جدّ این شاخه» در آمار شاخه‌ها.',
      'عکس پروفایل کم‌حجم روی پروفایل؛ نمایش بزرگ با زدن عکس.',
      'متن سرچ پس از ورود و برگشتن به سرچ حفظ می‌شود.',
      'رفع باگ‌های قبلی: مدل دقیق دستگاه و کلیک وارد پروفایل در SessionsTab.',
      'نسخه وب و اندروید با 1.17.27 منتشر می‌شود.',
    ],
  },
  {
    'version': '1.17.26',
    'date': '۱۴۰۵/۱۰/۲۹',
    'title': 'اصلاح نسخه و ساخت APK جدید',
    'items': [
      'کلاینت API روی اندروید با HTTP/2 و persistent connection و pool اتصال (حداکثر ۸ اتصال به هر میزبان) کار می‌کند تا دوباره ساختن دست‌واصلة TCP+TLS لازم نشود و بارگذاری روی VPN با RTT بالا سریع‌تر می‌شود.',
      'اگر درخواستی خطا یا پاسخ ۵xx/۴۰۸/۴۲۹ برگردد، خودکار با backoff نمایی و jitter (۵۰۰ms تا سقف ۳ ثانیه) تکرار می‌شود، اما timeout کوتاه (۱۰ ثانیه) حفظ می‌شود تا در شبکهٔ قطع کاربر معطل نماند.',
      'خطاهای ۴xx (مثل پاک‌سازی نشست) دیگر تکرار نمی‌شوند تا بار اضافه بر سرِ سرور نزند.',
      'نسخه وب و اندروید با همان 1.17.26 منتشر می‌شود.',
    ],
  },
  {
    'version': '1.17.25',
    'date': '۱۴۰۵/۱۰/۲۹',
    'title': 'پایداری اتصال و بازسازی APK با نسخه جدید',
    'items': [
      'کلاینت API روی اندروید با HTTP/2 و persistent connection و pool اتصال (حداکثر ۸ اتصال به هر میزبان) کار می‌کند تا دوباره ساختن دست‌واصلة TCP+TLS لازم نشود و بارگذاری روی VPN با RTT بالا سریع‌تر می‌شود.',
      'اگر درخواستی خطا یا پاسخ ۵xx/۴۰۸/۴۲۹ برگردد، خودکار با backoff نمایی و jitter (۵۰۰ms تا سقف ۳ ثانیه) تکرار می‌شود، اما timeout کوتاه (۱۰ ثانیه) حفظ می‌شود تا در شبکهٔ قطع کاربر معطل نماند.',
      'خطاهای ۴xx (مثل پاک‌سازی نشست) دیگر تکرار نمی‌شوند تا بار اضافه بر سرِ سرور نزند.',
      'نسخه وب و اندروید با همان 1.17.25 منتشر می‌شود.',
    ],
  },
  {
    'version': '1.17.24',
    'date': '۱۴۰۵/۱۰/۲۹',
    'title': 'پایداری بیشتر اتصال و سریع‌تر برخورد با خطا (بدون معطل ماندن کاربر)',
    'items': [
      'کلاینت API روی اندروید با HTTP/2 و persistent connection و pool اتصال (حداکثر ۸ اتصال به هر میزبان) کار می‌کند تا دوباره ساختن دست‌واصلة TCP+TLS لازم نشود و بارگذاری روی VPN با RTT بالا سریع‌تر می‌شود.',
      'اگر درخواستی خطا یا پاسخ ۵xx/۴۰۸/۴۲۹ برگردد، خودکار با backoff نمایی و jitter (۵۰۰ms تا سقف ۳ ثانیه) تکرار می‌شود، اما timeout کوتاه (۱۰ ثانیه) حفظ می‌شود تا در شبکهٔ قطع کاربر معطل نماند.',
      'خطاهای ۴xx (مثل پاک‌سازی نشست) دیگر تکرار نمی‌شوند تا بار اضافه بر سرِ سرور نزند.',
    ],
  },
];

class ChangelogScreen extends StatelessWidget {
  const ChangelogScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('📜 تغییرات نسخه'),
        backgroundColor: Brand.teal,
        foregroundColor: Colors.white,
      ),
      body: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Brand.teal.withOpacity(0.08),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              'نسخهٔ فعلی: ${Updater.currentAppVersion} — بعد از هر به‌روزرسانی، خلاصهٔ '
              'تغییرات اینجا اضافه می‌شود تا بدانید چه پیشرفتی کرده‌ایم.',
              style: const TextStyle(fontSize: 12.5, height: 1.7),
            ),
          ),
          const SizedBox(height: 10),
          ...kChangelog.map((e) {
            final items = (e['items'] as List).cast<String>();
            return Card(
              margin: const EdgeInsets.only(bottom: 10),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14)),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(
                            color: Brand.navy,
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Text('نسخه ${e['version']}',
                              style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold)),
                        ),
                        const SizedBox(width: 8),
                        Text('${e['date']}',
                            style: TextStyle(
                                fontSize: 11.5, color: Colors.grey[600])),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text('${e['title']}',
                        style: const TextStyle(
                            fontSize: 14, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 6),
                    ...items.map((it) => Padding(
                          padding: const EdgeInsets.only(bottom: 4),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text('• ', style: TextStyle(fontSize: 13)),
                              Expanded(
                                  child: Text(it,
                                      style: const TextStyle(
                                          fontSize: 12.5, height: 1.6))),
                            ],
                          ),
                        )),
                  ],
                ),
              ),
            );
          }),
        ],
      ),
    );
  }
}
