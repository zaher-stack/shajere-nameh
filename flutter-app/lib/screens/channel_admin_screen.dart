import 'package:flutter/material.dart';
import '../channels.dart';
import '../data.dart';
import '../person_pick.dart';
import '../privacy.dart';
import '../session.dart';
import '../theme.dart';
import '../view_scope.dart';

class ChannelAdminScreen extends StatefulWidget {
  final ChannelDef? existing;
  const ChannelAdminScreen({super.key, this.existing});

  @override
  State<ChannelAdminScreen> createState() => _ChannelAdminScreenState();
}

class _ChannelAdminScreenState extends State<ChannelAdminScreen> {
  late ChannelDef def;
  final nameCtrl = TextEditingController();
  final descCtrl = TextEditingController();
  bool saving = false;
  final Set<String> expanded = {};
  Map<String, List<String>> childMap = {};
  List<String> roots = [];

  @override
  void initState() {
    super.initState();
    def = widget.existing ??
        ChannelDef(
            id: newId('ch'),
            name: '',
            by: Session.myId,
            managerId: Session.myId);
    nameCtrl.text = def.name;
    descCtrl.text = def.desc;
    _buildTree();
  }

  @override
  void dispose() {
    nameCtrl.dispose();
    descCtrl.dispose();
    super.dispose();
  }

  void _buildTree() {
    final data = AppData.instance;
    childMap = {};
    roots = [];
    if (def.anchorId.isEmpty) return;
    final seen = <String>{def.anchorId};
    final q = <String>[def.anchorId];
    final all = <String>[];
    while (q.isNotEmpty) {
      final cur = q.removeAt(0);
      all.add(cur);
      for (final ch in data.childrenIds(cur)) {
        if (seen.add(ch)) {
          childMap.putIfAbsent(cur, () => []).add(ch);
          q.add(ch);
        }
      }
    }
    roots = childMap[def.anchorId] ?? [];
    if (roots.isEmpty) roots = [def.anchorId];
  }

  bool _included(String id) {
    if (def.included.contains(id)) return true;
    if (def.excluded.contains(id)) return false;
    for (final ex in def.excludedSubtrees) {
      if (ex != id && descendsFrom(id, ex)) return false;
    }
    return descendsFrom(id, def.anchorId);
  }

  void _toggle(String id, bool val) {
    setState(() {
      if (val) {
        def.excluded.remove(id);
        if (!def.included.contains(id)) def.included.add(id);
      } else {
        def.included
            .removeWhere((x) => x == id || descendsFrom(x, id));
        if (descendsFrom(id, def.anchorId)) {
          if (!def.excluded.contains(id)) def.excluded.add(id);
          final kids = childMap[id] ?? const <String>[];
          if (kids.isNotEmpty && !def.excludedSubtrees.contains(id)) {
            def.excludedSubtrees.add(id); // کل زیرمجموعه هم حذف شود
          }
        }
      }
    });
  }

  void _toggleSubtree(String id, bool exclude) {
    setState(() {
      if (exclude) {
        def.excludedSubtrees.add(id);
        def.included.removeWhere((x) => descendsFrom(x, id));
      } else {
        def.excludedSubtrees.removeWhere((x) => x == id || descendsFrom(x, id));
      }
    });
  }

  List<List<dynamic>> _flatten() {
    final out = <List<dynamic>>[];
    void walk(String id, int depth) {
      out.add([id, depth]);
      if (!expanded.contains(id)) return;
      for (final k in childMap[id] ?? const <String>[]) {
        walk(k, depth + 1);
      }
    }

    for (final r in roots) {
      walk(r, 0);
    }
    return out;
  }

  Widget _treeRow(String id, int depth) {
    final data = AppData.instance;
    final p = data.byId(id);
    final kids = childMap[id] ?? [];
    final isOpen = expanded.contains(id);
    final inc = _included(id);
    final subExcluded = def.excludedSubtrees.any((x) => x == id);
    return Padding(
      padding: EdgeInsets.only(right: 8.0 + depth * 14.0, left: 4),
      child: Row(
        children: [
          if (kids.isNotEmpty)
            InkWell(
              onTap: () => setState(() {
                isOpen ? expanded.remove(id) : expanded.add(id);
              }),
              child: Padding(
                padding: const EdgeInsets.all(4),
                child: Icon(
                    isOpen
                        ? Icons.keyboard_arrow_down_rounded
                        : Icons.keyboard_arrow_left_rounded,
                    size: 18),
              ),
            )
          else
            const SizedBox(width: 26),
          Expanded(
            child: Text(
              p == null
                  ? id
                  : displayNameFor(p,
                      myId: Session.myId, isAdmin: Session.isAdmin),
              style: TextStyle(
                  fontSize: 12.5,
                  decoration: subExcluded ? TextDecoration.lineThrough : null),
            ),
          ),
          if (kids.isNotEmpty)
            Tooltip(
              message: subExcluded ? 'شامل‌کردن زیرمجموعه' : 'حذف زیرمجموعه',
              child: IconButton(
                visualDensity: VisualDensity.compact,
                icon: Icon(
                    subExcluded
                        ? Icons.subdirectory_arrow_left_rounded
                        : Icons.remove_circle_outline_rounded,
                    size: 17,
                    color: subExcluded ? Brand.coral : Brand.textMuted),
                onPressed: () => _toggleSubtree(id, !subExcluded),
              ),
            ),
          Checkbox(
            value: inc,
            visualDensity: VisualDensity.compact,
            onChanged: (v) => _toggle(id, v ?? false),
          ),
        ],
      ),
    );
  }

  List<Widget> _treeNodes(String id, int depth) {
    final data = AppData.instance;
    final p = data.byId(id);
    final kids = childMap[id] ?? [];
    final isOpen = expanded.contains(id);
    final inc = _included(id);
    final subExcluded = def.excludedSubtrees.any((x) => x == id);
    final rows = <Widget>[
      Padding(
        padding: EdgeInsets.only(right: 8.0 + depth * 14.0, left: 4),
        child: Row(
          children: [
            if (kids.isNotEmpty)
              InkWell(
                onTap: () => setState(() {
                  isOpen ? expanded.remove(id) : expanded.add(id);
                }),
                child: Padding(
                  padding: const EdgeInsets.all(4),
                  child: Icon(
                      isOpen
                          ? Icons.keyboard_arrow_down_rounded
                          : Icons.keyboard_arrow_left_rounded,
                      size: 18),
                ),
              )
            else
              const SizedBox(width: 26),
            Expanded(
              child: Text(
                p == null
                    ? id
                    : displayNameFor(p,
                        myId: Session.myId, isAdmin: Session.isAdmin),
                style: TextStyle(
                    fontSize: 12.5,
                    decoration:
                        subExcluded ? TextDecoration.lineThrough : null),
              ),
            ),
            if (kids.isNotEmpty)
              Tooltip(
                message: subExcluded ? 'شامل‌کردن زیرمجموعه' : 'حذف زیرمجموعه',
                child: IconButton(
                  visualDensity: VisualDensity.compact,
                  icon: Icon(
                      subExcluded
                          ? Icons.subdirectory_arrow_left_rounded
                          : Icons.remove_circle_outline_rounded,
                      size: 17,
                      color: subExcluded ? Brand.coral : Brand.textMuted),
                  onPressed: () => _toggleSubtree(id, !subExcluded),
                ),
              ),
            Checkbox(
              value: inc,
              visualDensity: VisualDensity.compact,
              onChanged: (v) => _toggle(id, v ?? false),
            ),
          ],
        ),
      ),
    ];
    if (isOpen) {
      for (final k in kids) {
        rows.addAll(_treeNodes(k, depth + 1));
      }
    }
    return rows;
  }

  Future<void> _save() async {
    if (nameCtrl.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('نام کانال را بنویسید')));
      return;
    }
    setState(() => saving = true);
    def.name = nameCtrl.text.trim();
    def.desc = descCtrl.text.trim();
    def.by = Session.myId;
    final ok = await ChannelRegistry.save(def);
    if (!mounted) return;
    setState(() => saving = false);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(ok ? 'کانال ذخیره شد ✓' : 'ذخیره نشد؛ اتصال را بررسی کنید')));
    if (ok) backView(context);
  }

  @override
  Widget build(BuildContext context) {
    final data = AppData.instance;
    final anchor = def.anchorId.isNotEmpty ? data.byId(def.anchorId) : null;
    final nodes = def.anchorId.isEmpty ? const <List<dynamic>>[] : _flatten();
    return Scaffold(
      backgroundColor: const Color(0xFFF4F1EC),
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_forward_rounded),
          onPressed: () => backView(context),
        ),
        title:
            Text(widget.existing == null ? 'ایجاد کانال جدید' : 'ویرایش کانال'),
      ),
      body: ListView.builder(
        padding: const EdgeInsets.all(14),
        itemCount: 4 + nodes.length + 1,
        itemBuilder: (ctx, i) {
          if (i == 0) {
            return Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: _card([
                _label('نام کانال'),
                TextField(
                    controller: nameCtrl,
                    decoration: const InputDecoration(
                        hintText: 'مثلاً: کانال آغال بگ')),
                const SizedBox(height: 12),
                _label('توضیحات'),
                TextField(
                    controller: descCtrl,
                    maxLines: 2,
                    decoration:
                        const InputDecoration(hintText: 'توضیح کوتاه…')),
                const SizedBox(height: 12),
                _label('نوع'),
                const SizedBox(height: 6),
                Row(
                  children: [
                    _chip('کانال', def.kind == 'channel',
                        () => setState(() => def.kind = 'channel')),
                    const SizedBox(width: 8),
                    _chip('گروه', def.kind == 'group',
                        () => setState(() => def.kind = 'group')),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                    def.kind == 'channel'
                        ? 'در کانال فقط مدیر/شورا پیام می‌فرستد'
                        : 'در گروه همه‌ی اعضا می‌توانند پیام بفرستند',
                    style: const TextStyle(fontSize: 9.5, color: Brand.textMuted)),
                const SizedBox(height: 12),
                _label('دسترسی'),
                const SizedBox(height: 6),
                Row(
                  children: [
                    _chip('خصوصی (فقط اعضا)', def.mode == 'private',
                        () => setState(() => def.mode = 'private')),
                    const SizedBox(width: 8),
                    _chip('باز (عضویت اختیاری)', def.mode == 'open',
                        () => setState(() => def.mode = 'open')),
                  ],
                ),
              ]),
            );
          }
          if (i == 1) {
            return Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: _card([
                _label(
                    'زیرمجموعه‌ی خونی (افراد این شخص و فرزندانش خودکار عضو می‌شوند)'),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 10),
                        decoration: BoxDecoration(
                            color: const Color(0xFFEAF4F2),
                            borderRadius: BorderRadius.circular(12)),
                        child: Text(
                            anchor == null
                                ? 'شخصی انتخاب نشده'
                                : displayNameFor(anchor,
                                    myId: Session.myId,
                                    isAdmin: Session.isAdmin),
                            style: const TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.bold)),
                      ),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton.icon(
                      icon: const Icon(Icons.person_search_rounded, size: 18),
                      label: const Text('انتخاب'),
                      onPressed: () async {
                        final id = await showPersonPicker(context,
                            title: 'انتخاب سرگروه (مثلاً آغال بگ)');
                        if (id != null) {
                          setState(() {
                            def.anchorId = id;
                            expanded.clear();
                            _buildTree();
                          });
                        }
                      },
                    ),
                  ],
                ),
                if (def.anchorId.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Text(
                          'اعضای زیرمجموعه (${childMap.values.fold<int>(0, (a, b) => a + b.length)} نفر)',
                          style: const TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.bold)),
                      const Spacer(),
                      TextButton(
                        onPressed: () => setState(
                            () => expanded.addAll(childMap.keys)),
                        child: const Text('بازکردن همه',
                            style: TextStyle(fontSize: 11)),
                      ),
                    ],
                  ),
                ],
              ]),
            );
          }
          if (i >= 2 && i < 2 + nodes.length) {
            return _treeRow(nodes[i - 2][0] as String, nodes[i - 2][1] as int);
          }
          if (i == 2 + nodes.length) {
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: _card([
                _label('افراد اضافه (خارج از زیرمجموعه)'),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final id in def.included)
                      Chip(
                        label: Text(
                            displayNameFor(data.byId(id) ?? Person(
                                id: id, name: id, given: '', surnameNow: '', surnameAtBirth: '', nickname: '', gender: '', deceased: false, fatherId: '', motherId: '', partnerId: '', partnerName: '', birthYear: '', birthPlace: '', bio: '', mobile: '', address: '', profession: ''),
                                myId: Session.myId,
                                isAdmin: Session.isAdmin),
                            style: const TextStyle(fontSize: 11)),
                        onDeleted: () =>
                            setState(() => def.included.remove(id)),
                      ),
                    ActionChip(
                      avatar:
                          const Icon(Icons.person_add_rounded, size: 16),
                      label: const Text('افزودن'),
                      onPressed: () async {
                        final id = await showPersonPicker(context);
                        if (id != null) {
                          setState(() => def.included.add(id));
                        }
                      },
                    ),
                  ],
                ),
              ]),
            );
          }
          if (i == 3 + nodes.length) {
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: _card([
                _label('مدیر کانال'),
                _pickRow(data.byId(def.managerId), () async {
                  final id =
                      await showPersonPicker(context, title: 'مدیر کانال');
                  if (id != null) setState(() => def.managerId = id);
                }),
                const SizedBox(height: 12),
                _label('شورای کانال'),
                _pickRow(data.byId(def.councilId), () async {
                  final id =
                      await showPersonPicker(context, title: 'شورای کانال');
                  if (id != null) setState(() => def.councilId = id);
                }),
              ]),
            );
          }
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                  backgroundColor: Brand.navy,
                  padding: const EdgeInsets.symmetric(vertical: 14)),
              icon: const Icon(Icons.save_rounded),
              label: Text(saving ? 'در حال ذخیره…' : 'ذخیره‌ی کانال',
                  style: const TextStyle(fontSize: 14)),
              onPressed: saving ? null : _save,
            ),
          );
        },
      ),
    );
  }

  Widget _pickRow(Person? p, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0xFFE0DAD2))),
        child: Row(
          children: [
            Expanded(
              child: Text(
                  p == null
                      ? 'انتخاب کنید…'
                      : displayNameFor(p,
                          myId: Session.myId, isAdmin: Session.isAdmin),
                  style: const TextStyle(fontSize: 12.5)),
            ),
            const Icon(Icons.chevron_left_rounded, size: 18),
          ],
        ),
      ),
    );
  }

  Widget _card(List<Widget> children) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: const Color(0xFFE8E2D8))),
      child: Column(
          crossAxisAlignment: CrossAxisAlignment.start, children: children),
    );
  }

  Widget _label(String t) => Text(t,
      style: const TextStyle(
          fontSize: 11.5, fontWeight: FontWeight.bold, color: Brand.navy));

  Widget _chip(String t, bool sel, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
            color: sel ? Brand.teal : const Color(0xFFF0EDE7),
            borderRadius: BorderRadius.circular(18)),
        child: Text(t,
            style: TextStyle(
                fontSize: 11,
                color: sel ? Colors.white : Colors.black87,
                fontWeight: sel ? FontWeight.bold : FontWeight.normal)),
      ),
    );
  }
}
