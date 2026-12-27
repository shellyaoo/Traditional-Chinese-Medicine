import 'package:material_ui/material_ui.dart';

import '../data/library.dart';
import '../data/notes_store.dart';
import '../data/pinyin_data.dart';
import '../data/user_store.dart';
import '../models/book.dart';
import '../theme.dart';
import 'ink_note_page.dart';
import 'book_annotations_page.dart';
import 'note_editor_page.dart';
import 'notes_page.dart';
import 'widgets/input_assist_bar.dart';
import 'widgets/pinyin_text.dart';
import 'widgets/selectable_paragraph.dart';
import 'widgets/sheet_frame.dart';

class ReaderPage extends StatefulWidget {
  const ReaderPage({
    super.key,
    required this.book,
    this.initialSection = 0,
    this.keyword,
    this.initialQuote,
  });

  final Book book;
  final int initialSection;

  /// 全文检索命中后进入，用于高亮并滚动到对应段落
  final String? keyword;

  /// 从本书笔记跳转回来时，定位到包含该批注引文的段落
  final String? initialQuote;

  @override
  State<ReaderPage> createState() => _ReaderPageState();
}

class _ReaderPageState extends State<ReaderPage> {
  late final PageController _controller;
  late int _index;
  late double _fontSize;
  late int _themeIndex;

  String? _text;
  final Map<int, List<String>> _paragraphCache = <int, List<String>>{};

  bool _scrolledToHit = false;
  bool _hitKeyUsed = false;
  final GlobalKey _hitKey = GlobalKey();

  // 正文选区状态（同一时刻只选一个段落）
  OverlayEntry? _selMenu;
  int? _selPara;
  String _selQuote = '';
  int _expandTick = 0;

  /// 刚因松手弹出选区菜单时为 true，用于忽略紧随其后的外层 onTap，避免菜单被立刻清除。
  bool _justSettled = false;

  @override
  void initState() {
    super.initState();
    final int total = widget.book.sections.length;
    _index = widget.initialSection.clamp(0, total - 1);
    _controller = PageController(initialPage: _index);
    _fontSize = UserStore.instance.fontSize;
    _themeIndex = UserStore.instance.readerTheme;
    _loadText();
    PinyinData.instance.ensureSections();
    PinyinData.instance.ensureChars();
  }

  @override
  void dispose() {
    _hideSelectionMenu();
    _controller.dispose();
    super.dispose();
  }

  Future<void> _loadText() async {
    final String text = await Library.instance.textOf(widget.book);
    if (!mounted) return;
    setState(() => _text = text);
  }

  List<String> _paragraphsOf(int index) {
    return _paragraphCache.putIfAbsent(
      index,
      () => Library.instance.paragraphsOf(_text!, widget.book.sections[index]),
    );
  }

  void _jumpTo(int index) {
    final int total = widget.book.sections.length;
    final int target = index.clamp(0, total - 1);
    _controller.jumpToPage(target);
  }

  void _onPageChanged(int index) {
    _clearSelection();
    setState(() => _index = index);
    UserStore.instance.markRead(widget.book.id, index);
  }

  @override
  Widget build(BuildContext context) {
    final ReaderPalette palette = readerPalettes[_themeIndex];
    final Book book = widget.book;
    final int total = book.sections.length;
    final String title = _index < total ? book.sections[_index].title : '';

    return Scaffold(
      backgroundColor: palette.bg,
      appBar: AppBar(
        backgroundColor: palette.bg,
        surfaceTintColor: Colors.transparent,
        foregroundColor: palette.text,
        title: Text(
          book.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontFamily: kSerifFamily,
            fontSize: 15,
            color: palette.text,
            fontWeight: FontWeight.w500,
            letterSpacing: 1,
          ),
        ),
        actions: <Widget>[
          // 右上角两个入口：全书批注 / 全书笔记
          ListenableBuilder(
            listenable: NotesStore.instance,
            builder: (BuildContext ctx, Widget? _) {
              final int count = NotesStore.instance.annotationCountForBook(
                book.id,
              );
              return IconButton(
                tooltip: '全书批注',
                visualDensity: VisualDensity.compact,
                icon: Badge(
                  isLabelVisible: count > 0,
                  label: Text('$count'),
                  backgroundColor: kCinnabar,
                  textColor: kPaper,
                  child: Icon(
                    Icons.border_color_outlined,
                    size: 20,
                    color: palette.soft,
                  ),
                ),
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => BookAnnotationsPage(
                      bookId: book.id,
                      bookTitle: book.title,
                    ),
                  ),
                ),
              );
            },
          ),
          ListenableBuilder(
            listenable: NotesStore.instance,
            builder: (BuildContext ctx, Widget? _) {
              final int count = NotesStore.instance.noteCountForBook(book.id);
              return IconButton(
                tooltip: '全书笔记',
                visualDensity: VisualDensity.compact,
                icon: Badge(
                  isLabelVisible: count > 0,
                  label: Text('$count'),
                  backgroundColor: kCinnabar,
                  textColor: kPaper,
                  child: Icon(
                    Icons.sticky_note_2_outlined,
                    size: 20,
                    color: palette.soft,
                  ),
                ),
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) =>
                        NotesPage(bookId: book.id, bookTitle: book.title),
                  ),
                ),
              );
            },
          ),
          ListenableBuilder(
            listenable: UserStore.instance,
            builder: (BuildContext context, Widget? _) {
              final bool fav = UserStore.instance.isFavorite(book.id);
              return IconButton(
                icon: Icon(
                  fav ? Icons.bookmark : Icons.bookmark_border,
                  size: 20,
                  color: fav ? kCinnabar : palette.soft,
                ),
                onPressed: () => UserStore.instance.toggleFavorite(book.id),
              );
            },
          ),
          IconButton(
            icon: Icon(Icons.list, size: 22, color: palette.soft),
            onPressed: _showCatalog,
          ),
        ],
      ),
      body: _text == null
          ? Center(
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: palette.soft,
              ),
            )
          : PageView.builder(
              controller: _controller,
              physics: _selPara != null
                  ? const NeverScrollableScrollPhysics()
                  : null,
              itemCount: total,
              onPageChanged: _onPageChanged,
              itemBuilder: (BuildContext context, int i) =>
                  _buildSection(i, palette),
            ),
      bottomNavigationBar: _bottomBar(palette, title),
    );
  }

  Widget _buildSection(int index, ReaderPalette palette) {
    return ListenableBuilder(
      listenable: NotesStore.instance,
      builder: (BuildContext context, Widget? _) =>
          _sectionBody(index, palette),
    );
  }

  /// 把该段的标红 / 划线 / 批注 / 笔记引用 / 关键字命中转换为字符样式段（rune 下标）。
  ///
  /// - 划线（underline）与批注（comment）：下划波浪线（每色不同，相邻必不同），可点击。
  /// - 笔记（Note）引用：彩色背景（每色不同，相邻必不同），可点击。
  List<PinyinRunStyle> _runsFor(
    String raw,
    List<TextMark> marks,
    String? kw,
    int sectionIndex,
  ) {
    final List<PinyinRunStyle> runs = <PinyinRunStyle>[];

    // 波浪线颜色序号：划线 + 批注按全书阅读顺序统一编号，相邻必不同色
    final Map<String, int> wavySeq = <String, int>{};
    int wavyOrder = 0;
    for (final TextMark m in NotesStore.instance.marksForBook(widget.book.id)) {
      if (!m.isUnderline && !m.isComment) continue;
      wavySeq['${m.sectionIndex}|${m.quote.trim()}'] = wavyOrder;
      wavyOrder++;
    }
    for (final TextMark m in marks) {
      if (!m.isUnderline && !m.isComment) continue;
      final String q = m.quote.trim();
      if (q.isEmpty) continue;
      final Color wavyColor = wavyColorOf(wavySeq['${m.sectionIndex}|$q'] ?? 0);
      _addRuns(
        runs,
        raw,
        q,
        (int s, int e) => PinyinRunStyle(
          start: s,
          end: e,
          color: m.isRed ? const Color(0xFFD32F2F) : null,
          background: m.isHighlight ? const Color(0x33E6B422) : null,
          underline: true,
          wavyColor: wavyColor,
          tappable: true,
        ),
      );
    }

    // 笔记背景色：按全书笔记阅读顺序编号，相邻必不同色
    final List<Note> allNotes =
        NotesStore.instance
            .forBook(widget.book.id)
            .where((Note n) => !n.isAnnotation && n.quote.trim().isNotEmpty)
            .toList()
          ..sort((Note a, Note b) {
            final int c = a.sectionIndex.compareTo(b.sectionIndex);
            return c != 0 ? c : a.createdAt.compareTo(b.createdAt);
          });
    final Map<String, int> noteSeq = <String, int>{};
    for (int i = 0; i < allNotes.length; i++) {
      noteSeq[allNotes[i].id] = i;
    }
    for (final Note n in NotesStore.instance.forSection(
      widget.book.id,
      sectionIndex,
    )) {
      if (n.isAnnotation) continue;
      final String q = n.quote.trim();
      if (q.isEmpty) continue;
      final Color bgColor = wavyColorOf(noteSeq[n.id] ?? 0)
          .withValues(alpha: 0.20);
      _addRuns(
        runs,
        raw,
        q,
        (int s, int e) => PinyinRunStyle(
          start: s,
          end: e,
          background: bgColor,
          tappable: true,
        ),
      );
    }

    if (kw != null && kw.isNotEmpty) {
      _addRuns(
        runs,
        raw,
        kw,
        (int s, int e) => PinyinRunStyle(
          start: s,
          end: e,
          background: kCinnabar.withValues(alpha: 0.16),
        ),
      );
    }
    return runs;
  }

  /// 把 quote 在 raw 中的所有出现位置转换为样式段。
  void _addRuns(
    List<PinyinRunStyle> runs,
    String raw,
    String quote,
    PinyinRunStyle Function(int start, int end) build,
  ) {
    if (quote.isEmpty) return;
    int from = 0;
    while (true) {
      final int at = raw.indexOf(quote, from);
      if (at < 0) break;
      final int start = raw.substring(0, at).runes.length;
      final int end = start + quote.runes.length;
      runs.add(build(start, end));
      from = at + quote.length;
    }
  }

  Widget _sectionBody(int index, ReaderPalette palette) {
    final BookSection section = widget.book.sections[index];
    final List<String> paragraphs = _paragraphsOf(index);
    final bool pinyinMode = UserStore.instance.pinyinMode;
    final String? kw = widget.keyword;
    final List<Note> notes = NotesStore.instance.forSection(
      widget.book.id,
      index,
    );
    final List<TextMark> marks = NotesStore.instance.marksForSection(
      widget.book.id,
      index,
    );
    final int noteExtra = notes.isEmpty ? 0 : notes.length + 1;

    return NotificationListener<ScrollNotification>(
      onNotification: (ScrollNotification n) {
        if (n is ScrollStartNotification && n.dragDetails != null) {
          if (_selPara != null || _selMenu != null) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) _clearSelection();
            });
          }
        }
        return false;
      },
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) {
          _justSettled = false;
        },
        onTap: () {
          if (_justSettled) {
            _justSettled = false;
            return;
          }
          _clearSelection();
        },
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 620),
              child: Container(
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  color: Color.alphaBlend(
                    palette.text.withValues(alpha: 0.035),
                    palette.bg,
                  ),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: palette.soft.withValues(alpha: 0.22),
                  ),
                  boxShadow: <BoxShadow>[
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.05),
                      blurRadius: 12,
                      offset: const Offset(0, 3),
                    ),
                  ],
                ),
                child: ListView.builder(
                  key: PageStorageKey<int>(index),
                  physics: _selPara != null
                      ? const NeverScrollableScrollPhysics()
                      : null,
                  padding: const EdgeInsets.fromLTRB(20, 20, 20, 34),
                  itemCount: paragraphs.length + 1 + noteExtra,
                  itemBuilder: (BuildContext context, int i) {
                    if (i == 0) {
                      // 卷次、篇名（含注音）同样可长按选字、批注、标红、划线、高亮。
                      final String titleText = section.title;
                      final String volText = section.volume;
                      final String? iq = widget.initialQuote;
                      final bool isHit =
                          kw != null &&
                          kw.isNotEmpty &&
                          (titleText.contains(kw) || volText.contains(kw));
                      final bool isQuoteHit =
                          iq != null &&
                          iq.isNotEmpty &&
                          (titleText.contains(iq) || volText.contains(iq));
                      final bool assignKey =
                          (isHit || isQuoteHit) && !_hitKeyUsed;
                      if (assignKey) _hitKeyUsed = true;
                      if ((isHit || isQuoteHit) && !_scrolledToHit) {
                        _scrolledToHit = true;
                        final GlobalKey key = _hitKey;
                        WidgetsBinding.instance.addPostFrameCallback((_) {
                          final BuildContext? target = key.currentContext;
                          if (target != null) {
                            Scrollable.ensureVisible(
                              target,
                              duration: const Duration(milliseconds: 350),
                              curve: Curves.easeOut,
                            );
                          }
                        });
                      }
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 22),
                        child: Container(
                          key: assignKey ? _hitKey : null,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              if (volText.isNotEmpty) ...<Widget>[
                                SelectableParagraph(
                                  text: volText,
                                  pinyinMode: pinyinMode,
                                  fontSize: 12,
                                  lineHeight: pinyinMode ? 1.8 : 1.4,
                                  color: palette.soft,
                                  runs: _runsFor(volText, marks, kw, index),
                                  active: _selPara == -2,
                                  expandTick: _expandTick,
                                  onActivated: () => _activateSelection(-2),
                                  onDragging: _hideSelectionMenu,
                                  onSettled: _showSelectionMenu,
                                  onDismiss: _clearSelection,
                                  onTapMark: (int i, Offset p, String t) =>
                                      _onTapWavyMark(i, p, volText),
                                ),
                                const SizedBox(height: 8),
                              ],
                              SelectableParagraph(
                                text: titleText,
                                pinyinMode: pinyinMode,
                                fontSize: _fontSize + 5,
                                lineHeight: pinyinMode ? 1.9 : 1.5,
                                color: palette.text,
                                family: kSerifFamily,
                                fontWeight: FontWeight.w600,
                                runs: _runsFor(titleText, marks, kw, index),
                                active: _selPara == -1,
                                expandTick: _expandTick,
                                onActivated: () => _activateSelection(-1),
                                onDragging: _hideSelectionMenu,
                                onSettled: _showSelectionMenu,
                                onDismiss: _clearSelection,
                                onTapMark: (int i, Offset p, String t) =>
                                    _onTapWavyMark(i, p, titleText),
                              ),
                              const SizedBox(height: 10),
                              Container(width: 30, height: 2, color: kCinnabar),
                            ],
                          ),
                        ),
                      );
                    }

                    final int notePos = i - paragraphs.length - 1;
                    if (notePos >= 0) {
                      if (notePos == 0) {
                        return Padding(
                          padding: const EdgeInsets.only(top: 26, bottom: 8),
                          child: Row(
                            children: <Widget>[
                              Container(width: 3, height: 12, color: kCinnabar),
                              const SizedBox(width: 8),
                              Text(
                                '批 注',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: palette.soft,
                                  letterSpacing: 2,
                                ),
                              ),
                            ],
                          ),
                        );
                      }
                      return _noteCard(notes[notePos - 1], palette);
                    }

                    final String raw = paragraphs[i - 1];
                    final String? iq = widget.initialQuote;
                    final bool isHit = kw != null && raw.contains(kw);
                    final bool isQuoteHit =
                        iq != null && iq.isNotEmpty && raw.contains(iq);
                    final bool assignKey =
                        (isHit || isQuoteHit) && !_hitKeyUsed;
                    if (assignKey) _hitKeyUsed = true;
                    if ((isHit || isQuoteHit) && !_scrolledToHit) {
                      _scrolledToHit = true;
                      final GlobalKey key = _hitKey;
                      WidgetsBinding.instance.addPostFrameCallback((_) {
                        final BuildContext? target = key.currentContext;
                        if (target != null) {
                          Scrollable.ensureVisible(
                            target,
                            duration: const Duration(milliseconds: 350),
                            curve: Curves.easeOut,
                          );
                        }
                      });
                    }

                    final int paraIndex = i - 1;
                    final List<PinyinRunStyle> runs = _runsFor(
                      raw,
                      marks,
                      kw,
                      index,
                    );
                    final Widget body = SelectableParagraph(
                      text: raw,
                      pinyinMode: pinyinMode,
                      fontSize: _fontSize,
                      lineHeight: pinyinMode ? 2.0 : 1.9,
                      color: palette.text,
                      family: kSerifFamily,
                      runs: runs,
                      indent: !pinyinMode,
                      active: _selPara == paraIndex,
                      expandTick: _expandTick,
                      onActivated: () => _activateSelection(paraIndex),
                      onDragging: _hideSelectionMenu,
                      onSettled: _showSelectionMenu,
                      onDismiss: _clearSelection,
                      onTapMark: (int i, Offset p, String t) =>
                          _onTapWavyMark(i, p, raw),
                    );

                    return Padding(
                      padding: EdgeInsets.only(bottom: _fontSize * 0.7),
                      child: Container(
                        key: assignKey ? _hitKey : null,
                        child: body,
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// 正文里的批注卡片（朱砂竖线 + 手写体）。
  Widget _noteCard(Note note, ReaderPalette palette) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: InkWell(
        onTap: () {
          Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => NoteDetailPage(note: note)),
          );
        },
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
          decoration: BoxDecoration(
            color: palette.soft.withValues(alpha: 0.08),
            border: const Border(left: BorderSide(color: kCinnabar, width: 3)),
            borderRadius: BorderRadius.circular(4),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              if (note.quote.isNotEmpty) ...<Widget>[
                Container(
                  width: double.infinity,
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
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: kSerifFamily,
                      fontSize: 12,
                      height: 1.6,
                      color: palette.soft,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
              ],
              if (note.isInk && note.strokes.isNotEmpty)
                AspectRatio(
                  aspectRatio: (note.inkW / note.inkH).clamp(0.5, 2.4),
                  child: InkPreview(note: note, background: Colors.transparent),
                )
              else
                Text(
                  note.text,
                  style: TextStyle(
                    fontFamily: 'NoteHand',
                    fontSize: _fontSize - 1,
                    height: 1.75,
                    color: palette.text,
                  ),
                ),
              const SizedBox(height: 5),
              Text(
                '批注 · 点按查看或导出',
                style: TextStyle(fontSize: 10, color: palette.soft),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// 当前篇的笔记面板。
  Future<void> _showNoteSheet() async {
    final Book book = widget.book;
    final int idx = _index;
    final BookSection section = book.sections[idx];
    final int noteCount = NotesStore.instance.forSection(book.id, idx).length;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (BuildContext ctx) => DraggableScrollableSheet(
        expand: false,
        // 有笔记时默认给更高的面板，避免内容多时只露出很少区域
        initialChildSize: noteCount > 0 ? 0.86 : 0.62,
        maxChildSize: 0.95,
        builder: (BuildContext ctx2, ScrollController controller) => ListenableBuilder(
          listenable: NotesStore.instance,
          builder: (BuildContext ctx3, Widget? _) {
            final List<Note> notes = NotesStore.instance.forSection(
              book.id,
              idx,
            );
            return ListView(
              controller: controller,
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 26),
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        '笔记与批注 · ${section.title}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontFamily: kSerifFamily,
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                          color: kInk,
                        ),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close, size: 18),
                      color: kInkSoft,
                      onPressed: () => Navigator.of(ctx2).pop(),
                    ),
                  ],
                ),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                            vertical: 11,
                            horizontal: 6,
                          ),
                        ),
                        icon: const Icon(Icons.edit_note, size: 18),
                        label: const Text('文字笔记', maxLines: 1, softWrap: false),
                        onPressed: () {
                          Navigator.of(ctx2).pop();
                          Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => NoteEditorPage(
                                bookId: book.id,
                                bookTitle: book.title,
                                sectionIndex: idx,
                                sectionTitle: section.title,
                              ),
                            ),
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
                            vertical: 11,
                            horizontal: 6,
                          ),
                        ),
                        icon: const Icon(Icons.draw_outlined, size: 18),
                        label: const Text('手写笔记', maxLines: 1, softWrap: false),
                        onPressed: () {
                          Navigator.of(ctx2).pop();
                          Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => InkNotePage(
                                bookId: book.id,
                                bookTitle: book.title,
                                sectionIndex: idx,
                                sectionTitle: section.title,
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                InkWell(
                  onTap: () {
                    Navigator.of(ctx2).pop();
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => BookAnnotationsPage(
                          bookId: book.id,
                          bookTitle: book.title,
                        ),
                      ),
                    );
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Row(
                      children: <Widget>[
                        const Icon(
                          Icons.border_color_outlined,
                          size: 17,
                          color: kInkSoft,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            '全书批注',
                            maxLines: 1,
                            softWrap: false,
                            style: const TextStyle(
                              fontFamily: kSerifFamily,
                              fontSize: 14,
                              color: kInk,
                            ),
                          ),
                        ),
                        Text(
                          '共 ${NotesStore.instance.annotationCountForBook(book.id)} 条',
                          style: const TextStyle(fontSize: 11, color: kInkSoft),
                        ),
                        const Icon(
                          Icons.chevron_right,
                          size: 16,
                          color: kInkSoft,
                        ),
                      ],
                    ),
                  ),
                ),
                InkWell(
                  onTap: () {
                    Navigator.of(ctx2).pop();
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) =>
                            NotesPage(bookId: book.id, bookTitle: book.title),
                      ),
                    );
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Row(
                      children: <Widget>[
                        const Icon(
                          Icons.library_books_outlined,
                          size: 17,
                          color: kInkSoft,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            '全书笔记',
                            maxLines: 1,
                            softWrap: false,
                            style: const TextStyle(
                              fontFamily: kSerifFamily,
                              fontSize: 14,
                              color: kInk,
                            ),
                          ),
                        ),
                        Text(
                          '共 ${NotesStore.instance.noteCountForBook(book.id)} 条',
                          style: const TextStyle(fontSize: 11, color: kInkSoft),
                        ),
                        const Icon(
                          Icons.chevron_right,
                          size: 16,
                          color: kInkSoft,
                        ),
                      ],
                    ),
                  ),
                ),
                if (notes.isEmpty)
                  const Padding(
                    padding: EdgeInsets.only(top: 40),
                    child: Center(
                      child: Text(
                        '这一篇还没有笔记',
                        style: TextStyle(fontSize: 13, color: kInkSoft),
                      ),
                    ),
                  )
                else ...<Widget>[
                  const SizedBox(height: 12),
                  for (final Note n in notes)
                    NoteTile(
                      note: n,
                      onOpen: () {
                        Navigator.of(ctx2).pop();
                        Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => NoteDetailPage(note: n),
                          ),
                        );
                      },
                    ),
                ],
              ],
            );
          },
        ),
      ),
    );
  }

  // ===== 正文选区与操作菜单 =====

  void _activateSelection(int para) {
    _hideSelectionMenu();
    if (_selPara != para) {
      setState(() {
        _selPara = para;
        _selQuote = '';
      });
    }
  }

  void _hideSelectionMenu() {
    _selMenu?.remove();
    _selMenu = null;
  }

  /// 点击正文中的下划波浪线（划线）或彩色背景（批注）→ 定位到该条标注：
  /// 点击正文中的下划波浪线 → 重新打开该条批注（编辑/查看）；点击笔记彩底 →
  /// 打开对应笔记详情。
  void _onTapWavyMark(int charIndex, Offset localPos, String tappedText) {
    // 1) 批注 / 划线：重新打开批注面板并展示对应原文
    for (final TextMark m in NotesStore.instance.marksForSection(
      widget.book.id,
      _index,
    )) {
      if (!m.isUnderline && !m.isComment) continue;
      final String q = m.quote.trim();
      if (q.isEmpty) continue;
      if (_quoteCovers(tappedText, q, charIndex)) {
        _clearSelection();
        _showQuoteNoteSheet(q);
        return;
      }
    }
    // 2) 笔记引用：打开笔记详情
    for (final Note n in NotesStore.instance.forSection(
      widget.book.id,
      _index,
    )) {
      if (n.isAnnotation) continue;
      final String q = n.quote.trim();
      if (q.isEmpty) continue;
      if (_quoteCovers(tappedText, q, charIndex)) {
        _clearSelection();
        Navigator.of(context).push(
          MaterialPageRoute<void>(builder: (_) => NoteDetailPage(note: n)),
        );
        return;
      }
    }
  }

  /// 判断 charIndex（rune 下标）是否落在 quote 在 text 中的某处出现范围内。
  bool _quoteCovers(String text, String quote, int charIndex) {
    int from = 0;
    while (true) {
      final int at = text.indexOf(quote, from);
      if (at < 0) return false;
      final int start = text.substring(0, at).runes.length;
      final int end = start + quote.runes.length;
      if (charIndex >= start && charIndex < end) return true;
      from = at + quote.length;
    }
  }

  void _clearSelection() {
    _hideSelectionMenu();
    if (_selPara != null || _selQuote.isNotEmpty) {
      setState(() {
        _selPara = null;
        _selQuote = '';
      });
    }
  }

  void _showSelectionMenu(String quote, Rect globalRect) {
    final String q = quote.trim();
    if (q.isEmpty) return;
    _selQuote = q;
    _justSettled = true;
    _hideSelectionMenu();
    final OverlayState overlay = Overlay.of(context);
    final MediaQueryData mq = MediaQuery.of(context);
    const double menuHeight = 58;
    double top = globalRect.top - menuHeight - 12;
    if (top < mq.padding.top + 56) {
      top = globalRect.bottom + 14;
    }
    final double maxTop = mq.size.height - menuHeight - 20;
    if (top > maxTop) top = maxTop;

    final OverlayEntry entry = OverlayEntry(
      builder: (BuildContext ctx) {
        return Stack(
          children: <Widget>[
            Positioned(
              top: top < 0 ? 0 : top,
              left: 0,
              right: 0,
              child: Center(
                child: Material(
                  color: const Color(0xFF2E2925),
                  elevation: 8,
                  borderRadius: BorderRadius.circular(10),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 2,
                      vertical: 4,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        _selMenuBtn(
                          '批注',
                          Icons.comment_outlined,
                          () => _onSelAnnotate(q),
                        ),
                        _selMenuBtn('笔记', Icons.edit_note, () => _onSelNote(q)),
                        _selMenuBtn('整段', Icons.select_all, _onSelExpand),
                        _selMenuBtn(
                          '标红',
                          Icons.border_color_outlined,
                          () => _onSelMark(q, TextMark.kindRed),
                        ),
                        _selMenuBtn(
                          '划线',
                          Icons.format_underlined,
                          () => _onSelMark(q, TextMark.kindUnderline),
                        ),
                        _selMenuBtn(
                          '高亮',
                          Icons.format_color_fill,
                          () => _onSelMark(q, TextMark.kindHighlight),
                        ),
                        _selMenuBtn(
                          '读音',
                          Icons.record_voice_over_outlined,
                          () => _onSelReadings(q),
                        ),
                        _selMenuBtn('取消', Icons.close, _clearSelection),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
    _selMenu = entry;
    overlay.insert(entry);
  }

  Widget _selMenuBtn(String label, IconData icon, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(icon, size: 17, color: kPaper),
            const SizedBox(height: 2),
            Text(
              label,
              style: const TextStyle(fontSize: 10, color: kPaper, height: 1.1),
            ),
          ],
        ),
      ),
    );
  }

  void _onSelAnnotate(String quote) {
    _clearSelection();
    _showQuoteNoteSheet(quote);
  }

  void _onSelNote(String quote) {
    final Book book = widget.book;
    final int idx = _index;
    final BookSection section = book.sections[idx];
    _clearSelection();
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => NoteEditorPage(
          bookId: book.id,
          bookTitle: book.title,
          sectionIndex: idx,
          sectionTitle: section.title,
          quote: quote,
        ),
      ),
    );
  }

  void _onSelExpand() {
    _hideSelectionMenu();
    if (_selPara == null) return;
    setState(() {
      _selQuote = '';
      _expandTick++;
    });
  }

  void _onSelReadings(String quote) {
    _clearSelection();
    showReadingsSheet(context, quote, readerPalettes[_themeIndex]);
  }

  Future<void> _onSelMark(String quote, String kind) async {
    final Book book = widget.book;
    final int idx = _index;
    final BookSection section = book.sections[idx];
    _clearSelection();
    await NotesStore.instance.putAnnotation(
      bookId: book.id,
      bookTitle: book.title,
      sectionIndex: idx,
      sectionTitle: section.title,
      quote: quote,
      kind: kind,
    );
    if (!mounted) return;
    final String label = kind == TextMark.kindRed
        ? '已标红'
        : kind == TextMark.kindUnderline
        ? '已划线'
        : '已高亮';
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(duration: const Duration(seconds: 1), content: Text(label)),
    );
  }

  /// 针对选中文字写想法批注（批注系统）。
  Future<void> _showQuoteNoteSheet(String rawQuote) async {
    final Book book = widget.book;
    final int idx = _index;
    final BookSection section = book.sections[idx];
    final String quote = rawQuote.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (quote.isEmpty) return;
    TextMark? existing;
    for (final TextMark m in NotesStore.instance.marksForSection(
      book.id,
      idx,
    )) {
      if (m.quote.trim() == quote) {
        existing = m;
        break;
      }
    }
    final TextEditingController ctrl = TextEditingController(
      text: existing?.comment ?? '',
    );

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: kPaper,
      shape: kSheetShape,
      builder: (BuildContext ctx) {
        bool confirming = false;
        bool expanded = false;
        Future<void> handleClose() async {
          if (confirming) return;
          final bool dirty = ctrl.text != (existing?.comment ?? '');
          if (!dirty) {
            Navigator.of(ctx).pop();
            return;
          }
          confirming = true;
          final bool? discard = await showDialog<bool>(
            context: ctx,
            builder: (BuildContext d) => AlertDialog(
              title: const Text('放弃未保存的批注？'),
              content: const Text('当前批注还没有保存，返回后输入的内容会丢失。'),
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
          if (discard == true && ctx.mounted) Navigator.of(ctx).pop();
        }

        return StatefulBuilder(
          builder: (BuildContext ctx2, StateSetter setSheet) {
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
                          '写批注',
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
                    Text(
                      '《${book.title}》 · ${section.title}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 12, color: kInkSoft),
                    ),
                    const SizedBox(height: 10),
                    Container(
                      width: double.infinity,
                      constraints: const BoxConstraints(maxHeight: 110),
                      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                      decoration: BoxDecoration(
                        color: kPaperDeep.withValues(alpha: 0.55),
                        border: const Border(
                          left: BorderSide(color: kCinnabar, width: 3),
                        ),
                      ),
                      child: SingleChildScrollView(
                        child: Text(
                          '「$quote」',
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
                    TextField(
                      controller: ctrl,
                      autofocus: true,
                      keyboardType: TextInputType.multiline,
                      minLines: 5,
                      maxLines: null,
                      style: const TextStyle(
                        fontFamily: 'NoteHand',
                        fontSize: 18,
                        height: 1.6,
                      ),
                      decoration: InputDecoration(
                        hintText: '写下你的批注、想法…',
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
                        label: const Text('保存批注'),
                        onPressed: () async {
                          final String text = ctrl.text.trim();
                          if (text.isEmpty) {
                            ScaffoldMessenger.of(ctx).showSnackBar(
                              const SnackBar(content: Text('请先写下批注内容')),
                            );
                            return;
                          }
                          await NotesStore.instance.putAnnotation(
                            bookId: book.id,
                            bookTitle: book.title,
                            sectionIndex: idx,
                            sectionTitle: section.title,
                            quote: quote,
                            kind: TextMark.kindComment,
                            comment: text,
                          );
                          if (ctx.mounted) Navigator.of(ctx).pop();
                        },
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _bottomBar(ReaderPalette palette, String sectionTitle) {
    final int total = widget.book.sections.length;
    return Container(
      color: palette.bg,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 2, 12, 4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Row(
                children: <Widget>[
                  IconButton(
                    tooltip: '上一卷',
                    visualDensity: VisualDensity.compact,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(
                      minWidth: 40,
                      minHeight: 40,
                    ),
                    icon: Icon(Icons.navigate_before, color: palette.soft),
                    onPressed: _index > 0 ? () => _jumpTo(_index - 1) : null,
                  ),
                  Expanded(
                    child: Text(
                      sectionTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontFamily: kSerifFamily,
                        fontSize: 12,
                        color: palette.soft,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: '下一卷',
                    visualDensity: VisualDensity.compact,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(
                      minWidth: 40,
                      minHeight: 40,
                    ),
                    icon: Icon(Icons.navigate_next, color: palette.soft),
                    onPressed: _index < total - 1
                        ? () => _jumpTo(_index + 1)
                        : null,
                  ),
                  ListenableBuilder(
                    listenable: NotesStore.instance,
                    builder: (BuildContext ctx, Widget? _) {
                      final int count = NotesStore.instance
                          .forSection(widget.book.id, _index)
                          .length;
                      return IconButton(
                        tooltip: '笔记',
                        visualDensity: VisualDensity.compact,
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(
                          minWidth: 40,
                          minHeight: 40,
                        ),
                        icon: Badge(
                          isLabelVisible: count > 0,
                          label: Text('$count'),
                          backgroundColor: kCinnabar,
                          textColor: kPaper,
                          child: Icon(
                            Icons.edit_note_outlined,
                            size: 22,
                            color: palette.soft,
                          ),
                        ),
                        onPressed: _showNoteSheet,
                      );
                    },
                  ),
                  IconButton(
                    tooltip: '排版',
                    visualDensity: VisualDensity.compact,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(
                      minWidth: 40,
                      minHeight: 40,
                    ),
                    icon: Icon(
                      Icons.text_fields,
                      size: 20,
                      color: palette.soft,
                    ),
                    onPressed: () => _showSettings(palette),
                  ),
                ],
              ),
              SliderTheme(
                data: SliderThemeData(
                  trackHeight: 2,
                  thumbShape: const RoundSliderThumbShape(
                    enabledThumbRadius: 5,
                  ),
                  overlayShape: SliderComponentShape.noOverlay,
                  activeTrackColor: kCinnabar.withValues(alpha: 0.6),
                  inactiveTrackColor: palette.soft.withValues(alpha: 0.25),
                  thumbColor: kCinnabar,
                ),
                child: Slider(
                  value: _index.toDouble(),
                  min: 0,
                  max: (total - 1).toDouble(),
                  onChanged: (double v) => _jumpTo(v.round()),
                ),
              ),
              Text(
                '${_index + 1} / $total',
                style: TextStyle(fontSize: 11, color: palette.soft),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showSettings(ReaderPalette palette) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: palette.bg,
      builder: (BuildContext ctx) {
        return StatefulBuilder(
          builder: (BuildContext ctx, StateSetter setSheetState) {
            return SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      '字号 ${_fontSize.toStringAsFixed(0)}',
                      style: TextStyle(fontSize: 13, color: palette.soft),
                    ),
                    Row(
                      children: <Widget>[
                        IconButton(
                          icon: Icon(Icons.text_decrease, color: palette.text),
                          onPressed: () {
                            final double v = (_fontSize - 1)
                                .clamp(14, 30)
                                .toDouble();
                            UserStore.instance.setFontSize(v);
                            setState(() => _fontSize = v);
                            setSheetState(() {});
                          },
                        ),
                        Expanded(
                          child: Slider(
                            value: _fontSize,
                            min: 14,
                            max: 30,
                            divisions: 16,
                            activeColor: kCinnabar,
                            onChanged: (double v) {
                              UserStore.instance.setFontSize(v);
                              setState(() => _fontSize = v);
                              setSheetState(() {});
                            },
                          ),
                        ),
                        IconButton(
                          icon: Icon(Icons.text_increase, color: palette.text),
                          onPressed: () {
                            final double v = (_fontSize + 1)
                                .clamp(14, 30)
                                .toDouble();
                            UserStore.instance.setFontSize(v);
                            setState(() => _fontSize = v);
                            setSheetState(() {});
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: <Widget>[
                        Text(
                          '逐字注音',
                          style: TextStyle(fontSize: 13, color: palette.soft),
                        ),
                        const Spacer(),
                        Switch(
                          value: UserStore.instance.pinyinMode,
                          activeThumbColor: kCinnabar,
                          onChanged: (bool v) {
                            UserStore.instance.setPinyinMode(v);
                            setState(() {});
                            setSheetState(() {});
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '背景',
                      style: TextStyle(fontSize: 13, color: palette.soft),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: List<Widget>.generate(readerPalettes.length, (
                        int i,
                      ) {
                        final ReaderPalette p = readerPalettes[i];
                        final bool selected = _themeIndex == i;
                        return Padding(
                          padding: const EdgeInsets.only(right: 12),
                          child: GestureDetector(
                            onTap: () {
                              UserStore.instance.setReaderTheme(i);
                              setState(() => _themeIndex = i);
                              Navigator.of(ctx).pop();
                            },
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 18,
                                vertical: 10,
                              ),
                              decoration: BoxDecoration(
                                color: p.bg,
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: selected
                                      ? kCinnabar
                                      : palette.soft.withValues(alpha: 0.4),
                                  width: selected ? 1.6 : 0.8,
                                ),
                              ),
                              child: Text(
                                p.name,
                                style: TextStyle(fontSize: 12, color: p.text),
                              ),
                            ),
                          ),
                        );
                      }),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  void _showCatalog() {
    final ReaderPalette palette = readerPalettes[_themeIndex];
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: palette.bg,
      isScrollControlled: true,
      builder: (BuildContext ctx) {
        return DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.7,
          maxChildSize: 0.92,
          builder: (BuildContext ctx, ScrollController scrollController) {
            return Column(
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 10),
                  child: Row(
                    children: <Widget>[
                      Text(
                        '目录 · 共 ${widget.book.sections.length} 卷',
                        style: TextStyle(
                          fontFamily: kSerifFamily,
                          fontSize: 15,
                          color: palette.text,
                        ),
                      ),
                      const Spacer(),
                      IconButton(
                        icon: Icon(Icons.close, color: palette.soft),
                        onPressed: () => Navigator.of(ctx).pop(),
                      ),
                    ],
                  ),
                ),
                Divider(color: palette.soft.withValues(alpha: 0.2)),
                Expanded(
                  child: ListView.builder(
                    controller: scrollController,
                    itemCount: widget.book.sections.length,
                    itemBuilder: (BuildContext ctx2, int i) {
                      final bool current = i == _index;
                      return ListTile(
                        dense: true,
                        onTap: () {
                          Navigator.of(ctx).pop();
                          _jumpTo(i);
                        },
                        leading: SizedBox(
                          width: 30,
                          child: Text(
                            '${i + 1}',
                            style: TextStyle(
                              fontSize: 11,
                              color: current ? kCinnabar : palette.soft,
                            ),
                          ),
                        ),
                        title: Text(
                          widget.book.sections[i].title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: kSerifFamily,
                            fontSize: 14,
                            color: current ? kCinnabar : palette.text,
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }
}
