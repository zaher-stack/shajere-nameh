import 'dart:async';
import '../i18n.dart';
import 'package:flutter/material.dart';
import '../view_scope.dart';
import '../data.dart';
import '../privacy.dart';
import '../session.dart';
import '../theme.dart';
import '../search/advanced_search_field.dart';
import '../search/search_options.dart';
import 'person_screen.dart';

class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key});

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final ctrl = TextEditingController();
  List<Person> results = [];
  bool searched = false;
  SearchOptions _searchOptions = const SearchOptions();
  Timer? _debounce;

  @override
  void dispose() {
    _debounce?.cancel();
    ctrl.dispose();
    super.dispose();
  }

  void _onChanged(String q, SearchOptions options) {
    _searchOptions = options;
    _debounce?.cancel();
    // AdvancedSearchField خودش 160ms debounce دارد؛ اجرای فوری برای حذف تأخیر دوبرابر
    _run(q);
  }

  void _run(String q) {
    final searchPrivacy =
        PersonSearchPrivacy(myId: Session.myId, isAdmin: Session.isAdmin);
    setState(() {
      results = AppData.instance
          .searchAdvanced(
            q,
            options: _searchOptions,
            canSearchSensitive: searchPrivacy.canSearchDetails,
            visibleNameFields: searchPrivacy.publicNameFields,
          )
          .where(searchPrivacy.isVisible)
          .toList();
      searched = q.trim().isNotEmpty;
    });
  }

  Color _avatarColor(Person p) {
    const colors = [
      Color(0xFF2A9D8F),
      Color(0xFFE76F51),
      Color(0xFF6D597A),
      Color(0xFFB07D62),
      Color(0xFF16324F),
      Color(0xFF457B9D),
    ];
    return colors[p.displayName.hashCode.abs() % colors.length];
  }

  @override
  Widget build(BuildContext context) {
    final topPad = MediaQuery.paddingOf(context).top;
    return RepaintBoundary(
      key: const ValueKey('SearchScreen'),
      child: Column(
        children: [
          Container(
            decoration: const BoxDecoration(
              gradient: Brand.gradient,
              borderRadius: BorderRadius.vertical(bottom: Radius.circular(24)),
            ),
          padding: EdgeInsets.fromLTRB(16, topPad > 0 ? topPad + 14 : 20, 16, 18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
                    Text(tr('🔍 جستجو در شجره'),
                  style: TextStyle(
                      color: Colors.white,
                      fontSize: 21,
                      fontWeight: FontWeight.bold)),
              const SizedBox(height: 14),
              AdvancedSearchField(
                controller: ctrl,
                storageKey: 'main-search',
                initialOptions: _searchOptions,
                onChanged: _onChanged,
                autofocus: false,
                textDirection: TextDirection.rtl,
                onSubmitted: (_) => _run(ctrl.text),
                decoration:       InputDecoration(
                  hintText: tr('نام، سال، مکان، تماس یا زندگینامه…'),
                  prefixIcon: Icon(Icons.search_rounded),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: !searched
              ?       Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text('👨‍👩‍👧‍👦', style: TextStyle(fontSize: 44)),
                      SizedBox(height: 10),
                      Text(tr('نام فرد موردنظر را بنویسید'),
                          style: TextStyle(color: Brand.textMuted)),
                      SizedBox(height: 4),
                      Text(tr('مثلاً: رضا احمدی'),
                          style:
                              TextStyle(color: Brand.textMuted, fontSize: 12)),
                    ],
                  ),
                )
              : results.isEmpty
                  ?       Center(
                      child: Text(tr('موردی پیدا نشد'),
                          style: TextStyle(color: Brand.textMuted)))
                  : ListView.builder(
                      padding: const EdgeInsets.only(top: 8, bottom: 16),
                      itemCount: results.length,
                      itemBuilder: (ctx, i) {
                        final p = results[i];
                        final nm = displayNameFor(p,
                            myId: Session.myId, isAdmin: Session.isAdmin);
                        return Card(
                          child: ListTile(
                            contentPadding: const EdgeInsets.symmetric(
                                horizontal: 16, vertical: 6),
                            leading: CircleAvatar(
                              radius: 26,
                              backgroundColor:
                                  _avatarColor(p).withOpacity(0.16),
                              child: Text(nm.characters.first,
                                  style: TextStyle(
                                      color: _avatarColor(p),
                                      fontSize: 19,
                                      fontWeight: FontWeight.bold)),
                            ),
                            title: Text.rich(
                              TextSpan(
                                text: nm,
                                style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 16.5),
                                children: [
                                  if (p.deceased)
                                          TextSpan(
                                      text: tr('  مرحوم'),
                                      style: TextStyle(
                                          fontSize: 10.5,
                                          color: Brand.textMuted,
                                          fontWeight: FontWeight.normal),
                                    ),
                                ],
                              ),
                            ),
                            subtitle: Text(
                              describeFor(p,
                                  myId: Session.myId, isAdmin: Session.isAdmin),
                              style: const TextStyle(
                                  fontSize: 13, color: Brand.textMuted),
                            ),
                            trailing: const Icon(Icons.chevron_left_rounded,
                                color: Brand.textMuted),
                            onTap: () =>
                                openView(context, PersonScreen(personId: p.id)),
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
