import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../data/full_text_search.dart';
import '../data/library.dart';
import '../data/pinyin_data.dart';
import '../models/book.dart';
import '../theme.dart';
import 'reader_page.dart';
import 'widgets/book_tile.dart';

class _Results {
  const _Results({
    required this.books,
    required this.sections,
    required this.body,
  });

  final List<Book> books;
  final List<({Book book, BookSection section})> sections;
  final List<BodyHit> body;

  bool get isEmpty => books.isEmpty && sections.isEmpty && body.isEmpty;
}

class SearchPage extends StatefulWidget {
  const SearchPage({super.key});

  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  final TextEditingController _controller = TextEditingController();
  String _keyword = '';
  Timer? _debounce;
  int _generation = 0;
  bool _loading = false;
  _Results? _results;

  static const List<String> _hot = <String>[
    '伤寒',
    '甘草',
    '咳嗽',
    '妇人',
    '针灸',
    '黄芪',
    'shanghan',
    'jinkui',
  ];

  @override
  void initState() {
    super.initState();
    PinyinData.instance.ensureSections();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    super.dispose();
  }

  bool _looksLikePinyin(String kw) =>
      hanOnly(kw).isEmpty &&
      RegExp(r'^[a-zA-Z0-9\s]+$').hasMatch(kw);

  void _onChanged(String value) {
    setState(() => _keyword = value);
    _debounce?.cancel();
    final String kw = value.trim();
    if (kw.isEmpty) {
      _generation++;
      setState(() {
        _results = null;
        _loading = false;
      });
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 250), _runSearch);
  }

  Future<void> _runSearch() async {
    final String kw = _keyword.trim();
    if (kw.isEmpty) return;
    final int gen = ++_generation;
    setState(() {
      _loading = true;
    });
    final Stopwatch sw = Stopwatch()..start();
    debugPrint('[search] start kw=$kw');

    try {
      final List<Book> books = Library.instance.query(keyword: kw);
      final List<({Book book, BookSection section})> sections =
          Library.instance.searchSections(kw, limit: 60);
      debugPrint('[search] sync done ${sw.elapsedMilliseconds}ms');

      List<Book> pyBooks = const <Book>[];
      final List<({Book book, BookSection section})> pySections =
          <({Book book, BookSection section})>[];
      if (_looksLikePinyin(kw)) {
        await PinyinData.instance.ensureBooks();
        debugPrint('[search] books py ${sw.elapsedMilliseconds}ms');
        await PinyinData.instance.ensureSections();
        debugPrint('[search] sections py ${sw.elapsedMilliseconds}ms');
        if (gen != _generation) return;
        final String q = normalizePinyinInput(kw);
        pyBooks = Library.instance.books.where((Book b) {
          final BookPinyin? p = PinyinData.instance.ofBook(b.id);
          if (p == null) return false;
          return p.full.contains(q) ||
              p.initials.contains(q) ||
              p.authorFull.contains(q) ||
              p.authorInitials.contains(q);
        }).toList(growable: false);
        for (final ({int bookId, int sectionIndex}) r
            in PinyinData.instance.searchSections(kw, limit: 60)) {
          final Book? b = Library.instance.byId(r.bookId);
          if (b == null || r.sectionIndex >= b.sections.length) continue;
          pySections.add((book: b, section: b.sections[r.sectionIndex]));
        }
        debugPrint('[search] py match done ${sw.elapsedMilliseconds}ms');
      }

      List<BodyHit> body = const <BodyHit>[];
      if (hanOnly(kw).isNotEmpty) {
        debugPrint('[search] body start ${sw.elapsedMilliseconds}ms');
        body = await FullTextSearch.instance.search(kw, limit: 50);
        debugPrint('[search] body done ${sw.elapsedMilliseconds}ms');
        if (gen != _generation) return;
      }

      if (gen != _generation) return;
      setState(() {
        _results = _Results(
          books: _dedupeBooks(books, pyBooks),
          sections: _dedupeSections(sections, pySections),
          body: body,
        );
        _loading = false;
      });
      debugPrint('[search] done ${sw.elapsedMilliseconds}ms');
    } catch (e, st) {
      debugPrint('[search] ERROR $e\n$st');
      if (mounted && gen == _generation) {
        setState(() => _loading = false);
      }
    }
  }

  List<Book> _dedupeBooks(List<Book> a, List<Book> b) {
    final Map<int, Book> map = <int, Book>{};
    for (final Book x in a) {
      map[x.id] = x;
    }
    for (final Book x in b) {
      map.putIfAbsent(x.id, () => x);
    }
    return map.values.toList(growable: false);
  }

  List<({Book book, BookSection section})> _dedupeSections(
    List<({Book book, BookSection section})> a,
    List<({Book book, BookSection section})> b,
  ) {
    final Map<String, ({Book book, BookSection section})> map =
        <String, ({Book book, BookSection section})>{};
    for (final ({Book book, BookSection section}) x in <({Book book, BookSection section})>[...a, ...b]) {
      map.putIfAbsent(
        '${x.book.id}:${x.section.start}',
        () => x,
      );
    }
    return map.values.toList(growable: false);
  }

  void _openSection(Book book, BookSection section, {String? keyword}) {
    final int index = book.sections.indexOf(section);
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ReaderPage(
          book: book,
          initialSection: index < 0 ? 0 : index,
          keyword: keyword,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final String kw = _keyword.trim();
    final _Results? results = _results;

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: TextField(
          controller: _controller,
          autofocus: true,
          onChanged: _onChanged,
          decoration: const InputDecoration(
            hintText: '搜书名、正文、拼音（如 shanghan）',
            hintStyle: TextStyle(fontSize: 14, color: kInkSoft),
            border: InputBorder.none,
          ),
          style: const TextStyle(fontSize: 15, color: kInk),
        ),
        actions: <Widget>[
          if (_loading)
            const Padding(
              padding: EdgeInsets.only(right: 14),
              child: SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
          if (_keyword.isNotEmpty)
            IconButton(
              icon: const Icon(Icons.close, size: 20),
              onPressed: () {
                _controller.clear();
                _onChanged('');
              },
            ),
        ],
      ),
      body: kw.isEmpty
          ? _hint()
          : results == null
              ? const Center(
                  child: SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                )
              : results.isEmpty
                  ? const EmptyHint(text: '没有找到相关内容')
                  : _list(results),
    );
  }

  Widget _list(_Results results) {
    final int total = results.books.length +
        results.sections.length +
        results.body.length;
    return ListView(
      children: <Widget>[
        if (results.books.isNotEmpty) ...<Widget>[
          _groupTitle('书名 · ${results.books.length}'),
          ...results.books.map(
            (Book b) => BookTile(book: b, onTap: () => _openSection(b, b.sections.first)),
          ),
        ],
        if (results.sections.isNotEmpty) ...<Widget>[
          _groupTitle('卷篇 · ${results.sections.length}'),
          ...results.sections.map(_sectionTile),
        ],
        if (results.body.isNotEmpty) ...<Widget>[
          _groupTitle('正文 · ${results.body.length}'),
          ...results.body.map(_bodyTile),
        ],
        const SizedBox(height: 24),
        if (total > 0)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Text(
              '点击任意条目直达正文',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 11, color: kInkSoft.withValues(alpha: 0.7)),
            ),
          ),
      ],
    );
  }

  Widget _sectionTile(({Book book, BookSection section}) item) {
    final int index = item.book.sections.indexOf(item.section);
    return ListTile(
      dense: true,
      onTap: () => _openSection(item.book, item.section),
      title: ListenableBuilder(
        listenable: PinyinData.instance,
        builder: (BuildContext ctx, Widget? _) {
          final String? py = index < 0
              ? null
              : PinyinData.instance.sectionDisplay(item.book.id, index);
          if (py == null) {
            return Text(
              item.section.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontFamily: kSerifFamily,
                fontSize: 14,
                color: kInk,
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
                style: const TextStyle(
                  fontSize: 10,
                  height: 1.3,
                  color: kInkSoft,
                ),
              ),
              Text(
                item.section.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontFamily: kSerifFamily,
                  fontSize: 14,
                  color: kInk,
                ),
              ),
            ],
          );
        },
      ),
      subtitle: Text(
        item.section.volume.isEmpty
            ? '${item.book.title} · ${item.book.category}'
            : '${item.book.title} · ${item.section.volume}',
        style: const TextStyle(fontSize: 11, color: kInkSoft),
      ),
      trailing: const Icon(Icons.chevron_right, size: 18, color: kInkSoft),
    );
  }

  Widget _bodyTile(BodyHit hit) {
    final String before = hit.excerptBefore;
    final String after = hit.excerptAfter;
    return InkWell(
      onTap: () =>
          _openSection(hit.book, hit.section, keyword: hit.keyword),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Flexible(
                  child: Text(
                    hit.book.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: kJade,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    hit.section.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 11, color: kInkSoft),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 5),
            Text.rich(
              TextSpan(
                children: <InlineSpan>[
                  TextSpan(text: before),
                  TextSpan(
                    text: hit.keyword,
                    style: const TextStyle(
                      color: kCinnabar,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  TextSpan(text: after),
                ],
              ),
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontFamily: kSerifFamily,
                fontSize: 13.5,
                height: 1.7,
                color: kInk,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _groupTitle(String text) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      child: Text(
        text,
        style: const TextStyle(
          fontSize: 12,
          color: kInkSoft,
          letterSpacing: 1.5,
        ),
      ),
    );
  }

  Widget _hint() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 28, 20, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          const Text(
            '热门检索',
            style: TextStyle(fontSize: 12, color: kInkSoft, letterSpacing: 2),
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: _hot.map((String k) {
              return ActionChip(
                label: Text(
                  k,
                  style: TextStyle(
                    fontFamily: RegExp(r'^[a-z]+$').hasMatch(k)
                        ? null
                        : kSerifFamily,
                    fontSize: 14,
                    color: kInk,
                  ),
                ),
                onPressed: () {
                  _controller.text = k;
                  _onChanged(k);
                },
              );
            }).toList(growable: false),
          ),
          const SizedBox(height: 28),
          const Text(
            '支持三层检索：\n'
            '· 书名、作者\n'
            '· 卷篇名（中文或拼音，如 shanghan、jinkui）\n'
            '· 正文全文（700 部古籍逐字比对，直达所在卷篇）',
            style: TextStyle(fontSize: 12, color: kInkSoft, height: 1.9),
          ),
        ],
      ),
    );
  }
}
