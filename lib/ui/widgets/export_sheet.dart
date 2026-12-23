import 'package:material_ui/material_ui.dart';

import '../../data/note_export.dart';
import '../../data/notes_store.dart';
import '../../theme.dart';
import '../share_preview_page.dart';

/// 导出面板：支持批注 / 笔记 / 合集一起或单独导出，格式支持 PDF、Markdown、PNG。
Future<void> showExportSheet(
  BuildContext context, {
  required List<Note> notes,
  List<TextMark> annotations = const <TextMark>[],
  String? bookTitle,
  required String baseName,
  bool allowPng = false,
  bool allowScope = false,
}) async {
  if (notes.isEmpty && annotations.isEmpty) return;
  final bool hasNotes = notes.isNotEmpty;
  final bool hasAnn = annotations.isNotEmpty;
  final bool canScope = allowScope && hasNotes && hasAnn;

  String scope = hasNotes ? 'notes' : 'annotations';
  String format = 'pdf';

  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: kPaper,
    builder: (BuildContext ctx) {
      return StatefulBuilder(
        builder: (BuildContext ctx2, StateSetter setSheet) {
          final bool single = notes.length == 1;
          final bool canPng = allowPng && single && scope == 'notes';
          if (format == 'png' && !canPng) format = 'pdf';
          // 单条笔记（PNG/PDF）先进入预览页调整布局，再从预览页保存或分享，
          // 避免面板和预览页各出现一次“保存到本地”造成歧义。
          final bool previewFlow = single && scope == 'notes' && format != 'md';
          return SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Text(
                          single && !canScope ? '导出笔记' : '导出整理',
                          style: const TextStyle(
                            fontFamily: kSerifFamily,
                            fontSize: 17,
                            fontWeight: FontWeight.w600,
                            color: kInk,
                          ),
                        ),
                        const Spacer(),
                        IconButton(
                          icon: const Icon(Icons.close, size: 18),
                          color: kInkSoft,
                          onPressed: () => Navigator.of(ctx2).pop(),
                        ),
                      ],
                    ),
                    Text(
                      bookTitle != null
                          ? '《$bookTitle》 · 批注 ${annotations.length} 条 · 笔记 ${notes.length} 条'
                          : '共 ${notes.length} 条笔记',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 12, color: kInkSoft),
                    ),
                    if (canScope) ...<Widget>[
                      const SizedBox(height: 14),
                      const Text(
                        '导出内容',
                        style: TextStyle(fontSize: 12, color: kInkSoft),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: <Widget>[
                          ChoiceChip(
                            label: const Text('仅笔记'),
                            selected: scope == 'notes',
                            showCheckmark: false,
                            onSelected: (_) => setSheet(() => scope = 'notes'),
                          ),
                          ChoiceChip(
                            label: const Text('仅批注'),
                            selected: scope == 'annotations',
                            showCheckmark: false,
                            onSelected: (_) =>
                                setSheet(() => scope = 'annotations'),
                          ),
                          ChoiceChip(
                            label: const Text('批注 + 笔记合集'),
                            selected: scope == 'combined',
                            showCheckmark: false,
                            onSelected: (_) =>
                                setSheet(() => scope = 'combined'),
                          ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 14),
                    const Text(
                      '导出格式',
                      style: TextStyle(fontSize: 12, color: kInkSoft),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: <Widget>[
                        ChoiceChip(
                          label: const Text('PDF（矢量，放大清晰）'),
                          selected: format == 'pdf',
                          showCheckmark: false,
                          onSelected: (_) => setSheet(() => format = 'pdf'),
                        ),
                        ChoiceChip(
                          label: const Text('Markdown 文本'),
                          selected: format == 'md',
                          showCheckmark: false,
                          onSelected: (_) => setSheet(() => format = 'md'),
                        ),
                        if (canPng)
                          ChoiceChip(
                            label: const Text('图片 PNG（3 倍高清）'),
                            selected: format == 'png',
                            showCheckmark: false,
                            onSelected: (_) =>
                                setSheet(() => format = 'png'),
                          ),
                      ],
                    ),
                    if (previewFlow)
                      const Padding(
                        padding: EdgeInsets.only(top: 6),
                        child: Text(
                          '下一步进入预览页，可调整原文/内容区域高度与字号；确认后再保存到本地或分享。',
                          style: TextStyle(fontSize: 11, color: kInkSoft),
                        ),
                      ),
                    const SizedBox(height: 18),
                    if (previewFlow)
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton.icon(
                          style: FilledButton.styleFrom(
                            backgroundColor: kJade,
                            padding: const EdgeInsets.symmetric(
                              vertical: 12,
                              horizontal: 6,
                            ),
                          ),
                          icon: const Icon(
                            Icons.photo_size_select_large_outlined,
                            size: 18,
                          ),
                          label: const Text(
                            '下一步：预览与调整',
                            maxLines: 1,
                            softWrap: false,
                          ),
                          onPressed: () {
                            Navigator.of(ctx2).pop();
                            _runExport(
                              context,
                              notes: notes,
                              annotations: annotations,
                              bookTitle: bookTitle,
                              baseName: baseName,
                              scope: scope,
                              format: format,
                              save: true,
                            );
                          },
                        ),
                      )
                    else
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 12,
                                  horizontal: 6,
                                ),
                              ),
                              icon: const Icon(
                                Icons.download_outlined,
                                size: 18,
                              ),
                              label: const Text(
                                '保存到本地',
                                maxLines: 1,
                                softWrap: false,
                              ),
                              onPressed: () {
                                Navigator.of(ctx2).pop();
                                _runExport(
                                  context,
                                  notes: notes,
                                  annotations: annotations,
                                  bookTitle: bookTitle,
                                  baseName: baseName,
                                  scope: scope,
                                  format: format,
                                  save: true,
                                );
                              },
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: FilledButton.icon(
                              style: FilledButton.styleFrom(
                                backgroundColor: kJade,
                                padding: const EdgeInsets.symmetric(
                                  vertical: 12,
                                  horizontal: 6,
                                ),
                              ),
                              icon: const Icon(Icons.share_outlined, size: 18),
                              label: const Text(
                                '分享',
                                maxLines: 1,
                                softWrap: false,
                              ),
                              onPressed: () {
                                Navigator.of(ctx2).pop();
                                _runExport(
                                  context,
                                  notes: notes,
                                  annotations: annotations,
                                  bookTitle: bookTitle,
                                  baseName: baseName,
                                  scope: scope,
                                  format: format,
                                  save: false,
                                );
                              },
                            ),
                          ),
                        ],
                      ),
                  ],
                ),
              ),
            ),
          );
        },
      );
    },
  );
}

Future<void> _runExport(
  BuildContext context, {
  required List<Note> notes,
  required List<TextMark> annotations,
  required String? bookTitle,
  required String baseName,
  required String scope,
  required String format,
  required bool save,
}) async {
  // 单条笔记不直接导出，先进入预览页调整上下区域高度与字号
  if (format != 'md' && scope == 'notes' && notes.length == 1) {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => SharePreviewPage(
          note: notes.first,
          format: format,
        ),
      ),
    );
    return;
  }
  final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
  messenger.hideCurrentSnackBar();
  messenger.showSnackBar(
    const SnackBar(
      duration: Duration(minutes: 1),
      content: Text('正在生成文件…'),
    ),
  );
  try {
    final ExportFile file = await _buildFile(
      notes: notes,
      annotations: annotations,
      bookTitle: bookTitle,
      baseName: baseName,
      scope: scope,
      format: format,
    );
    if (save) {
      final String path = await saveExportFile(file);
      messenger.hideCurrentSnackBar();
      messenger.showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 6),
          content: Text('已保存到：$path'),
        ),
      );
    } else {
      await shareExportFile(file);
      messenger.hideCurrentSnackBar();
    }
  } catch (e) {
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        duration: const Duration(seconds: 6),
        content: Text('导出失败：$e'),
      ),
    );
  }
}

Future<ExportFile> _buildFile({
  required List<Note> notes,
  required List<TextMark> annotations,
  required String? bookTitle,
  required String baseName,
  required String scope,
  required String format,
}) async {
  if (format == 'png' && scope == 'notes' && notes.length == 1) {
    return buildNotePng(notes.first);
  }
  final List<TextMark> ann = scope == 'notes' ? const <TextMark>[] : annotations;
  final List<Note> ns = scope == 'annotations' ? const <Note>[] : notes;
  final String suffix = scope == 'annotations'
      ? '批注'
      : (scope == 'notes' ? '笔记' : '批注与笔记');
  final String title = bookTitle != null
      ? '《$bookTitle》${scope == 'annotations' ? '批注整理' : (scope == 'notes' ? '笔记整理' : '批注与笔记整理')}'
      : '岐黄古籍笔记整理';
  if (format == 'md') {
    return buildStudyMarkdown(
      title: title,
      annotations: ann,
      notes: ns,
      fileName: '${baseName}_$suffix',
    );
  }
  return buildStudyPdf(
    title: title,
    annotations: ann,
    notes: ns,
    fileName: '${baseName}_$suffix',
  );
}
