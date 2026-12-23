import 'dart:io';

import 'package:flutter/gestures.dart' show TapGestureRecognizer;
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/library.dart';
import '../data/notes_store.dart';
import '../models/book.dart';
import '../theme.dart';
import 'book_study_page.dart';
import 'ink_note_page.dart';
import 'note_editor_page.dart';
import 'reader_page.dart';
import 'widgets/book_tile.dart';
import 'widgets/export_sheet.dart';

/// 笔记系统列表：
/// - 全部笔记：按书分组；
/// - 传入 [bookId]：本书全部笔记（按章节分组）。
class NotesPage extends StatefulWidget {
  const NotesPage({super.key, this.bookId, this.bookTitle});

  final int? bookId;
  final String? bookTitle;

  @override
  State<NotesPage> createState() => _NotesPageState();
}

class _NotesPageState extends State<NotesPage> {
  final TextEditingController _searchCtrl = TextEditingController();
  String _query = '';
  String _filter = 'all';

  bool get _scoped => widget.bookId != null;

  List<Note> _allNotes() => _scoped
      ? NotesStore.instance.notesForBook(widget.bookId!)
      : NotesStore.instance.allNotes;

  List<Note> _filtered(List<Note> source) {
    final String q = _query.trim().toLowerCase();
    return source.where((Note n) {
      if (_filter == 'text' && n.isInk) return false;
      if (_filter == 'ink' && !n.isInk) return false;
      if (_filter == 'media' &&
          n.images.isEmpty &&
          n.links.isEmpty &&
          n.refs.isEmpty) {
        return false;
      }
      if (q.isEmpty) return true;
      final String hay = '${n.title} ${n.text} ${n.quote} ${n.sectionTitle} '
              '${n.bookTitle} ${n.links.map((NoteLink l) => l.title).join(' ')}'
          .toLowerCase();
      return hay.contains(q);
    }).toList();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  void _newNote() async {
    if (_scoped) {
      await Navigator.of(context).push(
        MaterialPageRoute<bool>(
          builder: (_) => NoteEditorPage(
            bookId: widget.bookId!,
            bookTitle: widget.bookTitle ?? '',
            sectionIndex: -1,
            sectionTitle: '全书笔记',
          ),
        ),
      );
      return;
    }
    final Book? picked = await _pickBook();
    if (picked == null || !mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<bool>(
        builder: (_) => NoteEditorPage(
          bookId: picked.id,
          bookTitle: picked.title,
          sectionIndex: -1,
          sectionTitle: '全书笔记',
        ),
      ),
    );
  }

  Future<Book?> _pickBook() async {
    final List<Book> books = Library.instance.books;
    if (books.isEmpty) return null;
    return showModalBottomSheet<Book>(
      context: context,
      backgroundColor: kPaper,
      builder: (BuildContext ctx) => SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 14, 20, 6),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  '选择所属书籍',
                  style: TextStyle(
                    fontFamily: kSerifFamily,
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: kInk,
                  ),
                ),
              ),
            ),
            Flexible(
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: books.length,
                itemBuilder: (BuildContext ctx2, int i) => ListTile(
                  dense: true,
                  title: Text(
                    books[i].title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  onTap: () => Navigator.of(ctx).pop(books[i]),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _open(BuildContext ctx, Note note) {
    Navigator.of(ctx).push(
      MaterialPageRoute<void>(builder: (_) => NoteDetailPage(note: note)),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(
          _scoped ? '《${widget.bookTitle ?? '本书'}》笔记' : '我的笔记',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: <Widget>[
          if (_scoped)
            IconButton(
              tooltip: '整书整理',
              icon: const Icon(Icons.auto_awesome_motion_outlined, size: 20),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => BookStudyPage(
                    bookId: widget.bookId!,
                    bookTitle: widget.bookTitle ?? '本书',
                  ),
                ),
              ),
            ),
          ListenableBuilder(
            listenable: NotesStore.instance,
            builder: (BuildContext ctx, Widget? _) {
              final List<Note> notes = _allNotes();
              return IconButton(
                tooltip: '导出',
                icon: const Icon(Icons.ios_share_outlined, size: 20),
                onPressed: notes.isEmpty
                    ? null
                    : () => showExportSheet(
                          ctx,
                          notes: notes,
                          annotations: _scoped
                              ? NotesStore.instance
                                  .marksForBook(widget.bookId!)
                              : const <TextMark>[],
                          bookTitle: _scoped ? widget.bookTitle : null,
                          baseName: _scoped
                              ? '笔记_${widget.bookTitle ?? '本书'}'
                              : '岐黄古籍笔记',
                          allowScope: _scoped,
                        ),
              );
            },
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: kJade,
        foregroundColor: kPaper,
        icon: const Icon(Icons.edit_outlined, size: 18),
        label: const Text('写笔记'),
        onPressed: _newNote,
      ),
      body: ListenableBuilder(
        listenable: NotesStore.instance,
        builder: (BuildContext ctx, Widget? _) {
          final List<Note> all = _allNotes();
          final List<Note> notes = _filtered(all);
          final List<TextMark> annotations = _scoped
              ? NotesStore.instance.marksForBook(widget.bookId!)
              : const <TextMark>[];
          return Column(
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                child: TextField(
                  controller: _searchCtrl,
                  onChanged: (String v) => setState(() => _query = v),
                  decoration: InputDecoration(
                    isDense: true,
                    hintText: '搜索笔记、标题、原文…',
                    prefixIcon: const Icon(Icons.search, size: 19),
                    suffixIcon: _query.isEmpty
                        ? null
                        : IconButton(
                            icon: const Icon(Icons.clear, size: 17),
                            onPressed: () {
                              _searchCtrl.clear();
                              setState(() => _query = '');
                            },
                          ),
                    filled: true,
                    fillColor: kPaperDeep.withValues(alpha: 0.45),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: BorderSide.none,
                    ),
                  ),
                  style: const TextStyle(fontSize: 14),
                ),
              ),
              SizedBox(
                height: 42,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  children: <Widget>[
                    _chip('all', '全部 ${all.length}'),
                    _chip('text', '文字'),
                    _chip('ink', '手写'),
                    _chip('media', '图片/链接'),
                    if (_scoped)
                      Padding(
                        padding: const EdgeInsets.only(left: 4),
                        child: ActionChip(
                          avatar: const Icon(
                            Icons.border_color_outlined,
                            size: 15,
                            color: kCinnabar,
                          ),
                          label: Text('批注 ${annotations.length}'),
                          backgroundColor: kCinnabar.withValues(alpha: 0.08),
                          side: BorderSide(
                            color: kCinnabar.withValues(alpha: 0.25),
                          ),
                          onPressed: () => Navigator.of(ctx).push(
                            MaterialPageRoute<void>(
                              builder: (_) => BookStudyPage(
                                bookId: widget.bookId!,
                                bookTitle: widget.bookTitle ?? '本书',
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 4),
              Expanded(
                child: notes.isEmpty
                    ? EmptyHint(
                        text: _query.isNotEmpty || _filter != 'all'
                            ? '没有符合条件的笔记'
                            : _scoped
                                ? '这本书还没有笔记\n阅读时长按选中文字，松手后点「笔记」'
                                : '还没有笔记\n点右下角「写笔记」，或在阅读时长按选中文字',
                        icon: Icons.edit_note_outlined,
                      )
                    : _scoped
                        ? _buildScopedList(ctx, notes)
                        : _buildGlobalList(ctx, notes),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _chip(String value, String label) {
    final bool selected = _filter == value;
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: ChoiceChip(
        label: Text(label),
        selected: selected,
        showCheckmark: false,
        labelStyle: TextStyle(
          fontSize: 12,
          color: selected ? kPaper : kInk,
        ),
        selectedColor: kJade,
        backgroundColor: kPaperDeep.withValues(alpha: 0.45),
        side: BorderSide.none,
        visualDensity: VisualDensity.compact,
        onSelected: (_) => setState(() => _filter = value),
      ),
    );
  }

  Widget _buildScopedList(BuildContext ctx, List<Note> notes) {
    final Map<int, List<Note>> bySection = <int, List<Note>>{};
    for (final Note n in notes) {
      bySection.putIfAbsent(n.sectionIndex, () => <Note>[]).add(n);
    }
    final List<int> keys = bySection.keys.toList()
      ..sort((int a, int b) {
        if (a < 0 && b < 0) return 0;
        if (a < 0) return 1;
        if (b < 0) return -1;
        return a.compareTo(b);
      });
    return ListView(
      padding: const EdgeInsets.only(bottom: 96),
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 2),
          child: Text(
            '共 ${notes.length} 条笔记 · 点击查看、编辑或跳回原文',
            style: const TextStyle(fontSize: 12, color: kInkSoft),
          ),
        ),
        for (final int key in keys) ...<Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 2),
            child: Row(
              children: <Widget>[
                Container(width: 3, height: 13, color: kJade),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    bySection[key]!.first.sectionTitle.isEmpty
                        ? (key < 0 ? '全书笔记' : '第 ${key + 1} 篇')
                        : bySection[key]!.first.sectionTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontFamily: kSerifFamily,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: kInk,
                    ),
                  ),
                ),
                Text(
                  '${bySection[key]!.length} 条',
                  style: const TextStyle(fontSize: 11, color: kInkSoft),
                ),
              ],
            ),
          ),
          for (final Note n in bySection[key]!)
            NoteTile(note: n, onOpen: () => _open(ctx, n)),
        ],
      ],
    );
  }

  Widget _buildGlobalList(BuildContext ctx, List<Note> notes) {
    final Map<int, List<Note>> byBook = <int, List<Note>>{};
    for (final Note n in notes) {
      byBook.putIfAbsent(n.bookId, () => <Note>[]).add(n);
    }
    return ListView(
      padding: const EdgeInsets.only(bottom: 96),
      children: <Widget>[
        for (final MapEntry<int, List<Note>> e in byBook.entries) ...<Widget>[
          _bookHeader(ctx, e.key, e.value.first.bookTitle, e.value.length),
          for (final Note n in e.value)
            NoteTile(note: n, onOpen: () => _open(ctx, n)),
          const Divider(indent: 16),
        ],
      ],
    );
  }

  Widget _bookHeader(BuildContext ctx, int id, String title, int count) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 14, 12, 6),
      child: Row(
        children: <Widget>[
          Container(width: 3, height: 14, color: kJade),
          const SizedBox(width: 8),
          Expanded(
            child: InkWell(
              onTap: () => Navigator.of(ctx).push(
                MaterialPageRoute<void>(
                  builder: (_) => NotesPage(bookId: id, bookTitle: title),
                ),
              ),
              child: Row(
                children: <Widget>[
                  Flexible(
                    child: Text(
                      title.isEmpty ? '未命名书籍' : title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontFamily: kSerifFamily,
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: kInk,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    '$count 条',
                    style: const TextStyle(fontSize: 11, color: kInkSoft),
                  ),
                  const Icon(Icons.chevron_right, size: 16, color: kInkSoft),
                ],
              ),
            ),
          ),
          IconButton(
            tooltip: '导出本书笔记与批注',
            icon: const Icon(Icons.ios_share_outlined, size: 17),
            color: kInkSoft,
            onPressed: () => showExportSheet(
              ctx,
              notes: NotesStore.instance.notesForBook(id),
              annotations: NotesStore.instance.marksForBook(id),
              bookTitle: title,
              baseName: '笔记_$title',
              allowScope: true,
            ),
          ),
        ],
      ),
    );
  }
}

class NoteTile extends StatelessWidget {
  const NoteTile({super.key, required this.note, required this.onOpen});

  final Note note;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final String time = _fmt(note.updatedAt);
    final bool hasTitle = note.title.trim().isNotEmpty;
    return InkWell(
      onTap: onOpen,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 10, 20, 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            if (note.isInk && note.strokes.isNotEmpty)
              SizedBox(
                width: 64,
                height: 64 * (note.inkH / note.inkW).clamp(0.6, 1.6),
                child: InkPreview(note: note),
              )
            else if (note.images.isNotEmpty)
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: Image.file(
                  File(note.images.first),
                  width: 64,
                  height: 64,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => Container(
                    width: 64,
                    height: 64,
                    color: kPaperDeep,
                    child: const Icon(
                      Icons.image_outlined,
                      size: 24,
                      color: kInkSoft,
                    ),
                  ),
                ),
              )
            else
              Container(
                width: 64,
                height: 64,
                decoration: BoxDecoration(
                  color: kPaperDeep,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Icon(
                  note.links.isNotEmpty
                      ? Icons.link
                      : Icons.edit_note_outlined,
                  size: 26,
                  color: kInkSoft,
                ),
              ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  if (note.quote.isNotEmpty)
                    Container(
                      margin: const EdgeInsets.only(bottom: 4),
                      padding: const EdgeInsets.only(left: 8),
                      decoration: BoxDecoration(
                        border: Border(
                          left: BorderSide(
                            color: kCinnabar.withValues(alpha: 0.5),
                            width: 2,
                          ),
                        ),
                      ),
                      child: Text(
                        '「${note.quote}」',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontFamily: kSerifFamily,
                          fontSize: 12,
                          height: 1.5,
                          color: kInkSoft,
                        ),
                      ),
                    ),
                  if (hasTitle)
                    Text(
                      note.title.trim(),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontFamily: kSerifFamily,
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        height: 1.45,
                        color: kInk,
                      ),
                    ),
                  if (hasTitle && !note.isInk && note.text.trim().isNotEmpty)
                    Text(
                      note.text.trim(),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontFamily: 'NoteHand',
                        fontSize: 14,
                        height: 1.5,
                        color: kInkSoft,
                      ),
                    )
                  else if (!hasTitle)
                    Text(
                      note.preview,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: note.isInk ? kSerifFamily : 'NoteHand',
                        fontSize: 15,
                        height: 1.5,
                        color: kInk,
                      ),
                    ),
                  const SizedBox(height: 5),
                  Row(
                    children: <Widget>[
                      if (note.images.isNotEmpty)
                        _tinyIcon(Icons.image_outlined, '${note.images.length}'),
                      if (note.links.isNotEmpty)
                        _tinyIcon(Icons.link, '${note.links.length}'),
                      if (note.refs.isNotEmpty)
                        _tinyIcon(Icons.format_quote, '${note.refs.length}'),
                      Expanded(
                        child: Text(
                          '${note.sectionTitle} · $time',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 11,
                            color: kInkSoft,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const Icon(Icons.chevron_right, size: 18, color: kInkSoft),
          ],
        ),
      ),
    );
  }

  Widget _tinyIcon(IconData icon, String text) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(icon, size: 12, color: kInkSoft),
          const SizedBox(width: 1),
          Text(text, style: const TextStyle(fontSize: 10, color: kInkSoft)),
        ],
      ),
    );
  }
}

/// 笔记详情：查看 / 编辑 / 导出（本地保存 + 分享）/ 删除。
class NoteDetailPage extends StatelessWidget {
  const NoteDetailPage({super.key, required this.note});

  final Note note;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: NotesStore.instance,
      builder: (BuildContext context, Widget? _) {
        final Book? book =
            note.sectionIndex >= 0 ? Library.instance.byId(note.bookId) : null;
        final String title = note.title.trim().isNotEmpty
            ? note.title.trim()
            : (note.isInk ? '手写笔记' : '文字笔记');
        return Scaffold(
          appBar: AppBar(
            title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
            actions: <Widget>[
              if (book != null)
                IconButton(
                  tooltip: '跳转到原文',
                  icon: const Icon(Icons.menu_book_outlined, size: 20),
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => ReaderPage(
                        book: book,
                        initialSection: note.sectionIndex,
                        initialQuote: note.quote.isEmpty ? null : note.quote,
                      ),
                    ),
                  ),
                ),
              IconButton(
                tooltip: '删除',
                icon: const Icon(Icons.delete_outline, size: 20),
                onPressed: () async {
                  final bool? ok = await showDialog<bool>(
                    context: context,
                    builder: (BuildContext ctx) => AlertDialog(
                      title: const Text('删除这条笔记？'),
                      actions: <Widget>[
                        TextButton(
                          onPressed: () => Navigator.of(ctx).pop(false),
                          child: const Text('取消'),
                        ),
                        FilledButton(
                          onPressed: () => Navigator.of(ctx).pop(true),
                          child: const Text('删除'),
                        ),
                      ],
                    ),
                  );
                  if (ok == true) {
                    await NotesStore.instance.remove(note.id);
                    if (context.mounted) Navigator.of(context).pop();
                  }
                },
              ),
            ],
          ),
          body: Column(
            children: <Widget>[
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 18, 20, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        '《${note.bookTitle}》 · ${note.sectionTitle}',
                        style: const TextStyle(fontSize: 13, color: kInkSoft),
                      ),
                      Container(
                        margin: const EdgeInsets.symmetric(vertical: 12),
                        width: 40,
                        height: 2,
                        color: kCinnabar,
                      ),
                      if (note.quote.trim().isNotEmpty)
                        Container(
                          width: double.infinity,
                          margin: const EdgeInsets.only(bottom: 14),
                          padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                          decoration: BoxDecoration(
                            color: kPaperDeep.withValues(alpha: 0.55),
                            borderRadius: BorderRadius.circular(6),
                            border: const Border(
                              left: BorderSide(color: kCinnabar, width: 3),
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              const Text(
                                '圈选原文',
                                style: TextStyle(
                                  fontSize: 10,
                                  letterSpacing: 1.5,
                                  color: kInkSoft,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                '「${note.quote.trim()}」',
                                style: const TextStyle(
                                  fontFamily: kSerifFamily,
                                  fontSize: 14,
                                  height: 1.7,
                                  color: kInkSoft,
                                ),
                              ),
                            ],
                          ),
                        ),
                      if (note.isInk && note.strokes.isNotEmpty)
                        AspectRatio(
                          aspectRatio: (note.inkW / note.inkH).clamp(0.5, 2.4),
                          child: InkPreview(note: note),
                        )
                      else if (note.text.trim().isNotEmpty)
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.fromLTRB(18, 16, 16, 16),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFBF6EA),
                            borderRadius: BorderRadius.circular(6),
                            border: const Border(
                              left: BorderSide(color: kCinnabar, width: 3),
                              top: BorderSide(color: kPaperDeep, width: 1),
                              right: BorderSide(color: kPaperDeep, width: 1),
                              bottom: BorderSide(color: kPaperDeep, width: 1),
                            ),
                          ),
                          child: _LinkifiedText(
                            note.text.trim(),
                            style: const TextStyle(
                              fontFamily: 'NoteHand',
                              fontSize: 24,
                              height: 1.85,
                              color: kInk,
                            ),
                          ),
                        ),
                      if (note.images.isNotEmpty) ...<Widget>[
                        const SizedBox(height: 16),
                        const Text(
                          '图片',
                          style: TextStyle(fontSize: 11, color: kInkSoft),
                        ),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: <Widget>[
                            for (final String p in note.images)
                              ClipRRect(
                                borderRadius: BorderRadius.circular(6),
                                child: Image.file(
                                  File(p),
                                  width: 130,
                                  height: 130,
                                  fit: BoxFit.cover,
                                  errorBuilder: (_, _, _) => Container(
                                    width: 130,
                                    height: 130,
                                    color: kPaperDeep,
                                    child: const Icon(
                                      Icons.broken_image_outlined,
                                      color: kInkSoft,
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ],
                      if (note.links.isNotEmpty) ...<Widget>[
                        const SizedBox(height: 16),
                        const Text(
                          '嵌入网址',
                          style: TextStyle(fontSize: 11, color: kInkSoft),
                        ),
                        for (final NoteLink link in note.links)
                          Container(
                            margin: const EdgeInsets.only(top: 6),
                            padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
                            decoration: BoxDecoration(
                              color: kPaperDeep.withValues(alpha: 0.45),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: InkWell(
                              onTap: () => _openUrl(context, link.url),
                              child: Row(
                                children: <Widget>[
                                  const Icon(
                                    Icons.link,
                                    size: 16,
                                    color: kJade,
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: <Widget>[
                                        Text(
                                          link.title,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w500,
                                            color: kInk,
                                          ),
                                        ),
                                        Text(
                                          link.url,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontSize: 11,
                                            color: kJade,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const Icon(
                                    Icons.open_in_new,
                                    size: 15,
                                    color: kInkSoft,
                                  ),
                                ],
                              ),
                            ),
                          ),
                      ],
                      if (note.refs.isNotEmpty) ...<Widget>[
                        const SizedBox(height: 16),
                        const Text(
                          '引用资料',
                          style: TextStyle(fontSize: 11, color: kInkSoft),
                        ),
                        for (final String ref in note.refs)
                          Container(
                            width: double.infinity,
                            margin: const EdgeInsets.only(top: 6),
                            padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
                            decoration: BoxDecoration(
                              color: kPaperDeep.withValues(alpha: 0.45),
                              borderRadius: BorderRadius.circular(6),
                              border: Border(
                                left: BorderSide(
                                  color: kCinnabar.withValues(alpha: 0.6),
                                  width: 2.5,
                                ),
                              ),
                            ),
                            child: Text(
                              ref,
                              style: const TextStyle(
                                fontFamily: kSerifFamily,
                                fontSize: 13,
                                height: 1.6,
                                color: kInkSoft,
                              ),
                            ),
                          ),
                      ],
                      const SizedBox(height: 18),
                      Text(
                        _fmt(note.updatedAt),
                        style: const TextStyle(fontSize: 11, color: kInkSoft),
                      ),
                    ],
                  ),
                ),
              ),
              SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
                  child: Row(
                    children: <Widget>[
                      Expanded(
                        child: FilledButton.icon(
                          style: FilledButton.styleFrom(
                            backgroundColor: kJade,
                            padding: const EdgeInsets.symmetric(vertical: 12),
                          ),
                          icon: const Icon(Icons.ios_share_outlined, size: 18),
                          label: const Text(
                            '导出这条笔记',
                            maxLines: 1,
                            softWrap: false,
                          ),
                          onPressed: () => showExportSheet(
                            context,
                            notes: <Note>[note],
                            baseName: '笔记_${note.bookTitle}',
                            allowPng: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                            vertical: 12,
                            horizontal: 14,
                          ),
                        ),
                        icon: const Icon(Icons.edit_outlined, size: 18),
                        label: const Text(
                          '编辑',
                          maxLines: 1,
                          softWrap: false,
                        ),
                        onPressed: () => _edit(context),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  void _edit(BuildContext context) {
    if (note.isInk) {
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => InkNotePage(
            note: note,
            bookId: note.bookId,
            bookTitle: note.bookTitle,
            sectionIndex: note.sectionIndex,
            sectionTitle: note.sectionTitle,
          ),
        ),
      );
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute<bool>(
        builder: (_) => NoteEditorPage(
          note: note,
          bookId: note.bookId,
          bookTitle: note.bookTitle,
          sectionIndex: note.sectionIndex,
          sectionTitle: note.sectionTitle,
        ),
      ),
    );
  }

  Future<void> _openUrl(BuildContext context, String url) async {
    final Uri? uri = Uri.tryParse(url);
    if (uri == null) return;
    final bool ok =
        await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!ok && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('无法打开链接：$url')),
      );
    }
  }
}

/// 正文中自动识别网址并支持点击打开。
class _LinkifiedText extends StatelessWidget {
  const _LinkifiedText(this.text, {required this.style});

  final String text;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    final RegExp urlRe = RegExp(r'https?://[^\s，。；、）)】]+');
    final List<InlineSpan> spans = <InlineSpan>[];
    int from = 0;
    for (final RegExpMatch m in urlRe.allMatches(text)) {
      if (m.start > from) {
        spans.add(TextSpan(text: text.substring(from, m.start)));
      }
      final String url = m.group(0)!;
      spans.add(TextSpan(
        text: url,
        style: style.copyWith(
          color: kJade,
          decoration: TextDecoration.underline,
          decorationColor: kJade,
          fontSize: (style.fontSize ?? 16) * 0.72,
        ),
        recognizer: TapGestureRecognizer()
          ..onTap = () async {
            final Uri? uri = Uri.tryParse(url);
            if (uri != null) {
              await launchUrl(uri, mode: LaunchMode.externalApplication);
            }
          },
      ));
      from = m.end;
    }
    if (from < text.length) {
      spans.add(TextSpan(text: text.substring(from)));
    }
    return SelectableText.rich(
      TextSpan(children: spans),
      style: style,
    );
  }
}

String _fmt(DateTime t) =>
    '${t.year}-${t.month.toString().padLeft(2, '0')}-${t.day.toString().padLeft(2, '0')} '
    '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
