import 'dart:io';

import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../data/notes_store.dart';
import '../theme.dart';

/// 纸张底纹：横线 + 左侧页边线，与正文纸感呼应。
class NotePaperPainter extends CustomPainter {
  NotePaperPainter({
    required this.inkW,
    required this.inkH,
    this.lineColor = const Color(0x2226211B),
    this.marginColor = const Color(0x33A83A2A),
  });

  final double inkW;
  final double inkH;
  final Color lineColor;
  final Color marginColor;

  @override
  void paint(Canvas canvas, Size size) {
    final Paint line = Paint()
      ..color = lineColor
      ..strokeWidth = 1;
    final double stepY =
        inkH > 1 && inkW > 1 ? 44 / inkH : 44 / size.height;
    if (stepY > 0.002 && stepY < 0.2) {
      for (double f = stepY; f < 0.999; f += stepY) {
        final double y = f * size.height;
        canvas.drawLine(Offset(0, y), Offset(size.width, y), line);
      }
    }
    final double marginX =
        inkW > 1 && inkH > 1 ? 56 / inkW : 56 / size.width;
    if (marginX > 0.02 && marginX < 0.3) {
      canvas.drawLine(
        Offset(marginX * size.width, 0),
        Offset(marginX * size.width, size.height),
        Paint()
          ..color = marginColor
          ..strokeWidth = 1.2,
      );
    }
  }

  @override
  bool shouldRepaint(covariant NotePaperPainter old) =>
      old.inkW != inkW || old.inkH != inkH || old.lineColor != lineColor;
}

/// 手写笔画的通用画笔（画布与缩略图共用）。
class InkPainter extends CustomPainter {
  InkPainter(this.strokes, {required this.w, required this.h});

  final List<NoteStroke> strokes;
  final double w;
  final double h;

  @override
  void paint(Canvas canvas, Size size) {
    for (final NoteStroke s in strokes) {
      final Path path = _buildPath(s, size.width * w, size.height * h);
      canvas.drawPath(
        path,
        Paint()
          ..color = Color(s.color)
          ..style = PaintingStyle.stroke
          ..strokeWidth = s.width * size.width
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );
    }
  }

  Path _buildPath(NoteStroke s, double pxW, double pxH) {
    final List<double> p = s.points;
    final Path path = Path();
    if (p.length < 2) return path;
    path.moveTo(p[0] * pxW, p[1] * pxH);
    if (p.length == 2) {
      path.lineTo(p[0] * pxW + 0.2, p[1] * pxH + 0.2);
      return path;
    }
    for (int i = 2; i + 3 < p.length; i += 2) {
      final double x1 = p[i] * pxW;
      final double y1 = p[i + 1] * pxH;
      final double x2 = p[i + 2] * pxW;
      final double y2 = p[i + 3] * pxH;
      path.quadraticBezierTo(x1, y1, (x1 + x2) / 2, (y1 + y2) / 2);
    }
    path.lineTo(p[p.length - 2] * pxW, p[p.length - 1] * pxH);
    return path;
  }

  @override
  bool shouldRepaint(covariant InkPainter old) =>
      old.strokes != strokes || old.w != w || old.h != h;
}

/// 笔记手写画布：新建或编辑一条手写笔记。
class InkNotePage extends StatefulWidget {
  const InkNotePage({
    super.key,
    this.note,
    required this.bookId,
    required this.bookTitle,
    required this.sectionIndex,
    required this.sectionTitle,
    this.quote = '',
  });

  final Note? note;
  final int bookId;
  final String bookTitle;
  final int sectionIndex;
  final String sectionTitle;

  /// 圈选的原文（可选）。
  final String quote;

  @override
  State<InkNotePage> createState() => _InkNotePageState();
}

class _InkNotePageState extends State<InkNotePage> {
  static const List<Color> _colors = <Color>[
    Color(0xFF2B2A26), // 墨
    kCinnabar, // 朱砂
    kJade, // 青玉
  ];

  late final List<NoteStroke> _strokes;
  late final List<NoteStroke> _initialStrokes;
  late final String _quote;
  late final List<String> _images;
  late final List<String> _initialImages;
  bool _confirmingExit = false;
  late double _inkW;
  late double _inkH;
  Color _color = _colors.first;
  double _width = 4;
  bool _eraserOn = false;

  List<double>? _current;
  Size _canvasSize = const Size(1, 1);

  // 历史栈：每条记录是一次操作后的笔画快照，支持撤销/重做
  late final List<List<NoteStroke>> _history;
  int _histPos = 0;
  bool _erasedInGesture = false;

  @override
  void initState() {
    super.initState();
    final Note? n = widget.note;
    _quote = widget.quote.isNotEmpty ? widget.quote : (n?.quote ?? '');
    if (n != null) {
      _strokes = List<NoteStroke>.from(n.strokes);
      _images = List<String>.from(n.images);
      _inkW = n.inkW;
      _inkH = n.inkH;
    } else {
      _strokes = <NoteStroke>[];
      _images = <String>[];
      _inkW = 1;
      _inkH = 1;
    }
    _history = <List<NoteStroke>>[List<NoteStroke>.from(_strokes)];
    _initialStrokes = List<NoteStroke>.from(_strokes);
    _initialImages = List<String>.from(_images);
  }

  bool get _hasChanges {
    if (_images.length != _initialImages.length) return true;
    for (int i = 0; i < _images.length; i++) {
      if (_images[i] != _initialImages[i]) return true;
    }
    if (_strokes.length != _initialStrokes.length) return true;
    for (int i = 0; i < _strokes.length; i++) {
      if (!identical(_strokes[i], _initialStrokes[i])) return true;
    }
    return false;
  }

  Future<void> _handleExitRequest() async {
    if (_confirmingExit) return;
    if (!_hasChanges) {
      if (mounted) Navigator.of(context).pop();
      return;
    }
    _confirmingExit = true;
    final bool? discard = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: const Text('放弃未保存的手写？'),
        content: const Text('当前手写内容还没有保存，返回后本次修改会丢失。'),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('继续编辑'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('放弃并返回'),
          ),
        ],
      ),
    );
    _confirmingExit = false;
    if (discard == true && mounted) Navigator.of(context).pop();
  }

  void _snapshot() {
    if (_histPos < _history.length - 1) {
      _history.removeRange(_histPos + 1, _history.length);
    }
    _history.add(List<NoteStroke>.from(_strokes));
    if (_history.length > 60) {
      _history.removeAt(0);
    } else {
      _histPos++;
    }
    _histPos = _history.length - 1;
  }

  void _undo() {
    if (_histPos <= 0) return;
    setState(() {
      _histPos--;
      _strokes
        ..clear()
        ..addAll(_history[_histPos]);
    });
  }

  void _redo() {
    if (_histPos >= _history.length - 1) return;
    setState(() {
      _histPos++;
      _strokes
        ..clear()
        ..addAll(_history[_histPos]);
    });
  }

  void _onPanStart(DragStartDetails d) {
    if (_eraserOn) {
      _erasedInGesture = false;
      _eraseAt(d.localPosition);
      return;
    }
    _current = <double>[
      d.localPosition.dx / _canvasSize.width,
      d.localPosition.dy / _canvasSize.height,
    ];
  }

  void _onPanUpdate(DragUpdateDetails d) {
    if (_eraserOn) {
      _eraseAt(d.localPosition);
      return;
    }
    if (_current == null) return;
    _current!.addAll(<double>[
      d.localPosition.dx / _canvasSize.width,
      d.localPosition.dy / _canvasSize.height,
    ]);
    setState(() {});
  }

  void _onPanEnd(DragEndDetails d) {
    if (_eraserOn) {
      if (_erasedInGesture) _snapshot();
      return;
    }
    if (_current == null || _current!.length < 2) {
      _current = null;
      return;
    }
    // 首次落笔时锁定画布比例，避免不同设备比例混乱
    if (_strokes.isEmpty) {
      _inkW = _canvasSize.width;
      _inkH = _canvasSize.height;
    }
    _strokes.add(NoteStroke(
      width: _width / _canvasSize.width,
      color: _color.toARGB32(),
      points: List<double>.from(_current!),
    ));
    _current = null;
    _snapshot();
    setState(() {});
  }

  /// 橡皮：按笔画擦除（手指扫过的笔画整条移除）。
  void _eraseAt(Offset pos) {
    final double px = pos.dx / _canvasSize.width;
    final double py = pos.dy / _canvasSize.height;
    final double thresholdX = 14 / _canvasSize.width;
    final double thresholdY = 14 / _canvasSize.height;

    bool changed = false;
    for (int si = _strokes.length - 1; si >= 0; si--) {
      final NoteStroke s = _strokes[si];
      final List<double> pts = s.points;
      bool hit = false;
      for (int i = 0; i + 1 < pts.length; i += 2) {
        final double dx = pts[i] - px;
        final double dy = pts[i + 1] - py;
        if (dx.abs() <= thresholdX && dy.abs() <= thresholdY) {
          hit = true;
          break;
        }
      }
      if (hit) {
        _strokes.removeAt(si);
        changed = true;
        _erasedInGesture = true;
      }
    }
    if (changed) setState(() {});
  }

  Future<void> _clear() async {
    if (_strokes.isEmpty) return;
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: const Text('清空画布？'),
        content: const Text('将清除本次手写的全部笔画，可用「撤销」恢复。'),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('清空'),
          ),
        ],
      ),
    );
    if (ok == true) {
      setState(() {
        _strokes.clear();
        _snapshot();
      });
    }
  }

  Future<void> _addImage() async {
    final ImageSource? source = await showModalBottomSheet<ImageSource>(
      context: context,
      backgroundColor: kPaper,
      builder: (BuildContext ctx) => SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            ListTile(
              leading: const Icon(Icons.photo_library_outlined, color: kJade),
              title: const Text('从相册选择图片'),
              onTap: () => Navigator.of(ctx).pop(ImageSource.gallery),
            ),
            ListTile(
              leading: const Icon(Icons.photo_camera_outlined, color: kJade),
              title: const Text('拍照'),
              onTap: () => Navigator.of(ctx).pop(ImageSource.camera),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (source == null) return;
    try {
      final XFile? x = await ImagePicker().pickImage(
        source: source,
        maxWidth: 2200,
        imageQuality: 88,
      );
      if (x == null) return;
      final String ext =
          x.name.contains('.') ? x.name.split('.').last : 'jpg';
      final String saved =
          await NotesStore.instance.importMedia(x.path, ext);
      if (!mounted) return;
      setState(() => _images.add(saved));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('选择图片失败：$e')),
      );
    }
  }

  Future<void> _save() async {
    if (_strokes.isEmpty && _images.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('还没有写任何笔画或添加图片')),
      );
      return;
    }
    final Note? existing = widget.note;
    if (existing != null) {
      existing.strokes
        ..clear()
        ..addAll(_strokes);
      existing.images
        ..clear()
        ..addAll(_images);
      existing.inkW = _inkW;
      existing.inkH = _inkH;
      if (_quote.isNotEmpty) existing.quote = _quote;
      await NotesStore.instance.update(existing);
    } else {
      await NotesStore.instance.add(Note(
        id: DateTime.now().microsecondsSinceEpoch.toString(),
        bookId: widget.bookId,
        bookTitle: widget.bookTitle,
        sectionIndex: widget.sectionIndex,
        sectionTitle: widget.sectionTitle,
        isInk: true,
        quote: _quote,
        strokes: List<NoteStroke>.from(_strokes),
        images: List<String>.from(_images),
        inkW: _inkW,
        inkH: _inkH,
      ));
    }
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final bool editing = widget.note != null;
    final bool canUndo = _histPos > 0;
    final bool canRedo = _histPos < _history.length - 1;

    return PopScope<Object?>(
      canPop: false,
      onPopInvokedWithResult: (bool didPop, Object? result) {
        if (didPop) return;
        _handleExitRequest();
      },
      child: Scaffold(
      backgroundColor: kPaper,
      appBar: AppBar(
        title: Text(editing ? '编辑手写笔记' : '手写笔记'),
        actions: <Widget>[
          IconButton(
            tooltip: '添加图片',
            icon: const Icon(Icons.add_photo_alternate_outlined, size: 20),
            onPressed: _addImage,
          ),
          IconButton(
            tooltip: '撤销',
            icon: const Icon(Icons.undo, size: 20),
            onPressed: canUndo ? _undo : null,
          ),
          IconButton(
            tooltip: '重做',
            icon: const Icon(Icons.redo, size: 20),
            onPressed: canRedo ? _redo : null,
          ),
          IconButton(
            tooltip: '清空',
            icon: const Icon(Icons.delete_sweep_outlined, size: 20),
            onPressed: _strokes.isEmpty ? null : _clear,
          ),
          TextButton(
            onPressed: _save,
            child: const Text('保存'),
          ),
        ],
      ),
      body: Column(
        children: <Widget>[
          // 所在书目上下文
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 6),
            child: Row(
              children: <Widget>[
                Container(width: 3, height: 12, color: kCinnabar),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '《${widget.bookTitle}》 · ${widget.sectionTitle}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontFamily: kSerifFamily,
                      fontSize: 13,
                      color: kInkSoft,
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (_quote.isNotEmpty)
            Container(
              width: double.infinity,
              margin: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              padding: const EdgeInsets.fromLTRB(10, 7, 10, 7),
              decoration: BoxDecoration(
                color: kPaperDeep.withValues(alpha: 0.6),
                border: const Border(
                  left: BorderSide(color: kCinnabar, width: 3),
                ),
              ),
              child: Text(
                '「$_quote」',
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontFamily: kSerifFamily,
                  fontSize: 12,
                  height: 1.6,
                  color: kInkSoft,
                ),
              ),
            ),
          if (_images.isNotEmpty)
            Container(
              height: 76,
              margin: const EdgeInsets.only(bottom: 8),
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 20),
                itemCount: _images.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (BuildContext ctx, int i) => Stack(
                  children: <Widget>[
                    ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: Image.file(
                        File(_images[i]),
                        width: 76,
                        height: 76,
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) => Container(
                          width: 76,
                          height: 76,
                          color: kPaperDeep,
                          child: const Icon(
                            Icons.broken_image_outlined,
                            color: kInkSoft,
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      right: 2,
                      top: 2,
                      child: GestureDetector(
                        onTap: () => setState(() => _images.removeAt(i)),
                        child: Container(
                          padding: const EdgeInsets.all(2),
                          decoration: const BoxDecoration(
                            color: Color(0xAA26211B),
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(
                            Icons.close,
                            size: 12,
                            color: kPaper,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          Expanded(
            child: Stack(
              children: <Widget>[
                Positioned.fill(
                  child: ColoredBox(
                    color: const Color(0xFFFBF6EA),
                    child: LayoutBuilder(
                      builder:
                          (BuildContext context, BoxConstraints constraints) {
                        _canvasSize = constraints.biggest;
                        return GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onPanStart: _onPanStart,
                          onPanUpdate: _onPanUpdate,
                          onPanEnd: _onPanEnd,
                          child: Stack(
                            children: <Widget>[
                              Positioned.fill(
                                child: CustomPaint(
                                  painter: NotePaperPainter(
                                    inkW: _inkW > 1
                                        ? _inkW
                                        : constraints.maxWidth,
                                    inkH: _inkH > 1
                                        ? _inkH
                                        : constraints.maxHeight,
                                  ),
                                ),
                              ),
                              Positioned.fill(
                                child: CustomPaint(
                                  painter: InkPainter(
                                    _current == null
                                        ? _strokes
                                        : <NoteStroke>[
                                            ..._strokes,
                                            NoteStroke(
                                              width: _width /
                                                  (_canvasSize.width == 0
                                                      ? 1
                                                      : _canvasSize.width),
                                              color: _color.toARGB32(),
                                              points: _current!,
                                            ),
                                          ],
                                    w: 1,
                                    h: 1,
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
                if (_strokes.isEmpty && _current == null)
                  IgnorePointer(
                    child: Center(
                      child: Text(
                        _eraserOn ? '滑动擦除笔画' : '在纸面上手写批注…',
                        style: TextStyle(
                          fontFamily: kSerifFamily,
                          fontSize: 15,
                          letterSpacing: 2,
                          color: kInkSoft.withValues(alpha: 0.45),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          // 底部书写工具坞
          Container(
            color: kPaperDeep,
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
                child: Row(
                  children: <Widget>[
                    for (int i = 0; i < _colors.length; i++)
                      Padding(
                        padding: const EdgeInsets.only(right: 12),
                        child: Tooltip(
                          message: <String>['墨色', '朱砂', '青玉'][i],
                          child: GestureDetector(
                            onTap: () => setState(() {
                              _color = _colors[i];
                              _eraserOn = false;
                            }),
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 120),
                              width: 28,
                              height: 28,
                              decoration: BoxDecoration(
                                color: _colors[i],
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: !_eraserOn && _color == _colors[i]
                                      ? kCinnabar
                                      : kPaper.withValues(alpha: 0.9),
                                  width: !_eraserOn && _color == _colors[i]
                                      ? 3
                                      : 1.5,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    Container(
                      width: 1,
                      height: 22,
                      color: kInkSoft.withValues(alpha: 0.25),
                    ),
                    const SizedBox(width: 14),
                    for (final double w in <double>[2.5, 4, 8])
                      Padding(
                        padding: const EdgeInsets.only(right: 10),
                        child: GestureDetector(
                          onTap: () => setState(() {
                            _width = w;
                            _eraserOn = false;
                          }),
                          child: Container(
                            width: 36,
                            height: 30,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: _width == w
                                  ? kPaper.withValues(alpha: 0.9)
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Container(
                              width: w * 2 + 3,
                              height: w * 2 + 3,
                              decoration: BoxDecoration(
                                color: _color,
                                shape: BoxShape.circle,
                              ),
                            ),
                          ),
                        ),
                      ),
                    const Spacer(),
                    // 橡皮
                    GestureDetector(
                      onTap: () => setState(() => _eraserOn = !_eraserOn),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: _eraserOn ? kCinnabar : Colors.transparent,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: _eraserOn
                                ? kCinnabar
                                : kInkSoft.withValues(alpha: 0.35),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            Icon(
                              Icons.auto_fix_normal,
                              size: 16,
                              color: _eraserOn ? kPaper : kInkSoft,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              '橡皮',
                              style: TextStyle(
                                fontSize: 12,
                                color: _eraserOn ? kPaper : kInkSoft,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Text(
                      '${_strokes.length} 笔',
                      style:
                          const TextStyle(fontSize: 11, color: kInkSoft),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
      ),
    );
  }
}

/// 手写笔记缩略图（列表/卡片预览用）。
class InkPreview extends StatelessWidget {
  const InkPreview({super.key, required this.note, this.background = kPaper});

  final Note note;
  final Color background;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: background,
        border: Border.all(color: kPaperDeep, width: 1),
        borderRadius: BorderRadius.circular(6),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: <Widget>[
          Positioned.fill(
            child: CustomPaint(
              painter: NotePaperPainter(
                inkW: note.inkW,
                inkH: note.inkH,
                lineColor: kInkSoft.withValues(alpha: 0.14),
                marginColor: kCinnabar.withValues(alpha: 0.18),
              ),
            ),
          ),
          Positioned.fill(
            child: CustomPaint(
              painter: InkPainter(note.strokes, w: 1, h: 1),
            ),
          ),
        ],
      ),
    );
  }
}
