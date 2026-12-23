/// 古籍数据模型：一本古籍由「书籍元信息 + 卷/篇目录」构成，
/// 正文按卷篇以字符区间（start/end）方式索引，阅读时按需截取。
class BookSection {
  const BookSection({
    required this.title,
    required this.volume,
    required this.start,
    required this.end,
  });

  final String title;

  /// 所属卷次（如「卷一 · 上经」），原文未标注时为空串
  final String volume;
  final int start;
  final int end;

  factory BookSection.fromJson(Map<String, dynamic> json) {
    return BookSection(
      title: json['t'] as String,
      volume: (json['v'] as String?) ?? '',
      start: json['s'] as int,
      end: json['e'] as int,
    );
  }
}

class Book {
  const Book({
    required this.id,
    required this.title,
    required this.author,
    required this.dynasty,
    required this.year,
    required this.category,
    required this.charCount,
    required this.sections,
  });

  final int id;
  final String title;
  final String author;
  final String dynasty;
  final String year;
  final String category;
  final int charCount;
  final List<BookSection> sections;

  String get assetKey => 'assets/books/${id.toString().padLeft(3, '0')}.txt.gz';

  /// 作者 · 朝代 · 年份，空缺项自动省略
  String get metaLine {
    final parts = <String>[
      if (author.isNotEmpty) author,
      if (dynasty.isNotEmpty) dynasty,
      if (year.isNotEmpty) year,
    ];
    return parts.join(' · ');
  }

  String get sizeLabel {
    if (charCount >= 10000) {
      return '${(charCount / 10000).toStringAsFixed(1)} 万字';
    }
    return '$charCount 字';
  }

  factory Book.fromJson(Map<String, dynamic> json) {
    return Book(
      id: json['i'] as int,
      title: json['n'] as String,
      author: (json['a'] as String?) ?? '',
      dynasty: (json['d'] as String?) ?? '',
      year: (json['y'] as String?) ?? '',
      category: (json['c'] as String?) ?? '医论综合',
      charCount: (json['l'] as int?) ?? 0,
      sections: (json['s'] as List<dynamic>)
          .map((e) => BookSection.fromJson(e as Map<String, dynamic>))
          .toList(growable: false),
    );
  }
}
