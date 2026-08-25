import 'models.dart';

/// AI provider 抽象接口。
///
/// 不同的 LLM 服务（DeepSeek / MiniMax）只要实现 [chat] 就行，
/// 具体怎么拼 URL、怎么解析 response，封装在子类里。
///
/// 所有 provider 必须遵循：
///   1. 内部不持有任何敏感状态（API key 由调用方传进来）
///   2. 错误一律转成 [ai_exceptions.dart] 里的异常类型抛出
///   3. 同步抛或异步抛都行，但实现层应当 throw 而不是返回 Result
abstract class AiProvider {
  /// 唯一标识，跟 [AiProviderId.id] 一致。
  String get id;

  /// UI 上显示的名字。
  String get displayName;

  /// 默认的 base URL（用户在 Settings 里能改）。
  String get defaultBaseUrl;

  /// 默认的 model 名（用户在 Settings 里能改）。
  String get defaultModel;

  /// 发起一次 chat 请求。
  ///
  /// [apiKey] 由调用方从安全存储取出。**不**缓存、不打日志。
  /// [baseUrl] 可选，null 时用 [defaultBaseUrl]。
  Future<AiResponse> chat({
    required AiRequest request,
    required String apiKey,
    String? baseUrl,
  });
}
