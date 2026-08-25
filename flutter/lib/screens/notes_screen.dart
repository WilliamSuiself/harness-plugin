import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/entry.dart';
import '../session/vault_session.dart';
import '../widgets/notes_list.dart';
import 'editor_screen.dart';
import 'note_detail_screen.dart';

/// "笔记" 底栏屏（主列表页）。
///
/// 设计对比目标截图：
///   - 顶部用 **普通** SliverAppBar（不是 `.large`），title 比标准稍大（24pt），
///     大幅压缩"标题 + 留白"占用的纵向空间
///   - body 是按"今天/过去7天/过去30天/更早"分组的扁平列表
///   - 点笔记项 → [NoteDetailScreen] 只读详情，再点编辑才进 [EditorScreen]
class NotesScreen extends StatefulWidget {
  final void Function(String entryId) onEdit;
  final VoidCallback onAdd;

  const NotesScreen({super.key, required this.onEdit, required this.onAdd});

  @override
  State<NotesScreen> createState() => _NotesScreenState();
}

class _NotesScreenState extends State<NotesScreen> {
  String _search = '';
  bool _searchBarShown = false;

  List<Entry> _filter(List<Entry> all) {
    final q = _search.trim().toLowerCase();
    if (q.isEmpty) return all;
    return all.where((e) {
      return e.label.toLowerCase().contains(q) ||
          e.value.toLowerCase().contains(q) ||
          e.tags.any((t) => t.toLowerCase().contains(q));
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final session = context.watch<VaultSession>();
    final filtered = _filter(session.entries);
    final groups = NotesList.groupByDate(filtered);

    return Scaffold(
      body: CustomScrollView(
        slivers: [
          // 普通 SliverAppBar（**不是** .large）：大幅压缩顶部留白
          SliverAppBar(
            title: const Text(
              '笔记',
              style: TextStyle(fontSize: 22, fontWeight: FontWeight.w600),
            ),
            pinned: true,
            centerTitle: false,
            toolbarHeight: 56,
            titleSpacing: 20,
            actions: [
              IconButton(
                icon: const Icon(Icons.search),
                tooltip: '搜索',
                onPressed: () => setState(() => _searchBarShown = true),
              ),
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: IconButton.filledTonal(
                  icon: const Icon(Icons.add),
                  tooltip: '新建条目',
                  onPressed: widget.onAdd,
                ),
              ),
              const SizedBox(width: 4),
            ],
          ),
          // 搜索框（点了搜索图标才展开）
          SliverToBoxAdapter(
            child: _SearchBar(
              visible: _search.isNotEmpty || _searchBarShown,
              query: _search,
              onChanged: (v) => setState(() => _search = v),
              onClose: () => setState(() {
                _search = '';
                _searchBarShown = false;
              }),
            ),
          ),
          // 空态
          if (filtered.isEmpty)
            const SliverFillRemaining(
              hasScrollBody: false,
              child: NotesEmptyState(),
            )
          else
            for (final entry in groups.entries) ...[
              if (entry.value.isNotEmpty) ...[
                SliverToBoxAdapter(
                  child: SectionHeader(title: entry.key),
                ),
                SliverList.builder(
                  itemCount: entry.value.length,
                  itemBuilder: (context, i) {
                    final e = entry.value[i];
                    return NoteRow(
                      entry: e,
                      onTap: () => _openDetail(e.id),
                    );
                  },
                ),
              ],
            ],
          const SliverPadding(padding: EdgeInsets.only(bottom: 24)),
        ],
      ),
    );
  }

  Future<void> _openDetail(String id) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => NoteDetailScreen(entryId: id),
      ),
    );
    if (mounted) setState(() {});
  }
}

// ============== inline 搜索框 ==============

class _SearchBar extends StatefulWidget {
  final bool visible;
  final String query;
  final ValueChanged<String> onChanged;
  final VoidCallback onClose;
  const _SearchBar({
    required this.visible,
    required this.query,
    required this.onChanged,
    required this.onClose,
  });

  @override
  State<_SearchBar> createState() => _SearchBarState();
}

class _SearchBarState extends State<_SearchBar> {
  late TextEditingController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(text: widget.query);
  }

  @override
  void didUpdateWidget(covariant _SearchBar old) {
    super.didUpdateWidget(old);
    if (old.query != widget.query && _ctrl.text != widget.query) {
      _ctrl.text = widget.query;
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.visible) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
      child: TextField(
        controller: _ctrl,
        autofocus: true,
        onChanged: widget.onChanged,
        decoration: InputDecoration(
          hintText: '搜索标题 / 正文 / 标签',
          prefixIcon: const Icon(Icons.search),
          suffixIcon: IconButton(
            icon: const Icon(Icons.close),
            onPressed: widget.onClose,
          ),
          isDense: true,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide.none,
          ),
          filled: true,
          fillColor: Theme.of(context).colorScheme.surfaceContainerHigh,
        ),
      ),
    );
  }
}

// 旧 import 兼容
// ignore: unused_element
typedef _EditorScreen = EditorScreen;
