import 'package:flutter/material.dart';
import '../i18n.dart';
import '../channels.dart';
import '../chat_transport.dart';
import '../data.dart';
import '../person_pick.dart';
import '../privacy.dart';
import '../session.dart';
import '../theme.dart';
import '../view_scope.dart';
import 'telegram_chat_widgets.dart';

class ChannelAdminScreen extends StatefulWidget {
  final ChannelDef? existing;
  final String? initialAnchorId;
  final String? initialName;
  final String? initialKind;

  const ChannelAdminScreen({
    super.key,
    this.existing,
    this.initialAnchorId,
    this.initialName,
    this.initialKind,
  });

  @override
  State<ChannelAdminScreen> createState() => _ChannelAdminScreenState();
}

class _ChannelAdminScreenState extends State<ChannelAdminScreen> {
  late ChannelDef def;
  final nameCtrl = TextEditingController();
  final descCtrl = TextEditingController();
  final treeSearchCtrl = TextEditingController();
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
          name: widget.initialName ?? '',
          kind: widget.initialKind ?? 'group',
          anchorId: widget.initialAnchorId ?? '',
          by: Session.myId,
          managerId: Session.myId,
        );
    nameCtrl.text = def.name;
    descCtrl.text = def.desc;
    _buildTree();
    // بازکردن خودکار سطح اول برای تجربهٔ سریع‌تر
    if (roots.length <= 12) {
      expanded.addAll(roots);
    }
  }

  @override
  void dispose() {
    nameCtrl.dispose();
    descCtrl.dispose();
    treeSearchCtrl.dispose();
    super.dispose();
  }

  void _buildTree() {
    final data = AppData.instance;
    childMap = {};
    roots = [];
    if (def.anchorId.isEmpty) return;
    final seen = <String>{def.anchorId};
    final q = <String>[def.anchorId];
    while (q.isNotEmpty) {
      final cur = q.removeAt(0);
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

  Set<String> _subtreeOf(String id) {
    final out = <String>{id};
    final q = <String>[id];
    final data = AppData.instance;
    while (q.isNotEmpty) {
      final cur = q.removeAt(0);
      for (final ch in data.childrenIds(cur)) {
        if (out.add(ch)) q.add(ch);
      }
    }
    return out;
  }

  bool _isIncluded(String id) {
    if (def.included.contains(id)) return true;
    if (def.excluded.contains(id)) return false;
    for (final ex in def.excludedSubtrees) {
      if (ex == id || descendsFrom(id, ex)) return false;
    }
    return def.anchorId.isNotEmpty && descendsFrom(id, def.anchorId);
  }

  /// وضعیت سه‌حالتهٔ چک‌باکس شاخه (همه / بخشی / هیچ‌کدام)
  bool? _branchCheckState(String id) {
    final kids = childMap[id] ?? const <String>[];
    final selfIn = _isIncluded(id);
    if (kids.isEmpty) return selfIn;
    final sub = _subtreeOf(id);
    var inCount = 0;
    for (final x in sub) {
      if (_isIncluded(x)) inCount++;
    }
    if (inCount == 0) return false;
    if (inCount == sub.length) return true;
    return null; // حالت نیمه‌انتخاب‌شده (برخی زیرمجموعه‌ها تیک دارند)
  }

  /// انتخاب/لغو انتخاب آبشاری: یک شاخه که تیک بخورد همهٔ زیرمجموعه‌ها تیک می‌خورند
  void _toggleBranch(String id, bool val) {
    final sub = _subtreeOf(id);
    setState(() {
      if (val) {
        def.excluded.removeAllWhere((x) => sub.contains(x));
        def.excludedSubtrees.removeWhere((x) => x == id || descendsFrom(x, id));
        // اگر داخل anchor اصلی نیستند، به‌صورت دستی اضافه شوند
        for (final x in sub) {
          if (def.anchorId.isEmpty || !descendsFrom(x, def.anchorId)) {
            if (!def.included.contains(x)) def.included.add(x);
          } else {
            // اگر یکی از والدین در excludedSubtrees بوده، این شخص و زیرمجموعه باید included شوند
            final blockedByParent =
                def.excludedSubtrees.any((ex) => ex != x && descendsFrom(x, ex));
            if (blockedByParent && !def.included.contains(x)) {
              def.included.add(x);
            }
          }
        }
      } else {
        def.included.removeWhere((x) => sub.contains(x));
        if (def.anchorId.isNotEmpty && descendsFrom(id, def.anchorId)) {
          if (!def.excluded.contains(id)) def.excluded.add(id);
          if ((childMap[id] ?? const []).isNotEmpty &&
              !def.excludedSubtrees.contains(id)) {
            def.excludedSubtrees.add(id);
          }
        }
      }
    });
  }

  /// افزودن دسته‌ای تمام زیرمجموعه‌های یک شاخهٔ دیگر به `def.included`
  Future<void> _bulkAddExtraBranch() async {
    final picked = await showPersonPicker(
      context,
      title: tr('انتخاب سرشاخه برای افزودن دسته‌ای'),
    );
    if (picked == null || !mounted) return;
    final sub = _subtreeOf(picked);
    final p = AppData.instance.byId(picked);
    final label = p == null
        ? picked
        : displayNameFor(p, myId: Session.myId, isAdmin: Session.isAdmin);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title:       Text(tr('افزودن دسته‌ای شاخه')),
        content: Text(
          trf('شخص «{0}» و تمام {1} عضو زیرمجموعهٔ او به‌صورت دسته‌ای به این {2} اضافه شوند؟', [label, toFaDigits(sub.length), def.kind == 'channel' ? tr('کانال') : tr('گروه')]),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child:       Text(tr('انصراف')),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF2AABEE),
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(trf('افزودن {0} نفر', [toFaDigits(sub.length)])),
          ),
        ],
      ),
    );
    if (ok != true) return;
    setState(() {
      final incSet = def.included.toSet();
      incSet.addAll(sub);
      def.included = incSet.toList();
      def.excluded.removeWhere((x) => sub.contains(x));
      def.excludedSubtrees.removeWhere((x) => sub.contains(x));
    });
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(trf('{0} عضو با موفقیت اضافه شدند ✓', [toFaDigits(sub.length)]))),
      );
    }
  }

  /// انتخاب / لغو انتخاب همهٔ زیرمجموعه‌های anchor اصلی
  void _selectAllSubtree(bool select) {
    if (def.anchorId.isEmpty) return;
    setState(() {
      if (select) {
        def.excluded.clear();
        def.excludedSubtrees.clear();
      } else {
        def.excludedSubtrees = [def.anchorId];
        def.excluded = [def.anchorId];
        def.included.removeWhere((x) => descendsFrom(x, def.anchorId));
      }
    });
  }

  List<List<dynamic>> _flatten() {
    final q = treeSearchCtrl.text.trim().toLowerCase();
    final data = AppData.instance;
    final out = <List<dynamic>>[];

    if (q.isNotEmpty) {
      // حالت جستجوی سریع در کل زیرمجموعه
      final all = _subtreeOf(def.anchorId);
      for (final id in all) {
        final p = data.byId(id);
        final name = p == null
            ? id
            : displayNameFor(p, myId: Session.myId, isAdmin: Session.isAdmin);
        if (name.toLowerCase().contains(q)) {
          out.add([id, 0]);
        }
      }
      return out;
    }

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
    final kids = childMap[id] ?? const <String>[];
    final isOpen = expanded.contains(id);
    final triState = _branchCheckState(id);
    final subCount = kids.isEmpty ? 0 : _subtreeOf(id).length;
    final name = p == null
        ? id
        : displayNameFor(p, myId: Session.myId, isAdmin: Session.isAdmin);
    final subExcluded = def.excludedSubtrees.contains(id);

    return Container(
      margin: EdgeInsets.only(right: 6.0 + depth * 14.0, left: 4, bottom: 2),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: triState == true
              ? const Color(0xFF2AABEE).withValues(alpha: 0.30)
              : const Color(0xFFE8E2D8),
        ),
      ),
      child: Row(
        children: [
          if (kids.isNotEmpty)
            InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () => setState(() {
                isOpen ? expanded.remove(id) : expanded.add(id);
              }),
              child: Padding(
                padding: const EdgeInsets.all(6),
                child: Icon(
                  isOpen
                      ? Icons.keyboard_arrow_down_rounded
                      : Icons.keyboard_arrow_left_rounded,
                  size: 20,
                  color: const Color(0xFF2AABEE),
                ),
              ),
            )
          else
            const SizedBox(width: 28),
          TelegramAvatar(
            seed: id,
            label: name,
            size: 28,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: kids.isNotEmpty ? FontWeight.w600 : FontWeight.normal,
                    decoration: subExcluded ? TextDecoration.lineThrough : null,
                    color: subExcluded ? Brand.textMuted : Brand.textDark,
                  ),
                ),
                if (kids.isNotEmpty)
                  Text(
                    trf('شاخه شامل {0} نفر', [toFaDigits(subCount)]),
                    style: const TextStyle(fontSize: 10, color: Brand.textMuted),
                  ),
              ],
            ),
          ),
          Checkbox(
            tristate: kids.isNotEmpty,
            value: triState,
            activeColor: const Color(0xFF2AABEE),
            visualDensity: VisualDensity.compact,
            onChanged: (v) {
              // اگر نامشخص یا خالی بود -> کل زیرمجموعه تیک بخورد؛ اگر پر بود -> کل زیرمجموعه برداشته شود
              final next = triState != true;
              _toggleBranch(id, next);
            },
          ),
        ],
      ),
    );
  }

  Future<void> _save() async {
    if (nameCtrl.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            trf('نام {0} را بنویسید', [def.kind == 'channel' ? tr('کانال') : tr('گروه')]),
          ),
        ),
      );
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
      content: Text(ok ? tr('تغییرات ذخیره شد ✓') : tr('ذخیره نشد؛ اتصال را بررسی کنید')),
    ));
    if (ok) backView(context);
  }

  @override
  Widget build(BuildContext context) {
    final data = AppData.instance;
    final anchor = def.anchorId.isNotEmpty ? data.byId(def.anchorId) : null;
    final nodes = def.anchorId.isEmpty ? const <List<dynamic>>[] : _flatten();
    final totalMembers = ChannelRegistry.memberIds(def).length;
    const tgBlue = Color(0xFF2AABEE);

    return Scaffold(
      backgroundColor: const Color(0xFFF4F6F9),
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0.5,
        leading: IconButton(
          icon: const Icon(Icons.arrow_forward_rounded),
          onPressed: () => backView(context),
        ),
        title: Text(
          widget.existing == null
              ? trf('ایجاد {0} جدید', [def.kind == 'channel' ? tr('کانال') : tr('گروه')])
              : trf('ویرایش {0}', [def.kind == 'channel' ? tr('کانال') : tr('گروه')]),
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(left: 10),
            child: Center(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: tgBlue.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Text(
                  trf('{0} عضو', [toFaDigits(totalMembers)]),
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.bold,
                    color: tgBlue,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
      body: ListView.builder(
        padding: const EdgeInsets.all(14),
        itemCount: 4 + nodes.length + 1,
        itemBuilder: (ctx, i) {
          if (i == 0) {
            return Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: _card([
                Row(
                  children: [
                    TelegramAvatar(
                      seed: def.id,
                      label: nameCtrl.text.isEmpty ? tr('گ') : nameCtrl.text,
                      size: 52,
                      icon: def.kind == 'channel'
                          ? Icons.campaign_rounded
                          : Icons.groups_rounded,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextField(
                        controller: nameCtrl,
                        onChanged: (_) => setState(() {}),
                        decoration: InputDecoration(
                          labelText: def.kind == 'channel' ? tr('نام کانال') : tr('نام گروه'),
                          hintText: tr('مثلاً: گروه شاخه آغال بگ'),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: descCtrl,
                  maxLines: 2,
                  decoration:       InputDecoration(
                    labelText: tr('توضیحات'),
                    hintText: tr('توضیح کوتاه دربارهٔ این گفتگو…'),
                  ),
                ),
                const SizedBox(height: 14),
                _label(tr('نوع گفتگو (قوانین ارسال پیام)')),
                const SizedBox(height: 6),
                Row(
                  children: [
                    _chip(tr('📣 کانال'), def.kind == 'channel',
                        () => setState(() => def.kind = 'channel')),
                    const SizedBox(width: 8),
                    _chip(tr('💬 گروه'), def.kind == 'group',
                        () => setState(() => def.kind = 'group')),
                  ],
                ),
                const SizedBox(height: 5),
                Text(
                  def.kind == 'channel'
                      ? tr('در کانال فقط مدیر، شورا و ادمین‌ها پیام می‌فرستند.')
                      : tr('در گروه همهٔ اعضا می‌توانند پیام بفرستند.'),
                  style: const TextStyle(fontSize: 10.5, color: Brand.textMuted),
                ),
                const SizedBox(height: 12),
                _label(tr('نحوهٔ عضویت')),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    _chip(tr('🔒 خصوصی (فقط اعضا)'), def.mode == 'private',
                        () => setState(() => def.mode = 'private')),
                    _chip(tr('🌐 باز (عضویت اختیاری)'), def.mode == 'open',
                        () => setState(() => def.mode = 'open')),
                  ],
                ),
              ]),
            );
          }

          if (i == 1) {
            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: _card([
                _label(tr('افزودن دسته‌ای اعضا بر اساس شاخهٔ خونی')),
                const SizedBox(height: 4),
                      Text(
                  tr('هر شاخه‌ای را انتخاب یا تیک بزنید؛ همهٔ زیرمجموعه‌ها به‌طور خودکار تیک می‌خورند.'),
                  style: TextStyle(fontSize: 10.5, color: Brand.textMuted),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 10),
                        decoration: BoxDecoration(
                          color: tgBlue.withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          anchor == null
                              ? tr('سرگروه اصلی انتخاب نشده')
                              : displayNameFor(anchor,
                                  myId: Session.myId, isAdmin: Session.isAdmin),
                          style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton.icon(
                      icon: const Icon(Icons.account_tree_rounded, size: 18),
                      label:       Text(tr('انتخاب سرشاخه')),
                      onPressed: () async {
                        final id = await showPersonPicker(context,
                            title: tr('انتخاب سرگروه (مثلاً آغال بگ)'));
                        if (id != null) {
                          setState(() {
                            def.anchorId = id;
                            expanded.clear();
                            _buildTree();
                            if (roots.length <= 12) expanded.addAll(roots);
                          });
                        }
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.tonalIcon(
                    icon: const Icon(Icons.group_add_rounded, size: 18),
                    label:       Text(tr('افزودن دسته‌ای یک شاخهٔ دیگر به اعضا')),
                    onPressed: _bulkAddExtraBranch,
                  ),
                ),
                if (def.anchorId.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  TextField(
                    controller: treeSearchCtrl,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      isDense: true,
                      hintText: tr('جستجو در اعضای شاخه…'),
                      prefixIcon: const Icon(Icons.search_rounded, size: 19),
                      suffixIcon: treeSearchCtrl.text.isNotEmpty
                          ? IconButton(
                              icon: const Icon(Icons.clear_rounded, size: 18),
                              onPressed: () =>
                                  setState(() => treeSearchCtrl.clear()),
                            )
                          : null,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      TextButton.icon(
                        icon: const Icon(Icons.done_all_rounded, size: 16),
                        label:       Text(tr('انتخاب همه'), style: TextStyle(fontSize: 11)),
                        onPressed: () => _selectAllSubtree(true),
                      ),
                      TextButton.icon(
                        icon: const Icon(Icons.remove_done_rounded, size: 16),
                        label:       Text(tr('حذف همه'), style: TextStyle(fontSize: 11)),
                        onPressed: () => _selectAllSubtree(false),
                      ),
                      TextButton.icon(
                        icon: const Icon(Icons.unfold_more_rounded, size: 16),
                        label:       Text(tr('بازکردن همه'), style: TextStyle(fontSize: 11)),
                        onPressed: () =>
                            setState(() => expanded.addAll(childMap.keys)),
                      ),
                      TextButton.icon(
                        icon: const Icon(Icons.unfold_less_rounded, size: 16),
                        label:       Text(tr('بستن همه'), style: TextStyle(fontSize: 11)),
                        onPressed: () => setState(() => expanded.clear()),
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
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: _card([
                Row(
                  children: [
                    Expanded(
                      child: _label(
                          trf('اعضای اضافه‌شده دستی ({0} نفر)', [toFaDigits(def.included.length)])),
                    ),
                    if (def.included.isNotEmpty)
                      TextButton(
                        onPressed: () => setState(() => def.included.clear()),
                        child:       Text(tr('پاک کردن'),
                            style: TextStyle(fontSize: 11, color: Brand.coral)),
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final id in def.included.take(40))
                      Chip(
                        label: Text(
                          data.byId(id) == null
                              ? id
                              : displayNameFor(data.byId(id)!,
                                  myId: Session.myId, isAdmin: Session.isAdmin),
                          style: const TextStyle(fontSize: 11),
                        ),
                        onDeleted: () =>
                            setState(() => def.included.remove(id)),
                      ),
                    if (def.included.length > 40)
                      Chip(
                        label: Text(
                          trf('و {0} نفر دیگر…', [toFaDigits(def.included.length - 40)]),
                          style: const TextStyle(fontSize: 11),
                        ),
                      ),
                    ActionChip(
                      avatar: const Icon(Icons.person_add_rounded, size: 16),
                      label:       Text(tr('افزودن یک نفر')),
                      onPressed: () async {
                        final id = await showPersonPicker(context);
                        if (id != null && !def.included.contains(id)) {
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
                _label(tr('مدیریت و شورا')),
                const SizedBox(height: 8),
                      Text(tr('مدیر کانال/گروه'),
                    style: TextStyle(fontSize: 11, color: Brand.textMuted)),
                const SizedBox(height: 4),
                _pickRow(data.byId(def.managerId), () async {
                  final id = await showPersonPicker(context, title: tr('مدیر'));
                  if (id != null) setState(() => def.managerId = id);
                }),
                const SizedBox(height: 10),
                      Text(tr('شورای منتخب'),
                    style: TextStyle(fontSize: 11, color: Brand.textMuted)),
                const SizedBox(height: 4),
                _pickRow(data.byId(def.councilId), () async {
                  final id = await showPersonPicker(context, title: tr('شورا'));
                  if (id != null) setState(() => def.councilId = id);
                }),
              ]),
            );
          }

          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: tgBlue,
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              icon: const Icon(Icons.save_rounded),
              label: Text(
                saving
                    ? tr('در حال ذخیره…')
                    : trf('ذخیره ({0} عضو)', [toFaDigits(totalMembers)]),
                style: const TextStyle(fontSize: 14),
              ),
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
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: const Color(0xFFF8F9FA),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0xFFE0DAD2)),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                p == null
                    ? tr('انتخاب کنید…')
                    : displayNameFor(p,
                        myId: Session.myId, isAdmin: Session.isAdmin),
                style: const TextStyle(fontSize: 12.5),
              ),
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
        border: Border.all(color: const Color(0xFFE6E8EC)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: children,
      ),
    );
  }

  Widget _label(String t) => Text(
        t,
        style: const TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.bold,
          color: Color(0xFF16324F),
        ),
      );

  Widget _chip(String t, bool sel, VoidCallback onTap) {
    const tgBlue = Color(0xFF2AABEE);
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: sel ? tgBlue : const Color(0xFFF0F2F5),
          borderRadius: BorderRadius.circular(18),
        ),
        child: Text(
          t,
          style: TextStyle(
            fontSize: 11.5,
            color: sel ? Colors.white : Colors.black87,
            fontWeight: sel ? FontWeight.bold : FontWeight.normal,
          ),
        ),
      ),
    );
  }
}

extension _RemoveAllWhereExt<T> on List<T> {
  void removeAllWhere(bool Function(T element) test) => removeWhere(test);
}
