import 'package:flutter/material.dart';
import '../i18n.dart';
import '../view_scope.dart';
import '../data.dart';
import '../privacy.dart';
import '../kinship.dart';
import '../relation_paths.dart';
import '../session.dart';
import '../theme.dart';
import '../search/advanced_search_field.dart';
import '../search/search_options.dart';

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
  final void Function(String query, SearchOptions options) onQuery;
  final List<Person> suggestions;
  final VoidCallback? onMe;

  const _PersonPicker({
    required this.label,
    required this.selected,
    required this.onPick,
    required this.onQuery,
    required this.suggestions,
    this.onMe,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(label,
                style:
                    const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
            const Spacer(),
            if (onMe != null && selected == null)
              GestureDetector(
                onTap: onMe,
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                  decoration: BoxDecoration(
                    color: Brand.teal.withOpacity(0.12),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child:       Text(tr('من'),
                      style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.bold,
                          color: Brand.teal)),
                ),
              ),
          ],
        ),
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
          AdvancedSearchField(
            storageKey: 'relation-search',
            onChanged: onQuery,
            initialOptions: const SearchOptions(),
            textDirection: TextDirection.rtl,
            decoration:       InputDecoration(
              hintText: tr('نام، سال، مکان یا اطلاعات مجاز را بنویسید…'),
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
  String extra = '';

  @override
  void initState() {
    super.initState();
    if (widget.initialA != null) {
      a = AppData.instance.byId(widget.initialA!);
    }
  }

  void _calc() {
    if (a == null || b == null) {
      setState(() => result = tr('ابتدا هر دو نفر را از فهرست پیشنهادی انتخاب کنید.'));
      return;
    }
    setState(() {
      result = kinship(a!, b!,
              you: displayNameFor(a!,
                  myId: Session.myId, isAdmin: Session.isAdmin))
          .term;
      // زوج‌هایی که علاوه بر زن و شوهری نسبت خونی دیگری هم دارند
      extra = '';
      final partnered =
          a!.partnerId == b!.id || b!.partnerId == a!.id;
      if (partnered) {
        final tA = bloodKinshipTerm(b!, a!);
        final tB = bloodKinshipTerm(a!, b!);
        if (tA != null && tB != null) {
          extra = trf('علاوه بر زن و شوهری، {0} و {1}ِ یکدیگر نیز هستند.', [tA, tB]);
        }
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_forward_rounded),
          onPressed: () => backView(context),
        ),
        title:       Text(tr('🔗 نسبت دو نفر'))),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            color: const Color(0xFFEAF4F2),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                children:       [
                  Icon(Icons.lightbulb_rounded, size: 17, color: Brand.teal),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      tr('هر دو نفر را انتخاب کنید تا نسبت کامل، شجره‌ی هر دو و نقطه‌ی اشتراکشان نمایش داده شود. برای مقایسه با خودتان، دکمه‌ی «من» را بزنید.'),
                      style: TextStyle(fontSize: 11, height: 1.8),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          _PersonPicker(
            label: tr('نفر اول'),
            selected: a,
            suggestions: sugA,
            onMe: () {
              final me = AppData.instance.byId(Session.myId);
              if (me != null) {
                setState(() {
                  a = me;
                  sugA = [];
                });
              }
            },
            onPick: (p) => setState(() {
              a = p.id.isEmpty ? null : p;
              sugA = [];
            }),
            onQuery: (q, options) {
              final searchPrivacy = PersonSearchPrivacy(
                  myId: Session.myId, isAdmin: Session.isAdmin);
              setState(() {
                sugA = q.trim().isEmpty
                    ? []
                    : AppData.instance.searchAdvanced(
                        q,
                        options: options,
                        limit: 6,
                        canSearchSensitive: searchPrivacy.canSearchDetails,
                        visibleNameFields: searchPrivacy.publicNameFields,
                      );
              });
            },
          ),
          const SizedBox(height: 14),
          _PersonPicker(
            label: tr('نفر دوم'),
            selected: b,
            suggestions: sugB,
            onMe: () {
              final me = AppData.instance.byId(Session.myId);
              if (me != null) {
                setState(() {
                  b = me;
                  sugB = [];
                });
              }
            },
            onPick: (p) => setState(() {
              b = p.id.isEmpty ? null : p;
              sugB = [];
            }),
            onQuery: (q, options) {
              final searchPrivacy = PersonSearchPrivacy(
                  myId: Session.myId, isAdmin: Session.isAdmin);
              setState(() {
                sugB = q.trim().isEmpty
                    ? []
                    : AppData.instance.searchAdvanced(
                        q,
                        options: options,
                        limit: 6,
                        canSearchSensitive: searchPrivacy.canSearchDetails,
                        visibleNameFields: searchPrivacy.publicNameFields,
                      );
              });
            },
          ),
          const SizedBox(height: 16),
          ElevatedButton.icon(
            icon: const Icon(Icons.link_rounded),
            label:       Text(tr('محاسبه‌ی نسبت')),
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
                        trf('{0} و {1}', [displayNameFor(a!, myId: Session.myId, isAdmin: Session.isAdmin), displayNameFor(b!, myId: Session.myId, isAdmin: Session.isAdmin)]),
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
                    if (extra.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Text(extra,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                              fontSize: 13,
                              height: 1.8,
                              color: Brand.teal,
                              fontWeight: FontWeight.w600)),
                    ],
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
