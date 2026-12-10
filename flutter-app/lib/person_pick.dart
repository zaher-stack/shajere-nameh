import 'package:flutter/material.dart';
import 'data.dart';
import 'privacy.dart';
import 'session.dart';
import 'theme.dart';

Future<String?> showPersonPicker(BuildContext context,
    {String title = 'انتخاب شخص'}) async {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
    builder: (_) => _PersonPickerSheet(title: title),
  );
}

class _PersonPickerSheet extends StatefulWidget {
  final String title;
  const _PersonPickerSheet({required this.title});

  @override
  State<_PersonPickerSheet> createState() => _PersonPickerSheetState();
}

class _PersonPickerSheetState extends State<_PersonPickerSheet> {
  String q = '';
  List<Person> results = [];

  void _search(String s) {
    q = s;
    setState(() {
      results = s.trim().isEmpty ? [] : AppData.instance.search(s, limit: 30);
    });
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(
          bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SizedBox(
        height: MediaQuery.of(context).size.height * 0.75,
        child: Column(
          children: [
            const SizedBox(height: 12),
            Text(widget.title,
                style: const TextStyle(
                    fontWeight: FontWeight.bold, fontSize: 15)),
            Padding(
              padding: const EdgeInsets.all(12),
              child: TextField(
                autofocus: true,
                onChanged: _search,
                decoration: const InputDecoration(
                    hintText: 'نام را بنویسید…',
                    prefixIcon: Icon(Icons.search_rounded)),
              ),
            ),
            Expanded(
              child: ListView.builder(
                itemCount: results.length,
                itemBuilder: (ctx, i) {
                  final p = results[i];
                  return ListTile(
                    dense: true,
                    leading: CircleAvatar(
                      backgroundColor: Brand.teal.withOpacity(0.15),
                      child: Text(p.displayName.characters.first,
                          style: const TextStyle(color: Brand.navy)),
                    ),
                    title: Text(
                        displayNameFor(p,
                            myId: Session.myId, isAdmin: Session.isAdmin),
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
