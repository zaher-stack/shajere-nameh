import 'dart:async';
import 'package:flutter/material.dart';
import '../view_scope.dart';
import '../data.dart';
import '../privacy.dart';
import '../session.dart';
import '../theme.dart';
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
  Timer? _debounce;

  @override
  void dispose() {
    _debounce?.cancel();
    ctrl.dispose();
    super.dispose();
  }

  void _onChanged(String q) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 220), () => _run(q));
  }

  void _run(String q) {
    setState(() {
      results = AppData.instance.search(q);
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
    return Column(
      children: [
        Container(
          decoration: const BoxDecoration(
            gradient: Brand.gradient,
            borderRadius: BorderRadius.vertical(bottom: Radius.circular(24)),
          ),
          padding: const EdgeInsets.fromLTRB(16, 44, 16, 18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('🔍 جستجو در شجره',
                  style: TextStyle(
                      color: Colors.white,
                      fontSize: 19,
                      fontWeight: FontWeight.bold)),
              const SizedBox(height: 12),
              TextField(
                controller: ctrl,
                onChanged: _onChanged,
                autofocus: false,
                decoration: const InputDecoration(
                  hintText: 'نام، نام خانوادگی یا روستا…',
                  prefixIcon: Icon(Icons.search_rounded),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: !searched
              ? const Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text('👨‍👩‍👧‍👦', style: TextStyle(fontSize: 44)),
                      SizedBox(height: 10),
                      Text('نام فرد موردنظر را بنویسید',
                          style: TextStyle(color: Brand.textMuted)),
                      SizedBox(height: 4),
                      Text('مثلاً: رضا احمدی',
                          style: TextStyle(color: Brand.textMuted, fontSize: 12)),
                    ],
                  ),
                )
              : results.isEmpty
                  ? const Center(
                      child: Text('موردی پیدا نشد',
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
                            leading: CircleAvatar(
                              backgroundColor: _avatarColor(p).withOpacity(0.16),
                              child: Text(nm.characters.first,
                                  style: TextStyle(
                                      color: _avatarColor(p),
                                      fontWeight: FontWeight.bold)),
                            ),
                            title: Text.rich(
                              TextSpan(
                                text: nm,
                                style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 14.5),
                                children: [
                                  if (p.deceased)
                                    const TextSpan(
                                      text: '  مرحوم',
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
                                  myId: Session.myId,
                                  isAdmin: Session.isAdmin),
                              style: const TextStyle(
                                  fontSize: 11.5, color: Brand.textMuted),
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
    );
  }
}
