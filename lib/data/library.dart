import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../models/book.dart';

/// 在后台 isolate 解析索引 JSON（约 10MB，主线程解析会卡启动）。
List<Object?> _parseIndexJson(String raw) {
  final Map<String, dynamic> data = json.decode(raw) as Map<String, dynamic>;
  final List<Book> books = <Book>[];
  for (final item in data['books'] as List<dynamic>) {
    books.add(Book.fromJson(item as Map<String, dynamic>));
  }
  final List<String> cats = (data['cats'] as List<dynamic>)
      .map((dynamic e) => e as String)
      .toList(growable: false);
  return <Object?>[cats, books];
}

/// 在后台 isolate 解压并解码正文（大部头有数 MB）。
String _decodeBook(Uint8List bytes) =>
    utf8.decode(const GZipDecoder().decodeBytes(bytes));

/// 本地古籍库：读取打包在 assets 中的索引与（gzip 压缩的）古籍正文。
class Library {
  Library._();

  static final Library instance = Library._();

  final List<Book> books = <Book>[];
  final List<String> categories = <String>[];
  final Map<int, Book> _byId = <int, Book>{};

  bool _loaded = false;
  bool get isLoaded => _loaded;

  /// 正文缓存（原文体积较大，只保留最近阅读的少量古籍）
  final Map<int, String> _textCache = <int, String>{};
  final List<int> _cacheOrder = <int>[];
  static const int _cacheLimit = 3;

  Future<void> load() async {
    if (_loaded) return;
    final raw = await rootBundle.loadString('assets/data/index.json');
    final List<Object?> parsed =
        await compute(_parseIndexJson, raw);
    categories.addAll(parsed[0]! as List<String>);
    final List<Book> parsedBooks = parsed[1]! as List<Book>;
    books.addAll(parsedBooks);
    for (final Book book in books) {
      _byId[book.id] = book;
    }
    _loaded = true;
  }

  Book? byId(int id) => _byId[id];

  int countIn(String category) {
    if (category == '全部') return books.length;
    return books.where((b) => b.category == category).length;
  }

  /// 按分类 + 关键词筛选书名/作者
  List<Book> query({String category = '全部', String keyword = ''}) {
    final kw = keyword.trim();
    return books.where((b) {
      if (category != '全部' && b.category != category) return false;
      if (kw.isEmpty) return true;
      return b.title.contains(kw) ||
          b.author.contains(kw) ||
          b.category.contains(kw);
    }).toList(growable: false);
  }

  /// 在所有古籍的卷篇名中检索
  List<({Book book, BookSection section})> searchSections(
    String keyword, {
    int limit = 200,
  }) {
    final kw = keyword.trim();
    if (kw.isEmpty) return const [];
    final result = <({Book book, BookSection section})>[];
    for (final book in books) {
      for (final section in book.sections) {
        if (section.title.contains(kw)) {
          result.add((book: book, section: section));
          if (result.length >= limit) return result;
        }
      }
    }
    return result;
  }

  Future<String> textOf(Book book) async {
    final String? cached = _textCache[book.id];
    if (cached != null) return cached;

    final ByteData data = await rootBundle.load(book.assetKey);
    final Uint8List bytes =
        data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
    final String text = await compute(_decodeBook, bytes);

    _textCache[book.id] = text;
    _cacheOrder.remove(book.id);
    _cacheOrder.add(book.id);
    while (_cacheOrder.length > _cacheLimit) {
      _textCache.remove(_cacheOrder.removeAt(0));
    }
    return text;
  }

  /// 取某一卷的正文段落
  List<String> paragraphsOf(String fullText, BookSection section) {
    final end = section.end > fullText.length ? fullText.length : section.end;
    final start = section.start > end ? end : section.start;
    return fullText
        .substring(start, end)
        .split('\n')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList(growable: false);
  }
}
