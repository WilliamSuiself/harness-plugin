import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../memory/memory_store.dart';
import '../widgets/pet_reaction.dart';

/// 记忆管理页：列表 + 删除。对应 PRD §4.1.5"记忆主权"里最基础的一条——
/// 用户能看见 App 记住了什么、能删。v1 先不做编辑/搜索/按类型分组筛选、
/// "本轮看到了什么"展开这些进阶功能。
class CompanionMemoryScreen extends StatefulWidget {
  const CompanionMemoryScreen({super.key});

  @override
  State<CompanionMemoryScreen> createState() => _CompanionMemoryScreenState();
}

class _CompanionMemoryScreenState extends State<CompanionMemoryScreen> {
  @override
  Widget build(BuildContext context) {
    // CompanionMemoryStore 不是 ChangeNotifier（简单的同步 sqlite 封装），
    // 用 read() 拿实例，页面内的增删改靠下面手动 setState() 触发重绘。
    final store = context.read<CompanionMemoryStore>();
    final entries = store.isOpen ? store.listAll() : <MemoryEntry>[];

    return Scaffold(
      appBar: AppBar(
        title: const Text('记忆管理'),
        actions: [
          if (entries.isNotEmpty)
            IconButton(
              icon: const Icon(Icons.delete_sweep_outlined),
              tooltip: '清空全部',
              onPressed: () => _confirmClearAll(store),
            ),
        ],
      ),
      body: entries.isEmpty
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const PetReaction(
                    folder: 'noting',
                    frameCount: PetReactionFrames.noting,
                    size: 120,
                  ),
                  const SizedBox(height: 12),
                  const Text('还没有记住任何事情\n对它说"记住……"试试看', textAlign: TextAlign.center),
                ],
              ),
            )
          : ListView.separated(
              itemCount: entries.length,
              separatorBuilder: (_, __) => const Divider(height: 1),
              itemBuilder: (_, i) {
                final e = entries[i];
                return ListTile(
                  leading: _typeChip(e.type),
                  title: Text(e.content),
                  subtitle: Text(_formatTime(e.createdAt)),
                  trailing: IconButton(
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () {
                      store.delete(e.id);
                      setState(() {});
                    },
                  ),
                );
              },
            ),
    );
  }

  Widget _typeChip(String type) {
    final label = switch (type) {
      MemoryType.profile => '画像',
      MemoryType.rule => '规则',
      MemoryType.fact => '事实',
      _ => type,
    };
    return Chip(label: Text(label), visualDensity: VisualDensity.compact);
  }

  String _formatTime(int epochMs) {
    final dt = DateTime.fromMillisecondsSinceEpoch(epochMs);
    return '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')} '
        '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
  }

  Future<void> _confirmClearAll(CompanionMemoryStore store) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('清空全部记忆？'),
        content: const Text('这个操作不能撤销。'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('取消')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('清空')),
        ],
      ),
    );
    if (confirmed == true) {
      store.deleteAll();
      setState(() {});
    }
  }
}
