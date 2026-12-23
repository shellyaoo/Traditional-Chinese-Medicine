import 'package:material_ui/material_ui.dart';

import '../../data/pinyin_data.dart';
import '../../models/book.dart';
import '../../theme.dart';

/// 书目条目：左侧册页样式书名首字，右侧书名与元信息
class BookTile extends StatelessWidget {
  const BookTile({
    super.key,
    required this.book,
    this.subtitle,
    this.onTap,
    this.trailing,
    this.highlight = false,
  });

  final Book book;
  final String? subtitle;
  final VoidCallback? onTap;
  final Widget? trailing;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
        child: Row(
          children: <Widget>[
            _Spine(title: book.title),
            const SizedBox(width: 14),
            Expanded(
              child: ListenableBuilder(
                listenable: PinyinData.instance,
                builder: (BuildContext ctx, Widget? _) {
                  final BookPinyin? p = PinyinData.instance.ofBook(book.id);
                  final String? py =
                      (p == null || p.display.isEmpty) ? null : p.display;
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      if (py != null)
                        Text(
                          py,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 10.5,
                            height: 1.3,
                            color: kInkSoft,
                          ),
                        ),
                      Row(
                        children: <Widget>[
                          Flexible(
                            child: Text(
                              book.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontFamily: kSerifFamily,
                                fontSize: 17,
                                fontWeight: FontWeight.w600,
                                color: kInk,
                              ),
                            ),
                          ),
                          if (highlight) ...<Widget>[
                            const SizedBox(width: 6),
                            const Icon(
                              Icons.bookmark,
                              size: 14,
                              color: kCinnabar,
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        subtitle ??
                            '${book.metaLine.isEmpty ? '佚名' : book.metaLine} · ${book.sections.length} 卷 · ${book.sizeLabel}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12, color: kInkSoft),
                      ),
                    ],
                  );
                },
              ),
            ),
            ?trailing,
            Icon(
              Icons.chevron_right,
              size: 20,
              color: kInkSoft.withValues(alpha: 0.6),
            ),
          ],
        ),
      ),
    );
  }
}

class _Spine extends StatelessWidget {
  const _Spine({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 42,
      height: 56,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(4),
        border: Border.all(
          color: Color(0xFF1E3D34).withValues(alpha: 0.35),
          width: 0.8,
        ),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[Color(0xFF3C7A63), Color(0xFF254E42)],
        ),
      ),
      alignment: Alignment.center,
      child: Text(
        title.isEmpty ? '医' : title.characters.first,
        style: const TextStyle(
          fontFamily: kSerifFamily,
          fontSize: 20,
          color: Color(0xFFF6EFD9),
        ),
      ),
    );
  }
}

/// 空状态提示
class EmptyHint extends StatelessWidget {
  const EmptyHint({
    super.key,
    required this.text,
    this.icon = Icons.menu_book_outlined,
  });

  final String text;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SizedBox(
        width: 260,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: <Widget>[
            Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(
                color: kPaperDeep.withValues(alpha: 0.55),
                shape: BoxShape.circle,
              ),
              child: Icon(
                icon,
                size: 32,
                color: kInkSoft.withValues(alpha: 0.55),
              ),
            ),
            const SizedBox(height: 18),
            Text(
              text,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: kInkSoft,
                fontSize: 13,
                height: 1.8,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
