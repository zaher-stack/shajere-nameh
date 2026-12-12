import 'package:flutter/material.dart';
import '../channels.dart';
import '../notif.dart';
import '../data.dart';
import '../person_pick.dart';
import '../privacy.dart';
import '../session.dart';
import '../theme.dart';
import '../view_scope.dart';
import 'channel_admin_screen.dart';

/// تنظیمات و مدیریت کانال از داخل گفتگو (سبک تلگرام)
class ChannelSettingsSheet extends StatefulWidget {
  final ChannelDef channel;
  const ChannelSettingsSheet({super.key, required this.channel});

  static Future<void> open(BuildContext context, ChannelDef c) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (_) => ChannelSettingsSheet(channel: c),
    );
  }

  @override
  State<ChannelSettingsSheet> createState() => _ChannelSettingsSheetState();
}

class _ChannelSettingsSheetState extends State<ChannelSettingsSheet> {
  late ChannelDef c;
  bool saving = false;

  @override
  void initState() {
    super.initState();
    c = widget.channel;
  }

  bool get _canManage =>
      Session.isAdmin || c.managerId == Session.myId || c.councilId == Session.myId;

  Future<void> _save() async {
    setState(() => saving = true);
    final ok = await ChannelRegistry.save(c);
    if (mounted) setState(() => saving = false);
    if (ok && mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('ذخیره شد ✓')));
    }
  }

  Future<void> _addMember() async {
    final id = await showPersonPicker(context, title: 'افزودن عضو');
    if (id == null) return;
    setState(() {
      if (!c.included.contains(id)) c.included.add(id);
      c.excluded.remove(id);
    });
    await _save();
  }

  Future<void> _removeMember(String id) async {
    setState(() {
      c.excluded.add(id);
      c.included.remove(id);
      c.joined.remove(id);
      if (c.managerId == id) c.managerId = '';
      if (c.councilId == id) c.councilId = '';
    });
    await _save();
  }

  @override
  Widget build(BuildContext context) {
    final data = AppData.instance;
    final members = ChannelRegistry.memberIds(c).toList()
      ..sort((a, b) => (data.byId(a)?.displayName ?? a)
          .compareTo(data.byId(b)?.displayName ?? b));
    return SizedBox(
      height: MediaQuery.of(context).size.height * 0.86,
      child: Column(
        children: [
          const SizedBox(height: 10),
          Container(
            width: 40,
            height: 4,
            decoration: BoxDecoration(
                color: Colors.grey.shade300,
                borderRadius: BorderRadius.circular(4)),
          ),
          const SizedBox(height: 12),
          Text(c.name,
              style:
                  const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
          Text('${members.length} عضو · ${c.mode == 'open' ? 'گروه باز' : 'خصوصی'}',
              style: const TextStyle(fontSize: 11, color: Brand.textMuted)),
          const SizedBox(height: 8),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(14, 4, 14, 20),
              children: [
                _box([
                  _title('اعلان‌ها'),
                  const SizedBox(height: 6),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    value: !MuteStore.isMuted(c.id),
                    title: Text(
                        MuteStore.isMuted(c.id)
                            ? 'سکوت (اعلان دریافت نکن)'
                            : 'با صدا و اعلان',
                        style: const TextStyle(fontSize: 12)),
                    onChanged: (v) async {
                      await MuteStore.toggle(c.id);
                      setState(() {});
                    },
                  ),
                ]),
                const SizedBox(height: 10),
                if (_canManage) ...[
                  _box([
                    _title('نوع کانال'),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        _chip('📣 کانال (فقط مدیران پست)',
                            c.kind == 'channel', () {
                          setState(() => c.kind = 'channel');
                          _save();
                        }),
                        const SizedBox(width: 8),
                        _chip('💬 گروه (همه پست)', c.kind != 'channel', () {
                          setState(() => c.kind = 'group');
                          _save();
                        }),
                      ],
                    ),
                  ]),
                  const SizedBox(height: 10),
                  _box([
                    _title('مدیریت اعضا'),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            icon: const Icon(Icons.person_add_rounded,
                                size: 18),
                            label: const Text('افزودن عضو',
                                style: TextStyle(fontSize: 11.5)),
                            onPressed: _addMember,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: OutlinedButton.icon(
                            icon: const Icon(Icons.edit_rounded, size: 18),
                            label: const Text('ویرایش کامل',
                                style: TextStyle(fontSize: 11.5)),
                            onPressed: () {
                              openView(
                                  context, ChannelAdminScreen(existing: c));
                              Navigator.pop(context);
                            },
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    const Divider(),
                    for (final id in members.take(200))
                      ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        leading: CircleAvatar(
                          radius: 15,
                          backgroundColor: Brand.teal.withOpacity(0.13),
                          child: Text(
                              data.byId(id)?.displayName.characters.first ?? '؟',
                              style: const TextStyle(
                                  fontSize: 11, color: Brand.navy)),
                        ),
                        title: Text(
                            displayNameFor(data.byId(id) ?? Person(
                                id: id, name: id, given: '', surnameNow: '', surnameAtBirth: '', nickname: '', gender: '', deceased: false, fatherId: '', motherId: '', partnerId: '', partnerName: '', birthYear: '', birthPlace: '', bio: '', mobile: '', address: '', profession: ''),
                                myId: Session.myId,
                                isAdmin: Session.isAdmin),
                            style: const TextStyle(fontSize: 12)),
                        subtitle: Text(
                            id == c.councilId
                                ? 'شورا'
                                : id == c.managerId
                                    ? 'مدیر کانال'
                                    : 'عضو',
                            style: const TextStyle(fontSize: 9.5)),
                        trailing: PopupMenuButton<String>(
                          icon: const Icon(Icons.more_vert_rounded, size: 17),
                          onSelected: (v) async {
                            if (v == 'del') await _removeMember(id);
                            if (v == 'mgr') {
                              setState(() => c.managerId = id);
                              await _save();
                            }
                            if (v == 'cnc') {
                              setState(() => c.councilId = id);
                              await _save();
                            }
                          },
                          itemBuilder: (_) => [
                            if (Session.isAdmin) ...[
                              const PopupMenuItem(
                                  value: 'mgr', child: Text('تعیین به‌عنوان مدیر')),
                              const PopupMenuItem(
                                  value: 'cnc', child: Text('تعیین به‌عنوان شورا')),
                            ],
                            const PopupMenuItem(
                                value: 'del', child: Text('حذف از کانال')),
                          ],
                        ),
                      ),
                    if (members.length > 200)
                      Padding(
                        padding: const EdgeInsets.all(8),
                        child: Text('و ${members.length - 200} نفر دیگر…',
                            style: const TextStyle(
                                fontSize: 10, color: Brand.textMuted)),
                      ),
                  ]),
                  const SizedBox(height: 10),
                  _box([
                    _title('ادمین‌های کانال (تعیین‌شده توسط شورا/مدیر)'),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final id in c.admins)
                          Chip(
                            label: Text(
                                displayNameFor(data.byId(id) ?? Person(
                                    id: id, name: id, given: '', surnameNow: '', surnameAtBirth: '', nickname: '', gender: '', deceased: false, fatherId: '', motherId: '', partnerId: '', partnerName: '', birthYear: '', birthPlace: '', bio: '', mobile: '', address: '', profession: ''),
                                    myId: Session.myId,
                                    isAdmin: Session.isAdmin),
                                style: const TextStyle(fontSize: 10.5)),
                            onDeleted: () async {
                              setState(() => c.admins.remove(id));
                              await _save();
                            },
                          ),
                        ActionChip(
                          avatar: const Icon(Icons.person_add_rounded,
                              size: 15),
                          label: const Text('افزودن ادمین',
                              style: TextStyle(fontSize: 10.5)),
                          onPressed: () async {
                            final id = await showPersonPicker(context,
                                title: 'تعیین ادمین کانال');
                            if (id != null && !c.admins.contains(id)) {
                              setState(() => c.admins.add(id));
                              await _save();
                            }
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    const Text(
                        'در کانال فقط شورا، ادمین‌ها و مدیر می‌توانند پیام بفرستند؛ در گروه همه می‌توانند.',
                        style: TextStyle(fontSize: 10, color: Brand.textMuted)),
                  ]),
                  const SizedBox(height: 10),
                  _box([
                    _title('حذف کانال'),
                    const SizedBox(height: 6),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        icon: const Icon(Icons.delete_forever_rounded,
                            size: 18, color: Brand.coral),
                        label: const Text('حذف کامل کانال/گروه',
                            style:
                                TextStyle(fontSize: 11.5, color: Brand.coral)),
                        onPressed: () async {
                          final ok = await showDialog<bool>(
                            context: context,
                            builder: (ctx) => AlertDialog(
                              title: const Text('حذف کامل کانال؟'),
                              content: const Text(
                                  'کانال برای همه‌ی اعضا حذف می‌شود و قابل بازگشت نیست.'),
                              actions: [
                                TextButton(
                                    onPressed: () => Navigator.pop(ctx, false),
                                    child: const Text('انصراف')),
                                ElevatedButton(
                                    style: ElevatedButton.styleFrom(
                                        backgroundColor: Brand.coral),
                                    onPressed: () => Navigator.pop(ctx, true),
                                    child: const Text('حذف')),
                              ],
                            ),
                          );
                          if (ok == true) {
                            await ChannelRegistry.remove(c);
                            if (context.mounted) Navigator.pop(context);
                          }
                        },
                      ),
                    ),
                  ]),
                ] else
                  _box([
                    _title('اعضای کانال'),
                    const SizedBox(height: 6),
                    for (final id in members.take(50))
                      ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        leading: CircleAvatar(
                          radius: 15,
                          backgroundColor: Brand.teal.withOpacity(0.13),
                          child: Text(
                              data.byId(id)?.displayName.characters.first ?? '؟',
                              style: const TextStyle(
                                  fontSize: 11, color: Brand.navy)),
                        ),
                        title: Text(
                            displayNameFor(data.byId(id) ?? Person(
                                id: id, name: id, given: '', surnameNow: '', surnameAtBirth: '', nickname: '', gender: '', deceased: false, fatherId: '', motherId: '', partnerId: '', partnerName: '', birthYear: '', birthPlace: '', bio: '', mobile: '', address: '', profession: ''),
                                myId: Session.myId,
                                isAdmin: Session.isAdmin),
                            style: const TextStyle(fontSize: 12)),
                      ),
                  ]),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _box(List<Widget> children) => Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: const Color(0xFFE8E2D8))),
        child:
            Material(
          color: Colors.transparent,
          child: Column(
              crossAxisAlignment: CrossAxisAlignment.start, children: children),
        ),
      );

  Widget _title(String t) => Text(t,
      style: const TextStyle(
          fontSize: 11.5, fontWeight: FontWeight.bold, color: Brand.navy));

  Widget _chip(String t, bool sel, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
        decoration: BoxDecoration(
            color: sel ? Brand.teal : const Color(0xFFF0EDE7),
            borderRadius: BorderRadius.circular(18)),
        child: Text(t,
            style: TextStyle(
                fontSize: 10.5,
                color: sel ? Colors.white : Colors.black87,
                fontWeight: sel ? FontWeight.bold : FontWeight.normal)),
      ),
    );
  }
}
