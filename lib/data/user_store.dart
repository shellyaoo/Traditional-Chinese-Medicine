import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

class ReadingRecord {
  ReadingRecord({
    required this.bookId,
    required this.section,
    required this.time,
  });

  final int bookId;
  final int section;
  final DateTime time;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'b': bookId,
        's': section,
        't': time.millisecondsSinceEpoch,
      };

  factory ReadingRecord.fromJson(Map<String, dynamic> json) => ReadingRecord(
        bookId: json['b'] as int,
        section: json['s'] as int,
        time: DateTime.fromMillisecondsSinceEpoch(json['t'] as int),
      );
}

/// 本地用户数据：收藏、最近阅读、阅读偏好。
class UserStore extends ChangeNotifier {
  UserStore._();

  static final UserStore instance = UserStore._();

  static const String _kFav = 'favorites';
  static const String _kRecent = 'recent';
  static const String _kFont = 'fontSize';
  static const String _kTheme = 'readerTheme';
  static const String _kPinyin = 'pinyinMode';

  SharedPreferences? _prefs;

  final Set<int> favorites = <int>{};
  final List<ReadingRecord> recent = <ReadingRecord>[];

  double fontSize = 18;
  int readerTheme = 0;
  bool pinyinMode = true;
  bool ready = false;

  Future<void> load() async {
    _prefs = await SharedPreferences.getInstance();
    final fav = _prefs!.getStringList(_kFav) ?? const <String>[];
    favorites.addAll(fav.map(int.parse));

    final raw = _prefs!.getString(_kRecent);
    if (raw != null && raw.isNotEmpty) {
      final list = json.decode(raw) as List<dynamic>;
      recent.addAll(list.map(
        (e) => ReadingRecord.fromJson(e as Map<String, dynamic>),
      ));
    }
    fontSize = _prefs!.getDouble(_kFont) ?? 18;
    readerTheme = _prefs!.getInt(_kTheme) ?? 0;
    pinyinMode = _prefs!.getBool(_kPinyin) ?? true;
    ready = true;
    notifyListeners();
  }

  bool isFavorite(int bookId) => favorites.contains(bookId);

  void toggleFavorite(int bookId) {
    if (!favorites.remove(bookId)) favorites.add(bookId);
    _prefs?.setStringList(_kFav, favorites.map((e) => e.toString()).toList());
    notifyListeners();
  }

  int sectionOf(int bookId) {
    for (final r in recent) {
      if (r.bookId == bookId) return r.section;
    }
    return 0;
  }

  void markRead(int bookId, int section) {
    recent.removeWhere((e) => e.bookId == bookId);
    recent.insert(
      0,
      ReadingRecord(bookId: bookId, section: section, time: DateTime.now()),
    );
    if (recent.length > 30) recent.removeRange(30, recent.length);
    _prefs?.setString(
      _kRecent,
      json.encode(recent.map((e) => e.toJson()).toList()),
    );
    notifyListeners();
  }

  void clearRecent() {
    recent.clear();
    _prefs?.remove(_kRecent);
    notifyListeners();
  }

  void setFontSize(double value) {
    fontSize = value;
    _prefs?.setDouble(_kFont, value);
    notifyListeners();
  }

  void setReaderTheme(int value) {
    readerTheme = value;
    _prefs?.setInt(_kTheme, value);
    notifyListeners();
  }

  void setPinyinMode(bool value) {
    pinyinMode = value;
    _prefs?.setBool(_kPinyin, value);
    notifyListeners();
  }
}
