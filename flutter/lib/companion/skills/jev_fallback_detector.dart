import '../../ai/jev_client.dart';

/// Jev 兜底分类的结果：regex 没识别出来，但 Jev 认为这句话"很可能"是在
/// 要求设置提醒 / 记住点什么。
///
/// 注意：Jev 只做分类，不做自由文本抽取——所以这里**拿不到**具体的时间
/// 或要记的内容，只能告诉用户"看起来是这个意图，但没听懂细节，换个说法
/// 再试一次"。跟直接执行 reminder/memory 写入相比，这是刻意保守的选择：
/// 宁可多问一句，也不要在没有可靠的时间/内容抽取时静默执行错误的操作。
class JevFallbackHit {
  /// 'reminder' | 'memory'
  final String kind;
  final double confidence;
  const JevFallbackHit({required this.kind, required this.confidence});

  @override
  String toString() => 'JevFallbackHit(kind: $kind, confidence: $confidence)';
}

/// 兜底分类问题 schema：跟 `packages/host/lib/intent.mjs` 的
/// `JEV_INTENT_QUESTIONS` 是同一套设计思路，针对手机端已有的两个 LLM-free
/// 检测器（[ReminderIntentDetector] / [MemoryIntentDetector]）收窄成一个
/// 三选一分类问题。
const Map<String, dynamic> _jevFallbackQuestions = {
  'kind': {
    'type': 'choice',
    'instructions':
        'Classify what the user wants from a personal pet-companion app. '
        'Only pick "reminder" or "memory" when the message is CLEARLY an '
        'explicit request for that action, even if phrased unusually '
        '(e.g. word order, missing particles from voice input). Everything '
        'else (small talk, questions, requests for the assistant to write '
        'or explain something) is "chat".',
    'criteria': {
      'reminder': 'Asks the assistant to set a reminder/alarm for a future time',
      'memory': 'Asks the assistant to remember/save a fact or rule for later',
      'chat': 'Normal conversation — not a reminder or memory-save request',
    },
  },
};

class JevFallbackDetector {
  /// 只有当本地正则（reminder / memory）都没命中时才应该调这个——调用方
  /// 负责保证这个前提，这里不重复判断。
  ///
  /// [client] 为 null（用户没配置/没启用 Jev）时直接返回 null，调用方原样
  /// 走"当作普通对话，交给 LLM"的既有行为，零回归。
  ///
  /// 任何网络/解析错误都 fail-soft 返回 null——Jev 只是个"锦上添花"的兜底
  /// 提示层，绝不能因为它挂了就打断正常聊天。
  static Future<JevFallbackHit?> detect({
    required JevClient? client,
    required String text,
    double minConfidence = 0.6,
  }) async {
    if (client == null) return null;
    final trimmed = text.trim();
    if (trimmed.isEmpty) return null;

    try {
      final resp = await client.systemOne(
        state: {'user_message': trimmed},
        questions: _jevFallbackQuestions,
      );
      final kind = resp.choice('kind');
      if (kind != 'reminder' && kind != 'memory') return null;
      final confidence = resp.confidence('kind');
      if (confidence < minConfidence) return null;
      // kind is guaranteed non-null here: the guard above already returned
      // null for every case where it isn't exactly 'reminder' or 'memory'.
      return JevFallbackHit(kind: kind!, confidence: confidence);
    } catch (_) {
      return null;
    }
  }
}
