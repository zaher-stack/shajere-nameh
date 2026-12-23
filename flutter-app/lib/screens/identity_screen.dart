import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../data.dart';
import '../privacy.dart';
import '../engine.dart';
import '../questions.dart';
import '../session.dart';
import '../sessions.dart';
import '../theme.dart';

class _Spec {
  final String title;
  final String hint;
  final bool Function(Person) hasField;
  final bool Function(Person, String) matches;
  _Spec(this.title, this.hint, this.hasField, this.matches);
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
  String message = '';
  int attempts = 0;
  bool questionsPhase = false;
  Person? target;
  List<QuizItem> questions = [];
  final qInputs = <TextEditingController>[];

  late List<_Spec> specs;
  int extrasAsked = 0;

  @override
  void initState() {
    super.initState();
    final data = AppData.instance;
    candidates = data.persons.values.where(usableName).toList();
    specs = [
      _Spec(
          'نام شما چیست؟',
          'مثلاً: علی',
          (p) => p.given.isNotEmpty || p.name.isNotEmpty,
          (p, t) => matchAnswer(t, candsOf(p))),
      _Spec(
          'فامیلی شما چیست؟',
          'مثلاً: لطفی (عراقی‌ها رد شوند)',
          (p) => p.surnameNow.isNotEmpty || p.surnameAtBirth.isNotEmpty,
          (p, t) {
            final s = [p.surnameNow, p.surnameAtBirth]
                .where((x) => x.isNotEmpty)
                .toList();
            return s.isNotEmpty && matchAnswer(t, s);
          }),
      _Spec(
          'نام پدر شما چیست؟',
          'مثلاً: محمد',
          (p) =>
              p.fatherId.isNotEmpty &&
              (data.byId(p.fatherId)?.name.isNotEmpty ?? false),
          (p, t) {
            final f = data.byId(p.fatherId);
            return f != null && matchAnswer(t, candsOf(f));
          }),
      _Spec(
          'نام پدربزرگ پدری شما چیست؟',
          'مثلاً: حسن',
          (p) {
            final f = data.byId(p.fatherId);
            return f != null &&
                f.fatherId.isNotEmpty &&
                (data.byId(f.fatherId)?.name.isNotEmpty ?? false);
          },
          (p, t) {
            final f = data.byId(p.fatherId);
            final gf = f != null ? data.byId(f.fatherId) : null;
            return gf != null && matchAnswer(t, candsOf(gf));
          }),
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
    if (stepIndex == 1 && iraqi) return true;
    final st = specs[stepIndex];
    return !candidates.any(st.hasField);
  }

  void _nextStep() {
    final text = input.text.trim();
    if (_skipCurrent()) {
      _advance();
      return;
    }
    if (text.isEmpty) {
      setState(() => message = 'لطفاً پاسخ را بنویسید.');
      return;
    }
    final st = specs[stepIndex];
    final filtered = candidates.where((p) => st.matches(p, text)).toList();
    if (filtered.isEmpty) {
      setState(() {
        attempts++;
        message = attempts >= 3
            ? 'متأسفانه هویت شما یافت نشد. از کد دعوت استفاده کنید یا با مدیر برنامه تماس بگیرید.'
            : 'موردی با این مشخصات یافت نشد. نوشتن را بررسی کنید (تلاش باقی‌مانده: ${3 - attempts}).';
        if (attempts >= 3) Navigator.pop(context);
      });
      return;
    }
    setState(() {
      candidates = filtered;
      message = '';
      input.clear();
      _advance();
    });
  }

  _Spec? _makeExtraSpec() {
    if (candidates.length <= 1 || extrasAsked >= 3) return null;
    final data = AppData.instance;
    final moms = candidates
        .map((p) => p.motherId.isNotEmpty ? p.motherId : '?')
        .toSet();
    if (moms.length > 1) {
      return _Spec(
          'نام مادر شما چیست؟',
          'برای تشخیص دقیق‌تر شما',
          (p) =>
              p.motherId.isNotEmpty &&
              (data.byId(p.motherId)?.name.isNotEmpty ?? false),
          (p, t) {
        final m = data.byId(p.motherId);
        return m != null && matchAnswer(t, candsOf(m));
      });
    }
    final partners =
        candidates.map((p) => p.partnerName.isNotEmpty ? p.partnerName : '?').toSet();
    if (partners.length > 1) {
      return _Spec('نام همسر شما چیست؟', 'برای تشخیص دقیق‌تر شما',
          (p) => p.partnerName.isNotEmpty, (p, t) {
        return matchAnswer(t, [p.partnerName]);
      });
    }
    final sabs = candidates
        .map((p) => p.surnameAtBirth.isNotEmpty ? p.surnameAtBirth : '?')
        .toSet();
    if (sabs.length > 1) {
      return _Spec('اصلیت یا محله‌ی شما چیست؟', 'برای تشخیص دقیق‌تر شما',
          (p) => p.surnameAtBirth.isNotEmpty, (p, t) {
        return matchAnswer(t, [p.surnameAtBirth]);
      });
    }
    return null;
  }

  void _advance() {
    stepIndex++;
    if (stepIndex < specs.length) return;
    if (candidates.length > 1) {
      final extra = _makeExtraSpec();
      if (extra != null) {
        extrasAsked++;
        specs.add(extra);
        return;
      }
    }
    candidates.sort((a, b) {
      int score(Person p) {
        var n = 0;
        if (p.fatherId.isNotEmpty) n += 2;
        if (p.motherId.isNotEmpty) n += 1;
        n += AppData.instance.childrenIds(p.id).length;
        n += AppData.instance.siblingsIds(p.id).length;
        return n;
      }

      return score(b).compareTo(score(a));
    });
    target = candidates.first;
    questions = buildIdentityQuestions(target!, exclude: const {'father', 'gf'});
    qInputs.clear();
    for (var i = 0; i < questions.length; i++) {
      qInputs.add(TextEditingController());
    }
    questionsPhase = true;
  }

  void _submitAnswers() async {
    if (await Sessions.deviceBlocked()) {
      setState(() =>
          message = 'این دستگاه توسط مدیر مسدود شده است و امکان ورود ندارد.');
      return;
    }
    var allOk = true;
    for (var i = 0; i < questions.length; i++) {
      if (!matchAnswer(qInputs[i].text, questions[i].accepted)) allOk = false;
    }
    if (!allOk) {
      setState(() {
        attempts++;
        message = attempts >= 3
            ? 'متأسفانه هویت شما تأیید نشد. با مدیر برنامه تماس بگیرید.'
            : 'برخی پاسخ‌ها صحیح نبود. دوباره بررسی کنید (تلاش باقی‌مانده: ${3 - attempts}).';
        if (attempts >= 3) Navigator.pop(context);
      });
      return;
    }
    if (!isLineageMember(target)) {
      setState(() {
        message =
            'ورود فقط از خط پدری مجاز است: پدر شما باید از طایفهٔ میر محمد خان باشد.';
      });
      return;
    }
    SharedPreferences.getInstance().then((prefs) async {
      prefs.setBool('unlocked', true);
      prefs.setString('my_id', target!.id);
      await Session.load();
      try {
        await Sessions.recordLogin(
            uid: target!.id, name: target!.displayName);
      } catch (_) {}
      if (!mounted) return;
      Navigator.pop(context, true);
    });
  }

  @override
  Widget build(BuildContext context) {
    final total = specs.length + 6;
    final current = questionsPhase ? specs.length + 1 : stepIndex + 1;
    final st = (!questionsPhase && stepIndex < specs.length)
        ? specs[stepIndex]
        : null;
    final skipping = !questionsPhase && st != null && _skipCurrent();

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
                        const Expanded(
                          child: Text('🪪 احراز هویت پله‌به‌پله',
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
                    Text('گام $current از $total',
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
                      if (!questionsPhase && st != null) ...[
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
                                  decoration:
                                      InputDecoration(hintText: st.hint),
                                  onSubmitted: (_) => _nextStep(),
                                ),
                                if (skipping) ...[
                                  const SizedBox(height: 6),
                                  const Text(
                                    'این مورد در شجره ثبت نشده — به گام بعد می‌رویم…',
                                    style: TextStyle(
                                        color: Brand.textMuted, fontSize: 12),
                                  ),
                                ],
                                if (stepIndex == 1) ...[
                                  const SizedBox(height: 6),
                                  CheckboxListTile(
                                    value: iraqi,
                                    onChanged: (v) =>
                                        setState(() => iraqi = v ?? false),
                                    title: const Text(
                                        'عراقی هستم و فامیلی ندارم (رد شود)',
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
                                    'افراد منطبق تا این مرحله: ${candidates.length} نفر',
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
                          onPressed: _nextStep,
                          child: Text(skipping ? 'گام بعد' : 'تأیید و ادامه'),
                        ),
                      ] else ...[
                        Card(
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Text(
                              'هویت شما پیدا شد: ${target?.displayName ?? ''} 🎉\n\n'
                              'برای اطمینان، چند سؤال درباره‌ی بستگانتان می‌پرسیم. همه باید درست باشند.',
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
                          TextField(controller: qInputs[i]),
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
                          onPressed: _submitAnswers,
                          child: const Text('تأیید هویت'),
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
