import 'package:flutter/material.dart';
import '../i18n.dart';
import '../data.dart';
import '../invite_sheet.dart';
import '../privacy.dart';
import '../session.dart';
import '../theme.dart';
import '../view_scope.dart';
import '../search/advanced_search_field.dart';
import '../search/search_options.dart';

class InvitePickerScreen extends StatefulWidget {
  const InvitePickerScreen({super.key});

  @override
  State<InvitePickerScreen> createState() => _InvitePickerScreenState();
}

class _InvitePickerScreenState extends State<InvitePickerScreen> {
  final ctrl = TextEditingController();
  List<Person> results = [];

  @override
  void dispose() {
    ctrl.dispose();
    super.dispose();
  }

  void _search(String q, SearchOptions options) {
    final searchPrivacy =
        PersonSearchPrivacy(myId: Session.myId, isAdmin: Session.isAdmin);
    setState(() {
      results = q.trim().isEmpty
          ? []
          : AppData.instance
              .searchAdvanced(
                q,
                options: options,
                limit: 30,
                canSearchSensitive: searchPrivacy.canSearchDetails,
                visibleNameFields: searchPrivacy.publicNameFields,
              )
              .where((p) =>
                  searchPrivacy.isVisible(p) &&
                  canIssueInviteFor(p, Session.myId, Session.isAdmin))
              .toList();
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF4F1EC),
      body: Column(
        children: [
          Container(
            decoration: const BoxDecoration(
              gradient: Brand.gradient,
              borderRadius: BorderRadius.vertical(bottom: Radius.circular(22)),
            ),
            padding: EdgeInsets.fromLTRB(
                12, MediaQuery.of(context).padding.top + 8, 12, 14),
            child: Column(
              children: [
                Row(
                  children: [
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.arrow_forward_rounded,
                          color: Colors.white, size: 21),
                      onPressed: () => backView(context),
                    ),
                    const SizedBox(width: 4),
                    const Icon(Icons.card_giftcard_rounded,
                        color: Colors.white, size: 20),
                    const SizedBox(width: 8),
                          Expanded(
                      child: Text(tr('دعوت عضو جدید'),
                          style: TextStyle(
                              color: Colors.white,
                              fontSize: 17,
                              fontWeight: FontWeight.bold)),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                      Text(
                  tr('نام بستگانی را که می‌خواهید دعوت کنید جستجو کنید و برایش کد دعوت بسازید'),
                  style: TextStyle(color: Colors.white70, fontSize: 11),
                ),
                const SizedBox(height: 10),
                AdvancedSearchField(
                  storageKey: 'invite-picker',
                  controller: ctrl,
                  initialOptions: const SearchOptions(),
                  onChanged: _search,
                  textDirection: TextDirection.rtl,
                  decoration: InputDecoration(
                    hintText: tr('نام، سال، مکان یا اطلاعات مجاز…'),
                    prefixIcon: const Icon(Icons.search_rounded),
                    filled: true,
                    fillColor: Colors.white,
                    contentPadding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 10),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(16),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: results.isEmpty
                ?       Center(
                    child: Padding(
                      padding: EdgeInsets.all(24),
                      child: Text(
                        tr('نام فرد مورد نظر را بنویسید.\nفقط فرزندان پدری طایفه‌ی میر محمد خان می‌توانند دعوت شوند.'),
                        textAlign: TextAlign.center,
                        style: TextStyle(
                            color: Brand.textMuted,
                            height: 1.9,
                            fontSize: 12.5),
                      ),
                    ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.all(10),
                    itemCount: results.length,
                    itemBuilder: (ctx, i) {
                      final p = results[i];
                      final nm = displayNameFor(p,
                          myId: Session.myId, isAdmin: Session.isAdmin);
                      final member = isLineageMember(p);
                      return Card(
                        child: ListTile(
                          leading: CircleAvatar(
                            backgroundColor:
                                (member ? Brand.teal : Brand.textMuted)
                                    .withOpacity(0.15),
                            child: Text(nm.characters.first,
                                style: const TextStyle(
                                    color: Brand.navy,
                                    fontWeight: FontWeight.bold)),
                          ),
                          title: Text(nm,
                              style: const TextStyle(
                                  fontWeight: FontWeight.bold, fontSize: 13.5)),
                          subtitle: Text(
                            describeFor(p,
                                myId: Session.myId, isAdmin: Session.isAdmin),
                            style: const TextStyle(fontSize: 10.5),
                          ),
                          trailing: member
                              ? const Icon(Icons.card_giftcard_rounded,
                                  color: Brand.coral, size: 20)
                              : const Icon(Icons.block_rounded,
                                  color: Brand.textMuted, size: 18),
                          onTap: member
                              ? () => showInviteSheet(context, p)
                              : () {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                            SnackBar(
                                          content: Text(
                                              tr('نسل پدری این شخص به طایفهی میر محمد خان نمی‌رسد؛ امکان دعوت ندارد'))));
                                },
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
