import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../theme.dart';
import 'note_export.dart' show ExportFile, strokeToPath;
import 'notes_store.dart';

/// 分享卡片逻辑宽度（PNG 按 3 倍导出为 2280px）。
const double kShareCardWidth = 760;
const double kShareCardPad = 34;
const double kShareBlockGap = 16;

const double _kQuotePadTop = 12;
const double _kQuotePadBottom = 12;
const double _kQuotePadLeft = 22;
const double _kQuotePadRight = 16;
const double _kContentPadV = 14;
const double _kContentPadLeft = 26;
const double _kContentPadRight = 18;

/// 分享卡片中的图片资源（已解码，可同时用于预览与导出）。
class ShareImageAsset {
  const ShareImageAsset({
    required this.path,
    required this.width,
    required this.height,
    required this.image,
  });

  final String path;
  final double width;
  final double height;
  final ui.Image? image;

  double get aspect => (width <= 0 || height <= 0) ? 1 : width / height;
}

/// 分享卡片内容：上面原文，下面批注/手写/图片/链接/引用等混合内容。
class ShareCardContent {
  ShareCardContent({
    required this.bookTitle,
    required this.sectionTitle,
    required this.quote,
    required this.title,
    required this.text,
    required this.strokes,
    required this.inkW,
    required this.inkH,
    required this.images,
    required this.links,
    required this.refs,
    required this.time,
    this.exportLabel = '笔记',
  });

  /// 导出文件名前缀（笔记 / 批注）。
  final String exportLabel;

  final String bookTitle;
  final String sectionTitle;
  final String quote;
  final String title;
  final String text;
  final List<NoteStroke> strokes;
  final double inkW;
  final double inkH;
  final List<ShareImageAsset> images;
  final List<NoteLink> links;
  final List<String> refs;
  final DateTime time;

  bool get hasQuote => quote.trim().isNotEmpty;
  bool get hasInk => strokes.isNotEmpty;

  /// 是否有文字类内容（标题、正文、链接、引用）；决定底部字号是否可调。
  bool get hasContentText =>
      title.trim().isNotEmpty ||
      text.trim().isNotEmpty ||
      links.isNotEmpty ||
      refs.isNotEmpty;

  bool get hasMedia => hasInk || images.isNotEmpty;
  bool get hasContent => hasContentText || hasMedia;
}

/// 从一条笔记构建分享卡片数据（并解码其中图片）。
Future<ShareCardContent> loadShareCardFromNote(Note note) async {
  final List<ShareImageAsset> assets = <ShareImageAsset>[];
  for (final String path in note.images) {
    try {
      final File file = File(path);
      if (!file.existsSync()) continue;
      final ui.Codec codec =
          await ui.instantiateImageCodec(file.readAsBytesSync());
      final ui.FrameInfo frame = await codec.getNextFrame();
      final ui.Image image = frame.image;
      assets.add(ShareImageAsset(
        path: path,
        width: image.width.toDouble(),
        height: image.height.toDouble(),
        image: image,
      ));
      codec.dispose();
    } catch (_) {
      // 图片损坏或缺失时跳过
    }
  }
  return ShareCardContent(
    bookTitle: note.bookTitle,
    sectionTitle: note.sectionTitle,
    quote: note.quote,
    title: note.title,
    text: note.text,
    strokes: List<NoteStroke>.from(note.strokes),
    inkW: note.inkW,
    inkH: note.inkH,
    images: assets,
    links: List<NoteLink>.from(note.links),
    refs: List<String>.from(note.refs),
    time: note.updatedAt,
  );
}

/// 从一条批注（TextMark）构建分享卡片数据。
ShareCardContent shareCardFromMark(TextMark mark) {
  return ShareCardContent(
    bookTitle: mark.bookTitle,
    sectionTitle: mark.sectionTitle,
    quote: mark.quote,
    title: '',
    text: mark.comment,
    strokes: const <NoteStroke>[],
    inkW: 1,
    inkH: 1,
    images: const <ShareImageAsset>[],
    links: const <NoteLink>[],
    refs: const <String>[],
    time: mark.updatedAt,
    exportLabel: '批注',
  );
}

/// 用户可调的布局参数：上下两块区域高度 + 上下独立字号（期望值，文字会按区域自动适配不裁剪）。
class ShareLayoutConfig {
  const ShareLayoutConfig({
    required this.quoteHeight,
    required this.contentHeight,
    required this.quoteFont,
    required this.contentFont,
  });

  final double quoteHeight;
  final double contentHeight;
  final double quoteFont;
  final double contentFont;

  ShareLayoutConfig copyWith({
    double? quoteHeight,
    double? contentHeight,
    double? quoteFont,
    double? contentFont,
  }) {
    return ShareLayoutConfig(
      quoteHeight: quoteHeight ?? this.quoteHeight,
      contentHeight: contentHeight ?? this.contentHeight,
      quoteFont: quoteFont ?? this.quoteFont,
      contentFont: contentFont ?? this.contentFont,
    );
  }
}

/// 区域高度与字号的可用范围 / 默认值，按内容自动计算。
class ShareCardRanges {
  const ShareCardRanges({
    required this.hasQuote,
    required this.hasContent,
    required this.contentFontEnabled,
    required this.quoteMinH,
    required this.quoteMaxH,
    required this.quoteDefaultH,
    required this.contentMinH,
    required this.contentMaxH,
    required this.contentDefaultH,
  });

  final bool hasQuote;
  final bool hasContent;
  final bool contentFontEnabled;
  final double quoteMinH;
  final double quoteMaxH;
  final double quoteDefaultH;
  final double contentMinH;
  final double contentMaxH;
  final double contentDefaultH;

  static const double quoteMinFont = 9;
  static const double quoteMaxFont = 32;
  static const double quoteDefaultFont = 14;
  static const double contentMinFont = 10;
  static const double contentMaxFont = 48;
  static const double contentDefaultFont = 30;

  ShareLayoutConfig get defaultConfig => ShareLayoutConfig(
        quoteHeight: quoteDefaultH,
        contentHeight: contentDefaultH,
        quoteFont: quoteDefaultFont,
        contentFont: contentDefaultFont,
      );

  /// 按当前字号动态计算高度范围：
  /// - 最小高度随当前字号变化（字号调小后可继续压缩区域，把空白让给另一块）；
  /// - 最大高度至少能容纳当前字号并留出扩展余量；
  /// - 默认高度仍按默认字号（原文 14 / 内容 30）计算，用于恢复默认。
  static ShareCardRanges compute(
    ShareCardContent card, {
    double quoteFont = quoteDefaultFont,
    double contentFont = contentDefaultFont,
  }) {
    const double blockW = kShareCardWidth - kShareCardPad * 2;
    const double qInnerW = blockW - _kQuotePadLeft - _kQuotePadRight;
    const double cInnerW = blockW - _kContentPadLeft - _kContentPadRight;
    final bool hasQuote = card.hasQuote;
    final bool hasContent = card.hasContent;
    final double curQuoteFont =
        quoteFont.clamp(quoteMinFont, quoteMaxFont).toDouble();
    final double curContentFont =
        contentFont.clamp(contentMinFont, contentMaxFont).toDouble();

    double quoteMinH = 80;
    double quoteDefaultH = 80;
    double quoteMaxH = 80;
    if (hasQuote) {
      quoteMinH = _quoteTextHeight(card.quote, curQuoteFont, qInnerW) +
          _kQuotePadTop +
          _kQuotePadBottom;
      final double quoteDefaultNatural =
          _quoteTextHeight(card.quote, quoteDefaultFont, qInnerW) +
              _kQuotePadTop +
              _kQuotePadBottom;
      quoteDefaultH = math.max(quoteMinH,
          math.min(quoteDefaultNatural, math.max(960.0, quoteMinH)));
      quoteMaxH = math.max(quoteDefaultH * 2.0, quoteMinH + 160.0);
    }

    double contentMinH = 120;
    double contentDefaultH = 120;
    double contentMaxH = 120;
    if (hasContent) {
      final bool fontEnabled = card.hasContentText;
      if (fontEnabled) {
        final _ContentMeasure textOnly = _measureContent(
          card,
          const <ShareImageAsset>[],
          cInnerW,
          curContentFont,
          1.0,
          1.0,
          includeMedia: false,
        );
        // 图文混排时预留正文与媒体之间的固定间距，保证最小高度下文字不被压缩
        final double textNeeded =
            textOnly.height + (card.hasMedia ? 12.0 : 0.0);
        contentMinH = math.max(48.0, textNeeded + _kContentPadV * 2);
      } else {
        contentMinH = 72.0;
      }
      final _ContentMeasure nat = _measureContent(
        card,
        card.images,
        cInnerW,
        contentDefaultFont,
        1.0,
        1.0,
      );
      final double contentDefaultNatural = nat.height + _kContentPadV * 2;
      contentDefaultH = math.max(contentMinH,
          math.min(contentDefaultNatural, math.max(1680.0, contentMinH)));
      contentMaxH = math.max(contentDefaultH * 1.8, contentMinH + 220.0);
    }

    return ShareCardRanges(
      hasQuote: hasQuote,
      hasContent: hasContent,
      contentFontEnabled: card.hasContentText,
      quoteMinH: quoteMinH,
      quoteMaxH: quoteMaxH,
      quoteDefaultH: quoteDefaultH,
      contentMinH: contentMinH,
      contentMaxH: contentMaxH,
      contentDefaultH: contentDefaultH,
    );
  }
}

double _quoteTextHeight(String quote, double font, double maxWidth) {
  final TextPainter tp = _tp(
    '「${quote.trim()}」',
    TextStyle(
      fontFamily: kSerifFamily,
      fontSize: font,
      height: 1.7,
      color: kInkSoft,
    ),
    maxWidth,
  );
  return tp.height;
}

TextPainter _tp(
  String text,
  TextStyle style,
  double maxWidth, {
  int? maxLines,
  String? ellipsis,
}) {
  return TextPainter(
    text: TextSpan(text: text, style: style),
    textDirection: TextDirection.ltr,
    maxLines: maxLines,
    ellipsis: ellipsis,
  )..layout(maxWidth: maxWidth);
}

enum ShareItemKind { title, text, ink, images, link, ref }

class ShareContentItem {
  ShareContentItem({
    required this.kind,
    this.textPainter,
    this.textOffset,
    this.bgRect,
    this.bgColor,
    this.leftBarColor,
    this.inkRect,
    this.imageRects,
  });

  final ShareItemKind kind;
  final TextPainter? textPainter;
  final Offset? textOffset;
  final Rect? bgRect;
  final Color? bgColor;
  final Color? leftBarColor;
  final Rect? inkRect;
  final List<Rect>? imageRects;
}

class _ContentMeasure {
  _ContentMeasure({
    required this.height,
    required this.items,
    required this.bodyFont,
  });

  final double height;
  final List<ShareContentItem> items;
  final double bodyFont;
}

/// 底部内容块测量：所有元素纵向排列。
/// - [kText] 只缩放文字类元素（字号、内边距、文字间距），由字号滑块/自动适配控制；
/// - [kMedia] 只缩放手写与图片（宽高同步等比缩放），由区域高度与媒体预算控制；
/// 两者独立，调整字号不会改变图片/手写大小，保证图文混排不裁剪。
_ContentMeasure _measureContent(
  ShareCardContent card,
  List<ShareImageAsset> images,
  double innerW,
  double desiredFont,
  double kText,
  double kMedia, {
  bool includeText = true,
  bool includeMedia = true,
}) {
  final List<ShareContentItem> items = <ShareContentItem>[];
  final double bodyFont = desiredFont * kText;
  final double gapText = math.max(3.0, 12.0 * kText);
  const double gapMedia = 12.0;
  double y = 0;
  bool first = true;

  void addGap(double g) {
    if (!first) y += g;
    first = false;
  }

  // 标题
  if (includeText && card.title.trim().isNotEmpty) {
    addGap(gapText);
    final TextPainter tp = _tp(
      card.title.trim(),
      TextStyle(
        fontFamily: kSerifFamily,
        fontSize: bodyFont * 0.72,
        fontWeight: FontWeight.w700,
        height: 1.35,
        color: kInk,
      ),
      innerW,
    );
    items.add(ShareContentItem(
      kind: ShareItemKind.title,
      textPainter: tp,
      textOffset: Offset(0, y),
    ));
    y += tp.height;
  }

  // 正文（手写字体）
  if (includeText && card.text.trim().isNotEmpty) {
    addGap(gapText);
    final TextPainter tp = _tp(
      card.text.trim(),
      TextStyle(
        fontFamily: 'NoteHand',
        fontSize: bodyFont,
        height: 1.75,
        color: kInk,
      ),
      innerW,
    );
    items.add(ShareContentItem(
      kind: ShareItemKind.text,
      textPainter: tp,
      textOffset: Offset(0, y),
    ));
    y += tp.height;
  }

  // 手写画布：按原始宽高比等比缩放（宽度也随比例缩放，不拉伸变形）
  if (includeMedia && card.strokes.isNotEmpty) {
    addGap(gapMedia);
    final double ratio =
        (card.inkW > 0 && card.inkH > 0) ? card.inkH / card.inkW : 1.4;
    final double w = innerW * kMedia;
    final double h = innerW * ratio * kMedia;
    final double x = (innerW - w) / 2;
    items.add(ShareContentItem(
      kind: ShareItemKind.ink,
      inkRect: Rect.fromLTWH(x, y, w, h),
    ));
    y += h;
  }

  // 图片：两列网格，整组等比缩放
  if (includeMedia && images.isNotEmpty) {
    addGap(gapMedia);
    const double baseGap = 10.0;
    final int cols = images.length == 1 ? 1 : 2;
    final double baseCellW = (innerW - baseGap * (cols - 1)) / cols;
    final List<double> baseHeights = images
        .map((ShareImageAsset a) =>
            baseCellW / a.aspect.clamp(0.18, 8.0).toDouble())
        .toList();
    final int rows = (images.length + cols - 1) ~/ cols;
    final List<double> rowHeights = List<double>.filled(rows, 0);
    for (int i = 0; i < images.length; i++) {
      final int r = i ~/ cols;
      if (baseHeights[i] > rowHeights[r]) rowHeights[r] = baseHeights[i];
    }
    double totalBaseH = baseGap * (rows - 1);
    for (final double rh in rowHeights) {
      totalBaseH += rh;
    }
    final double groupW = innerW * kMedia;
    final double xOff = (innerW - groupW) / 2;
    final List<Rect> rects = <Rect>[];
    double ry = y;
    for (int r = 0; r < rows; r++) {
      final int start = r * cols;
      final int count = math.min(cols, images.length - start);
      final double rowBaseW = count * baseCellW + (count - 1) * baseGap;
      final double rowStartBase = (innerW - rowBaseW) / 2;
      for (int c = 0; c < count; c++) {
        final int i = start + c;
        final double ch = baseHeights[i] * kMedia;
        final double cx =
            xOff + (rowStartBase + c * (baseCellW + baseGap)) * kMedia;
        final double cy = ry + (rowHeights[r] * kMedia - ch) / 2;
        rects.add(Rect.fromLTWH(cx, cy, baseCellW * kMedia, ch));
      }
      ry += rowHeights[r] * kMedia + baseGap * kMedia;
    }
    final double groupH = totalBaseH * kMedia;
    items.add(ShareContentItem(
      kind: ShareItemKind.images,
      imageRects: rects,
      inkRect: Rect.fromLTWH(xOff, y, groupW, groupH),
    ));
    y += groupH;
  }

  // 外部链接
  if (includeText && card.links.isNotEmpty) {
    for (final NoteLink link in card.links) {
      addGap(gapText);
      final double padH = math.max(3.0, 9.0 * kText);
      final double padV = math.max(2.5, 6.0 * kText);
      final String title = link.title.trim();
      final String url = link.url.trim();
      final String label = title.isEmpty || title == url
          ? '链接：$url'
          : '链接：$title  $url';
      final TextPainter tp = _tp(
        label,
        TextStyle(
          fontFamily: kSerifFamily,
          fontSize: bodyFont * 0.52,
          height: 1.45,
          color: kJade,
        ),
        innerW - padH * 2 - 6,
      );
      final double h = tp.height + padV * 2;
      items.add(ShareContentItem(
        kind: ShareItemKind.link,
        textPainter: tp,
        textOffset: Offset(padH + 4, y + padV),
        bgRect: Rect.fromLTWH(0, y, innerW, h),
        bgColor: kPaperDeep.withValues(alpha: 0.45),
      ));
      y += h;
    }
  }

  // 引用资料
  if (includeText && card.refs.isNotEmpty) {
    for (final String ref in card.refs) {
      addGap(gapText);
      final double padH = math.max(4.0, 11.0 * kText);
      final double padV = math.max(3.0, 7.0 * kText);
      final TextPainter tp = _tp(
        '引用：${ref.trim()}',
        TextStyle(
          fontFamily: kSerifFamily,
          fontSize: bodyFont * 0.56,
          height: 1.55,
          color: kInkSoft,
        ),
        innerW - padH * 2 - 6,
      );
      final double h = tp.height + padV * 2;
      items.add(ShareContentItem(
        kind: ShareItemKind.ref,
        textPainter: tp,
        textOffset: Offset(padH + 6, y + padV),
        bgRect: Rect.fromLTWH(0, y, innerW, h),
        bgColor: kPaperDeep.withValues(alpha: 0.45),
        leftBarColor: kCinnabar.withValues(alpha: 0.6),
      ));
      y += h;
    }
  }

  return _ContentMeasure(height: y, items: items, bodyFont: bodyFont);
}

class ShareQuoteLayout {
  ShareQuoteLayout({
    required this.rect,
    required this.inner,
    required this.textPainter,
    required this.actualFont,
    required this.requestedFont,
  });

  final Rect rect;
  final Rect inner;
  final TextPainter textPainter;
  final double actualFont;
  final double requestedFont;
}

class ShareContentLayout {
  ShareContentLayout({
    required this.inner,
    required this.items,
    required this.fit,
    required this.actualFont,
    required this.requestedFont,
    required this.usedHeight,
  });

  final Rect inner;
  final List<ShareContentItem> items;
  final double fit;
  final double actualFont;
  final double requestedFont;
  final double usedHeight;
}

/// 卡片完整布局结果：可直接绘制到 Canvas（预览 / PNG / PDF）。
class ShareCardLayout {
  ShareCardLayout({
    required this.width,
    required this.height,
    required this.header,
    required this.headerLineY,
    required this.quote,
    required this.content,
    required this.footer,
    required this.footerY,
  });

  final double width;
  final double height;
  final TextPainter header;
  final double headerLineY;
  final ShareQuoteLayout? quote;
  final ShareContentLayout? content;
  final TextPainter footer;
  final double footerY;

  /// 原文块与内容块之间的分隔线纵坐标（无原文时为 null）。
  double? get dividerY {
    if (quote == null || content == null) return null;
    return (quote!.rect.bottom + content!.inner.top - _kContentPadV) / 2;
  }

  void paint(ui.Canvas canvas) {
    const double pad = kShareCardPad;

    // 顶部书名 / 篇名
    header.paint(canvas, ui.Offset(pad, pad));
    canvas.drawLine(
      ui.Offset(pad, headerLineY),
      ui.Offset(width - pad, headerLineY),
      ui.Paint()
        ..color = kCinnabar
        ..strokeWidth = 1.6,
    );

    // 原文块
    final ShareQuoteLayout? q = quote;
    if (q != null) {
      final ui.RRect rr = ui.RRect.fromRectAndRadius(
        q.rect,
        const ui.Radius.circular(6),
      );
      canvas.drawRRect(rr, ui.Paint()..color = const Color(0xFFFBF6EA));
      canvas.drawLine(
        ui.Offset(q.rect.left + 12, q.rect.top + 10),
        ui.Offset(q.rect.left + 12, q.rect.bottom - 10),
        ui.Paint()
          ..color = kCinnabar.withValues(alpha: 0.55)
          ..strokeWidth = 2.5,
      );
      canvas.save();
      canvas.clipRect(q.inner);
      q.textPainter.paint(canvas, q.inner.topLeft);
      canvas.restore();
    }

    // 内容块
    final ShareContentLayout? c = content;
    if (c != null) {
      // 块外框：inner 向左 26、右 18、上下 14 即整块区域
      final Rect blockRect = Rect.fromLTRB(
        c.inner.left - _kContentPadLeft,
        c.inner.top - _kContentPadV,
        c.inner.right + _kContentPadRight,
        c.inner.bottom + _kContentPadV,
      );
      final ui.RRect blockRr = ui.RRect.fromRectAndRadius(
        blockRect,
        const ui.Radius.circular(6),
      );
      canvas.drawRRect(blockRr, ui.Paint()..color = const Color(0xFFFBF6EA));
      canvas.drawRRect(
        blockRr,
        ui.Paint()
          ..color = kPaperDeep
          ..style = ui.PaintingStyle.stroke
          ..strokeWidth = 1.2,
      );
      canvas.drawLine(
        ui.Offset(blockRect.left + 12, blockRect.top + 12),
        ui.Offset(blockRect.left + 12, blockRect.bottom - 12),
        ui.Paint()
          ..color = kCinnabar
          ..strokeWidth = 2.5,
      );
      _paintContent(canvas, c);
    }

    // 底部时间
    footer.paint(canvas, ui.Offset(pad, footerY));
  }

  void _paintContent(ui.Canvas canvas, ShareContentLayout c) {
    canvas.save();
    canvas.translate(c.inner.left, c.inner.top);
    canvas.clipRect(ui.Rect.fromLTWH(0, 0, c.inner.width, c.inner.height));

    for (final ShareContentItem item in c.items) {
      switch (item.kind) {
        case ShareItemKind.title:
        case ShareItemKind.text:
          item.textPainter?.paint(canvas, item.textOffset ?? ui.Offset.zero);
        case ShareItemKind.link:
        case ShareItemKind.ref:
          final Rect? bg = item.bgRect;
          if (bg != null) {
            final ui.RRect rr = ui.RRect.fromRectAndRadius(
              bg,
              const ui.Radius.circular(4),
            );
            if (item.bgColor != null) {
              canvas.drawRRect(rr, ui.Paint()..color = item.bgColor!);
            }
            if (item.leftBarColor != null) {
              canvas.drawRect(
                Rect.fromLTWH(bg.left, bg.top, 2.2, bg.height),
                ui.Paint()..color = item.leftBarColor!,
              );
            }
          }
          item.textPainter?.paint(canvas, item.textOffset ?? ui.Offset.zero);
        case ShareItemKind.ink:
          final Rect? r = item.inkRect;
          if (r != null && r.width > 1 && r.height > 1) {
            _paintInk(canvas, r);
          }
        case ShareItemKind.images:
          final List<Rect>? rects = item.imageRects;
          if (rects != null) {
            for (int i = 0; i < rects.length; i++) {
              if (i >= cardImages.length) break;
              final ShareImageAsset asset = cardImages[i];
              final ui.Image? img = asset.image;
              if (img == null) continue;
              final Rect dst = rects[i];
              final ui.RRect rr = ui.RRect.fromRectAndRadius(
                dst,
                ui.Radius.circular(math.min(5, dst.width / 2)),
              );
              canvas.save();
              canvas.clipRRect(rr);
              canvas.drawRRect(rr, ui.Paint()..color = const Color(0xFFFBF6EA));
              final Size srcSize = Size(asset.width, asset.height);
              final FittedSizes fits =
                  applyBoxFit(BoxFit.contain, srcSize, dst.size);
              final Rect srcRect = Alignment.center
                  .inscribe(fits.source, Offset.zero & srcSize);
              final Rect dstRect =
                  Alignment.center.inscribe(fits.destination, dst);
              canvas.drawImageRect(
                img,
                srcRect,
                dstRect,
                ui.Paint()
                  ..filterQuality = ui.FilterQuality.high
                  ..isAntiAlias = true,
              );
              canvas.restore();
              canvas.drawRRect(
                rr,
                ui.Paint()
                  ..color = kPaperDeep
                  ..style = ui.PaintingStyle.stroke
                  ..strokeWidth = 0.8,
              );
            }
          }
      }
    }
    canvas.restore();
  }

  /// 绘制手写纸面与笔画（等比缩放到给定区域）。
  void _paintInk(ui.Canvas canvas, Rect r) {
    final ui.RRect clipRr =
        ui.RRect.fromRectAndRadius(r, const ui.Radius.circular(4));
    canvas.save();
    canvas.clipRRect(clipRr);
    canvas.drawRRect(clipRr, ui.Paint()..color = const Color(0xFFFBF6EA));
    final double logicalW = inkSourceW > 1 ? inkSourceW : 360.0;
    final double stepY = r.width * 44 / logicalW;
    if (stepY > 4) {
      final ui.Paint linePaint = ui.Paint()
        ..color = kInkSoft.withValues(alpha: 0.16)
        ..strokeWidth = 1;
      for (double ly = stepY; ly < r.height; ly += stepY) {
        canvas.drawLine(
          ui.Offset(r.left, r.top + ly),
          ui.Offset(r.right, r.top + ly),
          linePaint,
        );
      }
    }
    final double mx = r.width * 56 / logicalW;
    if (mx > 0 && mx < r.width) {
      canvas.drawLine(
        ui.Offset(r.left + mx, r.top),
        ui.Offset(r.left + mx, r.bottom),
        ui.Paint()
          ..color = kCinnabar.withValues(alpha: 0.2)
          ..strokeWidth = 1.2,
      );
    }
    canvas.drawRRect(
      clipRr,
      ui.Paint()
        ..color = kPaperDeep
        ..style = ui.PaintingStyle.stroke
        ..strokeWidth = 1.2,
    );
    for (final NoteStroke s in inkStrokes) {
      canvas.drawPath(
        strokeToPath(s, r.width, r.height).shift(r.topLeft),
        ui.Paint()
          ..color = Color(s.color)
          ..style = ui.PaintingStyle.stroke
          ..strokeWidth = s.width * r.width
          ..strokeCap = ui.StrokeCap.round
          ..strokeJoin = ui.StrokeJoin.round,
      );
    }
    canvas.restore();
  }

  // 由 computeShareCardLayout 注入，供手写/图片绘制使用
  List<NoteStroke> inkStrokes = const <NoteStroke>[];
  double inkSourceW = 360;
  List<ShareImageAsset> cardImages = const <ShareImageAsset>[];
}

/// 计算完整卡片布局（手写/图片等比缩放，文字自动取最大可容纳字号）。
ShareCardLayout computeShareCardLayout(
  ShareCardContent card,
  ShareLayoutConfig config,
) {
  const double w = kShareCardWidth;
  const double pad = kShareCardPad;
  const double blockW = w - pad * 2;

  final TextPainter header = _tp(
    '《${card.bookTitle}》 · ${card.sectionTitle}',
    const TextStyle(
      fontFamily: kSerifFamily,
      fontSize: 15,
      color: kInkSoft,
      letterSpacing: 1,
      height: 1.45,
    ),
    blockW,
    maxLines: 2,
    ellipsis: '…',
  );

  double y = pad + header.height + 10;
  final double headerLineY = y;
  y += 12;

  ShareQuoteLayout? quoteLayout;
  if (card.hasQuote) {
    final double qh = math.max(config.quoteHeight, 40);
    final Rect qRect = Rect.fromLTWH(pad, y, blockW, qh);
    final Rect qInner = Rect.fromLTWH(
      pad + _kQuotePadLeft,
      y + _kQuotePadTop,
      blockW - _kQuotePadLeft - _kQuotePadRight,
      math.max(1, qh - _kQuotePadTop - _kQuotePadBottom),
    );
    final String quoteText = '「${card.quote.trim()}」';
    final double desired = config.quoteFont.clamp(5.0, 80.0);
    double actual = desired;
    TextStyle quoteStyle(double f) => TextStyle(
          fontFamily: kSerifFamily,
          fontSize: f,
          height: 1.7,
          color: kInkSoft,
        );
    TextPainter tp = _tp(quoteText, quoteStyle(actual), qInner.width);
    if (tp.height > qInner.height) {
      double lo = 4.0;
      double hi = desired;
      for (int i = 0; i < 14; i++) {
        final double mid = (lo + hi) / 2;
        final TextPainter t = _tp(quoteText, quoteStyle(mid), qInner.width);
        if (t.height <= qInner.height) {
          lo = mid;
        } else {
          hi = mid;
        }
      }
      actual = lo;
      tp = _tp(quoteText, quoteStyle(actual), qInner.width);
    }
    quoteLayout = ShareQuoteLayout(
      rect: qRect,
      inner: qInner,
      textPainter: tp,
      actualFont: actual,
      requestedFont: desired,
    );
    y += qh + kShareBlockGap;
  }

  ShareContentLayout? contentLayout;
  if (card.hasContent) {
    final double ch = math.max(config.contentHeight, 40);
    final Rect cInner = Rect.fromLTWH(
      pad + _kContentPadLeft,
      y + _kContentPadV,
      blockW - _kContentPadLeft - _kContentPadRight,
      math.max(1, ch - _kContentPadV * 2),
    );
    final double desired = config.contentFont.clamp(5.0, 120.0);
    final bool hasMedia = card.hasInk || card.images.isNotEmpty;
    final bool hasText = card.hasContentText;

    // 1) 媒体（手写/图片）只随区域高度等比缩放，不受字号影响。
    double kMedia = 1.0;
    if (hasMedia) {
      final _ContentMeasure mediaOnly = _measureContent(
        card,
        card.images,
        cInner.width,
        desired,
        1.0,
        1.0,
        includeText: false,
      );
      if (mediaOnly.height > 0.01) {
        final double budget =
            hasText ? cInner.height * 0.5 : cInner.height;
        if (mediaOnly.height > budget) {
          kMedia = (budget / mediaOnly.height).clamp(0.02, 1.0);
        }
      }
    }

    // 2) 文字自动计算能放进剩余高度的最大字号（不裁剪）。
    double kText = 1.0;
    _ContentMeasure m = _measureContent(
      card,
      card.images,
      cInner.width,
      desired,
      1.0,
      kMedia,
    );
    if (m.height > cInner.height + 0.01) {
      double lo = 0.02;
      double hi = 1.0;
      for (int i = 0; i < 14; i++) {
        final double mid = (lo + hi) / 2;
        final _ContentMeasure mm = _measureContent(
          card,
          card.images,
          cInner.width,
          desired,
          mid,
          kMedia,
        );
        if (mm.height <= cInner.height) {
          lo = mid;
        } else {
          hi = mid;
        }
      }
      kText = lo;
      m = _measureContent(
        card,
        card.images,
        cInner.width,
        desired,
        kText,
        kMedia,
      );
    }
    contentLayout = ShareContentLayout(
      inner: cInner,
      items: m.items,
      fit: kText,
      actualFont: desired * kText,
      requestedFont: desired,
      usedHeight: m.height,
    );
    y += ch + kShareBlockGap;
  }

  final TextPainter footer = _tp(
    _fmtShareTime(card.time),
    TextStyle(fontSize: 11, color: kInkSoft.withValues(alpha: 0.8)),
    blockW,
  );
  final double footerY = y;
  final double totalH = footerY + footer.height + 24;

  final ShareCardLayout layout = ShareCardLayout(
    width: w,
    height: totalH,
    header: header,
    headerLineY: headerLineY,
    quote: quoteLayout,
    content: contentLayout,
    footer: footer,
    footerY: footerY,
  );
  layout.inkStrokes = card.strokes;
  layout.inkSourceW = card.inkW;
  layout.cardImages = card.images;
  return layout;
}

Future<Uint8List> _renderSharePngBytes(
  ShareCardLayout layout,
  double scale,
) async {
  final ui.PictureRecorder recorder = ui.PictureRecorder();
  final ui.Canvas canvas = ui.Canvas(recorder);
  canvas.scale(scale);
  canvas.drawPaint(ui.Paint()..color = kPaper);
  layout.paint(canvas);
  final ui.Picture picture = recorder.endRecording();
  final ui.Image image = await picture.toImage(
    (layout.width * scale).round(),
    (layout.height * scale).round(),
  );
  final ByteData? data =
      await image.toByteData(format: ui.ImageByteFormat.png);
  picture.dispose();
  image.dispose();
  if (data == null) throw Exception('PNG 编码失败');
  return data.buffer.asUint8List();
}

/// 把（已调整布局的）分享卡片渲染成 3 倍高清 PNG。
Future<ExportFile> buildShareCardPng(
  ShareCardContent card,
  ShareLayoutConfig config, {
  double scale = 3,
}) async {
  final ShareCardLayout layout = computeShareCardLayout(card, config);
  final Uint8List bytes = await _renderSharePngBytes(layout, scale);
  final String name = _safeShareName(
    '${card.exportLabel}_${card.bookTitle}_${card.sectionTitle}_${_stampShare(card.time)}.png',
  );
  return ExportFile(name: name, bytes: bytes, mime: 'image/png');
}

/// 把（已调整布局的）分享卡片导出为 PDF（按卡片比例生成单页，所见即所得）。
Future<ExportFile> buildShareCardPdf(
  ShareCardContent card,
  ShareLayoutConfig config, {
  String? fileName,
}) async {
  final ShareCardLayout layout = computeShareCardLayout(card, config);
  final Uint8List png = await _renderSharePngBytes(layout, 3);
  final pw.MemoryImage mem = pw.MemoryImage(png);
  final double pageW = PdfPageFormat.a4.width;
  final double pageH = pageW * layout.height / layout.width;
  final pw.Document doc = pw.Document();
  doc.addPage(
    pw.Page(
      pageFormat: PdfPageFormat(pageW, pageH),
      margin: pw.EdgeInsets.zero,
      build: (pw.Context ctx) => pw.Image(mem, fit: pw.BoxFit.fill),
    ),
  );
  final List<int> bytes = await doc.save();
  String base =
      (fileName ?? '${card.exportLabel}_${card.bookTitle}_${card.sectionTitle}')
          .trim();
  if (base.toLowerCase().endsWith('.pdf')) {
    base = base.substring(0, base.length - 4);
  }
  final String name =
      _safeShareName('${base}_${_stampShare(card.time)}.pdf');
  return ExportFile(
    name: name,
    bytes: Uint8List.fromList(bytes),
    mime: 'application/pdf',
  );
}

String _fmtShareTime(DateTime t) =>
    '${t.year}-${t.month.toString().padLeft(2, '0')}-${t.day.toString().padLeft(2, '0')} '
    '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

String _stampShare(DateTime t) =>
    '${t.year}${t.month.toString().padLeft(2, '0')}${t.day.toString().padLeft(2, '0')}_'
    '${t.hour.toString().padLeft(2, '0')}${t.minute.toString().padLeft(2, '0')}';

String _safeShareName(String name) =>
    name.replaceAll(RegExp(r'[\\/:*?"<>|\s]+'), '_');
