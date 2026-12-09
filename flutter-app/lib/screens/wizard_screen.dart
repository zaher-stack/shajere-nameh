import 'dart:math';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../data.dart';
import '../engine.dart';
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

class _Question {
  final String q;
  final List<String> accepted;
  _Question(this.q, this.accepted);
}

class _WizardScreenState extends State<WizardScreen> {
  final input = TextEditingController();
  int stepIndex = 0;
  bool iraqi = false;
  String message = '';
  int attempts = 0;
  final answers = <String, String>{};
  late List<_Step> steps;
  List<_Question> questions = [];
  bool questionsPhase = false;
  final qInputs = <TextEditingController>[];

  Person get p => AppData.instance.byId(widget.personId)!;

  @override
  void initState() {
    super.initState();
    _buildSteps();
    _buildQuestions();
  }

  @override
  void dispose() {
    input.dispose();
    for (final c in qInputs) {
      c.dispose();
    }
    super.dispose();
  }

  List<String> _cands(Person x) {
    final out = <String>[];
    for (final v in [x.name, x.given, x.nickname]) {
      if (v.isNotEmpty && !out.contains(v)) out.add(v);
    }
    for (final a in extractAliases(x.name)) {
      if (!out.contains(a)) out.add(a);
    }
    return out;
  }

  void _buildSteps() {
    steps = [];
    steps.add(_Step('نام شما چیست؟', 'مثلاً: علی', _cands(p), true));
    final surnameCands = <String>[
      if (p.surnameNow.isNotEmpty) p.surnameNow,
      if (p.surnameAtBirth.isNotEmpty) p.surnameAtBirth,
    ];
    steps.add(_Step(
        'فامیلی شما چیست؟', 'مثلاً: لطفی', surnameCands, surnameCands.isNotEmpty));
    final father = p.fatherId.isNotEmpty ? AppData.instance.byId(p.fatherId) : null;
    final fatherCands = father != null ? _cands(father) : <String>[];
    steps.add(_Step('نام پدر شما چیست؟', 'مثلاً: محمد', fatherCands, fatherCands.isNotEmpty));
    String? gfId = father?.fatherId ?? '';
    final gf = (gfId != null && gfId.isNotEmpty) ? AppData.instance.byId(gfId) : null;
    final gfCands = gf != null ? _cands(gf) : <String>[];
    steps.add(_Step(
        'نام پدربزرگ پدری شما چیست؟', 'مثلاً: حسن', gfCands, gfCands.isNotEmpty));
  }

  void _buildQuestions() {
    final data = AppData.instance;
    final rnd = Random.secure();
    final pool = <_Question>[];

    void addPersonQ(String q, Person? x) {
      if (x == null || !usableName(x)) return;
      pool.add(_Question(q, _cands(x)));
    }

    final first = <_Question>[];
    final father = p.fatherId.isNotEmpty ? data.byId(p.fatherId) : null;
    final mother = p.motherId.isNotEmpty ? data.byId(p.motherId) : null;
    addPersonQ('نام پدر شما چیست؟', father);
    addPersonQ('نام مادر شما چیست؟', mother);
    if (p.partnerName.isNotEmpty) {
      first.add(_Question('نام همسر شما چیست؟', [p.partnerName]));
    }
    final kids = data.childrenIds(p.id).map((e) => data.byId(e)).whereType<Person>().where(usableName).toList();
    if (kids.isNotEmpty) {
      addPersonQ('نام یکی از فرزندان خود را بنویسید.', kids[rnd.nextInt(kids.length)]);
    }
    final sibs = data.siblingsIds(p.id).map((e) => data.byId(e)).whereType<Person>().where(usableName).toList();
    if (sibs.isNotEmpty) {
      addPersonQ('نام یکی از برادران یا خواهران خود را بنویسید.', sibs[rnd.nextInt(sibs.length)]);
    }

    final paternal = <_Question>[];
    if (father != null) {
      final uncles =
          data.siblingsIds(father.id).map((e) => data.byId(e)).whereType<Person>().where((x) => usableName(x) && x.gender == 'Male').toList();
      if (uncles.isNotEmpty) {
        addPersonQ('نام یکی از عموهای خود را بنویسید.', uncles[rnd.nextInt(uncles.length)]);
      }
      final gf2 = father.fatherId.isNotEmpty ? data.byId(father.fatherId) : null;
      addPersonQ('نام پدربزرگ پدری شما چیست؟', gf2);
    }

    final maternal = <_Question>[];
    if (mother != null) {
      final uncles =
          data.siblingsIds(mother.id).map((e) => data.byId(e)).whereType<Person>().where((x) => usableName(x) && x.gender == 'Male').toList();
      if (uncles.isNotEmpty) {
        addPersonQ('نام یکی از دایی‌های خود را بنویسید.', uncles[rnd.nextInt(uncles.length)]);
      }
      final mgf = mother.fatherId.isNotEmpty ? data.byId(mother.fatherId) : null;
      addPersonQ('نام پدربزرگ مادری شما چیست؟', mgf);
      final aunts =
          data.siblingsIds(mother.id).map((e) => data.byId(e)).whereType<Person>().where((x) => usableName(x) && x.gender == 'Female').toList();
      if (aunts.isNotEmpty) {
        addPersonQ('نام یکی از خاله‌های خود را بنویسید.', aunts[rnd.nextInt(aunts.length)]);
      }
    }

    final picked = <_Question>[];
    if (first.isNotEmpty) picked.add(first.removeAt(rnd.nextInt(first.length)));
    if (paternal.isNotEmpty) picked.add(paternal.removeAt(rnd.nextInt(paternal.length)));
    if (maternal.isNotEmpty) picked.add(maternal.removeAt(rnd.nextInt(maternal.length)));
    final rest = [...first, ...paternal, ...maternal];
    while (picked.length < 3 && rest.isNotEmpty) {
      picked.add(rest.removeAt(rnd.nextInt(rest.length)));
    }
    questions = picked;
    for (var i = 0; i < questions.length; i++) {
      qInputs.add(TextEditingController());
    }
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
        setState(() => message = 'لطفاً پاسخ را بنویسید.');
        return;
      }
      final ok = matchAnswer(text, st.accepted);
      if (!ok) {
        setState(() {
          attempts++;
          message = attempts >= 3
              ? 'پاسخ‌ها صحیح نبود. لطفاً با مدیر خانواده تماس بگیرید.'
              : 'پاسخ با اطلاعات شجره مطابقت ندارد. دوباره تلاش کنید (تلاش باقی‌مانده: ${3 - attempts}).';
          if (attempts >= 3) {
            Navigator.pop(context);
          }
        });
        return;
      }
      _advanceStep(text);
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
            ? 'متأسفانه هویت شما تأیید نشد. با مدیر خانواده تماس بگیرید.'
            : 'برخی پاسخ‌ها صحیح نبود. دوباره بررسی کنید (تلاش باقی‌مانده: ${3 - attempts}).';
        if (attempts >= 3) {
          Navigator.pop(context);
        }
      });
      return;
    }
    SharedPreferences.getInstance().then((prefs) async {
      prefs.setBool('unlocked', true);
      prefs.setString('my_id', widget.personId);
      await Session.load();
      if (!mounted) return;
      Navigator.pop(context, true);
    });
  }

  void _advanceStep(String answer) {
    answers['$stepIndex'] = answer;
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
        if (!matchAnswer(answers['0']!, _cands(per))) ok = false;
      }
      if (ok && answers['1'] != null && answers['1']!.isNotEmpty && !iraqi) {
        final s = [per.surnameNow, per.surnameAtBirth].where((x) => x.isNotEmpty).toList();
        if (s.isEmpty || !matchAnswer(answers['1']!, s)) ok = false;
      }
      if (ok && answers['2'] != null && answers['2']!.isNotEmpty) {
        final f = per.fatherId.isNotEmpty ? data.byId(per.fatherId) : null;
        if (f == null || !matchAnswer(answers['2']!, _cands(f))) ok = false;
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
                    const Text('🧩 تأیید هویت گام‌به‌گام',
                        style: TextStyle(
                            color: Colors.white,
                            fontSize: 18,
                            fontWeight: FontWeight.bold)),
                    const SizedBox(height: 6),
                    Text('گام $current از $total',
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
                                if (autoSkip)
                                  Text(
                                    'این مورد در شجره‌ی شما ثبت نشده است — به گام بعد می‌رویم…',
                                    style: const TextStyle(
                                        color: Brand.textMuted, fontSize: 12),
                                  )
                                else
                                  TextField(
                                    controller: input,
                                    autofocus: true,
                                    enabled: !skipSurname,
                                    decoration:
                                        InputDecoration(hintText: st.hint),
                                    onSubmitted: (_) => _next(),
                                  ),
                                if (stepIndex == 1) ...[
                                  const SizedBox(height: 8),
                                  CheckboxListTile(
                                    value: iraqi,
                                    onChanged: (v) => setState(
                                        () => iraqi = v ?? false),
                                    title: const Text(
                                        'عراقی هستم و فامیلی ندارم (رد شود)',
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
                                    'افراد منطبق تا این مرحله: ${_candidatesSoFar()} نفر',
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
                          child: Text(autoSkip ? 'گام بعد' : 'تأیید و ادامه'),
                        ),
                      ] else ...[
                        const Card(
                          child: Padding(
                            padding: EdgeInsets.all(12),
                            child: Text(
                              'برای اطمینان از هویت شما، چند سؤال درباره‌ی بستگانتان می‌پرسیم. همه باید درست باشند.',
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

  void _autoSkip() {
    _advanceStep('');
  }
}
