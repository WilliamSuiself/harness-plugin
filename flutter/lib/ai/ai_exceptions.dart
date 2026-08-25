/// AI 辅助功能相关的异常类型。
///
/// 命名尽量和 `lib/api/cloud_sync_api.dart` 保持一致（"XxxException"，
/// 实现 [Exception]，toString 给出可读 message），便于上层 UI 统一处理。

/// 用户还没在 Settings 里配置 API key 就尝试调 AI。
class MissingApiKeyException implements Exception {
  final String providerName;
  MissingApiKeyException(this.providerName);
  @override
  String toString() => '未配置 $providerName 的 API key，请到 设置 → AI 辅助 里填一下';
}

/// 用户在 Settings 里只配了 provider 但还没填 model 名，且 provider 也没默认 model。
class MissingModelException implements Exception {
  final String providerName;
  MissingModelException(this.providerName);
  @override
  String toString() => '未配置 $providerName 的模型名，请到 设置 → AI 辅助 里指定 model';
}

/// HTTP 调用失败（非 2xx 响应），body 截前 200 字符附在 message 里。
class AiHttpException implements Exception {
  final int statusCode;
  final String bodyPreview;
  AiHttpException(this.statusCode, String body)
      : bodyPreview = body.length > 200 ? '${body.substring(0, 200)}…' : body;
  @override
  String toString() => 'AI 服务返回 HTTP $statusCode：$bodyPreview';
}

/// 网络层错误（DNS / TCP / 超时）。包装 [http.ClientException] 等底层错误。
class AiNetworkException implements Exception {
  final String message;
  AiNetworkException(this.message);
  @override
  String toString() => 'AI 请求网络错误：$message';
}

/// API 返回的 JSON 解析不出来（schema 不对或被夹了 HTML 错误页）。
class AiInvalidResponseException implements Exception {
  final String message;
  AiInvalidResponseException(this.message);
  @override
  String toString() => 'AI 返回内容无法解析：$message';
}

/// 用户在 Settings 选了未知的 provider 字符串（理论上不该发生，兜底）。
class UnknownAiProviderException implements Exception {
  final String providerId;
  UnknownAiProviderException(this.providerId);
  @override
  String toString() => '未知的 AI provider：$providerId';
}
