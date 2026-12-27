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
    return '系统语音不可用';
  }
  if (m.contains('multiple_requests') || m.contains('multiple requests')) {
    return '请稍候再试';
  }
  if (m.contains('permission') || m.contains('insufficient')) {
    return '需要麦克风权限';
  }
  if (m.contains('no_match')) return '没有听清，请再试一次';
  if (m.contains('speech_timeout')) return '没有检测到说话';
  if (m.contains('network_timeout') || m.contains('network')) {
    return '语音服务需要网络';
  }
  if (m.contains('audio')) return '麦克风不可用';
  if (m.contains('busy')) return '语音识别正忙';
  if (m.contains('too_many_requests')) return '请稍后再试';
  if (m.contains('language')) return '系统语音不支持中文';
  if (m.contains('server_disconnected') ||
      m.contains('client') ||
      m.contains('server')) {
    return '语音服务异常';
  }
  if (m.contains('not initialized') || m.contains('notinitialized')) {
    return '语音识别未就绪';
  }
  return '语音识别失败';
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
  bool _sawError = false;
  String? _lastErrorCode;
  int _generation = 0;
  String? _resolvedLocaleId;

  /// 从系统可用语言列表里挑一个中文 locale（优先 zh-CN / 简体），
  /// 适配不同厂商的中文识别引擎；查询超时或失败时回退 zh_CN。
  Future<String> _resolveLocaleId() async {
    if (_resolvedLocaleId != null) return _resolvedLocaleId!;
    String id = 'zh_CN';
    try {
      final List<stt.LocaleName> list = await _speech
          .locales()
          .timeout(const Duration(milliseconds: 4000));
      stt.LocaleName? pick;
      for (final stt.LocaleName l in list) {
        final String k = '${l.localeId} ${l.name}'.toLowerCase();
        final bool isZh = k.contains('zh') ||
            k.contains('cmn') ||
            k.contains('chinese') ||
            k.contains('中文');
        if (!isZh) continue;
        pick ??= l;
        if (k.contains('cn') ||
            k.contains('hans') ||
            k.contains('china') ||
            k.contains('简体')) {
          pick = l;
          break;
        }
      }
      if (pick != null && pick.localeId.isNotEmpty) {
        id = pick.localeId;
      }
    } catch (_) {
      // 部分无 GMS 机型 locales 查询无响应：超时后继续用 zh_CN
    }
    _resolvedLocaleId = id;
    return id;
  }

  Future<void> ensureInitialized() async {
    if (_initialized) return;
    _initFuture ??= _doInitialize();
    try {
      await _initFuture;
      _initialized = true;
    } catch (e) {
      // 初始化失败时复位，允许下次重新检测与初始化
      _initialized = false;
      rethrow;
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
        options: <stt.SpeechConfigOption>[stt.SpeechToText.androidNoBluetooth],
      );
    } catch (e) {
      throw VoiceRecognizerException.from(e, code: 'init_failed');
    }
    if (!ok) {
      throw const VoiceRecognizerException('init_failed', '需要麦克风权限');
    }
  }

  Future<void> startListening({
    required void Function(SpeechRecognitionResult) onResult,
    required void Function(String status) onStatus,
    required void Function(SpeechRecognitionError error) onError,
  }) async {
    final int gen = ++_generation;
    // 仅在已初始化且确实在听时取消上一次会话（与官方示例一致，避免首次调用前的多余原生调用）
    if (_initialized && _speech.isListening) {
      try {
        await _speech.cancel();
      } catch (_) {
        // 忽略取消失败
      }
    }
    if (gen != _generation) return;
    _onResult = onResult;
    _onStatus = onStatus;
    _onError = onError;
    _sawListening = false;
    _sawError = false;
    _lastErrorCode = null;

    try {
      await ensureInitialized();
    } catch (e) {
      if (gen != _generation) return;
      rethrow;
    }
    if (gen != _generation) return;

    // 优先从系统语言列表挑中文 locale（适配厂商识别引擎），超时则回退 zh_CN
    final String localeId = await _resolveLocaleId();

    if (gen != _generation) return;
    try {
      await _speech.listen(
        onResult: _handleResult,
        listenOptions: stt.SpeechListenOptions(
          localeId: localeId,
          partialResults: true,
          listenMode: stt.ListenMode.dictation,
          cancelOnError: false,
          pauseFor: const Duration(seconds: 5),
          listenFor: const Duration(minutes: 1),
        ),
      );
    } catch (e) {
      if (gen != _generation) return;
      throw VoiceRecognizerException.from(e, code: 'listen_failed');
    }
    if (gen != _generation) return;

    // 短等待确认系统已进入聆听状态；不再因缺少状态回调而长时间空等或误判。
    final DateTime deadline =
        DateTime.now().add(const Duration(milliseconds: 900));
    while (DateTime.now().isBefore(deadline)) {
      if (gen != _generation) return;
      if (_sawListening || _speech.isListening) return;
      if (_sawError) {
        throw VoiceRecognizerException(
          _lastErrorCode ?? 'start_error',
          mapVoiceError(_lastErrorCode ?? ''),
        );
      }
      await Future<void>.delayed(const Duration(milliseconds: 60));
    }
    if (gen != _generation) return;
    // 插件在系统未真正开始聆听时会静默返回，这里显式报错以便上层切备用方式
    throw const VoiceRecognizerException('start_closed', '未能开始录音');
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

  void _handleResult(SpeechRecognitionResult result) {
    _onResult?.call(result);
  }

  void _handleStatus(String status) {
    if (status == stt.SpeechToText.listeningStatus) {
      _sawListening = true;
    }
    _onStatus?.call(status);
  }

  void _handleError(SpeechRecognitionError error) {
    _sawError = true;
    _lastErrorCode = error.errorMsg;
    _onError?.call(error);
  }
}
