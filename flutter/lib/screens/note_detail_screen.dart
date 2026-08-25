import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/entry.dart';
import '../session/vault_session.dart';
import '../storage/app_prefs.dart';
import 'editor_screen.dart';

/// 笔记**只读详情页**。
///
/// 设计参考目标截图：
///   - 顶部 AppBar：返回箭头 + 宠物小头像（点击回"狗狗"tab）+ 3 点菜单
///   - 大字标题（entry.label）
///   - 副标题（entry.tags.first，若有）—— 小一号、粗体
///   - 正文（entry.value），按换行分段，段间距宽松
///   - 右下角浮一颗药丸：编辑按钮 + 列表按钮（点击回列表）
///
/// 进入路径：笔记列表点行 → 这里；点编辑 → EditorScreen。
class NoteDetailScreen extends StatelessWidget {
  final String entryId;
  const NoteDetailScreen({super.key, required this.entryId});

  @override
  Widget build(BuildContext context) {
    final session = context.watch<VaultSession>();
    final entry = session.findById(entryId);
    final petName = context.watch<AppPrefs>().aiCodewords.isNotEmpty
        ? context.read<AppPrefs>().aiCodewords.first
        : '宠物';

    if (entry == null) {
      return Scaffold(
        appBar: AppBar(
          leading: IconButton(
            icon: const Icon(Icons.arrow_back),
            onPressed: () => Navigator.of(context).pop(),
          ),
        ),
        body: const Center(child: Text('这条笔记找不到了')),
      );
    }

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => Navigator.of(context).pop(),
        ),
        titleSpacing: 0,
        actions: [
          // 宠物小头像（点击回 狗狗 tab）
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Tooltip(
              message: '回到 $petName',
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: () {
                  Navigator.of(context).popUntil((r) => r.isFirst);
                },
                child: Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.surfaceContainerHigh,
                    shape: BoxShape.circle,
                  ),
                  alignment: Alignment.center,
                  child: const Text('🐾', style: TextStyle(fontSize: 18)),
                ),
              ),
            ),
          ),
          // 3 点菜单
          PopupMenuButton<String>(
            icon: const Icon(Icons.more_horiz),
            onSelected: (v) => _onMenu(context, v, entry),
            itemBuilder: (ctx) => const [
              PopupMenuItem(value: 'edit', child: Text('编辑')),
              PopupMenuItem(value: 'delete', child: Text('删除')),
            ],
          ),
        ],
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 100),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // 大标题
              Text(
                entry.label.isEmpty ? '（无标题）' : entry.label,
                style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w700),
              ),
              // 副标题：第一个 tag
              if (entry.tags.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(
                  entry.tags.first,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
              const SizedBox(height: 18),
              // 正文（按 \n 分段，段间空行）
              _BodyText(value: entry.value),
              // 凭证类附加 hint
              if (entry.kind == EntryKind.credential && entry.hint != null) ...[
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.surfaceContainerHigh,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.info_outline, size: 16),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          entry.hint!,
                          style: const TextStyle(fontSize: 13),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              // 类目 / 到期日
              if (entry.dueDate != null && entry.dueDate!.isNotEmpty) ...[
                const SizedBox(height: 12),
                Row(
                  children: [
                    const Icon(Icons.event, size: 16),
                    const SizedBox(width: 6),
                    Text('到期：${entry.dueDate}',
                        style: const TextStyle(fontSize: 13)),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
      // 右下角：编辑 + 列表（横向药丸）
      floatingActionButton: _DetailFab(
        onEdit: () => _openEditor(context, entryId),
        onList: () => Navigator.of(context).pop(),
      ),
      floatingActionButtonLocation: FloatingActionButtonLocation.endFloat,
    );
  }

  Future<void> _onMenu(BuildContext context, String action, Entry entry) async {
    switch (action) {
      case 'edit':
        await _openEditor(context, entry.id);
        break;
      case 'delete':
        final ok = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('删除这条笔记？'),
            content: Text('「${entry.label}」会从 vault 里移除，'
                '下次云同步时会同步删除。'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('取消'),
              ),
              FilledButton(
                style: FilledButton.styleFrom(backgroundColor: Colors.red),
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('删除'),
              ),
            ],
          ),
        );
        if (ok == true && context.mounted) {
          await context.read<VaultSession>().deleteEntry(entry.id);
          if (context.mounted) Navigator.of(context).pop();
        }
        break;
    }
  }

  Future<void> _openEditor(BuildContext context, String id) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => EditorScreen(
          entryId: id,
          onBack: () => Navigator.of(context).pop(),
        ),
      ),
    );
    if (context.mounted) Navigator.of(context).pop();
  }
}

/// 正文：按 \n 分段，段间空行。
class _BodyText extends StatelessWidget {
  final String value;
  const _BodyText({required this.value});

  @override
  Widget build(BuildContext context) {
    if (value.trim().isEmpty) {
      return Text(
        '（无内容）',
        style: TextStyle(
          fontSize: 14,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      );
    }
    final paragraphs = value.split(RegExp(r'\n\s*\n'));
    return SelectableText.rich(
      TextSpan(
        children: [
          for (var i = 0; i < paragraphs.length; i++) ...[
            TextSpan(
              text: paragraphs[i].trim(),
              style: const TextStyle(fontSize: 15, height: 1.6),
            ),
            if (i < paragraphs.length - 1) const TextSpan(text: '\n\n'),
          ],
        ],
      ),
    );
  }
}

/// 右下角的药丸 FAB：编辑 + 列表
class _DetailFab extends StatelessWidget {
  final VoidCallback onEdit;
  final VoidCallback onList;
  const _DetailFab({required this.onEdit, required this.onList});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(28),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.08),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            icon: const Icon(Icons.edit_outlined),
            tooltip: '编辑',
            onPressed: onEdit,
          ),
          Container(
            width: 1,
            height: 20,
            color: Theme.of(context).colorScheme.outlineVariant,
          ),
          IconButton(
            icon: const Icon(Icons.list_alt),
            tooltip: '返回列表',
            onPressed: onList,
          ),
        ],
      ),
    );
  }
}
