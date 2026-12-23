import 'dart:async';

import 'package:flutter/gestures.dart' show kPrimaryButton, kTouchSlop;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:material_ui/material_ui.dart';

import '../../theme.dart';
import 'pinyin_text.dart';

enum _DragMode { none, pending, tap, selecting, dragStart, dragEnd }

/// 正文段落：支持在注音/非注音模式下长按选字、按住拖动扩选、拖动两端手柄调整选区，
/// 松手后由外部弹出操作菜单（批注、笔记、标红、划线等）。
///
/// 选择与手柄拖拽全部走原始指针事件（[Listener]），不参与外层 ListView / PageView
/// 的手势竞技场，也不受父级重建影响。
class SelectableParagraph extends StatefulWidget {
  const SelectableParagraph({
    super.key,
    required this.text,
    required this.pinyinMode,
    required this.fontSize,
    required this.lineHeight,
    required this.color,
    this.family,
    this.fontWeight,
    this.runs = const <PinyinRunStyle>[],
    this.indent = false,
    this.active = false,
    this.expandTick = 0,
    required this.onActivated,
    required this.onDragging,
    required this.onSettled,
    required this.onDismiss,
    this.onTapMark,
  });

  final String text;
  final bool pinyinMode;
  final double fontSize;
  final double lineHeight;
  final Color color;
  final String? family;
  final FontWeight? fontWeight;
  final List<PinyinRunStyle> runs;

  /// 非注音模式下是否段首缩进两字。
  final bool indent;

  /// 当前段落是否正在被选中（全局同一时刻只有一个段落处于选中态）。
  final bool active;

  /// 父级递增该值可把选区扩展到整段。
  final int expandTick;
  final VoidCallback onActivated;
  final VoidCallback onDragging;
  final void Function(String quote, Rect globalRect) onSettled;
  final VoidCallback onDismiss;

  /// 点按波浪线标注时回调（定位到该标注：显示引文与批注内容）。
  final void Function(int charIndex, Offset localPos, String tappedText)? onTapMark;

  @override
  State<SelectableParagraph> createState() => _SelectableParagraphState();
}

class _SelectableParagraphState extends State<SelectableParagraph> {
  final GlobalKey _rpKey = GlobalKey();
  TextSelection? _sel;
  int _anchor = 0;
  List<Rect> _rects = const <Rect>[];
  int? _activePointer;
  _DragMode _mode = _DragMode.none;
  Offset _pressPos = Offset.zero;
  Offset _downGlobal = Offset.zero;
  Timer? _pressTimer;
  bool _dragReported = false;
  bool _hitHandle = false;
  bool _downWasSelection = false;

  static const Duration _pressDelay = Duration(milliseconds: 420);

  String get _displayText => widget.pinyinMode
      ? widget.text
      : (widget.indent ? '　　${widget.text}' : widget.text);

  int get _unitCount {
    if (widget.pinyinMode) return widget.text.runes.length;
    return _displayText.length;
  }

  void _cancelPress() {
    _pressTimer?.cancel();
    _pressTimer = null;
  }

  void _resetPointer() {
    _cancelPress();
    _activePointer = null;
    _mode = _DragMode.none;
    _dragReported = false;
    _hitHandle = false;
  }

  @override
  void dispose() {
    _cancelPress();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant SelectableParagraph oldWidget) {
    super.didUpdateWidget(oldWidget);
    if ((oldWidget.active && !widget.active) ||
        oldWidget.text != widget.text ||
        oldWidget.pinyinMode != widget.pinyinMode ||
        oldWidget.fontSize != widget.fontSize) {
      _resetPointer();
      _sel = null;
      _rects = const <Rect>[];
      _downWasSelection = false;
      return;
    }
    if (oldWidget.expandTick != widget.expandTick &&
        widget.active &&
        _unitCount > 0) {
      _sel = TextSelection(baseOffset: 0, extentOffset: _unitCount);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final List<Rect> rects = _computeRects();
        setState(() => _rects = rects);
        _emitSettled();
      });
    }
  }

  List<Rect> _computeRects() {
    final RenderParagraph? rp = _paragraph;
    final TextSelection? sel = _sel;
    if (rp == null || sel == null || sel.isCollapsed) return const <Rect>[];
    final List<TextBox> boxes = rp.getBoxesForSelection(sel);
    final List<Rect> rects = <Rect>[];
    for (final TextBox b in boxes) {
      final double w = b.right - b.left;
      final double h = b.bottom - b.top;
      if (w <= 0 || h <= 0) continue;
      rects.add(Rect.fromLTRB(b.left, b.top, b.right, b.bottom));
    }
    return rects;
  }

  RenderParagraph? get _paragraph {
    final RenderObject? ro = _rpKey.currentContext?.findRenderObject();
    return ro is RenderParagraph ? ro : null;
  }

  Rect? _charBox(RenderParagraph rp, int index) {
    final List<TextBox> boxes = rp.getBoxesForSelection(
      TextSelection(baseOffset: index, extentOffset: index + 1),
    );
    if (boxes.isEmpty) return null;
    TextBox best = boxes.first;
    double bestW = -1;
    for (final TextBox b in boxes) {
      final double w = b.right - b.left;
      if (w > bestW) {
        bestW = w;
        best = b;
      }
    }
    return Rect.fromLTRB(best.left, best.top, best.right, best.bottom);
  }

  int _charIndexAt(RenderParagraph rp, Offset local) {
    final int n = _unitCount;
    if (n <= 0) return 0;
    final int raw = rp.getPositionForOffset(local).offset;
    int best = raw.clamp(0, n - 1);
    double bestDist = double.infinity;
    for (int i = best - 1; i <= best + 1; i++) {
      if (i < 0 || i >= n) continue;
      final Rect? r = _charBox(rp, i);
      if (r == null) continue;
      final double dx = local.dx < r.left
          ? r.left - local.dx
          : (local.dx > r.right ? local.dx - r.right : 0);
      final double dy = local.dy < r.top
          ? r.top - local.dy
          : (local.dy > r.bottom ? local.dy - r.bottom : 0);
      final double d = dx * dx + dy * dy;
      if (d < bestDist) {
        bestDist = d;
        best = i;
      }
    }
    return best;
  }

  void _refreshRects() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final List<Rect> rects = _computeRects();
      if (!mounted) return;
      setState(() => _rects = rects);
    });
  }

  Rect _selectionBounds() {
    Rect r = _rects.first;
    for (final Rect x in _rects) {
      r = r.expandToInclude(x);
    }
    return r;
  }

  Offset? _toLocal(Offset global) {
    final RenderBox? rb = context.findRenderObject() as RenderBox?;
    return rb?.globalToLocal(global);
  }

  void _onPointerDown(PointerDownEvent e) {
    if (_activePointer != null) return;
    if (e.buttons != kPrimaryButton) return;
    final Offset? local = _toLocal(e.position);
    if (local == null) return;
    _downWasSelection = false;
    _hitHandle = false;
    _dragReported = false;
    _cancelPress();

    if (widget.active && _sel != null && _rects.isNotEmpty) {
      final Rect first = _rects.first;
      final Rect last = _rects.last;
      final Offset startAnchor = Offset(first.left + 4, first.top + 4);
      final Offset endAnchor = Offset(last.right - 6, last.bottom - 6);
      final double ds = (local - startAnchor).distance;
      final double de = (local - endAnchor).distance;
      final bool inSelection = _selectionBounds().inflate(10).contains(local);
      if (ds <= 32 || de <= 32) {
        _hitHandle = true;
        _downWasSelection = true;
        _activePointer = e.pointer;
        _mode = ds <= de ? _DragMode.dragStart : _DragMode.dragEnd;
        return;
      }
      if (inSelection) {
        _downWasSelection = true;
        _activePointer = e.pointer;
        _mode = _DragMode.tap;
        return;
      }
    }

    _activePointer = e.pointer;
    _mode = _DragMode.pending;
    _pressPos = local;
    _downGlobal = e.position;
    _pressTimer = Timer(_pressDelay, _onPressTimeout);
  }

  void _onPressTimeout() {
    _pressTimer = null;
    if (!mounted || _mode != _DragMode.pending) return;
    final RenderParagraph? rp = _paragraph;
    if (rp == null) return;
    final int idx = _charIndexAt(rp, _pressPos);
    _anchor = idx;
    _mode = _DragMode.selecting;
    // 本次手势由长按触发，松手时的 tap 回调不得清除刚建立的选区。
    _downWasSelection = true;
    HapticFeedback.selectionClick();
    widget.onActivated();
    setState(() {
      _sel = TextSelection(baseOffset: idx, extentOffset: idx + 1);
    });
    _refreshRects();
  }

  void _onPointerMove(PointerMoveEvent e) {
    if (e.pointer != _activePointer) return;
    final Offset? local = _toLocal(e.position);
    if (local == null) return;
    switch (_mode) {
      case _DragMode.none:
      case _DragMode.tap:
        return;
      case _DragMode.pending:
        if ((e.position - _downGlobal).distance > kTouchSlop) {
          _resetPointer();
        }
        return;
      case _DragMode.selecting:
        final RenderParagraph? rp = _paragraph;
        final TextSelection? sel = _sel;
        if (rp == null || sel == null) return;
        final int idx = _charIndexAt(rp, local);
        final int s = idx < _anchor ? idx : _anchor;
        final int e2 = idx < _anchor ? _anchor + 1 : idx + 1;
        if (sel.start == s && sel.end == e2) return;
        setState(() => _sel = TextSelection(baseOffset: s, extentOffset: e2));
        _refreshRects();
        return;
      case _DragMode.dragStart:
      case _DragMode.dragEnd:
        final RenderParagraph? rp = _paragraph;
        final TextSelection? sel = _sel;
        if (rp == null || sel == null) return;
        if (!_dragReported) {
          _dragReported = true;
          widget.onDragging();
        }
        final int idx = _charIndexAt(rp, local);
        int s = sel.start;
        int e2 = sel.end;
        if (_mode == _DragMode.dragStart) {
          s = idx.clamp(0, e2 - 1);
        } else {
          e2 = (idx + 1).clamp(s + 1, _unitCount);
        }
        if (s == sel.start && e2 == sel.end) return;
        setState(() => _sel = TextSelection(baseOffset: s, extentOffset: e2));
        _refreshRects();
        return;
    }
  }

  void _onPointerUp(PointerEvent e) {
    if (e.pointer != _activePointer) return;
    final _DragMode finished = _mode;
    final bool dragged = _dragReported;
    final bool wasHandle = _hitHandle;
    _resetPointer();
    if (e is PointerCancelEvent) return;
    if (finished == _DragMode.selecting) {
      _emitSettled();
      return;
    }
    if ((finished == _DragMode.dragStart || finished == _DragMode.dragEnd) &&
        (dragged || wasHandle)) {
      _emitSettled();
    }
  }

  String _quoteOf(TextSelection sel) {
    if (widget.pinyinMode) {
      final int n = widget.text.runes.length;
      final int s = sel.start.clamp(0, n);
      final int e = sel.end.clamp(0, n);
      if (e <= s) return '';
      final List<int> runes = widget.text.runes.toList(growable: false);
      return String.fromCharCodes(runes.sublist(s, e)).trim();
    }
    final int n = _displayText.length;
    final int s = sel.start.clamp(0, n);
    final int e = sel.end.clamp(0, n);
    if (e <= s) return '';
    return _displayText.substring(s, e).trim();
  }

  void _emitSettled() {
    final TextSelection? sel = _sel;
    if (sel == null || sel.isCollapsed) return;
    final String quote = _quoteOf(sel);
    if (quote.isEmpty) return;
    final RenderBox? rb = context.findRenderObject() as RenderBox?;
    if (rb == null) return;
    Rect localRect;
    if (_rects.isNotEmpty) {
      Rect r = _rects.first;
      for (final Rect x in _rects) {
        r = r.expandToInclude(x);
      }
      localRect = r;
    } else {
      localRect = Rect.fromLTWH(0, 0, rb.size.width, 20);
    }
    final Offset tl = rb.localToGlobal(localRect.topLeft);
    final Offset br = rb.localToGlobal(localRect.bottomRight);
    widget.onSettled(quote, Rect.fromPoints(tl, br));
  }

  void _onTap() {
    if (_downWasSelection) return;
    // 点按到波浪线标注位置 → 定位到该标注（显示引文与批注）
    final int? tapped = _charAtPressPos();
    if (tapped != null && _isWavy(tapped)) {
      final Offset localPos = _pressPos;
      final String tappedText = widget.text;
      widget.onTapMark?.call(tapped, localPos, tappedText);
      return;
    }
    widget.onDismiss();
  }

  /// 用按下的位置估算 tap 命中的字符下标（tap 与 press 基本同位）。
  int? _charAtPressPos() {
    final RenderParagraph? rp = _paragraph;
    if (rp == null) return null;
    final int n = _unitCount;
    if (n <= 0) return null;
    return _charIndexAt(rp, _pressPos);
  }

  /// 该字符是否落在可点击的标注/笔记引用范围内。
  bool _isWavy(int charIndex) {
    for (final PinyinRunStyle r in widget.runs) {
      if (r.tappable && charIndex >= r.start && charIndex < r.end) {
        return true;
      }
    }
    return false;
  }

  Widget _buildPlainText() {
    final TextStyle base = TextStyle(
      fontFamily: widget.family,
      fontSize: widget.fontSize,
      fontWeight: widget.fontWeight,
      height: widget.lineHeight,
      color: widget.color,
    );
    final List<PinyinRunStyle> runs = widget.runs;
    if (runs.isEmpty) {
      return Text(_displayText, key: _rpKey, style: base);
    }
    final List<InlineSpan> spans = <InlineSpan>[];
    final String prefix = widget.indent ? '　　' : '';
    if (prefix.isNotEmpty) {
      spans.add(TextSpan(text: prefix));
    }
    final List<int> runes = widget.text.runes.toList(growable: false);
    for (int i = 0; i < runes.length; i++) {
      Color? color;
      Color? background;
      bool underline = false;
      Color? wavy;
      for (final PinyinRunStyle r in runs) {
        if (i >= r.start && i < r.end) {
          if (r.color != null) color = r.color;
          if (r.background != null) background = r.background;
          if (r.underline) underline = true;
          if (r.wavyColor != null) wavy = r.wavyColor;
        }
      }
      final bool wavyLine = wavy != null;
      spans.add(TextSpan(
        text: String.fromCharCode(runes[i]),
        style: (color == null &&
                background == null &&
                !underline &&
                !wavyLine)
            ? null
            : TextStyle(
                color: color,
                backgroundColor: background,
                decoration: (wavyLine || underline)
                    ? TextDecoration.underline
                    : null,
                decorationColor: wavy ?? color,
                decorationStyle: wavyLine
                    ? TextDecorationStyle.wavy
                    : TextDecorationStyle.solid,
                decorationThickness: wavyLine ? 1.2 : null,
              ),
      ));
    }
    return Text.rich(
      TextSpan(children: spans),
      key: _rpKey,
      style: base,
    );
  }

  Widget _buildHandle(Rect r, bool isStart) {
    final Offset center = isStart
        ? Offset(r.left + 4, r.top + 4)
        : Offset(r.right - 6, r.bottom - 6);
    return Positioned(
      left: center.dx - 18,
      top: center.dy - 18,
      width: 36,
      height: 36,
      child: IgnorePointer(
        child: Center(
          child: Container(
            width: 18,
            height: 18,
            decoration: BoxDecoration(
              color: kCinnabar,
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white, width: 2.2),
              boxShadow: const <BoxShadow>[
                BoxShadow(
                  color: Color(0x44000000),
                  blurRadius: 4,
                  offset: Offset(0, 1),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final Widget textWidget = widget.pinyinMode
        ? PinyinText(
            richKey: _rpKey,
            text: widget.text,
            fontSize: widget.fontSize,
            lineHeight: widget.lineHeight,
            color: widget.color,
            family: widget.family,
            fontWeight: widget.fontWeight,
            runs: widget.runs,
          )
        : _buildPlainText();

    final bool hasSel = _sel != null && _sel!.start < _sel!.end;
    final List<Rect> rects = _rects;

    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: _onPointerDown,
      onPointerMove: _onPointerMove,
      onPointerUp: _onPointerUp,
      onPointerCancel: _onPointerUp,
      child: Stack(
        clipBehavior: Clip.none,
        children: <Widget>[
          // 选区高亮（位于文字下方）
          if (hasSel && rects.isNotEmpty)
            Positioned.fill(
              child: IgnorePointer(
                child: CustomPaint(
                  painter: _SelectionPainter(rects: rects),
                ),
              ),
            ),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: _onTap,
            child: textWidget,
          ),
          // 选区两端拖动手柄（仅视觉，拖动由外层 Listener 统一处理）
          if (hasSel && rects.isNotEmpty && widget.active) ...<Widget>[
            _buildHandle(rects.first, true),
            _buildHandle(rects.last, false),
          ],
        ],
      ),
    );
  }
}

class _SelectionPainter extends CustomPainter {
  const _SelectionPainter({required this.rects});

  final List<Rect> rects;

  @override
  void paint(Canvas canvas, Size size) {
    final Paint paint = Paint()
      ..color = kCinnabar.withValues(alpha: 0.2);
    for (final Rect r in rects) {
      canvas.drawRect(r.inflate(1), paint);
    }
  }

  @override
  bool shouldRepaint(covariant _SelectionPainter oldDelegate) =>
      !_sameRects(oldDelegate.rects, rects);

  static bool _sameRects(List<Rect> a, List<Rect> b) {
    if (a.length != b.length) return false;
    for (int i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}
