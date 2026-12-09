import 'package:flutter/material.dart';
import '../data.dart';
import '../engine.dart';

class RelationScreen extends StatefulWidget {
  final String? initialA;
  const RelationScreen({super.key, this.initialA});

  @override
  State<RelationScreen> createState() => _RelationScreenState();
}

class _RelationScreenState extends State<RelationScreen> {
  final aCtrl = TextEditingController();
  final bCtrl = TextEditingController();
  String result = '';

  @override
  void initState() {
    super.initState();
    if (widget.initialA != null) {
      aCtrl.text = AppData.instance.byId(widget.initialA!)?.displayName ?? '';
    }
  }

  @override
  void dispose() {
    aCtrl.dispose();
    bCtrl.dispose();
    super.dispose();
  }

  Person? _resolve(String q) {
    final data = AppData.instance;
    final p = data.byId(q.trim());
    if (p != null) return p;
    final res = data.search(q, limit: 1);
    return res.isNotEmpty ? res.first : null;
  }

  void _calc() {
    final a = _resolve(aCtrl.text);
    final b = _resolve(bCtrl.text);
    if (a == null || b == null) {
      setState(() => result = 'یکی از افراد پیدا نشد. نام کامل‌تری بنویسید.');
      return;
    }
    setState(() {
      result = '${a.displayName} و ${b.displayName}\n\n${relationship(a, b)}';
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('نسبت دو نفر')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextField(
            controller: aCtrl,
            decoration: const InputDecoration(labelText: 'نفر اول (نام)'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: bCtrl,
            decoration: const InputDecoration(labelText: 'نفر دوم (نام)'),
          ),
          const SizedBox(height: 16),
          ElevatedButton(onPressed: _calc, child: const Text('محاسبه‌ی نسبت')),
          const SizedBox(height: 16),
          if (result.isNotEmpty)
            Card(
              color: Colors.green.shade50,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Text(result,
                    style: const TextStyle(fontSize: 16, height: 1.8)),
              ),
            ),
        ],
      ),
    );
  }
}
