/// 暗语检测工具。
///
/// 用户在 Settings 里配置一组 codeword（默认 ["狗狗"]），当他在编辑器"正文"
/// 输入框里以 `<codeword> <prompt>` 这种格式输入时，detector 会：
///   1. 命中 → 返回 (codeword, prompt 起点, prompt 文本)
///   2. 未命中 → 返回 null
///
/// 规则：
///   - codeword 必须在整段文字**开头**（或前导空白之后），避免误命中正文里
///     的"狗狗"字样。
///   - codeword 后必须有空白分隔（空格/全角空格/换行），prompt 不能为空。
///   - codeword 自身大小写不敏感（中文里大小写不适用，但保留接口兼容性）。
class CodewordHit {
  /// 匹配到的 codeword 原文。
  final String codeword;
  /// prompt 起点在原文中的 offset。
  final int promptStart;
  /// prompt 文本（去掉首尾空白）。
  final String prompt;
  const CodewordHit({
    required this.codeword,
    required this.promptStart,
    required this.prompt,
  });
}

class CodewordDetector {
  final List<String> codewords;
  const CodewordDetector(this.codewords);

  /// 在 [text] 开头检测暗语 + prompt。如果 text 里没匹配，返回 null。
  CodewordHit? detect(String text) {
    if (text.isEmpty) return null;
    final trimmedLeading = text.trimLeft();
    final leadingWs = text.length - trimmedLeading.length;
    for (final cw in codewords) {
      final c = cw.trim();
      if (c.isEmpty) continue;
      if (!trimmedLeading.toLowerCase().startsWith(c.toLowerCase())) continue;
      // 找到 codeword 之后必须紧跟分隔符 + 非空内容
      final after = trimmedLeading.substring(c.length);
      if (after.isEmpty) continue;
      // 接受空格/全角空格/制表/换行，**以及**中文标点（，、；：。！？、,;:.!?）。
      // 用户经常顺手打"狗狗，帮我写"——纯空白会漏掉这个最自然的写法。
      if (!RegExp(r'^[\s　\u3000]|[，。！？；：、,;:.!?]').hasMatch(after)) continue;
      // 真正提取 prompt 时把开头的标点去掉
      final prompt = after.replaceFirst(RegExp(r'^[\s　\u3000，。！？；：、,;:.!?]+'), '').trim();
      if (prompt.isEmpty) continue;
      return CodewordHit(
        codeword: c,
        promptStart: leadingWs + c.length,
        prompt: prompt,
      );
    }
    return null;
  }

  /// 方便 UI 在 [text] 任意位置检测（不仅开头）。用于"输入到一半触发"。
  /// 返回首个命中的 (start, end) 区间（end 不含）。这里目前没用到，但留个接口。
  /// 实际编辑器里 onChanged 触发的判定由 [detectAtEnd] 干。
  CodewordHit? detectAtEnd(String text) => detect(text);
}
