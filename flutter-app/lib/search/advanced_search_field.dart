import 'dart:async';
import 'dart:convert';

import '../i18n.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../theme.dart';
import 'search_options.dart';

/// A reusable search input with the same Family-Echo-style field filters
/// throughout the app.
class AdvancedSearchField extends StatefulWidget {
  final TextEditingController? controller;
  final FocusNode? focusNode;
  final SearchOptions initialOptions;
  final ValueChangedWithOptions onChanged;
  final InputDecoration decoration;
  final bool autofocus;
  final TextDirection? textDirection;
  final TextInputAction? textInputAction;
  final ValueChanged<String>? onSubmitted;

  /// کلید ماندگاری متن سرچ: اگر داده شود، متن بین دفعات بازشدن این فیلد
  /// (حتی پس از بستن برنامه و بازشدن دوباره) حفظ و هنگام ساخت برمی‌گردد.
  final String? storageKey;

  const AdvancedSearchField({
    super.key,
    this.controller,
    this.focusNode,
    this.initialOptions = const SearchOptions(),
    required this.onChanged,
    this.decoration = const InputDecoration(),
    this.autofocus = false,
    this.textDirection,
    this.textInputAction,
    this.onSubmitted,
    this.storageKey,
  });

  // ── ذخیرهٔ ماندگار متن جستجوها (بین صفحات و اجراهای برنامه) ──
  static final Map<String, String> _persistedQueries = {};
  static bool _persistLoaded = false;

  static Future<Map<String, String>> _loadPersisted() async {
    if (_persistLoaded) return _persistedQueries;
    _persistLoaded = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('search_queries') ?? '{}';
      final m = jsonDecode(raw) as Map<String, dynamic>;
      m.forEach((k, v) {
        if (v is String && v.isNotEmpty) _persistedQueries[k] = v;
      });
    } catch (_) {}
    return _persistedQueries;
  }

  /// متن ذخیره‌شدهٔ یک کلید (پس از اولین لود؛ برای بازیابی نتایج در initState).
  static String? persistedQuery(String key) => _persistedQueries[key];

  /// لود ذخیرهٔ ماندگار و برگرداندن متن یک کلید (برای فیلدهای سرچ ساده).
  static Future<String?> loadPersistedQuery(String key) async {
    final m = await _loadPersisted();
    return m[key];
  }

  static Future<void> persistQueryFor(String key, String value) async {
    if (value.trim().isEmpty) {
      _persistedQueries.remove(key);
    } else {
      _persistedQueries[key] = value;
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('search_queries', jsonEncode(_persistedQueries));
    } catch (_) {}
  }

  @override
  State<AdvancedSearchField> createState() => _AdvancedSearchFieldState();
}

typedef ValueChangedWithOptions = void Function(
    String query, SearchOptions options);

class _AdvancedSearchFieldState extends State<AdvancedSearchField> {
  TextEditingController? _ownedController;
  late SearchOptions _options;
  Timer? _debounce;

  TextEditingController get _controller =>
      widget.controller ?? _ownedController!;

  @override
  void initState() {
    super.initState();
    _options = widget.initialOptions;
    if (widget.controller == null) {
      _ownedController = TextEditingController();
    }
    // بازیابی متن ذخیره‌شدهٔ همین فیلد (بعد از برگشت از پروفایل/بستن صفحه هم بماند)
    final key = widget.storageKey;
    if (key != null) {
      AdvancedSearchField._loadPersisted().then((m) {
        if (!mounted) return;
        final saved = m[key];
        if (saved == null || saved.isEmpty) return;
        if (_controller.text.isNotEmpty) return; // هاست خودش متن داده؛ دست نزن
        _controller.text = saved;
        _controller.selection =
            TextSelection.fromPosition(TextPosition(offset: saved.length));
        widget.onChanged(saved, _options);
      });
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _ownedController?.dispose();
    super.dispose();
  }

  void _emitDebounced(String query) {
    final key = widget.storageKey;
    if (key != null) {
      AdvancedSearchField.persistQueryFor(key, query);
    }
    _debounce?.cancel();
    if (query.trim().isEmpty) {
      widget.onChanged(query, _options);
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 160), () {
      if (mounted) widget.onChanged(query, _options);
    });
  }

  Future<void> _editOptions() async {
    FocusScope.of(context).unfocus();
    final selected = await showModalBottomSheet<SearchOptions>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Brand.bg,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (_) => _SearchOptionsSheet(initial: _options),
    );
    if (!mounted || selected == null) return;
    setState(() => _options = selected);
    widget.onChanged(_controller.text, _options);
  }

  @override
  Widget build(BuildContext context) {
    final customSuffix = widget.decoration.suffixIcon;
    return TextField(
      controller: _controller,
      focusNode: widget.focusNode,
      autofocus: widget.autofocus,
      textDirection: widget.textDirection,
      textInputAction: widget.textInputAction,
      onChanged: (query) {
        setState(() {});
        _emitDebounced(query);
      },
      onSubmitted: (query) {
        _debounce?.cancel();
        widget.onChanged(query, _options);
        widget.onSubmitted?.call(query);
      },
      // کادر سرچ بزرگ‌تر و خوانا‌تر: متن ۱۶.۵ و جای کافی برای انگشت
      style: const TextStyle(fontSize: 16.5, height: 1.5),
      decoration: widget.decoration.copyWith(
        isDense: false,
        contentPadding: widget.decoration.contentPadding ??
            const EdgeInsets.symmetric(horizontal: 18, vertical: 18),
        hintStyle: (widget.decoration.hintStyle ?? const TextStyle())
            .copyWith(fontSize: 15.5),
        filled: widget.decoration.filled ?? true,
        fillColor: widget.decoration.fillColor ?? Colors.white,
        border: widget.decoration.border ??
            OutlineInputBorder(
              borderRadius: BorderRadius.circular(16),
              borderSide: BorderSide.none,
            ),
        enabledBorder: widget.decoration.enabledBorder ??
            OutlineInputBorder(
              borderRadius: BorderRadius.circular(16),
              borderSide: BorderSide.none,
            ),
        focusedBorder: widget.decoration.focusedBorder ??
            OutlineInputBorder(
              borderRadius: BorderRadius.circular(16),
              borderSide: const BorderSide(color: Brand.teal, width: 1.6),
            ),
        suffixIcon: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (customSuffix != null) customSuffix,
            if (_controller.text.isNotEmpty)
              IconButton(
                tooltip: tr('پاک کردن'),
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.close_rounded, size: 19),
                onPressed: () {
                  _controller.clear();
                  setState(() {});
                  final key = widget.storageKey;
                  if (key != null) {
                    AdvancedSearchField.persistQueryFor(key, '');
                  }
                  widget.onChanged('', _options);
                },
              ),
            IconButton(
              key: const ValueKey<String>('advanced-search-options'),
              tooltip: tr('تنظیمات جستجوی پیشرفته'),
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.tune_rounded),
              onPressed: _editOptions,
            ),
          ],
        ),
        suffixIconConstraints:
            const BoxConstraints(minWidth: 48, minHeight: 48),
      ),
    );
  }
}

class _SearchOptionsSheet extends StatefulWidget {
  final SearchOptions initial;

  const _SearchOptionsSheet({required this.initial});

  @override
  State<_SearchOptionsSheet> createState() => _SearchOptionsSheetState();
}

class _SearchOptionsSheetState extends State<_SearchOptionsSheet> {
  late SearchOptions _draft;

  @override
  void initState() {
    super.initState();
    _draft = widget.initial;
  }

  void _toggle(SearchCategory category, bool value) {
    setState(() {
      _draft = switch (category) {
        SearchCategory.names => _draft.copyWith(names: value),
        SearchCategory.years => _draft.copyWith(years: value),
        SearchCategory.places => _draft.copyWith(places: value),
        SearchCategory.contact => _draft.copyWith(contact: value),
        SearchCategory.biography => _draft.copyWith(biography: value),
      };
    });
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final maxHeight = MediaQuery.sizeOf(context).height * 0.86;
    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.only(bottom: bottomInset),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxHeight),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 10),
              Container(
                width: 38,
                height: 4,
                decoration: BoxDecoration(
                  color: Brand.textMuted.withOpacity(0.35),
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
              const SizedBox(height: 12),
                    ListTile(
                dense: true,
                leading: Icon(Icons.manage_search_rounded, color: Brand.teal),
                title: Text(tr('جستجوی پیشرفته'),
                    style: TextStyle(fontWeight: FontWeight.bold)),
                subtitle: Text(tr('بخش‌هایی را که باید جست‌وجو شوند انتخاب کنید.')),
              ),
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Column(
                    children: [
                      _categoryTile(
                        SearchCategory.names,
                        _draft.names,
                        tr('نام، نام کوچک، نام مستعار و نام خانوادگی'),
                      ),
                      _categoryTile(
                        SearchCategory.years,
                        _draft.years,
                        tr('سال تولد ثبت‌شده'),
                      ),
                      _categoryTile(
                        SearchCategory.places,
                        _draft.places,
                        tr('زادگاه و نشانی'),
                      ),
                      _categoryTile(
                        SearchCategory.contact,
                        _draft.contact,
                        tr('شمارهٔ تماس و راه‌های ارتباطی'),
                      ),
                      _categoryTile(
                        SearchCategory.biography,
                        _draft.biography,
                        tr('زندگینامه و شغل'),
                      ),
                      const Divider(height: 18),
                      SwitchListTile.adaptive(
                        key: const ValueKey<String>('ignore-search-case'),
                        dense: true,
                        contentPadding:
                            const EdgeInsets.symmetric(horizontal: 8),
                        title:       Text(tr('نادیده گرفتن بزرگی و کوچکی حروف')),
                        value: _draft.ignoreCase,
                        onChanged: (value) => setState(() {
                          _draft = _draft.copyWith(ignoreCase: value);
                        }),
                      ),
                      SwitchListTile.adaptive(
                        key: const ValueKey<String>('ignore-search-marks'),
                        dense: true,
                        contentPadding:
                            const EdgeInsets.symmetric(horizontal: 8),
                        title:       Text(tr('نادیده گرفتن اعراب و نشانه‌ها')),
                        subtitle:       Text(
                            tr('حروف عربی/فارسی و رقم‌های هم‌ارز همسان‌سازی می‌شوند.')),
                        value: _draft.ignoreDiacriticsAndSymbols,
                        onChanged: (value) => setState(() {
                          _draft = _draft.copyWith(
                              ignoreDiacriticsAndSymbols: value);
                        }),
                      ),
                      const Divider(height: 18),
                            Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: Padding(
                          padding:
                              EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                          child: Text(tr('تطبیق واژه‌ها'),
                              style: TextStyle(
                                  color: Brand.navy,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 13)),
                        ),
                      ),
                      RadioListTile<SearchMatchMode>(
                        key: const ValueKey<String>('match-all-words'),
                        dense: true,
                        contentPadding:
                            const EdgeInsets.symmetric(horizontal: 8),
                        title:       Text(tr('همهٔ واژه‌ها')),
                        subtitle:       Text(
                            tr('نتیجه باید همهٔ واژه‌های جست‌وجو را داشته باشد.')),
                        value: SearchMatchMode.allWords,
                        groupValue: _draft.matchMode,
                        onChanged: (value) {
                          if (value == null) return;
                          setState(
                              () => _draft = _draft.copyWith(matchMode: value));
                        },
                      ),
                      RadioListTile<SearchMatchMode>(
                        key: const ValueKey<String>('match-any-word'),
                        dense: true,
                        contentPadding:
                            const EdgeInsets.symmetric(horizontal: 8),
                        title:       Text(tr('هرکدام از واژه‌ها')),
                        subtitle:       Text(
                            tr('نتیجه با یکی از واژه‌ها هم نمایش داده می‌شود.')),
                        value: SearchMatchMode.anyWord,
                        groupValue: _draft.matchMode,
                        onChanged: (value) {
                          if (value == null) return;
                          setState(
                              () => _draft = _draft.copyWith(matchMode: value));
                        },
                      ),
                      const SizedBox(height: 6),
                            Card(
                        color: Color(0xFFEAF4F2),
                        child: Padding(
                          padding: EdgeInsets.all(12),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Icon(Icons.lock_outline_rounded,
                                  size: 18, color: Brand.teal),
                              SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  tr('سال، مکان، تماس و زندگینامه فقط برای افرادی جست‌وجو می‌شود که دسترسی دیدن جزئیاتشان را دارید.'),
                                  style: TextStyle(fontSize: 11, height: 1.7),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                    ],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: Row(
                  children: [
                    Expanded(
                      child: TextButton(
                        onPressed: () => Navigator.pop(context),
                        child:       Text(tr('انصراف')),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: () => Navigator.pop(context, _draft),
                        icon: const Icon(Icons.search_rounded, size: 18),
                        label:       Text(tr('اعمال جستجو')),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _categoryTile(
          SearchCategory category, bool enabled, String subtitle) =>
      CheckboxListTile(
        key: ValueKey<String>('search-category-${category.name}'),
        dense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 8),
        title: Text(searchCategoryLabel(category)),
        subtitle: Text(subtitle, style: const TextStyle(fontSize: 11)),
        value: enabled,
        onChanged: (value) => _toggle(category, value ?? false),
        controlAffinity: ListTileControlAffinity.leading,
      );
}
