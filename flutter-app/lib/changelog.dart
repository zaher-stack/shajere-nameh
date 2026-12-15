import 'package:flutter/material.dart';
import '../theme.dart';

/// نسخهٔ جاری برنامه — با pubspec.yaml هماهنگ نگه داشته می‌شود.
const String kCurrentVersion = '1.16.7';

/// خلاصهٔ تغییرات هر نسخه؛ بعد از هر انتشار اینجا اضافه می‌شود
/// تا کاربر بداند چه چیزی عوض شده و چه پیشرفتی کرده است.
const List<Map<String, dynamic>> kChangelog = [
  {
    'version': '1.16.7',
    'date': '۱۴۰۵/۰۹/۲۰',
    'title': 'پایداری چارت در صفحه‌های کوچک',
    'items': [
      'چیدمان نوار ابزار چارت در صفحه‌های باریک بدون سرریز نمایش داده می‌شود',
      'پس از انتخاب فرد از جست‌وجو، صفحه‌کلید بسته می‌شود و نمودار روی او متمرکز می‌ماند',
      'حریم خصوصی جست‌وجو حفظ شد: بستگان عادی تا درجهٔ چهار و اجداد مستقیم دور فقط با نام',
    ],
  },
  {
    'version': '1.16.6',
    'date': '۱۴۰۵/۰۹/۲۰',
    'title': 'پایداری چارت و بازگشت مصاحبه',
    'items': [
      'آزمون‌های چارت، حریم خصوصی جست‌وجو، خروجی PNG/PDF و پیش‌نویس مشترک گسترش یافت',
      'بازگشت از مصاحبهٔ آغازشده از چارت، چارت را باز می‌کند و پیش‌نویس مشترک را حفظ می‌کند',
      'جست‌وجوی اجداد دور فقط نام نمایشی را می‌سنجد؛ شاخه‌های جانبی بیرون از درجهٔ چهار پنهان می‌مانند',
      'گزارش تغییر دادهٔ Family Echo را مستقیم ویرایش نمی‌کند؛ شاخهٔ نامعلوم نیز گزارش ساختگی ایجاد نمی‌کند',
    ],
  },
  {
    'version': '1.16.5',
    'date': '۱۴۰۵/۰۹/۲۰',
    'title': 'چارت شجره‌نامه و کنترل حریم خصوصی',
    'items': [
      'چارت تعاملی خانواده، شجرهٔ پدری و مادری با جست‌وجو، جابه‌جایی، بزرگ‌نمایی و انتخاب نسل‌های نمایشی',
      'پیش‌نویس چارت و مصاحبه مشترک است؛ اصلاح‌ها برای بررسی مدیر گزارش می‌شوند و دادهٔ Family Echo مستقیم تغییر نمی‌کند',
      'شاخه‌های تکمیل‌شده، در انتظار و نامعلوم با رنگ جدا نمایش داده می‌شوند؛ جایگاه خالی برای افزودن یا «نمی‌دانم» قابل انتخاب است',
      'خروجی چارت انتخاب‌شده به تصویر PNG و PDF، با امکان اشتراک یا ذخیره برای چاپ',
      'اجداد مستقیم پس از درجهٔ چهار فقط با نام و پیوند والدین ادامه می‌یابند؛ شاخه‌های جانبی بیرون از محدوده پنهان می‌مانند',
    ],
  },
  {
    'version': '1.16.4',
    'date': '۱۴۰۵/۰۹/۲۰',
    'title': 'اصلاح جایگاه گفتگو و جستجو',
    'items': [
      'تب‌های گفتگو و جستجو اکنون صفحهٔ درست خود را باز می‌کنند؛ ترتیب خانه، گفتگو، جستجو، شجره‌نامه و بیشتر ثابت است',
    ],
  },
  {
    'version': '1.16.3',
    'date': '۱۴۰۵/۰۹/۱۹',
    'title': 'شجره‌نامهٔ تعاملی و سرعت بی‌سابقه',
    'items': [
      'مصاحبهٔ قدم‌به‌قدم شجره‌نامه: پرسش هوشمند نسل‌ها با تأیید/رد نام‌های موجود در شجره',
      'تب «شجره‌نامه» جایگاه «نسبت» را می‌گیرد؛ پس از تکمیل، «نسبت» بازمی‌گردد (با جشن گل و ترقه)',
      'گزارش خودکار فقط برای مغایرت‌ها و اسم‌های تازه — لحظهٔ بسته شدن هر شاخه — برای مدیر',
      'پنل مدیر: تب «مغایرت‌ها» با گروه‌بندی هر شخص و نمایش شاخه‌های اطراف او',
      'پرکردن اجباری اطلاعات در بار اول حذف شد',
      'سرعت چت: بارگذاری هم‌زمان کش و شبکه، ارسال فوری پیام، به‌روزرسانی هر ۸ ثانیه',
      'رفع لگِ همگام‌سازی داده‌ها و شروع برنامه (محاسبات سنگین به isolate منتقل شد)',
    ],
  },
  {
    'version': '1.16.2',
    'date': '۱۴۰۵/۰۹/۲۴',
    'title': 'آپدیت خودکار از مخزن جدید و نشست‌های یک‌ردیفی',
    'items': [
      'مسیر به‌روزرسانی خودکار به مخزن جدید (zaher-stack) منتقل شد',
      'ویزارد اطلاعات خانوادگی پس از اولین ورود بدون نیاز به ری‌استارت باز می‌شود',
      'هر دستگاه در «نشست‌های فعال» فقط یک ردیف دارد (ردیف‌های تکراری یکی شد)',
      'هشدار «ورود چند دستگاهی» برای دستگاه‌های هم‌نام دیگر اشتباه نمی‌کند',
      'تنظیمات نوتیفیکیشن بعد از هر ورود و ری‌استارت پابرجا می‌ماند',
    ],
  },
  {
    'version': '1.16.1',
    'date': '۱۴۰۴/۰۹/۲۳',
    'title': 'آیکون تازه، خلاصهٔ تغییرات و پایداری بیشتر',
    'items': [
      'لوگوی جدید درخت خانوادگی جایگزین تمام لوگوهای قبلی شد',
      'آیکون لانچر برای نمایش دایره‌ای گوشی‌ها زوم شد تا گوشه‌های سفید محو شوند',
      'بخش «تغییرات نسخه» به منوی بیشتر اضافه شد تا هر به‌روزرسانی را ببینید',
      'ارسال اعلان‌ها به مدیر پایدارتر شد (تلاش مجدد خودکار)',
      'ساخت خودکار نسخهٔ اندروید به Codemagic منتقل شد (کیفیت و سرعت ساخت)',
    ],
  },
  {
    'version': '1.16.0',
    'date': '۱۴۰۴/۰۹/۲۲',
    'title': 'نسخهٔ پایدار واچ‌دگ',
    'items': [
      'نسخهٔ پایدار فعلی با نظارت بر فریز صفحه (واچ‌دگ)',
      'لوگوی جدید درخت خانوادگی در برنامه، صفحهٔ دعوت و فروشگاه‌ها',
      'بررسی خودکار نسخه و دریافت به‌روزرسانی از سرور',
      'بهبود پایداری نوتیفیکیشن و چت خانواده',
    ],
  },
  {
    'version': '۱٫۱۵ و قبل',
    'date': 'پیشین',
    'title': 'ساختار اصلی برنامه',
    'items': [
      'جستجوی خانواده، نسبت دو نفر، شجرهٔ کامل و کتاب شاخه‌ها',
      'گفتگوی خانواده، برنامه‌ها و گردهمایی‌ها',
      'دعوت با کد امن، شناسنامهٔ خانوادگی و پنل مدیریت',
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
              'نسخهٔ فعلی: $kCurrentVersion — بعد از هر به‌روزرسانی، خلاصهٔ '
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
