import 'package:flutter/material.dart';
import '../i18n.dart';
import '../channels.dart';
import '../chat_transport.dart';
import '../data.dart';
import '../notif.dart';
import '../person_pick.dart';
import '../presence_service.dart';
import '../privacy.dart';
import '../session.dart';
import '../theme.dart';
import '../view_scope.dart';
import '../voting.dart';
import 'channel_admin_screen.dart';
import 'telegram_chat_widgets.dart';

/// صفحهٔ اطلاعات، اعضا، رأی‌گیری شورا و تنظیمات کانال/گروه (سبک تلگرام)
class ChannelSettingsSheet extends StatefulWidget {
  final ChannelDef channel;
  final int initialTab;
  const ChannelSettingsSheet({
    super.key,
    required this.channel,
    this.initialTab = 0,
  });

  static Future<void> open(
    BuildContext context,
    ChannelDef c, {
    int initialTab = 0,
  }) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => ChannelSettingsSheet(channel: c, initialTab: initialTab),
    );
  }

  @override
  State<ChannelSettingsSheet> createState() => _ChannelSettingsSheetState();
}

class _ChannelSettingsSheetState extends State<ChannelSettingsSheet>
    with SingleTickerProviderStateMixin {
  late ChannelDef c;
  late final TabController _tabs;
  bool saving = false;
  final TextEditingController _memberSearch = TextEditingController();

  @override
  void initState() {
    super.initState();
    c = widget.channel;
    _tabs = TabController(length: 2, vsync: this, initialIndex: widget.initialTab);
    VotingRegistry.load().then((_) {
      if (mounted) setState(() {});
    });
    PresenceService.syncNow(force: false);
  }

  @override
  void dispose() {
    _tabs.dispose();
    _memberSearch.dispose();
    super.dispose();
  }

  bool get _canManage => ChannelRegistry.canManage(c, Session.myId, Session.isAdmin);

  Future<void> _save() async {
    setState(() => saving = true);
    final ok = await ChannelRegistry.save(c);
    if (mounted) setState(() => saving = false);
    if (ok && mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(      SnackBar(content: Text(tr('تغییرات ذخیره شد ✓'))));
    }
  }

  Future<void> _addMember() async {
    final id = await showPersonPicker(context, title: tr('افزودن عضو'));
    if (id == null) return;
    setState(() {
      if (!c.included.contains(id)) c.included.add(id);
      c.excluded.remove(id);
    });
    await _save();
  }

  Future<void> _bulkAddBranch() async {
    final anchor = await showPersonPicker(
      context,
      title: tr('انتخاب سرشاخه برای افزودن دسته‌ای'),
    );
    if (anchor == null) return;
    final sub = <String>{anchor};
    final q = <String>[anchor];
    while (q.isNotEmpty) {
      final cur = q.removeAt(0);
      for (final ch in AppData.instance.childrenIds(cur)) {
        if (sub.add(ch)) q.add(ch);
      }
    }
    setState(() {
      final inc = c.included.toSet()..addAll(sub);
      c.included = inc.toList();
      c.excluded.removeWhere(sub.contains);
      c.excludedSubtrees.removeWhere(sub.contains);
    });
    await _save();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(trf('{0} عضو به صورت دسته‌ای اضافه شدند ✓', [toFaDigits(sub.length)]))),
      );
    }
  }

  Future<void> _removeMember(String id) async {
    setState(() {
      if (!c.excluded.contains(id)) c.excluded.add(id);
      c.included.remove(id);
      c.joined.remove(id);
      if (c.managerId == id) c.managerId = '';
      if (c.councilId == id) c.councilId = '';
    });
    await _save();
  }

  Future<void> _createElection() async {
    final titleCtrl = TextEditingController(text: trf('انتخاب شورای {0}', [c.name]));
    final cands = <String>[];
    var hours = 48;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          title:       Text(tr('شروع رأی‌گیری شورا')),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: titleCtrl,
                  decoration:       InputDecoration(labelText: tr('عنوان رأی‌گیری')),
                ),
                const SizedBox(height: 12),
                      Text(tr('نامزدها:'), style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final cid in cands)
                      Chip(
                        label: Text(
                          AppData.instance.byId(cid)?.displayName ?? cid,
                          style: const TextStyle(fontSize: 11),
                        ),
                        onDeleted: () => setS(() => cands.remove(cid)),
                      ),
                    ActionChip(
                      avatar: const Icon(Icons.person_add_rounded, size: 15),
                      label:       Text(tr('افزودن نامزد'), style: TextStyle(fontSize: 11)),
                      onPressed: () async {
                        final id = await showPersonPicker(ctx, title: tr('انتخاب نامزد شورا'));
                        if (id != null && !cands.contains(id)) {
                          setS(() => cands.add(id));
                        }
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<int>(
                  initialValue: hours,
                  decoration:       InputDecoration(labelText: tr('مهلت رأی‌گیری')),
                  items:       [
                    DropdownMenuItem(value: 24, child: Text(tr('۲۴ ساعت'))),
                    DropdownMenuItem(value: 48, child: Text(tr('۴۸ ساعت'))),
                    DropdownMenuItem(value: 72, child: Text(tr('۷۲ ساعت'))),
                    DropdownMenuItem(value: 168, child: Text(tr('یک هفته'))),
                  ],
                  onChanged: (v) => setS(() => hours = v ?? 48),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child:       Text(tr('انصراف'))),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF2AABEE)),
              onPressed: cands.length >= 2 && titleCtrl.text.trim().isNotEmpty
                  ? () => Navigator.pop(ctx, true)
                  : null,
              child:       Text(tr('شروع رأی‌گیری')),
            ),
          ],
        ),
      ),
    );
    if (ok != true) return;
    final e = Election(
      id: newId('el'),
      channelId: c.id,
      title: titleCtrl.text.trim(),
      candidateIds: cands,
      deadline: DateTime.now().add(Duration(hours: hours)).millisecondsSinceEpoch,
      createdBy: Session.myId,
    );
    final saved = await VotingRegistry.save(e);
    if (mounted) {
      setState(() {});
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(saved ? tr('رأی‌گیری شورا آغاز شد ✓') : tr('ثبت نشد؛ اتصال را بررسی کنید'))),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = TelegramPalette(
      dark: ChatThemeStore.darkMode.value,
      purple: ChatThemeStore.accent.value == 'purple',
    );
    final data = AppData.instance;
    final elections = VotingRegistry.forChannel(c.id);

    return ValueListenableBuilder<int>(
      valueListenable: PresenceService.version,
      builder: (context, _, __) {
        final nowMs = DateTime.now().millisecondsSinceEpoch;
        final rawMembers = ChannelRegistry.memberIds(c).toList();

        var installedCount = 0;
        var onlineCount = 0;
        final recMap = <String, UserPresenceRecord?>{};
        final onlineMap = <String, bool>{};
        for (final id in rawMembers) {
          final rec = PresenceService.recordOfSync(id);
          final inst = rec != null && rec.hasEverEntered;
          final onl = inst && rec.isOnlineNow(nowMs);
          recMap[id] = rec;
          onlineMap[id] = onl;
          if (inst) installedCount++;
          if (onl) onlineCount++;
        }

        // مرتب‌سازی دقیق: ۱) آنلاین‌ها اول، ۲) نصب‌کرده‌های آفلاین بر اساس جدیدترین آخرین بازدید، ۳) نصب‌نشده‌ها آخر (الفبایی)
        rawMembers.sort((a, b) {
          final aOn = onlineMap[a] ?? false;
          final bOn = onlineMap[b] ?? false;
          if (aOn != bOn) return aOn ? -1 : 1;

          final aRec = recMap[a];
          final bRec = recMap[b];
          final aInst = aRec != null && aRec.hasEverEntered;
          final bInst = bRec != null && bRec.hasEverEntered;
          if (aInst != bInst) return aInst ? -1 : 1;

          if (aInst && bInst) {
            final seenCmp = bRec.lastSeen.compareTo(aRec.lastSeen);
            if (seenCmp != 0) return seenCmp;
          }
          return (data.byId(a)?.displayName ?? a)
              .compareTo(data.byId(b)?.displayName ?? b);
        });

        final allMembers = rawMembers;
        final q = _memberSearch.text.trim().toLowerCase();
        final members = q.isEmpty
            ? allMembers
            : allMembers.where((id) {
                final name = data.byId(id)?.displayName ?? id;
                return name.toLowerCase().contains(q);
              }).toList();

    return Container(
      height: MediaQuery.of(context).size.height * 0.88,
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: Column(
        children: [
          const SizedBox(height: 10),
          Container(
            width: 40,
            height: 4,
            decoration: BoxDecoration(
              color: p.muted.withValues(alpha: 0.35),
              borderRadius: BorderRadius.circular(4),
            ),
          ),
          // Hero header سبک تلگرام
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
            child: Column(
              children: [
                TelegramAvatar(
                  seed: c.id,
                  label: c.name,
                  size: 68,
                  icon: c.kind == 'channel'
                      ? Icons.campaign_rounded
                      : Icons.groups_rounded,
                ),
                const SizedBox(height: 8),
                Text(
                  c.name,
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 17,
                    color: p.textStrong,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  trf('{0} عضو · {1} {2}', [toFaDigits(allMembers.length), c.kind == 'channel' ? tr('کانال') : tr('گروه'), c.mode == 'open' ? tr('باز') : tr('خصوصی')]),
                  style: TextStyle(fontSize: 12, color: p.muted),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  alignment: WrapAlignment.center,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                      decoration: BoxDecoration(
                        color: p.brand.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(99),
                        border: Border.all(color: p.brand.withValues(alpha: 0.3)),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.verified_rounded, size: 13, color: p.brand),
                          const SizedBox(width: 4),
                          Text(
                            trf('{0} نفر نصب کرده‌اند', [toFaDigits(installedCount)]),
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: p.brand,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                      decoration: BoxDecoration(
                        color: const Color(0xFF16A34A).withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(99),
                        border: Border.all(color: const Color(0xFF16A34A).withValues(alpha: 0.3)),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 7,
                            height: 7,
                            decoration: const BoxDecoration(
                              color: Color(0xFF16A34A),
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 5),
                          Text(
                            trf('{0} آنلاین الان', [toFaDigits(onlineCount)]),
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: Color(0xFF16A34A),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                if (c.desc.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    c.desc,
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 11.5, color: p.muted),
                  ),
                ],
                const SizedBox(height: 10),
                // ردیف اکشن‌های سریع سبک تلگرام
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    _quickAction(
                      p,
                      MuteStore.isMuted(c.id)
                          ? Icons.notifications_off_rounded
                          : Icons.notifications_active_rounded,
                      MuteStore.isMuted(c.id) ? tr('بی‌صدا') : tr('اعلان'),
                      () async {
                        await MuteStore.toggle(c.id);
                        setState(() {});
                      },
                    ),
                    if (_canManage) ...[
                      const SizedBox(width: 14),
                      _quickAction(
                        p,
                        Icons.person_add_rounded,
                        tr('افزودن'),
                        _addMember,
                      ),
                      const SizedBox(width: 14),
                      _quickAction(
                        p,
                        Icons.account_tree_rounded,
                        tr('شاخه‌ای'),
                        _bulkAddBranch,
                      ),
                      const SizedBox(width: 14),
                      _quickAction(
                        p,
                        Icons.edit_rounded,
                        tr('ویرایش'),
                        () {
                          Navigator.pop(context);
                          openView(context, ChannelAdminScreen(existing: c));
                        },
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
          TabBar(
            controller: _tabs,
            labelColor: p.brand,
            unselectedLabelColor: p.muted,
            indicatorColor: p.brand,
            tabs: [
              Tab(text: trf('اعضا ({0})', [toFaDigits(allMembers.length)])),
              Tab(text: trf('رأی‌گیری شورا ({0})', [toFaDigits(elections.length)])),
            ],
          ),
          Expanded(
            child: TabBarView(
              controller: _tabs,
              children: [
                // تب ۱: اعضا و تنظیمات
                ListView(
                  padding: const EdgeInsets.fromLTRB(14, 10, 14, 24),
                  children: [
                    if (_canManage) ...[
                      _box(p, [
                        Text(tr('نوع گفتگو (قانون ارسال)'),
                            style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                                color: p.textStrong)),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            _chip(p, tr('📣 کانال (فقط مدیران)'), c.kind == 'channel', () {
                              setState(() => c.kind = 'channel');
                              _save();
                            }),
                            const SizedBox(width: 8),
                            _chip(p, tr('💬 گروه (همه)'), c.kind != 'channel', () {
                              setState(() => c.kind = 'group');
                              _save();
                            }),
                          ],
                        ),
                      ]),
                      const SizedBox(height: 10),
                      _box(p, [
                        Text(tr('ادمین‌های تعیین‌شده توسط شورا/مدیر'),
                            style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                                color: p.textStrong)),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            for (final id in c.admins)
                              Chip(
                                label: Text(
                                  data.byId(id)?.displayName ?? id,
                                  style: const TextStyle(fontSize: 11),
                                ),
                                onDeleted: () async {
                                  setState(() => c.admins.remove(id));
                                  await _save();
                                },
                              ),
                            ActionChip(
                              avatar: const Icon(Icons.person_add_rounded, size: 15),
                              label:       Text(tr('افزودن ادمین'),
                                  style: TextStyle(fontSize: 11)),
                              onPressed: () async {
                                final id = await showPersonPicker(context,
                                    title: tr('تعیین ادمین'));
                                if (id != null && !c.admins.contains(id)) {
                                  setState(() => c.admins.add(id));
                                  await _save();
                                }
                              },
                            ),
                          ],
                        ),
                      ]),
                      const SizedBox(height: 10),
                    ],
                    TextField(
                      controller: _memberSearch,
                      onChanged: (_) => setState(() {}),
                      style: TextStyle(color: p.text),
                      decoration: InputDecoration(
                        isDense: true,
                        filled: true,
                        fillColor: p.surfaceSoft,
                        hintText: tr('جستجو در اعضا…'),
                        hintStyle: TextStyle(color: p.muted, fontSize: 13),
                        prefixIcon: Icon(Icons.search_rounded, color: p.muted),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(99),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    for (final id in members.take(200))
                      () {
                        final rec = recMap[id];
                        final inst = rec != null && rec.hasEverEntered;
                        final onl = onlineMap[id] ?? false;
                        final roleTxt = id == c.councilId
                            ? tr('شورای منتخب')
                            : id == c.managerId
                                ? tr('مدیر')
                                : c.admins.contains(id)
                                    ? tr('ادمین')
                                    : '';
                        final statusTxt = onl
                            ? tr('آنلاین')
                            : (inst
                                ? PresenceService.formatLastSeenMs(rec.lastSeen)
                                : tr('هنوز برنامه را نصب نکرده'));
                        final subTxt = roleTxt.isEmpty ? statusTxt : '$roleTxt · $statusTxt';
                        return ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          leading: TelegramAvatar(
                            seed: id,
                            label: data.byId(id)?.displayName ?? id,
                            personId: id,
                            size: 38,
                            online: onl,
                          ),
                          title: Row(
                            children: [
                              Flexible(
                                child: Text(
                                  data.byId(id) == null
                                      ? id
                                      : displayNameFor(data.byId(id)!,
                                          myId: Session.myId, isAdmin: Session.isAdmin),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: inst ? FontWeight.w600 : FontWeight.normal,
                                    color: p.text,
                                  ),
                                ),
                              ),
                              if (inst) ...[
                                const SizedBox(width: 5),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                                  decoration: BoxDecoration(
                                    color: p.brand.withValues(alpha: 0.12),
                                    borderRadius: BorderRadius.circular(99),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(Icons.verified_rounded, size: 11, color: p.brand),
                                      const SizedBox(width: 2),
                                      Text(
                                        tr('نصب‌شده'),
                                        style: TextStyle(
                                          fontSize: 9.5,
                                          fontWeight: FontWeight.w600,
                                          color: p.brand,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ],
                          ),
                          subtitle: Text(
                            subTxt,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 10.5,
                              color: onl
                                  ? const Color(0xFF16A34A)
                                  : (roleTxt.isNotEmpty ? p.brand : p.muted),
                              fontWeight: onl ? FontWeight.w600 : FontWeight.normal,
                            ),
                          ),
                          trailing: _canManage
                              ? PopupMenuButton<String>(
                                  icon: Icon(Icons.more_vert_rounded,
                                      size: 18, color: p.muted),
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
                                            PopupMenuItem(
                                          value: 'mgr',
                                          child: Text(tr('تعیین به‌عنوان مدیر'))),
                                            PopupMenuItem(
                                          value: 'cnc',
                                          child: Text(tr('تعیین به‌عنوان شورا'))),
                                    ],
                                          PopupMenuItem(
                                        value: 'del',
                                        child: Text(tr('حذف از کانال/گروه'))),
                                  ],
                                )
                              : null,
                        );
                      }(),
                    if (_canManage) ...[
                      const SizedBox(height: 12),
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Brand.coral,
                          side: const BorderSide(color: Brand.coral),
                        ),
                        icon: const Icon(Icons.delete_forever_rounded, size: 18),
                        label:       Text(tr('حذف کامل کانال/گروه')),
                        onPressed: () async {
                          final ok = await showDialog<bool>(
                            context: context,
                            builder: (ctx) => AlertDialog(
                              title:       Text(tr('حذف کامل کانال؟')),
                              content:       Text(
                                  tr('برای همه‌ی اعضا حذف می‌شود و قابل بازگشت نیست.')),
                              actions: [
                                TextButton(
                                    onPressed: () => Navigator.pop(ctx, false),
                                    child:       Text(tr('انصراف'))),
                                ElevatedButton(
                                  style: ElevatedButton.styleFrom(
                                      backgroundColor: Brand.coral),
                                  onPressed: () => Navigator.pop(ctx, true),
                                  child:       Text(tr('حذف')),
                                ),
                              ],
                            ),
                          );
                          if (ok == true) {
                            await ChannelRegistry.remove(c);
                            if (context.mounted) Navigator.pop(context);
                          }
                        },
                      ),
                    ],
                  ],
                ),

                // تب ۲: رأی‌گیری‌های شورا (ارتقایافته با گرافیک تلگرام)
                ListView(
                  padding: const EdgeInsets.all(14),
                  children: [
                    if (_canManage)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: p.brand,
                            minimumSize: const Size.fromHeight(44),
                          ),
                          icon: const Icon(Icons.how_to_vote_rounded),
                          label:       Text(tr('ایجاد رأی‌گیری جدید شورا')),
                          onPressed: _createElection,
                        ),
                      ),
                    if (elections.isEmpty)
                      Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(
                          trf('هنوز رأی‌گیری شورایی در این {0} ثبت نشده است.', [c.kind == 'channel' ? tr('کانال') : tr('گروه')]),
                          textAlign: TextAlign.center,
                          style: TextStyle(color: p.muted, fontSize: 13),
                        ),
                      ),
                    for (final e in elections)
                      TelegramElectionCard(
                        election: e,
                        canVote: ChannelRegistry.isMember(c, Session.myId) ||
                            Session.isAdmin,
                        canClose: _canManage,
                        p: p,
                        onVote: (cand) async {
                          await VotingRegistry.vote(e, Session.myId, cand);
                          if (mounted) setState(() {});
                        },
                        onClose: () async {
                          await VotingRegistry.close(e);
                          if (mounted) {
                            setState(() {});
                            ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                  content: Text(tr('رأی‌گیری بسته و شورا تعیین شد ✓'))),
                            );
                          }
                        },
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
      },
    );
  }

  Widget _quickAction(
      TelegramPalette p, IconData icon, String label, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Column(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: p.brandSoft,
              shape: BoxShape.circle,
            ),
            child: Icon(icon, color: p.brand, size: 21),
          ),
          const SizedBox(height: 4),
          Text(label, style: TextStyle(fontSize: 11, color: p.muted)),
        ],
      ),
    );
  }

  Widget _box(TelegramPalette p, List<Widget> children) => Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: p.surfaceSoft,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: children,
        ),
      );

  Widget _chip(
      TelegramPalette p, String t, bool sel, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: sel ? p.brand : p.surface,
          borderRadius: BorderRadius.circular(18),
        ),
        child: Text(
          t,
          style: TextStyle(
            fontSize: 11,
            color: sel ? Colors.white : p.text,
            fontWeight: sel ? FontWeight.bold : FontWeight.normal,
          ),
        ),
      ),
    );
  }
}
