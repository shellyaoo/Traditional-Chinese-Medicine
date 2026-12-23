// 古籍数据整理脚本：把 UTF-8 原文按 <目录>/<篇名> 标记切分为「卷 / 篇」，
// 生成索引 assets/data/index.json 与逐册 gzip 正文 assets/books/xxx.txt.gz。
// 运行：dart run tool/build_library.dart
import 'dart:convert';
import 'dart:io';

const String sourceDir = r'D:\zhognyi\_source\utf8';
const String assetRoot = 'assets';

/// 分类规则：自上而下命中即停
const List<(String, List<String>)> categoryRules = <(String, List<String>)>[
  ('本草', <String>['本草', '药性', '炮炙', '雷公', '食疗', '食治', '饮膳', '药征', '药品', '珍珠囊', '药鉴', '药症', '海药', '药材', '用药', '汤液']),
  ('医经', <String>['内经', '素问', '灵枢', '难经', '医经', '太素', '类经', '运气']),
  ('伤寒金匮', <String>['伤寒', '金匮', '仲景', '经方', '长沙方']),
  ('诊法脉学', <String>['脉', '诊', '舌', '望诊', '察病', '形色']),
  ('针灸经络', <String>['针灸', '灸', '经穴', '经络', '明堂', '铜人', '穴', '子午流注', '推拿', '按摩']),
  ('妇科', <String>['女科', '妇科', '妇人', '产', '胎', '济阴']),
  ('儿科', <String>['幼科', '儿科', '小儿', '婴', '痘', '麻疹', '麻科', '慈幼', '颅囟']),
  ('外科伤科', <String>['外科', '疡', '伤科', '跌打', '正骨', '金疮', '接骨', '骨', '疮', '疠', '疯门']),
  ('五官科', <String>['眼', '目', '喉', '口齿', '白齿', '银海', '瑶函', '齿', '牙', '耳', '鼻']),
  ('温病', <String>['温病', '温疫', '温热', '瘟疫', '疫', '痧', '霍乱', '暑', '疟']),
  ('养生', <String>['养生', '导引', '寿世', '寿亲', '养老', '修昆仑', '洗髓', '颐养', '山居']),
  ('医案医话', <String>['医案', '医话', '验案', '方案', '随笔', '笔记', '类案', '举隅', '存存', '卮言', '杂着', '杂著']),
  ('方书', <String>['方', '汤头', '歌诀', '局方', '圣惠', '圣济', '普济', '奇方', '验方', '良方', '秘方', '单方']),
];

String categoryOf(String title) {
  for (final (String cat, List<String> keys) in categoryRules) {
    for (final String k in keys) {
      if (title.contains(k)) return cat;
    }
  }
  return '医论综合';
}

/// 清理源文本中的转码残留与占位符（只影响生成的资源，源文件不动）：
/// - 剥离 `\x` 加粗标记残留（中医世家录入格式）
/// - `KT`（缺字占位符）→「□」
/// - 连续半角问号（缺字占位）→「□」
/// - Unicode 私用区字符（无法显示的缺字）→「□」
final RegExp _ktRe = RegExp(r'\bKT\b');
final RegExp _puaRe = RegExp('[\uE000-\uF8FF]');
int cleanStatsMarkers = 0;
int cleanStatsKt = 0;
int cleanStatsQ = 0;
int cleanStatsPua = 0;

String cleanSource(String raw) {
  cleanStatsMarkers += r'\x'.allMatches(raw).length;
  cleanStatsKt += _ktRe.allMatches(raw).length;
  cleanStatsQ += '??'.allMatches(raw).length;
  cleanStatsPua += _puaRe.allMatches(raw).length;
  return raw
      .replaceAll(r'\x', '')
      .replaceAllMapped(_ktRe, (_) => '□')
      .replaceAll('??', '□')
      .replaceAllMapped(_puaRe, (_) => '□');
}

final RegExp _headingRe = RegExp(r'^[<＜]\s*篇名\s*[>＞]\s*(.*)$');
final RegExp _tocRe = RegExp(r'^[<＜]\s*目录\s*[>＞]\s*(.*)$');
final RegExp _metaRe = RegExp(r'^(书名|作者|朝代|年份)\s*[:：]\s*(.*)$');

/// 单个段落的最大长度，避免原文没有空行时出现超长段落
const int maxParagraphLength = 700;

class ParsedBook {
  ParsedBook(this.title, this.author, this.dynasty, this.year, this.body,
      this.sections);

  final String title;
  final String author;
  final String dynasty;
  final String year;
  final String body;
  final List<Map<String, Object>> sections;
}

ParsedBook parse(String raw, String fallbackTitle) {
  final List<String> lines = raw
      .replaceAll('\r\n', '\n')
      .replaceAll('\r', '\n')
      .split('\n');

  String? title;
  String author = '';
  String dynasty = '';
  String year = '';

  final StringBuffer body = StringBuffer();
  final StringBuffer para = StringBuffer();
  final List<Map<String, Object>> sections = <Map<String, Object>>[];

  String volume = '';
  String? curTitle;
  String curVolume = '';
  int curStart = 0;
  int blankRun = 0;

  void flushParagraph() {
    if (para.isEmpty) return;
    if (body.isNotEmpty) body.write('\n');
    body.write(para.toString());
    para.clear();
  }

  void closeSection() {
    flushParagraph();
    if (curTitle != null) {
      sections.add(<String, Object>{
        't': curTitle!,
        'v': curVolume,
        's': curStart,
        'e': body.length,
      });
      curTitle = null;
    }
  }

  for (final String rawLine in lines) {
    final String t = rawLine.trim();
    if (t.isEmpty) {
      blankRun++;
      continue;
    }

    final RegExpMatch? meta = _metaRe.firstMatch(t);
    if (meta != null) {
      final String value = meta.group(2)!.trim();
      switch (meta.group(1)!) {
        case '书名':
          if (value.isNotEmpty) title ??= value;
        case '作者':
          if (value.isNotEmpty) author = value;
        case '朝代':
          if (value.isNotEmpty) dynasty = value;
        case '年份':
          if (value.isNotEmpty) year = value;
      }
      continue;
    }

    final RegExpMatch? toc = _tocRe.firstMatch(t);
    if (toc != null) {
      final String rest = toc.group(1)!.trim();
      if (rest.isNotEmpty) {
        volume = rest
            .replaceAll('\\', ' · ')
            .replaceAll('/', ' · ')
            .replaceAll(RegExp(r'\s*·\s*'), ' · ')
            .trim();
      }
      continue;
    }

    final RegExpMatch? head = _headingRe.firstMatch(t);
    if (head != null) {
      final String name = head.group(1)!.trim();
      closeSection();
      blankRun = 0;
      if (title == null) {
        if (name.isNotEmpty) title = name;
      } else if (name.isNotEmpty && name != title) {
        curTitle = name;
        curVolume = volume;
        curStart = body.length;
      }
      continue;
    }

    if (blankRun > 0) {
      flushParagraph();
      blankRun = 0;
    }

    final String content = t.startsWith('内容：') ? t.substring(3).trim() : t;
    if (content.isEmpty) continue;
    para.write(content);
    if (para.length >= maxParagraphLength) flushParagraph();
  }
  closeSection();

  final String text = body.toString();
  List<Map<String, Object>> list = sections;
  if (list.isEmpty) {
    list = <Map<String, Object>>[
      <String, Object>{'t': '全文', 'v': '', 's': 0, 'e': text.length},
    ];
  }
  list = list
      .where((Map<String, Object> s) =>
          text.substring(s['s']! as int, s['e']! as int).trim().isNotEmpty)
      .toList();

  return ParsedBook(
    (title ?? fallbackTitle).trim(),
    author.trim(),
    dynasty.trim(),
    year.trim(),
    text,
    list,
  );
}

void main() {
  final Directory src = Directory(sourceDir);
  if (!src.existsSync()) {
    stderr.writeln('源目录不存在：$sourceDir');
    exit(1);
  }

  final List<File> files = src
      .listSync()
      .whereType<File>()
      .where((File f) => f.path.toLowerCase().endsWith('.txt'))
      .toList()
    ..sort((File a, File b) => a.path.compareTo(b.path));

  Directory('$assetRoot/books').createSync(recursive: true);
  Directory('$assetRoot/data').createSync(recursive: true);

  final List<Map<String, Object>> books = <Map<String, Object>>[];
  final Map<String, int> counts = <String, int>{};
  int srcBytes = 0;
  int outBytes = 0;
  int totalSections = 0;
  final List<String> emptyBooks = <String>[];

  for (final File f in files) {
    final String name = f.uri.pathSegments.last;
    final String idStr = name.substring(0, name.length - 4);
    final int id = int.parse(idStr);
    srcBytes += f.lengthSync();

    final ParsedBook parsed =
        parse(cleanSource(f.readAsStringSync(encoding: utf8)), '古籍 $idStr');
    if (parsed.sections.isEmpty) {
      // 源文件为空或无法解析，跳过，避免出现空目录的书
      emptyBooks.add(idStr);
      continue;
    }

    final String category = categoryOf(parsed.title);
    counts[category] = (counts[category] ?? 0) + 1;
    totalSections += parsed.sections.length;

    final String assetName = id.toString().padLeft(3, '0');
    final List<int> gz = gzip.encode(utf8.encode(parsed.body));
    File('$assetRoot/books/$assetName.txt.gz').writeAsBytesSync(gz);
    outBytes += gz.length;

    books.add(<String, Object>{
      'i': id,
      'n': parsed.title,
      'a': parsed.author,
      'd': parsed.dynasty,
      'y': parsed.year,
      'c': category,
      'l': parsed.body.length,
      's': parsed.sections,
    });
  }

  final List<String> cats = <String>[
    for (final (String c, _) in categoryRules) c,
    '医论综合',
  ].where((String c) => (counts[c] ?? 0) > 0).toList();

  final String index = json.encode(<String, Object>{
    'v': 1,
    'cats': cats,
    'books': books,
  });
  final File indexFile = File('$assetRoot/data/index.json');
  indexFile.writeAsStringSync(index);

  stdout.writeln('古籍 ${books.length} 部，卷篇 $totalSections 篇');
  stdout.writeln('清理：\\x 标记 $cleanStatsMarkers、KT $cleanStatsKt、'
      '连续问号 $cleanStatsQ、私用区字符 $cleanStatsPua');
  stdout.writeln(
      '分类：${counts.entries.map((e) => '${e.key}${e.value}').join(' / ')}');
  stdout.writeln(
      '原文 ${(srcBytes / 1024 / 1024).toStringAsFixed(1)}MB → 压缩 ${(outBytes / 1024 / 1024).toStringAsFixed(1)}MB，索引 ${(indexFile.lengthSync() / 1024 / 1024).toStringAsFixed(2)}MB');
  if (emptyBooks.isNotEmpty) {
    stdout.writeln('无正文：${emptyBooks.join(', ')}');
  }
}
