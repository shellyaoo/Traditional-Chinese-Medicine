import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// 判断一个 Unicode 码位是否为汉字。
bool isHanRune(int cp) =>
    (cp >= 0x4E00 && cp <= 0x9FFF) ||
    (cp >= 0x3400 && cp <= 0x4DBF) ||
    (cp >= 0x20000 && cp <= 0x2A6DF) ||
    (cp >= 0x2A700 && cp <= 0x2B73F) ||
    (cp >= 0xF900 && cp <= 0xFAFF);

/// 只保留汉字（用于划词后过滤掉标点、拼音等）。
String hanOnly(String text) =>
    String.fromCharCodes(text.runes.where(isHanRune));

/// 去掉声调、空格与标点，ü 统一写作 v，便于拼音检索。
String normalizePinyinInput(String input) {
  const Map<String, String> toneMap = <String, String>{
    'ā': 'a', 'á': 'a', 'ǎ': 'a', 'à': 'a',
    'ē': 'e', 'é': 'e', 'ě': 'e', 'è': 'e',
    'ī': 'i', 'í': 'i', 'ǐ': 'i', 'ì': 'i',
    'ō': 'o', 'ó': 'o', 'ǒ': 'o', 'ò': 'o',
    'ū': 'u', 'ú': 'u', 'ǔ': 'u', 'ù': 'u',
    'ǖ': 'v', 'ǘ': 'v', 'ǚ': 'v', 'ǜ': 'v', 'ü': 'v',
  };
  final StringBuffer out = StringBuffer();
  for (final String ch in input.toLowerCase().split('')) {
    final String mapped = toneMap[ch] ?? ch;
    final int code = mapped.codeUnitAt(0);
    if ((code >= 97 && code <= 122) || (code >= 48 && code <= 57)) {
      out.writeCharCode(code);
    }
  }
  return out.toString();
}

class BookPinyin {
  const BookPinyin({
    required this.display,
    required this.full,
    required this.initials,
    required this.authorFull,
    required this.authorInitials,
  });

  final String display;
  final String full;
  final String initials;
  final String authorFull;
  final String authorInitials;
}

/// 拼音数据：
/// - 书名/作者拼音（小，启动时加载）
/// - 篇名注音与检索键（按需加载）
/// - 汉字全部读音、默认读音、同音字分组（按需加载）
class PinyinData extends ChangeNotifier {
  PinyinData._();

  static final PinyinData instance = PinyinData._();

  final Map<int, BookPinyin> _books = <int, BookPinyin>{};

  Map<int, List<String>> _sectionDisplay = <int, List<String>>{};
  Map<int, List<String>> _sectionFull = <int, List<String>>{};
  Map<int, List<String>> _sectionInitials = <int, List<String>>{};

  Map<String, String> _defaultReading = <String, String>{};
  Map<String, List<String>> _readings = <String, List<String>>{};
  Map<String, List<String>> _homophones = <String, List<String>>{};

  Future<void>? _booksFuture;
  Future<void>? _sectionsFuture;
  Future<void>? _charsFuture;

  bool get sectionsReady => _sectionDisplay.isNotEmpty;
  bool get charsReady => _readings.isNotEmpty;

  Future<void> ensureBooks() => _booksFuture ??= _loadBooks();

  Future<void> _loadBooks() async {
    try {
      final String raw =
          await rootBundle.loadString('assets/data/book_pinyin.json');
      final Map<String, dynamic> data = json.decode(raw) as Map<String, dynamic>;
      data.forEach((String key, dynamic value) {
        final Map<String, dynamic> v = value as Map<String, dynamic>;
        _books[int.parse(key)] = BookPinyin(
          display: (v['p'] as String?) ?? '',
          full: (v['f'] as String?) ?? '',
          initials: (v['i'] as String?) ?? '',
          authorFull: (v['af'] as String?) ?? '',
          authorInitials: (v['ai'] as String?) ?? '',
        );
      });
    } catch (_) {
      // 拼音数据缺失不影响阅读与中文检索。
    }
  }

  BookPinyin? ofBook(int id) => _books[id];

  Future<void> ensureSections() => _sectionsFuture ??= _loadSections();

  Future<void> _loadSections() async {
    try {
      final ByteData data =
          await rootBundle.load('assets/data/section_pinyin.json.gz');
      final Uint8List bytes =
          data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
      final String raw =
          utf8.decode(const GZipDecoder().decodeBytes(bytes));
      final Map<String, dynamic> decoded =
          json.decode(raw) as Map<String, dynamic>;

      final Map<int, List<String>> display = <int, List<String>>{};
      final Map<int, List<String>> full = <int, List<String>>{};
      final Map<int, List<String>> initials = <int, List<String>>{};

      decoded.forEach((String key, dynamic value) {
        final int bookId = int.parse(key);
        final List<String> list = (value as List<dynamic>).cast<String>();
        display[bookId] = list;
        final List<String> f = <String>[];
        final List<String> i = <String>[];
        for (final String text in list) {
          final StringBuffer all = StringBuffer();
          final StringBuffer ini = StringBuffer();
          for (final String syllable in text.split(' ')) {
            final String n = normalizePinyinInput(syllable);
            if (n.isEmpty) continue;
            all.write(n);
            ini.write(n[0]);
          }
          f.add(all.toString());
          i.add(ini.toString());
        }
        full[bookId] = f;
        initials[bookId] = i;
      });

      _sectionDisplay = display;
      _sectionFull = full;
      _sectionInitials = initials;
      notifyListeners();
    } catch (_) {
      // 忽略：篇名注音不可用时仍可正常阅读。
    }
  }

  String? sectionDisplay(int bookId, int sectionIndex) {
    final List<String>? list = _sectionDisplay[bookId];
    if (list == null || sectionIndex < 0 || sectionIndex >= list.length) {
      return null;
    }
    final String value = list[sectionIndex];
    return value.isEmpty ? null : value;
  }

  /// 按全拼或首字母检索卷篇，返回 (bookId, sectionIndex)。
  List<({int bookId, int sectionIndex})> searchSections(
    String query, {
    int limit = 100,
  }) {
    final String q = normalizePinyinInput(query);
    if (q.isEmpty || !sectionsReady) return const [];
    final List<({int bookId, int sectionIndex})> result =
        <({int bookId, int sectionIndex})>[];
    for (final MapEntry<int, List<String>> entry in _sectionFull.entries) {
      final List<String> full = entry.value;
      final List<String> ini = _sectionInitials[entry.key] ?? const <String>[];
      for (int i = 0; i < full.length; i++) {
        final bool hit = full[i].contains(q) ||
            (i < ini.length && ini[i].contains(q));
        if (hit) {
          result.add((bookId: entry.key, sectionIndex: i));
          if (result.length >= limit) return result;
        }
      }
    }
    return result;
  }

  Future<void> ensureChars() => _charsFuture ??= _loadChars();

  Future<void> _loadChars() async {
    try {
      final ByteData data =
          await rootBundle.load('assets/data/char_pinyin.json.gz');
      final Uint8List bytes =
          data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
      final String raw =
          utf8.decode(const GZipDecoder().decodeBytes(bytes));
      final Map<String, dynamic> decoded =
          json.decode(raw) as Map<String, dynamic>;
      _defaultReading =
          (decoded['d'] as Map<String, dynamic>?)?.cast<String, String>() ??
              <String, String>{};
      final Map<String, dynamic> r =
          decoded['r'] as Map<String, dynamic>? ?? <String, dynamic>{};
      _readings = r.map((String k, dynamic v) =>
          MapEntry<String, List<String>>(k, (v as List<dynamic>).cast<String>()));
      // 数据包万一缺少默认读音表，用每个字的首个读音兜底，保证注音不空槽。
      if (_defaultReading.isEmpty) {
        _readings.forEach((String ch, List<String> list) {
          if (list.isNotEmpty) _defaultReading[ch] = list.first;
        });
      }
      final Map<String, dynamic> h =
          decoded['h'] as Map<String, dynamic>? ?? <String, dynamic>{};
      _homophones = h.map((String k, dynamic v) =>
          MapEntry<String, List<String>>(k, (v as List<dynamic>).cast<String>()));
      notifyListeners();
    } catch (_) {
      // 查字功能不可用不影响主流程。
    }
  }

  /// 正文逐字注音使用的默认读音。
  String? defaultReading(String char) => _defaultReading[char];

  /// 该字的全部读音（含声调）。
  List<String> readingsOf(String char) =>
      _readings[char] ?? const <String>[];

  /// 同一读音下的其他字（含本字），按古籍字频排序。
  List<String> homophonesOf(String reading) =>
      _homophones[reading] ?? const <String>[];
}
