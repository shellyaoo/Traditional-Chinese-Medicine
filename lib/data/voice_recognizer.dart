import 'dart:async';

import 'package:flutter/services.dart';
import 'package:speech_to_text/speech_recognition_error.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart' as stt;

/// 语音识别兼容异常（message 为可直接展示的中文提示）。
class VoiceRecognizerException implements Exception {
  const VoiceRecognizerException(this.code, this.message);

  final String code;
  final String message;

  @override
  String toString() => message;

  factory VoiceRecognizerException.from(Object error, {String code = 'voice'}) {
    String raw = error.toString();
    String outCode = code;
    if (error is PlatformException) {
      raw = '${error.code} ${error.message ?? ''}';
      outCode = error.code;
    }
    return VoiceRecognizerException(outCode, mapVoiceError(raw));
  }
}

/// 把系统语音识别的错误码/异常文本转换成用户能看懂的中文提示。
String mapVoiceError(String raw) {
  final String m = raw.toLowerCase();
  if (m.contains('recognizernotavailable') ||
      m.contains('recognizer_not_available') ||
      m.contains('recognizer_unavailable') ||
      m.contains('recognizer not available') ||
      m.contains('not available') ||
      m.contains('unavailable') ||
      m.contains('missingcontext')) {
    return '当前手机的系统语音服务不可直接调用；请改用输入法语音输入（长按键盘空格键或点键盘麦克风，如小艺/讯飞/百度输入法），也可以手动输入或图片识字';
  }
  if (m.contains('multiple_requests') || m.contains('multiple requests')) {
    return '语音识别正在启动，请稍候再试';
  }
  if (m.contains('permission') || m.contains('insufficient')) {
    return '需要麦克风权限，请在系统设置中允许后再试';
  }
  if (m.contains('no_match')) return '没有听清，请靠近麦克风再试一次';
  if (m.contains('speech_timeout')) return '没有检测到说话，请再试一次';
  if (m.contains('network_timeout') || m.contains('network')) {
    return '语音识别服务需要网络或暂不可用，请检查网络或系统语音服务';
  }
  if (m.contains('audio')) return '麦克风不可用，请检查是否被其他应用占用';
  if (m.contains('busy')) return '语音识别正忙，请稍后再试';
  if (m.contains('too_many_requests')) return '语音识别请求过于频繁，请稍后再试';
  if (m.contains('language')) {
    return '当前系统语音不支持中文，请改用输入法语音输入（长按键盘空格或点键盘麦克风），也可以手动输入或图片识字';
  }
  if (m.contains('server_disconnected') ||
      m.contains('client') ||
      m.contains('server')) {
    return '语音识别服务异常，请稍后再试';
  }
  if (m.contains('not initialized') || m.contains('notinitialized')) {
    return '语音识别尚未就绪，请稍后重试';
  }
  return '语音识别失败，请重试；也可以改用输入法语音输入（长按键盘空格或点键盘麦克风）、文字输入或图片识字';
}

/// 跨 Android 版本（Android 7.0 / API 24 至 Android 16 / API 36）的语音识别封装：
/// - 只初始化一次并注册常驻回调，避免插件单例在第二次初始化时不再更新监听器；
/// - 关闭蓝牙识别通道（androidNoBluetooth），避免旧机型蓝牙服务异常和
///   Android 12+ 额外的附近设备权限申请；
/// - 统一捕获初始化/启动异常并转换为中文提示；
/// - 等待系统真正进入聆听状态，避免个别机型无响应时界面卡在“准备中”。
class VoiceRecognizer {
  VoiceRecognizer._();

  static final VoiceRecognizer instance = VoiceRecognizer._();

  final stt.SpeechToText _speech = stt.SpeechToText();
  Future<void>? _initFuture;
  bool _initialized = false;

  void Function(SpeechRecognitionResult)? _onResult;
  void Function(String)? _onStatus;
  void Function(SpeechRecognitionError)? _onError;

  bool _sawListening = false;
  bool _sawDone = false;
  bool _sawError = false;
  String? _lastErrorCode;
  int _generation = 0;

  Future<void> ensureInitialized() async {
    if (_initialized) return;
    _initFuture ??= _doInitialize();
    try {
      await _initFuture;
      _initialized = true;
    } finally {
      _initFuture = null;
    }
  }

  Future<void> _doInitialize() async {
    bool ok;
    try {
      ok = await _speech.initialize(
        onStatus: _handleStatus,
        onError: _handleError,
        finalTimeout: const Duration(milliseconds: 200),
        options: <stt.SpeechConfigOption>[stt.SpeechToText.androidNoBluetooth],
      );
    } catch (e) {
      throw VoiceRecognizerException.from(e, code: 'init_failed');
    }
    if (!ok) {
      throw const VoiceRecognizerException(
        'init_failed',
        '无法启动语音识别：请允许麦克风权限；也可以直接用输入法语音输入（长按键盘空格或点键盘麦克风）、文字输入或图片识字',
      );
    }
  }

  Future<void> startListening({
    required void Function(SpeechRecognitionResult) onResult,
    required void Function(String status) onStatus,
    required void Function(SpeechRecognitionError error) onError,
  }) async {
    final int gen = ++_generation;
    await _quietCancel();
    if (gen != _generation) return;
    _onResult = onResult;
    _onStatus = onStatus;
    _onError = onError;
    _sawListening = false;
    _sawDone = false;
    _sawError = false;
    _lastErrorCode = null;

    try {
      await ensureInitialized();
    } catch (e) {
      if (gen != _generation) return;
      rethrow;
    }
    if (gen != _generation) return;

    // 直接指定中文，避免部分无 GMS 机型（如华为）查询语言列表时广播无响应而卡住
    const String localeId = 'zh_CN';

    if (gen != _generation) return;
    try {
      await _speech.listen(
        onResult: _handleResult,
        listenOptions: stt.SpeechListenOptions(
          localeId: localeId,
          partialResults: true,
          listenMode: stt.ListenMode.dictation,
          cancelOnError: true,
          pauseFor: const Duration(seconds: 5),
          listenFor: const Duration(minutes: 3),
        ),
      );
    } catch (e) {
      if (gen != _generation) return;
      throw VoiceRecognizerException.from(e, code: 'listen_failed');
    }
    if (gen != _generation) return;

    // 等待系统真正进入聆听状态（部分老机型/无服务机型会静默失败）
    final DateTime deadline =
        DateTime.now().add(const Duration(milliseconds: 2600));
    while (DateTime.now().isBefore(deadline)) {
      if (gen != _generation) return;
      if (_sawListening) return;
      if (_sawError) {
        throw VoiceRecognizerException(
          _lastErrorCode ?? 'start_error',
          mapVoiceError(_lastErrorCode ?? ''),
        );
      }
      if (_sawDone) {
        throw const VoiceRecognizerException(
          'start_closed',
          '语音识别未能开始录音，请重新录音；也可以改用文字输入或图片识字',
        );
      }
      await Future<void>.delayed(const Duration(milliseconds: 80));
    }
    if (gen != _generation) return;
    if (_sawListening) return;
    if (_sawError) {
      throw VoiceRecognizerException(
        _lastErrorCode ?? 'start_error',
        mapVoiceError(_lastErrorCode ?? ''),
      );
    }
    await cancelSession();
    throw const VoiceRecognizerException(
      'no_response',
      '语音识别服务没有响应。可以改用输入法语音输入（长按键盘空格或点键盘麦克风）、文字输入或图片识字',
    );
  }

  Future<void> stopSession() async {
    try {
      await _speech.stop();
    } catch (_) {
      // 忽略停止异常
    }
  }

  /// 取消本次会话并清理回调（离开页面/弹窗时调用）。
  Future<void> cancelSession() async {
    _generation++;
    _onResult = null;
    _onStatus = null;
    _onError = null;
    try {
      await _speech.cancel();
    } catch (_) {
      // 忽略取消异常
    }
  }

  Future<void> _quietCancel() async {
    _onResult = null;
    _onStatus = null;
    _onError = null;
    try {
      await _speech.cancel();
    } catch (_) {
      // 忽略取消异常
    }
    // 让上一次会话的取消回调先结束，再开始新会话
    await Future<void>.delayed(const Duration(milliseconds: 60));
  }

  void _handleResult(SpeechRecognitionResult result) {
    _onResult?.call(result);
  }

  void _handleStatus(String status) {
    if (status == stt.SpeechToText.listeningStatus) {
      _sawListening = true;
    } else if (status == stt.SpeechToText.doneStatus ||
        status == stt.SpeechToText.notListeningStatus) {
      _sawDone = true;
    }
    _onStatus?.call(status);
  }

  void _handleError(SpeechRecognitionError error) {
    _sawError = true;
    _lastErrorCode = error.errorMsg;
    _onError?.call(error);
  }
}
