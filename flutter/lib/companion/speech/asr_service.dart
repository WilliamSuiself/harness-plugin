import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa_onnx;

/// 中文流式语音识别服务，封装 companion/speech/speech_spike_screen.dart 里
/// 验证过的用法（sherpa_onnx + record），并把"模型去哪儿拿"这件事从
/// 手动 adb push 换成首次启动自动下载。
///
/// 模型：sherpa-onnx-streaming-zipformer-small-ctc-zh-int8-2025-04-01
/// （纯中文、int8 量化、~26MB）。这是 spike 阶段选的验证用模型，
/// 如果之后发现识别准确率不够用，换成 PRD 建议的双语模型时只需要改
/// [_modelUrl] / [_modelFileName] 这两个常量，其它逻辑不用动。
class AsrService {
  static const _modelUrl =
      'https://github.com/k2-fsa/sherpa-onnx/releases/download/asr-models/'
      'sherpa-onnx-streaming-zipformer-small-ctc-zh-int8-2025-04-01.tar.bz2';
  static const _modelFileName = 'model.int8.onnx';
  static const _tokensFileName = 'tokens.txt';

  final _recorder = AudioRecorder();
  sherpa_onnx.OnlineRecognizer? _recognizer;
  sherpa_onnx.OnlineStream? _stream;
  StreamSubscription<Uint8List>? _audioSub;
  bool _ready = false;

  bool get isReady => _ready;

  Future<String> _modelDir() async {
    final dir = await getApplicationDocumentsDirectory();
    return '${dir.path}/asr_model';
  }

  Future<bool> isModelDownloaded() async {
    final dir = await _modelDir();
    return File('$dir/$_modelFileName').existsSync() &&
        File('$dir/$_tokensFileName').existsSync();
  }

  /// 下载 + 解压模型（tar.bz2）。[onProgress] 回调 0.0-1.0，用于给 UI 显示
  /// 下载进度条；网络失败会直接把异常抛给调用方。
  Future<void> downloadModel({void Function(double progress)? onProgress}) async {
    final dir = await _modelDir();
    await Directory(dir).create(recursive: true);

    final request = http.Request('GET', Uri.parse(_modelUrl));
    final response = await http.Client().send(request);
    final total = response.contentLength ?? 0;
    final bytes = <int>[];
    var received = 0;

    await for (final chunk in response.stream) {
      bytes.addAll(chunk);
      received += chunk.length;
      if (total > 0) onProgress?.call(received / total);
    }

    final decompressed = BZip2Decoder().decodeBytes(bytes);
    final archive = TarDecoder().decodeBytes(decompressed);

    for (final file in archive) {
      if (!file.isFile) continue;
      final name = file.name;
      String? targetName;
      if (name.endsWith('/$_modelFileName') || name == _modelFileName) {
        targetName = _modelFileName;
      } else if (name.endsWith('/$_tokensFileName') || name == _tokensFileName) {
        targetName = _tokensFileName;
      }
      if (targetName == null) continue; // 跳过 test_wavs/、bbpe.model 等不需要的文件
      final outFile = File('$dir/$targetName');
      await outFile.writeAsBytes(file.content as List<int>);
    }
  }

  Future<void> init() async {
    if (_ready) return;
    final dir = await _modelDir();
    final modelPath = '$dir/$_modelFileName';
    final tokensPath = '$dir/$_tokensFileName';
    if (!File(modelPath).existsSync() || !File(tokensPath).existsSync()) {
      throw StateError('ASR 模型尚未下载，请先调用 downloadModel()');
    }

    sherpa_onnx.initBindings();
    final config = sherpa_onnx.OnlineRecognizerConfig(
      model: sherpa_onnx.OnlineModelConfig(
        zipformer2Ctc: sherpa_onnx.OnlineZipformer2CtcModelConfig(
          model: modelPath,
        ),
        tokens: tokensPath,
        modelType: 'zipformer2_ctc',
        numThreads: 2,
      ),
      // 关掉端点检测：曾经误以为是"录音被截断"，实际是端点检测判断一句话
      // 说完后不再刷新文字（见方案文档阶段0语音测试记录）。交互层
      // （按住说话）本身就是明确的起止信号，不需要 ASR 自己猜端点。
      enableEndpoint: false,
    );
    _recognizer = sherpa_onnx.OnlineRecognizer(config);
    _stream = _recognizer!.createStream();
    _ready = true;
  }

  /// 开始录音+流式识别。[onPartial] 每次有新的中间识别结果时回调。
  Future<void> startListening({required void Function(String text) onPartial}) async {
    if (!_ready) {
      throw StateError('ASR 还没 init()');
    }
    if (!await _recorder.hasPermission()) {
      throw StateError('没有麦克风权限');
    }

    const config = RecordConfig(
      encoder: AudioEncoder.pcm16bits,
      sampleRate: 16000,
      numChannels: 1,
    );
    final stream = await _recorder.startStream(config);
    _audioSub = stream.listen((bytes) {
      final samples = _bytesToFloat32(bytes);
      _stream!.acceptWaveform(samples: samples, sampleRate: 16000);
      while (_recognizer!.isReady(_stream!)) {
        _recognizer!.decode(_stream!);
      }
      onPartial(_recognizer!.getResult(_stream!).text);
    });
  }

  /// 停止录音，返回最终识别文本。
  Future<String> stopListening() async {
    await _recorder.stop();
    await _audioSub?.cancel();

    if (_stream == null || _recognizer == null) return '';
    _stream!.inputFinished();
    while (_recognizer!.isReady(_stream!)) {
      _recognizer!.decode(_stream!);
    }
    final text = _recognizer!.getResult(_stream!).text;

    // 重建 stream 供下一轮使用
    _stream!.free();
    _stream = _recognizer!.createStream();
    return text;
  }

  Float32List _bytesToFloat32(Uint8List bytes) {
    final data = ByteData.sublistView(bytes);
    final samples = Float32List(bytes.length ~/ 2);
    for (var i = 0; i < samples.length; i++) {
      samples[i] = data.getInt16(i * 2, Endian.little) / 32768.0;
    }
    return samples;
  }

  void dispose() {
    _audioSub?.cancel();
    _recorder.dispose();
    _stream?.free();
    _recognizer?.free();
    _ready = false;
  }
}
