import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sqlite3/sqlite3.dart';

import '../models/book.dart';
import 'library.dart';
import 'pinyin_data.dart';

/// 生成端与运行端约定：rowid = bookId * 100000 + 窗口序号
const int _kRowidBookFactor = 100000;

/// 一条正文命中：书 + 所在卷篇 + 摘要
class BodyHit {
  const BodyHit({
    required this.book,
    required this.section,
    required this.sectionIndex,
    required this.excerptBefore,
    required this.keyword,
    required this.excerptAfter,
  });

  final Book book;
  final BookSection section;
  final int sectionIndex;
  final String excerptBefore;
  final String keyword;
  final String excerptAfter;
}

/// 全文检索引擎：
/// SQLite FTS5（汉字 unigram+bigram）先召回「哪些书含该词」，
/// 再在原文中精确定位卷篇并生成摘要，点击结果直达正文。
class FullTextSearch {
  FullTextSearch._();

  static final FullTextSearch instance = FullTextSearch._();

  Database? _db;
  Future<void>? _initFuture;
  bool _ready = false;

  bool get isReady => _ready;

  Future<void> ensureReady() => _initFuture ??= _init();

  Future<void> _init() async {
    try {
      final Directory dir = await getApplicationSupportDirectory();
      final File dbFile = File('${dir.path}/search.db');
      const int expectedMin = 90 * 1024 * 1024;

      if (!await dbFile.exists() || await dbFile.length() < expectedMin) {
        final ByteData data =
            await rootBundle.load('assets/data/search.db.gz');
        final Uint8List bytes =
            data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
        final File tmp = File('${dir.path}/search.db.tmp');
        if (await tmp.exists()) await tmp.delete();
        final InputMemoryStream input = InputMemoryStream(bytes);
        final OutputFileStream output = OutputFileStream(tmp.path);
        const GZipDecoder().decodeStream(
          input,
          output,
          throwOnError: true,
        );
        await output.close();
        if (await dbFile.exists()) await dbFile.delete();
        await tmp.rename(dbFile.path);
      }

      _db = sqlite3.open(dbFile.path, mode: OpenMode.readOnly);
      _ready = true;
    } catch (e) {
      debugPrint('全文检索初始化失败: $e');
      _ready = false;
    }
  }

  /// 构造 FTS5 查询式：单字直接匹配，多字用相邻 bigram AND（detail=none 无位置表，
  /// 必须靠原文二次精确校验）。
  String? _matchExpr(String keyword) {
    final String han = hanOnly(keyword);
    if (han.isEmpty) return null;
    if (han.length == 1) return '"$han"';
    final StringBuffer buf = StringBuffer();
    for (int i = 0; i < han.length - 1; i++) {
      if (i > 0) buf.write(' AND ');
      buf.write('"${han.substring(i, i + 2)}"');
    }
    return buf.toString();
  }

  int _sectionAt(Book book, int offset) {
    final List<BookSection> sections = book.sections;
    int lo = 0;
    int hi = sections.length - 1;
    while (lo < hi) {
      final int mid = (lo + hi + 1) >> 1;
      if (sections[mid].start <= offset) {
        lo = mid;
      } else {
        hi = mid - 1;
      }
    }
    return lo;
  }

  /// 正文全文检索。
  Future<List<BodyHit>> search(String keyword, {int limit = 50}) async {
    final String kw = keyword.trim();
    if (kw.isEmpty) return const <BodyHit>[];
    final String? expr = _matchExpr(kw);
    if (expr == null) return const <BodyHit>[];

    await ensureReady();
    final Database? db = _db;
    if (db == null) return const <BodyHit>[];

    List<int> rowids;
    try {
      rowids = db
          .select(
            'SELECT rowid AS r FROM ft WHERE ft MATCH ? '
            'ORDER BY rank LIMIT 60',
            <Object>[expr],
          )
          .map((Row row) => row['r'] as int)
          .toList(growable: false);
    } catch (e) {
      debugPrint('FTS 查询失败: $e');
      return const <BodyHit>[];
    }

    final Set<int> idSet = <int>{}
      ..addAll(rowids.map((int r) => r ~/ _kRowidBookFactor));
    final List<int> bookIds = idSet.toList(growable: false);

    final List<BodyHit> hits = <BodyHit>[];
    final Set<String> seen = <String>{};

    for (final int id in bookIds) {
      if (hits.length >= limit) break;
      final Book? book = Library.instance.byId(id);
      if (book == null) continue;

      String text;
      try {
        text = await Library.instance.textOf(book);
      } catch (_) {
        continue;
      }

      int from = 0;
      int attempts = 0;
      while (hits.length < limit && attempts < 12) {
        final int at = text.indexOf(kw, from);
        if (at < 0) break;
        from = at + kw.length;
        attempts++;

        final int si = _sectionAt(book, at);
        final String key = '$id:$si';
        if (!seen.add(key)) continue;

        hits.add(BodyHit(
          book: book,
          section: book.sections[si],
          sectionIndex: si,
          excerptBefore: _clean(text, at - 30, at, reverse: true),
          keyword: kw,
          excerptAfter: _clean(text, at + kw.length, at + kw.length + 30),
        ));
      }
    }
    return hits;
  }

  String _clean(String text, int from, int to, {bool reverse = false}) {
    final int start = from < 0 ? 0 : from;
    final int end = to > text.length ? text.length : to;
    if (start >= end) return '';
    final String raw = text
        .substring(start, end)
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    return reverse ? raw : raw;
  }
}
