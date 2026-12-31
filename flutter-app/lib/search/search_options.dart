import '../i18n.dart';
enum SearchCategory { names, years, places, contact, biography }

enum SearchMatchMode { allWords, anyWord }

/// Shared controls for every person-search field in the app.
///
/// Enabling a category never grants access to a person's private details;
/// each caller must provide the privacy policy for its screen.
class SearchOptions {
  final bool names;
  final bool years;
  final bool places;
  final bool contact;
  final bool biography;
  final bool ignoreCase;
  final bool ignoreDiacriticsAndSymbols;
  final SearchMatchMode matchMode;

  const SearchOptions({
    this.names = true,
    this.years = true,
    this.places = true,
    this.contact = true,
    this.biography = true,
    this.ignoreCase = true,
    this.ignoreDiacriticsAndSymbols = true,
    this.matchMode = SearchMatchMode.allWords,
  });

  const SearchOptions.namesOnly()
      : names = true,
        years = false,
        places = false,
        contact = false,
        biography = false,
        ignoreCase = true,
        ignoreDiacriticsAndSymbols = true,
        matchMode = SearchMatchMode.allWords;

  bool includes(SearchCategory category) => switch (category) {
        SearchCategory.names => names,
        SearchCategory.years => years,
        SearchCategory.places => places,
        SearchCategory.contact => contact,
        SearchCategory.biography => biography,
      };

  bool get hasAnyCategory => names || years || places || contact || biography;

  SearchOptions copyWith({
    bool? names,
    bool? years,
    bool? places,
    bool? contact,
    bool? biography,
    bool? ignoreCase,
    bool? ignoreDiacriticsAndSymbols,
    SearchMatchMode? matchMode,
  }) =>
      SearchOptions(
        names: names ?? this.names,
        years: years ?? this.years,
        places: places ?? this.places,
        contact: contact ?? this.contact,
        biography: biography ?? this.biography,
        ignoreCase: ignoreCase ?? this.ignoreCase,
        ignoreDiacriticsAndSymbols:
            ignoreDiacriticsAndSymbols ?? this.ignoreDiacriticsAndSymbols,
        matchMode: matchMode ?? this.matchMode,
      );
}

String searchCategoryLabel(SearchCategory category) => switch (category) {
      SearchCategory.names => tr('نام‌ها'),
      SearchCategory.years => tr('سال‌ها'),
      SearchCategory.places => tr('مکان‌ها'),
      SearchCategory.contact => tr('تماس'),
      SearchCategory.biography => tr('زندگینامه'),
    };

final Map<String, String> _arabicToPersian = <String, String>{
  'ي': tr('ی'),
  'ى': tr('ی'),
  'ك': tr('ک'),
  'ة': tr('ه'),
  'ۀ': tr('ه'),
  'ؤ': tr('و'),
  'إ': tr('ا'),
  'أ': tr('ا'),
  'ٱ': tr('ا'),
  'آ': tr('ا'),
  'ئ': tr('ی'),
};

const Map<String, String> _latinDiacritics = <String, String>{
  'à': 'a',
  'á': 'a',
  'â': 'a',
  'ã': 'a',
  'ä': 'a',
  'å': 'a',
  'ā': 'a',
  'ă': 'a',
  'ą': 'a',
  'æ': 'ae',
  'ç': 'c',
  'ć': 'c',
  'ĉ': 'c',
  'ċ': 'c',
  'č': 'c',
  'ď': 'd',
  'đ': 'd',
  'è': 'e',
  'é': 'e',
  'ê': 'e',
  'ë': 'e',
  'ē': 'e',
  'ĕ': 'e',
  'ė': 'e',
  'ę': 'e',
  'ě': 'e',
  'ĝ': 'g',
  'ğ': 'g',
  'ġ': 'g',
  'ģ': 'g',
  'ĥ': 'h',
  'ħ': 'h',
  'ì': 'i',
  'í': 'i',
  'î': 'i',
  'ï': 'i',
  'ĩ': 'i',
  'ī': 'i',
  'ĭ': 'i',
  'į': 'i',
  'ı': 'i',
  'ĵ': 'j',
  'ķ': 'k',
  'ĺ': 'l',
  'ļ': 'l',
  'ľ': 'l',
  'ŀ': 'l',
  'ł': 'l',
  'ñ': 'n',
  'ń': 'n',
  'ņ': 'n',
  'ň': 'n',
  'ŋ': 'n',
  'ò': 'o',
  'ó': 'o',
  'ô': 'o',
  'õ': 'o',
  'ö': 'o',
  'ø': 'o',
  'ō': 'o',
  'ŏ': 'o',
  'ő': 'o',
  'œ': 'oe',
  'ŕ': 'r',
  'ŗ': 'r',
  'ř': 'r',
  'ś': 's',
  'ŝ': 's',
  'ş': 's',
  'š': 's',
  'ß': 'ss',
  'ţ': 't',
  'ť': 't',
  'ŧ': 't',
  'ù': 'u',
  'ú': 'u',
  'û': 'u',
  'ü': 'u',
  'ũ': 'u',
  'ū': 'u',
  'ŭ': 'u',
  'ů': 'u',
  'ű': 'u',
  'ų': 'u',
  'ŵ': 'w',
  'ý': 'y',
  'ÿ': 'y',
  'ŷ': 'y',
  'ź': 'z',
  'ż': 'z',
  'ž': 'z',
};

/// Normalizes Persian/Arabic spelling, digits, case, marks and symbols.
/// Whitespace remains as word boundaries for ranking and all-words matching.
String normalizeSearchText(
  String value, {
  bool ignoreCase = true,
  bool ignoreDiacriticsAndSymbols = true,
}) {
  final out = StringBuffer();
  for (final rune in value.runes) {
    // Formatting characters and joiners should not make equivalent Persian
    // spellings differ. ZWNJ/ZWJ are ignored, not treated as word separators.
    if (rune == 0x200c ||
        rune == 0x200d ||
        rune == 0x200e ||
        rune == 0x200f ||
        (rune >= 0x202a && rune <= 0x202e) ||
        rune == 0x2060 ||
        rune == 0xfeff) {
      continue;
    }
    if (ignoreDiacriticsAndSymbols &&
        (rune == 0x0640 || _isCombiningMark(rune))) {
      continue;
    }

    if (rune >= 0x06f0 && rune <= 0x06f9) {
      out.writeCharCode(0x30 + rune - 0x06f0);
      continue;
    }
    if (rune >= 0x0660 && rune <= 0x0669) {
      out.writeCharCode(0x30 + rune - 0x0660);
      continue;
    }

    final character = String.fromCharCode(rune);
    if (ignoreDiacriticsAndSymbols) {
      final arabic = _arabicToPersian[character];
      if (arabic != null) {
        out.write(arabic);
        continue;
      }
      final lower = character.toLowerCase();
      final folded = _latinDiacritics[lower];
      if (folded != null) {
        out.write(
            ignoreCase || character == lower ? folded : folded.toUpperCase());
        continue;
      }
    }
    out.write(character);
  }

  var normalized = out.toString();
  if (ignoreCase) normalized = normalized.toLowerCase();
  if (ignoreDiacriticsAndSymbols) {
    normalized =
        normalized.replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), ' ');
  }
  return normalized.replaceAll(RegExp(r'\s+'), ' ').trim();
}

bool _isCombiningMark(int rune) =>
    (rune >= 0x064b && rune <= 0x065f) ||
    rune == 0x0670 ||
    (rune >= 0x06d6 && rune <= 0x06ed) ||
    (rune >= 0x08d3 && rune <= 0x08ff) ||
    (rune >= 0x0300 && rune <= 0x036f) ||
    (rune >= 0x1ab0 && rune <= 0x1aff) ||
    (rune >= 0x1dc0 && rune <= 0x1dff) ||
    (rune >= 0x20d0 && rune <= 0x20ff) ||
    (rune >= 0xfe20 && rune <= 0xfe2f);

/// Returns words from an already normalized query/field value.
List<String> searchTokens(String normalized) => normalized
    .split(RegExp(r'\s+'))
    .where((token) => token.isNotEmpty)
    .toList();
