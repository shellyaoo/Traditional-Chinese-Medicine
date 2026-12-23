import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// 一条手写笔画：归一化坐标（0..1），任意分辨率重绘都清晰。
class NoteStroke {
  NoteStroke({required this.width, required this.color, required this.points});

  final double width;
  final int color; // 0xAARRGGBB
  final List<double> points; // [x0,y0,x1,y1,...]

  Map<String, Object> toJson() => <String, Object>{
        'w': width,
        'c': color,
        'p': points.map((double v) => (v * 10000).round() / 10000).toList(),
      };

  static NoteStroke fromJson(Map<String, dynamic> j) => NoteStroke(
        width: (j['w'] as num).toDouble(),
        color: (j['c'] as num).toInt(),
        points: (j['p'] as List<dynamic>)
            .map((dynamic v) => (v as num).toDouble())
            .toList(),
      );
}

/// 笔记中嵌入的网址链接。
class NoteLink {
  const NoteLink({required this.title, required this.url});

  final String title;
  final String url;

  Map<String, Object> toJson() => <String, Object>{'t': title, 'u': url};

  static NoteLink fromJson(Map<String, dynamic> j) => NoteLink(
        title: (j['t'] ?? '') as String,
        url: (j['u'] ?? '') as String,
      );
}

/// 一条笔记（笔记系统）：文字、手写、图片、链接、引用均可组合。
class Note {
  Note({
    required this.id,
    required this.bookId,
    required this.bookTitle,
    required this.sectionIndex,
    required this.sectionTitle,
    required this.isInk,
    this.kind = kindNote,
    this.title = '',
    this.text = '',
    this.quote = '',
    List<NoteStroke>? strokes,
    List<String>? images,
    List<NoteLink>? links,
    List<String>? refs,
    this.inkW = 1,
    this.inkH = 1,
    DateTime? createdAt,
    DateTime? updatedAt,
  })  : strokes = strokes ?? <NoteStroke>[],
        images = images ?? <String>[],
        links = links ?? <NoteLink>[],
        refs = refs ?? <String>[],
        createdAt = createdAt ?? DateTime.now(),
        updatedAt = updatedAt ?? DateTime.now();

  /// 笔记（手写 / 文字笔记）
  static const String kindNote = 'note';

  /// 旧版批注（会迁移到批注系统）
  static const String kindAnnotation = 'annotation';

  final String id;
  final int bookId;
  final String bookTitle;
  final int sectionIndex;
  final String sectionTitle;
  final bool isInk;

  /// 'note' 笔记 / 'annotation' 旧版批注
  String kind;

  /// 笔记标题（可选）
  String title;

  /// 笔记正文。
  String text;

  /// 圈选的原文（引用 / 出处）。
  String quote;

  final List<NoteStroke> strokes;

  /// 本地图片路径列表（存于应用目录 notes_media）。
  final List<String> images;

  /// 嵌入的网址。
  final List<NoteLink> links;

  /// 额外引用（文献、出处、摘录等）。
  final List<String> refs;

  double inkW;
  double inkH;
  DateTime createdAt;
  DateTime updatedAt;

  bool get isBookLevel => sectionIndex < 0;

  bool get isAnnotation => kind == kindAnnotation;

  bool get hasImages => images.isNotEmpty;

  Map<String, Object> toJson() => <String, Object>{
        'id': id,
        'b': bookId,
        'bt': bookTitle,
        's': sectionIndex,
        'st': sectionTitle,
        'ink': isInk,
        if (kind != kindNote) 'k': kind,
        if (title.isNotEmpty) 'ti': title,
        if (quote.isNotEmpty) 'q': quote,
        if (text.isNotEmpty) 't': text,
        if (strokes.isNotEmpty)
          'sk': strokes.map((NoteStroke e) => e.toJson()).toList(),
        if (images.isNotEmpty) 'im': images,
        if (links.isNotEmpty)
          'lk': links.map((NoteLink e) => e.toJson()).toList(),
        if (refs.isNotEmpty) 'rf': refs,
        if (isInk) 'iw': inkW,
        if (isInk) 'ih': inkH,
        'ca': createdAt.millisecondsSinceEpoch,
        'ua': updatedAt.millisecondsSinceEpoch,
      };

  static Note fromJson(Map<String, dynamic> j) => Note(
        id: j['id'] as String,
        bookId: (j['b'] as num).toInt(),
        bookTitle: (j['bt'] ?? '') as String,
        sectionIndex: (j['s'] ?? 0) as int,
        sectionTitle: (j['st'] ?? '') as String,
        isInk: (j['ink'] ?? false) as bool,
        kind: (j['k'] ?? kindNote) as String,
        title: (j['ti'] ?? '') as String,
        text: (j['t'] ?? '') as String,
        quote: (j['q'] ?? '') as String,
        strokes: ((j['sk'] as List<dynamic>?) ?? const <dynamic>[])
            .map((dynamic e) => NoteStroke.fromJson(e as Map<String, dynamic>))
            .toList(),
        images: ((j['im'] as List<dynamic>?) ?? const <dynamic>[])
            .map((dynamic e) => e.toString())
            .toList(),
        links: ((j['lk'] as List<dynamic>?) ?? const <dynamic>[])
            .map((dynamic e) => NoteLink.fromJson(e as Map<String, dynamic>))
            .toList(),
        refs: ((j['rf'] as List<dynamic>?) ?? const <dynamic>[])
            .map((dynamic e) => e.toString())
            .toList(),
        inkW: ((j['iw'] ?? 1) as num).toDouble(),
        inkH: ((j['ih'] ?? 1) as num).toDouble(),
        createdAt: DateTime.fromMillisecondsSinceEpoch((j['ca'] ?? 0) as int),
        updatedAt: DateTime.fromMillisecondsSinceEpoch((j['ua'] ?? 0) as int),
      );

  /// 摘要预览：标题优先，其次正文，手写显示笔画数
  String get preview {
    if (title.trim().isNotEmpty) return title.trim();
    if (isInk) return '✍ 手写笔记（${strokes.length} 笔）';
    final String t = text.trim();
    if (t.isNotEmpty) return t;
    if (images.isNotEmpty) return '🖼 图片笔记（${images.length} 张）';
    if (links.isNotEmpty) return '🔗 ${links.first.title}';
    return '（空笔记）';
  }
}

/// 批注（批注系统）：绑定书中选中的原文，可带标红/划线/高亮样式与想法。
class TextMark {
  TextMark({
    required this.id,
    required this.bookId,
    this.bookTitle = '',
    required this.sectionIndex,
    required this.sectionTitle,
    required this.quote,
    required this.kind,
    this.comment = '',
    DateTime? createdAt,
    DateTime? updatedAt,
  })  : createdAt = createdAt ?? DateTime.now(),
        updatedAt = updatedAt ?? createdAt ?? DateTime.now();

  static const String kindRed = 'red';
  static const String kindUnderline = 'underline';
  static const String kindHighlight = 'highlight';
  static const String kindComment = 'comment';

  final String id;
  final int bookId;
  String bookTitle;
  final int sectionIndex;
  String sectionTitle;
  final String quote;

  /// 'red' 标红 / 'underline' 划线 / 'highlight' 底色高亮 / 'comment' 想法批注
  String kind;

  /// 想法 / 批注正文（可空）。
  String comment;
  final DateTime createdAt;
  DateTime updatedAt;

  bool get isRed => kind == kindRed;
  bool get isUnderline => kind == kindUnderline;
  bool get isHighlight => kind == kindHighlight;
  bool get isComment => kind == kindComment;
  bool get hasComment => comment.trim().isNotEmpty;

  String get kindLabel {
    switch (kind) {
      case kindRed:
        return '标红';
      case kindUnderline:
        return '划线';
      case kindHighlight:
        return '高亮';
      default:
        return '批注';
    }
  }

  Map<String, Object> toJson() => <String, Object>{
        'id': id,
        'b': bookId,
        if (bookTitle.isNotEmpty) 'bt': bookTitle,
        's': sectionIndex,
        'st': sectionTitle,
        'q': quote,
        'k': kind,
        if (comment.isNotEmpty) 'c': comment,
        'ca': createdAt.millisecondsSinceEpoch,
        'ua': updatedAt.millisecondsSinceEpoch,
      };

  static TextMark fromJson(Map<String, dynamic> j) => TextMark(
        id: j['id'] as String,
        bookId: (j['b'] as num).toInt(),
        bookTitle: (j['bt'] ?? '') as String,
        sectionIndex: (j['s'] ?? 0) as int,
        sectionTitle: (j['st'] ?? '') as String,
        quote: (j['q'] ?? '') as String,
        kind: (j['k'] ?? kindRed) as String,
        comment: (j['c'] ?? '') as String,
        createdAt: DateTime.fromMillisecondsSinceEpoch((j['ca'] ?? 0) as int),
        updatedAt: DateTime.fromMillisecondsSinceEpoch(
          (j['ua'] ?? j['ca'] ?? 0) as int,
        ),
      );
}

/// 笔记 / 批注仓库：JSON 持久化到应用支持目录。
class NotesStore extends ChangeNotifier {
  NotesStore._();

  static final NotesStore instance = NotesStore._();

  final List<Note> _notes = <Note>[];
  final List<TextMark> _marks = <TextMark>[];
  bool _loaded = false;
  Future<void>? _loadFuture;
  File? _file;
  File? _marksFile;

  List<Note> get all {
    final List<Note> list = List<Note>.from(_notes)
      ..sort((Note a, Note b) => b.updatedAt.compareTo(a.updatedAt));
    return list;
  }

  List<TextMark> get allMarks {
    final List<TextMark> list = List<TextMark>.from(_marks)
      ..sort((TextMark a, TextMark b) => b.updatedAt.compareTo(a.updatedAt));
    return list;
  }

  Future<void> ensureLoaded() => _loadFuture ??= _load();

  Future<void> _load() async {
    bool migrated = false;
    try {
      final Directory dir = await getApplicationSupportDirectory();
      _file = File('${dir.path}/notes.json');
      if (await _file!.exists()) {
        final String raw = await _file!.readAsString();
        final List<dynamic> list = json.decode(raw) as List<dynamic>;
        _notes.addAll(list.map(
          (dynamic e) => Note.fromJson(e as Map<String, dynamic>),
        ));
      }
      _marksFile = File('${dir.path}/marks.json');
      if (await _marksFile!.exists()) {
        final String raw = await _marksFile!.readAsString();
        final List<dynamic> list = json.decode(raw) as List<dynamic>;
        _marks.addAll(list.map(
          (dynamic e) => TextMark.fromJson(e as Map<String, dynamic>),
        ));
      }
      // 迁移旧版「文字批注」笔记到批注系统
      final List<Note> legacy = _notes
          .where((Note n) => n.isAnnotation && n.quote.trim().isNotEmpty)
          .toList();
      for (final Note n in legacy) {
        final bool exists = _marks.any((TextMark m) =>
            m.bookId == n.bookId &&
            m.sectionIndex == n.sectionIndex &&
            m.quote.trim() == n.quote.trim());
        if (!exists) {
          _marks.add(TextMark(
            id: n.id,
            bookId: n.bookId,
            bookTitle: n.bookTitle,
            sectionIndex: n.sectionIndex,
            sectionTitle: n.sectionTitle,
            quote: n.quote.trim(),
            kind: TextMark.kindComment,
            comment: n.text.trim(),
            createdAt: n.createdAt,
            updatedAt: n.updatedAt,
          ));
        }
        _notes.remove(n);
        migrated = true;
      }
      if (migrated) {
        await _persist();
        await _persistMarks();
      }
    } catch (e) {
      debugPrint('笔记加载失败: $e');
    }
    _loaded = true;
  }

  Future<void> _persist() async {
    final File? f = _file;
    if (f == null) return;
    final String raw =
        json.encode(_notes.map((Note n) => n.toJson()).toList()).toString();
    await f.writeAsString(raw, flush: true);
  }

  Future<void> _persistMarks() async {
    final File? f = _marksFile;
    if (f == null) return;
    final String raw = json
        .encode(_marks.map((TextMark m) => m.toJson()).toList())
        .toString();
    await f.writeAsString(raw, flush: true);
  }

  /// 复制图片等媒体文件到应用目录，返回保存后的路径。
  Future<String> importMedia(String srcPath, String ext) async {
    final Directory dir = await getApplicationSupportDirectory();
    final Directory media = Directory('${dir.path}/notes_media');
    if (!await media.exists()) await media.create(recursive: true);
    final String safeExt = ext.replaceAll('.', '').toLowerCase();
    final String name =
        '${DateTime.now().microsecondsSinceEpoch}.${safeExt.isEmpty ? 'jpg' : safeExt}';
    final File dst = File('${media.path}/$name');
    await File(srcPath).copy(dst.path);
    return dst.path;
  }

  List<Note> forSection(int bookId, int sectionIndex) => all
      .where((Note n) => n.bookId == bookId && n.sectionIndex == sectionIndex)
      .toList();

  List<Note> forBook(int bookId) =>
      all.where((Note n) => n.bookId == bookId).toList();

  /// 笔记（不含旧版批注），用于「全书笔记」与「我的笔记」。
  List<Note> notesForBook(int bookId) =>
      all.where((Note n) => n.bookId == bookId && !n.isAnnotation).toList();

  List<Note> get allNotes => all.where((Note n) => !n.isAnnotation).toList();

  int countForBook(int bookId) =>
      _notes.where((Note n) => n.bookId == bookId).length;

  int noteCountForBook(int bookId) => _notes
      .where((Note n) => n.bookId == bookId && !n.isAnnotation)
      .length;

  int annotationCountForBook(int bookId) =>
      _marks.where((TextMark m) => m.bookId == bookId).length;

  List<TextMark> marksForSection(int bookId, int sectionIndex) => _marks
      .where((TextMark m) =>
          m.bookId == bookId && m.sectionIndex == sectionIndex)
      .toList(growable: false);

  List<TextMark> marksForBook(int bookId) => _marks
      .where((TextMark m) => m.bookId == bookId)
      .toList()
    ..sort((TextMark a, TextMark b) =>
        a.sectionIndex != b.sectionIndex
            ? a.sectionIndex.compareTo(b.sectionIndex)
            : a.createdAt.compareTo(b.createdAt));

  Note? byId(String id) {
    for (final Note n in _notes) {
      if (n.id == id) return n;
    }
    return null;
  }

  Future<Note> add(Note note) async {
    await ensureLoaded();
    _notes.add(note);
    await _persist();
    notifyListeners();
    return note;
  }

  Future<void> update(Note note) async {
    note.updatedAt = DateTime.now();
    await _persist();
    notifyListeners();
  }

  Future<void> remove(String id) async {
    _notes.removeWhere((Note n) => n.id == id);
    await _persist();
    notifyListeners();
  }

  /// 写入一条批注：同一章节同一句原文自动合并（样式/想法更新而不是重复）。
  Future<TextMark> putAnnotation({
    required int bookId,
    required String bookTitle,
    required int sectionIndex,
    required String sectionTitle,
    required String quote,
    required String kind,
    String? comment,
  }) async {
    await ensureLoaded();
    final String q = quote.trim();
    TextMark? existing;
    for (final TextMark m in _marks) {
      if (m.bookId == bookId &&
          m.sectionIndex == sectionIndex &&
          m.quote.trim() == q) {
        existing = m;
        break;
      }
    }
    if (existing != null) {
      if (kind != TextMark.kindComment) {
        existing.kind = kind;
      } else if (existing.kind.isEmpty) {
        existing.kind = TextMark.kindComment;
      }
      if (comment != null) existing.comment = comment.trim();
      if (existing.bookTitle.isEmpty) {
        existing.bookTitle = bookTitle;
      }
      if (sectionTitle.isNotEmpty) existing.sectionTitle = sectionTitle;
      existing.updatedAt = DateTime.now();
      await _persistMarks();
      notifyListeners();
      return existing;
    }
    final TextMark mark = TextMark(
      id: DateTime.now().microsecondsSinceEpoch.toString(),
      bookId: bookId,
      bookTitle: bookTitle,
      sectionIndex: sectionIndex,
      sectionTitle: sectionTitle,
      quote: q,
      kind: kind,
      comment: (comment ?? '').trim(),
    );
    _marks.add(mark);
    await _persistMarks();
    notifyListeners();
    return mark;
  }

  Future<void> updateAnnotation(TextMark mark) async {
    mark.updatedAt = DateTime.now();
    await _persistMarks();
    notifyListeners();
  }

  Future<void> removeMark(String id) async {
    _marks.removeWhere((TextMark m) => m.id == id);
    await _persistMarks();
    notifyListeners();
  }

  // 兼容旧调用
  Future<TextMark> addMark(TextMark mark) async {
    await ensureLoaded();
    _marks.add(mark);
    await _persistMarks();
    notifyListeners();
    return mark;
  }

  bool get ready => _loaded;
}
