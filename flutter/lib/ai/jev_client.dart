import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

/// 极简 Jev ("System One") 客户端 —— 跟 `packages/host/lib/jev-client.mjs`
/// 是同一个协议的 Dart 版本，用于手机端的"regex 兜底 → Jev 分类 → 正常
/// 对话"链路（见 `companion/skills/jev_fallback_detector.dart`）。
///
/// Jev 只做**封闭集分类**（choice / score / noul 三种题型 + 校准置信度），
/// 不做自由文本抽取——所以手机端只拿它来判断"这句话像不像提醒/记忆请求"，
/// 具体的时间/内容还是交给本地正则或真正的 LLM。
///
/// SECURITY：`state` 里只应该放已经脱敏的用户消息文本，不应该塞 vault 明文 /
/// 凭证值 / 暗语列表——跟 host 端 jev-client.mjs 的约束完全一致。
class JevResponse {
  final Map<String, dynamic> answers;
  const JevResponse(this.answers);

  /// 便捷读取：某个 question 的 `choice` 字段（type: choice）。
  String? choice(String question) {
    final q = answers[question];
    if (q is Map && q['choice'] is String) return q['choice'] as String;
    return null;
  }

  /// 便捷读取：某个 question 的 `confidence` 字段（choice / score 都有）。
  double confidence(String question) {
    final q = answers[question];
    final v = q is Map ? q['confidence'] : null;
    if (v is num) return v.toDouble();
    return 0.0;
  }
}

class JevException implements Exception {
  final String message;
  const JevException(this.message);
  @override
  String toString() => 'JevException: $message';
}

class JevClient {
  final http.Client _client;
  final String baseUrl;
  final String apiKey;
  final String model;

  JevClient({
    required this.baseUrl,
    required this.apiKey,
    required this.model,
    http.Client? client,
  }) : _client = client ?? http.Client();

  /// 调用 `/systemone`。`state` 是给分类器看的上下文（纯文本/简单结构），
  /// `questions` 是 typed 问题 schema（choice/score/noul，跟服务端协议一致）。
  Future<JevResponse> systemOne({
    required Map<String, dynamic> state,
    required Map<String, dynamic> questions,
  }) async {
    final uri = Uri.parse('${baseUrl.trim()}/systemone');
    http.Response resp;
    try {
      resp = await _client
          .post(
            uri,
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $apiKey',
            },
            body: jsonEncode({
              'model': model,
              'state': state,
              'questions': questions,
            }),
          )
          .timeout(const Duration(seconds: 6));
    } on TimeoutException catch (e) {
      throw JevException('Jev 请求超时（6s）：$e');
    } catch (e) {
      throw JevException('Jev 请求失败：$e');
    }

    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw JevException('Jev HTTP ${resp.statusCode}: ${resp.body}');
    }

    Map<String, dynamic> json;
    try {
      json = jsonDecode(resp.body) as Map<String, dynamic>;
    } catch (e) {
      throw JevException('Jev 返回了非 JSON：$e');
    }

    final answers = json['answers'];
    if (answers is! Map<String, dynamic>) {
      throw JevException('Jev 返回缺少 answers 字段');
    }
    return JevResponse(answers);
  }
}
