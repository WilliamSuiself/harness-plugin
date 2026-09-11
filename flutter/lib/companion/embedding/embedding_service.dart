import 'dart:math';

import 'package:dart_wordpiece/dart_wordpiece.dart';
import 'package:flutter/services.dart';
import 'package:tflite_flutter/tflite_flutter.dart';

/// 本地中文 embedding 服务。
///
/// 加载 bge-small-zh-v1.5 的 LiteRT 模型 + WordPiece tokenizer，
/// 把输入文本编码成 512 维向量。推理跑在独立的 Isolate 里，避免阻塞 UI。
class EmbeddingService {
  static const _defaultVocabAsset = 'assets/tflite_spike/vocab.txt';
  static const _defaultModelAsset = 'assets/tflite_spike/bge_small_zh.tflite';
  static const _maxLength = 512;

  final String _vocabAsset;
  final String _modelAsset;

  WordPieceTokenizer? _tokenizer;
  Interpreter? _interpreter;
  IsolateInterpreter? _isolateInterpreter;

  EmbeddingService({
    String? vocabAsset,
    String? modelAsset,
  })  : _vocabAsset = vocabAsset ?? _defaultVocabAsset,
        _modelAsset = modelAsset ?? _defaultModelAsset;

  bool get isReady => _tokenizer != null && _interpreter != null;

  Future<void> init() async {
    if (isReady) return;

    final vocabRaw = await rootBundle.loadString(_vocabAsset);
    _tokenizer = WordPieceTokenizer.fromString(
      vocabRaw,
      config: const TokenizerConfig(maxLength: _maxLength),
    );

    final modelBytes = (await rootBundle.load(_modelAsset)).buffer.asUint8List();
    _interpreter = Interpreter.fromBuffer(modelBytes);
    _isolateInterpreter = await IsolateInterpreter.create(
      address: _interpreter!.address,
    );
  }

  /// 把 [text] 编码成 512 维归一化向量。
  Future<List<double>> embed(String text) async {
    await init();

    final encoded = _tokenizer!.encode(_preprocess(text));
    final inputIds = encoded.inputIds.reshape<int>([1, _maxLength]);
    final attentionMask =
        encoded.attentionMask.reshape<int>([1, _maxLength]);

    final inputs = <Object>[inputIds, attentionMask];

    // 模型有两个输出：
    //   0: last hidden states [1, 512, 512]
    //   1: pooled sentence embedding [1, 512]
    // 我们取输出 1。
    final output0 = List<double>.filled(1 * _maxLength * _maxLength, 0.0)
        .reshape<double>([1, _maxLength, _maxLength]);
    final output1 = List<double>.filled(1 * _maxLength, 0.0)
        .reshape<double>([1, _maxLength]);
    final outputs = <int, Object>{0: output0, 1: output1};

    await _isolateInterpreter!.runForMultipleInputs(inputs, outputs);

    final vector = output1.flatten<double>().toList();
    return _l2Normalize(vector);
  }

  /// 把 CJK 字符用空格隔开，让 WordPiece 按单字切分，贴近 BertTokenizer
  /// 处理中文的方式，避免整句被当成一个词而后续字都带上 `##`。
  String _preprocess(String text) {
    final spaced = text.replaceAllMapped(
      RegExp(r'(\p{Script=Han})', unicode: true),
      (m) => ' ${m.group(0)} ',
    );
    return spaced.trim().replaceAll(RegExp(r'\s+'), ' ');
  }

  List<double> _l2Normalize(List<double> vector) {
    double sum = 0;
    for (final v in vector) {
      sum += v * v;
    }
    final norm = sqrt(sum);
    if (norm == 0) return vector;
    return vector.map((v) => v / norm).toList();
  }

  void close() {
    _isolateInterpreter?.close();
    _interpreter?.close();
    _tokenizer = null;
    _interpreter = null;
    _isolateInterpreter = null;
  }
}
