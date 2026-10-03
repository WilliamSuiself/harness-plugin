// Jev 兜底分类器单元测试。用 http/testing.dart 的 MockClient 模拟网络，
// 不会真的打到 knox.chat（跟 packages/host/test/parse-intent-hybrid.test.mjs
// 里注入 fake jevClient 的思路一致）。

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:memorypets/ai/jev_client.dart';
import 'package:memorypets/companion/skills/jev_fallback_detector.dart';

JevClient _mockClient(Map<String, dynamic> answers, {int statusCode = 200}) {
  final mock = MockClient((request) async {
    return http.Response(jsonEncode({'model': 'jev-fake', 'answers': answers}), statusCode);
  });
  return JevClient(baseUrl: 'https://fake.test/v1', apiKey: 'sk-fake', model: 'jev-latest', client: mock);
}

void main() {
  test('client=null 直接返回 null（功能未开启，零行为影响）', () async {
    final hit = await JevFallbackDetector.detect(client: null, text: '明天记得叫我起床');
    expect(hit, isNull);
  });

  test('空文本直接返回 null，不发请求', () async {
    final client = _mockClient({'kind': {'choice': 'reminder', 'confidence': 0.99}});
    final hit = await JevFallbackDetector.detect(client: client, text: '   ');
    expect(hit, isNull);
  });

  test('Jev 判定 reminder 且置信度够高 → 返回 hit', () async {
    final client = _mockClient({
      'kind': {'choice': 'reminder', 'confidence': 0.92},
    });
    final hit = await JevFallbackDetector.detect(
      client: client,
      text: '开会前十分钟记得叫我一声',
    );
    expect(hit, isNotNull);
    expect(hit!.kind, 'reminder');
    expect(hit.confidence, 0.92);
  });

  test('Jev 判定 memory 且置信度够高 → 返回 hit', () async {
    final client = _mockClient({
      'kind': {'choice': 'memory', 'confidence': 0.8},
    });
    final hit = await JevFallbackDetector.detect(client: client, text: '帮我把这件事存下来别忘了');
    expect(hit, isNotNull);
    expect(hit!.kind, 'memory');
  });

  test('Jev 判定 chat（普通聊天） → 返回 null', () async {
    final client = _mockClient({
      'kind': {'choice': 'chat', 'confidence': 0.95},
    });
    final hit = await JevFallbackDetector.detect(client: client, text: '今天天气真好');
    expect(hit, isNull);
  });

  test('置信度低于阈值 → 返回 null（宁可漏检也不要误报）', () async {
    final client = _mockClient({
      'kind': {'choice': 'reminder', 'confidence': 0.3},
    });
    final hit = await JevFallbackDetector.detect(
      client: client,
      text: '也许该提醒一下吧',
      minConfidence: 0.6,
    );
    expect(hit, isNull);
  });

  test('HTTP 错误 → fail-soft 返回 null，不抛异常', () async {
    final client = _mockClient({}, statusCode: 500);
    final hit = await JevFallbackDetector.detect(client: client, text: '任意文本');
    expect(hit, isNull);
  });

  test('返回体缺少 answers 字段 → fail-soft 返回 null', () async {
    final mock = MockClient((request) async {
      return http.Response(jsonEncode({'model': 'jev-fake'}), 200);
    });
    final client = JevClient(baseUrl: 'https://fake.test/v1', apiKey: 'sk-fake', model: 'jev-latest', client: mock);
    final hit = await JevFallbackDetector.detect(client: client, text: '任意文本');
    expect(hit, isNull);
  });
}
