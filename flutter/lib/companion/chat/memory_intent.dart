/// 极简"记住"意图检测：用户说"记住 X" / "记一下 X" 时，直接存进记忆库，
/// 不走 LLM（省一次调用，也更确定）。跟 [CodewordDetector]
/// (lib/utils/codeword_detector.dart) 是同一个思路，为 companion 场景单独
/// 写一份小的，避免跟笔记本暗语混在一起。
///
/// 这是 PRD §4.2.1 `save_memory` 工具调用的简化版：真正的版本应该是 LLM
/// 通过 function calling 决定要不要写记忆，但那需要先把 ChatProvider 换成
/// 支持 tool_calls 的实现（方案文档阶段2/3的工作）。v1 先用关键词兜底，
/// 保证"记住"这个核心体验能跑起来。
class MemoryIntentHit {
  final String content;
  /// 'fact' 或 'rule'——粗糙的启发式判断（内容里带"以后/每次/别/不要"这类
  /// 长期指令词 → rule，否则当成一次性事实）。跟 PRD §4.1.1 的分类对齐，
  /// 但判断逻辑比真正的 LLM 分类简陋很多，够 v1 用。
  final String memoryType;
  const MemoryIntentHit(this.content, this.memoryType);
}

class MemoryIntentDetector {
  static const _triggers = ['记住', '记一下', '帮我记住', '给我记住'];
  static const _ruleHints = ['以后', '每次', '别再', '不要', '下次'];

  static MemoryIntentHit? detect(String text) {
    final trimmed = text.trim();
    for (final t in _triggers) {
      if (!trimmed.startsWith(t)) continue;
      var rest = trimmed.substring(t.length);
      rest = rest.replaceFirst(RegExp(r'^[\s　\u3000，。！？；：、,;:.!?]+'), '').trim();
      if (rest.isEmpty) continue;
      final isRule = _ruleHints.any((h) => rest.contains(h));
      return MemoryIntentHit(rest, isRule ? 'rule' : 'fact');
    }
    return null;
  }
}
