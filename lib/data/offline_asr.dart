import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa;

/// 离线中文流式语音识别（sherpa-onnx + zipformer zh-14M）。
/// 不依赖系统语音服务与网络，华为/荣耀等无 GMS 机型同样可用。
class OfflineAsr {
  OfflineAsr._();

  static final OfflineAsr instance = OfflineAsr._();

  static const String _modelDirName = 'asr_zh14m';
  static const List<String> _assets = <String>[
    'assets/asr/encoder-epoch-99-avg-1.int8.onnx',
    'assets/asr/decoder-epoch-99-avg-1.onnx',
    'assets/asr/joiner-epoch-99-avg-1.int8.onnx',
    'assets/asr/tokens.txt',
  ];
  static const List<int> _sizes = <int>[21621684, 7509745, 1795562, 48697];

  final AudioRecorder _recorder = AudioRecorder();
  sherpa.OnlineRecognizer? _recognizer;
  sherpa.OnlineStream? _stream;
  StreamSubscription<Uint8List>? _sub;
  Future<void>? _initFuture;
  bool _bindingsReady = false;

  void Function(String text)? _onText;
  void Function(bool listening)? _onState;
  void Function(String message)? _onError;

  String _finalized = '';
  String _lastPartial = '';
  String _lastEmitted = '';
  bool _active = false;

  bool get isActive => _active;

  static String _nameOf(String asset) => asset.split('/').last;

  Future<void> _ensureReady() async {
    if (_recognizer != null) return;
    _initFuture ??= _doInit();
    try {
      await _initFuture;
    } finally {
      _initFuture = null;
    }
  }

  Future<void> _doInit() async {
    if (!_bindingsReady) {
      sherpa.initBindings();
      _bindingsReady = true;
    }
    final String dir = await _ensureModelFiles();
    final sherpa.OnlineRecognizer recognizer = sherpa.OnlineRecognizer(
      sherpa.OnlineRecognizerConfig(
        model: sherpa.OnlineModelConfig(
          transducer: sherpa.OnlineTransducerModelConfig(
            encoder: '$dir/${_nameOf(_assets[0])}',
            decoder: '$dir/${_nameOf(_assets[1])}',
            joiner: '$dir/${_nameOf(_assets[2])}',
          ),
          tokens: '$dir/${_nameOf(_assets[3])}',
          numThreads: 2,
          provider: 'cpu',
          debug: false,
        ),
        enableEndpoint: true,
        rule1MinTrailingSilence: 2.4,
        rule2MinTrailingSilence: 1.2,
        rule3MinUtteranceLength: 20,
      ),
    );
    _recognizer = recognizer;
  }

  /// 把内置模型资源拷贝到应用私有目录（sherpa-onnx 需要真实文件路径）。
  Future<String> _ensureModelFiles() async {
    final Directory support = await getApplicationSupportDirectory();
    final Directory dir = Directory('${support.path}/$_modelDirName');
    bool ok = await dir.exists();
    if (ok) {
      for (int i = 0; i < _assets.length; i++) {
        final File f = File('${dir.path}/${_nameOf(_assets[i])}');
        if (!await f.exists() || await f.length() != _sizes[i]) {
          ok = false;
          break;
        }
      }
    }
    if (!ok) {
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      for (int i = 0; i < _assets.length; i++) {
        final ByteData data = await rootBundle.load(_assets[i]);
        final File f = File('${dir.path}/${_nameOf(_assets[i])}');
        final File tmp = File('${f.path}.tmp');
        await tmp.writeAsBytes(
          data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
          flush: true,
        );
        if (await f.exists()) await f.delete();
        await tmp.rename(f.path);
      }
    }
    return dir.path;
  }

  /// 开始离线识别：实时把识别文字通过 [onText] 回调出来。
  Future<void> start({
    required void Function(String text) onText,
    required void Function(bool listening) onState,
    required void Function(String message) onError,
  }) async {
    await _ensureReady();
    final sherpa.OnlineRecognizer? rec = _recognizer;
    if (rec == null) {
      throw StateError('离线语音模型未能加载');
    }
    if (!await _recorder.hasPermission()) {
      throw StateError('需要麦克风权限');
    }
    await _stopInternal();
    _onText = onText;
    _onState = onState;
    _onError = onError;
    _finalized = '';
    _lastPartial = '';
    _lastEmitted = '';
    final sherpa.OnlineStream s = rec.createStream();
    _stream = s;
    final Stream<Uint8List> audio = await _recorder.startStream(
      const RecordConfig(
        encoder: AudioEncoder.pcm16bits,
        sampleRate: 16000,
        numChannels: 1,
        autoGain: true,
        noiseSuppress: true,
      ),
    );
    _active = true;
    _sub = audio.listen(
      _onChunk,
      onError: (Object e) {
        _onError?.call('录音出错');
      },
      cancelOnError: false,
    );
    _onState?.call(true);
  }

  void _onChunk(Uint8List bytes) {
    if (!_active) return;
    final sherpa.OnlineRecognizer? rec = _recognizer;
    final sherpa.OnlineStream? s = _stream;
    if (rec == null || s == null) return;
    final int n = bytes.length ~/ 2;
    if (n <= 0) return;
    final Float32List samples = Float32List(n);
    final ByteData bd = ByteData.sublistView(bytes);
    for (int i = 0; i < n; i++) {
      samples[i] = bd.getInt16(i * 2, Endian.little) / 32768.0;
    }
    s.acceptWaveform(samples: samples, sampleRate: 16000);
    while (rec.isReady(s)) {
      rec.decode(s);
    }
    String text = rec.getResult(s).text.trim();
    if (rec.isEndpoint(s)) {
      // 一段话说完：提交当前句并重置流，继续听下一句
      if (text.isNotEmpty) {
        _finalized = _finalized.isEmpty ? text : '$_finalized$text';
      }
      rec.reset(s);
      _lastPartial = '';
    } else {
      _lastPartial = text;
    }
    final String combined = _finalized + _lastPartial;
    if (combined.isNotEmpty && combined != _lastEmitted) {
      _lastEmitted = combined;
      _onText?.call(combined);
    }
  }

  /// 停止录音并收尾解码，返回最终文字。
  Future<String> stop() async {
    if (!_active) return _lastEmitted;
    final sherpa.OnlineRecognizer? rec = _recognizer;
    final sherpa.OnlineStream? s = _stream;
    try {
      await _recorder.stop();
    } catch (_) {
      // 忽略停止录音异常
    }
    await _sub?.cancel();
    _sub = null;
    _active = false;
    String tail = '';
    if (rec != null && s != null) {
      try {
        s.inputFinished();
        while (rec.isReady(s)) {
          rec.decode(s);
        }
        tail = rec.getResult(s).text.trim();
      } catch (_) {
        // 忽略收尾解码异常
      }
    }
    final String combined =
        (_finalized + (tail.isNotEmpty ? tail : _lastPartial)).trim();
    _lastEmitted = combined;
    _lastPartial = '';
    _finalized = '';
    if (combined.isNotEmpty) {
      _onText?.call(combined);
    }
    _onState?.call(false);
    _onText = null;
    _onState = null;
    _onError = null;
    try {
      s?.free();
    } catch (_) {
      // 忽略释放异常
    }
    _stream = null;
    return combined;
  }

  /// 取消本次会话（离开弹窗时调用，不再回调）。
  Future<void> cancel() async {
    await _stopInternal();
  }

  Future<void> _stopInternal() async {
    if (_active) {
      try {
        await _recorder.stop();
      } catch (_) {
        // 忽略
      }
    }
    await _sub?.cancel();
    _sub = null;
    _active = false;
    try {
      _stream?.free();
    } catch (_) {
      // 忽略
    }
    _stream = null;
    _finalized = '';
    _lastPartial = '';
    _lastEmitted = '';
    _onText = null;
    _onState = null;
    _onError = null;
  }
}
