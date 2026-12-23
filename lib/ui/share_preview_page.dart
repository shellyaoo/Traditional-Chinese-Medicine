import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../data/note_export.dart';
import '../data/notes_store.dart';
import '../data/share_card.dart';
import '../theme.dart';

/// 单条笔记分享预览与布局调整：
/// - 上块（原文）/ 下块（内容）可拖动中间分隔条互换高度，也可用滑块分别调整高度；
/// - 上下字号可分别调整，文字自动计算区域内可容纳的最大字号，不裁剪；
/// - 手写与图片按区域等比缩放；支持图文混合、链接、引用；
/// - 调整后直接导出 PNG 或 PDF 并保存 / 分享。
class SharePreviewPage extends StatefulWidget {
  const SharePreviewPage({
    super.key,
    this.note,
    this.card,
    this.format = 'pdf',
  }) : assert(note != null || card != null);

  /// 单条笔记（会自动加载其中的图片）。
  final Note? note;

  /// 已构建好的卡片内容（如单条批注）。
  final ShareCardContent? card;

  final String format;

  @override
  State<SharePreviewPage> createState() => _SharePreviewPageState();
}

class _SharePreviewPageState extends State<SharePreviewPage> {
  bool _loading = true;
  String? _error;
  ShareCardContent? _card;

  /// 高度范围随当前字号动态计算：字号调小后最小高度同步缩小，可继续拖动分隔条压缩空白。
  ShareCardRanges? get _ranges {
    final ShareCardContent? card = _card;
    if (card == null) return null;
    return ShareCardRanges.compute(
      card,
      quoteFont: _quoteFont,
      contentFont: _contentFont,
    );
  }

  late String _format;
  double _quoteHeight = 0;
  double _contentHeight = 0;
  double _quoteFont = ShareCardRanges.quoteDefaultFont;
  double _contentFont = ShareCardRanges.contentDefaultFont;
  bool _exporting = false;

  ShareLayoutConfig get _config => ShareLayoutConfig(
        quoteHeight: _quoteHeight,
        contentHeight: _contentHeight,
        quoteFont: _quoteFont,
        contentFont: _contentFont,
      );

  @override
  void initState() {
    super.initState();
    _format = widget.format == 'png' ? 'png' : 'pdf';
    if (widget.card != null) {
      _applyCard(widget.card!);
    } else {
      _load();
    }
  }

  void _applyCard(ShareCardContent card) {
    final ShareCardRanges ranges = ShareCardRanges.compute(card);
    final ShareLayoutConfig def = ranges.defaultConfig;
    _card = card;
    _quoteHeight = def.quoteHeight;
    _contentHeight = def.contentHeight;
    _quoteFont = def.quoteFont;
    _contentFont = def.contentFont;
    _loading = false;
    _error = null;
  }

  Future<void> _load() async {
    try {
      final ShareCardContent card = await loadShareCardFromNote(widget.note!);
      if (!mounted) return;
      setState(() => _applyCard(card));
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '$e';
        _loading = false;
      });
    }
  }

  void _reset() {
    final ShareCardContent? card = _card;
    if (card == null) return;
    final ShareCardRanges ranges = ShareCardRanges.compute(card);
    final ShareLayoutConfig def = ranges.defaultConfig;
    setState(() {
      _quoteHeight = def.quoteHeight;
      _contentHeight = def.contentHeight;
      _quoteFont = def.quoteFont;
      _contentFont = def.contentFont;
    });
  }

  /// 调整原文字号：高度范围同步重算；若当前区域放不下新字号则自动增高到可容纳的最小高度。
  void _setQuoteFont(double v) {
    final ShareCardContent? card = _card;
    if (card == null) return;
    final ShareCardRanges r = ShareCardRanges.compute(
      card,
      quoteFont: v,
      contentFont: _contentFont,
    );
    setState(() {
      _quoteFont = v;
      _quoteHeight = _quoteHeight.clamp(r.quoteMinH, r.quoteMaxH);
      _contentHeight = _contentHeight.clamp(r.contentMinH, r.contentMaxH);
    });
  }

  /// 调整内容字号：调小时保留当前区域高度（出现空白），用户可继续拖动分隔条或滑块压缩；
  /// 调大时若区域不足则自动增高到可容纳的最小高度。
  void _setContentFont(double v) {
    final ShareCardContent? card = _card;
    if (card == null) return;
    final ShareCardRanges r = ShareCardRanges.compute(
      card,
      quoteFont: _quoteFont,
      contentFont: v,
    );
    setState(() {
      _contentFont = v;
      _quoteHeight = _quoteHeight.clamp(r.quoteMinH, r.quoteMaxH);
      _contentHeight = _contentHeight.clamp(r.contentMinH, r.contentMaxH);
    });
  }

  /// 拖动分隔条：上块增加多少，下块就减少多少（保持总高度不变），
  /// 限制使用随字号动态计算的最小/最大高度。
  void _onDividerDrag(double dyLogical) {
    final ShareCardRanges? r = _ranges;
    if (r == null || !r.hasQuote || !r.hasContent) return;
    final double oldQ = _quoteHeight;
    final double oldC = _contentHeight;
    final double total = oldQ + oldC;
    final double minTotal = r.quoteMinH + r.contentMinH;
    if (total < minTotal) {
      setState(() {
        _quoteHeight = r.quoteMinH;
        _contentHeight = r.contentMinH;
      });
      return;
    }
    final double lo = math.max(r.quoteMinH, total - r.contentMaxH);
    final double hi = math.min(r.quoteMaxH, total - r.contentMinH);
    double nq;
    if (lo <= hi) {
      nq = (oldQ + dyLogical).clamp(lo, hi);
    } else {
      // 极端情况下总高度超出上下限之和：优先贴近最小值
      nq = (oldQ + dyLogical).clamp(r.quoteMinH, r.quoteMaxH);
    }
    double nc = total - nq;
    if (nc < r.contentMinH) {
      nc = r.contentMinH;
      nq = total - nc;
    } else if (nc > r.contentMaxH) {
      nc = r.contentMaxH;
      nq = total - nc;
    }
    if (nq < r.quoteMinH) {
      nq = r.quoteMinH;
      nc = total - nq;
    } else if (nq > r.quoteMaxH) {
      nq = r.quoteMaxH;
      nc = total - nq;
    }
    if (nq != _quoteHeight || nc != _contentHeight) {
      setState(() {
        _quoteHeight = nq;
        _contentHeight = nc;
      });
    }
  }

  Future<void> _export({required bool share}) async {
    final ShareCardContent? card = _card;
    if (card == null || _exporting) return;
    setState(() => _exporting = true);
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    try {
      final ExportFile file = _format == 'pdf'
          ? await buildShareCardPdf(card, _config)
          : await buildShareCardPng(card, _config);
      if (share) {
        await shareExportFile(file);
        messenger.hideCurrentSnackBar();
      } else {
        final String path = await saveExportFile(file);
        messenger.hideCurrentSnackBar();
        messenger.showSnackBar(
          SnackBar(
            duration: const Duration(seconds: 6),
            content: Text('已保存到：$path'),
          ),
        );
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
    if (mounted) setState(() => _exporting = false);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('预览与调整'),
        actions: <Widget>[
          TextButton(
            onPressed: _loading || _error != null || _exporting ? null : _reset,
            child: const Text('恢复默认'),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      '预览加载失败：$_error',
                      style: const TextStyle(color: kInkSoft),
                    ),
                  ),
                )
              : _buildBody(),
    );
  }

  Widget _buildBody() {
    final ShareCardContent card = _card!;
    final ShareCardRanges ranges = _ranges!;
    final ShareCardLayout layout = computeShareCardLayout(card, _config);
    return Column(
      children: <Widget>[
        Expanded(child: _preview(layout)),
        _controls(card, ranges, layout),
      ],
    );
  }

  Widget _preview(ShareCardLayout layout) {
    return Container(
      width: double.infinity,
      color: kPaperDeep.withValues(alpha: 0.35),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
        child: Center(
          child: LayoutBuilder(
            builder: (BuildContext ctx, BoxConstraints c) {
              final double scale =
                  math.min(1.0, (c.maxWidth - 4) / layout.width);
              final double w = layout.width * scale;
              final double h = layout.height * scale;
              final double? dividerLogical = layout.dividerY;
              return SizedBox(
                width: w,
                height: h,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: <Widget>[
                    Positioned.fill(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          boxShadow: <BoxShadow>[
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.14),
                              blurRadius: 14,
                              offset: const Offset(0, 5),
                            ),
                          ],
                        ),
                        child: CustomPaint(
                          painter: _ShareCardPainter(layout: layout),
                        ),
                      ),
                    ),
                    if (dividerLogical != null)
                      Positioned(
                        left: 0,
                        right: 0,
                        top: dividerLogical * scale - 18,
                        child: Center(
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onVerticalDragUpdate: (DragUpdateDetails d) =>
                                _onDividerDrag(d.delta.dy / scale),
                            child: Container(
                              height: 34,
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 12),
                              decoration: BoxDecoration(
                                color: kJade.withValues(alpha: 0.92),
                                borderRadius: BorderRadius.circular(17),
                                boxShadow: <BoxShadow>[
                                  BoxShadow(
                                    color: Colors.black.withValues(alpha: 0.18),
                                    blurRadius: 6,
                                    offset: const Offset(0, 2),
                                  ),
                                ],
                              ),
                              child: const Row(
                                mainAxisSize: MainAxisSize.min,
                                children: <Widget>[
                                  Icon(
                                    Icons.unfold_more,
                                    size: 15,
                                    color: kPaper,
                                  ),
                                  SizedBox(width: 4),
                                  Text(
                                    '拖动调整上下高度',
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: kPaper,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _controls(
    ShareCardContent card,
    ShareCardRanges r,
    ShareCardLayout layout,
  ) {
    final double quoteActual = layout.quote?.actualFont ?? _quoteFont;
    final double contentActual = layout.content?.actualFont ?? _contentFont;
    final double quoteMax = math.max(r.quoteMaxH, r.quoteMinH + 1);
    final double contentMax = math.max(r.contentMaxH, r.contentMinH + 1);
    return Container(
      decoration: BoxDecoration(
        color: kPaper,
        border: const Border(top: BorderSide(color: kPaperDeep)),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.06),
            blurRadius: 8,
            offset: const Offset(0, -2),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Row(
                children: <Widget>[
                  const Text(
                    '导出格式',
                    style: TextStyle(fontSize: 12, color: kInkSoft),
                  ),
                  const SizedBox(width: 8),
                  _formatChip('png', '图片 PNG'),
                  const SizedBox(width: 6),
                  _formatChip('pdf', 'PDF 文档'),
                  const Spacer(),
                  if (r.hasQuote && r.hasContent)
                    const Text(
                      '文字自动适配不裁剪',
                      style: TextStyle(fontSize: 10.5, color: kInkSoft),
                    ),
                ],
              ),
              const SizedBox(height: 2),
              _sliderRow(
                label: '原文高度',
                value: _quoteHeight.clamp(r.quoteMinH, quoteMax),
                min: r.quoteMinH,
                max: quoteMax,
                enabled: r.hasQuote && !_exporting,
                display: _quoteHeight.round().toString(),
                color: kCinnabar,
                onChanged: (double v) => setState(() => _quoteHeight = v),
              ),
              _sliderRow(
                label: '原文字号',
                value: _quoteFont
                    .clamp(ShareCardRanges.quoteMinFont,
                        ShareCardRanges.quoteMaxFont)
                    .toDouble(),
                min: ShareCardRanges.quoteMinFont,
                max: ShareCardRanges.quoteMaxFont,
                divisions: 23,
                enabled: r.hasQuote && !_exporting,
                display: _fontDisplay(_quoteFont, quoteActual),
                color: kCinnabar,
                onChanged: _setQuoteFont,
              ),
              _sliderRow(
                label: '内容高度',
                value: _contentHeight.clamp(r.contentMinH, contentMax),
                min: r.contentMinH,
                max: contentMax,
                enabled: r.hasContent && !_exporting,
                display: _contentHeight.round().toString(),
                color: kJade,
                onChanged: (double v) => setState(() => _contentHeight = v),
              ),
              _sliderRow(
                label: '内容字号',
                value: _contentFont
                    .clamp(ShareCardRanges.contentMinFont,
                        ShareCardRanges.contentMaxFont)
                    .toDouble(),
                min: ShareCardRanges.contentMinFont,
                max: ShareCardRanges.contentMaxFont,
                divisions: 38,
                enabled: r.hasContent && r.contentFontEnabled && !_exporting,
                display: r.hasContent && r.contentFontEnabled
                    ? _fontDisplay(_contentFont, contentActual)
                    : '手写/图片按比例',
                color: kJade,
                onChanged: _setContentFont,
              ),
              const SizedBox(height: 6),
              Row(
                children: <Widget>[
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 11),
                      ),
                      icon: const Icon(Icons.download_outlined, size: 17),
                      label: Text(
                        _format == 'png' ? '保存图片到本地' : '保存 PDF 到本地',
                        maxLines: 1,
                        softWrap: false,
                        style: const TextStyle(fontSize: 13),
                      ),
                      onPressed:
                          _exporting ? null : () => _export(share: false),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: kJade,
                        padding: const EdgeInsets.symmetric(vertical: 11),
                      ),
                      icon: _exporting
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: kPaper,
                              ),
                            )
                          : const Icon(Icons.share_outlined, size: 17),
                      label: Text(
                        _exporting
                            ? '正在生成…'
                            : (_format == 'png' ? '分享图片' : '分享 PDF'),
                        maxLines: 1,
                        softWrap: false,
                        style: const TextStyle(fontSize: 13),
                      ),
                      onPressed: _exporting ? null : () => _export(share: true),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _formatChip(String value, String label) {
    final bool selected = _format == value;
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      showCheckmark: false,
      visualDensity: VisualDensity.compact,
      padding: const EdgeInsets.symmetric(horizontal: 2),
      labelStyle: TextStyle(
        fontSize: 12,
        color: selected ? kPaper : kInkSoft,
      ),
      selectedColor: kJade,
      backgroundColor: kPaperDeep.withValues(alpha: 0.55),
      side: BorderSide.none,
      onSelected:
          _exporting ? null : (_) => setState(() => _format = value),
    );
  }

  String _fontDisplay(double desired, double actual) {
    if (actual < desired - 0.5) {
      return '${actual.toStringAsFixed(1)} 已适配';
    }
    return desired.round().toString();
  }

  Widget _sliderRow({
    required String label,
    required double value,
    required double min,
    required double max,
    required bool enabled,
    required String display,
    required Color color,
    required ValueChanged<double> onChanged,
    int? divisions,
  }) {
    final double safeMin = min;
    final double safeMax = math.max(max, safeMin + 0.01);
    final double safeValue = value.clamp(safeMin, safeMax);
    return SizedBox(
      height: 34,
      child: Row(
        children: <Widget>[
          SizedBox(
            width: 56,
            child: Text(
              label,
              style: TextStyle(
                fontSize: 12,
                color: enabled ? kInkSoft : kInkSoft.withValues(alpha: 0.42),
              ),
            ),
          ),
          Expanded(
            child: SliderTheme(
              data: SliderThemeData(
                trackHeight: 2.5,
                thumbShape:
                    const RoundSliderThumbShape(enabledThumbRadius: 6),
                overlayShape:
                    const RoundSliderOverlayShape(overlayRadius: 12),
                activeTrackColor: color,
                inactiveTrackColor: kPaperDeep,
                thumbColor: color,
                disabledActiveTrackColor: kPaperDeep,
                disabledInactiveTrackColor:
                    kPaperDeep.withValues(alpha: 0.55),
                disabledThumbColor: kInkSoft.withValues(alpha: 0.35),
              ),
              child: Slider(
                value: safeValue,
                min: safeMin,
                max: safeMax,
                divisions: divisions,
                onChanged: enabled ? onChanged : null,
              ),
            ),
          ),
          SizedBox(
            width: 92,
            child: Text(
              display,
              textAlign: TextAlign.right,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11,
                color: enabled ? kInk : kInkSoft.withValues(alpha: 0.5),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ShareCardPainter extends CustomPainter {
  const _ShareCardPainter({required this.layout});

  final ShareCardLayout layout;

  @override
  void paint(Canvas canvas, Size size) {
    final double scale = size.width / layout.width;
    canvas.save();
    canvas.scale(scale);
    canvas.drawRect(
      Rect.fromLTWH(0, 0, layout.width, layout.height),
      Paint()..color = kPaper,
    );
    layout.paint(canvas);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _ShareCardPainter old) =>
      old.layout != layout;
}
