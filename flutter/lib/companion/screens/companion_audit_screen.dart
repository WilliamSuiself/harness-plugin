import 'package:flutter/material.dart';

import '../audit/audit_log_store.dart';

/// 审计日志页：PRD §5.2，本地记录每次 LLM 调用的时间/模型/记忆注入数量。
/// v1 只存内存（见 audit_log_store.dart 顶部注释），关掉 App 就清空。
class CompanionAuditScreen extends StatelessWidget {
  final AuditLogStore auditLog;
  const CompanionAuditScreen({super.key, required this.auditLog});

  @override
  Widget build(BuildContext context) {
    final entries = auditLog.entries;
    return Scaffold(
      appBar: AppBar(title: const Text('审计日志')),
      body: entries.isEmpty
          ? const Center(child: Text('还没有对话记录'))
          : ListView.separated(
              itemCount: entries.length,
              separatorBuilder: (_, __) => const Divider(height: 1),
              itemBuilder: (_, i) {
                final e = entries[i];
                return ExpansionTile(
                  title: Text(e.userMessagePreview),
                  subtitle: Text(
                    '${_formatTime(e.timestamp)} · ${e.model} · '
                    '注入 ${e.injectedMemories.length} 条记忆'
                    '${e.promptTokens != null ? ' · ${e.promptTokens}+${e.completionTokens} tokens' : ''}',
                  ),
                  children: e.injectedMemories.isEmpty
                      ? [const ListTile(dense: true, title: Text('（本轮未注入任何记忆）'))]
                      : e.injectedMemories
                          .map((m) => ListTile(
                                dense: true,
                                leading: Text('[${m.type}]'),
                                title: Text(m.content),
                              ))
                          .toList(),
                );
              },
            ),
    );
  }

  String _formatTime(DateTime dt) {
    return '${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')} '
        '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}:${dt.second.toString().padLeft(2, '0')}';
  }
}
