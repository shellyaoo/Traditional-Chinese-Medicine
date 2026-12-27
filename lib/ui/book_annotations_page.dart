import 'package:material_ui/material_ui.dart';

import '../data/library.dart';
import '../data/notes_store.dart';
import '../data/share_card.dart';
import '../models/book.dart';
import '../theme.dart';
import 'book_study_page.dart';
import 'reader_page.dart';
import 'share_preview_page.dart';
import 'widgets/book_tile.dart';
import 'widgets/export_sheet.dart';
import 'widgets/input_assist_bar.dart';
import 'widgets/sheet_frame.dart';

/// 批注系统：汇总本书所有标红 / 划线 / 高亮 / 文字批注。
class BookAnnotationsPage extends StatefulWidget {
  const BookAnnotationsPage({
    super.key,
    required this.bookId,
    required this.bookTitle,
  });

  final int bookId;
  final String bookTitle;

  @override
  State<BookAnnotationsPage> createState() => _BookAnnotationsPageState();
}

class _BookAnnotationsPageState extends State<BookAnnotationsPage> {
  final TextEditingController _searchCtrl = TextEditingController();
  String _query = '';
  String _filter = 'all';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  List<TextMark> _filtered(List<TextMark> source) {
    final String q = _query.trim().toLowerCase();
    return source.where((TextMark m) {
      if (_filter == 'comment' && !m.hasComment) return false;
      if (_filter == 'red' && !m.isRed) return false;
      if (_filter == 'underline' && !m.isUnderline) return false;
      if (_filter == 'highlight' && !m.isHighlight) return false;
      if (q.isEmpty) return true;
      return '${m.quote} ${m.comment} ${m.sectionTitle}'.toLowerCase().contains(
        q,
      );
    }).toList();
  }

  Future<void> _editComment(TextMark mark) async {
    final TextEditingController ctrl = TextEditingController(
      text: mark.comment,
    );
    String kind = mark.kind;
    bool confirming = false;
    bool expanded = false;
    final bool? ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: kPaper,
      shape: kSheetShape,
      builder: (BuildContext ctx) => StatefulBuilder(
        builder: (BuildContext ctx2, StateSetter setSheet) {
          Future<void> handleClose() async {
            if (confirming) return;
            final bool dirty = ctrl.text != mark.comment || kind != mark.kind;
            if (!dirty) {
              Navigator.of(ctx2).pop(false);
              return;
            }
            confirming = true;
            final bool? discard = await showDialog<bool>(
              context: ctx2,
              builder: (BuildContext d) => AlertDialog(
                title: const Text('放弃未保存的修改？'),
                content: const Text('当前批注还没有保存，返回后本次修改会丢失。'),
                actions: <Widget>[
                  TextButton(
                    onPressed: () => Navigator.of(d).pop(false),
                    child: const Text('继续编辑'),
                  ),
                  FilledButton(
                    onPressed: () => Navigator.of(d).pop(true),
                    child: const Text('放弃并返回'),
                  ),
                ],
              ),
            );
            confirming = false;
            if (discard == true && ctx2.mounted) Navigator.of(ctx2).pop(false);
          }

          return PopScope<Object?>(
            canPop: false,
            onPopInvokedWithResult: (bool didPop, Object? result) {
              if (didPop) return;
              handleClose();
            },
            child: SheetFrame(
              expand: expanded,
              body: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      const Text(
                        '编辑批注',
                        style: TextStyle(
                          fontFamily: kSerifFamily,
                          fontSize: 17,
                          fontWeight: FontWeight.w600,
                          color: kInk,
                        ),
                      ),
                      const Spacer(),
                      IconButton(
                        tooltip: expanded ? '退出全屏' : '全屏',
                        icon: Icon(
                          expanded ? Icons.fullscreen_exit : Icons.fullscreen,
                          size: 20,
                        ),
                        color: kInkSoft,
                        onPressed: () => setSheet(() => expanded = !expanded),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close, size: 18),
                        color: kInkSoft,
                        onPressed: handleClose,
                      ),
                    ],
                  ),
                  Container(
                    width: double.infinity,
                    constraints: const BoxConstraints(maxHeight: 100),
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                    decoration: BoxDecoration(
                      color: kPaperDeep.withValues(alpha: 0.55),
                      border: const Border(
                        left: BorderSide(color: kCinnabar, width: 3),
                      ),
                    ),
                    child: SingleChildScrollView(
                      child: Text(
                        '「${mark.quote}」',
                        style: const TextStyle(
                          fontFamily: kSerifFamily,
                          fontSize: 13,
                          height: 1.65,
                          color: kInkSoft,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    '标注样式',
                    style: TextStyle(fontSize: 12, color: kInkSoft),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    children: <Widget>[
                      _styleChip('批注', TextMark.kindComment, kind, (String v) {
                        setSheet(() => kind = v);
                      }),
                      _styleChip('标红', TextMark.kindRed, kind, (String v) {
                        setSheet(() => kind = v);
                      }),
                      _styleChip('划线', TextMark.kindUnderline, kind, (
                        String v,
                      ) {
                        setSheet(() => kind = v);
                      }),
                      _styleChip('高亮', TextMark.kindHighlight, kind, (
                        String v,
                      ) {
                        setSheet(() => kind = v);
                      }),
                    ],
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: ctrl,
                    autofocus: true,
                    keyboardType: TextInputType.multiline,
                    minLines: 4,
                    maxLines: null,
                    style: const TextStyle(
                      fontFamily: 'NoteHand',
                      fontSize: 18,
                      height: 1.6,
                    ),
                    decoration: InputDecoration(
                      hintText: '写下你的想法批注…',
                      filled: true,
                      fillColor: const Color(0xFFFBF6EA),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(8),
                        borderSide: const BorderSide(color: kPaperDeep),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(8),
                        borderSide: const BorderSide(color: kPaperDeep),
                      ),
                    ),
                  ),
                  if (!expanded) ...<Widget>[
                    const SizedBox(height: 8),
                    InputAssistBar(controller: ctrl),
                  ],
                ],
              ),
              footer: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  if (expanded) ...<Widget>[
                    Align(
                      alignment: Alignment.centerRight,
                      child: InputAssistBar(controller: ctrl, floating: true),
                    ),
                    const SizedBox(height: 10),
                  ],
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: kJade,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                      icon: const Icon(Icons.save_outlined, size: 18),
                      label: const Text('保存修改'),
                      onPressed: () => Navigator.of(ctx2).pop(true),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
    if (ok == true) {
      await NotesStore.instance.putAnnotation(
        bookId: mark.bookId,
        bookTitle: widget.bookTitle,
        sectionIndex: mark.sectionIndex,
        sectionTitle: mark.sectionTitle,
        quote: mark.quote,
        kind: kind,
        comment: ctrl.text.trim(),
      );
    }
  }

  Widget _styleChip(
    String label,
    String value,
    String current,
    ValueChanged<String> onTap,
  ) {
    return ChoiceChip(
      label: Text(label),
      selected: current == value,
      showCheckmark: false,
      visualDensity: VisualDensity.compact,
      onSelected: (_) => onTap(value),
    );
  }

  Future<void> _confirmDelete(TextMark mark) async {
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: const Text('删除这条批注？'),
        content: Text(
          '「${mark.quote}」',
          maxLines: 3,
          overflow: TextOverflow.ellipsis,
        ),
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
    if (ok == true) await NotesStore.instance.removeMark(mark.id);
  }

  void _share(TextMark mark) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            SharePreviewPage(card: shareCardFromMark(mark), format: 'png'),
      ),
    );
  }

  void _jump(TextMark mark) {
    final Book? book = Library.instance.byId(widget.bookId);
    if (book == null) return;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ReaderPage(
          book: book,
          initialSection: mark.sectionIndex,
          initialQuote: mark.quote.isEmpty ? null : mark.quote,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(
          '《${widget.bookTitle}》批注',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: <Widget>[
          IconButton(
            tooltip: '整书整理',
            icon: const Icon(Icons.auto_awesome_motion_outlined, size: 20),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => BookStudyPage(
                  bookId: widget.bookId,
                  bookTitle: widget.bookTitle,
                ),
              ),
            ),
          ),
          ListenableBuilder(
            listenable: NotesStore.instance,
            builder: (BuildContext ctx, Widget? _) {
              final List<TextMark> marks = NotesStore.instance.marksForBook(
                widget.bookId,
              );
              return IconButton(
                tooltip: '导出批注',
                icon: const Icon(Icons.ios_share_outlined, size: 20),
                onPressed: marks.isEmpty
                    ? null
                    : () => showExportSheet(
                        ctx,
                        notes: const <Note>[],
                        annotations: marks,
                        bookTitle: widget.bookTitle,
                        baseName: '批注_${widget.bookTitle}',
                      ),
              );
            },
          ),
        ],
      ),
      body: ListenableBuilder(
        listenable: NotesStore.instance,
        builder: (BuildContext ctx, Widget? _) {
          final List<TextMark> all = NotesStore.instance.marksForBook(
            widget.bookId,
          );
          final List<TextMark> marks = _filtered(all);
          final int commentCount = all
              .where((TextMark m) => m.hasComment)
              .length;
          return Column(
            children: <Widget>[
              if (all.isNotEmpty) ...<Widget>[
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                  child: TextField(
                    controller: _searchCtrl,
                    onChanged: (String v) => setState(() => _query = v),
                    decoration: InputDecoration(
                      isDense: true,
                      hintText: '搜索原文或批注…',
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
                      _chip('comment', '想法 $commentCount'),
                      _chip('red', '标红'),
                      _chip('underline', '划线'),
                      _chip('highlight', '高亮'),
                    ],
                  ),
                ),
              ],
              Expanded(
                child: marks.isEmpty
                    ? EmptyHint(
                        text: all.isEmpty
                            ? '这本书还没有批注\n阅读时长按正文选中文字，松手后可批注、标红、划线、高亮'
                            : '没有符合条件的批注',
                        icon: Icons.border_color_outlined,
                      )
                    : _buildList(marks),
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
        labelStyle: TextStyle(fontSize: 12, color: selected ? kPaper : kInk),
        selectedColor: kCinnabar,
        backgroundColor: kPaperDeep.withValues(alpha: 0.45),
        side: BorderSide.none,
        visualDensity: VisualDensity.compact,
        onSelected: (_) => setState(() => _filter = value),
      ),
    );
  }

  Widget _buildList(List<TextMark> marks) {
    final Map<int, List<TextMark>> bySection = <int, List<TextMark>>{};
    for (final TextMark m in marks) {
      bySection.putIfAbsent(m.sectionIndex, () => <TextMark>[]).add(m);
    }
    final List<int> keys = bySection.keys.toList()..sort();
    return ListView(
      padding: const EdgeInsets.only(bottom: 30),
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 6, 20, 4),
          child: Text(
            '共 ${marks.length} 条批注 · 点击跳回原文，可编辑想法或删除',
            style: const TextStyle(fontSize: 12, color: kInkSoft),
          ),
        ),
        for (final int key in keys) ...<Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 2),
            child: Row(
              children: <Widget>[
                Container(width: 3, height: 13, color: kCinnabar),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    bySection[key]!.first.sectionTitle.isEmpty
                        ? '第 ${key + 1} 篇'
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
          for (final TextMark m in bySection[key]!)
            _AnnotationTile(
              mark: m,
              onJump: () => _jump(m),
              onEdit: () => _editComment(m),
              onShare: () => _share(m),
              onDelete: () => _confirmDelete(m),
            ),
        ],
      ],
    );
  }
}

class _AnnotationTile extends StatelessWidget {
  const _AnnotationTile({
    required this.mark,
    required this.onJump,
    required this.onEdit,
    required this.onShare,
    required this.onDelete,
  });

  final TextMark mark;
  final VoidCallback onJump;
  final VoidCallback onEdit;
  final VoidCallback onShare;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final Color accent = mark.isRed
        ? const Color(0xFFD32F2F)
        : (mark.isUnderline || mark.isHighlight ? kJade : kCinnabar);
    final Color? bg = mark.isHighlight
        ? const Color(0x33E6B422)
        : (mark.isComment ? kCinnabar.withValues(alpha: 0.10) : null);
    return InkWell(
      onTap: onJump,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 9, 8, 9),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Container(
              margin: const EdgeInsets.only(top: 2),
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
              decoration: BoxDecoration(
                color: accent.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(4),
              ),
              child: Text(
                mark.kindLabel,
                style: TextStyle(fontSize: 10, color: accent),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Container(
                    padding: mark.isComment
                        ? const EdgeInsets.only(left: 8)
                        : EdgeInsets.zero,
                    decoration: mark.isComment
                        ? BoxDecoration(
                            border: Border(
                              left: BorderSide(
                                color: kCinnabar.withValues(alpha: 0.55),
                                width: 2,
                              ),
                            ),
                          )
                        : null,
                    child: Text(
                      '「${mark.quote}」',
                      maxLines: 4,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: kSerifFamily,
                        fontSize: 14,
                        height: 1.65,
                        color: mark.isRed ? accent : kInk,
                        backgroundColor: bg,
                        decoration: mark.isUnderline
                            ? TextDecoration.underline
                            : null,
                        decorationColor: accent,
                      ),
                    ),
                  ),
                  if (mark.hasComment) ...<Widget>[
                    const SizedBox(height: 6),
                    Text(
                      mark.comment.trim(),
                      style: const TextStyle(
                        fontFamily: 'NoteHand',
                        fontSize: 17,
                        height: 1.55,
                        color: kInk,
                      ),
                    ),
                  ],
                  const SizedBox(height: 5),
                  Text(
                    '${mark.sectionTitle} · ${_fmtTime(mark.updatedAt)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 11, color: kInkSoft),
                  ),
                ],
              ),
            ),
            Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                IconButton(
                  tooltip: '编辑批注',
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.edit_outlined, size: 17),
                  color: kInkSoft,
                  onPressed: onEdit,
                ),
                IconButton(
                  tooltip: '分享这条批注',
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.ios_share_outlined, size: 17),
                  color: kInkSoft,
                  onPressed: onShare,
                ),
                IconButton(
                  tooltip: '删除',
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.delete_outline, size: 17),
                  color: kInkSoft,
                  onPressed: onDelete,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

String _fmtTime(DateTime t) =>
    '${t.year}-${t.month.toString().padLeft(2, '0')}-${t.day.toString().padLeft(2, '0')} '
    '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
