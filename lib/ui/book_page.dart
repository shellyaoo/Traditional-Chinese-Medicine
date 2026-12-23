import 'package:material_ui/material_ui.dart';

import '../data/notes_store.dart';
import '../data/pinyin_data.dart';
import '../data/user_store.dart';
import '../models/book.dart';
import '../theme.dart';
import 'book_annotations_page.dart';
import 'notes_page.dart';
import 'reader_page.dart';

class BookPage extends StatefulWidget {
  const BookPage({super.key, required this.book, this.initialSection = 0});

  final Book book;
  final int initialSection;

  @override
  State<BookPage> createState() => _BookPageState();
}

class _BookPageState extends State<BookPage> {
  @override
  void initState() {
    super.initState();
    PinyinData.instance.ensureBooks();
    PinyinData.instance.ensureSections();
  }

  int get _lastSection {
    final int s = UserStore.instance.sectionOf(widget.book.id);
    return s.clamp(0, widget.book.sections.length - 1);
  }

  bool get _hasReadRecord => UserStore.instance.recent.any(
    (ReadingRecord r) => r.bookId == widget.book.id,
  );

  /// 目录条目：卷名（String）与小节序号（int）混排
  late final List<Object> _tocItems = _buildTocItems();

  List<Object> _buildTocItems() {
    final List<Object> items = <Object>[];
    String last = '';
    for (int i = 0; i < widget.book.sections.length; i++) {
      final BookSection s = widget.book.sections[i];
      if (s.volume.isNotEmpty && s.volume != last) {
        items.add(s.volume);
        last = s.volume;
      }
      items.add(i);
    }
    return items;
  }

  Widget _volumeHeader(String volume) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 4),
      child: Row(
        children: <Widget>[
          Container(
            width: 3,
            height: 12,
            color: kCinnabar.withValues(alpha: 0.75),
          ),
          const SizedBox(width: 8),
          Text(
            volume,
            style: const TextStyle(
              fontSize: 12,
              color: kInkSoft,
              letterSpacing: 1.5,
            ),
          ),
        ],
      ),
    );
  }

  void _openReader(int section) {
    UserStore.instance.markRead(widget.book.id, section);
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ReaderPage(book: widget.book, initialSection: section),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final Book book = widget.book;
    return Scaffold(
      appBar: AppBar(
        title: Text(book.title),
        actions: <Widget>[
          ListenableBuilder(
            listenable: NotesStore.instance,
            builder: (BuildContext context, Widget? _) {
              final int count =
                  NotesStore.instance.annotationCountForBook(book.id);
              return IconButton(
                tooltip: '全书批注',
                icon: Badge(
                  isLabelVisible: count > 0,
                  label: Text('$count'),
                  backgroundColor: kCinnabar,
                  textColor: kPaper,
                  child: const Icon(Icons.border_color_outlined),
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
            builder: (BuildContext context, Widget? _) {
              final int count = NotesStore.instance.noteCountForBook(book.id);
              return IconButton(
                tooltip: '全书笔记',
                icon: Badge(
                  isLabelVisible: count > 0,
                  label: Text('$count'),
                  backgroundColor: kCinnabar,
                  textColor: kPaper,
                  child: const Icon(Icons.sticky_note_2_outlined),
                ),
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => NotesPage(
                      bookId: book.id,
                      bookTitle: book.title,
                    ),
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
                tooltip: fav ? '取消收藏' : '收藏',
                icon: Icon(
                  fav ? Icons.bookmark : Icons.bookmark_border,
                  color: fav ? kCinnabar : null,
                ),
                onPressed: () => UserStore.instance.toggleFavorite(book.id),
              );
            },
          ),
        ],
      ),
      body: ListenableBuilder(
        listenable: UserStore.instance,
        builder: (BuildContext context, Widget? _) => ListView.builder(
          itemCount: _tocItems.length + 1,
          itemBuilder: (BuildContext context, int i) {
            if (i == 0) return _header(book);
            final Object item = _tocItems[i - 1];
            if (item is String) return _volumeHeader(item);
            final int index = item as int;
            final BookSection section = book.sections[index];
            final bool current =
                _hasReadRecord &&
                UserStore.instance.sectionOf(book.id) == index;
            return InkWell(
              onTap: () => _openReader(index),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 13, 18, 13),
                child: Row(
                  children: <Widget>[
                    SizedBox(
                      width: 28,
                      child: Text(
                        '${index + 1}',
                        style: TextStyle(
                          fontSize: 12,
                          color: current ? kCinnabar : kInkSoft,
                          fontFeatures: const <FontFeature>[
                            FontFeature.tabularFigures(),
                          ],
                        ),
                      ),
                    ),
                    Expanded(
                      child: ListenableBuilder(
                        listenable: PinyinData.instance,
                        builder: (BuildContext ctx, Widget? _) {
                          final String? py = PinyinData.instance
                              .sectionDisplay(book.id, index);
                          if (py == null) {
                            return Text(
                              section.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontFamily: kSerifFamily,
                                fontSize: 15,
                                color: current ? kCinnabar : kInk,
                                fontWeight: current
                                    ? FontWeight.w600
                                    : FontWeight.w400,
                              ),
                            );
                          }
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              Text(
                                py,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 10.5,
                                  height: 1.3,
                                  color: current
                                      ? kCinnabar.withValues(alpha: 0.7)
                                      : kInkSoft.withValues(alpha: 0.75),
                                ),
                              ),
                              Text(
                                section.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontFamily: kSerifFamily,
                                  fontSize: 15,
                                  color: current ? kCinnabar : kInk,
                                  fontWeight: current
                                      ? FontWeight.w600
                                      : FontWeight.w400,
                                ),
                              ),
                            ],
                          );
                        },
                      ),
                    ),
                    if (current)
                      const Text(
                        '读到这里',
                        style: TextStyle(fontSize: 11, color: kCinnabar),
                      ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _header(Book book) {
    final int last = _lastSection;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              ListenableBuilder(
                listenable: PinyinData.instance,
                builder: (BuildContext ctx, Widget? _) {
                  final BookPinyin? p =
                      PinyinData.instance.ofBook(book.id);
                  if (p == null || p.display.isEmpty) {
                    return Text(
                      book.title,
                      style: const TextStyle(
                        fontFamily: kSerifFamily,
                        fontSize: 26,
                        fontWeight: FontWeight.w700,
                        color: kInk,
                        height: 1.3,
                      ),
                    );
                  }
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Text(
                        p.display,
                        style: const TextStyle(
                          fontSize: 12,
                          color: kInkSoft,
                          letterSpacing: 1.2,
                          height: 1.4,
                        ),
                      ),
                      Text(
                        book.title,
                        style: const TextStyle(
                          fontFamily: kSerifFamily,
                          fontSize: 26,
                          fontWeight: FontWeight.w700,
                          color: kInk,
                          height: 1.3,
                        ),
                      ),
                    ],
                  );
                },
              ),
              const SizedBox(height: 10),
              Text(
                book.metaLine.isEmpty ? '佚名' : book.metaLine,
                style: const TextStyle(fontSize: 13, color: kInkSoft),
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: <Widget>[
                  _tag(book.category),
                  _tag('${book.sections.length} 卷'),
                  _tag(book.sizeLabel),
                ],
              ),
              const SizedBox(height: 18),
              Row(
                children: <Widget>[
                  Expanded(
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: kJade,
                        padding: const EdgeInsets.symmetric(vertical: 13),
                      ),
                      onPressed: () => _openReader(last),
                      icon: const Icon(Icons.chrome_reader_mode, size: 18),
                      label: Text(
                        last > 0
                            ? '继续阅读 · ${book.sections[last].title}'
                            : '开始阅读',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 14),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  ListenableBuilder(
                    listenable: UserStore.instance,
                    builder: (BuildContext context, Widget? _) {
                      final bool fav = UserStore.instance.isFavorite(book.id);
                      return OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                            vertical: 13,
                            horizontal: 16,
                          ),
                          foregroundColor: fav ? kCinnabar : kInkSoft,
                          side: BorderSide(
                            color: fav
                                ? kCinnabar.withValues(alpha: 0.5)
                                : kInkSoft.withValues(alpha: 0.35),
                          ),
                        ),
                        onPressed: () =>
                            UserStore.instance.toggleFavorite(book.id),
                        child: Icon(
                          fav ? Icons.bookmark : Icons.bookmark_border,
                          size: 18,
                        ),
                      );
                    },
                  ),
                ],
              ),
              const SizedBox(height: 22),
              const Text(
                '目 录',
                style: TextStyle(
                  fontSize: 13,
                  color: kInkSoft,
                  letterSpacing: 3,
                ),
              ),
              const SizedBox(height: 6),
            ],
          ),
        ),
        const Divider(),
      ],
    );
  }

  Widget _tag(String text) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: kPaperDeep,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(text, style: const TextStyle(fontSize: 11, color: kInkSoft)),
    );
  }
}
