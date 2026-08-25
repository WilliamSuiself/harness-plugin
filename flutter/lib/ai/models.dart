/// AI 辅助功能的 DTO。所有 provider 内部实现都尽量先归一化成这里的数据结构再处理，
/// 这样上层 UI 不用关心底层是 DeepSeek 还是 MiniMax。

/// 单条 chat 消息。
class ChatMessage {
  /// "system" | "user" | "assistant"
  final String role;
  final String content;

  const ChatMessage({required this.role, required this.content});

  Map<String, dynamic> toJson() => {'role': role, 'content': content};
}

/// 一次 AI 调用的完整请求（组装好要发给 provider 的）。
class AiRequest {
  final List<ChatMessage> messages;
  final String? model;
  final double? temperature;
  final int? maxTokens;

  const AiRequest({
    required this.messages,
    this.model,
    this.temperature,
    this.maxTokens,
  });
}

/// 一次 AI 调用的归一化响应。
class AiResponse {
  final String content;
  final String model;
  final int? promptTokens;
  final int? completionTokens;
  final int? totalTokens;

  const AiResponse({
    required this.content,
    required this.model,
    this.promptTokens,
    this.completionTokens,
    this.totalTokens,
  });
}

/// AI provider 标识。Settings 里用 [id] 持久化；UI 上展示 [displayName]。
class AiProviderId {
  final String id;          // 持久化到 SharedPreferences 的稳定字符串
  final String displayName; // UI 上显示的中文名

  const AiProviderId._(this.id, this.displayName);

  static const deepseek = AiProviderId._('deepseek', 'DeepSeek');
  static const minimax = AiProviderId._('minimax', 'MiniMax');

  static const all = [deepseek, minimax];

  static AiProviderId fromId(String? id) {
    for (final p in all) {
      if (p.id == id) return p;
    }
    return deepseek; // 默认兜底
  }
}
