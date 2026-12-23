import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';

/// 离线 OCR：识别图片中的中文文字（ML Kit 中文识别模型）。
/// 先走中文模型；若没有结果再尝试拉丁模型，兼顾英文、数字。
Future<String> recognizeTextFromImage(String path) async {
  final InputImage input = InputImage.fromFilePath(path);
  final TextRecognizer zh =
      TextRecognizer(script: TextRecognitionScript.chinese);
  try {
    final RecognizedText result = await zh.processImage(input);
    String text = _formatRecognized(result);
    if (text.trim().isNotEmpty) return text;
  } finally {
    await zh.close();
  }
  final TextRecognizer latin =
      TextRecognizer(script: TextRecognitionScript.latin);
  try {
    final RecognizedText result = await latin.processImage(input);
    return _formatRecognized(result);
  } finally {
    await latin.close();
  }
}

String _formatRecognized(RecognizedText result) {
  final List<MapEntry<double, String>> blocks = <MapEntry<double, String>>[];
  for (final TextBlock block in result.blocks) {
    final String text = block.lines
        .map((TextLine l) => l.text.trim())
        .where((String s) => s.isNotEmpty)
        .join('\n');
    if (text.isNotEmpty) {
      blocks.add(MapEntry<double, String>(block.boundingBox.top.toDouble(), text));
    }
  }
  String out;
  if (blocks.isNotEmpty) {
    // 按从上到下顺序整理文本块
    blocks.sort((MapEntry<double, String> a, MapEntry<double, String> b) =>
        a.key.compareTo(b.key));
    out = blocks.map((MapEntry<double, String> e) => e.value).join('\n');
  } else {
    out = result.text.trim();
  }
  // 去掉汉字之间识别产生的多余空格
  out = out.replaceAllMapped(
    RegExp(r'([\u4e00-\u9fff])\s+([\u4e00-\u9fff])'),
    (Match m) => '${m[1]}${m[2]}',
  );
  return out.trim();
}
