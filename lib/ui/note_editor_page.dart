import 'dart:convert';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../data/notes_store.dart';
import '../theme.dart';
import 'ink_note_page.dart';
import 'widgets/input_assist_bar.dart';

/// 富笔记编辑器：标题、正文、引用原文、图片（相册/拍照）、网址、参考资料、
/// 从手机导入 .txt/.md 文本，或切换到「手写笔记」。
class NoteEditorPage extends StatefulWidget {
  const NoteEditorPage({
    super.key,
    this.note,
    required this.bookId,
    required this.bookTitle,
    this.sectionIndex = -1,
    this.sectionTitle = '',
    this.quote = '',
  });

  final Note? note;
  final int bookId;
  final String bookTitle;
  final int sectionIndex;
  final String sectionTitle;
  final String quote;

  @override
  State<NoteEditorPage> createState() => _NoteEditorPageState();
}

class _NoteEditorPageState extends State<NoteEditorPage> {
  late final TextEditingController _titleCtrl;
  late final TextEditingController _textCtrl;
  late String _quote;
  late List<String> _images;
  late List<NoteLink> _links;
  late List<String> _refs;
  late final String _initialTitle;
  late final String _initialText;
  late final String _initialQuote;
  late final List<String> _initialImages;
  late final List<NoteLink> _initialLinks;
  late final List<String> _initialRefs;
  bool _saving = false;
  bool _confirmingExit = false;

  bool get _editing => widget.note != null;

  @override
  void initState() {
    super.initState();
    final Note? n = widget.note;
    _titleCtrl = TextEditingController(text: n?.title ?? '');
    _textCtrl = TextEditingController(text: n?.text ?? '');
    _quote = widget.quote.isNotEmpty ? widget.quote : (n?.quote ?? '');
    _images = List<String>.from(n?.images ?? const <String>[]);
    _links = List<NoteLink>.from(n?.links ?? const <NoteLink>[]);
    _refs = List<String>.from(n?.refs ?? const <String>[]);
    _initialTitle = _titleCtrl.text;
    _initialText = _textCtrl.text;
    _initialQuote = _quote;
    _initialImages = List<String>.from(_images);
    _initialLinks = List<NoteLink>.from(_links);
    _initialRefs = List<String>.from(_refs);
  }

  bool _sameStrings(List<String> a, List<String> b) {
    if (a.length != b.length) return false;
    for (int i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  bool get _hasChanges {
    if (_titleCtrl.text != _initialTitle ||
        _textCtrl.text != _initialText ||
        _quote != _initialQuote) {
      return true;
    }
    if (!_sameStrings(_images, _initialImages)) return true;
    if (!_sameStrings(_refs, _initialRefs)) return true;
    if (_links.length != _initialLinks.length) return true;
    for (int i = 0; i < _links.length; i++) {
      if (_links[i].title != _initialLinks[i].title ||
          _links[i].url != _initialLinks[i].url) {
        return true;
      }
    }
    return false;
  }

  Future<void> _handleExitRequest() async {
    if (_saving || _confirmingExit) return;
    if (!_hasChanges) {
      if (mounted) Navigator.of(context).pop();
      return;
    }
    _confirmingExit = true;
    final bool? discard = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: const Text('放弃未保存的内容？'),
        content: const Text('当前笔记还没有保存，返回后输入的内容会丢失。'),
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

  @override
  void dispose() {
    _titleCtrl.dispose();
    _textCtrl.dispose();
    super.dispose();
  }

  Future<void> _addImageSheet() async {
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
      final ImagePicker picker = ImagePicker();
      final XFile? x = await picker.pickImage(
        source: source,
        maxWidth: 2200,
        imageQuality: 88,
      );
      if (x == null) return;
      final String name = x.name.contains('.')
          ? x.name.split('.').last
          : x.path.split('.').last;
      final String saved =
          await NotesStore.instance.importMedia(x.path, name);
      if (!mounted) return;
      setState(() => _images.add(saved));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('选择图片失败：$e')),
      );
    }
  }

  Future<void> _insertLinkDialog() async {
    final TextEditingController titleCtrl = TextEditingController();
    final TextEditingController urlCtrl = TextEditingController();
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: const Text('插入网址'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            TextField(
              controller: titleCtrl,
              decoration: const InputDecoration(
                labelText: '标题（可选）',
                hintText: '例如：中国中医药报',
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: urlCtrl,
              keyboardType: TextInputType.url,
              decoration: const InputDecoration(
                labelText: '网址',
                hintText: 'https://…',
              ),
            ),
          ],
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('添加'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    String url = urlCtrl.text.trim();
    if (url.isEmpty) return;
    if (!url.startsWith('http://') && !url.startsWith('https://')) {
      url = 'https://$url';
    }
    String title = titleCtrl.text.trim();
    if (title.isEmpty) title = url;
    if (!mounted) return;
    setState(() => _links.add(NoteLink(title: title, url: url)));
  }

  Future<void> _insertRefDialog() async {
    final TextEditingController refCtrl = TextEditingController();
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: const Text('插入引用'),
        content: TextField(
          controller: refCtrl,
          autofocus: true,
          maxLines: 3,
          decoration: const InputDecoration(
            hintText: '引用文字 / 出处，例如：《伤寒论·辨太阳病脉证并治》',
          ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('添加'),
          ),
        ],
      ),
    );
    final String ref = refCtrl.text.trim();
    if (ok != true || ref.isEmpty) return;
    if (!mounted) return;
    setState(() => _refs.add(ref));
  }

  Future<void> _importTextFile() async {
    try {
      const XTypeGroup group = XTypeGroup(
        label: '文本文件',
        extensions: <String>['txt', 'md', 'markdown', 'text'],
      );
      final XFile? file = await openFile(acceptedTypeGroups: <XTypeGroup>[group]);
      if (file == null) return;
      final List<int> bytes = await file.readAsBytes();
      String content = utf8.decode(bytes, allowMalformed: true).trim();
      if (content.isEmpty) return;
      // 简单解析：首行是 Markdown 标题时提取为笔记标题
      final List<String> lines = content.split('\n');
      if (_titleCtrl.text.trim().isEmpty &&
          lines.length > 1 &&
          lines.first.trimLeft().startsWith('#')) {
        _titleCtrl.text =
            lines.first.replaceFirst(RegExp(r'^#+\s*'), '').trim();
        content = lines.sublist(1).join('\n').trim();
      }
      if (!mounted) return;
      setState(() {
        final String cur = _textCtrl.text.trim();
        _textCtrl.text = cur.isEmpty ? content : '$cur\n\n$content';
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('已导入文本内容')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('导入失败：$e')),
      );
    }
  }

  Future<void> _save() async {
    if (_saving) return;
    final String title = _titleCtrl.text.trim();
    final String text = _textCtrl.text.trim();
    if (title.isEmpty &&
        text.isEmpty &&
        _images.isEmpty &&
        _links.isEmpty &&
        _refs.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('请先写点内容，或插入图片/链接/引用')),
      );
      return;
    }
    setState(() => _saving = true);
    final Note? existing = widget.note;
    if (existing != null) {
      existing.title = title;
      existing.text = text;
      existing.quote = _quote.trim();
      existing.images
        ..clear()
        ..addAll(_images);
      existing.links
        ..clear()
        ..addAll(_links);
      existing.refs
        ..clear()
        ..addAll(_refs);
      await NotesStore.instance.update(existing);
    } else {
      await NotesStore.instance.add(Note(
        id: DateTime.now().microsecondsSinceEpoch.toString(),
        bookId: widget.bookId,
        bookTitle: widget.bookTitle,
        sectionIndex: widget.sectionIndex,
        sectionTitle: widget.sectionTitle,
        isInk: false,
        kind: Note.kindNote,
        title: title,
        text: text,
        quote: _quote.trim(),
        images: List<String>.from(_images),
        links: List<NoteLink>.from(_links),
        refs: List<String>.from(_refs),
      ));
    }
    if (!mounted) return;
    Navigator.of(context).pop(true);
  }

  void _toInk() {
    if (_editing) return;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => InkNotePage(
          bookId: widget.bookId,
          bookTitle: widget.bookTitle,
          sectionIndex: widget.sectionIndex,
          sectionTitle: widget.sectionTitle,
          quote: _quote,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return PopScope<Object?>(
      canPop: false,
      onPopInvokedWithResult: (bool didPop, Object? result) {
        if (didPop) return;
        _handleExitRequest();
      },
      child: Scaffold(
      backgroundColor: kPaper,
      appBar: AppBar(
        title: Text(_editing ? '编辑笔记' : '写笔记'),
        actions: <Widget>[
          TextButton(
            onPressed: _saving ? null : _save,
            child: const Text('保存'),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(
            20,
            10,
            20,
            24 + MediaQuery.of(context).viewInsets.bottom,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Container(width: 3, height: 12, color: kCinnabar),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      widget.sectionTitle.isEmpty
                          ? '《${widget.bookTitle}》'
                          : '《${widget.bookTitle}》 · ${widget.sectionTitle}',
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
              if (_quote.isNotEmpty) ...<Widget>[
                const SizedBox(height: 10),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                  decoration: BoxDecoration(
                    color: kPaperDeep.withValues(alpha: 0.55),
                    border: const Border(
                      left: BorderSide(color: kCinnabar, width: 3),
                    ),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Expanded(
                        child: Text(
                          '「${_quote.trim()}」',
                          maxLines: 4,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontFamily: kSerifFamily,
                            fontSize: 12.5,
                            height: 1.6,
                            color: kInkSoft,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: '移除引用',
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(Icons.close, size: 15),
                        color: kInkSoft,
                        onPressed: () => setState(() => _quote = ''),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 10),
              TextField(
                controller: _titleCtrl,
                style: const TextStyle(
                  fontFamily: kSerifFamily,
                  fontSize: 19,
                  fontWeight: FontWeight.w600,
                  color: kInk,
                ),
                decoration: const InputDecoration(
                  hintText: '标题（可选）',
                  border: InputBorder.none,
                  contentPadding: EdgeInsets.symmetric(vertical: 6),
                ),
              ),
              const Divider(height: 10),
              TextField(
                controller: _textCtrl,
                minLines: 6,
                maxLines: null,
                keyboardType: TextInputType.multiline,
                style: const TextStyle(
                  fontFamily: 'NoteHand',
                  fontSize: 19,
                  height: 1.65,
                  color: kInk,
                ),
                decoration: const InputDecoration(
                  hintText: '写下你的笔记内容…（可直接粘贴文字）',
                  border: InputBorder.none,
                ),
              ),
              const SizedBox(height: 8),
              InputAssistBar(
                controller: _textCtrl,
                onInserted: () => setState(() {}),
              ),
              if (_images.isNotEmpty) ...<Widget>[
                const SizedBox(height: 12),
                const Text(
                  '图片',
                  style: TextStyle(fontSize: 12, color: kInkSoft),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: <Widget>[
                    for (int i = 0; i < _images.length; i++)
                      Stack(
                        children: <Widget>[
                          ClipRRect(
                            borderRadius: BorderRadius.circular(6),
                            child: Image.file(
                              File(_images[i]),
                              width: 96,
                              height: 96,
                              fit: BoxFit.cover,
                              errorBuilder: (_, _, _) => Container(
                                width: 96,
                                height: 96,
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
                                padding: const EdgeInsets.all(3),
                                decoration: const BoxDecoration(
                                  color: Color(0xAA26211B),
                                  shape: BoxShape.circle,
                                ),
                                child: const Icon(
                                  Icons.close,
                                  size: 13,
                                  color: kPaper,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                  ],
                ),
              ],
              if (_links.isNotEmpty) ...<Widget>[
                const SizedBox(height: 12),
                const Text(
                  '嵌入网址',
                  style: TextStyle(fontSize: 12, color: kInkSoft),
                ),
                for (int i = 0; i < _links.length; i++)
                  Container(
                    margin: const EdgeInsets.only(top: 6),
                    padding: const EdgeInsets.fromLTRB(10, 6, 4, 6),
                    decoration: BoxDecoration(
                      color: kPaperDeep.withValues(alpha: 0.45),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Row(
                      children: <Widget>[
                        const Icon(Icons.link, size: 16, color: kJade),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Text(
                                _links[i].title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 13,
                                  color: kInk,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                              Text(
                                _links[i].url,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: kInkSoft,
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          icon: const Icon(Icons.close, size: 15),
                          color: kInkSoft,
                          onPressed: () => setState(() => _links.removeAt(i)),
                        ),
                      ],
                    ),
                  ),
              ],
              if (_refs.isNotEmpty) ...<Widget>[
                const SizedBox(height: 12),
                const Text(
                  '引用资料',
                  style: TextStyle(fontSize: 12, color: kInkSoft),
                ),
                for (int i = 0; i < _refs.length; i++)
                  Container(
                    margin: const EdgeInsets.only(top: 6),
                    padding: const EdgeInsets.fromLTRB(10, 7, 4, 7),
                    decoration: BoxDecoration(
                      color: kPaperDeep.withValues(alpha: 0.45),
                      borderRadius: BorderRadius.circular(6),
                      border: Border(
                        left: BorderSide(
                          color: kCinnabar.withValues(alpha: 0.6),
                          width: 2.5,
                        ),
                      ),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Expanded(
                          child: Text(
                            _refs[i],
                            style: const TextStyle(
                              fontFamily: kSerifFamily,
                              fontSize: 12.5,
                              height: 1.6,
                              color: kInkSoft,
                            ),
                          ),
                        ),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          icon: const Icon(Icons.close, size: 15),
                          color: kInkSoft,
                          onPressed: () => setState(() => _refs.removeAt(i)),
                        ),
                      ],
                    ),
                  ),
              ],
              const SizedBox(height: 18),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: <Widget>[
                  _toolBtn(Icons.add_photo_alternate_outlined, '图片', _addImageSheet),
                  _toolBtn(Icons.link, '网址', _insertLinkDialog),
                  _toolBtn(Icons.format_quote, '引用', _insertRefDialog),
                  _toolBtn(Icons.file_open_outlined, '导入文本', _importTextFile),
                  if (!_editing)
                    _toolBtn(Icons.draw_outlined, '手写', _toInk),
                ],
              ),
              const SizedBox(height: 10),
              const Text(
                '提示：图片可从相册或拍照导入；文本支持从手机选择 .txt / .md 文件导入；'
                '网址与引用均可随笔记一起导出为 PDF / Markdown。',
                style: TextStyle(fontSize: 11, height: 1.6, color: kInkSoft),
              ),
            ],
          ),
        ),
      ),
      ),
    );
  }

  Widget _toolBtn(IconData icon, String label, VoidCallback onTap) {
    return OutlinedButton.icon(
      style: OutlinedButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        visualDensity: VisualDensity.compact,
      ),
      icon: Icon(icon, size: 17),
      label: Text(label, style: const TextStyle(fontSize: 13)),
      onPressed: onTap,
    );
  }
}
