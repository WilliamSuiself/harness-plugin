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

  /// 播放 [text]。fire-and-forget：开了 awaitSpeakCompletion 后 speak()
  /// 会等到播完才返回，一旦 TTS 引擎丢了完成回调（实测某些中文引擎会
  /// 这样）整个 _send 流程就会被永久挂住、_busy 不复位，UI 看起来就是
  /// "卡死了发不了消息"。所以调用方不应该 await 这个方法做流程控制；
  /// 这里自己也包一层超时兜底，返回的 Future 最坏 30 秒一定结束。
  Future<void> speak(String text) async {
    if (text.trim().isEmpty) return;
    await _ensureInit();
    await _tts.speak(text).timeout(
      const Duration(seconds: 30),
      onTimeout: () {
        // ignore: avoid_print
        print('[tts] speak() 30s 未等到完成回调，放弃等待（语音可能仍在播）');
      },
    );
  }

  Future<void> stop() => _tts.stop();
}
