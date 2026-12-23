import 'package:material_ui/material_ui.dart';

import '../../data/notes_store.dart';
import '../../data/pinyin_data.dart';
import '../../theme.dart';

/// 注音 span 缓存：滚动与界面重建时直接复用已构建的组件，
/// 避免每段正文进入视口都重新创建几千个小组件。
class _SpanCache {
  static final Map<String, List<InlineSpan>> _cache =
      <String, List<InlineSpan>>{};
  static const int _max = 80;

  static List<InlineSpan>? get(String key) => _cache[key];

  static void put(String key, List<InlineSpan> spans) {
    if (_cache.length >= _max) _cache.clear();
    _cache[key] = spans;
  }
}

/// 正文划线颜色板：不同标注（尤其相邻标注）使用不同颜色，按标注序号循环分配。
/// 共 8 色，同一标注的引文出现多处时同色，相邻标注（序号相差 1）必不同色。
const List<Color> kWavyColors = <Color>[
  Color(0xFFD32F2F), // 朱红
  Color(0xFF1E88E5), // 靛蓝
  Color(0xFF43A047), // 松绿
  Color(0xFF8E24AA), // 黛紫
  Color(0xFFEF6C00), // 橙金
  Color(0xFF00838F), // 青碧
  Color(0xFF3949AB), // 靛青
  Color(0xFFC2185B), // 胭脂
];

Color wavyColorOf(int seq) => kWavyColors[((seq % 8) + 8) % 8];

/// 正文字符样式段（按 rune 下标）：标红、划线、关键字底色等。
class PinyinRunStyle {
  const PinyinRunStyle({
    required this.start,
    required this.end,
    this.color,
    this.background,
    this.underline = false,
    this.wavyColor,
    this.tappable = false,
  });

  final int start;
  final int end;
  final Color? color;
  final Color? background;
  final bool underline;

  /// 划线（波浪线）颜色：非 null 表示按该色绘制下划波浪线。
  final Color? wavyColor;

  /// 是否可点击（批注/划线/笔记引用），点按后打开对应内容。
  final bool tappable;
}

/// 逐字注音文本：汉字上方显示默认读音，标点、换行原样保留。
/// 每个字为一个「拼音 + 汉字」的等高单元，自动成网格对齐换行。
class PinyinText extends StatelessWidget {
  const PinyinText({
    super.key,
    required this.text,
    required this.fontSize,
    required this.lineHeight,
    required this.color,
    this.family,
    this.fontWeight,
    this.runs = const <PinyinRunStyle>[],
    this.richKey,
  });

  final String text;
  final double fontSize;
  final double lineHeight;
  final Color color;
  final String? family;
  final FontWeight? fontWeight;
  final List<PinyinRunStyle> runs;

  /// 施加在最外层文本上的 key，便于外部获取 RenderParagraph 做选区测量。
  final Key? richKey;

  @override
  Widget build(BuildContext context) {
    final TextStyle baseStyle = TextStyle(
      fontFamily: family,
      fontSize: fontSize,
      fontWeight: fontWeight,
      height: lineHeight,
      color: color,
    );

    return ListenableBuilder(
      listenable: PinyinData.instance,
      builder: (BuildContext context, Widget? _) {
        // 读音字典是异步加载的：未就绪时先按纯文字排版，加载完成后自动刷新为注音，
        // 避免缓存在字典就绪前生成空白拼音槽。
        if (!PinyinData.instance.charsReady) {
          return Text(text, key: richKey, style: baseStyle);
        }
        final String runsKey = runs
            .map((PinyinRunStyle r) =>
                '${r.start}-${r.end}-${r.color?.toARGB32() ?? 0}-'
                '${r.background?.toARGB32() ?? 0}-${r.underline ? 1 : 0}-'
                '${r.wavyColor?.toARGB32() ?? 0}')
            .join(',');
        final String key =
            '$text|$fontSize|$lineHeight|${color.toARGB32()}|$family|$fontWeight|$runsKey';
        List<InlineSpan>? spans = _SpanCache.get(key);
        if (spans == null) {
          spans = _buildSpans();
          _SpanCache.put(key, spans);
        }
        return Text.rich(
          TextSpan(children: spans),
          key: richKey,
          style: baseStyle,
        );
      },
    );
  }

  List<InlineSpan> _buildSpans() {
    final double pySize = (fontSize * 0.52).clamp(8.0, 16.0);
    final List<InlineSpan> spans = <InlineSpan>[];
    final List<int> runes = text.runes.toList(growable: false);

    // 所有字符（含标点）都用同构的「拼音槽 + 字」单元渲染，
    // 保证整行基线一致，标点不会浮到汉字上方。
    for (int i = 0; i < runes.length; i++) {
      final int rune = runes[i];
      final String ch = String.fromCharCode(rune);
      final String? reading =
          isHanRune(rune) ? PinyinData.instance.defaultReading(ch) : null;
      Color charColor = color;
      Color? background;
      bool underline = false;
      Color? wavy;
      for (final PinyinRunStyle r in runs) {
        if (i >= r.start && i < r.end) {
          if (r.color != null) charColor = r.color!;
          if (r.background != null) background = r.background;
          if (r.underline) underline = true;
          if (r.wavyColor != null) wavy = r.wavyColor;
        }
      }
      spans.add(WidgetSpan(
        alignment: PlaceholderAlignment.baseline,
        baseline: TextBaseline.alphabetic,
        child: _HanUnit(
          char: ch,
          reading: reading,
          fontSize: fontSize,
          lineHeight: lineHeight,
          pySize: pySize,
          color: charColor,
          background: background,
          underline: underline,
          wavy: wavy,
          family: family,
          fontWeight: fontWeight,
        ),
      ));
    }

    return spans;
  }
}

class _HanUnit extends StatelessWidget {
  const _HanUnit({
    required this.char,
    required this.reading,
    required this.fontSize,
    required this.lineHeight,
    required this.pySize,
    required this.color,
    this.background,
    this.underline = false,
    this.wavy,
    this.family,
    this.fontWeight,
  });

  final String char;
  final String? reading;
  final double fontSize;
  final double lineHeight;
  final double pySize;
  final Color color;
  final Color? background;
  final bool underline;
  final Color? wavy;
  final String? family;
  final FontWeight? fontWeight;

  @override
  Widget build(BuildContext context) {
    final bool wavyLine = wavy != null;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        SizedBox(
          height: pySize * 1.15,
          child: Text(
            reading ?? '',
            style: TextStyle(
              fontSize: pySize,
              height: 1.0,
              color: color.withValues(alpha: 0.72),
            ),
          ),
        ),
        Container(
          color: background,
          child: Text(
            char,
            style: TextStyle(
              fontFamily: family,
              fontSize: fontSize,
              fontWeight: fontWeight,
              height: 1.0,
              color: color,
              decoration: (wavyLine || underline)
                  ? TextDecoration.underline
                  : null,
              decorationColor: wavy ?? color,
              decorationStyle: wavyLine
                  ? TextDecorationStyle.wavy
                  : TextDecorationStyle.solid,
              decorationThickness: 1.3,
            ),
          ),
        ),
      ],
    );
  }
}

/// 定位到一条波浪线标注：展示该条引文、标注样式与批注内容。
/// 点击阅读器中的下划波浪线时由外部调用，弹起一个紧凑的浮窗（与批注卡片同款风格）。
Future<void> showMarkLocateSheet({
  required BuildContext context,
  required TextMark mark,
  required ReaderPalette palette,
  required Color accent,
}) async {
  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (BuildContext ctx) {
      final bool hasComment = mark.hasComment;
      return DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.35,
        maxChildSize: 0.7,
        builder: (BuildContext ctx2, ScrollController scrollController) {
          return Padding(
            padding: EdgeInsets.fromLTRB(
              20,
              12,
              20,
              20 + MediaQuery.of(ctx2).viewInsets.bottom,
            ),
            child: Container(
              decoration: BoxDecoration(
                color: palette.bg,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: palette.soft.withValues(alpha: 0.25),
                ),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Container(width: 4, height: 16, color: accent),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          '定位到标注 · ${mark.kindLabel}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: kSerifFamily,
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: palette.text,
                          ),
                        ),
                      ),
                      IconButton(
                        icon: Icon(Icons.close, size: 18, color: palette.soft),
                        onPressed: () => Navigator.of(ctx2).pop(),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Container(
                    width: double.infinity,
                    constraints: const BoxConstraints(maxHeight: 110),
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: 0.10),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: SingleChildScrollView(
                      child: Text(
                        '「${mark.quote}」',
                        style: TextStyle(
                          fontFamily: kSerifFamily,
                          fontSize: 14,
                          height: 1.65,
                          color: palette.text,
                          decoration: mark.isUnderline
                              ? TextDecoration.underline
                              : null,
                          decorationColor: accent,
                          decorationStyle: TextDecorationStyle.wavy,
                        ),
                      ),
                    ),
                  ),
                  if (hasComment) ...<Widget>[
                    const SizedBox(height: 10),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                      decoration: BoxDecoration(
                        border: Border(
                          left: BorderSide(color: accent, width: 3),
                        ),
                      ),
                      child: Text(
                        mark.comment.trim(),
                        style: TextStyle(
                          fontFamily: 'NoteHand',
                          fontSize: 16,
                          height: 1.6,
                          color: palette.text,
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 8),
                  Row(
                    children: <Widget>[
                      Text(
                        mark.sectionTitle.isEmpty
                            ? '第 ${mark.sectionIndex + 1} 篇'
                            : mark.sectionTitle,
                        style: TextStyle(
                          fontSize: 11,
                          color: palette.soft,
                        ),
                      ),
                    ],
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

/// 查读音面板：列出选中文字每个字的读音与同音字。
Future<void> showReadingsSheet(
  BuildContext context,
  String selected,
  ReaderPalette palette,
) async {
  final String han = hanOnly(selected);
  if (han.isEmpty) return;
  await PinyinData.instance.ensureChars();
  if (!context.mounted) return;

  final List<String> chars = han.split('').take(30).toList(growable: false);
  showModalBottomSheet<void>(
    context: context,
    backgroundColor: palette.bg,
    isScrollControlled: true,
    builder: (BuildContext ctx) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.55,
      maxChildSize: 0.9,
      builder: (BuildContext ctx, ScrollController controller) {
        return ListView.builder(
          controller: controller,
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
          itemCount: chars.length + 1,
          itemBuilder: (BuildContext ctx2, int i) {
            if (i == 0) {
              return Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  children: <Widget>[
                    const Text(
                      '查读音',
                      style: TextStyle(
                        fontSize: 14,
                        color: kInkSoft,
                        letterSpacing: 2,
                      ),
                    ),
                    const Spacer(),
                    IconButton(
                      icon: const Icon(Icons.close, size: 18),
                      color: kInkSoft,
                      onPressed: () => Navigator.of(ctx).pop(),
                    ),
                  ],
                ),
              );
            }
            return _ReadingRow(char: chars[i - 1]);
          },
        );
      },
    ),
  );
}

class _ReadingRow extends StatelessWidget {
  const _ReadingRow({required this.char});

  final String char;

  @override
  Widget build(BuildContext context) {
    final List<String> readings = PinyinData.instance.readingsOf(char);
    final String? primary =
        PinyinData.instance.defaultReading(char) ??
            (readings.isNotEmpty ? readings.first : null);
    final List<String> others = readings
        .where((String r) => r != primary)
        .toList(growable: false);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 9),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: <Widget>[
              Text(
                char,
                style: const TextStyle(
                  fontFamily: kSerifFamily,
                  fontSize: 30,
                  fontWeight: FontWeight.w600,
                  color: kInk,
                ),
              ),
              const SizedBox(width: 14),
              Text(
                primary ?? '暂无读音',
                style: const TextStyle(
                  fontSize: 20,
                  color: kJade,
                ),
              ),
              if (others.isNotEmpty) ...<Widget>[
                const SizedBox(width: 10),
                Text(
                  '（又读 ${others.join('、')}）',
                  style: const TextStyle(
                    fontSize: 13,
                    color: kInkSoft,
                  ),
                ),
              ],
            ],
          ),
          if (primary != null) ...<Widget>[
            const SizedBox(height: 6),
            _Homophones(reading: primary, self: char),
          ],
        ],
      ),
    );
  }
}

class _Homophones extends StatelessWidget {
  const _Homophones({required this.reading, required this.self});

  final String reading;
  final String self;

  @override
  Widget build(BuildContext context) {
    final List<String> group = PinyinData.instance.homophonesOf(reading);
    final List<String> others =
        group.where((String c) => c != self).toList(growable: false);
    final String text =
        others.isEmpty ? '' : '同音字：${others.take(24).join('　')}';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          '同音（$reading）',
          style: const TextStyle(fontSize: 11, color: kInkSoft),
        ),
        const SizedBox(height: 3),
        Text(
          text.isEmpty ? '（暂无同音字）' : text,
          style: const TextStyle(
            fontFamily: kSerifFamily,
            fontSize: 13,
            color: kInk,
            height: 1.7,
          ),
        ),
      ],
    );
  }
}
