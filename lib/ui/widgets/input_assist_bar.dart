import 'dart:async';

import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:speech_to_text/speech_recognition_error.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart' as stt;

import '../../data/ocr_service.dart';
import '../../data/offline_asr.dart';
import '../../data/voice_recognizer.dart';
import '../../theme.dart';
import 'sheet_frame.dart';

/// 输入助手：语音转文字 + 图片识字（OCR）。
/// 识别完成后不会直接写入输入框，而是先弹出确认/编辑面板，
/// 用户确认后才会把文字追加到 [controller]（批注或笔记），取消则不改动原内容。
class InputAssistBar extends StatefulWidget {
  const InputAssistBar({
    super.key,
    required this.controller,
    this.onInserted,
    this.floating = false,
  });

  final TextEditingController controller;

  /// 文字插入后回调（可用于滚动、刷新等）。
  final VoidCallback? onInserted;

  /// 悬浮模式：全屏编辑时显示为悬浮的「语音识别 / 图片识别」按钮。
  final bool floating;

  @override
  State<InputAssistBar> createState() => _InputAssistBarState();
}

class _InputAssistBarState extends State<InputAssistBar> {
  bool _ocrBusy = false;
  String? _tip;
  bool _tipIsError = false;

  /// 点击语音/图片识字前记录用户光标或选区，识别结果确认后插入到该位置。
  TextSelection _insertSelection = const TextSelection.collapsed(offset: -1);

  void _captureCursor() {
    final TextSelection sel = widget.controller.selection;
    _insertSelection = sel.isValid
        ? sel
        : TextSelection.collapsed(offset: widget.controller.text.length);
  }

  void _insertText(String text) {
    final String cur = widget.controller.text;
    final TextSelection sel = _insertSelection;
    int start;
    int end;
    if (sel.isValid) {
      start = sel.start.clamp(0, cur.length).toInt();
      end = sel.end.clamp(0, cur.length).toInt();
    } else {
      start = cur.length;
      end = cur.length;
    }
    if (start > end) {
      final int t = start;
      start = end;
      end = t;
    }
    // 仅在紧接末尾追加时保留换行分隔；光标在中间或选中文字时按光标精确插入/替换
    String payload = text;
    if (start == end &&
        start == cur.length &&
        cur.isNotEmpty &&
        !cur.endsWith('\n')) {
      payload = '\n$text';
    }
    final String next = cur.replaceRange(start, end, payload);
    final int cursor = start + payload.length;
    widget.controller.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: cursor),
    );
    widget.onInserted?.call();
  }

  void _setTip(String? tip, {bool error = false}) {
    if (!mounted) return;
    setState(() {
      _tip = tip;
      _tipIsError = error;
    });
  }

  String _shortError(Object e) {
    final String s = e.toString();
    return s.length > 60 ? '${s.substring(0, 60)}…' : s;
  }

  Future<void> _startVoice() async {
    if (_ocrBusy) return;
    _captureCursor();
    final String? text = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: kPaper,
      shape: kSheetShape,
      builder: (BuildContext ctx) => const _VoiceInputSheet(),
    );
    if (!mounted) return;
    if (text == null || text.trim().isEmpty) {
      _setTip('已取消');
      return;
    }
    _insertText(text.trim());
    _setTip('已插入');
  }

  Future<void> _pickAndOcr() async {
    if (_ocrBusy) return;
    _captureCursor();
    final ImageSource? source = await showModalBottomSheet<ImageSource>(
      context: context,
      backgroundColor: kPaper,
      shape: kSheetShape,
      builder: (BuildContext ctx) => SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 14, 20, 6),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  '图片识字',
                  style: TextStyle(
                    fontFamily: kSerifFamily,
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: kInk,
                  ),
                ),
              ),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_outlined, color: kJade),
              title: const Text('从相册选择图片'),
              onTap: () => Navigator.of(ctx).pop(ImageSource.gallery),
            ),
            ListTile(
              leading: const Icon(Icons.photo_camera_outlined, color: kJade),
              title: const Text('拍照识别'),
              onTap: () => Navigator.of(ctx).pop(ImageSource.camera),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (source == null || !mounted) return;
    XFile? picked;
    try {
      picked = await ImagePicker().pickImage(
        source: source,
        maxWidth: 2200,
        imageQuality: 92,
      );
    } catch (e) {
      _setTip('选择图片失败：${_shortError(e)}', error: true);
      return;
    }
    if (picked == null || !mounted) return;
    setState(() {
      _ocrBusy = true;
      _tip = '正在识别…';
      _tipIsError = false;
    });
    final String recognized;
    try {
      recognized = (await recognizeTextFromImage(picked.path)).trim();
    } catch (e) {
      if (!mounted) return;
      setState(() => _ocrBusy = false);
      _setTip('图片识字失败：${_shortError(e)}', error: true);
      return;
    }
    if (!mounted) return;
    if (recognized.isEmpty) {
      setState(() => _ocrBusy = false);
      _setTip('未识别到文字', error: true);
      return;
    }
    // 先让用户确认/修改识别结果，确认后才插入
    final String? confirmed = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: kPaper,
      shape: kSheetShape,
      builder: (BuildContext ctx) => _DraftReviewSheet(
        title: '图片识字结果',
        icon: Icons.document_scanner_outlined,
        initialText: recognized,
        hint: '可修改后插入',
      ),
    );
    if (!mounted) return;
    setState(() => _ocrBusy = false);
    if (confirmed == null || confirmed.trim().isEmpty) {
      _setTip('已取消');
      return;
    }
    final String result = confirmed.trim();
    _insertText(result);
    _setTip('已插入 ${result.replaceAll('\n', '').length} 个字');
  }

  @override
  Widget build(BuildContext context) {
    if (widget.floating) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: <Widget>[
          _FloatingAssistButton(
            icon: Icons.mic_none_outlined,
            label: '语音识别',
            busy: false,
            onTap: _ocrBusy ? null : _startVoice,
          ),
          const SizedBox(height: 10),
          _FloatingAssistButton(
            icon: Icons.image_outlined,
            label: _ocrBusy ? '识别中…' : '图片识别',
            busy: _ocrBusy,
            onTap: _ocrBusy ? null : _pickAndOcr,
          ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Wrap(
          spacing: 8,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: <Widget>[
            _AssistButton(
              icon: Icons.mic_none_outlined,
              label: '语音输入',
              active: false,
              busy: false,
              color: kJade,
              onTap: _ocrBusy ? null : _startVoice,
            ),
            _AssistButton(
              icon: Icons.document_scanner_outlined,
              label: _ocrBusy ? '识别中…' : '图片识字',
              active: false,
              busy: _ocrBusy,
              color: kJade,
              onTap: _ocrBusy ? null : _pickAndOcr,
            ),
          ],
        ),
        if (_tip != null)
          Padding(
            padding: const EdgeInsets.only(top: 5),
            child: Text(
              _tip!,
              style: TextStyle(
                fontSize: 11,
                height: 1.4,
                color: _tipIsError ? kCinnabar : kInkSoft,
              ),
            ),
          ),
      ],
    );
  }
}

/// 悬浮模式下的识别按钮（语音识别 / 图片识别）。
class _FloatingAssistButton extends StatelessWidget {
  const _FloatingAssistButton({
    required this.icon,
    required this.label,
    required this.busy,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool busy;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: kPaper,
      elevation: 4,
      shadowColor: const Color(0x55000000),
      shape: const StadiumBorder(),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              if (busy)
                const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: kJade,
                  ),
                )
              else
                Icon(icon, size: 18, color: kJade),
              const SizedBox(width: 6),
              Text(
                label,
                style: const TextStyle(
                  fontFamily: kSerifFamily,
                  fontSize: 13,
                  color: kInk,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 通用识别结果确认/编辑面板：返回修改后的文字；取消返回 null。
class _DraftReviewSheet extends StatefulWidget {
  const _DraftReviewSheet({
    required this.title,
    required this.icon,
    required this.initialText,
    required this.hint,
  });

  final String title;
  final IconData icon;
  final String initialText;
  final String hint;

  @override
  State<_DraftReviewSheet> createState() => _DraftReviewSheetState();
}

class _DraftReviewSheetState extends State<_DraftReviewSheet> {
  late final TextEditingController _ctrl = TextEditingController(
    text: widget.initialText,
  );

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _confirm() {
    final String text = _ctrl.text.trim();
    if (text.isEmpty) return;
    Navigator.of(context).pop(text);
  }

  @override
  Widget build(BuildContext context) {
    final bool hasText = _ctrl.text.trim().isNotEmpty;
    return SheetFrame(
      body: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(widget.icon, size: 18, color: kJade),
              const SizedBox(width: 6),
              Text(
                widget.title,
                style: const TextStyle(
                  fontFamily: kSerifFamily,
                  fontSize: 17,
                  fontWeight: FontWeight.w600,
                  color: kInk,
                ),
              ),
              const Spacer(),
              IconButton(
                icon: const Icon(Icons.close, size: 19),
                color: kInkSoft,
                onPressed: () => Navigator.of(context).pop(),
              ),
            ],
          ),
          Text(
            widget.hint,
            style: const TextStyle(fontSize: 12, height: 1.4, color: kInkSoft),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _ctrl,
            minLines: 3,
            maxLines: 6,
            onChanged: (_) => setState(() {}),
            style: const TextStyle(
              fontFamily: kSerifFamily,
              fontSize: 15,
              height: 1.65,
              color: kInk,
            ),
            decoration: InputDecoration(
              filled: true,
              fillColor: kPaperDeep.withValues(alpha: 0.35),
              contentPadding: const EdgeInsets.all(12),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: const BorderSide(color: kPaperDeep),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: const BorderSide(color: kJade, width: 1.2),
              ),
            ),
          ),
        ],
      ),
      footer: Row(
        children: <Widget>[
          const Spacer(),
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('取消'),
          ),
          const SizedBox(width: 8),
          FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: kJade,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
            ),
            onPressed: hasText ? _confirm : null,
            icon: const Icon(Icons.check_circle_outline, size: 18),
            label: const Text('确认插入'),
          ),
        ],
      ),
    );
  }
}

/// 语音输入面板：实时显示识别结果（不直接写入原输入框），
/// 停止后可修改文字，点击「确认插入」才返回结果。
class _VoiceInputSheet extends StatefulWidget {
  const _VoiceInputSheet();

  @override
  State<_VoiceInputSheet> createState() => _VoiceInputSheetState();
}

class _VoiceInputSheetState extends State<_VoiceInputSheet> {
  final TextEditingController _draftCtrl = TextEditingController();
  final FocusNode _draftFocus = FocusNode();
  bool _starting = true;
  bool _listening = false;
  bool _startAborted = false;
  bool _error = false;
  bool _userEdited = false;
  bool _systemMode = false;
  bool _intentAvailable = true;
  bool _embeddedStarted = false;
  bool _sawAnyResult = false;
  bool _userStopped = false;
  bool _systemDialogLaunched = false;
  bool _offlineActive = false;
  Timer? _zeroResultWatchdog;
  DateTime? _listenStartedAt;
  String _status = '正在准备…';

  static const Duration _zeroResultTimeout = Duration(seconds: 15);

  @override
  void initState() {
    super.initState();
    _initFlow();
  }

  /// 优先使用内置离线语音识别模型（sherpa-onnx 中文流式识别）：
  /// 不依赖系统语音服务与网络，华为/荣耀等无 GMS 机型也能直接识别。
  /// 仅当离线模型加载失败时，才回退到系统语音识别链路。
  Future<void> _initFlow() async {
    if (!mounted) return;
    setState(() {
      _starting = true;
      _listening = false;
      _error = false;
      _status = '正在准备…';
    });
    try {
      await OfflineAsr.instance.start(
        onText: _onOfflineText,
        onState: _onOfflineState,
        onError: _onOfflineError,
      );
      if (!mounted) {
        OfflineAsr.instance.cancel();
        return;
      }
      _offlineActive = true;
      _listenStartedAt = DateTime.now();
      setState(() {
        _starting = false;
        _listening = true;
        _error = false;
        _status = '请说话…';
      });
    } catch (_) {
      if (!mounted) return;
      _offlineActive = false;
      await _initSystemFlow();
    }
  }

  void _onOfflineText(String text) {
    if (!mounted) return;
    final String value = text.trim();
    if (value.isEmpty) return;
    if (_draftCtrl.text == value) return;
    _draftCtrl.value = TextEditingValue(
      text: value,
      selection: TextSelection.collapsed(offset: value.length),
    );
    if (!_listening && !_starting) {
      setState(() {
        if (!_error) {
          _status = '识别完成';
        }
      });
    }
  }

  void _onOfflineState(bool listening) {
    if (!mounted) return;
    if (!listening) {
      setState(() {
        _listening = false;
        _starting = false;
        _offlineActive = false;
        if (!_error) {
          _status = _draftCtrl.text.trim().isEmpty ? '未识别到文字' : '识别完成';
        }
      });
    }
  }

  void _onOfflineError(String message) {
    if (!mounted) return;
    _offlineActive = false;
    OfflineAsr.instance.cancel();
    setState(() {
      _listening = false;
      _starting = false;
      _error = true;
      _status = message;
    });
  }

  /// 离线模型不可用时的兜底：系统内嵌语音识别 → 系统语音弹窗 → 键盘语音。
  Future<void> _initSystemFlow() async {
    Map<dynamic, dynamic>? support;
    try {
      const MethodChannel channel = MethodChannel(
        'com.zhongyi.tcm_books/speech',
      );
      support = await channel.invokeMethod<Map<dynamic, dynamic>>(
        'speechSupport',
      );
    } catch (_) {
      support = null;
    }
    if (!mounted) return;
    _intentAvailable = support?['intentAvailable'] != false;
    await _start();
  }

  void _cancelWatchdog() {
    _zeroResultWatchdog?.cancel();
    _zeroResultWatchdog = null;
  }

  /// 内嵌识别进入聆听后，若 [_zeroResultTimeout] 内没收到任何文字，
  /// 说明系统引擎并未真正工作，自动切到系统语音弹窗，避免重复空等。
  void _armZeroResultWatchdog() {
    _cancelWatchdog();
    _zeroResultWatchdog = Timer(_zeroResultTimeout, () {
      if (!mounted || _systemMode || !_listening) return;
      if (_sawAnyResult || _userStopped || _userEdited) return;
      _enterSystemMode(
        _zeroResultMessage,
        launchSystemSpeech: _intentAvailable,
      );
    });
  }

  static const String _zeroResultMessage = '正在切换系统语音…';

  /// 切到系统语音弹窗 / 键盘语音兜底模式。
  void _enterSystemMode(
    String status, {
    bool resetAbort = true,
    bool launchSystemSpeech = false,
  }) {
    if (!mounted) return;
    _cancelWatchdog();
    if (_embeddedStarted) {
      _embeddedStarted = false;
      VoiceRecognizer.instance.cancelSession();
    }
    setState(() {
      _systemMode = true;
      _starting = false;
      _listening = false;
      _error = false;
      if (resetAbort) _startAborted = true;
      _status = status;
    });
    if (launchSystemSpeech && !_systemDialogLaunched) {
      // 直接拉起系统语音输入弹窗：用户点一下语音按钮即可说话，无需再找键盘麦克风
      WidgetsBinding.instance.addPostFrameCallback((_) {
        Future<void>.delayed(const Duration(milliseconds: 120), () {
          if (mounted && !_systemDialogLaunched) {
            _systemDialogLaunched = true;
            _systemSpeechFallback();
          }
        });
      });
      return;
    }
    // 自动聚焦并唤起键盘，方便直接使用输入法自带语音输入
    WidgetsBinding.instance.addPostFrameCallback((_) {
      Future<void>.delayed(const Duration(milliseconds: 250), () {
        if (mounted) _focusDraftForImeVoice();
      });
    });
  }

  /// 唤起输入法键盘并把焦点放到可编辑框：用户可用小艺/讯飞/百度等输入法的麦克风或长按空格语音转文字。
  Future<void> _focusDraftForImeVoice({bool announce = false}) async {
    if (!mounted) return;
    _draftFocus.requestFocus();
    try {
      await SystemChannels.textInput.invokeMethod<void>('TextInput.show');
    } catch (_) {
      // 个别机型不支持主动唤起键盘时，用户可直接点输入框
    }
    if (!mounted) return;
    if (announce) {
      setState(() {
        _error = false;
        _status = '请用键盘语音输入';
      });
    }
  }

  @override
  void dispose() {
    _cancelWatchdog();
    if (_offlineActive) {
      _offlineActive = false;
      OfflineAsr.instance.cancel();
    }
    // 未使用内嵌识别（如华为键盘语音模式）时不触碰插件，避免无谓的原生调用
    if (_embeddedStarted) {
      VoiceRecognizer.instance.cancelSession();
    }
    _draftFocus.dispose();
    _draftCtrl.dispose();
    super.dispose();
  }

  Future<void> _start() async {
    if (!mounted) return;
    _cancelWatchdog();
    _embeddedStarted = true;
    _sawAnyResult = false;
    _userStopped = false;
    setState(() {
      _starting = true;
      _listening = false;
      _startAborted = false;
      _error = false;
      _userEdited = false;
      _status = '正在准备…';
    });
    try {
      await VoiceRecognizer.instance.startListening(
        onResult: _onSpeechResult,
        onStatus: _onSpeechStatus,
        onError: _onSpeechError,
      );
      if (!mounted) return;
      if (_startAborted) {
        if (_starting) setState(() => _starting = false);
        return;
      }
      _listenStartedAt = DateTime.now();
      setState(() {
        _starting = false;
        _listening = true;
        _error = false;
        _status = '请说话…';
      });
      _armZeroResultWatchdog();
    } on VoiceRecognizerException catch (e) {
      if (!mounted) return;
      // 即使 _onSpeechError 已将 _error 置 true，也要先判断是否应自动降级，
      // 否则「系统语音服务不可直接调用」会被提前 return 挡在界面上。
      if (_startAborted && _error && !_isUnavailableError(e)) {
        _cancelWatchdog();
        if (_starting) setState(() => _starting = false);
        return;
      }
      if (_isUnavailableError(e)) {
        _enterSystemMode('正在切换系统语音…', launchSystemSpeech: _intentAvailable);
        return;
      }
      _startAborted = true;
      _cancelWatchdog();
      setState(() {
        _starting = false;
        _listening = false;
        _error = true;
        _status = e.message;
      });
    } catch (e) {
      if (!mounted) return;
      final VoiceRecognizerException ve = VoiceRecognizerException.from(e);
      if (_isUnavailableError(ve)) {
        _enterSystemMode('正在切换系统语音…', launchSystemSpeech: _intentAvailable);
        return;
      }
      _startAborted = true;
      _cancelWatchdog();
      setState(() {
        _starting = false;
        _listening = false;
        _error = true;
        _status = ve.message;
      });
    }
  }

  /// 是否为“本机没有可用系统语音识别服务”类错误（可切键盘语音兜底）；
  /// 麦克风权限等其他错误仍按原样提示。
  bool _isUnavailableError(VoiceRecognizerException e) {
    if (e.message.contains('麦克风权限')) return false;
    final String code = e.code.toLowerCase();
    return e.message.contains('不可直接调用') ||
        e.message.contains('无法启动语音识别') ||
        e.message.contains('没有响应') ||
        e.message.contains('不可用') ||
        code.contains('recognizer') ||
        code == 'init_failed' ||
        code == 'listen_failed' ||
        code == 'no_response' ||
        code == 'start_error' ||
        code == 'start_closed';
  }

  void _onSpeechResult(SpeechRecognitionResult result) {
    if (!mounted || _userEdited) return;
    final String words = result.recognizedWords.trim();
    if (words.isEmpty) return;
    _sawAnyResult = true;
    _cancelWatchdog();
    if (_draftCtrl.text == words) return;
    _draftCtrl.value = TextEditingValue(
      text: words,
      selection: TextSelection.collapsed(offset: words.length),
    );
    if (!_listening && !_starting) {
      setState(() {
        if (!_error) {
          _status = '识别完成';
        }
      });
    }
  }

  void _onSpeechStatus(String status) {
    if (!mounted || _systemMode) return;
    if (status == stt.SpeechToText.doneStatus ||
        status == stt.SpeechToText.notListeningStatus) {
      _cancelWatchdog();
      _startAborted = true;
      if (_listening || _starting) {
        // 刚启动就 0 结果结束且并非用户主动停止 → 视为内嵌识别未工作，降级到备用方式；
        // 若是正常听了一会儿没说话，则只提示未识别到文字，不强行切换。
        final bool endedImmediately =
            _listenStartedAt == null ||
            DateTime.now().difference(_listenStartedAt!) <
                const Duration(seconds: 3);
        if (endedImmediately &&
            _draftCtrl.text.trim().isEmpty &&
            !_userStopped &&
            !_error &&
            !_sawAnyResult) {
          _enterSystemMode(
            _zeroResultMessage,
            launchSystemSpeech: _intentAvailable,
          );
          return;
        }
        setState(() {
          _listening = false;
          _starting = false;
          if (!_error) {
            _status = _draftCtrl.text.trim().isEmpty ? '未识别到文字' : '识别完成';
          }
        });
      }
    }
  }

  void _onSpeechError(SpeechRecognitionError error) {
    if (!mounted) return;
    _cancelWatchdog();
    _startAborted = true;
    final String message = mapVoiceError(error.errorMsg);
    if (_isUnavailableError(
      VoiceRecognizerException(error.errorMsg, message),
    )) {
      _enterSystemMode('正在切换系统语音…', launchSystemSpeech: _intentAvailable);
      return;
    }
    setState(() {
      _listening = false;
      _starting = false;
      _error = true;
      _status = message;
    });
  }

  Future<void> _stop() async {
    _userStopped = true;
    _cancelWatchdog();
    if (_offlineActive) {
      await OfflineAsr.instance.stop();
      if (!mounted) return;
      setState(() {
        _listening = false;
        _offlineActive = false;
        if (!_error) {
          _status = _draftCtrl.text.trim().isEmpty ? '未识别到文字' : '识别完成';
        }
      });
      return;
    }
    await VoiceRecognizer.instance.stopSession();
    if (!mounted) return;
    setState(() {
      _listening = false;
      if (!_error) {
        _status = _draftCtrl.text.trim().isEmpty ? '未识别到文字' : '识别完成';
      }
    });
  }

  Future<void> _restart() async {
    if (_offlineActive) {
      _offlineActive = false;
      await OfflineAsr.instance.cancel();
    }
    _draftCtrl.clear();
    _userEdited = false;
    await _initFlow();
  }

  /// 调用系统自带的语音输入弹窗（RecognizerIntent）。
  /// 华为/老机型可能没有该系统弹窗，但输入法键盘语音输入仍可用，失败时提示改用键盘语音。
  Future<void> _systemSpeechFallback() async {
    if (_starting || _listening) return;
    FocusScope.of(context).unfocus();
    try {
      const MethodChannel channel = MethodChannel(
        'com.zhongyi.tcm_books/speech',
      );
      final String? text = await channel.invokeMethod<String>(
        'startSystemSpeech',
      );
      if (!mounted) return;
      if (text != null && text.trim().isNotEmpty) {
        final String value = text.trim();
        _draftCtrl.value = TextEditingValue(
          text: value,
          selection: TextSelection.collapsed(offset: value.length),
        );
        _userEdited = true;
        setState(() {
          _error = false;
          _status = '已获取文字';
        });
      } else {
        setState(() {
          _error = false;
          _status = '已取消';
        });
      }
    } on PlatformException catch (e) {
      if (!mounted) return;
      final bool unavailable = e.code == 'UNAVAILABLE';
      setState(() {
        _error = !unavailable;
        _status = unavailable
            ? '系统语音不可用，请用键盘语音'
            : mapVoiceError('${e.code} ${e.message ?? ''}');
      });
      if (unavailable) _focusDraftForImeVoice();
    } on MissingPluginException {
      if (!mounted) return;
      setState(() {
        _error = false;
        _status = '系统语音不可用，请用键盘语音';
      });
      _focusDraftForImeVoice();
    }
  }

  void _confirm() {
    final String text = _draftCtrl.text.trim();
    if (text.isEmpty) return;
    Navigator.of(context).pop(text);
  }

  @override
  Widget build(BuildContext context) {
    final bool busy = _starting;
    final bool listening = _listening;
    final bool hasText = _draftCtrl.text.trim().isNotEmpty;
    return SheetFrame(
      body: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Container(
                width: 4,
                height: 18,
                decoration: BoxDecoration(
                  color: kCinnabar,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(width: 8),
              const Text(
                '语音输入',
                style: TextStyle(
                  fontFamily: kSerifFamily,
                  fontSize: 17,
                  fontWeight: FontWeight.w600,
                  color: kInk,
                ),
              ),
              const Spacer(),
              IconButton(
                icon: const Icon(Icons.close, size: 19),
                color: kInkSoft,
                onPressed: () => Navigator.of(context).pop(),
              ),
            ],
          ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: <Widget>[
              if (listening) ...<Widget>[
                const _PulseDot(),
                const SizedBox(width: 6),
              ],
              Expanded(
                child: Text(
                  _status,
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.4,
                    color: _error ? kCinnabar : kInkSoft,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _draftCtrl,
            focusNode: _draftFocus,
            readOnly: listening || busy,
            minLines: 2,
            maxLines: 5,
            onChanged: (_) {
              _userEdited = true;
              setState(() {});
            },
            style: const TextStyle(
              fontFamily: kSerifFamily,
              fontSize: 15,
              height: 1.65,
              color: kInk,
            ),
            decoration: InputDecoration(
              hintText: listening ? '请说话…' : (busy ? '正在准备…' : '识别结果会显示在这里'),
              hintStyle: const TextStyle(fontSize: 13, color: kInkSoft),
              filled: true,
              fillColor: kPaperDeep.withValues(alpha: 0.35),
              contentPadding: const EdgeInsets.all(12),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: const BorderSide(color: kPaperDeep),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: const BorderSide(color: kJade, width: 1.2),
              ),
            ),
          ),
          if (_systemMode) ...<Widget>[
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: kJade,
                  padding: const EdgeInsets.symmetric(vertical: 12),
                ),
                onPressed: () => _focusDraftForImeVoice(announce: true),
                icon: const Icon(
                  Icons.keyboard_alt_outlined,
                  size: 18,
                  color: kPaper,
                ),
                label: const Text(
                  '键盘语音',
                  maxLines: 1,
                  softWrap: false,
                  style: TextStyle(color: kPaper),
                ),
              ),
            ),
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                ),
                onPressed: _systemSpeechFallback,
                icon: const Icon(
                  Icons.record_voice_over_outlined,
                  size: 17,
                  color: kJade,
                ),
                label: const Text('系统语音', maxLines: 1, softWrap: false),
              ),
            ),
          ] else if (!listening && !busy && !hasText) ...<Widget>[
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                ),
                onPressed: _systemSpeechFallback,
                icon: const Icon(
                  Icons.record_voice_over_outlined,
                  size: 17,
                  color: kJade,
                ),
                label: const Text('系统语音输入', maxLines: 1, softWrap: false),
              ),
            ),
          ],
        ],
      ),
      footer: Row(
        children: <Widget>[
          if (!_systemMode && !listening && !busy)
            TextButton.icon(
              onPressed: _restart,
              icon: const Icon(Icons.refresh, size: 16),
              label: const Text('重新录音'),
            ),
          const Spacer(),
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('取消'),
          ),
          const SizedBox(width: 8),
          FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: kJade,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
            ),
            onPressed: busy
                ? null
                : (listening ? _stop : (hasText ? _confirm : null)),
            icon: busy
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: kPaper,
                    ),
                  )
                : Icon(
                    listening
                        ? Icons.stop_circle_outlined
                        : Icons.check_circle_outline,
                    size: 18,
                  ),
            label: Text(busy ? '准备中…' : (listening ? '停止录音' : '确认插入')),
          ),
        ],
      ),
    );
  }
}

class _AssistButton extends StatelessWidget {
  const _AssistButton({
    required this.icon,
    required this.label,
    required this.active,
    required this.busy,
    required this.color,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool active;
  final bool busy;
  final Color color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(18),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
        decoration: BoxDecoration(
          color: active
              ? kCinnabar.withValues(alpha: 0.12)
              : kPaperDeep.withValues(alpha: 0.55),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: (active ? kCinnabar : color).withValues(alpha: 0.35),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            if (busy)
              SizedBox(
                width: 14,
                height: 14,
                child: CircularProgressIndicator(
                  strokeWidth: 1.8,
                  color: color,
                ),
              )
            else
              Icon(icon, size: 16, color: active ? kCinnabar : color),
            const SizedBox(width: 5),
            Text(
              label,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w500,
                color: active ? kCinnabar : kInk,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 录音中的呼吸红点。
class _PulseDot extends StatefulWidget {
  const _PulseDot();

  @override
  State<_PulseDot> createState() => _PulseDotState();
}

class _PulseDotState extends State<_PulseDot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 850),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: Tween<double>(begin: 0.25, end: 1).animate(_ctrl),
      child: Container(
        width: 7,
        height: 7,
        decoration: const BoxDecoration(
          color: kCinnabar,
          shape: BoxShape.circle,
        ),
      ),
    );
  }
}
