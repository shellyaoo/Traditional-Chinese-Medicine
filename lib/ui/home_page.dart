import 'package:material_ui/material_ui.dart';

import '../data/library.dart';
import '../data/user_store.dart';
import '../models/book.dart';
import '../theme.dart';
import 'book_page.dart';
import 'notes_page.dart';
import 'search_page.dart';
import 'widgets/book_tile.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final TextEditingController _searchCtrl = TextEditingController();
  int _tab = 0;
  String _category = '全部';
  String _keyword = '';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  void _openBook(Book book, {int section = -1}) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => BookPage(
          book: book,
          initialSection: section < 0 ? UserStore.instance.sectionOf(book.id) : section,
        ),
      ),
    );
  }

  void _showAbout() {
    showDialog<void>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: const Center(child: Text('关于 岐黄古籍')),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Image.asset(
                'assets/icon/app_icon.png',
                width: 96,
                height: 96,
              ),
              const SizedBox(height: 12),
              const Text(
                '本应用收录中医药古籍原文 700 部，涵盖本草、方书、医经、伤寒金匮、'
                '诊法、针灸经络、临证各科、医案医话与养生等门类。\n\n'
                '全部内容为公有领域古籍原文，已按「卷 / 篇」整理切分，'
                '离线阅读、不联网。\n\n'
                '古籍内容仅供学习研究参考，不能替代执业医师的诊断与治疗。',
                style: TextStyle(fontSize: 13, height: 1.7),
              ),
              const SizedBox(height: 16),
              const Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  '开源组件与出处',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: kInk,
                  ),
                ),
              ),
              const SizedBox(height: 6),
              const Align(
                alignment: Alignment.centerLeft,
                child: SelectableText(
                  '· 离线语音识别：sherpa-onnx（Apache-2.0）\n'
                  '  github.com/k2-fsa/sherpa-onnx\n'
                  '· 中文语音模型：sherpa-onnx-streaming-zipformer-zh-14M-2023-02-23\n'
                  '  作者 csukuangfj\n'
                  '  huggingface.co/csukuangfj/sherpa-onnx-streaming-zipformer-zh-14M-2023-02-23\n'
                  '· 系统语音识别：speech_to_text\n'
                  '  github.com/csdcorp/speech_to_text\n'
                  '· 录音：record\n'
                  '  github.com/llfbandit/record\n'
                  '· 图片识字：Google ML Kit',
                  style: TextStyle(fontSize: 11.5, height: 1.55, color: kInkSoft),
                ),
              ),
            ],
          ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('知道了'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Image.asset(
              'assets/icon/app_icon.png',
              width: 30,
              height: 30,
            ),
            const SizedBox(width: 8),
            const Text('岐黄古籍'),
          ],
        ),
        actions: <Widget>[
          IconButton(
            tooltip: '我的笔记',
            icon: const Icon(Icons.edit_note_outlined),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const NotesPage()),
            ),
          ),
          IconButton(
            tooltip: '全书检索',
            icon: const Icon(Icons.search),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const SearchPage()),
            ),
          ),
          IconButton(
            tooltip: '关于',
            icon: const Icon(Icons.info_outline),
            onPressed: _showAbout,
          ),
        ],
      ),
      body: IndexedStack(
        index: _tab,
        children: <Widget>[
          _buildLibrary(),
          _buildFavorites(),
          _buildRecent(),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (int i) => setState(() => _tab = i),
        destinations: const <NavigationDestination>[
          NavigationDestination(
            icon: Icon(Icons.menu_book_outlined),
            selectedIcon: Icon(Icons.menu_book),
            label: '书库',
          ),
          NavigationDestination(
            icon: Icon(Icons.bookmark_border),
            selectedIcon: Icon(Icons.bookmark),
            label: '收藏',
          ),
          NavigationDestination(
            icon: Icon(Icons.history),
            selectedIcon: Icon(Icons.history_toggle_off),
            label: '最近',
          ),
        ],
      ),
    );
  }

  Widget _buildLibrary() {
    final books = Library.instance.query(category: _category, keyword: _keyword);
    return Column(
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: TextField(
            controller: _searchCtrl,
            onChanged: (String v) => setState(() => _keyword = v),
            decoration: InputDecoration(
              isDense: true,
              hintText: '搜书名 · 作者 · 分类',
              hintStyle: const TextStyle(fontSize: 14, color: kInkSoft),
              prefixIcon: const Icon(Icons.search, size: 20),
              suffixIcon: _keyword.isEmpty
                  ? null
                  : IconButton(
                      icon: const Icon(Icons.close, size: 18),
                      onPressed: () {
                        _searchCtrl.clear();
                        setState(() => _keyword = '');
                      },
                    ),
              filled: true,
              fillColor: kPaperDeep,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(24),
                borderSide: BorderSide.none,
              ),
            ),
          ),
        ),
        SizedBox(
          height: 40,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            children: <String>[
              '全部',
              ...Library.instance.categories,
            ].map((String c) {
              final bool selected = _category == c;
              return Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: ChoiceChip(
                  label: Text(c),
                  selected: selected,
                  showCheckmark: false,
                  onSelected: (_) => setState(() => _category = c),
                ),
              );
            }).toList(growable: false),
          ),
        ),
        const SizedBox(height: 4),
        const Divider(),
        Expanded(
          child: books.isEmpty
              ? const EmptyHint(text: '没有找到匹配的古籍')
              : ListView.separated(
                  itemCount: books.length + 1,
                  separatorBuilder: (_, int i) => const Divider(indent: 72),
                  itemBuilder: (BuildContext context, int i) {
                    if (i == books.length) {
                      return Padding(
                        padding: const EdgeInsets.fromLTRB(16, 18, 16, 28),
                        child: Text(
                          '共 ${books.length} 部'
                          '${_category == '全部' ? '' : ' · $_category'}',
                          textAlign: TextAlign.center,
                          style: const TextStyle(fontSize: 11, color: kInkSoft),
                        ),
                      );
                    }
                    final Book book = books[i];
                    return BookTile(
                      book: book,
                      highlight: UserStore.instance.isFavorite(book.id),
                      onTap: () => _openBook(book),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildFavorites() {
    return ListenableBuilder(
      listenable: UserStore.instance,
      builder: (BuildContext context, Widget? _) {
        final ids = UserStore.instance.favorites.toList();
        final books = ids
            .map(Library.instance.byId)
            .whereType<Book>()
            .toList(growable: false);
        if (books.isEmpty) {
          return const EmptyHint(
            text: '还没有收藏 · 在书籍详情页点「收藏」',
            icon: Icons.bookmark_border,
          );
        }
        return ListView.separated(
          itemCount: books.length,
          separatorBuilder: (_, int i) => const Divider(indent: 72),
          itemBuilder: (BuildContext context, int i) {
            final Book book = books[i];
            return BookTile(
              book: book,
              onTap: () => _openBook(book),
            );
          },
        );
      },
    );
  }

  Widget _buildRecent() {
    return ListenableBuilder(
      listenable: UserStore.instance,
      builder: (BuildContext context, Widget? _) {
        final records = UserStore.instance.recent;
        if (records.isEmpty) {
          return const EmptyHint(
            text: '还没有阅读记录',
            icon: Icons.history,
          );
        }
        return Column(
          children: <Widget>[
            Expanded(
              child: ListView.separated(
                itemCount: records.length,
                separatorBuilder: (_, int i) => const Divider(indent: 72),
                itemBuilder: (BuildContext context, int i) {
                  final ReadingRecord r = records[i];
                  final Book? book = Library.instance.byId(r.bookId);
                  if (book == null) return const SizedBox.shrink();
                  final int total = book.sections.length;
                  final String sectionTitle = r.section < total
                      ? book.sections[r.section].title
                      : '';
                  return BookTile(
                    book: book,
                    subtitle: '$sectionTitle · ${_timeLabel(r.time)}',
                    onTap: () => _openBook(book, section: r.section),
                  );
                },
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: TextButton(
                onPressed: () => UserStore.instance.clearRecent(),
                child: const Text('清空阅读记录'),
              ),
            ),
          ],
        );
      },
    );
  }

  String _timeLabel(DateTime t) {
    final Duration d = DateTime.now().difference(t);
    if (d.inMinutes < 1) return '刚刚';
    if (d.inMinutes < 60) return '${d.inMinutes} 分钟前';
    if (d.inHours < 24) return '${d.inHours} 小时前';
    if (d.inDays < 30) return '${d.inDays} 天前';
    return '${t.year}-${t.month.toString().padLeft(2, '0')}-${t.day.toString().padLeft(2, '0')}';
  }
}
