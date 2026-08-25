import 'openai_compatible_provider.dart';

/// MiniMax（MiniMax / MiniMax）chat completions provider。
///
/// 用户在 ask_user 里选的是"国内 MiniMax (api.MiniMax.chat/v1)，
/// 默认模型 `MiniMax-Text-01`（abab6.5s 系列）"。API 兼容 OpenAI
/// chat completions 协议。
class MiniMaxProvider extends OpenAiCompatibleProvider {
  @override
  String get id => 'minimax';

  @override
  String get displayName => 'MiniMax';

  @override
  String get defaultBaseUrl => 'https://api.MiniMax.chat/v1';

  @override
  String get defaultModel => 'MiniMax-Text-01';
}
