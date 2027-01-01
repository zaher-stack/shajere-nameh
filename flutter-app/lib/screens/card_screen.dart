import 'package:flutter/material.dart';
import '../i18n.dart';
import '../view_scope.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../data.dart';
import '../engine.dart';
import '../privacy.dart';
import '../session.dart';

class CardScreen extends StatefulWidget {
  final String? personId;
  const CardScreen({super.key, this.personId});

  @override
  State<CardScreen> createState() => _CardScreenState();
}

class _CardScreenState extends State<CardScreen> {
  String? personId;

  @override
  void initState() {
    super.initState();
    if (widget.personId != null) {
      personId = widget.personId;
    } else {
      SharedPreferences.getInstance().then((prefs) {
        setState(() => personId = prefs.getString('my_id'));
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = AppData.instance;
    final p = personId != null ? data.byId(personId!) : null;
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_forward_rounded),
          onPressed: () => backView(context),
        ),
        title:       Text(tr('شناسنامه‌ی خانوادگی'))),
      body: p == null
          ?       Center(child: Text(tr('شخصی انتخاب نشده است')))
          : (isProtectedWoman(p) && !canViewFull(p, Session.myId, Session.isAdmin))
              ?       Center(
                  child: Padding(
                    padding: EdgeInsets.all(28),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.lock_rounded, size: 48, color: Colors.blueGrey),
                        SizedBox(height: 12),
                        Text(
                          tr('دسترسی به شناسنامه‌ی این عضو محدود است'),
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                        ),
                        SizedBox(height: 8),
                        Text(
                          tr('برای حفظ حریم خصوصی بانوان نسل‌های جدید، فقط بستگان نزدیک تا درجهٔ مجاز امکان مشاهده دارند.'),
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 12.5, height: 1.7),
                        ),
                      ],
                    ),
                  ),
                )
              : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Container(
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(18),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withOpacity(0.12),
                        blurRadius: 18,
                        offset: const Offset(0, 6),
                      ),
                    ],
                  ),
                  child: Column(
                    children: [
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(20),
                        decoration: const BoxDecoration(
                          color: Color(0xFF1D3557),
                          borderRadius: BorderRadius.vertical(
                              top: Radius.circular(18)),
                        ),
                        child: Column(
                          children:       [
                            Text(tr('شناسنامه‌ی خانوادگی'),
                                style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 18,
                                    fontWeight: FontWeight.bold)),
                            SizedBox(height: 6),
                            Text(tr('طایفه‌ی میر محمد خان — بگ‌زاده‌های بانه'),
                                style: TextStyle(
                                    color: Colors.white70, fontSize: 12)),
                          ],
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.all(18),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                                displayNameFor(p,
                                    myId: Session.myId,
                                    isAdmin: Session.isAdmin),
                                style: const TextStyle(
                                    fontSize: 22,
                                    fontWeight: FontWeight.bold,
                                    color: Color(0xFF1D3557))),
                            const SizedBox(height: 10),
                            _row(tr('جنسیت'),
                                p.gender == 'Male' ? tr('مرد') : p.gender == 'Female' ? tr('زن') : '—'),
                            if (p.subClanId != null)
                              _row(tr('شاخه'),
                                  data.clanById(p.subClanId!)?.displayName ?? '—'),
                            if (p.rootDistance != null)
                              _row(tr('نسل شما تا میرمحمد خان'), '${p.rootDistance}'),
                            if (p.fatherId.isNotEmpty)
                              _row(tr('پدر'), p.fatherId == Session.myId ? (data.byId(p.fatherId)?.displayName ?? '—') : displayNameFor(data.byId(p.fatherId) ?? p, myId: Session.myId, isAdmin: Session.isAdmin)),
                            if (p.motherId.isNotEmpty)
                              _row(tr('مادر'), displayNameFor(data.byId(p.motherId) ?? p, myId: Session.myId, isAdmin: Session.isAdmin)),
                            if (p.partnerName.isNotEmpty)
                              _row(
                                  tr('همسر'),
                                  p.partnerId.isNotEmpty
                                      ? displayNameFor(data.byId(p.partnerId) ?? p,
                                          myId: Session.myId,
                                          isAdmin: Session.isAdmin)
                                      : (Session.isAdmin ||
                                              p.id == Session.myId
                                          ? p.partnerName
                                          : '—')),
                            if (p.surnameAtBirth.isNotEmpty)
                              _row(tr('اصلیت'), p.surnameAtBirth),
                            if (data.childrenIds(p.id).isNotEmpty)
                              _row(
                                  tr('فرزندان'),
                                  data
                                      .childrenIds(p.id)
                                      .map((id) =>
                                          data.byId(id)?.displayName ?? '')
                                      .where((n) => n.isNotEmpty)
                                      .join('، ')),
                            const SizedBox(height: 12),
                            Builder(builder: (ctx) {
                              final paternal = lineageToRootPaternal(p);
                              final maternal = paternal == null
                                  ? lineageToRootMaternal(p)
                                  : null;
                              final line = paternal ?? maternal;
                              if (line == null || line.length < 2) {
                                return const SizedBox.shrink();
                              }
                              return Container(
                                width: double.infinity,
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: paternal != null
                                      ? Colors.blue.shade50
                                      : const Color(0xFFFFF6E5),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      paternal != null
                                          ? tr('مسیر نیاکان (شجره‌ی پدری):')
                                          : tr('اتصال از طریق شجره‌ی مادری:'),
                                      style: const TextStyle(
                                          fontWeight: FontWeight.bold),
                                    ),
                                    const SizedBox(height: 6),
                                    Text(
                                      line
                                          .map((id) => displayNameFor(
                                              data.byId(id) ?? p,
                                              myId: Session.myId,
                                              isAdmin: Session.isAdmin))
                                          .join(' ← '),
                                      style: const TextStyle(fontSize: 12, height: 2),
                                    ),
                                  ],
                                ),
                              );
                            }),
                          ],
                        ),
                      ),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: Colors.grey.shade100,
                          borderRadius: const BorderRadius.vertical(
                              bottom: Radius.circular(18)),
                        ),
                        child:       Text(
                          tr('این سند متعلق به شبکه‌ی خصوصی خانواده است · قابل انتشار نیست'),
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 10, color: Colors.grey),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
    );
  }

  Widget _row(String k, String v) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 110, child: Text(k, style: const TextStyle(color: Colors.grey))),
          Expanded(child: Text(v)),
        ],
      ),
    );
  }
}
