import 'package:flutter/material.dart';
import 'i18n.dart';
import 'data.dart';
import 'privacy.dart';
import 'session.dart';
import 'theme.dart';
import 'search/advanced_search_field.dart';
import 'search/search_options.dart';

Future<String?> showPersonPicker(BuildContext context,
    {String? title}) async {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
    builder: (_) => _PersonPickerSheet(title: title ?? tr('انتخاب شخص')),
  );
}

class _PersonPickerSheet extends StatefulWidget {
  final String title;
  const _PersonPickerSheet({required this.title});

  @override
  State<_PersonPickerSheet> createState() => _PersonPickerSheetState();
}

class _PersonPickerSheetState extends State<_PersonPickerSheet> {
  List<Person> results = [];

  void _search(String s, SearchOptions options) {
    final searchPrivacy =
        PersonSearchPrivacy(myId: Session.myId, isAdmin: Session.isAdmin);
    setState(() {
      results = s.trim().isEmpty
          ? []
          : AppData.instance
              .searchAdvanced(
                s,
                options: options,
                limit: 30,
                canSearchSensitive: searchPrivacy.canSearchDetails,
                visibleNameFields: searchPrivacy.publicNameFields,
              )
              .where(searchPrivacy.isVisible)
              .toList();
    });
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding:
          EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SizedBox(
        height: MediaQuery.of(context).size.height * 0.75,
        child: Column(
          children: [
            const SizedBox(height: 12),
            Text(widget.title,
                style:
                    const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
            Padding(
              padding: const EdgeInsets.all(12),
              child: AdvancedSearchField(
                storageKey: 'person-pick',
                autofocus: true,
                onChanged: _search,
                initialOptions: const SearchOptions(),
                textDirection: TextDirection.rtl,
                decoration:       InputDecoration(
                    hintText: tr('نام، سال، مکان یا اطلاعات مجاز را بنویسید…'),
                    prefixIcon: Icon(Icons.search_rounded)),
              ),
            ),
            Expanded(
              child: ListView.builder(
                itemCount: results.length,
                itemBuilder: (ctx, i) {
                  final p = results[i];
                  final visibleName = displayNameFor(p,
                      myId: Session.myId, isAdmin: Session.isAdmin);
                  return ListTile(
                    dense: true,
                    leading: CircleAvatar(
                      backgroundColor: Brand.teal.withOpacity(0.15),
                      child: Text(visibleName.characters.first,
                          style: const TextStyle(color: Brand.navy)),
                    ),
                    title: Text(visibleName,
                        style: const TextStyle(
                            fontSize: 13, fontWeight: FontWeight.bold)),
                    subtitle: Text(describeFor(p,
                        myId: Session.myId, isAdmin: Session.isAdmin)),
                    onTap: () => Navigator.pop(context, p.id),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
