import 'dart:convert';
import '../i18n.dart';
import 'package:flutter/material.dart';
import '../net_client.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../data.dart';
import '../invite_code.dart';
import '../privacy.dart';
import '../engine.dart';
import '../chat_transport.dart';
import '../questions.dart';
import '../session.dart';
import '../sessions.dart';
import '../theme.dart';

class _Spec {
  final String key;
  final String title;
  final String hint;
  final bool Function(Person) hasField;
  final bool Function(Person, String) matches;
  _Spec(this.key, this.title, this.hint, this.hasField, this.matches);
}

class IdentityScreen extends StatefulWidget {
  const IdentityScreen({super.key});

  @override
  State<IdentityScreen> createState() => _IdentityScreenState();
}

class _IdentityScreenState extends State<IdentityScreen> {
  final input = TextEditingController();
  List<Person> candidates = [];
  int stepIndex = 0;
  bool iraqi = false;
  bool busy = false;
  String busyLabel = tr('در حال بررسی…');
  String message = '';
  int attempts = 0;
  bool questionsPhase = false;
  bool ambiguousBlocked = false;
  bool questionsInsufficient = false;
  Person? target;
  List<QuizItem> questions = [];
  final qInputs = <TextEditingController>[];
  final Set<String> _askedKeys = {};
  String _typedFirstName = '';

  late List<_Spec> specs;
  int extrasAsked = 0;

  @override
  void initState() {
    super.initState();
    final data = AppData.instance;
    candidates = data.persons.values.where(usableName).toList();
    specs = [
      _Spec(
        'first_name',
        tr('نام شما چیست؟'),
        tr('مثلاً: علی (نام دقیق خود را بنویسید)'),
        (p) => p.given.isNotEmpty || p.name.isNotEmpty,
        (p, t) => matchFirstNameStrict(t, p),
      ),
      _Spec(
        'surname',
        tr('فامیلی شما چیست؟'),
        tr('مثلاً: احمدی (عراقی‌ها رد شوند)'),
        (p) => p.surnameNow.isNotEmpty || p.surnameAtBirth.isNotEmpty,
        (p, t) {
          final s = [p.surnameNow, p.surnameAtBirth]
              .where((x) => x.isNotEmpty)
              .toList();
          return s.isNotEmpty && matchAnswerStrict(t, s);
        },
      ),
      _Spec(
        'father',
        tr('نام پدر شما چیست؟'),
        tr('مثلاً: محمد'),
        (p) =>
            p.fatherId.isNotEmpty &&
            (data.byId(p.fatherId)?.name.isNotEmpty ?? false),
        (p, t) {
          final f = data.byId(p.fatherId);
          return f != null && matchAnswerStrict(t, candsOf(f));
        },
      ),
      _Spec(
        'gf',
        tr('نام پدربزرگ پدری شما چیست؟'),
        tr('مثلاً: حسن'),
        (p) {
          final f = data.byId(p.fatherId);
          return f != null &&
              f.fatherId.isNotEmpty &&
              (data.byId(f.fatherId)?.name.isNotEmpty ?? false);
        },
        (p, t) {
          final f = data.byId(p.fatherId);
          final gf = f != null ? data.byId(f.fatherId) : null;
          return gf != null && matchAnswerStrict(t, candsOf(gf));
        },
      ),
    ];
  }

  @override
  void dispose() {
    input.dispose();
    for (final c in qInputs) {
      c.dispose();
    }
    super.dispose();
  }

  bool _skipCurrent() {
    if (stepIndex >= specs.length) return false;
    if (stepIndex == 1 && iraqi) return true;
    final st = specs[stepIndex];
    return !candidates.any(st.hasField);
  }

  Future<void> _nextStep() async {
    if (busy) return;
    final text = input.text.trim();
    if (_skipCurrent()) {
      setState(() {
        busy = true;
        busyLabel = tr('در حال رفتن به گام بعد…');
      });
      await Future<void>.delayed(const Duration(milliseconds: 16));
      if (!mounted) return;
      _advance();
      setState(() => busy = false);
      return;
    }
    if (text.isEmpty) {
      setState(() => message = tr('لطفاً پاسخ را بنویسید.'));
      return;
    }

    // نمایش فوری نشانگر در حال بررسی تا کاربر هیچ‌گاه حس قفل‌شدن نداشته باشد
    setState(() {
      busy = true;
      busyLabel = tr('در حال بررسی در شجره‌نامه…');
      message = '';
    });
    await Future<void>.delayed(const Duration(milliseconds: 16));
    if (!mounted) return;

    final st = specs[stepIndex];
    final filtered = <Person>[];
    // پردازش قطعه‌ای برای پاسخگویی روان رابط کاربری روی وب و گوشی‌های ضعیف
    const chunkSize = 2500;
    for (var i = 0; i < candidates.length; i++) {
      final p = candidates[i];
      if (st.matches(p, text)) filtered.add(p);
      if (i > 0 && i % chunkSize == 0) {
        await Future<void>.delayed(Duration.zero);
        if (!mounted) return;
      }
    }

    if (filtered.isEmpty) {
      setState(() {
        busy = false;
        attempts++;
        message = attempts >= 2
            ? tr('شما ۲ بار خطا داشته‌اید و باید احراز هویت را از اول شروع کنید.')
            : tr('موردی با این مشخصات دقیق یافت نشد. املای نام را بررسی کنید (۱ فرصت دیگر باقی است).');
      });
      if (attempts >= 2 && mounted) {
        if (candidates.length == 1) {
          _reportVerifyFail(candidates.first, phase: 'lookup', wrongCount: 1, askedCount: stepIndex + 1);
        }
        await Future<void>.delayed(const Duration(milliseconds: 1100));
        if (mounted) Navigator.pop(context);
      }
      return;
    }

    if (st.key == 'first_name') {
      _typedFirstName = text;
    }
    _askedKeys.add(st.key);

    candidates = filtered;
    input.clear();
    _advance();
    if (!mounted) return;
    setState(() {
      busy = false;
      message = ambiguousBlocked
          ? tr('بیش از یک نفر با همین مشخصات دقیق یافت شد. برای جلوگیری از ورود اشتباه به حساب شخص دیگر، لطفاً از کد دعوت اختصاصی استفاده کنید یا با مدیر تماس بگیرید.')
          : '';
    });
  }

  _Spec? _makeExtraSpec() {
    if (candidates.length <= 1 || extrasAsked >= 5) return null;
    final data = AppData.instance;

    if (!_askedKeys.contains('mother')) {
      final moms = candidates
          .map((p) => p.motherId.isNotEmpty ? p.motherId : '?')
          .toSet();
      if (moms.length > 1) {
        return _Spec(
          'mother',
          tr('نام مادر شما چیست؟'),
          tr('برای تشخیص دقیق‌تر هویت شما'),
          (p) =>
              p.motherId.isNotEmpty &&
              (data.byId(p.motherId)?.name.isNotEmpty ?? false),
          (p, t) {
            final m = data.byId(p.motherId);
            return m != null && matchAnswerStrict(t, candsOf(m));
          },
        );
      }
    }

    if (!_askedKeys.contains('spouse')) {
      final partners = candidates
          .map((p) => p.partnerName.isNotEmpty ? normKey(p.partnerName) : '?')
          .toSet();
      if (partners.length > 1) {
        return _Spec(
          'spouse',
          tr('نام همسر شما چیست؟'),
          tr('برای تشخیص دقیق‌تر هویت شما'),
          (p) => p.partnerName.isNotEmpty,
          (p, t) => matchAnswerStrict(t, [p.partnerName]),
        );
      }
    }

    if (!_askedKeys.contains('birth_year')) {
      final years = candidates
          .map((p) => p.birthYear.isNotEmpty ? normKey(p.birthYear) : '?')
          .toSet();
      if (years.length > 1) {
        return _Spec(
          'birth_year',
          tr('سال تولد شما چیست؟'),
          tr('مثلاً: 1375 یا 1996'),
          (p) => p.birthYear.isNotEmpty,
          (p, t) {
            final y = normKey(t.replaceAll(RegExp(r'[^\d۰-۹٠-٩]'), ''));
            final py = normKey(p.birthYear.replaceAll(RegExp(r'[^\d۰-۹٠-٩]'), ''));
            return y.isNotEmpty && py.isNotEmpty && py.contains(y);
          },
        );
      }
    }

    if (!_askedKeys.contains('birth_place')) {
      final places = candidates
          .map((p) => p.birthPlace.isNotEmpty ? normKey(p.birthPlace) : '?')
          .toSet();
      if (places.length > 1) {
        return _Spec(
          'birth_place',
          tr('محل تولد شما کجاست؟'),
          tr('مثلاً: بانه'),
          (p) => p.birthPlace.isNotEmpty,
          (p, t) => matchAnswerStrict(t, [p.birthPlace]),
        );
      }
    }

    if (!_askedKeys.contains('origin')) {
      final sabs = candidates
          .map((p) => p.surnameAtBirth.isNotEmpty ? normKey(p.surnameAtBirth) : '?')
          .toSet();
      if (sabs.length > 1) {
        return _Spec(
          'origin',
          tr('اصلیت یا محله‌ی شما چیست؟'),
          tr('برای تشخیص دقیق‌تر هویت شما'),
          (p) => p.surnameAtBirth.isNotEmpty,
          (p, t) => matchAnswerStrict(t, [p.surnameAtBirth]),
        );
      }
    }

    if (!_askedKeys.contains('child')) {
      final childSigs = candidates
          .map((p) => data.childrenIds(p.id).join(','))
          .toSet();
      if (childSigs.length > 1) {
        return _Spec(
          'child',
          tr('نام یکی از فرزندان خود را بنویسید'),
          tr('برای تشخیص دقیق‌تر هویت شما'),
          (p) => data.childrenIds(p.id).isNotEmpty,
          (p, t) {
            final kids = data
                .childrenIds(p.id)
                .map(data.byId)
                .whereType<Person>()
                .where(usableName);
            return kids.any((k) => matchAnswerStrict(t, candsOf(k)));
          },
        );
      }
    }

    return null;
  }

  void _advance() {
    stepIndex++;
    if (stepIndex < specs.length) return;

    // پیش از قبول هویت، اگر چند نفر مانده باشند فقط کسی که نام کوچکش دقیقاً منطبق است بماند
    if (candidates.length > 1 && _typedFirstName.isNotEmpty) {
      final exactGiven = normKey(_typedFirstName);
      final strictList = candidates
          .where((p) => normKey(p.given) == exactGiven)
          .toList();
      if (strictList.isNotEmpty && strictList.length < candidates.length) {
        candidates = strictList;
      }
    }

    if (candidates.length > 1) {
      final extra = _makeExtraSpec();
      if (extra != null) {
        extrasAsked++;
        specs.add(extra);
        return;
      }
      // امنیت: هیچ‌گاه هنگام ابهام بین دو فرد، خودسرانه candidates.first انتخاب نمی‌شود!
      ambiguousBlocked = true;
      questionsPhase = false;
      target = null;
      return;
    }

    ambiguousBlocked = false;
    target = candidates.first;
    final excl = <String>{'father', 'gf', ..._askedKeys};
    questions = buildIdentityQuestions(target!, exclude: excl);
    qInputs.clear();
    for (var i = 0; i < questions.length; i++) {
      qInputs.add(TextEditingController());
    }
    // امنیت: اگر برای این پروفایل سؤال کافی (به‌ویژه از بانوان و بستگان
    // همسر) ساخته نشد، عبور با چند سؤال ساده ممکن نیست — کاربر باید با
    // کد دعوت اختصاصی وارد شود تا اطلاعات شجره‌نامه کامل شود.
    if (!identityQuestionsSufficient(questions)) {
      questionsInsufficient = true;
      questionsPhase = false;
      message =
          tr('برای این پروفایل در شجره‌نامه اطلاعات کافی (به‌ویژه دربارهٔ بانوان و بستگان خانواده) ثبت نشده است تا هویت فقط با سؤال تأیید شود. برای ورود از کد دعوت اختصاصی استفاده کنید یا از مدیر برنامه بخواهید اطلاعات شجره‌نامهٔ شما را کامل کند.');
      return;
    }
    questionsPhase = true;
  }

  Future<void> _reportVerifyFail(Person p,
      {required String phase,
      required int wrongCount,
      required int askedCount}) async {
    try {
      final apiBase = ChatBackendConfig.resolvedApiBase();
      if (apiBase == null) return;
      final devId = await Sessions.deviceId();
      await Net.client.post(
            Uri.parse('$apiBase/security/verify-fail'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'person_id': p.id,
              'person_name': p.displayName,
              'device_id': devId,
              'phase': phase,
              'wrong_count': wrongCount,
              'asked_count': askedCount,
              'fail_delta': 1,
            }),
          )
          .timeout(const Duration(seconds: 6));
    } catch (_) {}
  }

  Future<void> _submitAnswers() async {
    if (busy || target == null) return;
    setState(() {
      busy = true;
      busyLabel = tr('در حال تأیید هویت…');
      message = '';
    });
    if (await Sessions.deviceBlocked()) {
      if (!mounted) return;
      setState(() {
        busy = false;
        message = tr('این دستگاه توسط مدیر مسدود شده است و امکان ورود ندارد.');
      });
      return;
    }
    var wrongCount = 0;
    for (var i = 0; i < questions.length; i++) {
      final q = questions[i];
      final ans = qInputs[i].text;
      final ok = q.difficulty == 'qP'
          ? q.accepted.any((acc) => matchPhoneOrLast4(ans, acc))
          : q.difficulty == 'qN'
              ? q.accepted.any((acc) => birthYearAccepts(ans, acc))
              : matchAnswerStrict(ans, q.accepted);
      if (!ok) wrongCount++;
    }
    if (wrongCount > 0) {
      // ثبت تلاش ناموفق روی سرور؛ پس از ۳ بار تلاش ناموفق روی همین پروفایل به مدیر هشدار داده می‌شود
      _reportVerifyFail(target!,
          phase: 'questions',
          wrongCount: wrongCount,
          askedCount: questions.length);
      setState(() {
        busy = false;
        attempts++;
        message = attempts >= 2
            ? tr('شما ۲ بار خطا داشته‌اید و باید احراز هویت را از اول شروع کنید.')
            : tr('برخی پاسخ‌ها دقیقاً صحیح نبود. دوباره بررسی کنید (۱ فرصت دیگر باقی است).');
      });
      if (attempts >= 2 && mounted) {
        await Future<void>.delayed(const Duration(milliseconds: 1100));
        if (mounted) Navigator.pop(context);
      }
      return;
    }
    if (!isLineageMember(target)) {
      setState(() {
        busy = false;
        message =
            tr('ورود فقط از خط پدری مجاز است: پدر شما باید از طایفهٔ میر محمد خان باشد.');
      });
      return;
    }
    if (target!.deceased) {
      setState(() {
        busy = false;
        message = tr('ورود به پروفایل افراد فوت‌شده امکان‌پذیر نیست.');
      });
      return;
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('unlocked', true);
    await prefs.setString('my_id', target!.id);
    await Session.load();
    try {
      final du = await Sessions.deviceId();
      await issueServerSession(target!.id, entryMethod: 'verified_identity', deviceId: du, deviceLabel: Sessions.deviceLabel());
    } catch (_) {}
    try {
      await Sessions.recordLogin(uid: target!.id, name: target!.displayName);
    } catch (_) {}
    if (!mounted) return;
    Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final total = specs.length + 10;
    final current = questionsPhase ? specs.length + 1 : (stepIndex + 1).clamp(1, total);
    final st = (!questionsPhase && !ambiguousBlocked && stepIndex < specs.length)
        ? specs[stepIndex]
        : null;
    final skipping = !questionsPhase && !ambiguousBlocked && st != null && _skipCurrent();

    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(gradient: Brand.gradient),
        child: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  children: [
                    Row(
                      children: [
                        IconButton(
                          icon: const Icon(Icons.arrow_forward_rounded,
                              color: Colors.white),
                          onPressed: () => Navigator.pop(context),
                        ),
                              Expanded(
                          child: Text(tr('احراز هویت پله‌به‌پله'),
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 18,
                                  fontWeight: FontWeight.bold)),
                        ),
                        const SizedBox(width: 48),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(trf('گام {0} از {1}', [current, total]),
                        style: const TextStyle(
                            color: Colors.white70, fontSize: 12)),
                    const SizedBox(height: 8),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: LinearProgressIndicator(
                        value: current / total,
                        minHeight: 6,
                        backgroundColor: Colors.white24,
                        valueColor:
                            const AlwaysStoppedAnimation<Color>(Colors.white),
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: Container(
                  decoration: const BoxDecoration(
                    color: Brand.bg,
                    borderRadius:
                        BorderRadius.vertical(top: Radius.circular(26)),
                  ),
                  child: ListView(
                    padding: const EdgeInsets.all(18),
                    children: [
                      if (ambiguousBlocked || questionsInsufficient) ...[
                        Card(
                          child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: Column(
                              children: [
                                const Icon(Icons.security_rounded,
                                    color: Brand.coral, size: 40),
                                const SizedBox(height: 10),
                                Text(
                                  questionsInsufficient
                                      ? tr('اطلاعات کافی برای احراز هویت نیست')
                                      : tr('تشخیص یکتای هویت ممکن نشد'),
                                  style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 15),
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  message,
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(
                                      fontSize: 12.5,
                                      height: 1.8,
                                      color: Brand.textMuted),
                                ),
                                const SizedBox(height: 14),
                                ElevatedButton(
                                  onPressed: () => Navigator.pop(context),
                                  child:       Text(tr('بازگشت و ورود با کد دعوت')),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ] else if (!questionsPhase && st != null) ...[
                        Card(
                          child: Padding(
                            padding: const EdgeInsets.all(14),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(st.title,
                                    style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 15)),
                                const SizedBox(height: 12),
                                TextField(
                                  controller: input,
                                  autofocus: true,
                                  enabled: !busy,
                                  decoration:
                                      InputDecoration(hintText: st.hint),
                                  onSubmitted: (_) => _nextStep(),
                                ),
                                if (skipping) ...[
                                  const SizedBox(height: 6),
                                        Text(
                                    tr('این مورد در شجره ثبت نشده — به گام بعد می‌رویم…'),
                                    style: TextStyle(
                                        color: Brand.textMuted, fontSize: 12),
                                  ),
                                ],
                                if (stepIndex == 1) ...[
                                  const SizedBox(height: 6),
                                  CheckboxListTile(
                                    value: iraqi,
                                    onChanged: busy
                                        ? null
                                        : (v) =>
                                            setState(() => iraqi = v ?? false),
                                    title:       Text(
                                        tr('عراقی هستم و فامیلی ندارم (رد شود)'),
                                        style: TextStyle(fontSize: 12.5)),
                                    controlAffinity:
                                        ListTileControlAffinity.leading,
                                    contentPadding: EdgeInsets.zero,
                                    dense: true,
                                  ),
                                ],
                                if (stepIndex > 0) ...[
                                  const SizedBox(height: 6),
                                  Text(
                                    trf('افراد منطبق دقیق تا این مرحله: {0} نفر', [candidates.length]),
                                    style: const TextStyle(
                                        fontSize: 11, color: Brand.textMuted),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                        if (message.isNotEmpty)
                          Container(
                            padding: const EdgeInsets.all(10),
                            margin: const EdgeInsets.only(top: 10),
                            decoration: BoxDecoration(
                              color: const Color(0xFFFFECEA),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Text(message,
                                style: const TextStyle(
                                    color: Brand.coral, fontSize: 13)),
                          ),
                        const SizedBox(height: 12),
                        ElevatedButton(
                          onPressed: busy ? null : _nextStep,
                          child: busy
                              ? Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    const SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: Colors.white,
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    Text(busyLabel),
                                  ],
                                )
                              : Text(skipping ? tr('گام بعد') : tr('تأیید و ادامه')),
                        ),
                      ] else ...[
                        Card(
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Text(
                              trf('هویت شما با تطابق دقیق پیدا شد: {0} 🎉\n\n', [target?.displayName ?? '']) +
                              tr('برای اطمینان کامل، چند سؤال درباره‌ی بستگانتان می‌پرسیم. همه باید دقیقاً درست باشند.'),
                              style:
                                  const TextStyle(fontSize: 12.5, height: 1.8),
                            ),
                          ),
                        ),
                        const SizedBox(height: 10),
                        for (var i = 0; i < questions.length; i++) ...[
                          Text('${i + 1}. ${questions[i].q}',
                              style: const TextStyle(
                                  fontWeight: FontWeight.bold)),
                          const SizedBox(height: 6),
                          TextField(controller: qInputs[i], enabled: !busy),
                          const SizedBox(height: 12),
                        ],
                        if (message.isNotEmpty)
                          Container(
                            padding: const EdgeInsets.all(10),
                            margin: const EdgeInsets.only(bottom: 10),
                            decoration: BoxDecoration(
                              color: const Color(0xFFFFECEA),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Text(message,
                                style: const TextStyle(
                                    color: Brand.coral, fontSize: 13)),
                          ),
                        ElevatedButton(
                          onPressed: busy ? null : _submitAnswers,
                          child: busy
                              ? Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    const SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: Colors.white,
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    Text(busyLabel),
                                  ],
                                )
                              :       Text(tr('تأیید هویت')),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
