import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa_onnx;

/// 阶段 0 技术 Spike：语音链路人工测试台。
///
/// 这不是产品 UI，是给人（不是我）用手指按、用耳朵听的测试工具，用来验证
/// docs/MemoryPet_Voice_Companion_Plan.md 阶段 0 里剩下两项：
///   - sherpa_onnx 中文流式识别是否可用、准确度如何
///   - 系统 TTS（flutter_tts）能否支持"边生成句子边播放"的流水线效果
///
/// 模型来源：sherpa-onnx-streaming-zipformer-small-ctc-zh-int8-2025-04-01
/// （纯中文、int8 量化、~26MB），需要提前用 adb push 到设备的
/// app-specific 外部存储目录：
///   /storage/emulated/0/Android/data/com.memorypets.memorypets/files/asr_model/
/// 具体文件：model.int8.onnx / tokens.txt
class SpeechSpikeScreen extends StatefulWidget {
  const SpeechSpikeScreen({super.key});

  @override
  State<SpeechSpikeScreen> createState() => _SpeechSpikeScreenState();
}

class _SpeechSpikeScreenState extends State<SpeechSpikeScreen> {
  final _log = <String>[];
  final _ttsInputCtrl = TextEditingController(
    text: '你好，我是记忆宠物。今天感觉怎么样？我记得你昨天说过要交一份报告，进展如何了？',
  );

  final _recorder = AudioRecorder();
  final _tts = FlutterTts();

  sherpa_onnx.OnlineRecognizer? _recognizer;
  sherpa_onnx.OnlineStream? _stream;
  StreamSubscription<Uint8List>? _audioSub;
  bool _isRecording = false;
  bool _asrReady = false;
  String _partialText = '';
  final List<String> _finalSegments = [];

  DateTime? _recordStartAt;
  DateTime? _firstPartialAt;
  Timer? _heartbeat;
  int _totalBytesReceived = 0;
  int _chunkCount = 0;

  void _log_(String s) {
    setState(() => _log.insert(0, s));
    // ignore: avoid_print
    print('[speech_spike] $s');
  }

  Future<String> _modelDir() async {
    // 用内部私有存储（/data/data/<pkg>/...），不用外部存储。
    // 踩坑记录：部分 OEM ROM（这里是 OPPO/Realme 系）对 /storage/emulated
    // 下由 `adb shell mkdir` 直接创建的目录有 FUSE 层可见性怪癖——即使
    // ls/权限位看起来正常，App 自己用 File.existsSync() 也读不到；连
    // `adb shell run-as <pkg> ls` 都会被拒绝访问该路径。内部存储走标准
    // Unix 文件系统语义，run-as 和 App 内 Dart I/O 行为一致，更可靠。
    final dir = await getApplicationDocumentsDirectory();
    return '${dir.path}/asr_model';
  }

  Future<void> _initAsr() async {
    try {
      final dir = await _modelDir();
      final modelPath = '$dir/model.int8.onnx';
      final tokensPath = '$dir/tokens.txt';
      if (!File(modelPath).existsSync() || !File(tokensPath).existsSync()) {
        _log_('❌ 模型文件不存在，请先 adb push 到: $dir');
        return;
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
        // 排查"录音好像被截断"问题：先关掉端点检测，排除"识别器判断你说完了
        // 一句话就不再更新文字"的可能性（这不是真的停止录音，只是文字不再
        // 刷新）。确认是不是这个原因后再决定要不要保留端点检测。
        enableEndpoint: false,
      );
      _recognizer = sherpa_onnx.OnlineRecognizer(config);
      _stream = _recognizer!.createStream();
      _asrReady = true;
      _log_('✅ ASR 初始化完成: $modelPath');
    } catch (e, st) {
      _log_('❌ ASR 初始化失败: $e');
      _log_('$st');
    }
  }

  Future<void> _startRecording() async {
    if (!_asrReady) {
      _log_('⚠️ ASR 尚未初始化完成，先点"初始化 ASR"');
      return;
    }
    if (!await _recorder.hasPermission()) {
      _log_('❌ 无麦克风权限');
      return;
    }

    setState(() {
      _isRecording = true;
      _partialText = '';
      _finalSegments.clear();
    });
    _recordStartAt = DateTime.now();
    _firstPartialAt = null;
    _totalBytesReceived = 0;
    _chunkCount = 0;

    const config = RecordConfig(
      encoder: AudioEncoder.pcm16bits,
      sampleRate: 16000,
      numChannels: 1,
    );
    final stream = await _recorder.startStream(config);
    _audioSub = stream.listen(
      (bytes) {
        _totalBytesReceived += bytes.length;
        _chunkCount++;
        final samples = _bytesToFloat32(bytes);
        _stream!.acceptWaveform(samples: samples, sampleRate: 16000);
        while (_recognizer!.isReady(_stream!)) {
          _recognizer!.decode(_stream!);
        }
        final text = _recognizer!.getResult(_stream!).text;
        if (text.isNotEmpty && _firstPartialAt == null) {
          _firstPartialAt = DateTime.now();
          final latency =
              _firstPartialAt!.difference(_recordStartAt!).inMilliseconds;
          _log_('⏱ 首次出字延迟: ${latency}ms');
        }
        setState(() => _partialText = text);
      },
      onDone: () {
        // 排查用：如果录音"看起来"提前停了，这行日志能说明是不是音频流
        // 自己 onDone 了（真的停止了），而不是文字不再刷新的假象。
        _log_(
          '⚠️ 音频流 onDone（共收到 $_chunkCount 个数据块，$_totalBytesReceived 字节，'
          '耗时 ${DateTime.now().difference(_recordStartAt!).inMilliseconds}ms）',
        );
      },
      onError: (e) => _log_('❌ 音频流 onError: $e'),
    );

    // 心跳日志：每 500ms 打一次"还在录音"+已收到的数据量，用来区分：
    //   - 心跳都不打了 → 手势提前结束（onLongPressEnd 提前触发）
    //   - 心跳在打但字节数不再增长 → 音频流本身卡住/停止
    //   - 心跳在打、字节数持续增长，但文字不刷新 → ASR 端点检测/decode 问题
    _heartbeat?.cancel();
    _heartbeat = Timer.periodic(const Duration(milliseconds: 500), (_) {
      if (!_isRecording) return;
      final elapsed = DateTime.now().difference(_recordStartAt!).inMilliseconds;
      _log_(
        '💓 心跳 @${elapsed}ms: 已收到 $_chunkCount 块 / $_totalBytesReceived 字节',
      );
    });
    _log_('🎙 开始录音（按住说话按钮松手结束）');
  }

  Future<void> _stopRecording() async {
    _heartbeat?.cancel();
    final elapsed = _recordStartAt == null
        ? 0
        : DateTime.now().difference(_recordStartAt!).inMilliseconds;
    _log_(
      '🛑 手动松手停止 @${elapsed}ms（共收到 $_chunkCount 块 / $_totalBytesReceived 字节）',
    );
    await _recorder.stop();
    await _audioSub?.cancel();
    setState(() => _isRecording = false);

    if (_stream != null && _recognizer != null) {
      _stream!.inputFinished();
      while (_recognizer!.isReady(_stream!)) {
        _recognizer!.decode(_stream!);
      }
      final finalText = _recognizer!.getResult(_stream!).text;
      _finalSegments.add(finalText);
      _log_('✅ 最终识别结果: "$finalText"');

      // 重建 stream 供下一次录音使用
      _stream!.free();
      _stream = _recognizer!.createStream();
    }
    setState(() => _partialText = '');
  }

  Float32List _bytesToFloat32(Uint8List bytes) {
    final data = ByteData.sublistView(bytes);
    final samples = Float32List(bytes.length ~/ 2);
    for (var i = 0; i < samples.length; i++) {
      samples[i] = data.getInt16(i * 2, Endian.little) / 32768.0;
    }
    return samples;
  }

  // --- TTS 测试 ---

  Future<void> _speakOnce() async {
    _log_('🔊 播放: "${_ttsInputCtrl.text}"');
    await _tts.setLanguage('zh-CN');
    await _tts.speak(_ttsInputCtrl.text);
  }

  /// 模拟"LLM 流式生成 → 句子切分 → 逐句 TTS"的效果：
  /// 用固定间隔延迟模拟 token 陆续到达，句子一凑齐就丢进 TTS 播放队列。
  /// 人工听感验证点：句子之间是否有明显停顿/断裂，首句是否尽快出声。
  Future<void> _simulateStreamingTts() async {
    final sentences = [
      '好的，我记下了。',
      '明天下午三点开会这件事，我会提前半小时提醒你。',
      '另外你上周说的报告，进展怎么样了？',
      '如果需要我帮你整理要点，随时叫我。',
    ];
    await _tts.setLanguage('zh-CN');
    await _tts.awaitSpeakCompletion(true);

    final start = DateTime.now();
    _log_('▶️ 开始模拟流式播放（${sentences.length} 句，句间模拟 400ms 到达延迟）');
    for (var i = 0; i < sentences.length; i++) {
      await Future.delayed(const Duration(milliseconds: 400));
      final arriveAt = DateTime.now().difference(start).inMilliseconds;
      _log_('  第${i + 1}句到达 @${arriveAt}ms: "${sentences[i]}"');
      final speakStart = DateTime.now();
      await _tts.speak(sentences[i]);
      final speakEnd = DateTime.now();
      _log_(
        '  第${i + 1}句播放耗时: ${speakEnd.difference(speakStart).inMilliseconds}ms',
      );
    }
    _log_('⏹ 模拟流式播放结束，总耗时: ${DateTime.now().difference(start).inMilliseconds}ms');
  }

  @override
  void dispose() {
    _heartbeat?.cancel();
    _audioSub?.cancel();
    _recorder.dispose();
    _stream?.free();
    _recognizer?.free();
    _ttsInputCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('语音链路 Spike 测试台')),
      body: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('ASR 部分', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            Row(
              children: [
                ElevatedButton(
                  onPressed: _asrReady ? null : _initAsr,
                  child: Text(_asrReady ? '✅ ASR 已就绪' : '初始化 ASR'),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: GestureDetector(
                    onLongPressStart: (_) => _startRecording(),
                    onLongPressEnd: (_) => _stopRecording(),
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      decoration: BoxDecoration(
                        color: _isRecording ? Colors.redAccent : Colors.blueGrey,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        _isRecording ? '录音中…松手结束' : '按住说话',
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Colors.white),
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text('实时识别: $_partialText'),
            const Divider(height: 24),
            Text('TTS 部分', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            TextField(
              controller: _ttsInputCtrl,
              maxLines: 2,
              decoration: const InputDecoration(border: OutlineInputBorder()),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: ElevatedButton(
                    onPressed: _speakOnce,
                    child: const Text('单句播放'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: ElevatedButton(
                    onPressed: _simulateStreamingTts,
                    child: const Text('模拟流式播放（4句）'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: ElevatedButton(
                    onPressed: () => _tts.stop(),
                    child: const Text('停止'),
                  ),
                ),
              ],
            ),
            const Divider(height: 24),
            Expanded(
              child: ListView.builder(
                itemCount: _log.length,
                itemBuilder: (_, i) => Text(
                  _log[i],
                  style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
