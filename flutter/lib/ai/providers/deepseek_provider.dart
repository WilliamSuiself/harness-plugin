import 'openai_compatible_provider.dart';

/// DeepSeek chat completions provider。
///
/// DeepSeek 兼容 OpenAI 协议，官方 base URL 是 https://api.deepseek.com/v1，
/// 默认模型 `deepseek-chat`（即 DeepSeek-V3 系列）。
class DeepSeekProvider extends OpenAiCompatibleProvider {
  @override
  String get id => 'deepseek';

  @override
  String get displayName => 'DeepSeek';

  @override
  String get defaultBaseUrl => 'https://api.deepseek.com/v1';

  @override
  String get defaultModel => 'deepseek-chat';
}
