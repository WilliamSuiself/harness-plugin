import 'package:flutter_tts/flutter_tts.dart';

/// 系统 TTS 播放封装。v1 直接用整段 speak()（不做句子切分流水线）——
/// 阶段0测试台里验证过多句连续播放没有明显重叠/卡顿，先用最简单的方案，
/// 等真的需要"边生成边播"的流式效果时再引入队列。
class TtsService {
  final _tts = FlutterTts();
  bool _initialized = false;

  Future<void> _ensureInit() async {
    if (_initialized) return;
    await _tts.setLanguage('zh-CN');
    await _tts.awaitSpeakCompletion(true);
    _initialized = true;
  }

  Future<void> speak(String text) async {
    if (text.trim().isEmpty) return;
    await _ensureInit();
    await _tts.speak(text);
  }

  Future<void> stop() => _tts.stop();
}
