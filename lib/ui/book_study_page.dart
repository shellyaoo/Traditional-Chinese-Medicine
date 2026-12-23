import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../data/note_export.dart';
import '../data/notes_store.dart';
import '../theme.dart';
import 'notes_page.dart';
import 'widgets/export_sheet.dart';

/// 整书整理：把批注和笔记按章节汇总，可导出合集 / 单独 / Markdown。
class BookStudyPage extends StatelessWidget {
  const BookStudyPage({
    super.key,
    required this.bookId,
    required this.bookTitle,
  });

  final int bookId;
  final String bookTitle;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(
          '整书整理 ·《$bookTitle》',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
      body: ListenableBuilder(
        listenable: NotesStore.instance,
        builder: (BuildContext ctx, Widget? _) {
          final List<TextMark> marks = NotesStore.instance.marksForBook(bookId);
          final List<Note> notes = NotesStore.instance.notesForBook(bookId);
          final int total = marks.length + notes.length;
          final Set<int> sections = <int>{
            ...marks.map((TextMark m) => m.sectionIndex),
            ...notes.map((Note n) => n.sectionIndex),
          };
          return ListView(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 40),
            children: <Widget>[
              Container(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                decoration: BoxDecoration(
                  color: kPaperDeep.withValues(alpha: 0.45),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      '《$bookTitle》',
                      style: const TextStyle(
                        fontFamily: kSerifFamily,
                        fontSize: 18,
                        fontWeight: FontWeight.w600,
                        color: kInk,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: <Widget>[
                        _stat('批注', marks.length, kCinnabar),
                        const SizedBox(width: 18),
                        _stat('笔记', notes.length, kJade),
                        const SizedBox(width: 18),
                        _stat('涉及篇目', sections.length, kInkSoft),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Text(
                      total == 0
                          ? '还没有批注和笔记，去正文里长按选中文字开始记录吧。'
                          : '已整理 $total 条记录（批注 ${marks.length} 条、笔记 ${notes.length} 条）。'
                              '可导出合集或单独导出，支持 PDF 与 Markdown。',
                      style: const TextStyle(
                        fontSize: 12.5,
                        height: 1.65,
                        color: kInkSoft,
                      ),
                    ),
                  ],
                ),
              ),
              if (total > 0) ...<Widget>[
                const SizedBox(height: 14),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: kJade,
                          padding: const EdgeInsets.symmetric(vertical: 11),
                        ),
                        icon: const Icon(Icons.ios_share_outlined, size: 18),
                        label: const Text(
                          '导出 / 分享',
                          maxLines: 1,
                          softWrap: false,
                        ),
                        onPressed: () => showExportSheet(
                          ctx,
                          notes: notes,
                          annotations: marks,
                          bookTitle: bookTitle,
                          baseName: '整理_$bookTitle',
                          allowScope: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                          vertical: 11,
                          horizontal: 12,
                        ),
                      ),
                      icon: const Icon(Icons.copy_all_outlined, size: 17),
                      label: const Text(
                        '复制整理稿',
                        maxLines: 1,
                        softWrap: false,
                      ),
                      onPressed: () async {
                        final ExportFile md = buildStudyMarkdown(
                          title: '《$bookTitle》批注与笔记整理',
                          annotations: marks,
                          notes: notes,
                        );
                        final String text =
                            utf8.decode(md.bytes, allowMalformed: true);
                        await Clipboard.setData(ClipboardData(text: text));
                        if (ctx.mounted) {
                          ScaffoldMessenger.of(ctx).showSnackBar(
                            const SnackBar(
                              content: Text('已复制 Markdown 整理稿到剪贴板'),
                            ),
                          );
                        }
                      },
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 18),
              _outline(ctx, marks, notes),
            ],
          );
        },
      ),
    );
  }

  Widget _stat(String label, int value, Color color) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          '$value',
          style: TextStyle(
            fontFamily: kSerifFamily,
            fontSize: 20,
            fontWeight: FontWeight.w700,
            color: color,
          ),
        ),
        Text(
          label,
          style: const TextStyle(fontSize: 11, color: kInkSoft),
        ),
      ],
    );
  }

  Widget _outline(
    BuildContext ctx,
    List<TextMark> marks,
    List<Note> notes,
  ) {
    final Map<int, List<Object>> bySection = <int, List<Object>>{};
    for (final TextMark m in marks) {
      bySection.putIfAbsent(m.sectionIndex, () => <Object>[]).add(m);
    }
    for (final Note n in notes) {
      bySection.putIfAbsent(n.sectionIndex, () => <Object>[]).add(n);
    }
    if (bySection.isEmpty) return const SizedBox.shrink();
    final List<int> keys = bySection.keys.toList()
      ..sort((int a, int b) {
        if (a < 0 && b < 0) return 0;
        if (a < 0) return 1;
        if (b < 0) return -1;
        return a.compareTo(b);
      });
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        const Row(
          children: <Widget>[
            Icon(Icons.auto_awesome_motion_outlined, size: 16, color: kJade),
            SizedBox(width: 6),
            Text(
              '整理提纲',
              style: TextStyle(
                fontFamily: kSerifFamily,
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: kInk,
              ),
            ),
          ],
        ),
        for (final int key in keys) ...<Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(0, 14, 0, 4),
            child: Row(
              children: <Widget>[
                Container(width: 3, height: 13, color: kCinnabar),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _sectionTitle(bySection[key]!, key),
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
          for (final Object item in bySection[key]!)
            if (item is TextMark)
              Padding(
                padding: const EdgeInsets.only(left: 11, bottom: 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      '【${item.kindLabel}】「${item.quote}」',
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: kSerifFamily,
                        fontSize: 13,
                        height: 1.55,
                        color: item.isRed ? const Color(0xFFD32F2F) : kInkSoft,
                      ),
                    ),
                    if (item.hasComment)
                      Padding(
                        padding: const EdgeInsets.only(top: 3),
                        child: Text(
                          item.comment.trim(),
                          style: const TextStyle(
                            fontFamily: 'NoteHand',
                            fontSize: 16,
                            height: 1.5,
                            color: kInk,
                          ),
                        ),
                      ),
                  ],
                ),
              )
            else if (item is Note)
              NoteTile(
                note: item,
                onOpen: () => Navigator.of(ctx).push(
                  MaterialPageRoute<void>(
                    builder: (_) => NoteDetailPage(note: item),
                  ),
                ),
              ),
        ],
      ],
    );
  }

  String _sectionTitle(List<Object> items, int key) {
    final String title = items.first is TextMark
        ? (items.first as TextMark).sectionTitle
        : (items.first as Note).sectionTitle;
    if (title.isNotEmpty) return title;
    return key < 0 ? '全书笔记' : '第 ${key + 1} 篇';
  }
}
