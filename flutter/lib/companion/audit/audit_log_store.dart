import 'dart:convert';

import '../embedding/retrieved_note.dart';
import '../memory/memory_store.dart';

/// 极简审计日志：本地记录每次 LLM 调用的关键信息（PRD §5.2）。
///
/// v1 范围：只记录到内存里，不落盘——重启 App 就没了。这是刻意的取舍：
/// 落盘需要再开一张表（或者塞进 CompanionMemoryStore 里），但审计日志的
/// 核心价值是"这一轮它看到了什么"这种即时透明度，先把这个体验做出来，
/// 有真实需求（比如"看历史审计记录"）了再加持久化。
class AuditEntry {
  final DateTime timestamp;
  final String model;
  final String userMessagePreview;
  final List<MemoryEntry> injectedMemories;
  final List<RetrievedNote> retrievedNotes;
  final int? promptTokens;
  final int? completionTokens;

  AuditEntry({
    required this.timestamp,
    required this.model,
    required this.userMessagePreview,
    required this.injectedMemories,
    required this.retrievedNotes,
    this.promptTokens,
    this.completionTokens,
  });
}

class AuditLogStore {
  final _entries = <AuditEntry>[];

  List<AuditEntry> get entries => List.unmodifiable(_entries.reversed);

  void log(AuditEntry entry) {
    _entries.add(entry);
    // 只留最近 100 条，避免无限增长（v1 只存内存，重启就清空，这个上限
    // 主要是防止单次 session 里长时间使用导致列表无限变长）。
    if (_entries.length > 100) {
      _entries.removeAt(0);
    }
  }

  void clear() => _entries.clear();

  /// 供调试/导出用：转成可读 JSON（不含 memory 的完整 id，只带内容摘要）。
  String toJsonPreview() {
    return jsonEncode(_entries
        .map((e) => {
              'timestamp': e.timestamp.toIso8601String(),
              'model': e.model,
              'userMessagePreview': e.userMessagePreview,
              'injectedMemoryCount': e.injectedMemories.length,
              'retrievedNoteCount': e.retrievedNotes.length,
              'promptTokens': e.promptTokens,
              'completionTokens': e.completionTokens,
            })
        .toList());
  }
}
