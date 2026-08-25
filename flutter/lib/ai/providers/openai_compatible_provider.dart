import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../ai_exceptions.dart';
import '../ai_provider.dart';
import '../models.dart';

/// OpenAI 兼容 chat completions 协议的 provider 共享实现。
///
/// DeepSeek 和 MiniMax 都遵循这个协议，所以只在一个地方实现 HTTP 拼装和
/// response 解析，子类只需要提供 [id] / [displayName] / [defaultBaseUrl] /
/// [defaultModel] 四个字段就行。
///
/// 注意：
///   - API key 通过 [chat] 参数传进来，**不**缓存、不打印。
///   - 出错一律转成 [ai_exceptions.dart] 里的异常，方便上层 UI 统一处理。
///   - 协议细节见 https://platform.openai.com/docs/api-reference/chat/create
///     兼容性归一化（DeepSeek / MiniMax 都不完全一致，但 99% 兼容）。
abstract class OpenAiCompatibleProvider implements AiProvider {
  final http.Client _client;
  OpenAiCompatibleProvider({http.Client? client}) : _client = client ?? http.Client();

  @override
  String get id;
  @override
  String get displayName;
  @override
  String get defaultBaseUrl;
  @override
  String get defaultModel;

  @override
  Future<AiResponse> chat({
    required AiRequest request,
    required String apiKey,
    String? baseUrl,
  }) async {
    final url = (baseUrl ?? defaultBaseUrl).trim();
    if (url.isEmpty) {
      throw MissingApiKeyException(displayName); // 复用这个异常类型表示"基础配置缺失"
    }
    final model = (request.model ?? defaultModel).trim();
    if (model.isEmpty) {
      throw MissingModelException(displayName);
    }

    final body = <String, dynamic>{
      'model': model,
      'messages': request.messages.map((m) => m.toJson()).toList(),
      'stream': false,
    };
    if (request.temperature != null) body['temperature'] = request.temperature;
    if (request.maxTokens != null) body['max_tokens'] = request.maxTokens;

    final uri = Uri.parse('$url/chat/completions');
    http.Response resp;
    try {
      resp = await _client
          .post(
            uri,
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $apiKey',
            },
            body: jsonEncode(body),
          )
          .timeout(const Duration(seconds: 60));
    } on TimeoutException catch (e) {
      throw AiNetworkException('${displayName} 请求超时（60s）：$e');
    } catch (e) {
      throw AiNetworkException('${displayName} 请求失败：$e');
    }

    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw AiHttpException(resp.statusCode, resp.body);
    }

    Map<String, dynamic> json;
    try {
      json = jsonDecode(resp.body) as Map<String, dynamic>;
    } catch (e) {
      throw AiInvalidResponseException('${displayName} 返回了非 JSON：${e.toString()}');
    }

    try {
      final choices = json['choices'] as List<dynamic>?;
      if (choices == null || choices.isEmpty) {
        throw AiInvalidResponseException('${displayName} 返回里没有 choices');
      }
      final first = choices.first as Map<String, dynamic>;
      final message = first['message'] as Map<String, dynamic>?;
      final content = message?['content'] as String?;
      if (content == null) {
        throw AiInvalidResponseException('${displayName} choices[0].message.content 缺失');
      }
      int? asInt(dynamic v) {
        if (v == null) return null;
        if (v is int) return v;
        if (v is num) return v.toInt();
        return int.tryParse(v.toString());
      }

      final usage = json['usage'] as Map<String, dynamic>?;
      return AiResponse(
        content: content,
        model: (json['model'] as String?) ?? model,
        promptTokens: asInt(usage?['prompt_tokens']),
        completionTokens: asInt(usage?['completion_tokens']),
        totalTokens: asInt(usage?['total_tokens']),
      );
    } catch (e) {
      if (e is AiInvalidResponseException) rethrow;
      throw AiInvalidResponseException('${displayName} 返回结构不符合预期：$e');
    }
  }
}
