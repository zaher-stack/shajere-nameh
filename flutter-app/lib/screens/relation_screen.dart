import 'package:flutter/material.dart';
import '../data.dart';
import '../privacy.dart';
import '../kinship.dart';
import '../relation_paths.dart';
import '../session.dart';
import '../engine.dart';
import '../theme.dart';

class RelationScreen extends StatefulWidget {
  final String? initialA;
  const RelationScreen({super.key, this.initialA});

  @override
  State<RelationScreen> createState() => _RelationScreenState();
}

class _PersonPicker extends StatelessWidget {
  final String label;
  final Person? selected;
  final ValueChanged<Person> onPick;
  final ValueChanged<String> onQuery;
  final List<Person> suggestions;

  const _PersonPicker({
    required this.label,
    required this.selected,
    required this.onPick,
    required this.onQuery,
    required this.suggestions,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label,
            style:
                const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
        const SizedBox(height: 6),
        if (selected != null)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: const Color(0xFFEAF4F2),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                const Icon(Icons.person_rounded, color: Brand.teal, size: 18),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                      displayNameFor(selected!,
                          myId: Session.myId, isAdmin: Session.isAdmin),
                      style: const TextStyle(
                          fontWeight: FontWeight.bold, fontSize: 13)),
                ),
                IconButton(
                  icon: const Icon(Icons.close_rounded, size: 18),
                  onPressed: () => onPick(Person(
                      id: '', name: '', given: '', surnameNow: '',
                      surnameAtBirth: '', nickname: '', gender: '',
                      deceased: false, fatherId: '', motherId: '',
                      partnerId: '', partnerName: '', birthYear: '',
                      birthPlace: '', bio: '', mobile: '', address: '',
                      profession: '')),
                ),
              ],
            ),
          )
        else
          TextField(
            onChanged: onQuery,
            decoration: const InputDecoration(
              hintText: 'نام را بنویسید…',
              prefixIcon: Icon(Icons.search_rounded),
            ),
          ),
        if (selected == null && suggestions.isNotEmpty)
          Container(
            margin: const EdgeInsets.only(top: 4),
            constraints: const BoxConstraints(maxHeight: 190),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFFE0DAD2)),
            ),
            child: ListView(
              shrinkWrap: true,
              children: [
                for (final s in suggestions.take(6))
                  ListTile(
                    dense: true,
                    title: Text(
                        displayNameFor(s,
                            myId: Session.myId, isAdmin: Session.isAdmin),
                        style: const TextStyle(
                            fontSize: 12.5, fontWeight: FontWeight.bold)),
                    subtitle: Text(
                        describeFor(s,
                            myId: Session.myId, isAdmin: Session.isAdmin),
                        style: const TextStyle(fontSize: 10)),
                    onTap: () => onPick(s),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

class _RelationScreenState extends State<RelationScreen> {
  Person? a;
  Person? b;
  List<Person> sugA = [];
  List<Person> sugB = [];
  String result = '';

  @override
  void initState() {
    super.initState();
    if (widget.initialA != null) {
      a = AppData.instance.byId(widget.initialA!);
    }
  }

  void _calc() {
    if (a == null || b == null) {
      setState(() => result = 'ابتدا هر دو نفر را از فهرست پیشنهادی انتخاب کنید.');
      return;
    }
    setState(() {
      result = kinship(a!, b!,
              you: displayNameFor(a!,
                  myId: Session.myId, isAdmin: Session.isAdmin))
          .term;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('🔗 نسبت دو نفر')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _PersonPicker(
            label: 'نفر اول',
            selected: a,
            suggestions: sugA,
            onPick: (p) => setState(() {
              a = p.id.isEmpty ? null : p;
              sugA = [];
            }),
            onQuery: (q) => setState(() {
              sugA = q.trim().isEmpty ? [] : AppData.instance.search(q, limit: 6);
            }),
          ),
          const SizedBox(height: 14),
          _PersonPicker(
            label: 'نفر دوم',
            selected: b,
            suggestions: sugB,
            onPick: (p) => setState(() {
              b = p.id.isEmpty ? null : p;
              sugB = [];
            }),
            onQuery: (q) => setState(() {
              sugB = q.trim().isEmpty ? [] : AppData.instance.search(q, limit: 6);
            }),
          ),
          const SizedBox(height: 16),
          ElevatedButton.icon(
            icon: const Icon(Icons.link_rounded),
            label: const Text('محاسبه‌ی نسبت'),
            onPressed: _calc,
          ),
          const SizedBox(height: 16),
          if (result.isNotEmpty) ...[
            Card(
              color: Colors.green.shade50,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  children: [
                    if (a != null && b != null)
                      Text(
                        '${displayNameFor(a!, myId: Session.myId, isAdmin: Session.isAdmin)} و ${displayNameFor(b!, myId: Session.myId, isAdmin: Session.isAdmin)}',
                        style: const TextStyle(
                            fontSize: 12, color: Brand.textMuted),
                      ),
                    const SizedBox(height: 8),
                    Text(result,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                            fontSize: 16,
                            height: 1.8,
                            fontWeight: FontWeight.bold)),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            if (a != null && b != null)
              RelationPathsCard(aId: a!.id, bId: b!.id),
          ],
        ],
      ),
    );
  }
}
