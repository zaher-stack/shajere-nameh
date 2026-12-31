import 'dart:async';
import '../i18n.dart';
import 'package:flutter/material.dart';
import '../channels.dart';
import '../chat.dart';
import '../chat_transport.dart';
import '../data.dart';
import '../funds.dart';
import '../kinship.dart';
import '../privacy.dart';
import '../relation_paths.dart';
import '../search/advanced_search_field.dart';
import '../search/search_options.dart';
import '../server_clock.dart';
import '../session.dart';
import '../theme.dart';
import 'funds_screen.dart';
import 'person_screen.dart';

/// کانال عمومی «اعلان ها» برای همه کاربران (فقط شوراها و مدیر اصلی امکان ارسال دارند).
/// شامل فرم اختصاصی «اعلان فوت» با:
/// - جستجوی متوفی با موتور جستجوی پیشرفته برنامه
/// - ثبت زمان فوت، دفن و مکان، مراسم ترحیم، مکان آقایان و بانوان
/// - تولید خودکار پیام تسلیت با نام و لینک کلیک‌پذیر والدین، همسر، فرزندان و دامادها
/// - تعریف/اتصال «صندوق تعزیه» با شماره ترتیبی (01، 02، …) در همان فرم و ارسال اعلان آنی به اعضای مشمول
/// - نمایش خودکار نسبت خانوادگی بیننده با متوفی (موتور نسبیت‌شناسی + مسیر نسبیت)
class AnnouncementsScreen extends StatefulWidget {
  const AnnouncementsScreen({super.key});
  static const String channelId = 'announcements';

  static bool canPost() =>
      Session.isAdmin || ChannelRegistry.isCouncilMember(Session.myId, Session.isAdmin);

  @override
  State<AnnouncementsScreen> createState() => _AnnouncementsScreenState();
}

class _AnnouncementsScreenState extends State<AnnouncementsScreen> {
  List<Map<String, dynamic>> _items = [];
  bool _loading = true;
  bool _showExpired = false;
  StreamSubscription<RealtimeEvent>? _sub;

  @override
  void initState() {
    super.initState();
    _load();
    WsChatTransport.instance.subscribe(AnnouncementsScreen.channelId);
    _sub = WsChatTransport.instance.events.listen((ev) {
      if (ev.channel == AnnouncementsScreen.channelId && ev.type == 'message') {
        _load(silent: true);
      }
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  /// اعمال پیام‌های ویرایش (`ann_edit`) و حذف (`ann_delete`) بدون حذف فیزیکی از سرور
  List<Map<String, dynamic>> _resolveActiveItems(List<Map<String, dynamic>> raw) {
    final deleted = <String>{};
    final edits = <String, Map<String, dynamic>>{};
    final base = <Map<String, dynamic>>[];
    for (final m in raw) {
      final kind = '${m['kind'] ?? ''}';
      final tid = '${m['targetId'] ?? ''}';
      if (kind == 'ann_delete' && tid.isNotEmpty) {
        deleted.add(tid);
      } else if (kind == 'ann_edit' && tid.isNotEmpty) {
        final existing = edits[tid];
        final mt = (m['t'] as num?)?.toInt() ?? 0;
        final et = (existing?['t'] as num?)?.toInt() ?? -1;
        if (mt >= et) edits[tid] = m;
      } else {
        base.add(m);
      }
    }
    final out = <Map<String, dynamic>>[];
    for (final m in base) {
      final id = '${m['id'] ?? ''}';
      if (id.isNotEmpty && deleted.contains(id)) continue;
      final patch = id.isNotEmpty ? edits[id] : null;
      if (patch != null) {
        final merged = Map<String, dynamic>.from(m);
        patch.forEach((k, v) {
          if (k != 'id' && k != 'kind' && k != 'targetId') merged[k] = v;
        });
        merged['editedAt'] = patch['t'];
        out.add(merged);
      } else {
        out.add(m);
      }
    }
    out.sort((a, b) =>
        ((b['t'] as num?)?.toInt() ?? 0).compareTo((a['t'] as num?)?.toInt() ?? 0));
    return out;
  }

  bool _isExpired(Map<String, dynamic> m) {
    final exp = (m['expiresAt'] as num?)?.toInt() ?? 0;
    return exp > 0 && ServerClock.nowMs() > exp;
  }

  Future<void> _load({bool silent = false}) async {
    if (!silent) setState(() => _loading = true);
    try {
      final cached = await ChatService.loadLocal(AnnouncementsScreen.channelId);
      if (cached.isNotEmpty && mounted) {
        setState(() {
          _items = _resolveActiveItems(cached);
          _loading = false;
        });
      }
      final fresh = await ChatService.syncLatest(
        AnnouncementsScreen.channelId,
        AnnouncementsScreen.channelId,
        'id',
      );
      if (mounted) {
        setState(() {
          _items = _resolveActiveItems(fresh);
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _deleteAnnouncement(Map<String, dynamic> msg) async {
    final id = '${msg['id'] ?? ''}';
    if (id.isEmpty) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title:       Text(tr('حذف اعلان')),
          content:       Text(tr('این اعلان از دید کاربران برداشته می‌شود. مطمئن هستید؟')),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child:       Text(tr('انصراف'))),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: Brand.coral),
              onPressed: () => Navigator.pop(ctx, true),
              child:       Text(tr('حذف')),
            ),
          ],
        ),
      ),
    );
    if (ok != true) return;
    await ChatService.postOrQueue(AnnouncementsScreen.channelId, {
      'id': 'del_${ServerClock.nowMs()}_${Session.myId}',
      'kind': 'ann_delete',
      'targetId': id,
      'from': Session.myId,
      't': ServerClock.nowMs(),
    });
    _load(silent: true);
  }

  Future<void> _editAnnouncement(Map<String, dynamic> msg) async {
    final kind = '${msg['kind'] ?? ''}';
    if (kind == 'obituary') {
      final posted = await showModalBottomSheet<bool>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        builder: (_) => _ObituaryFormSheet(existing: msg),
      );
      if (posted == true) _load(silent: true);
    } else {
      final posted = await _openGeneralComposer(existing: msg);
      if (posted == true) _load(silent: true);
    }
  }

  Future<void> _openComposerMenu() async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const CircleAvatar(
                  backgroundColor: Color(0xFF1F2937),
                  child: Icon(Icons.sentiment_very_dissatisfied, color: Colors.white),
                ),
                title:       Text(tr('ثبت اعلان فوت'), style: TextStyle(fontWeight: FontWeight.w800)),
                subtitle:       Text(tr('با پیوند خودکار بستگان در شجره و تعریف صندوق تعزیه')),
                onTap: () => Navigator.pop(ctx, 'obituary'),
              ),
              ListTile(
                leading: CircleAvatar(
                  backgroundColor: Brand.teal,
                  child: const Icon(Icons.campaign_rounded, color: Colors.white),
                ),
                title:       Text(tr('ارسال اعلان عمومی'), style: TextStyle(fontWeight: FontWeight.w800)),
                subtitle:       Text(tr('اطلاعیه، خبر، یا پیام رسمی شورا / مدیر')),
                onTap: () => Navigator.pop(ctx, 'general'),
              ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
    if (!mounted || choice == null) return;
    if (choice == 'obituary') {
      final posted = await showModalBottomSheet<bool>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        builder: (_) => const _ObituaryFormSheet(),
      );
      if (posted == true) _load(silent: true);
    } else if (choice == 'general') {
      final posted = await _openGeneralComposer();
      if (posted == true) _load(silent: true);
    }
  }

  Future<bool?> _openGeneralComposer({Map<String, dynamic>? existing}) async {
    final titleCtl = TextEditingController(text: '${existing?['title'] ?? ''}');
    final bodyCtl = TextEditingController(text: '${existing?['text'] ?? ''}');
    int? expiresAt = (existing?['expiresAt'] as num?)?.toInt();
    return showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) {
          final expLabel = expiresAt == null || expiresAt == 0
              ? tr('بدون تاریخ انقضا')
              : trf('انقضا: {0}', [ServerClock.faDateTime(expiresAt!)]);
          return Directionality(
            textDirection: TextDirection.rtl,
            child: AlertDialog(
              title: Text(existing == null ? tr('اعلان عمومی جدید') : tr('ویرایش اعلان')),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextField(
                      controller: titleCtl,
                      decoration:       InputDecoration(labelText: tr('عنوان اعلان')),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: bodyCtl,
                      minLines: 3,
                      maxLines: 6,
                      decoration:       InputDecoration(
                        labelText: tr('متن اطلاعیه'),
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 10),
                    OutlinedButton.icon(
                      icon: const Icon(Icons.event_rounded, size: 18),
                      label: Text(expLabel, style: const TextStyle(fontSize: 12.5)),
                      onPressed: () async {
                        final now = DateTime.now();
                        final picked = await showDatePicker(
                          context: ctx,
                          initialDate: expiresAt != null && expiresAt! > 0
                              ? DateTime.fromMillisecondsSinceEpoch(expiresAt!)
                              : now.add(const Duration(days: 7)),
                          firstDate: now,
                          lastDate: now.add(const Duration(days: 365 * 3)),
                        );
                        if (picked != null) {
                          final endOfDay = DateTime(
                              picked.year, picked.month, picked.day, 23, 59, 59);
                          setDlg(() => expiresAt = endOfDay.millisecondsSinceEpoch);
                        }
                      },
                    ),
                    if (expiresAt != null && expiresAt! > 0)
                      TextButton(
                        onPressed: () => setDlg(() => expiresAt = 0),
                        child:       Text(tr('حذف تاریخ انقضا')),
                      ),
                  ],
                ),
              ),
              actions: [
                TextButton(onPressed: () => Navigator.pop(ctx, false), child:       Text(tr('انصراف'))),
                FilledButton(
                  onPressed: () async {
                    final text = bodyCtl.text.trim();
                    if (text.isEmpty) return;
                    final me = AppData.instance.persons[Session.myId];
                    final isEdit = existing != null;
                    await ChatService.postOrQueue(AnnouncementsScreen.channelId, {
                      'id': isEdit
                          ? 'edit_${ServerClock.nowMs()}_${Session.myId}'
                          : 'ann_${ServerClock.nowMs()}_${Session.myId}',
                      'kind': isEdit ? 'ann_edit' : 'announcement',
                      if (isEdit) 'targetId': '${existing['id']}',
                      'title': titleCtl.text.trim().isEmpty
                          ? tr('اطلاعیه رسمی')
                          : titleCtl.text.trim(),
                      'text': text,
                      'expiresAt': expiresAt ?? 0,
                      'from': Session.myId,
                      'fromName': me?.displayName ?? tr('مدیریت'),
                      't': ServerClock.nowMs(),
                    });
                    if (ctx.mounted) Navigator.pop(ctx, true);
                  },
                  child: Text(existing == null ? tr('انتشار') : tr('ذخیره تغییرات')),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final canPost = AnnouncementsScreen.canPost();
    final expiredCount = _items.where(_isExpired).length;
    final visible = _showExpired ? _items : _items.where((m) => !_isExpired(m)).toList();
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title:       Text(tr('اعلان‌ها')),
          actions: [
            if (expiredCount > 0)
              TextButton.icon(
                onPressed: () => setState(() => _showExpired = !_showExpired),
                icon: Icon(
                  _showExpired ? Icons.visibility_off_outlined : Icons.history_rounded,
                  size: 18,
                ),
                label: Text(_showExpired ? tr('مخفی‌سازی منقضی') : trf('منقضی ({0})', [expiredCount])),
              ),
            IconButton(onPressed: () => _load(), icon: const Icon(Icons.refresh)),
          ],
        ),
        floatingActionButton: canPost
            ? FloatingActionButton.extended(
                onPressed: _openComposerMenu,
                icon: const Icon(Icons.add_alert_rounded),
                label:       Text(tr('ثبت اعلان')),
              )
            : null,
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : visible.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.campaign_outlined, size: 54, color: Colors.grey.shade400),
                          const SizedBox(height: 10),
                          Text(
                            _items.isNotEmpty && expiredCount > 0
                                ? trf('اعلان فعالی وجود ندارد ({0} اعلان منقضی‌شده)', [expiredCount])
                                : tr('هنوز اعلانی ثبت نشده است'),
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            canPost
                                ? tr('از دکمه «ثبت اعلان» برای ارسال اطلاعیه یا اعلان فوت استفاده کنید.')
                                : tr('این کانال برای اطلاع‌رسانی رسمی شوراها و مدیر اصلی است.'),
                            textAlign: TextAlign.center,
                            style: TextStyle(fontSize: 12.5, color: Colors.grey.shade600),
                          ),
                        ],
                      ),
                    ),
                  )
                : RefreshIndicator(
                    onRefresh: _load,
                    child: ListView.builder(
                      padding: const EdgeInsets.fromLTRB(12, 12, 12, 90),
                      itemCount: visible.length,
                      itemBuilder: (ctx, i) {
                        final msg = visible[i];
                        final kind = '${msg['kind'] ?? ''}';
                        final expired = _isExpired(msg);
                        if (kind == 'obituary') {
                          return _ObituaryCard(
                            data: msg,
                            expired: expired,
                            canManage: canPost,
                            onEdit: () => _editAnnouncement(msg),
                            onDelete: () => _deleteAnnouncement(msg),
                          );
                        }
                        return _GeneralAnnouncementCard(
                          data: msg,
                          expired: expired,
                          canManage: canPost,
                          onEdit: () => _editAnnouncement(msg),
                          onDelete: () => _deleteAnnouncement(msg),
                        );
                      },
                    ),
                  ),
      ),
    );
  }
}

class _GeneralAnnouncementCard extends StatelessWidget {
  final Map<String, dynamic> data;
  final bool expired;
  final bool canManage;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  const _GeneralAnnouncementCard({
    required this.data,
    required this.expired,
    required this.canManage,
    required this.onEdit,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final t = (data['t'] as num?)?.toInt() ?? ServerClock.nowMs();
    final expiresAt = (data['expiresAt'] as num?)?.toInt() ?? 0;
    final editedAt = (data['editedAt'] as num?)?.toInt() ?? 0;
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      color: expired ? Colors.grey.shade100 : null,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.campaign_rounded,
                    color: expired ? Colors.grey : Brand.teal),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    convertDatesInText(data['title'] ?? tr('اطلاعیه'), from: AppCalendar.jalali, to: currentCalendar),
                    style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                  ),
                ),
                Text(ServerClock.faDateTime(t),
                    style: TextStyle(fontSize: 11, color: Colors.grey.shade600)),
                if (canManage)
                  PopupMenuButton<String>(
                    tooltip: tr('مدیریت اعلان'),
                    onSelected: (v) {
                      if (v == 'edit') onEdit();
                      if (v == 'delete') onDelete();
                    },
                    itemBuilder: (_) =>       [
                      PopupMenuItem(
                        value: 'edit',
                        child: Row(children: [
                          Icon(Icons.edit_rounded, size: 18),
                          SizedBox(width: 8),
                          Text(tr('ویرایش')),
                        ]),
                      ),
                      PopupMenuItem(
                        value: 'delete',
                        child: Row(children: [
                          Icon(Icons.delete_outline_rounded,
                              size: 18, color: Brand.coral),
                          SizedBox(width: 8),
                          Text(tr('حذف'), style: TextStyle(color: Brand.coral)),
                        ]),
                      ),
                    ],
                  ),
              ],
            ),
            if (expired || expiresAt > 0 || editedAt > 0) ...[
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  if (expired)
                    Chip(
                      label:       Text(tr('منقضی شده'), style: TextStyle(fontSize: 10.5)),
                      backgroundColor: Colors.red.shade50,
                      visualDensity: VisualDensity.compact,
                    ),
                  if (expiresAt > 0)
                    Chip(
                      label: Text(trf('انقضا: {0}', [ServerClock.faDateTime(expiresAt)]),
                          style: const TextStyle(fontSize: 10.5)),
                      visualDensity: VisualDensity.compact,
                    ),
                  if (editedAt > 0)
                    Chip(
                      label:       Text(tr('ویرایش‌شده'), style: TextStyle(fontSize: 10.5)),
                      visualDensity: VisualDensity.compact,
                    ),
                ],
              ),
            ],
            const SizedBox(height: 8),
            Text(convertDatesInText('${data['text'] ?? ''}', from: AppCalendar.jalali, to: currentCalendar), style: const TextStyle(height: 1.7, fontSize: 13.5)),
            if ('${data['fromName'] ?? ''}'.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(trf('از طرف: {0}', [data['fromName']]),
                  style: TextStyle(fontSize: 11.5, color: Colors.grey.shade600)),
            ],
          ],
        ),
      ),
    );
  }
}

class _ObituaryCard extends StatefulWidget {
  final Map<String, dynamic> data;
  final bool expired;
  final bool canManage;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  const _ObituaryCard({
    required this.data,
    required this.expired,
    required this.canManage,
    required this.onEdit,
    required this.onDelete,
  });

  @override
  State<_ObituaryCard> createState() => _ObituaryCardState();
}

class _ObituaryCardState extends State<_ObituaryCard> {
  bool _showPaths = false;

  void _openPerson(BuildContext context, String id) {
    if (id.isEmpty || !AppData.instance.persons.containsKey(id)) return;
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => PersonScreen(personId: id)));
  }

  Widget _personChip(BuildContext context, String name, String id) {
    final inTree = id.isNotEmpty && AppData.instance.persons.containsKey(id);
    return InkWell(
      onTap: inTree ? () => _openPerson(context, id) : null,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
        decoration: BoxDecoration(
          color: inTree ? Brand.teal.withOpacity(0.1) : Colors.grey.shade200,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: inTree ? Brand.teal.withOpacity(0.45) : Colors.grey.shade300,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (inTree) ...[
              Icon(Icons.person_outline, size: 13, color: Brand.teal),
              const SizedBox(width: 3),
            ],
            Text(
              name,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: inTree ? Brand.teal : Colors.black87,
                decoration: inTree ? TextDecoration.underline : null,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _relRow(BuildContext context, String label, List<dynamic> list) {
    if (list.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Wrap(
        spacing: 6,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text('$label: ', style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800)),
          for (final item in list)
            _personChip(
              context,
              '${(item as Map)['name'] ?? ''}',
              '${item['id'] ?? ''}',
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.data;
    final deceasedId = '${d['deceasedId'] ?? ''}';
    final deceasedName = '${d['deceasedName'] ?? ''}';
    final parents = (d['parents'] as List?) ?? [];
    final spouses = (d['spouses'] as List?) ?? [];
    final children = (d['children'] as List?) ?? [];
    final sonsInLaw = (d['sonsInLaw'] as List?) ?? [];
    final fundNo = (d['fundNo'] as num?)?.toInt() ?? 0;
    final fundAmount = (d['fundAmount'] as num?)?.toInt() ?? 0;
    final fundDeadline = '${d['fundDeadline'] ?? ''}';
    final fundTitle = '${d['fundTitle'] ?? ''}';
    final t = (d['t'] as num?)?.toInt() ?? ServerClock.nowMs();

    final me = AppData.instance.persons[Session.myId];
    final dec = AppData.instance.persons[deceasedId];
    final Kinship? rel = (me != null && dec != null && me.id != dec.id)
        ? kinship(me, dec, you: tr('شما'))
        : null;

    return Card(
      margin: const EdgeInsets.only(bottom: 14),
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: const BorderSide(color: Color(0xFF334155), width: 1.2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // هدر رسمی مشکی/سرکه‌ای تسلیت
          Container(
            padding: const EdgeInsets.all(14),
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                colors: [Color(0xFF0F172A), Color(0xFF1E293B)],
              ),
            ),
            child: Column(
              children: [
                      Text(
                  tr('انا لله و انا الیه راجعون'),
                  style: TextStyle(color: Color(0xFFFDE68A), fontSize: 13.5, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 6),
                InkWell(
                  onTap: dec != null ? () => _openPerson(context, dec.id) : null,
                  child: Text(
                    trf('اعلان فوت مرحوم / مرحومه {0}', [deceasedName]),
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 16.5,
                      fontWeight: FontWeight.w900,
                      decoration: TextDecoration.underline,
                      decorationColor: Colors.white54,
                    ),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  ServerClock.faDateTime(t),
                  style: const TextStyle(color: Colors.white70, fontSize: 11),
                ),
                if (widget.expired ||
                    ((d['expiresAt'] as num?)?.toInt() ?? 0) > 0 ||
                    ((d['editedAt'] as num?)?.toInt() ?? 0) > 0) ...[
                  const SizedBox(height: 4),
                  Text(
                    [
                      if (widget.expired) tr('منقضی شده'),
                      if (((d['expiresAt'] as num?)?.toInt() ?? 0) > 0)
                        trf('انقضا: {0}', [ServerClock.faDateTime((d['expiresAt'] as num).toInt())]),
                      if (((d['editedAt'] as num?)?.toInt() ?? 0) > 0) tr('ویرایش‌شده'),
                    ].join(' · '),
                    style: const TextStyle(color: Color(0xFFFDE68A), fontSize: 10.5),
                  ),
                ],
                if (widget.canManage) ...[
                  const SizedBox(height: 6),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      TextButton.icon(
                        style: TextButton.styleFrom(foregroundColor: Colors.white),
                        onPressed: widget.onEdit,
                        icon: const Icon(Icons.edit_rounded, size: 16),
                        label:       Text(tr('ویرایش'), style: TextStyle(fontSize: 12)),
                      ),
                      TextButton.icon(
                        style: TextButton.styleFrom(
                            foregroundColor: const Color(0xFFFCA5A5)),
                        onPressed: widget.onDelete,
                        icon: const Icon(Icons.delete_outline_rounded, size: 16),
                        label:       Text(tr('حذف'), style: TextStyle(fontSize: 12)),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (rel != null) ...[
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: Brand.teal.withOpacity(0.08),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Brand.teal.withOpacity(0.35)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(Icons.account_tree_rounded, size: 17, color: Brand.teal),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                trf('نسبت شما با متوفی: {0}', [rel.term]),
                                style: TextStyle(
                                  fontWeight: FontWeight.w900,
                                  fontSize: 13,
                                  color: Brand.teal,
                                ),
                              ),
                            ),
                            TextButton(
                              onPressed: () => setState(() => _showPaths = !_showPaths),
                              child: Text(_showPaths ? tr('بستن مسیر') : tr('نیاهای مشترک')),
                            ),
                          ],
                        ),
                        if (rel.explanation.isNotEmpty)
                          Text(rel.explanation, style: const TextStyle(fontSize: 12, height: 1.5)),
                        if (_showPaths && me != null && dec != null) ...[
                          const SizedBox(height: 8),
                          RelationPathsCard(aId: me.id, bId: dec.id),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                ],
                // بستگان کلیک‌پذیر
                _relRow(context, tr('والدین'), parents),
                _relRow(context, tr('همسر'), spouses),
                _relRow(context, tr('فرزندان'), children),
                _relRow(context, tr('دامادها'), sonsInLaw),
                const Divider(height: 20),
                // متن تسلیت
                Text(
                  '${d['condolenceText'] ?? 'با نهایت تأسف و تأثر درگذشت این عزیز را به خانواده محترم ایشان و تمامی بستگان تسلیت عرض می‌نماییم. برای آن مرحوم علو درجات و برای بازماندگان صبر جمیل مسئلت داریم.'}',
                  style: const TextStyle(fontSize: 13.5, height: 1.8),
                ),
                const SizedBox(height: 12),
                // زمان‌ها و مکان‌ها
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Colors.grey.shade100,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _infoLine(tr('زمان فوت'), '${d['deathDateTime'] ?? ''}'),
                      _infoLine(tr('زمان دفن'), '${d['burialDateTime'] ?? ''}'),
                      _infoLine(tr('مکان دفن'), '${d['burialPlace'] ?? ''}'),
                      _infoLine(tr('زمان مراسم ترحیم'), '${d['ceremonyDateTime'] ?? ''}'),
                      _infoLine(tr('مکان مراسم آقایان'), '${d['menVenue'] ?? ''}'),
                      _infoLine(tr('مکان مراسم بانوان'), '${d['womenVenue'] ?? ''}'),
                    ],
                  ),
                ),
                // بخش صندوق تعزیه (در صورت وجود)
                if (fundNo > 0) ...[
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFFBEB),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: const Color(0xFFF59E0B), width: 1.2),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Icon(Icons.volunteer_activism_rounded, color: Color(0xFFD97706)),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                trf('صندوق تعزیه شماره {0} — {1}', [ServerClock.faDigits(fundNo.toString().padLeft(2, '0')), fundTitle]),
                                style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 13.5),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        if (fundAmount > 0)
                          Text(trf('مبلغ پیشنهادی: {0} تومان', [ServerClock.faDigits(fundAmount.toString())]),
                              style: const TextStyle(fontSize: 12.5)),
                        if (fundDeadline.isNotEmpty)
                          Text(trf('مهلت پرداخت: {0}', [fundDeadline]),
                              style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
                        const SizedBox(height: 8),
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton.icon(
                            onPressed: () {
                              Navigator.of(context).push(
                                MaterialPageRoute(builder: (_) => const FundsScreen()),
                              );
                            },
                            icon: const Icon(Icons.account_balance_wallet_rounded, size: 18),
                            label:       Text(tr('ورود به صندوق و مشارکت')),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _infoLine(String label, String val) {
    if (val.trim().isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2.5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('• $label: ', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5)),
          Expanded(child: Text(val, style: const TextStyle(fontSize: 12.5))),
        ],
      ),
    );
  }
}

/// فرم ثبت/ویرایش اعلان فوت با جستجوی استاندارد شجره‌نامه + استخراج بستگان + تاریخ انقضا + صندوق تعزیه
class _ObituaryFormSheet extends StatefulWidget {
  final Map<String, dynamic>? existing;
  const _ObituaryFormSheet({this.existing});

  @override
  State<_ObituaryFormSheet> createState() => _ObituaryFormSheetState();
}

class _ObituaryFormSheetState extends State<_ObituaryFormSheet> {
  final _searchCtl = TextEditingController();
  final _deathDtCtl = TextEditingController();
  final _burialDtCtl = TextEditingController();
  final _burialPlaceCtl = TextEditingController();
  final _ceremonyDtCtl = TextEditingController();
  final _menVenueCtl = TextEditingController();
  final _womenVenueCtl = TextEditingController();
  final _condolenceCtl = TextEditingController(
    text:
        tr('با نهایت تأسف و تأثر درگذشت این عزیز را به خانواده محترم ایشان و تمامی بستگان تسلیت عرض می‌نماییم. برای آن مرحوم علو درجات و برای بازماندگان صبر جمیل مسئلت داریم.'),
  );

  // بخش صندوق تعزیه
  bool _attachFund = false;
  final _fundTitleCtl = TextEditingController();
  final _fundAmountCtl = TextEditingController();
  final _fundDeadlineCtl = TextEditingController();
  final _fundCardCtl = TextEditingController();

  int _expiresAt = 0;
  List<Person> _matches = [];
  Person? _selected;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final ex = widget.existing;
    if (ex != null) {
      final did = '${ex['deceasedId'] ?? ''}';
      if (did.isNotEmpty) _selected = AppData.instance.byId(did);
      _searchCtl.text = '${ex['deceasedName'] ?? ''}';
      _deathDtCtl.text = '${ex['deathDateTime'] ?? ''}';
      _burialDtCtl.text = '${ex['burialDateTime'] ?? ''}';
      _burialPlaceCtl.text = '${ex['burialPlace'] ?? ''}';
      _ceremonyDtCtl.text = '${ex['ceremonyDateTime'] ?? ''}';
      _menVenueCtl.text = '${ex['menVenue'] ?? ''}';
      _womenVenueCtl.text = '${ex['womenVenue'] ?? ''}';
      if ('${ex['condolenceText'] ?? ''}'.isNotEmpty) {
        _condolenceCtl.text = '${ex['condolenceText']}';
      }
      _expiresAt = (ex['expiresAt'] as num?)?.toInt() ?? 0;
      _fundTitleCtl.text = '${ex['fundTitle'] ?? ''}';
      final fa = (ex['fundAmount'] as num?)?.toInt() ?? 0;
      if (fa > 0) _fundAmountCtl.text = '$fa';
      _fundDeadlineCtl.text = '${ex['fundDeadline'] ?? ''}';
    } else {
      _deathDtCtl.text = ServerClock.faDateTime(ServerClock.nowMs());
    }
  }

  @override
  void dispose() {
    _searchCtl.dispose();
    _deathDtCtl.dispose();
    _burialDtCtl.dispose();
    _burialPlaceCtl.dispose();
    _ceremonyDtCtl.dispose();
    _menVenueCtl.dispose();
    _womenVenueCtl.dispose();
    _condolenceCtl.dispose();
    _fundTitleCtl.dispose();
    _fundAmountCtl.dispose();
    _fundDeadlineCtl.dispose();
    _fundCardCtl.dispose();
    super.dispose();
  }

  int _nextFundNo() {
    var maxNo = 0;
    for (final f in FundRegistry.funds) {
      if (f.no > maxNo) maxNo = f.no;
    }
    return maxNo + 1;
  }

  void _onSearch(String q, SearchOptions opts) {
    final trimmed = q.trim();
    if (trimmed.isEmpty) {
      setState(() => _matches = []);
      return;
    }
    final searchPrivacy =
        PersonSearchPrivacy(myId: Session.myId, isAdmin: Session.isAdmin);
    final res = AppData.instance.searchAdvanced(
      trimmed,
      options: opts,
      limit: 12,
      canSearchSensitive: searchPrivacy.canSearchDetails,
      visibleNameFields: searchPrivacy.publicNameFields,
    );
    setState(() => _matches = res);
  }

  Map<String, List<Map<String, String>>> _collectRelatives(Person p) {
    final app = AppData.instance;
    final parents = <Map<String, String>>[];
    if (p.fatherId.isNotEmpty && app.persons.containsKey(p.fatherId)) {
      parents.add({'id': p.fatherId, 'name': app.persons[p.fatherId]!.displayName});
    }
    if (p.motherId.isNotEmpty && app.persons.containsKey(p.motherId)) {
      parents.add({'id': p.motherId, 'name': app.persons[p.motherId]!.displayName});
    }

    final spouses = <Map<String, String>>[];
    final seenSp = <String>{};
    if (p.partnerId.isNotEmpty && app.persons.containsKey(p.partnerId)) {
      seenSp.add(p.partnerId);
      spouses.add({'id': p.partnerId, 'name': app.persons[p.partnerId]!.displayName});
    } else if (p.partnerName.isNotEmpty) {
      spouses.add({'id': '', 'name': p.partnerName});
    }

    final children = <Map<String, String>>[];
    final sonsInLaw = <Map<String, String>>[];
    for (final cid in app.childrenIds(p.id)) {
      final child = app.persons[cid];
      if (child == null) continue;
      children.add({'id': child.id, 'name': child.displayName});
      if (child.gender == 'Female' && child.partnerId.isNotEmpty && app.persons.containsKey(child.partnerId)) {
        sonsInLaw.add({'id': child.partnerId, 'name': app.persons[child.partnerId]!.displayName});
      }
    }
    return {
      'parents': parents,
      'spouses': spouses,
      'children': children,
      'sonsInLaw': sonsInLaw,
    };
  }

  Future<void> _submit() async {
    final dec = _selected;
    if (dec == null) {
      ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text(tr('لطفاً ابتدا متوفی را از جستجو انتخاب کنید.'))),
      );
      return;
    }
    setState(() => _saving = true);
    try {
      final rels = _collectRelatives(dec);
      int fundNo = 0;
      int fundAmount = 0;
      String fundTitle = '';
      String fundId = '';

      // یافتن کانال خانوادگی/طایفه‌ای مرتبط با متوفی
      final targetChannels = <String>[AnnouncementsScreen.channelId];
      for (final ch in ChannelRegistry.channels) {
        final mems = ChannelRegistry.memberIds(ch);
        if (mems.contains(dec.id)) targetChannels.add(ch.id);
      }

      if (_attachFund) {
        fundNo = _nextFundNo();
        fundAmount = int.tryParse(_fundAmountCtl.text.replaceAll(',', '').trim()) ?? 0;
        fundTitle = _fundTitleCtl.text.trim().isEmpty
            ? trf('تعزیه مرحوم/مرحومه {0}', [dec.displayName])
            : _fundTitleCtl.text.trim();
        fundId = 'taziye_${ServerClock.nowMs()}';
        final f = FundDef(
          id: fundId,
          no: fundNo,
          title: fundTitle,
          desc: trf('صندوق تعزیه مرتبط با اعلان فوت {0}', [dec.displayName]) +
              (_fundDeadlineCtl.text.trim().isNotEmpty
                  ? trf(' — مهلت: {0}', [_fundDeadlineCtl.text.trim()])
                  : ''),
          kind: 'occasion',
          amount: fundAmount,
          urgent: true,
          channelIds: targetChannels.where((c) => c != AnnouncementsScreen.channelId).toList(),
          managerId: Session.myId,
          cardNumber: _fundCardCtl.text.trim(),
          t: ServerClock.nowMs(),
        );
        await FundRegistry.saveFund(f);
      }

      final isEdit = widget.existing != null;
      final payload = <String, dynamic>{
        'id': isEdit
            ? 'edit_${ServerClock.nowMs()}_${Session.myId}'
            : 'obit_${ServerClock.nowMs()}_${dec.id}',
        'kind': isEdit ? 'ann_edit' : 'obituary',
        if (isEdit) 'targetId': '${widget.existing!['id']}',
        'deceasedId': dec.id,
        'deceasedName': dec.displayName,
        'parents': rels['parents'],
        'spouses': rels['spouses'],
        'children': rels['children'],
        'sonsInLaw': rels['sonsInLaw'],
        'deathDateTime': _deathDtCtl.text.trim(),
        'burialDateTime': _burialDtCtl.text.trim(),
        'burialPlace': _burialPlaceCtl.text.trim(),
        'ceremonyDateTime': _ceremonyDtCtl.text.trim(),
        'menVenue': _menVenueCtl.text.trim(),
        'womenVenue': _womenVenueCtl.text.trim(),
        'condolenceText': _condolenceCtl.text.trim(),
        'expiresAt': _expiresAt,
        if (fundNo > 0) 'fundId': fundId,
        if (fundNo > 0) 'fundNo': fundNo,
        if (fundNo > 0) 'fundTitle': fundTitle,
        if (fundNo > 0) 'fundAmount': fundAmount,
        if (fundNo > 0) 'fundDeadline': _fundDeadlineCtl.text.trim(),
        'from': Session.myId,
        't': ServerClock.nowMs(),
      };

      // انتشار در کانال عمومی اعلان‌ها + کانال خانوادگی مرتبط (برای اعلان آنی اعضای مشمول)
      for (final ch in targetChannels.toSet()) {
        await ChatService.postOrQueue(ch, payload);
      }
      if (mounted) Navigator.pop(context, true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final nextNo = ServerClock.faDigits(_nextFundNo().toString().padLeft(2, '0'));
    return Directionality(
      textDirection: TextDirection.rtl,
      child: DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.92,
        maxChildSize: 0.96,
        builder: (ctx, sc) => ListView(
          controller: sc,
          padding: EdgeInsets.fromLTRB(16, 16, 16, MediaQuery.of(ctx).viewInsets.bottom + 24),
          children: [
            Text(
              widget.existing == null ? tr('ثبت اعلان فوت') : tr('ویرایش اعلان فوت'),
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900),
            ),
            const SizedBox(height: 10),
            AdvancedSearchField(
              storageKey: 'announcements-search',
              controller: _searchCtl,
              initialOptions: const SearchOptions(),
              textDirection: TextDirection.rtl,
              decoration:       InputDecoration(
                hintText: tr('نام، سال، مکان یا اطلاعات مجاز متوفی را بنویسید…'),
                prefixIcon: Icon(Icons.search_rounded),
              ),
              onChanged: _onSearch,
            ),
            if (_matches.isNotEmpty)
              Container(
                margin: const EdgeInsets.only(top: 6),
                decoration: BoxDecoration(
                  color: Colors.white,
                  border: Border.all(color: const Color(0xFFE0DAD2)),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(
                  children: _matches
                      .map((p) => ListTile(
                            dense: true,
                            title: Text(
                              displayNameFor(p,
                                  myId: Session.myId, isAdmin: Session.isAdmin),
                              style: const TextStyle(
                                  fontSize: 12.5, fontWeight: FontWeight.bold),
                            ),
                            subtitle: Text(
                              describeFor(p,
                                  myId: Session.myId, isAdmin: Session.isAdmin),
                              style: const TextStyle(fontSize: 10.5),
                            ),
                            onTap: () {
                              setState(() {
                                _selected = p;
                                _matches = [];
                                _searchCtl.text = displayNameFor(p,
                                    myId: Session.myId,
                                    isAdmin: Session.isAdmin);
                                if (_fundTitleCtl.text.isEmpty) {
                                  _fundTitleCtl.text =
                                      trf('تعزیه مرحوم/مرحومه {0}', [p.displayName]);
                                }
                              });
                            },
                          ))
                      .toList(),
                ),
              ),
            if (_selected != null) ...[
              const SizedBox(height: 8),
              Chip(
                avatar: const Icon(Icons.check_circle, color: Colors.teal),
                label: Text(trf('متوفی انتخاب‌شده: {0}', [_selected!.displayName])),
              ),
            ],
            const SizedBox(height: 12),
            TextField(
              controller: _deathDtCtl,
              decoration:       InputDecoration(
                labelText: tr('تاریخ و ساعت فوت'),
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _burialDtCtl,
              decoration:       InputDecoration(
                labelText: tr('تاریخ و ساعت دفن'),
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _burialPlaceCtl,
              decoration:       InputDecoration(
                labelText: tr('مکان دفن (آرامستان)'),
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _ceremonyDtCtl,
              decoration:       InputDecoration(
                labelText: tr('تاریخ و ساعت مراسم ترحیم'),
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _menVenueCtl,
              decoration:       InputDecoration(
                labelText: tr('مکان مراسم آقایان'),
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _womenVenueCtl,
              decoration:       InputDecoration(
                labelText: tr('مکان مراسم بانوان'),
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _condolenceCtl,
              minLines: 3,
              maxLines: 5,
              decoration:       InputDecoration(
                labelText: tr('متن تسلیت'),
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              icon: const Icon(Icons.event_rounded, size: 18),
              label: Text(
                _expiresAt > 0
                    ? trf('تاریخ انقضا: {0}', [ServerClock.faDateTime(_expiresAt)])
                    : tr('تعیین تاریخ انقضا (اختیاری)'),
              ),
              onPressed: () async {
                final now = DateTime.now();
                final picked = await showDatePicker(
                  context: context,
                  initialDate: _expiresAt > 0
                      ? DateTime.fromMillisecondsSinceEpoch(_expiresAt)
                      : now.add(const Duration(days: 14)),
                  firstDate: now,
                  lastDate: now.add(const Duration(days: 365 * 3)),
                );
                if (picked != null) {
                  setState(() => _expiresAt = DateTime(
                          picked.year, picked.month, picked.day, 23, 59, 59)
                      .millisecondsSinceEpoch);
                }
              },
            ),
            if (_expiresAt > 0)
              TextButton(
                onPressed: () => setState(() => _expiresAt = 0),
                child:       Text(tr('حذف تاریخ انقضا')),
              ),
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFFFFFBEB),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xFFF59E0B)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      trf('تعریف / اتصال صندوق تعزیه (شماره بعدی: {0})', [nextNo]),
                      style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5),
                    ),
                    subtitle:       Text(tr('به محض ثبت، اعلان صندوق برای اعضای مشمول ارسال می‌شود')),
                    value: _attachFund,
                    onChanged: (v) => setState(() => _attachFund = v),
                  ),
                  if (_attachFund) ...[
                    TextField(
                      controller: _fundTitleCtl,
                      decoration:       InputDecoration(
                        labelText: tr('عنوان صندوق تعزیه'),
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _fundAmountCtl,
                      keyboardType: TextInputType.number,
                      decoration:       InputDecoration(
                        labelText: tr('مبلغ پیشنهادی (تومان)'),
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _fundDeadlineCtl,
                      decoration:       InputDecoration(
                        labelText: tr('مهلت پرداخت (مثلاً ۱۴۰۵/۱۰/۰۵)'),
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _fundCardCtl,
                      keyboardType: TextInputType.number,
                      decoration:       InputDecoration(
                        labelText: tr('شماره کارت (اختیاری)'),
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: _saving ? null : _submit,
              icon: _saving
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                    )
                  : const Icon(Icons.send_rounded),
              label:       Text(tr('انتشار اعلان فوت در کانال اعلان‌ها')),
            ),
          ],
        ),
      ),
    );
  }
}
