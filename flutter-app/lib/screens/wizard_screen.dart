import 'dart:math';
import '../i18n.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../data.dart';
import '../invite_code.dart';
import '../sessions.dart';
import '../privacy.dart';
import '../engine.dart';
import '../questions.dart';
import '../session.dart';
import '../theme.dart';

class WizardScreen extends StatefulWidget {
  final String personId;
  const WizardScreen({super.key, required this.personId});

  @override
  State<WizardScreen> createState() => _WizardScreenState();
}

class _Step {
  final String title;
  final String hint;
  final List<String> accepted;
  final bool required;
  _Step(this.title, this.hint, this.accepted, this.required);
}

class _WizardScreenState extends State<WizardScreen> {
  final input = TextEditingController();
  int stepIndex = 0;
  bool iraqi = false;
  String message = '';
  int attempts = 0;
  final answers = <String, String>{};
  int soFarCount = -1;
  late List<_Step> steps;
  List<QuizItem> questions = [];
  bool questionsPhase = false;
  final qInputs = <TextEditingController>[];

  Person get p => AppData.instance.byId(widget.personId)!;

  @override
  void initState() {
    super.initState();
    _buildSteps();
    questions = buildIdentityQuestions(p, exclude: const {'father', 'gf'});
    for (var i = 0; i < questions.length; i++) {
      qInputs.add(TextEditingController());
    }
  }

  @override
  void dispose() {
    input.dispose();
    for (final c in qInputs) {
      c.dispose();
    }
    super.dispose();
  }

  void _buildSteps() {
    steps = [];
    steps.add(_Step(tr('نام شما چیست؟'), tr('مثلاً: علی'), candsOf(p), true));
    final surnameCands = <String>[
      if (p.surnameNow.isNotEmpty) p.surnameNow,
      if (p.surnameAtBirth.isNotEmpty) p.surnameAtBirth,
    ];
    steps.add(_Step(tr('فامیلی شما چیست؟'), tr('مثلاً: لطفی'), surnameCands,
        surnameCands.isNotEmpty));
    final father = p.fatherId.isNotEmpty ? AppData.instance.byId(p.fatherId) : null;
    final fatherCands = father != null ? candsOf(father) : <String>[];
    steps.add(_Step(tr('نام پدر شما چیست؟'), tr('مثلاً: محمد'), fatherCands,
        fatherCands.isNotEmpty));
    final gfId = father?.fatherId ?? '';
    final gf = gfId.isNotEmpty ? AppData.instance.byId(gfId) : null;
    final gfCands = gf != null ? candsOf(gf) : <String>[];
    steps.add(_Step(tr('نام پدربزرگ پدری شما چیست؟'), tr('مثلاً: حسن'), gfCands,
        gfCands.isNotEmpty));
  }

  int get totalSteps => steps.length + questions.length;

  void _next() {
    final text = input.text.trim();
    if (!questionsPhase) {
      final st = steps[stepIndex];
      if (st.accepted.isEmpty) {
        _advanceStep('');
        return;
      }
      if (iraqi && stepIndex == 1) {
        _advanceStep('');
        return;
      }
      if (text.isEmpty) {
        setState(() => message = tr('لطفاً پاسخ را بنویسید.'));
        return;
      }
      final ok = matchAnswer(text, st.accepted);
      if (!ok) {
        setState(() {
          attempts++;
          message = attempts >= 3
              ? tr('پاسخ‌ها صحیح نبود. لطفاً با مدیر برنامه تماس بگیرید.')
              : trf('پاسخ با اطلاعات شجره مطابقت ندارد. دوباره تلاش کنید (تلاش باقی‌مانده: {0}).', [3 - attempts]);
          if (attempts >= 3) {
            Navigator.pop(context);
          }
        });
        return;
      }
      _advanceStep(text);
      return;
    }

    if (!identityQuestionsSufficient(questions)) {
      setState(() => message =
          tr('برای این پروفایل اطلاعات کافی برای احراز هویت با سؤال ثبت نشده است؛ با کد دعوت وارد شوید یا با مدیر برنامه تماس بگیرید.'));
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
            ? tr('متأسفانه هویت شما تأیید نشد. با مدیر برنامه تماس بگیرید.')
            : trf('برخی پاسخ‌ها صحیح نبود. دوباره بررسی کنید (تلاش باقی‌مانده: {0}).', [3 - attempts]);
        if (attempts >= 3) {
          Navigator.pop(context);
        }
      });
      return;
    }
    final me = AppData.instance.byId(widget.personId);
    if (!isLineageMember(me)) {
      setState(() {
        message =
            tr('ورود فقط از خط پدری مجاز است: پدر شما باید از طایفهٔ میر محمد خان باشد.');
      });
      return;
    }
    if (me != null && me.deceased) {
      setState(() {
        message = tr('ورود به پروفایل افراد فوت‌شده امکان‌پذیر نیست.');
      });
      return;
    }
    SharedPreferences.getInstance().then((prefs) async {
      prefs.setBool('unlocked', true);
      prefs.setString('my_id', widget.personId);
      await Session.load();
      try {
        final du = await Sessions.deviceId();
        await issueServerSession(widget.personId, entryMethod: 'wizard', deviceId: du, deviceLabel: Sessions.deviceLabel());
      } catch (_) {}
      if (!mounted) return;
      Navigator.pop(context, true);
    });
  }

  void _advanceStep(String answer) {
    answers['$stepIndex'] = answer;
    soFarCount = _candidatesSoFar();
    setState(() {
      message = '';
      input.clear();
      stepIndex++;
      if (stepIndex >= steps.length) {
        questionsPhase = true;
      }
    });
  }

  int _candidatesSoFar() {
    final data = AppData.instance;
    var n = 0;
    for (final per in data.persons.values) {
      var ok = true;
      if (answers['0'] != null && answers['0']!.isNotEmpty) {
        if (!matchAnswer(answers['0']!, candsOf(per))) ok = false;
      }
      if (ok && answers['1'] != null && answers['1']!.isNotEmpty && !iraqi) {
        final s = [per.surnameNow, per.surnameAtBirth].where((x) => x.isNotEmpty).toList();
        if (s.isEmpty || !matchAnswer(answers['1']!, s)) ok = false;
      }
      if (ok && answers['2'] != null && answers['2']!.isNotEmpty) {
        final f = per.fatherId.isNotEmpty ? data.byId(per.fatherId) : null;
        if (f == null || !matchAnswer(answers['2']!, candsOf(f))) ok = false;
      }
      if (ok) n++;
    }
    return n;
  }

  @override
  Widget build(BuildContext context) {
    final total = totalSteps;
    final current = questionsPhase ? steps.length + 1 : stepIndex + 1;
    final st = (!questionsPhase && stepIndex < steps.length) ? steps[stepIndex] : null;
    final skipSurname = st != null && stepIndex == 1 && iraqi;
    final autoSkip = st != null && st.accepted.isEmpty;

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
                          Text(tr('🧩 تأیید هویت گام‌به‌گام'),
                        style: TextStyle(
                            color: Colors.white,
                            fontSize: 18,
                            fontWeight: FontWeight.bold)),
                    const SizedBox(height: 6),
                    Text(trf('گام {0} از {1}', [current, total]),
                        style:
                            const TextStyle(color: Colors.white70, fontSize: 12)),
                    const SizedBox(height: 10),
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
                                  enabled: !skipSurname,
                                  decoration:
                                      InputDecoration(hintText: st.hint),
                                  onSubmitted: (_) => _next(),
                                ),
                                if (autoSkip) ...[
                                  const SizedBox(height: 6),
                                  Text(
                                    tr('این مورد در شجره‌ی شما ثبت نشده است — به گام بعد می‌رویم…'),
                                    style: const TextStyle(
                                        color: Brand.textMuted, fontSize: 12),
                                  ),
                                ],
                                if (stepIndex == 1) ...[
                                  const SizedBox(height: 8),
                                  CheckboxListTile(
                                    value: iraqi,
                                    onChanged: (v) => setState(
                                        () => iraqi = v ?? false),
                                    title:       Text(
                                        tr('عراقی هستم و فامیلی ندارم (رد شود)'),
                                        style: TextStyle(fontSize: 12.5)),
                                    controlAffinity:
                                        ListTileControlAffinity.leading,
                                    contentPadding: EdgeInsets.zero,
                                    dense: true,
                                  ),
                                ],
                                if (answers['0'] != null &&
                                    answers['0']!.isNotEmpty) ...[
                                  const SizedBox(height: 6),
                                  Text(
                                    trf('افراد منطبق تا این مرحله: {0} نفر', [soFarCount < 0 ? '—' : soFarCount]),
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
                          onPressed: autoSkip ? _autoSkip : _next,
                          child: Text(autoSkip ? tr('گام بعد') : tr('تأیید و ادامه')),
                        ),
                      ] else ...[
                              Card(
                          child: Padding(
                            padding: EdgeInsets.all(12),
                            child: Text(
                              tr('برای اطمینان از هویت شما، چند سؤال درباره‌ی بستگانتان می‌پرسیم. همه باید درست باشند.'),
                              style: TextStyle(fontSize: 12.5, height: 1.8),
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
                          onPressed: _next,
                          child:       Text(tr('تأیید هویت')),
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

  void _autoSkip() {
    _advanceStep('');
  }
}
