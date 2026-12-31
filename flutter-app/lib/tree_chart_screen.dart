import 'dart:convert';
import 'i18n.dart';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import 'data.dart';
import 'privacy.dart';
import 'session.dart';
import 'theme.dart';
import 'tree_chart_layout.dart';
import 'tree_scope.dart';
import 'tree_screen.dart';
import 'tree_store.dart';
import 'view_scope.dart';
import 'search/advanced_search_field.dart';
import 'search/search_options.dart';

class TreeChartScreen extends StatefulWidget {
  final String initialSection;
  const TreeChartScreen({
    super.key,
    this.initialSection = 'family',
  });

  @override
  State<TreeChartScreen> createState() => _TreeChartScreenState();
}

class _TreeChartScreenState extends State<TreeChartScreen> {
  final GlobalKey _captureKey = GlobalKey();
  final TransformationController _transform = TransformationController();
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode();

  TreeProgress? progress;
  TreeScope? scope;
  String section = 'family';
  String focusId = '';
  String searchQuery = '';
  SearchOptions _searchOptions = const SearchOptions();
  int parentGenerations = 3;
  int childGenerations = 2;
  int otherGenerations = 1;
  bool exporting = false;
  bool _needsCenter = true;

  AppData get data => AppData.instance;

  @override
  void initState() {
    super.initState();
    section = widget.initialSection;
    TreeStore.revision.addListener(_onProgressChanged);
    _load();
  }

  @override
  void dispose() {
    TreeStore.revision.removeListener(_onProgressChanged);
    _transform.dispose();
    _searchController.dispose();
    _searchFocusNode.dispose();
    super.dispose();
  }

  void _onProgressChanged() {
    if (!mounted) return;
    setState(() {
      progress = TreeStore.progress;
      _needsCenter = true;
    });
  }

  Future<void> _load() async {
    final saved = await TreeStore.load();
    if (!mounted) return;
    final userId = Session.myId;
    final newScope = TreeScope(rootId: userId, data: data);
    setState(() {
      progress = saved;
      scope = newScope;
      focusId = _defaultFocus(section, newScope);
    });
  }

  Future<void> _returnToPreviousPage() async {
    await TreeStore.save();
    if (!mounted) return;
    final viewScope = ViewScope.maybeOf(context);
    if (viewScope != null && viewScope.depth > 0) {
      // The chart can be opened as a HomeShell view (for example from More),
      // not only as a Navigator route. Pop that view to reveal its caller.
      viewScope.pop();
      return;
    }
    final navigator = Navigator.of(context);
    if (navigator.canPop()) navigator.pop();
  }

  String _defaultFocus(String forSection, TreeScope currentScope) {
    final root = data.byId(Session.myId);
    if (root == null) return '';
    if (forSection == 'paternal' && root.fatherId.isNotEmpty) {
      return currentScope.canSee(root.fatherId) ? root.fatherId : root.id;
    }
    if (forSection == 'maternal' && root.motherId.isNotEmpty) {
      return currentScope.canSee(root.motherId) ? root.motherId : root.id;
    }
    return root.id;
  }

  void _selectSection(String value) {
    final currentScope = scope;
    if (currentScope == null) return;
    setState(() {
      section = value;
      focusId = _defaultFocus(value, currentScope);
      searchQuery = '';
      _searchController.clear();
      _transform.value = Matrix4.identity();
      _needsCenter = true;
    });
  }

  List<Person> _searchResults() {
    final currentScope = scope;
    if (currentScope == null || searchQuery.trim().length < 2) return const [];
    return data.searchAdvanced(
      searchQuery,
      options: _searchOptions,
      limit: 8,
      personFilter: currentScope.canSeePerson,
      canSearchSensitive: (person) => currentScope.canSeeDetails(person.id),
      visibleNameFields: (person) => <String>[currentScope.nameFor(person)],
      includeRelatedNames: false,
    );
  }

  void _focusPerson(Person p) {
    _searchFocusNode.unfocus();
    setState(() {
      focusId = p.id;
      searchQuery = '';
      _searchController.clear();
      _transform.value = Matrix4.identity();
      _needsCenter = true;
    });
  }

  Future<void> _showGenerationSettings() async {
    final result = await showModalBottomSheet<_GenerationValues>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Brand.bg,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (_) => _GenerationSettingsSheet(
        parents: parentGenerations,
        children: childGenerations,
        others: otherGenerations,
      ),
    );
    if (result == null || !mounted) return;
    setState(() {
      parentGenerations = result.parents;
      childGenerations = result.children;
      otherGenerations = result.others;
      _needsCenter = true;
    });
  }

  Future<void> _showExportOptions() async {
    final action = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Brand.bg,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
                    Text(tr('خروجی چارت انتخاب‌شده'),
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
              const SizedBox(height: 6),
                    Text(tr('فقط افراد قابل‌نمایش در نمودار خروجی گرفته می‌شوند.'),
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Brand.textMuted, fontSize: 12)),
              const SizedBox(height: 10),
              _exportChoice(
                  ctx, Icons.image_outlined, tr('اشتراک تصویر PNG'), 'PNG-share'),
              _exportChoice(
                  ctx, Icons.save_alt_rounded, tr('ذخیره تصویر PNG'), 'PNG-save'),
              _exportChoice(ctx, Icons.picture_as_pdf_outlined,
                  tr('اشتراک PDF (قابل چاپ)'), 'PDF-share'),
              _exportChoice(
                  ctx, Icons.download_rounded, tr('ذخیره PDF'), 'PDF-save'),
            ],
          ),
        ),
      ),
    );
    if (action == null || !mounted) return;
    final parts = action.split('-');
    await _export(parts[0], save: parts[1] == 'save');
  }

  Widget _exportChoice(
      BuildContext context, IconData icon, String title, String value) {
    return ListTile(
      leading: Icon(icon, color: Brand.teal),
      title: Text(title, style: const TextStyle(fontSize: 14)),
      onTap: () => Navigator.of(context).pop(value),
      dense: true,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    );
  }

  Future<Uint8List> _capturePng() async {
    await WidgetsBinding.instance.endOfFrame;
    final object = _captureKey.currentContext?.findRenderObject();
    if (object is! RenderRepaintBoundary || object.size.isEmpty) {
      throw StateError(tr('چارت برای خروجی آماده نیست'));
    }
    final image = await object.toImage(pixelRatio: 1.2);
    try {
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      if (bytes == null) throw StateError(tr('ساخت تصویر ناموفق بود'));
      return bytes.buffer.asUint8List();
    } finally {
      image.dispose();
    }
  }

  Future<void> _export(String format, {required bool save}) async {
    if (exporting) return;
    setState(() => exporting = true);
    try {
      final png = await _capturePng();
      final isPdf = format == 'PDF';
      final bytes = isPdf ? await _pngToPdf(png) : png;
      final ext = isPdf ? 'pdf' : 'png';
      final label = trf('چارت-{0}.{1}', [_sectionFileName(), ext]);
      if (save) {
        final path = await FilePicker.platform.saveFile(
          fileName: label,
          bytes: bytes,
        );
        if (!mounted) return;
        if (path != null) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(trf('فایل {0} ذخیره شد ✓', [label])),
            behavior: SnackBarBehavior.floating,
          ));
        }
      } else {
        final dir = await getTemporaryDirectory();
        final file = File('${dir.path}/$label');
        await file.writeAsBytes(bytes, flush: true);
        await Share.shareXFiles(
          [XFile(file.path)],
          text:
              trf('چارت {0} — خروجی قابل‌نمایش طبق محدودهٔ حریم خصوصی', [_sectionTitle()]),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(trf('خروجی آماده نشد: {0}', [e])),
          behavior: SnackBarBehavior.floating,
        ));
      }
    } finally {
      if (mounted) setState(() => exporting = false);
    }
  }

  String _sectionTitle() => switch (section) {
        'paternal' => tr('شجره پدری'),
        'maternal' => tr('شجره مادری'),
        _ => tr('خانواده من'),
      };

  String _sectionFileName() => switch (section) {
        'paternal' => tr('پدری'),
        'maternal' => tr('مادری'),
        _ => tr('خانواده'),
      };

  Future<Uint8List> _pngToPdf(Uint8List png) async {
    final codec = await ui.instantiateImageCodec(png);
    final frame = await codec.getNextFrame();
    final image = frame.image;
    try {
      final raw = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      if (raw == null) throw StateError(tr('خواندن تصویر برای PDF ناموفق بود'));
      final rgba = raw.buffer.asUint8List();
      final rgb = Uint8List(image.width * image.height * 3);
      var out = 0;
      for (var i = 0; i < rgba.length; i += 4) {
        final a = rgba[i + 3] / 255.0;
        rgb[out++] = (rgba[i] * a + 255 * (1 - a)).round();
        rgb[out++] = (rgba[i + 1] * a + 255 * (1 - a)).round();
        rgb[out++] = (rgba[i + 2] * a + 255 * (1 - a)).round();
      }
      final compressed = Uint8List.fromList(ZLibEncoder().convert(rgb));
      const pageW = 842.0; // A4 landscape, points
      const pageH = 595.0;
      final scale =
          math.min(pageW / image.width, pageH / image.height).toDouble();
      final drawW = image.width * scale;
      final drawH = image.height * scale;
      final left = (pageW - drawW) / 2;
      final bottom = (pageH - drawH) / 2;
      final content = ascii.encode(
          'q\n${drawW.toStringAsFixed(3)} 0 0 ${drawH.toStringAsFixed(3)} '
          '${left.toStringAsFixed(3)} ${bottom.toStringAsFixed(3)} cm\n'
          '/Im0 Do\nQ\n');
      final bytes = <int>[];
      final offsets = List<int>.filled(6, 0);
      void text(String value) => bytes.addAll(ascii.encode(value));
      void object(int index, String header, [List<int>? stream]) {
        offsets[index] = bytes.length;
        text('$index 0 obj\n$header');
        if (stream != null) {
          text('\nstream\n');
          bytes.addAll(stream);
          text('\nendstream');
        }
        text('\nendobj\n');
      }

      text('%PDF-1.4\n% Tree chart\n');
      object(1, '<< /Type /Catalog /Pages 2 0 R >>');
      object(2, '<< /Type /Pages /Kids [3 0 R] /Count 1 >>');
      object(
          3,
          '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 $pageW $pageH] '
          '/Resources << /XObject << /Im0 4 0 R >> >> /Contents 5 0 R >>');
      object(
          4,
          '<< /Type /XObject /Subtype /Image /Width ${image.width} '
          '/Height ${image.height} /ColorSpace /DeviceRGB '
          '/BitsPerComponent 8 /Filter /FlateDecode '
          '/Length ${compressed.length} >>',
          compressed);
      object(5, '<< /Length ${content.length} >>', content);
      final xref = bytes.length;
      text('xref\n0 6\n0000000000 65535 f \n');
      for (var i = 1; i <= 5; i++) {
        text('${offsets[i].toString().padLeft(10, '0')} 00000 n \n');
      }
      text('trailer\n<< /Size 6 /Root 1 0 R >>\nstartxref\n$xref\n%%EOF\n');
      return Uint8List.fromList(bytes);
    } finally {
      image.dispose();
      codec.dispose();
    }
  }

  Future<void> _showPersonActions(_ChartNode node) async {
    final person = node.person;
    final currentScope = scope;
    if (person == null || currentScope == null) return;
    final choice = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Brand.bg,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(currentScope.nameFor(person),
                    style: const TextStyle(
                        fontSize: 17, fontWeight: FontWeight.bold)),
                const SizedBox(height: 6),
                Text(
                    node.nameOnly
                        ? tr('نیای مستقیم · نمایش نامی')
                        : tr('اطلاعات جزئی خارج از این نمودار نمایش داده نمی‌شود'),
                    textAlign: TextAlign.center,
                    style:
                        const TextStyle(color: Brand.textMuted, fontSize: 12)),
                const SizedBox(height: 8),
                ListTile(
                  leading:
                      const Icon(Icons.edit_note_rounded, color: Brand.teal),
                  title:       Text(tr('بررسی یا اصلاح مشخصات')),
                  subtitle:       Text(
                      tr('تغییرها برای بررسی مدیر می‌روند؛ دادهٔ اصلی مستقیم عوض نمی‌شود')),
                  onTap: () => Navigator.of(ctx).pop('review'),
                ),
                if (currentScope.canAddSibling(person.id))
                  ListTile(
                    leading:
                        const Icon(Icons.group_add_rounded, color: Brand.teal),
                    title:       Text(tr('افزودن یا ویرایش خواهر و برادر')),
                    onTap: () => Navigator.of(ctx).pop('siblings'),
                  ),
                if (currentScope.canAddSpouse(person.id))
                  ListTile(
                    leading: const Icon(Icons.favorite_border_rounded,
                        color: Brand.gold),
                    title:       Text(tr('افزودن یا ویرایش همسر')),
                    onTap: () => Navigator.of(ctx).pop('spouse'),
                  ),
                if (currentScope.canAddChild(person.id))
                  ListTile(
                    leading:
                        const Icon(Icons.child_care_rounded, color: Brand.plum),
                    title:       Text(tr('افزودن یا ویرایش فرزندان')),
                    onTap: () => Navigator.of(ctx).pop('children'),
                  ),
                ListTile(
                  leading:
                      const Icon(Icons.center_focus_strong, color: Brand.navy),
                  title:       Text(tr('مرکز کردن نمودار روی این فرد')),
                  onTap: () => Navigator.of(ctx).pop('focus'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (!mounted || choice == null) return;
    if (choice == 'focus') {
      _focusPerson(person);
    } else if (choice == 'review') {
      await _openPersonReview(person);
    } else if (choice == 'siblings') {
      await _openRelationshipTask(person, 'siblings');
    } else if (choice == 'spouse') {
      await _openRelationshipTask(person, 'pid');
    } else if (choice == 'children') {
      await _openRelationshipTask(person, 'children');
    }
  }

  Future<void> _openRelationshipTask(Person person, String field) async {
    final currentScope = scope;
    final prog = progress;
    if (currentScope == null || prog == null) return;
    final relation = switch (field) {
      'siblings' => tr('خواهر/برادر'),
      'children' => tr('فرزند'),
      _ => tr('همسر'),
    };
    final slot = _ChartNode.slot(
      key: 'action:${person.id}:$field',
      generation: 0,
      relation: relation,
      label: relation,
      field: field,
      anchorKey: person.id,
    );
    final task = _taskForSlot(slot, prog, currentScope);
    if (task == null) {
      ScaffoldMessenger.of(context).showSnackBar(      SnackBar(
        content: Text(tr('این رابطه بیرون از محدودهٔ مجاز است.')),
      ));
      return;
    }
    await _openDraftTask(task);
  }

  Future<void> _openPersonReview(Person person) async {
    final currentScope = scope;
    if (currentScope == null || !currentScope.canEditBasic(person.id)) return;
    final prog = progress ?? await TreeStore.load();
    TNode? task;
    for (final candidate in prog.queue) {
      if (candidate.personId == person.id &&
          !candidate.done &&
          currentScope.canInterview(candidate)) {
        task = candidate;
        break;
      }
    }
    if (task == null) {
      for (final candidate in prog.queue) {
        if (candidate.personId == person.id &&
            candidate.kind == 'chartperson') {
          task = candidate;
          break;
        }
      }
    }
    if (task == null) {
      TreeStore.pushUndo(prog);
      task = TreeStore.newNode(
        kind: 'chartperson',
        section: section,
        personId: person.id,
        prefill: person.name,
        depth: currentScope.degreeOf(person.id),
      );
      task!.aux['scopeDegree'] = '${currentScope.degreeOf(person.id)}';
      if (currentScope.isDirectAncestor(person.id)) {
        task!.aux['ancestorLine'] = '1';
      }
      prog.queue.insert(0, task!);
      await TreeStore.save();
    } else if (task!.done) {
      TreeStore.pushUndo(prog);
      TreeStore.reopen(task!);
      task!.prefill = person.name;
      await TreeStore.save();
    }
    if (!mounted) return;
    await _openTask(task!);
  }

  Future<void> _openDraftTask(TNode task) async {
    final prog = progress ?? await TreeStore.load();
    if (task.done) {
      TreeStore.pushUndo(prog);
      TreeStore.reopen(task);
      await TreeStore.save();
    }
    await _openTask(task);
  }

  Future<void> _openTask(TNode task) async {
    if (!mounted) return;
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => TreeInterviewScreen(
        section: task.section,
        startNodeId: task.id,
        returnToChart: true,
      ),
    ));
    if (!mounted) return;
    setState(() {
      progress = TreeStore.progress;
      _needsCenter = true;
    });
  }

  Future<void> _showSlotActions(_ChartNode node) async {
    final currentScope = scope;
    final prog = progress;
    if (currentScope == null || prog == null) return;
    if (node.unknown && node.ownerTask != null) {
      final retry = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title:       Text(tr('این شاخه قبلاً نامعلوم ثبت شده')),
          content:       Text(
              tr('اگر اطلاعات تازه‌ای دارید، می‌توانید پرسش این جایگاه را دوباره باز کنید.')),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child:       Text(tr('بستن'))),
            FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child:       Text(tr('بررسی دوباره'))),
          ],
        ),
      );
      if (retry == true && mounted) {
        final owner = node.ownerTask!;
        TreeStore.pushUndo(prog);
        owner.done = false;
        owner.aux.remove('unknown_${node.ownerStep}');
        owner.step = node.ownerStep ?? 'name';
        await TreeStore.save();
        await _openTask(owner);
      }
      return;
    }

    final choice = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Brand.bg,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(node.label,
                  style: const TextStyle(
                      fontSize: 17, fontWeight: FontWeight.bold)),
              const SizedBox(height: 4),
                    Text(tr('چارت و مصاحبه یک پیش‌نویس مشترک دارند.'),
                  style: TextStyle(color: Brand.textMuted, fontSize: 12)),
              const SizedBox(height: 8),
              ListTile(
                leading: const Icon(Icons.person_add_alt_1, color: Brand.teal),
                title:       Text(tr('ثبت یا ادامه از طریق مصاحبه')),
                onTap: () => Navigator.of(ctx).pop('add'),
              ),
              ListTile(
                leading: const Icon(Icons.pause_circle_outline_rounded,
                    color: Brand.gold),
                title:       Text(tr('این شاخه را برای بعد نگه دار')),
                subtitle:       Text(tr('پاسخ‌ها و مرحلهٔ فعلی حذف نمی‌شوند')),
                onTap: () => Navigator.of(ctx).pop('defer'),
              ),
            ],
          ),
        ),
      ),
    );
    if (!mounted || choice == null) return;
    final task = _taskForSlot(node, prog, currentScope);
    if (task == null) {
      ScaffoldMessenger.of(context).showSnackBar(      SnackBar(
          content: Text(tr('این جایگاه بیرون از محدودهٔ مجاز است.'))));
      return;
    }
    if (choice == 'defer') {
      TreeStore.pushUndo(prog);
      TreeStore.defer(task);
      await TreeStore.save();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(      SnackBar(
          content: Text(tr('شاخه برای ادامهٔ بعد نگه داشته شد؛ پیش‌نویس حفظ است.')),
          behavior: SnackBarBehavior.floating,
        ));
      }
      return;
    }
    await _openDraftTask(task);
  }

  TNode? _taskForSlot(
      _ChartNode slot, TreeProgress prog, TreeScope currentScope) {
    if (slot.ownerTask != null && slot.ownerStep != null) {
      return slot.ownerTask;
    }
    final anchorId = slot.anchorKey ?? '';
    if (anchorId.isEmpty) return null;
    final anchorIsDraft =
        anchorId.startsWith('draft:') || anchorId.startsWith('draft-spouse:');
    final anchor = anchorIsDraft ? null : data.byId(anchorId);
    TNode? draftAnchorTask;
    if (anchorId.startsWith('draft:')) {
      final id = anchorId.substring('draft:'.length);
      for (final candidate in prog.queue) {
        if (candidate.id == id) {
          draftAnchorTask = candidate;
          break;
        }
      }
    } else if (anchorId.startsWith('draft-spouse:')) {
      final id = anchorId.substring('draft-spouse:'.length);
      for (final candidate in prog.queue) {
        if (candidate.id == id) {
          draftAnchorTask = candidate;
          break;
        }
      }
    }
    final degree = anchor != null
        ? currentScope.degreeOf(anchor.id)
        : draftAnchorTask != null
            ? currentScope.degreeForTask(draftAnchorTask) +
                (anchorId.startsWith('draft-spouse:') ? 1 : 0)
            : 999;
    final ancestorLine = slot.ancestorLine ||
        draftAnchorTask?.aux['ancestorLine'] == '1' ||
        (anchor != null && currentScope.isDirectAncestor(anchor.id));
    late String kind;
    late String field;
    late String taskAnchor;
    int taskDegree;
    if (slot.field == 'f' || slot.field == 'm') {
      if (anchor != null && !currentScope.canAddParent(anchor.id)) return null;
      if (anchor == null && !(ancestorLine || degree < 4)) return null;
      kind = 'ancestry';
      field = slot.field;
      taskAnchor = anchorId;
      taskDegree = degree + 1;
    } else if (slot.field == 'siblings') {
      if (anchor == null || !currentScope.canAddSibling(anchor.id)) return null;
      kind = 'siblist';
      field = 'self';
      taskAnchor = anchor.id;
      taskDegree = currentScope.degreeOf(anchor.id);
    } else if (slot.field == 'children') {
      if (anchor == null || !currentScope.canAddChild(anchor.id)) return null;
      kind = 'childrenlist';
      field = 'self';
      taskAnchor = anchor.id;
      taskDegree = currentScope.degreeOf(anchor.id);
    } else if (slot.field == 'pid') {
      if (anchor == null || !currentScope.canAddSpouse(anchor.id)) return null;
      kind = 'marriedin';
      field = 'pid';
      taskAnchor = anchor.id;
      taskDegree = currentScope.degreeOf(anchor.id) + 1;
    } else {
      return null;
    }

    for (final candidate in prog.queue) {
      if (candidate.kind == kind &&
          candidate.slotAnchor == taskAnchor &&
          candidate.slotField == field) {
        return candidate;
      }
    }
    TreeStore.pushUndo(prog);
    final task = TreeStore.newNode(
      kind: kind,
      section: section,
      slotAnchor: taskAnchor,
      slotField: field,
      personId: kind == 'siblist' || kind == 'childrenlist' ? taskAnchor : '',
      depth: taskDegree,
    );
    task.aux['scopeDegree'] = '$taskDegree';
    if (ancestorLine) {
      task.aux['ancestorLine'] = '1';
    }
    if (anchorIsDraft) task.aux['anchorDraftId'] = anchorId;
    prog.queue.insert(0, task);
    TreeStore.save();
    return task;
  }

  void _onNodeTap(_ChartNode node) {
    if (node.isSlot) {
      _showSlotActions(node);
    } else if (node.person != null) {
      _showPersonActions(node);
    } else if (node.task != null) {
      _openDraftTask(node.task!);
    }
  }

  String _parentSlotLabel(String field, String ownerName) {
    final role = field == 'f' ? tr('پدر') : tr('مادر');
    final target = ownerName.trim().isEmpty ? tr('این شخص') : ownerName.trim();
    return '$roleِ $target';
  }

  _ChartGraph _buildGraph() {
    final currentScope = scope;
    final prog = progress;
    if (currentScope == null || prog == null || focusId.isEmpty) {
      return _ChartGraph.empty;
    }
    final focus = data.byId(focusId);
    if (focus == null || !currentScope.canSee(focus.id)) {
      return _ChartGraph.empty;
    }

    const maxNodes = 100;
    final nodes = <String, _ChartNode>{};
    final edges = <_ChartEdge>[];
    final edgeKeys = <String>{};
    final parentSlots = <_ChartNode>[];
    var truncated = false;

    void addEdge(
      String from,
      String to, {
      _ChartEdgeKind kind = _ChartEdgeKind.parent,
      bool allowProposed = false,
    }) {
      if (from == to || !nodes.containsKey(from) || !nodes.containsKey(to)) {
        return;
      }
      final fromPerson = nodes[from]?.person;
      final toPerson = nodes[to]?.person;
      final isRecorded = fromPerson != null &&
          toPerson != null &&
          switch (kind) {
            _ChartEdgeKind.parent => data.isParentOf(from, to),
            _ChartEdgeKind.partner => data.arePartners(from, to),
            _ChartEdgeKind.sibling => data.areSiblings(from, to),
          };
      if (fromPerson != null &&
          toPerson != null &&
          !isRecorded &&
          !allowProposed) {
        return;
      }
      // Draft/slot endpoints and explicitly accepted-but-unrecorded interview
      // links remain dashed until reviewed; stored AppData links stay solid.
      final proposed = fromPerson == null || toPerson == null || !isRecorded;
      final key = '${kind.name}:$from>$to';
      if (edgeKeys.add(key)) {
        edges.add(_ChartEdge(from, to, kind, proposed: proposed));
      }
    }

    _ChartNode? addPerson(String id, int gen, String relation) {
      if (id.isEmpty || !currentScope.canSee(id)) return null;
      final existing = nodes[id];
      if (existing != null) return existing;
      if (nodes.length >= maxNodes) {
        truncated = true;
        return null;
      }
      final person = data.byId(id);
      if (person == null) return null;
      final nameOnly = currentScope.isNameOnlyAncestor(id);
      TNode? personTask;
      for (final candidate in prog.queue) {
        if (candidate.personId == id && currentScope.canInterview(candidate)) {
          if (personTask == null || (!candidate.done && personTask.done)) {
            personTask = candidate;
          }
        }
      }
      final proposedName = !nameOnly &&
              personTask?.kind == 'chartperson' &&
              personTask!.name.trim().isNotEmpty &&
              personTask.name.trim() != person.name.trim()
          ? personTask.name.trim()
          : '';
      final label = nameOnly
          ? person.displayName
          : proposedName.isNotEmpty
              ? proposedName
              : displayNameFor(person, myId: Session.myId, isAdmin: Session.isAdmin);
      final item = _ChartNode(
        key: id,
        person: person,
        task: personTask,
        generation: gen,
        relation: relation,
        label: label,
        nameOnly: nameOnly,
      );
      nodes[id] = item;
      return item;
    }

    addPerson(focus.id, 0, tr('فرد انتخاب‌شده'));

    // Parents: keep only relationships visible under TreeScope. Empty parent
    // slots become low-contrast, clickable nodes; no hidden person is queried.
    var frontier = <String>[focus.id];
    for (var level = 0;
        level < parentGenerations && frontier.isNotEmpty;
        level++) {
      final next = <String>[];
      for (final childId in frontier) {
        final child = data.byId(childId);
        final childNode = nodes[childId];
        if (child == null || childNode == null) continue;
        for (final pair in <(String, String)>[
          ('f', child.fatherId),
          ('m', child.motherId),
        ]) {
          final field = pair.$1;
          final parentId = pair.$2;
          final generation = childNode.generation - 1;
          // Build an add tile only for a genuinely empty field. A stored
          // parent ID is rendered as that person's card and linked below.
          if (parentId.isEmpty) {
            if (currentScope.canAddParent(childId)) {
              parentSlots.add(_ChartNode.slot(
                key: 'slot:$childId:$field',
                generation: generation,
                relation: field == 'f' ? tr('پدر') : tr('مادر'),
                label: _parentSlotLabel(field, childNode.label),
                field: field,
                anchorKey: childId,
                ownerLabel: childNode.label,
                ancestorLine: currentScope.isDirectAncestor(childId),
              ));
            }
            continue;
          }
          if (!currentScope.canSee(parentId)) continue;
          final parent =
              addPerson(parentId, generation, field == 'f' ? tr('پدر') : tr('مادر'));
          if (parent == null) continue;
          addEdge(parentId, childId);
          if (!next.contains(parentId)) next.add(parentId);
        }
      }
      frontier = next;
    }

    final siblingIds = <String>[];
    if (currentScope.canSeeDetails(focus.id)) {
      for (final id in data.siblingsIds(focus.id)) {
        if (id == focus.id || !currentScope.canSee(id)) continue;
        if (addPerson(id, 0, tr('خواهر/برادر')) != null) siblingIds.add(id);
      }
      for (final id in siblingIds) {
        var linked = false;
        for (final parentId in data.sharedParentIds(focus.id, id)) {
          if (!data.isParentOf(parentId, focus.id) ||
              !data.isParentOf(parentId, id)) {
            continue;
          }
          if (nodes.containsKey(parentId)) {
            addEdge(parentId, id);
            linked = true;
          }
        }
        // If the common parent is outside this chart's visible generations,
        // use a direct lateral sibling connector, never a parent connector.
        if (!linked && data.areSiblings(focus.id, id)) {
          addEdge(focus.id, id, kind: _ChartEdgeKind.sibling);
        }
      }
    }

    // Known spouse is shown only if the relationship itself is within scope.
    final partnerId = data.partnerIdOf(focus.id);
    if (otherGenerations > 0 &&
        partnerId != null &&
        currentScope.canSee(partnerId)) {
      if (addPerson(partnerId, 0, tr('همسر')) != null) {
        addEdge(focus.id, partnerId, kind: _ChartEdgeKind.partner);
      }
    }

    // Children and later generations; side-branch expansion is separately
    // controlled by the "others" setting and is still privacy-filtered.
    final childSeeds = <String>[focus.id];
    final sideBranchNodes = <String>{};
    if (otherGenerations > 1) {
      childSeeds.addAll(siblingIds);
      sideBranchNodes.addAll(siblingIds);
    }
    final sideDepth = otherGenerations > 1 ? otherGenerations - 1 : 0;
    final expansionDepth =
        childGenerations > sideDepth ? childGenerations : sideDepth;
    var childFrontier = childSeeds.toSet().toList();
    for (var level = 1;
        level <= expansionDepth && childFrontier.isNotEmpty;
        level++) {
      final next = <String>[];
      for (final parentId in childFrontier) {
        final isFocusBranch = parentId == focus.id ||
            siblingIds.contains(parentId) ||
            nodes[parentId]?.relation == 'فرزند';
        if (!isFocusBranch) continue;
        final parent = data.byId(parentId);
        if (parent == null || !currentScope.canSeeDetails(parentId)) continue;
        final allowedDepth =
            sideBranchNodes.contains(parentId) ? sideDepth : childGenerations;
        if (level > allowedDepth) continue;
        for (final childId in data.childrenIds(parentId)) {
          if (!data.isParentOf(parentId, childId) ||
              !currentScope.canSee(childId)) {
            continue;
          }
          final childNode = addPerson(childId, level, tr('فرزند'));
          if (childNode == null) continue;
          addEdge(parentId, childId);
          final child = data.byId(childId);
          if (child != null) {
            for (final otherParent in <String>[
              child.fatherId,
              child.motherId
            ]) {
              if (otherParent.isNotEmpty &&
                  otherParent != parentId &&
                  nodes.containsKey(otherParent)) {
                addEdge(otherParent, childId);
              }
            }
          }
          if (sideBranchNodes.contains(parentId)) sideBranchNodes.add(childId);
          if (!next.contains(childId)) next.add(childId);
        }
      }
      childFrontier = next;
    }

    // Draft-only people created in either chart or interview. Iterate so that
    // a new ancestor can itself have a new parent without touching AppData.
    final sectionTasks = prog.queue.where(currentScope.canInterview).toList();
    final processed = <String>{};
    for (var pass = 0; pass < sectionTasks.length + 1; pass++) {
      var madeProgress = false;
      for (final task in sectionTasks) {
        if (processed.contains(task.id)) continue;
        if (task.personId.isNotEmpty) {
          if (nodes.containsKey(task.personId)) {
            final item = nodes[task.personId]!;
            if (item.task == null || (!task.done && item.task!.done)) {
              item.task = task;
            }
            if (nodes.containsKey(task.slotAnchor)) {
              switch (task.kind) {
                case 'ancestry':
                  if (task.slotField == 'f' || task.slotField == 'm') {
                    addEdge(
                      task.personId,
                      task.slotAnchor,
                      allowProposed: true,
                    );
                  }
                  break;
                case 'child':
                  addEdge(
                    task.slotAnchor,
                    task.personId,
                    allowProposed: true,
                  );
                  break;
                case 'sibling':
                  addEdge(
                    task.slotAnchor,
                    task.personId,
                    kind: _ChartEdgeKind.sibling,
                    allowProposed: true,
                  );
                  break;
                case 'marriedin':
                  addEdge(
                    task.slotAnchor,
                    task.personId,
                    kind: _ChartEdgeKind.partner,
                    allowProposed: true,
                  );
                  break;
              }
            }
          }
          processed.add(task.id);
          madeProgress = true;
          continue;
        }
        if (task.kind == 'chartperson') {
          processed.add(task.id);
          continue;
        }
        if (!<String>{'ancestry', 'sibling', 'child', 'marriedin'}
            .contains(task.kind)) {
          processed.add(task.id);
          continue;
        }
        final anchorKey = task.slotAnchor;
        if (anchorKey.isEmpty || !nodes.containsKey(anchorKey)) continue;
        final anchorNode = nodes[anchorKey]!;
        final generation = switch (task.kind) {
          'ancestry' => anchorNode.generation - 1,
          'child' => anchorNode.generation + 1,
          _ => anchorNode.generation,
        };
        final key = 'draft:${task.id}';
        if (!nodes.containsKey(key)) {
          if (nodes.length >= maxNodes) {
            truncated = true;
            processed.add(task.id);
            continue;
          }
          final name = task.aux['unknown'] == '1'
              ? tr('نمی‌دانم')
              : task.name.isNotEmpty
                  ? task.name
                  : task.prefill.isNotEmpty
                      ? task.prefill
                      : _roleForTask(task);
          nodes[key] = _ChartNode(
            key: key,
            task: task,
            generation: generation,
            relation: _roleForTask(task),
            label: name,
            nameOnly: (int.tryParse(task.aux['scopeDegree'] ?? '') ??
                    currentScope.degreeForTask(task)) >
                4,
          );
          switch (task.kind) {
            case 'ancestry':
              addEdge(key, anchorKey);
              break;
            case 'child':
              addEdge(anchorKey, key);
              break;
            case 'sibling':
              addEdge(anchorKey, key, kind: _ChartEdgeKind.sibling);
              break;
            case 'marriedin':
              addEdge(anchorKey, key, kind: _ChartEdgeKind.partner);
              break;
          }
        }
        processed.add(task.id);
        madeProgress = true;
      }
      if (!madeProgress) break;
    }

    // A typed spouse in the shared interview draft appears as a separate
    // partner node; spouse details stay in the same TNode and privacy scope.
    for (final task in sectionTasks) {
      final spouseName = task.aux['spName'] ?? '';
      if (spouseName.isEmpty) continue;
      final ownerKey =
          task.personId.isNotEmpty ? task.personId : 'draft:${task.id}';
      if (!nodes.containsKey(ownerKey)) continue;
      final spouseId = task.aux['spPersonId'] ?? '';
      if (spouseId.isNotEmpty && currentScope.canSee(spouseId)) {
        if (addPerson(spouseId, nodes[ownerKey]!.generation, tr('همسر')) != null) {
          addEdge(
            ownerKey,
            spouseId,
            kind: _ChartEdgeKind.partner,
            allowProposed: true,
          );
        }
      } else if (currentScope.degreeForTask(task) < 4) {
        final spouseKey = 'draft-spouse:${task.id}';
        if (!nodes.containsKey(spouseKey) && nodes.length < maxNodes) {
          nodes[spouseKey] = _ChartNode(
            key: spouseKey,
            task: task,
            generation: nodes[ownerKey]!.generation,
            relation: tr('همسر'),
            label: spouseName,
          );
          addEdge(ownerKey, spouseKey, kind: _ChartEdgeKind.partner);
        }
      }
    }

    // Empty parent cards become closed/green if the interview explicitly saved
    // "unknown" for that slot; otherwise they remain faint and clickable.
    for (final slot in parentSlots) {
      final hasTask = sectionTasks.any((t) =>
          t.kind == 'ancestry' &&
          t.slotAnchor == slot.anchorKey &&
          t.slotField == slot.field);
      // An add-parent tile belongs only to an actually empty parent field.
      // Known parents are represented by their person card and relationship
      // edge above; drafts for that same field replace the empty tile.
      if (hasTask) continue;
      final ownerId = slot.anchorKey ?? '';
      TNode? ownerTask;
      final unknownKey =
          slot.field == 'f' ? 'unknown_father' : 'unknown_mother';
      for (final task in sectionTasks) {
        if ((task.personId == ownerId ||
                (ownerId.startsWith('draft:') &&
                    'draft:${task.id}' == ownerId)) &&
            task.aux[unknownKey] == '1') {
          ownerTask = task;
          break;
        }
      }
      final unknown = ownerTask != null;
      final slotted = _ChartNode.slot(
        key: slot.key,
        generation: slot.generation,
        relation: slot.relation,
        label: slot.label,
        field: slot.field,
        anchorKey: slot.anchorKey,
        ancestorLine: slot.ancestorLine,
        unknown: unknown,
        ownerTask: ownerTask,
        ownerStep: slot.field == 'f' ? 'father' : 'mother',
      );
      nodes[slotted.key] = slotted;
      final childKey = slot.anchorKey ?? '';
      if (nodes.containsKey(childKey)) addEdge(slotted.key, childKey);
    }

    // Missing parent slots on draft ancestors can be continued arbitrarily on
    // the direct line; their detail-only steps are still suppressed after 4.
    for (final task in sectionTasks) {
      if (task.kind != 'ancestry' || task.aux['unknown'] == '1') continue;
      final draftKey = 'draft:${task.id}';
      if (!nodes.containsKey(draftKey)) continue;
      final allowed = currentScope.permittedSteps(task);
      for (final pair in <(String, String)>[
        ('f', 'father'),
        ('m', 'mother'),
      ]) {
        if (!allowed.contains(pair.$2)) continue;
        final hasTask = sectionTasks.any((candidate) =>
            candidate.kind == 'ancestry' &&
            candidate.slotAnchor == 'draft:${task.id}' &&
            candidate.slotField == pair.$1);
        if (hasTask) continue;
        final unknown = task.aux['unknown_${pair.$2}'] == '1';
        final slot = _ChartNode.slot(
          key: 'slot:draft:${task.id}:${pair.$1}',
          generation: nodes[draftKey]!.generation - 1,
          relation: pair.$2 == 'father' ? tr('پدر') : tr('مادر'),
          label: _parentSlotLabel(pair.$1, nodes[draftKey]!.label),
          field: pair.$1,
          anchorKey: 'draft:${task.id}',
          ownerLabel: nodes[draftKey]!.label,
          ancestorLine: task.aux['ancestorLine'] == '1',
          unknown: unknown,
          ownerTask: unknown ? task : null,
          ownerStep: unknown ? pair.$2 : null,
        );
        nodes[slot.key] = slot;
        addEdge(slot.key, draftKey);
      }
    }

    // One plus tile per permitted family action; these are also available when
    // the chart is centered on a person in a paternal/maternal section.
    if (currentScope.canAddSibling(focus.id)) {
      final listTask =
          _findTask(prog, kind: 'siblist', anchor: focus.id, field: 'self');
      final slot = _ChartNode.slot(
        key: 'slot:${focus.id}:siblings',
        generation: 0,
        relation: tr('خواهر/برادر'),
        label: tr('افزودن خواهر یا برادر'),
        field: 'siblings',
        anchorKey: focus.id,
        unknown: listTask?.aux['unknown'] == '1',
      )..task = listTask;
      nodes[slot.key] = slot;
      addEdge(focus.id, slot.key, kind: _ChartEdgeKind.sibling);
    }
    if (childGenerations > 0 && currentScope.canAddChild(focus.id)) {
      final listTask = _findTask(prog,
          kind: 'childrenlist', anchor: focus.id, field: 'self');
      final slot = _ChartNode.slot(
        key: 'slot:${focus.id}:children',
        generation: 1,
        relation: tr('فرزند'),
        label: tr('افزودن فرزند'),
        field: 'children',
        anchorKey: focus.id,
        unknown: listTask?.aux['unknown'] == '1',
      )..task = listTask;
      nodes[slot.key] = slot;
      addEdge(focus.id, slot.key);
    }
    if (otherGenerations > 0 &&
        data.partnerIdOf(focus.id) == null &&
        currentScope.canAddSpouse(focus.id)) {
      final partnerTask =
          _findTask(prog, kind: 'marriedin', anchor: focus.id, field: 'pid');
      final slot = _ChartNode.slot(
        key: 'slot:${focus.id}:spouse',
        generation: 0,
        relation: tr('همسر'),
        label: tr('افزودن همسر'),
        field: 'pid',
        anchorKey: focus.id,
        unknown: partnerTask?.aux['unknown'] == '1',
      )..task = partnerTask;
      nodes[slot.key] = slot;
      addEdge(focus.id, slot.key, kind: _ChartEdgeKind.partner);
    }

    final generations = nodes.values.map((n) => n.generation).toSet().toList()
      ..sort();
    if (generations.isEmpty) return _ChartGraph.empty;
    final rows = <int, List<_ChartNode>>{};
    for (final generation in generations) {
      rows[generation] =
          nodes.values.where((n) => n.generation == generation).toList();
    }

    // Keep siblings together, put their add tile after the group, and keep a
    // spouse immediately beside the focus person. Other rows are ordered by
    // connected relatives (barycentric ordering) to reduce crossing links.
    final focusRow = rows[0];
    if (focusRow != null && focusRow.isNotEmpty) {
      final ordered = <_ChartNode>[];
      final used = <String>{};
      void take(String key) {
        for (final item in focusRow) {
          if (item.key == key && used.add(key)) {
            ordered.add(item);
            break;
          }
        }
      }

      for (final id in siblingIds) {
        take(id);
      }
      take('slot:${focus.id}:siblings');
      take(focus.id);
      final focusPartners = <String>{};
      for (final edge in edges) {
        if (edge.kind != _ChartEdgeKind.partner) continue;
        if (edge.from == focus.id) focusPartners.add(edge.to);
        if (edge.to == focus.id) focusPartners.add(edge.from);
      }
      for (final key in focusPartners) {
        take(key);
      }
      for (final item in focusRow) {
        if (used.add(item.key)) ordered.add(item);
      }
      rows[0] = ordered;
    }

    final initialOrder = <String, int>{};
    for (final row in rows.values) {
      for (var i = 0; i < row.length; i++) {
        initialOrder[row[i].key] = i;
      }
    }
    final negativeRows = generations.where((g) => g < 0).toList().reversed;
    for (final generation in negativeRows) {
      final neighborGeneration = generations
          .where((g) => g > generation)
          .fold<int?>(null, (best, g) => best == null || g < best ? g : best);
      if (neighborGeneration == null || rows[neighborGeneration] == null) {
        continue;
      }
      final neighborOrder = <String, int>{};
      final neighbors = rows[neighborGeneration]!;
      for (var i = 0; i < neighbors.length; i++) {
        neighborOrder[neighbors[i].key] = i;
      }
      final row = rows[generation]!;
      final scored = row.indexed.map((entry) {
        final item = entry.$2;
        final scores = <int>[];
        for (final edge in edges) {
          if (edge.kind == _ChartEdgeKind.parent &&
              edge.from == item.key &&
              neighborOrder.containsKey(edge.to)) {
            scores.add(neighborOrder[edge.to]!);
          }
        }
        final score = scores.isEmpty
            ? (neighbors.length + (initialOrder[item.key] ?? entry.$1))
                .toDouble()
            : scores.reduce((a, b) => a + b) / scores.length;
        return (item: item, score: score, order: entry.$1);
      }).toList()
        ..sort((a, b) {
          final byFamily = a.score.compareTo(b.score);
          return byFamily != 0 ? byFamily : a.order.compareTo(b.order);
        });
      rows[generation] = scored.map((entry) => entry.item).toList();
    }

    for (final generation in generations.where((g) => g > 0)) {
      final neighborGeneration = generations
          .where((g) => g < generation)
          .fold<int?>(null, (best, g) => best == null || g > best ? g : best);
      if (neighborGeneration == null || rows[neighborGeneration] == null) {
        continue;
      }
      final neighborOrder = <String, int>{};
      final neighbors = rows[neighborGeneration]!;
      for (var i = 0; i < neighbors.length; i++) {
        neighborOrder[neighbors[i].key] = i;
      }
      final row = rows[generation]!;
      final scored = row.indexed.map((entry) {
        final item = entry.$2;
        final scores = <int>[];
        for (final edge in edges) {
          if (edge.kind == _ChartEdgeKind.parent &&
              edge.to == item.key &&
              neighborOrder.containsKey(edge.from)) {
            scores.add(neighborOrder[edge.from]!);
          }
        }
        final score = scores.isEmpty
            ? (neighbors.length + (initialOrder[item.key] ?? entry.$1))
                .toDouble()
            : scores.reduce((a, b) => a + b) / scores.length;
        return (item: item, score: score, order: entry.$1);
      }).toList()
        ..sort((a, b) {
          final byFamily = a.score.compareTo(b.score);
          return byFamily != 0 ? byFamily : a.order.compareTo(b.order);
        });
      rows[generation] = scored.map((entry) => entry.item).toList();
    }

    final widest =
        rows.values.fold<int>(0, (m, row) => m > row.length ? m : row.length);
    const cardWidth = 154.0;
    const cardHeight = 82.0;
    const gapX = 22.0;
    const rowGap = 72.0;
    const pad = 44.0;
    final calculatedWidth =
        widest * cardWidth + (widest > 1 ? widest - 1 : 0) * gapX + pad * 2;
    final width = math.max(760.0, calculatedWidth).toDouble();
    final height = pad * 2 + rows.length * (cardHeight + rowGap);
    final positions = <String, Offset>{};
    var rowIndex = 0;
    for (final generation in generations) {
      final row = rows[generation]!;
      final rowWidth =
          row.length * cardWidth + (row.length > 1 ? row.length - 1 : 0) * gapX;
      final startX = (width - rowWidth) / 2;
      final y = pad + rowIndex * (cardHeight + rowGap);
      for (var i = 0; i < row.length; i++) {
        positions[row[i].key] = Offset(startX + i * (cardWidth + gapX), y);
      }
      rowIndex++;
    }
    return _ChartGraph(
      nodes: nodes,
      edges: edges,
      positions: positions,
      width: width,
      height: height,
      cardWidth: cardWidth,
      cardHeight: cardHeight,
      truncated: truncated,
    );
  }

  TNode? _findTask(
    TreeProgress progress, {
    required String kind,
    required String anchor,
    required String field,
  }) {
    for (final task in progress.queue) {
      if (task.kind == kind &&
          task.slotAnchor == anchor &&
          task.slotField == field) {
        return task;
      }
    }
    return null;
  }

  String _roleForTask(TNode task) => switch (task.kind) {
        'ancestry' => task.slotField == 'f' ? tr('پدر') : tr('مادر'),
        'child' => tr('فرزند'),
        'sibling' => tr('خواهر/برادر'),
        'marriedin' => tr('همسر'),
        _ => tr('فرد'),
      };

  Widget _sectionSelector() {
    final titles = <String, String>{
      'family': tr('خانواده من'),
      'paternal': tr('شجره پدری'),
      'maternal': tr('شجره مادری'),
    };
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
      child: Wrap(
        alignment: WrapAlignment.center,
        spacing: 8,
        children: titles.entries.map((entry) {
          final selected = section == entry.key;
          return ChoiceChip(
            selected: selected,
            label: Text(entry.value),
            avatar: Icon(
              entry.key == 'family'
                  ? Icons.home_filled
                  : entry.key == 'paternal'
                      ? Icons.account_tree_outlined
                      : Icons.account_tree_rounded,
              size: 17,
              color: selected ? Colors.white : Brand.teal,
            ),
            selectedColor: Brand.teal,
            backgroundColor: Colors.white,
            labelStyle: TextStyle(
              color: selected ? Colors.white : Brand.navy,
              fontWeight: selected ? FontWeight.bold : FontWeight.w500,
              fontSize: 12,
            ),
            onSelected: (_) => _selectSection(entry.key),
          );
        }).toList(),
      ),
    );
  }

  Widget _searchBox() {
    final results = _searchResults();
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 4),
      child: Column(
        children: [
          AdvancedSearchField(
            storageKey: 'tree-chart-search',
            controller: _searchController,
            focusNode: _searchFocusNode,
            initialOptions: _searchOptions,
            onChanged: (query, options) => setState(() {
              searchQuery = query;
              _searchOptions = options;
            }),
            onSubmitted: (_) {
              if (results.isNotEmpty) _focusPerson(results.first);
            },
            textDirection: TextDirection.rtl,
            decoration: InputDecoration(
              hintText: tr('جست‌وجو در افراد قابل‌نمایش'),
              prefixIcon: const Icon(Icons.search_rounded),
              suffixIcon: searchQuery.isEmpty
                  ? null
                  : IconButton(
                      onPressed: () => setState(() {
                        searchQuery = '';
                        _searchController.clear();
                      }),
                      icon: const Icon(Icons.close_rounded),
                    ),
              filled: true,
              fillColor: Colors.white,
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(vertical: 12),
              border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide.none),
            ),
          ),
          if (searchQuery.trim().length >= 2)
            Container(
              margin: const EdgeInsets.only(top: 4),
              constraints: const BoxConstraints(maxHeight: 170),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xFFE0E5E7)),
              ),
              child: results.isEmpty
                  ?       ListTile(
                      dense: true,
                      title: Text(tr('فردی در محدودهٔ قابل‌نمایش پیدا نشد')),
                    )
                  : ListView.builder(
                      shrinkWrap: true,
                      itemCount: results.length,
                      itemBuilder: (context, index) {
                        final person = results[index];
                        return Material(
                          color: Colors.white,
                          child: ListTile(
                            dense: true,
                            leading: const Icon(Icons.person_outline,
                                color: Brand.teal),
                            title: Text(
                                scope?.nameFor(person) ?? person.displayName),
                            onTap: () => _focusPerson(person),
                          ),
                        );
                      },
                    ),
            ),
        ],
      ),
    );
  }

  Widget _toolbar() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 2,
        children: [
          IconButton(
            tooltip: tr('کوچک‌نمایی'),
            onPressed: () => _zoom(.82),
            icon: const Icon(Icons.zoom_out_rounded),
          ),
          IconButton(
            tooltip: tr('بزرگ‌نمایی'),
            onPressed: () => _zoom(1.22),
            icon: const Icon(Icons.zoom_in_rounded),
          ),
          IconButton(
            tooltip: tr('مرکز کردن نمودار'),
            onPressed: () => setState(() {
              _transform.value = Matrix4.identity();
              _needsCenter = true;
            }),
            icon: const Icon(Icons.center_focus_strong_rounded),
          ),
          TextButton.icon(
            onPressed: _showGenerationSettings,
            icon: const Icon(Icons.tune_rounded, size: 18),
            label: Text(
                trf('نسل‌ها  {0} / {1} / {2}', [parentGenerations, childGenerations, otherGenerations])),
          ),
        ],
      ),
    );
  }

  void _zoom(double scale) {
    final next = _transform.value.clone()..scale(scale);
    _transform.value = next;
  }

  Widget _legend() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 3, 12, 7),
      child: Wrap(
        alignment: WrapAlignment.center,
        spacing: 14,
        runSpacing: 4,
        children:       [
          _LegendItem(color: Color(0xFF299A69), text: tr('تکمیل‌شده')),
          _LegendItem(color: Color(0xFFE69A2D), text: tr('در انتظار تکمیل')),
          _LegendItem(color: Color(0xFF8A63A7), text: tr('نگه‌داشته‌شده برای بعد')),
          _LegendItem(color: Color(0xFF2A9D8F), text: tr('ثبت‌شده در شجره')),
          _LegendItem(
              color: Color(0xFF8A63A7),
              text: tr('رابطهٔ پیشنهادی · خط‌چین'),
              dashed: true),
          _LegendItem(color: Color(0xFF9AA6AF), text: tr('ثبت‌نشده / نامعلوم')),
        ],
      ),
    );
  }

  Widget _graphView() {
    final graph = _buildGraph();
    if (graph.nodes.isEmpty) {
      return       Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            tr('چارت برای این انتخاب در دسترس نیست.\nشناسهٔ کاربر یا دادهٔ درخت را بررسی کنید.'),
            textAlign: TextAlign.center,
            style: TextStyle(color: Brand.textMuted, height: 1.8),
          ),
        ),
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        if (_needsCenter && MediaQuery.of(context).viewInsets.bottom == 0) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted || !_needsCenter) return;
            final focus = graph.positions[focusId];
            if (focus == null) return;
            var scale = constraints.maxWidth / graph.width * 1.3;
            if (scale > 1) scale = 1;
            if (scale < .28) scale = .28;
            final tx = constraints.maxWidth / 2 -
                (focus.dx + graph.cardWidth / 2) * scale;
            final ty = constraints.maxHeight / 2 -
                (focus.dy + graph.cardHeight / 2) * scale;
            _transform.value = Matrix4.identity()
              ..translate(tx, ty)
              ..scale(scale);
            _needsCenter = false;
          });
        }
        return Stack(
          children: [
            InteractiveViewer(
              transformationController: _transform,
              constrained: false,
              minScale: .28,
              maxScale: 2.8,
              boundaryMargin: const EdgeInsets.all(240),
              child: RepaintBoundary(
                key: _captureKey,
                child: Container(
                  width: graph.width,
                  height: graph.height,
                  color: const Color(0xFFFBFCFC),
                  child: Stack(
                    children: [
                      Positioned.fill(
                        child: CustomPaint(
                          painter: _TreeLinksPainter(graph),
                        ),
                      ),
                      for (final node in graph.nodes.values)
                        Positioned(
                          left: graph.positions[node.key]?.dx ?? 0,
                          top: graph.positions[node.key]?.dy ?? 0,
                          width: graph.cardWidth,
                          height: graph.cardHeight,
                          child: _nodeCard(node),
                        ),
                    ],
                  ),
                ),
              ),
            ),
            if (graph.truncated)
              Positioned(
                left: 10,
                bottom: 10,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: Colors.white.withOpacity(.94),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: Brand.gold),
                  ),
                  child:       Padding(
                    padding: EdgeInsets.all(8),
                    child: Text(
                        tr('برای روان‌ماندن نمودار، بخشی از افراد جمع شده‌اند.'),
                        style: TextStyle(fontSize: 10, color: Brand.navy)),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _nodeCard(_ChartNode node) {
    final color = _nodeColor(node);
    final border = _nodeBorder(node);
    final subtitle = _nodeStatus(node);
    return Semantics(
      button: true,
      label: '${node.label}، $subtitle',
      child: Material(
        color: color,
        elevation: node.isSlot ? 0 : 2,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(15),
          side: BorderSide(color: border, width: node.isSlot ? 1.4 : 1.2),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(15),
          onTap: () => _onNodeTap(node),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(8, 7, 8, 6),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  node.task?.deferred == true
                      ? Icons.pause_circle_outline_rounded
                      : node.isSlot
                          ? node.unknown
                              ? Icons.help_outline_rounded
                              : Icons.add_circle_outline_rounded
                          : node.task?.aux['unknown'] == '1'
                              ? Icons.help_outline_rounded
                              : Icons.person_rounded,
                  size: 17,
                  color: border,
                ),
                const SizedBox(height: 2),
                Text(
                  node.label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: node.unknown || node.task?.aux['unknown'] == '1'
                        ? Brand.textMuted
                        : Brand.navy,
                    fontSize: 12,
                    height: 1.2,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: TextStyle(color: border, fontSize: 9.5),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Color _nodeColor(_ChartNode node) {
    if (node.task?.deferred == true) return const Color(0xFFF3EAF8);
    if (node.isSlot) {
      if (node.unknown) return const Color(0xFFF1F3F4);
      if (node.task != null && !node.task!.done) {
        return const Color(0xFFFFF3E0);
      }
      if (node.task?.done == true) return const Color(0xFFE5F4EA);
      return const Color(0xFFF4F6F7);
    }
    if (node.task?.aux['unknown'] == '1') return const Color(0xFFF1F3F4);
    if (node.task != null && !node.task!.done) return const Color(0xFFFFF3E0);
    if (node.task?.done == true) return const Color(0xFFE5F4EA);
    if (node.nameOnly) return const Color(0xFFF0F2F3);
    return const Color(0xFFEAF2F7);
  }

  Color _nodeBorder(_ChartNode node) {
    if (node.task?.deferred == true) return const Color(0xFF8A63A7);
    if (node.isSlot) {
      if (node.unknown) return const Color(0xFF9AA6AF);
      if (node.task != null && !node.task!.done) {
        return const Color(0xFFE69A2D);
      }
      if (node.task?.done == true) return const Color(0xFF299A69);
      return const Color(0xFF9AA6AF);
    }
    if (node.task?.aux['unknown'] == '1') return const Color(0xFF9AA6AF);
    if (node.task != null && !node.task!.done) return const Color(0xFFE69A2D);
    if (node.task?.done == true) return const Color(0xFF299A69);
    if (node.nameOnly) return const Color(0xFF88939B);
    return Brand.teal;
  }

  String _nodeStatus(_ChartNode node) {
    if (node.task?.deferred == true) return tr('برای ادامه نگه داشته شد');
    if (node.isSlot) {
      if (node.unknown) return tr('نامعلوم · ثبت قدیمی');
      if (node.task != null && !node.task!.done) return tr('در انتظار تکمیل');
      if (node.task?.done == true) return tr('تکمیل‌شده · افزودن مورد دیگر');
      final owner = node.ownerLabel;
      return owner == null || owner.isEmpty
          ? tr('ثبت‌نشده · برای افزودن بزنید')
          : trf('ثبت‌نشده · افزودن برای {0}', [owner]);
    }
    if (node.task?.aux['unknown'] == '1') return tr('نامعلوم · ثبت قدیمی');
    final task = node.task;
    final person = node.person;
    if (task != null &&
        person != null &&
        task.kind == 'chartperson' &&
        task.name.trim().isNotEmpty &&
        task.name.trim() != person.name.trim()) {
      return tr('نام پیشنهادی · در انتظار بررسی');
    }
    if (task != null && !task.done) return tr('در انتظار بررسی');
    if (task?.done == true) return tr('تکمیل‌شده');
    if (node.nameOnly) return tr('نیای مستقیم · فقط نام');
    return node.relation;
  }

  @override
  Widget build(BuildContext context) {
    final saved = progress;
    final currentScope = scope;
    if (saved == null || currentScope == null) {
      return const Scaffold(
        backgroundColor: Brand.bg,
        body: Center(child: CircularProgressIndicator(color: Brand.teal)),
      );
    }
    return Scaffold(
      backgroundColor: Brand.bg,
      appBar: AppBar(
        backgroundColor: Brand.navy,
        foregroundColor: Colors.white,
        leading: IconButton(
          tooltip: tr('بازگشت به شجره‌نامه'),
          onPressed: _returnToPreviousPage,
          icon: const Icon(Icons.arrow_forward_rounded),
        ),
        title:       Text(tr('چارت شجره‌نامه'),
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
        actions: [
          if (exporting)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 16),
              child: Center(
                  child: SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                          strokeWidth: 2, color: Colors.white))),
            )
          else
            IconButton(
              tooltip: tr('خروجی تصویر یا PDF'),
              onPressed: _showExportOptions,
              icon: const Icon(Icons.ios_share_rounded),
            ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            _sectionSelector(),
            _searchBox(),
            _toolbar(),
            _legend(),
            Container(
              width: double.infinity,
              margin: const EdgeInsets.fromLTRB(12, 0, 12, 8),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFFE0E5E7)),
              ),
              child: Text(
                trf('{0} · پیش‌نویس چارت و مصاحبه مشترک است؛ ', [_sectionTitle()]) +
                tr('گزارش‌ها برای بررسی مدیر می‌روند. ') +
                tr('اطلاعات عادی تا درجهٔ ۴ و اجداد مستقیم پس از آن فقط با نام نمایش داده می‌شوند. ') +
                trf('{0} شاخهٔ باز', [saved.totalOpen]),
                textAlign: TextAlign.center,
                style: const TextStyle(
                    color: Brand.textMuted, fontSize: 10.5, height: 1.5),
              ),
            ),
            Expanded(child: _graphView()),
          ],
        ),
      ),
    );
  }
}

class _GenerationValues {
  final int parents;
  final int children;
  final int others;
  const _GenerationValues(this.parents, this.children, this.others);
}

class _GenerationSettingsSheet extends StatefulWidget {
  final int parents;
  final int children;
  final int others;
  const _GenerationSettingsSheet({
    required this.parents,
    required this.children,
    required this.others,
  });

  @override
  State<_GenerationSettingsSheet> createState() =>
      _GenerationSettingsSheetState();
}

class _GenerationSettingsSheetState extends State<_GenerationSettingsSheet> {
  late int parents = widget.parents;
  late int children = widget.children;
  late int others = widget.others;

  Widget _slider(
      String title, int value, int max, ValueChanged<int> onChanged) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
                child: Text(title,
                    style: const TextStyle(fontWeight: FontWeight.w600))),
            Text(value == 0 ? tr('پنهان') : trf('{0} نسل', [value]),
                style: const TextStyle(color: Brand.teal, fontSize: 12)),
          ],
        ),
        Slider(
          value: value.toDouble(),
          min: 0,
          max: max.toDouble(),
          divisions: max,
          activeColor: Brand.teal,
          onChanged: (v) => onChanged(v.round()),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
                  Text(tr('تنظیم نسل‌های نمایشی'),
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
                  Text(
              tr('خط اجداد مستقیم را می‌توانید مرحله‌به‌مرحله هرقدر لازم است ادامه دهید؛ شاخه‌های جانبی بیرون از محدوده حذف می‌شوند.'),
              textAlign: TextAlign.center,
              style:
                  TextStyle(color: Brand.textMuted, fontSize: 11, height: 1.6),
            ),
            const SizedBox(height: 12),
            _slider(tr('نسل‌های والدین و اجداد'), parents, 8,
                (v) => setState(() => parents = v)),
            _slider(tr('نسل‌های فرزندان'), children, 5,
                (v) => setState(() => children = v)),
            _slider(tr('دیگران (خواهر/برادر و شاخه‌های نزدیک)'), others, 4,
                (v) => setState(() => others = v)),
            const SizedBox(height: 4),
            FilledButton.icon(
              onPressed: () => Navigator.of(context)
                  .pop(_GenerationValues(parents, children, others)),
              icon: const Icon(Icons.check_rounded),
              label:       Text(tr('اعمال')),
            ),
          ],
        ),
      ),
    );
  }
}

class _LegendItem extends StatelessWidget {
  final Color color;
  final String text;
  final bool dashed;
  const _LegendItem({
    required this.color,
    required this.text,
    this.dashed = false,
  });

  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (dashed)
            Icon(Icons.more_horiz_rounded, size: 16, color: color)
          else
            Container(
              width: 9,
              height: 9,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
          const SizedBox(width: 5),
          Text(text,
              style: const TextStyle(color: Brand.textMuted, fontSize: 10)),
        ],
      );
}

class _ChartNode {
  final String key;
  final Person? person;
  TNode? task;
  final int generation;
  final String relation;
  final String label;
  final bool nameOnly;
  final bool isSlot;
  final String field;
  final String? anchorKey;
  final String? ownerLabel;
  final bool ancestorLine;
  final bool unknown;
  final TNode? ownerTask;
  final String? ownerStep;

  _ChartNode({
    required this.key,
    this.person,
    this.task,
    required this.generation,
    required this.relation,
    required this.label,
    this.nameOnly = false,
  })  : isSlot = false,
        field = '',
        anchorKey = null,
        ownerLabel = null,
        ancestorLine = false,
        unknown = false,
        ownerTask = null,
        ownerStep = null;

  _ChartNode.slot({
    required this.key,
    required this.generation,
    required this.relation,
    required this.label,
    required this.field,
    required this.anchorKey,
    this.ownerLabel,
    this.ancestorLine = false,
    this.unknown = false,
    this.ownerTask,
    this.ownerStep,
  })  : person = null,
        task = null,
        nameOnly = false,
        isSlot = true;
}

class _ChartEdge {
  final String from;
  final String to;
  final _ChartEdgeKind kind;
  final bool proposed;
  const _ChartEdge(
    this.from,
    this.to,
    this.kind, {
    this.proposed = false,
  });
}

enum _ChartEdgeKind { parent, partner, sibling }

class _ChartGraph {
  final Map<String, _ChartNode> nodes;
  final List<_ChartEdge> edges;
  final Map<String, Offset> positions;
  final double width;
  final double height;
  final double cardWidth;
  final double cardHeight;
  final bool truncated;

  const _ChartGraph({
    required this.nodes,
    required this.edges,
    required this.positions,
    required this.width,
    required this.height,
    required this.cardWidth,
    required this.cardHeight,
    required this.truncated,
  });

  static const empty = _ChartGraph(
    nodes: <String, _ChartNode>{},
    edges: <_ChartEdge>[],
    positions: <String, Offset>{},
    width: 0,
    height: 0,
    cardWidth: 0,
    cardHeight: 0,
    truncated: false,
  );
}

class _TreeLinksPainter extends CustomPainter {
  final _ChartGraph graph;
  const _TreeLinksPainter(this.graph);

  @override
  void paint(Canvas canvas, Size size) {
    final cards = <String, Rect>{
      for (final entry in graph.positions.entries)
        entry.key: Rect.fromLTWH(
          entry.value.dx,
          entry.value.dy,
          graph.cardWidth,
          graph.cardHeight,
        ),
    };
    final routes = TreeChartLinkRouter.route(
      cards: cards,
      links: graph.edges
          .map((edge) => TreeChartLink(
                from: edge.from,
                to: edge.to,
                kind: switch (edge.kind) {
                  _ChartEdgeKind.parent => TreeChartLinkKind.parent,
                  _ChartEdgeKind.partner => TreeChartLinkKind.partner,
                  _ChartEdgeKind.sibling => TreeChartLinkKind.sibling,
                },
                proposed: edge.proposed,
              ))
          .toList(),
    );
    final branchColors = TreeChartBranchPalette.forRoutes(routes);

    for (final route in routes) {
      if (route.points.length < 2) continue;
      final paint = Paint()
        ..color = (branchColors[route.branchKey] ?? Brand.teal)
            .withOpacity(route.kind == TreeChartLinkKind.partner ? .9 : .78)
        ..strokeWidth = route.kind == TreeChartLinkKind.sibling ? 1.7 : 2
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;
      final path = Path()..moveTo(route.points.first.dx, route.points.first.dy);
      for (final point in route.points.skip(1)) {
        path.lineTo(point.dx, point.dy);
      }
      _drawPath(canvas, path, paint, dashed: route.dashed);
    }
  }

  void _drawPath(
    Canvas canvas,
    Path path,
    Paint paint, {
    required bool dashed,
  }) {
    if (!dashed) {
      canvas.drawPath(path, paint);
      return;
    }
    const dashLength = 6.0;
    const gapLength = 4.0;
    for (final metric in path.computeMetrics()) {
      var distance = 0.0;
      while (distance < metric.length) {
        final end = math.min(distance + dashLength, metric.length);
        canvas.drawPath(metric.extractPath(distance, end), paint);
        distance = end + gapLength;
      }
    }
  }

  @override
  bool shouldRepaint(covariant _TreeLinksPainter oldDelegate) =>
      oldDelegate.graph != graph;
}
