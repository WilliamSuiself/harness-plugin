import 'package:flutter/material.dart';

import '../audit/audit_log_store.dart';
import '../widgets/pet_reaction.dart';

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
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const PetReaction(
                    folder: 'reading',
                    frameCount: PetReactionFrames.reading,
                    size: 120,
                  ),
                  const SizedBox(height: 12),
                  const Text('还没有对话记录'),
                ],
              ),
            )
          : ListView.separated(
              itemCount: entries.length,
              separatorBuilder: (_, __) => const Divider(height: 1),
              itemBuilder: (_, i) {
                final e = entries[i];
                return ExpansionTile(
                  title: Text(e.userMessagePreview),
                  subtitle: Text(
                    '${_formatTime(e.timestamp)} · ${e.model} · '
                    '注入 ${e.injectedMemories.length} 条记忆 · '
                    '检索到 ${e.retrievedNotes.length} 条笔记'
                    '${e.promptTokens != null ? ' · ${e.promptTokens}+${e.completionTokens} tokens' : ''}',
                  ),
                  children: _buildAuditChildren(e),
                );
              },
            ),
    );
  }

  List<Widget> _buildAuditChildren(AuditEntry e) {
    final children = <Widget>[];
    if (e.injectedMemories.isEmpty && e.retrievedNotes.isEmpty) {
      return [const ListTile(dense: true, title: Text('（本轮未参考任何内容）'))];
    }
    if (e.injectedMemories.isNotEmpty) {
      children.add(const ListTile(
        dense: true,
        title: Text('记忆', style: TextStyle(fontWeight: FontWeight.bold)),
      ));
      for (final m in e.injectedMemories) {
        children.add(ListTile(
          dense: true,
          leading: Text('[${m.type}]'),
          title: Text(m.content),
        ));
      }
    }
    if (e.retrievedNotes.isNotEmpty) {
      if (e.injectedMemories.isNotEmpty) children.add(const Divider());
      children.add(const ListTile(
        dense: true,
        title: Text('检索到的笔记', style: TextStyle(fontWeight: FontWeight.bold)),
      ));
      for (final n in e.retrievedNotes) {
        children.add(ListTile(
          dense: true,
          leading: Text('${(n.score * 100).toStringAsFixed(0)}%'),
          title: Text(n.summary),
        ));
      }
    }
    return children;
  }

  String _formatTime(DateTime dt) {
    return '${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')} '
        '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}:${dt.second.toString().padLeft(2, '0')}';
  }
}
