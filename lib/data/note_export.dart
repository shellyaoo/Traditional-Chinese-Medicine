import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:share_plus/share_plus.dart';

import '../theme.dart';
import 'notes_store.dart';

const double kExportWidth = 760; // 逻辑宽，PNG 按 scale 放大

/// 已生成、可保存或分享的导出文件。
class ExportFile {
  const ExportFile({
    required this.name,
    required this.bytes,
    required this.mime,
  });

  final String name;
  final Uint8List bytes;
  final String mime;
}

/// 笔画转路径（归一化坐标 → 目标像素区域，中点平滑）。
ui.Path strokeToPath(NoteStroke s, double w, double h) {
  final ui.Path path = ui.Path();
  final List<double> p = s.points;
  if (p.length < 2) return path;
  if (p.length == 2) {
    path.moveTo(p[0] * w, p[1] * h);
    path.lineTo(p[0] * w + 0.1, p[1] * h + 0.1);
    return path;
  }
  final double x0 = p[0] * w;
  final double y0 = p[1] * h;
  path.moveTo(x0, y0);
  for (int i = 2; i + 3 < p.length; i += 2) {
    final double x1 = p[i] * w;
    final double y1 = p[i + 1] * h;
    final double x2 = p[i + 2] * w;
    final double y2 = p[i + 3] * h;
    path.quadraticBezierTo(x1, y1, (x1 + x2) / 2, (y1 + y2) / 2);
  }
  final double lx = p[p.length - 2] * w;
  final double ly = p[p.length - 1] * h;
  path.lineTo(lx, ly);
  return path;
}

/// 笔画在画布中的包围盒（逻辑坐标，相对 inkW×inkH）。
ui.Rect strokesBounds(List<NoteStroke> strokes) {
  double minX = 1, minY = 1, maxX = 0, maxY = 0;
  bool any = false;
  for (final NoteStroke s in strokes) {
    for (int i = 0; i + 1 < s.points.length; i += 2) {
      final double x = s.points[i];
      final double y = s.points[i + 1];
      if (!any) {
        minX = maxX = x;
        minY = maxY = y;
        any = true;
      } else {
        minX = minX < x ? minX : x;
        minY = minY < y ? minY : y;
        maxX = maxX > x ? maxX : x;
        maxY = maxY > y ? maxY : y;
      }
    }
  }
  if (!any) return ui.Rect.fromLTWH(0, 0, 1, 1);
  return ui.Rect.fromLTWH(minX, minY, maxX - minX, maxY - minY);
}

TextPainter _layout(String text, TextStyle style, double maxWidth) {
  return TextPainter(
    text: TextSpan(text: text, style: style),
    textDirection: TextDirection.ltr,
  )..layout(maxWidth: maxWidth);
}

/// 把一条笔记渲染成高分辨率 PNG（3 倍 = 2280px 宽）。
Future<ExportFile> buildNotePng(Note note, {double scale = 3}) async {
  const double w = kExportWidth;
  const double pad = 34;
  final double inkW = w - pad * 2;

  final TextPainter header = _layout(
    '《${note.bookTitle}》 · ${note.sectionTitle}',
    const TextStyle(
      fontFamily: kSerifFamily,
      fontSize: 15,
      color: kInkSoft,
      letterSpacing: 1,
      height: 1.45,
    ),
    inkW,
  );

  final String quoteText = note.quote.trim();
  final TextPainter? quoteTp = quoteText.isEmpty
      ? null
      : _layout(
          '「$quoteText」',
          const TextStyle(
            fontFamily: kSerifFamily,
            fontSize: 14,
            height: 1.7,
            color: kInkSoft,
          ),
          inkW - 38,
        );

  TextPainter? bodyTp;
  if (!note.isInk && note.text.trim().isNotEmpty) {
    bodyTp = _layout(
      note.text.trim(),
      const TextStyle(
        fontFamily: 'NoteHand',
        fontSize: 30,
        height: 1.75,
        color: kInk,
      ),
      inkW - 44,
    );
  }

  double inkAreaH = 0;
  if (note.isInk && note.strokes.isNotEmpty) {
    inkAreaH = inkW * (note.inkH <= 0 ? 1.4 : note.inkH / note.inkW);
  }

  final TextPainter footer = _layout(
    _fmtTime(note.updatedAt),
    TextStyle(fontSize: 11, color: kInkSoft.withValues(alpha: 0.8)),
    inkW,
  );

  const double gap = 16;
  final double quoteAreaH = quoteTp == null ? 0 : quoteTp.height + 24;
  final double bodyAreaH = bodyTp == null ? 0 : bodyTp.height + 28;

  double h = pad + header.height + 22;
  if (quoteTp != null) h += quoteAreaH + gap;
  if (bodyTp != null) h += bodyAreaH + gap;
  if (inkAreaH > 0) h += inkAreaH + gap;
  h += footer.height + 24;

  final ui.PictureRecorder recorder = ui.PictureRecorder();
  final ui.Canvas canvas = ui.Canvas(recorder);
  canvas.scale(scale);
  canvas.drawPaint(ui.Paint()..color = kPaper);

  // 顶部书名/篇名
  header.paint(canvas, const ui.Offset(pad, pad));
  double y = pad + header.height + 10;
  canvas.drawLine(
    ui.Offset(pad, y),
    ui.Offset(w - pad, y),
    ui.Paint()
      ..color = kCinnabar
      ..strokeWidth = 1.6,
  );
  y += 12;

  // 圈选原文
  if (quoteTp != null) {
    final ui.RRect rr = ui.RRect.fromRectAndRadius(
      ui.Rect.fromLTWH(pad, y, inkW, quoteAreaH),
      const ui.Radius.circular(6),
    );
    canvas.drawRRect(rr, ui.Paint()..color = const Color(0xFFFBF6EA));
    canvas.drawLine(
      ui.Offset(pad + 12, y + 10),
      ui.Offset(pad + 12, y + quoteAreaH - 10),
      ui.Paint()
        ..color = kCinnabar.withValues(alpha: 0.55)
        ..strokeWidth = 2.5,
    );
    quoteTp.paint(canvas, ui.Offset(pad + 22, y + 12));
    y += quoteAreaH + gap;
  }

  // 文字批注纸卡
  if (bodyTp != null) {
    final ui.RRect rr = ui.RRect.fromRectAndRadius(
      ui.Rect.fromLTWH(pad, y, inkW, bodyAreaH),
      const ui.Radius.circular(6),
    );
    canvas.drawRRect(rr, ui.Paint()..color = const Color(0xFFFBF6EA));
    canvas.drawRRect(
      rr,
      ui.Paint()
        ..color = kPaperDeep
        ..style = ui.PaintingStyle.stroke
        ..strokeWidth = 1.2,
    );
    canvas.drawLine(
      ui.Offset(pad + 12, y + 12),
      ui.Offset(pad + 12, y + bodyAreaH - 12),
      ui.Paint()
        ..color = kCinnabar
        ..strokeWidth = 2.5,
    );
    bodyTp.paint(canvas, ui.Offset(pad + 26, y + 14));
    y += bodyAreaH + gap;
  }

  // 手写纸面
  if (inkAreaH > 0) {
    canvas.save();
    canvas.translate(pad, y);
    final ui.RRect clipRr = ui.RRect.fromRectAndRadius(
      ui.Rect.fromLTWH(0, 0, inkW, inkAreaH),
      const ui.Radius.circular(6),
    );
    canvas.clipRRect(clipRr);
    canvas.drawRRect(clipRr, ui.Paint()..color = const Color(0xFFFBF6EA));
    final double stepY = note.inkH > 1 ? inkW * 44 / note.inkW : 44;
    if (stepY > 4) {
      final ui.Paint linePaint = ui.Paint()
        ..color = kInkSoft.withValues(alpha: 0.16)
        ..strokeWidth = 1;
      for (double ly = stepY; ly < inkAreaH; ly += stepY) {
        canvas.drawLine(ui.Offset(0, ly), ui.Offset(inkW, ly), linePaint);
      }
    }
    if (note.inkW > 1) {
      final double mx = inkW * 56 / note.inkW;
      if (mx > 0 && mx < inkW) {
        canvas.drawLine(
          ui.Offset(mx, 0),
          ui.Offset(mx, inkAreaH),
          ui.Paint()
            ..color = kCinnabar.withValues(alpha: 0.2)
            ..strokeWidth = 1.2,
        );
      }
    }
    canvas.drawRRect(
      clipRr,
      ui.Paint()
        ..color = kPaperDeep
        ..style = ui.PaintingStyle.stroke
        ..strokeWidth = 1.2,
    );
    for (final NoteStroke s in note.strokes) {
      canvas.drawPath(
        strokeToPath(s, inkW, inkAreaH),
        ui.Paint()
          ..color = Color(s.color)
          ..style = ui.PaintingStyle.stroke
          ..strokeWidth = s.width * inkW
          ..strokeCap = ui.StrokeCap.round
          ..strokeJoin = ui.StrokeJoin.round,
      );
    }
    canvas.restore();
    y += inkAreaH + gap;
  }

  footer.paint(canvas, ui.Offset(pad, y));

  final ui.Picture picture = recorder.endRecording();
  final ui.Image image =
      await picture.toImage((w * scale).round(), (h * scale).round());
  final ByteData? data =
      await image.toByteData(format: ui.ImageByteFormat.png);
  picture.dispose();
  image.dispose();
  if (data == null) throw Exception('PNG 编码失败');

  final String name = _safeFileName(
    '笔记_${note.bookTitle}_${note.sectionTitle}_${_stamp(note.updatedAt)}.png',
  );
  return ExportFile(
    name: name,
    bytes: data.buffer.asUint8List(),
    mime: 'image/png',
  );
}

/// 把笔记导出为矢量 PDF（保留旧入口）。
Future<ExportFile> buildNotesPdf(List<Note> notes, {String? fileName}) async {
  final String book = notes.isEmpty ? '' : notes.first.bookTitle;
  return buildStudyPdf(
    title: book.isEmpty ? '笔记整理' : '《$book》笔记整理',
    notes: notes,
    fileName: fileName,
  );
}

/// 整书 / 全部整理导出：批注与笔记可单独或合并导出为矢量 PDF。
Future<ExportFile> buildStudyPdf({
  required String title,
  List<TextMark> annotations = const <TextMark>[],
  List<Note> notes = const <Note>[],
  String? fileName,
}) async {
  final ByteData fontData =
      await rootBundle.load('assets/fonts/MaShanZheng-Regular.ttf');
  final pw.Font handFont = pw.Font.ttf(fontData);
  final double pageW = PdfPageFormat.a4.width - 96;
  final pw.Document doc = pw.Document();
  final String now = _fmtTime(DateTime.now());
  final PdfColor ink = PdfColor.fromHex('#26211B');
  final PdfColor soft = PdfColor.fromHex('#6B6255');
  final PdfColor red = PdfColor.fromHex('#9C3B2E');
  final PdfColor green = PdfColor.fromHex('#0B6B41');

  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.fromLTRB(48, 52, 48, 52),
      footer: (pw.Context ctx) => pw.Align(
        alignment: pw.Alignment.centerRight,
        child: pw.Text(
          '${ctx.pageNumber} / ${ctx.pagesCount}',
          style: pw.TextStyle(fontSize: 9, color: soft),
        ),
      ),
      build: (pw.Context ctx) {
        final List<pw.Widget> w = <pw.Widget>[];
        w.add(pw.Center(
          child: pw.Text(
            title,
            style: pw.TextStyle(
              font: handFont,
              fontSize: 22,
              fontWeight: pw.FontWeight.bold,
              color: ink,
            ),
          ),
        ));
        w.add(pw.SizedBox(height: 6));
        w.add(pw.Center(
          child: pw.Text(
            '生成时间：$now · 批注 ${annotations.length} 条 · 笔记 ${notes.length} 条',
            style: pw.TextStyle(font: handFont, fontSize: 10, color: soft),
          ),
        ));
        w.add(pw.SizedBox(height: 14));
        w.add(pw.Container(height: 1.5, color: red));
        w.add(pw.SizedBox(height: 14));

        if (annotations.isNotEmpty) {
          w.add(pw.Text(
            '一、全书批注',
            style: pw.TextStyle(
              font: handFont,
              fontSize: 16,
              fontWeight: pw.FontWeight.bold,
              color: red,
            ),
          ));
          w.add(pw.SizedBox(height: 8));
          final Map<int, List<TextMark>> groups = <int, List<TextMark>>{};
          for (final TextMark m in annotations) {
            groups.putIfAbsent(m.sectionIndex, () => <TextMark>[]).add(m);
          }
          final List<int> keys = groups.keys.toList()..sort();
          for (final int k in keys) {
            final String st = groups[k]!.first.sectionTitle;
            w.add(pw.Padding(
              padding: const pw.EdgeInsets.only(top: 6, bottom: 4),
              child: pw.Text(
                st.isEmpty ? '第 ${k + 1} 篇' : st,
                style: pw.TextStyle(
                  font: handFont,
                  fontSize: 13,
                  fontWeight: pw.FontWeight.bold,
                  color: ink,
                ),
              ),
            ));
            for (final TextMark m in groups[k]!) {
              final PdfColor accent = m.isRed
                  ? PdfColor.fromHex('#D32F2F')
                  : (m.isUnderline || m.isHighlight ? green : red);
              w.add(pw.Container(
                width: double.infinity,
                margin: const pw.EdgeInsets.only(bottom: 8),
                padding: const pw.EdgeInsets.fromLTRB(10, 7, 10, 7),
                decoration: pw.BoxDecoration(
                  color: m.isHighlight
                      ? PdfColor.fromHex('#FFF6DC')
                      : (m.isComment ? PdfColor.fromHex('#FBF2EF') : null),
                  border: pw.Border(
                    left: pw.BorderSide(color: accent, width: 2.4),
                  ),
                ),
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: <pw.Widget>[
                    pw.Text(
                      '【${m.kindLabel}】「${m.quote.trim()}」',
                      style: pw.TextStyle(
                        font: handFont,
                        fontSize: 12,
                        height: 1.55,
                        color: m.isRed ? accent : ink,
                      ),
                    ),
                    if (m.hasComment)
                      pw.Padding(
                        padding: const pw.EdgeInsets.only(top: 4),
                        child: pw.Text(
                          m.comment.trim(),
                          style: pw.TextStyle(
                            font: handFont,
                            fontSize: 15,
                            height: 1.5,
                            color: ink,
                          ),
                        ),
                      ),
                  ],
                ),
              ));
            }
          }
          if (notes.isNotEmpty) w.add(pw.SizedBox(height: 12));
        }

        if (notes.isNotEmpty) {
          w.add(pw.Text(
            '二、全书笔记',
            style: pw.TextStyle(
              font: handFont,
              fontSize: 16,
              fontWeight: pw.FontWeight.bold,
              color: green,
            ),
          ));
          w.add(pw.SizedBox(height: 8));
          final Map<int, List<Note>> groups = <int, List<Note>>{};
          for (final Note n in notes) {
            groups.putIfAbsent(n.sectionIndex, () => <Note>[]).add(n);
          }
          final List<int> keys = groups.keys.toList()
            ..sort((int a, int b) {
              if (a < 0 && b < 0) return 0;
              if (a < 0) return 1;
              if (b < 0) return -1;
              return a.compareTo(b);
            });
          for (final int k in keys) {
            final String st = groups[k]!.first.sectionTitle;
            w.add(pw.Padding(
              padding: const pw.EdgeInsets.only(top: 6, bottom: 4),
              child: pw.Text(
                st.isEmpty ? (k < 0 ? '全书笔记' : '第 ${k + 1} 篇') : st,
                style: pw.TextStyle(
                  font: handFont,
                  fontSize: 13,
                  fontWeight: pw.FontWeight.bold,
                  color: ink,
                ),
              ),
            ));
            for (final Note note in groups[k]!) {
              if (note.title.trim().isNotEmpty) {
                w.add(pw.Padding(
                  padding: const pw.EdgeInsets.only(bottom: 4),
                  child: pw.Text(
                    note.title.trim(),
                    style: pw.TextStyle(
                      font: handFont,
                      fontSize: 15,
                      fontWeight: pw.FontWeight.bold,
                      color: ink,
                    ),
                  ),
                ));
              }
              if (note.quote.trim().isNotEmpty) {
                w.add(pw.Container(
                  width: double.infinity,
                  padding: const pw.EdgeInsets.fromLTRB(12, 8, 12, 8),
                  margin: const pw.EdgeInsets.only(bottom: 8),
                  decoration: pw.BoxDecoration(
                    color: PdfColor.fromHex('#FBF6EA'),
                    border: pw.Border(
                      left: pw.BorderSide(
                        color: PdfColor.fromHex('#B4675B'),
                        width: 2.5,
                      ),
                    ),
                  ),
                  child: pw.Text(
                    '「${note.quote.trim()}」',
                    style: pw.TextStyle(
                      font: handFont,
                      fontSize: 12,
                      height: 1.6,
                      color: soft,
                    ),
                  ),
                ));
              }
              if (!note.isInk && note.text.trim().isNotEmpty) {
                w.add(pw.Container(
                  width: double.infinity,
                  padding: const pw.EdgeInsets.fromLTRB(14, 12, 14, 12),
                  decoration: pw.BoxDecoration(
                    color: PdfColor.fromHex('#FBF6EA'),
                    border: pw.Border.all(
                      color: PdfColor.fromHex('#EFE6D2'),
                      width: 0.8,
                    ),
                  ),
                  child: pw.Text(
                    note.text.trim(),
                    style: pw.TextStyle(
                      font: handFont,
                      fontSize: 18,
                      height: 1.6,
                      color: ink,
                    ),
                  ),
                ));
              }
              if (note.isInk && note.strokes.isNotEmpty) {
                final double ratio =
                    note.inkH <= 0 ? 1.4 : note.inkH / note.inkW;
                final double inkH = (pageW * ratio).clamp(120.0, 560.0);
                w.add(pw.SizedBox(
                  width: pageW,
                  height: inkH,
                  child: pw.CustomPaint(
                    size: PdfPoint(pageW, inkH),
                    painter: (PdfGraphics graphics, PdfPoint size) =>
                        _paintStrokesPdf(graphics, size, note),
                  ),
                ));
              }
              for (final String imgPath in note.images) {
                try {
                  final File f = File(imgPath);
                  if (!f.existsSync()) continue;
                  final pw.MemoryImage mem = pw.MemoryImage(f.readAsBytesSync());
                  w.add(pw.Padding(
                    padding: const pw.EdgeInsets.only(top: 8),
                    child: pw.ConstrainedBox(
                      constraints: const pw.BoxConstraints(maxHeight: 380),
                      child: pw.Image(mem, width: pageW, fit: pw.BoxFit.contain),
                    ),
                  ));
                } catch (_) {
                  // 图片缺失或损坏时跳过
                }
              }
              if (note.links.isNotEmpty) {
                w.add(pw.SizedBox(height: 8));
                for (final NoteLink l in note.links) {
                  w.add(pw.Text(
                    '链接：${l.title}  ${l.url}',
                    style: pw.TextStyle(
                      font: handFont,
                      fontSize: 10.5,
                      color: green,
                    ),
                  ));
                }
              }
              if (note.refs.isNotEmpty) {
                w.add(pw.SizedBox(height: 6));
                for (final String ref in note.refs) {
                  w.add(pw.Container(
                    margin: const pw.EdgeInsets.only(bottom: 4),
                    padding: const pw.EdgeInsets.fromLTRB(10, 6, 10, 6),
                    decoration: pw.BoxDecoration(
                      color: PdfColor.fromHex('#F7F3EA'),
                      border: pw.Border(
                        left: pw.BorderSide(color: red, width: 2),
                      ),
                    ),
                    child: pw.Text(
                      '引用：$ref',
                      style: pw.TextStyle(
                        font: handFont,
                        fontSize: 11,
                        height: 1.5,
                        color: soft,
                      ),
                    ),
                  ));
                }
              }
              w.add(pw.SizedBox(height: 6));
              w.add(pw.Text(
                _fmtTime(note.updatedAt),
                style: pw.TextStyle(fontSize: 9, color: soft),
              ));
              w.add(pw.SizedBox(height: 16));
            }
          }
        }
        return w;
      },
    ),
  );

  final List<int> bytes = await doc.save();
  String base = (fileName ?? '岐黄古籍整理').trim();
  if (base.toLowerCase().endsWith('.pdf')) {
    base = base.substring(0, base.length - 4);
  }
  final String name = _safeFileName('${base}_${_stamp(DateTime.now())}.pdf');
  return ExportFile(
    name: name,
    bytes: Uint8List.fromList(bytes),
    mime: 'application/pdf',
  );
}

/// Markdown 整理稿：便于导入其他笔记软件、二次编辑。
ExportFile buildStudyMarkdown({
  required String title,
  List<TextMark> annotations = const <TextMark>[],
  List<Note> notes = const <Note>[],
  String? fileName,
}) {
  final StringBuffer b = StringBuffer();
  b.writeln('# $title');
  b.writeln();
  b.writeln(
    '> 生成时间：${_fmtTime(DateTime.now())} · 批注 ${annotations.length} 条 · 笔记 ${notes.length} 条',
  );
  b.writeln();
  if (annotations.isNotEmpty) {
    b.writeln('## 一、全书批注');
    b.writeln();
    final Map<int, List<TextMark>> groups = <int, List<TextMark>>{};
    for (final TextMark m in annotations) {
      groups.putIfAbsent(m.sectionIndex, () => <TextMark>[]).add(m);
    }
    final List<int> keys = groups.keys.toList()..sort();
    for (final int k in keys) {
      final String st = groups[k]!.first.sectionTitle;
      b.writeln('### ${st.isEmpty ? '第 ${k + 1} 篇' : st}');
      b.writeln();
      for (final TextMark m in groups[k]!) {
        final String kind = m.kindLabel;
        b.writeln('- **$kind**：「${m.quote.trim()}」');
        if (m.hasComment) {
          b.writeln('  - 批注：${m.comment.trim()}');
        }
        b.writeln('  - 时间：${_fmtTime(m.updatedAt)}');
      }
      b.writeln();
    }
  }
  if (notes.isNotEmpty) {
    b.writeln('## 二、全书笔记');
    b.writeln();
    final Map<int, List<Note>> groups = <int, List<Note>>{};
    for (final Note n in notes) {
      groups.putIfAbsent(n.sectionIndex, () => <Note>[]).add(n);
    }
    final List<int> keys = groups.keys.toList()
      ..sort((int a, int b) {
        if (a < 0 && b < 0) return 0;
        if (a < 0) return 1;
        if (b < 0) return -1;
        return a.compareTo(b);
      });
    for (final int k in keys) {
      final String st = groups[k]!.first.sectionTitle;
      b.writeln('### ${st.isEmpty ? (k < 0 ? '全书笔记' : '第 ${k + 1} 篇') : st}');
      b.writeln();
      for (final Note note in groups[k]!) {
        b.writeln('#### ${note.title.trim().isEmpty ? note.preview : note.title.trim()}');
        b.writeln();
        if (note.quote.trim().isNotEmpty) {
          b.writeln('> ${note.quote.trim()}');
          b.writeln();
        }
        if (!note.isInk && note.text.trim().isNotEmpty) {
          b.writeln(note.text.trim());
          b.writeln();
        }
        if (note.isInk && note.strokes.isNotEmpty) {
          b.writeln('（手写笔记，${note.strokes.length} 笔，详见 PDF 导出）');
          b.writeln();
        }
        if (note.images.isNotEmpty) {
          b.writeln('（含图片 ${note.images.length} 张，详见 PDF 导出）');
          b.writeln();
        }
        for (final NoteLink l in note.links) {
          b.writeln('- 链接：[${l.title}](${l.url})');
        }
        if (note.links.isNotEmpty) b.writeln();
        for (final String ref in note.refs) {
          b.writeln('> 引用：$ref');
          b.writeln();
        }
        b.writeln('_${_fmtTime(note.updatedAt)}_');
        b.writeln();
      }
    }
  }
  String base = (fileName ?? '岐黄古籍整理').trim();
  if (base.toLowerCase().endsWith('.md')) {
    base = base.substring(0, base.length - 3);
  }
  final String name = _safeFileName('${base}_${_stamp(DateTime.now())}.md');
  return ExportFile(
    name: name,
    bytes: Uint8List.fromList(utf8.encode(b.toString())),
    mime: 'text/markdown',
  );
}

void _paintStrokesPdf(PdfGraphics g, PdfPoint size, Note note) {
  // 纸卡底色
  g.setFillColor(PdfColor.fromHex('#FBF6EA'));
  g.drawRect(0, 0, size.x, size.y);
  g.fillPath();

  // 纸面横线
  final double stepY = note.inkH > 1 ? size.x * 44 / note.inkW : 44;
  if (stepY > 4) {
    g.setStrokeColor(PdfColor.fromHex('#E6DDCB'));
    g.setLineWidth(0.6);
    for (double ly = stepY; ly < size.y; ly += stepY) {
      g.moveTo(0, size.y - ly);
      g.lineTo(size.x, size.y - ly);
    }
    g.strokePath();
  }
  if (note.inkW > 1) {
    final double mx = size.x * 56 / note.inkW;
    if (mx > 0 && mx < size.x) {
      g.setStrokeColor(PdfColor.fromHex('#E8C4BC'));
      g.setLineWidth(0.7);
      g.moveTo(mx, 0);
      g.lineTo(mx, size.y);
      g.strokePath();
    }
  }

  for (final NoteStroke s in note.strokes) {
    final List<double> p = s.points;
    if (p.length < 2) continue;
    final PdfColor color = PdfColor.fromInt(s.color);
    g.setStrokeColor(color);
    g.setLineWidth(s.width * size.x);
    g.setLineCap(PdfLineCap.round);
    g.setLineJoin(PdfLineJoin.round);
    g.moveTo(p[0] * size.x, (1 - p[1]) * size.y);
    for (int i = 2; i + 1 < p.length; i += 2) {
      g.lineTo(p[i] * size.x, (1 - p[i + 1]) * size.y);
    }
    if (p.length == 2) {
      g.lineTo(p[0] * size.x + 0.5, (1 - p[1]) * size.y + 0.5);
    }
    g.strokePath();
  }
}

/// 保存到手机本地：Android 存入「下载/岐黄古籍」或「图片/岐黄古籍」，无需存储权限。
Future<String> saveExportFile(ExportFile file) async {
  if (Platform.isAndroid) {
    try {
      final String? saved = await _exportChannel.invokeMethod<String>(
        'saveToDownloads',
        <String, Object>{
          'name': file.name,
          'mime': file.mime,
          'bytes': file.bytes,
        },
      );
      if (saved != null && saved.isNotEmpty) return saved;
    } on MissingPluginException {
      // 回退到应用外部目录
    }
  }
  final Directory base = Platform.isAndroid
      ? (await getExternalStorageDirectory() ?? await getApplicationSupportDirectory())
      : await getApplicationDocumentsDirectory();
  final Directory dir = Directory('${base.path}/岐黄古籍');
  if (!await dir.exists()) await dir.create(recursive: true);
  final File f = File('${dir.path}/${file.name}');
  await f.writeAsBytes(file.bytes, flush: true);
  return f.path;
}

/// 调起系统分享面板（可发送到微信/邮箱等，也可另存到文件）。
Future<void> shareExportFile(ExportFile file) async {
  final File f = await _tempFile(file.name);
  await f.writeAsBytes(file.bytes, flush: true);
  await SharePlus.instance.share(
    ShareParams(files: <XFile>[XFile(f.path, mimeType: file.mime)]),
  );
}

const MethodChannel _exportChannel =
    MethodChannel('com.zhongyi.tcm_books/export');

String _fmtTime(DateTime t) =>
    '${t.year}-${t.month.toString().padLeft(2, '0')}-${t.day.toString().padLeft(2, '0')} '
    '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

String _stamp(DateTime t) =>
    '${t.year}${t.month.toString().padLeft(2, '0')}${t.day.toString().padLeft(2, '0')}_'
    '${t.hour.toString().padLeft(2, '0')}${t.minute.toString().padLeft(2, '0')}';

String _safeFileName(String name) =>
    name.replaceAll(RegExp(r'[\\/:*?"<>|\s]+'), '_');

Future<File> _tempFile(String name) async {
  final Directory dir = await getTemporaryDirectory();
  final String safe = _safeFileName(name);
  return File('${dir.path}/$safe');
}
